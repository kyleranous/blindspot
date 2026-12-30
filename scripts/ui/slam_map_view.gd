class_name SlamMapView
extends Control
## Interactive Multi-Floor 2D Occupancy Grid SLAM visualization with stairwell marker,
## frontiers, A* path, trail, and cross-floor Click-to-Move.

signal target_clicked(world_xz: Vector2, target_floor: int)

var navigator: AutonomyNavigator
var drone: QuadcopterController
var viewed_floor: int = 0

var _img: Image
var _tex: ImageTexture
var _pixel_buf: PackedByteArray = PackedByteArray()
var _dirty: bool = true
var _tex_accum_s: float = 0.0
var _redraw_accum_s: float = 0.0

## Precomputed RGB8 byte triples for zero-overhead packed buffer writes
const RGB_UNKNOWN := [18, 26, 36]
const RGB_FREE := [41, 64, 87]
const RGB_FREE_F2 := [56, 61, 87]
const RGB_OCCUPIED := [242, 184, 66]
const RGB_GLASS := [217, 245, 255]
const RGB_FRONTIER := [36, 217, 245]


func _ready() -> void:
	custom_minimum_size = Vector2(220, 220)
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var gs: int = AutonomyNavigator.GRID_SIZE
	_pixel_buf.resize(gs * gs * 3)
	_img = Image.create(gs, gs, false, Image.FORMAT_RGB8)
	_img.fill(Color(0.07, 0.10, 0.14))
	_tex = ImageTexture.create_from_image(_img)


func bind(p_drone: QuadcopterController) -> void:
	drone = p_drone
	navigator = p_drone.navigator
	if not navigator.map_updated.is_connected(_on_map_updated):
		navigator.map_updated.connect(_on_map_updated)
	if not navigator.floor_changed.is_connected(_on_drone_floor_changed):
		navigator.floor_changed.connect(_on_drone_floor_changed)
	_on_map_updated()


func set_viewed_floor(floor_idx: int) -> void:
	viewed_floor = clampi(floor_idx, 0, AutonomyNavigator.NUM_FLOORS - 1)
	_dirty = true
	queue_redraw()


func _on_drone_floor_changed(new_floor: int) -> void:
	viewed_floor = new_floor
	_dirty = true
	queue_redraw()


func _on_map_updated() -> void:
	_dirty = true


func _process(delta: float) -> void:
	if drone == null:
		return
	## Throttle GPU SLAM texture upload to ~8 Hz and vector overlay redraw to ~20 Hz
	_tex_accum_s += delta
	if _dirty and _tex_accum_s >= 0.125:
		_tex_accum_s = 0.0
		_rebuild_grid_texture()
		queue_redraw()
		return
	_redraw_accum_s += delta
	if _redraw_accum_s >= 0.05:
		_redraw_accum_s = 0.0
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var local_pos: Vector2 = event.position
		var world_xz: Vector2 = _pixel_to_world(local_pos)
		target_clicked.emit(world_xz, viewed_floor)
		accept_event()


func _pixel_to_world(px: Vector2) -> Vector2:
	var sz: Vector2 = size
	if sz.x <= 1.0 or sz.y <= 1.0:
		return Vector2.ZERO
	var u: float = clampf(px.x / sz.x, 0.0, 1.0)
	var v: float = clampf(px.y / sz.y, 0.0, 1.0)
	var half_m: float = navigator.get_grid_half_m() if navigator != null else 15.0
	var center_xz: Vector2 = navigator.map_center_xz if navigator != null else Vector2.ZERO
	return center_xz + Vector2((u - 0.5) * 2.0 * half_m, (v - 0.5) * 2.0 * half_m)


func _world_to_pixel(world_xz: Vector2) -> Vector2:
	var half_m: float = navigator.get_grid_half_m() if navigator != null else 15.0
	var center_xz: Vector2 = navigator.map_center_xz if navigator != null else Vector2.ZERO
	var local: Vector2 = world_xz - center_xz
	var u: float = (local.x + half_m) / (2.0 * half_m)
	var v: float = (local.y + half_m) / (2.0 * half_m)
	return Vector2(u * size.x, v * size.y)


func _rebuild_grid_texture() -> void:
	if navigator == null:
		return
	var fm: Dictionary = navigator.get_floor_map(viewed_floor)
	var gs: int = AutonomyNavigator.GRID_SIZE
	var states: PackedInt32Array = fm["grid_state"]
	var fr0: int = RGB_FREE_F2[0] if viewed_floor == 1 else RGB_FREE[0]
	var fr1: int = RGB_FREE_F2[1] if viewed_floor == 1 else RGB_FREE[1]
	var fr2: int = RGB_FREE_F2[2] if viewed_floor == 1 else RGB_FREE[2]

	var total: int = gs * gs
	var ptr: int = 0
	for i in range(total):
		var st: int = states[i]
		if st == 0:
			_pixel_buf[ptr] = fr0
			_pixel_buf[ptr + 1] = fr1
			_pixel_buf[ptr + 2] = fr2
		elif st == 1:
			_pixel_buf[ptr] = RGB_OCCUPIED[0]
			_pixel_buf[ptr + 1] = RGB_OCCUPIED[1]
			_pixel_buf[ptr + 2] = RGB_OCCUPIED[2]
		elif st == 2:
			_pixel_buf[ptr] = RGB_GLASS[0]
			_pixel_buf[ptr + 1] = RGB_GLASS[1]
			_pixel_buf[ptr + 2] = RGB_GLASS[2]
		else:
			_pixel_buf[ptr] = RGB_UNKNOWN[0]
			_pixel_buf[ptr + 1] = RGB_UNKNOWN[1]
			_pixel_buf[ptr + 2] = RGB_UNKNOWN[2]
		ptr += 3

	for fc in (fm["frontier_cells"] as Array):
		var p: int = (fc.y * gs + fc.x) * 3
		_pixel_buf[p] = RGB_FRONTIER[0]
		_pixel_buf[p + 1] = RGB_FRONTIER[1]
		_pixel_buf[p + 2] = RGB_FRONTIER[2]

	_img.set_data(gs, gs, false, Image.FORMAT_RGB8, _pixel_buf)
	_tex.update(_img)
	_dirty = false


func _draw() -> void:

	var rect := Rect2(Vector2.ZERO, size)
	draw_texture_rect(_tex, rect, false)
	draw_rect(rect, Color(0.32, 0.45, 0.58, 0.8), false, 1.5)

	## Environment-specific map reference overlays
	if navigator != null and navigator.outdoor_terrain_mode:
		## Mountain 5km landmarks: Alpine Lake, 500m Relay Beacon, and 1.0 km Fire Lookout Tower
		var lake_px: Vector2 = _world_to_pixel(Vector2(-280.0, -360.0))
		draw_circle(lake_px, 11.0, Color(0.14, 0.42, 0.68, 0.45))
		var b500_px: Vector2 = _world_to_pixel(Vector2(20.0, -500.0))
		draw_arc(b500_px, 4.5, 0.0, TAU, 12, Color(0.20, 0.92, 0.98, 0.9), 1.4)
		var b1k_px: Vector2 = _world_to_pixel(Vector2(0.0, -1000.0))
		draw_arc(b1k_px, 6.0, 0.0, TAU, 14, Color(1.0, 0.58, 0.16, 0.95), 1.8)
		draw_circle(b1k_px, 2.2, Color(1.0, 0.72, 0.24, 0.95))
	elif navigator != null and navigator.cell_size_m > 0.5:
		## Neighborhood overview reference overlays for Maple Ave & Oak Ln
		var maple_tl: Vector2 = _world_to_pixel(Vector2(-60.0, 13.3))
		var maple_br: Vector2 = _world_to_pixel(Vector2(75.0, 21.7))
		draw_rect(Rect2(maple_tl, maple_br - maple_tl), Color(0.32, 0.35, 0.40, 0.32), true)
		var oak_tl: Vector2 = _world_to_pixel(Vector2(17.5, -45.0))
		var oak_br: Vector2 = _world_to_pixel(Vector2(25.5, 65.0))
		draw_rect(Rect2(oak_tl, oak_br - oak_tl), Color(0.32, 0.35, 0.40, 0.32), true)
	else:
		## Indoor House stairwell shaft indicator (x: 7.4..9.8, z: -0.35..4.55)
		var st_tl: Vector2 = _world_to_pixel(Vector2(7.4, -0.35))
		var st_br: Vector2 = _world_to_pixel(Vector2(9.8, 4.55))
		var stair_rect := Rect2(st_tl, st_br - st_tl)
		draw_rect(stair_rect, Color(0.18, 0.82, 0.95, 0.16), true)
		draw_rect(stair_rect, Color(0.18, 0.82, 0.95, 0.72), false, 1.2)
		for s in range(1, 5):
			var sy: float = lerpf(st_tl.y, st_br.y, float(s) / 5.0)
			draw_line(Vector2(st_tl.x, sy), Vector2(st_br.x, sy), Color(0.18, 0.82, 0.95, 0.45), 1.0)

	## Origin (0,0,0) inductive dock marker (Floor 1)
	if viewed_floor == 0:
		var origin_px: Vector2 = _world_to_pixel(Vector2.ZERO)
		draw_arc(origin_px, 6.0, 0.0, TAU, 16, Color(0.22, 1.0, 0.52, 0.9), 1.5)
		draw_line(origin_px + Vector2(-4, 0), origin_px + Vector2(4, 0), Color(0.22, 1.0, 0.52, 0.9), 1.0)
		draw_line(origin_px + Vector2(0, -4), origin_px + Vector2(0, 4), Color(0.22, 1.0, 0.52, 0.9), 1.0)

	if navigator == null or drone == null:
		return

	var fm: Dictionary = navigator.get_floor_map(viewed_floor)
	var trail: PackedVector2Array = fm["trail_points"]
	if trail.size() >= 2:
		var pts: PackedVector2Array = PackedVector2Array()
		pts.resize(trail.size())
		for i in range(trail.size()):
			pts[i] = _world_to_pixel(trail[i])
		draw_polyline(pts, Color(0.35, 0.65, 1.0, 0.55), 1.5, true)

	## Planned A* path & drone icon when viewing the drone's current floor
	if viewed_floor == navigator.current_floor:
		if navigator.current_path_world.size() >= 1:
			var path_pts: PackedVector2Array = PackedVector2Array()
			path_pts.append(_world_to_pixel(Vector2(drone.global_position.x, drone.global_position.z)))
			for p in navigator.current_path_world:
				path_pts.append(_world_to_pixel(p))
			draw_polyline(path_pts, Color(0.18, 0.96, 0.58, 0.95), 2.0, true)

		if navigator.has_active_target:
			var tgt_px: Vector2 = _world_to_pixel(navigator.active_target_world)
			draw_arc(tgt_px, 5.5, 0.0, TAU, 14, Color(1.0, 0.35, 0.82, 0.95), 1.8)

		var d_px: Vector2 = _world_to_pixel(Vector2(drone.global_position.x, drone.global_position.z))
		var yaw: float = drone.global_rotation.y
		var fwd: Vector2 = Vector2(-sin(yaw), -cos(yaw))
		var right: Vector2 = Vector2(cos(yaw), -sin(yaw))
		var tri: PackedVector2Array = PackedVector2Array([
			d_px + fwd * 8.0,
			d_px - fwd * 5.0 + right * 5.0,
			d_px - fwd * 5.0 - right * 5.0,
		])
		draw_colored_polygon(tri, Color(1.0, 0.38, 0.28))
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color.WHITE, 1.2, true)
