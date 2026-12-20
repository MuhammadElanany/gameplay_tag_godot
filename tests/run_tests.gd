extends SceneTree
## Headless regression test runner for the Gameplay Tags addon.
##
## Run from the repository root:
## [codeblock]
## godot --headless --path . --script res://tests/run_tests.gd
## [/codeblock]
## Each case is copied into an isolated temporary Godot project together with the addon and run in
## a child Godot process, so the repository working tree is never modified.

const _ADDON_PATH := "res://addons/gameplay_tags"
const _CASES_PATH := "res://tests/cases"
const _CLI_PATH := "res://addons/gameplay_tags/codegen/gameplay_tag_codegen_cli.gd"
const _FIXTURE_SUFFIX := ".fixture"

var _failures: Array[String] = []
var _checks: int = 0
var _temp_root: String = ""


func _init() -> void:
	_temp_root = OS.get_temp_dir().path_join(
		"gameplay_tags_tests_%d" % int(Time.get_unix_time_from_system() * 1000.0)
	)
	print("Gameplay Tags regression tests")
	_run_defaults_case()
	_run_verify_case()
	_run_picker_case()
	if _failures.is_empty():
		_remove_tree(_temp_root)
		print("\nALL %d CHECKS PASSED" % _checks)
		quit(0)
	else:
		print("\n%d CHECK(S) FAILED; temporary projects kept at %s" % [_failures.size(), _temp_root])
		for failure: String in _failures:
			print("  - ", failure)
		quit(1)


func _run_defaults_case() -> void:
	var project_dir: String = _prepare_project("defaults", false)
	_check_command(project_dir, PackedStringArray(["--import"]), 0, "defaults: project imports")
	_check_command(
		project_dir,
		PackedStringArray(["--script", "res://generate_defaults.gd"]),
		0,
		"defaults: generator writes the default tag scripts",
		"current: true"
	)
	_check_generated_match(project_dir)
	_check_command(
		project_dir,
		PackedStringArray(["--script", _CLI_PATH, "--", "--check"]),
		0,
		"defaults: CLI --check reports generated scripts up to date",
		"up to date"
	)
	_check_command(
		project_dir,
		PackedStringArray(["--script", _CLI_PATH]),
		2,
		"defaults: CLI without --check exits with code 2",
		"Usage:"
	)
	var modified_path: String = project_dir.path_join("addons/gameplay_tags/generated/tags.gd")
	var drifted: String = FileAccess.get_file_as_string(modified_path) + "# drift\n"
	var writer: FileAccess = FileAccess.open(modified_path, FileAccess.WRITE)
	if writer == null:
		_fail("defaults: cannot modify temporary generated script", modified_path)
		return
	writer.store_string(drifted)
	writer.close()
	_check_command(
		project_dir,
		PackedStringArray(["--script", _CLI_PATH, "--", "--check"]),
		1,
		"defaults: CLI --check detects a modified generated script",
		"out of date"
	)
	_check_condition(
		FileAccess.get_file_as_string(modified_path) == drifted,
		"defaults: CLI --check does not write files"
	)


func _run_verify_case() -> void:
	var project_dir: String = _prepare_project("verify")
	_check_command(project_dir, PackedStringArray(["--import"]), 0, "verify: project imports")
	_check_command(
		project_dir,
		PackedStringArray(["--script", "res://addons/other_plugin/check_compile.gd"]),
		0,
		"verify: every addon script loads",
		"failures=0"
	)
	_check_command(
		project_dir,
		PackedStringArray(["--script", "res://addons/other_plugin/test_fixes.gd"]),
		0,
		"verify: core and usage-index regression tests pass",
		"RESULT failures=0"
	)


func _run_picker_case() -> void:
	var project_dir: String = _prepare_project("picker")
	_check_command(project_dir, PackedStringArray(["--import"]), 0, "picker: project imports")
	_check_command(
		project_dir,
		PackedStringArray([
			"--editor",
			"--script",
			"res://addons/other_plugin/test_picker.gd",
			"--quit-after",
			"3",
		]),
		0,
		"picker: rename and delete source-tag guards pass in editor mode",
		"RESULT failures=0"
	)


func _prepare_project(case_name: String, include_generated: bool = true) -> String:
	var project_dir: String = _temp_root.path_join(case_name)
	_copy_tree(_CASES_PATH.path_join(case_name), project_dir, true, false)
	_copy_tree(
		_ADDON_PATH, project_dir.path_join("addons/gameplay_tags"), false, not include_generated
	)
	return project_dir


func _check_command(
	project_dir: String,
	args: PackedStringArray,
	expected_code: int,
	label: String,
	must_contain: String = ""
) -> void:
	var result: Dictionary = _run_godot(project_dir, args)
	var text: String = String(result["text"])
	var code: int = int(result["code"])
	var ok: bool = code == expected_code and (must_contain.is_empty() or text.contains(must_contain))
	if ok:
		_checks += 1
		print("PASS: ", label)
		return
	var reason: String = "exit %d, expected %d" % [code, expected_code]
	if not must_contain.is_empty():
		reason += ", missing '%s'" % must_contain
	_failures.append("%s (%s)" % [label, reason])
	print("FAIL: %s (%s)" % [label, reason])
	print("--- output ---")
	print(text.strip_edges())
	print("--------------")


func _check_condition(condition: bool, label: String, detail: String = "") -> void:
	if condition:
		_checks += 1
		print("PASS: ", label)
		return
	_fail(label, detail)


func _check_generated_match(project_dir: String) -> void:
	var repo_dir: String = ProjectSettings.globalize_path(_ADDON_PATH.path_join("generated"))
	var temp_dir: String = project_dir.path_join("addons/gameplay_tags/generated")
	var repo_files: Dictionary = _read_gd_files(repo_dir)
	var temp_files: Dictionary = _read_gd_files(temp_dir)
	var ok: bool = not repo_files.is_empty() and repo_files.size() == temp_files.size()
	var detail: String = ""
	if ok:
		for rel: String in repo_files:
			if not temp_files.has(rel):
				ok = false
				detail = "missing %s" % rel
				break
			if String(repo_files[rel]) != String(temp_files[rel]):
				ok = false
				detail = "content differs: %s" % rel
				break
	elif repo_files.is_empty():
		detail = "no .gd files in repository generated/"
	else:
		detail = "file count differs (%d in repository, %d generated)" % [
			repo_files.size(), temp_files.size()
		]
	_check_condition(
		ok,
		"defaults: shipped generated/ scripts match fresh generation (%d files)" % repo_files.size(),
		detail
	)


func _run_godot(project_dir: String, args: PackedStringArray) -> Dictionary:
	var full_args := PackedStringArray(["--headless", "--path", project_dir])
	full_args.append_array(args)
	var output: Array = []
	var code: int = OS.execute(OS.get_executable_path(), full_args, output, true)
	var text: String = ""
	for chunk: Variant in output:
		text += String(chunk)
	return {"code": code, "text": text}


func _copy_tree(
	src: String,
	dst: String,
	strip_fixture_suffix: bool,
	skip_generated: bool
) -> void:
	var err: Error = DirAccess.make_dir_recursive_absolute(dst)
	if err != OK and err != ERR_ALREADY_EXISTS:
		_fail("cannot create directory", dst)
		return
	var dir: DirAccess = DirAccess.open(src)
	if dir == null:
		_fail("cannot open directory", src)
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if not entry.begins_with(".") and not entry.ends_with(".uid") and not entry.ends_with(".import"):
			var child_src: String = src.path_join(entry)
			if dir.current_is_dir():
				if not (skip_generated and entry == "generated"):
					_copy_tree(child_src, dst.path_join(entry), strip_fixture_suffix, skip_generated)
			else:
				var target_name: String = entry
				if strip_fixture_suffix and entry.ends_with(_FIXTURE_SUFFIX):
					target_name = entry.trim_suffix(_FIXTURE_SUFFIX)
				_copy_file(child_src, dst.path_join(target_name))
		entry = dir.get_next()
	dir.list_dir_end()


func _copy_file(src: String, dst: String) -> void:
	var input: FileAccess = FileAccess.open(src, FileAccess.READ)
	if input == null:
		_fail("cannot read file", src)
		return
	var bytes: PackedByteArray = input.get_buffer(input.get_length())
	input.close()
	var output: FileAccess = FileAccess.open(dst, FileAccess.WRITE)
	if output == null:
		_fail("cannot write file", dst)
		return
	output.store_buffer(bytes)
	output.close()


func _read_gd_files(root: String) -> Dictionary:
	var files: Dictionary = {}
	_collect_gd_files(root, "", files)
	return files


func _collect_gd_files(root: String, rel_dir: String, files: Dictionary) -> void:
	var current_dir: String = root if rel_dir.is_empty() else root.path_join(rel_dir)
	var dir: DirAccess = DirAccess.open(current_dir)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if not entry.begins_with("."):
			var rel: String = entry if rel_dir.is_empty() else rel_dir.path_join(entry)
			if dir.current_is_dir():
				_collect_gd_files(root, rel, files)
			elif entry.ends_with(".gd"):
				files[rel] = FileAccess.get_file_as_string(current_dir.path_join(entry))
		entry = dir.get_next()
	dir.list_dir_end()


func _remove_tree(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var full: String = path.path_join(entry)
			if dir.current_is_dir():
				_remove_tree(full)
			else:
				DirAccess.remove_absolute(full)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)


func _fail(message: String, detail: String = "") -> void:
	var full: String = message if detail.is_empty() else "%s: %s" % [message, detail]
	_failures.append(full)
	print("FAIL: ", full)
