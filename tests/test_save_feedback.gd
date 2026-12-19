extends "res://tests/contracts_base.gd"

const WIN_BODY := "The pressure breach was contained, breathable air was restored, and the wing remained inhabited through seven full days. 4 residents survived. "
const SAVED := "Your local victory state has been saved."
const REFUSED := "This build did not save over a newer save."
const UNSAVED := "Win not saved. Retry with MENU → SAVE."
const PRIMARY := "Progress not saved. Retry with MENU → SAVE."
const CHECKPOINT := "Wing saved. Day checkpoint failed."
const RECOVERED := "Autosave working again."
const NEWER := "This save is from a newer Vault Tycoon. It was left untouched."
const WRITE_CODES := {"ok": VaultGame.WriteOutcome.OK, "fail": VaultGame.WriteOutcome.FAILED, "newer": VaultGame.WriteOutcome.REFUSED_NEWER}
const MANUAL_STATUS := {
	"ok": "Wing saved locally.",
	"fail": "Could not finish writing the local save.",
	"newer": NEWER,
}
const DONE := "CONTRACT 1 DONE · rank 1 SCRAP POST · payday +10 mood · +1 Reclaimer slot"
const MILESTONE := "MILESTONE · HOME COMFORTS · +10 salvage"
const BASE_KEYS := ["map", "buildings", "residents", "food", "oxygen", "day", "breach", "wing_orders",
	"jobs", "next_building_id", "camera", "ended", "outcome", "wing_seed", "day4_supply_cache"]


# Only paths registered for this game's PrivateSave cleanup can reach the filesystem.
class SlotDouble extends SaveLoad:
	var owned: Array[String]
	var primary := "ok"
	var checkpoint := "ok"
	var writes: Array[String] = []

	func save_snapshot(snapshot: Dictionary, path := DEFAULT_PATH) -> Dictionary:
		if path not in owned:
			return {"ok": false, "message": "Unowned slot"}
		writes.append(path)
		var result := "ok"
		if path == owned[0]:
			result = primary
		elif path == owned[1]:
			result = checkpoint
		match result:
			"fail":
				return {"ok": false, "message": "Could not finish writing the local save."}
			"newer":
				return {"ok": false, "newer": true, "message": NEWER_MESSAGE}
		return super.save_snapshot(snapshot, path)

	func load_snapshot(path := DEFAULT_PATH) -> Dictionary:
		if path not in owned:
			return {"ok": false, "message": "Unowned slot"}
		return super.load_snapshot(path)


func _spawn_game() -> VaultGame:
	var game := MAIN_SCENE.instantiate() as VaultGame
	PrivateSave.apply(game)
	var slots := SlotDouble.new()
	slots.owned = game.get_meta("private_save_owned")
	slots.owned.append(game.save_path.get_basename() + "_custom.json")
	game.get_node("SaveLoad").free()
	slots.name = "SaveLoad"
	game.add_child(slots)
	game.set_away_clock(func() -> int: return 1800000000)
	root.add_child(game)
	game.set_process(false)
	return game


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("win, retry, reload and reset", _win_feedback)
	_run_case("unsuccessful win save isolation and reset", _dirty_win_reset)
	_run_case("day-start results and slot isolation", _day_feedback)
	_run_case("breach response, seal and stale warning", _breach_priority)
	_run_case("Keep Running confirmation and save transitions", _transitions)
	_run_case("manual SAVE supersedes pending autosave feedback", _manual_feedback)
	_run_case("manual SAVE resolves primary failure suppression", _manual_retry)
	_run_case("refusal discards pending warning but preserves recovery", _pending_refusal)
	_run_case("renewed primary failure after checkpoint refusal", _renewed_primary_failure)
	_run_case("milestone and contract ownership", _status_priority)
	_run_case("Cook restores milestone before pending save warning", _cook_milestone)
	_run_case("resident death and terminal loss supersede warnings", _death_feedback)
	_run_case("rolled-back death preserves pending feedback", _rollback_feedback)
	for scenario: String in ["sync", "sliced", "danger", "rollback", "overtime", "zero"]:
		_run_case("away settlement: " + scenario, _away_feedback.bind(scenario))
	_run_case("away transitions and delayed recovery", _away_transitions)
	await _run_frame_case("tool status widths at 1280x720", _warning_widths)
	_finish_suite("SAVE FEEDBACK")


func _status(game: VaultGame, expected: String, seconds := 3.0) -> void:
	game.player_orders.refresh()
	_assert_equal(game.status_message, expected, "status text")
	_assert_equal(game.status_message_left, seconds, "status lifetime for " + expected)
	_assert_equal(game.player_orders.tool_status.text, game.active_tool.to_upper() + " // " + expected, "rendered status")


func _win_panel(game: VaultGame, expected: String) -> void:
	var ui := game.player_orders
	ui.refresh()
	_assert_true(game.ended and game.outcome == "win" and ui.outcome_panel.visible, "win remains on screen")
	_assert_equal([game.outcome_save_failed, game.outcome_save_refused], [expected == UNSAVED, expected == REFUSED], "win result")
	_assert_equal(ui.outcome_text.text, WIN_BODY + expected, "only the final sentence varies")
	var actions: Array[String] = []
	for button: Button in ui.outcome_panel.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and not button.disabled:
			actions.append(button.text)
	for action: String in ["LOAD LAST CHECKPOINT", "NEW WING", "REPLAY WING", "KEEP RUNNING"]:
		_assert_true(action in actions, action + " remains available")


func _shape(game: VaultGame, extra: Array) -> void:
	var keys := game.create_snapshot().keys()
	var expected := BASE_KEYS + extra
	keys.sort()
	expected.sort()
	_assert_equal(keys, expected, "exact snapshot keys, no feedback fields")


func _reset_state(game: VaultGame) -> void:
	_assert_false(game.outcome_save_failed or game.outcome_save_refused, "win result cleared")
	_assert_equal([game._primary_write, game._checkpoint_write], [VaultGame.WriteOutcome.NONE, VaultGame.WriteOutcome.NONE], "slot history cleared")
	_assert_equal([game._autosave_failure, game._pending_save_warning], ["", ""], "warning state cleared")


func _win_retry(game: VaultGame, result: String, sentence: String) -> void:
	var slots := game.save_load as SlotDouble
	# Let any previous status count down so each retry must restart the timer.
	game._process(0.25)
	slots.primary = result
	slots.writes.clear()
	_assert_equal(game.save_game(), result == "ok", "manual win retry: " + result)
	_assert_equal(slots.writes, [game.save_path], "one primary write per retry")
	_assert_equal(game._primary_write, WRITE_CODES[result], "primary outcome for retry: " + result)
	_assert_equal(game.save_refused_newer, result == "newer", "refusal flag for retry: " + result)
	_win_panel(game, sentence)
	_status(game, MANUAL_STATUS[result], 4.0)


func _finish_win(result: String, wins: Array) -> VaultGame:
	var game := _spawn_game()
	game.new_game(false, 4242)
	game.begin_shift()
	game.day_cycle.deserialize({"elapsed_seconds": 100.0, "current_day": 3, "completed": false})
	game.breach_system.advance(0.0, 100.0)
	game.breach_system.patch_delivered = BreachSystem.PATCH_COST
	game.breach_system.apply_patch_work(100.0)
	game.job_system.rebuild_from_state()
	game.day_cycle.deserialize({"elapsed_seconds": 279.5, "current_day": 7, "completed": false})
	game.oxygen_system.oxygen = 100.0
	var slots := game.save_load as SlotDouble
	slots.primary = result
	slots.writes.clear()
	game.game_won.connect(func(alive: int) -> void: wins.append(alive))
	game.step_simulation(1.0)
	return game


func _dirty_win_reset() -> void:
	for result: String in ["fail", "newer"]:
		var sentence := UNSAVED if result == "fail" else REFUSED
		for reload_win: bool in [false, true]:
			var game := _finish_win(result, [])
			_win_panel(game, sentence)
			if reload_win:
				var slots := game.save_load as SlotDouble
				slots.primary = "ok"
				slots.writes.clear()
				_assert_true(game.save_game(false), "silent primary saves a loadable win")
				_assert_equal(slots.writes, [game.save_path], "silent primary only")
				_win_panel(game, sentence)
				_assert_true(game.save_game(true, game.checkpoint_path), "manual checkpoint succeeds")
				_assert_equal(slots.writes, [game.save_path, game.checkpoint_path], "checkpoint adds one write")
				_win_panel(game, sentence)
				_assert_true(game.load_game(), "reload win from " + sentence)
				_reset_state(game)
				_win_panel(game, SAVED)
			else:
				game.new_game()
				_reset_state(game)
			_dispose(game)


func _check_win_invariants(game: VaultGame, wins: Array, snapshot: Dictionary) -> void:
	_assert_equal(wins, [4], "no second win signal")
	_assert_equal(game.finish_record, {"sentinel": true}, "no second finish recording")
	_assert_variants_equal(snapshot, game.create_snapshot(), "retries cannot change saved state")


func _win_feedback() -> void:
	_assert_equal(SaveLoad.SAVE_VERSION, 4, "format stays at v4")
	for result: String in ["ok", "newer", "fail"]:
		var wins := []
		var game := _finish_win(result, wins)
		var slots := game.save_load as SlotDouble
		var sentence: String = {"ok": SAVED, "newer": REFUSED, "fail": UNSAVED}[result]
		_win_panel(game, sentence)
		_assert_equal(slots.writes, [game.save_path], "exactly one win save")
		_shape(game, ["map_layout", "crew_traits"])
		var snapshot := game.create_snapshot()
		# _record_finish resets finish_record even when records are disabled.
		game.finish_record = {"sentinel": true}
		_win_retry(game, "fail", sentence)
		_win_retry(game, "newer", sentence)
		if result == "fail":
			slots.primary = "ok"
			_assert_true(game.save_game(true, slots.owned[2]), "custom save succeeds")
			_win_panel(game, UNSAVED)
			_status(game, "Wing saved locally.", 4.0)
			_win_retry(game, "fail", UNSAVED)
		if result != "ok":
			_win_retry(game, "ok", SAVED)
		_check_win_invariants(game, wins, snapshot)
		if result == "fail":
			_win_retry(game, "fail", SAVED)
			_check_win_invariants(game, wins, snapshot)
			_assert_true(game.load_game(), "load the last successful win")
			_reset_state(game)
			_win_panel(game, SAVED)
			snapshot = game.create_snapshot()
			game.finish_record = {"sentinel": true}
			_win_retry(game, "fail", SAVED)
			_check_win_invariants(game, wins, snapshot)
		game.new_game()
		_reset_state(game)
		_dispose(game)


func _day_feedback() -> void:
	var game := _pre_win()
	var slots := game.save_load as SlotDouble
	for row: Array in [["fail", "ok", PRIMARY], ["ok", "fail", CHECKPOINT], ["fail", "fail", PRIMARY],
			["ok", "ok", "Cycle checkpoint saved locally."], ["newer", "ok", NEWER], ["ok", "newer", NEWER],
			["fail", "newer", PRIMARY], ["newer", "fail", NEWER], ["newer", "newer", NEWER]]:
		slots.primary = row[0]
		slots.checkpoint = row[1]
		slots.writes.clear()
		game.status_message = "previous"
		game._on_day_started(2)
		_status(game, row[2])
		_assert_equal(slots.writes, [game.checkpoint_path, game.save_path], "only the original two writes")
		_assert_equal([game._primary_write, game._checkpoint_write], [WRITE_CODES[row[0]], WRITE_CODES[row[1]]], "separate outcomes")
		_assert_equal(game.save_refused_newer, row[0] == "newer", "shared flag belongs to last write")
	_assert_false(game.save_game(false, "user://unowned.json"), "unowned path refused")
	slots.checkpoint = "fail"
	_assert_false(game.save_game(false, game.checkpoint_path), "explicit checkpoint fails")
	_assert_equal([game._primary_write, game._checkpoint_write], [WRITE_CODES.newer, WRITE_CODES.fail], "only checkpoint changed")
	slots.checkpoint = "newer"
	_assert_false(game.save_game(false, game.checkpoint_path), "explicit checkpoint refused")
	_assert_true(game.save_refused_newer, "checkpoint updates shared flag")
	_assert_equal(game._checkpoint_write, WRITE_CODES.newer, "checkpoint changed from failure to refusal")
	_assert_true(game.save_game(false, slots.owned[2]), "unrelated private save succeeds")
	_assert_false(game.save_refused_newer, "custom write still updates shared flag")
	_assert_equal([game._primary_write, game._checkpoint_write], [WRITE_CODES.newer, WRITE_CODES.newer], "custom write leaves both slots alone")
	_dispose(game)


func _breach_priority() -> void:
	for recover: bool in [false, true]:
		var game := _pre_win()
		var slots := game.save_load as SlotDouble
		slots.primary = "fail"
		game.breach_system.advance(0.0, 60.0)
		game._on_day_started(2)
		_status(game, "PRESSURE WARNING: patch the hatch before it starts venting vault oxygen.", 20.0)
		game._process(21.0)
		_assert_equal(game.status_message_left, 0.0, "response still blocks after text expires")
		game.breach_system.advance(0.0, 80.0)
		game._on_day_started(3)
		_status(game, "BREACH OPEN: vault oxygen is venting until the hatch is patched.", 12.0)
		game.breach_system.patch_delivered = BreachSystem.PATCH_COST
		game.breach_system.apply_patch_work(100.0)
		game._process(1.0)
		game._on_day_started(4)
		var sealed := "FIRST BREACH CONTAINED: oxygen loss stopped; verify life support recovery."
		_status(game, sealed, 7.0)
		if recover:
			slots.primary = "ok"
			game._on_day_started(5)
			_status(game, sealed, 7.0)
		game._process(7.0)
		if recover:
			_assert_equal([game.status_message, game.status_message_left], [sealed, 0.0], "stale warning discarded")
			_assert_false(game.player_orders.tool_status.text.contains(PRIMARY), "no stale warning rendered")
		else:
			_status(game, PRIMARY)
		_dispose(game)


func _roll(game: VaultGame) -> void:
	var slots := game.save_load as SlotDouble
	slots.writes.clear()
	game._advance_keep_running(DayCycle.SECONDS_PER_DAY)
	_assert_equal(slots.writes, [game.checkpoint_path, game.save_path], "exact rollover writes")


func _silent_roll(game: VaultGame) -> void:
	game.status_message = "Other feedback"
	game.status_message_left = 1.25
	_roll(game)
	_status(game, "Other feedback", 1.25)


func _transitions() -> void:
	for first: String in ["ok", "fail", "checkpoint"]:
		var game := _won()
		game._process(10.0)
		var slots := game.save_load as SlotDouble
		slots.primary = "fail" if first == "fail" else "ok"
		slots.checkpoint = "fail" if first == "checkpoint" else "ok"
		slots.writes.clear()
		_assert_true(game.start_keep_running(), "save result never blocks Keep Running")
		game.user_paused = true
		_assert_equal(slots.writes, [game.checkpoint_path, game.save_path], "exact start writes")
		if first == "ok":
			_status(game, "Keep running: the seal win is recorded. The vault carries on.", 5.0)
		else:
			_status(game, PRIMARY if first == "fail" else CHECKPOINT)
		_silent_roll(game)
		if first == "ok":
			slots.primary = "fail"
			_roll(game)
			_status(game, PRIMARY)
			_silent_roll(game)
			slots.checkpoint = "fail"
			_silent_roll(game)
			slots.primary = "ok"
			_roll(game)
			_status(game, CHECKPOINT)
			_silent_roll(game)
			slots.primary = "fail"
			_roll(game)
			_status(game, PRIMARY)
			slots.primary = "ok"
			slots.checkpoint = "ok"
			_roll(game)
			_status(game, RECOVERED)
			_silent_roll(game)
			slots.primary = "fail"
			_roll(game)
			_status(game, PRIMARY)
			slots.primary = "newer"
			_roll(game)
			_status(game, "Progress not saved. A newer Vault Tycoon save was left untouched.")
			slots.primary = "ok"
			_roll(game)
			_status(game, RECOVERED)
			_silent_roll(game)
		_dispose(game)


func _manual_feedback() -> void:
	for pending: String in [PRIMARY, CHECKPOINT, RECOVERED]:
		for result: String in ["ok", "fail", "newer"]:
			var game := _running()
			var slots := game.save_load as SlotDouble
			game._complete_contract()
			slots.primary = "ok" if pending == CHECKPOINT else "fail"
			slots.checkpoint = "fail" if pending == CHECKPOINT else "ok"
			_roll(game)
			if pending == RECOVERED:
				slots.primary = "ok"
				_roll(game)
			_status(game, DONE, 10.0)
			_assert_equal(game._pending_save_warning, pending, "feedback queued behind DONE")
			slots.primary = result
			_assert_equal(game.save_game(), result == "ok", "manual SAVE result")
			_assert_equal(game._pending_save_warning, "", "manual %s supersedes %s" % [result, pending])
			_status(game, MANUAL_STATUS[result], 4.0)
			game._process(0.25)
			_status(game, MANUAL_STATUS[result], 3.75)
			game._process(3.5)
			_status(game, MANUAL_STATUS[result], 0.25)
			game._process(0.25)
			_assert_equal(game.status_message_left, 0.0, "no delayed warning on expiry")
			_dispose(game)


func _manual_retry() -> void:
	var game := _running()
	var slots := game.save_load as SlotDouble
	slots.primary = "fail"
	_roll(game)
	_status(game, PRIMARY)
	slots.primary = "ok"
	_assert_true(game.save_game(), "manual retry succeeds")
	game._process(4.0)
	_assert_equal([game.status_message, game.status_message_left], ["Wing saved locally.", 0.0], "manual retry never emits recovery")
	slots.primary = "fail"
	_roll(game)
	_status(game, PRIMARY)
	_dispose(game)


func _pending_refusal() -> void:
	var game := _running()
	var slots := game.save_load as SlotDouble
	game._complete_contract()
	slots.checkpoint = "fail"
	_roll(game)
	_assert_equal(game._pending_save_warning, CHECKPOINT, "checkpoint warning pending")
	slots.checkpoint = "newer"
	_roll(game)
	_status(game, DONE, 10.0)
	game._process(10.0)
	_status(game, "Wing saved. Day checkpoint needs a newer Vault Tycoon.")
	slots.checkpoint = "ok"
	_roll(game)
	_status(game, RECOVERED)
	_silent_roll(game)
	_dispose(game)


func _status_priority() -> void:
	var game := _annex_open()
	var slots := game.save_load as SlotDouble
	slots.primary = "fail"
	_roll(game)
	_status(game, MILESTONE, 6.0)
	game._process(5.5)
	_status(game, MILESTONE, 0.5)
	game._process(0.5)
	_status(game, PRIMARY)
	_dispose(game)

	for follow: String in ["expire", "recover", "reset", "load"]:
		game = _running()
		slots = game.save_load as SlotDouble
		game._complete_contract()
		game._process(2.5)
		slots.primary = "fail"
		_roll(game)
		_assert_true(game._showing_contract_done_status(), "live DONE retains ownership")
		_status(game, DONE, 7.5)
		_shape(game, ["keep_running", "away", "annex", "post_seal_reclamation", "contracts"])
		if follow == "reset" or follow == "load":
			if follow == "reset":
				game.new_game()
			else:
				_assert_true(game.load_game(), "load last good autosave")
			_reset_state(game)
		else:
			if follow == "recover":
				slots.primary = "ok"
				_roll(game)
				_status(game, DONE, 7.5)
			game._process(7.5)
			_status(game, RECOVERED if follow == "recover" else PRIMARY)
			game._process(3.5)
			_assert_equal(game.status_message_left, 0.0, "delivered only once")
		_dispose(game)


func _cook_milestone() -> void:
	var game := _annex_open()
	var slots := game.save_load as SlotDouble
	# Remove the Annex tray before the rollover so the Cook has a real gap to fill.
	for building: VaultBuilding in game.buildings:
		if building.kind == VaultBuilding.Kind.GROW_TRAY:
			_assert_true(game.deconstruct_building(building.building_id), "remove the Annex Grow Tray")
			break
	_stock(game, 60, 0)
	game.residents[0].needs.food = 0.0
	slots.primary = "fail"
	_roll(game)
	game._process(1.5)
	_status(game, MILESTONE, 4.5)
	_assert_equal(game._pending_save_warning, PRIMARY, "warning pending before Cook placement")

	var before := game.buildings.size()
	game._advance_cook_auto_food(1.0)
	var tray := game.buildings[-1]
	_assert_true(game.buildings.size() > before and tray.kind == VaultBuilding.Kind.GROW_TRAY
		and not tray.complete and tray.building_id in game.cook_auto_building_ids, "Cook queued a replacement Grow Tray")
	_status(game, MILESTONE, 4.5)
	_assert_equal(game._pending_save_warning, PRIMARY, "placement kept the pending warning")
	# Exercise the normal warning flush while the restored milestone still owns the status.
	game._process(4.25)
	_status(game, MILESTONE, 0.25)
	_assert_equal(game._pending_save_warning, PRIMARY, "warning waits for milestone expiry")
	game._process(0.25)
	_status(game, PRIMARY)
	_assert_equal(game._pending_save_warning, "", "warning consumed on display")
	_dispose(game)


func _death_feedback() -> void:
	for terminal: bool in [false, true]:
		var game := _running() if terminal else _annex_open()
		var slots := game.save_load as SlotDouble
		if terminal:
			game._complete_contract()
		slots.primary = "fail"
		_roll(game)
		_status(game, DONE if terminal else MILESTONE, 10.0 if terminal else 6.0)
		_assert_equal(game._pending_save_warning, PRIMARY, "warning pending before death")
		var resident := game.residents[0]
		if terminal:
			for other in game.residents:
				if other != resident:
					other.alive = false
		resident.kill()
		_assert_equal(game.outcome, "loss" if terminal else "death", "resident death outcome")
		_assert_equal(game._pending_save_warning, "", "live warning discarded")
		game._process(0.5)
		_status(game, "%s has died. Review the death recap." % resident.resident_name, 7.5)
		_assert_equal(game.player_orders.outcome_title.text, "WING LOST" if terminal else "RESIDENT LOST", "recap remains visible")
		_dispose(game)


func _rollback_feedback() -> void:
	var game := _away_vault("rollback")
	var slots := game.save_load as SlotDouble
	game._complete_contract()
	slots.primary = "fail"
	_roll(game)
	_assert_equal(game._pending_save_warning, PRIMARY, "live warning pending before replay")
	var report := game.run_away_catchup(51)
	_assert_true(report.rolled_back, "replay death was rolled back")
	game.player_orders._close_away_card(false)
	_status(game, PRIMARY)
	_dispose(game)


# Captured at 46c4904a with the fixed away clock. Sync and sliced produced identical reports and rows.
const BASE_AWAY_SYNC := {
	"report": {
		"away_seconds": 0, "credited_ticks": 51, "ran_ticks": 51, "capped": false,
		"day_from": 8, "day_to": 8, "meals_delta": -1, "salvage_delta": -1,
		"claims": [],
		"claimed_salvage": 0, "feasts": 0, "reclaimed_salvage": 0,
		"expansion_stage": 0, "expansion_meals": 1, "annex_salvage": 1, "deep_wing_salvage": 0,
		"annex_opened": false, "fabricated_parts": 0, "contract_salvage": 0, "fabricator_salvage": 0,
		"auto_fitted": 0, "recruits": [], "contracts": [], "charter_star": false, "fabricator_unlocked_away": false,
		"lowest_mood": 94, "lowest_name": "Ari", "all_steady": true,
		"stop": "", "stop_name": "", "stop_value": 0, "rolled_back": false,
		"overtime_seconds": 0, "overtime_salvage": 0,
	},
	"rows": [
		"WELCOME BACK", "You were away 0m",
		[true, "The crew held the vault steady."],
		[true, "To Annex · 1 meal · 1 salvage"],
		[false, ""], [false, ""], [false, ""], [false, ""], [false, ""],
		[false, ""], [false, ""], [false, ""],
	],
}
const BASE_AWAY := {
	"sync": BASE_AWAY_SYNC,
	"sliced": BASE_AWAY_SYNC,
	"danger": {
		"report": {
			"away_seconds": 0, "credited_ticks": 51, "ran_ticks": 0, "capped": false,
			"day_from": 8, "day_to": 8, "meals_delta": 0, "salvage_delta": 0,
			"claims": [],
			"claimed_salvage": 0, "feasts": 0, "reclaimed_salvage": 0,
			"expansion_stage": -1, "expansion_meals": 0, "annex_salvage": 0, "deep_wing_salvage": 0,
			"annex_opened": false, "fabricated_parts": 0, "contract_salvage": 0, "fabricator_salvage": 0,
			"auto_fitted": 0, "recruits": [], "contracts": [], "charter_star": false, "fabricator_unlocked_away": false,
			"lowest_mood": 100, "lowest_name": "Ari", "all_steady": true,
			"stop": "food", "stop_name": "Ari", "stop_value": 1, "rolled_back": false,
			"overtime_seconds": 0, "overtime_salvage": 0,
		},
		"rows": [
			"WELCOME BACK", "You were away 0m",
			[true, "Ari ran low on food (1) on Day 8."],
			[true, "Your crew needs you. Check Next."],
			[false, ""], [false, ""], [false, ""], [false, ""], [false, ""],
			[false, ""], [false, ""], [false, ""],
		],
	},
	"rollback": {
		"report": {
			"away_seconds": 0, "credited_ticks": 51, "ran_ticks": 1, "capped": false,
			"day_from": 8, "day_to": 8, "meals_delta": 0, "salvage_delta": 0,
			"claims": [],
			"claimed_salvage": 0, "feasts": 0, "reclaimed_salvage": 0,
			"expansion_stage": -1, "expansion_meals": 0, "annex_salvage": 0, "deep_wing_salvage": 0,
			"annex_opened": false, "fabricated_parts": 0, "contract_salvage": 0, "fabricator_salvage": 0,
			"auto_fitted": 0, "recruits": [], "contracts": [], "charter_star": false, "fabricator_unlocked_away": false,
			"lowest_mood": 100, "lowest_name": "Ari", "all_steady": true,
			"stop": "", "stop_name": "", "stop_value": 0, "rolled_back": true,
			"overtime_seconds": 0, "overtime_salvage": 0,
		},
		"rows": [
			"WELCOME BACK", "You were away 0m",
			[true, "The crew held the vault steady. Nothing changed."],
			[false, ""], [false, ""], [false, ""], [false, ""], [false, ""],
			[false, ""], [false, ""], [false, ""], [false, ""],
		],
	},
	"overtime": {
		"report": {
			"away_seconds": 28800, "credited_ticks": 4800, "ran_ticks": 4800, "capped": true,
			"day_from": 8, "day_to": 20, "meals_delta": -23, "salvage_delta": 274,
			"claims": [
				{"id": "comforts", "reward": 10, "title": "HOME COMFORTS"},
				{"id": "fed", "reward": 10, "title": "WELL FED"},
				{"id": "steady", "reward": 15, "title": "STEADY CREW"},
				{"id": "day20", "reward": 20, "title": "DAY 20"},
			],
			"claimed_salvage": 55, "feasts": 12, "reclaimed_salvage": 60,
			"expansion_stage": -1, "expansion_meals": 0, "annex_salvage": 0, "deep_wing_salvage": 0,
			"annex_opened": false, "fabricated_parts": 0, "contract_salvage": 0, "fabricator_salvage": 0,
			"auto_fitted": 0, "recruits": [], "contracts": [], "charter_star": false, "fabricator_unlocked_away": false,
			"lowest_mood": 74, "lowest_name": "Dax", "all_steady": true,
			"stop": "", "stop_name": "", "stop_value": 0, "rolled_back": false,
			"overtime_seconds": 18000, "overtime_salvage": 150,
		},
		"rows": [
			"WELCOME BACK", "You were away 8h 0m",
			[true, "Vault ran 12 days · Day 8 → Day 20"],
			[true, "+274 salvage"],
			[true, "-23 meals"],
			[true, "Reclaimers earned +60 salvage"],
			[true, "MILESTONES  HOME COMFORTS +10 · WELL FED +10 · +2 more"],
			[true, "The crew are doing well"],
			[true, "Overtime 5h 0m · Reclaimers +150 salvage"],
			[false, ""], [false, ""], [false, ""],
		],
	},
	"zero": {
		"report": {
			"away_seconds": 0, "credited_ticks": 0, "ran_ticks": 0, "capped": false,
			"day_from": 0, "day_to": 0, "meals_delta": 0, "salvage_delta": 0,
			"claims": [],
			"claimed_salvage": 0, "feasts": 0, "reclaimed_salvage": 0,
			"expansion_stage": -1, "expansion_meals": 0, "annex_salvage": 0, "deep_wing_salvage": 0,
			"annex_opened": false, "fabricated_parts": 0, "contract_salvage": 0, "fabricator_salvage": 0,
			"auto_fitted": 0, "recruits": [], "contracts": [], "charter_star": false, "fabricator_unlocked_away": false,
			"lowest_mood": 0, "lowest_name": "", "all_steady": false,
			"stop": "", "stop_name": "", "stop_value": 0, "rolled_back": false,
			"overtime_seconds": 0, "overtime_salvage": 0,
		},
		"rows": [],
	},
}


func _away_vault(scenario: String) -> VaultGame:
	var game := _running()
	if scenario == "overtime":
		for index in 4:
			_add(game, VaultBuilding.Kind.BED)
		for index in 3:
			_add(game, VaultBuilding.Kind.GENERATOR)
		for kind: int in [AR, VaultBuilding.Kind.RECREATION_CONSOLE, VaultBuilding.Kind.MEDICAL_BED, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN]:
			_add(game, kind)
		_regrid(game)
		game.annex_meals = VaultGame.ANNEX_MEALS - 1
		game.annex_salvage = VaultGame.ANNEX_SALVAGE - 1
		_stock(game, 100, 600)
		game.food_system.raw_food = 100
		game._advance_annex(6.0)
		game.reclaim_active = false
		_reclaimer(game)
		_calm(game)
		_regrid(game)
	elif scenario == "danger":
		game.residents[0].needs.food = 1.0
	elif scenario == "rollback":
		game.away_test_disable_guard = true
		game.residents[0].needs.food = 0.0
		game.residents[0].needs.health = 0.1
		game.food_system.meals = 0
		game.food_system.raw_food = 0
	return game


func _card(game: VaultGame) -> Array:
	var ui := game.player_orders
	_assert_true(ui.is_away_card_open(), "WELCOME BACK card is open")
	_status(game, "WELCOME BACK", 4.0)
	_assert_equal(ui.away_title.text, "WELCOME BACK", "unchanged title")
	_assert_equal(ui.away_lines.size(), 10, "unchanged row capacity")
	var rows := [ui.away_title.text, ui.away_subtitle.text]
	for line: Label in ui.away_lines:
		rows.append([line.visible, line.text])
	return rows


func _away_run(scenario: String, fail: bool) -> Dictionary:
	var game := _away_vault(scenario)
	var slots := game.save_load as SlotDouble
	slots.writes.clear()
	slots.primary = "fail" if fail else "ok"
	var before := game.create_snapshot()
	var report: Dictionary
	if scenario == "zero":
		var status := game.status_message
		report = game.run_away_catchup(0)
		_assert_equal(report, VaultAway.empty_report(), "zero credit returns empty report")
		_assert_false(game.player_orders.is_away_card_open(), "zero credit never opens a card")
		_assert_equal(slots.writes, [], "zero writes")
		_status(game, status, 5.0)
		var after := game.create_snapshot()
		_assert_variants_equal(before, after, "no simulation or reward")
		_dispose(game)
		return {"report": report, "rows": [], "snapshot": after}
	if scenario in ["sliced", "overtime"]:
		game.away_ticks_per_frame = 7 if scenario == "sliced" else 400
		var overtime := scenario == "overtime"
		_assert_true(game.start_away_catchup(4800 if overtime else 51, 28800 if overtime else 0), "sliced replay starts")
		var history := [game._primary_write, game._checkpoint_write, game.save_refused_newer]
		_assert_false(game.save_game(), "blocked manual save while away")
		_assert_equal([game._primary_write, game._checkpoint_write, game.save_refused_newer], history, "blocked save leaves history intact")
		while game.away_active():
			game._advance_away_slice()
		report = game._away_report.duplicate(true)
		if overtime:
			_assert_true(int(report.overtime_salvage) > 0, "full replay earned overtime")
		else:
			_assert_equal(report.ran_ticks, 51, "sliced replay ran to completion")
	else:
		report = game.run_away_catchup(51)
		match scenario:
			"sync":
				_assert_equal(report.ran_ticks, 51, "sync replay ran to completion")
			"danger":
				_assert_equal([report.stop, report.ran_ticks], ["food", 0], "danger stops before first tick")
			"rollback":
				_assert_true(report.rolled_back, "actual death triggers rollback")
				_assert_variants_equal(before, game.create_snapshot(), "rollback restores the entire vault")
	var rows := _card(game)
	var settled := game.create_snapshot()
	game.player_orders._close_away_card(scenario != "danger")
	if fail:
		_status(game, PRIMARY)
	else:
		_status(game, "WELCOME BACK", 4.0)
	_assert_equal(slots.writes, [game.checkpoint_path, game.save_path], "only the two settlement writes, no retry")
	_dispose(game)
	return {"report": report, "rows": rows, "snapshot": settled}


func _away_feedback(scenario: String) -> void:
	var control := _away_run(scenario, false)
	var failure := _away_run(scenario, true)
	var expected: Dictionary = BASE_AWAY[scenario]
	_assert_equal(control.report, expected.report, "control report matches 46c4904a")
	_assert_equal(control.rows, expected.rows, "control WELCOME BACK rows match 46c4904a")
	_assert_equal(failure.report, expected.report, "failed save report matches 46c4904a")
	_assert_equal(failure.rows, expected.rows, "failed save WELCOME BACK rows match 46c4904a")
	_assert_variants_equal(control, failure, "same report, WELCOME BACK rows and settled simulation")


func _away_transitions() -> void:
	var game := _running()
	var slots := game.save_load as SlotDouble
	slots.checkpoint = "fail"
	for expected: String in [CHECKPOINT, "", PRIMARY, RECOVERED, ""]:
		if expected == PRIMARY:
			slots.primary = "fail"
		elif expected == RECOVERED:
			slots.primary = "ok"
			slots.checkpoint = "ok"
		slots.writes.clear()
		game.run_away_catchup(1)
		_card(game)
		if expected == RECOVERED:
			game._complete_contract()
		game.player_orders._close_away_card(false)
		if expected == RECOVERED:
			_status(game, DONE, 10.0)
			game._process(10.0)
		if expected.is_empty():
			_status(game, "WELCOME BACK", 4.0)
		else:
			_status(game, expected)
		_assert_equal(slots.writes, [game.checkpoint_path, game.save_path], "no extra write on dismiss")
	_dispose(game)


func _warning_widths() -> void:
	var game := _running()
	var slots := game.save_load as SlotDouble
	var label := game.player_orders.tool_status
	await _layout()
	_assert_equal(root.size, Vector2i(1280, 720), "reference viewport")
	for tool: String in ["select", "generator"]:
		game.active_tool = tool
		for warning: String in [PRIMARY, CHECKPOINT, RECOVERED]:
			slots.primary = "fail" if warning == PRIMARY else "ok"
			slots.checkpoint = "fail" if warning == CHECKPOINT else "ok"
			_roll(game)
			_status(game, warning)
			await _layout()
			var font := label.get_theme_font("font")
			var width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
			print("  %.1f / %.1f px  %s" % [width, label.size.x, label.text])
			_assert_true(label.is_visible_in_tree() and width > 0.0 and width <= label.size.x, "full warning fits")
	_dispose(game)


func _renewed_primary_failure() -> void:
	var game := _running()
	var slots := game.save_load as SlotDouble
	slots.primary = "fail"
	_roll(game)
	_status(game, PRIMARY)
	slots.primary = "ok"
	slots.checkpoint = "newer"
	_roll(game)
	_status(game, "Wing saved. Day checkpoint needs a newer Vault Tycoon.")
	slots.primary = "fail"
	slots.checkpoint = "ok"
	_roll(game)
	_status(game, PRIMARY)
	slots.primary = "ok"
	_roll(game)
	_status(game, RECOVERED)
	_silent_roll(game)
	_dispose(game)
