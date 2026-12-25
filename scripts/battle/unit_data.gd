class_name UnitData
extends Resource
## Base stats for a unit type. Edit the .tres files in data/units/.

@export var display_name: String = "Soldier"
@export var max_hp: int = 20
@export var attack: int = 6
@export var defense: int = 2
@export var move: int = 4
## How many height levels this unit can climb or drop in a single step.
@export var jump: int = 1
@export var min_range: int = 1
@export var max_range: int = 1
## Pixel-art sprite (16 pixels = 1 tile wide). Leave empty to use a generated placeholder.
@export var sprite: Texture2D
## Only used by the generated placeholder sprite.
@export var accent_color: Color = Color(0.8, 0.8, 0.85)
