extends Node2D

const World = preload("res://scripts/terrain/terrain_world.gd")
const N := World.CHUNK
const S := World.TILE
# Samples run clockwise TL, TR, BR, BL; 5 and 10 keep four-neighbor solids separate.
const SAMPLES := [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.ONE, Vector2i.DOWN]
const P := [Vector2(0,0), Vector2(8,0), Vector2(16,0), Vector2(16,8), Vector2(16,16), Vector2(8,16), Vector2(0,16), Vector2(0,8)]
const POLYS := [
	[], [[0,1,7]], [[1,2,3]], [[0,2,3,7]],
	[[3,4,5]], [[0,1,7],[3,4,5]], [[1,2,4,5]], [[0,2,4,5,7]],
	[[5,6,7]], [[0,1,5,6]], [[1,2,3],[5,6,7]], [[0,2,3,5,6]],
	[[3,4,6,7]], [[0,1,3,4,6]], [[1,2,4,6,7]], [[0,2,4,6]]
]
const CONTOURS := [
	[], [[1,7]], [[1,3]], [[3,7]], [[3,5]], [[1,7],[3,5]], [[1,5]], [[5,7]],
	[[5,7]], [[1,5]], [[1,3],[5,7]], [[3,5]], [[3,7]], [[1,3]], [[1,7]], []
]

var world: World
var key: Vector2i
var debug_flags: Dictionary
var boxes: Array[Rect2] = []
var edges: Array[PackedVector2Array] = []
var collision: StaticBody2D
var shadow: Node2D
var _patches: Array[Dictionary] = []

static func mask(world_data: World, top_left: Vector2i) -> int:
	var result := 0
	for i in 4:
		if world_data.solid(top_left + SAMPLES[i]):
			result |= 1 << i
	return result

func setup(data: World, chunk_key: Vector2i, toggles: Dictionary) -> void:
	world = data
	key = chunk_key
	debug_flags = toggles
	position = Vector2(key * N * S)
	z_index = -2
	name = "Chunk_%d_%d" % [key.x, key.y]
	collision = StaticBody2D.new()
	collision.name = "Collision"
	collision.collision_layer = 1
	collision.collision_mask = 0
	add_child(collision)
	shadow = Node2D.new()
	shadow.name = "Occluders"
	add_child(shadow)
	rebuild()

func rebuild() -> void:
	boxes.clear()
	edges.clear()
	_patches.clear()
	for node in collision.get_children():
		collision.remove_child(node)
		node.queue_free()
	for node in shadow.get_children():
		shadow.remove_child(node)
		node.queue_free()
	var origin := key * N
	for y in N:
		var x := 0
		while x < N:
			if not world.solid(origin + Vector2i(x,y)):
				x += 1
				continue
			var start := x
			while x < N and world.solid(origin + Vector2i(x,y)):
				x += 1
			var rect := Rect2(Vector2(start,y)*S,Vector2(x-start,1)*S)
			boxes.append(rect)
			var collider := CollisionShape2D.new()
			var shape := RectangleShape2D.new()
			shape.size = rect.size
			collider.shape = shape
			collider.position = rect.get_center()
			collision.add_child(collider)
	for y in N:
		for x in N:
			var cell := origin + Vector2i(x,y)
			var at := Vector2(x,y)*S+Vector2.ONE*S*0.5
			var config := mask(world, cell)
			if config == 0:
				continue
			var ids := PackedInt32Array()
			for offset: Vector2i in SAMPLES:
				ids.append(World.material(world.read(cell + offset)))
			_patches.append({"at":at,"mask":config,"ids":ids})
			for segment: Array in CONTOURS[config]:
				edges.append(PackedVector2Array([at+P[segment[0]], at+P[segment[1]]]))
	_build_shadow()
	queue_redraw()

func _build_shadow() -> void:
	if not debug_flags.get("shadows", true):
		return
	# Solid boundaries are merged by scanline. Never generate a shadow wall at a chunk seam.
	var origin := key * N
	for direction: Vector2i in World.CARDINALS:
		var horizontal := direction.y != 0
		for line in N:
			var run := -1
			for t in range(N + 1):
				var cell := Vector2i(t,line) if horizontal else Vector2i(line,t)
				var exposed := t < N and world.blocks_light(origin+cell) and not world.blocks_light(origin+cell+direction)
				if exposed and run < 0:
					run = t
				if not exposed and run >= 0:
					var fixed := line + (1 if direction.x + direction.y > 0 else 0)
					var a := Vector2(run,fixed) if horizontal else Vector2(fixed,run)
					var b := Vector2(t,fixed) if horizontal else Vector2(fixed,t)
					var shape := OccluderPolygon2D.new()
					shape.closed = false
					shape.polygon = PackedVector2Array([a*S,b*S])
					var light_blocker := LightOccluder2D.new()
					light_blocker.occluder = shape
					light_blocker.occluder_light_mask = 1
					shadow.add_child(light_blocker)
					run = -1

func _draw() -> void:
	if world == null:
		return
	for patch in _patches:
		var at: Vector2 = patch.at
		var config: int = patch.mask
		var ids: PackedInt32Array = patch.ids
		var strongest: int = ids[0]
		for id in ids:
			strongest = maxi(strongest, id)
		var ink := world.materials[strongest].base_color
		if debug_flags.get("ao",true) and config != 15:
			ink = ink.darkened(0.17)
		if debug_flags.get("materials",false):
			ink = Color.from_hsv(float(strongest)/7.0,0.72,0.85)
		for face: Array in POLYS[config]:
			var points := PackedVector2Array()
			for i: int in face:
				points.append(at + P[i])
			draw_colored_polygon(points, ink)
		if config == 15 and ids.count(strongest) != 4:
			# Interior junctions preserve each material. Boundary accents use priority.
			for i in 4:
				var quadrant := Vector2(SAMPLES[i]) * S * 0.5
				draw_rect(Rect2(at + quadrant,Vector2.ONE*S*0.5), world.materials[ids[i]].base_color)
		if config == 15 and int(at.x+at.y*3)%80 == 0:
			draw_line(at+Vector2(3,10),at+Vector2(12,10),Color(world.materials[strongest].edge_color,0.22),1.0)
		for seg: Array in CONTOURS[config]:
			var edge_color := Color(world.materials[strongest].edge_color,0.66)
			draw_line(at+P[seg[0]],at+P[seg[1]],edge_color,1.0)
			if debug_flags.get("dual",false):
				draw_circle(at+P[seg[0]],2.0,Color.AQUAMARINE)
		if debug_flags.get("dual",false):
			draw_rect(Rect2(at,Vector2.ONE*S),Color(0.2,0.8,1,0.4),false,1.0)
	if debug_flags.get("grid",false):
		for i in range(N+1):
			var pos := float(i*S)
			draw_line(Vector2(pos,0),Vector2(pos,N*S),Color(1,1,1,0.25))
			draw_line(Vector2(0,pos),Vector2(N*S,pos),Color(1,1,1,0.25))
	if debug_flags.get("chunks",false):
		draw_rect(Rect2(Vector2.ZERO,Vector2.ONE*N*S),Color.YELLOW,false,2.0)
	if debug_flags.get("collision",false):
		for rect in boxes:
			draw_rect(rect,Color(0.35,1.0,0.4,0.55),false,1.0)
	if debug_flags.get("occlusion",false):
		for item: LightOccluder2D in shadow.get_children():
			var line := item.occluder.polygon
			draw_line(line[0],line[1],Color.ORANGE_RED,2.0)
