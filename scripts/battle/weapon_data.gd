class_name WeaponData
extends ItemData
## A weapon. Fire Emblem-style stats:
##  might  - added to the wielder's Strength to get damage
##  hit    - base accuracy
##  crit   - base critical chance
##  weight - heavy weapons slow the wielder down unless Strength >= weight

@export var weapon_type: String = "Sword"
@export var might: int = 5
@export var hit: int = 85
@export var crit: int = 0
@export var weight: int = 5
@export var min_range: int = 1
@export var max_range: int = 1


func type_label() -> String:
	return weapon_type
