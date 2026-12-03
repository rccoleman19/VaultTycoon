extends "res://tests/test_runner.gd"

# Post-seal pacing (QA-d #2/#3/#4): life support is supplied first after the seal; a player-started
# reclamation income funds a choice every 25 s.


func _run() -> void:
	_run_case("after the seal, life-support blueprints are supplied before others", _test_life_support_rule)
	_run_case("a second Grow Tray cannot take the Air Recycler's salvage", _test_life_support_sim)
	_run_case("reclamation is a post-seal choice the player starts once", _test_reclaim_gate)
	_run_case("reclamation pays +18 every 25 s, 8 times, then stops", _test_reclaim_schedule)
	_run_case("the reclamation save key is additive, versioned and validated", _test_reclaim_save)
	_run_case("a v1 (30 s x 6) reclamation save maps onto the 25 s x 8 schedule", _test_reclaim_save_v1)
	_run_case("with reclamation started, cooking and meal haul lead until Stock 16 is met", _test_meal_priority)
	_run_case("the Mk II offer covers every unlocked fit and an unpowered tray", _test_offer_order)
	_run_case("idle post-seal salvage is pointed at the next useful build", _test_salvage_nudge)
	_run_case("every new post-seal button text fits the right panel", _test_texts_fit)
	_run_case("while stocking 16 meals, a cook turns 2 raw into 2 meals", _test_cook_batch)
	_run_case("the build nudge waits while two blueprints still need salvage", _test_nudge_cap)
	_finish()


func _finish() -> void:
	print("")
	if _failure_count == 0:
		print("POST-SEAL TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("POST-SEAL TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


# A save-valid seal (same as test_wing_orders): day 2, hatch patched.
func _seal(game: VaultGame) -> void:
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()


func _blueprint(game: VaultGame, kind: int, cell: Vector2i) -> VaultBuilding:
	_assert_true(game.place_blueprint(kind, cell), "%s blueprint placed at %s" % [VaultBuilding.KIND_NAMES[kind], cell])
	for building: VaultBuilding in game.buildings:
		if building.cell == cell and building.kind == kind:
			return building
	return null


func _test_life_support_rule() -> void:
	var game := _spawn_game()
	game.begin_shift()
	var air := _blueprint(game, VaultBuilding.Kind.AIR_RECYCLER, Vector2i(24, 12))
	var tray := _blueprint(game, VaultBuilding.Kind.GROW_TRAY, Vector2i(23, 12))
	var charge := _blueprint(game, VaultBuilding.Kind.GENERATOR, Vector2i(21, 12))
	_assert_false(game.job_system._life_support_waiting(tray), "pre-seal: the tray never waits")
	_seal(game)
	_assert_true(game.job_system._life_support_waiting(tray), "sealed: the tray waits for life support")
	_assert_false(game.job_system._life_support_waiting(air), "the Air Recycler never waits")
	_assert_false(game.job_system._life_support_waiting(charge), "a Charge Node never waits")
	air.delivered = air.get_cost()
	_assert_true(game.job_system._life_support_waiting(tray), "an unsupplied Charge Node still holds the tray")
	charge.delivered = charge.get_cost()
	_assert_false(game.job_system._life_support_waiting(tray), "all life support supplied: the tray may take salvage")
	_dispose(game)


func _test_life_support_sim() -> void:
	var game := _spawn_game()
	game.begin_shift()
	_seal(game)
	var tray := _blueprint(game, VaultBuilding.Kind.GROW_TRAY, Vector2i(23, 12))
	var air := _blueprint(game, VaultBuilding.Kind.AIR_RECYCLER, Vector2i(24, 12))
	game.food_system.salvage = 14
	game.step_simulation(40.0)
	_assert_equal(air.delivered, 14, "the Air Recycler gets all 14 salvage")
	_assert_equal(tray.delivered, 0, "the earlier-placed tray gets none")
	_dispose(game)


func _test_reclaim_gate() -> void:
	var game := _spawn_game()
	game.begin_shift()
	var salvage := game.food_system.salvage
	_assert_false(game.can_start_reclamation(), "locked before the seal")
	_assert_false(game.start_reclamation(), "start refused before the seal")
	_assert_equal(game.food_system.salvage, salvage, "no salvage before the seal")
	game.step_simulation(5.0)
	_assert_false(game.reclaim_active, "never starts by itself")
	_assert_false(game.create_snapshot().has(VaultGame.RECLAIM_KEY), "no save key until started")
	_seal(game)
	_assert_true(game.can_start_reclamation(), "offered after the seal")
	game.player_orders.refresh()
	_assert_equal(game.player_orders.reclaim_button.text, "Reclamation available · +18 salvage", "button names availability and the payout")
	_assert_false(game.player_orders.reclaim_button.disabled, "button live")
	game.food_system.salvage = 0
	game.player_orders.reclaim_button.pressed.emit()
	_assert_true(game.reclaim_active, "the button starts it")
	_assert_equal(game.food_system.salvage, 18, "+18 at once")
	_assert_false(game.start_reclamation(), "only once")
	_assert_equal(game.food_system.salvage, 18, "no second start payout")
	game.player_orders.refresh()
	_assert_true(game.player_orders.reclaim_button.disabled, "button becomes a readout")
	_assert_equal(game.player_orders.reclaim_button.text, "Reclamation · +18 in 25 s · 8 left", "readout counts down")
	game.ended = true
	_assert_false(game.can_start_reclamation(), "an ended wing cannot start it")
	_dispose(game)


func _test_reclaim_schedule() -> void:
	var game := _spawn_game()
	game.begin_shift()
	_seal(game)
	game.food_system.salvage = 0
	game.start_reclamation()
	game.food_system.salvage = 0
	game._advance_reclamation(24.9)
	_assert_equal(game.food_system.salvage, 0, "nothing before 25 s")
	game._advance_reclamation(0.1)
	_assert_equal(game.food_system.salvage, 18, "+18 at 25 s")
	game._advance_reclamation(80.0)
	_assert_equal(game.food_system.salvage, 72, "+18 at 50, 75 and 100 s")
	game._advance_reclamation(1000.0)
	_assert_equal(game.food_system.salvage, 144, "stops after 8 deliveries (144)")
	_assert_equal(game.reclaim_paid, 8, "8 paid")
	game.player_orders.refresh()
	_assert_equal(game.player_orders.reclaim_button.text, "Reclamation complete", "complete readout")
	_dispose(game)
	game = _spawn_game()
	game.begin_shift()
	_seal(game)
	game.start_reclamation()
	var before := game.food_system.salvage
	game.ended = true
	game._advance_reclamation(60.0)
	_assert_equal(game.food_system.salvage, before, "an ended wing earns nothing")
	game.ended = false
	game.new_game(false)
	_assert_false(game.reclaim_active, "a new wing resets it")
	_assert_equal(game.reclaim_paid, 0, "paid reset")
	_dispose(game)


func _test_reclaim_save() -> void:
	var game := _spawn_game()
	game.begin_shift()
	_seal(game)
	game.start_reclamation()
	game._advance_reclamation(45.0)
	var snapshot := game.create_snapshot()
	_assert_true(snapshot.has(VaultGame.RECLAIM_KEY), "the key is written once started")
	_assert_equal(snapshot.get(VaultGame.RECLAIM_KEY), {"version": 2, "elapsed": 45.0, "paid": 1}, "additive versioned key (v2 = 25 s x 8)")
	_assert_equal(snapshot.keys().back(), VaultGame.RECLAIM_KEY, "appended after every existing key")
	var json := snapshot.duplicate(true)
	var other := game
	other.new_game(false)
	_assert_false(other.reclaim_active, "a new wing starts inactive")
	_assert_true(other.apply_snapshot(json), "round-trip loads")
	_assert_true(other.reclaim_active, "active restored")
	_assert_equal(other.reclaim_paid, 1, "paid restored")
	_assert_true(absf(other.reclaim_elapsed - 45.0) < 0.001, "elapsed restored")
	json.erase(VaultGame.RECLAIM_KEY)
	_assert_true(other.apply_snapshot(json), "a save without the key loads")
	_assert_false(other.reclaim_active, "and is inactive")
	for bad: Variant in [5, {"version": 3, "elapsed": 1.0, "paid": 0}, {"version": 0, "elapsed": 1.0, "paid": 0}, {"version": 1, "elapsed": 1.0, "paid": 7}, {"version": 2, "elapsed": 1.0, "paid": 9}, {"version": 2, "elapsed": -1.0, "paid": 0}, {"version": 1, "elapsed": -1.0, "paid": 0}, {"version": 1, "elapsed": 1.0, "paid": 9}, {"version": 1, "elapsed": "x", "paid": 0}, {"version": 1, "elapsed": 1.0, "paid": 1.5}]:
		var broken := json.duplicate(true)
		broken[VaultGame.RECLAIM_KEY] = bad
		_assert_false(other.apply_snapshot(broken), "rejects %s" % [bad])
	var unsealed: Dictionary = snapshot.duplicate(true)
	unsealed.breach.phase = BreachSystem.Phase.OPEN
	_assert_false(other.apply_snapshot(unsealed), "a save whose hatch is not sealed is already rejected (so the key never meets an unsealed wing)")
	_dispose(game)


# A sealed, reclaiming wing's snapshot with the reclamation key replaced by `reclaim`.
func _reclaim_snapshot(game: VaultGame, reclaim: Dictionary) -> Dictionary:
	var snapshot := game.create_snapshot().duplicate(true)
	snapshot[VaultGame.RECLAIM_KEY] = reclaim
	return snapshot


func _test_reclaim_save_v1() -> void:
	var game := _spawn_game()
	game.begin_shift()
	_seal(game)
	game.start_reclamation()
	# v1 complete (paid 6 of 6 at 180 s): complete under the new schedule, nothing more is paid.
	_assert_true(game.apply_snapshot(_reclaim_snapshot(game, {"version": 1, "elapsed": 180.0, "paid": 6})), "a complete v1 save loads")
	_assert_true(game.reclaim_active, "v1 complete: still active")
	_assert_equal(game.reclaim_paid, VaultGame.RECLAIM_DELIVERIES, "v1 complete: paid maps to 8")
	_assert_true(game.reclaim_elapsed >= 200.0 - 0.001, "v1 complete: elapsed at least 8 x 25 s")
	_assert_equal(game.reclaim_seconds_to_next(), -1.0, "v1 complete: no next delivery")
	game.food_system.salvage = 0
	for i in 600:
		game._advance_reclamation(0.1)
	_assert_equal(game.food_system.salvage, 0, "v1 complete: no payout across 60 s of ticks")
	game.player_orders.refresh()
	_assert_equal(game.player_orders.reclaim_button.text, "Reclamation complete", "v1 complete: complete readout")
	_assert_equal(game.create_snapshot().get(VaultGame.RECLAIM_KEY), {"version": 2, "elapsed": 200.0, "paid": 8}, "v1 complete re-saves as v2 complete")
	# v1 in progress (2 paid, 15 s into the 3rd 30 s interval): keep paid, rebase onto the 25 s grid.
	_assert_true(game.apply_snapshot(_reclaim_snapshot(game, {"version": 1, "elapsed": 75.0, "paid": 2})), "a mid v1 save loads")
	_assert_equal(game.reclaim_paid, 2, "v1 mid: paid kept")
	_assert_true(absf(game.reclaim_elapsed - 62.5) < 0.001, "v1 mid: 50 + 15 x 25/30 = 62.5 s")
	_assert_true(absf(game.reclaim_seconds_to_next() - 12.5) < 0.001, "v1 mid: next in 12.5 s")
	_assert_equal(game.create_snapshot().get(VaultGame.RECLAIM_KEY), {"version": 2, "elapsed": 62.5, "paid": 2}, "v1 mid re-saves as v2")
	game.food_system.salvage = 0
	game._advance_reclamation(12.4)
	_assert_equal(game.food_system.salvage, 0, "v1 mid: nothing before the rebased 75 s")
	game._advance_reclamation(0.1)
	_assert_equal(game.food_system.salvage, 18, "v1 mid: +18 at 75 s")
	game._advance_reclamation(1000.0)
	_assert_equal(game.reclaim_paid, 8, "v1 mid: continues to 8 deliveries")
	_assert_equal(game.food_system.salvage, 108, "v1 mid: 6 more deliveries after load (108)")
	# v2 loads unchanged (no rebase), mid and complete.
	_assert_true(game.apply_snapshot(_reclaim_snapshot(game, {"version": 2, "elapsed": 62.5, "paid": 2})), "a mid v2 save loads")
	_assert_equal(game.reclaim_paid, 2, "v2 mid: paid unchanged")
	_assert_true(absf(game.reclaim_elapsed - 62.5) < 0.001, "v2 mid: elapsed unchanged")
	_assert_true(game.apply_snapshot(_reclaim_snapshot(game, {"version": 2, "elapsed": 200.0, "paid": 8})), "a complete v2 save loads")
	_assert_equal(game.reclaim_seconds_to_next(), -1.0, "v2 complete: no next delivery")
	# Validator: v1 allows paid 0..6, v2 allows 0..8.
	_assert_true(game.apply_snapshot(_reclaim_snapshot(game, {"version": 1, "elapsed": 0.0, "paid": 0})), "v1 paid 0 accepted")
	_assert_true(absf(game.reclaim_elapsed) < 0.001, "v1 at 0 s stays at 0 s")
	_assert_false(game.apply_snapshot(_reclaim_snapshot(game, {"version": 1, "elapsed": 200.0, "paid": 7})), "v1 paid 7 rejected")
	_assert_false(game.apply_snapshot(_reclaim_snapshot(game, {"version": 3, "elapsed": 1.0, "paid": 0})), "version 3 rejected")
	_dispose(game)


func _test_meal_priority() -> void:
	var game := _spawn_game()
	game.begin_shift()
	var jobs := game.job_system
	var cook := JobSystem.JobType.COOK
	var haul := JobSystem.JobType.HAUL_MEAL
	var build := JobSystem.JobType.SUPPLY_BUILD
	game.food_system.meals = 10
	_assert_equal(jobs._job_priority(cook), 20, "pre-seal cook: 20")
	_assert_equal(jobs._job_priority(haul), 45, "pre-seal 10 meals: batching rule (45)")
	_seal(game)
	_assert_equal(jobs._job_priority(cook), 20, "sealed without reclamation: unchanged")
	_assert_equal(jobs._job_priority(haul), 45, "sealed without reclamation: unchanged")
	game.start_reclamation()
	_assert_equal(jobs._job_priority(cook), 8, "reclamation, 10 < 16 meals: cook 8")
	_assert_equal(jobs._job_priority(haul), 9, "and meal haul 9")
	_assert_true(jobs._job_priority(cook) < jobs._job_priority(build), "ahead of blueprint supply")
	game.food_system.meals = 15
	_assert_equal(jobs._job_priority(cook), 8, "15 meals: still 8")
	game.food_system.meals = 16
	_assert_equal(jobs._job_priority(cook), 20, "16 meals: cook back to 20")
	_assert_equal(jobs._job_priority(haul), 45, "16 meals: haul back to 45")
	game.food_system.meals = 10
	var air := _blueprint(game, VaultBuilding.Kind.AIR_RECYCLER, Vector2i(24, 12))
	_assert_equal(jobs._job_priority(cook), 20, "an unfinished Air Recycler keeps building first")
	air.delivered = air.get_cost()
	_assert_equal(jobs._job_priority(cook), 20, "supplied but not built still counts")
	air.complete = true
	_assert_equal(jobs._job_priority(cook), 8, "once built, cooking leads again")
	var charge := _blueprint(game, VaultBuilding.Kind.GENERATOR, Vector2i(21, 12))
	_assert_equal(jobs._job_priority(cook), 8, "an unfinished Charge Node does not pause cooking")
	charge.complete = true
	game.wing_orders_claimed.append(VaultGame.ORDER_STOCK_MEALS)
	_assert_equal(jobs._job_priority(cook), 20, "order claimed: back to 20")
	game.food_system.meals = 4
	_assert_equal(jobs._job_priority(haul), 18, "the low-meal haul rule still applies")
	_dispose(game)


func _offer(game: VaultGame) -> String:
	game.player_orders.refresh()
	return game.player_orders.upgrade_offer_button.text if game.player_orders.upgrade_offer_button.visible else "<hidden>"


func _offer_game() -> VaultGame:
	var game := _spawn_game()
	game.begin_shift()
	# Opening bunks satisfied so idle salvage nudges Rec/Nutrient/Mk II, not bunks.
	_add_completed_building(game, VaultBuilding.Kind.BED, Vector2i(18, 12))
	_add_completed_building(game, VaultBuilding.Kind.BED, Vector2i(19, 12))
	_add_completed_building(game, VaultBuilding.Kind.GROW_TRAY, Vector2i(22, 12))
	_add_completed_building(game, VaultBuilding.Kind.GENERATOR, Vector2i(24, 12))
	_add_completed_building(game, VaultBuilding.Kind.AIR_RECYCLER, Vector2i(26, 12))
	game.power_grid.recalculate(game.buildings)
	game.food_system.salvage = 0
	return game


func _of_kind(game: VaultGame, kind: int, index := 0) -> VaultBuilding:
	var found := []
	for building: VaultBuilding in game.buildings:
		if building.kind == kind and not building.is_emergency_core:
			found.append(building)
	return found[index]


func _test_offer_order() -> void:
	var game := _offer_game()
	_assert_equal(_offer(game), "<hidden>", "hidden before the seal")
	_seal(game)
	_assert_equal(_offer(game), "Grow Tray Mk II · 18 salvage", "Grow first, shown even when unaffordable")
	_of_kind(game, VaultBuilding.Kind.GROW_TRAY).upgrade_tier = 2
	game._check_wing_orders()
	_assert_equal(_offer(game), "Charge Mk II · 18 · +3 power", "then the unlocked Charge fit")
	game.player_orders._on_upgrade_offer_pressed()
	_assert_equal(game.selected_building_id, _of_kind(game, VaultBuilding.Kind.GENERATOR).building_id, "the offer selects the Charge Node")
	var tray2 := _add_completed_building(game, VaultBuilding.Kind.GROW_TRAY, Vector2i(23, 13))
	_add_completed_building(game, VaultBuilding.Kind.KITCHEN, Vector2i(20, 12))
	game.power_grid.recalculate(game.buildings)
	_assert_false(tray2.powered, "the second tray is unpowered at 9/9")
	_assert_equal(_offer(game), "Tray unpowered · Charge Mk II 18", "an unpowered tray puts Charge first and says why")
	_of_kind(game, VaultBuilding.Kind.GENERATOR).upgrade_tier = 2
	game.power_grid.recalculate(game.buildings)
	_assert_true(tray2.powered, "Charge Mk II powers it")
	_assert_equal(_offer(game), "Grow Tray Mk II · 18 salvage", "then the second tray's Grow fit")
	tray2.upgrade_tier = 2
	game.food_system.salvage = 0
	_assert_equal(_offer(game), "<hidden>", "Air locked, nothing to fit, no idle salvage")
	game.wing_orders_claimed.append(VaultGame.ORDER_STOCK_MEALS)
	_assert_equal(_offer(game), "Air Mk II · 18 salvage · -1 power", "Stock 16 unlocks the Air fit offer")
	_of_kind(game, VaultBuilding.Kind.AIR_RECYCLER).upgrade_tier = 2
	_assert_equal(_offer(game), "<hidden>", "all fitted")
	game.ended = true
	_assert_equal(_offer(game), "<hidden>", "hidden once ended")
	_dispose(game)


func _test_salvage_nudge() -> void:
	var game := _offer_game()
	_seal(game)
	game.food_system.meals = 15
	_of_kind(game, VaultBuilding.Kind.GROW_TRAY).upgrade_tier = 2
	_of_kind(game, VaultBuilding.Kind.GENERATOR).upgrade_tier = 2
	game._check_wing_orders()
	game.power_grid.recalculate(game.buildings)
	game.food_system.raw_food = 0
	game.food_system.salvage = 7
	_assert_equal(_offer(game), "<hidden>", "7 salvage: nothing useful is affordable")
	game.food_system.salvage = 28
	_assert_equal(_offer(game), "Spend 8: build Rec Console", "no Rec Console yet: the nudge names one")
	_assert_false(bool(game.player_orders._displayed_next_step.get("urgent", false)), "Next is not urgent at the Rec nudge")
	_assert_true(_press_spend_queues(game, VaultBuilding.Kind.RECREATION_CONSOLE), "and queues it")
	game.food_system.raw_food = 6
	_assert_equal(_offer(game), "Spend 10: build Nutrient Station", "a raw pile of 6 asks for a second Nutrient Station first")
	_assert_true(_press_spend_queues(game, VaultBuilding.Kind.KITCHEN), "and queues it")
	game.food_system.raw_food = 0
	_add_completed_building(game, VaultBuilding.Kind.RECREATION_CONSOLE, Vector2i(20, 12))
	game.power_grid.recalculate(game.buildings)
	_assert_equal(_offer(game), "Spend 12: build Grow Tray", "then a second Grow Tray")
	_assert_false(bool(game.player_orders._displayed_next_step.get("urgent", false)), "Next is not urgent at the Grow nudge")
	_add_completed_building(game, VaultBuilding.Kind.KITCHEN, Vector2i(20, 13))
	_add_completed_building(game, VaultBuilding.Kind.LAMP, Vector2i(21, 13))
	_add_completed_building(game, VaultBuilding.Kind.LAMP, Vector2i(21, 14))
	game.power_grid.recalculate(game.buildings)
	_assert_equal(game.player_orders._planned_power_spare(), 0, "12 supply, 12 planned demand")
	_assert_equal(_offer(game), "Spend 18: build Charge Node", "no room for a tray's 3 power: a Charge Node first")
	_assert_true(_press_spend_queues(game, VaultBuilding.Kind.GENERATOR), "and queues it")
	_assert_true(game.place_blueprint(VaultBuilding.Kind.GENERATOR, Vector2i(25, 13)), "a planned Charge Node")
	# The planned Charge owes 18; Spend only offers what free stock covers (Codex #148 issuecomment-7019217243).
	game.food_system.salvage = 30
	_assert_equal(_offer(game), "Spend 12: build Grow Tray", "a planned Charge Node counts: the tray again")
	_assert_true(game.place_blueprint(VaultBuilding.Kind.GROW_TRAY, Vector2i(23, 13)), "a planned second tray")
	_assert_equal(_offer(game), "<hidden>", "two trays, a Rec Console, no pile: nothing to nudge")
	_dispose(game)
	game = _offer_game()
	_seal(game)
	game.food_system.salvage = 17
	game.food_system.raw_food = 0
	_assert_equal(_offer(game), "Grow Tray Mk II · 18 salvage", "a Mk II fit on offer comes before any build nudge")
	game.player_orders._on_upgrade_offer_pressed()
	_assert_equal(game.selected_building_id, _of_kind(game, VaultBuilding.Kind.GROW_TRAY).building_id, "and selects the tray")
	_dispose(game)
	game = _offer_game()
	game.food_system.salvage = 40
	_assert_equal(game.player_orders.salvage_nudge_kind(), -1, "no nudge before the seal")
	_dispose(game)

# Tests run without frames: derive the width like test_wing_orders (panel width minus padding).
func _room(orders: PlayerOrders, button: Button, text: String) -> float:
	var width := VaultGame.RIGHT_PANEL_WIDTH
	var node: Node = orders.wing_orders_box.get_parent()
	while node is Control:
		if node is PanelContainer:
			width -= (node as PanelContainer).get_theme_stylebox("panel").get_minimum_size().x
			break
		if node is MarginContainer:
			width -= (node as Control).get_theme_constant("margin_left") + (node as Control).get_theme_constant("margin_right")
		node = node.get_parent()
	var font := button.get_theme_font("font")
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
	return width - button.get_theme_stylebox("normal").get_minimum_size().x - text_width


func _test_texts_fit() -> void:
	var game := _spawn_game()
	var orders := game.player_orders
	for text: String in ["Tray unpowered · Charge Mk II 18", "Charge Mk II · 18 · +3 power", "Air Mk II · 18 salvage · -1 power", "Grow Tray Mk II · 18 salvage", "Spend 999: build Nutrient Station", "Spend 999: build Rec Console", "Spend 999: build Charge Node"]:
		var room := _room(orders, orders.upgrade_offer_button, text)
		_assert_true(room >= 12.0, "offer '%s' fits with %.0f px to spare" % [text, room])
	for text: String in ["Begin reclamation · +18 salvage", "Reclamation · +18 in 25 s · 8 left", "Reclamation complete"]:
		var room := _room(orders, orders.reclaim_button, text)
		_assert_true(room >= 12.0, "reclaim '%s' fits with %.0f px to spare" % [text, room])
	_dispose(game)


func _test_cook_batch() -> void:
	var game := _spawn_game()
	game.begin_shift()
	var jobs := game.job_system
	_assert_true(jobs.has_method("finish_cook"), "finish_cook exists")
	if not jobs.has_method("finish_cook"):
		_dispose(game)
		return
	var kitchen := _add_completed_building(game, VaultBuilding.Kind.KITCHEN, Vector2i(20, 12))
	game.food_system.meals = 10
	game.food_system.raw_food = 5
	_assert_equal(jobs.finish_cook(kitchen), 1, "pre-seal: 1 meal per cook")
	_assert_equal(game.food_system.raw_food, 4, "pre-seal: 1 raw used")
	_seal(game)
	_assert_equal(jobs.finish_cook(kitchen), 1, "sealed, reclamation not started: 1")
	game.start_reclamation()
	_assert_equal(jobs.finish_cook(kitchen), 2, "stocking: a batch of 2")
	_assert_equal(game.food_system.raw_food, 1, "2 raw used: same raw per meal")
	_assert_equal(jobs.finish_cook(kitchen), 1, "1 raw left: a batch of 1")
	_assert_equal(jobs.finish_cook(kitchen), 0, "no raw: nothing")
	game.food_system.raw_food = 4
	game.food_system.meals = 16
	_assert_equal(jobs.finish_cook(kitchen), 1, "16 meals stored: back to 1")
	game.food_system.meals = 10
	var air := _blueprint(game, VaultBuilding.Kind.AIR_RECYCLER, Vector2i(24, 12))
	_assert_equal(jobs.finish_cook(kitchen), 1, "an unfinished Air Recycler: 1")
	air.complete = true
	_assert_equal(jobs.finish_cook(kitchen), 2, "Air Recycler built: 2 again")
	var queued := 0
	for job: Dictionary in jobs.jobs:
		if int(job.type) == JobSystem.JobType.HAUL_MEAL and not bool(job.get("done", false)):
			queued += int(job.get("amount", 0))
	_assert_equal(queued, 1 + 1 + 2 + 1 + 1 + 2, "every cooked meal is queued for haul")
	game.food_system.raw_food = 4
	game.wing_orders_claimed.append(VaultGame.ORDER_STOCK_MEALS)
	_assert_equal(jobs.finish_cook(kitchen), 1, "order claimed: 1")
	_dispose(game)


func _test_nudge_cap() -> void:
	var game := _offer_game()
	_seal(game)
	_of_kind(game, VaultBuilding.Kind.GROW_TRAY).upgrade_tier = 2
	_of_kind(game, VaultBuilding.Kind.GENERATOR).upgrade_tier = 2
	game._check_wing_orders()
	game.power_grid.recalculate(game.buildings)
	game.food_system.raw_food = 6
	game.food_system.salvage = 40
	_assert_equal(_offer(game), "Spend 10: build Nutrient Station", "nothing pending: a raw pile nudges a Nutrient Station")
	var rec := _blueprint(game, VaultBuilding.Kind.RECREATION_CONSOLE, Vector2i(20, 12))
	_assert_equal(_offer(game), "Spend 10: build Nutrient Station", "one blueprint waiting for salvage: still nudges")
	var lamp := _blueprint(game, VaultBuilding.Kind.LAMP, Vector2i(23, 13))
	_assert_equal(game.player_orders.salvage_nudge_kind(), -1, "two waiting for salvage: the nudge waits")
	_assert_equal(_offer(game), "<hidden>", "and the offer hides")
	lamp.delivered = lamp.get_cost()
	_assert_false(lamp.needs_supply(), "the Lamp is fully supplied (only assembly left)")
	_assert_equal(_offer(game), "Spend 10: build Nutrient Station", "supplied blueprints stop counting: the nudge returns")
	rec.delivered = rec.get_cost()
	_add_completed_building(game, VaultBuilding.Kind.KITCHEN, Vector2i(20, 13))
	game.power_grid.recalculate(game.buildings)
	_assert_true(game.place_blueprint(VaultBuilding.Kind.LAMP, Vector2i(21, 13)), "a planned Lamp")
	_assert_equal(game.player_orders._planned_power_spare(), 0, "12 supply, 12 planned demand")
	_assert_equal(game.player_orders.salvage_nudge_kind(), VaultBuilding.Kind.GENERATOR, "one unfunded: no room for a tray, a Charge Node")
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, Vector2i(21, 14)), "a planned Bunk (no power)")
	_assert_equal(game.player_orders.salvage_nudge_kind(), -1, "a Charge Node nudge also waits on two unfunded blueprints")
	_dispose(game)
