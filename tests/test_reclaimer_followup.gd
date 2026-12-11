extends "res://tests/reclaimer_base.gd"

# RECLAIMER follow-up: the Reclaimer Next while the Annex builds, the Mk II offer, the power fix
# for a shed Reclaimer, the same-day WELCOME BACK line, and the top-bar and inspector fit.

const VaultAway := preload("res://scripts/vault_away.gd")
const FIRST := "Next: YOU place a Reclaimer · THEY earn salvage"
const POWER := "Next: YOU place a Charge Node · THEY power the Reclaimer"


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("1 · while the Annex builds, Next points at the Reclaimer under comfort and survival", _test_annex_next)
	await _run_frame_case("2 · a Reclaimer Mk II is offered in Also and Spend once 24 salvage is free", _test_mk2_offer)
	await _run_frame_case("3 · a shed Reclaimer's Next names the Charge Node", _test_power_next)
	await _run_frame_case("4 · a same-day return that earned salvage never says Nothing changed", _test_same_day_card)
	await _run_frame_case("5 · the top bar keeps SALVAGE in full during a brownout; the inspector line does not wrap", _test_fit)
	_finish_suite("RECLAIMER FOLLOW-UP")


# A won vault with comforts, power and air, the Annex still building.
func _annex_vault() -> VaultGame:
	var game := _running()
	_add_comforts(game)
	for kind: int in [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.AIR_RECYCLER]:
		_add(game, kind)
	game.food_system.meals = 200
	_regrid(game)
	return game


func _test_annex_next() -> void:
	var game := _annex_vault()
	var orders := game.player_orders
	_assert_true(game.annex_active(), "fixture: the Annex is still building")
	_assert_false(game.comfort_pending(), "fixture: comforts are in")
	game.food_system.salvage = 10
	var step := orders.keep_running_default_step()
	_assert_equal(step.text, FIRST, "no Reclaimer yet: place one while the Annex builds")
	_assert_equal(step.tool, "reclaim", "the reclaim tool is armed")
	_assert_equal(_next(game), FIRST, "the live Next label shows it")
	# One built: the next slot only when it is paid for; otherwise the Annex line stays.
	_reclaimer(game)
	_regrid(game)
	game.food_system.salvage = 5
	_assert_equal(orders.keep_running_default_step().text, PlayerOrders.ANNEX_TEXT.next, "1 built, 5 salvage: Next stays on the Annex")
	game.food_system.salvage = 100
	_assert_equal(orders.keep_running_default_step().text, "Next: YOU place Reclaimer 2/4 · THEY earn more salvage", "1 built, salvage in hand: slot 2/4")
	# The cap: four built leaves the Annex line.
	for _extra in 3:
		_reclaimer(game)
	for _gen in 2:
		_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	_assert_equal(game.get_reclaimer_count(), 4, "fixture: four Reclaimers")
	_assert_equal(orders.keep_running_default_step().text, PlayerOrders.ANNEX_TEXT.next, "four built: Next stays on the Annex")
	_dispose(game)
	# Comfort outranks it.
	game = _running()
	_assert_true(game.comfort_pending() and game.annex_active(), "fixture: comforts missing, Annex building")
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.COMFORT_TEXT.next, "comfort outranks the Reclaimer")
	_dispose(game)
	# A starving crew outranks it.
	game = _annex_vault()
	game.food_system.meals = 0
	game.food_system.raw_food = 0
	game.residents[0].needs.food = 19.0
	var text := _next(game)
	_assert_false(text.contains("Reclaimer"), "a starving crew outranks the Reclaimer: %s" % text)
	_dispose(game)
	# A power Next for an unpowered life-support fixture outranks it.
	game = _annex_vault()
	var air := _first_of(game, VaultBuilding.Kind.AIR_RECYCLER)
	air.manually_disabled = false
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind == VaultBuilding.Kind.GENERATOR and not building.is_emergency_core:
			game.buildings.erase(building)
	for _fill in 6:
		_add(game, VaultBuilding.Kind.GROW_TRAY)
	_regrid(game)
	game.food_system.meals = 0
	game.food_system.raw_food = 0
	text = _next(game)
	_assert_false(text == FIRST, "a brownout or food Next outranks the Reclaimer: %s" % text)
	_dispose(game)
	# Before the win nothing names a Reclaimer.
	game = _pre_win()
	_assert_false(_next(game).contains("Reclaimer"), "no Reclaimer Next before the win")
	_dispose(game)


func _first_of(game: VaultGame, kind: int) -> VaultBuilding:
	for building: VaultBuilding in game.buildings:
		if building.kind == kind:
			return building
	return null


func _test_mk2_offer() -> void:
	var game := _calm_fallback()
	var orders := game.player_orders
	var machine := _reclaimer(game)
	_regrid(game)
	game.food_system.salvage = 23
	orders.refresh()
	_assert_true(orders._upgrade_offer_target() == null, "23 salvage: no Mk II offer yet")
	_assert_equal(orders.also_text(), "", "23 salvage: no Also line")
	game.food_system.salvage = 24
	orders.refresh()
	_assert_true(orders._upgrade_offer_target() == machine, "24 salvage: the Reclaimer is the Mk II target")
	_assert_equal(orders.also_text(), "Also: fit Reclaimer Mk II · 24", "the Also line offers the fit at its price")
	_assert_true(orders.upgrade_offer_button.visible, "the Spend button shows")
	_assert_equal(orders.upgrade_offer_button.text, "Reclaimer Mk II · 24 salvage", "the Spend button names the fit")
	await _layout()
	var button: Button = orders.upgrade_offer_button
	var text_width := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
	_assert_true(text_width <= button.size.x - 16.0, "the Spend text fits its button (%.0f px in %.0f)" % [text_width, button.size.x])
	orders.upgrade_offer_button.pressed.emit()
	_assert_equal(game.selected_building_id, machine.building_id, "Spend selects the Reclaimer for its FIT MK II")
	_assert_true(game.upgrade_building(machine.building_id), "the fit goes through")
	orders.refresh()
	_assert_true(orders._upgrade_offer_target() == null, "fitted: nothing more to offer")
	_assert_equal(orders.also_text(), "", "fitted: no Also line")
	# An unfit second Reclaimer is offered in turn.
	var second := _reclaimer(game)
	_regrid(game)
	game.food_system.salvage = 40
	orders.refresh()
	_assert_true(orders._upgrade_offer_target() == second, "the next base Reclaimer is offered")
	# Salvage already promised to an unpaid blueprint is not free to spend.
	game.food_system.salvage = 40
	_assert_true(game.place_blueprint(RK, _cell(game)), "fixture: an unpaid Reclaimer blueprint")
	game.food_system.salvage = 30
	orders.refresh()
	_assert_true(orders._upgrade_offer_target() == null, "salvage held for a blueprint does not fund the fit")
	_dispose(game)
	# Before the win no Reclaimer exists, so nothing is offered.
	game = _pre_win()
	_assert_true(game.player_orders._upgrade_offer_target() == null, "no Reclaimer offer before the win")
	_dispose(game)


func _overload(game: VaultGame) -> VaultBuilding:
	var machine := _reclaimer(game)
	_regrid(game)
	var guard := 0
	while not game.power_grid.is_building_shed(machine.building_id) and guard < 40:
		_add(game, VaultBuilding.Kind.GROW_TRAY)
		game.power_grid.recalculate(game.buildings)
		guard += 1
	_regrid(game)
	return machine


func _test_power_next() -> void:
	var game := _calm_fallback()
	var orders := game.player_orders
	game.food_system.salvage = 5
	var machine := _overload(game)
	_assert_true(game.power_grid.is_building_shed(machine.building_id), "fixture: the Reclaimer is shed for power")
	_assert_true(game.power_grid.brownout_active, "fixture: the grid is in brownout")
	var step := orders.keep_running_default_step()
	_assert_equal(step.text, POWER, "a shed Reclaimer: Next names the Charge Node")
	_assert_equal(step.tool, "generator", "the Charge Node tool is armed")
	_assert_false(step.text.contains("keep the vault running"), "never the keep-running line")
	# An unfinished Charge Node blueprint is the thing to finish.
	_assert_true(game.place_blueprint(VaultBuilding.Kind.GENERATOR, _cell(game)), "fixture: a Charge Node blueprint")
	step = orders.keep_running_default_step()
	_assert_true(step.text != POWER and step.text.contains("Charge Node"), "a queued Charge Node: fund or finish it, not place another (%s)" % step.text)
	_dispose(game)
	# Power restored: the Next returns to the Reclaimer line.
	game = _calm_fallback()
	game.food_system.salvage = 5
	_overload(game)
	_add(game, VaultBuilding.Kind.GENERATOR)
	_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	_assert_false(game.power_grid.brownout_active, "fixture: power is back")
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.RECLAIMER_NEXT.full, "no shed Reclaimer: keep running")
	_dispose(game)
	# A switched-off Reclaimer is the player's choice, not a power fault.
	game = _calm_fallback()
	var off := _reclaimer(game)
	off.manually_disabled = true
	_regrid(game)
	_assert_false(game.player_orders.keep_running_default_step().text == POWER, "a disabled Reclaimer gets no power Next")
	_dispose(game)
	# The Annex phase names the fix too.
	game = _annex_vault()
	game.food_system.salvage = 5
	_overload(game)
	_assert_equal(game.player_orders.keep_running_default_step().text, POWER, "while the Annex builds a shed Reclaimer names the fix as well")
	_dispose(game)


func _test_same_day_card() -> void:
	var game := _running()
	var orders := game.player_orders
	var report := VaultAway.empty_report()
	report.merge({"away_seconds": 330, "credited_ticks": 3300, "ran_ticks": 3300, "day_from": 21, "day_to": 21, "salvage_delta": 15, "reclaimed_salvage": 15}, true)
	var lines: Array = orders.away_summary(report)
	var texts: Array[String] = []
	for pair: Array in lines:
		texts.append(str(pair[0]))
	_assert_false(" ".join(texts).contains("Nothing changed"), "earnings: never Nothing changed (%s)" % str(texts))
	_assert_true("Reclaimers earned +15 salvage" in texts, "earnings: the Reclaimer line is on the card (%s)" % str(texts))
	_assert_equal(texts[0], PlayerOrders.AWAY_STEADY_EARNED_TEXT, "the crew line still leads")
	# Truly nothing changed keeps the old line.
	report.reclaimed_salvage = 0
	lines = orders.away_summary(report)
	_assert_equal(lines, [[PlayerOrders.AWAY_STEADY_TEXT, "lead"]], "no earnings: Nothing changed stays")
	# A rolled-back replay changed nothing, whatever the counter said.
	report.reclaimed_salvage = 15
	report.rolled_back = true
	lines = orders.away_summary(report)
	_assert_equal(lines, [[PlayerOrders.AWAY_STEADY_TEXT, "lead"]], "rolled back: Nothing changed")
	# A multi-day return is unchanged.
	report.rolled_back = false
	report.day_to = 23
	lines = orders.away_summary(report)
	_assert_true(str(lines[0][0]).begins_with("Your vault ran 2 days"), "a day-plus return keeps its own card")
	# The real card.
	report.day_to = 21
	game.away_finished.emit(report)
	await _layout()
	var shown: Array[String] = []
	for line: Label in orders.away_lines:
		if line.visible:
			shown.append(line.text)
	_assert_true(orders.away_panel.is_visible_in_tree(), "the WELCOME BACK card is open")
	_assert_true("Reclaimers earned +15 salvage" in shown, "the card prints the earnings: %s" % str(shown))
	_assert_false("Nothing changed" in " ".join(shown), "the card never claims nothing changed: %s" % str(shown))
	_dispose(game)


func _text_width(label: Label, text: String, size: int) -> float:
	return label.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _test_fit() -> void:
	# Top bar: a brownout beside a three-digit SALVAGE.
	var game := _calm_fallback()
	game.food_system.salvage = 128
	var machine := _overload(game)
	_assert_true(game.power_grid.brownout_active and game.power_grid.is_building_shed(machine.building_id), "fixture: a brownout sheds the Reclaimer")
	var orders := game.player_orders
	# The longest brand a seeded wing wears, as in the review's brownout still.
	orders.wing_brand_label.text = "VAULT WING // 05-1092 · LEAN STORES"
	orders.refresh()
	await _layout()
	var label: Label = orders.resource_label
	_assert_true(label.text.ends_with("SALVAGE 128"), "the stats end with the salvage count: %s" % label.text)
	var base_size := label.get_theme_default_font_size()
	var room := orders.resource_label_room()
	_assert_true(room >= 200.0, "fixture: the label has room to give (%.0f px)" % room)
	var size := label.get_theme_font_size("font_size")
	_assert_true(_text_width(label, label.text, size) <= room, "the stats fit in %.0f px at %d pt (%.0f px)" % [room, size, _text_width(label, label.text, size)])
	_assert_true(_text_width(label, label.text, size) <= label.size.x, "and inside the laid-out label (%.0f px)" % label.size.x)
	_assert_true(label.get_minimum_size().x <= label.size.x, "the label's own minimum is not exceeded")
	_assert_true(_text_width(label, label.text, base_size) > room, "control: at the normal %d pt the same text would clip (%.0f px)" % [base_size, _text_width(label, label.text, base_size)])
	# Power restored: back to the normal size.
	for _fix in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	orders.refresh()
	await _layout()
	_assert_false(game.power_grid.brownout_active, "fixture: the brownout ends")
	_assert_false(label.has_theme_font_size_override("font_size"), "no brownout, room to spare: the normal size is back")
	_dispose(game)
	# Before the win the label is never touched.
	game = _pre_win()
	game.player_orders.refresh()
	await _layout()
	_assert_false(game.player_orders.resource_label.has_theme_font_size_override("font_size"), "pre-win: no font override")
	_dispose(game)
	# Inspector: the Reclaimer line is whole lines, none wrapped.
	game = _calm_fallback()
	game.food_system.salvage = 100
	machine = _reclaimer(game)
	_regrid(game)
	game.selected_breach = false
	game.selected_resident_id = -1
	game.selected_building_id = machine.building_id
	orders = game.player_orders
	orders.refresh()
	await _layout()
	var state: Label = orders.inspector_state
	_assert_true(state.text.contains(PlayerOrders.RECLAIMER_INSPECTOR_TEXT), "the inspector shows the Reclaimer lines: %s" % state.text)
	_assert_true(state.text.contains("Mk II: 1 per 5 s"), "the Mk II rate is in the text")
	_assert_equal(state.get_line_count(), state.text.count("\n") + 1, "no line wraps (%d lines for %d)" % [state.get_line_count(), state.text.count("\n") + 1])
	var widest := 0.0
	for line: String in state.text.split("\n"):
		widest = maxf(widest, _text_width(state, line, state.get_theme_font_size("font_size")))
	_assert_true(widest <= state.size.x, "every inspector line fits its %.0f px (widest %.0f)" % [state.size.x, widest])
	_dispose(game)
