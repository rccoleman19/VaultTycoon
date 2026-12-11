extends "res://tests/fabricator_base.gd"

# Reclaimer Mk III: a parts-only fit (6 parts, no salvage) from a complete Mk II at rank 13, 1 salvage
# every 3 s with the production fraction kept, named "Reclaimer Mk III", refund 22 and no parts back,
# the salvage Mk II path unchanged, manual only (never while away), and the brownout shed order
# Fabricator -> Reclaimers -> Rec Consoles with life support kept.

const DEFAULT_SHED_TEXT := "Reclaimers -> Rec Consoles -> Grow Trays -> Nutrient Stations -> Lumens -> Air Recyclers; newer fixtures shed first within each priority."


func _run() -> void:
	_run_case("Mk III only from a complete Mk II at rank 13 with 6 parts", _test_eligibility)
	_run_case("the fit costs 6 parts and no salvage", _test_payment)
	_run_case("Mk III earns 1 salvage every 3 s", _test_rate)
	_run_case("the production fraction is kept", _test_fraction)
	_run_case("named Reclaimer Mk III; refund 22, no parts back", _test_name_refund)
	_run_case("the salvage Mk II path is unchanged", _test_mk2_unchanged)
	_run_case("never while away and never by itself", _test_manual_only)
	_run_case("brownout: Fabricator, then Reclaimers, then Rec Consoles; life support kept", _test_shed_order)
	_run_case("the default shed-order help text is byte-identical", _test_shed_text)
	_finish_suite("FABRICATOR MK3")


func _test_eligibility() -> void:
	var game := _fab_vault(13, 500)
	var mk2 := _mk2(game)
	var mk1 := _reclaimer(game)
	var blueprint := _mk2(game, false)
	game.fabricator_parts = 6
	_assert_true(game.can_fit_reclaimer_mk3(mk2.building_id), "a complete Mk II with 6 parts can fit")
	_assert_false(game.can_fit_reclaimer_mk3(mk1.building_id), "a Mk I cannot")
	_assert_false(game.fit_reclaimer_mk3(mk1.building_id), "and the fit is refused")
	_assert_equal(mk1.upgrade_tier, 1, "Mk I stays Mk I")
	blueprint.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	_assert_false(game.can_fit_reclaimer_mk3(blueprint.building_id), "a blueprint cannot")
	var other := _add(game, VaultBuilding.Kind.GROW_TRAY)
	other.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	_assert_false(game.can_fit_reclaimer_mk3(other.building_id), "a Grow Tray Mk II cannot")
	game.fabricator_parts = 5
	_assert_false(game.can_fit_reclaimer_mk3(mk2.building_id), "5 parts are short")
	game.fabricator_parts = 6
	game.contracts_done = 12
	_assert_false(game.can_fit_reclaimer_mk3(mk2.building_id), "rank 12: no Mk III")
	game.contracts_done = 13
	game.ended = true
	_assert_false(game.can_fit_reclaimer_mk3(mk2.building_id), "an ended vault: no Mk III")
	game.ended = false
	_assert_true(game.fit_reclaimer_mk3(mk2.building_id), "the fit goes through")
	game.fabricator_parts = 6
	_assert_false(game.can_fit_reclaimer_mk3(mk2.building_id), "a Mk III takes no second fit")
	_dispose(game)


func _test_payment() -> void:
	var game := _fab_vault(13, 321)
	var mk2 := _mk2(game)
	game.fabricator_parts = 8
	_assert_true(game.fit_reclaimer_mk3(mk2.building_id), "fits")
	_assert_equal([game.fabricator_parts, game.food_system.salvage, mk2.upgrade_tier], [2, 321, 3], "6 parts paid, salvage untouched, tier 3")
	_assert_equal(game.status_message, "Reclaimer Mk III fitted for 6 parts: 1 salvage every 3 s.", "the fit status")
	game.food_system.salvage = 0
	var poor := _mk2(game)
	game.fabricator_parts = 6
	_assert_true(game.fit_reclaimer_mk3(poor.building_id), "zero salvage still fits")
	_dispose(game)


func _test_rate() -> void:
	var game := _fab_vault(13)
	var mk3 := _mk3(game)
	_regrid(game)
	_assert_approximately(mk3.get_reclaim_seconds(), 3.0, 0.0001, "3 s per salvage")
	var paid := _reclaim_count_signal(game)
	for tick in 29:
		game.food_system.advance(0.1, game.buildings)
	_assert_equal(paid[0], 0, "nothing at 2.9 s")
	game.food_system.advance(0.1, game.buildings)
	_assert_equal(paid[0], 1, "one salvage at 3.0 s")
	for tick in 270:
		game.food_system.advance(0.1, game.buildings)
	_assert_equal(paid[0], 10, "ten in 30 s")
	_assert_equal(mk3.get_base_power_demand(), 3, "still 3 power")
	_dispose(game)


func _test_fraction() -> void:
	var game := _fab_vault(13)
	var mk2 := _mk2(game)
	mk2.production_progress = 2.5
	game.fabricator_parts = 6
	_assert_true(game.fit_reclaimer_mk3(mk2.building_id), "fits")
	_assert_approximately(mk2.production_progress, 1.5, 0.0001, "half a 5 s cycle becomes half a 3 s cycle")
	_dispose(game)


func _test_name_refund() -> void:
	var game := _fab_vault(13, 100)
	var mk2 := _mk2(game)
	game.fabricator_parts = 9
	_assert_true(game.fit_reclaimer_mk3(mk2.building_id), "fits")
	_assert_equal(mk2.get_display_name(), "Reclaimer Mk III", "Reclaimer Mk III")
	_assert_equal(mk2.get_deconstruct_refund(), 22, "refund 22 as at Mk II")
	var salvage := game.food_system.salvage
	_assert_true(game.deconstruct_building(mk2.building_id), "deconstructs")
	_assert_equal([game.food_system.salvage - salvage, game.fabricator_parts], [22, 3], "22 salvage back, parts untouched")
	_dispose(game)


func _test_mk2_unchanged() -> void:
	var game := _fab_vault(13, 500)
	var mk1 := _reclaimer(game)
	var mk3 := _mk3(game)
	_regrid(game)
	_assert_true(mk1.can_take_upgrade() and game.can_upgrade_building(mk1.building_id), "a Mk I still takes the salvage Mk II")
	_assert_equal(mk1.get_upgrade_cost(), 24, "for 24 salvage")
	_assert_false(mk3.can_take_upgrade(), "a Mk III takes no salvage upgrade")
	_assert_false(game.upgrade_building(mk3.building_id), "and upgrade_building refuses it")
	_assert_equal([mk3.upgrade_tier, game.food_system.salvage], [3, 500], "tier and salvage untouched")
	_assert_equal(VaultBuilding.UPGRADE_TIER_MAX, 2, "the global tier max stays 2")
	var target := game.player_orders._upgrade_offer_target()
	_assert_true(target == null or target.upgrade_tier < VaultBuilding.UPGRADE_TIER_MAX, "the Mk II offer never names a Mk III")
	_assert_true(game.upgrade_building(mk1.building_id), "the Mk I fits Mk II for salvage")
	_assert_equal([mk1.upgrade_tier, game.food_system.salvage, mk1.get_display_name()], [2, 476, "Reclaimer Mk II"], "Mk II as before")
	_dispose(game)


func _test_manual_only() -> void:
	var game := _fab_vault(13, 3000)
	game.food_system.meals = 600
	var mk2 := _mk2(game)
	_fabricator(game)
	game.fabricator_parts = 12
	game.away_ticks_per_frame = 1
	_assert_true(game.start_away_catchup(200), "fixture: away")
	_assert_false(game.can_fit_reclaimer_mk3(mk2.building_id), "no fit while away")
	_assert_false(game.fit_reclaimer_mk3(mk2.building_id), "the fit is refused while away")
	while game.away_active():
		game._run_away_tick()
	_assert_equal([mk2.upgrade_tier, game.fabricator_parts], [2, 12], "the replay fitted nothing")
	game.user_paused = false
	for tick in 300:
		game._simulation_step(VaultGame.SIMULATION_TICK)
	_assert_equal(mk2.upgrade_tier, 2, "live ticks fit nothing by themselves")
	_assert_true(game.fit_reclaimer_mk3(mk2.building_id), "back: the manual fit works")
	_dispose(game)


# Lumens (HIGH, 1 power each) set an exact deficit without touching the OPTIONAL tier.
func _deficit(game: VaultGame, deficit: int) -> void:
	_regrid(game)
	var surplus := game.power_grid.supply - game.power_grid.demand
	for index in surplus + deficit:
		_add(game, VaultBuilding.Kind.LAMP)
	_regrid(game)


func _test_shed_order() -> void:
	for row: Array in [[1, true, 0], [6, true, 1]]:
		var game := _fab_vault(13)
		var fab := _fabricator(game)
		var reclaimers: Array[VaultBuilding] = []
		for index in 3:
			reclaimers.append(_mk2(game))
		var rec := _add(game, VaultBuilding.Kind.RECREATION_CONSOLE)
		_deficit(game, int(row[0]))
		_assert_true(game.power_grid.brownout_active, "deficit %d: a brownout" % int(row[0]))
		_assert_true(game.power_grid.is_building_shed(fab.building_id), "deficit %d: the Fabricator sheds" % int(row[0]))
		var shed := 0
		for building: VaultBuilding in reclaimers:
			if game.power_grid.is_building_shed(building.building_id):
				shed += 1
		_assert_equal(shed, int(row[2]), "deficit %d: %d Reclaimer(s) shed" % [int(row[0]), int(row[2])])
		if int(row[2]) > 0:
			_assert_true(game.power_grid.is_building_shed(reclaimers[-1].building_id), "the newest Reclaimer sheds first")
		_assert_true(rec.powered, "deficit %d: the Rec Console keeps power" % int(row[0]))
		for building: VaultBuilding in game.buildings:
			if building.kind == VaultBuilding.Kind.AIR_RECYCLER and building.complete:
				_assert_true(building.powered, "deficit %d: life support stays up" % int(row[0]))
		var order := game.power_grid.get_shed_order(game.buildings)
		var kinds: Array[int] = []
		for building: VaultBuilding in order:
			if building.get_power_priority() == VaultBuilding.PowerPriority.OPTIONAL:
				kinds.append(int(building.kind))
		_assert_equal(kinds[0], int(FB), "deficit %d: the Fabricator heads the OPTIONAL shed order" % int(row[0]))
		_assert_variants_equal(kinds.slice(1, 4), [int(RK), int(RK), int(RK)], "then the Reclaimers")
		_assert_equal(kinds[4], int(VaultBuilding.Kind.RECREATION_CONSOLE), "then the Rec Consoles")
		_dispose(game)


func _test_shed_text() -> void:
	var game := _fab_vault(13)
	_assert_equal(game.power_grid.get_shed_order_text(), DEFAULT_SHED_TEXT, "the default text is byte-identical")
	_assert_equal(game.power_grid.get_shed_order_text(false), DEFAULT_SHED_TEXT, "false is the default")
	_assert_equal(game.power_grid.get_shed_order_text(true), "Fabricator -> " + DEFAULT_SHED_TEXT, "the Fabricator form only prepends")
	_dispose(game)
