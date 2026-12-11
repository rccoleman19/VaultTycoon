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
