extends "res://tests/test_running_contract_payoff.gd"

# Inherit the private save, checkpoint, records, Best and preferences, plus the ten-crew HUD.
const FIRST := "Next: YOU place a Reclaimer · THEY earn salvage"
const SECOND := "Next: YOU place Reclaimer 2/4 · THEY earn more salvage"
const ANNEX := "Next: YOU set the meal reserve · THEY build the Annex"
const PASSIVE := "Next: YOU keep the vault running · THEY earn salvage"
const DAY_20 := "Next: YOU hold the vault to Day 20 · +20 salvage"
const MARK := "Next: YOU mark %d rock [E] · THEY fund the Reclaimer"
const HAUL := "Next: YOU leave Dig + Haul on · THEY fund the Reclaimer"
const SHORT := "The Reclaimer blueprint is %d salvage short. Each dug rock tile yields 3 salvage once hauled."


# Real spendable stock already subtracts the entire queue. Force the two offers
# to coincide only in this selector probe so reversing their order is observable.
class CompetingOffers extends PlayerOrders:
	func _salvage_shortfall(kind: int) -> int:
		return 1 if kind == VaultBuilding.Kind.RECLAIMER else super._salvage_shortfall(kind)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("Annex placement, digging, marked rock and rubble", _test_funding_sources)
	_run_case("deliveries, cargo, exact stock and completion", _test_delivery)
	_run_case("cancellation restores placement", _test_cancel_first)
	_run_case("FULL, funded construction and later blueprints", _test_full_and_later)
	_run_case("funding precedes an offer for another slot", _test_offer_order)
	_run_case("dated actions, countdown and undated goals", _test_calendar)
	_run_case("starvation outranks funding", _test_hunger_priority)
	_run_case("air and power outrank funding", _test_air_priority)
	_run_case("Comfort and Annex room outrank funding", _test_annex_priority)
	_run_case("Deep Wing air and room outrank funding", _test_deep_priority)
	_run_case("a shed machine leads while the first blueprint still needs salvage", _test_shed_priority)
	_run_case("mixed queue and same-kind debt", _test_mixed_queue)
	_run_case("stable refresh, LOAD and New Wing", _test_funding_refresh)
	await _run_frame_case("Next, rail and ten-crew roster geometry", _test_funding_layout)
	_finish_suite("RECLAIMER FUNDING GUIDANCE")


func _annex_vault(comforts := true) -> VaultGame:
	var game := _running()
	if comforts:
		_add_comforts(game)
	_add(game, VaultBuilding.Kind.GENERATOR)
	_add(game, VaultBuilding.Kind.GENERATOR)
	_add(game, AR)
	_regrid(game)
	_stock(game, 0, 200)
	_assert_true(game.annex_active(), "Annex under construction")
	return game


func _place_first(game: VaultGame) -> VaultBuilding:
	# The Day 7 clock jump automatically marked the Day 4 cache for digging.
	game.map_grid.cancel_dig(game.map_grid.supply_cache_cell)
	_assert_true(game.map_grid.dig_marks.is_empty(), "no pre-existing dig marks")
	_assert_equal(game.job_system.get_uncredited_rubble(), 0, "no unhauled salvage")
	_assert_equal(game.get_reclaimer_count(), 0, "no earlier Reclaimer")
	var cell := _cell(game)
	_assert_true(game.place_blueprint(RK, cell), "place the first Reclaimer")
	var blueprint := game.get_building_at(cell)
	_assert_true(blueprint.needs_supply() and not blueprint.complete, "the first blueprint needs salvage")
	_assert_equal(game.player_orders._salvage_shortfall(RK), 20, "the full cost is outstanding")
	return blueprint


func _expect_next(game: VaultGame, text: String, tool: String, help := "", suffix := "") -> void:
	_assert_equal(_next(game), text + suffix, "live Next")
	var step := game.player_orders._displayed_next_step
	_assert_equal(step.get("text"), text, "displayed step")
	_assert_equal(step.get("tool"), tool, "suggested tool for " + text)
	_assert_equal(step.get("help", ""), help, "help for " + text)


func _expect_funding(game: VaultGame, shortfall: int, rocks: int) -> void:
	if rocks == 0:
		_expect_next(game, HAUL, "select", SHORT % shortfall)
	else:
		_expect_next(game, MARK % rocks, "dig", SHORT % shortfall)


func _test_funding_sources() -> void:
	var game := _annex_vault()
	_expect_next(game, FIRST, "reclaim")
	game.food_system.salvage = 20
	_expect_next(game, FIRST, "reclaim")
	game.food_system.salvage = 0
	_place_first(game)
	_expect_funding(game, 20, 7)
	for x in range(17, 24):
		_assert_true(game.map_grid.queue_dig(Vector2i(x, 10)), "mark connected rock")
		if x == 18:
			_expect_funding(game, 20, 5)
	_expect_funding(game, 20, 0)
	for x in range(17, 24):
		_assert_true(game.map_grid.apply_dig_work(Vector2i(x, 10), 8.0), "dig the marked rock")
	_assert_true(game.map_grid.dig_marks.is_empty(), "only rubble remains")
	_assert_equal(game.job_system.get_uncredited_rubble(), 21, "seven real rubble jobs cover the cost")
	_expect_funding(game, 20, 0)
	_dispose(game)


func _test_delivery() -> void:
	var game := _annex_vault()
	var blueprint := _place_first(game)
	_assert_equal(blueprint.add_delivery(7), 7, "partial delivery")
	_expect_funding(game, 13, 5)
	var supply := game.job_system._find_matching_job(JobSystem.JobType.SUPPLY_BUILD, blueprint.cell, blueprint.building_id)
	supply.in_transit = 4
	_assert_equal(game.job_system.get_build_supply_in_transit(blueprint.building_id), 4, "cargo is on its way")
	_expect_funding(game, 9, 3)
	game.food_system.salvage = 8
	_expect_funding(game, 1, 1)
	game.food_system.salvage = 9
	_assert_equal(game.player_orders._salvage_shortfall(RK), 0, "delivery plus cargo plus stock exactly covers 20")
	_assert_false(blueprint.complete, "assembly still pending")
	_expect_next(game, ANNEX, "select")
	supply.in_transit = 0
	game.food_system.salvage = 0
	_assert_equal(blueprint.add_delivery(13), 13, "all supplies delivered")
	_expect_next(game, ANNEX, "select")
	_assert_true(blueprint.apply_build_work(8.0), "complete the Reclaimer")
	_regrid(game)
	_assert_true(blueprint.powered, "finished and powered")
	_expect_next(game, ANNEX, "select")
	game.food_system.salvage = 20
	_expect_next(game, SECOND, "reclaim")
	_assert_true(game.place_blueprint(RK, _cell(game)), "queue the next Reclaimer")
	game.food_system.salvage = 0
	_assert_equal(game.player_orders._salvage_shortfall(RK), 20, "later blueprint is unpaid")
	_expect_next(game, ANNEX, "select")
	_dispose(game)


func _test_cancel_first() -> void:
	var game := _annex_vault()
	var cell := _place_first(game).cell
	_expect_funding(game, 20, 7)
	game.set_tool("cancel")
	_assert_true(game.issue_order(cell), "cancel the unpaid blueprint")
	_assert_equal(game.get_reclaimer_count(), 0, "slot freed")
	_expect_next(game, FIRST, "reclaim")
	_dispose(game)


func _test_full_and_later() -> void:
	var game := _calm_fallback()
	game.food_system.salvage = 0
	_assert_true(game.annex_done and not game.milestones_active(), "FULL fallback")
	_expect_next(game, FIRST, "reclaim")
	var first := _place_first(game)
	_expect_funding(game, 20, 7)
	game.food_system.salvage = 20
	_expect_next(game, PASSIVE, "select")
	_assert_false(first.complete, "exact stock leaves the first machine unfinished")
	game.food_system.salvage = 0
	_expect_funding(game, 20, 7)
	first.add_delivery(20)
	_assert_true(first.apply_build_work(8.0), "first machine built")
	_regrid(game)
	_expect_next(game, PASSIVE, "select")
	_assert_true(game.place_blueprint(RK, _cell(game)), "place an unpaid second machine")
	_assert_equal(game.player_orders._salvage_shortfall(RK), 20, "second machine short")
	_expect_next(game, PASSIVE, "select")
	_dispose(game)


func _test_offer_order() -> void:
	var game := _annex_vault()
	_place_first(game)
	game.food_system.salvage = 40
	_assert_equal(game.food_plan_spendable(), 20, "the next slot is affordable")
	_expect_next(game, SECOND, "reclaim")
	var probe := CompetingOffers.new()
	probe.game = game
	_assert_equal(probe.reclaimer_next_step(true), {"text": MARK % 1, "tool": "dig", "help": SHORT % 1},
		"an outstanding first build takes priority over the next slot")
	probe.free()
	_dispose(game)


func _test_calendar() -> void:
	var game := _annex_open()
	game.milestone_claimed_ids.assign(["comforts", "fed", "steady"])
	game.keep_running_seconds = 9.0 * DayCycle.SECONDS_PER_DAY
	game.player_orders.clear_survival_tips()
	game._refresh_milestone_status()
	_assert_equal(game.milestone_status().next_id, "day20", "active dated milestone")
	_expect_next(game, DAY_20, "select")
	var first := _place_first(game)
	_expect_funding(game, 20, 7)
	game.food_system.salvage = 20
	_expect_next(game, DAY_20, "select")
	_assert_equal(game.player_orders.reclaimer_next_step(), {"text": PASSIVE, "tool": "select"}, "FULL stays passive at cost")
	game.food_system.salvage = 0
	game.milestone_claimed_ids.pop_back()
	game._refresh_milestone_status()
	_assert_equal(game.milestone_status().next_id, "steady", "undated goal with enough crew")
	_expect_next(game, "Next: YOU lift crew mood to 70+ · +15 salvage", "select")
	game.milestone_claimed_ids.append("steady")
	game._refresh_milestone_status()
	_expect_funding(game, 20, 7)
	first.add_delivery(20)
	_assert_true(first.apply_build_work(8.0), "finish before the deadline")
	_regrid(game)
	_assert_true(game.place_blueprint(RK, _cell(game)), "another unpaid blueprint during the countdown")
	_expect_next(game, DAY_20, "select")
	_dispose(game)


func _test_hunger_priority() -> void:
	var game := _annex_vault()
	_add(game, VaultBuilding.Kind.KITCHEN)
	_add(game, VaultBuilding.Kind.GROW_TRAY)
	_regrid(game)
	_place_first(game)
	_expect_funding(game, 20, 7)
	game.food_system.meals = 0
	game.food_system.raw_food = FoodSystem.COOK_INPUT
	game.residents[0].needs.food = 19.0
	for resident: VaultResident in game.residents:
		resident.set_work_priority("cook", VaultResident.PRIORITY_DISABLED)
	_expect_next(game, "Next: Ari starving · YOU enable Cook · THEY cook", "select",
		"Enable Cook on a living, undrafted resident so the powered Nutrient Station can run.")
	_assert_equal(game.player_orders._displayed_next_step.get("cause"), "food", "starvation on the HUD")
	_assert_equal(game.player_orders.keep_running_default_step().get("text"), MARK % 7, "funding still available")
	_dispose(game)


func _test_air_priority() -> void:
	var game := _annex_vault()
	_place_first(game)
	_expect_funding(game, 20, 7)
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind == AR:
			_assert_true(game.deconstruct_building(building.building_id), "remove recycling")
	game.food_system.salvage = 0
	_regrid(game)
	# Four residents use 0.32/s. LOW in 50 s, last safe tap in 88.5 s.
	game.oxygen_system.oxygen = 51.0
	_assert_true(game.player_orders.air_early_warning(), "early warning active")
	_expect_next(game, "Next: YOU place Air Recycler · THEY craft it", "air",
		"Oxygen reaches LOW within a minute. Place an Air Recycler (3 power); Craft auto-builds the blueprint.",
		" · BUILD AIR IN 1:29")
	_assert_equal(game.player_orders._displayed_next_step.get("cause"), "air", "air warning on the HUD")
	var spare := game.power_grid.supply - game.power_grid.demand
	for index in spare:
		_add(game, VaultBuilding.Kind.LAMP)
	_regrid(game)
	_assert_equal(game.power_grid.supply, game.power_grid.demand, "no power for an Air Recycler")
	_expect_next(game, "Next: YOU place a Charge Node · THEY power the Air Recycler", "generator",
		"Oxygen reaches LOW within a minute. Place an Air Recycler (3 power), after a Charge Node for power; Craft auto-builds the blueprint.")
	_assert_equal(game.player_orders.keep_running_default_step().get("text"), MARK % 7, "power leads an available funding step")
	_dispose(game)


func _zone_floor(game: VaultGame) -> void:
	for cell: Vector2i in game._annex_free_cells(999):
		game.map_grid.paint_stockpile(cell)
	_assert_equal(game.annex_room_short(), 4, "all four required cells are blocked")


func _test_annex_priority() -> void:
	var game := _annex_vault(false)
	_place_first(game)
	_assert_true(game.comfort_pending(), "Comfort pending")
	_expect_next(game, "Next: YOU tap comfort · THEY build Rec + Med", "select")
	_add_comforts(game)
	_expect_funding(game, 20, 7)
	_zone_floor(game)
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	_assert_true(game.annex_waiting_for_room(), "paid Annex needs room")
	_expect_next(game, "Next: YOU free 4 floor cells · THEY open the Annex", "dig",
		"The Annex needs 4 floor cells more without a fixture or stockpile zone. Dig rock [E] or clear a zone.")
	_dispose(game)


func _test_deep_priority() -> void:
	var game := _annex_open()
	_assert_true(game.begin_deep_wing(), "begin the Deep Wing")
	_place_first(game)
	_expect_funding(game, 20, 7)
	for building: VaultBuilding in game.buildings:
		if building.kind == AR:
			building.manually_disabled = true
	_regrid(game)
	game.deep_wing_meals = game.deep_wing_meals_quota()
	game.deep_wing_salvage = game.deep_wing_salvage_quota()
	_assert_true(game.deep_wing_waiting_for_air(), "recruit needs more air")
	_expect_next(game, "Next: YOU place an Air Recycler · THEY open the Deep Wing", "air",
		"One more resident would use all the air the powered Air Recyclers make. Place and power another Air Recycler.")
	_zone_floor(game)
	_assert_true(game.deep_wing_waiting_for_room(), "paid Deep Wing needs room")
	_expect_next(game, "Next: YOU free 4 floor cells · THEY open the Deep Wing", "dig",
		"The Deep Wing needs 4 floor cells more without a fixture or stockpile zone. Dig rock [E] or clear a zone.")
	_dispose(game)


func _test_shed_priority() -> void:
	var game := _annex_vault()
	var first := _place_first(game)
	_expect_funding(game, 20, 7)
	# Only finished machines can be shed. Finish a second one ahead of the first.
	var machine := _reclaimer(game)
	_regrid(game)
	var spare := game.power_grid.supply - game.power_grid.demand
	for index in range(spare + 1):
		_add(game, VaultBuilding.Kind.LAMP)
	_regrid(game)
	_assert_true(game.power_grid.is_building_shed(machine.building_id), "the finished machine lost power")
	_assert_true(first.needs_supply() and game.player_orders._salvage_shortfall(RK) == 20, "first blueprint remains unpaid")
	_expect_next(game, "Next: YOU place a Charge Node · THEY power the Reclaimer", "generator",
		"The grid lacks available power for the Reclaimer. Place a Charge Node to add 7 power.")
	_dispose(game)


func _test_mixed_queue() -> void:
	var game := _annex_vault()
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, _cell(game)), "queue a bunk first")
	_place_first(game)
	game.food_system.salvage = 8
	_assert_equal(game.queued_build_commitment(), 28, "both blueprints owe salvage")
	var observed := _next(game)
	print("MIXED QUEUE OBSERVED: ", observed)
	_assert_equal(observed, MARK % 4, "the Reclaimer shares stock without reserving the bunk's cost")
	_expect_funding(game, 12, 4)
	game.food_system.salvage = 20
	_expect_next(game, ANNEX, "select")
	_assert_true(game.place_blueprint(RK, _cell(game)), "two unfinished Reclaimers and no completed one")
	_expect_funding(game, 20, 7)
	_dispose(game)


func _test_funding_refresh() -> void:
	var game := _annex_vault()
	var orders := game.player_orders
	_place_first(game)
	for refresh in 100:
		_expect_funding(game, 20, 7)
	_assert_true(game.save_game(false), "save unpaid blueprint privately")
	game.food_system.salvage = 20
	_expect_next(game, ANNEX, "select")
	_assert_true(game.load_game(), "LOAD the same unpaid blueprint")
	_assert_equal(game.food_system.salvage, 0, "restored empty stock")
	_assert_equal(game.get_reclaimer_count(), 1, "restored blueprint")
	for refresh in 3:
		_expect_funding(game, 20, 7)
	game.new_wing()
	game.begin_shift()
	_assert_true(game.player_orders == orders and not game.keep_running, "same HUD in a fresh wing")
	_assert_equal(game.get_reclaimer_count(), 0, "New Wing clears the queue")
	var fresh := _next(game)
	_assert_true(fresh.begins_with("Next: ") and not fresh.contains("Reclaimer"), "New Wing clears the funding line")
	_assert_equal(orders._displayed_next_step.get("text"), fresh, "fresh step shown")
	_assert_false(str(orders._displayed_next_step.get("help", "")).contains("Reclaimer"), "no stale funding help")
	_dispose(game)


func _check_rail(orders: PlayerOrders, context: String) -> void:
	await _layout()
	var label := orders.objective_label
	var rail := orders.hud_rail_content.get_global_rect()
	var roster := orders.right_scroll.get_global_rect()
	print("GEOMETRY %s Next=%s rail=%s roster=%s" % [context, label.get_global_rect(), rail, roster])
	_assert_equal(root.get_visible_rect(), Rect2(0, 0, 1280, 720), "design viewport")
	_assert_equal(label.get_global_rect(), Rect2(983, 63, 284, 49), context + " Next rect")
	_assert_equal(rail, Rect2(971, 53, 308, 658), context + " rail rect")
	_assert_true(label.is_visible_in_tree() and label.get_line_count() <= 2, context + " visible within two lines")
	_assert_equal(label.get_parent().get_child_count(), 12, context + " original summary rows")
	_assert_equal(label.get_parent().get_parent().get_child_count(), 2, context + " original rail rows")


func _test_funding_layout() -> void:
	var game := _annex_vault()
	_expect_next(game, FIRST, "reclaim")
	await _check_rail(game.player_orders, "placement")
	_place_first(game)
	_expect_funding(game, 20, 7)
	await _check_rail(game.player_orders, "mark rock")
	game.job_system.queue_rubble(Vector2i(18, 11), 20)
	_expect_funding(game, 20, 0)
	await _check_rail(game.player_orders, "Dig + Haul")
	_dispose(game)
	game = _ten()
	for also: bool in [true, false]:
		if not also:
			_fit_everything(game)
		_signable(game)
		game.player_orders.refresh()
		var context := "ten crew idle Also=%s" % also
		await _check_rail(game.player_orders, context)
		_assert_equal(_also_shown(game), also, context)
		var floor_px := 125.0 if also else 150.0
		_assert_true(game.player_orders.right_scroll.size.y >= floor_px, context + " roster floor %d px" % floor_px)
		await _assert_rows_reachable(game, context)
	_dispose(game)
