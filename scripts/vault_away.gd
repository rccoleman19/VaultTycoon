extends RefCounted

const MIN_AWAY_SECONDS := 300
const TIER1_SECONDS := 3600
const TIER2_END := 10800
const CAP_TICKS := 4800
# After a clean full replay, real hours 3-12 pay the replay's measured Reclaimer income at this rate.
const OVERTIME_END := 43200
const OVERTIME_SIM_PER_HOUR := 240
const SAVE_VERSION := 1
const MAX_UNIX := 253402300799
const DANGER_FOOD := 15.0
const DANGER_MOOD := 20.0
const DANGER_HEALTH := 60.0
const SUMMARY_LINE_LENGTH := 46


@warning_ignore("integer_division")
static func ticks_for(away_seconds: int) -> int:
	if away_seconds < MIN_AWAY_SECONDS:
		return 0
	# Clamp before multiplying so even a very large absence stays bounded.
	var tier1 := mini(away_seconds, TIER1_SECONDS) * 10 / 9
	var tier2 := maxi(0, mini(away_seconds, TIER2_END) - TIER1_SECONDS) / 9
	return mini(CAP_TICKS, tier1 + tier2)


# Sim-seconds of overtime credit for an absence: 0 up to 3 h, 240 per real hour after, 2160 from 12 h.
@warning_ignore("integer_division")
static func overtime_sim_seconds(away_seconds: int) -> int:
	# Clamp before multiplying so even a very large absence stays bounded.
	var clamped := clampi(away_seconds, TIER2_END, OVERTIME_END)
	return (clamped - TIER2_END) * OVERTIME_SIM_PER_HOUR / 3600


# "5h 0m", "<1m", or "9h 0m max" once the absence reaches the 12 h ceiling.
static func overtime_label(report: Dictionary) -> String:
	var seconds := int(report.get("overtime_seconds", 0))
	if int(report.get("away_seconds", 0)) >= OVERTIME_END:
		return format_away(seconds) + " max"
	return "<1m" if seconds < 60 else format_away(seconds)


static func is_eligible(keep_running: bool, ended: bool, outcome: String) -> bool:
	return keep_running and not ended and outcome == ""


# Crew contains plain Dictionaries: {"name": String, "alive": bool,
# "food": float, "mood": float, "health": float}; the caller builds these values.
static func danger(crew: Array, oxygen_low: bool) -> String:
	return str(danger_detail(crew, oxygen_low).stop)


static func danger_detail(crew: Array, oxygen_low: bool) -> Dictionary:
	for resident: Dictionary in crew:
		if not bool(resident["alive"]):
			continue
		if float(resident["food"]) < DANGER_FOOD:
			return {"stop": "food", "stop_name": str(resident["name"]), "stop_value": floori(float(resident["food"]))}
		if float(resident["mood"]) < DANGER_MOOD:
			return {"stop": "mood", "stop_name": str(resident["name"]), "stop_value": floori(float(resident["mood"]))}
		if float(resident["health"]) < DANGER_HEALTH:
			return {"stop": "health", "stop_name": str(resident["name"]), "stop_value": floori(float(resident["health"]))}
	return {"stop": "oxygen" if oxygen_low else "", "stop_name": "", "stop_value": 0}


static func is_valid_state(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	var state: Dictionary = data
	if state.size() != 2 or not state.has_all(["version", "saved_at"]):
		return false
	return _is_integer_in_range(state.version, SAVE_VERSION, SAVE_VERSION) and _is_integer_in_range(state.saved_at, 0, MAX_UNIX)


static func _is_integer_in_range(value: Variant, minimum: int, maximum: int) -> bool:
	# JSON numbers arrive as floats; booleans must not count as integers.
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT]:
		return false
	var number := float(value)
	return is_finite(number) and number == floorf(number) and number >= minimum and number <= maximum


@warning_ignore("integer_division")
static func format_away(seconds: int) -> String:
	var minutes := maxi(0, seconds) / 60
	if minutes < 60:
		return "%dm" % minutes
	var hours := minutes / 60
	if hours < 24:
		return "%dh %dm" % [hours, minutes % 60]
	return "%dd %dh" % [hours / 24, hours % 24]


static func empty_report() -> Dictionary:
	var claims: Array[Dictionary] = []
	var recruits: Array[String] = []
	var contracts: Array[int] = []
	return {
		"away_seconds": 0,
		"credited_ticks": 0,
		"ran_ticks": 0,
		"capped": false,
		"day_from": 0,
		"day_to": 0,
		"meals_delta": 0,
		"salvage_delta": 0,
		"claims": claims,
		"claimed_salvage": 0,
		"feasts": 0,
		"reclaimed_salvage": 0,
		"expansion_stage": -1, # No funding, 0 for the Annex, 1–3 for the last Deep Wing stage funded.
		"expansion_meals": 0,
		"annex_salvage": 0,
		"deep_wing_salvage": 0,
		"annex_opened": false,
		"fabricated_parts": 0,
		"contract_salvage": 0,
		"fabricator_salvage": 0,
		"auto_fitted": 0,
		"recruits": recruits,
		"contracts": contracts,
		"charter_star": false,
		"fabricator_unlocked_away": false,
		"lowest_mood": 0,
		"lowest_name": "",
		"all_steady": false,
		"stop": "",
		"stop_name": "",
		"stop_value": 0,
		"rolled_back": false,
		"overtime_seconds": 0,
		"overtime_salvage": 0,
	}


static func summary_lines(report: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	var days := int(report.day_to) - int(report.day_from)
	_append_line(lines, "The vault ran %d day%s · Day %d -> Day %d" % [days, "" if days == 1 else "s", int(report.day_from), int(report.day_to)])
	_append_line(lines, "Meals %s · Salvage %s" % [_signed(int(report.meals_delta)), _signed(int(report.salvage_delta))])
	var reclaimed := int(report.get("reclaimed_salvage", 0))
	if reclaimed > 0:
		_append_line(lines, "Reclaimers earned %s salvage" % _signed(reclaimed))
	var fabricated := int(report.get("fabricated_parts", 0))
	if fabricated > 0:
		_append_line(lines, fabricator_line(fabricated))
	var recruits: Array = report.get("recruits", [])
	if not recruits.is_empty():
		_append_line(lines, deep_wing_line(recruits))
	var contracts: Array = report.get("contracts", [])
	if not contracts.is_empty():
		_append_line(lines, contracts_line(contracts))
	var claims: Array = report.claims
	if not claims.is_empty():
		_append_line(lines, _claims_line(claims))
		_append_line(lines, "of which milestones %s salvage" % _signed(int(report.claimed_salvage)))
	if bool(report.all_steady):
		_append_line(lines, "everyone steady")
	else:
		_append_line(lines, "lowest mood: %s %d" % [str(report.lowest_name), int(report.lowest_mood)])
	var stop := str(report.stop)
	if not stop.is_empty():
		if int(report.ran_ticks) == 0:
			_append_line(lines, "The crew need you right now")
		else:
			var detail := "oxygen low" if stop == "oxygen" else "%s %s %d" % [str(report.stop_name), stop, int(report.stop_value)]
			_append_line(lines, "CREW CALLED YOU BACK at Day %d · %s" % [int(report.day_to), detail])
	if bool(report.rolled_back):
		# The specified sentence is 48 characters; keep both sentences intact.
		_append_line(lines, "The crew held the vault steady.")
		_append_line(lines, "Nothing changed.")
	if int(report.get("overtime_salvage", 0)) > 0:
		_append_line(lines, "Overtime %s · +%d salvage" % [overtime_label(report), int(report.overtime_salvage)])
	elif bool(report.capped):
		_append_line(lines, "The vault catches up for at most 3 h")
	return lines


static func fabricator_line(parts: int) -> String:
	return "Fabricator made +%d part%s" % [parts, "" if parts == 1 else "s"]


static func deep_wing_line(recruits: Array) -> String:
	var names: Array[String] = []
	for recruit: Variant in recruits:
		names.append(str(recruit))
	return "Deep Wing opened · %s moved in" % ", ".join(names)


# "Contracts done · 3, 4 · rank 4 DEEP HUB": the numbers finished while away and the rank reached.
static func contracts_line(contracts: Array, charter := 0) -> String:
	var numbers: Array[String] = []
	for number: Variant in contracts:
		numbers.append(str(int(number)))
	var rank := int(contracts[-1])
	var line := "Contracts done · %s · rank %d %s" % [", ".join(numbers), rank, VaultGame.contract_title(rank)]
	# Count only marks earned by these completions, including the first charter grant and the ceiling.
	var marks := 0
	for number: Variant in contracts:
		var completed := int(number)
		marks += VaultGame.prime_marks_entitled_for(completed, charter) - VaultGame.prime_marks_entitled_for(completed - 1, charter)
	if marks > 0:
		line += " · +%d Prime mark%s" % [marks, "" if marks == 1 else "s"]
	return line


static func _signed(value: int) -> String:
	return "+%d" % value if value >= 0 else str(value)


static func _claims_line(claims: Array) -> String:
	# Reserve the omitted count before choosing up to three complete titles.
	for count in range(mini(3, claims.size()), 0, -1):
		var parts: Array[String] = []
		for index in count:
			var claim: Dictionary = claims[index]
			parts.append("%s %s" % [str(claim.title), _signed(int(claim.reward))])
		if claims.size() > count:
			parts.append("+%d more" % (claims.size() - count))
		var line := " · ".join(parts)
		if line.length() <= SUMMARY_LINE_LENGTH or count == 1:
			return line
	return ""


static func _append_line(lines: Array[String], text: String) -> void:
	# Long names or day numbers must also fit without dropping report details.
	while text.length() > SUMMARY_LINE_LENGTH:
		var split := text.rfind(" ", SUMMARY_LINE_LENGTH)
		if split <= 0:
			split = SUMMARY_LINE_LENGTH
		lines.append(text.left(split))
		text = text.substr(split).strip_edges()
	lines.append(text)
