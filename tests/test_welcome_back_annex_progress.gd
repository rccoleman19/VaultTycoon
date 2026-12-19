extends "res://tests/deep_wing_base.gd"

const VaultAway := preload("res://scripts/vault_away.gd")
const ZERO := "Annex for Eko · Meals 0/30 · Salvage 0/150"
const FUNDED := "Annex for Eko · Meals 8/30 · Salvage 13/150"
const NEAR := "Annex for Eko · Meals 30/30 · Salvage 149/150"


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var cases := {
		"dedicated label and default state": _test_label,
		"real deposits, frozen totals and both buttons": _test_return,
		"safe return without a deposit": _test_no_deposit,
		"one missing cell and Eko's arrival": _test_room,
		"legacy paid Annex without Eko": _test_legacy_room,
		"Eko already present and Deep Wing active": _test_deep,
		"crew stops before and after funding": _test_stops,
		"legacy and ineligible summaries clear stale progress": _test_gates,
		"eight rows with Reclaimers and meal loss": _test_eight_rows,
		"ten rows plus near-complete Annex at 1280x720": _test_crowded,
	}
	for title: String in cases:
		_case_count += 1
		_current_case = title
		var before := _failure_count
		await cases[title].call()
		if _failure_count == before:
			print("PASS ", title)
		else:
			_failed_case_count += 1
			printerr("FAIL ", title)
			# On the base revision report the missing node without dereferencing it.
			if _case_count == 1:
				break
	_finish_suite("WELCOME BACK ANNEX PROGRESS")


func _spawn_game() -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	PrivateSave.apply(game)
	game.audio_prefs_path = game.save_path + ".prefs"
	game.idle_start_prefs_path = game.audio_prefs_path
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	game.set_process(false)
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


func _label(orders: PlayerOrders) -> Label:
	return orders.away_panel.find_child("AwayAnnexProgress", true, false) as Label


func _hidden(orders: PlayerOrders, context: String) -> void:
	var label := _label(orders)
	_assert_false(label.visible, context + " hides progress")
	_assert_equal(label.text, "", context + " clears progress")
	_assert_equal(label.get_parent().get_theme_constant("separation"), (3 if orders.away_deep_label.visible else 6), context + " keeps original spacing")


func _shown(orders: PlayerOrders, expected: String) -> void:
	var label := _label(orders)
	_assert_equal(orders.away_title.text, "WELCOME BACK", "settled card")
	_assert_true(label.is_visible_in_tree(), "progress is visible")
	_assert_equal(label.text, expected, "settled Annex progress")
	_assert_equal(label.autowrap_mode, TextServer.AUTOWRAP_OFF, "visible progress never wraps")
	_assert_equal(label.get_parent().get_theme_constant("separation"), 3, "visible progress uses compact spacing")


func _test_label() -> void:
	var game := _pre_win()
	var orders := game.player_orders
	var label := _label(orders)
	_assert_true(label != null, "AwayAnnexProgress exists on the away card")
	if label != null:
		_assert_equal(orders.get("away_annex_label"), label, "named label reference")
		_assert_equal(orders.away_lines.size(), 10, "ten original rows")
		_assert_false(label in orders.away_lines, "progress is separate from the summary")
		_assert_equal(label.get_parent(), orders.away_button_row.get_parent(), "same content VBox")
		_assert_equal(label.get_index(), orders.away_lines[-1].get_index() + 1, "after last row")
		_assert_true(label.get_index() + 1 == orders.away_deep_label.get_index() and orders.away_deep_label.get_index() + 1 == orders.away_contract_label.get_index() and orders.away_contract_label.get_index() + 1 == orders.away_button_row.get_index(), "before buttons")
		_assert_equal(label.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER, "centred")
		_assert_equal(label.get_theme_font_size("font_size"), 14, "font size")
		_assert_equal(label.get_theme_color("font_color"), Color("8faeb7"), "muted text")
		_assert_equal(label.focus_mode, Control.FOCUS_NONE, "skips focus")
		_assert_equal(label.mouse_filter, Control.MOUSE_FILTER_IGNORE, "ignores mouse")
		_assert_equal(label.autowrap_mode, TextServer.AUTOWRAP_OFF, "never wraps")
		_assert_equal(label.tooltip_text, "", "no tooltip")
		_hidden(orders, "initial state")
		orders._on_away_finished({})
		_hidden(orders, "before Keep Running")
	_dispose(game)


func _private_files() -> Dictionary:
	var files := {}
	for file in DirAccess.get_files_at(PrivateSave.run_dir()):
		files[file] = FileAccess.get_file_as_bytes(PrivateSave.run_dir().path_join(file))
	return files


func _test_return() -> void:
	var game := _stocked()
	var orders := game.player_orders
	var label := _label(orders)
	game.annex_meals = 2
	game.annex_salvage = 7
	var report := game.run_away_catchup(VaultAway.ticks_for(300))
	await _layout()
	_assert_equal(orders.away_summary(report), [
		["The crew held the vault steady.", "lead"], ["To Annex · 6 meals · 6 salvage", "muted"],
	], "summary still reports only this absence")
	_assert_true(orders.away_lines[1].is_visible_in_tree(), "original deposit row is visible")
	_assert_equal(orders.away_lines[1].text, "To Annex · 6 meals · 6 salvage", "original deposit row")
	_shown(orders, FUNDED)
	_check_fit(orders, "deposit")
	_assert_equal(orders.get_viewport().gui_get_focus_owner(), orders.away_resume_button, "initial focus")
	_assert_equal(orders.away_resume_button.text, "RESUME VAULT", "resume action")
	_assert_equal(orders.away_stay_button.text, "STAY PAUSED", "pause action")
	var original := report.duplicate(true)
	var state := game.create_snapshot().duplicate(true)
	var files := _private_files()
	_assert_true(files.has(game.save_path.get_file()) and files.has(game.checkpoint_path.get_file()), "settlement wrote both private files")
	orders._on_away_finished(report)
	for index in 20:
		orders.refresh()
	_assert_equal(report, original, "rendering preserves the report")
	_assert_variants_equal(state, game.create_snapshot(), "rendering preserves the vault")
	_assert_equal(_private_files(), files, "rendering preserves private files")
	# A refresh reading live counters would otherwise return the same text.
	_assert_equal([game.annex_meals, game.annex_salvage], [8, 13], "settled live totals")
	game.annex_meals = 9
	game.annex_salvage = 14
	_assert_equal(game.annex_meals, 9, "live meals changed before refresh")
	_assert_equal(game.annex_salvage, 14, "live salvage changed before refresh")
	for index in 5:
		orders.refresh()
	_shown(orders, FUNDED)
	orders.away_stay_button.pressed.emit()
	_assert_true(game.user_paused and not orders.is_away_card_open(), "stay closes and keeps pause")
	_hidden(orders, "stay paused")
	_assert_true(game.start_away_catchup(1), "start another absence")
	_assert_equal(orders.away_title.text, "CATCHING UP", "replay card")
	_hidden(orders, "replay")
	game._advance_away_slice()
	_shown(orders, "Annex for Eko · Meals 9/30 · Salvage 14/150")
	_assert_equal(_label(orders), label, "same node across cards")
	orders.away_resume_button.pressed.emit()
	_assert_false(game.user_paused or orders.is_away_card_open(), "resume closes and unpauses")
	_hidden(orders, "resume")
	_dispose(game)


func _test_no_deposit() -> void:
	var game := _stocked()
	game.annex_meals = 30
	game.annex_salvage = 149
	var report := game.run_away_catchup(1)
	await _layout()
	_assert_equal(game.player_orders.away_summary(report), [["The crew held the vault steady. Nothing changed.", "lead"]], "no deposit")
	_shown(game.player_orders, NEAR)
	_check_fit(game.player_orders, "no deposit")
	_dispose(game)


func _zone_all_but(game: VaultGame, remaining: int) -> Array:
	var cells := game._annex_free_cells(9999)
	for index in range(cells.size() - remaining):
		game.map_grid.paint_stockpile(cells[index])
	return cells


func _test_room() -> void:
	var game := _stocked()
	var orders := game.player_orders
	game.annex_meals = 29
	game.annex_salvage = 149
	var cells := _zone_all_but(game, 3)
	game.run_away_catchup(50)
	await _layout()
	_shown(orders, "Annex ready · Free 1 floor cell for Eko")
	_check_fit(orders, "one cell short")
	orders.away_stay_button.pressed.emit()
	game.map_grid.clear_stockpile(cells[0])
	var report := game.run_away_catchup(1)
	_assert_true(report.annex_opened and game.annex_resident() != null, "Eko arrived")
	_assert_true(orders.away_lines[1].visible, "reward is visible")
	_assert_equal(orders.away_lines[1].text, "Annex opened · Eko moved in", "existing reward")
	_hidden(orders, "arrival")
	_dispose(game)


func _test_legacy_room() -> void:
	var game := _annex_open()
	_zone_all_but(game, 0)
	var snapshot := game.create_snapshot()
	snapshot.residents.resize(4)
	_assert_true(game.apply_snapshot(snapshot), "paid legacy save loads")
	_assert_true(game.annex_done and game.annex_resident() == null, "paid but missing Eko")
	game.player_orders._on_away_finished({})
	_shown(game.player_orders, "Annex ready · Free 4 floor cells for Eko")
	_dispose(game)


func _test_deep() -> void:
	var game := _annex_open()
	game.player_orders._on_away_finished({})
	_hidden(game.player_orders, "Eko already present")
	game.food_system.salvage = 400
	_assert_true(game.begin_deep_wing(), "start Deep Wing")
	var report := game.run_away_catchup(100)
	_assert_equal(report.expansion_stage, 1, "Deep Wing funding")
	_hidden(game.player_orders, "Deep Wing")
	_dispose(game)


func _test_stops() -> void:
	var game := _stocked()
	game.residents[1].needs.food = 14.0
	var report := game.run_away_catchup(400)
	_assert_equal([report.ran_ticks, report.stop], [0, "food"], "tick-zero guard")
	_hidden(game.player_orders, "tick-zero stop")
	_dispose(game)
	game = _stocked()
	game.away_ticks_per_frame = 50
	_assert_true(game.start_away_catchup(333), "start safe")
	game._advance_away_slice()
	game.oxygen_system.oxygen = 30.0
	game._advance_away_slice()
	_assert_equal([game._away_report.stop, game._away_report.annex_salvage], ["oxygen", 1], "guard after funding")
	_hidden(game.player_orders, "mid-replay stop")
	_dispose(game)


func _test_gates() -> void:
	var game := _running()
	var orders := game.player_orders
	# Isolate each report gate on a vault which would otherwise show progress.
	for report: Dictionary in [{"rolled_back": true}, {"annex_opened": true}, {"stop": "oxygen"}, {"expansion_stage": 1}, {"recruits": ["Hale"]}]:
		orders._on_away_finished({})
		_shown(orders, ZERO)
		orders._on_away_finished(report)
		_hidden(orders, str(report))
	orders._on_away_finished({})
	orders._on_away_progress(0, 100, 8)
	_hidden(orders, "catching up over a previous summary")
	game.ended = true
	orders._on_away_finished({})
	_hidden(orders, "ended vault")
	_dispose(game)


func _test_eight_rows() -> void:
	var game := _stocked()
	game.annex_meals = 8
	game.annex_salvage = 13
	var orders := game.player_orders
	var report := {
		"day_from": 8, "day_to": 20, "away_seconds": 10800, "capped": true, "all_steady": true,
		"meals_delta": -30, "salvage_delta": 48, "reclaimed_salvage": 120,
		"expansion_stage": 0, "expansion_meals": 30, "annex_salvage": 96,
	}
	var rows := [
		["Your vault ran 12 days while you were away", "lead"], ["Day 8 → Day 20", "muted"],
		["+48 salvage", "reward"], ["-30 meals", "loss"],
		["Reclaimers earned +120 salvage", "muted"], ["To Annex · 30 meals · 96 salvage", "muted"],
		["The crew are doing well", "body"], ["Time away beyond 3 h isn't counted.", "hint"],
	]
	_assert_equal(orders.away_summary(report), rows, "unchanged eight-row summary")
	orders._on_away_finished(report)
	await _layout()
	for index in rows.size():
		var line := orders.away_lines[index]
		_assert_true(line.is_visible_in_tree(), "row %d visible" % index)
		_assert_equal(line.text, rows[index][0], "row %d unchanged" % index)
		_assert_equal(line.get_line_count(), 1, "row %d fits" % index)
	_shown(orders, FUNDED)
	_check_fit(orders, "eight rows")
	_dispose(game)


func _test_crowded() -> void:
	var game := _stocked()
	game.annex_meals = 30
	game.annex_salvage = 149
	var orders := game.player_orders
	var report := {
		"day_from": 20, "day_to": 22, "capped": true, "all_steady": true,
		"meals_delta": 10, "salvage_delta": -12, "reclaimed_salvage": 4,
		"expansion_stage": 0, "expansion_meals": 6, "annex_salvage": 12,
		"claims": [{"title": "DAY 20", "reward": 20}], "claimed_salvage": 20,
	}
	var rows := [
		["Your vault ran 2 days while you were away", "lead"], ["Day 20 → Day 22", "muted"],
		["+10 meals", "reward"], ["-12 salvage · 12 spent on the Annex", "muted"],
		["Reclaimers earned +4 salvage", "muted"], ["To Annex · 6 meals · 12 salvage", "muted"],
		["MILESTONES  DAY 20 +20", "claims"], ["of which milestones +20 salvage", "muted"],
		["The crew are doing well", "body"], ["Time away beyond 3 h isn't counted.", "hint"],
	]
	_assert_equal(orders.away_summary(report), rows, "unchanged ten-row summary")
	orders._on_away_finished(report)
	await _layout()
	for index in rows.size():
		var line := orders.away_lines[index]
		_assert_true(line.is_visible_in_tree(), "row %d visible" % index)
		_assert_equal(line.text, rows[index][0], "row %d unchanged" % index)
		_assert_equal(line.get_line_count(), 1, "row %d fits" % index)
	_shown(orders, NEAR)
	_check_fit(orders, "ten rows")
	_dispose(game)


func _check_fit(orders: PlayerOrders, context: String) -> void:
	var label := _label(orders)
	var content := label.get_parent() as VBoxContainer
	var width := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var panel := orders.away_panel.get_global_rect()
	var view := Rect2(0, 0, 1280, 720)
	print("%s | separation %d | panel %s | text %.1f px" % [context, content.get_theme_constant("separation"), panel.size, width])
	_assert_true(width <= 466.0 and label.size.x <= 466.0, "progress fits content")
	_assert_equal(label.get_line_count(), 1, "progress stays on one line")
	_assert_equal(panel.size.x, 520.0, "fixed card width")
	if context == "ten rows":
		_assert_true(panel.size.y <= 408.0, "%s height %.1f must be <= 408 px" % [context, panel.size.y])
	else:
		_assert_true(panel.size.y < 360.0, "%s height %.1f must be below 360" % [context, panel.size.y])
	_assert_true(view.encloses(panel), "panel inside viewport")
	_assert_true(panel.get_center().distance_to(view.get_center()) <= 1.0, "panel centred")
	var bottom := panel.position.y
	for child: Control in content.get_children():
		if child.visible:
			var rect := child.get_global_rect()
			_assert_true(panel.encloses(rect) and rect.position.y >= bottom, "%s inside card without overlap" % child.name)
			bottom = rect.end.y
	_assert_true(panel.end.y - bottom <= 24.0, "no extra space below buttons")
	for button: Button in [orders.away_resume_button, orders.away_stay_button]:
		_assert_true(button.is_visible_in_tree() and not button.disabled, button.text + " reachable")
		_assert_true(panel.encloses(button.get_global_rect()), button.text + " contained")
