shader_type spatial;

// Hex terrain. Vertex COLOR is the ground colour, UV.x goes 0 (hex center)
// to 1 (hex edge) for grid lines, UV.y is the surface type, UV2 is the
// cell's texel in cell_state.
// cell_state: R = visible (fog of war), G = move highlight, B = attack target.
// Surface types: 0 grass, 1 sand, 2 rock, 3 snow, 4 paved, 5 mud,
// 6 earth, 7 river bed, 8 asphalt.

uniform sampler2D cell_state : filter_nearest;
uniform float grid_strength = 0.75;
uniform vec3 territory_colors[8];
uniform float territory_strength = 1.0;
uniform float tile_variation = 0.10;   // per-hex tone change, so tiles read as tiles

varying vec2 cell_uv;
varying float rim;
varying float mat;
varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	cell_uv = UV2;
	rim = UV.x;
	mat = UV.y;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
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

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

// Height of the surface detail for each type, used for colour and bump.
float detail(vec2 p, float m) {
	if (m < 0.5) {           // grass: clumps and blades
		return fbm(p * 9.0) * 0.6 + noise(p * 70.0) * 0.4;
	} else if (m < 1.5) {    // sand: wind ripples
		float warp = fbm(p * 3.0) * 4.0;
		return 0.5 + 0.35 * sin(p.x * 55.0 + p.y * 18.0 + warp) + 0.15 * noise(p * 60.0);
	} else if (m < 2.5) {    // rock: strata and cracks
		return fbm(p * 14.0) * 0.7 + noise(p * 45.0) * 0.3;
	} else if (m < 3.5) {    // snow: soft drifts
		return fbm(p * 4.0) * 0.8 + noise(p * 30.0) * 0.2;
	} else if (m < 4.5) {    // paving: slabs
		vec2 g = fract(p * 20.0);
		float seam = min(min(g.x, 1.0 - g.x), min(g.y, 1.0 - g.y));
		return smoothstep(0.0, 0.05, seam) * 0.35 + 0.45 + noise(p * 40.0) * 0.2;
	} else if (m < 5.5) {    // mud
		return fbm(p * 7.0);
	} else if (m < 6.5) {    // earth / forest floor: pebbles and leaf litter
		return fbm(p * 12.0) * 0.5 + noise(p * 80.0) * 0.5;
	} else if (m < 7.5) {    // river bed
		return fbm(p * 10.0);
	}
	return noise(p * 90.0);  // asphalt grain
}

void fragment() {
	vec4 st = texelFetch(cell_state, ivec2(cell_uv), 0);
	// Vertex colours are written as sRGB; light math needs linear.
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	vec2 p = world_pos.xz;
	float m = floor(mat + 0.5);

	// Large-scale variation so neighbouring hexes do not repeat.
	float macro = fbm(p * 0.35);
	c *= 0.84 + 0.32 * macro;

	float d = detail(p, m);
	float rough = 0.93;
	if (m < 0.5) {
		// Grass: darker clumps, sun-bleached and dry patches.
		c *= 0.78 + 0.42 * d;
		float dry = smoothstep(0.55, 0.75, fbm(p * 1.3 + 7.0));
		c = mix(c, c * vec3(1.25, 1.12, 0.78), dry * 0.55);
		float dirt = smoothstep(0.68, 0.82, fbm(p * 2.5 + 3.0));
		c = mix(c, vec3(0.13, 0.10, 0.07), dirt * 0.5);
	} else if (m < 1.5) {
		c *= 0.88 + 0.22 * d;
		rough = 0.96;
	} else if (m < 2.5) {
		// Rock: banding by height, lichen in the hollows.
		float band = 0.5 + 0.5 * sin(world_pos.y * 60.0 + fbm(p * 6.0) * 6.0);
		c *= 0.72 + 0.28 * band + 0.25 * (d - 0.5);
		c = mix(c, vec3(0.06, 0.08, 0.04), smoothstep(0.6, 0.8, fbm(p * 5.0)) * 0.35 * world_normal.y);
		rough = 0.88;
	} else if (m < 3.5) {
		c *= 0.94 + 0.08 * d;
		// Exposed rock on steep slopes.
		float steep = smoothstep(0.82, 0.6, world_normal.y);
		c = mix(c, vec3(0.10, 0.10, 0.10), steep * 0.75);
		rough = 0.55;
	} else if (m < 4.5) {
		c *= 0.80 + 0.25 * d;
		c = mix(c, c * 0.6, smoothstep(0.6, 0.8, fbm(p * 3.0 + 11.0)) * 0.5);   // stains
		rough = 0.85;
	} else if (m < 5.5) {
		c *= 0.7 + 0.4 * d;
		float puddle = smoothstep(0.62, 0.7, fbm(p * 2.2 + 5.0));
		c = mix(c, c * 0.45, puddle);
		rough = mix(0.9, 0.15, puddle);
	} else if (m < 6.5) {
		c *= 0.75 + 0.45 * d;
	} else if (m < 7.5) {
		c *= 0.8 + 0.3 * d;
	} else {
		c *= 0.85 + 0.25 * d;
		rough = 0.8;
	}

	// Bump from the detail pattern (finite differences).
	float e = 0.004;
	float dx = detail(p + vec2(e, 0.0), m) - d;
	float dz = detail(p + vec2(0.0, e), m) - d;
	float strength = (m < 0.5) ? 0.5 : ((m < 1.5) ? 0.9 : ((m < 2.5) ? 1.6 : ((m < 4.5) ? 0.5 : 0.7)));
	NORMAL_MAP = normalize(vec3(-dx * strength * 10.0, -dz * strength * 10.0, 1.0)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	// Tiles: each hex gets its own slight tone, a lit bevel just inside
	// the edge and a dark groove on the edge, so the grid reads clearly
	// from any zoom without hiding the ground.
	c *= 1.0 - tile_variation * 0.5 + tile_variation * hash(floor(cell_uv * 4096.0));
	float bevel = smoothstep(0.80, 0.90, rim) * (1.0 - smoothstep(0.90, 0.93, rim));
	c *= 1.0 + 0.10 * bevel * grid_strength;
	float line = smoothstep(0.915, 0.975, rim);
	c = mix(c, c * 0.35, line * grid_strength);

	// Territory: a faint wash of the owner's color plus a colored band
	// just inside the hex edge.
	int owner = int(round(st.a * 255.0));
	if (owner < 8) {
		vec3 tc = territory_colors[owner];
		float band = smoothstep(0.84, 0.9, rim) * (1.0 - smoothstep(0.9, 0.915, rim));
		c = mix(c, tc * 0.8, 0.07 * territory_strength);
		c = mix(c, tc, band * 0.55 * territory_strength);
	}

	float pulse = 0.5 + 0.5 * sin(TIME * 3.0);
	vec3 move_col = vec3(0.30, 0.62, 1.0);
	vec3 attack_col = vec3(1.0, 0.30, 0.22);
	c = mix(c, move_col * 0.6, st.g * (0.16 + 0.06 * pulse));
	c = mix(c, move_col, st.g * line * 0.85);
	c = mix(c, attack_col * 0.7, st.b * (0.30 + 0.15 * pulse));
	c = mix(c, attack_col, st.b * line);

	c *= mix(0.30, 1.0, st.r);

	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = 0.35;
	EMISSION = (move_col * st.g + attack_col * st.b) * line * 0.3 * st.r;
}
