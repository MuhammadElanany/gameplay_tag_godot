@tool
## Shared constants and helpers used by every script of the Gameplay Tags addon.
##
## This script is intentionally a plain [RefCounted] without a [code]class_name[/code], so it never
## pollutes the global class list. Other scripts load it with a [code]Settings[/code] preload:
## [codeblock]
## const Settings := preload("res://addons/gameplay_tags/core/gameplay_tag_settings.gd")
## [/codeblock]
## [br]
## It owns these responsibilities:[br]
## - The [ProjectSettings] paths used by the addon.[br]
## - Reading, normalizing and validating tag definitions (project tags, comments and external tag
##   sources such as JSON, CSV and [GameplayTagTable] resources).[br]
## - Resolving [i]redirects[/i] (old tag name -> new tag name) when loading serialized data.[br][br]
## External tag sources are appended to the project tag list in source order. A non-empty project
## comment overrides a source comment for the same tag. Changing settings or source files should be
## followed by [method invalidate_cache] (the editor plugin does this automatically).
extends RefCounted

## [PackedStringArray] with every project-registered tag (e.g. [code]State.Debuff.Stunned[/code]).
const SETTING_TAGS := "gameplay_tags/config/registered_tags"
## Path of the generated constants script.
const SETTING_OUTPUT_PATH := "gameplay_tags/config/generated_script_path"
## When enabled, every namespace script also exposes a [code]SELF[/code] constant
## (e.g. [code]Tags.State.Debuff.SELF[/code] = [code]&"State.Debuff"[/code]).
const SETTING_INCLUDE_PARENTS := "gameplay_tags/config/generate_parent_constants"
## [code]class_name[/code] of the generated script (default [code]Tags[/code]).
const SETTING_CLASS_NAME := "gameplay_tags/config/generated_class_name"
## [Dictionary] mapping old tag names to new ones, applied when loading serialized data.
const SETTING_REDIRECTS := "gameplay_tags/config/redirects"
## [Dictionary] mapping tag names to project documentation comments (String -> String).
const SETTING_TAG_COMMENTS := "gameplay_tags/config/tag_comments"
## [PackedStringArray] with paths to external read-only tag sources (.json, .csv, .tres/.res).
const SETTING_TAG_SOURCES := "gameplay_tags/config/tag_sources"
## When enabled, containers reject tags that are not present in the registered tag tree.
const SETTING_STRICT_VALIDATION := "gameplay_tags/config/strict_validation"

## Default path for the generated root constants script ([code]Tags[/code]).
const DEFAULT_OUTPUT_PATH := "res://addons/gameplay_tags/generated/tags.gd"
## Default [code]class_name[/code] of the generated root constants script.
const DEFAULT_CLASS_NAME := "Tags"
## First line of every generated file. Files without it are never overwritten.
const GENERATED_HEADER := "# AUTO-GENERATED FILE - DO NOT EDIT MANUALLY"
## Maximum redirect chain length followed by [method resolve_redirect] before warning.
const MAX_REDIRECT_HOPS: int = 8

## Incremented by [method invalidate_cache] so caches in other scripts (such as
## [GameplayTagRegistry]) can detect stale data without a cyclic reference.
static var cache_generation: int = 0
static var _redirects: Dictionary[StringName, StringName] = {}
static var _redirects_loaded: bool = false
static var _lookup_cache: Dictionary[StringName, bool] = {}
static var _lookup_valid: bool = false
static var _source_state_loaded: bool = false
static var _source_definitions: Dictionary = {}
static var _source_lookup: Dictionary = {}
static var _source_errors: Array[String] = []


## Strips whitespace, removes empty segments and stray dots:
## [code]" State..Debuff. "[/code] becomes [code]"State.Debuff"[/code].
static func normalize_tag(raw: String) -> String:
	var segments := PackedStringArray()
	for part: String in raw.split(".", false):
		var segment := part.strip_edges()
		if not segment.is_empty():
			segments.append(segment)
	return ".".join(segments)


## Returns [code]true[/code] if [param tag] only contains ASCII letters, digits, underscores and
## single dots (no leading, trailing or doubled dots).
static func is_valid_tag(tag: String) -> bool:
	if tag.is_empty() or tag.begins_with(".") or tag.ends_with(".") or tag.contains(".."):
		return false
	for i: int in tag.length():
		var code: int = tag.unicode_at(i)
		var is_alpha: bool = (code >= 65 and code <= 90) or (code >= 97 and code <= 122)
		var is_digit: bool = code >= 48 and code <= 57
		if not (is_alpha or is_digit or code == 95 or code == 46):
			return false
	return true


## Returns the tags stored directly in [ProjectSettings] (normalized, deduplicated, order
## preserved). External tag sources are not included; use [method get_registered_tags] for those.
static func get_local_registered_tags() -> PackedStringArray:
	var raw: Variant = ProjectSettings.get_setting(SETTING_TAGS, PackedStringArray())
	var result := PackedStringArray()
	if not (raw is PackedStringArray or raw is Array):
		return result

	var seen: Dictionary = {}
	for item: Variant in raw:
		var tag := normalize_tag(str(item))
		if tag.is_empty() or seen.has(tag):
			continue
		seen[tag] = true
		result.append(tag)
	return result


## Returns every registered tag: project tags first, then tags from external sources in source
## order (normalized, deduplicated). Implicit parent namespaces are not listed here; they are
## represented by the [GameplayTagRegistry] tree.
static func get_registered_tags() -> PackedStringArray:
	var result: PackedStringArray = get_local_registered_tags()
	_ensure_sources_loaded()

	var seen: Dictionary = {}
	for tag: String in result:
		seen[tag] = true
	for tag_variant: Variant in _source_definitions:
		var tag: String = String(tag_variant)
		if seen.has(tag):
			continue
		seen[tag] = true
		result.append(tag)
	return result


## Returns the paths listed in [constant SETTING_TAG_SOURCES] (trimmed, deduplicated).
static func get_tag_sources() -> PackedStringArray:
	var raw: Variant = ProjectSettings.get_setting(SETTING_TAG_SOURCES, PackedStringArray())
	var result := PackedStringArray()
	if not (raw is PackedStringArray or raw is Array):
		return result
	var seen: Dictionary = {}
	for item: Variant in raw:
		var path := str(item).strip_edges()
		if path.is_empty() or seen.has(path):
			continue
		seen[path] = true
		result.append(path)
	return result


## Returns the project tag comments (normalized tag -> comment, empty entries omitted).
static func get_local_tag_comments() -> Dictionary:
	var raw: Variant = ProjectSettings.get_setting(SETTING_TAG_COMMENTS, {})
	var result: Dictionary = {}
	if not (raw is Dictionary):
		return result
	for key: Variant in raw:
		var tag := normalize_tag(str(key))
		if tag.is_empty():
			continue
		var comment := str(raw[key]).strip_edges()
		if not comment.is_empty():
			result[tag] = comment
	return result


## Returns a merged tag definition map:
## [code]{ tag: {"comment": String, "source": String} }[/code], where [code]source[/code] is
## [code]"project"[/code] or the external source path. Project definitions come first; duplicate
## tags in later sources keep their first source and fill in an empty comment.
static func get_tag_definitions() -> Dictionary:
	_ensure_sources_loaded()
	var local_tags: PackedStringArray = get_local_registered_tags()
	var local_comments: Dictionary = get_local_tag_comments()
	var definitions: Dictionary = {}

	for tag: String in local_tags:
		var comment: String = String(local_comments.get(tag, ""))
		if comment.is_empty() and _source_definitions.has(tag):
			comment = String(_source_definitions[tag])
		definitions[tag] = {"comment": comment, "source": "project"}

	for tag_variant: Variant in _source_definitions:
		var tag: String = String(tag_variant)
		var source_comment: String = String(_source_definitions[tag])
		if definitions.has(tag):
			if String(definitions[tag]["comment"]).is_empty() and not source_comment.is_empty():
				definitions[tag]["comment"] = source_comment
			continue
		var comment: String = source_comment
		if local_comments.has(tag):
			var override: String = String(local_comments[tag])
			if not override.is_empty():
				comment = override
		definitions[tag] = {"comment": comment, "source": String(_source_lookup.get(tag, ""))}

	return definitions


## Returns [code]{ tag: comment }[/code] for every registered tag or implicit namespace with a
## non-empty comment (project comments override external source comments).
static func get_tag_comments() -> Dictionary:
	var definitions: Dictionary = get_tag_definitions()
	var result: Dictionary = {}
	for tag_variant: Variant in definitions:
		var comment: String = String(definitions[tag_variant].get("comment", ""))
		if not comment.is_empty():
			result[String(tag_variant)] = comment
	var local_comments: Dictionary = get_local_tag_comments()
	for tag_variant: Variant in local_comments:
		var tag: String = String(tag_variant)
		if not result.has(tag) and not String(local_comments[tag]).is_empty():
			result[tag] = String(local_comments[tag])
	return result


## Returns the documentation comment for [param tag] (registered or implicit namespace), or an
## empty string.
static func get_tag_comment(tag: String) -> String:
	var normalized := normalize_tag(tag)
	var definitions: Dictionary = get_tag_definitions()
	if definitions.has(normalized):
		return String(definitions[normalized].get("comment", ""))
	var local_comments: Dictionary = get_local_tag_comments()
	return String(local_comments.get(normalized, ""))


## Returns [code]"project"[/code] for project tags or the external source path that defines
## [param tag], or an empty string for an unknown tag.
static func get_tag_source(tag: String) -> String:
	var normalized := normalize_tag(tag)
	var definitions: Dictionary = get_tag_definitions()
	if definitions.has(normalized):
		return String(definitions[normalized].get("source", ""))
	return ""


## Returns every tag that appears in an external tag source (including duplicates of project tags).
static func get_source_defined_tags() -> PackedStringArray:
	_ensure_sources_loaded()
	var result := PackedStringArray()
	for tag_variant: Variant in _source_definitions:
		result.append(String(tag_variant))
	return result


## Returns non-fatal errors encountered while loading external tag sources.
static func get_source_errors() -> Array[String]:
	_ensure_sources_loaded()
	var result: Array[String] = []
	result.assign(_source_errors)
	return result


## Returns [code]true[/code] when [param tag] appears in any external tag source.
static func is_source_tag(tag: String) -> bool:
	_ensure_sources_loaded()
	return _source_lookup.has(normalize_tag(tag))


## Returns the external source path that defines [param tag], even when a project tag with the
## same name exists, or an empty string when no external source defines it.
static func get_external_tag_source(tag: String) -> String:
	_ensure_sources_loaded()
	return String(_source_lookup.get(normalize_tag(tag), ""))


## Returns the strict validation flag ([constant SETTING_STRICT_VALIDATION]).
static func get_strict_validation() -> bool:
	return bool(ProjectSettings.get_setting(SETTING_STRICT_VALIDATION, false))


## Returns a cached lookup [code]{ StringName: true }[/code] of every registered tag [b]and[/b] all
## of its parents. Used to highlight implicit/unregistered tags in the Inspector.
static func get_registered_lookup() -> Dictionary:
	if not _lookup_valid:
		_lookup_cache.clear()
		for tag: String in get_registered_tags():
			var accumulated := ""
			for part: String in tag.split(".", false):
				accumulated = part if accumulated.is_empty() else (accumulated + "." + part)
				_lookup_cache[StringName(accumulated)] = true
		_lookup_valid = true
	return _lookup_cache


## Adds [param tag] to the project-registered tags (and optionally sets its comment) and saves
## the project. Returns [code]true[/code] on success (also when the tag is already present).
## Invalid formats are rejected. Editor use only.
static func register_tag(tag: String, comment: String = "") -> bool:
	var normalized := normalize_tag(tag)
	if not is_valid_tag(normalized):
		return false

	var current: PackedStringArray = get_local_registered_tags()
	var comments: Dictionary = get_local_tag_comments()
	var trimmed_comment: String = comment.strip_edges()
	var already_local: bool = current.has(normalized)
	if already_local and (
		trimmed_comment.is_empty()
		or trimmed_comment == String(comments.get(normalized, ""))
	):
		return true

	if not already_local:
		current.append(normalized)
	if not trimmed_comment.is_empty():
		comments[normalized] = trimmed_comment

	var previous_tags: PackedStringArray = get_local_registered_tags()
	var previous_comments: Variant = ProjectSettings.get_setting(SETTING_TAG_COMMENTS, {})
	ProjectSettings.set_setting(SETTING_TAGS, current)
	ProjectSettings.set_setting(SETTING_TAG_COMMENTS, comments)
	invalidate_cache()

	var err: Error = ProjectSettings.save()
	if err != OK:
		ProjectSettings.set_setting(SETTING_TAGS, previous_tags)
		ProjectSettings.set_setting(SETTING_TAG_COMMENTS, previous_comments)
		invalidate_cache()
		push_error("GameplayTags: Failed to save project settings (Error: %d)." % err)
		return false
	return true


## Sets or clears the documentation comment of a registered (or implicit parent) tag and saves
## ProjectSettings. Returns [code]true[/code] on success.
static func set_tag_comment(tag: String, comment: String) -> bool:
	var normalized := normalize_tag(tag)
	if not is_valid_tag(normalized):
		return false
	var registered: PackedStringArray = get_registered_tags()
	var exists: bool = registered.has(normalized)
	if not exists:
		var prefix: String = normalized + "."
		for entry: String in registered:
			if entry.begins_with(prefix):
				exists = true
				break
	if not exists:
		return false

	var comments: Dictionary = get_local_tag_comments()
	var trimmed: String = comment.strip_edges()
	if trimmed.is_empty():
		if not comments.has(normalized):
			return true
		comments.erase(normalized)
	else:
		if String(comments.get(normalized, "")) == trimmed:
			return true
		comments[normalized] = trimmed

	var previous: Variant = ProjectSettings.get_setting(SETTING_TAG_COMMENTS, {})
	ProjectSettings.set_setting(SETTING_TAG_COMMENTS, comments)
	invalidate_cache()
	var err: Error = ProjectSettings.save()
	if err != OK:
		ProjectSettings.set_setting(SETTING_TAG_COMMENTS, previous)
		invalidate_cache()
		push_error("GameplayTags: Failed to save tag comments (Error: %d)." % err)
		return false
	return true


## Appends [param path] to [constant SETTING_TAG_SOURCES] and saves ProjectSettings.
static func add_tag_source(path: String) -> bool:
	var normalized: String = path.strip_edges()
	if normalized.is_empty():
		return false
	var sources: PackedStringArray = get_tag_sources()
	if sources.has(normalized):
		return true
	var previous: Variant = ProjectSettings.get_setting(SETTING_TAG_SOURCES, PackedStringArray())
	sources.append(normalized)
	ProjectSettings.set_setting(SETTING_TAG_SOURCES, sources)
	invalidate_cache()
	var err: Error = ProjectSettings.save()
	if err != OK:
		ProjectSettings.set_setting(SETTING_TAG_SOURCES, previous)
		invalidate_cache()
		push_error("GameplayTags: Failed to save tag sources (Error: %d)." % err)
		return false
	return true


## Resolves [param tag] through the redirect table (old name -> new name).
## Returns [param tag] unchanged when no redirect exists or when a redirect cycle is detected.
## Only meant for [i]serialized data[/i] (Inspector values, save games, network payloads),
## never for hot-path queries.
static func resolve_redirect(tag: StringName) -> StringName:
	_ensure_redirects()
	if _redirects.is_empty():
		return tag

	var current := tag
	for _hop: int in MAX_REDIRECT_HOPS:
		if not _redirects.has(current):
			return current
		current = _redirects[current]

	push_warning("GameplayTags: Redirect cycle detected for '%s'." % String(tag))
	return tag


## Drops cached settings. Called by the editor plugin whenever [ProjectSettings] changes or
## tag source files change. Increments [member cache_generation] so other caches refresh lazily.
static func invalidate_cache() -> void:
	cache_generation += 1
	_redirects_loaded = false
	_lookup_valid = false
	_lookup_cache.clear()
	_source_state_loaded = false
	_source_definitions.clear()
	_source_lookup.clear()
	_source_errors.clear()


static func _ensure_redirects() -> void:
	if _redirects_loaded:
		return
	_redirects.clear()

	var raw: Variant = ProjectSettings.get_setting(SETTING_REDIRECTS, {})
	if raw is Dictionary:
		for old_key: Variant in raw:
			var old_name := normalize_tag(str(old_key))
			var new_name := normalize_tag(str(raw[old_key]))
			if not old_name.is_empty() and not new_name.is_empty() and old_name != new_name:
				_redirects[StringName(old_name)] = StringName(new_name)

	_redirects_loaded = true


static func _ensure_sources_loaded() -> void:
	if _source_state_loaded:
		return
	_source_state_loaded = true
	_source_definitions.clear()
	_source_lookup.clear()
	_source_errors.clear()

	for path: String in get_tag_sources():
		var loaded: Dictionary = _load_tag_source(path)
		var load_error: String = String(loaded.get("error", ""))
		if not load_error.is_empty():
			_source_errors.append(load_error)
			continue
		var tags: Dictionary = loaded.get("tags", {})
		for raw_tag: Variant in tags:
			var normalized: String = normalize_tag(str(raw_tag))
			if normalized.is_empty() or not is_valid_tag(normalized):
				_source_errors.append(
					"GameplayTags: Tag source '%s' contains an invalid tag '%s'." % [path, str(raw_tag)]
				)
				continue
			if _source_lookup.has(normalized):
				if String(_source_definitions.get(normalized, "")).is_empty():
					_source_definitions[normalized] = _clean_comment(tags[raw_tag])
				continue
			_source_lookup[normalized] = path
			_source_definitions[normalized] = _clean_comment(tags[raw_tag])


static func _load_tag_source(path: String) -> Dictionary:
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return {"error": "GameplayTags: Tag source '%s' does not exist." % path}
	var extension: String = path.get_extension().to_lower()
	match extension:
		"json":
			return _load_json_source(path)
		"csv":
			return _load_csv_source(path)
		"tres", "res":
			return _load_resource_source(path)
		_:
			return {
				"error": "GameplayTags: Unsupported tag source '%s' (use .json, .csv, .tres or .res)." % path,
			}


static func _load_json_source(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {
			"error": (
				"GameplayTags: Could not read tag source '%s' (Error: %d)."
				% [path, FileAccess.get_open_error()]
			),
		}
	var text: String = file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error: Error = json.parse(text)
	if parse_error != OK:
		return {
			"error": (
				"GameplayTags: JSON tag source '%s' failed to parse at line %d: %s."
				% [path, json.get_error_line(), json.get_error_message()]
			),
		}
	var tags: Dictionary = {}
	var data: Variant = json.data
	if data is Array:
		for item: Variant in data:
			if item is Dictionary:
				var raw_tag: String = str(item.get("tag", item.get("Tag", "")))
				if raw_tag.is_empty():
					continue
				var comment: Variant = item.get("comment", item.get("Comment", item.get("description", "")))
				tags[raw_tag] = str(comment)
			elif item is String:
				tags[item] = ""
		return {"tags": tags, "error": ""}
	if data is Dictionary:
		for key: Variant in data:
			var value: Variant = data[key]
			if value is Dictionary:
				tags[str(key)] = str(value.get("comment", value.get("Comment", "")))
			elif value == null:
				tags[str(key)] = ""
			else:
				tags[str(key)] = str(value)
		return {"tags": tags, "error": ""}
	return {"error": "GameplayTags: JSON tag source '%s' must be an array or object." % path}


static func _load_csv_source(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {
			"error": (
				"GameplayTags: Could not read tag source '%s' (Error: %d)."
				% [path, FileAccess.get_open_error()]
			),
		}
	var tags: Dictionary = {}
	var line_number: int = 0
	var first_row: bool = true
	while not file.eof_reached():
		var line: String = file.get_line()
		line_number += 1
		var trimmed: String = line.strip_edges()
		if trimmed.is_empty() or trimmed.begins_with("#"):
			continue
		var fields: PackedStringArray = _split_csv_line(line)
		if fields.is_empty():
			continue
		var raw_tag: String = fields[0].strip_edges()
		if first_row:
			first_row = false
			var header: String = raw_tag.to_lower()
			if header == "tag" or header == "tags" or header == "tag_name":
				continue
		if raw_tag.is_empty():
			continue
		var comment: String = fields[1].strip_edges() if fields.size() > 1 else ""
		tags[raw_tag] = comment
	file.close()
	return {"tags": tags, "error": ""}


static func _load_resource_source(path: String) -> Dictionary:
	if not ResourceLoader.exists(path):
		return {"error": "GameplayTags: Tag source '%s' does not exist." % path}
	var resource: Resource = ResourceLoader.load(path)
	if resource == null:
		return {"error": "GameplayTags: Could not load tag source '%s'." % path}
	var data: Variant = resource.get("tags")
	if data is Dictionary:
		return {"tags": _coerce_tag_dictionary(data), "error": ""}
	return {
		"error": (
			"GameplayTags: Tag source '%s' must be a GameplayTagTable resource with a 'tags' "
			+ "Dictionary."
		) % path,
	}


static func _coerce_tag_dictionary(source: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key: Variant in source:
		var value: Variant = source[key]
		if value is Dictionary:
			result[str(key)] = str(value.get("comment", value.get("Comment", "")))
		elif value == null:
			result[str(key)] = ""
		else:
			result[str(key)] = str(value)
	return result


static func _split_csv_line(line: String) -> PackedStringArray:
	var fields := PackedStringArray()
	var field: String = ""
	var in_quotes: bool = false
	var i: int = 0
	while i < line.length():
		var ch: String = line[i]
		if in_quotes:
			if ch == "\"":
				if i + 1 < line.length() and line[i + 1] == "\"":
					field += "\""
					i += 1
				else:
					in_quotes = false
			else:
				field += ch
		elif ch == "\"":
			in_quotes = true
		elif ch == ",":
			fields.append(field)
			field = ""
		else:
			field += ch
		i += 1
	fields.append(field)
	return fields


static func _clean_comment(value: Variant) -> String:
	return str(value).strip_edges()
