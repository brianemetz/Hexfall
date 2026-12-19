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
var mech_capture = false   # IFV/APC: captures, but needs one extra turn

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
var main_area = 0                 # 1 = main weapon also hits the hexes around the target
var is_scout = false              # recon unit: spots for friendly artillery
# Aircraft layers: 0 = on the ground (landed) or, for helicopters over
# water, at the SURFACE; 1 = low, 2 = medium, 3 = high (jets only).
# Higher layers burn more fuel per hex but are out of reach of guns.
const ALTITUDE_NAMES = ["LANDED", "LOW", "MEDIUM", "HIGH"]
const ALTITUDE_FUEL = [1.0, 1.0, 1.5, 2.0]   # fuel per hex moved, by layer
const ALTITUDE_STEPS = 2                     # layer changes allowed per turn
var altitude = 0
var max_altitude = 0
var over_water = false            # set by the map: layer 0 over water = SURFACE
var altitude_steps_left = ALTITUDE_STEPS
var xp = 0                  # experience (see WorldMap VETERANCY)
var icon_scale = 1.0          # map symbol scale (symbols are high definition)

# Sub-units: a land or air unit is a group of vehicles, aircraft or
# squads. Each one still alive fires in combat, so a battered unit hits
# back with fewer shots. Ships are single vessels (max_strength 0).
const SUB_UNITS = { "infantry": 10, "armor": 8, "tank": 8, "ifv": 8, "artillery": 6,
	"air_defense": 6, "rotary": 6, "fixed_wing": 6, "bomber": 4 }
var max_strength = 0
var has_changed_altitude = false  # kept for old saves
var is_helicopter = false
# Transport helicopters carry infantry; cargo holds saved unit states.
var transport_capacity = 0
var cargo = []
# Supply vehicles: "ground" (trucks) or "air" (tankers).
var supply_kind = ""
# Aircraft carriers hold aircraft in cargo (like transports hold troops).
var carrier_capacity = 0
var carrier_ops = false           # jet that can land on a carrier (helicopters always can)
# Submarines: submerged they are hit as "sub" (only anti-submarine
# weapons reach them) and stay hidden unless enemy sonar is close.
var is_submarine = false
var submerged = false
var sonar = 0                     # radius in hexes for finding submerged subs
var naval_class = ""              # corvette / frigate / destroyer / cruiser / submarine / carrier ...
var year = 0                      # year it entered service
var expendable = false            # explosive drone: destroyed by its own attack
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
	mech_capture = UnitCatalog.is_mech_capture(data)
	weapon_name = data.get("weapon", "Main gun")
	extra_weapons = data.get("weapons", [])
	main_area = int(data.get("area", 0))
	is_scout = bool(data.get("scout", false))
	# Helicopters fly up to medium and start low; jets and bombers use
	# all three layers and start at medium. Both can land (layer 0).
	is_helicopter = data.get("icon", "") == "rotary"
	if category == "air":
		max_altitude = int(data.get("max_altitude", 2 if is_helicopter else 3))
		altitude = int(data.get("start_altitude", 1 if is_helicopter else 2))
	else:
		max_altitude = 0
		altitude = 0
	transport_capacity = int(data.get("transport", 0))
	supply_kind = str(data.get("supply", ""))
	carrier_capacity = int(data.get("carrier", 0))
	carrier_ops = bool(data.get("carrier_ops", false)) or is_helicopter
	is_submarine = bool(data.get("submarine", false))
	submerged = is_submarine
	sonar = int(data.get("sonar", 0))
	naval_class = str(data.get("naval_class", ""))
	year = int(data.get("year", 0))
	expendable = bool(data.get("expendable", false))
	refill_extra_ammo()

	attack_vs = {}
	attack = 0
	for target in data["attack"].keys():
		attack_vs[target] = int(data["attack"][target])
		attack = max(attack, attack_vs[target])

	max_strength = 0 if category == "naval" else int(data.get("sub_units", SUB_UNITS.get(str(data.get("icon", "")), 6)))
	$Sprite2D.texture = load(UnitCatalog.get_texture_path(type_name))
	# Symbols are drawn in high definition; show them 32 px wide on the map.
	if $Sprite2D.texture:
		icon_scale = 32.0 / float($Sprite2D.texture.get_width())
	$Sprite2D.scale = Vector2.ONE * icon_scale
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


# Sub-units alive at this HP (ships: 0, they have no sub-units).
func strength_at(at_hp: int) -> int:
	if max_strength <= 0 or at_hp <= 0:
		return 0
	return clampi(int(ceil(float(at_hp) / float(max_hp) * max_strength - 0.001)), 1, max_strength)


func get_strength() -> int:
	return strength_at(hp)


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


# Splash radius in hexes (0 = single target). Rocket salvos and cluster
# munitions also hit the units around the target.
func get_weapon_area(weapon: int) -> int:
	return main_area if weapon <= 0 else int(extra_weapons[weapon - 1].get("area", 0))


func is_flying() -> bool:
	return category == "air"


# In the air (not landed). A helicopter hovering at the surface over
# water counts as airborne.
func is_airborne() -> bool:
	return is_flying() and (altitude > 0 or over_water)


func is_landed() -> bool:
	return is_flying() and altitude == 0 and not over_water


func get_altitude_name() -> String:
	if is_submarine:
		return "SUBMERGED" if submerged else "SURFACED"
	if not is_flying():
		return ""
	if altitude == 0:
		return "SURFACE" if over_water else "LANDED"
	return ALTITUDE_NAMES[clampi(altitude, 0, 3)]


# Fuel burned per hex at the current layer.
func fuel_per_hex() -> float:
	return ALTITUDE_FUEL[clampi(altitude, 0, 3)] if is_flying() else 1.0


# How the unit is hit right now: a landed aircraft is just a parked
# vehicle and is hit like armor.
func get_target_class() -> String:
	if is_submarine and submerged:
		return "sub"
	return "hard" if is_landed() else target_class


# Cargo slots: troops for transport helicopters, aircraft for carriers.
func cargo_capacity() -> int:
	return max(transport_capacity, carrier_capacity)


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
		sprite.scale = Vector2.ONE * icon_scale * 1.2
		print(unit_name + " selected")
	else:
		sprite.scale = Vector2.ONE * icon_scale
		print(unit_name + " deselected")


func deselect():
	selected = false
	targeted = false
	sprite.scale = Vector2.ONE * icon_scale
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
	has_changed_altitude = false
	altitude_steps_left = ALTITUDE_STEPS
	fortified = false
	refresh_look()


# Small HP bar under damaged units, and a shield when dug in.
func _draw():
	if fortified:
		var shield = PackedVector2Array([Vector2(12, -22), Vector2(22, -22), Vector2(22, -15), Vector2(17, -11), Vector2(12, -15)])
		draw_colored_polygon(shield, Color(0.91, 0.72, 0.29))
		draw_polyline(shield + PackedVector2Array([shield[0]]), Color.BLACK, 1.0)

	if hp <= 0:
		return
	# Sub-units left, in the corner of the symbol.
	if max_strength > 0:
		var font = ThemeDB.fallback_font
		var text = str(get_strength())
		draw_string_outline(font, Vector2(9, 17), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, Color.BLACK)
		draw_string(font, Vector2(9, 17), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
	if hp >= max_hp:
		return
	var ratio = float(hp) / float(max_hp)
	var color = Color(0.35, 0.85, 0.35) if ratio > 0.5 else (Color(0.95, 0.75, 0.2) if ratio > 0.25 else Color(0.9, 0.25, 0.2))
	var bar = Rect2(-14, 20, 28, 4)
	draw_rect(bar.grow(1), Color.BLACK)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), color)
