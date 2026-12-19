extends Control

# Numbers that pop up over the map and drift away: damage dealt ("-34"),
# misses, hits out of shots, kills, splash damage, repairs and
# promotions. Results of an attack wait until the battle close-up has
# finished, so they appear when the map is back on screen.
# The HUD creates it (see hud.gd); WorldMap also calls pop() directly.

const RISE = 46.0          # pixels a number drifts up
const LIFE = 1.6           # seconds on screen
const DAMAGE = Color(1.0, 0.42, 0.32)
const MISS = Color(0.72, 0.76, 0.8)
const KILL = Color(1.0, 0.78, 0.3)
const HEAL = Color(0.45, 0.9, 0.5)

var world = null
var floaters = []          # { label, cell, offset, age, delay }
var pending = []           # combat results waiting for the close-up to end
var wait_frames = 0
var queued_pops = []       # pops that belong after the combat results


func setup(world_map):
	world = world_map
	world.combat_happened.connect(_on_combat)


func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


# Show `text` over a hex. delay: seconds before it appears.
func pop(cell: Vector2i, text: String, color: Color, font_size := 20, delay := 0.0, offset := Vector2.ZERO):
	var label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("outline_size", 6 if font_size >= 16 else 4)
	if font_size >= 20:
		label.add_theme_font_override("font", UIStyle.HEADER_FONT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.visible = false
	add_child(label)
	floaters.append({ "label": label, "cell": cell, "offset": offset, "age": -delay })


# Like pop(), but if an attack result is still waiting for the close-up,
# show this after it (promotions, for example).
func pop_later(cell: Vector2i, text: String, color: Color, font_size := 18, delay := 0.0):
	if pending.is_empty():
		pop(cell, text, color, font_size, delay)
	else:
		queued_pops.append([cell, text, color, font_size, delay])


# Remember the cells now: the units may be destroyed right after.
func _on_combat(info: Dictionary):
	var entry = info.duplicate()
	entry["attacker_cell"] = info["attacker"].hex_position if is_instance_valid(info.get("attacker")) else Vector2i.ZERO
	entry["defender_cell"] = info["defender"].hex_position if is_instance_valid(info.get("defender")) else Vector2i.ZERO
	pending.append(entry)
	wait_frames = 2   # the close-up starts after this signal; give it a frame


func _process(delta):
	if not pending.is_empty():
		if wait_frames > 0:
			wait_frames -= 1
		elif world.combat_scene == null or not world.combat_scene.playing:
			for entry in pending:
				show_combat(entry)
			pending.clear()
			for q in queued_pops:
				pop(q[0], q[1], q[2], q[3], q[4] + 1.1, Vector2(0, -40))
			queued_pops.clear()

	var i = 0
	while i < floaters.size():
		var f = floaters[i]
		f["age"] += delta
		var label: Label = f["label"]
		if f["age"] >= LIFE:
			label.queue_free()
			floaters.remove_at(i)
			continue
		i += 1
		if f["age"] < 0.0:
			continue
		var t = f["age"] / LIFE
		label.visible = true
		label.reset_size()
		var at = screen_pos(f["cell"]) + f["offset"] + Vector2(0, -RISE * ease(t, 0.5))
		label.position = at - label.size * 0.5
		label.modulate.a = 1.0 if t < 0.65 else 1.0 - (t - 0.65) / 0.35
		label.scale = Vector2.ONE * (1.0 + 0.25 * max(0.0, 1.0 - t * 8.0))
		label.pivot_offset = label.size * 0.5


func show_combat(e: Dictionary):
	var a_cell: Vector2i = e["attacker_cell"]
	var d_cell: Vector2i = e["defender_cell"]
	if not world.can_hear_cells([a_cell, d_cell]):
		return
	var shots = int(e.get("shots", 0))
	var hits = int(e.get("hits", -1))
	var dealt = int(e["defender_hp_before"]) - int(e["defender_hp_after"])
	if hits == 0 or dealt <= 0:
		pop(d_cell, "MISS", MISS, 20)
	else:
		pop(d_cell, "-" + str(dealt), DAMAGE, 26)
	if shots > 0 and hits >= 0:
		pop(d_cell, str(hits) + "/" + str(shots) + " HITS", MISS, 12, 0.05, Vector2(0, 22))
	if int(e["defender_hp_after"]) <= 0:
		pop(d_cell, "DESTROYED", KILL, 18, 0.45, Vector2(0, -20))

	for s in e.get("splash", []):
		pop(s["cell"], "-" + str(s["damage"]), DAMAGE.lerp(KILL, 0.3), 18, 0.2)

	if int(e.get("reply_weapon", -1)) >= 0:
		var taken = int(e["attacker_hp_before"]) - int(e["attacker_hp_after"])
		pop(a_cell, ("-" + str(taken)) if taken > 0 else "MISS", DAMAGE if taken > 0 else MISS, 22, 0.55)
		if int(e.get("counter_shots", 0)) > 0:
			pop(a_cell, str(e.get("counter_hits", 0)) + "/" + str(e["counter_shots"]) + " HITS", MISS, 12, 0.6, Vector2(0, 22))
		if int(e["attacker_hp_after"]) <= 0:
			pop(a_cell, "DESTROYED", KILL, 18, 1.0, Vector2(0, -20))


# Where a hex is on screen (2D map or 3D board).
func screen_pos(cell: Vector2i) -> Vector2:
	var local = world.tilemap.map_to_local(cell)
	if world.use_3d and world.board != null:
		var board = world.board
		return world.camera.screen_position(board.to_3d(local, board.get_stand_height(cell) + 0.45))
	return world.get_viewport().get_canvas_transform() * world.tilemap.to_global(local)
