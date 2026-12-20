# Gameplay Tags for Godot

[![Godot 4.4+](https://img.shields.io/badge/Godot-4.4%2B-478cbf?logo=godotengine&logoColor=white)](https://godotengine.org)
[![License: MIT](https://img.shields.io/github/license/MuhammadElanany/gameplay_tag_godot)](LICENSE)
[![Version](https://img.shields.io/badge/version-1.5.2-blue)](addons/gameplay_tags/plugin.cfg)

**English** | [العربية](README.ar.md)

Hierarchical **Gameplay Tags** for Godot 4, modeled on the tag system of Unreal Engine's Gameplay Ability System (GAS). Use them instead of scattered booleans and flat node groups to describe:

| What | Example |
|---|---|
| States | `State.Debuff.Stunned` |
| Abilities | `Ability.Magic.Fireball` |
| Damage types | `Damage.Element.Fire` |
| Complex conditions | `AND` / `OR` / `NOT` through `GameplayTagQuery` |

Tags are managed centrally in **Project Settings**, picked from a tree in the **Inspector**, and exposed as auto-generated scoped GDScript constants (`Tags.State.Debuff.STUNNED`) so typos become compile-time errors instead of silent bugs.

## Features

- **Hierarchical and exact lookups.** `has_tag(&"State.Debuff")` matches `State.Debuff.Stunned`, and `has_tag_exact()` checks only the exact tag. Containers store just the active explicit tags plus deduplicated implicit parents, and lookups allocate nothing.
- **Stack counting.** If two sources apply `State.Debuff.Stunned` and one ends, the tag stays active until the second one removes it.
- **Composable queries.** `GameplayTagQuery` supports `ALL` / `ANY` / `NONE` (hierarchical or exact) plus nested `AND` / `OR` / `NOR`, evaluated in a single short-circuiting pass without allocations. Cycles are rejected.
- **Type-safe, scoped constants.** The generator writes `generated/tags.gd` plus one script per namespace in `generated/tags_ns/`. Each namespace is preloaded as a constant, so the GDScript language server offers completions at every depth (`Tags.State.Debuff.` suggests `SILENCED`, `STUNNED` and `SELF`), and `SELF` gives you the namespace's own parent tag (`Tags.State.Debuff.SELF`). No Autoload is needed.
- **Project-wide usage indexing.** Right-click any tag in the picker and choose **Find Usages...**. The index scans `.gd`, `.tscn` and `.tres` files for generated constants and quoted raw tag strings (including single-segment root tags), then reports counts per file. It skips `res://addons/` and configured tag source files.
- **Safe rename and delete.** Renaming a tag family rewrites direct generated constants and exact quoted tag strings, records redirects for old serialized data, and rolls back if saving fails. Deleting a tag family that is still referenced is blocked and shows the usage summary. Rename and Delete only change tags stored in Project Settings; tag families containing a tag defined in an external tag source are read-only and blocked with a message naming the source file. The Rename dialog warns you to save open scenes and scripts first.
- **Inspector integration.** A lazy-loaded tree picker for `GameplayTagContainer`, `Array[StringName]`, a single `StringName` and `GameplayTagQuery`, with search, a context menu (Add, Rename, Delete, Find Usages...), in-place new tags, highlighting of unregistered tags, the tag icon, and automatic Undo/Redo.
- **Reactive signals.** `tag_added`, `tag_removed`, `tag_count_changed`, `tags_changed`, plus `gameplay_event` for transient events that are not stored. Signals are queued during delivery, so mutations made by listeners produce an ordered event stream.
- **Network and save friendly.** A compact, sorted `PackedStringArray` format (`"Tag*N"`); the legacy repeated format is still accepted, and `apply_packed_array()` only emits signals for real differences. `GameplayTagRegistry` also exposes a deterministic net-index table and a 32-bit registry fingerprint you can compare in your own network code to reject mismatched tag tables before decoding net indices (the packed-array format itself carries tag names, not indices).
- **Runtime registry and hierarchy API.** `GameplayTagRegistry` mirrors Unreal's `UGameplayTagsManager` at the level this addon needs: `request_tag()`, `is_registered()`, parent/child/root enumeration, comment and source lookup, and a deterministic net-index table. Optional in-memory `register_tag()` / `unregister_tag()` lets mods and gameplay code add tags at runtime.
- **Strict validation (optional).** Turn on `strict_validation` and `GameplayTagContainer` rejects tags that are not in the registered tree (implicit parent namespaces still count). Great for catching typos in save data and network payloads.
- **Tag comments and external sources.** Tags can carry a documentation comment (shown in generated `##` docs and autocomplete), and you can load additional tags from `.json`, `.csv` or `.tres`/`.res` (a `GameplayTagTable` resource) tag sources. Project tags come first and their comments override source comments. Source-defined tags are read-only in the picker.
- **Hardened code generation.** Generated files are written atomically, never overwrite or delete files without the generated header, verify every expected file exists before skipping, heal deleted namespace scripts mid-session, and include the codegen version in the regeneration state. A headless CLI checks for drift in your project's CI.
- **Safe renaming (redirects).** A redirect table maps old tag names to new ones when loading serialized data.
- **Documented in the editor.** Every public member has `##` doc comments, visible in the F1 help.

## Requirements

- **Godot 4.4 or newer** (the scripts use typed dictionaries).

## Installation

1. Download this repository (**Code > Download ZIP**) or clone it:
   ```bash
   git clone https://github.com/MuhammadElanany/gameplay_tag_godot.git
   ```
2. Copy the `addons/gameplay_tags` folder into your project's `addons` folder. The path must stay `res://addons/gameplay_tags/` because the scripts `preload` each other by that path.
3. Reload the project (**Project > Reload Current Project**).
4. Enable **Gameplay Tags Editor** in **Project Settings > Plugins**.

On first activation the plugin generates `res://addons/gameplay_tags/generated/tags.gd` and its `res://addons/gameplay_tags/generated/tags_ns/` namespace scripts, and registers its settings under **Project Settings > Gameplay Tags > Config**.

```
res://addons/gameplay_tags/
├── plugin.cfg
├── plugin.gd                      # settings + auto-generation lifecycle
├── icon.svg                       # tag icon used by the picker
├── core/                          # runtime scripts
│   ├── gameplay_tag_container.gd  # runtime state
│   ├── gameplay_tag_query.gd      # AND / OR / NOT queries
│   ├── gameplay_tag_registry.gd   # runtime registry and hierarchy API
│   ├── gameplay_tag_settings.gd   # settings paths, normalization, redirects
│   └── gameplay_tag_table.gd      # reusable tag table resource (external tag sources)
├── editor/                        # editor-only scripts
│   ├── tag_editor_property.gd     # the picker UI
│   ├── tag_inspector_plugin.gd    # hooks the Inspector up to the pickers
│   └── gameplay_tag_usage_index.gd  # project-wide reference scanner and rewriter
├── codegen/                       # code generator + CI entry point
│   ├── gameplay_tag_codegen.gd    # code generator, integrity checks, atomic writes
│   └── gameplay_tag_codegen_cli.gd  # headless --check entry point for CI
└── generated/                     # auto-generated files (commit them)
    ├── tags.gd                    # generated root script
    └── tags_ns/                   # generated namespace scripts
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
	tags.add_tag(Tags.State.Debuff.STUNNED)
	await get_tree().create_timer(duration).timeout
	tags.remove_tag(Tags.State.Debuff.STUNNED)

func try_cast() -> void:
	if tags.has_tag(Tags.State.Debuff.SELF):     # any debuff (hierarchical match)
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
		print("Hit for ", payload["damage"])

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
| `@export var q: GameplayTagQuery` | Query editor (shows `tags` or `sub_queries` depending on the match type; `tags` uses the tag picker) |

Picker details:

- The tag icon (`icon.svg`) is shown on the open button and on tag pills.
- The tree is built on the first click and collapsed to the current selection.
- Searching only toggles visibility; the tree is not rebuilt.
- Type a name in **New tag** at the bottom of the popup to register it in Project Settings (saved immediately). Right-click a tag and choose **Add** to register a child under that tag.
- Right-click a tag in the tree for **Add**, **Rename**, **Delete** and **Find Usages...** (see [Usage indexing, renaming and deleting tags](#usage-indexing-renaming-and-deleting-tags)). **Rename** and **Delete** only change tags stored in Project Settings; a tag family containing a tag defined in an external tag source is blocked, and the status line names the source file.
- Tags that are not registered (typos, old names) are shown in **orange** with a tooltip.
- The status line under the popup reports success, validation errors and source-tag block messages for add, rename and delete.
- In multi-select mode, selected tags appear as pills; clicking a pill removes that tag, and pill buttons are pooled and reused.
- The popup flips upwards when there is no room below the button.

The picker supports `StringName` and `Array[StringName]` properties only (not `String` or `PackedStringArray`).

## Usage indexing, renaming and deleting tags

Right-clicking a tag in the picker's tree opens a context menu:

| Action | Behavior |
|---|---|
| **Add** | Registers a child tag under the selected tag (enter a child name in the **New tag** field). |
| **Find Usages...** | Opens a read-only report with reference counts, every file and scan notes. |
| **Rename** | Renames the tag and all registered descendants and records redirects. The dialog shows current usages and warns you to save open scenes and scripts first. Only tags stored in Project Settings are changed; a family containing a tag from an external source is blocked with the source path. |
| **Delete** | Deletes the tag and all registered descendants from Project Settings and strips redirects for the family. The dialog shows current usages first, and **Delete** is disabled while any reference exists. A family containing a tag from an external source is blocked. |

The usage index scans the project's `.gd`, `.tscn` and `.tres` files on demand and recognizes:

- generated constant expressions such as `Tags.State.Debuff.STUNNED`, `Tags.State.Debuff.SELF` or a namespace constant like `Tags.State`;
- exact quoted tag strings such as `&"State.Debuff.Stunned"`, `"State.Dead"` or single-segment root tags like `&"State"`.

It skips all of `res://addons/` (so the addon itself and other plugins are never counted or rewritten), files listed in `tag_sources`, files starting with the generated header, hidden entries, and common cache, VCS and dependency folders (`.godot`, `.git`, `.import`, `node_modules`). Files larger than 16 MiB or unreadable files are skipped and listed as scan notes.

Counts for a tag family include the tag itself and every registered descendant, split into generated-constant references and quoted-tag references.

**Rename** rewrites direct references to the renamed family in project files (never in `res://addons/` or configured tag source files):

- the generated constant expression for the renamed leaf or namespace (updating descendants and `SELF` too), and
- exact quoted tag strings for every renamed tag and for parent paths inside the renamed family.

It then updates `registered_tags`, records redirects from every old tag in the family to its new name, and saves Project Settings. Only tags stored in Project Settings are modified or saved; source tags are never copied into Project Settings. If Project Settings cannot be saved, the rewritten files are restored. If the rewrite fails partway, files already changed in that call are restored. Renaming refuses to create a collision with an existing tag. Because matching files are rewritten on disk immediately, save open scenes and scripts first so the editor does not overwrite them from stale buffers.

**Delete** removes the locally registered tags in the family and any redirects pointing to or from it, but only when the family has zero detected references. Otherwise the dialog lists the usage summary and blocks confirmation.

**Source-defined tags are read-only:** if the selected tag or any descendant appears in an external tag source, both **Rename** and **Delete** are blocked and the status line names the source file. Edit the source file instead; you can still add project tags under a source namespace.

**Limits:** matching is syntactic, not type-checked; any quoted string equal to a registered tag name (including single-segment root tags) is treated as a reference. Dynamically built strings (`"State." + name`), local aliases (`var state = Tags.State; state.DEAD`), files with unsupported extensions, `res://addons/`, configured tag source files and skipped folders are neither reported nor rewritten. Update those references manually; redirects keep old serialized data working at load time.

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

For one change the order is `tag_added` / `tag_removed`, then `tag_count_changed`, then `tags_changed`. All internal state is updated **before** the first signal, so handlers always see a consistent container. While a batch is being delivered, mutations made by listeners are queued and delivered after the current batch instead of recursing mid-batch. This also holds for `clear()`, `apply_packed_array()` and `initial_tags`.

**Methods**

| Method | Description |
|---|---|
| `static from_tags(tags)` | Creates a container from a list of tags (one stack each) |
| `add_tag(tag, count = 1)` / `add_tags(tags)` | Add stacks; `add_tag()` returns `true` if the state changed |
| `add_container(other)` | Adds all active tags and stacks from another container |
| `remove_tag(tag, force_remove_all = false)` / `remove_tags(tags, force_remove_all = false)` | Remove one stack, or all stacks when `force_remove_all` is `true`; `remove_tag()` returns `true` if the state changed |
| `remove_tag_all(tag)` | Removes every stack of `tag` immediately |
| `set_tag_count(tag, count)` | Set the exact count (`<= 0` removes the tag) |
| `has_tag(tag)` | Hierarchical match (the tag or any active descendant) |
| `has_tag_exact(tag)` | Exact match only |
| `has_any(tags)` / `has_all(tags)` | Hierarchical, over a list |
| `has_any_exact(tags)` / `has_all_exact(tags)` | Exact, over a list |
| `get_tag_count(tag)` | Stack count of the exact tag |
| `get_hierarchical_tag_count(tag)` | Stacks of the tag plus all its active descendants |
| `filter(filter_tags)` / `filter_exact(filter_tags)` | New container with active tags matching hierarchically / exactly; stacks are preserved |
| `matches_query(query)` | Evaluate a `GameplayTagQuery` (`null` returns `true`) |
| `send_event(tag, payload = null)` | Fire a transient event |
| `get_all_tags(include_parents = false)` / `get_parent_tags()` | Active explicit tags, and the tracked implicit parent tags |
| `size()` | Number of active explicit tags |
| `is_empty()` / `clear()` / `reset()` | `reset()` is an alias for `clear()` |
| `create_runtime_copy()` | Independent copy (initial tags and current stacks) |
| `to_packed_array()` / `apply_packed_array(arr)` | Sorted compact serialization for network or save games |
| `get_debug_string()` / `_to_string()` | Text for debug overlays |
| `static clear_ancestor_cache()` | No-op kept for backward compatibility (there is no global ancestor cache) |
| `MAX_STACK_COUNT` | Constant cap of `1,000,000` stacks per tag |

`initial_tags` is the template applied on load. Assigning a new array resets the container to that template and emits diff signals; duplicate entries become stack counts on that tag. Appending to the existing array in place does **not** update the runtime state.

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
	GameplayTagQuery.make_all([Tags.State.Combat.SELF]),
	GameplayTagQuery.make_any([Tags.Ability.Magic.FIREBALL, &"Ability.Magic.IceBolt"]),
	GameplayTagQuery.make_none([Tags.State.DEAD, Tags.State.Debuff.SELF]),
])

print(can_cast.describe())
# (ALL(State.Combat) AND ANY(Ability.Magic.Fireball, Ability.Magic.IceBolt) AND NONE(State.Dead, State.Debuff))
```

Helpers: `make_all`, `make_any`, `make_none` (with an optional `exact` flag), `all_of`, `any_of`, `none_of`, `is_empty()`, and `describe()`.

Evaluation rules:

- **Empty nodes impose no constraint.** A leaf without tags, or a combinator without non-empty children, is skipped by its parent and evaluates to `true` on its own.
- **A `null` container behaves like an empty container** at every nesting level (`NO_TAGS` passes, `ALL_TAGS` fails).
- Evaluation is a single short-circuiting pass with no allocations.
- A `sub_query` that would create a cycle is rejected on assignment with `push_error`. Nesting is also capped at `MAX_DEPTH = 32` at evaluation time. The check runs on assignment, so adding a cyclic entry in place to an existing array is not caught until evaluation hits the depth cap.

### Generated constants

```
res://addons/gameplay_tags/generated/
├── tags.gd          # class_name Tags
└── tags_ns/         # one script per namespace
    ├── state.gd
    ├── state_debuff.gd
    └── ...
```

```gdscript
Tags.State                    # preloaded namespace script
Tags.State.DEAD               # &"State.Dead"
Tags.State.Debuff.SELF        # &"State.Debuff"
Tags.State.Debuff.STUNNED     # &"State.Debuff.Stunned"
```

- The root script (`tags.gd`) exposes one constant per top-level namespace; each namespace script exposes child namespaces as preloaded constants and leaf tags as `StringName` constants. Because every namespace is a real script, the language server resolves chains like `Tags.State.Debuff.` and suggests `SILENCED`, `STUNNED` and `SELF`.
- `SELF` is emitted on every namespace script when `generate_parent_constants` is enabled (the default), so any parent path works as a tag even if it was not registered explicitly. When the setting is off, `SELF` is only emitted for namespaces that are themselves registered tags.
- Every generated constant has a `##` comment with its full tag path, so it shows in autocomplete and documentation.
- Leaf constants uppercase the tag segment (`Stunned` -> `STUNNED`, `FireDamage` -> `FIREDAMAGE`, `fire_damage` -> `FIRE_DAMAGE`). Namespace aliases are PascalCase per segment (`state_debuff` -> `StateDebuff`). Identifiers that collide with native classes, built-in types, project `class_name` globals (from Godot's global class list), the generated class name, `SELF` or each other get a `_Tag` or `_2`, `_3`, ... suffix. camelCase is not split, so names stay stable between versions.
- Namespace scripts live in `<output basename>_ns/` next to the root script (`.../generated/tags.gd` -> `.../generated/tags_ns/`).
- To regenerate manually: **Project > Tools > Regenerate Gameplay Tags Script**.

## Settings

Found under **Project Settings > Gameplay Tags > Config** (no Advanced Settings needed).

| Setting | Default | Description |
|---|---|---|
| `registered_tags` | Example list | Every registered tag (`PackedStringArray`). Duplicates and stray dots are normalized away |
| `generated_script_path` | `res://addons/gameplay_tags/generated/tags.gd` | Where the root constants script is written. Must start with `res://` and end with `.gd`; namespace scripts go in a sibling `<basename>_ns/` folder |
| `generate_parent_constants` | `true` | Emit `SELF` on implicit parent namespaces too (namespaces that are themselves registered tags always get `SELF`) |
| `generated_class_name` | `Tags` | Class name of the generated root script. Change it if your project already has a `Tags` class |
| `redirects` | `{}` | `"old tag": "new tag"` map applied when loading serialized data |
| `tag_comments` | `{}` | `"tag": "comment"` documentation map; comments render into the generated `##` docs and autocomplete |
| `tag_sources` | `[]` | Paths to external read-only tag sources (`.json`, `.csv`, `.tres`/`.res`). Their tags are appended to the registered tree in source order; project comments override source comments. Source-defined tags are read-only in the picker, and source files are skipped by usage indexing |
| `strict_validation` | `false` | When enabled, containers reject tags that are not in the registered tree (implicit parents still count) |

**Safety and ownership:** the generator never overwrites or deletes a file that does not start with the line `# AUTO-GENERATED FILE - DO NOT EDIT MANUALLY`, so a wrong output path cannot destroy one of your scripts. Generated files are replaced atomically (temp file + rename, keeping a backup until the replacement succeeds). Stale generated namespace scripts in `<basename>_ns/` (files with the generated header that are no longer in the tag tree) are removed together with their `.uid` companion files. Files without the header are left untouched.

Tag naming: dot-separated segments (`Category.Sub.Leaf`) made of ASCII letters, digits and underscores. Anything else produces a warning and is dropped from the generated identifier. Stray or doubled dots and surrounding spaces are cleaned up automatically.

## Regeneration and CI drift checks

- The plugin checks generated files on startup, regenerates deferred whenever Project Settings change, and rechecks whenever the editor filesystem changes. If a generated namespace script is deleted (for example in the FileSystem dock) or a generated file is modified or stale, it is recreated or repaired without restarting the editor.
- The regeneration state hash covers the registered tags, output path, parent-constant flag, class name and `CODEGEN_VERSION` (currently `4`). The plugin skips rewriting only when the hash matches and every expected file matches disk exactly, with no stale namespace scripts left.
- Use **Project > Tools > Regenerate Gameplay Tags Script** to force a rewrite.
- For your project's CI, run:
  ```bash
  godot --headless --path . --import
  godot --headless --path . --script res://addons/gameplay_tags/codegen/gameplay_tag_codegen_cli.gd -- --check
  ```
  The first command builds Godot's import and global-class caches on a fresh checkout so generated names avoid project `class_name` globals consistently. The check exits with code `0` when the root and namespace scripts match disk, `1` when files are missing, modified, stale or project settings are invalid (printing the affected lists), and `2` when `--check` is missing. It never writes or deletes files. Commit the generated files (`tags.gd` and `tags_ns/`) so CI and fresh clones match. Run both commands from the project root (for example as two `run:` lines in a CI job).

## Renaming tags safely (redirects)

Two mechanisms work together:

1. **Rename** in the picker (see [Usage indexing, renaming and deleting tags](#usage-indexing-renaming-and-deleting-tags)) rewrites direct references, updates `registered_tags`, and records redirects.
2. The **redirect table** is applied at runtime when loading serialized data, so old saved scenes, configs and network payloads keep mapping to the new tag names.

Changing a tag name in `registered_tags` by hand does not touch your saved scenes and `.tres` files. Add a redirect so old data keeps working:

```
redirects = { "State.Stunned": "State.Debuff.Stunned" }
```

Redirects apply to **serialized data** only:

- `initial_tags` on load or assignment.
- `apply_packed_array()` (network and save games).

They are intentionally **not** applied to `has_tag()` or `add_tag()` since those are hot paths. Update your code to the new `Tags.*` constants. Old tags in the Inspector show in orange until you update them. Redirects resolve names at load time; they do not rewrite `.tscn` / `.tres` files on disk by themselves. Chains are followed up to `MAX_REDIRECT_HOPS = 8`; longer chains or cycles log a warning and leave the name unchanged.

## Networking and saving

```gdscript
# Sender
var payload: PackedStringArray = tags.to_packed_array()

# Receiver
tags.apply_packed_array(payload)   # signals fire for real differences only
```

One entry per distinct tag, sorted for stable replication. Stacks above 1 are written as `"Tag*N"`:

```
["State.Debuff.Stunned*3", "State.Dead"]
```

- Payload size no longer grows with the stack count.
- The legacy format (the name repeated once per stack) is still accepted.
- Stack counts are capped at `MAX_STACK_COUNT = 1,000,000` to protect against corrupt payloads.

If you replicate net indices from `GameplayTagRegistry` instead of tag names, compare `GameplayTagRegistry.get_net_fingerprint()` during the handshake and reject mismatched tag tables yourself: `to_packed_array()` and `apply_packed_array()` carry tag names, not net indices, so the container does not check the fingerprint for you.

## Runtime registry (`GameplayTagRegistry`)

`GameplayTagRegistry` is a static utility (`class_name GameplayTagRegistry`, no autoload needed) that owns the tag tree built from project tags and external tag sources. It mirrors the parts of Unreal's `UGameplayTagsManager` this addon needs:

```gdscript
var tag := GameplayTagRegistry.request_tag(&"State.Debuff.Stunned")
if GameplayTagRegistry.is_registered(tag):
	print(GameplayTagRegistry.get_parent_tags(tag))   # [&"State", &"State.Debuff"]
	print(GameplayTagRegistry.get_child_tags(&"State.Debuff"))
	print(GameplayTagRegistry.get_tag_comment(tag))
```

Key methods:

| Method | Description |
|---|---|
| `request_tag(tag, error_if_not_found = false)` | Returns the tag when registered, else `&""` (optionally `push_error`) |
| `is_registered(tag, include_parents = true)` / `is_explicit_tag(tag)` | Membership checks; implicit parents count when `include_parents` is `true` |
| `get_parent_tags(tag)` / `get_direct_parent(tag)` | Proper ancestors (root first) / immediate parent |
| `get_child_tags(tag, recursive = true)` / `get_root_tags()` | Direct children or every descendant / top-level namespaces |
| `get_tag_comment(tag)` / `get_tag_source(tag)` | Documentation comment / `"project"` or source path |
| `get_all_tags(include_parents = true)` / `get_explicit_tags()` | Sorted tag lists |
| `get_net_tags()` / `get_net_index(tag)` / `get_tag_at_net_index(i)` / `get_net_fingerprint()` | Deterministic net-index table and a 32-bit fingerprint of it; compare the fingerprint in your own network code and reject mismatches before decoding net indices |
| `register_tag(tag, comment = "")` / `unregister_tag(tag)` / `is_runtime_tag(tag)` | In-memory registration for the current session only (nothing written to ProjectSettings) |

The registry reloads automatically after anything calls `GameplayTagSettings.invalidate_cache()` (the editor plugin does this whenever project settings or tag source files change). In exported builds it reads the project settings saved at build time; include any external tag source files in the export filter.

### Strict validation

When `strict_validation` is enabled, `GameplayTagContainer` rejects tags that are not in the registered tree (implicit parent namespaces still count as registered):

```gdscript
# strict_validation = true
tags.add_tag(&"State.Debuff.Stunned")   # true  (registered)
tags.add_tag(&"Totally.Unregistered")   # false (rejected)
tags.add_tag(&"State.Debuff")           # true  (implicit parent counts as registered)
```

This catches typos in save data and network payloads at the source. With the setting off (default), tags only need a valid dotted format.

Validation goes through `GameplayTagRegistry.is_allowed_in_container()`, which caches the format and membership result for each tag until the registry is invalidated (`GameplayTagSettings.invalidate_cache()`, `register_tag()`, or `unregister_tag()`).

### Tag comments and external sources

Set `tag_comments` to document tags — including implicit parent namespaces:

```
gameplay_tags/config/tag_comments = { "State.Debuff.Stunned": "Cannot act for the duration." }
```

Comments render into the generated `##` docs (codegen v4), so they appear in autocomplete.

To load tags from external files, add their paths to `tag_sources`. Supported formats:

- **`.json`** — an array of `{"tag": "...", "comment": "..."}` objects, or a `{ "tag": "comment" }` map, or a plain string array.
- **`.csv`** — one tag per row, optional second column as the comment; a `tag` header row is skipped.
- **`.tres` / `.res`** — a `GameplayTagTable` resource with a `tags: { tag: comment }` dictionary:

```gdscript
var table := GameplayTagTable.new()
table.tags = {
	"State.Debuff.Burning": "Damage over time applied by fire abilities.",
}
ResourceSaver.save(table, "res://gameplay_tags/buffs.tres")
```

Project tags come first; a non-empty project comment overrides the source comment for the same tag. Non-fatal source load errors are available through `GameplayTagSettings.get_source_errors()`. `GameplayTagSettings.is_source_tag(tag)`, `get_source_defined_tags()` and `get_external_tag_source(tag)` (which returns the defining source path even when a project tag shares the name) let tools inspect where tags come from.

Tags loaded from external sources are read-only in the picker: **Rename** and **Delete** refuse a tag family that contains a source-defined tag and name the defining source file in the status line. The usage index skips configured source files, and only tags stored in `registered_tags` are modified or saved. You can still add project tags under a source namespace.

## Performance notes

- Containers store only active explicit tags (`_tags`) and deduplicated implicit parents (`_parent_tags`). Stack counts above 1 live in a sparse `_counts` dictionary, so single-stack tags cost no extra dictionary entries.
- `has_tag` / `has_tag_exact` are allocation-free array checks; `has_tag` scans both active tags and implicit parents. With the typical tens or hundreds of active tags per container these scans are very cheap; there is no global ancestor cache and no per-container ancestor dictionary (like Unreal's `FGameplayTagContainer`).
- `add_tag` / `remove_tag` append or erase only the affected tag and recompute implicit parents when explicit tags are removed.
- Query evaluation is a single short-circuiting pass, linear in the size of the query tree.
- Memory: one entry per active explicit tag plus one per distinct implicit parent, and an extra dictionary entry only when a tag has more than one stack.
- `GameplayTagContainer.clear_ancestor_cache()` remains as a no-op for backward compatibility.
- `GameplayTagRegistry.is_allowed_in_container()` caches validation results per tag until the registry is invalidated or a runtime tag is registered/unregistered, so repeated container mutations avoid repeating format and strict-membership checks.

## Troubleshooting

| Problem | Cause and fix |
|---|---|
| `Tags` autocomplete is missing | **Project > Tools > Regenerate Gameplay Tags Script**, then reload the project (or check **Project Settings > Gameplay Tags**) |
| `Refusing to overwrite ...` | The file at `generated_script_path` or in the namespace folder was not generated by the plugin. Change the path or delete the file |
| A `Tags` class already exists in my project | Change `generated_class_name` |
| CI `--check` fails with missing, modified or stale files | Run the editor plugin or **Project > Tools > Regenerate Gameplay Tags Script**, then commit the regenerated `generated/tags.gd` and `generated/tags_ns/` files |
| A deleted file in `generated/tags_ns/` keeps coming back | That is intentional: generated namespace scripts are healed automatically whenever the editor filesystem changes. Change tags in Project Settings instead of editing generated files |
| Every enemy shares the same tags | Containers are *Local to Scene* by default. For intentional sharing, create the container in code and set `resource_local_to_scene = false` (assigning one resource to two properties shares it) |
| A tag is orange in the Inspector | It is not in `registered_tags`. Register it with **New tag** or fix the name |
| Rename did not update my code | Only direct generated constants and exact quoted tag strings in project files are rewritten; `res://addons/`, configured tag source files, dynamically built names and local aliases must be updated manually. Use **Find Usages...** to see what the index detects |
| Delete is disabled in the dialog | The tag family still has references in project files. Rename the tag to rewrite direct references, or update/remove the references manually first |
| Rename or Delete refuses a tag from an external source | The tag, or a descendant in its family, is defined in a file listed in `tag_sources`. Source tags are read-only in the picker; edit the source file instead. The status line names the file |
| References in another addon or tag source file are not counted | Usage indexing skips all of `res://addons/` and configured tag source files. Update those references manually |
| A `sub_query` disappeared | It would have created a cycle. Check the `push_error` message |

## Known limitations

- Tags only. There are no gameplay effects, cooldowns or attributes in this plugin.
- Redirects resolve names at load time and do not rewrite `.tscn` / `.tres` files on disk (use **Rename** in the picker to rewrite direct project references).
- **Rename** and **Delete** only modify tags stored in `registered_tags` (Project Settings); tags from external tag sources are read-only in the picker and must be edited in the source file.
- Usage indexing is syntactic: only direct generated constant expressions and exact quoted tag strings (including single-segment root tags) are counted and rewritten, and any quoted string equal to a registered tag name is treated as a reference. Dynamically constructed tag names, local aliases, files with unsupported extensions, `res://addons/`, configured tag source files, skipped folders and files over 16 MiB are not covered. Usage scans run on demand and read matching files from disk each time.
- Containers are *Local to Scene* by default; sharing one on purpose needs a line of code (see Troubleshooting).

## Contributing

Issues and pull requests are welcome. Please keep everything inside `addons/gameplay_tags/`, document public members with `##` comments, run the `--check` CLI in a Godot project using the addon when touching generation, and describe how you tested the change. Before opening a pull request, run the headless regression tests with `godot --headless --path . --script res://tests/run_tests.gd`; see `tests/README.md` for the covered cases.

## Changelog

The full changelog lives in [`CHANGELOG.md`](CHANGELOG.md) (see also [العربية](CHANGELOG.ar.md)).

## License

[MIT](LICENSE) © 2026 Muhammad Elanany
