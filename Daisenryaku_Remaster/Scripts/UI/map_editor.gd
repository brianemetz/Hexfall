extends Control

# Map editor: paint terrain, place cities, factories, airports and ports,
# choose who owns them, place starting units, set up the players and save
# a scenario that shows up in Skirmish. Built in code like the other menus.
#
# Mouse: left paints (or places), right picks the terrain under the cursor
# (or removes a unit / makes a property neutral), middle-drag or WASD pans,
# wheel zooms. Ctrl+Z undoes the last stroke.

const MAIN_MENU = "res://Scenes/main_menu.tscn"
const WORLD_MAP = "res://world_map.tscn"

const ROLES = ["infantry", "ifv", "armor", "artillery", "air_defense", "rotary", "fixed_wing", "bomber", "naval"]
const ROLE_NAMES = {
	"infantry": "Infantry", "ifv": "IFV / APC / truck", "armor": "Tank", "artillery": "Artillery",
	"air_defense": "Air defence", "rotary": "Helicopter", "fixed_wing": "Jet", "bomber": "Bomber / tanker", "naval": "Ship",
}
const ROLE_TAGS = {
	"infantry": "INF", "ifv": "IFV", "armor": "TK", "artillery": "ART", "air_defense": "AD",
	"rotary": "HEL", "fixed_wing": "JET", "bomber": "BMB", "naval": "SHP",
}
const PALETTE = [
	[".", "Plain"], ["=", "Road"], ["B", "Bridge"], ["g", "Grove"], ["f", "Forest"], ["h", "Hill"],
	["M", "Mountain"], ["^", "Peaks"], ["W", "Wetland"], ["w", "Wasteland"], ["d", "Desert"], ["*", "Snowfield"],
	["G", "Snowy grove"], ["H", "Snowy hill"], ["S", "Snowy peaks"], ["r", "River"], ["L", "Lake"], ["s", "Shallows"],
	["~", "Deep sea"], ["C", "City"], ["K", "Capital"], ["F", "Factory"], ["A", "Airport"], ["P", "Port"],
]
const COLORS = {
	".": Color(0.36, 0.42, 0.24), "=": Color(0.55, 0.52, 0.45), "B": Color(0.5, 0.42, 0.3),
	"f": Color(0.18, 0.30, 0.15), "g": Color(0.26, 0.36, 0.2), "h": Color(0.47, 0.44, 0.30),
	"M": Color(0.45, 0.40, 0.34), "^": Color(0.62, 0.60, 0.58), "~": Color(0.10, 0.20, 0.34),
	"s": Color(0.18, 0.34, 0.46), "L": Color(0.16, 0.30, 0.42), "r": Color(0.20, 0.38, 0.50),
	"d": Color(0.72, 0.62, 0.42), "w": Color(0.48, 0.42, 0.32), "W": Color(0.28, 0.36, 0.28),
	"*": Color(0.86, 0.88, 0.9), "G": Color(0.55, 0.62, 0.6), "H": Color(0.74, 0.76, 0.78), "S": Color(0.92, 0.93, 0.95),
	"C": Color(0.62, 0.62, 0.62), "K": Color(0.62, 0.62, 0.62), "F": Color(0.62, 0.62, 0.62),
	"A": Color(0.62, 0.62, 0.62), "P": Color(0.62, 0.62, 0.62),
}
const PROP_TAGS = { "C": "CITY", "K": "HQ", "F": "FAC", "A": "AIR", "P": "PORT" }
const PROPS = "CKFAP"
const NO_GROUND = "~sL^S"
const AIR_ROLES = ["rotary", "fixed_wing", "bomber"]
const THEMES = ["Temperate", "Desert", "Snow", "Islands", "Mountains", "Coast"]
const MAX_SLOTS = 4

# The map being edited.
var map_w = 40
var map_h = 28
var grid = []            # grid[y][x] = terrain character
var owners = {}          # Vector2i -> slot index
var units = {}           # Vector2i -> { role, slot, unit }
var slots = []           # { default_nation, default_controller, team, funds }
var extra = {}           # keys of a loaded scenario this editor does not touch (events, objective...)
var scenario_id = ""

# Current tool.
var tool = "paint"
var brush = "."
var brush_size = 1
var cur_slot = 0         # -1 = neutral (owner tool)
var cur_role = "armor"
var cur_unit = ""
var undo_stack = []
var dirty = false

# UI.
var canvas
var status: Label
var problems_label: Label
var name_edit: LineEdit
var desc_edit: LineEdit
var w_spin: SpinBox
var h_spin: SpinBox
var theme_opt: OptionButton
var slot_opt: OptionButton
var role_opt: OptionButton
var unit_opt: OptionButton
var slot_count: SpinBox
var slot_box: VBoxContainer
var limit_spin: SpinBox
var limit_mode: OptionButton
var cap_spin: SpinBox
var tool_buttons = {}
var palette_buttons = {}
var overlay: Control


func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Engine.time_scale = 1.0
	GameSettings.load_and_apply()
	slots = [
		{ "default_nation": "USA", "default_controller": "human", "team": 0, "funds": 2000 },
		{ "default_nation": "Russia", "default_controller": "ai", "team": 1, "funds": 2000 },
	]
	new_map(map_w, map_h, ".")
	build_ui()
	if GameSession.editor_scenario != "":
		open_scenario(GameSession.editor_scenario)
	refresh_all()


# ------------------------------------------------------------
# MAP DATA
# ------------------------------------------------------------

func new_map(w: int, h: int, fill: String):
	map_w = w
	map_h = h
	grid = []
	for y in h:
		var row = []
		for x in w:
			row.append(fill)
		grid.append(row)
	owners.clear()
	units.clear()
	extra = {}
	scenario_id = ""


func inside(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < map_w and c.y < map_h


func at(c: Vector2i) -> String:
	return grid[c.y][c.x]


static func neighbors(c: Vector2i) -> Array:
	var d = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, -1), Vector2i(0, 1), Vector2i(1, 1)] if c.y & 1 \
		else [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 1), Vector2i(0, 1)]
	return d.map(func(o): return c + o)


static func hex_dist(a: Vector2i, b: Vector2i) -> int:
	var aq = a.x - (a.y - (a.y & 1)) / 2
	var bq = b.x - (b.y - (b.y & 1)) / 2
	var dq = aq - bq
	var dr = a.y - b.y
	return (abs(dq) + abs(dr) + abs(dq + dr)) / 2


func resize_map(w: int, h: int):
	push_undo()
	var old = grid
	var oh = map_h
	var ow = map_w
	map_w = w
	map_h = h
	grid = []
	for y in h:
		var row = []
		for x in w:
			row.append(old[y][x] if y < oh and x < ow else ".")
		grid.append(row)
	for c in owners.keys():
		if not inside(c):
			owners.erase(c)
	for c in units.keys():
		if not inside(c):
			units.erase(c)
	canvas.fit()
	refresh_all()


func snapshot() -> Dictionary:
	return { "w": map_w, "h": map_h, "grid": grid.duplicate(true), "owners": owners.duplicate(), "units": units.duplicate(true) }


func push_undo():
	undo_stack.append(snapshot())
	if undo_stack.size() > 40:
		undo_stack.pop_front()
	dirty = true


func undo():
	if undo_stack.is_empty():
		return
	var s = undo_stack.pop_back()
	map_w = s["w"]
	map_h = s["h"]
	grid = s["grid"]
	owners = s["owners"]
	units = s["units"]
	w_spin.set_value_no_signal(map_w)
	h_spin.set_value_no_signal(map_h)
	refresh_all()


# ------------------------------------------------------------
# TOOLS
# ------------------------------------------------------------

func apply_at(c: Vector2i, secondary: bool):
	if not inside(c):
		return
	match tool:
		"paint", "fill":
			if secondary:
				set_brush(at(c))
				return
			if tool == "fill":
				flood_fill(c, brush)
			else:
				for y in range(c.y - brush_size, c.y + brush_size + 1):
					for x in range(c.x - brush_size - 1, c.x + brush_size + 2):
						var cell = Vector2i(x, y)
						if inside(cell) and hex_dist(cell, c) < brush_size:
							paint_cell(cell, brush)
		"owner":
			if not at(c) in PROPS:
				return
			if secondary or cur_slot < 0:
				owners.erase(c)
			else:
				owners[c] = cur_slot
		"unit":
			if secondary:
				units.erase(c)
			else:
				units[c] = { "role": cur_role, "slot": max(cur_slot, 0), "unit": cur_unit }
		"erase":
			units.erase(c)
	refresh_map()


func paint_cell(c: Vector2i, ch: String):
	grid[c.y][c.x] = ch
	if not ch in PROPS:
		owners.erase(c)


func flood_fill(start: Vector2i, ch: String):
	var target = at(start)
	if target == ch:
		return
	var queue = [start]
	var seen = { start: true }
	while not queue.is_empty():
		var c = queue.pop_back()
		paint_cell(c, ch)
		for n in neighbors(c):
			if inside(n) and not seen.has(n) and at(n) == target:
				seen[n] = true
				queue.append(n)


func set_tool(t: String):
	tool = t
	for k in tool_buttons:
		tool_buttons[k].button_pressed = k == t
	update_status()


func set_brush(ch: String):
	brush = ch
	for k in palette_buttons:
		var b: Button = palette_buttons[k]
		var c = COLORS.get(k, Color.GRAY)
		var border = UIStyle.ACCENT if k == ch else UIStyle.BORDER
		b.add_theme_stylebox_override("normal", UIStyle.box(c, border, 3 if k == ch else 1, 3))
	if tool != "paint" and tool != "fill":
		set_tool("paint")
	update_status()


# ------------------------------------------------------------
# RANDOM MAP
# ------------------------------------------------------------

func generate(theme: String, seed_value := 0):
	if seed_value == 0:
		seed_value = randi()
	push_undo()
	var hn = FastNoiseLite.new()
	hn.seed = seed_value
	hn.frequency = 0.055
	hn.fractal_octaves = 4
	var mn = FastNoiseLite.new()
	mn.seed = seed_value + 101
	mn.frequency = 0.07
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	owners.clear()
	units.clear()
	for y in map_h:
		for x in map_w:
			# Stretch the noise so the full range of terrain shows up.
			var h = clamp((hn.get_noise_2d(x, y) * 1.7 + 1.0) / 2.0, 0.0, 1.0)
			var m = clamp((mn.get_noise_2d(x, y) * 1.7 + 1.0) / 2.0, 0.0, 1.0)
			grid[y][x] = terrain_for(theme, h, m, x, y)
	# Coast: deep sea next to land becomes shallows.
	for y in map_h:
		for x in map_w:
			var c = Vector2i(x, y)
			if at(c) == "~" and neighbors(c).any(func(n): return inside(n) and not at(n) in "~sL"):
				grid[y][x] = "s"
	place_generated_properties(rng)
	refresh_all()


func terrain_for(theme: String, h: float, m: float, x: int, y: int) -> String:
	match theme:
		"Islands":
			if h < 0.5: return "~"
			if h < 0.54: return "s"
			if h > 0.8: return "M"
			if h > 0.7: return "h"
			return "f" if m > 0.6 else ("g" if m > 0.52 else ".")
		"Desert":
			if h > 0.8: return "M"
			if h > 0.7: return "h"
			if m > 0.75: return "g"
			return "d" if m < 0.45 else ("w" if m < 0.55 else ".")
		"Snow":
			if h > 0.8: return "S"
			if h > 0.72: return "M"
			if h > 0.62: return "H"
			if h < 0.25: return "L"
			return "G" if m > 0.56 else "*"
		"Mountains":
			var ridge = exp(-pow((x - map_w * 0.5) / (map_w * 0.12), 2.0)) * 0.3
			h = h * 0.75 + ridge
			if h > 0.75: return "^"
			if h > 0.62: return "M"
			if h > 0.5: return "h"
			return "f" if m > 0.58 else ("g" if m > 0.5 else ".")
		"Coast":
			var edge = float(y) / map_h + (h - 0.5) * 0.35
			if edge > 0.82: return "~"
			if edge > 0.77: return "s"
	# Temperate (and the land part of Coast).
	if h < 0.24: return "L"
	if h > 0.8: return "^"
	if h > 0.72: return "M"
	if h > 0.63: return "h"
	if m > 0.7: return "W"
	if m > 0.58: return "f"
	if m > 0.5: return "g"
	return "."


# Each player gets a capital, a factory, an airport and two cities in its
# own strip of the map; neutral cities fill the middle; roads join them.
func place_generated_properties(rng: RandomNumberGenerator):
	var n = slots.size()
	var taken = []
	for i in n:
		var x0 = int(float(i) / n * map_w)
		var x1 = int(float(i + 1) / n * map_w) - 1
		var region = Rect2i(x0 + 1, 1, max(1, x1 - x0 - 1), map_h - 2)
		var core = Rect2i(region.position.x + region.size.x / 4, region.position.y + region.size.y / 4, max(1, region.size.x / 2), max(1, region.size.y / 2))
		var own = []
		for ch in ["K", "F", "A", "C", "C"]:
			var spot = find_spot(rng, core if ch == "K" else region, taken, 4)
			if spot != null:
				grid[spot.y][spot.x] = ch
				owners[spot] = i
				taken.append(spot)
				own.append(spot)
		var port = find_spot(rng, region, taken, 3, true)
		if port != null:
			grid[port.y][port.x] = "P"
			owners[port] = i
			taken.append(port)
		for k in range(1, own.size()):
			draw_road(own[0], own[k])
	var neutral_count = max(3, map_w * map_h / 140)
	for k in neutral_count:
		var spot = find_spot(rng, Rect2i(1, 1, map_w - 2, map_h - 2), taken, 4)
		if spot != null:
			grid[spot.y][spot.x] = "C"
			taken.append(spot)


func find_spot(rng: RandomNumberGenerator, region: Rect2i, taken: Array, spacing: int, coastal := false):
	for want in [spacing, spacing - 1, 2]:
		for t in 300:
			var c = Vector2i(rng.randi_range(region.position.x, region.end.x - 1), rng.randi_range(region.position.y, region.end.y - 1))
			if not inside(c) or at(c) in NO_GROUND or at(c) in PROPS or at(c) in "rB":
				continue
			if taken.any(func(o): return hex_dist(o, c) < want):
				continue
			if coastal and not neighbors(c).any(func(nb): return inside(nb) and at(nb) in "~s"):
				continue
			return c
	return null


# Cheapest path between two cells, painted as road (bridges over rivers).
func draw_road(a: Vector2i, b: Vector2i):
	var cost = { ".": 1.0, "=": 0.5, "g": 2.0, "f": 3.0, "h": 3.0, "d": 1.5, "w": 1.5, "*": 1.5, "G": 2.0, "H": 3.0, "W": 4.0, "M": 6.0, "r": 5.0, "B": 0.5 }
	var best = { a: 0.0 }
	var prev = { a: a }
	var frontier = [a]
	while not frontier.is_empty():
		var bi = 0
		for i in frontier.size():
			if best[frontier[i]] < best[frontier[bi]]:
				bi = i
		var cur = frontier[bi]
		frontier.remove_at(bi)
		if cur == b:
			break
		for nb in neighbors(cur):
			if not inside(nb):
				continue
			var ch = at(nb)
			var step = 0.5 if ch in PROPS else cost.get(ch, -1.0)
			if step < 0:
				continue
			var nc = best[cur] + step
			if not best.has(nb) or nc < best[nb]:
				best[nb] = nc
				prev[nb] = cur
				frontier.append(nb)
	if not prev.has(b):
		return
	var c = b
	while c != a:
		var ch = at(c)
		if ch == "r":
			grid[c.y][c.x] = "B"
		elif not ch in PROPS and ch != "B":
			grid[c.y][c.x] = "="
		c = prev[c]


# ------------------------------------------------------------
# LOAD / SAVE
# ------------------------------------------------------------

func open_scenario(id: String):
	var data = ScenarioLoader.load_scenario(id)
	if data.is_empty() or typeof(data.get("map")) != TYPE_ARRAY:
		status.text = "That scenario has no text map and cannot be edited here."
		return
	var rows = data["map"]
	var w = 0
	for r in rows:
		w = max(w, str(r).length())
	new_map(w, rows.size(), ".")
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			grid[y][x] = row[x] if ScenarioLoader.CHAR_TO_TERRAIN.has(row[x]) else "."
	slots = []
	for i in data.get("slots", []).size():
		var s = data["slots"][i]
		slots.append({
			"default_nation": s.get("default_nation", "USA"),
			"default_controller": s.get("default_controller", "ai" if i > 0 else "human"),
			"team": int(s.get("team", i)),
			"funds": int(s.get("funds", data.get("starting_funds", 2000))),
		})
	for p in data.get("properties", []):
		owners[ScenarioLoader.cell_from(p["cell"])] = int(p["slot"])
	if typeof(data.get("units")) == TYPE_ARRAY:
		for u in data["units"]:
			units[ScenarioLoader.cell_from(u["cell"])] = { "role": u.get("role", "infantry"), "slot": int(u["slot"]), "unit": u.get("unit", "") }
	name_edit.text = data.get("name", id)
	desc_edit.text = data.get("description", "")
	limit_spin.set_value_no_signal(int(data.get("turn_limit", 0)))
	limit_mode.select(1 if data.get("on_turn_limit", "slot0_loses") == "slot0_wins" else 0)
	cap_spin.set_value_no_signal(int(data.get("unit_cap", 40)))
	extra = data.duplicate(true)
	for k in ["name", "description", "starting_funds", "map", "slots", "properties", "units", "turn_limit", "on_turn_limit", "unit_cap", "id"]:
		extra.erase(k)
	scenario_id = id
	undo_stack.clear()
	dirty = false
	w_spin.set_value_no_signal(map_w)
	h_spin.set_value_no_signal(map_h)
	slot_count.set_value_no_signal(slots.size())
	build_slot_rows()
	canvas.fit()
	refresh_all()
	status.text = "Opened " + data.get("name", id)


func to_scenario() -> Dictionary:
	var data = extra.duplicate(true)
	var rows = []
	for y in map_h:
		rows.append("".join(grid[y]))
	var props = []
	for c in owners:
		if inside(c) and at(c) in PROPS and owners[c] < slots.size():
			props.append({ "cell": [c.x, c.y], "slot": owners[c] })
	var unit_list = []
	for c in units:
		var u = units[c]
		if u["slot"] >= slots.size():
			continue
		var e = { "role": u["role"], "cell": [c.x, c.y], "slot": u["slot"] }
		if u.get("unit", "") != "":
			e["unit"] = u["unit"]
		unit_list.append(e)
	data["name"] = name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else "Untitled"
	data["description"] = desc_edit.text
	data["starting_funds"] = slots[0]["funds"]
	data["map"] = rows
	data["slots"] = slots.duplicate(true)
	data["properties"] = props
	data["units"] = unit_list
	data["unit_cap"] = int(cap_spin.value)
	if int(limit_spin.value) > 0:
		data["turn_limit"] = int(limit_spin.value)
		data["on_turn_limit"] = "slot0_wins" if limit_mode.selected == 1 else "slot0_loses"
	data["made_in_editor"] = true
	return data


func save_map() -> bool:
	var data = to_scenario()
	if scenario_id == "":
		scenario_id = ScenarioLoader.make_id(data["name"])
	var path = ScenarioLoader.save_scenario(scenario_id, data)
	if path == "":
		status.text = "Could not save the map."
		return false
	dirty = false
	status.text = "Saved to " + path + ". It is now in the Skirmish list."
	return true


func test_play():
	if not problems().is_empty():
		status.text = "Fix the problems listed on the left before playing."
		return
	if not save_map():
		return
	GameSession.campaign_chapter = -1
	GameSession.scenario_id = scenario_id
	GameSession.players = []
	for s in slots:
		GameSession.players.append({ "nation": s["default_nation"], "controller": s["default_controller"], "team": s["team"], "doctrine": 0 })
	GameSession.fog_of_war = false
	GameSession.load_path = ""
	GameSession.editor_scenario = scenario_id
	get_tree().change_scene_to_file(WORLD_MAP)


func problems() -> Array:
	var out = []
	var nations_seen = {}
	var teams = {}
	for i in slots.size():
		var n = slots[i]["default_nation"]
		if nations_seen.has(n):
			out.append("Two players use " + Nations.get_display_name(n) + ".")
		nations_seen[n] = true
		teams[slots[i]["team"]] = true
		var has_prop = owners.values().has(i)
		var has_unit = units.values().any(func(u): return u["slot"] == i)
		if not has_prop and not has_unit:
			out.append("Player " + str(i + 1) + " has no properties or units.")
	if teams.size() < 2:
		out.append("All players are on one team.")
	for c in units:
		var u = units[c]
		var ch = at(c)
		if u["role"] == "naval" and not ch in "~sP":
			out.append("Ship on land at " + str(c.x) + "," + str(c.y) + ".")
		elif u["role"] != "naval" and not u["role"] in AIR_ROLES and ch in NO_GROUND:
			out.append(ROLE_NAMES[u["role"]] + " in the water or on peaks at " + str(c.x) + "," + str(c.y) + ".")
		if u["slot"] >= slots.size():
			out.append("Unit at " + str(c.x) + "," + str(c.y) + " belongs to a missing player.")
	if out.size() > 8:
		var n = out.size()
		out = out.slice(0, 8)
		out.append("...and " + str(n - 8) + " more.")
	return out


# ------------------------------------------------------------
# UI
# ------------------------------------------------------------

func build_ui():
	var bg = ColorRect.new()
	bg.color = Color(0.035, 0.05, 0.07)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root = HBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	# ---- left: tools and settings ----
	var side = PanelContainer.new()
	side.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.BG, UIStyle.BORDER, 1, 0, 12, 10))
	side.custom_minimum_size.x = 340
	root.add_child(side)
	var scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(scroll)
	var col = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	scroll.add_child(col)

	col.add_child(UIStyle.label("MAP EDITOR", 22, UIStyle.ACCENT))

	# Map name and size.
	section(col, "MAP")
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Map name"
	name_edit.text = "New Map"
	col.add_child(name_edit)
	desc_edit = LineEdit.new()
	desc_edit.placeholder_text = "Short description for the Skirmish list"
	col.add_child(desc_edit)
	var size_row = HBoxContainer.new()
	size_row.add_child(UIStyle.label("Size", 13, UIStyle.TEXT_DIM))
	w_spin = spin(12, 80, map_w)
	h_spin = spin(10, 60, map_h)
	size_row.add_child(w_spin)
	size_row.add_child(UIStyle.label("x", 13, UIStyle.TEXT_DIM))
	size_row.add_child(h_spin)
	var resize = small_button("Resize")
	resize.pressed.connect(func(): resize_map(int(w_spin.value), int(h_spin.value)))
	size_row.add_child(resize)
	col.add_child(size_row)
	var gen_row = HBoxContainer.new()
	theme_opt = OptionButton.new()
	for t in THEMES:
		theme_opt.add_item(t)
	theme_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gen_row.add_child(theme_opt)
	var gen = small_button("Generate")
	gen.tooltip_text = "Make a random map with this terrain, with bases for every player"
	gen.pressed.connect(func(): generate(THEMES[theme_opt.selected]))
	gen_row.add_child(gen)
	var blank = small_button("Clear")
	blank.tooltip_text = "Fill the whole map with the selected terrain"
	blank.pressed.connect(func():
		push_undo()
		new_map(map_w, map_h, brush if not brush in PROPS else ".")
		refresh_all())
	gen_row.add_child(blank)
	col.add_child(gen_row)

	# Tools.
	section(col, "TOOLS")
	var tools = GridContainer.new()
	tools.columns = 3
	col.add_child(tools)
	for t in [["paint", "Paint"], ["fill", "Fill"], ["owner", "Owner"], ["unit", "Units"], ["erase", "Erase units"]]:
		var b = small_button(t[1])
		b.toggle_mode = true
		b.custom_minimum_size.x = 100
		var key = t[0]
		b.pressed.connect(func(): set_tool(key))
		tools.add_child(b)
		tool_buttons[key] = b
	var brush_row = HBoxContainer.new()
	brush_row.add_child(UIStyle.label("Brush size", 13, UIStyle.TEXT_DIM))
	var bs = spin(1, 5, brush_size)
	bs.value_changed.connect(func(v): brush_size = int(v))
	brush_row.add_child(bs)
	col.add_child(brush_row)

	# Terrain palette.
	section(col, "TERRAIN")
	var pal = GridContainer.new()
	pal.columns = 6
	pal.add_theme_constant_override("h_separation", 4)
	pal.add_theme_constant_override("v_separation", 4)
	col.add_child(pal)
	for entry in PALETTE:
		var b = Button.new()
		b.custom_minimum_size = Vector2(46, 30)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = entry[1]
		var ch = entry[0]
		b.text = PROP_TAGS.get(ch, "")
		b.add_theme_font_size_override("font_size", 10)
		b.add_theme_color_override("font_color", Color.BLACK)
		b.add_theme_stylebox_override("hover", UIStyle.box(COLORS[ch].lightened(0.15), UIStyle.ACCENT, 2, 3))
		b.add_theme_stylebox_override("pressed", UIStyle.box(COLORS[ch], UIStyle.ACCENT, 2, 3))
		b.pressed.connect(func(): set_brush(ch))
		pal.add_child(b)
		palette_buttons[ch] = b

	# Owner / unit side.
	section(col, "PLAYER (for Owner and Units)")
	slot_opt = OptionButton.new()
	slot_opt.item_selected.connect(func(i):
		cur_slot = slot_opt.get_item_id(i)
		fill_unit_options())
	col.add_child(slot_opt)
	role_opt = OptionButton.new()
	for r in ROLES:
		role_opt.add_item(ROLE_NAMES[r])
	role_opt.select(ROLES.find(cur_role))
	role_opt.item_selected.connect(func(i):
		cur_role = ROLES[i]
		fill_unit_options()
		set_tool("unit"))
	col.add_child(role_opt)
	unit_opt = OptionButton.new()
	unit_opt.item_selected.connect(func(i):
		cur_unit = unit_opt.get_item_metadata(i)
		set_tool("unit"))
	col.add_child(unit_opt)

	# Players.
	section(col, "PLAYERS")
	var count_row = HBoxContainer.new()
	count_row.add_child(UIStyle.label("Number of players", 13, UIStyle.TEXT_DIM))
	slot_count = spin(2, MAX_SLOTS, slots.size())
	slot_count.value_changed.connect(func(v): set_slot_count(int(v)))
	count_row.add_child(slot_count)
	col.add_child(count_row)
	slot_box = VBoxContainer.new()
	slot_box.add_theme_constant_override("separation", 4)
	col.add_child(slot_box)

	# Rules.
	section(col, "RULES")
	var lim_row = HBoxContainer.new()
	lim_row.add_child(UIStyle.label("Turn limit (0 = none)", 13, UIStyle.TEXT_DIM))
	limit_spin = spin(0, 99, 0)
	lim_row.add_child(limit_spin)
	col.add_child(lim_row)
	limit_mode = OptionButton.new()
	limit_mode.add_item("At the limit, player 1 loses (attack)")
	limit_mode.add_item("At the limit, player 1 wins (hold out)")
	col.add_child(limit_mode)
	var cap_row = HBoxContainer.new()
	cap_row.add_child(UIStyle.label("Unit cap per player", 13, UIStyle.TEXT_DIM))
	cap_spin = spin(10, 99, 40)
	cap_row.add_child(cap_spin)
	col.add_child(cap_row)

	section(col, "CHECKS")
	problems_label = UIStyle.label("", 13, Color(1, 0.6, 0.5))
	problems_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	problems_label.custom_minimum_size.x = 300
	col.add_child(problems_label)

	# ---- right: toolbar, canvas, status ----
	var right = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 0)
	root.add_child(right)
	var bar = PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.BG, UIStyle.BORDER, 1, 0, 10, 6))
	right.add_child(bar)
	var bar_row = HBoxContainer.new()
	bar_row.add_theme_constant_override("separation", 8)
	bar.add_child(bar_row)
	var open = small_button("Open")
	open.pressed.connect(show_open)
	bar_row.add_child(open)
	var save = small_button("Save")
	save.pressed.connect(func(): save_map())
	bar_row.add_child(save)
	var play = UIStyle.button("Test Play", true, 120)
	play.custom_minimum_size.y = 32
	play.pressed.connect(test_play)
	bar_row.add_child(play)
	var undo_b = small_button("Undo")
	undo_b.pressed.connect(undo)
	bar_row.add_child(undo_b)
	var help = UIStyle.label("Left: paint / place   Right: pick terrain / remove   Middle-drag or WASD: pan   Wheel: zoom   Ctrl+Z: undo", 12, UIStyle.TEXT_DIM)
	help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help.clip_text = true
	bar_row.add_child(help)
	var back = small_button("Main Menu")
	back.pressed.connect(func():
		GameSession.editor_scenario = ""
		get_tree().change_scene_to_file(MAIN_MENU))
	bar_row.add_child(back)

	canvas = MapCanvas.new()
	canvas.editor = self
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.clip_contents = true
	right.add_child(canvas)

	var foot = PanelContainer.new()
	foot.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.BG, UIStyle.BORDER, 1, 0, 10, 4))
	right.add_child(foot)
	status = UIStyle.label("", 13, UIStyle.TEXT)
	foot.add_child(status)

	build_slot_rows()
	set_brush(".")
	set_tool("paint")
	canvas.call_deferred("fit")


func section(parent: Control, title: String):
	var gap = Control.new()
	gap.custom_minimum_size.y = 4
	parent.add_child(gap)
	parent.add_child(UIStyle.label(title, 12, UIStyle.TEXT_DIM))


func spin(lo: int, hi: int, v: int) -> SpinBox:
	var s = SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.value = v
	s.custom_minimum_size.x = 80
	return s


func small_button(text: String) -> Button:
	var b = UIStyle.button(text, false, 70)
	b.custom_minimum_size.y = 32
	b.add_theme_font_size_override("font_size", 13)
	return b


func set_slot_count(n: int):
	while slots.size() < n:
		var used = slots.map(func(s): return s["default_nation"])
		var pick = "USA"
		for id in Nations.get_ids():
			if not id in used:
				pick = id
				break
		slots.append({ "default_nation": pick, "default_controller": "ai", "team": slots.size(), "funds": slots[0]["funds"] })
	if slots.size() > n:
		push_undo()
		slots.resize(n)
		for c in owners.keys():
			if owners[c] >= n:
				owners.erase(c)
		for c in units.keys():
			if units[c]["slot"] >= n:
				units.erase(c)
	build_slot_rows()
	refresh_all()


func build_slot_rows():
	for child in slot_box.get_children():
		slot_box.remove_child(child)
		child.queue_free()
	var ids = Nations.get_ids()
	for i in slots.size():
		var s = slots[i]
		var idx = i
		var row1 = HBoxContainer.new()
		row1.add_child(UIStyle.label("P" + str(i + 1), 14, Nations.get_color(s["default_nation"]).lightened(0.3)))
		var nation = OptionButton.new()
		nation.add_theme_constant_override("icon_max_width", 22)
		nation.get_popup().add_theme_constant_override("icon_max_width", 22)
		nation.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for id in ids:
			nation.add_icon_item(Nations.get_flag(id), Nations.get_display_name(id))
			nation.set_item_metadata(nation.item_count - 1, id)
		nation.select(max(ids.find(s["default_nation"]), 0))
		nation.item_selected.connect(func(k):
			slots[idx]["default_nation"] = nation.get_item_metadata(k)
			build_slot_rows()
			refresh_all())
		row1.add_child(nation)
		var ctrl = OptionButton.new()
		ctrl.add_item("Human")
		ctrl.add_item("CPU")
		ctrl.select(1 if s["default_controller"] == "ai" else 0)
		ctrl.item_selected.connect(func(k): slots[idx]["default_controller"] = "ai" if k == 1 else "human")
		row1.add_child(ctrl)
		slot_box.add_child(row1)
		var row2 = HBoxContainer.new()
		var team = OptionButton.new()
		for t in MAX_SLOTS:
			team.add_item("Team " + str(t + 1))
		team.select(clamp(int(s["team"]), 0, MAX_SLOTS - 1))
		team.item_selected.connect(func(k):
			slots[idx]["team"] = k
			refresh_all())
		row2.add_child(team)
		row2.add_child(UIStyle.label("Funds", 13, UIStyle.TEXT_DIM))
		var funds = spin(0, 20000, int(s["funds"]))
		funds.step = 100
		funds.custom_minimum_size.x = 100
		funds.value_changed.connect(func(v): slots[idx]["funds"] = int(v))
		row2.add_child(funds)
		slot_box.add_child(row2)
	fill_slot_options()


func fill_slot_options():
	var keep = cur_slot
	slot_opt.clear()
	slot_opt.add_item("Neutral (Owner tool only)", -1)
	for i in slots.size():
		slot_opt.add_icon_item(Nations.get_flag(slots[i]["default_nation"]), "Player " + str(i + 1) + ": " + Nations.get_display_name(slots[i]["default_nation"]), i)
	slot_opt.add_theme_constant_override("icon_max_width", 22)
	cur_slot = clamp(keep, -1, slots.size() - 1)
	slot_opt.select(slot_opt.get_item_index(cur_slot))
	fill_unit_options()


func fill_unit_options():
	unit_opt.clear()
	var nation = slots[max(cur_slot, 0)]["default_nation"]
	unit_opt.add_item("Any " + ROLE_NAMES[cur_role].to_lower() + " (fits any nation)")
	unit_opt.set_item_metadata(0, "")
	for t in UnitCatalog.get_units_for_role(nation, cur_role):
		unit_opt.add_item(t + "  ($" + str(UnitCatalog.get_cost(t)) + ")")
		unit_opt.set_item_metadata(unit_opt.item_count - 1, t)
	unit_opt.select(0)
	cur_unit = ""


func refresh_map():
	canvas.queue_redraw()
	problems_label.text = "\n".join(problems()) if not problems().is_empty() else "No problems found. Ready to play."
	problems_label.add_theme_color_override("font_color", Color(1, 0.6, 0.5) if not problems().is_empty() else Color(0.6, 0.9, 0.6))


func refresh_all():
	refresh_map()
	update_status()


func update_status(cell = null):
	var text = "Tool: " + tool.capitalize()
	if tool in ["paint", "fill"]:
		text += "  ·  Terrain: " + ScenarioLoader.CHAR_TO_TERRAIN.get(brush, brush)
	elif tool == "unit":
		text += "  ·  " + (cur_unit if cur_unit != "" else ROLE_NAMES[cur_role]) + " for player " + str(max(cur_slot, 0) + 1)
	text += "  ·  " + str(map_w) + " x " + str(map_h)
	if cell != null and inside(cell):
		text += "  ·  Hex " + str(cell.x) + "," + str(cell.y) + " " + ScenarioLoader.CHAR_TO_TERRAIN.get(at(cell), "?")
		if units.has(cell):
			var u = units[cell]
			text += "  ·  " + (u["unit"] if u.get("unit", "") != "" else ROLE_NAMES[u["role"]]) + " (P" + str(u["slot"] + 1) + ")"
	text += "  ·  Unsaved changes" if dirty else ""
	status.text = text


func show_open():
	if overlay:
		overlay.queue_free()
	overlay = PanelContainer.new()
	overlay.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.BG, UIStyle.ACCENT, 2, 6, 16, 16))
	overlay.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	overlay.custom_minimum_size = Vector2(520, 460)
	overlay.position = (size - overlay.custom_minimum_size) / 2.0
	add_child(overlay)
	var col = VBoxContainer.new()
	overlay.add_child(col)
	col.add_child(UIStyle.label("OPEN MAP", 20, UIStyle.ACCENT))
	var scroll = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(480, 360)
	col.add_child(scroll)
	var list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for data in ScenarioLoader.list_scenarios(true):
		if typeof(data.get("map")) != TYPE_ARRAY:
			continue
		var id = data["id"]
		var tag = "  (campaign)" if data.get("campaign_only", false) else ("  (yours)" if data.get("made_in_editor", false) else "")
		var b = small_button(data.get("name", id) + "  ·  " + str(data["map"].size()) + " rows" + tag)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			overlay.queue_free()
			overlay = null
			open_scenario(id))
		list.add_child(b)
	var close = small_button("Cancel")
	close.pressed.connect(func():
		overlay.queue_free()
		overlay = null)
	col.add_child(close)


func _unhandled_input(event):
	if event is InputEventKey and event.pressed and event.keycode == KEY_Z and event.ctrl_pressed:
		undo()
		get_viewport().set_input_as_handled()


func _process(delta):
	if get_viewport().gui_get_focus_owner() is LineEdit or get_viewport().gui_get_focus_owner() is SpinBox:
		return
	var move = Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): move.x += 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): move.x -= 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): move.y += 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): move.y -= 1
	if move != Vector2.ZERO and canvas:
		canvas.offset += move * 700.0 * delta
		canvas.queue_redraw()


# ------------------------------------------------------------
# The hex map itself: pointy-top hexes, odd rows shifted right
# (the same layout as the game board).
# ------------------------------------------------------------

class MapCanvas extends Control:
	var editor
	var offset = Vector2(20, 20)
	var radius = 16.0
	var panning = false
	var painting = false
	var last_cell = Vector2i(-99, -99)

	func _ready():
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_CLICK

	func hex_w() -> float:
		return sqrt(3.0) * radius

	func center(c: Vector2i) -> Vector2:
		return offset + Vector2(hex_w() * (c.x + 0.5 + (0.5 if c.y % 2 == 1 else 0.0)), radius * (1.0 + 1.5 * c.y))

	func cell_at(p: Vector2):
		var ry = int(round((p.y - offset.y - radius) / (1.5 * radius)))
		var best = null
		var bd = INF
		for y in [ry - 1, ry, ry + 1]:
			if y < 0 or y >= editor.map_h:
				continue
			var fx = (p.x - offset.x) / hex_w() - 0.5 - (0.5 if y % 2 == 1 else 0.0)
			for x in [int(floor(fx)), int(floor(fx)) + 1]:
				if x < 0 or x >= editor.map_w:
					continue
				var d = p.distance_to(center(Vector2i(x, y)))
				if d < bd:
					bd = d
					best = Vector2i(x, y)
		return best if bd <= radius * 1.01 else null

	# Zoom so the whole map fits.
	func fit():
		if size.x < 10:
			return
		var r_w = size.x / ((editor.map_w + 0.5) * sqrt(3.0))
		var r_h = size.y / (editor.map_h * 1.5 + 0.5)
		radius = clamp(min(r_w, r_h) * 0.96, 4.0, 60.0)
		var total = Vector2(hex_w() * (editor.map_w + 0.5), radius * (editor.map_h * 1.5 + 0.5))
		offset = (size - total) / 2.0
		queue_redraw()

	func _gui_input(event):
		if event is InputEventMouseButton:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					var f = 1.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12
					var nr = clamp(radius * f, 4.0, 60.0)
					offset = event.position - (event.position - offset) * (nr / radius)
					radius = nr
					queue_redraw()
				return
			if event.button_index == MOUSE_BUTTON_MIDDLE:
				panning = event.pressed
				return
			if event.button_index == MOUSE_BUTTON_LEFT:
				painting = event.pressed
				if event.pressed:
					var c = cell_at(event.position)
					if c != null:
						editor.push_undo()
						last_cell = c
						editor.apply_at(c, false)
				return
			if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				var c = cell_at(event.position)
				if c != null:
					if editor.tool in ["owner", "unit", "erase"]:
						editor.push_undo()
					editor.apply_at(c, true)
		elif event is InputEventMouseMotion:
			if panning:
				offset += event.relative
				queue_redraw()
				return
			var c = cell_at(event.position)
			editor.update_status(c)
			if painting and c != null and c != last_cell and editor.tool in ["paint", "erase", "owner"]:
				last_cell = c
				editor.apply_at(c, false)

	func _draw():
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.04))
		var font = ThemeDB.fallback_font
		var nations = editor.slots.map(func(s): return s["default_nation"])
		var y0 = max(0, int((-offset.y) / (1.5 * radius)) - 1)
		var y1 = min(editor.map_h, int((size.y - offset.y) / (1.5 * radius)) + 2)
		var x0 = max(0, int((-offset.x) / hex_w()) - 1)
		var x1 = min(editor.map_w, int((size.x - offset.x) / hex_w()) + 2)
		var corners = []
		for k in 6:
			var a = deg_to_rad(60 * k - 30)
			corners.append(Vector2(cos(a), sin(a)) * radius)
		var text_size = int(clamp(radius * 0.55, 7, 16))
		for y in range(y0, y1):
			for x in range(x0, x1):
				var c = Vector2i(x, y)
				var ch = editor.grid[y][x]
				var p = center(c)
				var pts = PackedVector2Array()
				for k in 6:
					pts.append(p + corners[k] * 0.97)
				var color = COLORS.get(ch, Color(0.3, 0.3, 0.3))
				if ch in PROPS and editor.owners.has(c) and editor.owners[c] < nations.size():
					color = Nations.get_color(nations[editor.owners[c]])
				draw_colored_polygon(pts, color)
				if ch in PROPS:
					var tag = PROP_TAGS[ch]
					if radius >= 10:
						draw_string(font, p + Vector2(-radius, text_size * 0.35), tag, HORIZONTAL_ALIGNMENT_CENTER, radius * 2, text_size, Color(0, 0, 0, 0.85))
					if ch == "K":
						draw_arc(p, radius * 0.75, 0, TAU, 16, Color(1, 0.85, 0.3), 2.0)
				elif ch == "r" or ch == "B":
					draw_line(p - Vector2(0, radius * 0.8), p + Vector2(0, radius * 0.8), Color(0.3, 0.55, 0.75) if ch == "r" else Color(0.35, 0.3, 0.2), radius * 0.25)
				if editor.units.has(c):
					var u = editor.units[c]
					var uc = Nations.get_color(nations[u["slot"]]) if u["slot"] < nations.size() else Color.WHITE
					draw_circle(p, radius * 0.62, Color(0, 0, 0, 0.85))
					draw_circle(p, radius * 0.52, uc.lightened(0.25))
					if radius >= 10:
						draw_string(font, p + Vector2(-radius, text_size * 0.35), ROLE_TAGS[u["role"]], HORIZONTAL_ALIGNMENT_CENTER, radius * 2, text_size, Color.BLACK)
		# Hover outline.
		var mouse = get_local_mouse_position()
		var hc = cell_at(mouse)
		if hc != null:
			var p = center(hc)
			var size_n = editor.brush_size if editor.tool == "paint" else 1
			for yy in range(hc.y - size_n, hc.y + size_n + 1):
				for xx in range(hc.x - size_n - 1, hc.x + size_n + 2):
					var cc = Vector2i(xx, yy)
					if editor.inside(cc) and editor.hex_dist(cc, hc) < size_n:
						var q = center(cc)
						var outline = PackedVector2Array()
						for k in 7:
							outline.append(q + corners[k % 6])
						draw_polyline(outline, UIStyle.ACCENT, 2.0)

	func _notification(what):
		if what == NOTIFICATION_RESIZED and editor:
			fit()
		if what == NOTIFICATION_MOUSE_EXIT:
			painting = false
			panning = false

	func _process(_delta):
		if get_global_rect().has_point(get_global_mouse_position()):
			queue_redraw()
