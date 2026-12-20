extends "res://tests/contracts_base.gd"

const NODE := VaultBuilding.Kind.GENERATOR
const STATION := VaultBuilding.Kind.KITCHEN
const TRAY := VaultBuilding.Kind.GROW_TRAY
const FULL := "Queues a Charge Node, a Nutrient Station and a Grow Tray · 40 salvage.\nYour crew builds them. Held while the hatch still needs its patch salvage."
const PAIR := "Queues a Nutrient Station and a Grow Tray · 22 salvage.\nYour crew builds them. Held while the hatch still needs its patch salvage."
const FIRST := "Queues only a Nutrient Station · 10 salvage.\nStill needed: a Charge Node and a Grow Tray.\nHeld while the hatch still needs its patch salvage."
const SECOND := "Queues only a Grow Tray · 12 salvage.\nStill needed: a Charge Node.\nHeld while the hatch still needs its patch salvage."
const SUCCESS := "Food plan queued: Nutrient Station, Grow Tray and their power."
const POWER := " Power still short: build a Charge Node."


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("held and unaffordable explanations follow the caption", _test_empty)
	_run_case("05 Lean Stores reserves both taps and warns about planned power", _test_lean)
	_run_case("partial and full receipts at the power boundary", _test_power)
	_run_case("press rechecks the Next-led offer and floor", _test_changed_offer)
	_run_case("WARNING, LOAD, expiry, New Wing and passive refresh", _test_lifecycle)
	_run_case("Keep Running and away replay", _test_away)
	await _run_frame_case("opening and post-seal rails match ccef179c", _test_rail)
	await _run_frame_case("ZONE, stale presses, disabled clicks and exact capacity", _test_floor)
	await _run_frame_case("ten-crew roster with and without Also", _test_roster)
	await _run_frame_case("native tooltips stay on screen", _test_popups)
	_finish_suite("FOOD PLAN HONESTY")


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


func _opening(salvage := 48, spare := false) -> VaultGame:
	var game := _pre_win()
	game.food_system.salvage = salvage
	if spare:
		_add(game, NODE)
	_regrid(game)
	game.player_orders.refresh()
	return game


func _sealed(tray := false) -> VaultGame:
	var game := _pre_win()
	_calm(game)
	for kind: int in [VaultBuilding.Kind.BED, VaultBuilding.Kind.BED, NODE, NODE, AR, VaultBuilding.Kind.RECREATION_CONSOLE]:
		_add(game, kind)
	if tray:
		_add(game, TRAY)
	for x in range(17, 29):
		var cell := Vector2i(x, 10)
		game.map_grid.queue_dig(cell)
		game.map_grid.apply_dig_work(cell, 8.0)
	game.reclaim_active = true
	game.food_system.raw_food = 0
	_stock(game, 60, 100)
	game.day_cycle.elapsed_seconds = 70.0
	game.breach_system.advance(0.0, game.breach_system.warning_at)
	game.breach_system.add_delivery(BreachSystem.PATCH_COST)
	game.breach_system.apply_patch_work(BreachSystem.PATCH_WORK_SECONDS)
	game.player_orders.show_breach_warning(false)
	_regrid(game)
	game.player_orders.refresh()
	return game


func _rail_text(node: Node) -> Array[String]:
	var lines: Array[String] = []
	for child in node.get_children():
		if child is Control and child.is_visible_in_tree():
			if child is Label or child is Button or child is RichTextLabel:
				lines.append(child.text)
			lines.append_array(_rail_text(child))
	return lines


func _width(button: Button, caption: String) -> float:
	var font := button.get_theme_font("font")
	return font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x


func _test_empty() -> void:
	var game := _opening(13)
	var orders := game.player_orders
	var button := orders.food_plan_button
	_assert_true(button.disabled, "patch reserve held")
	_assert_equal(button.text, "Keep 4 salvage for the hatch", "held caption")
	_assert_equal(button.tooltip_text, "Held: the hatch still needs 4 salvage for its patch.", "held tooltip")
	game.food_system.salvage = 5
	game.breach_system.patch_delivered = 3
	orders.refresh()
	_assert_equal(button.tooltip_text, "Held: the hatch still needs 1 salvage for its patch.", "remaining patch only")
	game.breach_system.patch_delivered = 4
	game.breach_system.phase = BreachSystem.Phase.SEALED
	orders.refresh()
	_assert_true(button.disabled, "short after patch")
	_assert_equal(button.text, "Need 10 salvage: Nutrient Station", "short caption")
	_assert_equal(button.tooltip_text, "Needs 10 salvage free for Nutrient Station.", "short tooltip")
	_add(game, STATION)
	orders.refresh()
	_assert_equal(button.text, "Need 12 salvage: Grow Tray", "short caption follows the missing piece")
	_assert_equal(button.tooltip_text, "Needs 12 salvage free for Grow Tray.", "short tooltip follows the caption")
	_dispose(game)


func _test_lean() -> void:
	for stock in [30, 22]:
		var game := _spawn_game()
		game.new_game(false, 8, 5)
		game.begin_shift()
		game.user_paused = true
		_assert_equal(game.food_system.salvage, 30, "05 starting stock")
		game.food_system.salvage = stock
		game.player_orders.refresh()
		var button := game.player_orders.food_plan_button
		_assert_equal(button.tooltip_text, FIRST, "only Station offered")
		_assert_equal(game._planned_power_spare(), 1, "initial spare")
		button.pressed.emit()
		_assert_equal(game.buildings[-1].kind, STATION, "first tap queues Station")
		_assert_equal(game.queued_build_commitment(), 10, "unpaid Station")
		_assert_equal(game.food_plan_spendable(), stock - 14, "reserve patch and Station")
		_assert_equal(game._planned_power_spare(), -1, "Station alone exceeds power")
		_assert_equal(game.status_message, "Food plan queued: Nutrient Station · 10 salvage." + POWER, "first receipt")
		_assert_equal(game.status_message_left, 5.0, "receipt time unchanged")
		if stock == 30:
			_assert_false(button.disabled, "second tap affordable")
			_assert_equal(button.text, "Grow Tray · 12", "next caption")
			_assert_equal(button.tooltip_text, SECOND, "only Tray offered, still needs power")
			button.pressed.emit()
			_assert_equal(game.buildings[-1].kind, TRAY, "second tap queues Tray")
			_assert_equal(game.queued_build_commitment(), 22, "both commitments")
			_assert_equal(game.food_plan_spendable(), 4, "patch still reserved")
			_assert_equal(game._planned_power_spare(), -4, "both exceed power")
			_assert_equal(game.status_message, "Food plan queued: Grow Tray · 12 salvage." + POWER, "second receipt")
			_assert_false(button.is_visible_in_tree(), "both queued, card hidden")
		else:
			_assert_true(button.disabled, "unpaid Station prevents second offer")
			_assert_equal(button.tooltip_text, "Held: the hatch still needs 4 salvage for its patch.", "reserve restored")
			button.pressed.emit()
			_assert_equal(game.queued_build_commitment(), 10, "cannot promise the same salvage twice")
		_assert_equal(game.food_system.salvage, stock, "no pickup yet")
		_assert_equal(game.food_plan_patch_owed(), 4, "patch untouched")
		_dispose(game)


func _test_power() -> void:
	var game := _opening(14, true)
	var button := game.player_orders.food_plan_button
	_assert_equal(button.tooltip_text, "Queues only a Nutrient Station · 10 salvage.\nStill needed: a Grow Tray.\nHeld while the hatch still needs its patch salvage.", "no missing Node")
	button.pressed.emit()
	_assert_equal(game.status_message, "Food plan queued: Nutrient Station · 10 salvage.", "powered partial receipt")
	_dispose(game)
	# Exact balance after the Station. The remaining Tray would overload it.
	game = _opening(30, true)
	for i in 6:
		_add(game, VaultBuilding.Kind.LAMP)
	game.player_orders.refresh()
	game.player_orders.food_plan_button.pressed.emit()
	_assert_equal(game._planned_power_spare(), 0, "exact balance")
	_assert_equal(game.status_message, "Food plan queued: Nutrient Station · 10 salvage.", "no warning for future demand")
	_dispose(game)
	game = _opening(48, true)
	for i in 3:
		_add(game, VaultBuilding.Kind.LAMP)
	game.player_orders.refresh()
	game.player_orders.food_plan_button.pressed.emit()
	_assert_equal(game._planned_power_spare(), 0, "exact balance with both fixtures")
	_assert_equal(game.status_message, SUCCESS, "zero spare still carries the full plan")
	_dispose(game)
	# A full offer can still be underpowered when the wing was already overloaded.
	game = _opening()
	for i in 4:
		_add(game, VaultBuilding.Kind.LAMP)
	game.player_orders.refresh()
	game.player_orders.food_plan_button.pressed.emit()
	_assert_equal(game._planned_power_spare(), -1, "one new generator still falls short")
	_assert_equal(game.status_message, "Food plan queued: Charge Node, Nutrient Station and Grow Tray · 40 salvage.", "actual offer, no redundant Node prompt")
	_dispose(game)


func _test_changed_offer() -> void:
	var game := _sealed()
	var button := game.player_orders.food_plan_button
	_assert_equal(button.text, "Tray + Station · 22", "Next leads with Tray")
	var cells := game._annex_free_cells(game.map_grid.get_floor_cells().size())
	for cell in cells.slice(1):
		game.map_grid.paint_stockpile(cell)
	button.pressed.emit()
	_assert_equal(game.status_message, "Not enough free floor for Grow Tray and Nutrient Station; free 1 floor cell first.", "one short in Next order")
	game.map_grid.clear_stockpile(cells[1])
	game.player_orders.refresh()
	_assert_false(button.disabled, "both fit again")
	# Stock and space change together before the next refresh. Only the Tray now fits.
	game.food_system.salvage = 20
	game.map_grid.paint_stockpile(cells[1])
	button.pressed.emit()
	_assert_equal(game.buildings[-1].kind, TRAY, "press uses the current lead")
	_assert_equal(game.status_message, "Food plan queued: Grow Tray · 12 salvage.", "new offer and pre-placement cost")
	_dispose(game)


func _test_lifecycle() -> void:
	var game := _opening(30)
	var orders := game.player_orders
	var button := orders.food_plan_button
	game.breach_system.phase = BreachSystem.Phase.WARNING
	orders.refresh()
	_assert_false(button.is_visible_in_tree(), "hidden for WARNING")
	game.breach_system.phase = BreachSystem.Phase.DORMANT
	orders.refresh()
	_assert_true(button.is_visible_in_tree(), "visible again")
	_assert_true(game.save_game(false), "save partial offer")
	button.pressed.emit()
	_assert_equal(button.tooltip_text, SECOND, "advanced offer")
	_assert_true(game.status_message in orders.tool_status.text, "receipt visible")
	var before := game.create_snapshot().duplicate(true)
	var resources := [game.food_system.salvage, game.food_system.raw_food, game.food_system.meals, game.queued_build_commitment()]
	for i in 100:
		orders.refresh()
	_assert_variants_equal(before, game.create_snapshot(), "passive refresh preserves snapshot")
	_assert_equal([game.food_system.salvage, game.food_system.raw_food, game.food_system.meals, game.queued_build_commitment()], resources, "no resource or commitment drift")
	_assert_equal(game.status_message_left, 5.0, "refresh does not tick the receipt")
	game._process(5.1)
	_assert_equal(game.status_message_left, 0.0, "receipt expires")
	_assert_false("Food plan queued" in orders.tool_status.text, "tool help returns")
	_assert_true(game.load_game(), "LOAD partial offer")
	orders.refresh()
	_assert_equal(button.tooltip_text, FIRST, "LOAD restores offer")
	_assert_equal(game.queued_build_commitment(), 0, "no stale commitment")
	game.new_wing()
	game.begin_shift()
	game.user_paused = true
	orders.refresh()
	_assert_equal(button.tooltip_text, FULL, "New Wing restores full plan")
	_assert_true(button.is_visible_in_tree() and not button.disabled, "fresh button available")
	_dispose(game)


func _test_away() -> void:
	var game := _running()
	var orders := game.player_orders
	orders.refresh()
	_assert_true(game.food_plan_pending(), "missing fixtures in a kept wing")
	_assert_false(orders.food_plan_box.visible, "hidden in Keep Running")
	_assert_true(game.start_away_catchup(2, 3600), "away replay starts")
	var before := game.buildings.size()
	game.status_message = SUCCESS
	orders.food_plan_button.pressed.emit()
	_assert_equal(game.status_message, SUCCESS, "refused tap leaves even a previous success alone")
	_assert_equal(game.buildings.size(), before, "no placement during replay")
	game._run_away_tick()
	game._run_away_tick()
	_assert_true(orders.is_away_card_open() and not game.away_active(), "replay finished")
	orders.away_stay_button.pressed.emit()
	orders.refresh()
	_assert_false(orders.food_plan_box.visible, "still hidden after replay")
	_dispose(game)


func _check_roster(orders: PlayerOrders, also: bool) -> void:
	_assert_equal(orders.also_label.is_visible_in_tree(), also, "Also visibility")
	_assert_true(orders.right_scroll.size.y >= (125 if also else 150), "roster height %.0f" % orders.right_scroll.size.y)
	_assert_equal(orders.objective_label.get_global_rect(), Rect2(983, 63, 284, 49), "Next rect")


func _test_rail() -> void:
	# Visible rail text, in tree order, captured on ccef179c after layout.
	var opening := [
		"Next: YOU place 1 bunk · THEY craft from Craft", "STATUS NOMINAL", "FOOD PLAN",
		"Charge + Station + Tray · 40", "Spend 8: place 1 bunk", "DETAILS ▸", "RESIDENT ROSTER", "PRIORITIES [P]",
		"Ari · HP 100 · MOOD 72 · LOW 55\nIdle", "Bo · HP 100 · MOOD 72 · LOW 70\nIdle",
		"Cyra · HP 100 · MOOD 72 · LOW 72\nIdle", "Dax · HP 100 · MOOD 72 · LOW 72\nIdle", "INSPECTOR",
		"AUTO WORK is the main loop (Dig/Haul/Craft/Cook defaults). Optional: [R] draft/undraft; right-click drafted = move, undrafted = force once. PRIORITIES [P] only to specialize."
	]
	var sealed := [
		"Next: YOU spend 12: build Grow Tray · THEY haul output", "STATUS NOMINAL", "FOOD PLAN",
		"Tray + Station · 22", "Spend 12: build Grow Tray", "WING ORDERS · 0/2", "Reclamation · +18 in 25 s · 8 left",
		"[  ] Fit Grow Mk II → Charge Mk II", "[  ] Stock 16 meals (16/16) → Air Mk II", "DETAILS ▸", "RESIDENT ROSTER", "PRIORITIES [P]",
		"Ari · HP 100 · MOOD 100 · LOW 100\nIdle", "Bo · HP 100 · MOOD 100 · LOW 100\nIdle",
		"Cyra · HP 100 · MOOD 100 · LOW 100\nIdle", "Dax · HP 100 · MOOD 100 · LOW 100\nIdle",
		"MAINTENANCE HATCH", "CONTAINED · Patch complete\nNo further breach oxygen loss."
	]
	var tips := [FULL, FIRST, PAIR,
		"Queues a Grow Tray and a Nutrient Station · 22 salvage.\nYour crew builds them. Held while the hatch still needs its patch salvage.",
		"Queues a Nutrient Station · 10 salvage.\nYour crew builds them. Held while the hatch still needs its patch salvage."]
	var queued := [[NODE, STATION, TRAY], [STATION], [STATION, TRAY], [TRAY, STATION], [STATION]]
	for i in 5:
		var also := i == 4
		var game := _sealed(also) if i >= 3 else _opening(30 if i == 1 else 48, i == 2)
		var orders := game.player_orders
		var button := orders.food_plan_button
		await _layout()
		var expected := sealed.duplicate() if i >= 3 else opening.duplicate()
		if i == 1:
			expected[3] = "Nutrient Station · 10"
		if i == 2:
			expected[3] = "Station + Tray · 22"
		if also:
			expected[0] = "Next: YOU spend 10: build Nutrient Station · THEY cook/haul"
			expected[3] = "Nutrient Station · 10"
			expected[4] = "Spend 10: build Nutrient Station"
			expected.insert(1, "Also: fit Grow Tray Mk II · 18")
		_assert_equal(_rail_text(orders.hud_rail_content), expected, "entire rail %d" % i)
		_check_roster(orders, also)
		var y := 176 if also else 154
		_assert_equal(orders.food_plan_box.get_global_rect(), Rect2(983, y, 284, 51), "card rect")
		_assert_equal(button.get_global_rect(), Rect2(983, y + 20, 284, 31), "button rect")
		_assert_equal(button.tooltip_text, tips[i], "offer order and cost")
		var before := game.buildings.size()
		await _click(game, button)
		var added := []
		for building in game.buildings.slice(before):
			added.append(building.kind)
		_assert_equal(added, queued[i], "real click queues in caption order")
		if i != 1:
			_assert_equal(game.status_message, SUCCESS, "complete powered plan retains original status")
			_assert_equal(game.status_message_left, 5.0, "original duration")
		_dispose(game)


func _test_floor() -> void:
	var names := ["Nutrient Station", "Nutrient Station and Grow Tray", "Charge Node, Nutrient Station and Grow Tray"]
	for count in [1, 2, 3]:
		var game := _opening(30 if count == 1 else 48, count == 2)
		var orders := game.player_orders
		var button := orders.food_plan_button
		var caption := button.text
		var tip := button.tooltip_text
		var before := game.buildings.size()
		var stock := game.food_system.salvage
		var cells := game._annex_free_cells(game.map_grid.get_floor_cells().size())
		for cell in cells:
			game.map_grid.paint_stockpile(cell)
		_assert_false(button.disabled, "stale enabled control")
		button.pressed.emit()
		var suffix := "" if count == 1 else "s"
		_assert_equal(game.status_message, "Not enough free floor for %s; free %d floor cell%s first." % [names[count - 1], count, suffix], "guard rechecks stockpile floor")
		_assert_equal(game.status_message_left, 4.0, "floor warning duration")
		_assert_true(button.disabled, "guard refreshes the button")
		for free in range(count + 1):
			if free > 0:
				_assert_true(game.map_grid.clear_stockpile(cells[free - 1]), "clear ZONE")
			orders.refresh()
			await _layout()
			_assert_equal(game._annex_free_cell_count(count + 1), free, "exact free floor")
			if free == count:
				break
			var need: int = count - free
			var short := "Need %d free floor cell%s" % [need, "" if need == 1 else "s"]
			var long := "Free %d floor cell%s: %s" % [need, "" if need == 1 else "s", names[count - 1]]
			var room := button.size.x - button.get_theme_stylebox("disabled").get_minimum_size().x
			print("[FLOOR] %s = %.0f px, %s = %.0f px, available %.0f px" % [long, _width(button, long), short, _width(button, short), room])
			_assert_equal(button.size.x, 284.0, "button stays in the rail")
			_assert_true(_width(button, button.text) <= room, "disabled caption fits")
			_assert_true(button.disabled and button.is_visible_in_tree(), "visible but blocked")
			_assert_equal(button.text, short, "additional cells needed")
			_assert_equal(button.tooltip_text, "Not enough free floor: needs %d, has %d.\nDig rock [E] or clear stockpile cells [X] to make room." % [count, free], "floor tooltip")
			game.status_message = "Disabled click sentinel"
			await _click(game, button)
			_assert_equal(game.status_message, "Disabled click sentinel", "disabled click emits no press")
			_assert_equal([game.buildings.size(), game.food_system.salvage, game.queued_build_commitment()], [before, stock, 0], "nothing queued, spent or committed")
		_assert_false(button.disabled, "exact capacity enabled")
		_assert_equal([button.text, button.tooltip_text], [caption, tip], "clearing restores original offer")
		await _click(game, button)
		_assert_equal(game.buildings.size(), before + count, "real click at exact capacity")
		_dispose(game)


func _test_roster() -> void:
	var game := _wing_open(3, VaultGame.PERK_VOLUNTEER)
	_add(game, AR)
	_add(game, AR)
	_regrid(game)
	_unlocked(2764, 130, game)
	_assert_equal(game.get_alive_count(), 10, "full roster")
	game.selected_breach = false
	game.selected_resident_id = -1
	game.selected_building_id = -1
	for also in [true, false]:
		if not also:
			for building in game.buildings:
				if building.complete and building.get_upgrade_cost() > 0:
					building.upgrade_tier = 2
		game.player_orders.refresh()
		await _layout()
		_check_roster(game.player_orders, also)
	_dispose(game)


func _move_pointer(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)


func _test_popups() -> void:
	var game := _opening()
	var button := game.player_orders.food_plan_button
	for stock in [48, 30, 13, 5, 44, 50]:
		game.food_system.salvage = stock
		if stock == 5:
			game.breach_system.patch_delivered = 4
		if stock == 44:
			for cell in game._annex_free_cells(game.map_grid.get_floor_cells().size()):
				game.map_grid.paint_stockpile(cell)
		if stock == 50:
			for cell in game.map_grid.stockpile_cells.keys():
				game.map_grid.clear_stockpile(cell)
			_add(game, NODE)
		game.player_orders.refresh()
		await _layout()
		_move_pointer(button.get_global_rect().get_center())
		await create_timer(0.8).timeout
		var found := false
		for popup in root.get_embedded_subwindows():
			if not popup is PopupPanel or not popup.visible:
				continue
			for label in popup.get_children(true):
				if label is Label:
					found = true
					_assert_equal(label.text, button.tooltip_text, "popup copy")
					_assert_true(root.get_visible_rect().encloses(Rect2(popup.position, popup.size)), "popup on screen")
					_assert_true(label.get_minimum_size().x <= label.size.x, "all lines fit")
					print("[TOOLTIP] %s popup %s" % [button.text, popup.size])
		_assert_true(found, "native popup for " + button.text)
		_move_pointer(Vector2.ONE)
		await _layout()
	_dispose(game)
