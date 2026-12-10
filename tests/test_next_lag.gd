extends "res://tests/test_postseal_spend_named_build.gd"
# NEXT-LAG (05 s8 / 05 s1234 after Stock): the second Nutrient Station was affordable for the whole
# gap, but the raw-pile gate read stored raw only. Raw a hauler had picked up from the trays was not
# counted, so Next named the station only when one delivery happened to land the pile on 6 (8.1 s
# and 2.9 s late). Next now names it the refresh the pile (stored + in transit) or the salvage is there.

const NAMED_STATION := "Next: YOU spend 10: build Nutrient Station · THEY craft"
const HOLD_DAY7 := "Next: YOU designate needs · THEY hold Day 7"


func _run() -> void:
	_run_case("raw already hauled off the trays counts toward the pile the moment it is picked up", _test_raw_in_transit)
	_run_case("the station shows the same refresh the salvage that funds it lands", _test_salvage_arrives)
	_run_case("the pile dipping as Cook takes raw does not flash Next back inside the hold", _test_no_flicker)
	_run_case("raw still in the trays, not yet harvested, does not count", _test_unharvested)
	print("NEXT LAG TESTS: %d cases, %d assertions, %d failures" % [_case_count, _assertion_count, _failure_count])
	quit(1 if _failure_count else 0)


# Day 7 hold after Stock, as on 05 s8 at 262 s: one Nutrient Station, two Grow Trays, Rec and Air,
# every Mk II fitted, the crew busy, 17 salvage.
func _lag_game() -> VaultGame:
	var game := _hold_day7_game()
	_add_completed_building(game, VaultBuilding.Kind.GROW_TRAY, Vector2i(18, 12))
	for building: VaultBuilding in game.buildings:
		if building.can_take_upgrade():
			building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	game.power_grid.recalculate(game.buildings)
	game.food_system.salvage = 17
	game.food_system.raw_food = 4
	var orders := game.player_orders
	_assert_equal(_count_kind(game, VaultBuilding.Kind.KITCHEN), 1, "pre: one Nutrient Station")
	_assert_equal(_count_kind(game, VaultBuilding.Kind.GROW_TRAY), 2, "pre: two Grow Trays")
	_assert_equal(orders._upgrade_offer_target(), null, "pre: no Mk II fit on offer")
	_assert_false(orders._has_idle_crew(), "pre: the crew is busy")
	_assert_true(orders._planned_power_spare() >= int(VaultBuilding.POWER_DEMAND[VaultBuilding.Kind.KITCHEN]), "pre: power covers a second station")
	_assert_equal(game.food_plan_spendable(), 17, "pre: 17 spendable covers the 10-salvage station")
	_assert_equal(game.job_system.get_pending_raw_food(), 0, "pre: nothing in transit")
	return game


func _tray_cell(game: VaultGame) -> Vector2i:
	for building: VaultBuilding in game.buildings:
		if building.kind == VaultBuilding.Kind.GROW_TRAY:
			return building.cell
	return Vector2i(-1, -1)


func _test_raw_in_transit() -> void:
	var game := _lag_game()
	_assert_equal(_show(game), HOLD_DAY7, "4 stored raw is no pile: Next holds Day 7")
	_expire_hold(game)
	# A real harvest: the tray's output waits for a hauler; stored raw is unchanged.
	game.job_system.queue_raw_food(_tray_cell(game), 2)
	_assert_equal(game.food_system.raw_food, 4, "stored raw is still 4")
	_assert_equal(game.player_orders._raw_pile(), 6, "the pile is 4 stored + 2 hauled")
	_assert_equal(_show(game), NAMED_STATION, "Next names the second station in the same refresh")
	_assert_true("Nutrient Station" in _spend_text(game), "Spend offers the same station (%s)" % _spend_text(game))
	_dispose(game)


func _test_salvage_arrives() -> void:
	var game := _lag_game()
	game.food_system.salvage = 9
	game.food_system.raw_food = 6
	_assert_equal(_show(game), HOLD_DAY7, "a pile with 9 salvage cannot fund the station")
	_expire_hold(game)
	_assert_equal(_show(game), HOLD_DAY7, "still nothing to spend")
	# Reclamation lands +18.
	game.food_system.salvage += 18
	_assert_equal(_show(game), NAMED_STATION, "the station shows the refresh the salvage lands")
	_dispose(game)


func _test_no_flicker() -> void:
	var game := _lag_game()
	game.job_system.queue_raw_food(_tray_cell(game), 2)
	_assert_equal(_show(game), NAMED_STATION, "the pile names the station")
	var changes := 0
	var last := NAMED_STATION
	# Cook draws a raw, the next harvest refills it, every 0.1 s inside the 2 s hold.
	for step in 18:
		game.food_system.raw_food = 3 if step % 2 == 0 else 4
		game.day_cycle.elapsed_seconds += 0.1
		var text := _show(game)
		if text != last:
			changes += 1
			last = text
	_assert_equal(changes, 0, "a pile wobbling 5/6 never changes the shown step inside the hold")
	_dispose(game)


func _test_unharvested() -> void:
	var game := _lag_game()
	game.food_system.raw_food = 5
	_assert_equal(game.player_orders._raw_pile(), 5, "5 stored, nothing harvested")
	_assert_equal(_show(game), HOLD_DAY7, "growing raw is not a pile yet")
	_dispose(game)
