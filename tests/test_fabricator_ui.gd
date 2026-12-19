extends "res://tests/fabricator_base.gd"

# FABRICATOR UI at 1280x720: FAB $60 on the BUILD row only at rank 13 (separation 4 then, every button
# inside the bottom panel; the rank-12 row exactly as at f5740102), PARTS n/12 on the top bar only at
# rank 13 and readable at late-game values, the Fabricator inspector states, FIT MK III through a real
# click, the Next a/b/c order and fallbacks, the roster room at ten crew, and the rank-12 card unchanged.

const MIN_SCROLL_HEIGHT := 150.0
const MIN_SCROLL_WITH_ALSO := 125.0
# Measured at f5740102 (1280x720, _prime(12, 3, 3) + 3 Charge Nodes, BUILD tab open).
const BASE_BUILD_ROW := [Rect2(9, 603, 80, 40), Rect2(94, 603, 90, 40), Rect2(189, 603, 104, 40), Rect2(298, 603, 90, 40), Rect2(393, 603, 96, 40), Rect2(494, 603, 86, 40), Rect2(585, 603, 82, 40), Rect2(672, 603, 82, 40), Rect2(759, 603, 118, 40)]
const BASE_BUILD_SEPARATION := 5
# [visible, rect] per card child, in order (auto-generated node names are not compared).
const BASE_CARD := [[true, Rect2(983, 154, 284, 18)], [true, Rect2(983, 174, 284, 8)], [false, Rect2(983, 154, 61, 31)], [false, Rect2(983, 154, 12, 32)], [true, Rect2(983, 184, 284, 32)], [true, Rect2(983, 218, 284, 17)]]


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("FAB $60 is hidden below rank 13; the rank-12 BUILD row equals f5740102's", _test_hidden_row)
	await _run_frame_case("FAB $60 shows at rank 13 with every BUILD button inside the bottom panel", _test_visible_row)
	await _run_frame_case("top bar: PARTS n/12 only at rank 13, readable at late-game values", _test_top_bar)
	await _run_frame_case("the Fabricator inspector shows every state", _test_inspector)
	await _run_frame_case("FIT MK III · 6 PARTS on a Mk II Reclaimer through a real click", _test_fit_row)
	await _run_frame_case("Next: place, power, fit after Prime Works and before the contract lines", _test_next)
	await _run_frame_case("the roster keeps 150 px (125 px with Also) at ten crew, rank 13", _test_roster)
	await _run_frame_case("the rank-12 Contracts card equals f5740102's", _test_card_unchanged)
	await _run_frame_case("FAB $60 hides again on a pre-win LOAD and when the vault ends", _test_hides_again)
	await _run_frame_case("3D: the strip glows only for a powered paid batch; Mk III trim follows LOAD", _test_proxies)
	_finish_suite("FABRICATOR UI")


func _clear_selection(game: VaultGame) -> void:
	game.selected_breach = false
	game.selected_resident_id = -1
	game.selected_building_id = -1


func _build_row(game: VaultGame) -> HBoxContainer:
	return game.player_orders.architect_category_rows["build"]


func _visible_rects(row: HBoxContainer) -> Array:
	var rects: Array = []
	for child: Node in row.get_children():
		var control := child as Control
		if control.visible:
			rects.append(control.get_global_rect())
	return rects


func _ui_vault(done: int) -> VaultGame:
	var game := _prime(done, 3, 3)
	for index in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	_clear_selection(game)
	return game


func _test_hidden_row() -> void:
	var game := _ui_vault(12)
	var orders := game.player_orders
	orders._set_architect_tab("build")
	orders.refresh()
	await _layout()
	var row := _build_row(game)
	var button: Button = orders.fabricator_build_button
	_assert_equal(str(button.name), "FabButton", "named FabButton")
	_assert_true(button.get_parent() == row, "FAB lives in the BUILD row")
	_assert_true(row.get_child(button.get_index() - 1) == orders.reclaimer_build_button, "right after RECLAIM")
	_assert_false(button.visible, "rank 12: hidden")
	_assert_equal(row.get_theme_constant("separation"), BASE_BUILD_SEPARATION, "rank 12: separation 5")
	_assert_variants_equal(_visible_rects(row), BASE_BUILD_ROW, "rank 12: every BUILD button keeps its f5740102 rect")
	game.contracts_done = 13
	orders.refresh()
	await _layout()
	_assert_true(button.visible, "fixture: rank 13 shows it")
	game.contracts_done = 12
	orders.refresh()
	await _layout()
	_assert_false(button.visible, "back to 12 (a test-only drop): hidden again")
	_assert_equal(row.get_theme_constant("separation"), BASE_BUILD_SEPARATION, "and separation 5 again")
	_assert_variants_equal(_visible_rects(row), BASE_BUILD_ROW, "and the f5740102 rects again")
	_dispose(game)


func _test_visible_row() -> void:
	var game := _ui_vault(13)
	var orders := game.player_orders
	orders._set_architect_tab("build")
	orders.refresh()
	await _layout()
	var row := _build_row(game)
	var button: Button = orders.fabricator_build_button
	_assert_true(button.is_visible_in_tree(), "rank 13: FAB shows")
	_assert_equal(button.text, "FAB $60", "the label")
	_assert_true(button.tooltip_text.begins_with("Fabricator: 4 power; turns 15 spare salvage into 1 part every 30 s. Uses spare salvage before AUTO-SIGN"), "the tooltip")
	_assert_equal(button.custom_minimum_size.x, 80.0, "80 px minimum")
	_assert_true(button.clip_text, "clips")
	_assert_equal(row.get_theme_constant("separation"), 4, "separation 4 while FAB shows")
	var panel := orders.bottom_panel.get_global_rect()
	var style := orders.bottom_panel.get_theme_stylebox("panel")
	var inner_right := panel.end.x - (style.get_margin(SIDE_RIGHT) if style != null else 0.0)
	print("BUILD ROW rank 13: last end %.1f, panel inner right %.1f" % [(row.get_child(row.get_child_count() - 1) as Control).get_global_rect().end.x, inner_right])
	for child: Node in row.get_children():
		var control := child as Control
		if control.visible:
			_assert_true(control.get_global_rect().end.x <= inner_right + 0.01, "'%s' ends inside the bottom panel (%.1f <= %.1f)" % [str(control.get("text")), control.get_global_rect().end.x, inner_right])
	var width := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
	_assert_true(width + 8.0 <= button.size.x, "FAB $60 reads in full (%.0f in %.0f)" % [width, button.size.x])
	button.pressed.emit()
	_assert_equal(game.active_tool, "fab", "pressing FAB arms the tool")
	_dispose(game)


func _lamps_for_brownout(game: VaultGame, deficit: int) -> void:
	_regrid(game)
	var surplus := game.power_grid.supply - game.power_grid.demand
	for index in surplus + deficit:
		_add(game, VaultBuilding.Kind.LAMP)
	_regrid(game)


func _test_top_bar() -> void:
	var game := _ui_vault(12)
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	_assert_false(orders.resource_label.text.contains("PARTS"), "rank 12: no PARTS")
	game.contracts_done = 13
	game.fabricator_parts = 5
	orders.refresh()
	await _layout()
	_assert_true(orders.resource_label.text.ends_with("  PARTS 5/12"), "rank 13: PARTS 5/12 appended: %s" % orders.resource_label.text)
	_lamps_for_brownout(game, 12)
	game.food_system.meals = 999
	game.food_system.raw_food = 999
	game.food_system.salvage = 9999
	game.fabricator_parts = 12
	orders.refresh()
	await _layout()
	_assert_true(game.power_grid.brownout_active and orders.power_label.text.contains("BROWNOUT"), "fixture: BROWNOUT power text")
	var label := orders.resource_label
	var font := label.get_theme_font("font")
	var size := label.get_theme_font_size("font_size")
	var width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	print("TOP BAR rank 13 late: '%s' %.0f px at %d pt in %.0f px" % [label.text, width, size, label.size.x])
	_assert_true(label.text.contains("MEALS 999") and label.text.contains("SALVAGE 9999") and label.text.ends_with("PARTS 12/12"), "late-game values")
	_assert_true(width <= label.size.x, "the stats read in full with PARTS (%.0f in %.0f)" % [width, label.size.x])
	_assert_true(size >= 11, "at 11 pt or more (%d)" % size)
	var row := orders.clock_label.get_parent() as HBoxContainer
	var last := row.get_child(row.get_child_count() - 1) as Button
	_assert_true(last.text == "3x" and last.get_global_rect().end.x <= root.get_visible_rect().end.x, "every speed button stays on screen")
	_dispose(game)


func _inspect(game: VaultGame, building: VaultBuilding) -> String:
	game.selected_building_id = building.building_id
	game.player_orders.refresh()
	return game.player_orders.inspector_state.text


func _test_inspector() -> void:
	var game := _ui_vault(13)
	_stock(game, 1000, 300)
	var fab := _fabricator(game)
	var reclaimers: Array[VaultBuilding] = []
	for index in 11:
		reclaimers.append(_mk2(game))
	for index in 3:
		reclaimers[index].upgrade_tier = VaultGame.RECLAIMER_TIER_MK3
	for index in 4:
		_add(game, VaultBuilding.Kind.GENERATOR)
	_regrid(game)
	game.fabricator_parts = 5
	_fab_ticks(game, 181)
	await _layout()
	var text := _inspect(game, fab)
	_assert_equal(game.player_orders.inspector_title.text, "FABRICATOR", "the title")
	_assert_true(text.contains("
PARTS 5/12 · 3/11 FITTED
Making part · 0:12 left"), "making: %s" % text)
	fab.powered = false
	_assert_true(_inspect(game, fab).contains("Unpowered: part paused at 0:12"), "paused: %s" % _inspect(game, fab))
	_regrid(game)
	game.fabricator_batch_left = 0.0
	game.food_system.salvage = 78
	_assert_true(_inspect(game, fab).contains("Waiting: needs 79 free salvage"), "waiting")
	game.fabricator_parts = 12
	_assert_true(_inspect(game, fab).contains("PARTS 12/12 · 3/11 FITTED
FULL 12/12"), "full: %s" % _inspect(game, fab))
	for index in range(3, 10):
		reclaimers[index].upgrade_tier = VaultGame.RECLAIMER_TIER_MK3
	game.fabricator_parts = 6
	_assert_true(_inspect(game, fab).contains("PARTS 6/12 · 10/11 FITTED
PARTS COVER EVERY FIT"), "cover: %s" % _inspect(game, fab))
	reclaimers[10].upgrade_tier = VaultGame.RECLAIMER_TIER_MK3
	_assert_true(_inspect(game, fab).contains("11/11 FITTED
ALL RECLAIMERS FITTED"), "all fitted")
	_assert_true(game.player_orders.fixture_power_button.visible and game.player_orders.fixture_power_button.text == "DISABLE", "DISABLE shows")
	game.player_orders.fixture_power_button.pressed.emit()
	_assert_true(fab.manually_disabled, "DISABLE works")
	game.player_orders.fixture_power_button.pressed.emit()
	_assert_false(fab.manually_disabled, "ENABLE works")
	_assert_true(game.player_orders.fixture_upgrade_row.visible and game.player_orders.fixture_upgrade_button.text == "AUTO-FIT MK III · OFF", "the Fabricator row shows AUTO-FIT MK III · OFF")
	var mk3_text := _inspect(game, reclaimers[0])
	_assert_equal(game.player_orders.inspector_title.text, "RECLAIMER MK III", "a Mk III is named Mk III")
	_assert_true(mk3_text.contains("Mk III: +1 salvage per 3 s"), "with its 3 s rate: %s" % mk3_text)
	_assert_false(game.player_orders.fixture_upgrade_row.visible, "a Mk III has no upgrade row")
	_dispose(game)


func _test_fit_row() -> void:
	var game := _ui_vault(13)
	_stock(game, 500, 300)
	var mk2 := _mk2(game)
	var mk1 := _reclaimer(game)
	_regrid(game)
	game.fabricator_parts = 4
	var orders := game.player_orders
	_inspect(game, mk2)
	await _layout()
	_assert_true(orders.fixture_upgrade_row.is_visible_in_tree(), "a Mk II shows the row at rank 13")
	_assert_equal(orders.fixture_upgrade_button.text, "FIT MK III · 6 PARTS", "FIT MK III · 6 PARTS")
	_assert_true(orders.fixture_upgrade_button.disabled, "4 parts: disabled")
	_assert_equal(orders.fixture_upgrade_button.tooltip_text, "Needs 6 parts (have 4).", "the short tooltip")
	game.fabricator_parts = 6
	_inspect(game, mk2)
	await _layout()
	_assert_false(orders.fixture_upgrade_button.disabled, "6 parts: enabled")
	# The player scrolls the rail down to the row (the inspector opens at its title).
	orders.right_scroll.ensure_control_visible(orders.fixture_upgrade_button)
	await _layout()
	_assert_true(root.get_visible_rect().encloses(orders.fixture_upgrade_button.get_global_rect()), "fixture: the row is on screen (%s)" % str(orders.fixture_upgrade_button.get_global_rect()))
	await _click(game, orders.fixture_upgrade_button)
	_assert_equal([mk2.upgrade_tier, game.fabricator_parts, game.food_system.salvage], [3, 0, 500], "a real click fits Mk III for 6 parts")
	_inspect(game, mk2)
	await _layout()
	_assert_false(orders.fixture_upgrade_row.visible, "Mk III: no row")
	_inspect(game, mk1)
	await _layout()
	_assert_equal(orders.fixture_upgrade_button.text, "FIT MK II · 24 SALVAGE", "a Mk I keeps FIT MK II · 24 SALVAGE")
	game.contracts_done = 12
	var other := _mk2(game)
	_inspect(game, other)
	await _layout()
	_assert_false(orders.fixture_upgrade_row.visible, "rank 12: a Mk II shows no row (as at f5740102)")
	_dispose(game)


func _next_vault(salvage: int) -> VaultGame:
	var game := _calm_fallback()
	game.deep_wing_stage = game.deep_wing_stages()
	game.contracts_done = 13
	game.prime_expansion = 3
	game.prime_broker = 3
	for count in 6:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for count in 11:
		_mk2(game)
	_regrid(game)
	_calm(game)
	game.food_system.salvage = salvage
	return game


func _step(game: VaultGame) -> Dictionary:
	return game.player_orders.keep_running_default_step()


func _test_next() -> void:
	var game := _next_vault(60)
	_assert_true(game.contracts_unlocked(), "fixture: contracts open")
	var step := _step(game)
	_assert_equal(step.text, "Next: YOU place the Fabricator · THEY turn salvage into parts", "a: place it")
	_assert_equal(step.tool, "fab", "with the fab tool")
	_assert_equal(_next(game), "Next: YOU place the Fabricator · THEY turn salvage into parts", "the live Next shows it")
	game.food_system.salvage = 59
	_assert_false(str(_step(game).text).contains("Fabricator"), "salvage 59: no place line")
	game.food_system.salvage = 10
	_assert_false(str(_step(game).text).contains("Fabricator"), "salvage 10: the contract fallback")
	game.prime_broker = 2
	game.food_system.salvage = 500
	_assert_equal(_step(game).text, "Next: YOU open Prime Works · THEY grow the vault", "a Prime mark outranks the Fabricator")
	game.prime_broker = 3
	game.contracts_done = 12
	_assert_false(str(_step(game).text).contains("Fabricator"), "rank 12: never")
	game.contracts_done = 13
	var fab := _fabricator(game)
	fab.powered = false
	_assert_equal(_step(game).text, "Next: YOU power the Fabricator · THEY make parts", "b: power it")
	_assert_equal(_step(game).tool, "generator", "with generator")
	fab.manually_disabled = true
	_assert_false(str(_step(game).text).contains("Fabricator"), "a disabled Fabricator never nags")
	fab.manually_disabled = false
	_regrid(game)
	_assert_true(fab.powered, "fixture: powered")
	_assert_false(str(_step(game).text).contains("Fabricator") or str(_step(game).text).contains("Mk III"), "running with < 6 parts: the contract line")
	game.fabricator_parts = 6
	_assert_equal(_step(game).text, "Next: YOU fit a Reclaimer Mk III · THEY earn faster", "c: fit one")
	_assert_equal(_step(game).tool, "select", "with select")
	for building: VaultBuilding in game.buildings:
		if building.kind == RK:
			building.upgrade_tier = VaultGame.RECLAIMER_TIER_MK3
	_assert_false(str(_step(game).text).contains("Mk III"), "no Mk II left: no fit line")
	_dispose(game)
	# A Reclaimer step outranks the Fabricator.
	var place := _calm_fallback()
	place.deep_wing_stage = place.deep_wing_stages()
	place.contracts_done = 13
	place.prime_expansion = 3
	place.prime_broker = 3
	for count in 6:
		_add(place, VaultBuilding.Kind.GENERATOR)
	for count in 8:
		_mk2(place)
	_regrid(place)
	place.food_system.salvage = 500
	_assert_true(str(_step(place).text).begins_with("Next: YOU place Reclaimer 9/"), "placing Reclaimer 9 outranks the Fabricator: %s" % _step(place).text)
	_dispose(place)
	# No Reclaimer to fit: no place line.
	var none := _next_vault(500)
	for building: VaultBuilding in none.buildings:
		if building.kind == RK:
			building.upgrade_tier = VaultGame.RECLAIMER_TIER_MK3
	_assert_false(str(_step(none).text).contains("Fabricator"), "every Reclaimer at Mk III: no place line")
	_dispose(none)


func _ten() -> VaultGame:
	var game := _wing_open(3, VaultGame.PERK_VOLUNTEER)
	_add(game, AR)
	_add(game, AR)
	_regrid(game)
	game = _unlocked(0, 200, game)
	_assert_equal(game.get_alive_count(), 10, "fixture: ten crew")
	_clear_selection(game)
	return game


func _also_shown(game: VaultGame) -> bool:
	for label: Label in game.player_orders.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text.begins_with("Also:"):
			return true
	return false


func _roster(game: VaultGame, label: String, minimum: float) -> void:
	game.player_orders.refresh()
	await _layout()
	var height := game.player_orders.right_scroll.size.y
	print("ROSTER %s: %.1f" % [label, height])
	_assert_true(height >= minimum, "%s: the roster scroll keeps %d px (%.1f)" % [label, int(minimum), height])


func _test_roster() -> void:
	var game := _ten()
	game.contracts_done = 13
	game.prime_expansion = 3
	game.prime_broker = 3
	_signable_now(game)
	game.player_orders.refresh()
	await _layout()
	_assert_true(_also_shown(game), "fixture: Also shows at rank 13 idle")
	await _roster(game, "rank 13 idle with Also + WORKS", MIN_SCROLL_WITH_ALSO)
	# Every Reclaimer slot filled at Mk II and every upgrade fitted, so no earlier step outranks the Fabricator.
	for count in 6:
		_add(game, VaultBuilding.Kind.GENERATOR)
	var guard := 0
	while game.get_reclaimer_count() < game.reclaimer_cap() and guard < 20:
		guard += 1
		_mk2(game)
	_assert_equal(game.get_reclaimer_count(), game.reclaimer_cap(), "fixture: every Reclaimer slot filled")
	for building: VaultBuilding in game.buildings:
		if building.complete and building.upgrade_tier < VaultBuilding.UPGRADE_TIER_MAX and building.get_upgrade_cost() > 0:
			building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	_regrid(game)
	game.food_system.salvage = maxi(game.food_system.salvage, 200)
	_signable_now(game)
	_assert_equal(_next(game), "Next: YOU place the Fabricator · THEY turn salvage into parts", "fixture: the place step renders")
	_assert_true(game.player_orders.fabricator_build_button.visible, "fixture: FAB $60 shows")
	await _roster(game, "rank 13 place-the-Fabricator", MIN_SCROLL_HEIGHT)
	var fab := _fabricator(game)
	fab.powered = false
	_assert_equal(_next(game), "Next: YOU power the Fabricator · THEY make parts", "fixture: the power step renders")
	await _roster(game, "rank 13 power-the-Fabricator", MIN_SCROLL_HEIGHT)
	_regrid(game)
	_assert_true(fab.powered, "fixture: the Fabricator is powered")
	game.fabricator_parts = 6
	_assert_equal(_next(game), "Next: YOU fit a Reclaimer Mk III · THEY earn faster", "fixture: the fit step renders")
	_assert_true(game.player_orders._mk3_row_offered(_first_mk2(game)), "fixture: a Mk II Reclaimer is offered FIT MK III")
	await _roster(game, "rank 13 fit-Mk-III", MIN_SCROLL_HEIGHT)
	game.fabricator_parts = 0
	_signable_now(game)
	_assert_true(game.sign_contract(), "fixture: contract 14 signs")
	_assert_false(_next(game).contains("Fabricator") or _next(game).contains("Mk III"), "fixture: running shows no Fabricator step: %s" % _next(game))
	await _roster(game, "rank 13 running", MIN_SCROLL_HEIGHT)
	_dispose(game)


func _first_mk2(game: VaultGame) -> VaultBuilding:
	for building: VaultBuilding in game.buildings:
		if building.kind == RK and building.complete and building.upgrade_tier == VaultBuilding.UPGRADE_TIER_MAX:
			return building
	return null


func _test_card_unchanged() -> void:
	var game := _ui_vault(12)
	var orders := game.player_orders
	orders._set_architect_tab("build")
	orders.refresh()
	await _layout()
	var card: Array = []
	var payoff := orders.annex_box.get_node_or_null("ContractPayoff") as Label
	_assert_true(payoff != null and not payoff.visible, "rank 12 idle: ContractPayoff exists and is hidden")
	for child: Node in orders.annex_box.get_children():
		if child == payoff:
			continue
		var control := child as Control
		card.append([control.visible, control.get_global_rect()])
	_assert_variants_equal(card, BASE_CARD, "rank 12: the card's rows equal f5740102's")
	_dispose(game)


func _proxy_part(game: VaultGame, building: VaultBuilding, part_name: String) -> MeshInstance3D:
	var proxy: Node3D = game.map_view_3d._building_proxies.get(building.building_id)
	if proxy == null:
		return null
	return proxy.find_child(part_name, true, false) as MeshInstance3D


func _strip_lit(game: VaultGame, fab: VaultBuilding) -> bool:
	game.map_view_3d.sync_actors(game.residents, game.buildings, false)
	var strip := _proxy_part(game, fab, "FabStrip")
	_assert_true(strip != null, "the Fabricator proxy has its strip")
	return strip != null and (strip.material_override as StandardMaterial3D).emission_enabled


func _test_proxies() -> void:
	var game := _fab_vault(13, 500)
	var fab := _fabricator(game)
	var rk := _mk2(game)
	var rk_id := rk.building_id
	_regrid(game)
	_assert_false(_strip_lit(game, fab), "idle: the strip is dark")
	game.fabricator_batch_left = 12.0
	game._sync_fabricator_glow()
	_assert_true(_strip_lit(game, fab), "a paid batch, powered: the strip glows")
	fab.manually_disabled = true
	_regrid(game)
	_assert_false(_strip_lit(game, fab), "disabled while paused (no tick): dark at once")
	fab.manually_disabled = false
	_regrid(game)
	_assert_true(_strip_lit(game, fab), "re-enabled while paused (no tick): lit at once")
	fab.powered = false
	_assert_false(_strip_lit(game, fab), "shed / unpowered: dark")
	_regrid(game)
	_assert_true(_proxy_part(game, rk, "MkIITrim") != null, "Mk II: the gold trim")
	_assert_true(_proxy_part(game, rk, "MkIIITrim") == null, "Mk II: no Mk III trim")
	var snapshot := game.create_snapshot()
	game.fabricator_parts = 6
	_assert_true(game.fit_reclaimer_mk3(rk.building_id), "fixture: fit Mk III")
	game.map_view_3d.sync_actors(game.residents, game.buildings, false)
	_assert_true(_proxy_part(game, rk, "MkIIITrim") != null, "Mk III: the ice-white trim appears")
	var mk3_snapshot := game.create_snapshot()
	# Same-ID proxy reuse across LOAD: III -> II drops the trim, II -> III brings it back.
	_assert_true(game.apply_snapshot(_round(snapshot)), "fixture: the Mk II save loads")
	game.map_view_3d.sync_actors(game.residents, game.buildings, false)
	var reloaded := game.get_building_by_id(rk_id)
	_assert_true(_proxy_part(game, reloaded, "MkIIITrim") == null, "reload to Mk II: the Mk III trim is gone")
	_assert_true(_proxy_part(game, reloaded, "MkIITrim") != null, "reload to Mk II: the gold trim stays")
	_assert_true(game.apply_snapshot(_round(mk3_snapshot)), "fixture: the Mk III save loads")
	game.map_view_3d.sync_actors(game.residents, game.buildings, false)
	_assert_true(_proxy_part(game, game.get_building_by_id(rk_id), "MkIIITrim") != null, "reload to Mk III: the trim is back")
	var restored_fab := game.get_fabricator()
	_assert_true(_strip_lit(game, restored_fab), "restored with a paid batch, powered: the strip glows")
	_dispose(game)


func _test_hides_again() -> void:
	var game := _ui_vault(13)
	var orders := game.player_orders
	orders._set_architect_tab("build")
	orders.refresh()
	await _layout()
	_assert_true(orders.fabricator_build_button.visible, "fixture: FAB $60 shows at rank 13")
	var fresh := _spawn_game()
	var pre_win := fresh.create_snapshot()
	_dispose(fresh)
	_assert_false(pre_win.has(VaultGame.KEEP_RUNNING_KEY), "fixture: a pre-win save")
	_assert_true(game.apply_snapshot(_round(pre_win)), "the pre-win save loads over rank 13")
	orders.refresh()
	await _layout()
	_assert_false(orders.fabricator_build_button.visible, "pre-win LOAD: FAB $60 hides")
	_assert_equal(_build_row(game).get_theme_constant("separation"), BASE_BUILD_SEPARATION, "pre-win LOAD: the BUILD row is back to separation 5")
	_dispose(game)
	var ending := _ui_vault(13)
	ending.player_orders.refresh()
	ending.ended = true
	ending.player_orders.refresh()
	await _layout()
	_assert_false(ending.player_orders.fabricator_build_button.visible, "an ended vault: FAB $60 hides")
	_assert_equal(_build_row(ending).get_theme_constant("separation"), BASE_BUILD_SEPARATION, "an ended vault: separation 5")
	_dispose(ending)
