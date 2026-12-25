class_name BattleGrid
extends RefCounted
## The rules of a battle, kept separate from how it looks.
## A 2D grid where every tile also has an elevation level.
##
## ELEVATION RULE: units cannot climb. Two neighbouring tiles of different heights
## are only connected through a RAMP. A ramp tile sits at the lower height, rises by one
## level in its "up" direction, and can only be entered or left along that axis.

const DIRS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

## World units per elevation level, and thickness of a level-0 tile.
const HEIGHT_STEP := 0.5
const BASE_HEIGHT := 0.5

## Map characters. < > ^ v are ramps; the arrow points UP the slope (toward the higher side).
const TERRAIN_PATHS := {
	".": "res://data/terrain/plains.tres",
	"f": "res://data/terrain/forest.tres",
	"m": "res://data/terrain/mountain.tres",
	"~": "res://data/terrain/water.tres",
	"<": "res://data/terrain/ramp.tres",
	">": "res://data/terrain/ramp.tres",
	"^": "res://data/terrain/ramp.tres",
	"v": "res://data/terrain/ramp.tres",
}
const RAMP_DIRS := {
	"<": Vector2i(-1, 0),
	">": Vector2i(1, 0),
	"^": Vector2i(0, -1),
	"v": Vector2i(0, 1),
}

var size: Vector2i
var terrain: Array[TerrainData] = []
var heights: PackedInt32Array = PackedInt32Array()
var units: Array[BattleUnit] = []
## Cells blocked by solid props (trees, rocks...). Vector2i -> true
var blocked: Dictionary = {}
## Ramp cells. Vector2i -> Vector2i (grid direction that leads UP the slope)
var ramp_dir: Dictionary = {}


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
			var ch := rows[y][x]
			g.set_terrain(c, lookup[ch])
			g.set_height(c, int(map.height_rows[y][x]))
			if RAMP_DIRS.has(ch):
				g.ramp_dir[c] = RAMP_DIRS[ch]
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


func is_ramp(c: Vector2i) -> bool:
	return ramp_dir.has(c)


# ---------------------------------------------------------------- geometry

## Top of the solid column under a tile (the low end of a ramp).
func base_y(c: Vector2i) -> float:
	return BASE_HEIGHT + get_height(c) * HEIGHT_STEP


## Where a unit's feet go: the middle of the walkable surface.
func surface_y(c: Vector2i) -> float:
	var y := base_y(c)
	if is_ramp(c):
		y += HEIGHT_STEP * 0.5
	if not get_terrain(c).passable:
		y -= 0.2  # water sits a little lower than land
	return y


## Highest point of the tile (used for mouse picking).
func top_y(c: Vector2i) -> float:
	return base_y(c) + (HEIGHT_STEP if is_ramp(c) else 0.0)


func surface_normal(c: Vector2i) -> Vector3:
	if not is_ramp(c):
		return Vector3.UP
	var u: Vector2i = ramp_dir[c]
	return Vector3(-HEIGHT_STEP * u.x, 1.0, -HEIGHT_STEP * u.y).normalized()


## World position of the middle of a tile's surface. Grid (x, y) -> world (x, z).
func cell_to_world(c: Vector2i) -> Vector3:
	return Vector3(c.x + 0.5, surface_y(c), c.y + 0.5)


# ---------------------------------------------------------------- units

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


# ---------------------------------------------------------------- movement

## Can anyone walk from `from` onto the ADJACENT tile `to`? (Terrain only; units are ignored.)
## Equal heights always connect. Different heights connect only through a ramp, along the
## ramp's axis, and only if the ramp's high end really is one level up.
func can_step(from: Vector2i, to: Vector2i) -> bool:
	if not in_bounds(from) or not in_bounds(to) or blocked.has(to) or not get_terrain(to).passable:
		return false
	var d := to - from
	var dh := get_height(to) - get_height(from)
	var on_ramp := is_ramp(from)
	var onto_ramp := is_ramp(to)
	if not on_ramp and not onto_ramp:
		return dh == 0
	if on_ramp:
		var u: Vector2i = ramp_dir[from]
		if d == u and dh != 1:
			return false
		elif d == -u and dh != 0:
			return false
		elif d != u and d != -u:
			return false
	if onto_ramp:
		var u2: Vector2i = ramp_dir[to]
		if d == u2 and dh != 0:        # walking up the slope from its low side
			return false
		elif d == -u2 and dh != -1:    # walking down the slope from its high side
			return false
		elif d != u2 and d != -u2:
			return false
	return true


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
			if not can_step(current, n):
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


## Steps needed to walk from every cell to the nearest of `goals`, following the real
## terrain rules (ramps, water, props) but ignoring units. Used by the enemy AI.
func distance_map(goals: Array[Vector2i]) -> Dictionary:
	var dist: Dictionary = {}
	var queue: Array[Vector2i] = []
	for g in goals:
		dist[g] = 0
		queue.append(g)
	var head := 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		for d in DIRS:
			var n: Vector2i = c + d
			if dist.has(n):
				continue
			if can_step(n, c):  # n -> c must be a legal step
				dist[n] = int(dist[c]) + 1
				queue.append(n)
	return dist


# ---------------------------------------------------------------- attack range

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


## Enemies `unit` could hit with `weapon` if it were standing on `from_cell`.
func targets_for(from_cell: Vector2i, unit: BattleUnit, weapon: WeaponData) -> Array[BattleUnit]:
	var result: Array[BattleUnit] = []
	if weapon == null:
		return result
	for c in cells_in_range(from_cell, weapon.min_range, weapon.max_range):
		var other := unit_at(c)
		if other != null and other.team != unit.team:
			result.append(other)
	return result
