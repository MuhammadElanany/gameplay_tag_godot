# Gameplay Tags for Godot

[![Godot 4.4+](https://img.shields.io/badge/Godot-4.4%2B-478cbf?logo=godotengine&logoColor=white)](https://godotengine.org)
[![License: MIT](https://img.shields.io/github/license/MohammedElenany/gameplay_tag_godot)](LICENSE)
[![Version](https://img.shields.io/badge/version-1.3.0-blue)](addons/gameplay_tags/plugin.cfg)

**English** | [العربية](README.ar.md)

Hierarchical **Gameplay Tags** for Godot 4, modeled on the tag system of Unreal Engine's Gameplay Ability System (GAS). Use them instead of scattered booleans and flat node groups to describe:

| What | Example |
|---|---|
| States | `State.Debuff.Stunned` |
| Abilities | `Ability.Magic.Fireball` |
| Damage types | `Damage.Element.Fire` |
| Complex conditions | `AND` / `OR` / `NOT` through `GameplayTagQuery` |

Tags are managed centrally in **Project Settings**, picked from a tree in the **Inspector**, and exposed as auto-generated GDScript constants (`Tags.STATE_DEBUFF_STUNNED`) so typos become compile-time errors instead of silent bugs.

## Features

- **O(1) hierarchical and exact lookups.** `has_tag(&"State.Debuff")` matches `State.Debuff.Stunned`. An internal ancestor index means no loops and no temporary strings at runtime.
- **Stack counting.** If two sources apply `State.Debuff.Stunned` and one ends, the tag stays active until the second one removes it.
- **Composable queries.** `GameplayTagQuery` supports `ALL` / `ANY` / `NONE` (hierarchical or exact) plus nested `AND` / `OR` / `NOR`, evaluated in a single short-circuiting pass without allocations. Cycles are rejected.
- **Type-safe constants.** `tags.gd` is generated from Project Settings, including parent tags, and does not need to be an Autoload.
- **Inspector integration.** A lazy-loaded tree picker for `GameplayTagContainer`, `Array[StringName]`, a single `StringName` and `GameplayTagQuery`, with search, in-place "add new tag", highlighting of unregistered tags, and automatic Undo/Redo.
- **Reactive signals.** `tag_added`, `tag_removed`, `tag_count_changed`, `tags_changed`, plus `gameplay_event` for transient events that are not stored.
- **Network and save friendly.** A compact `PackedStringArray` format (`"Tag*N"`), and `apply_packed_array()` only emits signals for real differences.
- **Safe renaming.** A redirect table maps old tag names to new ones when loading serialized data.
- **Documented in the editor.** Every public member has `##` doc comments, visible in the F1 help.

## Requirements

- **Godot 4.4 or newer** (the scripts use typed dictionaries).

## Installation

1. Download this repository (**Code > Download ZIP**) or clone it:
   ```bash
   git clone https://github.com/MohammedElenany/gameplay_tag_godot.git
   ```
2. Copy the `addons/gameplay_tags` folder into your project's `addons` folder. The path must stay `res://addons/gameplay_tags/` because the scripts `preload` each other by that path.
3. Reload the project (**Project > Reload Current Project**).
4. Enable **Gameplay Tags Editor** in **Project Settings > Plugins**.

On first activation the plugin generates `res://addons/gameplay_tags/tags.gd` and registers its settings under **Project Settings > Gameplay Tags > Config**.

```
res://addons/gameplay_tags/
├── gameplay_tag_container.gd   # runtime state
├── gameplay_tag_query.gd       # AND / OR / NOT queries
├── gameplay_tag_settings.gd    # settings paths, normalization, redirects
├── plugin.cfg
├── plugin.gd                   # settings + tags.gd generation
├── tag_inspector_plugin.gd     # hooks the Inspector up to the pickers
├── tag_editor_property.gd      # the picker UI
├── LICENSE
└── tags.gd                     # generated
```

## Quick start

```gdscript
extends CharacterBody3D

@export var tags: GameplayTagContainer   # every scene instance gets its own copy
@export var can_cast: GameplayTagQuery

func _ready() -> void:
	if tags == null:
		tags = GameplayTagContainer.new()
	tags.tag_added.connect(_on_tag_added)
	tags.tag_count_changed.connect(_on_stacks_changed)

func stun(duration: float) -> void:
	tags.add_tag(Tags.STATE_DEBUFF_STUNNED)
	await get_tree().create_timer(duration).timeout
	tags.remove_tag(Tags.STATE_DEBUFF_STUNNED)

func try_cast() -> void:
	if tags.has_tag(Tags.STATE_DEBUFF):          # any debuff (hierarchical match)
		return
	if tags.matches_query(can_cast):
		cast_fireball()
```

### Hierarchical vs. exact matching

```gdscript
tags.add_tag(&"State.Debuff.Stunned")

tags.has_tag(&"State.Debuff")                 # true  (a parent matches any child)
tags.has_tag(&"State")                        # true
tags.has_tag_exact(&"State.Debuff")           # false
tags.has_tag_exact(&"State.Debuff.Stunned")   # true
```

### Stack counting

```gdscript
tags.add_tag(&"State.Debuff.Stunned")      # count = 1  -> tag_added
tags.add_tag(&"State.Debuff.Stunned")      # count = 2  -> tag_count_changed only
tags.remove_tag(&"State.Debuff.Stunned")   # count = 1  -> still active
tags.remove_tag(&"State.Debuff.Stunned")   # count = 0  -> tag_removed
```

### Blocking and requirement checks in your own systems

```gdscript
@export_custom(PROPERTY_HINT_NONE, "GameplayTag") var blocked_tags: Array[StringName] = []

func can_apply(target_tags: GameplayTagContainer) -> bool:
	for blocked: StringName in blocked_tags:
		if target_tags.has_tag(blocked):   # &"State.Debuff" blocks every debuff
			return false
	return true
```

### Transient events

```gdscript
tags.gameplay_event.connect(func(event_tag: StringName, payload: Variant) -> void:
	if event_tag == &"Event.Hit":
		print("Hit for ", payload["damage"]))

tags.send_event(&"Event.Hit", {"damage": 12})   # not stored in the container
```

## Inspector

| Export | Result |
|---|---|
| `@export var c: GameplayTagContainer` | Multi-select picker for `initial_tags` |
| `@export_custom(PROPERTY_HINT_NONE, "GameplayTag") var t: StringName` | Single-tag picker |
| `@export var gameplay_tag: StringName` | Single-tag picker (by name) |
| `@export_custom(PROPERTY_HINT_NONE, "GameplayTag") var ts: Array[StringName]` | Multi-select picker |
| `@export var gameplay_tags: Array[StringName]` | Multi-select picker (by name) |
| `@export var q: GameplayTagQuery` | Query editor (shows `tags` or `sub_queries` depending on the match type) |

Picker details:

- The tree is built on the first click and collapsed to the current selection.
- Searching only toggles visibility; the tree is not rebuilt.
- Type a name in **New tag** at the bottom of the popup to register it in Project Settings (saved immediately).
- Tags that are not registered (typos, old names) are shown in **orange** with a tooltip.
- The popup flips upwards when there is no room below the button.

The picker supports `StringName` and `Array[StringName]` properties only (not `String` or `PackedStringArray`).

## API reference

### `GameplayTagContainer`

**Signals**

| Signal | Emitted when |
|---|---|
| `tag_added(tag)` | A tag's count goes from 0 to 1 or more |
| `tag_removed(tag)` | A tag's count reaches 0 |
| `tag_count_changed(tag, old_count, new_count)` | **Any** change of a tag's count |
| `tags_changed` | The set of active tags changes |
| `gameplay_event(event_tag, payload)` | `send_event()` is called |

For one change the order is `tag_added` / `tag_removed`, then `tag_count_changed`, then `tags_changed`. All internal state is updated **before** the first signal, so handlers always see a consistent container. This also holds for `clear()`, `apply_packed_array()` and `initial_tags`.

**Methods**

| Method | Description |
|---|---|
| `add_tag(tag, count = 1)` / `add_tags(tags)` | Add stacks |
| `remove_tag(tag, force_remove_all = false)` / `remove_tags(tags, force_remove_all = false)` | Remove one stack, or all of them |
| `set_tag_count(tag, count)` | Set the exact count (`<= 0` removes the tag) |
| `has_tag(tag)` | O(1), hierarchical |
| `has_tag_exact(tag)` | O(1), exact |
| `has_any(tags)` / `has_all(tags)` | Hierarchical, over a list |
| `has_any_exact(tags)` / `has_all_exact(tags)` | Exact, over a list |
| `get_tag_count(tag)` | Stack count of the tag itself |
| `get_hierarchical_tag_count(tag)` | Stacks of the tag plus all its descendants |
| `matches_query(query)` | Evaluate a `GameplayTagQuery` (`null` returns `true`) |
| `send_event(tag, payload = null)` | Fire a transient event |
| `get_all_tags()` | All active tags |
| `is_empty()` / `clear()` | |
| `create_runtime_copy()` | Independent copy (initial tags and current stacks) |
| `to_packed_array()` / `apply_packed_array(arr)` | Serialization for network or save games |
| `get_debug_string()` | Text for debug overlays |
| `static clear_ancestor_cache()` | Empty the shared ancestor cache (rarely needed) |

`initial_tags` is the template applied on load. Assigning a new array resets the container to that template and emits diff signals. Appending to the existing array in place does **not** update the runtime state.

### `GameplayTagQuery`

| `MatchType` | Meaning |
|---|---|
| `ALL_TAGS` / `ANY_TAGS` / `NO_TAGS` | Hierarchical: all / any / none of `tags` |
| `ALL_TAGS_EXACT` / `ANY_TAGS_EXACT` / `NO_TAGS_EXACT` | The same, with exact matching |
| `AND_QUERIES` | Every sub-query must match |
| `OR_QUERIES` | At least one sub-query must match |
| `NOT_QUERIES` | No sub-query may match (NOR) |

```gdscript
var can_cast := GameplayTagQuery.all_of([
	GameplayTagQuery.make_all([Tags.STATE_COMBAT]),
	GameplayTagQuery.make_any([Tags.ABILITY_MAGIC_FIREBALL, &"Ability.Magic.IceBolt"]),
	GameplayTagQuery.make_none([Tags.STATE_DEAD, Tags.STATE_DEBUFF]),
])

print(can_cast.describe())
# (ALL(State.Combat) AND ANY(Ability.Magic.Fireball, Ability.Magic.IceBolt) AND NONE(State.Dead, State.Debuff))
```

Helpers: `make_all`, `make_any`, `make_none` (with an optional `exact` flag), `all_of`, `any_of`, `none_of`, and `describe()`.

Evaluation rules:

- **Empty nodes impose no constraint.** A leaf without tags, or a combinator without non-empty children, is skipped by its parent and evaluates to `true` on its own.
- **A `null` container behaves like an empty container** at every nesting level (`NO_TAGS` passes, `ALL_TAGS` fails).
- Evaluation is a single short-circuiting pass with no allocations.
- A `sub_query` that would create a cycle is rejected on assignment with `push_error`. Nesting is also capped at `MAX_DEPTH = 32` at evaluation time. The check runs on assignment, so adding a cyclic entry in place to an existing array is not caught until evaluation hits the depth cap.

### Generated constants

```gdscript
Tags.STATE                    # &"State"           (when parent constants are enabled)
Tags.STATE_DEBUFF             # &"State.Debuff"
Tags.STATE_DEBUFF_STUNNED     # &"State.Debuff.Stunned"
```

- Each constant has a `##` comment with the full tag name, so it shows in autocomplete.
- A constant name is the tag's letters and digits in upper case, separated by `_`. Collisions get a `_2`, `_3`, ... suffix.
- CamelCase is not split: `State.FireDamage` becomes `STATE_FIREDAMAGE`. This keeps names stable between versions.
- To regenerate manually: **Project > Tools > Regenerate Gameplay Tags Script**.

## Settings

Found under **Project Settings > Gameplay Tags > Config** (no Advanced Settings needed).

| Setting | Default | Description |
|---|---|---|
| `registered_tags` | Example list | Every registered tag (`PackedStringArray`) |
| `generated_script_path` | `res://addons/gameplay_tags/tags.gd` | Where constants are written. Must start with `res://` and end with `.gd` |
| `generate_parent_constants` | `true` | Also generate constants for parent tags |
| `generated_class_name` | `Tags` | Class name of the generated script. Change it if your project already has a `Tags` class |
| `redirects` | `{}` | `"old tag": "new tag"` map applied when loading serialized data |

**The generator never overwrites a file that does not start with the line `# AUTO-GENERATED FILE - DO NOT EDIT MANUALLY`**, so a wrong output path cannot destroy one of your scripts.

Tag naming: dot-separated segments (`Category.Sub.Leaf`) made of ASCII letters, digits and underscores. Anything else produces a warning and is dropped from the generated constant name. Stray or doubled dots and surrounding spaces are cleaned up automatically.

## Renaming tags safely (redirects)

Renaming a tag in `registered_tags` does not touch your saved scenes and `.tres` files. Add a redirect so old data keeps working:

```
redirects = { "State.Stunned": "State.Debuff.Stunned" }
```

Redirects apply to **serialized data** only:

- `initial_tags` on load or assignment.
- `apply_packed_array()` (network and save games).

They are intentionally **not** applied to `has_tag()` or `add_tag()` since those are hot paths. Update your code to the new `Tags.*` constants. Old tags in the Inspector show in orange until you update them. Redirects resolve names at load time; they do not rewrite `.tscn` / `.tres` files on disk.

## Networking and saving

```gdscript
# Sender
var payload: PackedStringArray = tags.to_packed_array()

# Receiver
tags.apply_packed_array(payload)   # signals fire for real differences only
```

One entry per distinct tag. Stacks above 1 are written as `"Tag*N"`:

```
["State.Debuff.Stunned*3", "State.Dead"]
```

- Payload size no longer grows with the stack count.
- The legacy format (the name repeated once per stack) is still accepted.
- Stack counts are capped at `MAX_STACK_COUNT = 1,000,000` to protect against corrupt payloads.

## Performance notes

- `has_tag`, `has_tag_exact` and the `has_*` helpers are O(1) with no string creation.
- `add_tag` / `remove_tag` use a static ancestor cache that is computed once per distinct tag, so no string work happens after a tag's first use.
- Query evaluation is linear in the size of the query tree.
- Memory: every deep tag (`A.B.C.D`) stores a counter for each ancestor. That is a great fit for tens or hundreds of tags per object, but not for thousands of deep tags per object.
- The ancestor cache is static, shared by all containers, and grows with the number of distinct tags. If you generate a huge number of one-off tags at runtime, call `GameplayTagContainer.clear_ancestor_cache()` now and then.

## Troubleshooting

| Problem | Cause and fix |
|---|---|
| `Tags` autocomplete is missing | **Project > Tools > Regenerate Gameplay Tags Script**, then reload the project |
| `Refusing to overwrite ...` | The file at `generated_script_path` was not generated by the plugin. Change the path or delete the file |
| A `Tags` class already exists in my project | Change `generated_class_name` |
| Every enemy shares the same tags | Containers are *Local to Scene* by default. For intentional sharing, create the container in code and set `resource_local_to_scene = false` |
| A tag is orange in the Inspector | It is not in `registered_tags`. Register it with **New tag** or fix the name |
| A `sub_query` disappeared | It would have created a cycle. Check the `push_error` message |
| Cyclic reference error between `GameplayTagContainer` and `GameplayTagQuery` | Change the `matches_query` parameter type in the container to `Resource` and call `query.call("matches", self)` |

## Known limitations

- Tags only. There are no gameplay effects, cooldowns or attributes in this plugin.
- Redirects resolve names at load time and do not rewrite files on disk.
- Tags can be added from the picker, but renaming or deleting them from the UI is not supported yet; edit `registered_tags` directly.
- Containers are *Local to Scene* by default; sharing one on purpose needs a line of code (see Troubleshooting).

## Contributing

Issues and pull requests are welcome. Please keep everything inside `addons/gameplay_tags/`, document public members with `##` comments, and describe how you tested the change.

## Changelog

### 1.3.0

**Container**
- Static ancestor cache: `add_tag` / `remove_tag` allocate nothing after a tag's first use.
- New `tag_count_changed(tag, old, new)` signal and `set_tag_count()`.
- Signals are emitted **after** the state is fully updated (`apply_packed_array`, `clear`, `initial_tags`).
- `initial_tags` emits diff signals instead of silently resetting the state.
- Compact `"Tag*N"` network format (legacy format still accepted) and a stack-count cap.
- *Local to Scene* by default.
- `matches_query` is typed as `GameplayTagQuery`; added `_to_string()`.
- Redirect support when loading.

**Query**
- Single-pass evaluation (previously repeated `is_empty()` calls made it quadratic with depth).
- Cycle protection (rejected on assignment, plus a depth cap).
- A `null` container behaves as an empty container at every level.
- `make_*` helpers copy their arrays instead of sharing them.
- `describe()`, and the Inspector hides `tags` / `sub_queries` depending on the match type.

**Plugin and editor**
- Shared `gameplay_tag_settings.gd` (no duplicated setting paths).
- Settings visible without Advanced Settings.
- The generator never overwrites files it did not create, and validates the output path and class name.
- New settings: `generated_class_name` and `redirects`.
- Generated constants have `##` comments; warnings for unsupported characters.
- Picker: add tags from the popup, collapse to the current selection, orange unregistered tags, flips upwards when needed, pooled pill buttons.

### 1.2.0

- Initial version.

## License

[MIT](LICENSE) © 2026 Muhammad Elanany
