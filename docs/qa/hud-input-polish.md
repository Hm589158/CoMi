# HUD input, audio and text fitting

This change is reviewed after `codex/combat-lifecycle`; it does not rebalance gameplay or replace imported artwork.

## Confirmed problems and corrections

- HUD runs with `PROCESS_MODE_ALWAYS`. Pausing did not release active fire/joystick touches or queued commands, and drags still accumulated camera movement. Android focus loss can omit touch-up entirely. Pause/resume now clears transient input, paused drags are ignored, and paused HUD feedback timers remain frozen.
- Match music used the default Master bus; the existing music setting mutes Music. The match player now uses Music, preserving independent sound/music toggles.
- HUD submits timer/ammo/notice values every frame. `NGUIView.set_text` re-created the code-stripping regex and re-measured fonts even when text had not changed. Plain values now avoid the regex, and unchanged text with unchanged requested dimensions avoids fitting. Changed geometry still triggers fitting.
- The count and bar were shown together, although the original `Hola_GameUI_ForUser.Update` (569–609) selects exactly one display. As requested in Claude's review, `Halo_HudPopPanel.SetBulletCount/SetBulletSlider/SetBulletSlider_Protoss/SetBulletSlider_Arrow` (522–630) is followed: ordinary guns use the count and bullet icon, alien energy weapons use the bar, Engi/Hunter use their charge/bolt cells, and knives show none. The exported label position, color and outline remain unchanged; counts use two-digit padding. Hero guns 070/071/073 stay in text mode. `RELOAD` remains in the count position as Claude requested.
- Resize helpers now update the owning Godot `Window.size`, and the shop test asserts the requested dimensions. Calling only DisplayServer.window_set_size had left the viewport at the previous dimensions on this environment.

## Executed validation (Godot 4.7.2)

From repository root:

```sh
godot --headless --path . --script tools/hud_input_polish_test.gd
godot --headless --path . --script tools/check_scripts.gd
godot --headless --path . --script tools/economy_test.gd
godot --path . --rendering-method gl_compatibility --script tools/hud_ammo_render_test.gd -- /tmp/qa/ --touch
godot --path . --rendering-method gl_compatibility --script tools/shop_render_test.gd -- /tmp/qa/ ar
godot --path . --rendering-method gl_compatibility --script tools/locale_render_test.gd
godot --path . --rendering-method gl_compatibility --script tools/features_g47_test.gd -- /tmp/qa/ --touch
godot --path . --rendering-method gl_compatibility --resolution 2576x1189 --script tools/input_test.gd -- ar
```

Create the screenshot output directory before running graphical tests. Tests here ran on an Xvfb display with Mesa llvmpipe, with saves isolated under a separate XDG_DATA_HOME.

The HUD regression passes 15 checks. Its original 13-check run failed 10 before the pause/audio/text fixes (including dependent font-count assertions). Reviewing G7c-4's release-fired Sniper exposed a new interaction: discarding a held gesture left the rifle charging, so resume fired without a fresh touch. Two added real-weapon checks reproduced both failures. Pause now calls cancel only for an actively charging rifle, preserving reload progress on other weapons; both added checks pass. A thousand repeated timer values cause zero further fits, while changed text and changed dimensions both fit again. This proves work elimination, not an Android FPS improvement.

The expanded ammo render test passes 258 checks at verified window sizes 1280x720, 1536x709, 960x540 and 2576x1189 under Arabic RTL. It equips real weapons, covers nine weapon/display cases at each size, verifies exclusive visibility and actual rendered pixels, and saves nine phone screenshots. Six full-resolution screenshots in `log/QA_Codex/ammo_2576_*.png` (text/reload/bar/Protoss/Arrow/knife) were visually inspected with touch controls enabled. An initial expanded run had four fixture failures because it expected 7 rounds in Candy baker's smaller magazine; the fixture expectation was corrected to match its existing capacity. All visibility/pixel assertions already passed in that run. The new HUD tests snapshot and restore Game.settings; the render test also restores the locale.

The first draft's fixed-offset treatment was removed after Claude supplied the original display-selection source. Its earlier three-size geometry reproduction failed nine overlap checks, but the final regression tests the root cause (simultaneously visible modes) instead of enforcing a new layout. All nine existing required headless tests had passed after G7c-3/combat integration; the final stack also reruns G7c-4's hero suite.

Earlier graphical shop tests pass 98 checks for visible icons, text, clipping, scroll, currency placement and embedded/canvas-transformed viewports at 1536x709, 2772x1280 and 1280x720, including three dimension assertions. Locale tests pass 24 pixel comparisons/checks under Arabic, Hebrew, Persian and English. Floating damage feedback/viewport tests pass 30 checks. The existing economy exercise completed purchases, upgrades, locks and equipment transitions; it prints results rather than assertion counts.

After merging G7c-3, `input_test.gd -- ar` passed with actual injected input at 2576x1189 on OpenGL: title/lobby transitions, popup dismissal, map selection, weapon/armor purchases, displayed-price deductions, equipment and back navigation. It ran with a separate disposable save directory because this existing fixture resets Profile.

No Android phone, cutout/safe-area behavior, hardware audio output or mobile GPU performance was tested. Existing resource-retention warnings at engine shutdown remain separate from runtime/assertion failures. The Xvfb environment uses a dummy audio output; routing/mute state is tested, audible playback is not.
