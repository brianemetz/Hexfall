extends Node2D

@onready var tilemap = $TileMapLayer
@onready var highlights = $HighlightLayer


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

			deselect_all_units()

			unit.toggle_selection()

			show_movement_range(unit)

			return


func deselect_all_units():

	var units = get_tree().get_nodes_in_group("units")

	for unit in units:

		unit.deselect()

	highlights.clear()


func get_selected_unit():

	var units = get_tree(
	).get_nodes_in_group("units")

	for unit in units:

		if unit.selected:

			return unit

	return null


func move_unit_to_clicked_hex(unit):

	var mouse_pos = tilemap.get_local_mouse_position()

	var target_cell = tilemap.local_to_map(
		mouse_pos
	)

	var distance = hex_distance(
		unit.hex_position,
		target_cell
	)

	if distance <= unit.movement:

		unit.set_hex(
			target_cell,
			tilemap
		)

		deselect_all_units()

		print("Move Successful")

	else:

		print("Out of Range")


func show_movement_range(unit):

	highlights.clear()

	var center = unit.hex_position

	var move_range = unit.movement

	for x in range(
		center.x - move_range,
		center.x + move_range + 1
	):

		for y in range(
			center.y - move_range,
			center.y + move_range + 1
		):

			var cell = Vector2i(x,y)

			var distance = hex_distance(
				center,
				cell
			)

			if distance <= move_range:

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


func hex_distance(
	a: Vector2i,
	b: Vector2i
):

	var dq = a.x - b.x
	var dr = a.y - b.y

	return int(
		(abs(dq)
		+ abs(dr)
		+ abs(dq + dr))
		/ 2
	)
