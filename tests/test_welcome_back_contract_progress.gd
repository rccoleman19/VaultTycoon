extends "res://tests/fabricator_base.gd"

const STEADY := "The crew held the vault steady. Nothing changed."
const EARNED := "The crew held the vault steady."
const RUNNING := "Contract 1 · 3:27 left · rank 0"
const READY := "Contract 1 ready to sign · 200 salvage · 20 meals"
const DONE := "Contracts done · 1 · rank 1 SCRAP POST"


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("contract label and original summary pool", _test_label)
	# On the base revision, report a missing node without dereferencing it.
	if _failure_count == 0:
		await _run_frame_case("minimum absence, repaint, focus and both actions", _test_minimum)
		await _run_frame_case("idle lead and competing signing gates", _test_blockers)
		_run_case("crew and reserve meal floors", _test_meals)
		_run_case("BROKER cost and Fabricator parity", _test_funding)
		await _run_frame_case("rank 998, QUICK TURN and longest strings", _test_widths)
		_run_case("eligibility and Jory's arrival", _test_eligibility)
		_run_case("partial reports, frozen lead and consecutive cards", _test_legacy)
		_run_case("tick-zero stop, mid-replay stop and rollback", _test_stops)
		_run_case("rank 13, Fabricator unlock and CHARTER STAR", _test_payoff)
		await _run_frame_case("eight and ten synthetic rows", _test_crowded)
		await _run_frame_case("overtime alone makes AUTO-SIGN ready", _test_overtime)
		await _run_frame_case("manual completion and real AUTO-SIGN returns", _test_long_returns)
	_finish_suite("WELCOME BACK CONTRACT PROGRESS")


func _spawn_game() -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	PrivateSave.apply(game)
	game.audio_prefs_path = game.save_path + ".prefs"
	game.idle_start_prefs_path = game.audio_prefs_path
	game.best_path = game.save_path + ".best"
	game.tree_exiting.connect(func() -> void:
		_remove_test_save(game.best_path)
		_remove_test_save(game.audio_prefs_path), CONNECT_ONE_SHOT)
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	game.set_process(false)
	return game


# Enough beds, food production and power to run the full twelve days.
func _vault(reclaimers := 0) -> VaultGame:
	var game := _unlocked()
	for index in 4:
		_add(game, VaultBuilding.Kind.BED)
	for index in (3 if reclaimers > 0 else 2):
		_add(game, VaultBuilding.Kind.GENERATOR)
	for kind: int in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	if reclaimers > 0:
		game.reclaim_active = false
		for index in reclaimers:
			_reclaimer(game).production_progress = 0.0
	_regrid(game)
	_calm(game)
	_stock(game, 2000, 600)
	game.food_system.raw_food = 100
	return game


func _away(game: VaultGame, seconds: int) -> Dictionary:
	_assert_true(game.start_away_catchup(VaultAway.ticks_for(seconds), seconds), "start replay")
	while game.away_active():
		game._run_away_tick()
	var report := game._away_report.duplicate(true)
	_assert_equal([report.stop, report.rolled_back], ["", false], "healthy replay")
	return report


func _label(orders: PlayerOrders) -> Label:
	return orders.away_panel.find_child("AwayContractProgress", true, false) as Label


func _hidden(orders: PlayerOrders, context: String) -> void:
	var label := _label(orders)
	_assert_false(label.visible, context + " hides progress")
	_assert_equal(label.text, "", context + " clears progress")
	var other := orders.away_annex_label.visible or orders.away_deep_label.visible
	_assert_equal(label.get_parent().get_theme_constant("separation"), 3 if other else 6, context + " spacing")


func _shown(orders: PlayerOrders, expected: String) -> void:
	var label := _label(orders)
	_assert_equal(orders.away_title.text, "WELCOME BACK", "settled card")
	_assert_true(label.is_visible_in_tree(), "contract visible")
	_assert_equal(label.text, expected, "settled contract")
	_assert_false(orders.away_annex_label.visible or orders.away_deep_label.visible, "only one progress line")
	_assert_equal(label.get_parent().get_theme_constant("separation"), 3, "compact spacing")


func _paint(game: VaultGame, expected: String) -> void:
	game.player_orders._on_away_finished({})
	_shown(game.player_orders, expected)


func _test_label() -> void:
	var game := _pre_win()
	var orders := game.player_orders
	var label := _label(orders)
	_assert_true(label != null, "AwayContractProgress exists on the away card")
	if label != null:
		_assert_equal(orders.get("away_contract_label"), label, "named reference")
		_assert_equal(orders.away_lines.size(), 10, "original summary capacity")
		_assert_false(label in orders.away_lines, "outside the summary pool")
		_assert_equal(label.get_parent(), orders.away_button_row.get_parent(), "same content VBox")
		_assert_equal(label.get_index(), orders.away_deep_label.get_index() + 1, "after Deep Wing")
		_assert_equal(label.get_index() + 1, orders.away_button_row.get_index(), "before buttons")
		_assert_equal(label.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER, "centred")
		_assert_equal(label.get_theme_font_size("font_size"), 14, "font size")
		_assert_equal(label.get_theme_color("font_color"), Color("8faeb7"), "muted")
		_assert_equal(label.focus_mode, Control.FOCUS_NONE, "skips focus")
		_assert_equal(label.mouse_filter, Control.MOUSE_FILTER_IGNORE, "ignores mouse")
		_assert_equal(label.autowrap_mode, TextServer.AUTOWRAP_OFF, "no wrap")
		_assert_equal(label.tooltip_text, "", "no tooltip")
		_hidden(orders, "initial state")
		orders._on_away_finished({})
		_hidden(orders, "pre-win")
	_dispose(game)


func _private_files() -> Dictionary:
	var files := {}
	for file in DirAccess.get_files_at(PrivateSave.run_dir()):
		files[file] = FileAccess.get_file_as_bytes(PrivateSave.run_dir().path_join(file))
	return files


func _test_minimum() -> void:
	var game := _vault()
	var orders := game.player_orders
	var label := _label(orders)
	_assert_true(game.sign_contract(), "pre-sign Contract 1")
	var report := _away(game, 300)
	_assert_equal([report.ran_ticks, report.contracts], [333, []], "minimum credit, no completion")
	_assert_equal(orders.away_summary(report), [[STEADY, "lead"]], "public summary unchanged")
	_assert_equal(orders.away_lines[0].text, EARNED, "only the painted lead acknowledges progress")
	_shown(orders, RUNNING)
	await _check_fit(orders, "actual_minimum", 1)
	_assert_equal(orders.get_viewport().gui_get_focus_owner(), orders.away_resume_button, "initial focus")
	_assert_equal(orders.away_resume_button.text, "RESUME VAULT", "resume action")
	_assert_equal(orders.away_stay_button.text, "STAY PAUSED", "pause action")
	var original := report.duplicate(true)
	var state := game.create_snapshot().duplicate(true)
	var files := _private_files()
	_assert_true(files.has(game.save_path.get_file()) and files.has(game.checkpoint_path.get_file()), "private saves exist")
	for index in 3:
		orders._on_away_finished(report)
		orders.refresh()
	_assert_equal(report, original, "report unchanged")
	_assert_variants_equal(state, game.create_snapshot(), "snapshot unchanged")
	_assert_equal(_private_files(), files, "private file bytes unchanged")
	game.contract_elapsed = 239.9
	for index in 10:
		orders.refresh()
	_shown(orders, RUNNING)
	orders.away_stay_button.pressed.emit()
	_assert_true(game.user_paused and not orders.is_away_card_open(), "stay closes and pauses")
	_hidden(orders, "stay paused")
	game.contract_elapsed = 238.9
	_assert_true(game.start_away_catchup(1), "next replay")
	_hidden(orders, "catching up")
	game._advance_away_slice()
	_shown(orders, "Contract 1 · 0:01 left · rank 0")
	_assert_equal(_label(orders), label, "one node across replays and refreshes")
	orders.away_resume_button.pressed.emit()
	_assert_false(game.user_paused or orders.is_away_card_open(), "resume closes and unpauses")
	_hidden(orders, "resume")
	_dispose(game)


func _test_blockers() -> void:
	var game := _unlocked(264, 200)
	var orders := game.player_orders
	var report := game.run_away_catchup(1)
	_assert_equal(report.ran_ticks, 1, "idle replay ran")
	_assert_equal(orders.away_lines[0].text, STEADY, "idle lead unchanged")
	_shown(orders, READY)
	await _check_fit(orders, "ready_manual", 1)
	_stock(game, 0, 27)
	var build := _reclaimer(game, false)
	game.residents[0].needs.food = 29.0
	_paint(game, "Contract 1 · Salvage 0/264")
	game.food_system.salvage = 263
	_paint(game, "Contract 1 · Salvage 263/264")
	await _check_fit(orders, "salvage_short", 1)
	game.food_system.salvage = 264
	_paint(game, "Contract 1 · Meals 27/28")
	await _check_fit(orders, "meals_short", 1)
	game.food_system.meals = 28
	build.add_delivery(build.get_cost())
	_paint(game, "Contract 1 · Finish builds to sign")
	await _check_fit(orders, "builds_blocker", 1)
	_assert_true(build.apply_build_work(build.get_build_time()), "build complete")
	_assert_false(game._away_check_stop(), "hungry crew still safe")
	_paint(game, "Contract 1 · Waiting for crew to eat")
	await _check_fit(orders, "hungry", 1)
	_calm(game)
	_paint(game, READY)
	_assert_equal([game.contract_active, game.food_system.salvage, game.food_system.meals], [false, 264, 28], "no spending")
	_dispose(game)


func _test_meals() -> void:
	var game := _wing_open(3, VaultGame.PERK_VOLUNTEER)
	_add(game, AR)
	_add(game, AR)
	_regrid(game)
	_unlocked(264, 29, game)
	_assert_equal(game.get_alive_count(), 10, "larger crew")
	game.set_annex_reserve(4)
	_paint(game, "Contract 1 · Meals 29/30")
	game.food_system.meals = 30
	_paint(game, READY)
	game.set_annex_reserve(20)
	game.food_system.meals = 39
	_paint(game, "Contract 1 · Meals 39/40")
	game.food_system.meals = 40
	_paint(game, READY)
	_dispose(game)


func _test_funding() -> void:
	var game := _prime(7, 0, 2, 1063)
	_paint(game, "Contract 8 · Salvage 1063/1064")
	game.food_system.salvage = 1064
	_paint(game, "Contract 8 ready to sign · 1000 salvage · 20 meals")
	_assert_false(game.contract_active, "rendering never signs")
	_dispose(game)
	game = _fab_vault(13, 3784)
	var fab := _fabricator(game)
	_assert_true(fab.powered, "Fabricator has power")
	_assert_true(game.set_contract_auto(true), "AUTO-SIGN armed")
	for disabled: bool in [false, true]:
		fab.manually_disabled = disabled
		_regrid(game)
		_paint(game, "Contract 14 ready · AUTO-SIGN on · 3720 salvage · 20 meals")
		_assert_equal([game.food_system.salvage, game.food_system.meals, game.contract_active], [3784, 200, false], "identical stock")
	_dispose(game)


func _test_widths() -> void:
	var game := _prime(998, 0, 0, 6064)
	var orders := game.player_orders
	_paint(game, "Contract 999 ready to sign · 6000 salvage · 20 meals")
	await _check_fit(orders, "longest_manual", 1)
	_assert_true(game.set_contract_auto(true), "AUTO-SIGN on")
	_paint(game, "Contract 999 ready · AUTO-SIGN on · 6000 salvage · 20 meals")
	await _check_fit(orders, "longest_auto", 1)
	game.food_system.salvage = 6063
	_paint(game, "Contract 999 · Salvage 6063/6064")
	await _check_fit(orders, "longest_salvage", 1)
	game.food_system.salvage = 6064
	game.residents[0].needs.food = 29.0
	_paint(game, "Contract 999 · Waiting for crew to eat")
	await _check_fit(orders, "longest_hungry", 1)
	_calm(game)
	_assert_true(game.sign_contract(), "last contract signed")
	_paint(game, "Contract 999 · 3:00 left · rank 998")
	await _check_fit(orders, "longest_running", 1)
	game.contract_elapsed = 179.9
	_paint(game, "Contract 999 · 0:01 left · rank 998")
	game._advance_contracts(0.1)
	_assert_equal(game.contracts_done, 999, "last contract complete")
	orders._on_away_finished({"contracts": [999]})
	_hidden(orders, "closed at rank 999")
	_dispose(game)


func _test_eligibility() -> void:
	var game := _running()
	game.player_orders._on_away_finished({})
	_assert_true(game.player_orders.away_annex_label.visible, "Annex still underway")
	_hidden(game.player_orders, "unfinished Annex")
	_dispose(game)
	game = _annex_open()
	var orders := game.player_orders
	orders._on_away_finished({})
	_assert_true(orders.away_deep_label.visible, "Deep Wing still underway")
	_hidden(orders, "unfinished Deep Wing")
	_add(game, AR)
	_regrid(game)
	for stage in 3:
		_stock(game, 800, 300)
		_assert_true(game.begin_deep_wing(), "begin stage")
		game.deep_wing_meals = game.deep_wing_meals_quota() - 1
		game.deep_wing_salvage = game.deep_wing_salvage_quota() - 1
		if stage < 2:
			game._advance_deep_wing(2.0)
	var report := game.run_away_catchup(20)
	_assert_equal(report.recruits, ["Jory"], "final recruit arrived")
	_assert_true(game.contracts_unlocked(), "contracts open on arrival")
	_hidden(orders, "Jory's arrival")
	_paint(game, READY)
	_assert_true(game.sign_contract(), "active before ending")
	game.ended = true
	orders._on_away_finished({})
	_hidden(orders, "ended vault")
	_dispose(game)


func _test_legacy() -> void:
	var game := _unlocked(264)
	var orders := game.player_orders
	_assert_true(game.sign_contract(), "running at departure")
	for report: Dictionary in [{"annex_opened": true}, {"recruits": ["Jory"]}, {"stop": "food"}, {"rolled_back": true}]:
		_paint(game, "Contract 1 · 4:00 left · rank 0")
		_assert_equal(orders.away_lines[0].text, STEADY, "missing ticks leave lead alone")
		orders._on_away_finished(report)
		_hidden(orders, str(report))
	orders._on_away_finished({"ran_ticks": 1})
	_shown(orders, "Contract 1 · 4:00 left · rank 0")
	_assert_equal(orders.away_lines[0].text, EARNED, "positive tick count")
	orders._on_away_progress(0, 100, 8)
	_assert_equal(orders.away_title.text, "CATCHING UP", "progress over previous summary")
	_hidden(orders, "catching up over summary")
	game.contract_elapsed = 30.0
	orders._on_away_finished({"ran_ticks": 0})
	_shown(orders, "Contract 1 · 3:30 left · rank 0")
	_assert_equal(orders.away_lines[0].text, STEADY, "zero ticks")
	_dispose(game)


func _test_stops() -> void:
	var game := _unlocked(500)
	_assert_true(game.sign_contract(), "sign before tick-zero stop")
	game.residents[0].needs.food = 14.0
	var report := game.run_away_catchup(333)
	_assert_equal([report.stop, report.ran_ticks], ["food", 0], "tick-zero guard")
	_hidden(game.player_orders, "tick-zero stop")
	_dispose(game)
	game = _unlocked(500)
	_assert_true(game.sign_contract(), "sign before oxygen stop")
	game.away_ticks_per_frame = 50
	_assert_true(game.start_away_catchup(333), "healthy start")
	game._advance_away_slice()
	game.oxygen_system.oxygen = 30.0
	game._advance_away_slice()
	_assert_equal(game._away_report.stop, "oxygen", "air guard")
	_assert_true(game.contract_active and game.contract_elapsed >= 4.9, "stop keeps contract progress")
	_hidden(game.player_orders, "mid-replay stop")
	_dispose(game)
	game = _unlocked(500)
	_assert_true(game.sign_contract(), "sign before rollback")
	game.contract_elapsed = 100.0
	_assert_true(game.start_away_catchup(333), "start before casualty")
	game._run_away_tick()
	game.residents[0].alive = false
	game._run_away_tick()
	_assert_true(game._away_report.rolled_back and game.contract_active, "active contract restored")
	_assert_equal(game.player_orders.away_lines[0].text, STEADY, "rollback lead unchanged")
	_hidden(game.player_orders, "rollback")
	_dispose(game)


func _test_payoff() -> void:
	var game := _prime(12, 0, 0, 10000, _wing_open(7, ""))
	_assert_true(game.sign_contract(), "sign Contract 13 before departure")
	game.contract_elapsed = 239.9
	_assert_true(game.set_contract_auto(true), "chain into Contract 14")
	var report := game.run_away_catchup(2)
	var orders := game.player_orders
	_assert_equal([report.contracts, report.fabricator_unlocked_away, report.charter_star], [[13], true, true], "rank 13 rewards")
	var reward := "Contracts done · 13 · rank 13 VAULT PRIME ★9 · Fabricator unlocked · CHARTER STAR"
	var receipt := "3720 salvage spent on contracts"
	_assert_equal(orders.away_summary(report), [[EARNED, "lead"], [reward, "reward"], [receipt, "muted"]], "original rewards and receipt")
	_assert_true(orders.away_lines[1].is_visible_in_tree(), "completion row visible")
	_assert_equal(orders.away_lines[1].text, "13 · rank 13 · Fabricator unlocked · CHARTER STAR", "compact reward")
	_assert_equal(orders.away_lines[1].tooltip_text, reward, "full reward")
	_assert_equal(orders.away_lines[2].text, receipt, "spending preserved")
	_shown(orders, "Contract 14 · 3:00 left · rank 13")
	_dispose(game)


func _test_crowded() -> void:
	var game := _vault()
	_assert_true(game.sign_contract(), "active on crowded cards")
	game.contract_elapsed = 10.0
	var report := {
		"day_from": 20, "day_to": 32, "away_seconds": 10800, "capped": true, "all_steady": true,
		"meals_delta": -30, "salvage_delta": 48, "reclaimed_salvage": 120, "contract_salvage": 12, "ran_ticks": 100,
	}
	var orders := game.player_orders
	orders._on_away_finished(report)
	_shown(orders, "Contract 1 · 3:50 left · rank 0")
	await _check_fit(orders, "crowded_synthetic_a", 8)
	report.merge({
		"meals_delta": 10, "salvage_delta": -12, "reclaimed_salvage": 4, "fabricated_parts": 2,
		"claims": [{"title": "DAY 20", "reward": 20}], "claimed_salvage": 20,
	}, true)
	orders._on_away_finished(report)
	_shown(orders, "Contract 1 · 3:50 left · rank 0")
	await _check_fit(orders, "synthetic_ten_a", 10, 408)
	_dispose(game)


func _test_overtime() -> void:
	var game := _vault(2)
	game.food_system.salvage = 0
	_assert_true(game.set_contract_auto(true), "arm before departure")
	var report := _away(game, 28800)
	var salvage := game.food_system.salvage
	_assert_true(salvage - report.overtime_salvage < 264 and salvage >= 264, "overtime alone crosses signing threshold")
	_assert_equal([report.contract_salvage, report.contracts, game.contract_active, game.contracts_done], [0, [], false, 0], "settlement signed nothing")
	_shown(game.player_orders, "Contract 1 ready · AUTO-SIGN on · 200 salvage · 20 meals")
	await _check_fit(game.player_orders, "overtime", 6)
	_dispose(game)


func _test_long_returns() -> void:
	var game := _vault()
	_assert_true(game.sign_contract(), "manual signature")
	var report := game.run_away_catchup(4800)
	var orders := game.player_orders
	_assert_equal(report.contracts, [1], "manual completion")
	_assert_equal(orders.away_lines[3].text, DONE, "manual reward stays")
	_shown(orders, "Contract 2 ready to sign · 260 salvage · 20 meals")
	await _check_fit(orders, "real_twelve_days_manual", 8)
	_dispose(game)
	for count in 2:
		game = _vault(count)
		_stock(game, 6000, 900)
		_assert_true(game.set_contract_auto(true), "arm the chain")
		report = _away(game, 10800)
		orders = game.player_orders
		_assert_equal([report.contracts, report.contract_salvage], [[1], 460], "one completion, two signatures")
		_assert_equal(orders.away_lines[4 + count].text, DONE, "AUTO-SIGN reward stays")
		var receipt := "-252 salvage · 460 spent on contracts" if count == 0 else "-336 salvage · 460 spent on contracts"
		_assert_equal(orders.away_lines[3].text, receipt, "AUTO-SIGN spending unchanged")
		_shown(orders, "Contract 2 · 1:01 left · rank 1")
		if count == 0:
			await _check_fit(orders, "real_twelve_days_autosign", 9, 385)
		else:
			await _check_fit(orders, "real_ten", 10, 411)
		_dispose(game)


# The stress ceilings are the same fixtures' measured heights on 8ecbd011.
func _check_fit(orders: PlayerOrders, context: String, expected_rows: int, base_height := 0) -> void:
	await _layout()
	var label := _label(orders)
	var content := label.get_parent() as VBoxContainer
	var width := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var panel := orders.away_panel.get_global_rect()
	var view := Rect2(0, 0, 1280, 720)
	var rows := 0
	for line: Label in orders.away_lines:
		if line.is_visible_in_tree():
			rows += 1
			_assert_equal(line.get_line_count(), 1, "summary row fits")
	print("HEIGHT %s | rows=%d | panel=%s | sep=%d | visible=%s | text='%s' w=%.1f text_w=%.1f" % [
		context, rows, panel.size, content.get_theme_constant("separation"), label.is_visible_in_tree(), label.text, label.size.x, width])
	_assert_equal(rows, expected_rows, context + " row count")
	_assert_true(width <= label.size.x and label.size.x <= 466.0, "text fits allocation")
	_assert_equal(label.get_line_count(), 1, "single line")
	_assert_equal(panel.size.x, 520.0, "panel width")
	if expected_rows >= 9:
		_assert_true(panel.size.y <= base_height, "%s height %.1f exceeds base %d" % [context, panel.size.y, base_height])
	else:
		_assert_true(panel.size.y < 360.0, "%s height %.1f must be below 360" % [context, panel.size.y])
	_assert_true(view.encloses(panel), "card inside viewport")
	_assert_true(panel.get_center().distance_to(view.get_center()) <= 1.0, "centred")
	var bottom := panel.position.y
	for child: Control in content.get_children():
		if child.visible:
			var rect := child.get_global_rect()
			_assert_true(panel.encloses(rect) and rect.position.y >= bottom, "%s contained without overlap" % child.name)
			bottom = rect.end.y
	_assert_true(panel.end.y - bottom <= 24.0, "bottom gap")
	for button: Button in [orders.away_resume_button, orders.away_stay_button]:
		_assert_true(button.is_visible_in_tree() and not button.disabled, button.text + " reachable")
		_assert_true(panel.encloses(button.get_global_rect()), button.text + " inside panel")
	_assert_false(orders.away_resume_button.get_global_rect().intersects(orders.away_stay_button.get_global_rect()), "separate buttons")
