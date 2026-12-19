extends "res://tests/contracts_base.gd"

const BEGIN_I := "Begin Deep Wing I to recruit Hale"
const ZERO := "Deep Wing I for Hale · Meals 0/40 · Salvage 0/240"
const FUNDED := "Deep Wing I for Hale · Meals 8/40 · Salvage 17/240"


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("dedicated label and initial state", _test_label)
	# Stop here on builds without the label, before any case dereferences it.
	if _failure_count == 0:
		await _run_frame_case("deposit, frozen totals and both actions", _test_deposit)
		await _run_frame_case("zero and partial funding without a deposit", _test_no_deposit)
		await _run_frame_case("begin hints, arrival and later quotas", _test_stages)
		await _run_frame_case("one and several floor cells short", _test_room)
		await _run_frame_case("waiting for air", _test_air)
		_run_case("Annex building and Eko arriving", _test_annex)
		_run_case("paid legacy Annex without Eko", _test_legacy)
		_run_case("crew guard before and after funding", _test_stops)
		_run_case("partial reports and consecutive cards", _test_gates)
		_run_case("completed Deep Wing and contracts", _test_complete)
		await _run_frame_case("eight and ten visible summary rows", _test_crowded)
	_finish_suite("WELCOME BACK DEEP WING PROGRESS")


func _spawn_game() -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	PrivateSave.apply(game)
	game.audio_prefs_path = game.save_path + ".prefs"
	game.idle_start_prefs_path = game.audio_prefs_path
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	game.set_process(false)
	return game


func _label(orders: PlayerOrders) -> Label:
	return orders.away_panel.find_child("AwayDeepWingProgress", true, false) as Label


func _hidden(orders: PlayerOrders, context: String) -> void:
	var label := _label(orders)
	_assert_false(label.visible, context + " hides the Deep Wing")
	_assert_equal(label.text, "", context + " clears the Deep Wing")
	if not orders.away_annex_label.visible:
		_assert_equal(label.get_parent().get_theme_constant("separation"), (3 if orders.away_contract_label.visible else 6), context + " restores spacing")


func _shown(orders: PlayerOrders, expected: String) -> void:
	var label := _label(orders)
	_assert_equal(orders.away_title.text, "WELCOME BACK", "settled summary")
	_assert_true(label.is_visible_in_tree(), "Deep Wing progress visible")
	_assert_equal(label.text, expected, "settled Deep Wing progress")
	_assert_false(orders.away_annex_label.visible, "no competing Annex line")
	_assert_equal(label.get_parent().get_theme_constant("separation"), 3, "compact Deep Wing spacing")


func _test_label() -> void:
	var game := _pre_win()
	var orders := game.player_orders
	var label := _label(orders)
	_assert_true(label != null, "AwayDeepWingProgress exists on the away card")
	if label != null:
		_assert_equal(orders.get("away_deep_label"), label, "named reference")
		_assert_equal(orders.away_lines.size(), 10, "original summary capacity")
		_assert_false(label in orders.away_lines, "progress is separate from summary rows")
		_assert_equal(label.get_parent(), orders.away_button_row.get_parent(), "same content VBox")
		_assert_equal(label.get_index(), orders.away_annex_label.get_index() + 1, "immediately after Annex")
		_assert_true(label.get_index() + 1 == orders.away_contract_label.get_index() and orders.away_contract_label.get_index() + 1 == orders.away_button_row.get_index(), "immediately before buttons")
		_assert_equal(label.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER, "centred")
		_assert_equal(label.get_theme_font_size("font_size"), 14, "font size")
		_assert_equal(label.get_theme_color("font_color"), Color("8faeb7"), "muted colour")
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


func _test_deposit() -> void:
	var game := _annex_open()
	var orders := game.player_orders
	var label := _label(orders)
	game.food_system.salvage = 400
	_assert_true(game.begin_deep_wing(), "begin I")
	game.deep_wing_meals = 3
	game.deep_wing_salvage = 12
	var report := game.run_away_catchup(100)
	await _layout()
	_assert_equal(orders.away_summary(report), [
		["The crew held the vault steady.", "lead"], ["To Deep Wing I · 5 meals · 5 salvage", "muted"],
	], "summary reports this absence only")
	_assert_true(orders.away_lines[1].is_visible_in_tree(), "deposit row visible")
	_assert_equal(orders.away_lines[1].text, "To Deep Wing I · 5 meals · 5 salvage", "original deposit row")
	_assert_equal([game.deep_wing_meals, game.deep_wing_salvage], [8, 17], "settled totals")
	_shown(orders, FUNDED)
	_check_fit(orders, "deposit", 2)
	_assert_equal(orders.get_viewport().gui_get_focus_owner(), orders.away_resume_button, "initial focus")
	_assert_equal(orders.away_resume_button.text, "RESUME VAULT", "resume action")
	_assert_equal(orders.away_stay_button.text, "STAY PAUSED", "pause action")
	var original := report.duplicate(true)
	var state := game.create_snapshot().duplicate(true)
	var files := _private_files()
	_assert_true(files.has(game.save_path.get_file()) and files.has(game.checkpoint_path.get_file()), "private saves exist")
	orders._on_away_finished(report)
	for index in 20:
		orders.refresh()
	_assert_equal(report, original, "rendering preserves the report")
	_assert_variants_equal(state, game.create_snapshot(), "rendering preserves the vault")
	_assert_equal(_private_files(), files, "rendering preserves private files")
	# Change the live counters to detect a refresh that silently recomputes the text.
	game.deep_wing_salvage = 18
	orders.refresh()
	_shown(orders, FUNDED)
	orders.away_stay_button.pressed.emit()
	_assert_true(game.user_paused and not orders.is_away_card_open(), "stay closes and pauses")
	_hidden(orders, "stay paused")
	_assert_true(game.start_away_catchup(1), "start next replay")
	_assert_equal(orders.away_title.text, "CATCHING UP", "progress card")
	_hidden(orders, "replay")
	game._advance_away_slice()
	_shown(orders, "Deep Wing I for Hale · Meals 8/40 · Salvage 18/240")
	_assert_equal(_label(orders), label, "one node across both cards")
	orders.away_resume_button.pressed.emit()
	_assert_false(game.user_paused or orders.is_away_card_open(), "resume closes and unpauses")
	_hidden(orders, "resume")
	_dispose(game)


func _test_no_deposit() -> void:
	var game := _annex_open()
	_assert_true(game.begin_deep_wing(), "begin I")
	game.food_system.meals = 0
	game.food_system.salvage = 0
	var report := game.run_away_catchup(100)
	await _layout()
	_assert_equal(game.player_orders.away_summary(report), [["The crew held the vault steady. Nothing changed.", "lead"]], "no deposit")
	_shown(game.player_orders, ZERO)
	_check_fit(game.player_orders, "no deposit", 1)
	game.player_orders.away_stay_button.pressed.emit()
	game.deep_wing_meals = 8
	game.deep_wing_salvage = 17
	report = game.run_away_catchup(1)
	_assert_equal([report.expansion_meals, report.deep_wing_salvage], [0, 0], "still no deposit")
	_shown(game.player_orders, FUNDED)
	_dispose(game)


func _test_stages() -> void:
	var game := _annex_open()
	var orders := game.player_orders
	game.run_away_catchup(50)
	await _layout()
	_shown(orders, BEGIN_I)
	_check_fit(orders, "begin I", 1)
	orders.away_stay_button.pressed.emit()
	game.food_system.salvage = 400
	_assert_true(game.begin_deep_wing(), "begin I")
	game.deep_wing_meals = 39
	game.deep_wing_salvage = 239
	var report := game.run_away_catchup(20)
	_assert_equal(report.recruits, ["Hale"], "Hale arrived")
	_assert_true(orders.away_lines[1].is_visible_in_tree(), "arrival visible")
	_assert_equal(orders.away_lines[1].text, "Deep Wing opened · Hale moved in", "reward row")
	_hidden(orders, "recruit arrival")
	orders.away_stay_button.pressed.emit()
	game.run_away_catchup(1)
	await _layout()
	_shown(orders, "Begin Deep Wing II to recruit Ines")
	_check_fit(orders, "begin II", 1)
	orders.away_stay_button.pressed.emit()
	_assert_true(game.begin_deep_wing(), "begin II")
	game.deep_wing_meals = 49
	game.deep_wing_salvage = 359
	game.run_away_catchup(1)
	await _layout()
	_shown(orders, "Deep Wing II for Ines · Meals 49/50 · Salvage 359/360")
	_check_fit(orders, "funding II", 1)
	orders.away_stay_button.pressed.emit()
	_add(game, AR)
	_regrid(game)
	game._advance_deep_wing(2.0)
	_assert_true(game.begin_deep_wing(), "begin III")
	game.deep_wing_meals = 60
	game.deep_wing_salvage = 539
	game.run_away_catchup(1)
	await _layout()
	_shown(orders, "Deep Wing III for Jory · Meals 60/60 · Salvage 539/540")
	_check_fit(orders, "funding III", 1)
	_dispose(game)


func _zone_all_but(game: VaultGame, remaining: int) -> void:
	var cells := game._annex_free_cells(9999)
	for index in range(cells.size() - remaining):
		game.map_grid.paint_stockpile(cells[index])


func _test_room() -> void:
	var game := _annex_open()
	game.food_system.salvage = 400
	_assert_true(game.begin_deep_wing(), "begin I")
	game.deep_wing_meals = 39
	game.deep_wing_salvage = 239
	_zone_all_but(game, 3)
	game.run_away_catchup(20)
	await _layout()
	_shown(game.player_orders, "Deep Wing I ready · Free 1 floor cell for Hale")
	_check_fit(game.player_orders, "one cell", 2)
	game.player_orders.away_stay_button.pressed.emit()
	_zone_all_but(game, 1)
	game.run_away_catchup(1)
	await _layout()
	_shown(game.player_orders, "Deep Wing I ready · Free 3 floor cells for Hale")
	_check_fit(game.player_orders, "three cells", 1)
	_dispose(game)


func _test_air() -> void:
	var game := _wing_open(3, VaultGame.PERK_VOLUNTEER)
	_add_recruit(game, game.deep_wing_recruit_id(1), "Hale")
	_add_recruit(game, game.deep_wing_recruit_id(2), "Ines")
	game.deep_wing_stage = 2
	_regrid(game)
	_assert_true(game.begin_deep_wing(), "begin III")
	game.deep_wing_meals = 60
	game.deep_wing_salvage = 540
	game.run_away_catchup(20)
	await _layout()
	_assert_true(game.deep_wing_waiting_for_air(), "floor free, short of air")
	_shown(game.player_orders, "Deep Wing III ready · Power another Air Recycler for Jory")
	_check_fit(game.player_orders, "air wait", 1)
	_dispose(game)


func _test_annex() -> void:
	var game := _running()
	var orders := game.player_orders
	game.annex_meals = 29
	game.annex_salvage = 149
	game.food_system.meals = 200
	game.food_system.salvage = 400
	orders._on_away_finished({})
	_assert_true(orders.away_annex_label.is_visible_in_tree(), "Annex still building")
	_assert_equal(orders.away_annex_label.text, "Annex for Eko · Meals 29/30 · Salvage 149/150", "Annex totals")
	_assert_equal(orders.away_button_row.get_parent().get_theme_constant("separation"), 3, "compact Annex spacing")
	_hidden(orders, "Annex building")
	var report := game.run_away_catchup(50)
	_assert_true(report.annex_opened and game.annex_resident() != null, "Eko arrived")
	_assert_equal(orders.away_lines[1].text, "Annex opened · Eko moved in", "Eko reward")
	_hidden(orders, "Eko arrival")
	_dispose(game)


func _test_legacy() -> void:
	var game := _annex_open()
	_zone_all_but(game, 0)
	var snapshot := game.create_snapshot()
	snapshot.residents.resize(4)
	_assert_true(game.apply_snapshot(snapshot), "paid Annex loads")
	_assert_true(game.deep_wing_available() and game.annex_resident() == null, "available before Eko can move in")
	var orders := game.player_orders
	orders._on_away_finished({})
	_assert_true(orders.away_annex_label.is_visible_in_tree(), "Annex wait visible")
	_assert_equal(orders.away_annex_label.text, "Annex ready · Free 4 floor cells for Eko", "legacy room text")
	_hidden(orders, "legacy Annex")
	# Suppress the Annex line independently to exercise the Eko check on its own.
	orders._on_away_finished({"expansion_stage": 1})
	_assert_false(orders.away_annex_label.visible, "no Annex line on a Deep Wing report")
	_hidden(orders, "Eko still missing")
	_dispose(game)


func _test_stops() -> void:
	var game := _annex_open()
	_assert_true(game.begin_deep_wing(), "begin I")
	game.residents[1].needs.food = 14.0
	var report := game.run_away_catchup(400)
	_assert_equal([report.ran_ticks, report.stop], [0, "food"], "tick-zero guard")
	_hidden(game.player_orders, "tick-zero stop")
	_dispose(game)
	game = _annex_open()
	game.food_system.salvage = 400
	_assert_true(game.begin_deep_wing(), "begin I")
	game.away_ticks_per_frame = 50
	_assert_true(game.start_away_catchup(333), "start healthy")
	game._advance_away_slice()
	game.oxygen_system.oxygen = 30.0
	game._advance_away_slice()
	_assert_equal([game._away_report.stop, game._away_report.deep_wing_salvage], ["oxygen", 2], "stop after funding")
	_hidden(game.player_orders, "mid-replay stop")
	_dispose(game)


func _test_gates() -> void:
	var game := _annex_open()
	var orders := game.player_orders
	for report: Dictionary in [{"rolled_back": true}, {"annex_opened": true}, {"stop": "food"}, {"recruits": ["Hale"]}]:
		orders._on_away_finished({})
		_shown(orders, BEGIN_I)
		orders._on_away_finished(report)
		_hidden(orders, str(report))
	orders._on_away_finished({})
	_shown(orders, BEGIN_I)
	orders._on_away_progress(0, 100, 8)
	_hidden(orders, "catching up over previous summary")
	_assert_true(game.begin_deep_wing(), "begin I")
	orders._on_away_finished({})
	_shown(orders, ZERO)
	game.ended = true
	orders._on_away_finished({})
	_hidden(orders, "ended vault")
	_dispose(game)


func _test_complete() -> void:
	var game := _unlocked()
	game.player_orders._on_away_finished({})
	_hidden(game.player_orders, "all recruits present")
	_signable(game)
	_assert_true(game.sign_contract(), "contract starts")
	game.player_orders._on_away_finished({})
	_hidden(game.player_orders, "contracts phase")
	_dispose(game)


func _test_crowded() -> void:
	var game := _annex_open()
	var orders := game.player_orders
	_assert_true(game.begin_deep_wing(), "begin I")
	var report := {
		"day_from": 8, "day_to": 20, "away_seconds": 10800, "capped": true, "all_steady": true,
		"meals_delta": -30, "salvage_delta": 48, "reclaimed_salvage": 120,
		"expansion_stage": 1, "expansion_meals": 6, "deep_wing_salvage": 12,
	}
	orders._on_away_finished(report)
	await _layout()
	_shown(orders, ZERO)
	_check_fit(orders, "crowded", 8)
	report = {
		"day_from": 20, "day_to": 22, "capped": true, "all_steady": true,
		"meals_delta": 10, "salvage_delta": -12, "reclaimed_salvage": 4,
		"expansion_stage": 1, "expansion_meals": 6, "deep_wing_salvage": 12,
		"claims": [{"title": "DAY 20", "reward": 20}], "claimed_salvage": 20,
	}
	orders._on_away_finished(report)
	await _layout()
	_shown(orders, ZERO)
	_check_fit(orders, "synthetic", 10)
	_dispose(game)


func _check_fit(orders: PlayerOrders, context: String, expected_rows: int) -> void:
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
	print("%s | rows %d | separation %d | panel %s | text %.1f px | label %.1f px" % [
		context, rows, content.get_theme_constant("separation"), panel.size, width, label.size.x])
	_assert_equal(rows, expected_rows, "all summary rows visible")
	_assert_true(width <= label.size.x and label.size.x <= 466.0, "progress fits content")
	_assert_equal(label.get_line_count(), 1, "progress stays on one line")
	_assert_equal(panel.size.x, 520.0, "fixed card width")
	if expected_rows == 10:
		_assert_true(panel.size.y <= 408.0, "%s height %.1f must be at most 408" % [context, panel.size.y])
	else:
		_assert_true(panel.size.y < 360.0, "%s height %.1f must be below 360" % [context, panel.size.y])
	_assert_true(view.encloses(panel), "panel inside viewport")
	_assert_true(panel.get_center().distance_to(view.get_center()) <= 1.0, "panel centred")
	var bottom := panel.position.y
	for child: Control in content.get_children():
		if child.visible:
			var rect := child.get_global_rect()
			_assert_true(panel.encloses(rect) and rect.position.y >= bottom, "%s contained without overlap" % child.name)
			bottom = rect.end.y
	_assert_true(panel.end.y - bottom <= 24.0, "no extra space below buttons")
	for button: Button in [orders.away_resume_button, orders.away_stay_button]:
		_assert_true(button.is_visible_in_tree() and not button.disabled, button.text + " reachable")
		_assert_true(panel.encloses(button.get_global_rect()), button.text + " contained")
