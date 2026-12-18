extends "res://tests/test_charter.gd"

# Reuse the real seeded win, frozen charter and instrumented records store.
const UNLOCK := " · Fabricator unlocked"
const STAR := " · CHARTER STAR"
const RANK13 := "Contracts done · 13 · rank 13 VAULT PRIME ★9"
const BRIDGE := "Next: YOU fit Reclaimer Mk II · THEN use 6 parts"
const MANUAL_HELP := "Select a Reclaimer and fit Mk II for 24 salvage. Then fit Mk III for 6 parts."
const AUTO_HELP := "Select a Reclaimer and fit Mk II for 24 salvage. AUTO-FIT uses 6 parts on the next tick."
const POWER := {
	"text": "Next: YOU power the Fabricator · THEY make parts", "tool": "generator",
	"help": "Place a Charge Node to add 7 power. The Fabricator needs 4.",
}


class CountingSave extends SaveLoad:
	var paths: Array[String] = []

	func save_snapshot(snapshot: Dictionary, path := DEFAULT_PATH) -> Dictionary:
		paths.append(path)
		return super.save_snapshot(snapshot, path)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	for numbers: Array in [[13], [12, 13], [13, 14], [12, 13, 14]]:
		await _run_frame_case("settle and render %s" % str(numbers), _test_chain.bind(numbers))
	for guard: String in ["charted", "disabled", "seed zero", "write failed"]:
		await _run_frame_case("unlock only: " + guard, _test_unlock_only.bind(guard))
	await _run_frame_case("same-day stop preserves rewards, danger and advice", _test_stop)
	_run_case("rollback clears both provisional payoffs", _test_reverted)
	await _run_frame_case("existing rank and flagless cards", _test_existing_rank)
	_run_case("Fabricator power and Charge Node blueprints", _test_power)
	_run_case("bridge gates and mixed Reclaimer tiers", _test_targets)
	await _run_frame_case("dated Next, priority, AUTO-FIT and read-only refresh", _test_bridge)
	_run_case("idle Spend retains its existing action and target", _test_spend)
	_finish_suite("RANK 13 PAYOFF")


func _count_saves(game: VaultGame) -> CountingSave:
	var saves := CountingSave.new()
	game.save_load.free()
	game.add_child(saves)
	game.save_load = saves
	return saves


func _depart(first := 13) -> VaultGame:
	var game := _ranked(first - 1)
	game._record_progress(true)
	_stock(game, 20000, 600)
	_assert_true(game.sign_contract(), "the first contract is paid before departure")
	game.contract_elapsed = VaultGame.contract_duration(first) - 0.05
	_store(game).reset_counts()
	return game


func _check_card(game: VaultGame, report: Dictionary, full: String, short: String) -> void:
	await _layout()
	var orders := game.player_orders
	var rows := orders.away_summary(report)
	var index := rows.find([full, "reward"])
	_assert_true(orders.away_panel.is_visible_in_tree(), "settlement showed WELCOME BACK")
	_assert_true(Rect2(0, 0, 1280, 720).encloses(orders.away_panel.get_global_rect()), "card fits viewport")
	_assert_equal(orders.away_subtitle.text, "You were away " + VaultAway.format_away(report.away_seconds), "no duplicate subtitle payoff")
	_assert_equal(orders.away_lines.size(), 10, "original ten labels")
	var shown := 0
	for label: Label in orders.away_lines:
		if label.is_visible_in_tree():
			shown += 1
	_assert_equal(shown, rows.size(), "each row has one visible label")
	_assert_true(index >= 0 and index < shown, "full contracts row present: %s in %s" % [full, rows])
	if index < 0 or index >= shown:
		return
	var line := orders.away_lines[index]
	var font := line.get_theme_font("font")
	var size := line.get_theme_font_size("font_size")
	var width := font.get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var compact := font.get_string_size(full, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > 466
	_assert_equal(line.text, short if compact else full, "only shorten when the full row cannot fit")
	_assert_equal(line.get_theme_color("font_color"), Color("75d4b4"), "reward colour")
	_assert_true(line.is_visible_in_tree() and line.get_line_count() == 1 and width <= 466, "one physical line (%s px)" % width)
	_assert_true(size >= 13 and size <= 16, "reward font stays readable")
	_assert_true(size == 16 or font.get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size + 1).x > 466, "largest fitting size")
	var base := report.duplicate(true)
	base.erase("charter_star")
	base.erase("fabricator_unlocked_away")
	_assert_equal(VaultAway.summary_lines(report), VaultAway.summary_lines(base), "static summary ignores payoffs")
	if report.stop == "":
		_assert_equal(rows.size(), orders.away_summary(base).size(), "suffixes use the original row")


func _test_chain(numbers: Array) -> void:
	var game := _depart(numbers.front())
	var counter := _store(game)
	var saves := _count_saves(game)
	var ticks := 2
	if numbers.size() > 1:
		for index in 4:
			_add(game, VaultBuilding.Kind.BED)
		for index in 2:
			_add(game, VaultBuilding.Kind.GENERATOR)
		_regrid(game)
		_assert_true(game.set_contract_auto(true), "AUTO-SIGN chains the later contracts")
		for n: int in numbers.slice(1):
			ticks += roundi(VaultGame.contract_duration(n) / VaultGame.SIMULATION_TICK)
	counter.reset_counts()
	saves.paths.clear()
	_assert_true(game.start_away_catchup(ticks, 3600), "replay starts")
	game._run_away_tick()
	_assert_equal(game._away_report.contracts, [numbers.front()], "first completion during replay")
	_assert_equal([game._away_report.charter_star, game._away_report.fabricator_unlocked_away], [false, false], "no provisional announcements")
	_assert_equal([counter.attempts.size(), saves.paths.size()], [0, 0], "no provisional writes")
	while game.away_active():
		game._run_away_tick()
	var report := game._away_report
	_assert_equal(report.contracts, numbers, "all contracts settled in order")
	_assert_equal([report.charter_star, report.fabricator_unlocked_away, game.charter_marks], [true, true, 0], "star and unlock, frozen charter")
	_assert_equal([counter.attempts.size(), counter.written.size()], [1, 1], "single records publication")
	_assert_equal(int(counter.get_record(WING).best_rank), numbers.back(), "published final rank")
	_assert_equal(saves.paths, [game.checkpoint_path, game.save_path], "normal settlement writes only")
	_assert_equal(SaveLoad.SAVE_VERSION, 4, "version stays four")
	for path: String in saves.paths:
		var saved := FileAccess.get_file_as_string(path)
		_assert_false(saved.contains("charter_star") or saved.contains("fabricator_unlocked_away"), "payoffs are transient")
	var rank := int(numbers.back())
	var names := ", ".join(numbers.map(func(n: int) -> String: return str(n)))
	var marks := " · +1 Prime mark" if 12 in numbers else ""
	var short := "%s · rank %d" % [names, rank]
	var full := "Contracts done · %s VAULT PRIME ★%d" % [short, rank - 4]
	await _check_card(game, report, full + marks + UNLOCK + STAR, short + marks + UNLOCK + STAR)
	_dispose(game)


func _test_unlock_only(guard: String) -> void:
	var game := _depart()
	var records := _store(game)
	match guard:
		"charted":
			_assert_true(records.record(WING, true, null, 8, 7, true, 13), "this wing already earned a star")
		"disabled":
			game.records_path = ""
		"seed zero":
			game.wing_seed = 0
		"write failed":
			records.fail_step = "promote"
	records.reset_counts()
	var report := game.run_away_catchup(2)
	_assert_equal([report.contracts, report.charter_star, report.fabricator_unlocked_away], [[13], false, true], guard)
	if guard == "write failed":
		_assert_equal([records.attempts.size(), records.written.size(), int(records.get_record(WING).best_rank)], [1, 0, 12], "failed promotion keeps rank twelve")
	if guard in ["disabled", "seed zero"]:
		_assert_equal(records.attempts.size(), 0, "guarded records never write")
	await _check_card(game, report, RANK13 + UNLOCK, "13 · rank 13" + UNLOCK)
	_dispose(game)


func _test_stop() -> void:
	var game := _depart()
	_assert_true(game.start_away_catchup(4800), "start a capped absence")
	game._run_away_tick()
	game.oxygen_system.oxygen = 30.0
	game._run_away_tick()
	var report := game._away_report
	_assert_equal([report.stop, report.day_from, report.day_to, report.contracts], ["oxygen", 8, 8, [13]], "same-day guard after rank gain")
	await _check_card(game, report, RANK13 + UNLOCK + STAR, "13 · rank 13" + UNLOCK + STAR)
	report.recruits.append("Hale")
	report.reclaimed_salvage = 1
	for flags: Array in [[true, true, UNLOCK + STAR], [true, false, UNLOCK], [false, true, STAR]]:
		report.fabricator_unlocked_away = flags[0]
		report.charter_star = flags[1]
		_assert_equal(game.player_orders.away_summary(report), [
			["Reclaimers earned +1 salvage", "muted"], [RANK13 + flags[2], "reward"],
			["The air ran low on Day 8.", "stop"],
			["Your crew needs you. Check Next.", "stop"], ["No overtime: the crew needed you.", "hint"],
		], "no unrelated arrivals, fact and advice before forfeit")
	_dispose(game)


func _test_reverted() -> void:
	var game := _depart()
	_assert_true(game.start_away_catchup(4), "replay starts")
	game._run_away_tick()
	_assert_equal(game.contracts_done, 13, "provisional completion")
	# Poison both defaults so omitting either rollback reset is observable.
	game._away_report.charter_star = true
	game._away_report.fabricator_unlocked_away = true
	game.residents[0].alive = false
	game._run_away_tick()
	var report := game._away_report
	_assert_equal([report.rolled_back, report.contracts, game.contracts_done], [true, [], 12], "death reverts the contract")
	_assert_equal([report.charter_star, report.fabricator_unlocked_away, _store(game).attempts.size()], [false, false, 0], "no payoffs or publication")
	_assert_equal(game.player_orders.away_summary(report), [["The crew held the vault steady. Nothing changed.", "lead"]], "steady rollback copy")
	_dispose(game)


func _test_existing_rank() -> void:
	var game := _ranked(13, 2)
	_assert_true(game.start_away_catchup(2, 3600), "pre-existing rank thirteen")
	while game.away_active():
		game._run_away_tick()
	var report := game._away_report
	var orders := game.player_orders
	await _layout()
	_assert_equal([report.contracts, report.charter_star, report.fabricator_unlocked_away, game.charter_marks], [[], true, false, 2], "recognition alone, no repeat unlock")
	_assert_equal(orders.away_subtitle.text, "You were away 1h 0m" + STAR, "star alone in subtitle")
	_assert_equal(orders.away_lines[0].text, PlayerOrders.AWAY_STEADY_TEXT, "no payoff row")
	var next := game.run_away_catchup(2)
	_assert_false(next.charter_star or next.fabricator_unlocked_away, "already recognized")
	_assert_equal(orders.away_subtitle.text, "You were away 0m", "subtitle reset")
	var synthetic := VaultAway.empty_report()
	synthetic.contracts.append(13)
	synthetic.charter_star = true
	synthetic.fabricator_unlocked_away = true
	orders._on_away_finished(synthetic)
	var reused := orders.away_lines[1]
	_assert_equal(reused.tooltip_text, RANK13 + UNLOCK + STAR, "full text on shortened line")
	synthetic.erase("charter_star")
	synthetic.erase("fabricator_unlocked_away")
	for days in [0, 2]:
		synthetic.day_to = days
		orders._on_away_finished(synthetic)
		await _layout()
		var line := orders.away_lines[1 if days == 0 else 2]
		_assert_equal([line.text, line.tooltip_text, line.get_theme_font_size("font_size")], [RANK13, "", 16], "legacy synthetic reward")
		_assert_equal(reused.tooltip_text, "", "reused label loses stale tooltip")
	_dispose(game)


func _dated_vault() -> VaultGame:
	var game := _ranked(13)
	game.prime_expansion = 3
	game.prime_broker = 3
	game.milestone_claimed_ids.assign(["comforts", "fed", "steady"])
	game._refresh_milestone_status()
	_assert_equal(game.milestone_status().next_id, "day20", "dated goal active")
	for i in 6:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for i in game.reclaimer_cap():
		_reclaimer(game)
	_regrid(game)
	_assert_false(game.power_grid.brownout_active, "all Reclaimers online")
	game.player_orders.clear_survival_tips()
	game.food_system.salvage = 60
	return game


func _bridge_step(auto: bool) -> Dictionary:
	return {"text": BRIDGE, "tool": "select", "help": AUTO_HELP if auto else MANUAL_HELP}


func _test_power() -> void:
	var game := _dated_vault()
	var orders := game.player_orders
	for i in game.power_grid.supply - game.power_grid.demand:
		_add(game, VaultBuilding.Kind.LAMP)
	var fab := _add(game, VaultBuilding.Kind.FABRICATOR)
	_regrid(game)
	_assert_equal(game.power_grid.shed_count, 1, "only one fixture shed")
	_assert_true(game.power_grid.is_building_shed(fab.building_id), "Fabricator is the brownout")
	_assert_equal(orders.keep_running_default_step(), POWER, "power text, tool and draw")
	orders.refresh()
	_assert_equal(orders._displayed_next_step, POWER, "live Next highlights Charge Node")
	game.fabricator_parts = 6
	_assert_equal(orders.keep_running_default_step(), _bridge_step(false), "usable parts before power")
	game.fabricator_parts = 0
	_assert_true(game.place_blueprint(VaultBuilding.Kind.GENERATOR, _cell(game)), "queue Charge Node")
	var node: VaultBuilding = game.buildings.back()
	node.is_emergency_core = true
	_assert_equal(orders._fabricator_next_step(), POWER, "an unfinished core is not a player blueprint")
	node.is_emergency_core = false
	_assert_equal(orders.keep_running_default_step(), {
		"text": "Next: YOU leave Haul + Craft on · THEY finish the Charge Node", "tool": "select",
		"help": "Keep Haul + Craft above OFF so crew supply and finish the Charge Node blueprint.",
	}, "funded blueprint")
	game.map_grid.dig_marks.clear()
	game.food_system.salvage = 0
	_assert_equal(orders.keep_running_default_step(), {
		"text": "Next: YOU mark 6 rock [E] · THEY fund the Charge Node", "tool": "dig",
		"help": "The Charge Node blueprint is 18 salvage short. Each dug rock tile yields 3 salvage once hauled.",
	}, "unfunded blueprint")
	fab.manually_disabled = true
	_regrid(game)
	_assert_equal(orders._fabricator_next_step(), {}, "no power nag when disabled")
	fab.manually_disabled = false
	node.complete = true
	_regrid(game)
	_assert_true(fab.powered, "finished Charge Node restores power")
	_assert_equal(orders._fabricator_next_step(), {}, "no nag when powered")
	_dispose(game)


func _test_targets() -> void:
	var game := _ranked(13)
	var orders := game.player_orders
	var first := _reclaimer(game)
	var second := _reclaimer(game)
	_regrid(game)
	game.fabricator_parts = 6
	game.food_system.salvage = 24
	game.contracts_done = 12
	_assert_equal(orders._fabricator_next_step(), {}, "rank gate")
	game.contracts_done = 13
	game.fabricator_parts = 5
	_assert_equal(orders._fabricator_next_step(), {}, "five parts")
	game.fabricator_parts = 6
	game.food_system.salvage = 23
	_assert_equal(orders._fabricator_next_step(), {}, "one salvage short")
	game.food_system.salvage = 24
	_assert_equal(orders._fabricator_next_step(), _bridge_step(false), "exact resources")
	_assert_equal(orders.reclaimer_next_step().tool, "reclaim", "necessary Reclaimer work first")
	_assert_true(game.place_blueprint(VaultBuilding.Kind.BED, _cell(game)), "reserve eight salvage")
	game.food_system.salvage = 31
	_assert_equal(game.food_plan_spendable(), 23, "stock includes committed salvage")
	_assert_equal(orders._fabricator_next_step(), {}, "blueprint reserve respected")
	game.food_system.salvage += 1
	_assert_equal(orders._fabricator_next_step(), _bridge_step(false), "24 free after reserve")
	for building: VaultBuilding in game.buildings:
		if building.kind == AR:
			building.manually_disabled = true
	_regrid(game)
	_assert_equal(orders._fabricator_next_step(), {}, "air gate blocks an otherwise affordable fit")
	for building: VaultBuilding in game.buildings:
		if building.kind == AR:
			building.manually_disabled = false
	_regrid(game)
	for pair: Array in [[1, 2], [2, 1]]:
		first.upgrade_tier = pair[0]
		second.upgrade_tier = pair[1]
		game.fabricator_auto = false
		_assert_equal(orders._fabricator_next_step(), {"text": PlayerOrders.FABRICATOR_NEXT.fit, "tool": "select"}, "manual Mk III for %s" % str(pair))
		game.fabricator_auto = true
		_assert_equal(orders._fabricator_next_step(), {}, "AUTO-FIT already has a target")
	first.upgrade_tier = 3
	second.upgrade_tier = 3
	_assert_equal(orders._fabricator_next_step(), {}, "all Mk III")
	first.upgrade_tier = 1
	_assert_equal(orders._fabricator_next_step(), _bridge_step(true), "Mk III is not a Mk II")
	second.upgrade_tier = 2
	second.complete = false
	_assert_equal(orders._fabricator_next_step(), _bridge_step(true), "unfinished Mk II does not mask Mk I")
	second.complete = true
	second.is_emergency_core = true
	_assert_equal(orders._fabricator_next_step(), _bridge_step(true), "core Mk II does not mask Mk I")
	second.upgrade_tier = 1
	first.complete = false
	_assert_equal(orders._fabricator_next_step(), {}, "unfinished and core Mk I are ineligible")
	_dispose(game)


func _test_bridge() -> void:
	var game := _dated_vault()
	var orders := game.player_orders
	game.fabricator_parts = 6
	game.prime_broker = 2
	_assert_equal(orders.keep_running_default_step().text, PlayerOrders.PRIME_WORKS_TEXT.next, "spendable Prime mark leads")
	game.prime_broker = 3
	var summary := orders.objective_label.get_parent()
	var rail := summary.get_parent()
	var rows := summary.get_children()
	var children := rail.get_children()
	_assert_equal([rows.size(), children.size()], [12, 2], "original summary and rail counts")
	var records := _store(game)
	records.reset_counts()
	var saves := _count_saves(game)
	for auto: bool in [false, true]:
		game.fabricator_auto = auto
		game.fabricator_parts = 6 if not auto else 12
		var expected := _bridge_step(auto)
		_assert_equal(orders.reclaimer_next_step(), expected, "bridge before affordable Fabricator placement")
		_assert_equal(orders.keep_running_default_step(), expected, "dated goal yields to the bridge")
		for refresh in 5:
			orders.refresh()
			_assert_equal(orders._displayed_next_step, expected, "live step with mode-specific help")
		await _layout()
		_assert_equal(orders.objective_label.text, BRIDGE, "bridge on the rail")
		_assert_true(orders.objective_label.get_line_count() <= 2, "Next fits")
		_assert_equal([summary.get_children(), rail.get_children()], [rows, children], "rail unchanged")
	var fab := _add(game, VaultBuilding.Kind.FABRICATOR)
	fab.manually_disabled = true
	_regrid(game)
	_assert_equal(orders.keep_running_default_step(), _bridge_step(true), "manual disable preserves stored parts")
	for building: VaultBuilding in game.buildings:
		if building.kind == VaultBuilding.Kind.GROW_TRAY:
			building.manually_disabled = true
	_regrid(game)
	_assert_equal(_next(game), "Next: YOU enable a Grow Tray · THEY grow", "life support still leads")
	_assert_equal([saves.paths, records.attempts.size()], [[], 0], "refresh saves nothing")
	_dispose(game)


func _test_spend() -> void:
	var game := _dated_vault()
	var orders := game.player_orders
	for building: VaultBuilding in game.buildings:
		if building.kind != RK and building.can_take_upgrade():
			building.upgrade_tier = 2
	_regrid(game)
	var target := orders._upgrade_offer_target()
	_assert_true(target != null and target.kind == RK, "idle Spend targets a Reclaimer")
	var resident := game.residents[0]
	resident.state = "Idle"
	orders._idle_crew_since[resident.get_instance_id()] = 0.0
	var step := {"text": "Next: YOU keep the vault running", "tool": "select"}
	game.fabricator_parts = 5
	var expected := orders._choose_salvage_next_step(step.duplicate())
	_assert_equal([expected.get("action"), expected.text, expected.tool], ["spend", "Next: YOU spend 24: fit Reclaimer Mk II", "select"], "baseline idle Spend")
	game.fabricator_parts = 6
	for auto: bool in [false, true]:
		game.fabricator_auto = auto
		expected.help = AUTO_HELP if auto else MANUAL_HELP
		_assert_equal(orders._choose_salvage_next_step(step.duplicate()), expected, "only the help changes")
		_assert_equal(orders._upgrade_offer_target(), target, "same target")
	_dispose(game)
