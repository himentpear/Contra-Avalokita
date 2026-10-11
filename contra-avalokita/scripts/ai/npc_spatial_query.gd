class_name NpcSpatialQuery
extends RefCounted
## Read-only spatial facts for walking NPCs. Visibility is never a path proof.

static func body_bounds(node: Node2D, shape_path: NodePath = ^"CollisionShape2D") -> Rect2:
	var collision := node.get_node_or_null(shape_path) as CollisionShape2D
	if collision and collision.shape and not collision.disabled:
		return collision.global_transform * collision.shape.get_rect()
	# Unknown geometry is a point, not an invented character capsule.
	return Rect2(node.global_position, Vector2.ZERO)

static func vertical_gap(a: Rect2, b: Rect2) -> float:
	return maxf(0.0, maxf(a.position.y - b.end.y, b.position.y - a.end.y))

static func ray_clear(space: PhysicsDirectSpaceState2D, from: Vector2, to: Vector2,
		mask: int = 1) -> bool:
	var query := PhysicsRayQueryParameters2D.create(from, to, mask)
	query.hit_from_inside = true
	return space.intersect_ray(query).is_empty()

static func separation(actor: Node2D, neighbors: Array, radius: float,
		max_floor_difference: float = 12.0) -> float:
	if radius <= 0.0:
		return 0.0
	var result := 0.0
	var bounds := body_bounds(actor)
	for neighbor in neighbors:
		var other := neighbor as Node2D
		if not is_instance_valid(other) or other == actor:
			continue
		var other_bounds := body_bounds(other)
		if absf(bounds.end.y - other_bounds.end.y) > max_floor_difference or vertical_gap(bounds, other_bounds) > 0.0:
			continue
		var gap := actor.global_position.x - other.global_position.x
		if absf(gap) < radius:
			var away := signf(gap) if absf(gap) > 0.01 else (1.0 if actor.get_instance_id() > other.get_instance_id() else -1.0)
			result += away * (1.0 - absf(gap) / radius)
	return result

static func walking_path_clear(actor: Node2D, target: Node2D,
		space: PhysicsDirectSpaceState2D, floor_tolerance: float, mask: int) -> bool:
	var a := body_bounds(actor)
	var b := body_bounds(target)
	var collision := actor.get_node_or_null(^"CollisionShape2D") as CollisionShape2D
	if not collision or not collision.shape or collision.disabled or b.size == Vector2.ZERO or absf(a.end.y - b.end.y) > floor_tolerance:
		return false
	var motion := target.global_position - actor.global_position
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = collision.shape
	query.transform = collision.global_transform
	query.transform.origin.y -= 2.0
	query.collision_mask = mask
	query.margin = 0.0
	# cast_motion ignores initial overlaps; check them explicitly.
	if not space.intersect_shape(query, 1).is_empty():
		return false
	query.motion = motion
	if space.cast_motion(query)[0] < 1.0:
		return false
	# A clear corridor over a pit is not a walkable route. Sample at <= 12 px.
	var steps := maxi(1, ceili(absf(motion.x) / 12.0))
	for i in range(steps + 1):
		var fraction := float(i) / steps
		var foot := Vector2(lerpf(a.get_center().x, b.get_center().x, fraction), lerpf(a.end.y, b.end.y, fraction))
		var support := PhysicsRayQueryParameters2D.create(foot - Vector2(0, 4), foot + Vector2(0, floor_tolerance + 4), mask)
		if space.intersect_ray(support).is_empty():
			return false
	return true

static func inspect(actor: Node2D, target: Node2D, detection_range: float,
		vertical_range: float, attack_range: float, attack_band: Vector2,
		floor_tolerance: float = 12.0, world_mask: int = 1) -> Dictionary:
	var offset := target.global_position - actor.global_position
	var a := body_bounds(actor)
	var b := body_bounds(target)
	var hurt := body_bounds(target, ^"Hurtbox/CollisionShape2D")
	if hurt.size == Vector2.ZERO:
		hurt = b
	var space := actor.get_world_2d().direct_space_state
	var detected := absf(offset.x) <= detection_range and absf(offset.y) <= vertical_range
	var visible := ray_clear(space, a.get_center(), b.get_center(), world_mask)
	var reachable := false
	if detected and visible:
		reachable = walking_path_clear(actor, target, space, floor_tolerance, world_mask)
	var band_top := actor.global_position.y + attack_band.x
	var band_bottom := actor.global_position.y + attack_band.y
	var overlaps := minf(band_bottom, hurt.end.y) > maxf(band_top, hurt.position.y)
	var attack_clear := false
	if overlaps and absf(offset.x) <= attack_range:
		# Sweep the decision envelope across the overlapping attack height so a
		# low wall cannot slip below a single eye-level ray. Does not touch hitboxes.
		var envelope := RectangleShape2D.new()
		envelope.size = Vector2(maxf(1.0, absf(offset.x)), minf(band_bottom, hurt.end.y) - maxf(band_top, hurt.position.y))
		var query := PhysicsShapeQueryParameters2D.new()
		query.shape = envelope
		query.transform = Transform2D(0.0, Vector2((actor.global_position.x + target.global_position.x) * 0.5,
			(maxf(band_top, hurt.position.y) + minf(band_bottom, hurt.end.y)) * 0.5))
		query.collision_mask = world_mask
		query.margin = 0.0
		attack_clear = space.intersect_shape(query, 1).is_empty()
	return {"horizontal_distance": absf(offset.x), "vertical_gap": vertical_gap(a, b),
		"target_detected": detected, "target_visible": visible,
		"target_reachable": reachable, "target_attackable": detected and reachable and overlaps and attack_clear}
