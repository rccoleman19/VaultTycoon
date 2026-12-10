extends "res://tests/test_runner.gd"

const VaultAway := preload("res://scripts/vault_away.gd")
const CLOCK_NOW := 3000000
const CONTENT_WIDTH := 472.0


func _run() -> void:
	_run_case("the return card is hidden before any absence and through 200 refreshes", _test_hidden_by_default)
	_run_case("pre-win, the win panel and zero credit never show the card", _test_never_prewin)
	await _frame_case("a real sliced replay shows CATCHING UP, then WELCOME BACK, reusing every node", _test_replay_flow)
	await _frame_case("both buttons route through acknowledge_away and focus lands on RESUME VAULT", _test_buttons)
	await _frame_case("every line of every report shape fits the card at 1280x720", _test_fit)
	await _frame_case("a stop at tick zero still shows the card with the stop line", _test_tick_zero_stop)
	print("")
	if _failure_count == 0:
		print("AWAY UI TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("AWAY UI TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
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


func _fresh() -> VaultGame:
	root.size = Vector2i(1280, 720)
	var game := MAIN_SCENE.instantiate() as VaultGame
	game.set_away_clock(func() -> int: return CLOCK_NOW)
	PrivateSave.apply(game)
	root.add_child(game)
	game.begin_shift()
	# Layout frames must not advance the fixture; tests drive slices explicitly.
	game.set_process(false)
	game.user_paused = true
	game.save_path = "user://away_ui_save.json"
	game.checkpoint_path = "user://away_ui_checkpoint.json"
	return game


func _clean(game: VaultGame) -> void:
	_remove_test_save("user://away_ui_save.json")
	_remove_test_save("user://away_ui_checkpoint.json")
	_dispose(game)


func _won() -> VaultGame:
	var game := _fresh()
	game.user_paused = false
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	game.step_simulation(1.0)
	return game


func _running() -> VaultGame:
	var game := _won()
	_assert_true(game.start_keep_running(), "a real seal win starts KEEP RUNNING")
	game.user_paused = true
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
	game.player_orders.refresh()
	return game


func _descendant_ids(node: Node) -> Array[int]:
	var ids: Array[int] = []
	for child: Node in node.get_children():
		ids.append(child.get_instance_id())
		ids.append_array(_descendant_ids(child))
	return ids


func _card_open(orders: PlayerOrders) -> bool:
	return orders.away_panel.visible and orders.away_panel.is_visible_in_tree()


func _visible_lines(orders: PlayerOrders) -> Array[String]:
	var texts: Array[String] = []
	for line: Label in orders.away_lines:
		if line.visible:
			texts.append(line.text)
	return texts


func _summary_texts(orders: PlayerOrders, report: Dictionary) -> Array[String]:
	var texts: Array[String] = []
	for pair: Array in orders.away_summary(report):
		texts.append(str(pair[0]))
	return texts


func _width(control: Control, text: String) -> float:
	return control.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, control.get_theme_font_size("font_size")).x


func _test_hidden_by_default() -> void:
	var game := _running()
	var orders := game.player_orders
	_assert_false(_card_open(orders), "a KR vault without an absence has no return card")
	_assert_false(orders._away_backdrop.visible, "no backdrop blocks the map")
	var ids := _descendant_ids(orders.away_panel)
	_assert_true(ids.size() >= 8 + orders.away_lines.size(), "the card is built once with its title, bar, day line, lines and buttons")
	for index in 200:
		orders.refresh()
	_assert_false(_card_open(orders), "200 refreshes never open the card")
	_assert_equal(_descendant_ids(orders.away_panel), ids, "200 refreshes with no frame keep every card node")
	_assert_false(orders.is_briefing_open(), "the hidden card is not a modal")
	_clean(game)


func _test_never_prewin() -> void:
	var game := _fresh()
	var orders := game.player_orders
	_assert_false(game.start_away_catchup(400, 600), "pre-win cannot start a replay")
	game.away_progress.emit(0, 400, 3)
	game.away_finished.emit(VaultAway.empty_report())
	_assert_false(_card_open(orders), "stray signals before the win never open the card")
	_clean(game)
	var won := _won()
	_assert_true(won.ended and won.outcome == "win", "fixture shows the win panel")
	_assert_false(won.start_away_catchup(400, 600), "the win panel cannot start a replay")
	won.away_finished.emit(VaultAway.empty_report())
	_assert_false(_card_open(won.player_orders), "the win panel never shows the return card")
	_clean(won)
	var kr := _running()
	var report := kr.run_away_catchup(0)
	_assert_equal(report.ran_ticks, 0, "zero credit runs nothing")
	_assert_false(_card_open(kr.player_orders), "zero credit shows nothing at all")
	_clean(kr)


func _test_replay_flow() -> void:
	var game := _running()
	var orders := game.player_orders
	await _layout()
	var ids := _descendant_ids(orders.away_panel)
	var next_before := orders.objective_label.text
	var reports: Array[Dictionary] = []
	game.away_finished.connect(func(report: Dictionary) -> void: reports.append(report))
	game.away_ticks_per_frame = 37
	var start_day := game.keep_running_day()
	# A cold LOAD starts the replay before any frame refreshed the HUD; the card must paint it from the loaded vault.
	orders.objective_label.text = "STALE BOOT TEXT"
	_assert_true(game.start_away_catchup(1200, 1080), "a KR vault starts a 1200-tick replay")
	_assert_equal(orders.objective_label.text, next_before, "opening the card repaints Next from the loaded vault once")
	_assert_true(_card_open(orders), "progress opens the card")
	_assert_equal(orders.away_title.text, "CATCHING UP", "the first state is CATCHING UP")
	_assert_true(orders.away_bar.visible and orders.away_day_label.visible, "bar and day line show while catching up")
	_assert_false(orders.away_button_row.visible, "no buttons while catching up")
	_assert_equal(orders.away_day_label.text, "Day %d · 0 of 3 days" % start_day, "the day line starts at zero of three days")
	_assert_true(orders.is_briefing_open(), "the card is modal")
	var last_text := orders.away_day_label.text
	var last_day := start_day
	var day_changes := 0
	var slices := 0
	var last_bar := 0.0
	while game.away_active():
		game._advance_away_slice()
		orders.refresh()
		slices += 1
		if game.away_active():
			var day := game.keep_running_day()
			if day == last_day:
				_assert_equal(orders.away_day_label.text, last_text, "the day line changes only with the vault day")
			else:
				day_changes += 1
				_assert_equal(orders.away_day_label.text, "Day %d · %d of 3 days" % [day, day - start_day], "the day line follows each rollover")
				last_day = day
				last_text = orders.away_day_label.text
			_assert_true(orders.away_bar.value >= last_bar and orders.away_bar.value <= 1.0, "the bar never moves backwards")
			_assert_true(day_changes == 0 or orders.away_bar.value > 0.0, "the bar shows progress after a rollover")
			last_bar = orders.away_bar.value
		_assert_equal(orders.objective_label.text, next_before, "Next keeps its pre-replay text during slice %d" % slices)
		_assert_equal(_descendant_ids(orders.away_panel), ids, "progress updates reuse every card node")
	_assert_true(day_changes >= 2, "the replay crossed rollovers")
	_assert_equal(reports.size(), 1, "the replay finishes once")
	await _layout()
	_assert_true(_card_open(orders), "the summary stays open after the replay")
	_assert_equal(orders.away_title.text, "WELCOME BACK", "the summary title welcomes the player back")
	_assert_equal(orders.away_subtitle.text, "You were away 18m", "the subtitle under it shows the absence")
	_assert_false(orders.away_bar.visible or orders.away_day_label.visible, "the progress widgets hide in the summary")
	_assert_true(orders.away_button_row.visible, "both buttons show in the summary")
	if reports.size() == 1:
		_assert_equal(_visible_lines(orders), _summary_texts(orders, reports[0]), "the card shows exactly the report's summary lines")
	for frame in 10:
		orders.refresh()
		await process_frame
	_assert_equal(orders.objective_label.text, next_before, "Next stays unchanged until the summary closes")
	_assert_equal(_descendant_ids(orders.away_panel), ids, "the summary reuses every card node")
	for index in 200:
		orders.refresh()
	_assert_equal(_descendant_ids(orders.away_panel), ids, "200 refreshes with the summary open keep every node")
	orders.away_stay_button.pressed.emit()
	_assert_false(_card_open(orders) or orders._away_backdrop.visible, "STAY PAUSED closes the card")
	_assert_true(game.user_paused, "STAY PAUSED leaves the vault paused")
	_assert_equal(_descendant_ids(orders.away_panel), ids, "closing keeps every node for the next absence")
	_clean(game)


func _test_buttons() -> void:
	var game := _running()
	var orders := game.player_orders
	await _layout()
	game.run_away_catchup(400)
	await _layout()
	_assert_true(_card_open(orders), "a finished replay shows the summary")
	_assert_equal(orders.get_viewport().gui_get_focus_owner(), orders.away_resume_button, "keyboard focus lands on RESUME VAULT")
	_assert_equal(orders.away_resume_button.text, "RESUME VAULT", "resume label")
	_assert_equal(orders.away_stay_button.text, "STAY PAUSED", "stay label")
	_assert_true(game.is_simulation_paused(), "the open summary keeps the vault paused")
	orders.away_resume_button.pressed.emit()
	_assert_false(_card_open(orders), "RESUME VAULT closes the card")
	_assert_false(game.user_paused, "RESUME VAULT unpauses through acknowledge_away")
	_assert_false(game.is_simulation_paused(), "the vault runs again")
	_clean(game)


func _report(overrides: Dictionary) -> Dictionary:
	var report := VaultAway.empty_report()
	report.merge({"away_seconds": 3600, "credited_ticks": 4000, "ran_ticks": 4000, "day_from": 27, "day_to": 37,
		"meals_delta": 12, "salvage_delta": 64, "lowest_mood": 61, "lowest_name": "Bo"}, true)
	report.merge(overrides, true)
	return report


func _shapes() -> Array:
	var many := [
		{"id": "comforts", "title": "STEADY CREW", "reward": 15}, {"id": "day30", "title": "DAY 30", "reward": 30},
		{"id": "fed", "title": "WELL FED", "reward": 20}, {"id": "day45", "title": "DAY 45", "reward": 45},
		{"id": "anniversary", "title": "ANNIVERSARY", "reward": 25},
	]
	return [
		["plain", _report({"all_steady": true})],
		["claims > 3", _report({"claims": many, "claimed_salvage": 135})],
		["one claim", _report({"claims": [many[0]], "claimed_salvage": 15})],
		["stop", _report({"ran_ticks": 400, "day_to": 28, "stop": "mood", "stop_name": "Bo", "stop_value": 19})],
		["oxygen stop", _report({"ran_ticks": 50, "day_to": 27, "stop": "oxygen"})],
		["rollback", _report({"ran_ticks": 900, "day_to": 27, "meals_delta": 0, "salvage_delta": 0, "rolled_back": true})],
		["capped", _report({"away_seconds": 1000000000, "credited_ticks": 4800, "ran_ticks": 4800, "day_to": 39, "capped": true, "claims": many, "claimed_salvage": 135})],
		["long names, big numbers", _report({"away_seconds": 99 * 86400, "day_from": 9998, "day_to": 10010, "meals_delta": -1234, "salvage_delta": 99999, "lowest_name": "Wilhelmina", "stop": "health", "stop_name": "Wilhelmina", "stop_value": 59, "capped": true})],
	]


func _test_fit() -> void:
	var game := _running()
	var orders := game.player_orders
	await _layout()
	var view := Rect2(Vector2.ZERO, Vector2(1280, 720))
	for shape: Array in _shapes():
		var report: Dictionary = shape[1]
		orders._on_away_finished(report)
		await _layout()
		var lines := _visible_lines(orders)
		_assert_equal(lines, _summary_texts(orders, report), "%s: the card shows every summary line" % shape[0])
		_assert_true(lines.size() <= orders.away_lines.size(), "%s: the card has a label for every line" % shape[0])
		_assert_true(_width(orders.away_title, orders.away_title.text) <= CONTENT_WIDTH, "%s: the title fits" % shape[0])
		for line: Label in orders.away_lines:
			if line.visible:
				_assert_true(line.size.x <= CONTENT_WIDTH + 0.5, "%s: the line keeps the card width" % shape[0])
				# Every line, the stop fact and its advice included, stays on one row.
				_assert_true(line.get_line_count() <= 1, "%s: '%s' fits in one row" % [shape[0], line.text])
				_assert_true(_width(line, line.text) <= CONTENT_WIDTH, "%s: '%s' fits" % [shape[0], line.text])
		var rect := orders.away_panel.get_global_rect()
		_assert_true(view.encloses(rect), "%s: the card stays on the 1280x720 screen (%s)" % [shape[0], str(rect)])
		_assert_true(rect.size.y <= 360.0, "%s: the card stays near 520x300 (%s)" % [shape[0], str(rect.size)])
		orders._close_away_card(false)
	# The widest CATCHING UP line.
	orders._on_away_progress(0, 4800, 9999)
	orders._on_away_progress(4400, 4800, 10010)
	await _layout()
	_assert_true(_width(orders.away_day_label, orders.away_day_label.text) <= CONTENT_WIDTH, "the widest day line fits")
	_assert_true(view.encloses(orders.away_panel.get_global_rect()), "the CATCHING UP card stays on screen")
	orders._close_away_card(false)
	_clean(game)


func _test_tick_zero_stop() -> void:
	var game := _running()
	var orders := game.player_orders
	game.residents[0].needs.mood = 19.0
	orders._set_architect_tab("build")
	_assert_true(orders.architect_panel.visible, "the BUILD palette is open before the absence")
	var report := game.run_away_catchup(4000)
	await _layout()
	_assert_equal(report.ran_ticks, 0, "trouble at tick zero runs nothing")
	_assert_equal(report.stop, "mood", "the guard names the trouble")
	_assert_true(_card_open(orders), "a credited load that stops at tick zero still shows the card")
	var stop_line := "%s ran low on mood (19) on Day %d." % [game.residents[0].resident_name, game.keep_running_day()]
	_assert_equal(_visible_lines(orders), [stop_line, "Your crew needs you. Check Next."] as Array[String], "a zero-day stop shows only the stop fact and its advice")
	_assert_false(orders.architect_panel.visible, "the BUILD palette is hidden under the card")
	orders.away_stay_button.pressed.emit()
	_assert_true(orders.architect_panel.visible, "closing the card brings the BUILD palette back")
	_clean(game)
