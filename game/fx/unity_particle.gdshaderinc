// Port of the game's particle shaders (Triniti/Particle/AA_COL_DO, AB_COL_DO, ABAA_COL_DO and
// Particles/Additive | Alpha Blended): colour = clamp(mul x tint x vertex colour x texture).
// Unity renders to an 8-bit target, so the result is clamped before blending.
// mode: 0 billboard, 1 stretched billboard (needs particle_flag_align_y), 2 horizontal billboard,
//       3 raw world-space geometry (trails, meshes).
uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(0.5);
uniform float mul = 2.0;
uniform vec4 tex_st = vec4(1.0, 1.0, 0.0, 0.0);
uniform int mode = 0;
uniform int h_frames = 1;
uniform int v_frames = 1;
uniform bool anim_loop = true;
uniform float length_scale = 2.0;
uniform float velocity_length = 0.0;
// G25 Zombies: a Power Forge weapon's shots take this colour (alpha = how much), keeping the brightness.
uniform vec4 recolor = vec4(0.0);

void vertex() {
	if (mode == 0 || mode == 2) {
		float a = INSTANCE_CUSTOM.x;
		vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
		mat4 mw;
		if (mode == 0) {
			mw = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
		} else {
			mw = mat4(vec4(1.0, 0.0, 0.0, 0.0), vec4(0.0, 0.0, -1.0, 0.0), vec4(0.0, 1.0, 0.0, 0.0), MODEL_MATRIX[3]);
		}
		mw = mw * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_MATRIX = VIEW_MATRIX * mw * mat4(vec4(sc.x, 0.0, 0.0, 0.0), vec4(0.0, sc.y, 0.0, 0.0), vec4(0.0, 0.0, sc.z, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	} else if (mode == 1) {
		// Unity stretched billboard: the quad runs backwards from the particle along its velocity
		// and turns around that axis to face the camera.
		vec3 c = MODEL_MATRIX[3].xyz;
		float size = length(MODEL_MATRIX[0].xyz);
		vec3 dir = normalize(MODEL_MATRIX[1].xyz);
		vec3 side = cross(dir, normalize(CAMERA_POSITION_WORLD - c));
		side = length(side) > 1e-4 ? normalize(side) : normalize(INV_VIEW_MATRIX[0].xyz);
		float len = size * length_scale + velocity_length;
		vec3 wp = c + side * VERTEX.x * size - dir * (0.5 - VERTEX.y) * len;
		VERTEX = wp;
		MODELVIEW_MATRIX = VIEW_MATRIX;
		UV = vec2(1.0 - UV.y, UV.x);   // texture U runs along the motion, head on the right
	}
	if (h_frames * v_frames > 1) {
		float hf = float(h_frames);
		float vf = float(v_frames);
		float total = hf * vf;
		float frame = floor(INSTANCE_CUSTOM.z * total);
		frame = anim_loop ? mod(frame, total) : clamp(frame, 0.0, total - 1.0);
		UV /= vec2(hf, vf);
		UV += vec2(mod(frame, hf) / hf, floor((frame + 0.5) / hf) / vf);
	}
	UV = UV * tex_st.xy + tex_st.zw;
}

void fragment() {
	vec4 c = clamp(mul * tint * clamp(COLOR, 0.0, 1.0) * texture(tex, UV), 0.0, 1.0);
	if (recolor.a > 0.0) {
		float lum = max(c.r, max(c.g, c.b));
		c.rgb = mix(c.rgb, clamp(recolor.rgb * lum * 1.35, 0.0, 1.0), recolor.a);
	}
	ALBEDO = c.rgb;
	ALPHA = c.a;
}
