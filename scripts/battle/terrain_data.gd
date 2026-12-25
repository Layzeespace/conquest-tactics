class_name TerrainData
extends Resource
## Describes one kind of terrain. Edit the .tres files in data/terrain/
## to tweak the map without touching code.

@export var display_name: String = "Plains"
@export var move_cost: int = 1
@export var defense_bonus: int = 0
## Added to the avoid stat of whoever stands here (like Fire Emblem's forests).
@export var avoid_bonus: int = 0
@export var passable: bool = true
@export var color: Color = Color(0.45, 0.72, 0.35)
