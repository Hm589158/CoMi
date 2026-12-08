# Stability and polish review

Initial reviewed base: `bcce4cd5e58d3fe61a7c56a51ecd1d79c55e4ecf`. Main advanced during this work through G7c-3 and G7c-4 to `f28563a` (G7c-5, Mecha smith, PR #12). Following Claude's reviews, main was merged into the original combat PR history (`4e20b7b`, `dde6b2a`, then `a575e9b`); dependent HUD/logger branches received updated prerequisites through merge commits. Remote histories were not rewritten. Claude's new heroes and team instructions are preserved. No changes were pushed to main and Codex merged no PR.

## Runtime architecture

Godot 4.7.2 (standard GDScript build) runs an offline third-person shooter. The main scene is title.tscn. Game registers input, stores settings, indexes converted prefabs and switches screens. Profile owns currency, progression, soldier/hero loadouts, skills and talents. Loading leads to Match, which loads converted Unity scenes, adjusts collision layers, attaches baked navigation and spawns actors. Training and KOH add their own mode controllers.

Actors own a rig, equipped weapons, common skills and optional hero skills. PlayerController/BotController write actor inputs. Weapon uses swept physics rays for hitscan and shotgun, and Projectile uses a ray over each frame's movement to avoid tunneling. Placed skills expose colliders through SkillItem. Damage signals drive hit markers and floating numbers; deaths drive score, respawn and the result screen. Rig uses converted skeletons, original split-body animations and the weapon socket.

Menus and HUD retain the original NGUI artwork rebuilt from JSON by NGUIView, with atlas textures, custom clipping and collider-based picking. Native Godot containers hold currency values; the shop preview uses a SubViewport. HUD handles multiple touches separately, and floating numbers project confirmed world hits into canvas coordinates. The archived Unity recovery project is excluded from Godot imports with .gdignore.

## Confirmed and fixed

| Priority | Problem | Review branch |
|---|---|---|
| High | Diagnostic callbacks retain a recursive mutex below 40 entries, blocking other threads | codex/diagnostic-logger-deadlock |
| High | Piercing/overkill damage reporting and negative HP distort damage feedback | codex/combat-lifecycle |
| High | Delayed melee and bleed can survive weapon cancellation or a life boundary | codex/combat-lifecycle |
| Medium | Respawn inherits weapon cooldown/bloom and controller commands | codex/combat-lifecycle |
| Medium | Android pause/focus loss preserves held touches and accumulated camera drag | codex/hud-input-polish |
| Medium | Count and energy bar are shown together, instead of the original exclusive display modes | codex/hud-input-polish |
| Medium | Match music ignores the music bus toggle | codex/hud-input-polish |
| Performance | Unchanged HUD strings repeatedly run regex/font fitting | codex/hud-input-polish |
| Validation | Resize helpers did not reliably resize the owning Godot Window | codex/hud-input-polish |

## Checks and remaining work

45 game scripts compile on G7c-5 (42 on G7c-4, 38 on G7c-3). The initial literal-reference scan covered 1,379 references in game GDScript/scenes/JSON/shaders and found no missing file paths; dynamic paths and binary resource dependency resolution are separately exercised by engine tests, not established by that scan. The existing map regression passes 49 checks for geometry, collisions, team spawns, floor, death/respawn and shop behavior on the six TDM arenas. Accuracy tests exercise real ray collisions; hero tests exercise abilities in real matches.

The complete AGENTS.md headless list was run on the diagnostic branch. Script compilation, core regression, accuracy, common skills, talents, hero framework and both hero skill suites passed. KOH passed its deterministic rule/map checks but its random bot smoke check initially failed with score [0, 0] after 40 seconds. A diagnostic replay of the same assertions, adding only final bot-location/occupancy output, passed with [90, 0] and showed active combat and hill entry. This is a nondeterministic 40-second smoke check requiring follow-up, not evidence that the logger change broke navigation. Both outcomes are retained; no assertion was removed and the initial failure is not presented as green.

All nine G7c-3 required headless commands subsequently passed on the updated combat and HUD branches, including KOH. The integrated G7c-4 stack passed all 13 headless commands (the ten existing suites and three new regressions), including KOH and all three hero-skill suites. This does not erase the earlier random smoke-check failure.

The final HUD has 15 input checks and 258 ammo display/pixel checks at four verified sizes, including 2576x1189 in Arabic RTL. Following Claude's original-source review, the fixed-offset draft was replaced with exclusive text/bar/Protoss/Arrow/knife modes, preserving original positions/colors and hero-gun counts. Six full-resolution touch screenshots were visually inspected and committed under log/QA_Codex. Actual input at that phone resolution passed menu navigation, purchase, displayed-price deductions and equipment transitions again after G7c-4. Reviewing Sniper's release-fired charge also reproduced an unintended shot on pause/resume; two added checks failed before cancelling active charge on pause and passed afterwards. The 13-command stack run preceded this last small pause correction; the updated HUD regression was rerun afterwards.

After Claude requested G7c-5 integration, the final merged stack passed all **14** AGENTS.md headless commands: 45 game scripts (0 bad), regression, accuracy, KOH, skills, talents, heroes, all four hero-skill suites (including the new Mecha smith test), combat lifecycle (19), HUD input (15), and diagnostic logger (6). This run includes the final Sniper pause correction. The Godot install/import script was also rerun successfully on G7c-5. No assertion was disabled to obtain these results.

Graphical checks use Xvfb/Mesa OpenGL and verify actual pixels, clipping, icons, scrolling, large balances, RTL host layout, viewport/canvas transforms and ammo visibility. Detailed commands, counts and baseline failures are in the adjacent review documents. Test saves are isolated from normal development saves by XDG_DATA_HOME.

The Vulkan/Mobile launch was attempted, but the machine lacks required VK_KHR_surface support and Godot fell back to OpenGL. That is an environment limitation, so Android Vulkan rendering, phone cutouts/safe areas, physical touch, audible output and GPU/frame-time performance remain unverified. No renderer or export settings were changed to hide this limitation.

Peer validation is separate: Claude's PR #9 re-review at `a2c43db` reports PASS for HUD input and ammo rendering under Vulkan at 2576x1189, with screenshots checked by eye. Codex's own graphics runs remain OpenGL; that peer review does not establish a physical phone/audio/performance test.

Existing shutdown retained-resource warnings remain a follow-up. Potential follow-ups requiring separate evidence include camera recoil tuning, enemy avoidance/crowding, damage through cover, save-file recovery and safe-area support. Weapon damage, prices and rewards were kept unchanged; proposals for balance or broad visual redesign need their own rationale and testing.

The existing ui_flow_test.gd stops at Loading, so its zero exit status alone is insufficient. Use loading_test.gd to require Match, and flow_test.gd to require End and actual rewards.
