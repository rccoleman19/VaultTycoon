extends "res://tests/contracts_base.gd"

const BLOCKED := "CONTRACT 1 · Meals 39/40"
const SIGN := "SIGN CONTRACT 1 · 200 salvage · 20 meals"
const STOCK_NEXT := "Next: YOU run the kitchen · THEY stock 40 meals for Contract 1"
const SIGN_NEXT := "Next: YOU sign Contract 1 · THEY run it"
const RUN_NEXT := "Next: YOU keep the vault running · THEY run Contract 1"
const REWARD := "Earn rank 1 · +10 mood · +1 Reclaimer slot"
const TIP_20 := "Meal reserve · 20\nContracts need 40 meals, including 20 for the crew.\nFeasts need 50 meals and nobody hungry.\nAUTO-SIGN uses this reserve, even while away."
const TIP_18 := "Meal reserve · 18\nContracts need 38 meals, including 18 for the crew.\nFeasts need 48 meals and nobody hungry.\nAUTO-SIGN uses this reserve, even while away."
const TIP_4_TEN := "Meal reserve · 4\nContracts need 30 meals, including 10 for the crew.\nFeasts need 34 meals and nobody hungry.\nAUTO-SIGN uses this reserve, even while away."


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("named controls on ContractAutoRow", _test_nodes)
	if _failure_count == 0:
		_run_case("expansion, waits and pre-contract Also", _test_expansion)
		_run_case("idle, running, AUTO-SIGN, WORKS, rank cap and loss", _test_visibility)
		await _run_frame_case("held minus, manual SIGN and original rail copy", _test_manual)
		_run_case("AUTO-SIGN waits for a tick", _test_auto)
		_run_case("ten crew, meal floor, endpoints and tooltips", _test_limits)
		_run_case("running payment, clock and payoff", _test_running)
		_run_case("49 meals at the day boundary", _test_rollover)
		_run_case("replay, WELCOME BACK, outcome and modals", _test_guards)
		_run_case("LOAD in both directions and New Wing", _test_load)
		await _run_frame_case("passive refresh, focus and keyboard", _test_refresh)
		await _run_frame_case("widest row, card, Next and roster", _test_layout)
	_finish_suite("CONTRACT RESERVE")


func _spawn_game() -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	PrivateSave.apply(game)
	game.records_path = game.save_path + ".records"
	game.best_path = game.save_path + ".best"
	game.audio_prefs_path = game.save_path + ".prefs"
	game.idle_start_prefs_path = game.audio_prefs_path
	var owned: Array = game.get_meta("private_save_owned")
	owned.append_array([game.records_path, game.best_path, game.audio_prefs_path])
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	game.set_process(false)
	return game


func _minus(game: VaultGame) -> Button:
	return game.player_orders.contract_auto_row.get_node_or_null("ContractReserveMinus") as Button


func _label(game: VaultGame) -> Label:
	return game.player_orders.contract_auto_row.get_node_or_null("ContractReserveLabel") as Label


func _plus(game: VaultGame) -> Button:
	return game.player_orders.contract_auto_row.get_node_or_null("ContractReservePlus") as Button


func _test_nodes() -> void:
	var game := _unlocked()
	game.player_orders.refresh()
	_assert_equal(_minus(game) != null, true, "ContractReserveMinus Button present")
	_assert_equal(_label(game) != null, true, "ContractReserveLabel Label present")
	_assert_equal(_plus(game) != null, true, "ContractReservePlus Button present")
	_dispose(game)


func _visibility(game: VaultGame, context: String, shown: bool, funding := false) -> void:
	var orders := game.player_orders
	orders.refresh()
	_assert_equal(orders.contract_auto_box.is_visible_in_tree(), shown, context + " AUTO-SIGN")
	for control: Control in [_minus(game), _label(game), _plus(game)]:
		_assert_equal(control.visible, orders.contract_auto_box.visible, context + " " + control.name)
		_assert_equal(control.is_visible_in_tree(), shown, context + " on screen " + control.name)
	for control: Control in [orders.annex_minus_button, orders.annex_reserve_label, orders.annex_plus_button]:
		_assert_equal(control.is_visible_in_tree(), funding, context + " expansion stepper " + control.name)
	if funding:
		_assert_equal(orders.annex_reserve_label.text, "Keep 8 meals", context + " original caption")
		_assert_equal(orders.annex_plus_button.tooltip_text, "Keep more meals back for the crew.", context + " original plus")
		var target := "Deep Wing" if game.annex_done else "Annex"
		_assert_equal(orders.annex_minus_button.tooltip_text, "Keep fewer meals back: more go to the %s." % target, context + " original minus")


func _test_expansion() -> void:
	var game := _pre_win()
	_visibility(game, "pre-win", false)
	_dispose(game)
	game = _running()
	_visibility(game, "Annex", false, true)
	_dispose(game)
	game = _wing_open(3, VaultGame.PERK_VOLUNTEER)
	for stage in 3:
		_visibility(game, "before stage %d" % stage, false)
		_assert_true(game.begin_deep_wing(), "begin Deep Wing")
		_visibility(game, "funding %d" % stage, false, true)
		game.deep_wing_meals = game.deep_wing_meals_quota()
		game.deep_wing_salvage = game.deep_wing_salvage_quota()
		game._reconcile_deep_wing()
		_regrid(game)
	_assert_true(game.deep_wing_waiting_for_air(), "last recruit lacks air")
	_visibility(game, "air wait", false)
	for cell: Vector2i in game._annex_free_cells(999).slice(3):
		game.map_grid.paint_stockpile(cell)
	_assert_true(game.deep_wing_waiting_for_room(), "last recruit lacks room")
	_visibility(game, "room wait", false)
	_dispose(game)
	# Exercise the idle card with a full roster before the last stage is begun.
	game = _wing_open(3, VaultGame.PERK_VOLUNTEER)
	for id in range(8, 11):
		_add_recruit(game, id, "Crew %d" % id)
	_regrid(game)
	_stock(game, 800, 200)
	_visibility(game, "ten crew idle", false)
	_assert_equal(game.get_alive_count(), 10, "ten before contracts")
	_assert_true(game.player_orders.also_label.is_visible_in_tree(), "idle Also shown")
	_dispose(game)


func _tips(game: VaultGame, expected: String) -> void:
	_assert_equal(_label(game).tooltip_text, expected, "reserve explanation")
	_assert_equal(_minus(game).tooltip_text, "Lower the meal reserve by 2.\n" + expected, "lower tooltip")
	_assert_equal(_plus(game).tooltip_text, "Raise the meal reserve by 2.\n" + expected, "raise tooltip")
	_assert_true(_label(game).mouse_filter != Control.MOUSE_FILTER_IGNORE, "label accepts hover")


func _test_visibility() -> void:
	var game := _unlocked(2000, 100)
	for rank in [0, 3, 4]:
		game.contracts_done = rank
		_visibility(game, "rank %d" % rank, true)
		_assert_equal(game.player_orders.prime_works_button.visible, rank == 4, "WORKS gate")
	_assert_true(game.set_contract_auto(true), "enable AUTO-SIGN")
	_visibility(game, "AUTO-SIGN", true)
	game._advance_contracts(0.1)
	_assert_true(game.contract_active, "running")
	_visibility(game, "running AUTO-SIGN", true)
	_assert_true(game.set_contract_auto(false), "stop after this contract")
	game._advance_contracts(360.0)
	_assert_false(game.contract_active, "idle again")
	game.contracts_done = 999
	_visibility(game, "cap", true)
	_tips(game, "Meal reserve · 8\nFeasts need 38 meals and nobody hungry.")
	_plus(game).pressed.emit()
	_tips(game, "Meal reserve · 10\nFeasts need 40 meals and nobody hungry.")
	for resident: VaultResident in game.residents:
		resident.kill()
	_assert_equal([game.ended, game.outcome], [true, "loss"], "wing lost")
	_visibility(game, "loss", false)
	_dispose(game)


func _blocked() -> VaultGame:
	var game := _unlocked(264, 39)
	# Fill the four Reclaimer slots so the contract itself leads Next.
	for index in 2:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for index in 4:
		_reclaimer(game).upgrade_tier = 2
	_regrid(game)
	game.set_annex_reserve(20)
	game.player_orders.refresh()
	_assert_equal(game.get_alive_count(), 8, "eight crew")
	return game


# All visible rail strings in tree order at bf26917e, excluding only the three new controls.
func _rail(game: VaultGame, next: String, header: String, caption: String) -> void:
	var orders := game.player_orders
	var expected := [
		next, "Also: fit Grow Tray Mk II · 18", "NEW\u00a0CREW\u00a0·\u00a0EKO\u00a0MOVES\u00a0IN",
		header, caption, "AUTO-SIGN", "MILESTONES · 0/6", "HOME COMFORTS · Rec + Med · 2/2 · +10 salvage",
		"Grow Tray Mk II · 18 salvage", "WING ORDERS · 0/2 · Reclaimers +48/min", "Reclamation · +18 in 25 s · 8 left",
		"[  ] Fit Grow Mk II → Charge Mk II", "[  ] Stock 16 meals (16/16) → Air Mk II", "DETAILS ▸",
		"RESIDENT ROSTER", "PRIORITIES [P]", "Ari · HP 100 · MOOD 100 · LOW 100\nWalking to excavation",
	]
	for resident in ["Bo", "Cyra", "Dax", "Eko", "Hale", "Ines", "Jory"]:
		expected.append(resident + " · HP 100 · MOOD 100 · LOW 100\nIdle")
	expected.append_array(["MAINTENANCE HATCH", "CONTAINED · Patch complete\nNo further breach oxygen loss."])
	var actual := []
	var stepper := [_minus(game), _label(game), _plus(game)]
	for node in orders.hud_rail_content.find_children("*", "Control", true, false):
		if node not in stepper and node.is_visible_in_tree() and (node is Label or node is Button or node is RichTextLabel):
			actual.append(node.text)
	_assert_variants_equal(expected, actual, "bf26917e rail " + caption)


func _test_manual() -> void:
	var game := _blocked()
	var orders := game.player_orders
	await _layout()
	_rail(game, STOCK_NEXT, "CONTRACTS OPEN · 8 crew", BLOCKED)
	_assert_true(orders.contract_button.disabled, "39/40 blocked")
	_assert_approximately(orders.annex_bar.value, 0.975, 0.000001, "39/40 progress")
	_tips(game, TIP_20)
	var minus := _minus(game)
	var center := minus.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	game.get_viewport().push_input(motion, true)
	await process_frame
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = center
		event.global_position = center
		event.pressed = down
		game.get_viewport().push_input(event, true)
		await process_frame
		if down:
			orders.refresh()
			await _layout()
			_assert_true(minus.has_focus(), "held click keeps focus")
			_assert_equal(game.annex_reserve, 20, "wait for release")
	_assert_equal([game.annex_reserve, _label(game).text, game.contract_meals_floor()], [18, "Keep 18", 38], "one minus")
	_assert_false(orders.contract_button.disabled, "SIGN available without another refresh")
	_assert_equal(orders.annex_bar.value, 1.0, "funded")
	_tips(game, TIP_18)
	_rail(game, SIGN_NEXT, "CONTRACTS OPEN · 8 crew", SIGN)
	_plus(game).pressed.emit()
	_rail(game, STOCK_NEXT, "CONTRACTS OPEN · 8 crew", BLOCKED)
	_assert_true(orders.contract_button.disabled, "raising restores the block")
	_minus(game).pressed.emit()
	await _click(game, orders.contract_button)
	orders.refresh()
	await _layout()
	_assert_equal([game.contract_active, game.food_system.salvage, game.food_system.meals], [true, 64, 19], "one payment")
	_rail(game, RUN_NEXT, "CONTRACT 1 · 4:00 left · RANK 0", REWARD)
	_dispose(game)


func _test_auto() -> void:
	var game := _blocked()
	_assert_true(game.user_paused and game.set_contract_auto(true), "paused with AUTO-SIGN")
	game.player_orders.refresh()
	var seconds := game.keep_running_seconds
	_minus(game).pressed.emit()
	_assert_equal(_contracts_state(game), [0, false, 0.0, true], "no immediate sign")
	_assert_equal([game.keep_running_seconds, game.user_paused], [seconds, true], "no time or pause change")
	_assert_equal([game.food_system.salvage, game.food_system.meals, game.annex_reserve], [264, 39, 18], "no immediate spend")
	_assert_equal(game.player_orders.contract_button.text, SIGN, "signable while paused")
	game.user_paused = false
	game._advance_keep_running(0.1)
	_assert_equal(_contracts_state(game), [0, true, 0.0, true], "first eligible tick signs")
	_assert_equal([game.food_system.salvage, game.food_system.meals], [64, 19], "one payment")
	game._advance_keep_running(0.1)
	_assert_equal(_contracts_state(game), [0, true, 0.1, true], "second tick advances")
	_assert_equal([game.food_system.salvage, game.food_system.meals], [64, 19], "no second payment")
	_dispose(game)


func _ten() -> VaultGame:
	var game := _wing_open(3, VaultGame.PERK_VOLUNTEER)
	_add(game, AR)
	_add(game, AR)
	_regrid(game)
	_unlocked(264, 29, game)
	_assert_equal(game.get_alive_count(), 10, "ten crew")
	game.selected_breach = false
	game.selected_resident_id = -1
	game.selected_building_id = -1
	return game


func _test_limits() -> void:
	var game := _ten()
	game.set_annex_reserve(20)
	game.player_orders.refresh()
	_tips(game, TIP_20)
	_plus(game).pressed.emit()
	for target in range(20, 3, -2):
		_assert_equal([game.annex_reserve, _label(game).text], [target, "Keep %d" % target], "steps of two")
		_assert_equal([_minus(game).disabled, _plus(game).disabled], [target == 4, target == 20], "limits at %d" % target)
		if target <= 10:
			_assert_equal(game.contract_meals_floor(), 30, "ten crew protected")
			_assert_equal(game.player_orders.contract_button.text, "CONTRACT 1 · Meals 29/30", "crew floor on card")
			_assert_equal(game.feast_threshold(), target + 30, "feast threshold still changes")
		_minus(game).pressed.emit()
	_assert_equal(game.annex_reserve, 4, "cannot pass lower limit")
	_tips(game, TIP_4_TEN)
	_plus(game).pressed.emit()
	_assert_equal([game.annex_reserve, _minus(game).disabled], [6, false], "plus restores minus")
	_dispose(game)


func _test_running() -> void:
	var game := _unlocked(264, 49)
	_calm(game, 50)
	_assert_true(game.sign_contract(), "signed")
	game._advance_contracts(77.5)
	_visibility(game, "manual run", true)
	_plus(game).pressed.emit()
	_assert_equal(game.annex_reserve, 10, "running adjustment")
	_assert_equal(_contracts_state(game), [0, true, 77.5, false], "rank and clock unchanged")
	_assert_equal([game.food_system.salvage, game.food_system.meals], [64, 29], "payment unchanged")
	_assert_equal(game.player_orders.contract_payoff_label.text, REWARD, "same advertised reward")
	game._advance_contracts(162.5)
	_assert_equal(_contracts_state(game), [1, false, 0.0, false], "finishes at 240 seconds")
	_assert_equal(game.reclaimer_cap(), 5, "one slot earned")
	for resident: VaultResident in game.residents:
		_assert_equal(resident.needs.mood, 60.0, "one payday")
	_dispose(game)


func _test_rollover() -> void:
	for lower in [false, true]:
		var game := _unlocked(264, 49)
		_calm(game, 50)
		game.set_annex_reserve(20)
		game.player_orders.refresh()
		if lower:
			_minus(game).pressed.emit()
		_assert_equal([game.contract_auto, game.get_alive_count(), game.food_system.meals], [false, 8, 49], "no immediate feast")
		_assert_equal(game.feast_threshold(), 48 if lower else 50, "threshold")
		game._advance_keep_running(40.05 - fmod(game.keep_running_seconds, 40.0))
		_assert_equal(game.food_system.meals, 33 if lower else 49, "only Keep 18 feeds eight")
		_assert_equal(game.residents[0].needs.mood, 62.0 if lower else 50.0, "feast mood")
		_dispose(game)


func _blocked_presses(game: VaultGame, reason: String) -> void:
	var reserve := game.annex_reserve
	_minus(game).pressed.emit()
	_assert_equal(game.annex_reserve, reserve, reason + " blocks minus")
	_plus(game).pressed.emit()
	_assert_equal(game.annex_reserve, reserve, reason + " blocks plus")


func _test_guards() -> void:
	var game := _unlocked(2000, 600)
	game.contracts_done = 4
	var orders := game.player_orders
	orders.refresh()
	_assert_true(game.start_away_catchup(2, 3600), "real away replay")
	_assert_true(game.away_active() and orders.contract_auto_box.disabled, "AUTO-SIGN disabled")
	_assert_equal([_minus(game).disabled, _plus(game).disabled], [true, true], "stepper disabled")
	_blocked_presses(game, "away")
	game._run_away_tick()
	game._run_away_tick()
	_assert_true(orders.is_away_card_open() and orders.away_title.text == "WELCOME BACK", "replay settled")
	_assert_equal([_minus(game).disabled, _plus(game).disabled], [false, false], "enabled behind card")
	_blocked_presses(game, "WELCOME BACK")
	orders.away_stay_button.pressed.emit()
	orders.show_prime_works(true)
	_assert_true(orders.is_prime_works_open(), "WORKS open")
	_blocked_presses(game, "WORKS")
	orders.show_prime_works(false)
	orders.show_work_priorities(true)
	_assert_true(orders.is_work_priorities_open(), "priorities open")
	_blocked_presses(game, "priorities")
	orders.show_work_priorities(false)
	orders.open_help()
	_assert_true(orders.is_help_open(), "Help open")
	_blocked_presses(game, "Help")
	orders.show_briefing(false)
	orders.show_breach_warning(true)
	_blocked_presses(game, "breach warning")
	orders.show_breach_warning(false)
	orders.outcome_panel.visible = true
	_blocked_presses(game, "outcome")
	orders.outcome_panel.visible = false
	_plus(game).pressed.emit()
	_assert_equal(game.annex_reserve, 10, "unblocked after closing")
	_dispose(game)


func _test_load() -> void:
	var game := _unlocked(264, 39)
	var orders := game.player_orders
	var label := _label(game)
	game.set_annex_reserve(20)
	orders.refresh()
	for saved in [20, 18]:
		_assert_true(game.save_game(false), "save Keep %d" % saved)
		if saved == 20:
			_minus(game).pressed.emit()
		else:
			_plus(game).pressed.emit()
		_assert_equal(game.annex_reserve, 18 if saved == 20 else 20, "change after save")
		_assert_true(game.load_game(), "LOAD Keep %d" % saved)
		# The fixture disables _process, which normally refreshes the HUD after LOAD.
		orders.refresh()
		_assert_true(game.player_orders == orders and _label(game) == label, "same HUD and label")
		_assert_equal([game.annex_reserve, label.text], [saved, "Keep %d" % saved], "loaded reserve")
		_assert_equal(orders.contract_button.text, BLOCKED if saved == 20 else SIGN, "card restored")
		_tips(game, TIP_20 if saved == 20 else TIP_18)
		if saved == 20:
			_minus(game).pressed.emit()
	game.new_wing()
	game.begin_shift()
	_assert_equal(game.annex_reserve, 8, "New Wing default")
	_assert_true(game.player_orders == orders, "same HUD after New Wing")
	_visibility(game, "New Wing", false)
	_dispose(game)


func _test_refresh() -> void:
	var game := _unlocked(264, 39)
	_assert_true(game.sign_contract(), "running")
	game._advance_contracts(32.5)
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	var before := game.create_snapshot().duplicate(true)
	var seconds := game.keep_running_seconds
	for button: Button in [_minus(game), _plus(game)]:
		button.grab_focus()
		for index in 50:
			orders.refresh()
		await _layout()
		_assert_true(button.has_focus(), "focus survives on " + button.name)
	_assert_variants_equal(before, game.create_snapshot(), "100 refreshes leave snapshot unchanged")
	_assert_equal([game.keep_running_seconds, game.contract_elapsed, game.food_system.salvage, game.food_system.meals], [seconds, 32.5, 64, 19], "clock and resources unchanged")
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ENTER
		event.physical_keycode = KEY_ENTER
		event.pressed = down
		game.get_viewport().push_input(event, true)
		await process_frame
	_assert_equal(game.annex_reserve, 10, "Enter raises reserve")
	_dispose(game)


func _test_layout() -> void:
	var game := _ten()
	var orders := game.player_orders
	game.contracts_done = 13
	game.prime_expansion = 3
	game.prime_broker = 3
	_stock(game, 2764, 130)
	var row := orders.contract_auto_row
	var controls := [orders.contract_auto_box, orders.prime_works_button, _minus(game), _label(game), _plus(game)]
	for also in [true, false]:
		if not also:
			for building: VaultBuilding in game.buildings:
				if building.complete and building.get_upgrade_cost() > 0:
					building.upgrade_tier = 2
		game.set_annex_reserve(20)
		orders.refresh()
		await _layout()
		_assert_equal(orders.also_label.is_visible_in_tree(), also, "Also state")
		var roster := orders.right_scroll.size.y
		_assert_true(roster >= (125 if also else 150), "roster floor, got %.0f" % roster)
		_assert_equal(orders.objective_label.get_global_rect(), Rect2(983, 63, 284, 49), "Next rect")
		var top := 176 if also else 154
		var rects := []
		for child: Control in orders.annex_box.get_children():
			if child.visible:
				rects.append(child.get_global_rect())
		_assert_equal(rects, [Rect2(983, top, 284, 18), Rect2(983, top + 20, 284, 8),
			Rect2(983, top + 30, 284, 32), Rect2(983, top + 64, 284, 17)], "bf26917e card rows")
		_assert_equal(row.size, Vector2(284, 17), "AUTO-SIGN row")
		var widths := []
		var captions := ["AUTO-SIGN", "WORKS · DONE", "−", "Keep 20", "+"]
		var x := 0.0
		for index in controls.size():
			var control: Control = controls[index]
			var caption: String = captions[index]
			_assert_true(control.is_visible_in_tree(), caption + " visible")
			_assert_equal(control.get("text"), caption, "widest caption")
			_assert_equal(control.get_theme_font_size("font_size"), 12, caption + " font")
			var width := control.get_theme_font("font").get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			_assert_true(width <= control.size.x and control.get_combined_minimum_size().x <= control.size.x, caption + " fits")
			_assert_equal(control.get_rect(), Rect2(x, 0, control.size.x, 17), caption + " tiled with 4 px gaps")
			widths.append(control.size.x)
			x += control.size.x + 4
		_assert_equal(x - 4, row.size.x, "fills row exactly")
		var total := _plus(game).get_rect().end.x - _minus(game).position.x
		print("[LAYOUT] AUTO-SIGN, WORKS · DONE, minus, Keep 20, plus = %s px, gaps 4, stepper %.0f, row %s, Also=%s roster=%.0f" % [widths, total, row.size, also, roster])
		game.set_annex_reserve(4)
		orders.refresh()
		await _layout()
		_assert_equal(_label(game).text, "Keep 4", "narrow caption")
		for index in controls.size():
			_assert_equal(controls[index].size.x, widths[index], "fixed width at Keep 4")
	_dispose(game)
