extends RefCounted

const MaterialSpec = preload("res://scripts/terrain/terrain_material.gd")
const TILE := 16
const CHUNK := 32
const VERSION := 1
const BOUNDS := Rect2i(-12, -18, 100, 47)
const CARDINALS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const NAMES := ["Air", "Soil", "Rock", "Concrete", "Metal", "Machine shell", "Ritual stone"]
const COLORS := ["10191f", "625f51", "34474e", "77796d", "435b65", "3a4e58", "6e5c47"]
const EDGES := ["10191f", "99917b", "718488", "8fa5a2", "92c9c6", "76abaa", "c0a16b"]
const HP := [0, 1, 2, 2, 2, 2, 3]
const SUPPORT := 1
const PROTECTED := 2

var seed: int
var chunks: Dictionary = {}
var edits: Dictionary = {}
var materials: Array[MaterialSpec] = []

func _init(world_seed: int = 38105) -> void:
	seed = world_seed
	for id in NAMES.size():
		var definition: MaterialSpec = MaterialSpec.make(id,NAMES[id],Color(COLORS[id]),Color(EDGES[id]),HP[id])
		definition.solid = id != 0
		definition.light_transmission = 0.0 if id != 0 else 1.0
		materials.append(definition)

static func chunk_of(cell: Vector2i) -> Vector2i:
	return Vector2i(floori(float(cell.x) / CHUNK), floori(float(cell.y) / CHUNK))

static func cell_of(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / TILE), floori(point.y / TILE))

static func center_of(cell: Vector2i) -> Vector2:
	return Vector2(cell * TILE) + Vector2.ONE * TILE * 0.5

static func material(value: int) -> int:
	return value & 255

static func flags(value: int) -> int:
	return (value >> 16) & 255

static func durability(value: int) -> int:
	return (value >> 8) & 255

static func pack(id: int, hp: int, structure: int = 0) -> int:
	return id | (hp << 8) | (structure << 16)

# Global-coordinate deterministic streams: topology and strata use different salts.
func _stream(x: int, y: int, salt: int) -> int:
	var v := (seed & 0x7fffffff) ^ ((x * 73856093) & 0x7fffffff) ^ ((y * 19349663) & 0x7fffffff) ^ salt
	v = ((v ^ (v >> 16)) * 0x45d9f3b) & 0x7fffffff
	v = ((v ^ (v >> 16)) * 0x45d9f3b) & 0x7fffffff
	return v ^ (v >> 16)

func base_cell(cell: Vector2i) -> int:
	if not BOUNDS.has_point(cell):
		return 0
	var x := cell.x
	var y := cell.y
	if x == BOUNDS.position.x or x == BOUNDS.end.x - 1 or y >= 28:
		return pack(3, HP[3], PROTECTED)
	if y < 9:
		if (x >= 62 and x <= 69 and y == 6) or (x >= 75 and x <= 81 and y == 3):
			return pack(4, HP[4])
		if (x == 83 and y >= 4) or (x == 84 and y >= 3):
			return pack(5, HP[5])
		return 0
	if y == 9 and (x < 40 or x >= 48):
		var id := 6 if x >= 20 and x < 40 else (3 if x < 20 else 4)
		return pack(id, HP[id], SUPPORT)
	# Station and altar share a fixed traversable deck. Adjacent shaft room
	# connects via two offset ledges to the seeded cave and service passage.
	if Rect2i(40, 9, 8, 17).has_point(cell):
		if (y == 9 and (x < 42 or x >= 46)) or (y == 13 and x < 42) or (y == 17 and x < 42) or y == 25:
			return pack(4, HP[4])
		return 0
	if Rect2i(46, 16, 37, 9).has_point(cell):
		if (y >= 22 and x == 71 + _stream(0, 0, 77123) % 4) or (y == 24 and _stream(x, 0, 33771) % 4 == 0):
			return pack(1, HP[1])
		return 0
	if x >= 46 and y == 20:
		return 0
	var id := 1 if _stream(x >> 2, y >> 1, 54321) % 5 < 2 else 2
	return pack(id, HP[id])

func get_chunk(key: Vector2i) -> PackedInt32Array:
	if not chunks.has(key):
		var data := PackedInt32Array()
		data.resize(CHUNK * CHUNK)
		var origin := key * CHUNK
		for y in CHUNK:
			for x in CHUNK:
				data[y * CHUNK + x] = base_cell(origin + Vector2i(x, y))
		chunks[key] = data
	return chunks[key]

func read(cell: Vector2i) -> int:
	if not BOUNDS.has_point(cell):
		return 0
	var key := chunk_of(cell)
	var local := cell - key * CHUNK
	return get_chunk(key)[local.y * CHUNK + local.x]

func solid(cell: Vector2i) -> bool:
	return materials[material(read(cell))].solid

func blocks_light(cell: Vector2i) -> bool:
	return materials[material(read(cell))].light_transmission < 0.5

func _delta(cell: Vector2i, value: int) -> void:
	var key := chunk_of(cell)
	var local := cell - key * CHUNK
	var data := get_chunk(key)
	data[local.y * CHUNK + local.x] = value
	chunks[key] = data
	if value == base_cell(cell):
		edits.erase(cell)
	else:
		edits[cell] = value

func damage(cell: Vector2i, strength: int = 1) -> bool:
	var value := read(cell)
	if strength <= 0 or value == 0 or flags(value) != 0:
		return false
	var hp := durability(value) - strength
	_delta(cell, pack(material(value), hp) if hp > 0 else 0)
	return true

func place(cell: Vector2i, id: int) -> bool:
	if id < 1 or id >= NAMES.size() or not BOUNDS.has_point(cell) or solid(cell):
		return false
	for direction: Vector2i in CARDINALS:
		if solid(cell + direction):
			_delta(cell, pack(id, materials[id].durability))
			return true
	return false

static func dirty_chunks(cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for y in range(-1, 2):
		for x in range(-1, 2):
			var key := chunk_of(cell + Vector2i(x, y))
			if key not in result:
				result.append(key)
	return result

func snapshot() -> Dictionary:
	var entries: Array[Array] = []
	var cells := edits.keys()
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	for cell: Vector2i in cells:
		entries.append([cell.x, cell.y, int(edits[cell])])
	return {"version": VERSION, "seed": seed, "edits": entries}

static func restore(data: Dictionary):
	var version = data.get("version")
	var seed_value = data.get("seed")
	if (not version is int and not version is float) or int(version) != VERSION or not data.get("edits") is Array:
		return null
	if not seed_value is int and not seed_value is float:
		return null
	var result = new(int(seed_value))
	for entry in data.get("edits"):
		if not entry is Array or entry.size() != 3:
			return null
		for part in entry:
			if not part is int and not part is float:
				return null
			if float(part) != floorf(float(part)) or absf(float(part)) > 0x7fffffff:
				return null
		var cell := Vector2i(int(entry[0]), int(entry[1]))
		var value := int(entry[2])
		var id := material(value)
		if not BOUNDS.has_point(cell) or value < 0 or value > 0xffff or flags(result.base_cell(cell)) != 0:
			return null
		if value != 0 and (id < 1 or id >= HP.size() or durability(value) == 0 or durability(value) > HP[id]):
			return null
		result._delta(cell, value)
	return result
