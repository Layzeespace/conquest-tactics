class_name ConsumableData
extends ItemData
## A single-purpose item such as a potion.

@export var heal_amount: int = 10


func type_label() -> String:
	return "Consumable"
