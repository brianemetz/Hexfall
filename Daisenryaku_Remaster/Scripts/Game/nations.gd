class_name Nations
extends RefCounted

# Reads Data/nations.json: names, colors and symbol sets of playable nations.

const DATA_PATH = "res://Data/nations.json"
const NEUTRAL = "Neutral"
const NEUTRAL_COLOR = Color(0.75, 0.75, 0.75)

static var _nations = {}


static func get_all() -> Dictionary:
	if _nations.is_empty():
		var file = FileAccess.open(DATA_PATH, FileAccess.READ)
		if file == null:
			push_error("Could not open " + DATA_PATH)
			return {}
		var parsed = JSON.parse_string(file.get_as_text())
		if parsed == null or not parsed.has("nations"):
			push_error(DATA_PATH + " is not valid JSON or has no \"nations\" section")
			return {}
		_nations = parsed["nations"]
	return _nations


static func get_ids() -> Array:
	return get_all().keys()


static func has(nation: String) -> bool:
	return get_all().has(nation)


static func get_color(nation: String) -> Color:
	if nation == NEUTRAL or not has(nation):
		return NEUTRAL_COLOR
	return Color.html(get_all()[nation]["color"])


static func get_display_name(nation: String) -> String:
	if not has(nation):
		return nation
	return get_all()[nation]["name"]


static func get_icon_suffix(nation: String) -> String:
	if not has(nation):
		return "friendly"
	return get_all()[nation]["icon_suffix"]
