extends "res://tests/contracts_base.gd"

# The Contracts card (the complete Annex card): every state's header, bar, button and tooltip, a
# real-click sign (also across a refresh), AUTO-SIGN through real input and disabled while away,
# text fit in the rail, the roster's 150 px, pre-completion cards unchanged, the Next strings and
# their priority, and the WELCOME BACK line.

const MIN_SCROLL_HEIGHT := 150.0
const TOOLTIP_1 := "Reward on completion. Back in 4:00.\nEarn rank 1 · +10 mood · +1 Reclaimer slot\nKeeps 64 salvage in stock."
const TOOLTIP_3 := "Reward on completion. Back in 6:00.\nEarn rank 3 · +10 mood · +1 Reclaimer slot\nKeeps 64 salvage in stock."


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("card states: idle signable, rank, short (each reason), running, 999", _test_card_states)
	await _run_frame_case("a real click on SIGN signs once, also when a refresh lands mid-click", _test_click)
	await _run_frame_case("AUTO-SIGN toggles through real input and is disabled while away", _test_auto_box)
	await _run_frame_case("text fit: the button for contracts 1, 9, 10, 20 and the header at rank 999", _test_text_fit)
	await _run_frame_case("the roster scroll keeps 150 px with ten crew in every card state", _test_roster_room)
	await _run_frame_case("before the Deep Wing completes the hidden controls take no space", _test_pre_completion)
	await _run_frame_case("the three Next strings", _test_next_strings)
	await _run_frame_case("milestones, Mk II and Reclaimer place/power outrank the contract Next", _test_next_priority)
	await _run_frame_case("WELCOME BACK shows the contracts line from a real replay", _test_welcome_back)
	_finish_suite("CONTRACTS UI")


func _card(game: VaultGame) -> Array:
	var orders := game.player_orders
	orders.refresh()
	return [orders.annex_box.visible, orders.annex_header.text, snappedf(orders.annex_bar.value, 0.0001), orders.deep_wing_button.visible, orders.contract_button.visible, orders.contract_button.disabled, orders.contract_auto_box.visible]


func _test_card_states() -> void:
	var game := _unlocked()
	_signable(game)
	var orders := game.player_orders
	var crew := game.get_alive_count()
	_assert_variants_equal(_card(game), [true, "CONTRACTS OPEN · %d crew" % crew, 1.0, false, true, false, true], "idle signable at rank 0")
	_assert_equal(orders.contract_button.text, "SIGN CONTRACT 1 · 200 salvage · 20 meals", "the button names contract 1")
	_assert_equal(orders.contract_button.tooltip_text, TOOLTIP_1, "the contract 1 tooltip")
	_assert_equal(str(orders.contract_button.name), "ContractSign", "named ContractSign")
	_assert_true(not orders.contract_button.flat and orders.contract_button.clip_text, "framed and clipped")
	_assert_equal(orders.contract_button.get_theme_font_size("font_size"), 12, "12 px")
	_assert_equal(orders.contract_button.custom_minimum_size.y, 32.0, "32 px tall")
	_assert_equal(str(orders.contract_auto_box.name), "ContractAuto", "the checkbox is ContractAuto")
	_assert_equal(orders.contract_auto_box.text, "AUTO-SIGN", "labelled AUTO-SIGN")
	_assert_equal(orders.contract_auto_box.get_theme_font_size("font_size"), 12, "12 px checkbox")
	game.contracts_done = 2
	_signable(game)
	_assert_variants_equal(_card(game), [true, "RANK 2 · SALVAGE DEPOT · %d crew" % crew, 1.0, false, true, false, true], "idle at rank 2")
	_assert_equal(orders.contract_button.text, "SIGN CONTRACT 3 · 340 salvage · 20 meals", "the button names contract 3")
	_assert_equal(orders.contract_button.tooltip_text, TOOLTIP_3, "the contract 3 tooltip")
	# Short: salvage, meals, blueprint, hungry.
	var floor := game.contract_meals_floor()
	_stock(game, 300, floor)
	_assert_variants_equal(_card(game), [true, "RANK 2 · SALVAGE DEPOT · %d crew" % crew, snappedf(300.0 / 404.0, 0.0001), false, true, true, true], "short on salvage: disabled, bar = salvage / (S + 64)")
	_assert_equal(orders.contract_button.tooltip_text, "Needs 404 salvage (keeps 64)\nCost · 340 salvage · 20 meals\n" + TOOLTIP_3, "the salvage reason")
	_stock(game, 403, floor)
	_card(game)
	_assert_true(orders.contract_button.disabled, "S+63: disabled")
	_stock(game, 404, floor - 1)
	_assert_variants_equal(_card(game), [true, "RANK 2 · SALVAGE DEPOT · %d crew" % crew, snappedf(float(floor - 1) / float(floor), 0.0001), false, true, true, true], "short on meals: bar = meals / floor")
	_assert_equal(orders.contract_button.tooltip_text, "Needs %d meals\nCost · 340 salvage · 20 meals\n" % floor + TOOLTIP_3, "the meals reason")
	_stock(game, 404, floor)
	var blueprint := _reclaimer(game, false)
	_card(game)
	_assert_true(orders.contract_button.disabled, "blueprint: disabled")
	_assert_equal(orders.contract_button.tooltip_text, "Waits for blueprints\nCost · 340 salvage · 20 meals\n" + TOOLTIP_3, "the blueprint reason")
	game.buildings.erase(blueprint)
	blueprint.free()
	game.residents[0].needs.food = VaultGame.ANNEX_HUNGRY_FOOD - 1.0
	_card(game)
	_assert_true(orders.contract_button.disabled, "hungry: disabled")
	_assert_equal(orders.contract_button.tooltip_text, "Waits while someone is hungry\nCost · 340 salvage · 20 meals\n" + TOOLTIP_3, "the hungry reason")
	_calm(game)
	_card(game)
	_assert_false(orders.contract_button.disabled, "calm again: enabled")
	# Running.
	_assert_true(game.sign_contract(), "fixture: contract 3 signs")
	game.contract_elapsed = 168.0
	_assert_variants_equal(_card(game), [true, "CONTRACT 3 · 3:12 left · RANK 2", snappedf(168.0 / 360.0, 0.0001), false, false, false, true], "running: countdown header, bar elapsed / D, button hidden")
	game.contract_elapsed = 359.95
	_card(game)
	_assert_equal(orders.annex_header.text, "CONTRACT 3 · 0:01 left · RANK 2", "the last tenth still reads 0:01")
	game.contract_elapsed = 0.0
	_card(game)
	_assert_equal(orders.annex_header.text, "CONTRACT 3 · 6:00 left · RANK 2", "a fresh contract reads 6:00")
	game.contract_elapsed = 359.95
	game._advance_contracts(0.1)
	_assert_variants_equal(_card(game), [true, "RANK 3 · RELAY STATION · %d crew" % crew, 1.0 if game.contract_signable() == "" else snappedf(clampf(float(game.food_system.salvage) / float(440 + 64), 0.0, 1.0), 0.0001), false, true, game.contract_signable() != "", true], "after the payoff: rank 3 idle")
	game.contracts_done = 999
	_assert_variants_equal(_card(game).slice(0, 2), [true, "RANK 999 · VAULT PRIME ★995 · %d crew" % crew], "rank 999 header")
	_assert_false(orders.contract_button.visible, "rank 999: no button")
	_dispose(game)


func _test_click() -> void:
	var game := _unlocked()
	_signable(game)
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	var button: Button = orders.contract_button
	_assert_true(button.is_visible_in_tree() and not button.disabled, "fixture: SIGN shows enabled")
	var salvage := game.food_system.salvage
	await _click(game, button)
	_assert_true(game.contract_active, "the click signed contract 1")
	_assert_equal(game.food_system.salvage, salvage - 200, "paid once")
	_assert_equal(game.status_message, "CONTRACT 1 signed: 200 salvage, 20 meals, back in 4:00.", "with its status")
	orders.refresh()
	await _layout()
	_assert_false(button.visible, "the button hides while it runs")
	_dispose(game)
	# A refresh between press and release must not eat the click.
	var held := _unlocked()
	_signable(held)
	held.player_orders.refresh()
	await _layout()
	var sign: Button = held.player_orders.contract_button
	var center := sign.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	held.get_viewport().push_input(motion, true)
	await process_frame
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = center
		event.global_position = center
		held.get_viewport().push_input(event, true)
		await process_frame
		if pressed:
			held.player_orders.refresh()
			held.player_orders.refresh()
			await process_frame
	_assert_true(held.contract_active, "a click held across refreshes still signs")
	_dispose(held)


func _test_auto_box() -> void:
	var game := _unlocked()
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	var box: CheckBox = orders.contract_auto_box
	_assert_true(box.is_visible_in_tree() and not box.button_pressed, "fixture: AUTO-SIGN shows, off")
	await _click(game, box)
	_assert_true(game.contract_auto, "a real click turns AUTO-SIGN on")
	orders.refresh()
	_assert_true(box.button_pressed, "the box shows it")
	await _click(game, box)
	_assert_false(game.contract_auto, "a second click turns it off")
	# A real replay, one tick per frame, so it is still running while the pointer clicks.
	game.away_ticks_per_frame = 1
	_assert_true(game.start_away_catchup(4800), "fixture: the replay starts")
	orders.refresh()
	await _layout()
	_assert_true(game.away_active(), "fixture: still away")
	_assert_true(box.disabled, "disabled while away")
	await _click(game, box)
	_assert_true(game.away_active(), "fixture: still away after the click")
	_assert_false(game.contract_auto, "a click while away changes nothing")
	while game.away_active():
		game._run_away_tick()
	orders.refresh()
	_assert_false(box.disabled, "enabled again once back")
	_dispose(game)


func _fits(control: Control, text: String, label: String) -> void:
	var font := control.get_theme_font("font")
	var size := control.get_theme_font_size("font_size")
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var style := control.get_theme_stylebox("normal")
	var pad := style.get_minimum_size().x if style != null else 0.0
	_assert_true(width + pad <= control.size.x + 0.5, "%s: '%s' fits (%.0f + %.0f in %.0f)" % [label, text, width, pad, control.size.x])


func _ten() -> VaultGame:
	var game := _wing_open(3, VaultGame.PERK_VOLUNTEER)
	_add(game, AR)
	_add(game, AR)
	_regrid(game)
	game = _unlocked(0, 200, game)
	_assert_equal(game.get_alive_count(), 10, "fixture: ten crew")
	game.selected_breach = false
	game.selected_resident_id = -1
	game.selected_building_id = -1
	return game


func _test_text_fit() -> void:
	var game := _ten()
	var orders := game.player_orders
	for n: int in [1, 9, 10, 20]:
		game.contracts_done = n - 1
		_stock(game, 9000, 500)
		orders.refresh()
		await _layout()
		_assert_true(orders.contract_button.is_visible_in_tree(), "fixture: the button shows for %d" % n)
		_fits(orders.contract_button, orders.contract_button.text, "contract %d" % n)
	game.contracts_done = 999
	orders.refresh()
	await _layout()
	_assert_equal(orders.annex_header.text, "RANK 999 · VAULT PRIME ★995 · 10 crew", "fixture: the widest header")
	_fits(orders.annex_header, orders.annex_header.text, "rank 999 header")
	game.contracts_done = 998
	_stock(game, 9000, 500)
	_assert_true(game.sign_contract(), "fixture: contract 999 signs")
	orders.refresh()
	await _layout()
	_fits(orders.annex_header, orders.annex_header.text, "contract 999 running header")
	_fits(orders.contract_auto_box, "AUTO-SIGN", "AUTO-SIGN")
	_dispose(game)


func _scroll_ok(game: VaultGame, label: String) -> void:
	game.player_orders.refresh()
	await _layout()
	var height := game.player_orders.right_scroll.size.y
	print("ROSTER %s: %.1f" % [label, height])
	_assert_true(height >= MIN_SCROLL_HEIGHT, "%s: the roster scroll keeps %d px (%.1f)" % [label, MIN_SCROLL_HEIGHT, height])


# An active player's late vault: every fixture with a Mk II already fitted, so no "Also:" offer line.
func _fit_everything(game: VaultGame) -> void:
	var target: VaultBuilding = game.player_orders._upgrade_offer_target()
	var guard := 0
	while target != null and guard < 40:
		guard += 1
		target.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
		target = game.player_orders._upgrade_offer_target()
	for building: VaultBuilding in game.buildings:
		if building.complete and building.upgrade_tier < VaultBuilding.UPGRADE_TIER_MAX and building.get_upgrade_cost() > 0:
			building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX


func _also_shown(game: VaultGame) -> bool:
	for label: Label in game.player_orders.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text.begins_with("Also:"):
			return true
	return false


# Every roster row scrolls fully into the scroll's view, rows never overlap, and the scroll sits below the
# summary column (the Annex card and the Also line) without overlapping it.
func _assert_rows_reachable(game: VaultGame, label: String) -> void:
	var orders := game.player_orders
	var scroll: ScrollContainer = orders.right_scroll
	var rows: Array[Control] = []
	for child: Node in orders.roster_box.get_children():
		if child is Button and not child.is_queued_for_deletion() and (child as Control).visible:
			rows.append(child as Control)
	_assert_equal(rows.size(), game.residents.size(), "%s: one roster row per resident" % label)
	var card_bottom := orders.annex_box.get_global_rect().end.y
	_assert_true(scroll.get_global_rect().position.y >= card_bottom - 0.5, "%s: the roster scroll starts below the Contracts card" % label)
	for index in rows.size():
		if index > 0:
			_assert_true(rows[index].get_global_rect().position.y >= rows[index - 1].get_global_rect().end.y - 0.5, "%s: row %d does not overlap row %d" % [label, index + 1, index])
		scroll.ensure_control_visible(rows[index])
		await _layout()
		var view := scroll.get_global_rect()
		var rect := rows[index].get_global_rect()
		_assert_true(rect.position.y >= view.position.y - 0.5 and rect.end.y <= view.end.y + 0.5, "%s: row %d scrolls fully into view (%s in %s)" % [label, index + 1, str(rect), str(view)])
	scroll.scroll_vertical = 0
	await _layout()


func _test_roster_room() -> void:
	var game := _ten()
	# Director ruling (Option 1): while the transient "Also: fit X Mk II" nudge shows, the roster keeps
	# >= 125 px (b642fc40's BEGIN card with it measures 149 px) and every row stays reachable, no overlap.
	_signable(game)
	game.player_orders.refresh()
	await _layout()
	_assert_true(_also_shown(game), "fixture: the Also line shows at ten crew")
	var also_height := game.player_orders.right_scroll.size.y
	print("ROSTER with the Also line: %.1f" % also_height)
	_assert_true(also_height >= 125.0, "with the Also line the roster scroll keeps 125 px (%.1f)" % also_height)
	await _assert_rows_reachable(game, "with the Also line")
	_fit_everything(game)
	_signable(game)
	game.player_orders.refresh()
	await _layout()
	_assert_false(_also_shown(game), "fixture: no Also line once everything is fitted")
	await _scroll_ok(game, "idle signable")
	_stock(game, 10, 500)
	await _scroll_ok(game, "short")
	_signable(game)
	_assert_true(game.sign_contract(), "fixture: signs")
	await _scroll_ok(game, "running")
	game.contract_auto = true
	await _scroll_ok(game, "running with AUTO-SIGN")
	game.contract_active = false
	game.contracts_done = 999
	await _scroll_ok(game, "rank 999")
	_dispose(game)


func _rects(box: Control, skip: Array) -> Array:
	var rects := [box.get_global_rect()]
	for child: Node in box.get_children():
		if child in skip:
			continue
		var control := child as Control
		rects.append([control.name, control.visible, control.get_global_rect()])
	return rects


func _assert_same_without_contracts(game: VaultGame, label: String) -> void:
	var orders := game.player_orders
	orders.refresh()
	await _layout()
	var skip := [orders.contract_button, orders.contract_auto_row]
	for control: Control in skip:
		_assert_false(control.visible, "%s: %s is hidden" % [label, control.name])
	var with_controls := _rects(orders.annex_box, skip)
	var min_with := orders.annex_box.get_combined_minimum_size()
	for control: Control in skip:
		orders.annex_box.remove_child(control)
	orders.annex_box.queue_sort()
	await _layout()
	_assert_equal(orders.annex_box.get_combined_minimum_size(), min_with, "%s: the card's minimum size is unchanged" % label)
	_assert_variants_equal(_rects(orders.annex_box, skip), with_controls, "%s: every card row keeps its rect" % label)
	for control: Control in skip:
		orders.annex_box.add_child(control)
	orders.refresh()


func _test_pre_completion() -> void:
	var pre := _running()
	pre.annex_meals = 5
	pre.annex_salvage = 30
	await _assert_same_without_contracts(pre, "pre-Annex")
	_dispose(pre)
	var idle := _annex_open()
	idle.food_system.salvage = 500
	await _assert_same_without_contracts(idle, "Annex open, BEGIN showing")
	_assert_true(idle.player_orders.deep_wing_button.visible, "the BEGIN button still shows")
	_assert_true(idle.begin_deep_wing(), "fixture: begin")
	idle.deep_wing_meals = 12
	await _assert_same_without_contracts(idle, "Deep Wing funding")
	idle.deep_wing_stage = idle.deep_wing_stages() - 1
	idle.deep_wing_active = false
	idle.food_system.salvage = 5000
	await _assert_same_without_contracts(idle, "the last stage still to begin")
	_assert_false(idle.contracts_unlocked(), "not unlocked one stage short")
	_dispose(idle)


func _test_next_strings() -> void:
	var game := _calm_fallback()
	game.deep_wing_stage = game.deep_wing_stages()
	for count in 2:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for count in 4:
		var machine := _reclaimer(game)
		machine.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	_regrid(game)
	_assert_true(game.contracts_unlocked(), "fixture: contracts open")
	_signable(game)
	var step := game.player_orders.keep_running_default_step()
	_assert_equal(step.text, "Next: YOU sign Contract 1 · THEY run it", "signable: the sign line")
	_assert_equal(step.tool, "select", "the select tool")
	_assert_equal(_next(game), "Next: YOU sign Contract 1 · THEY run it", "the live Next label shows it")
	_assert_true(game.sign_contract(), "fixture: signs")
	_assert_equal(game.player_orders.keep_running_default_step().text, "Next: YOU keep the vault running · THEY run Contract 1", "running: the run line")
	game.contract_elapsed = 239.95
	game._advance_contracts(0.1)
	game.food_system.salvage = 100
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.RECLAIMER_NEXT.more % [5, 5], "rank 1: the new slot leads")
	game.food_system.salvage = 10
	_assert_equal(game.player_orders.keep_running_default_step().text, "Next: YOU keep the vault running · THEY earn salvage for Contract 2", "short: the earn line names contract 2")
	game.contracts_done = 999
	game.prime_expansion = 3
	game.prime_broker = 3
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.RECLAIMER_NEXT.full, "999: the old keep-running line")
	_dispose(game)


func _test_next_priority() -> void:
	# Reclaimer place: a free slot outranks a signable contract.
	var game := _calm_fallback()
	game.deep_wing_stage = game.deep_wing_stages()
	game.contracts_done = 1
	for count in 3:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for count in 4:
		_reclaimer(game).upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	_regrid(game)
	_signable(game)
	_assert_equal(game.contract_signable(), "", "fixture: signable")
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.RECLAIMER_NEXT.more % [5, 5], "placing Reclaimer 5 outranks signing")
	_assert_false(_next(game).contains("Contract"), "the live Next never shows the sign line over the slot: %s" % _next(game))
	_dispose(game)
	# Reclaimer power: a shed Reclaimer's Charge Node outranks signing.
	game = _calm_fallback()
	game.deep_wing_stage = game.deep_wing_stages()
	for count in 4:
		_reclaimer(game).upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	var guard := 0
	_regrid(game)
	while game.power_grid.shed_count == 0 and guard < 12:
		guard += 1
		_add(game, VaultBuilding.Kind.GROW_TRAY)
		_regrid(game)
	_signable(game)
	_assert_true(game.power_grid.shed_count > 0, "fixture: a Reclaimer is shed")
	_assert_false(str(game.player_orders.keep_running_default_step().text).contains("Contract"), "the power fix outranks signing: %s" % game.player_orders.keep_running_default_step().text)
	_assert_false(_next(game).contains("Contract"), "the live Next never shows the sign line over the power fix: %s" % _next(game))
	_dispose(game)
	# Mk II: an affordable fit outranks the sign line on the live label.
	game = _unlocked()
	for count in 2:
		_add(game, VaultBuilding.Kind.GENERATOR)
	for count in 4:
		_reclaimer(game)
	_regrid(game)
	_signable(game)
	# The Mk II rewrite waits for crew idle IDLE_CREW_WINDOW_S, as it does over the old fallback.
	var now: float = game.player_orders._survival_tip_sim_time()
	for resident: VaultResident in game.residents:
		resident.state = "Idle"
		game.player_orders._idle_crew_since[resident.get_instance_id()] = now - PlayerOrders.IDLE_CREW_WINDOW_S
	_assert_equal(game.player_orders.keep_running_default_step().text, "Next: YOU sign Contract 1 · THEY run it", "fixture: the calm fallback is the sign line")
	var text: String = game.player_orders._choose_salvage_next_step(game.player_orders.keep_running_default_step()).text
	_assert_true(text.contains("Mk II"), "an affordable Mk II fit outranks signing: %s" % text)
	_assert_false(text.contains("Contract"), "the sign line does not show over Mk II")
	_dispose(game)
	# Milestones: a live milestone next_text leads.
	game = _unlocked()
	for kind: int in [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	for count in 4:
		_reclaimer(game).upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	_regrid(game)
	_calm(game)
	var left := DayCycle.SECONDS_PER_DAY - fmod(game.keep_running_seconds, DayCycle.SECONDS_PER_DAY) + 0.05
	game._advance_keep_running(left)
	_signable(game)
	var status := game.milestone_status()
	if game.milestones_active() and not str(status.next_text).is_empty():
		_assert_equal(game.player_orders.keep_running_default_step().text, str(status.next_text), "a milestone Next outranks the sign line")
		_assert_false(_next(game).contains("Contract"), "the live Next never shows the sign line over a milestone: %s" % _next(game))
	else:
		_assert_true(false, "fixture: a milestone names its Next")
	_dispose(game)
	# Comfort.
	game = _unlocked()
	_signable(game)
	for building: VaultBuilding in game.buildings.duplicate():
		if building.kind == VaultBuilding.Kind.MEDICAL_BED:
			game.buildings.erase(building)
			building.free()
	_assert_true(game.comfort_pending(), "fixture: a comfort is missing")
	_assert_equal(game.player_orders.keep_running_default_step().text, PlayerOrders.COMFORT_TEXT.next, "comfort outranks the sign line")
	_assert_false(_next(game).contains("Contract"), "the live Next never shows the sign line over comfort: %s" % _next(game))
	_dispose(game)


func _test_welcome_back() -> void:
	var game := _unlocked()
	for kind: int in [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
		_add(game, kind)
	_regrid(game)
	_stock(game, 2000, 600)
	game.contracts_done = 3
	_assert_true(game.sign_contract(), "fixture: contract 4 signs")
	game.contract_elapsed = 300.0
	var report := game.run_away_catchup(1200)
	_assert_false(report.rolled_back, "nothing rolled back")
	_assert_variants_equal(report.contracts, [4], "contract 4 finished in the replay")
	game.away_finished.emit(report)
	await _layout()
	var found := false
	for label: Label in game.player_orders.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text == "Contracts done · 4 · rank 4 DEEP HUB":
			found = true
	_assert_true(found, "WELCOME BACK shows 'Contracts done · 4 · rank 4 DEEP HUB'")
	_dispose(game)
