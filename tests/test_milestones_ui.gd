extends "res://tests/test_runner.gd"

const MILESTONES := preload("res://scripts/vault_milestones.gd")
const RECORDS_PATH := "user://milestones_ui_records.json"
const SELECT_HELP := "SELECT // Select a living resident, then [R] to draft/undraft. Right-click: drafted = move; undrafted = force context job."


func _run() -> void:
	_run_case("the card stays hidden until KEEP RUNNING has a real Annex resident", _test_activation)
	_run_case("win, loss and resident-death panels hide milestone feedback", _test_outcomes)
	_run_case("milestone Next preserves comfort and inactive stable fallbacks", _test_next_fallbacks)
	await _frame_case("every goal, Next, claim and anniversary countdown fits at 1280x720", _test_milestone_fit)
	await _frame_case("derived next-wing perks fit and update only with the status snapshot", _test_perks)
	await _frame_case("the crowded right HUD contains every milestone label without overlap", _test_crowded_layout)
	_run_case("card and Next texts stay fixed through refreshes and within-day ticks", _test_stable_text)
	await _frame_case("milestone descendants and folded alert rows survive 200 refreshes", _test_node_reuse)
	_run_case("claims share their exact status and alert text for thirty seconds", _test_claim_feedback)
	print("")
	if _failure_count == 0:
		print("MILESTONES UI TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("MILESTONES UI TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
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
	var game := _spawn_game()
	game.begin_shift()
	# Layout frames must not advance the fixture or replace its explicit refresh.
	game.set_process(false)
	game.user_paused = true
	return game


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
	# The old fixtures use this same guard against the unrelated reclaim pointer.
	game.reclaim_active = true
	_set_needs(game, 50.0)
	return game


func _set_needs(game: VaultGame, mood: float) -> void:
	for resident: VaultResident in game.residents:
		resident.needs.food = 100.0
		resident.needs.rest = 100.0
		resident.needs.mood = mood
		resident.needs.health = 100.0


func _finish_annex(game: VaultGame) -> void:
	game.annex_meals = VaultGame.ANNEX_MEALS - 1
	game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1
	game.food_system.meals = 20
	game.food_system.salvage = 20
	for tick in 60:
		game._advance_annex(0.1)
	_assert_true(game.annex_done and game.annex_resident() != null, "real Annex completion moves Eko in")
	_set_needs(game, 100.0)


func _add_comforts(game: VaultGame, completed := true) -> void:
	for kind: int in VaultGame.COMFORT_KINDS:
		var building := _add_completed_building(game, kind, game._annex_free_cells(1)[0])
		building.complete = completed
	game.power_grid.recalculate(game.buildings)


func _active() -> VaultGame:
	var game := _running()
	_finish_annex(game)
	# Complete the existing survival and surplus-food offers so Next reaches the ladder.
	for kind: int in [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.AIR_RECYCLER, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add_completed_building(game, kind, game._annex_free_cells(1)[0])
	game.power_grid.recalculate(game.buildings)
	game.oxygen_system.refresh_rates(game.residents, game.buildings, false)
	game.food_system.meals = 200
	game.player_orders.refresh()
	return game


func _rollover(game: VaultGame) -> void:
	var left := DayCycle.SECONDS_PER_DAY - fmod(game.keep_running_seconds, DayCycle.SECONDS_PER_DAY) + 0.05
	game._advance_keep_running(left)
	game.player_orders.refresh()


func _roll_to_day(game: VaultGame, day: int) -> void:
	game.keep_running_seconds = float(day - DayCycle.DAYS_TO_SURVIVE - 2) * DayCycle.SECONDS_PER_DAY + 0.05
	_rollover(game)
	_assert_equal(game.keep_running_day(), day, "fixture reaches HUD Day %d" % day)


func _test_activation() -> void:
	var game := _fresh()
	var orders := game.player_orders
	orders.refresh()
	_assert_false(orders.milestones_card.visible, "ordinary wing has no milestone card")
	for tick in 100:
		game._advance_keep_running(0.1)
		orders.refresh()
	_assert_false(orders.milestones_card.visible, "a wing that never kept running stays hidden")
	_assert_false(orders.objective_label.text.contains("MILESTONE"), "ordinary Next gains no milestone wording")
	_dispose(game)
	game = _won()
	orders = game.player_orders
	orders.refresh()
	_assert_true(orders.outcome_panel.visible, "the real win panel is up")
	_assert_false(orders.milestones_card.visible, "the win panel has no milestone card")
	_assert_true(game.start_keep_running(), "the won fixture keeps running")
	orders.refresh()
	_assert_false(orders.milestones_card.visible, "an unfinished Annex has no milestone card")
	game.annex_done = true
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	orders.refresh()
	_assert_true(game.annex_resident() == null, "done-only fixture has no resident")
	_assert_false(orders.milestones_card.visible, "done without the resident is still hidden")
	_dispose(game)
	game = _active()
	orders = game.player_orders
	_assert_true(orders.milestones_card.visible, "a live kept-running Annex shows milestones")
	_assert_equal(orders.milestones_header.text, "MILESTONES · 0/6", "the ladder starts at zero")
	_assert_false(orders.milestones_last_claim_label.visible, "an empty last claim takes no line")
	_assert_false(orders.milestones_perk_label.visible, "records-disabled test wings show no perk line")
	_dispose(game)


func _test_outcomes() -> void:
	var game := _active()
	_add_comforts(game)
	_rollover(game)
	var orders := game.player_orders
	var claim := game.milestone_last_claim_text
	_assert_true(orders.all_alerts.has(claim), "claim feedback is initially active")
	for outcome: String in ["win", "death"]:
		game.outcome = outcome
		orders.show_outcome(outcome == "win", game.get_alive_count())
		orders.refresh()
		_assert_true(game.milestones_active(), "the panel alone is enough to hide the otherwise-active ladder")
		_assert_false(orders.milestones_card.is_visible_in_tree(), "%s panel hides the card" % outcome)
		_assert_false(orders.all_alerts.has(claim), "%s panel hides the milestone alert" % outcome)
		game.outcome = ""
		orders.hide_outcome()
		orders.refresh()
		_assert_true(orders.milestones_card.visible, "closing the %s panel restores the live card" % outcome)
	game._finish_loss()
	orders.refresh()
	_assert_equal(game.outcome, "loss", "the kept-running wing really loses")
	_assert_false(orders.milestones_card.visible, "a KR loss hides the card")
	_assert_false(orders.all_alerts.has(claim), "a KR loss hides claim feedback")
	_dispose(game)


func _test_next_fallbacks() -> void:
	var game := _active()
	var orders := game.player_orders
	_assert_true(game.comfort_pending(), "HOME COMFORTS starts with missing fixtures")
	_assert_equal(orders.keep_running_default_step().text, PlayerOrders.COMFORT_TEXT.next, "the existing comfort step leads")
	_add_comforts(game, false)
	_assert_false(game.comfort_pending(), "queued Rec and Med resolve the existing comfort prompt")
	_assert_equal(game.milestone_status().next_text, "", "HOME COMFORTS delegates its Next copy")
	_assert_equal(orders.keep_running_default_step().text, PlayerOrders.RECLAIMER_NEXT.first, "unfinished queued comforts retain the Reclaimer fallback until the rollover claim")
	_dispose(game)
	game = _running()
	_add_comforts(game)
	game.annex_done = true
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	_assert_false(game.milestones_active(), "done without Eko is inactive")
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.RECLAIMER_NEXT.first, "the inactive ladder preserves the Reclaimer fallback")
	_dispose(game)


func _width(control: Control, text: String) -> float:
	return control.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, control.get_theme_font_size("font_size")).x


func _assert_label_fits(label: Label, maximum_lines: int, context: String) -> void:
	_assert_true(label.is_visible_in_tree() and label.size.x > 200.0, "%s has its real HUD width" % context)
	_assert_true(label.get_line_count() <= maximum_lines, "%s renders %d lines (limit %d)" % [context, label.get_line_count(), maximum_lines])
	_assert_equal(label.get_visible_line_count(), label.get_line_count(), "%s displays every rendered line" % context)
	_assert_equal(label.max_lines_visible, -1, "%s does not hide overflow lines" % context)
	_assert_true(label.size.y + 0.1 >= label.get_minimum_size().y, "%s has room for its text height" % context)
	var paragraph := TextParagraph.new()
	paragraph.width = label.size.x
	paragraph.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE | label.autowrap_trim_flags
	paragraph.add_string(label.text, label.get_theme_font("font"), label.get_theme_font_size("font_size"))
	for line in paragraph.get_line_count():
		_assert_true(paragraph.get_line_size(line).x <= label.size.x + 0.1, "%s line %d stays within %.0f px" % [context, line + 1, label.size.x])


func _test_milestone_fit() -> void:
	var game := _active()
	var orders := game.player_orders
	var ids: Array[String] = MILESTONES.IDS.duplicate()
	ids.append(MILESTONES.ANNIVERSARY)
	for index in ids.size():
		var id := ids[index]
		var salvage := game.food_system.salvage
		if id in MILESTONES.DAY_THRESHOLDS or id == MILESTONES.ANNIVERSARY:
			game.food_system.salvage = int(VaultBuilding.COSTS[VaultBuilding.Kind.RECLAIMER]) - 1
		orders.refresh()
		await _layout()
		_assert_equal(root.get_visible_rect().size, Vector2(1280, 720), "fits use the real design viewport")
		var status := game.milestone_status()
		_assert_equal(status.next_id, id, "the displayed next milestone is %s" % id)
		_assert_equal(orders.milestones_goal_label.text, status.goal_text, "%s goal uses the cached status verbatim" % id)
		_assert_label_fits(orders.milestones_header, 2, "%s header" % id)
		_assert_label_fits(orders.milestones_goal_label, 2, "%s goal" % id)
		_assert_label_fits(orders.objective_label, 2, "%s Next" % id)
		var expected_next := PlayerOrders.COMFORT_TEXT.next if id == "comforts" else str(status.next_text)
		_assert_equal(orders.objective_label.text, expected_next, "%s reaches the actual Next label" % id)
		_assert_equal(orders.keep_running_default_step().text, expected_next, "%s default names its goal" % id)
		_assert_true(expected_next != PlayerOrders.RECLAIMER_NEXT.first, "%s replaces the Reclaimer fallback while active" % id)
		game.food_system.salvage = salvage
		if index < 6:
			_assert_approximately(orders.milestones_progress.value / orders.milestones_progress.max_value, float(index) / 6.0, 0.001, "%s bar shows fixed claims out of six" % id)
		else:
			_assert_true(orders.milestones_header.text.contains("6/6") and orders.milestones_header.text.contains("ANNIV"), "the completed ladder names its anniversary countdown")
			_assert_approximately(orders.milestones_progress.value, 0.0, 0.001, "Day 45 starts the fifteen-day anniversary bar")
		if id == "comforts":
			_add_comforts(game)
		game.food_system.meals = 200
		_set_needs(game, 100.0)
		if id.begins_with("day"):
			_roll_to_day(game, int(id.trim_prefix("day")))
		elif id == MILESTONES.ANNIVERSARY:
			_roll_to_day(game, 60)
		else:
			_rollover(game)
		await _layout()
		var claim := MILESTONES.claim_text(id, 0)
		_assert_equal(game.status_message, claim, "%s claim uses the specified status text" % id)
		_assert_equal(orders.tool_status.text, "SELECT // " + claim, "%s claim is the command-bar message" % id)
		_assert_true(_width(orders.tool_status, orders.tool_status.text) <= orders.tool_status.size.x, "%s claim fits the real command bar" % id)
		_assert_true(_width(orders.tool_status, SELECT_HELP) - _width(orders.tool_status, orders.tool_status.text) >= 12.0, "%s claim is at least 12 px shorter than existing select help" % id)
		_assert_equal(orders.milestones_last_claim_label.text, claim, "%s last-claim line reuses the status text" % id)
		_assert_label_fits(orders.milestones_last_claim_label, 2, "%s last claim" % id)
		if id == "comforts" and "--milestones-screenshot" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			var shot := "user://milestones-ui.png"
			_assert_equal(root.get_texture().get_image().save_png(shot), OK, "milestone screenshot saves")
			print("MILESTONES UI SCREENSHOT: " + ProjectSettings.globalize_path(shot))
	game.food_system.meals = 0
	_roll_to_day(game, 67)
	await _layout()
	_assert_true(orders.milestones_header.text.contains("8"), "the anniversary header counts down eight days")
	_assert_approximately(orders.milestones_progress.value, 7.0 / 15.0, 0.001, "the anniversary bar uses elapsed fraction of fifteen days")
	_dispose(game)


func _enable_records(game: VaultGame) -> void:
	_remove_test_save(RECORDS_PATH)
	game.records_path = RECORDS_PATH
	game.wing_seed = 4242
	_assert_true(game.wing_records().record(1, true, 2, 10, 7, true), "first Annex badge is on a two-star record")
	_assert_true(game.records_enabled(), "the perk fixture enables real local records")


func _test_perks() -> void:
	var game := _active()
	_enable_records(game)
	game.food_system.meals = 0
	_set_needs(game, 50.0)
	_rollover(game)
	var orders := game.player_orders
	await _layout()
	var line := orders.milestones_perk_label.text
	_assert_true(line.begins_with("NEXT WING") and line.contains("BUNKROOM ready"), "one Annex badge unlocks the bunkroom")
	_assert_true(line.contains("GROW NOOK 1/2"), "grow nook reports distinct-sublevel progress")
	_assert_true(line.contains("RELAY LUMEN") and line.contains("3★"), "relay lumen names the three-star Annex requirement")
	_assert_label_fits(orders.milestones_perk_label, 2, "partial perk unlocks")
	_assert_true(game.wing_records().record(2, true, 2, 10, 7, true), "another badge on the same sublevel is recorded")
	_rollover(game)
	_assert_true(orders.milestones_perk_label.text.contains("GROW NOOK 1/2"), "two same-sublevel badges still count as one")
	_assert_true(game.wing_records().record(3, true, 3, 10, 6, true), "a second sublevel supplies an Annex and three-star record")
	var saved := game.wing_records().read().duplicate(true)
	line = orders.milestones_perk_label.text
	for refresh in 100:
		orders.refresh()
		_assert_equal(orders.milestones_perk_label.text, line, "perk text stays cached before rollover %d" % refresh)
	_assert_variants_equal(game.wing_records().read(), saved, "rendering the perk line never writes records")
	_rollover(game)
	await _layout()
	line = orders.milestones_perk_label.text
	for perk: String in ["BUNKROOM", "GROW NOOK", "RELAY LUMEN"]:
		_assert_true(line.contains(perk + " ready"), "%s becomes ready at the next snapshot" % perk)
	_assert_label_fits(orders.milestones_perk_label, 2, "all Annex perks ready")
	_dispose(game)
	_remove_test_save(RECORDS_PATH)


func _crowded() -> VaultGame:
	var game := _active()
	_enable_records(game)
	# A real feast can claim WELL FED while HOME COMFORTS remains unbuilt.
	_set_needs(game, 50.0)
	_rollover(game)
	game.residents[0].needs.health = 70.0
	game.residents[1].needs.rest = 20.0
	game.residents[2].needs.mood = 20.0
	game.residents[3].drafted = true
	for resident: VaultResident in game.residents:
		resident.set_work_priority("cook", VaultResident.PRIORITY_DISABLED)
	var orders := game.player_orders
	orders.refresh()
	if not orders.details_box.visible:
		orders.details_toggle.pressed.emit()
	return game


func _card_labels(orders: PlayerOrders) -> Array[Label]:
	return [orders.milestones_header, orders.milestones_goal_label, orders.milestones_last_claim_label, orders.milestones_perk_label]


func _test_crowded_layout() -> void:
	var game := _crowded()
	var orders := game.player_orders
	await _layout()
	for control: Control in [orders.comfort_box, orders.annex_box, orders.wing_orders_box, orders.details_box, orders.milestones_card]:
		_assert_true(control.is_visible_in_tree(), "%s is present in the crowded HUD" % control.name)
	var card := orders.milestones_card.get_global_rect()
	var panel: Node = orders.milestones_card.get_parent()
	while panel != null and not panel is PanelContainer:
		panel = panel.get_parent()
	_assert_true(panel is PanelContainer, "milestones belong to the right panel")
	if panel is Control:
		_assert_true((panel as Control).get_global_rect().encloses(card), "the milestone card is wholly inside the right panel")
	_assert_true(root.get_visible_rect().encloses(card), "the milestone card stays inside the 1280x720 viewport")
	_assert_equal(orders.milestones_card.get_index(), orders.annex_box.get_index() + 1, "milestones sit directly under the Annex")
	for sibling: Node in orders.milestones_card.get_parent().get_children():
		if sibling is Control and sibling != orders.milestones_card and (sibling as Control).is_visible_in_tree():
			_assert_false(card.intersects((sibling as Control).get_global_rect()), "milestones do not overlap sibling %s" % sibling.name)
	_assert_false(card.intersects(orders.right_scroll.get_global_rect()), "milestones do not cover the DETAILS and roster scroll")
	_assert_true(orders.right_scroll.size.y > 0.0, "the expanded DETAILS scroll retains visible space")
	for label: Label in _card_labels(orders):
		_assert_label_fits(label, 2, "crowded %s" % label.text)
		_assert_true(card.encloses(label.get_global_rect()), "the full label rectangle remains inside the card")
	_dispose(game)
	_remove_test_save(RECORDS_PATH)


func _card_texts(orders: PlayerOrders) -> Array[String]:
	var texts: Array[String] = [orders.objective_label.text]
	for label: Label in _card_labels(orders):
		texts.append(label.text)
	return texts


func _test_stable_text() -> void:
	var game := _active()
	_add_comforts(game)
	_rollover(game)
	var orders := game.player_orders
	var before := _card_texts(orders)
	var day := game.keep_running_day()
	_assert_equal(game.milestone_status().next_id, "fed", "the stable fixture awaits WELL FED")
	for refresh in 100:
		orders.refresh()
		_assert_equal(_card_texts(orders), before, "refresh %d leaves Next and card strings unchanged" % refresh)
	for tick in 100:
		game._advance_keep_running(0.1)
		orders.refresh()
		_assert_equal(_card_texts(orders), before, "within-day tick %d leaves Next and card strings unchanged" % tick)
	_assert_equal(game.keep_running_day(), day, "one hundred small ticks stay within the same day")
	_rollover(game)
	_assert_equal(game.milestone_status().next_id, "steady", "the rollover claims WELL FED")
	_assert_true(_card_texts(orders) != before, "the claim rollover changes the card and Next")
	_assert_equal(orders.objective_label.text, game.milestone_status().next_text, "the new Next uses the rollover snapshot")
	_dispose(game)


func _descendant_ids(node: Node) -> Array[int]:
	var ids: Array[int] = []
	for child: Node in node.get_children():
		ids.append(child.get_instance_id())
		ids.append_array(_descendant_ids(child))
	return ids


func _test_node_reuse() -> void:
	var game := _crowded()
	var orders := game.player_orders
	await _layout()
	var card_ids := _descendant_ids(orders.milestones_card)
	var alert_ids := _descendant_ids(orders.alert_more_label)
	_assert_true(card_ids.size() >= 5, "the card has its labels and progress node")
	_assert_true(not alert_ids.is_empty(), "the crowded fixture really has folded alert rows")
	# No frame can drain queue_free or hide a row replacement between these refreshes.
	for refresh in 200:
		orders.refresh()
		_assert_equal(_descendant_ids(orders.milestones_card), card_ids, "card descendant ids survive refresh %d" % refresh)
		_assert_equal(_descendant_ids(orders.alert_more_label), alert_ids, "alert-row ids survive refresh %d" % refresh)
	_dispose(game)
	_remove_test_save(RECORDS_PATH)


func _test_claim_feedback() -> void:
	var game := _active()
	_add_comforts(game)
	# Claim just after Eko arrives so both informational notices share the alert rail.
	game.keep_running_seconds = DayCycle.SECONDS_PER_DAY - 0.1
	_rollover(game)
	var orders := game.player_orders
	var claim := game.milestone_last_claim_text
	_assert_equal(claim, MILESTONES.claim_text("comforts", 0), "the first rollover produces the real HOME COMFORTS claim")
	_assert_equal(game.status_message, claim, "status uses the exact last claim")
	_assert_equal(orders.tool_status.text, "SELECT // " + claim, "the command bar displays the claim")
	_assert_true(orders.all_alerts.has(claim) and orders.alert_list.has(claim), "the alert lists contain the same claim")
	_assert_true(orders.all_alerts.has("NEW CREW · EKO MOVES IN"), "the claim and welcome can appear together")
	_assert_equal(orders.alert_label.get_theme_color("font_color"), Color("75d4b4"), "welcome plus milestone stays informational green")
	_assert_true(orders.milestones_last_claim_label.visible, "a claim reveals the last-claim line")
	game._advance_keep_running(29.8)
	orders.refresh()
	_assert_true(orders.alert_list.has(claim), "the claim banner is still present just before thirty seconds")
	game._advance_keep_running(0.1)
	orders.refresh()
	_assert_false(orders.all_alerts.has("NEW CREW · EKO MOVES IN"), "the welcome expires just before the newer claim")
	_assert_true(orders.alert_list.has(claim), "the lone claim still appears")
	_assert_equal(orders.alert_label.get_theme_color("font_color"), Color("75d4b4"), "a lone milestone stays informational green")
	game._advance_keep_running(0.2)
	orders.refresh()
	_assert_false(orders.all_alerts.has(claim), "the transient claim banner expires just after thirty seconds")
	_assert_equal(orders.milestones_last_claim_label.text, claim, "the card retains its last claim after banner expiry")
	_assert_true(orders.milestones_last_claim_label.visible, "the persistent last-claim line stays visible")
	_dispose(game)
