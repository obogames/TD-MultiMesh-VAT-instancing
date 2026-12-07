// Vertex Animation Texture (VAT) shader, paired with tools/vat_baker.gd.
//
// The baker writes absolute, already skinned vertex positions and normals into two
// float textures: one texel per vertex, `vat_rows_per_frame` rows per frame,
// frames stacked vertically. Every vertex stores its index in UV2.x.
//
// Per-instance control through MultiMesh custom data (INSTANCE_CUSTOM):
//   r = first frame of the clip (row block)
//   g = number of frames in the clip
//   b = loop:     phase in [0, 1)
//       one-shot: start time (clock modulo vat_one_shot_window)
//   a = playback speed. >= 0 loops, < 0 plays once and holds the last frame
// The GL Compatibility renderer stores custom data as half floats, so the values
// above are kept small (frame numbers below 2048, start time wrapped).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D vat_positions : filter_nearest, repeat_disable;
uniform sampler2D vat_normals : filter_nearest, repeat_disable;
uniform float vat_fps = 30.0;
uniform int vat_rows_per_frame = 1;
// Set by VATCrowd every frame. Negative: fall back to the built-in TIME.
uniform float vat_clock = -1.0;
uniform float vat_one_shot_window = 60.0;

uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.85;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.5;

ivec2 vat_texel(int vertex_id, int frame, int width) {
	return ivec2(vertex_id % width, frame * vat_rows_per_frame + vertex_id / width);
}

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	float clock = vat_clock >= 0.0 ? vat_clock : TIME;
	float start = c.r;
	float frames = max(c.g, 1.0);
	float speed = c.a;

	float f;
	if (speed >= 0.0) {
		// Looping: the last baked frame equals the first for cyclic clips,
		// so the loop runs over (frames - 1) intervals.
		float span = max(frames - 1.0, 1.0);
		f = mod(clock * vat_fps * speed + c.b * span, span);
	} else {
		float elapsed = mod(clock - c.b, vat_one_shot_window);
		f = min(elapsed * vat_fps * -speed, frames - 1.0);
	}

	int last = int(frames) - 1;
	int f0 = min(int(floor(f)), last);
	int f1 = min(f0 + 1, last);
	float t = f - float(f0);

	int vid = int(UV2.x + 0.5);
	int width = textureSize(vat_positions, 0).x;
	int s = int(start + 0.5);
	ivec2 a0 = vat_texel(vid, s + f0, width);
	ivec2 a1 = vat_texel(vid, s + f1, width);

	VERTEX = mix(texelFetch(vat_positions, a0, 0).rgb, texelFetch(vat_positions, a1, 0).rgb, t);
	NORMAL = normalize(mix(texelFetch(vat_normals, a0, 0).rgb, texelFetch(vat_normals, a1, 0).rgb, t));
}

void fragment() {
	vec4 albedo = texture(albedo_texture, UV) * albedo_color;
	ALBEDO = albedo.rgb;
	METALLIC = metallic;
	ROUGHNESS = roughness;
	SPECULAR = specular;
}
