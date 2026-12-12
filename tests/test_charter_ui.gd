extends "res://tests/prime_works_base.gd"

# Charter copy is asserted against literal schedules, then measured in the actual labels at 1280x720.
# c17/c18: no phantom marks, including both AWAY-card branches and unchanged charter-0 text.
# c20: RECORD / Best / CHARTER order and the worst opening briefing, with both steppers visible.

const ENTITLEMENTS := [
	[0, 0, 0, 0, 0, 1, 2, 2, 3, 4, 4, 5, 6, 6],
	[0, 0, 0, 0, 0, 2, 3, 3, 4, 5, 5, 6, 6, 6],
	[0, 0, 0, 0, 0, 3, 4, 4, 5, 6, 6, 6, 6, 6],
	[0, 0, 0, 0, 0, 4, 5, 5, 6, 6, 6, 6, 6, 6],
]
const ORIGINAL_FOOTER := "Marks at ranks 5, 6, 8, 9, 11, 12. QUICK TURN arrives by itself at ranks 7, 10, 13."
const SCREEN := Rect2(0, 0, 1280, 720)
var _sidecar_serial := 0


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_run_case("charter_mark_copy_matches_entitlement", _test_mark_copy)
	await _run_frame_case("charter_ui_fit", _test_ui_fit)
	_finish_suite("CHARTER UI")


func _remove_sidecar(path: String) -> void:
	for suffix: String in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))


func _isolated_records(game: VaultGame) -> void:
	_sidecar_serial += 1
	var path := "user://test_charter_ui_%d_%d.json" % [OS.get_process_id(), _sidecar_serial]
	var best := path.trim_suffix(".json") + "_best.json"
	_remove_sidecar(path)
	_remove_sidecar(best)
	game.records_path = path
	game.best_path = best
	game.tree_exiting.connect(func() -> void:
		_remove_sidecar(path)
		_remove_sidecar(best), CONNECT_ONE_SHOT)


func _seed_stars(game: VaultGame, stars: int) -> void:
	_remove_sidecar(game.records_path)
	for index in stars:
		_assert_true(game.wing_records().record(100 + index, true, 3, 9, 7, false, 13), "fixture: other wing %d earns its star" % index)


func _expected_suffix(rank: int, charter: int) -> String:
	if rank <= 4:
		return " · +1 Reclaimer slot"
	var gain: int = ENTITLEMENTS[charter][mini(rank, 13)] - ENTITLEMENTS[charter][mini(rank - 1, 13)]
	if gain > 0:
		return " · +%d Prime mark%s" % [gain, "" if gain == 1 else "s"]
	match rank:
		7:
			return " · QUICK TURN 5:00"
		10:
			return " · QUICK TURN 4:00"
		13:
			return " · QUICK TURN 3:00"
	return ""


func _expected_contract_line(numbers: Array, charter: int) -> String:
	var parts: Array[String] = []
	var marks := 0
	for number: int in numbers:
		parts.append(str(number))
		marks += int(ENTITLEMENTS[charter][mini(number, 13)]) - int(ENTITLEMENTS[charter][mini(number - 1, 13)])
	var rank: int = numbers[-1]
	var text := "Contracts done · %s · rank %d %s" % [", ".join(parts), rank, VaultGame.contract_title(rank)]
	if marks > 0:
		text += " · +%d Prime mark%s" % [marks, "" if marks == 1 else "s"]
	return text


func _contract_row(game: VaultGame, numbers: Array, days: int) -> Array:
	var report := VaultAway.empty_report()
	report.merge({"contracts": numbers, "day_from": 30, "day_to": 30 + days, "all_steady": true}, true)
	for row: Array in game.player_orders.away_summary(report):
		if str(row[0]).begins_with("Contracts done"):
			return row
	return []


func _test_mark_copy() -> void:
	var game := _prime(0)
	_assert_false(game.records_enabled(), "fixture: contract copy has no sidecar or CHARTER STAR suffix")
	for charter in 4:
		game.charter_marks = charter
		for rank in range(1, 16):
			game.contracts_done = rank - 1
			game.contract_active = false
			game.contract_elapsed = 0.0
			_finish_current(game)
			var expected := "CONTRACT %d DONE · rank %d %s · payday +10 mood%s" % [rank, rank, VaultGame.contract_title(rank), _expected_suffix(rank, charter)]
			_assert_equal(game.status_message, expected, "charter %d rank %d: exact real completion status" % [charter, rank])
			_assert_equal(VaultGame.contract_payoff_suffix(rank, charter), _expected_suffix(rank, charter), "charter %d rank %d: exact suffix" % [charter, rank])
		for numbers: Array in [[4], [5], [6], [7], [8], [9], [10], [11], [12], [13], [14], [4, 5, 6, 7, 8, 9, 10, 11, 12, 13], [5, 9, 11, 12], [9, 11, 12]]:
			var expected := _expected_contract_line(numbers, charter)
			_assert_equal(VaultAway.contracts_line(numbers, charter), expected, "charter %d %s: exact AWAY contracts line" % [charter, str(numbers)])
			for days in [0, 2]:
				_assert_equal(_contract_row(game, numbers, days), [expected, "reward"], "charter %d %s: actual %d-day AWAY card receives frozen charter" % [charter, str(numbers), days])
			if charter == 0:
				_assert_equal(VaultAway.contracts_line(numbers), expected, "default argument preserves the original charter-0 line")
	_assert_equal(VaultAway.contracts_line([5], 3), "Contracts done · 5 · rank 5 VAULT PRIME ★1 · +4 Prime marks", "rank 5 gets all four marks")
	_assert_equal(VaultAway.contracts_line([9, 11, 12], 3), "Contracts done · 9, 11, 12 · rank 12 VAULT PRIME ★8", "no marks at the ceiling")
	_dispose(game)
	# Charter 0 preserves the complete RECORD and independent Best lines byte-for-byte.
	game = _spawn_game()
	_isolated_records(game)
	_assert_true(game.wing_records().record(0x0777, true, 3, 9, 7, true), "fixture: rankless record")
	game.new_game(true, 0x0777)
	_assert_equal(game.player_orders.briefing_record_text(), "RECORD 07-0777 · BEST ★★★ · FURTHEST DAY 9 · ANNEX", "charter 0: original record text")
	game.wing_best().submit(0x0777, 7, {"won": false, "day": 9, "elapsed": 973.5, "survivors": ["Ada", "Bo", "Cy", "Dee"]})
	_assert_equal(game.player_orders.briefing_record_text(), "RECORD 07-0777 · BEST ★★★ · FURTHEST DAY 9 · ANNEX\nBest: DAY 9 · 08:06 · 4 survived", "charter 0: original RECORD then Best")
	_assert_equal(game.player_orders.prime_works_footer_text(), ORIGINAL_FOOTER, "no stars and no charter: original footer")
	_dispose(game)


func _text_width(label: Label, text: String) -> float:
	return label.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x


func _label_fits(label: Label, panel: Control, max_lines: int, context: String) -> void:
	_assert_true(label.is_visible_in_tree(), context + ": actual label is visible")
	_assert_true(panel.get_global_rect().grow(0.5).encloses(label.get_global_rect()), context + ": label stays inside its panel")
	_assert_true(label.get_line_count() > 0 and label.get_line_count() <= max_lines, context + ": actual wrapped line count %d <= %d" % [label.get_line_count(), max_lines])
	_assert_true(label.get_minimum_size().y <= label.size.y + 0.5, context + ": complete wrapped height fits")
	_assert_equal(label.get_visible_line_count(), label.get_line_count(), context + ": no hidden or clipped lines")
	if label.autowrap_mode == TextServer.AUTOWRAP_OFF:
		for line: String in label.text.split("\n"):
			_assert_true(_text_width(label, line) <= label.size.x + 0.5, context + ": unwrapped text fits its actual width")


func _expected_title(done: int, marks: int, charter: int) -> String:
	if done >= 13 and marks == 0:
		return "PRIME WORKS COMPLETE"
	if marks > 0:
		var title := "PRIME WORKS · %d mark%s" % [marks, "" if marks == 1 else "s"]
		return title + (" · +%d charter" % charter if charter > 0 else "")
	for rank in [5, 6, 8, 9, 11, 12]:
		if rank > done:
			return "PRIME WORKS · next mark at rank %d" % rank
	return "PRIME WORKS · complete at rank 13"


func _test_ui_fit() -> void:
	var game := _prime(4)
	_isolated_records(game)
	game.wing_seed = 4242
	var orders := game.player_orders
	orders.show_prime_works(true)
	# Rank-gated HUD rows build lazily on their first visit; warm every rank at charter 0 so the
	# count below compares charter states against the same charter-0 screens.
	for warm_done in [4, 5, 6, 8, 9, 12, 13, 999]:
		game.contracts_done = warm_done
		orders.refresh()
		await _layout()
	var existing_labels := orders.find_children("*", "Label", true, false).size()
	for stars in 4:
		_seed_stars(game, stars)
		for charter in 4:
			game.charter_marks = charter
			for state: Array in [[4, false], [5, false], [5, true], [5, true, 1], [6, false], [8, false], [8, true], [8, true, 1], [9, true], [12, true], [13, false], [13, true], [13, true, 1], [999, true]]:
				var done := int(state[0])
				var spent := bool(state[1])
				var entitled := int(ENTITLEMENTS[charter][mini(done, 13)])
				var remaining := int(state[2]) if state.size() > 2 else 0
				var purchased := entitled - remaining if spent else 0
				game.contracts_done = done
				game.prime_expansion = mini(3, purchased)
				game.prime_broker = maxi(0, purchased - 3)
				orders.refresh()
				await _layout()
				var context := "%d stars / charter %d / rank %d / %d spent" % [stars, charter, done, purchased]
				_assert_equal(orders.prime_works_title.text, _expected_title(done, entitled - purchased, charter), context + ": exact title")
				var footer := "CHARTER %d/3 · Take a wing to rank 13 to add a star." % stars if stars < 3 else "CHARTER 3/3 · every Keep Running starts with +3 marks."
				if charter > 0:
					footer = "This run: +%d marks. " % charter + footer
				elif stars == 0:
					footer = ORIGINAL_FOOTER
				_assert_equal(orders.prime_works_footer.text, footer, context + ": exact footer")
				_assert_equal(orders.prime_works_title.get_theme_font_size("font_size"), 24, context + ": title stays 24 px")
				_assert_equal(orders.prime_works_title.autowrap_mode, TextServer.AUTOWRAP_OFF, context + ": title stays unwrapped")
				_label_fits(orders.prime_works_title, orders.prime_works_panel, 1, context + " title")
				_label_fits(orders.prime_works_footer, orders.prime_works_panel, 2, context + " footer")
				_assert_true(SCREEN.encloses(orders.prime_works_panel.get_global_rect()), context + ": Works panel remains on screen")
	_assert_equal(orders.find_children("*", "Label", true, false).size(), existing_labels, "all charter states reuse the existing labels")
	_assert_equal(orders.away_lines.size(), 10, "no extra AWAY row")
	_dispose(game)
	await _briefing_fit()
	await _keep_running_status_fit()


func _briefing_fit() -> void:
	var game := _spawn_game()
	_isolated_records(game)
	game.new_game(true, 0x0777)
	await _layout()
	var original_rect := game.player_orders.briefing_panel.get_global_rect()
	var survivors: Array[String] = ["Ada", "Bo", "Cy", "Dee", "Eko", "Fen", "Gil", "Hal", "Ivy", "Joy"]
	game.wing_best().submit(0xFFFF, 3, {"won": false, "day": 999, "elapsed": 39973.5, "survivors": survivors})
	for stars in range(1, 4):
		_seed_stars(game, stars - 1)
		_assert_true(game.wing_records().record(0xFFFF, true, 3, 999, 3, true, 999), "fixture: DAY 999 / RANK 999 / ANNEX")
		game.equipped_perk = VaultGame.PERK_VOLUNTEER
		game.new_game(true, 0xFFFF, 3)
		var orders := game.player_orders
		for opening in [PlayerOrders.Opening.LAUNCH, PlayerOrders.Opening.NEW_WING]:
			orders._opening_context = opening
			orders.show_briefing(true, true)
			await _layout()
			var expected := "RECORD 03-FFFF · BEST ★★★ · FURTHEST DAY 999 · ANNEX · RANK 999\nBest: DAY 999 · 08:06 · 10 survived\nCHARTER %s%s · +%d early Prime marks in Keep Running" % ["★".repeat(stars), "☆".repeat(3 - stars), stars]
			_assert_equal(orders.briefing_record_label.text, expected, "opening %d / %d stars: CHARTER is the last line, after Best" % [opening, stars])
			_assert_equal(orders.briefing_record_label.text.get_slice("\n", 1), "Best: DAY 999 · 08:06 · 10 survived", "Best retains its second logical line")
			_assert_true(orders.briefing_sublevel_row.is_visible_in_tree() and orders.briefing_perk_row.is_visible_in_tree(), "worst case includes both steppers")
			_label_fits(orders.briefing_record_label, orders.briefing_panel, 5, "worst-case briefing record")
			_assert_true(orders.briefing_record_label.get_line_count() >= 3, "all three logical lines are laid out")
			_assert_true(SCREEN.encloses(orders.briefing_panel.get_global_rect()), "DAY 999 / RANK 999 / ANNEX / Best / charter briefing stays on screen")
			for control: Control in [orders.briefing_sublevel_row, orders.briefing_perk_row, orders.briefing_begin_button, orders.briefing_checklist_scroll]:
				_assert_true(orders.briefing_panel.get_global_rect().encloses(control.get_global_rect()), "both steppers, checklist and BEGIN SHIFT remain inside the panel")
	# The launch can also offer CONTINUE above this same worst-case new-wing briefing.
	_assert_true(game.save_game(false), "fixture: a private save is available to CONTINUE")
	var orders := game.player_orders
	orders._launch_offer = true
	orders._opening_context = PlayerOrders.Opening.LAUNCH
	orders._briefing_expanded = true
	orders.show_briefing(true, true)
	await _layout()
	_assert_true(orders.is_continue_offered() and not orders.is_briefing_collapsed(), "fixture: returning launch is expanded")
	_assert_true(orders.briefing_sublevel_row.is_visible_in_tree() and orders.briefing_perk_row.is_visible_in_tree(), "expanded returning launch retains both steppers")
	_label_fits(orders.briefing_record_label, orders.briefing_panel, 5, "expanded returning worst-case record")
	_assert_true(SCREEN.encloses(orders.briefing_panel.get_global_rect()), "expanded returning briefing with three stars stays on screen")
	_assert_true(orders.briefing_panel.get_global_rect().encloses(orders.briefing_continue_button.get_global_rect()), "CONTINUE remains inside the expanded panel")
	var fitted_rect := orders.briefing_panel.get_global_rect()
	var fitted_checklist := orders.briefing_checklist_scroll.custom_minimum_size.y
	for repeat in 3:
		orders._queue_fit_charter_briefing()
		await _layout()
		_assert_equal(orders.briefing_panel.get_global_rect(), fitted_rect, "repeated charter fitting is idempotent")
		_assert_equal(orders.briefing_checklist_scroll.custom_minimum_size.y, fitted_checklist, "repeated charter fitting never oscillates the checklist")
	orders.toggle_briefing_expanded()
	await _layout()
	_assert_true(orders.is_briefing_collapsed(), "returning briefing can collapse after fitting")
	_assert_true(orders.briefing_panel.size.y <= 240.0, "collapse shrinks the previously expanded panel")
	orders.toggle_briefing_expanded()
	await _layout()
	_assert_equal(orders.briefing_panel.get_global_rect(), fitted_rect, "expanding again restores the same fitted bounds")
	# Remove only this game's isolated files, then return to the same no-history opening.
	_remove_sidecar(game.save_path)
	_remove_sidecar(game.records_path)
	_remove_sidecar(game.best_path)
	game.equipped_perk = ""
	game.new_game(true, 0x0777)
	await _layout()
	_assert_equal(orders.briefing_panel.get_global_rect(), original_rect, "cleared charter history restores the original briefing bounds")
	_assert_equal(orders.briefing_checklist_scroll.custom_minimum_size.y, 180.0, "cleared charter history restores the original checklist minimum")
	_assert_equal(orders.briefing_record_label.autowrap_mode, TextServer.AUTOWRAP_OFF, "cleared charter history restores the original unwrapped label")
	_assert_equal(orders.briefing_panel.grow_vertical, Control.GROW_DIRECTION_END, "cleared charter history restores the original growth direction")
	_dispose(game)


func _keep_running_status_fit() -> void:
	for charter in [0, 1, 2, 3]:
		var game := _won()
		_isolated_records(game)
		game.wing_seed = 4242
		_seed_stars(game, charter)
		_assert_true(game.start_keep_running(), "fixture: start KEEP RUNNING with charter %d" % charter)
		game.user_paused = true
		var expected := "Keep running: the seal win is recorded. The vault carries on." if charter == 0 else "Keep running: charter +%d Prime marks at rank 5." % charter
		_assert_equal(game.status_message, expected, "charter %d: exact KEEP RUNNING status" % charter)
		game.player_orders.refresh()
		await _layout()
		var label: Label = game.player_orders.tool_status
		_assert_equal(label.text, "SELECT // " + expected, "the actual bottom label displays KEEP RUNNING")
		_assert_equal(label.get_line_count(), 1, "KEEP RUNNING status is one real line")
		_assert_true(_text_width(label, label.text) <= label.size.x + 0.5, "KEEP RUNNING status fits the actual label width")
		_assert_true(SCREEN.encloses(label.get_global_rect()), "KEEP RUNNING label stays on screen")
		_dispose(game)
