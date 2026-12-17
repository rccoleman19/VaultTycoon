extends "res://tests/test_actionable_next.gd"

# Inherit the private save/records/best/prefs paths, real Annex payoff and live HUD checks.
const CREW_GOAL := "STEADY CREW · %d/4 crew\nMood 70+ · +15 salvage"
const CREW_NEXT := "Next: YOU open a Deep Wing · THEY bring crew to 4"
const MOOD_NEXT := "Next: YOU lift crew mood to 70+ · +15 salvage"
const STATUS_KEYS := [
	"next_id", "title", "goal_text", "progress_text", "reward", "claimed_count", "total_fixed",
	"anniversaries", "last_claim_text", "next_text", "anniversary_day",
]


func _run() -> void:
	_folder = "user://steady_crew_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(_folder)
	_run_case("legacy calls and crew counts outside the recovery range", _test_legacy)
	_run_case("remaining recruits change guidance without changing claims", _test_headroom)
	_run_case("surplus recruits keep steady next", _test_surplus)
	await _frame_case("deaths, Eko, resume and actionable recovery on the live rail", _test_recovery)
	_run_case("losing the final resident clears the cached goal", _test_last_death)
	_run_case("the last recruit counts once, including an already present recruit", _test_last_recruit)
	_run_case("five fixed claims still show and earn anniversaries", _test_five_claims)
	_run_case("WELL FED tracks effective reserve changes without writes", _test_reserve)
	for file: String in DirAccess.get_files_at(_folder):
		DirAccess.remove_absolute(_folder.path_join(file))
	DirAccess.remove_absolute(_folder)
	if _failure_count == 0:
		print("STEADY CREW HONESTY TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("STEADY CREW HONESTY TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _test_legacy() -> void:
	var claimed := []
	for id: String in MILESTONES.IDS:
		_assert_equal(MILESTONES.next_id(claimed), id, "one-argument ordering through %s" % id)
		claimed.append(id)
	_assert_equal(MILESTONES.next_id(claimed), "anniversary", "one-argument completion")
	claimed = ["comforts", "fed"]
	_assert_equal(MILESTONES.next_id(claimed, {"alive": 2}), "steady", "unknown headroom cannot rule out recovery")
	for alive: int in [0, 4, 5]:
		var moods := []
		moods.resize(alive)
		moods.fill(70.0)
		var snapshot := {"alive": alive, "moods": moods, "recruits_left": 0, "claimed": claimed}
		_assert_equal(MILESTONES.next_id(claimed, snapshot), "steady", "keep steady for %d alive" % alive)
		_assert_equal(MILESTONES.goal_text("steady", snapshot), "STEADY CREW · mood 70+ · %d/%d · +15 salvage" % [alive, alive], "original ready count")
		_assert_equal(MILESTONES.next_text("steady", snapshot, 0), MOOD_NEXT, "original mood advice")
		_assert_equal(MILESTONES.evaluate(snapshot), "steady" if alive >= 4 else "", "four living crew required")


func _test_headroom() -> void:
	for alive in range(1, 4):
		var claimed := ["comforts", "fed"]
		var moods := []
		moods.resize(alive)
		moods.fill(100.0)
		var snapshot := {"claimed": claimed, "alive": alive, "moods": moods, "recruits_left": 4 - alive}
		_assert_equal(MILESTONES.next_id(claimed, snapshot), "steady", "%d can reach four" % alive)
		_assert_equal(MILESTONES.goal_text("steady", snapshot), CREW_GOAL % alive, "show the required headcount")
		_assert_equal(MILESTONES.next_text("steady", snapshot, 0), CREW_NEXT, "recruit before mood")
		_assert_equal(MILESTONES.evaluate(snapshot), "", "future recruits cannot earn steady")
		snapshot.recruits_left -= 1
		_assert_equal(MILESTONES.next_id([], snapshot), "comforts", "earlier goals retain order")
		_assert_equal(MILESTONES.next_id(["comforts"], snapshot), "fed", "feast remains visible")
		for id: String in ["day20", "day30", "day45", "anniversary"]:
			var day := MILESTONES.nominal_day(id)
			snapshot.day = day - 1
			_assert_equal(MILESTONES.next_id(claimed), "steady", "without headroom information steady still leads")
			_assert_equal(MILESTONES.next_id(claimed, snapshot), id, "%d living and %d recruits skip to %s" % [alive, snapshot.recruits_left, id])
			_assert_equal(MILESTONES.evaluate(snapshot), "", "no early claim for %s" % id)
			snapshot.day = day
			_assert_equal(MILESTONES.evaluate(snapshot), id, "claim %s on schedule" % id)
			claimed.append(id)


func _test_surplus() -> void:
	for snapshot: Dictionary in [{"alive": 3, "recruits_left": 2}, {"alive": 1, "recruits_left": 5}]:
		var id := MILESTONES.next_id(["comforts", "fed"], snapshot)
		_assert_equal(id, "steady", "surplus recruits allow recovery from %d alive" % snapshot.alive)
		_assert_equal(MILESTONES.goal_text(id, snapshot), CREW_GOAL % snapshot.alive, "show the required headcount")
		_assert_equal(MILESTONES.next_text(id, snapshot, 0), CREW_NEXT, "recruit before mood")


func _require_game(game: VaultGame) -> bool:
	_assert_true(is_instance_valid(game), "fixture returned a live game")
	return is_instance_valid(game)


func _recruits_left(game: VaultGame) -> int:
	var snapshot := game._milestone_snapshot()
	_assert_true(snapshot.has("recruits_left"), "milestone snapshot includes recruits_left")
	return snapshot.get("recruits_left", -1)


func _steady_game() -> VaultGame:
	var game := _active()
	if not _require_game(game):
		return null
	_add_comforts(game)
	_rollover(game)
	_rollover(game)
	_assert_equal(game.milestone_claimed_ids, ["comforts", "fed"], "two real claims")
	var status := game.milestone_status()
	_assert_true(status.size() == STATUS_KEYS.size() and status.has_all(STATUS_KEYS), "recruits_left stays private")
	_assert_equal(status.next_id, "steady", "steady is next after the feast")
	return game


func _lose_resident(game: VaultGame, resident: VaultResident) -> void:
	var orders := game.player_orders
	var before := game.milestone_status()
	var day := game.keep_running_day()
	resident.kill()
	var after := game.milestone_status()
	_assert_equal(game.outcome, "death", "real death opens recap for %s" % resident.resident_name)
	_assert_false(orders.milestones_card.visible, "recap hides the card")
	_assert_true(game.milestones_active(), "the Annex stays open after a death")
	_assert_false(is_same(before, after), "death replaces status before resume")
	_assert_equal(after.goal_text, MILESTONES.goal_text(after.next_id, game._milestone_snapshot()), "death snapshot counts only survivors")
	_assert_true(game.resume_after_death(), "continue without %s" % resident.resident_name)
	_assert_false(is_same(after, game.milestone_status()), "resume refreshes even equal text")
	orders.refresh()
	_assert_true(is_same(orders._milestones_status, game.milestone_status()), "HUD consumes the new dictionary")
	_assert_true(orders.milestones_card.is_visible_in_tree(), "card returns immediately")
	_assert_equal(orders.milestones_goal_label.text, after.goal_text, "resume shows the post-death goal")
	_assert_equal(game.keep_running_day(), day, "no day rollover")


func _finish_stage(game: VaultGame) -> void:
	var stage := game.deep_wing_stage
	_assert_true(game.begin_deep_wing(), "begin a real stage")
	game.deep_wing_meals = game.deep_wing_meals_quota()
	game.deep_wing_salvage = game.deep_wing_salvage_quota()
	_assert_equal(_recruits_left(game), game.deep_wing_stages() - stage, "funded stage counts until payoff")
	game._reconcile_deep_wing()
	_assert_equal(game.deep_wing_stage, stage + 1, "recruit reconciled")
	game.player_orders.refresh()


func _test_recovery() -> void:
	var game := _steady_game()
	if not _require_game(game):
		return
	var orders := game.player_orders
	var files := _files(game)
	_lose_resident(game, game.residents[0])
	_assert_equal(orders.milestones_goal_label.text, "STEADY CREW · mood 70+ · 4/4 · +15 salvage", "four survivors retain mood progress")
	_assert_equal(orders.keep_running_default_step().text, MOOD_NEXT, "four survivors keep the mood prompt")
	var eko := game.annex_resident()
	_lose_resident(game, eko)
	_assert_true(game.annex_resident() == eko and not eko.alive, "Eko still identifies the Annex")
	_lose_resident(game, game.residents[1])
	_lose_resident(game, game.residents[2])
	for alive in range(1, 4):
		if alive > 1:
			_finish_stage(game)
		await _layout()
		var label := orders.milestones_goal_label
		_assert_equal([game.get_alive_count(), _recruits_left(game)], [alive, 4 - alive], "exactly recoverable")
		_assert_equal(label.text, CREW_GOAL % alive, "live goal for %d crew" % alive)
		_assert_label_fits(label, 2, "crew %d/4" % alive)
		_assert_equal(label.get_line_count(), 2, "two lines")
		_assert_true(label.size.x <= 284.0 and orders.milestones_card.get_global_rect().encloses(label.get_global_rect()), "fits inside the rail")
		_assert_true(root.get_visible_rect().encloses(label.get_global_rect()), "goal remains on screen")
	game.food_system.salvage = COST
	await _show(game, FIRST, "reclaim")
	game.food_system.salvage = COST - 1
	await _show(game, PlayerOrders.DEEP_WING_TEXT.next)
	_assert_true(game.begin_deep_wing(), "low salvage still allows a new stage")
	await _show(game, PlayerOrders.DEEP_WING_TEXT.funding_next)
	# Exercise the defensive fallback with a cached recovery goal and neither stage action.
	game.deep_wing_active = false
	game.deep_wing_stage = game.deep_wing_stages()
	_assert_equal(game.milestone_status().next_text, CREW_NEXT, "cached fallback names the missing crew")
	await _show(game, CREW_NEXT)
	_assert_equal(_files(game), files, "deaths, resumes, recruits and HUD refreshes leave private files untouched")
	_dispose(game)


func _last_stage_game() -> VaultGame:
	var game := _steady_game()
	if not _require_game(game):
		return null
	game.deep_wing_stage = game.deep_wing_stages() - 1
	for index in 3:
		_lose_resident(game, game.residents[index])
	_assert_equal([game.get_alive_count(), _recruits_left(game)], [2, 1], "one recruit cannot restore four")
	_assert_equal(game.milestone_status().next_id, "day20", "skip immediately after death")
	_assert_true(game.player_orders.milestones_goal_label.text.begins_with("DAY 20 ·"), "Day 20 on the card")
	return game


func _test_last_death() -> void:
	var game := _last_stage_game()
	if not _require_game(game):
		return
	_lose_resident(game, game.residents[3])
	_assert_false(game._milestone_status.is_empty(), "last survivor still has a goal")
	game.annex_resident().kill()
	_assert_equal(game.outcome, "loss", "last death ends the run")
	_assert_true(game._milestone_status.is_empty(), "loss clears the underlying cache")
	_assert_false(game.player_orders.milestones_card.visible, "loss keeps the card hidden")
	_dispose(game)


func _test_last_recruit() -> void:
	var game := _last_stage_game()
	if not _require_game(game):
		return
	var files := _files(game)
	_finish_stage(game)
	_assert_equal([game.get_alive_count(), _recruits_left(game)], [3, 0], "last recruit used once")
	_assert_equal(game.milestone_status().next_id, "day20", "spawn refresh cannot count a future fourth resident")
	_assert_true(game.player_orders.milestones_goal_label.text.begins_with("DAY 20 ·"), "card still skips steady")
	# Replay the stage with its resident already present, so _spawn_crew_kit cannot refresh it.
	game.deep_wing_stage -= 1
	game._refresh_milestone_status()
	game.player_orders.refresh()
	_assert_equal(game.milestone_status().next_id, "steady", "pre-reconciliation status sees 3+1")
	_finish_stage(game)
	_assert_equal(game.get_alive_count(), 3, "no duplicate resident")
	_assert_equal(game.milestone_status().next_id, "day20", "existing recruit also consumes the stage")
	_assert_true(game.player_orders.milestones_goal_label.text.begins_with("DAY 20 ·"), "card advances immediately")
	_assert_equal(_files(game), files, "neither reconciliation writes files")
	_dispose(game)


func _test_five_claims() -> void:
	var game := _last_stage_game()
	if not _require_game(game):
		return
	var orders := game.player_orders
	for day: int in [20, 30, 45, 52, 59, 60]:
		var salvage := game.food_system.salvage
		_roll_to_day(game, day)
		if day == 60:
			_assert_equal(game.food_system.salvage - salvage, 25, "one anniversary reward")
		if day < 45:
			continue
		var days_left := 15 if day == 60 else 60 - day
		_assert_equal(game.milestone_status().next_id, "anniversary", "anniversary follows the dated claims")
		_assert_equal(orders.milestones_header.text, "MILESTONES · 5/6 · ANNIV in %dd" % days_left, "live countdown on day %d" % day)
		_assert_approximately(orders.milestones_progress.value, 1.0 - days_left / 15.0, 0.001, "live anniversary bar on day %d" % day)
		_assert_equal(game.milestone_anniversaries, 1 if day == 60 else 0, "first anniversary only on Day 60")
	_assert_equal(game.milestone_claimed_ids, ["comforts", "fed", "day20", "day30", "day45"], "skipping steady grants no fixed claim")
	_assert_equal(game.milestone_last_claim_text, "MILESTONE · ANNIVERSARY · DAY 60 · +25 salvage", "anniversary paid")
	_dispose(game)


func _test_reserve() -> void:
	var game := _active()
	if not _require_game(game):
		return
	_add_comforts(game)
	_rollover(game)
	var before := game.milestone_status()
	_assert_equal(before.next_id, "fed", "WELL FED is next")
	var files := _files(game)
	var newest := 0
	for path: String in [game.save_path, game.checkpoint_path, game.records_path, game.best_path, game.audio_prefs_path]:
		_assert_true(files.has(path), "private fixture exists at %s" % path)
		newest = maxi(newest, FileAccess.get_modified_time(path))
	# Detect identical rewrites even with whole-second modification times.
	OS.delay_msec(clampi(ceili((newest + 1 - Time.get_unix_time_from_system()) * 1000) + 20, 0, 1100))
	game.set_annex_reserve(16)
	var after := game.milestone_status()
	_assert_false(is_same(before, after), "changed reserve replaces the dictionary")
	_assert_true(after.next_text != before.next_text, "feast threshold changed")
	_assert_equal(after.next_text, "Next: YOU keep %d+ meals · THEY share a feast" % game.feast_threshold(), "new threshold is cached immediately")
	game.player_orders.refresh()
	_assert_equal(game.player_orders.objective_label.text, after.next_text, "live feast guidance")
	for value: int in [16, 17]:
		game.set_annex_reserve(value)
		_assert_true(is_same(after, game.milestone_status()), "unchanged effective reserve keeps the dictionary")
	_assert_equal(_files(game), files, "status refreshes leave all bytes and modification times unchanged")
	_dispose(game)
