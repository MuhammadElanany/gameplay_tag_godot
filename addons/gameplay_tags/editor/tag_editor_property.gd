@tool
## Custom [EditorProperty] providing a lazy-loaded hierarchical dropdown tree and tag pills.
##
## Supports single-tag selection ([code]single_mode = true[/code]) and multi-tag selection
## ([code]single_mode = false[/code]) with in-place filtering and O(1) checkbox updates.[br][br]
## [b]Highlights:[/b][br]
## - The tree is built on the first click only and collapsed to the current selection.[br]
## - Tags that are not registered in [ProjectSettings] are shown in orange (typos, renamed
##   tags).[br]
## - New tags can be registered from the popup (saved to [ProjectSettings] immediately).[br]
## - Rename and delete actions report project usages from [GameplayTagUsageIndex]; renaming
##   rewrites direct generated constants and quoted tag strings in [code].gd[/code],
##   [code].tscn[/code] and [code].tres[/code] files. Both only modify project tags stored in
##   [ProjectSettings]; tags defined in external tag sources are read-only and blocked with a
##   status message naming the source file.[br]
## - A [b]Find Usages...[/b] context action lists every matching file and reference count.[br]
## - Tag buttons and pills use the addon's tag icon
##   ([code]res://addons/gameplay_tags/icon.svg[/code]).[br]
## - The popup flips upwards when there is no room below the button.[br]
## - Pill buttons are pooled and reused instead of being freed and recreated.
extends EditorProperty

const Settings := preload("res://addons/gameplay_tags/core/gameplay_tag_settings.gd")
const UsageIndex := preload("res://addons/gameplay_tags/editor/gameplay_tag_usage_index.gd")
const _ICON := preload("res://addons/gameplay_tags/icon.svg")

## Minimum width of the tag picker popup.
const POPUP_MIN_WIDTH: int = 300
## Height of the tag picker popup.
const POPUP_HEIGHT: int = 380
## Font color for tags that are not registered in Project Settings.
const UNREGISTERED_COLOR := Color(1.0, 0.62, 0.42)
## Font color for error messages in the picker status line.
const ERROR_COLOR := Color(1.0, 0.45, 0.4)
## Font color for success messages in the picker status line.
const SUCCESS_COLOR := Color(0.55, 0.9, 0.6)
## Context menu id for adding a child tag.
const CONTEXT_ADD := 0
## Context menu id for renaming a tag family.
const CONTEXT_RENAME := 1
## Context menu id for deleting a tag family.
const CONTEXT_DELETE := 2
## Context menu id for showing the usage report dialog.
const CONTEXT_FIND_USAGES := 3

var _single_mode: bool = false

var _open_button: Button
var _inline_clear_button: Button
var _pills_container: HFlowContainer
var _pills: Array[Button] = []

var _popup: PopupPanel
var _search_edit: LineEdit
var _new_tag_edit: LineEdit
var _status_label: Label
var _tree: Tree
var _context_menu: PopupMenu
var _rename_dialog: ConfirmationDialog
var _rename_edit: LineEdit
var _delete_dialog: ConfirmationDialog
var _usage_dialog: AcceptDialog
var _usage_text: TextEdit
var _context_tag: StringName = &""
var _pending_rename_tag: StringName = &""
var _pending_delete_tag: StringName = &""
var _new_tag_parent: StringName = &""
var _rename_base_text: String = ""
var _delete_base_text: String = ""

var _selected_set: Dictionary = {} # { StringName: true }
var _item_by_tag: Dictionary = {}  # { StringName: TreeItem }
var _is_updating: bool = false
var _tree_built: bool = false


func _init(single_mode: bool = false) -> void:
	_single_mode = single_mode

	if _single_mode:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		add_child(row)

		_open_button = Button.new()
		_open_button.text = "None (Select Tag...)"
		_open_button.icon = _ICON
		_open_button.add_theme_constant_override("icon_max_width", 16)
		_open_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_open_button.clip_text = true
		_open_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_open_button.pressed.connect(_on_open_button_pressed)
		row.add_child(_open_button)
		add_focusable(_open_button)

		_inline_clear_button = Button.new()
		_inline_clear_button.text = "×"
		_inline_clear_button.tooltip_text = "Clear Tag"
		_inline_clear_button.visible = false
		_inline_clear_button.pressed.connect(_on_clear_all_pressed)
		row.add_child(_inline_clear_button)
	else:
		_open_button = Button.new()
		_open_button.text = "Select Tags..."
		_open_button.icon = _ICON
		_open_button.add_theme_constant_override("icon_max_width", 16)
		_open_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_open_button.clip_text = true
		_open_button.pressed.connect(_on_open_button_pressed)
		add_child(_open_button)
		add_focusable(_open_button)

		_pills_container = HFlowContainer.new()
		_pills_container.add_theme_constant_override("h_separation", 4)
		_pills_container.add_theme_constant_override("v_separation", 4)
		add_child(_pills_container)
		set_bottom_editor(_pills_container)


func _exit_tree() -> void:
	if ProjectSettings.settings_changed.is_connected(_on_project_settings_changed):
		ProjectSettings.settings_changed.disconnect(_on_project_settings_changed)
	if is_instance_valid(_popup):
		_popup.queue_free()


func _update_property() -> void:
	if _is_updating:
		return

	var edited_obj: Object = get_edited_object()
	if not edited_obj:
		return

	_is_updating = true
	_selected_set.clear()

	var raw_val: Variant = edited_obj.get(get_edited_property())

	if _single_mode:
		if raw_val is StringName or raw_val is String:
			var single_tag := StringName(raw_val)
			if single_tag != &"":
				_selected_set[single_tag] = true
		_update_single_display()
	else:
		if raw_val is Array:
			for entry: Variant in raw_val:
				if entry is StringName or entry is String:
					var tag_sn := StringName(entry)
					if tag_sn != &"":
						_selected_set[tag_sn] = true
		_rebuild_pills()

	if _tree_built:
		_sync_tree_checks()

	_is_updating = false


# --- Popup ---

func _on_open_button_pressed() -> void:
	if not _popup:
		_build_popup_ui()

	if not _tree_built:
		_build_tag_tree()
	else:
		_sync_tree_checks()

	_search_edit.clear()
	_new_tag_edit.clear()
	_new_tag_parent = &""
	_new_tag_edit.placeholder_text = "New tag (e.g. State.Debuff.Burning)"
	_status_label.visible = false
	_apply_filter("")

	_show_popup()
	_search_edit.grab_focus()


func _show_popup() -> void:
	# get_screen_position() returns screen coordinates, or viewport coordinates when the editor
	# embeds subwindows. popup() expects exactly those coordinates in both cases.
	var btn_rect := Rect2(_open_button.get_screen_position(), _open_button.size)
	var popup_width: int = maxi(int(btn_rect.size.x), POPUP_MIN_WIDTH)
	var bounds: Rect2i = _get_popup_bounds()

	var pos := Vector2i(int(btn_rect.position.x), int(btn_rect.end.y) + 2)
	# If there is no room below the button, open the menu upwards instead.
	if pos.y + POPUP_HEIGHT > bounds.end.y:
		pos.y = maxi(bounds.position.y, int(btn_rect.position.y) - POPUP_HEIGHT - 2)
	pos.x = clampi(pos.x, bounds.position.x, maxi(bounds.position.x, bounds.end.x - popup_width))

	_popup.popup(Rect2i(pos, Vector2i(popup_width, POPUP_HEIGHT)))


# Available area for the popup: the editor window size when subwindows are embedded,
# otherwise the usable bounds of the screen the editor is on.
func _get_popup_bounds() -> Rect2i:
	var window: Window = get_window()
	if window == null:
		return DisplayServer.screen_get_usable_rect()
	if window.is_embedding_subwindows():
		return Rect2i(Vector2i.ZERO, window.size)
	return DisplayServer.screen_get_usable_rect(window.current_screen)


func _build_popup_ui() -> void:
	_popup = PopupPanel.new()
	add_child(_popup)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.add_theme_constant_override("separation", 6)
	_popup.add_child(vbox)

	var top_bar := HBoxContainer.new()
	vbox.add_child(top_bar)

	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Filter tags..."
	_search_edit.clear_button_enabled = true
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.text_changed.connect(_apply_filter)
	top_bar.add_child(_search_edit)

	var clear_btn := Button.new()
	clear_btn.text = "Clear"
	clear_btn.tooltip_text = "Clear selection"
	clear_btn.pressed.connect(_on_clear_all_pressed)
	top_bar.add_child(clear_btn)

	var tree_viewport := Control.new()
	tree_viewport.custom_minimum_size = Vector2(0, 220)
	tree_viewport.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(tree_viewport)

	_tree = Tree.new()
	_tree.hide_root = true
	_tree.columns = 1
	_tree.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tree.item_edited.connect(_on_tree_item_edited)
	_tree.gui_input.connect(_on_tree_gui_input)
	tree_viewport.add_child(_tree)

	_context_menu = PopupMenu.new()
	_context_menu.add_item("Add", CONTEXT_ADD)
	_context_menu.add_item("Delete", CONTEXT_DELETE)
	_context_menu.add_item("Rename", CONTEXT_RENAME)
	_context_menu.add_item("Find Usages...", CONTEXT_FIND_USAGES)
	_context_menu.id_pressed.connect(_on_context_menu_id_pressed)
	_popup.add_child(_context_menu)

	_rename_dialog = ConfirmationDialog.new()
	_rename_dialog.title = "Rename Gameplay Tag"
	_rename_dialog.ok_button_text = "Rename"
	_rename_dialog.dialog_hide_on_ok = false
	_rename_edit = LineEdit.new()
	_rename_edit.custom_minimum_size = Vector2(300, 0)
	_rename_edit.placeholder_text = "New tag name"
	_rename_edit.text_submitted.connect(_on_rename_submitted)
	_rename_dialog.add_child(_rename_edit)
	_rename_dialog.confirmed.connect(_on_rename_confirmed)
	add_child(_rename_dialog)

	_delete_dialog = ConfirmationDialog.new()
	_delete_dialog.title = "Delete Gameplay Tag"
	_delete_dialog.ok_button_text = "Delete"
	_delete_dialog.dialog_hide_on_ok = false
	_delete_dialog.confirmed.connect(_on_delete_confirmed)
	add_child(_delete_dialog)

	_usage_dialog = AcceptDialog.new()
	_usage_dialog.title = "Gameplay Tag Usages"
	_usage_text = TextEdit.new()
	_usage_text.editable = false
	_usage_text.selecting_enabled = true
	_usage_text.custom_minimum_size = Vector2(620, 360)
	_usage_dialog.add_child(_usage_text)
	add_child(_usage_dialog)

	var add_bar := HBoxContainer.new()
	vbox.add_child(add_bar)

	_new_tag_edit = LineEdit.new()
	_new_tag_edit.placeholder_text = "New tag (e.g. State.Debuff.Burning)"
	_new_tag_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_tag_edit.text_submitted.connect(_on_add_tag_requested)
	add_bar.add_child(_new_tag_edit)

	var add_btn := Button.new()
	add_btn.text = "Add"
	add_btn.tooltip_text = "Register this tag in Project Settings"
	add_btn.pressed.connect(_on_add_tag_requested)
	add_bar.add_child(add_btn)

	_status_label = Label.new()
	_status_label.visible = false
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status_label)

	if not ProjectSettings.settings_changed.is_connected(_on_project_settings_changed):
		ProjectSettings.settings_changed.connect(_on_project_settings_changed)


func _build_tag_tree() -> void:
	_tree.clear()
	_item_by_tag.clear()

	var root: TreeItem = _tree.create_item()
	var sorted_tags: Array = Array(Settings.get_registered_tags())
	sorted_tags.sort()

	var branch_cache: Dictionary = {} # { String: TreeItem }

	for tag_variant: Variant in sorted_tags:
		var parts: PackedStringArray = String(tag_variant).split(".", false)
		var parent_item: TreeItem = root
		var accumulated_path: String = ""

		for i: int in parts.size():
			var part: String = parts[i]
			accumulated_path = part if i == 0 else (accumulated_path + "." + part)
			var tag_sn: StringName = StringName(accumulated_path)

			var item: TreeItem = branch_cache.get(accumulated_path)
			if not item:
				item = _tree.create_item(parent_item)
				item.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
				item.set_editable(0, true)
				item.set_text(0, part)
				item.set_tooltip_text(0, accumulated_path)
				item.set_metadata(0, tag_sn)
				branch_cache[accumulated_path] = item
				_item_by_tag[tag_sn] = item

			item.set_checked(0, _selected_set.has(tag_sn))
			parent_item = item

	_tree_built = true
	_collapse_to_selection()


func _sync_tree_checks() -> void:
	for tag_sn: StringName in _item_by_tag:
		var item: TreeItem = _item_by_tag[tag_sn]
		item.set_checked(0, _selected_set.has(tag_sn))


# Collapses every branch, then expands only the branches that contain a selected tag.
func _collapse_to_selection() -> void:
	if not _tree_built:
		return
	var root: TreeItem = _tree.get_root()
	if not root:
		return

	_set_branches_collapsed(root, true)

	for tag_sn: StringName in _selected_set:
		var item: TreeItem = _item_by_tag.get(tag_sn)
		var ancestor: TreeItem = null
		if item:
			ancestor = item.get_parent()
		while ancestor and ancestor != root:
			ancestor.collapsed = false
			ancestor = ancestor.get_parent()


func _set_branches_collapsed(item: TreeItem, value: bool) -> void:
	var child: TreeItem = item.get_first_child()
	while child:
		if child.get_child_count() > 0:
			child.collapsed = value
			_set_branches_collapsed(child, value)
		child = child.get_next()


# --- Selection ---

func _on_tree_item_edited() -> void:
	if _is_updating:
		return

	var edited: TreeItem = _tree.get_edited()
	if not edited:
		return

	var tag_sn: StringName = edited.get_metadata(0)
	var is_checked: bool = edited.is_checked(0)

	if _single_mode:
		if is_checked:
			for prev_tag: StringName in _selected_set:
				if prev_tag != tag_sn and _item_by_tag.has(prev_tag):
					var prev_item: TreeItem = _item_by_tag[prev_tag]
					prev_item.set_checked(0, false)

			_selected_set.clear()
			_selected_set[tag_sn] = true
			_commit_changes()
			_popup.hide()
		else:
			_selected_set.erase(tag_sn)
			_commit_changes()
	else:
		if is_checked:
			_selected_set[tag_sn] = true
		else:
			_selected_set.erase(tag_sn)
		_commit_changes()


func _on_clear_all_pressed() -> void:
	if _selected_set.is_empty():
		return
	_selected_set.clear()
	if _tree_built:
		_sync_tree_checks()
	_commit_changes()


func _on_add_tag_requested(_submitted_text: String = "") -> void:
	var tag_input: String = Settings.normalize_tag(_new_tag_edit.text)
	var tag: String = tag_input
	if not _new_tag_parent.is_empty():
		if tag_input.contains("."):
			_show_status("Enter one child name without dots.", true)
			return
		tag = "%s.%s" % [String(_new_tag_parent), tag_input]
	if tag.is_empty():
		return

	if not Settings.is_valid_tag(tag):
		_show_status("Invalid tag. Use letters, digits and underscores separated by dots.", true)
		return

	if not Settings.register_tag(tag):
		_show_status("Could not save the tag to Project Settings.", true)
		return

	_new_tag_edit.clear()
	_new_tag_parent = &""
	_new_tag_edit.placeholder_text = "New tag (e.g. State.Debuff.Burning)"
	_build_tag_tree()
	_select_tag(StringName(tag))
	_show_status("Registered '%s'." % tag, false)


func _on_tree_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_RIGHT:
		return
	if mouse_event.pressed:
		# Accepting the press stops the Tree from toggling the checkbox when the right-click
		# lands on the check square (item_edited would otherwise fire). The release event below
		# still arrives and opens the context menu.
		_tree.accept_event()
		return

	# Open on release so the same right-click's release cannot dismiss the popup as an outside click.
	var item: TreeItem = _tree.get_item_at_position(mouse_event.position)
	if not item or item == _tree.get_root():
		return
	_context_tag = StringName(item.get_metadata(0))
	_tree.set_selected(item, 0)
	# get_screen_position() matches the coordinates popup() expects both for native windows and
	# for embedded subwindows (Single Window Mode).
	_context_menu.position = Vector2i(_tree.get_screen_position() + mouse_event.position)
	_context_menu.reset_size()
	_tree.accept_event()
	_context_menu.call_deferred("popup", Rect2i(_context_menu.position, Vector2i.ZERO))


func _on_context_menu_id_pressed(id: int) -> void:
	if _context_tag.is_empty():
		return
	match id:
		CONTEXT_ADD:
			_new_tag_parent = _context_tag
			_new_tag_edit.clear()
			_new_tag_edit.placeholder_text = "Child name under %s" % String(_context_tag)
			_show_status("Enter a child name, then click Add.", false)
			_new_tag_edit.grab_focus.call_deferred()
		CONTEXT_RENAME:
			var tag_path: String = String(_context_tag)
			var source_block: String = _get_source_block_message("rename", tag_path)
			if not source_block.is_empty():
				_show_status(source_block, true)
				return
			var parts := tag_path.split(".", false)
			_rename_edit.text = parts[parts.size() - 1]
			var usage: Dictionary = _scan_usage(tag_path)["usage"]
			var summary: String = UsageIndex.format_usage_summary(usage)
			if int(usage["count"]) > 0:
				summary += (
					"\nRenaming will rewrite direct generated constants and quoted tag strings in "
					+ "those files. Dynamically built names are not updated."
				)
			_rename_base_text = (
				"Rename '%s' and its descendants. Enter a single segment name:\n\n"
				+ "Save open scenes and scripts before renaming; matching files are rewritten on "
				+ "disk.\n\n%s"
			) % [tag_path, summary]
			_pending_rename_tag = _context_tag
			_rename_dialog.dialog_text = _rename_base_text
			_rename_dialog.popup_centered()
			_rename_edit.grab_focus()
			_rename_edit.select_all()
		CONTEXT_DELETE:
			var tag_path: String = String(_context_tag)
			var source_block: String = _get_source_block_message("delete", tag_path)
			if not source_block.is_empty():
				_show_status(source_block, true)
				return
			var usage: Dictionary = _scan_usage(tag_path)["usage"]
			var summary: String = UsageIndex.format_usage_summary(usage)
			var ok_button: Button = _delete_dialog.get_ok_button()
			if int(usage["count"]) > 0:
				_delete_base_text = (
					"Cannot delete '%s' and its descendants: the tag family is still referenced."
					+ "\n\n%s\n\nUse Rename to update direct references, or remove them manually. "
					+ "Use Find Usages... for the file list."
				) % [tag_path, summary]
				ok_button.disabled = true
				ok_button.tooltip_text = (
					"Deletion is blocked while the tag family is referenced in project files."
				)
			else:
				_delete_base_text = "Delete '%s' and all of its descendant tags?\n\n%s" % [tag_path, summary]
				ok_button.disabled = false
				ok_button.tooltip_text = ""
			_pending_delete_tag = _context_tag
			_delete_dialog.dialog_text = _delete_base_text
			_delete_dialog.popup_centered()
		CONTEXT_FIND_USAGES:
			var tag_path: String = String(_context_tag)
			var scan: Dictionary = _scan_usage(tag_path)
			_usage_dialog.title = "Gameplay Tag Usages - %s" % tag_path
			_usage_text.text = UsageIndex.format_usage_details(scan["index"], tag_path)
			_usage_dialog.popup_centered()
			_usage_dialog.get_ok_button().grab_focus.call_deferred()


func _scan_usage(tag_path: String) -> Dictionary:
	var index: Dictionary = UsageIndex.scan_project()
	return {
		"index": index,
		"usage": UsageIndex.get_family_usage(index, tag_path),
	}


func _on_rename_submitted(_text: String) -> void:
	_on_rename_confirmed()


func _on_rename_confirmed() -> void:
	# Enter in the text field and a dialog confirmation can both arrive; process the rename once.
	if _pending_rename_tag.is_empty():
		return
	var old_path: String = String(_pending_rename_tag)
	var source_block: String = _get_source_block_message("rename", old_path)
	if not source_block.is_empty():
		_pending_rename_tag = &""
		_rename_dialog.hide()
		_show_status(source_block, true)
		return
	var new_segment: String = Settings.normalize_tag(_rename_edit.text)
	if new_segment.is_empty() or new_segment.contains(".") or not Settings.is_valid_tag(new_segment):
		var validation_error: String = "Enter a valid single tag name (letters, digits, underscores)."
		_rename_dialog.dialog_text = _rename_base_text + "\n\nError: " + validation_error
		_show_status(validation_error, true)
		return
	var last_dot: int = old_path.rfind(".")
	var parent_path: String = old_path.substr(0, last_dot) if last_dot >= 0 else ""
	var new_path: String = (
		new_segment if parent_path.is_empty() else "%s.%s" % [parent_path, new_segment]
	)
	if new_path == old_path:
		_pending_rename_tag = &""
		_rename_dialog.hide()
		return

	var tags: PackedStringArray = Settings.get_registered_tags()
	var replacements: Dictionary[String, String] = _build_rename_replacements(tags, old_path, new_path)
	if replacements.is_empty():
		var conflict_error: String = (
			"Could not rename: '%s' already exists or no registered tag matches." % new_path
		)
		_rename_dialog.dialog_text = _rename_base_text + "\n\nError: " + conflict_error
		_show_status(conflict_error, true)
		return

	var generated_class: String = String(ProjectSettings.get_setting(
		Settings.SETTING_CLASS_NAME, Settings.DEFAULT_CLASS_NAME
	))
	var include_parents: bool = bool(ProjectSettings.get_setting(
		Settings.SETTING_INCLUDE_PARENTS, true
	))
	var rename_result: Dictionary = UsageIndex.rename_references(
		old_path, new_path, tags, generated_class, include_parents
	)
	var rename_error: String = String(rename_result["error"])
	if not rename_error.is_empty():
		_rename_dialog.dialog_text = _rename_base_text + "\n\nError: " + rename_error
		_show_status(rename_error, true)
		return
	if not _rename_tag_family(old_path, new_path, replacements):
		var restore_result: Dictionary = UsageIndex.restore_files(rename_result["originals"])
		var save_error: String = "Could not rename: the new tag path could not be saved."
		var restore_error: String = String(restore_result["error"])
		if not restore_error.is_empty():
			save_error += " Failed to restore rewritten files: %s" % restore_error
		_rename_dialog.dialog_text = _rename_base_text + "\n\nError: " + save_error
		_show_status(save_error, true)
		return

	_pending_rename_tag = &""
	_rename_dialog.hide()
	var selected_tags: Array[StringName] = []
	for tag_variant: Variant in _selected_set.keys():
		var selected: String = String(tag_variant)
		if selected == old_path or selected.begins_with(old_path + "."):
			selected = new_path + selected.substr(old_path.length())
			selected_tags.append(StringName(selected))
			_selected_set.erase(tag_variant)
	for renamed_tag: StringName in selected_tags:
		_selected_set[renamed_tag] = true
	_refresh_tag_tree()
	var changed_count: int = (rename_result["changed"] as Array).size()
	var status: String = "Renamed '%s' to '%s'." % [old_path, new_path]
	if changed_count > 0:
		status += " Rewrote references in %d file(s)." % changed_count
	var scan_errors: Array = rename_result["scan_errors"]
	if not scan_errors.is_empty():
		status += " %d note(s) during scan; see Find Usages... for details." % scan_errors.size()
	_show_status(status, false)


func _on_delete_confirmed() -> void:
	if _pending_delete_tag.is_empty():
		return
	var deleted_path: String = String(_pending_delete_tag)
	var source_block: String = _get_source_block_message("delete", deleted_path)
	if not source_block.is_empty():
		_pending_delete_tag = &""
		_delete_dialog.hide()
		_show_status(source_block, true)
		return
	var usage: Dictionary = _scan_usage(deleted_path)["usage"]
	if int(usage["count"]) > 0:
		var summary: String = UsageIndex.format_usage_summary(usage)
		_delete_base_text = (
			"Cannot delete '%s' and its descendants: the tag family is still referenced."
			+ "\n\n%s\n\nUse Rename to update direct references, or remove them manually. "
			+ "Use Find Usages... for the file list."
		) % [deleted_path, summary]
		_delete_dialog.dialog_text = _delete_base_text
		_delete_dialog.get_ok_button().disabled = true
		_delete_dialog.get_ok_button().tooltip_text = (
			"Deletion is blocked while the tag family is referenced in project files."
		)
		return
	if not _delete_tag_family(deleted_path):
		var delete_error: String = "Could not delete the tag family from Project Settings."
		_delete_dialog.dialog_text = _delete_base_text + "\n\nError: " + delete_error
		_show_status(delete_error, true)
		return
	_pending_delete_tag = &""
	_delete_dialog.hide()
	for selected_variant: Variant in _selected_set.keys():
		var selected: String = String(selected_variant)
		if selected == deleted_path or selected.begins_with(deleted_path + "."):
			_selected_set.erase(selected_variant)
	_refresh_tag_tree()
	_show_status("Deleted '%s' and its descendants." % deleted_path, false)


func _build_rename_replacements(
		tags: PackedStringArray,
		old_path: String,
		new_path: String
) -> Dictionary[String, String]:
	var replacements: Dictionary[String, String] = {}
	for tag: String in tags:
		if tag == old_path or tag.begins_with(old_path + "."):
			replacements[tag] = new_path + tag.substr(old_path.length())
	if replacements.is_empty():
		return replacements
	replacements[old_path] = new_path
	var renamed_values: Dictionary = {}
	for value: String in replacements.values():
		renamed_values[value] = true
	for tag: String in tags:
		if renamed_values.has(tag) and not replacements.has(tag):
			return {}
	return replacements


func _rename_tag_family(
		old_path: String,
		new_path: String,
		replacements: Dictionary[String, String] = {}
) -> bool:
	if not _find_source_tag_in_family(old_path).is_empty():
		return false
	var tags: PackedStringArray = Settings.get_local_registered_tags()
	if replacements.is_empty():
		replacements = _build_rename_replacements(Settings.get_registered_tags(), old_path, new_path)
	if replacements.is_empty():
		return false
	var renamed_tags := PackedStringArray()
	for tag: String in tags:
		renamed_tags.append(replacements.get(tag, tag))
	var original_tags: PackedStringArray = tags.duplicate()
	var original_redirects: Dictionary = ProjectSettings.get_setting(
		Settings.SETTING_REDIRECTS, {}
	).duplicate()
	ProjectSettings.set_setting(Settings.SETTING_TAGS, renamed_tags)
	var redirects: Dictionary = original_redirects.duplicate()
	for old_tag: String in replacements:
		redirects[old_tag] = replacements[old_tag]
	ProjectSettings.set_setting(Settings.SETTING_REDIRECTS, redirects)
	Settings.invalidate_cache()
	var save_error: Error = ProjectSettings.save()
	if save_error != OK:
		ProjectSettings.set_setting(Settings.SETTING_TAGS, original_tags)
		ProjectSettings.set_setting(Settings.SETTING_REDIRECTS, original_redirects)
		Settings.invalidate_cache()
		return false
	return true


func _delete_tag_family(tag_path: String) -> bool:
	if not _find_source_tag_in_family(tag_path).is_empty():
		return false
	var tags: PackedStringArray = Settings.get_local_registered_tags()
	var remaining := PackedStringArray()
	var removed: bool = false
	for tag: String in tags:
		if tag == tag_path or tag.begins_with(tag_path + "."):
			removed = true
		else:
			remaining.append(tag)
	if not removed:
		return false
	var original_tags: PackedStringArray = tags.duplicate()
	var original_redirects: Dictionary = ProjectSettings.get_setting(
		Settings.SETTING_REDIRECTS, {}
	).duplicate()
	var redirects: Dictionary = _strip_redirects_for_family(original_redirects, tag_path)
	ProjectSettings.set_setting(Settings.SETTING_TAGS, remaining)
	if redirects != original_redirects:
		ProjectSettings.set_setting(Settings.SETTING_REDIRECTS, redirects)
	Settings.invalidate_cache()
	var save_error: Error = ProjectSettings.save()
	if save_error != OK:
		ProjectSettings.set_setting(Settings.SETTING_TAGS, original_tags)
		ProjectSettings.set_setting(Settings.SETTING_REDIRECTS, original_redirects)
		Settings.invalidate_cache()
		return false
	return true


func _strip_redirects_for_family(redirects: Dictionary, tag_path: String) -> Dictionary:
	var cleaned: Dictionary = {}
	for old_variant: Variant in redirects:
		var old_name: String = Settings.normalize_tag(str(old_variant))
		var new_name: String = Settings.normalize_tag(str(redirects[old_variant]))
		if _is_same_or_descendant(old_name, tag_path) or _is_same_or_descendant(new_name, tag_path):
			continue
		cleaned[old_variant] = redirects[old_variant]
	return cleaned


func _is_same_or_descendant(candidate: String, tag_path: String) -> bool:
	return candidate == tag_path or candidate.begins_with(tag_path + ".")


func _find_source_tag_in_family(tag_path: String) -> String:
	for source_tag: String in Settings.get_source_defined_tags():
		if _is_same_or_descendant(source_tag, tag_path):
			return source_tag
	return ""


func _get_source_block_message(action: String, tag_path: String) -> String:
	var source_tag: String = _find_source_tag_in_family(tag_path)
	if source_tag.is_empty():
		return ""
	var source_path: String = Settings.get_external_tag_source(source_tag)
	var origin: String = (
		("external tag source '%s'" % source_path)
		if not source_path.is_empty()
		else "an external tag source"
	)
	if source_tag == tag_path:
		return (
			"Cannot %s '%s': it is defined in %s. Edit the source file instead."
			% [action, tag_path, origin]
		)
	return (
		"Cannot %s '%s': '%s' in this tag family is defined in %s. Edit the source file instead."
		% [
			action,
			tag_path,
			source_tag,
			origin,
		]
	)


func _refresh_tag_tree() -> void:
	_tree_built = false
	_build_tag_tree()
	_sync_tree_checks()
	_commit_changes()
	_apply_filter(_search_edit.text)


func _select_tag(tag_sn: StringName) -> void:
	if _single_mode:
		_selected_set.clear()
	_selected_set[tag_sn] = true

	_sync_tree_checks()
	_collapse_to_selection()
	_commit_changes()

	if _single_mode:
		_popup.hide()


func _show_status(text: String, is_error: bool) -> void:
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", ERROR_COLOR if is_error else SUCCESS_COLOR)
	_status_label.visible = true


func _commit_changes() -> void:
	_is_updating = true

	if _single_mode:
		var chosen: StringName = &""
		if not _selected_set.is_empty():
			chosen = StringName(_selected_set.keys()[0])
		_update_single_display()
		emit_changed(get_edited_property(), chosen)
	else:
		var result: Array[StringName] = []
		for tag_variant: Variant in _selected_set.keys():
			result.append(StringName(tag_variant))
		result.sort()
		_rebuild_pills()
		emit_changed(get_edited_property(), result)

	_is_updating = false


# --- Display ---

func _update_single_display() -> void:
	if _selected_set.is_empty():
		_open_button.text = "None (Select Tag...)"
		_open_button.tooltip_text = ""
		_inline_clear_button.visible = false
		_apply_registered_style(_open_button, true)
		return

	var chosen: StringName = StringName(_selected_set.keys()[0])
	var registered: bool = Settings.get_registered_lookup().has(chosen)
	_open_button.text = String(chosen)
	_open_button.tooltip_text = (
		String(chosen)
		if registered
		else "%s\n(not registered in Project Settings)" % String(chosen)
	)
	_inline_clear_button.visible = true
	_apply_registered_style(_open_button, registered)


func _rebuild_pills() -> void:
	var count: int = _selected_set.size()
	_open_button.text = "Select Tags... (%d)" % count if count > 0 else "Select Tags..."
	_pills_container.visible = count > 0

	var sorted_keys: Array = _selected_set.keys()
	sorted_keys.sort()
	var lookup: Dictionary = Settings.get_registered_lookup()

	for i: int in sorted_keys.size():
		var tag_sn: StringName = sorted_keys[i]
		var registered: bool = lookup.has(tag_sn)
		var pill: Button = _get_or_create_pill(i)
		pill.visible = true
		pill.set_meta(&"tag", tag_sn)
		pill.text = "%s  ×" % String(tag_sn)
		pill.tooltip_text = "Click to remove %s" % String(tag_sn)
		if not registered:
			pill.tooltip_text += "\n(not registered in Project Settings)"
		_apply_registered_style(pill, registered)

	# Extra pills are hidden instead of freed and are reused if the tag count grows again.
	for i: int in range(sorted_keys.size(), _pills.size()):
		_pills[i].visible = false


func _get_or_create_pill(index: int) -> Button:
	while _pills.size() <= index:
		var pill := Button.new()
		pill.icon = _ICON
		pill.add_theme_constant_override("icon_max_width", 12)
		pill.add_theme_font_size_override("font_size", 11)
		pill.pressed.connect(_on_pill_pressed.bind(pill))
		_pills_container.add_child(pill)
		_pills.append(pill)
	return _pills[index]


func _on_pill_pressed(pill: Button) -> void:
	var tag_sn: StringName = pill.get_meta(&"tag", &"")
	if tag_sn == &"":
		return
	_selected_set.erase(tag_sn)
	if _tree_built and _item_by_tag.has(tag_sn):
		var item: TreeItem = _item_by_tag[tag_sn]
		item.set_checked(0, false)
	_commit_changes()


func _apply_registered_style(button: Button, registered: bool) -> void:
	if registered:
		button.remove_theme_color_override("font_color")
		button.remove_theme_color_override("font_hover_color")
	else:
		button.add_theme_color_override("font_color", UNREGISTERED_COLOR)
		button.add_theme_color_override("font_hover_color", UNREGISTERED_COLOR)


# --- Filtering ---

func _apply_filter(query: String) -> void:
	if not _tree_built or not _tree.get_root():
		return
	var q: String = query.strip_edges().to_lower()
	_filter_recursive(_tree.get_root(), q)
	if q.is_empty():
		_collapse_to_selection()


func _filter_recursive(item: TreeItem, query: String) -> bool:
	var any_child_visible: bool = false
	var child: TreeItem = item.get_first_child()
	while child:
		if _filter_recursive(child, query):
			any_child_visible = true
		child = child.get_next()

	if item == _tree.get_root():
		return true

	if query.is_empty():
		item.visible = true
		return true

	var full_tag: String = String(item.get_metadata(0)).to_lower()
	var matches: bool = full_tag.contains(query) or any_child_visible
	item.visible = matches
	if any_child_visible:
		item.collapsed = false
	return matches


func _on_project_settings_changed() -> void:
	_tree_built = false
	# When the popup is open (for example after adding a new tag), rebuild the tree immediately
	# and keep the current filter text.
	if is_instance_valid(_popup) and _popup.visible:
		_build_tag_tree()
		_apply_filter(_search_edit.text)
