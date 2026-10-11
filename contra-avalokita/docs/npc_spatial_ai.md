# NPC spatial decisions

Implemented and verified on 2026-10-11 with Godot 4.7.1 stable.

## Root cause and changes

TrainingEnemyController previously used horizontal distance alone for detection,
attack requests and neighbor separation. This treated nearby X coordinates on
different floors as nearby bodies and never checked walls or walking support.

- `scripts/ai/npc_spatial_query.gd`: reusable, read-only Node2D queries using
  transformed collision bounds, world-layer rays, body shape sweeps and ground
  support samples. Reports detection, visibility, reachability and attackability
  separately. Missing body geometry cannot establish a walking route.
- `scripts/training_enemy_controller.gd`: keeps horizontal detection semantics;
  adds vertical perception (180 px), exit hysteresis (24 px) and short memory
  (0.4 s). Memory never authorizes movement or attacks through lost visibility.
  Only directly walkable targets cause pursuit. Separation requires nearby floor
  heights and overlapping body heights; dead neighbors are excluded. Movement
  probes prevent separation/retreat from pushing into world geometry or a pit.
- `tests/npc_spatial_query_test.gd`: isolated physics fixtures for floor, wall,
  low obstacle, pit, vertical perception, separation and detection stability.
- `tests/npc_attack_arena_test.gd`: preserves the original real damage integration
  checks, then exercises controller decisions in temporary geometry fixtures.
  No authored arena scene changes are needed.

Player movement, collision configuration, animation state machines, attack
windows and Hitbox/Hurtbox damage resolution are unchanged by this work.

## Verification

Run from the project directory:

```powershell
Godot_v4.7.1-stable_win64_console.exe --headless --path . --script tests/npc_spatial_query_test.gd
Godot_v4.7.1-stable_win64_console.exe --headless --path . --script tests/npc_attack_arena_test.gd
```

Both scripts report zero failures. Ten regression scripts also completed with
exit code 0: `combat_system_test`, `equipment_controller_test`,
`weapon_carry_mode_test`, `animation_layer_manager_test`,
`pose_layer_integration_test`, `layered_attack_test`, `hitstop_manager_test`,
`hitstop_integration_test`, `death_test`, `npc_weapon_fx_isolation_test`.
Some character/equipment tests report ObjectDB/resource cleanup warnings at exit;
assertion success does not imply that resource lifecycle issue is resolved.

Reproducible scenarios in the tests:

1. Nearby bodies on a flat floor: separation and all target facts are valid.
2. Target 100 px above actor: detected with clear sight, no walk route or attack.
3. Target behind a full-height wall: no pursuit or melee during memory or after.
4. Low obstacle below sight line: visibility true, body clearance false.
5. Separated floor pieces: clear sight over a pit does not permit walking.
6. Target alternating +/-1 px about detection_range for 60 ticks: tracking stays
   stable; prolonged loss expires memory, brief loss preserves it.
7. Real arena NPC: approach, sword draw, authored attack and player health loss.
8. Repeated separation intent toward an adjacent wall: intent stays zero.

## Limits

This is a conservative direct walking test, not navigation. Jumping, dropping,
climbing, detours and moving-platform plans are not supported. Floor height
difference is capped at 12 px. Ground samples are spaced at most 12 px apart,
so very narrow gaps can be missed; arbitrary terrain is not mathematically proven
walkable. Shape clearance uses a 2 px upward offset to avoid floor contact.

The configurable attack height band (-60 to -12 px relative to feet) is a
conservative decision envelope for the current torso attacks, not a simulation
of every animated weapon pose. The real hitboxes remain the damage authority.
World-layer geometry blocks the envelope; alternate weapon geometry should
provide its own band. Collision bounds use the conventional CollisionShape2D
and Hurtbox/CollisionShape2D paths; unknown geometry permits perception only.

Queries run in physics processing. Walking support work scales with detection
range; neighbors come from the existing training_enemy group, not a scene-wide
find_children traversal. One-way platforms are treated conservatively as world
obstructions by queries. Already-started attacks are not canceled or retimed.
