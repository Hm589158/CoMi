# Shop preview MSAA parity

The owner confirms Redmi Note 15 Pro Plus and **shop-only** head/belly streaks. Gameplay uses
the project's 2x MSAA, but the shop creates a SubViewport with default disabled MSAA. The
fix copies the containing viewport's quality, retaining the project's 2x choice and respecting
disabled MSAA in embedded hosts. It changes no model, animation, weapon or economy value.

This is a confirmed configuration gap and a candidate mitigation for the reported phone issue.
[Godot #115217](https://github.com/godotengine/godot/issues/115217) reports similar horizontal
corruption on some Adreno drivers; [a device reproduction report](https://github.com/godotengine/godot/issues/115217#issuecomment-5444347814)
lists MSAA as a mitigation. **The owner's GPU/driver and the actual phone fix are unverified.**
The original `PlayerUIShow.cs` remains the preview/rotation/weapon-mount reference. There is no
Unity-specific quality setting being invented: this uses the existing Godot project's quality.

`tools/shop_render_test.gd` now temporarily selects Snow Man and the opaque starter weapon,
then checks actual partially covered edge pixels in the raw preview, rather than merely checking
the MSAA property. It exercises three window sizes and two embedded/canvas-transform cases,
restoring profile and root MSAA afterwards. Test-only 4x is deliberate: `vulkaninfo` reports
Lavapipe supports **1x/4x, not 2x**; 2x silently falls back to 1x in this software environment.
The test does not raise production quality to 4x.

Results on Godot 4.7.2:

- Original shop with the same updated fixture: **FAIL (3 failures), exit 1**, zero edge coverage.
- Fixed shop, software Vulkan Mobile and OpenGL: **PASS (0 failures), exit 0**, over 600 edge
  pixels in normal windows; zero in embedded hosts that disable MSAA. Existing icon, scrolling,
  clipping and currency checks also pass.
- The PR #13 skinning fixture, run externally against this branch: 24 image cases pass on Vulkan.
  Phone-sized screenshots below use test-only 4x so supported multisample rendering is exercised.
- Mandatory headless suite: 13 pass; `skills_test.gd` fails its random 45-second bot encounter
  assertion (0 uses). Every deterministic skill-effect assertion passes. An external diagnostic
  copy with `seed(12345)` passes, including bot use. The previous baseline run for PR #13 passed
  all fourteen tests. The changed shop code never runs in that match test; this random encounter
  result remains recorded, not erased by the seeded success. Details in the QA result file.

Follow-up for Claude: test the PR APK on the owner's phone, record Android/APK/GPU driver
versions, and confirm whether the streaks disappear. The 512x512 menu viewport now allocates
multisample buffers when the host enables them; this small extra cost stays outside gameplay.

![Before, host 4x but preview disabled](../../log/QA_Codex_PreviewAA/before.png)
![After, preview follows host 4x](../../log/QA_Codex_PreviewAA/after.png)
