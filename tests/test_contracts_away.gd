extends "res://tests/contracts_base.gd"

# Contracts in the away replay: a contract finishes in the replay and reaches the report and both
# return-card branches, live and replay ticks agree exactly, a danger stop keeps the progress, a
# rolled-back replay restores everything and clears the report key, and away credit is unchanged.

const TWELVE_DAYS := 4800


# The unlocked vault with food production, so a 12-day replay stays healthy.
func _vault() -> VaultGame:
	var game := _unlocked()
	for index in 4:
		_add(game, VaultBuilding.Kind.BED)
	for index in 2:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for kind: int in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	_regrid(game)
	_calm(game)
	_stock(game, 2000, 600)
	game.food_system.raw_food = 100
	return game


func _run() -> void:
	_run_case("a contract finishes in the replay and reaches the report and the return card", _test_replay_payoff)
	_run_case("under a day: the steady card still names the contract", _test_under_day)
	_run_case("live ticks and the replay give the same contracts, stock and report", _test_live_vs_replay)
	_run_case("a replay stopped early by crew danger keeps the contract's progress", _test_danger_stop)
	_run_case("a rolled-back replay restores the contract and clears the report key", _test_rollback)
	_run_case("away credit is unchanged by an active contract", _test_credit)
	_finish_suite("CONTRACTS AWAY")


func _card_has(game: VaultGame, report: Dictionary, text: String) -> bool:
	for row: Array in game.player_orders.away_summary(report):
		if str(row[0]) == text:
			return str(row[1]) == "reward"
	return false


func _test_replay_payoff() -> void:
	var game := _vault()
	game.contracts_done = 2
	_assert_true(game.sign_contract(), "fixture: contract 3 signs before the player leaves")
	game.contract_elapsed = 0.0
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_false(report.rolled_back, "nothing rolled back")
	_assert_equal(str(report.stop), "", "no danger stop")
	_assert_equal(game.contracts_done, 3, "contract 3 finished while away")
	_assert_variants_equal(report.contracts, [3], "the report names contract 3")
	_assert_equal(typeof(report.contracts), TYPE_ARRAY, "an array")
	var line := "Contracts done · 3 · rank 3 RELAY STATION"
	_assert_true(line in VaultAway.summary_lines(report), "the summary prints the contracts line: %s" % str(VaultAway.summary_lines(report)))
	_assert_true(_card_has(game, report, line), "the return card shows it in the reward style: %s" % str(game.player_orders.away_summary(report)))
	_dispose(game)
	var auto := _vault()
	auto.contracts_done = 2
	_stock(auto, 3000, 600)
	_assert_true(auto.set_contract_auto(true), "AUTO-SIGN arms")
	var chained := auto.run_away_catchup(TWELVE_DAYS)
	_assert_false(chained.rolled_back, "auto: nothing rolled back")
	print("AWAY auto chain: %s, stop '%s', ran %d" % [str(chained.contracts), str(chained.stop), int(chained.ran_ticks)])
	_assert_true((chained.contracts as Array).size() >= 1, "auto signed and finished at least one contract away")
	var expected: Array = []
	for index in (chained.contracts as Array).size():
		expected.append(3 + index)
	_assert_variants_equal(chained.contracts, expected, "the report lists them in order")
	if expected.size() >= 2:
		var last := int(expected[-1])
		var many := "Contracts done · %s · rank %d %s" % [", ".join(expected.map(func(n: int) -> String: return str(n))), last, VaultGame.contract_title(last)]
		_assert_true(many in VaultAway.summary_lines(chained), "the line lists every contract: %s" % many)
	_assert_equal(VaultAway.contracts_line([3, 4] as Array[int]), "Contracts done · 3, 4 · rank 4 DEEP HUB", "the spec line")
	_dispose(auto)
	var empty := VaultAway.empty_report()
	empty.day_from = 20
	empty.day_to = 21
	for text: String in VaultAway.summary_lines(empty):
		_assert_false(text.contains("Contracts"), "no contracts line without one: %s" % text)


func _test_under_day() -> void:
	var game := _vault()
	_assert_true(game.sign_contract(), "fixture: contract 1 signs")
	game.contract_elapsed = 239.0
	var report := game.run_away_catchup(20)
	_assert_equal(int(report.day_to) - int(report.day_from), 0, "fixture: under a day")
	_assert_variants_equal(report.contracts, [1], "contract 1 finished in the short replay")
	var card: Array = game.player_orders.away_summary(report)
	_assert_equal(str(card[0][0]), PlayerOrders.AWAY_STEADY_EARNED_TEXT, "the steady-earned lead, never Nothing changed")
	_assert_true(_card_has(game, report, "Contracts done · 1 · rank 1 SCRAP POST"), "the under-day card names the contract: %s" % str(card))
	_dispose(game)


func _test_live_vs_replay() -> void:
	var live := _vault()
	var away := _vault()
	for game: VaultGame in [live, away]:
		game.contracts_done = 1
		_stock(game, 1500, 600)
		game.contract_auto = true
	var ticks := 3200
	for tick in ticks:
		live._simulation_step(VaultGame.SIMULATION_TICK)
	var report := away.run_away_catchup(ticks)
	_assert_equal(int(report.ran_ticks), ticks, "the replay ran every tick")
	_assert_equal(_contracts_state(away), _contracts_state(live), "contracts state matches")
	_assert_equal([away.food_system.salvage, away.food_system.meals], [live.food_system.salvage, live.food_system.meals], "stock matches")
	_assert_true(live.contracts_done >= 2, "the live vault finished a contract (%d)" % live.contracts_done)
	var finished: Array = []
	for n in range(2, live.contracts_done + 1):
		finished.append(n)
	_assert_variants_equal(report.contracts, finished, "the report lists what the live vault finished")
	_dispose(live)
	_dispose(away)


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
	_assert_true(game.sign_contract(), "fixture: contract 1 signs")
	_starve(game, 24.0)
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal(str(report.stop), "food", "a hungry crew calls the player back")
	_assert_false(report.rolled_back, "before anyone dies")
	var ran := int(report.ran_ticks)
	_assert_true(ran > 0 and ran < 2400, "the replay stops before the contract ends (%d ticks)" % ran)
	_assert_true(game.contract_active and game.contracts_done == 0, "the contract is still running")
	_assert_approximately(game.contract_elapsed, ran * VaultGame.SIMULATION_TICK, 0.01, "its progress up to the stop is kept")
	_dispose(game)


func _test_rollback() -> void:
	var game := _vault()
	_assert_true(game.sign_contract(), "fixture: contract 1 signs")
	game.contract_elapsed = 230.0
	game.contract_auto = true
	_stock(game, 2000, 600)
	for resident: VaultResident in game.residents:
		resident.needs.mood = 50.0
	var moods: Array = []
	for resident: VaultResident in game.residents:
		moods.append(snappedf(resident.needs.mood, 0.001))
	var before := [_contracts_state(game), game.food_system.salvage, game.food_system.meals, game.residents.size(), moods]
	# Mid-replay, once contract 1 has paid out and auto has signed contract 2, a resident dies.
	var seen: Array = []
	game.away_progress.connect(func(_ran: int, _credited: int, _day: int) -> void:
		if seen.is_empty() and game.away_active() and game.contracts_done == 1 and game.contract_active:
			seen.append([game.food_system.salvage, game.food_system.meals])
			game.residents[0].alive = false)
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal(seen.size(), 1, "fixture: contract 1 paid and contract 2 was signed before the death")
	if seen.size() == 1:
		_assert_true(int(seen[0][0]) < 2000 - 200, "fixture: the replay charged 260 salvage for contract 2 (%s)" % str(seen[0]))
	_assert_true(report.rolled_back, "a death rolls the replay back")
	var after_moods: Array = []
	for resident: VaultResident in game.residents:
		after_moods.append(snappedf(resident.needs.mood, 0.001))
	_assert_variants_equal([_contracts_state(game), game.food_system.salvage, game.food_system.meals, game.residents.size(), after_moods], before, "contract, rank, auto, stock and moods are restored exactly")
	_assert_true(game.residents[0].alive, "the resident is alive again")
	_assert_equal((report.contracts as Array).size(), 0, "the report names no contract")
	for text: String in VaultAway.summary_lines(report):
		_assert_false(text.contains("Contracts"), "no contracts line after a rollback: %s" % text)
	for row: Array in game.player_orders.away_summary(report):
		_assert_false(str(row[0]).contains("Contracts"), "no contracts row on the card after a rollback")
	_dispose(game)


func _test_credit() -> void:
	var control := _vault()
	var game := _vault()
	_assert_true(game.sign_contract(), "fixture: contract 1 signs")
	for row: Array in [[100, 10], [5000, 3600], [4800, 90000]]:
		_assert_true(control.start_away_catchup(int(row[0]), int(row[1])), "control starts")
		_assert_true(game.start_away_catchup(int(row[0]), int(row[1])), "contract vault starts")
		_assert_equal([int(game._away_report.credited_ticks), bool(game._away_report.capped)], [int(control._away_report.credited_ticks), bool(control._away_report.capped)], "credit for %d ticks / %d s is unchanged" % [int(row[0]), int(row[1])])
		for runner: VaultGame in [control, game]:
			runner._finish_away_catchup()
			runner.apply_snapshot(runner._away_backup)
	_dispose(control)
	_dispose(game)
