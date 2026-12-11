extends "res://tests/prime_works_base.gd"

# EXPANSION: Reclaimer slots 8 -> 11 at rank 4+, placement refused at the live cap with the right
# number, an 11th that places, powers and fits Mk II, the live cap in tool help and Next, and eleven
# Reclaimers shed first in a brownout.


func _run() -> void:
	_run_case("caps 8/9/10/11 at done 4+ with EXPANSION 0..3; the static default stays zero", _test_caps)
	_run_case("placement is refused at the live cap and names it", _test_placement)
	_run_case("an 11th Reclaimer places, builds, powers and fits Mk II", _test_eleventh)
	_run_case("tool help and Next use the live cap", _test_help_next)
	_run_case("eleven Reclaimers shed first in a brownout; life support stays up", _test_brownout)
	_finish_suite("PRIME WORKS RECLAIMER")


func _test_caps() -> void:
	var game := _unlocked()
	for done: int in [4, 5, 13, 999]:
		for expansion in 4:
			game.contracts_done = done
			game.prime_expansion = expansion
			_assert_equal(game.reclaimer_cap(), 8 + expansion, "done %d EXPANSION %d: cap %d" % [done, expansion, 8 + expansion])
			_assert_equal(VaultGame.reclaimer_cap_for(done, expansion), 8 + expansion, "reclaimer_cap_for(%d, %d)" % [done, expansion])
	for done in 5:
		_assert_equal(VaultGame.reclaimer_cap_for(done), 4 + done, "the zero-expansion static is unchanged at done %d" % done)
	_assert_equal(VaultGame.reclaimer_cap_for(4, 7), 11, "EXPANSION clamps at 3")
	_assert_equal(VaultGame.reclaimer_cap_for(4, -2), 8, "and at 0")
	_dispose(game)


func _test_placement() -> void:
	for expansion in 4:
		var game := _prime(13, expansion, 0, 9000)
		var cap := 8 + expansion
		for index in cap:
			_assert_true(game.place_blueprint(RK, _cell(game)), "EXPANSION %d: blueprint %d places" % [expansion, index + 1])
		_assert_false(game.place_blueprint(RK, _cell(game)), "EXPANSION %d: blueprint %d is refused" % [expansion, cap + 1])
		_assert_equal(game.get_reclaimer_count(), cap, "EXPANSION %d: exactly %d placed" % [expansion, cap])
		_assert_true(game.status_message.contains("at most %d Reclaimers" % cap), "EXPANSION %d: the refusal names %d: %s" % [expansion, cap, game.status_message])
		_dispose(game)


func _test_eleventh() -> void:
	var game := _prime(8, 0, 0, 500)
	for index in 10:
		_reclaimer(game)
	for index in 6:
		_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	_assert_false(game.place_blueprint(RK, _cell(game)), "EXPANSION 0: an 11th is refused")
	for index in 3:
		_assert_true(game.buy_prime("expansion"), "fixture: EXPANSION %d" % (index + 1))
	_assert_equal(game.status_message, "PRIME WORKS: EXPANSION 3 · Reclaimer slots 11", "the EXPANSION 3 status")
	game.food_system.salvage = 500
	_assert_true(game.place_blueprint(RK, _cell(game)), "EXPANSION 3: the 11th blueprint places")
	var eleventh: VaultBuilding = null
	for building: VaultBuilding in game.buildings:
		if building.kind == RK and not building.complete:
			eleventh = building
	_assert_true(eleventh != null, "fixture: the 11th is a blueprint")
	eleventh.delivered = eleventh.get_cost()
	eleventh.apply_build_work(100.0)
	_assert_true(eleventh.complete, "the 11th finishes building")
	_regrid(game)
	_assert_true(eleventh.powered and not game.power_grid.is_building_shed(eleventh.building_id), "the 11th is powered")
	game.food_system.salvage = 500
	_assert_true(game.can_upgrade_building(eleventh.building_id), "FIT MK II is open on the 11th")
	_assert_true(game.upgrade_building(eleventh.building_id), "the 11th fits Mk II")
	_assert_equal(game.get_reclaimer_count(), 11, "eleven Reclaimers")
	_assert_false(game.place_blueprint(RK, _cell(game)), "a 12th is refused")
	_dispose(game)


func _test_help_next() -> void:
	var game := _prime(13)
	for expansion in 4:
		game.prime_expansion = expansion
		var help := game._tool_help("reclaim")
		_assert_true(help.contains("At most %d (" % (8 + expansion)), "EXPANSION %d: the help names %d: %s" % [expansion, 8 + expansion, help])
	game.prime_expansion = 3
	game.prime_broker = 3
	game.food_system.salvage = 100
	game.set_tool("reclaim")
	_assert_true(game.status_message.contains("At most 11 ("), "arming the tool shows 11: %s" % game.status_message)
	game.set_tool("select")
	_dispose(game)
	var next := _prime(4, 0, 0, 500)
	for index in 8:
		_reclaimer(next)
	for index in 5:
		_add(next, VaultBuilding.Kind.GENERATOR)
	_regrid(next)
	_calm(next)
	_assert_false(_next(next).contains("Reclaimer 9"), "rank 4 with eight: no 9th offered (%s)" % _next(next))
	next.contracts_done = 13
	next.prime_expansion = 3
	next.prime_broker = 3
	_regrid(next)
	_calm(next)
	next.food_system.salvage = 500
	_assert_equal(_next(next), PlayerOrders.RECLAIMER_NEXT.more % [9, 11], "Next offers Reclaimer 9/11")
	for index in 2:
		_reclaimer(next)
	_regrid(next)
	_calm(next)
	next.food_system.salvage = 500
	_assert_equal(_next(next), PlayerOrders.RECLAIMER_NEXT.more % [11, 11], "Next offers Reclaimer 11/11")
	_reclaimer(next)
	_regrid(next)
	_calm(next)
	_assert_false(_next(next).contains("place Reclaimer"), "with eleven built the offer is gone: %s" % _next(next))
	_dispose(next)


func _test_brownout() -> void:
	var game := _prime(8, 3, 0, 500)
	for index in 11:
		_reclaimer(game)
	_regrid(game)
	_assert_equal(game.get_reclaimer_count(), 11, "eleven Reclaimers at EXPANSION 3")
	var order := game.power_grid.get_shed_order(game.buildings)
	for index in 11:
		_assert_equal(order[index].kind, RK, "shed order position %d is a Reclaimer" % index)
	var guard := 0
	while game.power_grid.shed_count == 0 and guard < 16:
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
