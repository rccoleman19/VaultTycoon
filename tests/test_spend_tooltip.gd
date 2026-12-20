extends "res://tests/test_tooltip_legibility.gd"

# The inherited _spawn_game isolates the slot, checkpoint, records, Best and preferences.
const BED := VaultBuilding.Kind.BED
const TRAY := VaultBuilding.Kind.GROW_TRAY
const CHARGE := VaultBuilding.Kind.GENERATOR
const REC := VaultBuilding.Kind.RECREATION_CONSOLE
const STATION := VaultBuilding.Kind.KITCHEN
const BUILDS := {
	REC: ["Rec Console", 8], STATION: ["Nutrient Station", 10], TRAY: ["Grow Tray", 12],
	AR: ["Air Recycler", 14], CHARGE: ["Charge Node", 18],
}
const SINGLE_TIP := "Places a bunk blueprint on reachable free floor.\nYour crew builds it. Use CANCEL [X] to remove it before completion."
const MULTI_TIP := "Places up to %d bunk blueprints on reachable free floor.\nYour crew builds them. Use CANCEL [X] before completion."
const BUILD_TIP := "Places a %s blueprint on reachable free floor.\nYour crew builds it. Use CANCEL [X] to remove it before completion."
const FIT_TIP := "Optional post-seal Mk II fit: selects the fixture; buy it in the inspector. Charge Mk II gives +3 power for a second Grow Tray."
const OPENING_TIP := "Queues the standard opening: dig marks, two Bunks, a Charge Node, a Nutrient Station and a Grow Tray. Step 2 offers the Air Recycler."
const AIR_TIP := "Places an Air Recycler blueprint at the recommended spot.\nIf the spot is taken, use AIR to place one elsewhere."
const RECLAIM_TIP := "Starts reclamation and grants 18 salvage immediately.\nQueues two bunks near the starting room.\nIf there is no room, place them with BUNK."
const ONE_BUNK := {"tool": "bed", "text": "Next: YOU place 1 bunk"}
const THREE_BUNKS := {"tool": "bed", "text": "Next: YOU place 3 bunks"}
const NEUTRAL := {"tool": "select"}
const GROW_FIT := "Grow Tray Mk II · 18 salvage"
const AIR_CAPTION := "Place Air Recycler · 14 salvage"


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("one bunk, capped count and multiple bunks", _test_bunk_clicks)
	for kind: int in BUILDS:
		await _run_frame_case("named " + BUILDS[kind][0], _test_named.bind(kind))
	for path: String in ["low mood", "food station", "food tray", "raw pile", "power", "Air", "Air power"]:
		await _run_frame_case("fallback " + path, _test_nudge.bind(path))
	for fit: Array in [
		[TRAY, GROW_FIT], [CHARGE, "Charge Mk II · 18 · +3 power"],
		[CHARGE, "Tray unpowered · Charge Mk II 18"], [AR, "Air Mk II · 18 salvage · -1 power"],
		[RK, "Reclaimer Mk II · 24 salvage"],
	]:
		await _run_frame_case(fit[1], _test_fit_click.bind(fit[0], fit[1]))
	await _run_frame_case("one Spend button across offers and native popups", _test_offer_changes)
	_run_case("hidden Spend branches clear the preceding offer", _test_hidden_spend)
	for mode: String in ["Queue 2 bunks", "Begin reclamation · 2 bunks", "blocked"]:
		await _run_frame_case("Idle Start through " + mode, _test_idle_stages.bind(mode))
	await _run_frame_case("LOAD both ways and New Wing", _test_vault_changes)
	await _run_frame_case("idle and running contract cards", _test_card_rects)
	await _run_frame_case("ten crew with and without Also", _test_contract_tips)
	_finish_suite("SPEND TOOLTIP")


func _seal_for_spend(game: VaultGame) -> void:
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	_assert_true(game.breach_system.is_sealed(), "hatch sealed")


func _stocked_wing(kinds: Array) -> VaultGame:
	var game := _pre_win()
	_seal_for_spend(game)
	game.reclaim_active = true
	_stock(game, 100, 100)
	game.food_system.raw_food = 0
	_calm(game)
	for kind: int in kinds:
		_add(game, kind)
	_regrid(game)
	game.player_orders.refresh()
	return game


# Hold Next fixed to exercise the Spend dispatch independently of priority and hold timers.
func _hold(orders: PlayerOrders, step: Dictionary) -> void:
	orders._displayed_next_step = step.duplicate(true)
	orders._refresh_upgrade_offer()


func _build_caption(kind: int) -> String:
	return "Spend %d: build %s" % [BUILDS[kind][1], BUILDS[kind][0]]


func _named_step(kind: int) -> Dictionary:
	return {"action": "spend", "tool": "select", "text": "Next: YOU spend %d: build %s · THEY craft" % [BUILDS[kind][1], BUILDS[kind][0]]}


func _expect_button(button: Button, caption: String, tip: String) -> void:
	_assert_true(button.is_visible_in_tree(), caption + " visible")
	_assert_false(button.disabled, caption + " enabled")
	_assert_equal(button.text, caption, "caption")
	_assert_equal(button.tooltip_text, tip, caption + " exact tooltip")


func _expect_hidden(button: Button, context: String) -> void:
	_assert_false(button.is_visible_in_tree(), context + " hidden")
	_assert_equal(button.tooltip_text, "", context + " cleared")


func _popup_text(panel: PopupPanel) -> String:
	if panel != null:
		for child in panel.get_children(true):
			if child is Label:
				return child.text
	return "<closed>"


# Button rects measured before the change on 8fb92ecb. Only observe the native
# popup across a stationary offer change. A fresh hover must show the new text.
func _hover_offer(button: Button, y: int, change := Callable()) -> void:
	await _layout()
	var caption := button.text
	var bounds := Rect2(0, 0, 1280, 720)
	var rect := button.get_global_rect()
	print("[LAYOUT] %s button=%s" % [caption, rect])
	_assert_equal(root.get_visible_rect(), bounds, "viewport")
	_assert_equal(rect, Rect2(983, y, 284, 31), caption + " button at 8fb92ecb")
	_move_pointer(rect.get_center())
	_assert_equal(root.gui_get_hovered_control(), button, caption + " hovered")
	await create_timer(0.8).timeout
	var panel := _visible_tooltip()
	_assert_true(panel != null, caption + " native PopupPanel")
	if panel != null:
		_assert_equal(_popup_text(panel), button.tooltip_text, caption + " popup label")
		var popup_rect := Rect2(panel.position, panel.size)
		_assert_true(popup_rect.has_area() and bounds.encloses(popup_rect), caption + " fits viewport")
		var style := panel.get_theme_stylebox("panel", "TooltipPanel") as StyleBoxFlat
		_assert_true(style != null, caption + " flat panel")
		if style != null:
			print("[TOOLTIP] %s popup=%s bg=%s" % [caption, popup_rect, style.bg_color])
			_assert_equal(style.bg_color, Color("121b21"), caption + " opaque background")
	if change.is_valid():
		change.call()
		await _layout()
		_assert_equal(root.gui_get_hovered_control(), button, "pointer still on Spend")
		print("[STATIONARY] %s -> %s control=%s popup=%s" % [caption, button.text, JSON.stringify(button.tooltip_text), JSON.stringify(_popup_text(_visible_tooltip()))])
	_move_pointer(Vector2(1, 1))
	await _layout()
	_assert_equal(_visible_tooltip(), null, caption + " popup dismissed")


func _click_placement(game: VaultGame, kind: int, count := 1) -> void:
	var button := game.player_orders.upgrade_offer_button
	var context := button.text
	var before := game.buildings.size()
	var balance := game.food_system.salvage
	await _layout()
	await _click(game, button)
	_assert_equal(game.buildings.size(), before + count, context + " added blueprints")
	_assert_equal(game.selected_building_id, -1, context + " no inspector selection")
	_assert_equal(game.food_system.salvage, balance, context + " no purchase")
	_assert_equal(game.active_tool, "select", context + " no build tool armed")
	var cells: Array[Vector2i] = []
	for building: VaultBuilding in game.buildings.slice(before):
		_assert_equal(building.kind, kind, context + " correct fixture")
		_assert_false(building.complete, context + " unfinished")
		_assert_true(game.map_grid.is_walkable(building.cell) and game.player_orders._crew_can_reach(building.cell), context + " reachable")
		cells.append(building.cell)
	game.set_tool("cancel")
	for cell: Vector2i in cells:
		_assert_true(game.issue_order(cell), context + " CANCEL")
		_assert_equal(game.get_building_at(cell), null, context + " removed")
	game.set_tool("select")
	_assert_equal(game.buildings.size(), before, context + " original fixtures intact")


func _test_bunk_clicks() -> void:
	var game := _stocked_wing([CHARGE, AR, TRAY])
	var orders := game.player_orders
	var button := orders.upgrade_offer_button
	for count in [1, 2, 3]:
		game.food_system.salvage = 8 * count
		_hold(orders, THREE_BUNKS)
		var caption := "Spend 8: place 1 bunk" if count == 1 else "Spend %d: place %d bunks" % [8 * count, count]
		_expect_button(button, caption, SINGLE_TIP if count == 1 else MULTI_TIP % count)
		await _click_placement(game, BED, count)
	_dispose(game)


func _test_named(kind: int) -> void:
	var game := _stocked_wing([])
	var orders := game.player_orders
	_hold(orders, _named_step(kind))
	_assert_equal(orders._displayed_spend_build_kind(), kind, "named branch")
	_expect_button(orders.upgrade_offer_button, _build_caption(kind), BUILD_TIP % BUILDS[kind][0])
	await _click_placement(game, kind)
	_dispose(game)


func _test_nudge(path: String) -> void:
	var game: VaultGame
	var kind: int
	var step := NEUTRAL
	match path:
		"low mood":
			game = _stocked_wing([CHARGE, AR, TRAY])
			game.residents[0].needs.mood = 9.0
			kind = REC
		"food station", "food tray":
			game = _stocked_wing([CHARGE, AR] if path == "food station" else [CHARGE, AR, STATION])
			game.residents[0].needs.food = 0.0
			kind = STATION if path == "food station" else TRAY
			_assert_true(game.player_orders._food_nudge_active(), "food crisis")
		"raw pile", "power":
			game = _stocked_wing([CHARGE, AR] if path == "raw pile" else [CHARGE, AR, STATION, VaultBuilding.Kind.LAMP, VaultBuilding.Kind.LAMP])
			game.food_system.raw_food = 8
			kind = STATION if path == "raw pile" else CHARGE
			_assert_equal(game.player_orders.salvage_nudge_kind(), kind, "raw pile with planned power")
		"Air", "Air power":
			game = _stocked_wing([CHARGE] if path == "Air" else [])
			game.oxygen_system.oxygen = 5.0
			kind = AR if path == "Air" else CHARGE
			step = {"cause": "air", "tool": "air" if kind == AR else "generator"}
			_assert_equal(game.player_orders._air_warning_kind(), kind, "Air warning need")
	var orders := game.player_orders
	_hold(orders, step)
	_assert_equal(orders._displayed_spend_build_kind(), -1, "no named spend")
	_assert_equal(orders._upgrade_offer_target(), null, "no Mk II selection")
	_assert_equal(orders._upgrade_offer_nudge_kind(), kind, "fallback kind")
	_expect_button(orders.upgrade_offer_button, _build_caption(kind), BUILD_TIP % BUILDS[kind][0])
	await _click_placement(game, kind)
	_dispose(game)


func _test_fit_click(kind: int, caption: String) -> void:
	var game := _running() if kind == RK else _stocked_wing([])
	_stock(game, 100, 100)
	var charge := _add(game, CHARGE)
	var air := _add(game, AR)
	var target: VaultBuilding
	match kind:
		TRAY:
			target = _add(game, TRAY)
		CHARGE:
			target = charge
			game.wing_orders_claimed.append(VaultGame.ORDER_FIT_GROW_MK2)
		AR:
			target = air
			game.wing_orders_claimed.append(VaultGame.ORDER_STOCK_MEALS)
		RK:
			game.wing_orders_claimed.clear()
			target = _reclaimer(game)
	_regrid(game)
	if caption.begins_with("Tray unpowered"):
		_add(game, TRAY).powered = false
	var orders := game.player_orders
	orders.refresh()
	_hold(orders, NEUTRAL)
	_assert_equal(orders._upgrade_offer_target(), target, "exact fixture offered")
	_expect_button(orders.upgrade_offer_button, caption, FIT_TIP)
	var before := game.buildings.size()
	await _layout()
	await _click(game, orders.upgrade_offer_button)
	_assert_equal(game.selected_building_id, target.building_id, "selects offered fixture")
	_assert_equal(target.upgrade_tier, 1, "no inspector purchase")
	_assert_equal(game.food_system.salvage, 100, "selection costs nothing")
	_assert_equal(game.buildings.size(), before, "no placement")
	_dispose(game)


func _test_offer_changes() -> void:
	var game := _stocked_wing([CHARGE, AR, TRAY])
	var orders := game.player_orders
	var button := orders.upgrade_offer_button
	_hold(orders, ONE_BUNK)
	_expect_button(button, "Spend 8: place 1 bunk", SINGLE_TIP)
	await _hover_offer(button, 231, _hold.bind(orders, THREE_BUNKS))
	_expect_button(button, "Spend 24: place 3 bunks", MULTI_TIP % 3)
	await _hover_offer(button, 231)
	_hold(orders, _named_step(STATION))
	_expect_button(button, _build_caption(STATION), BUILD_TIP % "Nutrient Station")
	await _hover_offer(button, 231)
	_hold(orders, NEUTRAL)
	_expect_button(button, GROW_FIT, FIT_TIP)
	await _hover_offer(button, 231)
	game.residents[0].needs.mood = 9.0
	_hold(orders, NEUTRAL)
	_expect_button(button, _build_caption(REC), BUILD_TIP % "Rec Console")
	await _hover_offer(button, 209)
	_calm(game)
	_hold(orders, NEUTRAL)
	_expect_button(button, GROW_FIT, FIT_TIP)
	_hold(orders, _named_step(AR))
	_expect_button(button, _build_caption(AR), BUILD_TIP % "Air Recycler")
	_hold(orders, _named_step(CHARGE))
	_expect_button(button, _build_caption(CHARGE), BUILD_TIP % "Charge Node")
	_assert_equal(orders.upgrade_offer_button, button, "same Spend button")
	_dispose(game)


func _test_hidden_spend() -> void:
	var game := _stocked_wing([CHARGE, AR, TRAY])
	var orders := game.player_orders
	var button := orders.upgrade_offer_button
	var stale := _named_step(CHARGE)
	stale["day7_charge"] = true
	_assert_false(orders._day7_charge_live(stale), "power blocker gone")
	for step: Dictionary in [{"text": "Next: THEY finish the bunks"}, {"hold_air_finish": true}, stale]:
		_hold(orders, NEUTRAL)
		_expect_button(button, GROW_FIT, FIT_TIP)
		_hold(orders, step)
		_expect_hidden(button, str(step))
	_hold(orders, ONE_BUNK)
	_expect_button(button, "Spend 8: place 1 bunk", SINGLE_TIP)
	game.food_system.salvage = 0
	orders._refresh_upgrade_offer()
	_expect_hidden(button, "zero bunks")
	for balance in [14, 13, 14]:
		game.food_system.salvage = balance
		_hold(orders, _named_step(AR))
		if balance == 13:
			_expect_hidden(button, "unaffordable Air")
		else:
			_expect_button(button, _build_caption(AR), BUILD_TIP % "Air Recycler")
	game.food_system.salvage = 18
	_hold(orders, NEUTRAL)
	_expect_button(button, GROW_FIT, FIT_TIP)
	_assert_true(game.place_blueprint(VaultBuilding.Kind.LAMP, _cell(game)), "unpaid Lumen")
	_assert_true(orders._spend_fit_withheld(orders._upgrade_offer_target()), "fit withheld")
	_hold(orders, NEUTRAL)
	_expect_hidden(button, "withheld fit")
	_dispose(game)
	game = _pre_win()
	orders = game.player_orders
	orders.refresh()
	_expect_button(orders.upgrade_offer_button, "Spend 8: place 1 bunk", SINGLE_TIP)
	_hold(orders, NEUTRAL)
	_assert_equal(orders._upgrade_offer_target(), null, "no target")
	_assert_equal(orders._upgrade_offer_nudge_kind(), -1, "no nudge")
	_expect_hidden(orders.upgrade_offer_button, "empty fallback")
	_dispose(game)


func _test_idle_stages(mode: String) -> void:
	var game := _pre_win()
	var orders := game.player_orders
	var button := orders.idle_start_button
	game.day_cycle.elapsed_seconds = 30.0
	orders.refresh()
	_expect_button(button, "Dig + 2 Beds, Gen, Kitchen, Tray", OPENING_TIP)
	if mode == "Queue 2 bunks":
		await _hover_offer(button, 174)
	var before := game.buildings.size()
	await _layout()
	await _click(game, button)
	_assert_equal(game.idle_start_stage, 1, "opening accepted")
	_assert_equal(game.map_grid.dig_marks.size(), 25, "opening digs")
	_assert_equal(game.buildings.size(), before + 5, "opening fixtures")
	for piece: Array in VaultGame.IDLE_START_PIECES:
		var building := game.get_building_at(piece[1])
		_assert_true(building != null and building.kind == piece[0] and not building.complete, "opening blueprint at %s" % piece[1])
	_expect_button(button, AIR_CAPTION, AIR_TIP)
	if mode == "Queue 2 bunks":
		await _hover_offer(button, 174)
	await _layout()
	await _click(game, button)
	var air := game.get_building_at(Vector2i(24, 12))
	_assert_true(air != null and air.kind == AR and not air.complete, "recommended Air blueprint")
	_assert_equal(game.idle_start_stage, 2, "Air accepted")
	_expect_hidden(button, "before seal")
	_seal_for_spend(game)
	orders.refresh()
	_expect_button(button, "Queue 2 bunks", RECLAIM_TIP)
	if mode == "blocked":
		for cell: Vector2i in VaultGame.IDLE_START_BUNK_CELLS.slice(1):
			if game.get_building_at(cell) == null and game.map_grid.is_walkable(cell):
				_assert_true(game.place_blueprint(CHARGE, cell), "block bunk cell")
		orders.refresh()
		_expect_button(button, "Queue 2 bunks", RECLAIM_TIP)
	else:
		if mode == "Begin reclamation · 2 bunks":
			game.food_system.salvage = 0
			orders.refresh()
		_expect_button(button, mode, RECLAIM_TIP)
		await _hover_offer(button, 174 if mode == "Queue 2 bunks" else 200)
	var balance := game.food_system.salvage
	_assert_false(game.reclaim_active, "reclamation has not begun")
	await _layout()
	await _click(game, button)
	if mode == "blocked":
		_assert_false(game.reclaim_active, "no room, no reclamation")
		_assert_equal(game.food_system.salvage, balance, "no grant")
		_assert_equal(_count_kind(game, BED), 2, "no partial placement")
		_assert_equal(game.idle_start_stage, 2, "still pending")
		_assert_true(game.status_message.begins_with("No room for 2 bunks"), "blocked click handled")
		_expect_button(button, "Queue 2 bunks", RECLAIM_TIP)
	else:
		_assert_true(game.reclaim_active, "started reclamation")
		_assert_equal(game.food_system.salvage, balance + 18, "immediate salvage grant")
		_assert_equal(game.idle_start_stage, 3, "bunks accepted")
		_assert_equal(_count_kind(game, BED), 4, "two additional bunks")
		for cell: Vector2i in [Vector2i(28, 12), Vector2i(25, 12)]:
			var bunk := game.get_building_at(cell)
			_assert_true(bunk != null and bunk.kind == BED and not bunk.complete, "queued bunk at %s" % cell)
		_expect_hidden(button, "after reclamation")
	_assert_equal(orders.idle_start_button, button, "same Idle Start button")
	_dispose(game)


func _test_vault_changes() -> void:
	var game := _stocked_wing([CHARGE, AR, TRAY, CHARGE, STATION, BED, BED, BED, BED])
	var orders := game.player_orders
	var spend := orders.upgrade_offer_button
	var idle := orders.idle_start_button
	_expect_button(spend, GROW_FIT, FIT_TIP)
	_assert_true(game.save_game(), "save Mk II wing")
	game.new_wing()
	game.begin_shift()
	orders.refresh()
	_expect_button(spend, "Spend 8: place 1 bunk", SINGLE_TIP)
	_expect_hidden(idle, "New Wing before opening")
	_assert_true(game.save_game(true, game.checkpoint_path), "save bunk offer")
	_assert_true(game.load_game(), "LOAD Mk II from bunk offer")
	orders.refresh()
	_expect_button(spend, GROW_FIT, FIT_TIP)
	_assert_true(game.load_game(game.checkpoint_path), "LOAD bunk offer from Mk II")
	orders.refresh()
	_expect_button(spend, "Spend 8: place 1 bunk", SINGLE_TIP)
	# Only an untouched fresh wing qualifies for the opening. Save its Air step.
	game.new_wing()
	game.begin_shift()
	game.day_cycle.elapsed_seconds = 30.0
	orders.refresh()
	_expect_button(idle, "Dig + 2 Beds, Gen, Kitchen, Tray", OPENING_TIP)
	await _layout()
	await _click(game, idle)
	_expect_button(idle, AIR_CAPTION, AIR_TIP)
	_assert_true(game.save_game(true, game.checkpoint_path), "save pending Air in private checkpoint")
	for path: String in [game.save_path, game.checkpoint_path, game.save_path]:
		_assert_true(game.load_game(path), "LOAD " + path)
		orders.refresh()
		await _layout()
		_assert_equal(game.player_orders, orders, "same UI")
		_assert_equal(orders.upgrade_offer_button, spend, "same Spend")
		_assert_equal(orders.idle_start_button, idle, "same Idle Start")
		if path == game.save_path:
			_expect_button(spend, GROW_FIT, FIT_TIP)
			_expect_hidden(idle, "LOAD Mk II wing")
		else:
			_expect_button(idle, AIR_CAPTION, AIR_TIP)
			_expect_hidden(spend, "LOAD pending Air")
	_dispose(game)
