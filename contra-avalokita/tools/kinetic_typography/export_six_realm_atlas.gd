extends SceneTree
## Export the project's canonical SixRealmGlyphs SVGs for the Pillow GIF renderer.

const GLYPHS = preload("res://scripts/six_realm_glyphs.gd")
const SIDE := 300
const OUTPUT := "res://assets/kinetic_typography/six_realm_symbols.png"


func _initialize() -> void:
	var atlas := Image.create_empty(SIDE * GLYPHS.RADIX, SIDE, false,
		Image.FORMAT_RGBA8)
	for realm in range(GLYPHS.RADIX):
		var icon: Image = GLYPHS.TEXTURES[realm].get_image()
		icon.convert(Image.FORMAT_RGBA8)
		if icon.get_size() != Vector2i(SIDE, SIDE):
			icon.resize(SIDE, SIDE, Image.INTERPOLATE_LANCZOS)
		atlas.blit_rect(icon, Rect2i(Vector2i.ZERO, Vector2i(SIDE, SIDE)),
			Vector2i(realm * SIDE, 0))
	var error := atlas.save_png(OUTPUT)
	if error != OK:
		printerr("Could not save six-realm atlas: ", error)
	quit(0 if error == OK else 1)
