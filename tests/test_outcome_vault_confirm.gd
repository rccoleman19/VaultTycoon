extends "res://tests/reclaimer_base.gd"

const NEW_WIN := "Start a new wing?\nWING 05-1092 · DAY 7 · SHIFT WON\nThis saved win can still KEEP RUNNING.\nLOAD brings it back until SAVE or Day 2."
const REPLAY_WIN := "Replay this wing?\nWING 05-1092 · DAY 7 · SHIFT WON\nYou can still KEEP RUNNING.\nAfter BEGIN, use MENU → LOAD\nbefore SAVE or Day 2 replaces your save."
const NEW_LIVE := "Start a new wing?\nWING 05-1092 · DAY 12345 · KEEP RUNNING\nLOAD can bring this vault back.\nSAVE or Day 2 replaces your save."
const REPLAY_LIVE := "Replay this wing?\nWING 05-1092 · DAY 12345 · KEEP RUNNING\nAfter BEGIN, return with MENU → LOAD.\nSAVE or Day 2 replaces your save."
const CHANGED := "The save changed or is unavailable. Choose again."


# Count discarded rolls and identical rewrites too, even when the resulting bytes match.
class Probe extends VaultGame:
	var rolls := 0
	var loads := 0
	var starts := 0
	var begins := 0
	var writes: Array[String] = []

	func roll_wing_seed() -> int:
		rolls += 1
		return super.roll_wing_seed()

	func save_game(show_message := true, path := "") -> bool:
		writes.append(save_path if path == "" else path)
		return super.save_game(show_message, path)

	func load_game(path := "", expected: Dictionary = {}) -> bool:
		loads += 1
		return super.load_game(path, expected)

	func begin_shift() -> void:
		begins += 1
		super.begin_shift()

	func reset_counts() -> void:
		rolls = 0
		loads = 0
		starts = 0
		begins = 0
		writes.clear()


func _run() -> void:
	root.size = Vector2i(1280, 720)
	for kind: String in ["win", "loaded win", "running loss"]:
		await _run_frame_case(kind + " • cancel, input, copy and geometry", _cancel_cycles.bind(kind))
		for replay: bool in [false, true]:
			var action := "REPLAY WING" if replay else "NEW WING"
			await _run_frame_case(kind + " • " + action + " and LOAD", _transition.bind(kind, replay))
	_run_case("other wing, damaged primary, backup recovery and legacy seed", _other_saves)
	_run_case("ordinary losses over empty and protected slots, resumable recap", _ordinary)
	_run_case("missing, corrupt, newer, in progress and lost saves", _negative)
	_run_case("a saved Keep Running death recap or loss is not live", _interrupted_saves)
	_run_case("replacement, changed contents, and another explicit confirmation", _refresh)
	_run_case("unavailable or unprotected save aborts, fresh press rechecks", _abort)
	await _run_frame_case("Keep Running loss shows a temporary warning above the backdrop", _loss_abort)
	_run_case("BEGIN SHIFT checkpoint and Day 2 replacement", _replacement)
	_run_case("away takeover clears the confirmation and owns input", _away_takeover)
	_run_case("launch NEW SHIFT and MENU SAVE & CHOOSE remain independent", _other_confirms)
	_finish_suite("OUTCOME VAULT CONFIRM")


func _launch(saved := {}) -> Probe:
	var scene := MAIN_SCENE.instantiate()
	scene.set_script(Probe)
	var game := scene as Probe
	game.tree_exiting.connect(func() -> void:
		for path: String in [game.records_path, game.best_path, game.audio_prefs_path]:
			_remove_test_save(path), CONNECT_ONE_SHOT)
	PrivateSave.apply(game)
	game.records_path = game.save_path + ".records"
	game.best_path = game.save_path + ".best"
	game.audio_prefs_path = game.save_path + ".cfg"
	game.idle_start_prefs_path = game.audio_prefs_path
	game.set_away_clock(func() -> int: return 1_800_000_000)
	if not saved.is_empty():
		_assert_true((game.get_node("SaveLoad") as SaveLoad).save_snapshot(saved, game.save_path).ok, "private launch save")
	game.game_started.connect(func() -> void: game.starts += 1)
	root.add_child(game)
	game.set_process(false)
	return game


func _win(seed_value := 4242, level := 5) -> Probe:
	var game := _launch()
	game.new_game(false, seed_value, level)
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 100.0, "current_day": 3, "completed": false})
	game.breach_system.advance(0.0, 100.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	_calm(game)
	game.step_simulation(1.0)
	_assert_true(game.can_keep_running() and game.player_orders.outcome_panel.visible, "real Day 7 win")
	_assert_equal(game.peek_save().get("outcome"), "win", "win autosaved")
	game.reset_counts()
	return game


func _kill(resident: VaultResident) -> void:
	resident.needs.food = 0.0
	resident.needs.rest = 100.0
	resident.needs.mood = 100.0
	resident.needs.health = 0.2
	resident.advance_needs(VaultGame.SIMULATION_TICK / DayCycle.SECONDS_PER_DAY, true, false)


func _lose(game: Probe) -> void:
	for resident: VaultResident in game.residents.duplicate():
		_kill(resident)
	_assert_equal(game.outcome, "loss", "terminal loss")


func _live(game: Probe) -> void:
	_assert_true(game.start_keep_running(), "continue win")
	game.keep_running_seconds = (12345 - 8) * 40.0 - 0.5
	game._advance_keep_running(1.0)
	_assert_true(game.peek_save().has("keep_running"), "live vault autosaved")


func _outcome(kind: String) -> Probe:
	var game := _win()
	if kind == "loaded win":
		game.new_game(false, 123)
		_assert_true(game.load_game() and game.can_keep_running(), "LOAD returns saved win")
	elif kind == "running loss":
		_live(game)
		game.keep_running_seconds += 40.0
		_lose(game)
		_assert_equal(game.keep_running_day(), 12346, "loss day differs from saved day")
	game.simulation_speed = 3
	game.player_orders.refresh()
	game.reset_counts()
	return game


func _disk(game: Probe) -> Dictionary:
	var files := {}
	for base: String in [game.save_path, game.checkpoint_path, game.records_path, game.best_path, game.audio_prefs_path]:
		for suffix: String in ["", ".bak", ".tmp"]:
			var path := base + suffix
			if FileAccess.file_exists(path):
				files[path] = FileAccess.get_file_as_bytes(path)
	return files


func _write(path: String, value: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(value)
	file.close()


func _button(ui: PlayerOrders, replay: bool) -> Button:
	for button: Button in ui._outcome_legacy_row.get_children():
		if button.text == ("REPLAY WING" if replay else "NEW WING"):
			return button
	return null


func _key(code: Key, shift := false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		event.shift_pressed = shift
		root.push_input(event)
		if pressed and code == KEY_ESCAPE:
			_assert_true(root.is_input_handled(), "Esc consumed")


func _click(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		root.push_input(event, true)


func _dialog(ui: PlayerOrders, replay: bool, copy: String) -> void:
	_assert_true(ui.outcome_panel.is_visible_in_tree() and ui.is_briefing_open(), "outcome stays under modal")
	_assert_true(ui.briefing_confirm_panel.is_visible_in_tree() and not ui.briefing_panel.visible, "only confirm visible on briefing overlay")
	_assert_equal(ui.briefing_overlay.get_index(), ui.outcome_panel.get_index() + 1, "directly above outcome")
	_assert_true(ui.away_panel.get_index() > ui.briefing_overlay.get_index(), "away card above confirmation")
	_assert_equal(ui.briefing_confirm_label.text, copy, "saved identity and recovery instructions")
	_assert_equal(ui.briefing_confirm_ok_button.text, "REPLAY WING" if replay else "START NEW WING", "action")
	_assert_equal(ui.briefing_confirm_cancel_button.text, "CANCEL [ESC]", "cancel label")
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_cancel_button, "safe default")


func _closed(ui: PlayerOrders, index: int) -> void:
	_assert_false(ui.is_new_shift_confirm_open(), "dialog closed")
	_assert_equal(ui.briefing_overlay.get_index(), index, "original layer")
	_assert_true(ui._pending_outcome_button == null and ui._outcome_snapshot.is_empty() and ui._briefing_original_index == -1, "pending state cleared")


func _fits(ui: PlayerOrders, lines: int) -> void:
	var panel := ui.briefing_confirm_panel.get_global_rect()
	_assert_true(Rect2(0, 0, 1280, 720).encloses(panel), "dialog on screen")
	_assert_true(absf(panel.get_center().y - 360.0) <= 1.0, "vertically centered")
	_assert_equal(ui.briefing_confirm_label.get_line_count(), lines, "no extra wrapping")
	_assert_equal(ui.briefing_confirm_label.get_visible_line_count(), lines, "every line visible")
	for control: Control in [ui.briefing_confirm_label, ui.briefing_confirm_cancel_button, ui.briefing_confirm_ok_button]:
		_assert_true(control.is_visible_in_tree() and panel.encloses(control.get_global_rect()), "content inside dialog")
		_assert_true(control.size.x >= control.get_combined_minimum_size().x, "no horizontal clipping")


func _state(game: Probe) -> Array:
	var ui := game.player_orders
	return [game.wing_seed, game.sublevel, game.outcome, game.ended, game.keep_running, game.keep_running_seconds,
		game.simulation_speed, game.user_paused, game.tutorial_open, game._protect_external_save,
		ui._opening_context, ui._launch_offer, ui._saving_to_switch, ui._continue_snapshot.duplicate(true),
		game.rolls, game.loads, game.starts, game.begins, game.writes.duplicate()]


func _cancel_cycles(kind: String) -> void:
	var game := _outcome(kind)
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	var live := kind == "running loss"
	for path: String in [game.save_path, game.checkpoint_path]:
		_write(path + ".tmp", "pending")
		_write(path + ".bak", FileAccess.get_file_as_string(path))
	await _layout()
	for replay: bool in [false, true, false, true]:
		var button := _button(ui, replay)
		var before := _state(game)
		var disk := _disk(game)
		var copy := REPLAY_WIN if replay else NEW_WIN
		if live:
			copy = REPLAY_LIVE if replay else NEW_LIVE
		_click(button.get_global_rect().get_center())
		await _layout()
		_dialog(ui, replay, copy)
		_fits(ui, 5 if replay and not live else 4)
		_button(ui, not replay).pressed.emit()
		_click(Vector2(10, 10))
		_click(ui._outcome_legacy_row.get_child(0).get_global_rect().get_center())
		_dialog(ui, replay, copy)
		for code: Key in [KEY_TAB, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			_key(code)
			_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_ok_button, "navigate to action")
			_key(code)
			_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_cancel_button, "wrap to Cancel")
		_key(KEY_TAB, true)
		_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_ok_button, "reverse wrap")
		_key(KEY_TAB, true)
		_key(KEY_SPACE)
		_key(KEY_P)
		_assert_false(ui.is_work_priorities_open(), "gameplay shortcuts blocked")
		_dialog(ui, replay, copy)
		_assert_equal(_state(game), before, "opening and navigation preserve state")
		_key(KEY_ENTER if replay else KEY_ESCAPE)
		_closed(ui, index)
		_assert_equal(root.gui_get_focus_owner(), button, "focus restored to invoking action")
		_assert_true(ui.outcome_panel.visible and not ui.is_briefing_open(), "outcome restored")
		_assert_equal(ui.keep_running_button.is_visible_in_tree() and game.can_keep_running(), not live, "win can still continue")
		_assert_equal(_state(game), before, "cancel preserves outcome, speed, pause and counters")
		_assert_true(disk == _disk(game), "all private files and sidecars identical")
	_button(ui, true).pressed.emit()
	await _layout()
	var muted := game.vault_audio.muted
	_key(KEY_M)
	_assert_equal(game.vault_audio.muted, not muted, "global mute")
	_key(KEY_M)
	_click(ui.briefing_confirm_cancel_button.get_global_rect().get_center())
	_closed(ui, index)
	_assert_equal(root.gui_get_focus_owner(), ui.outcome_replay_button, "pointer Cancel restores replay")
	_dispose(game)


func _opening(game: Probe, replay: bool, seed_before: int, level: int, deepest: int) -> void:
	var ui := game.player_orders
	_assert_true(game.tutorial_open and ui.briefing_panel.is_visible_in_tree() and not ui.outcome_panel.visible, "opening briefing")
	_assert_equal(ui.briefing_begin_button.text, "BEGIN SHIFT", "no launch offer")
	_assert_equal(ui.briefing_load_button.is_visible_in_tree(), not replay, "LOAD only on NEW WING")
	_assert_false(ui.is_new_shift_confirm_open(), "no confirmation left")
	_assert_equal([game.starts, game.begins, game.loads, game.writes], [1, 0, 0, []], "one opening, no BEGIN, LOAD or save")
	_assert_equal(game.rolls, 0 if replay else 1, "only NEW WING rolls once")
	_assert_equal(game.sublevel, level if replay else deepest, "replay level or deepest unlocked")
	_assert_equal(game.wing_seed == seed_before, replay, "only replay preserves seed")


func _transition(kind: String, replay: bool) -> void:
	var game := _outcome(kind)
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	var disk := _disk(game)
	var protected_save := game.peek_save()
	await _layout()
	_click(_button(ui, replay).get_global_rect().get_center())
	await _layout()
	_assert_true(ui.is_new_shift_confirm_open(), "pointer opens confirmation")
	_click(ui.briefing_confirm_ok_button.get_global_rect().get_center())
	_closed(ui, index)
	_opening(game, replay, 4242, 5, 4)
	_assert_true(disk == _disk(game), "no immediate writes")
	if replay:
		ui.briefing_begin_button.pressed.emit()
		_assert_equal(game.writes, [game.checkpoint_path], "BEGIN writes checkpoint alone")
		_assert_true(_disk(game)[game.save_path] == disk[game.save_path], "primary still available")
		ui._set_architect_tab("menu")
		(ui.architect_category_rows.menu.get_child(1) as Button).pressed.emit()
	else:
		ui.briefing_load_button.pressed.emit()
	_assert_equal([game.loads, game.wing_seed, game.sublevel], [1, 4242, 5], "LOAD restores original wing")
	if kind == "running loss":
		_assert_true(game.keep_running and not game.ended and game.keep_running_day() == 12345, "live save restored")
	else:
		_assert_true(game.can_keep_running() and ui.keep_running_button.is_visible_in_tree(), "saved win restored")
	_assert_true(game.peek_save() == protected_save, "LOAD did not replace save")
	_dispose(game)


func _other_saves() -> void:
	var game := _win()
	_live(game)
	var live := game.peek_save()
	_dispose(game)
	game = _win(1234, 6)
	var ui := game.player_orders
	_assert_true(game.save_load.save_snapshot(live, game.save_path + ".bak").ok, "private backup")
	_write(game.save_path, "null")
	_assert_true(game.peek_switch_primary().is_empty() and game.peek_save() == live, "LOAD recovers other wing")
	var disk := _disk(game)
	for replay: bool in [false, true]:
		_button(ui, replay).pressed.emit()
		_dialog(ui, replay, REPLAY_LIVE if replay else NEW_LIVE)
		if replay:
			ui.briefing_confirm_ok_button.pressed.emit()
			_opening(game, true, 1234, 6, 5)
		else:
			ui.cancel_new_shift()
		_assert_true(_disk(game) == disk, "backup recovery is read-only")
	_dispose(game)
	game = _win(0, 7)
	ui = game.player_orders
	_assert_false(ui.outcome_replay_button.is_visible_in_tree(), "legacy wing has no REPLAY")
	_button(ui, false).pressed.emit()
	_dialog(ui, false, NEW_WIN.replace("05-1092", "07"))
	ui.cancel_new_shift()
	_dispose(game)


func _ordinary() -> void:
	for stale: bool in [false, true]:
		var game := _win() if stale else _launch()
		if stale:
			_live(game)
		for replay: bool in [true, false]:
			game.new_game(false, 333, 6)
			game.begin_shift()
			_lose(game)
			_assert_equal(game.peek_save().has("keep_running"), stale, "stale protected primary or empty")
			game.reset_counts()
			_button(game.player_orders, replay).pressed.emit()
			_opening(game, replay, 333, 6, 4 if stale else 7)
		_dispose(game)
	var game := _win()
	_live(game)
	_kill(game.residents[0])
	var ui := game.player_orders
	_assert_equal(game.outcome, "death", "resumable recap")
	_assert_false(ui._outcome_legacy_row.visible or ui.is_new_shift_confirm_open(), "recap has no exit row")
	_assert_true(ui.outcome_resume_button.is_visible_in_tree(), "continue with survivors")
	ui.outcome_resume_button.pressed.emit()
	_assert_true(game.keep_running and not ui.outcome_panel.visible and not ui.is_briefing_open(), "recap resumes")
	_dispose(game)


func _replace(game: Probe, kind: String) -> void:
	_remove_test_save(game.save_path)
	match kind:
		"missing": pass
		"corrupt": _write(game.save_path, "null")
		"invalid": _write(game.save_path, '{"version":4,"game":{"ended":true,"outcome":"win"}}')
		"newer": _write(game.save_path, '{"version":5}')
		"progress", "loss":
			var other := _launch()
			other.begin_shift()
			if kind == "loss":
				_lose(other)
			_assert_true(game.save_load.save_snapshot(other.create_snapshot(), game.save_path).ok, "replacement")
			_assert_equal(game.peek_save().get("outcome"), "loss" if kind == "loss" else "", "valid ordinary save")
			_dispose(other)


func _negative() -> void:
	for kind: String in ["missing", "corrupt", "invalid", "newer", "progress", "loss"]:
		for replay: bool in [false, true]:
			var game := _win()
			_replace(game, kind)
			var disk := _disk(game)
			_button(game.player_orders, replay).pressed.emit()
			_opening(game, replay, 4242, 5, 4)
			_assert_true(_disk(game) == disk, kind + " left untouched")
			_dispose(game)


func _interrupted_saves() -> void:
	var other := _win()
	_live(other)
	for kind: String in ["death", "loss"]:
		if kind == "death":
			_kill(other.residents[0])
		else:
			_assert_true(other.resume_after_death(), "continue with survivors")
			for resident: VaultResident in other.residents.slice(1):
				_kill(resident)
		var game := _win()
		_assert_true(game.save_load.save_snapshot(other.create_snapshot(), game.save_path).ok, "save interrupted vault")
		var saved := game.peek_save()
		_assert_true(saved.has("keep_running") and saved.get("outcome") == kind, "LOAD accepts " + kind)
		var replay := kind == "death"
		_button(game.player_orders, replay).pressed.emit()
		_opening(game, replay, 4242, 5, 4)
		_dispose(game)
	_dispose(other)


func _refresh() -> void:
	var game := _win()
	_live(game)
	var live := game.peek_save()
	_dispose(game)
	game = _win(1234, 6)
	game._protect_external_save = true
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	_button(ui, true).pressed.emit()
	_dialog(ui, true, REPLAY_WIN.replace("05-1092", "06-04D2"))
	_assert_true(game.save_load.save_snapshot(live, game.save_path).ok, "external live vault")
	for change: String in ["other wing", "same wing and day", "salvage only"]:
		if change == "same wing and day":
			live.keep_running.seconds += 0.25
			_assert_true(game.save_load.save_snapshot(live, game.save_path).ok, "fractional change")
		elif change == "salvage only":
			live.food.salvage += 1
			_assert_true(game.save_load.save_snapshot(live, game.save_path).ok, "inventory change at the same instant")
			_assert_true(game.peek_save() == live, "LOAD accepts the changed inventory")
		var disk := _disk(game)
		_key(KEY_TAB)
		_key(KEY_ENTER)
		_dialog(ui, true, REPLAY_LIVE)
		_assert_true(game._protect_external_save, "refresh preserves external save protection")
		_assert_equal([game.starts, game.rolls, game.writes], [0, 0, []], change + " requires new consent")
		_assert_true(disk == _disk(game), "refresh is read-only")
	_key(KEY_TAB)
	_key(KEY_ENTER)
	_closed(ui, index)
	_opening(game, true, 1234, 6, 5)
	_assert_true(game._protect_external_save, "confirm preserves external save protection")
	_dispose(game)


func _abort() -> void:
	for kind: String in ["missing", "corrupt", "invalid", "newer", "progress", "loss"]:
		var game := _win()
		var ui := game.player_orders
		var index := ui.briefing_overlay.get_index()
		var replay := kind in ["missing", "invalid", "progress"]
		var button := _button(ui, replay)
		var grade := ui.outcome_grade.text
		var before := _state(game)
		button.pressed.emit()
		_replace(game, kind)
		var disk := _disk(game)
		ui.briefing_confirm_ok_button.pressed.emit()
		_closed(ui, index)
		_assert_equal(_state(game), before, kind + " aborts departure")
		_assert_true(ui.outcome_panel.visible and not ui.is_briefing_open(), "back on outcome")
		_assert_equal(root.gui_get_focus_owner(), button, "abort focus")
		ui.refresh()
		_assert_equal(game.status_message, CHANGED, "changed save warning")
		_assert_true(ui.tool_status.is_visible_in_tree() and CHANGED in ui.tool_status.text, "warning displayed")
		_assert_equal(ui.outcome_grade.text, grade, "win keeps its crew rating")
		_assert_true(disk == _disk(game), "no recovery writes")
		button.pressed.emit()
		_opening(game, replay, 4242, 5, 4)
		_dispose(game)


func _loss_abort() -> void:
	var game := _outcome("running loss")
	game._protect_external_save = true
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	var cause := ui.outcome_grade.text
	var recap := ui.outcome_text.text
	var live := game.peek_save()
	_assert_true(cause.begins_with("LIKELY CAUSE"), "loss has a cause to restore")
	for replay: bool in [false, true]:
		var button := _button(ui, replay)
		var before := _state(game)
		button.pressed.emit()
		_dialog(ui, replay, REPLAY_LIVE if replay else NEW_LIVE)
		_replace(game, "missing")
		var disk := _disk(game)
		ui.briefing_confirm_ok_button.pressed.emit()
		ui.refresh()
		await _layout()
		_closed(ui, index)
		_assert_equal(_state(game), before, "loss abort preserves state and external save protection")
		_assert_true(_disk(game) == disk, "loss abort leaves the missing save untouched")
		_assert_equal(root.gui_get_focus_owner(), button, "loss abort restores focus")
		_assert_equal(game.status_message, CHANGED, "loss retains status feedback")
		var warning := ui.outcome_grade
		_assert_true(ui._outcome_backdrop.is_visible_in_tree(), "loss backdrop visible")
		_assert_equal(ui.outcome_panel.get_parent(), ui._outcome_backdrop.get_parent(), "panel and backdrop are siblings")
		_assert_true(ui.outcome_panel.get_index() > ui._outcome_backdrop.get_index(), "panel draws above backdrop")
		_assert_true(ui.outcome_panel.is_ancestor_of(warning) and warning.is_visible_in_tree(), "warning visible inside outcome")
		_assert_equal(warning.text, CHANGED, "exact loss warning")
		_assert_true(ui.outcome_panel.get_global_rect().encloses(warning.get_global_rect()), "warning fits in panel")
		_assert_true(Rect2(0, 0, 1280, 720).encloses(warning.get_global_rect()), "warning on screen")
		_assert_equal(warning.get_visible_line_count(), warning.get_line_count(), "warning fully visible")
		_assert_equal(ui.outcome_text.text, recap, "loss recap intact")
		_assert_true(game.save_load.save_snapshot(live, game.save_path).ok, "restore private live save")
		if replay:
			button.pressed.emit()
			_dialog(ui, replay, REPLAY_LIVE)
			ui.cancel_new_shift()
			ui.refresh()
			_assert_true(game._protect_external_save, "cancel preserves external save protection")
		else:
			game._process(5.0)
		_assert_equal(warning.text, cause, "next action or status expiry restores the loss cause")
		_assert_true(warning.is_visible_in_tree(), "restored cause visible")
	_dispose(game)


func _replacement() -> void:
	var game := _outcome("running loss")
	var ui := game.player_orders
	var disk := _disk(game)
	_button(ui, false).pressed.emit()
	ui.briefing_confirm_ok_button.pressed.emit()
	_opening(game, false, 4242, 5, 4)
	var rolled := game.wing_seed
	ui.briefing_begin_button.pressed.emit()
	_assert_equal(game.writes, [game.checkpoint_path], "Day 1 checkpoint only")
	_assert_true(_disk(game)[game.save_path] == disk[game.save_path], "live vault preserved")
	_assert_equal(game.peek_save(game.checkpoint_path).get("wing_seed"), rolled, "checkpoint belongs to new wing")
	game.day_cycle.advance(40.0)
	_assert_equal(game.writes, [game.checkpoint_path, game.checkpoint_path, game.save_path], "Day 2 replaces primary")
	_assert_true(game.load_game(), "LOAD after replacement")
	_assert_equal([game.wing_seed, game.day_cycle.current_day, game.keep_running], [rolled, 2, false], "new wing restored")
	_dispose(game)


func _away_takeover() -> void:
	var game := _outcome("running loss")
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	var before := _state(game)
	_button(ui, false).pressed.emit()
	_dialog(ui, false, NEW_LIVE)
	ui._show_away_card()
	_closed(ui, index)
	_assert_true(ui.is_away_card_open() and not ui.briefing_overlay.visible, "only away card owns input")
	for replay: bool in [false, true]:
		_button(ui, replay).pressed.emit()
		_closed(ui, index)
	_assert_equal(_state(game), before, "no actions during away modal")
	_dispose(game)


func _other_confirms() -> void:
	var game := _win()
	var saved := game.peek_save()
	_dispose(game)
	game = _launch(saved)
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	ui.briefing_begin_button.pressed.emit()
	_assert_equal(ui.briefing_confirm_label.text, "Start a new shift?\nYour Day 7 win can still keep running.", "launch copy")
	_assert_equal(ui.briefing_confirm_ok_button.text, "START NEW SHIFT", "launch action")
	_key(KEY_ESCAPE)
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_begin_button, "launch cancel")
	ui.briefing_continue_button.pressed.emit()
	_button(ui, false).pressed.emit()
	_key(KEY_ESCAPE)
	_closed(ui, index)
	ui.keep_running_button.pressed.emit()
	ui.refresh()
	ui._set_architect_tab("menu")
	ui.menu_new_wing_button.pressed.emit()
	_assert_equal(ui.briefing_confirm_label.text, "Choose another wing?\nSave 05-1092 · DAY 8 first.\nThis updates your only save.\nYou can return before the new wing saves.", "switch copy")
	_assert_equal(ui.briefing_confirm_ok_button.text, "SAVE & CHOOSE", "switch action")
	_key(KEY_ESCAPE)
	_assert_equal(root.gui_get_focus_owner(), ui.menu_new_wing_button, "switch cancel")
	ui.menu_new_wing_button.pressed.emit()
	ui.briefing_confirm_ok_button.pressed.emit()
	_assert_true(ui.is_keep_running_switch() and ui.is_continue_offered(), "verified vault on chooser")
	ui.briefing_continue_button.pressed.emit()
	_assert_true(game.keep_running and game.wing_seed == 4242, "return to running vault")
	_dispose(game)
