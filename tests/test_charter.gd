extends "res://tests/prime_works_base.gd"

# VAULT CHARTER: frozen cross-wing entitlement, incoming-only save validation, and rank publication
# at the live/away boundary. Every record sidecar is owned by this suite and removed with its game.

const WING := 4242
const KR := VaultGame.KEEP_RUNNING_KEY
const PW := VaultGame.PRIME_WORKS_KEY
const RANK_13_STATUS := "CONTRACT 13 DONE · rank 13 VAULT PRIME ★9 · payday +10 mood · QUICK TURN 3:00"

var _record_serial := 0


# Observe the real store's reads and attempted/successful writes, retaining its atomic writer.
class CountingRecords extends WingRecords:
	var reads := 0
	var attempts: Array[Dictionary] = []
	var written: Array[Dictionary] = []

	func read() -> Dictionary:
		reads += 1
		return super.read()

	func _write(document: Dictionary, status: int) -> bool:
		attempts.append(document.duplicate(true))
		var ok := super._write(document, status)
		if ok:
			written.append(document.duplicate(true))
		return ok

	func reset_counts() -> void:
		reads = 0
		attempts.clear()
		written.clear()


func _run() -> void:
	_run_case("charter_freezes_once_at_keep_running", _test_freezes)
	_run_case("charter_old_kr_load_and_old_win_reentry", _test_old_loads)
	_run_case("charter_rank_five_gate_and_six_mark_ceiling", _test_entitlement)
	_run_case("charter_save_sparse_roundtrip_and_resets", _test_sparse_and_resets)
	_run_case("charter_save_incoming_allowance_atomic", _test_incoming_validation)
	_run_case("save_version_four", _test_save_version)
	_run_case("charter_contract_completion_records_immediately", _test_immediate_record)
	_run_case("charter_existing_rank13_recognized_on_first_tick", _test_first_tick)
	_run_case("charter_failed_record_never_announces", _test_failed_record)
	_run_case("charter_away_success_and_rollback", _test_away)
	_finish_suite("CHARTER")


func _attach_records(game: VaultGame) -> CountingRecords:
	_record_serial += 1
	var path := "user://test_charter_%d_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec(), _record_serial]
	var store := CountingRecords.new()
	store.path = path
	game.records_path = path
	game._wing_records = store
	game.tree_exiting.connect(func() -> void:
		for suffix: String in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix)), CONNECT_ONE_SHOT)
	return store


func _store(game: VaultGame) -> CountingRecords:
	return game.wing_records() as CountingRecords


func _bytes(game: VaultGame) -> String:
	return FileAccess.get_file_as_string(game.records_path) if FileAccess.file_exists(game.records_path) else ""


func _document(game: VaultGame) -> Dictionary:
	return JSON.parse_string(_bytes(game))


func _seed_stars(store: WingRecords, count: int) -> void:
	for index in count:
		_assert_true(store.record(0x2001 + index, true, 2, 7, 7, false, 13), "fixture: other wing %d has rank 13" % index)


# Unlike the seed-zero base fixture, this wing really records its seal win before KEEP RUNNING.
func _seeded_win(stars := 0) -> VaultGame:
	var game := _spawn_game()
	game.set_process(false)
	var store := _attach_records(game)
	_seed_stars(store, stars)
	game.new_game(false, WING, 7)
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 100.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 100.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	_calm(game)
	game.step_simulation(1.0)
	_assert_true(game.ended and game.outcome == "win", "fixture: seeded seal win")
	return game


func _ranked(done: int, stars := 0) -> VaultGame:
	var game := _seeded_win(stars)
	_assert_true(game.start_keep_running(), "fixture: KEEP RUNNING starts")
	game.user_paused = true
	game.reclaim_active = true
	return _prime(done, 0, 0, 0, _annex_open(game))


func _test_freezes() -> void:
	var game := _seeded_win(2)
	_assert_equal(game.charter_marks, 0, "the win panel has no frozen marks yet")
	_assert_true(game.start_keep_running(), "KEEP RUNNING freezes the charter")
	_assert_equal(game.charter_marks, 2, "two existing distinct wings lend two marks")
	_assert_equal(game.status_message, "Keep running: charter +2 Prime marks at rank 5.", "the charter status is exact")
	var expected_key := {"version": 1, "seconds": 0.0, "charter": 2}
	_assert_variants_equal(game.create_snapshot()[KR], expected_key, "the saved key freezes two")
	for path: String in [game.checkpoint_path, game.save_path]:
		var saved: Dictionary = game.save_load.load_snapshot(path)
		_assert_true(bool(saved.get("ok", false)), "KEEP RUNNING saved %s" % path)
		_assert_variants_equal(saved.snapshot[KR], expected_key, "the charter was frozen before this write")
	_seed_stars(_store(game), 3)
	game.contracts_done = 13
	_assert_true(game._record_progress(), "this wing earns its own first star")
	_assert_equal(game.charter_marks, 2, "this wing's own star cannot change its charter")
	_assert_equal(_store(game).charter_stars(), 3, "the sidecar now offers three stars to later wings")
	game._advance_keep_running(DayCycle.SECONDS_PER_DAY)
	_assert_false(game.start_keep_running(), "KEEP RUNNING cannot be entered a second time")
	_assert_equal(game.charter_marks, 2, "day rollover and a refused reentry keep the frozen charter")
	_assert_equal(game.create_snapshot()[KR].charter, 2, "later saves still carry two")
	_dispose(game)
	# Both old record guards must avoid even a sidecar read.
	for seeded: bool in [false, true]:
		var guarded := _won()
		var counter := _attach_records(guarded)
		if seeded:
			guarded.wing_seed = WING
			guarded.records_path = ""
		counter.reset_counts()
		_assert_false(guarded.records_enabled(), "fixture: %s records guard" % ("headless" if seeded else "seed zero"))
		_assert_true(guarded.start_keep_running(), "guarded KEEP RUNNING still starts")
		guarded.contracts_done = 13
		_assert_false(guarded._record_progress(), "guarded rank publication cannot raise a star")
		_assert_equal([guarded.charter_marks, counter.reads, counter.attempts.size()], [0, 0, 0], "guarded freeze and publication do no records I/O")
		_dispose(guarded)


func _test_old_loads() -> void:
	var game := _seeded_win(1)
	var old_win := _round(game.create_snapshot())
	_assert_true(game.start_keep_running(), "fixture: charter one")
	var saved := _round(game.create_snapshot())
	_seed_stars(_store(game), 3)
	_store(game).reset_counts()
	_assert_true(game.apply_snapshot(saved), "a saved Keep Running wing loads")
	_assert_equal(game.charter_marks, 1, "LOAD restores the saved one, never the sidecar's three")
	_assert_equal(game.create_snapshot()[KR].charter, 1, "re-save keeps the incoming charter")
	var legacy := saved.duplicate(true)
	legacy[KR].erase("charter")
	_assert_true(game.apply_snapshot(legacy), "an older two-key Keep Running save loads")
	_assert_equal(game.charter_marks, 0, "old Keep Running never borrows current stars")
	_assert_variants_equal(game.create_snapshot()[KR], {"version": 1, "seconds": 0.0}, "the old save re-saves without charter")
	_assert_true(game.apply_snapshot(old_win), "an older win-panel save loads")
	_assert_equal(game.charter_marks, 0, "the win-panel LOAD clears frozen marks")
	_assert_equal(_store(game).attempts.size(), 0, "none of the LOADs publish records")
	_assert_true(game.start_keep_running(), "the old win panel may reenter KEEP RUNNING")
	_assert_equal(game.charter_marks, 3, "reentry is a new freeze of the current three-star sidecar")
	_dispose(game)


func _test_entitlement() -> void:
	for done in MARKS_BY_DONE.size():
		_assert_equal(VaultGame.prime_marks_earned_for(done), MARKS_BY_DONE[done], "rank %d: the base schedule is unchanged" % done)
		_assert_equal(VaultGame.quick_turn_level_for(done), QUICK_BY_DONE[done], "rank %d: QUICK TURN is unchanged" % done)
		for charter in 4:
			var entitled := mini(6, MARKS_BY_DONE[done] + (charter if MARKS_BY_DONE[done] > 0 else 0))
			_assert_equal(VaultGame.prime_marks_entitled_for(done, charter), entitled, "rank %d, charter %d: exact entitlement" % [done, charter])
	for charter in 4:
		_assert_equal(VaultGame.prime_marks_entitled_for(999, charter), 6, "rank 999: the ceiling remains six")
	var game := _prime(4)
	game.charter_marks = 3
	_assert_equal([game.prime_marks_earned(), game.prime_marks_available()], [0, 0], "charter is gated before rank five")
	_assert_false(game.buy_prime("expansion"), "no EXPANSION before rank five")
	_assert_false(game.buy_prime("broker"), "no BROKER before rank five")
	_assert_false(game.fabricator_unlocked(), "charter never opens the Fabricator early")
	game.contracts_done = 5
	_assert_equal([game.prime_marks_earned(), game.prime_marks_available()], [4, 4], "rank five earns one plus three")
	for level in 3:
		_assert_true(game.buy_prime("expansion"), "EXPANSION %d buys" % (level + 1))
	_assert_false(game.buy_prime("expansion"), "a spendable fourth mark cannot buy level four")
	_assert_true(game.buy_prime("broker"), "the fourth mark buys BROKER one")
	_assert_equal([game.prime_expansion, game.prime_broker, game.prime_marks_available(), game.reclaimer_cap()], [3, 1, 0, 11], "four marks spent, normal Reclaimer cap")
	game.contracts_done = 6
	_assert_true(game.buy_prime("broker"), "rank six supplies the fifth mark")
	game.contracts_done = 8
	_assert_true(game.buy_prime("broker"), "rank eight supplies the sixth mark")
	_assert_equal([game.prime_expansion, game.prime_broker, game.prime_marks_available()], [3, 3, 0], "six levels use every entitled mark")
	_assert_false(game.buy_prime("broker"), "no fourth BROKER level")
	_assert_false(game.prime_works_complete(), "six purchased levels still require rank 13 for completion")
	_assert_false(game.fabricator_unlocked(), "six levels do not unlock the Fabricator before rank 13")
	for done in range(9, 14):
		game.contracts_done = done
		_assert_equal([game.prime_marks_earned(), game.prime_marks_available()], [6, 0], "rank %d adds no phantom marks" % done)
		_assert_equal(game.prime_works_complete(), done == 13, "rank %d: exact Works gate" % done)
		_assert_equal(game.fabricator_unlocked(), done == 13, "rank %d: exact Fabricator gate" % done)
	for row: Array in [[0, 0, 4], [1, 0, 5], [4, 0, 8], [5, 1, 9], [13, 3, 11], [999, 3, 11]]:
		_assert_equal(VaultGame.reclaimer_cap_for(row[0], row[1]), row[2], "Reclaimer cap %s is unchanged" % str(row))
	_assert_equal([VaultGame.contract_duration(7), VaultGame.contract_duration(8), VaultGame.contract_duration(11), VaultGame.contract_duration(14)], [360.0, 300.0, 240.0, 180.0], "QUICK TURN duration boundaries are unchanged")
	_dispose(game)


func _test_sparse_and_resets() -> void:
	var game := _unlocked()
	var old_bytes := JSON.stringify(game.create_snapshot(), "", true)
	_assert_equal(old_bytes.md5_text(), "02bfe02ada4a18af6d5d8bc58e5d043f", "charter zero keeps the existing unlocked fixture's snapshot bytes")
	_assert_variants_equal(game.create_snapshot()[KR], {"version": 1, "seconds": 0.0}, "zero charter is absent, never an explicit zero")
	for charter in range(1, 4):
		game.charter_marks = charter
		var saved := _round(game.create_snapshot())
		_assert_variants_equal(saved[KR], {"version": 1, "seconds": 0.0, "charter": charter}, "charter %d: exact sparse key" % charter)
		var live := _spawn_game()
		_assert_true(live.apply_snapshot(saved), "charter %d round-trips" % charter)
		_assert_equal(live.charter_marks, charter, "charter %d restored beside seconds" % charter)
		_assert_variants_equal(_round(live.create_snapshot()), saved, "charter %d: full saved dictionary round-trips" % charter)
		_dispose(live)
	game.charter_marks = 0
	_assert_equal(JSON.stringify(game.create_snapshot(), "", true), old_bytes, "clearing charter restores the exact original bytes")
	var old := _round(game.create_snapshot())
	game.charter_marks = 3
	_assert_true(game.apply_snapshot(old), "keyless charter LOAD succeeds over charter three")
	_assert_equal(game.charter_marks, 0, "keyless charter LOAD resets")
	_dispose(game)
	var seeded := _ranked(5, 3)
	seeded.new_wing()
	_assert_equal([seeded.charter_marks, seeded.keep_running], [0, false], "NEW WING resets the charter")
	_assert_false(seeded.create_snapshot().has(KR), "NEW WING has no Keep Running key")
	_dispose(seeded)
	var replay := _ranked(5, 2)
	var seed := replay.wing_seed
	replay.player_orders.replay_wing()
	_assert_equal([replay.wing_seed, replay.charter_marks, replay.keep_running], [seed, 0, false], "REPLAY keeps the key but resets charter and Keep Running")
	var fresh := _round(replay.create_snapshot())
	replay.charter_marks = 3
	_assert_true(replay.apply_snapshot(fresh), "a save without Keep Running loads")
	_assert_equal(replay.charter_marks, 0, "LOAD without Keep Running resets the charter too")
	_dispose(replay)


func _reject_unchanged(live: VaultGame, snapshot: Dictionary, label: String) -> void:
	var before := _round(live.create_snapshot())
	_assert_false(live._is_snapshot_shape_valid(snapshot), label + ": validator rejects")
	_assert_false(live.apply_snapshot(snapshot), label + ": LOAD rejects")
	_assert_variants_equal(_round(live.create_snapshot()), before, label + ": the entire live wing is untouched")


func _test_incoming_validation() -> void:
	var source := _ranked(5, 3)
	source.prime_expansion = 3
	source.prime_broker = 1
	var good := _round(source.create_snapshot())
	var live := _ranked(13, 3)
	live.charter_marks = 0
	var counter := _store(live)
	counter.reset_counts()
	_assert_true(live._is_snapshot_shape_valid(good), "incoming rank five and charter three allow four spent marks")
	_assert_true(live.apply_snapshot(good), "a live charter-zero vault accepts the incoming four marks")
	_assert_equal([live.contracts_done, live.charter_marks, live.prime_expansion, live.prime_broker], [5, 3, 3, 1], "all four incoming values restored")
	_assert_equal(counter.attempts.size(), 0, "validation and LOAD never publish records")
	# Set live allowance higher than the incoming one; neither live state nor the sidecar may lend it.
	live.contracts_done = 13
	live.charter_marks = 3
	for value: Variant in [0, true, false, 1.5, null, "3", -1, 4, NAN, INF]:
		var malformed := good.duplicate(true)
		malformed[KR]["charter"] = value
		_reject_unchanged(live, malformed, "charter %s" % str(value))
	# The Keep Running shape guard rejects bad charter values on its own, without Prime Works purchases.
	var no_works := good.duplicate(true)
	no_works.erase(PW)
	_assert_true(live._is_snapshot_shape_valid(no_works), "fixture: a charter save without Prime Works purchases is valid")
	for value: Variant in [0, true, false, 1.5, null, "3", -1, 4, NAN, INF]:
		var bare := no_works.duplicate(true)
		bare[KR]["charter"] = value
		_reject_unchanged(live, bare, "charter %s without Prime Works" % str(value))
	var missing := good.duplicate(true)
	missing[KR].erase("seconds")
	_reject_unchanged(live, missing, "missing seconds")
	var unknown := good.duplicate(true)
	unknown[KR]["stars"] = 3
	_reject_unchanged(live, unknown, "unknown fourth key")
	var renamed := good.duplicate(true)
	renamed[KR].erase("charter")
	renamed[KR]["stars"] = 3
	_reject_unchanged(live, renamed, "unknown third key instead of charter")
	var extra_without_charter := renamed.duplicate(true)
	extra_without_charter[KR]["marks"] = 3
	_reject_unchanged(live, extra_without_charter, "two unknown keys cannot replace charter")
	var not_dictionary := good.duplicate(true)
	not_dictionary[KR] = [1, 0, 3]
	_reject_unchanged(live, not_dictionary, "Keep Running is not a dictionary")
	var base_only := good.duplicate(true)
	base_only[KR].erase("charter")
	_reject_unchanged(live, base_only, "incoming charter zero cannot spend four marks at rank five")
	var too_early := good.duplicate(true)
	too_early[VaultGame.CONTRACTS_KEY]["done"] = 4
	_reject_unchanged(live, too_early, "incoming rank four cannot spend charter marks")
	var overspent := good.duplicate(true)
	overspent[PW]["broker"] = 2
	_reject_unchanged(live, overspent, "rank five charter three cannot spend five marks")
	var overlevel := good.duplicate(true)
	overlevel[PW]["expansion"] = 4
	overlevel[PW]["broker"] = 0
	_reject_unchanged(live, overlevel, "the allowance never permits a fourth track level")
	for charter: Variant in [1, 2, 3, 1.0, 2.0, 3.0]:
		var accepted := good.duplicate(true)
		accepted[KR]["charter"] = charter
		accepted[PW]["expansion"] = 1
		accepted[PW]["broker"] = int(charter)
		live.charter_marks = 0
		_assert_true(live._is_snapshot_shape_valid(accepted), "integral charter %s accepts the exact incoming allowance" % str(charter))
		_assert_true(live.apply_snapshot(accepted), "integral charter %s loads" % str(charter))
		_assert_equal(live.prime_marks_available(), 0, "all incoming marks were spent")
	_assert_equal(counter.attempts.size(), 0, "rejected and accepted LOADs remain read-only for records")
	_dispose(source)
	_dispose(live)


func _write_wrapper(path: String, version: int, snapshot: Dictionary) -> void:
	_remove_test_save(path)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": version, "game": snapshot}))
	file.close()


func _test_save_version() -> void:
	_assert_equal(SaveLoad.SAVE_VERSION, 4, "SAVE_VERSION is four")
	_assert_equal(SaveLoad.DEFAULT_PATH, "user://vault_wing_save_v2.json", "the v2 save name is unchanged")
	_assert_equal(SaveLoad.CHECKPOINT_PATH, "user://vault_wing_checkpoint_v2.json", "the v2 checkpoint name is unchanged")
	var game := _prime(5)
	var legacy := _round(game.create_snapshot())
	game.charter_marks = 3
	var current := _round(game.create_snapshot())
	_assert_true(game.save_game(false), "the charter save writes")
	var written: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(game.save_path))
	_assert_equal(written.version, 4.0, "the actual written wrapper is version four")
	_assert_variants_equal(written.game[KR], {"version": 1, "seconds": 0.0, "charter": 3}, "the wrapper includes the sparse charter")
	for version in [1, 2, 3, 4]:
		var expected := current if version == 4 else legacy
		_write_wrapper(game.save_path, version, expected)
		var read := game.save_load.load_snapshot(game.save_path)
		_assert_true(bool(read.get("ok", false)), "wrapper %d reads" % version)
		_assert_variants_equal(read.snapshot, expected, "wrapper %d returns the exact saved dictionary" % version)
		game.charter_marks = 3
		_assert_true(game.load_game(), "wrapper %d loads into the game" % version)
		_assert_equal(game.charter_marks, 3 if version == 4 else 0, "wrapper %d: saved charter or legacy zero" % version)
	_write_wrapper(game.save_path, 5, current)
	var bytes := FileAccess.get_file_as_string(game.save_path)
	var before := _round(game.create_snapshot())
	_assert_true(bool(game.save_load.load_snapshot(game.save_path).get("newer", false)), "version five is newer")
	_assert_false(game.load_game(), "the game refuses a newer wrapper")
	_assert_variants_equal(_round(game.create_snapshot()), before, "a newer wrapper leaves the wing untouched")
	_assert_equal(FileAccess.get_file_as_string(game.save_path), bytes, "a newer wrapper remains byte-identical")
	_dispose(game)


func _test_immediate_record() -> void:
	var game := _ranked(12)
	game._record_progress()
	var expected := _document(game)
	var key := WingRecords.key_for_seed(WING)
	_assert_equal(int(expected.wings[key].best_rank), 12, "fixture: prior best rank is twelve")
	var day := game.keep_running_day()
	var seconds := game.keep_running_seconds
	_store(game).reset_counts()
	_finish_current(game)
	_assert_equal([game.contracts_done, game.keep_running_day(), game.keep_running_seconds], [13, day, seconds], "contract completed without any day rollover")
	expected.wings[key]["best_rank"] = 13
	_assert_variants_equal(_document(game), expected, "the exact sidecar immediately raises only best_rank")
	_assert_equal(_store(game).written.size(), 1, "contract completion publishes exactly once")
	_assert_equal(game.status_message, RANK_13_STATUS + " · CHARTER STAR", "a successful first raise announces the star")
	_assert_equal(game.charter_marks, 0, "this newly earned star helps a later wing")
	game.contracts_done = 12
	_finish_current(game)
	_assert_equal(game.status_message, RANK_13_STATUS, "completing the same key at rank thirteen again announces no new star")
	_assert_equal(_store(game).charter_stars(), 1, "the replayed key still earns only one star")
	_dispose(game)


func _test_first_tick() -> void:
	var source := _ranked(13)
	var saved := _round(source.create_snapshot())
	_assert_true(source.save_game(false), "fixture: an existing rank-thirteen Keep Running save")
	var live := _spawn_game()
	live.set_process(false)
	var counter := _attach_records(live)
	_assert_true(counter.record(WING, true, 2, 8, 7, true, 12), "fixture: old sidecar has rank twelve")
	var before := _bytes(live)
	counter.reset_counts()
	_assert_true(live._is_snapshot_shape_valid(saved), "the old saved vault validates")
	_assert_true(live.apply_snapshot(saved), "apply_snapshot restores the old vault")
	_assert_equal([counter.attempts.size(), _bytes(live)], [0, before], "validation and apply_snapshot never publish the saved rank")
	_assert_true(live.load_game(source.save_path), "the real LOAD path restores the old vault")
	_assert_equal([counter.attempts.size(), _bytes(live)], [0, before], "LOAD waits for a live simulation tick")
	live._simulation_step(VaultGame.SIMULATION_TICK)
	_assert_equal([counter.written.size(), int(counter.get_record(WING).best_rank), counter.charter_stars()], [1, 13, 1], "first live tick recognizes rank thirteen without another contract")
	_assert_equal([live.contracts_done, live.contract_active, live.charter_marks], [13, false, 0], "recognition neither completes a contract nor changes the saved charter")
	var published := _bytes(live)
	for tick in 3:
		live._simulation_step(VaultGame.SIMULATION_TICK)
	_assert_equal([counter.written.size(), _bytes(live)], [1, published], "recognition runs once, not on every live tick")
	_assert_true(live.load_game(source.save_path), "a later LOAD arms a new first tick")
	live._simulation_step(VaultGame.SIMULATION_TICK)
	_assert_equal(counter.written.size(), 2, "each LOAD receives its one reconciliation")
	_assert_true(live.load_game(source.save_path), "fixture: arm recognition before NEW WING")
	live.new_game(false, WING, 7)
	counter.reset_counts()
	live.begin_shift()
	live._simulation_step(VaultGame.SIMULATION_TICK)
	_assert_equal(counter.attempts.size(), 0, "NEW WING clears pending Keep Running recognition")
	_dispose(source)
	_dispose(live)
	# Older saves can have fully paid Annex quotas with done=false. LOAD reconciles that payoff,
	# whose ordinary completion path records the badge, so it must also obey the read-only LOAD rule.
	var annex := _seeded_win()
	_assert_true(annex.start_keep_running(), "fixture: a seeded vault before its Annex payoff")
	var pending := _round(annex.create_snapshot())
	pending[VaultGame.ANNEX_KEY]["meals"] = VaultGame.ANNEX_MEALS
	pending[VaultGame.ANNEX_KEY]["salvage"] = VaultGame.ANNEX_SALVAGE
	pending[VaultGame.ANNEX_KEY]["done"] = false
	var before_annex := _bytes(annex)
	var expected_annex := _document(annex)
	var annex_counter := _store(annex)
	annex_counter.reset_counts()
	_assert_true(annex._is_snapshot_shape_valid(pending), "fully paid legacy Annex with done=false validates")
	_assert_true(annex.apply_snapshot(pending), "apply_snapshot reconciles the fully paid Annex")
	_assert_true(annex.annex_done and annex.annex_resident() != null, "apply_snapshot grants the pending Annex payoff")
	_assert_equal([annex_counter.attempts.size(), _bytes(annex)], [0, before_annex], "Annex reconciliation during apply_snapshot never publishes records")
	_assert_true(bool(annex.save_load.save_snapshot(pending, annex.save_path).get("ok", false)), "fixture: write the old pending-Annex save")
	_assert_true(annex.load_game(), "the real LOAD path also reconciles the pending Annex")
	_assert_true(annex.annex_done and annex.annex_resident() != null, "LOAD restores the Annex payoff")
	_assert_equal([annex_counter.attempts.size(), _bytes(annex)], [0, before_annex], "Annex reconciliation during LOAD also keeps every sidecar byte untouched")
	annex._simulation_step(VaultGame.SIMULATION_TICK)
	var annex_key := WingRecords.key_for_seed(WING)
	expected_annex.wings[annex_key]["best_day"] = 8
	expected_annex.wings[annex_key]["annex"] = true
	_assert_equal([annex_counter.attempts.size(), annex_counter.written.size()], [1, 1], "first live tick publishes the reconciled Annex once")
	_assert_variants_equal(_document(annex), expected_annex, "first live tick publishes exactly the Annex badge and current day")
	_dispose(annex)


func _test_failed_record() -> void:
	var game := _ranked(12)
	game._record_progress()
	var before := _bytes(game)
	for step: String in ["open", "write", "rotate", "promote"]:
		game.contracts_done = 12
		_store(game).fail_step = step
		_finish_current(game)
		_assert_equal(game.contracts_done, 13, "%s: gameplay still reaches rank thirteen" % step)
		_assert_equal(game.status_message, RANK_13_STATUS, "%s: a failed write never announces CHARTER STAR" % step)
		_assert_equal(_bytes(game), before, "%s: the previous sidecar stays byte-identical" % step)
		_assert_equal(int(_store(game).get_record(WING).best_rank), 12, "%s: rank thirteen was not published" % step)
	_store(game).fail_step = ""
	var newer := {"version": WingRecords.VERSION + 1, "wings": {"future": "keep this untouched"}}
	var file := FileAccess.open(game.records_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(newer))
	file.close()
	before = _bytes(game)
	_assert_equal(int(_store(game).read().status), WingRecords.Status.UNSUPPORTED, "fixture: a future sidecar")
	game.contracts_done = 12
	_finish_current(game)
	_assert_equal(game.status_message, RANK_13_STATUS, "UNSUPPORTED refuses the star announcement")
	_assert_equal(_bytes(game), before, "UNSUPPORTED is never overwritten")
	_dispose(game)


func _away_ready() -> VaultGame:
	var game := _ranked(12, 2)
	game.keep_running_seconds = DayCycle.SECONDS_PER_DAY - 0.05
	game._record_progress()
	_signable_now(game)
	_assert_true(game.sign_contract(), "fixture: sign contract thirteen before departure")
	game.contract_elapsed = VaultGame.contract_duration(13) - 0.05
	_calm(game)
	_store(game).reset_counts()
	return game


func _test_away() -> void:
	var game := _away_ready()
	var old := _bytes(game)
	var expected := _document(game)
	_assert_true(game.start_away_catchup(4), "fixture: replay begins")
	game._run_away_tick()
	_assert_true(game.away_active(), "fixture: replay is still unsettled after the rank gain")
	_assert_equal([game.contracts_done, game.keep_running_day()], [13, 9], "contract completion and day rollover both ran inside replay")
	_assert_equal([_store(game).attempts.size(), _bytes(game)], [0, old], "neither replay path publishes before settlement")
	while game.away_active():
		game._run_away_tick()
	_assert_false(bool(game._away_report.rolled_back), "successful replay settles")
	_assert_variants_equal(game._away_report.contracts, [13], "the successful report retains the completed contract")
	var key := WingRecords.key_for_seed(WING)
	expected.wings[key]["best_day"] = 9
	expected.wings[key]["best_rank"] = 13
	_assert_variants_equal(_document(game), expected, "settlement publishes the exact day and rank together")
	_assert_equal([_store(game).attempts.size(), _store(game).written.size()], [1, 1], "successful settlement publishes exactly once")
	_assert_equal(game.charter_marks, 2, "a star earned away cannot change this wing's charter")
	_dispose(game)
	var doomed := _away_ready()
	var before := _round(doomed.create_snapshot())
	var untouched := _bytes(doomed)
	var stars_before := _store(doomed).charter_stars()
	_assert_true(doomed.start_away_catchup(4), "fixture: doomed replay begins")
	doomed._run_away_tick()
	_assert_equal([doomed.contracts_done, doomed.keep_running_day()], [13, 9], "fixture: the doomed replay first gained rank thirteen")
	_assert_equal([_store(doomed).attempts.size(), _bytes(doomed)], [0, untouched], "the provisional rank and day remain unpublished")
	for resident: VaultResident in doomed.residents:
		resident.alive = false
	doomed._finish_loss()
	_assert_true(doomed.ended and doomed.outcome == "loss", "fixture: final resident loss reaches the terminal finish path during replay")
	_assert_equal(int(_store(doomed).get_record(WING).best_rank), 12, "the terminal finish path never publishes the provisional rank")
	doomed._run_away_tick()
	_assert_false(doomed.away_active(), "a terminal replay settles immediately")
	_assert_true(bool(doomed._away_report.rolled_back), "a death causes terminal rollback")
	_assert_variants_equal(doomed._away_report.contracts, [], "rollback clears the completed-contract report")
	_assert_variants_equal(_round(doomed.create_snapshot()), before, "rollback restores the complete incoming wing, including rank and charter")
	_assert_equal([int(_store(doomed).get_record(WING).best_rank), _store(doomed).charter_stars()], [12, stars_before], "rollback publishes no rank and no star")
	_assert_equal([doomed.contracts_done, doomed.charter_marks, int(_store(doomed).get_record(WING).best_rank)], [12, 2, 12], "the rolled-back rank cannot mint a star")
	_dispose(doomed)
