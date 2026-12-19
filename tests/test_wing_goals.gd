extends "res://tests/reclaimer_base.gd"

const WING := 0x4242
const W1 := "NEXT GOAL · KEEP RUNNING · Open the Annex for RELAY LUMEN"
const W2 := "NEXT GOAL · KEEP RUNNING · Open the Annex to welcome Eko"
const W3 := "NEXT GOAL · REPLAY WING · Earn ★★★ for RELAY LUMEN"
const W4 := "NEXT GOAL · REPLAY WING · Aim for a ★★★ crew rating"
const W5 := "NEXT GOAL · KEEP RUNNING · Beat Day 23"
const L1 := "NEXT GOAL · REPLAY WING · Reach Day 7"
const L2 := "NEXT GOAL · REPLAY WING · Win the seven-day shift"
const L3 := "NEXT GOAL · REPLAY WING · Win this wing again"

var _dir := ""
var _serial := 0


# Exercise the offer gate independently of the terminal win gate.
class NoContinuation extends VaultGame:
	func can_keep_running() -> bool:
		return false


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_dir = "user://wing_goals_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(_dir)
	_run_case("pure goal table, boundaries and unavailable actions", _test_table)
	await _run_frame_case("wins use merged wing records and global RELAY access", _test_wins)
	await _run_frame_case("terminal losses use the best day and past wins", _test_losses)
	_run_case("unavailable records, recovery and ungraded wins", _test_records)
	_run_case("the panel suppresses only unavailable actions", _test_offer)
	_run_case("finished saves consult today's records without writing", _test_load)
	await _run_frame_case("death recaps never suggest a goal", _test_death)
	_run_case("Keep Running loss and away rollback", _test_running)
	await _run_frame_case("crowded panels, button order, focus and repeated presentation", _test_layout)
	for name: String in DirAccess.get_files_at(_dir):
		DirAccess.remove_absolute(_dir.path_join(name))
	DirAccess.remove_absolute(_dir)
	_finish_suite("WING GOALS")


func _game(seed_value := WING, no_continuation := false) -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	if no_continuation:
		game.set_script(NoContinuation)
	_serial += 1
	var prefix := _dir.path_join(str(_serial))
	game.records_path = prefix + "_records.json"
	game.best_path = prefix + "_best.json"
	game.save_path = prefix + "_save.json"
	game.checkpoint_path = prefix + "_checkpoint.json"
	game.audio_prefs_path = prefix + "_prefs.cfg"
	game.idle_start_prefs_path = game.audio_prefs_path
	_write(game.audio_prefs_path, "[audio]\nmuted=false\n")
	game.set_away_clock(func() -> int: return 1_800_000_000)
	root.add_child(game)
	game.set_process(false)
	game.new_game(false, seed_value)
	game.begin_shift()
	_calm(game)
	return game


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _files(game: VaultGame) -> Dictionary:
	var files := {}
	for path: String in [game.records_path, game.best_path, game.save_path, game.checkpoint_path, game.audio_prefs_path]:
		for suffix: String in ["", ".bak", ".tmp"]:
			var slot := path + suffix
			if FileAccess.file_exists(slot):
				files[slot] = [FileAccess.get_file_as_bytes(slot), FileAccess.get_modified_time(slot)]
	return files


func _goal(game: VaultGame, expected: String, context: String) -> void:
	var label := game.player_orders.outcome_goal_label
	_assert_equal(label.text, expected, context + " text")
	_assert_equal(label.visible, not expected.is_empty(), context + " visibility")
	_assert_equal(label.is_visible_in_tree(), not expected.is_empty(), context + " on screen")


func _show(game: VaultGame, expected: String, context: String) -> void:
	var before := _files(game)
	game.player_orders.show_outcome(game.outcome == "win", game.get_alive_count())
	_goal(game, expected, context)
	_assert_equal(_files(game), before, context + " leaves file bytes and mtimes untouched")


func _test_table() -> void:
	for row: Array in [
		[3, false, false, 7, W1], [1, false, false, 7, W2], [3, false, true, 7, W2],
		[1, true, false, 7, W3], [2, true, false, 7, W3], [2, true, true, 7, W4],
		[3, true, true, 23, W5], [3, true, true, 998, "NEXT GOAL · KEEP RUNNING · Beat Day 998"],
		[3, true, true, 999, ""], [null, false, false, 7, ""], [null, true, true, 7, ""],
	]:
		var record := {"ever_won": true, "best_stars": row[0], "annex": row[1], "best_day": row[3]}
		_assert_equal(PlayerOrders.outcome_goal_text(record, row[2], "win", true), row[4], str(row))
		var unavailable: String = "" if "KEEP RUNNING" in row[4] else row[4]
		_assert_equal(PlayerOrders.outcome_goal_text(record, row[2], "win", false), unavailable, "no Keep Running " + str(row))
	for row: Array in [[false, 6, L1], [false, 7, L2], [false, 8, L2], [true, 23, L3]]:
		var record := {"ever_won": row[0], "best_stars": null, "annex": false, "best_day": row[1]}
		_assert_equal(PlayerOrders.outcome_goal_text(record, false, "loss", false), row[2], str(row))
		_assert_equal(PlayerOrders.outcome_goal_text(record, false, "death", false), "", "death is never a loss")
	_assert_equal(PlayerOrders.outcome_goal_text({}, false, "win", true), "", "missing record")


func _win(game: VaultGame, opened := false) -> void:
	var hatch := game.breach_system
	hatch.advance(0.0, hatch.get_open_at() if opened else hatch.warning_at)
	hatch.patch_delivered = BreachSystem.PATCH_COST
	hatch.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 280.0, "current_day": 7, "completed": true})
	game._finish_win()


func _test_wins() -> void:
	var game := _game()
	var store := game.wing_records()
	_goal(game, "", "initially hidden")
	_win(game)
	_goal(game, W1, "fresh three stars")
	await _geometry(game, "W1")
	_assert_true(store.record(WING, true, 1, 23, 7, true), "a different run opens the Annex")
	_show(game, W2, "fresh finish keeps its own snapshot but sees the new RELAY unlock")
	game.new_game(false, WING)
	game.begin_shift()
	_calm(game)
	_win(game, true)
	_assert_true(game.player_orders.outcome_grade.text.begins_with("CREW RATING ★★☆"), "repeat win shows this crew's rating")
	_assert_equal(game.player_orders.outcome_record.text, "BEST ★★★", "historical grade retained")
	_goal(game, W5, "badge and three stars earned separately")
	await _geometry(game, "W5")
	_assert_true(store.record(WING, true, 3, 999, 7, true), "day cap")
	game.finish_record = {}
	_show(game, "", "no endurance goal at day 999")
	_dispose(game)

	game = _game()
	store = game.wing_records()
	_win(game, true)
	_goal(game, W2, "two stars without an Annex")
	await _geometry(game, "W2")
	_assert_true(store.record(WING, true, 1, 11, 7, true), "Annex earned on the poorer run")
	_assert_true(store.record(WING, true, 3, 7, 6), "same seed on 06 has three stars but no badge")
	game.finish_record = {}
	_show(game, W3, "06 does not supply 07's stars")
	await _geometry(game, "W3")
	_assert_true(store.record(WING + 1, true, 3, 12, 7, true), "another wing unlocks RELAY")
	_show(game, W4, "global RELAY unlock")
	await _geometry(game, "W4")
	game.new_game(false, WING, 6)
	game.begin_shift()
	_win(game)
	_goal(game, W2, "06 does not inherit 07's badge")
	game.finish_record = {}
	_show(game, W2, "06 lookup excludes 07's badge")
	game.sublevel = 7
	_show(game, W4, "07 lookup excludes 06's three stars")
	_dispose(game)


func _test_losses() -> void:
	var game := _game()
	var store := game.wing_records()
	_assert_true(store.record(WING, false, null, 6), "earlier loss reached day six")
	_wipe(game)
	_goal(game, L1, "an earlier wipe still aims for day seven")
	await _geometry(game, "L1")
	_assert_equal(root.gui_get_focus_owner(), game.player_orders.outcome_retry_button, "Retry retains focus")
	game.finish_record = {}
	_assert_true(store.record(WING, false, null, 7), "day seven without a win")
	_show(game, L2, "shift still to win")
	await _geometry(game, "L2")
	_assert_true(store.record(WING, true, 2, 23, 7, true), "wing won before")
	_show(game, L3, "past win")
	await _geometry(game, "L3")
	_assert_equal(root.gui_get_focus_owner(), game.player_orders.outcome_retry_button, "changing the goal keeps Retry focused")
	_dispose(game)


func _test_records() -> void:
	var game := _game()
	_win(game)
	var path := game.records_path
	var valid := FileAccess.get_file_as_string(path)
	game.records_path = ""
	_assert_false(game.records_enabled(), "records off despite a fresh finish")
	_show(game, "", "records disabled")
	game.records_path = path
	DirAccess.remove_absolute(path)
	_show(game, "", "a fresh finish cannot mask a removed file")
	game.finish_record = {}
	_show(game, "", "missing file even with a valid Best")
	_write(path, "{}")
	_show(game, "", "corrupt file")
	_write(path + ".bak", valid)
	_show(game, W1, "readable backup without repair")
	_write(path, JSON.stringify({"version": WingRecords.VERSION + 1, "wings": {}}))
	_show(game, "", "unsupported file even with a valid backup")
	_remove_test_save(path)
	_assert_true(game.wing_records().record(WING + 1, true, 3, 7), "only a different wing is present")
	_show(game, "", "missing wing")
	_assert_true(game.wing_records().record(WING, true, null, 7), "ungraded older win")
	_show(game, "", "ungraded win")
	_dispose(game)
	game = _game(0)
	_win(game)
	_assert_false(game.records_enabled(), "legacy seed disables records")
	_goal(game, "NEXT GOAL · NEW WING · Numbered wings keep your records", "seed zero")
	_dispose(game)


func _test_offer() -> void:
	var game := _game(WING, true)
	_win(game)
	_assert_false(game.can_keep_running() or game.player_orders.keep_running_button.visible, "terminal win without the offer")
	_goal(game, "", "no substitute for W1")
	game.finish_record = {}
	_remove_test_save(game.records_path)
	_assert_true(game.wing_records().record(WING, true, 2, 8, 7, true), "replay still available")
	_show(game, W3, "replay independent of Keep Running")
	_dispose(game)


func _wipe(game: VaultGame) -> void:
	for resident: VaultResident in game.residents:
		resident.needs.food = 0.0
		resident.needs.health = 0.0
		resident.kill()


func _test_load() -> void:
	for won: bool in [true, false]:
		var game := _game()
		if won:
			_win(game)
			_goal(game, W1, "original win")
			_assert_true("UNLOCKED" in game.player_orders.outcome_record.text, "fresh unlock")
		else:
			_wipe(game)
			_goal(game, "NEXT GOAL · REPLAY WING · Reach Day 2", "original wipe")
			_assert_true(game.save_game(false), "save the terminal loss")
		_assert_true(game.wing_records().record(WING, true, 3, 23, 7, true), "later record")
		game.new_game(false, WING)
		var before := _files(game)
		_assert_equal(before.size(), 5, "records, Best, save, checkpoint and prefs all present")
		if won:
			# Cross the filesystem's whole-second boundary so identical rewrites are visible.
			var newest := 0
			for snapshot: Array in before.values():
				newest = maxi(newest, snapshot[1])
			var wait_ms := ceili((newest + 1 - Time.get_unix_time_from_system()) * 1000)
			OS.delay_msec(clampi(wait_ms + 20, 0, 1100))
			_assert_true(int(Time.get_unix_time_from_system()) > newest, "fixtures predate outcome presentation")
		_assert_true(game.load_game(), "finished save loads")
		_assert_true(game.finish_record.is_empty() and game.finish_best.is_empty(), "load never submits")
		_assert_equal(game.player_orders.outcome_record.text, "BEST ★★★" if won else "FURTHEST DAY 23", "no fresh announcements")
		_goal(game, W5 if won else L3, "loaded outcome uses the later record")
		_assert_equal(_files(game), before, "load leaves bytes and mtimes alone")
		_show(game, W5 if won else L3, "repeat loaded outcome")
		_dispose(game)


func _test_death() -> void:
	var game := _game()
	_assert_true(game.wing_records().record(WING, true, 3, 7), "existing win")
	game.residents[0].needs.health = 0.0
	game.residents[0].kill()
	var orders := game.player_orders
	_assert_true(orders.outcome_resume_button.visible and not game.ended, "survivors can resume")
	_goal(game, "", "resumable death")
	await _geometry(game, "death", false)
	game.food_system.meals = 0
	game.food_system.raw_food = 0
	for resident: VaultResident in game.residents:
		resident.needs.food = 0.0
		resident.needs.health = 1.0
	_show(game, "", "doomed survivors")
	_assert_equal([orders.outcome_title.text, game.outcome, game.ended], ["WING LOST", "death", false], "loss title with living survivors")
	game.ended = true
	_show(game, "", "even an ended death is not a loss")
	game.ended = false
	game.outcome = "loss"
	_show(game, "", "nonterminal loss")
	_dispose(game)


func _test_running() -> void:
	var game := _game()
	_win(game)
	_assert_true(game.start_keep_running(), "Keep Running begins")
	_goal(game, "", "old goal cleared on resume")
	_assert_true(game.start_away_catchup(4), "away replay starts")
	game._run_away_tick()
	_wipe(game)
	_assert_true(game.away_active() and game.ended and game.outcome == "loss", "terminal replay loss before rollback")
	_goal(game, "", "away loss")
	# Isolate the away guard from the Keep Running guard.
	game.keep_running = false
	_show(game, "", "away alone suppresses L3")
	game.keep_running = true
	while game.away_active():
		game._run_away_tick()
	_assert_true(game._away_report.rolled_back, "away loss rolled back")
	_goal(game, "", "rollback")
	_wipe(game)
	_assert_true(game.keep_running and game.ended and game.outcome == "loss", "live Keep Running loss")
	_goal(game, "", "no goal after Keep Running")
	_assert_true(game.player_orders.outcome_text.text.ends_with("The seal win stands; the vault was lost while it kept running."), "seal win message preserved")
	_dispose(game)


func _geometry(game: VaultGame, context: String, visible := true) -> void:
	await _layout()
	var orders := game.player_orders
	var panel := orders.outcome_panel.get_global_rect()
	var goal := orders.outcome_goal_label
	var content := goal.get_parent() as VBoxContainer
	_assert_true(Rect2(0, 0, 1280, 720).encloses(panel), context + " panel fits the viewport")
	_assert_equal(panel.size.x, 520.0, context + " original panel width")
	_assert_equal(goal.is_visible_in_tree(), visible, context + " settled visibility")
	var width := 0.0
	if visible:
		width = goal.get_minimum_size().x
		_assert_equal(goal.get_line_count(), 1, context + " one line")
		_assert_equal(goal.autowrap_mode, TextServer.AUTOWRAP_OFF, context + " no wrapping")
		_assert_true(width <= goal.size.x and goal.get_minimum_size().y <= goal.size.y, context + " unclipped text")
		_assert_true(panel.encloses(goal.get_global_rect()), context + " goal inside panel")
	var bottom := panel.position.y
	for child: Control in content.get_children():
		if not child.visible:
			continue
		var bounds := child.get_global_rect()
		_assert_true(panel.encloses(bounds) and bounds.position.y >= bottom, context + " ordered non-overlapping " + child.name)
		bottom = bounds.end.y
	for button: Button in orders.outcome_panel.find_children("*", "Button", true, false):
		if button.is_visible_in_tree():
			_assert_true(panel.encloses(button.get_global_rect()), context + " button inside panel " + button.text)
			if visible:
				_assert_true(button.global_position.y >= goal.get_global_rect().end.y, context + " goal above " + button.text)
	print("[LAYOUT] %s panel=%s goal_width=%d" % [context, panel.size, width])


func _test_layout() -> void:
	var game := _game()
	var orders := game.player_orders
	var goal := orders.outcome_goal_label
	var content := goal.get_parent() as VBoxContainer
	var separation := content.get_theme_constant("separation")
	_assert_equal(goal.name, &"OutcomeGoal", "named goal label")
	_assert_equal(goal.focus_mode, Control.FOCUS_NONE, "no keyboard focus")
	_assert_equal(goal.mouse_filter, Control.MOUSE_FILTER_IGNORE, "no mouse interaction")
	_assert_equal(goal.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER, "centered")
	_assert_equal(goal.get_theme_font_size("font_size"), 14, "goal font size")
	_assert_equal(goal.get_theme_color("font_color"), Color("75d4b4"), "teal accent")
	_assert_equal(content.get_child(goal.get_index() + 1), orders._outcome_legacy_row, "goal directly above actions")
	_assert_equal(content.get_child(goal.get_index() + 2), orders._outcome_recap_row, "recap actions follow")
	_assert_equal(orders._outcome_legacy_row.get_children().map(func(button): return button.text), ["LOAD LAST CHECKPOINT", "NEW WING", "REPLAY WING"], "original button order")
	game.wing_perk = VaultGame.PERK_PROVISIONING
	_add(game, VaultBuilding.Kind.GENERATOR).upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	game.residents[0].alive = false
	game.residents[1].needs.mood = 1.0
	game.residents[1].needs.food = 1.0
	_win(game, true)
	_assert_equal(orders.crew_grade().reasons.size(), 4, "all four rating reasons")
	_assert_true("with PROVISIONING" in orders.outcome_record.text and "UNLOCKED" in orders.outcome_record.text, "perk and fresh unlock")
	_assert_true(orders.outcome_invested.visible and orders.outcome_best.visible, "invested salvage and Best")
	_goal(game, W2, "crowded win")
	await _geometry(game, "crowded win")
	var children := content.get_children()
	_assert_equal(content.get_child(-1).get_children(), [orders.keep_running_button], "Keep Running alone in the last row")
	orders.outcome_replay_button.grab_focus()
	for repeat in 3:
		_show(game, W2, "repeat %d" % repeat)
		_assert_equal(root.gui_get_focus_owner(), orders.outcome_replay_button, "replay retains focus")
	orders.hide_outcome()
	_goal(game, "", "hide clears text")
	_assert_equal(content.get_theme_constant("separation"), separation, "hidden spacing restored")
	_show(game, W2, "show after hide")
	_assert_equal(content.get_children(), children, "no added or replaced controls")
	_assert_equal(orders.outcome_panel.find_children("OutcomeGoal", "Label", true, false), [goal], "one persistent goal")
	_dispose(game)

	game = _game()
	orders = game.player_orders
	game.wing_perk = VaultGame.PERK_PROVISIONING
	_add(game, VaultBuilding.Kind.GENERATOR).upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
	_write(game.checkpoint_path, JSON.stringify({"version": SaveLoad.SAVE_VERSION + 1}))
	_wipe(game)
	game.death_recap.tip = "Next: YOU place a Nutrient Station and a Charge Node near the Grow Tray · THEY cook meals with power and haul them to the Salvage Bay before the starting meals run out."
	_show(game, "NEXT GOAL · REPLAY WING · Reach Day 2", "crowded loss")
	_assert_true(orders.outcome_retry_button.disabled and orders.outcome_retry_reason.visible, "disabled Retry with reason")
	_assert_true(orders.outcome_invested.visible and "This would have saved" in orders.outcome_text.text, "investment and saving tip")
	await _geometry(game, "crowded loss")
	_assert_equal(root.gui_get_focus_owner(), orders._outcome_legacy_row.get_child(0), "disabled Retry leaves focus on Load")
	_dispose(game)
