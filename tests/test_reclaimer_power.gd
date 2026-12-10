extends "res://tests/reclaimer_base.gd"

# Reclaimer power: OPTIONAL tier, shed ahead of every other fixture (Rec Consoles included, whatever
# the build order), newer Reclaimers first, and production paused through a brownout.


func _run() -> void:
	_run_case("a Reclaimer sheds before Rec, Grow, Nutrient, Lumen and Air", _test_shed_order)
	_run_case("a Rec Console built after a Reclaimer still sheds after it", _test_rec_built_later)
	_run_case("allocation: with 3 spare power, the newer Rec Console is powered and the older Reclaimer shed", _test_rec_built_later_allocation)
	_run_case("two Reclaimers: the newer sheds first", _test_reclaimer_tie)
	_run_case("a brownout sheds the Reclaimer while Air and Lumens stay powered", _test_brownout)
	_run_case("production stops through a brownout and resumes when power returns", _test_brownout_pause)
	_run_case("the power help puts Reclaimers first and keeps its wording", _test_help_text)
	_finish_suite("RECLAIMER POWER")


func _index(order: Array[VaultBuilding], building: VaultBuilding) -> int:
	for index in order.size():
		if order[index].building_id == building.building_id:
			return index
	return -1


func _test_shed_order() -> void:
	var game := _running()
	# Built first, so it is the oldest consumer: the order must not depend on age.
	var machine := _reclaimer(game)
	var others := {}
	for kind: int in [VaultBuilding.Kind.RECREATION_CONSOLE, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN, VaultBuilding.Kind.LAMP, VaultBuilding.Kind.AIR_RECYCLER]:
		others[kind] = _add(game, kind)
	_regrid(game)
	_assert_equal(machine.get_power_priority(), VaultBuilding.PowerPriority.OPTIONAL, "Reclaimer is OPTIONAL")
	_assert_equal(machine.get_power_priority_name(), "OPTIONAL", "the inspector names OPTIONAL")
	var order := game.power_grid.get_shed_order(game.buildings)
	_assert_equal(order[0].building_id, machine.building_id, "the Reclaimer heads the shed order")
	var previous := _index(order, machine)
	for kind: int in others:
		var other: VaultBuilding = others[kind]
		_assert_true(_index(order, other) > _index(order, machine), "%s sheds after the Reclaimer" % other.get_display_name())
	for kind: int in [VaultBuilding.Kind.RECREATION_CONSOLE, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN, VaultBuilding.Kind.LAMP, VaultBuilding.Kind.AIR_RECYCLER]:
		var at := _index(order, others[kind])
		_assert_true(at > previous, "%s keeps its documented place" % VaultBuilding.KIND_NAMES[kind])
		previous = at
	_dispose(game)


func _test_rec_built_later() -> void:
	var game := _running()
	var machine := _reclaimer(game)
	var console := _add(game, VaultBuilding.Kind.RECREATION_CONSOLE)
	_regrid(game)
	_assert_true(console.building_id > machine.building_id, "fixture: the Rec Console is newer")
	_assert_equal(console.get_power_priority(), machine.get_power_priority(), "both sit in the OPTIONAL tier")
	var order := game.power_grid.get_shed_order(game.buildings)
	_assert_true(_index(order, machine) < _index(order, console), "the older Reclaimer still sheds before the newer Rec Console")
	_assert_equal(order[0].building_id, machine.building_id, "the Reclaimer sheds first")
	_dispose(game)


# Power left for the OPTIONAL tier once every higher tier is served.
func _optional_spare(game: VaultGame) -> int:
	var spare := game.power_grid.supply
	for building: VaultBuilding in game.buildings:
		if building.complete and building.get_power_demand() > 0 and building.get_power_priority() < VaultBuilding.PowerPriority.OPTIONAL:
			spare -= building.get_power_demand()
	return spare


func _test_rec_built_later_allocation() -> void:
	var game := _running()
	var machine := _reclaimer(game)
	var console := _add(game, VaultBuilding.Kind.RECREATION_CONSOLE)
	for step in 40:
		game.power_grid.recalculate(game.buildings)
		var spare := _optional_spare(game)
		if spare == 3:
			break
		if spare < 3:
			_add(game, VaultBuilding.Kind.GENERATOR)
		elif spare - 3 >= 3:
			_add(game, VaultBuilding.Kind.GROW_TRAY)
		else:
			_add(game, VaultBuilding.Kind.LAMP)
	_regrid(game)
	_assert_equal(_optional_spare(game), 3, "fixture: 3 power left for Reclaimer (3) + Rec Console (1)")
	_assert_true(console.building_id > machine.building_id, "fixture: the Rec Console is newer")
	_assert_true(console.powered, "the newer Rec Console keeps power")
	_assert_true(game.power_grid.is_building_shed(machine.building_id), "the older Reclaimer is the one shed")
	_assert_equal(game.power_grid.shed_count, 1, "only the Reclaimer is shed")
	_dispose(game)


func _test_reclaimer_tie() -> void:
	var game := _running()
	var older := _reclaimer(game)
	var newer := _reclaimer(game)
	_add(game, VaultBuilding.Kind.RECREATION_CONSOLE)
	_regrid(game)
	var order := game.power_grid.get_shed_order(game.buildings)
	_assert_equal(order[0].building_id, newer.building_id, "the newer Reclaimer sheds first")
	_assert_equal(order[1].building_id, older.building_id, "then the older one")
	_dispose(game)


func _overload(game: VaultGame) -> void:
	for index in 12:
		if game.power_grid.shed_count > 0:
			return
		_add(game, VaultBuilding.Kind.GROW_TRAY)
		_regrid(game)


func _test_brownout() -> void:
	var game := _running()
	var machine := _reclaimer(game)
	var air := _add(game, VaultBuilding.Kind.AIR_RECYCLER)
	_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	_assert_false(game.power_grid.brownout_active, "fixture: the grid starts with room")
	_overload(game)
	_assert_true(game.power_grid.brownout_active, "fixture: brownout")
	_assert_true(game.power_grid.is_building_shed(machine.building_id), "the Reclaimer is shed")
	_assert_equal(game.power_grid.shed_count, 1, "the first shortfall sheds one fixture")
	_assert_equal(game.power_grid.shed_consumers[0].building_id, machine.building_id, "and it is the Reclaimer, not the newer Grow Tray")
	_assert_true(air.powered, "the Air Recycler stays powered")
	for building: VaultBuilding in game.buildings:
		if building.kind == VaultBuilding.Kind.LAMP and building.complete:
			_assert_true(building.powered, "Lumen #%d stays powered" % building.building_id)
	_dispose(game)


func _test_brownout_pause() -> void:
	var game := _running()
	var machine := _reclaimer(game)
	_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	var paid := _reclaim_count_signal(game)
	_overload(game)
	_assert_true(game.power_grid.is_building_shed(machine.building_id), "fixture: the Reclaimer is shed")
	machine.production_progress = 2.0
	game.step_simulation(20.0)
	_assert_equal(paid[0], 0, "no salvage while shed")
	_assert_approximately(machine.production_progress, 2.0, 0.0001, "progress kept while shed")
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind == VaultBuilding.Kind.GROW_TRAY:
			game.deconstruct_building(building.building_id)
	_regrid(game)
	_assert_true(machine.powered, "power returns once the trays are gone")
	game.step_simulation(6.3)
	_assert_equal(paid[0], 1, "production resumes from the kept 2 s")
	_dispose(game)


func _test_help_text() -> void:
	var game := _running()
	var text := game.power_grid.get_shed_order_text()
	_assert_true(text.begins_with("Reclaimers -> Rec Consoles -> Grow Trays -> Nutrient Stations -> Lumens -> Air Recyclers"), "Reclaimers lead the help: %s" % text)
	_assert_true(text.ends_with("; newer fixtures shed first within each priority."), "the rest of the wording is kept")
	_dispose(game)
