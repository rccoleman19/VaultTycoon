extends "res://tests/test_idle_contract_payoff.gd"

# The inherited _spawn_game isolates the slot, checkpoint, records, Best and preferences
# before adding the game to the tree. Use the same pointer and layout timing as Slice 43.
const AUTO_TIP := "Signs the next contract by itself whenever the gate passes, also while you are away."
const KEEP_TIP := "Away progress starts after 5+ minutes away, up to 12 vault days.\nCatch-up stops early if your crew needs you."


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("idle and running card geometry", _test_card_rects)
	await _run_frame_case("contract 999, roster floors and AUTO-SIGN", _test_contract_tips)
	await _run_frame_case("Interface theme across roster rebuilds and LOAD", _test_theme_lifetime)
	await _run_frame_case("win outcome", _test_outcome_tip)
	_finish_suite("TOOLTIP LEGIBILITY")


func _visible_tooltip() -> PopupPanel:
	for popup in root.get_embedded_subwindows():
		if popup is PopupPanel and popup.visible:
			for child in popup.get_children(true):
				if child is Label:
					return popup
	return null


func _hover_tip(target: Control, context: String, expected: String, expected_rect := Rect2()) -> void:
	_assert_equal(target.tooltip_text, expected, context + " control text")
	_move_pointer(target.get_global_rect().get_center())
	_assert_equal(root.gui_get_hovered_control(), target, context + " hovered")
	await create_timer(0.8).timeout
	var popup := _visible_tooltip()
	_assert_true(popup != null, context + " native popup")
	if popup != null:
		for child in popup.get_children(true):
			if child is Label:
				_assert_equal(child.text, expected, context + " popup text")
		var rect := Rect2(popup.position, popup.size)
		if expected_rect.has_area():
			_assert_equal(rect, expected_rect, context + " popup rect at 1e1452a0")
		var style := popup.get_theme_stylebox("panel", "TooltipPanel") as StyleBoxFlat
		_assert_true(style != null, context + " flat TooltipPanel")
		if style != null:
			print("[TOOLTIP] %s popup=%s bg=%s" % [context, rect, style.bg_color])
			_assert_equal(style.bg_color, Color("121b21"), context + " background")
			_assert_equal(style.bg_color.a, 1.0, context + " opaque")
			for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
				_assert_equal(style.get_content_margin(side), [8, 2, 8, 2][side], context + " margin %d" % side)
				_assert_equal(style.get_border_width(side), 0, context + " border %d" % side)
			for corner in [CORNER_TOP_LEFT, CORNER_TOP_RIGHT, CORNER_BOTTOM_RIGHT, CORNER_BOTTOM_LEFT]:
				_assert_equal(style.get_corner_radius(corner), 3, context + " radius %d" % corner)
	_move_pointer(Vector2(1, 1))
	await _layout()
	_assert_equal(_visible_tooltip(), null, context + " dismissed on exit")


func _test_contract_tips() -> void:
	var game := _ten()
	game.contracts_done = 998
	var orders := game.player_orders
	for blocked: bool in [false, true]:
		_signable(game)
		var expected := _expected_offer(999)
		if blocked:
			_fit_everything(game)
			game.food_system.salvage = 6063
			expected = "Needs 6064 salvage (keeps 64)\nCost · 6000 salvage · 20 meals\n" + expected
		orders.refresh()
		await _layout()
		var context := "SIGN 999 disabled=%s" % blocked
		_assert_offer(orders, expected, blocked, context)
		_assert_equal(_also_shown(game), not blocked, "Also line")
		var height := orders.right_scroll.size.y
		var floor_px := 150.0 if blocked else 125.0
		print("[LAYOUT] ten crew idle Also=%s roster=%.0f floor=%.0f" % [not blocked, height, floor_px])
		_assert_true(height >= floor_px, context + " roster floor")
		var rect := Rect2(906, 210, 374, 131) if blocked else Rect2(906, 232, 374, 79)
		await _hover_tip(orders.contract_button, context, expected, rect)
	await _hover_tip(orders.contract_auto_box, "AUTO-SIGN", AUTO_TIP)
	_dispose(game)


func _check_panel(panel: Control, background: Color, border: Color) -> void:
	var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
	_assert_true(style != null, "flat HUD panel")
	if style != null:
		_assert_equal(style.bg_color, background, "HUD background")
		_assert_equal(style.border_color, border, "HUD border color")
		_assert_equal(style.border_width_left, 1, "HUD border width")
		_assert_equal(style.corner_radius_top_left, 4, "HUD radius")


func _test_theme_lifetime() -> void:
	var game := _pre_win()
	var orders := game.player_orders
	var installed := orders.root.theme
	var shared := ThemeDB.get_default_theme().get_stylebox("panel", "TooltipPanel") as StyleBoxFlat
	_assert_equal(shared.bg_color, Color(0, 0, 0, 0.5), "shared tooltip stays translucent")
	_assert_true(installed != null, "theme installed on Interface")
	if installed != null:
		_assert_equal(installed.get_stylebox_type_list(), PackedStringArray(["TooltipPanel"]), "only TooltipPanel styled")
		_assert_true(installed.get_stylebox("panel", "TooltipPanel") != shared, "independent tooltip style")
	_check_panel(orders.hud_top_row.get_parent(), Color("121b21"), Color("45616a"))
	_check_panel(orders.hud_rail_content.get_parent(), Color("152129"), Color("3d5962"))
	_calm(game)
	orders.refresh()
	await _layout()
	_assert_true(game.save_game(), "save calm crew")
	for index in 3:
		var previous := orders.roster_box.get_child(0)
		game.residents[0].needs.mood -= 1
		orders.refresh()
		orders.refresh()
		await _layout()
		_assert_false(is_instance_valid(previous), "old roster row freed")
		_assert_equal(orders.root.theme, installed, "same theme after refresh and rebuild")
	_assert_true(game.load_game(), "LOAD calm crew")
	orders.refresh()
	await _layout()
	_assert_equal(orders.root.theme, installed, "same theme after LOAD")
	await _hover_tip(orders.roster_box.get_child(0), "resident", "Ari · HP 100 · MOOD 100 · LOW 100\nIdle")
	orders._set_architect_tab("build")
	await _layout()
	await _hover_tip(orders.command_buttons.bed, "BUILD BUNK", "Rest fixture")
	var theme_ref: WeakRef = weakref(installed) if installed != null else null
	installed = null
	_dispose(game)
	await _layout()
	if theme_ref != null:
		_assert_equal(theme_ref.get_ref(), null, "Interface theme released with game")


func _test_outcome_tip() -> void:
	var game := _won()
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	_assert_true(orders.outcome_panel.is_visible_in_tree(), "win outcome shown")
	await _hover_tip(orders.keep_running_button, "KEEP RUNNING", KEEP_TIP)
	_dispose(game)
