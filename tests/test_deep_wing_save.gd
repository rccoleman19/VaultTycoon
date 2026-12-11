extends "res://tests/deep_wing_base.gd"

# Deep Wing save rules: the "deep_wing" key round-trips mid-funding, waiting for floor, after the stage and
# on a lost vault; LOAD refuses every malformed variant atomically; the LOAD crew cap counts recruits only
# with a valid key; saves that never began a stage keep their bytes; a reload mid-payoff never duplicates.

# md5 of JSON.stringify(create_snapshot(), "", true) for this suite's Annex-open fixture, measured at
# 25da6d9 with the same fixture code: right after the Annex opens, and after 40 more seconds.
const BASE_ANNEX_MD5 := "8522e79592e742b5079341a2cce04490"
const BASE_ANNEX_LATER_MD5 := "333e182c8d64aa13ba70414c87da86d8"


func _run() -> void:
	_run_case("a mid-funding save round-trips its partial quotas and resets the tick", _test_mid_funding)
	_run_case("a save waiting for floor loads still waiting, then opens", _test_waiting)
	_run_case("a save after stage I keeps Hale and the stage", _test_after_stage)
	_run_case("a lost (ended) vault with a recruit saves the key and loads", _test_lost_vault)
	_run_case("a lost save with full quotas and free floor never pays out on LOAD", _test_lost_quotas_met)
	_run_case("LOAD refuses every malformed key and leaves the live vault untouched", _test_malformed)
	_run_case("six residents load only with a valid key that counts the recruit", _test_crew_cap)
	_run_case("a save that never began a stage loads unchanged and keeps 25da6d9's bytes", _test_untouched_bytes)
	_run_case("max_crew_size is unchanged", _test_max_crew_size)
	_run_case("a reload mid-payoff never spawns a second recruit", _test_mid_payoff_reload)
	_finish_suite("DEEP WING SAVE")


func _round(snapshot: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(snapshot))


func _funding() -> VaultGame:
	var game := _annex_open()
	game.food_system.meals = 200
	game.food_system.salvage = 500
	_assert_true(game.begin_deep_wing(), "fixture: stage I begins")
	return game


func _opened() -> VaultGame:
	var game := _funding()
	game.deep_wing_meals = 39
	game.deep_wing_salvage = 239
	game._advance_deep_wing(2.0)
	_assert_true(game.deep_wing_stage == 1 and game.get_resident_by_id(6) != null, "fixture: Hale moved in")
	return game


func _deep(game: VaultGame) -> Array:
	return [game.deep_wing_stage, game.deep_wing_active, game.deep_wing_meals, game.deep_wing_salvage]


func _test_mid_funding() -> void:
	var game := _funding()
	game.deep_wing_meals = 12
	game.deep_wing_salvage = 80
	game._deep_wing_tick_left = 0.7
	var snapshot := game.create_snapshot()
	_assert_variants_equal(snapshot[VaultGame.DEEP_WING_KEY], {"version": 1, "stage": 0, "active": true, "meals": 12, "salvage": 80}, "the key holds exactly the five fields")
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(_round(snapshot)), "the mid-funding save loads")
	_assert_equal(_deep(loaded), [0, true, 12, 80], "stage, active and partial quotas come back")
	_assert_equal(loaded._deep_wing_tick_left, VaultGame.DEEP_WING_TICK, "the tick resets on LOAD")
	_assert_true(game.save_game(false), "the real file path saves")
	var from_file := _spawn_game()
	from_file.save_path = game.save_path
	_assert_true(from_file.load_game(), "and loads")
	_assert_equal(_deep(from_file), [0, true, 12, 80], "through the file too")
	_dispose(from_file)
	_dispose(loaded)
	_dispose(game)


func _zone_all_but(game: VaultGame, cap: int) -> void:
	var free := game._annex_free_cells(9999)
	for index in range(0, free.size() - cap):
		game.map_grid.paint_stockpile(free[index])


func _test_waiting() -> void:
	var game := _funding()
	game.deep_wing_meals = 39
	game.deep_wing_salvage = 239
	_zone_all_but(game, 2)
	game._advance_deep_wing(2.0)
	_assert_true(game.deep_wing_waiting_for_room(), "fixture: waiting for two cells")
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(_round(game.create_snapshot())), "the waiting save loads")
	_assert_equal(_deep(loaded), [0, true, 40, 240], "still waiting with full quotas")
	_assert_true(loaded.get_resident_by_id(6) == null and loaded.residents.size() == 5, "nobody spawned on LOAD")
	for cell: Vector2i in loaded.map_grid.stockpile_cells.keys():
		loaded.map_grid.clear_stockpile(cell)
	loaded._advance_deep_wing(0.1)
	_assert_equal(loaded.deep_wing_stage, 1, "floor freed, the stage opens")
	_dispose(loaded)
	_dispose(game)


func _test_after_stage() -> void:
	var game := _opened()
	var snapshot := game.create_snapshot()
	_assert_variants_equal(snapshot[VaultGame.DEEP_WING_KEY], {"version": 1, "stage": 1, "active": false, "meals": 0, "salvage": 0}, "the key after stage I")
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(_round(snapshot)), "the six-resident save loads")
	_assert_equal(loaded.residents.size(), 6, "six residents")
	var hale := loaded.get_resident_by_id(6)
	_assert_true(hale != null and hale.resident_name == "Hale", "Hale keeps id 6")
	_assert_equal(_deep(loaded), [1, false, 0, 0], "stage I done")
	_assert_true(loaded.begin_deep_wing(), "stage II is available on a plain wing after LOAD")
	_dispose(loaded)
	_dispose(game)


func _test_lost_vault() -> void:
	var game := _opened()
	game.user_paused = false
	for resident: VaultResident in game.residents:
		resident.needs.food = 0.0
		resident.alive = false
	game.step_simulation(0.2)
	_assert_true(game.ended and game.outcome == "loss", "fixture: the kept vault is lost")
	var snapshot := game.create_snapshot()
	_assert_true(snapshot.has(VaultGame.DEEP_WING_KEY), "an ended vault with a recruit keeps the key")
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(_round(snapshot)), "the lost vault with six residents loads")
	_assert_true(loaded.ended and loaded.residents.size() == 6 and loaded.deep_wing_stage == 1, "ended, six residents, stage I")
	_dispose(loaded)
	_dispose(game)


func _test_lost_quotas_met() -> void:
	var game := _funding()
	game.user_paused = false
	for resident: VaultResident in game.residents:
		resident.needs.food = 0.0
		resident.alive = false
	game.step_simulation(0.2)
	_assert_true(game.ended and game.outcome == "loss", "fixture: the kept vault is lost mid-funding")
	game.deep_wing_meals = 40
	game.deep_wing_salvage = 240
	_assert_equal(game.annex_room_short(), 0, "fixture: the floor is free")
	var snapshot := _round(game.create_snapshot())
	_dispose(game)
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(snapshot.duplicate(true)), "the lost save loads")
	_assert_true(loaded.ended and loaded.get_resident_by_id(6) == null, "ended, and nobody moved in")
	_assert_equal([loaded.deep_wing_stage, loaded.deep_wing_active, loaded.residents.size()], [0, true, 5], "the stage stays where it was saved")
	_assert_true(loaded.apply_snapshot(_round(loaded.create_snapshot())), "and its re-save loads too")
	_dispose(loaded)


func _refused(base: Dictionary, label: String, mutate: Callable) -> void:
	var snapshot := _round(base)
	mutate.call(snapshot)
	var live := _spawn_game()
	live.begin_shift()
	var before := [live.residents.size(), live.buildings.size(), live.keep_running, live.deep_wing_stage]
	_assert_false(live.apply_snapshot(snapshot), "%s: LOAD refuses it" % label)
	_assert_variants_equal(before, [live.residents.size(), live.buildings.size(), live.keep_running, live.deep_wing_stage], "%s: the live vault is untouched" % label)
	_dispose(live)


func _test_malformed() -> void:
	var game := _opened()
	var done := game.create_snapshot()
	_dispose(game)
	var mid := _funding()
	mid.deep_wing_meals = 12
	mid.deep_wing_salvage = 80
	var active := mid.create_snapshot()
	_dispose(mid)
	var key := VaultGame.DEEP_WING_KEY
	_refused(active, "no keep_running", func(s: Dictionary) -> void: s.erase(VaultGame.KEEP_RUNNING_KEY))
	_refused(active, "Annex not done", func(s: Dictionary) -> void:
		s[VaultGame.ANNEX_KEY]["done"] = false
		s[VaultGame.ANNEX_KEY]["meals"] = 0
		s.erase(VaultGame.MILESTONES_KEY))
	_refused(active, "a sixth key", func(s: Dictionary) -> void: s[key]["extra"] = 0)
	_refused(active, "a missing key", func(s: Dictionary) -> void: s[key].erase("salvage"))
	_refused(active, "a renamed key", func(s: Dictionary) -> void:
		s[key].erase("salvage")
		s[key]["scrap"] = 0)
	_refused(active, "version 2", func(s: Dictionary) -> void: s[key]["version"] = 2)
	_refused(active, "stage 4", func(s: Dictionary) -> void: s[key]["stage"] = 4)
	_refused(done, "stage 4, above this wing's three stages", func(s: Dictionary) -> void: s[key]["stage"] = 4)
	_refused(done, "stage -1", func(s: Dictionary) -> void: s[key]["stage"] = -1)
	_refused(done, "active with stage = stages", func(s: Dictionary) -> void:
		s[key]["stage"] = 3
		s[key]["active"] = true)
	_refused(active, "meals above the quota", func(s: Dictionary) -> void: s[key]["meals"] = 41)
	_refused(active, "salvage above the quota", func(s: Dictionary) -> void: s[key]["salvage"] = 241)
	_refused(active, "negative salvage", func(s: Dictionary) -> void: s[key]["salvage"] = -1)
	_refused(done, "meals while idle", func(s: Dictionary) -> void: s[key]["meals"] = 1)
	_refused(done, "salvage while idle", func(s: Dictionary) -> void: s[key]["salvage"] = 1)
	_refused(active, "active as an integer", func(s: Dictionary) -> void: s[key]["active"] = 1)
	_refused(active, "a fractional stage", func(s: Dictionary) -> void: s[key]["stage"] = 0.5)
	_refused(active, "fractional meals", func(s: Dictionary) -> void: s[key]["meals"] = 12.5)
	_refused(active, "meals as text", func(s: Dictionary) -> void: s[key]["meals"] = "12")
	_refused(active, "the key not a dictionary", func(s: Dictionary) -> void: s[key] = [1, 0, true, 0, 0])
	var live := _spawn_game()
	var valid := live.apply_snapshot(_round(active))
	_assert_true(valid, "control: the unmutated mid-funding save loads")
	_dispose(live)


func _test_crew_cap() -> void:
	var game := _opened()
	var snapshot := game.create_snapshot()
	_dispose(game)
	var live := _spawn_game()
	_assert_true(live.apply_snapshot(_round(snapshot)), "six residents with stage 1 load")
	_dispose(live)
	var key := VaultGame.DEEP_WING_KEY
	_refused(snapshot, "six residents without the key", func(s: Dictionary) -> void: s.erase(key))
	_refused(snapshot, "six residents with a key at stage 0", func(s: Dictionary) -> void:
		s[key]["stage"] = 0
		s[key]["active"] = true)
	_refused(snapshot, "six residents with a malformed key", func(s: Dictionary) -> void: s[key]["version"] = 0)
	_assert_equal(VaultGame.max_crew_with_deep_wing(7, "", 1), 6, "the LOAD cap counts the stage")
	_assert_equal(VaultGame.max_crew_with_deep_wing(7, "", 0), 5, "and is the old cap without one")


func _test_untouched_bytes() -> void:
	var game := _annex_open()
	var snapshot := game.create_snapshot()
	_assert_false(snapshot.has(VaultGame.DEEP_WING_KEY), "an Annex-open save without a begun stage has no key")
	_assert_equal(JSON.stringify(snapshot, "", true).md5_text(), BASE_ANNEX_MD5, "byte-identical to 25da6d9")
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(_round(snapshot)), "a pre-slice keep-running save loads")
	_assert_equal(_deep(loaded), [0, false, 0, 0], "with an idle Deep Wing")
	_assert_false(loaded.create_snapshot().has(VaultGame.DEEP_WING_KEY), "and re-saves without the key")
	game.step_simulation(40.0)
	_assert_equal(JSON.stringify(game.create_snapshot(), "", true).md5_text(), BASE_ANNEX_LATER_MD5, "40 s later still byte-identical to 25da6d9")
	_dispose(loaded)
	_dispose(game)


func _test_max_crew_size() -> void:
	for wing: Array in [[7, "", 5], [3, "", 6], [7, VaultGame.PERK_VOLUNTEER, 6], [3, VaultGame.PERK_VOLUNTEER, 7]]:
		_assert_equal(VaultGame.max_crew_size(wing[0], wing[1]), wing[2], "%02d %s: max_crew_size is start + 1" % [wing[0], wing[1]])


func _test_mid_payoff_reload() -> void:
	# A save written with both quotas met but before the recruit spawned: LOAD pays it once.
	var met := _funding()
	met.deep_wing_meals = 40
	met.deep_wing_salvage = 240
	var met_snapshot := _round(met.create_snapshot())
	_dispose(met)
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(met_snapshot.duplicate(true)), "a quotas-met save loads")
	_assert_equal([loaded.deep_wing_stage, loaded.residents.size()], [1, 6], "the recruit arrives once on LOAD")
	var resaved := _round(loaded.create_snapshot())
	_assert_true(loaded.apply_snapshot(resaved.duplicate(true)), "its re-save loads again")
	_assert_equal([loaded.deep_wing_stage, loaded.residents.size()], [1, 6], "no second recruit")
	_assert_true(loaded.apply_snapshot(met_snapshot.duplicate(true)), "the same quotas-met save loads twice")
	_assert_equal([loaded.deep_wing_stage, loaded.residents.size()], [1, 6], "still one Hale")
	# Idempotency inside reconcile: a quotas-met state with Hale already present advances without spawning.
	loaded.deep_wing_stage = 0
	loaded.deep_wing_active = true
	loaded.deep_wing_meals = 40
	loaded.deep_wing_salvage = 240
	loaded._reconcile_deep_wing()
	_assert_equal([loaded.deep_wing_stage, loaded.residents.size(), loaded.deep_wing_active], [1, 6, false], "an existing id 6 is never spawned twice")
	_dispose(loaded)
