# Sniper: hold fire to scope

## Problem and source

The Godot player could only toggle zoom using a separate touch ZOOM button or right mouse button. Holding fire immediately shot ordinary semi-auto snipers without opening the scope. The original `Hola_GameUI_ForUser.cs` opens the sniper FOV and mask in `OnDownFireButton` (1342–1406), waits for FOV completion before continuous fire (`Update`, 623–638), and fires non-continuous weapons after `OnUpFireButton` (1434–1464, release window 639–660). `WeaponPlayer020.PreStart` starts the hero rifle charge.

`PlayerController` now derives scope and trigger from the same held fire gesture. Semi-auto rifles emit a release pulse; continuous snipers wait until FOV is within 0.1° of its target; the hero rifle keeps its existing charge/release logic. Release retains scoped accuracy for the shot tick. A weapon reference ties the release to the rifle that was held. Pause/focus reset, respawn, reload, death, remote control, and weapon changes invalidate it. The drawn zoom button and hit region, its queue, and the desktop zoom action are removed.

Port adaptation: the scope closes on the tick after the semi-auto release shot, rather than Unity's ten-frame release window. Existing Godot FOV (70°/22°), transition speed, camera distance, sensitivity multiplier, all weapon stats, bot logic, prices, and damage stay unchanged.

## Verification

Godot 4.7.2; isolated QA user data. `tools/sniper_hold_input_test.gd` sends screen-touch and drag events through `Window.push_input`, so they reach normal viewport/HUD handlers. It runs the actual controller, camera ray queries, and weapon ticks against a frozen real match. It checks scope visibility/FOV, no ammo spent while aiming, one scoped semi-auto release shot, drag aiming, repeated continuous fire, hero charge/release, focus/pause cancellation, reload/death/switch cancellation, and unchanged SMG press firing. The graphical run also exercises desktop held/released fire.

Commands:

```sh
godot --headless --path . --script tools/sniper_hold_input_test.gd
DISPLAY=:99 godot --path . --audio-driver Dummy --rendering-method mobile --resolution 2576x1189 --script tools/sniper_hold_input_test.gd -- log/QA_Codex/sniper_hold
```

Vulkan Mobile uses Mesa llvmpipe 1.4.305; the scene host uses Arabic locale and RTL at 2576×1189. The screenshots were visually inspected: the scope opens while held, the ammo count is unchanged, then the scope closes and exactly one round is spent. No separate ZOOM button is drawn. This is software Vulkan validation, not an Android-device run.

- `log/QA_Codex/sniper_hold/sniper_held_2576_ar.png`
- `log/QA_Codex/sniper_hold/sniper_released_2576_ar.png`

Results: focused headless and Vulkan tests both print `SNIPER HOLD INPUT: PASS (0 failures)`. The same focused test with the three original production files from `origin/main` (61da756) fails seven checks (scope activation, ammo while aiming, release shot, removed zoom area, continuous/hero scope activation, and canceled-release behavior); `baseline.log` records this negative control. All 14 mandatory headless tests exit 0 and report zero assertion failures; `required-summary.log` records each result. Existing retained-resource shutdown warnings remain in some core tests; no script compilation or gameplay assertion errors were observed.
