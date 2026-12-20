extends "res://tests/test_tooltip_legibility.gd"

# Inherit the private slot, checkpoint, records, Best and preferences, plus real viewport clicks.
const REC := VaultBuilding.Kind.RECREATION_CONSOLE
const MED := VaultBuilding.Kind.MEDICAL_BED
const CHARGE := VaultBuilding.Kind.GENERATOR
const LAMP := VaultBuilding.Kind.LAMP
const READY_CAPTION := "Rec, Med Bed, power, light · %d"
const READY_TIP := "Queues a Rec Console and a Med Bed, plus a Charge Node and a Lumen if power or a dark bunk needs them. Crew build them from salvage."
const READY_STEP := {"text": "Next: YOU tap comfort · THEY build Rec + Med", "tool": "select"}
const ROOM_CAPTION := "Free floor for comfort"
const ROOM_TIP := "No free floor for comfort fixtures.\nDig rock [E] or clear a stockpile zone [X] to make room."
const ROOM_STEP := {
	"text": "Next: YOU free floor for comfort · THEY build Rec + Med",
	"tool": "dig",
	"help": "No free floor for comfort fixtures. Dig rock [E] or clear a stockpile zone [X] to make room.",
}


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("blocked fit, unchanged rail and native tooltips", _test_room_fit)
	for scenario: String in ["both missing", "Rec built", "Med built", "power short", "dark bunk"]:
		await _run_frame_case(scenario + " at the exact floor threshold", _test_threshold.bind(scenario))
	for care: String in ["medical", "rec"]:
		_run_case(care + " before, during and after the Annex wait", _test_care.bind(care))
		_run_case(care + " while both expansions wait for floor", _test_care_both_waiting.bind(care))
	for need: String in ["starvation", "air", "power", "disabled tray"]:
		_run_case(need + " leads with and without floor", _test_life_support.bind(need))
	_run_case("LOAD both ways and New Wing on one UI", _test_room_load)
	await _run_frame_case("idle and running contract geometry", _test_card_rects)
	await _run_frame_case("ten crew roster floors with and without Also", _test_contract_tips)
	_finish_suite("COMFORT ROOM")


func _comfort_game() -> VaultGame:
	var game := _running()
	# With no Spend nudge the calm step points at Comfort, even at zero salvage.
	_stock(game, 0, 20)
	return game


func _zone_all_but(game: VaultGame, count: int) -> void:
	var cells := game._annex_free_cells(9999)
	for index in cells.size() - count:
		game.map_grid.paint_stockpile(cells[index])
	_assert_equal(game._annex_free_cells(9999).size(), count, "free floor after zoning")


func _unzone(game: VaultGame, count: int) -> void:
	var before := game._annex_free_cells(9999).size()
	for cell: Vector2i in game.map_grid.stockpile_cells.keys().slice(0, count):
		game.map_grid.clear_stockpile(cell)
	_assert_equal(game._annex_free_cells(9999).size(), before + count, "free floor after clearing zones")


func _expect_card(game: VaultGame, blocked: bool, cost: int) -> void:
	var orders := game.player_orders
	var button := orders.comfort_button
	_assert_true(game.comfort_pending(), "Comfort pending")
	_assert_equal(game.comfort_plan().is_empty(), blocked, "fixture reaches expected plan state")
	_assert_true(orders.comfort_box.is_visible_in_tree() and button.is_visible_in_tree(), "Comfort stays visible")
	_assert_equal(button.disabled, blocked, "disabled only while short of floor")
	_assert_equal(button.text, ROOM_CAPTION if blocked else READY_CAPTION % cost, "Comfort caption")
	_assert_equal(button.tooltip_text, ROOM_TIP if blocked else READY_TIP, "Comfort tooltip")


func _expect_comfort(game: VaultGame, blocked: bool, cost := 16) -> void:
	var orders := game.player_orders
	orders.refresh()
	_expect_card(game, blocked, cost)
	var step := ROOM_STEP if blocked else READY_STEP
	_assert_equal(orders.keep_running_default_step(), step, "default Next, tool and help")
	_assert_equal(orders._displayed_next_step, step, "Keep Running Next, tool and help")
	_assert_equal(orders.objective_label.text, step.text, "visible Next")


func _plan_kinds(game: VaultGame) -> Array:
	var kinds := []
	for piece: Array in game.comfort_plan():
		kinds.append(piece[0])
	return kinds


func _test_threshold(scenario: String) -> void:
	var game := _comfort_game()
	var expected := [REC, MED]
	var cost := 16
	match scenario:
		"Rec built":
			_add(game, REC)
			expected = [MED]
			cost = 8
		"Med built":
			_add(game, MED)
			expected = [REC]
			cost = 8
		"power short":
			_assert_true(game.place_blueprint(LAMP, _cell(game)), "queued Lumen uses the last planned power")
			_assert_equal(game._planned_power_spare(), 0, "Rec needs another Charge Node")
			expected = [CHARGE, REC, MED]
			cost = 34
		"dark bunk":
			_add(game, CHARGE)
			for building: VaultBuilding in game.buildings:
				if building.kind == LAMP:
					building.manually_disabled = true
			_add(game, VaultBuilding.Kind.BED)
			_regrid(game)
			game.lighting_system.refresh(game.buildings, true)
			_assert_true(game._comfort_dark_bunk() != null, "a real dark bunk")
			_assert_equal(_plan_kinds(game), [REC, MED, LAMP], "Lumen included while adjacent floor is free")
			_expect_comfort(game, false, 21)
	_zone_all_but(game, 0)
	var button := game.player_orders.comfort_button
	for free in expected.size():
		_expect_comfort(game, true)
		if free == 0:
			await _layout()
			var before := game.create_snapshot().duplicate(true)
			var status := game.status_message
			await _click(game, button)
			_assert_equal(root.gui_get_hovered_control(), button, "disabled click hit Comfort")
			_assert_equal(game.buildings.size(), before.buildings.size(), "no blueprints queued")
			_assert_true(game.create_snapshot() == before, "disabled click leaves the world unchanged")
			_assert_equal(game.status_message, status, "disabled click never invoked apply_comfort")
		_unzone(game, 1)
	_assert_equal(game.food_system.salvage, 0, "room returns without salvage")
	_expect_comfort(game, false, cost)
	_assert_equal(_plan_kinds(game), expected, "required fixtures at threshold, no optional Lumen")
	var start := game.buildings.size()
	await _layout()
	await _click(game, button)
	var queued := []
	for building: VaultBuilding in game.buildings.slice(start):
		_assert_false(building.complete, "click places an unfinished blueprint")
		queued.append(building.kind)
	_assert_equal(queued, expected, "real click queues exactly the plan")
	_assert_false(game.comfort_pending() or game.player_orders.comfort_box.visible, "card retires once queued")
	_dispose(game)


func _test_care(care: String) -> void:
	var game := _comfort_game()
	var orders := game.player_orders
	if care == "medical":
		game.residents[0].needs.health = 50.0
	else:
		game.residents[0].needs.mood = 5.0
	_zone_all_but(game, 0)
	_expect_comfort(game, true)
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	for free in [0, 3]:
		if free == 3:
			_unzone(game, 3)
		game._advance_annex(0.1)
		orders.refresh()
		var primary := orders._primary_next_step()
		_assert_equal(primary.get("tool"), care, "care diagnosis while the Annex waits")
		_assert_true(orders._is_latchable_step(primary), "care step really is latchable")
		_assert_true(game.annex_waiting_for_room() and game.comfort_pending(), "paid Annex waits over Comfort")
		_assert_equal(game.annex_room_short(), 4 - free, "Annex floor deficit")
		_assert_false(orders.comfort_box.visible, "Comfort card hidden")
		var cells := "4 floor cells" if free == 0 else "1 floor cell"
		var step := {
			"text": "Next: YOU free %s · THEY open the Annex" % cells,
			"tool": "dig",
			"help": "The Annex needs %s more without a fixture or stockpile zone. Dig rock [E] or clear a zone." % cells,
		}
		_assert_equal(orders.keep_running_default_step(), step, "Annex default")
		_assert_equal(orders._displayed_next_step, step, "Annex guidance over latchable care")
		_assert_equal(orders.objective_label.text, step.text, "Next points at the Annex")
	_unzone(game, 3)
	game._advance_annex(0.1)
	_assert_true(game.annex_done and game.annex_resident() != null, "room opens the Annex")
	_expect_comfort(game, false)
	_dispose(game)


func _test_care_both_waiting(care: String) -> void:
	var game := _comfort_game()
	var orders := game.player_orders
	if care == "medical":
		game.residents[0].needs.health = 50.0
	else:
		game.residents[0].needs.mood = 5.0
	_zone_all_but(game, 0)
	# A legacy Annex can be marked done before its resident has moved in.
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	game.annex_done = true
	_assert_true(game.begin_deep_wing(), "Annex marked done allows Deep Wing funding")
	game.deep_wing_meals = game.deep_wing_meals_quota()
	game.deep_wing_salvage = game.deep_wing_salvage_quota()
	orders.refresh()
	var primary := orders._primary_next_step()
	_assert_equal(primary.get("tool"), care, "primary care diagnosis")
	_assert_true(str(primary.text).contains("Med Bed" if care == "medical" else "Rec Console"), "care names the missing fixture")
	_assert_true(orders._is_latchable_step(primary), "care step is latchable")
	_assert_true(game.annex_waiting_for_room() and game.deep_wing_waiting_for_room(), "both paid expansions wait")
	_assert_equal(game.annex_room_short(), 4, "Annex floor deficit")
	_assert_true(game.comfort_pending(), "Comfort still pending")
	_assert_false(orders.comfort_box.visible, "Annex hides Comfort")
	_assert_equal(orders.keep_running_default_step().text, "Next: YOU free 4 floor cells · THEY open the Deep Wing", "Deep Wing still leads by default")
	var step := {
		"text": "Next: YOU free 4 floor cells · THEY open the Annex",
		"tool": "dig",
		"help": "The Annex needs 4 floor cells more without a fixture or stockpile zone. Dig rock [E] or clear a zone.",
	}
	_assert_equal(orders._displayed_next_step, step, "Annex overrides Deep Wing during care")
	_assert_equal(orders.objective_label.text, step.text, "visible Next points at the Annex")
	_dispose(game)


func _test_life_support(need: String) -> void:
	var game := _comfort_game()
	var orders := game.player_orders
	var text: String
	match need:
		"starvation":
			game.food_system.meals = 0
			game.residents[0].needs.food = 10.0
			text = "Next: Ari starving · YOU place a Nutrient Station · THEY cook"
		"air":
			game.oxygen_system.oxygen = 10.0
			text = "Next: Ari suffocating · YOU place Air Recycler · THEY craft it"
		"power":
			game.oxygen_system.oxygen = 10.0
			_add(game, AR)
			_regrid(game)
			text = "Next: Ari suffocating · YOU place a Charge Node · THEY power the Air Recycler"
		"disabled tray":
			_add(game, CHARGE)
			_add(game, VaultBuilding.Kind.KITCHEN)
			_add(game, VaultBuilding.Kind.GROW_TRAY).manually_disabled = true
			_regrid(game)
			text = "Next: YOU enable a Grow Tray · THEY grow"
	for blocked: bool in [false, true]:
		if blocked:
			_zone_all_but(game, 0)
		orders.refresh()
		_expect_card(game, blocked, 34 if need == "power" else 16)
		var primary := orders._primary_next_step()
		_assert_equal(primary.text, text, "real life-support diagnosis")
		if need == "disabled tray":
			_assert_false(primary.get("urgent", false), "non-urgent food step")
		_assert_equal(orders._displayed_next_step, primary, "life support retains priority")
		_assert_true(orders.objective_label.text.begins_with(text), "life support visible with any air countdown")
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	orders.refresh()
	_assert_false(orders.comfort_box.visible, "paid Annex hides Comfort")
	_assert_equal(orders._displayed_next_step.text, text, "life support still leads while the Annex waits")
	_dispose(game)


func _test_room_load() -> void:
	var game := _comfort_game()
	var orders := game.player_orders
	var button := orders.comfort_button
	_expect_comfort(game, false)
	_assert_true(game.save_game(false), "save ready vault")
	_zone_all_but(game, 0)
	_expect_comfort(game, true)
	_assert_true(game.save_game(false, game.checkpoint_path), "save blocked vault")
	for blocked: bool in [false, true, false, true]:
		_assert_true(game.load_game(game.checkpoint_path if blocked else game.save_path), "LOAD blocked=%s" % blocked)
		_assert_true(game.player_orders == orders and orders.comfort_button == button, "same UI after LOAD")
		for repeat in 3:
			_expect_comfort(game, blocked)
	game.new_wing()
	game.begin_shift()
	orders.refresh()
	_assert_true(game.player_orders == orders and orders.comfort_button == button, "same UI after New Wing")
	_assert_false(game.comfort_pending() or orders.comfort_box.visible, "New Wing hides Comfort")
	_assert_false(orders.objective_label.text.contains("comfort"), "New Wing clears Comfort guidance")
	_assert_true(game.load_game(), "LOAD ready vault after New Wing")
	_expect_comfort(game, false)
	_dispose(game)


func _rail_rects(orders: PlayerOrders) -> Array:
	var rects := []
	for control: Control in [orders.hud_rail_content, orders.objective_label, orders.comfort_box,
			orders.comfort_button, orders.annex_box, orders.right_scroll]:
		rects.append(control.get_global_rect())
	return rects


func _text_width(control: Control) -> float:
	return control.get_theme_font("font").get_string_size(control.text, HORIZONTAL_ALIGNMENT_LEFT, -1, control.get_theme_font_size("font_size")).x


func _test_room_fit() -> void:
	var game := _comfort_game()
	var orders := game.player_orders
	var button := orders.comfort_button
	var label := orders.objective_label
	_expect_comfort(game, false)
	await _layout()
	_assert_equal(root.get_visible_rect(), Rect2(0, 0, 1280, 720), "viewport")
	var ready := _rail_rects(orders)
	print("[GEOM] ready rail, Next, Comfort, button, Annex, roster = ", ready)
	_assert_equal(ready, [
		Rect2(971, 53, 308, 658), Rect2(983, 63, 284, 49), Rect2(983, 154, 284, 51),
		Rect2(983, 174, 284, 31), Rect2(983, 209, 284, 61), Rect2(983, 423, 284, 278),
	], "ordinary Comfort and rail geometry at 1280x720")
	await _hover_tip(button, "ready Comfort", READY_TIP)
	_zone_all_but(game, 0)
	_expect_comfort(game, true)
	await _layout()
	print("[GEOM] blocked rail, Next, Comfort, button, Annex, roster = ", _rail_rects(orders))
	_assert_equal(_rail_rects(orders), ready, "blocking Comfort preserves card and rail geometry")
	var spare := button.size.x - button.get_theme_stylebox("normal").get_minimum_size().x - _text_width(button)
	var next_spare := 2.0 * label.size.x - _text_width(label)
	print("[FIT] blocked caption spare=%.1f px, two-line Next spare=%.1f px" % [spare, next_spare])
	_assert_true(spare >= 12.0, "blocked caption spare >= 12 px")
	_assert_true(next_spare >= 12.0 and label.get_line_count() <= 2, "blocked Next fits two lines with >= 12 px spare")
	await _hover_tip(button, "blocked Comfort", ROOM_TIP)
	game.food_system.salvage = 100
	orders.refresh()
	_expect_card(game, true, 0)
	_assert_equal(orders.keep_running_default_step(), ROOM_STEP, "ample salvage cannot create floor")
	_dispose(game)
