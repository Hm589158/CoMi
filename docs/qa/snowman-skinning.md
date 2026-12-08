# Snow Man head/belly streak investigation

The owner's screenshot shows horizontal textured triangles stretching across the shop preview,
near the belly, and a broken-looking head outline. Its build label is **G7c-2**. This report does
**not** establish a root cause or claim an Android fix. It records current-source reproduction
coverage so a future fix can be checked without changing the original model speculatively.

## Evidence and original references

- Baseline: `61da756` (latest `origin/main`, G7c-5), Godot **4.7.2**.
- Original `AvatarConfig.txt`, row `epuip_018`: `SNOW MAN`, model `Role18`, HP 250, shield 400;
  these match the owner's screenshot. `PlayerUIShow.cs:ChangeAvatar/ChangeWeapon/RotatePlayer`
  describe model replacement, the weapon socket, idle animation and preview rotation.
- Role18's imported body has 507 vertices and 16 skin binds. All nonzero-weight bind indices
  resolve; decoded weight sums are 0.999969–1.0. CPU rest-pose radius is about 2.239 m.
- `triniti_common.gdshaderinc` changes fragment color only, with no vertex deformation. Ordinary
  preview idle and the imported Role18 resources have no relevant change since G7c-2; the later
  Rig changes concern special hero clips, which this soldier preview does not use.
- Although the animation library gained hero clips after G7c-2, a property-by-property comparison
  of the sampled submachine-gun idle (upper/lower), run (lower) and fire (upper) clips found no
  differences against G7c-2's library.
- Direct idle/run/fire rendering and the actual shop SubViewport both displayed intact geometry
  on Mesa OpenGL and **Vulkan Mobile**. Vulkan activation was verified from the engine log and
  `RenderingServer.get_current_rendering_method()`, rather than accepting silent GL fallback.

## Added reproduction test

`tools/snowman_skinning_render_test.gd` instantiates the real shop at **2576x1189**, with Arabic
locale and an RTL host. It renders Snow Man with the original `weapon_001`, samples 12 idle
angles, then switches to the starter armor and back to Snow Man twice. Each replacement samples
its first rendered frame and idle/run/fire poses: **24 image checks per renderer**.

For each frame it independently evaluates CPU skin matrices and projects all avatar/weapon
vertices into camera space. Transparent-viewport pixel readback must contain the character and
have **zero visible pixels outside those bounds**, allowing a 4-pixel rasterization margin.
It also checks finite poses, nonnegative normalized weights and valid bind/bone indices. A broad
twice-rest-extent guard catches gross CPU-side deformation in these ordinary poses. These are
QA tolerances, not new gameplay values. The test restores the profile fields, locale, window
size and layout it temporarily changes; `Game.settings` is untouched.

Run with a graphical display (headless deliberately exits 2):

```bash
godot --path . --audio-driver Dummy --rendering-method mobile --resolution 2576x1189 \
  --script tools/snowman_skinning_render_test.gd -- log/QA_Codex_Skinning/vulkan mobile
godot --path . --audio-driver Dummy --rendering-method gl_compatibility --resolution 2576x1189 \
  --script tools/snowman_skinning_render_test.gd -- log/QA_Codex_Skinning/opengl gl_compatibility
```

The final positional argument asserts the renderer actually used. On the prepared cloud machine,
start Xvfb with `/workspace/.cloud-setup/start-display.sh`, set `DISPLAY=:99`, and use the isolated
QA wrapper. `/workspace/.cloud-setup/qa/bin/godot-vulkan` activates Debian's locally extracted
Lavapipe ICD and loader; the default wrapper alone previously fell back to GL.

## Results and limits

- Both renderers: `SNOWMAN SKINNING RENDER: PASS (0 failures)`, exit 0. Actual images were inspected.
- Negative control: a temporary external copy injected one unrelated visible triangle outside
  the CPU bounds. The pixel assertions failed and the process exited 1. It is a test of the
  detector, **not a reproduction of the owner's defect**; no mutation enters production assets.
- The mandatory headless suite results are captured in `log/QA_Codex_Skinning/required.txt`.
- Vulkan used **software llvmpipe**, not the phone GPU. This cannot exclude a device/driver bug,
  APK-specific imported data issue, or deformation contained inside the projected bounding box.
  Four settling frames per pose sample short animations, not a full match or long stress run.
- Some runs retain the existing shutdown ObjectDB/resource warning, also present in the core
  regression. It does not change assertion/exit results and is not claimed fixed here.

Needed next: phone model/Android version, the exact installed APK version and whether the same
artifact occurs during a match or only in the shop. Compare G7c-2 with the latest merged APK
on that device. If reproducible, capture `adb logcat` renderer/errors and test MSAA/renderer
overrides individually to identify the driver/resource boundary; avoid changing the project's
default renderer or rebuilding original mesh/animation resources without evidence.

## Inspected screenshots

Vulkan, front and rear views:

![Snow Man front, Vulkan](../../log/QA_Codex_Skinning/vulkan/snowman_25.png)
![Snow Man rear, Vulkan](../../log/QA_Codex_Skinning/vulkan/snowman_175.png)

OpenGL comparison:

![Snow Man front, OpenGL](../../log/QA_Codex_Skinning/opengl/snowman_25.png)
