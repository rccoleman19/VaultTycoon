extends "res://tests/deep_wing_base.gd"

# Deep Wing crew audit at 1280x720: a full audit at 6 (roster, board, picking, proxies, feast, STEADY
# CREW, oxygen, power, traits), the roster at 9, and the board-fit guard that ten rows (all drafted) and
# the whole summary sit on screen, the reason DEEP_WING_MAX_CREW is 10. The audit at 10 is test_board_fit.

const AUDIT_NAMES := ["Hale", "Ines", "Jory", "Kade"]
const MIN_SCROLL_HEIGHT := 150.0


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("6 residents: roster rows fit and every row is reachable", _test_roster.bind(6))
	await _run_frame_case("6 residents: the Work Priorities board shows every row on screen", _test_board.bind(6))
	await _run_frame_case("6 residents: picking, proxies, feast, STEADY CREW, oxygen, power, traits", _test_systems.bind(6))
	await _run_frame_case("9 residents: the roster alone would still fit", _test_roster.bind(9))
	await _run_frame_case("cap guard: all ten board rows and the whole summary sit on a 1280x720 screen", _test_board_cap_guard)
	await _run_frame_case("cap guard: every wing gets three stages and no crew passes ten", _test_stage_cap)
	_finish_suite("DEEP WING CREW")


func _crew(crew: int) -> VaultGame:
	if crew == VaultGame.DEEP_WING_MAX_CREW:
		# Ten only exists on a genuine 03+VOLUNTEER wing: six starters, Eko, then Hale, Ines and Jory.
		var full := _wing_open(3, VaultGame.PERK_VOLUNTEER)
		for stage in VaultGame.DEEP_WING_MAX_STAGES:
			_add_recruit(full, full.deep_wing_recruit_id(stage + 1), VaultGame.DEEP_WING_NAMES[stage])
		_regrid(full)
		_assert_equal(full.residents.size(), crew, "fixture: %d residents" % crew)
		return full
	var game := _annex_open()
	var next_id := game.annex_resident_id() + 1
	var index := 0
	while game.residents.size() < crew:
		_add_recruit(game, next_id, AUDIT_NAMES[index])
		next_id += 1
		index += 1
	_regrid(game)
	_assert_equal(game.residents.size(), crew, "fixture: %d residents" % crew)
	return game


func _test_roster(crew: int) -> void:
	var game := _crew(crew)
	var orders := game.player_orders
	game.selected_breach = false
	game.selected_resident_id = -1
	game.selected_building_id = -1
	orders.refresh()
	await _layout()
	var rows: Array[Button] = []
	for child: Node in orders.roster_box.get_children():
		if child is Button and not child.is_queued_for_deletion():
			rows.append(child as Button)
	_assert_equal(rows.size(), crew, "one roster row per resident")
	var scroll: ScrollContainer = orders.right_scroll
	print("AUDIT crew=%d right_scroll h=%.1f w=%.1f" % [crew, scroll.size.y, scroll.size.x])
	_assert_true(scroll.size.y >= MIN_SCROLL_HEIGHT, "the roster scroll keeps %d px (got %.1f)" % [MIN_SCROLL_HEIGHT, scroll.size.y])
	var scroll_rect := scroll.get_global_rect()
	for row: Button in rows:
		_assert_true(row.get_combined_minimum_size().x <= row.size.x + 0.5, "%s: the row text fits its width" % row.text.get_slice(" ", 0))
		_assert_true(row.get_global_rect().end.x <= scroll_rect.end.x + 0.5, "%s: the row stays inside the rail" % row.text.get_slice(" ", 0))
		scroll.ensure_control_visible(row)
		await _layout()
		var rect := row.get_global_rect()
		_assert_true(rect.position.y >= scroll_rect.position.y - 0.5 and rect.end.y <= scroll_rect.end.y + 0.5, "%s: the row scrolls fully into view (%.0f..%.0f in %.0f..%.0f)" % [row.text.get_slice(" ", 0), rect.position.y, rect.end.y, scroll_rect.position.y, scroll_rect.end.y])
	for index in rows.size() - 1:
		_assert_true(rows[index].get_global_rect().end.y <= rows[index + 1].get_global_rect().position.y + 0.5, "rows %d and %d do not overlap" % [index, index + 1])
	_dispose(game)


func _test_board(crew: int) -> void:
	var game := _crew(crew)
	var orders := game.player_orders
	orders.show_work_priorities(true)
	await _layout()
	_assert_true(orders.work_priorities_overlay.visible, "the board opens")
	var grid: GridContainer = orders.work_priorities_grid
	_assert_equal(grid.get_child_count(), 5 * (crew + 1), "a header plus one row of five per resident")
	var viewport := root.get_viewport().get_visible_rect()
	var panel_rect := orders.work_priorities_panel.get_global_rect()
	print("AUDIT crew=%d board panel %s grid %s viewport %s" % [crew, str(panel_rect), str(grid.get_global_rect()), str(viewport)])
	# The panel's bottom padding already runs past 720 px with five residents before this slice (a
	# 623 px panel from y 125); what must stay on screen is every row and the summary line.
	var summary_rect := orders.work_priorities_summary.get_global_rect()
	var grid_rect := grid.get_global_rect()
	print("AUDIT crew=%d summary %s" % [crew, str(summary_rect)])
	_assert_true(viewport.encloses(grid_rect), "the whole grid is on screen (%s)" % str(grid_rect))
	# Board fit: the whole summary (every line) is inside the panel and the screen, nothing clipped.
	var summary := orders.work_priorities_summary
	print("AUDIT crew=%d summary lines %d visible %d" % [crew, summary.get_line_count(), summary.get_visible_line_count()])
	_assert_true(viewport.encloses(summary_rect) and panel_rect.encloses(summary_rect), "the whole summary is on screen and inside the board (%s)" % str(summary_rect))
	_assert_equal(summary.get_visible_line_count(), summary.get_line_count(), "every summary line shows")
	_assert_true(grid_rect.end.y <= summary_rect.position.y + 0.5, "the grid ends above the summary (%.0f vs %.0f)" % [grid_rect.end.y, summary_rect.position.y])
	_assert_true(summary_rect.end.y <= panel_rect.end.y + 0.5, "the summary stays inside the board")
	for resident: VaultResident in game.residents:
		for work_type: String in VaultResident.WORK_TYPES:
			var button := orders.get_work_priority_button(resident.resident_id, work_type)
			_assert_true(button != null and viewport.encloses(button.get_global_rect()), "%s %s: the button is on screen" % [resident.resident_name, work_type])
	orders.show_work_priorities(false)
	_dispose(game)


func _test_systems(crew: int) -> void:
	var game := _crew(crew)
	var orders := game.player_orders
	game._sync_3d_play_view(true)
	await _layout()
	var view := game.map_view_3d
	for resident: VaultResident in game.residents:
		_assert_true(view._resident_proxies.has(resident.resident_id), "%s (id %d) has a 3D proxy" % [resident.resident_name, resident.resident_id])
	var first_recruit := game.annex_resident_id() + 1
	for resident: VaultResident in game.residents:
		if resident.resident_id < first_recruit:
			continue
		game.select_resident(resident.resident_id)
		orders.refresh()
		_assert_equal(game.selected_resident_id, resident.resident_id, "id %d can be selected" % resident.resident_id)
		_assert_true(orders.inspector_title.text.to_upper().contains(resident.resident_name.to_upper()), "the inspector names %s: %s" % [resident.resident_name, orders.inspector_title.text])
		var proxy: MeshInstance3D = view._resident_proxies.get(resident.resident_id)
		var screen := view.camera_3d.unproject_position(proxy.global_position)
		var picked := view.pick_resident_id(screen, game.residents)
		_assert_equal(picked, resident.resident_id, "a click on id %d's proxy picks that resident" % resident.resident_id)
		_assert_equal(resident.trait_id, "", "id %d past the five trait slots has no trait" % resident.resident_id)
	# Feast: 2 meals per living resident.
	game.food_system.meals = game.feast_threshold()
	var before := game.food_system.meals
	_assert_true(game._maybe_feast(), "the feast fires at its threshold")
	_assert_equal(before - game.food_system.meals, 2 * crew, "the feast costs 2 meals per resident")
	# STEADY CREW counts every living resident.
	var snapshot: Dictionary = game._milestone_snapshot()
	_assert_equal(int(snapshot.alive), crew, "the milestone snapshot counts every resident")
	_assert_equal((snapshot.moods as Array).size(), crew, "and every mood")
	snapshot["claimed"] = ["comforts", "fed"]
	_assert_equal(VaultMilestones.evaluate(snapshot), "steady", "STEADY CREW is earned by %d calm residents" % crew)
	(snapshot.moods as Array)[crew - 1] = 50.0
	_assert_equal(VaultMilestones.evaluate(snapshot), "", "one unsettled recruit (mood 50) holds STEADY CREW back")
	# Oxygen: one Air Recycler covers the crew.
	_assert_equal(_count_kind(game, VaultBuilding.Kind.AIR_RECYCLER), 1, "fixture: one Air Recycler")
	game.oxygen_system.refresh_rates(game.residents, game.buildings, false)
	print("AUDIT crew=%d oxygen use %.3f net %.3f power %d/%d" % [crew, game.oxygen_system.consumption_rate, game.oxygen_system.net_rate, game.power_grid.served, game.power_grid.supply])
	_assert_true(game.oxygen_system.net_rate >= 0.0, "oxygen net rate is not negative with one Recycler (%.3f)" % game.oxygen_system.net_rate)
	_assert_false(game.power_grid.brownout_active, "the kits' Charge Nodes cover their own load")
	_dispose(game)


func _test_board_cap_guard() -> void:
	var game := _crew(VaultGame.DEEP_WING_MAX_CREW)
	for resident: VaultResident in game.residents:
		resident.drafted = true
	var orders := game.player_orders
	orders.show_work_priorities(true)
	await _layout()
	var viewport := root.get_viewport().get_visible_rect()
	var panel_rect := orders.work_priorities_panel.get_global_rect()
	var summary_rect := orders.work_priorities_summary.get_global_rect()
	var last := orders.get_work_priority_button(game.residents[-1].resident_id, VaultResident.WORK_TYPES[-1])
	print("AUDIT crew=10 all drafted panel %s row10 %s summary %s lines %d" % [str(panel_rect), str(last.get_global_rect()), str(summary_rect), orders.work_priorities_summary.get_line_count()])
	_assert_true(viewport.encloses(panel_rect), "the board fits the screen with ten residents, all drafted")
	for resident: VaultResident in game.residents:
		for work_type: String in VaultResident.WORK_TYPES:
			var button := orders.get_work_priority_button(resident.resident_id, work_type)
			_assert_true(button != null and viewport.encloses(button.get_global_rect()), "%s %s: the button is on screen" % [resident.resident_name, work_type])
	_assert_true("NO ELIGIBLE CREW" in orders.work_priorities_summary.text, "all drafted: the NO ELIGIBLE CREW line is there")
	_assert_true(viewport.encloses(summary_rect) and panel_rect.encloses(summary_rect), "the whole four-line summary is on screen and inside the board")
	_assert_equal(orders.work_priorities_summary.get_visible_line_count(), orders.work_priorities_summary.get_line_count(), "no summary line is clipped")
	orders.show_work_priorities(false)
	_dispose(game)


func _test_stage_cap() -> void:
	_assert_equal(VaultGame.DEEP_WING_MAX_CREW, 10, "the audited crew ceiling")
	for perk: String in ["", VaultGame.PERK_VOLUNTEER]:
		for level: int in [1, 3, 7]:
			var start := VaultGame.starting_crew_size(level, perk)
			var stages := VaultGame.deep_wing_stages_for(level, perk)
			_assert_equal(stages, clampi(10 - (start + 1), 0, 3), "level %d %s: stages follow the formula" % [level, perk])
			_assert_equal(stages, 3, "level %d %s: three stages" % [level, perk])
			_assert_true(start + 1 + stages <= 10, "level %d %s: the Deep Wing never takes the crew past ten" % [level, perk])

