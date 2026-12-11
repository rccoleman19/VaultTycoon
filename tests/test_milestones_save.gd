extends "res://tests/test_runner.gd"

const MILESTONES := preload("res://scripts/vault_milestones.gd")
const MILESTONE_SAVE := "user://test_milestones_save.json"
const LEGACY_SAVE := "user://test_milestones_legacy.json"
const AUTO_SAVE := "user://test_milestones_auto.json"
const CHECKPOINT_SAVE := "user://test_milestones_checkpoint.json"
const REJECTED_MESSAGE := "The save did not contain a valid vault wing."

var _milestone_source: Dictionary = {}


func _run() -> void:
	_run_case("mid-ladder save restores claims and continues without duplicate rewards", _test_roundtrip)
	_run_case("anniversary count survives load and the next payout waits until Day 90", _test_anniversary_roundtrip)
	_run_case("anniversary-only state persists even with no fixed claims", _test_anniversary_only)
	_run_case("NEW WING clears fixed claims, anniversaries and feedback", _test_reset.bind(false))
	_run_case("REPLAY WING clears fixed claims, anniversaries and feedback", _test_reset.bind(true))
	_run_case("old finished-Annex save clears previous claims and earns one per rollover", _test_old_annex)
	_run_case("old pre-win save loads unchanged and omits milestones", _test_old_pre_kr.bind(false))
	_run_case("old win save loads unchanged and omits milestones", _test_old_pre_kr.bind(true))
	_run_case("empty milestone state writes the same bytes as the previous schema", _test_empty_writer)
	var source := _active()
	_rollover(source)
	_assert_true(source.save_game(false, MILESTONE_SAVE), "rejection source saved through the player path")
	_milestone_source = source.create_snapshot()
	_dispose(source)
	for entry: Array in _malformed_cases():
		_run_case("malformed milestones %s reject atomically" % entry[0], _test_rejected.bind(entry[1]))
	for path: String in [MILESTONE_SAVE, LEGACY_SAVE, AUTO_SAVE, CHECKPOINT_SAVE]:
		_remove_test_save(path)
	print("")
	if _failure_count == 0:
		print("MILESTONES SAVE TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("MILESTONES SAVE TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _won(seed_value := 0) -> VaultGame:
	var game := _spawn_game()
	game.save_path = AUTO_SAVE
	game.checkpoint_path = CHECKPOINT_SAVE
	if seed_value != 0:
		game.new_game(false, seed_value)
	game.begin_shift()
	var warning_seconds := game.breach_system.warning_at + 10.0
	game.day_cycle.deserialize({"elapsed_seconds": warning_seconds, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, warning_seconds)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	game.step_simulation(1.0)
	return game


func _active(seed_value := 0) -> VaultGame:
	var game := _won(seed_value)
	_assert_true(game.start_keep_running(), "fixture starts Keep Running")
	# Use the game's own completion path so the save carries the real Annex resident.
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	game._reconcile_annex()
	_assert_true(game.annex_done and game.annex_resident() != null, "fixture opens the Annex with Eko")
	_add_completed_building(game, VaultBuilding.Kind.RECREATION_CONSOLE, game._annex_free_cells(1)[0])
	_add_completed_building(game, VaultBuilding.Kind.MEDICAL_BED, game._annex_free_cells(1)[0])
	game.power_grid.recalculate(game.buildings)
	game.job_system.rebuild_from_state()
	for resident: VaultResident in game.residents:
		resident.needs.food = 100.0
		resident.needs.rest = 100.0
		resident.needs.mood = 100.0
		resident.needs.health = 100.0
	game.food_system.meals = 200
	return game


# Cross exactly one day boundary, without unrelated cooking or resident jobs.
func _rollover(game: VaultGame) -> void:
	var left := DayCycle.SECONDS_PER_DAY - fmod(game.keep_running_seconds, DayCycle.SECONDS_PER_DAY) + 0.05
	game._advance_keep_running(left)


func _rollover_to(game: VaultGame, day: int) -> void:
	game.keep_running_seconds = float(day - DayCycle.DAYS_TO_SURVIVE - 2) * DayCycle.SECONDS_PER_DAY + 0.05
	_rollover(game)
	_assert_equal(game.keep_running_day(), day, "rollover reaches HUD Day %d" % day)


func _anniversary_game(seed_value := 0) -> VaultGame:
	var game := _active(seed_value)
	for index in 3:
		_rollover(game)
	for day: int in [20, 30, 45, 60, 75]:
		_rollover_to(game, day)
	_assert_variants_equal({"version": 1, "claimed": MILESTONES.IDS, "anniversaries": 2}, game.create_snapshot().get("milestones"), "fixture earned all fixed goals and two anniversaries")
	return game


func _read_wrapped(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	_assert_true(parsed is Dictionary and parsed.get("game") is Dictionary, "%s contains a saved vault" % path)
	return parsed if parsed is Dictionary else {}


func _write_fixture(snapshot: Dictionary, path: String) -> void:
	_remove_test_save(path)
	var file := FileAccess.open(path, FileAccess.WRITE)
	_assert_true(file != null, "fixture save opens")
	if file == null:
		return
	# No float64 metadata: malformed gameplay fields must reach the snapshot validator.
	file.store_string(JSON.stringify({"version": 1, "game": snapshot}, "", true, true))
	file.flush()
	_assert_equal(file.get_error(), OK, "fixture save writes")
	file.close()


func _test_roundtrip() -> void:
	var game := _active()
	_rollover(game)
	_rollover(game)
	var expected := {"version": 1, "claimed": ["comforts", "fed"], "anniversaries": 0}
	_assert_variants_equal(expected, game.create_snapshot().get("milestones"), "mid-ladder fixture has two claims")
	_assert_true(game.save_game(false, MILESTONE_SAVE), "mid-ladder player save writes")
	var wrapped := _read_wrapped(MILESTONE_SAVE)
	_assert_equal(wrapped.version, SaveLoad.SAVE_VERSION, "outer schema is the current version")
	_assert_variants_equal(expected, wrapped.game.get("milestones"), "JSON contains exactly the versioned milestone state")
	_assert_false(wrapped.game.has("milestone_banner_left"), "banner timer is transient")
	var salvage := game.food_system.salvage
	game.new_game(false)
	_assert_true(game.load_game(MILESTONE_SAVE), "mid-ladder player save loads")
	_assert_variants_equal(expected, game.create_snapshot().get("milestones"), "claimed ids and anniversary count restore")
	_assert_equal(game.milestone_status().get("next_id"), "steady", "loaded card resumes at STEADY CREW")
	_assert_equal(game.food_system.salvage, salvage, "load pays no duplicate reward")
	_assert_approximately(game.milestone_banner_left, 0.0, 0.0001, "load does not replay the banner")
	game._advance_keep_running(0.1)
	_assert_equal(game.food_system.salvage, salvage, "a loaded mid-day tick pays nothing")
	_rollover(game)
	_assert_equal(game.food_system.salvage, salvage + 15, "next rollover pays STEADY CREW exactly once")
	_assert_equal(game.create_snapshot().milestones.claimed, ["comforts", "fed", "steady"], "next claim continues table order")
	var checkpoint := _read_wrapped(CHECKPOINT_SAVE)
	var automatic := _read_wrapped(AUTO_SAVE)
	_assert_variants_equal(game.create_snapshot().milestones, checkpoint.game.get("milestones"), "claim is included in the same day checkpoint")
	_assert_variants_equal(game.create_snapshot().milestones, automatic.game.get("milestones"), "claim is included in the same automatic save")
	_assert_equal(automatic.game.food.salvage, salvage + 15, "the automatic save includes the reward")
	_assert_true(game.load_game(AUTO_SAVE), "claim rollover save loads")
	_rollover(game)
	_assert_equal(game.food_system.salvage, salvage + 15, "next day before Day 20 repeats no fixed reward")
	_dispose(game)


func _test_anniversary_roundtrip() -> void:
	var game := _anniversary_game()
	_assert_true(game.save_game(false, MILESTONE_SAVE), "anniversary player save writes")
	var saved := _read_wrapped(MILESTONE_SAVE)
	_assert_equal(saved.game.milestones.anniversaries, 2, "JSON stores two anniversaries")
	var salvage := game.food_system.salvage
	game.new_game(false)
	_assert_true(game.load_game(MILESTONE_SAVE), "anniversary player save loads")
	_assert_equal(game.create_snapshot().milestones.claimed, MILESTONES.IDS, "all six fixed ids restore")
	_assert_equal(game.milestone_status().get("anniversaries"), 2, "card restores the anniversary count")
	_assert_equal(game.milestone_status().get("anniversary_day"), 90, "next anniversary is Day 90")
	_assert_equal(game.food_system.salvage, salvage, "loading does not repeat an anniversary payout")
	_rollover_to(game, 89)
	_assert_equal(game.food_system.salvage, salvage, "no anniversary before Day 90")
	_rollover(game)
	_assert_equal(game.food_system.salvage, salvage + 25, "Day 90 pays exactly one anniversary")
	_assert_equal(game.create_snapshot().milestones.anniversaries, 3, "third anniversary is remembered")
	_dispose(game)


func _test_reset(replay: bool) -> void:
	var game := _anniversary_game(4242)
	_assert_true(game.milestone_banner_left > 0.0, "reset starts with claim feedback")
	if replay:
		game.player_orders.outcome_replay_button.pressed.emit()
		_assert_equal(game.wing_seed, 4242, "REPLAY keeps this wing's seed")
	else:
		game.new_wing()
	_assert_false(game.keep_running, "the new run leaves Keep Running")
	_assert_equal(game.milestone_claimed_ids, [], "fixed claims reset")
	_assert_equal(game.milestone_anniversaries, 0, "anniversary count resets")
	_assert_equal(game.milestone_status(), {}, "the new wing has no milestone card snapshot")
	_assert_equal(game.milestone_last_claim_text, "", "last claim feedback clears")
	_assert_approximately(game.milestone_banner_left, 0.0, 0.0001, "claim banner clears")
	_assert_true(game.save_game(false, MILESTONE_SAVE), "new run saves")
	_assert_false(_read_wrapped(MILESTONE_SAVE).game.has("milestones"), "new run JSON omits milestones")
	_dispose(game)


func _test_anniversary_only() -> void:
	var game := _active()
	game.keep_running_seconds = 67.0 * DayCycle.SECONDS_PER_DAY
	_assert_true(game.save_game(false, LEGACY_SAVE), "anniversary-only source saves")
	var snapshot: Dictionary = _read_wrapped(LEGACY_SAVE).game
	# The schema permits fixed subsets independently of the anniversary count.
	var expected := {"version": 1, "claimed": [], "anniversaries": 2}
	snapshot.milestones = expected
	_write_fixture(snapshot, LEGACY_SAVE)
	var salvage := game.food_system.salvage
	_assert_true(game.load_game(LEGACY_SAVE), "anniversary-only valid state loads")
	_assert_equal(game.milestone_status().get("claimed_count"), 0, "no fixed goal is inferred")
	_assert_equal(game.milestone_status().get("anniversaries"), 2, "anniversaries restore independently")
	_assert_equal(game.milestone_status().get("next_id"), "comforts", "the next fixed goal remains HOME COMFORTS")
	_assert_equal(game.food_system.salvage, salvage, "restoring independent counters pays no reward")
	_assert_true(game.save_game(false, MILESTONE_SAVE), "anniversary-only player save writes")
	_assert_variants_equal(expected, _read_wrapped(MILESTONE_SAVE).game.get("milestones"), "nonzero anniversaries write the key even with an empty claimed array")
	_dispose(game)


func _test_old_annex() -> void:
	var game := _active()
	game.keep_running_seconds = 7.0 * DayCycle.SECONDS_PER_DAY
	_assert_true(game.save_game(false, LEGACY_SAVE), "finished Annex save writes through player path")
	var wrapped := _read_wrapped(LEGACY_SAVE)
	var old: Dictionary = wrapped.game
	old.erase("milestones")
	_write_fixture(old, LEGACY_SAVE)
	_rollover(game)
	_assert_true(game.create_snapshot().has("milestones"), "live game has a claim before the old load")
	_assert_true(game.load_game(LEGACY_SAVE), "old finished Annex save loads")
	_assert_equal(game.keep_running_day(), 15, "old HUD day restores")
	_assert_true(game.annex_resident() != null, "old save still has Eko")
	_assert_equal(game.milestone_status().get("claimed_count"), 0, "missing key clears the prior fixed claims")
	_assert_equal(game.milestone_status().get("anniversaries"), 0, "missing key clears the prior anniversaries")
	_assert_equal(game.milestone_status().get("next_id"), "comforts", "old save begins the ladder")
	_assert_false(game.create_snapshot().has("milestones"), "loading an old save does not write an empty key")
	var salvage := game.food_system.salvage
	_rollover(game)
	_assert_equal(game.create_snapshot().milestones.claimed, ["comforts"], "first old-save rollover earns one claim")
	_assert_equal(game.food_system.salvage, salvage + 10, "old-save first payout is exactly ten")
	_rollover(game)
	_assert_equal(game.create_snapshot().milestones.claimed, ["comforts", "fed"], "next old-save rollover earns the next claim")
	_assert_equal(game.food_system.salvage, salvage + 20, "old-save second payout is exactly ten")
	_dispose(game)


func _test_old_pre_kr(won: bool) -> void:
	var source := _won() if won else _spawn_game()
	_assert_true(source.save_game(false, LEGACY_SAVE), "pre-KR save writes")
	var wrapped := _read_wrapped(LEGACY_SAVE)
	_assert_false(wrapped.game.has("milestones"), "pre-KR JSON never writes milestones")
	var expected := source.create_snapshot()
	_dispose(source)
	var game := _anniversary_game()
	_assert_true(game.load_game(LEGACY_SAVE), "pre-KR save loads over a claimed ladder")
	_assert_variants_equal(expected, game.create_snapshot(), "pre-KR saved state loads unchanged")
	_assert_false(game.keep_running, "old pre-KR save stays outside Keep Running")
	_assert_equal(game.milestone_status(), {}, "old pre-KR save has no card snapshot")
	_assert_equal(game.milestone_claimed_ids, [], "old pre-KR load clears fixed claims")
	_assert_equal(game.milestone_anniversaries, 0, "old pre-KR load clears anniversaries")
	_assert_true(game.save_game(false, MILESTONE_SAVE), "loaded pre-KR game saves")
	_assert_false(_read_wrapped(MILESTONE_SAVE).game.has("milestones"), "resaving pre-KR still omits the key")
	_dispose(game)


func _test_empty_writer() -> void:
	var game := _active()
	var previous: Dictionary = game.create_snapshot()
	previous.erase("milestones")
	_assert_true(bool(game.save_load.save_snapshot(previous, LEGACY_SAVE).ok), "previous-schema comparison save writes")
	_assert_true(game.save_game(false, MILESTONE_SAVE), "empty-state player save writes")
	var wrapped := _read_wrapped(MILESTONE_SAVE)
	_assert_false(wrapped.game.has("milestones"), "active ladder with zero claims omits the key")
	_assert_equal(FileAccess.get_file_as_string(MILESTONE_SAVE), FileAccess.get_file_as_string(LEGACY_SAVE), "unclaimed writer is byte-compatible with the previous schema")
	_assert_true(game.load_game(MILESTONE_SAVE), "empty-state save loads")
	_assert_equal(game.milestone_status().get("claimed_count"), 0, "empty-state roundtrip remains unclaimed")
	_dispose(game)


func _malformed_cases() -> Array:
	return [
		["without version", func(s: Dictionary) -> void: s.milestones.erase("version")],
		["version 2", func(s: Dictionary) -> void: s.milestones.version = 2],
		["string", func(s: Dictionary) -> void: s.milestones = "garbage"],
		["array", func(s: Dictionary) -> void: s.milestones = []],
		["without Keep Running", func(s: Dictionary) -> void: s.erase("keep_running"); s.erase("annex")],
		["without Annex", func(s: Dictionary) -> void: s.erase("annex")],
		["with unfinished Annex", func(s: Dictionary) -> void: s.annex.done = false],
		["with non-dictionary Annex", func(s: Dictionary) -> void: s.annex = []],
		["unknown id", func(s: Dictionary) -> void: s.milestones.claimed = ["unknown"]],
		["duplicate ids", func(s: Dictionary) -> void: s.milestones.claimed = ["comforts", "comforts"]],
		["anniversaries 1001", func(s: Dictionary) -> void: s.milestones.anniversaries = 1001],
		["anniversaries -1", func(s: Dictionary) -> void: s.milestones.anniversaries = -1],
		["anniversaries 2.5", func(s: Dictionary) -> void: s.milestones.anniversaries = 2.5],
		["extra key", func(s: Dictionary) -> void: s.milestones.extra = true],
	]


func _fingerprint(game: VaultGame) -> Dictionary:
	var building_nodes: Array[int] = []
	for building: VaultBuilding in game.buildings:
		building_nodes.append(building.get_instance_id())
	var resident_nodes: Array[int] = []
	for resident: VaultResident in game.residents:
		resident_nodes.append(resident.get_instance_id())
	return {
		"snapshot": game.create_snapshot(),
		"buildings": building_nodes,
		"residents": resident_nodes,
		"jobs": game.job_system.jobs.duplicate(true),
		"power": [game.power_grid.supply, game.power_grid.demand],
		"ui": [game.active_tool, game.selected_building_id, game.selected_resident_id, game.user_paused],
		"milestone_status": game.milestone_status().duplicate(true),
		"claim_feedback": [game.milestone_last_claim_text, game.milestone_banner_left],
	}


func _test_rejected(mutate: Callable) -> void:
	var bad: Dictionary = _milestone_source.duplicate(true)
	mutate.call(bad)
	_write_fixture(bad, MILESTONE_SAVE)
	var game := _active()
	_rollover(game)
	_rollover(game)
	game.food_system.salvage = 91
	game.active_tool = "dig"
	game.selected_building_id = game.buildings[0].building_id
	game.selected_resident_id = game.residents[1].resident_id
	game.user_paused = false
	var before := _fingerprint(game)
	_assert_false(game.load_game(MILESTONE_SAVE), "player LOAD rejects malformed milestone state")
	_assert_equal(game.status_message, REJECTED_MESSAGE, "game validator rejects it, not the JSON wrapper")
	var after := _fingerprint(game)
	for key: String in before:
		_assert_variants_equal(before[key], after[key], "rejected load leaves live %s untouched" % key)
	_dispose(game)
