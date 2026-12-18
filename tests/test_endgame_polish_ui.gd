extends "res://tests/fabricator_base.gd"

# ENDGAME POLISH UI at 1280x720 (slice 8): WELCOME BACK spend note, folded fits, the same-day danger
# card and a maximal report inside 10 labels x 466 px; the contract Next names the first real blocker
# with a meals bar; the AUTO-FIT MK III toggle on the Fabricator's upgrade row, Next skipping only the
# fit step, and the Mk III title revealed in the rail after a fit (never before rank 13).

const CONTENT_WIDTH := 466.0


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("away_same_day_and_maximal_report", _test_away_card)
	await _run_frame_case("contract_next_names_first_actual_blocker", _test_contract_blockers)
	await _run_frame_case("auto_toggle_next_and_inspector_reveal", _test_toggle_next_reveal)
	_finish_suite("ENDGAME POLISH UI")


func _report(overrides: Dictionary) -> Dictionary:
	var report := VaultAway.empty_report()
	report.merge({"away_seconds": 7200, "credited_ticks": 4800, "ran_ticks": 4800, "day_from": 30, "day_to": 32, "all_steady": true}, true)
	report.merge(overrides, true)
	return report


func _rows(game: VaultGame, report: Dictionary) -> Array:
	return game.player_orders.away_summary(report)


func _row(game: VaultGame, report: Dictionary, text: String) -> String:
	for row: Array in _rows(game, report):
		if str(row[0]) == text:
			return str(row[1])
	return ""


func _texts(game: VaultGame, report: Dictionary) -> Array:
	var texts: Array = []
	for row: Array in _rows(game, report):
		texts.append(str(row[0]))
	return texts


func _test_away_card() -> void:
	var game := _fab_vault(13)
	var orders := game.player_orders
	# The spend note: neutral on the same row when real debits cover the drop.
	_assert_equal(_row(game, _report({"salvage_delta": -1262, "contract_salvage": 1400}), "-1262 salvage · 1400 spent on contracts"), "muted", "contracts: neutral spend note")
	_assert_equal(_row(game, _report({"salvage_delta": -30, "fabricator_salvage": 45}), "-30 salvage · 45 spent on parts"), "muted", "parts only")
	_assert_equal(_row(game, _report({"salvage_delta": -1262, "contract_salvage": 1400, "fabricator_salvage": 60}), "-1262 salvage · 1460 spent on contracts and parts"), "muted", "both")
	_assert_equal(_row(game, _report({"salvage_delta": -1262, "contract_salvage": 1000}), "-1262 salvage"), "loss", "spend short of the drop: today's loss row")
	_assert_equal(_row(game, _report({"meals_delta": -5, "salvage_delta": -1262, "contract_salvage": 1400}), "-5 meals · -1262 salvage"), "loss", "a meals loss keeps the combined warning row")
	_assert_equal(_row(game, _report({"salvage_delta": -10}), "-10 salvage"), "loss", "no spend: today's loss row")
	# Fits fold onto the parts row.
	_assert_equal(_row(game, _report({"fabricated_parts": 12, "auto_fitted": 2}), "Fabricator made +12 parts · 2 Mk III fitted"), "muted", "parts and fits, one row")
	_assert_equal(_row(game, _report({"auto_fitted": 1}), "Auto-fit 1 Reclaimer Mk III"), "muted", "fits from stored parts only")
	_assert_equal(_row(game, _report({"fabricated_parts": 3}), "Fabricator made +3 parts"), "muted", "no fits: unchanged")
	# Short returns: a fit-only or sign-only absence never says Nothing changed.
	var fit_only := _report({"day_to": 30, "auto_fitted": 1})
	_assert_equal(_texts(game, fit_only), [orders.AWAY_STEADY_EARNED_TEXT, "Auto-fit 1 Reclaimer Mk III"], "fit-only short return")
	var sign_only := _report({"day_to": 30, "contract_salvage": 600, "salvage_delta": -600})
	_assert_equal(_texts(game, sign_only), [orders.AWAY_STEADY_EARNED_TEXT, "600 salvage spent on contracts"], "sign-only short return: not Nothing changed")
	_assert_equal(_texts(game, _report({"day_to": 30})), [orders.AWAY_STEADY_TEXT], "a truly idle short return still says Nothing changed")
	# Same-day danger stop: Reclaimer income, then parts and fits, then the stop rows.
	var stop := _report({"day_to": 30, "ran_ticks": 400, "reclaimed_salvage": 40, "fabricated_parts": 3, "auto_fitted": 1, "stop": "food", "stop_name": "Bo", "stop_value": 20})
	var texts := _texts(game, stop)
	_assert_equal(texts.slice(0, 2), ["Reclaimers earned +40 salvage", "Fabricator made +3 parts · 1 Mk III fitted"], "same-day stop: income then parts: %s" % str(texts))
	_assert_true(str(texts[2]).begins_with("Bo ran low on food") and texts.size() == 4, "then the stop rows: %s" % str(texts))
	var stop_income := _report({"day_to": 30, "ran_ticks": 400, "reclaimed_salvage": 40, "stop": "oxygen"})
	_assert_equal(_texts(game, stop_income)[0], "Reclaimers earned +40 salvage", "income alone still shows on a same-day stop")
	# The maximal endgame report fits 10 labels x 466 px on the real card.
	var claims: Array = []
	for index in 4:
		claims.append({"id": "c%d" % index, "title": "Milestone %d" % index, "reward": 25})
	var maximal := _report({"away_seconds": 99 * 86400, "day_from": 9998, "day_to": 10010, "capped": true, "salvage_delta": -99999, "contract_salvage": 99000, "fabricator_salvage": 9999, "reclaimed_salvage": 99999, "fabricated_parts": 99, "auto_fitted": 11, "contracts": [14, 15, 16], "claims": claims, "claimed_salvage": 100, "all_steady": false, "lowest_name": "Wilhelmina", "lowest_mood": 59})
	orders._on_away_finished(maximal)
	await _layout()
	var shown: Array = []
	for line: Label in orders.away_lines:
		if line.visible:
			shown.append(line.text)
			_assert_true(line.size.x <= CONTENT_WIDTH + 0.5, "maximal: '%s' keeps the card width" % line.text)
			_assert_true(line.get_line_count() <= 1, "maximal: '%s' stays on one row" % line.text)
			_assert_true(line.get_theme_font("font").get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, line.get_theme_font_size("font_size")).x <= CONTENT_WIDTH, "maximal: '%s' fits 466 px" % line.text)
	_assert_equal(shown, _texts(game, maximal), "maximal: every line has a label")
	_assert_equal(orders.away_lines.size(), 10, "still 10 labels")
	_assert_true(shown.size() <= 10, "maximal: %d lines" % shown.size())
	_assert_true(Rect2(Vector2.ZERO, Vector2(1280, 720)).encloses(orders.away_panel.get_global_rect()), "maximal: the card stays on screen")
	orders._close_away_card(false)
	_dispose(game)


func _blocker_vault() -> VaultGame:
	var game := _calm_fallback()
	game.deep_wing_stage = game.deep_wing_stages()
	game.contracts_done = 13
	game.prime_expansion = 3
	game.prime_broker = 3
	for count in 6:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for count in 11:
		_mk3(game)
	_regrid(game)
	_calm(game)
	return game


# Lines the step text alone takes in the live Next label (the label can also carry an Also row).
func _wrap_lines(game: VaultGame, text: String) -> int:
	# A sibling copy of the label: the live one is repainted every frame.
	var label: Label = game.player_orders.objective_label.duplicate()
	game.player_orders.objective_label.get_parent().add_child(label)
	label.text = text
	await _layout()
	var lines := label.get_line_count()
	label.queue_free()
	await process_frame
	return lines


func _test_contract_blockers() -> void:
	var game := _blocker_vault()
	var orders := game.player_orders
	var n := game.contract_number()
	var price := game.contract_price(n)
	var floor := game.contract_meals_floor()
	_stock(game, 10, floor + 50)
	_assert_equal(game.contract_signable(), "salvage", "fixture: salvage first")
	_assert_equal(orders.keep_running_default_step().text, "Next: YOU keep the vault running · THEY earn salvage for Contract %d" % n, "salvage: today's line")
	_next(game)
	await _layout()
	var base_lines: int = await _wrap_lines(game, orders.keep_running_default_step().text)
	_assert_true(base_lines <= 2, "fixture: today's salvage line takes %d lines" % base_lines)
	_assert_approximately(orders.annex_bar.value, 10.0 / float(price + VaultGame.CONTRACT_SALVAGE_FLOOR), 0.01, "salvage: today's bar")
	# Meals short and salvage short: salvage still wins.
	_stock(game, 10, floor - 5)
	_assert_equal(game.contract_signable(), "salvage", "salvage outranks meals")
	_stock(game, price + 500, floor - 5)
	_assert_equal(game.contract_signable(), "meals", "fixture: meals")
	_assert_equal(orders.keep_running_default_step().text, "Next: YOU run the kitchen · THEY stock %d meals for Contract %d" % [floor, n], "meals: the kitchen line")
	_next(game)
	_assert_approximately(orders.annex_bar.value, float(floor - 5) / float(floor), 0.001, "meals: bar = meals / floor")
	_assert_true(await _wrap_lines(game, orders.keep_running_default_step().text) <= maxi(2, base_lines), "meals: no extra wrap beyond two lines")
	_assert_true(await _wrap_lines(game, PlayerOrders.CONTRACT_TEXT.meals_next % [120, 140]) <= 2, "meals: two lines at 3-digit values")
	_stock(game, price + 500, floor + 50)
	var blueprint := _add(game, VaultBuilding.Kind.BED)
	blueprint.complete = false
	blueprint.delivered = 0
	blueprint.construction_left = blueprint.get_build_time()
	_assert_equal(game.contract_signable(), "blueprint", "fixture: a blueprint")
	_assert_equal(orders.keep_running_default_step().text, "Next: YOU leave Haul + Craft on · THEY finish builds for Contract %d" % n, "blueprint: the Haul + Craft line")
	_next(game)
	_assert_approximately(orders.annex_bar.value, 1.0, 0.0001, "blueprint: full bar")
	_assert_true(await _wrap_lines(game, orders.keep_running_default_step().text) <= maxi(2, base_lines), "blueprint: no extra wrap beyond two lines")
	_assert_true(await _wrap_lines(game, PlayerOrders.CONTRACT_TEXT.blueprint_next % 140) <= 2, "blueprint: two lines at Contract 140")
	_assert_true(await _wrap_lines(game, PlayerOrders.CONTRACT_TEXT.hungry_next % 140) <= 2, "hungry: two lines at Contract 140")
	blueprint.complete = true
	game.residents[0].needs.food = VaultGame.ANNEX_HUNGRY_FOOD - 1.0
	_assert_equal(game.contract_signable(), "hungry", "fixture: hungry")
	_assert_equal(orders.keep_running_default_step().text, "Next: YOU keep meals coming · THEY feed the crew for Contract %d" % n, "hungry: the feeding line")
	_next(game)
	_assert_approximately(orders.annex_bar.value, 1.0, 0.0001, "hungry: full bar")
	_assert_true(await _wrap_lines(game, orders.keep_running_default_step().text) <= maxi(2, base_lines), "hungry: no extra wrap beyond two lines")
	_assert_true(orders.contract_button.tooltip_text.begins_with("Waits while someone is hungry"), "the tooltip still names the blocker")
	_dispose(game)


func _clear_selection(game: VaultGame) -> void:
	game.selected_breach = false
	game.selected_resident_id = -1
	game.selected_building_id = -1


func _title_inside_rail(game: VaultGame) -> bool:
	var orders := game.player_orders
	return orders.right_scroll.get_global_rect().encloses(orders.inspector_title.get_global_rect())


func _test_toggle_next_reveal() -> void:
	var game := _blocker_vault()
	var orders := game.player_orders
	var serial := 200
	while game.get_alive_count() < 10:
		serial += 1
		_add_recruit(game, serial, "Crew %d" % serial)
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	_stock(game, 10, 300)
	var fab := _fabricator(game)
	_clear_selection(game)
	game.selected_building_id = fab.building_id
	orders.refresh()
	await _layout()
	_assert_true(orders.fixture_upgrade_row.is_visible_in_tree(), "the Fabricator shows its upgrade row")
	_assert_equal([orders.fixture_upgrade_button.text, orders.fixture_upgrade_button.disabled], ["AUTO-FIT MK III · OFF", false], "OFF, enabled")
	_assert_equal(orders.fixture_upgrade_button.tooltip_text, "Fits Mk III on a finished Mk II Reclaimer whenever 6 parts are stored, also while you are away.", "the tooltip")
	orders.right_scroll.ensure_control_visible(orders.fixture_upgrade_button)
	await _layout()
	await _click(game, orders.fixture_upgrade_button)
	_assert_true(game.fabricator_auto, "a real click turns it on")
	orders.refresh()
	_assert_equal(orders.fixture_upgrade_button.text, "AUTO-FIT MK III · ON", "ON after the refresh")
	fab.manually_disabled = true
	orders.refresh()
	_assert_false(orders.fixture_upgrade_button.disabled, "usable while the Fabricator is disabled")
	orders._on_fixture_upgrade_pressed()
	_assert_false(game.fabricator_auto, "toggles off while disabled")
	orders._on_fixture_upgrade_pressed()
	fab.manually_disabled = false
	_regrid(game)
	_assert_true(game.start_away_catchup(10, 10), "fixture: away")
	orders.refresh()
	_assert_true(orders.fixture_upgrade_button.disabled, "disabled only while away")
	game._finish_away_catchup()
	orders._close_away_card(false)
	game.fabricator_auto = true
	# Next: only the fit step is skipped.
	game.fabricator_parts = 6
	_assert_false(str(orders.keep_running_default_step().text).contains("Mk III"), "auto ON: no fit line")
	fab.powered = false
	_assert_equal(orders.keep_running_default_step().text, "Next: YOU power the Fabricator · THEY make parts", "auto ON: the power step stays")
	_regrid(game)
	game.fabricator_auto = false
	_assert_equal(orders.keep_running_default_step().text, "Next: YOU fit a Reclaimer Mk III · THEY earn faster", "auto OFF: the manual fit line")
	game.fabricator_auto = true
	# Reveal: select a Mk II, scroll to its FIT row, let auto-fit run; the Mk III title comes back into view.
	var target: VaultBuilding = null
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			target = building
			break
	game.fabricator_auto = false
	_clear_selection(game)
	game.selected_building_id = target.building_id
	orders.refresh()
	await _layout()
	_assert_true(_title_inside_rail(game), "after select: the title is inside the rail")
	# The player scrolls back up to the crew while the Mk II waits: its title sits below the rail.
	orders.right_scroll.scroll_vertical = 0
	await _layout()
	_assert_false(_title_inside_rail(game), "fixture: the title is below the rail at scroll 0 (title y %.0f, rail h %.0f)" % [orders.inspector_title.position.y, orders.right_scroll.size.y])
	game.fabricator_auto = true
	game._advance_fabricator(VaultGame.SIMULATION_TICK)
	_assert_equal(target.upgrade_tier, VaultGame.RECLAIMER_TIER_MK3, "fixture: auto-fitted")
	orders.refresh()
	await _layout()
	_assert_equal(orders.inspector_title.text, "RECLAIMER MK III", "the title names Mk III")
	_assert_true(_title_inside_rail(game), "after the fit: the Mk III title is inside the rail")
	# Gate false before rank 13: the same tier change never re-scrolls.
	var other: VaultBuilding = null
	for building: VaultBuilding in game.buildings:
		if building.kind == RK and building.upgrade_tier == VaultBuilding.UPGRADE_TIER_MAX:
			other = building
			break
	game.contracts_done = 12
	_clear_selection(game)
	game.selected_building_id = other.building_id
	orders.refresh()
	await _layout()
	orders.right_scroll.scroll_vertical = 0
	await _layout()
	var scrolled := orders.right_scroll.scroll_vertical
	_assert_true(orders.right_scroll.get_v_scroll_bar().max_value > orders.right_scroll.size.y + 1.0 and orders.inspector_title.position.y > 1.0, "rank 12 fixture: a reveal would move the rail")
	other.upgrade_tier = VaultGame.RECLAIMER_TIER_MK3
	orders.refresh()
	await _layout()
	_assert_equal(orders.right_scroll.scroll_vertical, scrolled, "rank 12: no re-reveal")
	_dispose(game)
