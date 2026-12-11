class_name VaultBuilding
extends Node2D

enum Kind { BED, LAMP, GENERATOR, GROW_TRAY, KITCHEN, STOCKPILE, AIR_RECYCLER, RECREATION_CONSOLE, MEDICAL_BED, RECLAIMER, FABRICATOR }
enum PowerPriority { CRITICAL, HIGH, NORMAL, LOW, OPTIONAL }

const KIND_NAMES := {
	Kind.BED: "Bunk",
	Kind.LAMP: "Lumen",
	Kind.GENERATOR: "Charge Node",
	Kind.GROW_TRAY: "Grow Tray",
	Kind.KITCHEN: "Nutrient Station",
	Kind.STOCKPILE: "Salvage Bay",
	Kind.AIR_RECYCLER: "Air Recycler",
	Kind.RECREATION_CONSOLE: "Rec Console",
	Kind.MEDICAL_BED: "Medical Bed",
	Kind.RECLAIMER: "Reclaimer",
	Kind.FABRICATOR: "Fabricator",
}
const COSTS := {
	Kind.BED: 8,
	Kind.LAMP: 5,
	Kind.GENERATOR: 18,
	Kind.GROW_TRAY: 12,
	Kind.KITCHEN: 10,
	Kind.STOCKPILE: 4,
	Kind.AIR_RECYCLER: 14,
	Kind.RECREATION_CONSOLE: 8,
	Kind.MEDICAL_BED: 8,
	Kind.RECLAIMER: 20,
	Kind.FABRICATOR: 60,
}
const POWER_DEMAND := {
	Kind.BED: 0,
	Kind.LAMP: 1,
	Kind.GENERATOR: 0,
	Kind.GROW_TRAY: 3,
	Kind.KITCHEN: 2,
	Kind.STOCKPILE: 0,
	Kind.AIR_RECYCLER: 3,
	Kind.RECREATION_CONSOLE: 1,
	Kind.MEDICAL_BED: 0,
	Kind.RECLAIMER: 3,
	Kind.FABRICATOR: 4,
}
const POWER_PRIORITY_NAMES := {
	PowerPriority.CRITICAL: "CRITICAL",
	PowerPriority.HIGH: "HIGH",
	PowerPriority.NORMAL: "NORMAL",
	PowerPriority.LOW: "LOW",
	PowerPriority.OPTIONAL: "OPTIONAL",
}

var building_id := 0
var kind: Kind = Kind.BED
var cell := Vector2i.ZERO
var complete := false
var delivered := 0
var construction_left := 6.0
var powered := false
var manually_disabled := false
# Perk Lumen flags are derived from the wing's perk, never saved.
var shed_first := false
var self_powered := false
var is_emergency_core := false
var production_progress := 0.0
var reserved_by := -1
# Fabricator only, derived each tick from game.fabricator_batch_left (never saved): drives the glow.
var fabricating := false
# Mid-game salvage sink (QA 2026-10-18c #3, slice 1): an explicit post-seal Mk II purchase.
# Tier 1 is every fixture as built; only a completed Grow Tray can reach tier 2.
const UPGRADE_TIER_BASE := 1
const UPGRADE_TIER_MAX := 2
const GROW_MK2_COST := 18
const GROW_MK2_SECONDS := 6.0
# Wing orders (QA 2026-10-18c #3, slice 2) unlock these Mk II fits; game.gd owns the unlock check.
const CHARGE_MK2_COST := 18
const CHARGE_MK2_OUTPUT := 10
const AIR_MK2_COST := 18
const AIR_MK2_POWER := 2
# Reclaimer (post-win only): +1 salvage per RECLAIM_SECONDS while powered; Mk II is open to every
# kept-running vault. At most RECLAIMER_CAP per vault, blueprints included (game.gd enforces it).
const RECLAIM_SECONDS := 8.0
const RECLAIMER_MK2_COST := 24
const RECLAIMER_MK2_SECONDS := 5.0
const RECLAIMER_CAP := 4
# Reclaimer Mk III (rank 13, slice 6): fitted for Fabricator parts, never salvage; Reclaimers only.
# UPGRADE_TIER_MAX stays 2 for every fixture and for the salvage Mk II offers.
const RECLAIMER_TIER_MK3 := 3
const RECLAIMER_MK3_SECONDS := 3.0
const UPGRADABLE_KINDS := [Kind.GROW_TRAY, Kind.GENERATOR, Kind.AIR_RECYCLER, Kind.RECLAIMER]
var upgrade_tier := UPGRADE_TIER_BASE


func configure(new_id: int, new_kind: Kind, new_cell: Vector2i, built := false) -> void:
	building_id = new_id
	kind = new_kind
	cell = new_cell
	position = MapGrid.offset_cell_to_world(cell)
	complete = built
	delivered = get_cost() if built else 0
	construction_left = 0.0 if built else get_build_time()
	queue_redraw()


func get_display_name() -> String:
	if is_emergency_core:
		return "Emergency Core"
	var base_name: String = KIND_NAMES.get(kind, "Fixture")
	if kind == Kind.RECLAIMER and upgrade_tier >= RECLAIMER_TIER_MK3:
		return base_name + " Mk III"
	return base_name + " Mk II" if upgrade_tier >= UPGRADE_TIER_MAX else base_name


func can_take_upgrade() -> bool:
	return kind in UPGRADABLE_KINDS and complete and not is_emergency_core and upgrade_tier < UPGRADE_TIER_MAX


func get_upgrade_cost() -> int:
	match kind:
		Kind.GROW_TRAY:
			return GROW_MK2_COST
		Kind.GENERATOR:
			return CHARGE_MK2_COST
		Kind.AIR_RECYCLER:
			return AIR_MK2_COST
		Kind.RECLAIMER:
			return RECLAIMER_MK2_COST
	return 0


# Seconds per raw food for this tray; Mk I keeps FoodSystem.GROW_SECONDS.
func get_grow_seconds() -> float:
	return GROW_MK2_SECONDS if upgrade_tier >= UPGRADE_TIER_MAX else FoodSystem.GROW_SECONDS


# Seconds per salvage for this Reclaimer.
func get_reclaim_seconds() -> float:
	if upgrade_tier >= RECLAIMER_TIER_MK3:
		return RECLAIMER_MK3_SECONDS
	return RECLAIMER_MK2_SECONDS if upgrade_tier >= UPGRADE_TIER_MAX else RECLAIM_SECONDS


func get_cost() -> int:
	return int(COSTS.get(kind, 0))


func get_deconstruct_refund() -> int:
	if is_emergency_core:
		return 0
	var invested := get_cost() + (get_upgrade_cost() if upgrade_tier >= UPGRADE_TIER_MAX else 0)
	return floori(float(invested) * 0.5)


func get_build_time() -> float:
	return 5.0 if kind in [Kind.LAMP, Kind.STOCKPILE, Kind.RECREATION_CONSOLE] else 8.0


func get_power_demand() -> int:
	if not complete or manually_disabled:
		return 0
	return get_base_power_demand()


func get_base_power_demand() -> int:
	if self_powered:
		return 0
	if kind == Kind.AIR_RECYCLER and upgrade_tier >= UPGRADE_TIER_MAX:
		return AIR_MK2_POWER
	return int(POWER_DEMAND.get(kind, 0))


func is_power_consumer() -> bool:
	return get_base_power_demand() > 0


func get_power_priority_name() -> String:
	return str(POWER_PRIORITY_NAMES.get(get_power_priority(), "NORMAL"))


func get_power_priority() -> PowerPriority:
	return PowerPriority.OPTIONAL if shed_first else get_default_power_priority(kind)


# Inside the OPTIONAL tier the Fabricator sheds first, then Reclaimers, then everything else.
func shed_rank_in_tier() -> int:
	match kind:
		Kind.FABRICATOR: return 2
		Kind.RECLAIMER: return 1
	return 0


static func get_default_power_priority(building_kind: int) -> PowerPriority:
	match building_kind:
		Kind.AIR_RECYCLER: return PowerPriority.CRITICAL
		Kind.LAMP: return PowerPriority.HIGH
		Kind.KITCHEN: return PowerPriority.NORMAL
		Kind.GROW_TRAY: return PowerPriority.LOW
		Kind.RECREATION_CONSOLE: return PowerPriority.OPTIONAL
		Kind.RECLAIMER: return PowerPriority.OPTIONAL
		Kind.FABRICATOR: return PowerPriority.OPTIONAL
	return PowerPriority.NORMAL


func get_power_output() -> int:
	if not complete or kind != Kind.GENERATOR:
		return 0
	if is_emergency_core:
		return 2
	return CHARGE_MK2_OUTPUT if upgrade_tier >= UPGRADE_TIER_MAX else 7


func needs_supply() -> bool:
	return not complete and delivered < get_cost()


func is_supplied() -> bool:
	return delivered >= get_cost()


func add_delivery(amount: int) -> int:
	var accepted: int = mini(amount, get_cost() - delivered)
	delivered += accepted
	queue_redraw()
	return accepted


func apply_build_work(amount: float) -> bool:
	if complete or not is_supplied():
		return false
	construction_left = maxf(0.0, construction_left - amount)
	if construction_left <= 0.0:
		complete = true
		reserved_by = -1
	queue_redraw()
	return complete


func serialize() -> Dictionary:
	return {
		"id": building_id,
		"kind": int(kind),
		"cell": [cell.x, cell.y],
		"complete": complete,
		"delivered": delivered,
		"construction_left": construction_left,
		"powered": powered,
		"manually_disabled": manually_disabled,
		"is_emergency_core": is_emergency_core,
		"production_progress": production_progress,
		"upgrade_tier": upgrade_tier,
	}


func deserialize(data: Dictionary) -> void:
	var saved_cell: Array = data.get("cell", [0, 0])
	configure(int(data.get("id", 0)), int(data.get("kind", Kind.BED)) as Kind, Vector2i(int(saved_cell[0]), int(saved_cell[1])), bool(data.get("complete", false)))
	delivered = int(data.get("delivered", 0))
	construction_left = float(data.get("construction_left", get_build_time()))
	powered = bool(data.get("powered", false))
	manually_disabled = bool(data.get("manually_disabled", false))
	is_emergency_core = bool(data.get("is_emergency_core", false))
	production_progress = float(data.get("production_progress", 0.0))
	upgrade_tier = int(data.get("upgrade_tier", UPGRADE_TIER_BASE))
	queue_redraw()


func _draw() -> void:
	var size := float(MapGrid.TILE_SIZE)
	var rect := Rect2(Vector2(-size * 0.42, -size * 0.42), Vector2.ONE * size * 0.84)
	var base_color := _kind_color()
	if not complete:
		draw_rect(rect, Color(base_color, 0.24))
		draw_rect(rect, Color(base_color, 0.85), false, 2.0)
		var ratio := float(delivered) / maxf(1.0, float(get_cost()))
		draw_rect(Rect2(rect.position + Vector2(2, rect.size.y - 4), Vector2((rect.size.x - 4) * ratio, 2)), base_color)
		return
	draw_rect(rect, Color("17242b"))
	draw_rect(rect, base_color, false, 2.0)
	match kind:
		Kind.MEDICAL_BED:
			draw_rect(Rect2(-8, -7, 16, 14), Color("d8dde0"))
			draw_line(Vector2(-5, 0), Vector2(5, 0), Color("71c7b5"), 3.0)
			draw_line(Vector2(0, -5), Vector2(0, 5), Color("71c7b5"), 3.0)
		Kind.BED:
			draw_rect(Rect2(-8, -7, 16, 14), Color("6f91a3"))
			draw_rect(Rect2(-7, -6, 5, 12), Color("d8dde0"))
		Kind.LAMP:
			draw_circle(Vector2.ZERO, 6.0, Color("ffe49a") if powered else Color("665f4c"))
			draw_circle(Vector2.ZERO, 8.0, Color(1.0, 0.88, 0.45, 0.2) if powered else Color.TRANSPARENT)
		Kind.GENERATOR:
			draw_circle(Vector2.ZERO, 7.0, Color("68d7c2"))
			draw_line(Vector2(-5, 0), Vector2(5, 0), Color("102026"), 2.0)
			draw_line(Vector2(0, -5), Vector2(0, 5), Color("102026"), 2.0)
		Kind.GROW_TRAY:
			draw_rect(Rect2(-8, -6, 16, 12), Color("466c55"))
			draw_circle(Vector2(-4, 0), 2.5, Color("8dcc76"))
			draw_circle(Vector2(4, 0), 2.5, Color("8dcc76"))
		Kind.KITCHEN:
			draw_rect(Rect2(-7, -7, 14, 14), Color("b7c3c6"))
			draw_circle(Vector2.ZERO, 4.0, Color("3a555e"))
		Kind.STOCKPILE:
			draw_rect(Rect2(-8, -7, 7, 6), Color("b78b52"))
			draw_rect(Rect2(1, 1, 7, 6), Color("b78b52"))
		Kind.AIR_RECYCLER:
			draw_circle(Vector2.ZERO, 8.0, Color("8fcbd3"))
			draw_circle(Vector2.ZERO, 3.0, Color("24434a"))
			for direction in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
				draw_line(direction * 3.0, direction * 7.0, Color("24434a"), 2.0)
		Kind.RECREATION_CONSOLE:
			var screen_color := Color("83dfc4") if powered else Color("4d5f5b")
			draw_rect(Rect2(-8, -7, 16, 13), Color("513b5b"))
			draw_rect(Rect2(-6, -5, 12, 7), screen_color)
			draw_circle(Vector2(-4, 7), 1.5, Color("efc56b"))
			draw_circle(Vector2(4, 7), 1.5, Color("8faeb7"))
		Kind.RECLAIMER:
			draw_rect(Rect2(-8, -7, 16, 14), Color("8a6a2e"))
			draw_rect(Rect2(-5, -4, 10, 8), Color("efc56b") if powered else Color("6b5a35"))
			if upgrade_tier >= RECLAIMER_TIER_MK3:
				draw_line(Vector2(-8, 6), Vector2(8, 6), Color("e8f4f6"), 2.0)
		Kind.FABRICATOR:
			draw_rect(Rect2(-8, -7, 16, 14), Color("4f5f73"))
			draw_rect(Rect2(-6, -5, 5, 10), Color("9fb4c8"))
			draw_rect(Rect2(1, -5, 5, 10), Color("9fb4c8"))
			draw_rect(Rect2(-6, 5, 12, 2), Color("7fe0ff") if powered and fabricating and not manually_disabled else Color("33404c"))
	if get_base_power_demand() > 0 and manually_disabled:
		draw_rect(rect.grow(-3.0), Color(0.11, 0.16, 0.18, 0.68))
		draw_line(Vector2(-6, 0), Vector2(6, 0), Color("8faeb7"), 2.0)
	elif get_power_demand() > 0 and not powered:
		draw_line(Vector2(-7, -7), Vector2(7, 7), Color("ef5a54"), 2.0)
		draw_line(Vector2(7, -7), Vector2(-7, 7), Color("ef5a54"), 2.0)


func _kind_color() -> Color:
	match kind:
		Kind.BED: return Color("78a3b8")
		Kind.LAMP: return Color("f0ca68")
		Kind.GENERATOR: return Color("62cdb9")
		Kind.GROW_TRAY: return Color("74b76c")
		Kind.KITCHEN: return Color("d5d9d7")
		Kind.STOCKPILE: return Color("b78b52")
		Kind.AIR_RECYCLER: return Color("8fcbd3")
		Kind.RECREATION_CONSOLE: return Color("b48ac4")
		Kind.RECLAIMER: return Color("efc56b")
		Kind.FABRICATOR: return Color("9fb4c8")
	return Color.WHITE
