extends "res://tests/test_annex_queue_funding.gd"

# The Slice 49 chain supplies private saves, records, Best and preferences, a real
# seal win and Annex payoff, and literal Next expectations for the shared steps.
const PLACE_HELP := "The Deep Wing keeps 24 salvage. Build a Reclaimer for 20 salvage and supply 3 power. It earns 1 salvage every 8 s, even while away."
const FINISH := "Next: YOU leave Haul + Craft on · THEY finish the Reclaimer"
const FINISH_HELP := "Keep Haul + Craft above OFF so crew finish the Reclaimer. It needs 3 power to earn salvage."
const ENABLE := "Next: YOU enable a Reclaimer · THEY earn salvage"
const ENABLE_HELP := "Select a completed Reclaimer and click ENABLE. A powered Reclaimer earns salvage for the Deep Wing, even while away."
const DEEP_QUEUE_HELP := "Queued builds are %d salvage short. Dig rock and haul the rubble. The Deep Wing takes salvage once all builds finish and stock exceeds 24."
const CHARGE := "Next: YOU place a Charge Node · THEY power the Reclaimer"
const CHARGE_HELP := "The grid lacks available power for the Reclaimer. Place a Charge Node to add 7 power."
const FED := "Next: YOU keep 38+ meals · THEY share a feast"
const FIXED := ["comforts", "fed", "steady", "day20", "day30", "day45"]


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("three stages, five stocks, working machine and meals-only gates", _test_stage_matrix)
	_run_case("placement, exact cost and assembly", _test_recovery_build)
	_run_case("shared stock, delivery, cargo and mixed construction", _test_deep_queue)
	_run_case("marks, loose rubble and carried loads count once", _test_deep_rubble)
	_run_case("disabled, shed, queued power and restored generation", _test_deep_power)
	_run_case("milestone cards stay intact during recovery", _test_deep_milestones)
	_run_case("starvation, air and power take priority", _test_deep_survival)
	_run_case("Comfort, medical latch, air and room waits", _test_deep_waits)
	_run_case("Annex, FULL, before BEGIN, ended and after stage III", _test_recovery_boundaries)
	_run_case("crew dig, haul, build and fund the stage from Reclaimer income", _test_income_pipeline)
	_run_case("cancel, replace, remove, refresh, LOAD and New Wing", _test_recovery_lifecycle)
	await _run_frame_case("recovery geometry and ten-crew roster", _test_recovery_layout)
	_finish_suite("DEEP WING SALVAGE RECOVERY")


func _open_for_recovery() -> VaultGame:
	var game := _annex_open()
	game.map_grid.cancel_dig(game.map_grid.supply_cache_cell)
	_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	_assert_true(game.map_grid.dig_marks.is_empty() and game.job_system.get_uncredited_rubble() == 0, "empty digging queue")
	game.milestone_claimed_ids.assign(["comforts"])
	game._refresh_milestone_status()
	return game


func _recovering(stock := 0) -> VaultGame:
	var game := _open_for_recovery()
	game.food_system.salvage = stock
	_assert_true(game.begin_deep_wing(), "BEGIN with %d salvage" % stock)
	return game


func _expect_place(game: VaultGame) -> void:
	_expect_next(game, FIRST, "reclaim", PLACE_HELP)
	_assert_false(game.player_orders._displayed_next_step.has("action"), "BUILD tool only, no reclamation action")


func _expect_deep_queue(game: VaultGame, shortfall: int, rocks: int) -> void:
	if rocks > 0:
		_expect_next(game, QUEUE_MARK % rocks, "dig", DEEP_QUEUE_HELP % shortfall)
	else:
		_expect_next(game, QUEUE_HAUL, "select", DEEP_QUEUE_HELP % shortfall)


func _test_stage_matrix() -> void:
	for working: bool in [false, true]:
		var game := _open_for_recovery()
		if working:
			_reclaimer(game)
			_regrid(game)
		for stage in 3:
			_assert_equal(game.deep_wing_stage, stage, "previous stage paid out")
			_assert_true(game.begin_deep_wing(), "begin stage %d" % (stage + 1))
			_assert_equal(game.get_powered_building_count(RK), int(working), "working Reclaimer count")
			var quota: int = [240, 360, 540][stage]
			_assert_equal(game.deep_wing_salvage_quota(), quota, "stage quota")
			for stock: int in [0, 19, 20, 24, 25]:
				game.food_system.salvage = stock
				for paid: bool in [false, true]:
					game.deep_wing_salvage = quota if paid else quota - 1
					_assert_true(game.deep_wing_active and game.deep_wing_meals == 0, "meals still outstanding")
					if not paid and not working and stock <= 24:
						_expect_place(game)
					else:
						_expect_next(game, FED, "select")
			game.deep_wing_meals = game.deep_wing_meals_quota()
			game._reconcile_deep_wing()
			_calm(game)
		_assert_true(game.contracts_unlocked(), "stage III opened")
		_dispose(game)


func _test_recovery_build() -> void:
	for stock: int in [0, 19, 20, 24]:
		var game := _recovering(stock)
		_expect_place(game)
		game.set_tool("reclaim")
		var cell := _cell(game)
		_assert_true(game.issue_order(cell), "place at %d stock" % stock)
		var machine := game.get_building_at(cell)
		_assert_equal(game.food_system.salvage, stock, "no up-front charge")
		if stock < 20:
			_expect_funding(game, 20 - stock, 7 if stock == 0 else 1)
			game.food_system.salvage = 20
		_expect_next(game, FINISH, "select", FINISH_HELP)
		_assert_equal(machine.add_delivery(game.food_system.take_salvage(20)), 20, "delivered")
		_assert_false(machine.apply_build_work(1.0), "assembling")
		_expect_next(game, FINISH, "select", FINISH_HELP)
		_assert_true(machine.apply_build_work(8.0), "completed")
		_regrid(game)
		_assert_true(machine.powered, "working at low stock")
		_expect_next(game, FED, "select")
		_dispose(game)


func _test_deep_queue() -> void:
	var game := _recovering()
	var cell := _cell(game)
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, cell), "unpaid bunk")
	_expect_deep_queue(game, 8, 3)
	var bunk := game.get_building_at(cell)
	_assert_equal(bunk.add_delivery(3), 3, "partly delivered")
	_expect_deep_queue(game, 5, 2)
	var supply := game.job_system._find_matching_job(JobSystem.JobType.SUPPLY_BUILD, cell, bunk.building_id)
	supply.in_transit = 2
	_expect_deep_queue(game, 3, 1)
	game.food_system.salvage = 3
	_expect_place(game)
	_assert_true(game.place_blueprint(RK, _cell(game)), "add Reclaimer to partial bunk")
	game.food_system.salvage = 20
	_assert_equal(game.queued_build_commitment(), 23, "one stock covers both builds")
	_expect_deep_queue(game, 3, 1)
	game.food_system.salvage = 23
	_expect_next(game, FINISH, "select", FINISH_HELP)
	supply.in_transit = 0
	_expect_deep_queue(game, 2, 1)
	_assert_equal(bunk.add_delivery(5), 5, "supplied bunk still assembling")
	game.food_system.salvage = 19
	_expect_deep_queue(game, 1, 1)
	_assert_true(bunk.apply_build_work(8.0), "only Reclaimer debt remains")
	_expect_funding(game, 1, 1)
	_assert_true(game.place_blueprint(RK, _cell(game)), "second unfinished Reclaimer")
	_expect_funding(game, 21, 7)
	_dispose(game)


func _test_deep_rubble() -> void:
	var game := _recovering()
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, _cell(game)), "unpaid bunk")
	_mark_rock(game, 18, 1)
	_expect_deep_queue(game, 8, 2)
	var cell := Vector2i(18, 10)
	_assert_true(game.map_grid.apply_dig_work(cell, 8.0), "loose rubble")
	_expect_deep_queue(game, 8, 2)
	var job := game.job_system._find_matching_job(JobSystem.JobType.HAUL_RUBBLE, cell, -1)
	var carrier: VaultResident = game.residents[0]
	game.job_system._assign_job(carrier, job)
	carrier.carrying = 3
	carrier.carrying_kind = "salvage"
	carrier.job_phase = "deposit"
	_assert_equal(job.amount, 3, "same load remains on the job")
	_expect_deep_queue(game, 8, 2)
	_mark_rock(game, 19, 1)
	_expect_deep_queue(game, 8, 1)
	_mark_rock(game, 20, 1)
	_expect_deep_queue(game, 8, 0)
	for x in [19, 20]:
		_assert_true(game.map_grid.apply_dig_work(Vector2i(x, 10), 8.0), "dig remaining marks")
	_assert_equal(game.job_system.get_uncredited_rubble(), 9, "two loose and one carried")
	_expect_deep_queue(game, 8, 0)
	_dispose(game)


func _shed_machine(game: VaultGame, machine: VaultBuilding) -> void:
	_regrid(game)
	for index in range(game.power_grid.supply - game.power_grid.demand + 1):
		_add(game, VaultBuilding.Kind.LAMP)
	_regrid(game)
	_assert_true(game.power_grid.is_building_shed(machine.building_id), "Reclaimer shed first")
	_expect_next(game, CHARGE, "generator", CHARGE_HELP)


func _test_deep_power() -> void:
	var game := _recovering()
	var first := _reclaimer(game)
	_regrid(game)
	_assert_true(first.powered, "working Reclaimer")
	_expect_next(game, FED, "select")
	_assert_true(game.toggle_building_enabled(first.building_id), "disable")
	_expect_next(game, ENABLE, "select", ENABLE_HELP)
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, _cell(game)), "queue competes with ENABLE")
	_expect_next(game, ENABLE, "select", ENABLE_HELP)
	_assert_true(game.toggle_building_enabled(first.building_id), "enable")
	_expect_next(game, FED, "select")
	_assert_true(game.toggle_building_enabled(first.building_id), "disable again")
	var second := _reclaimer(game)
	_regrid(game)
	_expect_next(game, FED, "select")
	_assert_true(game.toggle_building_enabled(second.building_id), "all completed machines disabled")
	_expect_next(game, ENABLE, "select", ENABLE_HELP)
	_assert_true(game.toggle_building_enabled(second.building_id), "one enabled")
	_shed_machine(game, second)
	_assert_true(game.place_blueprint(VaultBuilding.Kind.GENERATOR, _cell(game)), "place Charge Node")
	_expect_next(game, "Next: YOU mark 6 rock [E] · THEY fund the Charge Node", "dig",
		"The Charge Node blueprint is 18 salvage short. Each dug rock tile yields 3 salvage once hauled.")
	game.food_system.salvage = 18
	_expect_next(game, "Next: YOU leave Haul + Craft on · THEY finish the Charge Node", "select",
		"Keep Haul + Craft above OFF so crew supply and finish the Charge Node blueprint.")
	_dispose(game)

	# Recalculation always powers or sheds an enabled consumer. Probe the gap
	# between construction and allocation explicitly, without a construction debt.
	game = _recovering()
	var machine := _place_first(game)
	machine.add_delivery(20)
	_assert_true(machine.apply_build_work(8.0), "complete before grid allocation")
	_assert_false(machine.powered or machine.manually_disabled or game.power_grid.is_building_shed(machine.building_id), "unallocated")
	_expect_next(game, FED, "select")
	print("Before grid allocation: ", game.player_orders.objective_label.text)
	_regrid(game)
	_assert_true(machine.powered, "grid allocates the completed consumer")
	_dispose(game)


func _check_milestone(game: VaultGame, claimed: int, id: String, goal: String, normal: String) -> void:
	game.milestone_claimed_ids.assign(FIXED.slice(0, claimed))
	game._refresh_milestone_status()
	_assert_equal(game.milestone_status().next_id, id, "active milestone")
	var orders := game.player_orders
	var header := "MILESTONES · %d/6" % claimed
	if id == "anniversary":
		header += " · ANNIV in 15d"
	for paid: bool in [true, false]:
		game.deep_wing_salvage = 240 if paid else 0
		if paid:
			_expect_next(game, normal, "select")
		else:
			_expect_place(game)
		_assert_true(orders.milestones_card.is_visible_in_tree(), "live milestone card")
		_assert_equal(orders.milestones_header.text, header, "same header")
		_assert_equal(orders.milestones_goal_label.text, goal, "same milestone text")
		_assert_equal(orders.annex_header.text, "DEEP WING I · meals 0/40 · salvage %d/240" % game.deep_wing_salvage, "stage card")


func _test_deep_milestones() -> void:
	var game := _recovering()
	_check_milestone(game, 1, "fed", "WELL FED · share a feast · +10 salvage", FED)
	_check_milestone(game, 2, "steady", "STEADY CREW · mood 70+ · 5/5 · +15 salvage", "Next: YOU lift crew mood to 70+ · +15 salvage")
	game.keep_running_seconds = 9.0 * DayCycle.SECONDS_PER_DAY
	_check_milestone(game, 3, "day20", "DAY 20 · hold to Day 20 · 3 days · +20 salvage", DAY_20)
	game.keep_running_seconds = 12.0 * DayCycle.SECONDS_PER_DAY
	_check_milestone(game, 4, "day30", "DAY 30 · hold to Day 30 · 10 days · +30 salvage", "Next: YOU hold the vault to Day 30 · +30 salvage")
	game.keep_running_seconds = 22.0 * DayCycle.SECONDS_PER_DAY
	_check_milestone(game, 5, "day45", "DAY 45 · hold to Day 45 · 15 days · +40 salvage", "Next: YOU hold the vault to Day 45 · +40 salvage")
	game.keep_running_seconds = 37.0 * DayCycle.SECONDS_PER_DAY
	_check_milestone(game, 6, "anniversary", "ANNIVERSARY · hold to Day 60 · 15 days · +25 salvage", "Next: YOU hold the vault to Day 60 · +25 salvage")
	for index in 2:
		game.residents[index].kill()
		_assert_true(game.resume_after_death(), "resume after losing crew")
	_check_milestone(game, 2, "steady", "STEADY CREW · 3/4 crew\nMood 70+ · +15 salvage", "Next: YOU keep the vault running · THEY fund the Deep Wing")
	_dispose(game)


func _test_deep_survival() -> void:
	var game := _recovering()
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
	_assert_equal(game.player_orders.keep_running_default_step().text, FIRST, "starvation overrides recovery")
	_dispose(game)

	game = _recovering()
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind == AR:
			_assert_true(game.deconstruct_building(building.building_id), "remove air recycling")
	game.food_system.salvage = 0
	_regrid(game)
	game.oxygen_system.oxygen = 51.0
	_assert_true(game.player_orders.air_early_warning(), "oxygen falling")
	_expect_next(game, "Next: YOU place Air Recycler · THEY craft it", "air",
		"Oxygen reaches LOW within a minute. Place an Air Recycler (3 power); Craft auto-builds the blueprint.",
		" · BUILD AIR IN 1:06")
	for index in range(game.power_grid.supply - game.power_grid.demand):
		_add(game, VaultBuilding.Kind.LAMP)
	_regrid(game)
	_expect_next(game, "Next: YOU place a Charge Node · THEY power the Air Recycler", "generator",
		"Oxygen reaches LOW within a minute. Place an Air Recycler (3 power), after a Charge Node for power; Craft auto-builds the blueprint.")
	_assert_equal(game.player_orders.keep_running_default_step().text, FIRST, "power overrides recovery")
	_dispose(game)

	game = _recovering()
	for building: VaultBuilding in game.buildings:
		if building.kind == AR:
			building.manually_disabled = true
	_regrid(game)
	game.oxygen_system.oxygen = 10.0
	_expect_next(game, "Next: Ari suffocating · YOU enable an Air Recycler · THEY recycle air", "select",
		"Select a completed Air Recycler and click ENABLE so it can recycle air.")
	_assert_true(game.player_orders._displayed_next_step.get("urgent", false), "urgent air rescue")
	_dispose(game)


func _test_deep_waits() -> void:
	var game := _recovering()
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind == MED:
			_assert_true(game.deconstruct_building(building.building_id), "remove Med Bed")
	_assert_true(game.comfort_pending(), "Comfort pending")
	_expect_next(game, COMFORT, "select")
	_assert_equal(game.player_orders.keep_running_default_step().text, COMFORT, "Comfort also leads inside the default selector")
	game.food_system.salvage = 0
	_assert_true(game.place_blueprint(MED, _cell(game)), "new Med Bed")
	var care := "Next: YOU leave Haul + Craft on · THEY finish the Med Bed"
	game.residents[0].needs.health = 65.0
	_expect_next(game, care, "select", "Keep Haul + Craft above OFF so crew supply and finish the Med Bed blueprint.")
	game.residents[0].needs.health = 100.0
	_expect_next(game, care, "select")
	game.keep_running_seconds += 11.0
	_expect_deep_queue(game, 8, 3)
	for building: VaultBuilding in game.buildings:
		if building.kind == AR:
			building.manually_disabled = true
	_regrid(game)
	game.deep_wing_meals = 40
	game.deep_wing_salvage = 240
	_assert_true(game.deep_wing_waiting_for_air(), "recruit needs air")
	_expect_next(game, "Next: YOU place an Air Recycler · THEY open the Deep Wing", "air",
		"One more resident would use all the air the powered Air Recyclers make. Place and power another Air Recycler.")
	_zone_floor(game)
	_assert_true(game.deep_wing_waiting_for_room(), "recruit needs room")
	_expect_next(game, "Next: YOU free 4 floor cells · THEY open the Deep Wing", "dig",
		"The Deep Wing needs 4 floor cells more without a fixture or stockpile zone. Dig rock [E] or clear a zone.")
	_dispose(game)


func _test_recovery_boundaries() -> void:
	var game := _annex_vault()
	_expect_next(game, FIRST, "reclaim")
	game.map_grid.cancel_dig(game.map_grid.supply_cache_cell)
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, _cell(game)), "Annex queue")
	_expect_queue(game, 8, 3)
	_dispose(game)
	game = _calm_fallback()
	game.food_system.salvage = 0
	_expect_next(game, FIRST, "reclaim")
	_assert_true(game.begin_deep_wing(), "stage in FULL mode")
	_expect_place(game)
	_dispose(game)
	game = _open_for_recovery()
	_assert_true(game.deep_wing_available(), "before BEGIN")
	_expect_next(game, FED, "select")
	_complete_deep_wing(game)
	game.food_system.salvage = 0
	_expect_next(game, FED, "select")
	_dispose(game)
	game = _recovering()
	game.ended = true
	_assert_equal(game.player_orders.keep_running_default_step(), {"text": FIRST, "tool": "reclaim"}, "ended vault retains FULL fallback")
	_dispose(game)


func _test_income_pipeline() -> void:
	var game := _open_for_recovery()
	# Exhaust finite reclamation and fixed rewards. Day 60 is well beyond this run.
	game.reclaim_paid = VaultGame.RECLAIM_DELIVERIES
	game.reclaim_elapsed = VaultGame.RECLAIM_INTERVAL * game.reclaim_paid
	game.milestone_claimed_ids.assign(FIXED)
	game._refresh_milestone_status()
	game.food_system.salvage = 19
	_assert_equal(game.get_reclaimer_count(), 0, "no machine before BEGIN")
	_assert_true(game.begin_deep_wing(), "begin with less than the blueprint cost")
	_expect_place(game)
	var cell := _cell(game)
	game.set_tool("reclaim")
	_assert_true(game.issue_order(cell), "place the suggested machine")
	var machine := game.get_building_at(cell)
	_expect_funding(game, 1, 1)
	_mark_rock(game, 18, 1)
	_expect_funding(game, 1, 0)

	var earnings := _reclaim_count_signal(game)
	var worked := {}
	var funded := false
	var running := false
	var above_floor := false
	var normal := "Next: YOU hold the vault to Day 60 · +25 salvage"
	game.user_paused = false
	for tick in 3000:
		game.step_simulation(VaultGame.SIMULATION_TICK)
		for resident: VaultResident in game.residents:
			worked[resident.current_job_type] = true
		if not funded and not machine.complete and game.queued_build_commitment() <= game.food_system.salvage:
			funded = true
			_expect_next(game, FINISH, "select", FINISH_HELP)
		if not running and machine.complete and machine.powered:
			running = true
			_assert_equal(game.food_system.salvage, 2, "19 stock + 3 hauled - 20 built")
			_expect_next(game, normal, "select")
		if game.food_system.salvage > 24:
			above_floor = true
		if game.deep_wing_salvage > 0:
			break
	for job in [JobSystem.JobType.DIG, JobSystem.JobType.HAUL_RUBBLE, JobSystem.JobType.SUPPLY_BUILD, JobSystem.JobType.BUILD]:
		_assert_true(worked.has(job), "crew performed " + game.job_system.get_job_name(job))
	_assert_true(funded and running, "funded, completed and powered")
	_assert_true(above_floor, "earned stock passed the reserve")
	_assert_equal(earnings[0], 23, "only the Reclaimer earned the remaining 23 salvage")
	_assert_equal(game.deep_wing_salvage, 1, "stage actually took salvage")
	_assert_equal(game.food_system.salvage, 24, "reserve retained")
	_assert_true(game.milestone_last_claim_text.is_empty(), "no milestone paid")
	# At 24 stock the dated fallback can afford a second machine again.
	_expect_next(game, SECOND, "reclaim")
	_dispose(game)


func _test_recovery_lifecycle() -> void:
	var game := _recovering()
	var orders := game.player_orders
	var before := game.create_snapshot().duplicate(true)
	for refresh in 100:
		_expect_place(game)
	_assert_variants_equal(before, game.create_snapshot(), "refresh did not place or spend")
	var cell := _place_first(game).cell
	_expect_funding(game, 20, 7)
	game.set_tool("cancel")
	_assert_true(game.issue_order(cell), "cancel Reclaimer")
	_expect_place(game)
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, cell), "replace with bunk")
	before = game.create_snapshot().duplicate(true)
	for refresh in 100:
		_expect_deep_queue(game, 8, 3)
	_assert_variants_equal(before, game.create_snapshot(), "refresh did not dig or change construction")
	_assert_true(game.save_game(false), "save stalled queue")
	game.food_system.salvage = 25
	_expect_next(game, FED, "select")
	_assert_true(game.load_game(), "LOAD back into recovery")
	_expect_deep_queue(game, 8, 3)
	game.set_tool("cancel")
	_assert_true(game.issue_order(cell), "remove loaded bunk")
	_expect_place(game)
	var machine := _reclaimer(game)
	_regrid(game)
	_expect_next(game, FED, "select")
	_assert_true(game.save_game(false), "save working machine")
	_assert_true(game.deconstruct_building(machine.building_id), "remove working machine")
	_expect_place(game)
	_assert_true(game.load_game(), "LOAD out of recovery")
	_expect_next(game, FED, "select")
	_assert_equal(game.get_powered_building_count(RK), 1, "powered after LOAD")
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			_assert_true(game.toggle_building_enabled(building.building_id), "disable restored machine")
	before = game.create_snapshot().duplicate(true)
	_expect_next(game, ENABLE, "select", ENABLE_HELP)
	_assert_variants_equal(before, game.create_snapshot(), "refresh did not enable the machine")
	game.new_wing()
	game.begin_shift()
	_assert_true(game.player_orders == orders and not game.keep_running, "same HUD after LOAD and New Wing")
	_expect_next(game, "Next: YOU place 1 bunk · THEY craft from Craft", "bed",
		"Place BUNK blueprints on carved floor. Undrafted Craft priority finishes them.")
	_dispose(game)


func _test_recovery_layout() -> void:
	var game := _recovering()
	_expect_place(game)
	await _check_rail(game.player_orders, "place")
	var machine := _place_first(game)
	game.food_system.salvage = 19
	_expect_funding(game, 1, 1)
	await _check_rail(game.player_orders, "fund")
	game.food_system.salvage = 20
	_expect_next(game, FINISH, "select", FINISH_HELP)
	await _check_rail(game.player_orders, "finish")
	machine.add_delivery(game.food_system.take_salvage(20))
	_assert_true(machine.apply_build_work(8.0), "complete machine")
	_regrid(game)
	_assert_true(game.toggle_building_enabled(machine.building_id), "disable machine")
	_expect_next(game, ENABLE, "select", ENABLE_HELP)
	await _check_rail(game.player_orders, "enable")
	_assert_true(game.toggle_building_enabled(machine.building_id), "enable machine")
	_shed_machine(game, machine)
	await _check_rail(game.player_orders, "shed")
	_dispose(game)

	game = _recovering()
	for index in 17:
		_assert_true(game.place_blueprint(VaultBuilding.Kind.GENERATOR, _cell(game)), "queue power")
	_expect_deep_queue(game, 306, 102)
	await _check_rail(game.player_orders, "306 short, 102 rock")
	game.job_system.queue_rubble(Vector2i(18, 11), 306)
	_expect_deep_queue(game, 306, 0)
	await _check_rail(game.player_orders, "Dig + Haul")
	_dispose(game)

	game = _recovering()
	# Expand the chamber without creating rubble that would reduce the rock count.
	for y in range(8, 24):
		for x in range(4, 46):
			if game.map_grid.is_diggable(Vector2i(x, y)):
				game.map_grid.cells[y * MapGrid.WIDTH + x] = MapGrid.Tile.FLOOR
	game.map_grid.topology_revision += 1
	var cells := game._annex_free_cells(556)
	_assert_equal(cells.size(), 556, "room for 556 Charge Nodes")
	for cell: Vector2i in cells:
		_assert_true(game.place_blueprint(VaultBuilding.Kind.GENERATOR, cell), "queue Charge Node at %s" % cell)
	var shortfall := game.queued_build_commitment() - game.food_system.salvage
	var rocks := ceili(float(shortfall - game.job_system.get_uncredited_rubble()) / PlayerOrders.DIG_SALVAGE_YIELD)
	_assert_equal(shortfall, 10008, "556 Charge Nodes salvage shortfall")
	_assert_equal(rocks, 3336, "four-digit rock count")
	for remaining: int in [rocks, 0]:
		if remaining == 0:
			game.job_system.queue_rubble(Vector2i(18, 11), shortfall)
		_expect_deep_queue(game, shortfall, remaining)
		var action := "%d rock" % remaining if remaining > 0 else "Dig + Haul"
		var queue_context := "%d short, %s" % [shortfall, action]
		await _check_rail(game.player_orders, queue_context)
		print("GEOMETRY %s Next lines=%d help length=%d" % [queue_context,
			game.player_orders.objective_label.get_line_count(),
			str(game.player_orders._displayed_next_step.get("help", "")).length()])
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
