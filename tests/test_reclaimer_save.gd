extends "res://tests/reclaimer_base.gd"

# Reclaimer save rules: full round trip (fractional progress, Mk II, manual disable, an unfinished
# blueprint); LOAD refuses a Reclaimer outside KEEP RUNNING or more than four; kind 9 is appended,
# so every existing kind keeps its number and older saves load unchanged.


func _run() -> void:
	_run_case("a kept vault round-trips progress, tier, disable and an unfinished blueprint", _test_round_trip)
	_run_case("LOAD refuses a pre-win save holding a Reclaimer", _test_pre_win_rejected)
	_run_case("LOAD refuses a won-but-not-kept save holding a Reclaimer", _test_win_panel_rejected)
	_run_case("LOAD takes four Reclaimers and refuses five", _test_cap_on_load)
	_run_case("RECLAIMER is kind 9; existing kinds and old saves are unchanged", _test_kind_numbers)
	_run_case("saves without a Reclaimer match bf257b2 byte for byte", _test_baseline_snapshots)
	_finish_suite("RECLAIMER SAVE")


func _find(game: VaultGame, cell: Vector2i) -> VaultBuilding:
	return game.get_building_at(cell)


func _test_round_trip() -> void:
	var game := _running()
	_add(game, VaultBuilding.Kind.GENERATOR)
	var fitted := _reclaimer(game)
	fitted.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	fitted.production_progress = 3.25
	fitted.manually_disabled = true
	var plain := _reclaimer(game)
	plain.production_progress = 6.5
	var draft := _reclaimer(game, false)
	draft.delivered = 7
	draft.construction_left = 8.0
	_regrid(game)
	var cells := [fitted.cell, plain.cell, draft.cell]
	_assert_true(game.save_game(false), "the kept vault saves")
	_assert_true(game.create_snapshot().has(VaultGame.KEEP_RUNNING_KEY), "fixture: a keep-running save")
	var loaded := _spawn_game()
	loaded.save_path = game.save_path
	_assert_true(loaded.load_game(), "the save with three Reclaimers loads")
	var a := _find(loaded, cells[0])
	var b := _find(loaded, cells[1])
	var c := _find(loaded, cells[2])
	_assert_true(a != null and a.kind == RK and b != null and b.kind == RK and c != null and c.kind == RK, "all three come back as Reclaimers")
	if a == null or b == null or c == null:
		_dispose(loaded)
		_dispose(game)
		return
	_assert_equal(a.upgrade_tier, VaultBuilding.UPGRADE_TIER_MAX, "Mk II kept")
	_assert_approximately(a.production_progress, 3.25, 0.000001, "Mk II fractional progress kept")
	_assert_true(a.manually_disabled, "manual disable kept")
	_assert_approximately(b.production_progress, 6.5, 0.000001, "Mk I fractional progress kept")
	_assert_false(b.manually_disabled, "the other stays enabled")
	_assert_false(c.complete, "the blueprint stays unfinished")
	_assert_equal(c.delivered, 7, "its delivered salvage is kept")
	_assert_approximately(c.construction_left, 8.0, 0.000001, "its build time is kept")
	_assert_equal(loaded.get_reclaimer_count(), 3, "three Reclaimers count toward the cap")
	# The kept 6.5 s pays after 1.5 more powered seconds.
	_assert_true(b.powered, "the loaded Mk I Reclaimer is powered")
	var paid := _reclaim_count_signal(loaded)
	loaded.step_simulation(1.75)
	_assert_equal(paid[0], 1, "production resumes from the saved fraction")
	_dispose(loaded)
	_dispose(game)


func _test_pre_win_rejected() -> void:
	var game := _pre_win()
	_add_completed_building(game, RK, _cell(game))
	_assert_false(game.create_snapshot().has(VaultGame.KEEP_RUNNING_KEY), "fixture: a pre-win save")
	_assert_true(game.save_game(false), "fixture: the forged save is written")
	var loaded := _spawn_game()
	loaded.begin_shift()
	loaded.save_path = game.save_path
	var before := loaded.buildings.size()
	_assert_false(loaded.load_game(), "LOAD refuses a Reclaimer before the win")
	_assert_equal(loaded.get_reclaimer_count(), 0, "no Reclaimer reaches the live wing")
	_assert_equal(loaded.buildings.size(), before, "the live wing is untouched")
	var snapshot := game.create_snapshot()
	_assert_false(loaded.apply_snapshot(snapshot), "the snapshot path refuses it too")
	_dispose(loaded)
	_dispose(game)


func _test_win_panel_rejected() -> void:
	var game := _won()
	_add_completed_building(game, RK, _cell(game))
	_assert_true(game.ended and not game.keep_running, "fixture: win panel, not kept running")
	_assert_false(game.apply_snapshot(game.create_snapshot()), "a won save without KEEP RUNNING refuses a Reclaimer")
	_dispose(game)


func _test_cap_on_load() -> void:
	var game := _running()
	for index in 4:
		_reclaimer(game, index % 2 == 0)
	var four := game.create_snapshot()
	_assert_true(game.apply_snapshot(four.duplicate(true)), "four Reclaimers (blueprints included) load")
	_reclaimer(game, false)
	_assert_equal(game.get_reclaimer_count(), 5, "fixture: a forged fifth blueprint")
	var five := game.create_snapshot()
	_assert_true(game.save_game(false), "fixture: written")
	var loaded := _spawn_game()
	loaded.save_path = game.save_path
	_assert_false(loaded.load_game(), "LOAD refuses five Reclaimers")
	_assert_false(loaded.apply_snapshot(five), "the snapshot path refuses five")
	_dispose(loaded)
	_dispose(game)


func _test_kind_numbers() -> void:
	var expected := {
		VaultBuilding.Kind.BED: 0, VaultBuilding.Kind.LAMP: 1, VaultBuilding.Kind.GENERATOR: 2,
		VaultBuilding.Kind.GROW_TRAY: 3, VaultBuilding.Kind.KITCHEN: 4, VaultBuilding.Kind.STOCKPILE: 5,
		VaultBuilding.Kind.AIR_RECYCLER: 6, VaultBuilding.Kind.RECREATION_CONSOLE: 7, VaultBuilding.Kind.MEDICAL_BED: 8,
	}
	var names := ["BED", "LAMP", "GENERATOR", "GROW_TRAY", "KITCHEN", "STOCKPILE", "AIR_RECYCLER", "RECREATION_CONSOLE", "MEDICAL_BED", "RECLAIMER", "FABRICATOR"]
	for index in names.size():
		_assert_equal(int(VaultBuilding.Kind[names[index]]), index, "%s keeps number %d" % [names[index], index])
	_assert_equal(VaultBuilding.Kind.size(), 11, "exactly two kinds were appended")
	_assert_equal(int(RK), 9, "RECLAIMER is kind 9")
	# An old-build save: every existing kind, saved before the win, loads to the same kinds.
	var game := _pre_win()
	var cells: Dictionary = {}
	for kind: int in expected:
		cells[kind] = _add_completed_building(game, kind, _cell(game)).cell
	game.power_grid.recalculate(game.buildings)
	var snapshot := game.create_snapshot()
	var text := JSON.stringify(snapshot)
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(JSON.parse_string(text)), "a pre-win save with every old kind loads")
	for kind: int in expected:
		var building := loaded.get_building_at(cells[kind])
		_assert_true(building != null and int(building.kind) == int(expected[kind]), "kind %d loads as itself" % int(expected[kind]))
	_assert_equal(JSON.stringify(loaded.create_snapshot()["buildings"]), JSON.stringify(snapshot["buildings"]), "the reloaded buildings serialize exactly as saved")
	_dispose(loaded)
	_dispose(game)


# md5 of JSON.stringify(create_snapshot(), "", true) for the same two fixtures at bf257b2 (measured
# there with this exact code): a fresh pre-win wing, and a won, kept vault after one more vault day.
const BASE_PREWIN_MD5 := "378e8f34a0ae390fee0d014ea6efb660"
const BASE_KEPT_MD5 := "7dc90272439cf18dbcae638bd9136caa"


func _test_baseline_snapshots() -> void:
	var game := _spawn_game()
	game.begin_shift()
	_assert_equal(JSON.stringify(game.create_snapshot(), "", true).md5_text(), BASE_PREWIN_MD5, "a fresh pre-win save is byte-identical to bf257b2")
	game.day_cycle.deserialize({"elapsed_seconds": 70.0, "current_day": 2, "completed": false})
	game.breach_system.advance(0.0, 70.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	game.step_simulation(1.0)
	game.start_keep_running()
	game.step_simulation(40.0)
	_assert_equal(JSON.stringify(game.create_snapshot(), "", true).md5_text(), BASE_KEPT_MD5, "a kept save without a Reclaimer is byte-identical to bf257b2")
	_dispose(game)
