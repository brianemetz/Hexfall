extends Control

# Heads-up display, built entirely in code so world_map.tscn does not
# need editing. WorldMap creates it and calls the show_/set_ functions.
#
#   top bar ........ turn number, side to move, funds, control hints
#   right panel .... selected unit card and terrain card (hovered hex)
#   bottom left .... battle log
#   bottom right ... End Turn button
#   center ......... turn-change banner


const BG = UIStyle.BG
const BG_LIGHT = UIStyle.BG_LIGHT
const BORDER = UIStyle.BORDER
const ACCENT = UIStyle.ACCENT
const TEXT = UIStyle.TEXT
const TEXT_DIM = UIStyle.TEXT_DIM

const PANEL_WIDTH = 270

signal menu_pressed
const LOG_LINES = 7

var turn_value: Label
var side_flag: TextureRect
var side_chip: PanelContainer
var side_value: Label
var funds_value: Label
var weather_value: Label

var unit_header: PanelContainer
var unit_name_label: Label
var unit_icon: TextureRect
var unit_picture: TextureRect
var hp_bar: ProgressBar
var hp_label: Label
var unit_stats: GridContainer
var unit_status: Label
var unit_empty: Label
var unit_body: VBoxContainer

var terrain_name_label: Label
var terrain_details: Label

var log_box: VBoxContainer
var banner: PanelContainer
var banner_label: Label
var end_turn_button: Button


func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	build_top_bar()
	build_side_panel()
	build_log()
	build_banner()
	build_radio()


# Move the existing End Turn button (and its signal) into the HUD.
func adopt_end_turn_button(button: Button):
	end_turn_button = button
	button.get_parent().remove_child(button)
	add_child(button)
	button.text = "END TURN"
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(PANEL_WIDTH, 52)
	button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	button.offset_left = -PANEL_WIDTH - 12
	button.offset_top = -64
	button.offset_right = -12
	button.offset_bottom = -12
	button.add_theme_font_size_override("font_size", 20)
	button.add_theme_color_override("font_color", Color(0.1, 0.08, 0.02))
	button.add_theme_color_override("font_hover_color", Color.BLACK)
	button.add_theme_color_override("font_disabled_color", TEXT_DIM)
	button.add_theme_stylebox_override("normal", make_box(ACCENT, ACCENT.darkened(0.4), 2, 4))
	button.add_theme_stylebox_override("hover", make_box(ACCENT.lightened(0.15), ACCENT, 2, 4))
	button.add_theme_stylebox_override("pressed", make_box(ACCENT.darkened(0.2), ACCENT.darkened(0.5), 2, 4))
	button.add_theme_stylebox_override("disabled", make_box(BG_LIGHT, BORDER, 2, 4))


# ------------------------------------------------------------
# BATTLE INFO
# ------------------------------------------------------------
# The attack forecast / unit intel panel by the mouse and the floating
# numbers over the map (Scripts/UI/combat_forecast.gd, battle_numbers.gd).

const FORECAST_SCRIPT = preload("res://Scripts/UI/combat_forecast.gd")
const NUMBERS_SCRIPT = preload("res://Scripts/UI/battle_numbers.gd")
var forecast
var battle_numbers


func setup_battle_info(world):
	battle_numbers = NUMBERS_SCRIPT.new()
	battle_numbers.name = "BattleNumbers"
	add_child(battle_numbers)
	battle_numbers.setup(world)
	forecast = FORECAST_SCRIPT.new()
	forecast.name = "CombatForecast"
	add_child(forecast)
	forecast.setup(world)


# A number or word floating up from a hex (after any battle close-up).
func pop_number(cell: Vector2i, text: String, color: Color, font_size := 18, delay := 0.0):
	if battle_numbers:
		battle_numbers.pop_later(cell, text, color, font_size, delay)


func find_world():
	var node = get_parent()
	while node and not node.has_method("rank_of"):
		node = node.get_parent()
	return node


# ------------------------------------------------------------
# PUBLIC
# ------------------------------------------------------------

func set_turn(turn_number: int, side: String, funds: int):
	turn_value.text = str(turn_number)
	side_value.text = Nations.get_display_name(side).to_upper()
	if side_flag:
		side_flag.texture = Nations.get_flag(side)
	side_chip.add_theme_stylebox_override("panel", make_box(nation_color(side), nation_color(side).lightened(0.3), 1, 3, 10, 2))
	funds_value.text = "$ " + format_number(funds)


func set_weather(weather_name: String, effects: String):
	if weather_value == null:
		return
	weather_value.text = weather_name.to_upper()
	weather_value.tooltip_text = weather_name + (": " + effects if effects != "" else ": no effect")


func show_unit(unit):
	unit_empty.visible = false
	unit_body.visible = true

	var color = nation_color(unit.nation)
	unit_header.add_theme_stylebox_override("panel", make_box(color.darkened(0.35), color, 1, 3, 8, 4))
	unit_name_label.text = unit.unit_name + "   ·   " + unit.nation
	if UnitCatalog.has_type(unit.unit_name):
		var unit_class = UnitCatalog.get_data(unit.unit_name).get("class", "")
		if unit_class != "":
			unit_name_label.text += "\n" + unit_class.to_upper()

	unit_icon.texture = unit.get_node("Sprite2D").texture
	var picture = UnitCatalog.get_portrait(unit.unit_name)
	unit_picture.texture = picture
	unit_picture.get_parent().visible = picture != null

	var max_hp = unit.get("max_hp") if unit.get("max_hp") != null else 100
	hp_bar.max_value = max_hp
	hp_bar.value = max(unit.hp, 0)
	var ratio = float(unit.hp) / float(max_hp)
	var bar_color = Color(0.35, 0.8, 0.35) if ratio > 0.5 else (Color(0.95, 0.75, 0.2) if ratio > 0.25 else Color(0.9, 0.25, 0.2))
	hp_bar.add_theme_stylebox_override("fill", make_box(bar_color, bar_color, 0, 2))
	hp_label.text = "HP  " + str(max(unit.hp, 0)) + " / " + str(max_hp)

	var range_text = str(unit.attack_range)
	if unit.get("min_range") != null and unit.min_range != unit.max_range:
		range_text = str(unit.min_range) + "-" + str(unit.max_range)

	var wm = find_world()
	var move_text = str(unit.movement)
	if wm and unit.has_method("is_flying"):
		var slow = wm.weather_move_penalty(unit)
		if slow > 0:
			move_text = str(max(unit.movement - slow, 1)) + " (-" + str(slow) + " wx)"
	var stats = [
		["UNITS", str(unit.get_strength()) + "/" + str(unit.max_strength) if unit.get("max_strength") != null and unit.max_strength > 0 else "1 SHIP"],
		["DEF", str(unit.defense)],
		["MOV", move_text],
		["RNG", range_text],
	]
	if unit.get("attack_vs") != null and not unit.attack_vs.is_empty():
		stats.append(["TYPE", str(unit.target_class).to_upper()])
		for target in ["soft", "hard", "air", "naval", "sub"]:
			stats.append(["vs " + target.to_upper(), str(unit.attack_vs.get(target, 0))])
	else:
		stats.insert(0, ["ATK", str(unit.attack)])
	if unit.has_method("is_flying") and (unit.is_flying() or unit.is_submarine):
		stats.append(["ALT" if unit.is_flying() else "DEPTH", unit.get_altitude_name()])
	if unit.get("cargo") != null and unit.cargo_capacity() > 0:
		stats.append(["CARGO", str(unit.cargo.size()) + "/" + str(unit.cargo_capacity())])
	if unit.get("xp") != null:
		var world_map = get_parent()
		while world_map and not world_map.has_method("rank_of"):
			world_map = world_map.get_parent()
		if world_map:
			var rank = world_map.rank_of(unit)
			stats.append(["RANK", world_map.RANKS[rank]["name"].to_upper() + " " + world_map.RANKS[rank]["stars"]])
			if rank + 1 < world_map.RANKS.size():
				stats.append(["XP", str(unit.xp) + "/" + str(world_map.RANKS[rank + 1]["xp"])])
			else:
				stats.append(["XP", str(unit.xp) + " MAX"])
	if unit.get("fuel") != null:
		stats.append(["FUEL", str(unit.fuel) + "/" + str(unit.max_fuel)])
		if unit.get("fuel_per_turn") != null and int(unit.fuel_per_turn) > 0:
			stats.append(["BURN", "-" + str(unit.fuel_per_turn) + "/turn"])

	# Weapons line under the stat grid.
	var weapon_info = unit_stats.get_parent().get_node_or_null("WeaponInfo")
	if weapon_info == null:
		weapon_info = make_label("", 11, TEXT_DIM)
		weapon_info.name = "WeaponInfo"
		weapon_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		weapon_info.custom_minimum_size.x = 240
		unit_stats.get_parent().add_child(weapon_info)
		unit_stats.get_parent().move_child(weapon_info, unit_stats.get_index() + 1)
	var weapon_text = ""
	if unit.has_method("get_weapon_count"):
		var labels = ["MAIN", "2ND", "3RD", "4TH", "5TH"]
		var lines = []
		for weapon in unit.get_weapon_count():
			var parts = []
			for target in ["soft", "hard", "air", "naval"]:
				var value = unit.get_weapon_attack(weapon, target)
				if value > 0:
					parts.append(target.substr(0, 1).to_upper() + str(value))
			var reach = unit.get_weapon_range(weapon)
			var reach_text = str(reach.y) if reach.x == reach.y else str(reach.x) + "-" + str(reach.y)
			lines.append(labels[min(weapon, 4)] + ": " + unit.get_weapon_name(weapon) + "  " + " ".join(parts)
				+ "  R" + reach_text + "  " + str(unit.get_weapon_ammo(weapon)) + "/" + str(unit.get_weapon_max_ammo(weapon)))
		weapon_text = "\n".join(lines)
	elif unit.get("weapon_name") != null:
		weapon_text = "MAIN: " + str(unit.weapon_name)
	weapon_info.text = weapon_text

	for child in unit_stats.get_children():
		child.queue_free()
	for pair in stats:
		unit_stats.add_child(make_label(pair[0], 13, TEXT_DIM))
		unit_stats.add_child(make_label(pair[1], 15, TEXT))

	var status = "READY"
	var status_color = Color(0.45, 0.9, 0.45)
	if unit.is_done():
		status = "DONE"
		status_color = TEXT_DIM
	elif unit.get("action_points") != null and unit.action_points < unit.max_action_points:
		status = "ACTIONS LEFT"
		status_color = ACCENT
	if unit.get("action_points") != null:
		status += "   AP " + str(unit.action_points) + "/" + str(unit.max_action_points)
	if unit.get("fortified"):
		status += "   DUG IN"
	var world_map = get_parent()
	while world_map and not world_map.has_method("is_encircled"):
		world_map = world_map.get_parent()
	if world_map and unit.get("category") == "ground" and world_map.is_encircled(unit):
		status += "   ENCIRCLED"
		status_color = Color(1.0, 0.4, 0.3)
	unit_status.text = status
	unit_status.add_theme_color_override("font_color", status_color)


func clear_unit():
	unit_empty.visible = true
	unit_body.visible = false


# info: { "terrain": String, "cost": int, "defense": int (optional),
#         "property": Property node or null }
func show_terrain(info: Dictionary):
	terrain_name_label.text = str(info.get("terrain", "-")).to_upper()

	var lines = []
	var cost = info.get("cost", 0)
	lines.append("Move cost:  " + ("impassable" if cost >= 99 else str(cost)) + ("  (" + str(info["move_type"]) + ")" if info.has("move_type") else ""))
	if info.has("costs") and not info["costs"].is_empty():
		var short = { "foot": "foot", "wheeled": "wheel", "tracked": "track", "naval": "ship" }
		var parts = []
		for kind in info["costs"].keys():
			var c = int(info["costs"][kind])
			parts.append(short.get(kind, kind) + " " + ("-" if c >= 99 else str(c)))
		lines.append("   " + " · ".join(parts))
	if info.has("defense"):
		var cover = int(info["defense"])
		var cover_line = "Cover:  " + ("none" if cover == 0 else ("+" if cover > 0 else "") + str(cover) + "%")
		if info.get("high_ground", false):
			cover_line += "  ·  high ground"
		lines.append(cover_line)
	terrain_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	terrain_details.custom_minimum_size.x = PANEL_WIDTH - 26
	if info.has("marks"):
		lines.append("Battle damage:  " + str(info["marks"]))

	var prop = info.get("property")
	if prop and str(prop.get("place_name")) != "" and prop.get("place_name") != null:
		terrain_name_label.text = str(prop.place_name).to_upper() + "  (" + str(info.get("terrain", "-")).to_lower() + ")"
	if prop:
		lines.append("Owner:  " + prop.nation)
		lines.append("Income:  " + str(prop.income))
		if prop.produces != "":
			lines.append("Builds:  " + prop.produces + " units")
		if prop.capturing_nation != "":
			lines.append("Capture:  " + prop.capturing_nation + ", " + str(prop.capture_left) + " turn(s) left")

	terrain_details.text = "\n".join(lines)


func log_message(text: String, color := TEXT):
	var label = make_label(text, 14, color.lightened(0.35))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_box.add_child(label)
	while log_box.get_child_count() > LOG_LINES:
		var old = log_box.get_child(0)
		log_box.remove_child(old)
		old.queue_free()


func show_banner(text: String, color: Color):
	banner_label.text = text
	banner.add_theme_stylebox_override("panel", make_box(Color(0.04, 0.045, 0.05, 0.92), color, 3, 4, 40, 14))
	banner.visible = true
	banner.modulate.a = 0.0

	var tween = create_tween()
	tween.tween_property(banner, "modulate:a", 1.0, 0.2)
	tween.tween_interval(1.0)
	tween.tween_property(banner, "modulate:a", 0.0, 0.4)
	tween.tween_callback(func(): banner.visible = false)


func show_game_over(winner: String):
	banner_label.text = Nations.get_display_name(winner).to_upper() + " WINS"
	banner.add_theme_stylebox_override("panel", make_box(Color(0.04, 0.045, 0.05, 0.95), nation_color(winner), 4, 4, 60, 24))
	banner.visible = true
	banner.modulate.a = 1.0
	side_value.text = Nations.get_display_name(winner).to_upper() + " WINS"
	if end_turn_button:
		end_turn_button.disabled = true


# Full-screen cover between two human players when fog of war is on.
func show_handoff(nation_name: String, color: Color, reports: Array = []):
	var cover = ColorRect.new()
	cover.color = Color(0.02, 0.03, 0.04, 1.0)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(cover)

	var center = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.add_child(center)
	var column = VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(column)
	var title = make_label(nation_name.to_upper() + "'S TURN", 36, color)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var hint = make_label("Pass the controls, then click to continue", 16, TEXT_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(hint)

	# What happened since this player's last turn.
	if not reports.is_empty():
		var spacer = Control.new()
		spacer.custom_minimum_size.y = 18
		column.add_child(spacer)
		column.add_child(make_label("WHILE YOU WERE AWAY", 14, ACCENT))
		var shown = reports.slice(max(0, reports.size() - 10))
		if reports.size() > shown.size():
			column.add_child(make_label("(" + str(reports.size() - shown.size()) + " earlier reports)", 12, TEXT_DIM))
		for line in shown:
			column.add_child(make_label(str(line), 13, TEXT))

	cover.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed:
			cover.queue_free())


static func nation_color(nation: String) -> Color:
	return Nations.get_color(nation)


# ------------------------------------------------------------
# BUILDING THE LAYOUT
# ------------------------------------------------------------

func build_top_bar():
	var bar = PanelContainer.new()
	bar.name = "TopBar"
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = 44
	bar.add_theme_stylebox_override("panel", make_box(BG, ACCENT, 0, 0, 14, 6, [0, 0, 0, 2]))
	add_child(bar)

	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	bar.add_child(row)

	row.add_child(make_label("TURN", 13, TEXT_DIM))
	turn_value = make_label("1", 20, ACCENT)
	row.add_child(turn_value)

	row.add_child(make_separator())

	side_flag = TextureRect.new()
	side_flag.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	side_flag.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	side_flag.custom_minimum_size = Vector2(36, 24)
	row.add_child(side_flag)

	side_chip = PanelContainer.new()
	side_value = make_label("USA", 16, Color.WHITE)
	side_chip.add_child(side_value)
	row.add_child(side_chip)

	row.add_child(make_separator())

	row.add_child(make_label("FUNDS", 13, TEXT_DIM))
	funds_value = make_label("$ 0", 18, TEXT)
	row.add_child(funds_value)

	row.add_child(make_separator())
	weather_value = make_label("CLEAR", 15, Color(0.6, 0.8, 1.0))
	weather_value.mouse_filter = Control.MOUSE_FILTER_PASS
	weather_value.tooltip_text = "Weather"
	row.add_child(weather_value)

	var spacer = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	row.add_child(make_label("WASD: scroll   Wheel: zoom   Right-click: cancel   Enter: end turn   I: battle info   Esc: menu", 12, TEXT_DIM))

	var menu_button = Button.new()
	menu_button.text = "MENU"
	menu_button.focus_mode = Control.FOCUS_NONE
	menu_button.add_theme_font_size_override("font_size", 13)
	menu_button.add_theme_color_override("font_color", TEXT)
	menu_button.add_theme_color_override("font_hover_color", ACCENT)
	menu_button.add_theme_stylebox_override("normal", make_box(BG_LIGHT, BORDER, 1, 3, 10, 3))
	menu_button.add_theme_stylebox_override("hover", make_box(BG_LIGHT, ACCENT, 1, 3, 10, 3))
	menu_button.add_theme_stylebox_override("pressed", make_box(BG, ACCENT, 1, 3, 10, 3))
	menu_button.pressed.connect(func(): menu_pressed.emit())
	row.add_child(menu_button)

	for child in row.get_children():
		if child is Control:
			child.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func build_side_panel():
	var column = VBoxContainer.new()
	column.name = "SidePanel"
	column.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	column.offset_left = -PANEL_WIDTH - 12
	column.offset_right = -12
	column.offset_top = 56
	column.add_theme_constant_override("separation", 10)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)

	# ---- unit card ----
	var unit_card = make_card("UNIT")
	column.add_child(unit_card)
	var unit_content = unit_card.get_meta("content")

	unit_empty = make_label("No unit selected", 14, TEXT_DIM)
	unit_content.add_child(unit_empty)

	unit_body = VBoxContainer.new()
	unit_body.add_theme_constant_override("separation", 6)
	unit_body.visible = false
	unit_content.add_child(unit_body)

	unit_header = PanelContainer.new()
	unit_name_label = make_label("", 15, Color.WHITE)
	unit_header.add_child(unit_name_label)
	unit_body.add_child(unit_header)

	# Picture of the vehicle (real photo or drawing if one is in
	# Assets/Portraits, otherwise a generic silhouette).
	var picture_frame = PanelContainer.new()
	picture_frame.add_theme_stylebox_override("panel", make_box(Color(0.05, 0.056, 0.062), BORDER, 1, 3, 2, 2))
	unit_body.add_child(picture_frame)
	unit_picture = TextureRect.new()
	unit_picture.custom_minimum_size = Vector2(240, 78)
	unit_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	unit_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture_frame.add_child(unit_picture)

	var icon_row = HBoxContainer.new()
	icon_row.add_theme_constant_override("separation", 10)
	unit_body.add_child(icon_row)

	var icon_frame = PanelContainer.new()
	icon_frame.add_theme_stylebox_override("panel", make_box(BG_LIGHT, BORDER, 1, 3, 6, 6))
	icon_row.add_child(icon_frame)
	unit_icon = TextureRect.new()
	unit_icon.custom_minimum_size = Vector2(56, 56)
	unit_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	unit_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_frame.add_child(unit_icon)

	var hp_column = VBoxContainer.new()
	hp_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hp_column.alignment = BoxContainer.ALIGNMENT_CENTER
	icon_row.add_child(hp_column)
	hp_label = make_label("HP", 13, TEXT)
	hp_column.add_child(hp_label)
	hp_bar = ProgressBar.new()
	hp_bar.show_percentage = false
	hp_bar.custom_minimum_size = Vector2(0, 12)
	hp_bar.add_theme_stylebox_override("background", make_box(Color(0.15, 0.05, 0.05), BORDER, 1, 2))
	hp_column.add_child(hp_bar)
	unit_status = make_label("READY", 13, TEXT)
	hp_column.add_child(unit_status)

	unit_stats = GridContainer.new()
	unit_stats.columns = 4
	unit_stats.add_theme_constant_override("h_separation", 12)
	unit_stats.add_theme_constant_override("v_separation", 2)
	unit_body.add_child(unit_stats)

	# ---- terrain card ----
	var terrain_card = make_card("TERRAIN")
	column.add_child(terrain_card)
	var terrain_content = terrain_card.get_meta("content")
	terrain_name_label = make_label("-", 16, ACCENT)
	terrain_content.add_child(terrain_name_label)
	terrain_details = make_label("", 14, TEXT)
	terrain_content.add_child(terrain_details)


func build_log():
	var panel = PanelContainer.new()
	panel.name = "BattleLog"
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	panel.offset_left = 12
	panel.offset_right = 12 + 420
	panel.offset_top = -12
	panel.offset_bottom = -12
	# Grow upward as lines are added.
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", make_box(Color(0.06, 0.068, 0.075, 0.75), BORDER, 1, 4, 10, 8))
	add_child(panel)

	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	panel.add_child(column)
	column.add_child(make_label("REPORTS", 12, ACCENT))

	log_box = VBoxContainer.new()
	log_box.add_theme_constant_override("separation", 1)
	column.add_child(log_box)


func build_banner():
	banner = PanelContainer.new()
	banner.name = "TurnBanner"
	banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.visible = false
	add_child(banner)

	banner_label = make_label("", 34, Color.WHITE)
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_child(banner_label)


# Short on-screen alerts (fuel crashes, ambushes), stacked under the
# top bar and fading out after a few seconds.
var alert_box: VBoxContainer


func show_alert(text: String, color := Color(1.0, 0.55, 0.3)):
	if alert_box == null:
		alert_box = VBoxContainer.new()
		alert_box.name = "Alerts"
		alert_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		alert_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
		alert_box.position.y = 120
		alert_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		alert_box.add_theme_constant_override("separation", 4)
		add_child(alert_box)
	var panel = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", make_box(Color(0.04, 0.045, 0.05, 0.94), color, 1, 0, 18, 8, [3, 0, 0, 0]))
	var label = make_label(text, 18, color.lightened(0.25))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(label)
	alert_box.add_child(panel)
	var tween = panel.create_tween()
	panel.modulate.a = 0.0
	tween.tween_property(panel, "modulate:a", 1.0, 0.2)
	tween.tween_interval(3.5)
	tween.tween_property(panel, "modulate:a", 0.0, 0.6)
	tween.tween_callback(panel.queue_free)


# ------------------------------------------------------------
# RADIO (campaign messages)
# ------------------------------------------------------------
# Story messages from scenario events: a speaker, their unit and a few
# lines, shown under the top bar. They queue up; click to skip one.

var radio: PanelContainer
var radio_flag: TextureRect
var radio_speaker: Label
var radio_role: Label
var radio_text: Label
var radio_queue = []
var radio_busy = false
var radio_tween: Tween


func build_radio():
	radio = PanelContainer.new()
	radio.name = "Radio"
	radio.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	radio.offset_top = 62
	radio.offset_left = -300
	radio.offset_right = 300
	radio.grow_horizontal = Control.GROW_DIRECTION_BOTH
	radio.mouse_filter = Control.MOUSE_FILTER_STOP
	radio.visible = false
	radio.add_theme_stylebox_override("panel", make_box(Color(0.04, 0.045, 0.05, 0.93), ACCENT, 1, 4, 14, 10, [4, 0, 0, 0]))
	radio.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed:
			next_radio())
	add_child(radio)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	radio.add_child(row)
	radio_flag = TextureRect.new()
	radio_flag.custom_minimum_size = Vector2(42, 28)
	radio_flag.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	radio_flag.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	radio_flag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(radio_flag)
	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(column)
	var head = HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(head)
	radio_speaker = make_label("", 15, ACCENT)
	head.add_child(radio_speaker)
	radio_role = make_label("", 12, TEXT_DIM)
	radio_role.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(radio_role)
	radio_text = make_label("", 14, TEXT)
	radio_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	radio_text.custom_minimum_size.x = 520
	column.add_child(radio_text)


func show_radio(speaker: String, role: String, text: String, nation := ""):
	radio_queue.append({ "speaker": speaker, "role": role, "text": text, "nation": nation })
	log_message(speaker + ": " + text, ACCENT.lerp(TEXT, 0.4))
	if not radio_busy:
		next_radio()


func next_radio():
	if radio_tween and radio_tween.is_valid():
		radio_tween.kill()
	if radio_queue.is_empty():
		radio_busy = false
		radio.visible = false
		return
	radio_busy = true
	var m = radio_queue.pop_front()
	radio_speaker.text = m["speaker"].to_upper()
	radio_role.text = m["role"]
	radio_text.text = m["text"]
	radio_flag.texture = Nations.get_flag(m["nation"]) if m["nation"] != "" else null
	radio_flag.visible = m["nation"] != ""
	radio.visible = true
	radio.modulate.a = 0.0
	# Reading time grows with the length of the message.
	var hold = clamp(3.0 + m["text"].length() / 22.0, 4.0, 12.0)
	radio_tween = create_tween()
	radio_tween.tween_property(radio, "modulate:a", 1.0, 0.25)
	radio_tween.tween_interval(hold)
	radio_tween.tween_property(radio, "modulate:a", 0.0, 0.4)
	radio_tween.tween_callback(next_radio)


# ------------------------------------------------------------
# HELPERS
# ------------------------------------------------------------

# A titled dark panel. Its inner VBox is stored as meta "content".
func make_card(title: String) -> PanelContainer:
	var card = PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", make_box(BG, BORDER, 1, 4, 12, 10))

	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	card.add_child(column)

	var title_label = make_label(title, 12, ACCENT)
	column.add_child(title_label)

	var line = ColorRect.new()
	line.color = BORDER
	line.custom_minimum_size = Vector2(0, 1)
	column.add_child(line)

	var content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	column.add_child(content)

	card.set_meta("content", content)
	return card


func make_label(text: String, font_size: int, color: Color) -> Label:
	var label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func make_separator() -> Control:
	var line = ColorRect.new()
	line.color = BORDER
	line.custom_minimum_size = Vector2(1, 24)
	return line


# borders: optional [left, top, right, bottom] widths overriding border_width.
func make_box(bg: Color, border: Color, border_width := 1, radius := 0, pad_x := 0, pad_y := 0, borders := []) -> StyleBoxFlat:
	var box = StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	if borders.size() == 4:
		box.border_width_left = borders[0]
		box.border_width_top = borders[1]
		box.border_width_right = borders[2]
		box.border_width_bottom = borders[3]
	else:
		box.set_border_width_all(border_width)
	box.set_corner_radius_all(mini(radius, UIStyle.RADIUS))
	box.content_margin_left = pad_x
	box.content_margin_right = pad_x
	box.content_margin_top = pad_y
	box.content_margin_bottom = pad_y
	return box


static func format_number(value: int) -> String:
	var text = str(abs(value))
	var result = ""
	while text.length() > 3:
		result = "," + text.substr(text.length() - 3) + result
		text = text.substr(0, text.length() - 3)
	return ("-" if value < 0 else "") + text + result
