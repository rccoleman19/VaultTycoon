extends "res://tests/reclaimer_base.gd"

# Reclaimer UI: the hidden RECLAIM button leaves the pre-win BUILD row exactly as it was; after the
# win it shows with its price and tooltip; the inspector, FIT MK II, the 3D proxy and the
# WELCOME BACK card all name the Reclaimer.

const VaultAway := preload("res://scripts/vault_away.gd")


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("pre-win: the BUILD row lays out identically with and without the hidden button", _test_pre_win_row)
	await _run_frame_case("post-win: RECLAIM $20 shows in the BUILD row and arms the tool", _test_post_win_button)
	await _run_frame_case("the inspector names the Reclaimer; power switch and FIT MK II work", _test_inspector)
	await _run_frame_case("the 3D proxy is a gold fixture that wears the Mk II ring", _test_proxy)
	await _run_frame_case("WELCOME BACK prints Reclaimers earned +N salvage", _test_away_card)
	_finish_suite("RECLAIMER UI")


func _row_rects(row: HBoxContainer, skip: Control) -> Array:
	var rects := []
	for child: Node in row.get_children():
		if child == skip:
			continue
		var control := child as Control
		rects.append([str(control.get("text")), control.visible, control.get_global_rect()])
	return rects


func _test_pre_win_row() -> void:
	var game := _pre_win()
	var orders := game.player_orders
	orders._set_architect_tab("build")
	orders.refresh()
	await _layout()
	var row: HBoxContainer = orders.architect_category_rows["build"]
	var button: Button = orders.reclaimer_build_button
	_assert_true(row.visible, "fixture: the BUILD row is open")
	_assert_true(button.get_parent() == row, "the RECLAIM button lives in the BUILD row")
	_assert_false(button.visible, "RECLAIM is hidden before the win")
	var with_button := _row_rects(row, button)
	var min_with := row.get_combined_minimum_size()
	row.remove_child(button)
	row.queue_sort()
	await _layout()
	var without_button := _row_rects(row, button)
	_assert_equal(row.get_combined_minimum_size(), min_with, "the row's minimum size is unchanged")
	_assert_equal(with_button.size(), without_button.size(), "the same visible tools")
	for index in mini(with_button.size(), without_button.size()):
		_assert_equal(with_button[index], without_button[index], "tool %s keeps its rect" % str(with_button[index][0]))
	row.add_child(button)
	_dispose(game)


func _test_post_win_button() -> void:
	var game := _running()
	var orders := game.player_orders
	orders._set_architect_tab("build")
	orders.refresh()
	await _layout()
	var button: Button = orders.reclaimer_build_button
	_assert_true(button.is_visible_in_tree(), "RECLAIM shows while keep_running")
	_assert_equal(button.text, "RECLAIM $20", "button label")
	_assert_equal(button.tooltip_text, "Reclaimer: 3 power; earns salvage on its own, also while you are away", "button tooltip")
	_assert_true(button.get_global_rect().end.x <= root.get_visible_rect().end.x, "RECLAIM stays on screen")
	var label_width := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
	_assert_true(label_width + 8.0 <= button.size.x, "RECLAIM $20 reads in full (%.0f px text in a %.0f px button)" % [label_width, button.size.x])
	_assert_false(orders.command_buttons.has("reclaim"), "the 13-tool toolbar dictionary is unchanged")
	_assert_equal(VaultGame.BUILD_KIND_BY_TOOL.get("reclaim"), VaultBuilding.Kind.RECLAIMER, "the tool builds a Reclaimer")
	_assert_true(game._tool_help("reclaim").begins_with("RECLAIMER:"), "the tool has help text")
	button.pressed.emit()
	_assert_equal(game.active_tool, "reclaim", "pressing RECLAIM arms the tool")
	_dispose(game)


func _test_inspector() -> void:
	var game := _running()
	_add(game, VaultBuilding.Kind.GENERATOR)
	_add(game, VaultBuilding.Kind.AIR_RECYCLER)
	var machine := _reclaimer(game)
	_regrid(game)
	game.food_system.salvage = 100
	machine.production_progress = 4.0
	game.selected_breach = false
	game.selected_resident_id = -1
	game.selected_building_id = machine.building_id
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	_assert_equal(orders.inspector_title.text, "RECLAIMER", "inspector title")
	_assert_true(orders.inspector_state.text.contains("RECLAIMER · +1 salvage per 8 s (Mk II: 5 s)"), "inspector line: %s" % orders.inspector_state.text)
	_assert_true(orders.inspector_state.text.contains("Priority: OPTIONAL"), "inspector names the OPTIONAL tier")
	_assert_true(orders.fixture_power_button.visible, "the power switch shows")
	_assert_true(orders.fixture_upgrade_row.visible, "FIT MK II is offered without a wing order")
	_assert_equal(orders.fixture_upgrade_button.text, "FIT MK II · 24 SALVAGE", "FIT MK II price")
	_assert_false(orders.fixture_upgrade_button.disabled, "FIT MK II is affordable")
	orders.fixture_power_button.pressed.emit()
	_assert_true(machine.manually_disabled, "the switch disables the Reclaimer")
	orders.fixture_power_button.pressed.emit()
	_assert_false(machine.manually_disabled, "and enables it again")
	orders.fixture_upgrade_button.pressed.emit()
	_assert_equal(machine.upgrade_tier, VaultBuilding.UPGRADE_TIER_MAX, "FIT MK II fits the Reclaimer")
	_dispose(game)


func _test_proxy() -> void:
	var game := _running()
	var view := game.map_view_3d
	var assembly := view._make_building_proxy(RK)
	_assert_true(assembly.get_node_or_null("Housing") != null, "the proxy has its gold housing")
	assembly.free()
	var machine := _reclaimer(game)
	machine.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	game._sync_3d_play_view(true)
	var proxy: Node3D = view._building_proxies.get(machine.building_id)
	_assert_true(proxy != null and proxy.get_node_or_null(MapView3D.MK2_TRIM_NAME) != null, "a Mk II Reclaimer wears the gold ring")
	_dispose(game)


func _test_away_card() -> void:
	var game := _running()
	var orders := game.player_orders
	var report := VaultAway.empty_report()
	report.merge({"away_seconds": 3600, "credited_ticks": 4000, "ran_ticks": 4000, "day_from": 27, "day_to": 37, "salvage_delta": 64, "reclaimed_salvage": 50, "all_steady": true}, true)
	game.away_finished.emit(report)
	await _layout()
	_assert_true(orders.away_panel.is_visible_in_tree(), "the WELCOME BACK card is open")
	var texts: Array[String] = []
	for line: Label in orders.away_lines:
		if line.visible:
			texts.append(line.text)
	_assert_true("Reclaimers earned +50 salvage" in texts, "the card prints the Reclaimer line: %s" % str(texts))
	_dispose(game)
