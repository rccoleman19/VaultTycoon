extends "res://tests/reclaimer_base.gd"

# Reclaimer (post-win salvage fixture): gate, cap, cost, timed production, pauses, Mk II, refund
# and the keep-running Next fallback with everything that must outrank it.


func _run() -> void:
	_run_case("before the win there is no placement, no button and no Reclaimer Next", _test_gate)
	_run_case("at most four Reclaimers, blueprints included", _test_cap)
	_run_case("a Reclaimer costs 20 salvage through the normal blueprint supply", _test_cost)
	_run_case("1 salvage per 8 s, 1 per 5 s at Mk II, exactly over a timed step", _test_production)
	_run_case("no production while unpowered, shed or disabled; progress is kept and resumes", _test_pauses)
	_run_case("Mk II costs 24 and needs no wing order", _test_mk2)
	_run_case("deconstruct refunds half of cost plus upgrade", _test_refund)
	_run_case("the calm fallback offers Reclaimers at 0, 1-3 and 4", _test_next_fallback)
	_run_case("emergency, comfort, Annex-room and milestone Nexts outrank the Reclaimer", _test_next_priority)
	_finish_suite("RECLAIMER")


func _test_gate() -> void:
	var game := _pre_win()
	var cell := _cell(game)
	game.food_system.salvage = 100
	_assert_false(game.reclaimer_placeable(), "a fresh wing cannot place Reclaimers")
	_assert_false(game.place_blueprint(RK, cell), "the player command refuses a Reclaimer before the win")
	_assert_false(game._place_blueprint(RK, cell), "the shared build path refuses it too")
	_assert_equal(game.get_reclaimer_count(), 0, "nothing was placed")
	game.set_tool("reclaim")
	_assert_equal(game.active_tool, "select", "the reclaim tool falls back to select before the win")
	game.player_orders.refresh()
	_assert_false(game.player_orders.reclaimer_build_button.visible, "no RECLAIM button before the win")
	_assert_false(game.player_orders.objective_label.text.contains("Reclaimer"), "no Reclaimer Next before the win")
	_assert_false(game.create_snapshot().has("reclaimers"), "no saved Reclaimer key")
	_dispose(game)
	var won := _won()
	_assert_true(won.ended and won.outcome == "win", "fixture: the win panel is up")
	_assert_false(won.place_blueprint(RK, _cell(won)), "the win panel alone does not open Reclaimers")
	_dispose(won)
	var running := _running()
	running.food_system.salvage = 100
	_assert_true(running.reclaimer_placeable(), "KEEP RUNNING opens Reclaimers")
	running.player_orders.refresh()
	_assert_true(running.player_orders.reclaimer_build_button.visible, "the RECLAIM button shows while keep_running")
	running.set_tool("reclaim")
	_assert_equal(running.active_tool, "reclaim", "the reclaim tool arms after the win")
	_assert_true(running.issue_order(_cell(running)), "a click places the Reclaimer blueprint")
	_assert_equal(running.get_reclaimer_count(), 1, "one Reclaimer blueprint")
	running._finish_loss()
	_assert_true(running.ended, "fixture: the kept vault ended")
	_assert_false(running.place_blueprint(RK, _cell(running)), "an ended vault places no Reclaimer")
	_dispose(running)


func _test_cap() -> void:
	var game := _running()
	game.food_system.salvage = 500
	for index in VaultBuilding.RECLAIMER_CAP:
		_assert_true(game.place_blueprint(RK, _cell(game)), "Reclaimer blueprint %d places" % (index + 1))
	_assert_equal(game.get_reclaimer_count(), 4, "four blueprints count toward the cap")
	_assert_false(game.place_blueprint(RK, _cell(game)), "a fifth blueprint is refused")
	_assert_true(game.status_message.contains("at most 4"), "the refusal names the cap: %s" % game.status_message)
	var first: VaultBuilding = null
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			first = building
			break
	first.delivered = first.get_cost()
	first.apply_build_work(100.0)
	_assert_true(first.complete, "fixture: one Reclaimer finished")
	_assert_false(game.place_blueprint(RK, _cell(game)), "finished plus blueprints still cap at four")
	_assert_true(game.deconstruct_building(first.building_id), "deconstruct frees a slot")
	_assert_true(game.place_blueprint(RK, _cell(game)), "the freed slot takes a new blueprint")
	_assert_false(game.place_blueprint(RK, _cell(game)), "and the cap holds again")
	_dispose(game)


func _test_cost() -> void:
	var game := _running()
	game.food_system.salvage = 100
	var spendable := game.food_plan_spendable()
	var cell := _cell(game)
	_assert_true(game.place_blueprint(RK, cell), "placed")
	var building := game.get_building_at(cell)
	_assert_equal(building.get_cost(), 20, "costs 20 salvage")
	_assert_equal(int(VaultBuilding.COSTS[RK]), 20, "cost table says 20")
	_assert_true(building.needs_supply(), "a fresh blueprint waits for salvage like any other")
	_assert_equal(game.food_plan_spendable(), spendable - 20, "the blueprint holds 20 salvage of spendable stock")
	_assert_approximately(building.construction_left, 8.0, 0.0001, "8 s build like the Grow Tray")
	_assert_equal(building.get_base_power_demand(), 3, "3 power")
	_assert_equal(building.add_delivery(30), 20, "accepts exactly 20 salvage")
	_assert_true(building.is_supplied(), "supplied")
	_dispose(game)


func _test_production() -> void:
	var game := _running()
	var building := _reclaimer(game)
	building.powered = true
	var start := game.food_system.salvage
	game.food_system.advance(7.5, [building] as Array[VaultBuilding])
	_assert_equal(game.food_system.salvage, start, "nothing before 8 s")
	game.food_system.advance(0.5, [building] as Array[VaultBuilding])
	_assert_equal(game.food_system.salvage, start + 1, "1 salvage at exactly 8 s")
	_assert_approximately(building.production_progress, 0.0, 0.0001, "the cycle restarts")
	game.food_system.advance(40.0, [building] as Array[VaultBuilding])
	_assert_equal(game.food_system.salvage, start + 6, "5 more over one 40 s vault day")
	building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	building.production_progress = 0.0
	_assert_approximately(building.get_reclaim_seconds(), 5.0, 0.0001, "Mk II cycles in 5 s")
	game.food_system.advance(4.5, [building] as Array[VaultBuilding])
	_assert_equal(game.food_system.salvage, start + 6, "Mk II: nothing before 5 s")
	game.food_system.advance(0.5, [building] as Array[VaultBuilding])
	_assert_equal(game.food_system.salvage, start + 7, "Mk II: 1 salvage at exactly 5 s")
	game.food_system.advance(40.0, [building] as Array[VaultBuilding])
	_assert_equal(game.food_system.salvage, start + 15, "Mk II: 8 per vault day")
	_dispose(game)
	# The live simulation: powered by a spare Charge Node, counted by the deposit signal.
	var live := _running()
	_add(live, VaultBuilding.Kind.GENERATOR)
	var machine := _reclaimer(live)
	_regrid(live)
	_assert_true(machine.powered, "fixture: the live Reclaimer is powered")
	var paid := _reclaim_count_signal(live)
	live.step_simulation(7.95)
	_assert_equal(paid[0], 0, "live: nothing before 8 s")
	live.step_simulation(0.1)
	_assert_equal(paid[0], 1, "live: 1 salvage on the 80th 0.1 s tick")
	machine.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	machine.production_progress = 0.0
	live.step_simulation(4.95)
	_assert_equal(paid[0], 1, "live Mk II: nothing on the 49th tick")
	live.step_simulation(0.1)
	_assert_equal(paid[0], 2, "live Mk II: 1 salvage on the 50th tick")
	_dispose(live)


func _test_pauses() -> void:
	var game := _running()
	_add(game, VaultBuilding.Kind.GENERATOR)
	var building := _reclaimer(game)
	_regrid(game)
	var paid := _reclaim_count_signal(game)
	building.production_progress = 3.0
	building.powered = false
	game.food_system.advance(16.0, [building] as Array[VaultBuilding])
	_assert_equal(paid[0], 0, "unpowered: no salvage")
	_assert_approximately(building.production_progress, 3.0, 0.0001, "unpowered: progress kept")
	_regrid(game)
	_assert_true(game.toggle_building_enabled(building.building_id), "the power switch works on a Reclaimer")
	_assert_false(building.powered, "disabled Reclaimer draws no power")
	game.step_simulation(16.0)
	_assert_equal(paid[0], 0, "disabled: no salvage")
	_assert_approximately(building.production_progress, 3.0, 0.0001, "disabled: progress kept")
	_assert_true(game.toggle_building_enabled(building.building_id), "re-enabled")
	game.step_simulation(5.05)
	_assert_equal(paid[0], 1, "resumes from the kept 3 s and pays at 8 s")
	# Shed: load the grid with Grow Trays until it browns out; the Reclaimer goes first.
	for index in 8:
		if game.power_grid.shed_count > 0:
			break
		_add(game, VaultBuilding.Kind.GROW_TRAY)
		_regrid(game)
	_assert_true(game.power_grid.is_building_shed(building.building_id), "fixture: brownout sheds the Reclaimer")
	var progress := building.production_progress
	game.step_simulation(16.0)
	_assert_true(game.power_grid.is_building_shed(building.building_id), "still shed")
	_assert_equal(paid[0], 1, "shed: no salvage")
	_assert_approximately(building.production_progress, progress, 0.0001, "shed: progress kept")
	_dispose(game)


func _air_ready(game: VaultGame) -> void:
	_add(game, VaultBuilding.Kind.GENERATOR)
	_add(game, VaultBuilding.Kind.AIR_RECYCLER)
	_regrid(game)


func _test_mk2() -> void:
	var game := _running()
	_air_ready(game)
	var building := _reclaimer(game)
	_regrid(game)
	game.food_system.salvage = 100
	game.wing_orders_claimed.clear()
	_assert_true(RK in VaultBuilding.UPGRADABLE_KINDS, "Reclaimer is upgradable")
	_assert_equal(building.get_upgrade_cost(), 24, "Mk II costs 24")
	_assert_true(game.is_upgrade_unlocked(RK), "Mk II is open without a wing order")
	_assert_true(game.can_upgrade_building(building.building_id), "FIT MK II is available with no claimed order")
	building.production_progress = 4.0
	_assert_true(game.upgrade_building(building.building_id), "fit succeeds")
	_assert_equal(game.food_system.salvage, 76, "paid 24")
	_assert_equal(building.upgrade_tier, VaultBuilding.UPGRADE_TIER_MAX, "tier 2")
	_assert_approximately(building.production_progress, 2.5, 0.0001, "the half-done cycle stays half done")
	_assert_equal(building.get_display_name(), "Reclaimer Mk II", "named Mk II")
	_assert_false(game.can_upgrade_building(building.building_id), "no Mk III")
	_dispose(game)


func _test_refund() -> void:
	var game := _running()
	var plain := _reclaimer(game)
	var fitted := _reclaimer(game)
	fitted.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	_assert_equal(plain.get_deconstruct_refund(), 10, "Mk I refunds 50% of 20")
	_assert_equal(fitted.get_deconstruct_refund(), 22, "Mk II refunds 50% of 20 + 24")
	var start := game.food_system.salvage
	_assert_true(game.deconstruct_building(plain.building_id), "deconstruct Mk I")
	_assert_equal(game.food_system.salvage, start + 10, "+10 salvage")
	_assert_true(game.deconstruct_building(fitted.building_id), "deconstruct Mk II")
	_assert_equal(game.food_system.salvage, start + 32, "+22 salvage")
	_dispose(game)


func _test_next_fallback() -> void:
	var game := _calm_fallback()
	var orders := game.player_orders
	game.food_system.salvage = 200
	var step := orders.keep_running_default_step()
	_assert_equal(step.text, "Next: YOU place a Reclaimer · THEY earn salvage", "0 built: place a Reclaimer")
	_assert_equal(step.tool, "reclaim", "0 built: the reclaim tool")
	_assert_equal(_next(game), "Next: YOU place a Reclaimer · THEY earn salvage", "the live Next label shows it")
	for count in [1, 2, 3]:
		_assert_true(game.place_blueprint(RK, _cell(game)), "fixture: blueprint %d" % count)
		step = orders.keep_running_default_step()
		_assert_equal(step.text, "Next: YOU place Reclaimer %d/4 · THEY earn more salvage" % (count + 1), "%d built with salvage: the next slot" % count)
		_assert_equal(step.tool, "reclaim", "%d built: the reclaim tool" % count)
		_assert_false(step.text.contains("stable vault"), "no stable-vault claim with slots left")
	game.food_system.salvage = game.queued_build_commitment() + 19
	step = orders.keep_running_default_step()
	_assert_equal(step.text, "Next: YOU keep the vault running · THEY earn salvage", "3 built without 20 free salvage: keep running")
	_assert_false(step.text.contains("stable vault"), "still no stable-vault claim")
	game.food_system.salvage = 500
	_assert_true(game.place_blueprint(RK, _cell(game)), "fixture: blueprint 4")
	step = orders.keep_running_default_step()
	_assert_equal(step.text, "Next: YOU begin the Deep Wing · THEY fund it", "4 built: the Deep Wing begin line (Deep Wing spec, Next b)")
	_assert_equal(step.tool, "select", "4 built: no build tool")
	_dispose(game)


func _test_next_priority() -> void:
	# Food emergency.
	var game := _calm_fallback()
	game.food_system.meals = 0
	game.food_system.raw_food = 0
	game.residents[0].needs.food = 19.0
	var text := _next(game)
	_assert_false(text.contains("Reclaimer"), "a starving crew outranks the Reclaimer: %s" % text)
	_dispose(game)
	# Comfort.
	game = _running()
	game.annex_done = true
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	_assert_true(game.comfort_pending(), "fixture: comforts missing")
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.COMFORT_TEXT.next, "comfort outranks the Reclaimer")
	_dispose(game)
	# Annex room: quotas met, no resident, floor taken by zones.
	game = _running()
	_add_comforts(game)
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	for cell: Vector2i in game._annex_free_cells(400):
		game.map_grid.paint_stockpile(cell)
	_assert_true(game.annex_waiting_for_room() and game.annex_room_short() > 0, "fixture: the Annex waits for room")
	_assert_true(str(game.player_orders.keep_running_default_step().text).begins_with("Next: YOU free"), "Annex room outranks the Reclaimer")
	_dispose(game)
	# Milestone ladder with a live next_text.
	game = _running()
	game.annex_meals = VaultGame.ANNEX_MEALS - 1
	game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1
	game.food_system.meals = 20
	game.food_system.salvage = 20
	for tick in 60:
		game._advance_annex(0.1)
	_assert_true(game.annex_done and game.annex_resident() != null, "fixture: Eko moved in")
	for kind: int in [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.AIR_RECYCLER, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	_add_comforts(game)
	_calm(game)
	_regrid(game)
	game.food_system.meals = 200
	var left := DayCycle.SECONDS_PER_DAY - fmod(game.keep_running_seconds, DayCycle.SECONDS_PER_DAY) + 0.05
	game._advance_keep_running(left)
	var status := game.milestone_status()
	_assert_true(game.milestones_active() and not str(status.next_text).is_empty(), "fixture: a milestone names its Next (%s)" % str(status.get("next_id", "")))
	_assert_equal(game.player_orders.keep_running_default_step().text, str(status.next_text), "milestone Next outranks the Reclaimer")
	_dispose(game)
