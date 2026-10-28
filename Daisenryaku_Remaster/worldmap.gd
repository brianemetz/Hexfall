extends Node2D

@onready var tilemap = $TileMapLayer
@onready var highlights = $HighlightLayer
@onready var turn_label = $UI/TurnLabel
@onready var unit_info = $UI/UnitInfo
@onready var end_turn_button = $UI/EndTurnButton
var current_side = "USA"
var terrain_types = {

	0: "Plain",
	1: "Mountain",

	4: "DeepSea",
	5: "River",

	7: "Road",
	8: "Airport",

	10: "Bridge",
	11: "Capital",
	12: "City",

	14: "Desert",
	15: "Factory",

	16: "Forest",
	18: "Grove",

	20: "Hill",
	21: "Lake",

	23: "Peaks",
	24: "Port",

	27: "Shallows",

	29: "Snowfield",
	30: "SnowyGrove",
	31: "SnowyHill",
	32: "SnowyPeaks",

	33: "Wasteland",
	34: "Wetland"
}


var terrain_costs = {

	"Plain": 1,

	"Road": 1,
	"City": 1,
	"Capital": 1,
	"Factory": 1,
	"Airport": 1,
	"Port": 1,
	"Bridge": 1,

	"Desert": 2,
	"Wasteland": 2,
	"Forest": 2,
	"Grove": 2,
	"Hill": 2,
	"Snowfield": 2,

	"Wetland": 3,
	"SnowyGrove": 3,

	"Mountain": 4,
	"SnowyHill": 4,

	"Peaks": 99,
	"SnowyPeaks": 99,
	"Lake": 99,
	"Shallows": 99,
	"River": 99,
	"DeepSea": 99
}


func _ready():
	print("Current Turn: ", current_side)

	update_turn_display()

	var units = get_tree().get_nodes_in_group("units")

	for unit in units:

		var cell = tilemap.local_to_map(unit.position)

		unit.hex_position = cell

		print(unit.unit_name + " starting at " + str(cell))

func _input(event):

	if event is InputEventMouseButton:

		if event.button_index == MOUSE_BUTTON_LEFT:

			if event.pressed:

				var cell = tilemap.local_to_map(
					tilemap.get_local_mouse_position()
				)

				print("--------------------")
				print("Cell:", cell)
				var occupant = get_unit_at(cell)

				if occupant:
					print(
						"Occupied by:",
						occupant.unit_name
					)
				var terrain = get_terrain_name(cell)

				print("Terrain:", terrain)

				if terrain != "Unknown":

					print(
						"Movement Cost:",
						terrain_costs[terrain]
					)

				var mouse_pos = get_global_mouse_position()

				var selected_unit = get_selected_unit()

				if selected_unit:

					move_unit_to_clicked_hex(
						selected_unit
					)

				else:

					check_unit_selection(
						mouse_pos
					)


func check_unit_selection(mouse_pos):

	var units = get_tree().get_nodes_in_group("units")

	for unit in units:

		var distance = mouse_pos.distance_to(
			unit.global_position
		)

		if distance < 32:

			print("Current Side:", current_side)
			print("Unit nation:", unit.owner)

			if unit.nation != current_side:

				print("Wrong side")

				return

			deselect_all_units()

			unit.toggle_selection()
			update_unit_info(unit)

			show_movement_range(unit)

			return

		
func deselect_all_units():

	var units = get_tree().get_nodes_in_group("units")

	for unit in units:

		unit.deselect()

	highlights.clear()

	unit_info.text = "No Unit Selected"

func get_selected_unit():

	var units = get_tree(
	).get_nodes_in_group("units")

	for unit in units:

		if unit.selected:

			return unit

	return null


func move_unit_to_clicked_hex(unit):

	print(unit.unit_name)
	print("has_moved =", unit.has_moved)

	if unit.has_moved:

		print("Unit Already Moved")
		deselect_all_units()
		return

	var mouse_pos = tilemap.get_local_mouse_position()

	var target_cell = tilemap.local_to_map(
		mouse_pos
	)

	if unit.reachable_cells.has(target_cell):

		var occupant = get_unit_at(target_cell)

		if occupant:

			print("Attacker:", unit.nation)
			print("Defender:", occupant.nation)

			if occupant.nation != unit.nation:

				attack_unit(unit, occupant)

				return

			print("Friendly Unit Occupies Hex")

			return

		unit.set_hex(
			target_cell,
			tilemap
		)
		unit.has_moved = true

		deselect_all_units()

		print("Move Successful")

	else:

		print("Out of Range")

func show_movement_range(unit):

	highlights.clear()

	unit.reachable_cells = get_reachable_hexes(
		unit.hex_position,
		unit.movement
	)

	for cell in unit.reachable_cells.keys():

		highlights.set_cell(
			cell,
			0,
			Vector2i(0,0)
		)

func get_terrain_name(cell):

	var source_id = tilemap.get_cell_source_id(cell)

	if terrain_types.has(source_id):

		return terrain_types[source_id]

	return "Unknown"

func get_terrain_cost(cell):

	var terrain = get_terrain_name(cell)

	if terrain_costs.has(terrain):

		return terrain_costs[terrain]

	return 99
func get_neighbors(cell: Vector2i):
		
	return [
		Vector2i(cell.x + 1, cell.y),
		Vector2i(cell.x - 1, cell.y),
		Vector2i(cell.x, cell.y + 1),
		Vector2i(cell.x, cell.y - 1),
		Vector2i(cell.x + 1, cell.y - 1),
		Vector2i(cell.x - 1, cell.y + 1)
	]
func get_reachable_hexes(start_cell, movement_points):

	var reachable = {}

	var frontier = []

	frontier.append({
		"cell": start_cell,
		"cost": 0
	})

	reachable[start_cell] = 0

	while frontier.size() > 0:

		var current = frontier.pop_front()

		var current_cell = current["cell"]

		var current_cost = current["cost"]

		for neighbor in get_neighbors(current_cell):

			var terrain_cost = get_terrain_cost(neighbor)

			var new_cost = current_cost + terrain_cost

			if new_cost > movement_points:
				continue

			if !reachable.has(neighbor):

				reachable[neighbor] = new_cost

				frontier.append({
					"cell": neighbor,
					"cost": new_cost
				})

	return reachable

func hex_distance(a: Vector2i, b: Vector2i):

	var dq = a.x - b.x
	var dr = a.y - b.y

	return int(
		(abs(dq)
		+ abs(dr)
		+ abs(dq + dr))
		/ 2
	)

func get_unit_at(cell):

	var units = get_tree().get_nodes_in_group("units")

	for unit in units:

		if unit.hex_position == cell:

			return unit

	return null

func attack_unit(attacker, defender):

	if attacker.has_attacked:

		print("Unit Already Attacked")

		return
	var damage = max(
		1,
		attacker.attack - defender.defense
	)

	defender.hp -= damage
	attacker.has_attacked = true
	attacker.has_moved = true
	print(
		attacker.unit_name,
		" attacks ",
		defender.unit_name
	)

	print(
		"Damage: ",
		damage
	)

	print(
		"Remaining HP: ",
		defender.hp
	)

	if defender.hp <= 0:

		print(
			defender.unit_name,
			" destroyed"
		)

		defender.queue_free()
func end_turn():

	if current_side == "USA":

		current_side = "Russia"

	else:

		current_side = "USA"

	update_turn_display()

	var units = get_tree().get_nodes_in_group("units")

	for unit in units:

		unit.has_moved = false
		unit.has_attacked = false

		print(unit.unit_name)
		print("Moved:", unit.has_moved)

	print("Current Turn:")
	print(current_side)
func _process(_delta):

	if Input.is_action_just_pressed("ui_accept"):

		end_turn()

func update_turn_display():

	turn_label.text = (
		"Current Turn: "
		+ current_side
	)


func _on_end_turn_button_pressed() -> void:
	end_turn()

func update_unit_info(unit):

	unit_info.text = (
		unit.unit_name
		+ "\nNation: "
		+ unit.nation
		+ "\nHP: "
		+ str(unit.hp)
		+ "\nATT: "
		+ str(unit.attack)
		+ "\nDEF: "
		+ str(unit.defense)
		+ "\nMOV: "
		+ str(unit.movement)
	)
