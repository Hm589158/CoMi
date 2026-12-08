// Port of the Triniti mobile shaders (Shader/*.shader in the Unity project):
// unlit:  col = MainTex * _Color [* LightMap(uv2)] [* 2 for *_DO variants]
// anisotropic: floors and walls seen at a grazing angle stay sharp instead of smearing (G19)
uniform sampler2D main_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 main_st = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 color : source_color = vec4(1.0);
uniform bool use_lightmap = false;
uniform sampler2D light_map : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 lm_st = vec4(1.0, 1.0, 0.0, 0.0);
uniform float mul = 1.0;
instance uniform vec4 team_tint : source_color = vec4(1.0);

void fragment() {
	vec4 c = texture(main_tex, UV * main_st.xy + main_st.zw) * color;
	if (use_lightmap) c *= texture(light_map, UV2 * lm_st.xy + lm_st.zw);
	c *= mul;
	c.rgb *= team_tint.rgb;
	ALBEDO = c.rgb;
	#ifdef TRINITI_ALPHA
	ALPHA = clamp(c.a, 0.0, 1.0);
	#endif
}
