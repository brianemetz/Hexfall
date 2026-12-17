extends Node2D

# One unit on the map. Its stats come from Data/units.json (via
# UnitCatalog) using unit_name as the type, so a unit placed in the
# editor only needs unit_name and nation set.

@onready var sprite = $Sprite2D

@export var unit_name = "M1A2 Abrams"
@export var nation = "USA"

# These are filled in from Data/units.json when the game starts.
@export var movement = 6
@export var hp = 100
@export var attack = 90           # best attack value, for display
@export var defense = 85
@export var attack_range = 1      # same as max_range, for display
@export var can_capture = true

var max_hp = 100
var category = "ground"           # ground / air / naval (where it is built)
var target_class = "hard"         # soft / hard / air / naval (how it is hit)
var move_type = "tracked"         # which terrain cost table it uses
var attack_vs = {}                # damage vs each target class
var min_range = 1
var max_range = 1
var move_and_fire = true
var fuel = 99
var max_fuel = 99
var fuel_per_turn = 0
var ammo = 9
var max_ammo = 9

var selected = false
var hex_position = Vector2i.ZERO
var reachable_cells = {}
var reachable_parents = {}
var move_tween: Tween

const STEP_TIME = 0.07            # seconds per hex when animating a move

# Each unit gets action points (AP) every turn. Every command
# (Move, Attack, Capture, Supply) costs 1 AP, and each can be used
# once per turn, in any order. Dig In and Wait use up all remaining AP.
var max_action_points = 2
var action_points = 2
var has_moved = false
var has_attacked = false
var attacked_this_turn = false   # true only if the unit actually fought
var has_captured = false
var has_supplied = false
var fortified = false             # Dig In: extra defense until its next turn
var weapon_name = "Main gun"
var extra_weapons = []            # up to 4 extra weapons: {name, attack, ammo, min_range, max_range}
var extra_ammo = []               # ammo left for each extra weapon
var targeted = false              # can be attacked by the selected unit (3D view marks it)

var _catalog_applied = false


func _ready():
	if not _catalog_applied and UnitCatalog.has_type(unit_name):
		apply_catalog(unit_name)
	print(unit_name + " ready (nation: " + nation + ")")


# Copy stats from Data/units.json for this unit type.
func apply_catalog(type_name: String):
	var data = UnitCatalog.get_data(type_name)
	unit_name = type_name
	nation = data["nation"]
	category = data["category"]
	target_class = data["target_class"]
	move_type = data["move_type"]
	movement = int(data["movement"])
	max_hp = int(data["hp"])
	hp = max_hp
	defense = int(data["defense"])
	max_fuel = int(data["fuel"])
	fuel = max_fuel
	fuel_per_turn = int(data["fuel_per_turn"])
	max_ammo = int(data["ammo"])
	ammo = max_ammo
	min_range = int(data["min_range"])
	max_range = int(data["max_range"])
	attack_range = max_range
	move_and_fire = data["move_and_fire"]
	max_action_points = int(data.get("actions", 2))
	action_points = max_action_points
	can_capture = data["can_capture"]
	weapon_name = data.get("weapon", "Main gun")
	extra_weapons = data.get("weapons", [])
	refill_extra_ammo()

	attack_vs = {}
	attack = 0
	for target in data["attack"].keys():
		attack_vs[target] = int(data["attack"][target])
		attack = max(attack, attack_vs[target])

	$Sprite2D.texture = load(UnitCatalog.get_texture_path(type_name))
	_catalog_applied = true
	queue_redraw()


func get_attack_vs(target_class_name: String) -> int:
	return attack_vs.get(target_class_name, 0)


# Weapons are numbered: 0 is the main weapon, 1..4 are the extra weapons.
func can_hurt(target_class_name: String) -> bool:
	for weapon in get_weapon_count():
		if get_weapon_attack(weapon, target_class_name) > 0:
			return true
	return false


func get_weapon_count() -> int:
	return 1 + extra_weapons.size()


func get_weapon_attack(weapon: int, target_class_name: String) -> int:
	if weapon <= 0:
		return get_attack_vs(target_class_name)
	return int(extra_weapons[weapon - 1].get("attack", {}).get(target_class_name, 0))


func get_weapon_range(weapon: int) -> Vector2i:
	if weapon <= 0:
		return Vector2i(min_range, max_range)
	var w = extra_weapons[weapon - 1]
	return Vector2i(int(w.get("min_range", 1)), int(w.get("max_range", 1)))


func get_weapon_ammo(weapon: int) -> int:
	return ammo if weapon <= 0 else int(extra_ammo[weapon - 1])


func get_weapon_max_ammo(weapon: int) -> int:
	return max_ammo if weapon <= 0 else int(extra_weapons[weapon - 1].get("ammo", 0))


func get_weapon_name(weapon: int) -> String:
	return weapon_name if weapon <= 0 else str(extra_weapons[weapon - 1].get("name", "Weapon"))


func spend_weapon(weapon: int) -> void:
	if weapon <= 0:
		ammo = max(0, ammo - 1)
	else:
		extra_ammo[weapon - 1] = max(0, int(extra_ammo[weapon - 1]) - 1)


func refill_extra_ammo() -> void:
	extra_ammo = []
	for w in extra_weapons:
		extra_ammo.append(int(w.get("ammo", 0)))


func toggle_selection():
	selected = !selected

	if selected:
		sprite.scale = Vector2(1.2, 1.2)
		print(unit_name + " selected")
	else:
		sprite.scale = Vector2(1.0, 1.0)
		print(unit_name + " deselected")


func deselect():
	selected = false
	targeted = false
	sprite.scale = Vector2(1.0, 1.0)
	sprite.modulate = Color.WHITE
	refresh_look()


# Tint this unit to show it can be attacked by the selected unit.
func show_as_target(is_target: bool):
	targeted = is_target
	if is_target:
		sprite.modulate = Color(1.0, 0.45, 0.45)
	else:
		refresh_look()


# Units that have finished their turn are drawn darker.
func refresh_look():
	sprite.modulate = Color(0.55, 0.55, 0.55) if is_done() else Color.WHITE
	queue_redraw()


func move_to(world_pos):
	position = world_pos
	print(unit_name + " moved")


# Place the unit exactly on the center of a hex cell.
func set_hex(cell, tilemap):
	hex_position = cell
	position = tilemap.map_to_local(cell)
	print(unit_name + " now at hex " + str(hex_position))


func set_fortified(value: bool):
	fortified = value
	queue_redraw()


# Slide along a list of world positions, one hex at a time.
func animate_along(points: Array):
	if move_tween and move_tween.is_valid():
		move_tween.kill()
	if points.size() <= 1 or not is_inside_tree():
		if points.size() > 0:
			position = points[points.size() - 1]
		return
	move_tween = create_tween()
	for i in range(1, points.size()):
		move_tween.tween_property(self, "position", points[i], STEP_TIME)


func get_move_time(points_count: int) -> float:
	return max(points_count - 1, 0) * STEP_TIME


func take_damage(amount: int):
	hp = max(hp - amount, 0)
	queue_redraw()


# True when the unit has no action points left this turn.
func is_done():
	return action_points <= 0


func spend_action():
	action_points = max(action_points - 1, 0)
	refresh_look()


# Use up all remaining actions (Wait, Dig In, newly built units).
func finish_turn():
	action_points = 0
	refresh_look()


func reset_turn():
	action_points = max_action_points
	has_moved = false
	has_attacked = false
	attacked_this_turn = false
	has_captured = false
	has_supplied = false
	fortified = false
	refresh_look()


# Small HP bar under damaged units, and a shield when dug in.
func _draw():
	if fortified:
		var shield = PackedVector2Array([Vector2(12, -22), Vector2(22, -22), Vector2(22, -15), Vector2(17, -11), Vector2(12, -15)])
		draw_colored_polygon(shield, Color(0.91, 0.72, 0.29))
		draw_polyline(shield + PackedVector2Array([shield[0]]), Color.BLACK, 1.0)

	if hp >= max_hp or hp <= 0:
		return
	var ratio = float(hp) / float(max_hp)
	var color = Color(0.35, 0.85, 0.35) if ratio > 0.5 else (Color(0.95, 0.75, 0.2) if ratio > 0.25 else Color(0.9, 0.25, 0.2))
	var bar = Rect2(-14, 20, 28, 4)
	draw_rect(bar.grow(1), Color.BLACK)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), color)
