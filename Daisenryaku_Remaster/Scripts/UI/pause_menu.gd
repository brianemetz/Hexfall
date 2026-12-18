extends Control

# In-game menu (Esc or the MENU button): resume, save, load,
# back to the main menu, quit.

const MAIN_MENU = "res://Scenes/main_menu.tscn"
const WORLD_MAP = "res://world_map.tscn"

var world = null
var content: VBoxContainer
var message: Label


func setup(world_map):
	world = world_map


func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel = UIStyle.panel(24)
	center.add_child(panel)
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	panel.add_child(content)


func open():
	visible = true
	show_main_page()


func close():
	visible = false


func toggle():
	if visible:
		close()
	else:
		open()


func clear():
	for child in content.get_children():
		child.queue_free()


func show_main_page(note := ""):
	clear()
	content.add_child(UIStyle.label("PAUSED", 22, UIStyle.ACCENT))
	message = UIStyle.label(note, 13, UIStyle.TEXT_DIM)
	content.add_child(message)

	var resume = UIStyle.button("Resume", true)
	resume.pressed.connect(close)
	content.add_child(resume)

	var save = UIStyle.button("Save Game")
	save.disabled = world.ai_running or world.game_over
	save.pressed.connect(func():
		var path = SaveSystem.save_game(world)
		show_main_page("Saved." if path != "" else "Save failed."))
	content.add_child(save)

	var report = UIStyle.button("Battle Report")
	report.pressed.connect(func():
		close()
		world.show_battle_report(world.game_over))
	content.add_child(report)

	content.add_child(GameSettings.make_volume_row())

	var load = UIStyle.button("Load Game")
	load.pressed.connect(show_load_page)
	content.add_child(load)

	var from_editor = GameSession.editor_scenario != ""
	var menu = UIStyle.button("Back to Map Editor" if from_editor else "Main Menu")
	menu.pressed.connect(func():
		Engine.time_scale = 1.0
		world.get_tree().change_scene_to_file("res://Scenes/map_editor.tscn" if from_editor else MAIN_MENU))
	content.add_child(menu)

	var quit = UIStyle.button("Quit to Desktop")
	quit.pressed.connect(func(): world.get_tree().quit())
	content.add_child(quit)


func show_load_page():
	clear()
	content.add_child(UIStyle.label("LOAD GAME", 22, UIStyle.ACCENT))
	content.add_child(UIStyle.save_list(func(path):
		if SaveSystem.prepare_load(path):
			world.get_tree().change_scene_to_file(WORLD_MAP)))
	var back = UIStyle.button("Back")
	back.pressed.connect(func(): show_main_page())
	content.add_child(back)
