@tool
## Shared constants and helpers used by every script of the Gameplay Tags addon.
##
## This script is intentionally a plain [RefCounted] without a [code]class_name[/code], so it never
## pollutes the global class list. Other scripts load it with
## [code]const _Settings := preload("res://addons/gameplay_tags/gameplay_tag_settings.gd")[/code].[br][br]
## It owns three responsibilities:[br]
## - The [ProjectSettings] paths used by the addon.[br]
## - Reading, normalizing and validating the list of registered tags.[br]
## - Resolving [i]redirects[/i] (old tag name -> new tag name) when loading serialized data.
extends RefCounted

## [PackedStringArray] with every registered tag (e.g. [code]State.Debuff.Stunned[/code]).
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

## Default path for the generated root constants script ([code]Tags[/code]).
const DEFAULT_OUTPUT_PATH := "res://addons/gameplay_tags/tags.gd"
## Default [code]class_name[/code] of the generated root constants script.
const DEFAULT_CLASS_NAME := "Tags"
## First line of every generated file. Files without it are never overwritten.
const GENERATED_HEADER := "# AUTO-GENERATED FILE - DO NOT EDIT MANUALLY"
## Maximum redirect chain length followed by [method resolve_redirect] before warning.
const MAX_REDIRECT_HOPS: int = 8

static var _redirects: Dictionary[StringName, StringName] = {}
static var _redirects_loaded: bool = false
static var _lookup_cache: Dictionary[StringName, bool] = {}
static var _lookup_valid: bool = false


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


## Returns the registered tags (normalized, deduplicated, original order preserved).
static func get_registered_tags() -> PackedStringArray:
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


## Returns a cached lookup [code]{ StringName: true }[/code] of every registered tag [b]and[/b] all
## of its parents. Used to highlight unregistered tags in the Inspector.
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


## Adds [param tag] to the registered tags and saves the project. Returns [code]true[/code] on success
## (also when the tag was already registered). Invalid formats are rejected. Editor use only.
static func register_tag(tag: String) -> bool:
	var normalized := normalize_tag(tag)
	if not is_valid_tag(normalized):
		return false

	var current := get_registered_tags()
	if current.has(normalized):
		return true

	var previous := current.duplicate()
	current.append(normalized)
	ProjectSettings.set_setting(SETTING_TAGS, current)
	invalidate_cache()

	var err: Error = ProjectSettings.save()
	if err != OK:
		ProjectSettings.set_setting(SETTING_TAGS, previous)
		invalidate_cache()
		push_error("GameplayTags: Failed to save project settings (Error: %d)." % err)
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


## Drops cached settings. Called by the editor plugin whenever [ProjectSettings] change.
static func invalidate_cache() -> void:
	_redirects_loaded = false
	_lookup_valid = false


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
