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
const SOUND_SCRIPT = preload("res://Scripts/Game/sound_manager.gd")
const BOARD_SCRIPT = preload("res://Scripts/View3D/board_3d.gd")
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
var production_menu: PopupMenu
var weapon_menu: PopupMenu
var last_combat = {}

signal combat_happened(info)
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

	for nation in nations:
		funds[nation] = int(scenario.get("starting_funds", 1000)) + int(Nations.get_modifier(nation, "starting_funds_add", 0))
		original_capitals[nation] = []
		for prop in properties.values():
			if prop.nation == nation and prop.property_type == "Capital":
				original_capitals[nation].append(prop.hex_position)
		had_capital[nation] = not original_capitals[nation].is_empty()

	current_side = nations[0]
	create_camera()
	ai = AI_SCRIPT.new(self)

	if GameSession.load_path != "":
		var path = GameSession.load_path
		GameSession.load_path = ""
		if SaveSystem.apply_to_world(self, path):
			resume_loaded_game()
			return

	start_turn()


# After loading a save: no income or upkeep, just pick up where it was.
func resume_loaded_game():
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
		if i < GameSession.players.size():
			nation = GameSession.players[i]["nation"]
			controller = GameSession.players[i]["controller"]
		nations.append(nation)
		controllers[nation] = controller
		var doctrine = 0
		if i < GameSession.players.size():
			doctrine = int(GameSession.players[i].get("doctrine", 0))
		chosen.append({ "nation": nation, "doctrine": doctrine })
	Nations.apply_choices(chosen)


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
		var type_name = UnitCatalog.get_unit_for_role(nation, entry["role"])
		if type_name == "":
			push_warning(nation + " has no unit for role " + entry["role"])
			continue
		spawn_unit(type_name, ScenarioLoader.cell_from(entry["cell"]))


func spawn_unit(type_name, cell):
	var unit = UNIT_SCENE.instantiate()
	unit.apply_catalog(type_name)
	$Units.add_child(unit)
	unit.set_hex(cell, tilemap)
	return unit


# Called at the start of every side's turn (and once at game start).
func start_turn():
	fog.clear_reveals()
	start_of_turn_upkeep(current_side)
	collect_income(current_side)
	update_fog()
	update_turn_display()
	hud.show_banner(Nations.get_display_name(current_side).to_upper() + "  -  TURN " + str(turn_number) + "   ·   " + Nations.get_doctrine_name(current_side).to_upper(), hud.nation_color(current_side))
	print("Current Turn: ", current_side)

	if is_ai(current_side):
		run_ai_turn.call_deferred()
	else:
		play_sound("turn")
		focus_camera_on_side(current_side)
		# Hot-seat with fog: hide the screen until the next player is ready.
		var humans = nations.filter(func(n): return not is_ai(n) and not n in eliminated)
		if fog.enabled and humans.size() > 1:
			hud.show_handoff(Nations.get_display_name(current_side), hud.nation_color(current_side))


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
			if selected_unit and (mode == "move" or mode == "attack"):
				open_command_menu(selected_unit)
			else:
				deselect_all_units()

	elif event is InputEventMouseMotion:
		update_hover(get_mouse_cell())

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
		"move":
			if cell != selected_unit.hex_position and selected_unit.reachable_cells.has(cell):
				move_unit_to_cell(selected_unit, cell)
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
		{ "id": "supply", "label": "SUPPLY", "enabled": can_supply_now(unit),
			"hint": "On your own property: refill fuel and ammo, repair " + str(get_repair_amount(unit.nation)) + " HP (1 AP)" },
		{ "id": "dig_in", "label": "DIG IN", "enabled": unit.category == "ground" and unit.action_points > 0,
			"hint": "+" + str(get_dig_in_bonus(unit.nation)) + "% defense until your next turn (ends this unit's turn)" },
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
		"supply":
			do_supply(unit)
			after_action(unit)
		"dig_in":
			unit.set_fortified(true)
			unit.finish_turn()
			hud.log_message(unit.unit_name + " digs in", hud.nation_color(unit.nation))
			after_action(unit)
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


func can_move(unit):
	if unit.action_points <= 0 or unit.has_moved or unit.fuel <= 0:
		return false
	# Artillery-type units cannot move after firing.
	if unit.has_attacked and not unit.move_and_fire:
		return false
	return true


func can_capture_now(unit):
	var prop = properties.get(unit.hex_position)
	return (
		prop != null
		and unit.can_capture
		and unit.action_points > 0
		and not unit.has_captured
		and prop.nation != unit.nation
	)


func can_supply_now(unit):
	var prop = properties.get(unit.hex_position)
	if prop == null or prop.nation != unit.nation or not can_resupply(prop, unit):
		return false
	if unit.action_points <= 0 or unit.has_supplied:
		return false
	return unit.fuel < unit.max_fuel or unit.ammo < unit.max_ammo or unit.hp < unit.max_hp


func do_capture(unit):
	var prop = properties[unit.hex_position]
	unit.has_captured = true
	unit.spend_action()

	var captured = false
	for i in max(1, int(Nations.get_modifier(unit.nation, "capture_power", 1))):
		if prop.advance_capture(unit.nation):
			captured = true
			break
	if captured and can_hear_cells([prop.hex_position]):
		play_sound("capture")
		hud.log_message(unit.nation + " captured a " + prop.property_type + " at " + str(prop.hex_position), hud.nation_color(unit.nation))
		check_victory()
	else:
		hud.log_message(unit.unit_name + " capturing " + prop.property_type + ": " + str(prop.capture_left) + " turn(s) left", hud.nation_color(unit.nation))


func do_supply(unit):
	unit.fuel = unit.max_fuel
	unit.ammo = unit.max_ammo
	unit.refill_extra_ammo()
	unit.hp = min(unit.hp + get_repair_amount(unit.nation), unit.max_hp)
	unit.has_supplied = true
	unit.spend_action()
	unit.queue_redraw()
	hud.log_message(unit.unit_name + " resupplied and repaired", hud.nation_color(unit.nation))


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
	if combat_scene == null or not GameSession.battle_scenes:
		return
	var attacker_nation = info.get("attacker_nation", "")
	var defender_nation = info.get("defender_nation", "")
	var any_human = nations.any(func(n): return not is_ai(n))
	if any_human and is_ai(attacker_nation) and is_ai(defender_nation):
		return
	combat_scene.play(info)


# The computer waits for the close-up to finish before its next move.
func wait_for_combat_scene():
	while combat_scene != null and combat_scene.playing:
		await get_tree().process_frame


func play_fire_role(role):
	if sound and sound.has_method("play_fire"):
		sound.play_fire(role)
	else:
		play_sound("fire")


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
	return {
		"terrain": terrain,
		"cost": get_terrain_cost(cell, move_type),
		"defense": TerrainDatabase.get_defense_bonus(terrain),
		"property": properties.get(cell),
	}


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

	# Fog of war: a hidden enemy on the path stops the move one hex short.
	var stop_index = path.size() - 1
	for i in range(1, path.size()):
		var occupant = get_unit_at(path[i])
		if occupant and occupant.nation != unit.nation:
			stop_index = i - 1
			hud.log_message("Ambush! " + unit.unit_name + " ran into a hidden " + occupant.unit_name, Color(1, 0.6, 0.3))
			reveal_unit(occupant)
			break
	path = path.slice(0, stop_index + 1)
	var final_cell = path[path.size() - 1]

	unit.fuel = max(unit.fuel - unit.reachable_cells.get(final_cell, 0), 0)
	unit.hex_position = final_cell
	unit.has_moved = true
	unit.spend_action()

	var points = []
	for cell in path:
		points.append(tilemap.map_to_local(cell))
	unit.animate_along(points)

	if can_hear_cells(path):
		play_sound("move")
	print(unit.unit_name, " moved to ", final_cell)

	update_fog()
	after_action(unit)


# Cheapest-cost search (Dijkstra) from the unit's hex.
# Returns { cell: cost } for every hex the unit can end its move on, and
# stores how it got there in unit.reachable_parents (for get_path_to).
func get_reachable_hexes(unit):

	var start_cell = unit.hex_position
	# A unit cannot move further than its remaining fuel allows.
	var movement_points = min(unit.movement, unit.fuel)

	var best_cost = { start_cell: 0 }
	var parents = {}
	var frontier = [start_cell]

	while frontier.size() > 0:

		# Take the cheapest cell found so far.
		var current_index = 0
		for i in frontier.size():
			if best_cost[frontier[i]] < best_cost[frontier[current_index]]:
				current_index = i

		var current_cell = frontier[current_index]
		frontier.remove_at(current_index)

		for neighbor in get_neighbors(current_cell):

			# Enemy units the player can see block the path; friendly
			# units can be passed through. Hidden enemies cause an ambush.
			var occupant = get_unit_at(neighbor)
			if occupant and occupant.nation != unit.nation and is_unit_visible_to(occupant, unit.nation):
				continue

			var new_cost = best_cost[current_cell] + get_terrain_cost(neighbor, unit.move_type)

			if new_cost > movement_points:
				continue

			if not best_cost.has(neighbor) or new_cost < best_cost[neighbor]:
				best_cost[neighbor] = new_cost
				parents[neighbor] = current_cell
				frontier.append(neighbor)

	# A unit cannot end its move on a hex with a unit it knows about.
	var reachable = {}
	for cell in best_cost.keys():
		var occupant = get_unit_at(cell)
		if cell == start_cell or occupant == null or (occupant.nation != unit.nation and not is_unit_visible_to(occupant, unit.nation)):
			reachable[cell] = best_cost[cell]

	unit.reachable_parents = parents
	return reachable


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
func get_neighbors(cell: Vector2i):
	return tilemap.get_surrounding_cells(cell)


# ------------------------------------------------------------
# TERRAIN
# ------------------------------------------------------------

func get_terrain_name(cell):
	return TerrainDatabase.get_terrain_name(tilemap.get_cell_source_id(cell))


func get_terrain_cost(cell, move_type = "tracked"):
	return TerrainDatabase.get_move_cost(get_terrain_name(cell), move_type)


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

func get_unit_at(cell):

	for unit in get_units():
		if unit.hex_position == cell:
			return unit

	return null


func can_attack(attacker, defender):

	if attacker.action_points <= 0 or attacker.has_attacked:
		return false

	# Artillery-type units cannot fire after moving.
	if attacker.has_moved and not attacker.move_and_fire:
		return false

	# Players can only target enemies they can see (the computer sees all).
	if not is_ai(attacker.nation) and not is_unit_visible_to(defender, attacker.nation):
		return false

	return not usable_weapons(attacker, defender).is_empty()


# Weapon numbers (0 = main, 1..4 = extras) that have ammo, can hurt the
# defender's type and reach it from where the attacker stands.
func usable_weapons(attacker, defender) -> Array:
	var result = []
	if defender.nation == attacker.nation:
		return result
	for weapon in attacker.get_weapon_count():
		if attacker.get_weapon_ammo(weapon) <= 0:
			continue
		if in_weapon_range(attacker, defender, weapon):
			result.append(weapon)
	return result


func in_weapon_range(attacker, defender, weapon: int) -> bool:
	if attacker.get_weapon_attack(weapon, defender.target_class) <= 0:
		return false
	var reach = attacker.get_weapon_range(weapon)
	var distance = hex_distance(attacker.hex_position, defender.hex_position)
	return distance >= reach.x and distance <= reach.y


# Range and side check with any weapon.
func in_attack_range(attacker, defender):
	if defender.nation == attacker.nation:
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
func calculate_damage(attacker, defender, weapon := 0, attacker_hp := -1):

	var base = attacker.get_weapon_attack(weapon, defender.target_class)
	var hp_now = attacker.hp if attacker_hp < 0 else attacker_hp
	var health = float(hp_now) / float(attacker.max_hp)
	var armor = 100.0 / (100.0 + defender.defense)

	var terrain_bonus = 0
	if defender.category == "ground":
		terrain_bonus = TerrainDatabase.get_defense_bonus(get_terrain_name(defender.hex_position))

	if defender.fortified and defender.category == "ground":
		terrain_bonus += get_dig_in_bonus(defender.nation)

	var damage = base * health * armor * (1.0 - terrain_bonus / 100.0) * DAMAGE_SCALE
	return max(1, int(round(damage)))


# The weapon that does the most damage to this defender (-1 if none).
# On a tie the weapon with more ammo left wins, so missiles are saved.
func best_weapon(attacker, defender, attacker_hp := -1) -> int:
	var best = -1
	var best_score = -1.0
	for weapon in usable_weapons(attacker, defender):
		var score = calculate_damage(attacker, defender, weapon, attacker_hp) + attacker.get_weapon_ammo(weapon) * 0.001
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
		var text = attacker.get_weapon_name(weapon) + "   " + str(p["damage"]) + " dmg"
		text += "   ammo " + str(attacker.get_weapon_ammo(weapon)) + "/" + str(attacker.get_weapon_max_ammo(weapon))
		if p["counter"] > 0:
			text += "   counter " + str(p["counter"])
		if weapon == best:
			text += "   *"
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


func attack_unit(attacker, defender, weapon := -1):

	if weapon < 0:
		weapon = best_weapon(attacker, defender)
	if weapon < 0:
		weapon = 0

	attacker.has_attacked = true
	attacker.attacked_this_turn = true
	attacker.spend_action()

	var attacker_hp_before = attacker.hp
	var defender_hp_before = defender.hp
	var damage = calculate_damage(attacker, defender, weapon)
	attacker.spend_weapon(weapon)
	var audible = can_hear_cells([attacker.hex_position, defender.hex_position])
	if audible:
		play_fire_sound(attacker)
	defender.take_damage(damage)

	var weapon_text = " (" + attacker.get_weapon_name(weapon) + ")"
	print(attacker.unit_name, " attacks ", defender.unit_name, weapon_text, " for ", damage, ". HP left: ", defender.hp)
	hud.log_message(attacker.unit_name + weapon_text + " hits " + defender.unit_name + " for " + str(damage) + " (HP " + str(defender.hp) + ")", hud.nation_color(attacker.nation))
	var counter_damage = 0
	var reply = counter_weapon(defender, attacker)

	if reply >= 0:
		var counter = calculate_damage(defender, attacker, reply)
		counter_damage = counter
		defender.spend_weapon(reply)
		if audible:
			play_fire_sound(defender)
		attacker.take_damage(counter)

		print(defender.unit_name, " counterattacks for ", counter, ". HP left: ", attacker.hp)
		hud.log_message("  " + defender.unit_name + " returns fire (" + defender.get_weapon_name(reply) + "): " + str(counter) + " (HP " + str(attacker.hp) + ")", hud.nation_color(defender.nation))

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
	}
	combat_happened.emit(last_combat)

	for unit in [defender, attacker]:
		if unit.hp <= 0:
			destroy_unit(unit)

	if not check_victory():
		after_action(attacker)


func destroy_unit(unit):
	print(unit.unit_name, " destroyed")
	if can_hear_cells([unit.hex_position]):
		play_sound("explosion")
	hud.log_message(unit.unit_name + " destroyed!", Color(1, 0.6, 0.3))

	# Leave the group right away so the dead unit is not found
	# by get_unit_at() before it is actually freed.
	unit.remove_from_group("units")
	unit.queue_free()
	update_fog()


# Start of a side's turn: aircraft and ships burn fuel, and aircraft
# that run dry crash. (Resupply is now the SUPPLY command.)
func start_of_turn_upkeep(nation):

	for unit in get_units():
		if unit.nation != nation or unit.fuel_per_turn <= 0:
			continue

		unit.fuel = max(unit.fuel - unit.fuel_per_turn, 0)
		if unit.fuel <= 0 and unit.category == "air":
			hud.log_message(unit.unit_name + " ran out of fuel and crashed", Color(1, 0.6, 0.3))
			destroy_unit(unit)


# Ground units resupply on any own property; aircraft only at
# airports, ships only at ports (capitals supply everything).
func can_resupply(prop, unit):
	if prop.property_type == "Capital":
		return true
	match unit.category:
		"air":
			return prop.property_type == "Airport"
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

	# Capture progress is lost if the capturing unit left the property.
	reset_abandoned_captures(current_side)

	if check_victory():
		return

	advance_to_next_side()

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

	funds[nation] = funds.get(nation, 0) + total
	print(nation, " collects ", total, " income. Funds: ", funds[nation])
	hud.log_message(nation + " collects $" + str(total) + " income", hud.nation_color(nation))


func reset_abandoned_captures(nation):
	for prop in properties.values():
		if prop.capturing_nation != nation:
			continue
		var occupant = get_unit_at(prop.hex_position)
		if occupant == null or occupant.nation != nation or not occupant.can_capture:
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

	if get_unit_at(cell) != null:
		print("Factory is occupied")
		return null

	var unit = spawn_unit(type_name, cell)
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

	var alive = nations.filter(func(n): return not n in eliminated)
	if alive.size() > 1:
		return false

	winner = alive[0] if alive.size() == 1 else ""
	game_over = true
	deselect_all_units()
	hud.show_game_over(winner)
	play_sound("victory")
	hud.log_message("GAME OVER: " + Nations.get_display_name(winner) + " wins", Color(1, 0.85, 0.3))
	print("GAME OVER: ", winner, " wins")
	return true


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


func update_fog():
	if fog:
		fog.recompute(get_fog_viewer())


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
	var unit = get_unit_at(cell)
	if unit and not is_unit_visible_to(unit, get_fog_viewer() if get_fog_viewer() != "" else current_side):
		return null
	return unit


# Weapon sound for this unit's role (falls back to the generic "fire").
func play_fire_sound(unit):
	if sound and sound.has_method("play_fire"):
		sound.play_fire(UnitCatalog.get_role(unit.unit_name))
	else:
		play_sound("fire")


func play_sound(sound_name):
	if sound:
		sound.play(sound_name)
