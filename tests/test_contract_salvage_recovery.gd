extends "res://tests/test_annex_queue_funding.gd"

# Inherit private saves, records, Best and preferences, the real Annex and Deep
# Wing payoffs, and checks of the visible Next, displayed step and rail geometry.
const RECOVER := "Next: YOU enable a Reclaimer · THEY earn salvage for Contract %d"
const FINISHED := "Next: YOU enable a Reclaimer · THEY earn salvage"
const RECOVER_HELP := "Select a disabled Reclaimer and click ENABLE. A powered Reclaimer earns salvage, even while away."
const EARNING := "Next: YOU keep the vault running · THEY earn salvage for Contract %d"
const POWER := "Next: YOU place a Charge Node · THEY power the Reclaimer"
const POWER_HELP := "The grid lacks available power for the Reclaimer. Place a Charge Node to add 7 power."


# A real shed machine is enabled, so the two diagnoses can't normally overlap.
# Force both suggestions here to pin power precedence independently of that fact.
class PowerProbe extends PlayerOrders:
	func _reclaimer_power_step() -> Dictionary:
		return {"text": "power first", "tool": "generator"}


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("deferred Med Bed and HOME COMFORTS", _test_reproduction)
	_run_case("contract gates, real payoff and rank cap", _test_contract_gates)
	_run_case("blueprints and competing offers", _test_slots)
	_run_case("Annex, Deep Wing and milestones", _test_boundaries)
	_run_case("inspector ENABLE restores income or diagnoses shedding", _test_inspector)
	_run_case("passive refresh, LOAD, away, New Wing and WARNING", _test_lifecycle)
	await _run_frame_case("mixed fleet rail matches bb1d3626", _test_mixed_rail)
	await _run_frame_case("ten crew, Also and longest recovery", _test_recovery_layout)
	_finish_suite("CONTRACT SALVAGE RECOVERY")


# Let _annex_open pay out normally, but defer the Med Bed until after stage III.
func _add_comforts(game: VaultGame) -> void:
	_add(game, REC)


func _disable(game: VaultGame, machine: VaultBuilding) -> void:
	_assert_true(game.toggle_building_enabled(machine.building_id), "switch off Reclaimer")
	_assert_true(machine.manually_disabled and not machine.powered, "manually offline")


func _stalled(count := 1) -> VaultGame:
	var game := _annex_open()
	_add(game, VaultBuilding.Kind.GENERATOR)
	for index in count:
		_reclaimer(game)
	_unlocked(24, 200, game)
	_assert_equal(game.get_powered_building_count(RK), count, "working before shutdown")
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			_disable(game, building)
	return game


func _test_reproduction() -> void:
	var game := _stalled()
	_expect_next(game, COMFORT, "select")
	_assert_true(game.place_blueprint(MED, _cell(game)), "queue the deferred Med Bed")
	_assert_false(game.comfort_pending(), "blueprint satisfies the Comfort prompt")
	_assert_equal(game.food_plan_spendable(), 16, "24 stock less the Med Bed commitment")
	_assert_equal(game.milestone_status().next_id, "comforts", "HOME COMFORTS unclaimed")
	_assert_equal(game.milestone_status().next_text, "", "milestone yields to the fallback")
	_assert_equal(game.contract_signable(), "salvage", "shortage precedes construction")
	var shown := _next(game)
	print("[REPRO] displayed Next on this tree: ", shown)
	print('[REPRO] false "THEY earn salvage for Contract 1" line displayed: ', "yes" if shown == EARNING % 1 else "no")
	_expect_next(game, RECOVER % 1, "select", RECOVER_HELP)
	_dispose(game)


func _test_contract_gates() -> void:
	var game := _stalled(4)
	_fit_everything(game)
	_stock(game, 264, 27)
	var cell := _cell(game)
	_assert_true(game.place_blueprint(MED, cell), "queue Med Bed at the slot cap")
	_assert_equal(game.contract_signable(), "meals", "meal shortage")
	_expect_next(game, "Next: YOU run the kitchen · THEY stock 28 meals for Contract 1", "select")
	game.food_system.meals = 200
	_assert_equal(game.contract_signable(), "blueprint", "unfinished build")
	_expect_next(game, "Next: YOU leave Haul + Craft on · THEY finish builds for Contract 1", "select")
	var med := game.get_building_at(cell)
	med.add_delivery(game.food_system.take_salvage(8))
	_assert_true(med.apply_build_work(8.0), "complete Med Bed before rollover")
	_regrid(game)
	game.food_system.salvage = 264
	game.residents[0].needs.food = 29.0
	_assert_equal(game.contract_signable(), "hungry", "hungry crew")
	_expect_next(game, "Next: YOU keep meals coming · THEY feed the crew for Contract 1", "select")
	_calm(game)
	_assert_equal(game.contract_signable(), "", "signable")
	_expect_next(game, "Next: YOU sign Contract 1 · THEY run it", "select")
	_assert_true(game.sign_contract(), "sign with the entire fleet disabled")
	_expect_next(game, "Next: YOU keep the vault running · THEY run Contract 1", "select")
	game._advance_contracts(240.0)
	_assert_equal(game.contracts_done, 1, "Contract 1 completed")
	_assert_equal(game.contract_signable(), "salvage", "Contract 2 short")
	_assert_true(game.food_plan_spendable() >= 20, "could buy another Reclaimer")
	_expect_next(game, RECOVER % 2, "select", RECOVER_HELP)
	game.food_system.salvage = 10
	game.contracts_done = 999
	game.prime_broker = 3
	game.prime_expansion = 3
	_expect_next(game, FINISHED, "select", RECOVER_HELP)
	game.ended = true
	_assert_equal(game.player_orders.reclaimer_next_step().text, PASSIVE, "ended vault")
	_dispose(game)


func _test_slots() -> void:
	var game := _unlocked(8)
	game.map_grid.cancel_dig(game.map_grid.supply_cache_cell)
	_add(game, MED)
	var blueprint := _reclaimer(game, false)
	_regrid(game)
	_expect_funding(game, 12, 4)
	game.food_system.salvage = 20
	_expect_next(game, EARNING % 1, "select")
	var machine := _reclaimer(game)
	_disable(game, machine)
	_expect_next(game, RECOVER % 1, "select", RECOVER_HELP)
	var probe := PowerProbe.new()
	probe.game = game
	_assert_equal(probe.reclaimer_next_step().text, "power first", "shed handling precedes recovery")
	probe.free()
	blueprint.add_delivery(game.food_system.take_salvage(20))
	_assert_true(blueprint.apply_build_work(8.0), "second Reclaimer complete")
	_assert_false(blueprint.powered or blueprint.manually_disabled, "awaiting grid allocation")
	_expect_next(game, EARNING % 1, "select")
	_dispose(game)


func _test_boundaries() -> void:
	var game := _annex_vault()
	_add(game, MED)
	_disable(game, _reclaimer(game))
	_expect_next(game, ANNEX, "select")
	_dispose(game)

	game = _annex_open()
	_add(game, MED)
	_disable(game, _reclaimer(game))
	_assert_true(game.begin_deep_wing(), "start Deep Wing")
	_expect_next(game, FINISHED, "select",
		"Select a completed Reclaimer and click ENABLE. A powered Reclaimer earns salvage for the Deep Wing, even while away.")
	_dispose(game)

	game = _stalled()
	_add(game, MED)
	game.food_system.salvage = 10
	_assert_equal(game.player_orders.reclaimer_next_step(true), {}, "ANNEX mode even with contracts open")
	game.milestone_claimed_ids.assign(["comforts"])
	game._refresh_milestone_status()
	_expect_next(game, "Next: YOU keep 38+ meals · THEY share a feast", "select")
	game.milestone_claimed_ids.append_array(["fed", "steady"])
	game.keep_running_seconds = 9.0 * DayCycle.SECONDS_PER_DAY
	game._refresh_milestone_status()
	_expect_next(game, DAY_20, "select")
	game.milestone_claimed_ids.append_array(["day20", "day30", "day45"])
	game.keep_running_seconds = 37.0 * DayCycle.SECONDS_PER_DAY
	game._refresh_milestone_status()
	_expect_next(game, "Next: YOU hold the vault to Day 60 · +25 salvage", "select")
	_dispose(game)


func _test_inspector() -> void:
	for brownout: bool in [false, true]:
		var game := _stalled(2)
		_add(game, MED)
		_regrid(game)
		game.food_system.salvage = 10
		if brownout:
			for index in range(game.power_grid.supply - game.power_grid.demand):
				_add(game, VaultBuilding.Kind.LAMP)
			_regrid(game)
		var machine: VaultBuilding
		for building: VaultBuilding in game.buildings:
			if building.kind == RK:
				machine = building
		game.select_building(machine.building_id)
		_expect_next(game, RECOVER % 1, "select", RECOVER_HELP)
		var button := game.player_orders.fixture_power_button
		_assert_true(button.is_visible_in_tree() and not button.disabled, "inspector button available")
		_assert_equal(button.text, "ENABLE", "explicit player choice")
		game.food_system.advance(8.0, game.buildings)
		_assert_equal(game.food_system.salvage, 10, "no passive earnings while disabled")
		button.pressed.emit()
		_assert_false(machine.manually_disabled, "enabled by inspector")
		_assert_equal(game.power_grid.is_building_shed(machine.building_id), brownout, "allocation after ENABLE")
		if brownout:
			_expect_next(game, POWER, "generator", POWER_HELP)
		else:
			_assert_true(machine.powered, "running among disabled machines")
			_expect_next(game, EARNING % 1, "select")
		game.food_system.advance(8.0, game.buildings)
		_assert_equal(game.food_system.salvage, 10 if brownout else 11, "one payout only if powered")
		_dispose(game)


func _passive_refresh(game: VaultGame, times := 1) -> void:
	var snapshot := game.create_snapshot().duplicate(true)
	var resources := game.food_system.serialize()
	for index in times:
		game.player_orders.refresh()
	_assert_variants_equal(snapshot, game.create_snapshot(), "no simulation changes on refresh")
	_assert_equal(game.food_system.serialize(), resources, "no spending or income on refresh")


func _test_lifecycle() -> void:
	var game := _stalled()
	_add(game, MED)
	_regrid(game)
	game.food_system.salvage = 10
	game.map_grid.cancel_dig(game.map_grid.supply_cache_cell)
	var orders := game.player_orders
	_expect_next(game, RECOVER % 1, "select", RECOVER_HELP)
	_passive_refresh(game, 100)
	_assert_true(game.save_game(false), "save disabled fleet")
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			_assert_true(game.toggle_building_enabled(building.building_id), "change power state before LOAD")
	_expect_next(game, EARNING % 1, "select")
	game.food_system.salvage = 400
	_assert_true(game.load_game(), "LOAD stalled contract")
	_assert_equal(game.food_system.salvage, 10, "LOAD restores stock")
	_expect_next(game, RECOVER % 1, "select", RECOVER_HELP)
	_passive_refresh(game)
	_assert_true(game.start_away_catchup(80, 8), "replay one income interval")
	_passive_refresh(game)
	for tick in 80:
		game._run_away_tick()
	_assert_true(orders.is_away_card_open() and not game._away_report.rolled_back, "replay settled")
	_assert_equal(game._away_report.reclaimed_salvage, 0, "no earnings while away")
	_assert_equal(game.food_system.salvage, 10, "stock unchanged")
	orders.away_stay_button.pressed.emit()
	_passive_refresh(game)
	_expect_next(game, RECOVER % 1, "select", RECOVER_HELP)
	_assert_equal(game.get_reclaimer_count(), 1, "machine retained")
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			_assert_true(building.manually_disabled and not building.powered, "still switched off")
	game.new_wing()
	game.begin_shift()
	_assert_true(game.player_orders == orders and not game.keep_running, "New Wing reuses HUD")
	_passive_refresh(game)
	_assert_equal(_next(game), "Next: YOU place 1 bunk · THEY craft from Craft", "fresh objective")
	game.breach_system.advance(0.0, game.breach_system.warning_at)
	_assert_equal(game.breach_system.phase, BreachSystem.Phase.WARNING, "seeded warning time")
	_assert_true(orders.breach_warning_panel.visible, "WARNING opens")
	_passive_refresh(game)
	_assert_false(orders.objective_label.text.contains("Reclaimer"), "WARNING has no stale recovery")
	_dispose(game)


func _rail_text(orders: PlayerOrders) -> Array[String]:
	var lines: Array[String] = []
	for control: Control in orders.hud_rail_content.find_children("*", "Control", true, false):
		if control.is_visible_in_tree() and (control is Label or control is Button or control is RichTextLabel):
			lines.append(control.text)
	return lines


func _test_mixed_rail() -> void:
	var game := _stalled()
	var second := _reclaimer(game)
	_regrid(game)
	_assert_true(second.powered, "second Reclaimer powered")
	_assert_true(game.place_blueprint(MED, _cell(game)), "same pending Med Bed as the reproduction")
	for stock in [24, 27]:
		game.food_system.salvage = stock
		_expect_next(game, EARNING % 1, "select")
		await _layout()
		# All visible rail controls in tree order, including the roster and inspector.
		var expected := [
			EARNING % 1, "NEW CREW · EKO MOVES IN", "CONTRACTS OPEN · 8 crew",
			"CONTRACT 1 · Salvage %d/264" % stock, "AUTO-SIGN", "−", "Keep 8", "+",
			"MILESTONES · 0/6", "HOME COMFORTS · Rec + Med · 1/2 · +10 salvage",
			"WING ORDERS · 0/2 · Reclaimers +7.5/min",
			"Reclamation · +18 in 25 s · 8 left", "[  ] Fit Grow Mk II → Charge Mk II",
			"[  ] Stock 16 meals (16/16) → Air Mk II", "DETAILS ▸", "RESIDENT ROSTER", "PRIORITIES [P]",
			"Ari · HP 100 · MOOD 100 · LOW 100\nWalking to excavation",
		]
		if stock == 27:
			# Only 19 spendable after the queued Med Bed, enough for the fit.
			expected.insert(10, "Grow Tray Mk II · 18 salvage")
			expected.insert(1, "Also: fit Grow Tray Mk II · 18")
		for crew in ["Bo", "Cyra", "Dax", "Eko", "Hale", "Ines", "Jory"]:
			expected.append("%s · HP 100 · MOOD 100 · LOW 100\nIdle" % crew)
		expected.append_array(["MAINTENANCE HATCH", "CONTAINED · Patch complete\nNo further breach oxygen loss."])
		_assert_variants_equal(expected, _rail_text(game.player_orders), "bb1d3626 rail at %d salvage" % stock)
	_dispose(game)


func _test_recovery_layout() -> void:
	var game := _ten()
	_add(game, MED)
	_disable(game, _reclaimer(game))
	game.prime_broker = 3
	game.prime_expansion = 3
	game.contracts_done = 998
	game.food_system.salvage = 19
	for also: bool in [true, false]:
		if not also:
			_fit_everything(game)
		_expect_next(game, RECOVER % 999, "select", RECOVER_HELP)
		var context := "ten crew recovery Also=%s" % also
		await _check_rail(game.player_orders, context)
		_assert_equal(_also_shown(game), also, context)
		_assert_true(game.player_orders.right_scroll.size.y >= (125.0 if also else 150.0), context + " roster floor")
		await _assert_rows_reachable(game, context)
	game.contracts_done = 999
	_expect_next(game, FINISHED, "select", RECOVER_HELP)
	await _check_rail(game.player_orders, "contracts finished")
	_dispose(game)
