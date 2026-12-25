class_name CombatStats
extends RefCounted
## What one side of a fight looks like: used for the forecast and the real thing.

var unit: BattleUnit
var weapon_item: ItemInstance
var weapon: WeaponData
var attack_speed: int = 0
var can_attack: bool = false   # has a weapon and the foe is within its range
var damage: int = 0
var hit: int = 0               # 0-100
var crit: int = 0              # 0-100
var strikes: int = 0           # 0 = cannot attack/counter, 2 = doubles


func expected_damage() -> float:
	return strikes * damage * (hit / 100.0) * (1.0 + 2.0 * crit / 100.0)
