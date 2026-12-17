extends Camera2D

# Map camera.
#   WASD / arrow keys ...... scroll
#   mouse at screen edge ... scroll
#   middle mouse drag ...... pan
#   mouse wheel ............ zoom in / out (toward the mouse)

@export var scroll_speed = 700.0
@export var edge_margin = 12
@export var edge_scroll_enabled = true
@export var min_zoom = 0.5
@export var max_zoom = 2.5
@export var zoom_step = 1.15

var map_rect = Rect2()     # world-space area the camera may show
var dragging = false


# Call once with the TileMapLayer so the camera knows the map bounds.
func setup_for_map(tilemap: TileMapLayer, margin := 96.0):
	var used = tilemap.get_used_rect()
	var top_left = tilemap.to_global(tilemap.map_to_local(used.position))
	var bottom_right = tilemap.to_global(tilemap.map_to_local(used.end - Vector2i.ONE))
	map_rect = Rect2(top_left, bottom_right - top_left).grow(margin)
	position = map_rect.get_center()
	clamp_to_map()


func center_on(world_pos: Vector2):
	position = world_pos
	clamp_to_map()


func _process(delta):
	var direction = Vector2.ZERO

	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		direction.x -= 1
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		direction.x += 1
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		direction.y -= 1
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		direction.y += 1

	if edge_scroll_enabled and not dragging and get_window().has_focus():
		var mouse = get_viewport().get_mouse_position()
		var size = get_viewport_rect().size
		var inside = Rect2(Vector2.ZERO, size).has_point(mouse)
		if inside:
			if mouse.x < edge_margin:
				direction.x -= 1
			elif mouse.x > size.x - edge_margin:
				direction.x += 1
			if mouse.y < edge_margin:
				direction.y -= 1
			elif mouse.y > size.y - edge_margin:
				direction.y += 1

	if direction != Vector2.ZERO:
		position += direction.normalized() * scroll_speed * delta / zoom.x
		clamp_to_map()


func _unhandled_input(event):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_at_mouse(zoom_step)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at_mouse(1.0 / zoom_step)

	elif event is InputEventMouseMotion and dragging:
		position -= event.relative / zoom.x
		clamp_to_map()


func zoom_at_mouse(factor):
	var before = get_global_mouse_position()
	var new_zoom = clamp(zoom.x * factor, min_zoom, max_zoom)
	zoom = Vector2(new_zoom, new_zoom)
	# Keep the point under the mouse in place while zooming.
	position += before - get_global_mouse_position()
	clamp_to_map()


func clamp_to_map():
	if map_rect.size == Vector2.ZERO:
		return

	var half_view = get_viewport_rect().size / zoom / 2.0

	# If the map is smaller than the screen, keep it centered.
	if map_rect.size.x <= half_view.x * 2.0:
		position.x = map_rect.get_center().x
	else:
		position.x = clamp(position.x, map_rect.position.x + half_view.x, map_rect.end.x - half_view.x)

	if map_rect.size.y <= half_view.y * 2.0:
		position.y = map_rect.get_center().y
	else:
		position.y = clamp(position.y, map_rect.position.y + half_view.y, map_rect.end.y - half_view.y)
