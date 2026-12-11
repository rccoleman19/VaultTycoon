extends "res://tests/prime_works_base.gd"

# Shared fixtures for the FABRICATOR suites (slice 6): a rank-13 Contracts vault with spare power, the
# one Fabricator (complete or blueprint), Mk II Reclaimers to fit, and a fabrication-only tick.

const FB := VaultBuilding.Kind.FABRICATOR
const FAB_KEY := "fabricator"


func _fab_vault(done := 13, salvage := 0) -> VaultGame:
	var game := _prime(done, 0, 0, salvage)
	for index in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	return game


func _fabricator(game: VaultGame, complete := true) -> VaultBuilding:
	var building := _add_completed_building(game, FB, _cell(game))
	if not complete:
		building.complete = false
		building.delivered = 0
		building.construction_left = building.get_build_time()
	_regrid(game)
	return building


func _mk2(game: VaultGame, complete := true) -> VaultBuilding:
	var building := _reclaimer(game, complete)
	if complete:
		building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	_regrid(game)
	return building


func _mk3(game: VaultGame) -> VaultBuilding:
	var building := _mk2(game)
	building.upgrade_tier = VaultGame.RECLAIMER_TIER_MK3
	return building


# Only the Fabricator step, in the simulation's 0.1 s ticks.
func _fab_ticks(game: VaultGame, ticks: int) -> void:
	for tick in ticks:
		game._advance_fabricator(VaultGame.SIMULATION_TICK)


func _fab_state(game: VaultGame) -> Array:
	return [game.fabricator_parts, snappedf(game.fabricator_batch_left, 0.001)]
