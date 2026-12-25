class_name Combat
extends RefCounted
## Fire Emblem-style combat rules.
##
##  Damage       = Strength + weapon Might - foe Defense - terrain defense  (+/- high ground)
##  Attack Speed = Speed - max(0, weapon Weight - Strength)
##  Accuracy     = weapon Hit + Skill*2 + Luck/2
##  Avoid        = foe Attack Speed*2 + foe Luck + terrain avoid
##  Hit chance   = Accuracy - Avoid          (clamped 0-100, one 1-100 roll)
##  Crit chance  = weapon Crit + Skill/2 - foe Luck      crits deal triple damage
##  Doubling     = 4+ more Attack Speed than the foe -> a second attack
##  Attack order = attacker, counter, then the double attack (if any)
##  Every attack made (hit or miss) costs the weapon 1 use.

const DOUBLE_THRESHOLD := 4
const CRIT_MULTIPLIER := 3

var grid: BattleGrid
var rng := RandomNumberGenerator.new()


func _init(p_grid: BattleGrid) -> void:
	grid = p_grid
	rng.randomize()


static func attack_speed(unit: BattleUnit, weapon: WeaponData) -> int:
	var weight := weapon.weight if weapon != null else 0
	return unit.data.speed - maxi(0, weight - unit.data.strength)


## How `unit` would fare striking `foe` with the weapon it currently holds.
func strike_stats(unit: BattleUnit, foe: BattleUnit) -> CombatStats:
	var s := CombatStats.new()
	s.unit = unit
	s.weapon_item = unit.equipped_weapon()
	s.weapon = unit.equipped_weapon_data()
	s.attack_speed = attack_speed(unit, s.weapon)
	if s.weapon == null:
		return s
	var dist := BattleGrid.manhattan(unit.cell, foe.cell)
	s.can_attack = dist >= s.weapon.min_range and dist <= s.weapon.max_range
	var foe_terrain := grid.get_terrain(foe.cell)
	var armor := foe.data.defense + foe_terrain.defense_bonus
	var high_ground := clampi(grid.get_height(unit.cell) - grid.get_height(foe.cell), -2, 2)
	s.damage = maxi(0, unit.data.strength + s.weapon.might - armor + high_ground)
	var accuracy := s.weapon.hit + unit.data.skill * 2 + floori(unit.data.luck * 0.5)
	var avoid := attack_speed(foe, foe.equipped_weapon_data()) * 2 + foe.data.luck + foe_terrain.avoid_bonus
	s.hit = clampi(accuracy - avoid, 0, 100)
	s.crit = clampi(s.weapon.crit + floori(unit.data.skill * 0.5) - foe.data.luck, 0, 100)
	return s


## [attacker stats, defender stats] with the number of strikes each side gets.
func forecast(attacker: BattleUnit, defender: BattleUnit) -> Array[CombatStats]:
	var a := strike_stats(attacker, defender)
	var d := strike_stats(defender, attacker)
	a.strikes = 1 if a.can_attack else 0
	d.strikes = 1 if d.can_attack else 0
	if a.can_attack and a.attack_speed >= d.attack_speed + DOUBLE_THRESHOLD:
		a.strikes = 2
	elif d.can_attack and d.attack_speed >= a.attack_speed + DOUBLE_THRESHOLD:
		d.strikes = 2
	return [a, d]


## Plays the fight out for real (rolls dice, changes HP, wears weapons).
## Returns one event per strike: attacker, defender, hit, crit, damage, killed, broke.
func resolve(attacker: BattleUnit, defender: BattleUnit) -> Array[Dictionary]:
	var f := forecast(attacker, defender)
	var a := f[0]
	var d := f[1]
	var sequence: Array[CombatStats] = [a]
	if d.strikes > 0:
		sequence.append(d)
	if a.strikes > 1:
		sequence.append(a)
	if d.strikes > 1:
		sequence.append(d)
	var events: Array[Dictionary] = []
	for s in sequence:
		if not attacker.is_alive() or not defender.is_alive():
			break
		var foe := defender if s.unit == attacker else attacker
		var ev := _strike(s, foe)
		if not ev.is_empty():
			events.append(ev)
	return events


func _strike(s: CombatStats, foe: BattleUnit) -> Dictionary:
	if s.weapon_item == null or not s.unit.inventory.has(s.weapon_item):
		return {}  # the weapon broke earlier in this fight
	var landed := rng.randi() % 100 < s.hit
	var crit := landed and rng.randi() % 100 < s.crit
	var dmg := 0
	if landed:
		dmg = s.damage * (CRIT_MULTIPLIER if crit else 1)
		foe.hp = maxi(0, foe.hp - dmg)
	var broke := ""
	s.weapon_item.uses -= 1
	if s.weapon_item.uses <= 0:
		broke = s.weapon_item.data.display_name
		s.unit.remove_item(s.weapon_item)
	return {
		"attacker": s.unit, "defender": foe, "hit": landed, "crit": crit,
		"damage": dmg, "killed": not foe.is_alive(), "broke": broke,
		"defender_hp": foe.hp,  # HP right after THIS strike (for the animated HP bar)
	}
