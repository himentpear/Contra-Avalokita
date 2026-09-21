# Kinetic glyph loop

The supplied 720 × 720, six-second reference was reconstructed as a reusable Godot `Control` and a synchronized comparison GIF. The scene places symbols on a 13 × 13 grid at 55 px intervals. It does not play the source clip.

## Symbol source

The component defaults to `SIX_REALMS`: its six symbols come directly from `res://scripts/six_realm_glyphs.gd`, in the order Deva, Asura, Manushya, Tiryag, Preta, Naraka. Every active cell uses the same source SVGs as the game's score and hit-feedback UI. A stable spatial hash spreads the six symbols across the field; the shared glyph clock changes them in unison. The late central ring also uses these six symbols. The `realm_ink` and `realm_flash_ink` Inspector properties control their red and white states.

Set `glyph_set` to `REFERENCE` to see the original sampled glyphs, white edge cells, and seal. The two modes share the same grid, growth, clearing, clock and wide-frame layout.

## Glyph-change cadence

Sampling source frames 0–15 (0.000–0.500 s) gives 15 adjacent-frame comparisons. The center glyph changes visibly in 12 of them (mask change = 1 − intersection-over-union > 0.1). Frames 9→10, 11→12 and 13→14 hold nearly the same shape, while frames 0→9 change on every 1/30-second step. Thus the **observed update clock is 30 Hz**, with occasional repeated glyphs. A 15 Hz clock alone cannot explain the first ten frames. The 30 fps video cannot reveal whether its original generator had a faster internal clock.

In `REFERENCE` mode, the first 16 frames are sampled exactly into a cell sheet. Later visible cells pick dense-field variants with a position-dependent phase. In `SIX_REALMS` mode, the six project symbols use the same activation and timing rules from the beginning. A one-pixel-wide clock map records source-wide hold frames, so both modes keep their current shape on those ticks. The 18 composition keyframes determine which late cells remain visible; 30 fps white-edge positions and the central seal retain their own layers. The variant sequence after the reference opening is inferred; it is not a frame-perfect reconstruction of the source glyph identities.

## Use in Godot

Open `res://scenes/presentation/kinetic_typography_loop.tscn`, or instantiate it inside another `Control`. It preserves a square canvas inside its available space. `loop_time` seeks to any point in the six-second cycle; set `auto_play` to `false` to drive it from another timeline.

## Wide-frame adaptation

`wide_frame_mode` is exposed in the Godot Inspector. `EXTEND_FIELD` is the default: when a host `Control` is wider than tall, the glyph field adds columns symmetrically on both sides while keeping the seal and negative-space opening centered. The outer columns share the same 30 Hz glyph clock but use a positional phase, so the wider field reads as one system rather than duplicated side panels. `maximum_wide_aspect` limits expansion (default `2.4`) and keeps ultrawide layouts composed. Set `wide_frame_mode` to `CENTERED_SQUARE` to retain the original square loop centered in a wide UI.

The sequence is deterministic:

1. Three vertically spaced seeds activate cells by Manhattan distance.
2. A 30 Hz clock changes the glyph drawing as the pattern fills and clears. White edge positions are stored separately at 30 fps; the active symbol turns white on those frames.
3. The full grid holds, then sampled negative-space states open the center.
4. The circle seal changes with the opening, and the remaining edge cells recede.

## Rebuild the assets and GIF

Requires Python, Pillow, and OpenCV for atlas extraction. The renderer itself only needs Pillow.

```powershell
python tools/kinetic_typography/extract_atlas.py "C:\path\to\Kinetic typography coding motion loop.mp4"
python tools/kinetic_typography/measure_cadence.py "C:\path\to\Kinetic typography coding motion loop.mp4"
python tools/kinetic_typography/render_demo.py
godot --headless --path . --script res://tools/kinetic_typography/export_six_realm_atlas.gd
python tools/kinetic_typography/render_demo.py --glyph-set six-realms
```

Outputs: `artifacts/kinetic_typography/glyph_generation_iteration.gif` for the source-like glyphs and `artifacts/kinetic_typography/six_realm_generation_iteration.gif` for the game's six symbols (both 1440 × 720, 30 fps). The left panel shows the generated loop; the right panel shows cell activation, frontier, scale, and the shared glyph tick. The cadence script writes a contact sheet and per-frame change CSV. To render a still for inspection:

```powershell
python tools/kinetic_typography/render_demo.py --still 3.2 --output artifacts/kinetic_typography/field.png
```

In `REFERENCE` mode, the early activation rule is inferred from the frames, while the first 16 frames preserve the original glyph shapes exactly. In `SIX_REALMS` mode, the original six icon textures replace the sampled shapes throughout the loop.
