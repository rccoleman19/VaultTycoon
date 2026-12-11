extends "res://tests/contracts_base.gd"

# Shared fixtures for the PRIME WORKS suites (slice 5): an unlocked Contracts vault at a chosen rank
# with chosen EXPANSION / BROKER levels, and the schedule the spec pins.

const MARKS_BY_DONE: Array[int] = [0, 0, 0, 0, 0, 1, 2, 2, 3, 4, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 6]
const QUICK_BY_DONE: Array[int] = [0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 3]


func _prime(done: int, expansion := 0, broker := 0, salvage := 0, game: VaultGame = null) -> VaultGame:
	game = _unlocked(salvage, 200, game)
	game.contracts_done = done
	game.prime_expansion = expansion
	game.prime_broker = broker
	return game


# Enough for contract n at the live (BROKER) price with nothing else in the way.
func _signable_now(game: VaultGame) -> void:
	_stock(game, game.contract_price(game.contract_number()) + VaultGame.CONTRACT_SALVAGE_FLOOR + 100, game.contract_meals_floor() + 100)
	_calm(game)


func _prime_state(game: VaultGame) -> Array:
	return [game.contracts_done, game.prime_expansion, game.prime_broker, game.prime_marks_available()]


# Nearest 10, halves up, written independently of the game's integer formula.
func _expected_price(n: int, broker: int) -> int:
	var exact := float(VaultGame.contract_salvage(n)) * float(100 - 10 * broker) / 100.0
	return int(floor(exact / 10.0 + 0.5)) * 10


# Runs contract n to its payoff on the real clock (signs first when idle).
func _finish_current(game: VaultGame) -> void:
	if not game.contract_active:
		_signable_now(game)
		_assert_true(game.sign_contract(), "fixture: contract %d signs" % game.contract_number())
	game.contract_elapsed = VaultGame.contract_duration(game.contract_number()) - 0.05
	game._advance_contracts(0.1)
