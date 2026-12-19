extends "res://tests/test_outcome_away_hint.gd"

# Inherit _game's PrivateSave slots, private records, Best and preferences, and
# _win's simulation step across the Day 7 boundary.
const INTRO := "NEXT GOAL · NEW WING · Numbered wings keep your records"
const NUMBERED := "NEXT GOAL · KEEP RUNNING · Open the Annex for RELAY LUMEN"


class RecordProbe extends Records:
	var reads := 0

	func read() -> Dictionary:
		reads += 1
		return super.read()

	# Even a lookup rejected before disk access is unnecessary for seed zero.
	func get_record(wing_seed: int, sublevel := BASE_SUBLEVEL) -> Dictionary:
		reads += 1
		return super.get_record(wing_seed, sublevel)


class BestProbe extends WingBest:
	var writes := 0

	func _write(document: Dictionary, status: int) -> bool:
		writes += 1
		return super._write(document, status)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _run_frame_case("intro win, focus and read-only presentation", _intro_win)
	await _run_frame_case("four reasons and Mk II investment", _intro_crowded)
	_run_case("LOAD replaces a numbered goal, with or without wing_seed", _intro_load)
	_run_case("failed win save", _intro_unsaved.bind(false))
	_run_case("refused win save", _intro_unsaved.bind(true))
	_run_case("independent presentation guards", _intro_guards)
	_run_case("resumable and doomed deaths, ordinary loss", _intro_loss)
	_run_case("Keep Running, away replay, rollback and live loss", _intro_running)
	_run_case("numbered goals and unavailable records", _numbered_goals)
	await _run_frame_case("NEW WING confirmation to live crew rating", _intro_departure)
	_finish_suite("INTRO WING GOAL")


func _goal(game: VaultGame, expected: String, context: String) -> void:
	var label := game.player_orders.outcome_goal_label
	var shown := not expected.is_empty()
	_assert_equal(label.text, expected, context + " text")
	_assert_equal([label.visible, label.is_visible_in_tree()], [shown, shown], context + " visibility")


func _intro_win() -> void:
	var game := _game(0)
	var ui := game.player_orders
	var records := RecordProbe.new()
	var best := BestProbe.new()
	game._wing_records = records
	game._wing_best = best
	_goal(game, "", "before win")
	_win(game)
	_goal(game, INTRO, "fresh seed zero win")
	_assert_false(game.records_enabled() or ui.outcome_record.visible or ui.outcome_best.visible, "no record or Best")
	_assert_equal([records.reads, records.writes, best.writes], [0, 0, 0], "intro win bypasses records and Best")
	var goal := ui.outcome_goal_label
	var content := goal.get_parent()
	var row := ui._outcome_legacy_row
	var new_wing := row.get_child(1) as Button
	_assert_equal(goal.get_theme_font_size("font_size"), 14, "goal size")
	_assert_equal(goal.get_theme_color("font_color"), Color("75d4b4"), "goal colour")
	_assert_equal(goal.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER, "centred")
	_assert_equal(goal.focus_mode, Control.FOCUS_NONE, "goal cannot take focus")
	_assert_equal(goal.mouse_filter, Control.MOUSE_FILTER_IGNORE, "mouse passes through goal")
	_assert_equal(content.get_child(goal.get_index() + 1), row, "goal directly above legacy actions")
	_assert_equal(row.get_children().map(func(b): return b.text), ["LOAD LAST CHECKPOINT", "NEW WING", "REPLAY WING"], "action order")
	_assert_false(ui.outcome_replay_button.visible, "no replay on seed zero")
	_assert_equal(content.get_child(-2), ui.outcome_away_hint, "caption above final row")
	_assert_equal(content.get_child(-1).get_children(), [ui.keep_running_button], "Keep Running alone in last row")
	await _measure(ui, "plain")
	_assert_equal(ui.outcome_load_button.find_next_valid_focus(), new_wing, "Tab from Load")
	_assert_equal(new_wing.find_prev_valid_focus(), ui.outcome_load_button, "Shift-Tab to Load")
	_assert_equal(new_wing.find_next_valid_focus(), ui.keep_running_button, "Tab skips hidden Replay and caption")
	_assert_equal(ui.keep_running_button.find_prev_valid_focus(), new_wing, "Shift-Tab to New Wing")

	var slots := game.save_load as Slots
	slots.writes.clear()
	var files := _disk(game)
	var snapshot := game.create_snapshot()
	var children := content.get_children()
	for button: Button in [ui.outcome_load_button, new_wing, ui.keep_running_button]:
		button.grab_focus()
		ui.show_outcome(true, game.get_alive_count())
		_goal(game, INTRO, "repeat win")
		_assert_equal(root.gui_get_focus_owner(), button, "repeat preserves focus on " + button.text)
	ui.hide_outcome()
	_goal(game, "", "hide clears goal")
	ui.show_outcome(true, game.get_alive_count())
	_goal(game, INTRO, "reshown win")
	_assert_equal(content.get_children(), children, "same controls in the same order")
	_assert_equal(ui.outcome_panel.find_children("OutcomeGoal", "Label", true, false), [goal], "one persistent goal")
	_assert_equal(slots.writes, [], "no save or checkpoint writes")
	_assert_equal([records.reads, records.writes, best.writes], [0, 0, 0], "presentation bypasses stores")
	_assert_equal(_disk(game), files, "private files unchanged")
	_assert_variants_equal(snapshot, game.create_snapshot(), "presentation leaves snapshot unchanged")
	_dispose(game)


func _intro_crowded() -> void:
	var game := _game(0)
	_add(game, VaultBuilding.Kind.GENERATOR).upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	game.residents[0].alive = false
	game.residents[1].drafted = true
	game.residents[1].needs.mood = 1.0
	game.residents[1].needs.food = 1.0
	_win(game, true)
	_assert_equal(game.player_orders.crew_grade().reasons.size(), 4, "four rating reasons")
	_assert_true(game.player_orders.outcome_invested.is_visible_in_tree(), "Mk II investment shown")
	_goal(game, INTRO, "crowded win")
	await _measure(game.player_orders, "crowded")
	_dispose(game)


func _measure(ui: PlayerOrders, context: String) -> void:
	await _layout()
	var goal := ui.outcome_goal_label
	var hint := _hint(ui, true, context)
	var panel := ui.outcome_panel.get_global_rect()
	var content := goal.get_parent() as VBoxContainer
	var size := goal.get_theme_font_size("font_size")
	var width := goal.get_theme_font("font").get_string_size(goal.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var usable := content.size.x
	var caption_width := hint.get_theme_font("font").get_string_size(hint.text, HORIZONTAL_ALIGNMENT_LEFT, -1, hint.get_theme_font_size("font_size")).x
	var spare := minf(usable, hint.size.x) - caption_width
	var overlaps: Array[String] = []
	var bottom := panel.position.y
	for child: Control in content.get_children():
		if child.is_visible_in_tree():
			var bounds := child.get_global_rect()
			_assert_true(panel.encloses(bounds), context + " inside panel " + child.name)
			if bounds.position.y < bottom:
				overlaps.append(child.name)
			bottom = bounds.end.y
	var buttons: Array[Rect2] = []
	for button: Button in ui.outcome_panel.find_children("*", "Button", true, false):
		if button.is_visible_in_tree():
			var rect := button.get_global_rect()
			_assert_true(button.get_parent().get_global_rect().encloses(rect), context + " inside row " + button.text)
			for other: Rect2 in buttons:
				if rect.intersects(other):
					overlaps.append(button.text)
			buttons.append(rect)
	print("[LAYOUT] %s text=\"%s\" font=%d width=%.1f usable=%.1f limit=%.1f lines=%d panel=%s label=%s caption=%s visible=%s caption_width=%.1f spare=%.1f overlaps=%s" % [
		context, goal.text, size, width, usable, usable - 12, goal.get_line_count(), panel.size, goal.get_global_rect(),
		hint.get_global_rect(), hint.is_visible_in_tree(), caption_width, spare, overlaps])
	_assert_equal(root.size, Vector2i(1280, 720), context + " viewport")
	_assert_true(Rect2(0, 0, 1280, 720).encloses(panel), context + " panel fits viewport")
	_assert_equal(panel.size.x, 520.0, context + " panel width")
	_assert_equal(overlaps, [], context + " no overlap")
	_assert_true(width <= usable - 12 and width <= goal.size.x, context + " goal fits with margin")
	_assert_equal(spare, 40.0, context + " caption retains its original spare width")
	for label: Label in [goal, hint]:
		_assert_true(label.is_visible_in_tree(), context + " visible " + label.name)
		_assert_equal(label.autowrap_mode, TextServer.AUTOWRAP_OFF, context + " no wrapping")
		_assert_equal([label.get_line_count(), label.get_visible_line_count()], [1, 1], context + " one rendered line")
		_assert_true(label.size.y >= label.get_minimum_size().y, context + " full line height")


func _intro_load() -> void:
	var game := _game(0)
	_win(game)
	var saved := game.peek_save()
	_assert_equal([saved.get("wing_seed"), saved.get("outcome")], [0.0, "win"], "saved intro win")
	for legacy: bool in [false, true]:
		game.new_game(false, 4242)
		game.begin_shift()
		_calm(game)
		_win(game)
		_goal(game, NUMBERED, "numbered goal before LOAD")
		if legacy:
			_assert_true(saved.erase("wing_seed"), "remove seed for legacy save")
		_assert_true(game.save_load.save_snapshot(saved, game.save_path).ok, "restore private intro win")
		_assert_equal(game.peek_save().has("wing_seed"), not legacy, "seed field on disk")
		var files := _disk(game)
		_assert_true(game.load_game(), "load intro win over numbered panel")
		_assert_equal([game.wing_seed, game.outcome, game.ended], [0, "win", true], "loaded intro state")
		_goal(game, INTRO, "legacy LOAD" if legacy else "seed zero LOAD")
		_assert_equal(_disk(game), files, "LOAD preserves save and numbered records")
	_dispose(game)


func _write_file(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _intro_unsaved(refused: bool) -> void:
	var game := _game(0)
	var ui := game.player_orders
	var blocker := game.save_path if refused else game.save_path + ".tmp"
	if refused:
		_write_file(blocker, '{"version":5}')
	else:
		_assert_equal(DirAccess.make_dir_absolute(blocker), OK, "block temporary save")
	_win(game)
	_assert_equal([game.outcome_save_failed, game.outcome_save_refused], [not refused, refused], "save flags")
	_goal(game, INTRO, "unsaved win")
	var warning := "This build did not save over a newer save." if refused else "Win not saved. Retry with MENU → SAVE."
	_assert_true(ui.outcome_text.is_visible_in_tree() and ui.outcome_text.text.ends_with(warning), warning)
	_assert_false(ui.outcome_away_hint.visible, "no away promise for unsaved win")
	(ui._outcome_legacy_row.get_child(1) as Button).pressed.emit()
	_assert_true(ui.briefing_confirm_panel.is_visible_in_tree(), "departure requires confirmation")
	var notice := "This win wasn't saved.\nA newer save was left untouched." if refused else "This win isn't saved."
	var retry := "" if refused else "\nCancel to retry MENU → SAVE."
	_assert_equal(ui.briefing_confirm_label.text, "Start a new wing?\n" + notice + "\nLeave now and you can't KEEP RUNNING\nfrom this win." + retry, "departure warning")
	ui.briefing_confirm_cancel_button.pressed.emit()
	_goal(game, INTRO, "cancel departure")
	if refused:
		_assert_equal(FileAccess.get_file_as_string(blocker), '{"version":5}', "newer save untouched")
	_assert_equal(DirAccess.remove_absolute(blocker), OK, "remove blocker")
	_dispose(game)


func _intro_guards() -> void:
	var game := _game(0)
	_win(game)
	var ui := game.player_orders
	# Real away replay requires Keep Running. Isolate each flag against a
	# visible terminal win so one guard cannot mask the absence of another.
	var blockers := {"ended": false, "outcome": "loss", "keep_running": true, "_away_running": true}
	for field: String in blockers:
		var original: Variant = game.get(field)
		game.set(field, blockers[field])
		ui._show_outcome_goal(true, {})
		_goal(game, "", field + " alone blocks")
		game.set(field, original)
		ui._show_outcome_goal(true, {})
		_goal(game, INTRO, field + " restored")
	ui._show_outcome_goal(false, {})
	_goal(game, "", "won false on win")
	game.outcome = "loss"
	ui._show_outcome_goal(false, {})
	_goal(game, "", "matched terminal loss")
	_dispose(game)


func _wipe(game: VaultGame) -> void:
	for resident: VaultResident in game.residents:
		if resident.alive:
			resident.needs.health = 0.0
			resident.kill()


func _intro_loss() -> void:
	var game := _game(0)
	var ui := game.player_orders
	game.residents[0].needs.health = 0.0
	game.residents[0].kill()
	_assert_true(game.outcome == "death" and ui.outcome_resume_button.is_visible_in_tree(), "survivors can resume")
	_goal(game, "", "resumable death")
	game.food_system.meals = 0
	game.food_system.raw_food = 0
	for resident: VaultResident in game.residents:
		if resident.alive:
			resident.needs.food = 0.0
			resident.needs.health = 1.0
	ui.show_outcome(false, game.get_alive_count())
	_assert_equal([ui.outcome_title.text, game.outcome, ui.outcome_resume_button.visible], ["WING LOST", "death", false], "doomed survivors")
	_goal(game, "", "doomed death")
	_wipe(game)
	_assert_true(game.ended and game.outcome == "loss" and ui.outcome_panel.visible, "ordinary terminal loss")
	_goal(game, "", "seed zero loss")
	_dispose(game)


func _intro_running() -> void:
	var game := _game(0)
	_win(game)
	_goal(game, INTRO, "before Keep Running")
	game.player_orders.keep_running_button.pressed.emit()
	_assert_true(game.keep_running and not game.ended, "live Keep Running")
	_goal(game, "", "Keep Running clears goal")
	_assert_true(game.start_away_catchup(4), "begin away replay")
	game._run_away_tick()
	_goal(game, "", "away replay")
	_wipe(game)
	_assert_true(game.away_active() and game.ended and game.outcome == "loss", "terminal replay loss")
	_goal(game, "", "before rollback")
	while game.away_active():
		game._run_away_tick()
	_assert_true(game._away_report.rolled_back and game.keep_running and not game.ended, "rolled back to live vault")
	_goal(game, "", "after rollback")
	game.acknowledge_away(true)
	_wipe(game)
	_assert_true(game.keep_running and game.ended and game.outcome == "loss", "live Keep Running loss")
	_goal(game, "", "Keep Running loss")
	_dispose(game)


func _numbered_goals() -> void:
	var game := _game(4242)
	_win(game)
	_goal(game, NUMBERED, "numbered win")
	var ui := game.player_orders
	var path := game.records_path
	game.records_path = ""
	_assert_false(game.records_enabled(), "records disabled")
	ui.show_outcome(true, game.get_alive_count())
	_goal(game, "", "disabled")
	game.records_path = path
	game.finish_record = {}
	_remove_test_save(path)
	ui.show_outcome(true, game.get_alive_count())
	_goal(game, "", "missing")
	_write_file(path, "{}")
	ui.show_outcome(true, game.get_alive_count())
	_goal(game, "", "corrupt")
	_write_file(path, JSON.stringify({"version": WingRecords.VERSION + 1, "wings": {}}))
	ui.show_outcome(true, game.get_alive_count())
	_goal(game, "", "unsupported")
	_remove_test_save(path)
	_assert_true(game.wing_records().record(4242, true, null, 7), "ungraded win stored")
	ui.show_outcome(true, game.get_alive_count())
	_goal(game, "", "ungraded")
	_dispose(game)
	game = _game(4242)
	_wipe(game)
	_goal(game, "NEXT GOAL · REPLAY WING · Reach Day 2", "numbered loss")
	_dispose(game)


func _intro_departure() -> void:
	var game := _game(0)
	var ui := game.player_orders
	_win(game)
	_goal(game, INTRO, "before NEW WING")
	var new_wing := ui._outcome_legacy_row.get_child(1) as Button
	new_wing.grab_focus()
	new_wing.pressed.emit()
	await _layout()
	_assert_true(ui.briefing_confirm_panel.is_visible_in_tree(), "saved win protected")
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_cancel_button, "Cancel focused")
	_assert_equal(ui.briefing_confirm_label.text, "Start a new wing?\nWING 07 · DAY 7 · SHIFT WON\nThis saved win can still KEEP RUNNING.\nLOAD brings it back until SAVE or Day 2.", "saved win warning")
	_assert_equal(ui.briefing_confirm_ok_button.text, "START NEW WING", "confirm action")
	ui.briefing_confirm_ok_button.pressed.emit()
	await _layout()
	_assert_true(game.wing_seed > 0 and game.tutorial_open and ui.briefing_panel.is_visible_in_tree(), "numbered briefing")
	_goal(game, "", "briefing clears intro goal")
	_assert_equal(ui.briefing_begin_button.text, "BEGIN SHIFT", "numbered action")
	var rating := ui.find_child("CrewRatingLive", true, false) as Label
	_assert_false(rating.visible, "rating waits for BEGIN")
	ui.briefing_begin_button.pressed.emit()
	ui.refresh()
	_assert_false(game.tutorial_open, "shift started")
	_assert_true(rating.is_visible_in_tree(), "live crew rating shown")
	_assert_equal(rating.text, "CREW ★★★ · on track", "starting projection")
	_goal(game, "", "live numbered wing")
	_dispose(game)
