extends "res://tests/test_runner.gd"

# Rollover-only checks keep the feast, Annex and milestone effects distinguishable.


func _run() -> void:
	_run_case("a wing that never keeps running has no milestone state", _test_before_keep_running)
	_run_case("the Annex must be open with its real resident and the vault must be live", _test_activation_guards)
	_run_case("only completed Rec and Med fixtures satisfy HOME COMFORTS", _test_completed_comforts)
	_run_case("each rollover claims one goal in order and pays only its exact salvage reward", _test_order_and_rewards)
	_run_case("milestone salvage funds Rec and Med through the real Comfort button and crew jobs", _test_comfort_button_build)
	_run_case("WELL FED requires this rollover's feast and STEADY sees its mood boost", _test_feast_order)
	_run_case("STEADY counts living crew and ignores dead residents' moods", _test_living_crew)
	_run_case("day goals and anniversaries use the HUD day boundaries", _test_day_boundaries)
	_run_case("an old day-70 vault receives its backlog one claim per rollover", _test_old_vault_backlog)
	_run_case("the status snapshot changes on activation and rollovers, not ticks", _test_cached_status)
	_run_case("claim status, banner and signal announce one claim then expire", _test_feedback)
	print("")
	if _failure_count == 0:
		print("MILESTONES GAME TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("MILESTONES GAME TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _won() -> VaultGame:
	var game := _spawn_game()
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


func _running() -> VaultGame:
	var game := _won()
	_assert_true(game.start_keep_running(), "the won vault starts KEEP RUNNING")
	_set_needs(game, 50.0)
	return game


func _set_needs(game: VaultGame, mood: float) -> void:
	for resident: VaultResident in game.residents:
		resident.needs.food = 100.0
		resident.needs.rest = 100.0
		resident.needs.mood = mood
		resident.needs.health = 100.0


func _finish_annex(game: VaultGame) -> void:
	game.annex_meals = VaultGame.ANNEX_MEALS - 1
	game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1
	game.food_system.meals = 20
	game.food_system.salvage = 20
	for tick in 60:
		game._advance_annex(0.1)
	_assert_true(game.annex_done and game.annex_resident() != null, "the game's Annex completion grants Eko")
	_set_needs(game, 50.0)


func _add_comforts(game: VaultGame) -> void:
	_add_completed_building(game, VaultBuilding.Kind.RECREATION_CONSOLE, game._annex_free_cells(1)[0])
	_add_completed_building(game, VaultBuilding.Kind.MEDICAL_BED, game._annex_free_cells(1)[0])
	game.power_grid.recalculate(game.buildings)


# Unlike test_feast, this helper never manufactures a done Annex without Eko.
func _rollover(game: VaultGame) -> void:
	var left := DayCycle.SECONDS_PER_DAY - fmod(game.keep_running_seconds, DayCycle.SECONDS_PER_DAY) + 0.05
	game._advance_keep_running(left)


func _roll_to_day(game: VaultGame, day: int) -> void:
	game.keep_running_seconds = float(day - DayCycle.DAYS_TO_SURVIVE - 2) * DayCycle.SECONDS_PER_DAY + 0.05
	_rollover(game)
	_assert_equal(game.keep_running_day(), day, "the rollover reaches HUD Day %d" % day)


func _claimed(game: VaultGame) -> Array[String]:
	var snapshot := game.create_snapshot()
	var result: Array[String] = []
	if snapshot.has("milestones"):
		result.assign(snapshot.milestones.claimed)
	return result


func _anniversaries(game: VaultGame) -> int:
	return int(game.create_snapshot().get("milestones", {}).get("anniversaries", 0))


func _events(game: VaultGame) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	game.milestone_claimed.connect(func(id: String, reward: int) -> void:
		events.append({"id": id, "reward": reward})
	)
	return events


# Keep all saved world state, plus power allocation and queue size, except the two expected changes.
func _collateral_state(game: VaultGame) -> Dictionary:
	var snapshot := game.create_snapshot().duplicate(true)
	snapshot.erase("milestones")
	snapshot.erase(VaultGame.KEEP_RUNNING_KEY)
	snapshot.food.salvage = 0
	snapshot["power_status"] = game.power_grid.get_status_text()
	snapshot["job_count"] = game.job_system.jobs.size()
	return snapshot


func _test_before_keep_running() -> void:
	var game := _spawn_game()
	game.begin_shift()
	_add_comforts(game)
	_set_needs(game, 100.0)
	game.food_system.meals = 200
	var events := _events(game)
	game._advance_keep_running(DayCycle.SECONDS_PER_DAY)
	for tick in 100:
		game.step_simulation(0.1)
		_assert_equal(game.milestone_status(), {}, "ordinary tick %d has no card snapshot" % tick)
		_assert_false(game.create_snapshot().has("milestones"), "ordinary tick %d writes no milestone key" % tick)
	_assert_false(game.keep_running, "the control wing never keeps running")
	_assert_false(game.ended, "the control wing never wins")
	_assert_equal(events.size(), 0, "no control-wing claim signal")
	_dispose(game)
	game = _won()
	_assert_equal(game.outcome, "win", "the second fixture is on the win panel")
	_assert_equal(game.milestone_status(), {}, "a win without KEEP RUNNING is inactive")
	_assert_false(game.create_snapshot().has("milestones"), "a win without KEEP RUNNING writes no key")
	_dispose(game)


func _test_activation_guards() -> void:
	var game := _running()
	_add_comforts(game)
	_set_needs(game, 100.0)
	game.food_system.meals = 200
	var events := _events(game)
	_rollover(game)
	_assert_false(game.milestones_active(), "an unfinished Annex is inactive")
	_assert_equal(game.milestone_status(), {}, "unfinished Annex has no snapshot")
	_assert_false(game.create_snapshot().has("milestones"), "unfinished Annex claims nothing")
	# Reproduce the supported old-save state: done, paid, but no room for its payoff.
	for cell: Vector2i in game._annex_free_cells(9999):
		game.map_grid.paint_stockpile(cell)
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	game.annex_done = true
	game.food_system.meals = 200
	var salvage := game.food_system.salvage
	_rollover(game)
	_assert_true(game.annex_resident() == null and game.annex_room_short() == 4, "the room shortage prevents a real Annex resident")
	_assert_false(game.milestones_active(), "done without its resident remains inactive")
	_assert_equal(game.milestone_status(), {}, "room-short Annex has no milestone snapshot")
	_assert_false(game.create_snapshot().has("milestones"), "room-short Annex claims nothing")
	_assert_equal(game.food_system.salvage, salvage, "room-short Annex gets no milestone reward")
	_assert_equal(events.size(), 0, "neither inactive rollover emits a claim")
	_dispose(game)
	game = _running()
	_finish_annex(game)
	_add_comforts(game)
	_set_needs(game, 100.0)
	game.food_system.meals = 200
	events = _events(game)
	game.ended = true
	salvage = game.food_system.salvage
	_rollover(game)
	_assert_false(game.milestones_active(), "an ended kept-running vault is inactive")
	_assert_equal(game.milestone_status(), {}, "the outcome hides the milestone snapshot")
	_assert_false(game.create_snapshot().has("milestones"), "ended rollover claims nothing")
	_assert_equal(game.food_system.salvage, salvage, "ended rollover pays nothing")
	_assert_equal(events.size(), 0, "ended rollover emits no claim")
	_dispose(game)


func _test_completed_comforts() -> void:
	var game := _running()
	_finish_annex(game)
	_add_completed_building(game, VaultBuilding.Kind.RECREATION_CONSOLE, game._annex_free_cells(1)[0])
	var med := _add_completed_building(game, VaultBuilding.Kind.MEDICAL_BED, game._annex_free_cells(1)[0])
	med.complete = false
	game.food_system.meals = 0
	_rollover(game)
	_assert_equal(_claimed(game), [], "an unfinished Med Bed cannot claim HOME COMFORTS")
	_assert_equal(game.milestone_status().goal_text, "HOME COMFORTS · Rec + Med · 1/2 · +10 salvage", "progress counts completed fixtures")
	med.complete = true
	var salvage := game.food_system.salvage
	_rollover(game)
	_assert_equal(_claimed(game), ["comforts"], "completed Rec and Med claim HOME COMFORTS")
	_assert_equal(game.food_system.salvage, salvage + 10, "HOME COMFORTS adds exactly ten salvage without a feast")
	_dispose(game)


func _test_order_and_rewards() -> void:
	var game := _running()
	_finish_annex(game)
	_add_comforts(game)
	var ids: Array[String] = ["comforts", "fed", "steady", "day20", "day30", "day45", "anniversary"]
	var rewards: Array[int] = [10, 10, 15, 20, 30, 40, 25]
	var events := _events(game)
	var inventory_changes: Array[int] = []
	game.food_system.inventory_changed.connect(func() -> void:
		inventory_changes.append(game.food_system.salvage)
	)
	game.keep_running_seconds = float(70 - 8) * DayCycle.SECONDS_PER_DAY
	for index in ids.size():
		_set_needs(game, 60.0)
		game.food_system.meals = 200
		var salvage := game.food_system.salvage
		var expected := _collateral_state(game)
		expected.food.meals -= 2 * game.get_alive_count()
		for resident: Dictionary in expected.residents:
			if bool(resident.alive):
				resident.needs.mood = 72.0
		_rollover(game)
		_assert_equal(game.food_system.salvage, salvage + rewards[index], "%s adds exactly its table reward" % ids[index])
		_assert_equal(_claimed(game), ids.slice(0, mini(index + 1, 6)), "only one fixed claim per rollover, in table order")
		_assert_equal(_anniversaries(game), 1 if index == 6 else 0, "anniversary waits behind all eligible fixed claims")
		_assert_equal(events.size(), index + 1, "exactly one claim signal at this rollover")
		_assert_equal(events[index], {"id": ids[index], "reward": rewards[index]}, "signal names the exact claim and payment")
		_assert_equal(inventory_changes.size(), index + 1, "the salvage payment emits one inventory update")
		_assert_variants_equal(expected, _collateral_state(game), "%s preserves meals apart from feast, crew, oxygen, power, jobs, Annex and all buildings" % ids[index])
	_dispose(game)


func _test_feast_order() -> void:
	var game := _running()
	_finish_annex(game)
	_add_comforts(game)
	game.food_system.meals = 0
	_rollover(game)
	_assert_equal(_claimed(game), ["comforts"], "first claim establishes the WELL FED goal")
	game.food_system.meals = game.feast_threshold() - 1
	_rollover(game)
	_assert_equal(_claimed(game), ["comforts"], "WELL FED does not claim without a feast")
	game.food_system.meals = game.feast_threshold()
	_rollover(game)
	_assert_equal(_claimed(game), ["comforts", "fed"], "WELL FED claims on the actual feast rollover")
	_assert_equal(game.food_system.meals, game.feast_threshold() - 2 * game.get_alive_count(), "WELL FED's feast spends the normal meals")
	_set_needs(game, 60.0)
	game.food_system.meals = game.feast_threshold()
	_rollover(game)
	_assert_equal(_claimed(game), ["comforts", "fed", "steady"], "60 before the feast is 72 when STEADY is evaluated")
	for resident: VaultResident in game.residents:
		_assert_approximately(resident.needs.mood, 72.0, 0.001, "STEADY adds no mood beyond the feast for %s" % resident.resident_name)
	_dispose(game)


func _test_comfort_button_build() -> void:
	var game := _running()
	_finish_annex(game)
	# Cancel the optional cache so construction can only spend the milestone rewards.
	game.set_tool("cancel")
	_assert_true(game.issue_order(game.map_grid.supply_cache_cell), "cancel the optional salvage-cache expedition")
	game.set_tool("select")
	_set_needs(game, 100.0)
	game.food_system.salvage = 0
	game.food_system.meals = 200
	var events := _events(game)
	_rollover(game)
	_assert_equal(_claimed(game), ["fed"], "without comforts, the feast earns WELL FED first")
	_assert_equal(game.food_system.salvage, 10, "zero starting salvage becomes the ten-salvage feast reward")
	_rollover(game)
	_assert_equal(_claimed(game), ["fed", "steady"], "the next rollover earns STEADY")
	_assert_equal(game.food_system.salvage, 25, "the two milestone rewards are the entire build budget")
	var plan := game.comfort_plan()
	var cost := game.comfort_cost()
	_assert_true(cost >= 16 and cost <= 25, "the rewards afford Rec and Med plus any needed light")
	game.player_orders.refresh()
	_assert_true(game.player_orders.comfort_box.visible, "the real Comfort card is offered")
	game.player_orders.comfort_button.pressed.emit()
	var fixtures: Array[VaultBuilding] = []
	for piece: Array in plan:
		var building := game.get_building_at(piece[1])
		_assert_true(building != null and not building.complete, "the Comfort button queues each planned fixture")
		if building != null:
			fixtures.append(building)
	_assert_equal(game.food_system.salvage, 25, "the button leaves salvage for the crew to deliver")
	_assert_false(game.player_orders.comfort_box.visible, "the card retires after its blueprints are queued")
	# Run the normal supply/build pipeline; no fixture progress is supplied by the test.
	for tick in 600:
		game.step_simulation(VaultGame.SIMULATION_TICK)
		var finished := true
		for building: VaultBuilding in fixtures:
			finished = finished and building.complete
		if finished:
			break
	_assert_equal(game.get_completed_building_count(VaultBuilding.Kind.RECREATION_CONSOLE), 1, "crew complete the milestone-funded Rec Console")
	_assert_equal(game.get_completed_building_count(VaultBuilding.Kind.MEDICAL_BED), 1, "crew complete the milestone-funded Med Bed")
	for building: VaultBuilding in fixtures:
		_assert_true(building.complete, "crew complete %s" % building.get_display_name())
		_assert_equal(building.delivered, building.get_cost(), "crew deliver the full salvage cost for %s" % building.get_display_name())
	var earned := 0
	for event: Dictionary in events:
		earned += int(event.reward)
	_assert_equal(game.food_system.salvage, earned - cost, "completed construction spent only the emitted milestone rewards")
	_assert_false(game.reclaim_active or game.supply_cache_claimed, "reclamation and the optional cache supplied no construction salvage")
	_assert_equal(game.get_alive_count(), 5, "all five residents survive the real construction path")
	_dispose(game)


func _test_living_crew() -> void:
	var game := _running()
	_finish_annex(game)
	_set_needs(game, 70.0)
	game.residents[0].alive = false
	game.residents[0].needs.mood = 0.0
	game.residents[1].alive = false
	game.food_system.meals = 0
	_rollover(game)
	_assert_equal(_claimed(game), [], "three living residents cannot claim STEADY")
	game.residents[1].alive = true
	_rollover(game)
	_assert_equal(game.get_alive_count(), 4, "four residents are living")
	_assert_equal(_claimed(game), ["steady"], "the dead resident's zero mood does not block the four living crew")
	_dispose(game)


func _claim_first_three(game: VaultGame) -> void:
	_add_comforts(game)
	_set_needs(game, 100.0)
	game.food_system.meals = 200
	for day in 3:
		_rollover(game)
	_assert_equal(_claimed(game), ["comforts", "fed", "steady"], "three rollovers claim the first three goals")
	game.food_system.meals = 0


func _test_day_boundaries() -> void:
	var game := _running()
	_finish_annex(game)
	_assert_equal(game.keep_running_day(), 8, "the first KEEP RUNNING HUD day is 8")
	_claim_first_three(game)
	var days: Array[int] = [20, 30, 45]
	var rewards: Array[int] = [20, 30, 40]
	var ids: Array[String] = ["comforts", "fed", "steady", "day20", "day30", "day45"]
	for index in days.size():
		var salvage := game.food_system.salvage
		_roll_to_day(game, days[index] - 1)
		_assert_equal(_claimed(game).size(), 3 + index, "DAY %d has not claimed one HUD day early" % days[index])
		_assert_equal(game.food_system.salvage, salvage, "no early day reward")
		_rollover(game)
		_assert_equal(game.keep_running_day(), days[index], "claim boundary is HUD Day %d" % days[index])
		_assert_equal(_claimed(game), ids.slice(0, 4 + index), "the right day milestone claims")
		_assert_equal(game.food_system.salvage, salvage + rewards[index], "the day reward uses the table amount")
	_assert_equal(game.milestone_status().progress_text, "ANNIVERSARY in 15 days", "six fixed claims lead to Day 60")
	for index in 3:
		var target := 60 + 15 * index
		var salvage := game.food_system.salvage
		_roll_to_day(game, target - 1)
		_assert_equal(_anniversaries(game), index, "Day %d is too early for the next anniversary" % (target - 1))
		_assert_equal(game.milestone_status().progress_text, "ANNIVERSARY in 1 days", "anniversary countdown uses the cached HUD day")
		_assert_equal(game.food_system.salvage, salvage, "no early anniversary payment")
		_rollover(game)
		_assert_equal(game.keep_running_day(), target, "anniversary occurs at HUD Day %d" % target)
		_assert_equal(_anniversaries(game), index + 1, "one anniversary claimed at its boundary")
		_assert_equal(game.food_system.salvage, salvage + 25, "anniversary adds exactly 25 salvage")
		_assert_equal(game.milestone_status().anniversary_day, target + 15, "next anniversary advances fifteen days")
		_assert_equal(game.milestone_status().next_text, "Next: YOU hold the vault to Day %d · +25 salvage" % (target + 15), "anniversary Next names the next date")
	_dispose(game)


func _test_old_vault_backlog() -> void:
	var game := _running()
	_finish_annex(game)
	_add_comforts(game)
	_set_needs(game, 100.0)
	game.food_system.meals = 200
	game.keep_running_seconds = float(70 - 8) * DayCycle.SECONDS_PER_DAY
	_assert_equal(game.keep_running_day(), 70, "the old vault starts at HUD Day 70")
	_assert_false(game.create_snapshot().has("milestones"), "the old vault starts with nothing claimed")
	for index in 8:
		var before := _claimed(game).size() + _anniversaries(game)
		_rollover(game)
		_assert_equal(_claimed(game).size() + _anniversaries(game), before + 1, "old vault rollover %d pays exactly one backlog claim" % (index + 1))
	_assert_equal(_claimed(game), ["comforts", "fed", "steady", "day20", "day30", "day45"], "fixed goals claim once each")
	_assert_equal(_anniversaries(game), 2, "only the Day 60 and Day 75 anniversaries have caught up")
	var salvage := game.food_system.salvage
	_rollover(game)
	_assert_equal(_anniversaries(game), 2, "Day 90 anniversary still waits")
	_assert_equal(game.food_system.salvage, salvage, "caught-up vault gets no extra payment")
	_dispose(game)


func _test_cached_status() -> void:
	var game := _running()
	_assert_equal(game.milestone_status(), {}, "inactive status starts empty")
	_finish_annex(game)
	var cached := game.milestone_status().duplicate(true)
	_assert_false(cached.is_empty(), "granting Eko refreshes the card immediately, mid-day")
	var keys: Array = cached.keys()
	keys.sort()
	_assert_equal(keys, ["anniversaries", "anniversary_day", "claimed_count", "goal_text", "last_claim_text", "next_id", "next_text", "progress_text", "reward", "title", "total_fixed"], "the UI snapshot has exactly the agreed keys")
	_assert_equal(cached.next_id, "comforts", "the fresh card points to HOME COMFORTS")
	_assert_equal(cached.title, "HOME COMFORTS", "the card title is the milestone title")
	_assert_equal(cached.goal_text, "HOME COMFORTS · Rec + Med · 0/2 · +10 salvage", "activation captures missing comforts")
	_assert_equal(cached.progress_text, "0/6", "fixed progress begins at zero")
	_assert_equal(cached.reward, 10, "the card names the next exact reward")
	_assert_equal(cached.total_fixed, 6, "six fixed milestones")
	_assert_equal(cached.next_text, "", "HOME COMFORTS leaves Next to the existing comfort guidance")
	_add_comforts(game)
	_set_needs(game, 100.0)
	game.food_system.meals = 0
	for tick in 100:
		game._advance_keep_running(0.1)
		_assert_variants_equal(cached, game.milestone_status(), "tick %d preserves cached strings despite new comforts and moods" % tick)
	_rollover(game)
	var current := game.milestone_status()
	_assert_false(current == cached, "the rollover replaces the stale status contents")
	_assert_equal(current.next_id, "fed", "the claim moves the card to WELL FED")
	_assert_equal(current.progress_text, "1/6", "the rollover advances fixed progress")
	_assert_equal(current.claimed_count, 1, "the card counts the claim")
	_assert_equal(current.next_text, "Next: YOU keep %d+ meals · THEY share a feast" % game.feast_threshold(), "WELL FED uses the live feast threshold at refresh")
	_dispose(game)


func _test_feedback() -> void:
	var game := _running()
	_finish_annex(game)
	_add_comforts(game)
	game.save_path = "user://milestones_rollover_save.json"
	game.checkpoint_path = "user://milestones_rollover_checkpoint.json"
	game.food_system.meals = game.feast_threshold()
	var events := _events(game)
	_rollover(game)
	var message := "MILESTONE · HOME COMFORTS · +10 salvage"
	_assert_equal(game.status_message, message, "the milestone is bigger news than the same rollover's feast")
	_assert_approximately(game.status_message_left, 6.0, 0.001, "claim status lasts six seconds")
	_assert_equal(game.milestone_last_claim_text, message, "the last claim text is exposed for the card")
	_assert_equal(game.milestone_status().last_claim_text, message, "the cached card receives the same claim text")
	_assert_approximately(game.milestone_banner_left, 30.0, 0.001, "claim banner begins at thirty seconds")
	_assert_equal(events, [{"id": "comforts", "reward": 10}], "one signal announces the claim")
	for path: String in [game.save_path, game.checkpoint_path]:
		var saved := game.save_load.load_snapshot(path)
		_assert_true(bool(saved.ok), "the rollover writes %s" % path)
		if bool(saved.ok):
			_assert_variants_equal(game.create_snapshot().milestones, saved.snapshot.get("milestones", {}), "the claim is already in the same rollover save")
			_assert_equal(int(saved.snapshot.food.salvage), game.food_system.salvage, "the same rollover save includes its salvage payment")
	game._advance_keep_running(1.0)
	_assert_approximately(game.milestone_banner_left, 29.0, 0.001, "banner counts down during KEEP RUNNING")
	game._advance_keep_running(29.5)
	_assert_approximately(game.milestone_banner_left, 0.0, 0.001, "banner clamps to zero after thirty seconds")
	_assert_equal(game.milestone_status().last_claim_text, message, "fading the banner preserves the card's last claim")
	_assert_equal(events.size(), 1, "ticks and banner expiry emit no extra claim")
	var state: Dictionary = game.create_snapshot().milestones
	var keys: Array = state.keys()
	keys.sort()
	_assert_equal(keys, ["anniversaries", "claimed", "version"], "banner and feedback timers are transient, outside saved milestone state")
	_remove_test_save(game.save_path)
	_remove_test_save(game.checkpoint_path)
	_dispose(game)
