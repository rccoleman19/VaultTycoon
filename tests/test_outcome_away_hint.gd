extends "res://tests/reclaimer_base.gd"

const CAPTION := "KEEP RUNNING · Your vault can keep going while you are away."
const TOOLTIP := "Away progress starts after 5+ minutes away, up to 12 vault days.\nCatch-up stops early if your crew needs you."


# Count identical rewrites as well as changes to the private files.
class Slots extends SaveLoad:
	var writes: Array[String] = []

	func save_snapshot(snapshot: Dictionary, path := DEFAULT_PATH) -> Dictionary:
		writes.append(path)
		return super.save_snapshot(snapshot, path)


class Records extends WingRecords:
	var writes := 0

	func _write(document: Dictionary, status: int) -> bool:
		writes += 1
		return super._write(document, status)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("pre-win BUILD row", _build_row)
	await _run_frame_case("fresh Day 7 offer, layout and KEEP RUNNING transition", _fresh)
	await _run_frame_case("loaded win, missing records and seed zero", _loaded)
	_run_case("REPLAY WING goal still offers away progress", _replay_goal)
	for refused: bool in [false, true]:
		_run_case(("newer" if refused else "failed") + " win save and manual SAVE retry", _retry.bind(refused))
	_run_case("win, death recap, ordinary loss and win on the same panel", _lifecycle)
	_run_case("refresh checks the visible offer and live outcome state", _gates)
	await _run_frame_case("crowded win, repeated shows and confirmation focus", _crowded)
	_finish_suite("OUTCOME AWAY HINT")


func _game(wing := 4242) -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	game.tree_exiting.connect(func() -> void:
		for path: String in [game.records_path, game.best_path, game.audio_prefs_path]:
			_remove_test_save(path), CONNECT_ONE_SHOT)
	PrivateSave.apply(game)
	game.records_path = game.save_path + ".records"
	game.best_path = game.save_path + ".best"
	game.audio_prefs_path = game.save_path + ".cfg"
	game.idle_start_prefs_path = game.audio_prefs_path
	game.get_node("SaveLoad").set_script(Slots)
	game._wing_records = Records.new()
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	game.set_process(false)
	game.new_game(false, wing)
	game.begin_shift()
	_calm(game)
	return game


func _win(game: VaultGame, opened := false) -> void:
	var hatch := game.breach_system
	hatch.advance(0.0, hatch.get_open_at() if opened else hatch.warning_at)
	hatch.patch_delivered = BreachSystem.PATCH_COST
	hatch.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	game.step_simulation(1.0)
	_assert_true(game.ended and game.outcome == "win" and game.player_orders.outcome_panel.is_visible_in_tree(), "Day 7 win panel")


func _hint(ui: PlayerOrders, shown: bool, context: String) -> Label:
	var matches := ui.outcome_panel.find_children("OutcomeAwayHint", "Label", true, false)
	_assert_equal(matches.size(), 1, context + " has one hint")
	if matches.is_empty():
		return null
	var hint := matches[0] as Label
	_assert_equal(hint.visible, shown, context + " local visibility")
	_assert_equal(hint.is_visible_in_tree(), shown, context + " on screen")
	if shown:
		_assert_equal(hint.text, CAPTION, context + " caption")
		_assert_true(ui.keep_running_button.is_visible_in_tree(), context + " offer visible")
		_assert_equal(ui.keep_running_button.text, "KEEP RUNNING", context + " button")
		_assert_equal(ui.keep_running_button.tooltip_text, TOOLTIP, context + " tooltip")
	return hint


func _disk(game: VaultGame) -> Dictionary:
	var files := {}
	for base: String in [game.save_path, game.checkpoint_path, game.records_path, game.best_path, game.audio_prefs_path]:
		for suffix: String in ["", ".tmp", ".bak"]:
			var path := base + suffix
			if FileAccess.file_exists(path):
				files[path] = FileAccess.get_file_as_bytes(path)
	return files


func _geometry(ui: PlayerOrders, context: String) -> void:
	await _layout()
	var hint := _hint(ui, true, context)
	if hint == null:
		return
	var panel := ui.outcome_panel.get_global_rect()
	var content := ui.outcome_goal_label.get_parent() as VBoxContainer
	_assert_equal(panel.size.x, 520.0, context + " panel width")
	_assert_true(Rect2(0, 0, 1280, 720).encloses(panel), context + " panel inside viewport")
	_assert_equal(hint.get_line_count(), 1, context + " one line")
	_assert_equal(hint.get_visible_line_count(), 1, context + " one rendered line")
	_assert_equal(hint.autowrap_mode, TextServer.AUTOWRAP_OFF, context + " no wrap")
	var width := hint.get_theme_font("font").get_string_size(CAPTION, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var spare := minf(content.size.x, hint.size.x) - width
	_assert_true(spare >= 12.0, "%s caption has %.1f px spare" % [context, spare])
	_assert_true(hint.size.y >= hint.get_minimum_size().y, context + " full line height")
	var bottom := panel.position.y
	for child: Control in content.get_children():
		if child.visible:
			var bounds := child.get_global_rect()
			_assert_true(panel.encloses(bounds) and bounds.position.y >= bottom, context + " ordered inside panel " + child.name)
			bottom = bounds.end.y
	var buttons: Array[Rect2] = []
	for button: Button in ui.outcome_panel.find_children("*", "Button", true, false):
		if button.is_visible_in_tree():
			var rect := button.get_global_rect()
			_assert_true(panel.encloses(rect) and not rect.intersects(hint.get_global_rect()), context + " clear of hint " + button.text)
			for other: Rect2 in buttons:
				_assert_false(rect.intersects(other), context + " no overlap " + button.text)
			buttons.append(rect)
	print("[LAYOUT] %s panel=%s caption=%.1f spare=%.1f" % [context, panel.size, width, spare])


func _build_row() -> void:
	var game := _game()
	var ui := game.player_orders
	ui._set_architect_tab("build")
	ui.refresh()
	await _layout()
	_hint(ui, false, "pre-win")
	var row: HBoxContainer = ui.architect_category_rows["build"]
	_assert_equal(row.get_theme_constant("separation"), 5, "BUILD spacing")
	var tools := []
	for button: Button in row.get_children():
		if button.is_visible_in_tree():
			tools.append([button.text, button.get_global_rect()])
	_assert_equal(tools, [
		["BUNK $8", Rect2(9, 603, 80, 40)], ["LUMEN $5", Rect2(94, 603, 90, 40)],
		["CHARGE $18", Rect2(189, 603, 104, 40)], ["GROW $12", Rect2(298, 603, 90, 40)],
		["NUTRI $10", Rect2(393, 603, 96, 40)], ["AIR $14", Rect2(494, 603, 86, 40)],
		["MED $8", Rect2(585, 603, 82, 40)], ["REC $8", Rect2(672, 603, 82, 40)],
	], "pre-win BUILD tools and positions")
	_dispose(game)


func _fresh() -> void:
	var game := _game()
	var ui := game.player_orders
	var slots := game.save_load as Slots
	var records := game.wing_records() as Records
	slots.writes.clear()
	_win(game)
	_assert_equal(slots.writes, [game.save_path], "win writes only the primary once")
	_assert_equal(records.writes, 1, "one finish record")
	_assert_equal(game.peek_save().get("outcome"), "win", "saved win")
	var hint := _hint(ui, true, "fresh")
	if hint != null:
		_assert_equal(hint.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER, "centered")
		_assert_equal(hint.get_theme_font_size("font_size"), 14, "caption size")
		_assert_equal(hint.get_theme_color("font_color"), Color("75d4b4"), "teal")
		_assert_equal(hint.focus_mode, Control.FOCUS_NONE, "no focus")
		_assert_equal(hint.mouse_filter, Control.MOUSE_FILTER_IGNORE, "ignores mouse")
	await _geometry(ui, "fresh")
	slots.writes.clear()
	ui.keep_running_button.pressed.emit()
	_assert_true(game.keep_running and not game.ended and not game.user_paused and game.outcome == "", "live vault")
	_assert_equal([game.keep_running_day(), game.keep_running_seconds], [8, 0.0], "Day 8 starts at zero")
	_assert_equal(slots.writes, [game.checkpoint_path, game.save_path], "normal continuation saves")
	_assert_true(game.peek_save().has("keep_running"), "live progress saved")
	_assert_false(ui.outcome_panel.visible, "win dismissed")
	_hint(ui, false, "live vault")
	for resident: VaultResident in game.residents:
		resident.kill()
	_assert_true(game.keep_running and game.ended and game.outcome == "loss" and ui.outcome_panel.visible, "Keep Running loss")
	_hint(ui, false, "Keep Running loss")
	_dispose(game)


func _loaded() -> void:
	var game := _game()
	_win(game)
	game.new_game(false, 123)
	var before := _disk(game)
	var slots := game.save_load as Slots
	slots.writes.clear()
	_assert_true(game.load_game() and game.can_keep_running(), "saved win loaded")
	await _geometry(game.player_orders, "loaded")
	_assert_equal(slots.writes, [], "LOAD does not resave")
	_assert_equal((game.wing_records() as Records).writes, 1, "LOAD never resubmits")
	_assert_equal(_disk(game), before, "LOAD leaves private files alone")
	_remove_test_save(game.records_path)
	game.new_game(false, 123)
	_assert_true(game.load_game() and game.can_keep_running(), "saved win without records")
	_assert_false(game.player_orders.outcome_goal_label.visible, "no goal without records")
	_hint(game.player_orders, true, "missing records")
	_dispose(game)

	game = _game(0)
	_win(game)
	_assert_false(game.records_enabled(), "seed zero has no records")
	_assert_equal([game.player_orders.outcome_goal_label.visible, game.player_orders.outcome_goal_label.text], [true, "NEXT GOAL · NEW WING · Numbered wings keep your records"], "seed zero win points to numbered wings")
	_hint(game.player_orders, true, "seed zero")
	_dispose(game)


func _replay_goal() -> void:
	var game := _game()
	_assert_true(game.wing_records().record(4242, true, 1, 11, 7, true), "prior Annex")
	_win(game, true)
	_assert_equal(game.player_orders.outcome_goal_label.text, "NEXT GOAL · REPLAY WING · Earn ★★★ for RELAY LUMEN", "replay recommendation")
	_hint(game.player_orders, true, "replay goal")
	game.player_orders.show_outcome(true, game.get_alive_count())
	_hint(game.player_orders, true, "repeat with replay goal")
	_dispose(game)


func _retry(refused: bool) -> void:
	var game := _game()
	var ui := game.player_orders
	# A future slot exercises the real refusal gate. A directory blocks the temporary write.
	var blocker := game.save_path if refused else game.save_path + ".tmp"
	if refused:
		var file := FileAccess.open(blocker, FileAccess.WRITE)
		file.store_string('{"version":5}')
		file.close()
	else:
		_assert_equal(DirAccess.make_dir_absolute(blocker), OK, "block temporary file")
	_win(game)
	_assert_equal([game.outcome_save_failed, game.outcome_save_refused], [not refused, refused], "win save result")
	_hint(ui, false, "unsaved win")
	_assert_true(ui.keep_running_button.is_visible_in_tree() and not ui.keep_running_button.disabled, "continuation still offered")
	_assert_equal(ui.keep_running_button.tooltip_text, TOOLTIP, "offer keeps tooltip")
	_assert_equal(DirAccess.remove_absolute(blocker), OK, "restore writable slot")
	# A different write clears the mutable refusal flag without saving this win to the primary.
	_assert_true(game.save_game(false, game.checkpoint_path) and not game.save_refused_newer, "checkpoint succeeds")
	ui.refresh_win_text(game.get_alive_count())
	_hint(ui, false, "unresolved primary")
	var changes := []
	ui.outcome_panel.visibility_changed.connect(func() -> void: changes.append(ui.outcome_panel.visible))
	var save := ui.architect_category_rows["menu"].get_child(0) as Button
	_assert_equal(save.text, "SAVE", "manual SAVE action")
	save.pressed.emit()
	_assert_equal(changes, [], "panel never closes or reopens")
	_assert_false(game.outcome_save_failed or game.outcome_save_refused, "retry resolved")
	_assert_equal(game.peek_save().get("outcome"), "win", "retry saved the win")
	_hint(ui, true, "successful SAVE retry")
	_dispose(game)


func _lifecycle() -> void:
	var game := _game()
	var ui := game.player_orders
	_win(game)
	var hint := _hint(ui, true, "first win")
	ui.hide_outcome()
	_hint(ui, false, "hidden outcome")
	ui.show_outcome(true, game.get_alive_count())
	_hint(ui, true, "reshown win")
	game.new_game(false, 4242)
	game.begin_shift()
	game.residents[0].kill()
	_assert_true(game.outcome == "death" and ui.outcome_resume_button.is_visible_in_tree(), "resumable death recap")
	_hint(ui, false, "death recap")
	for resident: VaultResident in game.residents:
		if resident.alive:
			resident.kill()
	_assert_true(game.ended and game.outcome == "loss" and not game.keep_running and ui.outcome_panel.visible, "ordinary loss")
	_hint(ui, false, "ordinary loss")
	_assert_equal(root.gui_get_focus_owner(), ui.outcome_retry_button, "retry retains focus")
	game.new_game(false, 4242)
	game.begin_shift()
	_calm(game)
	_win(game)
	_assert_equal(_hint(ui, true, "second win"), hint, "one persistent label across outcomes")
	_dispose(game)


func _gates() -> void:
	var game := _game()
	var ui := game.player_orders
	_win(game)
	# Keep the offer visible while isolating each gate on the direct retry refresh path.
	var blockers := {"ended": false, "outcome": "death", "keep_running": true, "_away_running": true}
	for field: String in blockers:
		var original: Variant = game.get(field)
		game.set(field, blockers[field])
		ui.refresh_win_text(game.get_alive_count())
		_hint(ui, false, field)
		game.set(field, original)
		ui.refresh_win_text(game.get_alive_count())
		_hint(ui, true, field + " restored")
	ui.keep_running_button.visible = false
	ui.refresh_win_text(game.get_alive_count())
	_hint(ui, false, "no offer")
	ui.show_outcome(true, game.get_alive_count())
	_hint(ui, true, "offer restored")
	ui.hide_outcome()
	ui.refresh_win_text(game.get_alive_count())
	_hint(ui, false, "refresh while hidden")
	_dispose(game)


func _crowded() -> void:
	var game := _game()
	var ui := game.player_orders
	var content := ui.outcome_goal_label.get_parent() as VBoxContainer
	var hint := _hint(ui, false, "before first outcome")
	game.wing_perk = VaultGame.PERK_PROVISIONING
	game.wing_orders_claimed.append(VaultGame.ORDER_FIT_GROW_MK2)
	_add(game, VaultBuilding.Kind.GENERATOR).upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	game.residents[0].alive = false
	# Keep the survivor from eating or taking a break during the final ticks.
	game.residents[1].drafted = true
	game.residents[1].needs.mood = 1.0
	game.residents[1].needs.food = 1.0
	_win(game, true)
	_assert_equal(game.peek_save().get("outcome"), "win", "crowded win is loadable for confirmation")
	_assert_equal(ui.crew_grade().reasons.size(), 4, "all four rating reasons")
	_assert_true("with PROVISIONING" in ui.outcome_record.text and "UNLOCKED" in ui.outcome_record.text, "perk and fresh unlock")
	_assert_true(ui.outcome_best.visible and ui.outcome_invested.visible and ui.outcome_goal_label.visible, "Best, investment and goal")
	_assert_equal(ui.outcome_goal_label.text, "NEXT GOAL · KEEP RUNNING · Open the Annex to welcome Eko", "crowded goal")
	await _geometry(ui, "crowded")
	var children := content.get_children()
	_assert_equal(content.get_child(ui.outcome_goal_label.get_index() + 1), ui._outcome_legacy_row, "goal directly above legacy row")
	_assert_equal(ui._outcome_legacy_row.get_children().map(func(b): return b.text), ["LOAD LAST CHECKPOINT", "NEW WING", "REPLAY WING"], "legacy order")
	_assert_equal(content.get_child(-2), hint, "caption immediately above final row")
	_assert_equal(content.get_child(-1).name, &"KeepRunningRow", "last row")
	_assert_equal(content.get_child(-1).get_children(), [ui.keep_running_button], "KEEP RUNNING alone")
	_assert_equal(ui.outcome_replay_button.find_next_valid_focus(), ui.keep_running_button, "tab skips caption")
	_assert_equal(ui.keep_running_button.find_prev_valid_focus(), ui.outcome_replay_button, "reverse tab skips caption")
	var slots := game.save_load as Slots
	var records := game.wing_records() as Records
	slots.writes.clear()
	records.writes = 0
	var before := _disk(game)
	for path: String in [game.save_path, game.checkpoint_path, game.records_path]:
		_assert_true(before.has(path), "private file present " + path)
	for button: Button in [ui.outcome_replay_button, ui._outcome_legacy_row.get_child(1)]:
		button.grab_focus()
		ui.show_outcome(true, game.get_alive_count())
		_assert_equal(root.gui_get_focus_owner(), button, "repeat show keeps focus")
		button.pressed.emit()
		await _layout()
		_assert_true(ui.briefing_confirm_panel.is_visible_in_tree(), "protected win confirmation")
		_assert_equal(ui.briefing_overlay.get_index(), ui.outcome_panel.get_index() + 1, "confirmation above outcome")
		_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_cancel_button, "cancel focused")
		ui.briefing_confirm_cancel_button.pressed.emit()
		await _layout()
		_assert_false(ui.is_new_shift_confirm_open(), "confirmation dismissed")
		_assert_equal(root.gui_get_focus_owner(), button, "cancel restores focus")
		_assert_equal(_hint(ui, true, "after cancel"), hint, "persistent caption")
		_assert_equal(content.get_children(), children, "same controls in the same order")
	_assert_equal(slots.writes, [], "presentation never writes save or checkpoint")
	_assert_equal(records.writes, 0, "presentation never writes records")
	_assert_equal(_disk(game), before, "presentation preserves every private file byte")
	_dispose(game)
