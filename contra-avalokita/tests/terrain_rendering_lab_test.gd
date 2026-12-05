extends SceneTree

const World = preload("res://scripts/terrain/terrain_world.gd")
const Reach = preload("res://scripts/terrain/terrain_reachability.gd")
const View = preload("res://scripts/terrain/terrain_chunk_view.gd")
const LabScene = preload("res://scenes/levels/terrain_rendering_lab.tscn")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _run() -> void:
	var a := World.new(38105)
	var b := World.new(38106)
	var rebuilt := World.new(38105)
	var changes := 0
	_check(Reach.primary_deck(a,74.0,105.0,-245.0,650.0).ok,"Primary deck violates the capsule/jump envelope")
	for y in range(-1,28):
		for x in range(0,87):
			var cell := Vector2i(x,y)
			_check(a.read(cell)==rebuilt.read(cell),"Identical seeds diverged")
			if a.read(cell)!=b.read(cell):
				changes += 1
	_check(changes>25,"Seed should affect at least 25 authored-strata cells")
	_check(World.chunk_of(Vector2i(-1,-33))==Vector2i(-1,-2),"Negative chunk origin")
	var sample := Vector2i(31,2)
	for n in 16:
		var masks := World.new()
		for i in 4:
			if n & (1 << i):
				masks._delta(sample+View.SAMPLES[i],World.pack(4,World.HP[4]))
		_check(View.mask(masks,sample)==n,"Wrong dual-grid mask across a chunk seam: %d" % n)
		_check((not View.POLYS[n].is_empty()) == (n!=0),"Missing visual mask %d" % n)
	_check(World.dirty_chunks(Vector2i(31,31)).size()==4,"Corner should invalidate exactly four chunks")
	_check(not a.damage(Vector2i(2,9),99),"Protected deck must survive edits")
	_check(not a.place(Vector2i(5,3),4),"Unattached placement should fail")
	var edit := Vector2i(62,6)
	_check(a.damage(edit,3) and not a.solid(edit),"Excavation failed")
	var snapshot = JSON.parse_string(JSON.stringify(a.snapshot()))
	var restored = World.restore(snapshot)
	_check(restored != null and not restored.solid(edit) and restored.seed==38105,"Round-trip lost terrain delta")
	_check(World.restore({"version":9,"seed":38105,"edits":[]})==null,"Wrong generator version accepted")
	_check(World.restore({"version":1,"seed":38105,"edits":[[2,9,0]]})==null,"Protected save edit accepted")
	var level := LabScene.instantiate()
	root.add_child(level)
	current_scene = level
	await process_frame
	await process_frame
	await physics_frame
	await physics_frame
	var lab := level.get_node("TerrainLab")
	_check(lab.data != null,"Level failed initialization")
	_check(is_instance_valid(lab.visuals),"HD-2D visual module failed to attach")
	var layer := level.get_node("World/BackgroundWorld/FarBackground") as Parallax2D
	_check(is_equal_approx(layer.scroll_scale.y,1.0),"Default vertical parallax must be locked")
	lab.visuals.call("set_effect_enabled",&"vertical_shaft",true)
	_check(not is_equal_approx(layer.scroll_scale.y,1.0),"Shaft effect did not change vertical parallax")
	lab.visuals.call("set_effect_enabled",&"vertical_shaft",false)
	var bg := level.get_node("World/Lighting/BackgroundLights")
	for light: PointLight2D in bg.find_children("*","PointLight2D",true,false):
		_check((light.range_item_cull_mask & 12) == 0,"Decorative background light is not isolated")
	_check(level.gameplay_world.get_node_or_null("GameplayBackwall") != null,"Ground-synchronized background wall is absent")
	var view: Node2D = lab.chunk_nodes[World.chunk_of(edit)]
	var local: Vector2 = World.center_of(edit) - view.position
	var spaces := root.world_2d.direct_space_state
	var query := PhysicsPointQueryParameters2D.new()
	query.position = World.center_of(edit)
	query.collision_mask = 1
	_check(not spaces.intersect_point(query).is_empty(),"Sample collider absent")
	var blockers: int = view.shadow.get_child_count()
	_check(blockers>0,"Sample chunk lacks shadow boundaries")
	var from := World.center_of(edit+Vector2i.UP)
	var to := World.center_of(edit+Vector2i.DOWN)
	_check(not lab.light_visible(from,to),"Solid tile did not block actor light")
	_check(lab.data.damage(edit,3),"Live damage failed")
	lab._update_edit(edit)
	await physics_frame
	await physics_frame
	_check(spaces.intersect_point(query).is_empty(),"Physics collider survived a dig")
	_check(lab.light_visible(from,to),"Dug tile still blocks actor light")
	_check(view.shadow.get_child_count()>0 and not view.boxes.any(func(rect: Rect2) -> bool: return rect.has_point(local)),"Chunk caches not rebuilt")
	_check(lab.data.place(edit,4),"Live rebuild failed")
	lab._update_edit(edit)
	await physics_frame
	await physics_frame
	_check(not spaces.intersect_point(query).is_empty() and not lab.light_visible(from,to),"Rebuild failed to restore physics/light")
	_check(InputMap.has_action("move_right") and level.player.is_on_floor(),"Interactive movement baseline missing")
	current_scene = null
	level.queue_free()
	await process_frame
	await process_frame
	print("TerrainRenderingLab: ",failures," failures; seed differences=",changes)
	quit(1 if failures else 0)
