class_name GameSettings
extends RefCounted

# Player settings that last between games (saved in user://settings.cfg).
# For now: the master volume.

const PATH = "user://settings.cfg"

static var master_volume = 0.8     # 0.0 - 1.0
static var team_colors = true      # 3D units painted in their side's color
static var difficulty = 1          # 0 easy, 1 normal, 2 hard (computer players)

const DIFFICULTY_NAMES = ["Easy", "Normal", "Hard"]
# Computer players' income and starting money, by difficulty.
const AI_INCOME = [0.75, 1.0, 1.3]
static var _loaded = false


static func load_and_apply():
	if not _loaded:
		var config = ConfigFile.new()
		if config.load(PATH) == OK:
			master_volume = clampf(float(config.get_value("audio", "master_volume", master_volume)), 0.0, 1.0)
			team_colors = bool(config.get_value("video", "team_colors", team_colors))
			difficulty = clampi(int(config.get_value("game", "difficulty", difficulty)), 0, 2)
		_loaded = true
	apply()


static func apply():
	var bus = AudioServer.get_bus_index("Master")
	AudioServer.set_bus_mute(bus, master_volume <= 0.001)
	AudioServer.set_bus_volume_db(bus, linear_to_db(max(master_volume, 0.001)))


static func save():
	var config = ConfigFile.new()
	config.load(PATH)
	config.set_value("audio", "master_volume", master_volume)
	config.set_value("video", "team_colors", team_colors)
	config.set_value("game", "difficulty", difficulty)
	config.save(PATH)


static func set_master_volume(value: float):
	master_volume = clampf(value, 0.0, 1.0)
	apply()


# A "Volume  [-----o----]  80%" row for the menus.
static func make_volume_row() -> Control:
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var title = UIStyle.label("Volume", 15, UIStyle.TEXT)
	title.custom_minimum_size.x = 70
	row.add_child(title)

	var slider = HSlider.new()
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 1
	slider.value = round(master_volume * 100.0)
	slider.custom_minimum_size = Vector2(160, 24)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.focus_mode = Control.FOCUS_NONE
	row.add_child(slider)

	var value_label = UIStyle.label(str(int(slider.value)) + "%", 14, UIStyle.TEXT_DIM)
	value_label.custom_minimum_size.x = 44
	row.add_child(value_label)

	slider.value_changed.connect(func(v):
		set_master_volume(v / 100.0)
		value_label.text = str(int(v)) + "%")
	slider.drag_ended.connect(func(_changed): save())
	# Clicking the bar (no drag) also saves.
	slider.gui_input.connect(func(event):
		if event is InputEventMouseButton and not event.pressed:
			save())
	return row


# A "Difficulty  [Normal v]" row for the menus.
static func make_difficulty_row() -> Control:
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var title = UIStyle.label("Difficulty", 15, UIStyle.TEXT)
	title.custom_minimum_size.x = 90
	row.add_child(title)
	var pick = OptionButton.new()
	for n in DIFFICULTY_NAMES:
		pick.add_item(n)
	pick.select(difficulty)
	pick.tooltip_text = "Easy: computer players earn 25% less.  Hard: they earn 30% more and start richer."
	pick.item_selected.connect(func(i):
		difficulty = i
		save())
	row.add_child(pick)
	return row
