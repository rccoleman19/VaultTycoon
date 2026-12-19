extends "res://tests/test_unsaved_win_departure.gd"

# Inherit the PrivateSave launch, write counters, real Day 7 finish and input helpers.
const IN_PROGRESS := "WING 05-0007 · DAY 7\nSHIFT IN PROGRESS"
const WON := "WING 05-1092 · DAY 7\nSHIFT WON"
const RUNNING := "WING 05-1092 · DAY 12345\nKEEP RUNNING"
const RECAP := "WING 05-1092 · DAY 12345\nRESIDENT DIED"
const LOST := "WING 05-1092 · DAY 12345\nVAULT LOST"
const REVIEW := "\nThe save changed. Review it again."
const LOAD_ERRORS := {
	"missing": "No local save exists yet.",
	"temporary": "No local save exists yet.",
	"corrupt": "The local save is damaged.",
	"invalid": "The save did not contain a valid vault wing.",
	"newer": "This save is from a newer Vault Tycoon. It was left untouched.",
}
const WIN_KEYS := ["map", "buildings", "residents", "food", "oxygen", "day", "breach", "wing_orders",
	"jobs", "next_building_id", "camera", "ended", "outcome", "wing_seed", "map_layout", "crew_traits", "sublevel", "day4_supply_cache"]

var _saves := {}
var _prior_save := {}
var _prior_backup := false


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("day-start and post-seal destinations", _destinations)
	for menu: bool in [false, true]:
		var route := "MENU LOAD" if menu else "LOAD LAST CHECKPOINT"
		for kind: String in ["primary", "backup", "win", "running", "external", "death", "loss"]:
			_run_case(route + " • failed win over " + kind, _destination_case.bind(menu, kind))
		for source: String in ["primary", "backup"]:
			_run_case(route + " • newer " + source + " then readable", _newer.bind(menu, source))
		_run_case(route + " • absent and unreadable before or after consent", _unavailable.bind(menu))
		_run_case(route + " • ordinary loads", _ordinary_loads.bind(menu))
		_run_case(route + " • confirmed away replay and WELCOME BACK", _away_load.bind(menu))
	_run_case("private legacy fallback in an empty disposable data directory", _legacy_load)
	_run_case("live shift, briefing and direct LOAD", _other_loads)
	_run_case("both destinations and warning reasons revalidated", _revalidate)
	for retry: String in ["success", "failure", "refusal", "checkpoint", "custom"]:
		_run_case("retry before request and during confirmation • " + retry, _retry_load.bind(retry))
	_run_case("stale wins and away takeover", _stale_load)
	_run_case("pending wing and LOAD requests cannot replace each other", _exclusive)
	_run_case("version, snapshot keys and private file writes", _load_persistence)
	for refused: bool in [false, true]:
		await _run_frame_case("pointer, keys, focus and fit • refused = " + str(refused), _load_controls.bind(refused))
	_finish_suite("UNSAVED WIN LOAD")


func _destinations() -> void:
	var game := _launch()
	game.new_game(false, 7, 5)
	game.begin_shift()
	game.breach_system.advance(0.0, 100.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.advance(240.0)
	_saves[IN_PROGRESS] = game.peek_save()
	_assert_equal(_saves[IN_PROGRESS].day.current_day, 7, "ordinary Day 7 autosave")
	_dispose(game)
	game = _win()
	_saves[WON] = game.peek_save()
	_live(game)
	_saves[RUNNING] = game.peek_save()
	_kill(game.residents[0])
	_assert_true(game.save_game(), "save death recap")
	_saves[RECAP] = game.peek_save()
	_assert_true(game.resume_after_death(), "resume with survivors")
	for resident: VaultResident in game.residents.slice(1):
		_kill(resident)
	_assert_true(game.save_game(), "save loss")
	_saves[LOST] = game.peek_save()
	_assert_equal([_saves[RECAP].outcome, _saves[LOST].outcome], ["death", "loss"], "interrupted vaults")
	_dispose(game)


func _load_button(ui: PlayerOrders, menu: bool) -> Button:
	if menu:
		return ui.architect_category_rows.menu.get_child(1) as Button
	return ui._outcome_legacy_row.get_child(0) as Button


func _copy(destination: String, refused := false, changed := false) -> String:
	var text := "Load the local save?\n" + destination + "\n\n"
	text += "This win wasn't saved.\nA newer save was left untouched." if refused else "This win isn't saved."
	text += "\nLoading replaces your current vault.\nCancel to KEEP RUNNING from this win."
	return text + (REVIEW if changed else "")


func _load_dialog(ui: PlayerOrders, button: Button, copy: String) -> void:
	_assert_true(ui.is_new_shift_confirm_open() and ui.briefing_confirm_panel.is_visible_in_tree(), "LOAD confirmation open")
	_assert_true(ui.outcome_panel.is_visible_in_tree() and not ui.briefing_panel.visible, "only confirm over win")
	_assert_equal(ui.briefing_overlay.get_index(), ui.outcome_panel.get_index() + 1, "directly above outcome")
	_assert_true(ui.away_panel.get_index() > ui.briefing_overlay.get_index(), "away card still above")
	_assert_equal(ui._pending_outcome_button, button, "invoking button retained")
	_assert_equal(ui.get("_pending_outcome_load"), true, "pending action is LOAD")
	_assert_equal(ui.briefing_confirm_label.text, copy, "destination and warning")
	_assert_equal(ui.briefing_confirm_ok_button.text, "DISCARD & LOAD", "explicit consent")
	_assert_equal(ui.briefing_confirm_cancel_button.text, "CANCEL [ESC]", "cancel label")
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_cancel_button, "CANCEL has focus")


func _closed(ui: PlayerOrders, index: int) -> void:
	super._closed(ui, index)
	_assert_equal(ui.get("_pending_outcome_load"), false, "no pending LOAD")


func _observe(game: Probe) -> Dictionary:
	return {
		"disk": _disk(game), "counts": _counts(game), "vault": game.create_snapshot(),
		"state": [game.rolls, game.starts, game.simulation_speed, game.user_paused, game.tutorial_open,
			game._protect_external_save, game.outcome_save_failed, game.outcome_save_refused],
	}


func _intact(game: Probe, before: Dictionary) -> void:
	var after := _observe(game)
	_assert_true(after.disk == before.disk, "private files and sidecars byte-identical")
	_assert_equal(after.counts, before.counts, "finish, write, BEGIN and LOAD counts")
	_assert_equal(after.state, before.state, "no rolls, starts, pause, protection or warning changes")
	_assert_true(after.vault == before.vault, "same playable vault")


func _request(game: Probe, menu: bool, copy: String) -> int:
	var ui := game.player_orders
	ui._set_architect_tab("menu")
	var index := ui.briefing_overlay.get_index()
	var button := _load_button(ui, menu)
	var before := _observe(game)
	button.pressed.emit()
	_load_dialog(ui, button, copy)
	_assert_true(ui._outcome_snapshot == game.peek_save(), "entire loadable destination retained")
	_intact(game, before)
	return index


func _loaded(game: Probe, index: int, saved: Dictionary, message := "Wing loaded.") -> void:
	var ui := game.player_orders
	_closed(ui, index)
	_assert_equal([game.loads, game.rolls, game.starts, game.begins], [1, 0, 0, 0], "one LOAD and no wing action")
	_assert_equal([game.wing_seed, game.sublevel, game.day_cycle.current_day, game.food_system.salvage],
		[int(saved.wing_seed), int(saved.sublevel.level), int(saved.day.current_day), int(saved.food.salvage)], "shown wing, day and inventory")
	_assert_equal([game.ended, game.outcome, game.keep_running], [saved.ended, saved.outcome, saved.has("keep_running")], "restored outcome")
	if saved.has("keep_running"):
		_assert_equal(game.keep_running_seconds, saved.keep_running.seconds, "same vault clock")
	_assert_equal(ui.outcome_panel.visible, game.ended or game.outcome == "death", "outcome panel restored")
	_assert_true(game.user_paused and not game.tutorial_open and not ui.is_briefing_open(), "normal paused LOAD")
	_assert_false(game.outcome_save_failed or game.outcome_save_refused, "previous warning gone")
	_assert_equal([game.status_message, game.status_message_left], [message, 5.0], "normal LOAD feedback")
	if game.can_keep_running():
		_offer(game, true)


func _block(game: Probe) -> void:
	# Put the old save on disk before the actual Day 7 write attempt.
	if not _prior_save.is_empty():
		_install(game, _prior_save, _prior_backup)
	super._block(game)


func _destination_case(menu: bool, kind: String) -> void:
	var destination: String = {"win": WON, "running": RUNNING, "external": RUNNING, "death": RECAP, "loss": LOST}.get(kind, IN_PROGRESS)
	var external := kind == "external"
	_prior_save = _saves[destination]
	_prior_backup = kind == "backup"
	var game := _unsaved("external", 1234, 6, true) if external else _unsaved("failed", 7)
	_prior_save = {}
	var ui := game.player_orders
	var saved := game.peek_save()
	var before := _observe(game)
	var index := _request(game, menu, _copy(destination))
	ui.cancel_new_shift()
	_closed(ui, index)
	_assert_equal(root.gui_get_focus_owner(), _load_button(ui, menu), "focus restored")
	_offer(game, false)
	_intact(game, before)
	_assert_equal(game._protect_external_save, external, "recovery protection intact")
	_request(game, menu, _copy(destination))
	ui.briefing_confirm_ok_button.pressed.emit()
	_loaded(game, index, saved, "Wing loaded from the previous intact save." if kind == "backup" else "Wing loaded.")
	_assert_false(game._protect_external_save, "ordinary primary LOAD releases recovery protection")
	_assert_true(_disk(game) == before.disk, "no file changes on LOAD")
	_dispose(game)


func _failed_load(game: Probe, menu: bool, kind: String, index := -1) -> void:
	var ui := game.player_orders
	var before := _observe(game)
	var loads := game.loads
	game.status_message = "before LOAD"
	game.status_message_left = 0.0
	if index == -1:
		index = ui.briefing_overlay.get_index()
		_load_button(ui, menu).pressed.emit()
	else:
		ui.briefing_confirm_ok_button.pressed.emit()
	_closed(ui, index)
	_assert_equal(game.loads, loads + 1, "one ordinary failed LOAD")
	_assert_equal([game.status_message, game.status_message_left], [LOAD_ERRORS[kind], 5.0], "existing failure message and timer")
	_offer(game, false)
	before.counts[-1] += 1 # Count the one permitted LOAD in the inherited counters.
	_intact(game, before)


func _newer(menu: bool, source: String) -> void:
	var game := _unsaved(source)
	var other := game.save_path if source == "backup" else game.save_path + ".bak"
	_write(other, JSON.stringify({"version": 4, "game": _saves[IN_PROGRESS]}, "", true, true))
	_failed_load(game, menu, "newer")
	_assert_true(game.save_game(false, game.checkpoint_path) and not game.save_refused_newer, "unrelated write resets last refusal")
	_assert_equal(DirAccess.remove_absolute(game.save_path if source == "primary" else game.save_path + ".bak"), OK, "remove newer file")
	game.reset_counts()
	var index := _request(game, menu, _copy(IN_PROGRESS, true))
	game.player_orders.briefing_confirm_ok_button.pressed.emit()
	_loaded(game, index, _saves[IN_PROGRESS], "Wing loaded." if source == "backup" else "Wing loaded from the previous intact save.")
	_dispose(game)


func _unavailable(menu: bool) -> void:
	var game := _unsaved()
	game.player_orders._set_architect_tab("menu")
	_assert_false(game.peek_save(game.checkpoint_path).is_empty(), "valid day checkpoint alone is not LOAD")
	for kind: String in LOAD_ERRORS:
		_install(game, _saves[IN_PROGRESS])
		var index := _request(game, menu, _copy(IN_PROGRESS))
		_replace(game, kind)
		if kind == "temporary":
			_assert_true(game.save_load.save_snapshot(_saves[WON], game.save_path + ".tmp").ok, "valid temporary file")
		_assert_true(game.peek_save().is_empty(), "no loadable destination")
		_failed_load(game, menu, kind, index)
		_failed_load(game, menu, kind)
	_dispose(game)


func _ordinary_loads(menu: bool) -> void:
	for kind: String in ["win", "loaded win", "loss", "running loss", "death"]:
		var game := _outcome(kind)
		var ui := game.player_orders
		if kind == "loss":
			game.new_game(false, 333, 6)
			game.begin_shift()
			_lose(game)
		elif kind == "death":
			_live(game)
			_kill(game.residents[0])
			_assert_false(_load_button(ui, false).is_visible_in_tree(), "death recap still hides exit row")
		_install(game, _saves[IN_PROGRESS])
		game.reset_counts()
		ui._set_architect_tab("menu")
		var index := ui.briefing_overlay.get_index()
		_load_button(ui, menu).pressed.emit()
		_loaded(game, index, _saves[IN_PROGRESS])
		_dispose(game)


func _other_loads() -> void:
	for route: String in ["live", "briefing", "direct"]:
		var game := _unsaved() if route == "direct" else _launch()
		var ui := game.player_orders
		_install(game, _saves[WON])
		if route == "live":
			game.begin_shift()
			ui._set_architect_tab("menu")
		var index := ui.briefing_overlay.get_index()
		game.reset_counts()
		match route:
			"direct": _assert_true(game.load_game(), "programmatic LOAD bypasses confirmation")
			"live": _load_button(ui, true).pressed.emit()
			"briefing":
				_assert_true(ui.briefing_load_button.is_visible_in_tree(), "briefing LOAD available")
				ui.briefing_load_button.pressed.emit()
		_loaded(game, index, _saves[WON])
		_dispose(game)


func _legacy_load() -> void:
	# Like save_gate, require empty slots. Additionally require a disposable XDG directory.
	var data := OS.get_environment("XDG_DATA_HOME").simplify_path()
	if not data.begins_with("/tmp/") or not OS.get_user_data_dir().begins_with(data + "/"):
		print("Skipping default-slot legacy fixture outside temporary XDG_DATA_HOME")
		return
	for path: String in [SaveLoad.DEFAULT_PATH, SaveLoad.CHECKPOINT_PATH, SaveLoad.LEGACY_PATH, SaveLoad.LEGACY_CHECKPOINT_PATH]:
		for suffix: String in ["", ".bak", ".tmp"]:
			if FileAccess.file_exists(path + suffix) or DirAccess.dir_exists_absolute(path + suffix):
				_fail("legacy fixture requires empty temporary slots", path + suffix)
				return
	var game := _unsaved()
	var private_path := game.save_path
	var legacy := JSON.stringify({"version": 1, "game": _saves[IN_PROGRESS]}, "", true, true)
	_write(SaveLoad.LEGACY_PATH, legacy)
	_assert_true(game.peek_save().is_empty(), "private slot has no legacy fallback")
	game.save_path = SaveLoad.DEFAULT_PATH
	var index := _request(game, true, _copy(IN_PROGRESS))
	game.player_orders.briefing_confirm_ok_button.pressed.emit()
	_loaded(game, index, _saves[IN_PROGRESS], "Wing loaded from an older save. It now saves to a new file; the old one is kept.")
	_assert_false(FileAccess.file_exists(game.save_path), "no migration write")
	_assert_equal(FileAccess.get_file_as_string(SaveLoad.LEGACY_PATH), legacy, "read-only legacy slot")
	game.save_path = private_path
	_assert_equal(DirAccess.remove_absolute(SaveLoad.LEGACY_PATH), OK, "remove only fixture")
	_dispose(game)


func _refresh_load(game: Probe, button: Button, copy: String) -> void:
	var before := _observe(game)
	var ui := game.player_orders
	_key(KEY_TAB)
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_ok_button, "explicit consent")
	_key(KEY_ENTER)
	_load_dialog(ui, button, copy)
	_assert_true(ui._outcome_snapshot == game.peek_save(), "new full snapshot retained")
	_intact(game, before)


func _revalidate() -> void:
	var game := _unsaved()
	var ui := game.player_orders
	var button := _load_button(ui, true)
	_install(game, _saves[IN_PROGRESS])
	var index := _request(game, true, _copy(IN_PROGRESS))
	for destination: String in [WON, RUNNING, RECAP, LOST, IN_PROGRESS]:
		_install(game, _saves[destination])
		_refresh_load(game, button, _copy(destination))
	game.outcome_save_failed = false
	game.outcome_save_refused = true
	_refresh_load(game, button, _copy(IN_PROGRESS, true))
	game.outcome_save_refused = false
	game.outcome_save_failed = true
	_refresh_load(game, button, _copy(IN_PROGRESS))
	var changed := game.peek_save()
	for delta in [1, 2]:
		changed.food.salvage += delta
		_install(game, changed)
		_refresh_load(game, button, _copy(IN_PROGRESS, false, true))
	_key(KEY_TAB)
	_key(KEY_ENTER)
	_loaded(game, index, changed)
	_dispose(game)


func _retry_load(retry: String) -> void:
	for during: bool in [false, true]:
		var refused := retry in ["checkpoint", "custom"] or (retry == "success" and during)
		var game := _unsaved("primary" if refused else "failed")
		var ui := game.player_orders
		ui._set_architect_tab("menu")
		_install(game, _saves[IN_PROGRESS])
		var index := ui.briefing_overlay.get_index()
		if during:
			_request(game, false, _copy(IN_PROGRESS, refused))
		var path := game.save_path
		match retry:
			"failure": _block(game)
			"refusal": _write(path + ".bak", FUTURE)
			"checkpoint": path = game.checkpoint_path
			"custom": path += ".custom"
		if not during and path == game.save_path:
			(ui.architect_category_rows.menu.get_child(0) as Button).pressed.emit()
		else:
			_assert_equal(game.save_game(true, path), retry in ["success", "checkpoint", "custom"], "manual save result")
		if retry == "failure":
			_unblock(game)
		if retry == "refusal":
			_assert_true(game.save_refused_newer, "retry refused while original reason remains FAILED")
			_assert_equal(DirAccess.remove_absolute(path + ".bak"), OK, "restore loadable slot")
		if retry == "custom":
			_assert_equal(game.peek_save(path).outcome, "win", "custom save succeeded")
			_remove_test_save(path)
		_assert_equal(game.loads, 0, "retry never loads")
		game.reset_counts()
		if retry == "success":
			_offer(game, true)
			var saved := game.peek_save()
			_assert_equal(saved.outcome, "win", "primary retry saved this win")
			if during:
				var before := _observe(game)
				ui.briefing_confirm_ok_button.pressed.emit()
				_closed(ui, index)
				_intact(game, before)
				_offer(game, true)
			_load_button(ui, true).pressed.emit()
			_loaded(game, index, saved)
		else:
			_offer(game, false)
			_assert_equal([game.outcome_save_failed, game.outcome_save_refused], [not refused, refused], "original win warning retained")
			if not during:
				_request(game, true, _copy(IN_PROGRESS, refused))
			ui.briefing_confirm_ok_button.pressed.emit()
			_loaded(game, index, _saves[IN_PROGRESS])
		_dispose(game)


func _stale_load() -> void:
	for kind: String in ["hidden", "continued", "loss", "away"]:
		var game := _unsaved()
		var ui := game.player_orders
		_install(game, _saves[WON])
		var index := _request(game, true, _copy(WON))
		match kind:
			"hidden": ui.hide_outcome()
			"continued": _assert_true(game.start_keep_running(), "win continued")
			"loss":
				_live(game)
				_lose(game)
			"away": ui._show_away_card()
		var before := _observe(game)
		if kind == "away":
			_closed(ui, index)
			_assert_true(ui.is_away_card_open() and not ui.briefing_overlay.visible, "away owns input")
			for menu: bool in [true, false]:
				_load_button(ui, menu).pressed.emit()
		ui.briefing_confirm_ok_button.pressed.emit()
		_closed(ui, index)
		_intact(game, before)
		_dispose(game)


func _away_load(menu: bool) -> void:
	var game := _unsaved()
	var ui := game.player_orders
	var saved: Dictionary = _saves[RUNNING].duplicate(true)
	saved.away.saved_at -= 600
	_install(game, saved)
	_assert_equal(game.peek_away_seconds(saved), 600, "eligible for away replay")
	var index := _request(game, menu, _copy(RUNNING))
	ui.briefing_confirm_ok_button.pressed.emit()
	_closed(ui, index)
	_assert_true(game.away_active() and ui.is_away_card_open(), "ordinary LOAD starts away replay")
	_assert_equal(ui.away_title.text, "CATCHING UP", "replay card")
	_load_button(ui, menu).pressed.emit()
	game.away_ticks_per_frame = 400
	while game.away_active():
		game._advance_away_slice()
	_assert_true(ui.is_away_card_open() and game.user_paused, "away report owns input")
	_assert_equal(ui.away_title.text, "WELCOME BACK", "ordinary LOAD settles away report")
	_load_button(ui, not menu).pressed.emit()
	_closed(ui, index)
	_assert_equal([game.loads, game.starts, game.begins, game.rolls], [1, 0, 0, 0], "no action during replay or report")
	_dispose(game)


func _exclusive() -> void:
	var game := _unsaved()
	var ui := game.player_orders
	_install(game, _saves[WON])
	var index := _request(game, false, _copy(WON))
	var before := _observe(game)
	_load_button(ui, true).pressed.emit()
	for replay: bool in [true, false]:
		_button(ui, replay).pressed.emit()
	_load_dialog(ui, _load_button(ui, false), _copy(WON))
	ui.cancel_new_shift()
	_closed(ui, index)
	for replay: bool in [true, false]:
		_button(ui, replay).pressed.emit()
		for menu: bool in [true, false]:
			_load_button(ui, menu).pressed.emit()
		_dialog(ui, replay, (REPLAY if replay else NEW) + FAILED + SAVED + (REPLAY_SAVED if replay else NEW_SAVED))
		ui.cancel_new_shift()
		_closed(ui, index)
	_intact(game, before)
	_dispose(game)


func _load_persistence() -> void:
	var game := _unsaved()
	_assert_equal(SaveLoad.SAVE_VERSION, 4, "save format")
	_assert_equal(_counts(game), [1, [game.save_path], 1, 1, [], 0, 0], "one win and original attempts")
	_install(game, _saves[IN_PROGRESS])
	for path: String in [game.save_path, game.checkpoint_path, game.best_path, game.records_path]:
		_write(path + ".bak", FileAccess.get_file_as_string(path))
		_write(path + ".tmp", "pending")
	var before := _observe(game)
	var index := _request(game, false, _copy(IN_PROGRESS))
	var expected := WIN_KEYS.duplicate()
	expected.sort()
	var keys := game.create_snapshot().keys()
	keys.sort()
	_assert_equal(keys, expected, "only original keys while open")
	game.player_orders.cancel_new_shift()
	_closed(game.player_orders, index)
	_intact(game, before)
	_assert_true(game.save_game(), "retry after cancel")
	keys = game.peek_save().keys()
	keys.sort()
	_assert_equal(keys, expected, "only original keys persisted")
	_dispose(game)


func _load_controls(refused: bool) -> void:
	var other := _win(65535)
	_live(other)
	var saved := other.peek_save()
	_dispose(other)
	var game := _unsaved("primary" if refused else "failed")
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	ui._set_architect_tab("menu")
	_install(game, saved)
	var destination := "WING 05-FFFF · DAY 12345\nKEEP RUNNING"
	var copy := _copy(destination, refused)
	_assert_equal(_load_button(ui, false).text, "LOAD LAST CHECKPOINT", "unchanged outcome label")
	_assert_equal(_load_button(ui, false).tooltip_text, "Loads the same local save as MENU → LOAD. The day checkpoint uses Retry.", "local slot tooltip")
	_assert_equal(_load_button(ui, true).tooltip_text, "Load the local wing slot", "unchanged MENU tooltip")
	await _layout()
	for i in 6:
		var menu := i % 2 == 1
		var button := _load_button(ui, menu)
		var before := _observe(game)
		var recap := [ui.outcome_text.text, ui.outcome_grade.text, ui.outcome_goal_label.text]
		_click(button.get_global_rect().get_center())
		await _layout()
		_load_dialog(ui, button, copy)
		if not ui.is_new_shift_confirm_open():
			_dispose(game)
			return
		_geometry(ui, copy)
		if i == 0:
			for code: Key in [KEY_TAB, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
				_key(code)
				_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_ok_button, "navigate to consent")
				_key(code)
				_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_cancel_button, "wrap to CANCEL")
			_key(KEY_TAB, true)
			_key(KEY_SPACE)
			_key(KEY_P)
			_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_ok_button, "reverse wrap, Space cannot consent")
			_assert_false(ui.is_work_priorities_open(), "gameplay shortcuts blocked")
			_key(KEY_TAB, true)
			_load_dialog(ui, button, copy)
		match i % 3:
			0: _key(KEY_ESCAPE)
			1: _key(KEY_ENTER)
			2: _click(ui.briefing_confirm_cancel_button.get_global_rect().get_center())
		_closed(ui, index)
		_assert_equal(root.gui_get_focus_owner(), button, "focus returned to invoking LOAD")
		_assert_equal([ui.outcome_text.text, ui.outcome_grade.text, ui.outcome_goal_label.text], recap, "unchanged outcome")
		_offer(game, false)
		_intact(game, before)
	for menu: bool in [false, true]:
		var button := _load_button(ui, menu)
		button.grab_focus()
		for code: Key in [KEY_ENTER, KEY_SPACE]:
			_key(code)
			_load_dialog(ui, button, copy)
			_key(KEY_ESCAPE)
			_closed(ui, index)
			_assert_equal(root.gui_get_focus_owner(), button, "keyboard focus restored")
	var muted := game.vault_audio.muted
	var index_before := _request(game, refused, copy)
	_key(KEY_M)
	_assert_equal(game.vault_audio.muted, not muted, "M still mutes")
	_key(KEY_M)
	saved.food.salvage += 1
	_install(game, saved)
	_refresh_load(game, _load_button(ui, refused), copy + REVIEW)
	await _layout()
	_geometry(ui, copy + REVIEW)
	_click(ui.briefing_confirm_ok_button.get_global_rect().get_center())
	_loaded(game, index_before, saved)
	_dispose(game)
