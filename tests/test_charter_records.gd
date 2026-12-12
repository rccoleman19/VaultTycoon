extends "res://tests/test_runner.gd"

# VAULT CHARTER records: isolated sidecars, exact on-disk schemas, read-only legacy migration,
# stars derived from distinct persisted keys, and unchanged pre-win readers with ranks present.

var _dir := ""


func _run() -> void:
	_run_case("charter_records_v1_v2_migrate_read_only", _test_migrate_read_only)
	_run_case("charter_records_v3_exact_and_integral", _test_exact_and_integral)
	_run_case("charter_distinct_key_max_merge_cap_three", _test_distinct_max_cap)
	_run_case("charter_pre_win_readers_identical", _test_pre_win_readers)
	print("")
	if _failure_count == 0:
		print("CHARTER RECORDS TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("CHARTER RECORDS TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _store() -> WingRecords:
	_dir = "user://test_charter_records_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_dir))
	var store := WingRecords.new()
	store.path = _dir + "/wing_records.json"
	_assert_false(store.path == WingRecords.DEFAULT_PATH, "uses an isolated records sidecar")
	return store


func _put(path: String, document: Dictionary) -> String:
	var bytes := JSON.stringify(document)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(bytes)
	file.close()
	return bytes


func _bytes(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "<missing>"


func _files() -> PackedStringArray:
	return DirAccess.get_files_at(ProjectSettings.globalize_path(_dir))


func _cleanup() -> void:
	for name in _files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_dir + "/" + name))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_dir))


func _entry(won: bool, stars: Variant, day: int, annex: bool, rank: int) -> Dictionary:
	return {"ever_won": won, "best_stars": stars, "best_day": day, "annex": annex, "best_rank": rank}


func _test_migrate_read_only() -> void:
	_assert_equal(WingRecords.VERSION, 3, "the writer is records version 3")
	for version in [1, 2]:
		var store := _store()
		var historical := {"ever_won": true, "best_stars": 2, "best_day": 7}
		if version == 2:
			historical["annex"] = true
			historical["best_day"] = 999
		var key := "07-1092" if version == 1 else "03-1092"
		var level := 7 if version == 1 else 3
		var wings := {}
		wings[key] = historical
		var original := _put(store.path, {"version": version, "wings": wings})
		var normalized := _entry(true, 2, 7 if version == 1 else 999, version == 2, 0)
		_assert_equal(int(store.read().status), WingRecords.Status.VALID, "v%d remains valid" % version)
		_assert_equal(store.get_record(4242, level), normalized, "v%d gains only rank zero in memory" % version)
		_assert_equal(typeof(store.get_record(4242, level).best_rank), TYPE_INT, "v%d normalized rank is an int" % version)
		_assert_equal(store.charter_stars(), 0, "v%d wins do not imply a rank-13 star" % version)
		_assert_equal(store.unlocked_sublevel(), 6 if version == 1 else 3, "v%d keeps its ladder unlock" % version)
		_assert_true(store.has_win_on(level), "v%d retains the win" % version)
		_assert_equal(_bytes(store.path), original, "v%d readers leave the primary byte-identical" % version)
		_assert_equal(_files(), PackedStringArray(["wing_records.json"]), "v%d readers create no side files" % version)
		_assert_true(store.record(4242, false, null, 1, level), "v%d upgrades on a later successful write" % version)
		var expected := {}
		expected[key] = normalized
		_assert_variants_equal({"version": 3, "wings": expected}, JSON.parse_string(_bytes(store.path)), "v%d upgrade writes exactly the v3 document" % version)
		_assert_equal(_files(), PackedStringArray(["wing_records.json"]), "v%d upgrade retires temporary files" % version)
		_cleanup()


func _test_exact_and_integral() -> void:
	var store := _store()
	for rank: Variant in [0, 1, 12, 13, 999, 0.0, 13.0, 999.0]:
		var entry := _entry(true, 3, 999, true, 0)
		entry["best_rank"] = rank
		var original := _put(store.path, {"version": 3, "wings": {"03-FFFF": entry}})
		_assert_equal(int(store.read().status), WingRecords.Status.VALID, "integral rank %s is accepted" % str(rank))
		_assert_equal(store.get_record(0xFFFF, 3), _entry(true, 3, 999, true, int(rank)), "rank %s reads all five exact fields" % str(rank))
		_assert_equal(typeof(store.get_record(0xFFFF, 3).best_rank), TYPE_INT, "rank %s normalizes to int" % str(rank))
		_assert_equal(store.charter_stars(), 1 if int(rank) >= 13 else 0, "rank %s has the exact star threshold" % str(rank))
		_assert_equal(_bytes(store.path), original, "valid v3 read leaves bytes alone")
	var invalid: Array = []
	for rank: Variant in [-1, 1000, true, false, 12.5, null, "13", [], {}]:
		var entry := _entry(true, 3, 999, true, 0)
		entry["best_rank"] = rank
		invalid.append(entry)
	var four := _entry(true, 3, 7, false, 0)
	four.erase("best_rank")
	invalid.append(four)
	var six := _entry(true, 3, 7, false, 13)
	six["extra"] = 1
	invalid.append(six)
	var swapped := _entry(true, 3, 7, false, 13)
	swapped.erase("annex")
	swapped["extra"] = false
	invalid.append(swapped)
	invalid.append(_entry(false, null, 7, false, 13))
	for index in invalid.size():
		var original := _put(store.path, {"version": 3, "wings": {"07-1092": invalid[index]}})
		_assert_equal(int(store.read().status), WingRecords.Status.CORRUPT, "malformed v3 entry %d is rejected whole" % index)
		_assert_equal(store.get_record(4242), {}, "malformed entry %d never leaks a partial record" % index)
		_assert_equal(store.charter_stars(), 0, "malformed entry %d grants no star" % index)
		_assert_equal(_bytes(store.path), original, "malformed entry %d is not rewritten by reading" % index)
		_assert_equal(_files(), PackedStringArray(["wing_records.json"]), "malformed entry %d creates no repair files" % index)
	_put(store.path, {"version": 3, "wings": {"07-1092": _entry(false, null, 7, false, 0)}})
	_assert_equal(store.get_record(4242), _entry(false, null, 7, false, 0), "an unwon entry accepts exactly rank zero")
	for version in [4, 5, 999]:
		var future := _put(store.path, {"version": version, "wings": {"new": {"future": true}}})
		_assert_equal(int(store.read().status), WingRecords.Status.UNSUPPORTED, "version %d is newer" % version)
		_assert_false(store.record(4242, true, 3, 7, 7, false, 13), "version %d refuses a rank write" % version)
		_assert_equal(_bytes(store.path), future, "version %d stays byte-identical" % version)
		_assert_equal(_files(), PackedStringArray(["wing_records.json"]), "version %d creates no side files" % version)
	_cleanup()


func _test_distinct_max_cap() -> void:
	var store := _store()
	_assert_equal(WingRecords.CHARTER_MAX, 3, "the star cap is exactly three")
	_assert_false(store.record(0, true, 3, 7, 7, false, 13), "seed zero cannot earn a star")
	_assert_false(store.record(4242, false, null, 7, 7, false, 13), "a never-won key cannot carry rank")
	_assert_false(store.record(4242, true, 3, 7, 7, false, -1), "negative submitted rank is refused")
	_assert_false(store.record(4242, true, 3, 7, 7, false, 1000), "rank above 999 is refused")
	_assert_equal(_files().size(), 0, "refused submissions create no files")
	_assert_equal(store.charter_stars(), 0, "no records means no stars")
	_assert_true(store.record(4242, true, 2, 23, 7, true, 12), "rank 12 records without a star")
	_assert_equal(store.charter_stars(), 0, "a high grade and Annex never substitute for rank 13")
	var before := _bytes(store.path)
	store.fail_step = "promote"
	_assert_false(store.record(4242, true, 3, 30, 7, true, 13), "an unpromoted rank-13 submission fails")
	_assert_equal(_bytes(store.path), before, "failed rank write leaves exact sidecar bytes")
	_assert_equal(store.charter_stars(), 0, "stars come from persisted records, not submissions")
	store.fail_step = ""
	_assert_true(store.record(4242, true, 1, 8, 7, false, 13), "the first rank-13 completion promotes")
	_assert_equal(store.charter_stars(), 1, "one distinct key earns one star")
	for rank in [13, 12, 0, 999, 13]:
		_assert_true(store.record(4242, true, 1, 7, 7, false, rank), "replay rank %d merges" % rank)
		_assert_equal(store.charter_stars(), 1, "replay rank %d cannot count the same key twice" % rank)
	_assert_equal(store.get_record(4242), _entry(true, 2, 23, true, 999), "every maximum and OR flag survives replay")
	_assert_true(store.record(4242, false, null, 24), "a later loss still merges")
	_assert_equal(store.get_record(4242), _entry(true, 2, 24, true, 999), "a loss advances day and preserves best rank")
	_assert_true(store.record(4242, true, 3, 7, 6, false, 13), "the same seed on another sublevel is a distinct key")
	_assert_equal(store.charter_stars(), 2, "sublevel participates in star identity")
	_assert_true(store.record(7, true, null, 7, 7, false, 13), "another seed is a distinct key")
	_assert_equal(store.charter_stars(), 3, "three keys earn three stars")
	_assert_true(store.record(8, true, 1, 7, 3, false, 13), "a fourth completed key is still recorded")
	_assert_true(store.record(9, true, 3, 999, 4, true, 999), "a fifth completed key is still recorded")
	_assert_equal(store.charter_stars(), 3, "four or more completed keys stay capped at three")
	_assert_variants_equal({"version": 3, "wings": {
		"07-1092": _entry(true, 2, 24, true, 999),
		"06-1092": _entry(true, 3, 7, false, 13),
		"07-0007": _entry(true, null, 7, false, 13),
		"03-0008": _entry(true, 1, 7, false, 13),
		"04-0009": _entry(true, 3, 999, true, 999),
	}}, JSON.parse_string(_bytes(store.path)), "the exact sidecar keeps all five keys and all their fields")
	_assert_equal(_files(), PackedStringArray(["wing_records.json"]), "successful writes leave only the primary")
	_cleanup()


func _reader_state(game: VaultGame) -> Dictionary:
	var wins: Array = []
	for level in range(3, 8):
		wins.append(game.wing_records().has_win_on(level))
	var badges: Array = []
	for stars in range(1, 4):
		badges.append(game.wing_records().has_annex_badge_with_stars(stars))
	return {
		"store_sublevel": game.wing_records().unlocked_sublevel(),
		"game_sublevel": game.unlocked_sublevel(),
		"start_sublevel": game.start_sublevel_for(4242),
		"perks": game.unlocked_perks(),
		"annex_levels": game.wing_records().annex_badge_sublevels(),
		"annex_grades": badges,
		"wins": wins,
	}


func _test_pre_win_readers() -> void:
	var store := _store()
	var fixtures := [
		{},
		{"07-0001": _entry(false, null, 6, false, 0)},
		{"07-0001": _entry(true, 1, 7, false, 13)},
		{"07-0001": _entry(true, 2, 99, true, 13), "07-0002": _entry(true, 2, 9, true, 999)},
		{"07-0001": _entry(true, 2, 99, true, 13), "05-0002": _entry(true, 3, 999, true, 999), "03-0003": _entry(true, null, 7, false, 12), "04-0004": _entry(false, null, 5, false, 0)},
	]
	var expected := [
		[7, [], 0, [false, false, false], [false, false, false, false, false]],
		[7, [], 0, [false, false, false], [false, false, false, false, false]],
		[6, ["provisioning"], 0, [false, false, false], [false, false, false, false, true]],
		[6, ["provisioning", "bunkroom"], 1, [true, true, false], [false, false, false, false, true]],
		[3, ["provisioning", "floodlight", "volunteer", "bunkroom", "grow_nook", "relay_lumen"], 2, [true, true, true], [true, false, true, false, true]],
	]
	var game := _spawn_game()
	game.records_path = store.path
	for index in fixtures.size():
		var v3: Dictionary = fixtures[index]
		var v2 := v3.duplicate(true)
		for key: String in v2:
			(v2[key] as Dictionary).erase("best_rank")
		var before := _put(store.path, {"version": 2, "wings": v2})
		game.new_game(false, 4242)
		_assert_true(game.records_enabled(), "fixture %d uses enabled records" % index)
		var baseline := _reader_state(game)
		_assert_equal([baseline.store_sublevel, baseline.perks, baseline.annex_levels, baseline.annex_grades, baseline.wins], expected[index], "fixture %d v2 reader outputs have exact historical meanings" % index)
		var snapshot := JSON.stringify(game.create_snapshot())
		var status := game.status_message
		_assert_equal(_bytes(store.path), before, "fixture %d migrated pre-win readers are read-only" % index)
		before = _put(store.path, {"version": 3, "wings": v3})
		game.new_game(false, 4242)
		_assert_equal(_reader_state(game), baseline, "fixture %d ranks never alter pre-win unlocks, perks or badges" % index)
		_assert_equal(JSON.stringify(game.create_snapshot()), snapshot, "fixture %d rank-bearing records leave pre-win snapshots byte-identical" % index)
		_assert_equal(game.status_message, status, "fixture %d rank-bearing records leave NEW WING status byte-identical" % index)
		_assert_equal(_bytes(store.path), before, "fixture %d v3 pre-win readers are read-only" % index)
	game.new_game(false, 0)
	_assert_false(game.records_enabled(), "seed zero disables records even with an explicit path")
	_assert_equal(game.unlocked_perks(), [], "seed zero receives no perks from rank-bearing records")
	_assert_equal(game.unlocked_sublevel(), 7, "seed zero still starts at 07")
	game.records_path = ""
	game.new_game(false, 4242)
	_assert_false(game.records_enabled(), "the test tree defaults to records off")
	_assert_equal(game.unlocked_perks(), [], "records off still means no perks")
	_assert_equal(game.unlocked_sublevel(), 7, "records off still means only 07")
	_dispose(game)
	_cleanup()
