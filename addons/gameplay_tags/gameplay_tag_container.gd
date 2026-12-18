@tool
## A hierarchical, stack-counted container for managing [StringName] Gameplay Tags at runtime.
##
## [GameplayTagContainer] provides O(1) hierarchical and exact tag lookups through an internal
## ancestor index, reference-counted tag stacking, reactive signals, instant gameplay events and
## compact [PackedStringArray] serialization for multiplayer synchronization.[br][br]
## [b]Tag naming:[/b] segments separated by dots, using letters, digits and underscores
## (e.g. [code]State.Debuff.Stunned[/code]). Prefer the generated [code]Tags[/code] constants over raw strings.[br][br]
## [b]Instancing:[/b] containers are [i]Local to Scene[/i] by default, so every scene instance gets its own
## independent copy. To share one container on purpose, create it in code, set
## [code]resource_local_to_scene = false[/code] and pass the reference around.[br][br]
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
##     tag_container.tag_added.connect(_on_tag_added)
##     tag_container.add_tag(Tags.STATE_DEBUFF_STUNNED)
##
##     print(tag_container.has_tag(Tags.STATE_DEBUFF))        # true (hierarchical match)
##     print(tag_container.has_tag_exact(Tags.STATE_DEBUFF))  # false (exact match)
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

const _Settings := preload("res://addons/gameplay_tags/gameplay_tag_settings.gd")

## Upper bound for a single tag's stack count (protects against corrupt or malicious payloads).
const MAX_STACK_COUNT: int = 1_000_000

## Template tags applied when the resource is loaded or edited in the Inspector.[br]
## [b]Note:[/b] assigning a new array resets the container to that template (diff signals are emitted).
## Appending to the existing array in place does [i]not[/i] update the runtime state.
@export var initial_tags: Array[StringName] = []:
	set(value):
		initial_tags = value
		_rebuild_from_initial()

# Exact stack counts per active tag.
var _tag_counts: Dictionary[StringName, int] = {}

# Hierarchical counts for O(1) lookup: every tag counts itself plus all of its descendants' stacks.
var _ancestor_counts: Dictionary[StringName, int] = {}

# { StringName: Array[StringName] } proper ancestors of each tag, computed once per distinct tag so
# add/remove never allocate strings after the first use of a tag.
static var _ancestor_cache: Dictionary = {}


func _init() -> void:
	resource_local_to_scene = true


func _to_string() -> String:
	return "GameplayTagContainer<%s>" % get_debug_string().replace("\n", ", ")


## Clears the shared ancestor cache. Only needed if your game generates a huge number of one-off tags.
static func clear_ancestor_cache() -> void:
	_ancestor_cache.clear()


static func _get_ancestors(tag: StringName) -> Array:
	var cached: Variant = _ancestor_cache.get(tag)
	if cached != null:
		return cached

	var ancestors: Array[StringName] = []
	var tag_str: String = String(tag)
	var dot_idx: int = tag_str.find(".")
	while dot_idx != -1:
		var parent_str: String = tag_str.substr(0, dot_idx)
		if not parent_str.is_empty() and not parent_str.ends_with("."):
			ancestors.append(StringName(parent_str))
		dot_idx = tag_str.find(".", dot_idx + 1)

	_ancestor_cache[tag] = ancestors
	return ancestors


func _modify_ancestors(tag: StringName, delta: int) -> void:
	for ancestor: StringName in _get_ancestors(tag):
		_bump_ancestor(ancestor, delta)
	_bump_ancestor(tag, delta)


func _bump_ancestor(key: StringName, delta: int) -> void:
	var new_val: int = _ancestor_counts.get(key, 0) + delta
	if new_val <= 0:
		_ancestor_counts.erase(key)
	else:
		_ancestor_counts[key] = new_val


# Updates internal state only (no signals). Returns Vector2i(old_count, new_count) after clamping.
func _set_count_silent(tag: StringName, requested_count: int) -> Vector2i:
	var old_count: int = _tag_counts.get(tag, 0)
	var new_count: int = clampi(requested_count, 0, MAX_STACK_COUNT)
	if new_count == old_count:
		return Vector2i(old_count, old_count)

	if new_count == 0:
		_tag_counts.erase(tag)
	else:
		_tag_counts[tag] = new_count
	_modify_ancestors(tag, new_count - old_count)
	return Vector2i(old_count, new_count)


func _emit_count_change(tag: StringName, old_count: int, new_count: int) -> void:
	var presence_changed: bool = old_count == 0 or new_count == 0
	if old_count == 0:
		tag_added.emit(tag)
	elif new_count == 0:
		tag_removed.emit(tag)
	tag_count_changed.emit(tag, old_count, new_count)
	if presence_changed:
		tags_changed.emit()


# Reconciles the container with a full desired state { StringName: int } (missing tags are removed).
# All state is updated first and signals are emitted afterwards, so listeners never see a half-applied state.
func _apply_counts(target: Dictionary) -> void:
	var changes: Array = []

	for existing: StringName in _tag_counts.keys():
		if not target.has(existing):
			var removed := _set_count_silent(existing, 0)
			changes.append([existing, removed.x, removed.y])

	for tag: StringName in target:
		var change := _set_count_silent(tag, int(target[tag]))
		if change.x != change.y:
			changes.append([tag, change.x, change.y])

	if changes.is_empty():
		return

	var presence_changed: bool = false
	for change: Array in changes:
		var tag: StringName = change[0]
		var old_count: int = change[1]
		var new_count: int = change[2]
		if old_count == 0:
			tag_added.emit(tag)
			presence_changed = true
		elif new_count == 0:
			tag_removed.emit(tag)
			presence_changed = true
		tag_count_changed.emit(tag, old_count, new_count)

	if presence_changed:
		tags_changed.emit()


func _rebuild_from_initial() -> void:
	var target: Dictionary = {}
	for tag: StringName in initial_tags:
		if tag == &"":
			continue
		var resolved: StringName = _Settings.resolve_redirect(tag)
		target[resolved] = int(target.get(resolved, 0)) + 1
	_apply_counts(target)


## Adds [param count] stacks of [param tag] to the container.[br]
## Emits [signal tag_added] and [signal tags_changed] only if [param tag] was not already active.
## [signal tag_count_changed] is emitted on every change.
func add_tag(tag: StringName, count: int = 1) -> void:
	if tag == &"" or count <= 0:
		return

	var current: int = _tag_counts.get(tag, 0)
	var change := _set_count_silent(tag, current + count)
	if change.x != change.y:
		_emit_count_change(tag, change.x, change.y)


## Adds a single stack of every tag in [param tags].
func add_tags(tags: Array[StringName]) -> void:
	for tag: StringName in tags:
		add_tag(tag, 1)


## Decrements the stack count of [param tag] by [code]1[/code], or removes all stacks immediately
## when [param force_remove_all] is [code]true[/code].[br]
## Emits [signal tag_removed] and [signal tags_changed] when the remaining stack count reaches [code]0[/code].
func remove_tag(tag: StringName, force_remove_all: bool = false) -> void:
	var current: int = _tag_counts.get(tag, 0)
	if current == 0:
		return

	var target: int = 0 if (force_remove_all or current <= 1) else current - 1
	var change := _set_count_silent(tag, target)
	if change.x != change.y:
		_emit_count_change(tag, change.x, change.y)


## Removes every tag listed in [param tags]. See [method remove_tag] for [param force_remove_all].
func remove_tags(tags: Array[StringName], force_remove_all: bool = false) -> void:
	for tag: StringName in tags:
		remove_tag(tag, force_remove_all)


## Sets the stack count of [param tag] to exactly [param count] (values [code]<= 0[/code] remove the tag).
func set_tag_count(tag: StringName, count: int) -> void:
	if tag == &"":
		return
	var change := _set_count_silent(tag, count)
	if change.x != change.y:
		_emit_count_change(tag, change.x, change.y)


## Returns [code]true[/code] in O(1) if the container holds [param query_tag] or any descendant tag
## (e.g., [code]&"State.Movement"[/code] matches [code]&"State.Movement.Dashing"[/code]).
func has_tag(query_tag: StringName) -> bool:
	return _ancestor_counts.has(query_tag)


## Returns [code]true[/code] in O(1) only if the exact [param query_tag] is present in the container.
func has_tag_exact(query_tag: StringName) -> bool:
	return _tag_counts.has(query_tag)


## Returns the exact stack count of [param query_tag], or [code]0[/code] if not present.
func get_tag_count(query_tag: StringName) -> int:
	return _tag_counts.get(query_tag, 0)


## Returns the total stack count of [param query_tag] combined with all of its active descendant tags.
func get_hierarchical_tag_count(query_tag: StringName) -> int:
	return _ancestor_counts.get(query_tag, 0)


## Returns [code]true[/code] if at least one tag in [param query_tags] matches hierarchically.
func has_any(query_tags: Array[StringName]) -> bool:
	for tag: StringName in query_tags:
		if _ancestor_counts.has(tag):
			return true
	return false


## Returns [code]true[/code] if every tag in [param query_tags] matches hierarchically.
func has_all(query_tags: Array[StringName]) -> bool:
	for tag: StringName in query_tags:
		if not _ancestor_counts.has(tag):
			return false
	return true


## Returns [code]true[/code] if at least one tag in [param query_tags] matches identically.
func has_any_exact(query_tags: Array[StringName]) -> bool:
	for tag: StringName in query_tags:
		if _tag_counts.has(tag):
			return true
	return false


## Returns [code]true[/code] if every tag in [param query_tags] matches identically.
func has_all_exact(query_tags: Array[StringName]) -> bool:
	for tag: StringName in query_tags:
		if not _tag_counts.has(tag):
			return false
	return true


## Evaluates a [GameplayTagQuery] against this container. Returns [code]true[/code] if [param query] is [code]null[/code].
func matches_query(query: GameplayTagQuery) -> bool:
	if query == null:
		return true
	return query.matches(self)


## Dispatches a transient [signal gameplay_event] with optional [param payload] without storing the tag.
func send_event(event_tag: StringName, payload: Variant = null) -> void:
	if event_tag != &"":
		gameplay_event.emit(event_tag, payload)


## Returns an array containing all currently active exact tags (deduplicated).
func get_all_tags() -> Array[StringName]:
	var result: Array[StringName] = []
	result.assign(_tag_counts.keys())
	return result


## Returns [code]true[/code] if no tags are currently active.
func is_empty() -> bool:
	return _tag_counts.is_empty()


## Removes all active tags immediately and emits [signal tag_removed] for each before [signal tags_changed].
func clear() -> void:
	_apply_counts({})


## Creates an independent runtime duplicate (initial tags [i]and[/i] current stacks) so instances never
## share mutable tag state. Rarely needed because containers are Local to Scene by default.
func create_runtime_copy() -> GameplayTagContainer:
	var copy := GameplayTagContainer.new()
	copy.initial_tags = initial_tags.duplicate()
	copy._apply_counts(_tag_counts)
	return copy


## Serializes active tags into a compact [PackedStringArray] for network replication or save games.[br]
## Format: one entry per distinct tag. Stacks above 1 are encoded as [code]"Tag*N"[/code]
## (e.g. [code]"State.Debuff.Stunned*3"[/code]), so the payload size no longer grows with the stack count.
func to_packed_array() -> PackedStringArray:
	var arr := PackedStringArray()
	for tag: StringName in _tag_counts:
		var count: int = _tag_counts[tag]
		if count == 1:
			arr.append(String(tag))
		else:
			arr.append("%s*%d" % [String(tag), count])
	return arr


## Reconciles local tag state against a replicated [param incoming] array, emitting signals only for actual diffs.[br]
## Accepts the compact [code]"Tag*N"[/code] format as well as the legacy format where a tag is repeated once per stack.
## Redirects from [ProjectSettings] are applied to every entry.
func apply_packed_array(incoming: PackedStringArray) -> void:
	var target: Dictionary = {}
	for entry: String in incoming:
		var tag_name: String = entry
		var count: int = 1

		var star_idx: int = entry.rfind("*")
		if star_idx > 0:
			var suffix: String = entry.substr(star_idx + 1)
			if suffix.is_valid_int():
				tag_name = entry.substr(0, star_idx)
				count = mini(suffix.to_int(), MAX_STACK_COUNT)

		if count <= 0:
			continue

		var resolved: StringName = _Settings.resolve_redirect(StringName(tag_name))
		if resolved == &"":
			continue
		target[resolved] = mini(int(target.get(resolved, 0)) + count, MAX_STACK_COUNT)

	_apply_counts(target)


## Formats all active tags and their stack counts into a human-readable string for debug overlays.
func get_debug_string() -> String:
	if _tag_counts.is_empty():
		return "[No Active Tags]"

	var lines := PackedStringArray()
	var keys: Array = _tag_counts.keys()
	keys.sort()

	for tag: StringName in keys:
		var count: int = _tag_counts[tag]
		if count > 1:
			lines.append("%s (x%d)" % [String(tag), count])
		else:
			lines.append(String(tag))

	return "\n".join(lines)
