extends "res://tests/test_running_contract_payoff.gd"

# COPY and CHARTER_COPY are literal reward lines from the running preview tests.
# QUICK TURN earned at 7, 10 or 13 only shortens the following offer.
const BACK_IN := {
	1: "4:00", 2: "5:00", 3: "6:00", 4: "6:00", 5: "6:00", 6: "6:00",
	7: "6:00", 8: "5:00", 9: "5:00", 10: "5:00", 11: "4:00", 12: "4:00",
	13: "4:00", 14: "3:00", 15: "3:00", 999: "3:00",
}
# Rank 3 card measurements at 0764213a, alongside the inherited IDLE_RECTS.
const RUNNING_RECTS := [
	Rect2(983, 176, 284, 18), Rect2(983, 196, 284, 8),
	Rect2(983, 206, 284, 17), Rect2(983, 225, 284, 17),
]


func _run() -> void:
	root.size = Vector2i(1280, 720)
	for charter in 4:
		await _run_frame_case("offers, SIGN and completion, charter %d" % charter, _test_offers.bind(charter))
	_run_case("all blockers with BROKER 2", _test_blocked_offers)
	_run_case("blocked AUTO-SIGN successor and idle LOAD", _test_idle_load)
	for rollback: bool in [false, true]:
		_run_case("idle offer after away replay, rollback=%s" % rollback, _test_idle_away.bind(rollback))
	_run_case("idle refresh is passive", _test_idle_refresh)
	await _run_frame_case("idle and running card geometry", _test_card_rects)
	await _run_frame_case("contract 999 popups and ten-crew roster", _test_popups)
	_finish_suite("IDLE CONTRACT PAYOFF")


func _expected_offer(n: int, charter := 0) -> String:
	var reward: String = CHARTER_COPY[charter].get(n, COPY[n])
	return "Reward on completion. Back in %s.\n%s\nKeeps 64 salvage in stock." % [BACK_IN[n], reward]


func _assert_offer(orders: PlayerOrders, expected: String, blocked: bool, context: String) -> void:
	var button := orders.contract_button
	_assert_true(button.is_visible_in_tree(), context + " SIGN visible")
	_assert_equal(button.disabled, blocked, context + " SIGN disabled")
	_assert_equal(button.tooltip_text, expected, context + " exact tooltip")
	_assert_false(_preview(orders).visible, context + " no idle payoff row")


func _test_offers(charter: int) -> void:
	var game := _ten()
	var orders := game.player_orders
	game.charter_marks = charter
	for n: int in BACK_IN:
		var context := "contract %d charter %d" % [n, charter]
		game.contracts_done = n - 1
		_signable(game)
		orders.refresh()
		await _layout()
		_assert_offer(orders, _expected_offer(n, charter), false, context)
		var reward := orders.contract_button.tooltip_text.get_slice("\n", 1)
		await _click(game, orders.contract_button)
		orders.refresh()
		_assert_true(game.contract_active, context + " click signs")
		_assert_false(orders.contract_button.visible, context + " hidden while running")
		_shown(orders, reward, context)
		game._advance_contracts(360.0)
		_assert_equal(game.contracts_done, n, context + " completed")
		_assert_completion(game.status_message, reward, n)
		orders.refresh()
		_assert_false(_preview(orders).visible, context + " payoff clears")
		_assert_equal(orders.contract_button.visible, n < 999, context + " SIGN until cap")
	_dispose(game)


func _assert_completion(status: String, reward: String, n: int) -> void:
	var parts := status.trim_suffix(" · CHARTER STAR").split(" · ")
	_assert_equal(parts[0], "CONTRACT %d DONE" % n, "completion status")
	_assert_true(parts.size() in [3, 4], "completion fields")
	if parts.size() in [3, 4]:
		var rank_title := parts[1].split(" ", true, 2)
		_assert_equal(rank_title.size(), 3, "rank and title")
		if rank_title.size() == 3:
			var extra := parts[3] if parts.size() == 4 else rank_title[2]
			var payday := parts[2].trim_prefix("payday ")
			_assert_equal(reward, "Earn %s %s · %s · %s" % [rank_title[0], rank_title[1], payday, extra], "idle reward matches " + status)


func _test_blocked_offers() -> void:
	var game := _unlocked(1063, 27)
	game.contracts_done = 7
	game.prime_broker = 2
	var build := _reclaimer(game, false)
	game.residents[0].needs.food = 1.0
	var orders := game.player_orders
	var cost := "\nCost · 1000 salvage · 20 meals\n" + _expected_offer(8)
	orders.refresh()
	_assert_offer(orders, "Needs 1064 salvage (keeps 64)" + cost, true, "salvage")
	game.food_system.salvage = 1064
	orders.refresh()
	_assert_offer(orders, "Needs 28 meals" + cost, true, "meals")
	game.food_system.meals = 28
	orders.refresh()
	_assert_offer(orders, "Waits for blueprints" + cost, true, "blueprint")
	build.add_delivery(build.get_cost())
	_assert_true(build.apply_build_work(build.get_build_time()), "finish blueprint")
	orders.refresh()
	_assert_offer(orders, "Waits while someone is hungry" + cost, true, "hungry")
	_calm(game)
	orders.refresh()
	_assert_offer(orders, _expected_offer(8), false, "funded at discounted price")
	_dispose(game)


func _test_idle_load() -> void:
	var game := _unlocked(804, 200)
	var orders := game.player_orders
	game.contracts_done = 5
	orders.refresh()
	_assert_offer(orders, _expected_offer(6), false, "before save")
	_assert_true(game.save_game(), "save idle contract 6")
	_assert_true(game.set_contract_auto(true), "enable AUTO-SIGN")
	game._advance_contracts(0.1)
	orders.refresh()
	_assert_true(game.contract_active and not orders.contract_button.visible, "auto-signed 6")
	game._advance_contracts(360.0)
	orders.refresh()
	_assert_equal(_contracts_state(game), [6, false, 0.0, true], "successor blocked")
	_assert_offer(orders, "Needs 1034 salvage (keeps 64)\nCost · 970 salvage · 20 meals\n" + _expected_offer(7), true, "next QUICK TURN")
	_assert_true(game.load_game(), "LOAD saved offer")
	orders.refresh()
	_assert_offer(orders, _expected_offer(6), false, "restored offer")
	_dispose(game)


func _test_idle_away(rollback: bool) -> void:
	var game := _unlocked(2000, 600)
	var orders := game.player_orders
	game.contracts_done = 3
	if rollback:
		_assert_true(game.set_contract_auto(true), "replay will sign 4")
		orders.refresh()
		_assert_offer(orders, _expected_offer(4), false, "before rollback")
	else:
		_assert_true(game.sign_contract(), "replay will finish 4")
		game.contract_elapsed = 359.95
		orders.refresh()
	_assert_true(game.start_away_catchup(2, 3600), "start replay")
	game._run_away_tick()
	_assert_equal(game.contract_active, rollback, "provisional contract state")
	if rollback:
		game.residents[0].alive = false
	game._run_away_tick()
	_assert_equal(game._away_report.rolled_back, rollback, "replay result")
	_assert_equal(orders.away_title.text, "WELCOME BACK", "settled HUD")
	var expected := _expected_offer(4 if rollback else 5)
	_assert_offer(orders, expected, false, "behind WELCOME BACK")
	orders.away_stay_button.pressed.emit()
	orders.refresh()
	_assert_false(orders.is_away_card_open(), "dismissed")
	_assert_offer(orders, expected, false, "after dismissal")
	_dispose(game)


func _test_idle_refresh() -> void:
	var game := _ten()
	game.contracts_done = 4
	game.charter_marks = 3
	_signable(game)
	var paths: Array = game.get_meta("private_save_owned")
	for path: String in paths:
		_remove_test_save(path)
	var before := game.create_snapshot().duplicate(true)
	for index in 10:
		game.player_orders.refresh()
		_assert_offer(game.player_orders, _expected_offer(5, 3), false, "refresh %d" % index)
	_assert_variants_equal(before, game.create_snapshot(), "unchanged snapshot")
	for path: String in paths:
		for suffix: String in PrivateSave.SUFFIXES:
			_assert_false(FileAccess.file_exists(path + suffix), "no write to " + path + suffix)
	_dispose(game)


func _test_card_rects() -> void:
	var game := _unlocked()
	game.contracts_done = 3
	var orders := game.player_orders
	for running: bool in [false, true]:
		if running:
			_signable(game)
			_assert_true(game.sign_contract(), "sign contract 4")
		orders.refresh()
		await _layout()
		var card := orders.annex_box
		var rows := []
		for child: Control in card.get_children():
			if child.visible:
				rows.append(child.get_global_rect())
		print("[LAYOUT] rank 3 running=%s card=%s rows=%s" % [running, card.get_global_rect(), rows])
		_assert_equal(card.get_global_rect(), Rect2(983, 176, 284, 66) if running else Rect2(983, 154, 284, 81), "0764213a card")
		_assert_equal(rows, RUNNING_RECTS if running else IDLE_RECTS, "0764213a rows")
	_dispose(game)


func _move_pointer(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)


func _test_popups() -> void:
	var game := _ten()
	game.contracts_done = 998
	var orders := game.player_orders
	var button := orders.contract_button
	var bounds := Rect2(0, 0, 1280, 720)
	_assert_equal(root.get_visible_rect(), bounds, "viewport")
	for blocked: bool in [false, true]:
		_signable(game)
		var expected := _expected_offer(999)
		if blocked:
			_fit_everything(game)
			game.food_system.salvage = 6063
			expected = "Needs 6064 salvage (keeps 64)\nCost · 6000 salvage · 20 meals\n" + expected
		orders.refresh()
		await _layout()
		_assert_offer(orders, expected, blocked, "contract 999")
		_assert_equal(_also_shown(game), not blocked, "Also line")
		var height := orders.right_scroll.size.y
		var floor_px := 150.0 if blocked else 125.0
		print("[LAYOUT] ten crew idle Also=%s roster=%.0f floor=%.0f" % [not blocked, height, floor_px])
		_assert_true(height >= floor_px, "roster floor")
		_move_pointer(button.get_global_rect().get_center())
		_assert_equal(root.gui_get_hovered_control(), button, "hover SIGN")
		await create_timer(0.8).timeout
		var found := false
		for popup in root.get_embedded_subwindows():
			if not (popup is PopupPanel and popup.visible):
				continue
			for child in popup.get_children(true):
				if child is Label and child.text == button.tooltip_text:
					found = true
					var rect := Rect2(popup.position, popup.size)
					print("[TOOLTIP] contract=999 disabled=%s popup=%s viewport=%s" % [blocked, rect, bounds])
					_assert_true(rect.has_area() and bounds.encloses(rect), "entire SIGN popup fits")
		_assert_true(found, "real SIGN tooltip popup, disabled=%s" % blocked)
		_move_pointer(Vector2(1, 1))
		await _layout()
	_dispose(game)
