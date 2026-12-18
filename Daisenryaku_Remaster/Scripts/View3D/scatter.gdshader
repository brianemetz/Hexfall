shader_type spatial;

// Trees, bushes, rocks and reeds (MultiMesh). INSTANCE_CUSTOM.xy is the
// cell texel in cell_state, so scattered props darken under fog of war like
// the ground; INSTANCE_CUSTOM.z = 1 dusts them with snow.

uniform sampler2D cell_state : filter_nearest;

varying vec2 cell_uv;
varying vec3 tint;
varying float snow;
varying float up;
varying vec3 lp;

void vertex() {
	cell_uv = INSTANCE_CUSTOM.xy;
	snow = INSTANCE_CUSTOM.z;
	// COLOR is the vertex colour times the per-instance variation.
	tint = pow(COLOR.rgb, vec3(2.2));
	up = NORMAL.y;
	lp = VERTEX;
	// Gentle sway, stronger higher up.
	vec3 world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float sway = sin(TIME * 1.6 + world.x * 3.0 + world.z * 2.0) * 0.012 * VERTEX.y / 0.4;
	VERTEX.x += sway;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec4 st = texelFetch(cell_state, ivec2(cell_uv), 0);
	vec3 c = tint;
	// Leaf / surface speckle so props do not look flat-shaded plastic.
	float speck = hash(floor(lp.xz * 90.0) + floor(lp.y * 90.0));
	c *= 0.9 + 0.2 * speck;
	c = mix(c, vec3(0.80, 0.83, 0.88), snow * smoothstep(-0.1, 0.6, up));
	ALBEDO = c * mix(0.30, 1.0, st.r);
	ROUGHNESS = 0.95;
	SPECULAR = 0.25;
	BACKLIGHT = vec3(0.12, 0.16, 0.06) * (1.0 - snow);
}
