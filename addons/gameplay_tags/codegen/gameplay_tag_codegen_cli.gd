@tool
## Command-line entry point for checking generated gameplay tag scripts without writing files.
##
## Intended for CI drift detection. Run from the project root with:
## [codeblock]
## godot --headless --path . --script \
## res://addons/gameplay_tags/codegen/gameplay_tag_codegen_cli.gd -- --check
## [/codeblock]
## The command exits with code [code]0[/code] when the generated [code]Tags[/code] script and all
## namespace scripts match what the plugin would generate, and code [code]1[/code] when files are
## missing, modified, stale or the project settings are invalid. Invalid arguments exit with code
## [code]2[/code]. Nothing is written or deleted.
extends SceneTree

const Codegen := preload("res://addons/gameplay_tags/codegen/gameplay_tag_codegen.gd")


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if not args.has("--check"):
		print(
			"Usage: godot --headless --path <project> --script "
			+ "res://addons/gameplay_tags/codegen/gameplay_tag_codegen_cli.gd -- --check"
		)
		quit(2)
		return

	var result: Dictionary = Codegen.check_project()
	var error: String = String(result.get("error", ""))
	if not error.is_empty():
		print("GameplayTags codegen check failed: %s" % error)
		quit(1)
		return
	if bool(result.get("ok", false)):
		print(
			"GameplayTags generated scripts are up to date (%d file(s))."
			% int(result.get("file_count", 0))
		)
		quit(0)
		return

	print("GameplayTags generated scripts are out of date:")
	_print_list("Missing files", result.get("missing", []))
	_print_list("Modified files", result.get("modified", []))
	_print_list("Stale generated files", result.get("stale", []))
	_print_list("Scan errors", result.get("errors", []))
	print(
		"Run the editor plugin (or Regenerate Gameplay Tags Script) to update them, then commit "
		+ "the generated files."
	)
	quit(1)


func _print_list(title: String, entries: Array) -> void:
	if entries.is_empty():
		return
	print("%s:" % title)
	for entry: Variant in entries:
		print("  - %s" % String(entry))
