class_name BattleMapData
extends Resource
## A battle map described as two grids of characters.
## terrain_rows: one char per tile  ( . plains  f forest  m mountain  ~ water )
## height_rows:  one digit per tile (elevation level, 0 = ground)

@export var display_name: String = "Skirmish"
@export var terrain_rows: PackedStringArray = PackedStringArray()
@export var height_rows: PackedStringArray = PackedStringArray()
