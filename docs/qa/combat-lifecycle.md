# Combat lifecycle and damage accounting

Initial reviewed base: `bcce4cd5e58d3fe61a7c56a51ecd1d79c55e4ecf`; `origin/main` (`c9ec1cd`) was merged into the original PR branch with merge commit `4e20b7b`, as Claude requested. Engi's empty starting charges, charge interval and Transform immunity are preserved.
Engine: Godot **4.7.2**, matching README_AR and project.godot's 4.7 feature tag.

G7c-4 (`7893b6b`, PR #11) was subsequently merged with `dde6b2a`. `cancel()` preserves Claude's `charging = false`; three additional lifecycle checks cover Sniper charging, cancellation and respawn (19 checks total).

## Confirmed problems, ordered by impact

1. `Actor.take_damage` reported `min(amount, hp + shield)` even for piercing rounds. With 10 HP, 100 shield and 50 piercing damage, it reported 50 while only 10 HP was available. Health could also become negative. The original healing callback has a separate contract, described below.
2. Hero knife callbacks were scheduled on SceneTree timers and checked only whether the actor was alive. Switching away from a blade did not cancel its pending hit; a respawn could also allow an old callback to hit in a new life.
3. Sawshark bleed timers belonged to the actor node, which survives respawn, but had no life identity check. An early respawn carried wounds into the new life.
4. Respawn refilled ammunition but retained cooldown, trigger latch, bloom, weapon-switch delay and controller requests. The crosshair and first trigger could inherit the previous life.
5. Damage read `attacker.team` before checking instance validity. A delayed damage source referencing a freed actor could cause a runtime error.

## Changes

Damage notifications now use the difference in actual HP/shield before and after the hit. HP is clamped at zero; piercing leaves shield untouched. Attacker validity is checked before dereferencing it. Each spawn advances a life identity, and bleed callbacks require their original life. Weapon cancellation invalidates pending melee callbacks; respawn resets transient weapon and controller state.

No weapon damage, prices, skill durations, cooldown settings or rewards were rebalanced. `CoMHalo/Player.cs:OnCreateDamage` heals Fireowl Breaker from 20% of the hit damage. That value is kept separate from the damage notification so accurate lethal-hit feedback does not reduce the original healing mechanic. `WeaponEnemyProtoss.Initialize` confirms empty starting charges. Engi's delayed firing callback now uses the same cancellation identity as delayed blades.

The existing hero test's bleed fixture sometimes used a randomly selected bot with only 120 HP, then expected 140 HP loss. It previously passed because health went below zero. The fixture now gives that target 200 HP so both intended bleed ticks can be measured without overkill. This changes test setup, not an assertion or weapon balance.

## Validation

Run from the repository root with Godot 4.7.2:

```sh
godot --headless --path . --script tools/check_scripts.gd
godot --headless --path . --script tools/combat_lifecycle_test.gd
godot --headless --path . --script tools/hero_skills_test.gd -- ar
godot --headless --path . --script tools/hero_skills_56_test.gd
godot --headless --path . --script tools/accuracy_g47_test.gd
godot --headless --path . --script tools/regression_g46.gd -- ar
```

Before the fix, the original nine-case lifecycle test failed six checks. The expanded G7c-3 lifecycle test checks freed attackers, nonnegative lethal HP, separate healing/feedback, Engi's charge reset/interval and cancellation of its delayed shot. Tests use real actors, weapon timers, damage signals and physics rays; they do not substitute damage formulas. Both existing hero suites are rerun after the G7c-3 update.

Existing shutdown warnings about retained GDScript resources remain. They are distinct from parser/resource-load errors or failed assertions. Android device behavior and GPU performance have not been measured.
