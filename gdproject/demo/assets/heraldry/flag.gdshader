shader_type spatial;
render_mode cull_disabled;

uniform float speed = 2.0;
uniform float frequency_y = 5.0;
uniform float frequency_x = 2.5;
uniform float frequency_z = 2.5;
uniform float amplitude_y = 0.1;
uniform float amplitude_x = 0.05;
uniform float amplitude_z = 0.05;
uniform float inclination = -0.02;

uniform float phase = 0.0;

uniform sampler2D tex;
uniform vec2 tex_scale = vec2(1.0, 1.0);

void fragment(){
    vec2 scaled_uv = (UV - vec2(0.0, 0.25)) * tex_scale;

    if (scaled_uv.y > 1.0 || scaled_uv.y < 0.0) {
		// sample bg color
        scaled_uv = vec2(0.0, 0.0);
    }

	ALBEDO = texture(tex, scaled_uv).rgb;
}

void vertex(){
    // Z-wave movement from top to bottom
    VERTEX.z += sin((phase + UV.y - TIME * speed) * frequency_z) * amplitude_z * UV.y;
    
    // Adjust X movement (optional, based on your desired effect)
    VERTEX.x += cos((phase + UV.y - TIME * speed) * frequency_x) * amplitude_x * 0.1 * UV.y;

    // Add inclination if needed
    VERTEX.x -= (1.0 - UV.y) * inclination;
}