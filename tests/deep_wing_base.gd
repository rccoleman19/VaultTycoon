extends "res://tests/reclaimer_base.gd"

# Shared fixtures for the Deep Wing suites: a won, kept vault whose Annex opened through the real
# payoff (Eko moved in), with power, air and comforts in.


func _annex_open(game: VaultGame = null) -> VaultGame:
	if game == null:
		game = _running()
	game.annex_meals = VaultGame.ANNEX_MEALS - 1
	game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1
	game.food_system.meals = 20
	game.food_system.salvage = 20
	for _tick in 60:
		game._advance_annex(0.1)
	_assert_true(game.annex_done and game.annex_resident() != null, "fixture: the Annex opened and Eko moved in")
	for kind: int in [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.AIR_RECYCLER]:
		_add(game, kind)
	_add_comforts(game)
	_calm(game)
	_regrid(game)
	game.food_system.meals = 200
	game.food_system.salvage = 0
	return game


# Test hook (crew audit): one more resident with the full crew kit, through the payoff helper.
func _add_recruit(game: VaultGame, resident_id: int, resident_name: String) -> VaultResident:
	var resident: VaultResident = game._spawn_crew_kit(resident_id, resident_name)
	_calm(game)
	return resident


func _count_kind(game: VaultGame, kind: int) -> int:
	var count := 0
	for building: VaultBuilding in game.buildings:
		if building.kind == kind:
			count += 1
	return count


# A genuine seeded wing on `level` with `perk` (records unlock 03 and VOLUNTEER), won at Day 7, kept
# running, and its Annex opened through the real payoff. Its records file goes when the game does.
var _wing_serial := 0


func _wing_open(level: int, perk: String) -> VaultGame:
	_wing_serial += 1
	var records := "user://test_wing_records_%d_%d.json" % [OS.get_process_id(), _wing_serial]
	var store := WingRecords.new()
	store.path = records
	store.record(0x0777, true, 2, 7, 3)
	var game := _spawn_game()
	game.tree_exiting.connect(func() -> void:
		for suffix: String in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(records + suffix)), CONNECT_ONE_SHOT)
	game.records_path = records
	game.equipped_perk = perk
	game.new_game(false, 4242, level)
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
	_assert_true(game.ended and game.outcome == "win", "fixture: the %02d %s wing is won" % [level, perk])
	_assert_true(game.start_keep_running(), "fixture: keep running starts")
	game.user_paused = true
	game.reclaim_active = true
	_calm(game)
	_assert_equal([game.sublevel, game.wing_perk], [level, perk], "fixture: the wing runs on %02d %s" % [level, perk])
	return _annex_open(game)
