class_name TargetLockIndicator
extends Node2D

## World-space four-corner reticle for the Sixth Sense target protocol.
var target_anchor: Node2D
var pulse_time := 0.0
var acquire_flash := 0.0
var switch_scan_left := 0.0
var _switch_origin := Vector2.ZERO

func _ready() -> void:
	top_level = true
	visible = false
	z_index = 80

func show_target(anchor: Node2D, flash := true, previous_position := Vector2.INF) -> void:
	target_anchor = anchor
	visible = is_instance_valid(target_anchor)
	if flash:
		acquire_flash = 0.14
	if previous_position != Vector2.INF:
		_switch_origin = previous_position
		switch_scan_left = 0.10
	queue_redraw()

func clear_target() -> void:
	target_anchor = null
	visible = false
	switch_scan_left = 0.0

func _process(delta: float) -> void:
	if not is_instance_valid(target_anchor):
		clear_target()
		return
	global_position = target_anchor.global_position
	pulse_time += delta
	acquire_flash = maxf(0.0, acquire_flash - delta)
	switch_scan_left = maxf(0.0, switch_scan_left - delta)
	queue_redraw()

func _draw() -> void:
	var pulse := 0.75 + sin(pulse_time * TAU * 1.25) * 0.14
	var flash := acquire_flash / 0.14
	var color := Color(0.92, 0.97, 1.0, 0.86 * pulse)
	var radius := lerpf(7.0, 12.0, flash)
	var arm := 3.0 + flash * 3.0
	var width := 1.0 + flash
	# Deliberately incomplete corners: a recognition frame, not a HUD arrow.
	draw_line(Vector2(-radius, -radius + arm), Vector2(-radius, -radius), color, width)
	draw_line(Vector2(-radius, -radius), Vector2(-radius + arm, -radius), color, width)
	draw_line(Vector2(radius - arm, -radius), Vector2(radius, -radius), color, width)
	draw_line(Vector2(radius, -radius), Vector2(radius, -radius + arm), color, width)
	draw_line(Vector2(-radius, radius - arm), Vector2(-radius, radius), color, width)
	draw_line(Vector2(-radius, radius), Vector2(-radius + arm, radius), color, width)
	draw_line(Vector2(radius - arm, radius), Vector2(radius, radius), color, width)
	draw_line(Vector2(radius, radius - arm), Vector2(radius, radius), color, width)
	draw_circle(Vector2.ZERO, 1.0 + flash, color)
	if switch_scan_left > 0.0:
		var t := 1.0 - switch_scan_left / 0.10
		var origin := to_local(_switch_origin)
		var scan_y := lerpf(origin.y, 0.0, t)
		var scan_width := lerpf(24.0, 6.0, t)
		var scan_color := Color(0.92, 0.97, 1.0, (1.0 - t) * 0.65)
		draw_line(Vector2(-scan_width, scan_y), Vector2(scan_width, scan_y), scan_color, 1.0)