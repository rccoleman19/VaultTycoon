class_name VaultMilestones
extends RefCounted

const IDS: Array[String] = ["comforts", "fed", "steady", "day20", "day30", "day45"]
const ANNIVERSARY := "anniversary"
const TITLES := {
	"comforts": "HOME COMFORTS",
	"fed": "WELL FED",
	"steady": "STEADY CREW",
	"day20": "DAY 20",
	"day30": "DAY 30",
	"day45": "DAY 45",
	ANNIVERSARY: "ANNIVERSARY",
}
const REWARDS := {
	"comforts": 10,
	"fed": 10,
	"steady": 15,
	"day20": 20,
	"day30": 30,
	"day45": 40,
	ANNIVERSARY: 25,
}
const DAY_THRESHOLDS := {"day20": 20, "day30": 30, "day45": 45}
const STEADY_MOOD := 70.0
const STEADY_MIN_ALIVE := 4
const ANNIVERSARY_FIRST_DAY := 60
const ANNIVERSARY_EVERY := 15
const MAX_ANNIVERSARIES := 1000
const STATE_VERSION := 1


static func evaluate(snapshot: Dictionary) -> String:
	var claimed: Array = snapshot.get("claimed", [])
	var day := int(snapshot.get("day", 0))
	for id: String in IDS:
		if id in claimed:
			continue
		match id:
			"comforts":
				if bool(snapshot.get("has_rec", false)) and bool(snapshot.get("has_med", false)):
					return id
			"fed":
				if bool(snapshot.get("feast_fired", false)):
					return id
			"steady":
				if int(snapshot.get("alive", 0)) >= STEADY_MIN_ALIVE:
					var moods: Array = snapshot.get("moods", [])
					var all_steady := true
					for mood: float in moods:
						if not (mood >= STEADY_MOOD):
							all_steady = false
							break
					if all_steady:
						return id
			_:
				if day >= int(DAY_THRESHOLDS[id]):
					return id
	# Fixed goals take priority, but an unmet goal does not block an anniversary.
	# Once the saved counter stops advancing, only the scheduled rollover can pay.
	var anniversaries := int(snapshot.get("anniversaries", 0))
	if anniversaries >= MAX_ANNIVERSARIES:
		if day >= anniversary_day(MAX_ANNIVERSARIES) and (day - ANNIVERSARY_FIRST_DAY) % ANNIVERSARY_EVERY == 0:
			return ANNIVERSARY
	elif day >= anniversary_day(anniversaries):
		return ANNIVERSARY
	return ""


static func anniversary_day(index: int) -> int:
	return ANNIVERSARY_FIRST_DAY + ANNIVERSARY_EVERY * index


@warning_ignore("integer_division")
static func claim_anniversary_index(anniversaries: int, day: int) -> int:
	if anniversaries < MAX_ANNIVERSARIES:
		return anniversaries
	return maxi(MAX_ANNIVERSARIES, int((day - ANNIVERSARY_FIRST_DAY) / ANNIVERSARY_EVERY))


@warning_ignore("integer_division")
static func next_anniversary_day(anniversaries: int, day: int) -> int:
	if anniversaries < MAX_ANNIVERSARIES:
		return anniversary_day(anniversaries)
	var floor_day := anniversary_day(MAX_ANNIVERSARIES)
	if day < floor_day:
		return floor_day
	return anniversary_day(int((day - ANNIVERSARY_FIRST_DAY) / ANNIVERSARY_EVERY) + 1)


@warning_ignore("unused_parameter")
static func reward_for(id: String, anniversary_index := 0) -> int:
	return int(REWARDS.get(id, 0))


static func title_for(id: String) -> String:
	return str(TITLES.get(id, ""))


static func _under_crewed(alive: int) -> bool:
	return alive > 0 and alive < STEADY_MIN_ALIVE


static func next_id(claimed: Array, snapshot: Dictionary = {}) -> String:
	for id: String in IDS:
		if id in claimed:
			continue
		if id == "steady" and snapshot.has("recruits_left"):
			var alive := int(snapshot.get("alive", 0))
			var recruits_left := maxi(0, int(snapshot.get("recruits_left", 0)))
			if _under_crewed(alive) and alive + recruits_left < STEADY_MIN_ALIVE:
				continue
		return id
	return ANNIVERSARY


static func goal_text(id: String, snapshot: Dictionary) -> String:
	match id:
		"comforts":
			var built := int(bool(snapshot.get("has_rec", false))) + int(bool(snapshot.get("has_med", false)))
			return "HOME COMFORTS · Rec + Med · %d/2 · +10 salvage" % built
		"fed":
			return "WELL FED · share a feast · +10 salvage"
		"steady":
			var alive := int(snapshot.get("alive", 0))
			if _under_crewed(alive):
				return "STEADY CREW · %d/4 crew\nMood 70+ · +15 salvage" % alive
			var ready := 0
			var moods: Array = snapshot.get("moods", [])
			for mood: float in moods:
				if mood >= STEADY_MOOD:
					ready += 1
			return "STEADY CREW · mood 70+ · %d/%d · +15 salvage" % [ready, alive]
	if id not in DAY_THRESHOLDS and id != ANNIVERSARY:
		return ""
	var day := int(snapshot.get("day", 0))
	var target := next_anniversary_day(int(snapshot.get("anniversaries", 0)), day) if id == ANNIVERSARY else int(DAY_THRESHOLDS[id])
	var left := maxi(0, target - day)
	var countdown := "%d day%s" % [left, "" if left == 1 else "s"]
	return "%s · hold to Day %d · %s · +%d salvage" % [title_for(id), target, countdown, reward_for(id)]


static func next_text(id: String, snapshot: Dictionary, feast_threshold: int) -> String:
	match id:
		"comforts":
			# The caller already has a comfort Next with the build action.
			return ""
		"fed":
			return "Next: YOU keep %d+ meals · THEY share a feast" % feast_threshold
		"steady":
			if _under_crewed(int(snapshot.get("alive", 0))):
				return "Next: YOU open a Deep Wing · THEY bring crew to 4"
			return "Next: YOU lift crew mood to 70+ · +15 salvage"
	if id in DAY_THRESHOLDS:
		return "Next: YOU hold the vault to Day %d · +%d salvage" % [int(DAY_THRESHOLDS[id]), reward_for(id)]
	if id == ANNIVERSARY:
		var target := next_anniversary_day(int(snapshot.get("anniversaries", 0)), int(snapshot.get("day", 0)))
		return "Next: YOU hold the vault to Day %d · +25 salvage" % target
	return ""


# The day a dated goal is due: DAY N's threshold or the ANNIVERSARY's day; 0 for undated goals.
static func nominal_day(id: String, anniversary_index := 0) -> int:
	if id == ANNIVERSARY:
		return anniversary_day(anniversary_index)
	return int(DAY_THRESHOLDS.get(id, 0))


# A dated goal claimed on a later rollover than its own day (a late Annex, or one claim per rollover).
static func is_late(id: String, anniversary_index: int, claim_day: int) -> bool:
	var due := nominal_day(id, anniversary_index)
	return due > 0 and claim_day > due


static func claim_text(id: String, anniversary_index: int) -> String:
	if id == ANNIVERSARY:
		return "MILESTONE · ANNIVERSARY · DAY %d · +25 salvage" % anniversary_day(anniversary_index)
	if id in IDS:
		return "MILESTONE · %s · +%d salvage" % [title_for(id), reward_for(id)]
	return ""


static func is_valid_state(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	var state: Dictionary = data
	if state.size() != 3 or not state.has_all(["version", "claimed", "anniversaries"]):
		return false
	if not _is_integer_in_range(state.version, STATE_VERSION, STATE_VERSION):
		return false
	if not _is_integer_in_range(state.anniversaries, 0, MAX_ANNIVERSARIES):
		return false
	if not state.claimed is Array:
		return false
	var seen: Array[String] = []
	for id: Variant in state.claimed:
		if typeof(id) != TYPE_STRING or id not in IDS or id in seen:
			return false
		seen.append(id)
	return true


@warning_ignore("integer_division")
static func recover_overflow_state(data: Variant, keep_running_day: int) -> Dictionary:
	if not data is Dictionary or data.size() != 3 or keep_running_day < anniversary_day(MAX_ANNIVERSARIES):
		return {}
	var possible := 1 + int((keep_running_day - ANNIVERSARY_FIRST_DAY) / ANNIVERSARY_EVERY)
	var count: Variant = data.get("anniversaries")
	if not _is_integer_in_range(count, MAX_ANNIVERSARIES + 1, possible):
		return {}
	# The range check makes conversion safe. Compare exactly even beyond float precision.
	if int(count) > possible:
		return {}
	# Only the count may differ from a valid state. Reuse the strict schema and claim checks.
	var state: Dictionary = data.duplicate()
	state.anniversaries = MAX_ANNIVERSARIES
	if not is_valid_state(state):
		return {}
	return {"version": STATE_VERSION, "claimed": state.claimed.duplicate(), "anniversaries": MAX_ANNIVERSARIES}


static func _is_integer_in_range(value: Variant, minimum: int, maximum: int) -> bool:
	# JSON parses integers as floats; match the game's snapshot number checks.
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT]:
		return false
	var number := float(value)
	return is_finite(number) and number == floorf(number) and number >= minimum and number <= maximum
