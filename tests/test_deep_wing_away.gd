extends "res://tests/deep_wing_base.gd"

# The Deep Wing in the away replay: funding runs in the real tick against a control vault, a stage that
# completes while away reaches the report and the return card, a danger stop keeps the progress it made,
# a rolled-back replay restores the whole Deep Wing state and reports no recruit, and begin is refused
# while the replay runs.

const VaultAway := preload("res://scripts/vault_away.gd")
const TWELVE_DAYS := 4800


func _run() -> void:
	_run_case("a 12-day replay funds stage I (exactly 240 salvage) against a control", _test_replay_funds)
	_run_case("a stage that completes in the replay reaches the report and the return card", _test_replay_payoff)
	_run_case("a replay stopped early by crew danger keeps the funding it made", _test_danger_stop)
	_run_case("a rolled-back replay restores stage, quotas and active, and reports no recruit", _test_rollback)
	_run_case("begin is refused while the replay runs", _test_begin_refused_in_replay)
	_finish_suite("DEEP WING AWAY")


# The away suites' healthy kept vault with the Annex open (as test_reclaimer_away builds it).
func _vault(reclaimers := 0) -> VaultGame:
	var game := _running()
	for index in 4:
		_add(game, VaultBuilding.Kind.BED)
	for index in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for kind: int in [VaultBuilding.Kind.AIR_RECYCLER, VaultBuilding.Kind.RECREATION_CONSOLE, VaultBuilding.Kind.MEDICAL_BED, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	_calm(game)
	_regrid(game)
	game.annex_meals = VaultGame.ANNEX_MEALS - 1
	game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1
	game.food_system.meals = 600
	game.food_system.raw_food = 100
	game.food_system.salvage = 400
	game._advance_annex(6.0)
	_assert_true(game.annex_done and game.annex_resident() != null, "fixture: the Annex is open")
	game.reclaim_active = false
	for index in reclaimers:
		_reclaimer(game).production_progress = 0.0
	_calm(game)
	_regrid(game)
	return game


func _test_replay_funds() -> void:
	var control := _vault()
	var game := _vault()
	_assert_true(game.begin_deep_wing(), "fixture: stage I begins before the player leaves")
	var control_report := control.run_away_catchup(TWELVE_DAYS)
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal([int(report.ran_ticks), int(control_report.ran_ticks)], [TWELVE_DAYS, TWELVE_DAYS], "both run all 12 days")
	_assert_false(report.rolled_back, "nothing rolled back")
	_assert_equal([game.deep_wing_stage, game.deep_wing_active, control.deep_wing_stage], [1, false, 0], "the replay funds and opens stage I; the control has none")
	_assert_equal(int(report.salvage_delta) - int(control_report.salvage_delta), -240, "the stock pays exactly 240 salvage more than the control (%d vs %d)" % [int(report.salvage_delta), int(control_report.salvage_delta)])
	print("AWAY meals delta %d vs control %d (40 funded plus Hale's meals and feast share)" % [int(report.meals_delta), int(control_report.meals_delta)])
	_assert_true(int(report.meals_delta) - int(control_report.meals_delta) <= -40, "at least the 40 funded meals left the stock")
	_dispose(control)
	_dispose(game)


func _test_replay_payoff() -> void:
	var game := _vault()
	_assert_true(game.begin_deep_wing(), "fixture: stage I begins")
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_false(report.rolled_back, "nothing rolled back")
	_assert_equal(game.deep_wing_stage, 1, "stage I completed while away")
	_assert_true(game.get_resident_by_id(6) != null, "Hale moved in during the replay")
	_assert_variants_equal(report.recruits, ["Hale"], "the report names the recruit")
	var lines := VaultAway.summary_lines(report)
	_assert_true("Deep Wing opened · Hale moved in" in lines, "the summary prints the Deep Wing line: %s" % str(lines))
	var card: Array = game.player_orders.away_summary(report)
	var deep_index := -1
	var claims_index := -1
	for index in card.size():
		if str(card[index][0]) == "Deep Wing opened · Hale moved in":
			deep_index = index
			_assert_equal(str(card[index][1]), "reward", "the return card shows it in the reward style")
		if str(card[index][1]) == "claims" and claims_index < 0:
			claims_index = index
	_assert_true(deep_index >= 0, "the return card shows the Deep Wing line: %s" % str(card))
	if claims_index >= 0:
		_assert_true(deep_index < claims_index, "before the milestones line")
	var empty := VaultAway.empty_report()
	empty.day_from = 20
	empty.day_to = 21
	for line: String in VaultAway.summary_lines(empty):
		_assert_false(line.contains("Deep Wing"), "no Deep Wing line without a recruit: %s" % line)
	_dispose(game)


func _starve(game: VaultGame, crew_food: float) -> void:
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
			game.buildings.erase(building)
			building.free()
	for kind: int in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		if kind in VaultGame.COOK_AUTO_CHAIN:
			game.cook_auto_vetoed[kind] = true
	game.job_system.rebuild_from_state()
	game.power_grid.recalculate(game.buildings)
	game.food_system.meals = 0
	game.food_system.raw_food = 0
	for resident: VaultResident in game.residents:
		resident.needs.food = crew_food


func _test_danger_stop() -> void:
	var game := _vault()
	_assert_true(game.begin_deep_wing(), "fixture: stage I begins")
	_starve(game, 24.0)
	var salvage_before := game.food_system.salvage
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal(str(report.stop), "food", "a hungry crew calls the player back")
	_assert_true(int(report.ran_ticks) > 0 and int(report.ran_ticks) < TWELVE_DAYS, "the replay stops early (%d ticks)" % int(report.ran_ticks))
	_assert_false(report.rolled_back, "it stops before anyone dies")
	_assert_true(game.deep_wing_active and game.deep_wing_stage == 0, "the stage is still funding")
	_assert_equal(game.deep_wing_meals, 0, "no meal moved with an empty larder")
	_assert_true(game.deep_wing_salvage > 0, "salvage funding up to the stop is kept (%d)" % game.deep_wing_salvage)
	_assert_true(salvage_before - game.food_system.salvage >= game.deep_wing_salvage, "the stock paid for it")
	_dispose(game)


func _test_rollback() -> void:
	var game := _vault()
	_assert_true(game.begin_deep_wing(), "fixture: stage I begins")
	game.deep_wing_meals = 40
	game.deep_wing_salvage = 239
	_starve(game, 100.0)
	var before := [game.deep_wing_stage, game.deep_wing_active, game.deep_wing_meals, game.deep_wing_salvage, game.residents.size(), game.food_system.salvage]
	game.away_test_disable_guard = true
	game.away_test_cap_override = 6000
	var report := game.run_away_catchup(6000)
	_assert_true(report.rolled_back, "fixture: a death rolls the replay back")
	_assert_variants_equal([game.deep_wing_stage, game.deep_wing_active, game.deep_wing_meals, game.deep_wing_salvage, game.residents.size(), game.food_system.salvage], before, "stage, active, quotas, crew and stock are restored exactly")
	_assert_true(game.get_resident_by_id(6) == null, "no recruit survives the rollback")
	_assert_equal((report.recruits as Array).size(), 0, "the report names no recruit")
	for line: String in VaultAway.summary_lines(report):
		_assert_false(line.contains("Deep Wing"), "no Deep Wing line after a rollback: %s" % line)
	_dispose(game)


func _test_begin_refused_in_replay() -> void:
	var game := _vault(1)
	var tries: Array[bool] = []
	game.food_system.salvage_reclaimed.connect(func(_cell: Vector2i, _amount: int) -> void:
		if tries.is_empty():
			tries.append(game.away_active())
			tries.append(game.begin_deep_wing()))
	var report := game.run_away_catchup(400)
	_assert_true(int(report.reclaimed_salvage) > 0, "fixture: a Reclaimer paid during the replay")
	_assert_equal(tries, [true, false] as Array[bool], "mid-replay, begin is refused")
	_assert_false(game.deep_wing_active, "and nothing began")
	_dispose(game)
