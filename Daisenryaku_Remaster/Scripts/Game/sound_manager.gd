extends Node

# Plays short sound effects from Assets/Sounds/<name>.wav.
# Several can overlap. Press M in game to mute/unmute.

const SOUND_DIR = "res://Assets/Sounds/"
const VOICES = 6

static var muted = false

var players = []
var cache = {}
var next_voice = 0


func _ready():
	for i in VOICES:
		var player = AudioStreamPlayer.new()
		player.volume_db = -6.0
		add_child(player)
		players.append(player)


func play(sound_name: String, volume_db := -6.0):
	if muted:
		return
	if not cache.has(sound_name):
		var path = SOUND_DIR + sound_name + ".wav"
		cache[sound_name] = load(path) if ResourceLoader.exists(path) else null
	var stream = cache[sound_name]
	if stream == null:
		return
	var player = players[next_voice]
	next_voice = (next_voice + 1) % VOICES
	player.stream = stream
	player.volume_db = volume_db
	player.play()


static func toggle_mute() -> bool:
	muted = not muted
	return muted
