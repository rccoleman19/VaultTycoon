extends "res://tests/deep_wing_base.gd"

# Deep Wing UI on the Annex card: every card state's text and visibility, the BEGIN button through a real
# click, the hidden button taking no layout space (so the card is unchanged before a stage exists), the
# roster scroll, both Next strings and their priority, and the return-card line.

const VaultAway := preload("res://scripts/vault_away.gd")
const MIN_SCROLL_HEIGHT := 150.0
const BEGIN_TEXT := "BEGIN DEEP WING I · 240 salvage · 40 meals"
const TOOLTIP := "Fund a new bunk, Grow Tray, Nutrient Station, Charge Node and crew member. Needs 4 free floor cells. Funding keeps 24 salvage in stock and uses the Annex's meal reserve."


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("card states: idle with button, funding, waiting for floor, complete, none available", _test_card_states)
	await _run_frame_case("a real click on BEGIN begins the Deep Wing", _test_click)
	await _run_frame_case("the hidden button takes no space: pre-Annex and no-stage Annex cards lay out as before", _test_card_unchanged)
	await _run_frame_case("the roster scroll keeps 150 px with the Annex open, Milestones and the button showing", _test_roster_room)
	await _run_frame_case("Next: the dig line while a stage waits for floor; the begin line at the full Reclaimer return", _test_next_strings)
	await _run_frame_case("Next priority: emergencies, comfort, Annex and milestones outrank both lines", _test_next_priority)
	await _run_frame_case("the return card shows the Deep Wing line in the reward style", _test_return_card)
	await _run_frame_case("a real click on the reserve stepper works while a stage funds", _test_reserve_click)
	_finish_suite("DEEP WING UI")


func _card(game: VaultGame) -> Array:
	var orders := game.player_orders
	orders.refresh()
	return [orders.annex_box.visible, orders.annex_header.text, snappedf(orders.annex_bar.value, 0.0001), orders.annex_minus_button.get_parent().visible, orders.deep_wing_button.visible]


func _zone_all_but(game: VaultGame, cap: int) -> void:
	var free := game._annex_free_cells(9999)
	for index in range(0, free.size() - cap):
		game.map_grid.paint_stockpile(free[index])


func _test_card_states() -> void:
	var game := _annex_open()
	game.food_system.salvage = 500
	var orders := game.player_orders
	_assert_variants_equal(_card(game), [true, "ANNEX OPEN · 5 crew · vault stable", 1.0, false, true], "idle: the Annex open header and bar, plus the button")
	_assert_equal(orders.deep_wing_button.text, BEGIN_TEXT, "the button names the price")
	_assert_equal(orders.deep_wing_button.tooltip_text, TOOLTIP, "the button tooltip")
	_assert_true(not orders.deep_wing_button.flat and orders.deep_wing_button.clip_text, "framed and clipped")
	_assert_equal(orders.deep_wing_button.get_theme_font_size("font_size"), 12, "12 px")
	_assert_equal(orders.deep_wing_button.custom_minimum_size.y, 32.0, "32 px tall")
	_assert_true(game.begin_deep_wing(), "fixture: begin")
	game.deep_wing_meals = 12
	game.deep_wing_salvage = 80
	_assert_variants_equal(_card(game), [true, "DEEP WING I · meals 12/40 · salvage 80/240", snappedf(92.0 / 280.0, 0.0001), true, false], "funding: header, bar, stepper, no button")
	_assert_equal(orders.annex_reserve_label.text, "Keep 8 meals", "the reserve stepper governs meals")
	game.deep_wing_meals = 39
	game.deep_wing_salvage = 239
	_zone_all_but(game, 1)
	game._advance_deep_wing(2.0)
	_assert_variants_equal(_card(game), [true, "DEEP WING I READY · free 3 floor cells", 1.0, false, false], "waiting for floor")
	for cell: Vector2i in game.map_grid.stockpile_cells.keys():
		game.map_grid.clear_stockpile(cell)
	game._advance_deep_wing(0.1)
	_assert_variants_equal(_card(game), [true, "ANNEX OPEN · 6 crew · vault stable", 1.0, false, true], "stage I open: the Annex open card and the stage II button")
	for stage: int in [1, 2]:
		_assert_true(game.begin_deep_wing(), "fixture: begin stage %d" % (stage + 1))
		game.deep_wing_meals = game.deep_wing_meals_quota()
		game.deep_wing_salvage = game.deep_wing_salvage_quota()
		game._advance_deep_wing(0.1)
	_assert_variants_equal(_card(game), [true, "DEEP WING COMPLETE · 8 crew", 1.0, false, false], "stage III complete: no button")
	_dispose(game)
	for wing: Array in [[7, ""], [3, ""], [7, VaultGame.PERK_VOLUNTEER], [3, VaultGame.PERK_VOLUNTEER]]:
		_assert_equal(VaultGame.deep_wing_stages_for(wing[0], wing[1]), 3, "%02d %s: every wing has three stages" % [wing[0], wing[1]])
	var pre := _running()
	pre.annex_meals = 5
	pre.annex_salvage = 30
	var pre_card := _card(pre)
	_assert_true(pre_card[1].begins_with("ANNEX · meals 5/"), "pre-Annex: the Annex header")
	_assert_false(pre_card[4], "pre-Annex: no button")
	_dispose(pre)
	var ended := _annex_open()
	ended.ended = true
	_assert_false(_card(ended)[0], "ended: the card stays hidden as before")
	_dispose(ended)


func _test_click() -> void:
	var game := _annex_open()
	game.food_system.salvage = 500
	game.user_paused = true
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	var button: Button = orders.deep_wing_button
	_assert_true(button.is_visible_in_tree(), "fixture: BEGIN shows")
	# A pointer press and release over the button, as viewport-local events.
	var center := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	game.get_viewport().push_input(motion, true)
	await process_frame
	var hovered := game.get_viewport().gui_get_hovered_control()
	_assert_true(hovered == button, "the pointer is over BEGIN (%s)" % (str(hovered.get_path()) if hovered != null else "nothing"))
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = center
		event.global_position = center
		game.get_viewport().push_input(event, true)
		await process_frame
	_assert_true(game.deep_wing_active, "the click began stage I")
	_assert_equal(game.status_message, "DEEP WING I begun: it takes 240 salvage and 40 meals.", "with its status")
	orders.refresh()
	await _layout()
	_assert_false(button.visible, "the button hides once funding starts")
	_dispose(game)


func _rects(box: Control, skip: Control) -> Array:
	var rects := [box.get_global_rect()]
	for child: Node in box.get_children():
		if child == skip:
			continue
		var control := child as Control
		rects.append([control.name, control.visible, control.get_global_rect()])
	return rects


func _assert_same_without_button(game: VaultGame, label: String) -> void:
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	var button: Button = orders.deep_wing_button
	_assert_false(button.visible, "%s: the button is hidden" % label)
	var with_button := _rects(orders.annex_box, button)
	var min_with := orders.annex_box.get_combined_minimum_size()
	orders.annex_box.remove_child(button)
	orders.annex_box.queue_sort()
	await _layout()
	_assert_equal(orders.annex_box.get_combined_minimum_size(), min_with, "%s: the card's minimum size is unchanged" % label)
	_assert_variants_equal(_rects(orders.annex_box, button), with_button, "%s: every card row keeps its rect" % label)
	orders.annex_box.add_child(button)


func _test_card_unchanged() -> void:
	var pre := _running()
	pre.annex_meals = 5
	pre.annex_salvage = 30
	await _assert_same_without_button(pre, "pre-Annex")
	_dispose(pre)
	var none := _annex_open()
	none.deep_wing_stage = VaultGame.DEEP_WING_MAX_STAGES
	await _assert_same_without_button(none, "Deep Wing complete, no stage left")
	_assert_equal(none.player_orders.annex_header.text, "DEEP WING COMPLETE · 5 crew", "Deep Wing complete, no stage left: the complete header")
	_dispose(none)


func _test_roster_room() -> void:
	var game := _annex_open()
	game.food_system.salvage = 500
	var orders := game.player_orders
	game.selected_breach = false
	game.selected_resident_id = -1
	game.selected_building_id = -1
	orders.refresh()
	await _layout()
	_assert_true(orders.deep_wing_button.is_visible_in_tree(), "fixture: the button shows")
	_assert_true(orders.milestones_card.visible, "fixture: Milestones show")
	_assert_true(orders.right_scroll.size.y >= MIN_SCROLL_HEIGHT, "the roster scroll keeps %d px (got %.1f)" % [MIN_SCROLL_HEIGHT, orders.right_scroll.size.y])
	_dispose(game)


func _four_reclaimers(game: VaultGame) -> void:
	game.food_system.salvage = 500
	for count in 2:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for count in 4:
		_reclaimer(game)
	_regrid(game)


func _test_next_strings() -> void:
	var game := _calm_fallback()
	_four_reclaimers(game)
	var step := game.player_orders.keep_running_default_step()
	_assert_equal(step.text, "Next: YOU begin the Deep Wing · THEY fund it", "4 built, a stage left: the begin line")
	_assert_equal(step.tool, "select", "the select tool")
	_assert_equal(_next(game), "Next: YOU begin the Deep Wing · THEY fund it", "the live Next label shows it")
	_assert_true(game.begin_deep_wing(), "fixture: begin")
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.DEEP_WING_TEXT.funding_next, "funding: the Deep Wing funding line")
	game.deep_wing_meals = 39
	game.deep_wing_salvage = 239
	game.annex_done = true
	_zone_all_but(game, 2)
	game._advance_deep_wing(2.0)
	_assert_true(game.deep_wing_waiting_for_room(), "fixture: the stage waits for two cells")
	step = game.player_orders.keep_running_default_step()
	_assert_equal(step.text, "Next: YOU free 2 floor cells · THEY open the Deep Wing", "waiting: the dig line")
	_assert_equal(step.tool, "dig", "the dig tool")
	_assert_equal(step.help, "The Deep Wing needs 2 floor cells more without a fixture or stockpile zone. Dig rock [E] or clear a zone.", "with dig help")
	for cell: Vector2i in game.map_grid.stockpile_cells.keys():
		game.map_grid.clear_stockpile(cell)
	game._advance_deep_wing(0.1)
	_assert_equal(game.deep_wing_stage, 1, "fixture: stage I opened")
	_assert_equal(game.player_orders.keep_running_default_step().text, "Next: YOU begin the Deep Wing · THEY fund it", "stage I open: the begin line for stage II")
	game.deep_wing_stage = VaultGame.DEEP_WING_MAX_STAGES
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.RECLAIMER_NEXT.full, "no stage left: the keep-running line again")
	_dispose(game)
	var short := _calm_fallback()
	short.food_system.salvage = 200
	_assert_equal(short.player_orders.keep_running_default_step().text, "Next: YOU place a Reclaimer · THEY earn salvage", "a Reclaimer step still leads the begin line")
	_dispose(short)


func _test_next_priority() -> void:
	# Food emergency.
	var game := _calm_fallback()
	_four_reclaimers(game)
	game.food_system.meals = 0
	game.food_system.raw_food = 0
	game.residents[0].needs.food = 19.0
	_assert_false(_next(game).contains("Deep Wing"), "a starving crew outranks the begin line: %s" % _next(game))
	_dispose(game)
	# Comfort.
	game = _running()
	game.annex_done = true
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	_four_reclaimers(game)
	_assert_true(game.comfort_pending(), "fixture: comforts missing")
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.COMFORT_TEXT.next, "comfort outranks the begin line")
	_dispose(game)
	# Annex room (quotas met, no resident) outranks the begin line.
	game = _running()
	_add_comforts(game)
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	for cell: Vector2i in game._annex_free_cells(400):
		game.map_grid.paint_stockpile(cell)
	_assert_true(str(game.player_orders.keep_running_default_step().text).contains("THEY open the Annex"), "the Annex room line leads")
	_dispose(game)
	# Comfort over the Deep Wing dig line.
	game = _annex_open()
	game.food_system.salvage = 500
	_assert_true(game.begin_deep_wing(), "fixture: begin")
	game.deep_wing_meals = 40
	game.deep_wing_salvage = 240
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind == VaultBuilding.Kind.MEDICAL_BED:
			game.buildings.erase(building)
			building.free()
	_zone_all_but(game, 2)
	_assert_true(game.deep_wing_waiting_for_room() and game.comfort_pending(), "fixture: waiting, with a comfort missing")
	_assert_equal(_next(game), PlayerOrders.COMFORT_TEXT.next, "comfort outranks the dig line")
	_dispose(game)
	# Milestones: with a live next_text the ladder leads; the begin line never shows.
	game = _annex_open()
	for kind: int in [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	_four_reclaimers(game)
	_calm(game)
	var left := DayCycle.SECONDS_PER_DAY - fmod(game.keep_running_seconds, DayCycle.SECONDS_PER_DAY) + 0.05
	game._advance_keep_running(left)
	var status := game.milestone_status()
	if game.milestones_active() and not str(status.next_text).is_empty():
		_assert_equal(game.player_orders.keep_running_default_step().text, str(status.next_text), "a milestone Next outranks the begin line")
	else:
		_assert_true(false, "fixture: a milestone names its Next")
	_dispose(game)


func _test_return_card() -> void:
	var game := _annex_open()
	var report := VaultAway.empty_report()
	report.day_from = 20
	report.day_to = 22
	report.meals_delta = 5
	report.recruits.append("Hale")
	report.claims.append({"id": "day20", "title": "DAY 20", "reward": 20})
	report.claimed_salvage = 20
	var lines: Array = game.player_orders.away_summary(report)
	var texts: Array[String] = []
	for line: Array in lines:
		texts.append(str(line[0]))
	var deep := texts.find("Deep Wing opened · Hale moved in")
	_assert_true(deep >= 0, "the return card shows the line: %s" % str(texts))
	_assert_equal(str(lines[deep][1]), "reward", "in the reward style")
	var claims := -1
	for index in lines.size():
		if str(lines[index][1]) == "claims":
			claims = index
			break
	_assert_true(claims > deep, "before the milestones line")
	# A same-day replay that recruited still says so, never "Nothing changed".
	var same_day := VaultAway.empty_report()
	same_day.day_from = 20
	same_day.day_to = 20
	same_day.recruits.append("Hale")
	var same: Array = game.player_orders.away_summary(same_day)
	_assert_variants_equal(same, [[PlayerOrders.AWAY_STEADY_EARNED_TEXT, "lead"], ["Deep Wing opened · Hale moved in", "reward"]], "a same-day recruit: lead plus the Deep Wing line")
	same_day.rolled_back = true
	_assert_variants_equal(game.player_orders.away_summary(same_day), [[PlayerOrders.AWAY_STEADY_TEXT, "lead"]], "rolled back: nothing changed")
	_dispose(game)


func _click(game: VaultGame, control: Control) -> void:
	var center := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	game.get_viewport().push_input(motion, true)
	await process_frame
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = center
		event.global_position = center
		game.get_viewport().push_input(event, true)
		await process_frame


func _test_reserve_click() -> void:
	var game := _annex_open()
	game.food_system.salvage = 500
	game.user_paused = true
	_assert_true(game.begin_deep_wing(), "fixture: begin")
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	_assert_true(orders.annex_minus_button.is_visible_in_tree(), "fixture: the stepper shows while funding")
	var before := game.annex_reserve
	await _click(game, orders.annex_minus_button)
	_assert_equal(game.annex_reserve, before - VaultGame.ANNEX_RESERVE_STEP, "the minus click lowers the reserve")
	await _click(game, orders.annex_plus_button)
	_assert_equal(game.annex_reserve, before, "the plus click raises it back")
	_dispose(game)
