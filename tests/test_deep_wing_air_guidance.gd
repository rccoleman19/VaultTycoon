extends "res://tests/test_deep_wing_salvage_recovery.gd"

# The inherited fixtures isolate saves, checkpoints, records, Best and preferences.
const AIR_PLACE := "Next: YOU place an Air Recycler · THEY open the Deep Wing"
const AIR_PLACE_HELP := "One more resident would use all the air the powered Air Recyclers make. Place and power another Air Recycler."
const AIR_ENABLE := "Next: YOU enable an Air Recycler · THEY open the Deep Wing"
const AIR_ENABLE_HELP := "Select a disabled Air Recycler and click ENABLE. The recruit needs spare air from powered Recyclers."
const AIR_MARK := "Next: YOU mark %d rock [E] · THEY fund the Air Recycler"
const AIR_HAUL := "Next: YOU leave Dig + Haul on · THEY fund the Air Recycler"
const AIR_SHORT := "The Air Recycler blueprint is %d salvage short. Each dug rock tile yields 3 salvage once hauled."
const AIR_FINISH := "Next: YOU leave Haul + Craft on · THEY finish the Air Recycler"
const AIR_FINISH_HELP := "Keep Haul + Craft above OFF so crew supply and finish the Air Recycler blueprint."
const AIR_CHARGE := "Next: YOU place a Charge Node · THEY power the Air Recycler"
const AIR_CHARGE_HELP := "The grid lacks available power for the Air Recycler. Place a Charge Node to add 7 power."


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("maximum crew at each stage and genuine shortage", _test_air_stages)
	_run_case("real placement, digging, hauling, assembly and one recruit", _test_air_build)
	_run_case("partial delivery, in transit, marked, loose and carried", _test_air_supply)
	_run_case("all disabled and powered plus disabled", _test_air_disabled)
	_run_case("between completion and grid allocation", _test_air_allocation)
	_run_case("critical load shed and Charge Node completion", _test_air_shed)
	_run_case("mixed Recycler priorities in both orders", _test_air_mixed)
	_run_case("survival before salvage recovery", _test_deep_survival)
	_run_case("Comfort, care latch, salvage and room", _test_deep_waits)
	_run_case("air before milestones and unpaid Reclaimer", _test_air_priority_order)
	_run_case("four floor cells, cancel, replace and deconstruct", _test_air_floor)
	_run_case("pause, stable refresh, LOAD both ways and New Wing", _test_air_lifecycle)
	_run_case("LOAD across the air wait boundary in both directions", _test_air_load)
	_run_case("loss clears the air step", _test_air_loss)
	await _run_frame_case("Welcome Back still names powered air", _test_air_welcome)
	await _run_frame_case("all air steps and four-digit rock counts", _test_air_layout)
	await _run_frame_case("ten crew with and without Also", _test_air_roster)
	_finish_suite("DEEP WING AIR GUIDANCE")


# 03 + Volunteer starts the Annex payoff with the largest possible crew.
func _paid_stage(stage := 2) -> VaultGame:
	var game := _wing_open(3, VaultGame.PERK_VOLUNTEER)
	game.map_grid.cancel_dig(game.map_grid.supply_cache_cell)
	game.milestone_claimed_ids.assign(["comforts"])
	for index in range(stage + 1):
		_assert_true(game.begin_deep_wing(), "begin stage %d" % (index + 1))
		game.deep_wing_meals = game.deep_wing_meals_quota()
		game.deep_wing_salvage = game.deep_wing_salvage_quota()
		if index < stage:
			game._reconcile_deep_wing()
	_calm(game)
	_regrid(game)
	game._refresh_milestone_status()
	_assert_equal([game.deep_wing_stage, game.get_alive_count(), _count_kind(game, AR), game.get_powered_building_count(AR)],
		[stage, 7 + stage, 1, 1], "one powered Recycler and no spare")
	return game


func _expect_air(game: VaultGame, text: String, tool: String, help: String) -> void:
	_assert_true(game.deep_wing_waiting_for_air(), "paid, floor free and short of air")
	_expect_next(game, text, tool, help)
	var numeral: String = ["I", "II", "III"][game.deep_wing_stage]
	_assert_equal(game.player_orders.annex_header.text, "DEEP WING %s READY · add an Air Recycler" % numeral, "air card")
	_assert_true(game.player_orders.annex_header.is_visible_in_tree(), "air card visible")


func _expect_air_funding(game: VaultGame, shortfall: int, rocks: int) -> void:
	if rocks > 0:
		_expect_air(game, AIR_MARK % rocks, "dig", AIR_SHORT % shortfall)
	else:
		_expect_air(game, AIR_HAUL, "select", AIR_SHORT % shortfall)


func _order_fixture(game: VaultGame, tool: String) -> VaultBuilding:
	var cell := _cell(game)
	game.set_tool(tool)
	_assert_true(game.issue_order(cell), "issue " + tool)
	return game.get_building_at(cell)


func _test_air_stages() -> void:
	for stage in 3:
		var game := _paid_stage(stage)
		_assert_equal(game.deep_wing_waiting_for_air(), stage == 2, "only the tenth resident exhausts one Recycler")
		if stage < 2:
			for building: VaultBuilding in game.buildings.duplicate():
				if building.kind == AR:
					_assert_true(game.deconstruct_building(building.building_id), "remove sole Recycler")
			_assert_equal(_count_kind(game, AR), 0, "no Recycler left")
		game._advance_deep_wing(0.1)
		_expect_air(game, AIR_PLACE, "air", AIR_PLACE_HELP)
		_assert_equal(game.residents.size(), 7 + stage, "air wait holds the recruit")
		_dispose(game)


func _expect_opened(game: VaultGame) -> void:
	_assert_equal([game.residents.size(), game.deep_wing_stage, game.deep_wing_active], [10, 3, false], "stage III opened once")
	_assert_equal(game.get_resident_by_id(10).resident_name, "Jory", "tenth resident")
	_assert_false(game.deep_wing_waiting_for_air(), "air wait retired")
	_assert_equal(game.player_orders.annex_header.text, "CONTRACTS OPEN · 10 crew", "card advanced")


func _test_air_build() -> void:
	var game := _paid_stage()
	_expect_air(game, AIR_PLACE, "air", AIR_PLACE_HELP)
	var recycler := _order_fixture(game, "air")
	_assert_true(recycler.kind == AR and not recycler.complete, "real Recycler blueprint")
	_expect_air_funding(game, 14, 5)
	print("STOCK 0 ", game.player_orders.objective_label.text)
	game.food_system.salvage = 13
	_expect_air_funding(game, 1, 1)
	print("STOCK 13 ", game.player_orders.objective_label.text)
	game.food_system.salvage = 14
	_expect_air(game, AIR_FINISH, "select", AIR_FINISH_HELP)
	game.food_system.salvage = 13
	_mark_rock(game, 18, 1)
	_expect_air_funding(game, 1, 0)
	game.user_paused = false
	var worked := {}
	var funded := false
	for tick in 600:
		game.step_simulation(VaultGame.SIMULATION_TICK)
		for resident: VaultResident in game.residents:
			worked[resident.current_job_type] = true
		if recycler.complete:
			break
		if not funded and game.queued_build_commitment() <= game.food_system.salvage:
			funded = true
			_expect_air(game, AIR_FINISH, "select", AIR_FINISH_HELP)
	for job in [JobSystem.JobType.DIG, JobSystem.JobType.HAUL_RUBBLE, JobSystem.JobType.SUPPLY_BUILD, JobSystem.JobType.BUILD]:
		_assert_true(worked.has(job), "crew performed " + game.job_system.get_job_name(job))
	_assert_true(funded and recycler.complete and recycler.powered, "powered on the completion tick")
	_expect_next(game, FED, "select")
	_expect_opened(game)
	game.step_simulation(1.0)
	_expect_next(game, FED, "select")
	_expect_opened(game)
	_dispose(game)


func _test_air_supply() -> void:
	var game := _paid_stage()
	var recycler := _order_fixture(game, "air")
	_assert_equal(recycler.add_delivery(4), 4, "partial delivery")
	_expect_air_funding(game, 10, 4)
	var supply := game.job_system._find_matching_job(JobSystem.JobType.SUPPLY_BUILD, recycler.cell, recycler.building_id)
	supply.in_transit = 3
	_expect_air_funding(game, 7, 3)
	game.food_system.salvage = 7
	_expect_air(game, AIR_FINISH, "select", AIR_FINISH_HELP)
	game.food_system.salvage = 0
	_mark_rock(game, 18, 1)
	_expect_air_funding(game, 7, 2)
	var cell := Vector2i(18, 10)
	_assert_true(game.map_grid.apply_dig_work(cell, 8.0), "loose rubble replaces mark")
	_expect_air_funding(game, 7, 2)
	var job := game.job_system._find_matching_job(JobSystem.JobType.HAUL_RUBBLE, cell, -1)
	var carrier: VaultResident = game.residents[0]
	game.job_system._assign_job(carrier, job)
	carrier.carrying = 3
	carrier.carrying_kind = "salvage"
	carrier.job_phase = "deposit"
	_assert_equal(job.amount, 3, "same load on job and carrier")
	_expect_air_funding(game, 7, 2)
	_mark_rock(game, 19, 1)
	_expect_air_funding(game, 7, 1)
	_mark_rock(game, 20, 1)
	_expect_air_funding(game, 7, 0)
	_dispose(game)


func _test_air_disabled() -> void:
	var game := _paid_stage()
	var second := _add(game, AR)
	_regrid(game)
	for building: VaultBuilding in game.buildings:
		if building.kind == AR:
			_assert_true(game.toggle_building_enabled(building.building_id), "disable Recycler")
	_assert_equal(game.get_powered_building_count(AR), 0, "both disabled")
	_expect_air(game, AIR_ENABLE, "select", AIR_ENABLE_HELP)
	_assert_true(game.toggle_building_enabled(second.building_id), "restore one")
	_assert_equal(game.get_powered_building_count(AR), 1, "one powered")
	_expect_air(game, AIR_ENABLE, "select", AIR_ENABLE_HELP)
	for building: VaultBuilding in game.buildings:
		if building.kind == AR and building.manually_disabled:
			_assert_true(game.toggle_building_enabled(building.building_id), "restore disabled Recycler")
	_assert_false(game.deep_wing_waiting_for_air(), "toggle reallocated power immediately")
	_expect_next(game, FED, "select")
	_assert_equal(game.residents.size(), 9, "HUD did not admit Jory")
	game._advance_deep_wing(0.1)
	_expect_next(game, FED, "select")
	_expect_opened(game)
	_dispose(game)


func _test_air_allocation() -> void:
	var game := _paid_stage()
	var recycler := _order_fixture(game, "air")
	recycler.add_delivery(14)
	_assert_false(recycler.apply_build_work(1.0), "still assembling")
	_expect_air(game, AIR_FINISH, "select", AIR_FINISH_HELP)
	_assert_true(recycler.apply_build_work(8.0), "complete between jobs and grid recalculation")
	_assert_false(recycler.powered or recycler.manually_disabled or game.power_grid.is_building_shed(recycler.building_id), "awaiting allocation")
	_expect_air(game, AIR_PLACE, "air", AIR_PLACE_HELP)
	print("BEFORE ALLOCATION ", game.player_orders.objective_label.text)
	_regrid(game)
	_assert_true(recycler.powered, "allocated immediately on recalculation")
	_expect_next(game, FED, "select")
	_assert_equal(game.residents.size(), 9, "refresh leaves the recruit to simulation")
	_dispose(game)


# The emergency core supplies 2. Even a critical Mk I needs 3.
func _core_only(game: VaultGame) -> void:
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind == VaultBuilding.Kind.GENERATOR and not building.is_emergency_core:
			_assert_true(game.deconstruct_building(building.building_id), "remove Charge Node")
	game.food_system.salvage = 0
	_regrid(game)
	_assert_equal(game.power_grid.supply, 2, "only emergency power remains")


func _expect_shed(game: VaultGame, recycler: VaultBuilding) -> void:
	_assert_true(recycler.complete and not recycler.manually_disabled and not recycler.powered, "enabled, unpowered Recycler")
	_assert_true(game.power_grid.is_building_shed(recycler.building_id), "Recycler itself shed")
	_expect_air(game, AIR_CHARGE, "generator", AIR_CHARGE_HELP)


func _expect_charge_funding(game: VaultGame) -> void:
	_expect_air(game, "Next: YOU mark 6 rock [E] · THEY fund the Charge Node", "dig",
		"The Charge Node blueprint is 18 salvage short. Each dug rock tile yields 3 salvage once hauled.")


func _expect_charge_assembly(game: VaultGame) -> void:
	_expect_air(game, "Next: YOU leave Haul + Craft on · THEY finish the Charge Node", "select",
		"Keep Haul + Craft above OFF so crew supply and finish the Charge Node blueprint.")


func _test_air_shed() -> void:
	var game := _paid_stage()
	_core_only(game)
	var first: VaultBuilding = game.power_grid.shed_consumers[0]
	_assert_equal(first.kind, AR, "critical Recycler first in allocation order")
	_expect_shed(game, first)
	var node := _order_fixture(game, "generator")
	_expect_charge_funding(game)
	game.food_system.salvage = 18
	_expect_charge_assembly(game)
	# Even after a +7 Node, 9 power serves only three of four critical Recyclers.
	_add(game, AR)
	_add(game, AR)
	var fourth := _add(game, AR)
	_regrid(game)
	_assert_true(game.power_grid.is_building_shed(fourth.building_id), "fourth shed before completion")
	_expect_charge_assembly(game)
	node.add_delivery(game.food_system.take_salvage(18))
	_assert_true(node.apply_build_work(8.0), "finish Charge Node")
	_regrid(game)
	_assert_true(first.powered and game.power_grid.is_building_shed(fourth.building_id), "first restored, fourth still shed")
	_assert_equal(game.get_powered_building_count(AR), 3, "three powered")
	_assert_false(game.deep_wing_waiting_for_air(), "enough air even with one still shed")
	_expect_next(game, FED, "select")
	print("CHARGE COMPLETE powered=3 fourth shed=true ", game.player_orders.objective_label.text)
	game._advance_deep_wing(0.1)
	# Jory's kit adds another Node. A kitchen comes online while the trays remain shed.
	_expect_next(game, "Next: YOU place a Charge Node · THEY power the Grow Tray", "generator",
		"The grid lacks available power for the Grow Tray. Place a Charge Node to add 7 power.")
	_expect_opened(game)
	_dispose(game)


func _test_air_mixed() -> void:
	var game := _paid_stage()
	# Mk II can run on emergency power alone, leaving the next Mk I shed.
	for building: VaultBuilding in game.buildings:
		if building.kind == AR:
			building.upgrade_tier = 2
	var disabled := _add(game, AR)
	_assert_true(game.toggle_building_enabled(disabled.building_id), "disable second")
	var shed := _add(game, AR)
	_core_only(game)
	var blueprint := _order_fixture(game, "air")
	_assert_true(disabled.manually_disabled and not blueprint.complete, "disabled and unfinished coexist")
	_assert_equal(game.get_powered_building_count(AR), 1, "only Mk II powered")
	for order in 2:
		_expect_shed(game, shed)
		game.buildings.reverse()
	_assert_true(game.deconstruct_building(shed.building_id), "remove shed candidate")
	for order in 2:
		_expect_air(game, AIR_ENABLE, "select", AIR_ENABLE_HELP)
		game.buildings.reverse()
	_assert_true(game.deconstruct_building(disabled.building_id), "remove disabled candidate")
	for order in 2:
		game.food_system.salvage = 0
		_expect_air_funding(game, 14, 5)
		game.food_system.salvage = 14
		_expect_air(game, AIR_FINISH, "select", AIR_FINISH_HELP)
		game.buildings.reverse()
	_dispose(game)


func _test_air_priority_order() -> void:
	var game := _recovering()
	_expect_place(game)
	_place_first(game)
	_expect_funding(game, 20, 7)
	game.deep_wing_salvage = 240
	_expect_next(game, FED, "select")
	for building: VaultBuilding in game.buildings:
		if building.kind == AR:
			_assert_true(game.toggle_building_enabled(building.building_id), "disable air")
	game.deep_wing_meals = 40
	_assert_equal(game.milestone_status().next_id, "fed", "milestone still outstanding")
	_expect_air(game, AIR_ENABLE, "select", AIR_ENABLE_HELP)
	game.oxygen_system.oxygen = 10.0
	_expect_next(game, "Next: Ari suffocating · YOU enable an Air Recycler · THEY recycle air", "select",
		"Select a completed Air Recycler and click ENABLE so it can recycle air.")
	_assert_true(game.deep_wing_waiting_for_air(), "urgent air outranks the paid stage")
	_dispose(game)


func _test_air_floor() -> void:
	var game := _paid_stage()
	var free := game._annex_free_cells(999)
	for cell: Vector2i in free.slice(4):
		game.map_grid.paint_stockpile(cell)
	_assert_equal(game._annex_free_cells(999).size(), 4, "exactly four free")
	_expect_air(game, AIR_PLACE, "air", AIR_PLACE_HELP)
	var cell := _order_fixture(game, "air").cell
	_assert_true(game.deep_wing_waiting_for_room() and not game.deep_wing_waiting_for_air(), "room wins")
	_expect_next(game, "Next: YOU free 1 floor cell · THEY open the Deep Wing", "dig",
		"The Deep Wing needs 1 floor cell more without a fixture or stockpile zone. Dig rock [E] or clear a zone.")
	_assert_true(game.map_grid.clear_stockpile(free[4]), "free fourth cell")
	_expect_air_funding(game, 14, 5)
	game.set_tool("cancel")
	_assert_true(game.issue_order(cell), "cancel blueprint")
	_expect_air(game, AIR_PLACE, "air", AIR_PLACE_HELP)
	game.set_tool("air")
	_assert_true(game.issue_order(cell), "replace on same cell")
	_expect_air_funding(game, 14, 5)
	var recycler := game.get_building_at(cell)
	recycler.add_delivery(14)
	_assert_true(recycler.apply_build_work(8.0), "finish replacement")
	_regrid(game)
	_expect_next(game, FED, "select")
	_assert_true(game.deconstruct_building(recycler.building_id), "remove completed replacement")
	_expect_air(game, AIR_PLACE, "air", AIR_PLACE_HELP)
	_dispose(game)


func _test_air_lifecycle() -> void:
	var game := _paid_stage()
	var orders := game.player_orders
	_assert_true(game.save_game(false), "save without blueprint")
	var cell := _order_fixture(game, "air").cell
	game.toggle_pause()
	_assert_false(game.user_paused, "resume")
	_expect_air_funding(game, 14, 5)
	game.toggle_pause()
	_assert_true(game.user_paused, "pause")
	var before := game.create_snapshot().duplicate(true)
	for refresh in 100:
		_expect_air_funding(game, 14, 5)
	_assert_variants_equal(before, game.create_snapshot(), "refresh leaves stock, meals, buildings, residents and stage untouched")
	_assert_true(game.load_game(), "LOAD out of blueprint funding")
	_assert_true(game.player_orders == orders, "same HUD after LOAD")
	_expect_air(game, AIR_PLACE, "air", AIR_PLACE_HELP)
	game.set_tool("air")
	_assert_true(game.issue_order(cell), "place again")
	_assert_true(game.save_game(false), "save blueprint")
	game.set_tool("cancel")
	_assert_true(game.issue_order(cell), "cancel before LOAD")
	_expect_air(game, AIR_PLACE, "air", AIR_PLACE_HELP)
	_assert_true(game.load_game(), "LOAD into blueprint funding")
	_assert_true(game.player_orders == orders, "HUD reused again")
	_expect_air_funding(game, 14, 5)
	game.new_wing()
	game.begin_shift()
	_assert_true(game.player_orders == orders and not game.keep_running, "same HUD after New Wing")
	_expect_next(game, "Next: food runway short · YOU place a Nutrient Station · THEY cook", "kitchen",
		"Place and power a Nutrient Station so Cook can turn raw food into meals.")
	_dispose(game)


func _test_air_load() -> void:
	var game := _paid_stage()
	var orders := game.player_orders
	var second := _add(game, AR)
	_regrid(game)
	_assert_true(game.toggle_building_enabled(second.building_id), "disable before saving")
	_expect_air(game, AIR_ENABLE, "select", AIR_ENABLE_HELP)
	_assert_true(game.save_game(false), "save air wait")
	_assert_true(game.toggle_building_enabled(second.building_id), "restore power")
	game._advance_deep_wing(0.1)
	_expect_next(game, FED, "select")
	_expect_opened(game)
	_assert_true(game.load_game(), "LOAD from contracts into air wait")
	_assert_true(game.player_orders == orders and game.residents.size() == 9, "same HUD, recruit absent")
	_expect_air(game, AIR_ENABLE, "select", AIR_ENABLE_HELP)
	game.deep_wing_meals -= 1
	_assert_true(game.save_game(false), "save before last meal")
	game._advance_deep_wing(2.0)
	_expect_air(game, AIR_ENABLE, "select", AIR_ENABLE_HELP)
	_assert_true(game.load_game(), "LOAD from air wait into funding")
	_assert_true(game.player_orders == orders and not game.deep_wing_waiting_for_air(), "same HUD, wait cleared")
	_expect_next(game, FED, "select")
	_dispose(game)


func _test_air_loss() -> void:
	var game := _paid_stage()
	_order_fixture(game, "air")
	_expect_air_funding(game, 14, 5)
	for resident: VaultResident in game.residents:
		resident.kill()
	_assert_true(game.ended and game.outcome == "loss", "loss")
	_assert_equal(_next(game), "WING LOST // no residents remain", "outcome replaces Next")
	_assert_equal(game.player_orders._displayed_next_step, {}, "no stale text, help or tool")
	_dispose(game)


func _test_air_welcome() -> void:
	var game := _paid_stage()
	game.run_away_catchup(20)
	await _layout()
	var label := game.player_orders.away_deep_label
	_assert_true(game.deep_wing_waiting_for_air() and label.is_visible_in_tree(), "Welcome Back air wait")
	_assert_equal(label.text, "Deep Wing III ready · Power another Air Recycler for Jory", "Welcome Back wording")
	_dispose(game)


func _air_geometry(game: VaultGame, context: String) -> void:
	var orders := game.player_orders
	await _check_rail(orders, context)
	print("GEOMETRY %s Next lines=%d help length=%d" % [context, orders.objective_label.get_line_count(),
		str(orders._displayed_next_step.help).length()])


func _test_air_layout() -> void:
	var game := _paid_stage()
	_expect_air(game, AIR_PLACE, "air", AIR_PLACE_HELP)
	await _air_geometry(game, "place Recycler")
	var recycler := _order_fixture(game, "air")
	_expect_air_funding(game, 14, 5)
	await _air_geometry(game, "mark rock")
	_mark_rock(game, 18, 5)
	_expect_air_funding(game, 14, 0)
	await _air_geometry(game, "Dig + Haul")
	game.food_system.salvage = 14
	_expect_air(game, AIR_FINISH, "select", AIR_FINISH_HELP)
	await _air_geometry(game, "finish Recycler")
	recycler.add_delivery(game.food_system.take_salvage(14))
	_assert_true(recycler.apply_build_work(8.0), "complete Recycler")
	_assert_true(game.toggle_building_enabled(recycler.building_id), "disable completed Recycler")
	_expect_air(game, AIR_ENABLE, "select", AIR_ENABLE_HELP)
	await _air_geometry(game, "enable Recycler")
	_dispose(game)

	game = _paid_stage()
	_core_only(game)
	_expect_shed(game, game.power_grid.shed_consumers[0])
	await _air_geometry(game, "place Charge Node")
	_order_fixture(game, "generator")
	_expect_charge_funding(game)
	await _air_geometry(game, "fund Charge Node")
	game.food_system.salvage = 18
	_expect_charge_assembly(game)
	await _air_geometry(game, "finish Charge Node")
	_dispose(game)

	game = _paid_stage()
	# Carve without creating rubble. Only Recycler debt counts toward this step.
	for y in range(8, 27):
		for x in range(4, 46):
			if game.map_grid.is_diggable(Vector2i(x, y)):
				game.map_grid.cells[y * MapGrid.WIDTH + x] = MapGrid.Tile.FLOOR
	game.map_grid.topology_revision += 1
	var cells := game._annex_free_cells(715)
	_assert_equal(cells.size(), 715, "room for 715 Recyclers")
	for cell: Vector2i in cells:
		_assert_true(game.place_blueprint(AR, cell), "queue Recycler at %s" % cell)
	var shortfall := game.queued_build_commitment() - game.food_system.salvage
	var rocks := ceili(float(shortfall) / 3.0)
	_assert_equal(shortfall, 10010, "five-digit shortfall in help")
	_assert_true(rocks >= 1000 and rocks <= 9999, "four-digit rock count")
	_expect_air_funding(game, 10010, 3337)
	await _air_geometry(game, "%d short, %d rock" % [shortfall, rocks])
	game.job_system.queue_rubble(Vector2i(18, 11), shortfall)
	_expect_air_funding(game, 10010, 0)
	await _air_geometry(game, "10010 short, Dig + Haul")
	_dispose(game)


func _test_air_roster() -> void:
	var game := _ten()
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
