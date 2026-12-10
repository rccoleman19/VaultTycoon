extends "res://tests/test_runner.gd"

const VaultAway := preload("res://scripts/vault_away.gd")
const MILESTONES := preload("res://scripts/vault_milestones.gd")
const CLOCK_NOW := 3000000
const POLISH_SAVE := "user://test_polish_ui.json"
const POLISH_CHECKPOINT := "user://test_polish_ui_checkpoint.json"
const STEADY := "The crew held the vault steady. Nothing changed."


func _run() -> void:
	await _frame_case("WELCOME BACK: title, subtitle, lead, muted span, non-zero rewards, one claims line", _test_welcome_copy)
	await _frame_case("the guard stop names the resident, stat, value and day", _test_stop_copy)
	await _frame_case("a zero-day or rolled-back report says only that nothing changed", _test_zero_day)
	await _frame_case("both away cards hug their content, centred, on 1280x720", _test_card_fits_content)
	await _frame_case("a late claim reads (late) in the banner, status and card; an on-time one does not", _test_late_label)
	await _frame_case("the first claim leads the Eko welcome instead of folding behind it", _test_claim_priority)
	await _frame_case("the milestones card uses body-size text and a 10 px bar", _test_milestones_legible)
	print("")
	if _failure_count == 0:
		print("POLISH UI TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("POLISH UI TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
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
	game.set_process(false)
	game.user_paused = true
	game.save_path = POLISH_SAVE
	game.checkpoint_path = POLISH_CHECKPOINT
	return game


func _clean(game: VaultGame) -> void:
	_remove_test_save(POLISH_SAVE)
	_remove_test_save(POLISH_CHECKPOINT)
	_dispose(game)


func _running() -> VaultGame:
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
	_assert_true(game.start_keep_running(), "a real seal win starts KEEP RUNNING")
	game.user_paused = true
	_set_needs(game, 50.0)
	return game


func _set_needs(game: VaultGame, mood: float) -> void:
	for resident: VaultResident in game.residents:
		resident.needs.food = 100.0
		resident.needs.rest = 100.0
		resident.needs.mood = mood
		resident.needs.health = 100.0


# The real Annex completion: Eko moves in and the ladder goes live, the welcome still showing.
func _live_ladder() -> VaultGame:
	var game := _running()
	game.annex_meals = VaultGame.ANNEX_MEALS - 1
	game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1
	game.food_system.meals = 20
	game.food_system.salvage = 20
	for tick in 60:
		game._advance_annex(0.1)
	_assert_true(game.annex_done and game.annex_resident() != null, "the real Annex completion grants Eko")
	_assert_true(game.milestones_active(), "the ladder is live")
	_set_needs(game, 50.0)
	return game


func _roll_to_day(game: VaultGame, day: int) -> void:
	game.keep_running_seconds = float(day - DayCycle.DAYS_TO_SURVIVE - 2) * DayCycle.SECONDS_PER_DAY + 0.05
	var left := DayCycle.SECONDS_PER_DAY - fmod(game.keep_running_seconds, DayCycle.SECONDS_PER_DAY) + 0.05
	game._advance_keep_running(left)
	_assert_equal(game.keep_running_day(), day, "the rollover reaches HUD Day %d" % day)


func _report(overrides: Dictionary) -> Dictionary:
	var report := VaultAway.empty_report()
	report.merge({"away_seconds": 3600, "credited_ticks": 4000, "ran_ticks": 4000, "day_from": 20, "day_to": 30,
		"meals_delta": 30, "salvage_delta": 45, "lowest_mood": 61, "lowest_name": "Bo", "all_steady": true}, true)
	report.merge(overrides, true)
	return report


func _visible_lines(orders: PlayerOrders) -> Array[String]:
	var texts: Array[String] = []
	for line: Label in orders.away_lines:
		if line.visible:
			texts.append(line.text)
	return texts


func _show(orders: PlayerOrders, report: Dictionary) -> Array[String]:
	orders._on_away_finished(report)
	await _layout()
	return _visible_lines(orders)


func _test_welcome_copy() -> void:
	var game := _running()
	var orders := game.player_orders
	await _layout()
	var claims := [{"id": "day20", "title": "DAY 20", "reward": 20}, {"id": "day30", "title": "DAY 30", "reward": 30}]
	var lines := await _show(orders, _report({"claims": claims, "claimed_salvage": 50, "salvage_delta": 45}))
	_assert_equal(orders.away_title.text, "WELCOME BACK", "the title is just WELCOME BACK")
	_assert_true(orders.away_subtitle.visible, "the subtitle shows")
	_assert_equal(orders.away_subtitle.text, "You were away 1h 0m", "the subtitle names the absence")
	_assert_true(orders.away_subtitle.get_theme_font_size("font_size") < orders.away_title.get_theme_font_size("font_size"), "the subtitle is smaller than the title")
	_assert_equal(lines, [
		"Your vault ran 10 days while you were away",
		"Day 20 → Day 30",
		"+30 meals · +45 salvage",
		"MILESTONES  DAY 20 +20 · DAY 30 +30",
		"of which milestones +50 salvage",
		"The crew are doing well",
	] as Array[String], "the full summary in order")
	var muted := orders.away_lines[1]
	_assert_true(muted.get_theme_font_size("font_size") < orders.away_lines[0].get_theme_font_size("font_size"), "the day span is muted under the lead")
	# The milestones line repeating the salvage line is dropped; zero rewards are dropped.
	lines = await _show(orders, _report({"claims": claims, "claimed_salvage": 50, "salvage_delta": 50, "meals_delta": 0}))
	_assert_equal(lines, [
		"Your vault ran 10 days while you were away",
		"Day 20 → Day 30",
		"+50 salvage",
		"MILESTONES  DAY 20 +20 · DAY 30 +30",
		"The crew are doing well",
	] as Array[String], "no +0 meals and no repeated milestone salvage")
	lines = await _show(orders, _report({"day_to": 21, "meals_delta": 0, "salvage_delta": 0, "all_steady": false, "capped": true, "away_seconds": 99999}))
	_assert_equal(lines, [
		"Your vault ran 1 day while you were away",
		"Day 20 → Day 21",
		"Lowest mood: Bo 61",
		"Time away beyond 3 h isn't counted.",
	] as Array[String], "one day, no rewards line at all, the cap hint last")
	lines = await _show(orders, _report({"meals_delta": -12}))
	_assert_true(lines.has("+45 salvage") and lines.has("-12 meals"), "a loss keeps its sign, on its own line")
	var loss_label := orders.away_lines[lines.find("-12 meals")]
	_assert_equal(loss_label.get_theme_color("font_color"), orders.AWAY_LINE_STYLES.loss[1], "a loss reads in the warning tone")
	_assert_true(loss_label.get_theme_color("font_color") != orders.AWAY_LINE_STYLES.reward[1], "a loss never reads reward green")
	for line: String in _visible_lines(orders):
		_assert_false(line.contains("->"), "'%s' uses an arrow, not ->" % line)
		_assert_false(line.contains("+0 "), "'%s' has no +0" % line)
	var many: Array = []
	for index in 5:
		many.append({"id": "x%d" % index, "title": "STEADY CREW", "reward": 15})
	lines = await _show(orders, _report({"claims": many, "claimed_salvage": 75}))
	var claim_line := orders.away_lines[3]
	_assert_true(claim_line.text.begins_with("MILESTONES  ") and claim_line.text.ends_with("more"), "five claims fold to +K more")
	_assert_equal(claim_line.get_line_count(), 1, "the claims stay on one line")
	orders._close_away_card(false)
	_clean(game)


func _test_stop_copy() -> void:
	var game := _running()
	var orders := game.player_orders
	await _layout()
	var lines := await _show(orders, _report({"day_from": 14, "day_to": 15, "stop": "food", "stop_name": "Ari", "stop_value": 14}))
	_assert_true(lines.has("Ari ran low on food (14) on Day 15."), "the stop names Ari, food, 14 and Day 15")
	_assert_equal(lines[lines.find("Ari ran low on food (14) on Day 15.") + 1], "Your crew needs you. Check Next.", "the advice follows on its own row")
	_assert_false(lines.has("The crew are doing well"), "a stop replaces the crew line")
	for text: String in ["Ari ran low on food (14) on Day 15.", "Your crew needs you. Check Next."]:
		_assert_equal(orders.away_lines[lines.find(text)].get_line_count(), 1, "'%s' stays on one row; Next. never wraps alone" % text)
	lines = await _show(orders, _report({"day_from": 14, "day_to": 16, "stop": "oxygen"}))
	_assert_true(lines.has("The air ran low on Day 16.") and lines.has("Your crew needs you. Check Next."), "an oxygen stop names the air")
	# The real guard at tick zero: the resident's actual name, stat and value.
	orders._close_away_card(false)
	game.residents[1].needs.food = 14.0
	var report := game.run_away_catchup(4000)
	await _layout()
	_assert_equal(report.ran_ticks, 0, "trouble at tick zero runs nothing")
	_assert_equal(_visible_lines(orders), ["%s ran low on food (14) on Day %d." % [game.residents[1].resident_name, game.keep_running_day()], "Your crew needs you. Check Next."] as Array[String], "the real stop shows the real resident, value and day alone")
	orders.away_stay_button.pressed.emit()
	_clean(game)


func _test_zero_day() -> void:
	var game := _running()
	var orders := game.player_orders
	await _layout()
	var lines := await _show(orders, _report({"day_to": 20, "meals_delta": 0, "salvage_delta": 0, "all_steady": false}))
	_assert_equal(lines, [STEADY] as Array[String], "a zero-day report shows only the steady line")
	_assert_equal(orders.away_title.text, "WELCOME BACK", "the zero-day card is still a welcome")
	lines = await _show(orders, _report({"day_to": 25, "meals_delta": 9, "salvage_delta": 9, "rolled_back": true, "capped": true}))
	_assert_equal(lines, [STEADY] as Array[String], "a rolled-back report shows only the steady line")
	orders._close_away_card(false)
	_clean(game)


func _assert_hugs(orders: PlayerOrders, context: String) -> void:
	var view := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var rect := orders.away_panel.get_global_rect()
	_assert_true(view.encloses(rect), "%s: the card stays on screen (%s)" % [context, str(rect)])
	_assert_true(absf(rect.get_center().x - 640.0) <= 1.0 and absf(rect.get_center().y - 360.0) <= 1.0, "%s: the card is centred (%s)" % [context, str(rect)])
	var last_bottom := 0.0
	for child: Node in orders.away_panel.get_child(0).get_child(0).get_children():
		if child is Control and (child as Control).visible:
			last_bottom = maxf(last_bottom, (child as Control).get_global_rect().end.y)
	# 18 px bottom margin plus the panel border; no empty bottom third.
	_assert_true(rect.end.y - last_bottom <= 24.0, "%s: no empty space below the content (%.1f px)" % [context, rect.end.y - last_bottom])


func _test_card_fits_content() -> void:
	var game := _running()
	var orders := game.player_orders
	await _layout()
	orders._on_away_progress(0, 4800, 20)
	await _layout()
	_assert_hugs(orders, "CATCHING UP")
	_assert_false(orders.away_subtitle.visible, "CATCHING UP has no subtitle")
	var catching := orders.away_panel.size.y
	await _show(orders, _report({"day_to": 20, "meals_delta": 0, "salvage_delta": 0}))
	_assert_hugs(orders, "zero-day")
	await _show(orders, _report({"claims": [{"id": "day20", "title": "DAY 20", "reward": 20}], "claimed_salvage": 20, "stop": "health", "stop_name": "Wilhelmina", "stop_value": 59, "day_to": 10010, "day_from": 9998, "capped": true}))
	_assert_hugs(orders, "the tallest report")
	_assert_true(orders.away_panel.size.y < 360.0, "the tallest report stays near the old card size")
	_assert_true(catching < 300.0, "CATCHING UP is shorter than the old fixed 300 px")
	orders._close_away_card(false)
	_clean(game)


func _test_late_label() -> void:
	var game := _live_ladder()
	var orders := game.player_orders
	game.milestone_claimed_ids.assign(["comforts", "fed", "steady"])
	_roll_to_day(game, 20)
	orders.refresh()
	await _layout()
	var on_time := "MILESTONE · DAY 20 · +20 salvage"
	_assert_true(orders.alert_list.has(on_time), "the on-time banner is the plain claim")
	_assert_equal(orders.milestones_last_claim_label.text, on_time, "the on-time card line is the plain claim")
	_assert_false(orders.alert_label.text.contains("late") or orders.tool_status.text.contains("late"), "nothing says late on time")
	_roll_to_day(game, 33)
	orders.refresh()
	await _layout()
	var late := "MILESTONE · DAY 30 (late) · +30 salvage"
	_assert_true(orders.alert_list.has("MILESTONE · DAY 30 · +30 (late)"), "the late banner trades the unit for (late)")
	var font := orders.alert_label.get_theme_font("font")
	var font_size := orders.alert_label.get_theme_font_size("font_size")
	_assert_true(font.get_string_size("MILESTONE · DAY 30 · +30 (late)", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= orders.alert_label.size.x, "the late banner fits the alert line without wrapping")
	_assert_equal(orders.milestones_last_claim_label.text, late, "the card's last claim reads (late)")
	_assert_equal(orders.tool_status.text, "SELECT // " + late, "the command bar reads (late)")
	_assert_equal(game.milestone_last_claim_text, "MILESTONE · DAY 30 · +30 salvage", "the game's own text stays unchanged")
	_assert_equal(orders.milestone_claim_display("MILESTONE · ANNIVERSARY · DAY 75 · +25 salvage", true), "MILESTONE · ANNIVERSARY · DAY 75 (late) · +25 salvage", "anniversaries mark late before the reward")
	_assert_equal(orders.milestone_claim_display("", true), "", "an empty claim stays empty")
	_dispose(game)


func _test_claim_priority() -> void:
	var game := _live_ladder()
	var orders := game.player_orders
	game.food_system.meals = 200
	for kind: int in [VaultBuilding.Kind.RECREATION_CONSOLE, VaultBuilding.Kind.MEDICAL_BED]:
		_add_completed_building(game, kind, game._annex_free_cells(1)[0])
	game.power_grid.recalculate(game.buildings)
	game.keep_running_seconds = DayCycle.SECONDS_PER_DAY - 0.1
	game._advance_keep_running(0.2)
	_assert_true(game.annex_welcome_left > 0.0, "the Eko welcome is still showing")
	var claim := game.milestone_last_claim_text
	_assert_equal(claim, MILESTONES.claim_text("comforts", 0), "the first claim is HOME COMFORTS")
	# Both notices compete for the rail; the claim must be the one that stays on it.
	orders.refresh()
	await _layout()
	_assert_equal(orders.alert_list.find(claim), orders.alert_list.find("NEW CREW · EKO MOVES IN") - 1, "the claim sits just ahead of the welcome")
	var shown := orders.alert_list.size() - orders.alert_hidden_count
	_assert_true(orders.alert_list.find(claim) >= 0 and orders.alert_list.find(claim) < shown, "the claim is on the alert line, not folded into +K more")
	_assert_true(_squash(orders.alert_label.text).contains(_squash(claim)), "the alert line shows the claim text")
	_assert_equal(orders.alert_label.get_theme_color("font_color"), Color("75d4b4"), "claim plus welcome stays informational green")
	_dispose(game)


# The alert line wraps with newlines, no-break spaces and drops a separator at a wrap; compare the words only.
func _squash(text: String) -> String:
	return text.replace("\u00a0", "").replace("\n", "").replace(" ", "").replace("·", "")


func _test_milestones_legible() -> void:
	var game := _live_ladder()
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	_assert_true(orders.milestones_card.is_visible_in_tree(), "the card shows")
	_assert_true(orders.milestones_goal_label.get_theme_font_size("font_size") >= orders.objective_label.get_theme_font_size("font_size"), "the goal is HUD body size")
	_assert_true(orders.milestones_progress.size.y >= 10.0, "the bar is at least 10 px (%.1f)" % orders.milestones_progress.size.y)
	_assert_true(root.get_visible_rect().encloses(orders.milestones_card.get_global_rect()), "the card stays on the 1280x720 screen")
	_dispose(game)
