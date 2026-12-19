extends "res://tests/test_wing_ledger.gd"

# Reuse the ledger's PrivateSave launch, counting stores and real Keep Running fixture.
const TITLES := ["WING LEDGER", "WING LEDGER · UN-STARRED", "WING LEDGER · BELOW ★★★", "WING LEDGER · NO CHARTER"]
const BUTTONS := ["UN-STARRED ONLY", "BELOW ★★★", "NO ★ CHARTER", "ALL WINGS"]
const TOOLTIPS := [
	"Showing all recorded wings. Next: ungraded wings.",
	"Showing ungraded wings. Next: one- and two-star wins.",
	"Showing one- and two-star wins. Next: won wings without ★ CHARTER.",
	"Showing won wings below rank 13 (no ★ CHARTER yet). Next: all wings.",
]
const EXPECTED_KEYS := [
	["07-0999", "07-0014", "06-0013", "07-0012", "07-0777", "07-0001", "07-000A", "05-000B"],
	["07-000A", "05-000B"],
	["07-0014", "06-0013", "07-0777", "07-0001"],
	["07-0012", "07-0777", "07-0001", "07-000A"],
]


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_dir = "user://test_wing_ledger_filters_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_dir))
	for help: bool in [false, true]:
		var context := "HELP" if help else "opening"
		await _run_frame_case(context + " mouse and Enter cycle", _test_cycle.bind(help))
		await _run_frame_case(context + " empty views", _test_empty_views.bind(help))
		await _run_frame_case(context + " paging, Esc and reopen", _test_pages.bind(help))
	await _run_frame_case("legacy wins lack rank", _test_legacy_wins)
	await _run_frame_case("filtered SELECT on a returning briefing", _test_filtered_select)
	_remove_dir()
	_finish_suite("WING LEDGER FILTERS")


func _launch(records := "", best := "", save := "", checkpoint := "") -> VaultGame:
	var game := super._launch(records, best, save, checkpoint)
	game.audio_prefs_path = _path("prefs")
	game.idle_start_prefs_path = game.audio_prefs_path
	return game


func _open_ledger(records: String, help: bool) -> VaultGame:
	var best := _path("best")
	_write(best, _best_doc({"07-0777": _run_entry(true, 7, 280.0, 3)}))
	var game := _kr_vault() if help else _launch(records, best)
	var orders := game.player_orders
	if help:
		# Switch to the test catalog after the seal win has published to its own files.
		game.records_path = records
		game.best_path = best
		orders.help_button.pressed.emit()
	await _layout()
	_assert_true(_wings_shown(game) and orders.is_help_open() == help, "WINGS ▸ available in the requested briefing")
	_reset(game)
	orders.briefing_wings_button.pressed.emit()
	await _layout()
	_assert_true(orders.is_wing_ledger_open(), "WINGS ▸ opens the ledger")
	_assert_equal(_counts(game), [1, 1], "one snapshot of records and Best on open")
	_assert_equal(_attempts(game), [0, 0], "opening never writes records or Best")
	_reset(game)
	return game


func _click_filter(button: Button) -> void:
	var center := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	root.push_input(motion, true)
	await process_frame
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = center
		event.global_position = center
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame


func _rendered_keys(game: VaultGame) -> Array[String]:
	var keys: Array[String] = []
	for row: String in _row_texts(game):
		keys.append(row.get_slice(" · ", 0))
	return keys


func _assert_view(game: VaultGame, view: int) -> void:
	var orders := game.player_orders
	var button := orders.wing_ledger_filter_button
	var title := button.get_parent().get_node("WingLedgerTitle") as Label
	_assert_equal(title.text, TITLES[view], "title names current view")
	_assert_equal(button.text, BUTTONS[view], "button names next view")
	_assert_equal(button.tooltip_text, TOOLTIPS[view], "tooltip explains both views")
	if orders.is_help_open():
		_assert_view_only(orders)


func _text_width(control: Control, text: String) -> float:
	var font := control.get_theme_font("font")
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, control.get_theme_font_size("font_size")).x


func _assert_fit(game: VaultGame) -> void:
	var orders := game.player_orders
	var panel := orders.wing_ledger_panel.get_global_rect()
	var button := orders.wing_ledger_filter_button
	var title := button.get_parent().get_node("WingLedgerTitle") as Label
	var tr := title.get_global_rect()
	var br := button.get_global_rect()
	var tw := _text_width(title, title.text)
	var bw := _text_width(button, button.text)
	var viewport := game.get_viewport().get_visible_rect()
	_assert_equal(viewport.size, Vector2(1280, 720), "fit viewport")
	_assert_true(viewport.encloses(panel) and panel.size.x <= 640.0, "panel stays in viewport at base width or narrower")
	_assert_true(title.is_visible_in_tree() and button.is_visible_in_tree(), "title and filter visible")
	_assert_true(panel.encloses(tr) and panel.encloses(br) and not tr.intersects(br), "title and filter fit side by side")
	_assert_true(tw <= tr.size.x and bw <= br.size.x, "both rendered strings fit their controls")
	for slot: Dictionary in orders.wing_ledger_rows:
		var row := slot.row as Control
		if row.visible:
			_assert_true(panel.encloses(row.get_global_rect()), "%s inside panel" % row.name)
	for control: Control in [orders.wing_ledger_footer, orders.wing_ledger_close_button]:
		_assert_true(control.is_visible_in_tree() and panel.encloses(control.get_global_rect()), "%s visible inside panel" % control.name)
	for control: Control in [orders.wing_ledger_pager, orders.wing_ledger_empty]:
		if control.visible:
			_assert_true(panel.encloses(control.get_global_rect()), "%s inside panel" % control.name)
	print("FIT %s %s panel=%s min=%.1f title=%s text=%.1f filter=%s text=%.1f gap=%.1f rows=%d pager=%s footer=%s close=%s" % [
		"HELP" if orders.is_help_open() else "opening", title.text, panel, orders.wing_ledger_panel.get_combined_minimum_size().x,
		tr, tw, br, bw, br.position.x - tr.end.x, _row_texts(game).size(), orders.wing_ledger_pager.visible,
		orders.wing_ledger_footer.get_global_rect(), orders.wing_ledger_close_button.get_global_rect()])


func _test_cycle(help: bool) -> void:
	var wings := {
		"05-000B": _entry(false, null, 9),
		"07-000A": _entry(true, null, 8),
		"07-0001": _entry(true, 1, 7),
		"07-0777": _entry(true, 2, 7),
		"07-0012": _entry(true, 3, 7, false, 12),
		"06-0013": _entry(true, 1, 7, false, 13),
		"07-0014": _entry(true, 2, 7, false, 14),
		"07-0999": _entry(true, 3, 999, true, 999),
	}
	var game := await _open_ledger(_records(wings), help)
	var orders := game.player_orders
	var button := orders.wing_ledger_filter_button
	var files := [game.records_path, game.best_path, game.save_path, game.checkpoint_path, game.audio_prefs_path]
	var before := _mtimes(files)
	button.grab_focus()
	_assert_view(game, 0)
	_assert_equal(_rendered_keys(game), EXPECTED_KEYS[0], "all wings in ledger order")
	for mouse: bool in [true, false]:
		for view: int in [1, 2, 3, 0]:
			if mouse:
				await _click_filter(button)
			else:
				_key(game, KEY_ENTER)
			await _layout()
			_assert_equal(_focus(game), button, "one advance retains filter focus")
			_assert_view(game, view)
			_assert_equal(_rendered_keys(game), EXPECTED_KEYS[view], "%s membership and order" % TITLES[view])
			_assert_equal(orders.wing_ledger_header.text, "8 wings · 7 won · deepest 05 · CHARTER ★★★", "totals count all wings")
			_assert_equal(orders.wing_ledger_footer.text, "CHARTER 3/3 · every Keep Running starts with +3 marks.", "full CHARTER footer stays capped")
			if help:
				_assert_true(orders.is_help_open() and game.is_simulation_paused(), "HELP remains open and paused")
				orders._select_ledger_wing(EXPECTED_KEYS[view][0])
				_assert_equal([game.wing_seed, game.sublevel, orders.is_wing_ledger_open()], [WING, 7, true], "forced SELECT cannot change the live shift")
				if view != 1:
					_assert_true(_row_texts(game).any(func(row: String) -> bool: return row.begins_with("07-0777 ") and row.ends_with("ON DECK")), "filtered shift stays ON DECK")
			_assert_fit(game)
			_key(game, KEY_SPACE)
			_assert_equal([_focus(game), button.text, _rendered_keys(game)], [button, BUTTONS[view], EXPECTED_KEYS[view]], "Space does nothing")
	_assert_equal(_counts(game), [0, 0], "cycling never rereads records or Best")
	_assert_equal(_attempts(game), [0, 0], "cycling never writes records or Best")
	_assert_variants_equal(before, _mtimes(files), "no changes to records, Best, save, checkpoint or preferences")
	_dispose(game)


func _test_empty_views(help: bool) -> void:
	var wings := {}
	for i in 9:
		wings["07-%04X" % (i + 1)] = _entry(true, 3, 7, false, 13)
	var game := await _open_ledger(_records(wings), help)
	var orders := game.player_orders
	var button := orders.wing_ledger_filter_button
	var close := orders.wing_ledger_close_button
	var messages := [
		"Every recorded wing has a grade.",
		"No recorded wings have a one- or two-star grade.",
		"No won wings are missing ★ CHARTER.",
	]
	_assert_true(orders.wing_ledger_pager.visible, "nine graded CHARTER wins start with a pager")
	button.grab_focus()
	for index in messages.size():
		_key(game, KEY_ENTER)
		await _layout()
		_assert_view(game, index + 1)
		_assert_equal([orders.wing_ledger_empty.is_visible_in_tree(), orders.wing_ledger_empty.text], [true, messages[index]], "empty view message")
		_assert_true(_row_texts(game).is_empty() and not orders.wing_ledger_pager.visible, "no rows or pager")
		_assert_equal(_focus(game), button, "empty view retains focus")
		_assert_fit(game)
		_key(game, KEY_TAB)
		_assert_equal(_focus(game), close, "Tab reaches CLOSE")
		_key(game, KEY_TAB)
		_assert_equal(_focus(game), button, "Tab wraps to filter")
	_key(game, KEY_ENTER)
	_assert_view(game, 0)
	_assert_true(not orders.wing_ledger_empty.visible and orders.wing_ledger_pager.visible and _row_texts(game).size() == 8, "wrap restores page one")
	_dispose(game)


func _test_pages(help: bool) -> void:
	# 9 one-star wins, 8 three-star wins and 9 losses. Every view has a second page.
	var wings := _many(26, 17)
	for i in range(10, 18):
		wings["07-%04X" % i].best_stars = 3
	var game := await _open_ledger(_records(wings), help)
	var orders := game.player_orders
	var button := orders.wing_ledger_filter_button
	var first := ["PAGE 1/4", "PAGE 1/2", "PAGE 1/2", "PAGE 1/3"]
	var last := ["PAGE 4/4", "PAGE 2/2", "PAGE 2/2", "PAGE 3/3"]
	var tails := [["07-0013", "07-0012"], ["07-0012"], ["07-0001"], ["07-0001"]]
	for view in 4:
		_assert_view(game, view)
		_assert_true(orders.wing_ledger_pager.visible and _row_texts(game).size() == 8, "full first page with pager")
		_assert_equal(orders.wing_ledger_page_label.text, first[view], "page count uses the filtered total")
		_assert_equal(orders.wing_ledger_header.text, "26 wings · 17 won · deepest 06 · CHARTER ☆☆☆", "unfiltered header")
		_assert_equal(orders.wing_ledger_footer.text, "CHARTER 0/3 · A wing without ★ CHARTER that reaches rank 13 adds the next star.", "unfiltered footer")
		_assert_fit(game)
		for step in [3, 1, 1, 2][view]:
			orders.wing_ledger_next_button.pressed.emit()
		_assert_equal(orders.wing_ledger_page_label.text, last[view], "last page of this view")
		_assert_equal(_rendered_keys(game), tails[view], "last page contains exactly the remaining wings")
		_assert_true(orders.wing_ledger_next_button.disabled and not orders.wing_ledger_prev_button.disabled, "only previous enabled")
		button.pressed.emit()
		await _layout()
		_assert_equal([orders.ledger_page(), _focus(game)], [0, button], "changing views resets a nonzero page and keeps focus")
	_assert_view(game, 0)
	_assert_equal(orders.wing_ledger_page_label.text, "PAGE 1/4", "wrap resets ALL to page one")
	_assert_equal([_counts(game), _attempts(game)], [[0, 0], [0, 0]], "paging and cycling use the snapshot only")
	for view: int in [1, 2, 3]:
		for press in view:
			button.pressed.emit()
		orders.wing_ledger_next_button.pressed.emit()
		_assert_equal(orders.ledger_page(), 1, "leave filtered page two")
		_key(game, KEY_ESCAPE)
		_assert_equal([orders.is_wing_ledger_open(), orders.is_briefing_open(), orders.is_help_open(), _focus(game)],
			[false, true, help, orders.briefing_wings_button], "Esc closes only the ledger and returns focus to WINGS ▸")
		_key(game, KEY_ENTER)
		_assert_true(orders.is_wing_ledger_open(), "Enter on WINGS ▸ reopens")
		_assert_view(game, 0)
		_assert_equal(orders.wing_ledger_page_label.text, "PAGE 1/4", "reopen resets the view and page")
	_dispose(game)


func _test_legacy_wins() -> void:
	for version: int in [1, 2]:
		var wings := {
			"07-0001": {"ever_won": true, "best_stars": 3, "best_day": 7},
			"07-0002": {"ever_won": true, "best_stars": null, "best_day": 7},
			"07-0003": {"ever_won": false, "best_stars": null, "best_day": 6},
		}
		if version == 2:
			for record: Dictionary in wings.values():
				record.annex = false
		var game := await _open_ledger(_records(wings, version), false)
		for press in 3:
			game.player_orders.wing_ledger_filter_button.pressed.emit()
		_assert_view(game, 3)
		_assert_equal(_row_texts(game), ["07-0001 · ★★★ · DAY 7", "07-0002 · — · DAY 7"], "v%d missing ranks count as zero for both wins" % version)
		_dispose(game)


func _test_filtered_select() -> void:
	var saved := _save_fixture()
	var wings := {"06-0001": _entry(true, 3, 7), "05-0022": _entry(false, null, 5), "04-0033": _entry(false, null, 4)}
	var game := _launch(_records(wings), _path("best"), saved[0], saved[1])
	var orders := game.player_orders
	await _layout()
	_assert_true(orders.is_briefing_collapsed() and orders.is_continue_offered(), "returning LAUNCH offers CONTINUE")
	var before := _mtimes(saved)
	orders.briefing_wings_button.pressed.emit()
	orders.wing_ledger_filter_button.pressed.emit()
	_assert_equal(_rendered_keys(game), ["05-0022", "04-0033"], "only the losses remain")
	var unlocked := _row_for(game, "05-0022").button as Button
	var locked := _row_for(game, "04-0033").button as Button
	_assert_true(unlocked.is_visible_in_tree() and not unlocked.disabled and locked.disabled, "hidden 06 win unlocks 05 but not 04")
	_assert_equal(unlocked.pressed.get_connections().size(), 1, "reused slot has just one SELECT callback")
	unlocked.grab_focus()
	_key(game, KEY_ENTER)
	await _layout()
	_assert_equal([game.wing_seed, game.sublevel, orders.is_wing_ledger_open()], [0x0022, 5, false], "filtered SELECT picks 05-0022")
	_assert_true(orders.is_briefing_open() and orders._briefing_is_opening and game.tutorial_open, "no shift begins")
	_assert_true(orders._opening_context == PlayerOrders.Opening.LAUNCH and not orders.is_briefing_collapsed(), "LAUNCH expands")
	_assert_true(orders.wing_briefing_title.is_visible_in_tree() and orders.wing_briefing_title.text.begins_with("VAULT WING 05-0022"), "chosen wing on the briefing")
	_assert_true(orders.is_continue_offered() and orders.briefing_continue_button.is_visible_in_tree() and not orders.briefing_continue_button.disabled, "CONTINUE is still available")
	_assert_equal(_focus(game), orders.briefing_wings_button, "SELECT returns focus to WINGS ▸")
	_assert_variants_equal(before, _mtimes(saved), "save and checkpoint preserved")
	_dispose(game)
