extends "res://tests/deep_wing_base.gd"

# Shared fixtures for the Salvage Contracts suites: a won, kept vault whose Annex opened and whose
# Deep Wing was funded through every stage by the real payoff, so contracts are unlocked.

const VaultAway := preload("res://scripts/vault_away.gd")
const AR := VaultBuilding.Kind.AIR_RECYCLER
const PRICES: Array[int] = [200, 260, 340, 440, 570, 740, 970, 1250, 1630, 2120, 2520, 2920]


# Funds every remaining Deep Wing stage through begin and the real quota payoff.
func _complete_deep_wing(game: VaultGame) -> void:
	_add(game, AR)
	_regrid(game)
	var guard := 0
	while game.deep_wing_stage < game.deep_wing_stages() and guard < 8:
		guard += 1
		game.food_system.meals = 300
		game.food_system.salvage = 800
		_assert_true(game.begin_deep_wing(), "fixture: stage %d begins" % (game.deep_wing_stage + 1))
		game.deep_wing_meals = game.deep_wing_meals_quota() - 1
		game.deep_wing_salvage = game.deep_wing_salvage_quota() - 1
		game._advance_deep_wing(2.0)
	_calm(game)
	_regrid(game)
	_assert_true(game.contracts_unlocked(), "fixture: the Deep Wing is complete and contracts are open")


# Unlocked, calm and idle, with `salvage` and `meals` in stock.
func _unlocked(salvage := 0, meals := 200, game: VaultGame = null) -> VaultGame:
	if game == null:
		game = _annex_open()
	_complete_deep_wing(game)
	_stock(game, salvage, meals)
	return game


func _stock(game: VaultGame, salvage: int, meals: int) -> void:
	game.food_system.salvage = salvage
	game.food_system.meals = meals


# Enough salvage and meals for contract n with nothing else in the way.
func _signable(game: VaultGame) -> void:
	_stock(game, VaultGame.contract_salvage(game.contract_number()) + VaultGame.CONTRACT_SALVAGE_FLOOR + 100, game.contract_meals_floor() + 100)
	_calm(game)


func _contracts_state(game: VaultGame) -> Array:
	return [game.contracts_done, game.contract_active, snappedf(game.contract_elapsed, 0.001), game.contract_auto]


# Runs the contract clock alone in 0.1 s steps; returns how many steps ran until `stop` was true.
func _steps_until(game: VaultGame, stop: Callable, max_steps: int) -> int:
	for step in max_steps:
		game._advance_contracts(0.1)
		if stop.call():
			return step + 1
	return -1


func _round(snapshot: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(snapshot))


func _click(game: VaultGame, control: Control) -> void:
	var center := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	game.get_viewport().push_input(motion, true)
	await process_frame
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = center
		event.global_position = center
		game.get_viewport().push_input(event, true)
		await process_frame
