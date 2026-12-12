extends "res://tests/fabricator_base.gd"

# SAVE GATE (slice 7): v2 file names with wrapper version 4 (slice 9; same v2 names), v1 read anywhere, a read-only legacy
# fallback for the default slot only, newer saves refused from the header (primary or backup) and
# never written over by any writer, and refusals surfaced in the existing labels.

const CUSTOM := "user://save_gate_custom.json"
const CUSTOM_B := "user://save_gate_custom_b.json"
const SAVED := "Your local victory state has been saved."
const NOT_SAVED := "This build did not save over a newer save."
const LAUNCH_LINE := SaveLoad.NEWER_MESSAGE + " This build will not save over it."
const UNSUPPORTED := "The local save uses an unsupported version."
const SLOTS: Array[String] = [SaveLoad.DEFAULT_PATH, SaveLoad.CHECKPOINT_PATH, SaveLoad.LEGACY_PATH, SaveLoad.LEGACY_CHECKPOINT_PATH, CUSTOM, CUSTOM_B]

var _sl: SaveLoad
var _snap: Dictionary


func _run() -> void:
	root.size = Vector2i(1280, 720)
	# This suite writes and clears the real default and legacy slots: only ever in a user dir that
	# holds none of them (check.sh and solo runs use a fresh XDG_DATA_HOME), never over a player's save.
	for path: String in [SaveLoad.DEFAULT_PATH, SaveLoad.CHECKPOINT_PATH, SaveLoad.LEGACY_PATH, SaveLoad.LEGACY_CHECKPOINT_PATH]:
		for suffix: String in ["", ".tmp", ".bak"]:
			if FileAccess.file_exists(path + suffix):
				printerr("SAVE GATE TESTS NOT RUN: %s%s already exists in %s; run in a fresh user dir (scripts/check.sh)." % [path, suffix, OS.get_user_data_dir()])
				quit(1)
				return
	_sl = SaveLoad.new()
	_clear()
	var source := _pre_win()
	_snap = _round(source.create_snapshot())
	_dispose(source)
	_run_case("paths isolate old builds: v2 names, version 4, no legacy file", _test_paths)
	_run_case("versions at any path: 1, 2, 3 and 4 load, malformed refused, 5+ newer", _test_versions)
	_run_case("legacy migration is read-only", _test_legacy_migration)
	_run_case("a v2 primary or backup blocks the legacy fallback", _test_v2_blocks_legacy)
	_run_case("custom paths and the checkpoint never read legacy", _test_custom_no_fallback)
	_run_case("a newer primary is terminal", _test_future_primary)
	_run_case("a newer backup refuses loads and writes", _test_future_backup)
	_run_case("the write guard covers every writer, statelessly", _test_guard_all_writers)
	_run_case("the header decides before the payload", _test_header_first)
	_run_case("an endgame vault round trips through the current version and migrates from v1", _test_endgame_roundtrip)
	await _run_frame_case("launch and LOAD: legacy, v2 and newer slots", _test_launch_matrix)
	_run_case("Retry: newer checkpoint, legacy checkpoint, v2 checkpoint", _test_retry_matrix)
	_run_case("refusal feedback: day start and outcome sentence", _test_refusal_feedback)
	_clear()
	_sl.free()
	_finish_suite("SAVE GATE")


func _clear() -> void:
	for path: String in SLOTS:
		_remove_test_save(path)


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _wrap(version: Variant, game: Variant = null) -> String:
	return JSON.stringify({"version": version, "game": _snap if game == null else game})


func _version_on_disk(path: String) -> Variant:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed.get("version") if parsed is Dictionary else null


func _md5s(paths: Array) -> Array:
	var sums: Array = []
	for path: String in paths:
		sums.append([path, FileAccess.file_exists(path), FileAccess.get_md5(path) if FileAccess.file_exists(path) else ""])
	return sums


func _no_tmp(path: String, label: String) -> void:
	_assert_false(FileAccess.file_exists(path + ".tmp"), "%s: no .tmp left" % label)


func _assert_newer(result: Dictionary, label: String) -> void:
	_assert_false(bool(result.get("ok", true)), "%s: refused" % label)
	_assert_true(bool(result.get("newer", false)), "%s: marked newer" % label)
	_assert_equal(result.get("message"), SaveLoad.NEWER_MESSAGE, "%s: newer message" % label)
	_assert_false(result.has("snapshot"), "%s: no snapshot" % label)


func _assert_not_legacy(result: Dictionary, label: String) -> void:
	_assert_false(result.has("legacy"), "%s: no legacy flag" % label)
	_assert_true(result.get("message") != SaveLoad.LEGACY_MESSAGE, "%s: no legacy message" % label)


# A game on the player's real default slots (no tests/private_save.gd), as the shipped build runs.
func _default_game(begin := true) -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	game.set_process(false)
	if begin:
		game.begin_shift()
		game.user_paused = true
	return game


func _wing_json(game: VaultGame) -> String:
	return JSON.stringify(game.create_snapshot())


func _test_paths() -> void:
	_clear()
	_assert_equal(SaveLoad.SAVE_VERSION, 4, "SAVE_VERSION is 4")
	_assert_equal(SaveLoad.DEFAULT_PATH, "user://vault_wing_save_v2.json", "default slot has the v2 name")
	_assert_equal(SaveLoad.CHECKPOINT_PATH, "user://vault_wing_checkpoint_v2.json", "checkpoint has the v2 name")
	_assert_equal(SaveLoad.LEGACY_PATH, "user://vault_wing_save.json", "legacy slot keeps the old name")
	_assert_equal(SaveLoad.LEGACY_CHECKPOINT_PATH, "user://vault_wing_checkpoint.json", "legacy checkpoint keeps the old name")
	var game := _default_game()
	_assert_true(game.save_game(false), "save_game writes")
	_assert_true(game._save_day_checkpoint(), "day checkpoint writes")
	_assert_equal(_version_on_disk(SaveLoad.DEFAULT_PATH), float(SaveLoad.SAVE_VERSION), "save wrapper is the current version")
	_assert_equal(_version_on_disk(SaveLoad.CHECKPOINT_PATH), float(SaveLoad.SAVE_VERSION), "checkpoint wrapper is the current version")
	_clear()
	game._on_day_started(2)
	_assert_equal(_version_on_disk(SaveLoad.DEFAULT_PATH), float(SaveLoad.SAVE_VERSION), "day-start autosave lands on v2")
	_assert_equal(_version_on_disk(SaveLoad.CHECKPOINT_PATH), float(SaveLoad.SAVE_VERSION), "day-start checkpoint lands on v2")
	_assert_true(_sl.save_snapshot(_snap).ok, "direct default save writes")
	_assert_equal(_version_on_disk(SaveLoad.DEFAULT_PATH), float(SaveLoad.SAVE_VERSION), "direct default save is the current version")
	for path: String in [SaveLoad.LEGACY_PATH, SaveLoad.LEGACY_CHECKPOINT_PATH]:
		for suffix: String in ["", ".tmp", ".bak"]:
			_assert_false(FileAccess.file_exists(path + suffix), "no %s%s created" % [path, suffix])
	_dispose(game)
	_clear()


func _test_versions() -> void:
	_clear()
	var expected := JSON.stringify(_snap)
	for path: String in [CUSTOM, SaveLoad.DEFAULT_PATH, SaveLoad.LEGACY_PATH, SaveLoad.CHECKPOINT_PATH]:
		for version: Variant in [1, 2, 3, 4, 1.0, 2.0, 3.0, 4.0]:
			_clear()
			_write(path, _wrap(version))
			var result := _sl.load_snapshot(path)
			_assert_true(bool(result.ok), "%s v%s loads" % [path, version])
			_assert_equal(result.get("message"), "Wing loaded.", "%s v%s: ordinary message" % [path, version])
			_assert_equal(JSON.stringify(result.get("snapshot")), expected, "%s v%s: same game" % [path, version])
		for version: Variant in [0, -1, 1.5, 2.5, true, false, "2", "1", null, [2], {"v": 2}]:
			_clear()
			_write(path, _wrap(version))
			var result := _sl.load_snapshot(path)
			_assert_false(bool(result.ok), "%s version %s refused" % [path, JSON.stringify(version)])
			_assert_equal(result.get("message"), UNSUPPORTED, "%s version %s: unsupported" % [path, JSON.stringify(version)])
			_assert_false(result.has("newer"), "%s version %s: not newer" % [path, JSON.stringify(version)])
		_clear()
		_write(path, JSON.stringify({"game": _snap}))
		_assert_equal(_sl.load_snapshot(path).get("message"), UNSUPPORTED, "%s missing version: unsupported" % path)
		for version: Variant in [SaveLoad.SAVE_VERSION + 1, SaveLoad.SAVE_VERSION + 1.0, SaveLoad.SAVE_VERSION + 2, 1000000, 1e300]:
			_clear()
			_write(path, _wrap(version))
			_assert_newer(_sl.load_snapshot(path), "%s version %s" % [path, JSON.stringify(version)])
	_clear()


func _test_legacy_migration() -> void:
	_clear()
	var legacy_text := _wrap(1)
	var expected := JSON.stringify(_snap)
	_write(SaveLoad.LEGACY_PATH, legacy_text)
	var result := _sl.load_snapshot(SaveLoad.DEFAULT_PATH)
	_assert_true(bool(result.ok), "legacy primary loads through the default slot")
	_assert_equal(result.get("message"), SaveLoad.LEGACY_MESSAGE, "legacy message")
	_assert_true(bool(result.get("legacy", false)), "legacy flag")
	_assert_equal(JSON.stringify(result.get("snapshot")), expected, "legacy game is the same game")
	_remove_test_save(SaveLoad.LEGACY_PATH)
	_write(SaveLoad.LEGACY_PATH + ".bak", legacy_text)
	result = _sl.load_snapshot(SaveLoad.DEFAULT_PATH)
	_assert_true(bool(result.ok), "legacy backup loads when the legacy primary is missing")
	_assert_equal(result.get("message"), SaveLoad.LEGACY_MESSAGE, "legacy backup: legacy message")
	_assert_true(bool(result.get("legacy", false)), "legacy backup: legacy flag")
	_write(SaveLoad.LEGACY_PATH, "{broken")
	result = _sl.load_snapshot(SaveLoad.DEFAULT_PATH)
	_assert_true(bool(result.ok) and result.get("message") == SaveLoad.LEGACY_MESSAGE, "damaged legacy primary recovers from the legacy backup")
	_remove_test_save(SaveLoad.LEGACY_PATH)
	_write(SaveLoad.LEGACY_PATH, legacy_text)
	_write(SaveLoad.LEGACY_PATH + ".bak", legacy_text + " ")
	_write(SaveLoad.LEGACY_CHECKPOINT_PATH, legacy_text + "  ")
	_write(SaveLoad.LEGACY_CHECKPOINT_PATH + ".bak", legacy_text + "   ")
	var legacy_files := [SaveLoad.LEGACY_PATH, SaveLoad.LEGACY_PATH + ".bak", SaveLoad.LEGACY_CHECKPOINT_PATH, SaveLoad.LEGACY_CHECKPOINT_PATH + ".bak"]
	var before := _md5s(legacy_files)
	var game := _default_game()
	_assert_true(game.load_game(), "LOAD migrates the legacy slot")
	_assert_equal(game.status_message, SaveLoad.LEGACY_MESSAGE, "LOAD shows the legacy message")
	_assert_variants_equal(before, _md5s(legacy_files), "legacy bytes unchanged after LOAD")
	_assert_false(FileAccess.file_exists(SaveLoad.DEFAULT_PATH), "LOAD alone writes no v2 file")
	# A failed save (temp slot blocked by a folder) leaves legacy untouched and creates nothing.
	DirAccess.make_dir_absolute(ProjectSettings.globalize_path(SaveLoad.DEFAULT_PATH + ".tmp"))
	_assert_false(game.save_game(false), "blocked save fails")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveLoad.DEFAULT_PATH + ".tmp"))
	_assert_variants_equal(before, _md5s(legacy_files), "legacy bytes unchanged after a failed save")
	_assert_false(FileAccess.file_exists(SaveLoad.DEFAULT_PATH), "failed save: no v2 file")
	_assert_true(game.save_game(false), "first save after migrating writes")
	_assert_equal(_version_on_disk(SaveLoad.DEFAULT_PATH), float(SaveLoad.SAVE_VERSION), "first save creates the v2 file")
	_assert_variants_equal(before, _md5s(legacy_files), "legacy bytes unchanged after a save")
	_assert_true(game._save_day_checkpoint(), "day checkpoint writes")
	_assert_equal(_version_on_disk(SaveLoad.CHECKPOINT_PATH), float(SaveLoad.SAVE_VERSION), "day checkpoint is v2")
	game._on_day_started(3)
	_assert_variants_equal(before, _md5s(legacy_files), "legacy bytes unchanged after a day checkpoint and autosave")
	for path: String in [SaveLoad.LEGACY_PATH, SaveLoad.LEGACY_CHECKPOINT_PATH]:
		_assert_false(bool(_sl.save_snapshot(_snap, path).ok), "a direct write to %s is refused" % path)
		_no_tmp(path, path)
	_assert_variants_equal(before, _md5s(legacy_files), "legacy bytes unchanged after direct writes")
	for entry: Array in before:
		_assert_true(entry[1], "%s still exists" % entry[0])
	result = _sl.load_snapshot(SaveLoad.DEFAULT_PATH)
	_assert_true(bool(result.ok), "v2 slot loads")
	_assert_not_legacy(result, "once v2 exists")
	_dispose(game)
	_clear()


func _test_v2_blocks_legacy() -> void:
	var states := [
		["corrupt v2 primary", "{broken", ""],
		["corrupt v2 backup only", "", "{broken"],
		["newer v2 primary", _wrap(SaveLoad.SAVE_VERSION + 1), ""],
		["newer v2 backup only", "", _wrap(SaveLoad.SAVE_VERSION + 1)],
		["unsupported v2 primary", _wrap(0), ""],
		["valid v2 primary", _wrap(2), ""],
		["valid v2 backup only", "", _wrap(2)],
	]
	for state: Array in states:
		_clear()
		_write(SaveLoad.LEGACY_PATH, _wrap(1))
		var legacy_md5 := FileAccess.get_md5(SaveLoad.LEGACY_PATH)
		if state[1] != "":
			_write(SaveLoad.DEFAULT_PATH, state[1])
		if state[2] != "":
			_write(SaveLoad.DEFAULT_PATH + ".bak", state[2])
		var result := _sl.load_snapshot(SaveLoad.DEFAULT_PATH)
		_assert_not_legacy(result, state[0])
		_assert_equal(FileAccess.get_md5(SaveLoad.LEGACY_PATH), legacy_md5, "%s: legacy untouched" % state[0])
	_clear()


func _test_custom_no_fallback() -> void:
	_clear()
	_write(SaveLoad.LEGACY_PATH, _wrap(1))
	_write(SaveLoad.LEGACY_PATH + ".bak", _wrap(1))
	_write(SaveLoad.LEGACY_CHECKPOINT_PATH, _wrap(1))
	for path: String in [CUSTOM, SaveLoad.CHECKPOINT_PATH, SaveLoad.LEGACY_CHECKPOINT_PATH + ".x", "user://vault_wing_save_v2"]:
		var result := _sl.load_snapshot(path)
		_assert_false(bool(result.ok), "%s: nothing to load" % path)
		_assert_equal(result.get("message"), "No local save exists yet.", "%s: no fallback" % path)
		_assert_not_legacy(result, path)
	var game := _spawn_game()
	game.begin_shift()
	_assert_false(game.load_game(), "a private slot never reads legacy")
	_assert_equal(game.status_message, "No local save exists yet.", "private slot: ordinary empty message")
	_dispose(game)
	_clear()


func _test_future_primary() -> void:
	for path: String in [CUSTOM, SaveLoad.DEFAULT_PATH]:
		_clear()
		_write(SaveLoad.LEGACY_PATH, _wrap(1))
		_write(path, _wrap(SaveLoad.SAVE_VERSION + 1))
		_write(path + ".bak", _wrap(2))
		var sums := _md5s([path, path + ".bak", SaveLoad.LEGACY_PATH])
		_assert_newer(_sl.load_snapshot(path), "%s newer primary with a good backup" % path)
		var game := _spawn_game()
		game.begin_shift()
		game.user_paused = true
		var wing := _wing_json(game)
		_assert_false(game.load_game(path), "%s: LOAD refuses" % path)
		_assert_equal(game.status_message, SaveLoad.NEWER_MESSAGE, "%s: LOAD shows the newer message" % path)
		_assert_equal(_wing_json(game), wing, "%s: live wing untouched" % path)
		_assert_true(game.peek_save(path).is_empty(), "%s: peek offers nothing" % path)
		_assert_newer(_sl.save_snapshot(_snap, path), "%s: write refused" % path)
		_no_tmp(path, path)
		_assert_variants_equal(sums, _md5s([path, path + ".bak", SaveLoad.LEGACY_PATH]), "%s: files untouched" % path)
		_dispose(game)
	_clear()


func _test_future_backup() -> void:
	for primary: String in ["", "{broken", _wrap(2), _wrap(1)]:
		_clear()
		var label := "newer backup with primary %s" % ("missing" if primary == "" else primary.left(12))
		if primary != "":
			_write(CUSTOM, primary)
		_write(CUSTOM + ".bak", _wrap(SaveLoad.SAVE_VERSION + 1))
		var sums := _md5s([CUSTOM, CUSTOM + ".bak"])
		_assert_newer(_sl.load_snapshot(CUSTOM), label)
		_assert_newer(_sl.save_snapshot(_snap, CUSTOM), label + " write")
		_assert_variants_equal(sums, _md5s([CUSTOM, CUSTOM + ".bak"]), label + ": no write")
		_no_tmp(CUSTOM, label)
	_clear()


func _test_guard_all_writers() -> void:
	_clear()
	var game := _spawn_game()
	game.begin_shift()
	game.user_paused = true
	var save: String = game.save_path
	var checkpoint: String = game.checkpoint_path
	_assert_true(game.save_game(false), "a first save works")
	_assert_true(game._save_day_checkpoint(), "a first checkpoint works")
	for target: Array in [["primary", ""], ["backup", ".bak"]]:
		# save_game, with and without its message
		_write(save + target[1], _wrap(SaveLoad.SAVE_VERSION + 1))
		var files := [save, save + ".bak", checkpoint, checkpoint + ".bak"]
		var sums := _md5s(files)
		_assert_false(game.save_game(false), "save_game refused (newer %s)" % target[0])
		_assert_false(game.save_game(true), "SAVE refused (newer %s)" % target[0])
		_assert_equal(game.status_message, SaveLoad.NEWER_MESSAGE, "SAVE shows the newer message (newer %s)" % target[0])
		_assert_true(game.save_refused_newer, "save_game marks the refusal (newer %s)" % target[0])
		_assert_newer(_sl.save_snapshot(_snap, save), "direct caller (newer %s)" % target[0])
		game._on_day_started(2)
		_assert_variants_equal(sums, _md5s(files), "save slot bytes identical (newer %s)" % target[0])
		_no_tmp(save, "save slot (newer %s)" % target[0])
		_remove_test_save(save)
		_assert_true(game.save_game(false), "save works again once the newer %s is gone" % target[0])
		_assert_false(game.save_refused_newer, "a good save clears the refusal mark")
		# the day checkpoint
		_write(checkpoint + target[1], _wrap(SaveLoad.SAVE_VERSION + 1))
		sums = _md5s(files)
		_assert_false(game._save_day_checkpoint(), "checkpoint refused (newer %s)" % target[0])
		_assert_true(game.save_refused_newer, "checkpoint marks the refusal (newer %s)" % target[0])
		_assert_newer(_sl.save_snapshot(_snap, checkpoint), "direct checkpoint caller (newer %s)" % target[0])
		_assert_true(game.save_game(false), "the save slot still writes beside a refused checkpoint")
		var after := _md5s(files)
		_assert_variants_equal([sums[2], sums[3]], [after[2], after[3]], "checkpoint bytes identical (newer %s)" % target[0])
		_no_tmp(checkpoint, "checkpoint (newer %s)" % target[0])
		_remove_test_save(checkpoint)
		_assert_true(game._save_day_checkpoint(), "checkpoint works again once the newer %s is gone" % target[0])
	# Refusal is never cached: refuse, clear, write, refuse again.
	for round in 2:
		_write(CUSTOM_B, _wrap(SaveLoad.SAVE_VERSION + 1))
		_assert_newer(_sl.save_snapshot(_snap, CUSTOM_B), "round %d refused" % round)
		_remove_test_save(CUSTOM_B)
		_assert_true(bool(_sl.save_snapshot(_snap, CUSTOM_B).ok), "round %d writes once clear" % round)
		_assert_equal(_version_on_disk(CUSTOM_B), float(SaveLoad.SAVE_VERSION), "round %d wrote the current version" % round)
	_dispose(game)
	_clear()


func _test_header_first() -> void:
	for text: String in [
		JSON.stringify({"version": SaveLoad.SAVE_VERSION + 1, "game": "garbage"}),
		JSON.stringify({"version": SaveLoad.SAVE_VERSION + 1}),
		JSON.stringify({"version": SaveLoad.SAVE_VERSION + 1, "game": {}, "float64": "garbage"}),
		JSON.stringify({"version": SaveLoad.SAVE_VERSION + 1, "game": _snap, "float64": [[["nope"], "zz"]]}),
	]:
		_clear()
		_write(CUSTOM, text)
		_assert_newer(_sl.load_snapshot(CUSTOM), "garbage newer " + text.left(40))
		var sums := _md5s([CUSTOM])
		_assert_newer(_sl.save_snapshot(_snap, CUSTOM), "garbage newer blocks writes " + text.left(40))
		_assert_variants_equal(sums, _md5s([CUSTOM]), "garbage newer untouched")
	_clear()
	_write(CUSTOM, JSON.stringify({"version": 2, "game": "garbage"}))
	_assert_equal(_sl.load_snapshot(CUSTOM).get("message"), UNSUPPORTED, "garbage v2 stays unsupported")
	_write(CUSTOM, "[3]")
	_assert_equal(_sl.load_snapshot(CUSTOM).get("message"), "The local save is damaged.", "a non-object stays damaged")
	_clear()


func _endgame_state(game: VaultGame) -> Array:
	var tiers: Array = []
	for building: VaultBuilding in game.buildings:
		tiers.append([building.building_id, int(building.kind), building.upgrade_tier, building.complete])
	return [game.contracts_done, game.prime_expansion, game.prime_broker, _fab_state(game), tiers, PackedFloat64Array([game.keep_running_seconds]).to_byte_array()]


func _test_endgame_roundtrip() -> void:
	_clear()
	var game := _fab_vault(13, 1234)
	game.prime_expansion = 3
	game.prime_broker = 2
	_fabricator(game)
	_mk3(game)
	_mk3(game)
	_mk2(game)
	game.fabricator_parts = 5
	game.fabricator_batch_left = 0.0
	_assert_true(game.keep_running, "fixture is a keep-running vault")
	# Tick the keep-running clock to a value only the float64 entries keep exact.
	for tick in 5000:
		var entries: Array = []
		_sl._collect_float64({"v": game.keep_running_seconds}, [], entries)
		if not entries.is_empty():
			break
		game.keep_running_seconds += VaultGame.SIMULATION_TICK
	var snapshot := game.create_snapshot()
	_assert_true(snapshot.has("prime_works") and snapshot.has("fabricator"), "fixture writes prime_works and fabricator")
	_assert_true(bool(_sl.save_snapshot(snapshot, CUSTOM).ok), "endgame saves")
	var text := FileAccess.get_file_as_string(CUSTOM)
	_assert_equal(_version_on_disk(CUSTOM), float(SaveLoad.SAVE_VERSION), "endgame save is the current version")
	_assert_true(text.contains("\"float64\""), "fixture needs float64 entries")
	var result := _sl.load_snapshot(CUSTOM)
	_assert_true(bool(result.ok), "endgame loads")
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(result.snapshot), "endgame applies")
	_assert_variants_equal(_endgame_state(game), _endgame_state(loaded), "endgame state equal")
	_assert_variants_equal(_round(snapshot), _round(loaded.create_snapshot()), "endgame snapshot equal")
	_dispose(loaded)
	# The same snapshot as a pre-gate v1 file at the legacy name migrates equal.
	_assert_true(text.contains("\"version\":%d" % SaveLoad.SAVE_VERSION), "wrapper text carries the current version")
	_write(SaveLoad.LEGACY_PATH, text.replace("\"version\":%d" % SaveLoad.SAVE_VERSION, "\"version\":1"))
	result = _sl.load_snapshot(SaveLoad.DEFAULT_PATH)
	_assert_true(bool(result.ok) and bool(result.get("legacy", false)), "v1 endgame migrates")
	loaded = _spawn_game()
	_assert_true(loaded.apply_snapshot(result.snapshot), "migrated endgame applies")
	_assert_variants_equal(_endgame_state(game), _endgame_state(loaded), "migrated endgame state equal")
	_assert_variants_equal(_round(snapshot), _round(loaded.create_snapshot()), "migrated endgame snapshot equal")
	_dispose(loaded)
	_dispose(game)
	_clear()


func _test_launch_matrix() -> void:
	_clear()
	var source_text := _wrap(1)
	# No save: the launch status line is today's.
	var game := _default_game(false)
	await _layout()
	var empty_status := game.status_message
	_assert_false(game.player_orders.briefing_continue_button.visible, "no save: no CONTINUE")
	_dispose(game)
	# Legacy only: CONTINUE offered; LOAD shows the legacy message.
	_write(SaveLoad.LEGACY_PATH, source_text)
	var legacy_md5 := FileAccess.get_md5(SaveLoad.LEGACY_PATH)
	game = _default_game(false)
	await _layout()
	_assert_true(game.player_orders.briefing_continue_button.visible, "legacy only: CONTINUE offered")
	_assert_equal(game.status_message, empty_status, "legacy only: launch status unchanged")
	game.player_orders.briefing_continue_button.pressed.emit()
	_assert_equal(game.status_message, SaveLoad.LEGACY_MESSAGE, "legacy CONTINUE shows the legacy message")
	_assert_false(game.player_orders.is_briefing_open(), "legacy CONTINUE closes the briefing")
	_assert_equal(FileAccess.get_md5(SaveLoad.LEGACY_PATH), legacy_md5, "legacy CONTINUE leaves legacy bytes")
	_assert_true(game.load_game(), "legacy LOAD")
	_assert_equal(game.status_message, SaveLoad.LEGACY_MESSAGE, "legacy LOAD message")
	_dispose(game)
	# v2: ordinary.
	_write(SaveLoad.DEFAULT_PATH, _wrap(2))
	game = _default_game(false)
	await _layout()
	_assert_true(game.player_orders.briefing_continue_button.visible, "v2: CONTINUE offered")
	_assert_equal(game.status_message, empty_status, "v2: launch status unchanged")
	_assert_true(game.load_game(), "v2 LOAD")
	_assert_equal(game.status_message, "Wing loaded.", "v2 LOAD message")
	_dispose(game)
	# Newer primary (even with a good backup and a legacy file), then newer backup only.
	for state: Array in [["newer primary", "", _wrap(SaveLoad.SAVE_VERSION + 1), _wrap(2)], ["newer backup", "", _wrap(2), _wrap(SaveLoad.SAVE_VERSION + 1)]]:
		_clear()
		_write(SaveLoad.LEGACY_PATH, source_text)
		_write(SaveLoad.DEFAULT_PATH, state[2])
		_write(SaveLoad.DEFAULT_PATH + ".bak", state[3])
		var files := [SaveLoad.DEFAULT_PATH, SaveLoad.DEFAULT_PATH + ".bak", SaveLoad.LEGACY_PATH]
		var sums := _md5s(files)
		game = _default_game(false)
		await _layout()
		_assert_false(game.player_orders.briefing_continue_button.visible, "%s: no CONTINUE" % state[0])
		_assert_false(game.player_orders.is_continue_offered(), "%s: CONTINUE not offered" % state[0])
		_assert_equal(game.player_orders.briefing_begin_button.text, "BEGIN SHIFT", "%s: BEGIN SHIFT" % state[0])
		_assert_equal(game.status_message, LAUNCH_LINE, "%s: launch status line" % state[0])
		_assert_true(game.status_message_left > 0.0, "%s: the line is showing" % state[0])
		game.player_orders.refresh()
		_assert_true(game.player_orders.tool_status.text.ends_with(LAUNCH_LINE), "%s: footer shows the line" % state[0])
		var wing := _wing_json(game)
		_assert_false(game.load_game(), "%s: LOAD refuses" % state[0])
		_assert_equal(game.status_message, SaveLoad.NEWER_MESSAGE, "%s: LOAD message" % state[0])
		_assert_equal(_wing_json(game), wing, "%s: wing unchanged" % state[0])
		game.player_orders.briefing_begin_button.pressed.emit()
		game._on_day_started(2)
		_assert_variants_equal(sums, _md5s(files), "%s: nothing written over" % state[0])
		_dispose(game)
	_clear()


func _test_retry_matrix() -> void:
	_clear()
	var game := _spawn_game()
	game.begin_shift()
	game.user_paused = true
	var checkpoint: String = game.checkpoint_path
	for suffix: String in ["", ".bak"]:
		_remove_test_save(checkpoint)
		if suffix == ".bak":
			_assert_true(game._save_day_checkpoint(), "a current checkpoint beside the newer backup")
		_write(checkpoint + suffix, _wrap(SaveLoad.SAVE_VERSION + 1))
		var status := game.day_checkpoint_retry_status()
		_assert_false(bool(status.ok), "newer checkpoint%s: no Retry" % suffix)
		_assert_equal(status.get("reason"), "Checkpoint is from a newer Vault Tycoon", "newer checkpoint%s: reason" % suffix)
		_assert_false(game.can_retry_day_checkpoint(), "newer checkpoint%s: cannot retry" % suffix)
	_remove_test_save(checkpoint)
	_assert_true(game._save_day_checkpoint(), "v2 checkpoint writes")
	var status := game.day_checkpoint_retry_status()
	_assert_true(bool(status.ok), "v2 checkpoint: Retry as today")
	_assert_equal(status.get("reason"), "", "v2 checkpoint: no reason")
	_remove_test_save(checkpoint)
	_assert_equal(game.day_checkpoint_retry_status().get("reason"), "No day checkpoint available", "none: today's reason")
	_dispose(game)
	# The legacy checkpoint is never read, even holding this very wing.
	_clear()
	game = _default_game()
	# The shift start writes its own v2 checkpoint; only the legacy one may remain.
	_remove_test_save(SaveLoad.CHECKPOINT_PATH)
	_write(SaveLoad.LEGACY_CHECKPOINT_PATH, _wrap(1, _round(game.create_snapshot())))
	var legacy_md5 := FileAccess.get_md5(SaveLoad.LEGACY_CHECKPOINT_PATH)
	status = game.day_checkpoint_retry_status()
	_assert_false(bool(status.ok), "legacy checkpoint: no Retry")
	_assert_equal(status.get("reason"), "No day checkpoint available", "legacy checkpoint: no checkpoint")
	_assert_equal(FileAccess.get_md5(SaveLoad.LEGACY_CHECKPOINT_PATH), legacy_md5, "legacy checkpoint untouched")
	_dispose(game)
	_clear()


func _win_text(survivors: int, tail: String) -> String:
	return "The pressure breach was contained, breathable air was restored, and the wing remained inhabited through seven full days. %d resident%s survived. %s" % [survivors, "" if survivors == 1 else "s", tail]


func _test_refusal_feedback() -> void:
	_clear()
	# Day start: today's line only when both writes succeed; the newer message when either is refused.
	for state: Array in [["normal", "", "Cycle checkpoint saved locally."], ["newer save", "save", SaveLoad.NEWER_MESSAGE], ["newer checkpoint", "checkpoint", SaveLoad.NEWER_MESSAGE]]:
		var game := _spawn_game()
		game.begin_shift()
		game.user_paused = true
		if state[1] == "save":
			_write(game.save_path, _wrap(SaveLoad.SAVE_VERSION + 1))
		elif state[1] == "checkpoint":
			_write(game.checkpoint_path, _wrap(SaveLoad.SAVE_VERSION + 1))
		game.status_message = ""
		game.status_message_left = 0.0
		game._on_day_started(2)
		_assert_equal(game.status_message, state[2], "%s: day-start status" % state[0])
		_assert_approximately(game.status_message_left, 3.0, 0.0001, "%s: same 3 s" % state[0])
		_dispose(game)
	# Outcome sentence: byte-identical unless the win's save was refused.
	for refused: bool in [false, true]:
		var game := _spawn_game()
		if refused:
			_write(game.save_path, _wrap(SaveLoad.SAVE_VERSION + 1))
		var md5 := FileAccess.get_md5(game.save_path) if refused else ""
		game.begin_shift()
		game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
		game.breach_system.advance(0.0, 70.0)
		game.breach_system.patch_delivered = BreachSystem.PATCH_COST
		game.breach_system.apply_patch_work(100.0)
		game.job_system.rebuild_from_state()
		game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
		game.oxygen_system.oxygen = 100.0
		game.step_simulation(1.0)
		_assert_equal(game.outcome, "win", "fixture wins (refused=%s)" % refused)
		var survivors := game.get_alive_count()
		var text := game.player_orders.outcome_text.text
		_assert_equal(text, _win_text(survivors, NOT_SAVED if refused else SAVED), "outcome sentence (refused=%s)" % refused)
		if refused:
			_assert_equal(FileAccess.get_md5(game.save_path), md5, "refused win left the newer save")
			_remove_test_save(game.save_path)
			_assert_true(game.save_game(false), "the won vault saves once the slot is clear")
			_assert_true(game.load_game(), "the saved win loads")
			_assert_equal(game.player_orders.outcome_text.text, _win_text(survivors, SAVED), "a loaded win was saved")
		_dispose(game)
	_clear()
