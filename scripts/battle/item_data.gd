class_name ItemData
extends Resource
## Base class for anything that can sit in a unit's inventory.

@export var display_name: String = "Item"
@export_multiline var description: String = ""
## Uses a fresh copy of this item starts with.
@export var max_uses: int = 1


func type_label() -> String:
	return "Item"
