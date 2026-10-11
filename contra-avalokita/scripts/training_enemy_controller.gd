class_name TrainingEnemyController
extends Node

const WORLD_PHYSICS_LAYER := 1
const CHARACTER_PHYSICS_LAYER := 2
const HURTBOX_PHYSICS_LAYER := 4
const SpatialQuery = preload("res://scripts/ai/npc_spatial_query.gd")

@export var detection_range := 230.0
@export var vertical_detection_range := 180.0
@export var detection_hysteresis := 24.0
@export var target_memory_duration := 0.4
@export var walk_floor_tolerance := 12.0
## Conservative envelope of the current sword/punch torso attack, relative to feet.
@export var attack_height_band := Vector2(-60.0, -12.0)
@export var attack_range := 34.0
@export var retreat_range := 18.0
@export var attack_cooldown := 0.85
@export var separation_radius := 40.0
@export var separation_force := 6.0
@export var target_path: NodePath
var actor: MudCharacter
var target: MudCharacter
var cooldown := 0.25
var target_tracked := false
var target_memory_remaining := 0.0
var spatial_result: Dictionary = {}
var _tracked_target_id := 0

func update_awareness(detected: bool, visible: bool, delta: float) -> void:
	if detected and visible:
		target_tracked = true
		target_memory_remaining = target_memory_duration
	else:
		target_memory_remaining = maxf(0.0, target_memory_remaining - delta)
		if target_memory_remaining <= 0.0:
			target_tracked = false

func _ready() -> void:
	if not is_instance_valid(actor):
		actor = get_parent() as MudCharacter
	if not is_instance_valid(target) and not target_path.is_empty():
		target = get_node_or_null(target_path) as MudCharacter
	if is_instance_valid(actor):
		actor.add_to_group(&"targetable")
		if not actor.has_node("TargetAnchor"):
			var anchor := Marker2D.new()
			anchor.name = "TargetAnchor"
			anchor.position = Vector2(0.0, -48.0)
			actor.call_deferred("add_child", anchor)
	_configure_enemy_collision()


func _configure_enemy_collision() -> void:
	if not is_instance_valid(actor):
		return
	# MudCharacter already owns authored body and hurt capsules. Enemy control
	# enables the character bit so the body blocks the player and other enemies.
	actor.collision_layer = CHARACTER_PHYSICS_LAYER
	actor.collision_mask = WORLD_PHYSICS_LAYER | CHARACTER_PHYSICS_LAYER
	var body_shape := actor.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if body_shape:
		body_shape.disabled = false
	var hurtbox := actor.get_node_or_null("Hurtbox") as Area2D
	if hurtbox:
		hurtbox.collision_layer = HURTBOX_PHYSICS_LAYER
		hurtbox.collision_mask = 0
		hurtbox.monitoring = false
		hurtbox.monitorable = true
		var hurt_shape := hurtbox.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if hurt_shape:
			hurt_shape.disabled = false

func _physics_process(delta: float) -> void:
	if not is_instance_valid(actor): return
	if not is_instance_valid(target) or actor.state == &"Dead" or target.state == &"Dead":
		target_tracked = false
		target_memory_remaining = 0.0
		spatial_result.clear()
		actor.set_intent(0.0)
		return
	if _tracked_target_id != target.get_instance_id():
		_tracked_target_id = target.get_instance_id()
		target_tracked = false
		target_memory_remaining = 0.0
	cooldown = maxf(0.0, cooldown-delta)
	var offset := target.global_position-actor.global_position
	var hysteresis := detection_hysteresis if target_tracked else 0.0
	spatial_result = SpatialQuery.inspect(actor, target, detection_range + hysteresis,
		vertical_detection_range + hysteresis, attack_range, attack_height_band, walk_floor_tolerance)
	update_awareness(spatial_result.target_detected, spatial_result.target_visible, delta)
	# Memory preserves awareness, never stale permission to move or attack.
	if not target_tracked or not spatial_result.target_reachable:
		actor.set_intent(0.0)
		return
	var direction := signf(offset.x)
	var neighbors: Array = []
	for other in get_tree().get_nodes_in_group(&"training_enemy"):
		if other is MudCharacter and other != actor and other.state != &"Dead" and other.get_parent() == actor.get_parent():
			neighbors.append(other)
	var separation := SpatialQuery.separation(actor, neighbors, separation_radius, walk_floor_tolerance)
	if absf(offset.x) > attack_range:
		_set_safe_move(clampf(direction + separation * separation_force, -1.0, 1.0))
	elif absf(offset.x) < retreat_range:
		_set_safe_move(clampf(-direction * 0.35 + separation * separation_force, -1.0, 1.0))
	elif spatial_result.target_attackable and cooldown <= 0.0 and not actor.is_attacking():
		actor.facing = direction
		actor.set_intent(0.0, false, true)
		cooldown = attack_cooldown
	else:
		_set_safe_move(clampf(separation * separation_force, -1.0, 1.0))

func _set_safe_move(intent: float) -> void:
	# Probe the body ahead of separation/retreat, not just toward the target.
	# This also prevents alternating pushes into a nearby wall.
	var shape := actor.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape and shape.shape and not is_zero_approx(intent):
		var query := PhysicsShapeQueryParameters2D.new()
		query.shape = shape.shape
		query.transform = shape.global_transform
		query.transform.origin.y -= 2.0
		query.motion = Vector2(signf(intent) * 6.0, 0.0)
		query.collision_mask = WORLD_PHYSICS_LAYER
		query.margin = 0.0
		var space := actor.get_world_2d().direct_space_state
		if not space.intersect_shape(query, 1).is_empty() or space.cast_motion(query)[0] < 1.0:
			intent = 0.0
		var bounds := SpatialQuery.body_bounds(actor)
		var foot := Vector2(bounds.get_center().x + signf(intent) * 6.0, bounds.end.y)
		var support := PhysicsRayQueryParameters2D.create(foot - Vector2(0, 4),
			foot + Vector2(0, walk_floor_tolerance + 4), WORLD_PHYSICS_LAYER)
		if space.intersect_ray(support).is_empty():
			intent = 0.0
	actor.set_intent(intent)
