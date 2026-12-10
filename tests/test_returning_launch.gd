extends "res://tests/test_runner.gd"

# RETURNING LAUNCH: the launch card for a player with a save is short (saved wing, CONTINUE,
# NEW SHIFT, BRIEFING ▸), LOAD is not duplicated, the steppers keep the opening context they were
# opened with, and a first launch with no save looks exactly as before.

const T0 := 1_700_000_000
const AWAY := 11_520  # 3h 12m
const SAVE := "user://returning_launch_save.json"
const CHECKPOINT := "user://returning_launch_checkpoint.json"
const RECORDS := "user://returning_launch_records.json"
const SEED := 0x0777

var _focus_log: Array[String] = []


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_clear()
	await _frame_case("no save: the first-launch briefing's layout and buttons are unchanged", _test_no_save_layout)
	await _frame_case("returning card: collapsed and measurably smaller; BRIEFING ▸ expands and folds it", _test_collapsed_card)
	await _frame_case("returning card: the longest summary and note read in full at 1280x720", _test_longest_text)
	await _frame_case("returning card: Tab visits CONTINUE, NEW SHIFT, BRIEFING ▸, steppers, never a hidden LOAD", _test_focus_traversal)
	await _frame_case("real perk and sublevel input at launch keep CONTINUE, LOAD hidden, expansion and the save", _test_launch_steppers)
	await _frame_case("a real REPLAY keeps CONTINUE and LOAD away through both steppers; NEW WING is a full briefing", _test_replay_and_new_wing)
	await _frame_case("HELP mid-run is the full briefing even with a save on disk", _test_help_full)
	await _frame_case("a failed CONTINUE (save gone or bad) restores the full first-launch briefing", _test_failed_continue)
	await _frame_case("the launch matrix: absent, invalid, in progress, won, KEEP RUNNING, death recap, loss, backup", _test_matrix)
	await _frame_case("the NEW SHIFT confirm's longest copy fits as two clean lines; expansion survives Cancel", _test_confirm_copy)
	_clear()
	print("")
	if _failure_count == 0:
		print("RETURNING LAUNCH TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("RETURNING LAUNCH TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _frame_case(case_name: String, test: Callable) -> void:
	_case_count += 1
	_current_case = case_name
	var before := _failure_count
	print("[TEST] %s" % case_name)
	await test.call()
	if before == _failure_count:
		print("[PASS] %s" % case_name)
	else:
		_failed_case_count += 1


func _layout() -> void:
	for frame in 4:
		await process_frame


func _clear() -> void:
	for path: String in [SAVE, CHECKPOINT, RECORDS]:
		_remove_test_save(path)


func _launch(now := T0 + AWAY) -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	game.set_away_clock(func() -> int: return now)
	game.save_path = SAVE
	game.checkpoint_path = CHECKPOINT
	game.away_ticks_per_frame = 400
	root.add_child(game)
	game.set_process(false)
	return game


func _to_win(game: VaultGame) -> void:
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	game.step_simulation(1.0)


# Writes one kind of save to SAVE (or nothing / garbage); returns what it wrote.
func _write_fixture(kind: String) -> void:
	_clear()
	if kind == "absent":
		return
	if kind == "invalid":
		_write(SAVE, "{not json")
		return
	var game := _launch(T0)
	match kind:
		"progress":
			game.begin_shift()
			game.step_simulation(5.0)
		"won":
			_to_win(game)
		"kr", "backup":
			_to_win(game)
			_assert_true(game.start_keep_running(), "fixture starts KEEP RUNNING")
			for resident: VaultResident in game.residents:
				resident.needs.food = 100.0
				resident.needs.mood = 100.0
			game.food_system.meals = 200
			game.keep_running_seconds = 2.0 * DayCycle.SECONDS_PER_DAY + 10.0
		"death", "loss":
			game.begin_shift()
			game.step_simulation(1.0)
			for resident: VaultResident in (game.residents.slice(0, 1) if kind == "death" else game.residents.duplicate()):
				resident.needs.food = 0.0
				resident.needs.rest = 100.0
				resident.needs.mood = 100.0
				resident.needs.health = 0.2
				resident.advance_needs(VaultGame.SIMULATION_TICK / DayCycle.SECONDS_PER_DAY, true, false)
			game.step_simulation(VaultGame.SIMULATION_TICK)
	_assert_true(game.save_game(false), "%s fixture saves" % kind)
	_dispose(game)
	if kind == "backup":
		# The main file is damaged; LOAD (and so CONTINUE) recovers the intact previous save.
		DirAccess.copy_absolute(ProjectSettings.globalize_path(SAVE), ProjectSettings.globalize_path(SAVE + ".bak"))
		_write(SAVE, "{damaged")


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _disk() -> Dictionary:
	var state := {}
	for path: String in [SAVE, SAVE + ".bak", SAVE + ".tmp", CHECKPOINT, CHECKPOINT + ".bak"]:
		state[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	return state


func _focus(game: VaultGame) -> Control:
	return game.get_viewport().gui_get_focus_owner()


func _key(game: VaultGame, keycode: Key, shift := false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.shift_pressed = shift
		event.pressed = pressed
		game.get_viewport().push_input(event)


func _name(orders: PlayerOrders, control: Control) -> String:
	if control == null:
		return "-"
	if control is Button:
		var text := (control as Button).text
		if control == orders.briefing_deeper_button or control == orders.briefing_shallower_button:
			return "SUBLEVEL " + text
		if control == orders.briefing_perk_prev_button or control == orders.briefing_perk_next_button:
			return "PERK " + text
		return text
	return str(control.name)


func _panel_height(orders: PlayerOrders) -> float:
	return orders.briefing_panel.get_global_rect().size.y


func _assert_full(orders: PlayerOrders, label: String, begin_text := "BEGIN SHIFT", load_visible := true) -> void:
	_assert_false(orders.briefing_continue_button.visible, "%s: no CONTINUE" % label)
	_assert_false(orders.briefing_continue_label.visible, "%s: no summary" % label)
	_assert_false(orders.briefing_returning_title.visible or orders.briefing_returning_note.visible, "%s: no returning title or note" % label)
	_assert_false(orders.briefing_toggle_button.visible or orders.briefing_toggle_gap.visible, "%s: no BRIEFING toggle" % label)
	_assert_true(orders.wing_briefing_title.visible and orders.briefing_intro_label.visible and orders.briefing_checklist_scroll.visible and orders.briefing_tips_label.visible, "%s: the full brief shows" % label)
	_assert_equal(orders.briefing_panel.custom_minimum_size, Vector2(560, 440), "%s: the full 560x440 card" % label)
	_assert_equal(orders.briefing_load_button.visible, load_visible, "%s: LOAD %s" % [label, "shown" if load_visible else "hidden"])
	if orders.briefing_begin_button.visible:
		_assert_equal(orders.briefing_begin_button.text, begin_text, "%s: %s" % [label, begin_text])


func _assert_returning(orders: PlayerOrders, label: String, expanded := false) -> void:
	_assert_true(orders.briefing_continue_button.visible and orders.briefing_continue_label.visible, "%s: CONTINUE and the summary" % label)
	_assert_true(orders.briefing_returning_title.visible and orders.briefing_returning_note.visible, "%s: the saved-vault title and note" % label)
	_assert_true(orders.briefing_toggle_button.visible, "%s: BRIEFING toggle" % label)
	_assert_false(orders.briefing_load_button.visible, "%s: LOAD hidden" % label)
	_assert_equal(orders.briefing_begin_button.text, "NEW SHIFT", "%s: NEW SHIFT" % label)
	_assert_equal(orders.briefing_checklist_scroll.visible, expanded, "%s: the REQUIRED list is %s" % [label, "shown" if expanded else "folded"])
	_assert_equal(orders.briefing_toggle_button.text, "BRIEFING ▾" if expanded else "BRIEFING ▸", "%s: toggle label" % label)


func _test_no_save_layout() -> void:
	_clear()
	var game := _launch()
	await _layout()
	var orders := game.player_orders
	_assert_full(orders, "no save")
	_assert_equal(orders.briefing_panel.get_global_rect(), Rect2(360, 140, 560, 440), "no save: the card sits where it always has")
	_assert_equal(orders.briefing_panel.grow_vertical, Control.GROW_DIRECTION_END, "no save: the card's grow direction is unchanged")
	var shown: Array[String] = []
	for child: Node in orders.briefing_load_button.get_parent().get_children():
		if child is Control and (child as Control).visible:
			shown.append(_name(orders, child))
	_assert_equal(shown, ["LOAD", "BEGIN SHIFT"] as Array[String], "no save: the button row is LOAD, BEGIN SHIFT")
	_assert_equal(orders._briefing_focus_controls(true), [orders.briefing_begin_button, orders.briefing_load_button] as Array[Control], "no save: the ring is BEGIN SHIFT, LOAD")
	_assert_equal(_focus(game), orders.briefing_begin_button, "no save: BEGIN SHIFT has focus")
	_dispose(game)


func _test_collapsed_card() -> void:
	_write_fixture("kr")
	var full := _launch()
	await _layout()
	var full_height := _panel_height(full.player_orders)
	_dispose(full)
	_write_fixture("absent")
	var plain := _launch()
	await _layout()
	var plain_height := _panel_height(plain.player_orders)
	_dispose(plain)
	_write_fixture("kr")
	var disk := _disk()
	var game := _launch()
	await _layout()
	var orders := game.player_orders
	_assert_returning(orders, "collapsed")
	_assert_true(orders.is_briefing_collapsed(), "the card starts collapsed")
	_assert_false(orders.wing_briefing_title.visible or orders.briefing_intro_label.visible or orders.briefing_tips_label.visible, "collapsed: no tutorial title, intro or tips")
	var collapsed_rect := orders.briefing_panel.get_global_rect()
	print("[MEASURE] no-save card %s; collapsed returning card %s" % [str(Rect2(360, 140, 560, plain_height)), str(collapsed_rect)])
	_assert_equal(plain_height, 440.0, "the first-launch card is 440 px tall")
	_assert_equal(full_height, collapsed_rect.size.y, "the returning card's height is stable across launches")
	_assert_true(collapsed_rect.size.y <= 240.0, "collapsed: the card is at most 240 px tall (%.0f, was 440)" % collapsed_rect.size.y)
	_assert_true(absf(collapsed_rect.get_center().y - 360.0) <= 1.0 and absf(collapsed_rect.get_center().x - 640.0) <= 1.0, "collapsed: the card stays centred")
	_assert_equal(collapsed_rect.size.x, 560.0, "collapsed: the card keeps its width")
	orders.briefing_toggle_button.pressed.emit()
	await _layout()
	_assert_returning(orders, "expanded", true)
	_assert_true(orders.checklist.text.contains("REQUIRED"), "expanded: the REQUIRED list is there")
	var expanded_rect := orders.briefing_panel.get_global_rect()
	print("[MEASURE] expanded returning card %s" % str(expanded_rect))
	_assert_true(expanded_rect.size.y >= 440.0 and expanded_rect.end.y <= 720.0 and expanded_rect.position.y >= 0.0, "expanded: at least the full 440 px card, on screen")
	_assert_true(absf(expanded_rect.get_center().y - 360.0) <= 1.0, "expanded: the card stays centred")
	_assert_true(orders.briefing_checklist_scroll.size.y >= 180.0, "expanded: the REQUIRED list keeps its 180 px")
	_assert_equal(_focus(game), orders.briefing_toggle_button, "the toggle keeps focus")
	orders.briefing_toggle_button.pressed.emit()
	await _layout()
	_assert_returning(orders, "folded again")
	_assert_equal(orders.briefing_panel.get_global_rect(), collapsed_rect, "folding returns to the same collapsed card")
	_assert_equal(_disk(), disk, "toggling writes nothing: save and checkpoint bytes unchanged")
	_assert_false(game.away_active(), "toggling starts no away replay")
	_assert_true(game.is_simulation_paused(), "toggling keeps the vault paused")
	_dispose(game)
	_clear()


func _test_longest_text() -> void:
	_write_fixture("kr")
	var game := _launch()
	await _layout()
	var orders := game.player_orders
	var label := orders.briefing_continue_label
	var font := label.get_theme_font("font")
	var size := label.get_theme_font_size("font_size")
	# The widest the summary can get: a 4-digit day and a multi-day absence on a seeded wing.
	var longest := "WING 05-FFFF · DAY 9999 · KEEP RUNNING · AWAY 99d 23h"
	for text: String in [label.text, longest, "WING 05-FFFF · DAY 9999 · SHIFT IN PROGRESS", "WING 05-FFFF · DAY 9999 · RESIDENT DIED"]:
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		_assert_true(width <= label.size.x, "'%s' reads in full (%.0f <= %.0f), never ellipsized" % [text, width, label.size.x])
	var note := orders.briefing_returning_note
	for text: String in [orders.RETURNING_NOTE_STEPPERS, orders.RETURNING_NOTE_PLAIN]:
		var width := note.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, note.get_theme_font_size("font_size")).x
		_assert_true(width <= note.size.x, "note '%s' fits one line (%.0f <= %.0f)" % [text, width, note.size.x])
	_dispose(game)
	_clear()


func _seeded_launch() -> VaultGame:
	var store := WingRecords.new()
	store.path = RECORDS
	store.record(SEED, true, 2, 7, 7)
	var game := _launch()
	game.records_path = RECORDS
	# Setup only: the launch's own wing re-rolled to a seeded one so the steppers show.
	game.new_game(true, SEED)
	return game


func _tab_walk(game: VaultGame, steps: int, back := false) -> Array[String]:
	var orders := game.player_orders
	var seen: Array[String] = [_name(orders, _focus(game))]
	for step in steps:
		_key(game, KEY_TAB, back)
		seen.append(_name(orders, _focus(game)))
	return seen


func _test_focus_traversal() -> void:
	_write_fixture("kr")
	var game := _seeded_launch()
	await _layout()
	var orders := game.player_orders
	_assert_returning(orders, "seeded launch")
	var ring := orders._briefing_focus_controls(true)
	_assert_equal(ring.slice(0, 3), [orders.briefing_continue_button, orders.briefing_begin_button, orders.briefing_toggle_button] as Array[Control], "ring opens CONTINUE, NEW SHIFT, BRIEFING ▸")
	_assert_false(ring.has(orders.briefing_load_button), "a hidden LOAD is not in the ring")
	orders.briefing_continue_button.grab_focus()
	var forward := _tab_walk(game, ring.size())
	var backward := _tab_walk(game, ring.size(), true)
	print("[FOCUS] Tab: %s" % " -> ".join(forward))
	print("[FOCUS] Shift+Tab: %s" % " -> ".join(backward))
	_focus_log.append("Tab: " + " -> ".join(forward))
	_assert_equal(forward[0], "CONTINUE", "Tab starts on CONTINUE")
	_assert_equal(forward.slice(1, 3), ["NEW SHIFT", "BRIEFING ▸"] as Array[String], "then NEW SHIFT, then BRIEFING ▸")
	_assert_equal(forward[forward.size() - 1], "CONTINUE", "and wraps back to CONTINUE")
	_assert_false(forward.has("LOAD") or backward.has("LOAD"), "Tab and Shift+Tab never land on the hidden LOAD")
	_assert_equal(backward[backward.size() - 1], "CONTINUE", "Shift+Tab wraps back too")
	_dispose(game)
	_clear()


func _test_launch_steppers() -> void:
	_write_fixture("kr")
	var disk := _disk()
	var game := _seeded_launch()
	await _layout()
	var orders := game.player_orders
	var summary := orders.briefing_continue_label.text
	_assert_true(orders.briefing_perk_row.visible and orders.briefing_sublevel_row.visible, "both steppers show on the seeded launch")
	_assert_equal(orders.briefing_returning_note.text, orders.RETURNING_NOTE_STEPPERS, "the note says the choices apply to NEW SHIFT")
	orders.briefing_toggle_button.pressed.emit()
	await _layout()
	# Perk alone, by mouse, then by keyboard.
	orders.briefing_perk_next_button.pressed.emit()
	await _layout()
	_assert_equal(game.wing_perk, "provisioning", "perk ▶ re-rolled the candidate wing")
	_assert_returning(orders, "after perk ▶", true)
	_assert_equal(orders.briefing_continue_label.text, summary, "after perk ▶: the summary still names the saved vault")
	orders.briefing_perk_prev_button.grab_focus()
	_key(game, KEY_ENTER)
	await _layout()
	_assert_equal(game.wing_perk, "", "Enter on perk ◀ re-rolled again")
	_assert_returning(orders, "after perk ◀ by keyboard", true)
	# Sublevel alone.
	var level := game.sublevel
	orders.briefing_deeper_button.pressed.emit()
	await _layout()
	_assert_equal(game.sublevel, level - 1, "sublevel ◀ re-rolled one deeper")
	_assert_returning(orders, "after sublevel ◀", true)
	orders.briefing_shallower_button.grab_focus()
	_key(game, KEY_ENTER)
	await _layout()
	_assert_equal(game.sublevel, level, "Enter on sublevel ▶ re-rolled back")
	_assert_returning(orders, "after sublevel ▶ by keyboard", true)
	_assert_false(orders.briefing_load_button in orders._briefing_focus_controls(true), "LOAD never re-enters the ring")
	_assert_equal(_disk(), disk, "re-rolls write nothing: save and checkpoint bytes unchanged")
	_assert_false(game.away_active(), "re-rolls start no away replay")
	orders.briefing_continue_button.pressed.emit()
	_assert_true(game.keep_running and game.away_active(), "CONTINUE after re-rolls still loads the saved vault with its away replay")
	_dispose(game)
	_clear()


func _press(panel: Control, text: String) -> void:
	for node: Node in panel.find_children("*", "Button", true, false):
		var button := node as Button
		if button.text == text and button.is_visible_in_tree():
			button.pressed.emit()
			return
	_assert_true(false, "%s button exists" % text)


func _test_replay_and_new_wing() -> void:
	_write_fixture("kr")
	var game := _seeded_launch()
	await _layout()
	var orders := game.player_orders
	orders.briefing_begin_button.pressed.emit()
	orders.briefing_confirm_ok_button.pressed.emit()
	await _layout()
	_assert_false(orders.is_briefing_open(), "NEW SHIFT started the seeded wing")
	game._finish_loss()
	await _layout()
	orders.outcome_replay_button.pressed.emit()
	await _layout()
	_assert_true(orders.is_briefing_open() and orders.briefing_begin_button.visible, "REPLAY WING opens the opening briefing")
	_assert_full(orders, "replay", "BEGIN SHIFT", false)
	orders.briefing_perk_next_button.pressed.emit()
	await _layout()
	_assert_full(orders, "replay after perk ▶", "BEGIN SHIFT", false)
	orders.briefing_deeper_button.pressed.emit()
	await _layout()
	_assert_full(orders, "replay after sublevel ◀", "BEGIN SHIFT", false)
	_assert_false(orders.briefing_load_button in orders._briefing_focus_controls(true), "replay: LOAD is not a focus stop")
	orders.briefing_begin_button.pressed.emit()
	await _layout()
	game._finish_loss()
	await _layout()
	_press(orders.outcome_panel, "NEW WING")
	await _layout()
	_assert_true(orders.is_briefing_open(), "NEW WING opens the opening briefing")
	_assert_full(orders, "NEW WING")
	if orders.briefing_perk_row.visible:
		orders.briefing_perk_next_button.pressed.emit()
		await _layout()
		_assert_full(orders, "NEW WING after perk ▶")
	_dispose(game)
	_clear()


func _test_help_full() -> void:
	_write_fixture("kr")
	var game := _launch()
	await _layout()
	var orders := game.player_orders
	orders.briefing_continue_button.pressed.emit()
	while game.away_active():
		game._advance_away_slice()
	orders._close_away_card(true)
	orders.open_help()
	await _layout()
	_assert_true(orders.is_help_open(), "HELP opens")
	_assert_full(orders, "HELP")
	_assert_true(orders.briefing_close_button.visible, "HELP: CLOSE")
	_dispose(game)
	_clear()


func _test_failed_continue() -> void:
	for expanded: bool in [false, true]:
		for how: String in ["vanished", "damaged"]:
			var label := "%s while %s" % [how, "expanded" if expanded else "collapsed"]
			_write_fixture("kr")
			var game := _launch()
			await _layout()
			var orders := game.player_orders
			if expanded:
				orders.briefing_toggle_button.pressed.emit()
				await _layout()
			if how == "vanished":
				_remove_test_save(SAVE)
			else:
				_write(SAVE, "{damaged")
			orders.briefing_continue_button.pressed.emit()
			await _layout()
			_assert_true(orders.is_briefing_open() and orders.briefing_begin_button.visible, "%s: still on the launch briefing" % label)
			_assert_full(orders, label)
			_assert_equal(_panel_height(orders), 440.0, "%s: the full card's height" % label)
			_assert_equal(_focus(game), orders.briefing_begin_button, "%s: focus on BEGIN SHIFT" % label)
			_assert_equal(orders._briefing_focus_controls(true), [orders.briefing_begin_button, orders.briefing_load_button] as Array[Control], "%s: the ring is BEGIN SHIFT, LOAD" % label)
			orders.briefing_begin_button.pressed.emit()
			_assert_false(orders.is_new_shift_confirm_open() or orders.is_briefing_open(), "%s: BEGIN SHIFT starts at once" % label)
			_dispose(game)
	_clear()


func _test_matrix() -> void:
	# kind, offered, status suffix, confirm copy (or "" for none)
	var rows: Array = [
		["absent", false, "", ""],
		["invalid", false, "", ""],
		["progress", true, " · SHIFT IN PROGRESS", "vault will be replaced."],
		["won", true, " · SHIFT WON", "win can still keep running."],
		["kr", true, " · KEEP RUNNING · AWAY 3h 12m", "vault will be replaced."],
		["death", true, " · RESIDENT DIED", "vault will be replaced."],
		["loss", true, " · VAULT LOST", ""],
		["backup", true, " · KEEP RUNNING · AWAY 3h 12m", "vault will be replaced."],
	]
	for row: Array in rows:
		var kind: String = row[0]
		_write_fixture(kind)
		var disk := _disk()
		var game := _launch()
		await _layout()
		var orders := game.player_orders
		if not bool(row[1]):
			_assert_full(orders, kind)
			_assert_equal(_focus(game), orders.briefing_begin_button, "%s: BEGIN SHIFT has focus" % kind)
			orders.briefing_begin_button.pressed.emit()
			_assert_false(orders.is_new_shift_confirm_open() or orders.is_briefing_open(), "%s: BEGIN SHIFT starts at once" % kind)
			_dispose(game)
			continue
		_assert_returning(orders, kind)
		_assert_true(orders.briefing_continue_label.text.ends_with(str(row[2])), "%s: summary '%s'" % [kind, orders.briefing_continue_label.text])
		_assert_equal(_focus(game), orders.briefing_continue_button, "%s: CONTINUE has focus" % kind)
		orders.briefing_begin_button.pressed.emit()
		await _layout()
		var copy: String = row[3]
		_assert_equal(orders.is_new_shift_confirm_open(), not copy.is_empty(), "%s: NEW SHIFT %s" % [kind, "confirms" if not copy.is_empty() else "starts at once"])
		if copy.is_empty():
			_dispose(game)
			continue
		_assert_true(orders.briefing_confirm_label.text.ends_with(copy), "%s: confirm copy '%s'" % [kind, orders.briefing_confirm_label.text])
		_assert_equal(_focus(game), orders.briefing_confirm_cancel_button, "%s: Cancel is the default" % kind)
		var event := InputEventAction.new()
		event.action = "cancel_order"
		event.pressed = true
		game._input(event)
		await _layout()
		_assert_false(orders.is_new_shift_confirm_open(), "%s: ESC cancels" % kind)
		_assert_returning(orders, "%s after ESC" % kind)
		_assert_equal(_disk(), disk, "%s: the save's bytes are untouched" % kind)
		orders.briefing_continue_button.pressed.emit()
		if kind in ["kr", "backup"]:
			_assert_true(game.keep_running and game.away_active(), "%s: CONTINUE loads the save and runs the away replay" % kind)
		else:
			_assert_false(orders.is_briefing_open(), "%s: CONTINUE loads the save" % kind)
		_dispose(game)
	_clear()


func _test_confirm_copy() -> void:
	_write_fixture("kr")
	var game := _launch()
	await _layout()
	var orders := game.player_orders
	orders.briefing_toggle_button.pressed.emit()
	orders.briefing_begin_button.pressed.emit()
	await _layout()
	var label := orders.briefing_confirm_label
	var font := label.get_theme_font("font")
	var size := label.get_theme_font_size("font_size")
	_assert_equal(label.get_line_count(), 2, "the confirm is two lines")
	for text: String in ["Start a new shift?", "Your Day 7 win can still keep running.", "Your Day 9999 vault will be replaced."]:
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		_assert_true(width <= label.size.x, "'%s' fits its own line (%.0f <= %.0f)" % [text, width, label.size.x])
	orders.briefing_confirm_cancel_button.pressed.emit()
	await _layout()
	_assert_returning(orders, "expanded, after Cancel", true)
	_dispose(game)
	_clear()
