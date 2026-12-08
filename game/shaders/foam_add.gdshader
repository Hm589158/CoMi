// Port of the original "Foam_add" (Energy_shield_01): additive, two-sided, no depth write,
// colour = MainTex * Color * 2, alpha = MainTex.a * Color.a, both * 2, then * Cutout mask.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D main_tex : source_color, repeat_enable;
uniform vec4 main_st = vec4(1.0, 1.0, 0.0, 0.0);
uniform sampler2D cutout_tex : source_color, repeat_enable;
uniform vec4 cutout_st = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 color : source_color = vec4(1.0);

void fragment() {
	vec4 t = texture(main_tex, UV * main_st.xy + main_st.zw);
	vec4 c = clamp(color, 0.0, 1.0);
	vec4 col = vec4(t.rgb * c.rgb * 2.0, t.a * color.a) * 2.0;
	col *= texture(cutout_tex, UV * cutout_st.xy + cutout_st.zw);
	ALBEDO = col.rgb;   // blend_add: rgb * alpha + destination (Blend SrcAlpha One)
	ALPHA = clamp(col.a, 0.0, 1.0);
}
