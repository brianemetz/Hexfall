shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled;

// Health bar that always faces the camera.
uniform float ratio = 1.0;
uniform vec4 fill_color : source_color = vec4(0.35, 0.85, 0.35, 1.0);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 uv = UV;
	float border = step(uv.x, 0.03) + step(0.97, uv.x) + step(uv.y, 0.12) + step(0.88, uv.y);
	vec3 c = uv.x < ratio ? fill_color.rgb : vec3(0.12, 0.12, 0.12);
	ALBEDO = border > 0.0 ? vec3(0.02) : c;
}
