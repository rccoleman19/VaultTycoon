extends "res://tests/test_charter.gd"

# Reuse the seeded win and real records writer. Keep the HUD copy and prices independent
# of the game's format strings, payoff tables and price calculations.
const DONE := {
	1: "CONTRACT 1 DONE · rank 1 SCRAP POST · payday +10 mood · +1 Reclaimer slot",
	4: "CONTRACT 4 DONE · rank 4 DEEP HUB · payday +10 mood · +1 Reclaimer slot",
	5: "CONTRACT 5 DONE · rank 5 VAULT PRIME ★1 · payday +10 mood · +1 Prime mark",
	7: "CONTRACT 7 DONE · rank 7 VAULT PRIME ★3 · payday +10 mood · QUICK TURN 5:00",
	10: "CONTRACT 10 DONE · rank 10 VAULT PRIME ★6 · payday +10 mood · QUICK TURN 4:00",
	13: "CONTRACT 13 DONE · rank 13 VAULT PRIME ★9 · payday +10 mood · QUICK TURN 3:00",
	14: "CONTRACT 14 DONE · rank 14 VAULT PRIME ★10 · payday +10 mood",
	20: "CONTRACT 20 DONE · rank 20 VAULT PRIME ★16 · payday +10 mood",
	99: "CONTRACT 99 DONE · rank 99 VAULT PRIME ★95 · payday +10 mood",
}
const STAR_SUFFIX := " · CHARTER STAR"
const SIGNED_2 := "CONTRACT 2 signed: 260 salvage, 20 meals, back in 5:00."
const CHAIN_PRICES := {
	1: [200, 260], 4: [440, 570], 5: [570, 740], 7: [970, 1250],
	10: [2120, 2520], 13: [3320, 3720], 14: [3720, 4120], 20: [6000, 6000],
}


func _run() -> void:
	root.size = Vector2i(1280, 720)
	for rank: int in CHAIN_PRICES:
		await _run_frame_case("same-tick AUTO-SIGN at rank %d" % rank, _chain.bind(rank))
	for scenario: String in ["delayed", "expired", "manual", "tool change", "same text", "Cook", "Cook after tool change"]:
		await _run_frame_case("blocked successor: " + scenario, _later.bind(scenario))
	await _run_frame_case("AUTO-SIGN from idle", _idle_sign)
	for failure: String in ["disabled", "write failed"]:
		await _run_frame_case("rank 13 records " + failure, _unrecorded.bind(failure))
	for rollback: bool in [false, true]:
		_run_case("away AUTO-SIGN " + ("rollback" if rollback else "settlement"), _replay.bind(rollback))
	_run_case("save shape and transient resets", _transient)
	for rank: int in [13, 14, 20, 99]:
		await _run_frame_case("starred rank %d fits at 1280x720" % rank, _widths.bind(rank))
	_finish_suite("AUTO-SIGN PAYOFF")


func _check_status(game: VaultGame, expected: String, seconds: float, prefix := "SELECT") -> void:
	game.player_orders.refresh()
	await _layout()
	_assert_equal(game.status_message, expected, "status text")
	_assert_equal(game.status_message_left, seconds, "remaining lifetime")
	var label := game.player_orders.tool_status
	_assert_true(label.is_visible_in_tree(), "status is visible")
	_assert_equal(label.text, prefix + " // " + expected, "rendered tool status")


func _arm(game: VaultGame, salvage := 20000) -> void:
	_stock(game, salvage, 600)
	_assert_true(game.set_contract_auto(true), "AUTO-SIGN armed")
	_assert_true(game.sign_contract(), "first contract signed")
	game.contract_elapsed = VaultGame.contract_duration(game.contract_number()) - 0.05


func _chain(rank: int) -> void:
	var game := _ranked(rank - 1)
	game._record_progress(true) # Higher ranks already have their star.
	var store := _store(game)
	if rank == 13:
		_assert_equal(store.charter_stars(), 0, "no previous star")
	store.reset_counts()
	_calm(game, 60.0)
	_arm(game)
	var first_balance: int = 20000 - CHAIN_PRICES[rank][0]
	_assert_equal([game.food_system.salvage, game.food_system.meals], [first_balance, 580], "first price once")
	game._advance_contracts(0.1)
	_assert_equal(_contracts_state(game), [rank, true, 0.0, true], "successor running on the completion tick")
	_assert_equal(game.contract_elapsed, 0.0, "no time charged to successor")
	_assert_equal([game.food_system.salvage, game.food_system.meals], [first_balance - CHAIN_PRICES[rank][1], 560], "next price once")
	for resident: VaultResident in game.residents:
		if resident.alive:
			_assert_equal(resident.needs.mood, 70.0, "one payday for " + resident.resident_name)
	if rank == 13:
		_assert_equal([store.attempts.size(), store.written.size(), store.charter_stars()], [1, 1, 1], "one real first star")
	await _check_status(game, DONE[rank] + (STAR_SUFFIX if rank == 13 else ""), 10.0)
	if rank == 13:
		_assert_equal(game.player_orders.annex_header.text, "CONTRACT 14 · 3:00 left · RANK 13", "card still shows the successor")
	_dispose(game)


func _later(scenario: String) -> void:
	var game := _ranked(0)
	_arm(game, 264)
	game._advance_contracts(0.1)
	_assert_equal(game.contract_signable(), "salvage", "successor blocked at completion")
	await _check_status(game, DONE[1], 10.0)
	# The contract clock alone does not decay status lifetime.
	game.status_message_left = 4.25
	_stock(game, 500, 200)
	var prefix := "SELECT"
	match scenario:
		"expired":
			game.status_message_left = 0.0
		"tool change", "Cook after tool change":
			game.set_tool("generator")
			prefix = "GENERATOR"
			var feedback := "CHARGE NODE: adds 7 power for food and life support (18 salvage)."
			await _check_status(game, feedback, 4.0, prefix)
			if scenario == "Cook after tool change":
				_queue_food(game)
				await _check_status(game, feedback, 4.0, prefix)
		"same text":
			# An unrelated write of even identical text breaks ownership.
			game.status_message = DONE[1]
		"Cook":
			_queue_food(game)
			await _check_status(game, DONE[1], 4.25)
	_assert_true(game.contract_auto, "still armed")
	var serial := game._status_message_serial
	if scenario == "manual":
		_assert_true(game.sign_contract(), "manual sign succeeds")
	else:
		game._advance_contracts(0.1)
	_assert_equal(_contracts_state(game), [1, true, 0.0, true], "contract two running")
	_assert_equal([game.food_system.salvage, game.food_system.meals], [240, 180], "successor paid once")
	if scenario in ["delayed", "Cook"]:
		_assert_equal(game._status_message_serial, serial, "AUTO-SIGN did not rewrite the message")
		await _check_status(game, DONE[1], 4.25)
	else:
		await _check_status(game, SIGNED_2, 6.0, prefix)
	_dispose(game)


func _queue_food(game: VaultGame) -> void:
	# Remove the crew kits' food chain and create a shortage, then let the Cook place it.
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
			game.buildings.erase(building)
			building.free()
	_regrid(game)
	game.food_system.meals = 0
	game.food_system.raw_food = 0
	game.residents[0].needs.food = 1.0
	var before := game.buildings.size()
	var serial := game._status_message_serial
	game._advance_cook_auto_food(10.0)
	_assert_true(game.buildings.size() > before and game.cook_auto_episode_used, "Cook actually placed blueprints")
	_assert_true(game._status_message_serial > serial, "placement restored through the status setter")
	# Clear the blueprint and hunger gates without writing player feedback.
	for building: VaultBuilding in game.buildings.slice(before):
		building.complete = true
	_regrid(game)
	_calm(game)
	_stock(game, 500, 200)


func _idle_sign() -> void:
	var game := _ranked(0)
	_stock(game, 500, 200)
	_assert_true(game.set_contract_auto(true), "idle AUTO-SIGN armed")
	game._advance_contracts(0.1)
	_assert_equal(_contracts_state(game), [0, true, 0.0, true], "first contract running")
	await _check_status(game, "CONTRACT 1 signed: 200 salvage, 20 meals, back in 4:00.", 6.0)
	_dispose(game)


func _unrecorded(failure: String) -> void:
	var game := _ranked(12)
	game._record_progress(true)
	var store := _store(game)
	store.reset_counts()
	if failure == "disabled":
		game.records_path = ""
	else:
		store.fail_step = "promote"
	_arm(game)
	game._advance_contracts(0.1)
	_assert_equal([store.attempts.size(), store.written.size()], [0 if failure == "disabled" else 1, 0], "no publication")
	_assert_equal(int(store.get_record(WING).best_rank), 12, "prior rank intact")
	_assert_equal(_contracts_state(game), [13, true, 0.0, true], "normal chain")
	await _check_status(game, DONE[13], 10.0)
	_dispose(game)


func _replay(rollback: bool) -> void:
	var game := _ranked(12)
	game._record_progress(true)
	_arm(game)
	_assert_true(game.start_away_catchup(2, 3600), "start replay")
	game._run_away_tick()
	_assert_true(game.away_active() and game.contract_active, "successor signed during replay")
	_assert_equal(game.status_message, "CONTRACT 14 signed: 3720 salvage, 20 meals, back in 3:00.", "away keeps the signed confirmation")
	_assert_equal(game.status_message_left, 6.0, "away signing lifetime")
	_assert_equal([game._away_report.contracts, game._away_report.contract_salvage], [[13], 3720], "provisional completion and spending")
	if rollback:
		game.residents[0].alive = false
	game._run_away_tick()
	_assert_false(game.away_active(), "settled")
	# Full two-tick reports and WELCOME BACK rows from df932cab.
	var expected := {
		"away_seconds": 3600, "credited_ticks": 2, "ran_ticks": 2, "capped": false, "day_from": 8, "day_to": 8,
		"meals_delta": -20, "salvage_delta": -3720, "claims": [], "claimed_salvage": 0, "feasts": 0,
		"reclaimed_salvage": 0, "expansion_stage": -1, "expansion_meals": 0, "annex_salvage": 0,
		"deep_wing_salvage": 0, "annex_opened": false, "fabricated_parts": 0, "contract_salvage": 3720,
		"fabricator_salvage": 0, "auto_fitted": 0, "recruits": [], "contracts": [13], "charter_star": true,
		"fabricator_unlocked_away": true, "lowest_mood": 99, "lowest_name": "Bo", "all_steady": true,
		"stop": "", "stop_name": "", "stop_value": 0, "rolled_back": false, "overtime_seconds": 0, "overtime_salvage": 0,
	}
	var rows := [
		["The crew held the vault steady.", "lead"],
		["Contracts done · 13 · rank 13 VAULT PRIME ★9 · Fabricator unlocked · CHARTER STAR", "reward"],
		["3720 salvage spent on contracts", "muted"],
	]
	if rollback:
		expected.merge({
			"rolled_back": true, "meals_delta": 0, "salvage_delta": 0, "contract_salvage": 0, "contracts": [],
			"charter_star": false, "fabricator_unlocked_away": false, "lowest_mood": 100, "lowest_name": "Ari",
		}, true)
		rows = [["The crew held the vault steady. Nothing changed.", "lead"]]
	_assert_equal(game._away_report, expected, "unchanged away report")
	_assert_equal(game.player_orders.away_summary(game._away_report), rows, "unchanged return card")
	var expected_texts := [rows[0][0]]
	if not rollback:
		var font := game.player_orders.away_lines[1].get_theme_font("font")
		var compact := font.get_string_size(rows[1][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > 466
		expected_texts.append("13 · rank 13 · Fabricator unlocked · CHARTER STAR" if compact else rows[1][0])
		expected_texts.append(rows[2][0])
	var visible_texts: Array[String] = []
	for line: Label in game.player_orders.away_lines:
		if line.is_visible_in_tree():
			visible_texts.append(line.text)
	_assert_equal(visible_texts, expected_texts, "visible WELCOME BACK rows")
	_assert_equal(game.contract_number(), 13 if rollback else 14, "settled contract")
	_assert_equal([game.food_system.salvage, game.food_system.meals], [16680, 580] if rollback else [12960, 560], "settled balances")
	_dispose(game)


func _transient() -> void:
	_assert_equal(SaveLoad.SAVE_VERSION, 4, "save version")
	var game := _ranked(0)
	_arm(game)
	game._advance_contracts(0.1)
	_assert_true(game._showing_contract_done_status(), "live completion")
	var snapshot := game.create_snapshot()
	var keys := [
		"map", "buildings", "residents", "food", "oxygen", "day", "breach", "wing_orders", "jobs",
		"next_building_id", "camera", "ended", "outcome", "wing_seed", "map_layout", "crew_traits",
		"day4_supply_cache", "post_seal_reclamation", "away", "keep_running", "annex", "deep_wing", "contracts",
	]
	var actual := snapshot.keys()
	keys.sort()
	actual.sort()
	_assert_equal(actual, keys, "original snapshot keys")
	_assert_equal(snapshot.contracts, {"version": 1, "done": 1, "active": true, "elapsed": 0, "auto": true}, "contract save shape")
	_assert_equal(snapshot.keep_running, {"version": 1, "seconds": 0.0}, "Keep Running save shape")
	_assert_false(JSON.stringify(snapshot).contains("contract_done_status_serial"), "no presentation serial anywhere")
	_assert_true(game.apply_snapshot(_round(snapshot)), "load saved vault")
	_assert_equal(game._contract_done_status_serial, -1, "load clears completion ownership")
	_finish_current(game)
	_assert_true(game._showing_contract_done_status(), "new completion after load")
	game._reset_keep_running()
	_assert_equal(game._contract_done_status_serial, -1, "Keep Running reset")
	_assert_true(game.apply_snapshot(_round(snapshot)), "reload to finish another contract")
	_finish_current(game)
	_assert_true(game._showing_contract_done_status(), "completion before new game")
	game.new_game()
	_assert_equal(game._contract_done_status_serial, -1, "new game clears completion ownership")
	_dispose(game)


func _widths(rank: int) -> void:
	# First publication at this rank earns the star, even for a previously unrecorded high rank.
	var game := _ranked(rank - 1)
	_arm(game)
	game._advance_contracts(0.1)
	for tool: String in ["select", "generator", "stockpile"]:
		# Vary only the prefix. set_tool() would replace the completion with tool help.
		game.active_tool = tool
		await _check_status(game, DONE[rank] + STAR_SUFFIX, 10.0, tool.to_upper())
		var label := game.player_orders.tool_status
		var size := label.get_theme_font_size("font_size")
		var width := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		_assert_equal(size, 16, "default font size")
		_assert_true(width <= label.size.x + 0.5, "%s fits at %.1f / %.1f px" % [label.text, width, label.size.x])
		print("WIDTH rank %d %s %.1f / %.1f px" % [rank, tool, width, label.size.x])
	_dispose(game)
