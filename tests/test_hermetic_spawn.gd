extends "res://tests/test_runner.gd"

# Test-save hygiene. This suite plants a fake player save in the default slot, so it only runs in a
# user dir made fresh before Godot started (check.sh sets XDG_DATA_HOME and VT_ISOLATED_USER_DIR to
# the same new folder). A killed run can then never leave a fake default save behind for anyone.
# Run on its own (no isolation set), it makes that folder itself and re-runs itself in a child Godot
# inside it, passing the child's output and exit code through. If it cannot start the child it says
# exactly what went unchecked and exits non-zero; it never skips silently.

# Spelled out here (not PrivateSave.SUFFIXES) so a cleanup that forgets a suffix cannot hide it.
const OWNED_SUFFIXES: Array[String] = ["", ".tmp", ".bak"]
const SENTINEL_DIR := "user://test_saves/another_run_0_00000000"


func _run() -> void:
	var isolated := OS.get_environment("VT_ISOLATED_USER_DIR")
	if isolated.is_empty() or isolated != OS.get_environment("XDG_DATA_HOME"):
		quit(_run_isolated())
		return
	# The env vars only isolate where Godot honours XDG_DATA_HOME (Linux/BSD). Check where user:// really
	# points before any fixture is written; if it is outside the isolated dir, touch nothing.
	# The "/" keeps a sibling folder that merely starts with the same name (isolated + "x") out.
	if not OS.get_user_data_dir().begins_with(isolated.trim_suffix("/") + "/"):
		printerr("HERMETIC SPAWN TESTS NOT RUN: user:// (%s) is not inside the isolated dir (%s), so planting a fake player save could hit a real one." % [OS.get_user_data_dir(), isolated])
		printerr("NOT CHECKED: that spawned test games never see or write the default save slot; that cleanup removes only owned files.")
		quit(1)
		return
	_run_case("the isolated user dir starts with no player save", _test_fresh_dir)
	await _frame_case("spawned test games never see or write the player's default save", _test_spawn)
	await _frame_case("cleanup removes the game's own main/.tmp/.bak files and nothing of another run", _test_ownership)
	await _frame_case("the empty test_saves folder is gone once the run's last game is", _test_root_removed)
	print("")
	if _failure_count == 0:
		print("HERMETIC SPAWN TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("HERMETIC SPAWN TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


# Starts a child Godot with its own fresh user dir (XDG_DATA_HOME, set through env) and returns its
# exit code. The temp dir is removed afterwards, whatever the child did.
func _run_isolated() -> int:
	var env := "/usr/bin/env"
	# XDG_DATA_HOME moves user:// only on Linux/BSD; elsewhere a child would still use the real user dir.
	if not OS.has_feature("linuxbsd") or not FileAccess.file_exists(env):
		printerr("HERMETIC SPAWN TESTS NOT RUN: cannot isolate a child Godot's user dir on this OS (%s)." % OS.get_name())
		printerr("NOT CHECKED: that spawned test games never see or write the default save slot; that cleanup removes only owned files. Run scripts/check.sh on Linux.")
		return 1
	var made := DirAccess.create_temp("vt-hermetic", true)
	if made == null:
		printerr("HERMETIC SPAWN TESTS NOT RUN: could not make a temporary user dir.")
		printerr("NOT CHECKED: that spawned test games never see or write the default save slot; that cleanup removes only owned files.")
		return 1
	var dir := made.get_current_dir()
	print("[hermetic] no isolated user dir was set; re-running in a fresh one: %s" % dir)
	var args: Array = ["XDG_DATA_HOME=" + dir, "VT_ISOLATED_USER_DIR=" + dir, OS.get_executable_path(), "--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tests/test_hermetic_spawn.gd"]
	var output: Array = []
	var code := OS.execute(env, args, output, true)
	for chunk in output:
		print(chunk)
	_remove_tree(dir)
	if code != 0:
		printerr("HERMETIC SPAWN TESTS: the isolated child run exited with code %d" % code)
	return code


# Deletes the temp folder this suite made, and only that: the name must carry its prefix.
func _remove_tree(dir: String) -> void:
	if dir.get_file().begins_with("vt-hermetic"):
		_remove_all(dir)


func _remove_all(dir: String) -> void:
	for sub: String in DirAccess.get_directories_at(dir):
		_remove_all(dir.path_join(sub))
	for file: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)


func _frame_case(case_name: String, test: Callable) -> void:
	_case_count += 1
	_current_case = case_name
	var before := _failure_count
	print("[TEST] %s" % case_name)
	await test.call()
	if before == _failure_count:
		print("[PASS] %s" % case_name)
	else:
		_failed_case_count += 1


func _layout() -> void:
	for frame in 4:
		await process_frame


func _slot() -> Array[String]:
	var paths: Array[String] = []
	for suffix: String in PrivateSave.SUFFIXES:
		paths.append(SaveLoad.DEFAULT_PATH + suffix)
	return paths


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _test_fresh_dir() -> void:
	_assert_true(ProjectSettings.globalize_path("user://").begins_with(OS.get_environment("VT_ISOLATED_USER_DIR")), "user:// lives in the isolated dir")
	for path: String in _slot():
		_assert_false(FileAccess.file_exists(path), "%s: nothing in the default slot yet" % path)


func _test_spawn() -> void:
	# A real, loadable mid-shift save, planted in the default slot.
	var maker := _spawn_game()
	maker.begin_shift()
	_assert_true(maker.save_game(false, SaveLoad.DEFAULT_PATH), "the fixture plants a player save")
	_dispose(maker)
	var probe := MAIN_SCENE.instantiate() as VaultGame
	probe.save_path = SaveLoad.DEFAULT_PATH
	root.add_child(probe)
	await _layout()
	_assert_true(probe.player_orders.is_continue_offered(), "control: a game on the default path offers the planted save")
	probe.free()
	var planted := FileAccess.get_file_as_bytes(SaveLoad.DEFAULT_PATH)
	var first := _spawn_game()
	var second := _spawn_game()
	await _layout()
	_assert_true(first.save_path.begins_with(PrivateSave.run_dir() + "/") and first.checkpoint_path.begins_with(PrivateSave.run_dir() + "/"), "a spawned game's save and checkpoint live in this run's folder")
	_assert_true(first.save_path != second.save_path, "each spawned game gets its own save path")
	_assert_false(first.player_orders.is_continue_offered(), "a spawned game never offers the player's save")
	first.begin_shift()
	first.step_simulation(DayCycle.SECONDS_PER_DAY + 1.0)
	_assert_true(FileAccess.file_exists(first.save_path), "the day autosave lands in the private file")
	_assert_equal(FileAccess.get_file_as_bytes(SaveLoad.DEFAULT_PATH), planted, "the player's save is untouched")
	for path: String in _slot().slice(1):
		_assert_false(FileAccess.file_exists(path), "%s: the default slot gains no file" % path)
	_dispose(first)
	_dispose(second)
	for path: String in _slot():
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _test_ownership() -> void:
	DirAccess.make_dir_recursive_absolute(SENTINEL_DIR)
	var sentinels: Array[String] = []
	for suffix: String in OWNED_SUFFIXES:
		sentinels.append(SENTINEL_DIR + "/1_save.json" + suffix)
	for path: String in sentinels:
		_write(path, "another run")
	var a := _spawn_game()
	var b := _spawn_game()
	await _layout()
	var owned: Array[String] = []
	for game: VaultGame in [a, b]:
		for path: String in [game.save_path, game.checkpoint_path]:
			for suffix: String in OWNED_SUFFIXES:
				_write(path + suffix, "owned")
				owned.append(path + suffix)
	var a_files := owned.slice(0, 6)
	# A suite's own disposal path: remove_child, then free (as test_rec_boost does).
	root.remove_child(a)
	a.free()
	for path: String in a_files:
		_assert_false(FileAccess.file_exists(path), "%s: removed when its game leaves the tree" % path.get_file())
	_assert_true(FileAccess.file_exists(b.save_path + ".bak"), "the other game's files stay until it goes")
	b.free()
	for path: String in owned:
		_assert_false(FileAccess.file_exists(path), "%s: removed" % path.get_file())
	_assert_false(DirAccess.dir_exists_absolute(PrivateSave.run_dir()), "this run's empty folder is removed")
	# The run's folder outlives a freed game while another live game has written nothing yet.
	var c := _spawn_game()
	var d := _spawn_game()
	await _layout()
	c.free()
	_assert_true(DirAccess.dir_exists_absolute(PrivateSave.run_dir()), "the run's folder stays while a game of the run lives")
	d.begin_shift()
	_assert_true(d.save_game(false), "a live game still saves after another game of the run is freed")
	_assert_true(FileAccess.file_exists(d.save_path), "its save lands in the run's folder")
	d.free()
	_assert_false(DirAccess.dir_exists_absolute(PrivateSave.run_dir()), "the folder goes with the run's last game")
	for path: String in sentinels:
		_assert_true(FileAccess.file_exists(path), "%s: another run's file survives" % path.get_file())
		DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(SENTINEL_DIR)


func _test_root_removed() -> void:
	var game := _spawn_game()
	await _layout()
	_assert_true(DirAccess.dir_exists_absolute(PrivateSave.DIR), "a spawned game makes the test_saves folder")
	game.free()
	_assert_false(DirAccess.dir_exists_absolute(PrivateSave.run_dir()), "the run's folder is gone")
	_assert_false(DirAccess.dir_exists_absolute(PrivateSave.DIR), "so is the empty test_saves folder")
	# Another run's folder keeps it: only an empty root is ever removed.
	DirAccess.make_dir_recursive_absolute(SENTINEL_DIR)
	var other := _spawn_game()
	other.free()
	_assert_true(DirAccess.dir_exists_absolute(SENTINEL_DIR), "another run's folder survives")
	_assert_true(DirAccess.dir_exists_absolute(PrivateSave.DIR), "and the root stays while it holds one")
	DirAccess.remove_absolute(SENTINEL_DIR)
	DirAccess.remove_absolute(PrivateSave.DIR)
