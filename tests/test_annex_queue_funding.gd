extends "res://tests/test_reclaimer_funding_guidance.gd"

# Inherit the real seal win, private save/checkpoint, records, Best, preferences and live HUD.
const REC := VaultBuilding.Kind.RECREATION_CONSOLE
const MED := VaultBuilding.Kind.MEDICAL_BED
const COMFORT := "Next: YOU tap comfort · THEY build Rec + Med"
const QUEUE_MARK := "Next: YOU mark %d rock [E] · THEY fund the build queue"
const QUEUE_HAUL := "Next: YOU leave Dig + Haul on · THEY fund the build queue"
const QUEUE_HELP := "Queued builds are %d salvage short. Dig rock and haul the rubble. The Annex takes salvage once all builds finish."


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("Comfort with power, without spare power and by a dark bunk", _test_comfort_plans)
	_run_case("shared stock, exact threshold and mixed builds", _test_queue_stock)
	_run_case("delivered, in transit and assembling", _test_queue_delivery)
	_run_case("dig marks, loose rubble and carried rubble", _test_queue_rubble)
	_run_case("cancel and replace a Comfort blueprint", _test_queue_cancel)
	_run_case("empty queue, first blueprint and completed Reclaimers", _test_queue_reclaimers)
	_run_case("Annex salvage quota and room wait", _test_queue_quota)
	_run_case("starvation and latched medical care", _test_queue_care)
	_run_case("air warning and power recovery", _test_queue_air)
	_run_case("milestones and Deep Wing air and room waits", _test_queue_milestones)
	_run_case("post-Annex fallback, Deep Wing and contracts", _test_queue_expansion)
	await _run_frame_case("Comfort click through excavation, hauling, assembly and Annex contribution", _test_queue_pipeline)
	_run_case("100 refreshes, LOAD and New Wing", _test_queue_refresh)
	await _run_frame_case("queue guidance and ten-crew rail geometry", _test_queue_layout)
	_finish_suite("ANNEX QUEUE FUNDING")


func _expect_queue(game: VaultGame, shortfall: int, rocks: int) -> void:
	if rocks == 0:
		_expect_next(game, QUEUE_HAUL, "select", QUEUE_HELP % shortfall)
	else:
		_expect_next(game, QUEUE_MARK % rocks, "dig", QUEUE_HELP % shortfall)


func _comfort_ready(dark := false, at_capacity := false) -> VaultGame:
	var game := _annex_vault(false)
	# Remove the automatic Day 4 cache designation so only the player's rock counts.
	game.map_grid.cancel_dig(game.map_grid.supply_cache_cell)
	_assert_true(game.map_grid.dig_marks.is_empty(), "clear dig queue")
	_assert_equal(game.job_system.get_uncredited_rubble(), 0, "no old rubble")
	var bunk := _add_completed_building(game, VaultBuilding.Kind.BED, Vector2i(28, 18) if dark else Vector2i(21, 14))
	if at_capacity:
		for index in game._planned_power_spare():
			_add(game, VaultBuilding.Kind.LAMP)
	_regrid(game)
	game.refresh_lighting()
	_assert_equal(game.lighting_system.is_floor_dark(bunk.cell), dark, "bunk lighting")
	_assert_equal(game._planned_power_spare() == 0, at_capacity, "power for Comfort")
	_assert_equal(game.food_system.salvage, 0, "empty stock at the tap")
	_expect_next(game, COMFORT, "select")
	var button := game.player_orders.comfort_button
	_assert_true(button.is_visible_in_tree() and not button.disabled, "Comfort is actionable")
	return game


func _check_comfort(game: VaultGame, kinds: Array, cost: int, rocks: int) -> void:
	var queued := []
	for building: VaultBuilding in game.buildings:
		if not building.complete:
			queued.append(building.kind)
			_assert_true(building.needs_supply(), "each blueprint is unpaid")
	_assert_equal(queued, kinds, "actual pieces queued by the button")
	_assert_false(game.comfort_pending() or game.player_orders.comfort_box.visible, "Comfort card retires on tap")
	_assert_equal(game.food_system.salvage, 0, "no advance charge")
	_assert_equal(game.queued_build_commitment(), cost, "entire Comfort plan owed")
	_expect_queue(game, cost, rocks)


func _queued_comfort() -> VaultGame:
	var game := _comfort_ready()
	game.player_orders.comfort_button.pressed.emit()
	_check_comfort(game, [REC, MED], 16, 6)
	return game


func _test_comfort_plans() -> void:
	var game := _queued_comfort()
	_dispose(game)
	game = _comfort_ready(false, true)
	game.player_orders.comfort_button.pressed.emit()
	_check_comfort(game, [VaultBuilding.Kind.GENERATOR, REC, MED], 34, 12)
	_dispose(game)
	game = _comfort_ready(true)
	game.player_orders.comfort_button.pressed.emit()
	_check_comfort(game, [REC, MED, VaultBuilding.Kind.LAMP], 21, 7)
	_dispose(game)


func _test_queue_stock() -> void:
	var game := _queued_comfort()
	game.food_system.salvage = 8
	_expect_queue(game, 8, 3)
	game.food_system.salvage = 15
	_expect_queue(game, 1, 1)
	for stock in [16, 17]:
		game.food_system.salvage = stock
		_assert_equal(game.queued_build_commitment(), 16, "both blueprints still await delivery")
		_expect_next(game, FIRST, "reclaim")
	game.food_system.salvage = 8
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, _cell(game)), "add an unpaid bunk")
	_assert_equal(game.queued_build_commitment(), 24, "bunk and both comforts share one stock")
	_expect_queue(game, 16, 6)
	game.food_system.salvage = 16
	_expect_queue(game, 8, 3)
	_dispose(game)


func _test_queue_delivery() -> void:
	var game := _queued_comfort()
	var rec: VaultBuilding = game.buildings[-2]
	var med: VaultBuilding = game.buildings[-1]
	_assert_equal(rec.add_delivery(4), 4, "half a Rec Console delivered")
	_expect_queue(game, 12, 4)
	var supply := game.job_system._find_matching_job(JobSystem.JobType.SUPPLY_BUILD, med.cell, med.building_id)
	supply.in_transit = 5
	_expect_queue(game, 7, 3)
	game.food_system.salvage = 6
	_expect_queue(game, 1, 1)
	game.food_system.salvage = 7
	_expect_next(game, FIRST, "reclaim")
	supply.in_transit = 0
	_expect_queue(game, 5, 2)
	game.food_system.salvage = 0
	_assert_equal(med.add_delivery(8), 8, "Med supplied")
	_assert_equal(rec.add_delivery(4), 4, "Rec supplied")
	_assert_false(rec.apply_build_work(1.0), "Rec still assembling")
	_assert_false(med.complete, "Med still assembling")
	_assert_equal(game.queued_build_commitment(), 0, "all delivered")
	_expect_next(game, FIRST, "reclaim")
	_dispose(game)


func _mark_rock(game: VaultGame, first_x: int, count: int) -> void:
	game.set_tool("dig")
	for x in range(first_x, first_x + count):
		var cell := Vector2i(x, 10)
		_assert_true(game.map_grid.has_walkable_neighbor(cell), "rock borders the chamber")
		_assert_true(cell != game.map_grid.supply_cache_cell and game.map_grid.get_dig_yield(cell) == 3, "ordinary rock")
		_assert_true(game.issue_order(cell), "designate connected rock %s" % cell)


func _test_queue_rubble() -> void:
	var game := _queued_comfort()
	_mark_rock(game, 18, 2)
	_expect_queue(game, 16, 4)
	for x in range(18, 20):
		_assert_true(game.map_grid.apply_dig_work(Vector2i(x, 10), 8.0), "excavate to loose rubble")
	_assert_true(game.map_grid.dig_marks.is_empty(), "only rubble remains")
	_expect_queue(game, 16, 4)
	var job := game.job_system._find_matching_job(JobSystem.JobType.HAUL_RUBBLE, Vector2i(18, 10), -1)
	var carrier: VaultResident = game.residents[0]
	game.job_system._assign_job(carrier, job)
	carrier.carrying = 3
	carrier.carrying_kind = "salvage"
	carrier.job_phase = "deposit"
	_assert_equal(job.amount, 3, "rubble job retains the carried amount")
	_assert_equal(game.job_system.get_uncredited_rubble(), 6, "one load carried and one loose")
	_expect_queue(game, 16, 4)
	_mark_rock(game, 20, 3)
	_expect_queue(game, 16, 1)
	_mark_rock(game, 23, 1)
	_expect_queue(game, 16, 0)
	for x in range(20, 24):
		_assert_true(game.map_grid.apply_dig_work(Vector2i(x, 10), 8.0), "excavate the remaining marks")
	_assert_equal(game.job_system.get_uncredited_rubble(), 18, "rubble alone covers the queue")
	_expect_queue(game, 16, 0)
	_dispose(game)


func _test_queue_cancel() -> void:
	var game := _queued_comfort()
	var med: VaultBuilding = game.buildings[-1]
	game.set_tool("cancel")
	_assert_true(game.issue_order(med.cell), "cancel unpaid Med Bed")
	_assert_equal(game.queued_build_commitment(), 8, "unpaid Rec still competes with Comfort")
	_expect_next(game, COMFORT, "select")
	_assert_true(game.player_orders.comfort_box.is_visible_in_tree(), "Comfort returns")
	_assert_equal(game.player_orders.keep_running_default_step().text, COMFORT, "Comfort also wins inside the default selector")
	game.player_orders.comfort_button.pressed.emit()
	_check_comfort(game, [REC, MED], 16, 6)
	_dispose(game)


func _test_queue_reclaimers() -> void:
	var game := _annex_vault()
	game.map_grid.cancel_dig(game.map_grid.supply_cache_cell)
	_assert_equal(game.queued_build_commitment(), 0, "completed comforts and empty queue")
	_expect_next(game, FIRST, "reclaim")
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, _cell(game)), "only the bunk is unpaid")
	_expect_queue(game, 8, 3)
	_dispose(game)

	game = _queued_comfort()
	var first := _place_first(game)
	_assert_equal(game.queued_build_commitment(), 36, "Reclaimer placed alongside Rec and Med")
	_expect_funding(game, 20, 7)
	game.food_system.salvage = 20
	_expect_next(game, ANNEX, "select")
	game.food_system.salvage = 0
	first.add_delivery(20)
	_assert_true(first.apply_build_work(8.0), "finish first Reclaimer")
	_regrid(game)
	_assert_equal(game.queued_build_commitment(), 16, "unpaid comforts remain")
	_expect_next(game, ANNEX, "select")
	game.food_system.salvage = 36
	_expect_next(game, SECOND, "reclaim")
	_reclaimer(game)
	_regrid(game)
	game.food_system.salvage = 0
	_expect_next(game, ANNEX, "select")
	_dispose(game)


func _test_queue_quota() -> void:
	var game := _queued_comfort()
	game.annex_salvage = 149
	_expect_queue(game, 16, 6)
	game.annex_salvage = 150
	_assert_true(game.annex_active() and not game.annex_quotas_met(), "only meals remain")
	_expect_next(game, FIRST, "reclaim")
	_zone_floor(game)
	game.annex_meals = VaultGame.ANNEX_MEALS
	_assert_true(game.annex_waiting_for_room(), "paid Annex needs room")
	_expect_next(game, "Next: YOU free 4 floor cells · THEY open the Annex", "dig",
		"The Annex needs 4 floor cells more without a fixture or stockpile zone. Dig rock [E] or clear a zone.")
	_dispose(game)


func _test_queue_care() -> void:
	var game := _queued_comfort()
	var care := "Next: YOU leave Haul + Craft on · THEY finish the Med Bed"
	game.residents[0].needs.health = 65.0
	_expect_next(game, care, "select", "Keep Haul + Craft above OFF so crew supply and finish the Med Bed blueprint.")
	game.residents[0].needs.health = 100.0
	_expect_next(game, care, "select")
	game.keep_running_seconds += 11.0
	_expect_queue(game, 16, 6)
	_dispose(game)

	game = _queued_comfort()
	_add(game, VaultBuilding.Kind.KITCHEN)
	_add(game, VaultBuilding.Kind.GROW_TRAY)
	_regrid(game)
	game.food_system.meals = 0
	game.food_system.raw_food = FoodSystem.COOK_INPUT
	game.residents[0].needs.food = 19.0
	for resident: VaultResident in game.residents:
		resident.set_work_priority("cook", VaultResident.PRIORITY_DISABLED)
	_expect_next(game, "Next: Ari starving · YOU enable Cook · THEY cook", "select",
		"Enable Cook on a living, undrafted resident so the powered Nutrient Station can run.")
	_assert_equal(game.player_orders.keep_running_default_step().text, QUEUE_MARK % 6, "queue remains short during starvation")
	_dispose(game)


func _test_queue_air() -> void:
	var game := _queued_comfort()
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind == AR:
			_assert_true(game.deconstruct_building(building.building_id), "remove air recycling")
	game.food_system.salvage = 0
	_regrid(game)
	game.oxygen_system.oxygen = 51.0
	_assert_true(game.player_orders.air_early_warning(), "air warning active")
	_expect_next(game, "Next: YOU place Air Recycler · THEY craft it", "air",
		"Oxygen reaches LOW within a minute. Place an Air Recycler (3 power); Craft auto-builds the blueprint.",
		" · BUILD AIR IN 1:29")
	var spare := game.power_grid.supply - game.power_grid.demand
	for index in spare:
		_add(game, VaultBuilding.Kind.LAMP)
	_regrid(game)
	_expect_next(game, "Next: YOU place a Charge Node · THEY power the Air Recycler", "generator",
		"Oxygen reaches LOW within a minute. Place an Air Recycler (3 power), after a Charge Node for power; Craft auto-builds the blueprint.")
	_assert_equal(game.player_orders.keep_running_default_step().text, QUEUE_MARK % 6, "power outranks queue funding")
	_dispose(game)


func _test_queue_milestones() -> void:
	var game := _annex_open()
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, _cell(game)), "unpaid bunk after Annex opens")
	game.milestone_claimed_ids.assign(["comforts", "fed", "steady"])
	game.keep_running_seconds = 9.0 * DayCycle.SECONDS_PER_DAY
	game.player_orders.clear_survival_tips()
	game._refresh_milestone_status()
	_expect_next(game, DAY_20, "select")
	_assert_true(game.begin_deep_wing(), "begin the Deep Wing")
	_expect_next(game, QUEUE_MARK % 2, "dig", "Queued builds are 8 salvage short. Dig rock and haul the rubble. The Deep Wing takes salvage once all builds finish and stock exceeds 24.")
	for building: VaultBuilding in game.buildings:
		if building.kind == AR:
			building.manually_disabled = true
	_regrid(game)
	game.deep_wing_meals = game.deep_wing_meals_quota()
	game.deep_wing_salvage = game.deep_wing_salvage_quota()
	_assert_true(game.deep_wing_waiting_for_air(), "recruit needs air")
	_expect_next(game, "Next: YOU place an Air Recycler · THEY open the Deep Wing", "air",
		"One more resident would use all the air the powered Air Recyclers make. Place and power another Air Recycler.")
	_zone_floor(game)
	_assert_true(game.deep_wing_waiting_for_room(), "paid Deep Wing needs room")
	_expect_next(game, "Next: YOU free 4 floor cells · THEY open the Deep Wing", "dig",
		"The Deep Wing needs 4 floor cells more without a fixture or stockpile zone. Dig rock [E] or clear a zone.")
	_dispose(game)


func _test_queue_expansion() -> void:
	var game := _calm_fallback()
	game.food_system.salvage = 0
	var cell := _cell(game)
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, cell), "unpaid bunk in FULL mode")
	_expect_next(game, FIRST, "reclaim")
	_add(game, VaultBuilding.Kind.GENERATOR)
	for slot in 4:
		_reclaimer(game)
	_regrid(game)
	_expect_next(game, "Next: YOU begin the Deep Wing · THEY fund it", "select")
	_assert_true(game.begin_deep_wing(), "start funding the Deep Wing")
	_expect_next(game, "Next: YOU keep the vault running · THEY fund the Deep Wing", "select")
	game.deep_wing_active = false
	game.deep_wing_stage = game.deep_wing_stages()
	_signable(game)
	_expect_next(game, "Next: YOU leave Haul + Craft on · THEY finish builds for Contract 1", "select")
	game.set_tool("cancel")
	_assert_true(game.issue_order(cell), "remove the contract blocker")
	_expect_next(game, "Next: YOU sign Contract 1 · THEY run it", "select")
	_assert_true(game.sign_contract(), "sign contract")
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, cell), "queue another bunk during contract")
	game.food_system.salvage = 0
	_expect_next(game, "Next: YOU keep the vault running · THEY run Contract 1", "select")
	_dispose(game)


func _test_queue_pipeline() -> void:
	var game := _comfort_ready()
	# Use a spent reclamation schedule so no periodic delivery can pay for the plan.
	game.reclaim_paid = VaultGame.RECLAIM_DELIVERIES
	game.reclaim_elapsed = VaultGame.RECLAIM_INTERVAL * game.reclaim_paid
	await _layout()
	await _click(game, game.player_orders.comfort_button)
	_check_comfort(game, [REC, MED], 16, 6)
	_mark_rock(game, 18, 6)
	_expect_queue(game, 16, 0)
	game.user_paused = false
	var worked := {}
	var funded_during_build := false
	var contributed_early := false
	for tick in 1200:
		game.step_simulation(VaultGame.SIMULATION_TICK)
		for resident: VaultResident in game.residents:
			worked[resident.current_job_type] = true
		if game._blueprints_unbuilt():
			contributed_early = contributed_early or game.annex_salvage > 0
			if not funded_during_build and game.queued_build_commitment() <= game.food_system.salvage:
				funded_during_build = true
				_expect_next(game, FIRST, "reclaim")
		elif game.annex_salvage > 0 and game.job_system.get_uncredited_rubble() == 0 and game.map_grid.dig_marks.is_empty():
			break
	for job in [JobSystem.JobType.DIG, JobSystem.JobType.HAUL_RUBBLE, JobSystem.JobType.SUPPLY_BUILD, JobSystem.JobType.BUILD]:
		_assert_true(worked.has(job), "crew performed " + game.job_system.get_job_name(job))
	for x in range(18, 24):
		_assert_true(game.map_grid.is_walkable(Vector2i(x, 10)), "requested rock excavated")
	_assert_equal(game.job_system.get_uncredited_rubble(), 0, "all rubble hauled")
	_assert_true(funded_during_build, "funding advice retired before assembly finished")
	_assert_false(contributed_early, "salvage stayed out of the Annex until completion")
	_assert_equal(game.get_completed_building_count(REC), 1, "crew built Rec")
	_assert_equal(game.get_completed_building_count(MED), 1, "crew built Med")
	_assert_true(game.annex_salvage > 0, "Annex contributions resumed")
	_assert_equal(game.get_reclaimer_count(), 0, "guidance never placed a Reclaimer")
	_expect_next(game, FIRST, "reclaim")
	_dispose(game)


func _test_queue_refresh() -> void:
	var game := _queued_comfort()
	var orders := game.player_orders
	game.food_system.salvage = 8
	var before := game.create_snapshot().duplicate(true)
	for refresh in 100:
		_expect_queue(game, 8, 3)
	_assert_variants_equal(before, game.create_snapshot(), "refresh never places, digs or spends")
	_assert_true(game.save_game(false), "save the partial stock and unpaid queue privately")
	game.food_system.salvage = 16
	_expect_next(game, FIRST, "reclaim")
	_assert_true(game.load_game(), "LOAD the partially funded queue")
	_assert_equal(game.food_system.salvage, 8, "restored stock")
	_assert_equal(game.queued_build_commitment(), 16, "restored Rec and Med debt")
	_expect_queue(game, 8, 3)
	game.new_wing()
	game.begin_shift()
	_assert_true(game.player_orders == orders and not game.keep_running, "same HUD starts a fresh wing")
	_assert_equal(game.queued_build_commitment(), 0, "New Wing clears the old debt")
	_expect_next(game, "Next: YOU place 1 bunk · THEY craft from Craft", "bed",
		"Place BUNK blueprints on carved floor. Undrafted Craft priority finishes them.")
	_dispose(game)


func _test_queue_layout() -> void:
	var game := _comfort_ready(false, true)
	game.player_orders.comfort_button.pressed.emit()
	_check_comfort(game, [VaultBuilding.Kind.GENERATOR, REC, MED], 34, 12)
	await _check_rail(game.player_orders, "Charge + Rec + Med, 12 rock")
	# Exercise three digits with an actual mixed queue on the starting floor.
	for index in 15:
		_assert_true(game.place_blueprint(VaultBuilding.Kind.GENERATOR, _cell(game)), "queue additional power")
	_expect_queue(game, 304, 102)
	await _check_rail(game.player_orders, "mixed queue, 102 rock")
	_dispose(game)

	game = _queued_comfort()
	await _check_rail(game.player_orders, "Rec + Med, 6 rock")
	_mark_rock(game, 18, 6)
	_expect_queue(game, 16, 0)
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
