@tool
## Runtime registry and hierarchy API for Gameplay Tags.
##
## Mirrors Unreal's [code]UGameplayTagsManager[/code] at the level this addon needs: it owns the
## tag tree built from project tags and external tag sources, validates tags, exposes parents,
## children and comments, and provides a deterministic net-index table for compact replication.
## It is a static utility script ([code]class_name[/code]) so no autoload is required.[br][br]
## [b]Example:[/b]
## [codeblock]
## var tag := GameplayTagRegistry.request_tag(&"State.Debuff.Stunned")
## if GameplayTagRegistry.is_registered(tag):
##     print(GameplayTagRegistry.get_parent_tags(tag))   # [&"State", &"State.Debuff"]
##     print(GameplayTagRegistry.get_child_tags(&"State.Debuff"))
##     print(GameplayTagRegistry.get_tag_comment(tag))
## [/codeblock]
## The registry reloads automatically after anything calls
## [method GameplayTagSettings.invalidate_cache] (the editor plugin does this whenever project
## settings or tag source files change). In exported builds it reads the project settings that
## were saved at build time; include any external tag source files in the export filter.
##
## [b]Strict validation:[/b] when [code]gameplay_tags/config/strict_validation[/code] is enabled,
## [GameplayTagContainer] rejects tags that are not in the registry tree (implicit parents count
## as registered). When disabled (the default), tags only need a valid dotted format.
class_name GameplayTagRegistry
extends RefCounted

const Settings := preload("res://addons/gameplay_tags/core/gameplay_tag_settings.gd")

static var _loaded_generation: int = -1
static var _explicit_definitions: Dictionary = {} # String tag -> {"comment", "source"}
static var _tag_paths: Dictionary = {} # String path -> true (explicit tags + implicit namespaces)
static var _comments: Dictionary = {} # String path -> String
static var _parents: Dictionary = {} # String tag -> Array[String] root -> immediate parent
static var _children: Dictionary = {} # String parent ("" for root) -> Array[String] direct children
static var _all_tags: Array[StringName] = []
static var _explicit_tags: Array[StringName] = []
static var _net_tags: Array[StringName] = []
static var _net_index: Dictionary = {} # StringName tag -> int
static var _net_fingerprint: int = 0
static var _runtime_tags: Dictionary = {} # String tag -> {"comment": String}
static var _allowed_cache: Dictionary = {} # StringName tag -> bool
static var _allowed_cache_generation: int = -1


## Compares [param tag] (format only) and, when strict validation is enabled, membership in the
## registered tag tree. Implicit parent namespaces count as registered. Results are cached per tag
## until [method invalidate] / [method register_tag] / [method unregister_tag] changes the registry.
static func is_allowed_in_container(tag: StringName) -> bool:
	if tag == &"":
		return false
	if _allowed_cache_generation != Settings.cache_generation:
		_allowed_cache.clear()
		_allowed_cache_generation = Settings.cache_generation
	if _allowed_cache.has(tag):
		return bool(_allowed_cache[tag])
	var allowed: bool = Settings.is_valid_tag(String(tag))
	if allowed and Settings.get_strict_validation():
		allowed = is_registered(tag, true)
	_allowed_cache[tag] = allowed
	return allowed


## Returns the strict validation flag from project settings.
static func is_strict_validation_enabled() -> bool:
	return Settings.get_strict_validation()


## Returns [code]true[/code] when [param tag] is an explicitly registered tag, or (when
## [param include_parents] is [code]true[/code]) an implicit parent namespace of one.
static func is_registered(tag: StringName, include_parents: bool = true) -> bool:
	_ensure_loaded()
	var text: String = String(tag)
	if _explicit_definitions.has(text):
		return true
	return include_parents and _tag_paths.has(text)


## Returns [code]true[/code] only when [param tag] itself was registered (not just implied as a
## parent namespace).
static func is_explicit_tag(tag: StringName) -> bool:
	_ensure_loaded()
	return _explicit_definitions.has(String(tag))


## Returns [code]true[/code] when [param tag] has a valid dotted format (registration is not
## checked; use [method is_registered] or [method request_tag] for that).
static func is_valid_format(tag: StringName) -> bool:
	return Settings.is_valid_tag(String(tag))


## Returns [param tag] when it is registered, otherwise [code]&""[/code]. When
## [param error_if_not_found] is [code]true[/code], a missing tag also logs [code]push_error[/code].
static func request_tag(tag: StringName, error_if_not_found: bool = false) -> StringName:
	if is_registered(tag, true):
		return tag
	if error_if_not_found:
		push_error("GameplayTags: Requested tag '%s' is not registered." % String(tag))
	return &""


## Registers [param tag] at runtime for the current session (in memory only, never written to
## ProjectSettings). Useful for modding/plugins or gameplay code that creates tags dynamically in
## exported builds. Returns [code]true[/code] when the tag is now known (also when it was already
## registered). An optional [param comment] is stored in memory for [method get_tag_comment].
static func register_tag(tag: StringName, comment: String = "") -> bool:
	var text: String = Settings.normalize_tag(String(tag))
	if not Settings.is_valid_tag(text):
		push_error("GameplayTags: Cannot register invalid tag '%s'." % String(tag))
		return false
	_ensure_loaded()
	var existing: Variant = _runtime_tags.get(text)
	var trimmed: String = comment.strip_edges()
	if existing != null:
		if trimmed.is_empty() or String(existing["comment"]) == trimmed:
			return true
		existing["comment"] = trimmed
		_rebuild()
		return true
	_runtime_tags[text] = {"comment": trimmed}
	_rebuild()
	return true


## Removes [param tag] from the runtime registration. Tags that come from ProjectSettings or an
## external tag source are not affected (only the in-memory overlay is removed). Returns
## [code]true[/code] when the tag was a runtime-only registration that was removed.
static func unregister_tag(tag: StringName) -> bool:
	var text: String = String(tag)
	_ensure_loaded()
	if not _runtime_tags.has(text):
		return false
	_runtime_tags.erase(text)
	_rebuild()
	return true


## Returns [code]true[/code] when [param tag] was registered at runtime with [method register_tag]
## (and is not part of the project or an external source).
static func is_runtime_tag(tag: StringName) -> bool:
	_ensure_loaded()
	return _runtime_tags.has(String(tag))


## Returns all known tags sorted alphabetically. With [param include_parents] set to
## [code]false[/code], only explicitly registered tags are returned.
static func get_all_tags(include_parents: bool = true) -> Array[StringName]:
	_ensure_loaded()
	var result: Array[StringName] = []
	result.assign(_all_tags if include_parents else _explicit_tags)
	return result


## Returns only the explicitly registered tags, sorted alphabetically.
static func get_explicit_tags() -> Array[StringName]:
	return get_all_tags(false)


## Returns the proper parent namespaces of [param tag], ordered from root to immediate parent
## (for example [code]State.Debuff.Stunned[/code] -> [code][&"State", &"State.Debuff"][/code]).
static func get_parent_tags(tag: StringName) -> Array[StringName]:
	_ensure_loaded()
	var result: Array[StringName] = []
	var raw_parents: Variant = _parents.get(String(tag), [])
	for parent: Variant in raw_parents:
		result.append(StringName(String(parent)))
	return result


## Returns the immediate parent namespace of [param tag], or [code]&""[/code] for a root tag.
static func get_direct_parent(tag: StringName) -> StringName:
	var parents: Array[StringName] = get_parent_tags(tag)
	if parents.is_empty():
		return &""
	return parents[parents.size() - 1]


## Returns registered namespaces/tags directly below [param tag] when [param recursive] is false,
## or every descendant tag sorted alphabetically when [param recursive] is true. Pass
## [code]&""[/code] to inspect the top level of the tree.
static func get_child_tags(tag: StringName, recursive: bool = true) -> Array[StringName]:
	_ensure_loaded()
	var key: String = String(tag)
	var result := PackedStringArray()
	if not _children.has(key):
		return _to_string_name_array(result)
	_collect_children(key, recursive, result)
	result.sort()
	return _to_string_name_array(result)


## Returns the top-level namespaces of the tag tree (for example [code]State[/code],
## [code]Ability[/code]).
static func get_root_tags() -> Array[StringName]:
	_ensure_loaded()
	var result := PackedStringArray()
	var roots: Variant = _children.get("", [])
	for root_tag: Variant in roots:
		result.append(String(root_tag))
	result.sort()
	return _to_string_name_array(result)


## Returns the documentation comment for [param tag] or an empty string. Comments work for
## explicit tags and implicit parent namespaces.
static func get_tag_comment(tag: StringName) -> String:
	_ensure_loaded()
	return String(_comments.get(String(tag), ""))


## Returns [code]"project"[/code] or the external source path that defines [param tag]; an empty
## string for implicit parent namespaces or unknown tags.
static func get_tag_source(tag: StringName) -> String:
	_ensure_loaded()
	if _explicit_definitions.has(String(tag)):
		return String(_explicit_definitions[String(tag)].get("source", ""))
	return ""


## Returns [code]{ tag: comment }[/code] for every tag or namespace with a non-empty comment.
static func get_all_tag_comments() -> Dictionary:
	_ensure_loaded()
	return _comments.duplicate()


## Returns [code]{ tag: {"comment": String, "source": String} }[/code] for every explicitly
## registered tag.
static func get_tag_definitions() -> Dictionary:
	_ensure_loaded()
	var result: Dictionary = {}
	for tag: String in _explicit_definitions:
		var entry: Dictionary = _explicit_definitions[tag]
		result[StringName(tag)] = {
			"comment": String(entry.get("comment", "")),
			"source": String(entry.get("source", "")),
		}
	return result


## Returns the explicit tags in [param tags] that are not valid in the registry (strict mode
## helper). Implicit parents are considered valid.
static func get_unregistered_tags(tags: Array[StringName]) -> Array[StringName]:
	_ensure_loaded()
	var result: Array[StringName] = []
	for tag: StringName in tags:
		if not Settings.is_valid_tag(String(tag)) or not is_registered(tag, true):
			result.append(tag)
	return result


## Returns the deterministic list of all tags (explicit + implicit parents) used for net indices.
static func get_net_tags() -> Array[StringName]:
	_ensure_loaded()
	var result: Array[StringName] = []
	result.assign(_net_tags)
	return result


## Returns the net index of [param tag], or [code]-1[/code] when it is not in the net table.
static func get_net_index(tag: StringName) -> int:
	_ensure_loaded()
	return int(_net_index.get(tag, -1))


## Returns the tag at [param index] in the net table, or [code]&""[/code] when out of range.
static func get_tag_at_net_index(index: int) -> StringName:
	_ensure_loaded()
	if index < 0 or index >= _net_tags.size():
		return &""
	return _net_tags[index]


## Returns a 32-bit fingerprint of the sorted net tag table. Compare it in your own network code to
## reject mismatched registries before decoding net indices, since [method apply_packed_array]
## carries tag names rather than indices.
static func get_net_fingerprint() -> int:
	_ensure_loaded()
	return _net_fingerprint


## Clears cached metadata and forces the next query to reload project settings and tag sources.
## Also invalidates [GameplayTagSettings] caches.
static func invalidate() -> void:
	Settings.invalidate_cache()
	_loaded_generation = -1
	_allowed_cache.clear()


static func _ensure_loaded() -> void:
	if _loaded_generation == Settings.cache_generation:
		return
	_rebuild()
	_loaded_generation = Settings.cache_generation


static func _rebuild() -> void:
	_allowed_cache.clear()
	_allowed_cache_generation = Settings.cache_generation
	_explicit_definitions.clear()
	_tag_paths.clear()
	_comments.clear()
	_parents.clear()
	_children.clear()
	_all_tags.clear()
	_explicit_tags.clear()
	_net_tags.clear()
	_net_index.clear()
	_net_fingerprint = 0

	var definitions: Dictionary = Settings.get_tag_definitions()
	var local_comments: Dictionary = Settings.get_local_tag_comments()
	var paths: Dictionary = {}

	for tag_variant: Variant in definitions:
		var tag: String = String(tag_variant)
		var definition: Dictionary = definitions[tag_variant]
		var comment: String = String(definition.get("comment", ""))
		var source: String = String(definition.get("source", ""))
		_explicit_definitions[tag] = {"comment": comment, "source": source}
		_tag_paths[tag] = true
		paths[tag] = true
		var parts: PackedStringArray = tag.split(".", false)
		var accumulated: String = ""
		for i: int in parts.size():
			accumulated = parts[i] if i == 0 else (accumulated + "." + parts[i])
			_tag_paths[accumulated] = true
			paths[accumulated] = true

	# Runtime registrations overlay the project/source tags for this session only.
	for tag_variant: Variant in _runtime_tags:
		var tag: String = String(tag_variant)
		var comment: String = String(_runtime_tags[tag_variant].get("comment", ""))
		if _explicit_definitions.has(tag):
			var existing_comment: String = String(_explicit_definitions[tag].get("comment", ""))
			if not comment.is_empty() and existing_comment.is_empty():
				_explicit_definitions[tag]["comment"] = comment
			continue
		_explicit_definitions[tag] = {"comment": comment, "source": ""}
		_tag_paths[tag] = true
		paths[tag] = true
		var runtime_parts: PackedStringArray = tag.split(".", false)
		var runtime_accumulated: String = ""
		for i: int in runtime_parts.size():
			runtime_accumulated = (
				runtime_parts[i]
				if i == 0
				else (runtime_accumulated + "." + runtime_parts[i])
			)
			_tag_paths[runtime_accumulated] = true
			paths[runtime_accumulated] = true

	# Comments for implicit namespaces come from project comments (when set) or nothing.
	for path_variant: Variant in paths:
		var path: String = String(path_variant)
		var comment: String = ""
		if _explicit_definitions.has(path):
			comment = String(_explicit_definitions[path].get("comment", ""))
		if comment.is_empty() and local_comments.has(path):
			comment = String(local_comments[path])
		if not comment.is_empty():
			_comments[path] = comment

	_children[""] = []
	for path_variant: Variant in paths:
		var path: String = String(path_variant)
		_children[path] = []
		var parts: PackedStringArray = path.split(".", false)
		var parents: Array[String] = []
		var accumulated: String = ""
		for i: int in parts.size():
			accumulated = parts[i] if i == 0 else (accumulated + "." + parts[i])
			if i < parts.size() - 1:
				parents.append(accumulated)
		_parents[path] = parents

	for path_variant: Variant in paths:
		var path: String = String(path_variant)
		var dot_index: int = path.rfind(".")
		var parent_key: String = "" if dot_index < 0 else path.substr(0, dot_index)
		if _children.has(parent_key):
			(_children[parent_key] as Array).append(path)

	for key_variant: Variant in _children:
		var child_list: Array = _children[key_variant]
		child_list.sort()

	var explicit_names: Array = _explicit_definitions.keys()
	explicit_names.sort()
	for name_variant: Variant in explicit_names:
		_explicit_tags.append(StringName(String(name_variant)))

	var all_names: Array = paths.keys()
	all_names.sort()
	for name_variant: Variant in all_names:
		var tag_name := StringName(String(name_variant))
		_all_tags.append(tag_name)
		_net_tags.append(tag_name)
		_net_index[tag_name] = _net_tags.size() - 1

	var joined := PackedStringArray()
	for name_variant: Variant in all_names:
		joined.append(String(name_variant))
	_net_fingerprint = _compute_fingerprint(joined)


static func _collect_children(parent_key: String, recursive: bool, out: PackedStringArray) -> void:
	var children: Variant = _children.get(parent_key, [])
	for child_variant: Variant in children:
		var child_key: String = String(child_variant)
		out.append(child_key)
		if recursive:
			_collect_children(child_key, true, out)


static func _to_string_name_array(strings: PackedStringArray) -> Array[StringName]:
	var result: Array[StringName] = []
	for value: String in strings:
		result.append(StringName(value))
	return result


static func _compute_fingerprint(tags: PackedStringArray) -> int:
	var digest: PackedByteArray = "\n".join(tags).sha256_buffer()
	if digest.size() < 4:
		return 0
	var fingerprint: int = 0
	for i: int in 4:
		fingerprint = (fingerprint << 8) | int(digest[i])
	return fingerprint
