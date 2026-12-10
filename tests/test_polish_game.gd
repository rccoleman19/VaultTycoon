extends "res://tests/test_runner.gd"

const MILESTONES := preload("res://scripts/vault_milestones.gd")
const T0 := 1800000000
const POLISH_SAVE := "user://test_polish_game.json"
const POLISH_CHECKPOINT := "user://test_polish_game_checkpoint.json"


func _run() -> void:
	_run_case("CATCHING UP draws the loaded vault, not the boot wing, before the first slice", _test_map_sync)
	_run_case("nominal days come from DAY thresholds and anniversaries only", _test_nominal_days)
	_run_case("a DAY goal claimed on its own day is on time, a later rollover is late", _test_day_goal_late)
	_run_case("an anniversary claimed after its day is late", _test_anniversary_late)
	_run_case("the late flag is runtime only: no save field, cleared by a load", _test_late_not_saved)
	print("")
	if _failure_count == 0:
		print("POLISH GAME TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("POLISH GAME TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _spawn(now := T0) -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	game.set_away_clock(func() -> int: return now)
	PrivateSave.apply(game)
	root.add_child(game)
	game.set_process(false)
	game.save_path = POLISH_SAVE
	game.checkpoint_path = POLISH_CHECKPOINT
	return game


func _clean(game: VaultGame) -> void:
	_remove_test_save(POLISH_SAVE)
	_remove_test_save(POLISH_CHECKPOINT)
	_dispose(game)


func _running(now := T0) -> VaultGame:
	var game := _spawn(now)
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	game.step_simulation(1.0)
	_assert_true(game.start_keep_running(), "the won vault starts KEEP RUNNING")
	_set_needs(game, 50.0)
	return game


func _set_needs(game: VaultGame, mood: float) -> void:
	for resident: VaultResident in game.residents:
		resident.needs.food = 100.0
		resident.needs.rest = 100.0
		resident.needs.mood = mood
		resident.needs.health = 100.0


func _live_ladder(now := T0) -> VaultGame:
	var game := _running(now)
	game.annex_meals = VaultGame.ANNEX_MEALS - 1
	game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1
	game.food_system.meals = 20
	game.food_system.salvage = 20
	for tick in 60:
		game._advance_annex(0.1)
	_assert_true(game.annex_done and game.annex_resident() != null, "the real Annex completion grants Eko")
	_assert_true(game.milestones_active(), "the ladder is live")
	_set_needs(game, 50.0)
	return game


func _rollover(game: VaultGame) -> void:
	var left := DayCycle.SECONDS_PER_DAY - fmod(game.keep_running_seconds, DayCycle.SECONDS_PER_DAY) + 0.05
	game._advance_keep_running(left)


func _roll_to_day(game: VaultGame, day: int) -> void:
	game.keep_running_seconds = float(day - DayCycle.DAYS_TO_SURVIVE - 2) * DayCycle.SECONDS_PER_DAY + 0.05
	_rollover(game)
	_assert_equal(game.keep_running_day(), day, "the rollover reaches HUD Day %d" % day)


func _building_ids(game: VaultGame) -> Array[int]:
	var ids: Array[int] = []
	for building: VaultBuilding in game.buildings:
		ids.append(building.building_id)
	ids.sort()
	return ids


func _drawn_ids(game: VaultGame) -> Array[int]:
	var ids: Array[int] = []
	ids.assign(game.map_view_3d._building_proxies.keys())
	ids.sort()
	return ids


func _test_map_sync() -> void:
	# A KR vault with extra fixtures, saved at T0 by an earlier "process".
	var writer := _live_ladder()
	for kind: int in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN, VaultBuilding.Kind.RECREATION_CONSOLE]:
		_add_completed_building(writer, kind, writer._annex_free_cells(1)[0])
	writer.food_system.meals = 200
	writer.power_grid.recalculate(writer.buildings)
	writer._sync_3d_play_view(true)
	var loaded_ids := _building_ids(writer)
	_remove_test_save(POLISH_SAVE)
	_assert_true(writer.save_game(false), "the KR vault saves at T0")
	_dispose(writer)
	var game := _spawn(T0 + 3600)
	game._sync_3d_play_view(true)
	var boot_ids := _drawn_ids(game)
	_assert_true(boot_ids != loaded_ids, "the boot wing draws different fixtures than the saved vault")
	_assert_true(game.load_game(), "the cold LOAD succeeds")
	_assert_true(game.away_active(), "the hour away starts CATCHING UP")
	# No _process frame and no slice has run yet: the view was synced by the replay start itself.
	_assert_equal(_drawn_ids(game), loaded_ids, "the 3D view draws the loaded vault's fixtures behind CATCHING UP")
	_assert_equal(game.map_view_3d._resident_proxies.size(), game.residents.size(), "every loaded resident, Eko included, is drawn")
	_assert_equal(game.residents.size(), 5, "the loaded vault has five crew where the boot wing has four")
	_clean(game)


func _test_nominal_days() -> void:
	_assert_equal(MILESTONES.nominal_day("day20"), 20, "DAY 20 is due on Day 20")
	_assert_equal(MILESTONES.nominal_day("day30"), 30, "DAY 30 is due on Day 30")
	_assert_equal(MILESTONES.nominal_day("day45"), 45, "DAY 45 is due on Day 45")
	_assert_equal(MILESTONES.nominal_day("anniversary", 0), 60, "the first anniversary is due on Day 60")
	_assert_equal(MILESTONES.nominal_day("anniversary", 2), 90, "the third anniversary is due on Day 90")
	for id: String in ["comforts", "fed", "steady", "bogus"]:
		_assert_equal(MILESTONES.nominal_day(id), 0, "%s has no nominal day" % id)
		_assert_false(MILESTONES.is_late(id, 0, 999), "%s is never late" % id)
	_assert_false(MILESTONES.is_late("day20", 0, 20), "claimed on Day 20 is on time")
	_assert_true(MILESTONES.is_late("day20", 0, 21), "claimed on Day 21 is late")
	_assert_false(MILESTONES.is_late("anniversary", 1, 75), "the second anniversary on Day 75 is on time")
	_assert_true(MILESTONES.is_late("anniversary", 1, 76), "the second anniversary on Day 76 is late")


func _test_day_goal_late() -> void:
	var game := _live_ladder()
	game.milestone_claimed_ids.assign(["comforts", "fed", "steady"])
	_roll_to_day(game, 20)
	var status := game.milestone_status()
	_assert_equal(game.milestone_claimed_ids.back(), "day20", "DAY 20 claims at the Day 20 rollover")
	_assert_false(game.milestone_last_claim_late, "a claim on its own day is not late")
	_assert_equal(str(status.last_claim_text), "MILESTONE · DAY 20 · +20 salvage", "the claim text itself is unchanged")
	_roll_to_day(game, 33)
	status = game.milestone_status()
	_assert_equal(game.milestone_claimed_ids.back(), "day30", "DAY 30 claims at the next rollover")
	_assert_true(game.milestone_last_claim_late, "DAY 30 claimed on Day 33 is late")
	_assert_equal(str(status.last_claim_text), "MILESTONE · DAY 30 · +30 salvage", "the flag does not change the base text")
	_dispose(game)
	var undated := _live_ladder()
	_add_completed_building(undated, VaultBuilding.Kind.RECREATION_CONSOLE, undated._annex_free_cells(1)[0])
	_add_completed_building(undated, VaultBuilding.Kind.MEDICAL_BED, undated._annex_free_cells(1)[0])
	undated.power_grid.recalculate(undated.buildings)
	_roll_to_day(undated, 70)
	_assert_equal(undated.milestone_claimed_ids, ["comforts"] as Array[String], "HOME COMFORTS claims first even on Day 70")
	_assert_false(undated.milestone_last_claim_late, "an undated goal is never late")
	_dispose(undated)


func _test_anniversary_late() -> void:
	var game := _live_ladder()
	game.milestone_claimed_ids.assign(MILESTONES.IDS)
	_roll_to_day(game, 60)
	_assert_equal(game.milestone_anniversaries, 1, "the first anniversary claims on Day 60")
	_assert_false(game.milestone_last_claim_late, "Day 60's anniversary on Day 60 is on time")
	_roll_to_day(game, 77)
	_assert_equal(game.milestone_anniversaries, 2, "the second anniversary claims on Day 77")
	_assert_true(game.milestone_last_claim_late, "the Day 75 anniversary on Day 77 is late")
	_assert_equal(str(game.milestone_status().last_claim_text), "MILESTONE · ANNIVERSARY · DAY 75 · +25 salvage", "the anniversary text names its own day")
	_dispose(game)


func _test_late_not_saved() -> void:
	var game := _live_ladder()
	game.milestone_claimed_ids.assign(["comforts", "fed", "steady"])
	_roll_to_day(game, 24)
	_assert_true(game.milestone_last_claim_late, "DAY 20 on Day 24 is late")
	var snapshot := game.create_snapshot()
	_assert_variants_equal({"version": 1, "claimed": ["comforts", "fed", "steady", "day20"], "anniversaries": 0}, snapshot.milestones, "the saved milestones field has no late flag")
	_assert_false(JSON.stringify(snapshot).contains("late"), "no save field mentions late")
	_assert_true(game.apply_snapshot(snapshot), "the same vault restores")
	_assert_false(game.milestone_last_claim_late, "a load starts with no late claim")
	_assert_false(game.milestone_status().has("last_claim_late"), "the late flag stays out of the agreed status keys")
	_dispose(game)
