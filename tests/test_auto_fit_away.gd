extends "res://tests/fabricator_base.gd"

# AUTO-FIT MK III in the away replay (slice 8): live and replay agree, a danger stop keeps fits, a
# terminal rollback restores tiers, parts and the preference and clears the new counters, spend counts
# the real debits, and a long absence never parks 12 parts while a Mk II waits.

const TWELVE_DAYS := 4800


func _vault(reclaimers := 3) -> VaultGame:
	var game := _fab_vault(13)
	for index in 4:
		_add(game, VaultBuilding.Kind.BED)
	for index in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for kind: int in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	_fabricator(game)
	for index in reclaimers:
		_mk2(game)
	_regrid(game)
	_calm(game)
	_stock(game, 3000, 600)
	game.food_system.raw_food = 100
	return game


func _run() -> void:
	_run_case("auto_live_vs_replay", _test_live_vs_replay)
	_run_case("a long absence with auto on never parks 12 parts while a Mk II waits", _test_long_absence)
	_run_case("auto_danger_stop_and_rollback", _test_danger_stop_and_rollback)
	_run_case("away_spend_counts_debits_not_completions", _test_spend_counters)
	_finish_suite("AUTO-FIT AWAY")


func _state(game: VaultGame) -> Array:
	var tiers: Array = []
	for building: VaultBuilding in game.buildings:
		tiers.append([building.building_id, building.upgrade_tier, snappedf(building.production_progress, 0.001)])
	return [_fab_state(game), tiers, game.food_system.salvage, game.food_system.meals, game.fabricator_auto, _contracts_state(game)]


func _card_row(game: VaultGame, report: Dictionary, text: String) -> String:
	for row: Array in game.player_orders.away_summary(report):
		if str(row[0]) == text:
			return str(row[1])
	return ""


func _test_live_vs_replay() -> void:
	var live := _vault()
	var away := _vault()
	for game: VaultGame in [live, away]:
		game.fabricator_parts = 6
		game.fabricator_auto = true
		game.contract_auto = true
	var ticks := 3000
	live.user_paused = false
	for tick in ticks:
		live._simulation_step(VaultGame.SIMULATION_TICK)
	var report := away.run_away_catchup(ticks)
	_assert_equal([int(report.ran_ticks), str(report.stop), bool(report.rolled_back)], [ticks, "", false], "the replay ran every tick")
	_assert_variants_equal(_state(away), _state(live), "tiers, fractions, parts, batch, salvage and contracts match")
	_assert_true(live.fabricator_mk3_count() >= 2, "the live vault fitted (%d)" % live.fabricator_mk3_count())
	_assert_equal(int(report.auto_fitted), away.fabricator_mk3_count(), "the report counts every away fit")
	_assert_equal(int(report.fabricator_salvage), int(report.fabricated_parts) * VaultGame.FABRICATOR_BATCH_SALVAGE + (VaultGame.FABRICATOR_BATCH_SALVAGE if away.fabricator_batch_left > 0.0 else 0), "every paid batch counted once")
	_dispose(live)
	_dispose(away)


func _test_long_absence() -> void:
	var game := _vault(11)
	game.fabricator_auto = true
	var parked := [0]
	game.away_progress.connect(func(_ran: int, _credited: int, _day: int) -> void:
		if game.away_active() and game.fabricator_parts >= VaultGame.FABRICATOR_PARTS_CAP:
			for building: VaultBuilding in game.buildings:
				if building.kind == RK and building.complete and building.upgrade_tier == VaultBuilding.UPGRADE_TIER_MAX:
					parked[0] += 1
					break)
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal([str(report.stop), bool(report.rolled_back)], ["", false], "a calm absence")
	_assert_equal(parked[0], 0, "parts never sat at 12 while a Mk II waited")
	_assert_true(int(report.auto_fitted) >= 2, "fits happened away (%d)" % int(report.auto_fitted))
	_assert_equal(game.fabricator_mk3_count(), int(report.auto_fitted), "every Mk III came from the replay")
	var line := game.player_orders.away_parts_line(report)
	_assert_equal(line, "Fabricator made +%d parts · %d Mk III fitted" % [int(report.fabricated_parts), int(report.auto_fitted)], "the parts row folds the fits")
	_assert_equal(_card_row(game, report, line), "muted", "the card shows it")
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


func _test_danger_stop_and_rollback() -> void:
	var game := _vault()
	game.fabricator_parts = 6
	game.fabricator_auto = true
	_starve(game, 24.0)
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal([str(report.stop), bool(report.rolled_back)], ["food", false], "fixture: a danger stop, no rollback")
	_assert_true(int(report.auto_fitted) >= 1 and game.fabricator_mk3_count() == int(report.auto_fitted), "the stop keeps its fits (%d)" % int(report.auto_fitted))
	_assert_true(game.fabricator_auto, "and the preference")
	_dispose(game)
	var doomed := _vault()
	doomed.fabricator_parts = 6
	doomed.fabricator_auto = true
	doomed.contract_auto = true
	_signable_now(doomed)
	var before := _state(doomed)
	var seen: Array = []
	doomed.away_progress.connect(func(_ran: int, _credited: int, _day: int) -> void:
		if seen.is_empty() and doomed.away_active() and doomed.fabricator_mk3_count() >= 1 and int(doomed._away_report.contract_salvage) > 0 and int(doomed._away_report.fabricator_salvage) > 0:
			seen.append(true)
			doomed.fabricator_auto = false
			doomed.residents[0].alive = false)
	var rolled := doomed.run_away_catchup(TWELVE_DAYS)
	_assert_equal(seen.size(), 1, "fixture: a fit, a sign and a batch before the death")
	_assert_true(rolled.rolled_back, "a death rolls back")
	_assert_variants_equal(_state(doomed), before, "tiers, parts, batch, salvage, preference and contracts restored")
	_assert_equal([int(rolled.auto_fitted), int(rolled.contract_salvage), int(rolled.fabricator_salvage)], [0, 0, 0], "the new counters are cleared")
	for row: Array in doomed.player_orders.away_summary(rolled):
		_assert_false(str(row[0]).contains("Mk III") or str(row[0]).contains("spent"), "no fit or spend row after a rollback")
	_dispose(doomed)


func _test_spend_counters() -> void:
	# Signed away and unfinished: counted at the discounted (BROKER) debit, with no completion.
	var game := _vault()
	game.prime_broker = 3
	_signable_now(game)
	game.contract_auto = true
	var n := game.contract_number()
	var price := game.contract_price(n)
	_assert_true(price < VaultGame.contract_salvage(n), "fixture: BROKER discounts contract %d (%d < %d)" % [n, price, VaultGame.contract_salvage(n)])
	var report := game.run_away_catchup(100)
	_assert_true(game.contract_active, "fixture: signed away, still running")
	_assert_true((report.contracts as Array).is_empty(), "no completion")
	_assert_equal(int(report.contract_salvage), price, "the BROKER price is counted at the sign")
	_assert_equal(int(report.fabricator_salvage), VaultGame.FABRICATOR_BATCH_SALVAGE, "one paid batch counted")
	_dispose(game)
	# Prepaid before leaving and completed away: not counted.
	var prepaid := _vault()
	_signable_now(prepaid)
	_assert_true(prepaid.sign_contract(), "fixture: signed before leaving")
	var m := prepaid.contract_number()
	var prepaid_report := prepaid.run_away_catchup(int(VaultGame.contract_duration(m) * 10.0) + 20)
	_assert_equal((prepaid_report.contracts as Array), [m], "the prepaid contract completed away")
	_assert_equal(int(prepaid_report.contract_salvage), 0, "a prepaid contract is not counted")
	_dispose(prepaid)
