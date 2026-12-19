class_name VaultGame
extends Node2D

signal game_started
signal game_won(survivors: int)
signal game_lost
signal milestone_claimed(id: String, reward: int)
signal away_progress(done: int, total: int, day: int)
signal away_finished(report: Dictionary)

const VaultMilestones := preload("res://scripts/vault_milestones.gd")
# Preloaded like VaultMilestones so a fresh clone resolves it without a class-cache entry.
const VaultAudio := preload("res://scripts/vault_audio.gd")
const VaultAway := preload("res://scripts/vault_away.gd")
const AWAY_KEY := "away"
const SIMULATION_TICK := 0.1
const RIGHT_PANEL_WIDTH := 310.0
const LEGACY_WING_SEED := 0
const MAX_WING_SEED := 0xFFFF
var wing_seed := LEGACY_WING_SEED
# Records + ladder C4: the sublevel this wing runs on (07 base, down to 03). Seed 0 is always 07.
# Saved only below 07, as the additive "sublevel" key, so 07 and legacy saves keep their bytes.
var sublevel := WingRecords.BASE_SUBLEVEL
const SUBLEVEL_SAVE_VERSION := 1
# Meta perks P1: one trade-off perk per wing, unlocked by the first win on a sublevel (derived from
# WingRecords, so records keep their format). "" is NONE: the default, and the only choice for seed 0
# and test runs (records off). The perk is applied once by new_game and saved as an additive key.
const PERK_SAVE_VERSION := 1
const PERK_PROVISIONING := "provisioning"
const PROVISIONING_MEALS := 4
const PROVISIONING_SALVAGE_COST := 8
# Meta perks P3: FLOODLIGHT (power/light) buys a second lit starter Lumen with salvage; it takes the
# core's last spare power but sheds first, so food and air still get power. It does not touch the
# hatch clock or work rates. Ladder QA: v1 (Lumen at HIGH, free) cost idle 05/03 2-3 wins in 6.
# VOLUNTEER (crew/labor) adds one more hand who eats from the stores; outfitting Gil costs 8 salvage.
# Work rates and the hatch clock are untouched. QA: -6 / -2 meals wiped 05 (2/6); -8 salvage keeps 4/6+.
const PERK_FLOODLIGHT := "floodlight"
const FLOODLIGHT_CELL := Vector2i(20, 14)
# The starter's deterministic id (core 1, starter Lumen 2, FLOODLIGHT 3); ids are never reused.
const FLOODLIGHT_BUILDING_ID := 3
const PERK_VOLUNTEER := "volunteer"
const FLOODLIGHT_SALVAGE_COST := 6
const VOLUNTEER_SALVAGE_COST := 8
# Annex blueprints C1/B1: BUNKROOM, earned by a first Annex badge (any record with annex), takes the
# same single slot as the perks: one built Bunk at the start, paid 14 salvage (a Bunk is 8 to build).
const PERK_BUNKROOM := "bunkroom"
const BUNKROOM_CELL := Vector2i(25, 17)
const BUNKROOM_SALVAGE_COST := 14
# B2 GROW NOOK, earned by Annex badges on 2 different sublevels: a Grow Tray blueprint placed at the
# start with its materials on site (the crew still build it), paid with meals. Ladder QA: an unsupplied
# plan hauled the opening salvage away from the Nutrient Station (05: 0/6), so it comes supplied; the
# nook cell sits in the Annex corner, off the recommended-start cells (23,12 blocked the idle start).
const PERK_GROW_NOOK := "grow_nook"
const GROW_NOOK_CELL := Vector2i(26, 17)
const GROW_NOOK_MEALS_COST := 2
const GROW_NOOK_BADGES := 2
# B3 RELAY LUMEN, earned by an Annex badge on a 3-star win (a record with best_stars 3 and annex): one
# built Lumen on a far corner tile of the start room that lights the dig front, at no cost or power load.
# Ladder QA vs NONE: built for 10 salvage
# it lost 1 game on 05 and 2 on 04; for 5 salvage it lost 2 on 03; as a free unbuilt plan it lost 2 on 05.
const PERK_RELAY_LUMEN := "relay_lumen"
const RELAY_LUMEN_CELL := Vector2i(18, 13)
const RELAY_LUMEN_STARS := 3
const PERKS := {
	PERK_PROVISIONING: {"name": "PROVISIONING", "unlock_level": 7, "detail": "+4 meals, -8 salvage"},
	PERK_FLOODLIGHT: {"name": "FLOODLIGHT", "unlock_level": 5, "detail": "+1 lit Lumen (sheds first), -6 salvage"},
	PERK_VOLUNTEER: {"name": "VOLUNTEER", "unlock_level": 3, "detail": "+1 resident, -8 salvage"},
	PERK_BUNKROOM: {"name": "BUNKROOM", "unlock_annex": 1, "detail": "blueprint: +1 Bunk, -14 salvage"},
	PERK_GROW_NOOK: {"name": "GROW NOOK", "unlock_annex": GROW_NOOK_BADGES, "detail": "blueprint: Grow Tray plan, -2 meals"},
	PERK_RELAY_LUMEN: {"name": "RELAY LUMEN", "unlock_annex_stars": RELAY_LUMEN_STARS, "detail": "blueprint: +1 low Lumen, free"},
}
const PERK_ORDER := [PERK_PROVISIONING, PERK_FLOODLIGHT, PERK_VOLUNTEER, PERK_BUNKROOM, PERK_GROW_NOOK, PERK_RELAY_LUMEN]
# The player's choice for the next wings (kept across NEW WING / REPLAY / stepping).
var equipped_perk := ""
# The perk this wing started with ("" = NONE); saved, shown on the outcome.
var wing_perk := ""
# Records + ladder C5: each sublevel below 07 carries one named modifier (not cumulative), applied
# at NEW WING and, for the rule-based ones, restored on LOAD from the saved sublevel.
# Ladder QA: 10, not 15, so the earliest seeded hatch (45 s) still warns after #111's 30 s idle-start
# card (45 - 15 = 30 hid the card for good on the merged game: no bunks, no Air, the crew died).
const EARLY_HATCH_ADVANCE_SECONDS := 10.0
# Ladder QA: 05 starts lean instead of with thin veins (the default digs never reach a vein, so
# THIN VEINS played exactly like 07). 30 of the usual 48 lands 05 between 06 and 04.
const LEAN_STORES_SALVAGE := 30
# Crew size, shared by NEW WING and the LOAD validator: 4, +1 on 03 (Fen), +1 for VOLUNTEER (Gil),
# and LOAD also leaves room for the Annex resident (Eko) that Keep Running can add later.
const BASE_CREW_SIZE := 4
const ANNEX_RESIDENT_ROOM := 1
const SUBLEVEL_MODIFIERS := {
	6: {"name": "EARLY HATCH", "detail": "hatch test 10 s earlier"},
	5: {"name": "LEAN STORES", "detail": "start with 30 salvage"},
	4: {"name": "DARK START", "detail": "starter Lumen unbuilt (5 salvage)"},
	3: {"name": "FIFTH MOUTH", "detail": "a fifth resident to feed"},
}
# Records + ladder: the per-wing sidecar store (scripts/wing_records.gd). Off for seed 0, and off
# whenever the main loop runs a script (tests, QA drivers) unless records_path is injected, so no
# test or tool ever touches the player's user://wing_records.json.
var records_path := ""
var best_path := ""
var _wing_best: WingBest = null
# Transient finish result; never part of a save or checkpoint.
var finish_best := {}
var save_path := SaveLoad.DEFAULT_PATH
# Day recovery uses its own atomic slot, never the player's manual/autosave slot.
var checkpoint_path := SaveLoad.CHECKPOINT_PATH
# The last save_game / day-checkpoint write was refused because its slot holds a newer save.
var save_refused_newer := false
enum WriteOutcome { NONE, OK, FAILED, REFUSED_NEWER }
var _primary_write := WriteOutcome.NONE
var _checkpoint_write := WriteOutcome.NONE
# Protection belongs to the primary slot across wings, until a manual SAVE or LOAD of it succeeds.
var _protect_external_save := false
# Present only during the synchronous SAVE & CHOOSE write.
var _switch_submission := {}
# The verified primary outlives the chooser, including a new wing's Day 1 checkpoint.
var _session_departure := {}
# The win sentence belongs to the finish or a manual retry, not unrelated writes.
var outcome_save_refused := false
var outcome_save_failed := false
const PRIMARY_WARNING := "Progress not saved. Retry with MENU → SAVE."
const CHECKPOINT_WARNING := "Wing saved. Day checkpoint failed."
const NEWER_PRIMARY_WARNING := "Progress not saved. A newer Vault Tycoon save was left untouched."
const NEWER_CHECKPOINT_WARNING := "Wing saved. Day checkpoint needs a newer Vault Tycoon."
const SAVE_RECOVERY := "Autosave working again."
# Suppress repeated failures and refusals alike. Only failures earn recovery feedback.
var _autosave_failure := ""
var _autosave_needs_recovery := false
var _suspend_refused_newer := false
var _pending_save_warning := ""
var _wing_records: WingRecords = null
# Records + ladder C3: this run's record as written at the finish transition, for the outcome
# panel's NEW RECORD mark. Transient: never saved, cleared by NEW WING and LOAD.
var finish_record := {}
const BUILD_KIND_BY_TOOL := {
	"bed": VaultBuilding.Kind.BED,
	"lamp": VaultBuilding.Kind.LAMP,
	"generator": VaultBuilding.Kind.GENERATOR,
	"grow": VaultBuilding.Kind.GROW_TRAY,
	"kitchen": VaultBuilding.Kind.KITCHEN,
	"stockpile": VaultBuilding.Kind.STOCKPILE,
	"air": VaultBuilding.Kind.AIR_RECYCLER,
	"rec": VaultBuilding.Kind.RECREATION_CONSOLE,
	"medical": VaultBuilding.Kind.MEDICAL_BED,
	"reclaim": VaultBuilding.Kind.RECLAIMER,
	"fab": VaultBuilding.Kind.FABRICATOR,
}

const _SNAPSHOT_INT := 0
const _SNAPSHOT_NUMBER := 1
const _SNAPSHOT_BOOL := 2
const _SNAPSHOT_STRING := 3
const _SNAPSHOT_BUILDING_FIELDS := {
	"id": _SNAPSHOT_INT,
	"kind": _SNAPSHOT_INT,
	"complete": _SNAPSHOT_BOOL,
	"delivered": _SNAPSHOT_INT,
	"construction_left": _SNAPSHOT_NUMBER,
	"powered": _SNAPSHOT_BOOL,
	"manually_disabled": _SNAPSHOT_BOOL,
	"is_emergency_core": _SNAPSHOT_BOOL,
	"production_progress": _SNAPSHOT_NUMBER,
}
const _SNAPSHOT_RESIDENT_FIELDS := {
	"id": _SNAPSHOT_INT,
	"name": _SNAPSHOT_STRING,
	"alive": _SNAPSHOT_BOOL,
	"sleeping": _SNAPSHOT_BOOL,
	"bed_id": _SNAPSHOT_INT,
	"recreating": _SNAPSHOT_BOOL,
	"recreation_id": _SNAPSHOT_INT,
	"recreation_sessions": _SNAPSHOT_INT,
	"stress_break_left": _SNAPSHOT_NUMBER,
	"drafted": _SNAPSHOT_BOOL,
}

@onready var map_grid: MapGrid = $MapGrid
@onready var building_root: Node2D = $Buildings
@onready var resident_root: Node2D = $Colonists
@onready var job_system: JobSystem = $JobSystem
@onready var power_grid: PowerGrid = $PowerGrid
@onready var lighting_system: LightingSystem = $LightingSystem
@onready var food_system: FoodSystem = $FoodSystem
@onready var oxygen_system: OxygenSystem = $OxygenSystem
@onready var day_cycle: DayCycle = $DayCycle
@onready var breach_system: BreachSystem = $BreachSystem
@onready var save_load: SaveLoad = $SaveLoad
@onready var world_camera: Camera2D = $Camera2D
@onready var map_view_3d: MapView3D = $MapView3D
@onready var player_orders: PlayerOrders = $PlayerOrders

var buildings: Array[VaultBuilding] = []
var residents: Array[VaultResident] = []
var next_building_id := 1
var active_tool := "select"
var selected_resident_id := -1
var selected_building_id := -1
var selected_breach := false
var simulation_speed := 1
var user_paused := true
var tutorial_open := true
var ended := false
var outcome := "":
	set(value):
		outcome = value
		if day_cycle != null:
			day_cycle.wing_lost = value == "loss"
const DEATH_RECAP_KEY := "death_recap"
const DEATH_RECAP_VERSION := 1
var death_recap := {}
# Presentation-only serials distinguish feedback after an outcome from the last live message.
var _status_message_serial := 0
var _outcome_status_serial := 0
var _contract_done_status_serial := -1
var _breach_or_milestone_serial := -1
var status_message := "Select DIG and mark rock beside the chamber.":
	set(value):
		status_message = value
		_status_message_serial += 1
var status_message_left := 0.0

# Wing orders (QA 2026-10-18c #3, slice 2): post-seal goals whose rewards unlock Mk II fits.
# A claim latches for the wing and is saved, so a reload never pays twice.
const ORDER_FIT_GROW_MK2 := "fit_grow_mk2"
const ORDER_STOCK_MEALS := "stock_meals"
const WING_ORDER_IDS := [ORDER_FIT_GROW_MK2, ORDER_STOCK_MEALS]
const ORDER_STOCK_MEALS_TARGET := 16
var wing_orders_claimed: Array[String] = []
# Post-seal reclamation (QA-d #2): a player-started, finite salvage income after the seal.
const RECLAIM_KEY := "post_seal_reclamation"
# One finite expedition; the existing Dig and rubble-haul jobs pay its labor cost.
const SUPPLY_CACHE_KEY := "day4_supply_cache"
const SUPPLY_CACHE_AT := 3.0 * DayCycle.SECONDS_PER_DAY
const SUPPLY_CACHE_SALVAGE := 6
const SUPPLY_CACHE_MEALS := 2
var supply_cache_enabled := false
var supply_cache_announced := false
var supply_cache_claimed := false
# QA-d #8 idle start: a two-step card for a wing nobody has touched by 30 s. Step 1 queues the standard
# opening (digs, two bunks, Charge Node, Nutrient Station, Grow Tray); step 2 is the Air Recycler.
const IDLE_START_KEY := "idle_start"
# Keep running (north star slice 1): after a win the player may continue the same vault. The win is
# recorded in this additive, versioned key, so the live wing itself is no longer "ended".
const KEEP_RUNNING_KEY := "keep_running"
const KEEP_RUNNING_VERSION := 1
const IDLE_START_VERSION := 1
const IDLE_START_VERSION_STEP3 := 2 # written only while step 3 is pending (stage 2); stage-1 saves stay version 1
const IDLE_START_DELAY := 30.0
const IDLE_START_DIG_COLUMNS := [16, 15, 14, 13, 12]
const IDLE_START_DIG_ROWS := [13, 14, 15, 16, 17]
const IDLE_START_PIECES := [
	[VaultBuilding.Kind.BED, Vector2i(27, 12)],
	[VaultBuilding.Kind.BED, Vector2i(26, 12)],
	[VaultBuilding.Kind.GENERATOR, Vector2i(21, 12)],
	[VaultBuilding.Kind.KITCHEN, Vector2i(22, 12)],
	[VaultBuilding.Kind.GROW_TRAY, Vector2i(23, 12)],
]
const IDLE_START_AIR_CELL := Vector2i(24, 12)
const IDLE_START_BUNK_CELLS := [Vector2i(28, 12), Vector2i(25, 12), Vector2i(28, 13), Vector2i(25, 13), Vector2i(27, 13), Vector2i(26, 13)]
const IDLE_START_BUNK_TARGET := 4
const IDLE_START_PREFS_SECTION := "idle_start"
# Version 2 = the 25 s x 8 schedule. Version 1 saves (30 s x 6, before timing-headroom) still load:
# _rebase_v1_reclamation maps them onto the new grid so a finished v1 wing is not paid again.
const RECLAIM_VERSION := 2
const RECLAIM_VERSION_V1 := 1
const RECLAIM_V1_INTERVAL := 30.0
const RECLAIM_V1_DELIVERIES := 6
const RECLAIM_START_SALVAGE := 18
const RECLAIM_DELIVERY := 18
const RECLAIM_INTERVAL := 25.0
const RECLAIM_DELIVERIES := 8
var reclaim_active := false
# A player tap on the reclaim button pauses reclamation the Cook started (not saved: a load resumes).
var reclaim_paused := false
var keep_running := false
var keep_running_seconds := 0.0
# Frozen at KEEP RUNNING; this wing's own stars only help a later wing.
var charter_marks := 0
# LOAD is read-only. Reconcile historical ranks on the first live simulation tick.
var _record_progress_pending := false
# Legacy paid Annex saves reconcile on LOAD, but their records still wait for a live tick.
var _restoring_keep_running := false
const MILESTONES_KEY := "milestones"
var milestone_claimed_ids: Array[String] = []
var milestone_anniversaries := 0
# Claim feedback is transient; the save records only earned ids and anniversaries.
var milestone_last_claim_text := ""
# Runtime only (never saved): the last claim came after its nominal day, e.g. DAY 20 on Day 23.
var milestone_last_claim_late := false
var milestone_banner_left := 0.0
var _milestone_status: Dictionary = {}
# Annex (north star slice 2): one keep-running project fed with meals above a reserve plus salvage.
const ANNEX_KEY := "annex"
# Cook auto food step ownership survives Save/LOAD: the Cook's blueprint ids (so a Cancel after LOAD
# still vetoes), the vetoed kinds, the once-per-shortage flag and Cook-started reclamation state.
# Written only when the Cook has acted; older saves without it load as before (no ownership).
const COOK_AUTO_KEY := "cook_auto"
const COOK_AUTO_VERSION := 1
const ANNEX_VERSION := 1
const ANNEX_MEALS := 30
const ANNEX_SALVAGE := 150
const ANNEX_TICK := 5.0
const ANNEX_HUNGRY_FOOD := 30.0
const ANNEX_RESERVE_DEFAULT := 8
const ANNEX_RESERVE_MIN := 4
const ANNEX_RESERVE_MAX := 20
const ANNEX_RESERVE_STEP := 2
const ANNEX_TRICKLE_INTERVAL := 20.0
var annex_meals := 0
var annex_salvage := 0
var annex_reserve := ANNEX_RESERVE_DEFAULT
var annex_done := false
var _annex_tick_left := ANNEX_TICK
var _annex_trickle_left := ANNEX_TRICKLE_INTERVAL
# Deep Wing (salvage sink after the Annex): staged crew recruits, each funded like the Annex at one
# meal and one salvage per DEEP_WING_TICK, then a new resident and the Annex's crew kit.
const DEEP_WING_KEY := "deep_wing"
const DEEP_WING_VERSION := 1
const DEEP_WING_TICK := 2.0
const DEEP_WING_SALVAGE_FLOOR := 24
const DEEP_WING_MEALS := [40, 50, 60]
const DEEP_WING_SALVAGE := [240, 360, 540]
const DEEP_WING_NAMES := ["Hale", "Ines", "Jory"]
# Crew audit (board-fit slice): the compact Work Priorities board shows ten rows and its whole summary
# on a 1280x720 screen. 10, not 9: 03+VOLUNTEER starts at 6 plus Eko, so every wing gets three stages.
const DEEP_WING_MAX_CREW := 10
const DEEP_WING_MAX_STAGES := 3
const DEEP_WING_NUMERALS := ["I", "II", "III"]
const DEEP_WING_BEGUN_STATUS := "DEEP WING %s begun: it takes %d salvage and %d meals."
const DEEP_WING_ROOM_STATUS := "DEEP WING %s READY: free %s for its bunk, Grow Tray, Nutrient Station and Charge Node."
const DEEP_WING_AIR_STATUS := "DEEP WING %s READY: needs another powered Air Recycler for %s."
const DEEP_WING_OPEN_STATUS := "DEEP WING %s OPEN: %s moves in. +Bunk, Grow Tray, Nutrient Station, Charge Node."
var deep_wing_stage := 0
var deep_wing_active := false
var deep_wing_meals := 0
var deep_wing_salvage := 0
var _deep_wing_tick_left := DEEP_WING_TICK
var _deep_wing_room_noted := 0
var _deep_wing_air_noted := false
# Salvage contracts (slice 4): after Deep Wing complete, one paid-up-front contract at a time on the
# keep-running clock; each ends in a rank, a +10 mood payday, and ranks 1-4 open a Reclaimer slot.
const CONTRACTS_KEY := "contracts"
const CONTRACTS_VERSION := 1
const CONTRACT_SALVAGE_TABLE := [200, 260, 340, 440, 570, 740, 970, 1250, 1630, 2120]
const CONTRACT_SALVAGE_STEP := 400
const CONTRACT_SALVAGE_CEILING := 6000
const CONTRACT_MEALS := 20
const CONTRACT_SECONDS_TABLE := [240.0, 300.0, 360.0]
const CONTRACT_SALVAGE_FLOOR := 64
const CONTRACT_PAYDAY_MOOD := 10.0
const CONTRACT_SLOT_RANKS := 4
const CONTRACT_MAX_DONE := 999
const CONTRACT_TITLES := ["CONTRACTS OPEN", "SCRAP POST", "SALVAGE DEPOT", "RELAY STATION", "DEEP HUB"]
const CONTRACT_PRIME_TITLE := "VAULT PRIME ★%d"
const CONTRACT_SIGNED_STATUS := "CONTRACT %d signed: %d salvage, %d meals, back in %s."
const CONTRACT_DONE_STATUS := "CONTRACT %d DONE · rank %d %s · payday +10 mood%s"
const CONTRACT_SLOT_SUFFIX := " · +1 Reclaimer slot"
var contracts_done := 0
var contract_active := false
var contract_elapsed := 0.0
var contract_auto := false
# PRIME WORKS (slice 5): ranks 5-13 earn six Prime marks (derived from contracts_done, never stored) to
# spend on two 3-level tracks, plus QUICK TURN steps that shorten contracts by themselves at ranks 7/10/13.
const PRIME_WORKS_KEY := "prime_works"
const PRIME_WORKS_VERSION := 1
const PRIME_TRACK_MAX := 3
const PRIME_MARK_RANKS := [5, 6, 8, 9, 11, 12]
const QUICK_TURN_RANKS := [7, 10, 13]
const QUICK_TURN_SECONDS := [360.0, 300.0, 240.0, 180.0]
const PRIME_BROKER_STEP := 10
const PRIME_COMPLETE_RANK := 13
const PRIME_TRACKS := ["expansion", "broker"]
const PRIME_MARK_SUFFIX := " · +1 Prime mark"
const PRIME_QUICK_TURN_SUFFIX := " · QUICK TURN %s"
const PRIME_EXPANSION_STATUS := "PRIME WORKS: EXPANSION %d · Reclaimer slots %d"
const PRIME_BROKER_STATUS := "PRIME WORKS: BROKER %d · contracts %d%% off"
var prime_expansion := 0
var prime_broker := 0
# FABRICATOR (slice 6): at rank 13 one Fabricator turns 15 spare salvage into 1 part per 30 s; 6 parts
# fit a complete Reclaimer Mk II as Mk III. batch_left > 0 means the batch's 15 salvage is already paid.
const FABRICATOR_KEY := "fabricator"
const FABRICATOR_VERSION := 1
const FABRICATOR_UNLOCK_RANK := 13
const FABRICATOR_CAP := 1
const FABRICATOR_BATCH_SALVAGE := 15
const FABRICATOR_BATCH_SECONDS := 30.0
const FABRICATOR_RESERVE := 64
const FABRICATOR_PARTS_CAP := 12
const RECLAIMER_MK3_PARTS := 6
const RECLAIMER_MK3_SECONDS := VaultBuilding.RECLAIMER_MK3_SECONDS
const RECLAIMER_TIER_MK3 := VaultBuilding.RECLAIMER_TIER_MK3
const FABRICATOR_MK3_STATUS := "Reclaimer Mk III fitted for 6 parts: 1 salvage every 3 s."
var fabricator_parts := 0
var fabricator_batch_left := 0.0
# AUTO-FIT MK III (slice 8): opt-in; drains stored parts into Mk II Reclaimers inside the shared tick.
var fabricator_auto := false
var reclaim_elapsed := 0.0
var reclaim_paid := 0
var idle_start_prefs_path := "user://vault_prefs.cfg"
# VAULT SOUND: [audio] muted lives in the same prefs file; tests inject their own path before add_child().
var audio_prefs_path := VaultAudio.DEFAULT_PREFS_PATH
var vault_audio: VaultAudio
var idle_start_stage := 0 # 0 not taken, 1 start queued (Air pending), 2 Air placed (step 3 waits for the seal), 3 done
var _idle_start_next_id := -1
var _idle_start_floor_count := -1
var _idle_start_dismissed_cache := {}
var _simulation_accumulator := 0.0
var _dragging_camera := false

var away_clock: Callable
var _away_session_start := 0
var _away_paused_at := -1
var _away_running := false
var _away_report: Dictionary = {}
var _away_backup: Dictionary = {}
var _away_meals_before := 0
var _away_salvage_before := 0
var _away_alive_before := 0
# Test-only controls; production uses the time budget, guard and standard cap.
var away_ticks_per_frame := 0
var away_test_disable_guard := false
var away_test_cap_override := 0
# Transient: a test cap override at start never earns overtime; the latch lets one finish settle per replay.
var _away_cap_overridden := false
var _away_finish_armed := false


func _ready() -> void:
	if not away_clock.is_valid():
		away_clock = func() -> int: return floori(Time.get_unix_time_from_system())
	_away_session_start = int(away_clock.call())
	var designed := Vector2i(1280, 720)
	if DisplayServer.window_get_size() != designed:
		DisplayServer.window_set_size(designed)
	map_grid.setup(
		Callable(self, "_has_cancelable_blueprint_at"),
		Callable(self, "_is_reserved_cell"),
		Callable(self, "_is_stockpile_floor"),
	)
	lighting_system.setup(map_grid)
	breach_system.setup(self)
	job_system.setup(self)
	map_grid.tile_changed.connect(_on_map_topology_changed)
	map_grid.rubble_created.connect(_on_rubble_created)
	map_grid.dig_orders_removed.connect(_on_dig_orders_removed)
	food_system.raw_food_produced.connect(_on_raw_food_produced)
	food_system.salvage_reclaimed.connect(_on_salvage_reclaimed)
	day_cycle.day_started.connect(_on_day_started)
	power_grid.brownout_started.connect(_on_power_brownout_started)
	power_grid.brownout_cleared.connect(_on_power_brownout_cleared)
	power_grid.allocation_changed.connect(_on_power_allocation_changed)
	breach_system.warning_started.connect(_on_breach_warning_started)
	breach_system.breach_opened.connect(_on_breach_opened)
	breach_system.breach_sealed.connect(_on_breach_sealed)
	vault_audio = VaultAudio.new()
	vault_audio.name = "VaultAudio"
	add_child(vault_audio)
	vault_audio.setup(self)
	player_orders.setup(self)
	_enable_3d_play_view()
	new_game(true)


func _process(delta: float) -> void:
	if away_active():
		_advance_away_slice()
		return
	_update_camera(delta)
	_sync_3d_play_view(false)
	status_message_left = maxf(0.0, status_message_left - delta)
	if not is_simulation_paused():
		_simulation_accumulator += delta * float(simulation_speed)
		var steps := 0
		while _simulation_accumulator >= SIMULATION_TICK and steps < 40:
			_simulation_step(SIMULATION_TICK)
			_simulation_accumulator -= SIMULATION_TICK
			steps += 1
			if is_simulation_paused():
				_simulation_accumulator = 0.0
				break
	_flush_save_warning()
	player_orders.refresh()


func set_away_clock(c: Callable) -> void:
	away_clock = c
	_away_session_start = _away_now()


func _away_now() -> int:
	# Unreadied test instances have no system clock and cannot earn an absence.
	return int(away_clock.call()) if away_clock.is_valid() else 0


func away_active() -> bool:
	return _away_running


func acknowledge_away(resume: bool) -> void:
	if away_active():
		return
	if resume:
		user_paused = false
	_flush_save_warning()


func _notification(what: int) -> void:
	if away_active():
		return
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			if VaultAway.is_eligible(keep_running, ended, outcome) and _away_paused_at < 0:
				var now := _away_now()
				save_game(false)
				_suspend_refused_newer = _primary_write == WriteOutcome.REFUSED_NEWER
				_away_paused_at = now
		NOTIFICATION_APPLICATION_RESUMED:
			if _away_paused_at >= 0:
				var paused_at := _away_paused_at
				_away_paused_at = -1
				var refused := _suspend_refused_newer
				_suspend_refused_newer = false
				_simulation_accumulator = 0.0
				var seconds := _away_now() - paused_at
				# A replay reports its own settlement, even if it stops immediately.
				var started := start_away_catchup(VaultAway.ticks_for(seconds), seconds)
				if refused and not started:
					_queue_autosave_warning(NEWER_PRIMARY_WARNING)
		NOTIFICATION_WM_CLOSE_REQUEST:
			if VaultAway.is_eligible(keep_running, ended, outcome):
				save_game(false)


# Both runners share the same tick, guard and settlement path. Only hooks compute credit.
func start_away_catchup(ticks: int, away_seconds := 0) -> bool:
	if away_active() or ticks <= 0 or not VaultAway.is_eligible(keep_running, ended, outcome):
		return false
	var cap := away_test_cap_override if away_test_cap_override > 0 else VaultAway.CAP_TICKS
	_away_backup = create_snapshot()
	_away_meals_before = food_system.meals
	_away_salvage_before = food_system.salvage
	_away_alive_before = get_alive_count()
	_away_report = VaultAway.empty_report()
	_away_report.away_seconds = maxi(0, away_seconds)
	_away_report.credited_ticks = mini(ticks, cap)
	_away_report.capped = ticks >= VaultAway.CAP_TICKS or away_seconds > VaultAway.TIER2_END
	_away_report.day_from = keep_running_day()
	_away_cap_overridden = away_test_cap_override > 0
	_away_finish_armed = true
	_away_running = true
	player_orders.show_prime_works(false)
	user_paused = true
	_simulation_accumulator = 0.0
	_dragging_camera = false
	# The boot wing is still drawn under the card until a frame syncs; show the loaded vault from the first slice.
	_sync_3d_play_view(true)
	milestone_claimed.connect(_on_away_milestone_claimed)
	away_progress.emit(0, int(_away_report.credited_ticks), keep_running_day())
	if _away_check_stop():
		_finish_away_catchup()
	return true


func run_away_catchup(ticks: int) -> Dictionary:
	if not start_away_catchup(ticks):
		return VaultAway.empty_report()
	while away_active():
		_run_away_tick()
	return _away_report.duplicate(true)


func _advance_away_slice() -> void:
	if not away_active():
		return
	# Forced budgets never read the clock. The first tick always runs.
	var started := Time.get_ticks_usec() if away_ticks_per_frame <= 0 else 0
	var ran := 0
	while away_active():
		_run_away_tick()
		ran += 1
		if away_ticks_per_frame > 0:
			if ran >= away_ticks_per_frame:
				break
		elif Time.get_ticks_usec() - started >= 14000:
			break


func _run_away_tick() -> void:
	var day_before := keep_running_day()
	_simulation_step(SIMULATION_TICK)
	_away_report.ran_ticks += 1
	if keep_running_day() != day_before:
		away_progress.emit(int(_away_report.ran_ticks), int(_away_report.credited_ticks), keep_running_day())
	if _away_check_stop() or int(_away_report.ran_ticks) >= int(_away_report.credited_ticks):
		_finish_away_catchup()


func _away_check_stop() -> bool:
	var crew: Array[Dictionary] = []
	# Residents lost before the absence are not a replay death.
	var dead := get_alive_count() < _away_alive_before
	for resident: VaultResident in residents:
		if not resident.alive:
			continue
		crew.append({
			"name": resident.resident_name, "alive": true,
			"food": resident.needs.food, "mood": resident.needs.mood,
			"health": resident.needs.health,
		})
	if not away_test_disable_guard and VaultAway.danger(crew, oxygen_system.is_low()) != "":
		var detail := VaultAway.danger_detail(crew, oxygen_system.is_low())
		_away_report.stop = detail.stop
		_away_report.stop_name = detail.stop_name
		_away_report.stop_value = detail.stop_value
	return dead or ended or outcome != "" or str(_away_report.stop) != ""


# The away report counts only Reclaimer deposits made during the replay.
func _on_salvage_reclaimed(_source_cell: Vector2i, amount: int) -> void:
	if _away_running:
		_away_report.reclaimed_salvage += amount


func _on_away_milestone_claimed(id: String, reward: int) -> void:
	_away_report.claims.append({"id": id, "title": VaultMilestones.title_for(id), "reward": reward})
	_away_report.claimed_salvage += reward


func _finish_away_catchup() -> void:
	# Settle once: a duplicate call or a re-entry from the final away_progress signal does nothing.
	if not _away_finish_armed:
		return
	_away_finish_armed = false
	var dead := get_alive_count() < _away_alive_before
	if dead or ended or outcome != "":
		apply_snapshot(_away_backup)
		_away_report.rolled_back = true
		# Reverted rewards and feasts must not appear as gains on the return card.
		_away_report.claims.clear()
		_away_report.claimed_salvage = 0
		_away_report.feasts = 0
		_away_report.reclaimed_salvage = 0
		_away_report.expansion_stage = -1
		_away_report.expansion_meals = 0
		_away_report.annex_salvage = 0
		_away_report.deep_wing_salvage = 0
		_away_report.annex_opened = false
		_away_report.recruits.clear()
		_away_report.contracts.clear()
		_away_report.charter_star = false
		_away_report.fabricator_unlocked_away = false
		_away_report.fabricated_parts = 0
		_away_report.contract_salvage = 0
		_away_report.fabricator_salvage = 0
		_away_report.auto_fitted = 0
		player_orders.show_work_priorities(false)
		player_orders.show_prime_works(false)
		tutorial_open = false
		player_orders.show_briefing(false)
		player_orders.hide_outcome()
	# Overtime is paid before the net figures, so the card's Salvage line includes it, and before any save.
	_pay_away_overtime()
	_away_report.day_to = keep_running_day()
	_away_report.meals_delta = food_system.meals - _away_meals_before
	_away_report.salvage_delta = food_system.salvage - _away_salvage_before
	_away_report.all_steady = true
	var lowest := INF
	for resident: VaultResident in residents:
		if not resident.alive:
			continue
		if resident.needs.mood < lowest:
			lowest = resident.needs.mood
			_away_report.lowest_mood = floori(lowest)
			_away_report.lowest_name = resident.resident_name
		if resident.needs.mood < 70.0:
			_away_report.all_steady = false
	milestone_claimed.disconnect(_on_away_milestone_claimed)
	milestone_banner_left = 0.0
	annex_welcome_left = 0.0
	status_message = ""
	status_message_left = 0.0
	status_message = "WELCOME BACK"
	status_message_left = 4.0
	user_paused = true
	_simulation_accumulator = 0.0
	away_progress.emit(int(_away_report.ran_ticks), int(_away_report.credited_ticks), keep_running_day())
	_away_running = false
	if not bool(_away_report.rolled_back):
		_away_report.charter_star = _record_progress(annex_done)
		_away_report.fabricator_unlocked_away = VaultGame.FABRICATOR_UNLOCK_RANK in _away_report.contracts
	_refresh_milestone_status()
	_save_keep_running_progress()
	_away_backup = {}
	away_finished.emit(_away_report.duplicate(true))


# A clean full replay of a long absence pays its own measured Reclaimer income for hours 3-12. Salvage only.
@warning_ignore("integer_division")
func _pay_away_overtime() -> void:
	var report := _away_report
	if bool(report.rolled_back) or str(report.stop) != "" or _away_cap_overridden:
		return
	if int(report.ran_ticks) != VaultAway.CAP_TICKS or int(report.credited_ticks) != VaultAway.CAP_TICKS:
		return
	var away_seconds := int(report.away_seconds)
	var reclaimed := int(report.reclaimed_salvage)
	if away_seconds <= VaultAway.TIER2_END or reclaimed <= 0:
		return
	var replay_sim := roundi(VaultAway.CAP_TICKS * SIMULATION_TICK)
	var award := reclaimed * VaultAway.overtime_sim_seconds(away_seconds) / replay_sim
	if award <= 0:
		return
	food_system.add_salvage(award)
	report.overtime_seconds = mini(away_seconds, VaultAway.OVERTIME_END) - VaultAway.TIER2_END
	report.overtime_salvage = award


func records_enabled() -> bool:
	return _records_enabled_for(wing_seed)


func _records_enabled_for(seed_value: int) -> bool:
	if seed_value == LEGACY_WING_SEED:
		return false
	if records_path != "":
		return true
	var loop := Engine.get_main_loop()
	return loop != null and loop.get_script() == null


# Records + ladder C6: NEW WING starts on the deepest unlocked sublevel (07 when records are off).
# new_game() itself still defaults to 07.
func start_sublevel_for(seed_value: int) -> int:
	return wing_records().unlocked_sublevel() if _records_enabled_for(seed_value) else WingRecords.BASE_SUBLEVEL


func unlocked_sublevel() -> int:
	return wing_records().unlocked_sublevel() if records_enabled() else WingRecords.BASE_SUBLEVEL


func new_wing() -> void:
	if away_active():
		return
	var rolled := roll_wing_seed()
	new_game(true, rolled, start_sublevel_for(rolled))


func wing_records() -> WingRecords:
	if _wing_records == null:
		_wing_records = WingRecords.new()
	_wing_records.path = records_path if records_path != "" else WingRecords.DEFAULT_PATH
	return _wing_records


func wing_best() -> WingBest:
	if _wing_best == null:
		_wing_best = WingBest.new()
	_wing_best.path = best_path
	if _wing_best.path.is_empty():
		_wing_best.path = records_path.get_base_dir().path_join("wing_best.json") if records_path != "" else WingBest.DEFAULT_PATH
	return _wing_best


func best_enabled() -> bool:
	if not records_enabled():
		return false
	# Root-level injected record filenames would otherwise resolve to the real sidecar.
	# Scripted tests/tools must inject best_path or use a dedicated records directory.
	var loop := Engine.get_main_loop()
	return loop == null or loop.get_script() == null or ProjectSettings.globalize_path(wing_best().path) != ProjectSettings.globalize_path(WingBest.DEFAULT_PATH)


# WING LEDGER: the catalog's own gate. Real LAUNCH boots seed 0, which records_enabled() rejects, so
# this is _records_enabled_for()'s path/test-isolation rule without the seed check. Read-only.
func ledger_enabled() -> bool:
	if records_path != "":
		return true
	var loop := Engine.get_main_loop()
	return loop != null and loop.get_script() == null


# best_enabled()'s isolation rule on the ledger gate: a scripted run that injected only a root-level
# records path never reads the real wing_best.json.
func ledger_best_enabled() -> bool:
	if not ledger_enabled():
		return false
	var loop := Engine.get_main_loop()
	return loop == null or loop.get_script() == null or ProjectSettings.globalize_path(wing_best().path) != ProjectSettings.globalize_path(WingBest.DEFAULT_PATH)


func new_game(show_tutorial := false, start_seed := LEGACY_WING_SEED, start_sublevel := WingRecords.BASE_SUBLEVEL) -> void:
	if away_active():
		return
	var seed_value := clampi(start_seed, LEGACY_WING_SEED, MAX_WING_SEED)
	var level := WingRecords.BASE_SUBLEVEL if seed_value == LEGACY_WING_SEED else clampi(start_sublevel, WingRecords.DEEPEST_SUBLEVEL, WingRecords.BASE_SUBLEVEL)
	player_orders.show_work_priorities(false)
	player_orders.show_prime_works(false)
	for building in buildings:
		building.free()
	for resident in residents:
		resident.free()
	buildings.clear()
	residents.clear()
	next_building_id = 1
	map_grid.new_wing(seed_value)
	job_system.reset()
	_reset_supply_cache(true, seed_value)
	power_grid.reset()
	lighting_system.reset()
	food_system.reset()
	oxygen_system.reset()
	day_cycle.reset()
	wing_seed = seed_value
	sublevel = level
	_apply_sublevel_rules()
	breach_system.reset()
	player_orders.show_wing_id(wing_seed)
	ended = false
	outcome = ""
	death_recap = {}
	player_orders.clear_survival_tips()
	finish_record = {}
	finish_best = {}
	active_tool = "select"
	map_grid.preview_tool = active_tool
	selected_resident_id = -1
	selected_building_id = -1
	selected_breach = false
	_simulation_accumulator = 0.0
	wing_orders_claimed.clear()
	_reset_reclamation()
	_reset_keep_running()
	_reset_cook_auto()
	_spawn_starting_fixture(VaultBuilding.Kind.GENERATOR, Vector2i(24, 15), true)
	# Ladder QA: 04 DARK START with no Lumen at all was 1/6 (mood 0 by 60 s); an unbuilt one is 6/6.
	if sublevel == 4:
		_spawn_starting_blueprint(VaultBuilding.Kind.LAMP, Vector2i(22, 14))
	else:
		_spawn_starting_fixture(VaultBuilding.Kind.LAMP, Vector2i(22, 14), false)
	if sublevel == 5:
		food_system.salvage = LEAN_STORES_SALVAGE
	wing_perk = equipped_perk if equipped_perk in unlocked_perks_for(seed_value) else ""
	_apply_perk_start()
	_spawn_starting_fixture(VaultBuilding.Kind.STOCKPILE, Vector2i(19, 17), false)
	var names := ["Ari", "Bo", "Cyra", "Dax"]
	var cells := [Vector2i(20, 15), Vector2i(21, 16), Vector2i(22, 17), Vector2i(23, 18)]
	var starting_food := [65.0, 72.0, 79.0, 86.0]
	var starting_rest := [55.0, 70.0, 82.0, 94.0]
	var extra_crew := {"Fen": [Vector2i(24, 19), 72.0, 76.0], "Gil": [Vector2i(21, 19), 70.0, 72.0]}
	for extra: String in extra_crew_names(sublevel, wing_perk):
		names.append(extra)
		cells.append(extra_crew[extra][0])
		starting_food.append(extra_crew[extra][1])
		starting_rest.append(extra_crew[extra][2])
	for index in names.size():
		var resident := VaultResident.new()
		resident_root.add_child(resident)
		resident.configure(index + 1, names[index], cells[index], map_grid)
		resident.needs.food = starting_food[index]
		resident.needs.rest = starting_rest[index]
		resident.died.connect(_on_resident_died)
		residents.append(resident)
	crew_traits_version = CREW_TRAITS_V1 if wing_seed != LEGACY_WING_SEED else 0
	apply_crew_traits()
	power_grid.recalculate(buildings)
	refresh_lighting(true)
	oxygen_system.refresh_rates(residents, buildings, false)
	idle_start_stage = 0
	_idle_start_next_id = next_building_id
	_idle_start_floor_count = map_grid.get_floor_cells().size()
	world_camera.position = map_grid.cell_to_world(map_grid.get_chamber_center())
	world_camera.zoom = Vector2.ONE
	_sync_3d_play_view(true)
	tutorial_open = show_tutorial
	user_paused = true
	status_message = "Wing initialized. Stabilize supplies, oxygen, and the pressure hatch."
	status_message_left = 5.0
	player_orders.show_briefing(show_tutorial, show_tutorial)
	player_orders.show_breach_warning(
		breach_system.phase == BreachSystem.Phase.WARNING and not breach_system.warning_acknowledged
	)
	player_orders.hide_outcome()
	player_orders.sync_next_label()
	game_started.emit()


func begin_shift() -> void:
	if away_active():
		return
	if ended or outcome == "death":
		return
	# A switch must be able to stay on the chooser if its Day 1 checkpoint fails.
	var switching := player_orders.is_keep_running_switch()
	if switching:
		if not player_orders.can_commit_switch():
			return
		if not _save_day_checkpoint() or _checkpoint_write != WriteOutcome.OK:
			player_orders.switch_checkpoint_failed(_checkpoint_write == WriteOutcome.REFUSED_NEWER)
			return
	tutorial_open = false
	user_paused = false
	player_orders.show_briefing(false)
	status_message = "YOU designate dig/build. THEY auto-claim Dig/Haul/Craft/Cook from defaults (P optional)."
	status_message_left = 10.0
	if not switching and day_cycle.elapsed_seconds == 0.0:
		_save_day_checkpoint()




func _simulation_step(delta_seconds: float) -> void:
	if ended or outcome == "death":
		return
	if _record_progress_pending and keep_running and not _away_running:
		_record_progress_pending = false
		_record_progress(annex_done)
	# Clock restoration can skip day_started, even with a completed Day 7 clock.
	# Reconcile before work; the announcement latch preserves canceled expeditions.
	_reveal_supply_cache()
	power_grid.recalculate(buildings)
	job_system.reconcile_recreation_state()
	# Sample the actual live Next selector before damage can kill its named resident.
	# This runs for manual/headless steps too, independently of UI refreshes.
	player_orders.record_survival_tip(delta_seconds)
	_advance_cook_auto_food(delta_seconds)
	for resident in residents:
		if not resident.alive:
			continue
		var resident_cell := resident.get_cell(map_grid)
		var lit := lighting_system.is_cell_lit(resident_cell)
		var assigned_bed := get_building_by_id(resident.bed_id)
		var in_bed := assigned_bed != null and assigned_bed.complete and resident_cell == assigned_bed.cell
		# A stress break vents, so passive mood loss pauses as in sleep and active Rec.
		resident.advance_needs(
			delta_seconds / DayCycle.SECONDS_PER_DAY,
			lit,
			in_bed,
			job_system.is_actively_recreating(resident) or (resident.stress_break_left > 0.0 and not resident.drafted),
			oxygen_system.is_low(),
		)
		if outcome in ["death", "loss"]:
			return
	_update_dark_alert(delta_seconds)
	var next_elapsed := minf(
		day_cycle.elapsed_seconds + delta_seconds,
		DayCycle.SECONDS_PER_DAY * DayCycle.DAYS_TO_SURVIVE,
	)
	var phase_before_step := breach_system.phase
	var open_boundary := breach_system.get_open_at()
	var opening_at_step_end := (
		phase_before_step == BreachSystem.Phase.WARNING
		and next_elapsed >= open_boundary
	)
	# Give patch work performed during 79.9-80.0 its complete interval before
	# deciding whether the hatch is still unsealed at the opening boundary.
	var breach_elapsed := open_boundary - 0.000001 if opening_at_step_end else next_elapsed
	breach_system.advance(delta_seconds, breach_elapsed)
	# A hatch that reaches the OPEN boundary at the end of this fixed tick only
	# starts venting on the following tick. This preserves the exact 80-second
	# grace boundary while keeping oxygen loss deterministic.
	oxygen_system.advance(
		delta_seconds,
		residents,
		buildings,
		phase_before_step == BreachSystem.Phase.OPEN,
	)
	if outcome in ["death", "loss"]:
		return
	if get_alive_count() <= 0:
		_finish_loss()
		return
	var warning_paused_this_step := (
		phase_before_step == BreachSystem.Phase.DORMANT
		and breach_system.phase == BreachSystem.Phase.WARNING
		and user_paused
	)
	if warning_paused_this_step:
		day_cycle.advance(delta_seconds)
		return
	job_system.advance(delta_seconds)
	if opening_at_step_end:
		breach_system.advance(0.0, next_elapsed)
	food_system.advance(delta_seconds, buildings)
	power_grid.recalculate(buildings)
	job_system.reconcile_recreation_state()
	oxygen_system.refresh_rates(residents, buildings, breach_system.is_open())
	_advance_reclamation(delta_seconds)
	_check_wing_orders()
	day_cycle.advance(delta_seconds)
	if keep_running:
		_advance_keep_running(delta_seconds)
	elif day_cycle.completed and breach_system.is_sealed() and oxygen_system.is_breathable():
		_finish_win()


func step_simulation(seconds: float) -> void:
	var steps := floori(maxf(0.0, seconds) / SIMULATION_TICK)
	for _index in steps:
		_simulation_step(SIMULATION_TICK)


func is_simulation_paused() -> bool:
	return (
		away_active()
		or user_paused
		or tutorial_open
		or ended
		or outcome == "death"
		or (player_orders != null and player_orders.is_briefing_open())
	)


func toggle_pause() -> void:
	if away_active():
		return
	if tutorial_open or ended or outcome == "death" or player_orders.is_help_open():
		return
	if user_paused and breach_system.phase == BreachSystem.Phase.WARNING and not breach_system.warning_acknowledged:
		acknowledge_breach_warning(true)
		return
	user_paused = not user_paused


func set_speed(speed: int) -> void:
	if away_active():
		return
	if player_orders.is_briefing_open() or outcome == "death":
		return
	simulation_speed = clampi(speed, 1, 3)
	if not tutorial_open and not ended:
		if breach_system.phase == BreachSystem.Phase.WARNING and not breach_system.warning_acknowledged:
			breach_system.warning_acknowledged = true
			player_orders.show_breach_warning(false)
		user_paused = false


func set_tool(tool: String) -> void:
	if away_active():
		return
	# Ended wings have no tool actions; keep outcome guidance or fresh LOAD feedback.
	if ended:
		return
	active_tool = tool if tool in ["select", "dig", "cancel", "bed", "lamp", "generator", "grow", "kitchen", "stockpile", "air", "rec", "medical", "reclaim", "fab", "zone"] else "select"
	if active_tool == "reclaim" and not reclaimer_placeable():
		active_tool = "select"
	if active_tool == "fab" and not fabricator_unlocked():
		active_tool = "select"
	status_message = _tool_help(active_tool)
	status_message_left = 4.0
	map_grid.preview_tool = active_tool
	map_grid.queue_redraw()


func issue_order(cell: Vector2i) -> bool:
	if away_active():
		return false
	if ended or outcome == "death" or tutorial_open or player_orders.is_help_open() or not map_grid.is_inside(cell):
		return false
	if active_tool == "select":
		return _select_at(cell)
	if active_tool == "dig":
		if map_grid.queue_dig(cell):
			job_system.queue_dig(cell)
			status_message = "Excavation queued. A resident with DIG enabled will claim it."
			status_message_left = 3.0
			return true
		if map_grid.is_diggable(cell) and not map_grid.dig_marks.has(cell):
			status_message = "Connect excavation orders to carved floor or an anchored dig chain."
		else:
			status_message = "Dig orders require undesignated rock inside the steel boundary."
		status_message_left = 3.0
		return false
	if active_tool == "zone":
		var painted := map_grid.paint_stockpile(cell)
		status_message = "Stockpile cell painted. Salvage, raw food, and meal haulers prefer reachable zones." if painted else "Zones need empty carved floor; keep fixtures and the hatch clear."
		status_message_left = 3.0
		return painted
	if active_tool == "cancel":
		if map_grid.clear_stockpile(cell):
			status_message = "Stockpile cell cleared. Haulers will choose another destination."
			status_message_left = 3.0
			return true
		if map_grid.cancel_dig(cell):
			status_message = "Excavation order canceled. Any disconnected designations were cleared."
			status_message_left = 2.0
			return true
		var blueprint := get_building_at(cell)
		if blueprint != null and not blueprint.complete:
			_cook_auto_note_cancel(blueprint)
			return _remove_building(blueprint, blueprint.delivered, "Blueprint canceled; delivered salvage refunded.")
		return false
	if BUILD_KIND_BY_TOOL.has(active_tool):
		return place_blueprint(int(BUILD_KIND_BY_TOOL[active_tool]), cell)
	return false


func place_blueprint(kind: int, cell: Vector2i) -> bool:
	if away_active():
		return false
	var placed := _place_blueprint(kind, cell)
	if placed and vault_audio != null:
		vault_audio.blueprint_placed()
	return placed


# The Cook uses the same build path even while player commands are locked.
func _place_blueprint(kind: int, cell: Vector2i) -> bool:
	if cell == BreachSystem.HATCH_CELL:
		status_message = "Keep the marked pressure hatch clear for emergency access."
		status_message_left = 3.0
		return false
	if not map_grid.is_walkable(cell):
		status_message = "Carve this tile before placing a fixture."
		status_message_left = 3.0
		return false
	if get_building_at(cell) != null:
		status_message = "That floor tile is already occupied."
		status_message_left = 3.0
		return false
	if kind == VaultBuilding.Kind.RECLAIMER:
		if not reclaimer_placeable():
			status_message = "Reclaimers open once the vault keeps running after the win."
			status_message_left = 3.0
			return false
		if get_reclaimer_count() >= reclaimer_cap():
			status_message = "The vault holds at most %d Reclaimers (blueprints count)." % reclaimer_cap()
			status_message_left = 3.0
			return false
	if kind == VaultBuilding.Kind.FABRICATOR:
		if not fabricator_unlocked():
			status_message = "The Fabricator opens at contract rank 13."
			status_message_left = 3.0
			return false
		if get_fabricator() != null:
			status_message = "The vault holds one Fabricator (blueprints count)."
			status_message_left = 3.0
			return false
	map_grid.clear_stockpile(cell)
	var building := VaultBuilding.new()
	building_root.add_child(building)
	building.configure(next_building_id, kind as VaultBuilding.Kind, cell)
	next_building_id += 1
	buildings.append(building)
	job_system.queue_building(building)
	status_message = "%s blueprint placed (%d salvage)." % [building.get_display_name(), building.get_cost()]
	status_message_left = 3.0
	return true


func reclaimer_placeable() -> bool:
	return keep_running and not ended


# Reclaimers on the map, unfinished blueprints included (the cap counts both).
func get_reclaimer_count() -> int:
	var count := 0
	for building in buildings:
		if building.kind == VaultBuilding.Kind.RECLAIMER:
			count += 1
	return count


func get_building_at(cell: Vector2i) -> VaultBuilding:
	for building in buildings:
		if building.cell == cell:
			return building
	return null


func get_powered_building_count(kind: int) -> int:
	var count := 0
	for building in buildings:
		if building.complete and building.powered and building.kind == kind:
			count += 1
	return count


func is_air_ready() -> bool:
	return get_powered_building_count(VaultBuilding.Kind.AIR_RECYCLER) > 0


func refresh_lighting(force := false) -> bool:
	return lighting_system.refresh(buildings, force)


func is_resident_lit(resident: VaultResident) -> bool:
	return (
		resident != null
		and resident.alive
		and lighting_system.is_cell_lit(resident.get_cell(map_grid))
	)


# The DARKNESS alert counts a resident only after DARK_ALERT_ONSET s unlit and drops them only
# after DARK_ALERT_RELEASE s lit, so crew crossing a Lumen edge don't flicker it. The HUD D-count
# and the darkness mood penalty still use the live cell every tick.
const DARK_ALERT_ONSET := 2.0
const DARK_ALERT_RELEASE := 6.0


func _update_dark_alert(delta_seconds: float) -> void:
	for resident: VaultResident in residents:
		var dark := resident.alive and not is_resident_lit(resident)
		if dark == resident.dark_alert_flagged:
			resident._dark_alert_dwell = 0.0
			continue
		resident._dark_alert_dwell += delta_seconds
		if resident._dark_alert_dwell >= (DARK_ALERT_ONSET if dark else DARK_ALERT_RELEASE) - 0.0001:
			resident.dark_alert_flagged = dark
			resident._dark_alert_dwell = 0.0


func get_dark_alert_count() -> int:
	var count := 0
	for resident: VaultResident in residents:
		if resident.alive and resident.dark_alert_flagged:
			count += 1
	return count


func get_dark_resident_count() -> int:
	var count := 0
	for resident: VaultResident in residents:
		if resident.alive and not is_resident_lit(resident):
			count += 1
	return count


func toggle_lighting_overlay() -> bool:
	if away_active():
		return false
	var visible := lighting_system.toggle_coverage_overlay()
	status_message = (
		"LIGHT MAP ON: amber cells are lit; shaded floor is dark."
		if visible
		else "LIGHT MAP OFF: darkness remains visible; coverage guides hidden."
	)
	status_message_left = 4.0
	return visible


func toggle_building_enabled(building_id: int) -> bool:
	if away_active():
		return false
	var building := get_building_by_id(building_id)
	if building == null or not building.complete or (not building.is_power_consumer() and building.kind != VaultBuilding.Kind.MEDICAL_BED):
		return false
	building.manually_disabled = not building.manually_disabled
	if building.kind == VaultBuilding.Kind.MEDICAL_BED and building.manually_disabled:
		for resident: VaultResident in residents:
			if resident.medical_bed_id == building_id:
				job_system.release_resident(resident)
	power_grid.recalculate(buildings)
	job_system.reconcile_recreation_state()
	oxygen_system.refresh_rates(residents, buildings, breach_system.is_open())
	var state := "disabled" if building.manually_disabled else "enabled"
	status_message = "%s %s. Power grid recalculated." % [building.get_display_name(), state]
	status_message_left = 4.0
	return true


# Mid-game salvage sink (QA 2026-10-18c #3, slice 1). Unlocked by a sealed hatch; one explicit
# purchase, paid in full from stored salvage, installs instantly and keeps the growth fraction.
# Paid from spendable salvage: stock still owed to queued blueprints is not free (Codex #148
# issuecomment-7014948183), so a fit cannot starve a placed Charge Node or Air Recycler.
func can_upgrade_building(building_id: int) -> bool:
	var building := get_building_by_id(building_id)
	return (
		building != null
		and building.can_take_upgrade()
		and is_upgrade_unlocked(building.kind)
		and not ended
		and breach_system.is_sealed()
		and is_air_ready()
		and food_plan_spendable() >= building.get_upgrade_cost()
	)


func upgrade_building(building_id: int) -> bool:
	if away_active():
		return false
	if not can_upgrade_building(building_id):
		return false
	var building := get_building_by_id(building_id)
	var cost := building.get_upgrade_cost()
	if food_system.take_salvage(cost) != cost:
		return false
	if building.kind == VaultBuilding.Kind.GROW_TRAY:
		var fraction := building.production_progress / building.get_grow_seconds()
		building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
		building.production_progress = fraction * building.get_grow_seconds()
		status_message = "%s fitted for %d salvage: 1 raw every %d s." % [building.get_display_name(), cost, roundi(building.get_grow_seconds())]
		# Latch now: a paused fit followed by a removal must still count.
		_claim_wing_order(ORDER_FIT_GROW_MK2)
	elif building.kind == VaultBuilding.Kind.RECLAIMER:
		var reclaim_fraction := building.production_progress / building.get_reclaim_seconds()
		building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
		building.production_progress = reclaim_fraction * building.get_reclaim_seconds()
		status_message = "%s fitted for %d salvage: 1 salvage every %d s." % [building.get_display_name(), cost, roundi(building.get_reclaim_seconds())]
	else:
		building.upgrade_tier = VaultBuilding.UPGRADE_TIER_MAX
		if building.kind == VaultBuilding.Kind.GENERATOR:
			status_message = "%s fitted for %d salvage: %d power." % [building.get_display_name(), cost, building.get_power_output()]
		else:
			status_message = "%s fitted for %d salvage: same air for %d power." % [building.get_display_name(), cost, building.get_base_power_demand()]
	building.queue_redraw()
	power_grid.recalculate(buildings)
	job_system.reconcile_recreation_state()
	oxygen_system.refresh_rates(residents, buildings, breach_system.is_open())
	status_message_left = 4.0
	return true


# Grow Tray Mk II is open to every sealed wing; Charge Node and Air Recycler Mk II need a wing order.
# Claims from a snapshot whose shape is already validated; a save without the key claims nothing.
func _snapshot_order_claims(snapshot: Dictionary) -> Array:
	var orders: Variant = snapshot.get("wing_orders", {})
	if orders is Dictionary and orders.get("claimed") is Array:
		return orders.claimed
	return []


func is_upgrade_unlocked(kind: int) -> bool:
	match kind:
		VaultBuilding.Kind.GROW_TRAY:
			return true
		VaultBuilding.Kind.GENERATOR:
			return ORDER_FIT_GROW_MK2 in wing_orders_claimed
		VaultBuilding.Kind.AIR_RECYCLER:
			return ORDER_STOCK_MEALS in wing_orders_claimed
		VaultBuilding.Kind.RECLAIMER:
			return true
	return false


func _reset_reclamation() -> void:
	reclaim_active = false
	reclaim_paused = false
	reclaim_elapsed = 0.0
	reclaim_paid = 0


# A v1 save counted 30 s x 6. Complete -> complete under 25 s x 8 (no extra payouts); in progress ->
# keep the deliveries paid and scale the time into the current interval onto the 25 s grid.
func _rebase_v1_reclamation() -> void:
	if reclaim_paid >= RECLAIM_V1_DELIVERIES:
		reclaim_paid = RECLAIM_DELIVERIES
		reclaim_elapsed = maxf(reclaim_elapsed, float(RECLAIM_DELIVERIES) * RECLAIM_INTERVAL)
		return
	var into := clampf(reclaim_elapsed - float(reclaim_paid) * RECLAIM_V1_INTERVAL, 0.0, RECLAIM_V1_INTERVAL)
	reclaim_elapsed = float(reclaim_paid) * RECLAIM_INTERVAL + into * RECLAIM_INTERVAL / RECLAIM_V1_INTERVAL


func can_start_reclamation() -> bool:
	return not ended and breach_system.is_sealed() and not reclaim_active


# One explicit choice: +18 salvage now, then +18 every 25 s of simulation, 8 times (162 in all).
func start_reclamation() -> bool:
	if away_active():
		return false
	return _start_reclamation()


func _start_reclamation() -> bool:
	if not can_start_reclamation():
		return false
	reclaim_active = true
	reclaim_elapsed = 0.0
	reclaim_paid = 0
	food_system.add_salvage(RECLAIM_START_SALVAGE)
	status_message = "Reclamation started: +%d salvage now, +%d every %d s (%d deliveries)." % [RECLAIM_START_SALVAGE, RECLAIM_DELIVERY, roundi(RECLAIM_INTERVAL), RECLAIM_DELIVERIES]
	status_message_left = 4.0
	return true


func reclaim_seconds_to_next() -> float:
	if not reclaim_active or reclaim_paid >= RECLAIM_DELIVERIES:
		return -1.0
	return maxf(0.0, float(reclaim_paid + 1) * RECLAIM_INTERVAL - reclaim_elapsed)


func _advance_reclamation(delta_seconds: float) -> void:
	if not reclaim_active or reclaim_paused or ended or reclaim_paid >= RECLAIM_DELIVERIES:
		return
	reclaim_elapsed += delta_seconds
	while reclaim_paid < RECLAIM_DELIVERIES and reclaim_elapsed >= float(reclaim_paid + 1) * RECLAIM_INTERVAL - 0.0001:
		reclaim_paid += 1
		food_system.add_salvage(RECLAIM_DELIVERY)


# Untouched means: no blueprint ever placed (ids still at the shift start), no dig mark open and no
# rock carved since the wing began. Only a fresh New Wing qualifies; a loaded save never re-offers.
func can_offer_idle_start() -> bool:
	return (
		idle_start_stage == 0
		and not ended
		and _idle_start_next_id > 0
		and day_cycle.elapsed_seconds >= IDLE_START_DELAY
		and breach_system.phase == BreachSystem.Phase.DORMANT
		and next_building_id == _idle_start_next_id
		and map_grid.dig_marks.is_empty()
		and map_grid.get_floor_cells().size() == _idle_start_floor_count
		and not idle_start_dismissed()
	)


# Step 2 stays pending only while the wing has no Air Recycler at all: one placed with [AIR], on any
# cell, as a blueprint or finished, satisfies it (and a reloaded save re-checks the same way).
func idle_start_air_pending() -> bool:
	return idle_start_stage == 1 and not ended and not idle_start_dismissed() and not _idle_start_air_placed()


func _idle_start_air_placed() -> bool:
	for building in buildings:
		if building.kind == VaultBuilding.Kind.AIR_RECYCLER:
			return true
	return false


# Step 3 (QA-e #3): after the seal, one tap starts reclamation and queues 2 bunks. Reconciled from
# the world: a running (or finished) reclamation, or 4+ bunks in any state, already count as done.
func idle_start_bunks_pending() -> bool:
	return (
		idle_start_stage in [1, 2]
		and not ended
		and breach_system.is_sealed()
		and _idle_start_air_placed()
		and not reclaim_active
		and _idle_start_bunk_count() < IDLE_START_BUNK_TARGET
		and not idle_start_dismissed()
	)


func _idle_start_bunk_count() -> int:
	var count := 0
	for building in buildings:
		if building.kind == VaultBuilding.Kind.BED:
			count += 1
	return count


func apply_idle_start_bunks() -> bool:
	if away_active():
		return false
	if not idle_start_bunks_pending():
		return false
	var cells: Array[Vector2i] = []
	for cell: Vector2i in IDLE_START_BUNK_CELLS:
		if cells.size() < 2 and _idle_start_cell_free(cell):
			cells.append(cell)
	if cells.size() < 2:
		status_message = "No room for 2 bunks by the start; place them with [BUNK]."
		status_message_left = 4.0
		return false
	start_reclamation()
	for cell: Vector2i in cells:
		place_blueprint(VaultBuilding.Kind.BED, cell)
	idle_start_stage = 3
	status_message = "Reclamation started and 2 bunks queued: +%d salvage now, +%d every %d s." % [RECLAIM_START_SALVAGE, RECLAIM_DELIVERY, roundi(RECLAIM_INTERVAL)]
	status_message_left = 5.0
	return true


func idle_start_dismissed() -> bool:
	if not _idle_start_dismissed_cache.has(idle_start_prefs_path):
		var prefs := ConfigFile.new()
		_idle_start_dismissed_cache[idle_start_prefs_path] = prefs.load(idle_start_prefs_path) == OK and bool(prefs.get_value(IDLE_START_PREFS_SECTION, "dismissed", false))
	return bool(_idle_start_dismissed_cache[idle_start_prefs_path])


# Dismissal is per profile: the card never comes back, on this wing or any later one.
func dismiss_idle_start() -> void:
	if away_active():
		return
	var prefs := ConfigFile.new()
	prefs.load(idle_start_prefs_path)
	prefs.set_value(IDLE_START_PREFS_SECTION, "dismissed", true)
	prefs.save(idle_start_prefs_path)
	_idle_start_dismissed_cache[idle_start_prefs_path] = true
	idle_start_stage = 0
	status_message = "Idle start dismissed. It will not be offered again."
	status_message_left = 3.0


func _idle_start_cell_free(cell: Vector2i) -> bool:
	return cell != BreachSystem.HATCH_CELL and map_grid.is_walkable(cell) and get_building_at(cell) == null


func apply_idle_start() -> bool:
	if away_active():
		return false
	if not can_offer_idle_start():
		return false
	for piece: Array in IDLE_START_PIECES:
		if not _idle_start_cell_free(piece[1]):
			status_message = "Recommended start blocked at %s; place the opening by hand." % piece[1]
			status_message_left = 4.0
			return false
	for x: int in IDLE_START_DIG_COLUMNS:
		for y: int in IDLE_START_DIG_ROWS:
			if map_grid.queue_dig(Vector2i(x, y)):
				job_system.queue_dig(Vector2i(x, y))
	for piece: Array in IDLE_START_PIECES:
		place_blueprint(int(piece[0]), piece[1])
	idle_start_stage = 1
	status_message = "Recommended start queued: digs, bunks, power and food. Next: an Air Recycler."
	status_message_left = 5.0
	return true


func place_idle_start_air() -> bool:
	if away_active():
		return false
	if not idle_start_air_pending():
		return false
	if not _idle_start_cell_free(IDLE_START_AIR_CELL) or not place_blueprint(VaultBuilding.Kind.AIR_RECYCLER, IDLE_START_AIR_CELL):
		status_message = "Air Recycler spot is taken; place one with [AIR]."
		status_message_left = 4.0
		return false
	idle_start_stage = 2
	return true


func _claim_wing_order(order_id: String) -> void:
	if order_id in WING_ORDER_IDS and not order_id in wing_orders_claimed:
		wing_orders_claimed.append(order_id)


# Orders count only while the hatch is sealed and the wing is live. Stored meals only.
func _check_wing_orders() -> void:
	if ended or not breach_system.is_sealed():
		return
	for building in buildings:
		if building.kind == VaultBuilding.Kind.GROW_TRAY and building.upgrade_tier >= VaultBuilding.UPGRADE_TIER_MAX:
			_claim_wing_order(ORDER_FIT_GROW_MK2)
			break
	if food_system.meals >= ORDER_STOCK_MEALS_TARGET:
		_claim_wing_order(ORDER_STOCK_MEALS)


func deconstruct_building(building_id: int) -> bool:
	if away_active():
		return false
	var building := get_building_by_id(building_id)
	if building == null or not building.complete or building.is_emergency_core:
		return false
	var refund := building.get_deconstruct_refund()
	# A paid, unfinished batch returns its 15 salvage once; stored parts stay (_remove_building clears the batch).
	if building.kind == VaultBuilding.Kind.FABRICATOR and fabricator_batch_left > 0.0:
		refund += FABRICATOR_BATCH_SALVAGE
	return _remove_building(
		building,
		refund,
		"%s deconstructed; %d salvage recovered." % [building.get_display_name(), refund],
	)


func get_building_by_id(building_id: int) -> VaultBuilding:
	for building in buildings:
		if building.building_id == building_id:
			return building
	return null


func get_resident_by_id(resident_id: int) -> VaultResident:
	for resident in residents:
		if resident.resident_id == resident_id:
			return resident
	return null


func toggle_resident_draft(resident_id: int) -> bool:
	if away_active():
		return false
	if tutorial_open or ended or outcome == "death" or player_orders.is_help_open() or player_orders.is_work_priorities_open() or player_orders.is_prime_works_open():
		return false
	if breach_system.phase == BreachSystem.Phase.WARNING and not breach_system.warning_acknowledged:
		return false
	var resident := get_resident_by_id(resident_id)
	if resident == null or not resident.alive:
		return false
	if resident.drafted:
		resident.drafted = false
		resident.clear_manual_move_order()
		resident.clear_forced_order()
		resident.state = "Idle"
		status_message = "%s undrafted; automatic work and self-care resumed." % resident.resident_name
	else:
		job_system.release_resident(resident)
		resident.drafted = true
		resident.sleeping = false
		resident.bed_id = -1
		resident.recreating = false
		resident.recreation_id = -1
		resident.stress_break_left = 0.0
		resident.state = "Drafted"
		status_message = "%s drafted. Right-click reachable carved floor to move; undraft to resume autonomy." % resident.resident_name
	status_message_left = 4.0
	resident.queue_redraw()
	return resident.drafted


func issue_selected_resident_context_order(cell: Vector2i) -> bool:
	if away_active():
		return false
	if ended or outcome == "death" or tutorial_open or player_orders.is_help_open() or player_orders.is_work_priorities_open() or player_orders.is_prime_works_open() or not map_grid.is_inside(cell):
		return false
	var resident := get_resident_by_id(selected_resident_id)
	if resident == null or not resident.alive:
		return false
	if resident.drafted:
		return _issue_drafted_move(resident, cell)
	var result := job_system.force_job_at(resident, cell)
	status_message = str(result.message)
	status_message_left = 4.0
	return bool(result.ok)


func issue_context_order(cell: Vector2i) -> bool:
	return issue_selected_resident_context_order(cell)


func cancel_selected_resident_command() -> bool:
	if away_active():
		return false
	var resident := get_resident_by_id(selected_resident_id)
	if resident == null or not resident.alive:
		return false
	if not resident.drafted and not resident.is_forced_job and resident.current_job_id < 0:
		status_message = "%s has no manual command to cancel." % resident.resident_name
		status_message_left = 3.0
		return false
	var canceled := false
	if resident.drafted:
		if resident.has_manual_move_order():
			resident.clear_manual_move_order()
			canceled = true
	else:
		canceled = job_system.cancel_manual_command(resident)
	status_message = "%s manual command canceled." % resident.resident_name if canceled else "%s has no manual command to cancel." % resident.resident_name
	status_message_left = 3.0
	return canceled


func select_resident(resident_id: int) -> void:
	if away_active():
		return
	selected_resident_id = resident_id
	selected_building_id = -1
	selected_breach = false
	breach_system.queue_redraw()
	for resident in residents:
		resident.selected = resident.resident_id == resident_id
		resident.queue_redraw()


func select_building(building_id: int) -> void:
	if away_active():
		return
	selected_building_id = building_id
	selected_resident_id = -1
	selected_breach = false
	breach_system.queue_redraw()
	for resident in residents:
		resident.selected = false
		resident.queue_redraw()


func set_work_priority(resident_id: int, work_type: String, priority: int) -> bool:
	if away_active():
		return false
	var resident := get_resident_by_id(resident_id)
	if resident == null or not resident.set_work_priority(work_type, priority):
		return false
	if priority == VaultResident.PRIORITY_DISABLED and resident.current_job_id >= 0 and not resident.is_forced_job and not job_system._resident_allows(resident, resident.current_job_type):
		job_system.release_resident(resident)
	status_message = "%s %s priority: %s." % [resident.resident_name, work_type.capitalize(), resident.get_work_priority_label(work_type)]
	status_message_left = 3.0
	return true


func cycle_work_priority(resident_id: int, work_type: String) -> int:
	if away_active():
		return -1
	var resident := get_resident_by_id(resident_id)
	if resident == null or work_type not in VaultResident.WORK_TYPES:
		return -1
	var priority := resident.cycle_work_priority(work_type)
	if priority == VaultResident.PRIORITY_DISABLED and resident.current_job_id >= 0 and not resident.is_forced_job and not job_system._resident_allows(resident, resident.current_job_type):
		job_system.release_resident(resident)
	status_message = "%s %s priority: %s." % [resident.resident_name, work_type.capitalize(), resident.get_work_priority_label(work_type)]
	status_message_left = 3.0
	return priority


func toggle_work(resident_id: int, work_type: String) -> void:
	if away_active():
		return
	var resident := get_resident_by_id(resident_id)
	if resident == null or work_type not in VaultResident.WORK_TYPES:
		return
	var priority := (
		VaultResident.PRIORITY_DISABLED
		if resident.get_work_priority(work_type) != VaultResident.PRIORITY_DISABLED
		else VaultResident.DEFAULT_WORK_PRIORITY
	)
	set_work_priority(resident_id, work_type, priority)


func get_alive_count() -> int:
	var alive_count := 0
	for resident in residents:
		if resident.alive:
			alive_count += 1
	return alive_count


func get_completed_building_count(kind: int, exclude_core := false) -> int:
	var count := 0
	for building in buildings:
		if building.complete and building.kind == kind and (not exclude_core or not building.is_emergency_core):
			count += 1
	return count


func _write_outcome(result: Dictionary) -> WriteOutcome:
	save_refused_newer = bool(result.get("newer", false))
	if save_refused_newer:
		return WriteOutcome.REFUSED_NEWER
	return WriteOutcome.OK if result.ok else WriteOutcome.FAILED


func save_game(show_message := true, path := "") -> bool:
	if away_active():
		return false
	var target := save_path if path == "" else path
	if target == save_path and _protect_external_save and not show_message:
		_primary_write = WriteOutcome.FAILED
		save_refused_newer = false
		return false
	var switching := target == save_path and show_message and not _switch_submission.is_empty()
	var result := save_load.save_snapshot(_switch_submission if switching else create_snapshot(), target)
	var written := _write_outcome(result)
	if target == save_path:
		_primary_write = written
		if written == WriteOutcome.OK:
			_session_departure = {}
			# A departure write is provisional until its primary has been verified.
			_protect_external_save = switching
		# A successful primary retry resolves either primary warning without announcing recovery.
		if show_message or (written == WriteOutcome.OK and _pending_save_warning in [PRIMARY_WARNING, NEWER_PRIMARY_WARNING]):
			_pending_save_warning = ""
		if show_message:
			if written == WriteOutcome.OK and _autosave_failure in [PRIMARY_WARNING, NEWER_PRIMARY_WARNING]:
				_autosave_failure = ""
			if ended and outcome == "win" and written == WriteOutcome.OK:
				outcome_save_refused = false
				outcome_save_failed = false
				player_orders.refresh_win_text(get_alive_count())
	elif target == checkpoint_path:
		_checkpoint_write = written
	if show_message:
		status_message = str(result.message)
		status_message_left = 4.0
	return bool(result.ok)


# The save LOAD would accept, read without touching the running wing: the same file checks as
# load_snapshot and the same shape checks apply_snapshot makes before it restores anything.
# {} when there is no save or LOAD would refuse it.
func peek_save(path := "") -> Dictionary:
	var result := save_load.load_snapshot(save_path if path == "" else path)
	if not bool(result.ok) or not result.get("snapshot") is Dictionary:
		return {}
	var snapshot: Dictionary = result.snapshot
	if not _is_snapshot_shape_valid(snapshot):
		return {}
	for data: Variant in snapshot.residents:
		if data is Dictionary:
			return snapshot
	return {}


# Seconds an ordinary LOAD would count since a Keep Running save.
func peek_away_seconds(snapshot: Dictionary) -> int:
	if not snapshot.has(AWAY_KEY) or not snapshot.has(KEEP_RUNNING_KEY):
		return 0
	# A clock rollback can put this session's departure before the session start.
	if snapshot == _session_departure:
		return 0
	if not VaultAway.is_eligible(true, bool(snapshot.get("ended", false)), str(snapshot.get("outcome", ""))):
		return 0
	var saved_at := int(snapshot[AWAY_KEY].get("saved_at", 0))
	var now := _away_now()
	return now - saved_at if saved_at < _away_session_start and now > saved_at else 0


# Ordinary LOAD can recover a backup or a legacy file. Switching specifically requires
# the primary we just saved, even when one of those fallbacks is identical.
func peek_switch_primary() -> Dictionary:
	var snapshot := peek_save()
	return snapshot if _from_primary(snapshot) else {}


func _from_primary(snapshot: Dictionary) -> bool:
	return not snapshot.is_empty() and save_load._read_snapshot(save_path).get("snapshot", {}) == snapshot


func save_switch_vault() -> Dictionary:
	# Compare against the exact submission, including saved_at. Reading the clock
	# again here could reject a valid write or accept a stale copy.
	var submitted := create_snapshot()
	_switch_submission = submitted
	var saved := save_game(true)
	var written := _primary_write
	_switch_submission = {}
	if not saved or written != WriteOutcome.OK:
		status_message = SaveLoad.NEWER_MESSAGE if written == WriteOutcome.REFUSED_NEWER else "Could not save this vault. Stay here and try again."
		return {}
	var snapshot := peek_switch_primary()
	if (
		not snapshot.has(KEEP_RUNNING_KEY) or snapshot.get("ended", true) or snapshot.get("outcome") != ""
		or _snapshot_wing_seed(snapshot) != wing_seed or _snapshot_sublevel(snapshot) != sublevel
		or float(snapshot[KEEP_RUNNING_KEY].seconds) != keep_running_seconds
		or not _matches_saved_value(submitted, snapshot)
	):
		_protect_external_save = true
		status_message = "Could not verify the save. Your vault is still open."
		status_message_left = 4.0
		return {}
	_session_departure = snapshot.duplicate(true)
	_protect_external_save = false
	return snapshot


# JSON reads integers as floats. Compare leaves directly so SaveLoad's restored
# full-precision floats never go through another decimal conversion.
static func _matches_saved_value(live: Variant, saved: Variant) -> bool:
	if live is int and saved is float:
		return float(live) == saved
	if typeof(live) != typeof(saved):
		return false
	if live is Dictionary:
		if live.size() != saved.size():
			return false
		for key: Variant in live:
			if not saved.has(key) or not _matches_saved_value(live[key], saved[key]):
				return false
		return true
	if live is Array:
		if live.size() != saved.size():
			return false
		for index in live.size():
			if not _matches_saved_value(live[index], saved[index]):
				return false
		return true
	return live == saved


func recover_switch_vault(snapshot: Dictionary) -> bool:
	if away_active() or not apply_snapshot(snapshot):
		return false
	_protect_external_save = true
	tutorial_open = false
	user_paused = true
	player_orders.show_briefing(false)
	status_message = "Vault restored from memory. Disk save untouched. Use MENU → SAVE to resume autosaving."
	status_message_left = 10.0
	return true


func load_game(path := "", expected: Dictionary = {}) -> bool:
	if away_active():
		return false
	var target := save_path if path == "" else path
	var result := save_load.load_snapshot(target)
	status_message = str(result.message)
	status_message_left = 5.0
	if not bool(result.ok):
		return false
	# The file can change between the chooser's peek and LOAD's own read.
	if not expected.is_empty() and (result.snapshot != expected or not _from_primary(result.snapshot)):
		return false
	if not apply_snapshot(result.snapshot):
		status_message = "The save did not contain a valid vault wing."
		return false
	if target == save_path and _protect_external_save and _from_primary(result.snapshot):
		_protect_external_save = false
	if ended:
		# A restored outcome keeps its actions; only failed LOADs need fresh feedback.
		_outcome_status_serial = _status_message_serial
	player_orders.show_work_priorities(false)
	player_orders.show_prime_works(false)
	tutorial_open = false
	user_paused = true
	player_orders.show_briefing(false)
	if ended or outcome == "death":
		player_orders.show_outcome(outcome == "win", get_alive_count())
	else:
		player_orders.hide_outcome()
	var seconds := peek_away_seconds(result.snapshot)
	if seconds > 0:
		start_away_catchup(VaultAway.ticks_for(seconds), seconds)
	return true


# Post-seal reclamation: an additive, versioned key, written only once the player started it.
func create_snapshot() -> Dictionary:
	var snapshot := _create_base_snapshot()
	if supply_cache_enabled:
		snapshot[SUPPLY_CACHE_KEY] = {
			"version": 1,
			"position": [map_grid.supply_cache_cell.x, map_grid.supply_cache_cell.y],
			"announced": supply_cache_announced,
			"claimed": supply_cache_claimed,
		}
	if not death_recap.is_empty():
		snapshot[DEATH_RECAP_KEY] = death_recap.duplicate(true)
	if reclaim_active:
		snapshot[RECLAIM_KEY] = {"version": RECLAIM_VERSION, "elapsed": reclaim_elapsed, "paid": reclaim_paid}
	if idle_start_stage == 1:
		snapshot[IDLE_START_KEY] = {"version": IDLE_START_VERSION, "stage": idle_start_stage}
	elif idle_start_stage == 2:
		snapshot[IDLE_START_KEY] = {"version": IDLE_START_VERSION_STEP3, "stage": idle_start_stage}
	if keep_running:
		if not ended and outcome == "":
			snapshot[AWAY_KEY] = {"version": VaultAway.SAVE_VERSION, "saved_at": _away_now()}
		snapshot[KEEP_RUNNING_KEY] = {"version": KEEP_RUNNING_VERSION, "seconds": keep_running_seconds}
		if charter_marks > 0:
			snapshot[KEEP_RUNNING_KEY]["charter"] = charter_marks
		snapshot[ANNEX_KEY] = {
			"version": ANNEX_VERSION,
			"meals": annex_meals,
			"salvage": annex_salvage,
			"reserve": annex_reserve,
			"done": annex_done,
		}
		if deep_wing_stage > 0 or deep_wing_active:
			snapshot[DEEP_WING_KEY] = {
				"version": DEEP_WING_VERSION,
				"stage": deep_wing_stage,
				"active": deep_wing_active,
				"meals": deep_wing_meals,
				"salvage": deep_wing_salvage,
			}
		if contracts_done > 0 or contract_active or contract_auto:
			snapshot[CONTRACTS_KEY] = {
				"version": CONTRACTS_VERSION,
				"done": contracts_done,
				"active": contract_active,
				"elapsed": _contract_elapsed_tenths() if contract_active else 0,
				"auto": contract_auto,
			}
		if prime_expansion > 0 or prime_broker > 0:
			snapshot[PRIME_WORKS_KEY] = {
				"version": PRIME_WORKS_VERSION,
				"expansion": prime_expansion,
				"broker": prime_broker,
			}
		if fabricator_parts > 0 or fabricator_batch_left > 0.0 or fabricator_auto:
			snapshot[FABRICATOR_KEY] = {
				"version": FABRICATOR_VERSION,
				"parts": fabricator_parts,
				"batch_left_tenths": _fabricator_batch_tenths(),
			}
			# Sparse: only an ON preference adds the key, so default-off saves keep the 3-key form.
			if fabricator_auto:
				snapshot[FABRICATOR_KEY]["auto"] = true
		if not milestone_claimed_ids.is_empty() or milestone_anniversaries > 0:
			snapshot[MILESTONES_KEY] = {
				"version": 1,
				"claimed": milestone_claimed_ids.duplicate(),
				"anniversaries": milestone_anniversaries,
			}
	var cook_state := _cook_auto_snapshot()
	if not cook_state.is_empty():
		snapshot[COOK_AUTO_KEY] = cook_state
	return snapshot


func _create_base_snapshot() -> Dictionary:
	var building_data: Array = []
	for building in buildings:
		building_data.append(building.serialize())
	var resident_data: Array = []
	for resident in residents:
		resident_data.append(resident.serialize())
	var snapshot := {
		"map": map_grid.serialize(),
		"buildings": building_data,
		"residents": resident_data,
		"food": food_system.serialize(),
		"oxygen": oxygen_system.serialize(),
		"day": day_cycle.serialize(),
		"breach": breach_system.serialize(),
		"wing_orders": {"claimed": wing_orders_claimed.duplicate()},
		"jobs": job_system.serialize(),
		"next_building_id": next_building_id,
		"camera": [world_camera.position.x, world_camera.position.y, world_camera.zoom.x],
		"ended": ended,
		"outcome": outcome,
		"wing_seed": wing_seed,
	}
	# Wing-seed slice 2: additive, written only for a seeded layout, so legacy saves keep their bytes.
	if map_grid.layout_seed != LEGACY_WING_SEED:
		snapshot["map_layout"] = MAP_LAYOUT_SEEDED
	# Wing-seed slice 3: additive marker; traits themselves are derived from seed + resident id.
	if crew_traits_version == CREW_TRAITS_V1:
		snapshot["crew_traits"] = CREW_TRAITS_V1
	# Records + ladder C4: additive, written only below 07.
	if sublevel != WingRecords.BASE_SUBLEVEL:
		snapshot["sublevel"] = {"version": SUBLEVEL_SAVE_VERSION, "level": sublevel}
	# Meta perks P1: additive, written only when the wing started with a perk.
	if wing_perk != "":
		snapshot["perk"] = {"version": PERK_SAVE_VERSION, "id": wing_perk}
	return snapshot


func apply_snapshot(snapshot: Dictionary) -> bool:
	if not _is_snapshot_shape_valid(snapshot):
		return false
	_reset_supply_cache(snapshot.has(SUPPLY_CACHE_KEY), _snapshot_wing_seed(snapshot))
	if supply_cache_enabled:
		var cache_position: Array = snapshot[SUPPLY_CACHE_KEY].position
		map_grid.supply_cache_cell = Vector2i(int(cache_position[0]), int(cache_position[1]))
		supply_cache_announced = snapshot[SUPPLY_CACHE_KEY].announced
		supply_cache_claimed = snapshot[SUPPLY_CACHE_KEY].claimed
		map_grid.supply_cache_open = supply_cache_announced
		map_grid.supply_cache_visible = supply_cache_announced and not supply_cache_claimed
	if not map_grid.deserialize(snapshot.map):
		return false
	lighting_system.reset()
	for building in buildings:
		building.free()
	for resident in residents:
		resident.free()
	buildings.clear()
	residents.clear()
	for data: Variant in snapshot.buildings:
		if not data is Dictionary:
			continue
		var building := VaultBuilding.new()
		building_root.add_child(building)
		building.deserialize(data)
		buildings.append(building)
	for data: Variant in snapshot.residents:
		if not data is Dictionary:
			continue
		var resident := VaultResident.new()
		resident_root.add_child(resident)
		resident.deserialize(data)
		resident.died.connect(_on_resident_died)
		residents.append(resident)
	if residents.is_empty():
		return false
	food_system.deserialize(snapshot.get("food", {}))
	oxygen_system.deserialize(snapshot.get("oxygen", {}))
	day_cycle.deserialize(snapshot.get("day", {}))
	wing_seed = _snapshot_wing_seed(snapshot)
	sublevel = _snapshot_sublevel(snapshot)
	# LOAD restores which perk the wing started with; its start is in the saved stores, never re-granted.
	wing_perk = str(snapshot.perk.id) if snapshot.get("perk") is Dictionary else ""
	map_grid.apply_layout_seed(wing_seed if int(snapshot.get("map_layout", 0)) == MAP_LAYOUT_SEEDED else LEGACY_WING_SEED)
	_apply_sublevel_rules()
	player_orders.show_wing_id(wing_seed)
	crew_traits_version = CREW_TRAITS_V1 if wing_seed != LEGACY_WING_SEED and int(snapshot.get("crew_traits", 0)) == CREW_TRAITS_V1 else 0
	apply_crew_traits()
	breach_system.deserialize(snapshot.get("breach", {}), day_cycle.elapsed_seconds)
	next_building_id = int(snapshot.get("next_building_id", 1))
	wing_orders_claimed.clear()
	for order_id: Variant in _snapshot_order_claims(snapshot):
		wing_orders_claimed.append(str(order_id))
	_reset_reclamation()
	if snapshot.has(RECLAIM_KEY):
		reclaim_active = true
		reclaim_elapsed = float(snapshot[RECLAIM_KEY].elapsed)
		reclaim_paid = int(snapshot[RECLAIM_KEY].paid)
		if int(snapshot[RECLAIM_KEY].version) == RECLAIM_VERSION_V1:
			_rebase_v1_reclamation()
	idle_start_stage = int(snapshot[IDLE_START_KEY].stage) if snapshot.has(IDLE_START_KEY) else 0
	_reset_keep_running()
	_reset_cook_auto()
	if snapshot.has(COOK_AUTO_KEY):
		_restore_cook_auto(snapshot[COOK_AUTO_KEY])
	if snapshot.has(KEEP_RUNNING_KEY):
		keep_running = true
		keep_running_seconds = float(snapshot[KEEP_RUNNING_KEY].seconds)
		charter_marks = int(snapshot[KEEP_RUNNING_KEY].get("charter", 0))
		_record_progress_pending = true
		_restoring_keep_running = true
		if snapshot.has(ANNEX_KEY):
			var annex: Dictionary = snapshot[ANNEX_KEY]
			annex_meals = int(annex.meals)
			annex_salvage = int(annex.salvage)
			annex_reserve = int(annex.reserve)
			annex_done = bool(annex.done)
		if snapshot.has(MILESTONES_KEY):
			var milestones: Dictionary = snapshot[MILESTONES_KEY]
			milestone_claimed_ids.assign(milestones.claimed)
			milestone_anniversaries = mini(int(milestones.anniversaries), VaultMilestones.MAX_ANNIVERSARIES)
		_reconcile_annex()
		if snapshot.has(DEEP_WING_KEY):
			var deep: Dictionary = snapshot[DEEP_WING_KEY]
			deep_wing_stage = int(deep.stage)
			deep_wing_active = bool(deep.active)
			deep_wing_meals = int(deep.meals)
			deep_wing_salvage = int(deep.salvage)
			_deep_wing_tick_left = DEEP_WING_TICK
			# `ended` is restored below: read the incoming value so a lost save never pays out on LOAD.
			if not bool(snapshot.get("ended", false)):
				_reconcile_deep_wing()
		# Contracts restore as saved: LOAD never charges, pays out or auto-signs (the next tick may).
		if snapshot.has(CONTRACTS_KEY):
			var contracts: Dictionary = snapshot[CONTRACTS_KEY]
			contracts_done = int(contracts.done)
			contract_active = bool(contracts.active)
			contract_elapsed = float(int(contracts.elapsed)) / 10.0
			contract_auto = bool(contracts.auto)
		# PRIME WORKS levels restore as saved; LOAD never buys (marks derive from the restored rank).
		if snapshot.has(PRIME_WORKS_KEY):
			var prime: Dictionary = snapshot[PRIME_WORKS_KEY]
			prime_expansion = int(prime.expansion)
			prime_broker = int(prime.broker)
		# FABRICATOR restores as saved: LOAD never charges, produces or fits.
		if snapshot.has(FABRICATOR_KEY):
			var fab: Dictionary = snapshot[FABRICATOR_KEY]
			fabricator_parts = int(fab.parts)
			fabricator_batch_left = float(int(fab.batch_left_tenths)) / 10.0
			fabricator_auto = bool(fab.get("auto", false))
		_restoring_keep_running = false
	_sync_fabricator_glow()
	_idle_start_next_id = -1
	_idle_start_floor_count = -1
	ended = bool(snapshot.get("ended", false))
	outcome = str(snapshot.get("outcome", ""))
	death_recap = snapshot.get(DEATH_RECAP_KEY, {}).duplicate(true)
	if not death_recap.is_empty():
		# JSON parses numbers as floats; restore the recap's integer schema just
		# as the resident/building deserializers restore their integer fields.
		death_recap["version"] = int(death_recap.version)
		death_recap["resident_id"] = int(death_recap.resident_id)
		if death_recap.has("elapsed_seconds"):
			death_recap["elapsed_seconds"] = float(death_recap.elapsed_seconds)
	player_orders.clear_survival_tips()
	finish_record = {}
	finish_best = {}
	var camera_data: Array = snapshot.get("camera", [])
	if camera_data.size() >= 3:
		world_camera.position = Vector2(float(camera_data[0]), float(camera_data[1]))
		world_camera.zoom = Vector2.ONE * clampf(float(camera_data[2]), 0.75, 1.8)
	power_grid.reset()
	_mark_floodlight()
	power_grid.recalculate(buildings)
	refresh_lighting(true)
	job_system.rebuild_from_state(snapshot.get("jobs", {}))
	job_system.restore_manual_orders()
	job_system.reconcile_recreation_state()
	for resident in residents:
		resident.restore_hatch_continuation()
	oxygen_system.refresh_rates(residents, buildings, breach_system.is_open())
	# short_of_air is derived, not saved: rebuild it so a paused load shows the right work speed.
	var thin_air := oxygen_system.is_low()
	for resident in residents:
		resident.short_of_air = thin_air and resident.alive
	selected_resident_id = -1
	selected_building_id = -1
	selected_breach = false
	breach_system.queue_redraw()
	active_tool = "select"
	map_grid.preview_tool = active_tool
	_simulation_accumulator = 0.0
	_refresh_milestone_status()
	player_orders.show_breach_warning(
		breach_system.phase == BreachSystem.Phase.WARNING and not breach_system.warning_acknowledged
	)
	if ended or outcome == "death":
		user_paused = true
		if outcome == "win":
			player_orders.show_outcome(true, get_alive_count())
		else:
			player_orders.show_outcome(false, get_alive_count())
	else:
		player_orders.hide_outcome()
	return true


# Wing seed (QA 2026-10-18c #2, slice 1). Additive snapshot key: a save without it is the legacy wing.
const MAP_LAYOUT_SEEDED := 1
const CREW_TRAITS_V1 := 1
var crew_traits_version := 0


# Gives every resident its seeded trait (or none): new games, and loads after the seed is known.
func apply_crew_traits() -> void:
	var crew := VaultResident.crew_traits_for_seed(wing_seed if crew_traits_version == CREW_TRAITS_V1 else LEGACY_WING_SEED)
	for resident: VaultResident in residents:
		var slot := resident.resident_id - 1
		resident.set_trait(crew[slot] if slot >= 0 and slot < crew.size() else "")


func _snapshot_wing_seed(snapshot: Dictionary) -> int:
	return int(snapshot.get("wing_seed", LEGACY_WING_SEED))


static func sublevel_modifier(level: int) -> Dictionary:
	return SUBLEVEL_MODIFIERS.get(level, {})


# The hatch warning time for a wing: 06 EARLY HATCH moves it 10 s earlier (the 20 s grace is kept).
static func warning_at_for(seed_value: int, level: int) -> float:
	var warn := BreachSystem.warning_at_for_seed(seed_value)
	if seed_value != LEGACY_WING_SEED and level == 6:
		warn -= EARLY_HATCH_ADVANCE_SECONDS
	return warn


func _apply_sublevel_rules() -> void:
	breach_system.warning_at = warning_at_for(wing_seed, sublevel)


# Meta perks P1: the perks the player has unlocked, in display order. Empty when records are off
# (seed 0, tests), so those wings always start on NONE.
func unlocked_perks() -> Array:
	return unlocked_perks_for(wing_seed)


func unlocked_perks_for(seed_value: int) -> Array:
	var unlocked := []
	if not _records_enabled_for(seed_value):
		return unlocked
	var store := wing_records()
	for id: String in PERK_ORDER:
		var perk: Dictionary = PERKS[id]
		if perk.has("unlock_annex_stars"):
			if store.has_annex_badge_with_stars(int(perk.unlock_annex_stars)):
				unlocked.append(id)
		elif store.annex_badge_sublevels() >= int(perk.unlock_annex) if perk.has("unlock_annex") else store.has_win_on(int(perk.unlock_level)):
			unlocked.append(id)
	return unlocked


static func perk_name(id: String) -> String:
	return str(PERKS[id].name) if PERKS.has(id) else "NONE"


func _apply_perk_start() -> void:
	match wing_perk:
		PERK_PROVISIONING:
			food_system.meals += PROVISIONING_MEALS
			food_system.salvage = maxi(0, food_system.salvage - PROVISIONING_SALVAGE_COST)
		PERK_FLOODLIGHT:
			_spawn_starting_fixture(VaultBuilding.Kind.LAMP, FLOODLIGHT_CELL, false)
			food_system.salvage = maxi(0, food_system.salvage - FLOODLIGHT_SALVAGE_COST)
		PERK_VOLUNTEER:
			food_system.salvage = maxi(0, food_system.salvage - VOLUNTEER_SALVAGE_COST)
		PERK_BUNKROOM:
			_spawn_starting_fixture(VaultBuilding.Kind.BED, BUNKROOM_CELL, false)
			food_system.salvage = maxi(0, food_system.salvage - BUNKROOM_SALVAGE_COST)
		PERK_GROW_NOOK:
			_spawn_starting_blueprint(VaultBuilding.Kind.GROW_TRAY, GROW_NOOK_CELL, true)
			food_system.meals = maxi(0, food_system.meals - GROW_NOOK_MEALS_COST)
		PERK_RELAY_LUMEN:
			_spawn_starting_fixture(VaultBuilding.Kind.LAMP, RELAY_LUMEN_CELL, false)
	_mark_floodlight()


# Perk Lumen flags are re-derived on NEW WING and LOAD. Only RELAY LUMEN is self-powered;
# FLOODLIGHT still sheds first. Match id and cell so a replacement Lumen keeps normal demand/priority.
func _mark_floodlight() -> void:
	var cell := FLOODLIGHT_CELL if wing_perk == PERK_FLOODLIGHT else RELAY_LUMEN_CELL
	for building: VaultBuilding in buildings:
		building.shed_first = wing_perk in [PERK_FLOODLIGHT, PERK_RELAY_LUMEN] and building.building_id == FLOODLIGHT_BUILDING_ID and building.kind == VaultBuilding.Kind.LAMP and building.cell == cell
		building.self_powered = wing_perk == PERK_RELAY_LUMEN and building.shed_first
		if building.self_powered:
			# Older saves could disable this Lumen while it was still a grid consumer.
			building.manually_disabled = false


# Only {"version": 1, "id": <known perk>} on a seeded wing; NONE is never written.
func _is_perk_data_valid(data: Variant, seed_value: int) -> bool:
	if not data is Dictionary or (data as Dictionary).size() != 2 or seed_value == LEGACY_WING_SEED:
		return false
	return _is_integer_in_range(data.get("version"), PERK_SAVE_VERSION, PERK_SAVE_VERSION) and typeof(data.get("id")) == TYPE_STRING and PERKS.has(data.id)


# The residents a wing adds to the base four: Fen on 03, Gil with VOLUNTEER.
static func extra_crew_names(level: int, perk: String) -> Array:
	var extra := []
	if level == 3:
		extra.append("Fen")
	if perk == PERK_VOLUNTEER:
		extra.append("Gil")
	return extra


static func starting_crew_size(level: int, perk: String) -> int:
	return BASE_CREW_SIZE + extra_crew_names(level, perk).size()


# LOAD's cap: the wing's starting crew plus room for the Annex resident.
static func max_crew_size(level: int, perk: String) -> int:
	return starting_crew_size(level, perk) + ANNEX_RESIDENT_ROOM


# LOAD's crew cap: the Annex resident plus one recruit per completed Deep Wing stage.
static func max_crew_with_deep_wing(level: int, perk: String, stage: int) -> int:
	return max_crew_size(level, perk) + stage


static func deep_wing_stages_for(level: int, perk: String) -> int:
	return clampi(DEEP_WING_MAX_CREW - (starting_crew_size(level, perk) + ANNEX_RESIDENT_ROOM), 0, DEEP_WING_MAX_STAGES)


func _snapshot_perk(snapshot: Dictionary) -> String:
	var data: Variant = snapshot.get("perk")
	return str(data.get("id", "")) if data is Dictionary else ""


func _snapshot_sublevel(snapshot: Dictionary) -> int:
	var data: Variant = snapshot.get("sublevel")
	return int(data.level) if data is Dictionary else WingRecords.BASE_SUBLEVEL


# Only {"version": 1, "level": 03..06} on a seeded wing; 07 is never written.
func _is_sublevel_data_valid(data: Variant, seed_value: int) -> bool:
	if not data is Dictionary or (data as Dictionary).size() != 2 or seed_value == LEGACY_WING_SEED:
		return false
	return _is_integer_in_range(data.get("version"), SUBLEVEL_SAVE_VERSION, SUBLEVEL_SAVE_VERSION) and _is_integer_in_range(data.get("level"), WingRecords.DEEPEST_SUBLEVEL, WingRecords.BASE_SUBLEVEL - 1)


# The only entropy in the game: the NEW WING button reads the clock once and hands it to the pure
# pick_wing_seed(). Load, snapshot, simulation and UI refresh never roll.
func roll_wing_seed() -> int:
	return pick_wing_seed(Time.get_ticks_usec() ^ int(Time.get_unix_time_from_system() * 1000.0), wing_seed)


# Pure and bounded: a seed in 1..MAX_WING_SEED whose breach window differs from the current wing's,
# so back-to-back wings always feel different. Eight windows, so the scan ends within 8 steps.
static func pick_wing_seed(entropy: int, current_seed: int) -> int:
	var current_window := BreachSystem.warning_at_for_seed(current_seed)
	var candidate := 1 + BreachSystem.seed_hash(entropy & 0x7FFFFFFF, 2) % MAX_WING_SEED
	for step in MAX_WING_SEED:
		if BreachSystem.warning_at_for_seed(candidate) != current_window:
			return candidate
		candidate = 1 + candidate % MAX_WING_SEED
	return candidate


func _is_snapshot_shape_valid(snapshot: Dictionary) -> bool:
	if not _is_snapshot_schema_valid(snapshot):
		return false
	var map_data: Variant = snapshot.get("map")
	var resident_data: Variant = snapshot.get("residents")
	var building_data: Variant = snapshot.get("buildings")
	var day_data: Variant = snapshot.get("day", {})
	var breach_data: Variant = snapshot.get("breach", {})
	var oxygen_data: Variant = snapshot.get("oxygen", {})
	var jobs_data: Variant = snapshot.get("jobs", {})
	if not map_data is Dictionary or not resident_data is Array or not building_data is Array:
		return false
	if not MapGrid.is_stockpile_data_valid(map_data):
		return false
	if not _is_supply_cache_snapshot_valid(snapshot):
		return false
	if not job_system.is_serialized_food_haul_data_valid(jobs_data, map_data):
		return false
	for entry: Array in map_data.get("stockpile_cells", []):
		var zone_cell := Vector2i(int(entry[0]), int(entry[1]))
		if zone_cell == BreachSystem.HATCH_CELL:
			return false
		for fixture: Variant in building_data:
			if fixture is Dictionary and fixture.get("cell") == entry:
				return false
	if snapshot.has("ended") and typeof(snapshot.ended) != TYPE_BOOL:
		return false
	if snapshot.has("outcome") and typeof(snapshot.outcome) != TYPE_STRING:
		return false
	if snapshot.has("wing_seed") and not _is_integer_in_range(snapshot.wing_seed, LEGACY_WING_SEED, MAX_WING_SEED):
		return false
	# Wing-seed slice 2: a seeded layout is only valid on a seeded wing, and only version 1 exists.
	if snapshot.has("map_layout") and (not _is_integer_in_range(snapshot.map_layout, MAP_LAYOUT_SEEDED, MAP_LAYOUT_SEEDED)):
		return false
	if snapshot.has("crew_traits") and not _is_integer_in_range(snapshot.crew_traits, CREW_TRAITS_V1, CREW_TRAITS_V1):
		return false
	if snapshot.has("sublevel") and not _is_sublevel_data_valid(snapshot.sublevel, _snapshot_wing_seed(snapshot)):
		return false
	if snapshot.has("perk") and not _is_perk_data_valid(snapshot.perk, _snapshot_wing_seed(snapshot)):
		return false
	# A seeded save is always new, so it must carry a real breach state and clock; only the legacy
	# wing may fall back to the historical synthesis.
	if _snapshot_wing_seed(snapshot) != LEGACY_WING_SEED:
		var seeded_breach: Variant = snapshot.get("breach")
		var seeded_day: Variant = snapshot.get("day")
		if not seeded_breach is Dictionary or seeded_breach.is_empty() or not seeded_day is Dictionary:
			return false
		var seeded_elapsed: Variant = seeded_day.get("elapsed_seconds")
		if typeof(seeded_elapsed) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(seeded_elapsed)) or float(seeded_elapsed) < 0.0:
			return false
	if snapshot.has("breach"):
		if not day_data is Dictionary:
			return false
		if not breach_system.is_serialized_data_valid(breach_data, day_data.get("elapsed_seconds"), warning_at_for(_snapshot_wing_seed(snapshot), _snapshot_sublevel(snapshot))):
			return false
	if snapshot.has("oxygen") and not oxygen_system.is_serialized_data_valid(oxygen_data):
		return false
	if resident_data.is_empty() or resident_data.size() > max_crew_with_deep_wing(_snapshot_sublevel(snapshot), _snapshot_perk(snapshot), _snapshot_deep_wing_stage(snapshot)):
		return false
	var saved_cells: Variant = map_data.get("cells")
	if not saved_cells is Array or saved_cells.size() != MapGrid.WIDTH * MapGrid.HEIGHT:
		return false
	var living_residents := 0
	for entry: Variant in resident_data:
		if not entry is Dictionary or not entry.get("position") is Array or not ResidentNeeds.is_serialized_data_valid(entry.get("needs")):
			return false
		if not VaultResident.is_serialized_work_data_valid(entry):
			return false
		if not _is_serialized_manual_control_semantically_valid(entry, map_data, building_data, jobs_data, breach_data):
			return false
		if entry.position.size() < 2:
			return false
		if entry.has("recreating") and typeof(entry.recreating) != TYPE_BOOL:
			return false
		if entry.has("recreation_id") and not _is_integer_in_range(entry.recreation_id, -1, 2_147_483_647):
			return false
		if entry.has("recreation_sessions") and not _is_integer_in_range(entry.recreation_sessions, 0, 2_147_483_647):
			return false
		if bool(entry.get("recreating", false)):
			if not bool(entry.get("alive", true)) or int(entry.get("recreation_id", -1)) <= 0 or bool(entry.get("sleeping", false)):
				return false
		if bool(entry.get("alive", true)):
			living_residents += 1
	if snapshot.has(RECLAIM_KEY):
		var reclaim: Variant = snapshot[RECLAIM_KEY]
		if not reclaim is Dictionary or not _is_integer_in_range(reclaim.get("version"), RECLAIM_VERSION_V1, RECLAIM_VERSION):
			return false
		var max_paid := RECLAIM_V1_DELIVERIES if int(reclaim.version) == RECLAIM_VERSION_V1 else RECLAIM_DELIVERIES
		if not _is_integer_in_range(reclaim.get("paid"), 0, max_paid):
			return false
		var elapsed: Variant = reclaim.get("elapsed")
		if typeof(elapsed) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(elapsed)) or float(elapsed) < 0.0:
			return false
	if snapshot.has(IDLE_START_KEY):
		var idle_start: Variant = snapshot[IDLE_START_KEY]
		if not idle_start is Dictionary or not _is_integer_in_range(idle_start.get("version"), IDLE_START_VERSION, IDLE_START_VERSION_STEP3):
			return false
		# Version 1 carries stage 1 only; version 2 adds stage 2 (step 3 pending).
		var max_stage := 1 if int(idle_start.version) == IDLE_START_VERSION else 2
		if not _is_integer_in_range(idle_start.get("stage"), 1, max_stage):
			return false
	if snapshot.has(KEEP_RUNNING_KEY):
		var kr: Variant = snapshot[KEEP_RUNNING_KEY]
		if not kr is Dictionary or not _is_integer_in_range(kr.get("version"), KEEP_RUNNING_VERSION, KEEP_RUNNING_VERSION):
			return false
		if kr.size() != (3 if kr.has("charter") else 2):
			return false
		if kr.has("charter") and not _is_integer_in_range(kr.charter, 1, WingRecords.CHARTER_MAX):
			return false
		var kr_seconds: Variant = kr.get("seconds")
		if typeof(kr_seconds) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(kr_seconds)) or float(kr_seconds) < 0.0:
			return false
		# Only a won wing keeps running: Day 7 complete, and never a saved "win" panel at the same time.
		if not day_data is Dictionary or typeof(day_data.get("elapsed_seconds")) not in [TYPE_INT, TYPE_FLOAT]:
			return false
		if float(day_data.elapsed_seconds) < DayCycle.SECONDS_PER_DAY * DayCycle.DAYS_TO_SURVIVE:
			return false
		if str(snapshot.get("outcome", "")) == "win":
			return false
	if snapshot.has(ANNEX_KEY):
		var annex: Variant = snapshot[ANNEX_KEY]
		if not snapshot.has(KEEP_RUNNING_KEY) or not annex is Dictionary:
			return false
		if not _is_integer_in_range(annex.get("version"), ANNEX_VERSION, ANNEX_VERSION):
			return false
		if not _is_integer_in_range(annex.get("meals"), 0, ANNEX_MEALS) or not _is_integer_in_range(annex.get("salvage"), 0, ANNEX_SALVAGE):
			return false
		if not _is_integer_in_range(annex.get("reserve"), ANNEX_RESERVE_MIN, ANNEX_RESERVE_MAX) or int(annex.reserve) % ANNEX_RESERVE_STEP != 0:
			return false
		if typeof(annex.get("done")) != TYPE_BOOL:
			return false
		if bool(annex.done) and (int(annex.meals) < ANNEX_MEALS or int(annex.salvage) < ANNEX_SALVAGE):
			return false
	if snapshot.has(DEEP_WING_KEY) and not _valid_deep_wing_snapshot(snapshot):
		return false
	if snapshot.has(CONTRACTS_KEY) and not _valid_contracts_snapshot(snapshot):
		return false
	if snapshot.has(PRIME_WORKS_KEY) and not _valid_prime_works_snapshot(snapshot):
		return false
	if snapshot.has(FABRICATOR_KEY) and not _valid_fabricator_snapshot(snapshot):
		return false
	if snapshot.has(AWAY_KEY):
		if not snapshot.has(KEEP_RUNNING_KEY) or not VaultAway.is_valid_state(snapshot[AWAY_KEY]):
			return false
	if snapshot.has(MILESTONES_KEY):
		var annex: Variant = snapshot.get(ANNEX_KEY)
		if not snapshot.has(KEEP_RUNNING_KEY) or not annex is Dictionary or annex.get("done") != true:
			return false
		var milestones: Variant = snapshot[MILESTONES_KEY]
		if not VaultMilestones.is_valid_state(milestones):
			# Validate against the saved clock before apply_snapshot replaces the live wing.
			var incoming_day := _keep_running_day_at(float(snapshot[KEEP_RUNNING_KEY].seconds))
			if VaultMilestones.recover_overflow_state(milestones, incoming_day).is_empty():
				return false
	if snapshot.has(COOK_AUTO_KEY) and not _valid_cook_auto_snapshot(snapshot[COOK_AUTO_KEY]):
		return false
	if snapshot.has("wing_orders"):
		var orders: Variant = snapshot.wing_orders
		if not orders is Dictionary or not orders.get("claimed") is Array:
			return false
		var seen := {}
		for order_id: Variant in orders.claimed:
			if typeof(order_id) != TYPE_STRING or not order_id in WING_ORDER_IDS or seen.has(order_id):
				return false
			seen[order_id] = true
	var incoming_claims := _snapshot_order_claims(snapshot)
	var reclaimers := 0
	var fabricators := 0
	var incoming_done := _snapshot_contracts_done(snapshot)
	for entry: Variant in building_data:
		if not entry is Dictionary or not entry.get("cell") is Array or entry.cell.size() < 2:
			return false
		if not _is_integer_in_range(entry.get("kind"), VaultBuilding.Kind.BED, VaultBuilding.Kind.FABRICATOR):
			return false
		# One Fabricator (blueprints included), only in a kept-running vault at the INCOMING rank 13.
		if int(entry.kind) == VaultBuilding.Kind.FABRICATOR:
			fabricators += 1
			if not snapshot.has(KEEP_RUNNING_KEY) or incoming_done < FABRICATOR_UNLOCK_RANK or fabricators > FABRICATOR_CAP:
				return false
		# Reclaimers exist only in a kept-running vault, at most the INCOMING save's cap (blueprints included):
		# RECLAIMER_CAP plus one slot per contract rank 1-4 from its validated "contracts" key, plus its
		# validated "prime_works" EXPANSION level.
		if int(entry.kind) == VaultBuilding.Kind.RECLAIMER:
			reclaimers += 1
			if not snapshot.has(KEEP_RUNNING_KEY) or reclaimers > reclaimer_cap_for(_snapshot_contracts_done(snapshot), _snapshot_prime_expansion(snapshot)):
				return false
		if entry.has("manually_disabled") and typeof(entry.manually_disabled) != TYPE_BOOL:
			return false
		if entry.has("upgrade_tier"):
			# Tier 3 (Mk III) only on a complete Reclaimer at the incoming rank 13; every other kind keeps 1..2.
			var tier_max := VaultBuilding.UPGRADE_TIER_MAX
			if int(entry.kind) == VaultBuilding.Kind.RECLAIMER and entry.get("complete") == true and incoming_done >= FABRICATOR_UNLOCK_RANK:
				tier_max = RECLAIMER_TIER_MK3
			if not _is_integer_in_range(entry.upgrade_tier, VaultBuilding.UPGRADE_TIER_BASE, tier_max):
				return false
			if int(entry.upgrade_tier) > VaultBuilding.UPGRADE_TIER_BASE and (
				not int(entry.kind) in VaultBuilding.UPGRADABLE_KINDS or entry.get("complete") != true or entry.get("is_emergency_core", false) == true
			):
				return false
			# A saved Charge Node / Air Recycler Mk II needs its order claimed in the same save.
			if int(entry.upgrade_tier) > VaultBuilding.UPGRADE_TIER_BASE:
				if int(entry.kind) == VaultBuilding.Kind.GENERATOR and not ORDER_FIT_GROW_MK2 in incoming_claims:
					return false
				if int(entry.kind) == VaultBuilding.Kind.AIR_RECYCLER and not ORDER_STOCK_MEALS in incoming_claims:
					return false
	if not job_system.is_serialized_breach_data_valid(jobs_data, breach_data, resident_data):
		return false

	var saved_ended := bool(snapshot.get("ended", false))
	var saved_outcome := str(snapshot.get("outcome", ""))
	if saved_ended != (saved_outcome in ["win", "loss"]):
		return false
	if saved_outcome == "death" and (living_residents <= 0 or not snapshot.has(DEATH_RECAP_KEY)):
		return false
	if snapshot.has(DEATH_RECAP_KEY):
		if saved_outcome not in ["death", "loss"]:
			return false
		var recap: Dictionary = snapshot[DEATH_RECAP_KEY]
		var named_dead_resident := false
		for entry: Dictionary in resident_data:
			if int(entry.get("id", -1)) == int(recap.resident_id) and not bool(entry.get("alive", true)) and str(entry.get("name", "")) == str(recap.name):
				named_dead_resident = true
				break
		if not named_dead_resident:
			return false
	if saved_outcome == "loss" and living_residents > 0:
		return false
	if saved_outcome == "win":
		if living_residents <= 0 or not day_data is Dictionary:
			return false
		var elapsed_value: Variant = day_data.get("elapsed_seconds")
		if typeof(elapsed_value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(elapsed_value)):
			return false
		if float(elapsed_value) < DayCycle.SECONDS_PER_DAY * DayCycle.DAYS_TO_SURVIVE:
			return false
		if snapshot.has("breach") and int(breach_data.phase) != BreachSystem.Phase.SEALED:
			return false
		var saved_oxygen := OxygenSystem.STARTING_OXYGEN
		if snapshot.has("oxygen"):
			saved_oxygen = float(oxygen_data.oxygen)
		if saved_oxygen < OxygenSystem.CRITICAL_OXYGEN_THRESHOLD:
			return false
	return true


# Loading is all-or-nothing: apply_snapshot frees and rebuilds the live wing, so
# every value it or a deserializer reads must have its JSON type checked here.
# Missing optional keys keep loader defaults; entries the loaders skip stay skipped,
# but tuple-list prefixes still need checking for the existing semantic lookups.
func _is_snapshot_schema_valid(snapshot: Dictionary) -> bool:
	var map_data: Variant = snapshot.get("map")
	var building_data: Variant = snapshot.get("buildings")
	var resident_data: Variant = snapshot.get("residents")
	if not map_data is Dictionary or not building_data is Array or not resident_data is Array:
		return false
	for key: String in ["food", "oxygen", "day", "breach", "jobs"]:
		if snapshot.has(key) and not snapshot[key] is Dictionary:
			return false
	if not _snapshot_fields_valid(snapshot, {"next_building_id": _SNAPSHOT_INT, "ended": _SNAPSHOT_BOOL, "outcome": _SNAPSHOT_STRING}):
		return false
	if snapshot.has(DEATH_RECAP_KEY):
		var recap: Variant = snapshot[DEATH_RECAP_KEY]
		if not recap is Dictionary or not _is_integer_in_range(recap.get("version"), DEATH_RECAP_VERSION, DEATH_RECAP_VERSION):
			return false
		if not _is_integer_in_range(recap.get("resident_id"), 1, 2_147_483_647):
			return false
		for key: String in ["name", "cause", "time", "tip"]:
			if not recap.has(key) or typeof(recap[key]) != TYPE_STRING:
				return false
		# Additive in v1: older death recaps have no simulated timestamp.
		if not _snapshot_fields_valid(recap, {"elapsed_seconds": _SNAPSHOT_NUMBER}):
			return false
	if snapshot.has("camera"):
		if not snapshot.camera is Array:
			return false
		if snapshot.camera.size() >= 3 and not _snapshot_entries_valid([snapshot.camera], [_SNAPSHOT_NUMBER, _SNAPSHOT_NUMBER, _SNAPSHOT_NUMBER]):
			return false
	if not _snapshot_fields_valid(snapshot.get("food", {}), {"meals": _SNAPSHOT_INT, "raw_food": _SNAPSHOT_INT, "salvage": _SNAPSHOT_INT}):
		return false
	if not _snapshot_fields_valid(snapshot.get("day", {}), {"elapsed_seconds": _SNAPSHOT_NUMBER, "current_day": _SNAPSHOT_INT, "completed": _SNAPSHOT_BOOL}):
		return false
	var saved_cells: Variant = map_data.get("cells")
	if not saved_cells is Array:
		return false
	for value: Variant in saved_cells:
		if not _is_integer_in_range(value, 0, MapGrid.Tile.size() - 1):
			return false
	if not _snapshot_entries_valid(map_data.get("dig_marks", []), [_SNAPSHOT_INT, _SNAPSHOT_INT, _SNAPSHOT_NUMBER]):
		return false
	var jobs_data: Dictionary = snapshot.get("jobs", {})
	for key: String in ["rubble", "raw_food", "meals", "supplies", "breach_supply", "breach_patch"]:
		if jobs_data.has(key) and not jobs_data[key] is Array:
			return false
	if not _snapshot_entries_valid(jobs_data.get("rubble", []), [_SNAPSHOT_INT, _SNAPSHOT_INT, _SNAPSHOT_INT]):
		return false
	if not _snapshot_entries_valid(jobs_data.get("supplies", []), [_SNAPSHOT_INT, _SNAPSHOT_INT, _SNAPSHOT_INT, _SNAPSHOT_INT, _SNAPSHOT_INT]):
		return false
	for entry: Variant in building_data:
		if not entry is Dictionary or not _snapshot_entries_valid([entry.get("cell")], [_SNAPSHOT_INT, _SNAPSHOT_INT], true):
			return false
		if not _snapshot_fields_valid(entry, _SNAPSHOT_BUILDING_FIELDS):
			return false
	for entry: Variant in resident_data:
		if not entry is Dictionary or not _snapshot_entries_valid([entry.get("position")], [_SNAPSHOT_NUMBER, _SNAPSHOT_NUMBER], true):
			return false
		if not _snapshot_fields_valid(entry, _SNAPSHOT_RESIDENT_FIELDS):
			return false
	return true


func _snapshot_fields_valid(data: Dictionary, fields: Dictionary) -> bool:
	for key: String in fields:
		if data.has(key) and not _snapshot_value_valid(data[key], int(fields[key])):
			return false
	return true


# Each Array entry's leading values must match kinds as far as the entry reaches:
# loaders skip short entries, but semantic lookups still read their prefixes.
# Non-Array entries stay skipped. With required, every entry must be a full Array.
func _snapshot_entries_valid(entries: Variant, kinds: Array, required := false) -> bool:
	if not entries is Array:
		return false
	for entry: Variant in entries:
		if not entry is Array or (required and entry.size() < kinds.size()):
			if required:
				return false
			continue
		for index in mini(entry.size(), kinds.size()):
			if not _snapshot_value_valid(entry[index], int(kinds[index])):
				return false
	return true


func _snapshot_value_valid(value: Variant, kind: int) -> bool:
	match kind:
		_SNAPSHOT_INT:
			return _is_integer_in_range(value, -2_147_483_648, 2_147_483_647)
		_SNAPSHOT_NUMBER:
			return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value))
		_SNAPSHOT_BOOL:
			return typeof(value) == TYPE_BOOL
		_SNAPSHOT_STRING:
			return typeof(value) == TYPE_STRING
	return false


func _is_serialized_manual_control_semantically_valid(
	resident_data: Dictionary,
	map_data: Dictionary,
	building_data: Array,
	jobs_data: Dictionary,
	breach_data: Variant,
) -> bool:
	var saved_cells: Array = map_data.get("cells", [])
	var destination: Array = resident_data.get("manual_destination", [])
	if destination.size() == 2:
		var destination_cell := Vector2i(int(destination[0]), int(destination[1]))
		if int(saved_cells[destination_cell.y * MapGrid.WIDTH + destination_cell.x]) != MapGrid.Tile.FLOOR:
			return false
	var order: Dictionary = resident_data.get("forced_order", {})
	if order.is_empty():
		return true
	var type := int(order.type)
	var target_data: Array = order.target
	var target := Vector2i(int(target_data[0]), int(target_data[1]))
	var building_id := int(order.building_id)
	match type:
		JobSystem.JobType.DIG:
			return building_id == -1 and _serialized_cell_entry_exists(map_data.get("dig_marks", []), target, 0, 1)
		JobSystem.JobType.HAUL_RUBBLE:
			return building_id == -1 and _serialized_cell_entry_exists(jobs_data.get("rubble", []), target, 0, 1)
		JobSystem.JobType.HAUL_RAW_FOOD:
			return building_id == -1 and _serialized_cell_entry_exists(jobs_data.get("raw_food", []), target, 0, 1)
		JobSystem.JobType.HAUL_MEAL:
			return building_id == -1 and _serialized_cell_entry_exists(jobs_data.get("meals", []), target, 0, 1)
		JobSystem.JobType.SUPPLY_BUILD:
			return building_id > 0 and _serialized_supply_entry_exists(jobs_data.get("supplies", []), building_id, target)
		JobSystem.JobType.BUILD:
			var blueprint := _serialized_building_by_id(building_data, building_id)
			if blueprint.is_empty() or bool(blueprint.get("complete", false)) or blueprint.get("cell", []) != target_data:
				return false
			var kind := int(blueprint.get("kind", -1))
			return int(blueprint.get("delivered", 0)) >= int(VaultBuilding.COSTS.get(kind, 2_147_483_647))
		JobSystem.JobType.COOK:
			var kitchen := _serialized_building_by_id(building_data, building_id)
			return (
				not kitchen.is_empty()
				and bool(kitchen.get("complete", false))
				and int(kitchen.get("kind", -1)) == VaultBuilding.Kind.KITCHEN
				and kitchen.get("cell", []) == target_data
			)
		JobSystem.JobType.SUPPLY_BREACH, JobSystem.JobType.PATCH_BREACH:
			if building_id != -1 or target != BreachSystem.HATCH_CELL or not breach_data is Dictionary:
				return false
			var phase := int(breach_data.get("phase", BreachSystem.Phase.DORMANT))
			var delivered := int(breach_data.get("patch_delivered", 0))
			if phase not in [BreachSystem.Phase.WARNING, BreachSystem.Phase.OPEN]:
				return false
			if type == JobSystem.JobType.SUPPLY_BREACH:
				return delivered < BreachSystem.PATCH_COST and not (jobs_data.get("breach_supply", []) as Array).is_empty()
			return delivered >= BreachSystem.PATCH_COST and not (jobs_data.get("breach_patch", []) as Array).is_empty()
	return false


func _serialized_cell_entry_exists(entries: Variant, target: Vector2i, x_index: int, y_index: int) -> bool:
	if not entries is Array:
		return false
	for entry: Variant in entries:
		if entry is Array and entry.size() > maxi(x_index, y_index):
			if int(entry[x_index]) == target.x and int(entry[y_index]) == target.y:
				return true
	return false


func _serialized_supply_entry_exists(entries: Variant, building_id: int, target: Vector2i) -> bool:
	if not entries is Array:
		return false
	for entry: Variant in entries:
		if (
			entry is Array
			and entry.size() >= 3
			and int(entry[0]) == building_id
			and int(entry[1]) == target.x
			and int(entry[2]) == target.y
		):
			return true
	return false


func _serialized_building_by_id(building_data: Array, building_id: int) -> Dictionary:
	for entry: Variant in building_data:
		if entry is Dictionary and int(entry.get("id", -1)) == building_id:
			return entry
	return {}


# Ladder 04 DARK START: the starter Lumen begins as a blueprint the crew supply and build.
func _spawn_starting_blueprint(kind: int, cell: Vector2i, supplied := false) -> void:
	var building := VaultBuilding.new()
	building_root.add_child(building)
	building.configure(next_building_id, kind as VaultBuilding.Kind, cell)
	if supplied:
		building.delivered = building.get_cost()
	next_building_id += 1
	buildings.append(building)
	job_system.queue_building(building)


func _spawn_starting_fixture(kind: int, cell: Vector2i, core: bool) -> void:
	var building := VaultBuilding.new()
	building_root.add_child(building)
	building.configure(next_building_id, kind as VaultBuilding.Kind, cell, true)
	building.is_emergency_core = core
	building.queue_redraw()
	next_building_id += 1
	buildings.append(building)


func _select_at(cell: Vector2i) -> bool:
	if cell == BreachSystem.HATCH_CELL:
		# Version-one saves could legally contain a fixture here. Preserve and
		# keep that fixture selectable; the dedicated focus control still opens
		# the breach inspector.
		var legacy_hatch_building := get_building_at(cell)
		if legacy_hatch_building != null:
			select_building(legacy_hatch_building.building_id)
			return true
	if cell == BreachSystem.HATCH_CELL and breach_system.phase != BreachSystem.Phase.DORMANT:
		selected_resident_id = -1
		selected_building_id = -1
		selected_breach = true
		for resident in residents:
			resident.selected = false
			resident.queue_redraw()
		breach_system.queue_redraw()
		return true
	var building := get_building_at(cell)
	var residents_at_cell: Array[VaultResident] = []
	for resident: VaultResident in residents:
		# The drawn hex, not sim occupancy (which stays put until a step arrives).
		if resident.alive and map_grid.world_to_cell(resident.position) == cell:
			residents_at_cell.append(resident)
	if not residents_at_cell.is_empty():
		for index in residents_at_cell.size():
			if residents_at_cell[index].resident_id != selected_resident_id:
				continue
			if index + 1 < residents_at_cell.size():
				select_resident(residents_at_cell[index + 1].resident_id)
			elif building != null:
				select_building(building.building_id)
			else:
				select_resident(residents_at_cell[0].resident_id)
			return true
		select_resident(residents_at_cell[0].resident_id)
		return true
	if building != null:
		select_building(building.building_id)
		return true
	selected_resident_id = -1
	selected_building_id = -1
	selected_breach = false
	breach_system.queue_redraw()
	for resident in residents:
		resident.selected = false
		resident.queue_redraw()
	return false


func _issue_drafted_move(resident: VaultResident, cell: Vector2i) -> bool:
	if not map_grid.is_walkable(cell):
		status_message = "%s cannot move there; choose carved floor." % resident.resident_name
		status_message_left = 3.0
		return false
	if map_grid.find_path(resident.get_cell(map_grid), cell).is_empty():
		status_message = "%s cannot reach that floor cell." % resident.resident_name
		status_message_left = 3.0
		return false
	job_system.release_resident(resident)
	resident.drafted = true
	resident.set_manual_move_order(cell)
	status_message = "%s manual move set to %d,%d." % [resident.resident_name, cell.x, cell.y]
	status_message_left = 4.0
	return true


func _input(event: InputEvent) -> void:
	# M mutes everywhere: briefing, ledger, breach modal, WELCOME BACK. A held key never repeats it.
	if (
		event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M
		and not event.ctrl_pressed and not event.alt_pressed and not event.shift_pressed and not event.meta_pressed
		and vault_audio != null
	):
		vault_audio.toggle_mute()
		get_viewport().set_input_as_handled()
		return
	if away_active():
		get_viewport().set_input_as_handled()
		return
	if outcome == "death" and (
		event.is_action_pressed("pause_game")
		or event.is_action_pressed("cancel_order")
		or event.is_action_pressed("work_priorities")
	):
		get_viewport().set_input_as_handled()
		return
	if player_orders != null and player_orders.is_briefing_open():
		if player_orders.is_away_card_open() and event.is_action_pressed("cancel_order"):
			get_viewport().set_input_as_handled()
			return
		# ESC on "Start a new shift?" is Cancel; it never closes the launch briefing itself.
		# ESC on WING LEDGER closes the ledger only; the briefing under it stays open.
		if player_orders.is_wing_ledger_open() and event.is_action_pressed("cancel_order"):
			player_orders.show_wing_ledger(false)
		elif player_orders.is_new_shift_confirm_open() and event.is_action_pressed("cancel_order"):
			player_orders.cancel_new_shift()
		elif player_orders.is_keep_running_switch() and event.is_action_pressed("cancel_order"):
			player_orders.continue_switch()
		elif player_orders.is_help_open() and event.is_action_pressed("cancel_order"):
			player_orders.show_briefing(false)
		if event.is_action_pressed("cancel_order") or event.is_action_pressed("pause_game"):
			get_viewport().set_input_as_handled()
			return
	# Space is both the global pause shortcut and Godot's default button accept
	# key. Handle it before GUI focus while this modal is open so it cannot
	# silently change the focused work-priority cell.
	if (
		player_orders != null
		and (player_orders.is_work_priorities_open() or player_orders.is_prime_works_open())
		and event.is_action_pressed("pause_game")
	):
		toggle_pause()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if away_active():
		get_viewport().set_input_as_handled()
		return
	if outcome == "death":
		get_viewport().set_input_as_handled()
		return
	if player_orders.is_briefing_open():
		if not player_orders.is_away_card_open() and player_orders.is_help_open() and event.is_action_pressed("cancel_order"):
			player_orders.show_briefing(false)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("work_priorities"):
		player_orders.toggle_work_priorities()
		get_viewport().set_input_as_handled()
		return
	if player_orders.is_work_priorities_open():
		if event.is_action_pressed("cancel_order"):
			player_orders.show_work_priorities(false)
		get_viewport().set_input_as_handled()
		return
	if player_orders.is_prime_works_open():
		if event.is_action_pressed("cancel_order"):
			player_orders.show_prime_works(false)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("lighting_overlay"):
		var repeated_key: bool = event is InputEventKey and (event as InputEventKey).echo
		var warning_blocked: bool = (
			breach_system.phase == BreachSystem.Phase.WARNING
			and not breach_system.warning_acknowledged
		)
		if not repeated_key and not tutorial_open and not ended and not warning_blocked:
			toggle_lighting_overlay()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause_game"):
		toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("cancel_order"):
		set_tool("select")
		return
	if event.is_action_pressed("tool_dig"):
		set_tool("dig")
		return
	if event.is_action_pressed("draft_selected"):
		var repeated_draft_key: bool = event is InputEventKey and (event as InputEventKey).echo
		if not repeated_draft_key:
			toggle_resident_draft(selected_resident_id)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1: set_speed(1)
			KEY_2: set_speed(2)
			KEY_3: set_speed(3)
			KEY_X: set_tool("cancel")
			KEY_HOME, KEY_F: recenter_camera()
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging_camera = mouse_event.pressed
			return
		if mouse_event.position.x >= get_viewport_rect().size.x - RIGHT_PANEL_WIDTH:
			return
		if mouse_event.button_index == MOUSE_BUTTON_WHEEL_UP and mouse_event.pressed:
			world_camera.zoom = Vector2.ONE * minf(1.8, world_camera.zoom.x + 0.12)
			return
		if mouse_event.button_index == MOUSE_BUTTON_WHEEL_DOWN and mouse_event.pressed:
			world_camera.zoom = Vector2.ONE * maxf(0.75, world_camera.zoom.x - 0.12)
			return
		if mouse_event.button_index == MOUSE_BUTTON_RIGHT and mouse_event.pressed:
			var selected_resident := get_resident_by_id(selected_resident_id)
			if selected_resident != null and selected_resident.alive:
				issue_selected_resident_context_order(_pick_cell_from_screen())
				return
			set_tool("select")
			return
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			issue_order_at_screen(get_viewport().get_mouse_position())
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _dragging_camera:
			world_camera.position -= motion.relative / world_camera.zoom.x
		elif Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and active_tool in ["dig", "cancel", "zone"]:
			if motion.position.x < get_viewport_rect().size.x - RIGHT_PANEL_WIDTH:
				issue_order(_pick_cell_from_screen())
		map_grid.hover_cell = _pick_cell_from_screen()
		map_grid.queue_redraw()


func recenter_camera() -> void:
	if away_active():
		return
	var selected := get_resident_by_id(selected_resident_id)
	if selected != null:
		world_camera.position = selected.position
	elif selected_breach:
		world_camera.position = map_grid.cell_to_world(BreachSystem.HATCH_CELL)
	else:
		world_camera.position = map_grid.cell_to_world(map_grid.get_chamber_center())


func focus_breach() -> void:
	if away_active():
		return
	selected_resident_id = -1
	selected_building_id = -1
	selected_breach = true
	for resident in residents:
		resident.selected = false
		resident.queue_redraw()
	breach_system.queue_redraw()
	world_camera.position = map_grid.cell_to_world(BreachSystem.HATCH_CELL)


func acknowledge_breach_warning(resume_response: bool) -> void:
	if away_active():
		return
	breach_system.warning_acknowledged = true
	player_orders.show_breach_warning(false)
	focus_breach()
	if resume_response and not tutorial_open and not ended:
		user_paused = false


func _update_camera(delta: float) -> void:
	if outcome == "death" or (player_orders != null and (
		player_orders.is_work_priorities_open() or player_orders.is_prime_works_open() or player_orders.is_briefing_open()
	)):
		_dragging_camera = false
		return
	var direction := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	world_camera.position += direction * 360.0 * delta / world_camera.zoom.x
	world_camera.position.x = clampf(world_camera.position.x, 300.0, MapGrid.WIDTH * MapGrid.TILE_SIZE - 260.0)
	world_camera.position.y = clampf(world_camera.position.y, 220.0, MapGrid.HEIGHT * MapGrid.TILE_SIZE - 180.0)



func _enable_3d_play_view() -> void:
	# Keep Camera2D as focus/zoom state for saves + tests; 3D camera is the live view.
	world_camera.enabled = false
	map_grid.visible = false
	building_root.visible = false
	resident_root.visible = false
	breach_system.visible = false
	lighting_system.visible = false
	map_view_3d.setup(map_grid, lighting_system)


func _sync_3d_play_view(force_rebuild := false) -> void:
	if map_view_3d == null:
		return
	map_view_3d.rebuild_map(force_rebuild)
	map_view_3d.apply_camera_focus(world_camera.position, world_camera.zoom.x)
	map_view_3d.sync_actors(residents, buildings, true, job_system.jobs, breach_system.phase, breach_system.patch_work_left)
	map_view_3d.sync_air_haze(oxygen_system.oxygen)


## Left click: the select tool first takes a drawn resident capsule in front of
## the terrain; every other tool, and a select click that misses, uses the
## terrain-aware hex. Simulation occupancy is never read or changed here.
func issue_order_at_screen(screen_pos: Vector2) -> bool:
	if away_active():
		return false
	if active_tool == "select" and not (ended or tutorial_open or player_orders.is_help_open()):
		var hit := get_resident_by_id(map_view_3d.pick_resident_id(screen_pos, residents))
		if hit != null:
			var current := get_resident_by_id(selected_resident_id)
			var current_under_cursor := false
			if current != null and current.alive and map_grid.world_to_cell(current.position) == map_grid.world_to_cell(hit.position):
				var only_current: Array[VaultResident] = [current]
				current_under_cursor = current == hit or map_view_3d.pick_resident_id(screen_pos, only_current) == current.resident_id
			if hit.alive and not current_under_cursor:
				select_resident(hit.resident_id)
				return true
			# Re-clicking the selected resident (or clicking a body) resolves on
			# the drawn hex, keeping the cycle through co-located residents and
			# the fixture there.
			return _select_at(map_grid.world_to_cell(hit.position))
	return issue_order(map_view_3d.pick_cell(screen_pos))


func _pick_cell_from_screen() -> Vector2i:
	return map_view_3d.pick_cell(get_viewport().get_mouse_position())

func _on_rubble_created(cell: Vector2i, amount: int) -> void:
	job_system.queue_rubble(cell, amount)


func _on_map_topology_changed(_cell: Vector2i) -> void:
	refresh_lighting()
	_sync_3d_play_view(true)


func _on_raw_food_produced(cell: Vector2i, amount: int) -> void:
	job_system.queue_raw_food(cell, amount)


func _on_dig_orders_removed(cells: Array[Vector2i]) -> void:
	for cell in cells:
		job_system.cancel_dig(cell)


func _has_cancelable_blueprint_at(cell: Vector2i) -> bool:
	var building := get_building_at(cell)
	return building != null and not building.complete


func _remove_building(building: VaultBuilding, salvage_refund: int, message: String) -> bool:
	if building == null:
		return false
	food_system.add_salvage(maxi(0, salvage_refund))
	if building.kind == VaultBuilding.Kind.FABRICATOR:
		fabricator_batch_left = 0.0
	job_system.cancel_building(building.building_id)
	for resident: VaultResident in residents:
		if resident.medical_bed_id == building.building_id:
			job_system.release_resident(resident)
		if resident.bed_id == building.building_id:
			resident.bed_id = -1
			resident.sleeping = false
		if resident.recreation_id == building.building_id:
			job_system.release_resident(resident)
		if resident.current_job_id >= 0:
			var target_job := job_system._find_job(resident.current_job_id)
			if not target_job.is_empty() and int(target_job.get("building_id", -1)) == building.building_id:
				job_system.release_resident(resident)
	if selected_building_id == building.building_id:
		selected_building_id = -1
	buildings.erase(building)
	building.free()
	power_grid.recalculate(buildings)
	job_system.reconcile_recreation_state()
	oxygen_system.refresh_rates(residents, buildings, breach_system.is_open())
	status_message = message
	status_message_left = 3.0
	return true


func _is_stockpile_floor(cell: Vector2i) -> bool:
	return get_building_at(cell) == null


func _is_reserved_cell(cell: Vector2i) -> bool:
	return cell == BreachSystem.HATCH_CELL


func _on_resident_died(resident: VaultResident) -> void:
	if ended:
		return
	job_system.release_resident(resident)
	death_recap = player_orders.death_recap_for(resident)
	death_recap["version"] = DEATH_RECAP_VERSION
	status_message = "%s has died. Review the death recap." % resident.resident_name
	status_message_left = 8.0
	if get_alive_count() <= 0:
		_finish_loss()
	else:
		_finish_death()
	_refresh_milestone_status()


func _finish_death() -> void:
	if ended:
		return
	if not away_active():
		_pending_save_warning = ""
	# This recap is a recoverable interruption, not a finished or won wing.
	ended = false
	outcome = "death"
	user_paused = true
	status_message = "%s has died. Review the death recap." % str(death_recap.get("name", "A resident"))
	status_message_left = 8.0
	player_orders.show_outcome(false, get_alive_count())


# Possibility, not a forecast: victory needs day 7 complete, a sealed breach and
# breathable oxygen. Optional wing orders never gate it. With no living crew it
# is impossible; endless keep-running crew can always continue. Otherwise only
# a proven food wipe before day 7 rules victory out. Air, work, power and hatch
# forecasts can change with player fixes / fewer mouths, so uncertainty is true.
func can_still_win_shift() -> bool:
	if get_alive_count() <= 0:
		return false
	if keep_running:
		return true
	var seconds_left := maxf(0.0, DayCycle.SECONDS_PER_DAY * DayCycle.DAYS_TO_SURVIVE - day_cycle.elapsed_seconds)
	return not player_orders._food_wipe_before(seconds_left)


func resume_after_death() -> bool:
	if away_active():
		return false
	# Enforce the same decision for callers that bypass the recap button.
	if outcome != "death" or not can_still_win_shift():
		return false
	outcome = ""
	ended = false
	death_recap = {}
	user_paused = false
	_refresh_milestone_status()
	player_orders.hide_outcome()
	status_message = "Shift resumed. Protect the surviving residents."
	status_message_left = 5.0
	return true


func _save_day_checkpoint() -> bool:
	return save_game(false, checkpoint_path)


func _save_progress() -> String:
	_save_day_checkpoint()
	save_game(false)
	if _primary_write == WriteOutcome.FAILED:
		return PRIMARY_WARNING
	if _primary_write == WriteOutcome.OK and _checkpoint_write == WriteOutcome.FAILED:
		return CHECKPOINT_WARNING
	return ""


func _save_keep_running_progress() -> void:
	var failure := _save_progress()
	if not failure.is_empty():
		_autosave_needs_recovery = true
		_queue_autosave_warning(failure)
	elif _primary_write == WriteOutcome.REFUSED_NEWER:
		_queue_autosave_warning(NEWER_PRIMARY_WARNING)
	elif _checkpoint_write == WriteOutcome.REFUSED_NEWER:
		_queue_autosave_warning(NEWER_CHECKPOINT_WARNING)
	elif _primary_write == WriteOutcome.OK and _checkpoint_write == WriteOutcome.OK:
		_autosave_failure = ""
		if _autosave_needs_recovery:
			_autosave_needs_recovery = false
			_pending_save_warning = SAVE_RECOVERY
		elif _pending_save_warning != SAVE_RECOVERY:
			_pending_save_warning = ""
		_flush_save_warning()


func _queue_autosave_warning(warning: String) -> void:
	if warning == _autosave_failure:
		return
	_autosave_failure = warning
	_pending_save_warning = warning
	_flush_save_warning()


func _flush_save_warning() -> void:
	if _pending_save_warning.is_empty() or player_orders.is_away_card_open():
		return
	if breach_system.is_response_active() or _showing_contract_done_status():
		return
	var guarded_day_start := not keep_running and breach_system.is_sealed()
	if status_message_left > 0.0 and (guarded_day_start or _status_message_serial == _breach_or_milestone_serial):
		return
	status_message = _pending_save_warning
	status_message_left = 3.0
	_pending_save_warning = ""


# Read-only: inspect the same snapshot Retry will apply, including backup recovery.
func day_checkpoint_retry_status() -> Dictionary:
	var result := save_load.load_snapshot(checkpoint_path)
	result["reason"] = "Checkpoint is from a newer Vault Tycoon" if bool(result.get("newer", false)) else "No day checkpoint available"
	if not bool(result.ok):
		return result
	var snapshot: Dictionary = result.snapshot
	result.ok = false
	if not _is_snapshot_shape_valid(snapshot):
		return result
	if _snapshot_wing_seed(snapshot) != wing_seed:
		result.reason = "No checkpoint for this wing"
		return result
	if _snapshot_sublevel(snapshot) != sublevel:
		result.reason = "No checkpoint for this wing"
		return result
	if snapshot.has(KEEP_RUNNING_KEY) != keep_running:
		result.reason = "Checkpoint is from another time"
		return result
	var checkpoint_elapsed := float(snapshot[KEEP_RUNNING_KEY].seconds) if keep_running else float(snapshot.get("day", {}).get("elapsed_seconds", 0.0))
	var current_elapsed := keep_running_seconds if keep_running else day_cycle.elapsed_seconds
	if checkpoint_elapsed > current_elapsed:
		result.reason = "Checkpoint is from a later time"
		return result
	result.ok = true
	result.reason = ""
	return result


func can_retry_day_checkpoint() -> bool:
	return bool(day_checkpoint_retry_status().ok)


func retry_day_checkpoint() -> bool:
	if away_active():
		return false
	var result := day_checkpoint_retry_status()
	# Callers can bypass the disabled recap button. Refuse before changing any state.
	if not bool(result.ok):
		return false
	if not apply_snapshot(result.snapshot):
		status_message = "Could not restore the day checkpoint."
		status_message_left = 5.0
		return false
	# Pause is not serialized: all serialized fields remain exactly as checkpointed.
	tutorial_open = false
	user_paused = true
	outcome = ""
	ended = false
	death_recap = {}
	player_orders.show_briefing(false)
	player_orders.show_work_priorities(false)
	player_orders.show_prime_works(false)
	player_orders.hide_outcome()
	status_message = "Day checkpoint restored. Resume when ready."
	status_message_left = 5.0
	return true


# Pick only initial rock, independent of the current excavation state and RNG stream.
static func supply_cache_position_for(seed_value: int) -> Vector2i:
	var pockets: Array = MapGrid.generate_layout(seed_value)["pockets"]
	var candidates: Array[Vector2i] = []
	for x in range(MapGrid.CHAMBER.position.x, MapGrid.CHAMBER.end.x):
		var cell := Vector2i(x, MapGrid.CHAMBER.end.y)
		if cell not in pockets:
			candidates.append(cell)
	# Seeded pockets are small; retain a deterministic perimeter fallback.
	if candidates.is_empty():
		for y in range(MapGrid.CHAMBER.position.y + 2, MapGrid.CHAMBER.end.y):
			var cell := Vector2i(MapGrid.CHAMBER.position.x - 1, y)
			if cell not in pockets:
				candidates.append(cell)
	return candidates[BreachSystem.seed_hash(seed_value, 404) % candidates.size()]


func _reset_supply_cache(enabled: bool, seed_value: int) -> void:
	supply_cache_enabled = enabled
	supply_cache_announced = false
	supply_cache_claimed = false
	map_grid.supply_cache_cell = supply_cache_position_for(seed_value) if enabled else Vector2i(-1, -1)
	map_grid.supply_cache_open = false
	map_grid.supply_cache_visible = false


func _reveal_supply_cache() -> void:
	if not supply_cache_enabled or supply_cache_announced or day_cycle.elapsed_seconds < SUPPLY_CACHE_AT:
		return
	# Latch before checkpoints. Canceled designations are never silently re-created.
	supply_cache_announced = true
	map_grid.supply_cache_open = true
	map_grid.supply_cache_visible = not supply_cache_claimed
	if map_grid.queue_dig(map_grid.supply_cache_cell):
		job_system.queue_dig(map_grid.supply_cache_cell)
	map_grid.queue_redraw()


func supply_cache_alert() -> String:
	if not supply_cache_enabled or not supply_cache_announced or supply_cache_claimed or keep_running:
		return ""
	# Cancel only works while the dig mark exists; exposed supplies need Haul.
	if not map_grid.dig_marks.has(map_grid.supply_cache_cell) and not map_grid.is_walkable(map_grid.supply_cache_cell):
		return ""
	var advice := "Dig/Haul queued; CANCEL to skip"
	if not map_grid.dig_marks.has(map_grid.supply_cache_cell):
		advice = "dug out; YOU turn Haul on to collect"
		for resident: VaultResident in residents:
			if resident.alive and not resident.drafted and resident.get_work_priority("haul") != VaultResident.PRIORITY_DISABLED:
				advice = "dug out; a hauler collects it (Haul on)"
				break
	return "DAY-4 CACHE (%d,%d): %d salvage + %d %s · %s" % [
		map_grid.supply_cache_cell.x, map_grid.supply_cache_cell.y,
		SUPPLY_CACHE_SALVAGE, SUPPLY_CACHE_MEALS, "meal" if SUPPLY_CACHE_MEALS == 1 else "meals", advice]


func claim_supply_cache(resident: VaultResident) -> bool:
	if not supply_cache_enabled or supply_cache_claimed or not supply_cache_announced or day_cycle.elapsed_seconds < SUPPLY_CACHE_AT:
		return false
	if resident == null or not resident.alive or resident.get_cell(map_grid) != map_grid.supply_cache_cell:
		return false
	if not map_grid.is_walkable(map_grid.supply_cache_cell) or resident.current_job_type != JobSystem.JobType.HAUL_RUBBLE:
		return false
	var job := job_system._find_job(resident.current_job_id)
	if job.is_empty() or job.target != map_grid.supply_cache_cell:
		return false
	# Latch before emitting inventory signals; reaching the cache pays exactly once.
	supply_cache_claimed = true
	map_grid.supply_cache_visible = false
	food_system.add_salvage(SUPPLY_CACHE_SALVAGE)
	food_system.add_meals(SUPPLY_CACHE_MEALS)
	map_grid.queue_redraw()
	return true


func _is_supply_cache_snapshot_valid(snapshot: Dictionary) -> bool:
	if not snapshot.has(SUPPLY_CACHE_KEY):
		return true
	var data: Variant = snapshot[SUPPLY_CACHE_KEY]
	if not data is Dictionary or not _is_integer_in_range(data.get("version"), 1, 1):
		return false
	if typeof(data.get("announced")) != TYPE_BOOL or typeof(data.get("claimed")) != TYPE_BOOL:
		return false
	var position: Variant = data.get("position")
	if not position is Array or position.size() != 2:
		return false
	if not _is_integer_in_range(position[0], 1, MapGrid.WIDTH - 2) or not _is_integer_in_range(position[1], 1, MapGrid.HEIGHT - 2):
		return false
	# Position is saved authority, including when an older wing's seed/layout is
	# migrated. Require the same chamber perimeter used by placement.
	var cell := Vector2i(int(position[0]), int(position[1]))
	var south_edge := cell.y == MapGrid.CHAMBER.end.y and cell.x >= MapGrid.CHAMBER.position.x and cell.x < MapGrid.CHAMBER.end.x
	var west_edge := cell.x == MapGrid.CHAMBER.position.x - 1 and cell.y >= MapGrid.CHAMBER.position.y + 2 and cell.y < MapGrid.CHAMBER.end.y
	if not south_edge and not west_edge:
		return false
	var elapsed := float(snapshot.get("day", {}).get("elapsed_seconds", 0.0))
	# A restored clock can be saved before the next simulation step reveals the
	# cache. The announcement is a latch, not a derived property of the clock.
	if (data.announced and elapsed < SUPPLY_CACHE_AT) or (data.claimed and not data.announced):
		return false
	var tile := int(snapshot.map.cells[cell.y * MapGrid.WIDTH + cell.x])
	if data.claimed and tile != MapGrid.Tile.FLOOR:
		return false
	if not data.announced:
		if tile != MapGrid.Tile.ROCK:
			return false
		for mark: Variant in snapshot.map.get("dig_marks", []):
			if mark is Array and mark.size() >= 2 and mark[0] == cell.x and mark[1] == cell.y:
				return false
	return true


func _on_day_started(_day: int) -> void:
	if not ended and outcome != "death":
		_reveal_supply_cache()
		# The cache reveal is simulation; the saves and status are not, so a replay skips them.
		if away_active():
			return
		_pending_save_warning = _save_progress()
		if breach_system.is_response_active() or (breach_system.is_sealed() and status_message_left > 0.0):
			return
		if not _pending_save_warning.is_empty():
			_flush_save_warning()
			return
		var refused := _primary_write == WriteOutcome.REFUSED_NEWER or _checkpoint_write == WriteOutcome.REFUSED_NEWER
		status_message = SaveLoad.NEWER_MESSAGE if refused else "Cycle checkpoint saved locally."
		status_message_left = 3.0


func _on_power_brownout_started(new_shed_count: int, new_shed_demand: int) -> void:
	var fixture_word := "fixture" if new_shed_count == 1 else "fixtures"
	status_message = "POWER BROWNOUT: shedding %d power across %d %s. Disable or deconstruct optional load, or add capacity." % [
		new_shed_demand,
		new_shed_count,
		fixture_word,
	]
	status_message_left = 8.0


func _on_power_brownout_cleared() -> void:
	status_message = "POWER STABLE: all completed fixtures are served."
	status_message_left = 5.0


func _on_power_allocation_changed() -> void:
	refresh_lighting()


func _on_breach_warning_started() -> void:
	job_system.start_breach_response()
	simulation_speed = 1
	user_paused = true
	active_tool = "select"
	map_grid.preview_tool = active_tool
	focus_breach()
	player_orders.show_breach_warning(true)
	status_message = "PRESSURE WARNING: patch the hatch before it starts venting vault oxygen."
	status_message_left = BreachSystem.GRACE_SECONDS
	_breach_or_milestone_serial = _status_message_serial


func _on_breach_opened() -> void:
	player_orders.show_breach_warning(false)
	status_message = "BREACH OPEN: vault oxygen is venting until the hatch is patched."
	status_message_left = 12.0
	_breach_or_milestone_serial = _status_message_serial


func _on_breach_sealed() -> void:
	player_orders.show_breach_warning(false)
	status_message = "FIRST BREACH CONTAINED: oxygen loss stopped; verify life support recovery."
	status_message_left = 8.0
	_breach_or_milestone_serial = _status_message_serial


func has_post_outcome_status() -> bool:
	return status_message_left > 0.0 and _status_message_serial > _outcome_status_serial


func _finish_win() -> void:
	if ended or keep_running or outcome == "death":
		return
	ended = true
	_outcome_status_serial = _status_message_serial
	outcome = "win"
	user_paused = true
	_record_finish(true)
	_pending_save_warning = ""
	save_game(false)
	outcome_save_refused = save_refused_newer
	outcome_save_failed = _primary_write == WriteOutcome.FAILED
	player_orders.show_outcome(true, get_alive_count())
	game_won.emit(get_alive_count())


func _finish_loss() -> void:
	if ended:
		return
	if not away_active():
		_pending_save_warning = ""
	ended = true
	_outcome_status_serial = _status_message_serial
	outcome = "loss"
	user_paused = true
	_record_finish(false)
	player_orders.show_outcome(false, 0)
	if keep_running:
		player_orders.note_keep_running_loss()
	game_lost.emit()


# Records + ladder C3: a finished seeded run merges into its wing record once, here at the
# transition (show_outcome also runs on LOAD, so it never writes). A win carries the crew grade,
# a loss the day reached. A failed or refused write never blocks the outcome.
func _record_finish(won: bool) -> void:
	finish_record = {}
	finish_best = {}
	# A terminal finish inside an away replay is always rolled back (_finish_away_catchup), so it
	# publishes nothing: no FURTHEST DAY, no Best.
	if _away_running:
		return
	if not records_enabled():
		return
	var store := wing_records()
	var level := sublevel
	var previous := store.get_record(wing_seed, level)
	var stars: Variant = int(player_orders.crew_grade()["stars"]) if won else null
	var day := clampi(keep_running_day() if keep_running else day_cycle.current_day, 1, WingRecords.MAX_DAY)
	if best_enabled():
		var survivors: Array[String] = []
		for resident: VaultResident in residents:
			if resident.alive:
				survivors.append(resident.resident_name)
		# The normal clock freezes at the seal win; endless days continue from day 8.
		var elapsed := DayCycle.DAYS_TO_SURVIVE * DayCycle.SECONDS_PER_DAY + keep_running_seconds if keep_running else day_cycle.elapsed_seconds
		finish_best = wing_best().submit(wing_seed, level, WingBest.run_from(outcome, day, elapsed, survivors))
	var unlocked_before := store.unlocked_sublevel()
	if store.record(wing_seed, won, stars, day, level):
		finish_record = {"previous": previous, "current": store.get_record(wing_seed, level)}
		var unlocked_now := store.unlocked_sublevel()
		# Only the next sublevel down counts as this win's unlock (03 is the floor).
		if unlocked_now < unlocked_before and unlocked_now == level - 1:
			finish_record["unlocked"] = unlocked_now


func _tool_help(tool: String) -> String:
	match tool:
		"select": return "SELECT: inspect a resident or fixture; use HELP to reopen the checklist."
		"zone": return "STOCKPILE: paint drop-offs for salvage, raw food, and meals. CANCEL [X] clears cells; Esc exits. No cost."
		"dig": return "DIG: click or drag connected rock; hauled rubble yields 3 salvage per tile."
		"cancel": return "CANCEL: clear stockpile cells, dig orders, or unfinished blueprints."
		"medical": return "MEDICAL BED: 8 salvage, 8s assembly, no power. Residents at 95 HP or below claim care automatically (+2 HP/s); hatch repair first. Disable to deny care."
		"bed": return "BUNK: residents sleep here automatically (8 salvage)."
		"lamp": return "LUMEN: lights floor within %d tiles while powered; prevents the 30 mood/day darkness penalty (5 salvage, 1 power)." % LightingSystem.LUMEN_RADIUS
		"generator": return "CHARGE NODE: adds 7 power for food and life support (18 salvage)."
		"grow": return "GROW TRAY: produces raw food for Haul delivery when powered (12 salvage, 3 power)."
		"kitchen": return "NUTRIENT STATION: Cook turns %d stored raw into %d meal for Haul delivery (10 salvage, 2 power)." % [FoodSystem.COOK_INPUT, FoodSystem.COOK_OUTPUT]
		"stockpile": return "SALVAGE BAY: fallback destination for salvage and food hauling (4 salvage)."
		"air": return "AIR RECYCLER: restores vault oxygen; build a Charge Node to supply its 3 power (14 salvage)."
		"rec": return "REC CONSOLE: optional one-seat mood recovery; it sheds first in a brownout (8 salvage, 1 power)."
		"reclaim": return "RECLAIMER: earns 1 salvage every 8 s while powered, also while you are away; Mk II every 5 s. At most %d (20 salvage, 3 power, sheds first)." % reclaimer_cap()
		"fab": return "FABRICATOR: turns 15 spare salvage into 1 part every 30 s while powered; 6 parts fit a Reclaimer Mk III. One per vault (60 salvage, 4 power, sheds first)."
	return ""


func _is_integer_in_range(value: Variant, minimum: int, maximum: int) -> bool:
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT]:
		return false
	var number := float(value)
	return is_finite(number) and number == floorf(number) and number >= minimum and number <= maximum


# Keep running: offered only on the win panel. The win stays recorded (KEEP_RUNNING_KEY); the wing
# goes live again on the same vault with the Day 7 clock frozen and a separate keep-running clock.
func can_keep_running() -> bool:
	return ended and outcome == "win" and not keep_running


func start_keep_running() -> bool:
	if away_active():
		return false
	if not can_keep_running():
		return false
	# An old win-panel save freezes today's total; a Keep Running LOAD restores its saved value.
	charter_marks = clampi(wing_records().charter_stars(), 0, WingRecords.CHARTER_MAX) if records_enabled() else 0
	keep_running = true
	keep_running_seconds = 0.0
	ended = false
	outcome = ""
	user_paused = false
	player_orders.hide_outcome()
	_refresh_milestone_status()
	_save_keep_running_progress()
	if not _autosave_failure.is_empty():
		return true
	status_message = "Keep running: the seal win is recorded. The vault carries on."
	if charter_marks > 0:
		status_message = "Keep running: charter +%d Prime marks at rank 5." % charter_marks
	status_message_left = 5.0
	return true


static func _keep_running_day_at(seconds: float) -> int:
	return DayCycle.DAYS_TO_SURVIVE + 1 + floori(seconds / DayCycle.SECONDS_PER_DAY)


func keep_running_day() -> int:
	return _keep_running_day_at(keep_running_seconds)


func _advance_keep_running(delta_seconds: float) -> void:
	_apply_recreation_seek()
	var day_before := keep_running_day()
	keep_running_seconds += delta_seconds
	_advance_annex(delta_seconds)
	_advance_deep_wing(delta_seconds)
	_advance_fabricator(delta_seconds)
	_advance_contracts(delta_seconds)
	annex_welcome_left = maxf(0.0, annex_welcome_left - delta_seconds)
	milestone_banner_left = maxf(0.0, milestone_banner_left - delta_seconds)
	if keep_running_day() != day_before:
		var fed := _maybe_feast()
		if away_active() and fed:
			_away_report.feasts += 1
		_advance_milestones(fed)
		_record_progress()
		if not away_active():
			_save_keep_running_progress()


# Keep running owns the seek threshold: 45 while the won vault runs on, the pre-win 35 otherwise.
func _apply_recreation_seek() -> void:
	var seek := ResidentNeeds.KEEP_RUNNING_RECREATION_SEEK if keep_running else ResidentNeeds.RECREATION_SEEK_THRESHOLD
	for resident in residents:
		if is_instance_valid(resident):
			resident.needs.recreation_seek = seek


func _reset_keep_running() -> void:
	_contract_done_status_serial = -1
	_breach_or_milestone_serial = -1
	# A loaded win was saved by definition. An away rollback stays in the same
	# session, so its settlement still compares against the prior autosave.
	outcome_save_refused = false
	outcome_save_failed = false
	_primary_write = WriteOutcome.NONE
	_checkpoint_write = WriteOutcome.NONE
	if not away_active():
		_autosave_failure = ""
		_autosave_needs_recovery = false
		_suspend_refused_newer = false
		_pending_save_warning = ""
	keep_running = false
	keep_running_seconds = 0.0
	charter_marks = 0
	_record_progress_pending = false
	_restoring_keep_running = false
	annex_meals = 0
	annex_salvage = 0
	annex_reserve = ANNEX_RESERVE_DEFAULT
	annex_done = false
	annex_welcome_left = 0.0
	_annex_tick_left = ANNEX_TICK
	_annex_trickle_left = ANNEX_TRICKLE_INTERVAL
	_annex_room_noted = 0
	deep_wing_stage = 0
	deep_wing_active = false
	deep_wing_meals = 0
	deep_wing_salvage = 0
	_deep_wing_tick_left = DEEP_WING_TICK
	_deep_wing_room_noted = 0
	_deep_wing_air_noted = false
	contracts_done = 0
	contract_active = false
	contract_elapsed = 0.0
	contract_auto = false
	prime_expansion = 0
	prime_broker = 0
	fabricator_parts = 0
	fabricator_batch_left = 0.0
	fabricator_auto = false
	milestone_claimed_ids.clear()
	milestone_anniversaries = 0
	milestone_last_claim_text = ""
	milestone_last_claim_late = false
	milestone_banner_left = 0.0
	_refresh_milestone_status()
	_apply_recreation_seek()


func milestones_active() -> bool:
	return keep_running and not ended and annex_done and annex_resident() != null


func milestone_status() -> Dictionary:
	return _milestone_status if milestones_active() else {}


func _milestone_snapshot(feast_fired := false) -> Dictionary:
	var moods: Array[float] = []
	for resident: VaultResident in residents:
		if resident.alive:
			moods.append(resident.needs.mood)
	return {
		"day": keep_running_day(),
		"has_rec": get_completed_building_count(VaultBuilding.Kind.RECREATION_CONSOLE) > 0,
		"has_med": get_completed_building_count(VaultBuilding.Kind.MEDICAL_BED) > 0,
		"moods": moods,
		"alive": get_alive_count(),
		"recruits_left": maxi(0, deep_wing_stages() - deep_wing_stage),
		"feast_fired": feast_fired,
		"claimed": milestone_claimed_ids.duplicate(),
		"anniversaries": milestone_anniversaries,
	}


func _advance_milestones(feast_fired: bool) -> void:
	var id := ""
	var reward := 0
	if milestones_active():
		id = VaultMilestones.evaluate(_milestone_snapshot(feast_fired))
		if not id.is_empty():
			var claim_index := VaultMilestones.claim_anniversary_index(milestone_anniversaries, keep_running_day())
			reward = VaultMilestones.reward_for(id, claim_index)
			milestone_last_claim_text = VaultMilestones.claim_text(id, claim_index)
			milestone_last_claim_late = VaultMilestones.is_late(id, claim_index, keep_running_day())
			if id == VaultMilestones.ANNIVERSARY:
				milestone_anniversaries = mini(milestone_anniversaries + 1, VaultMilestones.MAX_ANNIVERSARIES)
			else:
				milestone_claimed_ids.append(id)
			food_system.add_salvage(reward)
			status_message = milestone_last_claim_text
			status_message_left = 6.0
			_breach_or_milestone_serial = _status_message_serial
			milestone_banner_left = 30.0
	# Refresh once per rollover, including days without a claim; signals see the new card state.
	_refresh_milestone_status()
	if not id.is_empty():
		milestone_claimed.emit(id, reward)


func _refresh_milestone_status() -> void:
	if away_active():
		return
	if not milestones_active():
		_milestone_status = {}
		return
	var snapshot := _milestone_snapshot()
	var id := VaultMilestones.next_id(milestone_claimed_ids, snapshot)
	var anniversary := VaultMilestones.next_anniversary_day(milestone_anniversaries, keep_running_day())
	var progress := "%d/6" % milestone_claimed_ids.size()
	if id == VaultMilestones.ANNIVERSARY:
		progress = "ANNIVERSARY in %d days" % maxi(0, anniversary - keep_running_day())
	_milestone_status = {
		"next_id": id,
		"title": VaultMilestones.title_for(id),
		"goal_text": VaultMilestones.goal_text(id, snapshot),
		"progress_text": progress,
		"reward": VaultMilestones.reward_for(id, milestone_anniversaries),
		"claimed_count": milestone_claimed_ids.size(),
		"total_fixed": 6,
		"anniversaries": milestone_anniversaries,
		"last_claim_text": milestone_last_claim_text,
		"next_text": VaultMilestones.next_text(id, snapshot, feast_threshold()),
		"anniversary_day": anniversary,
	}


# Annex: every ANNEX_TICK one meal (only above the reserve, and never while someone is hungry) and
# one salvage go in until each quota is met. Salvage competes with the Mk II fits; a slow upkeep
# trickle (+1 per ANNEX_TRICKLE_INTERVAL) keeps an idle vault from dead-ending on salvage.
# Comfort (north star slice 4): after KEEP RUNNING one tap queues what a won vault needs to stay
# well: a Rec Console and a Med Bed, a Charge Node when planned power cannot carry them, and a Lumen
# by any dark bunk. Derived from the world, no save key: it is offered while the vault keeps
# running without a Rec Console or Med Bed (built or queued).
const COMFORT_KINDS := [VaultBuilding.Kind.RECREATION_CONSOLE, VaultBuilding.Kind.MEDICAL_BED]


func comfort_pending() -> bool:
	if not keep_running or ended:
		return false
	for kind: int in COMFORT_KINDS:
		if _count_buildings(kind) == 0:
			return true
	return false


func _count_buildings(kind: int) -> int:
	var count := 0
	for building in buildings:
		if building.kind == kind:
			count += 1
	return count


func _planned_power_spare() -> int:
	var spare := 0
	for building in buildings:
		if building.kind == VaultBuilding.Kind.GENERATOR:
			spare += building.get_power_output() if building.complete else 7
		elif not building.manually_disabled:
			spare -= building.get_base_power_demand()
	return spare


func _comfort_dark_bunk() -> VaultBuilding:
	for building in buildings:
		if building.kind == VaultBuilding.Kind.BED and lighting_system.is_floor_dark(building.cell):
			return building
	return null


# The comfort pieces still missing, in build order: [kind, cell] pairs ([] if there is no room).
func comfort_plan() -> Array:
	var kinds: Array[int] = []
	for kind: int in COMFORT_KINDS:
		if _count_buildings(kind) == 0:
			kinds.append(kind)
	var dark_bunk := _comfort_dark_bunk()
	var demand := 0
	for kind in kinds:
		demand += int(VaultBuilding.POWER_DEMAND.get(kind, 0))
	if dark_bunk != null:
		demand += int(VaultBuilding.POWER_DEMAND[VaultBuilding.Kind.LAMP])
	if _planned_power_spare() < demand:
		kinds.push_front(VaultBuilding.Kind.GENERATOR)
	var plan: Array = []
	var cells := _annex_free_cells(kinds.size())
	if cells.size() < kinds.size():
		return []
	for index in kinds.size():
		plan.append([kinds[index], cells[index]])
	if dark_bunk != null:
		var lamp_cell := Vector2i(-1, -1)
		var used: Array[Vector2i] = cells
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN, Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var cell := dark_bunk.cell + d
			if cell != BreachSystem.HATCH_CELL and map_grid.is_walkable(cell) and get_building_at(cell) == null and not map_grid.stockpile_cells.has(cell) and not used.has(cell):
				lamp_cell = cell
				break
		if lamp_cell.x >= 0:
			plan.append([VaultBuilding.Kind.LAMP, lamp_cell])
	return plan


func comfort_cost() -> int:
	var cost := 0
	for piece: Array in comfort_plan():
		cost += int(VaultBuilding.COSTS[piece[0]])
	return cost


func apply_comfort() -> bool:
	if away_active():
		return false
	if not comfort_pending():
		return false
	var plan := comfort_plan()
	if plan.is_empty():
		status_message = "No free floor for comfort fixtures; place a Rec Console and Med Bed by hand."
		status_message_left = 4.0
		return false
	for piece: Array in plan:
		place_blueprint(int(piece[0]), piece[1])
	status_message = COMFORT_STATUS
	status_message_left = 5.0
	return true


const COMFORT_STATUS := "Comfort queued: Rec Console, Med Bed and their power and light."


# Food plan (QA-d #8 Lever 1): one tap queues the food chain an idle vault never builds:
# a Charge Node only when planned power cannot carry the missing pieces, then a Nutrient
# Station, then a Grow Tray. Gated while the live hatch still needs its patch salvage.
const FOOD_PLAN_KINDS := [VaultBuilding.Kind.KITCHEN, VaultBuilding.Kind.GROW_TRAY]
const FOOD_PLAN_STATUS := "Food plan queued: Nutrient Station, Grow Tray and their power."


func food_plan_pending() -> bool:
	if ended:
		return false
	for kind: int in FOOD_PLAN_KINDS:
		if _count_buildings(kind) == 0:
			return true
	return false


func food_plan_kinds() -> Array[int]:
	var kinds: Array[int] = []
	var demand := 0
	for kind: int in FOOD_PLAN_KINDS:
		if _count_buildings(kind) == 0:
			kinds.append(kind)
			demand += int(VaultBuilding.POWER_DEMAND.get(kind, 0))
	if not kinds.is_empty() and _planned_power_spare() < demand:
		kinds.push_front(VaultBuilding.Kind.GENERATOR)
	return kinds


func food_plan_cost() -> int:
	var cost := 0
	for kind in food_plan_kinds():
		cost += int(VaultBuilding.COSTS[kind])
	return cost


# Salvage the unsealed hatch still needs for its patch (0 once sealed or fully supplied).
func food_plan_patch_owed() -> int:
	return maxi(0, BreachSystem.PATCH_COST - breach_system.patch_delivered - job_system.get_breach_supply_in_transit())


# Salvage left for the food plan once the hatch reserve and every queued blueprint's unpaid
# cost are set aside (placing a blueprint debits nothing until its supply is picked up, so
# back-to-back partial taps must not both count the same stock).
func food_plan_spendable() -> int:
	return food_system.salvage - food_plan_patch_owed() - queued_build_commitment()


# Stock still promised to unfinished blueprints: cost minus delivered minus in transit
# (salvage in transit has already left stock).
func queued_build_commitment() -> int:
	var owed := 0
	for building in buildings:
		if building.complete:
			continue
		owed += maxi(0, building.get_cost() - building.delivered - job_system.get_build_supply_in_transit(building.building_id))
	return owed


# What the card offers right now: the whole plan when it fits the spendable salvage, otherwise
# the next single food build that does. A Next-named food build (lead_kind) leads, so the card
# and Next never name different builds. Empty when nothing is affordable (the card is held).
func food_plan_offer(lead_kind: int = -1) -> Array[int]:
	var offer: Array[int] = []
	if not food_plan_pending():
		return offer
	var kinds := food_plan_kinds()
	var spendable := food_plan_spendable()
	if (lead_kind < 0 or kinds.has(lead_kind)) and spendable >= food_plan_cost():
		if lead_kind >= 0:
			kinds.erase(lead_kind)
			kinds.push_front(lead_kind)
		return kinds
	var step := lead_kind
	if step < 0:
		for kind: int in FOOD_PLAN_KINDS:
			if _count_buildings(kind) == 0:
				step = kind
				break
	if step >= 0 and spendable >= int(VaultBuilding.COSTS[step]):
		offer.append(step)
	return offer


func food_plan_offer_cost(lead_kind: int = -1) -> int:
	var cost := 0
	for kind in food_plan_offer(lead_kind):
		cost += int(VaultBuilding.COSTS[kind])
	return cost


# One affordability check for both the card's enabled state and the click.
func food_plan_gate_open(lead_kind: int = -1) -> bool:
	return not food_plan_offer(lead_kind).is_empty()


func apply_food_plan(lead_kind: int = -1) -> bool:
	if away_active():
		return false
	if not food_plan_gate_open(lead_kind):
		return false
	var kinds := food_plan_offer(lead_kind)
	var cells := _annex_free_cells(kinds.size())
	if cells.size() < kinds.size():
		status_message = "No free floor for the food plan; place a Nutrient Station and Grow Tray by hand."
		status_message_left = 4.0
		return false
	for index in kinds.size():
		place_blueprint(kinds[index], cells[index])
	status_message = FOOD_PLAN_STATUS
	status_message_left = 5.0
	return true


# Cook auto food step: an idle vault never places a fixture, so with food short the Cook takes one
# food step per shortage episode (re-armed once cook_food_short() clears): one tap's worth, the whole
# missing chain (Charge Node when planned power is short, Station, Grow Tray) or nothing, since a
# lone piece raises no food. Paid only from food_plan_spendable() (salvage minus the hatch reserve
# and queued unpaid costs). Never while anyone is critical (air critical, or a fed resident at
# <= COOK_AUTO_MEDICAL_HP). Air/power order (QA-d #8): after the seal (before it only for a resident
# at 0 food, never in a WARNING/OPEN hatch), never while an Air Recycler is unfinished or air is low
# without a powered recycler. After the seal, when only salvage blocks the step, the Cook starts
# reclamation (alert "Cook started reclamation"). The player wins: a player food blueprint makes the
# Cook wait, cancelling a Cook blueprint stops that kind, and a reclaim-button tap pauses the Cook's
# reclamation.
const COOK_AUTO_ALERT := "Cook queued %s"
const COOK_AUTO_CHECK_SECONDS := 1.0
const COOK_AUTO_CHAIN := [VaultBuilding.Kind.GENERATOR, VaultBuilding.Kind.KITCHEN, VaultBuilding.Kind.GROW_TRAY]
var cook_auto_building_id := -1
var cook_auto_building_ids: Array[int] = []
var cook_auto_vetoed: Dictionary = {}
var cook_auto_episode_used := false
var cook_auto_started_reclaim := false
var _cook_auto_reclaim_alert_left := 0.0
var _cook_auto_wait := 0.0


func _reset_cook_auto() -> void:
	cook_auto_building_id = -1
	cook_auto_building_ids.clear()
	cook_auto_vetoed.clear()
	cook_auto_episode_used = false
	cook_auto_started_reclaim = false
	_cook_auto_reclaim_alert_left = 0.0
	_cook_auto_wait = 0.0


func _cook_auto_snapshot() -> Dictionary:
	if cook_auto_building_ids.is_empty() and cook_auto_vetoed.is_empty() and not cook_auto_episode_used \
			and not cook_auto_started_reclaim and not reclaim_paused:
		return {}
	var vetoed: Array = []
	for kind: Variant in cook_auto_vetoed:
		vetoed.append(int(kind))
	vetoed.sort()
	return {
		"version": COOK_AUTO_VERSION,
		"ids": cook_auto_building_ids.duplicate(),
		"vetoed": vetoed,
		"episode": cook_auto_episode_used,
		"started_reclaim": cook_auto_started_reclaim,
		"paused": reclaim_paused,
		"alert_left": _cook_auto_reclaim_alert_left,
	}


func _valid_cook_auto_snapshot(data: Variant) -> bool:
	if not data is Dictionary or not _is_integer_in_range(data.get("version"), COOK_AUTO_VERSION, COOK_AUTO_VERSION):
		return false
	for list_key in ["ids", "vetoed"]:
		if not data.get(list_key) is Array:
			return false
		for value: Variant in data[list_key]:
			if not _is_integer_in_range(value, 0, 1 << 30):
				return false
	for flag in ["episode", "started_reclaim", "paused"]:
		if typeof(data.get(flag)) != TYPE_BOOL:
			return false
	var left: Variant = data.get("alert_left")
	return typeof(left) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(left)) and float(left) >= 0.0 \
		and float(left) <= COOK_AUTO_RECLAIM_ALERT_SECONDS


# Restore runs after buildings and reclamation are restored; ids that no longer exist are dropped.
func _restore_cook_auto(data: Dictionary) -> void:
	for id: Variant in data.ids:
		if get_building_by_id(int(id)) != null:
			cook_auto_building_ids.append(int(id))
	cook_auto_building_id = cook_auto_building_ids[0] if not cook_auto_building_ids.is_empty() else -1
	for kind: Variant in data.vetoed:
		cook_auto_vetoed[int(kind)] = true
	cook_auto_episode_used = bool(data.episode)
	cook_auto_started_reclaim = bool(data.started_reclaim) and reclaim_active
	reclaim_paused = bool(data.paused) and reclaim_active
	_cook_auto_reclaim_alert_left = float(data.alert_left) if cook_auto_started_reclaim else 0.0


func _advance_cook_auto_food(delta_seconds: float) -> void:
	_cook_auto_reclaim_alert_left = maxf(0.0, _cook_auto_reclaim_alert_left - delta_seconds)
	_cook_auto_wait -= delta_seconds
	if _cook_auto_wait > 0.0:
		return
	_cook_auto_wait = COOK_AUTO_CHECK_SECONDS
	if not ended and not player_orders.cook_food_short():
		cook_auto_episode_used = false
	var kinds := cook_auto_plan()
	if kinds.is_empty() and _cook_auto_wants_reclamation():
		if _start_reclamation():
			cook_auto_started_reclaim = true
			_cook_auto_reclaim_alert_left = COOK_AUTO_RECLAIM_ALERT_SECONDS
		kinds = cook_auto_plan()
	if kinds.is_empty():
		return
	var cells := _annex_free_cells(kinds.size())
	if cells.size() < kinds.size():
		return
	var message := status_message
	var left := status_message_left
	var keep_done_status := _showing_contract_done_status()
	var keep_protected_status := _status_message_serial == _breach_or_milestone_serial
	var placed: Array[int] = []
	for index in kinds.size():
		var before := buildings.size()
		if _place_blueprint(kinds[index], cells[index]) and buildings.size() > before:
			placed.append(buildings[-1].building_id)
	if placed.is_empty():
		return
	cook_auto_episode_used = true
	cook_auto_building_ids = placed
	cook_auto_building_id = placed[0]
	status_message = message
	status_message_left = left
	if keep_done_status:
		_contract_done_status_serial = _status_message_serial
	if keep_protected_status:
		_breach_or_milestone_serial = _status_message_serial


# The first build the Cook would queue right now, or -1.
func cook_auto_step() -> int:
	var kinds := cook_auto_plan()
	return -1 if kinds.is_empty() else kinds[0]


# The Cook's one food step for this shortage episode: every missing food-plan build plus a
# Charge Node when planned power cannot carry them, queued together or not at all (a lone
# Charge Node or an unfed Station raises no food). Empty when gated (see the block comment).
func cook_auto_plan() -> Array[int]:
	var empty: Array[int] = []
	var kinds := _cook_auto_needed()
	if kinds.is_empty() or food_plan_spendable() < _cook_auto_cost(kinds):
		return empty
	return kinds


func _cook_auto_needed() -> Array[int]:
	var empty: Array[int] = []
	if ended or alive_count_is_zero() or cook_auto_episode_used or not player_orders.cook_food_short():
		return empty
	if cook_auto_crew_critical():
		return empty
	if not breach_system.is_sealed() and (breach_system.phase != BreachSystem.Phase.DORMANT or not _cook_auto_anyone_starving()):
		return empty
	if annex_waiting_for_room():
		return empty
	for building in buildings:
		if building.complete:
			continue
		if building.kind == VaultBuilding.Kind.AIR_RECYCLER or COOK_AUTO_CHAIN.has(building.kind):
			return empty
	if oxygen_system.is_low() and not is_air_ready():
		return empty
	if not food_plan_pending():
		return empty
	var kinds := food_plan_kinds()
	for kind in kinds:
		if cook_auto_vetoed.has(kind):
			return empty
	return kinds


func _cook_auto_cost(kinds: Array[int]) -> int:
	var cost := 0
	for kind in kinds:
		cost += int(VaultBuilding.COSTS[kind])
	return cost


# After the seal, when the step is gated only by salvage, the Cook starts reclamation (free:
# +18 now and +18 every 25 s) rather than leave the crew starving with an unreachable Grow Tray.
func _cook_auto_wants_reclamation() -> bool:
	var kinds := _cook_auto_needed()
	return not kinds.is_empty() and breach_system.is_sealed() and can_start_reclamation()


# "Cook started reclamation" shows for COOK_AUTO_RECLAIM_ALERT_SECONDS after the Cook starts it.
const COOK_AUTO_RECLAIM_ALERT := "Cook started reclamation"
const COOK_AUTO_RECLAIM_ALERT_SECONDS := 10.0


func cook_auto_reclaim_alert() -> String:
	if ended or not cook_auto_started_reclaim or reclaim_paused or _cook_auto_reclaim_alert_left <= 0.0:
		return ""
	return COOK_AUTO_RECLAIM_ALERT


# The player's tap wins: the reclaim button pauses reclamation the Cook started (it stays active,
# so the Cook cannot start it again), and a second tap resumes it as the player's own choice.
func cook_reclaim_tappable() -> bool:
	return not ended and reclaim_active and (reclaim_paused or cook_auto_started_reclaim) and reclaim_paid < RECLAIM_DELIVERIES


func toggle_cook_reclamation() -> bool:
	if away_active():
		return false
	if not cook_reclaim_tappable():
		return false
	if reclaim_paused:
		reclaim_paused = false
		status_message = "Reclamation resumed."
	else:
		reclaim_paused = true
		cook_auto_started_reclaim = false
		_cook_auto_reclaim_alert_left = 0.0
		status_message = "Reclamation paused; the Cook will not restart it."
	status_message_left = 4.0
	return true


# Option (a): no Cook build while anyone is critical: air at the critical line, or a living
# resident at or below COOK_AUTO_MEDICAL_HP health while not starving (starvation is what the
# food step treats, so it does not count as a medical emergency).
const COOK_AUTO_MEDICAL_HP := 50.0


func cook_auto_crew_critical() -> bool:
	if oxygen_system.is_critical():
		return true
	for resident in residents:
		if resident.alive and resident.needs.food > 0.0 and resident.needs.health <= COOK_AUTO_MEDICAL_HP:
			return true
	return false


# Before the seal the Cook acts only for a resident already at 0 food, and still holds the patch reserve.
func _cook_auto_anyone_starving() -> bool:
	for resident in residents:
		if resident.alive and resident.needs.food <= 0.0:
			return true
	return false


func alive_count_is_zero() -> bool:
	return get_alive_count() <= 0


# One alert line while the Cook's own blueprint is still unbuilt; "" otherwise.
func cook_auto_alert() -> String:
	if ended:
		return ""
	for building_id in cook_auto_building_ids:
		var building := get_building_by_id(building_id)
		if building != null and not building.complete:
			return COOK_AUTO_ALERT % building.get_display_name()
	return ""


func _cook_auto_note_cancel(building: VaultBuilding) -> void:
	if building != null and cook_auto_building_ids.has(building.building_id):
		cook_auto_vetoed[building.kind] = true
		cook_auto_building_ids.erase(building.building_id)
		cook_auto_building_id = cook_auto_building_ids[0] if not cook_auto_building_ids.is_empty() else -1


# Feast (north star slice 5): surplus meals become morale. At each keep-running day rollover, with
# meals at the Annex reserve + max(30, 2 per crew) or more and nobody hungry, every living resident
# eats 2 meals' worth of feast for +12 mood. Self-limiting: 5 crew spend 10 meals a day, more than two
# Grow Trays' surplus, so stock settles near the threshold instead of piling up. No save key.
const FEAST_MEALS_PER_CREW := 2
const FEAST_MOOD := 12.0
const FEAST_STOCK_FLOOR := 30
const FEAST_STATUS := "FEAST: %d meals shared · crew mood +%d"


func feast_threshold() -> int:
	return annex_reserve + maxi(FEAST_STOCK_FLOOR, FEAST_MEALS_PER_CREW * get_alive_count())


func _maybe_feast() -> bool:
	var alive := get_alive_count()
	if not keep_running or ended or alive <= 0 or food_system.meals < feast_threshold():
		return false
	for resident in residents:
		if resident.alive and resident.needs.food < ANNEX_HUNGRY_FOOD:
			return false
	var cost := FEAST_MEALS_PER_CREW * alive
	food_system.meals -= cost
	for resident in residents:
		if resident.alive:
			resident.needs.mood = minf(100.0, resident.needs.mood + FEAST_MOOD)
	status_message = FEAST_STATUS % [cost, roundi(FEAST_MOOD)]
	status_message_left = 4.0
	return true


# Construction goes first: the Annex waits for salvage while any blueprint is unbuilt.
func _blueprints_unbuilt() -> bool:
	for building in buildings:
		if not building.complete:
			return true
	return false


func annex_active() -> bool:
	return keep_running and not ended and not annex_done


func annex_progress() -> float:
	return float(annex_meals + annex_salvage) / float(ANNEX_MEALS + ANNEX_SALVAGE)


func set_annex_reserve(value: int) -> void:
	if away_active():
		return
	var previous := annex_reserve
	annex_reserve = clampi(value - value % ANNEX_RESERVE_STEP, ANNEX_RESERVE_MIN, ANNEX_RESERVE_MAX)
	if annex_reserve != previous:
		_refresh_milestone_status()


func _annex_crew_hungry() -> bool:
	for resident in residents:
		if resident.alive and resident.needs.food < ANNEX_HUNGRY_FOOD:
			return true
	return false


func _advance_annex(delta_seconds: float) -> void:
	# A paid Annex waiting on floor room re-checks every tick (done or not), so freeing room opens it.
	if annex_waiting_for_room():
		_reconcile_annex()
	if not annex_active():
		return
	_annex_trickle_left -= delta_seconds
	while _annex_trickle_left <= 0.0001:
		_annex_trickle_left += ANNEX_TRICKLE_INTERVAL
		food_system.add_salvage(1)
	_annex_tick_left -= delta_seconds
	while _annex_tick_left <= 0.0001 and not annex_done:
		_annex_tick_left += ANNEX_TICK
		if annex_meals < ANNEX_MEALS and food_system.meals > annex_reserve and not _annex_crew_hungry():
			food_system.meals -= 1
			annex_meals += 1
			if _away_running:
				_away_report.expansion_stage = 0
				_away_report.expansion_meals += 1
		if annex_salvage < ANNEX_SALVAGE and food_system.salvage > 0 and not _blueprints_unbuilt():
			food_system.salvage -= 1
			annex_salvage += 1
			if _away_running:
				_away_report.expansion_stage = 0
				_away_report.annex_salvage += 1
		_reconcile_annex()


func _reconcile_annex() -> void:
	if not annex_quotas_met() or (annex_done and annex_resident() != null):
		return
	if annex_resident() == null:
		var short := annex_room_short()
		if short > 0:
			_note_annex_room(short)
			return
	if annex_done:
		_grant_annex_payoff()
	else:
		annex_done = true
		_on_annex_completed()


func annex_quotas_met() -> bool:
	return annex_meals >= ANNEX_MEALS and annex_salvage >= ANNEX_SALVAGE


# The payoff is all or nothing: one free floor cell (not the hatch, a fixture or a stockpile zone)
# per fixture. Until then the paid Annex waits; nothing is saved, it is derived from the world.
func annex_room_short() -> int:
	return maxi(0, ANNEX_FIXTURES.size() - _annex_free_cell_count(ANNEX_FIXTURES.size()))


func annex_waiting_for_room() -> bool:
	return keep_running and not ended and annex_quotas_met() and annex_resident() == null


static func annex_room_cells_text(short: int) -> String:
	return "%d floor cell%s" % [short, "" if short == 1 else "s"]


func _note_annex_room(short: int) -> void:
	if short == _annex_room_noted:
		return
	_annex_room_noted = short
	status_message = ANNEX_ROOM_STATUS % annex_room_cells_text(short)
	status_message_left = 6.0


# Payoff (north star slice 3): the Annex opens with a bunk, a Grow Tray, a Nutrient Station and a
# Charge Node (food and power for one more mouth), and a fifth resident moves in. A seeded wing gives them the fifth trait slot when traits exist.
const ANNEX_RESIDENT_NAME := "Eko"
const ANNEX_RESIDENT_ID := 5
const ANNEX_FIXTURES := [VaultBuilding.Kind.BED, VaultBuilding.Kind.GROW_TRAY, VaultBuilding.Kind.KITCHEN, VaultBuilding.Kind.GENERATOR]
const ANNEX_WELCOME_SECONDS := 30.0
const ANNEX_OPEN_STATUS := "ANNEX OPEN: %s moves in. +Bunk, Grow Tray, Nutrient Station, Charge Node."
const ANNEX_ROOM_STATUS := "ANNEX READY: free %s for its bunk, Grow Tray, Nutrient Station and Charge Node."
var annex_welcome_left := 0.0
var _annex_room_noted := 0


func _on_annex_completed() -> void:
	_annex_room_noted = 0
	_grant_annex_payoff()
	_record_progress(true)
	annex_welcome_left = ANNEX_WELCOME_SECONDS
	status_message = ANNEX_OPEN_STATUS % ANNEX_RESIDENT_NAME
	status_message_left = 10.0


# Records x Keep Running seam: the Annex resident takes the next id after the wing's starting crew
# (5 on a plain wing; 6 on 03 where Fen is 5, or with VOLUNTEER where Gil is; 7 with both).
func annex_resident_id() -> int:
	return starting_crew_size(sublevel, wing_perk) + 1


# Records x Keep Running seam: a kept-running vault already recorded its win at the finish. Each
# new keep-running day raises best_day and a finished Annex sets the wing's annex badge (never
# grade stars: they grade the 7-day run). Away gains publish only after settlement.
# True only when a successful write raises this key across the Charter threshold.
func _record_progress(annex := false) -> bool:
	if not keep_running or _away_running or _restoring_keep_running or not records_enabled():
		return false
	var records := wing_records()
	var previous_rank := int(records.get_record(wing_seed, sublevel).get("best_rank", 0)) if contracts_done >= PRIME_COMPLETE_RANK else 0
	var written := records.record(wing_seed, true, null, clampi(keep_running_day(), 1, WingRecords.MAX_DAY), sublevel, annex, contracts_done)
	return written and previous_rank < PRIME_COMPLETE_RANK and contracts_done >= PRIME_COMPLETE_RANK


func annex_resident() -> VaultResident:
	for resident in residents:
		if resident.resident_id == annex_resident_id():
			return resident
	return null


# Idempotent: a vault that already has its Annex resident gets nothing twice. All or nothing: without a
# free cell for every fixture it grants nothing (the caller waits, see annex_room_short).
func _grant_annex_payoff() -> void:
	if annex_resident() != null or annex_room_short() > 0:
		return
	_spawn_crew_kit(annex_resident_id(), ANNEX_RESIDENT_NAME)
	if _away_running:
		_away_report.annex_opened = true


# The crew kit the Annex and every Deep Wing stage grant: the four ANNEX_FIXTURES on free cells and a
# new resident on the next free cell (or the chamber centre). Callers check room and idempotency.
func _spawn_crew_kit(resident_id: int, resident_name: String) -> VaultResident:
	var cells := _annex_free_cells(ANNEX_FIXTURES.size() + 1)
	for index in mini(ANNEX_FIXTURES.size(), cells.size()):
		_spawn_starting_fixture(ANNEX_FIXTURES[index], cells[index], false)
	var spawn_cell: Vector2i = cells[-1] if cells.size() > ANNEX_FIXTURES.size() else map_grid.get_chamber_center()
	var resident := VaultResident.new()
	resident_root.add_child(resident)
	resident.configure(resident_id, resident_name, spawn_cell, map_grid)
	resident.needs.food = 80.0
	resident.needs.rest = 80.0
	resident.died.connect(_on_resident_died)
	residents.append(resident)
	if has_method("apply_crew_traits"):
		call("apply_crew_traits")
	power_grid.recalculate(buildings)
	refresh_lighting(true)
	oxygen_system.refresh_rates(residents, buildings, breach_system.is_open())
	_refresh_milestone_status()
	return resident


func _annex_free_cells(count: int) -> Array[Vector2i]:
	var center := map_grid.get_chamber_center()
	var free: Array[Vector2i] = []
	for cell: Vector2i in map_grid.get_floor_cells():
		if cell == BreachSystem.HATCH_CELL or get_building_at(cell) != null or map_grid.stockpile_cells.has(cell):
			continue
		free.append(cell)
	free.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da := (a - center).length_squared()
		var db := (b - center).length_squared()
		return da < db or (da == db and (a.y < b.y or (a.y == b.y and a.x < b.x)))
	)
	return free.slice(0, count)


# Same cells as _annex_free_cells without the sort, stopping at `limit` (cheap enough every tick).
func _annex_free_cell_count(limit: int) -> int:
	var taken := {}
	for building in buildings:
		taken[building.cell] = true
	var count := 0
	for cell: Vector2i in map_grid.get_floor_cells():
		if cell == BreachSystem.HATCH_CELL or taken.has(cell) or map_grid.stockpile_cells.has(cell):
			continue
		count += 1
		if count >= limit:
			break
	return count


# --- Deep Wing ---------------------------------------------------------------------------------

func deep_wing_stages() -> int:
	return deep_wing_stages_for(sublevel, wing_perk)


static func deep_wing_numeral(stage_index: int) -> String:
	return DEEP_WING_NUMERALS[clampi(stage_index, 0, DEEP_WING_NUMERALS.size() - 1)]


# The stage being funded (or next to begin), 0-based; quotas index by it.
func deep_wing_meals_quota() -> int:
	return int(DEEP_WING_MEALS[mini(deep_wing_stage, DEEP_WING_MAX_STAGES - 1)])


func deep_wing_salvage_quota() -> int:
	return int(DEEP_WING_SALVAGE[mini(deep_wing_stage, DEEP_WING_MAX_STAGES - 1)])


func deep_wing_available() -> bool:
	return keep_running and not ended and annex_done and not deep_wing_active and deep_wing_stage < deep_wing_stages()


func deep_wing_progress() -> float:
	return float(deep_wing_meals + deep_wing_salvage) / float(deep_wing_meals_quota() + deep_wing_salvage_quota())


func deep_wing_quotas_met() -> bool:
	return deep_wing_active and deep_wing_meals >= deep_wing_meals_quota() and deep_wing_salvage >= deep_wing_salvage_quota()


func deep_wing_waiting_for_room() -> bool:
	return keep_running and not ended and deep_wing_quotas_met() and annex_room_short() > 0


# Oxygen headroom: one more living resident against the Air Recyclers powered now (breach loss ignored).
# A recruit that would bring the net to zero or below waits, so the vault can still recover from a dip.
func deep_wing_air_short() -> bool:
	var living := 1
	for resident: VaultResident in residents:
		if resident.alive:
			living += 1
	var powered := 0
	for building: VaultBuilding in buildings:
		if building.complete and building.powered and building.kind == VaultBuilding.Kind.AIR_RECYCLER:
			powered += 1
	var net := float(powered) * OxygenSystem.RECYCLER_OUTPUT_PER_SECOND - float(living) * OxygenSystem.CONSUMPTION_PER_RESIDENT_PER_SECOND
	return net <= 0.0001


# Quotas met, floor free, recruit not yet in: only the oxygen headroom holds the stage (the floor wait wins).
func deep_wing_waiting_for_air() -> bool:
	return (
		keep_running and not ended and deep_wing_quotas_met() and deep_wing_stage < deep_wing_stages()
		and annex_room_short() == 0 and get_resident_by_id(deep_wing_recruit_id(deep_wing_stage + 1)) == null
		and deep_wing_air_short()
	)


func deep_wing_recruit_id(stage_number: int) -> int:
	return annex_resident_id() + stage_number


func begin_deep_wing() -> bool:
	if not keep_running or ended or away_active() or not annex_done or deep_wing_active or deep_wing_stage >= deep_wing_stages():
		return false
	deep_wing_active = true
	deep_wing_meals = 0
	deep_wing_salvage = 0
	_deep_wing_tick_left = DEEP_WING_TICK
	_deep_wing_room_noted = 0
	_deep_wing_air_noted = false
	status_message = DEEP_WING_BEGUN_STATUS % [deep_wing_numeral(deep_wing_stage), deep_wing_salvage_quota(), deep_wing_meals_quota()]
	status_message_left = 6.0
	return true


# Same accumulator and tolerance as _advance_annex: each tick one meal (above the Annex reserve, nobody
# hungry) and one salvage (above the 24 floor, no unbuilt blueprint) move in, independently.
func _advance_deep_wing(delta_seconds: float) -> void:
	if not deep_wing_active or ended:
		return
	if deep_wing_quotas_met():
		_reconcile_deep_wing()
		return
	_deep_wing_tick_left -= delta_seconds
	while _deep_wing_tick_left <= 0.0001 and deep_wing_active:
		_deep_wing_tick_left += DEEP_WING_TICK
		if deep_wing_meals < deep_wing_meals_quota() and food_system.meals > annex_reserve and not _annex_crew_hungry():
			food_system.meals -= 1
			deep_wing_meals += 1
			if _away_running:
				_away_report.expansion_stage = deep_wing_stage + 1
				_away_report.expansion_meals += 1
		if deep_wing_salvage < deep_wing_salvage_quota() and food_system.salvage > DEEP_WING_SALVAGE_FLOOR and not _blueprints_unbuilt():
			food_system.salvage -= 1
			deep_wing_salvage += 1
			if _away_running:
				_away_report.expansion_stage = deep_wing_stage + 1
				_away_report.deep_wing_salvage += 1
		_reconcile_deep_wing()


# Payoff, all or nothing: with both quotas met it waits for four free floor cells, then the recruit
# and the crew kit arrive together. Idempotent across LOAD: an existing recruit is never spawned twice.
func _reconcile_deep_wing() -> void:
	if not keep_running or ended or not deep_wing_quotas_met() or deep_wing_stage >= deep_wing_stages():
		return
	var stage_number := deep_wing_stage + 1
	var recruit_id := deep_wing_recruit_id(stage_number)
	var recruit_name: String = DEEP_WING_NAMES[deep_wing_stage]
	var numeral := deep_wing_numeral(deep_wing_stage)
	if get_resident_by_id(recruit_id) == null:
		var short := annex_room_short()
		if short > 0:
			if short != _deep_wing_room_noted:
				_deep_wing_room_noted = short
				status_message = DEEP_WING_ROOM_STATUS % [numeral, annex_room_cells_text(short)]
				status_message_left = 6.0
			return
		if deep_wing_air_short():
			if not _deep_wing_air_noted:
				_deep_wing_air_noted = true
				status_message = DEEP_WING_AIR_STATUS % [numeral, recruit_name]
				status_message_left = 6.0
			return
		_spawn_crew_kit(recruit_id, recruit_name)
		status_message = DEEP_WING_OPEN_STATUS % [numeral, recruit_name]
		status_message_left = 10.0
		if _away_running:
			_away_report.recruits.append(recruit_name)
	deep_wing_stage = stage_number
	deep_wing_active = false
	deep_wing_meals = 0
	deep_wing_salvage = 0
	# The completed stage can no longer supply a future recruit, even on reconciliation.
	_refresh_milestone_status()
	_deep_wing_room_noted = 0
	_deep_wing_air_noted = false


func _snapshot_deep_wing_stage(snapshot: Dictionary) -> int:
	var deep: Variant = snapshot.get(DEEP_WING_KEY)
	if deep is Dictionary and _is_integer_in_range(deep.get("stage"), 0, DEEP_WING_MAX_STAGES):
		return int(deep.stage)
	return 0


func _valid_deep_wing_snapshot(snapshot: Dictionary) -> bool:
	var deep: Variant = snapshot[DEEP_WING_KEY]
	var annex: Variant = snapshot.get(ANNEX_KEY)
	if not snapshot.has(KEEP_RUNNING_KEY) or not annex is Dictionary or annex.get("done") != true:
		return false
	if not deep is Dictionary or deep.size() != 5:
		return false
	for key: String in ["version", "stage", "active", "meals", "salvage"]:
		if not deep.has(key):
			return false
	if not _is_integer_in_range(deep.version, DEEP_WING_VERSION, DEEP_WING_VERSION):
		return false
	var stages := deep_wing_stages_for(_snapshot_sublevel(snapshot), _snapshot_perk(snapshot))
	if not _is_integer_in_range(deep.stage, 0, mini(stages, DEEP_WING_MAX_STAGES)):
		return false
	if typeof(deep.active) != TYPE_BOOL:
		return false
	var stage := int(deep.stage)
	if bool(deep.active):
		if stage >= stages:
			return false
		return _is_integer_in_range(deep.meals, 0, int(DEEP_WING_MEALS[stage])) and _is_integer_in_range(deep.salvage, 0, int(DEEP_WING_SALVAGE[stage]))
	return _is_integer_in_range(deep.meals, 0, 0) and _is_integer_in_range(deep.salvage, 0, 0)



# --- Salvage contracts -----------------------------------------------------------------------------

# Price of contract n (1-based): the first ten as a table, then +400 each, never above 6000.
static func contract_salvage(n: int) -> int:
	if n <= CONTRACT_SALVAGE_TABLE.size():
		return int(CONTRACT_SALVAGE_TABLE[maxi(n, 1) - 1])
	return mini(CONTRACT_SALVAGE_CEILING, int(CONTRACT_SALVAGE_TABLE[-1]) + CONTRACT_SALVAGE_STEP * (n - CONTRACT_SALVAGE_TABLE.size()))


static func contract_seconds(n: int) -> float:
	return float(CONTRACT_SECONDS_TABLE[clampi(n, 1, CONTRACT_SECONDS_TABLE.size()) - 1])


static func contract_title(rank: int) -> String:
	if rank < CONTRACT_TITLES.size():
		return str(CONTRACT_TITLES[maxi(rank, 0)])
	return CONTRACT_PRIME_TITLE % (rank - (CONTRACT_TITLES.size() - 1))


static func reclaimer_cap_for(done: int, expansion := 0) -> int:
	return VaultBuilding.RECLAIMER_CAP + clampi(done, 0, CONTRACT_SLOT_RANKS) + clampi(expansion, 0, PRIME_TRACK_MAX)


func reclaimer_cap() -> int:
	return reclaimer_cap_for(contracts_done, prime_expansion)


func contracts_unlocked() -> bool:
	return keep_running and annex_done and deep_wing_stage == deep_wing_stages()


func contract_number() -> int:
	return contracts_done + 1


func contract_meals_floor() -> int:
	return CONTRACT_MEALS + maxi(annex_reserve, get_alive_count())


# The one sign gate (manual button, auto-sign, card and Next): "" when signable, else the first reason.
func contract_signable() -> String:
	if not contracts_unlocked() or ended or contract_active or contracts_done >= CONTRACT_MAX_DONE:
		return "closed"
	if food_system.salvage < contract_price(contract_number()) + CONTRACT_SALVAGE_FLOOR:
		return "salvage"
	if food_system.meals < contract_meals_floor():
		return "meals"
	if _blueprints_unbuilt():
		return "blueprint"
	if _annex_crew_hungry():
		return "hungry"
	return ""


func contract_seconds_left() -> float:
	return maxf(0.0, contract_duration(contract_number()) - contract_elapsed) if contract_active else 0.0


func sign_contract() -> bool:
	if away_active():
		return false
	return _sign_contract()


func set_contract_auto(on: bool) -> bool:
	if away_active() or not contracts_unlocked():
		return false
	contract_auto = on
	return true


func _showing_contract_done_status() -> bool:
	return status_message_left > 0.0 and _status_message_serial == _contract_done_status_serial


func _sign_contract(automatic := false) -> bool:
	if contract_signable() != "":
		return false
	var n := contract_number()
	var price := contract_price(n)
	food_system.salvage -= price
	food_system.meals -= CONTRACT_MEALS
	if _away_running:
		_away_report.contract_salvage += price
	contract_active = true
	contract_elapsed = 0.0
	var seconds := int(contract_duration(n))
	if not (automatic and not _away_running and _showing_contract_done_status()):
		status_message = CONTRACT_SIGNED_STATUS % [n, price, CONTRACT_MEALS, "%d:%02d" % [seconds / 60, seconds % 60]]
		status_message_left = 6.0
	return true


func _advance_contracts(delta_seconds: float) -> void:
	if ended or not contracts_unlocked():
		return
	if contract_active:
		contract_elapsed += delta_seconds
		if contract_elapsed >= contract_duration(contract_number()) - 0.0001:
			_complete_contract()
	if contract_auto and not contract_active and contract_signable() == "":
		_sign_contract(true)


# Exactly once per contract: rank up, a +10 mood payday for the living, and a Reclaimer slot at ranks 1-4.
func _complete_contract() -> void:
	var n := contract_number()
	contracts_done = mini(n, CONTRACT_MAX_DONE)
	var charter_star := _record_progress()
	contract_active = false
	contract_elapsed = 0.0
	for resident in residents:
		if resident.alive:
			resident.needs.mood = minf(100.0, resident.needs.mood + CONTRACT_PAYDAY_MOOD)
	status_message = CONTRACT_DONE_STATUS % [n, contracts_done, contract_title(contracts_done), contract_payoff_suffix(contracts_done, charter_marks)]
	if charter_star:
		status_message += " · CHARTER STAR"
	status_message_left = 10.0
	_contract_done_status_serial = _status_message_serial
	_refresh_milestone_status()
	if _away_running:
		_away_report.contracts.append(n)
	if vault_audio != null:
		vault_audio.contract_completed(charter_star)


func _contract_elapsed_tenths() -> int:
	return clampi(roundi(contract_elapsed * 10.0), 0, int(contract_seconds(contract_number()) * 10.0) - 1)


# The incoming save's contracts_done for its LOAD caps (0 without a valid key; never live state).
func _snapshot_contracts_done(snapshot: Dictionary) -> int:
	var contracts: Variant = snapshot.get(CONTRACTS_KEY)
	if contracts is Dictionary and _is_integer_in_range(contracts.get("done"), 0, CONTRACT_MAX_DONE):
		return int(contracts.done)
	return 0


# --- PRIME WORKS ---------------------------------------------------------------------------------

static func _prime_x(done: int) -> int:
	return clampi(done - CONTRACT_SLOT_RANKS, 0, PRIME_COMPLETE_RANK - CONTRACT_SLOT_RANKS)


static func prime_marks_earned_for(done: int) -> int:
	var x := _prime_x(done)
	return x - floori(x / 3.0)


static func prime_marks_entitled_for(done: int, charter: int) -> int:
	var earned := prime_marks_earned_for(done)
	return mini(2 * PRIME_TRACK_MAX, earned + (charter if earned > 0 else 0))


static func quick_turn_level_for(done: int) -> int:
	return floori(_prime_x(done) / 3.0)


func prime_marks_earned() -> int:
	return prime_marks_entitled_for(contracts_done, charter_marks)


func quick_turn_level() -> int:
	return quick_turn_level_for(contracts_done)


func prime_marks_available() -> int:
	return prime_marks_earned() - prime_expansion - prime_broker


func prime_works_complete() -> bool:
	return contracts_done >= PRIME_COMPLETE_RANK and prime_expansion >= PRIME_TRACK_MAX and prime_broker >= PRIME_TRACK_MAX


# True when a mark can buy a level right now (the WORKS button count and the Next step).
func prime_purchasable() -> bool:
	return prime_marks_available() > 0 and (prime_expansion < PRIME_TRACK_MAX or prime_broker < PRIME_TRACK_MAX)


# BROKER: 10 points off the base price per level, to the nearest 10 salvage, halves up (integer math).
static func contract_price_for(n: int, broker: int) -> int:
	return (contract_salvage(n) * (10 - clampi(broker, 0, PRIME_TRACK_MAX)) + 50) / 100 * 10


func contract_price(n: int) -> int:
	return contract_price_for(n, prime_broker)


# QUICK TURN: fixed by the contract number, so no purchase or rank change moves a running timer.
static func contract_duration(n: int) -> float:
	if n <= 2:
		return contract_seconds(n)
	return float(QUICK_TURN_SECONDS[quick_turn_level_for(n - 1)])


static func contract_payoff_suffix(rank: int, charter := 0) -> String:
	if rank <= CONTRACT_SLOT_RANKS:
		return CONTRACT_SLOT_SUFFIX
	var marks := prime_marks_entitled_for(rank, charter) - prime_marks_entitled_for(rank - 1, charter)
	if marks > 0:
		return PRIME_MARK_SUFFIX if marks == 1 else " · +%d Prime marks" % marks
	var step := QUICK_TURN_RANKS.find(rank)
	if step < 0:
		return ""
	var seconds := int(QUICK_TURN_SECONDS[step + 1])
	var suffix := PRIME_QUICK_TURN_SUFFIX % ("%d:%02d" % [seconds / 60, seconds % 60])
	return suffix


# One level per call; marks are free to spend but never while away, ended or before contracts open.
func buy_prime(track: String) -> bool:
	if not contracts_unlocked() or ended or away_active() or not track in PRIME_TRACKS:
		return false
	if prime_marks_available() <= 0:
		return false
	if track == "expansion":
		if prime_expansion >= PRIME_TRACK_MAX:
			return false
		prime_expansion += 1
		status_message = PRIME_EXPANSION_STATUS % [prime_expansion, reclaimer_cap()]
	else:
		if prime_broker >= PRIME_TRACK_MAX:
			return false
		prime_broker += 1
		status_message = PRIME_BROKER_STATUS % [prime_broker, prime_broker * PRIME_BROKER_STEP]
	status_message_left = 6.0
	return true


# The incoming save's EXPANSION level for its LOAD cap (0 without a valid key; never live state).
func _snapshot_prime_expansion(snapshot: Dictionary) -> int:
	var prime: Variant = snapshot.get(PRIME_WORKS_KEY)
	if prime is Dictionary and _is_integer_in_range(prime.get("expansion"), 0, PRIME_TRACK_MAX):
		return int(prime.expansion)
	return 0


func _valid_prime_works_snapshot(snapshot: Dictionary) -> bool:
	if not snapshot.has(CONTRACTS_KEY) or not _valid_contracts_snapshot(snapshot):
		return false
	var prime: Variant = snapshot[PRIME_WORKS_KEY]
	if not prime is Dictionary or prime.size() != 3:
		return false
	for key: String in ["version", "expansion", "broker"]:
		if not prime.has(key):
			return false
	if not _is_integer_in_range(prime.version, PRIME_WORKS_VERSION, PRIME_WORKS_VERSION):
		return false
	if not _is_integer_in_range(prime.expansion, 0, PRIME_TRACK_MAX) or not _is_integer_in_range(prime.broker, 0, PRIME_TRACK_MAX):
		return false
	var incoming_charter := 0
	var kr: Variant = snapshot.get(KEEP_RUNNING_KEY)
	if kr is Dictionary and kr.has("charter"):
		if not _is_integer_in_range(kr.charter, 1, WingRecords.CHARTER_MAX):
			return false
		incoming_charter = int(kr.charter)
	return int(prime.expansion) + int(prime.broker) <= prime_marks_entitled_for(_snapshot_contracts_done(snapshot), incoming_charter)


func _valid_contracts_snapshot(snapshot: Dictionary) -> bool:
	var contracts: Variant = snapshot[CONTRACTS_KEY]
	var annex: Variant = snapshot.get(ANNEX_KEY)
	if not snapshot.has(KEEP_RUNNING_KEY) or not annex is Dictionary or annex.get("done") != true:
		return false
	var deep: Variant = snapshot.get(DEEP_WING_KEY)
	if not deep is Dictionary or not _is_integer_in_range(deep.get("stage"), 0, DEEP_WING_MAX_STAGES):
		return false
	if int(deep.stage) != deep_wing_stages_for(_snapshot_sublevel(snapshot), _snapshot_perk(snapshot)):
		return false
	if not contracts is Dictionary or contracts.size() != 5:
		return false
	for key: String in ["version", "done", "active", "elapsed", "auto"]:
		if not contracts.has(key):
			return false
	if not _is_integer_in_range(contracts.version, CONTRACTS_VERSION, CONTRACTS_VERSION):
		return false
	if not _is_integer_in_range(contracts.done, 0, CONTRACT_MAX_DONE):
		return false
	if typeof(contracts.active) != TYPE_BOOL or typeof(contracts.auto) != TYPE_BOOL:
		return false
	if bool(contracts.active):
		if int(contracts.done) >= CONTRACT_MAX_DONE:
			return false
		return _is_integer_in_range(contracts.elapsed, 0, int(contract_seconds(int(contracts.done) + 1) * 10.0) - 1)
	return _is_integer_in_range(contracts.elapsed, 0, 0)


# --- FABRICATOR ------------------------------------------------------------------------------------

func fabricator_unlocked() -> bool:
	return keep_running and not ended and contracts_done >= FABRICATOR_UNLOCK_RANK


# The vault's one Fabricator, blueprint or complete (the cap counts both); null when none.
func get_fabricator() -> VaultBuilding:
	for building in buildings:
		if building.kind == VaultBuilding.Kind.FABRICATOR:
			return building
	return null


# Parts every remaining fit still needs: 6 per Reclaimer (complete or blueprint) below Mk III.
func fabricator_parts_needed() -> int:
	var needed := 0
	for building in buildings:
		if building.kind == VaultBuilding.Kind.RECLAIMER and building.upgrade_tier < RECLAIMER_TIER_MK3:
			needed += RECLAIMER_MK3_PARTS
	return needed


func fabricator_mk3_count() -> int:
	var count := 0
	for building in buildings:
		if building.kind == VaultBuilding.Kind.RECLAIMER and building.upgrade_tier >= RECLAIMER_TIER_MK3:
			count += 1
	return count


# Runs live and in the away replay, before contracts, so a batch gets first claim on spare salvage.
# A paid batch always finishes; a new one starts only above the 64 reserve of spendable salvage.
func _advance_fabricator(delta_seconds: float) -> void:
	var fab := get_fabricator()
	if ended or fab == null or not fab.complete:
		# Stored parts fit without a running (or any) Fabricator, like the manual fit.
		_auto_fit_reclaimers()
		_sync_fabricator_glow()
		return
	var running := fab.powered and not fab.manually_disabled
	if fabricator_batch_left > 0.0 and running:
		fabricator_batch_left -= delta_seconds
		if fabricator_batch_left <= 0.0001:
			fabricator_parts = mini(fabricator_parts + 1, FABRICATOR_PARTS_CAP)
			fabricator_batch_left = 0.0
			if _away_running:
				_away_report.fabricated_parts += 1
	# Finish a paid batch -> drain fits -> consider the next batch.
	_auto_fit_reclaimers()
	if (
		fabricator_batch_left == 0.0
		and running
		and fabricator_parts < FABRICATOR_PARTS_CAP
		and fabricator_parts < fabricator_parts_needed()
		and food_plan_spendable() >= FABRICATOR_BATCH_SALVAGE + FABRICATOR_RESERVE
	):
		var taken := food_system.take_salvage(FABRICATOR_BATCH_SALVAGE)
		if taken == FABRICATOR_BATCH_SALVAGE:
			fabricator_batch_left = FABRICATOR_BATCH_SECONDS
			if _away_running:
				_away_report.fabricator_salvage += FABRICATOR_BATCH_SALVAGE
		else:
			food_system.add_salvage(taken)
	_sync_fabricator_glow()


func _sync_fabricator_glow() -> void:
	var fab := get_fabricator()
	if fab == null:
		return
	# The paid batch only; the renderers gate on power and the switch live, so a toggle while paused shows at once.
	var glowing := fab.complete and fabricator_batch_left > 0.0
	if fab.fabricating != glowing:
		fab.fabricating = glowing
		fab.queue_redraw()


# One of the inspector's state lines for the Fabricator (line 2).
func fabricator_state_text() -> String:
	var fab := get_fabricator()
	var running := fab != null and fab.complete and fab.powered and not fab.manually_disabled
	if fabricator_batch_left > 0.0:
		var left := ceili(fabricator_batch_left - 0.0001)
		var clock := "%d:%02d" % [left / 60, left % 60]
		return ("Making part · %s left" % clock) if running else ("Unpowered: part paused at %s" % clock)
	if fabricator_parts >= FABRICATOR_PARTS_CAP:
		return "FULL %d/%d" % [fabricator_parts, FABRICATOR_PARTS_CAP]
	var needed := fabricator_parts_needed()
	if needed == 0:
		return "ALL RECLAIMERS FITTED"
	if fabricator_parts >= needed:
		return "PARTS COVER EVERY FIT"
	return "Waiting: needs %d free salvage" % (FABRICATOR_BATCH_SALVAGE + FABRICATOR_RESERVE)


# Inspector line 1: "PARTS 5/12 · 3/11 FITTED".
func fabricator_parts_text() -> String:
	return "PARTS %d/%d · %d/%d FITTED" % [fabricator_parts, FABRICATOR_PARTS_CAP, fabricator_mk3_count(), get_reclaimer_count()]


# Reclaimer Mk III: a narrow, parts-only fit beside the salvage Mk II (which stays untouched).
func can_fit_reclaimer_mk3(building_id: int) -> bool:
	var building := get_building_by_id(building_id)
	return (
		building != null
		and fabricator_unlocked()
		and not away_active()
		and building.kind == VaultBuilding.Kind.RECLAIMER
		and building.complete
		and not building.is_emergency_core
		and building.upgrade_tier == VaultBuilding.UPGRADE_TIER_MAX
		and fabricator_parts >= RECLAIMER_MK3_PARTS
	)


func fit_reclaimer_mk3(building_id: int) -> bool:
	if not can_fit_reclaimer_mk3(building_id):
		return false
	_apply_reclaimer_mk3(get_building_by_id(building_id))
	status_message = FABRICATOR_MK3_STATUS
	status_message_left = 4.0
	return true


# The one Mk III mutation (manual and auto): 6 parts, tier, the production fraction kept, recalcs.
func _apply_reclaimer_mk3(building: VaultBuilding) -> void:
	var fraction := building.production_progress / building.get_reclaim_seconds()
	fabricator_parts -= RECLAIMER_MK3_PARTS
	building.upgrade_tier = RECLAIMER_TIER_MK3
	building.production_progress = fraction * building.get_reclaim_seconds()
	building.queue_redraw()
	power_grid.recalculate(buildings)
	job_system.reconcile_recreation_state()
	oxygen_system.refresh_rates(residents, buildings, breach_system.is_open())


# Takes effect on the next simulation tick; never advances the Fabricator (no batch bought while paused).
func set_fabricator_auto(on: bool) -> bool:
	if away_active() or not fabricator_unlocked():
		return false
	fabricator_auto = on
	return true


# AUTO-FIT: silent, live and away. Target: complete non-core Mk II Reclaimers, powered and enabled
# first, then the lowest building_id (game.buildings is never reordered).
func _auto_fit_reclaimers() -> void:
	while fabricator_auto and fabricator_unlocked() and fabricator_parts >= RECLAIMER_MK3_PARTS:
		var target: VaultBuilding = null
		var target_running := false
		for building in buildings:
			if building.kind != VaultBuilding.Kind.RECLAIMER or not building.complete or building.is_emergency_core or building.upgrade_tier != VaultBuilding.UPGRADE_TIER_MAX:
				continue
			var running := building.powered and not building.manually_disabled
			if target == null or (running and not target_running) or (running == target_running and building.building_id < target.building_id):
				target = building
				target_running = running
		if target == null:
			return
		_apply_reclaimer_mk3(target)
		if _away_running:
			_away_report.auto_fitted += 1


# Paid batch: remaining time in tenths, rounded up (tolerance for 0.1 s float steps), 1..300; 0 for none.
func _fabricator_batch_tenths() -> int:
	if fabricator_batch_left <= 0.0:
		return 0
	return clampi(ceili(fabricator_batch_left * 10.0 - 0.001), 1, int(FABRICATOR_BATCH_SECONDS * 10.0))


# Exact schema, all against the INCOMING save (never live state).
func _valid_fabricator_snapshot(snapshot: Dictionary) -> bool:
	if not snapshot.has(KEEP_RUNNING_KEY) or _snapshot_contracts_done(snapshot) < FABRICATOR_UNLOCK_RANK:
		return false
	var fab: Variant = snapshot[FABRICATOR_KEY]
	# The legacy 3 keys, or those 3 plus a bool "auto" (slice 8, save version 3).
	if not fab is Dictionary or not (fab.size() == 3 or (fab.size() == 4 and typeof(fab.get("auto")) == TYPE_BOOL)):
		return false
	for key: String in ["version", "parts", "batch_left_tenths"]:
		if not fab.has(key):
			return false
	if not _is_integer_in_range(fab.version, FABRICATOR_VERSION, FABRICATOR_VERSION):
		return false
	if not _is_integer_in_range(fab.parts, 0, FABRICATOR_PARTS_CAP):
		return false
	if not _is_integer_in_range(fab.batch_left_tenths, 0, int(FABRICATOR_BATCH_SECONDS * 10.0)):
		return false
	if int(fab.batch_left_tenths) > 0:
		if int(fab.parts) >= FABRICATOR_PARTS_CAP:
			return false
		var complete_fab := false
		var building_data: Variant = snapshot.get("buildings")
		if building_data is Array:
			for entry: Variant in building_data:
				if entry is Dictionary and _is_integer_in_range(entry.get("kind"), VaultBuilding.Kind.FABRICATOR, VaultBuilding.Kind.FABRICATOR) and entry.get("complete") == true:
					complete_fab = true
		if not complete_fab:
			return false
	return true
