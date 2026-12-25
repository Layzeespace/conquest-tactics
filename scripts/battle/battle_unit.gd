class_name BattleUnit
extends RefCounted
## A unit that exists in a battle: its base stats (UnitData) plus
## per-battle state (team, position, current HP, has it acted this turn).

enum Team { PLAYER, ENEMY }

var data: UnitData
var team: Team
var cell: Vector2i
var hp: int
var has_acted: bool = false


func _init(p_data: UnitData, p_team: Team, p_cell: Vector2i) -> void:
	data = p_data
	team = p_team
	cell = p_cell
	hp = p_data.max_hp


func is_alive() -> bool:
	return hp > 0
