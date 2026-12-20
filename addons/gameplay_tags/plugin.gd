@tool
## Editor plugin entry point for Gameplay Tags.
##
## Registers the addon settings in [ProjectSettings], attaches the custom [EditorInspectorPlugin],
## and auto-generates the [code]Tags[/code] script plus its namespace scripts whenever the
## registered tags change. Each namespace is a preloaded script exposed as a constant, so the
## GDScript language server resolves the hierarchy and offers context-aware completions (typing
## [code]Tags.State.[/code] suggests [code]DEAD[/code], [code]Combat[/code], [code]Debuff[/code]
## and [code]Movement[/code]).[br][br]
## [b]Safety:[/b] the generator never overwrites or deletes a file that does not start with the
## auto-generated header, so a wrong output path can't destroy one of your scripts. Generated
## files are replaced atomically, the codegen version is part of the regeneration state, and
## deleted or stale namespace files are recreated or removed on the next pass. Whenever the
## editor filesystem changes, the plugin rechecks its generated files and heals a deleted
## namespace script without waiting for another tag edit.[br][br]
## [b]CI drift check:[/b] the codegen CLI verifies generated files match disk without writing:[br]
## [codeblock]
## godot --headless --path . --script \
## res://addons/gameplay_tags/codegen/gameplay_tag_codegen_cli.gd -- --check
## [/codeblock]
extends EditorPlugin

const Settings := preload("res://addons/gameplay_tags/core/gameplay_tag_settings.gd")
const Codegen := preload("res://addons/gameplay_tags/codegen/gameplay_tag_codegen.gd")
## Label of the editor's Project > Tools menu entry that forces regeneration.
const TOOL_MENU_LABEL := "Regenerate Gameplay Tags Script"

var _inspector_plugin: EditorInspectorPlugin
var _last_state_hash: int = 0
var _startup_generation_done: bool = false
var _heal_queued: bool = false


func _enter_tree() -> void:
	_register_project_settings()

	_inspector_plugin = preload("res://addons/gameplay_tags/editor/tag_inspector_plugin.gd").new()
	add_inspector_plugin(_inspector_plugin)

	add_tool_menu_item(TOOL_MENU_LABEL, _force_regenerate_tags_file)

	if not ProjectSettings.settings_changed.is_connected(_on_project_settings_changed):
		ProjectSettings.settings_changed.connect(_on_project_settings_changed)
	var fs: EditorFileSystem = EditorInterface.get_resource_filesystem()
	if fs and not fs.filesystem_changed.is_connected(_on_filesystem_changed):
		fs.filesystem_changed.connect(_on_filesystem_changed)

	# Defer generation so it does not race the editor's initial filesystem scan.
	_generate_tags_file.call_deferred(false)


func _exit_tree() -> void:
	if ProjectSettings.settings_changed.is_connected(_on_project_settings_changed):
		ProjectSettings.settings_changed.disconnect(_on_project_settings_changed)

	var fs: EditorFileSystem = EditorInterface.get_resource_filesystem()
	if fs:
		if fs.filesystem_changed.is_connected(_on_filesystem_changed_after_scan):
			fs.filesystem_changed.disconnect(_on_filesystem_changed_after_scan)
		if fs.filesystem_changed.is_connected(_on_filesystem_changed):
			fs.filesystem_changed.disconnect(_on_filesystem_changed)

	remove_tool_menu_item(TOOL_MENU_LABEL)

	if _inspector_plugin:
		remove_inspector_plugin(_inspector_plugin)
		_inspector_plugin = null


func _register_project_settings() -> void:
	var default_tags := PackedStringArray([
		"State.Dead",
		"State.Movement.Dashing",
		"State.Movement.Sprinting",
		"State.Combat.Attacking",
		"State.Debuff.Stunned",
		"State.Debuff.Silenced",
		"Ability.Movement.Dash",
		"Ability.Magic.Fireball",
		"Damage.Element.Fire",
		"Damage.Physical",
	])

	_register_setting(Settings.SETTING_TAGS, default_tags, TYPE_PACKED_STRING_ARRAY)
	_register_setting(
		Settings.SETTING_OUTPUT_PATH,
		Settings.DEFAULT_OUTPUT_PATH,
		TYPE_STRING,
		PROPERTY_HINT_SAVE_FILE,
		"*.gd"
	)
	_register_setting(Settings.SETTING_INCLUDE_PARENTS, true, TYPE_BOOL)
	_register_setting(Settings.SETTING_CLASS_NAME, Settings.DEFAULT_CLASS_NAME, TYPE_STRING)
	_register_setting(Settings.SETTING_REDIRECTS, {}, TYPE_DICTIONARY)
	_register_setting(Settings.SETTING_TAG_COMMENTS, {}, TYPE_DICTIONARY)
	_register_setting(Settings.SETTING_TAG_SOURCES, PackedStringArray(), TYPE_PACKED_STRING_ARRAY)
	_register_setting(Settings.SETTING_STRICT_VALIDATION, false, TYPE_BOOL)


func _register_setting(
		path: String,
		default_value: Variant,
		type: int,
		hint: int = PROPERTY_HINT_NONE,
		hint_string: String = ""
) -> void:
	if not ProjectSettings.has_setting(path):
		ProjectSettings.set_setting(path, default_value)
	ProjectSettings.set_initial_value(path, default_value)
	ProjectSettings.add_property_info({
		"name": path,
		"type": type,
		"hint": hint,
		"hint_string": hint_string,
	})
	# Shown in Project Settings without enabling Advanced Settings.
	ProjectSettings.set_as_basic(path, true)


func _on_project_settings_changed() -> void:
	Settings.invalidate_cache()
	_generate_tags_file(false)


func _force_regenerate_tags_file() -> void:
	_generate_tags_file(true)


func _generate_tags_file(force: bool) -> void:
	_startup_generation_done = true
	var tags: PackedStringArray = Settings.get_registered_tags()
	var output_path: String = String(ProjectSettings.get_setting(
		Settings.SETTING_OUTPUT_PATH, Settings.DEFAULT_OUTPUT_PATH
	)).strip_edges()
	var include_parents: bool = bool(ProjectSettings.get_setting(
		Settings.SETTING_INCLUDE_PARENTS, true
	))
	var generated_class: String = String(ProjectSettings.get_setting(
		Settings.SETTING_CLASS_NAME, Settings.DEFAULT_CLASS_NAME
	)).strip_edges()

	if output_path.is_empty():
		return
	if not output_path.begins_with("res://") or not output_path.ends_with(".gd"):
		push_error(
			(
				"GameplayTags: The generated script path must start with res:// and end with "
				+ ".gd (got '%s')."
			) % output_path
		)
		return
	if not generated_class.is_valid_identifier():
		push_error(
			"GameplayTags: '%s' is not a valid class name for the generated script."
			% generated_class
		)
		return

	var namespace_dir: String = Codegen.namespace_dir_for(output_path)
	var comments: Dictionary = Settings.get_tag_comments()
	var files: Dictionary = Codegen.generate_files(
		tags, generated_class, include_parents, output_path, comments
	)
	var current_hash: int = hash([
		tags, output_path, include_parents, generated_class, comments, Codegen.CODEGEN_VERSION
	])
	if (
		not force
		and current_hash == _last_state_hash
		and Codegen.files_are_current(files, namespace_dir)
	):
		return

	for raw_tag: String in tags:
		if not Settings.is_valid_tag(raw_tag):
			push_warning(
				(
					"GameplayTags: '%s' contains unsupported characters. Use letters, digits and "
					+ "underscores separated by dots; the generated identifier will drop the rest."
				) % raw_tag
			)

	var sync_result: Dictionary = Codegen.sync_files(files, namespace_dir, force)
	var sync_error: String = String(sync_result["error"])
	if not sync_error.is_empty():
		push_error(sync_error)
		return
	_last_state_hash = current_hash

	var written: Array = sync_result["written"]
	var needs_scan: bool = bool(sync_result["needs_scan"])
	var fs: EditorFileSystem = EditorInterface.get_resource_filesystem()
	if fs:
		for path_variant: Variant in written:
			var path: String = String(path_variant)
			if FileAccess.file_exists(path):
				fs.update_file(path)
		if needs_scan:
			_request_filesystem_scan()


# Re-checks generated files after user filesystem changes (for example after a namespace script
# is deleted in the FileSystem dock) and queues regeneration when anything is missing or stale.
func _on_filesystem_changed() -> void:
	if not _startup_generation_done or _heal_queued:
		return
	_heal_queued = true
	_heal_generated_files.call_deferred()


func _heal_generated_files() -> void:
	_heal_queued = false
	if not is_inside_tree():
		return
	_generate_tags_file(false)


# Rescans after creating/removing generated files. If the editor is already scanning (usually during
# startup), wait for that scan to finish so the new files are picked up without a restart.
func _request_filesystem_scan() -> void:
	var fs: EditorFileSystem = EditorInterface.get_resource_filesystem()
	if fs == null:
		return
	if fs.is_scanning():
		if not fs.filesystem_changed.is_connected(_on_filesystem_changed_after_scan):
			fs.filesystem_changed.connect(_on_filesystem_changed_after_scan, CONNECT_ONE_SHOT)
		return
	fs.scan.call_deferred()


func _on_filesystem_changed_after_scan() -> void:
	_request_filesystem_scan()
