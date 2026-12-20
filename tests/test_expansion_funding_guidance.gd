extends "res://tests/test_tooltip_legibility.gd"

# The inherited _spawn_game uses PrivateSave and private records, Best and preferences.
const ANNEX_TITLE := "Annex for Eko · 1 meal and 1 salvage every 5 s"
const DEEP_TITLES := [
	"Deep Wing I for Hale · 1 meal and 1 salvage every 2 s",
	"Deep Wing II for Ines · 1 meal and 1 salvage every 2 s",
	"Deep Wing III for Jory · 1 meal and 1 salvage every 2 s",
]
const MEALS_IN := "Meals · contributing"
const SALVAGE_IN := "Salvage · contributing"
const BOTH_IN := "\nMeals · contributing\nSalvage · contributing"
const HUNGRY := "Meals · waiting: a crew member is hungry"
const RESERVE := "Meals · waiting: 8 in stock, keeps 8"
const QUEUED := "Salvage · waiting: finish queued builds first"
const EMPTY := "Salvage · waiting: none in stock"
const AT_FLOOR := "Salvage · waiting: 24 in stock, keeps 24"
const ANNEX_MINUS := "Keep fewer meals back: more go to the Annex."
const DEEP_MINUS := "Keep fewer meals back: more go to the Deep Wing."


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("Annex guidance agrees with each funding tick", _test_blockers.bind(false))
	_run_case("Deep Wing guidance agrees with each funding tick", _test_blockers.bind(true))
	_run_case("one card from Annex through all three stages to Contracts", _test_transitions)
	_run_case("LOAD both ways and New Wing on the same controls", _test_funding_load)
	await _run_frame_case("funding geometry and real header and bar popups", _test_funding_hover)
	await _run_frame_case("idle and running Contracts geometry", _test_card_rects)
	await _run_frame_case("ten crew roster floors with and without Also", _test_contract_tips)
	_finish_suite("EXPANSION FUNDING GUIDANCE")


func _expect_guidance(orders: PlayerOrders, expected: String, deep_wing := false) -> void:
	orders.refresh()
	var context := orders.annex_header.text if orders.annex_box.visible else "hidden card"
	_assert_equal(orders.annex_header.tooltip_text, expected, context + " header tooltip")
	_assert_equal(orders.annex_bar.tooltip_text, expected, context + " bar tooltip")
	_assert_equal(orders.annex_header.mouse_filter, Control.MOUSE_FILTER_IGNORE if expected.is_empty() else Control.MOUSE_FILTER_PASS, context + " header mouse filter")
	_assert_equal(orders.annex_minus_button.tooltip_text, DEEP_MINUS if deep_wing else ANNEX_MINUS, context + " minus")
	_assert_equal(orders.annex_plus_button.tooltip_text, "Keep more meals back for the crew.", context + " plus")
	if not expected.is_empty():
		_assert_true(orders.annex_box.is_visible_in_tree(), context + " card visible")
		_assert_true(orders.annex_minus_button.is_visible_in_tree(), context + " stepper visible")


func _paid(game: VaultGame) -> Vector2i:
	if game.deep_wing_active:
		return Vector2i(game.deep_wing_meals, game.deep_wing_salvage)
	return Vector2i(game.annex_meals, game.annex_salvage)


func _check_tick(game: VaultGame, meals: int, salvage: int, meal_line: String, salvage_line: String) -> void:
	_stock(game, salvage, meals)
	var deep := game.deep_wing_active
	var title: String = DEEP_TITLES[game.deep_wing_stage] if deep else ANNEX_TITLE
	var expected := title + "\n" + meal_line + "\n" + salvage_line
	var before := _paid(game)
	_expect_guidance(game.player_orders, expected, deep)
	# Isolate the funding tick from the independent 20-second salvage trickle.
	if deep:
		game._advance_deep_wing(2.0)
	else:
		game._annex_trickle_left = 20.0
		game._advance_annex(5.0)
	var moved := Vector2i(int(meal_line == MEALS_IN), int(salvage_line == SALVAGE_IN))
	_assert_equal(_paid(game) - before, moved, "quota changes for " + expected)
	_assert_equal(Vector2i(meals - game.food_system.meals, salvage - game.food_system.salvage), moved, "stock spent for " + expected)


func _test_blockers(deep: bool) -> void:
	var game := _annex_open() if deep else _running()
	if deep:
		_assert_true(game.begin_deep_wing(), "begin stage I")
	var available := 25 if deep else 1
	var resident := game.residents[-1]
	resident.needs.food = 30.0
	_check_tick(game, 9, available, MEALS_IN, SALVAGE_IN)
	_check_tick(game, 8, available, RESERVE, SALVAGE_IN)
	resident.needs.food = 29.0
	_check_tick(game, 9, available, HUNGRY, SALVAGE_IN)
	_check_tick(game, 8, available, HUNGRY, SALVAGE_IN)
	resident.alive = false
	_check_tick(game, 9, available, MEALS_IN, SALVAGE_IN)
	resident.alive = true
	resident.needs.food = 30.0
	game.set_annex_reserve(12)
	_check_tick(game, 7, available, "Meals · waiting: 7 in stock, keeps 12", SALVAGE_IN)
	_check_tick(game, 13, 0, MEALS_IN, "Salvage · waiting: 0 in stock, keeps 24" if deep else EMPTY)
	var threshold := 24 if deep else 0
	if deep:
		_check_tick(game, 13, 24, MEALS_IN, AT_FLOOR)
	var blueprint := _reclaimer(game, false)
	_check_tick(game, 13, available, MEALS_IN, QUEUED)
	blueprint.add_delivery(blueprint.get_cost())
	_check_tick(game, 13, threshold, MEALS_IN, QUEUED)
	resident.needs.food = 29.0
	_check_tick(game, 7, threshold, HUNGRY, QUEUED)
	# Completion takes precedence even when both resources have multiple blockers.
	if deep:
		game.deep_wing_meals = 40
	else:
		game.annex_meals = 30
	_check_tick(game, 7, threshold, "Meals · complete", QUEUED)
	if deep:
		game.deep_wing_meals = 39
		game.deep_wing_salvage = 240
	else:
		game.annex_meals = 29
		game.annex_salvage = 150
	_check_tick(game, 7, threshold, HUNGRY, "Salvage · complete")
	game.ended = true
	_expect_guidance(game.player_orders, "")
	_assert_false(game.player_orders.annex_box.visible, "ending the vault hides the funding card")
	_dispose(game)


func _zone_floor(game: VaultGame) -> void:
	for cell: Vector2i in game._annex_free_cells(9999):
		game.map_grid.paint_stockpile(cell)


func _free_floor(game: VaultGame) -> void:
	for cell: Vector2i in game.map_grid.stockpile_cells.keys():
		game.map_grid.clear_stockpile(cell)


func _expect_inactive(orders: PlayerOrders, header: String) -> void:
	_expect_guidance(orders, "")
	_assert_true(orders.annex_box.visible, header + " card visible")
	_assert_equal(orders.annex_header.text, header, "non-funding header")
	_assert_equal(orders.annex_bar.value, 1.0, header + " full bar")
	_assert_false(orders.annex_minus_button.is_visible_in_tree(), header + " no stepper")


func _check_deep_wing_boundaries(game: VaultGame) -> void:
	var resident := game.residents[-1]
	_assert_true(resident.alive, "the latest recruit can block meals")
	resident.needs.food = 29.0
	_check_tick(game, 9, 25, HUNGRY, SALVAGE_IN)
	resident.needs.food = 30.0
	_check_tick(game, 9, 25, MEALS_IN, SALVAGE_IN)
	_check_tick(game, 8, 25, RESERVE, SALVAGE_IN)
	_check_tick(game, 9, 24, MEALS_IN, AT_FLOOR)


func _test_transitions() -> void:
	var game := _running()
	var orders := game.player_orders
	_stock(game, 500, 100)
	game.annex_meals = 29
	game.annex_salvage = 149
	_expect_guidance(orders, ANNEX_TITLE + BOTH_IN)
	_zone_floor(game)
	game._advance_annex(5.0)
	_expect_inactive(orders, "ANNEX READY · free 4 floor cells")
	_free_floor(game)
	# While paused, Eko still awaits reconciliation, but the card follows the floor
	# shortage and already shows the funding header and stepper with both quotas met.
	_assert_true(game.user_paused, "floor cleared while paused")
	_assert_true(game.annex_waiting_for_room(), "Eko has not moved in yet")
	_assert_equal(game.annex_room_short(), 0, "enough floor for the Annex")
	_expect_guidance(orders, ANNEX_TITLE + "\nMeals · complete\nSalvage · complete")
	_assert_equal(orders.annex_header.text, "ANNEX · meals 30/30 · salvage 150/150", "paid Annex before reconciliation")
	_assert_equal(orders.annex_bar.value, 1.0, "paid Annex full bar")
	game._advance_annex(0.1)
	_assert_true(game.annex_resident() != null, "Eko moved in")
	# All current wings offer BEGIN on the open Annex card.
	for stage in 3:
		_expect_inactive(orders, "ANNEX OPEN · %d crew · vault stable" % (5 + stage))
		_assert_true(orders.deep_wing_button.is_visible_in_tree(), "idle BEGIN")
		_assert_true(game.begin_deep_wing(), "begin stage %d" % (stage + 1))
		_check_deep_wing_boundaries(game)
		_stock(game, 500, 100)
		game.deep_wing_meals = game.deep_wing_meals_quota() - 1
		game.deep_wing_salvage = game.deep_wing_salvage_quota() - 1
		_expect_guidance(orders, DEEP_TITLES[stage] + BOTH_IN, true)
		if stage == 0:
			_zone_floor(game)
		game._advance_deep_wing(2.0)
		if stage == 0:
			_expect_inactive(orders, "DEEP WING I READY · free 4 floor cells")
			_free_floor(game)
			# Deep Wing room wait requires a positive shortage, so air takes over immediately.
			_assert_false(game.deep_wing_waiting_for_room(), "Hale has room")
			_assert_true(game.deep_wing_waiting_for_air(), "Hale needs air before reconciliation")
			_expect_inactive(orders, "DEEP WING I READY · add an Air Recycler")
			game._advance_deep_wing(0.1)
			_expect_inactive(orders, "DEEP WING I READY · add an Air Recycler")
			_add(game, VaultBuilding.Kind.GENERATOR)
			_add(game, AR)
			_regrid(game)
			game._advance_deep_wing(0.1)
		_assert_equal(game.deep_wing_stage, stage + 1, "stage opened")
	_assert_true(game.contracts_unlocked(), "completion unlocks Contracts")
	_expect_inactive(orders, "CONTRACTS OPEN · 8 crew")
	_assert_true(orders.contract_button.is_visible_in_tree(), "idle SIGN")
	_signable(game)
	_assert_true(game.sign_contract(), "sign contract")
	_expect_guidance(orders, "")
	_dispose(game)


func _test_funding_load() -> void:
	var game := _running()
	var orders := game.player_orders
	var header := orders.annex_header
	var bar := orders.annex_bar
	_stock(game, 0, 8)
	var annex_tip := ANNEX_TITLE + "\n" + RESERVE + "\n" + EMPTY
	_expect_guidance(orders, annex_tip)
	_assert_true(game.save_game(false), "save blocked Annex")
	_annex_open(game)
	_assert_true(game.begin_deep_wing(), "begin in the second save")
	_stock(game, 24, 20)
	var deep_tip: String = DEEP_TITLES[0] + "\n" + MEALS_IN + "\n" + AT_FLOOR
	_expect_guidance(orders, deep_tip, true)
	_assert_true(game.save_game(false, game.checkpoint_path), "save Deep Wing at the floor")
	for deep: bool in [false, true]:
		_assert_true(game.load_game(game.checkpoint_path if deep else game.save_path), "LOAD Deep Wing=%s" % deep)
		_assert_true(game.player_orders == orders and orders.annex_header == header and orders.annex_bar == bar, "LOAD keeps the controls")
		for repeat in 3:
			_expect_guidance(orders, deep_tip if deep else annex_tip, deep)
	game.new_wing()
	game.begin_shift()
	_expect_guidance(orders, "")
	_assert_true(game.player_orders == orders and orders.annex_header == header and orders.annex_bar == bar, "New Wing keeps the controls")
	_assert_false(orders.annex_box.visible, "New Wing hides the card")
	_assert_true(game.load_game(), "LOAD the Annex after New Wing")
	_expect_guidance(orders, annex_tip)
	_dispose(game)


func _popup_text(panel: PopupPanel) -> String:
	for child in panel.get_children(true):
		if child is Label:
			return child.text
	return "<missing label>"


func _hover_funding(target: Control, context: String, expected: String) -> void:
	await _layout()
	var bounds := Rect2(0, 0, 1280, 720)
	_assert_equal(root.get_visible_rect(), bounds, "viewport")
	_assert_equal(target.tooltip_text, expected, context + " exact copy")
	_move_pointer(target.get_global_rect().get_center())
	_assert_equal(root.gui_get_hovered_control(), target, context + " hovered")
	await create_timer(0.8).timeout
	var panel := _visible_tooltip()
	_assert_true(panel != null, context + " native PopupPanel")
	if panel != null:
		_assert_equal(_popup_text(panel), target.tooltip_text, context + " popup label")
		var rect := Rect2(panel.position, panel.size)
		print("[TOOLTIP] %s popup=%s" % [context, rect])
		_assert_true(rect.has_area() and bounds.encloses(rect), context + " fits viewport")
		var style := panel.get_theme_stylebox("panel", "TooltipPanel") as StyleBoxFlat
		_assert_true(style != null, context + " flat TooltipPanel")
		if style != null:
			_assert_equal(style.bg_color, Color("121B21"), context + " opaque background")
	_move_pointer(Vector2(1, 1))
	await _layout()
	_assert_equal(_visible_tooltip(), null, context + " dismissed")


func _rail_rects(orders: PlayerOrders) -> Array:
	var rects := []
	for control: Control in [orders.hud_rail_content, orders.objective_label, orders.annex_box,
			orders.right_scroll, orders.annex_header, orders.annex_bar, orders.annex_reserve_label]:
		rects.append(control.get_global_rect())
	return rects


func _check_funding_layout(orders: PlayerOrders, header: String, progress: float, tip: String, deep: bool) -> void:
	# Recreate the pre-guidance controls on the same paused vault, then let refresh restore them.
	orders.refresh()
	orders.annex_header.tooltip_text = ""
	orders.annex_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orders.annex_bar.tooltip_text = ""
	orders.annex_minus_button.tooltip_text = ANNEX_MINUS
	await _layout()
	var baseline := _rail_rects(orders)
	var next_text := orders.objective_label.text
	_expect_guidance(orders, tip, deep)
	await _layout()
	print("[LAYOUT] %s rail, Next, card, roster, header, bar, reserve = " % header, _rail_rects(orders))
	_assert_equal(_rail_rects(orders), baseline, header + " matches layout without tooltips")
	_assert_equal(orders.objective_label.text, next_text, "unchanged Next")
	_assert_equal(orders.annex_header.text, header, "unchanged funding header")
	_assert_approximately(orders.annex_bar.value, progress, 0.00001, "unchanged funding progress")
	_assert_equal(orders.annex_reserve_label.text, "Keep 8 meals", "unchanged reserve caption")


func _test_funding_hover() -> void:
	var game := _running()
	var orders := game.player_orders
	_stock(game, 0, 20)
	_expect_guidance(orders, ANNEX_TITLE + "\n" + MEALS_IN + "\n" + EMPTY)
	await _layout()
	# Same zero-salvage fixture and measured geometry as test_comfort_room.gd.
	_assert_equal(_rail_rects(orders).slice(0, 4), [
		Rect2(971, 53, 308, 658), Rect2(983, 63, 284, 49),
		Rect2(983, 209, 284, 61), Rect2(983, 423, 284, 278),
	], "rail, Next, Annex and roster at 1280x720")
	_stock(game, 1, 20)
	game.annex_meals = 5
	game.annex_salvage = 30
	var annex_tip := ANNEX_TITLE + BOTH_IN
	await _check_funding_layout(orders, "ANNEX · meals 5/30 · salvage 30/150", 35.0 / 180.0, annex_tip, false)
	await _hover_funding(orders.annex_header, "Annex header", annex_tip)
	await _hover_funding(orders.annex_bar, "Annex bar", annex_tip)
	_annex_open(game)
	_assert_true(game.begin_deep_wing(), "begin stage I")
	game.deep_wing_meals = 12
	game.deep_wing_salvage = 80
	_stock(game, 24, 20)
	var deep_tip: String = DEEP_TITLES[0] + "\n" + MEALS_IN + "\n" + AT_FLOOR
	await _check_funding_layout(orders, "DEEP WING I · meals 12/40 · salvage 80/240", 92.0 / 280.0, deep_tip, true)
	await _hover_funding(orders.annex_header, "Deep Wing header", deep_tip)
	await _hover_funding(orders.annex_bar, "Deep Wing bar", deep_tip)
	_dispose(game)
