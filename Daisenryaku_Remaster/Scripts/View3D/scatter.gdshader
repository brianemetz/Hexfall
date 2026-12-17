shader_type spatial;

// Trees and reeds (MultiMesh). INSTANCE_CUSTOM.xy is the cell texel in
// cell_state, so scattered props darken under fog of war like the ground.

uniform sampler2D cell_state : filter_nearest;

varying vec2 cell_uv;
varying vec3 tint;

void vertex() {
	cell_uv = INSTANCE_CUSTOM.xy;
	tint = pow(COLOR.rgb, vec3(2.2));
	// Gentle sway, stronger higher up.
	vec3 world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float sway = sin(TIME * 1.6 + world.x * 3.0 + world.z * 2.0) * 0.015 * VERTEX.y / 0.4;
	VERTEX.x += sway;
}

void fragment() {
	vec4 st = texelFetch(cell_state, ivec2(cell_uv), 0);
	ALBEDO = tint * mix(0.30, 1.0, st.r);
	ROUGHNESS = 0.95;
}
