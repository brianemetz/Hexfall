extends Control

# After-battle report: a full-screen panel with each side's grade,
# a table of results, kills and losses by unit type, and a graph of
# army strength round by round. Opened when the game ends and from the
# pause menu. Reads world.battle_stats (see BATTLE STATS in worldmap.gd).

const TYPE_NAMES = {
	"infantry": "Infantry", "ifv": "IFV / APC", "armor": "Armor",
	"artillery": "Artillery", "air_defense": "Air defense",
	"rotary": "Helicopters", "fixed_wing": "Jets", "bomber": "Bombers",
	"naval": "Ships",
}
const TYPE_ORDER = ["infantry", "ifv", "armor", "artillery", "air_defense", "rotary", "fixed_wing", "bomber", "naval"]
const GRADE_COLORS = {
	"S": Color(1.0, 0.84, 0.3), "A": Color(0.55, 0.9, 0.55), "B": Color(0.55, 0.78, 1.0),
	"C": Color(0.85, 0.85, 0.85), "D": Color(0.9, 0.55, 0.45),
}

var world = null
var at_end = false
var body: VBoxContainer
var page := "summary"


func setup(world_map, game_ended := false):
	world = world_map
	at_end = game_ended


func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	world.record_round()

	var dim = ColorRect.new()
	dim.color = Color(0.01, 0.02, 0.03, 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel = UIStyle.panel(16)
	panel.custom_minimum_size = Vector2(min(980, get_viewport_rect().size.x - 40), 0)
	center.add_child(panel)
	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)

	# Title and result line.
	var title = UIStyle.label("BATTLE REPORT", 22, UIStyle.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var result = ""
	if world.game_over:
		result = (world.team_name(world.winner).to_upper() + " VICTORIOUS") if world.winner != "" else "NO VICTOR"
	else:
		result = "BATTLE IN PROGRESS"
	var sub = UIStyle.label(str(world.scenario.get("name", "")) + "   ·   " + result + "   ·   " + str(world.turn_number) + " turns", 14, UIStyle.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(sub)

	column.add_child(grade_row())

	# Page tabs.
	var tabs = HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 8)
	for entry in [["summary", "Results"], ["types", "By Unit Type"], ["graph", "Army Strength"]]:
		var b = UIStyle.button(entry[1], false, 160)
		var key = entry[0]
		b.pressed.connect(func(): show_page(key))
		tabs.add_child(b)
	column.add_child(tabs)

	body = VBoxContainer.new()
	body.custom_minimum_size = Vector2(0, 280)
	column.add_child(body)

	# Buttons.
	var buttons = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	if at_end and GameSession.campaign_chapter >= 0:
		var go_on = UIStyle.button("Continue to Debriefing", true)
		go_on.pressed.connect(func():
			Engine.time_scale = 1.0
			world.get_tree().change_scene_to_file("res://Scenes/campaign.tscn"))
		buttons.add_child(go_on)
	elif at_end:
		var menu = UIStyle.button("Main Menu", true)
		menu.pressed.connect(func():
			Engine.time_scale = 1.0
			var from_editor = GameSession.editor_scenario != ""
			world.get_tree().change_scene_to_file("res://Scenes/map_editor.tscn" if from_editor else "res://Scenes/main_menu.tscn"))
		buttons.add_child(menu)
	var close = UIStyle.button("View Map" if at_end else "Close")
	close.pressed.connect(queue_free)
	buttons.add_child(close)
	column.add_child(buttons)

	show_page("summary")


func sides() -> Array:
	return world.nations.duplicate()


# ------------------------------------------------------------
# Grades
# ------------------------------------------------------------
# Out of 100:
#   Exchange   up to 40: kills against losses
#   Ground     up to 30: share of the map's properties held at the end
#   Result     up to 30: a win, scaled by how fast it came (turn limit
#              maps); 10 for holding on without losing
func score_of(nation) -> int:
	var st = world.stats_for(nation)
	var exchange = clampf(float(st["kills"]) / float(max(st["lost"], 1)) * 20.0, 0.0, 40.0)
	if st["kills"] == 0 and st["lost"] == 0:
		exchange = 20.0
	var total_props = max(world.properties.size(), 1)
	var held = 0
	for n in world.nations:
		if world.are_allies(n, nation):
			held += world.count_properties(n)
	var ground = 30.0 * float(held) / float(total_props)
	var outcome = 0.0
	if world.game_over and world.winner != "" and world.are_allies(world.winner, nation):
		var limit = int(world.scenario.get("turn_limit", 0))
		outcome = 30.0
		if limit > 0 and world.scenario.get("on_turn_limit", "slot0_loses") != "slot0_wins":
			outcome = 15.0 + 15.0 * clampf(1.0 - float(world.turn_number - 1) / float(limit), 0.0, 1.0)
	elif not nation in world.eliminated and not world.game_over:
		outcome = 10.0
	return int(round(exchange + ground + outcome))


static func grade_for(score: int) -> String:
	if score >= 85:
		return "S"
	if score >= 70:
		return "A"
	if score >= 55:
		return "B"
	if score >= 40:
		return "C"
	return "D"


func grade_row() -> Control:
	var row = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 36)
	for nation in sides():
		var box = VBoxContainer.new()
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		var name_label = UIStyle.label(Nations.get_display_name(nation).to_upper(), 14, Nations.get_color(nation))
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(name_label)
		var score = score_of(nation)
		var grade = grade_for(score)
		var letter = UIStyle.label(grade, 42, GRADE_COLORS[grade])
		letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(letter)
		var pts = UIStyle.label(str(score) + " pts" + ("   ·   eliminated" if nation in world.eliminated else ""), 12, UIStyle.TEXT_DIM)
		pts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(pts)
		row.add_child(box)
	return row


# ------------------------------------------------------------
# Pages
# ------------------------------------------------------------

func show_page(key: String):
	page = key
	for child in body.get_children():
		child.queue_free()
	match key:
		"summary":
			body.add_child(summary_table())
		"types":
			body.add_child(types_table())
		"graph":
			var graph = StrengthGraph.new()
			graph.world = world
			graph.nations = sides()
			graph.custom_minimum_size = Vector2(0, 280)
			body.add_child(graph)


func make_grid(columns: int) -> GridContainer:
	var grid = GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 1)
	return grid


func cell(text: String, color := UIStyle.TEXT, size := 13, right := true) -> Label:
	var l = UIStyle.label(text, size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT
	l.custom_minimum_size.x = 110 if right else 200
	return l


func header(grid: GridContainer, first: String):
	grid.add_child(cell(first, UIStyle.TEXT_DIM, 13, false))
	for nation in sides():
		grid.add_child(cell(Nations.get_display_name(nation), Nations.get_color(nation), 14))


func summary_table() -> Control:
	var grid = make_grid(sides().size() + 1)
	header(grid, "")
	var rows = [
		["Enemy units destroyed", "kills"],
		["Units lost", "lost"],
		["Units built", "built"],
		["Damage dealt", "damage_dealt"],
		["Damage taken", "damage_taken"],
		["Properties captured", "captured"],
		["Properties lost", "properties_lost"],
		["Income collected", "income"],
		["Spent on units", "spent"],
	]
	for row in rows:
		grid.add_child(cell(row[0], UIStyle.TEXT_DIM, 13, false))
		for nation in sides():
			var v = int(world.stats_for(nation).get(row[1], 0))
			grid.add_child(cell(("$" if row[1] in ["income", "spent"] else "") + str(v)))
	# Live figures.
	grid.add_child(cell("Units in the field", UIStyle.TEXT_DIM, 13, false))
	for nation in sides():
		grid.add_child(cell(str(world.get_units().filter(func(u): return u.nation == nation).size())))
	grid.add_child(cell("Properties held", UIStyle.TEXT_DIM, 13, false))
	for nation in sides():
		grid.add_child(cell(str(world.count_properties(nation))))
	grid.add_child(cell("Kill ratio", UIStyle.TEXT_DIM, 13, false))
	for nation in sides():
		var st = world.stats_for(nation)
		grid.add_child(cell("%.1f" % (float(st["kills"]) / float(max(st["lost"], 1)))))
	return centered(grid)


func types_table() -> Control:
	var grid = make_grid(sides().size() + 1)
	grid.add_child(cell("destroyed / lost", UIStyle.TEXT_DIM, 13, false))
	for nation in sides():
		grid.add_child(cell(Nations.get_display_name(nation), Nations.get_color(nation), 14))
	var any = false
	for t in TYPE_ORDER:
		var used = false
		for nation in sides():
			var st = world.stats_for(nation)
			if int(st["kills_by_type"].get(t, 0)) > 0 or int(st["losses_by_type"].get(t, 0)) > 0:
				used = true
		if not used:
			continue
		any = true
		grid.add_child(cell(TYPE_NAMES.get(t, t.capitalize()), UIStyle.TEXT_DIM, 13, false))
		for nation in sides():
			var st = world.stats_for(nation)
			grid.add_child(cell(str(int(st["kills_by_type"].get(t, 0))) + " / " + str(int(st["losses_by_type"].get(t, 0)))))
	if not any:
		return centered(UIStyle.label("No units destroyed yet.", 14, UIStyle.TEXT_DIM))
	return centered(grid)


func centered(child: Control) -> Control:
	var c = CenterContainer.new()
	c.add_child(child)
	return c


# Army value (unit cost x health) of every side, one point per round.
class StrengthGraph extends Control:
	var world
	var nations = []

	func _draw():
		var area = Rect2(Vector2(60, 10), size - Vector2(80, 40))
		draw_rect(area, Color(0.08, 0.11, 0.15, 0.9))
		var top = 1
		var last_turn = 1
		for nation in nations:
			for e in world.stats_for(nation)["history"]:
				top = max(top, int(e["value"]))
				last_turn = max(last_turn, int(e["turn"]))
		var font = ThemeDB.fallback_font
		# Grid lines.
		for i in 5:
			var y = area.position.y + area.size.y * (1.0 - i / 4.0)
			draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), Color(1, 1, 1, 0.07))
			draw_string(font, Vector2(4, y + 4), "$" + str(int(top * i / 4.0)), HORIZONTAL_ALIGNMENT_LEFT, 54, 11, UIStyle.TEXT_DIM)
		draw_string(font, Vector2(area.position.x, area.end.y + 22), "turn 1", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UIStyle.TEXT_DIM)
		draw_string(font, Vector2(area.end.x - 60, area.end.y + 22), "turn " + str(last_turn), HORIZONTAL_ALIGNMENT_RIGHT, 60, 11, UIStyle.TEXT_DIM)
		var span = float(max(last_turn - 1, 1))
		var legend_x = area.position.x + 8
		for nation in nations:
			var color = Nations.get_color(nation)
			var points = PackedVector2Array()
			for e in world.stats_for(nation)["history"]:
				var x = area.position.x + area.size.x * float(int(e["turn"]) - 1) / span
				var y = area.position.y + area.size.y * (1.0 - float(e["value"]) / float(top))
				points.append(Vector2(x, y))
			if points.size() == 1:
				draw_circle(points[0], 3.0, color)
			elif points.size() > 1:
				draw_polyline(points, color, 2.5, true)
			draw_rect(Rect2(Vector2(legend_x, area.position.y + 8), Vector2(10, 10)), color)
			var side_name = Nations.get_display_name(nation)
			draw_string(font, Vector2(legend_x + 14, area.position.y + 18), side_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UIStyle.TEXT)
			legend_x += 24 + font.get_string_size(side_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x

	func _notification(what):
		if what == NOTIFICATION_RESIZED:
			queue_redraw()
