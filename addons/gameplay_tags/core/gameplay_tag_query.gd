@tool
## A composable boolean expression tree for matching against a [GameplayTagContainer].
##
## [GameplayTagQuery] supports both leaf tag-list checks ([enum MatchType].ALL_TAGS,
## [enum MatchType].ANY_TAGS, [enum MatchType].NO_TAGS and their [code]_EXACT[/code] variants) and nested
## logical combinators ([enum MatchType].AND_QUERIES, [enum MatchType].OR_QUERIES, [enum MatchType].NOT_QUERIES).
## Evaluation is a single short-circuiting pass with no heap allocations.[br][br]
## [b]Empty nodes impose no constraint:[/b] a leaf without tags, or a combinator without non-empty
## children, is skipped by its parent and evaluates to [code]true[/code] on its own.[br][br]
## [b]Null containers[/b] are treated as an empty container, so [code]NO_TAGS[/code] passes and
## [code]ALL_TAGS[/code] fails, consistently at every nesting level.[br][br]
## [b]Cycles:[/b] a query can never contain itself (directly or indirectly). Such sub-queries are rejected
## when assigned, and evaluation stops at [constant MAX_DEPTH] as a safety net.[br][br]
## [b]Example:[/b]
## [codeblock]
## var can_cast := GameplayTagQuery.all_of([
##     GameplayTagQuery.make_all([&"State.Combat"]),
##     GameplayTagQuery.make_any([&"Ability.Magic.Fireball", &"Ability.Magic.IceBolt"]),
##     GameplayTagQuery.make_none([&"State.Dead", &"State.Debuff"])
## ])
## if player_tags.matches_query(can_cast):
##     cast_spell()
##
## print(can_cast.describe())
## # (ALL(State.Combat) AND ANY(Ability.Magic.Fireball, Ability.Magic.IceBolt) AND NONE(State.Dead, State.Debuff))
## [/codeblock]
class_name GameplayTagQuery
extends Resource

## Defines how [member tags] or [member sub_queries] are evaluated during [method matches].
enum MatchType {
	## Container must hierarchically match every tag in [member tags].
	ALL_TAGS,
	## Container must hierarchically match at least one tag in [member tags].
	ANY_TAGS,
	## Container must not hierarchically match any tag in [member tags].
	NO_TAGS,
	## Container must identically match every tag in [member tags].
	ALL_TAGS_EXACT,
	## Container must identically match at least one tag in [member tags].
	ANY_TAGS_EXACT,
	## Container must not identically match any tag in [member tags].
	NO_TAGS_EXACT,
	## Logical AND: every non-empty query in [member sub_queries] must return [code]true[/code].
	AND_QUERIES,
	## Logical OR: at least one non-empty query in [member sub_queries] must return [code]true[/code].
	OR_QUERIES,
	## Logical NOR: no non-empty query in [member sub_queries] may return [code]true[/code].
	NOT_QUERIES,
}

## Maximum nesting depth accepted during evaluation.
const MAX_DEPTH: int = 32

const _FALSE: int = 0
const _TRUE: int = 1
const _UNCONSTRAINED: int = -1

## Logical operator used to evaluate this query node. The Inspector only shows the property that
## matters for the selected mode ([member tags] or [member sub_queries]).
@export var match_type: MatchType = MatchType.ALL_TAGS:
	set(value):
		match_type = value
		notify_property_list_changed()

## Leaf tags evaluated when [member match_type] is set to a [code]*_TAGS[/code] mode.
@export_custom(PROPERTY_HINT_NONE, "GameplayTag") var tags: Array[StringName] = []

## Child queries evaluated when [member match_type] is set to a [code]*_QUERIES[/code] combinator mode.
## Entries that would create a cycle are rejected on assignment.
@export var sub_queries: Array[GameplayTagQuery] = []:
	set(value):
		sub_queries = _reject_cycles(value)

static var _empty_container: GameplayTagContainer


func _validate_property(property: Dictionary) -> void:
	var is_combinator: bool = _is_combinator()
	if property.name == "tags" and is_combinator:
		property.usage = PROPERTY_USAGE_STORAGE
	elif property.name == "sub_queries" and not is_combinator:
		property.usage = PROPERTY_USAGE_STORAGE


## Returns [code]true[/code] if this query imposes no constraints (it evaluates to [code]true[/code] for any container).
func is_empty() -> bool:
	return _evaluate(_get_empty_container(), 0) == _UNCONSTRAINED


## Evaluates this query against [param container] using short-circuit logic.
## A [code]null[/code] container behaves like an empty container.
func matches(container: GameplayTagContainer) -> bool:
	var target: GameplayTagContainer = container if container != null else _get_empty_container()
	return _evaluate(target, 0) != _FALSE


## Returns a readable representation of the expression, e.g. [code](ALL(A.B) AND NONE(C))[/code].
func describe() -> String:
	return _describe(0)


## Creates a leaf query requiring all [param target_tags] to match (hierarchically unless [param exact] is [code]true[/code]).
static func make_all(target_tags: Array[StringName], exact: bool = false) -> GameplayTagQuery:
	var q := GameplayTagQuery.new()
	q.match_type = MatchType.ALL_TAGS_EXACT if exact else MatchType.ALL_TAGS
	q.tags = target_tags.duplicate()
	return q


## Creates a leaf query requiring at least one tag in [param target_tags] to match.
static func make_any(target_tags: Array[StringName], exact: bool = false) -> GameplayTagQuery:
	var q := GameplayTagQuery.new()
	q.match_type = MatchType.ANY_TAGS_EXACT if exact else MatchType.ANY_TAGS
	q.tags = target_tags.duplicate()
	return q


## Creates a leaf query requiring none of [param target_tags] to match.
static func make_none(target_tags: Array[StringName], exact: bool = false) -> GameplayTagQuery:
	var q := GameplayTagQuery.new()
	q.match_type = MatchType.NO_TAGS_EXACT if exact else MatchType.NO_TAGS
	q.tags = target_tags.duplicate()
	return q


## Creates a composite [code]AND[/code] query where every sub-query in [param queries] must succeed.
static func all_of(queries: Array[GameplayTagQuery]) -> GameplayTagQuery:
	var q := GameplayTagQuery.new()
	q.match_type = MatchType.AND_QUERIES
	q.sub_queries = queries
	return q


## Creates a composite [code]OR[/code] query where at least one sub-query in [param queries] must succeed.
static func any_of(queries: Array[GameplayTagQuery]) -> GameplayTagQuery:
	var q := GameplayTagQuery.new()
	q.match_type = MatchType.OR_QUERIES
	q.sub_queries = queries
	return q


## Creates a composite [code]NOT / NOR[/code] query where none of [param queries] may succeed.
static func none_of(queries: Array[GameplayTagQuery]) -> GameplayTagQuery:
	var q := GameplayTagQuery.new()
	q.match_type = MatchType.NOT_QUERIES
	q.sub_queries = queries
	return q


static func _get_empty_container() -> GameplayTagContainer:
	if _empty_container == null:
		_empty_container = GameplayTagContainer.new()
	return _empty_container


func _is_combinator() -> bool:
	return (
		match_type == MatchType.AND_QUERIES
		or match_type == MatchType.OR_QUERIES
		or match_type == MatchType.NOT_QUERIES
	)


# Returns _TRUE, _FALSE or _UNCONSTRAINED (this node has nothing to check). One pass, no allocations.
func _evaluate(container: GameplayTagContainer, depth: int) -> int:
	if depth > MAX_DEPTH:
		push_error("GameplayTagQuery: maximum nesting depth (%d) exceeded. Is there a cyclic sub_query?" % MAX_DEPTH)
		return _FALSE

	match match_type:
		MatchType.AND_QUERIES:
			var constrained: bool = false
			for sub: GameplayTagQuery in sub_queries:
				if sub == null:
					continue
				var result: int = sub._evaluate(container, depth + 1)
				if result == _FALSE:
					return _FALSE
				if result == _TRUE:
					constrained = true
			return _TRUE if constrained else _UNCONSTRAINED

		MatchType.OR_QUERIES:
			var constrained: bool = false
			for sub: GameplayTagQuery in sub_queries:
				if sub == null:
					continue
				var result: int = sub._evaluate(container, depth + 1)
				if result == _TRUE:
					return _TRUE
				if result == _FALSE:
					constrained = true
			return _FALSE if constrained else _UNCONSTRAINED

		MatchType.NOT_QUERIES:
			var constrained: bool = false
			for sub: GameplayTagQuery in sub_queries:
				if sub == null:
					continue
				var result: int = sub._evaluate(container, depth + 1)
				if result == _TRUE:
					return _FALSE
				if result == _FALSE:
					constrained = true
			return _TRUE if constrained else _UNCONSTRAINED

		_:
			return _evaluate_leaf(container)


func _evaluate_leaf(container: GameplayTagContainer) -> int:
	if tags.is_empty():
		return _UNCONSTRAINED

	match match_type:
		MatchType.ALL_TAGS:
			for tag: StringName in tags:
				if not container.has_tag(tag):
					return _FALSE
			return _TRUE

		MatchType.ANY_TAGS:
			for tag: StringName in tags:
				if container.has_tag(tag):
					return _TRUE
			return _FALSE

		MatchType.NO_TAGS:
			for tag: StringName in tags:
				if container.has_tag(tag):
					return _FALSE
			return _TRUE

		MatchType.ALL_TAGS_EXACT:
			for tag: StringName in tags:
				if not container.has_tag_exact(tag):
					return _FALSE
			return _TRUE

		MatchType.ANY_TAGS_EXACT:
			for tag: StringName in tags:
				if container.has_tag_exact(tag):
					return _TRUE
			return _FALSE

		MatchType.NO_TAGS_EXACT:
			for tag: StringName in tags:
				if container.has_tag_exact(tag):
					return _FALSE
			return _TRUE

	return _FALSE


func _describe(depth: int) -> String:
	if depth > MAX_DEPTH:
		return "<too deep>"

	match match_type:
		MatchType.ALL_TAGS:
			return "ALL(%s)" % _join_tags()
		MatchType.ANY_TAGS:
			return "ANY(%s)" % _join_tags()
		MatchType.NO_TAGS:
			return "NONE(%s)" % _join_tags()
		MatchType.ALL_TAGS_EXACT:
			return "ALL_EXACT(%s)" % _join_tags()
		MatchType.ANY_TAGS_EXACT:
			return "ANY_EXACT(%s)" % _join_tags()
		MatchType.NO_TAGS_EXACT:
			return "NONE_EXACT(%s)" % _join_tags()
		MatchType.AND_QUERIES:
			return "(%s)" % _join_sub_queries(" AND ", depth)
		MatchType.OR_QUERIES:
			return "(%s)" % _join_sub_queries(" OR ", depth)
		MatchType.NOT_QUERIES:
			return "NOT(%s)" % _join_sub_queries(" OR ", depth)

	return "?"


func _join_tags() -> String:
	var parts := PackedStringArray()
	for tag: StringName in tags:
		parts.append(String(tag))
	return ", ".join(parts)


func _join_sub_queries(separator: String, depth: int) -> String:
	var parts := PackedStringArray()
	for sub: GameplayTagQuery in sub_queries:
		if sub != null:
			parts.append(sub._describe(depth + 1))
	return separator.join(parts)


func _reject_cycles(candidates: Array[GameplayTagQuery]) -> Array[GameplayTagQuery]:
	var clean: Array[GameplayTagQuery] = []
	for sub: GameplayTagQuery in candidates:
		if sub != null and (sub == self or sub._references(self, 0)):
			push_error("GameplayTagQuery: rejected a sub_query that would create a cycle.")
			continue
		clean.append(sub)
	return clean


# Returns true if [param target] is reachable through sub_queries (or if the tree is too deep to tell).
func _references(target: GameplayTagQuery, depth: int) -> bool:
	if depth > MAX_DEPTH:
		return true
	for sub: GameplayTagQuery in sub_queries:
		if sub == null:
			continue
		if sub == target or sub._references(target, depth + 1):
			return true
	return false
