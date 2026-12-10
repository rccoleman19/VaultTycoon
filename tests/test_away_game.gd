extends "res://tests/test_runner.gd"

const VaultAway := preload("res://scripts/vault_away.gd")
const Milestones := preload("res://scripts/vault_milestones.gd")
const CLOCK_NOW := 2000000

var _fixture: Dictionary = {}
var _unfinished_fixture: Dictionary = {}
var _blueprint_cell := Vector2i.ZERO
var _game_index := 0


# Count actual writes without changing the game's save entry points.
class CountingSaveLoad extends SaveLoad:
	var writes: Array[String] = []

	func save_snapshot(snapshot: Dictionary, path := DEFAULT_PATH) -> Dictionary:
		writes.append(path)
		return super.save_snapshot(snapshot, path)


func _run() -> void:
	_build_fixture()
	_run_case("333 ticks match plain, sync and slices of 1, 7 and 400", _test_equivalence_333)
	_run_case("2000 ticks match every runner and finish the queued blueprint", _test_equivalence_2000)
	_run_case("4800 ticks preserve live milestones, feasts and exactly two final writes", _test_full_cap)
	_run_case("the unfinished Annex receives exactly ten trickle salvage over 2000 ticks", _test_trickle)
	_run_case("the Cook's automatic food orders keep advancing inside replay", _test_cook_equivalence)
	_run_case("food, mood, health and oxygen trouble stop before tick zero", _test_initial_danger)
	_run_case("missing food production stops at the first unsafe tick before anyone dies", _test_food_stop)
	_run_case("a missing Rec Console stops a mood-25 crew before distress", _test_mood_stop)
	_run_case("the disabled guard safety net restores the vault and the normal paused HUD", _test_rollback)
	_run_case("active replay locks commands and hotkeys and skips normal frame stepping", _test_input_lock)
	_run_case("zero credit has no signals, writes or visible effect", _test_zero_credit)
	print("")
	if _failure_count == 0:
		print("AWAY GAME TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("AWAY GAME TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _fresh() -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	game.set_away_clock(func() -> int: return CLOCK_NOW)
	PrivateSave.apply(game)
	root.add_child(game)
	game.set_process(false)
	_game_index += 1
	game.save_path = "user://away_game_%d.json" % _game_index
	game.checkpoint_path = "user://away_game_checkpoint_%d.json" % _game_index
	return game


func _clean(game: VaultGame) -> void:
	_remove_test_save(game.save_path)
	_remove_test_save(game.checkpoint_path)
	_dispose(game)


func _calm(game: VaultGame, mood := 100.0) -> void:
	for resident: VaultResident in game.residents:
		resident.needs.food = 100.0
		resident.needs.rest = 100.0
		resident.needs.mood = mood
		resident.needs.health = 100.0


func _add_fixture(game: VaultGame, kind: int) -> void:
	_add_completed_building(game, kind, game._annex_free_cells(1)[0])


func _build_fixture() -> void:
	var game := _fresh()
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	game.step_simulation(1.0)
	_assert_true(game.start_keep_running(), "fixture starts a genuinely won vault")
	for index in 4:
		_add_fixture(game, VaultBuilding.Kind.BED)
	for index in 3:
		_add_fixture(game, VaultBuilding.Kind.GENERATOR)
	for kind: int in [VaultBuilding.Kind.AIR_RECYCLER, VaultBuilding.Kind.RECREATION_CONSOLE, VaultBuilding.Kind.MEDICAL_BED, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add_fixture(game, kind)
	_calm(game)
	game.power_grid.recalculate(game.buildings)
	game.oxygen_system.refresh_rates(game.residents, game.buildings, false)
	game.job_system.rebuild_from_state()
	_unfinished_fixture = game.create_snapshot()
	# Complete the real payoff from quotas one delivery short, as the Annex suites do.
	game.annex_meals = VaultGame.ANNEX_MEALS - 1
	game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1
	game.food_system.meals = 600
	game.food_system.raw_food = 100
	game.food_system.salvage = 100
	game._advance_annex(6.0)
	_assert_true(game.annex_done and game.annex_resident() != null, "fixture includes the real Annex resident")
	_calm(game)
	game.keep_running_seconds = float(70 - 8) * DayCycle.SECONDS_PER_DAY + 0.25
	game.power_grid.recalculate(game.buildings)
	game.oxygen_system.refresh_rates(game.residents, game.buildings, false)
	game.job_system.rebuild_from_state()
	_blueprint_cell = game._annex_free_cells(1)[0]
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, _blueprint_cell), "fixture queues a build through the player command")
	_assert_true(game.milestones_active(), "fixture has live milestones")
	_fixture = game.create_snapshot()
	_clean(game)


func _from_fixture() -> VaultGame:
	var game := _fresh()
	_assert_true(game.apply_snapshot(_fixture.duplicate(true)), "the common KR snapshot restores")
	game.user_paused = true
	game.player_orders.hide_outcome()
	game.player_orders.show_briefing(false)
	return game


func _without_stamp(game: VaultGame) -> Dictionary:
	var snapshot := game.create_snapshot()
	snapshot.erase("away")
	return snapshot


func _assert_same(expected: Dictionary, game: VaultGame, context: String) -> void:
	var actual := _without_stamp(game)
	_assert_variants_equal(expected, actual, context)
	_assert_true(expected == actual, context + ": all snapshot values are identical")


func _claim_events(game: VaultGame) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	game.milestone_claimed.connect(func(id: String, reward: int) -> void:
		events.append({"id": id, "title": Milestones.title_for(id), "reward": reward})
	)
	return events


func _finished_events(game: VaultGame) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	game.away_finished.connect(func(report: Dictionary) -> void: events.append(report))
	return events


func _progress_events(game: VaultGame) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	game.away_progress.connect(func(done: int, total: int, day: int) -> void:
		events.append({"done": done, "total": total, "day": day})
	)
	return events


func _count_writes(game: VaultGame) -> CountingSaveLoad:
	var old := game.save_load
	var counter := CountingSaveLoad.new()
	game.add_child(counter)
	game.save_load = counter
	old.free()
	return counter


func _check_report(game: VaultGame, report: Dictionary, before: Dictionary, ticks: int) -> void:
	var keys: Array = report.keys()
	keys.sort()
	var required: Array = VaultAway.empty_report().keys()
	required.sort()
	_assert_equal(keys, required, "report carries the entire specified dictionary")
	_assert_equal(report.credited_ticks, ticks, "report preserves the integer credit")
	_assert_equal(report.ran_ticks, ticks, "healthy crew runs every credited tick")
	_assert_equal(report.day_from, 70, "report begins on the saved HUD day")
	_assert_equal(report.day_to, game.keep_running_day(), "report ends on the live HUD day")
	_assert_equal(report.meals_delta, game.food_system.meals - int(before.food.meals), "meal delta is the live store change")
	_assert_equal(report.salvage_delta, game.food_system.salvage - int(before.food.salvage), "salvage delta is the live store change")
	_assert_equal(report.stop, "", "healthy crew has no danger stop")
	_assert_false(report.rolled_back, "healthy crew never rolls back")
	_assert_equal(report.capped, ticks == VaultAway.CAP_TICKS, "cap flag follows the credited cap")
	var lowest := 101.0
	var lowest_name := ""
	var steady := true
	for resident: VaultResident in game.residents:
		if not resident.alive:
			continue
		if resident.needs.mood < lowest:
			lowest = resident.needs.mood
			lowest_name = resident.resident_name
		steady = steady and resident.needs.mood >= 70.0
	_assert_equal(report.lowest_mood, floori(lowest), "report names the living crew's lowest mood")
	_assert_equal(report.lowest_name, lowest_name, "report names the resident with that mood")
	_assert_equal(report.all_steady, steady, "steady describes every living resident")
	var reward_sum := 0
	for claim: Dictionary in report.claims:
		reward_sum += int(claim.reward)
	_assert_equal(report.claimed_salvage, reward_sum, "claimed salvage is only the milestone reward sum")
	_assert_true(game.user_paused and game.is_simulation_paused(), "finished catch-up remains paused")
	_assert_equal(game.milestone_banner_left, 0.0, "milestone banner cannot linger after catch-up")
	_assert_equal(game.annex_welcome_left, 0.0, "Annex welcome cannot linger after catch-up")
	_assert_true(game.status_message.begins_with("WELCOME BACK"), "paused HUD has the short welcome status")


func _equivalence(ticks: int, budgets: Array[int]) -> void:
	var plain := _from_fixture()
	var live_claims := _claim_events(plain)
	plain.step_simulation(float(ticks) * VaultGame.SIMULATION_TICK)
	var expected := _without_stamp(plain)
	_assert_equal(plain.get_alive_count(), 5, "plain reference retains all five residents")
	if ticks >= 2000:
		_assert_true(plain.get_building_at(_blueprint_cell).complete, "the live jobs finish the queued blueprint")
	_clean(plain)
	var sync := _from_fixture()
	var sync_claims := _claim_events(sync)
	var before := sync.create_snapshot()
	var report := sync.run_away_catchup(ticks)
	_assert_same(expected, sync, "%d sync ticks equal plain steps" % ticks)
	_check_report(sync, report, before, ticks)
	_assert_equal(report.claims, sync_claims, "sync report collects exactly the emitted claims")
	_assert_equal(sync_claims, live_claims, "sync milestones equal live rollover claims")
	_clean(sync)
	for budget: int in budgets:
		var sliced := _from_fixture()
		var finished := _finished_events(sliced)
		var progress := _progress_events(sliced)
		sliced.away_ticks_per_frame = budget
		sliced.start_away_catchup(ticks)
		var frames := 0
		while sliced.away_active() and frames <= ticks:
			sliced._advance_away_slice()
			frames += 1
		_assert_false(sliced.away_active(), "fixed budget finishes without stalling")
		_assert_equal(frames, ceili(float(ticks) / float(budget)), "slice budget processes exactly the requested ticks")
		_assert_same(expected, sliced, "%d ticks in slices of %d equal plain steps" % [ticks, budget])
		_assert_equal(finished.size(), 1, "the sliced runner emits one final report")
		if finished.size() == 1:
			_assert_equal(finished[0], report, "sliced and sync reports agree")
		_assert_equal(progress[0], {"done": 0, "total": ticks, "day": 70}, "progress begins before tick zero")
		_assert_equal(progress[-1], {"done": ticks, "total": ticks, "day": sliced.keep_running_day()}, "progress ends at the exact credit")
		for day in range(70, sliced.keep_running_day() + 1):
			_assert_true(progress.any(func(event: Dictionary) -> bool: return int(event.day) == day), "progress includes HUD Day %d" % day)
		_clean(sliced)


func _test_equivalence_333() -> void:
	_equivalence(333, [1, 7, 400])


func _test_equivalence_2000() -> void:
	_equivalence(2000, [1, 7, 400])


func _test_full_cap() -> void:
	# One full-cap sliced budget keeps the solo suite below a minute.
	var plain := _from_fixture()
	var live_claims := _claim_events(plain)
	var claim_days: Array[int] = []
	plain.milestone_claimed.connect(func(_id: String, _reward: int) -> void: claim_days.append(plain.keep_running_day()))
	plain.step_simulation(float(VaultAway.CAP_TICKS) * VaultGame.SIMULATION_TICK)
	var expected := _without_stamp(plain)
	var expected_salvage := plain.food_system.salvage
	_assert_true(plain.get_building_at(_blueprint_cell).complete, "full-cap jobs finish the queued blueprint")
	_assert_equal(plain.keep_running_day(), 82, "full cap spans twelve rollovers")
	var ids: Array[String] = []
	for claim: Dictionary in live_claims:
		ids.append(str(claim.id))
	_assert_equal(ids, ["comforts", "fed", "steady", "day20", "day30", "day45", "anniversary", "anniversary"], "old vault claims its backlog in table order")
	for index in range(1, claim_days.size()):
		_assert_true(claim_days[index] > claim_days[index - 1], "there is at most one claim per rollover")
	_clean(plain)
	var sync := _from_fixture()
	var sync_claims := _claim_events(sync)
	var before := sync.create_snapshot()
	var report := sync.run_away_catchup(VaultAway.CAP_TICKS)
	_assert_same(expected, sync, "full-cap synchronous replay equals live stepping")
	_check_report(sync, report, before, VaultAway.CAP_TICKS)
	_assert_equal(report.claims, live_claims, "report retains the live milestone order and titles")
	_assert_equal(report.claims, sync_claims, "report equals the existing milestone signal emissions")
	_assert_equal(report.feasts, 12, "the stocked vault shares all twelve real rollover feasts")
	_assert_equal(report.claimed_salvage, 175, "milestone caches sum independently of construction spend")
	_assert_equal(report.salvage_delta, expected_salvage - int(before.food.salvage), "net salvage equals the live game's salvage change")
	var reward_sum := 0
	for claim: Dictionary in report.claims:
		reward_sum += int(claim.reward)
	_assert_equal(report.claimed_salvage, reward_sum, "milestone salvage is reported apart from trickle and haul salvage")
	_assert_true(report.salvage_delta != report.claimed_salvage, "the net change is not just the milestone caches")
	_clean(sync)
	var sliced := _from_fixture()
	var counter := _count_writes(sliced)
	var finished := _finished_events(sliced)
	var progress := _progress_events(sliced)
	sliced.away_ticks_per_frame = 400
	sliced.start_away_catchup(VaultAway.CAP_TICKS, VaultAway.TIER2_END)
	sliced.save_game(false)
	sliced._save_day_checkpoint()
	sliced._on_day_started(sliced.keep_running_day())
	_assert_equal(counter.writes, [], "all save entry points suppress writes during the replay")
	for frame in 12:
		_assert_true(sliced.away_active(), "the next full-day slice is active")
		sliced._advance_away_slice()
		if frame < 11:
			_assert_equal(counter.writes, [], "rollover %d writes nothing during catch-up" % (frame + 1))
			_assert_false(FileAccess.file_exists(sliced.save_path), "no intermediate primary file exists")
			_assert_false(FileAccess.file_exists(sliced.checkpoint_path), "no intermediate checkpoint exists")
	_assert_false(sliced.away_active(), "twelve slices finish the full credit")
	_assert_equal(counter.writes.count(sliced.save_path), 1, "exactly one final primary save is written")
	_assert_equal(counter.writes.count(sliced.checkpoint_path), 1, "exactly one final checkpoint is written")
	_assert_equal(counter.writes.size(), 2, "there are no hidden additional writes")
	_assert_same(expected, sliced, "full-cap slices equal plain and synchronous stepping")
	_assert_equal(finished.size(), 1, "full-cap replay finishes once")
	if finished.size() == 1:
		var sliced_report := finished[0].duplicate(true)
		_assert_equal(sliced_report.away_seconds, VaultAway.TIER2_END, "the report retains the hook's absence")
		sliced_report.away_seconds = 0
		_assert_equal(sliced_report, report, "slicing changes only the supplied absence field")
	for day in range(70, 83):
		_assert_true(progress.any(func(event: Dictionary) -> bool: return int(event.day) == day), "full-cap progress includes Day %d" % day)
	for path: String in [sliced.save_path, sliced.checkpoint_path]:
		var saved := sliced.save_load.load_snapshot(path)
		_assert_true(bool(saved.ok), "the final save is readable")
		_assert_equal(int(saved.snapshot.away.saved_at), CLOCK_NOW, "the final save stamps the injected clock")
		var saved_world: Dictionary = saved.snapshot
		saved_world.erase("away")
		_assert_variants_equal(expected, saved_world, "the final save contains the complete replay")
	sliced.acknowledge_away(false)
	_assert_true(sliced.user_paused, "STAY PAUSED preserves the paused state")
	sliced.acknowledge_away(true)
	_assert_false(sliced.user_paused, "RESUME VAULT returns control to the live simulation")
	_clean(sliced)


func _test_trickle() -> void:
	var game := _fresh()
	_assert_true(game.apply_snapshot(_unfinished_fixture), "a healthy four-crew vault loads before Annex completion")
	game.food_system.meals = VaultGame.ANNEX_RESERVE_MAX
	game.food_system.raw_food = 100
	game.food_system.salvage = 0
	# Keep meals below the Annex reserve and let its ten salvage deliveries accumulate.
	game.set_annex_reserve(VaultGame.ANNEX_RESERVE_MAX)
	# Hauled rubble also lands as salvage; switch hauling off so the Annex trickle is the only source.
	for resident: VaultResident in game.residents:
		_assert_true(game.set_work_priority(resident.resident_id, "haul", 0), "hauling switches off for the trickle count")
	var before := game.food_system.salvage + game.annex_salvage
	var report := game.run_away_catchup(2000)
	_assert_equal(report.ran_ticks, 2000, "unfinished Annex remains eligible for the complete replay")
	_assert_false(game.annex_done, "ten trickles cannot finish the unpaid Annex")
	_assert_equal(game.food_system.salvage + game.annex_salvage - before, 10, "200 simulation seconds produce exactly ten +1 trickles")
	_assert_equal(report.claimed_salvage, 0, "unfinished Annex receives no milestone caches")
	_assert_equal(report.salvage_delta + game.annex_salvage, 10, "report net stores and paid quota account for every trickle")
	_clean(game)


func _test_initial_danger() -> void:
	for reason: String in ["food", "mood", "health", "oxygen"]:
		var game := _from_fixture()
		var resident: VaultResident = game.residents[0]
		var value := 0
		match reason:
			"food":
				resident.needs.food = 14.0
				value = 14
			"mood":
				resident.needs.mood = 19.0
				value = 19
			"health":
				resident.needs.health = 59.0
				value = 59
			"oxygen":
				game.oxygen_system.oxygen = OxygenSystem.LOW_OXYGEN_THRESHOLD
		var before := _without_stamp(game)
		var finished := _finished_events(game)
		var report := game.run_away_catchup(333)
		_assert_equal(report.credited_ticks, 333, reason + " preserves the offered credit")
		_assert_equal(report.ran_ticks, 0, reason + " stops before any tick")
		_assert_equal(report.stop, reason, reason + " has the matching guard reason")
		_assert_equal(report.stop_name, "" if reason == "oxygen" else resident.resident_name, reason + " identifies the affected crew member")
		_assert_equal(report.stop_value, value, reason + " exposes the observed need")
		_assert_false(report.rolled_back, reason + " stops without rollback")
		_assert_equal(finished.size(), 1, reason + " still produces the return report")
		_assert_same(before, game, reason + " leaves the live snapshot unchanged")
		_clean(game)


func _test_cook_equivalence() -> void:
	var plain := _from_fixture()
	_foodless(plain, 100.0)
	plain.cook_auto_vetoed.clear()
	var before := plain.create_snapshot()
	plain.step_simulation(20.0)
	var kitchen := false
	var grow := false
	for building: VaultBuilding in plain.buildings:
		kitchen = kitchen or building.kind == VaultBuilding.Kind.KITCHEN
		grow = grow or building.kind == VaultBuilding.Kind.GROW_TRAY
	_assert_true(kitchen and grow, "the live Cook queues the missing food chain")
	var expected := _without_stamp(plain)
	_clean(plain)
	var replay := _fresh()
	_assert_true(replay.apply_snapshot(before), "the hungry Cook fixture restores")
	var report := replay.run_away_catchup(200)
	_assert_equal(report.ran_ticks, 200, "healthy needs allow the Cook's full replay")
	_assert_same(expected, replay, "automatic orders are the same under replay's player input lock")
	_clean(replay)


func _remove_kind(game: VaultGame, kinds: Array[int]) -> void:
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind in kinds:
			game.buildings.erase(building)
			building.free()
	for kind: int in kinds:
		if kind in VaultGame.COOK_AUTO_CHAIN:
			game.cook_auto_vetoed[kind] = true
	game.job_system.rebuild_from_state()
	game.power_grid.recalculate(game.buildings)


func _foodless(game: VaultGame, food: float) -> void:
	_remove_kind(game, [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN])
	game.food_system.meals = 0
	game.food_system.raw_food = 0
	for resident: VaultResident in game.residents:
		resident.needs.food = food


func _check_stopped_tick(game: VaultGame, before: Dictionary, report: Dictionary, reason: String) -> void:
	_assert_equal(report.stop, reason, "the guard reports the actual deteriorating need")
	_assert_true(int(report.ran_ticks) > 0 and int(report.ran_ticks) < int(report.credited_ticks), "the report exposes the stop tick and forfeits the remainder")
	_assert_equal(game.get_alive_count(), 5, "the stopped replay loses nobody")
	_assert_false(game.ended or report.rolled_back, "the guard stops safely without the fallback")
	var plain := _fresh()
	_assert_true(plain.apply_snapshot(before), "plain reference restores the unsafe fixture")
	plain.step_simulation(float(int(report.ran_ticks) - 1) * VaultGame.SIMULATION_TICK)
	var needed: VaultResident = null
	for resident: VaultResident in plain.residents:
		if resident.resident_name == str(report.stop_name):
			needed = resident
	_assert_true(needed != null, "the report names the resident who triggered the stop")
	if needed == null:
		_clean(plain)
		return
	if reason == "food":
		_assert_true(needed.needs.food >= VaultAway.DANGER_FOOD, "the preceding tick is still above the food guard")
	else:
		_assert_true(needed.needs.mood >= VaultAway.DANGER_MOOD, "the preceding tick is still above the mood guard")
	plain.step_simulation(VaultGame.SIMULATION_TICK)
	_assert_same(_without_stamp(plain), game, "guard leaves precisely the first unsafe live tick")
	_assert_equal(report.stop_value, floori(needed.needs.food if reason == "food" else needed.needs.mood), "stop value is the live need at the stopping tick")
	_clean(plain)


func _test_food_stop() -> void:
	var game := _from_fixture()
	_foodless(game, 16.0)
	var before := game.create_snapshot()
	var report := game.run_away_catchup(4800)
	_check_stopped_tick(game, before, report, "food")
	_assert_equal(game.get_completed_building_count(VaultBuilding.Kind.GROW_TRAY), 0, "no Grow Tray can rescue the food fixture")
	_assert_equal(game.get_completed_building_count(VaultBuilding.Kind.KITCHEN), 0, "no Nutrient Station can rescue the food fixture")
	_clean(game)


func _test_mood_stop() -> void:
	var game := _from_fixture()
	_remove_kind(game, [VaultBuilding.Kind.RECREATION_CONSOLE])
	_calm(game, 25.0)
	var before := game.create_snapshot()
	var report := game.run_away_catchup(4800)
	_check_stopped_tick(game, before, report, "mood")
	_assert_equal(game.get_completed_building_count(VaultBuilding.Kind.RECREATION_CONSOLE), 0, "the mood fixture has no Rec Console")
	_clean(game)


func _test_rollback() -> void:
	var game := _from_fixture()
	_foodless(game, 100.0)
	# Test-only overrides force a real starvation death beyond the safety guard.
	game.away_test_disable_guard = true
	game.away_test_cap_override = 6000
	var before := _without_stamp(game)
	var deaths: Array[int] = []
	for resident: VaultResident in game.residents:
		resident.died.connect(func(dead: VaultResident) -> void: deaths.append(dead.resident_id))
	var report := game.run_away_catchup(6000)
	_assert_equal(report.credited_ticks, 6000, "test cap override accepts the extended credit")
	_assert_true(deaths.size() > 0, "the guard-disabled real simulation reaches a death")
	_assert_true(report.rolled_back, "a real death triggers the backup safety net")
	_assert_same(before, game, "rollback restores every saved field")
	_assert_equal(game.get_alive_count(), 5, "rollback restores every resident")
	_assert_false(game.ended, "rollback clears the terminal state")
	_assert_equal(game.outcome, "", "rollback clears the death outcome")
	_assert_true(game.user_paused and game.is_simulation_paused(), "rollback returns to normal LOAD pause")
	_assert_false(game.tutorial_open or game.player_orders.briefing_overlay.visible, "rollback leaves no briefing over the HUD")
	_assert_false(game.player_orders.outcome_panel.visible, "rollback leaves no death panel over the HUD")
	_assert_true(game.player_orders.objective_label.is_visible_in_tree(), "normal Next HUD is visible after rollback")
	_clean(game)


func _test_input_lock() -> void:
	var game := _from_fixture()
	game.set_tool("dig")
	game.selected_resident_id = game.residents[0].resident_id
	game.away_ticks_per_frame = 1
	game.start_away_catchup(333)
	var before := _without_stamp(game)
	var speed := game.simulation_speed
	var tool := game.active_tool
	var paused := game.user_paused
	var overlay := game.lighting_system.is_coverage_overlay_visible()
	var orders_open := game.player_orders.is_work_priorities_open()
	_assert_true(game.is_simulation_paused(), "replay always reports simulation paused")
	_assert_false(game.issue_order(Vector2i(16, 14)), "dig commands are ignored during replay")
	_assert_false(game.place_blueprint(VaultBuilding.Kind.BED, game._annex_free_cells(1)[0]), "build commands are ignored during replay")
	game.toggle_pause()
	game.set_speed(3)
	game.set_tool("zone")
	for action: String in ["pause_game", "tool_dig", "cancel_order", "draft_selected", "work_priorities", "lighting_overlay"]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = true
		game._input(event)
		game._unhandled_input(event)
	for key: int in [KEY_1, KEY_2, KEY_3, KEY_X, KEY_HOME, KEY_F]:
		var event := InputEventKey.new()
		event.physical_keycode = key as Key
		event.pressed = true
		game._input(event)
		game._unhandled_input(event)
	_assert_same(before, game, "commands and hotkeys leave all saved state untouched")
	_assert_equal(game.simulation_speed, speed, "speed remains unchanged")
	_assert_equal(game.active_tool, tool, "tool remains unchanged")
	_assert_equal(game.user_paused, paused, "pause remains unchanged")
	_assert_equal(game.lighting_system.is_coverage_overlay_visible(), overlay, "lighting hotkey remains unchanged")
	_assert_equal(game.player_orders.is_work_priorities_open(), orders_open, "work board hotkey remains unchanged")
	var seconds := game.keep_running_seconds
	game._process(1000.0)
	_assert_approximately(game.keep_running_seconds, seconds + VaultGame.SIMULATION_TICK, 0.000001, "one forced slice runs while the normal frame accumulator is skipped")
	_clean(game)


func _test_zero_credit() -> void:
	var game := _from_fixture()
	var counter := _count_writes(game)
	var finished := _finished_events(game)
	var progress := _progress_events(game)
	var before := _without_stamp(game)
	var status := game.status_message
	var paused := game.user_paused
	var report := game.run_away_catchup(0)
	game.start_away_catchup(0)
	_assert_equal(report.credited_ticks, 0, "zero request credits nothing")
	_assert_equal(finished, [], "zero credit emits no return report")
	_assert_equal(progress, [], "zero credit emits no progress")
	_assert_equal(counter.writes, [], "zero credit writes no save")
	_assert_false(game.away_active(), "zero credit never starts the runner")
	_assert_equal(game.status_message, status, "zero credit leaves status text untouched")
	_assert_equal(game.user_paused, paused, "zero credit leaves pause untouched")
	_assert_same(before, game, "zero credit leaves all saved state untouched")
	_clean(game)
