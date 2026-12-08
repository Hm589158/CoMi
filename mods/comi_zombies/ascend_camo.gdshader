// G25 Zombies Z8: the Power Forge's third tier, ASCENDED. Not a glow over the gun like tiers 1 and 2
// (pap_camo.gdshader): a new finish drawn over it almost opaque (material overlay, lit), black
// obsidian laced with gold filigree, veins of blue light flowing through it, a gold rim and a slow
// shimmer sweeping along. One pass, value noise only (no textures): cheap on phones.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec3 gold : source_color = vec3(1.0, 0.76, 0.28);
uniform vec3 obsidian : source_color = vec3(0.035, 0.03, 0.05);
uniform vec3 energy : source_color = vec3(0.28, 0.72, 1.0);
uniform float scale = 11.0;
uniform float cover = 0.93;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

// thin bright lines where the noise crosses its middle
float ridge(vec3 p, float width) {
	return 1.0 - smoothstep(0.0, width, abs(noise(p) * 2.0 - 1.0));
}

void fragment() {
	vec3 p = local_pos * scale;
	float filigree = max(ridge(p, 0.09), ridge(p * 2.3 + vec3(3.1), 0.06) * 0.7);
	float flow = ridge(p * 0.7 + vec3(0.0, TIME * 0.6, TIME * 0.35), 0.12);
	float pulse = 0.65 + 0.35 * sin(TIME * 2.6 + local_pos.x * 8.0);
	float sweep = smoothstep(0.94, 1.0, sin(dot(local_pos, vec3(4.0, 1.5, 2.5)) - TIME * 1.8) * 0.5 + 0.5);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(obsidian, gold, filigree);
	METALLIC = mix(0.7, 1.0, filigree);
	ROUGHNESS = mix(0.32, 0.18, filigree);
	SPECULAR = 0.7;
	EMISSION = energy * flow * pulse * 2.4 + gold * (filigree * 0.35 + rim * 0.9 + sweep * 1.4);
	ALPHA = cover;
}
