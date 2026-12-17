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
const PROPERTY_SCENE = preload("res://property.tscn")
const Property = preload("res://property.gd")

const NATIONS = ["USA", "Russia"]

# Combat tuning (placeholder balance values).
const DAMAGE_SCALE = 0.55
const REPAIR_PER_TURN = 20

# Who owns which property hex when the game starts. Any property hex
# not listed here starts Neutral. Edit this in the Inspector
# (select WorldMap) or here.
@export var starting_owners: Dictionary[Vector2i, String] = {
	Vector2i(-1, 0): "USA",       # Capital
	Vector2i(-3, 1): "USA",       # Factory
	Vector2i(-2, 1): "USA",       # City
	Vector2i(-1, -1): "Russia",   # Capital
	Vector2i(-4, -2): "Russia",   # Factory
	Vector2i(-1, -2): "Russia",   # City
}

@export var starting_funds = 1000

var current_side = "USA"
var turn_number = 1
var winner = ""
var funds = {}
var properties = {}          # Vector2i cell -> Property node
var had_capital = {}         # nation -> true if it started with a capital
var game_over = false

var hud
var camera: Camera2D
var hex_cursor: Node2D
var hovered_cell = null
var production_menu: PopupMenu
var production_cell = null   # factory hex the open menu is building at


func _ready():
	print("Current Turn: ", current_side)

	create_extra_ui()
	create_properties()

	# Snap every unit onto the center of the hex it was placed on.
	for unit in get_units():
		var cell = tilemap.local_to_map(unit.position)
		unit.set_hex(cell, tilemap)

	for nation in NATIONS:
		funds[nation] = starting_funds
		had_capital[nation] = count_properties(nation, "Capital") > 0

	create_camera()

	collect_income(current_side)
	update_turn_display()
	hud.show_banner(current_side.to_upper() + "  -  TURN " + str(turn_number), hud.nation_color(current_side))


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

	hex_cursor = CURSOR_SCRIPT.new()
	hex_cursor.name = "HexCursor"
	hex_cursor.visible = false
	add_child(hex_cursor)
	move_child(hex_cursor, $Units.get_index())

	production_menu = PopupMenu.new()
	production_menu.name = "ProductionMenu"
	production_menu.id_pressed.connect(_on_production_chosen)
	$UI.add_child(production_menu)


# ------------------------------------------------------------
# INPUT
# ------------------------------------------------------------

# _unhandled_input only receives clicks the UI did not use,
# so clicking End Turn no longer also counts as a map click.
func _unhandled_input(event):

	if game_over:
		return

	if event is InputEventMouseButton and event.pressed:

		if event.button_index == MOUSE_BUTTON_LEFT:
			var cell = tilemap.local_to_map(
				tilemap.get_local_mouse_position()
			)
			handle_cell_click(cell)

		elif event.button_index == MOUSE_BUTTON_RIGHT:
			deselect_all_units()

	elif event is InputEventMouseMotion:
		update_hover(tilemap.local_to_map(tilemap.get_local_mouse_position()))

	elif event is InputEventKey and event.pressed and not event.echo:

		# Enter = End Turn (temporary shortcut).
		if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			end_turn()


func handle_cell_click(cell):

	print("--------------------")
	print("Cell: ", cell)

	var terrain = get_terrain_name(cell)
	print("Terrain: ", terrain, "  Movement Cost: ", get_terrain_cost(cell))

	var clicked_unit = get_unit_at(cell)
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
			attack_unit(selected_unit, clicked_unit)
		else:
			print("Target out of range or unit already attacked")
		return

	# Clicked an empty hex: try to move there.
	move_unit_to_cell(selected_unit, cell)


func create_camera():
	camera = CAMERA_SCRIPT.new()
	camera.name = "Camera"
	add_child(camera)
	camera.make_current()
	camera.setup_for_map(tilemap)


# Move the hex cursor and show the terrain card for the hovered hex.
func update_hover(cell):
	if cell == hovered_cell:
		return
	hovered_cell = cell

	if tilemap.get_cell_source_id(cell) == -1:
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

	var unit = get_unit_at(cell)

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
	update_unit_info(unit)
	show_unit_options(unit)


func deselect_all_units():

	for unit in get_units():
		unit.deselect()

	highlights.clear()

	hud.clear_unit()


func get_selected_unit():

	for unit in get_units():
		if unit.selected:
			return unit

	return null


# Show where the unit can move (green hexes) and which
# enemies it can attack right now (tinted red).
func show_unit_options(unit):

	highlights.clear()
	unit.reachable_cells = {}

	if not unit.has_moved:
		unit.reachable_cells = get_reachable_hexes(unit)

		for cell in unit.reachable_cells.keys():
			highlights.set_cell(cell, 0, Vector2i(0, 0))

	for other in get_units():
		other.show_as_target(can_attack(unit, other))


# ------------------------------------------------------------
# MOVEMENT
# ------------------------------------------------------------

func move_unit_to_cell(unit, target_cell):

	if unit.has_moved:
		print(unit.unit_name, " already moved")
		deselect_all_units()
		return

	if not unit.reachable_cells.has(target_cell):
		print("Out of Range")
		deselect_all_units()
		return

	unit.fuel = max(unit.fuel - unit.reachable_cells[target_cell], 0)
	unit.set_hex(target_cell, tilemap)
	unit.has_moved = true

	print("Move Successful")

	# After moving, the unit may still attack if an enemy is in range.
	if has_targets(unit):
		update_unit_info(unit)
		show_unit_options(unit)
	else:
		unit.has_attacked = true
		deselect_all_units()


# Cheapest-cost search (Dijkstra) from the unit's hex.
# Returns { cell: cost } for every hex the unit can end its move on.
func get_reachable_hexes(unit):

	var start_cell = unit.hex_position
	# A unit cannot move further than its remaining fuel allows.
	var movement_points = min(unit.movement, unit.fuel)

	var best_cost = { start_cell: 0 }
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

			# Enemy units block the path; friendly units can be passed through.
			var occupant = get_unit_at(neighbor)
			if occupant and occupant.nation != unit.nation:
				continue

			var new_cost = best_cost[current_cell] + get_terrain_cost(neighbor, unit.move_type)

			if new_cost > movement_points:
				continue

			if not best_cost.has(neighbor) or new_cost < best_cost[neighbor]:
				best_cost[neighbor] = new_cost
				frontier.append(neighbor)

	# A unit cannot end its move on a hex that is already occupied.
	var reachable = {}
	for cell in best_cost.keys():
		if cell == start_cell or get_unit_at(cell) == null:
			reachable[cell] = best_cost[cell]

	return reachable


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

	if attacker.has_attacked or attacker.ammo <= 0:
		return false

	# Artillery-type units cannot fire after moving.
	if attacker.has_moved and not attacker.move_and_fire:
		return false

	return in_attack_range(attacker, defender)


# Range, side and weapon check only (also used for counterattacks).
func in_attack_range(attacker, defender):

	if defender.nation == attacker.nation:
		return false

	if attacker.get_attack_vs(defender.target_class) <= 0:
		return false

	var distance = hex_distance(attacker.hex_position, defender.hex_position)
	return distance >= attacker.min_range and distance <= attacker.max_range


# Defender hits back if it survives, has ammo, can reach the attacker,
# and is not an artillery-type unit.
func can_counter(defender, attacker):
	return (
		defender.hp > 0
		and defender.ammo > 0
		and defender.move_and_fire
		and in_attack_range(defender, attacker)
	)


func has_targets(unit):

	for other in get_units():
		if can_attack(unit, other):
			return true

	return false


# Damage = weapon vs target type, scaled by the attacker's health,
# the defender's armor and the defender's terrain.
func calculate_damage(attacker, defender):

	var base = attacker.get_attack_vs(defender.target_class)
	var health = float(attacker.hp) / float(attacker.max_hp)
	var armor = 100.0 / (100.0 + defender.defense)

	var terrain_bonus = 0
	if defender.category == "ground":
		terrain_bonus = TerrainDatabase.get_defense_bonus(get_terrain_name(defender.hex_position))

	var damage = base * health * armor * (1.0 - terrain_bonus / 100.0) * DAMAGE_SCALE
	return max(1, int(round(damage)))


func attack_unit(attacker, defender):

	# Attacking ends the unit's turn (no moving after attacking).
	attacker.finish_turn()
	attacker.attacked_this_turn = true

	var damage = calculate_damage(attacker, defender)
	attacker.ammo -= 1
	defender.take_damage(damage)

	print(attacker.unit_name, " attacks ", defender.unit_name, " for ", damage, ". HP left: ", defender.hp)
	hud.log_message(attacker.unit_name + " hits " + defender.unit_name + " for " + str(damage) + " (HP " + str(defender.hp) + ")", hud.nation_color(attacker.nation))

	if can_counter(defender, attacker):
		var counter = calculate_damage(defender, attacker)
		defender.ammo -= 1
		attacker.take_damage(counter)

		print(defender.unit_name, " counterattacks for ", counter, ". HP left: ", attacker.hp)
		hud.log_message("  " + defender.unit_name + " returns fire: " + str(counter) + " (HP " + str(attacker.hp) + ")", hud.nation_color(defender.nation))

	for unit in [defender, attacker]:
		if unit.hp <= 0:
			destroy_unit(unit)

	deselect_all_units()
	check_victory()


func destroy_unit(unit):
	print(unit.unit_name, " destroyed")
	hud.log_message(unit.unit_name + " destroyed!", Color(1, 0.6, 0.3))

	# Leave the group right away so the dead unit is not found
	# by get_unit_at() before it is actually freed.
	unit.remove_from_group("units")
	unit.queue_free()


# Start of a side's turn: aircraft and ships burn fuel (aircraft crash
# when empty), and units on their own properties are resupplied.
func start_of_turn_upkeep(nation):

	for unit in get_units():
		if unit.nation != nation:
			continue

		var prop = properties.get(unit.hex_position)
		var supplied = prop != null and prop.nation == nation and can_resupply(prop, unit)

		if supplied:
			unit.fuel = unit.max_fuel
			unit.ammo = unit.max_ammo
			if unit.hp < unit.max_hp:
				unit.hp = min(unit.hp + REPAIR_PER_TURN, unit.max_hp)
				hud.log_message(unit.unit_name + " resupplied and repaired", hud.nation_color(nation))
			unit.queue_redraw()
			continue

		if unit.fuel_per_turn > 0:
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

	# Units that held an enemy or neutral property this turn capture it.
	process_captures(current_side)

	if check_victory():
		return

	var next_index = (NATIONS.find(current_side) + 1) % NATIONS.size()
	current_side = NATIONS[next_index]
	if next_index == 0:
		turn_number += 1

	for unit in get_units():
		unit.reset_turn()

	start_of_turn_upkeep(current_side)
	collect_income(current_side)
	update_turn_display()
	hud.show_banner(current_side.to_upper() + "  -  TURN " + str(turn_number), hud.nation_color(current_side))

	print("Current Turn: ", current_side)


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
		prop.setup(terrain, cell, tilemap, starting_owners.get(cell, Property.NEUTRAL))
		container.add_child(prop)
		properties[cell] = prop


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

	funds[nation] = funds.get(nation, 0) + total
	print(nation, " collects ", total, " income. Funds: ", funds[nation])
	hud.log_message(nation + " collects $" + str(total) + " income", hud.nation_color(nation))


func process_captures(nation):
	for prop in properties.values():
		var occupant = get_unit_at(prop.hex_position)

		var capturing = (
			occupant != null
			and occupant.nation == nation
			and occupant.can_capture
			and not occupant.attacked_this_turn
			and prop.nation != nation
		)

		if capturing:
			if prop.advance_capture(nation):
				hud.log_message(nation + " captured a " + prop.property_type + " at " + str(prop.hex_position), hud.nation_color(nation))
			else:
				hud.log_message(occupant.unit_name + " capturing " + prop.property_type + ": " + str(prop.capture_left) + " turn(s) left", hud.nation_color(nation))
		elif prop.capturing_nation == nation:
			# The capturing unit left or attacked: progress is lost.
			prop.reset_capture()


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
		production_menu.add_item(type_name + "  (" + str(cost) + ")", i)
		production_menu.set_item_disabled(i, cost > funds[current_side])
		production_menu.set_item_metadata(i, type_name)

	production_cell = prop.hex_position
	production_menu.position = Vector2i(get_viewport().get_mouse_position())
	production_menu.popup()


func _on_production_chosen(id):
	var type_name = production_menu.get_item_metadata(id)
	build_unit(type_name, production_cell)


func build_unit(type_name, cell):
	var cost = UnitCatalog.get_cost(type_name)

	if funds[current_side] < cost:
		print("Not enough funds")
		return null

	if get_unit_at(cell) != null:
		print("Factory is occupied")
		return null

	var unit = UNIT_SCENE.instantiate()
	unit.apply_catalog(type_name)
	$Units.add_child(unit)
	unit.set_hex(cell, tilemap)

	# New units wait one turn before acting.
	unit.finish_turn()

	funds[current_side] -= cost
	update_turn_display()

	print("Built ", type_name, " at ", cell, ". Funds left: ", funds[current_side])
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


func check_victory():
	for nation in NATIONS:
		if has_lost(nation):
			winner = NATIONS[1] if nation == NATIONS[0] else NATIONS[0]
			game_over = true
			deselect_all_units()
			hud.show_game_over(winner)
			hud.log_message("GAME OVER: " + winner + " wins", Color(1, 0.85, 0.3))
			print("GAME OVER: ", winner, " wins")
			return true
	return false


func _on_end_turn_button_pressed() -> void:
	end_turn()


func update_unit_info(unit):
	hud.show_unit(unit)
