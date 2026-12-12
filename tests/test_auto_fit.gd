extends "res://tests/fabricator_base.gd"

# AUTO-FIT MK III (slice 8): opt-in and default off, refused away and before rank 13, next-tick only;
# targets powered and enabled Mk II Reclaimers first, then the lowest id; drains stored parts before the
# next batch and without a running Fabricator; silent; sparse "auto": true in save version 3; and the
# rank-13 contract payoff no longer says WORKS COMPLETE.

const V3_PATH := "user://endgame_polish_v3.json"


func _run() -> void:
	_run_case("auto_default_off_and_guards", _test_default_off_and_guards)
	_run_case("auto_target_order", _test_target_order)
	_run_case("auto_batch_boundary_and_cap_resume", _test_batch_boundary)
	_run_case("auto_fraction_power_and_no_status", _test_fraction_power_status)
	_run_case("auto_existing_parts_without_running_fabricator", _test_without_running_fabricator)
	_run_case("auto_before_contract_sign", _test_before_contract_sign)
	_run_case("auto_save_restore_only_and_legacy_defaults", _test_save_restore_only)
	_run_case("auto_schema_exact_atomic_incoming_rank", _test_schema_exact)
	_run_case("save_version_three", _test_save_version_three)
	_run_case("rank13_unspent_marks_never_says_complete", _test_rank13_wording)
	_finish_suite("AUTO-FIT")


func _tiers(game: VaultGame) -> Array:
	var tiers: Array = []
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			tiers.append([building.building_id, building.upgrade_tier])
	return tiers


func _ids(game: VaultGame) -> Array:
	var ids: Array = []
	for building: VaultBuilding in game.buildings:
		ids.append(building.building_id)
	return ids


func _test_default_off_and_guards() -> void:
	var fresh := _spawn_game()
	_assert_false(fresh.fabricator_auto, "a new game starts with auto-fit off")
	_dispose(fresh)
	var game := _fab_vault(13, 1000)
	var mk2 := _mk2(game)
	game.fabricator_parts = 6
	_assert_false(game.fabricator_auto, "rank 13: still off by default")
	_fab_ticks(game, 5)
	_assert_equal([mk2.upgrade_tier, game.fabricator_parts], [2, 6], "off: stored parts never fit by themselves")
	# The setter takes effect on the next tick and never runs the Fabricator (no batch while paused).
	var fab := _fabricator(game)
	game.fabricator_parts = 6
	var salvage := game.food_system.salvage
	_assert_true(game.set_fabricator_auto(true), "rank 13: the toggle turns on")
	_assert_equal([mk2.upgrade_tier, game.fabricator_parts, snappedf(game.fabricator_batch_left, 0.001), game.food_system.salvage], [2, 6, 0.0, salvage], "the setter fits nothing and buys no batch")
	_fab_ticks(game, 1)
	_assert_equal(mk2.upgrade_tier, VaultGame.RECLAIMER_TIER_MK3, "the next tick fits")
	_assert_true(game.set_fabricator_auto(false), "and turns off")
	_assert_false(game.fabricator_auto, "off again")
	_assert_true(fab.complete, "fixture: the Fabricator is complete")
	# Away: refused (the replay's own tick still fits; see the away suite).
	_assert_true(game.start_away_catchup(10, 10), "fixture: the replay starts")
	_assert_false(game.set_fabricator_auto(true), "refused while away")
	_assert_false(game.fabricator_auto, "unchanged while away")
	game._finish_away_catchup()
	_dispose(game)
	# Before rank 13: refused, and a forced flag never fits.
	var early := _fab_vault(12, 1000)
	var early_mk2 := _mk2(early)
	early.fabricator_parts = 6
	_assert_false(early.set_fabricator_auto(true), "rank 12: refused")
	early.fabricator_auto = true
	_fab_ticks(early, 3)
	_assert_equal([early_mk2.upgrade_tier, early.fabricator_parts], [2, 6], "rank 12: nothing fits even with the flag forced")
	_dispose(early)
	# Ended: nothing fits.
	var ended := _fab_vault(13, 1000)
	var ended_mk2 := _mk2(ended)
	ended.fabricator_parts = 6
	_assert_true(ended.set_fabricator_auto(true), "fixture: on")
	ended.ended = true
	_fab_ticks(ended, 3)
	_assert_equal([ended_mk2.upgrade_tier, ended.fabricator_parts], [2, 6], "ended: nothing fits")
	_assert_false(ended.set_fabricator_auto(false), "ended: the toggle is refused")
	_dispose(ended)
	# The keep-running reset clears it.
	var reset := _fab_vault(13)
	reset.fabricator_auto = true
	reset._reset_keep_running()
	_assert_false(reset.fabricator_auto, "_reset_keep_running clears the preference")
	_dispose(reset)


func _test_target_order() -> void:
	var game := _fab_vault(13)
	for index in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	var disabled := _mk2(game)
	disabled.manually_disabled = true
	var unpowered := _mk2(game)
	var core := _mk2(game)
	core.is_emergency_core = true
	var blueprint := _mk2(game, false)
	blueprint.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	var mk1 := _reclaimer(game)
	var mk1_tier := mk1.upgrade_tier
	var mk3 := _mk3(game)
	var first := _mk2(game)
	var second := _mk2(game)
	_regrid(game)
	_assert_true(first.powered and second.powered and not disabled.powered, "fixture: two running Mk II, one disabled")
	# Array order differs from id order, so "first in the array" and "lowest id" pick different machines.
	game.buildings.erase(first)
	game.buildings.append(first)
	_assert_true(game.buildings.find(second) < game.buildings.find(first) and first.building_id < second.building_id, "fixture: the lower id sits later in the array")
	var ids := _ids(game)
	game.fabricator_auto = true
	game.fabricator_parts = 6
	unpowered.powered = false
	_fab_ticks(game, 1)
	_assert_equal([first.upgrade_tier, unpowered.upgrade_tier, disabled.upgrade_tier], [3, 2, 2], "the lowest-id running Mk II first, ahead of a lower-id unpowered or disabled one")
	game.fabricator_parts = 6
	unpowered.powered = false
	_fab_ticks(game, 1)
	_assert_equal(second.upgrade_tier, 3, "then the next running one")
	game.fabricator_parts = 6
	unpowered.powered = false
	_fab_ticks(game, 1)
	_assert_equal([disabled.upgrade_tier, unpowered.upgrade_tier], [3, 2], "then the lowest id of the rest")
	game.fabricator_parts = 12
	_fab_ticks(game, 1)
	_assert_equal(unpowered.upgrade_tier, 3, "then the last Mk II")
	_assert_equal([core.upgrade_tier, blueprint.upgrade_tier, mk1.upgrade_tier, mk3.upgrade_tier, game.fabricator_parts], [2, 2, mk1_tier, 3, 6], "core, blueprint, Mk I and Mk III never fit; 6 parts stay")
	_assert_variants_equal(_ids(game), ids, "game.buildings is never reordered")
	_dispose(game)


func _test_batch_boundary() -> void:
	var game := _fab_vault(13, 3000)
	_fabricator(game)
	for index in 3:
		_mk2(game)
	_regrid(game)
	game.fabricator_parts = VaultGame.FABRICATOR_PARTS_CAP
	_fab_ticks(game, 3)
	_assert_equal(_fab_state(game), [12, 0.0], "off: a full store buys nothing")
	game.fabricator_auto = true
	var salvage := game.food_system.salvage
	_fab_ticks(game, 1)
	_assert_equal(game.fabricator_mk3_count(), 2, "one tick drains the full store into two fits")
	_assert_equal(_fab_state(game), [0, 30.0], "and the next batch starts in the same tick")
	_assert_equal(game.food_system.salvage, salvage - VaultGame.FABRICATOR_BATCH_SALVAGE, "paid once")
	# A part completing to 6 fits at once, then the next batch starts.
	game.fabricator_parts = 5
	game.fabricator_batch_left = 0.1
	_fab_ticks(game, 1)
	_assert_equal(game.fabricator_mk3_count(), 3, "the sixth part fits on its completion tick")
	_assert_equal(_fab_state(game), [0, 0.0], "no Mk II left: no new batch")
	_dispose(game)
	var two := _fab_vault(13, 3000)
	_fabricator(two)
	for index in 2:
		_mk2(two)
	_regrid(two)
	two.fabricator_auto = true
	two.fabricator_parts = 5
	two.fabricator_batch_left = 0.1
	_fab_ticks(two, 1)
	_assert_equal([two.fabricator_mk3_count(), two.fabricator_parts, snappedf(two.fabricator_batch_left, 0.001)], [1, 0, 30.0], "finish -> fit -> the next batch, one tick")
	_dispose(two)


func _test_fraction_power_status() -> void:
	var game := _fab_vault(13, 500)
	var mk2 := _mk2(game)
	mk2.production_progress = 2.5
	var demand := mk2.get_base_power_demand()
	var powered := mk2.powered
	game.fabricator_parts = 6
	game.fabricator_auto = true
	game.status_message = "KEEP THIS"
	game.status_message_left = 3.0
	_fab_ticks(game, 1)
	_assert_equal(mk2.upgrade_tier, VaultGame.RECLAIMER_TIER_MK3, "fitted")
	_assert_approximately(mk2.production_progress, 1.5, 0.0001, "2.5/5 becomes 1.5/3")
	_assert_equal([mk2.get_base_power_demand(), mk2.powered], [demand, powered], "same demand and power")
	_assert_equal([game.food_system.salvage, game.fabricator_parts], [500, 0], "6 parts, no salvage")
	_assert_equal([game.status_message, game.status_message_left], ["KEEP THIS", 3.0], "the status line is untouched")
	_dispose(game)


func _test_without_running_fabricator() -> void:
	for mode: String in ["none", "blueprint", "disabled", "unpowered"]:
		var game := _fab_vault(13, 500)
		var mk2 := _mk2(game)
		if mode != "none":
			var fab := _fabricator(game, mode != "blueprint")
			if mode == "disabled":
				fab.manually_disabled = true
			elif mode == "unpowered":
				fab.powered = false
		game.fabricator_parts = 6
		game.fabricator_auto = true
		_fab_ticks(game, 1)
		_assert_equal([mk2.upgrade_tier, game.fabricator_parts], [3, 0], "%s Fabricator: stored parts still fit" % mode)
		_dispose(game)


func _test_before_contract_sign() -> void:
	var game := _fab_vault(13)
	_fabricator(game)
	for index in 2:
		_mk2(game)
	_regrid(game)
	_calm(game)
	var price := game.contract_price(game.contract_number())
	# One salvage short of both: the batch (first claim) leaves the contract below its 64 floor.
	_stock(game, price + VaultGame.CONTRACT_SALVAGE_FLOOR + VaultGame.FABRICATOR_BATCH_SALVAGE - 1, game.contract_meals_floor() + 50)
	game.fabricator_parts = 6
	game.fabricator_auto = true
	game.contract_auto = true
	game._advance_keep_running(VaultGame.SIMULATION_TICK)
	_assert_equal(game.fabricator_mk3_count(), 1, "the fit happened in the Fabricator step")
	_assert_equal(snappedf(game.fabricator_batch_left, 0.001), 30.0, "the batch kept first claim on salvage")
	_assert_false(game.contract_active, "the contract still keeps its 64 floor")
	_dispose(game)
	# Queued builds stay protected: fits are free, a batch still waits for 79 spendable.
	var queued := _fab_vault(13, VaultGame.FABRICATOR_BATCH_SALVAGE + VaultGame.FABRICATOR_RESERVE)
	_fabricator(queued)
	for index in 2:
		_mk2(queued)
	_reclaimer(queued, false)
	_regrid(queued)
	queued.fabricator_parts = 6
	queued.fabricator_auto = true
	_assert_true(queued.food_plan_spendable() < VaultGame.FABRICATOR_BATCH_SALVAGE + VaultGame.FABRICATOR_RESERVE, "fixture: a queued build holds salvage")
	_fab_ticks(queued, 1)
	_assert_equal([queued.fabricator_mk3_count(), snappedf(queued.fabricator_batch_left, 0.001), queued.food_system.salvage], [1, 0.0, 79], "fits, but no batch eats the queued build's salvage")
	_dispose(queued)


func _test_save_restore_only() -> void:
	var game := _fab_vault(13, 1000)
	_fabricator(game)
	var mk2 := _mk2(game)
	_assert_equal(game.create_snapshot().get(FAB_KEY), null, "off with nothing stored: no key")
	game.fabricator_auto = true
	_assert_variants_equal(game.create_snapshot().get(FAB_KEY), {"version": 1, "parts": 0, "batch_left_tenths": 0, "auto": true}, "on with 0 parts: the key with auto")
	game.fabricator_parts = 6
	var snapshot := _round(game.create_snapshot())
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(snapshot.duplicate(true)), "loads")
	_assert_true(loaded.fabricator_auto, "LOAD restores the preference")
	var loaded_mk2 := loaded.get_building_by_id(mk2.building_id)
	_assert_equal([loaded_mk2.upgrade_tier, loaded.fabricator_parts, snappedf(loaded.fabricator_batch_left, 0.001), loaded.food_system.salvage], [2, 6, 0.0, game.food_system.salvage], "LOAD neither fits nor pays")
	_assert_variants_equal(_round(loaded.create_snapshot()).get(FAB_KEY), snapshot.get(FAB_KEY), "re-saves the same key")
	game.fabricator_auto = false
	_assert_variants_equal(game.create_snapshot().get(FAB_KEY), {"version": 1, "parts": 6, "batch_left_tenths": 0}, "off: the legacy 3-key form")
	# A save without the key (or with the 3-key form) clears a live ON.
	var plain := _fab_vault(13)
	var plain_snapshot := _round(plain.create_snapshot())
	_assert_false(plain_snapshot.has(FAB_KEY), "fixture: no key")
	_assert_true(loaded.fabricator_auto, "fixture: the live vault is on")
	_assert_true(loaded.apply_snapshot(plain_snapshot.duplicate(true)), "loads the keyless save")
	_assert_false(loaded.fabricator_auto, "missing key: off")
	loaded.fabricator_auto = true
	_assert_true(loaded.apply_snapshot(_round(game.create_snapshot())), "loads the 3-key save")
	_assert_false(loaded.fabricator_auto, "3-key form: off")
	_dispose(plain)
	_dispose(loaded)
	_dispose(game)


func _test_schema_exact() -> void:
	var source := _fab_vault(13, 1000)
	_fabricator(source)
	_mk2(source)
	source.fabricator_parts = 4
	source.fabricator_auto = true
	var good := _round(source.create_snapshot())
	var live := _fab_vault(13, 1000)
	_fabricator(live)
	_mk2(live)
	live.fabricator_parts = 2
	var before := _round(live.create_snapshot())
	var bad_values: Array = [1, 0, "true", null, 1.0, [true], {"on": true}]
	for value: Variant in bad_values:
		var snapshot := good.duplicate(true)
		snapshot[FAB_KEY]["auto"] = value
		_assert_false(live.apply_snapshot(snapshot), "auto %s refused" % JSON.stringify(value))
		_assert_variants_equal(_round(live.create_snapshot()), before, "auto %s: the wing is untouched" % JSON.stringify(value))
	var extra := good.duplicate(true)
	extra[FAB_KEY].erase("auto")
	extra[FAB_KEY]["extra"] = true
	_assert_false(live.apply_snapshot(extra), "an unknown 4th key is refused")
	var five := good.duplicate(true)
	five[FAB_KEY]["extra"] = true
	_assert_false(live.apply_snapshot(five), "a 5th key beside auto is refused")
	var off := good.duplicate(true)
	off[FAB_KEY]["auto"] = false
	_assert_true(live.apply_snapshot(off), "a bool false auto loads")
	_assert_false(live.fabricator_auto, "and reads off")
	live.contracts_done = 13
	var low := good.duplicate(true)
	low["contracts"]["done"] = 12
	var live_before := _round(live.create_snapshot())
	_assert_false(live.apply_snapshot(low), "an incoming rank 12 refuses the key even over a live rank 13")
	_assert_variants_equal(_round(live.create_snapshot()), live_before, "rejected: the wing is untouched")
	_assert_true(live.apply_snapshot(good.duplicate(true)), "the good save loads")
	_assert_true(live.fabricator_auto, "and reads on")
	_dispose(source)
	_dispose(live)


func _test_save_version_three() -> void:
	_assert_equal(SaveLoad.SAVE_VERSION, 4, "SAVE_VERSION is 4")
	_assert_equal(SaveLoad.DEFAULT_PATH, "user://vault_wing_save_v2.json", "same v2 file name")
	var source := _fab_vault(13, 1000)
	_fabricator(source)
	_mk2(source)
	source.fabricator_parts = 6
	var legacy := _round(source.create_snapshot())
	source.fabricator_auto = true
	var current := _round(source.create_snapshot())
	var sl := SaveLoad.new()
	_assert_true(bool(sl.save_snapshot(current, V3_PATH).get("ok", false)), "writes")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(V3_PATH))
	_assert_equal(parsed.get("version"), 4.0, "the wrapper says 4")
	for version: int in [1, 2, 3, 4]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(V3_PATH + ".bak"))
		var file := FileAccess.open(V3_PATH, FileAccess.WRITE)
		file.store_string(JSON.stringify({"version": version, "game": current if version >= 3 else legacy}))
		file.close()
		var result: Dictionary = sl.load_snapshot(V3_PATH)
		_assert_true(bool(result.get("ok", false)), "version %d reads" % version)
	var newer := FileAccess.open(V3_PATH, FileAccess.WRITE)
	newer.store_string(JSON.stringify({"version": SaveLoad.SAVE_VERSION + 1, "game": current}))
	newer.close()
	_assert_true(bool(sl.load_snapshot(V3_PATH).get("newer", false)), "SAVE_VERSION + 1 is newer")
	# A 3-key v2 endgame save loads with auto off, over a live ON.
	var v2 := FileAccess.open(V3_PATH, FileAccess.WRITE)
	v2.store_string(JSON.stringify({"version": 2, "game": legacy}))
	v2.close()
	var result2: Dictionary = sl.load_snapshot(V3_PATH)
	var live := _spawn_game()
	live.fabricator_auto = true
	_assert_true(live.apply_snapshot(result2.snapshot), "the v2 endgame save applies")
	_assert_equal([live.fabricator_auto, live.fabricator_parts], [false, 6], "auto off, parts restored")
	for suffix: String in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(V3_PATH + suffix))
	sl.free()
	_dispose(live)
	_dispose(source)


func _test_rank13_wording() -> void:
	_assert_equal(VaultGame.contract_payoff_suffix(13), " · QUICK TURN 3:00", "the rank-13 suffix is QUICK TURN only")
	var game := _prime(12)
	_finish_current(game)
	_assert_equal(game.contracts_done, 13, "fixture: rank 13")
	_assert_false(game.prime_works_complete(), "marks unspent: not complete")
	_assert_true(game.prime_marks_available() > 0, "fixture: marks to spend")
	_assert_false(game.status_message.contains("WORKS COMPLETE"), "never says WORKS COMPLETE: %s" % game.status_message)
	_assert_true(game.status_message.ends_with("QUICK TURN 3:00"), "ends with QUICK TURN 3:00: %s" % game.status_message)
	_assert_equal(game.player_orders.prime_works_button_text(), "WORKS · %d" % game.prime_marks_available(), "the WORKS button counts the marks")
	game.prime_expansion = 3
	game.prime_broker = 3
	_assert_true(game.prime_works_complete(), "all six spent: complete")
	_assert_equal(game.player_orders.prime_works_button_text(), "WORKS · DONE", "the button still says DONE")
	_dispose(game)
