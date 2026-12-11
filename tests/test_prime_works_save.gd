extends "res://tests/prime_works_base.gd"

# The "prime_works" save key: written only with a level > 0, round trips (also ended and mid-contract
# past the QUICK TURN duration), absent at zero levels with old bytes unchanged, keyless LOAD resets,
# every malformed variant refused, and the LOAD Reclaimer cap from the incoming keys only.

# test_contracts_save.gd's b642fc40 fixture md5 (same _unlocked fixture): zero levels keep it.
const BASE_UNLOCKED_MD5 := "02bfe02ada4a18af6d5d8bc58e5d043f"
const KEY := "prime_works"


func _run() -> void:
	_run_case("the key is written only with a level > 0 while kept running (ended too)", _test_written)
	_run_case("round trips: EXPANSION only, BROKER only, both 3, ended", _test_round_trips)
	_run_case("mid-contract past the QUICK TURN duration: valid, completes once on the next tick, not on LOAD", _test_mid_contract)
	_run_case("zero levels: no key, old bytes unchanged; keyless LOAD resets levels", _test_absent)
	_run_case("malformed keys are refused atomically", _test_malformed)
	_run_case("the LOAD Reclaimer cap reads the incoming EXPANSION, never live state", _test_reclaimer_cap)
	_finish_suite("PRIME WORKS SAVE")


func _key(game: VaultGame) -> Variant:
	return game.create_snapshot().get(KEY)


func _round_trip(game: VaultGame, label: String) -> VaultGame:
	var snapshot := _round(game.create_snapshot())
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(snapshot.duplicate(true)), "%s: loads" % label)
	_assert_equal(_prime_state(loaded), _prime_state(game), "%s: rank, levels and marks restored" % label)
	_assert_equal(_contracts_state(loaded), _contracts_state(game), "%s: contracts restored" % label)
	_assert_variants_equal(_round(loaded.create_snapshot()).get(KEY), snapshot.get(KEY), "%s: re-saves the same key" % label)
	return loaded


func _test_written() -> void:
	var pre := _pre_win()
	_assert_false(pre.create_snapshot().has(KEY), "pre-win: no key")
	_dispose(pre)
	var game := _prime(13)
	_assert_equal(_key(game), null, "rank 13 with zero levels: no key")
	_assert_true(game.buy_prime("expansion"), "EXPANSION 1")
	_assert_variants_equal(_key(game), {"version": 1, "expansion": 1, "broker": 0}, "EXPANSION 1 writes the key")
	_assert_true(game.buy_prime("broker"), "BROKER 1")
	_assert_variants_equal(_key(game), {"version": 1, "expansion": 1, "broker": 1}, "both levels")
	var keys: Array = game.create_snapshot()[KEY].keys()
	keys.sort()
	_assert_variants_equal(keys, ["broker", "expansion", "version"], "never marks or QUICK TURN")
	_dispose(game)


func _lose(game: VaultGame) -> void:
	for resident: VaultResident in game.residents:
		resident.needs.food = 0.0
		resident.alive = false
	game.step_simulation(0.2)
	_assert_true(game.ended and game.outcome == "loss", "fixture: the kept vault is lost")


func _test_round_trips() -> void:
	var expansion := _prime(9, 2, 0)
	_dispose(_round_trip(expansion, "EXPANSION only"))
	_dispose(expansion)
	var broker := _prime(6, 0, 2)
	_dispose(_round_trip(broker, "BROKER only"))
	_dispose(broker)
	var both := _prime(13, 3, 3)
	var loaded := _round_trip(both, "both 3")
	_assert_true(loaded.prime_works_complete(), "both 3: still complete")
	_assert_equal(loaded.reclaimer_cap(), 11, "both 3: cap 11")
	_dispose(loaded)
	_lose(both)
	_assert_variants_equal(_key(both), {"version": 1, "expansion": 3, "broker": 3}, "an ended vault still writes the key")
	var ended := _round_trip(both, "ended")
	_assert_true(ended.ended, "it is still ended")
	_assert_false(ended.buy_prime("expansion"), "nothing buys on an ended vault")
	_dispose(ended)
	_dispose(both)


func _test_mid_contract() -> void:
	var game := _prime(7, 1, 1)
	_signable_now(game)
	_assert_true(game.sign_contract(), "fixture: contract 8 signs (300 s)")
	game.contract_elapsed = 320.0
	for resident: VaultResident in game.residents:
		resident.needs.mood = 50.0
	var stock := [game.food_system.salvage, game.food_system.meals]
	var snapshot := _round(game.create_snapshot())
	_dispose(game)
	_assert_equal(int(snapshot[VaultGame.CONTRACTS_KEY].elapsed), 3200, "the writer keeps 320.0 s (clamped only to the base 360 s)")
	var loaded := _spawn_game()
	for attempt in 2:
		_assert_true(loaded.apply_snapshot(snapshot.duplicate(true)), "load %d: elapsed above the effective duration is valid" % (attempt + 1))
		_assert_equal(_contracts_state(loaded), [7, true, 320.0, false], "load %d: not completed on LOAD" % (attempt + 1))
		_assert_equal([loaded.food_system.salvage, loaded.food_system.meals], stock, "load %d: nothing paid or charged" % (attempt + 1))
		_assert_approximately(loaded.residents[0].needs.mood, 50.0, 0.0001, "load %d: no payday on LOAD" % (attempt + 1))
		_assert_equal([loaded.prime_expansion, loaded.prime_broker], [1, 1], "load %d: levels restored" % (attempt + 1))
		loaded._advance_contracts(0.1)
		_assert_equal([loaded.contracts_done, loaded.contract_active], [8, false], "load %d: completes on the next tick" % (attempt + 1))
		_assert_approximately(loaded.residents[0].needs.mood, 60.0, 0.5, "load %d: one payday" % (attempt + 1))
		for step in 50:
			loaded._advance_contracts(0.1)
		_assert_equal([loaded.contracts_done, loaded.food_system.salvage], [8, stock[0]], "load %d: exactly once" % (attempt + 1))
	_dispose(loaded)
	# The validator bound is the base 360 s for contract 8, not the effective 300 s.
	var base := _prime(7)
	_signable_now(base)
	_assert_true(base.sign_contract(), "fixture: contract 8 signs")
	var active := base.create_snapshot()
	_dispose(base)
	_accepted(active, "contract 8 elapsed 3599", func(s: Dictionary) -> void: s[VaultGame.CONTRACTS_KEY]["elapsed"] = 3599)
	_refused(active, "contract 8 elapsed 3600", func(s: Dictionary) -> void: s[VaultGame.CONTRACTS_KEY]["elapsed"] = 3600)
	var late := _prime(13)
	_signable_now(late)
	_assert_true(late.sign_contract(), "fixture: contract 14 signs (180 s)")
	late.contract_elapsed = 359.99
	_assert_equal(int(late.create_snapshot()[VaultGame.CONTRACTS_KEY].elapsed), 3599, "the writer clamp stays on the base duration")
	_dispose(late)


func _test_absent() -> void:
	var game := _unlocked()
	var snapshot := game.create_snapshot()
	_assert_false(snapshot.has(KEY), "an unlocked idle save has no key")
	_assert_equal(JSON.stringify(snapshot, "", true).md5_text(), BASE_UNLOCKED_MD5, "byte-identical to b642fc40 / 75c2ff84")
	game.contracts_done = 12
	_signable_now(game)
	_assert_true(game.sign_contract(), "fixture: contract 13 signs")
	var ranked := game.create_snapshot()
	_assert_false(ranked.has(KEY), "rank 12 mid-contract with zero levels: still no key")
	var again := _spawn_game()
	_assert_true(again.apply_snapshot(_round(ranked)), "a pre-slice rank-12 save loads")
	_assert_equal([again.prime_expansion, again.prime_broker, again.prime_marks_available()], [0, 0, 6], "levels 0, all six marks unspent")
	_assert_equal(JSON.stringify(_round(again.create_snapshot())), JSON.stringify(_round(ranked)), "and re-saves byte-identical")
	_dispose(again)
	var busy := _prime(13, 3, 2)
	_assert_true(busy.apply_snapshot(_round(snapshot)), "a keyless save loads over an upgraded vault")
	_assert_equal([busy.prime_expansion, busy.prime_broker], [0, 0], "levels reset")
	_dispose(busy)
	var fresh := _spawn_game()
	fresh.begin_shift()
	_assert_false(fresh.create_snapshot().has(KEY), "a fresh wing has no key")
	_dispose(fresh)
	# New game resets the levels too.
	var renewed := _prime(13, 3, 3)
	renewed.new_game()
	_assert_equal([renewed.prime_expansion, renewed.prime_broker], [0, 0], "new game resets levels")
	_dispose(renewed)
	_dispose(game)


func _refused(base: Dictionary, label: String, mutate: Callable) -> void:
	var snapshot := _round(base)
	mutate.call(snapshot)
	var live := _prime(13, 2, 1)
	var before := [live.residents.size(), live.buildings.size(), live.contracts_done, live.prime_expansion, live.prime_broker]
	_assert_false(live.apply_snapshot(snapshot), "%s: LOAD refuses it" % label)
	_assert_variants_equal(before, [live.residents.size(), live.buildings.size(), live.contracts_done, live.prime_expansion, live.prime_broker], "%s: the live vault is untouched" % label)
	_dispose(live)


func _accepted(base: Dictionary, label: String, mutate: Callable) -> void:
	var snapshot := _round(base)
	mutate.call(snapshot)
	var live := _spawn_game()
	_assert_true(live.apply_snapshot(snapshot), "%s: LOAD accepts it" % label)
	_dispose(live)


func _test_malformed() -> void:
	var game := _prime(9, 2, 1)
	var good := game.create_snapshot()
	_dispose(game)
	_accepted(good, "control: done 9, 2 + 1", func(_s: Dictionary) -> void: pass)
	_accepted(good, "spent = earned (2 + 2 at done 9)", func(s: Dictionary) -> void: s[KEY]["broker"] = 2)
	_refused(good, "spent > earned (3 + 2 at done 9)", func(s: Dictionary) -> void:
		s[KEY]["expansion"] = 3
		s[KEY]["broker"] = 2)
	_refused(good, "spent > earned after lowering done", func(s: Dictionary) -> void: s[VaultGame.CONTRACTS_KEY]["done"] = 6)
	_refused(good, "no contracts key", func(s: Dictionary) -> void: s.erase(VaultGame.CONTRACTS_KEY))
	_refused(good, "zero levels without a contracts key", func(s: Dictionary) -> void:
		s[KEY]["expansion"] = 0
		s[KEY]["broker"] = 0
		s.erase(VaultGame.CONTRACTS_KEY))
	_accepted(good, "control: zero levels with the contracts key", func(s: Dictionary) -> void:
		s[KEY]["expansion"] = 0
		s[KEY]["broker"] = 0)
	_refused(good, "a broken contracts key", func(s: Dictionary) -> void: s[VaultGame.CONTRACTS_KEY]["version"] = 2)
	_refused(good, "version 2", func(s: Dictionary) -> void: s[KEY]["version"] = 2)
	_refused(good, "version 0", func(s: Dictionary) -> void: s[KEY]["version"] = 0)
	_refused(good, "level -1", func(s: Dictionary) -> void: s[KEY]["broker"] = -1)
	_refused(good, "level 4", func(s: Dictionary) -> void: s[KEY]["expansion"] = 4)
	_refused(good, "level as bool", func(s: Dictionary) -> void: s[KEY]["broker"] = true)
	_refused(good, "level 1.5", func(s: Dictionary) -> void: s[KEY]["expansion"] = 1.5)
	_refused(good, "level as text", func(s: Dictionary) -> void: s[KEY]["expansion"] = "2")
	_refused(good, "version as text", func(s: Dictionary) -> void: s[KEY]["version"] = "1")
	_refused(good, "an extra key", func(s: Dictionary) -> void: s[KEY]["marks"] = 3)
	_refused(good, "a missing key", func(s: Dictionary) -> void: s[KEY].erase("broker"))
	_refused(good, "a renamed key", func(s: Dictionary) -> void:
		s[KEY].erase("broker")
		s[KEY]["brokers"] = 1)
	_refused(good, "not a dictionary", func(s: Dictionary) -> void: s[KEY] = [1, 2, 1])
	_refused(good, "no keep_running", func(s: Dictionary) -> void: s.erase(VaultGame.KEEP_RUNNING_KEY))


func _nine_reclaimers(done: int, expansion: int) -> Dictionary:
	var game := _prime(done, expansion, 0, 500)
	for index in 9:
		_reclaimer(game)
	for index in 4:
		_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	var snapshot := game.create_snapshot()
	_dispose(game)
	return snapshot


func _test_reclaimer_cap() -> void:
	var nine := _nine_reclaimers(5, 1)
	_accepted(nine, "nine Reclaimers with EXPANSION 1", func(_s: Dictionary) -> void: pass)
	_refused(nine, "nine Reclaimers with EXPANSION 0 in the key", func(s: Dictionary) -> void: s[KEY]["expansion"] = 0)
	_refused(nine, "nine Reclaimers without the key", func(s: Dictionary) -> void: s.erase(KEY))
	_refused(nine, "a malformed key does not lend its EXPANSION", func(s: Dictionary) -> void: s[KEY]["broker"] = true)
	# Live EXPANSION 3 never lends slots to an incoming EXPANSION-0 save.
	var live := _prime(13, 3, 3)
	var stripped := _round(nine)
	stripped.erase(KEY)
	_assert_false(live.apply_snapshot(stripped), "a live EXPANSION 3 vault still refuses nine without the key")
	_assert_equal([live.prime_expansion, live.prime_broker, live.contracts_done], [3, 3, 13], "and keeps its own levels")
	_dispose(live)
	var low := _unlocked()
	_assert_true(low.apply_snapshot(_round(nine)), "a zero-level live vault loads the EXPANSION 1 save")
	_assert_equal([low.prime_expansion, low.get_reclaimer_count()], [1, 9], "with EXPANSION 1 and nine Reclaimers")
	_dispose(low)
	var eleven := _prime(13, 3, 0, 500)
	for index in 11:
		_reclaimer(eleven)
	var full := eleven.create_snapshot()
	_dispose(eleven)
	_accepted(full, "eleven Reclaimers with EXPANSION 3", func(_s: Dictionary) -> void: pass)
	_refused(full, "eleven Reclaimers with EXPANSION 2", func(s: Dictionary) -> void: s[KEY]["expansion"] = 2)
