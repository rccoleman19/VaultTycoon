extends "res://tests/test_contracts_ui.gd"

# Reuse the real SIGN click, ten-crew wing, Mk II and roster scrolling fixtures.
const FIT_CONTRACTS := [1, 4, 5, 7, 10, 13, 14, 999]
const IDLE_RECTS := [Rect2(983, 154, 284, 18), Rect2(983, 174, 284, 8), Rect2(983, 184, 284, 32), Rect2(983, 218, 284, 17)]
# Literal expectations independent of the rank tables. Only four contracts vary with charter.
const COPY := {
	1: "Earn rank 1 · +10 mood · +1 Reclaimer slot",
	2: "Earn rank 2 · +10 mood · +1 Reclaimer slot",
	3: "Earn rank 3 · +10 mood · +1 Reclaimer slot",
	4: "Earn rank 4 · +10 mood · +1 Reclaimer slot",
	5: "Earn rank 5 · +10 mood · +1 Prime mark",
	6: "Earn rank 6 · +10 mood · +1 Prime mark",
	7: "Earn rank 7 · +10 mood · QUICK TURN 5:00",
	8: "Earn rank 8 · +10 mood · +1 Prime mark",
	9: "Earn rank 9 · +10 mood · +1 Prime mark",
	10: "Earn rank 10 · +10 mood · QUICK TURN 4:00",
	11: "Earn rank 11 · +10 mood · +1 Prime mark",
	12: "Earn rank 12 · +10 mood · +1 Prime mark",
	13: "Earn rank 13 · +10 mood · QUICK TURN 3:00",
	14: "Earn rank 14 · +10 mood · VAULT PRIME ★10",
	15: "Earn rank 15 · +10 mood · VAULT PRIME ★11",
	999: "Earn rank 999 · +10 mood · VAULT PRIME ★995",
}
const CHARTER_COPY := [
	{},
	{
		5: "Earn rank 5 · +10 mood · +2 Prime marks",
		12: "Earn rank 12 · +10 mood · VAULT PRIME ★8",
	},
	{
		5: "Earn rank 5 · +10 mood · +3 Prime marks",
		11: "Earn rank 11 · +10 mood · VAULT PRIME ★7",
		12: "Earn rank 12 · +10 mood · VAULT PRIME ★8",
	},
	{
		5: "Earn rank 5 · +10 mood · +4 Prime marks",
		9: "Earn rank 9 · +10 mood · VAULT PRIME ★5",
		11: "Earn rank 11 · +10 mood · VAULT PRIME ★7",
		12: "Earn rank 12 · +10 mood · VAULT PRIME ★8",
	},
]


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("one passive ContractPayoff between SIGN and AUTO-SIGN", _test_label)
	# On the base revision a missing node is an assertion failure, not a script error.
	if _failure_count == 0:
		for charter in 4:
			_run_case("literal copy and completion parity, charter %d" % charter, _test_copy.bind(charter))
		_run_case("Annex, Deep Wing, blocked, idle, outcomes and cap", _test_visibility)
		await _run_frame_case("manual SIGN, pause, LOAD and completion on seed zero", _test_manual)
		for blocked: bool in [false, true]:
			_run_case("AUTO-SIGN successor blocked=%s" % blocked, _test_successor.bind(blocked))
		for rollback: bool in [false, true]:
			_run_case("away HUD rollback=%s" % rollback, _test_replay.bind(rollback))
		await _run_frame_case("refresh preserves state, focus and private files", _test_passive)
		await _run_frame_case("rank 3 idle rects and running growth", _test_geometry)
		await _run_frame_case("one line in the 284 px rail", _test_fit)
		await _run_frame_case("ten crew with and without Also and DETAILS", _test_running_roster)
	_finish_suite("RUNNING CONTRACT PAYOFF")


func _spawn_game() -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	PrivateSave.apply(game)
	game.records_path = game.save_path + ".records"
	game.best_path = game.save_path + ".best"
	game.audio_prefs_path = game.save_path + ".prefs"
	game.idle_start_prefs_path = game.audio_prefs_path
	var owned: Array = game.get_meta("private_save_owned")
	owned.append_array([game.records_path, game.best_path, game.audio_prefs_path])
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	game.set_process(false)
	return game


func _preview(orders: PlayerOrders) -> Label:
	return orders.annex_box.get_node_or_null("ContractPayoff") as Label


func _test_label() -> void:
	var game := _pre_win()
	var orders := game.player_orders
	var label := _preview(orders)
	_assert_true(label != null, "ContractPayoff is a direct Label child of the Annex card")
	if label != null:
		_assert_false(label.visible, "hidden before the win")
		_assert_equal(label.get_index(), orders.contract_button.get_index() + 1, "immediately after SIGN")
		_assert_equal(label.get_index() + 1, orders.contract_auto_row.get_index(), "immediately before AUTO-SIGN")
		_assert_equal(label.horizontal_alignment, HORIZONTAL_ALIGNMENT_LEFT, "left aligned")
		_assert_equal(label.get_theme_font_size("font_size"), 12, "font size")
		_assert_equal(label.get_theme_color("font_color"), Color("75d4b4"), "payoff colour")
		_assert_equal(label.focus_mode, Control.FOCUS_NONE, "never focusable")
		_assert_equal(label.mouse_filter, Control.MOUSE_FILTER_IGNORE, "passive")
		_assert_equal(label.tooltip_text, "", "no tooltip")
		_assert_equal(label.autowrap_mode, TextServer.AUTOWRAP_OFF, "no wrapping")
		_assert_false(label.clip_text, "no clipping")
		_assert_equal(label.text_overrun_behavior, TextServer.OVERRUN_NO_TRIMMING, "no ellipsis")
		_assert_equal(label.custom_minimum_size, Vector2.ZERO, "natural size")
	_dispose(game)


func _test_geometry() -> void:
	for running: bool in [false, true]:
		var game := _unlocked()
		game.contracts_done = 3
		if running:
			_signable(game)
			_assert_true(game.sign_contract(), "contract 4 signs")
		var orders := game.player_orders
		orders.refresh()
		await _layout()
		var card := orders.annex_box
		var rows := []
		for child: Control in card.get_children():
			if child.visible:
				rows.append(child.get_global_rect())
		print("[LAYOUT] rank 3 %s card=%s rows=%s" % ["running" if running else "idle", card.get_global_rect(), rows])
		var label := _preview(orders)
		_assert_equal(label.is_visible_in_tree(), running, "only running has a payoff row")
		if running:
			var height := card.size.y
			var line := label.size.y
			var gap := card.get_theme_constant("separation")
			label.hide()
			await _layout()
			print("[LAYOUT] running base=%.0f line=%.0f gap=%d growth=%.0f" % [card.size.y, line, gap, height - card.size.y])
			_assert_equal(card.size.y, 47.0, "base running height")
			_assert_equal(height - card.size.y, line + gap, "only one line and one gap added")
		else:
			_assert_equal(card.get_global_rect(), Rect2(983, 154, 284, 81), "base idle card")
			_assert_equal(rows, IDLE_RECTS, "base idle rows")
		_dispose(game)


func _test_fit() -> void:
	var game := _ten()
	var orders := game.player_orders
	var label := _preview(orders)
	var font := label.get_theme_font("font")
	var size := label.get_theme_font_size("font_size")
	var padding := label.get_theme_stylebox("normal").get_minimum_size().x
	for charter in 4:
		game.charter_marks = charter
		for n: int in FIT_CONTRACTS:
			game.contracts_done = n - 1
			game.contract_active = true
			orders.refresh()
			await _layout()
			var context := "contract=%d charter=%d" % [n, charter]
			var width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			var rail := orders.right_scroll.get_parent() as Control
			print("[LAYOUT] %s font=%d width=%.0f pad=%.0f lines=%d label=%s card=%.0f rail=%.0f" % [context, size, width, padding, label.get_line_count(), label.size, orders.annex_box.size.x, rail.size.x])
			_assert_true(label.is_visible_in_tree(), context + " visible")
			_assert_equal(label.get_line_count(), 1, context + " one line")
			_assert_equal(orders.annex_box.size.x, 284.0, context + " card width")
			_assert_equal(rail.size.x, 284.0, context + " rail width")
			_assert_equal(label.size.x, 284.0, context + " label width")
			_assert_true(width + padding <= 284.0, context + " fits without clipping")
	_dispose(game)


func _test_running_roster() -> void:
	var game := _ten()
	game.contracts_done = 13
	_signable(game)
	_assert_true(game.sign_contract(), "contract 14 signs")
	var orders := game.player_orders
	for also: bool in [true, false]:
		if not also:
			_fit_everything(game)
		for details: bool in [false, true]:
			if orders.details_box.visible != details:
				orders.details_toggle.pressed.emit()
			orders.refresh()
			await _layout()
			var context := "ten crew Also=%s DETAILS=%s" % [also, details]
			_assert_equal(_also_shown(game), also, context + " Also line")
			_assert_equal(orders.details_box.is_visible_in_tree(), details, context + " details")
			_assert_true(_preview(orders).is_visible_in_tree() and orders.prime_works_button.is_visible_in_tree(), context + " payoff and WORKS")
			var height := orders.right_scroll.size.y
			var minimum := 125.0 if also else 150.0
			print("[LAYOUT] %s roster=%.0f floor=%.0f rows=%d" % [context, height, minimum, orders.roster_box.get_child_count()])
			_assert_true(height >= minimum, context + " roster floor")
			await _assert_rows_reachable(game, context)
	_dispose(game)


func _shown(orders: PlayerOrders, expected: String, context: String) -> void:
	var label := _preview(orders)
	_assert_true(label.is_visible_in_tree(), context + " visible")
	_assert_equal(label.text, expected, context + " payoff")


func _test_copy(charter: int) -> void:
	var game := _ten()
	var orders := game.player_orders
	game.charter_marks = charter
	for n: int in COPY:
		var context := "contract %d charter %d" % [n, charter]
		game.contracts_done = n - 1
		_signable(game)
		_assert_true(game.sign_contract(), context + " signs")
		orders.refresh()
		_shown(orders, CHARTER_COPY[charter].get(n, COPY[n]), context)
		var preview := _preview(orders).text
		game.contract_elapsed = VaultGame.contract_duration(n) - 0.05
		game._advance_contracts(0.1)
		_assert_equal(game.contracts_done, n, context + " completes")
		# Read rank, title, payday and optional bonus from the real completion message.
		var parts := game.status_message.trim_suffix(" · CHARTER STAR").split(" · ")
		_assert_equal(parts[0], "CONTRACT %d DONE" % n, context + " status")
		_assert_true(parts.size() in [3, 4], context + " completion fields")
		if parts.size() in [3, 4]:
			var rank_title := parts[1].split(" ", true, 2)
			var bonus := parts[3] if parts.size() == 4 else rank_title[2]
			_assert_equal(preview, "Earn %s %s · %s · %s" % [rank_title[0], rank_title[1], parts[2].trim_prefix("payday "), bonus], context + " matches completion")
		orders.refresh()
		_assert_false(_preview(orders).visible, context + " hidden on completion")
	_dispose(game)


func _test_visibility() -> void:
	var game := _won()
	var orders := game.player_orders
	var label := _preview(orders)
	orders.refresh()
	_assert_true(orders.outcome_panel.visible and not label.visible, "seal win hides preview")
	_assert_true(game.start_keep_running(), "Keep Running")
	game.user_paused = true
	_calm(game)
	orders.refresh()
	_assert_true(orders.annex_box.visible and not label.visible, "Annex funding")
	_annex_open(game)
	orders.refresh()
	_assert_true(orders.deep_wing_button.visible and not label.visible, "Deep Wing idle")
	game.food_system.salvage = 800
	_assert_true(game.begin_deep_wing(), "begin Deep Wing")
	orders.refresh()
	_assert_false(label.visible, "Deep Wing funding")
	_dispose(game)

	game = _unlocked()
	orders = game.player_orders
	label = _preview(orders)
	orders.refresh()
	_assert_true(orders.contract_button.disabled and not label.visible, "blocked")
	_signable(game)
	orders.refresh()
	_assert_true(not orders.contract_button.disabled and not label.visible, "idle signable")
	game.contracts_done = 999
	orders.refresh()
	_assert_false(label.visible, "rank 999 done")
	# Even stale active state at the cap must never preview 1000.
	game.contract_active = true
	orders.refresh()
	_assert_false(label.visible or label.text.contains("1000"), "cap wins over active flag")
	game.contracts_done = 0
	orders.refresh()
	_shown(orders, COPY[1], "before death recap")
	game._finish_death()
	orders.refresh()
	_assert_true(orders.outcome_panel.visible and not label.visible, "resumable outcome hides preview")
	_assert_true(game.resume_after_death(), "resume")
	orders.refresh()
	_shown(orders, COPY[1], "after recap")
	game._finish_loss()
	orders.refresh()
	_assert_true(game.keep_running and game.ended and orders.outcome_panel.visible, "Keep Running loss")
	_assert_false(label.visible, "ended vault hides the label itself")
	_assert_equal(label.text, "", "ended vault clears the label")
	_dispose(game)


func _test_manual() -> void:
	var game := _unlocked()
	_assert_true(game.keep_running and game.wing_seed == 0, "legacy Keep Running")
	var orders := game.player_orders
	_signable(game)
	game.user_paused = false
	orders.refresh()
	await _layout()
	await _click(game, orders.contract_button)
	_assert_true(game.contract_active and not game.contract_auto, "manual click signs")
	orders.refresh()
	_shown(orders, COPY[1], "manual sign")
	_assert_equal(game.status_message, "CONTRACT 1 signed: 200 salvage, 20 meals, back in 4:00.", "signed status")
	_assert_false(orders.contract_button.visible, "running hides SIGN")
	_assert_equal(orders.contract_button.text, "SIGN CONTRACT 1 · 200 salvage · 20 meals", "SIGN text")
	_assert_equal(orders.contract_button.tooltip_text, TOOLTIP_1, "SIGN tooltip")
	_assert_equal(orders.contract_auto_box.text, "AUTO-SIGN", "checkbox text")
	game.user_paused = true
	game.contract_elapsed = 60.0
	orders.refresh()
	_shown(orders, COPY[1], "paused")
	_assert_equal(orders.annex_header.text, "CONTRACT 1 · 3:00 left · RANK 0", "countdown")
	_assert_equal(orders.annex_bar.value, 0.25, "elapsed fraction")
	_assert_true(game.save_game(), "save mid-contract")
	game._advance_contracts(180.0)
	orders.refresh()
	_assert_false(_preview(orders).visible, "manual completion hides preview")
	_assert_true(game.load_game(), "LOAD running contract")
	orders.refresh()
	_assert_equal(_contracts_state(game), [0, true, 60.0, false], "mid-contract restored")
	_shown(orders, COPY[1], "LOAD")
	_dispose(game)


func _test_successor(blocked: bool) -> void:
	var game := _unlocked(634 if blocked else 2000, 600)
	var orders := game.player_orders
	game.contracts_done = 4
	_assert_true(game.set_contract_auto(true), "enable AUTO-SIGN")
	game._advance_contracts(0.1)
	orders.refresh()
	_shown(orders, COPY[5], "automatic signing")
	_assert_true(orders.contract_auto_box.button_pressed and orders.prime_works_button.visible, "AUTO-SIGN and WORKS")
	_assert_equal(orders.prime_works_button.text, "WORKS", "WORKS before first mark")
	game.contract_elapsed = 359.95
	game._advance_contracts(0.1)
	orders.refresh()
	_assert_equal(game.status_message, "CONTRACT 5 DONE · rank 5 VAULT PRIME ★1 · payday +10 mood · +1 Prime mark", "status celebrates 5")
	_assert_equal(orders.prime_works_button.text, "WORKS · 1", "WORKS after first mark")
	if blocked:
		_assert_equal(game.contract_signable(), "salvage", "blocked successor")
		_assert_false(_preview(orders).visible, "blocked successor hides preview")
	else:
		_assert_equal(_contracts_state(game), [5, true, 0.0, true], "same tick successor")
		_assert_equal(orders.annex_header.text, "CONTRACT 6 · 6:00 left · RANK 5", "successor countdown")
		_shown(orders, COPY[6], "same tick successor")
	_dispose(game)


func _test_replay(rollback: bool) -> void:
	var game := _unlocked(2000, 600)
	var orders := game.player_orders
	game.contracts_done = 3
	_assert_true(game.set_contract_auto(true) and game.sign_contract(), "arm contract 4")
	game.contract_elapsed = 359.9
	orders.refresh()
	_shown(orders, COPY[4], "before replay")
	_assert_true(game.start_away_catchup(2, 3600), "start replay")
	game._run_away_tick()
	_assert_true(game.away_active() and game.contract_active and game.contract_number() == 5, "provisional successor")
	orders.refresh()
	_assert_equal(orders.away_title.text, "CATCHING UP", "provisional HUD")
	_shown(orders, COPY[4], "holds loaded contract")
	if rollback:
		game.residents[0].alive = false
	game._run_away_tick()
	_assert_equal(game._away_report.rolled_back, rollback, "replay result")
	_assert_equal(orders.away_title.text, "WELCOME BACK", "settled HUD")
	var n := 4 if rollback else 5
	_assert_true(game.contract_active and game.contract_number() == n, "settled contract")
	_shown(orders, COPY[n], "behind WELCOME BACK")
	orders.away_stay_button.pressed.emit()
	orders.refresh()
	_assert_false(orders.is_away_card_open(), "dismissed")
	_shown(orders, COPY[n], "after dismissal")
	_dispose(game)


func _test_passive() -> void:
	var game := _ten()
	var orders := game.player_orders
	var label := _preview(orders)
	game.contracts_done = 4
	_signable(game)
	_assert_true(game.sign_contract(), "sign seeded contract 5")
	orders.refresh()
	await _layout()
	orders.contract_auto_box.grab_focus()
	# Begin with no files at any of this fixture's private paths, so even a first write is detected.
	var paths := [game.save_path, game.checkpoint_path, game.records_path, game.best_path, game.audio_prefs_path]
	for path: String in paths:
		_remove_test_save(path)
	var snapshot := game.create_snapshot().duplicate(true)
	for index in 10:
		orders.refresh()
		_assert_equal(_preview(orders), label, "stable node")
		_assert_equal(label.focus_mode, Control.FOCUS_NONE, "still passive")
		_assert_equal(orders.get_viewport().gui_get_focus_owner(), orders.contract_auto_box, "checkbox keeps focus")
		_shown(orders, COPY[5], "refresh")
	_assert_equal(orders.annex_box.get_child_count(), 7, "only one new child")
	_assert_equal(orders.find_children("ContractPayoff", "Label", true, false), [label], "one persistent payoff")
	_assert_variants_equal(snapshot, game.create_snapshot(), "no state changes")
	for path: String in paths:
		for suffix: String in PrivateSave.SUFFIXES:
			_assert_false(FileAccess.file_exists(path + suffix), "no write to " + path + suffix)
	_dispose(game)
