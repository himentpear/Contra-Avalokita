extends RefCounted

const World = preload("res://scripts/terrain/terrain_world.gd")
const DECK := 9
const START_X := 0
const END_X := 80

# A conservative geometric check of the primary deck with a standing capsule.
# This is not a substitute for wall movement or player playtesting in other routes.
static func primary_deck(world: World, capsule_height: float, horizontal_speed: float, jump_impulse: float, gravity: float) -> Dictionary:
	var height_cells := ceili(capsule_height / World.TILE)
	var travel := 2.0 * horizontal_speed * absf(jump_impulse) / maxf(gravity,1.0)
	var rise := jump_impulse*jump_impulse/(2.0*maxf(gravity,1.0))
	var gap := 0
	var longest_gap := 0
	for x in range(START_X,END_X+1):
		for y in range(DECK-height_cells,DECK):
			# The right lift platforms are optional overhead branches. End the
			# ground lane at their entrance; test their traversal separately.
			if x < 62 and world.solid(Vector2i(x,y)):
				return {"ok":false,"max_gap":longest_gap,"travel_px":travel,"rise_px":rise}
		if world.solid(Vector2i(x,DECK)):
			longest_gap = maxi(longest_gap,gap)
			gap = 0
		else:
			gap += 1
	var gap_px := longest_gap * World.TILE
	return {"ok":gap==0 and gap_px+8<=travel and rise>=World.TILE,"max_gap":gap_px,"travel_px":travel,"rise_px":rise}
