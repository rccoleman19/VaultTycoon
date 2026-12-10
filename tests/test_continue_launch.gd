extends "res://tests/test_runner.gd"

# CONTINUE ON LAUNCH: the launch briefing offers the save LOAD would accept, through LOAD's own door.

const VaultAway := preload("res://scripts/vault_away.gd")
const T0 := 1_700_000_000
const AWAY := 11_520  # 3h 12m
const SAVE := "user://continue_launch_save.json"
const SAVE_B := "user://continue_launch_save_b.json"
const CHECKPOINT := "user://continue_launch_checkpoint.json"
const CHECKPOINT_B := "user://continue_launch_checkpoint_b.json"
const ADVICE := "Start a new shift? Your Day %d vault will be replaced."


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_clear()
	await _frame_case("no save: BEGIN SHIFT is primary and there is no CONTINUE", _test_no_save)
	await _frame_case("a keep-running save: CONTINUE is primary, focused, with a one-line summary", _test_offer)
	await _frame_case("CONTINUE restores the same state as LOAD, away replay and WELCOME BACK included", _test_same_as_load)
	await _frame_case("NEW SHIFT over a live save confirms; Cancel and ESC keep its bytes; Confirm starts fresh", _test_new_shift)
	await _frame_case("a won save that can still keep running: CONTINUE, no away line, and NEW SHIFT confirms", _test_finished_save)
	await _frame_case("a death recap with survivors confirms; a lost wing does not", _test_death_and_loss)
	await _frame_case("invalid or unsupported saves offer no CONTINUE", _test_invalid)
	await _frame_case("help opened mid-run and a replay's opening keep today's briefing", _test_not_launch)
	await _frame_case("CONTINUE wears the primary style; NEW SHIFT, LOAD and a no-save BEGIN SHIFT stay plain", _test_primary_style)
	await _frame_case("the shared test spawn never sees or writes the player's default save", _test_hermetic_spawn)
	_clear()
	print("")
	if _failure_count == 0:
		print("CONTINUE LAUNCH TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("CONTINUE LAUNCH TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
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
	for path: String in [SAVE, SAVE_B, CHECKPOINT, CHECKPOINT_B]:
		_remove_test_save(path)


# A launch: the save path and clock are set before _ready, as the real game finds its save.
func _launch(now: int, path := SAVE, checkpoint := CHECKPOINT) -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	game.set_away_clock(func() -> int: return now)
	game.save_path = path
	game.checkpoint_path = checkpoint
	game.away_ticks_per_frame = 400
	root.add_child(game)
	game.set_process(false)
	return game


# A healthy keep-running vault saved at T0 (stamped for away credit).
func _write_kr_save() -> Dictionary:
	var game := _launch(T0)
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	game.step_simulation(1.0)
	_assert_true(game.start_keep_running(), "fixture starts KEEP RUNNING")
	for kind: int in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN, VaultBuilding.Kind.RECREATION_CONSOLE, VaultBuilding.Kind.BED, VaultBuilding.Kind.BED]:
		_add_completed_building(game, kind, game._annex_free_cells(1)[0])
	game.food_system.meals = 200
	for resident: VaultResident in game.residents:
		resident.needs.food = 100.0
		resident.needs.rest = 100.0
		resident.needs.mood = 100.0
		resident.needs.health = 100.0
	game.power_grid.recalculate(game.buildings)
	game.job_system.rebuild_from_state()
	game.keep_running_seconds = 2.0 * DayCycle.SECONDS_PER_DAY + 10.0
	_assert_true(game.save_game(false), "fixture saves")
	var snapshot := game.create_snapshot()
	_dispose(game)
	return snapshot


func _focus(game: VaultGame) -> Control:
	return game.player_orders.get_viewport().gui_get_focus_owner()


func _bytes(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _test_no_save() -> void:
	_clear()
	var game := _launch(T0 + AWAY)
	await _layout()
	var orders := game.player_orders
	_assert_true(orders.is_briefing_open(), "launch opens the briefing")
	_assert_false(orders.briefing_continue_button.visible, "no save: no CONTINUE")
	_assert_false(orders.briefing_continue_label.visible, "no save: no summary")
	_assert_equal(orders.briefing_begin_button.text, "BEGIN SHIFT", "no save: BEGIN SHIFT")
	_assert_equal(_focus(game), orders.briefing_begin_button, "no save: BEGIN SHIFT has focus")
	_assert_equal(orders._briefing_focus_controls(true)[0], orders.briefing_begin_button, "no save: BEGIN SHIFT leads the ring")
	orders.briefing_begin_button.pressed.emit()
	_assert_false(orders.is_new_shift_confirm_open(), "no save: no confirm")
	_assert_false(orders.is_briefing_open(), "no save: BEGIN SHIFT starts the shift at once")
	_dispose(game)
	_clear()


func _test_offer() -> void:
	_clear()
	var source := _write_kr_save()
	var game := _launch(T0 + AWAY)
	await _layout()
	var orders := game.player_orders
	var wing := PlayerOrders.wing_id(game._snapshot_wing_seed(source), game._snapshot_sublevel(source))
	var day := DayCycle.DAYS_TO_SURVIVE + 1 + 2
	_assert_true(orders.briefing_continue_button.visible and orders.briefing_continue_button.is_visible_in_tree(), "a keep-running save shows CONTINUE")
	_assert_equal(orders.briefing_continue_button.text, "CONTINUE", "CONTINUE label")
	_assert_equal(_focus(game), orders.briefing_continue_button, "CONTINUE has initial focus")
	_assert_equal(orders.briefing_begin_button.text, "NEW SHIFT", "BEGIN SHIFT becomes NEW SHIFT")
	_assert_true(orders.briefing_begin_button.visible, "NEW SHIFT stays available")
	var expected := "WING %s · DAY %d · KEEP RUNNING · AWAY 3h 12m" % [wing, day]
	_assert_equal(orders.briefing_continue_label.text, expected, "summary reads the save's own wing, day, mode and away time")
	_assert_true(orders.briefing_continue_label.visible, "summary is shown")
	var font := orders.briefing_continue_label.get_theme_font("font")
	var font_size := orders.briefing_continue_label.get_theme_font_size("font_size")
	var width := font.get_string_size(expected, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_assert_true(width <= orders.briefing_continue_label.size.x, "the summary fits one line at 1280x720 (%.0f <= %.0f)" % [width, orders.briefing_continue_label.size.x])
	_assert_true(Rect2(Vector2.ZERO, Vector2(1280, 720)).encloses(orders.briefing_continue_label.get_global_rect()), "the summary is on screen")
	var ring := orders._briefing_focus_controls(true)
	_assert_equal(ring[0], orders.briefing_continue_button, "the ring starts at CONTINUE")
	_assert_equal(ring[1], orders.briefing_begin_button, "NEW SHIFT follows CONTINUE")
	_assert_true(ring.has(orders.briefing_load_button), "LOAD stays in the ring")
	# A sublevel/perk re-roll re-shows the opening briefing; the offer survives it.
	game.new_game(true)
	await _layout()
	_assert_true(orders.briefing_continue_button.visible, "a re-rolled opening keeps CONTINUE")
	_assert_equal(orders.briefing_begin_button.text, "NEW SHIFT", "a re-rolled opening keeps NEW SHIFT")
	_dispose(game)
	# No away line when the clock gives no positive absence.
	var same := _launch(T0)
	await _layout()
	_assert_equal(same.player_orders.briefing_continue_label.text, "WING %s · DAY %d · KEEP RUNNING" % [wing, day], "no positive away time: no AWAY part")
	_dispose(same)
	var back := _launch(T0 - 50)
	await _layout()
	_assert_false(back.player_orders.briefing_continue_label.text.contains("AWAY"), "a clock behind the save shows no AWAY")
	_dispose(back)
	_clear()


func _finish(game: VaultGame) -> void:
	var frames := 0
	while game.away_active() and frames < 100:
		game._advance_away_slice()
		frames += 1


func _test_same_as_load() -> void:
	_clear()
	_write_kr_save()
	DirAccess.copy_absolute(ProjectSettings.globalize_path(SAVE), ProjectSettings.globalize_path(SAVE_B))
	var via_continue := _launch(T0 + AWAY)
	await _layout()
	via_continue.player_orders.briefing_continue_button.pressed.emit()
	_assert_true(via_continue.away_active(), "CONTINUE starts the away replay")
	var hud := via_continue.player_orders
	var frozen := [hud.clock_label.text, hud.resource_label.text, hud.objective_label.text]
	var start_day := via_continue.keep_running_day()
	var slices := 0
	while via_continue.away_active() and slices < 100:
		via_continue._advance_away_slice()
		slices += 1
		# The live game refreshes the HUD every frame; the open card must keep it frozen.
		hud.refresh()
		if via_continue.away_active():
			_assert_equal([hud.clock_label.text, hud.resource_label.text, hud.objective_label.text], frozen, "slice %d: the HUD holds its pre-replay text while CATCHING UP runs" % slices)
	_assert_true(via_continue.keep_running_day() > start_day, "the replay moved the vault on (Day %d -> %d)" % [start_day, via_continue.keep_running_day()])
	await _layout()
	# Behind WELCOME BACK, before the card closes: the HUD tells the truth.
	_assert_true(hud.away_panel.visible, "WELCOME BACK is still up")
	_assert_equal(hud.clock_label.text, hud.keep_running_clock_text(), "the top bar shows the post-replay day")
	_assert_true(hud.clock_label.text.begins_with("DAY %d" % via_continue.keep_running_day()), "the top bar reads Day %d" % via_continue.keep_running_day())
	_assert_true(hud.resource_label.text.begins_with("MEALS %d " % via_continue.food_system.meals), "the top bar shows the post-replay meals")
	_assert_true(hud.clock_label.text != frozen[0], "the day moved on from the pre-replay text")
	var via_load := _launch(T0 + AWAY, SAVE_B, CHECKPOINT_B)
	await _layout()
	_assert_true(via_load.load_game(), "LOAD accepts the same save")
	_assert_true(via_load.away_active(), "LOAD starts the away replay")
	_finish(via_load)
	await _layout()
	var orders := via_continue.player_orders
	_assert_false(orders.briefing_overlay.visible, "CONTINUE closes the briefing")
	_assert_true(orders.away_panel.visible, "CONTINUE reaches WELCOME BACK")
	_assert_equal(orders.away_title.text, via_load.player_orders.away_title.text, "same card title as LOAD")
	_assert_true(via_continue.keep_running, "CONTINUE restores KEEP RUNNING")
	_assert_variants_equal(via_load.create_snapshot(), via_continue.create_snapshot(), "CONTINUE and LOAD end in the same vault")
	_assert_equal(_visible_away(orders), _visible_away(via_load.player_orders), "CONTINUE and LOAD show the same WELCOME BACK lines")
	_assert_equal(_bytes(SAVE), _bytes(SAVE_B), "CONTINUE and LOAD leave the same save bytes")
	_dispose(via_continue)
	_dispose(via_load)
	_clear()


func _visible_away(orders: PlayerOrders) -> Array[String]:
	var texts: Array[String] = []
	for line: Label in orders.away_lines:
		if line.visible:
			texts.append(line.text)
	return texts


func _esc(game: VaultGame) -> void:
	var event := InputEventAction.new()
	event.action = "cancel_order"
	event.pressed = true
	game._input(event)


func _test_new_shift() -> void:
	_clear()
	_write_kr_save()
	var before := _bytes(SAVE)
	var game := _launch(T0 + AWAY)
	await _layout()
	var orders := game.player_orders
	var day := DayCycle.DAYS_TO_SURVIVE + 3
	orders.briefing_begin_button.pressed.emit()
	await _layout()
	_assert_true(orders.is_new_shift_confirm_open(), "NEW SHIFT over a keep-running save asks first")
	_assert_equal(orders.briefing_confirm_label.text, ADVICE % day, "the confirm names the save's day")
	_assert_equal(_focus(game), orders.briefing_confirm_cancel_button, "Cancel is the default")
	_assert_equal(orders._briefing_focus_controls(true), [orders.briefing_confirm_cancel_button, orders.briefing_confirm_ok_button] as Array[Control], "the ring holds only the confirm buttons")
	_assert_true(orders.is_briefing_open() and game.is_simulation_paused(), "the confirm keeps the briefing up and the vault paused")
	orders.briefing_confirm_cancel_button.pressed.emit()
	await _layout()
	_assert_false(orders.is_new_shift_confirm_open(), "Cancel closes the confirm")
	_assert_true(orders.is_briefing_open(), "Cancel stays on the briefing")
	_assert_true(orders.briefing_continue_button.visible, "Cancel keeps CONTINUE")
	_assert_equal(_focus(game), orders.briefing_begin_button, "Cancel returns focus to NEW SHIFT")
	_assert_equal(_bytes(SAVE), before, "Cancel leaves the save's bytes untouched")
	orders.briefing_begin_button.pressed.emit()
	await _layout()
	_esc(game)
	await _layout()
	_assert_false(orders.is_new_shift_confirm_open(), "ESC cancels the confirm")
	_assert_true(orders.is_briefing_open(), "ESC on the confirm does not close the briefing")
	_assert_equal(_bytes(SAVE), before, "ESC leaves the save's bytes untouched")
	orders.briefing_begin_button.pressed.emit()
	await _layout()
	orders.briefing_confirm_ok_button.pressed.emit()
	await _layout()
	_assert_false(orders.is_briefing_open(), "Confirm starts the shift")
	_assert_false(game.keep_running, "Confirm starts fresh, not the saved vault")
	_assert_equal(game.day_cycle.current_day, 1, "Confirm starts on Day 1")
	_assert_false(game.away_active(), "Confirm runs no away replay")
	_assert_false(orders.briefing_continue_button.visible, "the offer is gone once the shift starts")
	_dispose(game)
	_clear()


func _test_finished_save() -> void:
	_clear()
	# The win panel before KEEP RUNNING: a save LOAD accepts with nothing live left to replace.
	var game := _launch(T0)
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	game.step_simulation(1.0)
	_assert_true(game.ended and game.outcome == "win", "fixture reaches the win panel")
	_assert_true(game.save_game(false), "the won vault saves")
	_dispose(game)
	var launch := _launch(T0 + AWAY)
	await _layout()
	var orders := launch.player_orders
	_assert_true(orders.briefing_continue_button.visible, "a finished save LOAD accepts is still offered")
	_assert_true(orders.briefing_continue_label.text.ends_with(" · SHIFT WON"), "summary says the shift was won, with no AWAY: %s" % orders.briefing_continue_label.text)
	var before := _bytes(SAVE)
	orders.briefing_begin_button.pressed.emit()
	await _layout()
	_assert_true(orders.is_new_shift_confirm_open(), "a win that can still keep running asks first")
	_assert_equal(orders.briefing_confirm_label.text, "Start a new shift? Your Day 7 win can still keep running.", "the confirm says the win can still keep running")
	_assert_equal(_focus(launch), orders.briefing_confirm_cancel_button, "Cancel is the default over a win")
	_esc(launch)
	await _layout()
	_assert_false(orders.is_new_shift_confirm_open(), "ESC cancels the win confirm")
	_assert_equal(_bytes(SAVE), before, "Cancel keeps the won save's bytes")
	orders.briefing_begin_button.pressed.emit()
	await _layout()
	orders.briefing_confirm_ok_button.pressed.emit()
	await _layout()
	_assert_false(orders.is_briefing_open(), "Confirm starts the new shift")
	_assert_false(launch.ended, "Confirm starts fresh, not on the win panel")
	_dispose(launch)
	_clear()


func _test_death_and_loss() -> void:
	for entry: Array in [["death", "RESIDENT DIED", true], ["loss", "VAULT LOST", false]]:
		_clear()
		var game := _launch(T0)
		game.begin_shift()
		game.step_simulation(1.0)
		# Real starvation: one resident for the recap, every resident for the lost wing.
		for resident: VaultResident in (game.residents.slice(0, 1) if entry[0] == "death" else game.residents.duplicate()):
			resident.needs.food = 0.0
			resident.needs.rest = 100.0
			resident.needs.mood = 100.0
			resident.needs.health = 0.2
			resident.advance_needs(VaultGame.SIMULATION_TICK / DayCycle.SECONDS_PER_DAY, true, false)
		game.step_simulation(VaultGame.SIMULATION_TICK)
		_assert_equal(game.outcome, entry[0], "fixture reaches %s" % entry[0])
		_assert_true(game.save_game(false), "%s saves" % entry[0])
		_assert_false(game.peek_save().is_empty(), "%s: LOAD's checks accept the save" % entry[0])
		_dispose(game)
		var launch := _launch(T0 + AWAY)
		await _layout()
		var orders := launch.player_orders
		_assert_true(orders.briefing_continue_button.visible, "%s: LOAD accepts it, so CONTINUE is offered" % entry[0])
		_assert_true(orders.briefing_continue_label.text.ends_with(" · " + str(entry[1])), "%s: summary reads %s (%s)" % [entry[0], entry[1], orders.briefing_continue_label.text])
		orders.briefing_begin_button.pressed.emit()
		await _layout()
		_assert_equal(orders.is_new_shift_confirm_open(), entry[2], "%s: confirm %s" % [entry[0], "asked" if entry[2] else "skipped"])
		_assert_equal(orders.is_briefing_open(), entry[2], "%s: the briefing %s" % [entry[0], "waits on the confirm" if entry[2] else "closes at once"])
		_dispose(launch)
	_clear()


func _assert_no_offer(label: String) -> void:
	var game := _launch(T0 + AWAY)
	await _layout()
	var orders := game.player_orders
	_assert_true(game.peek_save().is_empty(), "%s: peek refuses it" % label)
	_assert_false(game.load_game(), "%s: LOAD refuses it too" % label)
	_assert_false(orders.briefing_continue_button.visible, "%s: no CONTINUE" % label)
	_assert_equal(orders.briefing_begin_button.text, "BEGIN SHIFT", "%s: BEGIN SHIFT" % label)
	_assert_equal(_focus(game), orders.briefing_begin_button, "%s: BEGIN SHIFT has focus" % label)
	orders.briefing_begin_button.pressed.emit()
	_assert_false(orders.is_new_shift_confirm_open(), "%s: no confirm" % label)
	_dispose(game)


func _test_invalid() -> void:
	_clear()
	var source := _write_kr_save()
	var text := JSON.stringify({"version": 999, "game": source})
	_write(SAVE, "{not json")
	await _assert_no_offer("broken JSON")
	_write(SAVE, text)
	await _assert_no_offer("unsupported version")
	for entry: Array in [["no map", "map"], ["no residents", "residents"]]:
		var broken := source.duplicate(true)
		broken.erase(entry[1])
		_write(SAVE, JSON.stringify({"version": SaveLoad.SAVE_VERSION, "game": broken}))
		await _assert_no_offer(entry[0])
	var no_people := source.duplicate(true)
	no_people.residents = [1, 2]
	_write(SAVE, JSON.stringify({"version": SaveLoad.SAVE_VERSION, "game": no_people}))
	await _assert_no_offer("residents that are not residents")
	_clear()


func _test_not_launch() -> void:
	_clear()
	_write_kr_save()
	var game := _launch(T0 + AWAY)
	await _layout()
	var orders := game.player_orders
	orders.briefing_continue_button.pressed.emit()
	_finish(game)
	orders._close_away_card(true)
	orders.open_help()
	await _layout()
	_assert_true(orders.is_help_open(), "help opens mid-run")
	_assert_false(orders.briefing_continue_button.visible, "help mid-run has no CONTINUE")
	_assert_false(orders.briefing_begin_button.visible, "help mid-run has no BEGIN SHIFT")
	_assert_equal(_focus(game), orders.briefing_close_button, "help mid-run focuses CLOSE")
	_esc(game)
	_assert_false(orders.is_briefing_open(), "ESC still closes help")
	# A fresh opening later in the session (a replay) is not the launch: no offer, as today.
	game.new_game(true)
	await _layout()
	_assert_false(orders.briefing_continue_button.visible, "a later opening briefing offers no CONTINUE")
	_assert_equal(orders.briefing_begin_button.text, "BEGIN SHIFT", "a later opening reads BEGIN SHIFT")
	_dispose(game)
	_clear()


func _test_primary_style() -> void:
	_clear()
	var plain := _launch(T0 + AWAY)
	await _layout()
	_assert_false(plain.player_orders.briefing_begin_button.has_theme_stylebox_override("normal"), "no save: BEGIN SHIFT looks as it does today")
	_dispose(plain)
	_write_kr_save()
	var game := _launch(T0 + AWAY)
	await _layout()
	var orders := game.player_orders
	var cont := orders.briefing_continue_button
	_assert_true(cont.has_theme_stylebox_override("normal"), "CONTINUE has the primary fill")
	var style := cont.get_theme_stylebox("normal") as StyleBoxFlat
	_assert_true(style != null and style.border_color == Color("efc56b") and style.border_width_top == 2, "CONTINUE is gold-edged")
	for button: Button in [orders.briefing_begin_button, orders.briefing_load_button]:
		_assert_false(button.has_theme_stylebox_override("normal"), "%s stays plain beside CONTINUE" % button.text)
	_assert_true(orders.briefing_load_button.visible, "LOAD stays on the launch briefing")
	_dispose(game)
	_clear()


func _test_hermetic_spawn() -> void:
	_clear()
	_write_kr_save()
	# Plant a save in the default slot only when the slot is empty (check.sh and solo runs), so this
	# test can never overwrite or delete a real player's save or its .bak; it removes only what it made.
	var slot: Array[String] = []
	for suffix: String in ["", ".tmp", ".bak"]:
		slot.append(SaveLoad.DEFAULT_PATH + suffix)
	var slot_before: Dictionary = {}
	for path: String in slot:
		if FileAccess.file_exists(path):
			slot_before[path] = _bytes(path)
	var planted := slot_before.is_empty()
	if planted:
		DirAccess.copy_absolute(ProjectSettings.globalize_path(SAVE), ProjectSettings.globalize_path(SaveLoad.DEFAULT_PATH))
		slot_before[SaveLoad.DEFAULT_PATH] = _bytes(SaveLoad.DEFAULT_PATH)
	var first := _spawn_game()
	var second := _spawn_game()
	await _layout()
	_assert_true(first.save_path != SaveLoad.DEFAULT_PATH and first.checkpoint_path != SaveLoad.CHECKPOINT_PATH, "a spawned test game has its own save and checkpoint paths")
	_assert_true(first.save_path != second.save_path, "each spawned test game gets a different save path")
	_assert_false(first.player_orders.briefing_continue_button.visible, "a spawned test game never offers the default save")
	if not planted:
		print("[NOTE] the default slot already held a save; it was left exactly as found")
	first.begin_shift()
	first.step_simulation(DayCycle.SECONDS_PER_DAY + 1.0)
	_assert_true(FileAccess.file_exists(first.save_path), "the day autosave lands in the private file")
	for path: String in slot:
		_assert_equal(FileAccess.file_exists(path), slot_before.has(path), "%s: the default slot gains no file" % path)
		if slot_before.has(path):
			_assert_equal(_bytes(path), slot_before[path], "%s: the default slot's bytes are untouched" % path)
	var private_path := first.save_path
	_dispose(first)
	_assert_false(FileAccess.file_exists(private_path), "disposing the game removes its private save")
	_dispose(second)
	if planted:
		DirAccess.remove_absolute(SaveLoad.DEFAULT_PATH)
	_clear()
