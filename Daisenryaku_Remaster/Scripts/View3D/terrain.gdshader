shader_type spatial;

// Hex terrain. Vertex COLOR is the ground color, UV.x goes 0 (hex center)
// to 1 (hex edge) for grid lines, UV2 is the cell's texel in cell_state.
// cell_state: R = visible (fog of war), G = move highlight, B = attack target.

uniform sampler2D cell_state : filter_nearest;
uniform float grid_strength = 0.35;

varying vec2 cell_uv;
varying float rim;
varying vec3 world_pos;

void vertex() {
	cell_uv = UV2;
	rim = UV.x;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec4 st = texelFetch(cell_state, ivec2(cell_uv), 0);
	// Vertex colors are written as sRGB; light math needs linear.
	vec3 c = pow(COLOR.rgb, vec3(2.2));

	// Ground detail: two octaves of noise so flat hexes are not flat color.
	float n = noise(world_pos.xz * 6.0) * 0.6 + noise(world_pos.xz * 23.0) * 0.4;
	c *= 0.86 + 0.28 * n;

	float line = smoothstep(0.90, 0.99, rim);
	c = mix(c, c * 0.55, line * grid_strength);

	float pulse = 0.5 + 0.5 * sin(TIME * 3.0);
	vec3 move_col = vec3(0.10, 0.45, 1.0);
	vec3 attack_col = vec3(1.0, 0.25, 0.2);
	c = mix(c, move_col, st.g * (0.14 + 0.08 * pulse));
	c = mix(c, move_col * 1.5, st.g * line * 0.9);
	c = mix(c, attack_col, st.b * (0.35 + 0.2 * pulse));
	c = mix(c, attack_col * 1.3, st.b * line);

	c *= mix(0.30, 1.0, st.r);

	ALBEDO = c;
	ROUGHNESS = 0.92;
	EMISSION = (move_col * st.g + attack_col * st.b) * line * 0.35 * st.r;
}
