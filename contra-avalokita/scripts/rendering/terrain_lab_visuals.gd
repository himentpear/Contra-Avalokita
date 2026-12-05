class_name TerrainLabVisuals
extends Node

## Independently mountable front-view HD-2D visual module for terrain rendering labs.
##
## Entry contract:
##   1. Mount this node as a child of the lab's LevelRoot.
##   2. Call setup(level: Node2D, actor: Node2D) -> void.
##   3. Toggle individual visual layers via toggle_effect(id: StringName) -> bool.
##
## Compatibility guarantees:
##   - Reuses LevelRoot's 4 background Parallax2D layers and 2 foreground Parallax2D layers.
##   - Preserves default vertical parallax scale = 1.0 unless vertical_shaft_mode is explicitly enabled.
##   - Uses pure unshaded / additive canvas shaders with zero screen-texture blur on characters or UI.
##   - Does not modify renderer settings or original scenes; cleans up all spawned nodes on teardown.

const DEFAULT_PROFILE_PATH := "res://resources/terrain_lab_visual_profile.tres"
const BEAM_SHADER := preload("res://shaders/terrain_lab_beam.gdshader")
const HAZE_SHADER := preload("res://shaders/terrain_lab_haze.gdshader")
const VIGNETTE_SHADER := preload("res://shaders/terrain_lab_vignette.gdshader")

const EFFECT_MEGASTRUCTURES := &"megastructures"
const EFFECT_COOL_WARM := &"cool_warm_grade"
const EFFECT_EMISSIVE_BEAMS := &"emissive_beams"
const EFFECT_AERIAL_PERSPECTIVE := &"aerial_perspective"
const EFFECT_FOREGROUND_FADE := &"foreground_fade"
const EFFECT_VIGNETTE := &"vignette"
const EFFECT_VERTICAL_SHAFT := &"vertical_shaft"

const ALL_EFFECT_IDS: Array[StringName] = [
	EFFECT_MEGASTRUCTURES,
	EFFECT_COOL_WARM,
	EFFECT_EMISSIVE_BEAMS,
	EFFECT_AERIAL_PERSPECTIVE,
	EFFECT_FOREGROUND_FADE,
	EFFECT_VIGNETTE,
	EFFECT_VERTICAL_SHAFT,
]

const LAYER_CONFIGS := [
	{"key": &"far_bg", "domain": &"bg", "name": "FarBackground", "z": -90, "light_mask": 1},
	{"key": &"distant_bg", "domain": &"bg", "name": "DistantStructures", "z": -70, "light_mask": 2},
	{"key": &"mid_bg", "domain": &"bg", "name": "MidBackground", "z": -50, "light_mask": 2},
	{"key": &"near_bg", "domain": &"bg", "name": "NearBackground", "z": -30, "light_mask": 2},
	{"key": &"near_fg", "domain": &"fg", "name": "NearForeground", "z": 45, "light_mask": 16},
	{"key": &"front_occluders", "domain": &"fg", "name": "FrontOccluders", "z": 65, "light_mask": 16},
]

@export var profile: TerrainLabVisualProfile

var _level: Node2D
var _actor: Node2D
var _is_setup := false
var _elapsed := 0.0

var _effect_states: Dictionary = {}
var _layers: Dictionary = {} # StringName -> Parallax2D
var _original_scroll_scales: Dictionary = {} # StringName -> Vector2
var _created_nodes: Array[Node] = []

var _megastructure_roots: Dictionary = {} # StringName -> Node2D
var _haze_nodes: Array[CanvasItem] = []
var _emissive_nodes: Array[CanvasItem] = []
var _beam_nodes: Array[CanvasItem] = []
var _warm_accent_nodes: Array[CanvasItem] = []
var _cool_accent_nodes: Array[CanvasItem] = []
var _warm_lights: Array[PointLight2D] = []
var _rotating_gears: Array[Dictionary] = [] # {node: Node2D, speed: float}
var _foreground_occluders: Array[Dictionary] = [] # {node: Node2D, base_alpha: float, radius_scale: float}

var _canvas_modulate: CanvasModulate
var _canvas_modulate_owned := false
var _original_canvas_modulate_color := Color.WHITE
var _vignette_rect: ColorRect

var _white_texture: ImageTexture
var _radial_light_texture: GradientTexture2D
var _emissive_material: CanvasItemMaterial


func _exit_tree() -> void:
	teardown()


func setup(level: Node2D, actor: Node2D) -> void:
	if not is_instance_valid(level):
		push_warning("TerrainLabVisuals.setup: level is null or invalid.")
		return

	teardown()

	_level = level
	_actor = actor if is_instance_valid(actor) else _resolve_fallback_actor(level)
	_ensure_profile()
	_ensure_shared_resources()
	_init_effect_states_from_profile()

	_resolve_or_create_parallax_layers()
	_apply_parallax_scales()
	_build_megastructures()
	_build_cool_warm_lighting()
	_build_emissive_beams()
	_build_aerial_perspective()
	_collect_foreground_occluders()
	_build_vignette()

	_is_setup = true
	_sync_all_effects()


func toggle_effect(id: StringName) -> bool:
	if not _effect_states.has(id):
		push_warning("TerrainLabVisuals.toggle_effect: unknown effect id '%s'." % String(id))
		return false
	var next_state := not bool(_effect_states[id])
	return set_effect_enabled(id, next_state)


func set_effect_enabled(id: StringName, enabled: bool) -> bool:
	if not _effect_states.has(id):
		push_warning("TerrainLabVisuals.set_effect_enabled: unknown effect id '%s'." % String(id))
		return false
	_effect_states[id] = enabled
	if id == EFFECT_VERTICAL_SHAFT:
		set_vertical_shaft_mode(enabled)
		return enabled
	if _is_setup:
		_apply_effect_state(id)
	return enabled


func is_effect_enabled(id: StringName) -> bool:
	return bool(_effect_states.get(id, false))


func get_effect_ids() -> Array[StringName]:
	return ALL_EFFECT_IDS.duplicate()


func set_vertical_shaft_mode(enabled: bool) -> void:
	_ensure_profile()
	_effect_states[EFFECT_VERTICAL_SHAFT] = enabled
	profile.vertical_shaft_mode = enabled
	if _is_setup:
		_apply_parallax_scales()


func apply_profile(new_profile: TerrainLabVisualProfile = null) -> void:
	if new_profile != null:
		profile = new_profile
	if _is_setup and is_instance_valid(_level):
		setup(_level, _actor)


func teardown() -> void:
	# Restore original scroll scales on reused Parallax2D layers.
	for layer_key: StringName in _original_scroll_scales.keys():
		var layer := _layers.get(layer_key) as Parallax2D
		if is_instance_valid(layer) and not _created_nodes.has(layer):
			layer.scroll_scale = _original_scroll_scales[layer_key]

	# Restore original CanvasModulate color if we reused the level's node.
	if is_instance_valid(_canvas_modulate) and not _canvas_modulate_owned:
		_canvas_modulate.color = _original_canvas_modulate_color

	# Restore original alpha on reused foreground children.
	for entry in _foreground_occluders:
		var node := entry.get("node") as Node2D
		if is_instance_valid(node) and not _created_nodes.has(node):
			var c := node.modulate
			c.a = float(entry.get("base_alpha", 1.0))
			node.modulate = c

	# Free every node we created.
	for i in range(_created_nodes.size() - 1, -1, -1):
		var created := _created_nodes[i]
		if is_instance_valid(created):
			created.queue_free()

	_created_nodes.clear()
	_layers.clear()
	_original_scroll_scales.clear()
	_megastructure_roots.clear()
	_haze_nodes.clear()
	_emissive_nodes.clear()
	_beam_nodes.clear()
	_warm_accent_nodes.clear()
	_cool_accent_nodes.clear()
	_warm_lights.clear()
	_rotating_gears.clear()
	_foreground_occluders.clear()
	_canvas_modulate = null
	_canvas_modulate_owned = false
	_vignette_rect = null
	_is_setup = false


func _process(delta: float) -> void:
	if not _is_setup or not is_instance_valid(_level):
		return
	_elapsed += delta

	# Rotate mechanical dharma-wheels / gears slowly when megastructures are active.
	if is_effect_enabled(EFFECT_MEGASTRUCTURES):
		for entry in _rotating_gears:
			var gear := entry.get("node") as Node2D
			if is_instance_valid(gear):
				gear.rotation += float(entry.get("speed", 0.1)) * delta

	# Subtle warm furnace breathing on scoped PointLight2D pools.
	if is_effect_enabled(EFFECT_COOL_WARM):
		for idx in _warm_lights.size():
			var light := _warm_lights[idx]
			if is_instance_valid(light):
				var wave := 0.92 + 0.08 * sin(_elapsed * 1.45 + float(idx) * 1.37)
				light.energy = profile.warm_light_energy * wave

	# Update foreground proximity fade in canvas space (accurately follows Parallax2D scroll).
	_update_foreground_fade(delta)


func _ensure_profile() -> void:
	if profile != null:
		return
	if ResourceLoader.exists(DEFAULT_PROFILE_PATH):
		profile = load(DEFAULT_PROFILE_PATH) as TerrainLabVisualProfile
	if profile == null:
		profile = TerrainLabVisualProfile.new()


func _ensure_shared_resources() -> void:
	if _white_texture == null:
		var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_white_texture = ImageTexture.create_from_image(img)

	if _radial_light_texture == null:
		var grad := Gradient.new()
		grad.colors = PackedColorArray([Color(1.0, 0.95, 0.85, 1.0), Color(1.0, 0.80, 0.55, 0.0)])
		_radial_light_texture = GradientTexture2D.new()
		_radial_light_texture.gradient = grad
		_radial_light_texture.width = 128
		_radial_light_texture.height = 128
		_radial_light_texture.fill = GradientTexture2D.FILL_RADIAL
		_radial_light_texture.fill_from = Vector2(0.5, 0.5)
		_radial_light_texture.fill_to = Vector2(0.5, 0.0)

	if _emissive_material == null:
		_emissive_material = CanvasItemMaterial.new()
		_emissive_material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_emissive_material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED


func _init_effect_states_from_profile() -> void:
	_effect_states = {
		EFFECT_MEGASTRUCTURES: profile.enable_megastructures,
		EFFECT_COOL_WARM: profile.enable_cool_warm_grade,
		EFFECT_EMISSIVE_BEAMS: profile.enable_emissive_beams,
		EFFECT_AERIAL_PERSPECTIVE: profile.enable_aerial_perspective,
		EFFECT_FOREGROUND_FADE: profile.enable_foreground_fade,
		EFFECT_VIGNETTE: profile.enable_vignette,
		EFFECT_VERTICAL_SHAFT: profile.vertical_shaft_mode,
	}


func _resolve_fallback_actor(level: Node2D) -> Node2D:
	var candidate = level.get("player")
	if candidate is Node2D and is_instance_valid(candidate):
		return candidate as Node2D
	var from_tree := level.get_node_or_null("World/GameplayWorld/Player") as Node2D
	return from_tree


func _resolve_domain_node(domain_prop: StringName, fallback_path: String, create_name: String) -> Node2D:
	var prop_val = _level.get(domain_prop)
	if prop_val is Node2D and is_instance_valid(prop_val):
		return prop_val as Node2D
	var existing := _level.get_node_or_null(fallback_path) as Node2D
	if is_instance_valid(existing):
		return existing

	var world_node := _level.get("world") as Node2D
	if not is_instance_valid(world_node):
		world_node = _level.get_node_or_null("World") as Node2D
	if not is_instance_valid(world_node):
		world_node = Node2D.new()
		world_node.name = "TerrainLabWorld"
		_level.add_child(world_node)
		_track_created(world_node)

	var container := Node2D.new()
	container.name = create_name
	world_node.add_child(container)
	_track_created(container)
	return container


func _resolve_or_create_parallax_layers() -> void:
	var bg_world := _resolve_domain_node(&"background_world", "World/BackgroundWorld", "BackgroundWorld")
	var fg_world := _resolve_domain_node(&"foreground_world", "World/ForegroundWorld", "ForegroundWorld")

	for cfg in LAYER_CONFIGS:
		var layer_key: StringName = cfg["key"]
		var parent_world: Node2D = bg_world if cfg["domain"] == &"bg" else fg_world
		var layer_name: String = cfg["name"]
		var layer := parent_world.get_node_or_null(layer_name) as Parallax2D
		if is_instance_valid(layer):
			_original_scroll_scales[layer_key] = layer.scroll_scale
		else:
			layer = Parallax2D.new()
			layer.name = layer_name
			layer.z_index = int(cfg["z"])
			layer.light_mask = int(cfg["light_mask"])
			parent_world.add_child(layer)
			_track_created(layer)
		_layers[layer_key] = layer


func _apply_parallax_scales() -> void:
	var shaft_enabled := is_effect_enabled(EFFECT_VERTICAL_SHAFT)
	for cfg in LAYER_CONFIGS:
		var layer_key: StringName = cfg["key"]
		var layer := _layers.get(layer_key) as Parallax2D
		if not is_instance_valid(layer):
			continue
		var target_scale := profile.get_layer_scroll_scale(layer_key, shaft_enabled)
		if _original_scroll_scales.has(layer_key):
			# Preserve the host scene's authored horizontal parallax while enforcing vertical policy.
			var orig: Vector2 = _original_scroll_scales[layer_key]
			layer.scroll_scale = Vector2(orig.x, target_scale.y)
		else:
			layer.scroll_scale = target_scale


func _build_megastructures() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = profile.layout_seed

	for cfg in LAYER_CONFIGS:
		var layer_key: StringName = cfg["key"]
		var layer := _layers.get(layer_key) as Parallax2D
		if not is_instance_valid(layer):
			continue
		var root := Node2D.new()
		root.name = "TerrainLabMegastructures_%s" % String(layer_key)
		root.z_index = -2 if cfg["domain"] == &"bg" else 2
		root.light_mask = int(cfg["light_mask"])
		layer.add_child(root)
		_track_created(root)
		_megastructure_roots[layer_key] = root

	_populate_far_megastructures(rng)
	_populate_distant_megastructures(rng)
	_populate_mid_megastructures(rng)
	_populate_near_megastructures(rng)
	_populate_foreground_megastructures(rng)


func _get_vertical_tiers() -> Array[float]:
	var tiers: Array[float] = [profile.horizon_y]
	if profile.vertical_shaft_mode:
		var step := 420.0
		var y := profile.horizon_y - step
		while y >= profile.vertical_shaft_y_min:
			tiers.append(y)
			y -= step
		y = profile.horizon_y + step
		while y <= profile.vertical_shaft_y_max:
			tiers.append(y)
			y += step
	return tiers


func _populate_far_megastructures(rng: RandomNumberGenerator) -> void:
	var root := _megastructure_roots.get(&"far_bg") as Node2D
	if not is_instance_valid(root):
		return
	var spacing := maxf(profile.megastructure_spacing * 1.25, 240.0)
	var base_col := profile.far_structure_color
	var trim_col := profile.far_structure_color.lightened(0.14)

	for tier_y in _get_vertical_tiers():
		var x := profile.span_x_min
		var idx := 0
		while x <= profile.span_x_max:
			var spire_h := rng.randf_range(260.0, 420.0)
			var spire_w := rng.randf_range(95.0, 170.0)
			var anchor := Node2D.new()
			anchor.position = Vector2(x + rng.randf_range(-35.0, 35.0), tier_y + 180.0)
			root.add_child(anchor)

			# Stepped ziggurat-cathedral monolith silhouette.
			var body := Polygon2D.new()
			body.color = base_col
			body.light_mask = 1
			var hw := spire_w * 0.5
			body.polygon = PackedVector2Array([
				Vector2(-hw, 160.0),
				Vector2(-hw * 0.82, -spire_h * 0.42),
				Vector2(-hw * 0.54, -spire_h * 0.42),
				Vector2(-hw * 0.46, -spire_h * 0.78),
				Vector2(-hw * 0.18, -spire_h * 0.78),
				Vector2(-hw * 0.08, -spire_h),
				Vector2(hw * 0.08, -spire_h),
				Vector2(hw * 0.18, -spire_h * 0.78),
				Vector2(hw * 0.46, -spire_h * 0.78),
				Vector2(hw * 0.54, -spire_h * 0.42),
				Vector2(hw * 0.82, -spire_h * 0.42),
				Vector2(hw, 160.0),
			])
			anchor.add_child(body)

			# Twin vertical antenna needles.
			var spire_line := Line2D.new()
			spire_line.width = 2.0
			spire_line.default_color = trim_col
			spire_line.points = PackedVector2Array([Vector2(0.0, -spire_h), Vector2(0.0, -spire_h - 68.0)])
			anchor.add_child(spire_line)

			# Every second monolith carries a giant mechanical dharma-halo ring.
			if idx % 2 == 0:
				var halo_radius := rng.randf_range(76.0, 128.0)
				var halo_center := Vector2(0.0, -spire_h * 0.62)
				_add_mechanical_halo(anchor, halo_center, halo_radius, trim_col, 1, 0.45)

			x += spacing
			idx += 1


func _populate_distant_megastructures(rng: RandomNumberGenerator) -> void:
	var root := _megastructure_roots.get(&"distant_bg") as Node2D
	if not is_instance_valid(root):
		return
	var spacing := maxf(profile.megastructure_spacing * 0.95, 220.0)
	var base_col := profile.distant_structure_color
	var rib_col := profile.distant_structure_color.lightened(0.16)

	for tier_y in _get_vertical_tiers():
		# Continuous distant viaduct beam tying pylons together.
		var viaduct := Line2D.new()
		viaduct.width = 12.0
		viaduct.default_color = base_col.darkened(0.12)
		viaduct.light_mask = 2
		viaduct.points = PackedVector2Array([
			Vector2(profile.span_x_min - 200.0, tier_y - 115.0),
			Vector2(profile.span_x_max + 200.0, tier_y - 115.0),
		])
		root.add_child(viaduct)

		var x := profile.span_x_min
		var idx := 0
		while x <= profile.span_x_max:
			var pylon := Node2D.new()
			pylon.position = Vector2(x, tier_y)
			root.add_child(pylon)

			var w := rng.randf_range(44.0, 74.0)
			var top_y := -260.0
			var bot_y := 320.0
			var hw := w * 0.5

			# Buttress pylon with gothic-industrial taper.
			var poly := Polygon2D.new()
			poly.color = base_col
			poly.light_mask = 2
			poly.polygon = PackedVector2Array([
				Vector2(-hw * 1.35, bot_y),
				Vector2(-hw, top_y + 40.0),
				Vector2(-hw * 0.65, top_y),
				Vector2(hw * 0.65, top_y),
				Vector2(hw, top_y + 40.0),
				Vector2(hw * 1.35, bot_y),
			])
			pylon.add_child(poly)

			# Vertical structural spine.
			var spine := Line2D.new()
			spine.width = 2.0
			spine.default_color = rib_col
			spine.light_mask = 2
			spine.points = PackedVector2Array([Vector2(0.0, top_y), Vector2(0.0, bot_y)])
			pylon.add_child(spine)

			# Suspended reliquary censer between pylons.
			if idx % 2 == 1:
				var censer_x := spacing * 0.5
				var censer_y := rng.randf_range(-40.0, 28.0)
				_add_suspended_censer(pylon, Vector2(censer_x, censer_y), -115.0, base_col.lightened(0.08), 2)
			else:
				_add_mechanical_halo(pylon, Vector2(0.0, -72.0), rng.randf_range(42.0, 64.0), rib_col, 2, -0.7)

			x += spacing
			idx += 1


func _populate_mid_megastructures(rng: RandomNumberGenerator) -> void:
	var root := _megastructure_roots.get(&"mid_bg") as Node2D
	if not is_instance_valid(root):
		return
	var spacing := maxf(profile.megastructure_spacing, 240.0)
	var base_col := profile.mid_structure_color
	var dark_col := base_col.darkened(0.20)

	for tier_y in _get_vertical_tiers():
		var x := profile.span_x_min
		var idx := 0
		while x <= profile.span_x_max:
			var bay := Node2D.new()
			bay.position = Vector2(x, tier_y)
			root.add_child(bay)

			# Nave pillar with stepped mechanical capital.
			var pillar := Polygon2D.new()
			pillar.color = base_col
			pillar.light_mask = 2
			pillar.polygon = PackedVector2Array([
				Vector2(-24.0, 290.0),
				Vector2(-18.0, -140.0),
				Vector2(-32.0, -158.0),
				Vector2(-32.0, -182.0),
				Vector2(32.0, -182.0),
				Vector2(32.0, -158.0),
				Vector2(18.0, -140.0),
				Vector2(24.0, 290.0),
			])
			bay.add_child(pillar)

			# Pointed mechanical-gothic arch ribs linking to the next pillar.
			var arch := Line2D.new()
			arch.width = 4.0
			arch.default_color = dark_col
			arch.light_mask = 2
			var arch_pts := PackedVector2Array()
			var segs := 10
			for s in range(segs + 1):
				var t := float(s) / float(segs)
				var px := lerpf(0.0, spacing, t)
				var lift := sin(t * PI) * 86.0
				arch_pts.append(Vector2(px, -152.0 - lift))
			arch.points = arch_pts
			bay.add_child(arch)

			# Catenary heavy cable / prayer chain hanging between pillars.
			var chain := Line2D.new()
			chain.width = 1.5
			chain.default_color = dark_col.lightened(0.08)
			chain.light_mask = 2
			var chain_pts := PackedVector2Array()
			var sag := rng.randf_range(34.0, 68.0)
			for s in range(11):
				var t := float(s) / 10.0
				var px := lerpf(16.0, spacing - 16.0, t)
				var py := -136.0 + sin(t * PI) * sag
				chain_pts.append(Vector2(px, py))
			chain.points = chain_pts
			bay.add_child(chain)

			# Warm brass trim band + recessed sacred furnace slit.
			var brass_trim := Line2D.new()
			brass_trim.width = 2.0
			brass_trim.default_color = profile.warm_brass_accent
			brass_trim.light_mask = 2
			brass_trim.points = PackedVector2Array([Vector2(-26.0, -158.0), Vector2(26.0, -158.0)])
			bay.add_child(brass_trim)
			_warm_accent_nodes.append(brass_trim)

			# Emissive shrine slit on alternating pillars.
			if idx % 2 == 0:
				_add_emissive_slit(bay, Vector2(0.0, -34.0), Vector2(6.0, 52.0), 1.0)
			else:
				_add_emissive_slit(bay, Vector2(0.0, -76.0), Vector2(10.0, 14.0), 0.85)

			x += spacing
			idx += 1


func _populate_near_megastructures(rng: RandomNumberGenerator) -> void:
	var root := _megastructure_roots.get(&"near_bg") as Node2D
	if not is_instance_valid(root):
		return
	var spacing := maxf(profile.megastructure_spacing * 1.1, 280.0)
	var base_col := profile.near_structure_color

	for tier_y in _get_vertical_tiers():
		var x := profile.span_x_min + 140.0
		var idx := 0
		while x <= profile.span_x_max:
			var rib := Node2D.new()
			rib.position = Vector2(x, tier_y)
			root.add_child(rib)

			# Vertical structural gantry rib with cool rim edge.
			var strut := Polygon2D.new()
			strut.color = base_col
			strut.light_mask = 2
			strut.polygon = PackedVector2Array([
				Vector2(-11.0, 260.0),
				Vector2(-9.0, -210.0),
				Vector2(9.0, -210.0),
				Vector2(11.0, 260.0),
			])
			rib.add_child(strut)

			var cool_rim := Line2D.new()
			cool_rim.width = 1.5
			cool_rim.default_color = profile.cool_rim_accent * Color(1.0, 1.0, 1.0, 0.55)
			cool_rim.light_mask = 2
			cool_rim.points = PackedVector2Array([Vector2(-9.0, -206.0), Vector2(-11.0, 256.0)])
			rib.add_child(cool_rim)
			_cool_accent_nodes.append(cool_rim)

			# Recessed shrine alcove every 2nd rib.
			if idx % 2 == 0:
				var alcove := Polygon2D.new()
				alcove.color = base_col.darkened(0.28)
				alcove.light_mask = 2
				alcove.polygon = PackedVector2Array([
					Vector2(-18.0, 62.0),
					Vector2(-18.0, -14.0),
					Vector2(0.0, -32.0),
					Vector2(18.0, -14.0),
					Vector2(18.0, 62.0),
				])
				rib.add_child(alcove)

				var vermilion := Line2D.new()
				vermilion.width = 1.5
				vermilion.default_color = profile.warm_vermilion_accent
				vermilion.light_mask = 2
				vermilion.points = PackedVector2Array([
					Vector2(-15.0, 56.0),
					Vector2(-15.0, -12.0),
					Vector2(0.0, -27.0),
					Vector2(15.0, -12.0),
					Vector2(15.0, 56.0),
				])
				rib.add_child(vermilion)
				_warm_accent_nodes.append(vermilion)

				_add_emissive_slit(rib, Vector2(0.0, 14.0), Vector2(5.0, 22.0), 0.9)

			x += spacing + rng.randf_range(-24.0, 24.0)
			idx += 1


func _populate_foreground_megastructures(rng: RandomNumberGenerator) -> void:
	var near_fg := _megastructure_roots.get(&"near_fg") as Node2D
	var front_occ := _megastructure_roots.get(&"front_occluders") as Node2D
	var fg_col := profile.foreground_structure_color
	var spacing := maxf(profile.foreground_spacing, 320.0)

	if is_instance_valid(near_fg):
		var x := profile.span_x_min + 260.0
		var idx := 0
		while x <= profile.span_x_max:
			var cluster := Node2D.new()
			cluster.name = "TerrainLabNearFgPillar_%d" % idx
			cluster.position = Vector2(x, profile.horizon_y + 40.0)
			near_fg.add_child(cluster)

			# Lower foreground altar-bollard / pipe silhouette.
			var pillar := Polygon2D.new()
			pillar.color = fg_col.lightened(0.05)
			pillar.light_mask = 16
			var half_w := rng.randf_range(16.0, 26.0)
			pillar.polygon = PackedVector2Array([
				Vector2(-half_w * 1.25, 220.0),
				Vector2(-half_w, -190.0),
				Vector2(half_w, -190.0),
				Vector2(half_w * 1.25, 220.0),
			])
			cluster.add_child(pillar)

			var rim := Line2D.new()
			rim.width = 1.5
			rim.default_color = profile.warm_brass_accent * Color(1.0, 1.0, 1.0, 0.35)
			rim.light_mask = 16
			rim.points = PackedVector2Array([Vector2(half_w, -186.0), Vector2(half_w * 1.22, 216.0)])
			cluster.add_child(rim)
			_warm_accent_nodes.append(rim)

			_register_foreground_occluder(cluster, 1.0)
			x += spacing
			idx += 1

	if is_instance_valid(front_occ):
		var x := profile.span_x_min + 520.0
		var idx := 0
		while x <= profile.span_x_max:
			var hanger := Node2D.new()
			hanger.name = "TerrainLabFrontOccluder_%d" % idx
			hanger.position = Vector2(x, profile.horizon_y - 20.0)
			front_occ.add_child(hanger)

			# Heavy dark framing foreground column + hanging bell silhouette.
			var col := Polygon2D.new()
			col.color = fg_col
			col.light_mask = 16
			col.polygon = PackedVector2Array([
				Vector2(-24.0, 260.0),
				Vector2(-18.0, -220.0),
				Vector2(18.0, -220.0),
				Vector2(24.0, 260.0),
			])
			hanger.add_child(col)

			_register_foreground_occluder(hanger, 1.15)
			x += spacing * 1.45
			idx += 1


func _add_mechanical_halo(parent: Node2D, center: Vector2, radius: float, color: Color, light_mask_val: int, speed_scale: float) -> void:
	var halo_root := Node2D.new()
	halo_root.position = center
	parent.add_child(halo_root)

	# Outer stationary sacred ring.
	var outer := Line2D.new()
	outer.width = 2.5
	outer.default_color = color
	outer.light_mask = light_mask_val
	outer.closed = true
	var pts := PackedVector2Array()
	var steps := 24
	for i in steps:
		var a := TAU * float(i) / float(steps)
		pts.append(Vector2(cos(a), sin(a)) * radius)
	outer.points = pts
	halo_root.add_child(outer)

	# Inner rotating spoked cog-wheel.
	var gear := Node2D.new()
	halo_root.add_child(gear)
	var inner_r := radius * 0.72
	var inner := Line2D.new()
	inner.width = 2.0
	inner.default_color = color.lightened(0.08)
	inner.light_mask = light_mask_val
	inner.closed = true
	var inner_pts := PackedVector2Array()
	for i in 16:
		var a := TAU * float(i) / 16.0
		var r := inner_r * (1.08 if i % 2 == 0 else 0.94)
		inner_pts.append(Vector2(cos(a), sin(a)) * r)
	inner.points = inner_pts
	gear.add_child(inner)

	for spoke_i in 6:
		var a := TAU * float(spoke_i) / 6.0
		var spoke := Line2D.new()
		spoke.width = 1.5
		spoke.default_color = color
		spoke.light_mask = light_mask_val
		spoke.points = PackedVector2Array([Vector2.ZERO, Vector2(cos(a), sin(a)) * inner_r])
		gear.add_child(spoke)

	_rotating_gears.append({"node": gear, "speed": profile.gear_rotation_speed * speed_scale})

	# Emissive central eye node on the dharma-wheel.
	var core := Polygon2D.new()
	core.light_mask = 32
	core.material = _emissive_material
	core.color = profile.emissive_core_color * Color(1.0, 1.0, 1.0, 0.72)
	var cr := maxf(radius * 0.09, 4.0)
	core.polygon = PackedVector2Array([
		Vector2(0.0, -cr * 1.4),
		Vector2(cr, 0.0),
		Vector2(0.0, cr * 1.4),
		Vector2(-cr, 0.0),
	])
	halo_root.add_child(core)
	_emissive_nodes.append(core)


func _add_suspended_censer(parent: Node2D, pos: Vector2, anchor_y: float, color: Color, light_mask_val: int) -> void:
	var censer := Node2D.new()
	censer.position = pos
	parent.add_child(censer)

	var cable := Line2D.new()
	cable.width = 1.5
	cable.default_color = color.darkened(0.2)
	cable.light_mask = light_mask_val
	cable.points = PackedVector2Array([Vector2(0.0, anchor_y - pos.y), Vector2(0.0, -24.0)])
	censer.add_child(cable)

	var body := Polygon2D.new()
	body.color = color
	body.light_mask = light_mask_val
	body.polygon = PackedVector2Array([
		Vector2(-10.0, -24.0),
		Vector2(10.0, -24.0),
		Vector2(18.0, -4.0),
		Vector2(12.0, 22.0),
		Vector2(0.0, 34.0),
		Vector2(-12.0, 22.0),
		Vector2(-18.0, -4.0),
	])
	censer.add_child(body)

	_add_emissive_slit(censer, Vector2(0.0, 2.0), Vector2(12.0, 6.0), 0.85)


func _add_emissive_slit(parent: Node2D, pos: Vector2, size: Vector2, alpha_scale: float) -> void:
	var hw := size.x * 0.5
	var hh := size.y * 0.5

	var halo := Polygon2D.new()
	halo.position = pos
	halo.light_mask = 32
	halo.material = _emissive_material
	halo.color = profile.emissive_halo_color * Color(1.0, 1.0, 1.0, alpha_scale)
	halo.polygon = PackedVector2Array([
		Vector2(-hw * 2.4, -hh * 1.6),
		Vector2(hw * 2.4, -hh * 1.6),
		Vector2(hw * 2.4, hh * 1.6),
		Vector2(-hw * 2.4, hh * 1.6),
	])
	parent.add_child(halo)
	_emissive_nodes.append(halo)

	var core := Polygon2D.new()
	core.position = pos
	core.light_mask = 32
	core.material = _emissive_material
	core.color = profile.emissive_core_color * Color(1.0, 1.0, 1.0, alpha_scale)
	core.polygon = PackedVector2Array([
		Vector2(-hw, -hh),
		Vector2(hw, -hh),
		Vector2(hw, hh),
		Vector2(-hw, hh),
	])
	parent.add_child(core)
	_emissive_nodes.append(core)


func _build_cool_warm_lighting() -> void:
	# 1. Cool global ambient CanvasModulate (reuse existing if present, restoring on disable/teardown).
	if profile.apply_canvas_modulate:
		var existing_mod := _level.get_node_or_null("World/Lighting/GlobalLighting/CanvasModulate") as CanvasModulate
		if is_instance_valid(existing_mod):
			_canvas_modulate = existing_mod
			_canvas_modulate_owned = false
			_original_canvas_modulate_color = existing_mod.color
		else:
			var lighting_root := _resolve_domain_node(&"lighting", "World/Lighting", "Lighting")
			_canvas_modulate = CanvasModulate.new()
			_canvas_modulate.name = "TerrainLabCanvasModulate"
			_canvas_modulate.color = profile.cool_ambient_modulate
			lighting_root.add_child(_canvas_modulate)
			_track_created(_canvas_modulate)
			_canvas_modulate_owned = true
			_original_canvas_modulate_color = Color.WHITE

	# 2. Scoped warm PointLight2D pools (strictly NOT DirectionalLight2D per LevelRoot rule #1).
	var bg_lights := _level.get_node_or_null("World/Lighting/BackgroundLights") as Node2D
	if not is_instance_valid(bg_lights):
		bg_lights = _resolve_domain_node(&"lighting", "World/Lighting", "Lighting")

	var light_container := Node2D.new()
	light_container.name = "TerrainLabWarmLights"
	bg_lights.add_child(light_container)
	_track_created(light_container)

	var spacing := maxf(profile.beam_spacing, 320.0)
	var x := profile.span_x_min + spacing * 0.5
	var idx := 0
	while x <= profile.span_x_max:
		var light := PointLight2D.new()
		light.name = "TerrainLabWarmPool_%d" % idx
		light.position = Vector2(x, profile.horizon_y - 24.0)
		light.color = profile.warm_light_color
		light.energy = profile.warm_light_energy
		light.texture = _radial_light_texture
		light.texture_scale = 3.2
		light.shadow_enabled = false
		# Isolate decorative background lamps; terrain and actors share separate gameplay lights.
		light.range_item_cull_mask = 2
		light_container.add_child(light)
		_warm_lights.append(light)
		x += spacing
		idx += 1


func _build_emissive_beams() -> void:
	var beam_layers := [
		{"key": &"distant_bg", "scale_x": 0.85, "alpha": 0.55, "width": 140.0, "height": 460.0},
		{"key": &"mid_bg", "scale_x": 1.0, "alpha": 0.78, "width": 170.0, "height": 500.0},
		{"key": &"near_bg", "scale_x": 1.15, "alpha": 0.48, "width": 150.0, "height": 480.0},
	]

	var spacing := maxf(profile.beam_spacing, 280.0)
	var tilt_rad := deg_to_rad(profile.beam_tilt_degrees)

	for layer_idx in beam_layers.size():
		var cfg: Dictionary = beam_layers[layer_idx]
		var layer := _layers.get(cfg["key"]) as Parallax2D
		if not is_instance_valid(layer):
			continue
		var beam_root := Node2D.new()
		beam_root.name = "TerrainLabLightBeams_%s" % String(cfg["key"])
		beam_root.z_index = 4
		layer.add_child(beam_root)
		_track_created(beam_root)

		var x := profile.span_x_min + float(layer_idx) * (spacing * 0.37) + 180.0
		var idx := 0
		while x <= profile.span_x_max:
			var mat := ShaderMaterial.new()
			mat.shader = BEAM_SHADER
			mat.set_shader_parameter("beam_color", profile.beam_color)
			mat.set_shader_parameter("core_color", profile.beam_core_color)
			mat.set_shader_parameter("intensity", profile.beam_intensity * float(cfg["alpha"]))
			mat.set_shader_parameter("phase", float(idx) * 1.9 + float(layer_idx) * 3.1)

			var beam := Sprite2D.new()
			beam.name = "SacredBeam_%d" % idx
			beam.texture = _white_texture
			beam.material = mat
			beam.light_mask = 32
			beam.position = Vector2(x, profile.ceiling_y + float(cfg["height"]) * 0.42)
			beam.rotation = tilt_rad
			beam.scale = Vector2(float(cfg["width"]) * 0.5, float(cfg["height"]) * 0.5)
			beam_root.add_child(beam)
			_beam_nodes.append(beam)

			x += spacing * float(cfg["scale_x"])
			idx += 1


func _build_aerial_perspective() -> void:
	var span_w := maxf(profile.span_x_max - profile.span_x_min + 1200.0, 2000.0)
	var center_x := (profile.span_x_min + profile.span_x_max) * 0.5
	var veil_h := maxf(profile.abyss_y - profile.ceiling_y + 240.0, 560.0)
	var center_y := (profile.ceiling_y + profile.abyss_y) * 0.5

	var veil_configs := [
		{
			"key": &"far_bg",
			"top": profile.aerial_far_tint * Color(0.85, 0.90, 1.0, 0.38),
			"horizon": profile.aerial_far_tint,
			"abyss": profile.aerial_abyss_tint,
			"strata": 4.5,
			"phase": 0.4,
		},
		{
			"key": &"distant_bg",
			"top": profile.aerial_mid_tint * Color(0.85, 0.90, 1.0, 0.25),
			"horizon": profile.aerial_mid_tint,
			"abyss": profile.aerial_abyss_tint * Color(1.0, 1.0, 1.0, 0.78),
			"strata": 6.0,
			"phase": 2.1,
		},
		{
			"key": &"mid_bg",
			"top": profile.aerial_near_tint * Color(0.85, 0.90, 1.0, 0.18),
			"horizon": profile.aerial_near_tint,
			"abyss": profile.aerial_abyss_tint * Color(1.0, 1.0, 1.0, 0.62),
			"strata": 7.5,
			"phase": 4.3,
		},
		{
			"key": &"near_bg",
			"top": Color(profile.aerial_near_tint.r, profile.aerial_near_tint.g, profile.aerial_near_tint.b, 0.04),
			"horizon": Color(profile.aerial_near_tint.r, profile.aerial_near_tint.g, profile.aerial_near_tint.b, 0.12),
			"abyss": profile.aerial_abyss_tint * Color(1.0, 1.0, 1.0, 0.48),
			"strata": 9.0,
			"phase": 6.7,
		},
	]

	for cfg in veil_configs:
		var layer := _layers.get(cfg["key"]) as Parallax2D
		if not is_instance_valid(layer):
			continue
		var mat := ShaderMaterial.new()
		mat.shader = HAZE_SHADER
		mat.set_shader_parameter("top_color", cfg["top"])
		mat.set_shader_parameter("horizon_color", cfg["horizon"])
		mat.set_shader_parameter("abyss_color", cfg["abyss"])
		mat.set_shader_parameter("density", profile.aerial_haze_density)
		mat.set_shader_parameter("drift_speed", profile.aerial_drift_speed)
		mat.set_shader_parameter("strata_scale", float(cfg["strata"]))
		mat.set_shader_parameter("phase", float(cfg["phase"]))

		var veil := Sprite2D.new()
		veil.name = "TerrainLabAerialVeil_%s" % String(cfg["key"])
		veil.texture = _white_texture
		veil.material = mat
		veil.z_index = 6
		veil.position = Vector2(center_x, center_y)
		# White texture is 2x2 px, so scale = size * 0.5.
		veil.scale = Vector2(span_w * 0.5, veil_h * 0.5)
		layer.add_child(veil)
		_track_created(veil)
		_haze_nodes.append(veil)


func _collect_foreground_occluders() -> void:
	if not profile.fade_existing_foreground_children:
		return
	for layer_key in [&"near_fg", &"front_occluders"]:
		var layer := _layers.get(layer_key) as Parallax2D
		if not is_instance_valid(layer):
			continue
		for child in layer.get_children():
			if not (child is Node2D):
				continue
			if child == _megastructure_roots.get(layer_key):
				continue
			var lower_name := child.name.to_lower()
			if lower_name.contains("fog") or lower_name.contains("mist"):
				continue
			_register_foreground_occluder(child as Node2D, 1.0)


func _register_foreground_occluder(node: Node2D, radius_scale: float) -> void:
	for entry in _foreground_occluders:
		if entry.get("node") == node:
			return
	_foreground_occluders.append({
		"node": node,
		"base_alpha": node.modulate.a,
		"radius_scale": radius_scale,
	})


func _build_vignette() -> void:
	var screen_fx := _level.get("screen_fx") as CanvasLayer
	if not is_instance_valid(screen_fx):
		screen_fx = _level.get_node_or_null("ScreenFX") as CanvasLayer
	if not is_instance_valid(screen_fx):
		screen_fx = CanvasLayer.new()
		screen_fx.name = "TerrainLabScreenFX"
		# Strictly below UI (layer 20) so UI is never darkened or affected.
		screen_fx.layer = 10
		_level.add_child(screen_fx)
		_track_created(screen_fx)

	var mat := ShaderMaterial.new()
	mat.shader = VIGNETTE_SHADER
	mat.set_shader_parameter("vignette_color", profile.vignette_color)
	mat.set_shader_parameter("intensity", profile.vignette_intensity)
	mat.set_shader_parameter("inner_radius", profile.vignette_inner_radius)
	mat.set_shader_parameter("outer_radius", profile.vignette_outer_radius)
	mat.set_shader_parameter("aspect_bias", profile.vignette_aspect_bias)

	_vignette_rect = ColorRect.new()
	_vignette_rect.name = "TerrainLabVignette"
	_vignette_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette_rect.color = Color.WHITE
	_vignette_rect.material = mat
	screen_fx.add_child(_vignette_rect)
	_track_created(_vignette_rect)


func _sync_all_effects() -> void:
	for id in ALL_EFFECT_IDS:
		if id == EFFECT_VERTICAL_SHAFT:
			_apply_parallax_scales()
		else:
			_apply_effect_state(id)


func _apply_effect_state(id: StringName) -> void:
	var enabled := is_effect_enabled(id)
	match id:
		EFFECT_MEGASTRUCTURES:
			for root in _megastructure_roots.values():
				if is_instance_valid(root):
					(root as CanvasItem).visible = enabled

		EFFECT_COOL_WARM:
			if is_instance_valid(_canvas_modulate):
				_canvas_modulate.color = profile.cool_ambient_modulate if enabled else _original_canvas_modulate_color
			for accent in _warm_accent_nodes:
				if is_instance_valid(accent):
					accent.visible = enabled
			for accent in _cool_accent_nodes:
				if is_instance_valid(accent):
					accent.visible = enabled
			for light in _warm_lights:
				if is_instance_valid(light):
					light.visible = enabled

		EFFECT_EMISSIVE_BEAMS:
			for node in _emissive_nodes:
				if is_instance_valid(node):
					node.visible = enabled
			for beam in _beam_nodes:
				if is_instance_valid(beam):
					beam.visible = enabled

		EFFECT_AERIAL_PERSPECTIVE:
			for veil in _haze_nodes:
				if is_instance_valid(veil):
					veil.visible = enabled
			_apply_aerial_depth_modulate(enabled)

		EFFECT_FOREGROUND_FADE:
			if not enabled:
				for entry in _foreground_occluders:
					var node := entry.get("node") as Node2D
					if is_instance_valid(node):
						var c := node.modulate
						c.a = float(entry.get("base_alpha", 1.0))
						node.modulate = c

		EFFECT_VIGNETTE:
			if is_instance_valid(_vignette_rect):
				_vignette_rect.visible = enabled


func _apply_aerial_depth_modulate(enabled: bool) -> void:
	var depth_tints := {
		&"far_bg": profile.aerial_far_modulate,
		&"distant_bg": profile.aerial_distant_modulate,
		&"mid_bg": profile.aerial_mid_modulate,
		&"near_bg": profile.aerial_near_modulate,
	}
	for layer_key: StringName in depth_tints.keys():
		var root := _megastructure_roots.get(layer_key) as Node2D
		if is_instance_valid(root):
			root.modulate = depth_tints[layer_key] if enabled else Color.WHITE


func _update_foreground_fade(delta: float) -> void:
	if _foreground_occluders.is_empty():
		return
	var fade_enabled := is_effect_enabled(EFFECT_FOREGROUND_FADE)
	var actor_canvas_pos := _get_actor_canvas_position()
	var blend := 1.0 - exp(-profile.foreground_fade_speed * delta)

	for entry in _foreground_occluders:
		var node := entry.get("node") as Node2D
		if not is_instance_valid(node):
			continue
		var base_alpha := float(entry.get("base_alpha", 1.0))
		var target_alpha := base_alpha

		if fade_enabled:
			var r_scale := float(entry.get("radius_scale", 1.0))
			var inner_r := profile.foreground_fade_inner_radius * r_scale
			var outer_r := maxf(profile.foreground_fade_outer_radius * r_scale, inner_r + 1.0)
			var node_canvas_pos := node.get_global_transform_with_canvas().origin
			# Weight horizontal distance slightly more than vertical for tall foreground pillars.
			var diff := node_canvas_pos - actor_canvas_pos
			var dist := Vector2(diff.x, diff.y * 0.45).length()
			var t := clampf((dist - inner_r) / (outer_r - inner_r), 0.0, 1.0)
			var smooth_t := t * t * (3.0 - 2.0 * t)
			target_alpha = base_alpha * lerpf(profile.foreground_fade_min_alpha, 1.0, smooth_t)

		var c := node.modulate
		c.a = lerpf(c.a, target_alpha, blend)
		node.modulate = c


func _get_actor_canvas_position() -> Vector2:
	if is_instance_valid(_actor) and _actor.is_inside_tree():
		return _actor.get_global_transform_with_canvas().origin
	var vp := get_viewport()
	if vp != null:
		return vp.get_visible_rect().size * 0.5
	return Vector2.ZERO


func _track_created(node: Node) -> void:
	_created_nodes.append(node)
