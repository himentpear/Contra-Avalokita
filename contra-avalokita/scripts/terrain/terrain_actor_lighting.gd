extends "res://scripts/presentation/lighting/character_lighting_controller.gd"

var terrain: Node

func _evaluate_lighting(delta: float) -> void:
	var direction := Vector2.ZERO
	var weight := 0.0
	var color_sum := Color(0,0,0,0)
	var strongest := 0.0
	var fallback := Vector2.UP
	_last_active_light_count = 0
	for light in LightingRegistryScript.get_candidate_lights(get_tree(), context.world_position):
		if (light.range_item_cull_mask & 12) == 0:
			continue
		var offset := light.global_position - context.world_position
		var dist := offset.length()
		var radius := (light.texture.get_width() * 0.5 if light.texture else 64.0) * light.texture_scale
		if dist >= radius or radius <= 0:
			continue
		if is_instance_valid(terrain) and not terrain.light_visible(context.world_position,light.global_position):
			continue
		var strength := light.energy * pow(1.0 - dist/radius,2.0)
		if strength <= 0.0001:
			continue
		var unit := offset.normalized() if dist > 0.001 else Vector2.UP
		if strength > strongest:
			strongest = strength
			fallback = unit
		direction += unit * strength
		weight += strength
		color_sum += light.color * strength
		_last_active_light_count += 1
	var target_dir := direction.normalized() if direction.length_squared() > 0.00001 else fallback
	var target_color := Color.WHITE.lerp(color_sum / weight,clampf(weight/0.15,0.0,1.0)) if weight > 0.0001 else Color.WHITE
	var alpha := 1.0-exp(-profile.light_response_speed*delta)
	current_direction = current_direction.lerp(target_dir,alpha)
	current_direction = current_direction.normalized() if current_direction.length_squared() > 0.00001 else fallback
	current_color = current_color.lerp(target_color,alpha)
	current_energy = lerpf(current_energy,clampf(weight,0.0,2.5),alpha)
	context.key_direction = current_direction
	context.key_color = current_color
	context.key_energy = current_energy
