# HUD button feedback polish

## Why

The HUD uses manual multi-touch hit testing and disables `NGUIView.handle_input`. It therefore bypassed the press effects used by menus. Buttons accepted fire/jump/reload/skill input but their artwork never showed that a finger was holding them.

The shared `NGUIView.set_button_pressed` method now serves menus and the HUD. It follows `UIImageButton.OnPress` for a distinct, available original pressed sprite. Otherwise it applies the port's existing 75% brightness feedback. A button's previous tint and alpha are restored on release. This fallback is an explicit polish choice, not an assertion about original Unity artwork: many HUD buttons reuse their normal sprite, and jump references missing `CHONGCI_03`.

HUD visual ownership is tracked per touch index. Two fingers on fire keep it visibly held until the last one releases; dragging/releasing outside remains supported. Pause/focus reset and match completion clear all held feedback. Actions still use their original touch-down/hold behavior. Hit rectangles, transforms, original icons, layout, stats, camera and economy are unchanged. There are no new tweens, sounds, or per-frame animation allocations.

## Tests

Godot 4.7.2; isolated QA user data. `hud_button_feedback_test.gd` creates a real match and injects `InputEventScreenTouch`/`InputEventScreenDrag` through `Window.push_input`, exercising HUD handlers rather than copying their logic. Assertions cover fire/jump/reload/skill actions and feedback, multi-finger fire, drag aiming, release outside, unchanged hit areas, restoring non-white tint/partial alpha, focus/pause/match-end reset, and a fixture with an available original pressed sprite (preferred to tint fallback).

```sh
godot --headless --path . --script tools/hud_button_feedback_test.gd
DISPLAY=:99 godot --path . --audio-driver Dummy --rendering-method mobile --resolution 2576x1189 --script tools/hud_button_feedback_test.gd -- log/QA_Codex/button_feedback
DISPLAY=:99 godot --path . --audio-driver Dummy --rendering-method mobile --resolution 2576x1189 --script tools/input_test.gd -- ar
```

Graphical validation uses Vulkan Forward Mobile on Mesa llvmpipe 1.4.305, at 2576×1189 with Arabic locale/RTL. Pixel checks require visible differences inside both fire and jump regions; both screenshots were inspected. `input_test.gd` checks actual menu clicks, popups, weapon/armor purchase and equip navigation. These tests ran in software Vulkan, not on a physical Android phone.

Evidence and final results are stored in `log/QA_Codex/button_feedback/` and the PR description. Some match tests report renderer/resource retention on engine shutdown; the negative control on unmodified G8a also reports retained resources. These are separate from script or assertion failures and are outside this focused UI patch.

Results: focused headless and Vulkan runs print `HUD BUTTON FEEDBACK: PASS (0 failures)`; Vulkan also passes both pixel-difference checks. Menu `input_test` prints `PASS (0 failures)`. The 14 mandatory core tests were executed: 13 pass on the first run; the unseeded `skills_test` bot-fight check fails with 0 uses in 45 seconds, while its deterministic skill assertions pass. One fresh-data rerun passes with 1 use in 44 seconds. Both runs are retained; this does not establish that the random smoke test is stable. Claude already notes this flake and plans a deterministic follow-up in PR #17.
