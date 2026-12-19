@tool
## A hierarchical, stack-counted container for managing [StringName] Gameplay Tags at runtime.
##
## [b]Storage model (Unreal-style):[/b] each container stores only the active explicit tags
## ([code]_tags[/code]) and the deduplicated implicit parent tags ([code]_parent_tags[/code]).
## Stack counts above [code]1[/code] live in a sparse dictionary, so normal single-stack tags
## cost no dictionary entries. There is no per-container ancestor dictionary and no global
## ancestor cache: hierarchical checks scan the small tag arrays, just like Unreal's
## FGameplayTagContainer.[br][br]
## Signals are queued while they are being delivered, so a listener that mutates the container
## still produces an ordered event stream (the current batch finishes before the nested batch).[br][br]
## [b]Tag naming:[/b] segments separated by dots, using letters, digits and underscores
## (e.g. [code]State.Debuff.Stunned[/code]). Runtime mutations ignore malformed names, matching
## Unreal's tag validation. Prefer the generated [code]Tags[/code] constants over raw strings.[br][br]
## [b]Instancing:[/b] containers are [i]Local to Scene[/i] by default, so every scene instance gets its own
## independent copy. In code, [code]var b = a[/code] still aliases the same Resource; use
## [method create_runtime_copy] (or [code]duplicate()[/code] before adding runtime tags) when you need
## an independent copy.[br][br]
## [b]Inspector Export Patterns:[/b]
## [codeblock]
## # 1. Full container (unique per scene instance automatically)
## @export var tag_container: GameplayTagContainer
##
## # 2. Single tag picker (via hint or automatic "gameplay_tag" property name)
## @export_custom(PROPERTY_HINT_NONE, "GameplayTag") var ability_tag: StringName
## @export var gameplay_tag: StringName
##
## # 3. Lightweight multi-tag array without a Resource wrapper
## @export_custom(PROPERTY_HINT_NONE, "GameplayTag") var blocked_tags: Array[StringName]
## @export var gameplay_tags: Array[StringName]
##
## # 4. Composable boolean tag query
## @export var activation_query: GameplayTagQuery
## [/codeblock][br]
## [b]Runtime Usage:[/b]
## [codeblock]
## func _ready() -> void:
##     if tag_container == null:
##         tag_container = GameplayTagContainer.new()
##     tag_container.tags_changed.connect(_on_tags_changed)
##     tag_container.add_tag(Tags.State.Debuff.STUNNED)
##
##     print(tag_container.has_tag(Tags.State.Debuff.SELF))        # true (hierarchical match)
##     print(tag_container.has_tag_exact(Tags.State.Debuff.SELF))  # false (exact match)
## [/codeblock]
class_name GameplayTagContainer
extends Resource

## Emitted when a tag goes from a stack count of [code]0[/code] to [code]1[/code] or more.
signal tag_added(tag: StringName)

## Emitted when a tag's stack count reaches [code]0[/code] and the tag is completely removed.
signal tag_removed(tag: StringName)

## Emitted on [i]every[/i] stack count change of [param tag] (including 0 <-> 1 transitions).
## Useful for stack counters in UI. Emitted after [signal tag_added] / [signal tag_removed].
signal tag_count_changed(tag: StringName, old_count: int, new_count: int)

## Emitted whenever the set of active tags changes (after [signal tag_added] or [signal tag_removed]).
signal tags_changed

## Emitted when [method send_event] is called to dispatch transient, non-persistent tag events.
signal gameplay_event(event_tag: StringName, payload: Variant)

const _Settings := preload("res://addons/gameplay_tags/core/gameplay_tag_settings.gd")
const _Registry := preload("res://addons/gameplay_tags/core/gameplay_tag_registry.gd")

## Upper bound for a single tag's stack count (protects against corrupt or malicious payloads).
const MAX_STACK_COUNT: int = 1_000_000

const _EV_ADDED: int = 0
const _EV_REMOVED: int = 1
const _EV_COUNT: int = 2
const _EV_TAGS_CHANGED: int = 3

## Template tags applied when the resource is loaded or edited in the Inspector.[br]
## [b]Note:[/b] assigning a new array resets the container to that template (diff signals are emitted).
## Appending to the existing array in place does [i]not[/i] update the runtime state.
## Duplicate entries become stack counts on that tag.
@export var initial_tags: Array[StringName] = []:
	set(value):
		initial_tags = value
		_rebuild_from_initial()

# Explicit active tags (unique, insertion order).
var _tags: Array[StringName] = []

# Deduplicated ancestors of _tags that are not already explicit tags.
var _parent_tags: Array[StringName] = []

# Sparse stack counts: only tags whose count is > 1 appear here (everything else is 1).
var _counts: Dictionary[StringName, int] = {}

# Pending signal events while emitting (keeps ordering correct under re-entrant mutations).
var _pending_events: Array = []
var _is_emitting: bool = false


func _init() -> void:
	resource_local_to_scene = true


func _to_string() -> String:
	return "GameplayTagContainer<%s>" % get_debug_string().replace("\n", ", ")


## Kept for backwards compatibility. The container no longer uses a global ancestor cache.
static func clear_ancestor_cache() -> void:
	pass


## Returns [code]true[/code] if [param tag] is a valid tag (or, in strict validation mode, a
## registered tag or implicit parent namespace in the [GameplayTagRegistry] tree).
static func _is_valid_tag(tag: StringName) -> bool:
	if tag == &"" or not _Settings.is_valid_tag(String(tag)):
		return false
	if _Settings.get_strict_validation():
		return _Registry.is_registered(tag, true)
	return true


# Adds every proper ancestor of a valid tag to _parent_tags without duplicating entries.
func _append_parents_for(tag: StringName) -> void:
	var tag_str: String = String(tag)
	var dot_idx: int = tag_str.find(".")
	while dot_idx != -1:
		var parent_str: String = tag_str.substr(0, dot_idx)
		if not parent_str.is_empty() and not parent_str.ends_with("."):
			var parent := StringName(parent_str)
			if not _tags.has(parent) and not _parent_tags.has(parent):
				_parent_tags.append(parent)
		dot_idx = tag_str.find(".", dot_idx + 1)


# Recomputes implicit parents after explicit tags are removed.
func _rebuild_parent_tags() -> void:
	_parent_tags.clear()
	for tag: StringName in _tags:
		_append_parents_for(tag)


func _enqueue_change(tag: StringName, old_count: int, new_count: int) -> void:
	if old_count == new_count:
		return
	if old_count == 0:
		_pending_events.append([_EV_ADDED, tag, old_count, new_count])
	elif new_count == 0:
		_pending_events.append([_EV_REMOVED, tag, old_count, new_count])
	_pending_events.append([_EV_COUNT, tag, old_count, new_count])


# Delivers events in order. Mutations made by listeners append to the queue and are delivered
# after the current batch instead of recursing mid-batch.
func _flush_events() -> void:
	if _is_emitting:
		return
	_is_emitting = true
	var index: int = 0
	while index < _pending_events.size():
		var event: Array = _pending_events[index]
		index += 1
		match int(event[0]):
			_EV_ADDED:
				tag_added.emit(event[1])
			_EV_REMOVED:
				tag_removed.emit(event[1])
			_EV_COUNT:
				tag_count_changed.emit(event[1], int(event[2]), int(event[3]))
			_EV_TAGS_CHANGED:
				tags_changed.emit()
	_pending_events.clear()
	_is_emitting = false


# Reconciles the container with a full desired state { StringName: int } (missing tags are removed).
# All state is updated before signals are emitted, so listeners never see a half-applied state.
func _apply_counts(target: Dictionary) -> void:
	var old_counts: Dictionary = {}
	for tag: StringName in _tags:
		old_counts[tag] = _counts.get(tag, 1)

	var changes: Array = []
	for existing: StringName in old_counts:
		if not target.has(existing):
			changes.append([existing, int(old_counts[existing]), 0])

	for tag_variant: Variant in target:
		var tag := StringName(tag_variant)
		var new_count: int = clampi(int(target[tag_variant]), 0, MAX_STACK_COUNT)
		var old_count: int = int(old_counts.get(tag, 0))
		if new_count != old_count:
			changes.append([tag, old_count, new_count])

	if changes.is_empty():
		return

	_tags.clear()
	_parent_tags.clear()
	_counts.clear()
	for tag_variant: Variant in target:
		var count: int = clampi(int(target[tag_variant]), 0, MAX_STACK_COUNT)
		if count <= 0:
			continue
		var tag := StringName(tag_variant)
		_tags.append(tag)
		if count > 1:
			_counts[tag] = count
	for tag: StringName in _tags:
		_append_parents_for(tag)

	var presence_changed: bool = false
	for change: Array in changes:
		var change_tag: StringName = change[0]
		var old_count: int = change[1]
		var new_count: int = change[2]
		if old_count == 0 or new_count == 0:
			presence_changed = true
		_enqueue_change(change_tag, old_count, new_count)
	if presence_changed:
		_pending_events.append([_EV_TAGS_CHANGED])
	_flush_events()


func _rebuild_from_initial() -> void:
	var target: Dictionary = {}
	for raw_tag: StringName in initial_tags:
		var resolved: StringName = _Settings.resolve_redirect(raw_tag)
		if not _is_valid_tag(resolved):
			continue
		target[resolved] = mini(int(target.get(resolved, 0)) + 1, MAX_STACK_COUNT)
	_apply_counts(target)


## Creates a container from a list of tags (one stack each). Invalid or empty entries are ignored.[br]
## Convenience for code-built containers: [code]GameplayTagContainer.from_tags([&"State.Dead"])[/code].
static func from_tags(tags: Array[StringName]) -> GameplayTagContainer:
	var container := GameplayTagContainer.new()
	container.add_tags(tags)
	return container


## Adds [param count] stacks of [param tag] to the container. Returns [code]true[/code] if the
## state changed (invalid names and non-positive counts are ignored).[br]
## Emits [signal tag_added] and [signal tags_changed] only if [param tag] was not already active.
## [signal tag_count_changed] is emitted on every change.
func add_tag(tag: StringName, count: int = 1) -> bool:
	if count <= 0 or not _is_valid_tag(tag):
		return false

	var idx: int = _tags.find(tag)
	if idx == -1:
		var added: int = mini(count, MAX_STACK_COUNT)
		_tags.append(tag)
		_parent_tags.erase(tag)
		if added > 1:
			_counts[tag] = added
		_append_parents_for(tag)
		_enqueue_change(tag, 0, added)
		_pending_events.append([_EV_TAGS_CHANGED])
		_flush_events()
		return true

	var old_count: int = _counts.get(tag, 1)
	var new_count: int = mini(old_count + count, MAX_STACK_COUNT)
	if new_count == old_count:
		return false
	if new_count > 1:
		_counts[tag] = new_count
	else:
		_counts.erase(tag)
	_enqueue_change(tag, old_count, new_count)
	_flush_events()
	return true


## Adds a single stack of every valid tag in [param tags].
func add_tags(tags: Array[StringName]) -> void:
	for tag: StringName in tags:
		add_tag(tag, 1)


## Adds all active tags and stacks from [param other] into this container.
func add_container(other: GameplayTagContainer) -> void:
	if other == null or other == self:
		return
	for tag: StringName in other._tags:
		add_tag(tag, other.get_tag_count(tag))


## Decrements the stack count of [param tag] by [code]1[/code], or removes all stacks immediately
## when [param force_remove_all] is [code]true[/code]. Returns [code]true[/code] if the state changed.[br]
## [b]Unreal note:[/b] pass [code]true[/code] (or use [method remove_tag_all]) to remove the tag
## outright like Unreal's [code]RemoveTag[/code].
func remove_tag(tag: StringName, force_remove_all: bool = false) -> bool:
	var idx: int = _tags.find(tag)
	if idx == -1:
		return false

	var old_count: int = _counts.get(tag, 1)
	var new_count: int = 0 if (force_remove_all or old_count <= 1) else old_count - 1
	if new_count == old_count:
		return false

	if new_count == 0:
		_tags.remove_at(idx)
		_counts.erase(tag)
		_rebuild_parent_tags()
		_enqueue_change(tag, old_count, 0)
		_pending_events.append([_EV_TAGS_CHANGED])
	else:
		if new_count > 1:
			_counts[tag] = new_count
		else:
			_counts.erase(tag)
		_enqueue_change(tag, old_count, new_count)
	_flush_events()
	return true


## Removes every stack of [param tag] immediately (same as [code]remove_tag(tag, true)[/code]).
func remove_tag_all(tag: StringName) -> bool:
	return remove_tag(tag, true)


## Removes one stack (or every stack when [param force_remove_all] is [code]true[/code]) of every tag
## listed in [param tags]. See [method remove_tag].
func remove_tags(tags: Array[StringName], force_remove_all: bool = false) -> void:
	for tag: StringName in tags:
		remove_tag(tag, force_remove_all)


## Sets the stack count of [param tag] to exactly [param count] (values [code]<= 0[/code] remove the
## tag). Returns [code]true[/code] if the state changed.
func set_tag_count(tag: StringName, count: int) -> bool:
	if not _is_valid_tag(tag):
		return false

	var idx: int = _tags.find(tag)
	var old_count: int = int(_counts.get(tag, 1)) if idx != -1 else 0
	var new_count: int = clampi(count, 0, MAX_STACK_COUNT)
	if new_count == old_count:
		return false

	if new_count == 0:
		_tags.remove_at(idx)
		_counts.erase(tag)
		_rebuild_parent_tags()
		_enqueue_change(tag, old_count, 0)
		_pending_events.append([_EV_TAGS_CHANGED])
	else:
		if idx == -1:
			_tags.append(tag)
			_parent_tags.erase(tag)
			_append_parents_for(tag)
			_enqueue_change(tag, 0, new_count)
			_pending_events.append([_EV_TAGS_CHANGED])
		else:
			_enqueue_change(tag, old_count, new_count)
		if new_count > 1:
			_counts[tag] = new_count
		else:
			_counts.erase(tag)
	_flush_events()
	return true


## Returns [code]true[/code] if the container holds [param query_tag] or any descendant tag
## (e.g., [code]&"State.Movement"[/code] matches [code]&"State.Movement.Dashing"[/code]).
func has_tag(query_tag: StringName) -> bool:
	return _tags.has(query_tag) or _parent_tags.has(query_tag)


## Returns [code]true[/code] only if the exact [param query_tag] is present in the container.
func has_tag_exact(query_tag: StringName) -> bool:
	return _tags.has(query_tag)


## Returns the exact stack count of [param query_tag], or [code]0[/code] if not present.
func get_tag_count(query_tag: StringName) -> int:
	if not _tags.has(query_tag):
		return 0
	return _counts.get(query_tag, 1)


## Returns the total stack count of [param query_tag] combined with all of its active descendant tags.
func get_hierarchical_tag_count(query_tag: StringName) -> int:
	if query_tag == &"":
		return 0
	var prefix: String = String(query_tag) + "."
	var total: int = 0
	for tag: StringName in _tags:
		if tag == query_tag or String(tag).begins_with(prefix):
			total += int(_counts.get(tag, 1))
	return total


## Returns [code]true[/code] if at least one tag in [param query_tags] matches hierarchically.
func has_any(query_tags: Array[StringName]) -> bool:
	for tag: StringName in query_tags:
		if has_tag(tag):
			return true
	return false


## Returns [code]true[/code] if every tag in [param query_tags] matches hierarchically.
func has_all(query_tags: Array[StringName]) -> bool:
	for tag: StringName in query_tags:
		if not has_tag(tag):
			return false
	return true


## Returns [code]true[/code] if at least one tag in [param query_tags] matches identically.
func has_any_exact(query_tags: Array[StringName]) -> bool:
	for tag: StringName in query_tags:
		if _tags.has(tag):
			return true
	return false


## Returns [code]true[/code] if every tag in [param query_tags] matches identically.
func has_all_exact(query_tags: Array[StringName]) -> bool:
	for tag: StringName in query_tags:
		if not _tags.has(tag):
			return false
	return true


static func _matches_filter_tag(tag: StringName, filter_tags: Array[StringName]) -> bool:
	var tag_str: String = String(tag)
	for filter_tag: StringName in filter_tags:
		if filter_tag == &"":
			continue
		if tag == filter_tag:
			return true
		if tag_str.begins_with(String(filter_tag) + "."):
			return true
	return false


## Returns a new container with the active tags that match any tag in [param filter_tags]
## hierarchically (Unreal-style filter). Stack counts are preserved on the returned tags.
func filter(filter_tags: Array[StringName]) -> GameplayTagContainer:
	var result := GameplayTagContainer.new()
	for tag: StringName in _tags:
		if _matches_filter_tag(tag, filter_tags):
			result.add_tag(tag, get_tag_count(tag))
	return result


## Returns a new container with the active tags that appear identically in [param filter_tags].
func filter_exact(filter_tags: Array[StringName]) -> GameplayTagContainer:
	var result := GameplayTagContainer.new()
	for tag: StringName in _tags:
		if filter_tags.has(tag):
			result.add_tag(tag, get_tag_count(tag))
	return result


## Evaluates a [GameplayTagQuery] against this container. Returns [code]true[/code] if [param query] is [code]null[/code].
func matches_query(query: GameplayTagQuery) -> bool:
	if query == null:
		return true
	return query.matches(self)


## Dispatches a transient [signal gameplay_event] with optional [param payload] without storing the tag.
func send_event(event_tag: StringName, payload: Variant = null) -> void:
	if event_tag != &"":
		gameplay_event.emit(event_tag, payload)


## Returns the active exact tags (deduplicated). Pass [code]true[/code] to also include implicit parents.
func get_all_tags(include_parents: bool = false) -> Array[StringName]:
	var result: Array[StringName] = []
	result.assign(_tags)
	if include_parents:
		for parent: StringName in _parent_tags:
			if not result.has(parent):
				result.append(parent)
	return result


## Returns the implicit parent tags currently tracked for hierarchical matching.
func get_parent_tags() -> Array[StringName]:
	var result: Array[StringName] = []
	result.assign(_parent_tags)
	return result


## Returns the number of active exact tags (stack counts do not affect this value).
func size() -> int:
	return _tags.size()


## Returns [code]true[/code] if no tags are currently active.
func is_empty() -> bool:
	return _tags.is_empty()


## Removes all active tags immediately and emits [signal tag_removed] for each before [signal tags_changed].
func clear() -> void:
	_apply_counts({})


## Unreal-style alias for [method clear].
func reset() -> void:
	clear()


## Creates an independent runtime duplicate (initial tags [i]and[/i] current stacks, no signal connections)
## so instances never share mutable tag state.
func create_runtime_copy() -> GameplayTagContainer:
	var copy := GameplayTagContainer.new()
	copy.initial_tags = initial_tags.duplicate()
	copy._tags.assign(_tags)
	copy._parent_tags.assign(_parent_tags)
	copy._counts.clear()
	for tag: StringName in _counts:
		copy._counts[tag] = _counts[tag]
	return copy


## Serializes active tags into a compact [PackedStringArray] for network replication or save games.[br]
## Format: one entry per distinct tag, sorted for stable replication. Stacks above 1 are encoded as
## [code]"Tag*N"[/code] (e.g. [code]"State.Debuff.Stunned*3"[/code]).
func to_packed_array() -> PackedStringArray:
	var arr := PackedStringArray()
	var names: Array[String] = []
	for tag: StringName in _tags:
		names.append(String(tag))
	names.sort()
	for name: String in names:
		var count: int = _counts.get(StringName(name), 1)
		if count == 1:
			arr.append(name)
		else:
			arr.append("%s*%d" % [name, count])
	return arr


## Reconciles local tag state against a replicated [param incoming] array, emitting signals only for actual diffs.[br]
## Accepts the compact [code]"Tag*N"[/code] format as well as the legacy format where a tag is repeated once per stack.
## Redirects from [ProjectSettings] are applied to every entry; malformed entries are ignored.
func apply_packed_array(incoming: PackedStringArray) -> void:
	var target: Dictionary = {}
	for entry: String in incoming:
		if entry.is_empty():
			continue
		var tag_name: String = entry
		var count: int = 1

		var star_idx: int = entry.rfind("*")
		if star_idx > 0:
			var suffix: String = entry.substr(star_idx + 1)
			if suffix.is_valid_int():
				var parsed: int = suffix.to_int()
				if parsed <= 0:
					continue
				tag_name = entry.substr(0, star_idx)
				count = mini(parsed, MAX_STACK_COUNT)

		if not _Settings.is_valid_tag(tag_name):
			continue
		var resolved: StringName = _Settings.resolve_redirect(StringName(tag_name))
		if not _is_valid_tag(resolved):
			continue
		target[resolved] = mini(int(target.get(resolved, 0)) + count, MAX_STACK_COUNT)

	_apply_counts(target)


## Formats all active tags and their stack counts into a human-readable string for debug overlays.
func get_debug_string() -> String:
	if _tags.is_empty():
		return "[No Active Tags]"

	var lines := PackedStringArray()
	var names: Array[String] = []
	for tag: StringName in _tags:
		names.append(String(tag))
	names.sort()

	for name: String in names:
		var count: int = _counts.get(StringName(name), 1)
		if count > 1:
			lines.append("%s (x%d)" % [name, count])
		else:
			lines.append(name)

	return "\n".join(lines)
