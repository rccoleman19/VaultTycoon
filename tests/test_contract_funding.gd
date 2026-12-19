extends "res://tests/prime_works_base.gd"

# Pin the actual card copy independently of the price, duration and gate helpers.
const PAYOFF_4 := "Reward on completion. Back in 4:00.\nEarn rank 1 · +10 mood · +1 Reclaimer slot\nKeeps 64 salvage in stock."
const PAYOFF_5 := "Reward on completion. Back in 5:00.\nEarn rank 8 · +10 mood · +1 Prime mark\nKeeps 64 salvage in stock."
const PAYOFF_2 := "Reward on completion. Back in 5:00.\nEarn rank 2 · +10 mood · +1 Reclaimer slot\nKeeps 64 salvage in stock."
const COST_1 := "Cost · 200 salvage · 20 meals\n" + PAYOFF_4
const SHORT_1 := "Needs 264 salvage (keeps 64)\n" + COST_1
const SIGN_1 := "SIGN CONTRACT 1 · 200 salvage · 20 meals"
const OPEN := "CONTRACTS OPEN · 8 crew"


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("live salvage stock up to the reserve boundary", _test_salvage)
	_run_case("Broker 2 discounts the gate and cost of contract 8", _test_broker)
	_run_case("meal targets follow the crew and Annex reserve", _test_meals)
	_run_case("simultaneous shortages clear in gate order, including delivered builds", _test_blockers)
	await _run_frame_case("manual signing across a held click and refresh", _test_lifecycle.bind(false))
	await _run_frame_case("AUTO-SIGN across funding and payoff", _test_lifecycle.bind(true))
	await _run_frame_case("disabled captions fit the 284 px rail", _test_widths)
	_finish_suite("CONTRACT FUNDING")


func _check_card(game: VaultGame, disabled: bool, caption: String, tooltip: String, header: String, bar: float) -> void:
	var orders := game.player_orders
	orders.refresh()
	var button := orders.contract_button
	_assert_true(button.is_visible_in_tree(), "%s is visible" % caption)
	_assert_equal(button.disabled, disabled, "%s availability" % caption)
	_assert_equal(button.text, caption, "contract caption")
	_assert_equal(button.tooltip_text, tooltip, "%s tooltip" % caption)
	_assert_equal(orders.annex_header.text, header, "%s header" % caption)
	_assert_approximately(orders.annex_bar.value, bar, 0.000001, "%s progress" % caption)


func _test_salvage() -> void:
	var game := _unlocked(0, 28)
	_check_card(game, true, "CONTRACT 1 · Salvage 0/264", SHORT_1, OPEN, 0.0)
	game.food_system.salvage = 200
	_check_card(game, true, "CONTRACT 1 · Salvage 200/264", SHORT_1, OPEN, 200.0 / 264.0)
	game.food_system.salvage = 263
	_check_card(game, true, "CONTRACT 1 · Salvage 263/264", SHORT_1, OPEN, 263.0 / 264.0)
	game.food_system.salvage = 264
	_check_card(game, false, SIGN_1, PAYOFF_4, OPEN, 1.0)
	_dispose(game)


func _test_broker() -> void:
	var game := _prime(7, 0, 2, 1063)
	var header := "RANK 7 · VAULT PRIME ★3 · 8 crew"
	var short := "Needs 1064 salvage (keeps 64)\nCost · 1000 salvage · 20 meals\n" + PAYOFF_5
	_check_card(game, true, "CONTRACT 8 · Salvage 1063/1064", short, header, 1063.0 / 1064.0)
	game.food_system.salvage = 1064
	_check_card(game, false, "SIGN CONTRACT 8 · 1000 salvage · 20 meals", PAYOFF_5, header, 1.0)
	_dispose(game)


func _test_meals() -> void:
	var game := _wing_open(3, VaultGame.PERK_VOLUNTEER)
	_add(game, AR)
	_add(game, AR)
	_regrid(game)
	_unlocked(264, 29, game)
	game.set_annex_reserve(4)
	_check_card(game, true, "CONTRACT 1 · Meals 29/30", "Needs 30 meals\n" + COST_1, "CONTRACTS OPEN · 10 crew", 29.0 / 30.0)
	game.food_system.meals = 30
	_check_card(game, false, SIGN_1, PAYOFF_4, "CONTRACTS OPEN · 10 crew", 1.0)
	_dispose(game)

	game = _unlocked(264, 39)
	game.set_annex_reserve(20)
	_check_card(game, true, "CONTRACT 1 · Meals 39/40", "Needs 40 meals\n" + COST_1, OPEN, 39.0 / 40.0)
	game.food_system.meals = 40
	_check_card(game, false, SIGN_1, PAYOFF_4, OPEN, 1.0)
	_dispose(game)


func _test_blockers() -> void:
	var game := _unlocked(200, 7)
	var build := _reclaimer(game, false)
	game.residents[0].needs.food = 1.0
	_check_card(game, true, "CONTRACT 1 · Salvage 200/264", SHORT_1, OPEN, 200.0 / 264.0)
	game.food_system.salvage = 264
	_check_card(game, true, "CONTRACT 1 · Meals 7/28", "Needs 28 meals\n" + COST_1, OPEN, 7.0 / 28.0)
	game.food_system.meals = 28
	_check_card(game, true, "CONTRACT 1 · Finish builds", "Waits for blueprints\n" + COST_1, OPEN, 1.0)
	build.add_delivery(build.get_cost())
	_assert_true(build.is_supplied() and not build.complete, "fully supplied, still waiting for construction")
	_check_card(game, true, "CONTRACT 1 · Finish builds", "Waits for blueprints\n" + COST_1, OPEN, 1.0)
	_assert_true(build.apply_build_work(build.get_build_time()), "construction finishes")
	_check_card(game, true, "CONTRACT 1 · Crew hungry", "Waits while someone is hungry\n" + COST_1, OPEN, 1.0)
	_calm(game)
	_check_card(game, false, SIGN_1, PAYOFF_4, OPEN, 1.0)
	_dispose(game)


func _test_lifecycle(automatic: bool) -> void:
	var game := _unlocked(263, 28)
	var orders := game.player_orders
	var button := orders.contract_button
	if automatic:
		_assert_true(game.set_contract_auto(true), "AUTO-SIGN on")
		game._advance_contracts(0.1)
	_check_card(game, true, "CONTRACT 1 · Salvage 263/264", SHORT_1, OPEN, 263.0 / 264.0)
	game.food_system.salvage = 264
	_check_card(game, false, SIGN_1, PAYOFF_4, OPEN, 1.0)
	_assert_equal(orders.contract_button, button, "funding keeps the original button")
	if automatic:
		game._advance_contracts(0.1)
	else:
		await _layout()
		await _held_click(game, button)
	_assert_true(game.contract_active, "contract 1 signed")
	_assert_equal([game.food_system.salvage, game.food_system.meals], [64, 8], "paid once")
	game._advance_contracts(120.0)
	orders.refresh()
	_assert_false(button.visible, "sign button hidden while running")
	_assert_equal(orders.annex_header.text, "CONTRACT 1 · 2:00 left · RANK 0", "running header")
	_assert_equal(orders.annex_bar.value, 0.5, "half the duration elapsed")
	game._advance_contracts(120.0)
	_assert_false(game.contract_active, "finished, next contract blocked")
	_assert_equal(game.contracts_done, 1, "rank advanced once")
	var short := "Needs 324 salvage (keeps 64)\nCost · 260 salvage · 20 meals\n" + PAYOFF_2
	_check_card(game, true, "CONTRACT 2 · Salvage 64/324", short, "RANK 1 · SCRAP POST · 8 crew", 64.0 / 324.0)
	_assert_equal(orders.contract_button, button, "payoff keeps the original button")
	_assert_equal(orders.contract_auto_box.button_pressed, automatic, "AUTO-SIGN state retained")
	_dispose(game)


func _held_click(game: VaultGame, button: Button) -> void:
	var center := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	game.get_viewport().push_input(motion, true)
	await process_frame
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = center
		event.global_position = center
		game.get_viewport().push_input(event, true)
		await process_frame
		if pressed:
			_check_card(game, false, SIGN_1, PAYOFF_4, OPEN, 1.0)
			await _layout()
			_assert_false(game.contract_active, "waiting for release")
			_assert_true(button.has_focus(), "refresh keeps click focus")


func _measure(game: VaultGame, caption: String) -> void:
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	var button := orders.contract_button
	_assert_true(button.is_visible_in_tree() and button.disabled, "visible disabled button")
	_assert_equal(button.text, caption, "full caption")
	_assert_equal(orders.annex_box.size.x, 284.0, "inner rail width")
	_assert_equal(button.size.x, 284.0, "button fills the rail")
	_assert_true(button.size.y >= 32.0, "button keeps its height")
	var size := button.get_theme_font_size("font_size")
	_assert_equal(size, 12, "unchanged font size")
	var font := button.get_theme_font("font")
	var width := font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var pad := button.get_theme_stylebox("disabled").get_minimum_size().x
	print("FIT  %s  |  %.2f px + %.2f px padding <= %.2f px" % [button.text, width, pad, button.size.x])
	_assert_true(width + pad <= button.size.x, "%s fits the disabled style" % caption)


func _test_widths() -> void:
	var game := _unlocked()
	game.set_annex_reserve(20)
	# One below each gate, with the other stock at 99999. Salvage caps at 6064
	# including the reserve, so a five-digit stock clears that blocker.
	for sample: Array in [
		[1, 263, "CONTRACT 1 · Salvage 263/264"],
		[9, 1693, "CONTRACT 9 · Salvage 1693/1694"],
		[10, 2183, "CONTRACT 10 · Salvage 2183/2184"],
		[99, 6063, "CONTRACT 99 · Salvage 6063/6064"],
		[100, 6063, "CONTRACT 100 · Salvage 6063/6064"],
		[500, 6063, "CONTRACT 500 · Salvage 6063/6064"],
		[999, 6063, "CONTRACT 999 · Salvage 6063/6064"],
	]:
		game.contracts_done = sample[0] - 1
		_stock(game, sample[1], 99999)
		await _measure(game, sample[2])
		_stock(game, 99999, 39)
		await _measure(game, "CONTRACT %d · Meals 39/40" % sample[0])
	_stock(game, 99999, 99999)
	var build := _reclaimer(game, false)
	await _measure(game, "CONTRACT 999 · Finish builds")
	build.add_delivery(build.get_cost())
	build.apply_build_work(build.get_build_time())
	game.residents[0].needs.food = 1.0
	await _measure(game, "CONTRACT 999 · Crew hungry")
	_calm(game)
	game.player_orders.refresh()
	_assert_equal(game.player_orders.contract_button.text, "SIGN CONTRACT 999 · 6000 salvage · 20 meals", "both stocks funded")
	game.contracts_done = 999
	game.player_orders.refresh()
	_assert_false(game.player_orders.contract_button.visible, "button hidden at max rank")
	_dispose(game)
