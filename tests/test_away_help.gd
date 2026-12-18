extends "res://tests/reclaimer_base.gd"

const VaultAway := preload("res://scripts/vault_away.gd")
const STANDARD_TIP := "Pause behind the live first-shift checklist"
const RUNNING_TIP := "Pause and review offline progress, crew safety and overtime"
const REQUIRED := "[color=#8faeb7]REQUIRED[/color]"
const BLOCK := [
	"[color=#efc56b]WHILE YOU ARE AWAY[/color]",
	"Your vault is saved when you close the game or leave it suspended.",
	"Catch-up starts at 5 minutes away.",
	"First hour: 1 vault day per 6 minutes away",
	"Next 2 hours: 1 vault day per hour away",
	"At most 12 vault days after 3 hours away",
	"Catch-up stops and waits for you if anyone is low on food, mood or health, or O2 runs low.",
	"If anyone dies while away, the catch-up is undone.",
	"[color=#efc56b]OVERTIME[/color]",
	"After a full, safe catch-up, Reclaimers can earn extra salvage for hours 3 to 12 away.",
	"Overtime adds salvage only.",
]

var _now := 1_800_000_000


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("catch-up rates and overtime limits match the simulation", _rates)
	_run_case("seeded opening, seal, win, Keep Running, death, loss and replay", _lifecycle)
	_run_case("new wing and LOAD in both directions restore HELP and its tooltip", _loads)
	_run_case("returning and switch choosers never show away HELP", _choosers)
	await _run_frame_case("HELP lines, panel and footer fit at 1280x720", _fit)
	await _run_frame_case("only a fresh Keep Running HELP opening scrolls to the top", _scroll)
	_run_case("suspend over HELP preserves away and ledger input ownership", _resume)
	_finish_suite("AWAY HELP")


func _spawn_game() -> VaultGame:
	return _launch({})


func _launch(saved: Dictionary) -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	# Remove our sidecars before PrivateSave removes the private directory.
	game.tree_exiting.connect(func() -> void:
		for path: String in [game.records_path, game.best_path, game.audio_prefs_path]:
			_remove_test_save(path), CONNECT_ONE_SHOT)
	PrivateSave.apply(game)
	game.records_path = game.save_path + ".records"
	game.best_path = game.save_path + ".best"
	game.audio_prefs_path = game.save_path + ".cfg"
	game.idle_start_prefs_path = game.audio_prefs_path
	game.set_away_clock(func() -> int: return _now)
	if not saved.is_empty():
		_assert_true((game.get_node("SaveLoad") as SaveLoad).save_snapshot(saved, game.save_path).ok, "private returning slot")
	root.add_child(game)
	game.set_process(false)
	return game


func _seal(game: VaultGame) -> void:
	game.day_cycle.deserialize({"elapsed_seconds": 100.0, "current_day": 3, "completed": false})
	game.breach_system.advance(0.0, 100.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	_assert_true(game.breach_system.is_sealed(), "hatch sealed")


func _win(game: VaultGame) -> void:
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	_calm(game)
	game.step_simulation(1.0)
	_assert_true(game.ended and game.outcome == "win" and game.player_orders.outcome_panel.visible, "Day 7 win panel")


func _seeded() -> VaultGame:
	var game := _spawn_game()
	game.new_game(false, 4242)
	game.begin_shift()
	_seal(game)
	_win(game)
	_assert_true(game.start_keep_running(), "seeded vault continues")
	game.player_orders.refresh()
	return game


func _present(ui: PlayerOrders) -> void:
	_assert_true(ui.is_help_open() and ui.briefing_panel.is_visible_in_tree(), "HELP visible")
	_assert_equal(ui.help_button.tooltip_text, RUNNING_TIP, "live HELP tooltip")
	var copy := ui.checklist.text
	_assert_equal(copy.get_slice(REQUIRED, 0), "\n".join(BLOCK) + "\n", "exact gold headers and copy immediately above REQUIRED")
	_assert_equal(copy.count("WHILE YOU ARE AWAY"), 1, "one away section")
	_assert_equal(copy.count("OVERTIME"), 1, "one overtime section")
	_assert_equal(copy.count(REQUIRED), 1, "one REQUIRED section")
	_assert_true(copy.find("AFTER THE SEAL") > copy.find(REQUIRED), "post-seal section retained")


func _absent(ui: PlayerOrders, context: String, tip := STANDARD_TIP) -> void:
	_assert_equal(ui.help_button.tooltip_text, tip, context + " tooltip")
	_assert_equal(ui.checklist.get_theme_font_size("normal_font_size"), 16, context + " default checklist font")
	_assert_true(ui.checklist.text.begins_with(REQUIRED), context + " starts with REQUIRED")
	_assert_false("WHILE YOU ARE AWAY" in ui.checklist.text or "OVERTIME" in ui.checklist.text, context + " has no away headers")
	_assert_false(BLOCK.any(func(line: String) -> bool: return line in ui.checklist.text), context + " has no away copy")


func _rates() -> void:
	_assert_equal(VaultGame.SIMULATION_TICK, 0.1, "seconds per tick")
	_assert_equal(DayCycle.SECONDS_PER_DAY, 40.0, "seconds per day")
	_assert_equal(VaultAway.ticks_for(299), 0, "no credit before five minutes")
	_assert_true(VaultAway.ticks_for(300) > 0, "credit starts at five minutes")
	_assert_equal(VaultAway.ticks_for(360), 400, "six minutes is one day")
	_assert_equal(VaultAway.ticks_for(3600), 4000, "first hour is ten days")
	_assert_equal(VaultAway.ticks_for(7200), 4400, "second hour adds one day")
	_assert_equal(VaultAway.ticks_for(10800), 4800, "third hour reaches twelve days")
	_assert_equal(VaultAway.ticks_for(86400), 4800, "no more than twelve days")
	_assert_equal(VaultAway.overtime_sim_seconds(10800), 0, "no overtime at three hours")
	_assert_equal(VaultAway.overtime_sim_seconds(14400), 240, "one hour of overtime")
	_assert_equal(VaultAway.overtime_sim_seconds(43200), 2160, "maximum at twelve hours")
	_assert_equal(VaultAway.overtime_sim_seconds(86400), 2160, "overtime capped")


func _geometry(ui: PlayerOrders) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for control: Control in [ui.briefing_panel, ui.briefing_checklist_scroll, ui.briefing_tips_label,
			ui.briefing_close_button.get_parent(), ui.briefing_load_button, ui.briefing_close_button]:
		_assert_true(control.is_visible_in_tree(), "HELP control visible")
		rects.append(control.get_global_rect())
	return rects


func _fit() -> void:
	var game := _spawn_game()
	var ui := game.player_orders
	game.begin_shift()
	ui.open_help()
	await _layout()
	var before := _geometry(ui)
	_assert_equal(before[0], Rect2(360, 140, 560, 440), "base HELP panel")
	ui.show_briefing(false)
	_seal(game)
	_win(game)
	_assert_true(game.start_keep_running(), "legacy vault continues")
	_assert_equal(game.wing_seed, 0, "legacy seed")
	ui.open_help()
	await _layout()
	_present(ui)
	_assert_equal(_geometry(ui), before, "panel, scroll area, tips and footer unchanged")
	var scroll := ui.briefing_checklist_scroll
	var bar := scroll.get_v_scroll_bar()
	_assert_true(bar.is_visible_in_tree() and bar.max_value > bar.page, "vertical scrollbar shown")
	var label := ui.checklist
	var width := minf(label.size.x, scroll.size.x - bar.size.x)
	var size := label.get_theme_font_size("normal_font_size")
	_assert_equal(size, 16, "live Keep Running HELP uses the default checklist font")
	var required_line := label.get_character_line(label.get_parsed_text().find("REQUIRED"))
	_assert_true(required_line > BLOCK.size() and required_line < label.get_line_count(), "away copy wraps before REQUIRED")
	var spare := width
	for i in required_line:
		var line_width := label.get_line_width(i)
		var room := width - line_width
		spare = minf(spare, room)
		_assert_true(line_width > 0 and room >= 12.0, "away line %d has %.0f px spare" % [i + 1, room])
	print("[MEASURE] checklist %.0f px, font %d, %d visual lines, minimum spare %.0f px" % [width, size, required_line, spare])
	scroll.scroll_vertical = int(bar.max_value)
	await _layout()
	_assert_true(scroll.scroll_vertical > 0 and bar.value + bar.page >= bar.max_value, "scrolled to the bottom")
	_assert_equal(_geometry(ui), before, "footer stays fixed at the bottom of the list")
	_dispose(game)


func _lifecycle() -> void:
	var game := _spawn_game()
	var ui := game.player_orders
	_assert_true(game.tutorial_open and ui.is_briefing_open(), "opening briefing")
	_absent(ui, "launch")
	game.new_game(false, 4242)
	game.begin_shift()
	ui.open_help()
	_absent(ui, "before seal")
	ui.show_briefing(false)
	_seal(game)
	ui.open_help()
	_assert_true("AFTER THE SEAL" in ui.checklist.text, "post-seal HELP active")
	_absent(ui, "sealed before win")
	ui.show_briefing(false)
	_win(game)
	ui.refresh()
	_absent(ui, "win panel")
	_assert_true(game.start_keep_running(), "start Keep Running")
	ui.refresh()
	_absent(ui, "live with HELP closed", RUNNING_TIP)
	ui.help_button.pressed.emit()
	_present(ui)

	# Exercise each guard while the panel is still visible, before outcome UI takes over.
	game.ended = true
	ui.refresh()
	_absent(ui, "ended Keep Running vault")
	game.ended = false
	game.outcome = "death"
	ui.refresh()
	_absent(ui, "interrupted Keep Running vault")
	game.outcome = ""
	ui.refresh()
	_present(ui)
	ui.show_briefing(false)
	ui.show_briefing(true, true)
	_absent(ui, "opening briefing over live vault")
	ui.show_briefing(false)
	ui.open_help()
	_present(ui)
	game._finish_death()
	ui.refresh()
	_assert_true(ui.outcome_panel.visible and game.keep_running and not game.ended, "death recap")
	_absent(ui, "death panel")
	_assert_true(game.resume_after_death(), "resume the running vault")
	ui.refresh()
	_absent(ui, "resumed with HELP closed", RUNNING_TIP)
	game._finish_loss()
	ui.refresh()
	_assert_true(ui.outcome_panel.visible and game.keep_running and game.ended, "lost running vault")
	_absent(ui, "loss panel")
	ui.replay_wing()
	_assert_true(game.tutorial_open and ui._opening_context == PlayerOrders.Opening.REPLAY, "replay briefing")
	_absent(ui, "replay")
	_dispose(game)


func _loads() -> void:
	var game := _seeded()
	var ui := game.player_orders
	ui.open_help()
	_present(ui)
	game.new_wing()
	_assert_true(game.tutorial_open and not game.keep_running, "new wing briefing")
	_absent(ui, "new wing")
	game.begin_shift()
	ui.open_help()
	_absent(ui, "new shift")
	# Day 1 checkpoint is pre-win. The primary still holds the previous running vault.
	for attempt in 2:
		_assert_true(game.load_game() and game.keep_running and game.wing_seed == 4242, "LOAD running")
		ui.refresh()
		_absent(ui, "running LOAD with HELP closed", RUNNING_TIP)
		ui.open_help()
		_present(ui)
		if attempt == 0:
			_assert_true(game.load_game(game.checkpoint_path) and not game.keep_running, "LOAD Day 1 from HELP")
			_absent(ui, "closing HELP on pre-win LOAD")
			ui.refresh()
			_absent(ui, "pre-win LOAD")
			ui.open_help()
			_absent(ui, "pre-win HELP after LOAD")
	_dispose(game)


func _choosers() -> void:
	var source := _seeded()
	var saved := source.create_snapshot()
	_dispose(source)
	var game := _launch(saved)
	var ui := game.player_orders
	_assert_true(ui.is_continue_offered() and ui.is_briefing_collapsed(), "returning card")
	_absent(ui, "returning")
	ui.toggle_briefing_expanded()
	_assert_true(ui.briefing_checklist_scroll.is_visible_in_tree(), "returning checklist visible")
	_absent(ui, "expanded returning")
	ui.briefing_continue_button.pressed.emit()
	ui.refresh()
	_assert_true(game.keep_running and not ui.is_briefing_open(), "CONTINUE opens running save")
	ui.open_help()
	_present(ui)
	ui.show_briefing(false)
	ui._set_architect_tab("menu")
	ui.menu_new_wing_button.pressed.emit()
	ui.refresh()
	_assert_true(ui.is_new_shift_confirm_open(), "save and choose prompt")
	_absent(ui, "switch confirmation")
	ui.briefing_confirm_ok_button.pressed.emit()
	_assert_true(ui.is_keep_running_switch() and ui.is_continue_offered(), "switch chooser")
	_absent(ui, "switch chooser")
	ui.briefing_continue_button.pressed.emit()
	ui.refresh()
	_assert_true(game.keep_running and not ui.is_keep_running_switch(), "back to saved vault")
	_absent(ui, "switch return", RUNNING_TIP)
	ui.open_help()
	_present(ui)
	_dispose(game)


func _scroll() -> void:
	var game := _spawn_game()
	var ui := game.player_orders
	var scroll := ui.briefing_checklist_scroll
	game.begin_shift()
	ui.open_help()
	await _layout()
	scroll.scroll_vertical = 80
	ui.show_briefing(false)
	ui.open_help()
	await _layout()
	_assert_equal(scroll.scroll_vertical, 80, "pre-win HELP retains scroll on reopen")
	ui.show_briefing(false)
	_seal(game)
	_win(game)
	_assert_true(game.start_keep_running(), "start scrolling in Keep Running")
	ui.open_help()
	await _layout()
	_assert_equal(scroll.scroll_vertical, 0, "first Keep Running open starts at top")
	scroll.scroll_vertical = 120
	await _layout()
	_assert_equal(scroll.scroll_vertical, 120, "actually scrolled down")
	for frame in 3:
		ui.refresh()
		await process_frame
		_assert_equal(scroll.scroll_vertical, 120, "HUD refresh %d preserves scroll" % frame)
	ui.open_help()
	_assert_equal(scroll.scroll_vertical, 120, "already visible is not a new opening")
	ui.show_briefing(false)
	_absent(ui, "closed after scroll", RUNNING_TIP)
	ui.open_help()
	await _layout()
	_assert_equal(scroll.scroll_vertical, 0, "reopening reveals the away block")
	_present(ui)
	_dispose(game)


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.pressed = pressed
		event.keycode = code
		event.physical_keycode = code
		root.push_input(event)


func _resume() -> void:
	var game := _seeded()
	var ui := game.player_orders
	ui.open_help()
	_present(ui)
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_close_button, "HELP owns focus")
	game.away_test_cap_override = 2
	game.away_ticks_per_frame = 2
	game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_now += 300
	game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_assert_true(game.away_active() and ui.is_away_card_open(), "resume starts catch-up")
	_absent(ui, "replay over HELP")
	_key(KEY_ESCAPE)
	_key(KEY_ENTER)
	_assert_true(ui.briefing_overlay.visible and game.away_active(), "replay consumes Esc and Enter")
	game._advance_away_slice()
	_assert_true(ui.is_away_card_open() and ui.away_title.text == "WELCOME BACK", "return card over HELP")
	_absent(ui, "WELCOME BACK")
	_assert_equal(root.gui_get_focus_owner(), ui.away_resume_button, "away card owns focus")
	_key(KEY_ESCAPE)
	_key(KEY_P)
	_key(KEY_SPACE)
	ui.show_wing_ledger(true)
	_assert_false(ui.is_wing_ledger_open() or ui.is_work_priorities_open(), "no competing modal")
	_assert_true(game.user_paused and ui.is_away_card_open() and ui.briefing_overlay.visible, "no pause or Esc leak")
	_key(KEY_TAB)
	_assert_equal(root.gui_get_focus_owner(), ui.away_stay_button, "Tab stays on return card")
	_key(KEY_TAB)
	_assert_equal(root.gui_get_focus_owner(), ui.away_resume_button, "Tab wraps on return card")
	_key(KEY_TAB)
	_key(KEY_ENTER)
	_assert_true(game.user_paused and not ui.is_away_card_open(), "Enter activates STAY PAUSED only")
	_present(ui)
	_assert_equal(root.gui_get_focus_owner(), null, "closing WELCOME BACK releases focus")
	ui.briefing_close_button.grab_focus()
	_key(KEY_TAB)
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_load_button, "Tab reaches LOAD")
	_key(KEY_TAB)
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_wings_button, "Tab reaches WINGS")
	_key(KEY_ENTER)
	_assert_true(ui.is_wing_ledger_open(), "ledger available again")
	_assert_equal(root.gui_get_focus_owner(), ui.wing_ledger_filter_button, "view-only ledger owns focus")
	_key(KEY_TAB)
	_assert_equal(root.gui_get_focus_owner(), ui.wing_ledger_close_button, "Tab stays in ledger")
	_key(KEY_ESCAPE)
	_assert_false(ui.is_wing_ledger_open(), "Esc closes ledger alone")
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_wings_button, "WINGS regains focus")
	_present(ui)
	_key(KEY_ESCAPE)
	_assert_false(ui.is_briefing_open(), "next Esc closes HELP")
	_dispose(game)
