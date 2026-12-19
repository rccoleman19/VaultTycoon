extends "res://tests/test_crew_grade.gd"

const ON_TRACK := "CREW ★★★ · on track"
const HATCH := "CREW ★★☆ · hatch opened"
const RISK := "CREW ★★☆ · BREAK RISK"
const CRITICAL := "CREW ★★☆ · CRITICAL"
const LOST := "CREW ★★☆ · crew lost"
const ONE_STAR := "CREW ★☆☆"
const TIP := "Projected crew rating if the shift were won now."
const FULL_TIP := TIP + " Keep every crew member alive and steady, and keep the hatch closed."
const HATCH_LINE := "\nhatch opened (permanent)"
const LOST_LINE := "\n1 of 4 crew lost (permanent)"
const RISK_LINE := "\n1 survivor at BREAK RISK (can recover)"
const CRITICAL_LINE := "\n1 survivor CRITICAL (can recover)"


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("the pinned rating starts hidden and waits for HUD refresh", _test_placement)
	# A missing label (including on the old build) is an assertion failure, not a null dereference.
	if _failure_count == 0:
		_run_case("condition changes and recovery while paused", _test_conditions)
		_run_case("opening, sealing and paused LOAD preserve the hatch penalty", _test_hatch_load)
		_run_case("death recap, resume, multiple failures and final loss", _test_casualties)
		_run_case("live stars match all three win panels", _test_win_grades)
		_run_case("victory pending, Keep Running and away cards", _test_shift_end)
		_run_case("HUD refresh leaves the snapshot and records unchanged", _test_read_only)
		await _test_layout()

	if _failure_count == 0:
		print("CREW RATING LIVE TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("CREW RATING LIVE TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [
			_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _spawn_game() -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	game.tree_exiting.connect(func() -> void:
		for path: String in [game.records_path, game.best_path, game.audio_prefs_path]:
			_remove_test_save(path), CONNECT_ONE_SHOT)
	PrivateSave.apply(game)
	game.records_path = game.save_path + ".records"
	game.best_path = game.save_path + ".best"
	game.audio_prefs_path = game.save_path + ".cfg"
	game.idle_start_prefs_path = game.audio_prefs_path
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	game.set_process(false)
	return game


func _shift() -> VaultGame:
	var game := _spawn_game()
	game.new_game(true, 0x0022, 5)
	game.begin_shift()
	return game


func _rating(game: VaultGame) -> Label:
	return game.player_orders.find_child("CrewRatingLive", true, false) as Label


func _expect_rating(game: VaultGame, expected: String, color: Color, tip: String) -> void:
	game.player_orders.refresh()
	var label := _rating(game)
	_assert_true(label.is_visible_in_tree(), expected + " is visible")
	_assert_equal(label.text, expected, "projected grade and short reason")
	_assert_equal(label.get_theme_color("font_color"), color, expected + " colour")
	_assert_equal(label.tooltip_text, tip, expected + " tooltip")


func _test_placement() -> void:
	var game := _spawn_game()
	var orders := game.player_orders
	var label := _rating(game)
	_assert_true(label != null, "CrewRatingLive exists as a Label")
	if label == null:
		_dispose(game)
		return
	_assert_false(label.visible, "created hidden")
	_assert_equal(label.text, "", "no build-time paint")
	var toggle := orders.details_toggle
	var row := toggle.get_parent()
	_assert_true(row is HBoxContainer and row == label.get_parent(), "shares the DETAILS HBox")
	_assert_true(row.get_parent() is VBoxContainer and not orders.right_scroll.is_ancestor_of(row), "pinned in summary")
	_assert_equal(row.get_parent().get_child_count(), 12, "no new summary row")
	_assert_true(label.get_index() < toggle.get_index(), "rating precedes DETAILS")
	_assert_equal(label.focus_mode, Control.FOCUS_NONE, "never takes focus")
	_assert_equal(label.mouse_filter, Control.MOUSE_FILTER_STOP, "receives tooltip hover")
	_assert_equal(label.get_theme_font_size("font_size"), 13, "rating font size")
	_assert_equal(label.horizontal_alignment, HORIZONTAL_ALIGNMENT_LEFT, "left aligned")
	_assert_equal(label.vertical_alignment, VERTICAL_ALIGNMENT_CENTER, "vertically centred")
	_assert_equal(toggle.size_flags_horizontal, Control.SIZE_EXPAND_FILL, "DETAILS fills the rest")
	_assert_equal(toggle.tooltip_text, "Show or hide remaining alerts, mood, power, air, hatch, and light readouts.", "original tooltip")
	game.new_game(true, 0x0022, 5)
	orders.refresh()
	_assert_true(orders.briefing_panel.is_visible_in_tree() and not label.visible, "hidden at numbered opening")
	orders.briefing_begin_button.pressed.emit()
	orders._set_architect_tab("build")
	_assert_false(game.tutorial_open, "BEGIN closes the briefing")
	_assert_false(label.visible, "BEGIN and BUILD wait for HUD refresh")
	_assert_equal(label.text, "", "still unpainted")
	_expect_rating(game, ON_TRACK, Color("75d4b4"), FULL_TIP)
	_dispose(game)


func _test_conditions() -> void:
	var game := _shift()
	game.user_paused = true
	game.residents[0].needs.mood = 9.0
	_expect_rating(game, RISK, Color("efc56b"), TIP + RISK_LINE)
	game.residents[1].needs.food = 10.0
	_expect_rating(game, RISK, Color("efc56b"), TIP + RISK_LINE + CRITICAL_LINE)
	game.residents[0].needs.mood = 60.0
	_expect_rating(game, CRITICAL, Color("efc56b"), TIP + CRITICAL_LINE)
	game.residents[1].needs.food = 80.0
	_expect_rating(game, ON_TRACK, Color("75d4b4"), FULL_TIP)
	_assert_true(game.user_paused, "recovery painted without resuming")
	_dispose(game)


func _seal(game: VaultGame) -> void:
	game.breach_system.add_delivery(BreachSystem.PATCH_COST)
	_assert_true(game.breach_system.apply_patch_work(BreachSystem.PATCH_WORK_SECONDS), "patch seals the hatch")
	# Manual delivery and patching bypass the workers who would retire the supply job.
	game.job_system.rebuild_from_state()


func _test_hatch_load() -> void:
	var game := _shift()
	_expect_rating(game, ON_TRACK, Color("75d4b4"), FULL_TIP)
	game.day_cycle.advance(game.breach_system.get_open_at())
	game.breach_system.advance(0.0, game.day_cycle.elapsed_seconds)
	_assert_true(game.breach_system.is_open(), "hatch opened this shift")
	_expect_rating(game, HATCH, Color("efc56b"), TIP + HATCH_LINE)
	_seal(game)
	_expect_rating(game, HATCH, Color("efc56b"), TIP + HATCH_LINE)
	_assert_true(game.save_game(false), "private mid-shift save")
	# Change the last painted grade so stale text cannot pass the LOAD check.
	game.residents[0].needs.rest = 5.0
	_expect_rating(game, ONE_STAR, Color("ef6860"), TIP + HATCH_LINE + CRITICAL_LINE)
	game.new_game(true)
	game.player_orders.refresh()
	_assert_false(_rating(game).visible, "return to seed zero clears visibility")
	_assert_true(game.load_game(), "LOAD the sealed numbered wing")
	_assert_true(game.user_paused and not game.ended and game.breach_system.is_sealed(), "paused mid-shift after LOAD")
	game._process(0.0)
	_assert_true(_rating(game).is_visible_in_tree(), "first paused HUD frame shows the rating")
	_assert_equal(_rating(game).text, HATCH, "first paused frame restores the hatch penalty")
	_expect_rating(game, HATCH, Color("efc56b"), TIP + HATCH_LINE)
	_dispose(game)


func _test_casualties() -> void:
	var game := _shift()
	var orders := game.player_orders
	orders.refresh()
	game.residents[3].kill()
	orders.refresh()
	_assert_true(game.outcome == "death" and not game.ended and orders.outcome_panel.visible, "resumable recap")
	_assert_false(_rating(game).visible, "hidden during death recap")
	orders.outcome_resume_button.pressed.emit()
	_assert_true(game.outcome == "" and not orders.outcome_panel.visible, "resumed live shift")
	_expect_rating(game, LOST, Color("efc56b"), TIP + LOST_LINE)
	_open_then_seal(game)
	_expect_rating(game, ONE_STAR, Color("ef6860"), TIP + LOST_LINE + HATCH_LINE)
	game.residents[0].needs.mood = 5.0
	game.residents[1].needs.rest = 5.0
	_expect_rating(game, ONE_STAR, Color("ef6860"), TIP + LOST_LINE + HATCH_LINE + RISK_LINE + CRITICAL_LINE)
	for i in 3:
		game.residents[i].kill()
	orders.refresh()
	_assert_true(game.ended and game.outcome == "loss" and orders.outcome_panel.visible, "loss panel")
	_assert_false(_rating(game).visible, "hidden on loss")
	_dispose(game)


func _test_win_grades() -> void:
	for stars in [3, 2, 1]:
		var game := _shift()
		var orders := game.player_orders
		game.breach_system.advance(0.0, game.breach_system.warning_at)
		game.acknowledge_breach_warning(true)
		if stars < 3:
			game.breach_system.advance(0.0, game.breach_system.get_open_at())
		_seal(game)
		if stars == 1:
			game.residents[0].needs.rest = 5.0
		game.day_cycle.advance(280.0 - VaultGame.SIMULATION_TICK)
		orders.refresh()
		var projected := _rating(game).text.get_slice(" ", 1)
		_assert_true(_rating(game).is_visible_in_tree(), "visible on last live frame")
		_assert_equal(projected, ["★☆☆", "★★☆", "★★★"][stars - 1], "literal last live stars")
		game._simulation_step(VaultGame.SIMULATION_TICK)
		orders.refresh()
		_assert_true(game.ended and game.outcome == "win" and orders.outcome_grade.is_visible_in_tree(), "real win panel")
		_assert_false(_rating(game).visible, "hidden on win")
		_assert_equal(orders.crew_grade().stars, stars, "win has expected grade")
		_assert_equal(orders.outcome_grade.text.get_slice(" ", 2), projected, "panel matches live stars")
		_dispose(game)


func _test_shift_end() -> void:
	var game := _shift()
	var orders := game.player_orders
	game.breach_system.advance(0.0, game.breach_system.get_open_at())
	game.day_cycle.advance(280.0)
	_expect_rating(game, HATCH, Color("efc56b"), TIP + HATCH_LINE)
	_assert_equal(orders.objective_label.text, "VICTORY PENDING // SEAL HATCH", "pending remains live")
	_seal(game)
	game._simulation_step(VaultGame.SIMULATION_TICK)
	_assert_true(game.start_keep_running(), "enter Keep Running after the win")
	orders.refresh()
	_assert_false(_rating(game).visible, "hidden in Keep Running")
	_assert_true(game.start_away_catchup(1), "start away replay")
	_assert_true(game.away_active() and orders.is_away_card_open() and orders.away_title.text == "CATCHING UP", "catch-up card")
	orders.refresh()
	_assert_false(_rating(game).visible, "hidden during replay")
	game._advance_away_slice()
	_assert_true(not game.away_active() and orders.is_away_card_open() and orders.away_title.text == "WELCOME BACK", "report card")
	_assert_false(_rating(game).visible, "hidden on the report")
	_dispose(game)


func _test_read_only() -> void:
	var game := _shift()
	game.residents[1].needs.rest = 5.0
	var before := JSON.stringify(game.create_snapshot())
	for i in 3:
		game.player_orders.refresh()
	_assert_equal(JSON.stringify(game.create_snapshot()), before, "refresh leaves save snapshot unchanged")
	for path: String in [game.records_path, game.best_path]:
		for suffix: String in ["", ".tmp", ".bak"]:
			_assert_false(FileAccess.file_exists(path + suffix), "refresh writes no " + path + suffix)
	_dispose(game)


func _text_width(control: Control, text: String) -> float:
	var size := control.get_theme_font_size("font_size")
	return control.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


# Measure the actual containers in both positions, including the button's style margins.
func _check_row(game: VaultGame, expected: String, closed_height: float) -> void:
	var orders := game.player_orders
	var toggle := orders.details_toggle
	var row := toggle.get_parent() as HBoxContainer
	var label := _rating(game)
	orders.refresh()
	if orders.details_box.visible:
		toggle.pressed.emit()
	for expanded in [false, true]:
		for frame in 6:
			await process_frame
		var rect := row.get_global_rect()
		_assert_equal(rect.size, Vector2(284, 31), "unchanged row size")
		_assert_equal(toggle.size.y, 31.0, "unchanged button height")
		_assert_equal(toggle.text, "DETAILS ▾" if expanded else "DETAILS ▸", "DETAILS arrow")
		_assert_true(toggle.is_visible_in_tree() and rect.encloses(toggle.get_global_rect()), "button fits in row")
		_assert_true(not toggle.clip_text and toggle.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING, "button never trims")
		_assert_true(toggle.size.x >= toggle.get_combined_minimum_size().x and toggle.size.x >= _text_width(toggle, toggle.text), "button text and padding fit")
		if expected.is_empty():
			_assert_false(label.visible, "no rating on seed zero")
			_assert_equal(toggle.get_global_rect(), Rect2(983, 244, 284, 31), "seed zero keeps base rectangle")
		else:
			_assert_true(label.is_visible_in_tree() and label.text == expected, "measuring " + expected)
			_assert_true(rect.encloses(label.get_global_rect()) and label.get_global_rect().end.x <= toggle.global_position.x, "label fits left of toggle")
			_assert_true(not label.clip_text and label.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING, "label never trims")
			_assert_true(label.size.x >= _text_width(label, expected) and label.get_line_count() == 1, "full rating fits")
		_assert_equal(orders.details_box.visible, expanded, "button toggles DETAILS")
		if expanded:
			_assert_equal(orders.details_box.global_position.y - rect.end.y, 4.0, "base gap below row")
			_assert_equal(orders.right_scroll.size.y, closed_height + 8.0, "base open scroll height")
		else:
			_assert_equal(orders.right_scroll.size.y, closed_height, "base closed scroll height")
		toggle.pressed.emit()


func _test_layout() -> void:
	_case_count += 1
	_current_case = "1280x720 seed zero and every live string with DETAILS closed and open"
	print("[TEST] " + _current_case)
	var before := _failure_count
	var game := _spawn_game()
	game.player_orders.briefing_begin_button.pressed.emit()
	game.player_orders._set_architect_tab("build")
	_assert_false(_rating(game).visible, "seed zero BUILD capture has no rating")
	_assert_equal(_rating(game).text, "", "seed zero BUILD capture has no grade text")
	_assert_false(game.tutorial_open, "seed zero shift is running")
	await _check_row(game, "", 414.0)
	game.residents[0].needs.mood = 5.0
	game.player_orders.refresh()
	_assert_false(_rating(game).visible, "seed zero stays hidden with a condition penalty")
	_open_then_seal(game)
	game.player_orders.refresh()
	_assert_false(_rating(game).visible, "seed zero stays hidden after sealing")
	_dispose(game)

	game = _shift()
	await _check_row(game, ON_TRACK, 414.0)
	game.residents[0].needs.mood = 5.0
	await _check_row(game, RISK, 449.0)
	game.residents[0].needs.mood = 60.0
	game.residents[1].needs.food = 10.0
	await _check_row(game, CRITICAL, 414.0)
	game.residents[1].needs.food = 80.0
	game.residents[3].kill()
	game.resume_after_death()
	await _check_row(game, LOST, 414.0)
	_dispose(game)

	game = _shift()
	_open_then_seal(game)
	await _check_row(game, HATCH, 308.0)
	game.residents[1].needs.food = 10.0
	await _check_row(game, ONE_STAR, 308.0)
	_dispose(game)
	if _failure_count == before:
		print("[PASS] " + _current_case)
	else:
		_failed_case_count += 1
