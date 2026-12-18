extends "res://tests/deep_wing_base.gd"

const VaultAway := preload("res://scripts/vault_away.gd")
const STEADY := ["The crew held the vault steady.", "lead"]
const IDLE := ["The crew held the vault steady. Nothing changed.", "lead"]
const EKO := ["Annex opened · Eko moved in", "reward"]
const HALE := ["Deep Wing opened · Hale moved in", "reward"]
const ADVICE := ["Your crew needs you. Check Next.", "stop"]
const NO_FUNDING := [-1, 0, 0, 0, false]
var _with_records := false


class CountingSave extends SaveLoad:
	var paths: Array[String] = []

	func save_snapshot(snapshot: Dictionary, path := DEFAULT_PATH) -> Dictionary:
		paths.append(path)
		return super.save_snapshot(snapshot, path)


class CountingRecords extends WingRecords:
	var attempts := 0

	func _write(document: Dictionary, status: int) -> bool:
		attempts += 1
		return super._write(document, status)


class CountingBest extends WingBest:
	var attempts := 0

	func _write(document: Dictionary, status: int) -> bool:
		attempts += 1
		return super._write(document, status)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("same-day Annex deliveries replace Nothing changed", _test_same_day)
	_run_case("multi-day transfers match the live vault despite trickle income", _test_live)
	_run_case("all three Deep Wing stages report actual deliveries", _test_stages)
	_run_case("single-resource debits, singular meal and no transfer", _test_one_resource)
	_run_case("Eko survives banner cleanup and only settlement writes", _test_open)
	_run_case("completed stages keep the arrival and suppress duplicate funding", _test_recruit)
	_run_case("paid projects wait for floor or air without an arrival", _test_waits)
	_run_case("rollback clears every expansion field", _test_rollback)
	_run_case("a stopped replay reports deliveries before danger and advice", _test_danger)
	_run_case("spending coverage, natural lists and warning tone", _test_spending)
	_run_case("base rows and styles without expansion", _test_base)
	await _run_frame_case("ten real labels fit crowded returns at 1280x720", _test_card)
	_finish_suite("AWAY EXPANSION")


func _funding(report: Dictionary) -> Array:
	return [report.expansion_stage, report.expansion_meals, report.annex_salvage, report.deep_wing_salvage, report.annex_opened]


func _spawn_game() -> VaultGame:
	var game := super._spawn_game()
	if _with_records:
		game.records_path = game.save_path + ".records"
		game.best_path = game.save_path + ".best"
		game.audio_prefs_path = game.save_path + ".prefs"
		game.idle_start_prefs_path = game.audio_prefs_path
		game.new_game(false, 4242)
	return game


func _stocked() -> VaultGame:
	var game := _running()
	for kind: int in [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.AIR_RECYCLER, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	_add_comforts(game)
	_regrid(game)
	game.food_system.meals = 200
	game.food_system.salvage = 400
	game.food_system.raw_food = 100
	return game


func _near_open(game: VaultGame) -> void:
	game.annex_meals = VaultGame.ANNEX_MEALS - 1
	game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1


func _deep(stage := 1) -> VaultGame:
	var game := _annex_open()
	game.food_system.salvage = 400
	for previous in range(stage - 1):
		_assert_true(game.begin_deep_wing(), "begin preceding stage")
		game.deep_wing_meals = game.deep_wing_meals_quota()
		game.deep_wing_salvage = game.deep_wing_salvage_quota()
		game._advance_deep_wing(0.1)
		_assert_equal(game.deep_wing_stage, previous + 1, "previous recruit arrived live")
	_assert_true(game.begin_deep_wing(), "begin stage %d" % stage)
	return game


func _test_same_day() -> void:
	var game := _stocked()
	_assert_equal(_funding(VaultAway.empty_report()), NO_FUNDING, "clean defaults")
	var report := game.run_away_catchup(VaultAway.ticks_for(300))
	_assert_equal(report.day_to, report.day_from, "five minutes stays within the day")
	_assert_equal(_funding(report), [0, 6, 6, 0, false], "six actual funding ticks")
	_assert_equal(game.player_orders.away_summary(report), [STEADY, ["To Annex · 6 meals · 6 salvage", "muted"]], "the short return names both deposits")
	game._advance_annex(5.0)
	_assert_equal(game.annex_meals, 7, "the next live tick funds the Annex")
	_assert_equal(_funding(game._away_report), [0, 6, 6, 0, false], "live debits do not enter the report")
	_dispose(game)


func _test_live() -> void:
	var game := _stocked()
	game.annex_meals = 2
	game.annex_salvage = 7
	var before := game.create_snapshot()
	_dispose(game)
	game = _spawn_game()
	_assert_true(game.apply_snapshot(before.duplicate(true)), "away runner loads the same starting vault")
	var live := _spawn_game()
	_assert_true(live.apply_snapshot(before.duplicate(true)), "live control loads the starting vault")
	live.step_simulation(81.0)
	var report := game.run_away_catchup(810)
	_assert_equal(report.day_to - report.day_from, 2, "two rollovers")
	_assert_equal(_funding(report), [0, live.annex_meals - 2, live.annex_salvage - 7, 0, false], "compare independent live quota changes")
	_assert_true(report.annex_salvage > -report.salvage_delta, "trickles make net stock different from transfers")
	_assert_true(["To Annex · 16 meals · 16 salvage", "muted"] in game.player_orders.away_summary(report), "multi-day funding")
	var expected := live.create_snapshot()
	var actual := game.create_snapshot()
	expected.erase("away")
	actual.erase("away")
	_assert_variants_equal(expected, actual, "all saved world fields match plain stepping")
	_dispose(live)
	_dispose(game)


func _test_stages() -> void:
	for stage in range(1, 4):
		var game := _deep(stage)
		game.deep_wing_meals = 4
		game.deep_wing_salvage = 20
		var report := game.run_away_catchup(100)
		_assert_equal(_funding(report), [stage, game.deep_wing_meals - 4, 0, game.deep_wing_salvage - 20, false], "stage %d earned only this replay's transfers" % stage)
		var target: String = ["I", "II", "III"][stage - 1]
		_assert_equal(game.player_orders.away_summary(report), [STEADY, ["To Deep Wing %s · 5 meals · 5 salvage" % target, "muted"]], "receiving stage")
		game._advance_deep_wing(2.0)
		_assert_equal(_funding(game._away_report), [stage, 5, 0, 5, false], "live stage funding is excluded")
		_dispose(game)


func _test_one_resource() -> void:
	var game := _stocked()
	game.food_system.salvage = 0
	var report := game.run_away_catchup(50)
	_assert_equal(_funding(report), [0, 1, 0, 0, false], "stock paid one meal")
	_assert_equal(game.player_orders.away_summary(report), [STEADY, ["To Annex · 1 meal", "muted"]], "singular without a zero")
	report = game.run_away_catchup(1)
	_assert_equal(game.player_orders.away_summary(report), [IDLE], "next replay has no funding tick")
	_dispose(game)
	game = _deep(3)
	game.deep_wing_meals = game.deep_wing_meals_quota()
	report = game.run_away_catchup(60)
	_assert_equal(_funding(report), [3, 0, 0, 3, false], "only salvage moved")
	_assert_equal(game.player_orders.away_summary(report), [STEADY, ["To Deep Wing III · 3 salvage", "muted"]], "no zero meals")
	_dispose(game)


func _test_open() -> void:
	_with_records = true
	var game := _stocked()
	_with_records = false
	_assert_true(game.records_enabled() and game.best_enabled(), "both record stores active")
	var best_before := FileAccess.get_file_as_bytes(game.best_path)
	_near_open(game)
	var saves := CountingSave.new()
	game.save_load.free()
	game.add_child(saves)
	game.save_load = saves
	var records := CountingRecords.new()
	var best := CountingBest.new()
	game._wing_records = records
	game._wing_best = best
	game.away_ticks_per_frame = 50
	_assert_true(game.start_away_catchup(60), "start before the final delivery")
	game._advance_away_slice()
	_assert_true(game.annex_done and game.annex_resident() != null and game.annex_welcome_left > 0, "real payoff during replay")
	_assert_equal(saves.paths, [], "nothing saved during replay")
	_assert_equal([records.attempts, best.attempts], [0, 0], "no early records or Best write")
	game._advance_away_slice()
	var report := game._away_report
	_assert_equal(_funding(report), [0, 1, 1, 0, true], "last deposits are still reported")
	_assert_equal(game.annex_welcome_left, 0.0, "settlement clears the welcome banner")
	_assert_equal(game.player_orders.away_summary(report), [STEADY, EKO, ["1 salvage spent on the Annex", "muted"]], "opening takes priority over partial funding")
	_assert_equal(saves.paths, [game.checkpoint_path, game.save_path], "only the two normal settlement writes")
	_assert_equal([records.attempts, best.attempts], [1, 0], "only the normal settled progress record")
	_assert_true(game.wing_records().get_record(4242).annex, "settlement publishes the earned Annex badge")
	_assert_equal(FileAccess.get_file_as_bytes(game.best_path), best_before, "finish Best unchanged")
	for suffix: String in ["", ".tmp", ".bak"]:
		_assert_false(FileAccess.file_exists(game.audio_prefs_path + suffix), "no prefs write " + suffix)
	for path: String in [game.records_path, game.best_path, game.audio_prefs_path]:
		_remove_test_save(path)
	var saved: Dictionary = saves.load_snapshot(game.save_path).snapshot
	_assert_equal(saved.away.keys().size(), 2, "only the existing clock state persists")
	_assert_true(VaultAway.is_valid_state(saved.away), "no report fields in saved away state")
	_dispose(game)


func _test_recruit() -> void:
	var game := _deep()
	game.deep_wing_meals = game.deep_wing_meals_quota() - 1
	game.deep_wing_salvage = game.deep_wing_salvage_quota() - 1
	var report := game.run_away_catchup(20)
	_assert_equal([game.deep_wing_meals, game.deep_wing_salvage], [0, 0], "payoff resets both counters")
	_assert_equal(_funding(report), [1, 1, 0, 1, false], "final two units survive reset")
	_assert_equal(game.player_orders.away_summary(report), [STEADY, HALE, ["1 salvage spent on the Deep Wing", "muted"]], "arrival once, no completed-stage line")
	report.expansion_stage = 2
	report.expansion_meals = 40
	report.deep_wing_salvage = 180
	report.reclaimed_salvage = 4
	_assert_equal(game.player_orders.away_summary(report), [STEADY, HALE, ["To Deep Wing II · 40 meals · 180 salvage", "muted"], ["Reclaimers earned +4 salvage", "muted"]], "hypothetical next stage directly follows recruit")
	_dispose(game)


func _test_waits() -> void:
	var game := _stocked()
	_near_open(game)
	var cells := game._annex_free_cells(9999)
	for index in range(cells.size() - 3):
		game.map_grid.paint_stockpile(cells[index])
	var report := game.run_away_catchup(50)
	_assert_true(game.annex_waiting_for_room(), "Annex quotas met with only three cells")
	_assert_equal(game.player_orders.away_summary(report), [STEADY, ["To Annex · 1 meal · 1 salvage", "muted"]], "funding without Eko")
	game.map_grid.clear_stockpile(cells[0])
	report = game.run_away_catchup(1)
	_assert_equal(_funding(report), [-1, 0, 0, 0, true], "Eko arrives without new funding")
	_assert_equal(game.player_orders.away_summary(report), [STEADY, EKO], "room opened during the new replay")
	_dispose(game)
	game = _deep()
	game.deep_wing_meals = game.deep_wing_meals_quota()
	game.deep_wing_salvage = game.deep_wing_salvage_quota() - 1
	for building: VaultBuilding in game.buildings:
		if building.kind == VaultBuilding.Kind.AIR_RECYCLER:
			building.manually_disabled = true
	_regrid(game)
	report = game.run_away_catchup(20)
	_assert_true(game.deep_wing_waiting_for_air(), "Deep Wing quotas met without air headroom")
	_assert_equal(game.player_orders.away_summary(report), [STEADY, ["To Deep Wing I · 1 salvage", "muted"]], "no premature recruit")
	_dispose(game)


func _test_rollback() -> void:
	for deep in [false, true]:
		var game := _deep() if deep else _stocked()
		if not deep:
			_near_open(game)
		game.away_ticks_per_frame = 50
		_assert_true(game.start_away_catchup(100), "start partial replay")
		game._advance_away_slice()
		_assert_equal(_funding(game._away_report), [1, 2, 0, 2, false] if deep else [0, 1, 1, 0, true], "funded before forced terminal state")
		game.ended = true
		game._advance_away_slice()
		_assert_true(game._away_report.rolled_back, "terminal state restores backup")
		_assert_equal(_funding(game._away_report), NO_FUNDING, "clear all five fields")
		_assert_equal(game.player_orders.away_summary(game._away_report), [IDLE], "rollback card unchanged")
		_dispose(game)


func _test_danger() -> void:
	var game := _stocked()
	game.away_ticks_per_frame = 50
	_assert_true(game.start_away_catchup(333), "start healthy")
	game._advance_away_slice()
	game.oxygen_system.oxygen = 30.0
	game._advance_away_slice()
	var report := game._away_report
	_assert_equal(report.stop, "oxygen", "guard stops on the next tick")
	_assert_equal(game.player_orders.away_summary(report), [
		["To Annex · 1 meal · 1 salvage", "muted"], ["The air ran low on Day 8.", "stop"], ADVICE,
	], "funding survives before the stop and its advice")
	_dispose(game)


func _report(values: Dictionary) -> Dictionary:
	var report := VaultAway.empty_report()
	report.merge({"day_from": 20, "day_to": 22, "all_steady": true}, true)
	report.merge(values, true)
	return report


func _test_spending() -> void:
	var game := _stocked()
	var orders := game.player_orders
	for example: Array in [
		[12, 0, 0, 0, "12 spent on contracts"],
		[0, 12, 0, 0, "12 spent on parts"],
		[10, 5, 0, 0, "15 spent on contracts and parts"],
		[0, 0, 12, 0, "12 spent on the Annex"],
		[0, 0, 0, 12, "12 spent on the Deep Wing"],
		[10, 0, 0, 20, "30 spent on contracts and the Deep Wing"],
		[5, 5, 2, 0, "12 spent on contracts, parts and the Annex"],
		[1, 2, 3, 6, "12 spent on contracts, parts, the Annex and the Deep Wing"],
	]:
		var report := _report({"salvage_delta": -12, "contract_salvage": example[0], "fabricator_salvage": example[1],
			"annex_salvage": example[2], "deep_wing_salvage": example[3], "expansion_stage": 2 if example[3] else 0})
		_assert_equal(orders.away_spent_note(report), example[4], "only positive spending sources")
		var row: Array = orders.away_summary(report)[2]
		_assert_equal(row[1], "muted", "covered deficit is neutral")
		_assert_true(row[0].ends_with(example[4]), "whole spending note on the net row")
		if example[3] == 6:
			_assert_equal(orders.away_summary(report)[3], ["To Deep Wing II · 9 salvage", "muted"], "later project and combined spending")
	var short := _report({"expansion_stage": 0, "salvage_delta": -13, "annex_salvage": 12})
	_assert_equal(orders.away_summary(short)[2], ["-13 salvage", "loss"], "one unexplained unit warns")
	short.salvage_delta = -12
	short.meals_delta = -1
	_assert_equal(orders.away_summary(short)[2], ["-1 meals · -12 salvage", "loss"], "meal loss still warns")
	short.meals_delta = 2
	_assert_equal(orders.away_summary(short)[3], ["-12 salvage · 12 spent on the Annex", "muted"], "meal gain and fully explained spend")
	var legacy := _report({"meals_delta": -2, "salvage_delta": -12, "contract_salvage": 8, "fabricator_salvage": 4})
	_assert_equal(orders.away_spent_note(legacy), "12 spent on contracts and parts", "meal losses do not change the helper")
	_assert_equal(orders.away_summary(legacy)[2], ["-2 meals · -12 salvage", "loss"], "the caller keeps the warning")
	legacy.merge({"meals_delta": 0, "salvage_delta": -1000000000000000000, "contract_salvage": 1000000000000000000}, true)
	_assert_equal(orders.away_summary(legacy)[2], ["-1000000000000000000 salvage · 1000000000000000004 spent on contracts and parts", "muted"], "even oversized legacy spending is unchanged")
	_dispose(game)


func _test_base() -> void:
	var game := _stocked()
	var orders := game.player_orders
	_assert_equal(orders.away_summary({}), [IDLE], "legacy idle report")
	var report := _report({"reclaimed_salvage": 4, "fabricated_parts": 1, "recruits": ["Hale"], "contracts": [4],
		"claims": [{"title": "DAY 20", "reward": 20}], "claimed_salvage": 20, "salvage_delta": 24})
	var contract := ["Contracts done · 4 · rank 4 DEEP HUB", "reward"]
	var income := ["Reclaimers earned +4 salvage", "muted"]
	var parts := ["Fabricator made +1 part", "muted"]
	_assert_equal(orders.away_summary(report), [
		["Your vault ran 2 days while you were away", "lead"], ["Day 20 → Day 22", "muted"],
		["+24 salvage", "reward"], income, parts, HALE, contract, ["MILESTONES  DAY 20 +20", "claims"],
		["of which milestones +20 salvage", "muted"], ["The crew are doing well", "body"],
	], "unpaid multi-day base card")
	var crowded := report.duplicate(true)
	crowded.merge({"meals_delta": -3, "recruits": [], "capped": true, "stop": "oxygen"}, true)
	var original := [
		["Your vault ran 2 days while you were away", "lead"], ["Day 20 → Day 22", "muted"],
		["+24 salvage", "reward"], ["-3 meals", "loss"], ["Reclaimers earned +4 salvage", "muted"],
		["Fabricator made +1 part", "muted"], ["Contracts done · 4 · rank 4 DEEP HUB", "reward"],
		["MILESTONES  DAY 20 +20", "claims"], ["of which milestones +20 salvage", "muted"],
		["The air ran low on Day 22.", "stop"], ADVICE, ["No overtime: the crew needed you.", "hint"],
	]
	_assert_equal(orders.away_summary(crowded), original, "all twelve legacy rows survive even beyond the label budget")
	crowded.merge({"recruits": ["Hale"], "expansion_stage": 1, "expansion_meals": 1}, true)
	original.insert(6, HALE)
	_assert_equal(orders.away_summary(crowded), original, "funding suppressed by a recruit does not trigger compaction")
	crowded.overtime_salvage = 5
	crowded.overtime_seconds = 3600
	_assert_equal(orders.away_summary(crowded), [
		["Vault ran 2 days · Day 20 → Day 22", "lead"], ["+24 salvage", "reward"], ["-3 meals", "loss"],
		income, parts, HALE, contract, ["MILESTONES  DAY 20 +20", "claims"],
		["The air ran low on Day 22.", "stop"], ADVICE, ["Overtime 1h 0m · Reclaimers +5 salvage", "reward"],
	], "legacy paid intro and no production folding when the arrival replaces funding")
	report.day_to = 20
	_assert_equal(orders.away_summary(report), [STEADY, HALE, contract, income, parts], "short base order")
	report.stop = "oxygen"
	_assert_equal(orders.away_summary(report), [income, parts, ["The air ran low on Day 20.", "stop"], ADVICE], "same-day base stop")
	report.expansion_stage = 1
	_assert_equal(orders.away_summary(report), [income, parts, ["The air ran low on Day 20.", "stop"], ADVICE], "stage alone is not funding")
	report.rolled_back = true
	report.annex_opened = true
	_assert_equal(orders.away_summary(report), [IDLE], "rollback ignores even stale arrivals")
	_dispose(game)


func _fits(orders: PlayerOrders, report: Dictionary) -> void:
	var rows := orders.away_summary(report)
	_assert_true(rows.size() <= 10, "fits ten lines: %s" % str(rows))
	orders._on_away_finished(report)
	await _layout()
	var shown := 0
	for label: Label in orders.away_lines:
		if label.visible:
			_assert_equal(label.text, rows[shown][0], "label matches the summary")
			var width := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
			_assert_true(width <= 466 and label.get_line_count() == 1, "%s is one row (%d px)" % [label.text, width])
			shown += 1
	_assert_equal(shown, rows.size(), "every row rendered")
	_assert_true(Rect2(0, 0, 1280, 720).encloses(orders.away_panel.get_global_rect()), "whole panel on screen")


func _test_card() -> void:
	var game := _stocked()
	var orders := game.player_orders
	var report := _report({"capped": true, "meals_delta": 10, "salvage_delta": -12, "expansion_stage": 2, "deep_wing_salvage": 180,
		"expansion_meals": 40, "reclaimed_salvage": 4, "fabricated_parts": 2, "auto_fitted": 1,
		"claims": [{"title": "DAY 20", "reward": 20}], "claimed_salvage": 20})
	var funding := ["To Deep Wing II · 40 meals · 180 salvage", "muted"]
	var claims := ["MILESTONES  DAY 20 +20", "claims"]
	var intro := ["Vault ran 2 days · Day 20 → Day 22", "lead"]
	var gain := ["+10 meals", "reward"]
	var spend := ["-12 salvage · 180 spent on the Deep Wing", "muted"]
	var income := ["Reclaimers earned +4 salvage", "muted"]
	var parts := ["Fabricator made +2 parts · 1 Mk III fitted", "muted"]
	var subtotal := ["of which milestones +20 salvage", "muted"]
	var steady := ["The crew are doing well", "body"]
	var cap := ["Time away beyond 3 h isn't counted.", "hint"]
	# Active Deep Wing, before contracts or fabrication unlock.
	var wing := report.duplicate(true)
	wing.merge({"fabricated_parts": 0, "auto_fitted": 0}, true)
	_assert_equal(orders.away_summary(wing), [
		["Your vault ran 2 days while you were away", "lead"], ["Day 20 → Day 22", "muted"],
		gain, spend, income, funding, claims, subtotal, steady, cap,
	], "exactly ten rows still get both intro lines")
	await _fits(orders, wing)
	wing.stop = "oxygen"
	_assert_equal(orders.away_summary(wing), [
		intro, gain, spend, income, funding, claims, subtotal, ["The air ran low on Day 22.", "stop"],
		ADVICE, ["No overtime: the crew needed you.", "hint"],
	], "on a crowded wing stop the intro alone makes room")
	await _fits(orders, wing)
	# Synthetic combinations exercise the remaining reductions.
	var rows := orders.away_summary(report)
	_assert_equal(rows, [intro, gain, spend, income, parts, funding, claims, subtotal, steady, cap], "compact intro before cutting the subtotal")
	await _fits(orders, report)
	report.recruits = ["Hale"]
	rows = orders.away_summary(report)
	_assert_equal(rows, [intro, gain, spend, income, parts, HALE, funding, claims, steady, cap], "next drop only the subtotal")
	await _fits(orders, report)
	report.merge({"day_from": 9998, "day_to": 10010, "contracts": [3, 4], "reclaimed_salvage": 444444,
		"fabricated_parts": 99, "auto_fitted": 11, "meals_delta": -1234, "salvage_delta": 999999,
		"away_seconds": 86400, "capped": true, "overtime_seconds": 32400, "overtime_salvage": 999999}, true)
	var long_intro := ["Vault ran 12 days · Day 9998 → Day 10010", "lead"]
	var contract := ["Contracts done · 3, 4 · rank 4 DEEP HUB", "reward"]
	var overtime := ["Overtime 9h 0m max · Reclaimers +999999 salvage", "reward"]
	var danger := ["The air ran low on Day 10010.", "stop"]
	for stop: String in ["", "oxygen"]:
		report.stop = stop
		rows = orders.away_summary(report)
		if stop.is_empty():
			_assert_equal(rows, [
				long_intro, ["+999999 salvage", "reward"], ["-1234 meals", "loss"],
				["Reclaimers +444444 · +99 parts · 11 Mk III fitted", "muted"],
				HALE, funding, contract, claims, steady, overtime,
			], "fold production first, retaining the separate gain and loss")
		else:
			_assert_equal(rows, [
				long_intro, ["-1234 meals", "loss"],
				["+999999 salvage · Reclaimers +444444 · +99 parts · 11 Mk III fitted", "muted"],
				HALE, funding, contract, claims, danger, ADVICE, overtime,
			], "only the positive delta folds into production when both danger rows need space")
		await _fits(orders, report)
	report.overtime_salvage = 0
	report.annex_opened = true
	report.meals_delta = 8
	report.salvage_delta = -99999
	report.contract_salvage = 99000
	report.fabricator_salvage = 9999
	report.annex_salvage = 12
	rows = orders.away_summary(report)
	_assert_equal(rows, [
		long_intro, ["-99999 salvage · 109191 to contracts, parts, Annex, Deep Wing", "muted"],
		["+8 meals · Reclaimers +444444 · +99 parts · 11 Mk III fitted", "muted"],
		HALE, EKO, contract, claims, danger, ADVICE, ["No overtime: the crew needed you.", "hint"],
	], "shortened spending preserves units, all sources and the arrival on a crowded stop")
	await _fits(orders, report)
	report.salvage_delta = -1000000000000000000
	report.contract_salvage = 1000000000000000000
	_assert_equal(orders.away_summary(report)[1], ["-1000000000000000000 salvage · 1000000000000010191 spent", "muted"], "both totals still fit at 19 digits")
	await _fits(orders, report)
	orders._close_away_card(false)
	_dispose(game)
