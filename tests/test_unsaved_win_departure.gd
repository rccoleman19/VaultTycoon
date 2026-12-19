extends "res://tests/test_outcome_vault_confirm.gd"

# Reuse the private launch, action counters, disk fixtures, real input and Slice 31 assertions.
const AwayHint := preload("res://tests/test_outcome_away_hint.gd")
const FAILED := "This win isn't saved.\nLeave now and you can't KEEP RUNNING\nfrom this win."
const REFUSED := "This win wasn't saved.\nA newer save was left untouched.\nLeave now and you can't KEEP RUNNING\nfrom this win."
const RETRY := "\nCancel to retry MENU → SAVE."
const NEW := "Start a new wing?\n"
const REPLAY := "Replay this wing?\n"
const SAVED := "\nWING 05-1092 · DAY 7 · SHIFT WON\n"
const LIVE := "\nWING 05-1092 · DAY 12345 · KEEP RUNNING\n"
const NEW_SAVED := "This saved win can still KEEP RUNNING.\nLOAD brings it back until SAVE or Day 2."
const REPLAY_SAVED := "You can still KEEP RUNNING.\nAfter BEGIN, use MENU → LOAD\nbefore SAVE or Day 2 replaces your save."
const NEW_RUNNING := "LOAD can bring this vault back.\nSAVE or Day 2 replaces your save."
const REPLAY_RUNNING := "After BEGIN, return with MENU → LOAD.\nSAVE or Day 2 replaces your save."
const UNPROTECTED := ["missing", "corrupt", "invalid", "newer", "progress", "loss"]
const FUTURE := '{"version":5}'


class Best extends WingBest:
	var writes := 0

	func _write(document: Dictionary, status: int) -> bool:
		writes += 1
		return super._write(document, status)


class Slots extends AwayHint.Slots:
	var wins := 0


func _run() -> void:
	root.size = Vector2i(1280, 720)
	for kind: String in UNPROTECTED:
		_run_case("failed win over " + kind + " and saved win control", _unprotected.bind(kind))
	for source: String in ["primary", "backup"]:
		_run_case("newer " + source + " refuses the win", _refused.bind(source))
	for kind: String in ["win", "live", "backup"]:
		_run_case("combined warning over " + kind, _combined.bind(kind))
	for protected_slot: bool in [false, true]:
		_run_case("memory recovery, protected vault = " + str(protected_slot), _external.bind(protected_slot))
	for reason: String in ["failed", "primary"]:
		await _run_frame_case(reason + " • pointer, keyboard, focus and layout", _controls.bind(reason))
		_run_case(reason + " • MENU SAVE before departure", _menu_retry.bind(reason))
	for retry: String in ["success", "failure", "refusal", "checkpoint", "custom"]:
		_run_case("direct SAVE during confirmation • " + retry, _open_retry.bind(retry))
	_run_case("retry resolves warning even with identical disk contents", _identical_retry)
	_run_case("protected vault appears, changes identity and inventory", _disk_refresh)
	_run_case("protected vault disappears or becomes unprotected", _disk_abort)
	_run_case("resolved flags without a vault, unprotected changes, warning changes", _other_changes)
	_run_case("stale win and away takeover", _takeover)
	_run_case("death, ordinary loss and Keep Running loss", _losses)
	_run_case("launch NEW SHIFT, loaded win and legacy seed", _launch_and_legacy)
	_run_case("version, win keys and write counters", _persistence)
	_finish_suite("UNSAVED WIN DEPARTURE")


func _launch(saved := {}) -> Probe:
	# super applies PrivateSave before _ready, including private records, Best and preferences.
	var game := super._launch(saved)
	game.save_load.set_script(Slots)
	game._wing_records = AwayHint.Records.new()
	game._wing_best = Best.new()
	game.game_won.connect(func(_alive: int) -> void: (game.save_load as Slots).wins += 1)
	return game


func _block(game: Probe) -> void:
	_assert_equal(DirAccess.make_dir_absolute(game.save_path + ".tmp"), OK, "block temporary write")


func _unblock(game: Probe) -> void:
	_assert_equal(DirAccess.remove_absolute(game.save_path + ".tmp"), OK, "unblock temporary write")


func _unsaved(reason := "failed", seed_value := 4242, level := 5, protected_slot := false) -> Probe:
	var game := _launch()
	if reason == "external":
		var recovered := _older(true)
		_assert_true(game.recover_switch_vault(recovered), "recover live vault from memory")
		if protected_slot:
			_assert_true(game.save_load.save_snapshot(recovered, game.save_path).ok, "external live vault")
	game.new_game(false, seed_value, level)
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 100.0, "current_day": 3, "completed": false})
	game.breach_system.advance(0.0, 100.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	_calm(game)
	match reason:
		"failed": _block(game)
		"primary": _write(game.save_path, FUTURE)
		"backup": _write(game.save_path + ".bak", FUTURE)
	var slots := game.save_load as Slots
	slots.writes.clear()
	game.reset_counts()
	var primary := _primary_files(game)
	game.step_simulation(1.0)
	if reason == "failed":
		_unblock(game)
	var refused := reason in ["primary", "backup"]
	_assert_true(game.can_keep_running() and game.player_orders.outcome_panel.visible, "real Day 7 win")
	_assert_equal([game.outcome_save_failed, game.outcome_save_refused], [not refused, refused], "win result")
	_assert_equal(game.writes, [game.save_path], "one automatic primary attempt")
	_assert_equal(slots.writes, [] if reason == "external" else [game.save_path], "only recovery blocks before disk")
	_assert_equal(slots.wins, 1, "one finish signal")
	_assert_true(primary == _primary_files(game), "failed automatic write leaves primary and backup intact")
	_offer(game, false)
	game.reset_counts()
	return game


func _primary_files(game: Probe) -> Dictionary:
	var files := {}
	for path: String in [game.save_path, game.save_path + ".bak", game.save_path + ".tmp"]:
		if FileAccess.file_exists(path):
			files[path] = FileAccess.get_file_as_bytes(path)
	return files


func _offer(game: Probe, caption: bool) -> void:
	var ui := game.player_orders
	_assert_true(game.can_keep_running() and ui.keep_running_button.is_visible_in_tree() and not ui.keep_running_button.disabled, "KEEP RUNNING available")
	_assert_equal(ui.keep_running_button.tooltip_text, AwayHint.TOOLTIP, "away tooltip unchanged")
	_assert_equal(ui.outcome_away_hint.is_visible_in_tree(), caption, "away caption visibility")
	if caption:
		_assert_equal(ui.outcome_away_hint.text, AwayHint.CAPTION, "away caption unchanged")


func _counts(game: Probe) -> Array:
	var slots := game.save_load as Slots
	return [slots.wins, slots.writes.duplicate(), (game.wing_records() as AwayHint.Records).writes,
		(game.wing_best() as Best).writes, game.writes.duplicate(), game.begins, game.loads]


func _unchanged(game: Probe, disk: Dictionary, counts: Array) -> void:
	_assert_true(_disk(game) == disk, "all private files and sidecars byte-identical")
	_assert_equal(_counts(game), counts, "no finish, writes, BEGIN or LOAD")


func _closed(ui: PlayerOrders, index: int) -> void:
	super._closed(ui, index)
	_assert_equal(ui._pending_win_warning, PlayerOrders.WinSaveWarning.NONE, "warning cleared")


func _cycle(game: Probe, replay: bool, copy: String, expected_snapshot := {}) -> void:
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	var button := _button(ui, replay)
	var disk := _disk(game)
	var counts := _counts(game)
	var before := game.create_snapshot()
	button.pressed.emit()
	_dialog(ui, replay, copy)
	_assert_true(ui._outcome_snapshot == expected_snapshot, "separate disk snapshot")
	_unchanged(game, disk, counts)
	ui.cancel_new_shift()
	_closed(ui, index)
	_assert_equal(root.gui_get_focus_owner(), button, "cancel restores action focus")
	_assert_true(game.create_snapshot() == before, "same playable win")
	_assert_equal([game.starts, game.rolls], [0, 0], "no start or roll")
	_offer(game, false)
	_unchanged(game, disk, counts)


func _accept(game: Probe, replay: bool, index: int, pointer := false) -> void:
	var ui := game.player_orders
	var seed_before := game.wing_seed
	var level := game.sublevel
	var deepest := game.unlocked_sublevel()
	var disk := _disk(game)
	var counts := _counts(game)
	if pointer:
		_click(ui.briefing_confirm_ok_button.get_global_rect().get_center())
	else:
		ui.briefing_confirm_ok_button.pressed.emit()
	_closed(ui, index)
	_opening(game, replay, seed_before, level, deepest)
	_unchanged(game, disk, counts)


func _unprotected(kind: String) -> void:
	var game := _unsaved()
	_replace(game, kind)
	for replay: bool in [false, true]:
		_cycle(game, replay, (REPLAY if replay else NEW) + FAILED + RETRY)
	_dispose(game)
	for replay: bool in [false, true]:
		game = _win()
		_replace(game, kind)
		var disk := _disk(game)
		var counts := _counts(game)
		_button(game.player_orders, replay).pressed.emit()
		_opening(game, replay, 4242, 5, 4)
		_unchanged(game, disk, counts)
		_dispose(game)


func _refused(source: String) -> void:
	var game := _unsaved(source)
	for replay: bool in [false, true]:
		_cycle(game, replay, (REPLAY if replay else NEW) + REFUSED)
	_assert_true(game.save_game(false, game.checkpoint_path) and not game.save_refused_newer, "unrelated write resets mutable refusal")
	game.reset_counts()
	_cycle(game, true, REPLAY + REFUSED)
	_dispose(game)


func _older(live: bool) -> Dictionary:
	var other := _win()
	if live:
		_live(other)
	var snapshot := other.peek_save()
	_dispose(other)
	return snapshot


func _install(game: Probe, snapshot: Dictionary, backup := false) -> void:
	_remove_test_save(game.save_path)
	var path := game.save_path + ".bak" if backup else game.save_path
	_assert_true(game.save_load.save_snapshot(snapshot, path).ok, "install disk vault")
	if backup:
		_write(game.save_path, "null")
		_assert_true(game.peek_switch_primary().is_empty(), "primary unusable")
	_assert_true(game.peek_save() == snapshot, "LOAD would accept the disk vault")


func _combined(kind: String) -> void:
	var live := kind != "win"
	var snapshot := _older(live)
	for reason: String in ["failed", "primary"]:
		var game := _unsaved(reason, 1234, 6)
		_install(game, snapshot, kind == "backup")
		var warning := FAILED if reason == "failed" else REFUSED
		_cycle(game, false, NEW + warning + (LIVE + NEW_RUNNING if live else SAVED + NEW_SAVED), snapshot)
		_cycle(game, true, REPLAY + warning + (LIVE + REPLAY_RUNNING if live else SAVED + REPLAY_SAVED), snapshot)
		_dispose(game)


func _external(protected_slot: bool) -> void:
	for replay: bool in [false, true]:
		var game := _unsaved("external", 1234, 6, protected_slot)
		var ui := game.player_orders
		var index := ui.briefing_overlay.get_index()
		var copy := (REPLAY if replay else NEW) + FAILED
		copy += LIVE + (REPLAY_RUNNING if replay else NEW_RUNNING) if protected_slot else RETRY
		_cycle(game, replay, copy, game.peek_save())
		var primary := _primary_files(game)
		var slots := game.save_load as Slots
		var writes := slots.writes.duplicate()
		_assert_false(game.save_game(false), "automatic primary still blocked after cancel")
		_assert_equal(slots.writes, writes, "no disk attempt")
		game.reset_counts()
		_button(ui, replay).pressed.emit()
		_dialog(ui, replay, copy)
		_accept(game, replay, index)
		_assert_false(game.save_game(false), "automatic primary still blocked after confirm")
		game.begin_shift()
		game.day_cycle.advance(40.0)
		_assert_equal(slots.writes, [game.checkpoint_path, game.checkpoint_path], "next wing writes checkpoints alone through Day 2")
		_assert_true(_primary_files(game) == primary, "external slot untouched")
		_dispose(game)


func _geometry(ui: PlayerOrders, copy: String) -> void:
	_fits(ui, copy.count("\n") + 1)
	var panel := ui.briefing_confirm_panel.get_global_rect()
	_assert_true(absf(panel.get_center().x - 640.0) <= 1.0, "horizontally centered")
	var label := ui.briefing_confirm_label
	var font := label.get_theme_font("font")
	for line: String in copy.split("\n"):
		var width := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
		_assert_true(width <= label.size.x, "line fits: " + line)
	for button: Button in [ui.briefing_confirm_cancel_button, ui.briefing_confirm_ok_button]:
		_assert_true(label.get_global_rect().end.y <= button.get_global_rect().position.y, "text clear of buttons")


func _controls(reason: String) -> void:
	var live := _older(true)
	var won := _older(false)
	var game := _unsaved(reason, 1234, 6)
	var warning := FAILED if reason == "failed" else REFUSED
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	game.simulation_speed = 3
	for path: String in [game.checkpoint_path, game.records_path, game.best_path]:
		_write(path + ".tmp", "pending")
		_write(path + ".bak", FileAccess.get_file_as_string(path))
	await _layout()
	for i in 6:
		var replay := i % 2 == 1
		var button := _button(ui, replay)
		var copy := (REPLAY if replay else NEW) + warning
		if i < 2:
			if reason == "failed":
				copy += RETRY
		elif i < 4:
			_install(game, live)
			copy += LIVE + (REPLAY_RUNNING if replay else NEW_RUNNING)
		else:
			_install(game, won)
			copy += SAVED + (REPLAY_SAVED if replay else NEW_SAVED)
		var before := game.create_snapshot()
		var disk := _disk(game)
		var counts := _counts(game)
		var recap := [ui.outcome_text.text, ui.outcome_grade.text, ui.outcome_goal_label.text]
		_click(button.get_global_rect().get_center())
		await _layout()
		_dialog(ui, replay, copy)
		_geometry(ui, copy)
		_button(ui, not replay).pressed.emit()
		_click(Vector2(10, 10))
		_assert_equal(ui._pending_outcome_button, button, "second request cannot switch action")
		if i == 0:
			for code: Key in [KEY_TAB, KEY_LEFT, KEY_UP, KEY_RIGHT, KEY_DOWN]:
				_key(code)
				_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_ok_button, "navigate to action")
				_key(code)
				_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_cancel_button, "wrap to cancel")
			_key(KEY_TAB, true)
			_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_ok_button, "reverse wrap")
			_key(KEY_SPACE)
			_key(KEY_P)
			_assert_false(ui.is_work_priorities_open(), "gameplay blocked")
			_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_ok_button, "Space cannot accept")
			_key(KEY_TAB, true)
		_dialog(ui, replay, copy)
		_unchanged(game, disk, counts)
		match i % 3:
			0: _key(KEY_ESCAPE)
			1: _key(KEY_ENTER)
			2: _click(ui.briefing_confirm_cancel_button.get_global_rect().get_center())
		_closed(ui, index)
		_assert_equal(root.gui_get_focus_owner(), button, "focus back on invoking button")
		_assert_equal([ui.outcome_text.text, ui.outcome_grade.text, ui.outcome_goal_label.text], recap, "same outcome text")
		_assert_true(game.create_snapshot() == before, "identical playable win")
		_assert_equal([game.simulation_speed, game.user_paused, game.tutorial_open, game.rolls, game.starts], [3, true, false, 0, 0], "unchanged speed, pause and counters")
		_offer(game, false)
		_unchanged(game, disk, counts)
	var replay := reason == "primary"
	_click(_button(ui, replay).get_global_rect().get_center())
	await _layout()
	var muted := game.vault_audio.muted
	_key(KEY_M)
	_assert_equal(game.vault_audio.muted, not muted, "M mutes inside confirmation")
	_key(KEY_M)
	_accept(game, replay, index, true)
	_dispose(game)


func _menu_retry(reason: String) -> void:
	var game := _unsaved(reason)
	var ui := game.player_orders
	var save := ui.architect_category_rows["menu"].get_child(0) as Button
	_assert_equal(save.text, "SAVE", "manual SAVE")
	if reason == "failed":
		_block(game)
	save.pressed.emit()
	if reason == "failed":
		_unblock(game)
	_assert_equal([game.outcome_save_failed, game.outcome_save_refused], [reason == "failed", reason == "primary"], "failed retry preserves reason")
	game.reset_counts()
	_cycle(game, false, NEW + (FAILED + RETRY if reason == "failed" else REFUSED))
	_remove_test_save(game.save_path)
	save.pressed.emit()
	_assert_false(game.outcome_save_failed or game.outcome_save_refused, "manual retry resolves flags")
	_assert_equal(game.peek_save().get("outcome"), "win", "win now saved")
	_offer(game, true)
	for replay: bool in [false, true]:
		_button(ui, replay).pressed.emit()
		_dialog(ui, replay, REPLAY_WIN if replay else NEW_WIN)
		ui.cancel_new_shift()
		_offer(game, true)
	_dispose(game)


func _open_retry(retry: String) -> void:
	var refused := retry in ["checkpoint", "custom"]
	var game := _unsaved("backup" if refused else "failed")
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	_button(ui, true).pressed.emit()
	_dialog(ui, true, REPLAY + (REFUSED if refused else FAILED + RETRY))
	var path := game.save_path
	match retry:
		"failure": _block(game)
		"refusal": _write(path, FUTURE)
		"checkpoint": path = game.checkpoint_path
		"custom": path += ".custom"
	_assert_equal(game.save_game(true, path), retry in ["success", "checkpoint", "custom"], "manual result")
	if retry == "failure":
		_unblock(game)
	_assert_equal(game.save_refused_newer, retry == "refusal", "last write result")
	_assert_equal([game.outcome_save_failed, game.outcome_save_refused], [not refused and retry != "success", refused], "only primary retry resolves warning")
	_offer(game, retry == "success")
	game.reset_counts()
	if retry == "success":
		_recheck(game, REPLAY_WIN)
		_offer(game, true)
	_accept(game, true, index)
	if retry == "custom":
		_assert_equal(game.peek_save(path).get("outcome"), "win", "custom file holds win")
		_remove_test_save(path)
	_dispose(game)


func _identical_retry() -> void:
	var game := _unsaved()
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	# An external copy of this win cannot clear the in-memory outcome flags.
	_assert_true(game.save_load.save_snapshot(game.create_snapshot(), game.save_path).ok, "external copy")
	var before := game.peek_save()
	_button(ui, true).pressed.emit()
	_dialog(ui, true, REPLAY + FAILED + SAVED + REPLAY_SAVED)
	_assert_true(game.save_game() and game.peek_save() == before, "retry writes identical snapshot")
	game.reset_counts()
	_recheck(game, REPLAY_WIN)
	_accept(game, true, index)
	_dispose(game)


func _recheck(game: Probe, copy: String) -> void:
	var ui := game.player_orders
	var disk := _disk(game)
	var counts := _counts(game)
	_key(KEY_TAB)
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_confirm_ok_button, "explicit consent")
	_key(KEY_ENTER)
	_dialog(ui, true, copy)
	_assert_equal([game.starts, game.rolls], [0, 0], "fresh consent required")
	_unchanged(game, disk, counts)


func _disk_refresh() -> void:
	var won := _older(false)
	var live := _older(true)
	var game := _unsaved("failed", 1234, 6)
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	_button(ui, true).pressed.emit()
	_dialog(ui, true, REPLAY + FAILED + RETRY)
	_install(game, won)
	_recheck(game, REPLAY + FAILED + SAVED + REPLAY_SAVED)
	_install(game, live)
	_recheck(game, REPLAY + FAILED + LIVE + REPLAY_RUNNING)
	live.food.salvage += 1
	_install(game, live)
	_recheck(game, REPLAY + FAILED + LIVE + REPLAY_RUNNING)
	_assert_true(ui._outcome_snapshot == live, "inventory-only change retained")
	_accept(game, true, index)
	_dispose(game)


func _expect_abort(game: Probe, index: int) -> void:
	var ui := game.player_orders
	var disk := _disk(game)
	var counts := _counts(game)
	ui.briefing_confirm_ok_button.pressed.emit()
	_closed(ui, index)
	_assert_equal(root.gui_get_focus_owner(), ui.outcome_replay_button, "abort restores replay focus")
	_assert_equal([game.status_message, game.status_message_left], [CHANGED, 5.0], "save changed feedback")
	_assert_equal([game.starts, game.rolls], [0, 0], "no departure")
	_unchanged(game, disk, counts)


func _disk_abort() -> void:
	var live := _older(true)
	var game := _unsaved("failed", 1234, 6)
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	for kind: String in UNPROTECTED:
		_install(game, live)
		_button(ui, true).pressed.emit()
		_dialog(ui, true, REPLAY + FAILED + LIVE + REPLAY_RUNNING)
		_replace(game, kind)
		_expect_abort(game, index)
		_offer(game, false)
		_cycle(game, true, REPLAY + FAILED + RETRY)
	_dispose(game)


func _other_changes() -> void:
	var game := _unsaved()
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	_button(ui, true).pressed.emit()
	_assert_true(game.save_game(), "primary retry succeeded")
	_replace(game, "missing")
	_expect_abort(game, index)
	_dispose(game)

	game = _unsaved()
	ui = game.player_orders
	index = ui.briefing_overlay.get_index()
	_button(ui, true).pressed.emit()
	# Direct retries preserve the original reason. Simulate a change of that reason alone.
	game.outcome_save_failed = false
	game.outcome_save_refused = true
	_recheck(game, REPLAY + REFUSED)
	game.outcome_save_failed = true
	game.outcome_save_refused = false
	_recheck(game, REPLAY + FAILED + RETRY)
	_replace(game, "progress")
	_accept(game, true, index)
	_dispose(game)


func _takeover() -> void:
	var won := _older(false)
	for kind: String in ["hidden", "continued", "loss", "away"]:
		var game := _unsaved("primary", 1234, 6)
		var ui := game.player_orders
		var index := ui.briefing_overlay.get_index()
		_install(game, won)
		_button(ui, false).pressed.emit()
		_dialog(ui, false, NEW + REFUSED + SAVED + NEW_SAVED)
		match kind:
			"hidden": ui.hide_outcome()
			"continued": _assert_true(game.start_keep_running(), "win no longer applicable")
			"loss":
				_live(game)
				_lose(game)
				_assert_true(ui.outcome_panel.visible, "different outcome on same panel")
			"away": ui._show_away_card()
		var disk := _disk(game)
		var counts := _counts(game)
		if kind == "away":
			_closed(ui, index)
			_assert_true(ui.is_away_card_open() and not ui.briefing_overlay.visible, "away owns overlay")
			for replay: bool in [false, true]:
				_button(ui, replay).pressed.emit()
		ui.briefing_confirm_ok_button.pressed.emit()
		_closed(ui, index)
		_assert_equal([game.starts, game.rolls], [0, 0], "stale request cannot start")
		_unchanged(game, disk, counts)
		_dispose(game)


func _losses() -> void:
	_ordinary()
	var game := _unsaved()
	_live(game)
	_lose(game)
	game.reset_counts()
	var ui := game.player_orders
	var index := ui.briefing_overlay.get_index()
	var cause := ui.outcome_grade.text
	_assert_true(cause.begins_with("LIKELY CAUSE"), "Keep Running loss cause")
	_button(ui, true).pressed.emit()
	_dialog(ui, true, REPLAY_LIVE)
	_replace(game, "missing")
	_expect_abort(game, index)
	_assert_equal(ui.outcome_grade.text, CHANGED, "loss warning above backdrop")
	_button(ui, false).pressed.emit()
	_opening(game, false, 4242, 5, 4)
	_dispose(game)


func _launch_and_legacy() -> void:
	var game := _launch(_older(false))
	var ui := game.player_orders
	ui.briefing_begin_button.pressed.emit()
	_assert_equal(ui.briefing_confirm_label.text, "Start a new shift?\nYour Day 7 win can still keep running.", "launch confirmation")
	_assert_equal(ui.briefing_confirm_ok_button.text, "START NEW SHIFT", "launch action")
	_key(KEY_ESCAPE)
	_assert_equal(root.gui_get_focus_owner(), ui.briefing_begin_button, "launch focus")
	ui.briefing_continue_button.pressed.emit()
	_offer(game, true)
	_button(ui, false).pressed.emit()
	_dialog(ui, false, NEW_WIN)
	ui.cancel_new_shift()
	_replace(game, "missing")
	game.reset_counts()
	_button(ui, true).pressed.emit()
	_opening(game, true, 4242, 5, 7)
	_dispose(game)

	game = _unsaved("failed", 0, 7)
	ui = game.player_orders
	_assert_false(ui.outcome_replay_button.is_visible_in_tree(), "seed zero hides replay")
	_cycle(game, false, NEW + FAILED + RETRY)
	var index := ui.briefing_overlay.get_index()
	_button(ui, false).pressed.emit()
	_accept(game, false, index)
	_dispose(game)


func _persistence() -> void:
	var game := _unsaved()
	var ui := game.player_orders
	_assert_equal(SaveLoad.SAVE_VERSION, 4, "unchanged format")
	var expected := ["map", "buildings", "residents", "food", "oxygen", "day", "breach", "wing_orders",
		"jobs", "next_building_id", "camera", "ended", "outcome", "wing_seed", "map_layout", "crew_traits", "sublevel", "day4_supply_cache"]
	expected.sort()
	var keys := game.create_snapshot().keys()
	keys.sort()
	_assert_equal(keys, expected, "literal Day 7 keys")
	_assert_equal(_counts(game), [1, [game.save_path], 1, 1, [], 0, 0], "one finish and one write attempt per store")
	_cycle(game, true, REPLAY + FAILED + RETRY)
	var before := game.create_snapshot()
	_button(ui, false).pressed.emit()
	_assert_true(game.create_snapshot() == before, "no transient keys or changes while open")
	_assert_true(game.save_game(), "manual primary retry with open dialog")
	keys = game.peek_save().keys()
	keys.sort()
	_assert_equal(keys, expected, "saved retry has only original keys")
	game.reset_counts()
	var disk := _disk(game)
	var counts := _counts(game)
	ui.briefing_confirm_ok_button.pressed.emit()
	_dialog(ui, false, NEW_WIN)
	ui.cancel_new_shift()
	_offer(game, true)
	_unchanged(game, disk, counts)
	_dispose(game)
