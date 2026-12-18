extends "res://tests/fabricator_base.gd"

const NEWER := "This save is from a newer Vault Tycoon. It was left untouched."
const VERIFY := "Could not verify the save. Your vault is still open."
const FAILED := "Could not save this vault. Stay here and try again."
const CHECKPOINT := "Could not create the Day 1 checkpoint. Your saved vault is still available."
const T0 := 1_800_000_000

# Count even a discarded roll or a second, byte-identical write.
class Probe extends VaultGame:
	var rolls := 0
	var writes: Array[String] = []
	var fault := ""
	var after_primary_write: Callable
	var now := T0

	func roll_wing_seed() -> int:
		rolls += 1
		return super.roll_wing_seed()

	func save_game(show_message := true, path := "") -> bool:
		writes.append(save_path if path == "" else path)
		if fault != "":
			_primary_write = WriteOutcome.FAILED if fault == "failed outcome" else WriteOutcome.OK
			return fault != "false return"
		var saved := super.save_game(show_message, path)
		if saved and writes.back() == save_path and after_primary_write.is_valid():
			var replace := after_primary_write
			after_primary_write = Callable()
			replace.call()
		return saved

	func peek_switch_primary() -> Dictionary:
		# Inject identity faults after provenance checks so those checks cannot mask them.
		var data := super.peek_switch_primary()
		match fault:
			"invalid": return {}
			"seed": data.wing_seed = 8888
			"level": data.sublevel.level = 5
			"clock": data.keep_running.seconds += 0.01
			"not kept": data.erase("keep_running")
		return data


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("MENU visibility, modal gates, first confirm, cancel and seed zero", _entry)
	_run_case("primary failures preserve the live wing and allow retry", _failures)
	_run_case("replacement between SAVE and verification protects the primary", _departure_conflict)
	_run_case("clock rollback before CONTINUE and MENU LOAD", _backward_clock)
	_run_case("clock rollback before a Day 1 MENU LOAD", _backward_clock_commit)
	_run_case("the same departure earns away credit in a fresh session", _cold_departure)
	_run_case("only the unchanged departure is exempt until primary replacement", _departure_identity)
	await _run_frame_case("late vault, ledger, steppers, keyboard and return", _late_vault)
	await _run_frame_case("expanded unranked wing after ledger SELECT", _unranked_chooser)
	_run_case("primary changed before CONTINUE, NEW SHIFT or confirmation", _recovery)
	_run_case("external primary stays protected through replay, loss and wing changes", _protected_autosaves)
	_run_case("a newer checkpoint cannot explain a protected victory save", _protected_win)
	_run_case("loading a checkpoint keeps the external primary protected", _protected_checkpoint_load)
	_run_case("guarded checkpoint and primary write order through Day 2", _commit)
	_run_case("away takeover and ordinary openings", _isolation)
	_run_case("WELCOME BACK over HELP owns Esc and keyboard focus", _away_over_help)
	for fault: String in ["missing", "invalid"]:
		for action: String in ["close", "suspend", "away settlement", "day rollover"]:
			_run_case("protected backup LOAD with %s primary, %s" % [fault, action], _protected_backup_autosave.bind(fault, action))
		_run_case("unprotected backup LOAD repairs " + fault + " primary", _unprotected_backup.bind(fault))
		_run_case("manual SAVE after protected backup LOAD, " + fault, _backup_manual_save.bind(fault))
		_run_case("external primary LOAD after protected backup LOAD, " + fault, _backup_external_load.bind(fault))
	_run_case("Day 1 MENU SAVE replaces the departure and preserves the checkpoint", _day_one_replacement)
	_finish_suite("KEEP RUNNING NEW WING")


func _spawn_game() -> VaultGame:
	var scene := MAIN_SCENE.instantiate()
	scene.set_script(Probe)
	var game := scene as Probe
	game.tree_exiting.connect(func() -> void:
		for path: String in [game.audio_prefs_path, game.best_path, game.save_path + ".records"]:
			_remove_test_save(path), CONNECT_ONE_SHOT)
	PrivateSave.apply(game)
	game.audio_prefs_path = game.save_path + ".cfg"
	game.idle_start_prefs_path = game.audio_prefs_path
	game.best_path = game.save_path + ".best"
	game.away_ticks_per_frame = 2
	game.set_away_clock(func() -> int: return game.now)
	root.add_child(game)
	game.set_process(false)
	return game


func _disk(game: VaultGame) -> Dictionary:
	var files := {}
	for base: String in [game.save_path, game.checkpoint_path, game.records_path, game.best_path, game.audio_prefs_path]:
		if base.is_empty():
			continue
		for suffix: String in ["", ".bak", ".tmp"]:
			var path := base + suffix
			if FileAccess.file_exists(path):
				files[path] = [FileAccess.get_file_as_bytes(path), FileAccess.get_modified_time(path)]
	return files


func _write(path: String, value: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(value)
	file.close()


func _menu(game: Probe) -> PlayerOrders:
	var ui := game.player_orders
	ui.refresh()
	ui._set_architect_tab("menu")
	game.writes.clear()
	return ui


func _key(code: Key, shift := false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		event.shift_pressed = shift
		root.push_input(event)


func _trap(game: Probe) -> void:
	var ui := game.player_orders
	_assert_equal(ui.briefing_confirm_cancel_button.text, "CANCEL [ESC]", "safe action")
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_cancel_button, "default cancel")
	for code: Key in [KEY_TAB, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		_key(code)
		_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_ok_button, "forward stays in confirm")
		_key(KEY_TAB, true)
		_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_cancel_button, "reverse stays in confirm")
	var muted := game.vault_audio.muted
	_key(KEY_M)
	_assert_equal(game.vault_audio.muted, not muted, "mute in modal")
	_key(KEY_M)


func _fits(ui: PlayerOrders) -> void:
	var rect := ui.briefing_confirm_panel.get_global_rect()
	print("[MEASURE] ", ui.briefing_confirm_ok_button.text, " ", rect)
	_assert_true(Rect2(0, 0, 1280, 720).encloses(rect), "dialog on screen")
	_assert_equal(ui.briefing_confirm_label.get_line_count(), 4, "four clean lines")
	_assert_true(absf(rect.get_center().y - 360.0) <= 1.0, "centered vertically")
	for control: Control in [ui.briefing_confirm_label, ui.briefing_confirm_cancel_button, ui.briefing_confirm_ok_button, ui.briefing_confirm_error]:
		if control.visible:
			_assert_true(rect.encloses(control.get_global_rect()), "all dialog content inside panel")


func _entry() -> void:
	var game := _spawn_game() as Probe
	game.begin_shift()
	var ui := _menu(game)
	var button := ui.menu_new_wing_button
	await _layout()
	var width := ui.bottom_panel.size.x
	_assert_equal([ui.sound_button.get_index(), button.get_index(), button.text], [3, 4, "NEW WING…"], "appended after SOUND")
	_assert_equal(button.tooltip_text, "Save this vault and choose another wing. You can return before the new wing saves.", "tooltip")
	_assert_false(button.visible, "pre-win")
	button.pressed.emit()
	_assert_false(ui.is_new_shift_confirm_open(), "hidden button inert")
	game.ended = true
	game.outcome = "win"
	ui.show_outcome(true, 4)
	ui.refresh()
	_assert_false(button.visible, "win panel")
	_dispose(game)

	game = _running() as Probe
	ui = _menu(game)
	button = ui.menu_new_wing_button
	var row := ui.architect_category_rows.menu as HBoxContainer
	for outcome: String in ["death", "loss"]:
		game.outcome = outcome
		game.ended = outcome == "loss"
		ui.refresh()
		_assert_false(button.visible, "hidden at " + outcome)
	game.ended = false
	game.outcome = ""
	ui.refresh()
	await _layout()
	_assert_true(button.is_visible_in_tree(), "paused seed zero")
	_assert_equal(button.get_theme_font_size("font_size"), ui.help_button.get_theme_font_size("font_size"), "MENU font")
	_assert_equal(ui.bottom_panel.size.x, width, "no widening")
	_assert_true(button.size.x >= 128 and button.size.y >= 36, "button minimum")
	print("[MEASURE] MENU ", row.get_global_rect(), " button ", button.get_global_rect(), " bar ", width)
	for child: Button in row.get_children():
		_assert_true(ui.bottom_panel.get_global_rect().encloses(child.get_global_rect()), "inside bar")
		_assert_true(child.size.x >= child.get_combined_minimum_size().x and child.position.y == button.position.y, "one unclipped row")
	ui.open_help()
	button.pressed.emit()
	_assert_false(ui.is_new_shift_confirm_open(), "HELP blocks")
	_key(KEY_ESCAPE)
	ui.show_work_priorities(true)
	button.pressed.emit()
	_assert_true(ui.is_work_priorities_open() and not ui.is_new_shift_confirm_open(), "work priorities block")
	ui.show_work_priorities(false)
	var phase := game.breach_system.phase
	game.breach_system.phase = BreachSystem.Phase.WARNING
	game.breach_system.warning_acknowledged = false
	button.pressed.emit()
	_assert_false(ui.is_new_shift_confirm_open(), "warning blocks")
	game.breach_system.phase = phase
	game.breach_system.warning_acknowledged = true
	game.keep_running_seconds = (999 - 8) * 40.0
	game.simulation_speed = 3
	for paused: bool in [false, true]:
		game.user_paused = paused
		ui.refresh()
		_assert_true(button.visible, "live seed zero")
		var before := _disk(game)
		var state := game.create_snapshot()
		await _click(game, button)
		await _layout()
		_assert_true(game.user_paused, "paused for choice")
		_assert_equal(ui.briefing_confirm_label.text, "Choose another wing?\nSave 07 · DAY 999 first.\nThis updates your only save.\nYou can return before the new wing saves.", "first copy")
		_assert_equal(ui.briefing_confirm_ok_button.text, "SAVE & CHOOSE", "save action")
		_fits(ui)
		_assert_true(before == _disk(game), "open leaves bytes and mtimes")
		_key(KEY_ESCAPE if paused else KEY_ENTER)
		_assert_equal([game.user_paused, game.simulation_speed, game.rolls, game.writes.size()], [paused, 3, 0, 0], "cancel restores exactly")
		_assert_equal(root.gui_get_focus_owner(), button, "MENU focus restored")
		_assert_true(before == _disk(game) and state == game.create_snapshot(), "cancel leaves files and state")
	button.pressed.emit()
	_trap(game)
	DirAccess.make_dir_absolute(game.save_path + ".tmp")
	ui.briefing_confirm_ok_button.pressed.emit()
	await _layout()
	_assert_true(ui.briefing_confirm_error.visible, "status visible")
	_fits(ui)
	DirAccess.remove_absolute(game.save_path + ".tmp")
	_key(KEY_TAB)
	_key(KEY_ENTER)
	_assert_true(game.wing_seed > 0 and game.rolls == 1, "seed zero rolls exactly one numbered wing")
	_assert_false(ui.briefing_wings_button.visible, "no ledger")
	_chooser(game)
	_key(KEY_ESCAPE)
	_assert_true(game.keep_running and game.user_paused and game.wing_seed == 0, "Esc continues seed zero")
	_dispose(game)


func _chooser(game: Probe) -> void:
	var ui := game.player_orders
	_assert_equal(ui._opening_context, PlayerOrders.Opening.KEEP_RUNNING_SWITCH, "switch context")
	_assert_false(ui._launch_offer, "launch exhausted")
	_assert_true(game.user_paused and game.tutorial_open and ui.briefing_panel.visible, "paused on chooser")
	_assert_true(ui.is_continue_offered() and not ui.briefing_load_button.visible, "continue retained")
	_assert_equal(ui.briefing_returning_title.text, "YOUR SAVED VAULT", "title")
	_assert_equal(ui.briefing_returning_note.text, "CONTINUE returns to your saved vault.", "note")
	_assert_equal([ui.briefing_toggle_button.text, ui.briefing_begin_button.text, ui.briefing_continue_button.text], ["BRIEFING ▾", "NEW SHIFT", "CONTINUE"], "expanded actions")


func _failures() -> void:
	for fault: String in [
		"write", "primary", "backup", "failed outcome", "false return", "invalid",
		"seed", "level", "clock", "not kept", "same-clock stale", "stale float",
	]:
		_failure_and_retry(fault)


func _failure_and_retry(fault: String) -> void:
	var game := _seeded(6)
	var ui := _menu(game)
	var primary := game.save_path
	var resident := game.residents[0]
	var building := game.buildings[0]
	game.food_system.meals += 9
	game.keep_running_seconds = 12.345
	_assert_true(game.save_game(true), "matching primary for " + fault)
	var saved := FileAccess.get_file_as_string(primary)
	var message := VERIFY
	if fault == "write":
		DirAccess.make_dir_absolute(primary + ".tmp")
		message = FAILED
	elif fault in ["primary", "backup"]:
		_write(primary if fault == "primary" else primary + ".bak", '{"version":5}')
		message = NEWER
	else:
		game.fault = fault
		if fault in ["failed outcome", "false return"]:
			message = FAILED
		elif fault == "same-clock stale":
			# A paused edit leaves a real, loadable primary one meal behind.
			game.food_system.meals += 1
		elif fault == "stale float":
			# Smaller than a gameplay tolerance, but different in the save.
			game.reclaim_elapsed += 1.0e-10
	var state := game.create_snapshot()
	var before := _disk(game)
	game._checkpoint_write = VaultGame.WriteOutcome.OK
	game.save_refused_newer = fault == "write"
	ui.menu_new_wing_button.pressed.emit()
	for attempt in 3:
		ui.briefing_confirm_ok_button.pressed.emit()
		_assert_true(ui.is_new_shift_confirm_open() and ui.briefing_confirm_error.visible and game.user_paused, "error and retry " + fault)
		_assert_equal(ui.briefing_confirm_error.text, message, fault)
		_assert_true(is_instance_valid(resident) and is_instance_valid(building) and game.create_snapshot() == state, "live vault intact")
		_assert_true(game.rolls == 0 and before == _disk(game), "no roll or other writes")
		if attempt == 0:
			ui.briefing_confirm_cancel_button.pressed.emit()
			_assert_false(ui.is_new_shift_confirm_open(), "cancel after error")
			ui.menu_new_wing_button.pressed.emit()
	game.fault = ""
	match fault:
		"write": DirAccess.remove_absolute(primary + ".tmp")
		"backup": DirAccess.remove_absolute(primary + ".bak")
		"primary": _write(primary, saved)
	game.writes.clear()
	# A legitimate retry may cross a wall-clock second between saving and verifying.
	game.set_away_clock(func() -> int:
		game.now += 1
		return game.now)
	ui.briefing_confirm_ok_button.pressed.emit()
	_chooser(game)
	_assert_equal(game.writes, [primary], "one successful retry after " + fault)
	_assert_equal(game.rolls, 1, "retry rolls once after " + fault)
	_assert_equal(int(game.peek_save().food.meals), state.food.meals, "retry saved live meals")
	_dispose(game)


func _departure_conflict() -> void:
	for replacement: String in ["external", "stale timestamp", "invalid", "newer"]:
		var game := _running() as Probe
		var ui := _menu(game)
		var path := game.save_path
		game.user_paused = false
		game.keep_running_seconds = 39.95
		var live := game.create_snapshot()
		game.after_primary_write = func() -> void:
			_assert_variants_equal(live, game.peek_save(), "departure write succeeded before " + replacement)
			match replacement:
				"invalid": _write(path, '{"version":4}')
				"newer": _write(path, '{"version":5}')
				_:
					var changed := live.duplicate(true)
					if replacement == "stale timestamp":
						changed.away.saved_at -= 3600
					else:
						changed.food.meals += 1
					_assert_true(game.save_load.save_snapshot(changed, path).ok, "installed " + replacement)
					_assert_variants_equal(changed, game.peek_save(), "loadable replacement")
		ui.menu_new_wing_button.pressed.emit()
		ui.briefing_confirm_ok_button.pressed.emit()
		_assert_equal(ui.briefing_confirm_error.text, VERIFY, replacement)
		_assert_true(ui.is_new_shift_confirm_open() and ui.briefing_confirm_error.visible and game.user_paused, "Step A stays open")
		_assert_true(game._protect_external_save and game.rolls == 0, "unverified slot protected before CANCEL")
		_assert_false(game.status_message == "Wing saved locally.", "no stale success feedback")
		if game.rolls != 0:
			_dispose(game)
			continue
		_assert_variants_equal(live, game.create_snapshot(), "live vault unchanged")
		var external: Array = _disk(game)[path]
		for notification: int in [Node.NOTIFICATION_APPLICATION_PAUSED, Node.NOTIFICATION_WM_CLOSE_REQUEST]:
			game._notification(notification)
			_assert_true(external == _disk(game)[path], "notification preserves bytes and mtime")
		game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		ui.briefing_confirm_cancel_button.pressed.emit()
		_assert_true(game._protect_external_save and not game.is_simulation_paused(), "CANCEL resumes under protection")
		game.step_simulation(0.1)
		_assert_equal(game.keep_running_day(), 9, "crossed autosave boundary")
		_assert_equal(game._primary_write, VaultGame.WriteOutcome.FAILED, "automatic write blocked")
		_assert_true(external == _disk(game)[path], "CANCEL and autosave preserve bytes and mtime")
		ui.menu_new_wing_button.pressed.emit()
		if replacement == "newer":
			ui.briefing_confirm_ok_button.pressed.emit()
			_assert_true(game._protect_external_save and external == _disk(game)[path], "refused retry stays protected")
			DirAccess.remove_absolute(path)
		ui.briefing_confirm_ok_button.pressed.emit()
		_chooser(game)
		_assert_false(game._protect_external_save, "verified retry clears protection before CONTINUE")
		_dispose(game)


func _backward_clock() -> void:
	var game := _running() as Probe
	game.now -= 3600
	var before := game.create_snapshot()
	var ui := _choose(game)
	var saved := _disk(game)
	_assert_equal(int(game.peek_save().away.saved_at), T0 - 3600, "saved device time unchanged")
	game.now = T0 + 600
	ui.briefing_toggle_button.pressed.emit()
	_assert_false(ui.briefing_continue_label.text.contains("AWAY"), "same-session summary shows no absence")
	ui.briefing_continue_button.pressed.emit()
	_assert_true(game.keep_running and game.user_paused and not ui.is_briefing_open(), "CONTINUE returned paused")
	_assert_false(game.away_active() or ui.is_away_card_open(), "no replay or settlement")
	_assert_equal(game._away_session_start, T0, "session start unchanged")
	_assert_true(saved == _disk(game), "no write or timestamp change on return")
	var after := game.create_snapshot()
	before.erase("away")
	after.erase("away")
	_assert_variants_equal(before, after, "no away rewards")
	_load_departure(game)
	_dispose(game)


func _backward_clock_commit() -> void:
	var game := _running() as Probe
	game.now -= 3600
	var ui := _choose(game)
	game.now = T0 + 600
	ui.briefing_begin_button.pressed.emit()
	ui.briefing_confirm_ok_button.pressed.emit()
	_assert_true(game.wing_seed != 0 and not game.tutorial_open and game.day_cycle.current_day == 1, "new wing started")
	_assert_equal(int(game.peek_save(game.checkpoint_path).wing_seed), game.wing_seed, "new Day 1 checkpoint")
	_load_departure(game)
	_dispose(game)


func _load_departure(game: Probe) -> void:
	var disk := _disk(game)
	var saved := game.peek_save()
	_assert_equal(int(saved.away.saved_at), T0 - 3600, "departure retained the device timestamp")
	_assert_equal(game.peek_away_seconds(saved), 0, "ordinary LOAD counts no absence")
	game.food_system.meals += 7
	var load_button := _menu(game).architect_category_rows.menu.get_child(1) as Button
	load_button.pressed.emit()
	_assert_true(game.keep_running and game.user_paused and game.wing_seed == 0, "LOAD returned to the paused departure")
	_assert_equal(game.food_system.meals, int(saved.food.meals), "LOAD restored the saved stores")
	_assert_false(game.away_active() or game.player_orders.is_away_card_open(), "LOAD started no replay or settlement")
	_assert_equal(game._away_session_start, T0, "LOAD preserved session start")
	_assert_true(game.writes.is_empty() and disk == _disk(game), "LOAD preserved primary and checkpoint")


func _cold_departure() -> void:
	var game := _running() as Probe
	game.now -= 3600
	_choose(game)
	var departure := FileAccess.get_file_as_string(game.save_path)
	_dispose(game)

	game = _spawn_game() as Probe
	_write(game.save_path, departure)
	game.now = T0 + 600
	_assert_equal(game.peek_away_seconds(game.peek_save()), 4200, "previous session qualifies")
	_assert_true(game.load_game() and game.away_active(), "cold LOAD starts replay")
	_assert_equal(game._away_report.get("credited_ticks"), 4066, "ordinary credit for 4200 seconds")
	_dispose(game)


func _departure_identity() -> void:
	var game := _running() as Probe
	game.now -= 3600
	var ui := _choose(game)
	var saved := game.peek_save()
	game.now = T0 + 600
	ui.briefing_begin_button.pressed.emit()
	ui.briefing_confirm_ok_button.pressed.emit()
	var changed := saved.duplicate(true)
	changed.food.meals += 1
	_assert_equal(game.peek_away_seconds(changed), 4200, "matching timestamp alone does not exempt a different save")
	DirAccess.make_dir_absolute(game.save_path + ".tmp")
	_assert_false(game.save_game(true), "failed to replace the primary")
	DirAccess.remove_absolute(game.save_path + ".tmp")
	_assert_equal(game.peek_away_seconds(game.peek_save()), 0, "failed write preserved departure identity")
	game.day_cycle.advance(40.0)
	_assert_equal(int(game.peek_save().wing_seed), game.wing_seed, "Day 2 autosave replaced the departure")
	_assert_equal(game.peek_away_seconds(saved), 4200, "successful replacement retired the exemption")
	_dispose(game)


func _seeded(level := 7) -> Probe:
	var game := _spawn_game() as Probe
	game.records_path = game.save_path + ".records"
	_assert_true(game.wing_records().record(8, true, 2, 7, 5, false, 13), "unlock 04 and one Charter mark")
	game.new_game(false, 4242, level)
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
	_assert_true(game.start_keep_running(), "seeded win kept")
	game.user_paused = true
	game.reclaim_active = true
	return game


func _choose(game: Probe) -> PlayerOrders:
	var ui := _menu(game)
	_assert_true(ui.menu_new_wing_button.is_visible_in_tree(), "live MENU")
	ui.menu_new_wing_button.pressed.emit()
	ui.briefing_confirm_ok_button.pressed.emit()
	_assert_equal(game.writes, [game.save_path], "one primary write before chooser")
	_chooser(game)
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_continue_button, "CONTINUE leads")
	return ui


func _late_vault() -> void:
	var game := _seeded()
	_prime(13, 2, 3, 300, _annex_open(game))
	_fabricator(game)
	game.fabricator_parts = 2
	game.fabricator_auto = true
	game.contract_auto = true
	game.equipped_perk = "provisioning"
	game.keep_running_seconds = (12345 - 8) * 40.0 + 1.2345
	game.now += 200
	var ui := _menu(game)
	ui.show_prime_works(true)
	ui.menu_new_wing_button.pressed.emit()
	_assert_true(ui.is_prime_works_open() and not ui.is_new_shift_confirm_open(), "Prime Works blocks")
	ui.show_prime_works(false)
	_assert_equal(game.charter_marks, 1, "earned mark")
	_assert_true(game.residents.size() > 4, "expanded crew")
	var before := game.create_snapshot()
	var records := _disk(game)
	ui.menu_new_wing_button.pressed.emit()
	await _layout()
	_assert_true(ui.briefing_confirm_label.text.contains("Save 07-1092 · DAY 12345 first."), "real seeded day and id")
	_fits(ui)
	ui.briefing_confirm_ok_button.pressed.emit()
	_chooser(game)
	_assert_true(game.wing_seed > 0 and game.wing_seed != 4242 and game.rolls == 1, "one different numbered wing")
	_assert_equal(game.sublevel, 4, "deepest unlocked")
	_assert_equal(ui.briefing_continue_label.text, "WING 07-1092 · DAY 12345 · KEEP RUNNING", "pinned summary")
	var saved := _disk(game)
	for path: String in records:
		if path != game.save_path:
			_assert_true(records[path] == saved[path], "no side writes on departure")
	_assert_variants_equal(before, game.peek_save(), "all edits reached primary")
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_continue_button, "primary focused")
	_assert_equal(ui.briefing_wings_button.text, "WINGS ▸", "ledger available")
	await _layout()
	_assert_true(Rect2(0, 0, 1280, 720).encloses(ui.briefing_panel.get_global_rect()), "expanded chooser fits")
	print("[MEASURE] chooser ", ui.briefing_panel.get_global_rect())
	ui.briefing_wings_button.pressed.emit()
	_assert_true(ui.is_wing_ledger_open(), "ledger opens")
	for row: Dictionary in ui.wing_ledger_rows:
		if row.row.visible and row.label.text.contains("05-0008"):
			row.button.pressed.emit()
			break
	_assert_equal([game.wing_seed, game.sublevel], [8, 5], "SELECT replaces candidate")
	_chooser(game)
	ui.briefing_shallower_button.pressed.emit()
	_assert_equal(game.sublevel, 6, "shallower")
	_chooser(game)
	ui.briefing_deeper_button.pressed.emit()
	ui.briefing_perk_next_button.pressed.emit()
	_assert_equal([game.sublevel, game.wing_perk], [5, "floodlight"], "deeper and next perk")
	ui.briefing_perk_prev_button.pressed.emit()
	ui.briefing_perk_next_button.pressed.emit()
	_chooser(game)
	var candidate := game.create_snapshot()
	for code: Key in [KEY_ENTER, KEY_ESCAPE]:
		ui.briefing_begin_button.pressed.emit()
		_assert_equal(ui.briefing_confirm_label.text, "Start 05-0008?\nYour Day 12345 vault has one save.\nStarting replaces its checkpoint.\nSAVE or Day 2 replaces the vault.", "commit copy")
		_assert_equal(ui.briefing_confirm_ok_button.text, "START NEW SHIFT", "commit action")
		await _layout()
		_fits(ui)
		if code == KEY_ESCAPE:
			_trap(game)
		_key(code)
		_assert_equal(root.gui_get_focus_owner(), ui.briefing_begin_button, "cancel focuses NEW SHIFT")
		_chooser(game)
		_assert_true(candidate == game.create_snapshot(), "same candidate")
		if code == KEY_ENTER:
			_assert_true(saved == _disk(game), "SELECT, arrows and cancel leave all files alone")
	# M deliberately changes private prefs. Compare disk again from here.
	saved = _disk(game)
	ui.briefing_wings_button.pressed.emit()
	_key(KEY_ESCAPE)
	_assert_false(ui.is_wing_ledger_open(), "first Esc closes ledger alone")
	_chooser(game)
	game.now += 86400
	_key(KEY_ESCAPE)
	_assert_true(game.keep_running and game.user_paused and not ui.is_briefing_open(), "Esc continues paused")
	_assert_equal([game._away_session_start, game.equipped_perk, game.peek_away_seconds(game.peek_save())], [T0, "provisioning", 0], "same session and perk, zero away")
	_assert_false(game.away_active(), "no replay")
	_assert_equal(game.writes, [game.save_path], "only SAVE & CHOOSE wrote")
	_assert_true(saved == _disk(game), "no progression writes")
	var after := game.create_snapshot()
	before.erase("away")
	after.erase("away")
	_assert_variants_equal(before, after, "all serialized gameplay except away timestamp")
	_dispose(game)


func _unranked_chooser() -> void:
	var game := _running() as Probe
	game.records_path = game.save_path + ".records"
	_assert_true(game.wing_records().record(8, true, 2, 7, 5), "unranked sublevel win")
	var win := WingBest.run_from("win", 7, 280.0, ["A", "B", "C", "D"])
	_assert_true(game.wing_best().submit(8, 5, win).new_best, "Best history")
	var ui := _choose(game)
	ui.briefing_wings_button.pressed.emit()
	for row: Dictionary in ui.wing_ledger_rows:
		if row.row.visible and row.label.text.contains("05-0008"):
			row.button.pressed.emit()
			break
	await _layout()
	_chooser(game)
	_assert_equal([game.wing_seed, game.sublevel], [8, 5], "selected completed wing")
	_assert_true(ui.briefing_perk_row.is_visible_in_tree() and ui.briefing_sublevel_row.is_visible_in_tree(), "both steppers")
	_assert_true(ui.wing_briefing_title.text.contains("SUBLEVEL 05 · LEAN STORES"), "modifier visible")
	_assert_equal(ui.briefing_record_label.text, "RECORD 05-0008 · BEST ★★☆ · FURTHEST DAY 7\nBest: WIN · 4 survived", "record and Best only")
	var panel := ui.briefing_panel.get_global_rect()
	print("[MEASURE] unranked SELECT ", panel)
	_assert_true(Rect2(0, 0, 1280, 720).encloses(panel), "unranked chooser fits")
	for control: Control in ui.briefing_panel.find_children("*", "Control", true, false):
		# The scrolling checklist itself must fit, while its text can extend past the viewport.
		if control.is_visible_in_tree() and not ui.briefing_checklist_scroll.is_ancestor_of(control):
			_assert_true(panel.encloses(control.get_global_rect()), str(control.name) + " fits inside chooser")
	_dispose(game)


func _recovery() -> void:
	var game := _seeded()
	for fault: String in ["missing", "invalid", "changed", "newer", "newer backup"]:
		for action: String in ["continue", "open", "commit"]:
			game.food_system.meals += 1
			var original := game.create_snapshot()
			var ui := _choose(game)
			ui.briefing_perk_next_button.pressed.emit()
			if action == "commit":
				ui.briefing_begin_button.pressed.emit()
				_assert_true(ui.is_new_shift_confirm_open(), "valid at confirm entry")
			var path := game.save_path
			var file := FileAccess.get_file_as_string(path)
			match fault:
				"missing", "invalid":
					_write(path + ".bak", file)
					DirAccess.remove_absolute(path)
					if fault == "invalid":
						_write(path, '{"version":4}')
				"changed":
					var changed := original.duplicate(true)
					changed.food.meals += 1
					game.save_load.save_snapshot(changed, path)
				"newer": _write(path, '{"version":5}')
				"newer backup": _write(path + ".bak", '{"version":5}')
			var disk := _disk(game)
			match action:
				"continue": ui.briefing_continue_button.pressed.emit()
				"open": ui.briefing_begin_button.pressed.emit()
				"commit": ui.briefing_confirm_ok_button.pressed.emit()
			_assert_true(ui.return_to_vault_button.is_visible_in_tree() and not ui.is_new_shift_confirm_open(), fault + " blocks " + action)
			_assert_true(ui.briefing_returning_note.text.contains("Disk save changed or unavailable"), "disk feedback")
			_assert_true(ui.briefing_begin_button.disabled and ui.briefing_continue_button.disabled, "no unsafe actions")
			ui.briefing_begin_button.pressed.emit()
			ui.briefing_continue_button.pressed.emit()
			ui.briefing_confirm_ok_button.pressed.emit()
			_key(KEY_ESCAPE)
			_assert_true(game.user_paused and game.tutorial_open and not game.keep_running, "no BEGIN SHIFT fallback")
			_assert_equal(root.gui_get_focus_owner(), ui.return_to_vault_button, "recovery owns focus")
			_key(KEY_TAB)
			_assert_equal(root.gui_get_focus_owner(), ui.briefing_toggle_button, "recovery skips hidden actions")
			_key(KEY_TAB, true)
			_assert_equal(root.gui_get_focus_owner(), ui.return_to_vault_button, "reverse reaches recovery")
			ui.return_to_vault_button.pressed.emit()
			_assert_true(game.keep_running and game.user_paused and not ui.is_briefing_open(), "returned to paused vault")
			_assert_equal(game.equipped_perk, "", "recover original perk")
			_assert_true(game.status_message.contains("Disk save untouched"), "explicit feedback")
			_assert_variants_equal(original, game.create_snapshot(), "returned verified copy")
			_assert_equal(game.writes, [path], "no writes while browsing or recovering")
			game._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
			_assert_true(disk == _disk(game), "external slot protected even at quit")
			DirAccess.remove_absolute(path + ".bak")
			_write(path, file)
	_dispose(game)


func _recover_changed_primary() -> Probe:
	var game := _seeded()
	game.keep_running_seconds = 39.95
	var ui := _choose(game)
	var original := game.peek_save()
	var changed := original.duplicate(true)
	changed.food.meals += 1
	_assert_true(game.save_load.save_snapshot(changed, game.save_path).ok, "external primary installed")
	_assert_false(FileAccess.file_exists(game.save_path + ".bak"), "promotion removed the backup")
	_assert_false(game._from_primary(original), "earlier peek cannot vouch for a replaced primary")
	ui.briefing_continue_button.pressed.emit()
	ui.return_to_vault_button.pressed.emit()
	_assert_true(game.keep_running and game.user_paused and game._protect_external_save, "recovered under protection")
	_assert_equal(game.food_system.meals, int(original.food.meals), "restored memory, not the external edit")
	game.toggle_pause()
	_assert_false(game.is_simulation_paused(), "resumed recovered vault")
	return game


func _protected_autosaves() -> void:
	for action: String in ["save", "load", "new", "replay"]:
		var game := _recover_changed_primary()
		var ui := game.player_orders
		var path := game.save_path
		var external: Array = _disk(game)[path]
		game.step_simulation(0.1)
		_assert_equal(game.keep_running_day(), 9, "resumed Keep Running crossed midnight")
		_assert_equal(game._primary_write, VaultGame.WriteOutcome.FAILED, "Keep Running autosave blocked")
		_assert_true(external == _disk(game)[path], "resumed autosave preserved external primary")
		if action == "load":
			_assert_true(game.load_game(), "intentional LOAD accepts the external vault")
			_assert_false(game._protect_external_save, "successful LOAD resolves protection")
			_dispose(game)
			continue
		if action == "save":
			game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
			_assert_true(external == _disk(game)[path], "application suspension preserved external primary")
			game.now += 300
			game.away_test_cap_override = 2
			ui.away_stay_button.disabled = true
			game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
			_assert_true(game.away_active(), "application resume started replay")
			game._advance_away_slice()
			_assert_true(ui.is_away_card_open() and not game.away_active(), "away settlement completed")
			_assert_true(external == _disk(game)[path], "away settlement preserved external primary")
			_key(KEY_TAB)
			_assert_equal(root.gui_get_focus_owner(), ui.away_resume_button, "disabled STAY PAUSED skipped")
			_key(KEY_ENTER)
		else:
			for resident: VaultResident in game.residents:
				resident.alive = false
			game.step_simulation(0.1)
			_assert_equal(game.outcome, "loss", "lost recovered wing")
			if action == "new":
				game.new_wing()
			else:
				ui.replay_wing()
			ui.briefing_begin_button.pressed.emit()
			_assert_false(game.is_simulation_paused() or game.keep_running, "ordinary shift started after " + action)
			game.day_cycle.advance(40.0)
			_assert_equal(game.day_cycle.current_day, 2, "Day 2 after " + action)
			_assert_equal(game._primary_write, VaultGame.WriteOutcome.FAILED, "Day 2 autosave blocked")
			_assert_true(external == _disk(game)[path], "external primary survives " + action)

		var save_button := _menu(game).architect_category_rows.menu.get_child(0) as Button
		DirAccess.make_dir_absolute(path + ".tmp")
		save_button.pressed.emit()
		_assert_true(game._protect_external_save and external == _disk(game)[path], "failed SAVE leaves protection active")
		DirAccess.remove_absolute(path + ".tmp")
		save_button.pressed.emit()
		_assert_equal(game._primary_write, VaultGame.WriteOutcome.OK, "MENU SAVE succeeded")
		_assert_false(game._protect_external_save, "manual SAVE resumes autosaving")
		_assert_true(external != _disk(game)[path], "explicit SAVE replaced external primary")
		game.food_system.meals += 7
		if game.keep_running:
			game._advance_keep_running(40.0)
		else:
			# A Day 3 save must carry the breach phase for its seeded clock.
			game.breach_system.advance(40.0, 80.0)
			game.day_cycle.advance(40.0)
		_assert_equal(game._primary_write, VaultGame.WriteOutcome.OK, "next autosave succeeded")
		var autosave := game.peek_save()
		_assert_equal(int(autosave.get("food", {}).get("meals", -1)), game.food_system.meals, "autosave after " + action)
		_dispose(game)


func _protected_win() -> void:
	var game := _recover_changed_primary()
	var external: Array = _disk(game)[game.save_path]
	game.new_wing()
	_write(game.checkpoint_path, '{"version":5}')
	game.begin_shift()
	_assert_equal(game._checkpoint_write, VaultGame.WriteOutcome.REFUSED_NEWER, "newer checkpoint refused")
	_assert_true(game.save_refused_newer, "checkpoint set the shared flag")
	game._finish_win()
	_assert_equal(game._primary_write, VaultGame.WriteOutcome.FAILED, "protected victory save failed")
	_assert_false(game.save_refused_newer or game.outcome_save_refused, "no newer primary refusal")
	_assert_true(game.outcome_save_failed and game.player_orders.outcome_text.text.contains("Win not saved. Retry with MENU → SAVE."), "win explains manual retry")
	_assert_true(external == _disk(game)[game.save_path], "victory left the external save intact")
	_dispose(game)


func _protected_checkpoint_load() -> void:
	var game := _recover_changed_primary()
	var external: Array = _disk(game)[game.save_path]
	_assert_true(game.load_game(game.checkpoint_path), "loaded a separate checkpoint")
	_assert_true(game._protect_external_save, "checkpoint LOAD did not resolve primary conflict")
	_assert_false(game.save_game(false), "automatic primary write still blocked")
	_assert_true(external == _disk(game)[game.save_path], "external primary untouched")
	_assert_true(game.load_game(game.save_path), "explicit primary path loaded")
	_assert_false(game._protect_external_save, "primary LOAD resolved protection")
	_dispose(game)


func _commit() -> void:
	for fault: String in ["write", "newer", "backup"]:
		_checkpoint_retry(fault)


func _checkpoint_retry(fault: String) -> void:
	var game := _seeded()
	var ui := _choose(game)
	ui.briefing_perk_next_button.pressed.emit()
	var path := game.checkpoint_path
	var disk := _disk(game)
	if fault == "write":
		DirAccess.make_dir_absolute(path + ".tmp")
	else:
		_write(path if fault == "newer" else path + ".bak", '{"version":5}')
	var before := _disk(game)
	game._checkpoint_write = VaultGame.WriteOutcome.OK
	game.save_refused_newer = fault == "write"
	ui.briefing_begin_button.pressed.emit()
	ui.briefing_confirm_ok_button.pressed.emit()
	_assert_true(game.user_paused and game.tutorial_open and ui.is_briefing_open() and not ui.is_new_shift_confirm_open(), "checkpoint blocks " + fault)
	_assert_equal(ui.briefing_returning_note.text, CHECKPOINT if fault == "write" else NEWER, "checkpoint feedback")
	_assert_true(before == _disk(game), "refused checkpoint left untouched")
	match fault:
		"write": DirAccess.remove_absolute(path + ".tmp")
		"backup": DirAccess.remove_absolute(path + ".bak")
		"newer": DirAccess.remove_absolute(path)
	game.writes.clear()
	ui.briefing_begin_button.pressed.emit()
	_key(KEY_TAB)
	_key(KEY_ENTER)
	_assert_false(game.user_paused or game.tutorial_open or ui.is_briefing_open(), "committed")
	_assert_equal(game.writes, [path], "one checkpoint and no primary")
	_assert_equal([game.day_cycle.current_day, game.equipped_perk, game.wing_perk, game.food_system.meals], [1, "provisioning", "provisioning", 16], "one perk on Day 1")
	_assert_equal(int(game.peek_save(path).get("wing_seed", -1)), game.wing_seed, "candidate checkpoint")
	_assert_true(disk[game.save_path] == _disk(game)[game.save_path], "primary preserved")
	if fault != "write":
		_dispose(game)
		return
	var load_button := ui.architect_category_rows.menu.get_child(1) as Button
	load_button.pressed.emit()
	_assert_true(game.keep_running and game.wing_seed == 4242, "Day 1 LOAD returns old vault")
	ui = _choose(game)
	var rolled := game.wing_seed
	ui.briefing_begin_button.pressed.emit()
	ui.briefing_confirm_ok_button.pressed.emit()
	game.day_cycle.advance(40.0)
	game.food_system.meals = 0
	load_button.pressed.emit()
	_assert_equal([game.wing_seed, game.keep_running, game.day_cycle.current_day, game.food_system.meals], [rolled, false, 2, 16], "Day 2 LOAD returns new wing")
	_dispose(game)


func _welcome_back_keys(game: Probe, resume: bool) -> void:
	var ui := game.player_orders
	_assert_equal(root.gui_get_focus_owner(), ui.away_resume_button, "WELCOME BACK owns focus")
	for code: Key in [KEY_TAB, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		_key(code)
		_assert_equal(root.gui_get_focus_owner(), ui.away_stay_button, "navigation reaches STAY PAUSED")
		_key(code)
		_assert_equal(root.gui_get_focus_owner(), ui.away_resume_button, "navigation wraps to RESUME VAULT")
	_key(KEY_TAB, true)
	_assert_equal(root.gui_get_focus_owner(), ui.away_stay_button, "reverse wraps to STAY PAUSED")
	if resume:
		_key(KEY_TAB, true)
		_assert_equal(root.gui_get_focus_owner(), ui.away_resume_button, "reverse reaches RESUME VAULT")
	var rolls := game.rolls
	var writes := game.writes.size()
	_key(KEY_ENTER)
	_assert_false(ui.is_away_card_open() or ui.is_new_shift_confirm_open(), "Enter dismisses only WELCOME BACK")
	_assert_equal(game.user_paused, not resume, "Enter activates the focused away action")
	_assert_equal([game.rolls, game.writes.size()], [rolls, writes], "Enter cannot activate a stale switch")


func _away_over_help() -> void:
	var game := _running() as Probe
	var ui := _menu(game)
	ui.open_help()
	_assert_true(ui.is_help_open() and ui.briefing_overlay.visible, "HELP opened during Keep Running")
	game.away_test_cap_override = 2
	game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	game.now += 300
	game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_assert_true(game.away_active() and ui.is_away_card_open(), "replay over HELP")
	_key(KEY_ESCAPE)
	_assert_true(ui.briefing_overlay.visible, "Esc during replay preserves HELP")
	game._advance_away_slice()
	_assert_true(ui.is_away_card_open() and ui.away_title.text == "WELCOME BACK", "WELCOME BACK over HELP")
	_key(KEY_ESCAPE)
	_assert_true(ui.briefing_overlay.visible and ui.is_away_card_open(), "Esc leaves both overlays open")
	_welcome_back_keys(game, false)
	_assert_true(ui.is_help_open() and ui.briefing_overlay.visible, "Enter returns to HELP")
	_key(KEY_ESCAPE)
	_assert_false(ui.is_briefing_open(), "ordinary HELP Esc still closes it")
	_dispose(game)


func _isolation() -> void:
	var game := _running() as Probe
	var ui := _menu(game)
	ui.menu_new_wing_button.pressed.emit()
	_assert_true(game.start_away_catchup(2), "away takes over")
	_assert_false(ui.is_new_shift_confirm_open() or ui.menu_new_wing_button.visible, "replay hides switch")
	ui.briefing_confirm_ok_button.pressed.emit()
	game._advance_away_slice()
	_assert_true(ui.is_away_card_open() and ui.away_title.text == "WELCOME BACK", "return card")
	ui.menu_new_wing_button.pressed.emit()
	_assert_false(ui.is_new_shift_confirm_open() or ui.menu_new_wing_button.visible, "WELCOME BACK blocks switch")
	_welcome_back_keys(game, false)
	# Simulate the kept vault taking over from a pending final confirm.
	_choose(game)
	ui.briefing_begin_button.pressed.emit()
	_assert_true(game.apply_snapshot(game.peek_save()), "vault restored under confirm")
	_assert_true(game.start_away_catchup(2), "away interrupts final confirm")
	_assert_false(ui.is_new_shift_confirm_open() or ui.is_keep_running_switch(), "stale confirm and chooser dismissed")
	game._advance_away_slice()
	_welcome_back_keys(game, true)
	_choose(game)
	var saved := _disk(game)
	game._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_assert_true(saved == _disk(game), "quit from chooser preserves vault")
	var launch := MAIN_SCENE.instantiate() as VaultGame
	PrivateSave.apply(launch)
	launch.save_path = game.save_path
	launch.audio_prefs_path = game.audio_prefs_path
	launch.idle_start_prefs_path = game.idle_start_prefs_path
	root.add_child(launch)
	var card := launch.player_orders
	_assert_true(card.is_briefing_collapsed() and card.is_continue_offered(), "next launch collapsed")
	_assert_equal(card.briefing_returning_note.text, "NEW SHIFT starts a fresh Day 1 wing instead.", "ordinary note")
	_dispose(launch)
	ui.briefing_continue_button.pressed.emit()
	ui.open_help()
	_assert_true(ui.is_help_open() and not ui.is_continue_offered() and not ui.briefing_begin_button.visible, "HELP remains view-only")
	ui.show_briefing(false)
	game.new_wing()
	_assert_true(ui._opening_context == PlayerOrders.Opening.NEW_WING and ui.briefing_load_button.visible and not ui.is_continue_offered(), "ordinary NEW WING")
	game.begin_shift()
	ui.replay_wing()
	_assert_true(ui._opening_context == PlayerOrders.Opening.REPLAY and not ui.briefing_load_button.visible and not ui.is_continue_offered(), "REPLAY unchanged")
	_dispose(game)


# Checkpoints can advance even when the primary write is blocked.
func _slot_files(game: Probe) -> Dictionary:
	var disk := _disk(game)
	var slot := {}
	for suffix: String in ["", ".bak", ".tmp"]:
		var path := game.save_path + suffix
		if disk.has(path):
			slot[path] = disk[path]
	return slot


func _damage_primary(game: Probe, fault: String) -> void:
	var path := game.save_path
	_write(path + ".bak", FileAccess.get_file_as_string(path))
	if fault == "missing":
		_assert_equal(DirAccess.remove_absolute(path), OK, "removed primary")
	else:
		_write(path, '{"version":4}')


func _menu_load(game: Probe) -> void:
	var button := _menu(game).architect_category_rows.menu.get_child(1) as Button
	button.pressed.emit()


func _load_backup(game: Probe) -> void:
	game.food_system.meals = 3
	_menu_load(game)
	_assert_equal(game.status_message, "Wing loaded from the previous intact save.", "backup feedback")
	_assert_equal(game.food_system.meals, 23, "LOAD restored backup meals")
	_assert_true(game.keep_running and game.user_paused, "paused Keep Running vault restored")
	_assert_false(game.away_active() or game.player_orders.is_away_card_open(), "no immediate away replay")


func _protected_backup(fault: String) -> Probe:
	var game := _seeded(6)
	game.food_system.meals = 23
	game.keep_running_seconds = 39.5
	var ui := _choose(game)
	_damage_primary(game, fault)
	var before := _slot_files(game)
	ui.briefing_continue_button.pressed.emit()
	_assert_true(ui.return_to_vault_button.is_visible_in_tree() and ui.briefing_continue_button.disabled, "CONTINUE blocked")
	ui.return_to_vault_button.pressed.emit()
	_assert_true(game._protect_external_save and not ui.is_briefing_open(), "RETURN TO VAULT protects the slot")
	_load_backup(game)
	_assert_equal([game.wing_seed, game.sublevel, game.keep_running_day(), game.keep_running_seconds], [4242, 6, 8, 39.5], "restored departure")
	_assert_true(game._protect_external_save, "backup LOAD keeps protection")
	_assert_true(before == _slot_files(game), "return and backup LOAD leave slot untouched")
	return game


func _protected_backup_autosave(fault: String, action: String) -> void:
	var game := _protected_backup(fault)
	var before := _slot_files(game)
	match action:
		"close":
			game._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
		"suspend":
			game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		"away settlement":
			game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
			_assert_equal(game._primary_write, VaultGame.WriteOutcome.FAILED, "pause write blocked")
			_assert_true(before == _slot_files(game), "pause preserved slot")
			# Settlement must attempt its own write, independently of the pause result.
			game._primary_write = VaultGame.WriteOutcome.NONE
			game.now += 300
			game.away_test_cap_override = 2
			game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
			_assert_true(game.away_active(), "resume started replay")
			game._advance_away_slice()
			_assert_true(not game.away_active() and game.player_orders.is_away_card_open(), "away replay settled")
		"day rollover":
			game.toggle_pause()
			game.step_simulation(0.6)
			_assert_equal(game.keep_running_day(), 9, "crossed Keep Running midnight")
	_assert_equal(game._primary_write, VaultGame.WriteOutcome.FAILED, action + " write blocked")
	_assert_true(before == _slot_files(game), action + " preserved primary, backup and temporary file bytes and mtimes")
	_dispose(game)


func _unprotected_backup(fault: String) -> void:
	var game := _running() as Probe
	game.food_system.meals = 23
	_assert_true(game.save_game(), "saved unprotected vault")
	_damage_primary(game, fault)
	var before := _slot_files(game)
	_assert_false(game._protect_external_save, "ordinary slot starts unprotected")
	_load_backup(game)
	_assert_false(game._protect_external_save, "backup LOAD stays unprotected")
	_assert_true(before == _slot_files(game), "LOAD alone did not repair the primary")
	game.food_system.meals = 31
	game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_assert_equal(game._primary_write, VaultGame.WriteOutcome.OK, "automatic repair succeeded")
	_assert_equal(int(game.peek_switch_primary().get("food", {}).get("meals", -1)), 31, "repaired primary has latest stores")
	_dispose(game)


func _backup_manual_save(fault: String) -> void:
	var game := _protected_backup(fault)
	var before := _slot_files(game)
	var button := _menu(game).architect_category_rows.menu.get_child(0) as Button
	game.food_system.meals = 41
	var temporary := game.save_path + ".tmp"
	_assert_equal(DirAccess.make_dir_absolute(temporary), OK, "block temporary file")
	button.pressed.emit()
	_assert_equal(game._primary_write, VaultGame.WriteOutcome.FAILED, "manual SAVE failed")
	_assert_true(game._protect_external_save, "failed SAVE keeps protection")
	_assert_equal(DirAccess.remove_absolute(temporary), OK, "unblock temporary file")
	_assert_true(before == _slot_files(game), "failed SAVE preserved slot")
	button.pressed.emit()
	_assert_equal(game._primary_write, VaultGame.WriteOutcome.OK, "manual retry succeeded")
	_assert_false(game._protect_external_save, "successful SAVE clears protection")
	_assert_equal(int(game.peek_switch_primary().get("food", {}).get("meals", -1)), 41, "manual SAVE replaced primary")
	game.food_system.meals = 42
	game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_assert_equal(game._primary_write, VaultGame.WriteOutcome.OK, "next autosave succeeded")
	_assert_equal(int(game.peek_switch_primary().get("food", {}).get("meals", -1)), 42, "autosave updated primary")
	_dispose(game)


func _backup_external_load(fault: String) -> void:
	var game := _protected_backup(fault)
	var external := game.create_snapshot()
	external.food.meals = 57
	_assert_true(game.save_load.save_snapshot(external, game.save_path).ok, "installed external primary")
	_assert_true(game._protect_external_save, "protected until explicit LOAD")
	_menu_load(game)
	_assert_equal(game.status_message, "Wing loaded.", "primary feedback")
	_assert_equal(game.food_system.meals, 57, "loaded external primary")
	_assert_false(game._protect_external_save, "primary LOAD clears protection")
	_dispose(game)


func _day_one_replacement() -> void:
	var game := _seeded()
	var ui := _choose(game)
	var departure := _slot_files(game)
	var candidate := game.wing_seed
	_assert_true(candidate > 0 and candidate != 4242, "new candidate seed")
	_assert_equal(game.sublevel, 4, "candidate sublevel")
	ui.briefing_begin_button.pressed.emit()
	ui.briefing_confirm_ok_button.pressed.emit()
	_assert_true(departure == _slot_files(game), "START NEW SHIFT preserved old primary")
	var checkpoint := game.peek_save(game.checkpoint_path)
	_assert_equal(int(checkpoint.get("wing_seed", -1)), candidate, "checkpoint belongs to candidate")
	_assert_equal(int(checkpoint.get("sublevel", {}).get("level", -1)), 4, "checkpoint sublevel")
	_assert_equal(int(checkpoint.get("day", {}).get("current_day", -1)), 1, "checkpoint on Day 1")
	var original: Array = _disk(game).get(game.checkpoint_path, [])
	_assert_false(original.is_empty(), "checkpoint file written")
	game.food_system.meals = 29
	var button := _menu(game).architect_category_rows.menu.get_child(0) as Button
	button.pressed.emit()
	_assert_equal(game._primary_write, VaultGame.WriteOutcome.OK, "Day 1 MENU SAVE succeeded")
	_assert_equal(int(game.peek_switch_primary().get("wing_seed", -1)), candidate, "primary replaced on Day 1")
	game.food_system.meals = 2
	_menu_load(game)
	_assert_equal([game.wing_seed, game.sublevel, game.day_cycle.current_day, game.keep_running, game.food_system.meals], [candidate, 4, 1, false, 29], "LOAD restored saved Day 1 candidate")
	_assert_true(original == _disk(game).get(game.checkpoint_path), "Day 1 checkpoint bytes and mtime unchanged")
	_dispose(game)
