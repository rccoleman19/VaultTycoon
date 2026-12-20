extends "res://tests/test_milestones_ui.gd"

# Reuse the real seal win, Eko payoff, paused layout and label checks from the card suite.
const RK := VaultBuilding.Kind.RECLAIMER
const COST := int(VaultBuilding.COSTS[RK])
const FIRST := PlayerOrders.RECLAIMER_NEXT.first
const CONTRACT := PlayerOrders.CONTRACT_TEXT
var _folder := ""
var _serial := 0


func _run() -> void:
	_folder = "user://actionable_next_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(_folder)
	for id: String in ["day20", "day30", "day45", MILESTONES.ANNIVERSARY]:
		await _frame_case("%s actions, passive fallbacks and live Next at 1280x720" % id, _test_dated.bind(id))
	await _frame_case("undated goals and comfort retain precedence", _test_undated)
	_run_case("the building Annex and inactive ladder retain their original steps", _test_inactive)
	_run_case("Deep Wing waits lead even with an affordable Reclaimer", _test_waits)
	_run_case("life support leads the dated default on the HUD", _test_life_support)
	_run_case("air, power and medical guidance lead the dated default", _test_air_and_care)
	await _frame_case("refresh keeps the rail, card, files and Next stable", _test_refresh)
	for file: String in DirAccess.get_files_at(_folder):
		DirAccess.remove_absolute(_folder.path_join(file))
	DirAccess.remove_absolute(_folder)
	if _failure_count == 0:
		print("ACTIONABLE NEXT TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("ACTIONABLE NEXT TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _spawn_game() -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	_serial += 1
	var base := _folder.path_join(str(_serial))
	game.save_path = base + "_save.json"
	game.checkpoint_path = base + "_checkpoint.json"
	game.records_path = base + "_records.json"
	game.best_path = base + "_best.json"
	game.audio_prefs_path = base + "_prefs.cfg"
	game.idle_start_prefs_path = game.audio_prefs_path
	var prefs := ConfigFile.new()
	prefs.set_value("audio", "muted", false)
	_assert_equal(prefs.save(game.audio_prefs_path), OK, "private prefs ready before launch")
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	game.new_game(false, 4242)
	return game


func _add(game: VaultGame, kind: int) -> VaultBuilding:
	return _add_completed_building(game, kind, game._annex_free_cells(1)[0])


func _dated(id: String, comforts := true) -> VaultGame:
	var game := _active()
	if comforts:
		_add_comforts(game)
	for goal: String in MILESTONES.IDS:
		if goal == id:
			break
		game.milestone_claimed_ids.append(goal)
	if id == MILESTONES.ANNIVERSARY:
		game.milestone_anniversaries = 2
	var day := MILESTONES.nominal_day(id, game.milestone_anniversaries) - 3
	game.keep_running_seconds = (day - DayCycle.DAYS_TO_SURVIVE - 1) * DayCycle.SECONDS_PER_DAY
	# The time jump is not days of idle crew time for the separate Spend suggestion.
	game.player_orders.clear_survival_tips()
	game.food_system.salvage = COST
	game._refresh_milestone_status()
	_assert_true(game.milestones_active() and game.annex_resident().resident_name == "Eko", "Eko lives in the open Annex")
	_assert_equal(game.milestone_status().next_id, id, "real milestone snapshot selects %s" % id)
	_assert_equal(game.milestone_status().next_text, "Next: YOU hold the vault to Day %d · +%d salvage" % [day + 3, MILESTONES.reward_for(id)], "calendar copy is unchanged")
	return game


func _show(game: VaultGame, text: String, tool := "select") -> void:
	var orders := game.player_orders
	var status := game.milestone_status().duplicate(true)
	var step := orders.keep_running_default_step()
	_assert_equal([step.text, step.tool], [text, tool], "default text and tool")
	for refresh in 3:
		orders.refresh()
		_assert_equal(orders.objective_label.text, text, "live Next on refresh %d" % refresh)
		_assert_equal(orders._displayed_next_step, step, "live step including tool on refresh %d" % refresh)
	await _layout()
	_assert_equal(root.get_visible_rect().size, Vector2(1280, 720), "design viewport")
	_assert_label_fits(orders.objective_label, 2, text)
	_assert_true(orders.milestones_card.is_visible_in_tree(), "milestone stays on the rail")
	_assert_equal(orders.milestones_goal_label.text, status.goal_text, "goal and reward stay on the card")
	_assert_equal(game.milestone_status(), status, "refresh preserves the complete milestone snapshot")
	var summary := orders.objective_label.get_parent()
	_assert_equal(summary.get_child_count(), 12, "original summary row count")
	_assert_equal(summary.get_parent().get_child_count(), 2, "original rail child count")


func _action(game: VaultGame, text: String, tool := "select", annex := false) -> void:
	var orders := game.player_orders
	var original := orders.reclaimer_next_step()
	_assert_equal([original.text, original.tool], [text, tool], "original fallback still offers this action")
	_assert_equal(orders.reclaimer_next_step(true), original if annex else {}, "Annex offers only Reclaimer actions")
	_assert_equal(orders.keep_running_default_step(), original, "dated step reuses the entire action")
	await _show(game, text, tool)


func _passive(game: VaultGame, fallback: String) -> void:
	var orders := game.player_orders
	_assert_equal(orders.reclaimer_next_step(), {"text": fallback, "tool": "select"}, "original passive fallback")
	_assert_equal(orders.reclaimer_next_step(true), {}, "Annex excludes the passive fallback")
	await _show(game, game.milestone_status().next_text)


func _fill_slots(game: VaultGame) -> void:
	for slot in range(game.get_reclaimer_count(), game.reclaimer_cap()):
		_add(game, RK).upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	game.power_grid.recalculate(game.buildings)
	_assert_false(game.power_grid.brownout_active, "the full set has power")


func _use_spare_power(game: VaultGame) -> void:
	var spare := game.power_grid.supply - game.power_grid.demand
	for index in spare:
		_add(game, VaultBuilding.Kind.LAMP)
	game.power_grid.recalculate(game.buildings)
	_assert_equal(game.power_grid.demand, game.power_grid.supply, "grid at capacity")


func _test_dated(id: String) -> void:
	var game := _dated(id)
	var calendar := str(game.milestone_status().next_text)
	game.food_system.salvage = COST - 1
	await _show(game, calendar)
	for annex: bool in [false, true]:
		_assert_equal(game.player_orders.reclaimer_next_step(annex), {"text": FIRST, "tool": "reclaim"}, "legacy first step ignores affordability")
	game.food_system.salvage = COST
	await _action(game, FIRST, "reclaim", true)
	# Stock still covers the first machine, but its uncommitted portion does not.
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, game._annex_free_cells(1)[0]), "queue a bunk")
	_assert_true(game.food_plan_spendable() < COST, "the bunk reserves salvage")
	await _show(game, calendar)
	game.food_system.salvage += game.queued_build_commitment()
	await _action(game, FIRST, "reclaim", true)
	_assert_true(game.place_blueprint(RK, game._annex_free_cells(1)[0]), "act on the first prompt")
	await _passive(game, PlayerOrders.RECLAIMER_NEXT.full)
	for building: VaultBuilding in game.buildings:
		if not building.complete:
			building.complete = true
		if building.kind == RK:
			building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	game.food_system.salvage = COST
	game.power_grid.recalculate(game.buildings)
	await _action(game, PlayerOrders.RECLAIMER_NEXT.more % [2, 4], "reclaim", true)
	for index in 12:
		if game.power_grid.brownout_active:
			break
		_add(game, VaultBuilding.Kind.GROW_TRAY)
		game.power_grid.recalculate(game.buildings)
	_assert_equal(game.power_grid.shed_count, 1, "one shed machine")
	await _action(game, PlayerOrders.RECLAIMER_NEXT.power, "generator", true)
	game.food_system.salvage = 100
	_assert_true(game.place_blueprint(VaultBuilding.Kind.GENERATOR, game._annex_free_cells(1)[0]), "queue power")
	await _action(game, "Next: YOU leave Haul + Craft on · THEY finish the Charge Node", "select", true)
	game.food_system.salvage = 0
	_assert_true(game.player_orders._salvage_shortfall(VaultBuilding.Kind.GENERATOR) > 0, "queued Charge Node needs funding")
	var funding := game.player_orders._charge_finish_step()
	_assert_equal(game.player_orders.reclaimer_next_step(), funding, "FULL keeps the Charge Node funding step")
	await _action(game, funding.text, funding.tool, true)
	game.food_system.salvage = 100
	game.buildings.back().complete = true
	for index in 6:
		_add(game, VaultBuilding.Kind.GENERATOR)
	_fill_slots(game)
	await _action(game, PlayerOrders.DEEP_WING_TEXT.next)
	_assert_true(game.begin_deep_wing(), "begin the offered stage")
	await _passive(game, PlayerOrders.DEEP_WING_TEXT.funding_next)
	game.deep_wing_active = false
	game.deep_wing_stage = game.deep_wing_stages()
	_assert_true(game.contracts_unlocked(), "completed stages unlock contracts")
	await _contracts(game)
	await _fabrication(game)
	_dispose(game)


func _contracts(game: VaultGame) -> void:
	await _passive(game, CONTRACT.short_next % 1)
	game.food_system.salvage = 500
	game.food_system.meals = game.contract_meals_floor() - 1
	await _passive(game, CONTRACT.meals_next % [game.contract_meals_floor(), 1])
	game.food_system.meals = 200
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, game._annex_free_cells(1)[0]), "a blueprint blocks signing")
	await _passive(game, CONTRACT.blueprint_next % 1)
	game.buildings.back().complete = true
	game.residents[0].needs.food = VaultGame.ANNEX_HUNGRY_FOOD - 1.0
	await _passive(game, CONTRACT.hungry_next % 1)
	_set_needs(game, 100.0)
	await _action(game, CONTRACT.sign_next % 1)
	_assert_true(game.sign_contract(), "sign the offered contract")
	await _passive(game, CONTRACT.running_next % 1)
	game.contract_elapsed = game.contract_duration(1) - 0.05
	game._advance_contracts(0.1)


func _fabrication(game: VaultGame) -> void:
	game.contracts_done = 13
	game.prime_expansion = 3
	game.prime_broker = 2
	game.food_system.salvage = 5000
	_assert_equal(game.contract_signable(), "", "a competing contract is ready")
	await _action(game, PlayerOrders.RECLAIMER_NEXT.more % [5, 11], "reclaim", true)
	_fill_slots(game)
	await _action(game, PlayerOrders.PRIME_WORKS_TEXT.next)
	_assert_true(game.buy_prime("broker"), "spend the last mark")
	await _action(game, PlayerOrders.FABRICATOR_NEXT.place, "fab")
	_use_spare_power(game)
	var fab := _add(game, VaultBuilding.Kind.FABRICATOR)
	game.power_grid.recalculate(game.buildings)
	_assert_true(game.power_grid.is_building_shed(fab.building_id), "only the Fabricator lacks power")
	await _action(game, PlayerOrders.FABRICATOR_NEXT.power, "generator")
	game.food_system.salvage = 0
	fab.manually_disabled = true
	game.power_grid.recalculate(game.buildings)
	await _passive(game, CONTRACT.short_next % 14)
	fab.manually_disabled = false
	_add(game, VaultBuilding.Kind.GENERATOR)
	game.power_grid.recalculate(game.buildings)
	_assert_true(fab.powered, "Fabricator back online")
	game.fabricator_parts = VaultGame.RECLAIMER_MK3_PARTS
	await _action(game, PlayerOrders.FABRICATOR_NEXT.fit)
	_assert_true(game.set_fabricator_auto(true), "turn AUTO-FIT on with a fit available")
	await _passive(game, CONTRACT.short_next % 14)


func _test_undated() -> void:
	var game := _active()
	game.food_system.salvage = COST - 1
	_assert_equal(game.milestone_status().next_text, "", "HOME COMFORTS delegates Next")
	await _show(game, PlayerOrders.COMFORT_TEXT.next)
	_add_comforts(game)
	await _show(game, FIRST, "reclaim")
	_rollover(game)
	_assert_equal(game.milestone_status().next_id, "fed", "first rollover claims comforts")
	await _show(game, "Next: YOU keep %d+ meals · THEY share a feast" % game.feast_threshold())
	_rollover(game)
	_assert_equal(game.milestone_status().next_id, "steady", "second rollover claims WELL FED")
	await _show(game, "Next: YOU lift crew mood to 70+ · +15 salvage")
	_dispose(game)
	game = _dated("day20", false)
	await _show(game, PlayerOrders.COMFORT_TEXT.next)
	_dispose(game)


func _test_inactive() -> void:
	var game := _running()
	_add_comforts(game)
	var orders := game.player_orders
	game.food_system.salvage = 0
	_assert_true(game.annex_active(), "Annex still building")
	_assert_equal(orders.keep_running_default_step(), {"text": FIRST, "tool": "reclaim"}, "first offer during construction even at zero")
	_add(game, RK)
	_assert_equal(orders.keep_running_default_step().text, PlayerOrders.ANNEX_TEXT.next, "unaffordable second leaves Annex in front")
	game.annex_done = true
	game.annex_meals = VaultGame.ANNEX_MEALS
	game.annex_salvage = VaultGame.ANNEX_SALVAGE
	_assert_false(game.milestones_active(), "no resident yet")
	_assert_equal(orders.keep_running_default_step().text, PlayerOrders.RECLAIMER_NEXT.full, "inactive ladder uses the passive fallback")
	game.food_system.salvage = COST
	_assert_equal(orders.keep_running_default_step().text, PlayerOrders.RECLAIMER_NEXT.more % [2, 4], "inactive ladder still offers another")
	_dispose(game)


func _test_waits() -> void:
	var game := _dated("day30")
	_assert_true(game.begin_deep_wing(), "begin with room to recruit")
	game.deep_wing_meals = game.deep_wing_meals_quota()
	game.deep_wing_salvage = game.deep_wing_salvage_quota()
	for building: VaultBuilding in game.buildings:
		if building.kind == VaultBuilding.Kind.AIR_RECYCLER:
			building.manually_disabled = true
	game.power_grid.recalculate(game.buildings)
	_assert_true(game.deep_wing_waiting_for_air(), "the recruit needs air")
	var orders := game.player_orders
	var step := orders.keep_running_default_step()
	_assert_equal([step.text, step.tool], ["Next: YOU enable an Air Recycler · THEY open the Deep Wing", "select"], "air precedes expansion")
	var free := game._annex_free_cells(999)
	for i in free.size() - 2:
		game.map_grid.paint_stockpile(free[i])
	_assert_true(game.deep_wing_waiting_for_room(), "the recruit also needs room")
	step = orders.keep_running_default_step()
	_assert_equal([step.text, step.tool], [PlayerOrders.DEEP_WING_TEXT.room_next % "2 floor cells", "dig"], "room precedes air and expansion")
	_dispose(game)


func _test_life_support() -> void:
	var game := _dated("day45")
	var orders := game.player_orders
	for building: VaultBuilding in game.buildings:
		if building.kind == VaultBuilding.Kind.GROW_TRAY:
			building.manually_disabled = true
	game.power_grid.recalculate(game.buildings)
	orders.refresh()
	_assert_equal(orders.keep_running_default_step().text, FIRST, "an action is available")
	var step := orders.keep_running_next_step()
	_assert_equal([step.text, step.tool], ["Next: YOU enable a Grow Tray · THEY grow", "select"], "food chain leads")
	_assert_equal(orders.objective_label.text, step.text, "food recovery on the live label")
	game.food_system.meals = 0
	game.food_system.raw_food = 0
	game.residents[0].needs.food = 10.0
	orders.refresh()
	step = orders.keep_running_next_step()
	_assert_true(step.get("urgent", false) and step.get("cause", "") == "food", "urgent hunger outranks the action")
	_assert_equal(orders.objective_label.text, step.text, "urgent recovery on the live label")
	_dispose(game)


func _test_air_and_care() -> void:
	var game := _dated("day20")
	var orders := game.player_orders
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind == VaultBuilding.Kind.AIR_RECYCLER:
			_assert_true(game.deconstruct_building(building.building_id), "remove the recycler")
	# Thirty seconds before LOW, the early warning distinguishes Charge from Air.
	game.oxygen_system.oxygen = OxygenSystem.LOW_OXYGEN_THRESHOLD - game.oxygen_system.net_rate * 30.0
	for kind: int in [VaultBuilding.Kind.AIR_RECYCLER, VaultBuilding.Kind.GENERATOR]:
		orders.refresh()
		var step := orders.keep_running_next_step()
		_assert_equal(orders.keep_running_default_step().text, FIRST, "an affordable action remains")
		_assert_equal(step.get("cause"), "air", "life support goes first")
		_assert_equal(orders._next_named_build_kind(step), kind, "air needs the right fixture: %s" % step.text)
		_assert_equal(orders.objective_label.text, orders._with_air_countdown(step.text), "air or power on the HUD")
		if kind == VaultBuilding.Kind.AIR_RECYCLER:
			_use_spare_power(game)
	_dispose(game)
	game = _dated("day30")
	orders = game.player_orders
	for building: VaultBuilding in game.buildings:
		if building.kind == VaultBuilding.Kind.MEDICAL_BED:
			building.manually_disabled = true
	game.power_grid.recalculate(game.buildings)
	game.residents[0].needs.health = 65.0
	orders.refresh()
	_assert_equal(orders.keep_running_default_step().text, FIRST, "a disabled bed still counts for comforts")
	_assert_equal(orders.keep_running_next_step().text, "Next: YOU enable a Med Bed · THEY treat", "care precedes expansion")
	_assert_equal(orders.objective_label.text, orders.keep_running_next_step().text, "care on the HUD")
	_dispose(game)


func _files(game: VaultGame) -> Dictionary:
	var files := {}
	for path: String in [game.save_path, game.checkpoint_path, game.records_path, game.best_path, game.audio_prefs_path]:
		for suffix: String in ["", ".bak", ".tmp"]:
			var slot := path + suffix
			if FileAccess.file_exists(slot):
				files[slot] = [FileAccess.get_file_as_bytes(slot), FileAccess.get_modified_time(slot)]
	return files


func _test_refresh() -> void:
	var game := _dated(MILESTONES.ANNIVERSARY)
	var orders := game.player_orders
	_assert_true(game.save_game(false) and game._save_day_checkpoint(), "private save and checkpoint ready")
	var files := _files(game)
	for path: String in [game.save_path, game.checkpoint_path, game.records_path, game.best_path, game.audio_prefs_path]:
		_assert_true(files.has(path), "%s exists before refresh" % path)
	# Cross the filesystem's whole-second boundary so identical rewrites are visible.
	var newest := 0
	for snapshot: Array in files.values():
		newest = maxi(newest, snapshot[1])
	var wait_ms := ceili((newest + 1 - Time.get_unix_time_from_system()) * 1000)
	OS.delay_msec(clampi(wait_ms + 20, 0, 1100))
	_assert_true(int(Time.get_unix_time_from_system()) > newest, "fixtures predate refresh")
	var summary := orders.objective_label.get_parent()
	var rows := summary.get_children()
	var rail := summary.get_parent()
	var rail_children := rail.get_children()
	_assert_equal(rail_children.size(), 2, "original rail child count")
	game.food_system.salvage = 0
	orders.refresh()
	var card := _card_texts(orders).slice(1)
	_assert_equal(orders.milestones_header.text, "MILESTONES · 6/6 · ANNIV in 3d", "anniversary countdown")
	for stock in [COST, COST - 1]:
		game.food_system.salvage = stock
		var expected := FIRST if stock == COST else str(game.milestone_status().next_text)
		for refresh in 100:
			orders.refresh()
			_assert_equal(orders.objective_label.text, expected, "stable Next on refresh %d" % refresh)
			_assert_equal(_card_texts(orders).slice(1), card, "all card strings stay fixed")
			_assert_equal(summary.get_children(), rows, "summary rows unchanged")
			_assert_equal(rail.get_children(), rail_children, "rail children unchanged")
		await _layout()
		_assert_equal(_files(game), files, "refresh leaves file bytes and mtimes unchanged")
	_dispose(game)
