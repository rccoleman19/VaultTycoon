extends "res://tests/contracts_base.gd"

# The "contracts" save key: written only when it carries something, round trips (idle, mid-timer,
# auto, ended), every malformed variant refused, the LOAD Reclaimer cap from the incoming key, LOAD
# never charging, paying or auto-signing, and saves without the key byte-identical to b642fc40.

# md5 of JSON.stringify(create_snapshot(), "", true) for this suite's unlocked idle fixture, measured
# on b642fc40 (the same fixture built there), then again after 40 s of keep running with no input.
const BASE_UNLOCKED_MD5 := "02bfe02ada4a18af6d5d8bc58e5d043f"
const BASE_UNLOCKED_LATER_MD5 := "fd52b238f3a358e099cfeda11d61a721"


func _run() -> void:
	_run_case("the key is written only when done > 0, active or auto, and only while kept running", _test_written)
	_run_case("round trips: idle rank, mid-timer, auto on, ended vault", _test_round_trips)
	_run_case("malformed keys and missing prerequisites are refused", _test_malformed)
	_run_case("six Reclaimers load only with done >= 2 in the incoming key", _test_reclaimer_cap)
	_run_case("LOAD mid-timer neither pays, charges, duplicates nor auto-signs", _test_mid_timer)
	_run_case("saves without the key keep b642fc40's bytes", _test_untouched_bytes)
	_finish_suite("CONTRACTS SAVE")


func _key(game: VaultGame) -> Variant:
	return game.create_snapshot().get(VaultGame.CONTRACTS_KEY)


func _test_written() -> void:
	var pre := _pre_win()
	_assert_false(pre.create_snapshot().has(VaultGame.CONTRACTS_KEY), "pre-win: no key")
	_dispose(pre)
	var game := _unlocked()
	_assert_equal(_key(game), null, "unlocked at defaults: no key")
	game.contract_auto = true
	_assert_variants_equal(_key(game), {"version": 1, "done": 0, "active": false, "elapsed": 0, "auto": true}, "auto alone writes the key")
	game.contract_auto = false
	_signable(game)
	_assert_true(game.sign_contract(), "fixture: contract 1 signs")
	game.contract_elapsed = 12.34
	_assert_variants_equal(_key(game), {"version": 1, "done": 0, "active": true, "elapsed": 123, "auto": false}, "active writes elapsed in tenths")
	game.contract_elapsed = 239.99
	_assert_equal(int(_key(game).elapsed), 2399, "elapsed never rounds up to D*10")
	game.contract_elapsed = 239.95
	game._advance_contracts(0.1)
	_assert_variants_equal(_key(game), {"version": 1, "done": 1, "active": false, "elapsed": 0, "auto": false}, "done 1 idle writes the key with elapsed 0")
	_dispose(game)


func _round_trip(game: VaultGame, label: String) -> VaultGame:
	var snapshot := _round(game.create_snapshot())
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(snapshot.duplicate(true)), "%s: loads" % label)
	_assert_equal(_contracts_state(loaded), _contracts_state(game), "%s: contracts restored" % label)
	_assert_variants_equal(_round(loaded.create_snapshot()).get(VaultGame.CONTRACTS_KEY), snapshot.get(VaultGame.CONTRACTS_KEY), "%s: re-saves the same key" % label)
	return loaded


func _test_round_trips() -> void:
	var game := _unlocked()
	game.contracts_done = 3
	_dispose(_round_trip(game, "idle rank 3"))
	game.contract_auto = true
	_dispose(_round_trip(game, "idle rank 3 with auto"))
	_signable(game)
	_assert_true(game.sign_contract(), "fixture: contract 4 signs")
	game.contract_elapsed = 123.4
	var loaded := _round_trip(game, "mid-timer")
	_assert_approximately(loaded.contract_elapsed, 123.4, 0.0001, "elapsed restores from tenths")
	_dispose(loaded)
	game.user_paused = false
	for resident: VaultResident in game.residents:
		resident.needs.food = 0.0
		resident.alive = false
	game.step_simulation(0.2)
	_assert_true(game.ended and game.outcome == "loss", "fixture: the kept vault is lost")
	game.contract_elapsed = 123.4
	var ended := _round_trip(game, "ended vault with an active contract")
	_assert_true(ended.ended, "it is still ended")
	ended._advance_contracts(500.0)
	_assert_equal(_contracts_state(ended), _contracts_state(game), "the ended load does not advance")
	_dispose(ended)
	_dispose(game)
	var top := _unlocked()
	top.contracts_done = 999
	_dispose(_round_trip(top, "done 999"))
	_dispose(top)


func _refused(base: Dictionary, label: String, mutate: Callable) -> void:
	var snapshot := _round(base)
	mutate.call(snapshot)
	var live := _spawn_game()
	live.begin_shift()
	var before := [live.residents.size(), live.buildings.size(), live.keep_running, live.contracts_done]
	_assert_false(live.apply_snapshot(snapshot), "%s: LOAD refuses it" % label)
	_assert_variants_equal(before, [live.residents.size(), live.buildings.size(), live.keep_running, live.contracts_done], "%s: the live vault is untouched" % label)
	_dispose(live)


func _accepted(base: Dictionary, label: String, mutate: Callable) -> void:
	var snapshot := _round(base)
	mutate.call(snapshot)
	var live := _spawn_game()
	_assert_true(live.apply_snapshot(snapshot), "%s: LOAD accepts it" % label)
	_dispose(live)


func _test_malformed() -> void:
	var game := _unlocked()
	game.contracts_done = 2
	game.contract_auto = true
	var idle := game.create_snapshot()
	_signable(game)
	_assert_true(game.sign_contract(), "fixture: contract 3 signs")
	game.contract_elapsed = 100.0
	var active := game.create_snapshot()
	_dispose(game)
	var key := VaultGame.CONTRACTS_KEY
	_accepted(active, "control: the active save", func(_s: Dictionary) -> void: pass)
	_accepted(idle, "control: the idle save", func(_s: Dictionary) -> void: pass)
	_accepted(active, "active elapsed D*10-1", func(s: Dictionary) -> void: s[key]["elapsed"] = 3599)
	_accepted(active, "active elapsed 0", func(s: Dictionary) -> void: s[key]["elapsed"] = 0)
	_refused(active, "active elapsed D*10", func(s: Dictionary) -> void: s[key]["elapsed"] = 3600)
	_refused(active, "active elapsed -1", func(s: Dictionary) -> void: s[key]["elapsed"] = -1)
	_accepted(active, "contract 1 elapsed 2399", func(s: Dictionary) -> void:
		s[key]["done"] = 0
		s[key]["elapsed"] = 2399)
	_refused(active, "contract 1 elapsed 2400", func(s: Dictionary) -> void:
		s[key]["done"] = 0
		s[key]["elapsed"] = 2400)
	_refused(active, "contract 2 elapsed 3000", func(s: Dictionary) -> void:
		s[key]["done"] = 1
		s[key]["elapsed"] = 3000)
	_refused(idle, "idle elapsed 1", func(s: Dictionary) -> void: s[key]["elapsed"] = 1)
	_refused(active, "active with done 999", func(s: Dictionary) -> void: s[key]["done"] = 999)
	_accepted(idle, "idle done 999", func(s: Dictionary) -> void: s[key]["done"] = 999)
	_refused(idle, "done 1000", func(s: Dictionary) -> void: s[key]["done"] = 1000)
	_refused(idle, "done -1", func(s: Dictionary) -> void: s[key]["done"] = -1)
	_refused(idle, "fractional done", func(s: Dictionary) -> void: s[key]["done"] = 2.5)
	_refused(idle, "done as text", func(s: Dictionary) -> void: s[key]["done"] = "2")
	_refused(active, "fractional elapsed", func(s: Dictionary) -> void: s[key]["elapsed"] = 100.5)
	_refused(idle, "version 2", func(s: Dictionary) -> void: s[key]["version"] = 2)
	_refused(idle, "version 0", func(s: Dictionary) -> void: s[key]["version"] = 0)
	_refused(idle, "active as an integer", func(s: Dictionary) -> void: s[key]["active"] = 0)
	_refused(idle, "auto as an integer", func(s: Dictionary) -> void: s[key]["auto"] = 1)
	_refused(idle, "a sixth key", func(s: Dictionary) -> void: s[key]["extra"] = 0)
	_refused(idle, "a missing key", func(s: Dictionary) -> void: s[key].erase("auto"))
	_refused(idle, "a renamed key", func(s: Dictionary) -> void:
		s[key].erase("auto")
		s[key]["autosign"] = true)
	_refused(idle, "the key not a dictionary", func(s: Dictionary) -> void: s[key] = [1, 2, false, 0, true])
	_refused(idle, "no keep_running", func(s: Dictionary) -> void: s.erase(VaultGame.KEEP_RUNNING_KEY))
	_refused(idle, "Annex not done", func(s: Dictionary) -> void: s[VaultGame.ANNEX_KEY]["done"] = false)
	_refused(idle, "no Deep Wing key", func(s: Dictionary) -> void: s.erase(VaultGame.DEEP_WING_KEY))
	_refused(idle, "Deep Wing one stage short", func(s: Dictionary) -> void: s[VaultGame.DEEP_WING_KEY]["stage"] = int(s[VaultGame.DEEP_WING_KEY]["stage"]) - 1)


func _six_reclaimers(done: int) -> Dictionary:
	var game := _unlocked(500)
	game.contracts_done = done
	for index in 6:
		_reclaimer(game)
	for index in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	var snapshot := game.create_snapshot()
	_dispose(game)
	return snapshot


func _test_reclaimer_cap() -> void:
	var two := _six_reclaimers(2)
	_accepted(two, "six Reclaimers with done 2", func(_s: Dictionary) -> void: pass)
	_accepted(_six_reclaimers(5), "six Reclaimers with done 5", func(_s: Dictionary) -> void: pass)
	var key := VaultGame.CONTRACTS_KEY
	_refused(two, "six Reclaimers with done 1", func(s: Dictionary) -> void: s[key]["done"] = 1)
	_refused(two, "six Reclaimers without the key", func(s: Dictionary) -> void: s.erase(key))
	# The cap reads the incoming key, never the live vault's rank.
	var live := _unlocked()
	live.contracts_done = 4
	var snapshot := _round(two)
	snapshot[key]["done"] = 1
	_assert_false(live.apply_snapshot(snapshot), "a rank-4 live vault still refuses a done-1 save with six")
	_assert_equal(live.contracts_done, 4, "and keeps its own rank")
	var low := _unlocked()
	_assert_true(low.apply_snapshot(_round(two)), "a rank-0 live vault loads a done-2 save with six")
	_assert_equal([low.contracts_done, low.get_reclaimer_count()], [2, 6], "with its rank and six Reclaimers")
	_dispose(low)
	_dispose(live)
	var eight := _unlocked(500)
	eight.contracts_done = 4
	for index in 8:
		_reclaimer(eight)
	var full := eight.create_snapshot()
	_dispose(eight)
	_accepted(full, "eight Reclaimers with done 4", func(_s: Dictionary) -> void: pass)
	_refused(full, "eight Reclaimers with done 3", func(s: Dictionary) -> void: s[key]["done"] = 3)


func _test_mid_timer() -> void:
	var game := _unlocked()
	_signable(game)
	_assert_true(game.sign_contract(), "fixture: contract 1 signs")
	game.contract_elapsed = 239.0
	for resident: VaultResident in game.residents:
		resident.needs.mood = 50.0
	var stock := [game.food_system.salvage, game.food_system.meals]
	var snapshot := _round(game.create_snapshot())
	_dispose(game)
	var loaded := _spawn_game()
	for attempt in 2:
		_assert_true(loaded.apply_snapshot(snapshot.duplicate(true)), "load %d mid-timer" % (attempt + 1))
		_assert_equal([loaded.food_system.salvage, loaded.food_system.meals], stock, "load %d: nothing charged or paid" % (attempt + 1))
		_assert_equal(_contracts_state(loaded), [0, true, 239.0, false], "load %d: the timer resumes at 239.0" % (attempt + 1))
		_assert_approximately(loaded.residents[0].needs.mood, 50.0, 0.0001, "load %d: no payday at LOAD" % (attempt + 1))
		for step in 9:
			loaded._advance_contracts(0.1)
		_assert_equal(loaded.contracts_done, 0, "load %d: not done at 239.9" % (attempt + 1))
		loaded._advance_contracts(0.1)
		_assert_equal(loaded.contracts_done, 1, "load %d: done once at 240.0" % (attempt + 1))
		_assert_approximately(loaded.residents[0].needs.mood, 60.0, 0.5, "load %d: one payday at completion" % (attempt + 1))
		for step in 100:
			loaded._advance_contracts(0.1)
		_assert_equal([loaded.contracts_done, loaded.food_system.salvage, loaded.food_system.meals], [1, stock[0], stock[1]], "load %d: exactly one payoff, no new charge" % (attempt + 1))
		_assert_approximately(loaded.residents[0].needs.mood, 60.0, 0.5, "load %d: still one payday later" % (attempt + 1))
	_dispose(loaded)
	# Auto on and signable at save time: LOAD itself never signs.
	var auto := _unlocked()
	_signable(auto)
	auto.contract_auto = true
	var auto_snapshot := _round(auto.create_snapshot())
	var auto_stock := [auto.food_system.salvage, auto.food_system.meals]
	_dispose(auto)
	var reloaded := _spawn_game()
	_assert_true(reloaded.apply_snapshot(auto_snapshot), "the auto save loads")
	_assert_equal([reloaded.contract_active, reloaded.food_system.salvage, reloaded.food_system.meals], [false, auto_stock[0], auto_stock[1]], "LOAD does not auto-sign or charge")
	_dispose(reloaded)


func _test_untouched_bytes() -> void:
	var game := _unlocked()
	var snapshot := game.create_snapshot()
	_assert_false(snapshot.has(VaultGame.CONTRACTS_KEY), "an unlocked idle save has no key")
	_assert_equal(JSON.stringify(snapshot, "", true).md5_text(), BASE_UNLOCKED_MD5, "byte-identical to b642fc40")
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(_round(snapshot)), "a b642fc40 Deep-Wing-complete save loads")
	_assert_equal(_contracts_state(loaded), [0, false, 0.0, false], "with contracts idle")
	_assert_false(loaded.create_snapshot().has(VaultGame.CONTRACTS_KEY), "and re-saves without the key")
	# LOAD over a vault with contracts state resets it when the save has no key.
	var busy := _unlocked()
	busy.contracts_done = 3
	_signable(busy)
	_assert_true(busy.sign_contract(), "fixture: contract 4 signs")
	busy.contract_auto = true
	_assert_true(busy.apply_snapshot(_round(snapshot)), "a keyless save loads over a busy vault")
	_assert_equal(_contracts_state(busy), [0, false, 0.0, false], "every contract field resets to its default")
	_dispose(busy)
	game.step_simulation(40.0)
	_assert_false(game.contract_active, "no input, auto off: nothing signed")
	_assert_equal(JSON.stringify(game.create_snapshot(), "", true).md5_text(), BASE_UNLOCKED_LATER_MD5, "40 s later still byte-identical to b642fc40")
	_dispose(loaded)
	_dispose(game)
