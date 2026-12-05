class_name TerrainLabVisualProfile
extends Resource

## Configuration profile for TerrainLabVisuals (front-view HD-2D mechanical-religious visuals).
## Keeps vertical parallax scroll_scale.y = 1.0 by default per LevelRoot policy,
## while exposing an explicit vertical shaft override configuration.

@export_group("World Span & Layout")
@export var span_x_min := -480.0
@export var span_x_max := 4800.0
@export var horizon_y := 16.0
@export var ceiling_y := -240.0
@export var abyss_y := 260.0
@export_range(160.0, 1200.0, 10.0) var megastructure_spacing := 420.0
@export_range(220.0, 1400.0, 10.0) var foreground_spacing := 560.0
@export var layout_seed := 108

@export_group("Parallax & Vertical Shaft")
## Default horizontal parallax ratios matching LevelRoot conventions.
@export var far_bg_x := 0.12
@export var distant_bg_x := 0.25
@export var mid_bg_x := 0.50
@export var near_bg_x := 0.80
@export var near_fg_x := 1.10
@export var front_occluders_x := 1.22
## Vertical parallax stays 1.0 by default to preserve platform/horizon alignment.
@export var default_vertical_scroll_scale := 1.0
## Explicit opt-in for vertical shaft test scenes.
@export var vertical_shaft_mode := false
@export var vertical_shaft_y_min := -1400.0
@export var vertical_shaft_y_max := 1000.0
@export var shaft_far_bg_y := 0.25
@export var shaft_distant_bg_y := 0.40
@export var shaft_mid_bg_y := 0.65
@export var shaft_near_bg_y := 0.85
@export var shaft_near_fg_y := 1.08
@export var shaft_front_occluders_y := 1.16

@export_group("Cool-Warm Contrast")
@export var apply_canvas_modulate := true
@export var cool_ambient_modulate := Color(0.54, 0.64, 0.76, 1.0)
@export var far_structure_color := Color(0.11, 0.17, 0.24, 1.0)
@export var distant_structure_color := Color(0.14, 0.21, 0.29, 1.0)
@export var mid_structure_color := Color(0.18, 0.25, 0.33, 1.0)
@export var near_structure_color := Color(0.22, 0.29, 0.37, 1.0)
@export var foreground_structure_color := Color(0.09, 0.12, 0.16, 1.0)
@export var warm_brass_accent := Color(0.76, 0.55, 0.30, 1.0)
@export var warm_vermilion_accent := Color(0.86, 0.36, 0.22, 1.0)
@export var warm_light_color := Color(1.0, 0.74, 0.38, 1.0)
@export_range(0.0, 2.0, 0.05) var warm_light_energy := 0.65
@export var cool_rim_accent := Color(0.42, 0.76, 0.86, 1.0)

@export_group("Emissive & Light Beams")
@export var emissive_core_color := Color(1.0, 0.86, 0.54, 0.95)
@export var emissive_halo_color := Color(1.0, 0.62, 0.24, 0.42)
@export var beam_color := Color(1.0, 0.78, 0.44, 0.26)
@export var beam_core_color := Color(1.0, 0.92, 0.72, 0.45)
@export_range(0.0, 2.0, 0.05) var beam_intensity := 0.85
@export_range(-35.0, 35.0, 1.0) var beam_tilt_degrees := 12.0
@export_range(240.0, 1600.0, 10.0) var beam_spacing := 680.0
@export_range(0.0, 1.0, 0.01) var gear_rotation_speed := 0.12

@export_group("Layered Aerial Perspective")
@export var aerial_far_tint := Color(0.32, 0.45, 0.58, 0.52)
@export var aerial_mid_tint := Color(0.24, 0.35, 0.47, 0.36)
@export var aerial_near_tint := Color(0.16, 0.25, 0.35, 0.24)
@export var aerial_abyss_tint := Color(0.10, 0.18, 0.26, 0.68)
@export var aerial_far_modulate := Color(0.76, 0.86, 0.98, 0.82)
@export var aerial_distant_modulate := Color(0.82, 0.90, 0.99, 0.88)
@export var aerial_mid_modulate := Color(0.90, 0.95, 1.0, 0.94)
@export var aerial_near_modulate := Color(0.96, 0.98, 1.0, 1.0)
@export_range(0.0, 1.5, 0.05) var aerial_haze_density := 0.85
@export_range(0.0, 0.25, 0.005) var aerial_drift_speed := 0.035

@export_group("Foreground Proximity Fade")
@export_range(16.0, 240.0, 2.0) var foreground_fade_inner_radius := 56.0
@export_range(48.0, 420.0, 4.0) var foreground_fade_outer_radius := 168.0
@export_range(0.0, 1.0, 0.02) var foreground_fade_min_alpha := 0.16
@export_range(1.0, 30.0, 0.5) var foreground_fade_speed := 10.0
@export var fade_existing_foreground_children := true

@export_group("Subtle Vignette")
@export var vignette_color := Color(0.02, 0.04, 0.07, 1.0)
@export_range(0.0, 1.0, 0.02) var vignette_intensity := 0.34
@export_range(0.1, 1.2, 0.02) var vignette_inner_radius := 0.58
@export_range(0.4, 2.0, 0.02) var vignette_outer_radius := 1.18
@export_range(0.5, 1.5, 0.02) var vignette_aspect_bias := 0.85

@export_group("Default Effect Toggles")
@export var enable_megastructures := true
@export var enable_cool_warm_grade := true
@export var enable_emissive_beams := true
@export var enable_aerial_perspective := true
@export var enable_foreground_fade := true
@export var enable_vignette := true


func get_layer_scroll_scale(layer_key: StringName, shaft_enabled: bool) -> Vector2:
	var y_scale := default_vertical_scroll_scale
	match layer_key:
		&"far_bg":
			return Vector2(far_bg_x, shaft_far_bg_y if shaft_enabled else y_scale)
		&"distant_bg":
			return Vector2(distant_bg_x, shaft_distant_bg_y if shaft_enabled else y_scale)
		&"mid_bg":
			return Vector2(mid_bg_x, shaft_mid_bg_y if shaft_enabled else y_scale)
		&"near_bg":
			return Vector2(near_bg_x, shaft_near_bg_y if shaft_enabled else y_scale)
		&"near_fg":
			return Vector2(near_fg_x, shaft_near_fg_y if shaft_enabled else y_scale)
		&"front_occluders":
			return Vector2(front_occluders_x, shaft_front_occluders_y if shaft_enabled else y_scale)
	return Vector2(1.0, y_scale)
