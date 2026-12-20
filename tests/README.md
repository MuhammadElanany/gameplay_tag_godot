# Regression tests

This folder is excluded from the Asset Library archive by `.gitattributes` export rules.

Run the headless suite from the repository root with Godot 4.4 or newer:

```bash
godot --headless --path . --script res://tests/run_tests.gd
```

The runner copies `addons/gameplay_tags` and the fixture projects under `tests/cases/` into isolated folders in the OS temp directory, runs each case with a child Godot process, and removes the temporary projects when every check passes. The working tree is never modified. Fixture files use the `.fixture` suffix so Godot does not scan them as part of the repository's root project; the runner strips the suffix while copying.

Cases:

- `defaults` - shipped `generated/` scripts match fresh generation from the plugin's default tags; CLI `--check` exits `0` when current, `1` on drift (without writing files), and `2` without `--check`.
- `verify` - every addon script loads, plus the core and editor regression tests for local vs. source tags, usage indexing (single-segment raw tags, skipping `res://addons/` and tag source files), global `class_name` collision avoidance, rename rewrites, strict-validation caching, and redirects.
- `picker` - runs the editor-only picker tests in `--editor` mode: source-defined tag families block Rename/Delete with a message naming the source file, local rename/delete only touch Project Settings, and redirects are saved.

On failure the runner prints the failing command output and keeps the temporary projects for inspection.
