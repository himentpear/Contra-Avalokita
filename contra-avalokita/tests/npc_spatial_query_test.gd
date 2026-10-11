extends SceneTree

const Spatial = preload("res://scripts/ai/npc_spatial_query.gd")
const Controller = preload("res://scripts/training_enemy_controller.gd")
var failures := 0
var fixture: Node2D

func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func _initialize() -> void:
	call_deferred("run")

func body(at: Vector2) -> CharacterBody2D:
	var node := CharacterBody2D.new()
	node.position = at
	node.collision_layer = 2
	var collision := CollisionShape2D.new()
	collision.name = "CollisionShape2D"
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16, 40)
	collision.shape = shape
	collision.position.y = -20
	node.add_child(collision)
	fixture.add_child(node)
	return node

func geometry(at: Vector2, size: Vector2) -> StaticBody2D:
	var node := StaticBody2D.new()
	node.position = at
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = size
	collision.shape = shape
	node.add_child(collision)
	fixture.add_child(node)
	return node

func inspect(a: Node2D, b: Node2D, range_x: float = 230.0) -> Dictionary:
	return Spatial.inspect(a, b, range_x, 180, 34, Vector2(-35, -10))

func run() -> void:
	fixture = Node2D.new()
	root.add_child(fixture)
	var floor_node := geometry(Vector2(100, 10), Vector2(400, 20))
	var a := body(Vector2.ZERO)
	var b := body(Vector2(26, 0))
	await physics_frame
	await physics_frame
	var result := inspect(a, b)
	check(result.target_detected and result.target_visible and result.target_reachable and result.target_attackable,
		"Same platform: detected, visible, reachable and attackable")
	check(Spatial.separation(a, [b], 40) < 0, "Same platform: effective horizontal separation")
	check(Spatial.separation(a, [], 40) == 0, "No neighbors: zero separation")
	b.position = Vector2(26, -100)
	await physics_frame
	result = inspect(a, b)
	check(result.target_detected and result.target_visible and not result.target_reachable and not result.target_attackable,
		"Upper level: perception and clear sight do not imply reachability or attack")
	check(Spatial.separation(a, [b], 40) == 0, "Upper level: no cross-floor separation")
	b.position = Vector2(26, -30)
	await physics_frame
	check(Spatial.separation(a, [b], 40) == 0, "Overlapping tall bodies on different floors do not separate")
	b.position = Vector2(26, 0)
	var wall := geometry(Vector2(13, -35), Vector2(6, 70))
	await physics_frame
	await physics_frame
	result = inspect(a, b)
	check(result.target_detected and not result.target_visible and not result.target_reachable and not result.target_attackable,
		"Wall: in sensory range but no sight, pursuit or attack")
	wall.queue_free()
	await physics_frame
	var low_wall := geometry(Vector2(13, -5), Vector2(6, 10))
	await physics_frame
	await physics_frame
	result = inspect(a, b)
	check(result.target_visible and not result.target_reachable and not result.target_attackable,
		"Low obstacle: clear eye-level ray is not body clearance")
	low_wall.queue_free()
	floor_node.queue_free()
	geometry(Vector2(-30, 10), Vector2(80, 20))
	geometry(Vector2(100, 10), Vector2(80, 20))
	b.position = Vector2(80, 0)
	await physics_frame
	await physics_frame
	result = inspect(a, b)
	check(result.target_visible and not result.target_reachable, "Pit: clear corridor without continuous support is unreachable")
	b.position = Vector2(26, -181)
	check(not inspect(a, b).target_detected, "Configurable vertical perception cutoff")
	check(is_equal_approx(Spatial.vertical_gap(Spatial.body_bounds(a), Spatial.body_bounds(b)), 141), "Vertical gap uses actual collision extents")

	var controller := Controller.new()
	controller.update_awareness(true, true, 0.016)
	var boundary_stable := true
	for tick in 60:
		b.position = Vector2(230 + (1 if tick % 2 == 0 else -1), 0)
		var sensed := inspect(a, b, 230 + (controller.detection_hysteresis if controller.target_tracked else 0))
		controller.update_awareness(sensed.target_detected, sensed.target_visible, 0.016)
		boundary_stable = boundary_stable and controller.target_tracked
	check(boundary_stable, "Detection boundary stays tracked for 60 alternating ticks")
	controller.update_awareness(false, false, 0.2)
	check(controller.target_tracked, "Brief loss retains target memory")
	controller.update_awareness(false, false, 0.21)
	check(not controller.target_tracked, "Prolonged loss expires target memory")
	controller.update_awareness(true, false, 0.016)
	check(not controller.target_tracked, "Hidden target cannot be newly acquired")
	controller.free()
	fixture.queue_free()
	await process_frame
	print("NPC SPATIAL QUERY RESULT: ", failures, " failures")
	quit(1 if failures else 0)
