# Contributing to the SDK and the modding API

## The SDK is generated from the game

`sdk/addons/modkit/`, `sdk/api/`, `sdk/docs/api/` and `sdk/sdk_info.json` are written by
`tools/gen_mod_sdk.gd` from the game's own sources. **Never edit them by hand**: change the game,
then, from the repository root,

    godot --headless --path . --script tools/gen_mod_sdk.gd            # write
    godot --headless --path . --script tools/gen_mod_sdk.gd -- --check # CI: fails when stale

Hand-written parts: `tools/` (ModSDK, CLI), `addons/comi_mod_creator/`, `templates/`,
`examples/`, `tests/`, and these guides.

## Changing the public API

The API is everything a mod can name: `ModAPI` and its facades (`game/modding/api/`), the hook
points and events (`game/modding/game_hooks.gd`), the registries and their fields
(`game/modding/game_registries.gd`), `ModContext`, and the `mod.json` format.

- Within a major version (1.x) only **add**: a new function, a new optional argument at the end, a
  new hook point, event, registry, payload key or manifest field. Bump the minor version
  (`ModAPI.VERSION`).
- Removing or changing anything a mod may use is a **major** version (2.0.0): mods saying
  `"api_version": "^1"` then stop loading, with a clear message, instead of breaking at run time.
- A new hook point needs a cheap call site: build its arguments only when
  `Mods.hooks.active(name)` is true. Measure with `tools/modding_security_perf_test.gd`.
- Document every argument and value in `GameHooks.POINTS` / `EVENTS`; the docs are generated from them.

## Tests (run one Godot at a time)

    godot --headless --path sdk --import
    godot --headless --path sdk --script tests/sdk_test.gd
    godot --headless --path . --script tools/modkit_test.gd
    godot --headless --path . --script tools/modding_api_test.gd
    godot --headless --path . --script tools/modding_examples_test.gd

## Examples

An example in `examples/` must pass `tests/sdk_test.gd` (it exports) and the game-side
`tools/modding_examples_test.gd` (it loads and does what it says). Keep them small and commented:
they are what modders copy.
