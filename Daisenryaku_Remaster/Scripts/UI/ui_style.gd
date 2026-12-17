class_name UIStyle
extends RefCounted

# Shared colors and widget helpers for the menus.

const BG = Color(0.06, 0.09, 0.12, 0.95)
const BG_LIGHT = Color(0.11, 0.15, 0.2, 0.95)
const BORDER = Color(0.24, 0.31, 0.38)
const ACCENT = Color(0.91, 0.72, 0.29)
const TEXT = Color(0.87, 0.9, 0.93)
const TEXT_DIM = Color(0.58, 0.64, 0.7)


static func box(bg: Color, border: Color, border_width := 1, radius := 4, pad_x := 0, pad_y := 0) -> StyleBoxFlat:
	var b = StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = border
	b.set_border_width_all(border_width)
	b.set_corner_radius_all(radius)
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
	return l


static func panel(pad := 16) -> PanelContainer:
	var p = PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(BG, BORDER, 1, 6, pad, pad))
	return p


# Amber "primary" or dark "secondary" button.
static func button(text: String, primary := false, min_width := 220) -> Button:
	var b = Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(min_width, 40)
	b.add_theme_font_size_override("font_size", 16)
	if primary:
		b.add_theme_color_override("font_color", Color(0.1, 0.08, 0.02))
		b.add_theme_color_override("font_hover_color", Color.BLACK)
		b.add_theme_stylebox_override("normal", box(ACCENT, ACCENT.darkened(0.4), 2, 4))
		b.add_theme_stylebox_override("hover", box(ACCENT.lightened(0.15), ACCENT, 2, 4))
		b.add_theme_stylebox_override("pressed", box(ACCENT.darkened(0.2), ACCENT, 2, 4))
	else:
		b.add_theme_color_override("font_color", TEXT)
		b.add_theme_color_override("font_hover_color", ACCENT)
		b.add_theme_stylebox_override("normal", box(BG_LIGHT, BORDER, 1, 4))
		b.add_theme_stylebox_override("hover", box(BG_LIGHT.lightened(0.08), ACCENT, 1, 4))
		b.add_theme_stylebox_override("pressed", box(BG, ACCENT, 1, 4))
	b.add_theme_color_override("font_disabled_color", TEXT_DIM.darkened(0.3))
	b.add_theme_stylebox_override("disabled", box(BG, BORDER.darkened(0.3), 1, 4))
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
