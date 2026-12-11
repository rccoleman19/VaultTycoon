extends "res://tests/contracts_base.gd"

# Salvage Contracts core: unlock, price/meal/duration tables, the sign gate and its boundaries,
# payment and payoff exactly once, payday, rank titles, the 999 ceiling and auto-sign.


func _run() -> void:
	_run_case("unlock needs keep running, the Annex and every Deep Wing stage", _test_unlock)
	_run_case("price table 1..12, the 6000 ceiling, 20 meals and the duration table", _test_tables)
	_run_case("gate boundaries: salvage floor, meal floor, blueprints, hunger, in priority order", _test_gate)
	_run_case("manual sign is refused while away, ended or active; auto signs in the replay", _test_sign_refusals)
	_run_case("signing pays salvage and meals exactly once and starts the clock", _test_payment)
	_run_case("completion lands on the exact 0.1 s tick, once, for each duration", _test_completion_tick)
	_run_case("payday: +10 mood for the living only, capped at 100", _test_payday)
	_run_case("rank titles 0..6 and 999; the done status and slot suffix", _test_titles)
	_run_case("done 999 never signs", _test_ceiling)
	_run_case("auto-sign chains on the completion tick and signs from idle; off never signs", _test_auto)
	_run_case("an ended vault keeps its contract but nothing advances", _test_ended)
	_finish_suite("CONTRACTS")


func _test_unlock() -> void:
	var pre := _pre_win()
	_assert_false(pre.contracts_unlocked(), "pre-win: closed")
	_assert_equal(pre.contract_signable(), "closed", "pre-win: the gate is closed")
	pre.food_system.salvage = 5000
	pre.food_system.meals = 500
	_assert_false(pre.sign_contract(), "pre-win: no sign")
	_dispose(pre)
	var won := _won()
	_assert_false(won.contracts_unlocked(), "the win panel alone does not open contracts")
	_dispose(won)
	var running := _running()
	_assert_false(running.contracts_unlocked(), "keep running without the Annex: closed")
	_dispose(running)
	var annex := _annex_open()
	for stage in annex.deep_wing_stages():
		annex.deep_wing_stage = stage
		_assert_false(annex.contracts_unlocked(), "Deep Wing stage %d of %d: closed" % [stage, annex.deep_wing_stages()])
		_signable(annex)
		_assert_false(annex.sign_contract(), "Deep Wing stage %d: no sign" % stage)
		annex.contract_auto = true
		annex._advance_contracts(1.0)
		_assert_false(annex.contract_active, "Deep Wing stage %d: auto never signs" % stage)
		annex.contract_auto = false
	_assert_false(annex.set_contract_auto(true), "AUTO-SIGN cannot arm before the unlock")
	_dispose(annex)
	var game := _unlocked()
	_assert_true(game.contracts_unlocked(), "every stage done: open")
	game.annex_done = false
	_assert_false(game.contracts_unlocked(), "the Annex flag is part of the unlock")
	game.annex_done = true
	game.keep_running = false
	_assert_false(game.contracts_unlocked(), "keep running is part of the unlock")
	game.keep_running = true
	_dispose(game)


func _test_tables() -> void:
	for n in range(1, 13):
		_assert_equal(VaultGame.contract_salvage(n), PRICES[n - 1], "contract %d costs %d salvage" % [n, PRICES[n - 1]])
	_assert_equal(VaultGame.contract_salvage(19), 5720, "contract 19: 2120 + 400*9")
	_assert_equal(VaultGame.contract_salvage(20), 6000, "contract 20 reaches the 6000 ceiling")
	_assert_equal(VaultGame.contract_salvage(21), 6000, "contract 21 stays at 6000")
	_assert_equal(VaultGame.contract_salvage(999), 6000, "contract 999 stays at 6000")
	_assert_equal(VaultGame.CONTRACT_MEALS, 20, "every contract takes 20 meals")
	for row: Array in [[1, 240.0], [2, 300.0], [3, 360.0], [4, 360.0], [12, 360.0], [999, 360.0]]:
		_assert_approximately(VaultGame.contract_seconds(int(row[0])), float(row[1]), 0.0001, "contract %d runs %d s" % [int(row[0]), int(row[1])])
	_assert_equal([VaultGame.CONTRACT_SALVAGE_FLOOR, VaultGame.CONTRACT_SLOT_RANKS, VaultGame.CONTRACT_MAX_DONE], [64, 4, 999], "floor 64, 4 slot ranks, 999 max")
	_assert_approximately(VaultGame.CONTRACT_PAYDAY_MOOD, 10.0, 0.0001, "payday is +10 mood")


func _test_gate() -> void:
	var game := _unlocked()
	var floor := game.contract_meals_floor()
	_assert_equal(floor, 20 + maxi(game.annex_reserve, game.get_alive_count()), "the meal floor is 20 + max(reserve, living)")
	for n: int in [1, 2, 3, 11, 20]:
		game.contracts_done = n - 1
		_stock(game, VaultGame.contract_salvage(n) + 64, floor)
		_assert_equal(game.contract_signable(), "", "contract %d: S+64 salvage and the exact meal floor pass" % n)
		_stock(game, VaultGame.contract_salvage(n) + 63, floor)
		_assert_equal(game.contract_signable(), "salvage", "contract %d: S+63 refuses on salvage" % n)
	game.contracts_done = 2
	var price := VaultGame.contract_salvage(3)
	_stock(game, price + 64, floor - 1)
	_assert_equal(game.contract_signable(), "meals", "one meal under the floor refuses on meals")
	_assert_false(game.sign_contract(), "and the sign is refused")
	# The floor follows the living crew when they outnumber the reserve.
	var extra := game.get_alive_count()
	while game.get_alive_count() <= game.annex_reserve:
		extra += 1
		_add_recruit(game, 100 + extra, "Test%d" % extra)
	_assert_true(game.get_alive_count() > game.annex_reserve, "fixture: more living crew than the reserve")
	floor = game.contract_meals_floor()
	_assert_equal(floor, 20 + game.get_alive_count(), "the floor counts the living crew")
	_stock(game, price + 64, floor - 1)
	_assert_equal(game.contract_signable(), "meals", "living crew: one under refuses")
	_stock(game, price + 64, floor)
	_assert_equal(game.contract_signable(), "", "living crew: the exact floor passes")
	# A dead resident does not raise the floor.
	game.residents[0].alive = false
	_assert_equal(game.contract_meals_floor(), floor - 1, "the dead are not counted")
	game.residents[0].alive = true
	# Blueprint, then hunger; salvage outranks meals outranks blueprint outranks hunger.
	_stock(game, price + 64, floor)
	var blueprint := _reclaimer(game, false)
	_assert_equal(game.contract_signable(), "blueprint", "an unbuilt blueprint refuses")
	_assert_false(game.sign_contract(), "no sign with a blueprint up")
	game.residents[1].needs.food = VaultGame.ANNEX_HUNGRY_FOOD - 1.0
	_assert_equal(game.contract_signable(), "blueprint", "blueprint outranks hunger")
	_stock(game, price + 64, floor - 1)
	_assert_equal(game.contract_signable(), "meals", "meals outrank blueprint")
	_stock(game, price + 63, floor - 1)
	_assert_equal(game.contract_signable(), "salvage", "salvage outranks everything")
	game.buildings.erase(blueprint)
	blueprint.free()
	_stock(game, price + 64, floor)
	_assert_equal(game.contract_signable(), "hungry", "a hungry resident refuses")
	_assert_false(game.sign_contract(), "no sign while someone is hungry")
	game.residents[1].needs.food = VaultGame.ANNEX_HUNGRY_FOOD
	_assert_equal(game.contract_signable(), "", "at the hunger line it passes")
	game.residents[1].needs.food = 0.0
	game.residents[1].alive = false
	_assert_equal(game.contract_signable(), "", "a dead resident is not hungry")
	_dispose(game)


func _test_sign_refusals() -> void:
	var game := _unlocked()
	_signable(game)
	game._away_running = true
	_assert_false(game.sign_contract(), "manual sign is refused while away")
	_assert_false(game.set_contract_auto(true), "AUTO-SIGN cannot change while away")
	game._away_running = false
	_assert_false(game.contract_active, "nothing signed")
	_assert_true(game.sign_contract(), "the same vault signs once back")
	_assert_false(game.sign_contract(), "an active contract refuses a second")
	_assert_equal(game.contract_signable(), "closed", "active: the gate is closed")
	_dispose(game)
	var ended := _unlocked()
	_signable(ended)
	ended._finish_loss()
	_assert_true(ended.ended, "fixture: the kept vault ended")
	_assert_false(ended.sign_contract(), "an ended vault signs nothing")
	_dispose(ended)
	# Auto signs inside a real replay.
	var away := _unlocked()
	_signable(away)
	_assert_true(away.set_contract_auto(true), "AUTO-SIGN arms")
	var report := away.run_away_catchup(20)
	_assert_false(report.rolled_back, "nothing rolled back")
	_assert_true(away.contract_active, "auto signed contract 1 during the replay")
	_dispose(away)


func _test_payment() -> void:
	var game := _unlocked()
	game.contracts_done = 2
	_signable(game)
	var salvage := game.food_system.salvage
	var meals := game.food_system.meals
	_assert_true(game.sign_contract(), "contract 3 signs")
	_assert_equal([game.food_system.salvage, game.food_system.meals], [salvage - 340, meals - 20], "it pays 340 salvage and 20 meals now")
	_assert_equal(game.status_message, "CONTRACT 3 signed: 340 salvage, 20 meals, back in 6:00.", "the sign status")
	_assert_true(game.contract_active and game.contract_elapsed == 0.0, "the clock starts at 0")
	for step in 3599:
		game._advance_contracts(0.1)
	_assert_equal([game.food_system.salvage, game.food_system.meals], [salvage - 340, meals - 20], "running costs nothing more")
	game._advance_contracts(0.1)
	_assert_equal([game.contracts_done, game.food_system.salvage, game.food_system.meals], [3, salvage - 340, meals - 20], "the payoff pays no stock back and charges nothing more")
	_dispose(game)
	var first := _unlocked()
	_signable(first)
	_assert_true(first.sign_contract(), "contract 1 signs")
	_assert_equal(first.status_message, "CONTRACT 1 signed: 200 salvage, 20 meals, back in 4:00.", "contract 1 status reads 4:00")
	_dispose(first)


func _test_completion_tick() -> void:
	for row: Array in [[0, 2400], [1, 3000], [2, 3600], [9, 3000]]:
		var game := _unlocked()
		game.contracts_done = int(row[0])
		_signable(game)
		_assert_true(game.sign_contract(), "fixture: contract %d signs" % (int(row[0]) + 1))
		var target := int(row[0]) + 1
		var steps := _steps_until(game, func() -> bool: return game.contracts_done == target, 4000)
		_assert_equal(steps, int(row[1]), "contract %d completes on step %d of 0.1 s" % [target, int(row[1])])
		_assert_false(game.contract_active, "and is idle")
		for extra in 50:
			game._advance_contracts(0.1)
		_assert_equal(game.contracts_done, target, "contract %d pays once" % target)
		_dispose(game)
	# The real keep-running tick drives it too.
	var live := _unlocked()
	_signable(live)
	_assert_true(live.sign_contract(), "fixture: contract 1 signs")
	for step in 2399:
		live._advance_keep_running(0.1)
	_assert_equal([live.contracts_done, live.contract_active], [0, true], "the keep-running tick: not done at 239.9 s")
	live._advance_keep_running(0.1)
	_assert_equal([live.contracts_done, live.contract_active], [1, false], "the keep-running tick: done at 240.0 s")
	_dispose(live)


func _test_payday() -> void:
	var game := _unlocked()
	_signable(game)
	var moods: Array[float] = [50.0, 95.0, 100.0, 0.0]
	for index in game.residents.size():
		game.residents[index].needs.mood = moods[index % moods.size()]
	var dead: VaultResident = game.residents[game.residents.size() - 1]
	dead.alive = false
	dead.needs.mood = 20.0
	_assert_true(game.sign_contract(), "fixture: contract 1 signs")
	game.contract_elapsed = 239.95
	game._advance_contracts(0.1)
	_assert_equal(game.contracts_done, 1, "fixture: contract 1 done")
	for index in game.residents.size():
		var resident: VaultResident = game.residents[index]
		if resident == dead:
			_assert_approximately(resident.needs.mood, 20.0, 0.0001, "the dead get nothing")
		else:
			_assert_approximately(resident.needs.mood, minf(100.0, moods[index % moods.size()] + 10.0), 0.0001, "%s gets +10 capped at 100" % resident.resident_name)
	_dispose(game)


func _test_titles() -> void:
	var titles := ["CONTRACTS OPEN", "SCRAP POST", "SALVAGE DEPOT", "RELAY STATION", "DEEP HUB", "VAULT PRIME ★1", "VAULT PRIME ★2"]
	for rank in titles.size():
		_assert_equal(VaultGame.contract_title(rank), titles[rank], "rank %d is %s" % [rank, titles[rank]])
	_assert_equal(VaultGame.contract_title(999), "VAULT PRIME ★995", "rank 999 is VAULT PRIME ★995")
	for row: Array in [[0, "CONTRACT 1 DONE · rank 1 SCRAP POST · payday +10 mood · +1 Reclaimer slot"], [3, "CONTRACT 4 DONE · rank 4 DEEP HUB · payday +10 mood · +1 Reclaimer slot"], [4, "CONTRACT 5 DONE · rank 5 VAULT PRIME ★1 · payday +10 mood · +1 Prime mark"]]:
		var game := _unlocked()
		game.contracts_done = int(row[0])
		_signable(game)
		_assert_true(game.sign_contract(), "fixture: contract %d signs" % (int(row[0]) + 1))
		game.contract_elapsed = VaultGame.contract_seconds(game.contract_number()) - 0.05
		game._advance_contracts(0.1)
		_assert_equal(game.status_message, str(row[1]), "the done status")
		_dispose(game)


func _test_ceiling() -> void:
	var game := _unlocked()
	game.contracts_done = 998
	_signable(game)
	_assert_true(game.sign_contract(), "contract 999 signs")
	game.contract_elapsed = 359.95
	game._advance_contracts(0.1)
	_assert_equal(game.contracts_done, 999, "done reaches 999")
	_signable(game)
	_assert_equal(game.contract_signable(), "closed", "done 999: closed")
	_assert_false(game.sign_contract(), "done 999 never signs")
	game.contract_auto = true
	game._advance_contracts(1.0)
	_assert_false(game.contract_active, "auto never signs at 999")
	_dispose(game)


func _test_auto() -> void:
	var game := _unlocked()
	_stock(game, 5000, 500)
	_assert_true(game.set_contract_auto(true), "AUTO-SIGN arms")
	game._advance_contracts(0.1)
	_assert_true(game.contract_active and game.contract_number() == 1, "auto signs contract 1 from idle")
	_assert_approximately(game.contract_elapsed, 0.0, 0.0001, "the sign tick adds no time")
	var steps := _steps_until(game, func() -> bool: return game.contracts_done == 1, 3000)
	_assert_equal(steps, 2400, "contract 1 completes on its tick")
	_assert_true(game.contract_active and game.contract_number() == 2, "and contract 2 is signed on the same tick")
	_assert_equal(game.food_system.salvage, 5000 - 200 - 260, "both were paid once")
	# Short stock: auto waits, then signs from idle as soon as the gate opens.
	game.contract_elapsed = 299.95
	_stock(game, 0, 500)
	game._advance_contracts(0.1)
	_assert_equal([game.contracts_done, game.contract_active], [2, false], "short: auto waits idle")
	for step in 20:
		game._advance_contracts(0.1)
	_assert_false(game.contract_active, "still idle while short")
	game.food_system.salvage = 340 + 64
	game._advance_contracts(0.1)
	_assert_true(game.contract_active, "auto signs from idle once the gate opens")
	_assert_equal(game.food_system.salvage, 64, "keeping exactly 64")
	_dispose(game)
	var off := _unlocked()
	_stock(off, 50000, 5000)
	for step in 3000:
		off._advance_contracts(0.1)
	_assert_equal([off.contracts_done, off.contract_active, off.food_system.salvage], [0, false, 50000], "auto off never signs")
	_dispose(off)


func _test_ended() -> void:
	var game := _unlocked()
	_signable(game)
	_assert_true(game.sign_contract(), "fixture: contract 1 signs")
	game.contract_elapsed = 100.0
	game._finish_loss()
	game._advance_contracts(500.0)
	_assert_equal([game.contracts_done, game.contract_active, snappedf(game.contract_elapsed, 0.01)], [0, true, 100.0], "an ended vault holds its contract")
	_dispose(game)
