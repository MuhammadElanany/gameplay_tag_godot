@tool
## Editor-only index of gameplay-tag references in project files.
##
## Scans text-based project files ([code].gd[/code], [code].tscn[/code] and [code].tres[/code])
## for two kinds of references:
## - [b]Generated constants[/b]: expressions such as [code]Tags.State.Debuff.STUNNED[/code],
##   [code]Tags.State.Debuff.SELF[/code] or a namespace constant like [code]Tags.State[/code].
## - [b]Quoted tags[/b]: string or [StringName] literals such as
##   [code]&"State.Debuff.Stunned"[/code],
##   [code]"State.Dead"[/code] or single-segment root tags like [code]&"State"[/code].
##
## The Inspector tag picker uses this index to report usages before renaming or deleting a tag and
## to rewrite direct references when a tag family is renamed. The [code]res://addons/[/code] folder
## and the files listed in [constant GameplayTagSettings.SETTING_TAG_SOURCES] are skipped, and every
## file starting with the auto-generated header is ignored, so generated scripts, external tag
## tables and documentation examples are never counted or rewritten.[br][br]
## [b]Limits:[/b] references are matched syntactically, not type-checked. Local aliases such as
## [code]var t = Tags.State[/code] followed by [code]t.Dead[/code], dynamically built strings, and
## references in files with unsupported extensions are not detected. The index is generated on
## demand and is never cached.
extends RefCounted

const Settings := preload("res://addons/gameplay_tags/core/gameplay_tag_settings.gd")
const Codegen := preload("res://addons/gameplay_tags/codegen/gameplay_tag_codegen.gd")

## File extensions scanned for tag references: GDScript and text scenes/resources.
const SCAN_EXTENSIONS: Array[String] = ["gd", "tscn", "tres"]
## Folder names skipped while scanning the project tree.
const SKIP_DIRECTORIES: Array[String] = [".godot", ".git", ".import", "node_modules"]
## Folder excluded from the index so addon/plugin code is not counted or rewritten.
const ADDONS_DIRECTORY := "res://addons"
## Files larger than this are skipped instead of being loaded as one string.
const MAX_FILE_BYTES: int = 16 * 1024 * 1024
## Matches an optional [code]&[/code] prefix and a quoted dotted or single-segment tag name.
## Group 2 is the tag.
const RAW_TAG_PATTERN := "&?([\"'])([A-Za-z0-9_]+(?:\\.[A-Za-z0-9_]+)*)\\1"


## Scans the project and returns a usage index.
##
## The returned dictionary contains:
## - [code]tags[/code]: tag path to [code]{"file_counts": { path: int }, "count": int,
##   "constant_count": int, "raw_count": int}[/code].
## - [code]files[/code]: file path to [code]{"tags": { tag_path: true }, "count": int}[/code].
## - [code]errors[/code]: non-fatal scan notes ([Array] of [String]).
## - [code]generated_class[/code]: class name used for constant scanning.[br][br]
## When [param tags] is empty, the project's registered tags and
## [constant GameplayTagSettings.SETTING_INCLUDE_PARENTS] setting are used. When
## [param generated_class] is empty, the project's generated class name setting is used. Passing
## explicit values is mainly useful for tests.
static func scan_project(
		tags: PackedStringArray = PackedStringArray(),
		generated_class: String = "",
		include_parents: bool = true
) -> Dictionary:
	if tags.is_empty():
		tags = Settings.get_registered_tags()
		include_parents = bool(ProjectSettings.get_setting(Settings.SETTING_INCLUDE_PARENTS, true))
	if generated_class.is_empty():
		generated_class = String(ProjectSettings.get_setting(
			Settings.SETTING_CLASS_NAME, Settings.DEFAULT_CLASS_NAME
		))

	var expression_map: Dictionary = Codegen.build_expression_map(
		tags, generated_class, include_parents
	)
	var index: Dictionary = {
		"tags": {},
		"files": {},
		"errors": [],
		"generated_class": generated_class,
	}
	var constant_pattern: String = (
		"(?<![A-Za-z0-9_])%s(?:\\.[A-Za-z_][A-Za-z0-9_]*)+"
		% _escape_regex(generated_class)
	)
	var context: Dictionary = {
		"index": index,
		"constant_regex": RegEx.create_from_string(constant_pattern),
		"raw_regex": RegEx.create_from_string(RAW_TAG_PATTERN),
		"expressions": expression_map["expressions"],
		"lookup": _build_lookup(tags),
		"source_files": _build_source_file_set(),
	}
	_scan_directory("res://", context)
	var errors: Array = index["errors"]
	errors.sort()
	return index


## Returns aggregated usages for [param tag_path] and all of its descendants from a [method
## scan_project] result. The returned dictionary contains [code]files[/code] (sorted [Array] of
## paths), [code]file_counts[/code] ([Dictionary] path to reference count), [code]file_count[/code],
## [code]count[/code], [code]constant_count[/code] and [code]raw_count[/code].
static func get_family_usage(index: Dictionary, tag_path: String) -> Dictionary:
	var file_counts: Dictionary = {}
	var count: int = 0
	var constant_count: int = 0
	var raw_count: int = 0
	var tags: Dictionary = index.get("tags", {})

	for tag_variant: Variant in tags:
		var tag_name: String = String(tag_variant)
		if tag_name != tag_path and not tag_name.begins_with(tag_path + "."):
			continue
		var entry: Dictionary = tags[tag_variant]
		count += int(entry["count"])
		constant_count += int(entry["constant_count"])
		raw_count += int(entry["raw_count"])
		var entry_files: Dictionary = entry["file_counts"]
		for file_variant: Variant in entry_files:
			var file_path: String = String(file_variant)
			file_counts[file_path] = int(file_counts.get(file_path, 0)) + int(entry_files[file_variant])

	var files: Array[String] = []
	for file_variant: Variant in file_counts:
		files.append(String(file_variant))
	files.sort()
	return {
		"files": files,
		"file_counts": file_counts,
		"file_count": files.size(),
		"count": count,
		"constant_count": constant_count,
		"raw_count": raw_count,
	}


## Returns a one-line English summary suitable for a dialog or tooltip.
static func format_usage_summary(usage: Dictionary) -> String:
	var count: int = int(usage.get("count", 0))
	if count == 0:
		return "Not referenced by a generated constant or quoted tag string in project files."
	return "%d reference(s) across %d file(s) (%d constant, %d quoted tag)." % [
		count,
		int(usage.get("file_count", 0)),
		int(usage.get("constant_count", 0)),
		int(usage.get("raw_count", 0)),
	]


## Formats a multi-line report of [param tag_path] usages from [param index], including per-file
## reference counts and non-fatal scan notes. Used by the Inspector's "Find Usages..." dialog.
static func format_usage_details(index: Dictionary, tag_path: String) -> String:
	var usage: Dictionary = get_family_usage(index, tag_path)
	var lines: Array[String] = [
		"Tag: %s" % tag_path,
		format_usage_summary(usage),
	]
	if int(usage["count"]) > 0:
		lines.append("")
		var files: Array = usage["files"]
		var file_counts: Dictionary = usage["file_counts"]
		for file_variant: Variant in files:
			var file_path: String = String(file_variant)
			lines.append("%s (%d)" % [file_path, int(file_counts[file_path])])
	var notes: Array = index.get("errors", [])
	if not notes.is_empty():
		lines.append("")
		lines.append("Scan notes:")
		for note_variant: Variant in notes:
			lines.append("- %s" % String(note_variant))
	return "\n".join(PackedStringArray(lines))


## Rewrites direct references from the [param old_path] tag family to [param new_path] in project
## files and returns a result dictionary with [code]error[/code] ([String]), [code]changed[/code]
## (sorted [Array] of paths), [code]originals[/code] (path to previous content, used for rollback
## if saving ProjectSettings fails) and [code]scan_errors[/code] ([Array] of notes).[br][br]
## Rewriting covers:
## - The generated constant expression for the renamed namespace (prefix replacement updates
##   [code]SELF[/code] and descendant constants) or the renamed leaf constant.
## - Exact quoted tag strings ([code]&"Old.Path"[/code], [code]"Old.Path"[/code], single-quoted
##   variants, every renamed descendant and every parent prefix inside the renamed family).[br][br]
## Files are replaced atomically. If any write fails, files already changed in this call are
## restored from their originals before returning an error. When [param tags] is empty, the current
## project settings supply the tags, class name and parent generation flag.
static func rename_references(
		old_path: String,
		new_path: String,
		tags: PackedStringArray = PackedStringArray(),
		generated_class: String = "",
		include_parents: bool = true
) -> Dictionary:
	var changed: Array[String] = []
	var scan_errors: Array[String] = []
	var result: Dictionary = {
		"error": "",
		"changed": changed,
		"originals": {},
		"scan_errors": scan_errors,
	}
	if old_path.is_empty() or new_path.is_empty() or old_path == new_path:
		result["error"] = "GameplayTags: Invalid rename from '%s' to '%s'." % [old_path, new_path]
		return result

	if tags.is_empty():
		tags = Settings.get_registered_tags()
		include_parents = bool(ProjectSettings.get_setting(Settings.SETTING_INCLUDE_PARENTS, true))
	if generated_class.is_empty():
		generated_class = String(ProjectSettings.get_setting(
			Settings.SETTING_CLASS_NAME, Settings.DEFAULT_CLASS_NAME
		))

	var new_tags := PackedStringArray()
	var tag_map: Dictionary = {}
	var family_prefixes: Array[String] = []
	for tag: String in tags:
		if tag == old_path or tag.begins_with(old_path + "."):
			var renamed_tag: String = new_path + tag.substr(old_path.length())
			new_tags.append(renamed_tag)
			tag_map[tag] = renamed_tag
			var prefix: String = tag
			while true:
				var dot_index: int = prefix.rfind(".")
				if dot_index <= 0:
					break
				prefix = prefix.substr(0, dot_index)
				if prefix.length() <= old_path.length():
					break
				if not family_prefixes.has(prefix):
					family_prefixes.append(prefix)
		else:
			new_tags.append(tag)
	if tag_map.is_empty():
		result["error"] = "GameplayTags: No registered tag starts with '%s'." % old_path
		return result
	for prefix: String in family_prefixes:
		if not tag_map.has(prefix):
			tag_map[prefix] = new_path + prefix.substr(old_path.length())
	tag_map[old_path] = new_path

	var old_expressions: Dictionary = Codegen.build_expression_map(
		tags, generated_class, include_parents
	)
	var new_expressions: Dictionary = Codegen.build_expression_map(
		new_tags, generated_class, include_parents
	)
	var expression_map: Dictionary = {}
	if old_expressions["namespaces"].has(old_path):
		var old_expression: String = String(old_expressions["namespaces"][old_path])
		if not new_expressions["namespaces"].has(new_path):
			result["error"] = (
				"GameplayTags: Could not resolve the new namespace expression for '%s'."
				% new_path
			)
			return result
		var new_expression: String = String(new_expressions["namespaces"][new_path])
		if old_expression != new_expression:
			expression_map[old_expression] = new_expression
	elif old_expressions["leaves"].has(old_path):
		var old_expression: String = String(old_expressions["leaves"][old_path])
		if not new_expressions["leaves"].has(new_path):
			result["error"] = (
				"GameplayTags: Could not resolve the new constant expression for '%s'."
				% new_path
			)
			return result
		var new_expression: String = String(new_expressions["leaves"][new_path])
		if old_expression != new_expression:
			expression_map[old_expression] = new_expression
	else:
		result["error"] = "GameplayTags: '%s' does not generate a constant expression." % old_path
		return result

	var context: Dictionary = {
		"tag_map": tag_map,
		"expression_map": expression_map,
		"result": result,
		"source_files": _build_source_file_set(),
	}
	_rewrite_directory("res://", context)
	changed.sort()
	return result


## Restores files from an [param originals] map (path to content) returned by
## [method rename_references]. Used when ProjectSettings cannot be saved after references were
## rewritten. Returns [code]{"error": String, "errors": Array[String]}[/code]; [code]error[/code]
## is empty on success.
static func restore_files(originals: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	for path_variant: Variant in originals:
		var path: String = String(path_variant)
		var write_error: Error = Codegen.write_text_atomic(path, String(originals[path_variant]))
		if write_error != OK:
			errors.append("Could not restore '%s' (Error: %d)." % [path, write_error])
	return {
		"error": "\n".join(PackedStringArray(errors)),
		"errors": errors,
	}


static func _build_lookup(tags: PackedStringArray) -> Dictionary:
	var lookup: Dictionary = {}
	for tag: String in tags:
		var accumulated: String = ""
		for part: String in tag.split(".", false):
			accumulated = part if accumulated.is_empty() else (accumulated + "." + part)
			lookup[StringName(accumulated)] = true
	return lookup


static func _build_source_file_set() -> Dictionary:
	var source_files: Dictionary = {}
	for path: String in Settings.get_tag_sources():
		var stripped: String = path.strip_edges()
		if stripped.is_empty():
			continue
		source_files[stripped] = true
		source_files[stripped.simplify_path()] = true
	return source_files


static func _is_source_file(path: String, context: Dictionary) -> bool:
	var source_files: Dictionary = context.get("source_files", {})
	return source_files.has(path) or source_files.has(path.simplify_path())


static func _scan_directory(path: String, context: Dictionary) -> void:
	if _should_skip_directory(path):
		return
	var index: Dictionary = context["index"]
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		var errors: Array = index["errors"]
		errors.append("Could not open folder '%s'." % path)
		return
	dir.include_hidden = false
	dir.include_navigational = false
	for dir_name: String in dir.get_directories():
		_scan_directory(path.path_join(dir_name), context)
	for file_name: String in dir.get_files():
		if not SCAN_EXTENSIONS.has(file_name.get_extension().to_lower()):
			continue
		_scan_file(path.path_join(file_name), context)


static func _scan_file(path: String, context: Dictionary) -> void:
	if _is_source_file(path, context):
		return
	var index: Dictionary = context["index"]
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		var errors: Array = index["errors"]
		errors.append("Could not read '%s' (Error: %d)." % [path, FileAccess.get_open_error()])
		return
	if file.get_length() > MAX_FILE_BYTES:
		var errors: Array = index["errors"]
		errors.append("Skipped '%s' because it is larger than %d bytes." % [path, MAX_FILE_BYTES])
		file.close()
		return
	var content: String = file.get_as_text()
	file.close()
	if content.is_empty() or content.begins_with(Settings.GENERATED_HEADER):
		return
	_scan_constants(content, path, context)
	_scan_raw_tags(content, path, context)


static func _scan_constants(content: String, path: String, context: Dictionary) -> void:
	var regex: RegEx = context["constant_regex"]
	var expressions: Dictionary = context["expressions"]
	var index: Dictionary = context["index"]
	var offset: int = 0
	while true:
		var found: RegExMatch = regex.search(content, offset)
		if found == null:
			break
		var info: Dictionary = _resolve_expression(found.get_string(0), expressions)
		if not info.is_empty():
			_record_usage(index, path, String(info["path"]), "constant")
		offset = maxi(found.get_end(0), offset + 1)


# Resolves a matched expression such as "Tags.State.Dead.new" to its known generated expression
# by stripping trailing lowercase member accesses (methods/properties). Uppercase segments are not
# stripped so an unknown sibling constant like "Tags.State.DEAD_2" is not misread as "Tags.State".
static func _resolve_expression(expression: String, expressions: Dictionary) -> Dictionary:
	if expressions.has(expression):
		return expressions[expression]
	var candidate: String = expression
	while true:
		var dot_index: int = candidate.rfind(".")
		if dot_index <= 0:
			break
		var last_segment: String = candidate.substr(dot_index + 1)
		if last_segment.is_empty():
			break
		var first_code: int = last_segment.unicode_at(0)
		if first_code < 97 or first_code > 122:
			break
		candidate = candidate.substr(0, dot_index)
		if expressions.has(candidate):
			return expressions[candidate]
	return {}


static func _scan_raw_tags(content: String, path: String, context: Dictionary) -> void:
	var regex: RegEx = context["raw_regex"]
	var lookup: Dictionary = context["lookup"]
	var index: Dictionary = context["index"]
	var offset: int = 0
	while true:
		var found: RegExMatch = regex.search(content, offset)
		if found == null:
			break
		var tag_name: String = found.get_string(2)
		if lookup.has(StringName(tag_name)):
			_record_usage(index, path, tag_name, "raw")
		offset = maxi(found.get_end(0), offset + 1)


static func _record_usage(index: Dictionary, path: String, tag_path: String, kind: String) -> void:
	var tags: Dictionary = index["tags"]
	if not tags.has(tag_path):
		tags[tag_path] = {
			"file_counts": {},
			"count": 0,
			"constant_count": 0,
			"raw_count": 0,
		}
	var tag_entry: Dictionary = tags[tag_path]
	var file_counts: Dictionary = tag_entry["file_counts"]
	file_counts[path] = int(file_counts.get(path, 0)) + 1
	tag_entry["count"] = int(tag_entry["count"]) + 1
	if kind == "raw":
		tag_entry["raw_count"] = int(tag_entry["raw_count"]) + 1
	else:
		tag_entry["constant_count"] = int(tag_entry["constant_count"]) + 1

	var files: Dictionary = index["files"]
	if not files.has(path):
		files[path] = {"tags": {}, "count": 0}
	var file_entry: Dictionary = files[path]
	file_entry["tags"][tag_path] = true
	file_entry["count"] = int(file_entry["count"]) + 1


static func _rewrite_directory(path: String, context: Dictionary) -> void:
	var result: Dictionary = context["result"]
	if not String(result["error"]).is_empty() or _should_skip_directory(path):
		return
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		var scan_errors: Array = result["scan_errors"]
		scan_errors.append("Could not open folder '%s'." % path)
		return
	dir.include_hidden = false
	dir.include_navigational = false
	for dir_name: String in dir.get_directories():
		_rewrite_directory(path.path_join(dir_name), context)
		if not String(result["error"]).is_empty():
			return
	for file_name: String in dir.get_files():
		if not SCAN_EXTENSIONS.has(file_name.get_extension().to_lower()):
			continue
		_rewrite_file(path.path_join(file_name), context)
		if not String(result["error"]).is_empty():
			return


static func _rewrite_file(path: String, context: Dictionary) -> void:
	if _is_source_file(path, context):
		return
	var result: Dictionary = context["result"]
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		var scan_errors: Array = result["scan_errors"]
		scan_errors.append("Could not read '%s' (Error: %d)." % [path, FileAccess.get_open_error()])
		return
	if file.get_length() > MAX_FILE_BYTES:
		var scan_errors: Array = result["scan_errors"]
		scan_errors.append("Skipped '%s' because it is larger than %d bytes." % [path, MAX_FILE_BYTES])
		file.close()
		return
	var original: String = file.get_as_text()
	file.close()
	if original.is_empty() or original.begins_with(Settings.GENERATED_HEADER):
		return

	var updated: String = original
	var expression_map: Dictionary = context["expression_map"]
	for old_variant: Variant in expression_map:
		updated = _replace_expression(updated, String(old_variant), String(expression_map[old_variant]))
	var tag_map: Dictionary = context["tag_map"]
	var old_tags: Array = tag_map.keys()
	old_tags.sort()
	for old_tag_variant: Variant in old_tags:
		var old_tag: String = String(old_tag_variant)
		updated = _replace_quoted(updated, old_tag, String(tag_map[old_tag_variant]))
	if updated == original:
		return

	var originals: Dictionary = result["originals"]
	var write_error: Error = Codegen.write_text_atomic(path, updated)
	if write_error != OK:
		result["error"] = (
			"GameplayTags: Failed to update references in '%s' (Error: %d)." % [path, write_error]
		)
		_rollback_rewrites(result)
		return
	originals[path] = original
	var changed: Array = result["changed"]
	changed.append(path)


static func _rollback_rewrites(result: Dictionary) -> void:
	var originals: Dictionary = result["originals"]
	var scan_errors: Array = result["scan_errors"]
	for path_variant: Variant in originals:
		var path: String = String(path_variant)
		var restore_error: Error = Codegen.write_text_atomic(path, String(originals[path_variant]))
		if restore_error != OK:
			scan_errors.append("Could not restore '%s' (Error: %d)." % [path, restore_error])
	var changed: Array = result["changed"]
	changed.clear()


static func _replace_expression(
		content: String,
		old_expression: String,
		new_expression: String
) -> String:
	if old_expression.is_empty() or old_expression == new_expression:
		return content
	var pattern: String = "(?<![A-Za-z0-9_])%s(?![A-Za-z0-9_])" % _escape_regex(old_expression)
	var regex: RegEx = RegEx.create_from_string(pattern)
	if regex == null:
		return content
	return regex.sub(content, new_expression, true)


static func _replace_quoted(content: String, old_tag: String, new_tag: String) -> String:
	if old_tag.is_empty() or old_tag == new_tag:
		return content
	for quote: String in ["\"", "'"]:
		content = content.replace("&" + quote + old_tag + quote, "&" + quote + new_tag + quote)
		content = content.replace(quote + old_tag + quote, quote + new_tag + quote)
	return content


static func _escape_regex(text: String) -> String:
	var out: String = ""
	var specials: String = "\\.^$|?*+()[]{}"
	for i: int in text.length():
		var character: String = text[i]
		if specials.contains(character):
			out += "\\"
		out += character
	return out


static func _should_skip_directory(path: String) -> bool:
	var normalized: String = path.trim_suffix("/")
	if normalized == ADDONS_DIRECTORY or normalized.begins_with(ADDONS_DIRECTORY + "/"):
		return true
	var folder_name: String = normalized.get_file()
	return SKIP_DIRECTORIES.has(folder_name)
