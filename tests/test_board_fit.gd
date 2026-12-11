extends "res://tests/deep_wing_base.gd"

# BOARD FIT: the compact Work Priorities board fits ten residents and its whole summary on a 1280x720
# screen (no scrolling), centred and refit on every content change; every wing type gets three Deep Wing
# stages under the ten-crew cap; and the oxygen headroom gate holds a recruit who would bring the air net
# to zero. Every game comes from _spawn_game, so each saves only to its own tests/private_save.gd files.

const HelpSuite := preload("res://tests/test_work_tie_help_text.gd")
const HELP_PROBE_WIDTH := 630.0
const MAX_ROW_HEIGHT := 30.0
# 28 px rows on a 2-3 px gap.
const MAX_ROW_PITCH := 31.0
const MIN_SCROLL_HEIGHT := 150.0
const AR := VaultBuilding.Kind.AIR_RECYCLER


func _run() -> void:
	root.size = Vector2i(1280, 720)
	for crew: int in [4, 5, 6, 9, 10]:
		await _run_frame_case("fit matrix at %d crew: plain, one drafted, all drafted, one dead, NO ELIGIBLE CREW" % crew, _test_fit_matrix.bind(crew))
	await _run_frame_case("the board is centred and refits when a resident is drafted or undrafted while open", _test_refit)
	await _run_frame_case("help, eyebrow and tooltip strings unchanged; help within 4 lines at 630 px", _test_strings)
	await _run_frame_case("resident 10: focus stays in the modal and a real click cycles id 10, not id 9", _test_resident_ten_input)
	await _run_frame_case("the framed BEGIN button shows each stage's whole label", _test_begin_button)
	await _run_frame_case("10-crew audit: roster, picking, proxies, feast, STEADY CREW, food, power, traits", _test_audit_ten)
	await _run_frame_case("every wing type runs three stages: ids, names, no fourth, crew 8/9/9/10", _test_wing_matrix)
	await _run_frame_case("oxygen gate: the tenth recruit waits for a second powered Air Recycler", _test_oxygen_gate)
	await _run_frame_case("oxygen gate: never trips on a two-Recycler vault or for a ninth on plain / 03", _test_oxygen_clear)
	await _run_frame_case("oxygen gate: save/LOAD mid-wait round-trips and spawns once", _test_oxygen_save)
	await _run_frame_case("saves: a stage-I plain save begins stage II; ten residents load only at stage 3", _test_saves)
	_finish_suite("BOARD FIT")


# --- fixtures -----------------------------------------------------------------------------------

func _crew_of(crew: int) -> VaultGame:
	var game: VaultGame
	if crew <= 4:
		game = _running()
		_add_comforts(game)
	elif crew <= 8:
		game = _annex_open()
	else:
		game = _wing_open(3, VaultGame.PERK_VOLUNTEER)
		_add(game, AR)
	var stage := 0
	while game.residents.size() < crew:
		_add_recruit(game, game.deep_wing_recruit_id(stage + 1), VaultGame.DEEP_WING_NAMES[stage])
		stage += 1
	game.deep_wing_stage = stage
	_regrid(game)
	_assert_equal(game.residents.size(), crew, "fixture: %d residents" % crew)
	return game


func _open(game: VaultGame) -> void:
	game.player_orders.show_work_priorities(true)
	await _layout()


func _settle(game: VaultGame) -> void:
	game.player_orders.refresh()
	await _layout()


func _row_controls(orders: PlayerOrders, resident: VaultResident) -> Array[Control]:
	var row: Array[Control] = []
	var index := orders.game.residents.find(resident)
	row.append(orders.work_priorities_grid.get_child(5 * (index + 1)) as Control)
	for work_type: String in VaultResident.WORK_TYPES:
		row.append(orders.get_work_priority_button(resident.resident_id, work_type))
	return row


func _assert_fits(game: VaultGame, label: String) -> void:
	var orders := game.player_orders
	var viewport := root.get_viewport().get_visible_rect()
	var panel := orders.work_priorities_panel.get_global_rect()
	var grid := orders.work_priorities_grid.get_global_rect()
	var summary_label := orders.work_priorities_summary
	var summary := summary_label.get_global_rect()
	print("FIT %s panel %s grid %s summary %s lines %d" % [label, str(panel), str(grid), str(summary), summary_label.get_line_count()])
	_assert_true(viewport.encloses(panel), "%s: the panel is inside the screen (%s)" % [label, str(panel)])
	_assert_true(absf(panel.position.y - (viewport.end.y - panel.end.y)) <= 2.0, "%s: the panel is centred vertically (%.0f / %.0f)" % [label, panel.position.y, viewport.end.y - panel.end.y])
	_assert_equal(orders.work_priorities_grid.get_child_count(), 5 * (game.residents.size() + 1), "%s: a header and one row per resident" % label)
	var previous_bottom := -1.0
	var previous_top := -1.0
	for resident: VaultResident in game.residents:
		var row := _row_controls(orders, resident)
		var name_label := row[0] as Label
		var expected := resident.resident_name.to_upper() + (" · DRAFTED" if resident.drafted and resident.alive else "")
		_assert_equal(name_label.text, expected, "%s: the one-line resident label" % label)
		var top := INF
		var bottom := -INF
		for control: Control in row:
			var rect := control.get_global_rect()
			top = minf(top, rect.position.y)
			bottom = maxf(bottom, rect.end.y)
			if not (viewport.encloses(rect) and panel.encloses(rect) and grid.encloses(rect)):
				_assert_true(false, "%s: %s %s is inside the screen, panel and grid (%s)" % [label, resident.resident_name, control.name, str(rect)])
			if control.size.y > MAX_ROW_HEIGHT:
				_assert_true(false, "%s: %s %s renders %.0f px tall (max %.0f)" % [label, resident.resident_name, control.name, control.size.y, MAX_ROW_HEIGHT])
		_assert_true(bottom - top <= MAX_ROW_HEIGHT, "%s: %s's row is at most %.0f px (%.0f)" % [label, resident.resident_name, MAX_ROW_HEIGHT, bottom - top])
		_assert_true(top >= previous_bottom, "%s: %s's row does not overlap the one above" % [label, resident.resident_name])
		if previous_top >= 0.0:
			_assert_true(top - previous_top <= MAX_ROW_PITCH, "%s: %s's row sits within %.0f px of the one above (%.0f)" % [label, resident.resident_name, MAX_ROW_PITCH, top - previous_top])
		previous_top = top
		previous_bottom = bottom
	_assert_true(viewport.encloses(summary) and panel.encloses(summary), "%s: the whole summary is inside the screen and panel (%s)" % [label, str(summary)])
	_assert_equal(summary_label.get_visible_line_count(), summary_label.get_line_count(), "%s: every summary line shows" % label)
	_assert_true(summary.size.y + 0.5 >= summary_label.get_line_count() * summary_label.get_line_height(), "%s: the summary is tall enough for all its lines" % label)
	_assert_true(grid.end.y <= summary.position.y + 0.5, "%s: the grid ends above the summary" % label)
	var scroll := orders.work_priorities_grid.get_parent()
	while scroll != null and scroll != orders.work_priorities_panel and not scroll is ScrollContainer:
		scroll = scroll.get_parent()
	if scroll is ScrollContainer:
		_assert_equal((scroll as ScrollContainer).get_v_scroll_bar().max_value - (scroll as ScrollContainer).size.y <= 0.5, true, "%s: no scroll range" % label)


# --- board ---------------------------------------------------------------------------------------

func _test_fit_matrix(crew: int) -> void:
	var game := _crew_of(crew)
	await _open(game)
	_assert_true(game.player_orders.is_work_priorities_open(), "the board opens at %d crew" % crew)
	await _assert_fits(game, "%d plain" % crew)
	_assert_true("All ordinary work" in game.player_orders.work_priorities_summary.text, "%d plain: the all-covered line" % crew)
	game.residents[-1].drafted = true
	await _settle(game)
	_assert_true(game.player_orders.work_priorities_summary.text.contains("DRAFTED 1"), "%d one drafted: the DRAFTED line" % crew)
	await _assert_fits(game, "%d one drafted" % crew)
	for resident: VaultResident in game.residents:
		resident.drafted = true
	await _settle(game)
	_assert_true(game.player_orders.work_priorities_summary.text.contains("NO ELIGIBLE CREW"), "%d all drafted: NO ELIGIBLE CREW" % crew)
	_assert_equal(game.player_orders.work_priorities_summary.get_line_count(), 4, "%d all drafted: four summary lines" % crew)
	await _assert_fits(game, "%d all drafted" % crew)
	# Worst case: all drafted and one dead.
	game.residents[1].alive = false
	await _settle(game)
	await _assert_fits(game, "%d all drafted, one dead" % crew)
	for resident: VaultResident in game.residents:
		resident.drafted = false
	await _settle(game)
	await _assert_fits(game, "%d one dead" % crew)
	game.residents[1].alive = true
	for resident: VaultResident in game.residents:
		resident.set_work_priority("cook", VaultResident.PRIORITY_DISABLED)
	await _settle(game)
	_assert_true(game.player_orders.work_priorities_summary.text.contains("NO ELIGIBLE CREW // COOK"), "%d cook OFF: NO ELIGIBLE CREW" % crew)
	await _assert_fits(game, "%d NO ELIGIBLE CREW" % crew)
	game.player_orders.show_work_priorities(false)
	_dispose(game)


func _test_refit() -> void:
	var game := _crew_of(9)
	var orders := game.player_orders
	await _open(game)
	var before := orders.work_priorities_panel.get_global_rect()
	var line := float(orders.work_priorities_summary.get_line_height())
	game.residents[4].drafted = true
	await _settle(game)
	var drafted := orders.work_priorities_panel.get_global_rect()
	print("REFIT before %s drafted %s" % [str(before), str(drafted)])
	_assert_true(drafted.size.y >= before.size.y + line - 0.5, "drafting adds the DRAFTED line and the panel grows (%.0f -> %.0f)" % [before.size.y, drafted.size.y])
	_assert_true(absf(drafted.position.y - (720.0 - drafted.end.y)) <= 2.0, "and stays centred")
	_assert_true(orders.work_priorities_panel.get_combined_minimum_size().y <= drafted.size.y + 0.5 and drafted.size.y <= orders.work_priorities_panel.get_combined_minimum_size().y + 0.5, "the panel is exactly its content height")
	game.residents[4].drafted = false
	await _settle(game)
	var undrafted := orders.work_priorities_panel.get_global_rect()
	_assert_variants_equal(undrafted, before, "undrafting refits back to the first size")
	orders.show_work_priorities(false)
	_dispose(game)


func _test_strings() -> void:
	var game := _crew_of(5)
	var orders := game.player_orders
	await _open(game)
	var help := orders.work_priorities_panel.find_child("WorkPrioritiesHelp", true, false) as Label
	var eyebrow := orders.work_priorities_panel.find_child("WorkPrioritiesEyebrow", true, false) as Label
	_assert_equal(help.text, HelpSuite.EXPECTED_HELP, "help text unchanged")
	_assert_equal(eyebrow.text, HelpSuite.EXPECTED_EYEBROW, "eyebrow unchanged")
	_assert_equal(orders.work_priorities_button.tooltip_text, HelpSuite.EXPECTED_TOOLTIP, "roster tooltip unchanged")
	var probe := Label.new()
	probe.autowrap_mode = help.autowrap_mode
	probe.add_theme_font_size_override("font_size", help.get_theme_font_size("font_size"))
	orders.add_child(probe)
	probe.size = Vector2(HELP_PROBE_WIDTH, 10.0)
	probe.text = help.text
	_assert_true(probe.get_line_count() <= 4, "help wraps to at most 4 lines at 630 px (%d)" % probe.get_line_count())
	probe.free()
	_assert_true(help.get_line_count() <= 4 and help.get_visible_line_count() == help.get_line_count(), "the board's help shows whole (%d lines)" % help.get_line_count())
	orders.show_work_priorities(false)
	_dispose(game)


func _focus_trapped(orders: PlayerOrders) -> bool:
	var controls := orders._work_priority_focus_controls()
	for control: Control in controls:
		for path: NodePath in [control.focus_previous, control.focus_next, control.focus_neighbor_left, control.focus_neighbor_top, control.focus_neighbor_right, control.focus_neighbor_bottom]:
			var neighbor := control.get_node_or_null(path)
			if neighbor == null or not orders.work_priorities_overlay.is_ancestor_of(neighbor):
				return false
	return true


func _click(game: VaultGame, control: Control) -> void:
	var center := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	game.get_viewport().push_input(motion, true)
	await process_frame
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = center
		event.global_position = center
		game.get_viewport().push_input(event, true)
		await process_frame


func _test_resident_ten_input() -> void:
	var game := _crew_of(10)
	var orders := game.player_orders
	game.residents[2].alive = false
	await _open(game)
	_assert_true(_focus_trapped(orders), "every focus link stays inside the modal")
	var ring := orders._work_priority_focus_controls()
	# Tab from the first cell visits every enabled cell (resident 10's too) and the close button, then wraps.
	var visited := {}
	var current: Control = ring[0]
	for step in ring.size():
		visited[current] = true
		current = current.get_node_or_null(current.focus_next) as Control
	_assert_true(current == ring[0], "Tab wraps back to the first cell after the whole ring")
	_assert_equal(visited.size(), ring.size(), "Tab reaches every cell in the ring")
	_assert_equal(ring.size(), 9 * VaultResident.WORK_TYPES.size() + 1, "the ring holds the nine living residents' cells and CLOSE")
	for work_type: String in VaultResident.WORK_TYPES:
		_assert_true(visited.has(orders.get_work_priority_button(10, work_type)), "Tab reaches id 10's %s cell" % work_type)
	for work_type: String in VaultResident.WORK_TYPES:
		_assert_false(ring.has(orders.get_work_priority_button(game.residents[2].resident_id, work_type)), "the dead resident's %s cell is out of the focus ring" % work_type)
	var ten := game.get_resident_by_id(10)
	var nine := game.get_resident_by_id(9)
	_assert_true(ten != null and nine != null, "fixture: ids 9 and 10")
	_assert_true(ring.has(orders.get_work_priority_button(10, "cook")), "id 10's cells are in the focus ring")
	var button := orders.get_work_priority_button(10, "dig")
	_assert_true(root.get_viewport().get_visible_rect().encloses(button.get_global_rect()), "id 10's DIG button is on screen")
	await _click(game, button)
	_assert_equal([ten.get_work_priority("dig"), nine.get_work_priority("dig")], [4, 3], "a real click on id 10's DIG cycles id 10 (3 -> 4), not id 9")
	await _layout()
	_assert_equal(button.text, "4", "the cell shows the new rank")
	orders.show_work_priorities(false)
	_dispose(game)


func _test_begin_button() -> void:
	var game := _crew_of(5)
	var orders := game.player_orders
	var button: Button = orders.deep_wing_button
	for stage in 3:
		game.food_system.salvage = 900
		orders.refresh()
		await _layout()
		_assert_true(button.is_visible_in_tree() and not button.flat, "stage %d: the framed BEGIN shows" % (stage + 1))
		var style := button.get_theme_stylebox("normal")
		var text_width := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
		_assert_true(text_width + style.get_minimum_size().x <= button.size.x + 0.5, "stage %d: '%s' fits its button (%.0f + %.0f in %.0f)" % [stage + 1, button.text, text_width, style.get_minimum_size().x, button.size.x])
		_assert_true(style is StyleBoxFlat and (style as StyleBoxFlat).border_width_left > 0, "stage %d: the button has a frame" % (stage + 1))
		_assert_true(game.begin_deep_wing(), "fixture: begin")
		game.deep_wing_meals = game.deep_wing_meals_quota()
		game.deep_wing_salvage = game.deep_wing_salvage_quota()
		game._advance_deep_wing(0.1)
		_calm(game)
		_regrid(game)
	_dispose(game)


func _test_audit_ten() -> void:
	var game := _crew_of(10)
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
	_assert_equal(rows.size(), 10, "one roster row per resident")
	var scroll: ScrollContainer = orders.right_scroll
	print("AUDIT crew=10 right_scroll h=%.1f" % scroll.size.y)
	_assert_true(scroll.size.y >= MIN_SCROLL_HEIGHT, "the roster scroll keeps %d px (%.1f)" % [MIN_SCROLL_HEIGHT, scroll.size.y])
	var scroll_rect := scroll.get_global_rect()
	for row: Button in rows:
		_assert_true(row.get_combined_minimum_size().x <= row.size.x + 0.5, "%s: the roster row text fits" % row.text.get_slice(" ", 0))
		scroll.ensure_control_visible(row)
		await _layout()
		var rect := row.get_global_rect()
		_assert_true(rect.position.y >= scroll_rect.position.y - 0.5 and rect.end.y <= scroll_rect.end.y + 0.5, "%s: the roster row scrolls into view" % row.text.get_slice(" ", 0))
	game._sync_3d_play_view(true)
	await _layout()
	var view := game.map_view_3d
	for resident: VaultResident in game.residents:
		_assert_true(view._resident_proxies.has(resident.resident_id), "%s (id %d) has a 3D proxy" % [resident.resident_name, resident.resident_id])
	for resident_id: int in [8, 9, 10]:
		var resident := game.get_resident_by_id(resident_id)
		game.select_resident(resident_id)
		orders.refresh()
		_assert_true(orders.inspector_title.text.to_upper().contains(resident.resident_name.to_upper()), "the inspector names %s" % resident.resident_name)
		var proxy: MeshInstance3D = view._resident_proxies.get(resident_id)
		var screen := view.camera_3d.unproject_position(proxy.global_position)
		_assert_equal(view.pick_resident_id(screen, game.residents), resident_id, "a click on id %d's proxy picks it" % resident_id)
		_assert_equal(resident.trait_id, "", "id %d past the five trait slots has no trait" % resident_id)
	game.food_system.meals = game.feast_threshold()
	var before := game.food_system.meals
	_assert_true(game._maybe_feast(), "the feast fires")
	_assert_equal(before - game.food_system.meals, 20, "the feast costs 20 meals for ten")
	var snapshot: Dictionary = game._milestone_snapshot()
	_assert_equal(int(snapshot.alive), 10, "the milestone snapshot counts ten")
	snapshot["claimed"] = ["comforts", "fed"]
	_assert_equal(VaultMilestones.evaluate(snapshot), "steady", "STEADY CREW is earned by ten calm residents")
	(snapshot.moods as Array)[9] = 50.0
	_assert_equal(VaultMilestones.evaluate(snapshot), "", "one unsettled recruit holds STEADY CREW back")
	_regrid(game)
	print("AUDIT crew=10 oxygen use %.3f net %.3f power %d/%d grow %d kitchen %d" % [game.oxygen_system.consumption_rate, game.oxygen_system.net_rate, game.power_grid.served, game.power_grid.supply, _count_kind(game, VaultBuilding.Kind.GROW_TRAY), _count_kind(game, VaultBuilding.Kind.KITCHEN)])
	_assert_false(game.power_grid.brownout_active, "three kits' Charge Nodes cover their own load")
	_assert_true(game.oxygen_system.net_rate > 0.0, "two Recyclers keep air positive at ten")
	_assert_true(_count_kind(game, VaultBuilding.Kind.GROW_TRAY) >= 4, "the Annex and three kits each brought a Grow Tray")
	_dispose(game)


# --- Deep Wing ------------------------------------------------------------------------------------

func _fund(game: VaultGame) -> void:
	game.food_system.meals = 300
	game.food_system.salvage = 800
	_assert_true(game.begin_deep_wing(), "fixture: stage %d begins" % (game.deep_wing_stage + 1))
	game.deep_wing_meals = game.deep_wing_meals_quota() - 1
	game.deep_wing_salvage = game.deep_wing_salvage_quota() - 1
	game._advance_deep_wing(2.0)


func _test_wing_matrix() -> void:
	for wing: Array in [[7, "", 8], [3, "", 9], [7, VaultGame.PERK_VOLUNTEER, 9], [3, VaultGame.PERK_VOLUNTEER, 10]]:
		var label := "%02d %s" % [wing[0], wing[1]]
		var game := _wing_open(wing[0], wing[1])
		_add(game, AR)
		_regrid(game)
		_assert_equal(game.deep_wing_stages(), 3, "%s: three stages" % label)
		var eko_id := game.annex_resident_id()
		for stage in 3:
			_fund(game)
			var recruit := game.get_resident_by_id(eko_id + stage + 1)
			_assert_true(recruit != null and recruit.resident_name == VaultGame.DEEP_WING_NAMES[stage], "%s stage %d: %s moves in as id %d" % [label, stage + 1, VaultGame.DEEP_WING_NAMES[stage], eko_id + stage + 1])
			_assert_equal(game.deep_wing_stage, stage + 1, "%s: stage %d done" % [label, stage + 1])
			_regrid(game)
		_assert_false(game.begin_deep_wing(), "%s: no fourth stage" % label)
		_assert_equal(game.residents.size(), wing[2], "%s: the crew ends at %d" % [label, wing[2]])
		game.player_orders.refresh()
		_assert_equal(game.player_orders.annex_header.text, "DEEP WING COMPLETE · %d crew" % wing[2], "%s: the complete card" % label)
		_dispose(game)


# 03+VOLUNTEER with nine (Eko, Hale, Ines) and one powered Recycler, stage III funded.
func _nine_one_recycler() -> VaultGame:
	var game := _wing_open(3, VaultGame.PERK_VOLUNTEER)
	for stage in 2:
		_add_recruit(game, game.deep_wing_recruit_id(stage + 1), VaultGame.DEEP_WING_NAMES[stage])
	game.deep_wing_stage = 2
	_regrid(game)
	_assert_equal([game.residents.size(), _powered_recyclers(game)], [9, 1], "fixture: nine residents, one powered Air Recycler")
	_assert_true(game.begin_deep_wing(), "fixture: stage III begins")
	game.deep_wing_meals = game.deep_wing_meals_quota()
	game.deep_wing_salvage = game.deep_wing_salvage_quota()
	return game


func _powered_recyclers(game: VaultGame) -> int:
	var count := 0
	for building: VaultBuilding in game.buildings:
		if building.kind == AR and building.complete and building.powered:
			count += 1
	return count


func _test_oxygen_gate() -> void:
	var game := _nine_one_recycler()
	var stock := [game.food_system.meals, game.food_system.salvage]
	game._advance_deep_wing(0.1)
	_assert_true(game.deep_wing_waiting_for_air(), "quotas met, floor free: the stage waits for air")
	_assert_false(game.deep_wing_waiting_for_room(), "not a floor wait")
	_assert_equal([game.residents.size(), game.deep_wing_stage, game.deep_wing_active], [9, 2, true], "nothing spawned, nothing granted")
	_assert_equal([game.food_system.meals, game.food_system.salvage], stock, "nothing spent")
	_assert_equal(game.status_message, "DEEP WING III READY: needs another powered Air Recycler for Jory.", "the air status")
	game.status_message = ""
	game._advance_deep_wing(0.1)
	_assert_equal(game.status_message, "", "the status shows once per change")
	var orders := game.player_orders
	orders.refresh()
	_assert_equal(orders.annex_header.text, "DEEP WING III READY · add an Air Recycler", "the card names the Recycler")
	_assert_false(orders.annex_minus_button.get_parent().visible, "no reserve stepper while it waits")
	var step := orders.keep_running_default_step()
	_assert_equal(step.text, "Next: YOU place an Air Recycler · THEY open the Deep Wing", "Next names the Recycler")
	_assert_equal(step.tool, "air", "with the Air Recycler tool")
	_assert_equal(_next(game), "Next: YOU place an Air Recycler · THEY open the Deep Wing", "the live Next label shows it")
	# Floor wins when both hold.
	var free := game._annex_free_cells(9999)
	for index in range(0, free.size() - 1):
		game.map_grid.paint_stockpile(free[index])
	_assert_true(game.deep_wing_waiting_for_room() and not game.deep_wing_waiting_for_air(), "short of floor: the floor wait wins")
	_assert_true(str(orders.keep_running_default_step().text).contains("THEY open the Deep Wing") and orders.keep_running_default_step().tool == "dig", "Next: the floor step first")
	for cell: Vector2i in game.map_grid.stockpile_cells.keys():
		game.map_grid.clear_stockpile(cell)
	# An unpowered second Recycler does not count.
	var second := _add(game, AR)
	second.manually_disabled = true
	_regrid(game)
	game._advance_deep_wing(0.1)
	_assert_equal(game.residents.size(), 9, "an unpowered second Recycler does not open it")
	second.manually_disabled = false
	_regrid(game)
	_assert_equal(_powered_recyclers(game), 2, "fixture: the second Recycler is powered")
	game._advance_deep_wing(0.1)
	_assert_equal([game.residents.size(), game.deep_wing_stage, game.deep_wing_active], [10, 3, false], "placing and powering one opens it on that tick")
	var jory := game.get_resident_by_id(10)
	_assert_true(jory != null and jory.resident_name == "Jory", "Jory moves in as id 10")
	_regrid(game)
	_assert_true(game.oxygen_system.net_rate > 0.0, "the air net stays positive at ten")
	_dispose(game)


func _test_oxygen_clear() -> void:
	var two := _nine_one_recycler()
	_add(two, AR)
	_regrid(two)
	two._advance_deep_wing(0.1)
	_assert_equal(two.residents.size(), 10, "a two-Recycler vault opens stage III straight away")
	_dispose(two)
	for wing: Array in [[7, "", 8], [3, "", 9], [7, VaultGame.PERK_VOLUNTEER, 9]]:
		var game := _wing_open(wing[0], wing[1])
		_assert_equal(_powered_recyclers(game), 1, "fixture: one powered Recycler")
		for stage in 3:
			_fund(game)
			_assert_false(game.deep_wing_waiting_for_air(), "%02d %s stage %d: no air wait" % [wing[0], wing[1], stage + 1])
			_regrid(game)
		_assert_equal(game.residents.size(), wing[2], "%02d %s: crew %d on one Recycler" % [wing[0], wing[1], wing[2]])
		_dispose(game)


func _round(snapshot: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(snapshot))


func _test_oxygen_save() -> void:
	var game := _nine_one_recycler()
	game._advance_deep_wing(0.1)
	_assert_true(game.deep_wing_waiting_for_air(), "fixture: waiting for air")
	var snapshot := _round(game.create_snapshot())
	_dispose(game)
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(snapshot.duplicate(true)), "a mid-wait save loads")
	_assert_equal([loaded.residents.size(), loaded.deep_wing_stage, loaded.deep_wing_active], [9, 2, true], "LOAD restores the wait without a spawn")
	_assert_true(loaded.deep_wing_waiting_for_air(), "and it still waits for air")
	_assert_true(loaded.apply_snapshot(snapshot.duplicate(true)), "the same save loads twice")
	_assert_equal(loaded.residents.size(), 9, "still nine")
	loaded.keep_running = true
	_add(loaded, AR)
	_regrid(loaded)
	loaded._advance_deep_wing(0.1)
	loaded._advance_deep_wing(0.1)
	_assert_equal([loaded.residents.size(), loaded.deep_wing_stage], [10, 3], "a second Recycler opens it once")
	var resaved := _round(loaded.create_snapshot())
	_assert_true(loaded.apply_snapshot(resaved.duplicate(true)), "the ten-resident re-save loads")
	loaded._advance_deep_wing(2.0)
	_assert_equal(loaded.residents.size(), 10, "no second Jory after LOAD")
	var ids := {}
	for resident: VaultResident in loaded.residents:
		ids[resident.resident_id] = true
	_assert_equal(ids.size(), 10, "every id is unique")
	_dispose(loaded)


func _test_saves() -> void:
	# A stage-I plain save as 58eed5c3 wrote it (same key shape and version).
	var plain := _annex_open()
	_fund(plain)
	_assert_equal([plain.deep_wing_stage, plain.residents.size()], [1, 6], "fixture: stage I done, Hale in")
	var stage_one := _round(plain.create_snapshot())
	_assert_equal(int((stage_one[VaultGame.DEEP_WING_KEY] as Dictionary).version), 1, "the key stays version 1")
	_dispose(plain)
	var loaded := _spawn_game()
	_assert_true(loaded.apply_snapshot(stage_one.duplicate(true)), "the stage-I plain save loads")
	_assert_equal([loaded.residents.size(), loaded.deep_wing_stage, loaded.deep_wing_active], [6, 1, false], "no auto recruit on LOAD")
	loaded.food_system.salvage = 500
	_assert_true(loaded.begin_deep_wing(), "and stage II can begin")
	_dispose(loaded)
	var ten := _crew_of(10)
	_assert_equal(ten.deep_wing_stage, 3, "fixture: stage 3 with ten")
	var full := _round(ten.create_snapshot())
	_dispose(ten)
	var accept := _spawn_game()
	_assert_true(accept.apply_snapshot(full.duplicate(true)), "a ten-resident save with stage 3 loads")
	_assert_equal(accept.residents.size(), 10, "with ten residents")
	_dispose(accept)
	var two := full.duplicate(true)
	(two[VaultGame.DEEP_WING_KEY] as Dictionary)["stage"] = 2
	var refuse := _spawn_game()
	var before := refuse.residents.size()
	_assert_false(refuse.apply_snapshot(two), "the same crew at stage 2 is refused")
	_assert_equal(refuse.residents.size(), before, "and the live vault is untouched")
	_dispose(refuse)
