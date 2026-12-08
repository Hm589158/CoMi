shader_type spatial;
// G25 Zombies: the force-field barrier that closes a part of the map until it is bought. Glowing
// orange hex cells drifting up over a faint fill, bright at the edges (the bridges' own glass is cyan,
// so a closed passage reads at once).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color = vec4(1.0, 0.42, 0.08, 1.0);
uniform float strength = 1.0;

float hex_edge(vec2 p) {
	p *= vec2(1.0, 1.1547);
	vec2 a = mod(p, vec2(1.0, 1.732)) - vec2(0.5, 0.866);
	vec2 b = mod(p + vec2(0.5, 0.866), vec2(1.0, 1.732)) - vec2(0.5, 0.866);
	vec2 g = dot(a, a) < dot(b, b) ? a : b;
	g = abs(g);
	float d = max(dot(g, vec2(0.866, 0.5)), g.x);
	return smoothstep(0.40, 0.48, d);
}

void fragment() {
	vec2 uv = UV;
	vec2 size = vec2(11.0, 3.6);
	vec2 p = uv * size * 1.6 + vec2(0.0, TIME * 0.35);
	float cells = hex_edge(p);
	float pulse = 0.55 + 0.45 * sin(TIME * 2.6 + uv.y * 6.0 - uv.x * 3.0);
	float edge = smoothstep(0.08, 0.0, min(min(uv.x, 1.0 - uv.x) * size.x / size.y, min(uv.y, 1.0 - uv.y)));
	float scan = smoothstep(0.02, 0.0, abs(fract(uv.y * 1.5 - TIME * 0.4) - 0.5) - 0.47);
	float fill = 0.10 + cells * 0.45 * pulse + scan * 0.25 + edge * 0.9;
	ALBEDO = tint.rgb * fill * strength * 1.6;
	ALPHA = 1.0;
}
