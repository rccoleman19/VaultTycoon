extends "res://tests/test_runner.gd"

const VaultAway := preload("res://scripts/vault_away.gd")


func _run() -> void:
	_run_case("away constants retain the fixed design values", _test_away_constants)
	_run_case("the whole credit table uses both exact integer tiers", _test_credit_table)
	_run_case("credit is monotone and capped over 0 through 20000 seconds", _test_credit_monotone)
	_run_case("only a live kept-running vault is eligible", _test_eligibility)
	_run_case("danger thresholds are strict for every living need", _test_danger_boundaries)
	_run_case("danger details follow crew order then food mood health then oxygen", _test_danger_order)
	_run_case("dead residents and empty crew do not create resident danger", _test_danger_ignored_crew)
	_run_case("away state accepts native and JSON integral numeric forms", _test_valid_away_states)
	_run_case("away state rejects every malformed number and dictionary shape", _test_invalid_away_states)
	_run_case("away duration floors minutes and hours at each boundary", _test_away_format)
	_run_case("empty reports have exactly the agreed keys and independent defaults", _test_empty_away_report)
	_run_case("plain summaries show days crossed signed supplies and crew", _test_plain_away_summary)
	_run_case("claim summaries show up to three titles and count every omitted claim", _test_claim_away_summary)
	_run_case("stop summaries identify each guard and immediate trouble", _test_stop_away_summary)
	_run_case("rollback and cap summaries retain the specified copy in order", _test_rollback_cap_summary)
	_run_case("unusually long report details still fit without losing text", _test_long_away_summary)
	print("")
	if _failure_count == 0:
		print("VAULT AWAY TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("VAULT AWAY TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _test_away_constants() -> void:
	_assert_equal(VaultAway.MIN_AWAY_SECONDS, 300, "minimum away seconds")
	_assert_equal(VaultAway.TIER1_SECONDS, 3600, "first tier ends at one hour")
	_assert_equal(VaultAway.TIER2_END, 10800, "second tier ends at three hours")
	_assert_equal(VaultAway.CAP_TICKS, 4800, "twelve-day credit cap")
	_assert_equal(VaultAway.SAVE_VERSION, 1, "away save version")
	_assert_equal(VaultAway.MAX_UNIX, 253402300799, "last valid saved second")
	_assert_equal(VaultAway.DANGER_FOOD, 15.0, "food guard threshold")
	_assert_equal(VaultAway.DANGER_MOOD, 20.0, "mood guard threshold")
	_assert_equal(VaultAway.DANGER_HEALTH, 60.0, "health guard threshold")


func _test_credit_table() -> void:
	var table: Array[Array] = [
		[0, 0], [1, 0], [299, 0], [300, 333], [360, 400], [600, 666],
		[1800, 2000], [3600, 4000], [3601, 4000], [3609, 4001],
		[7200, 4400], [10800, 4800], [10801, 4800], [1000000000, 4800],
		[-1, 0], [-300, 0], [-1000000000, 0], [9223372036854775807, 4800],
	]
	for row: Array in table:
		_assert_equal(VaultAway.ticks_for(int(row[0])), int(row[1]), "%d seconds credits exactly %d ticks" % [int(row[0]), int(row[1])])


func _test_credit_monotone() -> void:
	var previous := 0
	for seconds in range(20001):
		var ticks := VaultAway.ticks_for(seconds)
		_assert_true(ticks >= previous, "credit never decreases at second %d" % seconds)
		_assert_true(ticks >= 0 and ticks <= 4800, "credit stays in 0..4800 at second %d" % seconds)
		previous = ticks
	_assert_equal(previous, 4800, "excess away seconds never bank additional ticks")


func _test_eligibility() -> void:
	var table: Array[Array] = [
		[false, false, "", false], [false, true, "", false],
		[true, false, "", true], [true, true, "", false],
		[false, false, "win", false], [false, true, "win", false],
		[true, false, "win", false], [true, true, "win", false],
		[false, false, "loss", false], [false, true, "loss", false],
		[true, false, "loss", false], [true, true, "loss", false],
	]
	for row: Array in table:
		_assert_equal(VaultAway.is_eligible(bool(row[0]), bool(row[1]), str(row[2])), bool(row[3]), "eligibility for %s" % str(row))
	_assert_false(VaultAway.is_eligible(true, false, "other"), "any nonempty outcome prevents credit")


func _away_resident(name := "Ari", food := 100.0, mood := 100.0, health := 100.0, alive := true) -> Dictionary:
	return {"name": name, "alive": alive, "food": food, "mood": mood, "health": health}


func _test_danger_boundaries() -> void:
	var boundaries: Dictionary = {"food": [14.0, 15.0], "mood": [19.0, 20.0], "health": [59.0, 60.0]}
	for kind: String in boundaries:
		var values: Array = boundaries[kind]
		var resident := _away_resident()
		resident[kind] = values[0]
		_assert_equal(VaultAway.danger([resident], false), kind, "%s below threshold stops replay" % kind)
		_assert_equal(VaultAway.danger_detail([resident], false), {"stop": kind, "stop_name": "Ari", "stop_value": int(values[0])}, "%s report names the resident and value" % kind)
		resident[kind] = values[1]
		_assert_equal(VaultAway.danger([resident], false), "", "%s exactly at threshold is safe" % kind)
		resident[kind] = float(values[1]) - 0.001
		_assert_equal(VaultAway.danger([resident], false), kind, "%s just below threshold is unsafe" % kind)
		_assert_equal(int(VaultAway.danger_detail([resident], false).stop_value), int(values[0]), "%s report floors a fractional need" % kind)
	_assert_equal(VaultAway.danger([_away_resident("Ari", 15.0, 20.0, 60.0)], false), "", "all exact boundaries are safe together")
	_assert_equal(VaultAway.danger([_away_resident()], true), "oxygen", "low oxygen stops a healthy crew")
	_assert_equal(VaultAway.danger_detail([_away_resident()], true), {"stop": "oxygen", "stop_name": "", "stop_value": 0}, "oxygen has no resident or numeric need")


func _test_danger_order() -> void:
	var crew: Array[Dictionary] = [_away_resident("Ari", 14.0, 19.0, 59.0), _away_resident("Bo", 1.0, 1.0, 1.0)]
	var before: Array[Dictionary] = crew.duplicate(true)
	_assert_equal(VaultAway.danger_detail(crew, true), {"stop": "food", "stop_name": "Ari", "stop_value": 14}, "food wins within the first resident even with low oxygen")
	_assert_equal(VaultAway.danger(crew, true), "food", "reason agrees with detailed guard")
	_assert_variants_equal(before, crew, "checking danger never changes the supplied crew")
	crew[0]["food"] = 15.0
	_assert_equal(VaultAway.danger_detail(crew, true), {"stop": "mood", "stop_name": "Ari", "stop_value": 19}, "first resident mood precedes another resident food")
	crew[0]["mood"] = 20.0
	_assert_equal(VaultAway.danger_detail(crew, true), {"stop": "health", "stop_name": "Ari", "stop_value": 59}, "first resident health precedes another resident food")
	crew[0]["health"] = 60.0
	_assert_equal(VaultAway.danger_detail(crew, true), {"stop": "food", "stop_name": "Bo", "stop_value": 1}, "the next resident is checked before oxygen")
	crew.reverse()
	_assert_equal(str(VaultAway.danger_detail(crew, false).stop_name), "Bo", "the caller's crew order determines the first trouble")


func _test_danger_ignored_crew() -> void:
	var crew: Array[Dictionary] = [_away_resident("Ari", 0.0, 0.0, 0.0, false), _away_resident("Bo")]
	_assert_equal(VaultAway.danger(crew, false), "", "a dead resident's needs are ignored")
	crew[1]["mood"] = 19.0
	_assert_equal(VaultAway.danger_detail(crew, false), {"stop": "mood", "stop_name": "Bo", "stop_value": 19}, "the living resident after a dead resident is checked")
	crew[1]["alive"] = false
	_assert_equal(VaultAway.danger(crew, false), "", "all-dead crew have no living need to guard")
	_assert_equal(VaultAway.danger(crew, true), "oxygen", "dead crew do not suppress oxygen danger")
	_assert_equal(VaultAway.danger([], false), "", "empty crew without low oxygen is safe")
	_assert_equal(VaultAway.danger([], true), "oxygen", "empty crew still reports low oxygen")
	_assert_equal(VaultAway.danger_detail([], false), {"stop": "", "stop_name": "", "stop_value": 0}, "safe detail contains exactly the empty report fields")


func _test_valid_away_states() -> void:
	var versions: Array = [1, 1.0]
	var stamps: Array = [0, 0.0, 1, 1.0, 1234567890, 1234567890.0, 253402300799, 253402300799.0]
	for version: Variant in versions:
		for stamp: Variant in stamps:
			var state := {"version": version, "saved_at": stamp}
			var before: Dictionary = state.duplicate(true)
			_assert_true(VaultAway.is_valid_state(state), "integral version and saved second %s are accepted" % str(stamp))
			_assert_variants_equal(before, state, "validating a state does not normalize its numeric types")
	for text: String in ['{"version":1,"saved_at":0}', '{"version":1.0,"saved_at":253402300799.0}']:
		var parsed: Variant = JSON.parse_string(text)
		_assert_equal(typeof(parsed["version"]), TYPE_FLOAT, "JSON version is tested as a float")
		_assert_equal(typeof(parsed["saved_at"]), TYPE_FLOAT, "JSON timestamp is tested as a float")
		_assert_true(VaultAway.is_valid_state(parsed), "JSON whole numbers are accepted at both timestamp bounds")


func _test_invalid_away_states() -> void:
	var bad_versions: Array = [0, 0.0, 2, 2.0, -1, "1", 1.5, true, false, null, NAN, INF, -INF, [], {}]
	for value: Variant in bad_versions:
		_assert_false(VaultAway.is_valid_state({"version": value, "saved_at": 0}), "invalid version %s is rejected" % str(value))
	var bad_stamps: Array = [-1, -1.0, 253402300800, 253402300800.0, 1.5, 253402300798.5, "x", "0", null, true, false, NAN, INF, -INF, [], {}]
	for value: Variant in bad_stamps:
		_assert_false(VaultAway.is_valid_state({"version": 1, "saved_at": value}), "invalid saved second %s is rejected" % str(value))
	var bad_shapes: Array = [null, true, false, 1, 1.0, "{}", [], PackedStringArray([]), {}, {"version": 1}, {"saved_at": 0}]
	for value: Variant in bad_shapes:
		_assert_false(VaultAway.is_valid_state(value), "invalid away shape %s is rejected" % str(value))
	for key: Variant in ["extra", "keep_running", 1]:
		var state := {"version": 1, "saved_at": 0}
		state[key] = true
		var before: Dictionary = state.duplicate(true)
		_assert_false(VaultAway.is_valid_state(state), "extra key %s is rejected" % str(key))
		_assert_variants_equal(before, state, "rejecting an extra key does not repair the state")
	_assert_false(VaultAway.is_valid_state({"version": 1, "stamp": 0}), "two keys must be the exact agreed keys")


func _test_away_format() -> void:
	var table: Array[Array] = [
		[-60, "0m"], [-1, "0m"], [0, "0m"], [1, "0m"], [59, "0m"],
		[60, "1m"], [119, "1m"], [120, "2m"], [420, "7m"], [3599, "59m"],
		[3600, "1h 0m"], [3659, "1h 0m"], [3660, "1h 1m"], [8040, "2h 14m"],
		[86399, "23h 59m"], [86400, "1d 0h"], [89999, "1d 0h"],
		[90000, "1d 1h"], [97200, "1d 3h"], [172799, "1d 23h"], [172800, "2d 0h"],
	]
	for row: Array in table:
		_assert_equal(VaultAway.format_away(int(row[0])), str(row[1]), "duration %d seconds floors to %s" % [int(row[0]), str(row[1])])


func _test_empty_away_report() -> void:
	var expected := {
		"away_seconds": 0, "credited_ticks": 0, "ran_ticks": 0, "capped": false,
		"day_from": 0, "day_to": 0, "meals_delta": 0, "salvage_delta": 0,
		"claims": [], "claimed_salvage": 0, "feasts": 0, "reclaimed_salvage": 0, "fabricated_parts": 0, "contract_salvage": 0, "fabricator_salvage": 0, "auto_fitted": 0, "recruits": [], "contracts": [],
		"charter_star": false, "fabricator_unlocked_away": false,
		"lowest_mood": 0, "lowest_name": "", "all_steady": false,
		"stop": "", "stop_name": "", "stop_value": 0, "rolled_back": false,
		"overtime_seconds": 0, "overtime_salvage": 0,
		"expansion_stage": -1, "expansion_meals": 0, "annex_salvage": 0, "deep_wing_salvage": 0, "annex_opened": false,
	}
	var report := VaultAway.empty_report()
	_assert_variants_equal(expected, report, "the report has exactly the specified keys and zero or empty defaults")
	for key: String in expected:
		_assert_equal(typeof(report[key]), typeof(expected[key]), "%s has the agreed plain value type" % key)
	report["claims"].append({"id": "day20", "title": "DAY 20", "reward": 20})
	report["day_from"] = 20
	_assert_variants_equal(expected, VaultAway.empty_report(), "new reports never share a previous report's changes or claims")


func _away_report() -> Dictionary:
	var report := VaultAway.empty_report()
	report["away_seconds"] = 3600
	report["credited_ticks"] = 4000
	report["ran_ticks"] = 4000
	report["day_from"] = 20
	report["day_to"] = 30
	report["meals_delta"] = 12
	report["salvage_delta"] = 35
	report["lowest_mood"] = 61
	report["lowest_name"] = "Bo"
	return report


func _assert_away_lines(report: Dictionary, expected: Array[String], message: String) -> Array[String]:
	var before: Dictionary = report.duplicate(true)
	var lines := VaultAway.summary_lines(report)
	_assert_equal(lines, expected, message)
	_assert_variants_equal(before, report, "formatting a summary does not modify its report")
	_assert_short_away_lines(lines)
	return lines


func _assert_short_away_lines(lines: Array[String]) -> void:
	for line: String in lines:
		_assert_true(not line.is_empty(), "summary lines are not blank")
		_assert_true(line.length() <= 46, "summary line fits 46 characters: %s" % line)


func _test_plain_away_summary() -> void:
	var report := _away_report()
	_assert_away_lines(report, ["The vault ran 10 days · Day 20 -> Day 30", "Meals +12 · Salvage +35", "lowest mood: Bo 61"], "plain summary keeps the agreed line order")
	report["day_to"] = 21
	report["meals_delta"] = 0
	report["salvage_delta"] = -2
	report["all_steady"] = true
	_assert_away_lines(report, ["The vault ran 1 day · Day 20 -> Day 21", "Meals +0 · Salvage -2", "everyone steady"], "one crossed day is singular and zero supplies remain signed")
	report["day_to"] = 20
	report["meals_delta"] = -5
	report["claimed_salvage"] = 40
	_assert_away_lines(report, ["The vault ran 0 days · Day 20 -> Day 20", "Meals -5 · Salvage -2", "everyone steady"], "same-day replay and negative supplies are shown without a claim line")


func _test_claim_away_summary() -> void:
	var report := _away_report()
	report["claims"] = [
		{"id": "day20", "title": "DAY 20", "reward": 20},
		{"id": "day30", "title": "DAY 30", "reward": 30},
		{"id": "day45", "title": "DAY 45", "reward": 40},
		{"id": "anniversary", "title": "ANNIVERSARY", "reward": 25},
	]
	report["claimed_salvage"] = 115
	report["salvage_delta"] = 125
	var lines := _assert_away_lines(report, ["The vault ran 10 days · Day 20 -> Day 30", "Meals +12 · Salvage +125", "DAY 20 +20 · DAY 30 +30 · DAY 45 +40 · +1 more", "of which milestones +115 salvage", "lowest mood: Bo 61"], "the first three fitting titles precede the omitted count and milestone subtotal")
	_assert_equal(lines[2].length(), 46, "three titles and an omitted count can fill the line exactly")
	var claims: Array = report["claims"]
	for count in range(1, 4):
		report["claims"] = claims.slice(0, count)
		lines = VaultAway.summary_lines(report)
		var expected: Array[String] = ["DAY 20 +20", "DAY 20 +20 · DAY 30 +30", "DAY 20 +20 · DAY 30 +30 · DAY 45 +40"]
		_assert_equal(lines[2], expected[count - 1], "%d fully displayed claims need no omitted count" % count)
		_assert_short_away_lines(lines)
	report["claims"] = [
		{"id": "comforts", "title": "HOME COMFORTS", "reward": 10},
		{"id": "fed", "title": "WELL FED", "reward": 10},
		{"id": "steady", "title": "STEADY CREW", "reward": 15},
		{"id": "day20", "title": "DAY 20", "reward": 20},
	]
	report["claimed_salvage"] = 55
	_assert_away_lines(report, ["The vault ran 10 days · Day 20 -> Day 30", "Meals +12 · Salvage +125", "HOME COMFORTS +10 · WELL FED +10 · +2 more", "of which milestones +55 salvage", "lowest mood: Bo 61"], "long titles reduce the displayed count without abbreviating titles or losing omitted claims")


func _test_stop_away_summary() -> void:
	var stops: Dictionary = {"food": 14, "mood": 19, "health": 59, "oxygen": 0}
	for kind: String in stops:
		var report := _away_report()
		report["day_to"] = 28
		report["stop"] = kind
		report["stop_name"] = "Bo" if kind != "oxygen" else ""
		report["stop_value"] = stops[kind]
		var detail := "oxygen low" if kind == "oxygen" else "Bo %s %d" % [kind, int(stops[kind])]
		_assert_away_lines(report, ["The vault ran 8 days · Day 20 -> Day 28", "Meals +12 · Salvage +35", "lowest mood: Bo 61", "CREW CALLED YOU BACK at Day 28 · %s" % detail], "%s stop names its actual guard" % kind)
		report["ran_ticks"] = 0
		report["day_to"] = 20
		_assert_away_lines(report, ["The vault ran 0 days · Day 20 -> Day 20", "Meals +12 · Salvage +35", "lowest mood: Bo 61", "The crew need you right now"], "%s at tick zero uses the immediate-trouble wording" % kind)


func _test_rollback_cap_summary() -> void:
	var report := _away_report()
	report["rolled_back"] = true
	_assert_away_lines(report, ["The vault ran 10 days · Day 20 -> Day 30", "Meals +12 · Salvage +35", "lowest mood: Bo 61", "The crew held the vault steady.", "Nothing changed."], "rollback retains both specified sentences on short lines")
	report["rolled_back"] = false
	report["capped"] = true
	_assert_away_lines(report, ["The vault ran 10 days · Day 20 -> Day 30", "Meals +12 · Salvage +35", "lowest mood: Bo 61", "The vault catches up for at most 3 h"], "a capped summary ends with its cap hint")
	report["rolled_back"] = true
	report["stop"] = "mood"
	report["stop_name"] = "Bo"
	report["stop_value"] = 19
	report["claims"] = [{"id": "day20", "title": "DAY 20", "reward": 20}]
	report["claimed_salvage"] = 20
	_assert_away_lines(report, ["The vault ran 10 days · Day 20 -> Day 30", "Meals +12 · Salvage +35", "DAY 20 +20", "of which milestones +20 salvage", "lowest mood: Bo 61", "CREW CALLED YOU BACK at Day 30 · Bo mood 19", "The crew held the vault steady.", "Nothing changed.", "The vault catches up for at most 3 h"], "claims crew stop rollback and cap keep the specified ordering together")


func _test_long_away_summary() -> void:
	var report := _away_report()
	report["day_from"] = 1234567890
	report["day_to"] = 1234567900
	report["lowest_name"] = "A resident with a particularly long name"
	report["stop"] = "health"
	report["stop_name"] = report["lowest_name"]
	report["stop_value"] = 59
	report["claims"] = [{"id": "long", "title": "A".repeat(80), "reward": 25}]
	report["claimed_salvage"] = 25
	var lines := VaultAway.summary_lines(report)
	_assert_short_away_lines(lines)
	var joined := " ".join(lines)
	_assert_true(joined.contains("The vault ran 10 days · Day 1234567890 -> Day 1234567900"), "wrapping preserves both large day numbers")
	_assert_true(joined.contains("lowest mood: A resident with a particularly long name 61"), "wrapping preserves the lowest resident name and mood")
	_assert_true(joined.contains("CREW CALLED YOU BACK at Day 1234567900 · A resident with a particularly long name health 59"), "wrapping preserves the stop kind name and value")
	_assert_true(joined.replace(" ", "").contains("A".repeat(80) + "+25"), "splitting a title longer than one line preserves every title character and its reward")
