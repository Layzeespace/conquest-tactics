class_name BattleGrid
extends RefCounted
## The rules of a battle, kept separate from how it looks.
## A 2D grid where every tile also has an elevation level.

const DIRS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

## World units per elevation level, and thickness of a level-0 tile.
const HEIGHT_STEP := 0.5
const BASE_HEIGHT := 0.5

const TERRAIN_PATHS := {
	".": "res://data/terrain/plains.tres",
	"f": "res://data/terrain/forest.tres",
	"m": "res://data/terrain/mountain.tres",
	"~": "res://data/terrain/water.tres",
}

var size: Vector2i
var terrain: Array[TerrainData] = []
var heights: PackedInt32Array = PackedInt32Array()
var units: Array[BattleUnit] = []
## Cells blocked by solid props (trees, rocks...). Vector2i -> true
var blocked: Dictionary = {}


func _init(p_size: Vector2i) -> void:
	size = p_size
	terrain.resize(size.x * size.y)
	heights.resize(size.x * size.y)


static func from_map(map: BattleMapData) -> BattleGrid:
	var rows := map.terrain_rows
	var g := BattleGrid.new(Vector2i(rows[0].length(), rows.size()))
	var lookup: Dictionary = {}
	for ch in TERRAIN_PATHS:
		lookup[ch] = load(TERRAIN_PATHS[ch])
	for y in rows.size():
		for x in rows[y].length():
			var c := Vector2i(x, y)
			g.set_terrain(c, lookup[rows[y][x]])
			g.set_height(c, int(map.height_rows[y][x]))
	return g


static func manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < size.x and c.y < size.y


func get_terrain(c: Vector2i) -> TerrainData:
	return terrain[c.y * size.x + c.x]


func set_terrain(c: Vector2i, t: TerrainData) -> void:
	terrain[c.y * size.x + c.x] = t


func get_height(c: Vector2i) -> int:
	return heights[c.y * size.x + c.x]


func set_height(c: Vector2i, h: int) -> void:
	heights[c.y * size.x + c.x] = h


## Y coordinate (world space) of the walkable surface of a tile.
func surface_y(c: Vector2i) -> float:
	var y := BASE_HEIGHT + get_height(c) * HEIGHT_STEP
	if not get_terrain(c).passable:
		y -= 0.2  # water sits a little lower than land
	return y


## World position of the middle of a tile's surface. Grid (x, y) -> world (x, z).
func cell_to_world(c: Vector2i) -> Vector3:
	return Vector3(c.x + 0.5, surface_y(c), c.y + 0.5)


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


## Can `unit` walk from one tile onto the adjacent tile (ignoring other units)?
func can_step(from: Vector2i, to: Vector2i, unit: BattleUnit) -> bool:
	if not in_bounds(to) or blocked.has(to):
		return false
	if not get_terrain(to).passable:
		return false
	return absi(get_height(to) - get_height(from)) <= unit.data.jump


## Dijkstra over movement cost. Returns {"costs": {cell: cost}, "prev": {cell: cell}}.
func _search(unit: BattleUnit) -> Dictionary:
	var costs: Dictionary = {unit.cell: 0}
	var prev: Dictionary = {}
	var frontier: Array[Vector2i] = [unit.cell]
	while not frontier.is_empty():
		var best_i := 0
		for i in frontier.size():
			if costs[frontier[i]] < costs[frontier[best_i]]:
				best_i = i
		var current: Vector2i = frontier.pop_at(best_i)
		for d in DIRS:
			var n: Vector2i = current + d
			if not can_step(current, n, unit):
				continue
			var blocker := unit_at(n)
			if blocker != null and blocker.team != unit.team:
				continue
			var new_cost: int = int(costs[current]) + get_terrain(n).move_cost
			if new_cost > unit.data.move:
				continue
			if not costs.has(n) or new_cost < int(costs[n]):
				costs[n] = new_cost
				prev[n] = current
				frontier.append(n)
	return {"costs": costs, "prev": prev}


## {cell: cost} for every cell the unit can END its move on.
## Units walk through friends but not enemies, and can't stop on a friend.
func reachable_cells(unit: BattleUnit) -> Dictionary:
	var costs: Dictionary = _search(unit)["costs"]
	for key in costs.keys():
		var other := unit_at(key)
		if other != null and other != unit:
			costs.erase(key)
	return costs


## Cells to walk through, excluding the start and including `dest`. Empty if unreachable.
func path_to(unit: BattleUnit, dest: Vector2i) -> Array[Vector2i]:
	var prev: Dictionary = _search(unit)["prev"]
	var path: Array[Vector2i] = []
	if dest == unit.cell or not prev.has(dest):
		return path
	var cur := dest
	while cur != unit.cell:
		path.push_front(cur)
		cur = prev[cur]
	return path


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


## Damage = attack - (defense + terrain bonus) + high-ground modifier (+/-1 per level, max +/-2).
func calc_damage(attacker: BattleUnit, defender: BattleUnit) -> int:
	var armor := defender.data.defense + get_terrain(defender.cell).defense_bonus
	var high_ground := clampi(get_height(attacker.cell) - get_height(defender.cell), -2, 2)
	return maxi(0, attacker.data.attack - armor + high_ground)


func can_counter(attacker: BattleUnit, defender: BattleUnit) -> bool:
	var dist := manhattan(attacker.cell, defender.cell)
	return dist >= defender.data.min_range and dist <= defender.data.max_range


## Attacker hits; if the defender survives and can reach the attacker, it counterattacks.
func resolve_attack(attacker: BattleUnit, defender: BattleUnit) -> String:
	var dmg := calc_damage(attacker, defender)
	defender.hp = maxi(0, defender.hp - dmg)
	var msg := "%s hits %s for %d." % [attacker.data.display_name, defender.data.display_name, dmg]
	if not defender.is_alive():
		return msg + " %s is defeated!" % defender.data.display_name
	if can_counter(attacker, defender):
		var counter := calc_damage(defender, attacker)
		attacker.hp = maxi(0, attacker.hp - counter)
		msg += " Counter: %d." % counter
		if not attacker.is_alive():
			msg += " %s is defeated!" % attacker.data.display_name
	return msg
