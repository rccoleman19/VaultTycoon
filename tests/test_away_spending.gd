extends "res://tests/fabricator_base.gd"

# All vaults use the runner's PrivateSave.apply before entering the tree.
const IDLE := ["The crew held the vault steady. Nothing changed.", "lead"]
const STEADY := ["The crew held the vault steady.", "lead"]
const SIGN := ["2600 salvage spent on contracts", "muted"]
const BATCH := ["15 salvage spent on the Fabricator", "muted"]
const BOTH := ["Salvage spent · Contracts 600 · Fabricator 15", "muted"]
const EKO := ["Annex opened · Eko moved in", "reward"]
const HALE := ["Deep Wing opened · Hale moved in", "reward"]
const INTRO := [["Your vault ran 2 days while you were away", "lead"], ["Day 20 → Day 22", "muted"]]
const LEAD := ["Vault ran 2 days · Day 20 → Day 22", "lead"]
const MOOD := ["The crew are doing well", "body"]
const AIR := ["The air ran low on Day 22.", "stop"]
const ADVICE := ["Your crew needs you. Check Next.", "stop"]
const CLAIM := ["MILESTONES  DAY 20 +20", "claims"]
const PAYOFF := "Contracts done · 13 · rank 13 VAULT PRIME ★9 · Fabricator unlocked · CHARTER STAR"
const STYLES := {
	"lead": [17, Color("e8eef0")], "muted": [14, Color("8faeb7")],
	"reward": [16, Color("75d4b4")], "claims": [15, Color("efc56b")],
	"body": [15, Color("c9d3d6")], "stop": [15, Color("efa35a")],
	"loss": [16, Color("efa35a")], "hint": [13, Color("8faeb7")],
}


class CountingSave extends SaveLoad:
	var writes := 0

	func save_snapshot(snapshot: Dictionary, path := DEFAULT_PATH) -> Dictionary:
		writes += 1
		return super.save_snapshot(snapshot, path)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("discounted signing, replay parity and pure summaries", _test_sign)
	_run_case("batch starts, prepaid finishes and stored parts", _test_fabrication)
	_run_case("same-day stops before and after payment", _test_stops)
	_run_case("sync and sliced rollback ignore stale spending", _test_rollbacks)
	_run_case("itemization and visible or hidden expansion funding", _test_sources)
	_run_case("net changes and warning styles", _test_deltas)
	await _run_frame_case("full cards preserve rewards, warnings and controls", _test_crowded)
	await _run_frame_case("subtitle shortening and reuse", _test_subtitle)
	await _run_frame_case("receipt width fallbacks keep every digit", _test_width)
	_finish_suite("AWAY SPENDING")


func _visible(orders: PlayerOrders) -> Array:
	var texts := []
	for label: Label in orders.away_lines:
		if label.visible:
			texts.append(label.text)
	return texts


func _check(orders: PlayerOrders, report: Dictionary, summary: Array, fitted := [], subtitle := "You were away 0m") -> void:
	var before := report.duplicate(true)
	_assert_equal(orders.away_summary(report), summary, "public summary")
	var rows := summary if fitted.is_empty() else fitted
	_assert_equal(orders._away_summary_lines(report, true), rows, "fitted rows")
	_assert_equal(report, before, "summaries leave the settled report intact")
	orders._on_away_finished(report)
	_assert_equal(report, before, "paint leaves the settled report intact")
	_assert_equal(orders.away_subtitle.text, subtitle, "duration, standalone star and receipt")
	_assert_equal(orders.away_lines.size(), 10, "fixed pool")
	_assert_equal(_visible(orders).size(), rows.size(), "no extra or missing labels")
	for i in rows.size():
		var label := orders.away_lines[i]
		var text: String = rows[i][0]
		var style: Array = STYLES[rows[i][1]]
		if text == PAYOFF:
			_assert_equal(label.tooltip_text, PAYOFF, "full rank-13 payoff")
			text = "13 · rank 13 · Fabricator unlocked · CHARTER STAR"
		else:
			_assert_equal(label.get_theme_font_size("font_size"), style[0], text)
		_assert_equal([label.visible, label.text, label.get_theme_color("font_color")], [true, text, style[1]], "painted row %d" % i)


func _signer() -> VaultGame:
	var game := _prime(13, 0, 3)
	_signable_now(game)
	game.contract_auto = true
	return game


func _test_sign() -> void:
	var game := _signer()
	var save := CountingSave.new()
	game.save_load.free()
	game.add_child(save)
	game.save_load = save
	var report := game.run_away_catchup(10)
	_assert_equal([game.contract_active, report.contracts, report.contract_salvage], [true, [], 2600], "BROKER 3 signed contract 14 at a discount")
	_assert_equal(_visible(game.player_orders), [STEADY[0], SIGN[0]], "signal-driven sign-only card")
	var before := game.create_snapshot().duplicate(true)
	_assert_equal(save.writes, 2, "normal settlement")
	for repeat in 3:
		_check(game.player_orders, report, [STEADY, SIGN])
	_assert_variants_equal(before, game.create_snapshot(), "no snapshot changes")
	_assert_equal(save.writes, 2, "no presentation writes")
	var other := _signer()
	other.away_ticks_per_frame = 3
	_assert_true(other.start_away_catchup(10), "start sliced replay")
	while other.away_active():
		other._advance_away_slice()
	_assert_equal(other._away_report, report, "same simulation result")
	_assert_equal(_visible(other.player_orders), _visible(game.player_orders), "same painted rows")
	_assert_equal(other.player_orders.away_subtitle.text, game.player_orders.away_subtitle.text, "same subtitle")
	_assert_variants_equal(before, other.create_snapshot(), "sliced settlement matches sync")
	game.prime_broker = 0
	_check(game.player_orders, report, [STEADY, SIGN])
	_dispose(game)
	_dispose(other)


func _test_fabrication() -> void:
	var game := _fab_vault(13, 500)
	_fabricator(game)
	_mk2(game)
	var report := game.run_away_catchup(1)
	_assert_equal([report.fabricator_salvage, report.fabricated_parts], [15, 0], "paid at batch start")
	_check(game.player_orders, report, [STEADY, BATCH])
	game.fabricator_batch_left = 0.05
	game.food_system.salvage = 0
	report = game.run_away_catchup(1)
	_assert_equal([report.fabricator_salvage, report.fabricated_parts], [0, 1], "already paid")
	_check(game.player_orders, report, [STEADY, ["Fabricator made +1 part", "muted"]])
	game.fabricator_parts = 6
	game.fabricator_auto = true
	report = game.run_away_catchup(1)
	_assert_equal([report.fabricator_salvage, report.auto_fitted], [0, 1], "fit from stock")
	_check(game.player_orders, report, [STEADY, ["Auto-fit 1 Reclaimer Mk III", "muted"]])
	_dispose(game)


func _test_stops() -> void:
	var stop := [["The air ran low on Day 8.", "stop"], ADVICE]
	var game := _signer()
	game.oxygen_system.oxygen = 30.0
	var report := game.run_away_catchup(10)
	_assert_equal([report.ran_ticks, report.contract_salvage], [0, 0], "stopped before signing")
	_check(game.player_orders, report, stop)
	_dispose(game)
	game = _signer()
	game.away_ticks_per_frame = 1
	_assert_true(game.start_away_catchup(10), "start healthy")
	game._advance_away_slice()
	game.oxygen_system.oxygen = 30.0
	game._advance_away_slice()
	_assert_false(game.away_active(), "settled after signing")
	_check(game.player_orders, game._away_report, [SIGN] + stop)
	_check(game.player_orders, {"day_from": 8, "day_to": 8, "stop": "oxygen", "annex_salvage": 1},
		[["1 salvage spent on the Annex", "muted"]] + stop)
	_dispose(game)


func _test_rollbacks() -> void:
	for sliced: bool in [false, true]:
		var game := _signer()
		game.keep_running_seconds = DayCycle.SECONDS_PER_DAY - 0.05
		game.away_progress.connect(func(ran: int, _total: int, _day: int) -> void:
			if ran == 1 and not game._away_report.rolled_back:
				_assert_equal(game._away_report.contract_salvage, 2600, "provisional debit")
				game.residents[0].alive = false)
		var report: Dictionary
		if sliced:
			game.away_ticks_per_frame = 1
			_assert_true(game.start_away_catchup(10), "sliced rollback")
			game._advance_away_slice()
			report = game._away_report.duplicate(true)
		else:
			report = game.run_away_catchup(10)
		_assert_true(report.rolled_back, "replay rolled back")
		_assert_equal(_visible(game.player_orders), [IDLE[0]], "rollback signal")
		report.merge({"contract_salvage": 2600, "fabricator_salvage": 15, "annex_salvage": 1,
			"deep_wing_salvage": 2, "charter_star": true}, true)
		_check(game.player_orders, report, [IDLE])
		_dispose(game)


func _test_sources() -> void:
	var game := _running()
	var orders := game.player_orders
	var report := {"contract_salvage": 600, "fabricator_salvage": 15}
	_check(orders, report, [STEADY, BOTH])
	report.merge({"annex_salvage": 1, "deep_wing_salvage": 2})
	_check(orders, report, [STEADY, ["Salvage spent · Contracts 600 · Fabricator 15 · Annex 1 · Deep Wing 2", "muted"]])
	report.fabricator_salvage = 0
	_check(orders, report, [STEADY, ["Salvage spent · Contracts 600 · Annex 1 · Deep Wing 2", "muted"]])
	report.contract_salvage = 0
	_check(orders, report, [STEADY, ["Salvage spent · Annex 1 · Deep Wing 2", "muted"]])
	for stage in [0, 1]:
		var funding := ["To Annex · 1 salvage" if stage == 0 else "To Deep Wing I · 1 salvage", "muted"]
		var key := "annex_salvage" if stage == 0 else "deep_wing_salvage"
		report = {"expansion_stage": stage}
		report[key] = 1
		_check(orders, report, [STEADY, funding])
		report.merge({"contract_salvage": 600, "fabricator_salvage": 15})
		_check(orders, report, [STEADY, funding, BOTH])
		report.contract_salvage = 0
		report.fabricator_salvage = 0
		if stage == 0:
			report.annex_opened = true
			_check(orders, report, [STEADY, EKO, ["1 salvage spent on the Annex", "muted"]])
		else:
			report.recruits = ["Hale"]
			_check(orders, report, [STEADY, HALE, ["1 salvage spent on the Deep Wing", "muted"]])
	_check(orders, {"contracts": [4], "salvage_delta": -440}, [STEADY, ["Contracts done · 4 · rank 4 DEEP HUB", "reward"]])
	_dispose(game)


func _test_deltas() -> void:
	var game := _running()
	var orders := game.player_orders
	var report := {"day_from": 20, "day_to": 22, "all_steady": true, "contract_salvage": 1400}
	var receipt := ["1400 salvage spent on contracts", "muted"]
	_check(orders, report, INTRO + [receipt, MOOD])
	report.salvage_delta = 10
	_check(orders, report, INTRO + [["+10 salvage", "reward"], receipt, MOOD])
	report.salvage_delta = -1262
	_check(orders, report, INTRO + [["-1262 salvage · 1400 spent on contracts", "muted"], MOOD])
	report.salvage_delta = -1401
	_check(orders, report, INTRO + [["-1401 salvage", "loss"], receipt, MOOD])
	report.meals_delta = -5
	report.salvage_delta = -1262
	_check(orders, report, INTRO + [["-5 meals · -1262 salvage", "loss"], receipt, MOOD])
	report.salvage_delta = 0
	_check(orders, report, INTRO + [["-5 meals", "loss"], receipt, MOOD])
	# Exactly one free slot. Preserve the two-line intro and the milestone subtotal.
	report.merge({"meals_delta": 0, "reclaimed_salvage": 4, "fabricated_parts": 1, "contracts": [4],
		"claims": [{"title": "DAY 20", "reward": 20}], "claimed_salvage": 20, "capped": true}, true)
	_check(orders, report, INTRO + [["Reclaimers earned +4 salvage", "muted"], ["Fabricator made +1 part", "muted"],
		["Contracts done · 4 · rank 4 DEEP HUB", "reward"], receipt, CLAIM, ["of which milestones +20 salvage", "muted"],
		MOOD, ["Time away beyond 3 h isn't counted.", "hint"]])
	_dispose(game)


func _crowded() -> Dictionary:
	return {
		"day_from": 20, "day_to": 22, "away_seconds": 28800, "stop": "oxygen", "capped": true,
		"salvage_delta": 24, "meals_delta": -3, "reclaimed_salvage": 4, "fabricated_parts": 1,
		"recruits": ["Hale"], "expansion_stage": 2, "expansion_meals": 1,
		"contracts": [13], "charter_star": true, "fabricator_unlocked_away": true,
		"claims": [{"title": "DAY 20", "reward": 20}], "claimed_salvage": 20,
	}


func _fits_card(orders: PlayerOrders) -> void:
	await _layout()
	var card := orders.away_panel.get_global_rect()
	_assert_true(Rect2(0, 0, 1280, 720).encloses(card), "whole card on screen")
	_assert_equal(orders.away_subtitle.get_theme_font_size("font_size"), 14, "subtitle font size")
	for label: Label in [orders.away_subtitle] + orders.away_lines:
		if label.is_visible_in_tree():
			var size := label.get_theme_font_size("font_size")
			var width := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			_assert_true(width <= 466 and label.get_line_count() == 1, "%s fits (%d px)" % [label.text, width])
	for button: Button in [orders.away_resume_button, orders.away_stay_button]:
		var rect := button.get_global_rect()
		_assert_true(button.is_visible_in_tree() and not button.disabled and rect.has_area() and card.encloses(rect), button.text)


func _test_crowded() -> void:
	var game := _running()
	var orders := game.player_orders
	var report := _crowded()
	var rows := [LEAD, ["-3 meals", "loss"], ["+24 salvage · Reclaimers +4 · +1 part", "muted"],
		HALE, ["To Deep Wing II · 1 meal", "muted"], [PAYOFF, "reward"], CLAIM, AIR, ADVICE,
		["No overtime: the crew needed you.", "hint"]]
	_check(orders, report, rows, rows, "You were away 8h 0m")
	await _fits_card(orders)
	report.merge({"contract_salvage": 600, "fabricator_salvage": 15, "deep_wing_salvage": 9,
		"overtime_seconds": 3600, "overtime_salvage": 5})
	rows[4] = ["To Deep Wing II · 1 meal · 9 salvage", "muted"]
	rows[9] = ["Overtime 1h 0m · Reclaimers +5 salvage", "reward"]
	_check(orders, report, rows.slice(0, 6) + [BOTH] + rows.slice(6), rows, "You were away 8h 0m · 615 salvage spent")
	await _fits_card(orders)
	# Without an expansion row the public summary keeps the long intro and subtotal.
	report = _crowded()
	report.merge({"recruits": [], "expansion_stage": -1, "expansion_meals": 0, "fabricator_salvage": 15}, true)
	var production := [["+24 salvage", "reward"], ["-3 meals", "loss"], ["Reclaimers earned +4 salvage", "muted"],
		["Fabricator made +1 part", "muted"], [PAYOFF, "reward"]]
	var tail := [AIR, ADVICE, ["No overtime: the crew needed you.", "hint"]]
	_check(orders, report, INTRO + production + [BATCH, CLAIM, ["of which milestones +20 salvage", "muted"]] + tail,
		[LEAD] + production + [CLAIM] + tail, "You were away 8h 0m · 15 salvage spent")
	await _fits_card(orders)
	_dispose(game)


func _test_subtitle() -> void:
	var game := _running()
	var orders := game.player_orders
	var pool := orders.away_lines.duplicate()
	var controls := [orders.away_subtitle, orders.away_resume_button, orders.away_stay_button]
	var report := _crowded()
	report.merge({"contracts": [], "fabricator_unlocked_away": false, "contract_salvage": 600, "fabricator_salvage": 15}, true)
	var rows := [LEAD, ["+24 salvage", "reward"], ["-3 meals", "loss"], ["Reclaimers +4 · +1 part", "muted"],
		HALE, ["To Deep Wing II · 1 meal", "muted"], CLAIM, AIR, ADVICE, ["No overtime: the crew needed you.", "hint"]]
	for repeat in 2:
		_check(orders, report, rows.slice(0, 6) + [BOTH] + rows.slice(6), rows, "You were away 8h 0m · CHARTER STAR · 615 salvage spent")
		await _fits_card(orders)
	report.contract_salvage = 1234567890123456774
	var summary := rows.slice(0, 6) + [["Salvage spent · Contracts 1234567890123456774 · Fabricator 15", "muted"]] + rows.slice(6)
	_check(orders, report, summary, rows, "Away 8h 0m · CHARTER STAR · 1234567890123456789 salvage spent")
	await _fits_card(orders)
	report.away_seconds = 999 * 86400 + 23 * 3600
	_check(orders, report, summary, rows, "Away 999d 23h · CHARTER STAR · 1234567890123456789 salv. spent")
	await _fits_card(orders)
	_check(orders, {}, [IDLE])
	orders._on_away_finished(report)
	report.rolled_back = true
	_check(orders, report, [IDLE], [], "You were away 999d 23h")
	_assert_equal(orders.away_lines, pool, "same ten labels")
	_assert_equal([orders.away_subtitle, orders.away_resume_button, orders.away_stay_button], controls, "same subtitle and buttons")
	_assert_equal([orders.away_resume_button.text, orders.away_stay_button.text], ["RESUME VAULT", "STAY PAUSED"], "same actions")
	await _fits_card(orders)
	_dispose(game)


func _test_width() -> void:
	var game := _running()
	var orders := game.player_orders
	var report := {"contract_salvage": 1234567890123456771, "fabricator_salvage": 15, "annex_salvage": 1, "deep_wing_salvage": 2}
	_check(orders, report, [STEADY, ["1234567890123456789 salvage spent", "muted"]])
	await _fits_card(orders)
	# Even a 19-digit total normally fits. Exercise the final fallback in the actual label font.
	var label := orders.away_lines[1]
	var wide := FontVariation.new()
	wide.base_font = label.get_theme_font("font")
	wide.spacing_glyph = 7
	label.add_theme_font_override("font", wide)
	_assert_true(wide.get_string_size("1234567890123456789 salvage spent", HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > 466, "full unit exceeds width")
	_check(orders, report, [STEADY, ["1234567890123456789 salv. spent", "muted"]])
	await _fits_card(orders)
	_dispose(game)
