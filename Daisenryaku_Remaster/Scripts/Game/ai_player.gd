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
	landmass.clear()
	landmass_goals.clear()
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

	# Turn to meet the closest enemy it knows about, so flanks and rears
	# are not left open (only units that moved; dug-in units stay put).
	var seen = world.fog.compute_visible(nation) if world.fog.enabled else null
	for unit in units:
		if is_instance_valid(unit) and unit.is_in_group("units") and unit.category != "air" and unit.has_moved:
			world.face_nearest_enemy(unit, seen)

	await clear_production_sites(nation)
	build_units(nation)
	await wait(STEP_DELAY)


# A unit left standing on one of our factories, airports or ports would
# block production there, so it steps off to the nearest free cell.
func clear_production_sites(nation):
	for prop in world.properties.values():
		if prop.nation != nation or prop.produces == "":
			continue
		var unit = world.get_unit_at(prop.hex_position, 0)
		if unit == null or unit.nation != nation or not alive(unit) or not world.can_move(unit):
			continue
		if world.can_capture_now(unit):
			continue
		var cells = world.get_reachable_hexes(unit)
		var best = null
		var best_d = 999
		for cell in cells:
			if world.get_unit_at(cell, world.layer_of(unit)) != null:
				continue
			if world.properties.has(cell) and world.properties[cell].produces != "":
				continue
			var d = world.hex_distance(cell, prop.hex_position)
			if d > 0 and d < best_d:
				best_d = d
				best = cell
		if best != null:
			await move(unit, best)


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

	# Supply trucks and tankers stay with the army instead of fighting.
	if unit.supply_kind != "":
		await act_supplier(unit)
		return

	# Landing ships ferry stranded ground units across the water.
	if world.is_sealift(unit):
		await act_sealift(unit)
		return

	# Ground units with nothing to take on their own island board a
	# landing ship next to them.
	if unit.category == "ground" and world.can_board_now(unit) and is_stranded(unit) \
			and world.transports_near(unit).any(func(t): return world.is_sealift(t)):
		world.board_transport(unit)
		return

	# Transport helicopters ferry infantry to far-away objectives.
	if unit.transport_capacity > 0:
		await act_transport(unit)
		return

	# Carriers launch serviced aircraft and keep their distance.
	if unit.carrier_capacity > 0:
		await act_carrier(unit)
		return

	# Infantry far from its objective boards a waiting helicopter.
	if unit.can_capture and world.can_board_now(unit) and capture_goal_distance(unit) > 6:
		world.board_transport(unit)
		return

	# Submarines fight submerged.
	if unit.is_submarine and not unit.submerged and world.can_toggle_dive(unit):
		world.toggle_dive(unit)

	# Aircraft low on fuel or ammo next to a carrier land on it.
	if unit.is_flying() and needs_supply(unit) and world.can_embark_now(unit):
		world.embark_on_carrier(unit)
		return

	# 2. Aircraft: stay landed at a base while resupplying, otherwise
	# take off and pick a layer.
	if unit.is_flying():
		if unit.altitude == 0:
			if needs_supply(unit) and on_supply_site(unit):
				unit.finish_turn()
				return
			take_off(unit)
		else:
			pick_altitude(unit)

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
		world.occupancy = world.build_occupancy()
		var plan = best_move_and_attack(unit)
		world.occupancy = null
		if not plan.is_empty():
			await move(unit, plan["cell"])
			if alive(unit) and alive(plan["target"]) and world.can_attack(unit, plan["target"]):
				world.attack_unit(unit, plan["target"])
				await world.wait_for_combat_scene()
				await wait(STEP_DELAY)
			return

	# 5. Head for an objective.
	world.occupancy = world.build_occupancy()
	var goal = choose_goal(unit)
	world.occupancy = null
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
	elif unit.is_flying() and needs_supply(unit) and world.can_embark_now(unit):
		world.embark_on_carrier(unit)
		return
	elif unit.is_flying() and needs_supply(unit) and on_supply_site(unit):
		# Home base reached: land and resupply over the next turns.
		while world.can_change_altitude(unit, -1):
			world.change_altitude(unit, -1)
	else:
		target = best_target_from(unit, unit.hex_position)
		if target:
			world.attack_unit(unit, target)
			await world.wait_for_combat_scene()
			await wait(STEP_DELAY)

	# Ground units that could not fight and have enemies close dig in.
	if alive(unit) and should_dig_in(unit):
		unit.set_fortified(true)
		print(unit.unit_name, " digs in")

	if alive(unit):
		unit.finish_turn()


func should_dig_in(unit) -> bool:
	if unit.category != "ground" or unit.attacked_this_turn or unit.action_points <= 0 or unit.supply_kind != "":
		return false
	if world.is_water_cell(unit.hex_position):
		return false
	if world.can_capture_now(unit) or (world.properties.has(unit.hex_position) and world.properties[unit.hex_position].capturing_nation == unit.nation):
		return false
	for enemy in world.get_units():
		if world.is_enemy(enemy.nation, unit.nation) and world.hex_distance(enemy.hex_position, unit.hex_position) <= 3:
			return true
	return false


func move(unit, cell):
	var steps = world.get_move_path(unit, cell).size()
	world.move_unit_to_cell(unit, cell)
	world.deselect_all_units()
	await wait(unit.get_move_time(steps) + 0.05)


# ------------------------------------------------------------
# AIR LAYERS
# ------------------------------------------------------------

func on_supply_site(unit) -> bool:
	var prop = world.properties.get(unit.hex_position)
	return prop != null and prop.nation == unit.nation and world.is_supply_site(prop, unit)


func take_off(unit):
	while unit.altitude < 1 and world.can_change_altitude(unit, 1):
		world.change_altitude(unit, 1)
	pick_altitude(unit)


# Danger to an aircraft at a layer: enemy air defense near it that can
# reach that layer, weighted by how hard it hits there.
func layer_danger(unit, layer: int) -> float:
	var danger = 0.0
	var saved = unit.altitude
	unit.altitude = layer
	for enemy in world.get_units():
		if world.are_allies(enemy.nation, unit.nation) or enemy.is_flying():
			continue
		var reach = 0
		for w in enemy.get_weapon_count():
			if enemy.get_weapon_attack(w, "air") > 0 and enemy.get_weapon_ammo(w) > 0 and not world.altitude_blocks(enemy, unit, w):
				reach = max(reach, enemy.get_weapon_range(w).y)
		if reach == 0:
			continue
		var distance = world.hex_distance(enemy.hex_position, unit.hex_position)
		if distance > reach + enemy.movement / 2 + 2:
			continue
		var best = 0.0
		for w in enemy.get_weapon_count():
			if enemy.get_weapon_attack(w, "air") > 0 and not world.altitude_blocks(enemy, unit, w):
				best = max(best, enemy.get_weapon_attack(w, "air") * world.altitude_factor(enemy, unit, w))
		danger += best
	unit.altitude = saved
	return danger


# Climb or descend (one step at a time, free) toward the best layer:
# low enough to hit hard, high enough to stay out of reach of guns, and
# lower when fuel runs short.
func pick_altitude(unit):
	var best_layer = unit.altitude
	var best_score = -INF
	for layer in range(1, unit.max_altitude + 1):
		if abs(layer - unit.altitude) > unit.altitude_steps_left:
			continue
		var score = -layer_danger(unit, layer)
		# Attack value: low hits ground targets harder.
		var strike = 1.0 if layer <= 1 else (0.9 if layer == 2 else 0.7)
		if UnitCatalog.get_role(unit.unit_name) == "bomber":
			strike = 1.0
		score += strike * 40.0
		# Fuel: higher layers burn more.
		var fuel_left = float(unit.fuel) / max(unit.max_fuel, 1)
		score -= unit.ALTITUDE_FUEL[layer] * (30.0 if fuel_left < 0.4 else 8.0)
		if score > best_score:
			best_score = score
			best_layer = layer
	while unit.altitude < best_layer and world.can_change_altitude(unit, 1):
		world.change_altitude(unit, 1)
	while unit.altitude > best_layer and world.can_change_altitude(unit, -1):
		world.change_altitude(unit, -1)


# ------------------------------------------------------------
# SUPPLY VEHICLES
# ------------------------------------------------------------

# Move next to the friendly units that need supply most (or, if none
# do, behind the main group). Supply itself happens at turn start.
func act_supplier(unit):
	if unit.is_flying() and unit.altitude == 0:
		take_off(unit)
	if not world.can_move(unit):
		unit.finish_turn()
		return
	unit.reachable_cells = world.get_reachable_hexes(unit)
	var best = unit.hex_position
	var best_score = -INF
	for cell in unit.reachable_cells.keys():
		if world.get_unit_at(cell, world.layer_of(unit)) and cell != unit.hex_position:
			continue
		var score = 0.0
		for other in world.get_units():
			if other.nation != unit.nation or other == unit:
				continue
			var fits = other.is_flying() if unit.supply_kind == "air" else (other.category == "naval" if unit.supply_kind == "naval" else other.category == "ground")
			if not fits:
				continue
			var d = world.hex_distance(cell, other.hex_position)
			var need = 1.0 - min(float(other.fuel) / max(other.max_fuel, 1), float(other.ammo) / max(other.max_ammo, 1) if other.max_ammo > 0 else 1.0)
			if d == 1:
				score += 2.0 + need * 6.0
			else:
				score -= d * 0.05
		# Stay out of enemy reach.
		for enemy in world.get_units():
			if world.is_enemy(enemy.nation, unit.nation) and world.hex_distance(cell, enemy.hex_position) <= 2:
				score -= 4.0
		if score > best_score:
			best_score = score
			best = cell
	if best != unit.hex_position:
		await move(unit, best)
	if alive(unit):
		unit.finish_turn()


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
		if world.are_allies(enemy.nation, unit.nation) or not world.can_attack(unit, enemy):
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
	# Finish off damaged units, and pile on targets our allies are fighting.
	if enemy.hp < 100:
		score += (100 - enemy.hp) * enemy_value / 400.0
	if allied_neighbors(enemy, unit.nation) > 0:
		score *= 1.15
	# Missiles are limited: save them for targets worth the shot.
	if weapon > 0 and unit.get_weapon_ammo(weapon) <= 1 and enemy_value < own_value * 0.4:
		score *= 0.6
	return score


# Units of other friendly nations (not our own) next to this cell.
func allied_neighbors(target, nation) -> int:
	var count = 0
	for cell in world.get_neighbors(target.hex_position):
		var u = world.get_unit_at(cell)
		if u and u.nation != nation and world.are_allies(u.nation, nation):
			count += 1
	return count


func best_move_and_attack(unit) -> Dictionary:
	var best = {}
	var best_score = 0.0
	# Submerged subs we have not found are not targets.
	var hidden = {}
	for enemy in world.get_units():
		if world.is_hidden_sub(enemy, unit.nation):
			hidden[enemy] = true
	# Only enemies that could be in reach after this move are worth checking.
	var reach = unit.movement + 1
	for w in unit.get_weapon_count():
		reach = max(reach, unit.movement + unit.get_weapon_range(w).y)
	var enemies = world.get_units().filter(func(e):
		return not world.are_allies(e.nation, unit.nation) and not hidden.has(e) \
			and world.hex_distance(unit.hex_position, e.hex_position) <= reach)
	if enemies.is_empty():
		return best
	for cell in unit.reachable_cells.keys():
		if cell == unit.hex_position:
			continue
		var original = unit.hex_position
		var saved_occupancy = world.occupancy_shift(unit, cell)
		unit.hex_position = cell
		var target = null
		var score = 0.0
		for enemy in enemies:
			if not world.in_attack_range(unit, enemy):
				continue
			var s = attack_score(unit, enemy)
			if s > score:
				score = s
				target = enemy
		unit.hex_position = original
		world.occupancy_restore(unit, saved_occupancy)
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
			var occupant = world.get_unit_at(p.hex_position, 0)
			if p.nation == unit.nation and world.is_supply_site(p, unit) and (occupant == null or occupant == unit):
				candidates.append([p.hex_position, 0.6])
		if unit.is_flying() and unit.carrier_ops:
			for c in world.get_units():
				if c.nation == unit.nation and c.carrier_capacity > c.cargo.size():
					candidates.append([c.hex_position, 0.5])
		var goal = pick_closest_goal(unit, candidates)
		if goal != null:
			return goal
		candidates.clear()

	# Infantry: take property (capitals are worth a detour).
	if unit.can_capture:
		for prop in world.properties.values():
			if world.are_allies(prop.nation, unit.nation):
				continue
			var occupant = world.get_unit_at(prop.hex_position, 0)
			if occupant and occupant != unit and world.are_allies(occupant.nation, unit.nation) and occupant.can_capture:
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
		if world.is_enemy(enemy.nation, unit.nation) and unit.can_hurt(enemy.get_target_class()) and not world.is_hidden_sub(enemy, unit.nation):
			# Help allies who are already fighting this enemy.
			candidates.append([enemy.hex_position, 0.75 if allied_neighbors(enemy, unit.nation) > 0 else 1.0])
	for prop in world.properties.values():
		if world.is_enemy(prop.nation, unit.nation):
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
		if world.get_unit_at(cell, world.layer_of(unit)) and cell != unit.hex_position:
			continue
		var distance = float(field.get(cell, 999))
		var score = distance
		if not unit.move_and_fire:
			# Artillery: stop about at its range from the goal.
			score = abs(world.hex_distance(cell, goal) - unit.max_range) + distance * 0.05
		# Units that cannot capture should not park on property hexes
		# (it blocks infantry and factories).
		var prop = world.properties.get(cell)
		if prop and not unit.can_capture and not world.are_allies(prop.nation, unit.nation):
			score += 3.0
		if prop and prop.nation == unit.nation and prop.produces != "" and cell != goal:
			score += 1.5
		score -= TerrainDatabase.get_defense_bonus(world.get_terrain_name(cell)) * 0.01
		if score < best_score:
			best_score = score
			best = cell
	return best


# ------------------------------------------------------------
# TRANSPORT HELICOPTERS
# ------------------------------------------------------------

# Path cost from the infantry to its nearest capture objective.
func capture_goal_distance(unit) -> float:
	var best = INF
	for prop in world.properties.values():
		if world.are_allies(prop.nation, unit.nation):
			continue
		best = min(best, world.hex_distance(unit.hex_position, prop.hex_position))
	return best


# Loaded: fly toward the nearest property worth taking, land on flat
# ground near it and set the troops down. Empty: go to infantry that is
# far from any objective, land next to it and wait for it to board.
func act_transport(unit):
	if not unit.cargo.is_empty() and unit.is_landed():
		var goal = nearest_capture_target(unit)
		while not unit.cargo.is_empty() and world.can_unload_now(unit):
			var cells = world.unload_cells(unit)
			if goal != null:
				cells.sort_custom(func(a, b): return world.hex_distance(a, goal) < world.hex_distance(b, goal))
			world.unload_to(unit, cells[0])
			await wait(STEP_DELAY)
		if unit.cargo.is_empty():
			unit.finish_turn()
			return
	var goal = null
	if not unit.cargo.is_empty():
		goal = nearest_capture_target(unit)
	else:
		# Stay landed if troops next to us are about to board.
		if unit.is_landed():
			for other in world.get_units():
				if other.nation == unit.nation and other.can_capture and world.hex_distance(other.hex_position, unit.hex_position) == 1 \
						and not other.is_done() and capture_goal_distance(other) > 6:
					unit.finish_turn()
					return
		var best_d = INF
		for other in world.get_units():
			if other.nation != unit.nation or not other.can_capture or capture_goal_distance(other) <= 6:
				continue
			var d = world.hex_distance(other.hex_position, unit.hex_position)
			if d < best_d:
				best_d = d
				goal = other.hex_position
	if goal == null:
		if unit.is_flying() and unit.altitude == 0:
			unit.finish_turn()
			return
		goal = choose_goal(unit)
	if goal == null:
		unit.finish_turn()
		return
	if unit.altitude == 0:
		take_off(unit)
	if not world.can_move(unit):
		unit.finish_turn()
		return
	unit.reachable_cells = world.get_reachable_hexes(unit)
	# Land on flat ground as close to the goal as possible, away from
	# enemy units.
	var best = unit.hex_position
	var best_score = INF
	for cell in unit.reachable_cells.keys():
		if world.get_unit_at(cell, world.layer_of(unit)) and cell != unit.hex_position:
			continue
		var score = float(world.hex_distance(cell, goal))
		if not world.get_terrain_name(cell) in world.HELI_LANDING:
			score += 2.5
		for enemy in world.get_units():
			if world.is_enemy(enemy.nation, unit.nation) and world.hex_distance(cell, enemy.hex_position) <= 2:
				score += 3.0
		if score < best_score:
			best_score = score
			best = cell
	if best != unit.hex_position:
		await move(unit, best)
	if not alive(unit):
		return
	if world.hex_distance(unit.hex_position, goal) <= 3 or unit.cargo.is_empty():
		while unit.altitude > 0 and world.can_change_altitude(unit, -1):
			world.change_altitude(unit, -1)
	if alive(unit):
		unit.finish_turn()


func nearest_capture_target(unit):
	var best = null
	var best_d = INF
	for prop in world.properties.values():
		if world.are_allies(prop.nation, unit.nation):
			continue
		var occupant = world.get_unit_at(prop.hex_position, 0)
		if occupant and world.are_allies(occupant.nation, unit.nation):
			continue
		var d = world.hex_distance(unit.hex_position, prop.hex_position) * (0.6 if prop.property_type == "Capital" else 1.0)
		if d < best_d:
			best_d = d
			best = prop.hex_position
	return best


# ------------------------------------------------------------
# CARRIERS
# ------------------------------------------------------------

func act_carrier(unit):
	# Launch every serviced aircraft, toward the enemy.
	var enemy_cell = null
	var best_d = INF
	for enemy in world.get_units():
		if world.is_enemy(enemy.nation, unit.nation):
			var d = world.hex_distance(enemy.hex_position, unit.hex_position)
			if d < best_d:
				best_d = d
				enemy_cell = enemy.hex_position
	while world.can_launch_now(unit) and world.next_launch(unit).get("ready", false):
		var cells = world.unload_cells(unit)
		if enemy_cell != null:
			cells.sort_custom(func(a, b): return world.hex_distance(a, enemy_cell) < world.hex_distance(b, enemy_cell))
		world.launch_to(unit, cells[0])
		await wait(STEP_DELAY)
	# Shoot at anything in reach, then stand off 4-5 hexes from the enemy.
	var target = best_target_from(unit, unit.hex_position)
	if target:
		world.attack_unit(unit, target)
		await world.wait_for_combat_scene()
	if alive(unit) and world.can_move(unit) and enemy_cell != null:
		unit.reachable_cells = world.get_reachable_hexes(unit)
		var best = unit.hex_position
		var best_score = INF
		for cell in unit.reachable_cells.keys():
			if world.get_unit_at(cell, world.layer_of(unit)) and cell != unit.hex_position:
				continue
			var nearest_enemy = INF
			for enemy in world.get_units():
				if world.is_enemy(enemy.nation, unit.nation):
					nearest_enemy = min(nearest_enemy, world.hex_distance(cell, enemy.hex_position))
			var score = abs(nearest_enemy - 5.0) + (3.0 if nearest_enemy < 3 else 0.0)
			if score < best_score:
				best_score = score
				best = cell
		if best != unit.hex_position:
			await move(unit, best)
	if alive(unit):
		unit.finish_turn()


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
		func(u): return world.is_enemy(u.nation, nation) and u.category == "air").size()

	var sites = world.properties.values().filter(
		func(p): return p.nation == nation and p.produces != "" and world.get_unit_at(p.hex_position, 0) == null)
	# Ground factories first, they are the backbone.
	var order = { "ground": 0, "naval": 1, "air": 2 }
	sites.sort_custom(func(a, b): return order.get(a.produces, 3) < order.get(b.produces, 3))

	# Midgame, save up for a first carrier: hold back on aircraft until
	# there is enough money for it.
	var carrier_fund = carrier_savings_target(nation, sites)
	for site in sites:
		if not world.can_build_more(nation):
			return
		var type_name = pick_support(nation, site.produces)
		if type_name == "":
			var role = pick_role(site.produces, my_infantry, enemy_air)
			if role == "":
				continue
			type_name = pick_unit(nation, role, world.funds[nation])
		if type_name == "" or UnitCatalog.get_cost(type_name) > world.funds[nation]:
			# Fall back to the cheapest thing this site can build.
			var options = UnitCatalog.get_buildable(nation, site.produces)
			if options.is_empty() or UnitCatalog.get_cost(options[0]) > world.funds[nation]:
				continue
			type_name = options[0]
		# Keep some money if it is a luxury purchase on a non-ground site.
		# (Rich sides spend freely instead of hoarding.)
		if site.produces != "ground" and world.funds[nation] < 2000 and world.funds[nation] - UnitCatalog.get_cost(type_name) < 300:
			continue
		if carrier_fund > 0 and site.produces == "air" and world.funds[nation] - UnitCatalog.get_cost(type_name) < carrier_fund:
			continue
		world.build_unit(type_name, site.hex_position)
		if UnitCatalog.get_role(type_name) == "infantry":
			my_infantry += 1


# How much money to keep for a first carrier (0 = not saving).
func carrier_savings_target(nation, sites) -> int:
	if world.turn_number < 6 or not sites.any(func(p): return p.produces == "naval"):
		return 0
	if world.get_units().any(func(u): return u.nation == nation and u.carrier_capacity > 0):
		return 0
	if not UnitCatalog.get_buildable(nation, "air").any(func(t): return UnitCatalog.get_data(t).get("carrier_ops", false)):
		return 0
	var cheapest = 0
	for t in UnitCatalog.get_buildable(nation, "naval"):
		if str(UnitCatalog.get_data(t).get("naval_class", "")) == "carrier":
			var c = UnitCatalog.get_cost(t)
			if cheapest == 0 or c < cheapest:
				cheapest = c
	return cheapest + 200 if cheapest > 0 else 0


# Once the army is big enough, keep one supply truck per 8 ground units
# and one tanker when we have 3+ aircraft.
func pick_support(nation, produces) -> String:
	var mine = world.get_units().filter(func(u): return u.nation == nation)
	var kind = "ground" if produces == "ground" else ("air" if produces == "air" else "")
	if produces == "naval":
		return pick_ship(nation, mine)
	if kind == "":
		return ""
	# A transport helicopter for every 6 infantry, from airports.
	if produces == "air":
		# Fill empty carrier decks with carrier jets.
		var deck_space = 0
		for c in mine:
			deck_space += max(0, c.carrier_capacity - c.cargo.size())
		var deck_jets = mine.filter(func(u): return u.is_flying() and u.carrier_ops and not u.is_helicopter).size()
		if deck_space > 0 and deck_jets < 4 and rng.randf() < 0.6:
			var jets = UnitCatalog.get_buildable(nation, produces).filter(func(t):
				var d = UnitCatalog.get_data(t)
				return d.get("carrier_ops", false) and UnitCatalog.get_cost(t) <= world.funds[nation])
			if not jets.is_empty():
				return jets[jets.size() - 1]
		var infantry = mine.filter(func(u): return u.can_capture).size()
		var lifts = mine.filter(func(u): return u.transport_capacity > 0).size()
		if infantry >= 4 and lifts < infantry / 6 + 1 and rng.randf() < 0.5:
			for type_name in UnitCatalog.get_buildable(nation, produces):
				var d = UnitCatalog.get_data(type_name)
				if d.has("transport") and not d.has("supply") and UnitCatalog.get_cost(type_name) <= world.funds[nation]:
					return type_name
	var have = mine.filter(func(u): return u.supply_kind == kind).size()
	var served = mine.filter(func(u): return (u.category == "ground") if kind == "ground" else u.is_flying()).size()
	var want = served / 8 if kind == "ground" else (1 if served >= 3 else 0)
	if have >= want:
		return ""
	for type_name in UnitCatalog.get_buildable(nation, produces):
		if UnitCatalog.get_data(type_name).get("supply", "") == kind and UnitCatalog.get_cost(type_name) <= world.funds[nation]:
			return type_name
	return ""


# Ships by class: a balanced fleet, at most one carrier (only if we
# have aircraft that can use it), submarines when the enemy has ships.
const NAVAL_WEIGHTS = { "destroyer": 3, "frigate": 3, "submarine": 3, "corvette": 2, "cruiser": 1, "patrol": 1, "drone boat": 2, "carrier": 1 }


func pick_ship(nation, mine) -> String:
	var options = UnitCatalog.get_buildable(nation, "naval").filter(func(t): return UnitCatalog.get_cost(t) <= world.funds[nation])
	if options.is_empty():
		return ""
	var carriers = mine.filter(func(u): return u.carrier_capacity > 0).size()
	var flyers = mine.filter(func(u): return u.is_flying() and u.carrier_ops).size()
	# A carrier is worth it if we have (or can buy) jets for its deck and
	# can still afford a few escorts afterwards.
	# One supply ship once the fleet has 4+ ships.
	var tenders = mine.filter(func(u): return u.supply_kind == "naval").size()
	var warships = mine.filter(func(u): return u.category == "naval" and u.supply_kind == "").size()
	if tenders < warships / 5 and warships >= 4 and rng.randf() < 0.5:
		for t in options:
			if UnitCatalog.get_data(t).get("supply", "") == "naval":
				return t
	var deck_jets_buildable = UnitCatalog.get_buildable(nation, "air").any(func(t): return UnitCatalog.get_data(t).get("carrier_ops", false))
	var carrier_ok = carriers < 1 + flyers / 8 and (flyers >= 2 or deck_jets_buildable)
	# A landing ship when ground units are stuck on an island with nothing
	# left to take (one at a time).
	var lifts = mine.filter(func(u): return world.is_sealift(u)).size()
	var stuck = mine.filter(func(u): return u.category == "ground" and is_stranded(u)).size()
	if lifts == 0 and stuck >= 2:
		var ships = options.filter(func(t): return str(UnitCatalog.get_data(t).get("naval_class", "")) == "landing")
		if not ships.is_empty():
			ships.sort_custom(func(a, b): return UnitCatalog.get_data(a).get("transport", 0) > UnitCatalog.get_data(b).get("transport", 0))
			return ships[0]
	var by_class = {}
	for t in options:
		var cls = str(UnitCatalog.get_data(t).get("naval_class", "destroyer"))
		if cls == "landing" or cls == "supply":
			continue
		if cls == "carrier" and (not carrier_ok or world.funds[nation] < UnitCatalog.get_cost(t) + 200):
			continue
		if not by_class.has(cls):
			by_class[cls] = []
		by_class[cls].append(t)
	if by_class.is_empty():
		return ""
	# The first carrier is a priority once we can afford it.
	if by_class.has("carrier") and carriers == 0 and rng.randf() < 0.7:
		return by_class["carrier"][0]
	var total = 0
	for cls in by_class.keys():
		total += NAVAL_WEIGHTS.get(cls, 1)
	var roll = rng.randi_range(1, total)
	for cls in by_class.keys():
		roll -= NAVAL_WEIGHTS.get(cls, 1)
		if roll <= 0:
			var list = by_class[cls]
			list.sort_custom(func(a, b): return UnitCatalog.get_cost(a) < UnitCatalog.get_cost(b))
			return list[list.size() - 1] if rng.randf() < 0.6 else list[rng.randi_range(0, list.size() - 1)]
	return ""


# Among the units of a role, usually buy the best one we can afford, but
# sometimes a cheaper one, so armies are mixed.
func pick_unit(nation, role, money) -> String:
	var affordable = []
	for type_name in UnitCatalog.get_units_for_role(nation, role):
		var data = UnitCatalog.get_data(type_name)
		if data.has("supply") or data.has("transport"):
			continue
		if UnitCatalog.get_cost(type_name) <= money:
			affordable.append(type_name)
	if affordable.is_empty():
		return UnitCatalog.get_unit_for_role(nation, role)
	if rng.randf() < (0.85 if money > 3000 else 0.6):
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


# ------------------------------------------------------------
# LANDING SHIPS
# ------------------------------------------------------------
# Land is split into landmasses: hexes a soldier can walk (or wade)
# between. A ground unit is stranded when its landmass holds nothing it
# could capture. Landing ships pick stranded units up and set them down
# on the shore nearest an objective.
var landmass = {}         # cell -> landmass id (rebuilt every turn)
var landmass_goals = {}   # nation -> {landmass id: true} with something to take

func landmass_of(cell) -> int:
	if landmass.is_empty():
		var next_id = 0
		for start in world.tilemap.get_used_cells():
			if landmass.has(start) or world.get_terrain_cost(start, "foot") >= TerrainDatabase.IMPASSABLE:
				continue
			var queue = [start]
			landmass[start] = next_id
			while not queue.is_empty():
				var c = queue.pop_back()
				for n in world.get_neighbors(c):
					if not landmass.has(n) and world.tilemap.get_cell_source_id(n) != -1 \
							and world.get_terrain_cost(n, "foot") < TerrainDatabase.IMPASSABLE:
						landmass[n] = next_id
						queue.append(n)
			next_id += 1
	return int(landmass.get(cell, -1))


func is_stranded(unit) -> bool:
	if unit.category != "ground":
		return false
	if not landmass_goals.has(unit.nation):
		var goals = {}
		for prop in world.properties.values():
			if not world.are_allies(prop.nation, unit.nation):
				goals[landmass_of(prop.hex_position)] = true
		landmass_goals[unit.nation] = goals
	return not landmass_goals[unit.nation].has(landmass_of(unit.hex_position))


func act_sealift(unit):
	if not unit.cargo.is_empty():
		var goal = nearest_capture_target(unit)
		if not world.can_unload_now(unit) and world.can_move(unit) and goal != null:
			# Sail to the shallows (or a port) nearest the objective.
			unit.reachable_cells = world.get_reachable_hexes(unit)
			var best = unit.hex_position
			var best_score = INF
			for cell in unit.reachable_cells.keys():
				if (world.get_unit_at(cell, world.layer_of(unit)) and cell != unit.hex_position) or not world.get_terrain_name(cell) in world.LANDING_TERRAIN:
					continue
				var shore = world.get_neighbors(cell).any(func(n): return world.get_terrain_cost(n, "foot") < TerrainDatabase.IMPASSABLE and not world.is_water_cell(n))
				if not shore:
					continue
				var score = float(world.hex_distance(cell, goal))
				for enemy in world.get_units():
					if world.is_enemy(enemy.nation, unit.nation) and world.hex_distance(cell, enemy.hex_position) <= 1:
						score += 4.0
				if score < best_score:
					best_score = score
					best = cell
			if best == unit.hex_position:
				# No landing spot in reach this turn: head for the goal.
				var g = goal
				for cell in unit.reachable_cells.keys():
					if world.get_unit_at(cell, world.layer_of(unit)) == null and world.hex_distance(cell, g) < world.hex_distance(best, g):
						best = cell
			if best != unit.hex_position:
				await move(unit, best)
			if not alive(unit):
				return
		while not unit.cargo.is_empty() and world.can_unload_now(unit):
			var cells = world.unload_cells(unit)
			if goal != null:
				cells.sort_custom(func(a, b): return world.hex_distance(a, goal) < world.hex_distance(b, goal))
			world.unload_to(unit, cells[0])
			await wait(STEP_DELAY)
		if alive(unit):
			unit.finish_turn()
		return
	# Empty: wait in the shallows next to the nearest stranded unit.
	var target = null
	var best_d = INF
	for other in world.get_units():
		if other.nation == unit.nation and is_stranded(other):
			var d = world.hex_distance(other.hex_position, unit.hex_position)
			if d < best_d:
				best_d = d
				target = other
	if target == null or not world.can_move(unit):
		unit.finish_turn()
		return
	if best_d == 1 and world.at_landing_spot(unit):
		unit.finish_turn()
		return
	unit.reachable_cells = world.get_reachable_hexes(unit)
	var best = unit.hex_position
	var best_score = INF
	for cell in unit.reachable_cells.keys():
		if world.get_unit_at(cell, world.layer_of(unit)) and cell != unit.hex_position:
			continue
		var score = float(world.hex_distance(cell, target.hex_position)) * 2.0
		if not world.get_terrain_name(cell) in world.LANDING_TERRAIN:
			score += 1.5
		if score < best_score:
			best_score = score
			best = cell
	if best != unit.hex_position:
		await move(unit, best)
	if alive(unit):
		unit.finish_turn()
