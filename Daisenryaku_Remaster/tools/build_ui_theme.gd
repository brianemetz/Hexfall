# Builds Assets/UI/theme.tres, the project-wide UI theme (flat, square, Barlow).
# Run: godot --headless -s tools/build_ui_theme.gd
extends SceneTree

const S = preload("res://Scripts/UI/ui_style.gd")

func flat(bg: Color, border: Color, bw := 1, px := 8, py := 4) -> StyleBoxFlat:
	var b = StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = border
	b.set_border_width_all(bw)
	b.set_corner_radius_all(0)
	b.anti_aliasing = false
	b.content_margin_left = px
	b.content_margin_right = px
	b.content_margin_top = py
	b.content_margin_bottom = py
	return b

func _init():
	var t = Theme.new()
	var body = load("res://Assets/Fonts/Barlow-Medium.ttf")
	t.default_font = body
	t.default_font_size = 15
	var hover = S.BG_LIGHT.lightened(0.08)
	var edge = flat(hover, S.BORDER)
	edge.border_width_left = 3
	edge.border_color = S.ACCENT
	edge.content_margin_left = 10
	for c in ["Button", "OptionButton", "MenuButton", "CheckButton", "CheckBox"]:
		var normal = flat(S.BG_LIGHT, S.BORDER, 1 if c in ["Button", "OptionButton", "MenuButton"] else 0, 10, 5)
		t.set_stylebox("normal", c, normal)
		t.set_stylebox("hover", c, edge)
		t.set_stylebox("pressed", c, flat(S.ACCENT.darkened(0.55), S.ACCENT, 1, 10, 5))
		t.set_stylebox("disabled", c, flat(S.BG, S.BORDER.darkened(0.3), 1, 10, 5))
		t.set_stylebox("focus", c, flat(Color(0, 0, 0, 0), S.ACCENT, 1))
		if c in ["CheckBox", "CheckButton"]:
			var clear = flat(Color(0, 0, 0, 0), S.BORDER, 0, 4, 4)
			t.set_stylebox("normal", c, clear)
			t.set_stylebox("pressed", c, clear)
			t.set_stylebox("hover", c, flat(Color(1, 1, 1, 0.04), S.BORDER, 0, 4, 4))
			t.set_stylebox("hover_pressed", c, flat(Color(1, 1, 1, 0.04), S.BORDER, 0, 4, 4))
		t.set_color("font_color", c, S.TEXT)
		t.set_color("font_hover_color", c, Color.WHITE)
		t.set_color("font_pressed_color", c, S.ACCENT.lightened(0.3))
		if c in ["CheckBox", "CheckButton"]:
			t.set_color("font_pressed_color", c, S.TEXT)
		t.set_color("font_disabled_color", c, S.TEXT_DIM.darkened(0.3))
	t.set_color("font_color", "Label", S.TEXT)
	for c in ["PanelContainer", "Panel"]:
		t.set_stylebox("panel", c, flat(S.BG, S.BORDER, 1, 12, 10))
	t.set_stylebox("panel", "PopupMenu", flat(S.BG, S.BORDER, 1, 4, 4))
	t.set_stylebox("hover", "PopupMenu", flat(S.ACCENT.darkened(0.55), S.ACCENT, 0, 4, 2))
	t.set_stylebox("panel", "PopupPanel", flat(S.BG, S.BORDER, 1, 8, 8))
	t.set_stylebox("panel", "AcceptDialog", flat(S.BG, S.BORDER, 1, 12, 10))
	t.set_stylebox("panel", "TooltipPanel", flat(Color(0.03, 0.035, 0.04, 0.97), S.BORDER, 1, 8, 5))
	t.set_color("font_color", "TooltipLabel", S.TEXT)
	for c in ["LineEdit", "TextEdit", "SpinBox"]:
		t.set_stylebox("normal", c, flat(Color(0.03, 0.035, 0.04), S.BORDER, 1, 8, 4))
		t.set_stylebox("focus", c, flat(Color(0, 0, 0, 0), S.ACCENT, 1))
	t.set_stylebox("panel", "ItemList", flat(Color(0.03, 0.035, 0.04), S.BORDER, 1, 4, 4))
	t.set_stylebox("selected", "ItemList", flat(S.ACCENT.darkened(0.55), S.ACCENT, 0))
	t.set_stylebox("selected_focus", "ItemList", flat(S.ACCENT.darkened(0.55), S.ACCENT, 0))
	t.set_stylebox("panel", "TabContainer", flat(S.BG, S.BORDER, 1, 10, 8))
	t.set_stylebox("tab_selected", "TabContainer", flat(S.BG_LIGHT, S.ACCENT, 0, 12, 5))
	t.get_stylebox("tab_selected", "TabContainer").border_width_top = 2
	t.set_stylebox("tab_unselected", "TabContainer", flat(S.BG, S.BORDER, 0, 12, 5))
	t.set_stylebox("tab_hovered", "TabContainer", flat(hover, S.BORDER, 0, 12, 5))
	for c in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", c, flat(Color(0, 0, 0, 0.25), S.BORDER, 0, 0, 0))
		t.set_stylebox("grabber", c, flat(S.BORDER, S.BORDER, 0, 3, 3))
		t.set_stylebox("grabber_highlight", c, flat(S.TEXT_DIM, S.BORDER, 0, 3, 3))
		t.set_stylebox("grabber_pressed", c, flat(S.ACCENT, S.BORDER, 0, 3, 3))
	for c in ["HSlider", "VSlider"]:
		t.set_stylebox("slider", c, flat(S.BORDER, S.BORDER, 0, 0, 2))
		t.set_stylebox("grabber_area", c, flat(S.ACCENT.darkened(0.2), S.BORDER, 0, 0, 2))
	t.set_stylebox("background", "ProgressBar", flat(Color(0.03, 0.035, 0.04), S.BORDER, 1, 0, 0))
	t.set_stylebox("fill", "ProgressBar", flat(S.ACCENT, S.ACCENT, 0, 0, 0))
	t.set_stylebox("separator", "HSeparator", flat(S.BORDER, S.BORDER, 0, 0, 0))
	t.set_constant("separation", "HSeparator", 1)
	# Header variation: condensed semibold
	t.add_type("HeaderLabel")
	t.set_type_variation("HeaderLabel", "Label")
	t.set_font("font", "HeaderLabel", load("res://Assets/Fonts/BarlowSemiCondensed-SemiBold.ttf"))
	t.set_color("font_color", "HeaderLabel", S.ACCENT)
	var err = ResourceSaver.save(t, "res://Assets/UI/theme.tres")
	print("theme saved: ", err)
	quit()
