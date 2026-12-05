// Podłoga z siatką co 1 m - ułatwia ocenę skali i prędkości ruchu.
shader_type spatial;

uniform vec3 base_color : source_color = vec3(0.46, 0.46, 0.44);
uniform vec3 line_color : source_color = vec3(0.22, 0.22, 0.22);
uniform float line_width = 0.03;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// odległość do najbliższej linii siatki (całkowite metry w X i Z)
	vec2 g = abs(fract(world_pos.xz + 0.5) - 0.5);
	float d = min(g.x, g.y);
	float aa = fwidth(d);
	float line = 1.0 - smoothstep(line_width * 0.5 - aa, line_width * 0.5 + aa, d);
	ALBEDO = mix(base_color, line_color, line * 0.8);
	ROUGHNESS = 0.9;
}
