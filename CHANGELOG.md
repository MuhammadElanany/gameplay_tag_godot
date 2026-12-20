# Changelog

All notable changes to this addon are documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html). A human-readable translation is available in [العربية](CHANGELOG.ar.md).

## 1.5.2

### Added
- `GameplayTagSettings.get_external_tag_source(tag)` returns the external source path that defines a tag, even when a project tag has the same name.

### Changed
- **Codegen v4**: generated identifiers also avoid project `class_name` globals from Godot's global class list, in addition to native classes, built-in types, the generated class name, `SELF` and each other. `CODEGEN_VERSION` is now `4`.
- Usage indexing now recognizes single-segment root tags in quoted strings (for example `&"State"` or `"State"`), so any quoted string equal to a registered tag is treated as a reference. Scans and rename rewrites skip all of `res://addons/` and configured `tag_sources` files.
- Picker **Rename** and **Delete** only modify tags stored in `registered_tags` (Project Settings). Tag families containing a tag from an external tag source are blocked with a status message naming the source file, and the Rename dialog warns to save open scenes and scripts first.
- `GameplayTagContainer` validation delegates to `GameplayTagRegistry.is_allowed_in_container()`, which caches the format and strict-membership result per tag until the registry is invalidated or a runtime tag is registered/unregistered.
- Updated `README.md`, `README.ar.md`, this changelog and the plugin README copy for the new codegen version, source-tag behavior, usage-index rules, net-fingerprint responsibility and project-CI drift checks.
- `plugin.cfg` author set to `Muhammad Elanany`.

### Fixed
- The picker context menu now opens at the mouse pointer inside the tag tree in both native windows and embedded subwindows (Single Window Mode); it previously used the global mouse position.
- Shipped `generated/` scripts now match the plugin's default 10 registered tags: the `Damage` namespace was added and stale `Attribute` and `Modifier` namespace scripts were removed.
- External tag source tags can no longer be renamed or deleted from the picker, so source files stay the single source of truth.

## 1.5.1

### Changed
- **Addon reorganized into subfolders.** Hand-written scripts are grouped by concern: `core/` (container, query, registry, settings, table), `editor/` (picker UI, inspector plugin, usage index) and `codegen/` (generator + CLI). `plugin.cfg`, `plugin.gd` and `icon.svg` stay at the addon root.
- **Generated output moved to `generated/`.** The default `generated_script_path` is now `res://addons/gameplay_tags/generated/tags.gd`, with namespace scripts derived to `res://addons/gameplay_tags/generated/tags_ns/`. Existing projects keep their stored setting (the plugin only applies the default when the key is absent); the CLI path is now `res://addons/gameplay_tags/codegen/gameplay_tag_codegen_cli.gd`.

## 1.5.0

### Added
- **`GameplayTagRegistry`** (`class_name` global): runtime registry and hierarchy API mirroring Unreal's `UGameplayTagsManager` at the level this addon needs.
  - `request_tag()`, `is_registered()` / `is_explicit_tag()`, `is_valid_format()`.
  - `get_parent_tags()` / `get_direct_parent()`, `get_child_tags()` (flat or recursive), `get_root_tags()`.
  - Comment and source lookup (`get_tag_comment()`, `get_tag_source()`, `get_all_tag_comments()`, `get_tag_definitions()`).
  - A deterministic net-index table (`get_net_tags()`, `get_net_index()`, `get_tag_at_net_index()`) plus a 32-bit registry fingerprint (`get_net_fingerprint()`) for rejecting mismatched tag tables in replicated sessions.
- **Runtime tag registration**: `register_tag()` / `unregister_tag()` / `is_runtime_tag()` add or remove tags in memory for the current session only — useful for mods and gameplay code in exported builds. Nothing is written to ProjectSettings.
- **Strict validation** (`strict_validation` setting): when enabled, `GameplayTagContainer` rejects tags that are not in the registered tree (implicit parent namespaces still count as registered), catching typos in save data and network payloads at the source.
- **Tag comments** (`tag_comments` setting): a documentation comment per tag (including implicit parent namespaces). Comments now flow into the generated `##` docs so they appear in autocomplete.
- **External tag sources** (`tag_sources` setting): load additional tags from `.json`, `.csv` or `.tres`/`.res` files. New `GameplayTagTable` resource maps tag names to comments. Project tags come first, project comments override source comments, and source load errors are reported.

### Changed
- **Codegen v3**: generated scripts render the per-tag comment below the tag path in their `##` documentation. `CODEGEN_VERSION` is now `3`.

### Fixed
- Right-clicking a tag in the Inspector tree on the checkbox square no longer toggles the checked state; the context menu still opens.

## 1.4.0

### Added
- New `gameplay_tag_usage_index.gd` scans `.gd`, `.tscn` and `.tres` files for generated constants and exact quoted tag strings, reporting counts per tag family and per file.
- Right-click context menu in the picker: **Add**, **Rename**, **Delete** and **Find Usages...**.
- New `gameplay_tag_codegen.gd` generates the root script plus one preloaded script per namespace in `tags_ns/`, giving scoped language server completions at every depth and `SELF` constants for parent/registered namespaces.
- New `gameplay_tag_codegen_cli.gd` provides a headless `--check` mode for CI drift detection (exit codes `0` current, `1` drift or invalid settings, `2` bad arguments; no writes).
- New container methods: `from_tags`, `add_container`, `remove_tag_all`, `filter`, `filter_exact`, `get_parent_tags`, `size` and `reset`; `add_tag`/`remove_tag` return whether state changed.

### Changed
- Rename rewrites direct generated constant expressions and exact quoted tag strings atomically (with rollback on failure) and records redirects; delete is blocked while a tag family is still referenced and strips redirects for the deleted family.
- Picker buttons and tag pills use the addon's `icon.svg` tag icon; remaining Arabic comments were translated to English.
- `CODEGEN_VERSION = 2` is part of the generated comment and the plugin's regeneration state hash.
- Atomic file writes (`write_text_atomic`), ownership checks, stale namespace and `.uid` cleanup, full expected-file verification before skipping regeneration, and mid-session healing of deleted namespace scripts when the editor filesystem changes.
- English `##` editor documentation across the addon scripts and regenerated `tags.gd` / `tags_ns/`.
- Container storage keeps active explicit tags and deduplicated implicit parent tags with sparse stack counts, with no global ancestor cache; `clear_ancestor_cache()` stays as a no-op for compatibility.
- Signals are queued during delivery so re-entrant mutations produce an ordered event stream; `to_packed_array()` is sorted for stable replication.
- `GameplayTagQuery.tags` uses the tag picker; added `is_empty()`.

## 1.3.0

### Added
- Static ancestor cache: `add_tag` / `remove_tag` allocate nothing after a tag's first use.
- New `tag_count_changed(tag, old, new)` signal and `set_tag_count()`.
- Compact `"Tag*N"` network format (legacy format still accepted) and a stack-count cap.
- `matches_query` is typed as `GameplayTagQuery`; added `_to_string()`.
- Redirect support when loading.
- Cycle protection in queries (rejected on assignment, plus a depth cap).
- Shared `gameplay_tag_settings.gd` (no duplicated setting paths).
- New settings: `generated_class_name` and `redirects`.
- Generated constants have `##` comments; warnings for unsupported characters.

### Changed
- Signals are emitted **after** the state is fully updated (`apply_packed_array`, `clear`, `initial_tags`).
- `initial_tags` emits diff signals instead of silently resetting the state.
- *Local to Scene* by default.
- Single-pass query evaluation (previously repeated `is_empty()` calls made it quadratic with depth).
- A `null` container behaves as an empty container at every level.
- `make_*` helpers copy their arrays instead of sharing them.
- `describe()`, and the Inspector hides `tags` / `sub_queries` depending on the match type.
- Settings visible without Advanced Settings.
- The generator never overwrites files it did not create, and validates the output path and class name.

### Added (picker)
- Add tags from the popup, collapse to the current selection, orange unregistered tags, flips upwards when needed, pooled pill buttons.

## 1.2.0

### Added
- Initial version.

## License

[MIT](LICENSE) © 2026 Muhammad Elanany
