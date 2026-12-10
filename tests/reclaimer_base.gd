extends "res://tests/test_runner.gd"

# Shared fixtures for the Reclaimer suites (post-win salvage fixture, kind 9). Every game comes
# from _spawn_game, so each one saves only to its own tests/private_save.gd files.

const RK := VaultBuilding.Kind.RECLAIMER
const LAYOUT_FRAMES := 4


func _finish_suite(title: String) -> void:
	print("")
	if _failure_count == 0:
		print("%s TESTS PASSED: %d cases, %d assertions" % [title, _case_count, _assertion_count])
		quit(0)
	else:
		printerr("%s TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [title, _failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _run_frame_case(case_name: String, test_callable: Callable) -> void:
	_case_count += 1
	_current_case = case_name
	var failures_before := _failure_count
	print("[TEST] %s" % case_name)
	await test_callable.call()
	if _failure_count == failures_before:
		print("[PASS] %s" % case_name)
	else:
		_failed_case_count += 1


func _layout() -> void:
	for _frame in LAYOUT_FRAMES:
		await process_frame


func _calm(game: VaultGame, mood := 100.0) -> void:
	for resident: VaultResident in game.residents:
		resident.needs.food = 100.0
		resident.needs.rest = 100.0
		resident.needs.mood = mood
		resident.needs.health = 100.0


func _pre_win() -> VaultGame:
	var game := _spawn_game()
	game.begin_shift()
	game.user_paused = true
	return game


# The real seal win, as the keep-running suites build it.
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
	_assert_true(game.start_keep_running(), "fixture: a real seal win starts KEEP RUNNING")
	game.user_paused = true
	# The unrelated reclamation pointer would otherwise lead Next in these vaults.
	game.reclaim_active = true
	_calm(game)
	return game


func _cell(game: VaultGame) -> Vector2i:
	return game._annex_free_cells(1)[0]


func _reclaimer(game: VaultGame, complete := true) -> VaultBuilding:
	var building := _add_completed_building(game, RK, _cell(game))
	if not complete:
		building.complete = false
		building.delivered = 0
		building.construction_left = building.get_build_time()
	return building


func _add(game: VaultGame, kind: int) -> VaultBuilding:
	return _add_completed_building(game, kind, _cell(game))


func _regrid(game: VaultGame) -> void:
	game.power_grid.recalculate(game.buildings)
	game.oxygen_system.refresh_rates(game.residents, game.buildings, false)
	game.job_system.rebuild_from_state()


func _add_comforts(game: VaultGame) -> void:
	for kind: int in VaultGame.COMFORT_KINDS:
		_add(game, kind)
	game.power_grid.recalculate(game.buildings)


# Annex finished but no resident yet, comforts in: the milestone ladder is inactive, so the
# keep-running Next reaches its calm fallback (the old stable-vault line).
func _calm_fallback() -> VaultGame:
	var game := _running()
	_add_comforts(game)
	for kind: int in [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.AIR_RECYCLER]:
		_add(game, kind)
	game.annex_done = true
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	game.food_system.meals = 200
	_regrid(game)
	return game


func _reclaim_count_signal(game: VaultGame) -> Array[int]:
	var paid: Array[int] = [0]
	game.food_system.salvage_reclaimed.connect(func(_cell: Vector2i, amount: int) -> void: paid[0] += amount)
	return paid


func _next(game: VaultGame) -> String:
	game.player_orders.refresh()
	return game.player_orders.objective_label.text
