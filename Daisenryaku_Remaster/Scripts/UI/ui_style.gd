class_name UIStyle
extends RefCounted

# Shared colors and widget helpers for every screen (menus, HUD, radial
# menu). The look is flat and square: graphite panels, hairline borders,
# one muted amber accent, and the Barlow typeface (Assets/Fonts, SIL OFL).
# The project-wide theme (Assets/UI/theme.tres, built by
# tools/build_ui_theme.gd) uses the same values for stock controls.

const BG = Color(0.055, 0.063, 0.071, 0.94)
const BG_LIGHT = Color(0.098, 0.11, 0.125, 0.96)
const BORDER = Color(0.22, 0.25, 0.28)
const ACCENT = Color(0.83, 0.67, 0.34)
const TEXT = Color(0.86, 0.88, 0.89)
const TEXT_DIM = Color(0.55, 0.59, 0.62)
const HEADER_FONT = preload("res://Assets/Fonts/BarlowSemiCondensed-SemiBold.ttf")
const RADIUS = 0          # square corners everywhere


static func box(bg: Color, border: Color, border_width := 1, radius := 4, pad_x := 0, pad_y := 0) -> StyleBoxFlat:
	var b = StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = border
	b.set_border_width_all(border_width)
	b.set_corner_radius_all(mini(radius, RADIUS))
	b.content_margin_left = pad_x
	b.content_margin_right = pad_x
	b.content_margin_top = pad_y
	b.content_margin_bottom = pad_y
	return b


static func label(text: String, size := 15, color := TEXT) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if size >= 20:
		l.add_theme_font_override("font", HEADER_FONT)
	return l


static func panel(pad := 16) -> PanelContainer:
	var p = PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(BG, BORDER, 1, 0, pad, pad))
	return p


# Amber "primary" or dark "secondary" button.
static func button(text: String, primary := false, min_width := 220) -> Button:
	var b = Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(min_width, 38)
	b.add_theme_font_size_override("font_size", 15)
	if primary:
		b.add_theme_color_override("font_color", Color(0.07, 0.06, 0.04))
		b.add_theme_color_override("font_hover_color", Color.BLACK)
		b.add_theme_color_override("font_pressed_color", Color.BLACK)
		b.add_theme_stylebox_override("normal", box(ACCENT, ACCENT.darkened(0.25), 1, 0))
		b.add_theme_stylebox_override("hover", box(ACCENT.lightened(0.1), ACCENT.lightened(0.3), 1, 0))
		b.add_theme_stylebox_override("pressed", box(ACCENT.darkened(0.15), ACCENT.darkened(0.3), 1, 0))
	else:
		b.add_theme_color_override("font_color", TEXT)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.add_theme_color_override("font_pressed_color", ACCENT)
		b.add_theme_stylebox_override("normal", box(BG_LIGHT, BORDER, 1, 0))
		b.add_theme_stylebox_override("hover", accent_edge(box(BG_LIGHT.lightened(0.05), BORDER.lightened(0.15), 1, 0)))
		b.add_theme_stylebox_override("pressed", accent_edge(box(BG, BORDER, 1, 0)))
	b.add_theme_color_override("font_disabled_color", TEXT_DIM.darkened(0.3))
	b.add_theme_stylebox_override("disabled", box(BG, BORDER.darkened(0.3), 1, 0))
	return b


# A 3 px amber bar on the left edge: the hover and active marker.
static func accent_edge(b: StyleBoxFlat) -> StyleBoxFlat:
	b.border_width_left = 3
	b.border_color = ACCENT
	b.border_width_top = 0
	b.border_width_right = 0
	b.border_width_bottom = 0
	return b


# A scrollable list of saved games; on_pick(path) is called when one is chosen.
static func save_list(on_pick: Callable, on_delete = null) -> ScrollContainer:
	var scroll = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(460, 260)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	var saves = SaveSystem.list_saves()
	if saves.is_empty():
		list.add_child(label("No saved games yet.", 14, TEXT_DIM))
	for save in saves:
		var row = HBoxContainer.new()
		var pick = button(save["name"] + "\n" + save["saved_at"] + "  ·  " + save["scenario_name"], false, 360)
		pick.custom_minimum_size.y = 54
		pick.add_theme_font_size_override("font_size", 13)
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var path = save["path"]
		pick.pressed.connect(func(): on_pick.call(path))
		row.add_child(pick)
		if on_delete != null:
			var del = button("Delete", false, 70)
			del.custom_minimum_size.y = 54
			del.pressed.connect(func(): on_delete.call(path))
			row.add_child(del)
		list.add_child(row)
	return scroll
