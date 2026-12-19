extends Control

# Unit Viewer: every nation's roster with a turntable 3D model and full stats.
# Opened from the main menu. Built in code like the other screens.
#
# Controls: drag the model to turn it, mouse wheel to zoom,
# Up/Down to step through units, Left/Right to switch nation, Esc to go back.

const FOG_SCRIPT = preload("res://Scripts/Game/fog_of_war.gd")
const MAIN_MENU = "res://Scenes/main_menu.tscn"
const UnitModels = preload("res://Scripts/View3D/unit_models.gd")
const GROUND_SHADER_CODE = """
shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 p = wp.xz;
	float n = noise(p * 2.0) * 0.5 + noise(p * 7.0) * 0.3 + noise(p * 31.0) * 0.2;
	vec3 grass = vec3(0.105, 0.125, 0.065);
	vec3 dirt = vec3(0.16, 0.135, 0.10);
	float patch = smoothstep(0.42, 0.62, noise(p * 1.3 + 4.0));
	vec3 c = mix(grass, dirt, patch * 0.8);
	c *= 0.75 + 0.5 * n;
	ALBEDO = c;
	ROUGHNESS = 0.97;
	NORMAL_MAP = normalize(vec3(noise(p * 40.0) - 0.5, noise(p * 40.0 + 9.0) - 0.5, 2.0)) * 0.5 + 0.5;
}
"""

const ROLE_ORDER = ["infantry", "ifv", "armor", "artillery", "air_defense", "rotary", "fixed_wing", "bomber", "naval", "support"]
const ROLE_NAMES = {
	"infantry": "INFANTRY", "ifv": "INFANTRY FIGHTING VEHICLES & APCs", "armor": "ARMOR",
	"artillery": "ARTILLERY", "air_defense": "AIR DEFENSE", "rotary": "HELICOPTERS",
	"fixed_wing": "FIXED-WING AIRCRAFT", "bomber": "BOMBERS", "naval": "NAVAL", "support": "SUPPLY & LOGISTICS",
}
const ATTACK_KEYS = ["soft", "hard", "air", "naval", "sub"]
const ATTACK_NAMES = { "soft": "vs Soft", "hard": "vs Armor", "air": "vs Air", "naval": "vs Naval", "sub": "vs Sub" }

# Stand-in for a Unit node, so UnitModels.make_model can be reused.
class ModelKey:
	var unit_name = ""
	var nation = ""

var nation_ids = []
var nation_index = 0
var unit_names = []          # units of the current nation, in list order
var unit_index = 0

var nation_box: VBoxContainer
var unit_box: VBoxContainer
var unit_scroll: ScrollContainer
var stats_box: VBoxContainer
var data_strip: HBoxContainer
var title_label: Label
var subtitle_label: Label
var count_label: Label
var search_box: LineEdit

var viewport: SubViewport
var holder: Node3D           # turntable
var model: Node3D
var camera: Camera3D
var yaw = 0.6
var pitch = -0.32
var distance = 1.25
var dragging = false
var idle_time = 0.0


func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameSettings.load_and_apply()
	nation_ids = Nations.get_ids()

	var background = ColorRect.new()
	background.color = Color(0.03, 0.045, 0.06)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var outer = VBoxContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.offset_left = 18
	outer.offset_top = 14
	outer.offset_right = -18
	outer.offset_bottom = -14
	outer.add_theme_constant_override("separation", 10)
	add_child(outer)

	# ---- top bar ----
	var top = HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	outer.add_child(top)
	var back = UIStyle.button("< Back", false, 110)
	back.pressed.connect(go_back)
	top.add_child(back)
	top.add_child(UIStyle.label("UNIT ENCYCLOPEDIA", 26, UIStyle.ACCENT))
	search_box = LineEdit.new()
	search_box.placeholder_text = "Search all units (name, class, role)"
	search_box.custom_minimum_size.x = 320
	search_box.clear_button_enabled = true
	search_box.text_changed.connect(on_search)
	top.add_child(search_box)
	count_label = UIStyle.label("", 14, UIStyle.TEXT_DIM)
	count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top.add_child(count_label)

	var body = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	outer.add_child(body)

	# ---- nations ----
	var nation_panel = UIStyle.panel(8)
	nation_panel.custom_minimum_size.x = 160
	body.add_child(nation_panel)
	var nation_scroll = ScrollContainer.new()
	nation_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	nation_panel.add_child(nation_scroll)
	nation_box = VBoxContainer.new()
	nation_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nation_box.add_theme_constant_override("separation", 4)
	nation_scroll.add_child(nation_box)

	# ---- units ----
	var unit_panel = UIStyle.panel(8)
	unit_panel.custom_minimum_size.x = 195
	body.add_child(unit_panel)
	unit_scroll = ScrollContainer.new()
	unit_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	unit_panel.add_child(unit_scroll)
	unit_box = VBoxContainer.new()
	unit_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	unit_box.add_theme_constant_override("separation", 2)
	unit_scroll.add_child(unit_box)

	# ---- 3D turntable ----
	var view_column = VBoxContainer.new()
	view_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view_column.size_flags_stretch_ratio = 1.6
	view_column.add_theme_constant_override("separation", 6)
	body.add_child(view_column)
	title_label = UIStyle.label("", 28, UIStyle.TEXT)
	title_label.clip_text = true
	title_label.custom_minimum_size.x = 100
	view_column.add_child(title_label)
	subtitle_label = UIStyle.label("", 14, UIStyle.TEXT_DIM)
	subtitle_label.clip_text = true
	subtitle_label.custom_minimum_size.x = 100
	view_column.add_child(subtitle_label)

	var frame = PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UIStyle.box(Color(0, 0, 0, 1), UIStyle.BORDER, 1, 4))
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view_column.add_child(frame)
	var container = SubViewportContainer.new()
	container.stretch = true
	container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.gui_input.connect(on_view_input)
	frame.add_child(container)
	viewport = SubViewport.new()
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.own_world_3d = true
	container.add_child(viewport)
	build_stage()

	# ---- data sheet strip: abilities, detection, move costs ----
	data_strip = HBoxContainer.new()
	data_strip.add_theme_constant_override("separation", 6)
	view_column.add_child(data_strip)

	var hint = UIStyle.label("Drag to rotate   ·   Wheel to zoom   ·   Up/Down: unit   ·   Left/Right: nation", 12, UIStyle.TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 100
	view_column.add_child(hint)

	# ---- stats ----
	var stats_panel = UIStyle.panel(12)
	stats_panel.custom_minimum_size.x = 300
	body.add_child(stats_panel)
	var stats_scroll = ScrollContainer.new()
	stats_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stats_panel.add_child(stats_scroll)
	stats_box = VBoxContainer.new()
	stats_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_box.add_theme_constant_override("separation", 6)
	stats_scroll.add_child(stats_box)

	var total = 0
	for nation in nation_ids:
		var row = HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var flag = TextureRect.new()
		flag.texture = Nations.get_flag(nation)
		flag.custom_minimum_size = Vector2(30, 20)
		flag.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		flag.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(flag)
		var b = UIStyle.button(Nations.get_display_name(nation), false, 120)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var index = nation_ids.find(nation)
		b.pressed.connect(func(): select_nation(index))
		row.add_child(b)
		nation_box.add_child(row)
		total += units_of(nation).size()
	count_label.text = str(nation_ids.size()) + " nations   ·   " + str(total) + " units"

	select_nation(0)


# ------------------------------------------------------------
# Data
# ------------------------------------------------------------

# List section for a unit: its role, except supply vehicles, which get
# their own section.
func view_group(type_name: String) -> String:
	if UnitCatalog.get_data(type_name).has("supply"):
		return "support"
	return UnitCatalog.get_role(type_name)


func units_of(nation: String) -> Array:
	var result = []
	var units = UnitCatalog.get_units()
	for role in ROLE_ORDER:
		var names = []
		for type_name in units.keys():
			var data = units[type_name]
			if data.get("nation", "") == nation and view_group(type_name) == role:
				names.append(type_name)
		names.sort_custom(func(a, b): return UnitCatalog.get_cost(a) < UnitCatalog.get_cost(b))
		result.append_array(names)
	return result


func select_nation(index: int):
	nation_index = wrapi(index, 0, nation_ids.size())
	var nation = nation_ids[nation_index]
	for i in nation_box.get_child_count():
		var b = nation_box.get_child(i).get_child(1) as Button
		b.button_pressed = i == nation_index

	if search_box and search_box.text != "":
		search_box.text = ""
	var doctrine = Nations.get_doctrine_name(nation)
	fill_list(units_of(nation), Nations.get_display_name(nation).to_upper(), Nations.get_color(nation).lightened(0.2),
		"Doctrine: " + doctrine if doctrine != "" else "", false)
	select_unit(0)


# Search across every nation's units.
func on_search(text: String):
	var q = text.strip_edges().to_lower()
	if q == "":
		select_nation(nation_index)
		return
	var hits = []
	for nation in nation_ids:
		for type_name in units_of(nation):
			var d = UnitCatalog.get_data(type_name)
			var hay = (type_name + " " + str(d.get("class", "")) + " " + ROLE_NAMES.get(view_group(type_name), "") + " " + Nations.get_display_name(nation)).to_lower()
			if q in hay:
				hits.append(type_name)
	fill_list(hits, "SEARCH RESULTS", UIStyle.ACCENT, str(hits.size()) + " match" + ("" if hits.size() == 1 else "es"), true)
	if not hits.is_empty():
		select_unit(0)


func fill_list(names: Array, header_text: String, header_color: Color, sub_text: String, by_nation: bool):
	for child in unit_box.get_children():
		unit_box.remove_child(child)
		child.queue_free()
	unit_names = names
	unit_box.add_child(UIStyle.label(header_text, 18, header_color))
	if sub_text != "":
		var d = UIStyle.label(sub_text, 12, UIStyle.TEXT_DIM)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		unit_box.add_child(d)
	var last_role = ""
	for i in unit_names.size():
		var type_name = unit_names[i]
		var role = UnitCatalog.get_data(type_name).get("nation", "") if by_nation else view_group(type_name)
		if role != last_role:
			last_role = role
			var spacer = Control.new()
			spacer.custom_minimum_size.y = 6
			unit_box.add_child(spacer)
			unit_box.add_child(UIStyle.label(Nations.get_display_name(role).to_upper() if by_nation else ROLE_NAMES.get(role, role.to_upper()), 11, UIStyle.ACCENT))
		var b = Button.new()
		b.text = type_name
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		b.flat = true
		b.add_theme_font_size_override("font_size", 14)
		b.add_theme_color_override("font_color", UIStyle.TEXT)
		b.add_theme_color_override("font_pressed_color", UIStyle.ACCENT)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.set_meta("index", i)
		var index_copy = i
		b.pressed.connect(func(): select_unit(index_copy))
		unit_box.add_child(b)


func select_unit(index: int):
	if unit_names.is_empty():
		return
	unit_index = wrapi(index, 0, unit_names.size())
	for child in unit_box.get_children():
		if child is Button and child.has_meta("index"):
			child.button_pressed = int(child.get_meta("index")) == unit_index
			if child.button_pressed:
				unit_scroll.ensure_control_visible.call_deferred(child)
	var type_name = unit_names[unit_index]
	show_model(type_name)
	show_stats(type_name)


# ------------------------------------------------------------
# Stats panel
# ------------------------------------------------------------

func show_stats(type_name: String):
	for child in stats_box.get_children():
		stats_box.remove_child(child)
		child.queue_free()
	var data = UnitCatalog.get_data(type_name)
	var nation = data.get("nation", "")
	var role = UnitCatalog.get_role(type_name)

	title_label.text = type_name
	subtitle_label.text = Nations.get_display_name(nation) + "   ·   " + str(data.get("class", role)).capitalize()
	if int(data.get("year", 0)) > 0:
		subtitle_label.text += "   ·   In service " + str(int(data["year"]))

	show_data_strip(type_name, data)

	var portrait = UnitCatalog.get_portrait(type_name)
	if portrait != null:
		var pic = TextureRect.new()
		pic.texture = portrait
		pic.custom_minimum_size = Vector2(260, 112)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		stats_box.add_child(pic)

	# Abilities.
	var flow = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	stats_box.add_child(flow)
	var has_area = int(data.get("area", 0)) > 0
	for w in data.get("weapons", []):
		has_area = has_area or int(w.get("area", 0)) > 0
	chip(flow, "CAPTURE +1" if UnitCatalog.is_mech_capture(data) else "CAPTURE", bool(data.get("can_capture", false)) or UnitCatalog.is_mech_capture(data))
	chip(flow, "MOVE+FIRE", bool(data.get("move_and_fire", true)))
	chip(flow, "SCOUT", bool(data.get("scout", false)))
	chip(flow, "AREA", has_area)
	chip(flow, "ALTITUDE", data.get("category", "") == "air")
	if data.has("supply"):
		chip(flow, "SUPPLY " + ("AIR FUEL" if data["supply"] == "air" else ("SHIPS" if data["supply"] == "naval" else "FUEL+AMMO")), true)
	if int(data.get("transport", 0)) > 0:
		chip(flow, "CARRIES " + str(int(data["transport"])) + " INF", true)
	if int(data.get("carrier", 0)) > 0:
		chip(flow, "CARRIES " + str(int(data["carrier"])) + " AIRCRAFT", true)
	if bool(data.get("carrier_ops", false)):
		chip(flow, "CARRIER CAPABLE", true)
	if bool(data.get("submarine", false)):
		chip(flow, "DIVES", true)
	if int(data.get("sonar", 0)) > 0:
		chip(flow, "SONAR " + str(int(data["sonar"])), true)
	if bool(data.get("expendable", false)):
		chip(flow, "ONE-SHOT", true)
	chip(flow, str(int(data.get("actions", 2))) + " ACTIONS", true)

	stats_box.add_child(UIStyle.label("SPECIFICATIONS", 13, UIStyle.ACCENT))
	add_row("Cost", str(UnitCatalog.get_cost(type_name)))
	add_row("Strength", str(int(data.get("hp", 100))))
	add_row("Defense", str(int(data.get("defense", 0))))
	add_row("Movement", str(int(data.get("movement", 0))) + "  (" + str(data.get("move_type", "")).capitalize() + ")")
	add_row("Fuel", str(int(data.get("fuel", 0))) + ("" if int(data.get("fuel_per_turn", 0)) == 0 else "  (-" + str(int(data.get("fuel_per_turn", 0))) + " per turn)"))
	add_row("Target type", str(data.get("target_class", "")).capitalize())
	var vision = int(data["vision"]) if data.has("vision") else int(FOG_SCRIPT.DEFAULT_VISION.get(data.get("icon", ""), 2))
	add_row("Vision", str(vision + int(data.get("vision_add", 0))) + " hexes")
	if data.get("can_capture", false):
		add_row("Special", "Can capture properties")
	elif UnitCatalog.is_mech_capture(data):
		add_row("Special", "Can capture properties (1 extra turn)")
	if data.get("scout", false):
		add_row("Special", "Scout: friendly artillery +20% vs targets within 3 hexes")

	add_overview(type_name, data)

	var weapon_title = UIStyle.label("WEAPONS", 13, UIStyle.ACCENT)
	stats_box.add_child(weapon_title)
	add_weapon({
		"name": data.get("weapon", "Main weapon"), "attack": data.get("attack", {}), "ammo": data.get("ammo", 0),
		"min_range": data.get("min_range", 1), "max_range": data.get("max_range", 1),
		"area": data.get("area", 0),
	}, true, data.get("move_and_fire", true))
	for extra in data.get("weapons", []):
		add_weapon(extra, false, data.get("move_and_fire", true))


# ------------------------------------------------------------
# Encyclopedia: overview, matchups, counterparts
# ------------------------------------------------------------

const ROLE_SHORT = { "infantry": "Infantry", "ifv": "IFVs", "armor": "Tanks", "artillery": "Artillery", "air_defense": "Air defense",
	"rotary": "Helicopters", "fixed_wing": "Jets", "bomber": "Bombers", "naval": "Warships" }
const TARGET_NAMES = { "soft": "infantry and soft vehicles", "hard": "armor", "air": "aircraft", "naval": "ships", "sub": "submarines" }
static var _threat_cache = {}


func best_attack(data: Dictionary) -> Dictionary:
	var best = {}
	for w in [{"attack": data.get("attack", {})}] + data.get("weapons", []):
		for k in w.get("attack", {}):
			best[k] = maxi(int(best.get(k, 0)), int(w["attack"][k]))
	return best


# Average best attack of each role against a target class (cached).
func role_threats(target: String) -> Array:
	if _threat_cache.has(target):
		return _threat_cache[target]
	var sums = {}
	var counts = {}
	var units = UnitCatalog.get_units()
	for t in units:
		var role = view_group(t)
		if role == "support":
			continue
		sums[role] = float(sums.get(role, 0.0)) + float(best_attack(units[t]).get(target, 0))
		counts[role] = int(counts.get(role, 0)) + 1
	var result = []
	for role in sums:
		result.append([role, sums[role] / counts[role]])
	result.sort_custom(func(a, b): return a[1] > b[1])
	_threat_cache[target] = result
	return result


func add_overview(type_name: String, data: Dictionary):
	var role = view_group(type_name)
	var nation = data.get("nation", "")
	var attack = best_attack(data)
	var keys = attack.keys().filter(func(k): return int(attack[k]) > 0)
	keys.sort_custom(func(a, b): return attack[a] > attack[b])

	stats_box.add_child(UIStyle.label("OVERVIEW", 13, UIStyle.ACCENT))
	var lines = []
	var cls = str(data.get("class", ROLE_NAMES.get(role, role))).to_lower()
	var text = ("An " if cls.substr(0, 1) in ["a", "e", "i", "o", "u"] else "A ") + cls + " fielded by " + Nations.get_display_name(nation)
	if int(data.get("year", 0)) > 0:
		text += " from " + str(int(data["year"]))
	lines.append(text + ".")
	if not keys.is_empty() and int(attack[keys[0]]) >= 40:
		var good = [TARGET_NAMES.get(keys[0], keys[0])]
		if keys.size() > 1 and int(attack[keys[1]]) >= 40:
			good.append(TARGET_NAMES.get(keys[1], keys[1]))
		lines.append("Most effective against " + " and ".join(good) + ".")
	elif keys.is_empty():
		lines.append("Unarmed: keep it behind the front line.")
	if int(data.get("min_range", 1)) > 1 or int(data.get("max_range", 1)) > 1:
		lines.append("Fires from " + str(int(data.get("min_range", 1))) + " to " + str(int(data.get("max_range", 1))) + " hexes away" + (", so it cannot defend itself up close." if int(data.get("min_range", 1)) > 1 else "."))
	if data.get("can_capture", false):
		lines.append("Can take cities, factories, ports and airports.")
	elif UnitCatalog.is_mech_capture(data):
		lines.append("Can take properties, one turn slower than infantry.")
	if int(data.get("transport", 0)) > 0:
		lines.append("Carries up to " + str(int(data["transport"])) + " infantry.")
	if data.has("supply"):
		lines.append("Resupplies nearby friendly units.")
	var body = UIStyle.label(" ".join(lines), 13, UIStyle.TEXT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size.x = 100
	stats_box.add_child(body)

	var target = str(data.get("target_class", ""))
	if bool(data.get("submarine", false)):
		target = "sub"
	var threats = role_threats(target).slice(0, 3).filter(func(r): return r[1] >= 20)
	if not threats.is_empty():
		add_row("Threatened by", ", ".join(threats.map(func(r): return ROLE_SHORT.get(r[0], r[0]))))

	# Counterparts: same class in other nations.
	var cls_raw = str(data.get("class", ""))
	var same = UnitCatalog.get_units().keys().filter(func(t): return t != type_name \
		and str(UnitCatalog.get_data(t).get("class", "")) == cls_raw and UnitCatalog.get_data(t).get("nation", "") != nation)
	if same.is_empty():
		return
	same.sort_custom(func(a, b): return int(UnitCatalog.get_data(a).get("year", 0)) > int(UnitCatalog.get_data(b).get("year", 0)))
	stats_box.add_child(UIStyle.label("COUNTERPARTS", 13, UIStyle.ACCENT))
	var flow = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	stats_box.add_child(flow)
	for t in same.slice(0, 8):
		var b = Button.new()
		b.text = t
		b.tooltip_text = Nations.get_display_name(UnitCatalog.get_data(t).get("nation", ""))
		b.add_theme_font_size_override("font_size", 12)
		b.icon = Nations.get_flag(UnitCatalog.get_data(t).get("nation", ""))
		b.expand_icon = false
		b.add_theme_constant_override("icon_max_width", 18)
		b.pressed.connect(func(): jump_to(t))
		flow.add_child(b)


func jump_to(type_name: String):
	var nation = UnitCatalog.get_data(type_name).get("nation", "")
	var ni = nation_ids.find(nation)
	if ni < 0:
		return
	select_nation(ni)
	var ui = unit_names.find(type_name)
	if ui >= 0:
		select_unit(ui)


func add_row(name: String, value: String):
	var row = HBoxContainer.new()
	var a = UIStyle.label(name, 13, UIStyle.TEXT_DIM)
	a.custom_minimum_size.x = 110
	row.add_child(a)
	var b = UIStyle.label(value, 13, UIStyle.TEXT)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(b)
	stats_box.add_child(row)


func add_weapon(weapon: Dictionary, main: bool, move_and_fire: bool):
	var card = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.BG_LIGHT, UIStyle.BORDER, 1, 3, 8, 6))
	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	card.add_child(column)
	var name_label = UIStyle.label(("[MAIN]  " if main else "") + str(weapon.get("name", "Weapon")), 14, UIStyle.TEXT)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(name_label)
	var rmin = int(weapon.get("min_range", 1))
	var rmax = int(weapon.get("max_range", 1))
	var range_text = str(rmax) if rmin == rmax else str(rmin) + "-" + str(rmax)
	var info = "Range " + range_text + "   ·   Ammo " + str(int(weapon.get("ammo", 0)))
	if main and not move_and_fire:
		info += "   ·   Cannot move and fire"
	if int(weapon.get("area", 0)) > 0:
		info += "   ·   AREA: also hits adjacent enemies (50%)"
	var info_label = UIStyle.label(info, 12, UIStyle.TEXT_DIM)
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(info_label)
	var attack = weapon.get("attack", {})
	for key in ATTACK_KEYS:
		var value = int(attack.get(key, 0))
		if value <= 0:
			continue
		var row = HBoxContainer.new()
		var l = UIStyle.label(ATTACK_NAMES[key], 12, UIStyle.TEXT_DIM)
		l.custom_minimum_size.x = 70
		row.add_child(l)
		var bar = ProgressBar.new()
		bar.max_value = 120
		bar.value = value
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(120, 10)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var fill = StyleBoxFlat.new()
		fill.bg_color = Color(0.85, 0.35, 0.25) if key == "hard" else (Color(0.35, 0.6, 0.9) if key == "air" else (Color(0.3, 0.75, 0.8) if key == "naval" else UIStyle.ACCENT))
		bar.add_theme_stylebox_override("fill", fill)
		bar.add_theme_stylebox_override("background", UIStyle.box(Color(0, 0, 0, 0.5), Color(0, 0, 0, 0), 0, 2))
		row.add_child(bar)
		row.add_child(UIStyle.label("  " + str(value), 12, UIStyle.TEXT))
		column.add_child(row)
	stats_box.add_child(card)


# ------------------------------------------------------------
# 3D turntable
# ------------------------------------------------------------

func build_stage():
	var world = Node3D.new()
	viewport.add_child(world)

	var env = Environment.new()
	var sky_material = ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.22, 0.30)
	sky_material.sky_horizon_color = Color(0.42, 0.46, 0.50)
	sky_material.ground_horizon_color = Color(0.30, 0.31, 0.30)
	sky_material.ground_bottom_color = Color(0.08, 0.09, 0.09)
	var sky = Sky.new()
	sky.sky_material = sky_material
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	env.ssao_radius = 0.3
	env.ssao_intensity = 1.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.36, 0.40, 0.44)
	env.fog_density = 0.06
	env.fog_sky_affect = 0.0
	var world_env = WorldEnvironment.new()
	world_env.environment = env
	world.add_child(world_env)

	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -35, 0)
	sun.light_energy = 1.5
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 6.0
	world.add_child(sun)
	var rim = DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, 150, 0)
	rim.light_energy = 0.45
	rim.light_color = Color(0.7, 0.8, 1.0)
	world.add_child(rim)

	# A patch of ground under the model, using the battlefield's terrain shader.
	var ground = MeshInstance3D.new()
	var plane = PlaneMesh.new()
	plane.size = Vector2(12, 12)
	plane.subdivide_width = 8
	plane.subdivide_depth = 8
	ground.mesh = plane
	var ground_mat = ShaderMaterial.new()
	var ground_shader = Shader.new()
	ground_shader.code = GROUND_SHADER_CODE
	ground_mat.shader = ground_shader
	ground.material_override = ground_mat
	ground.position.y = -0.002
	world.add_child(ground)

	# Display plinth: a slightly raised concrete pad.
	var pad = MeshInstance3D.new()
	var cyl = CylinderMesh.new()
	cyl.top_radius = 0.5
	cyl.bottom_radius = 0.53
	cyl.height = 0.03
	cyl.radial_segments = 48
	pad.mesh = cyl
	var pad_mat = StandardMaterial3D.new()
	pad_mat.albedo_color = Color(0.36, 0.36, 0.34)
	pad_mat.roughness = 0.92
	pad.material_override = pad_mat
	pad.position.y = 0.0
	world.add_child(pad)

	holder = Node3D.new()
	holder.position.y = 0.015
	world.add_child(holder)

	camera = Camera3D.new()
	camera.fov = 36
	world.add_child(camera)
	update_camera()


func show_model(type_name: String):
	if model != null:
		holder.remove_child(model)
		model.queue_free()
		model = null
	var key = ModelKey.new()
	key.unit_name = type_name
	key.nation = UnitCatalog.get_data(type_name).get("nation", "")
	var role = UnitCatalog.get_role(type_name)
	model = UnitModels.make_model(key, role)
	if model == null:
		return
	holder.add_child(model)
	# Aircraft and helicopters are shown in flight above the pad.
	model.position.y = 0.0
	if role == "rotary":
		model.position.y = 0.22
	elif role == "fixed_wing":
		model.position.y = 0.3
	# Frame by size.
	var aabb = model_aabb(model)
	var size = max(aabb.size.x, aabb.size.z)
	distance = clamp(size * 2.9, 0.9, 2.8)
	update_camera()


func model_aabb(node: Node3D) -> AABB:
	var result = AABB()
	var first = true
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mi = child as MeshInstance3D
		if mi.mesh == null:
			continue
		var box = mi.global_transform * mi.mesh.get_aabb() if mi.is_inside_tree() else mi.mesh.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	return result


func update_camera():
	if camera == null:
		return
	var target = Vector3(0, 0.12, 0)
	if model != null:
		target.y = model.position.y + 0.08
	var offset = Vector3(sin(yaw) * cos(pitch), -sin(pitch), cos(yaw) * cos(pitch)) * distance
	camera.position = target + offset
	camera.look_at(target, Vector3.UP)


func _process(delta):
	idle_time += delta
	if not dragging and idle_time > 1.5:
		yaw += delta * 0.35
		update_camera()
	if model != null:
		for rotor_name in ["Rotor", "Rotor2"]:
			var rotor = model.get_node_or_null(rotor_name)
			if rotor != null:
				rotor.rotation.y += delta * (14.0 if rotor_name == "Rotor" else -14.0)
		var tail = model.get_node_or_null("TailRotor")
		if tail != null:
			tail.rotation.x += delta * 30.0
		for radar_path in ["Radar", "Turret/Radar"]:
			var radar = model.get_node_or_null(radar_path)
			if radar != null:
				radar.rotation.y += delta * 1.5


func on_view_input(event):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
			idle_time = 0.0
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			distance = max(0.45, distance * 0.9)
			update_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			distance = min(4.0, distance * 1.1)
			update_camera()
	elif event is InputEventMouseMotion and dragging:
		yaw -= event.relative.x * 0.01
		pitch = clamp(pitch - event.relative.y * 0.006, -1.2, -0.05)
		idle_time = 0.0
		update_camera()


func _unhandled_input(event):
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				go_back()
			KEY_DOWN:
				select_unit(unit_index + 1)
			KEY_UP:
				select_unit(unit_index - 1)
			KEY_RIGHT:
				select_nation(nation_index + 1)
			KEY_LEFT:
				select_nation(nation_index - 1)


func go_back():
	get_tree().change_scene_to_file(MAIN_MENU)


# ------------------------------------------------------------
# Data sheet strip under the turntable
# ------------------------------------------------------------

const TERRAIN_SHORT = [
	["Plain", "PLN"], ["Road", "ROAD"], ["Grove", "GROV"], ["Forest", "FRST"], ["Hill", "HILL"],
	["Mountain", "MTN"], ["Peaks", "PEAK"], ["Desert", "DSRT"], ["Wasteland", "WSTE"], ["Wetland", "WETL"],
	["Snowfield", "SNOW"], ["River", "RIVR"], ["Shallows", "SHAL"], ["Lake", "LAKE"], ["DeepSea", "SEA"],
	["City", "CITY"], ["Factory", "FACT"], ["Airport", "AIRP"], ["Port", "PORT"], ["Bridge", "BRDG"],
]


func strip_card(title: String, min_width: float) -> VBoxContainer:
	var card = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.BG, UIStyle.BORDER, 1, 4, 8, 6))
	card.custom_minimum_size = Vector2(min_width, 150)
	data_strip.add_child(card)
	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	card.add_child(column)
	var header = UIStyle.label(title, 12, UIStyle.ACCENT)
	column.add_child(header)
	return column


func chip(parent: Control, text: String, on: bool):
	var l = UIStyle.label(text, 11, Color(0.06, 0.08, 0.1) if on else UIStyle.TEXT_DIM)
	var panel = PanelContainer.new()
	var bg = Color(0.55, 0.78, 0.45) if on else Color(0.13, 0.16, 0.2)
	panel.add_theme_stylebox_override("panel", UIStyle.box(bg, UIStyle.BORDER, 1, 3, 5, 1))
	panel.add_child(l)
	parent.add_child(panel)


func show_data_strip(type_name: String, data: Dictionary):
	for child in data_strip.get_children():
		data_strip.remove_child(child)
		child.queue_free()

	# Detection range diagram.
	var vision = int(data["vision"]) if data.has("vision") else int(FOG_SCRIPT.DEFAULT_VISION.get(data.get("icon", ""), 2))
	vision += int(data.get("vision_add", 0))
	var detect = strip_card("DETECT  " + str(vision) + " HEX", 118)
	var diagram = HexRangeDiagram.new()
	diagram.radius = vision
	diagram.custom_minimum_size = Vector2(102, 104)
	detect.add_child(diagram)

	# Movement cost table.
	var move_type = str(data.get("move_type", "tracked"))
	var moves = strip_card("MOVE · " + move_type.to_upper() + " · " + str(int(data.get("movement", 0))) + " PTS", 170)
	moves.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	moves.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var grid = GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 0)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	moves.add_child(grid)
	for half in [TERRAIN_SHORT.slice(0, 7), TERRAIN_SHORT.slice(7, 14), TERRAIN_SHORT.slice(14, 20) + [["", ""]]]:
		for pair in half:
			var name_label = UIStyle.label(pair[1], 9, UIStyle.TEXT_DIM)
			name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			name_label.custom_minimum_size.x = 22
			name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(name_label)
		for pair in half:
			var cost = TerrainDatabase.get_move_cost(pair[0], move_type) if pair[0] != "" else 0
			var text = "" if pair[0] == "" else ("-" if cost >= TerrainDatabase.IMPASSABLE else str(cost))
			var color = UIStyle.TEXT_DIM if cost >= TerrainDatabase.IMPASSABLE else (UIStyle.TEXT if cost <= 1 else UIStyle.ACCENT)
			var value_label = UIStyle.label(text, 13, color)
			value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			grid.add_child(value_label)


# A small hex field: cells within `radius` of the center are lit,
# the unit sits in the middle.
class HexRangeDiagram extends Control:
	var radius = 2

	func _draw():
		var show = clampi(radius + 1, 2, 7)
		var size_px = min(size.x / (show * 2 + 1) / 0.87, size.y / (show * 1.5 + 1.0) / 1.0) * 0.98
		var r = size_px * 0.5
		var center = size / 2.0
		for q in range(-show, show + 1):
			for s_ in range(max(-show, -q - show), min(show, -q + show) + 1):
				var dist = max(abs(q), abs(s_), abs(-q - s_))
				var x = r * sqrt(3.0) * (q + s_ / 2.0)
				var y = r * 1.5 * s_
				var p = center + Vector2(x, y)
				var points = PackedVector2Array()
				for k in 7:
					var a = deg_to_rad(60.0 * k - 30.0)
					points.append(p + Vector2(cos(a), sin(a)) * r * 0.92)
				var fill = Color(0.12, 0.15, 0.19)
				if dist == 0:
					fill = Color(0.91, 0.72, 0.29)
				elif dist <= radius:
					fill = Color(0.25, 0.48, 0.62).lerp(Color(0.16, 0.30, 0.42), float(dist) / max(radius, 1))
				draw_colored_polygon(points.slice(0, 6), fill)
				draw_polyline(points, Color(0.30, 0.37, 0.44), 1.0)
