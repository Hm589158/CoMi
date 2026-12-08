// G25 Zombies: the green halo behind a power-up icon (billboard quad, additive, pulsing).
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.25, 1.0, 0.35, 1.0);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	float a = atan(c.y, c.x);
	float rays = 0.5 + 0.5 * sin(a * 8.0 + TIME * 2.5);
	float core = smoothstep(1.0, 0.15, r);
	float pulse = 0.8 + 0.2 * sin(TIME * 5.0);
	ALBEDO = color.rgb * (core * 0.9 + rays * smoothstep(1.0, 0.3, r) * 0.35) * pulse;
}
