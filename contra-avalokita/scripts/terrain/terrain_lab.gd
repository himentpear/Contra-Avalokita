extends Node

const World = preload("res://scripts/terrain/terrain_world.gd")
const View = preload("res://scripts/terrain/terrain_chunk_view.gd")
const LitActor = preload("res://scripts/terrain/terrain_actor_lighting.gd")
const Actor = preload("res://scenes/mud_character.tscn")
const Enemy = preload("res://scripts/training_enemy_controller.gd")
const SAVE := "user://terrain_rendering_lab_v1.json"
const VISUAL_SCRIPT := "res://scripts/rendering/terrain_lab_visuals.gd"
const DEFAULT_SEED := 38105

var data: World
var level: LevelRoot
var gameplay: Node2D
var terrain: Node2D
var hud: Label
var info: Label
var visuals: Node
var target_dummy: MudCharacter
var chosen := 4
var flags := {"ao":true,"shadows":true,"grid":false,"dual":false,"chunks":false,"collision":false,"occlusion":false,"materials":false,"lights":false}
var chunk_nodes: Dictionary = {}
var terrain_lights: Array[PointLight2D] = []
var fps_timer := 0.0
var frames: Array[float] = []
var perf_seconds := 0.0
var proof_mode := false
var proof_baseline := false
var notice := "Fixed seed ready"

func _enter_tree() -> void:
	var bindings := {"move_left":[KEY_A,KEY_LEFT],"move_right":[KEY_D,KEY_RIGHT],"sprint":[KEY_SHIFT],"jump":[KEY_SPACE],"attack":[KEY_J],"block":[KEY_L],"equipment":[KEY_E],"weapon_sword":[KEY_U],"weapon_none":[KEY_I],"debug_rig":[KEY_F1]}
	for action: String in bindings:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for code: int in bindings[action]:
			var event := InputEventKey.new()
			event.physical_keycode = code
			InputMap.action_add_event(action,event)

func _ready() -> void:
	_initialize.call_deferred()

func _initialize() -> void:
	level = get_parent() as LevelRoot
	gameplay = level.gameplay_world
	var fixed := gameplay.get_node("StaticGeometry")
	gameplay.remove_child(fixed)
	fixed.queue_free()
	var obsolete := level.get_node("World/Lighting/GameplayLights/BaseGameplayLight") as PointLight2D
	obsolete.enabled = false
	terrain = Node2D.new()
	terrain.name = "EditableTerrain"
	terrain.light_mask = 4
	gameplay.add_child(terrain)
	var camera := level.get_node("CameraRig/Camera2D") as Camera2D
	camera.limit_left = -192
	camera.limit_right = 1408
	camera.limit_bottom = 464
	camera.zoom = Vector2.ONE
	level.camera_rig.base_zoom = camera.zoom
	_add_backwall()
	_add_lights()
	_add_enemy()
	_attach_lighting(level.player)
	_attach_lighting(target_dummy)
	_build_ui()
	var args := OS.get_cmdline_user_args()
	proof_mode = "--terrain-evidence" in args
	proof_baseline = "--without-lab-visuals" in args
	_regenerate(World.new(DEFAULT_SEED))
	var visual_script := load(VISUAL_SCRIPT) as GDScript if ResourceLoader.exists(VISUAL_SCRIPT,"GDScript") else null
	if not proof_baseline and visual_script and visual_script.can_instantiate():
		visuals = visual_script.new()
		level.add_child(visuals)
		if visuals.has_method("setup"):
			visuals.call("setup",level,level.player)
	if proof_mode:
		_evidence.call_deferred()

func _add_backwall() -> void:
	# This decor is position-locked to terrain. Parallax visuals live in a separate module.
	var wall := Polygon2D.new()
	wall.name = "GameplayBackwall"
	wall.z_index = -10
	wall.polygon = PackedVector2Array([Vector2(-192,144),Vector2(1408,144),Vector2(1408,464),Vector2(-192,464)])
	wall.color = Color("34474e").darkened(0.1)
	wall.light_mask = 4
	gameplay.add_child(wall)
	for x in range(-10,88,5):
		var line := Line2D.new()
		line.points = PackedVector2Array([Vector2(x*16,144), Vector2(x*16,464)])
		line.width = 1
		line.default_color = Color("263b42")
		wall.add_child(line)

func _add_lights() -> void:
	var color_pair := [Color("92c9c6"),Color("c0a16b")]
	var gradient := Gradient.new()
	gradient.set_color(0, Color.WHITE)
	gradient.set_color(1, Color(1,1,1,0))
	var texture := GradientTexture2D.new()
	texture.width = 384
	texture.height = 384
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5,0.5)
	texture.fill_to = Vector2(1.0,0.5)
	texture.gradient = gradient
	var parent := level.get_node("World/Lighting/GameplayLights")
	for i in 5:
		var lamp := PointLight2D.new()
		lamp.position = [Vector2(145,24),Vector2(390,40),Vector2(690,85),Vector2(835,310),Vector2(1180,36)][i]
		lamp.color = color_pair[i%2]
		lamp.texture = texture
		lamp.energy = 1.12
		lamp.range_item_cull_mask = 12
		lamp.range_z_min = -12
		lamp.range_z_max = 15
		lamp.shadow_enabled = true
		lamp.shadow_item_cull_mask = 1
		parent.add_child(lamp)
		terrain_lights.append(lamp)
		LightingRegistry.register_light(lamp)

func _add_enemy() -> void:
	target_dummy = Actor.instantiate() as MudCharacter
	target_dummy.name = "LabSparringPartner"
	target_dummy.player_controlled = false
	target_dummy.position = Vector2(382,139)
	var ai := Enemy.new()
	ai.target_path = NodePath("../../Player")
	target_dummy.add_child(ai)
	gameplay.add_child(target_dummy)
	ai.target = level.player

func _attach_lighting(actor: MudCharacter) -> void:
	var parent := actor.get_node("Visual")
	var original := parent.get_node("CharacterLightingController") as CharacterLightingController
	if original == null:
		return
	original.enabled = false
	var module := LitActor.new()
	module.terrain = self
	module.profile = original.profile
	if original.binding:
		module.binding = original.binding.duplicate() as Resource
	parent.add_child(module)

func _regenerate(new_data: World, respawn: bool = true) -> void:
	data = new_data
	for node: Node in terrain.get_children():
		terrain.remove_child(node)
		node.queue_free()
	chunk_nodes.clear()
	var start := World.chunk_of(World.BOUNDS.position - Vector2i.ONE)
	var finish := World.chunk_of(World.BOUNDS.end)
	for y in range(start.y,finish.y+1):
		for x in range(start.x,finish.x+1):
			var key := Vector2i(x,y)
			if not Rect2i(key*World.CHUNK,Vector2i.ONE*World.CHUNK).grow(1).intersects(World.BOUNDS):
				continue
			var view := View.new()
			view.light_mask = 4
			view.setup(data,key,flags)
			terrain.add_child(view)
			chunk_nodes[key] = view
	if respawn:
		_spawn_at(0)
	_update_ui()

func _spawn_at(zone: int) -> void:
	var spots := [Vector2(190,141),Vector2(445,141),Vector2(690,200),Vector2(970,140),Vector2(720,241),Vector2(1280,40)]
	level.player.position = spots[zone]
	level.player.velocity = Vector2.ZERO
	level.get_viewport().get_camera_2d().reset_smoothing()

func _update_edit(cell: Vector2i) -> void:
	for key: Vector2i in World.dirty_chunks(cell):
		if chunk_nodes.has(key):
			chunk_nodes[key].rebuild()
	_update_ui()

func light_visible(from: Vector2, to: Vector2) -> bool:
	if data == null or not flags.shadows:
		return true
	var start := terrain.to_local(from)
	var end := terrain.to_local(to)
	var ray := end-start
	var current := World.cell_of(start)
	var finish := World.cell_of(end)
	if current == finish:
		return true
	# Exact grid traversal checks even narrow crossings without relying on ray samples.
	var step := Vector2i(signf(ray.x),signf(ray.y))
	var delta := Vector2(INF if step.x == 0 else absf(World.TILE/ray.x), INF if step.y == 0 else absf(World.TILE/ray.y))
	var edge := Vector2(current+Vector2i(1 if step.x>0 else 0,1 if step.y>0 else 0))*World.TILE
	var progress := Vector2(INF if step.x == 0 else (edge.x-start.x)/ray.x, INF if step.y == 0 else (edge.y-start.y)/ray.y)
	for i in 256:
		if progress.x < progress.y:
			current.x += step.x
			progress.x += delta.x
		else:
			current.y += step.y
			progress.y += delta.y
		if current == finish:
			return true
		if data.blocks_light(current):
			return false
	return false

func place_safe(cell: Vector2i) -> bool:
	var area := Rect2(Vector2(cell*World.TILE),Vector2.ONE*World.TILE)
	for actor in [level.player,target_dummy]:
		var p: Vector2 = terrain.to_local(actor.global_position)
		if area.intersects(Rect2(p-Vector2(15,76),Vector2(30,77))):
			return false
	return data.place(cell,chosen)

func _unhandled_input(event: InputEvent) -> void:
	if data == null:
		return
	if event is InputEventMouseButton and event.pressed and event.shift_pressed:
		var cell := World.cell_of(terrain.get_local_mouse_position())
		var updated := false
		if event.button_index == MOUSE_BUTTON_LEFT:
			updated = data.damage(cell)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			updated = place_safe(cell)
		else:
			return
		notice = "Edited %s" % cell if updated else "Protected, occupied or unsupported"
		if updated:
			_update_edit.call_deferred(cell)
		else:
			_update_ui()
		get_viewport().set_input_as_handled()
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key: int = event.physical_keycode
	if event.shift_pressed and key >= KEY_1 and key <= KEY_6:
		_spawn_at(key-KEY_1)
	elif key >= KEY_1 and key <= KEY_6:
		chosen = key-KEY_1+1
	elif key == KEY_F5:
		notice = "Fixed seed regenerated"
		_regenerate(World.new(DEFAULT_SEED))
	elif key == KEY_F6:
		notice = "Random seed regenerated"
		_regenerate(World.new(int(randi() & 0x7fffffff)))
	elif key == KEY_F8:
		var file := FileAccess.open(SAVE,FileAccess.WRITE)
		if file:
			file.store_string(JSON.stringify(data.snapshot()))
			file.close()
		notice = "Saved terrain delta" if file else "Save failed"
	elif key == KEY_F9:
		var restored = null
		if FileAccess.file_exists(SAVE):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
			if parsed is Dictionary:
				restored = World.restore(parsed)
		notice = "Terrain restored" if restored else "No compatible terrain save"
		if restored:
			_regenerate(restored)
	elif key == KEY_F10:
		hud.visible = not hud.visible
		info.visible = hud.visible
	elif key == KEY_F11:
		frames.clear()
		perf_seconds = 8.0
		notice = "Measuring 8 seconds..."
	else:
		return
	get_viewport().set_input_as_handled()
	_update_ui()

func _build_ui() -> void:
	var panel := VBoxContainer.new()
	panel.position = Vector2(10,8)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	level.ui.add_child(panel)
	hud = Label.new()
	hud.add_theme_font_size_override("font_size",9)
	panel.add_child(hud)
	info = Label.new()
	info.add_theme_font_size_override("font_size",9)
	panel.add_child(info)
	var row := HFlowContainer.new()
	row.custom_minimum_size = Vector2(520,0)
	panel.add_child(row)
	for id: String in flags:
		_add_toggle(row,id)
	for id in ["megastructures","cool_warm_grade","emissive_beams","aerial_perspective","foreground_fade","vignette","vertical_shaft"]:
		_add_toggle(row,id)
	hud.visibility_changed.connect(func() -> void: row.visible = hud.visible)

func _add_toggle(row: Control, id: String) -> void:
	var button := Button.new()
	button.text = id
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size",9)
	row.add_child(button)
	button.pressed.connect(func() -> void:
		if flags.has(id):
			flags[id] = not flags[id]
			for view: Node in chunk_nodes.values():
				if id == "shadows":
					view.rebuild()
				else:
					view.queue_redraw()
			for light in terrain_lights:
				light.shadow_enabled = flags.shadows
				if id == "lights":
					light.queue_redraw()
			for actor in [level.player,target_dummy]:
				for controller in actor.find_children("*","CharacterLightingController",true,false):
					if controller is LitActor:
						controller.debug_draw = flags.lights
			notice = "%s: %s" % [id,flags[id]]
		elif is_instance_valid(visuals) and visuals.has_method("toggle_effect"):
			if id == "shaft" and visuals.has_method("toggle_shaft"):
				visuals.call("toggle_shaft")
				notice = "shaft changed"
			else:
				notice = "%s: %s" % [id,visuals.call("toggle_effect",StringName(id))]
		else:
			notice = "Visual module not loaded"
		_update_ui())

func _update_ui() -> void:
	if hud == null:
		return
	hud.text = "TERRAIN LAB | Seed %s | %s | Material: %s" % [data.seed,notice,World.NAMES[chosen]]
	var fps := Engine.get_frames_per_second()
	info.text = "Shift+L/R click edit | 1-6 materials | Shift+1-6 zones | F5/F6 seed | F8/F9 save/load | F10 UI | F11 measure\n%0.0f fps | %0.1f ms | %d chunks loaded | %d visible | %d draws | %d lamps | %d deltas" % [fps, 1000.0/maxf(fps,1.0), chunk_nodes.size(), _visible_chunks(), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),terrain_lights.size(),data.edits.size()]

func _visible_chunks() -> int:
	if terrain == null:
		return 0
	var screen := terrain.get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	var count := 0
	for node: Node2D in chunk_nodes.values():
		if screen.intersects(Rect2(node.global_position,Vector2.ONE*World.CHUNK*World.TILE)):
			count += 1
	return count

func _process(delta: float) -> void:
	if data == null:
		return
	fps_timer += delta
	if fps_timer >= 0.33:
		fps_timer = 0.0
		_update_ui()
	if perf_seconds > 0.0:
		perf_seconds -= delta
		frames.append(delta*1000.0)
		if perf_seconds <= 0.0 and not frames.is_empty():
			var total := 0.0
			for f in frames:
				total += f
			frames.sort()
			notice = "Mean %.2fms / P95 %.2fms" % [total/frames.size(),frames[clampi(ceili(frames.size()*0.95)-1,0,frames.size()-1)]]
			_update_ui()

func _evidence() -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().quit(2)
		return
	var output := "res://artifacts/terrain_lab"
	var video_dir := "user://terrain_lab_capture"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(video_dir))
	target_dummy.process_mode = Node.PROCESS_MODE_DISABLED
	level.camera_rig.follow_target = null
	var camera := get_viewport().get_camera_2d()
	camera.position = Vector2(320,54)
	await get_tree().create_timer(1.25).timeout
	await _capture(output+("/station-before.png" if proof_baseline else "/station-after.png"))
	perf_seconds = 8.0
	await get_tree().create_timer(8.2).timeout
	print("TERRAIN LAB (visuals=",is_instance_valid(visuals),"): ",notice," samples=",frames.size()," visible=",_visible_chunks()," actors=2 gameplay_lamps=",terrain_lights.size()," viewport=",get_viewport().get_visible_rect().size)
	if proof_baseline:
		get_tree().quit()
		return
	if is_instance_valid(visuals) and visuals.has_method("get_effect_ids"):
		for id: StringName in visuals.call("get_effect_ids"):
			if id == &"vertical_shaft":
				continue
			visuals.call("set_effect_enabled",id,false)
			await get_tree().create_timer(0.28).timeout
			await _capture(output+"/effect-off-"+String(id)+".png")
			visuals.call("set_effect_enabled",id,true)
	camera.position = Vector2(990,52)
	_spawn_at(3)
	await get_tree().create_timer(0.45).timeout
	await _capture(output+"/edit-before.png")
	var cell := Vector2i(62,6)
	if data.damage(cell,3):
		_update_edit(cell)
	await get_tree().create_timer(0.28).timeout
	await _capture(output+"/edit-after-dig.png")
	if data.place(cell,4):
		_update_edit(cell)
	await get_tree().create_timer(0.28).timeout
	await _capture(output+"/edit-after-rebuild.png")
	_spawn_at(2)
	camera.position = Vector2(690,210)
	visuals.call("set_effect_enabled",&"vertical_shaft",true) if is_instance_valid(visuals) else null
	await get_tree().create_timer(0.42).timeout
	await _capture(output+"/shaft.png")
	visuals.call("set_effect_enabled",&"vertical_shaft",false) if is_instance_valid(visuals) else null
	_spawn_at(0)
	camera.position = Vector2(190,98)
	level.camera_rig.follow_target = level.player
	Input.action_press("move_right")
	Input.action_press("sprint")
	for i in 36:
		await get_tree().create_timer(1.0/12.0).timeout
		await _capture(video_dir+"/frame%03d.png" % i)
	Input.action_release("move_right")
	Input.action_release("sprint")
	print("TERRAIN CAPTURE FRAMES: ",ProjectSettings.globalize_path(video_dir))
	get_tree().quit()

func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	var error := get_viewport().get_texture().get_image().save_png(path)
	if error != OK:
		push_error("Cannot save terrain screenshot: "+path)
