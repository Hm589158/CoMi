// G25 Zombies: the Pack-a-Punch camo, drawn as a material overlay over the weapon's own material:
// drifting violet / cyan bands and a rim glow (additive, unshaded: one cheap pass). Z5: the second
// tier runs it crimson over black, stronger and faster, with a heartbeat pulse.
shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 col_a : source_color = vec4(0.62, 0.18, 1.0, 1.0);
uniform vec4 col_b : source_color = vec4(0.1, 0.85, 1.0, 1.0);
uniform float strength = 0.55;
uniform float speed = 1.0;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float t = TIME * speed;
	float beat = speed > 1.5 ? pow(abs(sin(TIME * 3.4)), 6.0) : 0.0;   // tier 2: a throbbing glow
	float bands = sin(dot(local_pos, vec3(9.0, 6.0, 4.0)) + t * 3.0) * 0.5 + 0.5;
	float sweep = smoothstep(0.92, 1.0, sin(local_pos.x * 3.0 + local_pos.z * 3.0 - t * 2.2) * 0.5 + 0.5);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	vec3 c = mix(col_a.rgb, col_b.rgb, bands);
	ALBEDO = c * (strength * (0.35 + 0.65 * bands) + rim * (0.9 + beat * 1.2)) + col_a.rgb * beat * 0.35 + vec3(1.0) * sweep * 0.6;
}
