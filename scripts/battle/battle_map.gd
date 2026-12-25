extends Node2D
## Phase 1 battle prototype: grid, terrain, selectable units, movement,
## combat, a simple enemy AI and win/lose. Everything is drawn with
## placeholder shapes so we can judge the game feel before adding art.

const CELL := 64
const GRID_ORIGIN := Vector2(40, 60)

const PLAYER_COLOR := Color(0.25, 0.45, 0.95)
const ENEMY_COLOR := Color(0.85, 0.25, 0.25)

const TERRAIN_BY_CHAR := {
	".": preload("res://data/terrain/plains.tres"),
	"f": preload("res://data/terrain/forest.tres"),
	"m": preload("res://data/terrain/mountain.tres"),
	"~": preload("res://data/terrain/water.tres"),
}

# . plains   f forest   m mountain   ~ water
const MAP: Array[String] = [
	"..ff....mm..",
	".....f...m..",
	"...~~...f...",
	"...~~...ff..",
	"..........f.",
	".f...~......",
	".ff.........",
	"..........f.",
]

const KNIGHT := preload("res://data/units/knight.tres")
const ARCHER := preload("res://data/units/archer.tres")
const SOLDIER := preload("res://data/units/soldier.tres")
const BANDIT := preload("res://data/units/bandit.tres")
const HUNTER := preload("res://data/units/enemy_archer.tres")

enum State { PLAYER_IDLE, PLAYER_MOVE, PLAYER_TARGET, ENEMY_PHASE, GAME_OVER }

var grid: BattleGrid
var state: State = State.PLAYER_IDLE
var turn: int = 0
var selected: BattleUnit = null
var origin_cell: Vector2i
var move_cells: Dictionary = {}
var current_targets: Array[BattleUnit] = []
var hover: Vector2i = Vector2i(-1, -1)
var hud: Label
var log_lines := PackedStringArray()


func _ready() -> void:
	grid = BattleGrid.new(Vector2i(MAP[0].length(), MAP.size()))
	_load_map()
	_spawn_units()

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = GRID_ORIGIN + Vector2(grid.size.x * CELL + 30, 0)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_theme_font_size_override("font_size", 16)
	layer.add_child(hud)

	_start_player_phase()


# ---------------------------------------------------------------- setup

func _load_map() -> void:
	for y in MAP.size():
		var row: String = MAP[y]
		for x in row.length():
			grid.set_terrain(Vector2i(x, y), TERRAIN_BY_CHAR[row[x]])


func _spawn_units() -> void:
	var P := BattleUnit.Team.PLAYER
	var E := BattleUnit.Team.ENEMY
	grid.units.append(BattleUnit.new(KNIGHT, P, Vector2i(1, 3)))
	grid.units.append(BattleUnit.new(ARCHER, P, Vector2i(0, 4)))
	grid.units.append(BattleUnit.new(SOLDIER, P, Vector2i(1, 5)))
	grid.units.append(BattleUnit.new(BANDIT, E, Vector2i(10, 3)))
	grid.units.append(BattleUnit.new(BANDIT, E, Vector2i(10, 5)))
	grid.units.append(BattleUnit.new(HUNTER, E, Vector2i(11, 4)))


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		hover = _to_cell(get_local_mouse_position())
		_update_hud()
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_on_left_click(_to_cell(get_local_mouse_position()))
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_cancel()
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_ESCAPE:
				_cancel()
			KEY_SPACE:
				_wait()
			KEY_ENTER, KEY_KP_ENTER:
				if state == State.PLAYER_IDLE or state == State.PLAYER_MOVE:
					_deselect()
					_end_player_phase()
			KEY_R:
				get_tree().reload_current_scene()


func _to_cell(p: Vector2) -> Vector2i:
	return Vector2i(((p - GRID_ORIGIN) / CELL).floor())


func _on_left_click(cell: Vector2i) -> void:
	if not grid.in_bounds(cell):
		return
	var clicked := grid.unit_at(cell)
	match state:
		State.PLAYER_IDLE:
			if _is_ready_player(clicked):
				_select(clicked)
		State.PLAYER_MOVE:
			if move_cells.has(cell):
				_move_selected(cell)
			elif _is_ready_player(clicked) and clicked != selected:
				_select(clicked)
			else:
				_deselect()
		State.PLAYER_TARGET:
			if clicked != null and clicked in current_targets:
				_attack(clicked)
	queue_redraw()
	_update_hud()


func _is_ready_player(u: BattleUnit) -> bool:
	return u != null and u.team == BattleUnit.Team.PLAYER and not u.has_acted


# ---------------------------------------------------------------- player actions

func _select(u: BattleUnit) -> void:
	selected = u
	origin_cell = u.cell
	move_cells = grid.reachable_cells(u)
	current_targets.clear()
	state = State.PLAYER_MOVE


func _deselect() -> void:
	selected = null
	move_cells.clear()
	current_targets.clear()
	state = State.PLAYER_IDLE


func _move_selected(cell: Vector2i) -> void:
	selected.cell = cell
	move_cells.clear()
	current_targets = grid.targets_from(cell, selected)
	if current_targets.is_empty():
		_finish_unit()
	else:
		state = State.PLAYER_TARGET


func _attack(target: BattleUnit) -> void:
	_log(grid.resolve_attack(selected, target))
	_finish_unit()


func _wait() -> void:
	if state == State.PLAYER_MOVE:
		_move_selected(selected.cell)
	elif state == State.PLAYER_TARGET:
		_finish_unit()
	queue_redraw()
	_update_hud()


func _cancel() -> void:
	if state == State.PLAYER_MOVE:
		_deselect()
	elif state == State.PLAYER_TARGET:
		# Undo the move and go back to choosing where to move.
		var u := selected
		u.cell = origin_cell
		_select(u)
	queue_redraw()
	_update_hud()


func _finish_unit() -> void:
	if selected != null:
		selected.has_acted = true
	_deselect()
	grid.remove_dead()
	if not _check_game_over():
		var any_left := false
		for u in grid.units:
			if u.team == BattleUnit.Team.PLAYER and not u.has_acted:
				any_left = true
		if not any_left:
			_end_player_phase()
	queue_redraw()
	_update_hud()


# ---------------------------------------------------------------- turn flow

func _start_player_phase() -> void:
	turn += 1
	for u in grid.units:
		if u.team == BattleUnit.Team.PLAYER:
			u.has_acted = false
	state = State.PLAYER_IDLE
	_log("-- Turn %d: your phase --" % turn)
	queue_redraw()
	_update_hud()


func _end_player_phase() -> void:
	_run_enemy_phase()


func _run_enemy_phase() -> void:
	state = State.ENEMY_PHASE
	_log("-- Enemy phase --")
	_update_hud()
	queue_redraw()
	var enemies: Array[BattleUnit] = []
	for u in grid.units:
		if u.team == BattleUnit.Team.ENEMY:
			enemies.append(u)
	for e in enemies:
		await get_tree().create_timer(0.45).timeout
		if not is_inside_tree() or state == State.GAME_OVER:
			return
		if e.is_alive():
			_enemy_act(e)
			queue_redraw()
			_update_hud()
	await get_tree().create_timer(0.45).timeout
	if is_inside_tree() and state != State.GAME_OVER:
		_start_player_phase()


func _check_game_over() -> bool:
	if grid.count_team(BattleUnit.Team.ENEMY) == 0:
		state = State.GAME_OVER
		_log("VICTORY! Press R to restart.")
		return true
	if grid.count_team(BattleUnit.Team.PLAYER) == 0:
		state = State.GAME_OVER
		_log("DEFEAT... Press R to restart.")
		return true
	return false


# ---------------------------------------------------------------- enemy AI

func _enemy_act(e: BattleUnit) -> void:
	var reach := grid.reachable_cells(e)
	var best_cell := e.cell
	var best_target: BattleUnit = null
	var best_score := -INF

	# 1) Prefer a cell from which we can attack: kills first, then damage,
	#    then good defensive terrain.
	for key in reach.keys():
		var c: Vector2i = key
		for t in grid.targets_from(c, e):
			var dmg := grid.calc_damage(e, t)
			var score := float(dmg) + grid.get_terrain(c).defense_bonus * 0.5 - float(reach[c]) * 0.01
			if dmg >= t.hp:
				score += 100.0
			if score > best_score:
				best_score = score
				best_cell = c
				best_target = t

	# 2) Otherwise advance toward the nearest player unit.
	if best_target == null:
		var goal := _nearest_player_cell(e)
		var best_d := 1000000
		for key in reach.keys():
			var c: Vector2i = key
			var d := BattleGrid.manhattan(c, goal)
			if d < best_d:
				best_d = d
				best_cell = c

	e.cell = best_cell
	if best_target != null:
		_log(grid.resolve_attack(e, best_target))
		grid.remove_dead()
		_check_game_over()


func _nearest_player_cell(e: BattleUnit) -> Vector2i:
	var goal := e.cell
	var best_d := 1000000
	for u in grid.units:
		if u.team == BattleUnit.Team.PLAYER and u.is_alive():
			var d := BattleGrid.manhattan(e.cell, u.cell)
			if d < best_d:
				best_d = d
				goal = u.cell
	return goal


# ---------------------------------------------------------------- HUD

func _log(msg: String) -> void:
	log_lines.append(msg)
	while log_lines.size() > 9:
		log_lines.remove_at(0)


func _phase_name() -> String:
	match state:
		State.PLAYER_IDLE:
			return "Your phase: pick a unit"
		State.PLAYER_MOVE:
			return "Choose where to move"
		State.PLAYER_TARGET:
			return "Choose a target (Space to wait)"
		State.ENEMY_PHASE:
			return "Enemy phase"
	return "Game over"


func _update_hud() -> void:
	if hud == null:
		return
	var lines := PackedStringArray()
	lines.append("Turn %d - %s" % [turn, _phase_name()])
	lines.append("")
	lines.append("Left click: select / move / attack")
	lines.append("Right click or Esc: cancel")
	lines.append("Space: wait    Enter: end turn    R: restart")
	lines.append("")
	if grid.in_bounds(hover):
		var t := grid.get_terrain(hover)
		lines.append("%s  (move cost %d, defense +%d)" % [t.display_name, t.move_cost, t.defense_bonus])
		var u := grid.unit_at(hover)
		if u != null:
			var d := u.data
			lines.append("%s  HP %d/%d  ATK %d  DEF %d  MOV %d  RNG %d-%d" % [
				d.display_name, u.hp, d.max_hp, d.attack, d.defense, d.move, d.min_range, d.max_range])
	lines.append("")
	lines.append_array(log_lines)
	hud.text = "\n".join(lines)


# ---------------------------------------------------------------- drawing

func _cell_rect(c: Vector2i) -> Rect2:
	return Rect2(GRID_ORIGIN + Vector2(c) * CELL, Vector2(CELL, CELL))


func _draw() -> void:
	if grid == null:
		return
	for y in grid.size.y:
		for x in grid.size.x:
			var r := _cell_rect(Vector2i(x, y))
			draw_rect(r, grid.get_terrain(Vector2i(x, y)).color)
			draw_rect(r, Color(0, 0, 0, 0.25), false, 1.0)

	for key in move_cells.keys():
		draw_rect(_cell_rect(key), Color(0.2, 0.5, 1.0, 0.45))
	for t in current_targets:
		draw_rect(_cell_rect(t.cell), Color(1.0, 0.2, 0.2, 0.5))

	if grid.in_bounds(hover):
		draw_rect(_cell_rect(hover), Color(1, 1, 1, 0.9), false, 2.0)

	for u in grid.units:
		if u.is_alive():
			_draw_unit(u)


func _draw_unit(u: BattleUnit) -> void:
	var rect := _cell_rect(u.cell)
	var center := rect.get_center()
	var col := PLAYER_COLOR if u.team == BattleUnit.Team.PLAYER else ENEMY_COLOR
	if u.has_acted and u.team == BattleUnit.Team.PLAYER:
		col = col.darkened(0.5)
	draw_circle(center, 22.0, col)
	if u == selected:
		draw_arc(center, 25.0, 0.0, TAU, 32, Color.YELLOW, 3.0)
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(center.x - 20, center.y + 8), u.data.display_name.left(1),
		HORIZONTAL_ALIGNMENT_CENTER, 40.0, 24, Color.WHITE)
	# HP bar
	var bar := Rect2(rect.position + Vector2(8, CELL - 9), Vector2(CELL - 16, 5))
	draw_rect(bar, Color(0, 0, 0, 0.7))
	var frac := float(u.hp) / float(u.data.max_hp)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), Color(0.3, 0.9, 0.3))
