extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func ensure_input_actions() -> void:
	for action: StringName in [&"move_left", &"move_right", &"sprint", &"jump", &"attack", &"block", &"equipment", &"weapon_sword", &"weapon_none", &"debug_rig"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
	if InputMap.action_get_events(&"attack").is_empty():
		var key := InputEventKey.new()
		key.physical_keycode = KEY_J
		InputMap.action_add_event(&"attack", key)
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event(&"attack", mouse)

func make_actor(position_value: Vector2, player := false) -> MudCharacter:
	var actor := preload("res://scenes/mud_character.tscn").instantiate() as MudCharacter
	actor.player_controlled = player
	actor.position = position_value
	root.add_child(actor)
	return actor

func mark_target(actor: MudCharacter) -> void:
	actor.player_controlled = false
	actor.add_to_group(&"targetable")
	var anchor := Marker2D.new()
	anchor.name = "TargetAnchor"
	anchor.position = Vector2(0.0, -42.0)
	actor.add_child(anchor)

func free_actor(actor: MudCharacter) -> void:
	if not is_instance_valid(actor):
		return
	if actor.rig:
		actor.rig.character = null
		actor.rig.gait = null
		actor.rig = null
	actor.queue_free()

func run() -> void:
	ensure_input_actions()
	var player := make_actor(Vector2.ZERO, true)
	var front := make_actor(Vector2(120.0, 0.0))
	var alternate := make_actor(Vector2(170.0, -8.0))
	var back := make_actor(Vector2(-90.0, 0.0))
	for target in [front, alternate, back]:
		mark_target(target)
	await physics_frame

	var target_events := InputMap.action_get_events(&"attack")
	var has_j := target_events.any(func(event: InputEvent) -> bool: return event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_J)
	var has_left_mouse := target_events.any(func(event: InputEvent) -> bool: return event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT)
	check(has_j and has_left_mouse, "Attack is mapped to J and the left mouse button")

	var targeting = player.targeting_component
	check(is_instance_valid(targeting), "MudCharacter creates a TargetingComponent")
	var initial_consumed: bool = targeting.interpret_attack_press(false)
	check(not initial_consumed and targeting.current_target == front, "Attack1 immediately acquires the best facing candidate")
	check(targeting.lock_mode == targeting.LockMode.SOFT, "First attack establishes Soft Lock")
	check(targeting.current_anchor.name == &"TargetAnchor", "Lock uses the explicit chest TargetAnchor")
	check(player.get_node_or_null("TargetLockIndicator") != null, "Soft Lock creates a world-space reticle")

	targeting.update(0.1)
	var retarget_consumed: bool = targeting.interpret_attack_press(true)
	check(retarget_consumed and targeting.current_target != front, "Rapid second attack consumes input only after switching target")
	var indicator = player.get_node_or_null("TargetLockIndicator")
	check(is_instance_valid(indicator) and indicator.switch_scan_left > 0.0, "Target switch emits a brief recognition scan line")
	targeting.set_attack_button_state(true)
	targeting.update(targeting.hard_lock_hold_time + 0.01)
	targeting.set_attack_button_state(false)
	check(targeting.lock_mode == targeting.LockMode.HARD, "Holding the same attack key upgrades Soft Lock to Hard Lock")

	targeting.set_target(front)

	# Retarget consumes only a real switch. One target and normal timing remain Combo input.
	front.state = &"Idle"
	front.position = Vector2(104.0, 0.0)
	alternate.position = Vector2(700.0, 0.0)
	back.position = Vector2(-700.0, 0.0)
	targeting.clear_target()
	targeting.interpret_attack_press(false)
	targeting.update(0.05)
	check(not targeting.interpret_attack_press(true), "Single-target rapid JJ remains available to Combo")
	front.position = Vector2(104.0, 0.0)
	alternate.position = Vector2(156.0, 0.0)
	targeting.set_target(front)
	targeting.update(targeting.retarget_window + 0.01)
	check(not targeting.interpret_attack_press(true), "Normal Combo timing is never consumed as Retarget")

	front.state = &"Dead"
	targeting.update(0.016)
	check(targeting.has_target() and targeting.current_target != front, "Invalid target exits and retargets nearby candidate")
	front.state = &"Idle"



	var queued_target := make_actor(Vector2(96.0, 0.0))
	mark_target(queued_target)
	await physics_frame
	targeting.set_target(queued_target)
	if queued_target.rig:
		queued_target.rig.character = null
		queued_target.rig.gait = null
		queued_target.rig = null
	queued_target.queue_free()
	targeting.update(0.016)
	check(targeting.current_target != queued_target, "Queued target exits lock immediately")
	await process_frame

	# Collision layer 1 matches TargetingComponent visibility rays.
	front.position = Vector2(120.0, 0.0)
	back.position = Vector2(-700.0, 0.0)
	alternate.position = Vector2(700.0, 0.0)
	var occluder := StaticBody2D.new()
	occluder.collision_layer = 1
	var occluder_shape := CollisionShape2D.new()
	var occluder_rect := RectangleShape2D.new()
	occluder_rect.size = Vector2(12.0, 80.0)
	occluder_shape.shape = occluder_rect
	occluder.add_child(occluder_shape)
	occluder.position = Vector2(60.0, -38.0)
	root.add_child(occluder)
	await physics_frame
	targeting.set_target(front)
	targeting.update(targeting.occlusion_break_time - 0.01)
	check(targeting.current_target == front, "Occlusion waits for its 0.8s grace period")
	targeting.update(0.02)
	check(not targeting.has_target(), "Occlusion timeout clears when no visible replacement exists")
	occluder.queue_free()
	await physics_frame

	back.position = Vector2(-700.0, 0.0)
	alternate.position = Vector2(700.0, 0.0)
	front.position = Vector2(700.0, 0.0)
	targeting.set_target(front)
	targeting.update(targeting.target_memory_time - 0.01)
	check(targeting.current_target == front, "Target memory prevents boundary flicker before 0.18s expires")
	targeting.update(0.02)
	check(not targeting.has_target(), "Break radius clears target when no replacement is eligible")


	front.position = Vector2(700.0, 0.0)
	back.position = Vector2(-700.0, 0.0)
	alternate.position = Vector2(700.0, 0.0)
	var training_dummy := preload("res://scripts/test_dummy_target.gd").new() as CharacterBody2D
	training_dummy.position = Vector2(96.0, 0.0)
	root.add_child(training_dummy)
	await physics_frame
	targeting.clear_target()
	targeting.lock_best_target()
	check(targeting.current_target == training_dummy, "Unmarked training dummy is discoverable through its Hurtbox")
	check(targeting.current_anchor.name == &"TargetAnchor", "Training dummy exposes a chest TargetAnchor")
	training_dummy.queue_free()
	await process_frame


	var legacy_dummy := preload("res://scripts/training_dummy.gd").new() as Node2D
	legacy_dummy.position = Vector2(110.0, 0.0)
	root.add_child(legacy_dummy)
	await physics_frame
	targeting.clear_target()
	targeting.lock_best_target()
	check(targeting.current_target == legacy_dummy, "Legacy training dummy is discoverable through its Hurtbox")
	legacy_dummy.queue_free()
	await process_frame

	front.position = Vector2(-100.0, 0.0)
	alternate.position = Vector2(700.0, 0.0)
	targeting.set_target(front)
	targeting.interpret_attack_press(false)
	targeting.set_attack_button_state(true)
	targeting.update(targeting.hard_lock_hold_time + 0.01)
	targeting.set_attack_button_state(false)
	player.facing = 1.0
	player.set_intent(1.0)
	player._apply_targeting_facing()
	check(player.facing < 0.0 and player.move_intent > 0.0, "Lock facing remains independent from movement direction")

	front.position = Vector2(66.0, 0.0)
	targeting.set_target(front)
	player.facing = 1.0
	player.combat_component.start_attack(0)
	var assist = player.attack_assist_component
	check(assist.attack_target == front, "Attack takes an immutable target snapshot at segment start")
	check(absf(assist.aim_offset_y) > 0.01, "Target snapshot contributes vertical aim only procedurally")
	check(absf(assist._remaining_correction) <= 14.0, "Attack assist correction stays within its 14px maximum")
	# A newly started combo stage resamples the live target; the current swing never does.
	alternate.position = Vector2(74.0, 0.0)
	targeting.set_target(alternate)
	player.combat_component.combo_queued = true
	player.combat_component.advance_attack(player.attack_duration + 0.01)
	check(assist.attack_target == alternate, "Each combo segment resnapshots the current target")
	check(assist.attack_target != front, "Attack target only changes at the next combo segment")
	alternate.state = &"Dead"
	targeting.update(0.016)
	check(assist.attack_target == alternate, "Target loss does not replace an active attack snapshot")
	player.combat_component.cancel_attack_pose()
	check(assist.attack_target == null, "Attack snapshot clears at action end")

	for actor in [player, front, alternate, back]:
		free_actor(actor)
	await process_frame
	print("TARGETING COMPONENT RESULT: ", failures, " failures")
	quit(1 if failures else 0)
