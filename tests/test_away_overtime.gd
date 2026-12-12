extends "res://tests/contracts_base.gd"

# AWAY OVERTIME: after a clean full replay, real hours 3-12 pay the replay's measured Reclaimer
# income at 240 sim-s per real hour (salvage only, once, before the card's net figures and the saves).

const FULL := 4800
const H3 := 10800
const H8 := 28800
const H12 := 43200
const H24 := 86400
const REPLAY_SIM := 480
const T0 := 1700000000
const SAVE := "user://test_away_overtime_save.json"
const CHECKPOINT := "user://test_away_overtime_checkpoint.json"
const CONTENT_WIDTH := 466.0


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("away_overtime_curve_boundaries", _test_curve)
	_run_case("away_overtime_measured_income_and_state_parity", _test_parity)
	_run_case("away_overtime_rejects_unsafe_partial_and_test_replays", _test_rejects)
	_run_case("away_overtime_settles_once_and_persists", _test_settles_once)
	await _run_frame_case("away_overtime_load_resumed_and_retry", _test_load_resumed)
	await _run_frame_case("away_overtime_card_net_and_ten_line_fit", _test_card)
	for path: String in [SAVE, CHECKPOINT]:
		_remove_test_save(path)
	_finish_suite("AWAY OVERTIME")


# A healthy kept vault with the Annex open and powered Reclaimers, as test_reclaimer_away builds it.
func _vault(reclaimers: int) -> VaultGame:
	var game := _running()
	for index in 4:
		_add(game, VaultBuilding.Kind.BED)
	for index in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for kind: int in [VaultBuilding.Kind.AIR_RECYCLER, VaultBuilding.Kind.RECREATION_CONSOLE, VaultBuilding.Kind.MEDICAL_BED, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	_calm(game)
	_regrid(game)
	game.annex_meals = VaultGame.ANNEX_MEALS - 1
	game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1
	game.food_system.meals = 600
	game.food_system.raw_food = 100
	game.food_system.salvage = 100
	game._advance_annex(6.0)
	_assert_true(game.annex_done, "fixture: the Annex is open")
	game.reclaim_active = false
	for index in reclaimers:
		_reclaimer(game).production_progress = 0.0
	_calm(game)
	_regrid(game)
	return game


func _drain(game: VaultGame) -> Dictionary:
	while game.away_active():
		game._run_away_tick()
	return game._away_report.duplicate(true)


func _away(game: VaultGame, seconds: int, ticks := FULL) -> Dictionary:
	_assert_true(game.start_away_catchup(ticks, seconds), "fixture: the replay starts (%d s)" % seconds)
	return _drain(game)


func _ticks_to(game: VaultGame, ran: int) -> void:
	while game.away_active() and int(game._away_report.ran_ticks) < ran:
		game._run_away_tick()


func _expected_award(reclaimed: int, seconds: int) -> int:
	@warning_ignore("integer_division")
	return reclaimed * VaultAway.overtime_sim_seconds(seconds) / REPLAY_SIM


func _unpaid(report: Dictionary, label: String) -> void:
	_assert_equal([int(report.overtime_seconds), int(report.overtime_salvage)], [0, 0], "%s: no overtime fields" % label)


func _test_curve() -> void:
	var table: Array[Array] = [
		[-9223372036854775807, 0], [-1, 0], [0, 0], [H3 - 1, 0], [H3, 0], [H3 + 1, 0], [H3 + 14, 0], [H3 + 15, 1],
		[H3 + 3600, 240], [H8, 1200], [H12 - 1, 2159], [H12, 2160], [H12 + 1, 2160], [H24, 2160], [9223372036854775807, 2160],
	]
	for row: Array in table:
		_assert_equal(VaultAway.overtime_sim_seconds(int(row[0])), int(row[1]), "%d s away earns %d overtime sim-s" % [int(row[0]), int(row[1])])
	_assert_equal(typeof(VaultAway.overtime_sim_seconds(H8)), TYPE_INT, "the curve is an integer")
	_assert_equal([VaultAway.OVERTIME_END, VaultAway.OVERTIME_SIM_PER_HOUR], [H12, 240], "12 h ceiling at 240 sim-s per real hour")
	_assert_equal([VaultAway.CAP_TICKS, VaultAway.TIER2_END, VaultAway.MIN_AWAY_SECONDS, VaultAway.TIER1_SECONDS], [4800, H3, 300, 3600], "the replay curve constants are unchanged")
	for row: Array in [[299, 0], [3600, 4000], [H3, 4800], [H8, 4800], [H24, 4800]]:
		_assert_equal(VaultAway.ticks_for(int(row[0])), int(row[1]), "ticks_for(%d) is unchanged" % int(row[0]))
	_assert_equal(roundi(VaultAway.CAP_TICKS * VaultGame.SIMULATION_TICK), REPLAY_SIM, "a full replay is 480 sim-s")
	for row: Array in [[H8, H8 - H3, "5h 0m"], [H3 + 15, 15, "<1m"], [H3 + 60, 60, "1m"], [H12, H12 - H3, "9h 0m max"], [H24, H12 - H3, "9h 0m max"]]:
		var report := VaultAway.empty_report()
		report.away_seconds = int(row[0])
		report.overtime_seconds = int(row[1])
		_assert_equal(VaultAway.overtime_label(report), str(row[2]), "%d s away reads %s" % [int(row[0]), str(row[2])])


# One Reclaimer is switched off for the first half of the replay, so the measured income differs from installed capacity.
func _away_half_off(game: VaultGame, seconds: int) -> Dictionary:
	var first: VaultBuilding = null
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			first = building
			break
	first.manually_disabled = true
	_regrid(game)
	_assert_true(game.start_away_catchup(FULL, seconds), "fixture: the half-off replay starts (%d s)" % seconds)
	_ticks_to(game, FULL / 2)
	first.manually_disabled = false
	_regrid(game)
	return _drain(game)


func _test_parity() -> void:
	var control := _vault(2)
	var game := _vault(2)
	var salvage_before := game.food_system.salvage
	var short := _away_half_off(control, H3)
	var long := _away_half_off(game, H8)
	var reclaimed := int(long.reclaimed_salvage)
	var award := int(long.overtime_salvage)
	_assert_true(reclaimed > 0, "fixture: the Reclaimers earned during the replay (%d)" % reclaimed)
	_assert_equal(int(short.reclaimed_salvage), reclaimed, "both replays measure the same Reclaimer income")
	var capacity := 0
	for building: VaultBuilding in game.buildings:
		if building.kind == RK and building.complete:
			capacity += roundi(REPLAY_SIM / building.get_reclaim_seconds())
	_assert_true(reclaimed != capacity, "fixture: measured income %d differs from installed capacity %d" % [reclaimed, capacity])
	_assert_true(int(short.claimed_salvage) > 0 or int(short.salvage_delta) != reclaimed, "fixture: milestones or spending move salvage beyond the Reclaimers (claims %d, net %d)" % [int(short.claimed_salvage), int(short.salvage_delta)])
	_unpaid(short, "3 h control")
	_assert_equal(award, _expected_award(reclaimed, H8), "8 h pays reclaimed x 1200 / 480")
	@warning_ignore("integer_division")
	_assert_equal(award, reclaimed * 5 / 2, "8 h pays 2.5x the measured income (%d)" % award)
	_assert_true(award != _expected_award(int(short.salvage_delta), H8) and award != _expected_award(reclaimed + int(short.claimed_salvage), H8), "the numerator is the Reclaimer income only")
	_assert_equal(int(long.overtime_seconds), H8 - H3, "the report counts the 5 h of overtime")
	_assert_equal(int(long.salvage_delta), int(short.salvage_delta) + award, "the card net includes the award")
	_assert_equal(game.food_system.salvage, control.food_system.salvage + award, "the stock holds exactly the award more")
	_assert_equal(game.food_system.salvage, salvage_before + int(long.salvage_delta), "the net figure matches the stock")
	var expected := short.duplicate(true)
	expected.merge({"away_seconds": H8, "salvage_delta": int(short.salvage_delta) + award, "overtime_seconds": H8 - H3, "overtime_salvage": award}, true)
	_assert_variants_equal(expected, long, "the reports differ only in time away, salvage and the two overtime fields")
	game.food_system.salvage -= award
	_assert_variants_equal(control.create_snapshot(), game.create_snapshot(), "the vaults differ only in salvage: no contract, milestone, production or mood advance")
	_dispose(control)
	_dispose(game)
	# 24 h pays the 12 h ceiling: 120 x 2160 / 480 = 540.
	var day := _vault(2)
	var day_before := day.food_system.salvage
	var r24 := _away(day, H24)
	_assert_equal(int(r24.reclaimed_salvage), 120, "fixture: two Reclaimers earn 120")
	_assert_equal([int(r24.overtime_seconds), int(r24.overtime_salvage)], [H12 - H3, 540], "24 h pays exactly the 12 h award and counts at most 9 h")
	_assert_equal(day.food_system.salvage, day_before + int(r24.salvage_delta), "the 24 h net includes the award")
	_dispose(day)
	# Real settlement at the threshold: 15 s past 3 h earns 1 sim-s (120 x 1 / 480 floors to 0), 105 s earns 7 (1.75 -> 1).
	var just := _vault(2)
	var r_just := _away(just, H3 + 15)
	_assert_equal(int(r_just.reclaimed_salvage), 120, "fixture: two Reclaimers earn 120")
	_unpaid(r_just, "a floored zero award")
	_dispose(just)
	var edge := _vault(2)
	var r_edge := _away(edge, H3 + 105)
	_assert_equal([int(r_edge.overtime_seconds), int(r_edge.overtime_salvage)], [105, 1], "105 s past 3 h pays 120 x 7 / 480 = 1, floored")
	_dispose(edge)
	# No Reclaimer income: nothing to pay.
	var none_long := _vault(0)
	var n8 := _away(none_long, H8)
	_assert_equal([int(n8.reclaimed_salvage), str(n8.stop), int(n8.ran_ticks)], [0, "", FULL], "fixture: a clean full replay with no Reclaimers")
	_unpaid(n8, "zero Reclaimer income")
	_dispose(none_long)
	_test_contract_threshold()


# AUTO-SIGN on, and the award lifts the stock over the next contract's threshold: settlement signs
# nothing, and the next live tick signs as usual.
func _contract_vault(salvage: int) -> VaultGame:
	var game := _unlocked(salvage, 600)
	for index in 4:
		_add(game, VaultBuilding.Kind.BED)
	for index in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for kind: int in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	game.reclaim_active = false
	for index in 2:
		_reclaimer(game).production_progress = 0.0
	_calm(game)
	_regrid(game)
	game.food_system.salvage = salvage
	game.food_system.raw_food = 100
	_assert_true(game.set_contract_auto(true), "fixture: AUTO-SIGN is on")
	return game


func _test_contract_threshold() -> void:
	var game := _contract_vault(0)
	var threshold := game.contract_price(game.contract_number()) + VaultGame.CONTRACT_SALVAGE_FLOOR
	var report := _away(game, H8)
	var award := int(report.overtime_salvage)
	_assert_true(award > 0, "fixture: the 8 h replay is paid")
	_assert_true(game.food_system.salvage - award < threshold and game.food_system.salvage >= threshold, "fixture: the award alone lifts the stock (%d - %d) over the threshold %d" % [game.food_system.salvage, award, threshold])
	_assert_equal([game.contracts_done, game.contract_active, (report.contracts as Array).size()], [0, false, 0], "settlement signs and finishes nothing")
	game._simulation_step(VaultGame.SIMULATION_TICK)
	_assert_true(game.contract_active, "the next live tick AUTO-SIGNs as usual")
	_dispose(game)


func _test_rejects() -> void:
	# Danger before the first tick.
	var first := _vault(2)
	var before := first.food_system.salvage
	first.residents[0].needs.mood = 10.0
	_assert_true(first.start_away_catchup(FULL, H8), "fixture: a replay starts in danger")
	var r_first := first._away_report.duplicate(true)
	_assert_equal([str(r_first.stop), int(r_first.ran_ticks)], ["mood", 0], "fixture: the guard stops at tick zero")
	_unpaid(r_first, "danger at tick zero")
	_assert_equal(first.food_system.salvage, before, "no salvage at tick zero")
	_dispose(first)
	# Danger in the middle.
	var middle := _vault(2)
	_assert_true(middle.start_away_catchup(FULL, H8), "fixture: middle replay starts")
	_ticks_to(middle, 1200)
	middle.oxygen_system.oxygen = 0.0
	var r_middle := _drain(middle)
	_assert_true(str(r_middle.stop) == "oxygen" and int(r_middle.ran_ticks) < FULL, "fixture: stopped mid-replay at %d" % int(r_middle.ran_ticks))
	_assert_true(int(r_middle.reclaimed_salvage) > 0, "fixture: income before the stop")
	_unpaid(r_middle, "danger mid-replay")
	_dispose(middle)
	# Danger on the final tick, with full counts.
	var last := _vault(2)
	var last_before := last.food_system.salvage
	_assert_true(last.start_away_catchup(FULL, H8), "fixture: final-tick replay starts")
	_ticks_to(last, FULL - 1)
	last.oxygen_system.oxygen = 0.0
	var r_last := _drain(last)
	_assert_equal([str(r_last.stop), int(r_last.ran_ticks), int(r_last.credited_ticks)], ["oxygen", FULL, FULL], "fixture: the danger lands on the final tick with full counts")
	_assert_true(int(r_last.reclaimed_salvage) > 0, "fixture: the final-tick replay earned")
	_unpaid(r_last, "danger on the final tick")
	_assert_equal(last.food_system.salvage, last_before + int(r_last.salvage_delta), "the net is the replay alone")
	_dispose(last)
	# A death on the final tick rolls back after provisional gains.
	var dying := _vault(2)
	var dying_before := dying.food_system.salvage
	dying.away_test_disable_guard = true
	_assert_true(dying.start_away_catchup(FULL, H8), "fixture: dying replay starts")
	_ticks_to(dying, FULL - 1)
	_assert_true(int(dying._away_report.reclaimed_salvage) > 0, "fixture: provisional Reclaimer gains")
	dying.residents[0].kill()
	var r_dead := _drain(dying)
	_assert_true(bool(r_dead.rolled_back), "fixture: a death rolls the replay back")
	_unpaid(r_dead, "rollback")
	_assert_equal(dying.food_system.salvage, dying_before, "rollback restores the stock with no award")
	_dispose(dying)
	# Partial credit: a full replay of fewer than 4800 ticks never pays, however long the absence.
	var partial := _vault(2)
	var r_partial := _away(partial, H8, 1000)
	_assert_equal([int(r_partial.ran_ticks), int(r_partial.credited_ticks)], [1000, 1000], "fixture: a clean 1000-tick replay")
	_assert_true(int(r_partial.reclaimed_salvage) > 0, "fixture: the partial replay earned")
	_unpaid(r_partial, "partial credit")
	_dispose(partial)
	# Full credit, but only 1000 clean ticks ran before the finish.
	var cut := _vault(2)
	_assert_true(cut.start_away_catchup(FULL, H8), "fixture: a full-credit replay starts")
	_ticks_to(cut, 1000)
	_assert_true(int(cut._away_report.reclaimed_salvage) > 0 and str(cut._away_report.stop) == "", "fixture: clean income before the cut")
	cut._finish_away_catchup()
	var r_cut := cut._away_report.duplicate(true)
	_assert_equal([int(r_cut.ran_ticks), int(r_cut.credited_ticks)], [1000, FULL], "fixture: a partial finish of a full credit")
	_unpaid(r_cut, "a partial finish")
	_dispose(cut)
	# Test cap overrides below, at and above the cap pay nothing.
	for override: int in [4000, FULL, 6000]:
		var tested := _vault(2)
		tested.away_test_cap_override = override
		var r_test := _away(tested, H8)
		_assert_true(int(r_test.reclaimed_salvage) > 0, "fixture: override %d replay earned" % override)
		if override >= FULL:
			_assert_equal([int(r_test.ran_ticks), int(r_test.credited_ticks), str(r_test.stop)], [FULL, FULL, ""], "fixture: override %d is a clean full replay" % override)
		_unpaid(r_test, "override %d" % override)
		_dispose(tested)


func _saved_salvage(path: String) -> int:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or not parsed.get("game") is Dictionary:
		_assert_true(false, "%s holds a saved vault" % path)
		return -1
	return int(parsed.game.food.salvage)


func _test_settles_once() -> void:
	var reference := _vault(2)
	var game := _vault(2)
	# Off the day grid, so the final away_progress comes only from inside the settlement.
	for vault: VaultGame in [reference, game]:
		vault.keep_running_seconds += 1.0
		vault.status_message = ""
	var r_reference := _away(reference, H8)
	_assert_true(int(r_reference.overtime_salvage) > 0, "fixture: the reference replay is paid")
	var events := {"finished": 0, "reentered": 0}
	game.away_finished.connect(func(_report: Dictionary) -> void: events.finished += 1)
	# The final away_progress (done == total) tries to settle again from inside the settlement.
	game.away_progress.connect(func(done: int, total: int, _day: int) -> void:
		if done == total and game.status_message == "WELCOME BACK" and events.reentered == 0:
			events.reentered += 1
			game._finish_away_catchup())
	_assert_true(game.start_away_catchup(FULL, H8), "fixture: replay starts")
	_ticks_to(game, FULL - 1)
	for path: String in [game.save_path, game.checkpoint_path]:
		_remove_test_save(path)
	var report := _drain(game)
	_assert_equal(events.reentered, 1, "fixture: the settlement's own final progress signal re-entered it")
	_assert_equal(events.finished, 1, "one settlement, one WELCOME BACK")
	_assert_equal(int(report.overtime_salvage), int(r_reference.overtime_salvage), "re-entry pays exactly once")
	_assert_equal(game.food_system.salvage, reference.food_system.salvage, "the stock holds one award")
	for path: String in [game.save_path, game.checkpoint_path]:
		_assert_true(FileAccess.file_exists(path), "settlement wrote %s" % path)
		_assert_equal(_saved_salvage(path), game.food_system.salvage, "%s holds the paid salvage" % path)
	# A sequential duplicate call does nothing at all.
	for path: String in [game.save_path, game.checkpoint_path]:
		_remove_test_save(path)
	var salvage := game.food_system.salvage
	game._finish_away_catchup()
	_assert_equal([game.food_system.salvage, events.finished], [salvage, 1], "a duplicate finish pays and emits nothing")
	for path: String in [game.save_path, game.checkpoint_path]:
		_assert_false(FileAccess.file_exists(path), "a duplicate finish writes nothing to %s" % path)
	_dispose(reference)
	_dispose(game)


func _launch(now: int) -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	game.set_away_clock(func() -> int: return now)
	game.save_path = SAVE
	game.checkpoint_path = CHECKPOINT
	game.away_ticks_per_frame = 400
	root.add_child(game)
	game.set_process(false)
	return game


func _settle(game: VaultGame) -> void:
	var slices := 0
	while game.away_active() and slices < 100:
		game._advance_away_slice()
		slices += 1


func _write_save() -> Dictionary:
	for path: String in [SAVE, CHECKPOINT]:
		_remove_test_save(path)
	var game := _vault(2)
	game.save_path = SAVE
	game.checkpoint_path = CHECKPOINT
	game.set_away_clock(func() -> int: return T0)
	_assert_true(game.save_game(false), "fixture: the Reclaimer vault saves at T0")
	var snapshot := game.create_snapshot()
	_dispose(game)
	return snapshot


func _reports(game: VaultGame) -> Array:
	var reports: Array = []
	game.away_finished.connect(func(report: Dictionary) -> void: reports.append(report.duplicate(true)))
	return reports


func _test_load_resumed() -> void:
	var saved := _write_save()
	var saved_salvage := int(saved.food.salvage)
	var loaded := _launch(T0 + H8)
	var load_reports := _reports(loaded)
	_assert_true(loaded.load_game(), "8 h LOAD succeeds")
	_assert_true(loaded.away_active(), "8 h LOAD starts the replay")
	_settle(loaded)
	_assert_equal(load_reports.size(), 1, "LOAD settles once")
	var r_load: Dictionary = load_reports[0] if not load_reports.is_empty() else VaultAway.empty_report()
	_assert_equal(int(r_load.away_seconds), H8, "LOAD passes the absence")
	_assert_true(int(r_load.overtime_salvage) > 0, "8 h LOAD pays overtime")
	_assert_equal(int(r_load.overtime_salvage), _expected_award(int(r_load.reclaimed_salvage), H8), "LOAD pays the measured income")
	var paid := loaded.food_system.salvage
	_assert_equal(_saved_salvage(SAVE), paid, "the restamped save holds the paid salvage")
	_dispose(loaded)
	# A second cold LOAD at the same time pays nothing new.
	var again := _launch(T0 + H8)
	var again_reports := _reports(again)
	_assert_true(again.load_game(), "second cold LOAD succeeds")
	_assert_false(again.away_active(), "the restamped save cannot replay again")
	_assert_equal([again_reports.size(), again.food_system.salvage], [0, paid], "second cold LOAD pays nothing new")
	_dispose(again)
	# CONTINUE is the same door as LOAD.
	_write_save()
	var via_continue := _launch(T0 + H8)
	var continue_reports := _reports(via_continue)
	await _layout()
	via_continue.player_orders.briefing_continue_button.pressed.emit()
	_assert_true(via_continue.away_active(), "CONTINUE starts the replay")
	_settle(via_continue)
	_assert_equal(continue_reports.size(), 1, "CONTINUE settles once")
	if not continue_reports.is_empty():
		_assert_variants_equal(r_load, continue_reports[0], "CONTINUE reports exactly what LOAD does")
	_assert_equal(via_continue.food_system.salvage, paid, "CONTINUE pays what LOAD does")
	_dispose(via_continue)
	# RESUMED after an 8 h mobile pause.
	for path: String in [SAVE, CHECKPOINT]:
		_remove_test_save(path)
	var clock: Array[int] = [T0]
	var mobile := _vault(2)
	mobile.save_path = SAVE
	mobile.checkpoint_path = CHECKPOINT
	mobile.away_ticks_per_frame = 400
	mobile.set_away_clock(func() -> int: return clock[0])
	_assert_equal(mobile.food_system.salvage, saved_salvage, "fixture: the mobile vault matches the saved one")
	var mobile_reports := _reports(mobile)
	mobile._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	clock[0] = T0 + H8
	mobile._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_assert_true(mobile.away_active(), "RESUMED after 8 h starts the replay")
	_settle(mobile)
	_assert_equal(mobile_reports.size(), 1, "RESUMED settles once")
	if not mobile_reports.is_empty():
		var r_mobile: Dictionary = mobile_reports[0]
		_assert_equal(int(r_mobile.away_seconds), H8, "RESUMED passes the absence")
		_assert_equal([int(r_mobile.reclaimed_salvage), int(r_mobile.overtime_seconds), int(r_mobile.overtime_salvage)], [int(r_load.reclaimed_salvage), int(r_load.overtime_seconds), int(r_load.overtime_salvage)], "RESUMED pays what LOAD pays")
	_assert_equal(mobile.food_system.salvage, paid, "RESUMED ends with the LOAD stock")
	var resumed_salvage := mobile.food_system.salvage
	clock[0] = T0 + H8 + H8
	mobile._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_assert_false(mobile.away_active(), "a duplicate RESUMED cannot replay")
	_assert_equal([mobile_reports.size(), mobile.food_system.salvage], [1, resumed_salvage], "a duplicate RESUMED pays nothing")
	_dispose(mobile)
	# A clock moved back before the save pays nothing.
	_write_save()
	var back_clock: Array[int] = [T0 + H8]
	var back := _launch(T0 + H8)
	back.set_away_clock(func() -> int: return back_clock[0])
	back_clock[0] = T0 - H8
	var back_reports := _reports(back)
	_assert_true(back.load_game(), "LOAD with the clock moved back succeeds")
	_assert_false(back.away_active(), "a backward clock replays nothing")
	_assert_equal([back_reports.size(), back.food_system.salvage], [0, saved_salvage], "a backward clock pays nothing")
	_dispose(back)


func _card_report(overrides: Dictionary) -> Dictionary:
	var report := VaultAway.empty_report()
	report.merge({"away_seconds": H8, "credited_ticks": FULL, "ran_ticks": FULL, "capped": true, "day_from": 27, "day_to": 39,
		"meals_delta": 12, "salvage_delta": 364, "reclaimed_salvage": 120, "lowest_mood": 61, "lowest_name": "Bo",
		"overtime_seconds": H8 - H3, "overtime_salvage": 300}, true)
	report.merge(overrides, true)
	return report


func _texts(orders: PlayerOrders, report: Dictionary) -> Array[String]:
	var texts: Array[String] = []
	for pair: Array in orders.away_summary(report):
		texts.append(str(pair[0]))
	return texts


func _visible(orders: PlayerOrders) -> Array[String]:
	var texts: Array[String] = []
	for line: Label in orders.away_lines:
		if line.visible:
			texts.append(line.text)
	return texts


func _width(control: Control, text: String) -> float:
	return control.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, control.get_theme_font_size("font_size")).x


func _style_of(orders: PlayerOrders, report: Dictionary, text: String) -> String:
	for pair: Array in orders.away_summary(report):
		if str(pair[0]) == text:
			return str(pair[1])
	return ""


func _assert_card_fits(orders: PlayerOrders, report: Dictionary, label: String) -> void:
	orders._on_away_finished(report)
	await _layout()
	var view := Rect2(Vector2.ZERO, Vector2(1280, 720))
	_assert_equal(_visible(orders), _texts(orders, report), "%s: the card shows every summary row" % label)
	_assert_true(_texts(orders, report).size() <= orders.AWAY_CARD_LINES, "%s: at most %d rows (%d)" % [label, orders.AWAY_CARD_LINES, _texts(orders, report).size()])
	for line: Label in orders.away_lines:
		if line.visible:
			_assert_true(line.get_line_count() <= 1, "%s: '%s' stays on one row" % [label, line.text])
			_assert_true(_width(line, line.text) <= CONTENT_WIDTH, "%s: '%s' fits %d px (%.0f)" % [label, line.text, int(CONTENT_WIDTH), _width(line, line.text)])
			_assert_true(view.encloses(line.get_global_rect()), "%s: '%s' is on screen" % [label, line.text])
	_assert_true(view.encloses(orders.away_panel.get_global_rect()), "%s: the card is on screen (%s)" % [label, str(orders.away_panel.get_global_rect())])
	orders._close_away_card(false)


func _test_card() -> void:
	var game := _vault(2)
	var orders := game.player_orders
	await _layout()
	# 8 h: merged lead, overtime row in the reward style, no cap hint.
	var eight := _card_report({})
	_assert_equal(_texts(orders, eight), [
		"Vault ran 12 days · Day 27 → Day 39",
		"+12 meals · +364 salvage",
		"Reclaimers earned +120 salvage",
		"Lowest mood: Bo 61",
		"Overtime 5h 0m · Reclaimers +300 salvage",
	] as Array[String], "8 h paid card")
	_assert_equal(_style_of(orders, eight, "Overtime 5h 0m · Reclaimers +300 salvage"), "reward", "the overtime row reads as a reward")
	_assert_equal(_style_of(orders, eight, "Vault ran 12 days · Day 27 → Day 39"), "lead", "the merged intro is the lead row")
	var twelve := _card_report({"away_seconds": H12, "overtime_seconds": H12 - H3, "overtime_salvage": 540})
	_assert_equal(_texts(orders, twelve)[-1], "Overtime 9h 0m max · Reclaimers +540 salvage", "12 h reads max")
	var day := _card_report({"away_seconds": H24, "overtime_seconds": H12 - H3, "overtime_salvage": 540})
	_assert_equal(_texts(orders, day)[-1], "Overtime 9h 0m max · Reclaimers +540 salvage", "24 h reads max")
	var tiny := _card_report({"away_seconds": H3 + 15, "overtime_seconds": 15, "overtime_salvage": 1})
	_assert_equal(_texts(orders, tiny)[-1], "Overtime <1m · Reclaimers +1 salvage", "a sub-minute award reads <1m")
	# Net loss turned into a gain by the award: the same report unpaid reads as spending.
	var lost := _card_report({"salvage_delta": -50, "contract_salvage": 200, "overtime_seconds": 0, "overtime_salvage": 0})
	_assert_true(_texts(orders, lost).has("-50 salvage · 200 spent on contracts"), "fixture: unpaid, the salvage net is a spend")
	var gained := _card_report({"salvage_delta": 250, "contract_salvage": 200})
	_assert_true(_texts(orders, gained).has("+12 meals · +250 salvage"), "paid, the award turns the net into a gain")
	_assert_equal(_style_of(orders, gained, "+12 meals · +250 salvage"), "reward", "the gain reads green")
	# Unpaid layouts are byte-identical to before.
	var claims := [{"id": "day30", "title": "DAY 30", "reward": 30}]
	var unpaid := _card_report({"away_seconds": H3, "overtime_seconds": 0, "overtime_salvage": 0, "claims": claims, "claimed_salvage": 30})
	_assert_equal(_texts(orders, unpaid), [
		"Your vault ran 12 days while you were away",
		"Day 27 → Day 39",
		"+12 meals · +364 salvage",
		"Reclaimers earned +120 salvage",
		"MILESTONES  DAY 30 +30",
		"of which milestones +30 salvage",
		"Lowest mood: Bo 61",
		"Time away beyond 3 h isn't counted.",
	] as Array[String], "an unpaid 3 h card keeps today's text")
	var paid_claims := _card_report({"claims": claims, "claimed_salvage": 30})
	_assert_false(_texts(orders, paid_claims).has("of which milestones +30 salvage"), "a paid card drops the milestone subtotal")
	_assert_true(_texts(orders, paid_claims).has("MILESTONES  DAY 30 +30"), "a paid card keeps the MILESTONES row")
	var zero := _card_report({"overtime_seconds": 0, "overtime_salvage": 0, "reclaimed_salvage": 0})
	_assert_equal(_texts(orders, zero)[-1], "Time away beyond 3 h isn't counted.", "a zero award shows no overtime row")
	for text: String in _texts(orders, zero):
		_assert_false(text.begins_with("Overtime") or text.begins_with("No overtime"), "a zero award shows no overtime copy: %s" % text)
	# Stops and rollbacks.
	var stopped := _card_report({"ran_ticks": 2400, "day_to": 33, "stop": "mood", "stop_name": "Bo", "stop_value": 10, "overtime_seconds": 0, "overtime_salvage": 0})
	_assert_equal(_texts(orders, stopped)[-1], "No overtime: the crew needed you.", "a guard stop with income says why")
	_assert_equal(_style_of(orders, stopped, "No overtime: the crew needed you."), "hint", "in the hint style")
	var stopped_dry := stopped.duplicate(true)
	stopped_dry.reclaimed_salvage = 0
	_assert_equal(_texts(orders, stopped_dry)[-1], "Time away beyond 3 h isn't counted.", "a guard stop without income keeps the cap hint")
	var rolled := _card_report({"ran_ticks": 900, "day_to": 27, "meals_delta": 0, "salvage_delta": 0, "reclaimed_salvage": 0, "rolled_back": true, "overtime_seconds": 0, "overtime_salvage": 0})
	_assert_equal(_texts(orders, rolled), ["The crew held the vault steady. Nothing changed."] as Array[String], "a rollback keeps today's text")
	# The maximal paid card: every row kind at once, ten rows, all on screen.
	var many := [
		{"id": "comforts", "title": "STEADY CREW", "reward": 15}, {"id": "day30", "title": "DAY 30", "reward": 30},
		{"id": "fed", "title": "WELL FED", "reward": 20}, {"id": "day45", "title": "DAY 45", "reward": 45},
		{"id": "anniversary", "title": "ANNIVERSARY", "reward": 25},
	]
	var maximal := _card_report({"away_seconds": H24, "day_from": 9998, "day_to": 10010, "meals_delta": -1234, "salvage_delta": 999999,
		"reclaimed_salvage": 444444, "fabricated_parts": 99, "auto_fitted": 9, "recruits": ["Wilhelmina", "Bartholomew"],
		"contracts": [3, 4], "claims": many, "claimed_salvage": 135, "overtime_seconds": H12 - H3, "overtime_salvage": 999999})
	_assert_equal(_texts(orders, maximal).size(), orders.AWAY_CARD_LINES, "the maximal paid card fills exactly ten rows")
	_assert_equal(_texts(orders, maximal)[-1].begins_with("Overtime 9h 0m max · "), true, "the maximal card ends with the overtime row: %s" % _texts(orders, maximal)[-1])
	_assert_true(_texts(orders, maximal)[-1].ends_with("+999999 salvage"), "the overtime row is not truncated")
	for shape: Array in [["8 h", eight], ["12 h", twelve], ["24 h", day], ["<1m", tiny], ["maximal", maximal], ["stop", stopped], ["unpaid", unpaid], ["rollback", rolled]]:
		await _assert_card_fits(orders, shape[1], shape[0])
	# The static summary mirrors it within its 46-character wrap.
	var lines := VaultAway.summary_lines(eight)
	_assert_true(lines.has("Overtime 5h 0m · +300 salvage"), "the static summary names the overtime: %s" % str(lines))
	_assert_false(lines.has("The vault catches up for at most 3 h"), "the paid summary drops the cap sentence")
	for line: String in VaultAway.summary_lines(maximal):
		_assert_true(line.length() <= VaultAway.SUMMARY_LINE_LENGTH, "static line '%s' keeps the wrap" % line)
	_assert_true(VaultAway.summary_lines(maximal).has("Overtime 9h 0m max · +999999 salvage"), "the static max row")
	var static_unpaid := VaultAway.summary_lines(unpaid)
	_assert_equal(static_unpaid[-1], "The vault catches up for at most 3 h", "the unpaid static summary keeps the cap sentence")
	_dispose(game)
