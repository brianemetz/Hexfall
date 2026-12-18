shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

// Animated water plane. Looks up the hex under each pixel so fog of war
// and move highlights also show on water.

uniform sampler2D cell_state : filter_nearest;
uniform vec2 cell_origin;      // first cell (column, row) of cell_state
uniform vec2 cell_count;       // cell_state size in cells
uniform vec3 shallow_color : source_color = vec3(0.12, 0.30, 0.38);
uniform vec3 deep_color : source_color = vec3(0.05, 0.12, 0.21);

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

void fragment() {
	vec2 cell = cell_at(world_pos.xz) - cell_origin;
	vec4 st = vec4(1.0, 0.0, 0.0, 1.0);
	bool inside = cell.x >= 0.0 && cell.y >= 0.0 && cell.x < cell_count.x && cell.y < cell_count.y;
	if (inside) {
		st = texelFetch(cell_state, ivec2(cell), 0);
	}

	float t = TIME;
	vec2 p = world_pos.xz;
	float w1 = sin(p.x * 3.1 + t * 1.3) * cos(p.y * 2.7 - t * 1.1);
	float w2 = sin(p.x * 7.3 - p.y * 5.9 + t * 2.1);
	float w3 = sin(p.x * 13.0 + p.y * 11.0 - t * 2.9);
	vec3 n = normalize(vec3(w1 * 0.16 + w2 * 0.07 + w3 * 0.03, 1.0, w2 * 0.12 + w3 * 0.04 - w1 * 0.05));
	NORMAL = (VIEW_MATRIX * vec4(n, 0.0)).xyz;

	vec3 c = inside ? shallow_color : deep_color;
	float pulse = 0.5 + 0.5 * sin(TIME * 3.0);
	c = mix(c, vec3(0.30, 0.65, 1.0), st.g * (0.2 + 0.1 * pulse));
	c = mix(c, vec3(1.0, 0.25, 0.2), st.b * (0.35 + 0.2 * pulse));
	c *= mix(0.35, 1.0, st.r);

	ALBEDO = c;
	// A little self-light so water does not go black under the dark sky.
	EMISSION = c * 0.22;
	ALPHA = 0.78;
	ROUGHNESS = 0.08;
	SPECULAR = 0.7;
}
