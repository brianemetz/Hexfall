extends PanelContainer

# Info panel that follows the mouse and shows the numbers behind the
# rules, so players learn them by playing:
#
#   Attack forecast .. one of your units is selected and the mouse is on
#                      an enemy: weapon, shots, hit chance and why,
#                      expected damage, kill chance and the counterattack,
#                      or the reason the attack is not possible.
#   Unit intel ....... the mouse rests on any other unit: health,
#                      strength, armor, cover, rank and altitude.
#
# Press I to hide or show it. The HUD creates it (see hud.gd).

const BG = UIStyle.BG
const BG_LIGHT = UIStyle.BG_LIGHT
const BORDER = UIStyle.BORDER
const ACCENT = UIStyle.ACCENT
const TEXT = UIStyle.TEXT
const TEXT_DIM = UIStyle.TEXT_DIM
const GOOD = Color(0.45, 0.85, 0.45)
const BAD = Color(1.0, 0.45, 0.35)

const WIDTH = 310
const MOUSE_GAP = Vector2(24, 20)
const SIDE_PANEL_SPACE = 290     # keep clear of the HUD's right-hand cards
const INTEL_DELAY = 0.35         # seconds the mouse rests on a unit before intel shows
const REFRESH = 0.5              # rebuild at least this often (neighbours move, etc.)

const CLASS_NAMES = { "soft": "SOFT", "hard": "HARD", "air": "AIR", "naval": "NAVAL", "sub": "SUBMERGED" }
const CLASS_HELP = {
	"soft": "infantry and light vehicles",
	"hard": "armored vehicles",
	"air": "aircraft in flight",
	"naval": "ships",
	"sub": "only anti-submarine weapons reach it",
}

var world = null
var enabled = true
var body: VBoxContainer
var shown_key = ""
var hover_key = ""
var hover_time = 0.0
var since_build = 0.0


func setup(world_map):
	world = world_map


func _ready():
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	custom_minimum_size.x = WIDTH
	add_theme_stylebox_override("panel", UIStyle.box(BG, BORDER, 1, 0, 12, 9))
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 2)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(body)


func _unhandled_key_input(event):
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_I:
		enabled = not enabled
		if world and world.hud:
			world.hud.log_message("Battle info " + ("on" if enabled else "off") + "  (press I to toggle)", TEXT_DIM)


func _process(delta):
	if world == null or not enabled:
		_hide()
		return
	var target = pick_target()
	if target.is_empty():
		_hide()
		return
	# Intel waits a moment so it does not flash while sweeping the map.
	var who = str(target["unit"].get_instance_id()) + target["kind"] + str(target.get("cell"))
	if who != hover_key:
		hover_key = who
		hover_time = 0.0
	hover_time += delta
	if target["kind"] != "attack" and hover_time < INTEL_DELAY:
		visible = false
		return
	since_build += delta
	var key = make_key(target)
	if key != shown_key or since_build > REFRESH:
		shown_key = key
		since_build = 0.0
		rebuild(target)
	visible = true
	place_near_mouse()


func _hide():
	visible = false
	shown_key = ""
	hover_key = ""


# What the mouse is on: {} (nothing to show), an attack forecast or intel.
func pick_target() -> Dictionary:
	if world.game_over or world.ai_running:
		return {}
	if world.pause_menu and world.pause_menu.visible:
		return {}
	if world.combat_scene != null and world.combat_scene.playing:
		return {}
	if world.weapon_menu and world.weapon_menu.visible:
		return {}
	var cell = world.hovered_cell
	if cell == null:
		return {}
	var viewer = world.get_fog_viewer()
	if viewer == "":
		viewer = world.current_side
	var stack = world.get_units_at(cell).filter(func(u): return u.hp > 0 and world.is_unit_visible_to(u, viewer))
	var attacker = world.get_selected_unit()
	if stack.is_empty():
		# An empty hex the selected unit can move to: what the move costs.
		if attacker and attacker.nation == world.current_side and world.mode in ["move", "menu"] \
				and attacker.reachable_cells.has(cell) and cell != attacker.hex_position:
			return { "kind": "move", "unit": attacker, "cell": cell }
		return {}
	if attacker and attacker.nation == world.current_side and not world.is_ai(attacker.nation):
		var enemies = stack.filter(func(u): return world.is_enemy(u.nation, attacker.nation))
		if not enemies.is_empty():
			var pick = enemies[0]
			for u in enemies:
				if world.can_attack(attacker, u):
					pick = u
					break
			return { "kind": "attack", "attacker": attacker, "unit": pick }
	for u in stack:
		if u != attacker:
			return { "kind": "intel", "unit": u }
	return {}


func make_key(target: Dictionary) -> String:
	var parts = [target["kind"], world.mode, world.turn_number, target.get("cell")]
	for unit in [target.get("attacker"), target["unit"]]:
		if unit == null:
			continue
		parts.append_array([unit.get_instance_id(), unit.hp, unit.hex_position, unit.action_points,
			unit.has_moved, unit.has_attacked, unit.altitude, unit.fortified, unit.xp,
			unit.get_meta("facing") if unit.has_meta("facing") else 0.0, total_ammo(unit)])
	return str(parts)


static func total_ammo(unit) -> int:
	var total = unit.ammo
	for x in unit.extra_ammo:
		total += int(x)
	return total


func place_near_mouse():
	var view = get_viewport_rect().size
	var mouse = get_viewport().get_mouse_position()
	reset_size()
	var pos = mouse + MOUSE_GAP
	if pos.x + size.x > view.x - SIDE_PANEL_SPACE:
		pos.x = mouse.x - size.x - MOUSE_GAP.x
	if pos.y + size.y > view.y - 8:
		pos.y = view.y - size.y - 8
	pos.x = max(pos.x, 8)
	pos.y = max(pos.y, 52)
	position = pos


# ------------------------------------------------------------
# CONTENT
# ------------------------------------------------------------

func rebuild(target: Dictionary):
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	if target["kind"] == "attack":
		build_attack(target["attacker"], target["unit"])
	elif target["kind"] == "move":
		build_move(target["unit"], target["cell"])
	else:
		build_intel(target["unit"])


func build_attack(a, d):
	add_title("ATTACK FORECAST", ACCENT)
	add_line(a.unit_name + "  ›  " + d.unit_name, 14, TEXT)

	var blocker = why_cannot_attack(a, d)
	if blocker != "":
		add_line(blocker, 14, BAD)
		add_rule()
		add_line("Target: HP " + str(d.hp) + "/" + str(d.max_hp) + "   " + CLASS_NAMES.get(d.get_target_class(), "?")
			+ "   armor DEF " + str(d.defense), 12, TEXT_DIM)
		var cover = cover_parts(d)
		if not cover.is_empty():
			add_line("Cover: " + ", ".join(cover.map(func(p): return p[0] + " " + p[1])), 12, TEXT_DIM)
		return

	var weapon = world.best_weapon(a, d)
	if weapon < 0:
		weapon = 0
	var weapons = world.usable_weapons(a, d)
	var weapon_line = "Weapon: " + a.get_weapon_name(weapon) + "  (ammo " + str(a.get_weapon_ammo(weapon)) + "/" + str(a.get_weapon_max_ammo(weapon)) + ")"
	if weapons.size() > 1:
		weapon_line += "\nBest of " + str(weapons.size()) + " weapons; you pick when you attack"
	add_line(weapon_line, 12, TEXT_DIM)

	var shots = world.shots_at(a, a.hp)
	var p = world.hit_chance(a, d, weapon)
	var per_hit = world.damage_per_hit(a, d, weapon)
	var expected = world.calculate_damage(a, d, weapon)
	var most = max(1, int(round(per_hit * shots)))
	var kill = kill_chance(shots, p, per_hit, d.hp)

	var big = HBoxContainer.new()
	big.mouse_filter = Control.MOUSE_FILTER_IGNORE
	big.add_theme_constant_override("separation", 14)
	body.add_child(big)
	var dmg = make_label("~" + str(expected) + " DMG", 24, ACCENT)
	big.add_child(dmg)
	var kill_label = make_label("KILL " + pct(kill), 18, BAD if kill >= 0.5 else (ACCENT if kill > 0.0 else TEXT_DIM))
	kill_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	big.add_child(kill_label)

	add_line(str(shots) + " shot" + ("s" if shots != 1 else "") + " × " + pct(p) + " to hit   (0 to " + str(most) + " dmg)", 13, TEXT)
	var hp_after = max(d.hp - expected, 0)
	var line = "Target HP " + str(d.hp) + " → ~" + str(hp_after)
	if d.max_strength > 0:
		line += "    strength " + str(d.get_strength()) + " → ~" + str(d.strength_at(hp_after))
	add_line(line, 13, TEXT)

	# Counterattack.
	var reply = world.counter_weapon(d, a, hp_after)
	if a.expendable:
		add_line("Drone: destroyed by its own attack", 13, ACCENT)
	elif reply >= 0:
		var counter = world.calculate_damage(d, a, reply, hp_after)
		add_line("Counterattack ~" + str(counter) + "  (" + d.get_weapon_name(reply) + ")   your HP " + str(a.hp) + " → ~" + str(max(a.hp - counter, 0)), 13, BAD.lerp(TEXT, 0.3))
	else:
		var why = "can't reach or hurt you"
		if hp_after <= 0:
			why = "expected to be destroyed"
		elif not d.move_and_fire:
			why = "artillery-type units can't return fire"
		add_line("No counterattack  (" + why + ")", 13, GOOD)

	var caught = world.splash_targets(a, d, weapon)
	if not caught.is_empty():
		var splash = 0
		for u in caught:
			splash += world.splash_damage(a, u, weapon)
		add_line("Blast also hits " + str(caught.size()) + " nearby unit" + ("s" if caught.size() != 1 else "") + " (~" + str(splash) + " dmg total)", 13, ACCENT)

	add_rule()
	add_title("HIT CHANCE  " + pct(p), TEXT_DIM)
	for part in hit_parts(a, d, weapon):
		add_pair(part[0], part[1])
	add_title("DAMAGE PER HIT  " + str(snappedf(per_hit, 0.1)) + "   (each sub-unit fires once)", TEXT_DIM)
	for part in damage_parts(a, d, weapon):
		add_pair(part[0], part[1])


func build_move(u, cell: Vector2i):
	add_title("MOVE HERE", ACCENT)
	var spent = int(u.reachable_cells.get(cell, 0))
	var points = min(max(u.movement - world.weather_move_penalty(u), 1), int(floor(u.fuel / u.fuel_per_hex())))
	var terrain = world.get_terrain_name(cell)
	add_line(str(spent) + " of " + str(points) + " move points  ·  " + terrain + " costs " + str(world.get_terrain_cost(cell, u.move_type)) + " (" + u.move_type + ")", 13, TEXT)
	var slow = world.weather_move_penalty(u)
	if slow > 0:
		add_line("Weather: -" + str(slow) + " move this turn", 12, TEXT_DIM)
	var fuel_after = max(u.fuel - int(ceil(spent * u.fuel_per_hex())), 0)
	if u.fuel_per_turn > 0 or u.is_flying() or fuel_after < u.max_fuel:
		var fuel_line = "Fuel " + str(u.fuel) + " → " + str(fuel_after) + " / " + str(u.max_fuel)
		if u.is_flying() and u.fuel_per_hex() > 1.0:
			fuel_line += "   (" + str(u.fuel_per_hex()) + " per hex at " + u.get_altitude_name() + ")"
		if u.fuel_per_turn > 0:
			fuel_line += "   then -" + str(u.fuel_per_turn) + " at turn start"
		add_line(fuel_line, 12, BAD if fuel_after <= u.fuel_per_turn else TEXT_DIM)
	if u.category == "ground":
		var cover = TerrainDatabase.get_defense_bonus(terrain) + (world.WRECK_COVER if world.has_battle_cover(cell) else 0)
		if cover != 0:
			var p = clampf(world.BASE_HIT * (1.0 - cover / 100.0), 0.05, 0.95)
			add_line("Cover " + signed_pct(cover) + ": enemy shots hit " + pct(p) + " instead of " + pct(world.BASE_HIT), 12, GOOD if cover > 0 else BAD)
		else:
			add_line("No cover: enemy shots hit " + pct(world.BASE_HIT), 12, TEXT_DIM)
		if terrain in world.HIGH_GROUND:
			add_line("High ground: +10% to hit units on lower ground", 12, GOOD)
		if not u.move_and_fire:
			add_line("Moving uses up this unit's attack for the turn", 12, ACCENT)
	# Visible enemies whose weapons reach this hex from where they stand.
	var viewer = world.get_fog_viewer()
	if viewer == "":
		viewer = world.current_side
	var threats = 0
	var cls = "hard" if u.is_landed() else u.target_class
	for e in world.get_units():
		if e.hp <= 0 or not world.is_enemy(e.nation, u.nation) or not world.is_unit_visible_to(e, viewer):
			continue
		var distance = world.hex_distance(e.hex_position, cell)
		for w in e.get_weapon_count():
			var r = e.get_weapon_range(w)
			if e.get_weapon_attack(w, cls) > 0 and e.get_weapon_ammo(w) > 0 and distance >= r.x and distance <= r.y:
				threats += 1
				break
	if threats > 0:
		add_line(str(threats) + " visible enem" + ("y" if threats == 1 else "ies") + " can already fire on this hex", 12, BAD)
	else:
		add_line("No visible enemy can fire here without moving", 12, GOOD)


func build_intel(u):
	var viewer = world.get_fog_viewer()
	if viewer == "":
		viewer = world.current_side
	var own = world.are_allies(u.nation, viewer)
	var header = "YOUR UNIT" if u.nation == viewer else ("ALLIED UNIT" if own else "ENEMY UNIT")
	add_title(header + "  ·  " + Nations.get_display_name(u.nation).to_upper(), Nations.get_color(u.nation).lightened(0.35))
	var name_text = u.unit_name
	if UnitCatalog.has_type(u.unit_name):
		var unit_class = str(UnitCatalog.get_data(u.unit_name).get("class", ""))
		if unit_class != "":
			name_text += "  ·  " + unit_class
	add_line(name_text, 14, TEXT)

	var hp_line = "HP " + str(u.hp) + "/" + str(u.max_hp)
	if u.max_strength > 0:
		hp_line += "    strength " + str(u.get_strength()) + "/" + str(u.max_strength) + "  (fires " + str(u.get_strength()) + " shots)"
	else:
		hp_line += "    fires " + str(world.shots_at(u, u.hp)) + " salvos"
	add_line(hp_line, 13, TEXT)

	var cls = u.get_target_class()
	add_pair("Hit as " + CLASS_NAMES.get(cls, "?"), CLASS_HELP.get(cls, ""))
	if u.is_landed():
		add_line("Landed: hit like armor, +20% damage taken", 12, BAD)
	var armor = 100.0 / (100.0 + u.defense)
	add_pair("Armor DEF " + str(u.defense), "takes " + pct(armor) + " of attack")

	var cover = cover_parts(u)
	if not cover.is_empty():
		var p = world.BASE_HIT
		for part in cover:
			p *= 1.0 - float(part[2]) / 100.0
		add_pair("Cover", ", ".join(cover.map(func(c): return c[0] + " " + c[1])))
		add_line("Enemy shots hit " + pct(clampf(p, 0.05, 0.95)) + " instead of " + pct(world.BASE_HIT), 12, GOOD if p < world.BASE_HIT else BAD)
	elif u.category != "ground":
		add_pair("Cover", "none (" + ("aircraft" if u.is_flying() else "ships") + " get no terrain cover)")

	var rank = world.rank_of(u)
	if rank > 0:
		add_pair("Rank", world.RANKS[rank]["name"] + " " + world.RANKS[rank]["stars"] + "  (+" + str(rank * 6) + "% dmg, -" + str(rank * 5) + "% taken)")
	if u.is_flying() or u.is_submarine:
		add_pair("Altitude" if u.is_flying() else "Depth", u.get_altitude_name() + "  " + altitude_help(u))
	if u.category == "ground" and world.is_encircled(u):
		add_line("ENCIRCLED: attackers +25%, no supply", 12, BAD)

	var attacks = []
	for target in ["soft", "hard", "air", "naval", "sub"]:
		var best = 0
		for w in u.get_weapon_count():
			best = max(best, u.get_weapon_attack(w, target))
		if best > 0:
			attacks.append(CLASS_NAMES[target] + " " + str(best))
	add_pair("Attack", "  ".join(attacks) if not attacks.is_empty() else "none")
	var reach = Vector2i(99, 0)
	for w in u.get_weapon_count():
		var r = u.get_weapon_range(w)
		reach = Vector2i(min(reach.x, r.x), max(reach.y, r.y))
	add_pair("Range / move", (str(reach.y) if reach.x == reach.y else str(reach.x) + "-" + str(reach.y)) + " hex   ·   move " + str(u.movement) + " (" + u.move_type + ")")
	if not u.move_and_fire:
		add_line("Indirect fire: can't fire after moving, never counterattacks", 12, TEXT_DIM)
	if own:
		add_pair("Fuel / ammo", str(u.fuel) + "/" + str(u.max_fuel) + ("  (-" + str(u.fuel_per_turn) + "/turn)" if u.fuel_per_turn > 0 else "")
			+ "   ·   " + str(total_ammo(u)) + " rounds")


func why_cannot_attack(a, d) -> String:
	if world.can_attack(a, d):
		return ""
	if a.action_points <= 0:
		return "No actions left this turn"
	if a.has_attacked:
		return "Already attacked this turn (one attack per turn)"
	if a.has_moved and not a.move_and_fire:
		return "Can't fire after moving: artillery-type units move OR fire"
	if a.is_landed():
		return "Landed aircraft must take off to fight"
	var cls = d.get_target_class()
	if not a.can_hurt(cls):
		return "No weapon can hurt " + CLASS_NAMES.get(cls, cls) + " targets (" + CLASS_HELP.get(cls, "") + ")"
	var distance = world.hex_distance(a.hex_position, d.hex_position)
	var out_of_ammo = true
	var blocked = false
	var low = 99
	var high = 0
	for w in a.get_weapon_count():
		if a.get_weapon_attack(w, cls) <= 0:
			continue
		var r = a.get_weapon_range(w)
		low = min(low, r.x)
		high = max(high, r.y)
		if a.get_weapon_ammo(w) > 0:
			out_of_ammo = false
			if world.altitude_blocks(a, d, w) and distance >= r.x and distance <= r.y:
				blocked = true
	if out_of_ammo:
		return "Out of ammo: resupply at a friendly base or a supply unit"
	if blocked:
		if d.altitude >= 3:
			return "Target is flying HIGH: out of reach of guns and short-range missiles"
		if d.altitude == 0:
			return "Target is at the SURFACE: below the radar of SAMs"
		return "Target is out of reach at its altitude"
	if distance < low or distance > high:
		var reach = str(high) if low == high else str(low) + "-" + str(high)
		return "Out of range: target is " + str(distance) + " hex" + ("es" if distance != 1 else "") + " away, weapons reach " + reach
	return "Can't attack this target now"


# [label, shown value, cover %] for what protects a unit where it stands.
func cover_parts(u) -> Array:
	var parts = []
	if u.category != "ground":
		return parts
	var terrain = world.get_terrain_name(u.hex_position)
	var t = TerrainDatabase.get_defense_bonus(terrain)
	if t != 0:
		parts.append([terrain, signed_pct(-t), t])
	if u.fortified:
		var dig = world.get_dig_in_bonus(u.nation)
		parts.append(["dug in", signed_pct(-dig), dig])
	if world.has_battle_cover(u.hex_position):
		parts.append(["wreckage", signed_pct(-world.WRECK_COVER), world.WRECK_COVER])
	return parts


# The steps of WorldMap.hit_chance(), with their effect.
func hit_parts(a, d, weapon: int) -> Array:
	var parts = [["Base (close range, open ground)", pct(world.BASE_HIT)]]
	for c in cover_parts(d):
		parts.append(["Target cover: " + c[0], c[1]])
	if d.category != "ground":
		parts.append(["Target cover", "none"])
	var reach = a.get_weapon_range(weapon)
	var distance = world.hex_distance(a.hex_position, d.hex_position)
	if reach.y > 1 and distance > 1:
		var loss = world.RANGE_PENALTY * float(distance - 1) / float(max(reach.y - 1, 1))
		parts.append(["Range " + str(distance) + " of max " + str(reach.y), signed_pct(-loss * 100.0)])
	if a.category == "ground" and not d.is_flying() \
			and world.get_terrain_name(a.hex_position) in world.HIGH_GROUND and not world.get_terrain_name(d.hex_position) in world.HIGH_GROUND:
		parts.append(["High ground", signed_pct(world.HIGH_GROUND_BONUS * 100.0)])
	var wf = world.weather_factor(a, weapon)
	if wf < 0.999:
		parts.append(["Weather: " + world.weather_info()["name"], signed_pct((wf - 1.0) * 100.0)])
	return parts


# The steps of WorldMap.damage_per_hit(), with their effect.
func damage_parts(a, d, weapon: int) -> Array:
	var cls = d.get_target_class()
	var parts = [["Attack vs " + CLASS_NAMES.get(cls, cls), str(a.get_weapon_attack(weapon, cls))]]
	var armor = 100.0 / (100.0 + d.defense)
	parts.append(["Target armor (DEF " + str(d.defense) + ")", signed_pct((armor - 1.0) * 100.0)])
	for note in world.combat_modifiers(a, d)["notes"]:
		var text = str(note)
		var cut = text.rfind(" ")
		if cut > 0:
			parts.append([text.substr(0, cut).capitalize(), text.substr(cut + 1)])
		else:
			parts.append([text, ""])
	var alt = world.altitude_factor(a, d, weapon)
	if absf(alt - 1.0) > 0.001:
		parts.append(["Altitude", signed_pct((alt - 1.0) * 100.0)])
	var ra = world.rank_of(a)
	var rd = world.rank_of(d)
	if ra > 0:
		parts.append(["Your rank: " + world.RANKS[ra]["name"], signed_pct(ra * world.RANK_ATTACK * 100.0)])
	if rd > 0:
		parts.append(["Target rank: " + world.RANKS[rd]["name"], signed_pct(-rd * world.RANK_DEFENSE * 100.0)])
	return parts


func altitude_help(u) -> String:
	if u.is_submarine:
		return "(only anti-sub weapons, hidden from far ships)" if u.submerged else "(hit like a ship)"
	match u.get_altitude_name():
		"LANDED":
			return "(can't fight, easy prey)"
		"SURFACE":
			return "(under SAM radar)"
		"LOW":
			return "(guns and SAMs reach it)"
		"MEDIUM":
			return "(short-range guns -40%)"
		"HIGH":
			return "(only SAMs and fighters)"
	return ""


# Chance the attack destroys the target: every shot hits with chance p,
# and the damage is round(hits × per_hit) (at least 1 if anything hits).
static func kill_chance(shots: int, p: float, per_hit: float, hp: int) -> float:
	var total = 0.0
	for k in range(shots + 1):
		var damage = int(round(per_hit * k))
		if k > 0:
			damage = max(1, damage)
		if damage >= hp:
			total += binomial(shots, k) * pow(p, k) * pow(1.0 - p, shots - k)
	return clampf(total, 0.0, 1.0)


static func binomial(n: int, k: int) -> float:
	var result = 1.0
	for i in range(1, k + 1):
		result *= float(n - k + i) / float(i)
	return result


static func pct(value: float) -> String:
	return str(int(round(value * 100.0))) + "%"


static func signed_pct(value: float) -> String:
	var v = int(round(value))
	return ("+" if v >= 0 else "") + str(v) + "%"


# ------------------------------------------------------------
# HELPERS
# ------------------------------------------------------------

func make_label(text: String, font_size: int, color: Color) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if font_size >= 20:
		l.add_theme_font_override("font", UIStyle.HEADER_FONT)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func add_line(text: String, font_size := 13, color := TEXT) -> Label:
	var l = make_label(text, font_size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = WIDTH - 24
	body.add_child(l)
	return l


func add_title(text: String, color := ACCENT):
	var l = make_label(text, 11, color)
	body.add_child(l)


func add_pair(left: String, right: String):
	var row = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	var l = make_label(left, 12, TEXT_DIM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(l)
	var r = make_label(right, 12, TEXT)
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Short values stay on one line; long ones wrap within half the panel.
	if right.length() > 14:
		r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		r.custom_minimum_size.x = (WIDTH - 24) * 0.55
	r.size_flags_horizontal = Control.SIZE_SHRINK_END
	row.add_child(r)
	body.add_child(row)


func add_rule():
	var line = ColorRect.new()
	line.color = BORDER
	line.custom_minimum_size = Vector2(0, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(line)
