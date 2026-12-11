extends "res://tests/fabricator_base.gd"

# FABRICATOR (kind 10) at contract rank 13: unlock, one per vault with blueprints counted, 60 salvage /
# 4 power, 15 salvage paid once per 30 s batch above a 64 reserve of spendable salvage, pauses without
# power, a 12-part store that also stops at the parts every remaining fit needs, removal refunds, and
# its tick runs before AUTO-SIGN.


func _run() -> void:
	_run_case("unlocks at rank 13, not 12: tool, placement and help", _test_unlock)
	_run_case("one Fabricator per vault, blueprints included", _test_cap)
	_run_case("kind 10: 60 salvage, 4 power, OPTIONAL, built by the crew's supply path", _test_kind)
	_run_case("a batch takes 15 once at its start; parts at exactly 300 and 1,800 ticks", _test_batch)
	_run_case("reserve: spendable 79 starts, 78 waits; queued builds are respected", _test_reserve)
	_run_case("a paid batch finishes even when salvage drops", _test_paid_finishes)
	_run_case("unpowered or disabled pauses a batch with its time kept", _test_pause)
	_run_case("the store stops at 12", _test_store_cap)
	_run_case("production stops once parts cover every remaining fit", _test_parts_needed)
	_run_case("removal refunds 30 (+15 for a paid batch), clears the batch, keeps parts", _test_removal)
	_run_case("the Fabricator ticks before AUTO-SIGN in the same tick", _test_before_auto_sign)
	_finish_suite("FABRICATOR")


func _test_unlock() -> void:
	for done: int in [12, 13]:
		var game := _fab_vault(done, 500)
		var open := done >= 13
		_assert_equal(game.fabricator_unlocked(), open, "done %d: unlocked %s" % [done, str(open)])
		game.set_tool("fab")
		_assert_equal(game.active_tool, "fab" if open else "select", "done %d: the fab tool" % done)
		var placed := game.place_blueprint(FB, _cell(game))
		_assert_equal(placed, open, "done %d: placement" % done)
		if not open:
			_assert_equal(game.status_message, "The Fabricator opens at contract rank 13.", "done 12: the refusal names rank 13")
			_assert_equal(game.get_fabricator(), null, "done 12: nothing placed")
		_dispose(game)
	var ended := _fab_vault(13)
	ended.ended = true
	_assert_false(ended.fabricator_unlocked(), "an ended vault is not unlocked")
	_dispose(ended)
	var game := _fab_vault(13)
	_assert_true(game._tool_help("fab").begins_with("FABRICATOR: turns 15 spare salvage into 1 part every 30 s"), "the tool help: %s" % game._tool_help("fab"))
	_assert_equal(VaultGame.BUILD_KIND_BY_TOOL.get("fab"), FB, "the tool builds a Fabricator")
	_dispose(game)


func _test_cap() -> void:
	var game := _fab_vault(13, 500)
	_assert_true(game.place_blueprint(FB, _cell(game)), "the first blueprint places")
	_assert_false(game.place_blueprint(FB, _cell(game)), "a second blueprint is refused while the first is unbuilt")
	_assert_equal(game.status_message, "The vault holds one Fabricator (blueprints count).", "the cap refusal")
	_assert_equal(_count_kind(game, FB), 1, "one Fabricator")
	_dispose(game)
	var built := _fab_vault(13, 500)
	_fabricator(built)
	_assert_false(built.place_blueprint(FB, _cell(built)), "a second is refused beside a complete one")
	_dispose(built)


func _test_kind() -> void:
	_assert_equal(int(FB), 10, "FABRICATOR is kind 10")
	_assert_equal(int(VaultBuilding.Kind.RECLAIMER), 9, "RECLAIMER stays 9")
	_assert_equal(int(VaultBuilding.COSTS[FB]), 60, "costs 60 salvage")
	_assert_equal(int(VaultBuilding.POWER_DEMAND[FB]), 4, "draws 4 power")
	_assert_equal(VaultBuilding.get_default_power_priority(FB), VaultBuilding.PowerPriority.OPTIONAL, "OPTIONAL")
	var game := _fab_vault(13, 500)
	var before := game.queued_build_commitment()
	_assert_true(game.place_blueprint(FB, _cell(game)), "places")
	_assert_equal(game.status_message, "Fabricator blueprint placed (60 salvage).", "the placement status")
	_assert_equal(game.queued_build_commitment() - before, 60, "the blueprint holds 60 salvage of stock")
	_assert_equal(game.food_system.salvage, 500, "placing debits nothing yet")
	var fab := game.get_fabricator()
	_assert_true(fab != null and fab.needs_supply(), "the crew's generic supply path delivers it")
	fab.delivered = fab.get_cost()
	fab.apply_build_work(100.0)
	_assert_true(fab.complete, "it builds")
	_regrid(game)
	_assert_true(fab.powered, "and powers")
	_assert_equal(fab.get_display_name(), "Fabricator", "named Fabricator")
	_assert_equal(fab.get_deconstruct_refund(), 30, "half its cost back")
	_dispose(game)


func _test_batch() -> void:
	var game := _fab_vault(13, 1000)
	_fabricator(game)
	_mk2(game)
	_fab_ticks(game, 1)
	_assert_equal(game.food_system.salvage, 985, "the first tick pays 15")
	_assert_equal(_fab_state(game), [0, 30.0], "and starts a 30 s batch")
	_fab_ticks(game, 299)
	_assert_equal(game.fabricator_parts, 0, "no part after 299 more ticks")
	_assert_equal(game.food_system.salvage, 985, "and no second charge")
	_fab_ticks(game, 1)
	_assert_equal(game.fabricator_parts, 1, "the first part lands exactly 300 ticks after its batch started")
	_assert_equal(game.food_system.salvage, 970, "the next batch starts in the same tick")
	_fab_ticks(game, 1500)
	_assert_equal(game.fabricator_parts, 6, "six parts 1,800 ticks after the first batch started")
	_assert_equal(game.food_system.salvage, 910, "exactly 90 salvage for six parts")
	_assert_equal(_fab_state(game), [6, 0.0], "one Mk II needs six: nothing more starts")
	_fab_ticks(game, 600)
	_assert_equal([game.fabricator_parts, game.food_system.salvage], [6, 910], "it idles")
	_assert_equal(game.fabricator_state_text(), "PARTS COVER EVERY FIT", "and says so")
	_dispose(game)


func _test_reserve() -> void:
	for row: Array in [[79, true], [78, false], [200, true]]:
		var game := _fab_vault(13, int(row[0]))
		_fabricator(game)
		_mk2(game)
		_fab_ticks(game, 1)
		_assert_equal(game.fabricator_batch_left > 0.0, bool(row[1]), "salvage %d: starts %s" % [int(row[0]), str(row[1])])
		_assert_equal(game.food_system.salvage, int(row[0]) - (15 if bool(row[1]) else 0), "salvage %d: debit" % int(row[0]))
		if not bool(row[1]):
			_assert_equal(game.fabricator_state_text(), "Waiting: needs 79 free salvage", "the wait line")
		_dispose(game)
	# A 20-salvage Reclaimer blueprint holds stock: 99 raw (79 spendable) starts, 98 raw (78) waits.
	for row: Array in [[99, true], [98, false]]:
		var queued := _fab_vault(13, int(row[0]))
		_fabricator(queued)
		_mk2(queued)
		_assert_true(queued.place_blueprint(RK, _cell(queued)), "fixture: a Reclaimer blueprint holds 20")
		_assert_equal(queued.food_plan_spendable(), int(row[0]) - 20, "fixture: spendable %d" % (int(row[0]) - 20))
		_fab_ticks(queued, 1)
		_assert_equal(queued.fabricator_batch_left > 0.0, bool(row[1]), "raw %d / spendable %d: starts %s" % [int(row[0]), int(row[0]) - 20, str(row[1])])
		_dispose(queued)


func _test_paid_finishes() -> void:
	var game := _fab_vault(13, 79)
	_fabricator(game)
	_mk2(game)
	_fab_ticks(game, 1)
	_assert_equal(game.food_system.salvage, 64, "paid down to the reserve")
	game.food_system.salvage = 0
	_fab_ticks(game, 300)
	_assert_equal(_fab_state(game), [1, 0.0], "the paid batch still makes its part")
	_assert_equal(game.food_system.salvage, 0, "and no new batch starts")
	_dispose(game)


func _test_pause() -> void:
	var game := _fab_vault(13, 1000)
	var fab := _fabricator(game)
	_mk2(game)
	_fab_ticks(game, 101)
	_assert_equal(_fab_state(game), [0, 20.0], "10 s into the batch")
	fab.manually_disabled = true
	_regrid(game)
	_fab_ticks(game, 400)
	_assert_equal(_fab_state(game), [0, 20.0], "disabled: the batch pauses")
	_assert_equal(game.food_system.salvage, 985, "disabled: nothing new is paid")
	_assert_equal(game.fabricator_state_text(), "Unpowered: part paused at 0:20", "the paused line")
	fab.manually_disabled = false
	_regrid(game)
	fab.powered = false
	_fab_ticks(game, 400)
	_assert_equal(_fab_state(game), [0, 20.0], "unpowered: the batch pauses")
	_regrid(game)
	_assert_true(fab.powered, "fixture: power is back")
	_assert_equal(game.fabricator_state_text(), "Making part · 0:20 left", "the running line")
	_fab_ticks(game, 199)
	_assert_equal(game.fabricator_parts, 0, "time was kept: not yet")
	_fab_ticks(game, 1)
	_assert_equal(game.fabricator_parts, 1, "the part lands after the kept 20 s")
	_dispose(game)
	var idle := _fab_vault(13, 1000)
	var off := _fabricator(idle)
	_mk2(idle)
	off.manually_disabled = true
	_regrid(idle)
	_fab_ticks(idle, 50)
	_assert_equal([idle.fabricator_batch_left, idle.food_system.salvage], [0.0, 1000], "a disabled Fabricator never starts a batch")
	_dispose(idle)


func _test_store_cap() -> void:
	var game := _fab_vault(13, 1000)
	_fabricator(game)
	for index in 3:
		_mk2(game)
	game.fabricator_parts = 12
	_fab_ticks(game, 10)
	_assert_equal([game.fabricator_batch_left, game.food_system.salvage], [0.0, 1000], "a full store starts nothing")
	_assert_equal(game.fabricator_state_text(), "FULL 12/12", "FULL 12/12")
	game.fabricator_parts = 11
	_fab_ticks(game, 1)
	_assert_equal(game.food_system.salvage, 985, "11 parts: a batch starts")
	_fab_ticks(game, 300)
	_assert_equal(_fab_state(game), [12, 0.0], "it makes the 12th and stops")
	_assert_equal(game.food_system.salvage, 985, "with no 13th batch")
	_dispose(game)


func _test_parts_needed() -> void:
	var game := _fab_vault(13, 1000)
	_fabricator(game)
	_assert_equal(game.fabricator_parts_needed(), 0, "no Reclaimer: nothing needed")
	_fab_ticks(game, 5)
	_assert_equal(game.food_system.salvage, 1000, "so nothing starts")
	_assert_equal(game.fabricator_state_text(), "ALL RECLAIMERS FITTED", "ALL RECLAIMERS FITTED")
	_reclaimer(game)
	_mk2(game)
	_mk3(game)
	_reclaimer(game, false)
	_regrid(game)
	_assert_equal(game.fabricator_parts_needed(), 18, "Mk I, Mk II and a blueprint count; Mk III and empty slots do not")
	_assert_true(game.reclaimer_cap() > game.get_reclaimer_count(), "fixture: there are empty slots")
	game.fabricator_parts = 11
	_fab_ticks(game, 1)
	_assert_true(game.fabricator_batch_left > 0.0, "11 < 12 cap and < 18 needed: starts")
	game.fabricator_batch_left = 0.0
	var mk1 := game.buildings.filter(func(b: VaultBuilding) -> bool: return b.kind == RK and b.upgrade_tier == 1 and b.complete)
	for building: VaultBuilding in mk1:
		building.upgrade_tier = VaultGame.RECLAIMER_TIER_MK3
	_assert_equal(game.fabricator_parts_needed(), 12, "fixture: two left to fit")
	_fab_ticks(game, 1)
	_assert_true(game.fabricator_batch_left > 0.0, "11 < 12 needed: starts")
	game.fabricator_batch_left = 0.0
	game.fabricator_parts = 6
	for building: VaultBuilding in game.buildings:
		if building.kind == RK and not building.complete:
			game.buildings.erase(building)
			building.free()
			break
	_assert_equal(game.fabricator_parts_needed(), 6, "fixture: one Mk II left")
	var salvage := game.food_system.salvage
	_fab_ticks(game, 5)
	_assert_equal([game.fabricator_batch_left, game.food_system.salvage], [0.0, salvage], "6 parts cover the one fit left: nothing starts")
	_dispose(game)


func _test_removal() -> void:
	var game := _fab_vault(13, 1000)
	var fab := _fabricator(game)
	_mk2(game)
	_mk2(game)
	_fab_ticks(game, 301 + 100)
	_assert_equal(_fab_state(game), [1, 20.0], "one part made and a paid batch running")
	var salvage := game.food_system.salvage
	var old_id := fab.building_id
	_assert_true(game.deconstruct_building(fab.building_id), "deconstructs")
	_assert_equal(game.food_system.salvage - salvage, 45, "30 back plus the unfinished batch's 15, once")
	_assert_equal(_fab_state(game), [1, 0.0], "the batch is cleared; the part stays")
	_assert_equal(game.status_message, "Fabricator deconstructed; 45 salvage recovered.", "the status")
	var next := _fabricator(game)
	_fab_ticks(game, 1)
	_assert_equal(game.food_system.salvage, salvage + 45 - 15, "a new Fabricator pays for its own batch (no free timer)")
	_assert_true(next.building_id != old_id, "fixture: a new machine")
	_dispose(game)
	var idle := _fab_vault(13, 1000)
	var bare := _fabricator(idle)
	var before := idle.food_system.salvage
	_assert_true(idle.deconstruct_building(bare.building_id), "an idle Fabricator deconstructs")
	_assert_equal(idle.food_system.salvage - before, 30, "30 back without a batch")
	_dispose(idle)


func _test_before_auto_sign() -> void:
	for disabled: bool in [false, true]:
		var game := _fab_vault(13)
		var fab := _fabricator(game)
		_mk2(game)
		fab.manually_disabled = disabled
		_regrid(game)
		_signable_now(game)
		var price := game.contract_price(game.contract_number())
		game.food_system.salvage = price + VaultGame.CONTRACT_SALVAGE_FLOOR + 14
		_assert_true(game.set_contract_auto(true), "fixture: AUTO-SIGN on")
		game._advance_keep_running(0.1)
		if disabled:
			_assert_true(game.contract_active, "disabled Fabricator: AUTO-SIGN signs")
			_assert_equal(game.fabricator_batch_left, 0.0, "and no batch")
		else:
			_assert_true(game.fabricator_batch_left > 0.0, "the Fabricator took its batch first")
			_assert_false(game.contract_active, "so AUTO-SIGN waits for 14 more salvage")
			_assert_equal(game.food_system.salvage, price + VaultGame.CONTRACT_SALVAGE_FLOOR - 1, "15 left the stock")
		_dispose(game)
