extends "res://tests/test_save_feedback.gd"

# Inherit the PrivateSave-backed SlotDouble, real Day 7 win, and captured away reports.
const NEW_PRIMARY := "Progress not saved. A newer Vault Tycoon save was left untouched."
const NEW_CHECKPOINT := "Wing saved. Day checkpoint needs a newer Vault Tycoon."


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("all nine automatic write pairs", _write_pairs)
	_run_case("entry, charter and real newer slots and backups", _entry_files)
	_run_case("protected primary stays a failure", _protected_primary)
	_run_case("rollover suppression, escalation and renewal", _rollovers)
	_run_case("failure debt through refusal and recovery", _debt)
	_run_case("DONE, milestone and breach priority", _queued)
	_run_case("manual SAVE supersedes queued refusals", _manual)
	for scenario: String in ["sync", "sliced", "rollback"]:
		_run_case("refused away settlement: " + scenario, _settlement.bind(scenario))
	_run_case("short resume and repeated suspension", _short_resume)
	_run_case("catch-up settlement owns the result", _long_resume)
	_run_case("LOAD, new wing, reset and v4 snapshot", _reset_feedback)
	await _run_frame_case("refusal footer widths at 1280x720", _refusal_widths)
	_finish_suite("KEEP RUNNING NEWER REFUSAL")


func _refusal_widths() -> void:
	var game := _running()
	var label := game.player_orders.tool_status
	await _layout()
	_assert_equal(root.size, Vector2i(1280, 720), "reference viewport")
	for tool: String in ["select", "generator"]:
		game.active_tool = tool
		for warning: String in [NEW_PRIMARY, NEW_CHECKPOINT]:
			_refuse(game, warning)
			_roll(game)
			_status(game, warning)
			await _layout()
			var font := label.get_theme_font("font")
			var width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
			print("  %.1f / %.1f px  %s" % [width, label.size.x, label.text])
			_assert_true(label.is_visible_in_tree() and width > 0.0 and width <= label.size.x, "full warning fits")
	_dispose(game)


func _refuse(game: VaultGame, warning: String) -> void:
	var slots := game.save_load as SlotDouble
	slots.primary = "newer" if warning == NEW_PRIMARY else "ok"
	slots.checkpoint = "newer" if warning == NEW_CHECKPOINT else "ok"


func _write_pairs() -> void:
	for row: Array in [["ok", "ok", ""], ["ok", "fail", CHECKPOINT], ["ok", "newer", NEW_CHECKPOINT],
			["fail", "ok", PRIMARY], ["fail", "fail", PRIMARY], ["fail", "newer", PRIMARY],
			["newer", "ok", NEW_PRIMARY], ["newer", "fail", NEW_PRIMARY], ["newer", "newer", NEW_PRIMARY]]:
		var game := _running()
		var slots := game.save_load as SlotDouble
		slots.primary = row[0]
		slots.checkpoint = row[1]
		if row[2] == "":
			_silent_roll(game)
		else:
			_roll(game)
			_status(game, row[2])
		_assert_equal([game._primary_write, game._checkpoint_write], [WRITE_CODES[row[0]], WRITE_CODES[row[1]]], "outcomes for " + str(row))
		_assert_equal(game._autosave_needs_recovery, row[2] in [PRIMARY, CHECKPOINT], "only a failure owes recovery")
		_dispose(game)


func _entry_files() -> void:
	for stars in [0, 1]:
		for primary: bool in [true, false]:
			for suffix: String in ["", ".bak"]:
				var game := _finish_win("ok", [])
				_assert_true(game.can_keep_running(), "Day 7 seal win")
				var slots := game.save_load as SlotDouble
				if stars > 0:
					# Give this win an isolated charter before entry, using PrivateSave cleanup.
					game.records_path = game.save_path.get_basename() + "_records.json"
					game.best_path = game.save_path.get_basename() + "_best.json"
					slots.owned.append(game.records_path)
					slots.owned.append(game.best_path)
					_assert_true(game.wing_records().record(8193, true, 2, 7, 7, false, 13), "one star on another wing")
				var path := game.save_path if primary else game.checkpoint_path
				var other := game.checkpoint_path if primary else game.save_path
				var bytes := '{"version":5,"game":{"future":"preserve exactly"}}\n'.to_utf8_buffer()
				var file := FileAccess.open(path + suffix, FileAccess.WRITE)
				file.store_buffer(bytes)
				file.close()
				var before := FileAccess.get_file_as_bytes(path)
				game._process(10.0)
				slots.writes.clear()
				_assert_true(game.start_keep_running(), "newer file never blocks entry")
				_assert_true(game.keep_running and not game.ended and not game.user_paused, "wing running")
				_assert_equal(game.charter_marks, stars, "frozen charter")
				_status(game, NEW_PRIMARY if primary else NEW_CHECKPOINT)
				_assert_equal(slots.writes, [game.checkpoint_path, game.save_path], "entry writes")
				_assert_equal([game._primary_write, game._checkpoint_write],
					[WRITE_CODES.newer, WRITE_CODES.ok] if primary else [WRITE_CODES.ok, WRITE_CODES.newer], "actual file refusal")
				_assert_equal(FileAccess.get_file_as_bytes(path + suffix), bytes, "newer bytes preserved")
				_assert_equal(FileAccess.get_file_as_bytes(path), before, "refused slot unchanged")
				var saved := slots.load_snapshot(other)
				_assert_true(saved.ok, "other slot loadable")
				_assert_variants_equal(game.create_snapshot(), saved.snapshot, "other slot holds current vault")
				_dispose(game)


func _protected_primary() -> void:
	var game := _running()
	var slots := game.save_load as SlotDouble
	_assert_true(game.recover_switch_vault(game.create_snapshot()), "recover from memory to protect disk")
	slots.writes.clear()
	slots.checkpoint = "newer"
	game._advance_keep_running(DayCycle.SECONDS_PER_DAY)
	_assert_equal(slots.writes, [game.checkpoint_path], "protected primary never reaches disk")
	_assert_equal([game._primary_write, game._checkpoint_write], [WRITE_CODES.fail, WRITE_CODES.newer], "protection is failure")
	_status(game, PRIMARY)
	_dispose(game)


func _rollovers() -> void:
	var game := _running()
	for warning: String in [NEW_CHECKPOINT, NEW_PRIMARY, NEW_CHECKPOINT]:
		_refuse(game, warning)
		_roll(game)
		_status(game, warning)
		game._process(1.25)
		_roll(game)
		_status(game, warning, 1.75)
		game._process(1.75)
		_silent_roll(game)
		_assert_equal(game._pending_save_warning, "", "no delayed duplicate")
	_refuse(game, "")
	_silent_roll(game)
	_refuse(game, NEW_CHECKPOINT)
	_roll(game)
	_status(game, NEW_CHECKPOINT)
	_dispose(game)


func _debt() -> void:
	for warning: String in [NEW_PRIMARY, NEW_CHECKPOINT]:
		var game := _running()
		var slots := game.save_load as SlotDouble
		_refuse(game, warning)
		_roll(game)
		_status(game, warning)
		_refuse(game, "")
		_silent_roll(game)
		_refuse(game, warning)
		_roll(game)
		_status(game, warning)
		slots.primary = "fail"
		_roll(game)
		_status(game, PRIMARY)
		_refuse(game, warning)
		_roll(game)
		_status(game, warning)
		_assert_true(game._autosave_needs_recovery, "refusal preserves the earlier debt")
		_refuse(game, "")
		_roll(game)
		_status(game, RECOVERED)
		_silent_roll(game)
		_dispose(game)


func _queued() -> void:
	var game := _running()
	var slots := game.save_load as SlotDouble
	game._complete_contract()
	slots.checkpoint = "fail"
	_roll(game)
	_assert_equal(game._pending_save_warning, CHECKPOINT, "failure queued first")
	for warning: String in [NEW_CHECKPOINT, NEW_CHECKPOINT, NEW_PRIMARY, NEW_PRIMARY]:
		_refuse(game, warning)
		_roll(game)
		_status(game, DONE, 10.0)
		_assert_equal(game._pending_save_warning, warning, "latest warning waits behind DONE")
	game._process(10.0)
	_status(game, NEW_PRIMARY)
	_assert_equal(game._pending_save_warning, "", "consumed once")
	_dispose(game)

	game = _annex_open()
	_refuse(game, NEW_CHECKPOINT)
	_roll(game)
	_status(game, MILESTONE, 6.0)
	_assert_equal(game._pending_save_warning, NEW_CHECKPOINT, "queued behind milestone")
	game._process(6.0)
	_status(game, NEW_CHECKPOINT)
	_dispose(game)

	game = _running()
	game.breach_system.reset()
	game.breach_system.advance(0.0, 60.0)
	_refuse(game, NEW_PRIMARY)
	_roll(game)
	_status(game, "PRESSURE WARNING: patch the hatch before it starts venting vault oxygen.", 20.0)
	game._process(21.0)
	_assert_equal(game.status_message_left, 0.0, "active response blocks after text expires")
	_assert_equal(game._pending_save_warning, NEW_PRIMARY, "still queued")
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game._process(7.0)
	_status(game, "FIRST BREACH CONTAINED: oxygen loss stopped; verify life support recovery.", 1.0)
	game._process(1.0)
	_status(game, NEW_PRIMARY)
	_dispose(game)


func _manual() -> void:
	for warning: String in [NEW_PRIMARY, NEW_CHECKPOINT]:
		for result: String in ["ok", "fail", "newer"]:
			var game := _running()
			var slots := game.save_load as SlotDouble
			game._complete_contract()
			_refuse(game, warning)
			_roll(game)
			_assert_equal(game._pending_save_warning, warning, "refusal queued")
			slots.primary = result
			slots.writes.clear()
			_assert_equal(game.save_game(), result == "ok", "manual SAVE " + result)
			_assert_equal(slots.writes, [game.save_path], "manual primary only")
			_status(game, MANUAL_STATUS[result], 4.0)
			_assert_equal(game._pending_save_warning, "", "manual feedback supersedes queue")
			game._process(4.0)
			_assert_equal(game.status_message_left, 0.0, "no stale refusal after manual result")
			if result == "ok" and warning == NEW_PRIMARY:
				slots.primary = "newer"
				_roll(game)
				_status(game, NEW_PRIMARY)
			_dispose(game)


func _settlement(scenario: String) -> void:
	var control := _away_run(scenario, false)
	for warning: String in [NEW_PRIMARY, NEW_CHECKPOINT]:
		for resume: bool in [false, true]:
			var game := _away_vault(scenario)
			var slots := game.save_load as SlotDouble
			_refuse(game, warning)
			slots.writes.clear()
			var report: Dictionary
			if scenario == "sliced":
				game.away_ticks_per_frame = 7
				_assert_true(game.start_away_catchup(51), "start sliced replay")
				while game.away_active():
					game._advance_away_slice()
				report = game._away_report
			else:
				report = game.run_away_catchup(51)
			_assert_equal(report, BASE_AWAY[scenario].report, "unchanged report")
			_assert_equal(_card(game), BASE_AWAY[scenario].rows, "unchanged WELCOME BACK rows")
			_assert_variants_equal(control.snapshot, game.create_snapshot(), "same settled vault as successful save")
			game._process(0.5)
			_status(game, "WELCOME BACK", 3.5)
			_assert_equal(game._pending_save_warning, warning, "card holds refusal")
			game.player_orders._close_away_card(resume)
			_assert_equal(game.user_paused, not resume, "dismissal choice respected")
			_status(game, warning)
			_assert_equal(game._pending_save_warning, "", "dismissal consumes refusal")
			_assert_equal(slots.writes, [game.checkpoint_path, game.save_path], "settlement writes only")
			_dispose(game)


func _short_resume() -> void:
	var game := _running()
	var slots := game.save_load as SlotDouble
	var clock := [1800000000]
	game.set_away_clock(func() -> int: return clock[0])
	for row: Array in [["ok", false], ["newer", true], ["newer", false]]:
		var result: String = row[0]
		game.status_message = "Other feedback"
		game.status_message_left = 1.25
		slots.writes.clear()
		slots.primary = result
		game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		_status(game, "Other feedback", 1.25)
		_assert_equal(game._primary_write, WRITE_CODES[result], "suspend outcome")
		clock[0] += 299
		game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		_assert_false(game.away_active() or game.player_orders.is_away_card_open(), "no short catch-up")
		_assert_equal(slots.writes, [game.save_path], "suspend only")
		if not row[1]:
			_status(game, "Other feedback", 1.25)
		else:
			_status(game, NEW_PRIMARY)
		_assert_false(game._autosave_needs_recovery, "suspend never incurs debt")
		_assert_equal(game.get("_suspend_refused_newer"), false, "short resume consumes flag")
	_silent_roll(game)
	slots.primary = "ok"
	_silent_roll(game)
	game._complete_contract()
	slots.primary = "newer"
	game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_status(game, DONE, 10.0)
	_assert_equal(game._pending_save_warning, NEW_PRIMARY, "short resume uses the ordinary queue")
	game._process(10.0)
	_status(game, NEW_PRIMARY)
	_dispose(game)


func _long_resume() -> void:
	for warning: String in ["", NEW_CHECKPOINT, NEW_PRIMARY]:
		var game := _running()
		var slots := game.save_load as SlotDouble
		slots.writes.clear()
		slots.primary = "newer"
		game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		_refuse(game, warning)
		game.set_away_clock(func() -> int: return 1800000300)
		game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		_assert_true(game.away_active(), "300 seconds earns catch-up")
		_assert_equal(game.get("_suspend_refused_newer"), false, "catch-up consumes flag")
		_assert_equal([game._autosave_failure, game._pending_save_warning], ["", ""], "no suspend warning during replay")
		while game.away_active():
			game._advance_away_slice()
		_card(game)
		_assert_equal(game._pending_save_warning, warning, "only settlement decides")
		game.player_orders._close_away_card(false)
		if warning.is_empty():
			_status(game, "WELCOME BACK", 4.0)
		else:
			_status(game, warning)
		_assert_equal(slots.writes, [game.save_path, game.checkpoint_path, game.save_path], "suspend then settlement")
		_dispose(game)


func _reset_feedback() -> void:
	_assert_equal(SaveLoad.SAVE_VERSION, 4, "unchanged wrapper")
	for action: String in ["load", "new wing", "reset"]:
		var game := _running()
		var slots := game.save_load as SlotDouble
		game._complete_contract()
		slots.primary = "fail"
		_roll(game)
		slots.primary = "newer"
		_roll(game)
		_assert_equal(game._pending_save_warning, NEW_PRIMARY, "queued before reset")
		var before := game.create_snapshot()
		game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		_assert_variants_equal(before, game.create_snapshot(), "suspend adds no persisted field")
		_shape(game, ["keep_running", "away", "annex", "post_seal_reclamation", "contracts"])
		_assert_equal(before.keep_running, {"version": 1, "seconds": 80.0}, "unchanged Keep Running payload")
		match action:
			"load":
				_assert_true(game.load_game(), "LOAD previous success")
			"new wing":
				game.new_wing()
			"reset":
				game._reset_keep_running()
		_reset_state(game)
		_assert_false(game._autosave_needs_recovery, "debt cleared")
		var status := game.status_message
		game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		_assert_equal(game.status_message, status, "old suspend cannot warn after " + action)
		_reset_state(game)
		if action == "load":
			_roll(game)
			_status(game, NEW_PRIMARY)
		_dispose(game)
