extends "res://tests/test_runner.gd"

const MILESTONES := preload("res://scripts/vault_milestones.gd")


func _run() -> void:
	_run_case("milestone constants retain the fixed design values", _test_constants)
	_run_case("home comforts requires both completed comforts", _test_comforts)
	_run_case("well fed requires this rollover's feast", _test_fed)
	_run_case("steady crew includes every living mood and needs four residents", _test_steady)
	_run_case("dead residents are excluded from the supplied crew snapshot", _test_living_snapshot)
	_run_case("day milestones claim on their exact day boundaries", _test_day_boundaries)
	_run_case("evaluation returns one claim in table order without changing the snapshot", _test_table_order)
	_run_case("anniversaries use consecutive thresholds without requiring earlier unmet goals", _test_anniversary_boundaries)
	_run_case("daily evaluation claims every anniversary once on schedule", _test_daily_schedule)
	_run_case("an old day-200 save catches up one anniversary per call", _test_old_save_catchup)
	_run_case("rewards, titles and next ids follow the table", _test_rewards_titles_and_next)
	_run_case("goal text reports compact exact progress and countdowns", _test_goal_text)
	_run_case("next text and claim text use the specified player wording", _test_next_and_claim_text)
	_run_case("state validation accepts native and JSON numeric forms", _test_valid_states)
	_run_case("state validation rejects malformed versions, ids, counts and shapes", _test_invalid_states)
	print("")
	if _failure_count == 0:
		print("VAULT MILESTONES TESTS PASSED: %d cases, %d assertions" % [_case_count, _assertion_count])
		quit(0)
	else:
		printerr("VAULT MILESTONES TESTS FAILED: %d/%d cases, %d failed assertions of %d" % [_failed_case_count, _case_count, _failure_count, _assertion_count])
		quit(1)


func _milestone_snapshot() -> Dictionary:
	return {
		"day": 8,
		"has_rec": false,
		"has_med": false,
		"feast_fired": false,
		"moods": [],
		"alive": 0,
		"claimed": [],
		"anniversaries": 0,
	}


func _ready_snapshot() -> Dictionary:
	var snapshot := _milestone_snapshot()
	snapshot["has_rec"] = true
	snapshot["has_med"] = true
	snapshot["feast_fired"] = true
	snapshot["moods"] = [70.0, 71.0, 90.0, 100.0]
	snapshot["alive"] = 4
	return snapshot


func _test_constants() -> void:
	_assert_equal(MILESTONES.IDS, ["comforts", "fed", "steady", "day20", "day30", "day45"], "the fixed ids keep table order")
	_assert_equal(MILESTONES.ANNIVERSARY, "anniversary", "anniversary is the repeating id")
	_assert_equal(MILESTONES.STEADY_MOOD, 70.0, "steady mood threshold")
	_assert_equal(MILESTONES.STEADY_MIN_ALIVE, 4, "steady living crew minimum")
	_assert_equal(MILESTONES.ANNIVERSARY_FIRST_DAY, 60, "first anniversary day")
	_assert_equal(MILESTONES.ANNIVERSARY_EVERY, 15, "anniversary spacing")
	_assert_equal(MILESTONES.MAX_ANNIVERSARIES, 1000, "saved anniversary count limit")
	_assert_equal(MILESTONES.STATE_VERSION, 1, "milestone save version")


func _test_comforts() -> void:
	var snapshot := _milestone_snapshot()
	_assert_equal(MILESTONES.evaluate(snapshot), "", "no comforts is not a completed set")
	snapshot["has_rec"] = true
	_assert_equal(MILESTONES.evaluate(snapshot), "", "Rec alone is not enough")
	snapshot["has_rec"] = false
	snapshot["has_med"] = true
	_assert_equal(MILESTONES.evaluate(snapshot), "", "Med alone is not enough")
	snapshot["has_rec"] = true
	_assert_equal(MILESTONES.evaluate(snapshot), "comforts", "both completed comforts qualify")
	snapshot["claimed"] = ["comforts"]
	_assert_equal(MILESTONES.evaluate(snapshot), "", "the comfort reward cannot repeat")


func _test_fed() -> void:
	var snapshot := _milestone_snapshot()
	_assert_equal(MILESTONES.evaluate(snapshot), "", "no feast this rollover gives no fed claim")
	snapshot["feast_fired"] = true
	_assert_equal(MILESTONES.evaluate(snapshot), "fed", "a feast qualifies even while comforts is unmet")
	snapshot["claimed"] = ["fed"]
	_assert_equal(MILESTONES.evaluate(snapshot), "", "a later feast cannot claim fed twice")
	snapshot["feast_fired"] = false
	snapshot["claimed"] = []
	_assert_equal(MILESTONES.evaluate(snapshot), "", "a previous feast is not retained by the pure rules")


func _test_steady() -> void:
	var snapshot := _milestone_snapshot()
	snapshot["alive"] = 4
	snapshot["moods"] = [70.0, 70.0, 70.0, 69.9]
	_assert_equal(MILESTONES.evaluate(snapshot), "", "one mood at 69.9 blocks steady")
	snapshot["moods"] = [69.9, 70.0, 70.0, 70.0]
	_assert_equal(MILESTONES.evaluate(snapshot), "", "the first resident's mood is checked too")
	snapshot["moods"] = [70.0, 70.0, 70.0, 70.0]
	_assert_equal(MILESTONES.evaluate(snapshot), "steady", "four moods exactly 70 qualify")
	snapshot["alive"] = 3
	snapshot["moods"] = [100.0, 100.0, 100.0]
	_assert_equal(MILESTONES.evaluate(snapshot), "", "three residents cannot qualify even at full mood")
	snapshot["alive"] = 5
	snapshot["moods"] = [70.0, 75.0, 90.0, 80.0, 69.9]
	_assert_equal(MILESTONES.evaluate(snapshot), "", "a fifth low-mood resident blocks the whole crew")
	snapshot["moods"] = [70.0, 75.0, 90.0, 80.0, 70.0]
	_assert_equal(MILESTONES.evaluate(snapshot), "steady", "all five living residents qualify")
	snapshot["claimed"] = ["steady"]
	_assert_equal(MILESTONES.evaluate(snapshot), "", "steady can only be claimed once")


# The caller supplies living residents only; no scene is needed to exercise that contract.
func _snapshot_for_residents(residents: Array[Dictionary]) -> Dictionary:
	var snapshot := _milestone_snapshot()
	var moods: Array[float] = []
	for resident: Dictionary in residents:
		if bool(resident["alive"]):
			moods.append(float(resident["mood"]))
	snapshot["moods"] = moods
	snapshot["alive"] = moods.size()
	return snapshot


func _test_living_snapshot() -> void:
	var residents: Array[Dictionary] = [
		{"alive": true, "mood": 70.0},
		{"alive": true, "mood": 80.0},
		{"alive": true, "mood": 90.0},
		{"alive": true, "mood": 100.0},
		{"alive": false, "mood": 0.0},
	]
	var snapshot := _snapshot_for_residents(residents)
	_assert_equal(snapshot["alive"], 4, "the dead resident does not count toward alive")
	_assert_equal(snapshot["moods"], [70.0, 80.0, 90.0, 100.0], "the dead resident's low mood is excluded")
	_assert_equal(MILESTONES.evaluate(snapshot), "steady", "four living happy residents qualify despite a death")
	residents[3]["alive"] = false
	snapshot = _snapshot_for_residents(residents)
	_assert_equal(snapshot["alive"], 3, "a second death leaves only three living residents")
	_assert_equal(MILESTONES.evaluate(snapshot), "", "dead happy residents cannot fill the four-resident minimum")


func _test_day_boundaries() -> void:
	for target: int in [20, 30, 45]:
		var id := "day%d" % target
		var snapshot := _milestone_snapshot()
		snapshot["claimed"] = MILESTONES.IDS.duplicate()
		snapshot["claimed"].erase(id)
		snapshot["day"] = target - 1
		_assert_equal(MILESTONES.evaluate(snapshot), "", "%s does not claim one day early" % id)
		snapshot["day"] = target
		_assert_equal(MILESTONES.evaluate(snapshot), id, "%s claims at its exact threshold" % id)
		snapshot["day"] = target + 1
		_assert_equal(MILESTONES.evaluate(snapshot), id, "%s stays available after its threshold" % id)
		snapshot["claimed"].append(id)
		_assert_equal(MILESTONES.evaluate(snapshot), "", "%s cannot repeat" % id)


func _test_table_order() -> void:
	var snapshot := _ready_snapshot()
	snapshot["day"] = 200
	for id: String in MILESTONES.IDS:
		var before: Dictionary = snapshot.duplicate(true)
		_assert_equal(MILESTONES.evaluate(snapshot), id, "the next available claim is %s" % id)
		_assert_equal(MILESTONES.evaluate(snapshot), id, "evaluation alone does not consume %s" % id)
		_assert_variants_equal(before, snapshot, "evaluation leaves the caller's snapshot unchanged")
		snapshot["claimed"].append(id)
	_assert_equal(MILESTONES.evaluate(snapshot), "anniversary", "anniversaries follow all six fixed claims")
	_assert_equal(snapshot["claimed"].size(), 6, "one id per call leaves explicit claiming to the caller")
	snapshot["claimed"] = ["day45", "steady", "comforts"]
	_assert_equal(MILESTONES.evaluate(snapshot), "fed", "saved claim order does not replace table priority")


func _test_anniversary_boundaries() -> void:
	for index in 3:
		var target := 60 + 15 * index
		_assert_equal(MILESTONES.anniversary_day(index), target, "anniversary %d uses its consecutive target" % index)
		var snapshot := _milestone_snapshot()
		snapshot["claimed"] = MILESTONES.IDS.duplicate()
		snapshot["anniversaries"] = index
		snapshot["day"] = target - 1
		_assert_equal(MILESTONES.evaluate(snapshot), "", "anniversary %d is not early" % index)
		snapshot["day"] = target
		_assert_equal(MILESTONES.evaluate(snapshot), "anniversary", "anniversary %d claims on the target day" % index)
		snapshot["anniversaries"] = index + 1
		_assert_equal(MILESTONES.evaluate(snapshot), "", "the next anniversary must wait another fifteen days")
	var snapshot := _milestone_snapshot()
	snapshot["day"] = 60
	snapshot["claimed"] = ["day20", "day30", "day45"]
	_assert_equal(MILESTONES.evaluate(snapshot), "anniversary", "unmet comforts, fed and steady do not gate an anniversary")
	_assert_equal(MILESTONES.anniversary_day(1000), 15060, "the day formula remains arithmetic at the saved count limit")


func _test_daily_schedule() -> void:
	var snapshot := _ready_snapshot()
	var fixed_claims: Array[String] = []
	var fixed_days: Array[int] = []
	var anniversary_days: Array[int] = []
	for day in range(8, 201):
		snapshot["day"] = day
		var id: String = MILESTONES.evaluate(snapshot)
		if id == "anniversary":
			anniversary_days.append(day)
			snapshot["anniversaries"] += 1
		elif not id.is_empty():
			fixed_claims.append(id)
			fixed_days.append(day)
			snapshot["claimed"].append(id)
	_assert_equal(fixed_claims, MILESTONES.IDS, "the daily path claims each fixed milestone in table order")
	_assert_equal(fixed_days, [8, 9, 10, 20, 30, 45], "only one fixed claim is taken per simulated day")
	_assert_equal(anniversary_days, [60, 75, 90, 105, 120, 135, 150, 165, 180, 195], "days 8..200 never skip or repeat an anniversary")
	_assert_equal(snapshot["anniversaries"], 10, "the persisted count matches all ten anniversary claims")


func _test_old_save_catchup() -> void:
	var snapshot := _ready_snapshot()
	snapshot["day"] = 200
	var claims: Array[String] = []
	for id: String in MILESTONES.IDS:
		var claim: String = MILESTONES.evaluate(snapshot)
		claims.append(claim)
		_assert_equal(claim, id, "old save receives one fixed claim: %s" % id)
		snapshot["claimed"].append(claim)
	_assert_equal(claims, MILESTONES.IDS, "catch-up does not batch the fixed six")
	for index in 10:
		var before: Dictionary = snapshot.duplicate(true)
		_assert_equal(MILESTONES.evaluate(snapshot), "anniversary", "old save offers consecutive anniversary %d" % index)
		_assert_variants_equal(before, snapshot, "offering one anniversary does not change the saved count")
		snapshot["anniversaries"] += 1
		_assert_equal(MILESTONES.anniversary_day(int(snapshot["anniversaries"])), 75 + 15 * index, "the next target advances by exactly one anniversary")
	_assert_equal(MILESTONES.evaluate(snapshot), "", "day 200 cannot claim the day-210 anniversary")
	_assert_equal(snapshot["anniversaries"], 10, "catch-up stopped after ten separate claims")


func _test_rewards_titles_and_next() -> void:
	var titles: Array[String] = ["HOME COMFORTS", "WELL FED", "STEADY CREW", "DAY 20", "DAY 30", "DAY 45"]
	var rewards: Array[int] = [10, 10, 15, 20, 30, 40]
	var claimed: Array[String] = []
	for index in MILESTONES.IDS.size():
		var id: String = MILESTONES.IDS[index]
		_assert_equal(MILESTONES.reward_for(id), rewards[index], "%s reward is the table value" % id)
		_assert_equal(MILESTONES.title_for(id), titles[index], "%s title is the table title" % id)
		_assert_equal(MILESTONES.next_id(claimed), id, "the next goal is %s" % id)
		claimed.append(id)
	_assert_equal(MILESTONES.next_id(claimed), "anniversary", "the ladder continues after six fixed claims")
	_assert_equal(MILESTONES.next_id(["day45", "comforts"]), "fed", "next_id scans table order even with a later saved claim")
	_assert_equal(MILESTONES.title_for("anniversary"), "ANNIVERSARY", "repeating milestone title")
	for index: int in [0, 1, 2, 999, 1000]:
		_assert_equal(MILESTONES.reward_for("anniversary", index), 25, "every anniversary has the same reward")
	_assert_equal(MILESTONES.reward_for("unknown"), 0, "unknown ids have no reward")
	_assert_equal(MILESTONES.title_for("unknown"), "", "unknown ids have no title")


func _test_goal_text() -> void:
	var snapshot := _milestone_snapshot()
	snapshot["has_rec"] = true
	snapshot["alive"] = 5
	snapshot["moods"] = [70.0, 69.9, 80.0, 40.0, 100.0]
	var expected: Dictionary = {
		"comforts": "HOME COMFORTS · Rec + Med · 1/2 · +10 salvage",
		"fed": "WELL FED · share a feast · +10 salvage",
		"steady": "STEADY CREW · mood 70+ · 3/5 · +15 salvage",
		"day20": "DAY 20 · hold to Day 20 · 12 days · +20 salvage",
		"day30": "DAY 30 · hold to Day 30 · 22 days · +30 salvage",
		"day45": "DAY 45 · hold to Day 45 · 37 days · +40 salvage",
		"anniversary": "ANNIVERSARY · hold to Day 60 · 52 days · +25 salvage",
	}
	var before: Dictionary = snapshot.duplicate(true)
	for id: String in expected:
		_assert_equal(MILESTONES.goal_text(id, snapshot), expected[id], "%s goal text includes exact current progress" % id)
	_assert_variants_equal(before, snapshot, "building goal strings leaves the UI snapshot unchanged")
	snapshot["has_rec"] = false
	_assert_equal(MILESTONES.goal_text("comforts", snapshot), "HOME COMFORTS · Rec + Med · 0/2 · +10 salvage", "comfort count starts at zero")
	snapshot["has_med"] = true
	_assert_equal(MILESTONES.goal_text("comforts", snapshot), expected["comforts"], "Med alone also shows one of two")
	snapshot["has_rec"] = true
	_assert_equal(MILESTONES.goal_text("comforts", snapshot), "HOME COMFORTS · Rec + Med · 2/2 · +10 salvage", "comfort count reaches two")
	for target: int in [20, 30, 45]:
		var id := "day%d" % target
		snapshot["day"] = target - 1
		_assert_equal(MILESTONES.goal_text(id, snapshot), "DAY %d · hold to Day %d · 1 day · +%d salvage" % [target, target, MILESTONES.reward_for(id)], "%s uses singular for one remaining day" % id)
		for day: int in [target, target + 10]:
			snapshot["day"] = day
			_assert_equal(MILESTONES.goal_text(id, snapshot), "DAY %d · hold to Day %d · 0 days · +%d salvage" % [target, target, MILESTONES.reward_for(id)], "%s countdown cannot become negative" % id)
	snapshot["day"] = 52
	_assert_equal(MILESTONES.goal_text("anniversary", snapshot), "ANNIVERSARY · hold to Day 60 · 8 days · +25 salvage", "first anniversary countdown")
	snapshot["anniversaries"] = 1
	snapshot["day"] = 74
	_assert_equal(MILESTONES.goal_text("anniversary", snapshot), "ANNIVERSARY · hold to Day 75 · 1 day · +25 salvage", "anniversary count selects the next target")
	snapshot["day"] = 200
	_assert_equal(MILESTONES.goal_text("anniversary", snapshot), "ANNIVERSARY · hold to Day 75 · 0 days · +25 salvage", "an overdue anniversary shows zero days")
	_assert_equal(MILESTONES.goal_text("unknown", snapshot), "", "unknown ids have no goal copy")


func _test_next_and_claim_text() -> void:
	var snapshot := _milestone_snapshot()
	var next_expected: Dictionary = {
		"comforts": "",
		"fed": "Next: YOU keep 38+ meals · THEY share a feast",
		"steady": "Next: YOU lift crew mood to 70+ · +15 salvage",
		"day20": "Next: YOU hold the vault to Day 20 · +20 salvage",
		"day30": "Next: YOU hold the vault to Day 30 · +30 salvage",
		"day45": "Next: YOU hold the vault to Day 45 · +40 salvage",
		"anniversary": "Next: YOU hold the vault to Day 60 · +25 salvage",
	}
	for id: String in next_expected:
		_assert_equal(MILESTONES.next_text(id, snapshot, 38), next_expected[id], "%s Next wording is exact" % id)
	_assert_equal(MILESTONES.next_text("fed", snapshot, 47), "Next: YOU keep 47+ meals · THEY share a feast", "fed uses the caller's feast threshold")
	snapshot["anniversaries"] = 2
	_assert_equal(MILESTONES.next_text("anniversary", snapshot, 38), "Next: YOU hold the vault to Day 90 · +25 salvage", "anniversary Next names the next unclaimed target")
	var claim_expected: Dictionary = {
		"comforts": "MILESTONE · HOME COMFORTS · +10 salvage",
		"fed": "MILESTONE · WELL FED · +10 salvage",
		"steady": "MILESTONE · STEADY CREW · +15 salvage",
		"day20": "MILESTONE · DAY 20 · +20 salvage",
		"day30": "MILESTONE · DAY 30 · +30 salvage",
		"day45": "MILESTONE · DAY 45 · +40 salvage",
		"anniversary": "MILESTONE · ANNIVERSARY · DAY 60 · +25 salvage",
	}
	for id: String in claim_expected:
		_assert_equal(MILESTONES.claim_text(id, 0), claim_expected[id], "%s claim wording is exact" % id)
	_assert_equal(MILESTONES.claim_text("anniversary", 1), "MILESTONE · ANNIVERSARY · DAY 75 · +25 salvage", "second anniversary banner identifies day 75")
	_assert_equal(MILESTONES.claim_text("anniversary", 2), "MILESTONE · ANNIVERSARY · DAY 90 · +25 salvage", "third anniversary banner identifies day 90")
	_assert_equal(MILESTONES.next_text("unknown", snapshot, 38), "", "unknown ids have no Next text")
	_assert_equal(MILESTONES.claim_text("unknown", 0), "", "unknown ids have no claim banner")


func _valid_state() -> Dictionary:
	return {"version": 1, "claimed": [], "anniversaries": 0}


func _test_valid_states() -> void:
	_assert_true(MILESTONES.is_valid_state(_valid_state()), "the empty milestone state is valid")
	var state := _valid_state()
	state["claimed"] = MILESTONES.IDS.duplicate()
	for count: int in [0, 1, 3, 999, 1000]:
		state["anniversaries"] = count
		_assert_true(MILESTONES.is_valid_state(state), "native integer anniversary count %d is valid" % count)
	state["claimed"] = ["day45", "fed", "comforts"]
	state["version"] = 1.0
	state["anniversaries"] = 3.0
	_assert_true(MILESTONES.is_valid_state(state), "integral floats and unordered unique ids are valid")
	var parsed: Variant = JSON.parse_string('{"version":1,"claimed":["comforts","steady"],"anniversaries":3}')
	_assert_equal(typeof(parsed["version"]), TYPE_FLOAT, "the fixture exercises JSON's float version")
	_assert_equal(typeof(parsed["anniversaries"]), TYPE_FLOAT, "the fixture exercises JSON's float count")
	_assert_true(MILESTONES.is_valid_state(parsed), "JSON-parsed integer values are valid")
	parsed = JSON.parse_string('{"version":1.0,"claimed":[],"anniversaries":1000.0}')
	_assert_true(MILESTONES.is_valid_state(parsed), "JSON integral floats include the upper bound")
	var before: Dictionary = state.duplicate(true)
	_assert_true(MILESTONES.is_valid_state(state), "validation can be repeated")
	_assert_variants_equal(before, state, "validation does not normalize or modify the supplied state")


func _test_invalid_states() -> void:
	var bad_versions: Array = [0, -1, 2, 1.5, "1", true, false, null, [], {}, NAN, INF, -INF]
	for value: Variant in bad_versions:
		var state := _valid_state()
		state["version"] = value
		_assert_false(MILESTONES.is_valid_state(state), "invalid version %s is rejected" % str(value))
	var bad_counts: Array = [-1, -1.0, 1001, 1001.0, 2.5, "3", true, false, null, [], {}, NAN, INF, -INF]
	for value: Variant in bad_counts:
		var state := _valid_state()
		state["anniversaries"] = value
		_assert_false(MILESTONES.is_valid_state(state), "invalid anniversary count %s is rejected" % str(value))
	var bad_claims: Array = [
		"comforts", 0, true, false, null, {}, PackedStringArray(["comforts"]),
		["anniversary"], ["unknown"], [""], ["comforts", "comforts"],
		["comforts", "fed", "comforts"], [1], [true], [null], [{}],
		["comforts", 1], [StringName("comforts")],
	]
	for value: Variant in bad_claims:
		var state := _valid_state()
		state["claimed"] = value
		_assert_false(MILESTONES.is_valid_state(state), "invalid claimed ids %s are rejected" % str(value))
	for key: String in ["version", "claimed", "anniversaries"]:
		var state := _valid_state()
		state.erase(key)
		_assert_false(MILESTONES.is_valid_state(state), "missing %s is rejected" % key)
	for key: Variant in ["extra", "keep_running", 1]:
		var state := _valid_state()
		state[key] = true
		_assert_false(MILESTONES.is_valid_state(state), "unknown key %s is rejected" % str(key))
	var bad_shapes: Array = [null, true, false, 1, 1.0, "{}", [], PackedStringArray([]), {}]
	for value: Variant in bad_shapes:
		_assert_false(MILESTONES.is_valid_state(value), "invalid state shape %s is rejected" % str(value))
	var duplicate := {"version": 1, "claimed": ["fed", "fed"], "anniversaries": 0}
	var before: Dictionary = duplicate.duplicate(true)
	_assert_false(MILESTONES.is_valid_state(duplicate), "duplicate rejection is repeatable")
	_assert_variants_equal(before, duplicate, "rejecting duplicates does not repair the invalid input")
