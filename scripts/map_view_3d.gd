class_name MapView3D
extends Node3D

## Placeholder 3D play surface. MapGrid remains logic authority (including hex BFS
## find_path). This node only mirrors tiles/actors for Camera3D viewing and
## screen→hex picking. Colonists use a single CapsuleMesh pill — nothing else.

const ROCK_HEIGHT := 6.0
const FLOOR_HEIGHT := 0.55
const DIG_HEIGHT := 5.2
const CAMERA_HEIGHT := 170.0
const CAMERA_BACK := 200.0
const CAMERA_SIDE := 30.0
const HEX_MESH_YAW_DEGREES := 0.0
const COLONIST_RADIUS := 2.4
const COLONIST_HEIGHT := 13.0
## Every fixture stays within |x| <= 6.0 of its cell centre, so a capsule lying along Z at
## 8.7 clears it by 0.3 and still ends inside its own hex (|x| <= 11.1 < 12, |z| <= 6.5 < 6.93).
const FLOOR_SLEEPER_SIDE_OFFSET := 8.7
const BUNK_MATTRESS_TOP := 3.90
const MEDICAL_MATTRESS_TOP := 4.40
# Pending food at an occupied source waits on the floor toward the camera (+Z),
# FOOD_SOURCE_FRONT_MARGIN (half the 2.4 box + a 0.3 gap) past that fixture's
# front face, so camera-side rock hides as little of it as possible. Never
# nearer than a resident on the cell allows, never past 9.0 (inside the hex).
const FOOD_SOURCE_FRONT_MARGIN := 1.5
const FOOD_SOURCE_MAX_OFFSET := 9.0
# A fixture on the camera-side diagonal (SE or SW neighbour) hides part of that
# box from many camera positions. With exactly one of the two occupied, the box
# slides sideways toward the free diagonal: 7.5 west (past its own fixture's
# flank, fixtures span |x| <= 6.0) or 4.0 east (enough for the SW case, and it
# stays clear of a floor sleeper lying beside the fixture at +8.7). Both or
# neither occupied: it stays centred.
const FOOD_SOURCE_NUDGE_WEST := 7.5
const FOOD_SOURCE_NUDGE_EAST := 4.0

var map_grid: MapGrid
var lighting_system: LightingSystem

@onready var camera_3d: Camera3D = $Camera3D
@onready var hex_root: Node3D = $HexRoot
@onready var actor_root: Node3D = $ActorRoot
@onready var fixture_root: Node3D = $FixtureRoot
@onready var marker_root: Node3D = $MarkerRoot

var _last_map_signature := ""
var _resident_proxies: Dictionary = {}
var _building_proxies: Dictionary[int, Node3D] = {}
var _build_ghost_root: Node3D
var _build_ghost: Node3D
var _build_ghost_kind := -1
var _rubble_props: Dictionary = {}
var _food_props: Dictionary = {}
var _food_front_offsets: Dictionary = {}
var _hatch_proxy: MeshInstance3D
var _shared_hex_mesh: CylinderMesh
var _mat_rock: StandardMaterial3D
var _mat_rock_border: StandardMaterial3D
var _mat_vein: StandardMaterial3D
var _mat_wall: StandardMaterial3D
var _wall_rock_meshes: Dictionary = {}
var _chamber_fill: OmniLight3D
var _mat_floor: StandardMaterial3D
var _mat_floor_dark: StandardMaterial3D
var _mat_floor_lit: StandardMaterial3D
var _mat_dig: StandardMaterial3D
var _mat_zone: StandardMaterial3D
var _mat_hover_ok: StandardMaterial3D
var _mat_hover_bad: StandardMaterial3D
var _mat_colonist: StandardMaterial3D
var _mat_colonist_uneasy: StandardMaterial3D
var _mat_colonist_break: StandardMaterial3D
var _mat_colonist_selected: StandardMaterial3D
var _mat_colonist_dead: StandardMaterial3D
var _mat_hatch: StandardMaterial3D
var _breach_alarm: OmniLight3D
var _supply_cache_marker: Node3D


func _ready() -> void:
	_ensure_materials()
	_build_ghost_root = Node3D.new()
	_build_ghost_root.name = "BuildGhostRoot"
	add_child(_build_ghost_root)
	var sun := get_node_or_null("Sun") as DirectionalLight3D
	if sun != null:
		sun.light_energy = 0.32
	_chamber_fill = OmniLight3D.new()
	_chamber_fill.name = "ChamberFill"
	_chamber_fill.light_color = Color(1.0, 0.82, 0.62)
	_chamber_fill.light_energy = 0.65
	_chamber_fill.omni_range = 210.0
	_chamber_fill.omni_attenuation = 0.8
	# Presentation only: this light never participates in Lumen coverage.
	var chamber_center := MapGrid.offset_cell_to_world(MapGrid.CHAMBER.get_center())
	_chamber_fill.position = Vector3(chamber_center.x, 42.0, chamber_center.y)
	add_child(_chamber_fill)
	if camera_3d:
		camera_3d.current = true


func get_hex_prism_radius() -> float:
	_ensure_materials()
	return _shared_hex_mesh.top_radius


func get_hex_mesh_yaw_degrees() -> float:
	return HEX_MESH_YAW_DEGREES


func setup(grid: MapGrid, lighting: LightingSystem = null) -> void:
	map_grid = grid
	lighting_system = lighting
	_ensure_materials()
	rebuild_map(true)


## Presentation only: a pulsing beacon over the hatch while a breach is live. It never feeds Lumen coverage.
## WARNING pulses amber at 1 Hz, OPEN pulses red at 2 Hz; patch progress quiets it to half strength.
static func breach_alarm_energy(phase: BreachSystem.Phase, patch_work_left: float, seconds: float) -> float:
	if phase != BreachSystem.Phase.WARNING and phase != BreachSystem.Phase.OPEN:
		return 0.0
	var hz := 1.0 if phase == BreachSystem.Phase.WARNING else 2.0
	var peak := 1.8 if phase == BreachSystem.Phase.WARNING else 3.0
	var progress := clampf(1.0 - patch_work_left / BreachSystem.PATCH_WORK_SECONDS, 0.0, 1.0)
	var wave := 0.5 + 0.5 * sin(TAU * hz * seconds)
	return peak * (0.35 + 0.65 * wave) * (1.0 - 0.5 * progress)


func _sync_breach_alarm(phase: BreachSystem.Phase, patch_work_left: float, seconds: float) -> void:
	var energy := breach_alarm_energy(phase, patch_work_left, seconds)
	if _breach_alarm == null or not is_instance_valid(_breach_alarm):
		if energy <= 0.0:
			return
		_breach_alarm = OmniLight3D.new()
		_breach_alarm.name = "BreachAlarm"
		_breach_alarm.omni_range = 72.0
		_breach_alarm.omni_attenuation = 1.2
		var hatch_center := MapGrid.offset_cell_to_world(BreachSystem.HATCH_CELL)
		_breach_alarm.position = Vector3(hatch_center.x, 14.0, hatch_center.y)
		marker_root.add_child(_breach_alarm)
	_breach_alarm.light_color = Color("EFC56B") if phase == BreachSystem.Phase.WARNING else Color("EF6860")
	_breach_alarm.light_energy = energy
	_breach_alarm.visible = energy > 0.0


func _ensure_materials() -> void:
	if _shared_hex_mesh == null:
		_shared_hex_mesh = CylinderMesh.new()
		_shared_hex_mesh.top_radius = MapGrid.HEX_SIZE
		_shared_hex_mesh.bottom_radius = MapGrid.HEX_SIZE
		_shared_hex_mesh.height = 1.0
		_shared_hex_mesh.radial_segments = 6
		_shared_hex_mesh.rings = 1
	if _mat_rock == null:
		_mat_rock = _make_terrain_mat(Color(0.16, 0.14, 0.13))
		_mat_rock_border = _make_terrain_mat(Color(0.125, 0.12, 0.11))
		# Wing-seed salvage veins: copper-streaked rock that yields double rubble.
		_mat_vein = _make_terrain_mat(Color(0.42, 0.27, 0.15))
		_mat_floor = _make_terrain_mat(Color(0.43, 0.42, 0.39))
		_mat_floor_dark = _make_terrain_mat(Color(0.27, 0.26, 0.24))
		_mat_floor_lit = _make_terrain_mat(_mat_floor.albedo_color.lerp(Color(1.0, 0.78, 0.28), 0.12))
		_mat_wall = _make_terrain_mat(Color(0.36, 0.35, 0.32))
		_mat_dig = _make_mat(Color(0.85, 0.55, 0.18))
		_mat_zone = _make_mat(Color(0.28, 0.62, 0.70))
		_mat_hover_ok = _make_mat(Color(0.35, 0.85, 0.65))
		_mat_hover_bad = _make_mat(Color(0.90, 0.30, 0.28))
		_mat_colonist = _make_mat(Color(0.44, 0.78, 0.71))
		_mat_colonist_uneasy = _make_mat(Color("a68462"))
		_mat_colonist_break = _make_mat(Color("ef5a54"))
		_mat_colonist_selected = _make_mat(Color(0.96, 0.78, 0.30))
		_mat_colonist_dead = _make_mat(Color(0.38, 0.41, 0.42))
		_mat_hatch = _make_mat(Color(0.75, 0.35, 0.28))


func _make_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


func _make_terrain_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.metallic = 0.0
	mat.roughness = 0.95
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


# Static, readable marker: no pulsing or simulation effects.
func _sync_supply_cache_marker() -> void:
	if _supply_cache_marker == null and map_grid.supply_cache_visible:
		_supply_cache_marker = Node3D.new()
		_supply_cache_marker.name = "SupplyCache"
		var crate := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(8.0, 5.0, 6.0)
		crate.mesh = box
		crate.material_override = _make_mat(Color("efc56b"))
		_supply_cache_marker.add_child(crate)
		var label := Label3D.new()
		label.text = "DAY-4 CACHE"
		label.font_size = 32
		label.pixel_size = 0.15
		label.position.y = 9.0
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_supply_cache_marker.add_child(label)
		marker_root.add_child(_supply_cache_marker)
	if _supply_cache_marker != null:
		_supply_cache_marker.visible = map_grid.supply_cache_visible
		var center := map_grid.cell_to_world(map_grid.supply_cache_cell)
		_supply_cache_marker.position = Vector3(center.x, _terrain_top(map_grid.supply_cache_cell) + 3.0, center.y)


func rebuild_map(force := false) -> void:
	if map_grid == null:
		return
	_ensure_materials()
	_sync_build_ghost()
	_sync_supply_cache_marker()
	var signature := _map_signature()
	if not force and signature == _last_map_signature:
		return
	_last_map_signature = signature
	for child in hex_root.get_children():
		child.queue_free()
	for y in MapGrid.HEIGHT:
		for x in MapGrid.WIDTH:
			var cell := Vector2i(x, y)
			var prism := _make_hex_instance(cell)
			hex_root.add_child(prism)
			if map_grid.get_tile(cell) == MapGrid.Tile.ROCK:
				_add_perimeter_walls(cell, prism)


## Occupancy is presentation-only; non-build tools retain MapGrid's rules.
func _is_view_preview_valid(tool: String, cell: Vector2i) -> bool:
	if not map_grid.is_preview_valid(tool, cell):
		return false
	if VaultGame.BUILD_KIND_BY_TOOL.has(tool):
		var game := get_parent() as VaultGame
		return game != null and game.get_building_at(cell) == null
	return true


func _sync_build_ghost() -> void:
	var tool := map_grid.preview_tool
	if not VaultGame.BUILD_KIND_BY_TOOL.has(tool):
		if _build_ghost != null:
			_build_ghost.hide()
		return
	var kind := int(VaultGame.BUILD_KIND_BY_TOOL[tool])
	if _build_ghost == null or _build_ghost_kind != kind:
		if _build_ghost != null:
			_build_ghost_root.remove_child(_build_ghost)
			_build_ghost.free()
		_build_ghost = _make_building_proxy(kind)
		_build_ghost_kind = kind
		_apply_build_ghost_materials(_build_ghost)
		_build_ghost_root.add_child(_build_ghost)
	if not _is_view_preview_valid(tool, map_grid.hover_cell):
		_build_ghost.hide()
		return
	var center := map_grid.cell_to_world(map_grid.hover_cell)
	_build_ghost.position = Vector3(center.x, FLOOR_HEIGHT, center.y)
	_build_ghost.scale = Vector3.ONE
	_build_ghost.show()


func _apply_build_ghost_materials(assembly: Node3D) -> void:
	for part: MeshInstance3D in assembly.get_children():
		var mat := part.material_override as StandardMaterial3D
		var color: Color = part.get_meta("original_albedo", mat.albedo_color)
		color.a = 0.55
		mat.albedo_color = color
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.emission = Color.BLACK
		mat.emission_energy_multiplier = 0.0
		mat.emission_enabled = false


# The same yaw-0, pointy-top vertices as CylinderMesh, at full HEX_SIZE.
func _hex_vertex(index: int) -> Vector2:
	var angle := index * PI / 3.0
	return Vector2(sin(angle), cos(angle)) * MapGrid.HEX_SIZE


func _add_perimeter_walls(cell: Vector2i, prism: MeshInstance3D) -> void:
	var wall_height := prism.scale.y - FLOOR_HEIGHT
	if wall_height <= 0.0001:
		return
	var center := map_grid.cell_to_world(cell)
	var edge_mask := 0
	for edge in 6:
		var a := _hex_vertex(edge)
		var b := _hex_vertex(edge + 1)
		var midpoint := (a + b) * 0.5
		# Twice the edge midpoint is the neighboring cell's center offset.
		var neighbor := map_grid.world_to_cell(center + midpoint * 2.0)
		if not map_grid.is_walkable(neighbor):
			continue
		edge_mask |= 1 << edge
		var wall := MeshInstance3D.new()
		wall.name = "ConcreteWall_%d_%d_%d" % [cell.x, cell.y, edge]
		var box := BoxMesh.new()
		const THICKNESS := 0.18
		box.size = Vector3(a.distance_to(b), wall_height, THICKNESS)
		wall.mesh = box
		wall.material_override = _mat_wall
		var wall_center := center + midpoint - midpoint.normalized() * THICKNESS * 0.5
		wall.position = Vector3(wall_center.x, FLOOR_HEIGHT + wall_height * 0.5, wall_center.y)
		var tangent := b - a
		wall.rotation.y = atan2(-tangent.y, tangent.x)
		hex_root.add_child(wall)
	if edge_mask != 0:
		# Keep the prism's top (including orange dig feedback) and all exterior
		# faces. Omit only sides behind concrete to avoid coplanar z-fighting.
		prism.mesh = _rock_mesh_with_walls(edge_mask)


func _rock_mesh_with_walls(edge_mask: int) -> ArrayMesh:
	if _wall_rock_meshes.has(edge_mask):
		return _wall_rock_meshes[edge_mask]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for edge in 6:
		var a := _hex_vertex(edge)
		var b := _hex_vertex(edge + 1)
		var bottom_a := Vector3(a.x, -0.5, a.y)
		var bottom_b := Vector3(b.x, -0.5, b.y)
		var top_a := Vector3(a.x, 0.5, a.y)
		var top_b := Vector3(b.x, 0.5, b.y)
		_add_terrain_triangle(surface, Vector3(0.0, 0.5, 0.0), top_a, top_b, Vector3.UP)
		_add_terrain_triangle(surface, Vector3(0.0, -0.5, 0.0), bottom_b, bottom_a, Vector3.DOWN)
		if edge_mask & (1 << edge) == 0:
			var normal := Vector3(a.x + b.x, 0.0, a.y + b.y).normalized()
			_add_terrain_triangle(surface, bottom_a, top_a, top_b, normal)
			_add_terrain_triangle(surface, bottom_a, top_b, bottom_b, normal)
	var mesh := surface.commit()
	_wall_rock_meshes[edge_mask] = mesh
	return mesh


func _add_terrain_triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3) -> void:
	surface.set_normal(normal)
	surface.add_vertex(a)
	# Godot uses clockwise front faces; keep the supplied outward normal.
	surface.add_vertex(c)
	surface.add_vertex(b)


func _dig_bucket(cell: Vector2i) -> int:
	var progress := float(map_grid.dig_progress.get(cell, 0.0))
	return floori(clampf(progress / 8.0, 0.0, 1.0) * 8.0)


## Rendered prism height. _make_hex_instance and picking share it, so hit tests
## always match what is drawn (rock, partly dug rock, hovered rock, floor).
func _terrain_top(cell: Vector2i) -> float:
	if map_grid.get_tile(cell) != MapGrid.Tile.ROCK:
		return FLOOR_HEIGHT
	var height := lerpf(DIG_HEIGHT, FLOOR_HEIGHT, _dig_bucket(cell) / 8.0) if map_grid.dig_marks.has(cell) else ROCK_HEIGHT
	if cell == map_grid.hover_cell and map_grid.preview_tool != "select" and not map_grid.dig_marks.has(cell):
		height = maxf(height, DIG_HEIGHT)
	return height


func _map_signature() -> String:
	var hover := map_grid.hover_cell
	var dig_cells := map_grid.dig_marks.keys()
	dig_cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y * MapGrid.WIDTH + a.x < b.y * MapGrid.WIDTH + b.x)
	var dig_bits := PackedStringArray()
	for cell: Vector2i in dig_cells:
		dig_bits.append("%d,%d,%d" % [cell.x, cell.y, _dig_bucket(cell)])
	var zone_bits := map_grid.stockpile_cells.size()
	# The lit-cell revision, not the lit count: an equal-size reallocation must rebuild.
	var lighting_revision := -1
	var overlay_bits := 0
	if lighting_system != null and is_instance_valid(lighting_system):
		lighting_revision = lighting_system.get_coverage_revision()
		overlay_bits = int(lighting_system.is_coverage_overlay_visible())
	return "%d:%s:%d:%d:%d:%s:%d:%d:%d" % [
		map_grid.topology_revision,
		";".join(dig_bits),
		zone_bits,
		hover.x,
		hover.y,
		map_grid.preview_tool,
		lighting_revision,
		overlay_bits,
		int(_is_view_preview_valid(map_grid.preview_tool, hover)),
	]


func _make_hex_instance(cell: Vector2i) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = _shared_hex_mesh
	var center := map_grid.cell_to_world(cell)
	var height := _terrain_top(cell)
	var mat := _mat_floor
	var is_rock := map_grid.get_tile(cell) == MapGrid.Tile.ROCK
	if is_rock:
		if map_grid.is_border(cell):
			mat = _mat_rock_border
		elif map_grid.dig_marks.has(cell):
			mat = _mat_dig
		elif map_grid.is_vein(cell):
			mat = _mat_vein
		else:
			mat = _mat_rock
	else:
		if lighting_system != null and is_instance_valid(lighting_system) and lighting_system.is_coverage_overlay_visible():
			mat = _mat_floor_lit if lighting_system.is_cell_lit(cell) else _mat_floor_dark
		elif map_grid.stockpile_cells.has(cell):
			mat = _mat_zone
		elif lighting_system != null and is_instance_valid(lighting_system) and lighting_system.is_floor_dark(cell):
			mat = _mat_floor_dark
		else:
			mat = _mat_floor
	if (
		map_grid.preview_tool == "lamp"
		and _is_view_preview_valid("lamp", map_grid.hover_cell)
		and map_grid.is_walkable(cell)
		and LightingSystem.is_cell_in_lumen_range(cell, map_grid.hover_cell)
	):
		mat = _mat_hover_ok
	if cell == map_grid.hover_cell and map_grid.preview_tool != "select":
		mat = _mat_hover_ok if _is_view_preview_valid(map_grid.preview_tool, cell) else _mat_hover_bad
	instance.scale = Vector3(1.0, height, 1.0)
	instance.position = Vector3(center.x, height * 0.5, center.y)
	# CylinderMesh vertices sit on ±Z at yaw 0. World Z is the row axis, so yaw 0 is pointy-top and matches odd-r centers. +30° would turn the mesh flat-top and open interior seams.
	instance.rotation_degrees.y = HEX_MESH_YAW_DEGREES
	instance.material_override = mat
	return instance


func apply_camera_focus(focus: Vector2, zoom: float) -> void:
	if camera_3d == null:
		return
	var z := clampf(zoom, 0.75, 1.8)
	var inv := 1.0 / z
	var focus3 := Vector3(focus.x, 0.0, focus.y)
	camera_3d.position = focus3 + Vector3(CAMERA_SIDE * inv, CAMERA_HEIGHT * inv, CAMERA_BACK * inv)
	camera_3d.look_at(focus3, Vector3.UP)
	camera_3d.fov = 42.0


func screen_to_world_xz(screen_pos: Vector2) -> Vector2:
	if camera_3d == null:
		return Vector2.ZERO
	var from := camera_3d.project_ray_origin(screen_pos)
	var dir := camera_3d.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.00001:
		return Vector2(from.x, from.z)
	var t := -from.y / dir.y
	if t < 0.0:
		return Vector2(from.x, from.z)
	var hit := from + dir * t
	return Vector2(hit.x, hit.z)


## Terrain-aware screen→hex: the nearest rendered hex prism, fixture or hatch
## marker the ray hits (a fixture or the hatch resolves to its own hex); off the
## map, the legacy y=0 plane. Residents never block it.
func pick_cell(screen_pos: Vector2) -> Vector2i:
	if map_grid == null:
		return Vector2i(-1, -1)
	if camera_3d != null:
		var hit := _pick_solid(camera_3d.project_ray_origin(screen_pos), camera_3d.project_ray_normal(screen_pos))
		if hit.has("cell"):
			return hit.cell
	return map_grid.world_to_cell(screen_to_world_xz(screen_pos))


## Nearest resident whose drawn capsule the ray hits in front of the terrain,
## fixtures and the hatch marker, or -1.
## Uses the proxy transform (drawn position, lying poses), never occupancy. Dead
## residents still occlude; the caller decides who is selectable.
func pick_resident_id(screen_pos: Vector2, residents: Array[VaultResident]) -> int:
	if camera_3d == null or map_grid == null:
		return -1
	var from := camera_3d.project_ray_origin(screen_pos)
	var dir := camera_3d.project_ray_normal(screen_pos)
	var best_t: float = _pick_solid(from, dir).get("t", INF)
	var best_id := -1
	for resident: VaultResident in residents:
		if not is_instance_valid(resident):
			continue
		var proxy: MeshInstance3D = _resident_proxies.get(resident.resident_id)
		if proxy == null or not is_instance_valid(proxy) or not proxy.visible:
			continue
		var to_local := proxy.global_transform.affine_inverse()
		var t := _ray_capsule(to_local * from, to_local.basis * dir)
		if t < best_t:
			best_t = t
			best_id = resident.resident_id
	return best_id


## Nearest drawn solid: a hex prism, a fixture part or the hatch marker, as
## {"cell", "t"}, or {}.
func _pick_solid(from: Vector3, dir: Vector3) -> Dictionary:
	var hit := _pick_terrain(from, dir)
	var fixture := _pick_fixture(from, dir)
	if fixture.get("t", INF) < hit.get("t", INF):
		return fixture
	return hit


## Nearest fixture part or hatch marker the ray hits, as drawn (blueprint scale
## included), with that solid's own hex. The build ghost is not a fixture.
func _pick_fixture(from: Vector3, dir: Vector3) -> Dictionary:
	var best := {}
	if dir.y > -0.00001 or from.y < 0.0:
		return best
	# Every fixture is drawn inside its own hex, so skip hexes whose circumcircle
	# the ray's ground track (camera down to y=0) never comes near.
	var floor_hit := from + dir * (-from.y / dir.y)
	var track_a := Vector2(from.x, from.z)
	var track_b := Vector2(floor_hit.x, floor_hit.z)
	for id: int in _building_proxies:
		var proxy: Node3D = _building_proxies[id]
		if proxy == null or not is_instance_valid(proxy) or not proxy.visible or not proxy.is_inside_tree():
			continue
		var foot := Vector2(proxy.global_position.x, proxy.global_position.z)
		if Geometry2D.get_closest_point_to_segment(foot, track_a, track_b).distance_to(foot) > MapGrid.HEX_SIZE:
			continue
		var cell := map_grid.world_to_cell(foot)
		for child: Node in proxy.get_children():
			best = _nearer_part(best, child as MeshInstance3D, cell, from, dir)
	if _hatch_proxy != null and is_instance_valid(_hatch_proxy) and _hatch_proxy.is_inside_tree():
		best = _nearer_part(best, _hatch_proxy, BreachSystem.HATCH_CELL, from, dir)
	return best


func _nearer_part(best: Dictionary, part: MeshInstance3D, cell: Vector2i, from: Vector3, dir: Vector3) -> Dictionary:
	if part == null or part.mesh == null or not part.visible:
		return best
	var to_local := part.global_transform.affine_inverse()
	var t := _ray_part(to_local * from, to_local.basis * dir, part.mesh)
	return {"cell": cell, "t": t} if t < best.get("t", INF) else best


## Ray parameter (equal to the world distance: an affine map keeps it) where a
## part-local ray enters a part: CylinderMesh as a Y-axis cylinder, any other
## mesh as its box. INF on a miss.
func _ray_part(origin: Vector3, dir: Vector3, mesh: Mesh) -> float:
	var cylinder := mesh as CylinderMesh
	if cylinder != null:
		var radius := maxf(cylinder.top_radius, cylinder.bottom_radius)
		var half := cylinder.height * 0.5
		var best := INF
		var a := dir.x * dir.x + dir.z * dir.z
		if a > 0.00000001:
			var b := origin.x * dir.x + origin.z * dir.z
			var disc := b * b - a * (origin.x * origin.x + origin.z * origin.z - radius * radius)
			if disc >= 0.0:
				var t := (-b - sqrt(disc)) / a
				if t >= 0.0 and absf(origin.y + dir.y * t) <= half:
					best = t
		if absf(dir.y) > 0.00000001:
			for cap_y: float in [-half, half]:
				var t := (cap_y - origin.y) / dir.y
				var p := origin + dir * t
				if t >= 0.0 and t < best and p.x * p.x + p.z * p.z <= radius * radius:
					best = t
		return best
	var hit: Variant = mesh.get_aabb().intersects_ray(origin, dir)
	if hit == null:
		return INF
	return ((hit as Vector3) - origin).dot(dir) / dir.length_squared()


func _pick_terrain(from: Vector3, dir: Vector3) -> Dictionary:
	if dir.y > -0.00001:
		return {}
	var t_floor := -from.y / dir.y
	if t_floor < 0.0:
		return {}
	# Every prism sits in 0 <= y <= ROCK_HEIGHT, so only hexes under that span of
	# the ray can be hit. Half-hex samples plus neighbors cover every such hex.
	var a := from + dir * maxf(0.0, (ROCK_HEIGHT - from.y) / dir.y)
	var b := from + dir * t_floor
	var steps := maxi(1, ceili(Vector2(b.x - a.x, b.z - a.z).length() / (MapGrid.HEX_SIZE * 0.5)))
	var candidates: Dictionary = {}
	for i: int in steps + 1:
		var p := a.lerp(b, float(i) / float(steps))
		var sampled := map_grid.world_to_cell(Vector2(p.x, p.z))
		candidates[sampled] = true
		for neighbor: Vector2i in map_grid.get_neighbors(sampled):
			candidates[neighbor] = true
	var best_t := INF
	var best_cell := Vector2i(-1, -1)
	for cell: Vector2i in candidates:
		if not map_grid.is_inside(cell):
			continue
		var t := _ray_hex_prism(from, dir, cell, _terrain_top(cell))
		if t < best_t:
			best_t = t
			best_cell = cell
	if best_t == INF:
		return {}
	return {"cell": best_cell, "t": best_t}


## Entry distance into the convex pointy-top prism (full HEX_SIZE, y 0..top), or INF.
func _ray_hex_prism(from: Vector3, dir: Vector3, cell: Vector2i, top: float) -> float:
	var center := map_grid.cell_to_world(cell)
	var apothem := MapGrid.HEX_SIZE * sqrt(3.0) * 0.5
	var t_enter := 0.0
	var t_exit := INF
	for plane: int in 8:
		var normal := Vector3.UP
		var offset := top
		if plane == 1:
			normal = Vector3.DOWN
			offset = 0.0
		elif plane >= 2:
			var angle := float(plane - 2) * PI / 3.0 + PI / 6.0
			normal = Vector3(sin(angle), 0.0, cos(angle))
			offset = normal.x * center.x + normal.z * center.y + apothem
		var denom := normal.dot(dir)
		var room := offset - normal.dot(from)
		if absf(denom) < 0.0000001:
			if room < 0.0:
				return INF
			continue
		var t := room / denom
		if denom < 0.0:
			t_enter = maxf(t_enter, t)
		else:
			t_exit = minf(t_exit, t)
		if t_enter > t_exit:
			return INF
	return t_enter


## Ray vs the colonist CapsuleMesh in proxy-local space (axis Y, unit-length dir).
func _ray_capsule(origin: Vector3, dir: Vector3) -> float:
	var half_axis := COLONIST_HEIGHT * 0.5 - COLONIST_RADIUS
	var best := INF
	var a := dir.x * dir.x + dir.z * dir.z
	if a > 0.00000001:
		var b := origin.x * dir.x + origin.z * dir.z
		var c := origin.x * origin.x + origin.z * origin.z - COLONIST_RADIUS * COLONIST_RADIUS
		var disc := b * b - a * c
		if disc >= 0.0:
			var t := (-b - sqrt(disc)) / a
			if t >= 0.0 and absf(origin.y + dir.y * t) <= half_axis:
				best = t
	for cap_y: float in [-half_axis, half_axis]:
		var o := origin - Vector3(0.0, cap_y, 0.0)
		var b := o.dot(dir)
		var disc := b * b - (o.dot(o) - COLONIST_RADIUS * COLONIST_RADIUS)
		if disc < 0.0:
			continue
		var t := -b - sqrt(disc)
		if t >= 0.0 and t < best:
			best = t
	return best


func sync_actors(residents: Array[VaultResident], buildings: Array[VaultBuilding], show_hatch: bool, jobs: Array = [], breach_phase: BreachSystem.Phase = BreachSystem.Phase.DORMANT, patch_work_left: float = BreachSystem.PATCH_WORK_SECONDS) -> void:
	_ensure_materials()
	match breach_phase:
		BreachSystem.Phase.DORMANT:
			_mat_hatch.albedo_color = Color(0.75, 0.35, 0.28)
		BreachSystem.Phase.SEALED:
			_mat_hatch.albedo_color = Color("75D4B4")
		BreachSystem.Phase.WARNING, BreachSystem.Phase.OPEN:
			var progress := clampf(1.0 - patch_work_left / BreachSystem.PATCH_WORK_SECONDS, 0.0, 1.0)
			var phase_color := Color("EFC56B") if breach_phase == BreachSystem.Phase.WARNING else Color("EF6860")
			_mat_hatch.albedo_color = phase_color.lerp(Color("75D4B4"), progress)
	_sync_breach_alarm(breach_phase, patch_work_left, Time.get_ticks_msec() / 1000.0)
	var prop_root := get_node_or_null("PropRoot") as Node3D
	if prop_root == null:
		prop_root = Node3D.new()
		prop_root.name = "PropRoot"
		add_child(prop_root)
	var live_rubble: Dictionary = {}
	for job: Dictionary in jobs:
		if int(job.type) != JobSystem.JobType.HAUL_RUBBLE or bool(job.done):
			continue
		live_rubble[job.id] = true
		var prop: MeshInstance3D = _rubble_props.get(job.id)
		if prop == null or not is_instance_valid(prop):
			prop = MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(3.2, 2.0, 3.2)
			prop.mesh = box
			prop.material_override = _make_mat(Color("bd8f52"))
			prop_root.add_child(prop)
			_rubble_props[job.id] = prop
		var center := MapGrid.offset_cell_to_world(job.target)
		prop.position = Vector3(center.x, 1.0, center.y)
		for resident: VaultResident in residents:
			if (
				is_instance_valid(resident) and resident.alive
				and resident.current_job_id == int(job.id)
				and resident.job_phase == "deposit" and resident.carrying > 0
			):
				prop.position = Vector3(resident.position.x + 4.6, 1.0, resident.position.y)
				break
	for id: Variant in _rubble_props.keys():
		if live_rubble.has(id):
			continue
		var stale_prop: MeshInstance3D = _rubble_props[id]
		if is_instance_valid(stale_prop):
			stale_prop.get_parent().remove_child(stale_prop)
			stale_prop.queue_free()
		_rubble_props.erase(id)
	var live_food: Dictionary = {}
	var building_at: Dictionary = {}
	for job: Dictionary in jobs:
		if int(job.type) not in [JobSystem.JobType.HAUL_MEAL, JobSystem.JobType.HAUL_RAW_FOOD] or bool(job.done):
			continue
		if live_food.is_empty():
			# First pending food this sync: map each cell to its first building once
			# instead of scanning every building for every box.
			for building: VaultBuilding in buildings:
				if is_instance_valid(building) and not building_at.has(building.cell):
					building_at[building.cell] = building
		live_food[job.id] = true
		var prop: MeshInstance3D = _food_props.get(job.id)
		var food_color := Color("c46a3a") if int(job.type) == JobSystem.JobType.HAUL_MEAL else Color("74b76c")
		if prop == null or not is_instance_valid(prop):
			prop = MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(2.4, 1.4, 2.4)
			prop.mesh = box
			prop.material_override = _make_mat(food_color)
			prop_root.add_child(prop)
			_food_props[job.id] = prop
		# Job ids restart on load, so a cached box can now belong to the other food type.
		(prop.material_override as StandardMaterial3D).albedo_color = food_color
		var center := MapGrid.offset_cell_to_world(job.target)
		var source: VaultBuilding = building_at.get(job.target)
		var front := _food_source_front_offset(source.kind) if source != null else 0.0
		var side := _food_source_side_nudge(center, building_at) if source != null else 0.0
		# Every food box rests on the floor top (half its 1.4 height above FLOOR_HEIGHT).
		prop.position = Vector3(center.x + side, FLOOR_HEIGHT + 0.7, center.y + front)
		for resident: VaultResident in residents:
			if (
				is_instance_valid(resident) and resident.alive
				and resident.current_job_id == int(job.id)
				and resident.job_phase == "deposit" and resident.carrying > 0
			):
				prop.position = Vector3(resident.position.x + 4.6, FLOOR_HEIGHT + 0.7, resident.position.y)
				break
	for id: Variant in _food_props.keys():
		if live_food.has(id):
			continue
		var stale_prop: MeshInstance3D = _food_props[id]
		if is_instance_valid(stale_prop):
			stale_prop.get_parent().remove_child(stale_prop)
			stale_prop.queue_free()
		_food_props.erase(id)
	var live_residents: Dictionary = {}
	for resident: VaultResident in residents:
		if not is_instance_valid(resident):
			continue
		live_residents[resident.resident_id] = true
		var proxy: MeshInstance3D = _resident_proxies.get(resident.resident_id)
		if proxy == null or not is_instance_valid(proxy):
			proxy = _make_colonist_proxy()
			actor_root.add_child(proxy)
			_resident_proxies[resident.resident_id] = proxy
		proxy.visible = true
		var pos := resident.position
		proxy.rotation = Vector3.ZERO
		proxy.position = Vector3(pos.x, COLONIST_HEIGHT * 0.5, pos.y)
		if resident.sleeping and resident.bed_id < 0:
			proxy.rotation = Vector3(PI / 2, 0, 0)
			proxy.position.y = COLONIST_RADIUS
			# A floor sleeper on a fixture's cell lies beside it on the +X side (a fixed side, so
			# settling onto the cell centre never flips the pose).
			var cell := _world_to_offset_cell(pos)
			for building: VaultBuilding in buildings:
				if is_instance_valid(building) and building.cell == cell:
					var cell_center := MapGrid.offset_cell_to_world(cell)
					proxy.position.x = cell_center.x + FLOOR_SLEEPER_SIDE_OFFSET
					proxy.position.z = cell_center.y
					break
		elif resident.sleeping and resident.state == "Sleeping":
			for building: VaultBuilding in buildings:
				if building.building_id != resident.bed_id or not building.complete or building.kind != VaultBuilding.Kind.BED:
					continue
				var bed_center := MapGrid.offset_cell_to_world(building.cell)
				if pos.distance_to(bed_center) <= 1.0:
					proxy.rotation = Vector3(PI / 2, 0, 0)
					proxy.position = Vector3(bed_center.x, FLOOR_HEIGHT + BUNK_MATTRESS_TOP + COLONIST_RADIUS, bed_center.y)
				break
		elif resident.alive and resident.medical_bed_id >= 0 and resident.state == "Rest-Medical":
			for building: VaultBuilding in buildings:
				if building.building_id != resident.medical_bed_id or not building.complete or building.kind != VaultBuilding.Kind.MEDICAL_BED:
					continue
				var bed_center := MapGrid.offset_cell_to_world(building.cell)
				if pos.distance_to(bed_center) <= 1.0:
					proxy.rotation = Vector3(PI / 2, 0, 0)
					proxy.position = Vector3(bed_center.x, FLOOR_HEIGHT + MEDICAL_MATTRESS_TOP + COLONIST_RADIUS, bed_center.y)
				break
		if not resident.alive:
			proxy.material_override = _mat_colonist_dead
		elif resident.selected:
			proxy.material_override = _mat_colonist_selected
		elif resident.needs.mood >= 70.0:
			proxy.material_override = _mat_colonist
		elif resident.needs.mood > ResidentNeeds.BREAK_MOOD_THRESHOLD:
			proxy.material_override = _mat_colonist_uneasy
		else:
			proxy.material_override = _mat_colonist_break
	for id: Variant in _resident_proxies.keys():
		if live_residents.has(id):
			continue
		var stale: MeshInstance3D = _resident_proxies[id]
		if is_instance_valid(stale):
			stale.queue_free()
		_resident_proxies.erase(id)

	var live_buildings: Dictionary = {}
	for building: VaultBuilding in buildings:
		if not is_instance_valid(building):
			continue
		live_buildings[building.building_id] = true
		var proxy: Node3D = _building_proxies.get(building.building_id)
		# Ids restart with each save and New Game, so a cached id can now be another kind.
		if is_instance_valid(proxy) and int(proxy.get_meta("fixture_kind", -1)) != int(building.kind):
			fixture_root.remove_child(proxy)
			proxy.free()
			proxy = null
		if proxy == null or not is_instance_valid(proxy):
			proxy = _make_building_proxy(building.kind)
			proxy.set_meta("fixture_kind", int(building.kind))
			fixture_root.add_child(proxy)
			_building_proxies[building.building_id] = proxy
		var center := MapGrid.offset_cell_to_world(building.cell)
		var s := 1.0
		if not building.complete:
			if building.delivered < building.get_cost():
				s = lerpf(0.50, 0.75, float(building.delivered) / float(building.get_cost()))
			else:
				s = lerpf(0.75, 1.00, 1.0 - building.construction_left / building.get_build_time())
		proxy.position = Vector3(center.x, FLOOR_HEIGHT, center.y)
		proxy.scale = Vector3.ONE * s
		_sync_fixture_appearance(proxy, building)
	for id: Variant in _building_proxies.keys():
		if live_buildings.has(id):
			continue
		var stale_b: Node3D = _building_proxies[id]
		if is_instance_valid(stale_b):
			fixture_root.remove_child(stale_b)
			stale_b.queue_free()
		_building_proxies.erase(id)

	if show_hatch:
		if _hatch_proxy == null or not is_instance_valid(_hatch_proxy):
			_hatch_proxy = MeshInstance3D.new()
			var hatch_mesh := CylinderMesh.new()
			hatch_mesh.top_radius = 5.0
			hatch_mesh.bottom_radius = 5.0
			hatch_mesh.height = 3.0
			hatch_mesh.radial_segments = 8
			_hatch_proxy.mesh = hatch_mesh
			_hatch_proxy.material_override = _mat_hatch
			marker_root.add_child(_hatch_proxy)
		var hatch_center := MapGrid.offset_cell_to_world(BreachSystem.HATCH_CELL)
		_hatch_proxy.position = Vector3(hatch_center.x, 2.0, hatch_center.y)
		_hatch_proxy.visible = true
	elif _hatch_proxy != null and is_instance_valid(_hatch_proxy):
		_hatch_proxy.visible = false


## Sideways shift for pending food at a source: toward the free camera-side
## diagonal when exactly one of the SE/SW neighbour cells holds a fixture.
## The destination cell must be clear floor (not ROCK); otherwise stay centred.
func _food_source_side_nudge(center: Vector2, building_at: Dictionary) -> float:
	var row_down := MapGrid.HEX_SIZE * 1.5
	var half_tile := MapGrid.TILE_SIZE * 0.5
	var se_cell := map_grid.world_to_cell(center + Vector2(half_tile, row_down))
	var sw_cell := map_grid.world_to_cell(center + Vector2(-half_tile, row_down))
	var se := building_at.has(se_cell)
	var sw := building_at.has(sw_cell)
	if se == sw:
		return 0.0
	if se:
		return -FOOD_SOURCE_NUDGE_WEST if map_grid.is_walkable(sw_cell) else 0.0
	return FOOD_SOURCE_NUDGE_EAST if map_grid.is_walkable(se_cell) else 0.0


## How far toward the camera (+Z) pending food at this kind of source sits: the
## scale-1 fixture's front face + margin, measured once per kind from the same
## assembly `_make_building_proxy` builds (its parts are direct, unrotated,
## unscaled children). A kind without parts only clears a standing resident.
func _food_source_front_offset(kind: int) -> float:
	if _food_front_offsets.has(kind):
		return _food_front_offsets[kind]
	var front := COLONIST_RADIUS
	var assembly := _make_building_proxy(kind)
	for part: MeshInstance3D in assembly.get_children():
		front = maxf(front, part.position.z + part.mesh.get_aabb().end.z)
	assembly.free()
	var offset := minf(front + FOOD_SOURCE_FRONT_MARGIN, FOOD_SOURCE_MAX_OFFSET)
	_food_front_offsets[kind] = offset
	return offset


## Colonists/NPCs: one CapsuleMesh pill only — no body art, no multi-mesh humanoids.
func _make_colonist_proxy() -> MeshInstance3D:
	var proxy := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = COLONIST_RADIUS
	capsule.height = COLONIST_HEIGHT
	proxy.mesh = capsule
	proxy.material_override = _mat_colonist
	return proxy


static func _world_to_offset_cell(world: Vector2) -> Vector2i:
	var q := (sqrt(3.0) / 3.0 * world.x - 1.0 / 3.0 * world.y) / MapGrid.HEX_SIZE
	var r := (2.0 / 3.0 * world.y) / MapGrid.HEX_SIZE
	return MapGrid._axial_round_to_oddr(q, r)


## Fixture geometry is authored upward from the foot; each instance owns its materials.
func _make_building_proxy(kind: int) -> Node3D:
	var root := Node3D.new()
	var steel := Color("505b60")
	var dark_steel := Color("303a40")
	match kind:
		VaultBuilding.Kind.BED:
			_fixture_box(root, "Foot", Vector3(7.8, 1.8, 13.8), Vector3(0, 0.9, 0), dark_steel)
			_fixture_box(root, "Frame", Vector3(8.8, 1.0, 15.0), Vector3(0, 2.3, 0), steel)
			_fixture_box(root, "Mattress", Vector3(7.6, 1.1, 13.4), Vector3(0, BUNK_MATTRESS_TOP - 0.55, 0), Color("aebbb8"))
			_fixture_box(root, "Pillow", Vector3(5.6, 0.7, 2.6), Vector3(0, BUNK_MATTRESS_TOP + 0.35, -4.8), Color("ddd8c6"))
			_fixture_box(root, "Headboard", Vector3(8.8, 4.8, 0.7), Vector3(0, 2.4, -7.15), steel)
		VaultBuilding.Kind.KITCHEN:
			_fixture_box(root, "Foot", Vector3(10.4, 0.7, 7.8), Vector3(0, 0.35, 0), dark_steel)
			_fixture_box(root, "Cabinet", Vector3(10.8, 4.4, 8.2), Vector3(0, 2.9, 0), Color("89938d"))
			_fixture_box(root, "Worktop", Vector3(11.6, 0.6, 8.8), Vector3(0, 5.4, 0), Color("d1c5a6"))
			_fixture_box(root, "Appliance", Vector3(10.8, 2.7, 2.2), Vector3(0, 7.05, -3.0), steel)
			_fixture_box(root, "CookSurface", Vector3(4.8, 0.12, 4.0), Vector3(-2.0, 5.71, 0.6), dark_steel)
		VaultBuilding.Kind.GENERATOR:
			# Emergency Core and Charge Node deliberately share this assembly.
			_fixture_box(root, "Foot", Vector3(10.8, 0.9, 9.4), Vector3(0, 0.45, 0), dark_steel)
			_fixture_box(root, "Housing", Vector3(10.0, 2.6, 8.6), Vector3(0, 2.2, 0), steel)
			for x: float in [-2.6, 2.6]:
				var drum := CylinderMesh.new()
				drum.top_radius = 2.1
				drum.bottom_radius = 2.1
				drum.height = 3.4
				drum.radial_segments = 12
				_fixture_part(root, "Drum", drum, Vector3(x, 4.8, 0), Color("7f8b87"))
			_fixture_box(root, "TealInset", Vector3(2.8, 1.0, 0.15), Vector3(0, 2.6, 4.31), Color("65ada5"))
		VaultBuilding.Kind.LAMP:
			_fixture_box(root, "Foot", Vector3(5.8, 1.0, 5.4), Vector3(0, 0.5, 0), dark_steel)
			_fixture_box(root, "Pedestal", Vector3(1.8, 5.8, 1.8), Vector3(0, 3.9, 0), steel)
			_fixture_box(root, "EmitterBacking", Vector3(4.0, 4.4, 1.8), Vector3(0, 8.1, 0), dark_steel)
			_fixture_box(root, "Emitter", Vector3(2.8, 3.4, 0.3), Vector3(0, 8.1, 0.95), Color("efbe63"), true)
			_fixture_box(root, "GuardLeft", Vector3(0.5, 4.4, 2.2), Vector3(-1.75, 8.1, 0.2), steel)
			_fixture_box(root, "GuardRight", Vector3(0.5, 4.4, 2.2), Vector3(1.75, 8.1, 0.2), steel)
			_fixture_box(root, "GuardCap", Vector3(4.0, 0.5, 2.2), Vector3(0, 10.05, 0.2), steel)
		VaultBuilding.Kind.STOCKPILE:
			# Fixed decorative cargo: open rack and shelf gaps lead the silhouette.
			_fixture_box(root, "BaseShelf", Vector3(12.0, 0.7, 8.0), Vector3(0, 0.35, 0), Color("97804f"))
			_fixture_box(root, "PostLeft", Vector3(0.8, 10.0, 0.9), Vector3(-5.6, 5.0, 0), steel)
			_fixture_box(root, "PostRight", Vector3(0.8, 10.0, 0.9), Vector3(5.6, 5.0, 0), steel)
			_fixture_box(root, "MiddleShelf", Vector3(10.4, 0.6, 8.0), Vector3(0, 5.0, 0), Color("97804f"))
			_fixture_box(root, "TopCrossbar", Vector3(12.0, 0.7, 0.8), Vector3(0, 9.65, 0), steel)
			_fixture_box(root, "CrateLower", Vector3(3.6, 2.4, 4.0), Vector3(-2.7, 1.9, 0.5), Color("747b68"))
			_fixture_box(root, "CrateUpper", Vector3(3.4, 2.2, 3.6), Vector3(2.8, 6.4, 0.4), Color("89918c"))
			var drum := CylinderMesh.new()
			drum.top_radius = 1.4
			drum.bottom_radius = 1.4
			drum.height = 2.8
			drum.radial_segments = 12
			_fixture_part(root, "CargoDrum", drum, Vector3(2.7, 2.1, 0.5), Color("626e70"))
		VaultBuilding.Kind.GROW_TRAY:
			_fixture_box(root, "Plinth", Vector3(8.8, 1.8, 6.8), Vector3(0, 0.9, 0), dark_steel)
			_fixture_box(root, "Trough", Vector3(11.0, 2.4, 9.0), Vector3(0, 3.0, 0), Color("89938d"))
			_fixture_box(root, "Soil", Vector3(8.8, 0.25, 7.2), Vector3(-0.5, 4.12, 0), Color("51483a"))
			_fixture_box(root, "CropLeft", Vector3(2.0, 1.4, 5.2), Vector3(-3.5, 4.9, 0), Color("638153"))
			_fixture_box(root, "CropMiddle", Vector3(2.0, 1.8, 5.0), Vector3(-0.7, 5.1, 0), Color("78955c"))
			_fixture_box(root, "CropRight", Vector3(2.0, 1.3, 5.2), Vector3(2.1, 4.85, 0), Color("58794e"))
			_fixture_box(root, "EndReservoir", Vector3(1.4, 3.0, 8.0), Vector3(4.7, 3.3, 0), Color("657f83"))
		VaultBuilding.Kind.AIR_RECYCLER:
			_fixture_box(root, "Skid", Vector3(10.0, 0.8, 9.0), Vector3(0, 0.4, 0), dark_steel)
			var filter := CylinderMesh.new()
			filter.top_radius = 2.5
			filter.bottom_radius = 2.5
			filter.height = 8.0
			filter.radial_segments = 12
			_fixture_part(root, "Filter", filter, Vector3(-2.0, 4.8, -0.7), Color("8a9c99"))
			_fixture_box(root, "FilterCap", Vector3(5.8, 1.0, 5.8), Vector3(-2.0, 9.3, -0.7), steel)
			_fixture_box(root, "Blower", Vector3(3.6, 4.2, 6.0), Vector3(3.0, 2.9, 0.8), Color("697b80"))
			_fixture_box(root, "Duct", Vector3(3.0, 1.8, 2.4), Vector3(1.2, 5.5, -0.7), steel)
			_fixture_box(root, "Intake", Vector3(2.8, 2.8, 0.2), Vector3(3.0, 3.0, 3.9), dark_steel)
		VaultBuilding.Kind.RECREATION_CONSOLE:
			_fixture_box(root, "Foot", Vector3(8.0, 0.8, 6.4), Vector3(0, 0.4, 0), dark_steel)
			_fixture_box(root, "Pedestal", Vector3(5.8, 4.0, 4.8), Vector3(0, 2.8, -0.5), steel)
			_fixture_box(root, "ControlDeck", Vector3(10.0, 0.8, 8.0), Vector3(0, 5.2, 0), Color("89938d"))
			_fixture_box(root, "ScreenHousing", Vector3(8.0, 3.4, 0.8), Vector3(0, 7.3, -2.8), dark_steel)
			# The inset face looks toward +Z; muted albedo only, no emission.
			_fixture_box(root, "ScreenFace", Vector3(6.8, 2.4, 0.12), Vector3(0, 7.3, -2.34), Color("54768d"))
			_fixture_box(root, "ControlStrip", Vector3(6.8, 0.15, 1.0), Vector3(0, 5.675, 2.0), Color("505e68"))
		VaultBuilding.Kind.MEDICAL_BED:
			_fixture_box(root, "Pedestal", Vector3(4.8, 2.6, 8.0), Vector3(0, 1.3, 0), steel)
			_fixture_box(root, "Deck", Vector3(8.6, 0.8, 14.0), Vector3(0, 3.0, 0), Color("a4b5b5"))
			_fixture_box(root, "Mattress", Vector3(7.2, 1.0, 12.6), Vector3(0, MEDICAL_MATTRESS_TOP - 0.5, 0), Color("dce5e1"))
			_fixture_box(root, "Pillow", Vector3(5.4, 0.6, 2.4), Vector3(0, 4.7, -4.7), Color("eef0e7"))
			_fixture_box(root, "RailLeft", Vector3(0.55, 1.8, 6.0), Vector3(-4.05, 4.3, 0.8), Color("bbc9ca"))
			_fixture_box(root, "RailRight", Vector3(0.55, 1.8, 6.0), Vector3(4.05, 4.3, 0.8), Color("bbc9ca"))
			_fixture_box(root, "HeadEquipment", Vector3(3.2, 2.6, 1.6), Vector3(2.6, 4.7, -6.7), Color("8aabaa"))
		VaultBuilding.Kind.RECLAIMER:
			# A gold salvage press; the hopper strip glows while powered.
			_fixture_box(root, "Foot", Vector3(9.6, 0.8, 8.4), Vector3(0, 0.4, 0), dark_steel)
			_fixture_box(root, "Housing", Vector3(8.4, 5.2, 7.2), Vector3(0, 3.4, 0), Color("b8913f"))
			_fixture_box(root, "Hopper", Vector3(6.0, 1.6, 5.0), Vector3(0, 6.8, -0.6), steel)
			_fixture_box(root, "Strip", Vector3(5.2, 0.8, 0.15), Vector3(0, 3.6, 3.68), Color("efc56b"), true)
		VaultBuilding.Kind.FABRICATOR:
			# A slate-blue parts press (placeholder boxes); its strip glows only while a paid batch runs powered.
			_fixture_box(root, "Foot", Vector3(10.4, 0.8, 8.8), Vector3(0, 0.4, 0), dark_steel)
			_fixture_box(root, "Housing", Vector3(9.2, 4.6, 7.6), Vector3(0, 3.1, 0), Color("4f5f73"))
			_fixture_box(root, "PressLeft", Vector3(2.6, 3.2, 3.0), Vector3(-2.6, 7.0, -0.8), steel)
			_fixture_box(root, "PressRight", Vector3(2.6, 3.2, 3.0), Vector3(2.6, 7.0, -0.8), steel)
			_fixture_box(root, "PartsTray", Vector3(6.4, 0.8, 2.4), Vector3(0, 5.8, 2.4), Color("9fb4c8"))
			_fixture_box(root, FAB_STRIP_NAME, Vector3(6.0, 0.8, 0.15), Vector3(0, 3.0, 3.88), Color("7fe0ff"), true)
	return root


func _fixture_box(root: Node3D, part_name: String, size: Vector3, center: Vector3, color: Color, emitter := false) -> void:
	var box := BoxMesh.new()
	box.size = size
	_fixture_part(root, part_name, box, center, color, emitter)


func _fixture_part(root: Node3D, part_name: String, mesh: PrimitiveMesh, center: Vector3, color: Color, emitter := false) -> void:
	var part := MeshInstance3D.new()
	part.name = part_name
	part.mesh = mesh
	part.position = center
	var mat := _make_mat(color)
	mat.emission = color if emitter else Color.BLACK
	mat.emission_energy_multiplier = 0.25 if emitter else 0.0
	part.material_override = mat
	# Immutable palette data, independent of the live material altered by sync.
	part.set_meta("original_albedo", color)
	part.set_meta("original_emission", mat.emission)
	part.set_meta("original_emission_energy", mat.emission_energy_multiplier)
	part.set_meta("powered_emitter", emitter)
	root.add_child(part)


func _sync_fixture_appearance(root: Node3D, building: VaultBuilding) -> void:
	var inactive := building.is_power_consumer() and (not building.powered or building.manually_disabled)
	_sync_mk2_trim(root, building)
	for part: MeshInstance3D in root.get_children():
		var mat := part.material_override as StandardMaterial3D
		var color: Color = part.get_meta("original_albedo")
		if not building.complete:
			color.a = 0.55
		elif inactive:
			color = color.darkened(0.35)
		mat.albedo_color = color
		mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED if building.complete else BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.emission = part.get_meta("original_emission")
		mat.emission_energy_multiplier = part.get_meta("original_emission_energy")
		mat.emission_enabled = bool(part.get_meta("powered_emitter")) and building.complete and building.powered and not building.manually_disabled
		if part.name == MK2_TRIM_NAME or part.name == MK3_TRIM_NAME:
			# The Mk II / Mk III trim glows whenever the fixture is working, consumer or not.
			mat.emission_enabled = building.complete and not inactive and not building.manually_disabled
		elif part.name == FAB_STRIP_NAME:
			mat.emission_enabled = building.fabricating and building.complete and building.powered and not building.manually_disabled


# Midgame slice 4: a fitted Mk II fixture wears a thin salvage-gold ring at its foot, glowing
# while the fixture works, so the upgrade reads on the map without the inspector. Derived from
# the saved upgrade_tier only; nothing new is saved.
const MK2_TRIM_NAME := "MkIITrim"
const MK2_TRIM_COLOR := Color("efc56b")
const MK2_TRIM_ENERGY := 0.9
# Reclaimer Mk III (slice 6): a second, ice-white ring above the gold Mk II ring, so III never reads as II.
# Added and removed from upgrade_tier on every sync, so a reused proxy follows III <-> II on reload.
const MK3_TRIM_NAME := "MkIIITrim"
const MK3_TRIM_COLOR := Color("cdeffa")
const MK3_TRIM_ENERGY := 1.1
const FAB_STRIP_NAME := "FabStrip"


func _sync_mk2_trim(root: Node3D, building: VaultBuilding) -> void:
	var trim := root.get_node_or_null(MK2_TRIM_NAME) as MeshInstance3D
	var wants := building.upgrade_tier >= VaultBuilding.UPGRADE_TIER_MAX
	if wants and trim == null:
		var ring := TorusMesh.new()
		var radius := get_hex_prism_radius()
		ring.outer_radius = radius * 0.86
		ring.inner_radius = radius * 0.74
		ring.rings = 24
		ring.ring_segments = 6
		_fixture_part(root, MK2_TRIM_NAME, ring, Vector3(0, 0.35, 0), MK2_TRIM_COLOR, true)
		trim = root.get_node(MK2_TRIM_NAME) as MeshInstance3D
		trim.scale = Vector3(1.0, 0.35, 1.0)
		trim.set_meta("original_emission_energy", MK2_TRIM_ENERGY)
	elif not wants and trim != null:
		root.remove_child(trim)
		trim.queue_free()
	var trim3 := root.get_node_or_null(MK3_TRIM_NAME) as MeshInstance3D
	var wants3 := building.kind == VaultBuilding.Kind.RECLAIMER and building.upgrade_tier >= VaultBuilding.RECLAIMER_TIER_MK3
	if wants3 and trim3 == null:
		var ring3 := TorusMesh.new()
		var radius3 := get_hex_prism_radius()
		ring3.outer_radius = radius3 * 0.70
		ring3.inner_radius = radius3 * 0.58
		ring3.rings = 24
		ring3.ring_segments = 6
		_fixture_part(root, MK3_TRIM_NAME, ring3, Vector3(0, 1.1, 0), MK3_TRIM_COLOR, true)
		trim3 = root.get_node(MK3_TRIM_NAME) as MeshInstance3D
		trim3.scale = Vector3(1.0, 0.35, 1.0)
		trim3.set_meta("original_emission_energy", MK3_TRIM_ENERGY)
	elif not wants3 and trim3 != null:
		root.remove_child(trim3)
		trim3.queue_free()


func _building_color_for_kind(kind: int) -> Color:
	match kind:
		VaultBuilding.Kind.BED:
			return Color(0.47, 0.64, 0.72)
		VaultBuilding.Kind.LAMP:
			return Color(0.94, 0.79, 0.41)
		VaultBuilding.Kind.GENERATOR:
			return Color(0.38, 0.80, 0.72)
		VaultBuilding.Kind.GROW_TRAY:
			return Color(0.45, 0.72, 0.42)
		VaultBuilding.Kind.KITCHEN:
			return Color(0.84, 0.85, 0.84)
		VaultBuilding.Kind.STOCKPILE:
			return Color(0.72, 0.55, 0.32)
		VaultBuilding.Kind.AIR_RECYCLER:
			return Color(0.56, 0.80, 0.83)
		VaultBuilding.Kind.RECREATION_CONSOLE:
			return Color(0.71, 0.54, 0.77)
		VaultBuilding.Kind.MEDICAL_BED:
			return Color(0.85, 0.87, 0.88)
		VaultBuilding.Kind.RECLAIMER:
			return Color(0.94, 0.77, 0.42)
		VaultBuilding.Kind.FABRICATOR:
			return Color(0.62, 0.71, 0.78)
	return Color.WHITE


## Presentation only: the chamber fill cools and dims as air runs out, so a falling O2 reads in the 3D view.
## Full warm fill at or above LOW (35%), fully cold and dim at or below CRITICAL (15%). Never feeds Lumen coverage.
static func air_haze_strength(oxygen: float) -> float:
	var span := OxygenSystem.LOW_OXYGEN_THRESHOLD - OxygenSystem.CRITICAL_OXYGEN_THRESHOLD
	return clampf((OxygenSystem.LOW_OXYGEN_THRESHOLD - oxygen) / span, 0.0, 1.0)


func sync_air_haze(oxygen: float) -> void:
	if _chamber_fill == null or not is_instance_valid(_chamber_fill):
		return
	var haze := air_haze_strength(oxygen)
	_chamber_fill.light_color = Color(1.0, 0.82, 0.62).lerp(Color("7F9BB8"), haze)
	_chamber_fill.light_energy = lerpf(0.65, 0.3, haze)
