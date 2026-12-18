extends "res://tests/test_steady_crew_honesty.gd"

# Use the private, fixed-clock save slots, real Annex, and live rail from the HUD suites.
const CountingSaveLoad := preload("res://tests/test_away_game.gd").CountingSaveLoad
const CLAIM := "MILESTONE · ANNIVERSARY · DAY %d · +25 salvage"
const AWAY_CLAIM := {"id": "anniversary", "title": "ANNIVERSARY", "reward": 25}


func _run() -> void:
	_folder = "user://anniversary_cap_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(_folder)
	_run_case("last counted anniversary and every rollover through Day 15091", _test_calendar)
	_run_case("late backlog, outstanding goals and a fixed claim on Day 15060", _test_priority)
	for day: int in [15059, 15060, 15061, 15075]:
		_run_case("Day %d automatic save, LOAD and RETRY" % day, _test_slots.bind(day))
	_run_case("live, synchronous and sliced replay across the cap", _test_replay)
	_run_case("a death rolls back the provisional anniversary", _test_replay_rollback)
	_run_case("overflow recovery stays separate from strict state validation", _test_recovery_bounds)
	_run_case("reject impossible saves regardless of the live day", _test_invalid_slots)
	for day: int in [15060, 15075]:
		_run_case("recover Day %d without rewriting either slot" % day, _test_overflow_slots.bind(day))
	await _frame_case("five-digit targets, layout and read-only refreshes", _test_calendar_hud)
	await _frame_case("unreachable STEADY CREW keeps the 5/6 calendar", _test_five_hud)
	for file: String in DirAccess.get_files_at(_folder):
		DirAccess.remove_absolute(_folder.path_join(file))
	DirAccess.remove_absolute(_folder)
	if _failure_count == 0:
		print("ANNIVERSARY CAP TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("ANNIVERSARY CAP TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _seconds(day: int) -> float:
	return (day - DayCycle.DAYS_TO_SURVIVE - 1) * DayCycle.SECONDS_PER_DAY


func _calendar_game(day: int, count := 1000) -> VaultGame:
	var game := _active()
	_add_comforts(game)
	game.job_system.rebuild_from_state()
	game.milestone_claimed_ids.assign(MILESTONES.IDS)
	game.milestone_anniversaries = count
	game.keep_running_seconds = _seconds(day)
	game._refresh_milestone_status()
	return game


func _signals(game: VaultGame) -> Array:
	var events := []
	game.milestone_claimed.connect(func(id: String, reward: int) -> void:
		events.append([id, reward, game.keep_running_day(), game.milestone_status().anniversary_day])
	)
	return events


func _test_calendar() -> void:
	_assert_equal([SaveLoad.SAVE_VERSION, MILESTONES.STATE_VERSION, MILESTONES.MAX_ANNIVERSARIES], [4, 1, 1000], "unchanged schema and cap")
	var game := _calendar_game(15043, 999)
	var events := _signals(game)
	var expected := []
	var target := 15045
	var last := ""
	var starting := game.food_system.salvage
	for day in range(15044, 15092):
		var before := game.food_system.salvage
		_rollover(game)
		_assert_equal(game.keep_running_day(), day, "one rollover at a time")
		var due := day in [15045, 15060, 15075, 15090]
		if due:
			target = day + 15
			expected.append(["anniversary", 25, day, target])
			last = CLAIM % day
			_assert_equal(game.status_message, last, "claim status on Day %d" % day)
			_assert_equal(game.milestone_banner_left, 30.0, "one fresh banner")
		else:
			_assert_equal(game.milestone_banner_left, 0.0, "no banner on Day %d" % day)
		var status := game.milestone_status()
		_assert_equal(game.food_system.salvage - before, 25 if due else 0, "Day %d salvage" % day)
		_assert_equal(events, expected, "signals see the updated card on Day %d" % day)
		_assert_equal(game.milestone_anniversaries, 999 if day == 15044 else 1000, "Day %d count" % day)
		_assert_equal([status.anniversaries, status.anniversary_day], [game.milestone_anniversaries, target], "Day %d card" % day)
		_assert_equal([status.last_claim_text, game.milestone_last_claim_late], [last, false], "truthful claim on Day %d" % day)
	_assert_equal(game.food_system.salvage - starting, 25 + 3 * 25, "one final counted claim plus three calendar claims")
	_dispose(game)


func _test_priority() -> void:
	var game := _calendar_game(15048, 998)
	for day in [15049, 15050]:
		var before := game.food_system.salvage
		_rollover(game)
		_assert_equal(game.food_system.salvage - before, 25, "one overdue payout")
		_assert_true(game.milestone_last_claim_late, "old backlog remains late")
		_assert_equal(game.milestone_anniversaries, 999 if day == 15049 else 1000, "one per day")
		_assert_equal(game.milestone_last_claim_text, CLAIM % (15030 if day == 15049 else 15045), "nominal day survives catch-up")
	_assert_equal(game.milestone_status().anniversary_day, 15060, "late 1000th does not shift calendar")
	game.milestone_claimed_ids.erase("day45")
	var events := _signals(game)
	var salvage := game.food_system.salvage
	_roll_to_day(game, 15060)
	_assert_equal(events, [["day45", 40, 15060, 15075]], "fixed goal takes the whole rollover")
	_assert_equal(game.food_system.salvage, salvage + 40, "no anniversary alongside fixed payout")
	_rollover(game)
	_assert_equal(events.size(), 1, "no make-up claim on Day 15061")
	_roll_to_day(game, 15075)
	_assert_equal(events.back(), ["anniversary", 25, 15075, 15090], "original cadence resumes")
	_dispose(game)
	var pending := {"claimed": ["fed", "steady", "day20", "day30", "day45"], "anniversaries": 1000, "day": 15060}
	_assert_equal(MILESTONES.next_id(pending.claimed, pending), "comforts", "reachable goal stays visible")
	_assert_equal(MILESTONES.evaluate(pending), "anniversary", "unmet goal does not block a payout")


func _count_saves(game: VaultGame) -> CountingSaveLoad:
	var counter := CountingSaveLoad.new()
	game.add_child(counter)
	game.save_load.free()
	game.save_load = counter
	return counter


func _assert_read_only(game: VaultGame, day: int, salvage: int, target: int) -> void:
	var files := _files(game)
	var counter := _count_saves(game)
	var events := _signals(game)
	_assert_false(game.peek_save().is_empty(), "CONTINUE can inspect the primary")
	_assert_equal(_files(game), files, "peek leaves bytes and mtimes intact")
	game.food_system.salvage = 0
	_assert_true(game.load_game(), "primary loads")
	_assert_equal(_files(game), files, "LOAD leaves bytes and mtimes intact")
	for retry in [false, true]:
		if retry:
			game.food_system.salvage = 0
			_assert_true(game.day_checkpoint_retry_status().ok, "checkpoint is eligible")
			_assert_equal(_files(game), files, "RETRY inspection leaves bytes and mtimes intact")
			_assert_true(game.retry_day_checkpoint(), "RETRY succeeds")
		_assert_equal([game.keep_running_day(), game.milestone_anniversaries], [day, 1000], "day and saturated count restore")
		_assert_equal(game.milestone_status().anniversary_day, target, "restored target")
		_assert_equal(game.milestone_last_claim_text, "", "no transient claim replay")
		game._advance_keep_running(0.1)
		_assert_equal(game.food_system.salvage, salvage, "exactly the saved amount after resuming")
	_assert_equal(events, [], "no duplicate claim")
	_assert_equal(counter.writes, [], "no save attempts on read")
	_assert_equal(_files(game), files, "all private files untouched")


func _test_slots(day: int) -> void:
	var game := _calendar_game(day - 1)
	var salvage := game.food_system.salvage
	_rollover(game)
	if day in [15060, 15075]:
		salvage += 25
	for path: String in [game.save_path, game.checkpoint_path]:
		var wrapped: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		_assert_equal(wrapped.version, 4, "original wrapper")
		_assert_variants_equal({"version": 1, "claimed": MILESTONES.IDS, "anniversaries": 1000}, wrapped.game.milestones, "same three keys in both slots")
		_assert_equal(wrapped.game.food.salvage, salvage, "save includes the reward exactly once")
	var target := 15060 if day == 15059 else (15090 if day == 15075 else 15075)
	_assert_read_only(game, day, salvage, target)
	_rollover(game)
	_assert_equal(game.food_system.salvage, salvage + (25 if day == 15059 else 0), "next rollover after RETRY")
	_dispose(game)


func _replay_fixture() -> Dictionary:
	var game := _calendar_game(15059)
	game.keep_running_seconds = _seconds(15060) - 0.25
	var snapshot := game.create_snapshot()
	_dispose(game)
	return snapshot


func _assert_away_slots(game: VaultGame, expected: Dictionary, day: int) -> void:
	for path: String in [game.checkpoint_path, game.save_path]:
		# Read this exact file so a valid backup cannot mask a failed write.
		var result := game.save_load._read_snapshot(path)
		_assert_true(result.ok, "readable away snapshot at " + path)
		if not result.ok:
			continue
		var saved: Dictionary = result.snapshot
		var valid := game._is_snapshot_shape_valid(saved) and saved.has_all(["milestones", "keep_running", "food"])
		_assert_true(valid, "valid away snapshot at " + path)
		_assert_variants_equal(expected, saved, "complete away state at " + path)
		if valid:
			_assert_equal(saved.milestones.anniversaries, 1000, "capped count at " + path)
			_assert_equal(VaultGame._keep_running_day_at(saved.keep_running.seconds), day, "saved day at " + path)
			_assert_equal(saved.food.salvage, expected.food.salvage, "saved salvage at " + path)


func _test_replay() -> void:
	var fixture := _replay_fixture()
	var expected := {}
	var ticks := 12
	for mode: String in ["live", "sync", "sliced"]:
		var game := _fresh()
		_assert_true(game.apply_snapshot(fixture), "same starting state for " + mode)
		var counter := _count_saves(game)
		if mode == "live":
			game.step_simulation(ticks * VaultGame.SIMULATION_TICK)
			expected = game.create_snapshot()
			_assert_equal(game.keep_running_day(), 15060, "live crosses Day 15060")
			_assert_equal(game.food_system.salvage, fixture.food.salvage + 25, "live reward")
		else:
			var reports := []
			game.away_finished.connect(func(report: Dictionary) -> void: reports.append(report))
			if mode == "sync":
				game.run_away_catchup(ticks)
			else:
				game.away_ticks_per_frame = 2
				_assert_true(game.start_away_catchup(ticks), "sliced replay starts")
				for frame in 6:
					_assert_equal(counter.writes, [], "no intermediate writes")
					game._advance_away_slice()
			_assert_false(game.away_active(), "replay settled")
			_assert_equal(reports.size(), 1, "one report")
			if reports.size() == 1:
				var report: Dictionary = reports[0]
				_assert_equal([report.ran_ticks, report.day_from, report.day_to], [ticks, 15059, 15060], "one boundary crossed")
				_assert_equal(report.claims, [AWAY_CLAIM], "one reported anniversary")
				_assert_equal([report.claimed_salvage, report.salvage_delta], [25, 25], "one net reward")
			_assert_true(game.create_snapshot() == expected, mode + " matches every live snapshot field")
		_assert_equal(counter.writes, [game.checkpoint_path, game.save_path], "one checkpoint then one primary")
		if mode != "live":
			_assert_away_slots(game, expected, 15060)
		_assert_equal(game.milestone_status().anniversary_day, 15075, "settled card")
		_dispose(game)


func _test_replay_rollback() -> void:
	var game := _fresh()
	_assert_true(game.apply_snapshot(_replay_fixture()), "restore before rollover")
	var original := game.create_snapshot()
	var counter := _count_saves(game)
	game.away_ticks_per_frame = 4
	_assert_true(game.start_away_catchup(12), "begin provisional replay")
	game._advance_away_slice()
	_assert_equal(game._away_report.claims, [AWAY_CLAIM], "claim reached before death")
	_assert_equal(game.food_system.salvage, original.food.salvage + 25, "provisional earnings")
	_assert_equal(counter.writes, [], "provisional claim is unsaved")
	game.residents[0].kill()
	game._advance_away_slice()
	var report := game._away_report
	_assert_true(report.rolled_back, "replay death triggers rollback")
	_assert_equal([report.claims, report.claimed_salvage, report.salvage_delta, report.feasts, report.meals_delta], [[], 0, 0, 0, 0], "no provisional gains")
	_assert_equal([game.keep_running_day(), game.milestone_anniversaries, game.get_alive_count()], [15059, 1000, 5], "original day, count and crew")
	_assert_variants_equal(original, game.create_snapshot(), "rollback restores complete gameplay state")
	_assert_equal(counter.writes, [game.checkpoint_path, game.save_path], "only rolled-back state settles")
	_assert_away_slots(game, original, 15059)
	_dispose(game)


func _test_recovery_bounds() -> void:
	var saturated := {"claimed": MILESTONES.IDS, "day": 15045, "anniversaries": 1000}
	_assert_equal(MILESTONES.evaluate(saturated), "", "no saturated payout before Day 15060")
	saturated.anniversaries = 1002
	saturated.day = 15075
	_assert_equal(MILESTONES.evaluate(saturated), "anniversary", "above-cap snapshots also follow the calendar")
	_assert_equal(MILESTONES.claim_anniversary_index(1002, 15075), 1001, "above-cap count cannot shift the claim")
	_assert_equal(MILESTONES.next_anniversary_day(1002, 15090), 15105, "above-cap count cannot shift the target")
	_assert_equal(MILESTONES.claim_anniversary_index(999, 15075), 999, "overdue index stays count-based")
	_assert_equal(MILESTONES.next_anniversary_day(999, 15075), 15045, "overdue target stays count-based")
	_assert_equal(MILESTONES.claim_anniversary_index(1000, 15000), 1000, "early saturated index has a floor")
	_assert_equal(MILESTONES.next_anniversary_day(1000, 15000), 15060, "early saturated target has a floor")
	for count in [1000, 1001]:
		var day := 15060 if count == 1000 else 15075
		var index := MILESTONES.claim_anniversary_index(1000, day)
		_assert_equal(index, count, "effective index on Day %d" % day)
		_assert_false(MILESTONES.is_late("anniversary", index, day), "scheduled claims are on time")
		var state := {"version": 1.0, "claimed": ["fed"], "anniversaries": float(count + 1)}
		_assert_false(MILESTONES.is_valid_state(state), "strict schema still rejects overflow")
		_assert_equal(MILESTONES.recover_overflow_state(state, day - 1), {}, "cannot recover one day early")
		var normalized := MILESTONES.recover_overflow_state(state, day)
		_assert_equal(normalized, {"version": 1, "claimed": ["fed"], "anniversaries": 1000}, "JSON integers recover")
		_assert_false(is_same(normalized.get("claimed"), state.claimed), "claim list is copied")
		_assert_equal(state.anniversaries, count + 1, "caller keeps original count")
	var valid := {"version": 1, "claimed": [], "anniversaries": 1001}
	_assert_false(MILESTONES.recover_overflow_state(valid, 15100).is_empty(), "plausible lag is allowed")
	var extreme := {"version": 1, "claimed": [], "anniversaries": 9007199254740993}
	_assert_equal(MILESTONES.recover_overflow_state(extreme, 60 + 15 * 9007199254740991), {}, "one excess integer beyond float precision")
	for value: Variant in [1000, 999, 1001.5, true, "1001", null, INF, -INF, NAN, 1e30, 9223372036854775807]:
		var bad := valid.duplicate()
		bad.anniversaries = value
		_assert_equal(MILESTONES.recover_overflow_state(bad, 15100), {}, "reject count %s" % str(value))
	for bad: Variant in [null, [], "milestones", {}, {"claimed": [], "anniversaries": 1001}]:
		_assert_equal(MILESTONES.recover_overflow_state(bad, 15100), {}, "wrong state shape")


func _write_slots(game: VaultGame, snapshot: Dictionary) -> void:
	for path: String in [game.save_path, game.checkpoint_path]:
		_assert_true(game.save_load.save_snapshot(snapshot, path).ok, "fixture writes at " + path)


func _test_invalid_slots() -> void:
	var game := _calendar_game(15100)
	var original := game.create_snapshot()
	var source := original.duplicate(true)
	source.milestones.anniversaries = 1001
	var mutations := {
		"Day 10": func(s: Dictionary) -> void: s.keep_running.seconds = _seconds(10),
		"last instant of Day 15059": func(s: Dictionary) -> void: s.keep_running.seconds = _seconds(15060) - 0.01,
		"1002 on Day 15074": func(s: Dictionary) -> void: s.keep_running.seconds = _seconds(15074); s.milestones.anniversaries = 1002,
		"fraction": func(s: Dictionary) -> void: s.milestones.anniversaries = 1001.5,
		"boolean": func(s: Dictionary) -> void: s.milestones.anniversaries = true,
		"string": func(s: Dictionary) -> void: s.milestones.anniversaries = "1001",
		"huge": func(s: Dictionary) -> void: s.milestones.anniversaries = 1e30,
		"duplicate": func(s: Dictionary) -> void: s.milestones.claimed = ["steady", "steady"],
		"invalid id": func(s: Dictionary) -> void: s.milestones.claimed = ["anniversary"],
		"wrong id type": func(s: Dictionary) -> void: s.milestones.claimed = [2],
		"wrong list type": func(s: Dictionary) -> void: s.milestones.claimed = "fed",
		"extra key": func(s: Dictionary) -> void: s.milestones.extra = 0,
		"missing claims": func(s: Dictionary) -> void: s.milestones.erase("claimed"),
		"unsupported version": func(s: Dictionary) -> void: s.milestones.version = 2,
		"fractional version": func(s: Dictionary) -> void: s.milestones.version = 1.5,
		"boolean version": func(s: Dictionary) -> void: s.milestones.version = true,
		"clock version": func(s: Dictionary) -> void: s.keep_running.version = 99,
		"clock type": func(s: Dictionary) -> void: s.keep_running.seconds = "608000",
		"no clock": func(s: Dictionary) -> void: s.erase("keep_running"),
		"no Annex": func(s: Dictionary) -> void: s.erase("annex"),
		"unfinished Annex": func(s: Dictionary) -> void: s.annex.done = false,
		"Annex flag type": func(s: Dictionary) -> void: s.annex.done = 1,
	}
	for reason: String in mutations:
		var bad := source.duplicate(true)
		mutations[reason].call(bad)
		_write_slots(game, bad)
		_assert_true(game.peek_save().is_empty(), "peek rejects " + reason)
		_assert_false(game.day_checkpoint_retry_status().ok, "checkpoint rejects " + reason)
		_assert_false(game.load_game(), "LOAD rejects " + reason)
		_assert_true(game.create_snapshot() == original, "atomic rejection for " + reason)
	_dispose(game)


# Cross a filesystem timestamp boundary so even an identical rewrite is observable.
func _wait_for_mtime(game: VaultGame) -> void:
	var newest := 0
	for file: Array in _files(game).values():
		newest = maxi(newest, file[1])
	OS.delay_msec(clampi(ceili((newest + 1 - Time.get_unix_time_from_system()) * 1000) + 20, 0, 1100))


func _test_overflow_slots(day: int) -> void:
	var game := _calendar_game(10)
	var snapshot := game.create_snapshot()
	snapshot.keep_running.seconds = _seconds(day)
	snapshot.milestones.anniversaries = 1001 if day == 15060 else 1002
	var untouched := snapshot.duplicate(true)
	_write_slots(game, snapshot)
	_wait_for_mtime(game)
	_assert_read_only(game, day, snapshot.food.salvage, day + 15)
	_assert_true(game.apply_snapshot(snapshot), "direct apply accepts plausible overflow")
	_assert_equal(snapshot, untouched, "apply never normalizes the caller's dictionary")
	_assert_equal(game.create_snapshot().milestones, {"version": 1, "claimed": MILESTONES.IDS, "anniversaries": 1000}, "only in-memory count changes")
	_rollover(game)
	_assert_equal(game.food_system.salvage, snapshot.food.salvage, "no catch-up after repair")
	_assert_equal(game.peek_save().milestones.anniversaries, 1000, "next ordinary save persists normalized count")
	_roll_to_day(game, day + 15)
	_assert_equal(game.milestone_last_claim_text, CLAIM % (day + 15), "recovered calendar continues")
	_assert_equal(game.food_system.salvage, snapshot.food.salvage + 25, "recovered calendar pays once")
	_dispose(game)


func _check_hud(game: VaultGame, fixed: int, target: int, left: int, last: String) -> void:
	# Leave the calendar as the default Next, below the actionable Reclaimer cost.
	game.food_system.salvage = COST - 1
	game.player_orders.clear_survival_tips()
	var orders := game.player_orders
	var status := game.milestone_status()
	_assert_true(status.size() == 11 and status.has_all(STATUS_KEYS), "unchanged public status")
	_assert_equal(status.anniversary_day, target, "five-digit target")
	_assert_equal(status.last_claim_text, last, "actual claim retained")
	_assert_equal(status.goal_text, "ANNIVERSARY · hold to Day %d · %d day%s · +25 salvage" % [target, left, "" if left == 1 else "s"], "dated goal")
	_assert_equal(status.next_text, "Next: YOU hold the vault to Day %d · +25 salvage" % target, "dated Next")
	await _show(game, status.next_text)
	_assert_true(orders.milestones_card.is_visible_in_tree(), "milestones card visible")
	_assert_true(orders.milestones_header.is_visible_in_tree(), "milestones header visible")
	_assert_true(orders.milestones_goal_label.is_visible_in_tree(), "milestones goal visible")
	_assert_true(orders.milestones_progress.is_visible_in_tree(), "milestones progress visible")
	if not last.is_empty():
		_assert_true(orders.milestones_last_claim_label.is_visible_in_tree(), "last claim visible")
	_assert_equal(orders.milestones_header.text, "MILESTONES · %d/6 · ANNIV in %dd" % [fixed, left], "header countdown")
	_assert_approximately(orders.milestones_progress.value, 1.0 - left / 15.0, 0.001, "elapsed fraction")
	_assert_equal(orders.milestones_last_claim_label.text, last, "no false late suffix")
	var card := orders.milestones_card
	_assert_equal(card.get_child_count(), 5, "original card rows")
	_assert_true(root.get_visible_rect().encloses(card.get_global_rect()), "whole card on screen")
	_assert_false(card.get_global_rect().intersects(orders.right_scroll.get_global_rect()), "card clears roster")
	for label: Label in _card_labels(orders):
		if label.is_visible_in_tree():
			_assert_label_fits(label, 2, label.text)
			_assert_true(card.get_global_rect().encloses(label.get_global_rect()), "label inside card")
	for control: Control in [card, orders.objective_label, orders.milestones_goal_label, orders.milestones_progress]:
		for sibling: Node in control.get_parent().get_children():
			if sibling is Control and sibling != control and sibling.is_visible_in_tree():
				_assert_false(control.get_global_rect().intersects(sibling.get_global_rect()), "%s clears %s" % [control.name, sibling.name])


func _test_calendar_hud() -> void:
	var game := _calendar_game(15044, 999)
	for day: int in [15045, 15059, 15060, 15074, 15075]:
		_roll_to_day(game, day)
		var last := 15045 if day < 15060 else (15060 if day < 15075 else 15075)
		_wait_for_mtime(game)
		var files := _files(game)
		await _check_hud(game, 6, last + 15, last + 15 - day, CLAIM % last)
		var texts := _card_texts(game.player_orders)
		for refresh in 50:
			game.player_orders.refresh()
			_assert_equal(_card_texts(game.player_orders), texts, "stable HUD on Day %d" % day)
		_assert_equal(_files(game), files, "refresh preserves all file bytes and mtimes on Day %d" % day)
	_dispose(game)


func _test_five_hud() -> void:
	var game := _last_stage_game()
	for day: int in [20, 30, 45]:
		_roll_to_day(game, day)
	game.milestone_anniversaries = 1000
	var salvage := game.food_system.salvage
	_roll_to_day(game, 15060)
	_assert_equal(game.food_system.salvage, salvage + 25, "5/6 pays at saturation")
	_roll_to_day(game, 15074)
	await _check_hud(game, 5, 15075, 1, CLAIM % 15060)
	salvage = game.food_system.salvage
	_rollover(game)
	_assert_equal(game.food_system.salvage, salvage + 25, "5/6 pays again")
	_assert_equal(game.milestone_claimed_ids, ["comforts", "fed", "day20", "day30", "day45"], "STEADY CREW remains unclaimed")
	await _check_hud(game, 5, 15090, 15, CLAIM % 15075)
	_dispose(game)
