extends RefCounted

# Computer opponent. WorldMap calls play_turn(nation) at the start of a
# computer-controlled turn. The AI uses the same commands as a player
# (move, attack, capture, supply, build). It currently sees the whole
# map, fog of war or not.

const STEP_DELAY = 0.25      # pause between unit actions, in seconds

var world = null
var rng = RandomNumberGenerator.new()

# Travel-cost maps toward a goal, per move type, rebuilt every turn:
# "<move_type>|<x>,<y>" -> { cell: cost to reach the goal }
var distance_cache = {}


func _init(world_map):
	world = world_map
	rng.randomize()


func play_turn(nation):
	distance_cache.clear()
	# Artillery fires first, before friendly units move into its way.
	var units = world.get_units().filter(func(u): return u.nation == nation)
	units.sort_custom(func(a, b): return (not a.move_and_fire) and b.move_and_fire)

	for unit in units:
		if world.game_over:
			return
		if not is_instance_valid(unit) or not unit.is_in_group("units"):
			continue
		await act(unit)
		await wait(STEP_DELAY)

	if world.game_over:
		return

	build_units(nation)
	await wait(STEP_DELAY)


func wait(seconds):
	await world.get_tree().create_timer(seconds).timeout


func alive(unit) -> bool:
	return is_instance_valid(unit) and unit.is_in_group("units") and not world.game_over


# ------------------------------------------------------------
# ONE UNIT
# ------------------------------------------------------------

func act(unit):
	world.focus_camera_on(unit)

	# 1. Keep capturing a property we are standing on.
	if world.can_capture_now(unit):
		world.do_capture(unit)
		unit.finish_turn()
		return

	# 2. Resupply if it is badly needed and possible right here.
	if needs_supply(unit) and world.can_supply_now(unit):
		world.do_supply(unit)

	# 3. Attack from where we stand.
	var target = best_target_from(unit, unit.hex_position)
	if target and alive(unit):
		world.attack_unit(unit, target)
		await world.wait_for_combat_scene()
		await wait(STEP_DELAY)
		return

	if not alive(unit) or not world.can_move(unit):
		return

	unit.reachable_cells = world.get_reachable_hexes(unit)

	# 4. Move somewhere we can attack from (not for artillery).
	if unit.move_and_fire:
		var plan = best_move_and_attack(unit)
		if not plan.is_empty():
			await move(unit, plan["cell"])
			if alive(unit) and alive(plan["target"]) and world.can_attack(unit, plan["target"]):
				world.attack_unit(unit, plan["target"])
				await world.wait_for_combat_scene()
				await wait(STEP_DELAY)
			return

	# 5. Head for an objective.
	var goal = choose_goal(unit)
	if goal == null:
		unit.finish_turn()
		return

	var cell = best_cell_toward(unit, goal)
	if cell != unit.hex_position:
		await move(unit, cell)

	if not alive(unit):
		return

	# Start capturing, or shoot if something came into range.
	if world.can_capture_now(unit):
		world.do_capture(unit)
	elif needs_supply(unit) and world.can_supply_now(unit):
		world.do_supply(unit)
	else:
		target = best_target_from(unit, unit.hex_position)
		if target:
			world.attack_unit(unit, target)
			await world.wait_for_combat_scene()
			await wait(STEP_DELAY)

	if alive(unit):
		unit.finish_turn()


func move(unit, cell):
	var steps = world.get_move_path(unit, cell).size()
	world.move_unit_to_cell(unit, cell)
	world.deselect_all_units()
	await wait(unit.get_move_time(steps) + 0.05)


func needs_supply(unit) -> bool:
	return (
		unit.hp < unit.max_hp * 0.4
		or unit.ammo <= 1
		or unit.fuel < unit.max_fuel * 0.3
	)


# ------------------------------------------------------------
# ATTACK CHOICE
# ------------------------------------------------------------

# Best enemy to hit if the unit stood on `cell` (null if none worth it).
func best_target_from(unit, cell):
	var original = unit.hex_position
	unit.hex_position = cell

	var best = null
	var best_score = 0.0
	for enemy in world.get_units():
		if enemy.nation == unit.nation or not world.can_attack(unit, enemy):
			continue
		var score = attack_score(unit, enemy)
		if score > best_score:
			best_score = score
			best = enemy

	unit.hex_position = original
	return best


# Value of damage dealt minus value of damage taken back.
func attack_score(unit, enemy) -> float:
	var weapon = world.best_weapon(unit, enemy)
	if weapon < 0:
		return 0.0
	var outcome = world.predict_attack(unit, enemy, weapon)
	var damage = outcome["damage"]
	var enemy_value = UnitCatalog.get_cost(enemy.unit_name) if UnitCatalog.has_type(enemy.unit_name) else 500
	var own_value = UnitCatalog.get_cost(unit.unit_name) if UnitCatalog.has_type(unit.unit_name) else 500

	var score = min(damage, enemy.hp) * enemy_value / 100.0
	if damage >= enemy.hp:
		score += enemy_value * 0.5
	else:
		score -= min(outcome["counter"], unit.hp) * own_value / 100.0 * 0.8
	# Missiles are limited: save them for targets worth the shot.
	if weapon > 0 and unit.get_weapon_ammo(weapon) <= 1 and enemy_value < own_value * 0.4:
		score *= 0.6
	return score


func best_move_and_attack(unit) -> Dictionary:
	var best = {}
	var best_score = 0.0
	for cell in unit.reachable_cells.keys():
		if cell == unit.hex_position:
			continue
		var original = unit.hex_position
		unit.hex_position = cell
		var target = null
		var score = 0.0
		for enemy in world.get_units():
			if enemy.nation == unit.nation or not world.in_attack_range(unit, enemy):
				continue
			var s = attack_score(unit, enemy)
			if s > score:
				score = s
				target = enemy
		unit.hex_position = original
		if target == null:
			continue
		# Prefer good defensive terrain to attack from.
		score += TerrainDatabase.get_defense_bonus(world.get_terrain_name(cell)) * 0.5
		if score > best_score:
			best_score = score
			best = { "cell": cell, "target": target }
	return best


# ------------------------------------------------------------
# MOVEMENT GOALS
# ------------------------------------------------------------

func choose_goal(unit):
	var candidates = []   # [cell, weight] - lower weight = more attractive

	# Damaged or empty: go home for supplies.
	if needs_supply(unit):
		for p in world.properties.values():
			var occupant = world.get_unit_at(p.hex_position)
			if p.nation == unit.nation and world.can_resupply(p, unit) and (occupant == null or occupant == unit):
				candidates.append([p.hex_position, 0.6])
		var goal = pick_closest_goal(unit, candidates)
		if goal != null:
			return goal
		candidates.clear()

	# Infantry: take property (capitals are worth a detour).
	if unit.can_capture:
		for prop in world.properties.values():
			if prop.nation == unit.nation:
				continue
			var occupant = world.get_unit_at(prop.hex_position)
			if occupant and occupant != unit and occupant.nation == unit.nation and occupant.can_capture:
				continue
			var weight = 1.0
			if prop.property_type == "Capital":
				weight = 0.5
			elif prop.nation != Nations.NEUTRAL:
				weight = 0.8
			candidates.append([prop.hex_position, weight])
		var goal = pick_closest_goal(unit, candidates)
		if goal != null:
			return goal
		candidates.clear()

	# Everyone else: enemies this unit can hurt, then enemy property.
	for enemy in world.get_units():
		if enemy.nation != unit.nation and unit.can_hurt(enemy.target_class):
			candidates.append([enemy.hex_position, 1.0])
	for prop in world.properties.values():
		if prop.nation != unit.nation and prop.nation != Nations.NEUTRAL:
			candidates.append([prop.hex_position, 1.3 if prop.property_type != "Capital" else 0.9])
	return pick_closest_goal(unit, candidates)


# Of the candidate goals, the one with the cheapest real route (by this
# unit's terrain costs), weighted. Unreachable goals are skipped.
func pick_closest_goal(unit, candidates: Array):
	# Only path-check the nearest few by straight distance (speed).
	candidates.sort_custom(func(a, b):
		return world.hex_distance(unit.hex_position, a[0]) * a[1] < world.hex_distance(unit.hex_position, b[0]) * b[1])
	var best = null
	var best_score = INF
	for k in min(candidates.size(), 6):
		var goal = candidates[k][0]
		var field = get_distance_field(goal, unit.move_type)
		if not field.has(unit.hex_position):
			continue
		var score = field[unit.hex_position] * candidates[k][1]
		if score < best_score:
			best_score = score
			best = goal
	return best


# Cost for a unit of `move_type` to reach `goal` from every cell
# (units ignored). Uses a bucket queue since costs are small integers.
func get_distance_field(goal: Vector2i, move_type: String) -> Dictionary:
	var key = move_type + "|" + str(goal.x) + "," + str(goal.y)
	if distance_cache.has(key):
		return distance_cache[key]

	var field = { goal: 0 }
	var buckets = { 0: [goal] }
	var current = 0
	var remaining = 1
	while remaining > 0:
		if not buckets.has(current) or buckets[current].is_empty():
			current += 1
			continue
		var cell = buckets[current].pop_back()
		remaining -= 1
		if field[cell] < current:
			continue
		for neighbor in world.get_neighbors(cell):
			if world.tilemap.get_cell_source_id(neighbor) == -1:
				continue
			# Cost of stepping from neighbor into cell.
			var step = world.get_terrain_cost(cell, move_type)
			if step >= TerrainDatabase.IMPASSABLE:
				continue
			var cost = current + step
			if not field.has(neighbor) or cost < field[neighbor]:
				field[neighbor] = cost
				if not buckets.has(cost):
					buckets[cost] = []
				buckets[cost].append(neighbor)
				remaining += 1

	distance_cache[key] = field
	return field


func nearest(from: Vector2i, things: Array):
	var best = null
	var best_distance = INF
	for thing in things:
		var distance = world.hex_distance(from, thing.hex_position)
		if distance < best_distance:
			best_distance = distance
			best = thing
	return best


# Reachable cell that gets closest to the goal. Artillery tries to stop
# at the edge of its range instead of driving into contact.
func best_cell_toward(unit, goal: Vector2i) -> Vector2i:
	var field = get_distance_field(goal, unit.move_type)
	var best = unit.hex_position
	var best_score = INF
	for cell in unit.reachable_cells.keys():
		if world.get_unit_at(cell) and cell != unit.hex_position:
			continue
		var distance = float(field.get(cell, 999))
		var score = distance
		if not unit.move_and_fire:
			# Artillery: stop about at its range from the goal.
			score = abs(world.hex_distance(cell, goal) - unit.max_range) + distance * 0.05
		# Units that cannot capture should not park on property hexes
		# (it blocks infantry and factories).
		var prop = world.properties.get(cell)
		if prop and not unit.can_capture and prop.nation != unit.nation:
			score += 3.0
		if prop and prop.nation == unit.nation and prop.produces != "" and cell != goal:
			score += 1.5
		score -= TerrainDatabase.get_defense_bonus(world.get_terrain_name(cell)) * 0.01
		if score < best_score:
			best_score = score
			best = cell
	return best


# ------------------------------------------------------------
# PRODUCTION
# ------------------------------------------------------------

const ROLE_WEIGHTS = {
	"ground": { "infantry": 3, "armor": 3, "ifv": 2, "artillery": 2, "air_defense": 1 },
	"air": { "rotary": 3, "fixed_wing": 2, "bomber": 1 },
	"naval": { "naval": 1 },
}


func build_units(nation):
	var my_infantry = world.get_units().filter(
		func(u): return u.nation == nation and u.can_capture).size()
	var enemy_air = world.get_units().filter(
		func(u): return u.nation != nation and u.category == "air").size()

	var sites = world.properties.values().filter(
		func(p): return p.nation == nation and p.produces != "" and world.get_unit_at(p.hex_position) == null)
	# Ground factories first, they are the backbone.
	sites.sort_custom(func(a, b): return a.produces == "ground" and b.produces != "ground")

	for site in sites:
		if not world.can_build_more(nation):
			return
		var role = pick_role(site.produces, my_infantry, enemy_air)
		if role == "":
			continue
		var type_name = pick_unit(nation, role, world.funds[nation])
		if type_name == "" or UnitCatalog.get_cost(type_name) > world.funds[nation]:
			# Fall back to the cheapest thing this site can build.
			var options = UnitCatalog.get_buildable(nation, site.produces)
			if options.is_empty() or UnitCatalog.get_cost(options[0]) > world.funds[nation]:
				continue
			type_name = options[0]
		# Keep some money if it is a luxury purchase on a non-ground site.
		if site.produces != "ground" and world.funds[nation] - UnitCatalog.get_cost(type_name) < 300:
			continue
		world.build_unit(type_name, site.hex_position)
		if UnitCatalog.get_role(type_name) == "infantry":
			my_infantry += 1


# Among the units of a role, usually buy the best one we can afford, but
# sometimes a cheaper one, so armies are mixed.
func pick_unit(nation, role, money) -> String:
	var affordable = []
	for type_name in UnitCatalog.get_units_for_role(nation, role):
		if UnitCatalog.get_cost(type_name) <= money:
			affordable.append(type_name)
	if affordable.is_empty():
		return UnitCatalog.get_unit_for_role(nation, role)
	if rng.randf() < 0.6:
		return affordable[affordable.size() - 1]
	return affordable[rng.randi_range(0, affordable.size() - 1)]


func pick_role(category, my_infantry, enemy_air) -> String:
	if category == "ground" and my_infantry < 3:
		return "infantry"
	var weights = ROLE_WEIGHTS.get(category, {}).duplicate()
	if weights.is_empty():
		return ""
	if category == "ground" and enemy_air > 0:
		weights["air_defense"] = 3
	if category == "air" and enemy_air > 0:
		weights["fixed_wing"] = 3
	var total = 0
	for w in weights.values():
		total += w
	var roll = rng.randi_range(1, total)
	for role in weights.keys():
		roll -= weights[role]
		if roll <= 0:
			return role
	return weights.keys()[0]
