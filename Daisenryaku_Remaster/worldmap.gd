extends Node2D

@onready var tilemap = $TileMapLayer
@onready var highlights = $HighlightLayer
@onready var turn_label = $UI/TurnLabel
@onready var unit_info = $UI/UnitInfo
@onready var end_turn_button = $UI/EndTurnButton

var current_side = "USA"


func _ready():
	print("Current Turn: ", current_side)

	update_turn_display()

	# Snap every unit onto the center of the hex it was placed on.
	for unit in get_units():
		var cell = tilemap.local_to_map(unit.position)
		unit.set_hex(cell, tilemap)


# ------------------------------------------------------------
# INPUT
# ------------------------------------------------------------

# _unhandled_input only receives clicks the UI did not use,
# so clicking End Turn no longer also counts as a map click.
func _unhandled_input(event):

	if event is InputEventMouseButton and event.pressed:

		if event.button_index == MOUSE_BUTTON_LEFT:
			var cell = tilemap.local_to_map(
				tilemap.get_local_mouse_position()
			)
			handle_cell_click(cell)

		elif event.button_index == MOUSE_BUTTON_RIGHT:
			deselect_all_units()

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

	# Nothing selected yet: try to select whatever was clicked.
	if selected_unit == null:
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

	unit_info.text = "No Unit Selected"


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
	var movement_points = unit.movement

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

			var new_cost = best_cost[current_cell] + get_terrain_cost(neighbor)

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


func get_terrain_cost(cell):
	return TerrainDatabase.get_move_cost(get_terrain_name(cell))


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

	if attacker.has_attacked:
		return false

	if defender.nation == attacker.nation:
		return false

	return hex_distance(attacker.hex_position, defender.hex_position) <= attacker.attack_range


func has_targets(unit):

	for other in get_units():
		if can_attack(unit, other):
			return true

	return false


func attack_unit(attacker, defender):

	var damage = max(1, attacker.attack - defender.defense)

	defender.hp -= damage

	# Attacking ends the unit's turn (no moving after attacking).
	attacker.finish_turn()

	print(attacker.unit_name, " attacks ", defender.unit_name)
	print("Damage: ", damage)
	print("Remaining HP: ", defender.hp)

	if defender.hp <= 0:
		print(defender.unit_name, " destroyed")

		# Leave the group right away so the dead unit is not found
		# by get_unit_at() before it is actually freed.
		defender.remove_from_group("units")
		defender.queue_free()

	deselect_all_units()


# ------------------------------------------------------------
# TURNS AND UI
# ------------------------------------------------------------

func end_turn():

	deselect_all_units()

	if current_side == "USA":
		current_side = "Russia"
	else:
		current_side = "USA"

	for unit in get_units():
		unit.reset_turn()

	update_turn_display()

	print("Current Turn: ", current_side)


func update_turn_display():
	turn_label.text = "Current Turn: " + current_side


func _on_end_turn_button_pressed() -> void:
	end_turn()


func update_unit_info(unit):

	var status = "Ready"
	if unit.is_done():
		status = "Done"
	elif unit.has_moved:
		status = "Moved (can still attack)"

	unit_info.text = (
		unit.unit_name
		+ "\nNation: " + unit.nation
		+ "\nHP: " + str(unit.hp)
		+ "\nATT: " + str(unit.attack)
		+ "\nDEF: " + str(unit.defense)
		+ "\nMOV: " + str(unit.movement)
		+ "\nRANGE: " + str(unit.attack_range)
		+ "\nStatus: " + status
	)
