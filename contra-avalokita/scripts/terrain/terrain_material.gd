extends Resource

@export var id: int
@export var label: String
@export var base_color: Color
@export var edge_color: Color
@export_range(1, 255) var durability: int = 1
@export_range(0.0, 1.0) var light_transmission: float = 0.0
@export var solid: bool = true

static func make(material_id: int, material_label: String, base: Color, edge: Color, hp: int):
	var item := new()
	item.id = material_id
	item.label = material_label
	item.base_color = base
	item.edge_color = edge
	item.durability = hp
	return item
