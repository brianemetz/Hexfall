shader_type spatial;

// Hex terrain. Vertex COLOR is the ground colour, UV.x goes 0 (hex center)
// to 1 (hex edge) for grid lines, UV.y is the surface type, UV2 is the
// cell's texel in cell_state.
// cell_state: R = visible (fog of war), G = move highlight, B = attack target.
// Surface types: 0 grass, 1 sand, 2 rock, 3 snow, 4 paved, 5 mud,
// 6 earth, 7 river bed, 8 asphalt.

uniform sampler2D cell_state : filter_nearest;
uniform float grid_strength = 0.55;
uniform vec3 territory_colors[8];
uniform float territory_strength = 1.0;
uniform float tile_variation = 0.10;   // per-hex tone change, so tiles read as tiles

// Photo textures (CC0, Poly Haven), one array layer per surface type.
// board_3d.gd turns use_photos on only when every texture loaded; until
// then the drawn (procedural) ground below is used.
uniform bool use_photos = false;
uniform sampler2DArray photo_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray photo_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray photo_rough : filter_linear_mipmap, repeat_enable;
uniform float photo_repeat[9];         // world units per texture repeat, per surface type
uniform float photo_tint = 0.5;        // how much the map's terrain colour tints the photo
uniform float photo_normal_strength = 1.0;

// Edge bleed: near a hex edge the ground blends into the neighbour's
// ground with an irregular, noisy border, so terrain types transition
// instead of meeting at a hard line. cell_info holds each cell's surface
// base colour (RGB, sRGB) and surface type + 1 in A (0 = water or no
// blending), written by board_3d.gd.
uniform sampler2D cell_info : filter_nearest;
uniform vec2 cell_origin;            // first cell (column, row) of the map
uniform vec2 cell_count;
uniform float bleed_start = 0.55;    // hex radius (0 centre, 1 edge) where blending begins
uniform float bleed_ragged = 0.8;    // how wavy the border is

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

// ---------- Photo textures ----------
// Triplanar projection: flat ground uses a top-down projection, slopes
// and the hex side walls blend in side projections so nothing stretches.
// Each layer is sampled twice at unrelated scales to hide repetition.

vec3 tri_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	return w / (w.x + w.y + w.z);
}

vec2 second_uv(vec2 uv) {
	// Rotated, scaled copy of the projection for the anti-tiling sample.
	return mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * 0.43 + vec2(0.37, 0.71);
}

// Godot needs each sampler argument to keep the same hints, so the
// albedo and roughness lookups share this macro instead of a function.
#define TRI_SAMPLE(TEX, layer, p, w, mix2) ( \
	(w.y > 0.01 ? w.y * mix(texture(TEX, vec3(p.xz, layer)), texture(TEX, vec3(second_uv(p.xz), layer)), mix2) : vec4(0.0)) + \
	(w.x > 0.01 ? w.x * texture(TEX, vec3(p.zy, layer)) : vec4(0.0)) + \
	(w.z > 0.01 ? w.z * texture(TEX, vec3(p.xy, layer)) : vec4(0.0)))

vec4 tri_albedo(float layer, vec3 p, vec3 w, float mix2) {
	return TRI_SAMPLE(photo_albedo, layer, p, w, mix2);
}

float tri_rough(float layer, vec3 p, vec3 w, float mix2) {
	return TRI_SAMPLE(photo_rough, layer, p, w, mix2).r;
}

// World-space normal from the photo normal maps (whiteout blend).
vec3 tri_normal(float layer, vec3 p, vec3 n, vec3 w, float mix2, float strength) {
	vec3 ty = mix(texture(photo_normal, vec3(p.xz, layer)).rgb, texture(photo_normal, vec3(second_uv(p.xz), layer)).rgb, mix2) * 2.0 - 1.0;
	vec3 tx = texture(photo_normal, vec3(p.zy, layer)).rgb * 2.0 - 1.0;
	vec3 tz = texture(photo_normal, vec3(p.xy, layer)).rgb * 2.0 - 1.0;
	ty.xy *= strength; tx.xy *= strength; tz.xy *= strength;
	// Texture v runs down the image while OpenGL-style green points up it.
	ty.y = -ty.y; tx.y = -tx.y; tz.y = -tz.y;
	tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
	ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
	tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
	return normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
}

// Offset hex grid: odd rows shifted right, cells 1 wide, rows 0.75 apart.
vec2 hex_center(vec2 cell) {
	float shift = abs(mod(cell.y, 2.0)) > 0.5 ? 0.5 : 0.0;
	return vec2(cell.x + 0.5 + shift, cell.y * 0.75 + 0.5);
}

vec2 hex_cell_at(vec2 p) {
	float best = 1e9;
	vec2 cell = vec2(0.0);
	float row0 = floor((p.y - 0.5) / 0.75 + 0.5);
	for (int k = -1; k <= 1; k++) {
		float row = row0 + float(k);
		float shift = abs(mod(row, 2.0)) > 0.5 ? 0.5 : 0.0;
		float col = floor(p.x - 0.5 - shift + 0.5);
		float d = distance(p, vec2(col + 0.5 + shift, row * 0.75 + 0.5));
		if (d < best) { best = d; cell = vec2(col, row); }
	}
	return cell;
}

void fragment() {
	vec4 st = texelFetch(cell_state, ivec2(cell_uv), 0);
	// Vertex colours are written as sRGB; light math needs linear.
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	vec2 p = world_pos.xz;
	float m = floor(mat + 0.5);

	// Large-scale variation so neighbouring hexes do not repeat.
	float macro = fbm(p * 0.35);
	float rough = 0.93;

	if (use_photos) {
		vec3 wn = normalize(world_normal);
		vec3 w = tri_weights(wn);
		float mix2 = 0.25 + 0.3 * fbm(p * 0.6 + 21.0);
		vec3 tp = world_pos / photo_repeat[int(m)];

		// The terrain colour from the map (per-hex tint, browner crests,
		// rock toward peaks) tints the photo relative to its own average.
		vec3 photo = tri_albedo(m, tp, w, mix2).rgb;
		vec3 mean = textureLod(photo_albedo, vec3(0.5, 0.5, m), 12.0).rgb;
		vec3 tint = clamp(c / max(mean, vec3(0.02)), vec3(0.35), vec3(2.5));
		vec3 col = photo * mix(vec3(1.0), tint, photo_tint);
		float r = tri_rough(m, tp, w, mix2);
		vec3 nrm = tri_normal(m, tp, wn, w, mix2, photo_normal_strength);

		// Edge bleed into the nearest neighbouring hex.
		vec2 own_rel = floor(cell_uv);
		vec4 own_info = texelFetch(cell_info, ivec2(own_rel), 0);
		float edge_t = smoothstep(bleed_start, 1.0, rim);
		float own_m = floor(own_info.a * 255.0 + 0.5) - 1.0;
		if (edge_t > 0.0 && own_m >= 0.0 && abs(own_m - m) < 0.5) {
			vec2 own_cell = own_rel + cell_origin;
			vec2 local = p - hex_center(own_cell);
			// Pointy-top neighbours: E/W at distance 1, the other four diagonal.
			vec2 dirs[6] = vec2[6](vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.5, 0.75), vec2(-0.5, 0.75), vec2(0.5, -0.75), vec2(-0.5, -0.75));
			vec2 best_dir = dirs[0];
			float best_dot = -1e9;
			for (int i = 0; i < 6; i++) {
				float d = dot(local, normalize(dirs[i]));
				if (d > best_dot) { best_dot = d; best_dir = dirs[i]; }
			}
			vec2 nb_cell = hex_cell_at(hex_center(own_cell) + best_dir);
			vec2 nb_rel = nb_cell - cell_origin;
			if (nb_rel.x >= 0.0 && nb_rel.y >= 0.0 && nb_rel.x < cell_count.x && nb_rel.y < cell_count.y) {
				vec4 nb_info = texelFetch(cell_info, ivec2(nb_rel), 0);
				float nm = floor(nb_info.a * 255.0 + 0.5) - 1.0;
				if (nm >= 0.0 && (nm != m || distance(nb_info.rgb, own_info.rgb) > 0.01)) {
					// Same weight from both sides at the edge (0.5), pushed
					// one way or the other by noise for a ragged border.
					float side = (own_cell.y * 4096.0 + own_cell.x) > (nb_cell.y * 4096.0 + nb_cell.x) ? 1.0 : -1.0;
					float ragged = (fbm(p * 7.0) - 0.5) * 2.0;
					float wb = clamp(edge_t * (0.5 + side * ragged * bleed_ragged * 0.5), 0.0, 1.0);
					if (wb > 0.002) {
						vec3 np = world_pos / photo_repeat[int(nm)];
						vec3 nphoto = tri_albedo(nm, np, w, mix2).rgb;
						vec3 nmean = textureLod(photo_albedo, vec3(0.5, 0.5, nm), 12.0).rgb;
						vec3 nbase = pow(nb_info.rgb, vec3(2.2));
						vec3 ntint = clamp(nbase / max(nmean, vec3(0.02)), vec3(0.35), vec3(2.5));
						col = mix(col, nphoto * mix(vec3(1.0), ntint, photo_tint), wb);
						r = mix(r, tri_rough(nm, np, w, mix2), wb);
						nrm = normalize(mix(nrm, tri_normal(nm, np, wn, w, mix2, photo_normal_strength), wb));
					}
				}
			}
		}

		// Snow caps and snow-covered slopes come from the vertex colour.
		float snow_layer = 3.0;
		float snowy = smoothstep(0.62, 0.78, dot(COLOR.rgb, vec3(0.333))) * step(m, 2.5) * step(1.5, m);
		if (snowy > 0.0) {
			vec3 sp = world_pos / photo_repeat[3];
			col = mix(col, tri_albedo(snow_layer, sp, w, mix2).rgb, snowy);
			r = mix(r, tri_rough(snow_layer, sp, w, mix2), snowy);
		}
		// Bare rock on steep snowfields.
		if (m > 2.5 && m < 3.5) {
			float steep = smoothstep(0.82, 0.6, wn.y);
			if (steep > 0.0) {
				vec3 rp = world_pos / photo_repeat[2];
				col = mix(col, tri_albedo(2.0, rp, w, mix2).rgb * 0.7, steep * 0.75);
			}
		}
		// Puddles in mud.
		if (m > 4.5 && m < 5.5) {
			float puddle = smoothstep(0.62, 0.7, fbm(p * 2.2 + 5.0));
			col = mix(col, col * 0.45, puddle);
			r = mix(r, 0.12, puddle);
		}

		c = col * (0.9 + 0.2 * macro);
		rough = r;
		NORMAL = normalize((VIEW_MATRIX * vec4(nrm, 0.0)).xyz);
		NORMAL_MAP = vec3(0.5, 0.5, 1.0);
	} else {
	c *= 0.84 + 0.32 * macro;

	float d = detail(p, m);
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
	}

	// Tiles: each hex gets its own slight tone, a lit bevel just inside
	// the edge and a dark groove on the edge, so the grid reads clearly
	// from any zoom without hiding the ground.
	c *= 1.0 - tile_variation * 0.5 + tile_variation * hash(floor(cell_uv * 4096.0));
	float bevel = smoothstep(0.80, 0.90, rim) * (1.0 - smoothstep(0.90, 0.93, rim));
	c *= 1.0 + 0.05 * bevel * grid_strength;
	float line = smoothstep(0.915, 0.975, rim);
	c = mix(c, c * 0.35, line * grid_strength);

	// Territory: a faint wash of the owner's color plus a colored band
	// just inside the hex edge.
	int owner = int(round(st.a * 255.0));
	if (owner < 8) {
		vec3 tc = territory_colors[owner];
		float band = smoothstep(0.84, 0.9, rim) * (1.0 - smoothstep(0.9, 0.915, rim));
		c = mix(c, tc * 0.8, 0.07 * territory_strength);
		c = mix(c, tc, band * 0.4 * territory_strength);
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
