extends "res://tests/test_runner.gd"

const AWAY := preload("res://scripts/vault_away.gd")
const T0 := 1700000000
const AWAY_SAVE := "user://test_away_save.json"
const CHECKPOINT_SAVE := "user://test_away_save_checkpoint.json"
const REFERENCE_SAVE := "user://test_away_save_reference.json"
const REJECTED_MESSAGE := "The save did not contain a valid vault wing."

var _source: Dictionary = {}


func _run() -> void:
	var source := _healthy()
	_source = source.create_snapshot()
	_dispose(source)
	_run_case("pre-win, win panel and KR loss have no stamp, credit or lifecycle saves", _test_ineligible)
	_run_case("pre-win mid-game JSON is unchanged by LOAD and re-save", _test_compat.bind(false))
	_run_case("win-panel JSON is unchanged by LOAD and re-save", _test_compat.bind(true))
	_run_case("old unstamped KR saves load without credit and gain a stamp on next save", _test_missing_stamp)
	_run_case("apply_snapshot never credits an old stamped vault", _test_apply_only)
	_run_case("an invalid injected clock stamps zero and grants no credit", _test_no_clock)
	_run_case("same-session LOAD does not credit twenty minutes spent paused", _test_same_session)
	for entry: Array in [[3600, 4000], [299, 0], [0, 0], [-100, 0], [1000000000, 4800]]:
		_run_case("cold LOAD after %d seconds credits %d ticks" % entry, _test_cold.bind(int(entry[0]), int(entry[1])))
	_run_case("a clock moved back an hour after launch credits nothing on LOAD or RESUME", _test_clock_back)
	_run_case("killing a sliced replay preserves the save and retries the identical full credit", _test_interrupted)
	_run_case("mobile pause/resume latches once and ignores focus and active-replay events", _test_lifecycle)
	_run_case("a short mobile absence clears the fractional frame without replay", _test_short_resume)
	_run_case("quit saves the eligible vault at the injected clock", _test_quit)
	_run_case("whole-float stamps are valid and the wrapper stays version one", _test_valid_stamps)
	var validator := _restore()
	validator.food_system.salvage = 91
	validator.active_tool = "dig"
	validator.selected_building_id = validator.buildings[0].building_id
	validator.selected_resident_id = validator.residents[1].resident_id
	validator.user_paused = false
	for entry: Array in _malformed_cases():
		_run_case("malformed away %s rejects atomically" % entry[0], _test_rejected.bind(validator, entry[1]))
	_dispose(validator)
	_run_case("a valid away key on a non-KR snapshot rejects atomically", _test_nonkr_stamp)
	for path: String in [AWAY_SAVE, CHECKPOINT_SAVE, REFERENCE_SAVE]:
		_remove_test_save(path)
	print("")
	if _failure_count == 0:
		print("AWAY SAVE TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("AWAY SAVE TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _save_spawn(now := T0) -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	game.set_away_clock(func() -> int: return now)
	game.save_path = AWAY_SAVE
	game.checkpoint_path = CHECKPOINT_SAVE
	game.away_ticks_per_frame = 400
	root.add_child(game)
	game.set_process(false)
	return game


func _won() -> VaultGame:
	var game := _save_spawn()
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	game.step_simulation(1.0)
	return game


func _healthy() -> VaultGame:
	var game := _won()
	_assert_true(game.start_keep_running(), "fixture starts Keep Running")
	for kind: int in [VaultBuilding.Kind.BED, VaultBuilding.Kind.BED, VaultBuilding.Kind.BED, VaultBuilding.Kind.BED, VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.AIR_RECYCLER, VaultBuilding.Kind.RECREATION_CONSOLE, VaultBuilding.Kind.MEDICAL_BED, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add_completed_building(game, kind, game._annex_free_cells(1)[0])
	# Complete through the real Annex payoff so Eko and the four fixtures serialize normally.
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	game._reconcile_annex()
	_assert_true(game.annex_done and game.annex_resident() != null, "fixture has a completed Annex")
	game.food_system.meals = 600
	game.food_system.raw_food = 100
	game.food_system.salvage = 100
	for resident: VaultResident in game.residents:
		resident.needs.food = 100.0
		resident.needs.rest = 100.0
		resident.needs.mood = 100.0
		resident.needs.health = 100.0
	game.keep_running_seconds = 62.0 * DayCycle.SECONDS_PER_DAY + 0.25
	game.power_grid.recalculate(game.buildings)
	game.refresh_lighting(true)
	game.oxygen_system.refresh_rates(game.residents, game.buildings, false)
	game.job_system.rebuild_from_state()
	return game


func _restore(now := T0) -> VaultGame:
	var game := _save_spawn(now)
	_assert_true(game.apply_snapshot(_source), "healthy KR snapshot restores")
	return game


func _watch(game: VaultGame) -> Dictionary:
	var events := {"reports": [], "progress": []}
	game.away_finished.connect(func(report: Dictionary) -> void: events.reports.append(report.duplicate(true)))
	game.away_progress.connect(func(done: int, total: int, day: int) -> void: events.progress.append([done, total, day]))
	return events


func _finish(game: VaultGame) -> void:
	var slices := 0
	while game.away_active() and slices < 5000:
		game._process(1.0 / 30.0)
		slices += 1
	_assert_false(game.away_active(), "forced slices finish the replay")


func _without_stamp(game: VaultGame) -> Dictionary:
	var snapshot := game.create_snapshot()
	snapshot.erase("away")
	return snapshot


func _seed_save(snapshot: Dictionary) -> void:
	_remove_test_save(AWAY_SAVE)
	var store := SaveLoad.new()
	_assert_true(bool(store.save_snapshot(snapshot, AWAY_SAVE).ok), "fixture uses the unchanged atomic writer")
	store.free()


func _read_wrapped(path := AWAY_SAVE) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	_assert_true(parsed is Dictionary and parsed.get("game") is Dictionary, "saved JSON contains a vault")
	return parsed if parsed is Dictionary else {}


func _test_ineligible() -> void:
	for state: String in ["pre-win", "win", "loss"]:
		var game := _save_spawn() if state == "pre-win" else (_won() if state == "win" else _restore())
		if state == "loss":
			for resident: VaultResident in game.residents:
				resident.apply_damage(1000.0)
			_assert_true(game.ended and game.outcome == "loss", "KR loss fixture is terminal")
		var events := _watch(game)
		var before := game.create_snapshot()
		_assert_false(before.has("away"), "%s snapshot has no away key" % state)
		var report := game.run_away_catchup(400)
		_assert_equal(report.credited_ticks, 0, "%s is not credited" % state)
		_assert_variants_equal(before, game.create_snapshot(), "%s replay entry leaves the state unchanged" % state)
		_remove_test_save(AWAY_SAVE)
		game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		game.set_away_clock(func() -> int: return T0 + 600)
		game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		game._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
		_assert_false(FileAccess.file_exists(AWAY_SAVE), "%s lifecycle hooks write nothing" % state)
		_assert_false(game.away_active(), "%s never starts replay" % state)
		_assert_equal(events, {"reports": [], "progress": []}, "%s emits no away signals" % state)
		_assert_true(game.save_game(false), "%s remains manually saveable" % state)
		_assert_false(_read_wrapped().game.has("away"), "%s saved JSON has no away key" % state)
		_dispose(game)


func _test_compat(won: bool) -> void:
	var game := _won() if won else _save_spawn()
	if not won:
		game.begin_shift()
		game.step_simulation(12.3)
	var before := game.create_snapshot()
	_assert_false(before.has("away"), "pre-KR writer omits the additive key")
	var previous := _base_writer_snapshot(game)
	_assert_variants_equal(previous, before, "pre-KR snapshot has exactly the base writer's fields")
	_assert_true(bool(game.save_load.save_snapshot(previous, REFERENCE_SAVE).ok), "base-schema reference writes")
	_assert_true(game.save_game(false), "player save writes")
	var expected_bytes := FileAccess.get_file_as_string(REFERENCE_SAVE)
	_assert_equal(FileAccess.get_file_as_string(AWAY_SAVE), expected_bytes, "player writer matches the unchanged base-schema writer byte for byte")
	_dispose(game)
	game = _save_spawn(T0 + 3600)
	var events := _watch(game)
	_assert_true(game.load_game(), "pre-KR save loads at a later clock")
	_assert_variants_equal(before, game.create_snapshot(), "LOAD restores the identical pre-KR snapshot")
	_assert_false(game.away_active(), "pre-KR LOAD earns no replay")
	_assert_equal(events, {"reports": [], "progress": []}, "pre-KR LOAD emits no away signals")
	_assert_true(game.save_game(false), "pre-KR save writes again")
	_assert_equal(FileAccess.get_file_as_string(AWAY_SAVE), expected_bytes, "pre-KR load and re-save preserve all JSON bytes")
	_assert_false(_read_wrapped().game.has("away"), "pre-KR re-save still omits away")
	_assert_equal(_read_wrapped().version, SaveLoad.SAVE_VERSION, "outer schema is the current version")
	_dispose(game)


func _test_missing_stamp() -> void:
	var legacy := _source.duplicate(true)
	legacy.erase("away")
	_seed_save(legacy)
	var game := _save_spawn(T0 + 1000000000)
	var events := _watch(game)
	_assert_true(game.load_game(), "unstamped legacy KR save loads")
	_assert_variants_equal(legacy, _without_stamp(game), "legacy KR state restores unchanged")
	_assert_false(game.away_active(), "missing stamp grants no credit")
	_assert_equal(events, {"reports": [], "progress": []}, "missing stamp emits no away signals")
	_assert_true(game.save_game(false), "legacy KR next save writes")
	_assert_equal(_read_wrapped().game.away.saved_at, T0 + 1000000000, "legacy KR gains the current injected stamp")
	_dispose(game)


func _test_apply_only() -> void:
	var game := _save_spawn(T0 + 3600)
	var events := _watch(game)
	_assert_true(game.apply_snapshot(_source), "old stamped snapshot applies")
	var expected := _source.duplicate(true)
	expected.erase("away")
	_assert_variants_equal(expected, _without_stamp(game), "apply_snapshot restores without advancing a tick")
	_assert_false(game.away_active(), "apply_snapshot never starts catch-up")
	_assert_equal(events, {"reports": [], "progress": []}, "apply_snapshot emits no away signals")
	_dispose(game)


func _test_no_clock() -> void:
	var game := _restore()
	game.set_away_clock(Callable())
	_assert_equal(game.create_snapshot().away.saved_at, 0, "invalid clock has a deterministic zero stamp")
	_seed_save(_source)
	var events := _watch(game)
	_assert_true(game.load_game(), "LOAD without an injected clock still succeeds")
	_assert_false(game.away_active(), "invalid clock cannot credit an absence")
	_assert_equal(events, {"reports": [], "progress": []}, "invalid clock emits no return-card signals")
	_assert_true(game.save_game(false), "invalid clock does not prevent saves")
	_assert_equal(_read_wrapped().game.away.saved_at, 0, "next save uses zero without a wall-clock fallback")
	_dispose(game)


func _test_same_session() -> void:
	var clock: Array[int] = [T0]
	var game := _restore()
	game.set_away_clock(func() -> int: return clock[0])
	game.user_paused = true
	_assert_true(game.save_game(false), "same-session paused vault saves")
	var saved := game.create_snapshot()
	var events := _watch(game)
	clock[0] += 1200
	_assert_true(game.load_game(), "same-session LOAD succeeds after twenty paused minutes")
	var actual := game.create_snapshot()
	actual["away"] = saved.away
	_assert_variants_equal(saved, actual, "same-session LOAD only restores the saved simulation")
	_assert_true(game.user_paused, "same-session LOAD stays paused")
	_assert_false(game.away_active(), "same-session paused time grants no credit")
	_assert_equal(events, {"reports": [], "progress": []}, "same-session LOAD emits no away signals")
	_dispose(game)


func _test_cold(seconds: int, ticks: int) -> void:
	_seed_save(_source)
	var original := FileAccess.get_file_as_string(AWAY_SAVE)
	var game := _save_spawn(T0 + seconds)
	var events := _watch(game)
	_assert_true(game.load_game(), "cold LOAD succeeds")
	_assert_equal(game.away_active(), ticks > 0, "cold LOAD activates only for positive credit")
	_assert_true(game.user_paused, "cold LOAD starts paused")
	if ticks == 0:
		_assert_equal(events, {"reports": [], "progress": []}, "short or reversed absence shows nothing")
		_assert_equal(FileAccess.get_file_as_string(AWAY_SAVE), original, "no-credit LOAD writes nothing")
		var expected := _source.duplicate(true)
		expected.erase("away")
		_assert_variants_equal(expected, _without_stamp(game), "no-credit LOAD does not advance the vault")
		_assert_true(game.save_game(false), "next save succeeds after no credit")
		_assert_equal(_read_wrapped().game.away.saved_at, T0 + seconds, "next save restamps even when the clock moved back")
	else:
		_finish(game)
		_assert_equal(events.reports.size(), 1, "cold replay emits exactly one summary")
		if not events.reports.is_empty():
			var report: Dictionary = events.reports[0]
			_assert_equal(report.credited_ticks, ticks, "cold LOAD uses the exact curve credit")
			_assert_equal(report.ran_ticks, ticks, "healthy cold LOAD runs every credited tick")
			_assert_equal(report.away_seconds, seconds, "report records the injected absence")
			_assert_equal(report.capped, ticks == AWAY.CAP_TICKS, "large forward jump reports the cap")
		_assert_equal(_read_wrapped().game.away.saved_at, T0 + seconds, "finished replay restamps the save")
		_assert_true(game.user_paused, "finished cold replay stays paused")
		var completed := _without_stamp(game)
		_dispose(game)
		game = _save_spawn(T0 + seconds)
		events = _watch(game)
		_assert_true(game.load_game(), "second cold LOAD at the same time succeeds")
		_assert_false(game.away_active(), "restamped save cannot credit the absence twice")
		_assert_equal(events, {"reports": [], "progress": []}, "second cold LOAD has no return card signals")
		_assert_variants_equal(completed, _without_stamp(game), "second LOAD restores the exact completed vault")
	_dispose(game)


func _test_interrupted() -> void:
	_seed_save(_source)
	var game := _save_spawn(T0 + 300)
	var baseline_events := _watch(game)
	_assert_true(game.load_game(), "uninterrupted reference LOAD succeeds")
	_finish(game)
	var expected := game.create_snapshot()
	var expected_report: Dictionary = baseline_events.reports[0]
	_dispose(game)
	_seed_save(_source)
	var original := FileAccess.get_file_as_string(AWAY_SAVE)
	game = _save_spawn(T0 + 300)
	game.away_ticks_per_frame = 1
	_assert_true(game.load_game(), "interrupted LOAD starts")
	for slice in 37:
		game._process(1.0 / 30.0)
		_assert_equal(FileAccess.get_file_as_string(AWAY_SAVE), original, "slice %d leaves the pre-replay save intact" % slice)
	_assert_true(game.away_active(), "test kills an unfinished replay")
	_dispose(game)
	game = _save_spawn(T0 + 300)
	var events := _watch(game)
	_assert_true(game.load_game(), "replacement process loads the untouched file")
	_finish(game)
	_assert_equal(events.reports.size(), 1, "replacement process finishes exactly once")
	if not events.reports.is_empty():
		_assert_variants_equal(expected_report, events.reports[0], "replacement credits the identical full absence")
	_assert_variants_equal(expected, game.create_snapshot(), "retry result is identical to the uninterrupted replay")
	_dispose(game)


func _test_lifecycle() -> void:
	var clock: Array[int] = [T0]
	var game := _restore()
	game.set_away_clock(func() -> int: return clock[0])
	var events := _watch(game)
	_remove_test_save(AWAY_SAVE)
	game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_assert_false(FileAccess.file_exists(AWAY_SAVE), "resume without pause writes nothing")
	_assert_equal(events, {"reports": [], "progress": []}, "resume without pause grants nothing")
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	clock[0] += 600
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_assert_false(FileAccess.file_exists(AWAY_SAVE), "desktop focus events write nothing")
	_assert_false(game.away_active(), "desktop focus changes never replay")
	clock[0] = T0
	game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_assert_equal(_read_wrapped().game.away.saved_at, T0, "first mobile pause saves immediately")
	var paused_bytes := FileAccess.get_file_as_string(AWAY_SAVE)
	clock[0] = T0 + 100
	game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_assert_equal(FileAccess.get_file_as_string(AWAY_SAVE), paused_bytes, "duplicate pause neither saves nor moves the latch")
	clock[0] = T0 + 600
	game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_assert_true(game.away_active(), "resume after ten minutes starts catch-up")
	game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	game._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_assert_equal(FileAccess.get_file_as_string(AWAY_SAVE), paused_bytes, "pause, resume and quit during replay do not write")
	_finish(game)
	_assert_equal(events.reports.size(), 1, "mobile lifecycle finishes only once")
	if not events.reports.is_empty():
		_assert_equal(events.reports[0].credited_ticks, 666, "latched six hundred seconds earns exactly 666 ticks")
		_assert_equal(events.reports[0].ran_ticks, 666, "healthy resumed vault runs exactly 666 ticks")
	var completed := game.create_snapshot()
	var signal_counts := [events.reports.size(), events.progress.size()]
	clock[0] = T0 + 1200
	game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_assert_false(game.away_active(), "duplicate resume cannot reuse the latch")
	_assert_equal([events.reports.size(), events.progress.size()], signal_counts, "duplicate resume emits nothing")
	var after := game.create_snapshot()
	after["away"] = completed.away
	_assert_variants_equal(completed, after, "duplicate resume advances nothing")
	_dispose(game)


func _test_short_resume() -> void:
	var clock: Array[int] = [T0]
	var game := _restore()
	game.set_away_clock(func() -> int: return clock[0])
	game.begin_shift()
	var before := game.keep_running_seconds
	game._process(0.09)
	_assert_approximately(game.keep_running_seconds, before, 0.000001, "partial frame has not reached a tick")
	var events := _watch(game)
	game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	clock[0] += 299
	game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_assert_false(game.away_active(), "short mobile switch grants no replay")
	_assert_equal(events, {"reports": [], "progress": []}, "short mobile switch emits no card signals")
	game._process(0.02)
	_assert_approximately(game.keep_running_seconds, before, 0.000001, "resume discarded the pre-background fractional frame")
	game._process(0.09)
	_assert_approximately(game.keep_running_seconds, before + VaultGame.SIMULATION_TICK, 0.000001, "ordinary stepping resumes from the cleared accumulator")
	_dispose(game)


func _test_quit() -> void:
	var game := _restore(T0 + 123)
	_remove_test_save(AWAY_SAVE)
	game.user_paused = true
	game._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_assert_true(FileAccess.file_exists(AWAY_SAVE), "eligible paused vault saves on close")
	_assert_equal(_read_wrapped().game.away.saved_at, T0 + 123, "quit stamps the injected quit time")
	_assert_true(auto_accept_quit, "the engine's normal auto-quit policy is unchanged")
	_dispose(game)


func _test_valid_stamps() -> void:
	_assert_equal(SaveLoad.SAVE_VERSION, 3, "SAVE_VERSION is three")
	for value: Variant in [0, T0, AWAY.MAX_UNIX, float(T0)]:
		var snapshot := _source.duplicate(true)
		snapshot.away = {"version": 1.0, "saved_at": value}
		var game := _save_spawn()
		_assert_true(game.apply_snapshot(snapshot), "integral version and saved_at %s are accepted" % str(value))
		_assert_false(game.away_active(), "valid apply_snapshot is still not a credit hook")
		_dispose(game)


func _malformed_cases() -> Array:
	return [
		["string", "garbage"], ["array", []], ["null", null], ["number", 1],
		["missing version", {"saved_at": T0}], ["missing stamp", {"version": 1}],
		["extra key", {"version": 1, "saved_at": T0, "extra": true}],
		["version zero", {"version": 0, "saved_at": T0}],
		["version two", {"version": 2, "saved_at": T0}],
		["version string", {"version": "1", "saved_at": T0}],
		["version fraction", {"version": 1.5, "saved_at": T0}],
		["version bool", {"version": true, "saved_at": T0}],
		["negative stamp", {"version": 1, "saved_at": -1}],
		["stamp over maximum", {"version": 1, "saved_at": 253402300800}],
		["fractional stamp", {"version": 1, "saved_at": 1.5}],
		["string stamp", {"version": 1, "saved_at": "x"}],
		["null stamp", {"version": 1, "saved_at": null}],
		["bool stamp", {"version": 1, "saved_at": true}],
		["NaN stamp", {"version": 1, "saved_at": NAN}],
	]


func _fingerprint(game: VaultGame) -> Dictionary:
	var buildings: Array[int] = []
	var residents: Array[int] = []
	for building: VaultBuilding in game.buildings:
		buildings.append(building.get_instance_id())
	for resident: VaultResident in game.residents:
		residents.append(resident.get_instance_id())
	return {
		"snapshot": game.create_snapshot(), "buildings": buildings, "residents": residents,
		"jobs": game.job_system.jobs.duplicate(true),
		"power": [game.power_grid.supply, game.power_grid.demand],
		"ui": [game.active_tool, game.selected_building_id, game.selected_resident_id, game.user_paused],
		"milestones": game.milestone_status().duplicate(true),
	}


func _write_malformed(snapshot: Dictionary) -> void:
	_remove_test_save(AWAY_SAVE)
	var file := FileAccess.open(AWAY_SAVE, FileAccess.WRITE)
	_assert_true(file != null, "malformed JSON fixture opens")
	if file == null:
		return
	file.store_string(JSON.stringify({"version": 1, "game": snapshot}, "", true, true))
	file.close()


func _assert_rejected(game: VaultGame, bad: Dictionary) -> void:
	var before := _fingerprint(game)
	# NaN cannot be represented in JSON: direct apply proves that exact variant;
	# its JSON null representation must still be rejected through player LOAD.
	_assert_false(game.apply_snapshot(bad), "apply_snapshot rejects the exact malformed value")
	_assert_variants_equal(before, _fingerprint(game), "rejected apply preserves all live state and nodes")
	var json_bad := bad.duplicate(true)
	if json_bad.get("away") is Dictionary and typeof(json_bad.away.get("saved_at")) == TYPE_FLOAT and not is_finite(float(json_bad.away.saved_at)):
		json_bad.away.saved_at = null
	_write_malformed(json_bad)
	_assert_false(game.load_game(), "player LOAD rejects the malformed field")
	_assert_equal(game.status_message, REJECTED_MESSAGE, "snapshot validation rejects it rather than the wrapper")
	_assert_variants_equal(before, _fingerprint(game), "rejected LOAD preserves all live state and nodes")


func _test_rejected(game: VaultGame, value: Variant) -> void:
	var bad := _source.duplicate(true)
	bad["away"] = value
	_assert_rejected(game, bad)


func _test_nonkr_stamp() -> void:
	var game := _save_spawn()
	var bad := game.create_snapshot()
	bad["away"] = {"version": 1, "saved_at": T0}
	_assert_rejected(game, bad)
	_dispose(game)


# Copied from 9e5307b5's create_snapshot and _create_base_snapshot (read-only git show).
# Keep the old conditions independent of the new writer for byte-compatibility proof.
func _base_writer_snapshot(game: VaultGame) -> Dictionary:
	var buildings: Array = []
	for building: VaultBuilding in game.buildings:
		buildings.append(building.serialize())
	var residents: Array = []
	for resident: VaultResident in game.residents:
		residents.append(resident.serialize())
	var snapshot := {
		"map": game.map_grid.serialize(), "buildings": buildings, "residents": residents,
		"food": game.food_system.serialize(), "oxygen": game.oxygen_system.serialize(),
		"day": game.day_cycle.serialize(), "breach": game.breach_system.serialize(),
		"wing_orders": {"claimed": game.wing_orders_claimed.duplicate()},
		"jobs": game.job_system.serialize(), "next_building_id": game.next_building_id,
		"camera": [game.world_camera.position.x, game.world_camera.position.y, game.world_camera.zoom.x],
		"ended": game.ended, "outcome": game.outcome, "wing_seed": game.wing_seed,
	}
	if game.map_grid.layout_seed != VaultGame.LEGACY_WING_SEED:
		snapshot["map_layout"] = VaultGame.MAP_LAYOUT_SEEDED
	if game.crew_traits_version == VaultGame.CREW_TRAITS_V1:
		snapshot["crew_traits"] = VaultGame.CREW_TRAITS_V1
	if game.sublevel != WingRecords.BASE_SUBLEVEL:
		snapshot["sublevel"] = {"version": VaultGame.SUBLEVEL_SAVE_VERSION, "level": game.sublevel}
	if game.wing_perk != "":
		snapshot["perk"] = {"version": VaultGame.PERK_SAVE_VERSION, "id": game.wing_perk}
	if game.supply_cache_enabled:
		snapshot[VaultGame.SUPPLY_CACHE_KEY] = {
			"version": 1, "position": [game.map_grid.supply_cache_cell.x, game.map_grid.supply_cache_cell.y],
			"announced": game.supply_cache_announced, "claimed": game.supply_cache_claimed,
		}
	if not game.death_recap.is_empty():
		snapshot[VaultGame.DEATH_RECAP_KEY] = game.death_recap.duplicate(true)
	if game.reclaim_active:
		snapshot[VaultGame.RECLAIM_KEY] = {"version": VaultGame.RECLAIM_VERSION, "elapsed": game.reclaim_elapsed, "paid": game.reclaim_paid}
	if game.idle_start_stage == 1:
		snapshot[VaultGame.IDLE_START_KEY] = {"version": VaultGame.IDLE_START_VERSION, "stage": game.idle_start_stage}
	elif game.idle_start_stage == 2:
		snapshot[VaultGame.IDLE_START_KEY] = {"version": VaultGame.IDLE_START_VERSION_STEP3, "stage": game.idle_start_stage}
	if game.keep_running:
		snapshot[VaultGame.KEEP_RUNNING_KEY] = {"version": VaultGame.KEEP_RUNNING_VERSION, "seconds": game.keep_running_seconds}
		snapshot[VaultGame.ANNEX_KEY] = {
			"version": VaultGame.ANNEX_VERSION, "meals": game.annex_meals, "salvage": game.annex_salvage,
			"reserve": game.annex_reserve, "done": game.annex_done,
		}
		if not game.milestone_claimed_ids.is_empty() or game.milestone_anniversaries > 0:
			snapshot[VaultGame.MILESTONES_KEY] = {
				"version": 1, "claimed": game.milestone_claimed_ids.duplicate(), "anniversaries": game.milestone_anniversaries,
			}
	# The base's _cook_auto_snapshot conditional and payload are copied too.
	if not game.cook_auto_building_ids.is_empty() or not game.cook_auto_vetoed.is_empty() or game.cook_auto_episode_used or game.cook_auto_started_reclaim or game.reclaim_paused:
		var vetoed: Array = []
		for kind: Variant in game.cook_auto_vetoed:
			vetoed.append(int(kind))
		vetoed.sort()
		snapshot[VaultGame.COOK_AUTO_KEY] = {
			"version": VaultGame.COOK_AUTO_VERSION, "ids": game.cook_auto_building_ids.duplicate(), "vetoed": vetoed,
			"episode": game.cook_auto_episode_used, "started_reclaim": game.cook_auto_started_reclaim,
			"paused": game.reclaim_paused, "alert_left": game._cook_auto_reclaim_alert_left,
		}
	return snapshot


func _test_clock_back() -> void:
	var writer := _restore(T0)
	_remove_test_save(AWAY_SAVE)
	_assert_true(writer.save_game(false), "the KR vault saves at T0")
	_dispose(writer)
	# The process starts an hour after the save, then the device clock jumps back past the stamp.
	var clock: Array[int] = [T0 + 3600]
	var game := _save_spawn(T0 + 3600)
	game.set_away_clock(func() -> int: return clock[0])
	var events := _watch(game)
	clock[0] = T0 - 3600
	var original := FileAccess.get_file_as_string(AWAY_SAVE)
	_assert_true(game.load_game(), "LOAD after the clock moved back succeeds")
	_assert_false(game.away_active(), "a stamp in the future earns no catch-up")
	_assert_equal(events, {"reports": [], "progress": []}, "a clock moved back shows nothing")
	_assert_equal(FileAccess.get_file_as_string(AWAY_SAVE), original, "a clock moved back writes nothing on LOAD")
	_assert_true(game.save_game(false), "the next save succeeds")
	_assert_equal(_read_wrapped().game.away.saved_at, T0 - 3600, "the next save restamps to the moved-back clock")
	_dispose(game)
	var mobile_clock: Array[int] = [T0]
	var mobile := _restore(T0)
	mobile.set_away_clock(func() -> int: return mobile_clock[0])
	var mobile_events := _watch(mobile)
	mobile._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	mobile_clock[0] = T0 - 3600
	mobile._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_assert_false(mobile.away_active(), "RESUME with the clock an hour back earns nothing")
	_assert_equal(mobile_events, {"reports": [], "progress": []}, "RESUME with the clock back shows nothing")
	_dispose(mobile)
