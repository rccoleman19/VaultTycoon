extends "res://tests/fabricator_base.gd"

# The "fabricator" save key {version, parts, batch_left_tenths}: written only with parts or a paid
# batch, round trips (also mid-batch with no second charge, a full store, Mk III tiers and an ended
# vault), absent otherwise with old bytes unchanged, keyless LOAD resets, every malformed variant
# refused atomically, and the validator reads the incoming rank, never live state.

# test_contracts_save.gd's b642fc40 fixture md5 (the same _unlocked fixture).
const BASE_UNLOCKED_MD5 := "02bfe02ada4a18af6d5d8bc58e5d043f"


func _run() -> void:
	_run_case("the key is written only with parts or a paid batch", _test_written)
	_run_case("round trips: parts only, mid-batch, full store, Mk III tiers, ended", _test_round_trips)
	_run_case("absent key: old and fresh bytes unchanged; keyless LOAD resets", _test_absent)
	_run_case("malformed saves are refused atomically", _test_malformed)
	_run_case("the validator reads the incoming rank, never live state", _test_incoming)
	_finish_suite("FABRICATOR SAVE")


func _key(game: VaultGame) -> Variant:
	return game.create_snapshot().get(FAB_KEY)


func _tiers(game: VaultGame) -> Array:
	var tiers: Array = []
	for building: VaultBuilding in game.buildings:
		tiers.append([building.building_id, int(building.kind), building.upgrade_tier, building.complete])
	return tiers


func _round_trip(game: VaultGame, label: String) -> VaultGame:
	var snapshot := _round(game.create_snapshot())
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(snapshot.duplicate(true)), "%s: loads" % label)
	_assert_equal(_fab_state(loaded), _fab_state(game), "%s: parts and batch restored" % label)
	_assert_equal(loaded.food_system.salvage, game.food_system.salvage, "%s: LOAD charges nothing" % label)
	_assert_variants_equal(_tiers(loaded), _tiers(game), "%s: kinds and tiers restored" % label)
	_assert_variants_equal(_round(loaded.create_snapshot()).get(FAB_KEY), snapshot.get(FAB_KEY), "%s: re-saves the same key" % label)
	return loaded


func _test_written() -> void:
	var pre := _pre_win()
	_assert_false(pre.create_snapshot().has(FAB_KEY), "pre-win: no key")
	_dispose(pre)
	var game := _fab_vault(13, 1000)
	_fabricator(game)
	_mk2(game)
	_assert_equal(_key(game), null, "a Fabricator with no parts and no batch: no key")
	_fab_ticks(game, 1)
	_assert_variants_equal(_key(game), {"version": 1, "parts": 0, "batch_left_tenths": 300}, "a just-paid batch writes 300")
	_fab_ticks(game, 123)
	_assert_variants_equal(_key(game), {"version": 1, "parts": 0, "batch_left_tenths": 177}, "17.7 s left writes 177")
	_fab_ticks(game, 176)
	_assert_variants_equal(_key(game), {"version": 1, "parts": 0, "batch_left_tenths": 1}, "the last tenth writes 1")
	game.fabricator_batch_left = 0.0
	game.fabricator_parts = 4
	_assert_variants_equal(_key(game), {"version": 1, "parts": 4, "batch_left_tenths": 0}, "parts only")
	var keys: Array = game.create_snapshot()[FAB_KEY].keys()
	keys.sort()
	_assert_variants_equal(keys, ["batch_left_tenths", "parts", "version"], "exactly three keys")
	_assert_false(game.create_snapshot().buildings.any(func(entry: Dictionary) -> bool: return int(entry.kind) == FB and float(entry.production_progress) != 0.0), "no Fabricator progress in the building entry")
	_dispose(game)


func _lose(game: VaultGame) -> void:
	for resident: VaultResident in game.residents:
		resident.needs.food = 0.0
		resident.alive = false
	game.step_simulation(0.2)
	_assert_true(game.ended and game.outcome == "loss", "fixture: the kept vault is lost")


func _test_round_trips() -> void:
	var parts := _fab_vault(13, 500)
	_fabricator(parts)
	_mk2(parts)
	parts.fabricator_parts = 5
	_dispose(_round_trip(parts, "parts only"))
	_dispose(parts)
	var mid := _fab_vault(13, 1000)
	_fabricator(mid)
	_mk2(mid)
	_fab_ticks(mid, 124)
	_assert_equal(_fab_state(mid), [0, 17.7], "fixture: 17.7 s left")
	var loaded := _round_trip(mid, "mid-batch")
	var salvage := loaded.food_system.salvage
	_fab_ticks(loaded, 176)
	_assert_equal(_fab_state(loaded), [0, 0.1], "the exact remaining time was kept")
	_assert_equal(loaded.food_system.salvage, salvage, "no second charge for the restored batch")
	_fab_ticks(loaded, 1)
	_assert_equal(loaded.fabricator_parts, 1, "the part lands on time")
	_assert_equal(loaded.food_system.salvage, salvage - 15, "then the next batch pays once")
	_dispose(loaded)
	_dispose(mid)
	var full := _fab_vault(13, 500)
	_fabricator(full)
	for index in 3:
		_mk2(full)
	full.fabricator_parts = 12
	_dispose(_round_trip(full, "full store"))
	_dispose(full)
	var fitted := _fab_vault(13, 500)
	_fabricator(fitted)
	for index in 3:
		_mk2(fitted)
	fitted.fabricator_parts = 12
	var targets := fitted.buildings.filter(func(b: VaultBuilding) -> bool: return b.kind == RK)
	_assert_true(fitted.fit_reclaimer_mk3(targets[0].building_id) and fitted.fit_reclaimer_mk3(targets[1].building_id), "fixture: two Mk III fits")
	_assert_equal(_key(fitted), null, "all parts spent and no batch: no key")
	var mk3 := _round_trip(fitted, "Mk III tiers")
	_assert_equal(mk3.fabricator_mk3_count(), 2, "two Mk III after LOAD")
	_assert_approximately(mk3.get_building_by_id(targets[0].building_id).get_reclaim_seconds(), 3.0, 0.0001, "still 3 s")
	_dispose(mk3)
	fitted.fabricator_parts = 2
	_lose(fitted)
	_assert_variants_equal(_key(fitted), {"version": 1, "parts": 2, "batch_left_tenths": 0}, "an ended vault still writes the key")
	var ended := _round_trip(fitted, "ended")
	_assert_true(ended.ended, "it is still ended")
	_dispose(ended)
	_dispose(fitted)


func _test_absent() -> void:
	var game := _unlocked()
	var snapshot := game.create_snapshot()
	_assert_false(snapshot.has(FAB_KEY), "an unlocked idle save has no key")
	_assert_equal(JSON.stringify(snapshot, "", true).md5_text(), BASE_UNLOCKED_MD5, "byte-identical to b642fc40 / f5740102")
	game.contracts_done = 13
	var ranked := game.create_snapshot()
	var again := _spawn_game()
	_assert_true(again.apply_snapshot(_round(ranked)), "a pre-slice rank-13 save loads")
	_assert_equal(_fab_state(again), [0, 0.0], "with no parts or batch")
	_assert_equal(JSON.stringify(_round(again.create_snapshot())), JSON.stringify(_round(ranked)), "and re-saves byte-identical")
	_dispose(again)
	var busy := _fab_vault(13, 1000)
	_fabricator(busy)
	_mk2(busy)
	_fab_ticks(busy, 50)
	busy.fabricator_parts = 7
	_assert_true(busy.apply_snapshot(_round(snapshot)), "a keyless save loads over a fabricating vault")
	_assert_equal(_fab_state(busy), [0, 0.0], "parts and batch reset")
	_dispose(busy)
	var renewed := _fab_vault(13)
	renewed.fabricator_parts = 9
	renewed.fabricator_batch_left = 12.0
	renewed.new_game()
	_assert_equal(_fab_state(renewed), [0, 0.0], "new game resets them")
	_dispose(renewed)
	var fresh := _spawn_game()
	fresh.begin_shift()
	_assert_false(fresh.create_snapshot().has(FAB_KEY), "a fresh wing has no key")
	_dispose(fresh)
	_dispose(game)


func _ids(game: VaultGame) -> Array:
	var ids: Array = []
	for building: VaultBuilding in game.buildings:
		ids.append(building.get_instance_id())
	for resident: VaultResident in game.residents:
		ids.append(resident.get_instance_id())
	return ids


func _refused(base: Dictionary, label: String, mutate: Callable) -> void:
	var snapshot := _round(base)
	mutate.call(snapshot)
	var live := _fab_vault(13, 400)
	_fabricator(live)
	_mk2(live)
	live.fabricator_parts = 5
	live.fabricator_batch_left = 11.0
	var before := [_ids(live), _fab_state(live), live.contracts_done, live.food_system.salvage, _tiers(live)]
	_assert_false(live.apply_snapshot(snapshot), "%s: LOAD refuses it" % label)
	_assert_variants_equal([_ids(live), _fab_state(live), live.contracts_done, live.food_system.salvage, _tiers(live)], before, "%s: live state and node ids untouched" % label)
	_dispose(live)


func _accepted(base: Dictionary, label: String, mutate: Callable) -> void:
	var snapshot := _round(base)
	mutate.call(snapshot)
	var live := _spawn_game()
	_assert_true(live.apply_snapshot(snapshot), "%s: LOAD accepts it" % label)
	_dispose(live)


func _entry(snapshot: Dictionary, kind: int, complete := true) -> Dictionary:
	for entry: Dictionary in snapshot.buildings:
		if int(entry.kind) == kind and bool(entry.complete) == complete:
			return entry
	return {}


func _good() -> Dictionary:
	var game := _fab_vault(13, 500)
	_fabricator(game)
	_mk2(game)
	_mk3(game)
	_reclaimer(game, false)
	_add(game, VaultBuilding.Kind.GROW_TRAY)
	_regrid(game)
	game.fabricator_parts = 3
	game.fabricator_batch_left = 15.0
	var snapshot := game.create_snapshot()
	_dispose(game)
	return snapshot


func _test_malformed() -> void:
	var good := _good()
	_accepted(good, "control: rank 13, a Fabricator, a Mk III, parts 3, batch 150", func(_s: Dictionary) -> void: pass)
	_accepted(good, "parts 12 without a batch", func(s: Dictionary) -> void:
		s[FAB_KEY]["parts"] = 12
		s[FAB_KEY]["batch_left_tenths"] = 0)
	_accepted(good, "parts kept without a Fabricator", func(s: Dictionary) -> void:
		s.buildings.erase(_entry(s, FB))
		s[FAB_KEY]["batch_left_tenths"] = 0)
	_refused(good, "done 12 with the key", func(s: Dictionary) -> void:
		s[VaultGame.CONTRACTS_KEY]["done"] = 12
		s.buildings.erase(_entry(s, FB))
		s[FAB_KEY]["batch_left_tenths"] = 0
		for entry: Dictionary in s.buildings:
			entry["upgrade_tier"] = mini(int(entry.upgrade_tier), 2))
	_refused(good, "done 12 with a Fabricator", func(s: Dictionary) -> void:
		s[VaultGame.CONTRACTS_KEY]["done"] = 12
		s.erase(FAB_KEY)
		for entry: Dictionary in s.buildings:
			entry["upgrade_tier"] = mini(int(entry.upgrade_tier), 2))
	_refused(good, "done 12 with a tier-3 Reclaimer", func(s: Dictionary) -> void:
		s[VaultGame.CONTRACTS_KEY]["done"] = 12
		s.erase(FAB_KEY)
		s.buildings.erase(_entry(s, FB)))
	# Two Fabricators on their own cells (the cap bypassed by the fixture); a Bunk there instead loads.
	var pair := _fab_vault(13, 500)
	_fabricator(pair)
	var second := _fabricator(pair)
	var second_id := second.building_id
	var two := pair.create_snapshot()
	_dispose(pair)
	var second_entry := func(s: Dictionary) -> Dictionary:
		for entry: Dictionary in s.buildings:
			if int(entry.id) == second_id:
				return entry
		return {}
	_accepted(two, "control: the second machine is a Bunk", func(s: Dictionary) -> void: second_entry.call(s)["kind"] = int(VaultBuilding.Kind.BED))
	_refused(two, "two Fabricators", func(_s: Dictionary) -> void: pass)
	_refused(two, "a Fabricator plus a Fabricator blueprint", func(s: Dictionary) -> void:
		var entry: Dictionary = second_entry.call(s)
		entry["complete"] = false
		entry["delivered"] = 0)
	_refused(good, "tier 3 on a Grow Tray", func(s: Dictionary) -> void: _entry(s, VaultBuilding.Kind.GROW_TRAY)["upgrade_tier"] = 3)
	_refused(good, "tier 3 on a blueprint Reclaimer", func(s: Dictionary) -> void: _entry(s, RK, false)["upgrade_tier"] = 3)
	_refused(good, "tier 3 on the Fabricator", func(s: Dictionary) -> void: _entry(s, FB)["upgrade_tier"] = 3)
	_refused(good, "tier 4 on a Reclaimer", func(s: Dictionary) -> void: _entry(s, RK)["upgrade_tier"] = 4)
	for row: Array in [[13, "parts 13"], [-1, "parts -1"], [1.5, "parts 1.5"], [true, "parts as bool"], ["3", "parts as text"]]:
		# No batch, so the parts range is the only fault (parts 12+ with a batch is its own case below).
		_refused(good, str(row[1]), func(s: Dictionary) -> void:
			s[FAB_KEY]["parts"] = row[0]
			s[FAB_KEY]["batch_left_tenths"] = 0)
	for row: Array in [[301, "batch 301"], [-1, "batch -1"], [2.5, "batch 2.5"], [false, "batch as bool"]]:
		_refused(good, str(row[1]), func(s: Dictionary) -> void: s[FAB_KEY]["batch_left_tenths"] = row[0])
	_refused(good, "a batch without a Fabricator", func(s: Dictionary) -> void: s.buildings.erase(_entry(s, FB)))
	_refused(good, "a batch with only a Fabricator blueprint", func(s: Dictionary) -> void:
		var entry := _entry(s, FB)
		entry["complete"] = false
		entry["delivered"] = 0)
	_refused(good, "parts 12 with a batch", func(s: Dictionary) -> void: s[FAB_KEY]["parts"] = 12)
	_refused(good, "an extra key", func(s: Dictionary) -> void: s[FAB_KEY]["auto_fit"] = false)
	_refused(good, "a missing key", func(s: Dictionary) -> void: s[FAB_KEY].erase("parts"))
	_refused(good, "version 2", func(s: Dictionary) -> void: s[FAB_KEY]["version"] = 2)
	_refused(good, "version as text", func(s: Dictionary) -> void: s[FAB_KEY]["version"] = "1")
	_refused(good, "not a dictionary", func(s: Dictionary) -> void: s[FAB_KEY] = [1, 3, 150])
	_refused(good, "no keep_running", func(s: Dictionary) -> void: s.erase(VaultGame.KEEP_RUNNING_KEY))
	_refused(good, "no contracts key", func(s: Dictionary) -> void: s.erase(VaultGame.CONTRACTS_KEY))


func _test_incoming() -> void:
	var good := _good()
	var live := _fab_vault(13, 400)
	var low := _round(good)
	low[VaultGame.CONTRACTS_KEY]["done"] = 12
	low.buildings.erase(_entry(low, FB))
	low.erase(FAB_KEY)
	_assert_false(live.apply_snapshot(low), "a live rank-13 vault still refuses an incoming rank-12 Mk III")
	_assert_equal(live.contracts_done, 13, "and keeps its own rank")
	_dispose(live)
	var zero := _spawn_game()
	zero.begin_shift()
	_assert_equal(zero.contracts_done, 0, "fixture: a live rank-0 vault")
	_assert_true(zero.apply_snapshot(_round(good)), "loads the incoming rank-13 save")
	_assert_equal([zero.contracts_done, zero.fabricator_parts, zero.fabricator_mk3_count()], [13, 3, 1], "with its rank, parts and Mk III")
	_assert_approximately(zero.fabricator_batch_left, 15.0, 0.0001, "and its paid batch")
	_dispose(zero)
