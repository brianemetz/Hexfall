extends Control

# Campaign screen: chapter list, scrolling-text briefings over a 3D backdrop,
# the mission card with a map preview, and debriefings after each mission.
#
# Story and mission order: Data/campaign/campaign.json.
# Progress: user://campaign.cfg (unlocked chapter, completed chapters).
#
# During a briefing: hold Space or the mouse button to speed the text up,
# Enter or Esc to skip to the end.

const MAIN_MENU = "res://Scenes/main_menu.tscn"
const WORLD_MAP = "res://world_map.tscn"
const DATA_PATH = "res://Data/campaign/campaign.json"
const PROGRESS_PATH = "user://campaign.cfg"
const BACKDROP = preload("res://Scripts/UI/backdrop_3d.gd")

const CRAWL_SPEED = 34.0        # pixels per second
const CRAWL_WIDTH = 760.0

var data = {}
var chapters = []
var unlocked = 0
var completed = []
var prologue_seen = false
var finished = false

var selected = 0
var state = "select"            # select, crawl, card
var after_crawl: Callable

var backdrop
var shade: TextureRect
var select_layer: Control
var crawl_layer: Control
var card_layer: Control
var chapter_list: VBoxContainer
var detail: VBoxContainer

# crawl
var crawl_clip: Control
var crawl_text: VBoxContainer
var crawl_header: Label
var crawl_sub: Label
var crawl_title: Label
var crawl_offset = 0.0
var crawl_done = false
var header_full = ""
var header_time = 0.0
var crawl_hint: Label


func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameSettings.load_and_apply()
	load_data()
	load_progress()

	var background = ColorRect.new()
	background.color = Color(0, 0, 0)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	backdrop = BACKDROP.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	# Darken the top and bottom so text stays readable over the 3D shot.
	shade = TextureRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gradient = Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.28, 0.62, 1.0])
	gradient.colors = PackedColorArray([Color(0, 0, 0, 0.92), Color(0, 0, 0, 0.45), Color(0, 0, 0, 0.35), Color(0, 0, 0, 0.9)])
	var tex = GradientTexture2D.new()
	tex.gradient = gradient
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	tex.width = 8
	tex.height = 256
	shade.texture = tex
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	add_child(shade)

	build_select_layer()
	build_crawl_layer()
	build_card_layer()

	if GameSession.campaign_result != "" and GameSession.campaign_chapter >= 0:
		var result = GameSession.campaign_result
		var index = GameSession.campaign_chapter
		GameSession.campaign_result = ""
		GameSession.campaign_chapter = -1
		show_debrief(index, result)
	elif not prologue_seen:
		play_prologue()
	else:
		show_select(min(unlocked, chapters.size() - 1))


# ------------------------------------------------------------
# Data and progress
# ------------------------------------------------------------

func load_data():
	var file = FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("Campaign data missing: " + DATA_PATH)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		data = parsed
		chapters = data.get("chapters", [])


func load_progress():
	var cfg = ConfigFile.new()
	if cfg.load(PROGRESS_PATH) != OK:
		return
	unlocked = int(cfg.get_value("progress", "unlocked", 0))
	completed = cfg.get_value("progress", "completed", [])
	prologue_seen = bool(cfg.get_value("progress", "prologue_seen", false))
	finished = bool(cfg.get_value("progress", "finished", false))


func save_progress():
	var cfg = ConfigFile.new()
	cfg.set_value("progress", "unlocked", unlocked)
	cfg.set_value("progress", "completed", completed)
	cfg.set_value("progress", "prologue_seen", prologue_seen)
	cfg.set_value("progress", "finished", finished)
	cfg.save(PROGRESS_PATH)


# ------------------------------------------------------------
# Chapter select
# ------------------------------------------------------------

func build_select_layer():
	select_layer = Control.new()
	select_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(select_layer)

	var root = HBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 40
	root.offset_top = 32
	root.offset_right = -40
	root.offset_bottom = -32
	root.add_theme_constant_override("separation", 28)
	select_layer.add_child(root)

	var left = VBoxContainer.new()
	left.custom_minimum_size.x = 360
	left.add_theme_constant_override("separation", 8)
	root.add_child(left)
	left.add_child(UIStyle.label("CAMPAIGN", 14, UIStyle.TEXT_DIM))
	left.add_child(UIStyle.label(data.get("title", "CAMPAIGN"), 36, UIStyle.ACCENT))
	left.add_child(UIStyle.label(data.get("subtitle", ""), 14, UIStyle.TEXT_DIM))
	var gap = Control.new()
	gap.custom_minimum_size.y = 12
	left.add_child(gap)
	chapter_list = VBoxContainer.new()
	chapter_list.add_theme_constant_override("separation", 6)
	left.add_child(chapter_list)
	var spacer = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	var prologue_button = UIStyle.button("Replay prologue", false, 260)
	prologue_button.pressed.connect(play_prologue)
	left.add_child(prologue_button)
	if finished:
		var epilogue_button = UIStyle.button("Replay epilogue", false, 260)
		epilogue_button.pressed.connect(play_epilogue)
		left.add_child(epilogue_button)
	var back = UIStyle.button("Back to menu", false, 260)
	back.pressed.connect(func(): get_tree().change_scene_to_file(MAIN_MENU))
	left.add_child(back)

	var filler = Control.new()
	filler.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filler.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(filler)

	var panel = UIStyle.panel(20)
	panel.custom_minimum_size.x = 420
	panel.size_flags_vertical = Control.SIZE_SHRINK_END
	panel.self_modulate = Color(1, 1, 1, 0.92)
	root.add_child(panel)
	detail = VBoxContainer.new()
	detail.add_theme_constant_override("separation", 8)
	panel.add_child(detail)


func show_select(index: int):
	state = "select"
	select_layer.visible = true
	crawl_layer.visible = false
	card_layer.visible = false
	backdrop.drift = 1.0
	refresh_chapter_list()
	select_chapter(index)


func refresh_chapter_list():
	for child in chapter_list.get_children():
		chapter_list.remove_child(child)
		child.queue_free()
	for i in chapters.size():
		var ch = chapters[i]
		var open = i <= unlocked
		var done = i in completed
		var b = Button.new()
		b.toggle_mode = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(340, 40)
		b.add_theme_font_size_override("font_size", 16)
		var mark = "  ✓" if done else ""
		if open:
			b.text = "  " + str(i + 1) + ".  " + ch["title"] + mark
		else:
			b.text = "  " + str(i + 1) + ".  [ CLASSIFIED ]"
			b.disabled = true
		b.add_theme_stylebox_override("normal", UIStyle.box(Color(0.05, 0.056, 0.062, 0.85), UIStyle.BORDER, 1, 3))
		b.add_theme_stylebox_override("hover", UIStyle.box(Color(0.09, 0.12, 0.15, 0.95), UIStyle.ACCENT.darkened(0.3), 1, 3))
		b.add_theme_stylebox_override("pressed", UIStyle.box(Color(0.12, 0.10, 0.05, 0.95), UIStyle.ACCENT, 2, 3))
		b.add_theme_stylebox_override("disabled", UIStyle.box(Color(0.03, 0.04, 0.05, 0.7), Color(0.15, 0.17, 0.2), 1, 3))
		b.add_theme_color_override("font_color", UIStyle.TEXT)
		b.add_theme_color_override("font_pressed_color", UIStyle.ACCENT)
		b.add_theme_color_override("font_disabled_color", Color(0.35, 0.38, 0.42))
		var index = i
		b.pressed.connect(func(): select_chapter(index))
		chapter_list.add_child(b)


func select_chapter(index: int):
	if chapters.is_empty():
		return
	selected = clamp(index, 0, chapters.size() - 1)
	for i in chapter_list.get_child_count():
		(chapter_list.get_child(i) as Button).button_pressed = i == selected
	var ch = chapters[selected]
	backdrop.show_scene(ch.get("backdrop", "day"), ch.get("cast", []), friends_of(ch), foes_of(ch))

	for child in detail.get_children():
		detail.remove_child(child)
		child.queue_free()
	detail.add_child(UIStyle.label("CHAPTER " + str(selected + 1), 13, UIStyle.TEXT_DIM))
	detail.add_child(UIStyle.label(ch["title"], 30, UIStyle.ACCENT))
	detail.add_child(UIStyle.label(ch["location"], 15, UIStyle.TEXT))
	detail.add_child(UIStyle.label(ch["date"], 13, UIStyle.TEXT_DIM))
	detail.add_child(versus_row(friends_of(ch), foes_of(ch)))
	var objective = UIStyle.label("Objective: " + ch.get("objective", ""), 14, UIStyle.TEXT)
	objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective.custom_minimum_size.x = 380
	detail.add_child(objective)
	if selected in completed:
		detail.add_child(UIStyle.label("Completed", 13, Color(0.5, 0.85, 0.5)))
	var go = UIStyle.button("Briefing  >", true, 380)
	go.pressed.connect(func(): play_briefing(selected))
	detail.add_child(go)


# Nations on the player's side (player first) and against it, from the
# chapter's scenario slots and teams.
func slot_list(ch) -> Array:
	var scenario = ScenarioLoader.load_scenario(ch["scenario"])
	var slots = scenario.get("slots", [])
	if slots.is_empty():
		return [{ "default_nation": ch["player"], "team": 0 }, { "default_nation": ch["enemy"], "team": 1 }]
	return slots


func friends_of(ch) -> Array:
	var slots = slot_list(ch)
	var team = int(slots[0].get("team", 0))
	var result = []
	for i in slots.size():
		if int(slots[i].get("team", i)) == team:
			result.append(slots[i]["default_nation"])
	return result


func foes_of(ch) -> Array:
	var slots = slot_list(ch)
	var team = int(slots[0].get("team", 0))
	var result = []
	for i in slots.size():
		if int(slots[i].get("team", i)) != team:
			result.append(slots[i]["default_nation"])
	return result


func versus_row(friends: Array, foes: Array) -> HBoxContainer:
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for side in [friends, foes]:
		for nation in side:
			var flag = TextureRect.new()
			flag.texture = Nations.get_flag(nation)
			flag.custom_minimum_size = Vector2(36, 24)
			flag.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			flag.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			flag.tooltip_text = Nations.get_display_name(nation)
			row.add_child(flag)
			if side.size() == 1:
				row.add_child(UIStyle.label(Nations.get_display_name(nation), 15, Nations.get_color(nation).lightened(0.25)))
		if side == friends:
			row.add_child(UIStyle.label("  vs  ", 14, UIStyle.TEXT_DIM))
	return row


# ------------------------------------------------------------
# Scrolling briefing
# ------------------------------------------------------------

func build_crawl_layer():
	crawl_layer = Control.new()
	crawl_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	crawl_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	crawl_layer.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and crawl_done:
			finish_crawl())
	add_child(crawl_layer)

	crawl_header = UIStyle.label("", 15, UIStyle.ACCENT)
	crawl_header.position = Vector2(48, 36)
	crawl_layer.add_child(crawl_header)
	crawl_sub = UIStyle.label("", 13, UIStyle.TEXT_DIM)
	crawl_sub.position = Vector2(48, 60)
	crawl_layer.add_child(crawl_sub)

	crawl_title = UIStyle.label("", 64, UIStyle.TEXT)
	crawl_title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	crawl_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crawl_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	crawl_title.add_theme_constant_override("outline_size", 8)
	crawl_title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	crawl_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crawl_layer.add_child(crawl_title)

	# The text column scrolls inside a clipped strip with soft edges.
	crawl_clip = Control.new()
	crawl_clip.clip_contents = true
	crawl_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crawl_layer.add_child(crawl_clip)
	crawl_text = VBoxContainer.new()
	crawl_text.add_theme_constant_override("separation", 26)
	crawl_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crawl_clip.add_child(crawl_text)

	crawl_hint = UIStyle.label("Hold Space to speed up   ·   Enter to skip", 12, UIStyle.TEXT_DIM)
	crawl_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	crawl_hint.position = Vector2(-330, -36)
	crawl_layer.add_child(crawl_hint)


func layout_crawl():
	var view = get_viewport_rect().size
	var top = 110.0
	var bottom = view.y - 60.0
	crawl_clip.position = Vector2((view.x - CRAWL_WIDTH) / 2.0, top)
	crawl_clip.size = Vector2(CRAWL_WIDTH, bottom - top)
	crawl_text.size.x = CRAWL_WIDTH
	crawl_text.custom_minimum_size.x = CRAWL_WIDTH


# Show a title card, then scroll the paragraphs. `done` runs at the end.
func start_crawl(header: String, sub: String, title: String, paragraphs: Array, preset: String, cast: Array, friendly: Array, enemy: Array, done: Callable):
	state = "crawl"
	select_layer.visible = false
	card_layer.visible = false
	crawl_layer.visible = true
	after_crawl = done
	backdrop.show_scene(preset, cast, friendly, enemy)
	backdrop.drift = 0.6

	header_full = header
	header_time = 0.0
	crawl_header.text = ""
	crawl_sub.text = sub
	crawl_sub.modulate.a = 0.0
	crawl_title.text = title
	crawl_title.modulate.a = 0.0

	for child in crawl_text.get_children():
		crawl_text.remove_child(child)
		child.queue_free()
	for paragraph in paragraphs:
		var l = UIStyle.label(paragraph, 21, Color(0.92, 0.90, 0.84))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = CRAWL_WIDTH
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if paragraph.length() < 60 else HORIZONTAL_ALIGNMENT_LEFT
		l.add_theme_constant_override("line_spacing", 6)
		l.add_theme_constant_override("outline_size", 4)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		if paragraph == "THE END":
			l.add_theme_font_size_override("font_size", 34)
			l.add_theme_color_override("font_color", UIStyle.ACCENT)
		crawl_text.add_child(l)
	layout_crawl()
	crawl_text.reset_size()
	crawl_offset = -2.6 * CRAWL_SPEED       # a short pause after the title
	crawl_done = false
	crawl_text.position.y = crawl_clip.size.y
	crawl_hint.text = "Hold Space to speed up   ·   Enter to skip"

	var tween = create_tween()
	tween.tween_property(crawl_title, "modulate:a", 1.0, 1.0)
	tween.tween_interval(1.6)
	tween.tween_property(crawl_title, "modulate:a", 0.0, 1.0)
	tween.parallel().tween_property(crawl_sub, "modulate:a", 1.0, 1.0)


func _process(delta):
	if state != "crawl":
		return
	# Typewriter header.
	header_time += delta
	var chars = int(header_time * 28.0)
	crawl_header.text = header_full.substr(0, chars) + ("_" if chars < header_full.length() and int(header_time * 6) % 2 == 0 else "")

	if crawl_done:
		return
	var speed = CRAWL_SPEED
	if Input.is_key_pressed(KEY_SPACE) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		speed *= 5.0
	crawl_offset += speed * delta
	var start_y = crawl_clip.size.y
	crawl_text.position.y = start_y - max(crawl_offset, 0.0)
	# Stop once the last paragraph has risen to the upper third.
	var end_y = crawl_clip.size.y * 0.30 - crawl_text.size.y
	if crawl_text.position.y <= end_y:
		crawl_text.position.y = end_y
		crawl_done = true
		crawl_hint.text = "Click or press Enter to continue"
	fade_crawl_lines()


# Paragraphs fade in at the bottom of the strip and out at the top.
func fade_crawl_lines():
	var h = crawl_clip.size.y
	for child in crawl_text.get_children():
		var c = child as Control
		var top = crawl_text.position.y + c.position.y
		var bottom = top + c.size.y
		var a_top = clamp((bottom - 10.0) / 110.0, 0.0, 1.0)
		var a_bottom = clamp((h - top) / 110.0, 0.0, 1.0)
		c.modulate.a = min(a_top, a_bottom)


func finish_crawl():
	if state != "crawl":
		return
	state = "idle"
	crawl_layer.visible = false
	if after_crawl.is_valid():
		after_crawl.call()


func skip_crawl():
	if crawl_done:
		finish_crawl()
	else:
		crawl_offset = 1e6
		header_time = 1e3


func _unhandled_input(event):
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			if state == "crawl":
				skip_crawl()
		KEY_ESCAPE:
			if state == "crawl":
				skip_crawl()
			elif state == "card":
				show_select(selected)
			elif state == "select":
				get_tree().change_scene_to_file(MAIN_MENU)


func play_prologue():
	var p = data.get("prologue", {})
	var cast = chapters[0].get("cast", []) if not chapters.is_empty() else []
	start_crawl(p.get("date", ""), p.get("location", ""), p.get("title", "PROLOGUE"), p.get("paragraphs", []),
		p.get("backdrop", "night"), cast, [chapters[0]["player"]] if not chapters.is_empty() else [], [chapters[0]["enemy"]] if not chapters.is_empty() else [],
		func():
			prologue_seen = true
			save_progress()
			show_select(min(unlocked, chapters.size() - 1)))


func play_epilogue():
	var p = data.get("epilogue", {})
	var last = chapters[chapters.size() - 1]
	start_crawl(p.get("date", ""), p.get("location", ""), p.get("title", "EPILOGUE"), p.get("paragraphs", []),
		p.get("backdrop", "dusk"), [], [], [],
		func(): show_select(chapters.size() - 1))


func play_briefing(index: int):
	selected = index
	var ch = chapters[index]
	start_crawl(ch["date"].to_upper(), ch["location"], "CHAPTER " + str(index + 1) + "\n" + ch["title"], ch.get("paragraphs", []),
		ch.get("backdrop", "day"), ch.get("cast", []), friends_of(ch), foes_of(ch),
		func(): show_card(index))


# ------------------------------------------------------------
# Mission card
# ------------------------------------------------------------

func build_card_layer():
	card_layer = CenterContainer.new()
	card_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(card_layer)


func show_card(index: int, failure_text := []):
	state = "card"
	select_layer.visible = false
	crawl_layer.visible = false
	card_layer.visible = true
	backdrop.drift = 1.0
	for child in card_layer.get_children():
		card_layer.remove_child(child)
		child.queue_free()

	var ch = chapters[index]
	var scenario = ScenarioLoader.load_scenario(ch["scenario"])

	var panel = UIStyle.panel(22)
	panel.self_modulate = Color(1, 1, 1, 0.94)
	card_layer.add_child(panel)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	panel.add_child(row)

	var left = VBoxContainer.new()
	left.custom_minimum_size.x = 380
	left.add_theme_constant_override("separation", 8)
	row.add_child(left)
	if failure_text.is_empty():
		left.add_child(UIStyle.label("MISSION " + str(index + 1), 13, UIStyle.TEXT_DIM))
	else:
		left.add_child(UIStyle.label("MISSION FAILED", 15, Color(1, 0.45, 0.35)))
	left.add_child(UIStyle.label(ch["title"], 30, UIStyle.ACCENT))
	left.add_child(versus_row(friends_of(ch), foes_of(ch)))
	var lines = failure_text if not failure_text.is_empty() else [ch.get("objective", "")]
	for line in lines:
		var l = UIStyle.label(line, 15, UIStyle.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 380
		left.add_child(l)

	# Forces summary.
	var slots = scenario.get("slots", [])
	var counts = []
	counts.resize(slots.size())
	counts.fill(0)
	for u in scenario.get("units", []):
		if int(u["slot"]) < counts.size():
			counts[int(u["slot"])] += 1
	if slots.size() >= 2:
		var team = int(slots[0].get("team", 0))
		var allied = 0
		var hostile = 0
		var ally_names = []
		for i in range(1, slots.size()):
			if int(slots[i].get("team", i)) == team:
				allied += counts[i]
				ally_names.append(Nations.get_display_name(slots[i]["default_nation"]))
			else:
				hostile += counts[i]
		var info = "Your forces: " + str(counts[0]) + " units, " + str(int(slots[0].get("funds", scenario.get("starting_funds", 0)))) + " funds\n"
		if not ally_names.is_empty():
			info += "Allies (computer): " + ", ".join(ally_names) + ", " + str(allied) + " units\n"
		info += "Enemy: about " + str(hostile) + " units"
		if int(scenario.get("turn_limit", 0)) > 0:
			info += "\nTurn limit: " + str(int(scenario["turn_limit"]))
		left.add_child(UIStyle.label(info, 13, UIStyle.TEXT_DIM))

	var spacer = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	var launch = UIStyle.button("Retry mission" if not failure_text.is_empty() else "Launch mission", true, 380)
	launch.pressed.connect(func(): launch_mission(index))
	left.add_child(launch)
	var again = UIStyle.button("Replay briefing", false, 380)
	again.pressed.connect(func(): play_briefing(index))
	left.add_child(again)
	var back = UIStyle.button("Chapter list", false, 380)
	back.pressed.connect(func(): show_select(index))
	left.add_child(back)

	var right = VBoxContainer.new()
	right.add_theme_constant_override("separation", 6)
	row.add_child(right)
	right.add_child(UIStyle.label("THEATRE MAP", 13, UIStyle.TEXT_DIM))
	var minimap = MiniMap.new()
	minimap.scenario = scenario
	minimap.nations = slot_list(ch).map(func(sl): return sl["default_nation"])
	minimap.custom_minimum_size = Vector2(470, 340)
	right.add_child(minimap)
	right.add_child(UIStyle.label(ch["location"], 13, UIStyle.TEXT_DIM))


func launch_mission(index: int):
	var ch = chapters[index]
	GameSession.scenario_id = ch["scenario"]
	GameSession.players = []
	var slots = slot_list(ch)
	for i in slots.size():
		GameSession.players.append({ "nation": slots[i]["default_nation"], "controller": "human" if i == 0 else "ai",
			"doctrine": 0, "team": int(slots[i].get("team", i)) })
	GameSession.fog_of_war = bool(ch.get("fog", false))
	GameSession.view_3d = true
	GameSession.load_path = ""
	GameSession.campaign_chapter = index
	GameSession.campaign_result = ""
	GameSession.era_year = 0
	GameSession.weather = true
	GameSession.editor_scenario = ""
	get_tree().change_scene_to_file(WORLD_MAP)


# ------------------------------------------------------------
# Debriefing
# ------------------------------------------------------------

func show_debrief(index: int, result: String):
	if index >= chapters.size():
		show_select(0)
		return
	var ch = chapters[index]
	selected = index
	if result == "win":
		if not index in completed:
			completed.append(index)
		unlocked = max(unlocked, min(index + 1, chapters.size() - 1))
		var last = index == chapters.size() - 1
		if last:
			finished = true
		save_progress()
		var paragraphs = ch.get("debrief_win", [])
		var next = func():
			if last:
				play_epilogue()
			else:
				show_select(index + 1)
		if paragraphs.is_empty():
			next.call()
			return
		start_crawl("MISSION COMPLETE", ch["location"], ch["title"] + "\nMISSION COMPLETE", paragraphs,
			ch.get("backdrop", "day"), ch.get("cast", []), friends_of(ch), foes_of(ch), next)
	else:
		backdrop.show_scene(ch.get("backdrop", "day"), ch.get("cast", []), friends_of(ch), foes_of(ch))
		show_card(index, ch.get("debrief_loss", ["The mission failed."]))


# ------------------------------------------------------------
# Small hex map of a scenario, for the mission card.
# ------------------------------------------------------------

class MiniMap extends Control:
	var scenario = {}
	var nations = []

	const COLORS = {
		".": Color(0.36, 0.42, 0.24), "=": Color(0.55, 0.52, 0.45), "B": Color(0.55, 0.52, 0.45),
		"f": Color(0.18, 0.30, 0.15), "g": Color(0.26, 0.36, 0.2), "h": Color(0.47, 0.44, 0.30),
		"M": Color(0.45, 0.40, 0.34), "^": Color(0.62, 0.60, 0.58), "~": Color(0.10, 0.20, 0.34),
		"s": Color(0.18, 0.34, 0.46), "L": Color(0.16, 0.30, 0.42), "r": Color(0.20, 0.38, 0.50),
		"d": Color(0.72, 0.62, 0.42), "w": Color(0.48, 0.42, 0.32), "W": Color(0.28, 0.36, 0.28),
		"*": Color(0.86, 0.88, 0.9), "G": Color(0.55, 0.62, 0.6), "H": Color(0.74, 0.76, 0.78), "S": Color(0.92, 0.93, 0.95),
		"C": Color(0.6, 0.6, 0.6), "K": Color(0.6, 0.6, 0.6), "F": Color(0.6, 0.6, 0.6), "A": Color(0.6, 0.6, 0.6), "P": Color(0.6, 0.6, 0.6),
	}

	func _draw():
		var rows = scenario.get("map", [])
		if typeof(rows) != TYPE_ARRAY or rows.is_empty():
			return
		var cols = 0
		for r in rows:
			cols = max(cols, r.length())
		# Pointy-top hexes, odd rows shifted right.
		var r_w = size.x / ((cols + 0.5) * sqrt(3.0))
		var r_h = size.y / (rows.size() * 1.5 + 0.5)
		var radius = min(r_w, r_h)
		var w = sqrt(3.0) * radius
		var origin = Vector2((size.x - w * (cols + 0.5)) / 2.0, (size.y - radius * (rows.size() * 1.5 + 0.5)) / 2.0)
		var owner = {}
		for p in scenario.get("properties", []):
			owner[Vector2i(int(p["cell"][0]), int(p["cell"][1]))] = int(p["slot"])
		var unit_at = {}
		for u in scenario.get("units", []):
			unit_at[Vector2i(int(u["cell"][0]), int(u["cell"][1]))] = int(u["slot"])
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.04, 0.9))
		for y in rows.size():
			var row: String = rows[y]
			for x in row.length():
				var ch = row[x]
				var center = origin + Vector2(w * (x + 0.5 + (0.5 if y % 2 == 1 else 0.0)), radius * (1.0 + 1.5 * y))
				var pts = PackedVector2Array()
				for k in 6:
					var a = deg_to_rad(60 * k - 30)
					pts.append(center + Vector2(cos(a), sin(a)) * radius * 0.96)
				var color = COLORS.get(ch, Color(0.3, 0.3, 0.3))
				var cell = Vector2i(x, y)
				if ch in "CKFAP":
					var slot = owner.get(cell, -1)
					if slot >= 0 and slot < nations.size():
						color = Nations.get_color(nations[slot])
				draw_colored_polygon(pts, color)
				if ch == "K":
					draw_circle(center, radius * 0.45, Color(1, 0.85, 0.3))
				elif ch in "CFAP":
					draw_rect(Rect2(center - Vector2.ONE * radius * 0.25, Vector2.ONE * radius * 0.5), Color(0.1, 0.1, 0.1, 0.7))
				if unit_at.has(cell):
					var slot2 = unit_at[cell]
					var c2 = Nations.get_color(nations[slot2]) if slot2 < nations.size() else Color.WHITE
					draw_circle(center, radius * 0.38, Color(0, 0, 0, 0.8))
					draw_circle(center, radius * 0.28, c2.lightened(0.3))
