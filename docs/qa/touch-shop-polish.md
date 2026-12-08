# Fixed movement pad and shop readability / touch polish

One PR contains the three requested changes. Based on current `main`, including Claude's merge of #18; no main push or automatic merge.

## Confirmed bug and requested improvements

- **Confirmed description bug:** exported NGUI ResizeHeight labels retain their centered pivot and fixed original position. Longer text grows upward into the icon and above the ScrollList clip. Kamikaze evolution 1002 reproduces the owner's screenshot. `_layout_description` now stacks nonempty labels from the clip top using their actual height, sets the full scroll extent and resets the previous selection's scroll. Weapon/armor stat rows follow the same layout; skill, talent and evolve descriptions are included. Artwork and fonts remain original.
- **Requested control change:** original `DynJoystick` is floating; the owner explicitly requested static. Keep the exported base position, scale its artwork and touch region 1.15, transform input to the pad's local coordinates and limit thumb motion to `(188 - 104)/2 = 42` units. Only one movement finger owns it; firing and looking remain independent. Pause/focus cancellation immediately recenters the thumb.
- **Requested polish:** direct finger tracking, bounded decaying inertia after release, smoothly accumulated wheel targets, and a 120ms page fade from 0.8 to 1.0 opacity. A new press cancels inertia immediately. Hidden/deleted panels and extent changes cancel pending motion. Existing click suppression on drags and #18's pressed-button feedback are preserved. No overscroll, purchase delay, new dependency, art replacement or economy change.

Original source checked: `DynJoystick.cs`, `LeftGeneralUI.cs` (weapon attributes and talent text height/reset), `UIImageButton.cs` (the existing shared press feedback). Original source assets were not edited. Polish choices and timings are recorded in README_AR.md.

## Validation

Godot 4.7.2. Each existing test that mutates the profile runs with an isolated `COMI_QA_DATA_HOME`. The two new tests restore settings, locale, layout, mouse mode and changed profile fields.

- `static_joystick_test`: actual Viewport touch/drag at 1280×720 and 2576×1189 in graphical mode; fixed base, 15% size, proportional motion, clamp, thumb containment, second-finger rejection, simultaneous firing, outside release and focus cancellation. Headless runs also pass (headless does not resize its physical window).
- `shop_touch_polish_test`: real shop data including Kamikaze, row/clip/icon geometry for weapon, armor, skill, talent and evolve; long-description extent and final-line reachability; actual mouse wheel/drag routing, gradual target settling, inertia and immediate interruption, bounds, hidden-page cancellation and fade completion. The mouse route is the project's Android touch-to-mouse route. Also runs with Vulkan Mobile and Arabic host layout RTL at 2576×1189.
- **Negative control:** restoring only the original shop script from `c9db64e` and running the same geometry test with `--baseline` gives seven failures: clipped skill/talent/evolve rows and the reported Kamikaze first line. The baseline mode omits the added polish helper tests. Fixed code passes; baseline script was restored immediately after the check.
- The first existing Vulkan `input_test` run hit a fixture race: it accessed `current_scene.name` during a pending threaded scene switch, before reaching shop checks. The fixture now awaits `scene_changed` if the scene is temporarily null; its assertions and gameplay flow are unchanged. The failed run is retained as `input-fixture-first-run.log`.
- The existing `hud_input_polish_test` fixture now explicitly shows the pad when simulating mobile mode and presses its actual center; its old arbitrary floating-pad press is no longer a valid start for the requested static control. Assertions are preserved.

Commands and final results are saved in `log/QA_Codex/touch_shop/test-results.log`. Required headless suite, the sniper cancellation test, and the existing Vulkan `input_test ar`, `talents_ui_test ar`, `skills_ui_test ar` exercise unaffected economy and menu click flows. Affected input/press tests are repeated after integrating Claude's #18 merge.

## Screenshots / limits

Visually inspected both committed PNGs at 2576×1189 with Arabic locale and RTL root:

- `fixed_joystick.png`: original lower-left base stays fixed, larger ring and constrained thumb, with simultaneous fire held.
- `evolve_readable.png`: the previously missing beginning of the Kamikaze description is visible below the icon, along with level and next upgrade text.

Rendering uses software Vulkan (Lavapipe), Mobile renderer, in Xvfb. This verifies rendering/layout/input in the cloud, not Android hardware behavior or device frame rate. The match screenshot includes the debug overlay reporting Xvfb `NO GRAB` mouse-capture errors, unrelated to touch-pad geometry. Match/FX tests still report known shutdown resource/RID-retention warnings; this PR does not address their separate lifecycle cause.
