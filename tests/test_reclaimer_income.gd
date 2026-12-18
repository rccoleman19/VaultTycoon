extends "res://tests/reclaimer_base.gd"

const CountingSaveLoad := preload("res://tests/test_away_game.gd").CountingSaveLoad


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("pre-seal, sealed, win panel and empty Keep Running gates", _income_gates)
	_run_case("place, cancel, finish and deconstruct the only Reclaimer", _blueprint_income)
	_run_case("mixed tiers, idle machines, pause, speed and progress", _mixed_income)
	_run_case("partial and full shedding, recovery and manual switches", _power_income)
	_run_case("paused manual fits and a completed AUTO-FIT", _fit_income)
	_run_case("deliveries, funding, rewards and spending stay separate", _gross_income)
	_run_case("two simulation minutes pay 15 + 24 + 40 deposits", _production_income)
	_run_case("LOAD, new wing and loss replace the old header", _income_lifecycle)
	_run_case("synchronous replay settles an AUTO-FIT", _away_income.bind(false, false))
	_run_case("sliced replay settles an AUTO-FIT", _away_income.bind(true, false))
	_run_case("rollback discards a provisional AUTO-FIT", _away_income.bind(true, true))
	_run_case("refresh leaves saves, progress and subsequent simulation alone", _income_purity)
	await _run_frame_case("all fleet totals and a crowded expanded rail", _income_layout)
	_finish_suite("RECLAIMER INCOME")


# Read the existing label without triggering a paint, especially during replay.
func _check_header(game: VaultGame, shown: bool, done: int, rate := "", running := 0, placed := 0) -> void:
	var header := game.player_orders.wing_orders_header
	var title := "WING ORDERS · %d/2" % done
	var tip := ""
	if rate != "":
		title += " · Reclaimers +%s/min" % rate
		tip = "Reclaimers earn %s salvage per simulation minute before spending.\n%d of %d placed Reclaimers are running. Only finished, powered Reclaimers earn salvage." % [rate, running, placed]
	_assert_equal(game.player_orders.wing_orders_box.visible, shown, "orders visibility")
	_assert_equal(header.text, title, "header")
	_assert_equal(header.tooltip_text, tip, "gross income and running count")
	_assert_equal(header.mouse_filter, Control.MOUSE_FILTER_IGNORE if rate == "" else Control.MOUSE_FILTER_PASS, "hover only with income")
	_assert_equal(header.get_theme_font_size("font_size"), 13, "original size")
	_assert_equal(header.get_theme_color("font_color"), Color("8faeb7"), "original color")


func _income(game: VaultGame, rate: String, running: int, placed: int, done := 0) -> void:
	game.player_orders.refresh()
	_check_header(game, true, done, rate, running, placed)


func _seal_income_wing(game: VaultGame) -> void:
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()


func _income_gates() -> void:
	var game := _pre_win()
	game.player_orders.refresh()
	_check_header(game, false, 0)
	_seal_income_wing(game)
	game.player_orders.refresh()
	_check_header(game, true, 0)
	# Normal placement is locked here. Inject one to exercise the Keep Running gate independently.
	_add(game, VaultBuilding.Kind.GENERATOR)
	_reclaimer(game)
	_regrid(game)
	game.wing_orders_claimed.append(VaultGame.ORDER_STOCK_MEALS)
	game.player_orders.refresh()
	_check_header(game, true, 1)
	_dispose(game)
	var won := _won()
	_assert_true(won.ended and won.player_orders.outcome_panel.visible, "win panel is open")
	won.player_orders.refresh()
	_check_header(won, false, 0)
	_assert_true(won.start_keep_running(), "enter Keep Running")
	won.player_orders.refresh()
	_check_header(won, true, 0)
	_dispose(won)


func _blueprint_income() -> void:
	var game := _running()
	_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	var cell := _cell(game)
	_assert_true(game.place_blueprint(RK, cell), "first blueprint")
	_income(game, "0", 0, 1)
	game.set_tool("cancel")
	_assert_true(game.issue_order(cell), "cancel the last blueprint")
	_income(game, "", 0, 0)
	_assert_true(game.place_blueprint(RK, cell), "place again")
	var machine := game.get_building_at(cell)
	# Isolate completion from the grid's usual clearing of power on unfinished fixtures.
	machine.powered = true
	_income(game, "0", 0, 1)
	machine.add_delivery(20)
	machine.apply_build_work(100.0)
	_regrid(game)
	_income(game, "7.5", 1, 1)
	_assert_true(game.deconstruct_building(machine.building_id), "remove the last finished machine")
	_income(game, "", 0, 0)
	_dispose(game)


# Real Annex and Deep Wing payoffs give the rank-13 fleet a loadable crew and grid.
func _late_wing() -> VaultGame:
	var game := _running()
	game.food_system.meals = 300
	game.food_system.salvage = 10000
	for index in 7:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for index in 2:
		_add(game, VaultBuilding.Kind.AIR_RECYCLER)
	_add_comforts(game)
	game.annex_meals = VaultGame.ANNEX_MEALS - 1
	game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1
	game._advance_annex(5.0)
	for stage in game.deep_wing_stages():
		_assert_true(game.begin_deep_wing(), "start stage %d" % (stage + 1))
		game.deep_wing_meals = game.deep_wing_meals_quota() - 1
		game.deep_wing_salvage = game.deep_wing_salvage_quota() - 1
		game._advance_deep_wing(2.0)
	_assert_true(game.contracts_unlocked(), "Deep Wing complete")
	game.contracts_done = 13
	game.prime_expansion = 3
	game._check_wing_orders()
	_calm(game)
	_regrid(game)
	return game


func _mixed_fleet(game: VaultGame) -> Array[VaultBuilding]:
	var fleet: Array[VaultBuilding] = []
	for tier in [1, 2, 3]:
		var machine := _reclaimer(game)
		machine.upgrade_tier = tier
		fleet.append(machine)
	_regrid(game)
	return fleet


func _mixed_income() -> void:
	var game := _late_wing()
	var fleet := _mixed_fleet(game)
	_income(game, "39.5", 3, 3, 1)
	fleet[0].production_progress = 7.99
	fleet[1].production_progress = 2.5
	fleet[2].production_progress = 0.25
	_assert_true(game.is_simulation_paused(), "paused with fractional cycles")
	_income(game, "39.5", 3, 3, 1)
	for speed in [1, 2, 3]:
		game.set_speed(speed)
		_assert_true(not game.is_simulation_paused() and game.simulation_speed == speed, "live speed %d" % speed)
		_income(game, "39.5", 3, 3, 1)
	game.toggle_pause()
	_reclaimer(game, false)
	_regrid(game)
	_income(game, "39.5", 3, 4, 1)
	var disabled := _reclaimer(game)
	_regrid(game)
	_assert_true(game.toggle_building_enabled(disabled.building_id), "disable a fourth machine")
	_income(game, "39.5", 3, 5, 1)
	_dispose(game)


func _power_income() -> void:
	var game := _running()
	_add(game, VaultBuilding.Kind.GENERATOR)
	var older := _reclaimer(game)
	var newer := _reclaimer(game)
	newer.upgrade_tier = 2
	_regrid(game)
	_income(game, "19.5", 2, 2)
	_add(game, VaultBuilding.Kind.GROW_TRAY)
	_regrid(game)
	_assert_true(game.power_grid.brownout_active and game.power_grid.is_building_shed(newer.building_id), "newer Mk II sheds first")
	_income(game, "7.5", 1, 2)
	_add(game, VaultBuilding.Kind.GROW_TRAY)
	_regrid(game)
	_assert_true(game.power_grid.is_building_shed(older.building_id) and game.power_grid.shed_count == 2, "both shed")
	_income(game, "0", 0, 2)
	_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	_assert_false(game.power_grid.brownout_active, "grid recovered")
	_income(game, "19.5", 2, 2)
	_assert_true(game.toggle_building_enabled(older.building_id), "disable")
	_income(game, "12", 1, 2)
	_assert_true(game.toggle_building_enabled(older.building_id), "enable")
	_income(game, "19.5", 2, 2)
	_dispose(game)


func _fit_income() -> void:
	var game := _late_wing()
	var machine := _reclaimer(game)
	_regrid(game)
	_income(game, "7.5", 1, 1, 1)
	_assert_true(game.upgrade_building(machine.building_id), "manual Mk II")
	_income(game, "12", 1, 1, 1)
	game.fabricator_parts = 6
	_assert_true(game.fit_reclaimer_mk3(machine.building_id), "manual Mk III")
	_income(game, "20", 1, 1, 1)
	var target := _reclaimer(game)
	target.upgrade_tier = 2
	_regrid(game)
	game.fabricator_parts = 6
	_income(game, "32", 2, 2, 1)
	_assert_true(game.set_fabricator_auto(true) and game.is_simulation_paused(), "toggle AUTO-FIT while paused")
	_income(game, "32", 2, 2, 1)
	game.step_simulation(0.1)
	_assert_equal(target.upgrade_tier, 3, "next tick fitted the second machine")
	_income(game, "40", 2, 2, 1)
	_dispose(game)


func _gross_income() -> void:
	var early := _running()
	_add(early, VaultBuilding.Kind.GENERATOR)
	_reclaimer(early)
	_regrid(early)
	_income(early, "7.5", 1, 1)
	early._advance_reclamation(25.0)
	_assert_equal(early.reclaim_paid, 1, "finite delivery paid")
	_income(early, "7.5", 1, 1)
	early._advance_annex(20.0)
	_assert_equal(early.annex_salvage, 4, "Annex funded through a trickle interval")
	_income(early, "7.5", 1, 1)
	_dispose(early)

	var game := _late_wing()
	_add(game, VaultBuilding.Kind.FABRICATOR)
	_reclaimer(game)
	_regrid(game)
	_income(game, "7.5", 1, 1, 1)
	var stock := game.food_system.salvage
	game._advance_milestones(false)
	_assert_equal(game.food_system.salvage, stock + 10, "Home Comforts paid")
	_income(game, "7.5", 1, 1, 1)
	_assert_true(game.sign_contract(), "sign a contract")
	_assert_true(game.food_system.salvage < stock, "contract debited")
	_income(game, "7.5", 1, 1, 1)
	stock = game.food_system.salvage
	game._advance_fabricator(0.1)
	_assert_equal(game.food_system.salvage, stock - 15, "paid for a batch")
	_income(game, "7.5", 1, 1, 1)
	game._advance_fabricator(30.0)
	_assert_equal(game.fabricator_parts, 1, "batch finished")
	_income(game, "7.5", 1, 1, 1)
	_dispose(game)


func _production_income() -> void:
	var game := _late_wing()
	var fleet := _mixed_fleet(game)
	var deposits := {}
	for machine in fleet:
		machine.production_progress = 0.0
		deposits[machine.cell] = 0
	_income(game, "39.5", 3, 3, 1)
	game.food_system.salvage_reclaimed.connect(func(cell: Vector2i, amount: int) -> void:
		_assert_equal(amount, 1, "one salvage per emission")
		deposits[cell] += 1)
	for second in 120:
		game.step_simulation(1.0)
		_assert_true(fleet[0].powered and fleet[1].powered and fleet[2].powered, "fleet powered at second %d" % (second + 1))
	_assert_equal([deposits[fleet[0].cell], deposits[fleet[1].cell], deposits[fleet[2].cell]], [15, 24, 40], "payouts by tier")
	_assert_equal(deposits.values().reduce(func(total: int, count: int) -> int: return total + count, 0), 79, "twice the displayed 39.5/min")
	_income(game, "39.5", 3, 3, 1)
	_dispose(game)


func _income_lifecycle() -> void:
	var pre := _pre_win()
	_seal_income_wing(pre)
	_assert_true(pre.save_game(false), "save a sealed pre-win wing")
	var game := _late_wing()
	var fleet := _mixed_fleet(game)
	_income(game, "39.5", 3, 3, 1)
	_assert_true(game.save_game(false), "save the mixed fleet")
	_assert_true(game.toggle_building_enabled(fleet[2].building_id), "disable Mk III after saving")
	_income(game, "19.5", 2, 3, 1)
	_assert_true(game.load_game(), "reload the fleet")
	_income(game, "39.5", 3, 3, 1)
	_assert_true(game.load_game(pre.save_path), "load the private pre-win save over it")
	_income(game, "", 0, 0)
	_dispose(pre)
	_assert_true(game.load_game(), "return to Keep Running")
	_income(game, "39.5", 3, 3, 1)
	game.new_game()
	game.player_orders.refresh()
	_check_header(game, false, 0)
	_assert_true(game.load_game(), "return to Keep Running before loss")
	_income(game, "39.5", 3, 3, 1)
	game._finish_loss()
	game.player_orders.refresh()
	_check_header(game, false, 1)
	_dispose(game)


func _away_income(sliced: bool, rollback: bool) -> void:
	var game := _late_wing()
	var machine := _reclaimer(game)
	machine.upgrade_tier = 2
	_regrid(game)
	game.fabricator_parts = 6
	_assert_true(game.set_fabricator_auto(true), "enable AUTO-FIT")
	_income(game, "12", 1, 1, 1)
	var orders := game.player_orders
	var provisional := []
	var settlements := []
	game.away_progress.connect(func(done: int, total: int, _day: int) -> void:
		_assert_equal(orders.away_title.text, "CATCHING UP", "progress precedes settlement")
		orders.refresh()
		_check_header(game, true, 1, "12", 1, 1)
		if done < total and game.fabricator_mk3_count() == 1 and provisional.is_empty():
			provisional.append(done)
			if rollback:
				game.residents[0].alive = false)
	game.away_finished.connect(func(_report: Dictionary) -> void:
		settlements.append(orders.wing_orders_header.text))
	var report: Dictionary
	if sliced:
		game.away_ticks_per_frame = 25
		_assert_true(game.start_away_catchup(450), "start sliced replay")
		while game.away_active():
			game._advance_away_slice()
			if game.away_active():
				orders.refresh()
				_check_header(game, true, 1, "12", 1, 1)
		report = game._away_report
	else:
		report = game.run_away_catchup(450)
	_assert_equal(provisional.size(), 1, "saw a real fit before settlement")
	_assert_equal(report.rolled_back, rollback, "rollback status")
	_assert_equal(report.auto_fitted, 0 if rollback else 1, "settled fit count")
	_assert_equal(game.fabricator_mk3_count(), 0 if rollback else 1, "settled tier")
	var rate := "12" if rollback else "20"
	_assert_equal(settlements, ["WING ORDERS · 1/2 · Reclaimers +%s/min" % rate], "one settlement with the repainted header")
	_assert_equal(orders.away_title.text, "WELCOME BACK", "settled card")
	_check_header(game, true, 1, rate, 1, 1)
	# A fresh lookup also covers rollback, which replaces the underlying buildings.
	var restored := game.buildings.filter(func(b: VaultBuilding) -> bool: return b.kind == RK)[0] as VaultBuilding
	restored.powered = false
	orders.refresh()
	_check_header(game, true, 1, rate, 1, 1)
	_regrid(game)
	orders.away_resume_button.pressed.emit()
	_assert_false(orders.is_away_card_open(), "resume closes the card")
	_check_header(game, true, 1, rate, 1, 1)
	_dispose(game)


func _income_purity() -> void:
	var game := _late_wing()
	var fleet := _mixed_fleet(game)
	var control := _late_wing()
	var other := _mixed_fleet(control)
	fleet[0].production_progress = 3.75
	other[0].production_progress = 3.75
	var counter := CountingSaveLoad.new()
	game.add_child(counter)
	game.save_load.free()
	game.save_load = counter
	var before := game.create_snapshot().duplicate(true)
	for repeat in 30:
		game.player_orders.refresh()
	_assert_variants_equal(before, game.create_snapshot(), "refresh preserves the entire snapshot")
	_assert_equal([fleet[0].production_progress, fleet[1].production_progress, fleet[2].production_progress], [3.75, 0.0, 0.0], "exact cycle progress")
	_assert_equal(counter.writes, [], "no saves on refresh")
	game.step_simulation(10.0)
	control.step_simulation(10.0)
	_assert_variants_equal(control.create_snapshot(), game.create_snapshot(), "same simulation as an unrefreshed wing")
	_dispose(control)
	_dispose(game)


# Exercise the real header for every mix of up to eleven running machines. Use
# half-units to build the expected text independently of production's float math.
func _measure_totals(game: VaultGame, fleet: Array[VaultBuilding], available: float) -> void:
	var orders := game.player_orders
	var header := orders.wing_orders_header
	var font := header.get_theme_font("font")
	var measured := {}
	var widest := 0.0
	for done in 3:
		game.wing_orders_claimed.assign(VaultGame.WING_ORDER_IDS.slice(0, done))
		for first in 12:
			for second in 12 - first:
				for third in 12 - first - second:
					var running := first + second + third
					for i in fleet.size():
						fleet[i].powered = i < running
						fleet[i].upgrade_tier = 1 if i < first else (2 if i < first + second else 3)
					var halves := 15 * first + 24 * second + 40 * third
					var rate := str(halves >> 1) + (".5" if halves % 2 else "")
					orders._refresh_wing_orders()
					var expected := "WING ORDERS · %d/2 · Reclaimers +%s/min" % [done, rate]
					_assert_equal(header.text, expected, "fleet %d/%d/%d" % [first, second, third])
					_assert_equal(header.get_theme_font_size("font_size"), 13, "stable font")
					_assert_equal(header.get_line_count(), 1, "single line")
					_assert_equal(header.autowrap_mode, TextServer.AUTOWRAP_OFF, "no wrapping")
					_assert_false(header.clip_text or header.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING, "no clipping or ellipsis")
					var width := font.get_string_size(header.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
					_assert_true(width <= available, "%s fits %.0f px (%.0f)" % [expected, available, width])
					widest = maxf(widest, width)
					measured[header.text] = true
	_assert_equal(measured.size(), 780, "260 distinct totals at each of three order counts")
	print("Reclaimer header at 13 px: %.0f px available, %.0f px widest, %.0f px spare" % [available, widest, available - widest])


func _income_layout() -> void:
	var game := _late_wing()
	var orders := game.player_orders
	var header := orders.wing_orders_header
	var margin := orders.hud_rail_content
	var panel := margin.get_parent() as PanelContainer
	var available := VaultGame.RIGHT_PANEL_WIDTH - panel.get_theme_stylebox("panel").get_minimum_size().x
	available -= margin.get_theme_constant("margin_left") + margin.get_theme_constant("margin_right")
	_assert_equal(available, 284.0, "intended width independent of label allocation")
	_add(game, VaultBuilding.Kind.FABRICATOR)
	_regrid(game)
	_income(game, "", 0, 0, 1)
	await _layout()
	var original := panel.get_global_rect()
	var height := header.size.y
	_assert_equal(original, Rect2(970, 52, 310, 660), "desktop rail")
	var fleet: Array[VaultBuilding] = []
	for index in 11:
		fleet.append(_reclaimer(game))
		if fleet.size() == 4:
			_regrid(game)
			_income(game, "30", 4, 4, 1)
	_regrid(game)
	_income(game, "82.5", 11, 11, 1)
	_measure_totals(game, fleet, available)
	for machine in fleet:
		machine.upgrade_tier = 3
	_regrid(game)
	_income(game, "220", 11, 11, 2)
	fleet[0].upgrade_tier = 1
	game.select_building(fleet[0].building_id)
	_income(game, "207.5", 11, 11, 2)
	if not orders.details_box.visible:
		orders.details_toggle.pressed.emit()
	await _layout()
	_assert_true(orders.details_box.is_visible_in_tree(), "DETAILS expanded")
	_assert_equal(panel.get_global_rect(), original, "rail position, width and height unchanged")
	_assert_equal(header.size, Vector2(available, height), "same single row")
	var scroll := orders.right_scroll
	_assert_true(scroll.size.y >= 125 and original.encloses(scroll.get_global_rect()), "roster keeps a usable viewport")
	for control: Control in [orders.contract_button, orders.contract_auto_box, orders.prime_works_button, header, orders.reclaim_button, orders.details_toggle]:
		var rect := control.get_global_rect()
		_assert_true(control.is_visible_in_tree() and original.encloses(rect) and rect.end.y <= scroll.global_position.y, "%s remains pinned" % control.name)
	for control: Control in [orders.lighting_overlay_button, orders.work_priorities_button, orders.roster_box.get_child(-1), orders.fixture_power_button, orders.fixture_upgrade_button]:
		scroll.ensure_control_visible(control)
		await _layout()
		_assert_true(control.is_visible_in_tree() and scroll.get_global_rect().encloses(control.get_global_rect()), "%s scrolls into view" % control.name)
	_dispose(game)
