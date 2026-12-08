// G25 Zombies: the hole a zombie climbs out of. A floor plane: a jagged dark pit with a glowing torn
// lip, a broken rubble rim, cracks running out over the floor and a scorch halo. Per-instance
// fade / seed, so every hole shares one material and still looks different.
shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never, shadows_disabled, specular_disabled;

instance uniform float fade = 1.0;
instance uniform float seed = 0.0;

float hash(float n) { return fract(sin(n) * 43758.5453); }

float noise1(float x) {
	float i = floor(x);
	float f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(hash(i + seed * 17.0), hash(i + 1.0 + seed * 17.0), f);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	float a = atan(c.y, c.x);
	float u = a / 6.2831853 + 0.5;
	// the pit: a jagged edge (the noise wraps around: 14 and 42 cells per turn)
	float edge = 0.34 + 0.08 * noise1(mod(u * 14.0, 14.0)) + 0.03 * noise1(mod(u * 42.0, 42.0));
	float pit = 1.0 - smoothstep(edge - 0.035, edge + 0.01, r);
	// broken rubble ring around it, lumpy outer border
	float outer = edge + 0.16 + 0.1 * noise1(mod(u * 9.0, 9.0) + 31.0);
	float rim = smoothstep(edge - 0.01, edge + 0.03, r) * (1.0 - smoothstep(outer - 0.05, outer, r));
	float chunk = noise1(u * 70.0 + floor(r * 16.0) * 13.0);
	// cracks: seven wobbly rays that thin out towards their ends
	float crack = 0.0;
	for (int i = 0; i < 7; i++) {
		float fi = float(i);
		float th = (fi + hash(fi * 3.7 + seed * 11.0) * 0.8) * 6.2831853 / 7.0;
		float len = 0.62 + 0.33 * hash(fi * 5.1 + seed * 3.0);
		th += 0.22 * sin(r * 11.0 + fi * 2.3) * r;
		float d = r * abs(sin(a - th));
		float w = 0.022 * clamp(1.0 - r / len, 0.0, 1.0) + 0.002;
		float on = (1.0 - smoothstep(w * 0.4, w, d)) * step(0.0, cos(a - th));
		crack = max(crack, on * step(edge, r) * (1.0 - smoothstep(len - 0.12, len, r)));
	}
	float halo = 0.42 * (1.0 - smoothstep(0.35, 0.98, r));
	// colours, inside out
	float depth = clamp(r / max(edge, 0.01), 0.0, 1.0);
	vec3 pit_col = vec3(0.012, 0.01, 0.01);
	vec3 rim_col = mix(vec3(0.16, 0.14, 0.12), vec3(0.32, 0.29, 0.26), step(0.55, chunk));
	rim_col *= 0.55 + 0.45 * smoothstep(edge, edge + 0.09, r);   // shadowed lip
	vec3 col = vec3(0.03, 0.025, 0.02);                           // scorch
	float al = halo;
	col = mix(col, rim_col, rim * 0.95);
	al = max(al, rim * 0.95);
	col = mix(col, vec3(0.015), crack);
	al = max(al, crack * 0.85);
	col = mix(col, pit_col, pit);
	al = max(al, pit);
	ALBEDO = col;
	ROUGHNESS = 1.0;
	// embers deep in the pit, flickering
	float flick = 0.75 + 0.25 * sin(TIME * 9.0 + seed * 7.0) * sin(TIME * 5.3 + seed);
	// a hot glowing lip where the floor tore, so the hole reads on dark and bright floors alike
	float lip = smoothstep(edge - 0.05, edge - 0.005, r) * (1.0 - smoothstep(edge, edge + 0.035, r));
	// dark deep down, a faint heat just inside the edge, the torn lip glowing
	float ember = pit * smoothstep(0.55, 0.98, depth) * 0.3 + lip * (0.55 + 0.45 * noise1(u * 30.0 + TIME * 0.7));
	EMISSION = vec3(1.0, 0.32, 0.06) * ember * flick * 1.4;
	ALPHA = al * clamp(fade, 0.0, 1.0);
}
