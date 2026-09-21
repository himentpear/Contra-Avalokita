@tool
extends Control
## Six-second kinetic glyph loop reconstructed from the supplied 720 px movie.
## Each cell is drawn independently from a transparent glyph atlas; no video is played.

const OPENING: Texture2D = preload("res://assets/kinetic_typography/opening_states.png")
const CYCLE: Texture2D = preload("res://assets/kinetic_typography/glyph_cycle.png")
const ACTIVE_INDEX: Texture2D = preload("res://assets/kinetic_typography/state_active_index.png")
const GLYPH_CLOCK: Texture2D = preload("res://assets/kinetic_typography/glyph_clock.png")
const WHITE_CELLS: Texture2D = preload("res://assets/kinetic_typography/white_edge_cells.png")
const WHITE_INDEX: Texture2D = preload("res://assets/kinetic_typography/white_edge_index.png")
const SEALS: Texture2D = preload("res://assets/kinetic_typography/seal_states.png")
const REALM_GLYPHS = preload("res://scripts/six_realm_glyphs.gd")
const LOGICAL_SIZE := 720.0
const GRID := 13
const TILE := 55.0
const PITCH := 55.0
const LOOP_SECONDS := 6.0
const GLYPH_HZ := 30.0
const OPENING_FRAMES := 16
const CYCLE_FRAMES := 16
const REALM_SEAL_RADII := [65.0, 125.0, 175.0, 190.0, 193.0, 193.0,
	180.0, 85.0, 0.0]
const STATE_TIMES := [0.5, 1.0, 1.5, 2.0, 2.5, 2.9, 3.2, 3.5, 3.8,
	4.2, 4.5, 4.8, 4.9, 5.0, 5.1, 5.2, 5.3, 5.5]

enum WideFrameMode { CENTERED_SQUARE, EXTEND_FIELD }
enum GlyphSet { SIX_REALMS, REFERENCE }

var _white_index_map: Image
var _active_index_map: Image
var _glyph_clock_map: Image

@export var auto_play := true:
	set(value):
		auto_play = value
		if is_inside_tree():
			set_process(value)
@export_range(0.0, 6.0, 0.01) var loop_time := 0.0:
	set(value):
		loop_time = fposmod(value, LOOP_SECONDS)
		queue_redraw()
@export var wide_frame_mode := WideFrameMode.EXTEND_FIELD:
	set(value):
		wide_frame_mode = value
		queue_redraw()
@export_range(1.0, 3.0, 0.05) var maximum_wide_aspect := 2.4:
	set(value):
		maximum_wide_aspect = value
		queue_redraw()
@export var glyph_set := GlyphSet.SIX_REALMS:
	set(value):
		glyph_set = value
		queue_redraw()
@export var realm_ink := Color(0.792, 0.133, 0.165):
	set(value):
		realm_ink = value
		queue_redraw()
@export var realm_flash_ink := Color(0.961, 0.957, 0.937):
	set(value):
		realm_flash_ink = value
		queue_redraw()


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_white_index_map = WHITE_INDEX.get_image()
	_active_index_map = ACTIVE_INDEX.get_image()
	_glyph_clock_map = GLYPH_CLOCK.get_image()
	set_process(auto_play)
	queue_redraw()


func _process(delta: float) -> void:
	if auto_play:
		loop_time = fposmod(loop_time + delta, LOOP_SECONDS)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func seek(seconds: float) -> void:
	loop_time = seconds


func _birth_time(column: int, row: int) -> float:
	var vertical := minf(absf(row - 6) * 0.25,
		minf(row * 0.25 + 0.25, (12 - row) * 0.25 + 0.25))
	return absf(column - 6) * 0.25 + vertical


func _state_index(time: float) -> int:
	var best := 0
	var nearest := INF
	for index in range(STATE_TIMES.size()):
		var difference := absf(time - STATE_TIMES[index])
		if difference < nearest:
			nearest = difference
			best = index
	return best


func _white_override_index(time: float, column: int, row: int) -> int:
	if _white_index_map == null:
		_white_index_map = WHITE_INDEX.get_image()
	var frame := _glyph_tick(time)
	var encoded := _white_index_map.get_pixel(column, frame * GRID + row)
	return roundi(encoded.r * 255.0) + roundi(encoded.g * 255.0) * 256 - 1


func _glyph_tick(time: float) -> int:
	return clampi(floori(time * GLYPH_HZ + 0.00001), 0, 179)


func _phase_tick(tick: int) -> int:
	if _glyph_clock_map == null:
		_glyph_clock_map = GLYPH_CLOCK.get_image()
	return roundi(_glyph_clock_map.get_pixel(0, tick).r * 255.0)


func _cycle_index(phase_tick: int, column: int, row: int) -> int:
	# Every cell shares the 30 Hz clock; spatial phase keeps the field varied.
	return posmod(phase_tick + column * 5 + row * 3, CYCLE_FRAMES)


func _cell_source(block: int, column: int, row: int) -> Rect2:
	return Rect2(Vector2((block % 4) * GRID + column,
		floori(float(block) / 4.0) * GRID + row) * TILE,
		Vector2.ONE * TILE)


func _state_cell_active(state: int, column: int, row: int) -> bool:
	if _active_index_map == null:
		_active_index_map = ACTIVE_INDEX.get_image()
	return _active_index_map.get_pixel(column, state * GRID + row).r > 0.5


func _logical_canvas_size() -> Vector2:
	if wide_frame_mode != WideFrameMode.EXTEND_FIELD or size.y <= 0.0:
		return Vector2.ONE * LOGICAL_SIZE
	var aspect := clampf(size.x / size.y, 1.0, maximum_wide_aspect)
	return Vector2(LOGICAL_SIZE * aspect, LOGICAL_SIZE)


func _column_bounds(canvas_width: float) -> Vector2i:
	var extra := ceili(maxf(0.0, canvas_width - LOGICAL_SIZE) / (PITCH * 2.0))
	return Vector2i(-extra, GRID - 1 + extra)


func _source_column(column: int) -> int:
	return posmod(column, GRID)


func _realm_index(phase_tick: int, column: int, row: int) -> int:
	var spatial_hash := ((column + 32) * 73856093) ^ ((row + 1) * 19349663)
	spatial_hash ^= spatial_hash >> 13
	return posmod(phase_tick + spatial_hash, REALM_GLYPHS.RADIX)


func _draw_field_glyph(target: Rect2, column: int, source_column: int,
		row: int, phase_tick: int, override_index: int) -> void:
	if glyph_set == GlyphSet.SIX_REALMS:
		var realm := _realm_index(phase_tick, column, row)
		var ink: Color = realm_flash_ink if override_index >= 0 else realm_ink
		draw_texture_rect(REALM_GLYPHS.TEXTURES[realm], target, false, ink)
	elif override_index >= 0:
		var white_source := Rect2(Vector2(
			override_index % 32,
			floori(float(override_index) / 32.0)) * TILE,
			Vector2.ONE * TILE)
		draw_texture_rect_region(WHITE_CELLS, target, white_source, Color.WHITE)
	else:
		draw_texture_rect_region(CYCLE, target,
			_cell_source(_cycle_index(phase_tick, column, row), source_column, row),
			Color.WHITE)


func _draw_realm_seal(center_x: float, seal_index: int) -> void:
	var radius: float = REALM_SEAL_RADII[seal_index]
	if radius <= 0.0:
		return
	var center := Vector2(center_x, 360.0)
	draw_arc(center, radius, 0.0, TAU, 96, realm_ink, 2.5, true)
	var icon_size := clampf(radius * 0.28, 22.0, 42.0)
	for realm in range(REALM_GLYPHS.RADIX):
		var angle := -PI * 0.5 + TAU * float(realm) / float(REALM_GLYPHS.RADIX)
		var position := center + Vector2.from_angle(angle) * radius * 0.68
		draw_texture_rect(REALM_GLYPHS.TEXTURES[realm],
			Rect2(position - Vector2.ONE * icon_size * 0.5,
				Vector2.ONE * icon_size), false, realm_ink)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	var canvas_size := _logical_canvas_size()
	var fit := minf(size.x / canvas_size.x, size.y / canvas_size.y)
	if fit <= 0.0:
		return
	var origin := (size - canvas_size * fit) * 0.5
	draw_set_transform(origin, 0.0, Vector2.ONE * fit)
	draw_rect(Rect2(Vector2.ZERO, canvas_size), Color.BLACK)
	var field_center_x := canvas_size.x * 0.5
	var bounds := _column_bounds(canvas_size.x)
	var tick := _glyph_tick(loop_time)
	if tick < OPENING_FRAMES and glyph_set == GlyphSet.REFERENCE:
		for row in range(GRID):
			for column in range(GRID):
				var center := Vector2(field_center_x + (column - 6) * PITCH,
					360.0 + (row - 6) * PITCH)
				draw_texture_rect_region(OPENING,
					Rect2(center - Vector2.ONE * 27.0, Vector2.ONE * TILE),
					_cell_source(tick, column, row), Color.WHITE)
		return
	var state := _state_index(loop_time)
	var phase_tick := _phase_tick(tick)
	for row in range(GRID):
		for column in range(bounds.x, bounds.y + 1):
			var source_column := _source_column(column)
			var has_source_white := column >= 0 and column < GRID
			var override_index := (_white_override_index(loop_time, source_column, row)
					if has_source_white else -1)
			if (loop_time < 4.0 and override_index < 0
					and loop_time + 0.0001 < _birth_time(column, row)):
				continue
			if (loop_time >= 4.0 and override_index < 0
					and not _state_cell_active(state, source_column, row)):
				continue
			var center := Vector2(field_center_x + (column - 6) * PITCH,
				360.0 + (row - 6) * PITCH)
			var target := Rect2(center - Vector2.ONE * 27.0,
				Vector2.ONE * TILE)
			_draw_field_glyph(target, column, source_column, row,
				phase_tick, override_index)
	if state >= 9:
		var seal_index := state - 9
		if glyph_set == GlyphSet.SIX_REALMS:
			_draw_realm_seal(field_center_x, seal_index)
		else:
			var seal_source := Rect2(
				Vector2(seal_index % 3, floori(float(seal_index) / 3.0)) * 400.0,
				Vector2.ONE * 400.0)
			draw_texture_rect_region(SEALS,
				Rect2(Vector2(field_center_x - 200.0, 160.0), Vector2.ONE * 400.0),
				seal_source, Color.WHITE)
		# The 30 fps white edge cells belong above the more sparsely sampled seal.
		for row in range(GRID):
			for column in range(GRID):
				var override_index := _white_override_index(loop_time, column, row)
				if override_index < 0:
					continue
				var center := Vector2(field_center_x + (column - 6) * PITCH,
					360.0 + (row - 6) * PITCH)
				var target := Rect2(center - Vector2.ONE * 27.0,
					Vector2.ONE * TILE)
				_draw_field_glyph(target, column, column, row,
					phase_tick, override_index)
