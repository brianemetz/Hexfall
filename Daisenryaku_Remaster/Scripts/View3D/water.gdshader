shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

// Animated water plane. Looks up the hex under each pixel so fog of war
// and move highlights also show on water. The colour comes from how much
// water the view ray passes through (read from the depth buffer): clear
// and green-blue over shallows, dark blue over deep sea, with foam where
// water meets land and refraction of the bottom.

uniform sampler2D cell_state : filter_nearest;
uniform vec2 cell_origin;      // first cell (column, row) of cell_state
uniform vec2 cell_count;       // cell_state size in cells
uniform vec3 shallow_color : source_color = vec3(0.16, 0.42, 0.44);
uniform vec3 deep_color : source_color = vec3(0.03, 0.11, 0.20);
uniform float clarity = 0.22;         // depth (world units) over which water turns opaque
uniform float foam_width = 0.035;
uniform float refraction = 0.012;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Odd rows shifted right, cells 1 unit wide and 0.75 apart vertically.
vec2 cell_at(vec2 p) {
	float best = 1e9;
	vec2 cell = vec2(0.0);
	float row0 = floor((p.y - 0.5) / 0.75 + 0.5);
	for (int k = -1; k <= 1; k++) {
		float row = row0 + float(k);
		float shift = mod(row, 2.0) == 1.0 || mod(row, 2.0) == -1.0 ? 0.5 : 0.0;
		float col = floor(p.x - 0.5 - shift + 0.5);
		vec2 center = vec2(col + 0.5 + shift, row * 0.75 + 0.5);
		float d = distance(p, center);
		if (d < best) { best = d; cell = vec2(col, row); }
	}
	return cell;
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

// Wave height: two layers of noise drifting in different directions.
float waves(vec2 p, float t) {
	float h = noise(p * 4.0 + vec2(t * 0.35, t * 0.22)) * 0.6;
	h += noise(p * 9.0 - vec2(t * 0.42, -t * 0.31)) * 0.3;
	h += noise(p * 21.0 + vec2(-t * 0.6, t * 0.5)) * 0.1;
	return h;
}

// Distance from the camera to whatever is behind the water at this pixel.
float scene_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 ndc = vec4(uv * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
#else
	vec4 ndc = vec4(uv * 2.0 - 1.0, d, 1.0);
#endif
	vec4 view = inv_proj * ndc;
	return -view.z / view.w;
}

void fragment() {
	vec2 cell = cell_at(world_pos.xz) - cell_origin;
	vec4 st = vec4(1.0, 0.0, 0.0, 1.0);
	bool inside = cell.x >= 0.0 && cell.y >= 0.0 && cell.x < cell_count.x && cell.y < cell_count.y;
	if (inside) {
		st = texelFetch(cell_state, ivec2(cell), 0);
	}

	float t = TIME;
	vec2 p = world_pos.xz;
	float e = 0.01;
	float h = waves(p, t);
	float hx = waves(p + vec2(e, 0.0), t) - h;
	float hz = waves(p + vec2(0.0, e), t) - h;
	vec3 n = normalize(vec3(-hx * 2.2, e * 6.0, -hz * 2.2));
	n = normalize(mix(vec3(0.0, 1.0, 0.0), n, 0.3));
	NORMAL = (VIEW_MATRIX * vec4(n, 0.0)).xyz;

	// How much water lies between the surface and the bottom.
	float surface = -VERTEX.z;
	float thickness = max(scene_depth(SCREEN_UV, INV_PROJECTION_MATRIX) - surface, 0.0);

	// Refract the bottom, but not things in front of the water.
	vec2 ref_uv = SCREEN_UV + n.xz * refraction * clamp(thickness / clarity, 0.0, 1.0);
	float ref_thickness = scene_depth(ref_uv, INV_PROJECTION_MATRIX) - surface;
	if (ref_thickness < 0.0) {
		ref_uv = SCREEN_UV;
		ref_thickness = thickness;
	}
	vec3 bottom = textureLod(screen_tex, ref_uv, 0.0).rgb;

	float murk = 1.0 - exp(-max(ref_thickness, 0.0) / clarity);
	vec3 water_col = mix(shallow_color, deep_color, smoothstep(0.0, 1.0, murk));
	vec3 c = mix(bottom * shallow_color * 2.2, water_col, clamp(murk * 1.15, 0.0, 1.0));

	// Foam where the water meets land, broken up and drifting.
	float foam_noise = noise(p * 26.0 + vec2(t * 0.5, -t * 0.3));
	float foam = 1.0 - smoothstep(0.0, foam_width * (0.6 + 0.8 * foam_noise), thickness);
	foam *= 0.55 + 0.45 * sin(t * 1.7 + thickness * 90.0);
	c = mix(c, vec3(0.85, 0.9, 0.92), clamp(foam, 0.0, 1.0) * 0.8);

	float pulse = 0.5 + 0.5 * sin(TIME * 3.0);
	c = mix(c, vec3(0.30, 0.65, 1.0), st.g * (0.2 + 0.1 * pulse));
	c = mix(c, vec3(1.0, 0.25, 0.2), st.b * (0.35 + 0.2 * pulse));
	c *= mix(0.35, 1.0, st.r);

	ALBEDO = c;
	ALPHA = 1.0;
	ROUGHNESS = mix(0.04, 0.6, foam);
	SPECULAR = 0.5;
}
