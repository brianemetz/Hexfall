extends Node2D

@onready var tilemap = $TileMapLayer
@onready var highlights = $HighlightLayer
@onready var turn_label = $UI/TurnLabel
@onready var unit_info = $UI/UnitInfo
@onready var end_turn_button = $UI/EndTurnButton

const UNIT_SCENE = preload("res://Unit.tscn")
const HUD_SCRIPT = preload("res://Scripts/UI/hud.gd")
const CAMERA_SCRIPT = preload("res://Scripts/UI/camera_controller.gd")
const CURSOR_SCRIPT = preload("res://Scripts/UI/hex_cursor.gd")
const COMMAND_MENU_SCRIPT = preload("res://Scripts/UI/command_menu.gd")
const FOG_SCRIPT = preload("res://Scripts/Game/fog_of_war.gd")
const AI_SCRIPT = preload("res://Scripts/Game/ai_player.gd")
const PAUSE_MENU_SCRIPT = preload("res://Scripts/UI/pause_menu.gd")
const BATTLE_REPORT_SCRIPT = preload("res://Scripts/UI/battle_report.gd")
const SOUND_SCRIPT = preload("res://Scripts/Game/sound_manager.gd")
const BOARD_SCRIPT = preload("res://Scripts/View3D/board_3d.gd")
const TUTORIAL_SCRIPT = preload("res://Scripts/Game/tutorial.gd")
const COMBAT_SCENE_SCRIPT = preload("res://Scripts/View3D/combat_scene.gd")
const CAMERA_3D_SCRIPT = preload("res://Scripts/View3D/camera_rig_3d.gd")
const PROPERTY_SCENE = preload("res://property.tscn")
const Property = preload("res://property.gd")

# Combat tuning (placeholder balance values).
const DAMAGE_SCALE = 0.55
const REPAIR_PER_TURN = 20
const DIG_IN_BONUS = 20          # extra defense % while dug in

# Set up from the scenario (Data/scenarios) and the main menu choices.
var scenario = {}
var nations = []             # turn order, one per player slot
var controllers = {}         # nation -> "human" or "ai"
var teams = {}               # nation -> team number (same number = allies)
var eliminated = []          # nations knocked out of the game
var original_capitals = {}   # nation -> [cells] it started with

var current_side = "USA"
var turn_number = 1
var winner = ""
var funds = {}
var properties = {}          # Vector2i cell -> Property node
var had_capital = {}         # nation -> true if it started with a capital
var game_over = false
var ai_running = false       # true while the computer plays its turn

var hud
var camera                    # 2D camera, or the 3D camera rig
var board = null              # Board3D when the 3D view is on
var combat_scene = null       # battle close-up panel (3D view only)
var use_3d = false
var hex_cursor: Node2D
var hovered_cell = null
var fog
var ai
var pause_menu
var sound
var command_menu

# What a click on the map means right now:
#   "idle"   nothing selected
#   "menu"   unit selected, command menu open (green hexes / red targets
#            can also be clicked directly as a shortcut)
#   "move"   choosing where to move
#   "attack" choosing what to attack
var mode = "idle"
var face_before = null      # facing to restore if a FACE order is cancelled
var production_menu: PopupMenu
var weapon_menu: PopupMenu
var last_combat = {}

signal combat_happened(info)
# A hex's wrecks, craters or smoke changed (see BATTLE MARKS). After a
# save is loaded it fires once with BATTLE_MARKS_ALL.
signal battle_marks_changed(cell: Vector2i)
var production_cell = null   # factory hex the open menu is building at


func _ready():
	GameSettings.load_and_apply()
	scenario = ScenarioLoader.load_scenario(GameSession.scenario_id)
	if scenario.is_empty():
		GameSession.reset_defaults()
		scenario = ScenarioLoader.load_scenario("sandbox")

	setup_players()
	ScenarioLoader.apply_map(scenario, tilemap)

	create_extra_ui()
	create_properties()
	setup_units()
	for unit in get_units():
		if not unit.has_meta("facing"):
			face_nearest_enemy(unit)
	for nation in nations:
		stats_for(nation)
	record_round()

	var slots = scenario.get("slots", [])
	for i in nations.size():
		var nation = nations[i]
		var start_funds = int(scenario.get("starting_funds", 1000))
		if i < slots.size() and slots[i].has("funds"):
			start_funds = int(slots[i]["funds"])
		funds[nation] = start_funds + int(Nations.get_modifier(nation, "starting_funds_add", 0))
		# Hard: computer enemies of a human start richer; Easy: poorer.
		if is_ai(nation) and has_human_enemy(nation):
			funds[nation] = int(round(funds[nation] * (0.85 + 0.15 * GameSettings.difficulty + (0.1 if GameSettings.difficulty == 2 else 0.0))))
		original_capitals[nation] = []
		for prop in properties.values():
			if prop.nation == nation and prop.property_type == "Capital":
				original_capitals[nation].append(prop.hex_position)
		had_capital[nation] = not original_capitals[nation].is_empty()

	current_side = nations[0]
	climate = detect_climate()
	weather_rng.randomize()
	combat_rng.randomize()
	if scenario.has("weather") and GameSession.weather:
		weather = str(scenario["weather"])
	create_camera()
	ai = AI_SCRIPT.new(self)

	if GameSession.load_path != "":
		var path = GameSession.load_path
		GameSession.load_path = ""
		if SaveSystem.apply_to_world(self, path):
			resume_loaded_game()
			return

	announce_objective()
	show_weather()
	if weather != "clear":
		announce_weather()
	start_tutorial()
	start_turn()


# Training scenarios carry a list of lessons ("tutorial").
func start_tutorial():
	if not scenario.has("tutorial") or is_ai(nations[0]):
		return
	var coach = TUTORIAL_SCRIPT.new()
	coach.name = "Tutorial"
	coach.setup(self, scenario["tutorial"])
	hud.add_child(coach)


# After loading a save: no income or upkeep, just pick up where it was.
func resume_loaded_game():
	weather_round = turn_number
	show_weather()
	update_fog()
	update_turn_display()
	hud.log_message("Game loaded", hud.TEXT_DIM)
	hud.show_banner(Nations.get_display_name(current_side).to_upper() + "  -  TURN " + str(turn_number) + "   ·   " + Nations.get_doctrine_name(current_side).to_upper(), hud.nation_color(current_side))
	if is_ai(current_side):
		run_ai_turn.call_deferred()
	else:
		focus_camera_on_side(current_side)


# Nations and controllers come from the main menu (GameSession);
# any slot it did not fill uses the scenario's default.
func setup_players():
	var slots = scenario.get("slots", [])
	var chosen = []
	for i in slots.size():
		var nation = slots[i]["default_nation"]
		var controller = slots[i].get("default_controller", "human")
		var team = int(slots[i].get("team", i))
		if i < GameSession.players.size():
			nation = GameSession.players[i]["nation"]
			controller = GameSession.players[i]["controller"]
			team = int(GameSession.players[i].get("team", team))
		nations.append(nation)
		controllers[nation] = controller
		teams[nation] = team
		var doctrine = 0
		if i < GameSession.players.size():
			doctrine = int(GameSession.players[i].get("doctrine", 0))
		chosen.append({ "nation": nation, "doctrine": doctrine })
	Nations.apply_choices(chosen)


# Nations on the same team are allies: they cannot attack each other or
# take each other's property, they share what they can see, they can pass
# through each other's units, and they win together.
func are_allies(a, b) -> bool:
	if a == b:
		return true
	return teams.has(a) and teams.has(b) and teams[a] == teams[b]


func is_enemy(a, b) -> bool:
	return not are_allies(a, b) and a != Nations.NEUTRAL and b != Nations.NEUTRAL and a != "" and b != ""


func team_name(nation) -> String:
	var members = nations.filter(func(n): return are_allies(n, nation))
	return " & ".join(members.map(func(n): return Nations.get_display_name(n)))


# Difficulty only changes computer players that fight a human (computer
# allies of the player are never weakened).
func has_human_enemy(nation) -> bool:
	return nations.any(func(n): return not is_ai(n) and is_enemy(n, nation))


func is_ai(nation) -> bool:
	return controllers.get(nation, "human") == "ai"


# Scenario units: either keep the ones placed in the editor ("scene"),
# or spawn the list from the scenario file.
func setup_units():
	var units_data = scenario.get("units", "scene")
	var slots = scenario.get("slots", [])

	if typeof(units_data) != TYPE_ARRAY:
		for unit in get_units():
			unit.set_hex(tilemap.local_to_map(unit.position), tilemap)
			# Map the editor's nation onto whoever plays that slot.
			for i in slots.size():
				if slots[i]["default_nation"] == unit.nation:
					var replacement = UnitCatalog.get_unit_for_role(nations[i], UnitCatalog.get_role(unit.unit_name))
					# Re-apply even for the same nation, so the chosen doctrine counts.
					if replacement != "":
						unit.apply_catalog(replacement)
					else:
						unit.nation = nations[i]
					break
		return

	for unit in get_units():
		unit.remove_from_group("units")
		unit.queue_free()

	for entry in units_data:
		var nation = nations[int(entry["slot"])]
		var type_name = ""
		# A scenario may name an exact unit; fall back to the role if the
		# nation playing that slot does not field it.
		if entry.has("unit") and UnitCatalog.has_type(entry["unit"]) and UnitCatalog.get_data(entry["unit"]).get("nation", "") == nation:
			type_name = entry["unit"]
		else:
			type_name = UnitCatalog.get_unit_for_role(nation, entry["role"])
		if type_name == "":
			push_warning(nation + " has no unit for role " + entry["role"])
			continue
		var unit = spawn_unit(type_name, ScenarioLoader.cell_from(entry["cell"]))
		# Aircraft can start landed ("altitude": 0) or at another layer.
		if entry.has("altitude") and unit.is_flying():
			unit.altitude = clampi(int(entry["altitude"]), 0, unit.max_altitude)
			update_over_water(unit)
		load_scenario_cargo(unit, entry.get("cargo", []))


# Scenario units can start with cargo: troops in a transport helicopter,
# aircraft aboard a carrier. Each entry is a unit name or a role.
func load_scenario_cargo(unit, cargo: Array):
	for item in cargo:
		if unit.cargo.size() >= unit.cargo_capacity():
			return
		var type_name = str(item)
		if not UnitCatalog.has_type(type_name) or UnitCatalog.get_data(type_name).get("nation", "") != unit.nation:
			type_name = ""
			for t in UnitCatalog.get_units_for_role(unit.nation, str(item)):
				var d = UnitCatalog.get_data(t)
				if unit.carrier_capacity > 0 and (d.get("carrier_ops", false) or d.get("icon", "") == "rotary") and not d.has("transport"):
					type_name = t
				elif unit.transport_capacity > 0 and d.get("can_capture", false):
					type_name = t
				elif is_sealift(unit) and d.get("category", "") == "ground" and type_name == "":
					type_name = t
			if type_name == "":
				continue
		var passenger = spawn_unit(type_name, unit.hex_position)
		var entry = SaveSystem.unit_state(passenger)
		entry["ready"] = true
		unit.cargo.append(entry)
		passenger.remove_from_group("units")
		passenger.queue_free()


# ------------------------------------------------------------
# SCENARIO EVENTS (campaign story)
# ------------------------------------------------------------
# "events": [{ "turn": 3, "slot": 0, "speaker": "...", "role": "...",
#   "nation_slot": 2, "text": "...", "units": [{unit/role, cell, slot}],
#   "funds": [[slot, amount]] }]
# An event fires at the start of the given turn for the given slot
# (default: the first player). Units arrive as reinforcements; they
# skip a cell that is taken and use the nearest free one.

var fired_events = {}


func run_scenario_events():
	var events = scenario.get("events", [])
	for i in events.size():
		var ev = events[i]
		if fired_events.has(i):
			continue
		var slot = int(ev.get("slot", 0))
		if slot >= nations.size() or nations[slot] != current_side or int(ev.get("turn", 1)) != turn_number:
			continue
		fired_events[i] = true
		for u in ev.get("units", []):
			var owner_slot = int(u.get("slot", 0))
			if owner_slot >= nations.size() or nations[owner_slot] in eliminated:
				continue
			var nation = nations[owner_slot]
			var type_name = ""
			if u.has("unit") and UnitCatalog.has_type(u["unit"]) and UnitCatalog.get_data(u["unit"]).get("nation", "") == nation:
				type_name = u["unit"]
			else:
				type_name = UnitCatalog.get_unit_for_role(nation, str(u.get("role", "infantry")))
			var cell = free_cell_near(ScenarioLoader.cell_from(u["cell"]), UnitCatalog.get_data(type_name).get("move_type", "foot") if type_name != "" else "foot")
			if type_name == "" or cell == null:
				continue
			var unit = spawn_unit(type_name, cell)
			face_nearest_enemy(unit)
			load_scenario_cargo(unit, u.get("cargo", []))
		for f in ev.get("funds", []):
			if int(f[0]) < nations.size():
				funds[nations[int(f[0])]] += int(f[1])
		if ev.has("text"):
			var who = ""
			if ev.has("nation_slot") and int(ev["nation_slot"]) < nations.size():
				who = nations[int(ev["nation_slot"])]
			hud.show_radio(str(ev.get("speaker", "")), str(ev.get("role", "")), str(ev["text"]), who)
	update_fog()
	update_turn_display()


func free_cell_near(cell, move_type: String):
	var seen = { cell: true }
	var queue = [cell]
	while not queue.is_empty():
		var c = queue.pop_front()
		if tilemap.get_cell_source_id(c) != -1 and get_unit_at(c) == null and get_terrain_cost(c, move_type) < TerrainDatabase.IMPASSABLE:
			return c
		if seen.size() > 80:
			break
		for n in get_neighbors(c):
			if not seen.has(n):
				seen[n] = true
				queue.append(n)
	return null


func spawn_unit(type_name, cell):
	var unit = UNIT_SCENE.instantiate()
	unit.apply_catalog(type_name)
	$Units.add_child(unit)
	unit.set_hex(cell, tilemap)
	update_over_water(unit)
	return unit


# Called at the start of every side's turn (and once at game start).
func start_turn():
	fog.clear_reveals()
	for sub in revealed_subs.keys():
		if not is_instance_valid(sub) or sub.nation == current_side:
			revealed_subs.erase(sub)
	update_weather()
	start_of_turn_upkeep(current_side)
	collect_income(current_side)
	update_fog()
	update_turn_display()
	hud.show_banner(Nations.get_display_name(current_side).to_upper() + "  -  TURN " + str(turn_number) + "   ·   " + Nations.get_doctrine_name(current_side).to_upper(), hud.nation_color(current_side))
	print("Current Turn: ", current_side)
	var limit = int(scenario.get("turn_limit", 0))
	if limit > 0 and current_side == nations[0]:
		var left = limit - turn_number + 1
		hud.log_message(str(left) + (" turn" if left == 1 else " turns") + " left", Color(1, 0.85, 0.3) if left <= 3 else hud.TEXT_DIM)

	run_scenario_events()

	if is_ai(current_side):
		run_ai_turn.call_deferred()
	else:
		play_sound("turn")
		focus_camera_on_side(current_side)
		# Hot-seat: hide the screen until the next player is ready.
		var humans = nations.filter(func(n): return not is_ai(n) and not n in eliminated)
		if humans.size() > 1:
			hud.show_handoff(Nations.get_display_name(current_side), hud.nation_color(current_side), away_reports.get(current_side, []))
		away_reports[current_side] = []


func run_ai_turn():
	if game_over or ai_running:
		return
	ai_running = true
	end_turn_button.disabled = true
	await ai.play_turn(current_side)
	ai_running = false
	if not game_over:
		end_turn_button.disabled = false
		end_turn()


# Smoothly pan to a unit, if the player can see it.
func focus_camera_on(unit):
	if camera == null or not is_instance_valid(unit) or not unit.visible:
		return
	var tween = create_tween()
	tween.tween_property(camera, "focus" if use_3d else "position", unit.position if use_3d else unit.global_position, 0.25)
	tween.tween_callback(camera.clamp_to_map)


# At the start of a human turn, look at that side's capital (or a unit).
func focus_camera_on_side(nation):
	if camera == null:
		return
	for prop in properties.values():
		if prop.nation == nation and prop.property_type == "Capital":
			camera.center_on(prop.global_position)
			return
	for unit in get_units():
		if unit.nation == nation:
			camera.center_on(unit.global_position)
			return


# The HUD, hex cursor and factory build menu are made in code,
# so world_map.tscn does not need editing.
func create_extra_ui():
	# The old labels are replaced by the HUD.
	turn_label.visible = false
	unit_info.visible = false

	# See-through movement overlay so the terrain stays readable.
	highlights.modulate = Color(1, 1, 1, 0.55)

	hud = HUD_SCRIPT.new()
	hud.name = "HUD"
	$UI.add_child(hud)
	hud.adopt_end_turn_button(end_turn_button)

	command_menu = COMMAND_MENU_SCRIPT.new()
	command_menu.name = "CommandMenu"
	hud.add_child(command_menu)
	command_menu.command_chosen.connect(_on_command_chosen)
	# Attack forecast / unit intel by the mouse, and floating damage numbers.
	hud.setup_battle_info(self)

	fog = FOG_SCRIPT.new()
	fog.name = "FogOfWar"
	add_child(fog)
	move_child(fog, $Units.get_index())
	fog.setup(self, GameSession.fog_of_war)

	hex_cursor = CURSOR_SCRIPT.new()
	hex_cursor.name = "HexCursor"
	hex_cursor.visible = false
	add_child(hex_cursor)
	move_child(hex_cursor, $Units.get_index())

	sound = SOUND_SCRIPT.new()
	sound.name = "Sound"
	add_child(sound)

	pause_menu = PAUSE_MENU_SCRIPT.new()
	pause_menu.name = "PauseMenu"
	pause_menu.setup(self)
	$UI.add_child(pause_menu)
	hud.menu_pressed.connect(pause_menu.toggle)

	production_menu = PopupMenu.new()
	production_menu.name = "ProductionMenu"
	production_menu.id_pressed.connect(_on_production_chosen)
	$UI.add_child(production_menu)

	weapon_menu = PopupMenu.new()
	weapon_menu.name = "WeaponMenu"
	weapon_menu.id_pressed.connect(_on_weapon_chosen)
	$UI.add_child(weapon_menu)


# ------------------------------------------------------------
# INPUT
# ------------------------------------------------------------

# _unhandled_input only receives clicks the UI did not use,
# so clicking End Turn no longer also counts as a map click.
func _unhandled_input(event):

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		pause_menu.toggle()
		return

	if combat_scene != null and combat_scene.playing:
		return

	if game_over or ai_running or pause_menu.visible:
		return

	if event is InputEventMouseButton and event.pressed:

		if event.button_index == MOUSE_BUTTON_LEFT:
			var cell = get_mouse_cell()
			if cell != null:
				handle_cell_click(cell)

		elif event.button_index == MOUSE_BUTTON_RIGHT:
			# Right-click steps back: target choice -> menu -> nothing.
			var selected_unit = get_selected_unit()
			if selected_unit and mode == "face":
				cancel_facing(selected_unit)
				open_command_menu(selected_unit)
			elif selected_unit and (mode == "move" or mode == "attack" or mode == "unload"):
				open_command_menu(selected_unit)
			else:
				deselect_all_units()

	elif event is InputEventMouseMotion:
		var hover_cell = get_mouse_cell()
		update_hover(hover_cell)
		if mode == "face" and hover_cell != null and get_selected_unit():
			aim_facing(get_selected_unit(), hover_cell)

	elif event is InputEventKey and event.pressed and not event.echo:

		# Enter = End Turn (temporary shortcut).
		if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			end_turn()
		elif event.keycode == KEY_M:
			var now_muted = SOUND_SCRIPT.toggle_mute()
			hud.log_message("Sound " + ("off" if now_muted else "on"), hud.TEXT_DIM)


func handle_cell_click(cell):

	print("--------------------")
	print("Cell: ", cell)

	var terrain = get_terrain_name(cell)
	print("Terrain: ", terrain, "  Movement Cost: ", get_terrain_cost(cell))

	var clicked_unit = get_visible_unit_at(cell)
	if clicked_unit:
		print("Occupied by: ", clicked_unit.unit_name)

	var selected_unit = get_selected_unit()

	# Nothing selected yet: select a unit, or interact with a property.
	if selected_unit == null:
		if clicked_unit == null and properties.has(cell):
			handle_property_click(properties[cell])
		else:
			check_unit_selection(cell)
		return

	match mode:
		"face":
			aim_facing(selected_unit, cell)
			face_before = null
			play_sound("click")
			open_command_menu(selected_unit)
			return

		"move":
			if cell != selected_unit.hex_position and selected_unit.reachable_cells.has(cell):
				move_unit_to_cell(selected_unit, cell)
			else:
				open_command_menu(selected_unit)
			return

		"unload":
			if unload_cells(selected_unit).has(cell):
				unload_to(selected_unit, cell)
				highlights.clear()
				after_action(selected_unit)
			else:
				open_command_menu(selected_unit)
			return

		"attack":
			if clicked_unit and can_attack(selected_unit, clicked_unit):
				begin_attack(selected_unit, clicked_unit)
			else:
				open_command_menu(selected_unit)
			return

	# Menu open: clicks on the map work as shortcuts.

	# Clicked the selected unit again: deselect it.
	if clicked_unit == selected_unit:
		deselect_all_units()
		return

	# Clicked another of our own units: switch selection.
	if clicked_unit and clicked_unit.nation == current_side:
		check_unit_selection(cell)
		return

	# Clicked an enemy: attack if it is in range.
	if clicked_unit and are_allies(clicked_unit.nation, selected_unit.nation):
		update_unit_info(clicked_unit)
		return
	if clicked_unit and clicked_unit.nation != selected_unit.nation:
		if can_attack(selected_unit, clicked_unit):
			begin_attack(selected_unit, clicked_unit)
		else:
			play_sound("error")
			print("Target out of range or cannot attack now")
		return

	# Clicked a green hex: move there.
	if can_move(selected_unit) and cell != selected_unit.hex_position and selected_unit.reachable_cells.has(cell):
		move_unit_to_cell(selected_unit, cell)
		return

	deselect_all_units()


# ------------------------------------------------------------
# COMMANDS (radial menu)
# ------------------------------------------------------------

func open_command_menu(unit):
	mode = "menu"
	update_unit_info(unit)
	show_unit_options(unit)
	command_menu.open_for(unit, get_commands(unit))


func get_commands(unit):
	var prop = properties.get(unit.hex_position)
	return [
		{ "id": "move", "label": "MOVE", "enabled": can_move(unit),
			"hint": "Move this unit (1 AP, once per turn)" },
		{ "id": "attack", "label": "ATTACK", "enabled": has_targets(unit),
			"hint": "Attack an enemy in range (1 AP, once per turn)" },
		{ "id": "capture", "label": "CAPTURE", "enabled": can_capture_now(unit),
			"hint": "Infantry only: take this property (1 AP per turn of progress)" },
		{ "id": "load", "label": "BOARD", "enabled": can_board_now(unit), "hidden": unit.category != "ground",
			"hint": "Board a landed transport helicopter (infantry) or a landing ship in the shallows or a port (any ground unit) next to this unit (1 AP)" },
		{ "id": "unload", "label": "UNLOAD", "enabled": can_unload_now(unit), "hidden": unit.transport_capacity <= 0,
			"hint": cargo_hint(unit) },
		{ "id": "climb", "label": "TAKE OFF" if unit.is_flying() and unit.altitude == 0 else "CLIMB", "enabled": can_change_altitude(unit, 1), "hidden": not unit.is_flying(),
			"hint": altitude_hint(unit, 1) },
		{ "id": "dive", "label": "LAND" if unit.is_flying() and unit.altitude == 1 and not is_water_cell(unit.hex_position) else "DESCEND", "enabled": can_change_altitude(unit, -1), "hidden": not unit.is_flying(),
			"hint": altitude_hint(unit, -1) },
		{ "id": "embark", "label": "LAND ON CARRIER", "enabled": can_embark_now(unit), "hidden": not (unit.is_flying() and unit.carrier_ops),
			"hint": "Land on a friendly carrier next to this aircraft. Aboard, it is repaired and resupplied like at an airport" },
		{ "id": "launch", "label": "LAUNCH", "enabled": can_launch_now(unit), "hidden": unit.carrier_capacity <= 0,
			"hint": carrier_hint(unit) },
		{ "id": "submerge", "label": "SURFACE" if unit.submerged else "DIVE", "enabled": can_toggle_dive(unit), "hidden": not unit.is_submarine,
			"hint": "Surface: hit like a ship, seen by everyone. Dive: only anti-submarine weapons can hit it and enemies need sonar close by to find it" },
		{ "id": "dig_in", "label": "DIG IN", "enabled": unit.category == "ground" and unit.action_points > 0 and not is_water_cell(unit.hex_position),
			"hint": "+" + str(get_dig_in_bonus(unit.nation)) + "% defense until your next turn (ends this unit's turn)" },
		{ "id": "face", "label": "FACE", "enabled": not unit.is_done(),
			"hint": "Turn the unit to face a direction (free). Point with the mouse and click" },
		{ "id": "wait", "label": "WAIT", "enabled": unit.action_points > 0,
			"hint": "End this unit's turn" },
	]


func _on_command_chosen(command_id):
	var unit = get_selected_unit()
	if unit == null:
		return
	play_sound("click")

	match command_id:
		"move":
			mode = "move"
			command_menu.close()
			show_unit_options(unit, true, false)
			hud.log_message("Choose where to move (right-click to cancel)", hud.TEXT_DIM)
		"attack":
			mode = "attack"
			command_menu.close()
			show_unit_options(unit, false, true)
			hud.log_message("Choose a target (right-click to cancel)", hud.TEXT_DIM)
		"capture":
			do_capture(unit)
			after_action(unit)
		"load":
			board_transport(unit)
		"unload":
			begin_unload(unit)
		"embark":
			embark_on_carrier(unit)
		"launch":
			begin_unload(unit)
		"submerge":
			toggle_dive(unit)
			after_action(unit)
		"climb":
			change_altitude(unit, 1)
			after_action(unit)
		"dive":
			change_altitude(unit, -1)
			after_action(unit)
		"dig_in":
			unit.set_fortified(true)
			unit.finish_turn()
			hud.log_message(unit.unit_name + " digs in", hud.nation_color(unit.nation))
			after_action(unit)
		"face":
			mode = "face"
			command_menu.close()
			highlights.clear()
			face_before = unit.get_meta("facing") if unit.has_meta("facing") else null
			hud.log_message("Point to choose a facing, click to confirm (right-click to cancel)", hud.TEXT_DIM)
		"wait":
			unit.finish_turn()
			after_action(unit)


# After a command: reopen the menu if the unit can still act.
func after_action(unit):
	if game_over:
		return
	# The computer does not use the menu.
	if is_ai(unit.nation):
		return
	if is_instance_valid(unit) and unit.is_in_group("units") and not unit.is_done():
		open_command_menu(unit)
	else:
		deselect_all_units()


# ------------------------------------------------------------
# FACING
# ------------------------------------------------------------
# A unit's facing is stored as metadata on the Unit: "facing" is the
# heading in the 3D view's convention (radians, 0 = up the map, toward -y),
# snapped to the six hex directions. "facing_serial" goes up on every
# order so the 3D view knows to turn the model, even to the same angle.

func aim_facing(unit, cell):
	var dir = tilemap.map_to_local(cell) - unit.position
	if dir.length() < 1.0:
		return
	set_unit_facing(unit, atan2(-dir.x, -dir.y))


func set_unit_facing(unit, angle):
	# Pointy-top hexes: neighbours lie at 30 + 60k degrees in this convention.
	var step = PI / 3.0
	var snapped = round((angle - PI / 6.0) / step) * step + PI / 6.0
	unit.set_meta("facing", wrapf(snapped, -PI, PI))
	unit.set_meta("facing_serial", int(unit.get_meta("facing_serial", 0)) + 1)


# New units (and scenario units at the start) face the closest enemy,
# or the closest enemy property when no enemy unit is around.
# `seen` (optional) limits it to enemy units standing in those cells.
func face_nearest_enemy(unit, seen = null):
	var best = null
	var best_d = 1 << 30
	for other in get_units():
		if other != unit and is_enemy(other.nation, unit.nation) and (seen == null or seen.has(other.hex_position)):
			var d = hex_distance(other.hex_position, unit.hex_position)
			if d < best_d and d > 0:
				best_d = d
				best = other.hex_position
	if best == null:
		for prop in properties.values():
			if is_enemy(prop.nation, unit.nation):
				var d = hex_distance(prop.hex_position, unit.hex_position)
				if d < best_d and d > 0:
					best_d = d
					best = prop.hex_position
	if best == null:
		return
	var dir = tilemap.map_to_local(best) - tilemap.map_to_local(unit.hex_position)
	set_unit_facing(unit, atan2(-dir.x, -dir.y))


func cancel_facing(unit):
	if face_before != null:
		set_unit_facing(unit, face_before)
	elif unit.has_meta("facing"):
		unit.remove_meta("facing")
		unit.set_meta("facing_serial", int(unit.get_meta("facing_serial", 0)) + 1)
	face_before = null


# ------------------------------------------------------------
# AIR LAYERS
# ------------------------------------------------------------
# Aircraft fly at one of these layers. Changing layer costs no AP, up to
# two steps per turn (take off and climb, or descend and land).
#   LANDED   Helicopters on any flat land hex, jets only on an Airport.
#            Cannot move or attack; hit like armor by ground weapons.
#            No fuel burn, and resupplied on its own property.
#   SURFACE  Helicopters hovering over water: under the radar, so SAMs
#            (range 2+) cannot lock on. Cannot move from here.
#   LOW      1 fuel per hex. Hit by everything; SAMs do 15% less
#            (terrain masking). Full damage against the ground.
#   MEDIUM   1.5 fuel per hex. Guns, MGs and short-range MANPADS (range 1)
#            do 40% less. 10% less damage against the ground. Vision +1.
#   HIGH     Jets only. 2 fuel per hex. Range-1 ground weapons cannot
#            reach it. 30% less damage against the ground (bombers
#            excepted). Vision +2.
# Air-to-air: 25% less damage per layer of difference.

const HELI_LANDING = ["Plain", "Road", "Desert", "Wasteland", "Snowfield", "Capital", "City", "Factory", "Airport", "Port", "Bridge"]
const WATER_TERRAIN = ["River", "Lake", "Shallows", "DeepSea"]

func is_water_cell(cell) -> bool:
	return get_terrain_name(cell) in WATER_TERRAIN


# Keep the unit's "over water" flag in step with where it is.
func update_over_water(unit):
	if unit.is_flying():
		unit.over_water = is_water_cell(unit.hex_position)


# Can this aircraft go down to layer 0 where it is now?
func can_set_down(unit) -> bool:
	var terrain = get_terrain_name(unit.hex_position)
	if unit.is_helicopter:
		return terrain in HELI_LANDING or terrain in WATER_TERRAIN
	return terrain == "Airport"


func can_change_altitude(unit, direction: int) -> bool:
	if not unit.is_flying() or unit.altitude_steps_left <= 0:
		return false
	if unit.action_points <= 0 and unit.altitude > 0:
		return false
	var target = unit.altitude + direction
	if target < 0 or target > unit.max_altitude:
		return false
	if unit.altitude == 0 and direction > 0 and is_grounded():
		return false
	if target == 0 and not can_set_down(unit):
		return false
	# The layer it moves into must be free (aircraft stack by layer).
	var target_layer = 0 if target == 0 and not unit.over_water else maxi(target, 1)
	var other = get_unit_at(unit.hex_position, target_layer)
	if other != null and other != unit:
		return false
	return true


func altitude_name_for(unit, layer: int) -> String:
	if layer == 0:
		return "SURFACE" if is_water_cell(unit.hex_position) else "LANDED"
	return unit.ALTITUDE_NAMES[clampi(layer, 0, 3)]


func altitude_hint(unit, direction: int) -> String:
	if not unit.is_flying():
		return ""
	var target = clampi(unit.altitude + direction, 0, unit.max_altitude)
	if unit.altitude == 0 and direction > 0 and is_grounded():
		return "Grounded by the " + weather_info()["name"].to_lower()
	if target == 0 and not can_set_down(unit):
		return "Cannot land here (" + ("flat land or water" if unit.is_helicopter else "airports only") + ")"
	var name = altitude_name_for(unit, target)
	var verb = "Take off to" if unit.altitude == 0 and direction > 0 else ("Land" if target == 0 and name == "LANDED" else ("Climb to" if direction > 0 else "Descend to"))
	var text = verb + (" " + name if verb != "Land" else "")
	if target > 0:
		text += " (" + str(unit.ALTITUDE_FUEL[target]).trim_suffix(".0") + " fuel per hex)"
	return text + "  ·  free, " + str(unit.altitude_steps_left) + " change(s) left"


func change_altitude(unit, direction: int):
	if not can_change_altitude(unit, direction):
		return
	unit.altitude += direction
	unit.altitude_steps_left -= 1
	unit.has_changed_altitude = true
	update_over_water(unit)
	unit.refresh_look()
	if not unit.has_moved:
		unit.reachable_cells = get_reachable_hexes(unit)
	var text = unit.unit_name + " "
	if unit.altitude == 0:
		text += "lands" if not unit.over_water else "drops to the surface"
	elif direction > 0 and unit.altitude == 1:
		text += "takes off"
	else:
		text += ("climbs" if direction > 0 else "descends") + " to " + unit.get_altitude_name()
	print(text)
	hud.log_message(text, hud.nation_color(unit.nation))
	play_sound("altitude")
	update_fog()


# Damage multiplier from flight layers (1.0 when nobody is flying).
func altitude_factor(attacker, defender, weapon: int) -> float:
	var factor = 1.0
	if defender.is_airborne():
		if attacker.is_flying():
			factor *= 1.0 - 0.25 * abs(attacker.altitude - defender.altitude)
		else:
			var reach = attacker.get_weapon_range(weapon).y
			if defender.altitude == 1 and reach >= 2:
				factor *= 0.85
			elif defender.altitude == 2 and reach <= 1:
				factor *= 0.6
	elif defender.is_landed():
		factor *= 1.2       # parked aircraft are easy prey
	elif attacker.is_flying():
		var bomber = UnitCatalog.get_role(attacker.unit_name) == "bomber"
		if attacker.altitude == 2:
			factor *= 0.9
		elif attacker.altitude >= 3 and not bomber:
			factor *= 0.7
	return factor


# Layers that put a target out of reach of a weapon.
func altitude_blocks(attacker, defender, weapon: int) -> bool:
	# Landed aircraft cannot fight at all.
	if attacker.is_landed():
		return true
	if not defender.is_airborne() or attacker.is_flying():
		return false
	var reach = attacker.get_weapon_range(weapon).y
	# HIGH: out of reach of guns and MANPADS.
	if defender.altitude >= 3 and reach <= 1:
		return true
	# SURFACE: under the radar, SAMs cannot lock on.
	if defender.altitude == 0 and reach >= 2:
		return true
	return false


func can_move(unit):
	if unit.action_points <= 0 or unit.has_moved or unit.fuel <= 0:
		return false
	# Aircraft on the ground (or hovering at the surface) take off first.
	if unit.is_flying() and unit.altitude == 0:
		return false
	# Artillery-type units cannot move after firing.
	if unit.has_attacked and not unit.move_and_fire:
		return false
	return true


func can_capture_now(unit):
	var prop = properties.get(unit.hex_position)
	return (
		prop != null
		and (unit.can_capture or unit.mech_capture)
		and unit.action_points > 0
		and not unit.has_captured
		and not are_allies(prop.nation, unit.nation)
	)


func do_capture(unit):
	var prop = properties[unit.hex_position]
	unit.has_captured = true
	unit.spend_action()

	var previous_owner = prop.nation
	var captured = false
	if unit.mech_capture and prop.capturing_nation != unit.nation:
		# Vehicles start a capture one turn behind infantry.
		prop.capturing_nation = unit.nation
		prop.capture_left = prop.capture_max + 1
	for i in max(1, int(Nations.get_modifier(unit.nation, "capture_power", 1))):
		if prop.advance_capture(unit.nation):
			captured = true
			break
	if captured:
		stats_for(unit.nation)["captured"] += 1
		if previous_owner in nations:
			stats_for(previous_owner)["properties_lost"] += 1
		compute_territory()
		if previous_owner in nations and is_enemy(previous_owner, unit.nation) and not is_ai(previous_owner):
			play_sound("alert")
		if previous_owner in nations:
			note_for(previous_owner, Nations.get_display_name(unit.nation) + " captured your " + prop.property_type.to_lower())
	if captured and can_hear_cells([prop.hex_position]):
		play_sound("capture")
		hud.log_message(unit.nation + " captured a " + prop.property_type + " at " + str(prop.hex_position), hud.nation_color(unit.nation))
		check_victory()
	else:
		hud.log_message(unit.unit_name + " capturing " + prop.property_type + ": " + str(prop.capture_left) + " turn(s) left", hud.nation_color(unit.nation))


# ------------------------------------------------------------
# SUPPLY
# ------------------------------------------------------------
# At the start of each turn units are resupplied automatically:
#   Own base                 1.5 x supply  (heal, fuel, ammo): ground units
#                            on any property, landed jets at airports,
#                            landed helicopters on any property, ships at ports
#   Own territory            0.5 x supply  (heal, fuel, ammo) for ground units
#                            and landed helicopters on other hexes
#   Supply truck / tanker    1.0 x supply to every unit next to it
#                            (fuel and ammo; tankers fuel only; no repairs)
# 1.0 supply = the nation's repair amount in HP (20 by default) plus
# 40% of the unit's fuel and ammo.
const SUPPLY_FRACTION = 0.4
const PROPERTY_SUPPLY = 1.5      # on a base that serves the unit
const TERRITORY_SUPPLY = 0.5     # anywhere else inside own territory
const TERRITORY_RADIUS = 3       # hexes around each property (capital +1)
const VEHICLE_SUPPLY = 1.0


func property_supply_factor(_prop) -> float:
	return PROPERTY_SUPPLY


# Territory: every hex within TERRITORY_RADIUS of an owned property
# belongs to the owner of the nearest one (hexes equally near two
# different nations stay neutral). Rebuilt each turn and on capture.
var territory = {}

func compute_territory():
	territory = {}
	var owned = properties.values().filter(func(p): return p.nation != Nations.NEUTRAL and p.nation != "")
	if owned.is_empty():
		return
	for cell in tilemap.get_used_cells():
		var best = 999
		var owner = ""
		for prop in owned:
			var reach = TERRITORY_RADIUS + (1 if prop.property_type == "Capital" else 0)
			var d = hex_distance(cell, prop.hex_position)
			if d > reach:
				continue
			if d < best:
				best = d
				owner = prop.nation
			elif d == best and owner != prop.nation:
				owner = "-"
		if owner != "" and owner != "-":
			territory[cell] = owner


func territory_of(cell) -> String:
	return territory.get(cell, "")


# Adds `factor` supply to a unit. Returns true if anything changed.
func give_supply(unit, factor: float, heal: bool, ammo: bool) -> bool:
	var changed = false
	var hp_before = unit.hp
	if heal and unit.hp < unit.max_hp:
		unit.hp = min(unit.hp + int(round(get_repair_amount(unit.nation) * factor)), unit.max_hp)
		changed = true
	if unit.fuel < unit.max_fuel:
		unit.fuel = min(unit.fuel + int(ceil(unit.max_fuel * SUPPLY_FRACTION * factor)), unit.max_fuel)
		changed = true
	if ammo:
		if unit.ammo < unit.max_ammo:
			unit.ammo = min(unit.ammo + int(ceil(unit.max_ammo * SUPPLY_FRACTION * factor)), unit.max_ammo)
			changed = true
		for i in unit.extra_ammo.size():
			var top = unit.get_weapon_max_ammo(i + 1)
			if int(unit.extra_ammo[i]) < top:
				unit.extra_ammo[i] = min(int(unit.extra_ammo[i]) + int(ceil(top * SUPPLY_FRACTION * factor)), top)
				changed = true
	if changed:
		unit.queue_redraw()
		var viewer = get_fog_viewer() if get_fog_viewer() != "" else current_side
		if hud and is_unit_visible_to(unit, viewer):
			hud.pop_number(unit.hex_position, ("+" + str(unit.hp - hp_before) + " HP") if unit.hp > hp_before else "RESUPPLIED", Color(0.45, 0.9, 0.5), 15)
	return changed


# Who a supply vehicle can serve: trucks serve ground units and landed
# helicopters; tankers serve aircraft in the air.
func can_serve(provider, unit) -> bool:
	if unit == provider or unit.nation != provider.nation:
		return false
	if hex_distance(provider.hex_position, unit.hex_position) != 1:
		return false
	match provider.supply_kind:
		"ground":
			return unit.category == "ground" or (unit.is_helicopter and unit.is_landed())
		"air":
			return provider.is_airborne() and unit.is_airborne()
		"naval":
			return unit.category == "naval"
	return false


func run_supply(nation):
	var served = 0
	var cut_off = 0
	var repaired = false
	for unit in get_units():
		if unit.nation != nation:
			continue
		var prop = properties.get(unit.hex_position)
		var factor = 0.0
		if prop and prop.nation == nation and can_resupply(prop, unit):
			factor = property_supply_factor(prop)
		elif territory_of(unit.hex_position) == nation and (unit.category == "ground" or (unit.is_helicopter and unit.is_landed())):
			if is_encircled(unit):
				cut_off += 1
			else:
				factor = TERRITORY_SUPPLY
		if factor > 0.0:
			var hurt = unit.hp < unit.max_hp
			if give_supply(unit, factor, true, true):
				served += 1
				repaired = repaired or hurt
	for provider in get_units():
		if provider.nation != nation or provider.supply_kind == "":
			continue
		for unit in get_units():
			if can_serve(provider, unit) and give_supply(unit, VEHICLE_SUPPLY, false, provider.supply_kind in ["ground", "naval"]):
				served += 1
	if served > 0:
		print(nation, ": ", served, " unit(s) resupplied")
	if served > 0 and not (fog.enabled and is_ai(nation)):
		hud.log_message(str(served) + " unit(s) resupplied", hud.nation_color(nation))
		play_sound("supply")
	if repaired and can_hear_cells([]):
		play_sound("repair")
	if cut_off > 0 and not (fog.enabled and is_ai(nation)):
		hud.log_message(str(cut_off) + " unit(s) encircled and cut off from supply", hud.nation_color(nation))


# ------------------------------------------------------------
# TRANSPORT HELICOPTERS
# ------------------------------------------------------------
# Infantry boards a landed transport next to it; the transport flies
# them and sets them down next to it after landing. Unloaded troops act
# on the next turn. If the transport is shot down, its cargo is lost.

func transports_near(unit) -> Array:
	var result = []
	for other in get_units():
		if other.nation != unit.nation or other.transport_capacity <= other.cargo.size() \
				or hex_distance(other.hex_position, unit.hex_position) != 1:
			continue
		if is_sealift(other):
			# Landing ships take any ground unit, from the shallows or a port.
			if unit.category == "ground" and at_landing_spot(other):
				result.append(other)
		elif other.is_landed() and unit.can_capture:
			result.append(other)
	return result


func can_board_now(unit) -> bool:
	return unit.category == "ground" and unit.action_points > 0 and not transports_near(unit).is_empty()


# ------------------------------------------------------------
# LANDING SHIPS
# ------------------------------------------------------------
# A landing ship is a naval transport ("transport" slots on a ship). It
# loads ground units of any kind standing next to it and sets them down
# on any hex next to it they can enter, but only while it sits in
# Shallows or a Port. Ground units can also wade through Shallows on
# their own, slowly (see TerrainDatabase) and with no cover.
const LANDING_TERRAIN = ["Shallows", "Port"]

func is_sealift(unit) -> bool:
	return unit.category == "naval" and unit.transport_capacity > 0


func at_landing_spot(unit) -> bool:
	return get_terrain_name(unit.hex_position) in LANDING_TERRAIN


func board_transport(unit):
	var options = transports_near(unit)
	if options.is_empty():
		return
	var transport = options[0]
	transport.cargo.append(SaveSystem.unit_state(unit))
	hud.log_message(unit.unit_name + " boards " + transport.unit_name, hud.nation_color(unit.nation))
	print(unit.unit_name, " boards ", transport.unit_name)
	unit.remove_from_group("units")
	unit.queue_free()
	transport.refresh_look()
	update_fog()
	deselect_all_units()


func unload_cells(transport) -> Array:
	var cells = []
	var move_type = "foot"
	if is_sealift(transport) and not transport.cargo.is_empty():
		var t = str(transport.cargo[0].get("type", ""))
		move_type = str(UnitCatalog.get_data(t).get("move_type", "tracked")) if UnitCatalog.has_type(t) else "tracked"
	for cell in get_neighbors(transport.hex_position):
		if tilemap.get_cell_source_id(cell) == -1 or get_unit_at(cell, 1 if transport.carrier_capacity > 0 else 0) != null:
			continue
		# Carriers launch aircraft into any free hex; troops need ground.
		if transport.carrier_capacity <= 0 and get_terrain_cost(cell, move_type) >= TerrainDatabase.IMPASSABLE:
			continue
		cells.append(cell)
	return cells


func can_unload_now(unit) -> bool:
	if unit.transport_capacity <= 0 or unit.cargo.is_empty():
		return false
	if is_sealift(unit):
		return at_landing_spot(unit) and not unload_cells(unit).is_empty()
	return unit.is_landed() and not unload_cells(unit).is_empty()


func cargo_hint(unit) -> String:
	if unit.transport_capacity <= 0:
		return ""
	var names = unit.cargo.map(func(e): return str(e.get("type", "?")))
	var text = "Carrying " + str(unit.cargo.size()) + "/" + str(unit.transport_capacity)
	if not names.is_empty():
		text += ": " + ", ".join(names)
	if is_sealift(unit):
		return text + ". Move into shallows or a port, then unload onto the shore next to the ship"
	return text + ". Land, then unload next to the helicopter"


func begin_unload(unit):
	mode = "unload"
	command_menu.close()
	highlights.clear()
	for cell in unload_cells(unit):
		highlights.set_cell(cell, 0, Vector2i(0, 0))
	if unit.carrier_capacity > 0:
		hud.log_message("Choose where to launch " + str(next_launch(unit).get("type", "the aircraft")) + " (right-click to cancel)", hud.TEXT_DIM)
	else:
		hud.log_message("Choose where to set " + str(unit.cargo[0].get("type", "the troops")) + " down (right-click to cancel)", hud.TEXT_DIM)


func unload_to(transport, cell) -> Object:
	if transport.cargo.is_empty() or not cell in unload_cells(transport):
		return null
	if transport.carrier_capacity > 0:
		return launch_to(transport, cell)
	var entry = transport.cargo.pop_front()
	var unit = spawn_unit(entry["type"], cell)
	SaveSystem.apply_state(unit, entry)
	unit.hex_position = cell
	unit.set_hex(cell, tilemap)
	unit.finish_turn()
	transport.refresh_look()
	hud.log_message(transport.unit_name + " sets down " + unit.unit_name, hud.nation_color(transport.nation))
	print(transport.unit_name, " sets down ", unit.unit_name, " at ", cell)
	update_fog()
	return unit


# ------------------------------------------------------------
# AIRCRAFT CARRIERS
# ------------------------------------------------------------
# Helicopters, and jets marked carrier_ops, land on a friendly carrier
# next to them. Aboard they are repaired and resupplied like at an
# airport (1.5) at the start of each of the carrier's turns, and are
# ready to fly again. LAUNCH puts one into a hex next to the carrier at
# LOW altitude; an aircraft that spent a full turn aboard can act at once.

func carriers_near(unit) -> Array:
	var result = []
	for other in get_units():
		if other.nation == unit.nation and other.carrier_capacity > other.cargo.size() \
				and hex_distance(other.hex_position, unit.hex_position) == 1:
			result.append(other)
	return result


func can_embark_now(unit) -> bool:
	return unit.is_flying() and unit.carrier_ops and unit.action_points > 0 \
		and unit.altitude <= 1 and not carriers_near(unit).is_empty()


func embark_on_carrier(unit):
	var options = carriers_near(unit)
	if options.is_empty():
		return
	var carrier = options[0]
	var entry = SaveSystem.unit_state(unit)
	entry["ready"] = false
	carrier.cargo.append(entry)
	hud.log_message(unit.unit_name + " lands on " + carrier.unit_name, hud.nation_color(unit.nation))
	print(unit.unit_name, " lands on ", carrier.unit_name)
	play_sound("altitude")
	unit.remove_from_group("units")
	unit.queue_free()
	carrier.refresh_look()
	update_fog()
	deselect_all_units()


# The aircraft LAUNCH sends next: a ready one first.
func next_launch(carrier) -> Dictionary:
	for entry in carrier.cargo:
		if entry.get("ready", false):
			return entry
	return carrier.cargo[0] if not carrier.cargo.is_empty() else {}


func can_launch_now(unit) -> bool:
	return not is_grounded() and unit.carrier_capacity > 0 and not unit.cargo.is_empty() and not unload_cells(unit).is_empty()


func carrier_hint(unit) -> String:
	if unit.carrier_capacity <= 0:
		return ""
	var names = unit.cargo.map(func(e): return str(e.get("type", "?")) + ("" if e.get("ready", false) else " (refuelling)"))
	var text = "Aircraft " + str(unit.cargo.size()) + "/" + str(unit.carrier_capacity)
	if not names.is_empty():
		text += ": " + ", ".join(names)
	return text + ". Launch one into a hex next to the carrier"


func launch_to(carrier, cell) -> Object:
	var entry = next_launch(carrier)
	if entry.is_empty():
		return null
	carrier.cargo.erase(entry)
	var unit = spawn_unit(entry["type"], cell)
	SaveSystem.apply_state(unit, entry)
	unit.set_hex(cell, tilemap)
	unit.hex_position = cell
	unit.altitude = 1
	update_over_water(unit)
	if entry.get("ready", false):
		unit.reset_turn()
	else:
		unit.finish_turn()
	carrier.refresh_look()
	hud.log_message(carrier.unit_name + " launches " + unit.unit_name, hud.nation_color(carrier.nation))
	print(carrier.unit_name, " launches ", unit.unit_name)
	play_sound("altitude")
	update_fog()
	return unit


# Start of the carrier's turn: aircraft aboard are serviced like at an
# airport and become ready to launch.
func service_carrier_aircraft(nation) -> int:
	var serviced = 0
	for carrier in get_units():
		if carrier.nation != nation or carrier.carrier_capacity <= 0:
			continue
		for entry in carrier.cargo:
			var data = UnitCatalog.get_data(entry["type"])
			var max_hp = int(data.get("hp", 100))
			var repair = int(round(get_repair_amount(nation) * PROPERTY_SUPPLY))
			entry["hp"] = min(int(entry["hp"]) + repair, max_hp)
			entry["fuel"] = min(int(entry["fuel"]) + int(ceil(int(data.get("fuel", 0)) * SUPPLY_FRACTION * PROPERTY_SUPPLY)), int(data.get("fuel", 0)))
			entry["ammo"] = min(int(entry["ammo"]) + int(ceil(int(data.get("ammo", 0)) * SUPPLY_FRACTION * PROPERTY_SUPPLY)), int(data.get("ammo", 0)))
			var extra = data.get("weapons", [])
			var ammo_list = entry.get("weapon_ammo", [])
			for i in min(extra.size(), ammo_list.size()):
				var full = int(extra[i].get("ammo", 0))
				ammo_list[i] = min(int(ammo_list[i]) + int(ceil(full * SUPPLY_FRACTION * PROPERTY_SUPPLY)), full)
			entry["ready"] = true
			serviced += 1
	return serviced


# ------------------------------------------------------------
# SUBMARINES
# ------------------------------------------------------------
# A submerged submarine is hit as "sub": only torpedoes, depth charges
# and other anti-submarine weapons reach it. Enemies find it only when
# one of their units is next to it, or a sonar unit (ASW ships,
# submarines, naval helicopters) is within its sonar radius. A sub that
# fires is revealed until the end of the turn.

var revealed_subs = {}   # subs that fired: seen by everyone until their next turn


func can_toggle_dive(unit) -> bool:
	return unit.is_submarine and unit.altitude_steps_left > 0 and (unit.action_points > 0 or not unit.has_moved)


func toggle_dive(unit):
	if not can_toggle_dive(unit):
		return
	unit.submerged = not unit.submerged
	unit.altitude_steps_left -= 1
	hud.log_message(unit.unit_name + (" dives" if unit.submerged else " surfaces"), hud.nation_color(unit.nation))
	print(unit.unit_name, " dives" if unit.submerged else " surfaces")
	play_sound("altitude")
	update_fog()


func sub_detected(sub, nation) -> bool:
	for unit in get_units():
		if not are_allies(unit.nation, nation) or unit == sub:
			continue
		var d = hex_distance(unit.hex_position, sub.hex_position)
		if d <= 1 or (d <= unit.sonar and not unit.is_landed()):
			return true
	return false


# True for an enemy submarine that is submerged and not found by sonar.
func is_hidden_sub(unit, nation) -> bool:
	if not (unit.is_submarine and unit.submerged) or are_allies(unit.nation, nation):
		return false
	if revealed_subs.has(unit) or (fog and unit in fog.revealed_units):
		return false
	return not sub_detected(unit, nation)


func create_camera():
	# The 3D view needs a real renderer; headless runs (tests) stay 2D.
	use_3d = GameSession.view_3d and DisplayServer.get_name() != "headless"
	if use_3d:
		create_3d_view()
		return
	camera = CAMERA_SCRIPT.new()
	camera.name = "Camera"
	add_child(camera)
	camera.make_current()
	camera.setup_for_map(tilemap)


# 3D view: the rules keep using the 2D nodes, which are hidden; Board3D
# draws everything in 3D from them.
func create_3d_view():
	board = BOARD_SCRIPT.new()
	board.name = "Board3D"
	add_child(board)
	board.setup(self)

	camera = CAMERA_3D_SCRIPT.new()
	camera.name = "Camera3DRig"
	add_child(camera)
	camera.setup_for_map(tilemap, board)

	tilemap.visible = false
	highlights.visible = false
	$Units.visible = false
	get_node("Properties").visible = false
	fog.visible = false
	hex_cursor.self_modulate = Color(1, 1, 1, 0)
	command_menu.screen_position_of = func(unit): return camera.screen_position(board.unit_anchor(unit))

	combat_scene = COMBAT_SCENE_SCRIPT.new()
	combat_scene.name = "CombatScene"
	add_child(combat_scene)
	combat_happened.connect(_on_combat_for_scene)


# Battle close-up after an attack, when a human side is involved (or when
# only computers are playing and you are watching).
func _on_combat_for_scene(info):
	if not close_up_will_play(info.get("attacker_nation", ""), info.get("defender_nation", "")):
		return
	combat_scene.play(info)


# True when an attack between these two sides gets the battle close-up.
# The close-up then plays the gunfire and blasts in step with its pictures,
# so attack_unit() and destroy_unit() stay quiet.
func close_up_will_play(attacker_nation, defender_nation) -> bool:
	if combat_scene == null or not use_3d or not GameSession.battle_scenes:
		return false
	var any_human = nations.any(func(n): return not is_ai(n))
	return not (any_human and is_ai(attacker_nation) and is_ai(defender_nation))


# The computer waits for the close-up to finish before its next move.
func wait_for_combat_scene():
	while combat_scene != null and combat_scene.playing:
		await get_tree().process_frame


func play_fire_role(role):
	if sound and sound.has_method("play_fire"):
		sound.play_fire(role)
	else:
		play_sound("fire")


# Battle close-up sounds: a weapon by kind ("cannon", "missile", ...) and an
# impact sized by its blast.
func play_weapon(kind, role):
	if sound and sound.has_method("play_weapon"):
		sound.play_weapon(kind, role)
	else:
		play_fire_role(role)


func play_impact(blast, wet):
	if sound and sound.has_method("play_impact"):
		sound.play_impact(blast, wet)
	else:
		play_sound("hit")


# The hex under the mouse, or null.
func get_mouse_cell():
	if use_3d:
		return camera.get_mouse_cell(tilemap)
	return tilemap.local_to_map(tilemap.get_local_mouse_position())


# Move the hex cursor and show the terrain card for the hovered hex.
func update_hover(cell):
	if cell == hovered_cell:
		return
	hovered_cell = cell

	if cell == null or tilemap.get_cell_source_id(cell) == -1:
		hex_cursor.visible = false
		return

	hex_cursor.visible = true
	hex_cursor.position = tilemap.map_to_local(cell)
	hud.show_terrain(get_terrain_info(cell))


# Terrain card info. Move cost is for the selected unit's move type
# (tracked armor if nothing is selected).
func get_terrain_info(cell):
	var selected_unit = get_selected_unit()
	var move_type = selected_unit.move_type if selected_unit else "tracked"
	var terrain = get_terrain_name(cell)
	var info = {
		"terrain": terrain,
		"cost": get_terrain_cost(cell, move_type),
		"defense": TerrainDatabase.get_defense_bonus(terrain) + (WRECK_COVER if has_battle_cover(cell) else 0),
		"property": properties.get(cell),
		"move_type": move_type,
		"costs": {},
		"high_ground": terrain in HIGH_GROUND,
	}
	# Nothing selected: what the hex costs every kind of unit.
	if selected_unit == null:
		for kind in ["foot", "wheeled", "tracked", "naval"]:
			info["costs"][kind] = get_terrain_cost(cell, kind)
	var m = battle_marks.get(cell)
	if m != null and has_battle_cover(cell):
		var parts = []
		if not m["wrecks"].is_empty():
			parts.append(str(m["wrecks"].size()) + (" wreck" if m["wrecks"].size() == 1 else " wrecks"))
		if m["craters"] > 0:
			parts.append(str(m["craters"]) + (" crater" if m["craters"] == 1 else " craters"))
		info["marks"] = ", ".join(parts) + ": +" + str(WRECK_COVER) + "% cover, -" + str(int(round(WRECK_ATTACK_PENALTY * 100))) + "% attack"
	return info


# ------------------------------------------------------------
# SELECTION
# ------------------------------------------------------------

func get_units():
	return get_tree().get_nodes_in_group("units")


func check_unit_selection(cell):

	var unit = get_visible_unit_at(cell)

	if unit == null:
		deselect_all_units()
		return

	if unit.nation != current_side:
		print("Wrong side: it is ", current_side, "'s turn")
		update_unit_info(unit)
		return

	if unit.is_done():
		print(unit.unit_name, " has already finished this turn")
		update_unit_info(unit)
		return

	deselect_all_units()

	unit.toggle_selection()
	play_sound("select")
	open_command_menu(unit)


func deselect_all_units():

	for unit in get_units():
		unit.deselect()

	highlights.clear()
	mode = "idle"
	if command_menu:
		command_menu.close()

	hud.clear_unit()


func get_selected_unit():

	for unit in get_units():
		if unit.selected:
			return unit

	return null


# Show where the unit can move (green hexes) and which
# enemies it can attack right now (tinted red).
func show_unit_options(unit, show_moves := true, show_targets := true):

	highlights.clear()
	unit.reachable_cells = {}

	if show_moves and can_move(unit):
		unit.reachable_cells = get_reachable_hexes(unit)

		for cell in unit.reachable_cells.keys():
			highlights.set_cell(cell, 0, Vector2i(0, 0))

	for other in get_units():
		other.show_as_target(show_targets and can_attack(unit, other))


# ------------------------------------------------------------
# MOVEMENT
# ------------------------------------------------------------

func move_unit_to_cell(unit, target_cell):

	if not can_move(unit):
		print(unit.unit_name, " cannot move now")
		return

	if not unit.reachable_cells.has(target_cell):
		print("Out of Range")
		return

	var path = get_move_path(unit, target_cell)

	# Fog of war: a hidden enemy on the path stops the move one hex short
	# and springs a surprise attack (after the move below).
	var stop_index = path.size() - 1
	var ambusher = null
	for i in range(1, path.size()):
		var occupant = get_unit_at(path[i], layer_of(unit))
		if occupant and not are_allies(occupant.nation, unit.nation):
			stop_index = i - 1
			ambusher = occupant
			hud.log_message("Ambush! " + unit.unit_name + " ran into a hidden " + occupant.unit_name, Color(1, 0.6, 0.3))
			reveal_unit(occupant)
			break
	path = path.slice(0, stop_index + 1)
	var final_cell = path[path.size() - 1]
	# The unit ends facing the way it drove in; FACE can turn it after.
	if path.size() > 1:
		var last_step = tilemap.map_to_local(path[path.size() - 1]) - tilemap.map_to_local(path[path.size() - 2])
		set_unit_facing(unit, atan2(-last_step.x, -last_step.y))

	unit.fuel = max(unit.fuel - int(ceil(unit.reachable_cells.get(final_cell, 0) * unit.fuel_per_hex())), 0)
	unit.hex_position = final_cell
	update_over_water(unit)
	unit.has_moved = true
	unit.spend_action()

	var points = []
	for cell in path:
		points.append(tilemap.map_to_local(cell))
	unit.animate_along(points)

	if can_hear_cells(path):
		if sound and sound.has_method("play_move"):
			sound.play_move(UnitCatalog.get_role(unit.unit_name))
		else:
			play_sound("move")
	print(unit.unit_name, " moved to ", final_cell)

	update_fog()
	if ambusher != null:
		unit.action_points = 0   # caught off guard: the unit's turn is over
		spring_ambush(ambusher, unit)
		if not is_instance_valid(unit) or not unit.is_in_group("units") or unit.hp <= 0:
			return
	after_action(unit)


# Cheapest-cost search (Dijkstra) from the unit's hex.
# Returns { cell: cost } for every hex the unit can end its move on, and
# stores how it got there in unit.reachable_parents (for get_path_to).
func get_reachable_hexes(unit):

	var start_cell = unit.hex_position
	# A unit cannot move further than its remaining fuel allows.
	# Aircraft burn more fuel per hex the higher they fly.
	var movement_points = min(max(unit.movement - weather_move_penalty(unit), 1), int(floor(unit.fuel / unit.fuel_per_hex())))

	var own_table = occupancy == null
	if own_table:
		occupancy = build_occupancy()
	var best_cost = { start_cell: 0 }
	var parents = {}
	# Move costs are small whole numbers, so cells wait in one bucket per
	# cost and are taken cheapest first (much faster than a sorted list).
	var buckets = []
	buckets.resize(movement_points + 1)
	for i in buckets.size():
		buckets[i] = []
	buckets[0].append(start_cell)

	for cost_now in buckets.size():
		for current_cell in buckets[cost_now]:
			if best_cost[current_cell] != cost_now:
				continue   # a cheaper way here was found later
			expand_reach(unit, current_cell, movement_points, best_cost, parents, buckets)

	# A unit cannot end its move on a hex with a unit it knows about in
	# its own layer (aircraft can stack above others).
	var reachable = {}
	var layer = layer_of(unit)
	for cell in best_cost.keys():
		var occupant = get_unit_at(cell, layer)
		if cell == start_cell or occupant == null or (not are_allies(occupant.nation, unit.nation) and not is_unit_visible_to(occupant, unit.nation)):
			reachable[cell] = best_cost[cell]

	unit.reachable_parents = parents
	if own_table:
		occupancy = null
	return reachable


# One step of the reach search: try every neighbour of `cell`.
func expand_reach(unit, cell, movement_points: int, best_cost: Dictionary, parents: Dictionary, buckets: Array):
	for neighbor in get_neighbors(cell):
		# Enemy units the player can see block the path; friendly
		# units can be passed through. Hidden enemies cause an ambush.
		# Only units in the mover's own layer get in the way.
		var occupant = get_unit_at(neighbor, layer_of(unit))
		if occupant and not are_allies(occupant.nation, unit.nation) and is_unit_visible_to(occupant, unit.nation):
			continue
		var new_cost = best_cost[cell] + get_terrain_cost(neighbor, unit.move_type)
		if new_cost > movement_points:
			continue
		if not best_cost.has(neighbor) or new_cost < best_cost[neighbor]:
			best_cost[neighbor] = new_cost
			parents[neighbor] = cell
			buckets[new_cost].append(neighbor)


# Hexes from the unit's position to target (both included).
func get_move_path(unit, target_cell):
	var path = [target_cell]
	var cell = target_cell
	while unit.reachable_parents.has(cell):
		cell = unit.reachable_parents[cell]
		path.push_front(cell)
	if path[0] != unit.hex_position:
		path.push_front(unit.hex_position)
	return path


# The six hexes touching a cell. Godot's own function is used because
# this map uses offset rows, where neighbors depend on the row.
# Terrain never changes during a battle, so neighbours and move costs
# are remembered after the first lookup (path searches ask a lot).
var neighbor_cache = {}
var move_cost_cache = {}

func get_neighbors(cell: Vector2i):
	var hit = neighbor_cache.get(cell)
	if hit == null:
		hit = tilemap.get_surrounding_cells(cell)
		neighbor_cache[cell] = hit
	return hit


# ------------------------------------------------------------
# TERRAIN
# ------------------------------------------------------------

func get_terrain_name(cell):
	return TerrainDatabase.get_terrain_name(tilemap.get_cell_source_id(cell))


func get_terrain_cost(cell, move_type = "tracked"):
	var table = move_cost_cache.get(move_type)
	if table == null:
		table = {}
		move_cost_cache[move_type] = table
	var hit = table.get(cell)
	if hit == null:
		hit = TerrainDatabase.get_move_cost(get_terrain_name(cell), move_type)
		table[cell] = hit
	return hit


# Number of hex steps between two cells on this offset-row map.
func hex_distance(a: Vector2i, b: Vector2i):

	var ac = offset_to_cube(a)
	var bc = offset_to_cube(b)

	return int((abs(ac.x - bc.x) + abs(ac.y - bc.y) + abs(ac.z - bc.z)) / 2)


# Odd rows are shifted right on this map ("odd-r" offset layout).
func offset_to_cube(cell: Vector2i) -> Vector3i:
	var q = cell.x - (cell.y - (cell.y & 1)) / 2
	var r = cell.y
	return Vector3i(q, r, -q - r)


# ------------------------------------------------------------
# COMBAT
# ------------------------------------------------------------

# While a long calculation runs (path search, the computer weighing its
# moves) the board does not change, so unit positions are looked up in
# a cell -> unit table instead of scanning every unit each time.
var occupancy = null

# STACKING: a hex holds one unit per layer. Layer 0 is the surface
# (ground units, ships, landed aircraft); layers 1-3 are the LOW, MEDIUM
# and HIGH air layers. Aircraft can stack above each other and above a
# surface unit. Tables key a cell (Vector2i, any unit, surface first) and
# a cell plus layer (Vector3i).
func layer_of(unit) -> int:
	if unit.is_flying() and unit.is_airborne():
		return maxi(int(unit.altitude), 1)
	return 0


func build_occupancy() -> Dictionary:
	var table = {}
	for unit in get_units():
		occupancy_add(table, unit, unit.hex_position)
	return table


func occupancy_add(table: Dictionary, unit, cell: Vector2i):
	var layer = layer_of(unit)
	table[Vector3i(cell.x, cell.y, layer)] = unit
	var first = table.get(cell)
	if first == null or not is_instance_valid(first) or first.hex_position != cell or layer < layer_of(first):
		table[cell] = unit


# Pretend `unit` stands on `cell` in the shared table (AI look-ahead).
# Returns what to hand back to occupancy_restore.
func occupancy_shift(unit, cell: Vector2i) -> Array:
	if occupancy == null:
		return []
	var original = unit.hex_position
	var layer = layer_of(unit)
	var saved = [original, cell, occupancy.get(original), occupancy.get(cell),
		occupancy.get(Vector3i(original.x, original.y, layer)), occupancy.get(Vector3i(cell.x, cell.y, layer))]
	occupancy.erase(Vector3i(original.x, original.y, layer))
	occupancy[Vector3i(cell.x, cell.y, layer)] = unit
	occupancy[cell] = unit
	return saved


func occupancy_restore(unit, saved: Array):
	if saved.is_empty():
		return
	var layer = layer_of(unit)
	var keys = [saved[0], saved[1], Vector3i(saved[0].x, saved[0].y, layer), Vector3i(saved[1].x, saved[1].y, layer)]
	for i in 4:
		if saved[i + 2] == null:
			occupancy.erase(keys[i])
		else:
			occupancy[keys[i]] = saved[i + 2]


# The unit on a hex. layer -1: any unit, the surface one first.
func get_unit_at(cell, layer := -1):
	if occupancy != null:
		var hit = occupancy.get(cell if layer < 0 else Vector3i(cell.x, cell.y, layer))
		return hit if hit != null and is_instance_valid(hit) and hit.is_in_group("units") else null

	var best = null
	for unit in get_units():
		if unit.hex_position == cell:
			var l = layer_of(unit)
			if layer >= 0:
				if l == layer:
					return unit
			elif best == null or l < layer_of(best):
				best = unit
	return best


# Every unit on a hex, surface first, then up through the air layers.
func get_units_at(cell) -> Array:
	var stack = get_units().filter(func(u): return u.hex_position == cell)
	stack.sort_custom(func(a, b): return layer_of(a) < layer_of(b))
	return stack


func can_attack(attacker, defender):

	if attacker.action_points <= 0 or attacker.has_attacked:
		return false

	# Artillery-type units cannot fire after moving.
	if attacker.has_moved and not attacker.move_and_fire:
		return false

	# Players can only target enemies they can see. The computer sees
	# everything except submerged submarines its sonar has not found.
	if not is_unit_visible_to(defender, attacker.nation) and (not is_ai(attacker.nation) or is_hidden_sub(defender, attacker.nation)):
		return false

	return not usable_weapons(attacker, defender).is_empty()


# Weapon numbers (0 = main, 1..4 = extras) that have ammo, can hurt the
# defender's type and reach it from where the attacker stands.
func usable_weapons(attacker, defender) -> Array:
	var result = []
	if are_allies(defender.nation, attacker.nation):
		return result
	for weapon in attacker.get_weapon_count():
		if attacker.get_weapon_ammo(weapon) <= 0:
			continue
		if in_weapon_range(attacker, defender, weapon):
			result.append(weapon)
	return result


func in_weapon_range(attacker, defender, weapon: int) -> bool:
	if attacker.get_weapon_attack(weapon, defender.get_target_class()) <= 0:
		return false
	if altitude_blocks(attacker, defender, weapon):
		return false
	var reach = attacker.get_weapon_range(weapon)
	var distance = hex_distance(attacker.hex_position, defender.hex_position)
	return distance >= reach.x and distance <= reach.y


# Range and side check with any weapon.
func in_attack_range(attacker, defender):
	if are_allies(defender.nation, attacker.nation):
		return false
	return not usable_weapons(attacker, defender).is_empty()


# Defender hits back if it survives, is not an artillery-type unit and has
# a loaded weapon that reaches the attacker. It uses its best one.
func counter_weapon(defender, attacker, defender_hp := -1) -> int:
	var hp_now = defender.hp if defender_hp < 0 else defender_hp
	if hp_now <= 0 or not defender.move_and_fire:
		return -1
	return best_weapon(defender, attacker, hp_now)


func can_counter(defender, attacker):
	return counter_weapon(defender, attacker) >= 0


func has_targets(unit):

	for other in get_units():
		if can_attack(unit, other):
			return true

	return false


# Damage = weapon vs target type, scaled by the attacker's health,
# the defender's armor and the defender's terrain.
# ------------------------------------------------------------
# HIT CHANCE AND SUB-UNITS
# ------------------------------------------------------------
# Every sub-unit still alive fires one shot, and each shot hits with a
# chance that depends on range, the target's cover (terrain, digging in),
# high ground and the weather. Each hit does a share of the unit's
# full-strength damage. Ships fire SHIP_SALVOS salvos, fewer when damaged.
# calculate_damage() gives the average result (used for previews and the
# computer's planning); roll_damage() rolls the dice for a real attack.
const BASE_HIT = 0.75            # hit chance in the open, at close range
const RANGE_PENALTY = 0.2        # hit chance lost at a weapon's longest range
const HIGH_GROUND_BONUS = 0.1    # firing down from hills or mountains
const SHIP_SALVOS = 4
const HIGH_GROUND = ["Hill", "SnowyHill", "Mountain", "Peaks", "SnowyPeaks"]
var random_hits = true           # tests turn this off for repeatable results
var combat_rng = RandomNumberGenerator.new()


func max_shots(unit) -> int:
	return unit.max_strength if unit.max_strength > 0 else SHIP_SALVOS


func shots_at(unit, at_hp: int) -> int:
	if at_hp <= 0:
		return 0
	if unit.max_strength > 0:
		return unit.strength_at(at_hp)
	return clampi(int(ceil(float(at_hp) / float(unit.max_hp) * SHIP_SALVOS - 0.001)), 1, SHIP_SALVOS)


# Chance that one shot hits, 5% to 95%.
func hit_chance(attacker, defender, weapon := 0) -> float:
	var p = BASE_HIT
	# Cover: terrain and digging in protect ground units.
	var cover = 0
	if defender.category == "ground":
		cover = TerrainDatabase.get_defense_bonus(get_terrain_name(defender.hex_position))
		if defender.fortified:
			cover += get_dig_in_bonus(defender.nation)
		if has_battle_cover(defender.hex_position):
			cover += WRECK_COVER
	p *= 1.0 - cover / 100.0
	# Range: the farther, the harder to hit.
	var reach = attacker.get_weapon_range(weapon)
	var distance = hex_distance(attacker.hex_position, defender.hex_position)
	if reach.y > 1 and distance > 1:
		p *= 1.0 - RANGE_PENALTY * float(distance - 1) / float(max(reach.y - 1, 1))
	# High ground.
	if attacker.category == "ground" and not defender.is_flying() \
			and get_terrain_name(attacker.hex_position) in HIGH_GROUND and not get_terrain_name(defender.hex_position) in HIGH_GROUND:
		p *= 1.0 + HIGH_GROUND_BONUS
	p *= weather_factor(attacker, weapon)
	return clampf(p, 0.05, 0.95)


# Damage of one hit (in HP).
func damage_per_hit(attacker, defender, weapon := 0) -> float:
	var base = attacker.get_weapon_attack(weapon, defender.get_target_class())
	var armor = 100.0 / (100.0 + defender.defense)
	var full = base * armor * DAMAGE_SCALE
	full *= combat_modifiers(attacker, defender)["mult"]
	full *= altitude_factor(attacker, defender, weapon)
	full *= veterancy_factor(attacker, defender)
	return full / float(max_shots(attacker)) / BASE_HIT


# Average damage of an attack.
func calculate_damage(attacker, defender, weapon := 0, attacker_hp := -1):
	var hp_now = attacker.hp if attacker_hp < 0 else attacker_hp
	var expected = damage_per_hit(attacker, defender, weapon) * shots_at(attacker, hp_now) * hit_chance(attacker, defender, weapon)
	return max(1, int(round(expected)))


# A real attack: every sub-unit shoots. Returns damage, hits and shots.
func roll_damage(attacker, defender, weapon := 0, attacker_hp := -1) -> Dictionary:
	var hp_now = attacker.hp if attacker_hp < 0 else attacker_hp
	var shots = shots_at(attacker, hp_now)
	var p = hit_chance(attacker, defender, weapon)
	if not random_hits:
		return { "damage": calculate_damage(attacker, defender, weapon, hp_now), "hits": int(round(shots * p)), "shots": shots, "chance": p }
	var hits = 0
	for i in shots:
		if combat_rng.randf() < p:
			hits += 1
	var damage = int(round(damage_per_hit(attacker, defender, weapon) * hits))
	if hits > 0:
		damage = max(1, damage)
	return { "damage": damage, "hits": hits, "shots": shots, "chance": p }


# Position bonuses, on top of the base damage:
#   Flanking   +10% per other friendly unit next to the target (max +30%)
#   Pincer     +20% when a direct-fire attacker hits the target from one
#              side and a friendly unit stands on the opposite side
#   Encircled  +25% when the target has no way out (see is_encircled)
#   Support    -5% per friendly unit next to the defender (max -15%)
#   Spotted    +20% for artillery when a friendly scout is within 3 hexes
#              of the target
#   Facing     direct fire into the target's side +10%, rear side +20%,
#              rear +30% (see facing_hit)
#   Wreckage   -10% for an attacker firing from a wreck or crater hex
# Aircraft neither flank nor give support, and cannot be flanked.
const FLANK_BONUS = 0.10
const FLANK_MAX = 3
const PINCER_BONUS = 0.20
const ENCIRCLED_BONUS = 0.25
const SUPPORT_BONUS = 0.05
const SUPPORT_MAX = 3
const SPOTTER_BONUS = 0.20
const SPOTTER_RANGE = 3

func combat_modifiers(attacker, defender) -> Dictionary:
	var flank = 0
	var support = 0
	var spotted = false
	var pincer = false
	var target_cell = defender.hex_position
	var indirect = not attacker.move_and_fire
	var air_fight = defender.category == "air"
	# Hexes on the far side of the target, seen from the attacker.
	var far_side = []
	if not air_fight and not indirect and attacker.category != "air":
		# The neighbour(s) pointing most directly away from the attacker.
		var dc = offset_to_cube(target_cell)
		var away = dc - offset_to_cube(attacker.hex_position)
		var best = -999999
		for n in get_neighbors(target_cell):
			var step = offset_to_cube(n) - dc
			var score = step.x * away.x + step.y * away.y + step.z * away.z
			if score > best:
				best = score
				far_side = [n]
			elif score == best:
				far_side.append(n)
	var hostile = {}
	for unit in get_units():
		if unit.hp > 0 and unit.category != "air" and not are_allies(unit.nation, defender.nation):
			hostile[unit.hex_position] = true
		if unit == attacker or unit == defender or unit.hp <= 0:
			continue
		if are_allies(unit.nation, attacker.nation):
			if indirect and unit.is_scout and hex_distance(unit.hex_position, target_cell) <= SPOTTER_RANGE:
				spotted = true
			if unit.category != "air" and not air_fight and hex_distance(unit.hex_position, target_cell) == 1:
				flank += 1
				if unit.hex_position in far_side:
					pincer = true
		elif are_allies(unit.nation, defender.nation) and not air_fight:
			if unit.category != "air" and hex_distance(unit.hex_position, target_cell) == 1:
				support += 1
	flank = min(flank, FLANK_MAX)
	support = min(support, SUPPORT_MAX)
	var encircled = is_encircled(defender, hostile)
	var mult = (1.0 + flank * FLANK_BONUS) * (1.0 - support * SUPPORT_BONUS)
	var facing = "front"
	if not air_fight and not indirect and attacker.category != "air":
		facing = facing_hit(attacker, defender)
	mult *= 1.0 + FACING_BONUS.get(facing, 0.0)
	var cluttered = attacker.category != "air" and not attacker.is_flying() and has_battle_cover(attacker.hex_position)
	if cluttered:
		mult *= 1.0 - WRECK_ATTACK_PENALTY
	if pincer:
		mult *= 1.0 + PINCER_BONUS
	if encircled:
		mult *= 1.0 + ENCIRCLED_BONUS
	if spotted:
		mult *= 1.0 + SPOTTER_BONUS
	var notes = []
	if flank > 0:
		notes.append("flank +" + str(flank * 10) + "%")
	if pincer:
		notes.append("pincer +20%")
	if encircled:
		notes.append("encircled +25%")
	if support > 0:
		notes.append("support -" + str(support * 5) + "%")
	if spotted:
		notes.append("spotted +20%")
	if FACING_BONUS.get(facing, 0.0) > 0.0:
		notes.append(FACING_NOTE[facing] + " +" + str(int(round(FACING_BONUS[facing] * 100))) + "%")
	if cluttered:
		notes.append("firing from wreckage -" + str(int(round(WRECK_ATTACK_PENALTY * 100))) + "%")
	var surprise = ambush_attacker != null and attacker == ambush_attacker
	if surprise:
		mult *= 1.0 + SURPRISE_BONUS
		notes.append("surprise attack +" + str(int(round(SURPRISE_BONUS * 100))) + "%")
	return { "mult": mult, "flank": flank, "pincer": pincer, "encircled": encircled,
		"support": support, "spotted": spotted, "facing": facing, "wreckage": cluttered,
		"surprise": surprise, "notes": notes }


# Where a direct-fire attack lands, judged from the defender's facing:
# "front", "side", "rear_side" or "rear". Units without a facing (or
# aircraft) are always hit from the front.
const FACING_BONUS = { "front": 0.0, "side": 0.10, "rear_side": 0.20, "rear": 0.30 }
const FACING_NOTE = { "side": "side", "rear_side": "rear side", "rear": "rear" }

func facing_hit(attacker, defender) -> String:
	if not defender.has_meta("facing") or not defender.category in ["ground", "naval"] or defender.is_flying():
		return "front"
	var v = tilemap.map_to_local(attacker.hex_position) - tilemap.map_to_local(defender.hex_position)
	if v.length() < 1.0:
		return "front"
	var from = atan2(-v.x, -v.y)
	var d = absf(wrapf(from - float(defender.get_meta("facing")), -PI, PI))
	if d < deg_to_rad(45):
		return "front"
	if d < deg_to_rad(105):
		return "side"
	if d < deg_to_rad(165):
		return "rear_side"
	return "rear"



# ------------------------------------------------------------
# BATTLE MARKS
# ------------------------------------------------------------
# Fighting leaves the ground scarred. A ground unit or ship destroyed on
# land leaves a wreck (and smoke for a few rounds); artillery, area
# weapons and bombers leave craters where they hit ground targets.
# Units on a marked hex get WRECK_COVER more cover but do
# WRECK_ATTACK_PENALTY less damage when they shoot from it.
#   battle_marks = { cell: { "wrecks": [ { role, nation, unit_name } ],
#                            "craters": int, "smoke": int } }
const WRECK_COVER = 10
const WRECK_ATTACK_PENALTY = 0.10
const MAX_WRECKS = 3
const MAX_CRATERS = 3
const SMOKE_ROUNDS = 3
const BATTLE_MARKS_ALL = Vector2i(-9999, -9999)
const CRATER_ROLES = ["bomber"]

var battle_marks = {}


func marks_at(cell: Vector2i) -> Dictionary:
	if not battle_marks.has(cell):
		battle_marks[cell] = { "wrecks": [], "craters": 0, "smoke": 0 }
	return battle_marks[cell]


func is_land_cell(cell: Vector2i) -> bool:
	var terrain = get_terrain_name(cell)
	return terrain != "Unknown" and not terrain in WATER_TERRAIN


func add_wreck(cell: Vector2i, unit):
	if not is_land_cell(cell):
		return
	var m = marks_at(cell)
	m["wrecks"].append({ "role": UnitCatalog.get_role(unit.unit_name), "nation": unit.nation, "unit_name": unit.unit_name })
	while m["wrecks"].size() > MAX_WRECKS:
		m["wrecks"].pop_front()
	m["smoke"] = SMOKE_ROUNDS
	battle_marks_changed.emit(cell)


func add_crater(cell: Vector2i):
	if not is_land_cell(cell):
		return
	var m = marks_at(cell)
	if m["craters"] >= MAX_CRATERS:
		return
	m["craters"] += 1
	battle_marks_changed.emit(cell)


func makes_craters(attacker, defender, weapon: int) -> bool:
	if defender.category != "ground" or defender.is_flying():
		return false
	return attacker.get_weapon_area(weapon) > 0 or not attacker.move_and_fire \
		or UnitCatalog.get_role(attacker.unit_name) in CRATER_ROLES


func has_battle_cover(cell: Vector2i) -> bool:
	var m = battle_marks.get(cell)
	return m != null and (not m["wrecks"].is_empty() or m["craters"] > 0)


# Smoke dies down one step every round.
func decay_smoke():
	for cell in battle_marks.keys():
		var m = battle_marks[cell]
		if m["smoke"] > 0:
			m["smoke"] -= 1
			battle_marks_changed.emit(cell)


# ------------------------------------------------------------
# BATTLE STATS
# ------------------------------------------------------------
# Kept per nation for the after-battle report: units built and lost,
# kills, damage, properties taken and lost, income, kills and losses by
# unit type, and a snapshot of each side's army every round.
var battle_stats = {}


func stats_for(nation) -> Dictionary:
	if not battle_stats.has(nation):
		battle_stats[nation] = {
			"built": 0, "lost": 0, "kills": 0, "spent": 0,
			"damage_dealt": 0, "damage_taken": 0,
			"captured": 0, "properties_lost": 0, "income": 0,
			"kills_by_type": {}, "losses_by_type": {}, "history": [],
		}
	return battle_stats[nation]


func record_damage(from_nation, to_nation, amount: int):
	if amount <= 0:
		return
	stats_for(from_nation)["damage_dealt"] += amount
	stats_for(to_nation)["damage_taken"] += amount


func record_loss(unit, killer := ""):
	var role = UnitCatalog.get_role(unit.unit_name)
	var lost = 1 + unit.cargo.size()
	var st = stats_for(unit.nation)
	st["lost"] += lost
	st["losses_by_type"][role] = int(st["losses_by_type"].get(role, 0)) + 1
	for item in unit.cargo:
		var cargo_role = UnitCatalog.get_role(str(item.get("type", ""))) if typeof(item) == TYPE_DICTIONARY else ""
		if cargo_role != "":
			st["losses_by_type"][cargo_role] = int(st["losses_by_type"].get(cargo_role, 0)) + 1
	if killer != "" and killer != unit.nation:
		var ks = stats_for(killer)
		ks["kills"] += lost
		ks["kills_by_type"][role] = int(ks["kills_by_type"].get(role, 0)) + 1


# Army value: what the units still standing are worth, by health.
func army_value(nation) -> int:
	var total = 0.0
	for unit in get_units():
		if unit.nation == nation and unit.max_hp > 0:
			total += UnitCatalog.get_cost(unit.unit_name) * float(unit.hp) / float(unit.max_hp)
	return int(round(total))


func record_round():
	for nation in nations:
		var history = stats_for(nation)["history"]
		var entry = {
			"turn": turn_number,
			"units": get_units().filter(func(u): return u.nation == nation).size(),
			"value": army_value(nation),
			"properties": count_properties(nation),
		}
		if not history.is_empty() and int(history[-1]["turn"]) == turn_number:
			history[-1] = entry
		else:
			history.append(entry)


func on_new_round():
	record_round()
	decay_smoke()

# ------------------------------------------------------------
# ENCIRCLEMENT
# ------------------------------------------------------------
# A ground unit is encircled when it cannot get out: starting from its
# hex, it can only reach a small pocket (fewer than POCKET_SIZE hexes)
# that holds no property of its own side. A hex is closed when it is
# off the map, impassable for the unit, held by an enemy, or covered by
# two or more enemies standing next to it. Three enemies spaced around
# a unit in the open are enough to close the ring.
# Encircled units take +25% damage and get no supply from territory.
const POCKET_SIZE = 7

func hostile_cells(nation) -> Dictionary:
	var cells = {}
	for unit in get_units():
		if unit.hp > 0 and unit.category != "air" and not are_allies(unit.nation, nation):
			cells[unit.hex_position] = true
	return cells


func is_encircled(unit, hostile = null) -> bool:
	if unit.category != "ground" or unit.is_flying():
		return false
	if hostile == null:
		hostile = hostile_cells(unit.nation)
	if hostile.is_empty():
		return false
	# Quick exit: a ring needs enemies close by.
	var near = 0
	for cell in hostile:
		if hex_distance(cell, unit.hex_position) <= 2:
			near += 1
	if near < 2:
		return false
	var pocket = { unit.hex_position: true }
	var queue = [unit.hex_position]
	while not queue.is_empty():
		var cell = queue.pop_back()
		var prop = properties.get(cell)
		if prop and prop.nation != "" and are_allies(prop.nation, unit.nation):
			return false
		for n in get_neighbors(cell):
			if pocket.has(n) or not hex_open_for(unit, n, hostile):
				continue
			pocket[n] = true
			if pocket.size() >= POCKET_SIZE:
				return false
			queue.append(n)
	return true


func hex_open_for(unit, cell, hostile: Dictionary) -> bool:
	if tilemap.get_cell_source_id(cell) == -1 or hostile.has(cell):
		return false
	if get_terrain_cost(cell, unit.move_type) >= TerrainDatabase.IMPASSABLE:
		return false
	var watchers = 0
	for n in get_neighbors(cell):
		if hostile.has(n):
			watchers += 1
			if watchers >= 2:
				return false
	return true


# Enemy units caught in an area weapon's blast around the target
# (friendly units are never hit). Aircraft are not caught.
func splash_targets(attacker, defender, weapon: int) -> Array:
	var result = []
	var area = attacker.get_weapon_area(weapon)
	if area <= 0:
		return result
	for unit in get_units():
		if unit == defender or unit.hp <= 0 or are_allies(unit.nation, attacker.nation):
			continue
		if unit.is_airborne() or unit.get_target_class() == "sub":
			continue
		if hex_distance(unit.hex_position, defender.hex_position) > area:
			continue
		if attacker.get_weapon_attack(weapon, unit.get_target_class()) <= 0:
			continue
		result.append(unit)
	return result


const SPLASH_FACTOR = 0.5

func splash_damage(attacker, unit, weapon: int) -> int:
	return max(1, int(round(calculate_damage(attacker, unit, weapon) * SPLASH_FACTOR)))


# The weapon that does the most damage to this defender (-1 if none).
# On a tie the weapon with more ammo left wins, so missiles are saved.
func best_weapon(attacker, defender, attacker_hp := -1) -> int:
	var best = -1
	var best_score = -1.0
	for weapon in usable_weapons(attacker, defender):
		var score = calculate_damage(attacker, defender, weapon, attacker_hp) + attacker.get_weapon_ammo(weapon) * 0.001
		for other in splash_targets(attacker, defender, weapon):
			score += splash_damage(attacker, other, weapon) * 0.8
		if score > best_score:
			best_score = score
			best = weapon
	return best


# Expected result of an attack, for the weapon menu:
# { damage, counter } (counter = 0 if the defender cannot hit back).
func predict_attack(attacker, defender, weapon: int) -> Dictionary:
	var damage = calculate_damage(attacker, defender, weapon)
	var defender_hp_after = max(defender.hp - damage, 0)
	var counter = 0
	var reply = counter_weapon(defender, attacker, defender_hp_after)
	if reply >= 0:
		counter = calculate_damage(defender, attacker, reply, defender_hp_after)
	return { "damage": damage, "counter": counter }


# Human attack: if more than one weapon fits, ask which one.
func begin_attack(attacker, defender):
	var weapons = usable_weapons(attacker, defender)
	if weapons.size() <= 1:
		attack_unit(attacker, defender, weapons[0] if weapons.size() == 1 else -1)
		return
	weapon_menu.clear()
	var best = best_weapon(attacker, defender)
	for i in weapons.size():
		var weapon = weapons[i]
		var p = predict_attack(attacker, defender, weapon)
		var text = attacker.get_weapon_name(weapon) + "   ~" + str(p["damage"]) + " dmg   " + str(shots_at(attacker, attacker.hp)) + " shots @ " + str(int(round(hit_chance(attacker, defender, weapon) * 100))) + "%"
		var caught = splash_targets(attacker, defender, weapon).size()
		if attacker.get_weapon_area(weapon) > 0:
			text += "   [AREA" + (" +" + str(caught) + "]" if caught > 0 else "]")
		text += "   ammo " + str(attacker.get_weapon_ammo(weapon)) + "/" + str(attacker.get_weapon_max_ammo(weapon))
		if p["counter"] > 0:
			text += "   counter " + str(p["counter"])
		if weapon == best:
			text += "   *"
		if i == 0:
			var notes = combat_modifiers(attacker, defender)["notes"]
			if not notes.is_empty():
				text += "   (" + ", ".join(notes) + ")"
		weapon_menu.add_item(text, i)
		weapon_menu.set_item_metadata(i, weapon)
	weapon_menu.set_meta("attacker", attacker)
	weapon_menu.set_meta("defender", defender)
	weapon_menu.position = Vector2i(get_viewport().get_mouse_position())
	weapon_menu.popup()


func _on_weapon_chosen(id):
	var attacker = weapon_menu.get_meta("attacker")
	var defender = weapon_menu.get_meta("defender")
	if not is_instance_valid(attacker) or not is_instance_valid(defender):
		return
	var weapon = weapon_menu.get_item_metadata(weapon_menu.get_item_index(id))
	if can_attack(attacker, defender):
		attack_unit(attacker, defender, weapon)


# SURPRISE ATTACK: a unit that blunders into a hidden enemy stops one hex
# short, loses the rest of its turn, and the hidden unit opens fire first
# with a bonus. The ambushed unit is caught off guard and cannot reply.
const SURPRISE_BONUS = 0.25
var ambush_attacker = null


func spring_ambush(hidden, mover):
	if not is_instance_valid(hidden) or not is_instance_valid(mover) or hidden.hp <= 0:
		return
	if can_hear_cells([hidden.hex_position, mover.hex_position]):
		hud.show_alert("SURPRISE ATTACK!  " + hidden.unit_name + " ambushes " + mover.unit_name, Color(1.0, 0.4, 0.3))
	var weapon = best_weapon(hidden, mover)
	if usable_weapons(hidden, mover).is_empty() or weapon < 0:
		return
	face_toward(hidden, mover.hex_position)
	ambush_attacker = hidden
	attack_unit(hidden, mover, weapon)
	ambush_attacker = null


func face_toward(unit, cell: Vector2i):
	var step = tilemap.map_to_local(cell) - tilemap.map_to_local(unit.hex_position)
	if step.length() > 0.01:
		set_unit_facing(unit, atan2(-step.x, -step.y))


func attack_unit(attacker, defender, weapon := -1):

	if weapon < 0:
		weapon = best_weapon(attacker, defender)
	if weapon < 0:
		weapon = 0

	var ambush = ambush_attacker != null and attacker == ambush_attacker
	if not ambush:
		attacker.has_attacked = true
		attacker.attacked_this_turn = true
		attacker.spend_action()

	var attacker_hp_before = attacker.hp
	var defender_hp_before = defender.hp
	var roll = roll_damage(attacker, defender, weapon)
	var damage = roll["damage"]
	attacker.spend_weapon(weapon)
	var audible = can_hear_cells([attacker.hex_position, defender.hex_position])
	if close_up_will_play(attacker.nation, defender.nation):
		audible = false        # the close-up plays these in step with the picture
	# A submarine that fires gives its position away for the rest of the turn.
	if attacker.is_submarine and attacker.submerged:
		revealed_subs[attacker] = true
	if audible:
		play_fire_sound(attacker)
	defender.take_damage(damage)
	record_damage(attacker.nation, defender.nation, defender_hp_before - defender.hp)
	if roll["hits"] > 0 and makes_craters(attacker, defender, weapon):
		add_crater(defender.hex_position)
	if audible and defender.hp > 0 and damage > 0:
		play_sound("hit")
	note_for(defender.nation, attacker.unit_name + " (" + Nations.get_display_name(attacker.nation) + ") hit your " + defender.unit_name
		+ (" - destroyed" if defender.hp <= 0 else " for " + str(damage) + ", HP " + str(defender.hp)))

	var weapon_text = " (" + attacker.get_weapon_name(weapon) + ")"
	var mods = combat_modifiers(attacker, defender)
	var notes = mods["notes"].duplicate()
	var alt = altitude_factor(attacker, defender, weapon)
	if alt < 0.999:
		notes.append("altitude -" + str(int(round((1.0 - alt) * 100))) + "%")
	var wf = weather_factor(attacker, weapon)
	if wf < 0.999:
		notes.append(weather_info()["name"].to_lower())
	if rank_of(attacker) > 0:
		notes.append(RANKS[rank_of(attacker)]["name"].to_lower() + " +" + str(rank_of(attacker) * 6) + "%")
	if rank_of(defender) > 0:
		notes.append("defender " + RANKS[rank_of(defender)]["name"].to_lower())
	var mod_text = "" if notes.is_empty() else "  [" + ", ".join(notes) + "]"
	var shot_text = "  " + str(roll["hits"]) + "/" + str(roll["shots"]) + " hit (" + str(int(round(roll["chance"] * 100))) + "%)"
	print(attacker.unit_name, " attacks ", defender.unit_name, weapon_text, " for ", damage, shot_text, ". HP left: ", defender.hp, mod_text)
	if roll["hits"] == 0:
		hud.log_message(attacker.unit_name + weapon_text + " misses " + defender.unit_name + shot_text + mod_text, hud.nation_color(attacker.nation))
	else:
		hud.log_message(attacker.unit_name + weapon_text + " hits " + defender.unit_name + " for " + str(damage) + shot_text + " (HP " + str(defender.hp) + ")" + mod_text, hud.nation_color(attacker.nation))

	# Area weapons: the blast also hits enemy units around the target.
	# Splash damage is half a direct hit, and splashed units cannot reply.
	var splashed = []
	var splash_info = []
	for other in splash_targets(attacker, defender, weapon):
		var hit = splash_damage(attacker, other, weapon)
		var hp_was = other.hp
		other.take_damage(hit)
		record_damage(attacker.nation, other.nation, hp_was - other.hp)
		splashed.append(other)
		splash_info.append({ "cell": other.hex_position, "damage": hit, "name": other.unit_name })
		print("  splash: ", other.unit_name, " takes ", hit, ". HP left: ", other.hp)
		hud.log_message("  Blast catches " + other.unit_name + " for " + str(hit) + " (HP " + str(other.hp) + ")", hud.nation_color(attacker.nation))
	if attacker.get_weapon_area(weapon) > 0 and audible:
		play_sound("explosion")
	var counter_damage = 0
	var counter_roll = {}
	var reply = counter_weapon(defender, attacker) if not attacker.expendable and not ambush else -1

	if reply >= 0:
		counter_roll = roll_damage(defender, attacker, reply)
		var counter = counter_roll["damage"]
		counter_damage = counter
		defender.spend_weapon(reply)
		if audible:
			play_fire_sound(defender)
		var hp_was = attacker.hp
		attacker.take_damage(counter)
		record_damage(defender.nation, attacker.nation, hp_was - attacker.hp)

		print(defender.unit_name, " counterattacks for ", counter, ". HP left: ", attacker.hp)
		hud.log_message("  " + defender.unit_name + " returns fire (" + defender.get_weapon_name(reply) + "): " + str(counter) + "  " + str(counter_roll["hits"]) + "/" + str(counter_roll["shots"]) + " hit (HP " + str(attacker.hp) + ")", hud.nation_color(defender.nation))

	last_combat = {
		"attacker": attacker, "defender": defender, "weapon": weapon, "reply_weapon": reply,
		"weapon_name": attacker.get_weapon_name(weapon),
		"reply_name": defender.get_weapon_name(reply) if reply >= 0 else "",
		"attacker_name": attacker.unit_name, "defender_name": defender.unit_name,
		"attacker_nation": attacker.nation, "defender_nation": defender.nation,
		"attacker_max_hp": attacker.max_hp, "defender_max_hp": defender.max_hp,
		"attacker_role": UnitCatalog.get_role(attacker.unit_name), "defender_role": UnitCatalog.get_role(defender.unit_name),
		"attacker_terrain": get_terrain_name(attacker.hex_position), "defender_terrain": get_terrain_name(defender.hex_position),
		"attacker_hp_before": attacker_hp_before, "defender_hp_before": defender_hp_before,
		"attacker_hp_after": attacker.hp, "defender_hp_after": defender.hp,
		"damage": damage, "counter": counter_damage,
		"attacker_subs": attacker.max_strength, "defender_subs": defender.max_strength,
		"area": attacker.get_weapon_area(weapon), "splash": splash_info,
		"modifiers": mods["notes"],
		"hits": roll["hits"], "shots": roll["shots"],
		"counter_hits": counter_roll.get("hits", 0), "counter_shots": counter_roll.get("shots", 0),
	}
	combat_happened.emit(last_combat)

	# Experience: both sides learn from the fight; a kill is worth more.
	if not attacker.expendable:
		give_xp(attacker, 1 + (3 if defender.hp <= 0 else 0) + splashed.filter(func(u): return u.hp <= 0).size() * 3)
	give_xp(defender, 1 + (3 if reply >= 0 and attacker.hp <= 0 else 0))

	# Explosive drones are used up by their attack.
	var drone_spent = attacker.expendable
	if attacker.expendable:
		attacker.hp = 0
	var attacker_nation = attacker.nation
	var defender_nation = defender.nation
	for unit in [defender, attacker] + splashed:
		if is_instance_valid(unit) and unit.is_in_group("units") and unit.hp <= 0:
			var killer = defender_nation if unit == attacker else attacker_nation
			if unit == attacker and drone_spent:
				killer = ""
			destroy_unit(unit, killer)

	if not check_victory() and not ambush:
		after_action(attacker)


# Hot-seat: what happened to a human player's forces while the other
# players took their turns, shown on the hand-over screen.
var away_reports = {}

func note_for(nation, text: String):
	if nation == current_side or is_ai(nation) or not nation in nations:
		return
	if not away_reports.has(nation):
		away_reports[nation] = []
	away_reports[nation].append(text)


func destroy_unit(unit, killer := ""):
	print(unit.unit_name, " destroyed")
	record_loss(unit, killer)
	if unit.category in ["ground", "naval"] and not unit.expendable:
		add_wreck(unit.hex_position, unit)
	var in_close_up = combat_scene != null and combat_scene.playing
	if can_hear_cells([unit.hex_position]) and not in_close_up:
		play_sound("explosion")
	hud.log_message(unit.unit_name + " destroyed!", Color(1, 0.6, 0.3))
	if not unit.cargo.is_empty():
		hud.log_message("  " + str(unit.cargo.size()) + " unit(s) on board lost", Color(1, 0.6, 0.3))
		unit.cargo.clear()

	# Leave the group right away so the dead unit is not found
	# by get_unit_at() before it is actually freed.
	unit.remove_from_group("units")
	unit.queue_free()
	update_fog()


# Start of a side's turn: aircraft in the air and ships burn fuel
# (aircraft that run dry crash), then bases and supply vehicles resupply.
func start_of_turn_upkeep(nation):

	for unit in get_units():
		if unit.nation != nation or unit.fuel_per_turn <= 0:
			continue
		if unit.is_landed():
			continue

		unit.fuel = max(unit.fuel - unit.fuel_per_turn, 0)

	compute_territory()
	run_supply(nation)
	# Aircraft and ships still dry after resupply are lost.
	for unit in get_units():
		if unit.nation != nation or unit.fuel > 0 or unit.fuel_per_turn <= 0 or unit.is_landed():
			continue
		if not (unit.is_airborne() or unit.category == "naval"):
			continue
		if unit.category == "naval" and properties.has(unit.hex_position):
			continue   # docked in port
		var text = "\"" + unit.unit_name + "\" ran out of fuel and crashed"
		hud.log_message(text, Color(1, 0.6, 0.3))
		if can_hear_cells([unit.hex_position]):
			hud.show_alert(text)
		destroy_unit(unit)
	var serviced = service_carrier_aircraft(nation)
	if serviced > 0 and not (fog.enabled and is_ai(nation)):
		hud.log_message(str(serviced) + " aircraft serviced aboard carriers", hud.nation_color(nation))


# Could this unit resupply at this property (once it gets there and,
# for aircraft, lands)?
func is_supply_site(prop, unit) -> bool:
	if unit.category == "air":
		return prop.property_type == "Airport" or (unit.is_helicopter and get_terrain_name(prop.hex_position) in HELI_LANDING)
	return can_resupply(prop, unit)


# Ground units resupply on any own property; aircraft only once landed
# (jets at airports, helicopters on any own property); ships at ports.
func can_resupply(prop, unit):
	if unit.category == "air":
		return unit.is_landed() and (unit.is_helicopter or prop.property_type in ["Airport", "Capital"])
	if prop.property_type == "Capital":
		return true
	match unit.category:
		"naval":
			return prop.property_type == "Port"
		_:
			return true


# ------------------------------------------------------------
# TURNS AND UI
# ------------------------------------------------------------

func end_turn():

	if game_over:
		return

	deselect_all_units()
	if not is_ai(current_side):
		play_sound("end_turn")

	# Capture progress is lost if the capturing unit left the property.
	reset_abandoned_captures(current_side)

	if check_victory():
		return

	advance_to_next_side()

	if check_turn_limit():
		return

	for unit in get_units():
		unit.reset_turn()

	start_turn()


# Next nation in turn order that is still in the game.
func advance_to_next_side():
	var index = nations.find(current_side)
	for step in nations.size():
		index += 1
		if index >= nations.size():
			index = 0
			turn_number += 1
			on_new_round()
		if not nations[index] in eliminated:
			current_side = nations[index]
			return


func update_turn_display():
	hud.set_turn(turn_number, current_side, funds.get(current_side, 0))


# ------------------------------------------------------------
# PROPERTIES, INCOME, CAPTURE
# ------------------------------------------------------------

# Put a Property on every City/Capital/Factory/Airport/Port hex.
func create_properties():
	var container = Node2D.new()
	container.name = "Properties"
	add_child(container)
	# Draw properties above the terrain but below the units.
	move_child(container, $Units.get_index())

	for cell in tilemap.get_used_cells():
		var terrain = get_terrain_name(cell)
		if not Property.is_property_type(terrain):
			continue

		var prop = PROPERTY_SCENE.instantiate()
		prop.setup(terrain, cell, tilemap, Property.NEUTRAL)
		container.add_child(prop)
		properties[cell] = prop

	for entry in scenario.get("properties", []):
		var cell = ScenarioLoader.cell_from(entry["cell"])
		if properties.has(cell):
			properties[cell].nation = nations[int(entry["slot"])]
			properties[cell].queue_redraw()

	# Real-geography maps name their towns.
	for entry in scenario.get("properties", []) + scenario.get("place_names", []):
		var cell = ScenarioLoader.cell_from(entry["cell"])
		if entry.has("name") and properties.has(cell):
			properties[cell].place_name = str(entry["name"])
			properties[cell].queue_redraw()


func count_properties(nation, type_name = ""):
	var count = 0
	for prop in properties.values():
		if prop.nation == nation and (type_name == "" or prop.property_type == type_name):
			count += 1
	return count


func collect_income(nation):
	var total = 0
	for prop in properties.values():
		if prop.nation == nation:
			total += prop.income
	total = int(round(total * Nations.get_modifier(nation, "income_mult", 1.0)))
	if is_ai(nation) and has_human_enemy(nation):
		total = int(round(total * GameSettings.AI_INCOME[GameSettings.difficulty]))

	funds[nation] = funds.get(nation, 0) + total
	stats_for(nation)["income"] += total
	print(nation, " collects ", total, " income. Funds: ", funds[nation])
	hud.log_message(nation + " collects $" + str(total) + " income", hud.nation_color(nation))


func reset_abandoned_captures(nation):
	for prop in properties.values():
		if prop.capturing_nation != nation:
			continue
		var occupant = get_unit_at(prop.hex_position, 0)
		if occupant == null or occupant.nation != nation or not (occupant.can_capture or occupant.mech_capture):
			prop.reset_capture()
			hud.log_message(prop.property_type + " capture abandoned", hud.TEXT_DIM)


func handle_property_click(prop):
	hud.show_terrain(get_terrain_info(prop.hex_position))

	if prop.nation != current_side or prop.produces == "":
		return

	open_production_menu(prop)


# ------------------------------------------------------------
# PRODUCTION
# ------------------------------------------------------------

func open_production_menu(prop):
	var options = UnitCatalog.get_buildable(current_side, prop.produces)

	if options.is_empty():
		print("No ", prop.produces, " units available yet")
		return

	production_menu.clear()
	for i in options.size():
		var type_name = options[i]
		var cost = UnitCatalog.get_cost(type_name)
		var unit_class = UnitCatalog.get_data(type_name).get("class", "")
		var year = int(UnitCatalog.get_data(type_name).get("year", 0))
		if year > 0:
			unit_class += " (" + str(year) + ")"
		production_menu.add_item(type_name + "   " + unit_class + "   $" + str(cost), i)
		production_menu.set_item_disabled(i, cost > funds[current_side])
		production_menu.set_item_metadata(i, type_name)

	production_cell = prop.hex_position
	production_menu.position = Vector2i(get_viewport().get_mouse_position())
	production_menu.popup()


func _on_production_chosen(id):
	var type_name = production_menu.get_item_metadata(id)
	build_unit(type_name, production_cell)


# Each nation may field at most this many units (scenario "unit_cap").
func can_build_more(nation) -> bool:
	var count = 0
	for unit in get_units():
		if unit.nation == nation:
			count += 1
	return count < get_unit_cap(nation)


func get_unit_cap(nation) -> int:
	return int(scenario.get("unit_cap", 40)) + int(Nations.get_modifier(nation, "unit_cap_add", 0))


func get_repair_amount(nation) -> int:
	return REPAIR_PER_TURN + int(Nations.get_modifier(nation, "repair_add", 0))


func get_dig_in_bonus(nation) -> int:
	return DIG_IN_BONUS + int(Nations.get_modifier(nation, "dig_in_add", 0))


func build_unit(type_name, cell):
	var cost = UnitCatalog.get_cost(type_name)

	if not can_build_more(current_side):
		hud.log_message("Unit limit reached (" + str(get_unit_cap(current_side)) + ")", hud.TEXT_DIM)
		return null

	if funds[current_side] < cost:
		print("Not enough funds")
		return null

	if get_unit_at(cell, 0) != null:
		print("Factory is occupied")
		return null

	var unit = spawn_unit(type_name, cell)
	face_nearest_enemy(unit)
	var st = stats_for(current_side)
	st["built"] += 1
	st["spent"] += cost
	# New aircraft start on the ground at their airfield.
	if unit.is_flying() and can_set_down(unit):
		unit.altitude = 0
	update_fog()
	if can_hear_cells([cell]):
		play_sound("build")

	# New units wait one turn before acting.
	unit.finish_turn()

	funds[current_side] -= cost
	update_turn_display()

	print("Built ", type_name, " at ", cell, ". Funds left: ", funds[current_side])
	if not (fog.enabled and is_ai(current_side)):
		hud.log_message("Built " + type_name + " for $" + str(cost), hud.nation_color(current_side))
	return unit


# ------------------------------------------------------------
# VICTORY
# ------------------------------------------------------------

# A side loses if it loses its capital, or has no units and
# nothing left to build them with.
func has_lost(nation):
	if had_capital.get(nation, false) and count_properties(nation, "Capital") == 0:
		return true

	for unit in get_units():
		if unit.nation == nation:
			return false

	for prop in properties.values():
		if prop.nation == nation and prop.produces != "":
			return false

	return true


# Knock out every nation that has lost; the game ends when one is left.
func check_victory():
	for nation in nations:
		if not nation in eliminated and has_lost(nation):
			eliminate(nation)

	# In the campaign the player's own defeat ends the mission, even if
	# allied computer forces are still fighting.
	if GameSession.campaign_chapter >= 0 and nations[0] in eliminated:
		var foes = nations.filter(func(n): return is_enemy(n, nations[0]) and not n in eliminated)
		finish_game(foes[0] if not foes.is_empty() else "")
		return true

	var alive = nations.filter(func(n): return not n in eliminated)
	if alive.any(func(n): return is_enemy(n, alive[0])):
		return false

	finish_game(alive[0] if not alive.is_empty() else "")
	return true


func finish_game(winning_nation: String):
	# With allies, a human on the winning team is named as the winner.
	for n in nations:
		if winning_nation != "" and not is_ai(n) and are_allies(n, winning_nation):
			winning_nation = n
			break
	winner = winning_nation
	game_over = true
	deselect_all_units()
	record_round()
	hud.show_game_over(winner)
	# A human who lost hears the defeat sting; otherwise the victory one.
	var humans = nations.filter(func(n): return not is_ai(n))
	if not humans.is_empty() and not humans.any(func(n): return winner != "" and are_allies(n, winner)):
		play_sound("defeat")
	else:
		play_sound("victory")
	var winner_text = team_name(winner) if winner != "" else "Nobody"
	hud.log_message("GAME OVER: " + winner_text + (" win" if nations.filter(func(n): return winner != "" and are_allies(n, winner)).size() > 1 else " wins"), Color(1, 0.85, 0.3))
	print("GAME OVER: ", winner, " wins")
	if GameSession.campaign_chapter >= 0:
		# Back to the campaign screen for the debriefing.
		GameSession.campaign_result = "win" if winner != "" and are_allies(winner, nations[0]) else "loss"
	# The after-battle report; in the campaign its button goes on to the
	# debriefing.
	get_tree().create_timer(2.0).timeout.connect(func():
		if is_inside_tree():
			show_battle_report(true))


func show_battle_report(at_end := false):
	if hud.get_node_or_null("BattleReport") != null:
		return
	var report = BATTLE_REPORT_SCRIPT.new()
	report.name = "BattleReport"
	report.setup(self, at_end)
	hud.add_child(report)


# Scenarios with "turn_limit": when that many full turns have been played,
# "on_turn_limit" decides the result for the first slot (usually the player):
# "slot0_wins" (hold out) or "slot0_loses" (ran out of time).
func check_turn_limit() -> bool:
	var limit = int(scenario.get("turn_limit", 0))
	if limit <= 0 or turn_number <= limit:
		return false
	var first = nations[0]
	if scenario.get("on_turn_limit", "slot0_loses") == "slot0_wins":
		hud.log_message(Nations.get_display_name(first) + " held out for " + str(limit) + " turns!", Color(1, 0.85, 0.3))
		finish_game(first)
	else:
		hud.log_message("Time is up.", Color(1, 0.6, 0.3))
		var others = nations.filter(func(n): return is_enemy(n, first) and not n in eliminated)
		finish_game(others[0] if not others.is_empty() else "")
	return true


# Tell the player what this scenario asks of them.
func announce_objective():
	var limit = int(scenario.get("turn_limit", 0))
	var text = str(scenario.get("objective", ""))
	if text == "" and limit > 0:
		if scenario.get("on_turn_limit", "slot0_loses") == "slot0_wins":
			text = "Hold out for " + str(limit) + " turns, or defeat the enemy."
		else:
			text = "Defeat the enemy within " + str(limit) + " turns."
	if text != "":
		hud.log_message("OBJECTIVE: " + text, Color(1, 0.85, 0.3))


# A knocked-out nation's units leave the map. Its properties go to
# whoever took its capital, or turn Neutral.
func eliminate(nation):
	eliminated.append(nation)
	hud.log_message(Nations.get_display_name(nation) + " has been defeated!", Color(1, 0.6, 0.3))

	var conqueror = Property.NEUTRAL
	for cell in original_capitals.get(nation, []):
		if properties.has(cell) and properties[cell].nation != nation:
			conqueror = properties[cell].nation

	for prop in properties.values():
		if prop.nation == nation:
			prop.nation = conqueror
			prop.reset_capture()

	for unit in get_units():
		if unit.nation == nation:
			unit.remove_from_group("units")
			unit.queue_free()


func _on_end_turn_button_pressed() -> void:
	if ai_running:
		return
	end_turn()


func update_unit_info(unit):
	hud.show_unit(unit)


# ------------------------------------------------------------
# FOG OF WAR
# ------------------------------------------------------------

# Whose eyes the screen shows: the side playing, or (during the
# computer's turn) the human player. No humans = no fog shown.
func get_fog_viewer():
	if not is_ai(current_side):
		return current_side
	for nation in nations:
		if not is_ai(nation) and not nation in eliminated:
			return nation
	return ""


var seen_enemies = {}       # enemy units the fog viewer could already see
var seen_viewer = ""


func update_fog():
	if fog:
		fog.recompute(get_fog_viewer())
		check_new_sightings()


# Alert the player when an enemy unit comes out of the fog of war.
func check_new_sightings():
	var viewer = get_fog_viewer()
	if not fog.enabled or viewer == "":
		return
	if viewer != seen_viewer:
		seen_viewer = viewer
		seen_enemies.clear()
		for unit in get_units():
			if not are_allies(unit.nation, viewer) and fog.is_visible_to(unit, viewer):
				seen_enemies[unit] = true
		return
	var spotted = false
	var now = {}
	for unit in get_units():
		if not are_allies(unit.nation, viewer) and fog.is_visible_to(unit, viewer):
			now[unit] = true
			if not seen_enemies.has(unit):
				spotted = true
	seen_enemies = now
	if spotted:
		play_sound("alert")


# On the computer's turn with fog of war on, you only hear what happens in
# hexes you can see. On your own turn, or without fog, you hear everything.
func can_hear_cells(cells: Array) -> bool:
	if fog == null or not fog.enabled or not is_ai(current_side):
		return true
	if get_fog_viewer() == "":
		return true
	for cell in cells:
		if fog.visible_cells.has(cell):
			return true
	return false


func is_unit_visible_to(unit, nation) -> bool:
	return fog == null or fog.is_visible_to(unit, nation)


func reveal_unit(unit):
	if fog:
		fog.revealed_units.append(unit)
		update_fog()


# A unit the player can click on (hidden enemies do not count).
func get_visible_unit_at(cell):
	var viewer = get_fog_viewer() if get_fog_viewer() != "" else current_side
	var stack = get_units_at(cell).filter(func(u): return is_unit_visible_to(u, viewer))
	if stack.is_empty():
		return null
	if stack.size() == 1:
		return stack[0]
	var selected = get_selected_unit()
	# In a stack: attacking picks a unit the selected one can hit...
	if selected and mode == "attack":
		for u in stack:
			if can_attack(selected, u):
				return u
	# ...clicking the selected unit's own hex steps through the stack...
	if selected and selected in stack:
		return stack[(stack.find(selected) + 1) % stack.size()]
	# ...otherwise one of ours that can still act, else the surface unit.
	for u in stack:
		if u.nation == current_side and not u.is_done():
			return u
	return stack[0]


# Weapon sound for this unit's role (falls back to the generic "fire").
func play_fire_sound(unit):
	if sound and sound.has_method("play_fire"):
		sound.play_fire(UnitCatalog.get_role(unit.unit_name))
	else:
		play_sound("fire")


func play_sound(sound_name):
	if sound:
		sound.play(sound_name)


# ------------------------------------------------------------
# WEATHER
# ------------------------------------------------------------
# Weather changes at the start of every round (when the first player's
# turn begins). The map's climate decides what can happen: temperate maps
# get rain and storms, snowy maps snow and storms, deserts sandstorms.
#   move      ground units move this many hexes less (ships 1 less in a storm)
#   air_move  flying units move this many hexes less
#   vision    everyone sees this many hexes less (minimum 1)
#   ranged    damage factor for artillery, missiles and other ranged fire
#   air       damage factor for attacks by flying units
#   grounded  aircraft cannot take off or launch from carriers
# A scenario can force one kind with "weather": "snow", or set the climate
# with "climate": "temperate" / "snow" / "desert".

const WEATHER_INFO = {
	"clear": { "name": "Clear", "move": 0, "air_move": 0, "vision": 0, "ranged": 1.0, "air": 1.0, "grounded": false },
	"rain": { "name": "Rain", "move": 1, "air_move": 0, "vision": 1, "ranged": 0.9, "air": 0.9, "grounded": false },
	"snow": { "name": "Snow", "move": 2, "air_move": 1, "vision": 1, "ranged": 0.9, "air": 0.85, "grounded": false },
	"storm": { "name": "Storm", "move": 1, "air_move": 2, "vision": 2, "ranged": 0.8, "air": 0.7, "grounded": true },
	"sandstorm": { "name": "Sandstorm", "move": 1, "air_move": 1, "vision": 2, "ranged": 0.8, "air": 0.8, "grounded": true },
}
const WEATHER_CHANGES = {
	"temperate": { "clear": { "clear": 0.65, "rain": 0.25, "storm": 0.10 }, "rain": { "clear": 0.45, "rain": 0.40, "storm": 0.15 },
		"storm": { "clear": 0.30, "rain": 0.60, "storm": 0.10 } },
	"snow": { "clear": { "clear": 0.55, "snow": 0.35, "storm": 0.10 }, "snow": { "clear": 0.35, "snow": 0.50, "storm": 0.15 },
		"storm": { "clear": 0.25, "snow": 0.65, "storm": 0.10 } },
	"desert": { "clear": { "clear": 0.82, "sandstorm": 0.18 }, "sandstorm": { "clear": 0.6, "sandstorm": 0.4 } },
}

var weather = "clear"
var climate = "temperate"
var weather_round = 1
var weather_since = 0         # round the current weather began
const WEATHER_MIN_ROUNDS = 3  # weather holds at least this many rounds before it can change
var weather_rng = RandomNumberGenerator.new()


func weather_info() -> Dictionary:
	return WEATHER_INFO.get(weather, WEATHER_INFO["clear"])


func detect_climate() -> String:
	if scenario.has("climate"):
		return str(scenario["climate"])
	var snow = 0
	var desert = 0
	var land = 0
	for cell in tilemap.get_used_cells():
		var t = get_terrain_name(cell)
		if t in WATER_TERRAIN:
			continue
		land += 1
		if t in ["Snowfield", "SnowyGrove", "SnowyHill", "SnowyPeaks"]:
			snow += 1
		elif t in ["Desert", "Wasteland"]:
			desert += 1
	if land > 0 and snow > land * 0.25:
		return "snow"
	if land > 0 and desert > land * 0.3:
		return "desert"
	return "temperate"


# Start of a round: maybe change the weather.
func update_weather():
	if turn_number == weather_round:
		return
	weather_round = turn_number
	if not GameSession.weather:
		return
	var before = weather
	if scenario.has("weather"):
		weather = str(scenario["weather"])
	else:
		# Weather settles in for a few rounds before it can change.
		if turn_number - weather_since >= WEATHER_MIN_ROUNDS:
			var table = WEATHER_CHANGES.get(climate, WEATHER_CHANGES["temperate"])
			var options = table.get(weather, table.values()[0])
			var roll = weather_rng.randf()
			for kind in options:
				roll -= options[kind]
				if roll <= 0.0:
					weather = kind
					break
	if weather != before:
		weather_since = turn_number
		announce_weather()
	show_weather()


func announce_weather():
	var info = weather_info()
	var text = "Weather: " + info["name"]
	var effects = weather_effects_text()
	if effects != "":
		text += " - " + effects
	hud.log_message(text, Color(0.6, 0.8, 1.0))
	print(text)


func weather_effects_text() -> String:
	var info = weather_info()
	var parts = []
	if info["move"] > 0:
		parts.append("ground units move " + str(info["move"]) + " less")
	if info["air_move"] > 0:
		parts.append("aircraft move " + str(info["air_move"]) + " less")
	if info["vision"] > 0:
		parts.append("vision -" + str(info["vision"]))
	if info["ranged"] < 1.0:
		parts.append("ranged fire -" + str(int(round((1.0 - info["ranged"]) * 100))) + "%")
	if info["grounded"]:
		parts.append("aircraft cannot take off")
	return ", ".join(parts)


func show_weather():
	if hud.has_method("set_weather"):
		hud.set_weather(weather_info()["name"], weather_effects_text())
	if board and board.has_method("set_weather"):
		board.set_weather(weather)


func weather_move_penalty(unit) -> int:
	var info = weather_info()
	if unit.is_flying() and unit.altitude > 0:
		return info["air_move"]
	if unit.category == "naval":
		return 1 if weather == "storm" else 0
	if unit.category == "ground":
		return info["move"]
	return 0


func weather_vision_penalty(_unit) -> int:
	return weather_info()["vision"]


func weather_factor(attacker, weapon := 0) -> float:
	var info = weather_info()
	if attacker.is_airborne():
		return info["air"]
	if not attacker.move_and_fire or attacker.get_weapon_range(weapon).y > 1:
		return info["ranged"]
	return 1.0


func is_grounded() -> bool:
	return weather_info()["grounded"]


# ------------------------------------------------------------
# VETERANCY
# ------------------------------------------------------------
# Units earn experience: 1 point for each attack they make or survive,
# 3 for each enemy they destroy. Each rank adds 6% to the damage they
# deal and takes 5% off the damage they receive.

const RANKS = [
	{ "name": "Green", "xp": 0, "stars": "" },
	{ "name": "Veteran", "xp": 4, "stars": "*" },
	{ "name": "Elite", "xp": 9, "stars": "**" },
	{ "name": "Ace", "xp": 16, "stars": "***" },
]
const RANK_ATTACK = 0.06
const RANK_DEFENSE = 0.05


func rank_of(unit) -> int:
	var rank = 0
	for i in RANKS.size():
		if int(unit.xp) >= RANKS[i]["xp"]:
			rank = i
	return rank


func veterancy_factor(attacker, defender) -> float:
	return (1.0 + rank_of(attacker) * RANK_ATTACK) * (1.0 - rank_of(defender) * RANK_DEFENSE)


func give_xp(unit, amount: int):
	if not is_instance_valid(unit) or unit.hp <= 0:
		return
	var before = rank_of(unit)
	unit.xp += amount
	var after = rank_of(unit)
	if after > before:
		var text = unit.unit_name + " is promoted to " + RANKS[after]["name"] + "!"
		hud.log_message(text, Color(1, 0.85, 0.3))
		hud.pop_number(unit.hex_position, RANKS[after]["name"].to_upper() + " " + RANKS[after]["stars"], Color(1, 0.85, 0.3), 16)
		print(text)
		if not is_ai(unit.nation):
			play_sound("capture")
