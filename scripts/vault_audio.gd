class_name VaultAudio
extends Node

# VAULT SOUND (slice 12): a small observer-only cue layer. Every cue is synthesized here from sine and
# triangle oscillators (no audio assets, no RNG of any kind), built once on first use and cached. It
# watches the game's signals and changes nothing the simulation, saves or records can see.

const DEFAULT_PREFS_PATH := "user://vault_prefs.cfg"
const PREFS_SECTION := "audio"
const MIX_RATE := 22050
const MAX_PEAK := 0.45
const ATTACK_SECONDS := 0.005
const RELEASE_CURVE := 5.0
const COOLDOWN_MS := 80
const VOICE_COUNT := 4
const UI_VOICE := 0
const LOG_CAP := 64
const SINE := 0
const TRIANGLE := 1
const UI_CUES: Array[String] = ["click", "place"]
# Event voices are stolen only from a strictly lower priority, so win/loss/alarm are never cut by less.
const PRIORITY := {"milestone": 1, "contract": 1, "contract_charter": 1, "alarm": 2, "win": 3, "loss": 3}

const C4 := 261.63
const EB4 := 311.13
const G4 := 392.0
const B4 := 493.88
const C5 := 523.25
const D5 := 587.33
const E5 := 659.25
const G5 := 783.99
const C6 := 1046.5

# Each segment: [start s, length s, wave, start Hz, end Hz, amplitude, release s]. The summed cue is
# scaled to its peak (full scale), so amplitudes are relative within a cue.
const CUES := {
	"click": {"peak": 0.20, "segments": [[0.0, 0.030, SINE, 1800.0, 1800.0, 1.0, 0.025]]},
	"place": {"peak": 0.35, "segments": [
		[0.0, 0.090, TRIANGLE, 220.0, 165.0, 1.0, 0.080],
		[0.0, 0.015, SINE, 1200.0, 1200.0, 0.5, 0.010],
	]},
	"milestone": {"peak": 0.40, "segments": [
		[0.00, 0.10, SINE, C5, C5, 1.0, 0.07], [0.00, 0.10, SINE, 2.0 * C5, 2.0 * C5, 0.3, 0.07],
		[0.08, 0.10, SINE, E5, E5, 1.0, 0.07], [0.08, 0.10, SINE, 2.0 * E5, 2.0 * E5, 0.3, 0.07],
		[0.16, 0.19, SINE, G5, G5, 1.0, 0.15], [0.16, 0.19, SINE, 2.0 * G5, 2.0 * G5, 0.3, 0.15],
	]},
	"contract": {"peak": 0.45, "segments": [
		[0.00, 0.06, TRIANGLE, 110.0, 110.0, 1.0, 0.05],
		[0.06, 0.40, SINE, G4, G4, 0.6, 0.30], [0.06, 0.40, SINE, B4, B4, 0.6, 0.30], [0.06, 0.40, SINE, D5, D5, 0.6, 0.30],
	]},
	"contract_charter": {"peak": 0.45, "segments": [
		[0.00, 0.06, TRIANGLE, 110.0, 110.0, 1.0, 0.05],
		[0.06, 0.40, SINE, G4, G4, 0.6, 0.30], [0.06, 0.40, SINE, B4, B4, 0.6, 0.30], [0.06, 0.40, SINE, D5, D5, 0.6, 0.30],
		[0.20, 0.35, SINE, G5, G5, 0.5, 0.28],
	]},
	"alarm": {"peak": 0.40, "segments": [
		[0.00, 0.12, TRIANGLE, 660.0, 660.0, 1.0, 0.04], [0.12, 0.12, TRIANGLE, 880.0, 880.0, 1.0, 0.04],
		[0.24, 0.12, TRIANGLE, 660.0, 660.0, 1.0, 0.04], [0.36, 0.12, TRIANGLE, 880.0, 880.0, 1.0, 0.04],
	]},
	"win": {"peak": 0.45, "segments": [
		[0.00, 0.12, SINE, C5, C5, 0.7, 0.08], [0.07, 0.12, SINE, E5, E5, 0.7, 0.08],
		[0.14, 0.12, SINE, G5, G5, 0.7, 0.08], [0.21, 0.12, SINE, C6, C6, 0.7, 0.08],
		[0.28, 0.60, SINE, C5, C5, 0.5, 0.45], [0.28, 0.60, SINE, E5, E5, 0.5, 0.45],
		[0.28, 0.60, SINE, G5, G5, 0.5, 0.45], [0.28, 0.60, SINE, C6, C6, 0.4, 0.45],
	]},
	"loss": {"peak": 0.40, "segments": [
		[0.00, 0.22, TRIANGLE, G4, G4, 1.0, 0.15],
		[0.20, 0.22, TRIANGLE, EB4, EB4, 1.0, 0.15],
		[0.40, 0.38, TRIANGLE, C4, C4, 1.0, 0.30],
	]},
}

var game: VaultGame
var log_cues := false
var cue_log: Array[Dictionary] = []
var muted := false
# Injectable monotonic clock in milliseconds.
var clock: Callable = Callable(Time, &"get_ticks_msec")
var voices: Array[AudioStreamPlayer] = []
var _voice_cue: Array[String] = []
var _voice_until: Array[int] = []
var _next_event_voice := 0
var _last_played := {}
var _streams := {}


func _init() -> void:
	for index in VOICE_COUNT:
		_voice_cue.append("")
		_voice_until.append(0)


func setup(game_node: VaultGame) -> void:
	game = game_node
	var root := get_tree().root
	var drain := Callable(get_script(), &"_drain_on_shutdown")
	if not root.tree_exiting.is_connected(drain):
		root.tree_exiting.connect(drain)
	for index in VOICE_COUNT:
		var player := AudioStreamPlayer.new()
		player.name = "Voice%d" % index
		player.bus = &"Master"
		add_child(player)
		voices.append(player)
	muted = _load_muted()
	game.game_won.connect(_on_game_won)
	game.game_lost.connect(_on_game_lost)
	game.milestone_claimed.connect(_on_milestone_claimed)
	game.breach_system.warning_started.connect(_on_breach_warning_started)
	_hook_buttons(game)
	get_tree().node_added.connect(_on_node_added)


static func cue_names() -> Array:
	return CUES.keys()


func cue_stream(cue: String) -> AudioStreamWAV:
	if not _streams.has(cue):
		_streams[cue] = build_stream(cue)
	return _streams[cue]


func play_cue(cue: String) -> bool:
	if not CUES.has(cue):
		return false
	# Away replay, settlement and rollback: rejected here, before any log or cooldown, never queued.
	if game != null and (game.away_active() or game._away_running):
		return false
	var now := int(clock.call())
	if _last_played.has(cue) and now - int(_last_played[cue]) < COOLDOWN_MS:
		return false
	_last_played[cue] = now
	if muted:
		_log(cue, -1, true)
		return false
	var voice := _pick_voice(cue, now)
	if voice < 0:
		return false
	var stream := cue_stream(cue)
	_voice_cue[voice] = cue
	_voice_until[voice] = now + ceili(stream.get_length() * 1000.0)
	if voice < voices.size():
		voices[voice].stream = stream
		voices[voice].play()
	_log(cue, voice, false)
	return true


func contract_completed(charter_star: bool) -> void:
	play_cue("contract_charter" if charter_star else "contract")


func blueprint_placed() -> void:
	play_cue("place")


func voice_cue(voice: int) -> String:
	return _voice_cue[voice] if is_voice_busy(voice) else ""


func is_voice_busy(voice: int) -> bool:
	return _voice_cue[voice] != "" and int(clock.call()) < _voice_until[voice]


func toggle_mute() -> void:
	set_muted(not muted)


func set_muted(value: bool) -> void:
	muted = value
	if muted:
		stop_all()
	_save_muted()
	if game != null and game.player_orders != null:
		game.player_orders.refresh_sound_button()


func stop_all() -> void:
	for player: AudioStreamPlayer in voices:
		player.stop()
	for index in VOICE_COUNT:
		_voice_cue[index] = ""
		_voice_until[index] = 0


# Release voice streams before shutdown so a cue still sounding at exit leaves no leaked playback.
func _exit_tree() -> void:
	for player: AudioStreamPlayer in voices:
		player.stop()
		player.stream = null
	_streams.clear()


# Children have already stopped their voices. Allow a final mix even if every VaultAudio was freed.
static func _drain_on_shutdown() -> void:
	OS.delay_msec(100)


func _pick_voice(cue: String, now: int) -> int:
	if cue in UI_CUES:
		return UI_VOICE
	var events := VOICE_COUNT - 1
	for offset in events:
		var voice := 1 + (_next_event_voice + offset) % events
		if now >= _voice_until[voice]:
			_next_event_voice = voice % events
			return voice
	var priority := int(PRIORITY[cue])
	var victim := -1
	for voice in range(1, VOICE_COUNT):
		var held := int(PRIORITY.get(_voice_cue[voice], 0))
		if held >= priority:
			continue
		if victim < 0 or held < int(PRIORITY.get(_voice_cue[victim], 0)) or (held == int(PRIORITY.get(_voice_cue[victim], 0)) and _voice_until[voice] < _voice_until[victim]):
			victim = voice
	return victim


func _log(cue: String, voice: int, was_muted: bool) -> void:
	if not log_cues:
		return
	cue_log.append({"cue": cue, "voice": voice, "muted": was_muted})
	while cue_log.size() > LOG_CAP:
		cue_log.pop_front()


func _on_game_won(_survivors: int) -> void:
	play_cue("win")


func _on_game_lost() -> void:
	play_cue("loss")


func _on_milestone_claimed(_id: String, _reward: int) -> void:
	play_cue("milestone")


func _on_breach_warning_started() -> void:
	play_cue("alarm")


# Clicks ride button_down: Wing Ledger rebinding disconnects every pressed listener on its rows.
func _on_node_added(node: Node) -> void:
	if node is BaseButton and game != null and game.is_ancestor_of(node):
		_hook_button(node as BaseButton)


func _hook_buttons(node: Node) -> void:
	if node is BaseButton:
		_hook_button(node as BaseButton)
	for child: Node in node.get_children():
		_hook_buttons(child)


func _hook_button(button: BaseButton) -> void:
	for connection: Dictionary in button.button_down.get_connections():
		if (connection.callable as Callable).get_object() == self:
			return
	button.button_down.connect(_on_button_down.bind(button))


func _on_button_down(button: BaseButton) -> void:
	if not button.disabled:
		play_cue("click")


# Same isolation rule as ledger_enabled(): the real profile only from a script-less main loop or an
# injected path; a scripted run on the default path keeps the setting in memory.
func _prefs_on_disk() -> bool:
	var loop := Engine.get_main_loop()
	if loop != null and loop.get_script() == null:
		return true
	return ProjectSettings.globalize_path(game.audio_prefs_path) != ProjectSettings.globalize_path(DEFAULT_PREFS_PATH)


func _load_muted() -> bool:
	if not _prefs_on_disk():
		return muted
	var prefs := ConfigFile.new()
	return prefs.load(game.audio_prefs_path) == OK and bool(prefs.get_value(PREFS_SECTION, "muted", false))


# Load, set, save: the idle-start section in the same file survives. An unreadable file is never overwritten.
func _save_muted() -> void:
	if game == null or not _prefs_on_disk():
		return
	var prefs := ConfigFile.new()
	var err := prefs.load(game.audio_prefs_path)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		return
	prefs.set_value(PREFS_SECTION, "muted", muted)
	prefs.save(game.audio_prefs_path)


static func build_stream(cue: String) -> AudioStreamWAV:
	var spec: Dictionary = CUES[cue]
	var segments: Array = spec.segments
	var end := 0
	for segment: Array in segments:
		end = maxi(end, roundi(float(segment[0]) * MIX_RATE) + roundi(float(segment[1]) * MIX_RATE))
	# One trailing silent sample: every cue ends on 0.
	var mix := PackedFloat32Array()
	mix.resize(end + 1)
	var attack := roundi(ATTACK_SECONDS * MIX_RATE)
	for segment: Array in segments:
		var start := roundi(float(segment[0]) * MIX_RATE)
		var length := roundi(float(segment[1]) * MIX_RATE)
		var wave := int(segment[2])
		var from_hz := float(segment[3])
		var to_hz := float(segment[4])
		var amplitude := float(segment[5])
		var release := mini(roundi(float(segment[6]) * MIX_RATE), length - attack)
		var phase := 0.0
		for index in length:
			var tone := sin(TAU * phase) if wave == SINE else 1.0 - 4.0 * absf(phase - 0.5)
			mix[start + index] += amplitude * _envelope(index, length, attack, release) * tone
			phase = fmod(phase + lerpf(from_hz, to_hz, float(index) / float(length)) / MIX_RATE, 1.0)
	var raw_peak := 0.0
	for value: float in mix:
		raw_peak = maxf(raw_peak, absf(value))
	var scale := minf(float(spec.peak), MAX_PEAK) * 32767.0 / raw_peak
	var data := PackedByteArray()
	data.resize(mix.size() * 2)
	for index in mix.size():
		data.encode_s16(index * 2, clampi(roundi(mix[index] * scale), -32766, 32766))
	data.encode_s16((mix.size() - 1) * 2, 0)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = data
	return stream


# Linear attack from 0, then an exponential release that lands exactly on 0 at the segment's last sample.
static func _envelope(index: int, length: int, attack: int, release: int) -> float:
	if index < attack:
		return float(index) / float(attack)
	var release_from := length - release
	if index < release_from:
		return 1.0
	var x := float(index - release_from) / float(maxi(1, release - 1))
	return (exp(-RELEASE_CURVE * x) - exp(-RELEASE_CURVE)) / (1.0 - exp(-RELEASE_CURVE))
