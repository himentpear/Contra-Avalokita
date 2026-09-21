class_name TargetingComponent
extends Node

const TargetLockIndicatorScript = preload("res://scripts/target_lock_indicator.gd")

enum LockMode { FREE, SOFT, HARD }

signal target_changed(previous, current)
signal lock_mode_changed(previous: LockMode, current: LockMode)

@export_group("Acquisition")
@export var acquisition_radius := 420.0
@export var break_radius := 560.0
@export var max_vertical_distance := 180.0
@export var target_memory_time := 0.18
@export var occlusion_break_time := 0.8
@export_group("Unified Attack Input")
@export var retarget_window := 0.12
@export var hard_lock_hold_time := 0.25
@export var soft_lock_memory := 1.20
@export var recent_target_memory := 0.40
@export_group("Scoring")
@export_range(0.0, 1.0, 0.01) var distance_weight := 0.35
@export_range(0.0, 1.0, 0.01) var facing_weight := 0.30
@export_range(0.0, 1.0, 0.01) var screen_center_weight := 0.15
@export_range(0.0, 1.0, 0.01) var vertical_weight := 0.10
@export_range(0.0, 1.0, 0.01) var visibility_weight := 0.10

var character: Node2D
var current_target: Node2D
var current_anchor: Node2D
var candidates: Array[Node2D] = []
var lock_mode: LockMode = LockMode.FREE
var _clock := 0.0
var _last_attack_press := -INF
var _soft_lock_left := 0.0
var _attack_held := false
var _held_time := 0.0
var _occluded_for := 0.0
var _target_memory_left := 0.0
var _recent_target: Node2D
var _recent_target_left := 0.0
var _indicator: Node2D

func setup(owner_character: Node2D) -> void:
	character = owner_character
	if not is_instance_valid(_indicator) and is_instance_valid(character):
		_indicator = TargetLockIndicatorScript.new()
		_indicator.name = "TargetLockIndicator"
		character.add_child(_indicator)

## Returns true only when a second valid target was actually selected.
## Callers consume the press only in that case; Combo input remains intact otherwise.
func interpret_attack_press(is_attacking: bool) -> bool:
	var is_rapid_followup := is_attacking and _clock - _last_attack_press <= retarget_window
	_last_attack_press = _clock
	_held_time = 0.0
	if not has_target():
		lock_best_target()
		if has_target():
			_set_lock_mode(LockMode.SOFT)
			_soft_lock_left = soft_lock_memory
		return false
	if is_rapid_followup:
		var previous := current_target
		var switched := switch_to_next_target()
		if switched != previous:
			_remember_recent(previous)
			if lock_mode != LockMode.HARD:
				_set_lock_mode(LockMode.SOFT)
				_soft_lock_left = soft_lock_memory
			return true
	if lock_mode != LockMode.HARD:
		_set_lock_mode(LockMode.SOFT)
		_soft_lock_left = soft_lock_memory
	return false

func set_attack_button_state(held: bool) -> void:
	_attack_held = held
	if not held:
		_held_time = 0.0

func update(delta: float) -> void:
	_clock += delta
	_recent_target_left = maxf(0.0, _recent_target_left - delta)
	if _recent_target_left <= 0.0:
		_recent_target = null
	if not is_instance_valid(character) or _is_dead(character):
		clear_target()
		return
	if _attack_held and has_target() and lock_mode != LockMode.HARD:
		_held_time += delta
		if _held_time >= hard_lock_hold_time:
			_set_lock_mode(LockMode.HARD)
	elif not _attack_held:
		_held_time = 0.0
	if lock_mode == LockMode.SOFT:
		_soft_lock_left = maxf(0.0, _soft_lock_left - delta)
		if _soft_lock_left <= 0.0:
			clear_target()
			return
	if current_target != null and not has_target():
		clear_target()
		return
	if not has_target():
		return
	if _is_dead(current_target) or current_target.is_queued_for_deletion() or current_anchor.is_queued_for_deletion():
		_retarget_or_clear()
		return
	if not _is_eligible(current_target, break_radius):
		_target_memory_left += delta
		if _target_memory_left >= target_memory_time:
			_retarget_or_clear()
		return
	_target_memory_left = 0.0
	if _has_line_of_sight(current_target):
		_occluded_for = 0.0
	else:
		_occluded_for += delta
		if _occluded_for >= occlusion_break_time:
			_retarget_or_clear(true)

func has_target() -> bool:
	return is_instance_valid(current_target) and is_instance_valid(current_anchor)

func should_control_facing() -> bool:
	return has_target() and (lock_mode == LockMode.HARD or (lock_mode == LockMode.SOFT and character.has_method("is_attacking") and character.call("is_attacking")))

func get_target_anchor(target: Node2D = current_target) -> Node2D:
	if not is_instance_valid(target):
		return null
	var anchor := target.get_node_or_null("TargetAnchor") as Node2D
	return anchor if is_instance_valid(anchor) else target

func get_target_position(target: Node2D = current_target) -> Vector2:
	var anchor := get_target_anchor(target)
	return anchor.global_position if is_instance_valid(anchor) else Vector2.ZERO

func facing_direction() -> float:
	if not has_target() or not is_instance_valid(character):
		return 0.0
	var dx := current_anchor.global_position.x - character.global_position.x
	return signf(dx) if absf(dx) > 0.01 else 0.0

func lock_best_target() -> Node2D:
	candidates = _collect_candidates(acquisition_radius)
	set_target(_best_candidate(candidates))
	return current_target

func _best_candidate(pool: Array[Node2D]) -> Node2D:
	var best: Node2D
	var best_score := -INF
	for candidate in pool:
		var score := _score_candidate(candidate)
		if score > best_score:
			best_score = score
			best = candidate
	return best

func switch_to_next_target() -> Node2D:
	candidates = _collect_candidates(acquisition_radius)
	if candidates.size() <= 1:
		return current_target
	candidates.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		var ax := get_target_anchor(a).global_position.x
		var bx := get_target_anchor(b).global_position.x
		if not is_equal_approx(ax, bx):
			return ax < bx
		return get_target_anchor(a).global_position.y < get_target_anchor(b).global_position.y
	)
	var current_index := candidates.find(current_target)
	for offset in range(1, candidates.size() + 1):
		var next := candidates[(current_index + offset) % candidates.size()]
		if next != _recent_target or _recent_target_left <= 0.0:
			set_target(next)
			return current_target
	return current_target

func set_target(target: Node2D) -> void:
	if target == current_target and has_target():
		return
	var previous := current_target
	current_target = target
	current_anchor = get_target_anchor(target)
	_occluded_for = 0.0
	_target_memory_left = 0.0
	if is_instance_valid(_indicator):
		if has_target():
			var previous_anchor := get_target_anchor(previous)
			var previous_position := previous_anchor.global_position if is_instance_valid(previous_anchor) else Vector2.INF
			_indicator.show_target(current_anchor, true, previous_position)
		else:
			_indicator.clear_target()
	target_changed.emit(previous, current_target)

func clear_target() -> void:
	if current_target == null and current_anchor == null and lock_mode == LockMode.FREE:
		return
	var previous := current_target
	current_target = null
	current_anchor = null
	_occluded_for = 0.0
	_target_memory_left = 0.0
	_soft_lock_left = 0.0
	_held_time = 0.0
	_set_lock_mode(LockMode.FREE)
	if is_instance_valid(_indicator):
		_indicator.clear_target()
	target_changed.emit(previous, null)

func _set_lock_mode(next: LockMode) -> void:
	if lock_mode == next:
		return
	var previous := lock_mode
	lock_mode = next
	lock_mode_changed.emit(previous, lock_mode)

func _remember_recent(target: Node2D) -> void:
	_recent_target = target
	_recent_target_left = recent_target_memory

func _retarget_or_clear(require_visibility := false) -> void:
	var previous := current_target
	current_target = null
	current_anchor = null
	candidates = _collect_candidates(acquisition_radius, require_visibility)
	var replacement := _best_candidate(candidates)
	if replacement == previous:
		replacement = null
	set_target(replacement)
	if lock_mode == LockMode.SOFT and has_target():
		_soft_lock_left = soft_lock_memory
	if not has_target():
		_set_lock_mode(LockMode.FREE)

func _collect_candidates(radius: float, require_visibility := false) -> Array[Node2D]:
	var found: Array[Node2D] = []
	if not is_instance_valid(character) or not character.is_inside_tree():
		return found
	var seen := {}
	for node in character.get_tree().get_nodes_in_group(&"targetable"):
		_append_candidate(found, seen, node as Node2D, radius, require_visibility)
	for area_node in character.get_tree().root.find_children("*", "Area2D", true, false):
		var area := area_node as Area2D
		if not is_instance_valid(area) or not area.monitorable:
			continue
		if area.name != &"Hurtbox" and not area.has_meta("owner_character"):
			continue
		var owner := area.get_meta("owner_character", area.get_parent()) as Node2D
		if is_instance_valid(owner) and owner.has_method("receive_hit"):
			_append_candidate(found, seen, owner, radius, require_visibility)
	return found

func _append_candidate(found: Array[Node2D], seen: Dictionary, candidate: Node2D, radius: float, require_visibility: bool) -> void:
	if not is_instance_valid(candidate) or seen.has(candidate.get_instance_id()):
		return
	seen[candidate.get_instance_id()] = true
	if _is_eligible(candidate, radius) and (not require_visibility or _has_line_of_sight(candidate)):
		found.append(candidate)

func _is_eligible(candidate: Node2D, radius: float) -> bool:
	if not is_instance_valid(candidate) or candidate == character or not candidate.is_inside_tree() or _is_dead(candidate):
		return false
	var anchor := get_target_anchor(candidate)
	if not is_instance_valid(anchor):
		return false
	var delta := anchor.global_position - character.global_position
	return delta.length() <= radius and absf(delta.y) <= max_vertical_distance

func _is_dead(node: Node) -> bool:
	return StringName(node.get("state")) == &"Dead" if "state" in node else false

func _score_candidate(candidate: Node2D) -> float:
	var anchor := get_target_anchor(candidate)
	var delta := anchor.global_position - character.global_position
	var distance_score := 1.0 - clampf(delta.length() / maxf(acquisition_radius, 0.001), 0.0, 1.0)
	var facing := float(character.get("facing")) if "facing" in character else 1.0
	var facing_score := (delta.normalized().x * facing + 1.0) * 0.5 if delta.length_squared() > 0.001 else 1.0
	var vertical_score := 1.0 - clampf(absf(delta.y) / maxf(max_vertical_distance, 0.001), 0.0, 1.0)
	var screen_score := _screen_center_score(anchor.global_position)
	var visible_score := 1.0 if _has_line_of_sight(candidate) else 0.0
	return distance_score * distance_weight + facing_score * facing_weight + screen_score * screen_center_weight + vertical_score * vertical_weight + visible_score * visibility_weight

func _screen_center_score(world_position: Vector2) -> float:
	var viewport := character.get_viewport()
	if viewport == null:
		return 1.0
	var rect := viewport.get_visible_rect()
	var screen_point := viewport.get_canvas_transform() * world_position
	return 1.0 - clampf(screen_point.distance_to(rect.get_center()) / maxf(rect.size.length() * 0.5, 1.0), 0.0, 1.0)

func _has_line_of_sight(candidate: Node2D) -> bool:
	if not is_instance_valid(character) or not is_instance_valid(candidate) or character.get_world_2d() == null:
		return true
	var target_position := get_target_anchor(candidate).global_position
	var query := PhysicsRayQueryParameters2D.create(character.global_position + Vector2(0.0, -36.0), target_position, 1)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return character.get_world_2d().direct_space_state.intersect_ray(query).is_empty()