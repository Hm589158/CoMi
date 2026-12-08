// G25 Zombies: the light beam over the Mystery Box, so the player can find it across the map.
// An open cylinder, additive, fading towards the top and at grazing angles.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.35, 0.8, 1.0, 1.0);
uniform float strength = 0.55;

void fragment() {
	float h = UV.y;   // 0 at the top of the mesh, 1 at the bottom
	float edge = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.6);
	float pulse = 0.85 + 0.15 * sin(TIME * 2.0 - h * 8.0);
	ALBEDO = color.rgb * strength * pow(h, 1.8) * edge * pulse;
}
