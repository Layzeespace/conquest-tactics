class_name UnitData
extends Resource
## Base stats for a unit type (Fire Emblem-style). Edit the .tres files in data/units/.
##  Strength - adds to weapon might for damage; also offsets weapon weight
##  Skill    - accuracy and critical chance
##  Speed    - avoid, and double attacks (4+ more Attack Speed than the foe)
##  Luck     - avoid, a bit of accuracy, resists enemy crits
##  Defense  - reduces damage taken

@export var display_name: String = "Soldier"
@export var max_hp: int = 20
@export var strength: int = 6
@export var skill: int = 5
@export var speed: int = 5
@export var luck: int = 3
@export var defense: int = 2
@export var move: int = 4
## Items the unit starts a battle with (max 5). The first weapon in the list is equipped.
@export var starting_items: Array[ItemData] = []
## Pixel-art sprite (16 pixels = 1 tile wide). Leave empty to use a generated placeholder.
@export var sprite: Texture2D
## Only used by the generated placeholder sprite.
@export var accent_color: Color = Color(0.8, 0.8, 0.85)
