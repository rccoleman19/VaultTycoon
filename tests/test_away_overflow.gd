extends "res://tests/fabricator_base.gd"

# Pin the public rows separately from what the ten reusable HUD labels must show.
const INTRO := [["Your vault ran 2 days while you were away", "lead"], ["Day 20 → Day 22", "muted"]]
const LEAD := ["Vault ran 2 days · Day 20 → Day 22", "lead"]
const GAIN := ["+24 salvage", "reward"]
const LOSS := ["-3 meals", "loss"]
const INCOME := ["Reclaimers earned +4 salvage", "muted"]
const PART := ["Fabricator made +1 part", "muted"]
const FOLDED := ["Reclaimers +4 · +1 part", "muted"]
const ARRIVAL := ["Deep Wing opened · Hale moved in", "reward"]
const FUNDING := ["To Deep Wing II · 1 meal", "muted"]
const CONTRACT := ["Contracts done · 4 · rank 4 DEEP HUB", "reward"]
const CLAIM := ["MILESTONES  DAY 20 +20", "claims"]
const SUBTOTAL := ["of which milestones +20 salvage", "muted"]
const MOOD := ["Lowest mood: Bo 61", "body"]
const AIR := ["The air ran low on Day 22.", "stop"]
const ADVICE := ["Your crew needs you. Check Next.", "stop"]
const FORFEIT := ["No overtime: the crew needed you.", "hint"]
const CAP := ["Time away beyond 3 h isn't counted.", "hint"]
const OVERTIME := ["Overtime 1h 0m · Reclaimers +5 salvage", "reward"]
const IDLE := ["The crew held the vault steady. Nothing changed.", "lead"]
const PAYOFF := " · Fabricator unlocked · CHARTER STAR"
const UNLOCK_ROW := "Contracts done · 13 · rank 13 VAULT PRIME ★9" + PAYOFF
const CHAIN_ROW := "Contracts done · 12, 13, 14 · rank 14 VAULT PRIME ★10 · +1 Prime mark" + PAYOFF
const SHORT_REWARDS := {
	UNLOCK_ROW: "13 · rank 13" + PAYOFF,
	CHAIN_ROW: "12, 13, 14 · rank 14 · +1 Prime mark" + PAYOFF,
}
const STYLES := {
	"lead": [17, Color("e8eef0")], "muted": [14, Color("8faeb7")],
	"reward": [16, Color("75d4b4")], "claims": [15, Color("efc56b")],
	"body": [15, Color("c9d3d6")], "stop": [15, Color("efa35a")],
	"loss": [16, Color("efa35a")], "hint": [13, Color("8faeb7")],
}


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("ten or fewer rows keep their original layout", _test_controls)
	await _run_frame_case("unpaid stops compact only as far as needed", _test_ladder)
	await _run_frame_case("paid and missing-subtotal stops fold production", _test_no_subtotal)
	await _run_frame_case("crowded calm cards keep mood and cap", _test_calm)
	await _run_frame_case("arrival and distinct funding share the worst-case card", _test_expansion)
	await _run_frame_case("payoff tooltips and fonts reset on reuse and rollback", _test_reuse)
	await _run_frame_case("real rank 13 replay settles a crowded contract 14 stop", _test_settlement)
	_finish_suite("AWAY OVERFLOW")


func _crowded(overrides := {}) -> Dictionary:
	var report := VaultAway.empty_report()
	report.merge({
		"day_from": 20, "day_to": 22, "stop": "oxygen", "capped": true,
		"salvage_delta": 24, "meals_delta": -3, "reclaimed_salvage": 4, "fabricated_parts": 1,
		"contracts": [4], "claims": [{"title": "DAY 20", "reward": 20}], "claimed_salvage": 20,
		"lowest_name": "Bo", "lowest_mood": 61,
	}, true)
	report.merge(overrides, true)
	return report


func _arrival(overrides := {}) -> Dictionary:
	var report := _crowded({"recruits": ["Hale"], "expansion_stage": 1, "expansion_meals": 1})
	report.merge(overrides, true)
	return report


func _show(orders: PlayerOrders, report: Dictionary, summary: Array, fitted := []) -> void:
	_assert_equal(orders.away_summary(report), summary, "public summary text, styles and count")
	var expected := summary if fitted.is_empty() else fitted
	_assert_equal(orders._away_summary_lines(report, true), expected, "complete card rows before painting")
	orders._on_away_finished(report)
	await _check_layout(orders, expected)


func _check_layout(orders: PlayerOrders, expected: Array) -> void:
	await _layout()
	var view := Rect2(0, 0, 1280, 720)
	var card := orders.away_panel.get_global_rect()
	_assert_true(orders.away_panel.is_visible_in_tree() and view.encloses(card), "card inside viewport %s" % card)
	_assert_equal(orders.away_title.text, "WELCOME BACK", "settled card")
	_assert_equal(orders.away_lines.size(), 10, "original ten labels")
	_assert_true(expected.size() <= 10, "all expected rows have a slot")
	for button: Button in [orders.away_resume_button, orders.away_stay_button]:
		var rect := button.get_global_rect()
		_assert_true(button.is_visible_in_tree() and not button.disabled and rect.has_area(), button.text + " reachable")
		_assert_true(card.encloses(rect) and view.encloses(rect), button.text + " inside card and viewport")
	for i in orders.away_lines.size():
		var line := orders.away_lines[i]
		var shown := i < expected.size()
		_assert_equal(line.is_visible_in_tree(), shown, "visibility of row %d" % i)
		_assert_equal(line.has_theme_font_size_override("font_size"), shown, "font override on row %d" % i)
		if not shown:
			_assert_equal([line.text, line.tooltip_text, line.mouse_filter], ["", "", Control.MOUSE_FILTER_IGNORE], "unused slot reset")
			continue
		var content: String = expected[i][0]
		var style: Array = STYLES[expected[i][1]]
		var size: int = style[0]
		var tooltip := ""
		var font := line.get_theme_font("font")
		if content in SHORT_REWARDS:
			tooltip = content
			content = SHORT_REWARDS[content]
			while size > 13 and font.get_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > 466:
				size -= 1
		var mouse := Control.MOUSE_FILTER_IGNORE if tooltip.is_empty() else Control.MOUSE_FILTER_PASS
		_assert_equal([line.text, line.tooltip_text, line.mouse_filter], [content, tooltip, mouse], "row %d copy and tooltip" % i)
		var actual_size := line.get_theme_font_size("font_size")
		_assert_equal([actual_size, line.get_theme_color("font_color")], [size, style[1]], "style of " + content)
		var width := font.get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, actual_size).x
		_assert_true(width <= 466 and line.get_line_count() == 1, "%s on one line (%d px)" % [line.text, width])
		_assert_true(card.encloses(line.get_global_rect()), "inside card: " + content)


func _test_controls() -> void:
	var game := _running()
	var orders := game.player_orders
	await _show(orders, _crowded({"capped": false, "meals_delta": 0}),
		INTRO + [GAIN, INCOME, PART, CONTRACT, CLAIM, SUBTOTAL, AIR, ADVICE])
	var paid := _crowded({"overtime_salvage": 5, "overtime_seconds": 3600})
	await _show(orders, paid, [LEAD, GAIN, LOSS, INCOME, PART, CONTRACT, CLAIM, AIR, ADVICE, OVERTIME])
	paid.stop = ""
	await _show(orders, paid, [LEAD, GAIN, LOSS, INCOME, PART, CONTRACT, CLAIM, MOOD, OVERTIME])
	paid.merge({"expansion_stage": 2, "expansion_meals": 1}, true)
	await _show(orders, paid, [LEAD, GAIN, LOSS, INCOME, PART, FUNDING, CONTRACT, CLAIM, MOOD, OVERTIME])
	await _show(orders, _arrival({"day_to": 20, "stop": ""}),
		[["The crew held the vault steady.", "lead"], ARRIVAL, CONTRACT, INCOME, PART])
	await _show(orders, _crowded({"day_to": 20}), [INCOME, PART, ["The air ran low on Day 20.", "stop"], ADVICE, FORFEIT])
	_dispose(game)


func _test_ladder() -> void:
	var game := _running()
	var orders := game.player_orders
	# Eleven: just the intro. Twelve: the subtotal also goes. Thirteen: join production.
	var uncapped := [GAIN, LOSS, INCOME, PART, CONTRACT, CLAIM, SUBTOTAL, AIR, ADVICE]
	await _show(orders, _crowded({"capped": false}), INTRO + uncapped, [LEAD] + uncapped)
	await _show(orders, _crowded(), INTRO + uncapped + [FORFEIT],
		[LEAD, GAIN, LOSS, INCOME, PART, CONTRACT, CLAIM, AIR, ADVICE, FORFEIT])
	await _show(orders, _arrival({"reclaimed_salvage": 0}),
		INTRO + [GAIN, LOSS, PART, ARRIVAL, CONTRACT, CLAIM, SUBTOTAL, AIR, ADVICE, CAP],
		[LEAD, GAIN, LOSS, PART, ARRIVAL, CONTRACT, CLAIM, AIR, ADVICE, CAP])
	for danger: Array in [
		["oxygen", 0, AIR],
		["food", 14, ["Bo ran low on food (14) on Day 22.", "stop"]],
		["mood", 19, ["Bo ran low on mood (19) on Day 22.", "stop"]],
		["health", 59, ["Bo ran low on health (59) on Day 22.", "stop"]],
		["rest", 10, ["Bo ran low on rest (10) on Day 22.", "stop"]], # Synthetic only.
	]:
		var report := _arrival({"stop": danger[0], "stop_name": "Bo", "stop_value": danger[1]})
		await _show(orders, report,
			INTRO + [GAIN, LOSS, INCOME, PART, ARRIVAL, CONTRACT, CLAIM, SUBTOTAL, danger[2], ADVICE, FORFEIT],
			[LEAD, GAIN, LOSS, FOLDED, ARRIVAL, CONTRACT, CLAIM, danger[2], ADVICE, FORFEIT])
	_dispose(game)


func _test_no_subtotal() -> void:
	var game := _running()
	var orders := game.player_orders
	await _show(orders, _arrival({"overtime_seconds": 3600, "overtime_salvage": 5}),
		[LEAD, GAIN, LOSS, INCOME, PART, ARRIVAL, CONTRACT, CLAIM, AIR, ADVICE, OVERTIME],
		[LEAD, GAIN, LOSS, FOLDED, ARRIVAL, CONTRACT, CLAIM, AIR, ADVICE, OVERTIME])
	var gain := ["+20 salvage", "reward"]
	await _show(orders, _arrival({"salvage_delta": 20}),
		INTRO + [gain, LOSS, INCOME, PART, ARRIVAL, CONTRACT, CLAIM, AIR, ADVICE, FORFEIT],
		[LEAD, gain, LOSS, FOLDED, ARRIVAL, CONTRACT, CLAIM, AIR, ADVICE, FORFEIT])
	var spend := ["-12 salvage · 15 spent on parts", "muted"]
	var meals := ["+2 meals", "reward"]
	var fit := ["Auto-fit 1 Reclaimer Mk III", "muted"]
	await _show(orders, _arrival({"fabricated_parts": 0, "auto_fitted": 1, "salvage_delta": -12,
		"fabricator_salvage": 15, "meals_delta": 2}),
		INTRO + [meals, spend, INCOME, fit, ARRIVAL, CONTRACT, CLAIM, SUBTOTAL, AIR, ADVICE, FORFEIT],
		[LEAD, meals, spend, ["Reclaimers +4 · 1 Mk III fitted", "muted"], ARRIVAL, CONTRACT, CLAIM, AIR, ADVICE, FORFEIT])
	_dispose(game)


func _test_calm() -> void:
	var game := _running()
	var orders := game.player_orders
	var rows := [GAIN, LOSS, INCOME, PART, CONTRACT, CLAIM, SUBTOTAL, MOOD, CAP]
	await _show(orders, _crowded({"stop": ""}), INTRO + rows, [LEAD] + rows)
	var steady := ["The crew are doing well", "body"]
	await _show(orders, _arrival({"stop": "", "all_steady": true}),
		INTRO + [GAIN, LOSS, INCOME, PART, ARRIVAL, CONTRACT, CLAIM, SUBTOTAL, steady, CAP],
		[LEAD, GAIN, LOSS, INCOME, PART, ARRIVAL, CONTRACT, CLAIM, steady, CAP])
	_dispose(game)


func _test_expansion() -> void:
	var game := _running()
	var orders := game.player_orders
	# The public formatter already compacts expansion cards, including this 14-row input.
	var report := _arrival({"expansion_stage": 2, "auto_fitted": 1})
	var tail := [ARRIVAL, FUNDING, CONTRACT, CLAIM, AIR, ADVICE]
	var full := ["+24 salvage · Reclaimers +4 · +1 part · 1 Mk III fitted", "muted"]
	await _show(orders, report, [LEAD, LOSS, full] + tail + [FORFEIT])
	report.merge({"overtime_seconds": 3600, "overtime_salvage": 5}, true)
	await _show(orders, report, [LEAD, LOSS, full] + tail + [OVERTIME])
	report = _arrival({"expansion_stage": 2, "reclaimed_salvage": 0, "auto_fitted": 1})
	await _show(orders, report, [LEAD, LOSS, ["+24 salvage · +1 part · 1 Mk III fitted", "muted"]] + tail + [CAP])
	report.fabricated_parts = 0
	await _show(orders, report, [LEAD, LOSS, ["+24 salvage · 1 Mk III fitted", "muted"]] + tail + [CAP])
	report.auto_fitted = 0
	await _show(orders, report, [LEAD, GAIN, LOSS] + tail + [CAP])
	report.reclaimed_salvage = 4
	await _show(orders, report, [LEAD, LOSS, ["+24 salvage · Reclaimers +4", "muted"]] + tail + [FORFEIT])
	var spend := ["-12 salvage · 15 spent on parts", "muted"]
	var production := ["+2 meals · Reclaimers +4 · +1 part · 1 Mk III fitted", "muted"]
	report = _arrival({"expansion_stage": 2, "auto_fitted": 1, "salvage_delta": -12, "meals_delta": 2,
		"fabricator_salvage": 15, "contracts": [13], "fabricator_unlocked_away": true, "charter_star": true})
	await _show(orders, report, [LEAD, spend, production, ARRIVAL, FUNDING, [UNLOCK_ROW, "reward"], CLAIM, AIR, ADVICE, FORFEIT])
	_dispose(game)


func _test_reuse() -> void:
	var game := _running()
	var orders := game.player_orders
	var report := _arrival({"contracts": [12, 13, 14], "fabricator_unlocked_away": true, "charter_star": true})
	var contract := [CHAIN_ROW, "reward"]
	var summary := INTRO + [GAIN, LOSS, INCOME, PART, ARRIVAL, contract, CLAIM, SUBTOTAL, AIR, ADVICE, FORFEIT]
	var fitted := [LEAD, GAIN, LOSS, FOLDED, ARRIVAL, contract, CLAIM, AIR, ADVICE, FORFEIT]
	var labels := orders.away_lines.duplicate()
	await _show(orders, report, summary, fitted)
	await _show(orders, _crowded({"stop": "", "claims": [], "contracts": [], "fabricated_parts": 0}),
		INTRO + [GAIN, LOSS, INCOME, MOOD, CAP])
	report.merge({"overtime_seconds": 3600, "overtime_salvage": 5}, true)
	await _show(orders, report,
		[LEAD, GAIN, LOSS, INCOME, PART, ARRIVAL, contract, CLAIM, AIR, ADVICE, OVERTIME],
		[LEAD, GAIN, LOSS, FOLDED, ARRIVAL, contract, CLAIM, AIR, ADVICE, OVERTIME])
	report.rolled_back = true
	await _show(orders, report, [IDLE])
	_assert_equal(orders.away_subtitle.text, "You were away 0m", "no rollback payoff in subtitle")

	var star := VaultAway.empty_report()
	star.merge({"charter_star": true, "contracts": [], "rolled_back": false}, true)
	orders._on_away_finished(star)
	_assert_true(orders.away_subtitle.text.contains(" · CHARTER STAR"), "standalone star in subtitle")
	star.rolled_back = true
	orders._on_away_finished(star)
	_assert_equal(orders.away_subtitle.text, "You were away 0m", "rollback clears standalone star")
	await _check_layout(orders, [[PlayerOrders.AWAY_STEADY_TEXT, "lead"]])
	_assert_equal(orders.away_lines, labels, "same labels throughout")
	_dispose(game)


func _test_settlement() -> void:
	var game := _fab_vault(13)
	_signable_now(game)
	_assert_true(game.sign_contract(), "signed contract 14 before leaving")
	game.contract_elapsed = VaultGame.contract_duration(14) - 0.05
	_fabricator(game)
	var machine := _mk2(game)
	machine.production_progress = machine.get_reclaim_seconds() - 0.05
	game.fabricator_batch_left = 0.05
	game.fabricator_parts = 5
	_assert_true(game.set_fabricator_auto(true), "fit with the sixth part")
	game.keep_running_seconds = DayCycle.SECONDS_PER_DAY - 0.05
	_assert_equal(game.contracts_done, 13, "already at rank 13")
	_assert_true(game.start_away_catchup(4800, 14400), "start capped replay")
	game._run_away_tick()
	game.oxygen_system.oxygen = 30.0
	game._run_away_tick()
	var report := game._away_report
	_assert_false(game.away_active(), "guard settled the replay")
	_assert_equal([report.stop, report.contracts, game.contracts_done, report.auto_fitted], ["oxygen", [14], 14, 1], "settled rewards")
	var production := [
		["+11 salvage", "reward"], ["-16 meals", "loss"], ["Reclaimers earned +1 salvage", "muted"],
		["Fabricator made +1 part · 1 Mk III fitted", "muted"],
		["Contracts done · 14 · rank 14 VAULT PRIME ★10", "reward"], ["MILESTONES  HOME COMFORTS +10", "claims"],
	]
	var stop := [["The air ran low on Day 9.", "stop"], ADVICE, FORFEIT]
	var summary := [["Your vault ran 1 day while you were away", "lead"], ["Day 8 → Day 9", "muted"]] + production
	_assert_equal(game.player_orders.away_summary(report), summary + [["of which milestones +10 salvage", "muted"]] + stop,
		"real twelve-row summary")
	# Check the signal-driven paint without redrawing the report in the test.
	await _check_layout(game.player_orders, [["Vault ran 1 day · Day 8 → Day 9", "lead"]] + production + stop)
	_dispose(game)
