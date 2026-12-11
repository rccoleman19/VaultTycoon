extends "res://tests/contracts_base.gd"

# Contract ranks 1-4 each add a Reclaimer slot (4 -> 8): the cap, placement, power and Mk II for the
# extra slots, the place-a-Reclaimer Next, brownout shedding with eight, and the live tool help.


func _run() -> void:
	_run_case("the cap is 4 + min(done, 4): 4/5/6/7/8/8 and 8 at 999", _test_cap_table)
	_run_case("placement is refused at the live cap and the refusal names it", _test_placement)
	_run_case("a 5th Reclaimer places, builds, powers and fits Mk II", _test_fifth)
	_run_case("Next offers the new slot after a payoff", _test_next)
	_run_case("eight Reclaimers shed first in a brownout; life support stays up", _test_brownout)
	_run_case("the RECLAIMER tool help shows the live cap", _test_help)
	_finish_suite("CONTRACTS RECLAIMER")


func _test_cap_table() -> void:
	var game := _unlocked()
	var expected: Array[int] = [4, 5, 6, 7, 8, 8]
	for done in expected.size():
		game.contracts_done = done
		_assert_equal(game.reclaimer_cap(), expected[done], "done %d: cap %d" % [done, expected[done]])
		_assert_equal(VaultGame.reclaimer_cap_for(done), expected[done], "reclaimer_cap_for(%d) = %d" % [done, expected[done]])
	game.contracts_done = 999
	_assert_equal(game.reclaimer_cap(), 8, "done 999: still 8")
	_assert_equal(VaultBuilding.RECLAIMER_CAP, 4, "the base cap constant stays 4")
	_dispose(game)


func _test_placement() -> void:
	for done: int in [0, 1, 2, 4, 6]:
		var game := _unlocked(5000)
		game.contracts_done = done
		var cap := 4 + mini(done, 4)
		for index in cap:
			_assert_true(game.place_blueprint(RK, _cell(game)), "done %d: Reclaimer blueprint %d places" % [done, index + 1])
		_assert_false(game.place_blueprint(RK, _cell(game)), "done %d: blueprint %d is refused" % [done, cap + 1])
		_assert_equal(game.get_reclaimer_count(), cap, "done %d: exactly %d placed" % [done, cap])
		_assert_true(game.status_message.contains("at most %d Reclaimers" % cap), "done %d: the refusal names %d: %s" % [done, cap, game.status_message])
		_dispose(game)


func _test_fifth() -> void:
	var game := _unlocked(500)
	for index in 4:
		_reclaimer(game)
	for index in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	_assert_false(game.place_blueprint(RK, _cell(game)), "rank 0: a 5th is refused")
	game.contracts_done = 1
	_assert_true(game.place_blueprint(RK, _cell(game)), "rank 1: the 5th blueprint places")
	var fifth: VaultBuilding = null
	for building: VaultBuilding in game.buildings:
		if building.kind == RK and not building.complete:
			fifth = building
	_assert_true(fifth != null, "fixture: the 5th is a blueprint")
	fifth.delivered = fifth.get_cost()
	fifth.apply_build_work(100.0)
	_assert_true(fifth.complete, "the 5th finishes building")
	_regrid(game)
	_assert_true(fifth.powered and not game.power_grid.is_building_shed(fifth.building_id), "the 5th is powered")
	game.food_system.salvage = 500
	_assert_true(game.can_upgrade_building(fifth.building_id), "FIT MK II is open on the 5th")
	_assert_true(game.upgrade_building(fifth.building_id), "the 5th fits Mk II")
	_assert_equal(fifth.upgrade_tier, VaultBuilding.UPGRADE_TIER_MAX, "the 5th is Mk II")
	_assert_equal(game.get_reclaimer_count(), 5, "five Reclaimers")
	_dispose(game)


func _test_next() -> void:
	var game := _unlocked(500)
	for index in 4:
		_reclaimer(game)
	for index in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	_calm(game)
	var at_cap := _next(game)
	_assert_false(at_cap.contains("Reclaimer 5"), "rank 0 with four: no 5th slot offered (%s)" % at_cap)
	_signable(game)
	_assert_true(game.sign_contract(), "fixture: contract 1 signs")
	game.contract_elapsed = 239.95
	game._advance_contracts(0.1)
	_assert_equal(game.contracts_done, 1, "fixture: contract 1 done")
	_calm(game)
	_assert_equal(_next(game), PlayerOrders.RECLAIMER_NEXT.more % [5, 5], "Next offers Reclaimer 5/5")
	_reclaimer(game)
	_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	_assert_false(_next(game).contains("place Reclaimer"), "with five built the slot offer is gone: %s" % _next(game))
	_dispose(game)


func _test_brownout() -> void:
	var game := _unlocked(500)
	game.contracts_done = 4
	var machines: Array[VaultBuilding] = []
	for index in 8:
		machines.append(_reclaimer(game))
	_regrid(game)
	_assert_equal(game.get_reclaimer_count(), 8, "eight Reclaimers at rank 4")
	var order := game.power_grid.get_shed_order(game.buildings)
	for index in 8:
		_assert_equal(order[index].kind, RK, "shed order position %d is a Reclaimer" % index)
	var guard := 0
	while game.power_grid.shed_count == 0 and guard < 12:
		guard += 1
		_add(game, VaultBuilding.Kind.GROW_TRAY)
		_regrid(game)
	_assert_true(game.power_grid.shed_count > 0, "fixture: the grid browns out")
	for building: VaultBuilding in game.buildings:
		if game.power_grid.is_building_shed(building.building_id):
			_assert_equal(building.kind, RK, "only Reclaimers are shed (%s)" % building.get_display_name())
		if building.kind == AR and building.complete:
			_assert_true(building.powered, "the Air Recycler stays powered")
	_dispose(game)


func _test_help() -> void:
	var game := _unlocked()
	for row: Array in [[0, 4], [1, 5], [2, 6], [4, 8], [7, 8]]:
		game.contracts_done = int(row[0])
		var help := game._tool_help("reclaim")
		_assert_true(help.contains("At most %d (" % int(row[1])), "done %d: the help names %d: %s" % [int(row[0]), int(row[1]), help])
	game.contracts_done = 2
	game.food_system.salvage = 100
	game.set_tool("reclaim")
	_assert_true(game.status_message.contains("At most 6 ("), "arming the tool shows the live cap: %s" % game.status_message)
	_dispose(game)
