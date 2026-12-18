extends "res://tests/prime_works_base.gd"

# PRIME WORKS core: the derived mark / QUICK TURN schedule, buying levels and every refusal, the
# BROKER price table (additive, nearest 10 halves up, 64 floor and meals undiscounted), the gate,
# payment and no repricing, QUICK TURN durations by contract number, exact completion, payoffs.


func _run() -> void:
	_run_case("marks and QUICK TURN derive from done 0..20 and 999; constants", _test_schedule)
	_run_case("available = earned - spent; buy refusals; exactly one level per call", _test_buy)
	_run_case("a double buy across a refresh buys at most what marks allow", _test_double_buy)
	_run_case("BROKER price table n = 5..13 and 20, levels 0..3", _test_price_table)
	_run_case("the gate sits at the discounted price + 64; meals undiscounted; payment = shown price", _test_gate)
	_run_case("BROKER bought mid-contract neither refunds nor reprices", _test_no_reprice)
	_run_case("durations by contract number; base tables untouched", _test_durations)
	_run_case("completion lands on the exact tick at the effective duration, once", _test_completion)
	_run_case("payoff suffixes for ranks 4 to 14", _test_payoffs)
	_run_case("WORKS COMPLETE needs rank 13 and both tracks at 3", _test_complete)
	_finish_suite("PRIME WORKS")


func _test_schedule() -> void:
	var game := _unlocked()
	for done in MARKS_BY_DONE.size():
		_assert_equal(VaultGame.prime_marks_earned_for(done), MARKS_BY_DONE[done], "done %d: %d marks" % [done, MARKS_BY_DONE[done]])
		_assert_equal(VaultGame.quick_turn_level_for(done), QUICK_BY_DONE[done], "done %d: QUICK TURN %d" % [done, QUICK_BY_DONE[done]])
		game.contracts_done = done
		_assert_equal([game.prime_marks_earned(), game.quick_turn_level()], [MARKS_BY_DONE[done], QUICK_BY_DONE[done]], "done %d: the live wrappers agree" % done)
	_assert_equal([VaultGame.prime_marks_earned_for(999), VaultGame.quick_turn_level_for(999)], [6, 3], "done 999: 6 marks, QUICK TURN 3")
	_assert_equal([VaultGame.prime_marks_earned_for(-3), VaultGame.quick_turn_level_for(-3)], [0, 0], "negative done: nothing")
	_assert_equal(VaultGame.PRIME_TRACK_MAX, 3, "tracks stop at 3")
	_assert_variants_equal(VaultGame.PRIME_MARK_RANKS, [5, 6, 8, 9, 11, 12], "mark ranks")
	_assert_variants_equal(VaultGame.QUICK_TURN_RANKS, [7, 10, 13], "QUICK TURN ranks")
	_assert_variants_equal(VaultGame.QUICK_TURN_SECONDS, [360.0, 300.0, 240.0, 180.0], "QUICK TURN seconds")
	_assert_equal([VaultGame.PRIME_BROKER_STEP, VaultGame.PRIME_COMPLETE_RANK], [10, 13], "BROKER step and the complete rank")
	# Each mark rank adds exactly one mark; nothing else does.
	for rank in range(1, 30):
		var gained := VaultGame.prime_marks_earned_for(rank) - VaultGame.prime_marks_earned_for(rank - 1)
		_assert_equal(gained, 1 if rank in VaultGame.PRIME_MARK_RANKS else 0, "rank %d gains %d mark" % [rank, gained])
		var turned := VaultGame.quick_turn_level_for(rank) - VaultGame.quick_turn_level_for(rank - 1)
		_assert_equal(turned, 1 if rank in VaultGame.QUICK_TURN_RANKS else 0, "rank %d gains %d QUICK TURN" % [rank, turned])
	_dispose(game)


func _test_buy() -> void:
	# Locked: a kept vault without the Deep Wing done, even with a rank set by hand.
	var locked := _annex_open()
	locked.contracts_done = 8
	_assert_false(locked.contracts_unlocked(), "fixture: contracts closed")
	_assert_false(locked.buy_prime("expansion"), "locked: refused")
	_assert_equal([locked.prime_expansion, locked.prime_broker], [0, 0], "locked: no level")
	_dispose(locked)
	var pre := _pre_win()
	pre.contracts_done = 8
	_assert_false(pre.buy_prime("broker"), "pre-win: refused")
	_dispose(pre)
	var game := _prime(8)
	_assert_equal(game.prime_marks_available(), 3, "done 8: 3 marks")
	_assert_false(game.buy_prime("quick"), "QUICK TURN is not for sale")
	_assert_false(game.buy_prime(""), "empty track refused")
	_assert_false(game.buy_prime("EXPANSION"), "track names are exact")
	_assert_equal(game.prime_marks_available(), 3, "refusals spend nothing")
	game.ended = true
	_assert_false(game.buy_prime("expansion"), "ended: refused")
	game.ended = false
	game._away_running = true
	_assert_false(game.buy_prime("expansion"), "away: refused")
	game._away_running = false
	_assert_true(game.buy_prime("expansion"), "a mark buys EXPANSION 1")
	_assert_equal([game.prime_expansion, game.prime_broker, game.prime_marks_available()], [1, 0, 2], "exactly one level, one mark")
	_assert_equal(game.status_message, "PRIME WORKS: EXPANSION 1 · Reclaimer slots 9", "EXPANSION status")
	_assert_true(game.buy_prime("broker"), "BROKER 1")
	_assert_equal(game.status_message, "PRIME WORKS: BROKER 1 · contracts 10% off", "BROKER 1 status")
	_assert_true(game.buy_prime("broker"), "BROKER 2")
	_assert_equal(game.status_message, "PRIME WORKS: BROKER 2 · contracts 20% off", "BROKER 2 status")
	_assert_equal(game.prime_marks_available(), 0, "all three marks spent")
	_assert_false(game.buy_prime("expansion"), "no mark: refused")
	_assert_false(game.buy_prime("broker"), "no mark: refused")
	_assert_equal([game.prime_expansion, game.prime_broker], [1, 2], "levels unchanged by refusals")
	game.contracts_done = 13
	_assert_true(game.buy_prime("expansion"), "EXPANSION 2")
	_assert_equal(game.status_message, "PRIME WORKS: EXPANSION 2 · Reclaimer slots 10", "the spec's EXPANSION 2 status")
	_assert_true(game.buy_prime("broker"), "BROKER 3")
	_assert_false(game.buy_prime("broker"), "BROKER at 3: refused even with a mark")
	_assert_equal(game.prime_broker, 3, "never level 4")
	_assert_true(game.buy_prime("expansion"), "EXPANSION 3")
	_assert_false(game.buy_prime("expansion"), "EXPANSION at 3: refused")
	_assert_equal([game.prime_expansion, game.prime_broker, game.prime_marks_available()], [3, 3, 0], "both at 3, nothing left")
	# Level 3 refuses even with marks left on either track.
	game.prime_broker = 0
	_assert_equal(game.prime_marks_available(), 3, "fixture: 3 marks left with EXPANSION 3")
	_assert_false(game.buy_prime("expansion"), "EXPANSION at 3 with marks: refused")
	_assert_equal([game.prime_expansion, game.prime_marks_available()], [3, 3], "never EXPANSION 4")
	game.prime_broker = 3
	game.prime_expansion = 0
	_assert_false(game.buy_prime("broker"), "BROKER at 3 with marks: refused")
	_assert_equal([game.prime_broker, game.prime_marks_available()], [3, 3], "never BROKER 4")
	_dispose(game)


func _test_double_buy() -> void:
	var game := _prime(5)
	_assert_equal(game.prime_marks_available(), 1, "done 5: one mark")
	_assert_true(game.buy_prime("expansion"), "the first click buys")
	game.player_orders.refresh()
	_assert_false(game.buy_prime("expansion"), "the second click after a refresh is refused")
	_assert_false(game.buy_prime("broker"), "and on the other track too")
	_assert_equal([game.prime_expansion, game.prime_broker, game.prime_marks_available()], [1, 0, 0], "one level total")
	_dispose(game)


func _test_price_table() -> void:
	var game := _unlocked()
	for n: int in [5, 6, 7, 8, 9, 10, 11, 12, 13, 20]:
		for broker in 4:
			game.prime_broker = broker
			var expected := _expected_price(n, broker)
			_assert_equal(game.contract_price(n), expected, "contract %d BROKER %d costs %d" % [n, broker, expected])
			_assert_equal(VaultGame.contract_price_for(n, broker), expected, "contract_price_for(%d, %d)" % [n, broker])
			_assert_equal(expected % 10, 0, "a round 10")
	game.prime_broker = 0
	for n in range(1, 25):
		_assert_equal(game.contract_price(n), VaultGame.contract_salvage(n), "BROKER 0: contract %d at its base price" % n)
	for row: Array in [[8, [1250, 1130, 1000, 880]], [6, [740, 670, 590, 520]], [5, [570, 510, 460, 400]]]:
		for broker in 4:
			game.prime_broker = broker
			_assert_equal(game.contract_price(int(row[0])), int(row[1][broker]), "contract %d BROKER %d: %d" % [int(row[0]), broker, int(row[1][broker])])
	# Additive, never multiplicative: 1250 at 20% is 1000, not 1250 * 0.9 * 0.9 (1010).
	game.prime_broker = 2
	_assert_equal(game.contract_price(8), 1000, "additive 20% off")
	_assert_equal(VaultGame.contract_salvage(8), 1250, "the base table is untouched")
	_dispose(game)


func _test_gate() -> void:
	var game := _prime(7, 0, 2)
	_assert_equal(game.contract_number(), 8, "fixture: contract 8")
	var price := game.contract_price(8)
	_assert_equal(price, 1000, "BROKER 2 prices contract 8 at 1000")
	var floor_meals := game.contract_meals_floor()
	_calm(game)
	_stock(game, price + 64, floor_meals)
	_assert_equal(game.contract_signable(), "", "discounted price + 64 signs")
	_stock(game, price + 63, floor_meals)
	_assert_equal(game.contract_signable(), "salvage", "discounted price + 63 is short")
	game.player_orders.refresh()
	_assert_equal(game.player_orders.contract_short_text("salvage"), "Needs 1064 salvage (keeps 64)", "the short text names the discounted gate")
	_assert_true(game.player_orders.contract_button.tooltip_text.begins_with("Needs 1064 salvage"), "the tooltip too: %s" % game.player_orders.contract_button.tooltip_text)
	_assert_equal(game.player_orders.contract_button.text, "CONTRACT 8 · Salvage 1063/1064", "the button shows the discounted gate")
	_assert_true(game.player_orders.contract_button.tooltip_text.contains("Cost · 1000 salvage · 20 meals"), "the tooltip shows the discounted cost")
	_assert_approximately(game.player_orders.annex_bar.value, 1063.0 / 1064.0, 0.0001, "the bar fills toward the discounted gate")
	_stock(game, price + 64, floor_meals - 1)
	_assert_equal(game.contract_signable(), "meals", "the meal floor is not discounted")
	_assert_equal(game.contract_meals_floor(), VaultGame.CONTRACT_MEALS + maxi(game.annex_reserve, game.get_alive_count()), "same meal floor as before")
	_stock(game, price + 64, floor_meals)
	game.player_orders.refresh()
	var shown := game.player_orders.contract_button.text
	_assert_equal(shown, "SIGN CONTRACT 8 · 1000 salvage · 20 meals", "the card button")
	_assert_true(game.sign_contract(), "signs at the gate")
	_assert_equal([game.food_system.salvage, game.food_system.meals], [64, floor_meals - 20], "pays exactly 1000 salvage and 20 meals")
	_assert_equal(game.status_message, "CONTRACT 8 signed: 1000 salvage, 20 meals, back in 5:00.", "the signed status names the paid price and QUICK TURN time")
	_dispose(game)
	# Auto-sign uses the same gate and price.
	var auto := _prime(12, 0, 3)
	var auto_price := auto.contract_price(13)
	_assert_equal(auto_price, _expected_price(13, 3), "fixture: contract 13 at 30% off")
	_calm(auto)
	_stock(auto, auto_price + 63, 400)
	auto.contract_auto = true
	auto._advance_contracts(0.1)
	_assert_false(auto.contract_active, "auto: + 63 never signs")
	_stock(auto, auto_price + 64, 400)
	auto._advance_contracts(0.1)
	_assert_true(auto.contract_active, "auto: + 64 signs")
	_assert_equal(auto.food_system.salvage, 64, "auto pays the discounted price")
	_dispose(auto)


func _test_no_reprice() -> void:
	var game := _prime(5)
	_signable_now(game)
	var salvage := game.food_system.salvage
	_assert_true(game.sign_contract(), "contract 6 signs at BROKER 0")
	_assert_equal(game.food_system.salvage, salvage - 740, "paid 740")
	game.contract_elapsed = 100.0
	_assert_true(game.buy_prime("broker"), "BROKER 1 mid-contract")
	_assert_equal(game.food_system.salvage, salvage - 740, "no refund")
	_assert_equal([game.contract_active, snappedf(game.contract_elapsed, 0.001)], [true, 100.0], "the timer is untouched")
	game.player_orders.refresh()
	_assert_equal(game.player_orders.contract_header_text(), "CONTRACT 6 · 4:20 left · RANK 5", "the countdown is unchanged")
	var steps := _steps_until(game, func() -> bool: return game.contracts_done == 6, 4000)
	_assert_equal(steps, 2600, "it still ends at 360 s")
	_assert_equal(game.food_system.salvage, salvage - 740, "the payoff charges nothing more")
	_assert_equal(game.contract_price(7), 870, "the next contract is the discounted one (970 -> 870)")
	_dispose(game)


func _test_durations() -> void:
	var expected := [240.0, 300.0, 360.0, 360.0, 360.0, 360.0, 360.0, 300.0, 300.0, 300.0, 240.0, 240.0, 240.0, 180.0, 180.0, 180.0, 180.0, 180.0, 180.0, 180.0]
	for index in expected.size():
		var n := index + 1
		_assert_equal(VaultGame.contract_duration(n), float(expected[index]), "contract %d runs %d s" % [n, int(expected[index])])
	_assert_equal(VaultGame.contract_duration(999), 180.0, "contract 999 runs 180 s, never below")
	for n in range(1, 1000):
		if VaultGame.contract_duration(n) < 180.0:
			_assert_true(false, "contract %d below 180 s" % n)
			break
	_assert_variants_equal([VaultGame.contract_seconds(1), VaultGame.contract_seconds(2), VaultGame.contract_seconds(3), VaultGame.contract_seconds(8), VaultGame.contract_seconds(14)], [240.0, 300.0, 360.0, 360.0, 360.0], "the base duration table is untouched")
	# Fixed by n, so the live rank while contract n runs is quick_turn_level(n - 1).
	for n in range(3, 20):
		_assert_equal(VaultGame.contract_duration(n), float(VaultGame.QUICK_TURN_SECONDS[VaultGame.quick_turn_level_for(n - 1)]), "contract %d matches the rank it runs at" % n)


func _test_completion() -> void:
	for row: Array in [[4, 3600], [6, 3600], [7, 3000], [9, 3000], [10, 2400], [12, 2400], [13, 1800], [30, 1800]]:
		var game := _prime(int(row[0]), 0, 0)
		_signable_now(game)
		_assert_true(game.sign_contract(), "fixture: contract %d signs" % (int(row[0]) + 1))
		var target := int(row[0]) + 1
		var steps := _steps_until(game, func() -> bool: return game.contracts_done == target, 4000)
		_assert_equal(steps, int(row[1]), "contract %d completes on step %d of 0.1 s" % [target, int(row[1])])
		game.player_orders.refresh()
		var more := _steps_until(game, func() -> bool: return game.contracts_done != target or game.contract_active, 200)
		_assert_equal(more, -1, "contract %d: never twice, nothing else signs" % target)
		_dispose(game)
	# Countdown and bar follow the effective duration.
	var live := _prime(7)
	_signable_now(live)
	_assert_true(live.sign_contract(), "fixture: contract 8 signs")
	live.contract_elapsed = 150.0
	live.player_orders.refresh()
	_assert_equal(live.player_orders.contract_header_text(), "CONTRACT 8 · 2:30 left · RANK 7", "the countdown reads 300 s")
	_assert_approximately(live.player_orders.annex_bar.value, 0.5, 0.0001, "the bar is half full at 150 of 300 s")
	_assert_approximately(live.contract_seconds_left(), 150.0, 0.0001, "seconds left from 300")
	_dispose(live)
	var idle := _prime(10)
	_signable_now(idle)
	idle.player_orders.refresh()
	_assert_true(idle.player_orders.contract_button.tooltip_text.contains("Back in 4:00."), "the idle tooltip names 4:00: %s" % idle.player_orders.contract_button.tooltip_text)
	_assert_true(idle.sign_contract(), "fixture: contract 11 signs")
	_assert_equal(idle.status_message, "CONTRACT 11 signed: %d salvage, 20 meals, back in 4:00." % VaultGame.contract_salvage(11), "the signed status names 4:00")
	_dispose(idle)


func _test_payoffs() -> void:
	var rows := [
		[4, "CONTRACT 4 DONE · rank 4 DEEP HUB · payday +10 mood · +1 Reclaimer slot"],
		[5, "CONTRACT 5 DONE · rank 5 VAULT PRIME ★1 · payday +10 mood · +1 Prime mark"],
		[6, "CONTRACT 6 DONE · rank 6 VAULT PRIME ★2 · payday +10 mood · +1 Prime mark"],
		[7, "CONTRACT 7 DONE · rank 7 VAULT PRIME ★3 · payday +10 mood · QUICK TURN 5:00"],
		[8, "CONTRACT 8 DONE · rank 8 VAULT PRIME ★4 · payday +10 mood · +1 Prime mark"],
		[10, "CONTRACT 10 DONE · rank 10 VAULT PRIME ★6 · payday +10 mood · QUICK TURN 4:00"],
		[12, "CONTRACT 12 DONE · rank 12 VAULT PRIME ★8 · payday +10 mood · +1 Prime mark"],
		[13, "CONTRACT 13 DONE · rank 13 VAULT PRIME ★9 · payday +10 mood · QUICK TURN 3:00"],
		[14, "CONTRACT 14 DONE · rank 14 VAULT PRIME ★10 · payday +10 mood"],
		[20, "CONTRACT 20 DONE · rank 20 VAULT PRIME ★16 · payday +10 mood"],
	]
	for row: Array in rows:
		var game := _prime(int(row[0]) - 1)
		var marks := game.prime_marks_available()
		_finish_current(game)
		_assert_equal(game.contracts_done, int(row[0]), "fixture: rank %d" % int(row[0]))
		_assert_equal(game.status_message, str(row[1]), "rank %d payoff" % int(row[0]))
		_assert_equal(game.prime_marks_available() - marks, 1 if int(row[0]) in VaultGame.PRIME_MARK_RANKS else 0, "rank %d: mark gain" % int(row[0]))
		_dispose(game)
	for rank in range(1, 5):
		_assert_equal(VaultGame.contract_payoff_suffix(rank), " · +1 Reclaimer slot", "rank %d keeps the slot suffix" % rank)
	for rank: int in [9, 11]:
		_assert_equal(VaultGame.contract_payoff_suffix(rank), " · +1 Prime mark", "rank %d: a mark" % rank)
	for rank in range(14, 40):
		_assert_equal(VaultGame.contract_payoff_suffix(rank), "", "rank %d: no suffix" % rank)


func _test_complete() -> void:
	var game := _prime(13, 3, 3)
	_assert_true(game.prime_works_complete(), "rank 13, 3/3: complete")
	_assert_equal(game.prime_marks_available(), 0, "no marks left")
	_assert_false(game.prime_purchasable(), "nothing to buy")
	_assert_false(game.buy_prime("expansion") or game.buy_prime("broker"), "nothing buys")
	game.contracts_done = 12
	_assert_false(game.prime_works_complete(), "rank 12, 3/3: not yet")
	game.contracts_done = 13
	game.prime_broker = 2
	_assert_false(game.prime_works_complete(), "rank 13, BROKER 2: not yet")
	_assert_true(game.prime_purchasable(), "one mark to spend")
	game.contracts_done = 999
	game.prime_broker = 3
	_assert_true(game.prime_works_complete(), "rank 999, 3/3: complete")
	_dispose(game)
