class_name ItemInstance
extends RefCounted
## One concrete item in a unit's inventory: the shared ItemData plus its own remaining uses.

var data: ItemData
var uses: int


func _init(p_data: ItemData, p_uses: int = -1) -> void:
	data = p_data
	uses = p_data.max_uses if p_uses < 0 else p_uses


func is_weapon() -> bool:
	return data is WeaponData


func weapon() -> WeaponData:
	return data as WeaponData


func label() -> String:
	return "%s  %d/%d" % [data.display_name, uses, data.max_uses]
