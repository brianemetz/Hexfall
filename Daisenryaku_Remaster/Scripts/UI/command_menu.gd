extends Control

# Radial command menu that opens around the selected unit.
# WorldMap calls open_for(unit, commands) and listens to command_chosen.
#
# commands is an Array of { "id": String, "label": String,
#                           "enabled": bool, "hint": String }

signal command_chosen(command_id)

# Compact layout: two columns of small buttons either side of the unit,
# so nothing overlaps however many commands there are.
const BUTTON_W = 70.0
const BUTTON_H = 22.0
const GAP = 3.0
const SIDE_OFFSET = 34.0      # from the unit's center to the inner button edge
var column_height = 0.0

const BG = UIStyle.BG
const BORDER = UIStyle.BORDER
const ACCENT = UIStyle.ACCENT
const TEXT = UIStyle.TEXT
const TEXT_DIM = Color(0.42, 0.46, 0.5)

var target_unit = null
var buttons = []
var ap_label: Label
var ammo_panel: PanelContainer
var ammo_label: Label


func _ready():
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

	ap_label = Label.new()
	ap_label.add_theme_font_size_override("font_size", 12)
	ap_label.add_theme_color_override("font_color", ACCENT)
	ap_label.add_theme_color_override("font_outline_color", Color.BLACK)
	ap_label.add_theme_constant_override("outline_size", 4)
	ap_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ap_label.size = Vector2(80, 20)
	ap_label.position = Vector2(-40, 20)
	ap_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ap_label)

	# Ammo left per weapon, under the ring.
	ammo_panel = PanelContainer.new()
	var box = StyleBoxFlat.new()
	box.bg_color = BG
	box.border_color = BORDER
	box.set_border_width_all(1)
	box.set_corner_radius_all(0)
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 3
	box.content_margin_bottom = 4
	ammo_panel.add_theme_stylebox_override("panel", box)
	ammo_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ammo_panel)
	ammo_label = Label.new()
	ammo_label.add_theme_font_size_override("font_size", 11)
	ammo_label.add_theme_color_override("font_color", TEXT)
	ammo_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ammo_panel.add_child(ammo_label)


# Set by the 3D view: returns where a unit is on screen.
var screen_position_of: Callable


func open_for(unit, commands: Array):
	close()
	target_unit = unit
	visible = true

	ap_label.text = "AP " + str(unit.action_points) + " / " + str(unit.max_action_points)
	if unit.has_method("is_flying") and unit.is_flying():
		ap_label.text += "  ·  " + unit.get_altitude_name()
	commands = commands.filter(func(c): return not c.get("hidden", false))

	var count = commands.size()
	var per_side = int(ceil(count / 2.0))
	column_height = per_side * BUTTON_H + max(0, per_side - 1) * GAP
	for i in count:
		var command = commands[i]
		# First half on the left, the rest on the right, top to bottom.
		var left = i < per_side
		var row = i if left else i - per_side
		var x = -SIDE_OFFSET - BUTTON_W if left else SIDE_OFFSET
		var y = -column_height / 2.0 + row * (BUTTON_H + GAP)

		var button = make_button(command)
		button.position = Vector2(x, y)
		add_child(button)
		buttons.append(button)

		# Slide-in animation.
		button.position.x += -8.0 if left else 8.0
		button.modulate.a = 0.0
		var tween = create_tween().set_parallel()
		tween.tween_property(button, "position:x", x, 0.1).set_delay(row * 0.015)
		tween.tween_property(button, "modulate:a", 1.0, 0.1).set_delay(row * 0.015)

	show_ammo(unit)
	follow_unit()


# One line per weapon: name and rounds left, for example "Main gun  7/7".
func show_ammo(unit):
	var lines = []
	if unit.has_method("get_weapon_count"):
		for w in unit.get_weapon_count():
			var top = unit.get_weapon_max_ammo(w)
			if top <= 0:
				continue
			var left = unit.get_weapon_ammo(w)
			var name = unit.get_weapon_name(w)
			if name.length() > 26:
				name = name.substr(0, 25) + "."
			lines.append(name + "   " + str(left) + "/" + str(top) + ("  EMPTY" if left == 0 else ""))
	ammo_panel.visible = not lines.is_empty()
	ammo_label.text = "\n".join(lines)
	ammo_panel.reset_size()
	ammo_panel.position = Vector2(-ammo_panel.size.x / 2.0, max(column_height / 2.0, 34.0) + 6.0)


func close():
	for button in buttons:
		button.queue_free()
	buttons.clear()
	target_unit = null
	visible = false


func is_open() -> bool:
	return visible


# Keep the menu centered on the unit while the camera scrolls or zooms.
func _process(_delta):
	if visible:
		follow_unit()
		if ammo_panel.visible:
			ammo_panel.position.x = -ammo_panel.size.x / 2.0


func follow_unit():
	if target_unit == null or not is_instance_valid(target_unit):
		close()
		return
	if screen_position_of.is_valid():
		position = screen_position_of.call(target_unit)
	else:
		position = get_viewport().get_canvas_transform() * target_unit.global_position


func make_button(command: Dictionary) -> Button:
	var button = Button.new()
	button.text = command["label"]
	button.custom_minimum_size = Vector2(BUTTON_W, BUTTON_H)
	button.size = Vector2(BUTTON_W, BUTTON_H)
	button.clip_text = true
	button.focus_mode = Control.FOCUS_NONE
	button.disabled = not command["enabled"]
	button.tooltip_text = command.get("hint", "")
	button.add_theme_font_size_override("font_size", 11)
	button.add_theme_color_override("font_color", TEXT)
	button.add_theme_color_override("font_hover_color", Color.BLACK)
	button.add_theme_color_override("font_pressed_color", Color.BLACK)
	button.add_theme_color_override("font_disabled_color", TEXT_DIM)
	button.add_theme_stylebox_override("normal", circle(BG, BORDER.lightened(0.2)))
	button.add_theme_stylebox_override("hover", circle(ACCENT, ACCENT.lightened(0.3)))
	button.add_theme_stylebox_override("pressed", circle(ACCENT.darkened(0.2), ACCENT))
	button.add_theme_stylebox_override("disabled", circle(Color(0.05, 0.056, 0.062, 0.8), BORDER))
	var command_id = command["id"]
	button.pressed.connect(func(): command_chosen.emit(command_id))
	return button


func circle(bg: Color, border: Color) -> StyleBoxFlat:
	var box = StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(0)
	return box
