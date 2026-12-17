extends Node3D

# 3D map camera. Looks down at `focus` (a point in 2D map pixels, the same
# space units and hexes use) from an angle.
#
#   WASD / arrow keys ...... pan            mouse at screen edge ... pan
#   middle mouse drag ...... pan            mouse wheel ............ zoom
#   Q / E .................. rotate 45°     R / F .................. tilt
#   Home ................... reset view

const PX = 1.0 / 64.0

@export var pan_speed = 9.0          # map units per second at default zoom
@export var edge_margin = 12
@export var min_distance = 5.0
@export var max_distance = 26.0

var focus = Vector2.ZERO             # look-at point, 2D map pixels
var map_rect = Rect2()               # 2D map pixels
var board                            # Board3D, for ground heights

var yaw = 0.0
var target_yaw = 0.0
var pitch = 52.0
var target_pitch = 52.0
var distance = 11.0
var target_distance = 11.0
var focus_height = 0.0

var camera: Camera3D
var dragging = false


func _ready():
	camera = Camera3D.new()
	camera.fov = 40.0
	camera.near = 0.1
	camera.far = 200.0
	add_child(camera)
	camera.make_current()
	update_transform()


func setup_for_map(tilemap: TileMapLayer, the_board = null, margin := 64.0):
	board = the_board
	var used = tilemap.get_used_rect()
	var top_left = tilemap.map_to_local(used.position)
	var bottom_right = tilemap.map_to_local(used.end - Vector2i.ONE)
	map_rect = Rect2(top_left, bottom_right - top_left).grow(margin)
	focus = map_rect.get_center()
	update_transform()


func center_on(map_pos: Vector2):
	focus = map_pos
	clamp_to_map()


func clamp_to_map():
	if map_rect.size == Vector2.ZERO:
		return
	focus.x = clamp(focus.x, map_rect.position.x, map_rect.end.x)
	focus.y = clamp(focus.y, map_rect.position.y, map_rect.end.y)


func _process(delta):
	var direction = Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		direction.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		direction.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		direction.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		direction.y += 1

	if DisplayServer.window_is_focused() and not dragging:
		var mouse = get_viewport().get_mouse_position()
		var size = get_viewport().get_visible_rect().size
		if size.x > 0 and mouse.x >= 0 and mouse.y >= 0 and mouse.x <= size.x and mouse.y <= size.y:
			if mouse.x < edge_margin:
				direction.x -= 1
			elif mouse.x > size.x - edge_margin:
				direction.x += 1
			if mouse.y < edge_margin:
				direction.y -= 1
			elif mouse.y > size.y - edge_margin:
				direction.y += 1

	if direction != Vector2.ZERO:
		var speed = pan_speed * (distance / 11.0) / PX
		focus += direction.normalized().rotated(-deg_to_rad(yaw)) * speed * delta
		clamp_to_map()

	var t = min(1.0, delta * 8.0)
	yaw = lerp(yaw, target_yaw, t)
	pitch = lerp(pitch, target_pitch, t)
	distance = lerp(distance, target_distance, t)
	var ground = board.get_height_at_2d(focus) if board else 0.0
	focus_height = lerp(focus_height, max(ground, 0.0), t)
	update_transform()


func _unhandled_input(event):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			target_distance = clamp(target_distance / 1.12, min_distance, max_distance)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			target_distance = clamp(target_distance * 1.12, min_distance, max_distance)
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			dragging = event.pressed
	elif event is InputEventMouseMotion and dragging:
		var scale = distance / 11.0 * 0.9 / PX / 60.0
		focus -= event.relative.rotated(-deg_to_rad(yaw)) * scale
		clamp_to_map()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_Q: target_yaw -= 45.0
			KEY_E: target_yaw += 45.0
			KEY_R: target_pitch = clamp(target_pitch + 8.0, 30.0, 80.0)
			KEY_F: target_pitch = clamp(target_pitch - 8.0, 30.0, 80.0)
			KEY_HOME:
				target_yaw = 0.0
				target_pitch = 52.0
				target_distance = 11.0


func update_transform():
	if camera == null:
		return
	var target = Vector3(focus.x * PX, focus_height, focus.y * PX)
	var offset = Vector3(0, 0, distance)
	offset = offset.rotated(Vector3.RIGHT, -deg_to_rad(pitch))
	offset = offset.rotated(Vector3.UP, -deg_to_rad(yaw))
	camera.position = target + offset
	camera.look_at(target, Vector3.UP)


# The hex under the mouse (Vector2i), or null if the mouse is off the map.
func get_mouse_cell(tilemap: TileMapLayer):
	var mouse = get_viewport().get_mouse_position()
	var origin = camera.project_ray_origin(mouse)
	var dir = camera.project_ray_normal(mouse)
	if dir.y > -0.001:
		return null
	var height = 0.0
	var cell = Vector2i.ZERO
	for i in 3:
		var t = (height - origin.y) / dir.y
		var hit = origin + dir * t
		cell = tilemap.local_to_map(Vector2(hit.x, hit.z) / PX)
		var new_height = board.get_stand_height(cell) if board else 0.0
		if abs(new_height - height) < 0.01:
			break
		height = new_height
	return cell


func screen_position(point: Vector3) -> Vector2:
	return camera.unproject_position(point)
