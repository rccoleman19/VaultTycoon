extends "res://tests/deep_wing_base.gd"

# Deep Wing core: the begin gate, funding exactness over 0.1 s steps, the stage quotas, the all-or-nothing
# payoff and its recruit, the crew cap (one stage on a plain wing, none on 03 or VOLUNTEER), and the Annex
# payoff unchanged through the extracted crew-kit helper.

const FIXTURES := VaultGame.ANNEX_FIXTURES


func _run() -> void:
	_run_case("the begin gate refuses every closed state and changes nothing", _test_gate_matrix)
	_run_case("begin takes nothing up front and names the stage's price", _test_begin)
	_run_case("funding moves one meal and one salvage per 2.0 s, never two", _test_funding_exact)
	_run_case("meals stop at the Annex reserve and while anyone is hungry", _test_meal_rules)
	_run_case("salvage stops at the 24 floor and while a blueprint is unbuilt", _test_salvage_rules)
	_run_case("nothing funds without a begin", _test_no_begin_no_funding)
	_run_case("stage quotas are 40/240, 50/360, 60/540 and stage I completes at exactly 40/240", _test_quotas)
	_run_case("payoff waits on three free cells and opens on the tick a fourth frees", _test_payoff_room)
	_run_case("the recruit: id 6, Hale, starting needs, four fixtures, power and air refreshed", _test_recruit)
	_run_case("a plain wing has one stage and no second; 03 and VOLUNTEER have none", _test_stage_cap)
	_run_case("the keep-running tick funds the Deep Wing right after the Annex", _test_real_tick)
	_run_case("the Annex payoff still grants exactly what it did", _test_annex_regression)
	_finish_suite("DEEP WING")


func _begun(meals := 200, salvage := 500) -> VaultGame:
	var game := _annex_open()
	game.food_system.meals = meals
	game.food_system.salvage = salvage
	_assert_true(game.begin_deep_wing(), "fixture: the Deep Wing begins")
	return game


func _state(game: VaultGame) -> Array:
	return [game.deep_wing_stage, game.deep_wing_active, game.deep_wing_meals, game.deep_wing_salvage,
		game.food_system.meals, game.food_system.salvage, game.residents.size(), game.buildings.size(), game.status_message]


func _refuses(game: VaultGame, label: String) -> void:
	var before := _state(game)
	_assert_false(game.begin_deep_wing(), "%s: begin is refused" % label)
	_assert_variants_equal(before, _state(game), "%s: nothing changes" % label)


func _test_gate_matrix() -> void:
	var pre := _pre_win()
	pre.annex_done = true
	_refuses(pre, "pre-win")
	_dispose(pre)
	var won := _won()
	won.annex_done = true
	_refuses(won, "win panel (not kept running)")
	_dispose(won)
	var ended := _annex_open()
	ended.ended = true
	_refuses(ended, "ended")
	_dispose(ended)
	var away := _annex_open()
	away._away_running = true
	_refuses(away, "away")
	away._away_running = false
	_dispose(away)
	var unfinished := _running()
	unfinished.food_system.meals = 200
	unfinished.food_system.salvage = 500
	_refuses(unfinished, "Annex unfinished")
	_dispose(unfinished)
	var active := _begun()
	_refuses(active, "already active")
	_dispose(active)
	var capped := _annex_open()
	capped.deep_wing_stage = capped.deep_wing_stages()
	_refuses(capped, "every stage done")
	_dispose(capped)


func _test_begin() -> void:
	var game := _annex_open()
	game.food_system.meals = 200
	game.food_system.salvage = 500
	game._deep_wing_tick_left = 0.3
	_assert_true(game.begin_deep_wing(), "begin succeeds with the Annex open")
	_assert_true(game.deep_wing_active, "the stage is funding")
	_assert_equal([game.food_system.meals, game.food_system.salvage], [200, 500], "no meal or salvage is taken up front")
	_assert_equal([game.deep_wing_meals, game.deep_wing_salvage, game.deep_wing_stage], [0, 0, 0], "progress starts at zero")
	_assert_equal(game._deep_wing_tick_left, VaultGame.DEEP_WING_TICK, "begin resets the tick")
	_assert_equal(game.status_message, "DEEP WING I begun: it takes 240 salvage and 40 meals.", "the begin status")
	_dispose(game)


func _test_funding_exact() -> void:
	var game := _begun()
	var last := [0, 0]
	for step in 200:
		game._advance_deep_wing(0.1)
		var now := [game.deep_wing_meals, game.deep_wing_salvage]
		_assert_true(now[0] - last[0] <= 1 and now[1] - last[1] <= 1, "step %d moves at most one of each" % step)
		if step == 18:
			_assert_equal(now, [0, 0], "nothing moves before 2.0 s")
		if step == 19:
			_assert_equal(now, [1, 1], "one meal and one salvage at 2.0 s")
		last = now
	_assert_equal(last, [10, 10], "20 s funds exactly 10 meals and 10 salvage")
	_assert_equal([game.food_system.meals, game.food_system.salvage], [190, 490], "the stock pays exactly what moved in")
	_dispose(game)


func _test_meal_rules() -> void:
	var game := _begun(VaultGame.ANNEX_RESERVE_DEFAULT, 500)
	game._advance_deep_wing(4.0)
	_assert_equal([game.deep_wing_meals, game.deep_wing_salvage], [0, 2], "at the reserve no meal moves; salvage still does")
	game.food_system.meals = game.annex_reserve + 1
	game._advance_deep_wing(4.0)
	_assert_equal(game.deep_wing_meals, 1, "one meal above the reserve moves, then it stops")
	_assert_equal(game.food_system.meals, game.annex_reserve, "the reserve stays")
	game.set_annex_reserve(20)
	game.food_system.meals = 21
	game._advance_deep_wing(4.0)
	_assert_equal([game.deep_wing_meals, game.food_system.meals], [2, 20], "a player reserve of 20 holds: one meal above it moves, then it stops")
	game.set_annex_reserve(VaultGame.ANNEX_RESERVE_DEFAULT)
	game.deep_wing_meals = 1
	game.food_system.meals = 200
	game.residents[0].needs.food = VaultGame.ANNEX_HUNGRY_FOOD - 1.0
	game._advance_deep_wing(4.0)
	_assert_equal([game.deep_wing_meals, game.deep_wing_salvage], [1, 8], "a hungry resident holds meals back, not salvage")
	game.residents[0].needs.food = 100.0
	game._advance_deep_wing(2.0)
	_assert_equal(game.deep_wing_meals, 2, "fed again, meals resume on the next tick")
	_dispose(game)


func _test_salvage_rules() -> void:
	var game := _begun(200, VaultGame.DEEP_WING_SALVAGE_FLOOR)
	game._advance_deep_wing(4.0)
	_assert_equal([game.deep_wing_meals, game.deep_wing_salvage], [2, 0], "at the 24 floor no salvage moves; meals still do")
	game.food_system.salvage = VaultGame.DEEP_WING_SALVAGE_FLOOR + 1
	game._advance_deep_wing(4.0)
	_assert_equal(game.deep_wing_salvage, 1, "one salvage above the floor moves, then it stops")
	_assert_equal(game.food_system.salvage, VaultGame.DEEP_WING_SALVAGE_FLOOR, "the floor stays in stock")
	game.food_system.salvage = 500
	var blueprint := _reclaimer(game, false)
	game._advance_deep_wing(4.0)
	_assert_equal([game.deep_wing_meals, game.deep_wing_salvage], [6, 1], "an unbuilt blueprint pauses salvage, not meals")
	blueprint.complete = true
	game._advance_deep_wing(2.0)
	_assert_equal(game.deep_wing_salvage, 2, "built, salvage resumes on the next tick")
	_dispose(game)


func _test_no_begin_no_funding() -> void:
	var game := _annex_open()
	game.food_system.meals = 200
	game.food_system.salvage = 500
	for step in 100:
		game._advance_deep_wing(0.1)
	_assert_equal([game.deep_wing_meals, game.deep_wing_salvage, game.food_system.meals, game.food_system.salvage], [0, 0, 200, 500], "an idle Deep Wing takes nothing")
	_dispose(game)


func _test_quotas() -> void:
	var game := _begun()
	for stage in 3:
		game.deep_wing_stage = stage
		_assert_equal([game.deep_wing_meals_quota(), game.deep_wing_salvage_quota()], [[40, 50, 60][stage], [240, 360, 540][stage]], "stage %d quotas" % (stage + 1))
	game.deep_wing_stage = 0
	game.deep_wing_meals = 39
	game.deep_wing_salvage = 240
	_assert_false(game.deep_wing_quotas_met(), "39/240 is not done")
	game._advance_deep_wing(2.0)
	_assert_equal(game.deep_wing_stage, 1, "stage I completes on the 40th meal")
	_assert_equal([game.deep_wing_meals, game.deep_wing_salvage, game.deep_wing_active], [0, 0, false], "quotas reset and the stage stops funding")
	_dispose(game)


func _zone_all_but(game: VaultGame, cap: int) -> void:
	var free := game._annex_free_cells(9999)
	for index in range(0, free.size() - cap):
		game.map_grid.paint_stockpile(free[index])


func _test_payoff_room() -> void:
	var game := _begun()
	game.deep_wing_meals = 39
	game.deep_wing_salvage = 239
	_zone_all_but(game, 3)
	var buildings := game.buildings.size()
	game._advance_deep_wing(2.0)
	_assert_true(game.deep_wing_quotas_met(), "both quotas are full")
	_assert_equal([game.deep_wing_stage, game.deep_wing_active], [0, true], "the stage waits")
	_assert_equal([game.residents.size(), game.buildings.size()], [5, buildings], "nothing is granted while one cell is short")
	_assert_true(game.get_resident_by_id(6) == null, "no recruit yet")
	_assert_equal(game.status_message, "DEEP WING I READY: free 1 floor cell for its bunk, Grow Tray, Nutrient Station and Charge Node.", "the wait status")
	_assert_true(game.deep_wing_waiting_for_room(), "waiting for room")
	var cells: Array = game.map_grid.stockpile_cells.keys()
	game.map_grid.clear_stockpile(cells[0])
	game._advance_deep_wing(0.1)
	_assert_equal(game.deep_wing_stage, 1, "freeing a fourth cell opens it on that tick")
	_assert_true(game.get_resident_by_id(6) != null, "the recruit moved in")
	_assert_equal(game.buildings.size(), buildings + FIXTURES.size(), "with all four fixtures")
	_dispose(game)


func _counts(game: VaultGame) -> Array[int]:
	var counts: Array[int] = []
	for kind: int in FIXTURES:
		var n := 0
		for building: VaultBuilding in game.buildings:
			if building.kind == kind and building.complete:
				n += 1
		counts.append(n)
	return counts


func _test_recruit() -> void:
	var game := _begun()
	var counts := _counts(game)
	var air_use := game.oxygen_system.consumption_rate
	var supply := game.power_grid.supply
	game.deep_wing_meals = 39
	game.deep_wing_salvage = 239
	game._advance_deep_wing(2.0)
	var recruit := game.get_resident_by_id(6)
	_assert_true(recruit != null, "id 6 moved in")
	_assert_true(recruit != game.annex_resident() and game.annex_resident().resident_id == 5, "the Annex resident keeps id 5")
	_assert_equal(recruit.resident_name, "Hale", "the first recruit is Hale")
	_assert_equal([recruit.needs.food, recruit.needs.rest], [80.0, 80.0], "starting needs")
	_assert_true(recruit.alive and recruit.died.is_connected(game._on_resident_died), "alive, with the died signal")
	var after := _counts(game)
	for index in FIXTURES.size():
		_assert_equal(after[index], counts[index] + 1, "one more of fixture kind %d" % FIXTURES[index])
	_assert_true(game.oxygen_system.consumption_rate > air_use, "air use refreshed for six")
	_assert_true(game.power_grid.supply > supply, "the grid counts the new Charge Node")
	_assert_equal(game.status_message, "DEEP WING I OPEN: Hale moves in. +Bunk, Grow Tray, Nutrient Station, Charge Node.", "the open status")
	_dispose(game)


func _test_stage_cap() -> void:
	var game := _annex_open()
	_assert_equal(game.deep_wing_stages(), 1, "a plain wing (start 4) has one stage under the six-crew cap")
	game.food_system.meals = 200
	game.food_system.salvage = 500
	_assert_true(game.begin_deep_wing(), "stage I begins")
	game.deep_wing_meals = 39
	game.deep_wing_salvage = 239
	game._advance_deep_wing(2.0)
	_assert_equal([game.deep_wing_stage, game.residents.size()], [1, 6], "one recruit: six residents")
	_assert_false(game.begin_deep_wing(), "no second stage")
	game.deep_wing_active = true
	game.deep_wing_meals = 50
	game.deep_wing_salvage = 360
	game._advance_deep_wing(2.0)
	_assert_true(game.get_resident_by_id(7) == null, "even a forced stage II state never grows past the cap")
	_dispose(game)
	for wing: Array in [[3, ""], [7, VaultGame.PERK_VOLUNTEER], [3, VaultGame.PERK_VOLUNTEER]]:
		_assert_equal(VaultGame.deep_wing_stages_for(wing[0], wing[1]), 0, "%02d %s: no stage" % [wing[0], wing[1]])
	_assert_equal(VaultGame.deep_wing_stages_for(7, ""), 1, "07 plain: one stage")
	var o3 := _annex_open()
	o3.sublevel = 3
	o3.food_system.meals = 200
	o3.food_system.salvage = 500
	_refuses(o3, "03 (start 5)")
	_dispose(o3)


func _test_real_tick() -> void:
	var game := _begun()
	game._advance_keep_running(2.0)
	_assert_equal([game.deep_wing_meals, game.deep_wing_salvage], [1, 1], "one keep-running tick of 2.0 s funds one of each")
	_dispose(game)


func _test_annex_regression() -> void:
	var game := _running()
	var counts := _counts(game)
	game = _annex_open(game)
	var eko := game.annex_resident()
	_assert_equal([eko.resident_id, eko.resident_name], [VaultGame.starting_crew_size(game.sublevel, game.wing_perk) + 1, "Eko"], "Eko keeps the Annex id and name")
	var after := _counts(game)
	for index in FIXTURES.size():
		_assert_true(after[index] >= counts[index] + 1, "the Annex adds fixture kind %d" % FIXTURES[index])
	_assert_equal(game.residents.size(), 5, "five residents after the Annex")
	_dispose(game)
