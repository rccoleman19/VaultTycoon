extends "res://tests/reclaimer_base.gd"

# WING LEDGER: opening SELECT, view-only HELP, filtering and the away-replay terminal-loss guard.
# Every fixture file is owned by this suite and removed at the end.

const WING := 0x0777
const KR := VaultGame.KEEP_RUNNING_KEY

var _dir := ""
var _serial := 0


class CountingRecords extends WingRecords:
	var reads := 0
	var attempts := 0

	func read() -> Dictionary:
		reads += 1
		return super.read()

	func _write(document: Dictionary, status: int) -> bool:
		attempts += 1
		return super._write(document, status)


class CountingBest extends WingBest:
	var reads := 0
	var attempts := 0

	func read() -> Dictionary:
		reads += 1
		return super.read()

	func _write(document: Dictionary, status: int) -> bool:
		attempts += 1
		return super._write(document, status)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_dir = "user://test_wing_ledger_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_dir))
	await _run_frame_case("wing_ledger_visibility_and_gate", _test_visibility_and_gate)
	await _run_frame_case("wing_ledger_help_records", _test_help_records)
	await _run_frame_case("wing_ledger_help_contexts", _test_help_contexts)
	await _run_frame_case("wing_ledger_help_non_death_outcome", _test_help_non_death_outcome)
	await _run_frame_case("wing_ledger_help_resume", _test_help_resume)
	await _run_frame_case("wing_ledger_help_read_only", _test_help_read_only)
	await _run_frame_case("wing_ledger_unstarred", _test_unstarred)
	await _run_frame_case("wing_ledger_empty_filter", _test_empty_filter)
	await _run_frame_case("wing_ledger_rows_sort_and_marks", _test_rows_sort_and_marks)
	await _run_frame_case("wing_ledger_paging", _test_paging)
	await _run_frame_case("wing_ledger_single_read_and_no_writes", _test_single_read_and_no_writes)
	await _run_frame_case("wing_ledger_select", _test_select)
	await _run_frame_case("wing_ledger_focus_esc_and_fit", _test_focus_esc_and_fit)
	await _run_frame_case("wing_ledger_terminal_away_loss_publishes_nothing", _test_terminal_away_loss)
	_remove_dir()
	_finish_suite("WING LEDGER")


func _remove_dir() -> void:
	var folder := ProjectSettings.globalize_path(_dir)
	for name: String in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)


func _path(stem: String) -> String:
	_serial += 1
	return "%s/%s_%d.json" % [_dir, stem, _serial]


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _bytes(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "<missing>"


func _entry(won: bool, stars: Variant, day: int, annex := false, rank := 0) -> Dictionary:
	return {"ever_won": won, "best_stars": stars, "best_day": day, "annex": annex, "best_rank": rank}


func _records(wings: Dictionary, version := WingRecords.VERSION) -> String:
	var path := _path("records")
	# Keys keep the fixture's insertion order (no sort_keys), so a tie the comparator must break by key
	# is not already in key order on disk.
	_write(path, JSON.stringify({"version": version, "wings": wings}, "", false))
	return path


func _best_doc(wings: Dictionary) -> String:
	return JSON.stringify({"version": WingBest.VERSION, "wings": wings})


func _run_entry(won: bool, day: int, elapsed: float, alive: int) -> Dictionary:
	var names: Array[String] = []
	for index in alive:
		names.append("R%d" % index)
	return {"won": won, "day": day, "elapsed": elapsed, "survivors": names}


# A real boot: paths and counting stores set before _ready, so the seed-0 LAUNCH briefing reads them.
func _launch(records := "", best := "", save := "", checkpoint := "") -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	PrivateSave.apply(game)
	if save != "":
		game.save_path = save
	if checkpoint != "":
		game.checkpoint_path = checkpoint
	game.records_path = records
	game.best_path = best
	var store := CountingRecords.new()
	game._wing_records = store
	var best_store := CountingBest.new()
	game._wing_best = best_store
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	game.set_process(false)
	return game


func _counts(game: VaultGame) -> Array:
	return [(game._wing_records as CountingRecords).reads, (game._wing_best as CountingBest).reads]


func _attempts(game: VaultGame) -> Array:
	return [(game._wing_records as CountingRecords).attempts, (game._wing_best as CountingBest).attempts]


func _reset(game: VaultGame) -> void:
	for store: Variant in [game._wing_records, game._wing_best]:
		store.reads = 0
		store.attempts = 0


func _wings_shown(game: VaultGame) -> bool:
	return game.player_orders.briefing_wings_button.is_visible_in_tree()


# An in-progress save and its checkpoint, written by a real shift on seed 0.
func _save_fixture() -> Array[String]:
	var save := _path("save")
	var checkpoint := _path("checkpoint")
	var game := _launch("", "", save, checkpoint)
	game.begin_shift()
	game.step_simulation(5.0)
	_assert_true(game.save_game(false), "fixture: the in-progress save is written")
	_dispose(game)
	return [save, checkpoint]


func _row_texts(game: VaultGame) -> Array[String]:
	var texts: Array[String] = []
	for slot: Dictionary in game.player_orders.wing_ledger_rows:
		if (slot.row as Control).visible:
			texts.append((slot.label as Label).text)
	return texts


func _row_for(game: VaultGame, key: String) -> Dictionary:
	for slot: Dictionary in game.player_orders.wing_ledger_rows:
		if (slot.row as Control).visible and (slot.label as Label).text.begins_with(key + " "):
			return slot
	return {}


func _key(game: VaultGame, keycode: Key, shift := false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.shift_pressed = shift
		event.pressed = pressed
		game.get_viewport().push_input(event)


func _focus(game: VaultGame) -> Control:
	return game.get_viewport().gui_get_focus_owner()


func _keys(game: VaultGame) -> Array[String]:
	var keys: Array[String] = []
	for entry: Dictionary in game.player_orders.ledger_entries():
		keys.append(String(entry.key))
	return keys


func _test_visibility_and_gate() -> void:
	var wings := {"07-0777": _entry(true, 2, 7), "06-0123": _entry(false, null, 3)}
	var records := _records(wings)
	var game := _launch(records)
	await _layout()
	var orders := game.player_orders
	_assert_equal([game.wing_seed, game.records_enabled(), game.ledger_enabled()], [0, false, true], "real LAUNCH boots seed 0: records_enabled() says no, ledger_enabled() says yes")
	_assert_true(_wings_shown(game), "seed-0 LAUNCH with records shows WINGS ▸")
	_assert_equal(orders.briefing_wings_button.text, "WINGS ▸", "the full label fits the first-launch row")
	game.begin_shift()
	_assert_false(_wings_shown(game), "mid-run: the briefing and WINGS ▸ are gone")
	orders.open_help()
	_assert_true(orders.briefing_overlay.visible and not orders._briefing_is_opening, "fixture: HELP is up")
	_assert_true(_wings_shown(game), "HELP shows WINGS ▸ with usable records")
	orders.show_wing_ledger(true)
	_assert_true(orders.is_wing_ledger_open() and orders.is_help_open(), "the ledger opens over HELP")
	orders.show_briefing(false)
	game.new_game(false, WING, 7)
	game.begin_shift()
	game._finish_loss()
	await _layout()
	_assert_true(orders.outcome_panel.visible, "fixture: the outcome screen")
	_assert_false(_wings_shown(game), "the outcome screen has no WINGS ▸")
	orders.replay_wing()
	_assert_equal(orders._opening_context, PlayerOrders.Opening.REPLAY, "fixture: REPLAY opening")
	_assert_true(_wings_shown(game) and not orders.briefing_load_button.visible, "REPLAY shows WINGS ▸ and keeps LOAD hidden")
	game.begin_shift()
	game._finish_loss()
	game.new_wing()
	_assert_equal(orders._opening_context, PlayerOrders.Opening.NEW_WING, "fixture: NEW WING opening")
	_assert_true(_wings_shown(game), "NEW WING shows WINGS ▸")
	_dispose(game)
	# Away: even a briefing forced up during the replay offers no WINGS ▸.
	game = _kr_vault()
	orders = game.player_orders
	_assert_true(game.start_away_catchup(4), "fixture: an away replay runs")
	orders.show_briefing(true, true)
	_assert_false(_wings_shown(game), "during away no WINGS ▸")
	orders.show_wing_ledger(true)
	_assert_false(orders.is_wing_ledger_open(), "during away the ledger cannot open")
	orders.show_briefing(false)
	while game.away_active():
		game._run_away_tick()
	_dispose(game)
	# Returning LAUNCH (CONTINUE on offer), collapsed and expanded.
	var saved := _save_fixture()
	game = _launch(records, "", saved[0], saved[1])
	await _layout()
	orders = game.player_orders
	_assert_true(orders.is_continue_offered() and orders.is_briefing_collapsed(), "fixture: returning card with CONTINUE")
	_assert_true(_wings_shown(game), "returning LAUNCH shows WINGS ▸ (collapsed)")
	orders.toggle_briefing_expanded()
	_assert_true(_wings_shown(game), "returning LAUNCH shows WINGS ▸ (expanded)")
	_dispose(game)
	# Records off, MISSING, CORRUPT, UNSUPPORTED primary with a valid backup: hidden.
	var off := _launch("")
	_assert_false(off.ledger_enabled() or _wings_shown(off), "records off (scripted run, no records path): hidden")
	_dispose(off)
	var missing := _launch(_path("missing"))
	_assert_false(_wings_shown(missing), "MISSING: hidden")
	_dispose(missing)
	var corrupt := _path("corrupt")
	_write(corrupt, "{not json")
	var bad := _launch(corrupt)
	_assert_false(_wings_shown(bad), "CORRUPT: hidden")
	_dispose(bad)
	var unsupported := _path("unsupported")
	_write(unsupported, JSON.stringify({"version": WingRecords.VERSION + 1, "wings": {}}))
	_write(unsupported + ".bak", JSON.stringify({"version": WingRecords.VERSION, "wings": wings}))
	var future := _launch(unsupported)
	_assert_equal(int(future.wing_records().read().status), WingRecords.Status.UNSUPPORTED, "fixture: UNSUPPORTED primary")
	_assert_false(_wings_shown(future), "UNSUPPORTED primary never falls back to its valid backup")
	_dispose(future)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(unsupported + ".bak"))
	var recovered := _path("recovered")
	_write(recovered, "{damaged")
	_write(recovered + ".bak", JSON.stringify({"version": WingRecords.VERSION, "wings": wings}))
	var backup := _launch(recovered)
	_assert_equal(int(backup.wing_records().read().status), WingRecords.Status.RECOVERED, "fixture: RECOVERED")
	_assert_true(_wings_shown(backup), "RECOVERED shows WINGS ▸")
	backup.player_orders.show_wing_ledger(true)
	_assert_equal(_row_texts(backup).size(), 2, "RECOVERED lists the backup's wings")
	_dispose(backup)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(recovered + ".bak"))
	# An injected root-level records path never reads the real wing_best.json.
	var root_path := "user://test_wing_ledger_root_%d.json" % OS.get_process_id()
	_write(root_path, JSON.stringify({"version": WingRecords.VERSION, "wings": wings}))
	var rooted := _launch(root_path)
	_assert_true(_wings_shown(rooted), "root-level records still show WINGS ▸")
	_assert_false(rooted.ledger_best_enabled(), "root-level records path: no best")
	rooted.player_orders.show_wing_ledger(true)
	_assert_equal(_counts(rooted)[1], 0, "the real wing_best.json is never read")
	_assert_false(_row_texts(rooted)[0].contains("WIN"), "and no row shows a best")
	_dispose(rooted)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(root_path))


func _test_help_records() -> void:
	var valid := _records(_many(2, 1))
	var invalid := _path("invalid")
	_write(invalid, "{bad")
	var recovered := _path("recovered")
	_write(recovered, "{bad")
	_write(recovered + ".bak", _bytes(valid))
	var future := _records(_many(1), WingRecords.VERSION + 1)
	_write(future + ".bak", _bytes(valid))
	for path: String in ["", _path("missing"), invalid, future, _records({}), recovered, valid]:
		var game := _launch(path)
		game.begin_shift()
		var orders := game.player_orders
		orders.open_help()
		var usable := path in [valid, recovered]
		_assert_equal(_wings_shown(game), usable, "HELP gates WINGS ▸ on usable records at '%s'" % path)
		_assert_equal(orders.briefing_wings_button in orders._briefing_focus_controls(false), usable, "only usable records add WINGS ▸ to HELP focus")
		orders.show_wing_ledger(true)
		_assert_equal(orders.is_wing_ledger_open(), usable, "direct open respects the same gate at '%s'" % path)
		if usable:
			_assert_equal(_row_texts(game).size(), 2, "only recorded wings appear, even on seed 0")
			_assert_false(" ".join(_row_texts(game)).contains("ON DECK"), "no invented current wing")
		_dispose(game)
	var isolated := _launch(valid, WingBest.DEFAULT_PATH)
	isolated.begin_shift()
	_reset(isolated)
	isolated.player_orders.open_help()
	isolated.player_orders.show_wing_ledger(true)
	_assert_equal(_counts(isolated), [2, 0], "HELP and ledger each read once, leaving the default Best alone")
	isolated._process(1.0)
	isolated._process(1.0)
	_assert_equal(_counts(isolated), [2, 0], "modal frames do not read either store")
	_dispose(isolated)


func _assert_help_blocked(game: VaultGame, context: String) -> void:
	var orders := game.player_orders
	# Exercise the ledger's own guard even if HELP itself would refuse to open.
	orders.show_briefing(true, false)
	_assert_false(_wings_shown(game), "%s hides WINGS ▸" % context)
	orders.show_wing_ledger(true)
	_assert_false(orders.is_wing_ledger_open(), "%s blocks a forced open" % context)
	orders.show_briefing(false)


func _test_help_contexts() -> void:
	var game := _launch(_records(_many(1)))
	_assert_true(game.tutorial_open and _wings_shown(game), "tutorial still permits the opening ledger")
	_assert_help_blocked(game, "tutorial HELP")
	game.begin_shift()
	game.breach_system.advance(0.0, game.breach_system.warning_at)
	_assert_true(game.breach_system.phase == BreachSystem.Phase.WARNING and not game.breach_system.warning_acknowledged, "fixture: breach warning")
	_assert_help_blocked(game, "unacknowledged warning")
	game.acknowledge_breach_warning(false)
	game.player_orders.open_help()
	_assert_true(_wings_shown(game), "acknowledging the warning restores access")
	game.player_orders.show_briefing(false)
	game._finish_death()
	_assert_help_blocked(game, "death recap")
	game._finish_loss()
	_assert_help_blocked(game, "ended loss")
	_dispose(game)
	game = _kr_vault()
	var orders := game.player_orders
	orders.open_help()
	_assert_true(_wings_shown(game), "Keep Running offers WINGS ▸")
	orders.show_wing_ledger(true)
	_assert_true(orders.is_wing_ledger_open(), "Keep Running opens the ledger")
	_key(game, KEY_M)
	_assert_true(game.vault_audio.muted and orders.is_wing_ledger_open(), "M still mutes over the HELP ledger")
	orders.show_briefing(false)
	_assert_true(game.start_away_catchup(4), "fixture: replay started")
	_assert_help_blocked(game, "away replay")
	while game.away_active():
		game._run_away_tick()
	_assert_true(orders.is_away_card_open() and orders.is_briefing_open(), "fixture: finished WELCOME BACK card")
	_assert_help_blocked(game, "WELCOME BACK")
	_dispose(game)


func _test_help_non_death_outcome() -> void:
	var game := _launch()
	game.begin_shift()
	game.outcome = "other"
	game.player_orders.open_help()
	_assert_true(not game.ended and game.player_orders.is_help_open(), "a live non-death outcome still permits HELP")
	_dispose(game)


func _test_help_resume() -> void:
	var game := _kr_vault()
	var orders := game.player_orders
	orders.open_help()
	orders.show_wing_ledger(true)
	_assert_true(orders.is_help_open() and orders.is_wing_ledger_open(), "fixture: ledger over Keep Running HELP")
	_assert_true(game.start_away_catchup(4), "fixture: replay starts with the ledger open")
	_assert_false(orders.is_wing_ledger_open(), "replay immediately closes the HELP ledger")
	_assert_false(_wings_shown(game), "replay hides WINGS ▸ on existing HELP")
	while game.away_active():
		game._run_away_tick()
	_assert_true(orders.is_away_card_open() and orders.away_resume_button.has_focus(), "WELCOME BACK owns focus")
	_assert_false(orders.is_wing_ledger_open() or _wings_shown(game), "WELCOME BACK keeps the ledger and WINGS ▸ hidden")
	orders.away_stay_button.pressed.emit()
	_assert_true(_wings_shown(game), "returning to HELP restores WINGS ▸")
	_dispose(game)


func _assert_view_only(orders: PlayerOrders) -> void:
	_assert_equal(orders.wing_ledger_hint.text, "View only during a shift. Choose a wing at the opening briefing.", "view-only hint")
	for slot: Dictionary in orders.wing_ledger_rows:
		var button := slot.button as Button
		_assert_true(not button.visible and button.disabled and button.pressed.get_connections().is_empty(), "%s has no visible, enabled or bound SELECT" % slot.row.name)


func _test_help_read_only() -> void:
	var records := _records({"07-0777": _entry(true, 2, 7), "06-0777": _entry(false, null, 3), "06-0123": _entry(false, null, 4)})
	var best := _path("best")
	_write(best, _best_doc({"07-0777": _run_entry(true, 7, 280.0, 3)}))
	var game := _launch(records, best)
	var orders := game.player_orders
	game.audio_prefs_path = _path("prefs")
	game.idle_start_prefs_path = game.audio_prefs_path
	_write(game.audio_prefs_path, "[audio]\nmuted=false\n")
	game.new_game(true, WING, 7)
	# Leave real SELECT callbacks on the reusable slots before entering HELP.
	orders.show_wing_ledger(true)
	orders.show_wing_ledger(false)
	game.begin_shift()
	game.set_speed(3)
	game._process(0.015)
	_assert_true(game.save_game(false), "fixture: live shift saved")
	var files := [records, best, game.save_path, game.checkpoint_path, game.audio_prefs_path]
	var before := _mtimes(files)
	_reset(game)
	for paused: bool in [false, true]:
		if paused:
			game.toggle_pause()
		var elapsed := game.day_cycle.elapsed_seconds
		var remainder := game._simulation_accumulator
		_assert_equal(game.is_simulation_paused(), paused, "fixture: paused = %s" % paused)
		orders.help_button.pressed.emit()
		await _layout()
		_assert_true(game.is_simulation_paused() and orders.is_help_open(), "HELP pauses the simulation")
		if not paused:
			_row_on_one_line(orders, "HELP")
			var row := orders.briefing_wings_button.get_parent() as HBoxContainer
			print("HELP footer: %.0f px required / %.0f px available" % [orders.briefing_button_row_width(), row.size.x])
		orders.briefing_wings_button.pressed.emit()
		await _layout()
		_assert_true(orders.is_help_open() and orders.is_wing_ledger_open(), "HELP stays underneath")
		_assert_view_only(orders)
		_assert_true(_row_for(game, "07-0777").label.text.contains("ON DECK"), "current shift is on deck")
		_assert_false(_row_for(game, "06-0777").label.text.contains("ON DECK"), "same seed on another level is not on deck")
		orders._select_ledger_wing("06-0123")
		_assert_equal([game.wing_seed, game.sublevel, game.tutorial_open, orders.is_wing_ledger_open()], [WING, 7, false, true], "forced SELECT cannot switch wings or restart")
		var toggle := orders.wing_ledger_filter_button
		var close := orders.wing_ledger_close_button
		_assert_equal(orders._briefing_focus_controls(false), [toggle, close], "only toggle and CLOSE take focus")
		toggle.grab_focus()
		_key(game, KEY_SPACE)
		_assert_equal(toggle.text, "UN-STARRED ONLY", "Space cannot activate the filter")
		for key: Key in [KEY_TAB, KEY_LEFT, KEY_UP, KEY_RIGHT, KEY_DOWN]:
			_key(game, key)
			_assert_equal(_focus(game), close, "navigation stays inside the ledger")
			_key(game, KEY_TAB, true)
			_assert_equal(_focus(game), toggle, "Shift+Tab returns to the toggle")
		_key(game, KEY_ENTER)
		_assert_equal([_focus(game), toggle.text, _row_texts(game).size()], [toggle, "BELOW ★★★", 2], "HELP filter keeps focus and hides the graded wing")
		_assert_view_only(orders)
		game._process(10.0)
		_assert_equal([game.is_simulation_paused(), game.user_paused, game.simulation_speed, game.day_cycle.elapsed_seconds, game._simulation_accumulator], [true, paused, 3, elapsed, remainder], "modal time never accumulates")
		close.pressed.emit()
		_assert_equal([orders.is_wing_ledger_open(), orders.is_help_open(), _focus(game)], [false, true, orders.briefing_wings_button], "CLOSE returns to WINGS ▸ on HELP")
		_key(game, KEY_ENTER)
		_assert_equal([toggle.text, _row_texts(game).size()], ["UN-STARRED ONLY", 3], "reopening HELP ledger resets to all")
		_key(game, KEY_ESCAPE)
		_assert_equal([orders.is_wing_ledger_open(), orders.is_help_open(), _focus(game), game.is_simulation_paused()], [false, true, orders.briefing_wings_button, true], "first Esc closes only the ledger")
		_key(game, KEY_ESCAPE)
		_assert_false(orders.is_briefing_open(), "second Esc closes HELP")
		_assert_equal([game.is_simulation_paused(), game.user_paused, game.simulation_speed, game.day_cycle.elapsed_seconds, game._simulation_accumulator], [paused, paused, 3, elapsed, remainder], "shift returns exactly as it was")
		game._process(0.03)
		_assert_approximately(game.day_cycle.elapsed_seconds, elapsed + (0.0 if paused else VaultGame.SIMULATION_TICK), 0.00001, "only the new frame advances the running shift")
		_assert_equal(_attempts(game), [0, 0], "HELP never attempts to write records or Best")
		_assert_variants_equal(before, _mtimes(files), "records, Best, save, checkpoint and prefs bytes and mtimes unchanged")
	game.new_game(true, WING, 7)
	orders.show_wing_ledger(true)
	_assert_equal(orders.wing_ledger_hint.text, PlayerOrders.LEDGER_SELECT_HINT, "opening restores the SELECT hint")
	var select := _row_for(game, "06-0123").button as Button
	_assert_true(select.is_visible_in_tree() and not select.disabled, "opening restores SELECT")
	select.pressed.emit()
	_assert_equal([game.wing_seed, game.sublevel, orders.is_wing_ledger_open()], [0x0123, 6, false], "opening SELECT still works after HELP")
	_dispose(game)


func _test_rows_sort_and_marks() -> void:
	var spd := DayCycle.SECONDS_PER_DAY
	var wings := {
		"07-0A00": _entry(true, 1, 9, false, 14),
		"07-0B00": _entry(true, 2, 9, true, 13),
		"07-0C00": _entry(true, 3, 9, false, 12),
		"06-0D00": _entry(true, 3, 5),
		"06-0E00": _entry(true, 3, 7, true),
		"07-0F00": _entry(true, null, 30),
		"07-0F01": _entry(true, 1, 2),
		"05-0100": _entry(false, null, 40),
		"07-0777": _entry(true, 2, 7),
		"06-0777": _entry(true, 2, 7),
	}
	var best := _path("best")
	_write(best, _best_doc({"07-0A00": _run_entry(true, 7, 7.0 * spd, 4), "05-0100": _run_entry(false, 40, 39.25 * spd, 2)}))
	var game := _launch(_records(wings), best)
	game.new_game(true, WING, 7)
	var orders := game.player_orders
	orders.show_wing_ledger(true)
	await _layout()
	_assert_variants_equal(_keys(game), ["07-0A00", "07-0B00", "07-0C00", "06-0E00", "06-0D00", "06-0777", "07-0777", "07-0F01", "07-0F00", "05-0100"], "rank, won, stars (no grade last), day, key: every key decides one pair")
	var rows := _row_texts(game)
	_assert_equal(rows[0], "07-0A00 · ★☆☆ · DAY 9 · RANK 14 · ★ CHARTER · WIN 4 alive", "rank 14: CHARTER, and the best from wing_best")
	_assert_equal(rows[1], "07-0B00 · ★★☆ · DAY 9 · RANK 13 · ★ CHARTER · ANNEX", "rank 13 is a CHARTER wing (>= 13); ANNEX; no best entry, no best segment")
	_assert_equal(rows[2], "07-0C00 · ★★★ · DAY 9 · RANK 12", "rank 12: no CHARTER")
	_assert_equal(rows[4], "06-0D00 · ★★★ · DAY 5", "RANK is omitted at 0")
	_assert_equal(rows[7], "07-0F01 · ★☆☆ · DAY 2", "one star reads one star")
	_assert_equal(_row_texts(game).size(), 8, "page one holds eight")
	orders.step_ledger_page(1)
	rows = _row_texts(game)
	_assert_equal(rows[0], "07-0F00 · — · DAY 30", "no grade reads — (null stays distinct from 1)")
	_assert_equal(rows[1], "05-0100 · — · DAY 40 · BEST 06:00", "a same-day loss shows the best clock without repeating the day")
	var loss := {"key": "05-0100", "record": wings["05-0100"]}
	var run: Dictionary = orders._ledger_snapshot.best[loss.key]
	run.day = 39
	_assert_equal(orders.ledger_row_text(loss, false), "05-0100 · — · DAY 40 · DAY 39 · 06:00", "different days keep both day numbers")
	run.day = 40
	run.won = true
	_assert_equal(orders.ledger_row_text(loss, false), "05-0100 · — · DAY 40 · WIN 2 alive", "a same-day win keeps the survivor count")
	run.won = false
	orders._ledger_snapshot.best_on = false
	_assert_equal(orders.ledger_row_text(loss, false), "05-0100 · — · DAY 40", "best display disabled")
	orders._ledger_snapshot.best_on = true
	_assert_equal(orders.ledger_row_text({"key": "07-0F00", "record": wings["07-0F00"]}, false), "07-0F00 · — · DAY 30", "missing best adds nothing")
	var wide := Label.new()
	wide.add_theme_font_size_override("font_size", 32)
	_assert_equal(orders._fitted_ledger_row_text(wide, loss, true), "05-0100 · — · DAY 40 · ON DECK", "overflow drops only the BEST segment")
	wide.free()
	orders.step_ledger_page(-1)
	var on_deck := _row_for(game, "07-0777")
	var same_seed := _row_for(game, "06-0777")
	_assert_true((on_deck.label as Label).text.ends_with(" · ON DECK") and (on_deck.button as Button).disabled, "seed AND sublevel on the briefing: ON DECK, SELECT disabled")
	_assert_false((same_seed.label as Label).text.contains("ON DECK") or (same_seed.button as Button).disabled, "same seed on another sublevel is not on deck")
	# Unlocked depth from the snapshot: the deepest win is on 06, so 05 is open and 04 is not.
	_assert_equal(PlayerOrders.ledger_unlocked_sublevel(orders._ledger_snapshot.wings), 5, "snapshot unlock: 06 won opens 05")
	_dispose(game)
	var deep := {"06-0001": _entry(true, 2, 7), "05-0002": _entry(false, null, 3), "04-0003": _entry(false, null, 3)}
	game = _launch(_records(deep))
	orders = game.player_orders
	orders.show_wing_ledger(true)
	var open_row := _row_for(game, "05-0002")
	var locked := _row_for(game, "04-0003")
	_assert_false((open_row.button as Button).disabled, "a row on the unlocked depth can be selected")
	_assert_true((locked.button as Button).disabled, "a row deeper than unlocked cannot")
	(locked.button as Button).pressed.emit()
	_assert_equal([game.wing_seed, orders.is_wing_ledger_open()], [0, true], "even a forced press on a locked row does nothing")
	_assert_equal(_row_texts(game)[0], "06-0001 · ★★☆ · DAY 7", "no wing_best file: no best segment")
	_dispose(game)
	# Legacy v1 and v2 sidecars read through the same rows (missing annex/rank read false/0).
	game = _launch(_records({"07-0042": {"ever_won": true, "best_stars": 3, "best_day": 7}}, WingRecords.LEGACY_VERSION))
	game.player_orders.show_wing_ledger(true)
	_assert_variants_equal(_row_texts(game), ["07-0042 · ★★★ · DAY 7"], "a v1 sidecar lists its wing")
	_dispose(game)
	game = _launch(_records({"05-0043": {"ever_won": true, "best_stars": null, "best_day": 31, "annex": true}}, WingRecords.LADDER_VERSION))
	game.player_orders.show_wing_ledger(true)
	_assert_variants_equal(_row_texts(game), ["05-0043 · — · DAY 31 · ANNEX"], "a v2 sidecar lists its wing with ANNEX and no RANK")
	_dispose(game)


func _many(count: int, won := 0) -> Dictionary:
	var wings := {}
	for index in count:
		wings["07-%04X" % (index + 1)] = _entry(index < won, 1 if index < won else null, 100 + index)
	return wings


func _test_unstarred() -> void:
	# Eight graded wins, one ungraded win and eight losses. Only the graded 06 win unlocks 05.
	var wings := _many(17, 8)
	wings.erase("07-0001")
	wings["06-0001"] = _entry(true, 3, 100, true, 13)
	wings["07-0002"] = _entry(true, 2, 101)
	wings["07-0009"] = _entry(true, null, 108, true)
	wings.erase("07-0011")
	wings["05-0011"] = _entry(false, null, 116)
	var game := _launch(_records(wings))
	var orders := game.player_orders
	orders.show_wing_ledger(true)
	await _layout()
	var toggle := orders.wing_ledger_filter_button
	var panel := orders.wing_ledger_panel.get_global_rect()
	_assert_true(Rect2(0, 0, 1280, 720).encloses(panel) and panel.encloses(toggle.get_global_rect()), "eight rows, pager and filter fit at 1280x720")
	var title := toggle.get_parent().get_node("WingLedgerTitle") as Label
	_assert_true(toggle.get_combined_minimum_size().y <= title.get_combined_minimum_size().y, "filter fits the existing title height")
	_assert_equal(toggle.button_down.get_connections().size(), 1, "filter gets one audio hook")
	_assert_true(toggle in orders._briefing_focus_controls(true), "opening focus ring includes the filter")
	_assert_equal(toggle.text, "UN-STARRED ONLY", "opening defaults to all")
	var totals := [orders.wing_ledger_header.text, orders.wing_ledger_footer.text]
	_reset(game)
	orders.step_ledger_page(1)
	_assert_equal(orders.wing_ledger_page_label.text, "PAGE 2/3", "all 17 wings span three pages")
	toggle.grab_focus()
	_key(game, KEY_ENTER)
	_assert_equal([_focus(game), toggle.text, orders.wing_ledger_pager.visible, orders.wing_ledger_page_label.text], [toggle, "BELOW ★★★", true, "PAGE 1/2"], "filter keeps focus and starts nine wings at page one")
	_assert_equal([orders.wing_ledger_header.text, orders.wing_ledger_footer.text], totals, "header and CHARTER still count graded wings")
	var keys := []
	for text: String in _row_texts(game):
		keys.append(text.left(7))
	_assert_equal(keys, ["07-0009", "05-0011", "07-0010", "07-000F", "07-000E", "07-000D", "07-000C", "07-000B"], "null win and losses keep sorted order, excluding grades 1, 2 and 3")
	_assert_false((_row_for(game, "05-0011").button as Button).disabled, "graded win still unlocks filtered 05 SELECT")
	orders.step_ledger_page(1)
	_assert_equal(orders.wing_ledger_page_label.text, "PAGE 2/2", "filtered pager uses nine entries")
	_assert_equal(_row_texts(game), ["07-000A · — · DAY 109"], "last ungraded wing appears once")
	_assert_true(orders.wing_ledger_next_button.disabled and not orders.wing_ledger_prev_button.disabled, "filtered last page enables only previous")
	orders.step_ledger_page(1)
	_assert_equal(orders.ledger_page(), 1, "filtered paging stops at page two")
	toggle.pressed.emit()
	toggle.pressed.emit()
	toggle.pressed.emit()
	_assert_equal([orders.wing_ledger_page_label.text, _focus(game), toggle.text], ["PAGE 1/3", toggle, "UN-STARRED ONLY"], "returning to all resets the page and keeps focus")
	toggle.pressed.emit()
	_assert_equal(_counts(game), [0, 0], "paging and filtering use the snapshot")
	orders.show_wing_ledger(false)
	orders.show_wing_ledger(true)
	_assert_equal([toggle.text, orders.wing_ledger_page_label.text], ["UN-STARRED ONLY", "PAGE 1/3"], "opening ledger also resets on reopen")
	_dispose(game)


func _test_empty_filter() -> void:
	var game := _launch(_records(_many(9, 9)))
	game.begin_shift()
	var orders := game.player_orders
	orders.open_help()
	orders.show_wing_ledger(true)
	var toggle := orders.wing_ledger_filter_button
	var close := orders.wing_ledger_close_button
	_assert_true(orders.wing_ledger_pager.visible, "fixture: all wings need a pager")
	toggle.pressed.emit()
	await _layout()
	_assert_true(orders.wing_ledger_empty.is_visible_in_tree(), "filtered empty message visible")
	_assert_equal(orders.wing_ledger_empty.text, "Every recorded wing has a grade.", "empty message")
	_assert_true(_row_texts(game).is_empty() and not orders.wing_ledger_pager.visible, "empty filter hides every row and the pager")
	orders.step_ledger_page(1)
	_assert_equal([orders.ledger_page(), orders.wing_ledger_page_label.text], [0, "PAGE 1/1"], "empty filter has no second page")
	_assert_equal(orders._wing_ledger_focus_controls(), [toggle, close], "only toggle and CLOSE remain")
	_assert_equal(_focus(game), toggle, "empty result retains focus")
	_key(game, KEY_TAB)
	_assert_equal(_focus(game), close, "Tab reaches CLOSE")
	_key(game, KEY_TAB)
	_assert_equal(_focus(game), toggle, "Tab wraps to the toggle")
	_key(game, KEY_ENTER)
	toggle.pressed.emit()
	toggle.pressed.emit()
	_assert_true(not orders.wing_ledger_empty.visible and orders.wing_ledger_pager.visible and _row_texts(game).size() == 8 and toggle.text == "UN-STARRED ONLY", "ALL WINGS restores rows and pager")
	_dispose(game)


func _test_paging() -> void:
	var empty := _launch(_records({}))
	_assert_false(_wings_shown(empty), "0 wings: no WINGS ▸")
	empty.player_orders.show_wing_ledger(true)
	_assert_false(empty.player_orders.is_wing_ledger_open(), "0 wings: nothing to open")
	_dispose(empty)
	for case: Array in [[1, 1], [8, 1], [9, 2], [16, 2], [17, 3]]:
		var count: int = case[0]
		var pages: int = case[1]
		var game := _launch(_records(_many(count, 2)))
		var orders := game.player_orders
		orders.show_wing_ledger(true)
		_assert_equal(orders.wing_ledger_header.text, "%d wings · %d won · deepest 06 · CHARTER ☆☆☆" % [count, mini(count, 2)], "%d wings: header counts" % count)
		_assert_equal(orders.wing_ledger_pager.visible, count > 8, "%d wings: pager only above 8" % count)
		_assert_equal(orders.wing_ledger_page_label.text, "PAGE 1/%d" % pages, "%d wings: %d page(s)" % [count, pages])
		var seen := 0
		var last_rows := 0
		for page in pages:
			if page > 0:
				orders.step_ledger_page(1)
			last_rows = _row_texts(game).size()
			seen += last_rows
			_assert_equal(orders.wing_ledger_page_label.text, "PAGE %d/%d" % [page + 1, pages], "%d wings: page %d label" % [count, page + 1])
		_assert_equal([seen, last_rows], [count, count - (pages - 1) * 8], "%d wings: every wing once, the last page holds the rest" % count)
		orders.step_ledger_page(1)
		_assert_equal(orders.ledger_page(), pages - 1, "%d wings: ▶ stops at the last page" % count)
		_dispose(game)
	# Page change rebinds every row: the first SELECT on page 2 picks page 2's first wing.
	var game := _launch(_records(_many(17)))
	var orders := game.player_orders
	orders.show_wing_ledger(true)
	orders.step_ledger_page(1)
	var expected: String = _keys(game)[8]
	for slot: Dictionary in orders.wing_ledger_rows:
		_assert_true((slot.button as Button).pressed.get_connections().size() <= 1, "one callback per SELECT after paging")
	(orders.wing_ledger_rows[0].button as Button).pressed.emit()
	_assert_equal(PlayerOrders.wing_id(game.wing_seed, game.sublevel), expected, "page 2 row 1 selects page 2's wing, not page 1's")
	_dispose(game)


func _mtimes(paths: Array) -> Array:
	var out := []
	for path: String in paths:
		out.append([_bytes(path), FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0, FileAccess.file_exists(path + ".tmp"), FileAccess.file_exists(path + ".bak")])
	return out


func _test_single_read_and_no_writes() -> void:
	var saved := _save_fixture()
	var best := _path("best")
	_write(best, _best_doc({"07-0001": _run_entry(true, 7, 700.0, 3)}))
	var records := _records(_many(12, 3))
	var game := _launch(records, best, saved[0], saved[1])
	await _layout()
	var orders := game.player_orders
	var files := [records, best, saved[0], saved[1]]
	var before := _mtimes(files)
	_reset(game)
	orders._refresh_sublevel_stepper()
	var stepper := _counts(game)
	_reset(game)
	orders._refresh_briefing_presentation()
	var refresh := _counts(game)
	_assert_equal([refresh[0] - stepper[0], refresh[1] - stepper[1]], [1, 1], "a briefing refresh adds exactly one records read and one best read")
	_reset(game)
	orders.show_wing_ledger(true)
	_assert_equal(_counts(game), [1, 1], "opening reads records once and wing_best once (no per-row rereads)")
	_reset(game)
	orders.step_ledger_page(1)
	orders.step_ledger_page(-1)
	_assert_equal(_counts(game), [0, 0], "paging reads nothing")
	orders.show_wing_ledger(false)
	_assert_equal(_counts(game), [0, 0], "closing reads nothing")
	orders.show_wing_ledger(true)
	(_row_for(game, "07-0003").button as Button).pressed.emit()
	_assert_equal(PlayerOrders.wing_id(game.wing_seed, game.sublevel), "07-0003", "fixture: SELECT ran")
	await _layout()
	_assert_equal(_attempts(game), [0, 0], "no record or best write attempt from open, page, close or SELECT")
	_assert_variants_equal(_mtimes(files), before, "records, best, save and checkpoint bytes and mtimes unchanged")
	_dispose(game)
	for path: String in saved:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _equivalent(game: VaultGame, seed_value: int, level: int) -> void:
	var selected := game.create_snapshot()
	var perk := game.wing_perk
	game.new_game(true, seed_value, level)
	_assert_variants_equal(selected, game.create_snapshot(), "SELECT equals new_game(true, %s) (perk applied once: %s)" % [PlayerOrders.wing_id(seed_value, level), perk])


func _test_select() -> void:
	var saved := _save_fixture()
	var wings := {"07-0777": _entry(true, 2, 7), "06-0321": _entry(true, 3, 9, true), "07-0456": _entry(false, null, 4)}
	var records := _records(wings)
	var game := _launch(records, "", saved[0], saved[1])
	await _layout()
	var orders := game.player_orders
	game.equipped_perk = "provisioning"
	var save_bytes := _bytes(saved[0])
	_assert_true(orders.is_briefing_collapsed(), "fixture: collapsed returning card")
	orders.show_wing_ledger(true)
	(_row_for(game, "06-0321").button as Button).pressed.emit()
	await _layout()
	_assert_equal([game.wing_seed, game.sublevel, game.wing_perk], [0x0321, 6, "provisioning"], "LAUNCH: SELECT puts 06-0321 on deck with the equipped perk")
	_assert_true(orders.briefing_overlay.visible and orders._briefing_is_opening and game.tutorial_open, "the briefing stays open as an opening; no shift began")
	_assert_false(orders.is_wing_ledger_open(), "the ledger closed")
	_assert_true(orders.is_continue_offered() and orders._opening_context == PlayerOrders.Opening.LAUNCH, "CONTINUE and the LAUNCH context survive")
	_assert_true(orders.wing_briefing_title.visible and orders.wing_briefing_title.text.begins_with("VAULT WING 06-0321"), "the briefing shows the chosen wing's title")
	_assert_true(orders.briefing_record_label.visible and orders.briefing_record_label.text.begins_with("RECORD 06-0321 · BEST ★★★"), "and its RECORD line")
	_assert_true(orders.briefing_sublevel_row.visible and orders.briefing_sublevel_label.text.begins_with("SUBLEVEL 06"), "and its sublevel stepper")
	_assert_equal(_focus(game), orders.briefing_wings_button, "focus returns to WINGS ▸")
	_assert_equal(_bytes(saved[0]), save_bytes, "SELECT never saves")
	var food := [game.food_system.meals, game.food_system.salvage]
	_equivalent(game, 0x0321, 6)
	_assert_variants_equal([game.food_system.meals, game.food_system.salvage], food, "the perk start applied exactly once")
	orders._on_begin_pressed()
	_assert_true(orders.is_new_shift_confirm_open() and game.tutorial_open, "NEW SHIFT still asks before replacing the save")
	orders.cancel_new_shift()
	_dispose(game)
	# NEW WING and REPLAY keep their contexts (and REPLAY its hidden LOAD).
	game = _launch(records)
	orders = game.player_orders
	game.begin_shift()
	game._finish_loss()
	game.new_wing()
	orders.show_wing_ledger(true)
	(_row_for(game, "07-0456").button as Button).pressed.emit()
	_assert_equal([game.wing_seed, game.sublevel, orders._opening_context, orders.briefing_load_button.visible, game.tutorial_open], [0x0456, 7, PlayerOrders.Opening.NEW_WING, true, true], "NEW WING: SELECT keeps the NEW_WING context and LOAD")
	_equivalent(game, 0x0456, 7)
	game.new_game(false, WING, 7)
	game.begin_shift()
	game._finish_loss()
	orders.replay_wing()
	orders.show_wing_ledger(true)
	(_row_for(game, "06-0321").button as Button).pressed.emit()
	_assert_equal([game.wing_seed, game.sublevel, orders._opening_context, orders.briefing_load_button.visible, game.tutorial_open], [0x0321, 6, PlayerOrders.Opening.REPLAY, false, true], "REPLAY: SELECT keeps REPLAY and its hidden LOAD")
	_equivalent(game, 0x0321, 6)
	_dispose(game)
	for path: String in saved:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _row_on_one_line(orders: PlayerOrders, label: String) -> void:
	var row := orders.briefing_wings_button.get_parent() as HBoxContainer
	var panel := orders.briefing_panel.get_global_rect()
	var tops := {}
	for child: Node in row.get_children():
		if child is Button and (child as Control).is_visible_in_tree():
			var rect := (child as Control).get_global_rect()
			tops[rect.position.y] = true
			_assert_true(panel.encloses(rect), "%s: %s sits inside the card" % [label, (child as Button).text])
	_assert_equal(tops.size(), 1, "%s: one button row" % label)
	_assert_true(orders.briefing_button_row_width() <= PlayerOrders.BRIEFING_FULL_SIZE.x - PlayerOrders.BRIEFING_ROW_INSET, "%s: the row's minimum fits 518 px" % label)
	_assert_equal(orders.briefing_wings_button.text, "WINGS ▸", "%s: the full label" % label)


func _test_focus_esc_and_fit() -> void:
	var saved := _save_fixture()
	var spd := DayCycle.SECONDS_PER_DAY
	var wings := {"07-FFFF": _entry(true, 3, 999, true, 999), "07-0777": _entry(true, 2, 7)}
	for index in 6:
		wings["06-%04X" % (index + 1)] = _entry(true, 3, 990 + index, true, 990 + index)
	var best := _path("best")
	var best_wings := {"07-FFFF": _run_entry(true, 999, 999.0 * spd, 6), "07-0777": _run_entry(true, 7, 7.0 * spd, 6)}
	_write(best, _best_doc(best_wings))
	var records := _records(wings)
	var game := _launch(records, best, saved[0], saved[1])
	await _layout()
	var orders := game.player_orders
	_row_on_one_line(orders, "returning collapsed")
	orders.toggle_briefing_expanded()
	await _layout()
	_row_on_one_line(orders, "returning expanded")
	# The fallback exists: a row that cannot fit shortens only WINGS ▸.
	orders.briefing_continue_button.custom_minimum_size.x = 400
	orders._refresh_briefing_presentation()
	_assert_equal(orders.briefing_wings_button.text, "WINGS", "an overfull row drops only the ▸")
	orders.briefing_continue_button.custom_minimum_size.x = 140
	orders._refresh_briefing_presentation()
	await _layout()
	_assert_equal(orders.briefing_wings_button.text, "WINGS ▸", "and gets it back")
	# Put the worst-case wing on deck, then open.
	(func() -> void:
		orders.show_wing_ledger(true)
		(_row_for(game, "07-FFFF").button as Button).pressed.emit()).call()
	await _layout()
	_assert_true(orders.is_briefing_open() and game.wing_seed == 0xFFFF, "fixture: the worst-case wing is on deck")
	orders.briefing_wings_button.grab_focus()
	_key(game, KEY_ENTER)
	await _layout()
	_assert_true(orders.is_wing_ledger_open(), "Enter on WINGS ▸ opens the ledger")
	var ring := orders._briefing_focus_controls(true)
	_assert_variants_equal(ring, orders._wing_ledger_focus_controls(), "while open, the briefing ring is the ledger's")
	for control: Control in ring:
		_assert_false((control as Button).disabled or not orders.wing_ledger_overlay.is_ancestor_of(control), "ring holds only enabled ledger controls")
	var worst := _row_for(game, "07-FFFF")
	_assert_false((worst.button as Button) in ring, "the ON DECK SELECT is out of the ring")
	_assert_true(ring[0] == _focus(game), "focus starts in the ledger")
	for step in ring.size() + 1:
		_key(game, KEY_TAB)
		_assert_true(_focus(game) in ring, "Tab %d stays inside the ledger" % step)
	_key(game, KEY_TAB, true)
	_assert_true(_focus(game) in ring, "Shift+Tab stays inside too")
	# Fit: the worst row drops only its best segment; a shorter row keeps it; all on screen.
	var worst_text := (worst.label as Label).text
	_assert_equal(worst_text, "07-FFFF · ★★★ · DAY 999 · RANK 999 · ★ CHARTER · ANNEX · ON DECK", "worst case: only the best segment dropped")
	var label := worst.label as Label
	var width := label.get_theme_font("font").get_string_size(worst_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
	_assert_true(width <= label.get_global_rect().size.x + 0.5, "the worst row fits its label (%.0f <= %.0f)" % [width, label.get_global_rect().size.x])
	_assert_true((_row_for(game, "07-0777").label as Label).text.ends_with("WIN 6 alive"), "a row that fits keeps its best")
	var screen := Rect2(Vector2.ZERO, Vector2(1280, 720))
	_assert_equal(_row_texts(game).size(), 8, "an 8-row page")
	_assert_true(screen.encloses(orders.wing_ledger_panel.get_global_rect()), "the 8-row modal is on screen at 1280x720")
	for control: Control in [orders.wing_ledger_footer, orders.wing_ledger_hint, orders.wing_ledger_close_button]:
		_assert_true(orders.wing_ledger_panel.get_global_rect().encloses(control.get_global_rect()), "%s inside the panel" % control.name)
	for footer: Label in [orders.wing_ledger_footer, orders.wing_ledger_hint, orders.wing_ledger_header]:
		var w := footer.get_theme_font("font").get_string_size(footer.text, HORIZONTAL_ALIGNMENT_LEFT, -1, footer.get_theme_font_size("font_size")).x
		_assert_true(w <= footer.get_global_rect().size.x + 0.5, "one line: %s" % footer.text)
	_assert_equal(orders.wing_ledger_footer.text, "CHARTER 3/3 · every Keep Running starts with +3 marks.", "three CHARTER wings: the 3/3 footer")
	# Space cannot press anything underneath (or in the ledger).
	var before := [game.wing_seed, game.sublevel, game.tutorial_open, game.user_paused]
	_key(game, KEY_SPACE)
	await _layout()
	_assert_variants_equal([game.wing_seed, game.sublevel, game.tutorial_open, game.user_paused], before, "Space changes nothing")
	_assert_true(orders.is_wing_ledger_open() and not orders.is_new_shift_confirm_open(), "Space leaves the ledger up and no confirm opened")
	# ESC closes the ledger, never the briefing.
	_key(game, KEY_ESCAPE)
	await _layout()
	_assert_false(orders.is_wing_ledger_open(), "ESC closes the ledger")
	_assert_true(orders.briefing_overlay.visible and orders._briefing_is_opening and orders.is_continue_offered(), "the briefing stays, CONTINUE too")
	_assert_equal(_focus(game), orders.briefing_wings_button, "focus is back on WINGS ▸")
	orders.show_wing_ledger(true)
	orders.wing_ledger_close_button.pressed.emit()
	_assert_equal([orders.is_wing_ledger_open(), _focus(game)], [false, orders.briefing_wings_button], "CLOSE also returns to WINGS ▸")
	_dispose(game)
	# Opening rows: first launch (WINGS ▸, LOAD, BEGIN SHIFT) and REPLAY (WINGS ▸, BEGIN SHIFT).
	game = _launch(records)
	await _layout()
	orders = game.player_orders
	_row_on_one_line(orders, "first launch")
	game.new_game(false, WING, 7)
	game.begin_shift()
	game._finish_loss()
	orders.replay_wing()
	await _layout()
	_row_on_one_line(orders, "replay")
	_dispose(game)
	for path: String in saved:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# A seeded seal win (live, published once) kept running to Day 10, with its own sidecars.
func _kr_vault() -> VaultGame:
	var game := _launch(_path("kr_records"), _path("kr_best"))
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
	_reset(game)
	game.step_simulation(1.0)
	_assert_true(game.ended and game.outcome == "win", "fixture: live seeded seal win")
	_assert_equal(_attempts(game), [1, 1], "a live win publishes its record and Best exactly once")
	_assert_true(game.start_keep_running(), "fixture: KEEP RUNNING")
	game.user_paused = true
	game.keep_running_seconds = 2.0 * DayCycle.SECONDS_PER_DAY + 10.0
	_calm(game)
	return game


func _kill_all(game: VaultGame) -> void:
	for resident: VaultResident in game.residents:
		resident.alive = false
	game._finish_loss()


func _test_terminal_away_loss() -> void:
	for variant: String in ["win best", "missing best", "loss-only best"]:
		var game := _kr_vault()
		_assert_equal(game.keep_running_day(), 10, "fixture: Day 10, beyond the recorded FURTHEST DAY 7")
		if variant == "missing best":
			DirAccess.remove_absolute(ProjectSettings.globalize_path(game.best_path))
		elif variant == "loss-only best":
			_write(game.best_path, _best_doc({WingRecords.key_for_seed(WING, 7): _run_entry(false, 3, 3.5 * DayCycle.SECONDS_PER_DAY, 1)}))
		var records := _bytes(game.records_path)
		var best := _bytes(game.best_path)
		_reset(game)
		_assert_true(game.start_away_catchup(4), "%s: away replay begins" % variant)
		game._run_away_tick()
		_kill_all(game)
		_assert_true(game.ended and game.outcome == "loss", "%s: the terminal finish ran inside the replay" % variant)
		_assert_equal(_attempts(game), [0, 0], "%s: no record or Best write attempt before rollback" % variant)
		_assert_equal([game.finish_record, game.finish_best], [{}, {}], "%s: no finish record or Best to show" % variant)
		_assert_equal([_bytes(game.records_path), _bytes(game.best_path)], [records, best], "%s: sidecar bytes unchanged at the loss" % variant)
		while game.away_active():
			game._run_away_tick()
		_assert_true(bool(game._away_report.rolled_back), "%s: the replay rolled back" % variant)
		_assert_equal(_attempts(game), [0, 0], "%s: still nothing after rollback" % variant)
		_assert_equal([_bytes(game.records_path), _bytes(game.best_path)], [records, best], "%s: sidecar bytes unchanged after rollback" % variant)
		_dispose(game)
	# A live Keep Running loss still publishes exactly once (FURTHEST DAY 10, and a missing Best).
	var live := _kr_vault()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(live.best_path))
	_reset(live)
	_kill_all(live)
	_assert_equal(_attempts(live), [1, 1], "a live KR loss publishes its record and Best once")
	_assert_equal(int(live.wing_records().get_record(WING, 7).best_day), 10, "the live loss raised FURTHEST DAY to 10")
	_assert_false((live.wing_best().get_best(WING, 7) as Dictionary).is_empty(), "the live loss wrote the missing Best")
	_dispose(live)
