extends "res://tests/prime_works_base.gd"

# PRIME WORKS UI: the WORKS button on the AUTO-SIGN row (visibility, text, no taller than 75c2ff84's
# CheckBox row, pre-rank-4 card unchanged), the modal (real clicks, UPGRADE, Escape, Space, mutual
# exclusion with Work Priorities, every close, pause untouched, labels fit, no scroll), the Next line
# and its priority, the roster room at ten crew, WELCOME BACK and the rank-13 status fit.

const MIN_SCROLL_HEIGHT := 150.0
const MIN_SCROLL_WITH_ALSO := 125.0
# The AUTO-SIGN CheckBox row at 75c2ff84, measured there (1280x720, unlocked fixture): 284 x 17.
const BASE_ROW_HEIGHT := 17.0
const RAIL_WIDTH := 284.0
# 75c2ff84 geometry for the unlocked rank-3 fixture (measured there): the CheckBox and every visible card row.
const BASE_RANK3_IDLE := [Rect2(983, 154, 284, 18), Rect2(983, 174, 284, 8), Rect2(983, 184, 284, 32), Rect2(983, 218, 284, 17)]
const BASE_RANK3_RUNNING := [Rect2(983, 176, 284, 18), Rect2(983, 196, 284, 8), Rect2(983, 206, 284, 17), Rect2(983, 225, 284, 17)]


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("WORKS button visibility and text at ranks 3, 4, 5, 8, 13", _test_button)
	await _run_frame_case("the AUTO-SIGN row keeps 75c2ff84's height; labels fit 284 px; rank 3 card unchanged", _test_row)
	await _run_frame_case("rank 3 card geometry equals 75c2ff84's, idle and running", _test_base_geometry)
	await _run_frame_case("keyboard focus stays inside the modal and recovers after a purchase", _test_focus)
	await _run_frame_case("the roster keeps 150 px (125 px with Also) at ten crew", _test_roster)
	await _run_frame_case("modal: real-click open, titles, rows, UPGRADE buys one level, CLOSE", _test_modal)
	await _run_frame_case("modal labels fit at 1280x720 with no scroll", _test_modal_fit)
	await _run_frame_case("Escape closes without cancelling the tool; Space never buys", _test_keys)
	await _run_frame_case("mutual exclusion with Work Priorities; pause untouched", _test_exclusion)
	await _run_frame_case("closes on LOAD, new game, away, outcome, Help and breach warning", _test_closes)
	await _run_frame_case("Next 'open Prime Works' only when purchasable, below milestones / Mk II / Reclaimer place", _test_next)
	await _run_frame_case("WELCOME BACK names the marks from a real replay; the rank-13 status fits", _test_welcome_status)
	_finish_suite("PRIME WORKS UI")


func _ten() -> VaultGame:
	var game := _wing_open(3, VaultGame.PERK_VOLUNTEER)
	_add(game, AR)
	_add(game, AR)
	_regrid(game)
	game = _unlocked(0, 200, game)
	_assert_equal(game.get_alive_count(), 10, "fixture: ten crew")
	game.selected_breach = false
	game.selected_resident_id = -1
	game.selected_building_id = -1
	return game


func _text_width(control: Control, text: String) -> float:
	var font := control.get_theme_font("font")
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, control.get_theme_font_size("font_size")).x


func _fits(control: Control, text: String, label: String) -> void:
	var style := control.get_theme_stylebox("normal")
	var pad := style.get_minimum_size().x if style != null else 0.0
	var width := _text_width(control, text)
	_assert_true(width + pad <= control.size.x + 0.5, "%s: '%s' fits (%.0f + %.0f in %.0f)" % [label, text, width, pad, control.size.x])


func _press_key(game: VaultGame, keycode: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		game.get_viewport().push_input(event, true)
		await process_frame


func _test_button() -> void:
	var game := _unlocked()
	var orders := game.player_orders
	var button: Button = orders.prime_works_button
	_assert_equal(str(button.name), "PrimeWorksButton", "named PrimeWorksButton")
	_assert_true(button.flat, "flat")
	_assert_equal(button.get_theme_font_size("font_size"), 12, "12 px")
	_assert_equal(button.custom_minimum_size.y, 0.0, "no minimum height")
	_assert_equal(str(orders.contract_auto_row.name), "ContractAutoRow", "the row is ContractAutoRow")
	_assert_equal(orders.contract_auto_row.get_theme_constant("separation"), 4, "separation 4")
	_assert_true(button.get_parent() == orders.contract_auto_row and orders.contract_auto_box.get_parent() == orders.contract_auto_row, "both on the row")
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var style := button.get_theme_stylebox(state)
		_assert_true(style is StyleBoxEmpty and style.content_margin_top == 0 and style.content_margin_bottom == 0 and style.content_margin_left == 2 and style.content_margin_right == 2, "%s: tight stylebox" % state)
	for row: Array in [[3, 0, 0, false, ""], [4, 0, 0, true, "WORKS"], [5, 0, 0, true, "WORKS · 1"], [8, 0, 0, true, "WORKS · 3"], [8, 2, 1, true, "WORKS"], [13, 3, 2, true, "WORKS · 1"], [13, 3, 3, true, "WORKS · DONE"], [999, 3, 3, true, "WORKS · DONE"]]:
		game.contracts_done = int(row[0])
		game.prime_expansion = int(row[1])
		game.prime_broker = int(row[2])
		orders.refresh()
		await _layout()
		_assert_equal(button.is_visible_in_tree(), bool(row[3]), "rank %d %d/%d: visible %s" % [int(row[0]), int(row[1]), int(row[2]), str(row[3])])
		if bool(row[3]):
			_assert_equal(button.text, str(row[4]), "rank %d %d/%d: '%s'" % [int(row[0]), int(row[1]), int(row[2]), str(row[4])])
	# Running contract: the row (and the button) still show.
	game.contracts_done = 5
	game.prime_expansion = 0
	game.prime_broker = 0
	_signable_now(game)
	_assert_true(game.sign_contract(), "fixture: contract 6 signs")
	orders.refresh()
	await _layout()
	_assert_true(button.is_visible_in_tree() and button.text == "WORKS · 1", "running: WORKS · 1 shows")
	_dispose(game)


func _test_row() -> void:
	var game := _ten()
	var orders := game.player_orders
	var row: HBoxContainer = orders.contract_auto_row
	var box: CheckBox = orders.contract_auto_box
	for state: Array in [[3, 0, 0], [4, 0, 0], [8, 0, 0], [13, 3, 3]]:
		game.contracts_done = int(state[0])
		game.prime_expansion = int(state[1])
		game.prime_broker = int(state[2])
		orders.refresh()
		await _layout()
		_assert_equal(row.get_combined_minimum_size().y, BASE_ROW_HEIGHT, "rank %d: the row is 75c2ff84's %d px" % [int(state[0]), int(BASE_ROW_HEIGHT)])
		_assert_equal(row.size.y, BASE_ROW_HEIGHT, "rank %d: laid out at %d px" % [int(state[0]), int(BASE_ROW_HEIGHT)])
		_assert_true(row.size.x <= RAIL_WIDTH + 0.5, "rank %d: the row fits the 284 px rail (%.0f)" % [int(state[0]), row.size.x])
		_fits(box, "AUTO-SIGN", "rank %d AUTO-SIGN" % int(state[0]))
		if orders.prime_works_button.visible:
			_fits(orders.prime_works_button, orders.prime_works_button.text, "rank %d WORKS" % int(state[0]))
			var widest := box.get_combined_minimum_size().x + 4.0 + _text_width(orders.prime_works_button, "WORKS · DONE") + 4.0
			_assert_true(widest <= RAIL_WIDTH, "rank %d: AUTO-SIGN + 'WORKS · DONE' fit 284 px (%.0f)" % [int(state[0]), widest])
			_assert_true(orders.prime_works_button.get_global_rect().end.x <= row.get_global_rect().end.x + 0.5, "the button stays on the row")
	# Rank 3: the hidden button takes no space; the CheckBox keeps the bare row's rect.
	game.contracts_done = 3
	game.prime_expansion = 0
	game.prime_broker = 0
	orders.refresh()
	await _layout()
	_assert_false(orders.prime_works_button.visible, "rank 3: hidden")
	_assert_equal(row.get_global_rect(), BASE_RANK3_IDLE[-1], "rank 3: the row keeps its 284 x 17 rect")
	_assert_equal([box.get_rect(), orders.contract_reserve_minus.get_rect(), orders.contract_reserve_label.get_rect(), orders.contract_reserve_plus.get_rect()],
		[Rect2(0, 0, 192, 17), Rect2(196, 0, 17, 17), Rect2(217, 0, 46, 17), Rect2(267, 0, 17, 17)], "rank 3: checkbox and reserve fill the row with 4 px gaps")
	var rects: Array = []
	for child: Node in orders.annex_box.get_children():
		rects.append([child.name, (child as Control).visible, (child as Control).get_global_rect()])
	var min_card := orders.annex_box.get_combined_minimum_size()
	var box_rect := box.get_global_rect()
	row.remove_child(orders.prime_works_button)
	await _layout()
	var after: Array = []
	for child: Node in orders.annex_box.get_children():
		after.append([child.name, (child as Control).visible, (child as Control).get_global_rect()])
	_assert_variants_equal(after, rects, "rank 3: every card row keeps its rect without the button")
	_assert_equal(orders.annex_box.get_combined_minimum_size(), min_card, "rank 3: the card's minimum size is unchanged")
	_assert_equal(box.get_global_rect(), box_rect, "rank 3: the CheckBox rect is unchanged")
	row.add_child(orders.prime_works_button)
	_dispose(game)


func _test_base_geometry() -> void:
	for running: bool in [false, true]:
		var game := _unlocked()
		game.contracts_done = 3
		if running:
			_signable_now(game)
			_assert_true(game.sign_contract(), "fixture: contract 4 signs")
		game.player_orders.refresh()
		await _layout()
		var rows: Array = []
		for child: Node in game.player_orders.annex_box.get_children():
			if (child as Control).visible:
				rows.append((child as Control).get_global_rect())
		var label := "running" if running else "idle"
		if running:
			var payoff := game.player_orders.annex_box.get_node_or_null("ContractPayoff") as Label
			_assert_true(payoff != null and payoff.is_visible_in_tree(), "rank 3 running: ContractPayoff visible")
		_assert_variants_equal(rows, BASE_RANK3_RUNNING if running else BASE_RANK3_IDLE, "rank 3 %s: card rows at 75c2ff84's rects" % label)
		var box_rect: Rect2 = (BASE_RANK3_RUNNING if running else BASE_RANK3_IDLE)[-1]
		_assert_equal(game.player_orders.contract_auto_row.get_global_rect(), box_rect, "rank 3 %s: AUTO-SIGN and reserve at 75c2ff84's rect" % label)
		var orders := game.player_orders
		for control: Control in [orders.contract_auto_box, orders.contract_reserve_minus, orders.contract_reserve_label, orders.contract_reserve_plus]:
			_assert_true(control.is_visible_in_tree(), "rank 3 %s: %s visible" % [label, control.name])
		_assert_equal([orders.contract_auto_box.get_rect(), orders.contract_reserve_minus.get_rect(), orders.contract_reserve_label.get_rect(), orders.contract_reserve_plus.get_rect()],
			[Rect2(0, 0, 192, 17), Rect2(196, 0, 17, 17), Rect2(217, 0, 46, 17), Rect2(267, 0, 17, 17)], "rank 3 %s: checkbox and reserve fill the row with 4 px gaps" % label)
		_dispose(game)


func _test_focus() -> void:
	var game := _prime(6)
	var orders := game.player_orders
	orders.refresh()
	orders.show_prime_works(true)
	await _layout()
	var overlay: Control = orders.prime_works_overlay
	var owner := game.get_viewport().gui_get_focus_owner()
	_assert_true(owner == _upgrade(game, "expansion"), "opening focuses the first UPGRADE")
	for control: Control in [_upgrade(game, "expansion"), _upgrade(game, "broker"), orders.prime_works_close_button]:
		for property: String in ["focus_next", "focus_previous", "focus_neighbor_left", "focus_neighbor_right", "focus_neighbor_top", "focus_neighbor_bottom"]:
			var path: NodePath = control.get(property)
			var target := control.get_node_or_null(path) if not path.is_empty() else null
			_assert_true(target != null and overlay.is_ancestor_of(target), "%s.%s points inside the modal" % [control.name, property])
	for key: Key in [KEY_TAB, KEY_TAB, KEY_TAB, KEY_TAB, KEY_DOWN, KEY_RIGHT, KEY_UP, KEY_LEFT]:
		await _press_key(game, key)
		owner = game.get_viewport().gui_get_focus_owner()
		_assert_true(owner != null and overlay.is_ancestor_of(owner), "%s keeps focus inside the modal (%s)" % [OS.get_keycode_string(key), str(owner.name) if owner != null else "none"])
	var shift := InputEventKey.new()
	shift.keycode = KEY_TAB
	shift.shift_pressed = true
	shift.pressed = true
	game.get_viewport().push_input(shift, true)
	await process_frame
	owner = game.get_viewport().gui_get_focus_owner()
	_assert_true(owner != null and overlay.is_ancestor_of(owner), "Shift+Tab keeps focus inside the modal")
	_assert_true(game.buy_prime("expansion") and game.buy_prime("broker"), "fixture: both marks spent")
	orders.refresh()
	await _layout()
	owner = game.get_viewport().gui_get_focus_owner()
	_assert_true(owner == orders.prime_works_close_button, "with the UPGRADEs disabled focus recovers to CLOSE")
	for key: Key in [KEY_TAB, KEY_DOWN]:
		await _press_key(game, key)
		_assert_true(game.get_viewport().gui_get_focus_owner() == orders.prime_works_close_button, "%s stays on CLOSE" % OS.get_keycode_string(key))
	var auto := game.contract_auto
	await _press_key(game, KEY_ENTER)
	_assert_false(orders.is_prime_works_open(), "Enter activates CLOSE")
	_assert_equal(game.contract_auto, auto, "no background control was activated")
	_dispose(game)


func _also_shown(game: VaultGame) -> bool:
	for label: Label in game.player_orders.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text.begins_with("Also:"):
			return true
	return false


func _fit_everything(game: VaultGame) -> void:
	var target: VaultBuilding = game.player_orders._upgrade_offer_target()
	var guard := 0
	while target != null and guard < 40:
		guard += 1
		target.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
		target = game.player_orders._upgrade_offer_target()
	for building: VaultBuilding in game.buildings:
		if building.complete and building.upgrade_tier < VaultBuilding.UPGRADE_TIER_MAX and building.get_upgrade_cost() > 0:
			building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX


func _roster(game: VaultGame, label: String, minimum: float) -> void:
	game.player_orders.refresh()
	await _layout()
	var height := game.player_orders.right_scroll.size.y
	print("ROSTER %s: %.1f" % [label, height])
	_assert_true(height >= minimum, "%s: the roster scroll keeps %d px (%.1f)" % [label, int(minimum), height])


func _test_roster() -> void:
	var game := _ten()
	game.contracts_done = 4
	_signable_now(game)
	game.player_orders.refresh()
	await _layout()
	_assert_true(_also_shown(game), "fixture: the Also line shows at ten crew")
	await _roster(game, "rank 4 idle with Also + WORKS", MIN_SCROLL_WITH_ALSO)
	_fit_everything(game)
	for state: Array in [[4, 0, 0, false], [5, 0, 0, false], [5, 0, 0, true], [8, 1, 1, false], [13, 3, 3, false], [13, 3, 3, true], [999, 3, 3, false]]:
		game.contract_active = false
		game.contract_elapsed = 0.0
		game.contracts_done = int(state[0])
		game.prime_expansion = int(state[1])
		game.prime_broker = int(state[2])
		_signable_now(game)
		if bool(state[3]):
			_assert_true(game.sign_contract(), "fixture: signs")
		game.player_orders.refresh()
		await _layout()
		_assert_false(_also_shown(game), "fixture: no Also line once everything is fitted")
		await _roster(game, "rank %d %d/%d%s" % [int(state[0]), int(state[1]), int(state[2]), " running" if bool(state[3]) else ""], MIN_SCROLL_HEIGHT)
	_dispose(game)


func _row_effect(game: VaultGame, track: String) -> String:
	return (game.player_orders.prime_works_rows[track].effect as Label).text


func _upgrade(game: VaultGame, track: String) -> Button:
	return game.player_orders.prime_works_rows[track].button as Button


func _test_modal() -> void:
	var game := _prime(6)
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	_assert_false(orders.is_prime_works_open(), "closed at start")
	await _click(game, orders.prime_works_button)
	_assert_true(orders.is_prime_works_open(), "a real click on WORKS opens it")
	await _layout()
	_assert_equal(str(orders.prime_works_panel.name), "PrimeWorksPanel", "named PrimeWorksPanel")
	_assert_equal(orders.prime_works_title.text, "PRIME WORKS · 2 marks", "title with 2 marks")
	_assert_equal(_row_effect(game, "expansion"), "Reclaimer slots 8 -> 9", "EXPANSION line")
	_assert_equal(_row_effect(game, "broker"), "Contracts 0% off -> 10% off", "BROKER line")
	_assert_equal(_row_effect(game, "quick"), "Contracts run 6:00 · 5:00 at rank 7", "QUICK TURN line")
	_assert_false(orders.prime_works_rows.quick.has("button"), "QUICK TURN has no button")
	_assert_equal(orders.prime_works_footer.text, "Marks at ranks 5, 6, 8, 9, 11, 12. QUICK TURN arrives by itself at ranks 7, 10, 13.", "footer")
	_assert_equal(orders.prime_works_footer.get_theme_font_size("font_size"), 14, "footer 14 px")
	_assert_equal(_upgrade(game, "expansion").text, "UPGRADE · 1 mark", "UPGRADE label")
	var paused := game.user_paused
	await _click(game, _upgrade(game, "expansion"))
	_assert_equal([game.prime_expansion, game.prime_broker, game.prime_marks_available()], [1, 0, 1], "a real click on UPGRADE buys exactly one EXPANSION level")
	await _layout()
	_assert_equal(_row_effect(game, "expansion"), "Reclaimer slots 9 -> 10", "the modal refreshes: 9 -> 10")
	_assert_equal(orders.prime_works_title.text, "PRIME WORKS · 1 mark", "title with 1 mark")
	_assert_equal((orders.prime_works_rows.expansion.pips[0] as ColorRect).color, Color("efc56b"), "the first pip fills")
	_assert_equal((orders.prime_works_rows.expansion.pips[1] as ColorRect).color, Color("2c3a40"), "the second stays empty")
	_assert_equal(orders.prime_works_button.text, "WORKS · 1", "the card button refreshes")
	await _click(game, _upgrade(game, "broker"))
	_assert_equal([game.prime_expansion, game.prime_broker, game.prime_marks_available()], [1, 1, 0], "BROKER 1 by click")
	await _layout()
	_assert_equal(orders.prime_works_title.text, "PRIME WORKS · next mark at rank 8", "no marks: next mark at rank 8")
	_assert_true(_upgrade(game, "expansion").disabled and _upgrade(game, "broker").disabled, "UPGRADE disabled with no mark")
	await _click(game, _upgrade(game, "expansion"))
	_assert_equal(game.prime_expansion, 1, "a disabled UPGRADE buys nothing")
	_assert_equal(game.user_paused, paused, "pause untouched by the clicks")
	await _click(game, orders.prime_works_close_button)
	_assert_false(orders.is_prime_works_open(), "CLOSE closes it")
	# Maxed and complete.
	game.contracts_done = 13
	game.prime_expansion = 3
	game.prime_broker = 3
	orders.refresh()
	orders.show_prime_works(true)
	await _layout()
	_assert_equal(orders.prime_works_title.text, "PRIME WORKS COMPLETE", "complete title")
	_assert_equal(_row_effect(game, "expansion"), "Reclaimer slots 11", "EXPANSION maxed")
	_assert_equal(_row_effect(game, "broker"), "Contracts 30% off", "BROKER maxed")
	_assert_equal(_row_effect(game, "quick"), "Contracts run 3:00", "QUICK TURN maxed")
	_assert_false(_upgrade(game, "expansion").visible or _upgrade(game, "broker").visible, "UPGRADE hidden at 3")
	game.contracts_done = 10
	game.prime_expansion = 2
	game.prime_broker = 1
	orders.refresh()
	await _layout()
	_assert_equal(_row_effect(game, "quick"), "Contracts run 4:00 · 3:00 at rank 13", "QUICK TURN 2 line")
	_assert_equal(_row_effect(game, "broker"), "Contracts 10% off -> 20% off", "BROKER 1 line")
	_assert_equal(orders.prime_works_title.text, "PRIME WORKS · 1 mark", "rank 10: one mark")
	game.contracts_done = 12
	game.prime_expansion = 3
	game.prime_broker = 3
	orders.refresh()
	await _layout()
	_assert_equal(orders.prime_works_title.text, "PRIME WORKS · complete at rank 13", "all six spent before rank 13")
	orders.show_prime_works(false)
	_dispose(game)


func _test_modal_fit() -> void:
	for state: Array in [[5, 0, 0], [7, 1, 1], [10, 2, 1], [13, 3, 3], [999, 3, 2]]:
		var game := _prime(int(state[0]), int(state[1]), int(state[2]))
		game.player_orders.refresh()
		game.player_orders.show_prime_works(true)
		await _layout()
		var panel: PanelContainer = game.player_orders.prime_works_panel
		var screen := Rect2(Vector2.ZERO, Vector2(1280, 720))
		_assert_true(screen.encloses(panel.get_global_rect()), "rank %d: the panel is on screen (%s)" % [int(state[0]), str(panel.get_global_rect())])
		_assert_equal(panel.find_children("*", "ScrollContainer", true, false).size(), 0, "rank %d: no scroll" % int(state[0]))
		for label: Label in panel.find_children("*", "Label", true, false):
			if not label.is_visible_in_tree() or label.autowrap_mode != TextServer.AUTOWRAP_OFF:
				continue
			_assert_true(_text_width(label, label.text) <= label.size.x + 0.5, "rank %d: '%s' fits (%.0f in %.0f)" % [int(state[0]), label.text, _text_width(label, label.text), label.size.x])
			_assert_false(label.text.contains("★") or label.text.contains("Ⅰ"), "Arabic numerals only")
		for button: Button in panel.find_children("*", "Button", true, false):
			if button.is_visible_in_tree():
				_fits(button, button.text, "rank %d button" % int(state[0]))
		var footer: Label = game.player_orders.prime_works_footer
		_assert_true(footer.get_line_count() <= 2, "the footer wraps to at most 2 lines")
		game.player_orders.show_prime_works(false)
		_dispose(game)


func _test_keys() -> void:
	var game := _prime(8, 0, 0, 500)
	var orders := game.player_orders
	game.set_tool("dig")
	_assert_equal(game.active_tool, "dig", "fixture: the dig tool is armed")
	orders.refresh()
	orders.show_prime_works(true)
	await _layout()
	_assert_true(orders.is_prime_works_open(), "fixture: open")
	_assert_equal(game.active_tool, "dig", "opening keeps the tool")
	var upgrade := _upgrade(game, "broker")
	upgrade.grab_focus()
	await process_frame
	_assert_true(upgrade.has_focus(), "fixture: UPGRADE has focus")
	var paused := game.user_paused
	await _press_key(game, KEY_SPACE)
	_assert_equal([game.prime_expansion, game.prime_broker, game.prime_marks_available()], [0, 0, 3], "Space never buys the focused UPGRADE")
	_assert_equal(game.user_paused, not paused, "Space keeps its pause meaning")
	await _press_key(game, KEY_SPACE)
	_assert_equal(game.user_paused, paused, "and toggles back")
	_assert_true(orders.is_prime_works_open(), "Space does not close it")
	await _press_key(game, KEY_ESCAPE)
	_assert_false(orders.is_prime_works_open(), "Escape closes it")
	_assert_equal(game.active_tool, "dig", "Escape does not cancel the map tool")
	_assert_equal(game.user_paused, paused, "Escape leaves pause alone")
	await _press_key(game, KEY_ESCAPE)
	_assert_equal(game.active_tool, "select", "with the modal closed Escape cancels the tool as before")
	_dispose(game)


func _test_exclusion() -> void:
	var game := _prime(6)
	var orders := game.player_orders
	orders.refresh()
	for paused: bool in [false, true]:
		game.user_paused = paused
		orders.show_prime_works(true)
		_assert_equal(game.user_paused, paused, "opening keeps pause %s" % str(paused))
		orders.show_prime_works(false)
		_assert_equal(game.user_paused, paused, "closing keeps pause %s" % str(paused))
	orders.show_prime_works(true)
	_assert_true(orders.is_prime_works_open(), "fixture: Prime Works open")
	orders.toggle_work_priorities()
	_assert_true(orders.is_work_priorities_open(), "Work Priorities opens")
	_assert_false(orders.is_prime_works_open(), "and closes Prime Works")
	orders.show_prime_works(true)
	_assert_true(orders.is_prime_works_open(), "Prime Works opens")
	_assert_false(orders.is_work_priorities_open(), "and closes Work Priorities")
	await _layout()
	# Clicks behind the modal reach nothing: the card's AUTO-SIGN under the backdrop stays off.
	var box: CheckBox = orders.contract_auto_box
	var auto := game.contract_auto
	await _click(game, box)
	_assert_equal(game.contract_auto, auto, "a click behind the modal changes nothing")
	_assert_false(game.toggle_resident_draft(game.residents[0].resident_id), "draft is refused behind the modal")
	_assert_false(orders._resident_commands_blocked() == false, "resident commands are blocked")
	orders.show_prime_works(false)
	_dispose(game)


func _test_closes() -> void:
	var game := _prime(6)
	var orders := game.player_orders
	orders.refresh()
	_assert_true(game.save_game(false), "fixture: saved")
	orders.show_prime_works(true)
	_assert_true(game.load_game(), "LOAD")
	_assert_false(orders.is_prime_works_open(), "closes on LOAD")
	orders.refresh()
	orders.show_prime_works(true)
	_assert_true(orders.is_prime_works_open(), "fixture: open again")
	orders.show_briefing(true, false)
	_assert_false(orders.is_prime_works_open(), "closes on Help")
	orders.show_briefing(false)
	orders.show_prime_works(true)
	orders.show_breach_warning(true)
	_assert_false(orders.is_prime_works_open(), "closes on the breach warning")
	orders.show_breach_warning(false)
	orders.show_prime_works(true)
	orders.show_outcome(false, 0)
	_assert_false(orders.is_prime_works_open(), "closes on the outcome")
	orders.hide_outcome()
	orders.show_prime_works(true)
	game.away_ticks_per_frame = 1
	_assert_true(game.start_away_catchup(40), "fixture: away starts")
	_assert_false(orders.is_prime_works_open(), "closes when away starts")
	while game.away_active():
		game._run_away_tick()
	orders.show_prime_works(true)
	_assert_false(orders.is_prime_works_open(), "WELCOME BACK up: refuses like Help")
	orders._close_away_card(false)
	orders.show_prime_works(true)
	_assert_true(orders.is_prime_works_open(), "fixture: open after away")
	game.new_game()
	_assert_false(orders.is_prime_works_open(), "closes on new game")
	_dispose(game)
	var ended := _prime(6)
	ended.ended = true
	ended.player_orders.show_prime_works(true)
	_assert_false(ended.player_orders.is_prime_works_open(), "never opens on an ended vault")
	_dispose(ended)


func _mk2_all(game: VaultGame) -> void:
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX


func _next_fixture(done: int, reclaimers: int) -> VaultGame:
	var game := _calm_fallback()
	game.deep_wing_stage = game.deep_wing_stages()
	game.contracts_done = done
	for count in 4:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for count in reclaimers:
		_reclaimer(game)
	_mk2_all(game)
	_regrid(game)
	_calm(game)
	return game


func _test_next() -> void:
	var game := _next_fixture(5, 8)
	_assert_true(game.contracts_unlocked(), "fixture: contracts open")
	game.food_system.salvage = 10
	var step := game.player_orders.keep_running_default_step()
	_assert_equal(step.text, "Next: YOU open Prime Works · THEY grow the vault", "a mark to spend: the Prime Works line")
	_assert_equal(step.tool, "select", "the select tool")
	_assert_equal(_next(game), "Next: YOU open Prime Works · THEY grow the vault", "the live Next shows it")
	_signable_now(game)
	_assert_equal(game.player_orders.keep_running_default_step().text, "Next: YOU open Prime Works · THEY grow the vault", "it comes before the sign line")
	_assert_true(game.buy_prime("broker"), "spend the mark")
	_assert_equal(game.player_orders.keep_running_default_step().text, "Next: YOU sign Contract 6 · THEY run it", "nothing to buy: the contract line")
	game.contracts_done = 4
	game.prime_broker = 0
	_signable_now(game)
	_assert_equal(game.player_orders.keep_running_default_step().text, "Next: YOU sign Contract 5 · THEY run it", "rank 4: no mark, no Prime line")
	game.contracts_done = 999
	game.prime_expansion = 3
	game.prime_broker = 2
	game.food_system.salvage = 10
	_assert_equal(game.player_orders.keep_running_default_step().text, "Next: YOU open Prime Works · THEY grow the vault", "rank 999 with a mark left")
	game.prime_broker = 3
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.RECLAIMER_NEXT.full, "complete: never the Prime line")
	_dispose(game)
	# Reclaimer place outranks it.
	var place := _next_fixture(5, 7)
	place.food_system.salvage = 500
	_assert_equal(place.player_orders.keep_running_default_step().text, PlayerOrders.RECLAIMER_NEXT.more % [8, 8], "placing Reclaimer 8 outranks Prime Works")
	_dispose(place)
	# Mk II outranks it on the live label.
	var mk2 := _unlocked()
	mk2.contracts_done = 5
	for count in 5:
		_add(mk2, VaultBuilding.Kind.GENERATOR)
	for count in 8:
		_reclaimer(mk2)
	_regrid(mk2)
	_stock(mk2, 30, 200)
	_calm(mk2)
	var now: float = mk2.player_orders._survival_tip_sim_time()
	for resident: VaultResident in mk2.residents:
		resident.state = "Idle"
		mk2.player_orders._idle_crew_since[resident.get_instance_id()] = now - PlayerOrders.IDLE_CREW_WINDOW_S
	mk2.food_system.salvage = 400
	var base := mk2.player_orders.keep_running_default_step()
	_assert_equal(base.text, "Next: YOU open Prime Works · THEY grow the vault", "fixture: the calm fallback is the Prime line")
	var text: String = mk2.player_orders._choose_salvage_next_step(base).text
	_assert_true(text.contains("Mk II"), "an affordable Mk II fit outranks Prime Works: %s" % text)
	_dispose(mk2)
	# Milestones outrank it.
	var mile := _unlocked()
	mile.contracts_done = 5
	for kind: int in [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(mile, kind)
	for count in 8:
		_reclaimer(mile).upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	_regrid(mile)
	_calm(mile)
	var left := DayCycle.SECONDS_PER_DAY - fmod(mile.keep_running_seconds, DayCycle.SECONDS_PER_DAY) + 0.05
	mile._advance_keep_running(left)
	var status := mile.milestone_status()
	if mile.milestones_active() and not str(status.next_text).is_empty():
		_assert_equal(mile.player_orders.keep_running_default_step().text, str(status.next_text), "a milestone Next outranks Prime Works")
	else:
		_assert_true(false, "fixture: a milestone names its Next")
	_dispose(mile)


func _assert_contract_fit(label: Label, branch: String) -> void:
	var width := _text_width(label, label.text)
	var size := label.get_theme_font_size("font_size")
	print("WELCOME BACK %s width %.0f font %d  %s" % [branch, width, size, label.text])
	_assert_true(width <= 466.0 and width <= label.size.x + 0.5, "the contracts line fits the card")
	_assert_equal(label.get_line_count(), 1, "contracts stay on one line after layout")
	_assert_equal(label.get_theme_color("font_color"), Color("75d4b4"), "contracts keep the reward colour")
	var font := label.get_theme_font("font")
	_assert_true(size == 16 or (size < 16 and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size + 1).x > 466.0), "use the largest fitting reward font")


func _test_welcome_status() -> void:
	var game := _prime(4)
	for kind: int in [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	_regrid(game)
	_stock(game, 2000, 600)
	_assert_true(game.sign_contract(), "fixture: contract 5 signs")
	game.contract_elapsed = 350.0
	var report := game.run_away_catchup(1200)
	_assert_false(report.rolled_back, "nothing rolled back")
	_assert_variants_equal(report.contracts, [5], "contract 5 finished in the replay")
	game.away_finished.emit(report)
	await _layout()
	var found := false
	for label: Label in game.player_orders.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text == "Contracts done · 5 · rank 5 VAULT PRIME ★1 · +1 Prime mark":
			found = true
			_assert_contract_fit(label, "replay")
	_assert_true(found, "WELCOME BACK shows '... · +1 Prime mark'")
	for days in [0, 1]:
		for sample_case: Array in [[[5], 0], [[5, 6], 0], [[7, 8], 0], [[11, 12], 0], [[5], 2], [[4], 0]]:
			var contracts: Array = sample_case[0]
			game.charter_marks = sample_case[1]
			var sample := {"day_from": 9, "day_to": 9 + days, "contracts": contracts}
			game.away_finished.emit(sample)
			await _layout()
			var expected := VaultAway.contracts_line(contracts, game.charter_marks)
			var shown := false
			for line: Label in game.player_orders.away_lines:
				if line.is_visible_in_tree() and line.text == expected:
					shown = true
					_assert_contract_fit(line, "days=%d" % days)
			_assert_true(shown, "visible verbatim contracts line: %s" % expected)
	_dispose(game)
	var ten := _ten()
	ten.contracts_done = 12
	_finish_current(ten)
	_assert_equal(ten.status_message, "CONTRACT 13 DONE · rank 13 VAULT PRIME ★9 · payday +10 mood · QUICK TURN 3:00 · CHARTER STAR", "fixture: the rank-13 status")
	ten.set_tool("select")
	ten.status_message = "CONTRACT 13 DONE · rank 13 VAULT PRIME ★9 · payday +10 mood · QUICK TURN 3:00"
	ten.status_message_left = 10.0
	ten.player_orders.refresh()
	await _layout()
	var label: Label = ten.player_orders.tool_status
	_assert_true(label.text.ends_with("QUICK TURN 3:00") and not label.text.contains("WORKS COMPLETE"), "the status label carries it, no WORKS COMPLETE: %s" % label.text)
	var width := _text_width(label, label.text)
	print("RANK13 STATUS width %.0f in %.0f" % [width, label.size.x])
	_assert_true(width <= label.size.x + 0.5, "the rank-13 status fits the bottom status label (%.0f in %.0f)" % [width, label.size.x])
	_dispose(ten)
