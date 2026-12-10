extends "res://tests/reclaimer_base.gd"

# Reclaimers in the away replay: a 12-day replay pays two powered Reclaimers against a control vault,
# the report counts only their deposits and prints one line, and crew danger still stops it early.

const VaultAway := preload("res://scripts/vault_away.gd")
const TWELVE_DAYS := 4800


func _run() -> void:
	_run_case("a 12-day replay pays two powered Reclaimers; the control earns none", _test_replay_pays)
	_run_case("the report line reads Reclaimers earned +N salvage, and only when N > 0", _test_report_line)
	_run_case("a replay with Reclaimers still stops early on crew danger", _test_danger_stop)
	_run_case("a rolled-back replay reports no Reclaimer income and restores the stock", _test_rollback)
	_finish_suite("RECLAIMER AWAY")


# A healthy kept vault with the Annex open (no salvage intake), as the away suites build it.
func _vault(reclaimers: int) -> VaultGame:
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
	game.food_system.salvage = 100
	game._advance_annex(6.0)
	_assert_true(game.annex_done, "fixture: the Annex is open")
	game.reclaim_active = false
	for index in reclaimers:
		_reclaimer(game).production_progress = 0.0
	_calm(game)
	_regrid(game)
	return game


func _test_replay_pays() -> void:
	var control := _vault(0)
	var game := _vault(2)
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			_assert_true(building.powered, "fixture: Reclaimer #%d is powered" % building.building_id)
	var control_report := control.run_away_catchup(TWELVE_DAYS)
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal(int(control_report.ran_ticks), TWELVE_DAYS, "the control runs all 12 days")
	_assert_equal(int(report.ran_ticks), TWELVE_DAYS, "the Reclaimer vault runs all 12 days")
	_assert_equal(int(report.day_to) - int(report.day_from), 12, "twelve vault days")
	_assert_equal(int(control_report.reclaimed_salvage), 0, "the control earns nothing from Reclaimers")
	_assert_equal(int(report.reclaimed_salvage), 120, "two Reclaimers earn 5 x 12 each")
	_assert_equal(int(report.salvage_delta) - int(control_report.salvage_delta), 120, "the stock gains exactly the 120 the report counts (%d vs %d)" % [int(report.salvage_delta), int(control_report.salvage_delta)])
	_assert_false(report.rolled_back, "nothing was rolled back")
	_dispose(control)
	_dispose(game)


func _test_report_line() -> void:
	var game := _vault(2)
	var report := game.run_away_catchup(TWELVE_DAYS)
	var lines := VaultAway.summary_lines(report)
	_assert_true("Reclaimers earned +120 salvage" in lines, "the report prints the Reclaimer line: %s" % str(lines))
	var empty := VaultAway.empty_report()
	_assert_equal(int(empty.reclaimed_salvage), 0, "a new report starts at 0")
	empty.day_from = 20
	empty.day_to = 21
	for line: String in VaultAway.summary_lines(empty):
		_assert_false(line.contains("Reclaimers"), "no Reclaimer line without Reclaimer income: %s" % line)
	_dispose(game)


func _test_danger_stop() -> void:
	var game := _vault(2)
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
		resident.needs.food = 16.0
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal(str(report.stop), "food", "a hungry crew calls the player back")
	_assert_true(int(report.ran_ticks) > 0 and int(report.ran_ticks) < TWELVE_DAYS, "the replay stops early (%d ticks)" % int(report.ran_ticks))
	_assert_false(report.rolled_back, "it stops before anyone dies")
	_assert_equal(game.get_alive_count(), game.residents.size(), "nobody died")
	_dispose(game)


func _test_rollback() -> void:
	var game := _vault(2)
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
		resident.needs.food = 100.0
	var salvage_before := game.food_system.salvage
	# Test-only overrides force a real starvation death past the guard, as test_away_game does.
	game.away_test_disable_guard = true
	game.away_test_cap_override = 6000
	var report := game.run_away_catchup(6000)
	_assert_true(report.rolled_back, "fixture: a death rolls the replay back")
	_assert_equal(int(report.reclaimed_salvage), 0, "a rolled-back replay reports no Reclaimer income")
	_assert_equal(game.food_system.salvage, salvage_before, "the stock is restored")
	for line: String in VaultAway.summary_lines(report):
		_assert_false(line.contains("Reclaimers"), "no Reclaimer line after a rollback: %s" % line)
	_dispose(game)
