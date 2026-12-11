extends "res://tests/prime_works_base.gd"

# PRIME WORKS in the away replay: the payoff runs there so marks are earned, the report counts them by
# contract number, live and replay agree, a danger stop keeps them, a rollback restores rank and
# levels and clears the list, purchases are refused while away, and away credit is unchanged.

const TWELVE_DAYS := 4800


func _vault(done: int, expansion := 0, broker := 0) -> VaultGame:
	var game := _prime(done, expansion, broker)
	for index in 4:
		_add(game, VaultBuilding.Kind.BED)
	for index in 2:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for kind: int in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	_regrid(game)
	_calm(game)
	_stock(game, 3000, 600)
	game.food_system.raw_food = 100
	return game


func _run() -> void:
	_run_case("the report line counts marks by contract number", _test_line)
	_run_case("a real replay earns marks and the card names them", _test_replay)
	_run_case("live ticks and the replay give the same rank, marks and stock", _test_live_vs_replay)
	_run_case("a danger stop keeps the marks earned before it", _test_danger_stop)
	_run_case("a rollback restores rank and levels and clears the list", _test_rollback)
	_run_case("purchases are refused while away; nothing buys by itself", _test_no_buy_away)
	_run_case("away credit is unchanged by PRIME WORKS levels", _test_credit)
	_finish_suite("PRIME WORKS AWAY")


func _test_line() -> void:
	for row: Array in [[[4, 5], 1], [[7, 8], 1], [[5, 6], 2], [[6, 7], 1], [[3, 4], 0], [[13, 14], 0], [[9, 10, 11, 12], 3], [[7], 0], [[10], 0]]:
		var line := VaultAway.contracts_line(row[0] as Array)
		var last := int(row[0][-1])
		var numbers := ", ".join((row[0] as Array).map(func(n: int) -> String: return str(n)))
		var expected := "Contracts done · %s · rank %d %s" % [numbers, last, VaultGame.contract_title(last)]
		if int(row[1]) == 1:
			expected += " · +1 Prime mark"
		elif int(row[1]) > 1:
			expected += " · +%d Prime marks" % int(row[1])
		_assert_equal(line, expected, "%s -> +%d" % [str(row[0]), int(row[1])])
	_assert_equal(VaultAway.contracts_line([3, 4] as Array[int]), "Contracts done · 3, 4 · rank 4 DEEP HUB", "ranks 3-4 keep the contracts line")


# summary_lines wraps long lines at a space; joining with a space restores the full line.
func _summary(report: Dictionary) -> String:
	return " ".join(VaultAway.summary_lines(report))


func _card_has(game: VaultGame, report: Dictionary, text: String) -> bool:
	for row: Array in game.player_orders.away_summary(report):
		if str(row[0]) == text:
			return str(row[1]) == "reward"
	return false


func _test_replay() -> void:
	var game := _vault(4)
	_assert_true(game.sign_contract(), "fixture: contract 5 signs")
	game.contract_elapsed = 350.0
	_assert_true(game.set_contract_auto(true), "AUTO-SIGN arms")
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_false(report.rolled_back, "nothing rolled back")
	_assert_equal(str(report.stop), "", "no danger stop")
	_assert_variants_equal(report.contracts, [5, 6], "contracts 5 and 6 finished away")
	_assert_equal([game.contracts_done, game.prime_marks_available(), game.prime_expansion, game.prime_broker], [6, 2, 0, 0], "two marks earned, none spent")
	var line := "Contracts done · 5, 6 · rank 6 VAULT PRIME ★2 · +2 Prime marks"
	_assert_true(_summary(report).contains(line), "the summary names +2 (wrapped at its line length): %s" % str(VaultAway.summary_lines(report)))
	_assert_true(_card_has(game, report, line), "the return card shows it in the reward style")
	_dispose(game)
	var later := _vault(6)
	_assert_true(later.sign_contract(), "fixture: contract 7 signs")
	later.contract_elapsed = 350.0
	_assert_true(later.set_contract_auto(true), "AUTO-SIGN arms")
	var turned := later.run_away_catchup(TWELVE_DAYS)
	_assert_variants_equal(turned.contracts, [7, 8], "contracts 7 and 8 finished away (8 runs 300 s)")
	_assert_true(_summary(turned).contains("Contracts done · 7, 8 · rank 8 VAULT PRIME ★4 · +1 Prime mark"), "[7, 8] -> +1: %s" % str(VaultAway.summary_lines(turned)))
	_assert_true(_card_has(later, turned, "Contracts done · 7, 8 · rank 8 VAULT PRIME ★4 · +1 Prime mark"), "the card shows [7, 8] -> +1")
	_assert_equal(later.prime_marks_available(), 3, "rank 8: three marks")
	_dispose(later)


func _test_live_vs_replay() -> void:
	var live := _vault(4, 0, 0)
	var away := _vault(4, 0, 0)
	for game: VaultGame in [live, away]:
		game.contract_auto = true
	var ticks := 4000
	for tick in ticks:
		live._simulation_step(VaultGame.SIMULATION_TICK)
	var report := away.run_away_catchup(ticks)
	_assert_equal(int(report.ran_ticks), ticks, "the replay ran every tick")
	_assert_equal(_prime_state(away), _prime_state(live), "rank, levels and marks match")
	_assert_equal(_contracts_state(away), _contracts_state(live), "contracts state matches")
	_assert_equal([away.food_system.salvage, away.food_system.meals], [live.food_system.salvage, live.food_system.meals], "stock matches")
	_assert_true(live.contracts_done >= 5, "the live vault reached a mark rank (%d)" % live.contracts_done)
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
	var game := _vault(4)
	_assert_true(game.sign_contract(), "fixture: contract 5 signs")
	game.contract_elapsed = 359.5
	_starve(game, 24.0)
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal(str(report.stop), "food", "a hungry crew calls the player back")
	_assert_false(report.rolled_back, "before anyone dies")
	_assert_variants_equal(report.contracts, [5], "contract 5 finished first")
	_assert_equal([game.contracts_done, game.prime_marks_available()], [5, 1], "the mark is kept")
	_assert_true(_summary(report).contains("Contracts done · 5 · rank 5 VAULT PRIME ★1 · +1 Prime mark"), "the stopped summary names it")
	_dispose(game)


func _test_rollback() -> void:
	var game := _vault(5, 0, 1)
	_assert_true(game.sign_contract(), "fixture: contract 6 signs")
	game.contract_elapsed = 350.0
	game.contract_auto = true
	var before := [_prime_state(game), _contracts_state(game), game.food_system.salvage, game.food_system.meals]
	var seen: Array = []
	game.away_progress.connect(func(_ran: int, _credited: int, _day: int) -> void:
		if seen.is_empty() and game.away_active() and game.contracts_done == 6:
			seen.append(game.prime_marks_available())
			# Levels are snapshot state: a change inside the replay must roll back too.
			game.prime_expansion = 1
			game.residents[0].alive = false)
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal(seen.size(), 1, "fixture: contract 6 paid its mark before the death")
	if seen.size() == 1:
		_assert_equal(int(seen[0]), 1, "fixture: one mark was available mid-replay")
	_assert_true(report.rolled_back, "a death rolls the replay back")
	_assert_variants_equal([_prime_state(game), _contracts_state(game), game.food_system.salvage, game.food_system.meals], before, "rank, levels, marks and stock restored exactly")
	_assert_equal((report.contracts as Array).size(), 0, "the report names no contract")
	for text: String in VaultAway.summary_lines(report):
		_assert_false(text.contains("Prime mark"), "no Prime mark line after a rollback: %s" % text)
	for row: Array in game.player_orders.away_summary(report):
		_assert_false(str(row[0]).contains("Prime mark"), "no Prime mark row on the card after a rollback")
	_dispose(game)


func _test_no_buy_away() -> void:
	var game := _vault(8)
	game.away_ticks_per_frame = 1
	_assert_true(game.start_away_catchup(400), "fixture: the replay starts")
	_assert_true(game.away_active(), "fixture: away")
	_assert_false(game.buy_prime("expansion"), "EXPANSION refused while away")
	_assert_false(game.buy_prime("broker"), "BROKER refused while away")
	_assert_equal([game.prime_expansion, game.prime_broker], [0, 0], "no level")
	_assert_false(game.player_orders.is_prime_works_open(), "the modal is closed while away")
	game.player_orders.show_prime_works(true)
	_assert_false(game.player_orders.is_prime_works_open(), "and refuses to open while away")
	while game.away_active():
		game._run_away_tick()
	_assert_equal([game.prime_expansion, game.prime_broker, game.prime_marks_available()], [0, 0, 3], "nothing bought by itself in the replay")
	_assert_true(game.buy_prime("broker"), "back: buying works again")
	_dispose(game)


func _test_credit() -> void:
	var control := _vault(4)
	var game := _vault(13, 3, 3)
	for row: Array in [[100, 10], [5000, 3600], [4800, 90000]]:
		_assert_true(control.start_away_catchup(int(row[0]), int(row[1])), "control starts")
		_assert_true(game.start_away_catchup(int(row[0]), int(row[1])), "upgraded vault starts")
		_assert_equal([int(game._away_report.credited_ticks), bool(game._away_report.capped)], [int(control._away_report.credited_ticks), bool(control._away_report.capped)], "credit for %d ticks / %d s is unchanged" % [int(row[0]), int(row[1])])
		for runner: VaultGame in [control, game]:
			runner._finish_away_catchup()
			runner.apply_snapshot(runner._away_backup)
	_dispose(control)
	_dispose(game)
