extends Node
## Music and sound effects (autoload "Sound"). Every sound is synthesised by tools/make_audio.py.
##
## Every button in the game ticks like a typewriter key on its own: the singleton watches the scene
## tree and connects each BaseButton as it appears. Screens add the cues that carry meaning:
## play("stamp") when an order is queued, mood("tense") when danger is near, and so on.
## Players can switch music and effects off; the choice is kept in user://settings.cfg.

const SETTINGS := "user://settings.cfg"
const SFX := {
	"click": preload("res://assets/audio/click.wav"),
	"paper": preload("res://assets/audio/paper.wav"),
	"stamp": preload("res://assets/audio/stamp.wav"),
	"advance": preload("res://assets/audio/advance.wav"),
	"success": preload("res://assets/audio/success.wav"),
	"failure": preload("res://assets/audio/failure.wav"),
	"phone": preload("res://assets/audio/phone.wav"),
	"crisis": preload("res://assets/audio/crisis.wav"),
	"victory": preload("res://assets/audio/victory.wav"),
	"defeat": preload("res://assets/audio/defeat.wav"),
}
## Loudness of each cue relative to the others, in dB. Clicks are heard hundreds of times.
const LEVEL := {"click": -14.0, "paper": -12.0, "stamp": -8.0, "advance": -9.0, "success": -8.0, "failure": -7.0,
	"phone": -9.0, "crisis": -5.0, "victory": -4.0, "defeat": -4.0}
const MUSIC := {
	"calm": preload("res://assets/audio/music_calm.wav"),
	"tense": preload("res://assets/audio/music_tense.wav"),
}
const MUSIC_DB := -15.0
const SILENT := -60.0
const FADE := 2.5
## Words in overnight field reports that mean good or bad news, for the cue after Advance day.
const GOOD_NEWS := ["now works for the network", "Favour delivered", "Chapter complete", "succeeded", "was promoted"]
const BAD_NEWS := ["turned down", "refused", "discovered", "was arrested", "was caught", "let ", "walked away",
	"no longer works", "exposed", "resigned", "Behind schedule"]

var music_on := true
var effects_on := true
var _voices: Array[AudioStreamPlayer] = []
var _next_voice := 0
var _last_played := {}
var _decks: Array[AudioStreamPlayer] = []
var _fades: Array[Tween] = [null, null]
var _mood := ""
var _cued := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var config := ConfigFile.new()
	if config.load(SETTINGS) == OK:
		music_on = config.get_value("sound", "music", true)
		effects_on = config.get_value("sound", "effects", true)
	for i in 8:
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		_voices.append(voice)
	for stream: AudioStreamWAV in MUSIC.values():
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
	for i in 2:
		var deck := AudioStreamPlayer.new()
		deck.volume_db = SILENT
		add_child(deck)
		_decks.append(deck)
	get_tree().node_added.connect(_on_node_added)

## Plays a cue. The same cue is not repeated within 50 ms, so stacked signals don't double up.
func play(cue: String, delay := 0.0) -> void:
	if not effects_on or not SFX.has(cue):
		return
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	var now := Time.get_ticks_msec()
	if now - int(_last_played.get(cue, -1000)) < 50:
		return
	_last_played[cue] = now
	var voice := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	voice.stream = SFX[cue]
	voice.volume_db = LEVEL.get(cue, -10.0)
	# A little variation keeps repeated keys and stamps from sounding mechanical.
	voice.pitch_scale = randf_range(0.93, 1.07) if cue in ["click", "stamp", "paper"] else 1.0
	voice.play()

## Plays a cue once per key: a crisis stage or an ending should sound once, however often its
## screen is redrawn.
func play_once(cue: String, key: String) -> void:
	if key != _cued:
		_cued = key
		play(cue)

## "calm", "tense" or "" (silence). Crossfades between the two loops.
func mood(name: String) -> void:
	if name == _mood:
		return
	_mood = name
	var incoming: AudioStreamPlayer = null
	if not name.is_empty() and music_on:
		for deck in _decks:
			if deck.playing and deck.stream == MUSIC[name]:
				incoming = deck
		if not incoming:
			# Take an idle deck, or the quieter one if both are still sounding.
			incoming = _decks[0] if _decks[0].volume_db <= _decks[1].volume_db else _decks[1]
			incoming.stream = MUSIC[name]
			incoming.volume_db = SILENT
			incoming.play()
	for index in _decks.size():
		var deck := _decks[index]
		if _fades[index]:
			_fades[index].kill()
		var tween := create_tween()
		_fades[index] = tween
		if deck == incoming:
			tween.tween_property(deck, "volume_db", MUSIC_DB, FADE)
		else:
			tween.tween_property(deck, "volume_db", SILENT, FADE)
			tween.tween_callback(deck.stop)

## The single cue that sums up a night's dispatches: bad news outweighs good, quiet nights are silent.
func news_cue(items: Array) -> String:
	var good := false
	for item: Dictionary in items:
		var text := "%s %s" % [item.get("title", ""), item.get("body", "")]
		for words: String in BAD_NEWS:
			if words in text and item.get("kind", "") in ["covert", "plot"]:
				return "failure"
		for words: String in GOOD_NEWS:
			good = good or words in text
	return "success" if good else ""

func set_music(on: bool) -> void:
	music_on = on
	var current := _mood
	_mood = ""
	if on:
		mood(current)
	else:
		for deck in _decks:
			deck.stop()
		_mood = current
	_save()

func set_effects(on: bool) -> void:
	effects_on = on
	_save()

## Adds "Music: on/off" and "Sound effects: on/off" buttons to a container.
func add_toggles(parent: Node) -> void:
	var UI := preload("res://src/ui/operations_theme.gd")
	var music: Button
	var effects: Button
	music = UI.button(parent, "", func():
		set_music(not music_on)
		music.text = "Music: " + ("on" if music_on else "off"))
	effects = UI.button(parent, "", func():
		set_effects(not effects_on)
		effects.text = "Sound effects: " + ("on" if effects_on else "off"))
	music.text = "Music: " + ("on" if music_on else "off")
	effects.text = "Sound effects: " + ("on" if effects_on else "off")

func _save() -> void:
	var config := ConfigFile.new()
	config.set_value("sound", "music", music_on)
	config.set_value("sound", "effects", effects_on)
	config.save(SETTINGS)

func _on_node_added(node: Node) -> void:
	if node is BaseButton and not node.has_meta("silent"):
		(node as BaseButton).pressed.connect(play.bind("click"))
