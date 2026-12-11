extends "res://tests/fabricator_base.gd"

# The Fabricator in the away replay: live and replay agree for the same ticks, the report counts
# parts and both card branches name them, a danger stop keeps them, a rollback restores parts, batch,
# tiers and salvage and clears the counter, nothing fits while away, and away credit is unchanged.

const TWELVE_DAYS := 4800


func _vault(reclaimers := 3) -> VaultGame:
	var game := _fab_vault(13)
	for index in 4:
		_add(game, VaultBuilding.Kind.BED)
	for index in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for kind: int in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	_fabricator(game)
	for index in reclaimers:
		_mk2(game)
	_regrid(game)
	_calm(game)
	_stock(game, 3000, 600)
	game.food_system.raw_food = 100
	return game


func _run() -> void:
	_run_case("the report line and its count", _test_line)
	_run_case("live ticks and the replay give the same parts, batch, tiers and stock", _test_live_vs_replay)
	_run_case("a real replay makes parts; the normal card names them", _test_replay)
	_run_case("a short absence names its parts on the short card", _test_short)
	_run_case("a danger stop keeps the parts made before it", _test_danger_stop)
	_run_case("a rollback restores parts, batch, tiers and salvage and clears the counter", _test_rollback)
	_run_case("away credit is unchanged by the Fabricator", _test_credit)
	_finish_suite("FABRICATOR AWAY")


func _summary(report: Dictionary) -> String:
	return " ".join(VaultAway.summary_lines(report))


func _card_row(game: VaultGame, report: Dictionary, text: String) -> String:
	for row: Array in game.player_orders.away_summary(report):
		if str(row[0]) == text:
			return str(row[1])
	return ""


func _state(game: VaultGame) -> Array:
	var tiers: Array = []
	for building: VaultBuilding in game.buildings:
		tiers.append([building.building_id, building.upgrade_tier, snappedf(building.production_progress, 0.001)])
	return [_fab_state(game), tiers, game.food_system.salvage, game.food_system.meals]


func _test_line() -> void:
	var report := VaultAway.empty_report()
	_assert_equal(int(report.fabricated_parts), 0, "the empty report counts 0")
	_assert_equal(VaultAway.fabricator_line(5), "Fabricator made +5 parts", "+5 parts")
	_assert_equal(VaultAway.fabricator_line(1), "Fabricator made +1 part", "+1 part")
	report.day_from = 20
	report.day_to = 22
	_assert_false(_summary(report).contains("Fabricator"), "no line at 0")
	report.fabricated_parts = 4
	_assert_true(_summary(report).contains("Fabricator made +4 parts"), "the summary names +4")


func _test_live_vs_replay() -> void:
	var live := _vault()
	var away := _vault()
	var ticks := 3000
	live.user_paused = false
	for tick in ticks:
		live._simulation_step(VaultGame.SIMULATION_TICK)
	var report := away.run_away_catchup(ticks)
	_assert_equal(int(report.ran_ticks), ticks, "the replay ran every tick")
	_assert_variants_equal(_state(away), _state(live), "parts, batch, tiers and stock match")
	_assert_true(live.fabricator_parts >= 9, "the live vault made parts (%d)" % live.fabricator_parts)
	_assert_equal(int(report.fabricated_parts), away.fabricator_parts, "the report counts every part made")
	_dispose(live)
	_dispose(away)


func _test_replay() -> void:
	var game := _vault()
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_false(report.rolled_back, "nothing rolled back")
	_assert_equal(str(report.stop), "", "no danger stop")
	_assert_equal(game.fabricator_parts, 12, "the store filled to 12 in 480 s")
	_assert_equal(int(report.fabricated_parts), 12, "the report counts 12")
	_assert_equal(game.fabricator_mk3_count(), 0, "nothing was fitted")
	_assert_true(_summary(report).contains("Fabricator made +12 parts"), "the summary: %s" % str(VaultAway.summary_lines(report)))
	_assert_true(int(report.day_to) > int(report.day_from), "fixture: the normal card (days passed)")
	_assert_equal(_card_row(game, report, "Fabricator made +12 parts"), "muted", "the normal card shows it")
	_dispose(game)


func _test_short() -> void:
	var game := _vault()
	game.keep_running_seconds = floorf(game.keep_running_seconds / DayCycle.SECONDS_PER_DAY) * DayCycle.SECONDS_PER_DAY + 1.0
	game.fabricator_batch_left = 5.0
	game.fabricator_parts = 2
	# Parts are the only gain: the Reclaimers stand idle while the paid batch finishes.
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			building.manually_disabled = true
	game.power_grid.recalculate(game.buildings)
	var report := game.run_away_catchup(100)
	_assert_equal(int(report.day_to), int(report.day_from), "fixture: under a day")
	_assert_equal(int(report.reclaimed_salvage), 0, "fixture: no Reclaimer income")
	_assert_true((report.get("recruits", []) as Array).is_empty() and (report.get("contracts", []) as Array).is_empty(), "fixture: no recruit or contract")
	_assert_equal([int(report.fabricated_parts), game.fabricator_parts], [1, 3], "one part made away")
	var rows: Array = game.player_orders.away_summary(report)
	_assert_equal(str(rows[0][0]), game.player_orders.AWAY_STEADY_EARNED_TEXT, "the short card leads with the steady-earned line")
	_assert_equal(_card_row(game, report, "Fabricator made +1 part"), "muted", "the short card names the part: %s" % str(rows))
	_dispose(game)


func _starve(game: VaultGame, crew_food: float) -> void:
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
			game.buildings.erase(building)
			building.free()
	for kind: int in [VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		if kind in VaultGame.COOK_AUTO_CHAIN:
			game.cook_auto_vetoed[kind] = true
	game.job_system.rebuild_from_state()
	game.power_grid.recalculate(game.buildings)
	game.food_system.meals = 0
	game.food_system.raw_food = 0
	for resident: VaultResident in game.residents:
		resident.needs.food = crew_food


func _test_danger_stop() -> void:
	var game := _vault()
	game.fabricator_batch_left = 2.0
	_starve(game, 24.0)
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal(str(report.stop), "food", "a hungry crew calls the player back")
	_assert_false(report.rolled_back, "before anyone dies")
	_assert_true(int(report.fabricated_parts) >= 1, "parts were made first (%d)" % int(report.fabricated_parts))
	_assert_equal(game.fabricator_parts, int(report.fabricated_parts), "and are kept")
	var line := VaultAway.fabricator_line(int(report.fabricated_parts))
	_assert_equal(_card_row(game, report, line), "muted", "the stop card names the parts")
	_dispose(game)
	# The same stop inside one day: the card still names the parts.
	var short := _vault()
	short.keep_running_seconds = floorf(short.keep_running_seconds / DayCycle.SECONDS_PER_DAY) * DayCycle.SECONDS_PER_DAY + 1.0
	short.fabricator_batch_left = 2.0
	_starve(short, 24.0)
	var short_report := short.run_away_catchup(TWELVE_DAYS)
	_assert_equal(str(short_report.stop), "food", "same day: the crew calls the player back")
	_assert_equal(int(short_report.day_to), int(short_report.day_from), "fixture: the stop lands on the first day")
	_assert_true(int(short_report.fabricated_parts) >= 1, "same day: parts were made first (%d)" % int(short_report.fabricated_parts))
	_assert_equal(_card_row(short, short_report, VaultAway.fabricator_line(int(short_report.fabricated_parts))), "muted", "the same-day stop card names the parts: %s" % str(short.player_orders.away_summary(short_report)))
	_dispose(short)


func _test_rollback() -> void:
	var game := _vault()
	game.fabricator_parts = 6
	game.fabricator_batch_left = 17.7
	var before := _state(game)
	var seen: Array = []
	game.away_progress.connect(func(_ran: int, _credited: int, _day: int) -> void:
		if seen.is_empty() and game.away_active() and game.fabricator_parts >= 8:
			seen.append(game.fabricator_parts)
			# Tiers are snapshot state: a change inside the replay must roll back too.
			for building: VaultBuilding in game.buildings:
				if building.kind == RK:
					building.upgrade_tier = VaultGame.RECLAIMER_TIER_MK3
					break
			game.residents[0].alive = false)
	var report := game.run_away_catchup(TWELVE_DAYS)
	_assert_equal(seen.size(), 1, "fixture: parts were made before the death")
	_assert_true(report.rolled_back, "a death rolls the replay back")
	_assert_variants_equal(_state(game), before, "parts, batch, tiers and salvage restored exactly")
	_assert_equal(int(report.fabricated_parts), 0, "the counter is cleared")
	for text: String in VaultAway.summary_lines(report):
		_assert_false(text.contains("Fabricator"), "no Fabricator line after a rollback: %s" % text)
	for row: Array in game.player_orders.away_summary(report):
		_assert_false(str(row[0]).contains("Fabricator"), "no Fabricator row on the card after a rollback")
	_dispose(game)


func _test_credit() -> void:
	var control := _prime(13)
	var game := _vault()
	for row: Array in [[100, 10], [5000, 3600], [4800, 90000]]:
		_assert_true(control.start_away_catchup(int(row[0]), int(row[1])), "control starts")
		_assert_true(game.start_away_catchup(int(row[0]), int(row[1])), "Fabricator vault starts")
		_assert_equal([int(game._away_report.credited_ticks), bool(game._away_report.capped)], [int(control._away_report.credited_ticks), bool(control._away_report.capped)], "credit for %d ticks / %d s is unchanged" % [int(row[0]), int(row[1])])
		for runner: VaultGame in [control, game]:
			runner._finish_away_catchup()
			runner.apply_snapshot(runner._away_backup)
	_dispose(control)
	_dispose(game)
