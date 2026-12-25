class_name BattleUnit
extends RefCounted
## A unit that exists in a battle: its base stats (UnitData) plus per-battle
## state (team, position, HP, inventory, has it acted this turn).

enum Team { PLAYER, ENEMY }

const INVENTORY_SIZE := 5

var data: UnitData
var team: Team
var cell: Vector2i
var hp: int
var has_acted: bool = false
## Up to INVENTORY_SIZE items. The first weapon in the list is the equipped one.
var inventory: Array[ItemInstance] = []


func _init(p_data: UnitData, p_team: Team, p_cell: Vector2i) -> void:
	data = p_data
	team = p_team
	cell = p_cell
	hp = p_data.max_hp
	for item in p_data.starting_items:
		add_item(item)


func is_alive() -> bool:
	return hp > 0


## Returns false if the inventory is full.
func add_item(item: ItemData) -> bool:
	if inventory.size() >= INVENTORY_SIZE:
		return false
	inventory.append(ItemInstance.new(item))
	return true


func remove_item(inst: ItemInstance) -> void:
	inventory.erase(inst)


func equipped_weapon() -> ItemInstance:
	for inst in inventory:
		if inst.is_weapon():
			return inst
	return null


func equipped_weapon_data() -> WeaponData:
	var inst := equipped_weapon()
	if inst == null:
		return null
	return inst.weapon()


## Equip a weapon by moving it to the top of the inventory.
func equip(inst: ItemInstance) -> void:
	if inst.is_weapon() and inventory.has(inst):
		inventory.erase(inst)
		inventory.push_front(inst)


## Heals up to max HP; returns how much was actually restored.
func heal(amount: int) -> int:
	var before := hp
	hp = mini(data.max_hp, hp + amount)
	return hp - before
