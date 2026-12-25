class_name BattleGrid
extends RefCounted
## The rules of a battle, kept separate from how it looks:
## terrain lookup, movement range, attack range, damage.

const DIRS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

var size: Vector2i
var terrain: Array[TerrainData] = []
var units: Array[BattleUnit] = []


func _init(p_size: Vector2i) -> void:
	size = p_size
	terrain.resize(size.x * size.y)


static func manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < size.x and c.y < size.y


func get_terrain(c: Vector2i) -> TerrainData:
	return terrain[c.y * size.x + c.x]


func set_terrain(c: Vector2i, t: TerrainData) -> void:
	terrain[c.y * size.x + c.x] = t


func unit_at(c: Vector2i) -> BattleUnit:
	for u in units:
		if u.is_alive() and u.cell == c:
			return u
	return null


func remove_dead() -> void:
	units.assign(units.filter(func(u: BattleUnit) -> bool: return u.is_alive()))


func count_team(team: BattleUnit.Team) -> int:
	var n := 0
	for u in units:
		if u.is_alive() and u.team == team:
			n += 1
	return n


## Returns {cell: movement_cost} for every cell the unit can END its move on.
## Units can walk through friends but not through enemies.
func reachable_cells(unit: BattleUnit) -> Dictionary:
	var costs: Dictionary = {unit.cell: 0}
	var frontier: Array[Vector2i] = [unit.cell]
	while not frontier.is_empty():
		# Dijkstra: always expand the cheapest cell (grids are small).
		var best_i := 0
		for i in frontier.size():
			if costs[frontier[i]] < costs[frontier[best_i]]:
				best_i = i
		var current: Vector2i = frontier.pop_at(best_i)
		for d in DIRS:
			var n: Vector2i = current + d
			if not in_bounds(n):
				continue
			var t := get_terrain(n)
			if not t.passable:
				continue
			var blocker := unit_at(n)
			if blocker != null and blocker.team != unit.team:
				continue
			var new_cost: int = int(costs[current]) + t.move_cost
			if new_cost > unit.data.move:
				continue
			if not costs.has(n) or new_cost < int(costs[n]):
				costs[n] = new_cost
				frontier.append(n)
	# You can pass through friends, but not stop on them.
	for key in costs.keys():
		var other := unit_at(key)
		if other != null and other != unit:
			costs.erase(key)
	return costs


func cells_in_range(origin: Vector2i, min_r: int, max_r: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for dx in range(-max_r, max_r + 1):
		for dy in range(-max_r, max_r + 1):
			var dist := absi(dx) + absi(dy)
			if dist < min_r or dist > max_r:
				continue
			var c := origin + Vector2i(dx, dy)
			if in_bounds(c):
				result.append(c)
	return result


## Enemies the unit could attack if it were standing on `from_cell`.
func targets_from(from_cell: Vector2i, unit: BattleUnit) -> Array[BattleUnit]:
	var result: Array[BattleUnit] = []
	for c in cells_in_range(from_cell, unit.data.min_range, unit.data.max_range):
		var other := unit_at(c)
		if other != null and other.team != unit.team:
			result.append(other)
	return result


func calc_damage(attacker: BattleUnit, defender: BattleUnit) -> int:
	var armor := defender.data.defense + get_terrain(defender.cell).defense_bonus
	return maxi(0, attacker.data.attack - armor)


## Attacker hits; if the defender survives and the attacker is in the
## defender's range, the defender counterattacks. Returns a log line.
func resolve_attack(attacker: BattleUnit, defender: BattleUnit) -> String:
	var dmg := calc_damage(attacker, defender)
	defender.hp = maxi(0, defender.hp - dmg)
	var msg := "%s hits %s for %d." % [attacker.data.display_name, defender.data.display_name, dmg]
	if not defender.is_alive():
		return msg + " %s is defeated!" % defender.data.display_name
	var dist := manhattan(attacker.cell, defender.cell)
	if dist >= defender.data.min_range and dist <= defender.data.max_range:
		var counter := calc_damage(defender, attacker)
		attacker.hp = maxi(0, attacker.hp - counter)
		msg += " Counter: %d." % counter
		if not attacker.is_alive():
			msg += " %s is defeated!" % attacker.data.display_name
	return msg
