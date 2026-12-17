extends "res://tests/prime_works_base.gd"

# VAULT SOUND (slice 12): the procedural cue layer. Signal to cue mapping, player-only placement,
# away silence, throttle, voices, mute (M + MENU button) with its prefs file, deterministic synthesis
# and click hooks. Every prefs, records and save file is owned by this suite and removed at the end.

const VaultAudio := preload("res://scripts/vault_audio.gd")
const WING := 4242
const LEDGER_WING := 0x0777

var _now := 0
var _dir := ""
var _serial := 0


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_dir = "user://test_vault_audio_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_dir))
	# A process can only quit once. Run either shutdown path alone with -- --audio-free or -- --audio-attached.
	var args := OS.get_cmdline_user_args()
	if "--audio-free" in args or "--audio-attached" in args:
		_shutdown_probe("--audio-free" in args)
		return
	await _run_frame_case("vault_audio_signal_cue_mapping", _test_signal_mapping)
	await _run_frame_case("vault_audio_failed_and_cook_placement_silent", _test_placement)
	await _run_frame_case("vault_audio_away_replay_and_rollback_silent", _test_away_silent)
	await _run_frame_case("vault_audio_loaded_outcome_silent", _test_loaded_outcome)
	await _run_frame_case("vault_audio_throttle_0_79_80", _test_throttle)
	await _run_frame_case("vault_audio_voice_priority", _test_voice_priority)
	await _run_frame_case("vault_audio_mute_m_label_and_prefs", _test_mute_and_prefs)
	await _run_frame_case("vault_audio_deterministic_synthesis", _test_synthesis)
	await _run_frame_case("vault_audio_global_rng_untouched", _test_rng_untouched)
	await _run_frame_case("vault_audio_late_button_and_ledger_select_click_once", _test_clicks)
	await _run_frame_case("vault_audio_teardown", _test_teardown)
	_shutdown_probe(false)


func _shutdown_probe(free_first: bool) -> void:
	var game := _spawn_game()
	game.set_process(false)
	var audio := _arm(game)
	_remove_dir()
	_assert_true(audio.play_cue("win") and audio.voices[1].playing, "active playback before shutdown")
	if free_first:
		_dispose(game)
	_finish_suite("VAULT AUDIO")


func _test_teardown() -> void:
	for index in 3:
		var instance := _spawn_game()
		_assert_true(_arm(instance).play_cue("win"), "play before teardown %d" % index)
		_dispose(instance)
	var drains := 0
	for connection: Dictionary in root.tree_exiting.get_connections():
		if connection.callable == Callable(VaultAudio, &"_drain_on_shutdown"):
			drains += 1
	_assert_equal(drains, 1, "exactly one shutdown drain survives repeated game disposal")
	var game := _spawn_game()
	var audio := _arm(game)
	var parent := audio.get_parent()
	_assert_true(audio.play_cue("alarm"), "play before removal")
	var start := Time.get_ticks_usec()
	parent.remove_child(audio)
	var elapsed := Time.get_ticks_usec() - start
	_assert_true(elapsed < 50000, "ordinary removal took %d us" % elapsed)
	_assert_true(audio._streams.is_empty() and audio.voices[1].stream == null and not audio.voices[1].playing, "removal releases playback")
	parent.add_child(audio)
	_assert_true(audio.play_cue("win"), "play before reparent")
	var target := Node.new()
	game.add_child(target)
	start = Time.get_ticks_usec()
	audio.reparent(target)
	elapsed = Time.get_ticks_usec() - start
	_assert_true(elapsed < 50000, "reparent took %d us" % elapsed)
	_assert_true(audio._streams.is_empty() and audio.voices[2].stream == null, "reparent releases playback")
	_dispose(game)


func _remove_dir() -> void:
	var folder := ProjectSettings.globalize_path(_dir)
	for name: String in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)


func _path(stem: String, ext := "json") -> String:
	_serial += 1
	return "%s/%s_%d.%s" % [_dir, stem, _serial, ext]


# Switching to the test clock forgets voice deadlines and cooldowns measured on the real clock.
func _arm(game: VaultGame) -> VaultAudio:
	var audio := game.vault_audio
	audio.stop_all()
	audio._last_played.clear()
	audio.log_cues = true
	audio.cue_log.clear()
	audio.clock = func() -> int: return _now
	return audio


# Every game of this suite (inherited fixtures included) gets private audio and idle-start prefs
# before add_child(); only the isolation case keeps the default audio path.
func _spawn_game() -> VaultGame:
	var prefs := _path("prefs", "cfg")
	return _spawn_with(prefs, prefs)


func _spawn_with(audio_path: String, idle_path: String, records := "", best := "") -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	PrivateSave.apply(game)
	game.audio_prefs_path = audio_path
	game.idle_start_prefs_path = idle_path
	if records != "":
		game.records_path = records
		game.best_path = best
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	return game


func _cues(game: VaultGame) -> Array[String]:
	var out: Array[String] = []
	for entry: Dictionary in game.vault_audio.cue_log:
		out.append(String(entry.cue))
	return out


func _tick(ms := 1000) -> void:
	_now += ms


func _key_m(echo := false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_M
	event.pressed = true
	event.echo = echo
	return event


func _kill_all(game: VaultGame) -> void:
	for resident: VaultResident in game.residents:
		resident.alive = false
	game._finish_loss()


func _attach_records(game: VaultGame) -> WingRecords:
	var path := _path("charter_records")
	var store := WingRecords.new()
	store.path = path
	game.records_path = path
	game._wing_records = store
	return store


func _seeded_win() -> VaultGame:
	var game := _spawn_game()
	game.set_process(false)
	_attach_records(game)
	game.new_game(false, WING, 7)
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 100.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 100.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	_calm(game)
	game.step_simulation(1.0)
	_assert_true(game.ended and game.outcome == "win", "fixture: seeded seal win")
	return game


func _ranked(done: int) -> VaultGame:
	var game := _seeded_win()
	_assert_true(game.start_keep_running(), "fixture: KEEP RUNNING starts")
	game.user_paused = true
	game.reclaim_active = true
	return _prime(done, 0, 0, 0, _annex_open(game))


func _test_signal_mapping() -> void:
	# Real breach warning and real seal win, observed from the first frame of the shift.
	var game := _spawn_game()
	game.set_process(false)
	_arm(game)
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	_assert_equal(_cues(game), ["alarm"], "breach warning_started plays alarm once")
	_tick()
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	game.step_simulation(1.0)
	_assert_true(game.ended and game.outcome == "win", "fixture: real seal win")
	_assert_equal(_cues(game), ["alarm", "win"], "game_won plays win")
	_tick()
	game.milestone_claimed.emit("first_meal", 5)
	_assert_equal(_cues(game).back(), "milestone", "milestone_claimed plays milestone")
	_dispose(game)
	var lost := _spawn_game()
	lost.set_process(false)
	_arm(lost)
	lost.begin_shift()
	_kill_all(lost)
	_assert_equal(_cues(lost), ["loss"], "game_lost plays loss")
	_dispose(lost)
	# Contract cues come from _complete_contract's own charter_star bool, never from rank.
	var ranked := _ranked(12)
	ranked._record_progress()
	_arm(ranked)
	_tick()
	_finish_current(ranked)
	_assert_equal(ranked.contracts_done, 13, "fixture: contract 13 done")
	_assert_true(ranked.status_message.ends_with(" · CHARTER STAR"), "fixture: the first rank-13 raise earns a star")
	_assert_equal(_cues(ranked), ["contract_charter"], "a starred completion plays the charter variant")
	ranked.contracts_done = 12
	_tick()
	_finish_current(ranked)
	_assert_equal(ranked.contracts_done, 13, "fixture: rank 13 again")
	_assert_false(ranked.status_message.ends_with(" · CHARTER STAR"), "fixture: no new star at rank 13 again")
	_assert_equal(_cues(ranked), ["contract_charter", "contract"], "rank 13 without a star plays the plain contract cue")
	_dispose(ranked)


func _test_placement() -> void:
	var game := _spawn_game()
	game.set_process(false)
	game.begin_shift()
	_arm(game)
	_assert_false(game.place_blueprint(VaultBuilding.Kind.BED, BreachSystem.HATCH_CELL), "fixture: the hatch refuses a blueprint")
	_assert_equal(_cues(game), [], "a failed player placement is silent")
	_tick()
	_assert_true(game._place_blueprint(VaultBuilding.Kind.LAMP, Vector2i(26, 13)), "fixture: the Cook's build path places")
	_assert_equal(_cues(game), [], "a Cook (_place_blueprint) placement is silent")
	_tick()
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, Vector2i(27, 12)), "fixture: a player bunk blueprint")
	_assert_equal(_cues(game), ["place"], "a successful player placement plays place")
	_assert_equal(game.vault_audio.cue_log.back().voice, VaultAudio.UI_VOICE, "place rides the UI voice")
	_dispose(game)


func _test_away_silent() -> void:
	var game := _running()
	game.set_process(false)
	var audio := _arm(game)
	_now = 5000
	_assert_true(game.start_away_catchup(4), "fixture: away replay begins")
	game._run_away_tick()
	game.milestone_claimed.emit("first_meal", 5)
	game.breach_system.warning_started.emit()
	game.game_won.emit(4)
	audio.contract_completed(true)
	audio.play_cue("click")
	game.player_orders.away_resume_button.button_down.emit()
	_kill_all(game)
	_assert_true(game.ended and game.outcome == "loss", "fixture: a terminal loss inside the replay")
	_assert_equal(audio.cue_log, [], "nothing logged while the replay runs")
	while game.away_active():
		game._run_away_tick()
	_assert_true(bool(game._away_report.rolled_back), "fixture: the replay rolled back")
	_assert_equal(audio.cue_log, [], "nothing logged through settlement and rollback")
	for index in VaultAudio.VOICE_COUNT:
		_assert_false(audio.is_voice_busy(index), "voice %d idle after the replay" % index)
	for frame in 3:
		await process_frame
	_assert_equal(audio.cue_log, [], "nothing queued plays on later frames")
	# The rejected cues touched no cooldown: the same cues at the same instant still play.
	_assert_true(audio.play_cue("milestone"), "milestone plays at once after the replay")
	_assert_true(audio.play_cue("contract_charter"), "the charter cue plays at once after the replay")
	_assert_true(game.player_orders.away_panel.visible, "fixture: WELCOME BACK is up")
	game.player_orders.away_resume_button.button_down.emit()
	_assert_equal(_cues(game), ["milestone", "contract_charter", "click"], "WELCOME BACK buttons still click")
	game._input(_key_m())
	_assert_true(audio.muted, "M mutes on WELCOME BACK")
	game._input(_key_m())
	_assert_false(audio.muted, "M unmutes on WELCOME BACK")
	_dispose(game)


func _test_loaded_outcome() -> void:
	var won := _won()
	won.set_process(false)
	_assert_true(won.ended and won.outcome == "win", "fixture: a won wing saved its outcome")
	var fresh := _spawn_game()
	fresh.set_process(false)
	_arm(fresh)
	_tick()
	_assert_true(fresh.load_game(won.save_path), "fixture: the won save loads")
	_assert_equal(fresh.outcome, "win", "fixture: the loaded wing shows its win")
	for frame in 2:
		await process_frame
	_assert_equal(_cues(fresh), [], "loading a saved outcome replays no terminal cue")
	_dispose(fresh)
	_dispose(won)


func _test_throttle() -> void:
	var game := _spawn_game()
	game.set_process(false)
	var audio := _arm(game)
	_now = 0
	_assert_true(audio.play_cue("click"), "the first cue at t=0 plays")
	_now = 79
	_assert_false(audio.play_cue("click"), "the same cue 79 ms later is dropped")
	_assert_true(audio.play_cue("place"), "another cue at 79 ms plays")
	_now = 80
	_assert_true(audio.play_cue("click"), "the same cue 80 ms after the first plays")
	_now = 159
	_assert_false(audio.play_cue("click"), "79 ms after the last play is dropped again")
	_now = 160
	_assert_true(audio.play_cue("click"), "80 ms after the last play plays again")
	_assert_equal(_cues(game), ["click", "place", "click", "click"], "only the played cues are logged")
	_dispose(game)


func _test_voice_priority() -> void:
	var game := _spawn_game()
	game.set_process(false)
	var audio := _arm(game)
	_now = 10_000
	audio.play_cue("alarm")
	_tick(10)
	audio.play_cue("win")
	for press in 3:
		_tick(85)
		audio.play_cue("click")
	_assert_equal([audio.voice_cue(1), audio.voice_cue(2)], ["alarm", "win"], "clicks never cut the alarm or the win")
	var voices := []
	for entry: Dictionary in audio.cue_log:
		voices.append([entry.cue, entry.voice])
	_assert_equal(voices, [["alarm", 1], ["win", 2], ["click", 0], ["click", 0], ["click", 0]], "clicks ride voice 0, events voices 1-3")
	_tick(5)
	audio.play_cue("loss")
	_assert_equal(audio.voice_cue(3), "loss", "loss takes the last free event voice")
	_tick(5)
	_assert_false(audio.play_cue("milestone"), "a milestone cannot cut alarm, win or loss")
	_assert_false(audio.play_cue("contract"), "a contract cannot cut alarm, win or loss")
	_assert_equal([audio.voice_cue(1), audio.voice_cue(2), audio.voice_cue(3)], ["alarm", "win", "loss"], "the high cues keep their voices")
	audio.stop_all()
	_tick(1000)
	audio.play_cue("milestone")
	_tick(5)
	audio.play_cue("contract")
	_tick(5)
	audio.play_cue("alarm")
	_tick(5)
	_assert_true(audio.play_cue("win"), "a win steals a lower voice when all are busy")
	var held := [audio.voice_cue(1), audio.voice_cue(2), audio.voice_cue(3)]
	_assert_true("alarm" in held and "win" in held and "milestone" not in held, "the win replaced the oldest low cue, never the alarm")
	_tick(5)
	_assert_true(audio.play_cue("click"), "a click with every event voice busy still plays")
	_assert_equal(audio.cue_log.back().voice, VaultAudio.UI_VOICE, "on voice 0")
	_assert_true("alarm" in [audio.voice_cue(1), audio.voice_cue(2), audio.voice_cue(3)], "the alarm is still sounding")
	_dispose(game)


func _prefs_game(path: String, idle_path: String) -> VaultGame:
	var game := _spawn_with(path, idle_path)
	game.set_process(false)
	return game


func _test_mute_and_prefs() -> void:
	var prefs := _path("prefs", "cfg")
	var seed_file := ConfigFile.new()
	seed_file.set_value(VaultGame.IDLE_START_PREFS_SECTION, "dismissed", true)
	_assert_equal(seed_file.save(prefs), OK, "fixture: an idle-start pref already in the file")
	var game := _prefs_game(prefs, prefs)
	var audio := _arm(game)
	var button := game.player_orders.sound_button
	_assert_false(audio.muted, "an empty audio section starts with sound on")
	_assert_equal(button.text, "SOUND ON", "the MENU button reads SOUND ON")
	_assert_equal(button.tooltip_text, "Toggle sound [M]", "the button tooltip names M")
	_assert_true(button.custom_minimum_size.x >= 72.0 and button.get_combined_minimum_size().x <= 96.0, "the button is 72-96 px wide (%.1f)" % button.get_combined_minimum_size().x)
	_assert_true(button.get_parent() == game.player_orders.architect_category_rows["menu"] and button.get_index() == 3, "SOUND is the MENU row's 4th button, after HELP")
	_assert_true(game.player_orders.is_briefing_open(), "fixture: the opening briefing is up")
	_now = 1000
	audio.play_cue("alarm")
	_tick(10)
	audio.play_cue("click")
	_assert_true(audio.is_voice_busy(1) and audio.is_voice_busy(0), "fixture: two voices sounding")
	game._input(_key_m(true))
	_assert_false(audio.muted, "an echo M (held key) does nothing")
	game._input(_key_m())
	_assert_true(audio.muted, "M mutes on the opening briefing")
	_assert_equal(button.text, "SOUND OFF", "the label follows M")
	_assert_true(button.get_combined_minimum_size().x <= 96.0, "SOUND OFF fits 96 px (%.1f)" % button.get_combined_minimum_size().x)
	for index in VaultAudio.VOICE_COUNT:
		_assert_false(audio.is_voice_busy(index) or audio.voices[index].playing, "mute stops voice %d at once" % index)
	var cfg := ConfigFile.new()
	_assert_equal(cfg.load(prefs), OK, "the prefs file is readable")
	_assert_equal([cfg.get_value("audio", "muted", null), cfg.get_value(VaultGame.IDLE_START_PREFS_SECTION, "dismissed", null)], [true, true], "[audio] muted saved, idle-start kept")
	var release := _key_m()
	release.pressed = false
	var ignored := [release, _key_m(true)]
	for mask in range(1, 16):
		var event := _key_m()
		event.ctrl_pressed = bool(mask & 1)
		event.alt_pressed = bool(mask & 2)
		event.shift_pressed = bool(mask & 4)
		event.meta_pressed = bool(mask & 8)
		ignored.append(event)
	for event: InputEventKey in ignored:
		game._input(event)
		var saved := ConfigFile.new()
		_assert_equal(saved.load(prefs), OK, "read prefs after %s" % event)
		_assert_equal([audio.muted, button.text, saved.get_value("audio", "muted", null)], [true, "SOUND OFF", true], "release, modified or echo M leaves mute unchanged: %s" % event)
	_tick(100)
	_assert_false(audio.play_cue("win"), "a muted cue does not play")
	_assert_equal(audio.cue_log.back(), {"cue": "win", "voice": -1, "muted": true}, "a muted cue is logged muted")
	_assert_false(audio.is_voice_busy(1) or audio.is_voice_busy(2) or audio.is_voice_busy(3), "no voice took the muted win")
	button.button_down.emit()
	button.pressed.emit()
	_assert_false(audio.muted, "the MENU button unmutes")
	_assert_equal(button.text, "SOUND ON", "the label follows the button")
	cfg = ConfigFile.new()
	cfg.load(prefs)
	_assert_equal([cfg.get_value("audio", "muted", null), cfg.get_value(VaultGame.IDLE_START_PREFS_SECTION, "dismissed", null)], [false, true], "unmute saved, idle-start still kept")
	game.player_orders.show_breach_warning(true)
	game._input(_key_m())
	_assert_true(audio.muted, "M mutes over the breach modal")
	game.player_orders.show_breach_warning(false)
	_dispose(game)
	var again := _prefs_game(prefs, prefs)
	_assert_true(again.vault_audio.muted, "a reload starts muted")
	_assert_equal(again.player_orders.sound_button.text, "SOUND OFF", "a reload shows SOUND OFF")
	_assert_true(again.idle_start_dismissed(), "the idle-start dismissal survived every audio write")
	_dispose(again)
	# Scripted loop on the default path: in memory only, the real profile is never touched.
	var real := ProjectSettings.globalize_path(VaultAudio.DEFAULT_PREFS_PATH)
	var before := [FileAccess.file_exists(real), FileAccess.get_file_as_string(real) if FileAccess.file_exists(real) else "", FileAccess.get_modified_time(real) if FileAccess.file_exists(real) else 0]
	var plain := _spawn_with(VaultAudio.DEFAULT_PREFS_PATH, _path("idle", "cfg"))
	plain.set_process(false)
	_assert_equal(plain.audio_prefs_path, VaultAudio.DEFAULT_PREFS_PATH, "fixture: default path")
	plain._input(_key_m())
	_assert_true(plain.vault_audio.muted, "M still mutes in memory")
	var after := [FileAccess.file_exists(real), FileAccess.get_file_as_string(real) if FileAccess.file_exists(real) else "", FileAccess.get_modified_time(real) if FileAccess.file_exists(real) else 0]
	_assert_equal(after, before, "no real-profile write under a scripted loop")
	_dispose(plain)
	var plain2 := _spawn_with(VaultAudio.DEFAULT_PREFS_PATH, _path("idle", "cfg"))
	_assert_false(plain2.vault_audio.muted, "a scripted default-path game keeps nothing between games")
	_dispose(plain2)


func _samples(stream: AudioStreamWAV) -> PackedInt32Array:
	var out := PackedInt32Array()
	var data := stream.data
	out.resize(data.size() / 2)
	for index in out.size():
		out[index] = data.decode_s16(index * 2)
	return out


func _test_synthesis() -> void:
	var expected := {"click": [0.20, 0.031], "place": [0.35, 0.091], "milestone": [0.40, 0.36], "contract": [0.45, 0.47], "contract_charter": [0.45, 0.56], "alarm": [0.40, 0.49], "win": [0.45, 0.90], "loss": [0.40, 0.80]}
	_assert_equal(VaultAudio.cue_names().size(), 8, "seven cues plus the charter variant")
	var first := VaultAudio.new()
	var second := VaultAudio.new()
	for cue: String in expected:
		var a := first.cue_stream(cue)
		_assert_true(first.cue_stream(cue) == a, "%s is cached after the first build" % cue)
		var b := second.cue_stream(cue)
		_assert_true(a.data == b.data, "%s: same bytes twice" % cue)
		_assert_equal([a.format, a.mix_rate, a.stereo], [AudioStreamWAV.FORMAT_16_BITS, 22050, false], "%s: 16-bit mono 22050 Hz" % cue)
		var samples := _samples(a)
		var peak := 0
		for value: int in samples:
			peak = maxi(peak, absi(value))
		var peak_fs := float(peak) / 32767.0
		_assert_true(peak_fs <= 0.45, "%s: peak %.4f <= 0.45" % [cue, peak_fs])
		_assert_approximately(peak_fs, float(expected[cue][0]), 0.002, "%s: peak matches its preset" % cue)
		_assert_true(peak < 32767, "%s: no sample at the int16 limits" % cue)
		_assert_true(samples[0] == 0 and samples[samples.size() - 1] == 0, "%s: starts and ends on 0" % cue)
		var onset := 0
		for index in roundi(0.002 * 22050):
			onset = maxi(onset, absi(samples[index]))
		_assert_true(onset <= peak * 0.6, "%s: >= 2 ms attack (first 2 ms below 60%% of peak)" % cue)
		var seconds := float(samples.size()) / 22050.0
		_assert_true(seconds <= float(expected[cue][1]), "%s: %.3f s within %.3f s" % [cue, seconds, float(expected[cue][1])])
	first.free()
	second.free()


func _test_rng_untouched() -> void:
	seed(4242)
	var control := randi()
	seed(4242)
	for cue: String in VaultAudio.cue_names():
		VaultAudio.build_stream(cue)
	var game := _spawn_game()
	game.set_process(false)
	_arm(game)
	game.vault_audio.play_cue("win")
	_assert_equal(randi(), control, "building and playing every cue never touches the global RNG")
	_dispose(game)


func _clicks(game: VaultGame) -> int:
	return _cues(game).count("click")


func _vault_connections(button: BaseButton, audio: VaultAudio) -> int:
	var count := 0
	for connection: Dictionary in button.button_down.get_connections():
		if (connection.callable as Callable).get_object() == audio:
			count += 1
	return count


func _test_clicks() -> void:
	var game := _spawn_game()
	game.set_process(false)
	var audio := _arm(game)
	var late := Button.new()
	game.player_orders.add_child(late)
	_tick()
	late.button_down.emit()
	_assert_equal(_clicks(game), 1, "a late-created button clicks once")
	game.player_orders.remove_child(late)
	game.player_orders.add_child(late)
	_assert_equal(_vault_connections(late, audio), 1, "re-entering the tree connects no second time")
	_tick()
	late.button_down.emit()
	_assert_equal(_clicks(game), 2, "and still clicks exactly once per press")
	late.disabled = true
	_tick()
	late.button_down.emit()
	_assert_equal(_clicks(game), 2, "a disabled button does not click")
	var outside := Button.new()
	root.add_child(outside)
	_tick()
	outside.button_down.emit()
	_assert_equal(_clicks(game), 2, "a button outside this game is not hooked")
	outside.free()
	_assert_equal(_vault_connections(game.player_orders.help_button, audio), 1, "a built MENU button has one hook")
	_dispose(game)
	# Ledger SELECT after paging: rows rebind pressed, button_down keeps one click.
	var wings := {}
	for index in 17:
		wings["07-%04X" % (index + 1)] = {"ever_won": false, "best_stars": null, "best_day": 100 + index, "annex": false, "best_rank": 0}
	var records := _path("records")
	var file := FileAccess.open(records, FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": WingRecords.VERSION, "wings": wings}))
	file.close()
	var prefs := _path("prefs", "cfg")
	var launch := _spawn_with(prefs, prefs, records, _path("best"))
	launch.set_process(false)
	var ledger_audio := _arm(launch)
	var orders := launch.player_orders
	orders.show_wing_ledger(true)
	_assert_true(orders.is_wing_ledger_open(), "fixture: the ledger is open")
	orders.step_ledger_page(1)
	orders.step_ledger_page(1)
	orders.step_ledger_page(-1)
	var select := orders.wing_ledger_rows[0].button as Button
	_assert_equal(_vault_connections(select, ledger_audio), 1, "SELECT keeps exactly one click hook after paging")
	_tick()
	select.button_down.emit()
	_assert_equal(_clicks(launch), 1, "ledger SELECT after paging clicks exactly once")
	_dispose(launch)
