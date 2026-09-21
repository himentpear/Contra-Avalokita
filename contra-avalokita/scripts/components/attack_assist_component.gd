class_name AttackAssistComponent
extends Node

## Keeps one attack segment aimed at its original target. It never changes hitboxes.
var character: CharacterBody2D
var targeting: Node
var attack_target: Node2D
var attack_anchor: Node2D
var aim_offset_y := 0.0
var _remaining_correction := 0.0
var _tracking_left := 0.0

func setup(owner_character: CharacterBody2D, targeting_component: Node) -> void:
	character = owner_character
	targeting = targeting_component

func begin_attack() -> void:
	clear_attack()
	if not is_instance_valid(targeting) or not targeting.has_target():
		return
	attack_target = targeting.current_target
	attack_anchor = targeting.current_anchor
	if not is_instance_valid(attack_anchor):
		clear_attack()
		return
	var config := _weapon_assist_config()
	var delta := attack_anchor.global_position - character.global_position
	aim_offset_y = clampf(delta.y / maxf(float(config["vertical_range"]), 1.0), -1.0, 1.0)
	var distance_x := absf(delta.x)
	var reach := float(config["reach"])
	var extra := float(config["extra_range"])
	if distance_x > reach and distance_x <= reach + extra:
		_remaining_correction = signf(delta.x) * minf(distance_x - reach, float(config["max_correction"]))
		_tracking_left = float(config["tracking_duration"])

func apply_after_movement(delta: float) -> void:
	if _tracking_left <= 0.0 or not is_instance_valid(attack_target):
		return
	var portion := minf(1.0, delta / maxf(_tracking_left, 0.001))
	var displacement := _remaining_correction * portion
	character.velocity.x += displacement / maxf(delta, 0.001)
	_remaining_correction -= displacement
	_tracking_left = maxf(0.0, _tracking_left - delta)

func get_weapon_aim_rotation() -> float:
	return deg_to_rad(7.0) * aim_offset_y if is_instance_valid(attack_target) else 0.0

func clear_attack() -> void:
	attack_target = null
	attack_anchor = null
	aim_offset_y = 0.0
	_remaining_correction = 0.0
	_tracking_left = 0.0

func _weapon_assist_config() -> Dictionary:
	var defaults := {
		"reach": 56.0,
		"extra_range": 14.0,
		"max_correction": 14.0,
		"tracking_duration": 0.08,
		"vertical_range": 24.0,
	}
	if not is_instance_valid(character):
		return defaults
	var weapons: Node = character.get("weapons")
	var weapon: Node = weapons.get("current") if is_instance_valid(weapons) else null
	if not is_instance_valid(weapon):
		return defaults
	for key in defaults:
		if key in weapon:
			defaults[key] = weapon.get(key)
	return defaults
