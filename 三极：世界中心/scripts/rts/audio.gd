extends Node
# Central sound playback: a small pool of players, per-name rate limiting
# and a global mute toggle. All clips are synthesized by tools/make_audio.py.

const SOUND_PATHS = {
	"select": "res://assets/audio/select.wav",
	"move": "res://assets/audio/move.wav",
	"attack": "res://assets/audio/attack.wav",
	"build": "res://assets/audio/build.wav",
	"train": "res://assets/audio/train.wav",
	"cash": "res://assets/audio/cash.wav",
	"research": "res://assets/audio/research.wav",
	"develop": "res://assets/audio/develop.wav",
	"combat": "res://assets/audio/combat.wav",
	"warning": "res://assets/audio/warning.wav",
	"victory": "res://assets/audio/victory.wav",
	"defeat": "res://assets/audio/defeat.wav",
	"error": "res://assets/audio/error.wav",
}
const RATE_LIMITS = {"combat": 0.15, "select": 0.05, "move": 0.08, "attack": 0.08, "cash": 0.5}

var streams = {}
var players = []
var next_player = 0
var muted = false
var last_played = {}


func _ready():
	for name in SOUND_PATHS:
		# Exported builds remap wav paths to imported data, so try the resource
		# pipeline first and fall back to raw runtime loading for editor/tests.
		var stream = ResourceLoader.load(SOUND_PATHS[name])
		if stream == null:
			stream = AudioStreamWAV.load_from_file(SOUND_PATHS[name])
		streams[name] = stream
	for i in range(8):
		var player = AudioStreamPlayer.new()
		add_child(player)
		players.append(player)


func play(name):
	if muted or not streams.has(name) or streams[name] == null:
		return false
	var now = Time.get_ticks_msec() / 1000.0
	if now - float(last_played.get(name, -99.0)) < float(RATE_LIMITS.get(name, 0.03)):
		return false
	last_played[name] = now
	var player = players[next_player]
	next_player = (next_player + 1) % players.size()
	player.stream = streams[name]
	player.play()
	return true


func toggle_mute():
	muted = not muted
	if muted:
		for player in players:
			player.stop()
	return muted


func _exit_tree():
	for player in players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	players.clear()
	streams.clear()