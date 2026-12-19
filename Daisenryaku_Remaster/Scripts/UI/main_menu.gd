extends Control

# Title screen: New Game (pick scenario, nations, human/computer,
# fog of war), Load Game, Quit. Built in code like the HUD.

const WORLD_MAP = "res://world_map.tscn"
const CAMPAIGN = "res://Scenes/campaign.tscn"
const UNIT_VIEWER = "res://Scenes/unit_viewer.tscn"
const MAP_EDITOR = "res://Scenes/map_editor.tscn"
const GAME_TITLE = "PROJECT HEXFALL"      # working title - rename freely
const SUBTITLE = "Modern combined-arms hex strategy"

var page: VBoxContainer
var scenarios = []
var selected_scenario = {}
var players_box: VBoxContainer
var slot_rows = []        # [{ nation: OptionButton, controller: OptionButton }]
var fog_check: CheckBox
var view_3d_check: CheckBox
var battle_check: CheckBox
var era_pick: OptionButton
var weather_check: CheckBox
const ERAS = [[0, "Any era"], [1989, "Cold War (to 1989)"], [1999, "1990s (to 1999)"], [2009, "2000s (to 2009)"], [2019, "2010s (to 2019)"], [2026, "Today (to 2026)"]]
var start_button: Button
var warning: Label
var description: Label
var sound


func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Engine.time_scale = 1.0
	GameSettings.load_and_apply()
	GameSession.load_path = ""
	scenarios = ScenarioLoader.list_scenarios()

	# Menu music and button sounds. Every sound is optional: a missing file
	# simply plays nothing.
	sound = preload("res://Scripts/Game/sound_manager.gd").new()
	if "autostart_ambient" in sound:
		sound.autostart_ambient = false
	add_child(sound)
	if sound.has_method("play_music"):
		sound.play_music("menu_music")
	get_tree().node_added.connect(hook_button_sounds)

	var background = ColorRect.new()
	background.color = Color(0.035, 0.05, 0.07)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var grid = HexBackdrop.new()
	grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(grid)

	var root = HBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 60
	root.offset_top = 50
	root.offset_right = -60
	root.offset_bottom = -50
	root.add_theme_constant_override("separation", 48)
	add_child(root)

	# ---- left: title and main buttons ----
	var left = VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	left.custom_minimum_size.x = 300
	root.add_child(left)

	left.add_child(UIStyle.label(GAME_TITLE, 46, UIStyle.ACCENT))
	left.add_child(UIStyle.label(SUBTITLE, 15, UIStyle.TEXT_DIM))
	left.add_child(UIStyle.label("Version " + str(ProjectSettings.get_setting("application/config/version", "")), 12, UIStyle.TEXT_DIM))
	var spacer = Control.new()
	spacer.custom_minimum_size.y = 30
	left.add_child(spacer)

	var campaign = UIStyle.button("Campaign", true, 260)
	campaign.pressed.connect(func(): get_tree().change_scene_to_file(CAMPAIGN))
	left.add_child(campaign)
	var new_game = UIStyle.button("Skirmish", true, 260)
	new_game.pressed.connect(show_new_game)
	left.add_child(new_game)
	var load_game = UIStyle.button("Load Game", false, 260)
	load_game.pressed.connect(show_load)
	left.add_child(load_game)
	var tutorial = UIStyle.button("Tutorial", false, 260)
	tutorial.pressed.connect(start_tutorial)
	left.add_child(tutorial)
	var viewer = UIStyle.button("Encyclopedia", false, 260)
	viewer.pressed.connect(func(): get_tree().change_scene_to_file(UNIT_VIEWER))
	left.add_child(viewer)
	var editor = UIStyle.button("Map Editor", false, 260)
	editor.pressed.connect(func():
		GameSession.editor_scenario = ""
		get_tree().change_scene_to_file(MAP_EDITOR))
	left.add_child(editor)
	var settings = UIStyle.button("Settings", false, 260)
	settings.pressed.connect(show_settings)
	left.add_child(settings)
	var quit = UIStyle.button("Quit", false, 260)
	quit.set_meta("sound", "back")
	quit.pressed.connect(func(): get_tree().quit())
	left.add_child(quit)

	# ---- right: the current page ----
	var panel = UIStyle.panel(22)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(panel)
	var scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	page = VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 10)
	scroll.add_child(page)

	show_new_game()


# Every button in the menu clicks when pressed and ticks on hover.
func hook_button_sounds(node):
	if not node is BaseButton or not is_ancestor_of(node) or node.has_meta("sound_hooked"):
		return
	node.set_meta("sound_hooked", true)
	node.mouse_entered.connect(func(): play_ui("hover"))
	node.pressed.connect(func(): play_ui(node.get_meta("sound", "click")))


func play_ui(sound_name):
	if sound:
		sound.play(sound_name)


func clear_page():
	# Remove the old page right away (queue_free alone leaves it in the tree
	# until the end of the frame, so a new "Players" box would clash with it).
	for child in page.get_children():
		page.remove_child(child)
		child.queue_free()
	slot_rows.clear()


# ------------------------------------------------------------
# NEW GAME
# ------------------------------------------------------------

func show_new_game():
	clear_page()
	page.add_child(UIStyle.label("SKIRMISH", 22, UIStyle.ACCENT))
	page.add_child(UIStyle.label("Scenario", 13, UIStyle.TEXT_DIM))

	var list = HFlowContainer.new()
	list.add_theme_constant_override("h_separation", 8)
	list.add_theme_constant_override("v_separation", 8)
	page.add_child(list)
	for data in scenarios:
		var b = UIStyle.button(data["name"] + "  (" + str(data["slots"].size()) + "P)", false, 190)
		var scenario_data = data
		b.pressed.connect(func(): select_scenario(scenario_data))
		list.add_child(b)

	description = UIStyle.label("", 14, UIStyle.TEXT)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size.x = 400
	page.add_child(description)

	var players_title = UIStyle.label("Players", 13, UIStyle.TEXT_DIM)
	page.add_child(players_title)
	players_box = VBoxContainer.new()
	players_box.name = "Players"
	players_box.add_theme_constant_override("separation", 6)
	page.add_child(players_box)

	fog_check = CheckBox.new()
	fog_check.text = "Fog of war"
	fog_check.button_pressed = true
	fog_check.add_theme_color_override("font_color", UIStyle.TEXT)
	page.add_child(fog_check)

	view_3d_check = CheckBox.new()
	view_3d_check.text = "3D battlefield (turn off for the classic flat map)"
	view_3d_check.button_pressed = GameSession.view_3d
	view_3d_check.add_theme_color_override("font_color", UIStyle.TEXT)
	page.add_child(view_3d_check)

	battle_check = CheckBox.new()
	battle_check.text = "Battle close-ups after each attack (3D only, click to skip)"
	battle_check.button_pressed = GameSession.battle_scenes
	battle_check.add_theme_color_override("font_color", UIStyle.TEXT)
	page.add_child(battle_check)

	weather_check = CheckBox.new()
	weather_check.text = "Weather (rain, snow and storms change from turn to turn)"
	weather_check.button_pressed = GameSession.weather
	weather_check.add_theme_color_override("font_color", UIStyle.TEXT)
	page.add_child(weather_check)

	var era_row = HBoxContainer.new()
	era_row.add_theme_constant_override("separation", 10)
	var era_title = UIStyle.label("Era", 15, UIStyle.TEXT)
	era_title.custom_minimum_size.x = 90
	era_row.add_child(era_title)
	era_pick = OptionButton.new()
	era_pick.tooltip_text = "Only units in service by that year can be built. Starting units use the newest of their kind from the era."
	for e in ERAS:
		era_pick.add_item(e[1])
	era_pick.select(max(0, ERAS.map(func(e): return e[0]).find(GameSession.era_year)))
	era_row.add_child(era_pick)
	page.add_child(era_row)
	page.add_child(GameSettings.make_difficulty_row())

	warning = UIStyle.label("", 13, Color(1, 0.55, 0.45))
	page.add_child(warning)

	start_button = UIStyle.button("Start Game", true, 260)
	start_button.pressed.connect(start_game)
	page.add_child(start_button)

	if not scenarios.is_empty():
		select_scenario(scenarios[0])


func select_scenario(data):
	selected_scenario = data
	description.text = data["name"] + "\n" + data.get("description", "")

	for child in players_box.get_children():
		players_box.remove_child(child)
		child.queue_free()
	slot_rows.clear()

	var nation_ids = Nations.get_ids()
	for i in data["slots"].size():
		var slot = data["slots"][i]
		var row = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.add_child(UIStyle.label("Player " + str(i + 1), 15, UIStyle.TEXT))

		var nation = OptionButton.new()
		nation.custom_minimum_size.x = 170
		nation.add_theme_constant_override("icon_max_width", 24)
		nation.get_popup().add_theme_constant_override("icon_max_width", 24)
		for id in nation_ids:
			nation.add_icon_item(Nations.get_flag(id), Nations.get_display_name(id))
			nation.set_item_metadata(nation.item_count - 1, id)
		nation.select(max(nation_ids.find(slot["default_nation"]), 0))
		row.add_child(nation)

		var doctrine = OptionButton.new()
		doctrine.custom_minimum_size.x = 200
		doctrine.tooltip_text = "Doctrine: this nation's playstyle"
		row.add_child(doctrine)

		var controller = OptionButton.new()
		controller.custom_minimum_size.x = 120
		controller.add_item("Human")
		controller.add_item("Computer")
		controller.select(1 if slot.get("default_controller", "human") == "ai" else 0)
		row.add_child(controller)

		# Teams (3+ players): players on the same team are allies.
		var team = OptionButton.new()
		team.tooltip_text = "Team: players on the same team are allies"
		for t in data["slots"].size():
			team.add_item("Team " + str(t + 1))
		team.select(clamp(int(slot.get("team", i)), 0, data["slots"].size() - 1))
		team.visible = data["slots"].size() > 2
		team.item_selected.connect(func(_t): validate())
		if team.visible:
			doctrine.custom_minimum_size.x = 160
			nation.custom_minimum_size.x = 150
		row.add_child(team)

		players_box.add_child(row)

		var summary = UIStyle.label("", 12, UIStyle.TEXT_DIM)
		summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		summary.custom_minimum_size.x = 560
		players_box.add_child(summary)

		var show_summary = func(_i = 0):
			var id = nation.get_item_metadata(nation.selected)
			var doctrines = Nations.get_doctrines(id)
			if doctrine.selected < 0 or doctrine.selected >= doctrines.size():
				summary.text = ""
				return
			var d = doctrines[doctrine.selected]
			summary.text = "   " + d.get("flavor", "") + "  " + d.get("summary", "")
		var fill_doctrines = func(_i = 0):
			var id = nation.get_item_metadata(nation.selected)
			doctrine.clear()
			for d in Nations.get_doctrines(id):
				doctrine.add_item(d["name"])
			if doctrine.item_count > 0:
				doctrine.select(0)
			show_summary.call()
			validate()
		nation.item_selected.connect(fill_doctrines)
		doctrine.item_selected.connect(show_summary)
		slot_rows.append({ "nation": nation, "doctrine": doctrine, "controller": controller, "team": team })
		fill_doctrines.call()
	validate()


func chosen_players() -> Array:
	var players = []
	for row in slot_rows:
		if not is_instance_valid(row["nation"]):
			continue
		players.append({
			"nation": row["nation"].get_item_metadata(row["nation"].selected),
			"doctrine": max(row["doctrine"].selected, 0),
			"controller": "ai" if row["controller"].selected == 1 else "human",
			"team": row["team"].selected,
		})
	return players


func validate():
	var seen = {}
	for p in chosen_players():
		if seen.has(p["nation"]):
			warning.text = "Each player needs a different nation."
			start_button.disabled = true
			return
		seen[p["nation"]] = true
	var teams = {}
	for p in chosen_players():
		teams[p["team"]] = true
	if teams.size() < 2:
		warning.text = "At least two teams are needed."
		start_button.disabled = true
		return
	warning.text = ""
	start_button.disabled = false


# The training map (Data/scenarios/tutorial.json, made by tools/tutorial_map.py).
func start_tutorial():
	GameSession.reset_defaults()
	GameSession.scenario_id = "tutorial"
	GameSession.players = [{ "nation": "USA", "controller": "human", "doctrine": 0, "team": 0 },
		{ "nation": "Russia", "controller": "ai", "doctrine": 0, "team": 1 }]
	GameSession.fog_of_war = false
	GameSession.view_3d = true
	get_tree().change_scene_to_file(WORLD_MAP)


func start_game():
	GameSession.campaign_chapter = -1
	GameSession.editor_scenario = ""
	GameSession.scenario_id = selected_scenario["id"]
	GameSession.players = chosen_players()
	GameSession.fog_of_war = fog_check.button_pressed
	GameSession.view_3d = view_3d_check.button_pressed
	GameSession.battle_scenes = battle_check.button_pressed
	GameSession.era_year = ERAS[era_pick.selected][0]
	GameSession.weather = weather_check.button_pressed
	GameSession.load_path = ""
	get_tree().change_scene_to_file(WORLD_MAP)


# ------------------------------------------------------------
# SETTINGS
# ------------------------------------------------------------

func show_settings():
	clear_page()
	page.add_child(UIStyle.label("SETTINGS", 22, UIStyle.ACCENT))
	var row = GameSettings.make_volume_row()
	row.custom_minimum_size.x = 420
	row.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	page.add_child(row)
	page.add_child(UIStyle.label("Press M in game to mute or unmute quickly.", 13, UIStyle.TEXT_DIM))
	var team_check = CheckBox.new()
	team_check.text = "Team-colored units (paint 3D units in their side's color)"
	team_check.button_pressed = GameSettings.team_colors
	team_check.add_theme_color_override("font_color", UIStyle.TEXT)
	team_check.toggled.connect(func(on):
		GameSettings.team_colors = on
		GameSettings.save())
	page.add_child(team_check)
	page.add_child(GameSettings.make_difficulty_row())


# ------------------------------------------------------------
# LOAD
# ------------------------------------------------------------

func show_load():
	clear_page()
	page.add_child(UIStyle.label("LOAD GAME", 22, UIStyle.ACCENT))
	page.add_child(UIStyle.save_list(
		func(path):
			if SaveSystem.prepare_load(path):
				get_tree().change_scene_to_file(WORLD_MAP),
		func(path):
			SaveSystem.delete_save(path)
			show_load()))


# Faint hex pattern behind the menu.
class HexBackdrop extends Control:
	func _ready():
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw():
		var w = 56.0
		var h = 48.0
		for row in int(size.y / h) + 2:
			for col in int(size.x / w) + 2:
				var center = Vector2(col * w + (w / 2.0 if row % 2 else 0.0), row * h)
				var points = PackedVector2Array()
				for k in 7:
					var angle = PI / 6.0 + k * PI / 3.0
					points.append(center + Vector2(cos(angle), sin(angle)) * 30.0)
				draw_polyline(points, Color(0.3, 0.4, 0.5, 0.08), 1.0)
