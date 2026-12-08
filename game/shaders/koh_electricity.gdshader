shader_type spatial;
// Simplified port of the original "ElectricityVertAnim" (KOH tower -> player arc, Electricity.prefab).
// Same idea and constants as the recovered GLES program: summed sines along the arc (UV.y) displace
// the strip, brightness flickers between _Brightness_Min/_Max, additive (Blend One One), ZWrite Off.
// Not a 1:1 reconstruction of every term; the ends stay pinned to the tower and the player.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(0.058823526, 0.36816138, 1.0, 1.0);
uniform float brightness_min = 0.712912;
uniform float brightness_max = 1.8749998;
uniform float sharpness = 1.7857141;
uniform float noise_scale = 1.0;
uniform float noise_rate = 0.65;
uniform float noise_freq = 1.0;

varying float v_flicker;

void vertex() {
	float t = fract(TIME * 0.05) * 25.0;
	float tt = t + (floor(t * 1.123) + floor(t * 3.0)) * 8.93;
	float u = UV.y;
	float n = sin((u + tt * 3.0 * noise_rate) * 193.1759 * noise_freq) * 0.25
		+ sin((u + tt * 0.15 * noise_rate) * 8.567 * noise_freq) * 5.0
		+ sin((u + tt * 0.15 * noise_rate) * 93.15 * noise_freq) * 0.5
		+ sin((u - tt * 0.1051 * noise_rate) * 25.31 * noise_freq) * 1.5;
	float n2 = sin((u + tt * 0.2 * noise_rate) * 11.3 * noise_freq) * 2.0
		+ sin((u - tt * 0.37 * noise_rate) * 57.1 * noise_freq) * 0.6;
	float env = sin(clamp(u, 0.0, 1.0) * PI);   // pinned at both ends
	VERTEX.z += n * 0.06 * noise_scale * env;
	VERTEX.y += n2 * 0.06 * noise_scale * env;
	v_flicker = mix(0.5, 1.0, fract(t * 3.0) * fract(t * 1.123));
}

void fragment() {
	float across = 1.0 - abs(UV.x - 0.5) * 2.0;
	float core = pow(clamp(across, 0.0, 1.0), sharpness);
	float b = mix(brightness_min, brightness_max, v_flicker);
	ALBEDO = color.rgb * core * b;
}
