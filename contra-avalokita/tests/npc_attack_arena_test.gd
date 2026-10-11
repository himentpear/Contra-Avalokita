extends SceneTree

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var arena := preload("res://scenes/test_arena.tscn").instantiate()
	root.add_child(arena)
	await physics_frame
	var npc: MudCharacter = arena.npc_attack_test
	var player: MudCharacter = arena.player
	check(is_instance_valid(npc) and npc.get_parent().name == "Enemies", "Combat test NPC is present in the authored arena")
	var expected_fixture_spawn: Vector2 = arena._find_grounded_npc_spawn(npc.global_position.x)
	check(is_equal_approx(npc.global_position.y, expected_fixture_spawn.y), "Fixed NPC fixture is aligned to its authored terrain")
	var controller := npc.get_node_or_null("EnemyController") as TrainingEnemyController
	check(controller != null and controller.actor == npc and controller.target == player, "NPC AI targets the player")
	check(npc.is_armed() and npc.get_node_or_null("Hurtbox") is Area2D, "NPC uses the normal weapon and hurtbox")
	var body_shape := npc.get_node_or_null("CollisionShape2D") as CollisionShape2D
	var hurt_shape := npc.get_node_or_null("Hurtbox/CollisionShape2D") as CollisionShape2D
	check(body_shape != null and body_shape.shape is CapsuleShape2D and not body_shape.disabled,
		"NPC has an enabled physical body capsule")
	check(hurt_shape != null and hurt_shape.shape is CapsuleShape2D and not hurt_shape.disabled,
		"NPC has an enabled damage hurtbox capsule")
	check((npc.collision_mask & 2) != 0,
		"NPC body collision includes the character layer")

	player.player_controlled = false
	player.position = npc.position + Vector2(70.0, 0.0)
	player.velocity = Vector2.ZERO
	player.set_intent(0.0)
	var starting_health := player.health
	var attack_count := [0]
	var draw_count := [0]
	npc.combat_component.attack_started.connect(func(_clip: StringName) -> void: attack_count[0] += 1)
	npc.weapons.carry_mode_changed.connect(func(_previous: int, mode: int) -> void:
		if mode == EquipmentController.CarryMode.HAND:
			draw_count[0] += 1
	)
	for tick in 240:
		await physics_frame
		if player.health < starting_health:
			break
	check(attack_count[0] > 0, "NPC initiates its authored sword attack")
	check(draw_count[0] > 0, "NPC draws its back-carried sword before attacking")
	check(player.health < starting_health, "NPC attack reaches the player's real damage pipeline")
	var enemy_count: int = arena.real_enemies.size()
	Input.action_press(&"spawn_enemy")
	await process_frame
	await process_frame
	Input.action_release(&"spawn_enemy")
	check(arena.real_enemies.size() == enemy_count + 1, "F3 spawns an additional attacking NPC")
	var spawned_npc: MudCharacter = arena.real_enemies.back()
	var expected_spawn: Vector2 = arena._find_grounded_npc_spawn(spawned_npc.global_position.x)
	check(is_equal_approx(spawned_npc.global_position.y, expected_spawn.y), "Spawned NPC uses the terrain height at its spawn point")
	spawned_npc.global_position.y = arena.TEST_KILL_Y + 1.0
	await process_frame
	check(spawned_npc.state == &"Dead", "NPC falling below the void threshold dies")

	var lethal := HitEvent.new()
	lethal.damage = npc.max_health + 1.0
	lethal.direction = Vector2.RIGHT
	npc.receive_hit(lethal)
	check(npc.state == &"Dead", "Combat test NPC can be defeated")
	Input.action_press(&"reset")
	await process_frame
	await process_frame
	Input.action_release(&"reset")
	check(npc.state != &"Dead" and is_equal_approx(npc.health, npc.max_health), "R restores the NPC attack fixture for another test")
	check(arena.real_enemies.is_empty(), "R clears extra F3 enemies between test rounds")

	# Freeze locomotion while exercising real controller decisions against physics
	# fixtures, without changing the authored arena or the damage pipeline.
	npc.set_physics_process(false)
	player.set_physics_process(false)
	controller.set_physics_process(false)
	var fixture := Node2D.new()
	arena.add_child(fixture)
	var floor_body := StaticBody2D.new()
	var floor_shape := CollisionShape2D.new()
	var floor_rect := RectangleShape2D.new()
	floor_rect.size = Vector2(400, 20)
	floor_shape.shape = floor_rect
	floor_body.add_child(floor_shape)
	floor_body.position = Vector2(-10000, 10)
	fixture.add_child(floor_body)
	npc.global_position = Vector2(-10000, -2)
	player.global_position = Vector2(-9974, -102)
	npc.velocity = Vector2.ZERO
	player.velocity = Vector2.ZERO
	controller.cooldown = 0.0
	await physics_frame
	await physics_frame
	var blocked_attack_count: int = attack_count[0]
	for tick in 30:
		controller._physics_process(1.0 / 60.0)
		await physics_frame
	check(controller.target_tracked and not controller.spatial_result.target_reachable,
		"Controller perceives upper-level player without claiming a walking path")
	check(is_zero_approx(npc.move_intent) and attack_count[0] == blocked_attack_count,
		"Upper-level player causes neither wall pushing nor melee requests")
	player.global_position = Vector2(-9974, -2)
	var wall := StaticBody2D.new()
	var wall_shape := CollisionShape2D.new()
	var wall_rect := RectangleShape2D.new()
	wall_rect.size = Vector2(6, 100)
	wall_shape.shape = wall_rect
	wall.add_child(wall_shape)
	wall.position = Vector2(-9987, -50)
	fixture.add_child(wall)
	await physics_frame
	await physics_frame
	for tick in 40:
		controller._physics_process(1.0 / 60.0)
		await physics_frame
	check(not controller.target_tracked and not controller.spatial_result.target_attackable,
		"Wall occlusion expires memory and disallows melee")
	check(is_zero_approx(npc.move_intent) and attack_count[0] == blocked_attack_count,
		"Wall blocks pursuit and attack throughout the memory interval")
	wall.queue_free()
	player.global_position = Vector2(-10080, -2)
	await physics_frame
	await physics_frame
	controller._physics_process(1.0 / 60.0)
	check(npc.move_intent < 0.0, "Same-floor pursuit resumes when geometry permits")
	# An opposite-side wall must also block separation/retreat movement.
	var side_wall := StaticBody2D.new()
	var side_shape := CollisionShape2D.new()
	var side_rect := RectangleShape2D.new()
	side_rect.size = Vector2(6, 100)
	side_shape.shape = side_rect
	side_wall.add_child(side_shape)
	side_wall.position = Vector2(controller.SpatialQuery.body_bounds(npc).end.x + 5.0, -50)
	fixture.add_child(side_wall)
	await physics_frame
	await physics_frame
	var wall_push_stable := true
	for tick in 30:
		controller._set_safe_move(1.0)
		wall_push_stable = wall_push_stable and is_zero_approx(npc.move_intent)
	check(wall_push_stable, "Wall suppresses repeated separation push")
	fixture.queue_free()

	for character in [player, npc] + arena.real_enemies:
		if is_instance_valid(character) and character.rig:
			character.rig.character = null
			character.rig.gait = null
			character.rig = null
	arena.queue_free()
	await process_frame
	print("NPC ATTACK ARENA RESULT: ", failures, " failures")
	quit(1 if failures else 0)
