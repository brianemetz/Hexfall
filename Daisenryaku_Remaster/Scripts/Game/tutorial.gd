extends PanelContainer
# Tutorial coach: shows one lesson at a time from the scenario's
# "tutorial" list and moves on when the player has done what it asks
# (see tools/tutorial_map.py for the goals). Added by WorldMap when the
# scenario has a "tutorial" key.

const BG = Color(0.06, 0.09, 0.12, 0.95)
const BORDER = Color(0.91, 0.72, 0.29)
const TEXT = Color(0.87, 0.9, 0.93)
const TEXT_DIM = Color(0.55, 0.6, 0.65)

var world = null
var steps: Array = []
var index = -1
var player = ""
var waiting_next = false

# Snapshot taken when a step starts, to notice what changed.
var start_positions = {}
var start_turn = 0
var start_count = 0
var start_owned = 0
var attacked = false
var done_timer = 0.0

var title_label: Label
var text_label: Label
var step_label: Label
var next_button: Button


func setup(world_map, tutorial_steps: Array):
	world = world_map
	steps = tutorial_steps
	player = world.nations[0]
	world.combat_happened.connect(_on_combat)


func _ready():
	var box = StyleBoxFlat.new()
	box.bg_color = BG
	box.border_color = BORDER
	box.set_border_width_all(2)
	box.set_corner_radius_all(0)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 10
	box.content_margin_bottom = 12
	add_theme_stylebox_override("panel", box)
	custom_minimum_size = Vector2(470, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	add_child(column)

	var head = HBoxContainer.new()
	column.add_child(head)
	title_label = make_label("", 17, BORDER)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_label)
	step_label = make_label("", 12, TEXT_DIM)
	head.add_child(step_label)

	text_label = make_label("", 14, TEXT)
	text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_label.custom_minimum_size = Vector2(438, 0)
	column.add_child(text_label)

	var buttons = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 8)
	column.add_child(buttons)
	var skip = Button.new()
	skip.text = "Hide tutorial"
	skip.focus_mode = Control.FOCUS_NONE
	skip.pressed.connect(func(): visible = false)
	buttons.add_child(skip)
	next_button = Button.new()
	next_button.text = "Next"
	next_button.focus_mode = Control.FOCUS_NONE
	next_button.pressed.connect(advance)
	buttons.add_child(next_button)

	advance()


func make_label(text: String, size: int, color: Color) -> Label:
	var label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func advance():
	index += 1
	if index >= steps.size():
		queue_free()
		return
	var step = steps[index]
	title_label.text = str(step.get("title", "")).to_upper()
	text_label.text = str(step.get("text", ""))
	step_label.text = str(index + 1) + " / " + str(steps.size())
	var goal = str(step.get("goal", "next"))
	waiting_next = goal == "next"
	next_button.visible = waiting_next
	next_button.text = "Finish" if index == steps.size() - 1 else "Next"
	done_timer = 0.0
	snapshot()
	reset_size()


func snapshot():
	start_positions = {}
	start_count = 0
	for u in my_units():
		start_positions[u] = u.hex_position
		start_count += 1
	start_turn = world.turn_number
	start_owned = owned_properties()
	attacked = false


func my_units() -> Array:
	return world.get_units().filter(func(u): return u.nation == player)


func owned_properties() -> int:
	return world.properties.values().filter(func(p): return p.nation == player).size()


func _on_combat(info: Dictionary):
	if info.get("attacker_nation", "") == player:
		attacked = true


func goal_met(goal: String) -> bool:
	match goal:
		"select":
			var unit = world.get_selected_unit()
			return unit != null and unit.nation == player
		"move":
			for u in start_positions.keys():
				if is_instance_valid(u) and u.hex_position != start_positions[u]:
					return true
			return false
		"attack":
			return attacked
		"dig_in":
			return my_units().any(func(u): return u.fortified)
		"capture":
			return owned_properties() > start_owned or world.properties.values().any(func(p): return p.capturing_nation == player)
		"takeoff":
			return my_units().any(func(u): return u.is_flying() and u.altitude > 0)
		"end_turn":
			return world.turn_number > start_turn
		"build":
			return my_units().filter(func(u): return not start_positions.has(u)).size() > 0
	return false


func _process(delta):
	# Top centre, under the top bar.
	position = Vector2((get_viewport_rect().size.x - size.x) / 2.0, 64)
	if world == null or index < 0 or index >= steps.size() or waiting_next:
		return
	if done_timer > 0.0:
		done_timer -= delta
		if done_timer <= 0.0:
			advance()
		return
	if goal_met(str(steps[index].get("goal", ""))):
		title_label.text = "DONE  -  " + title_label.text
		done_timer = 1.2
