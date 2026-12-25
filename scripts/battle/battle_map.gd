extends Node3D
## 3D battle: a 2D grid with elevations. Tiles are 3D columns, units are
## screen-facing pixel sprites, props can be 3D models (e.g. from Blockbench).
## Play with mouse + keyboard or a gamepad (DualSense).

const MAP_DATA := preload("res://data/maps/skirmish_01.tres")

const KNIGHT := preload("res://data/units/knight.tres")
const ARCHER := preload("res://data/units/archer.tres")
const SOLDIER := preload("res://data/units/soldier.tres")
const BANDIT := preload("res://data/units/bandit.tres")
const HUNTER := preload("res://data/units/enemy_archer.tres")

const PLAYER_COLOR := Color(0.25, 0.45, 0.95)
const ENEMY_COLOR := Color(0.85, 0.25, 0.25)

## Props standing on tiles. "model" is optional: if that file exists (for example a
## .glb exported from Blockbench) it is used, otherwise a placeholder is built from boxes.
## Optional keys: "scale" (float), "yaw" (degrees), "blocks" (bool, default true).
const PROPS := [
	{"cell": Vector2i(2, 1), "kind": "tree", "model": "res://assets/models/tree.glb"},
	{"cell": Vector2i(6, 2), "kind": "tree", "model": "res://assets/models/tree.glb"},
	{"cell": Vector2i(9, 6), "kind": "tree", "model": "res://assets/models/tree.glb"},
	{"cell": Vector2i(5, 3), "kind": "rock", "model": "res://assets/models/rock.glb"},
]

enum State { PLAYER_IDLE, PLAYER_MOVE, PLAYER_TARGET, ANIMATING, ENEMY_PHASE, GAME_OVER }

const REPEAT_FIRST := 0.28
const REPEAT_NEXT := 0.11

var grid: BattleGrid
var cam: BattleCamera
var views: Dictionary = {}  # BattleUnit -> UnitView

var state: State = State.PLAYER_IDLE
var turn: int = 0
var selected: BattleUnit = null
var origin_cell: Vector2i
var move_cells: Dictionary = {}
var current_targets: Array[BattleUnit] = []
var cursor_cell: Vector2i = Vector2i.ZERO
var using_gamepad: bool = false

var _units_root: Node3D
var _highlights: Dictionary = {}  # Vector2i -> MeshInstance3D
var _mat_move: StandardMaterial3D
var _mat_target: StandardMaterial3D
var _cursor_node: MeshInstance3D
var _held_dir: Vector2i = Vector2i.ZERO
var _repeat_timer: float = 0.0
var _end_armed_at: int = -100000

var _hud_info: Label
var _hud_log: Label
var _hud_hint: Label
var _log_lines := PackedStringArray()


func _ready() -> void:
	InputSetup.ensure_actions()
	grid = BattleGrid.from_map(MAP_DATA)
	_build_environment()
	_build_tiles()
	_build_props()
	_build_overlays()
	_units_root = Node3D.new()
	_units_root.name = "Units"
	add_child(_units_root)
	_spawn_units()

	cam = BattleCamera.new()
	add_child(cam)
	_build_hud()

	Input.joy_connection_changed.connect(_on_joy_changed)
	for id in Input.get_connected_joypads():
		_log("Controller: %s" % Input.get_joy_name(id))

	for u in grid.units:
		if u.team == BattleUnit.Team.PLAYER:
			cursor_cell = u.cell
			break
	cam.snap_to(_focus_point())
	_start_player_phase()


# ================================================================ scene building

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.11, 0.13, 0.19)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.8, 0.9)
	env.ambient_light_energy = 0.45
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)


func _build_tiles() -> void:
	var root := Node3D.new()
	root.name = "Tiles"
	add_child(root)
	var top_tex := PixelArt.tile_top_texture()
	var side_mats: Dictionary = {}  # TerrainData -> material
	var top_mats: Dictionary = {}   # TerrainData -> [material A, material B]
	for y in grid.size.y:
		for x in grid.size.x:
			var c := Vector2i(x, y)
			var t := grid.get_terrain(c)
			if not side_mats.has(t):
				var sm := StandardMaterial3D.new()
				sm.albedo_color = t.color.darkened(0.35)
				sm.roughness = 1.0
				side_mats[t] = sm
				var pair := []
				for shade in [1.0, 0.94]:
					var tm := StandardMaterial3D.new()
					tm.albedo_color = t.color * shade
					tm.albedo_color.a = 1.0
					tm.albedo_texture = top_tex
					tm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
					tm.roughness = 1.0
					pair.append(tm)
				top_mats[t] = pair

			var top_y := grid.surface_y(c)
			var body := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(1, top_y, 1)
			body.mesh = box
			body.material_override = side_mats[t]
			body.position = Vector3(x + 0.5, top_y * 0.5, y + 0.5)
			root.add_child(body)

			var top := MeshInstance3D.new()
			var plane := PlaneMesh.new()
			plane.size = Vector2(1, 1)
			top.mesh = plane
			top.material_override = top_mats[t][(x + y) % 2]
			top.position = Vector3(x + 0.5, top_y + 0.002, y + 0.5)
			root.add_child(top)


func _build_props() -> void:
	var root := Node3D.new()
	root.name = "Props"
	add_child(root)
	for p in PROPS:
		var c: Vector2i = p["cell"]
		var node := _make_prop(p)
		node.position = grid.cell_to_world(c)
		node.rotation_degrees.y = float(p.get("yaw", 0.0))
		node.scale = Vector3.ONE * float(p.get("scale", 1.0))
		root.add_child(node)
		if p.get("blocks", true):
			grid.blocked[c] = true


func _make_prop(p: Dictionary) -> Node3D:
	var model: String = p.get("model", "")
	if model != "" and ResourceLoader.exists(model):
		var scene := load(model) as PackedScene
		if scene != null:
			var inst := scene.instantiate() as Node3D
			if inst != null:
				PixelArt.apply_nearest(inst)
				return inst
	return PixelArt.placeholder_prop(String(p.get("kind", "rock")))


func _overlay_material(tex: Texture2D, color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = tex
	m.albedo_color = color
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _make_flat_quad(mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1, 1)
	mi.mesh = plane
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _build_overlays() -> void:
	var root := Node3D.new()
	root.name = "Overlays"
	add_child(root)
	var tex := PixelArt.overlay_texture()
	_mat_move = _overlay_material(tex, Color(0.25, 0.55, 1.0, 0.7))
	_mat_target = _overlay_material(tex, Color(1.0, 0.25, 0.25, 0.75))
	for y in grid.size.y:
		for x in grid.size.x:
			var c := Vector2i(x, y)
			var q := _make_flat_quad(_mat_move)
			q.position = grid.cell_to_world(c) + Vector3(0, 0.02, 0)
			q.visible = false
			root.add_child(q)
			_highlights[c] = q
	_cursor_node = _make_flat_quad(_overlay_material(PixelArt.cursor_texture(), Color(1.0, 0.95, 0.4, 1.0)))
	root.add_child(_cursor_node)


func _spawn_units() -> void:
	var p := BattleUnit.Team.PLAYER
	var e := BattleUnit.Team.ENEMY
	_spawn(KNIGHT, p, Vector2i(1, 3))
	_spawn(ARCHER, p, Vector2i(0, 4))
	_spawn(SOLDIER, p, Vector2i(1, 5))
	_spawn(BANDIT, e, Vector2i(10, 3))
	_spawn(BANDIT, e, Vector2i(10, 5))
	_spawn(HUNTER, e, Vector2i(11, 4))


func _spawn(data: UnitData, team: BattleUnit.Team, cell: Vector2i) -> void:
	var u := BattleUnit.new(data, team, cell)
	grid.units.append(u)
	var v := UnitView.new()
	_units_root.add_child(v)
	v.setup(u, PLAYER_COLOR if team == BattleUnit.Team.PLAYER else ENEMY_COLOR)
	v.position = grid.cell_to_world(cell)
	views[u] = v


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 16)
	layer.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(vbox)

	_hud_info = _make_label()
	vbox.add_child(_hud_info)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(spacer)

	var bottom := HBoxContainer.new()
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(bottom)
	_hud_log = _make_label()
	_hud_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(_hud_log)
	_hud_hint = _make_label()
	_hud_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bottom.add_child(_hud_hint)


func _make_label() -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_constant_override("outline_size", 5)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	return l


# ================================================================ input

func _unhandled_input(event: InputEvent) -> void:
	_track_device(event)

	if event is InputEventMouseMotion:
		var c := _pick_cell((event as InputEventMouseMotion).position)
		if grid.in_bounds(c) and c != cursor_cell:
			_set_cursor(c)
		return
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				var c := _pick_cell(mb.position)
				if grid.in_bounds(c):
					_set_cursor(c)
					_on_confirm(c)
			MOUSE_BUTTON_RIGHT:
				_cancel()
			MOUSE_BUTTON_WHEEL_UP:
				cam.zoom_by(-1.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				cam.zoom_by(1.0)
		return

	if event.is_action_pressed("confirm"):
		_on_confirm(cursor_cell)
	elif event.is_action_pressed("cancel"):
		_cancel()
	elif event.is_action_pressed("wait"):
		_wait()
	elif event.is_action_pressed("cycle_unit"):
		_cycle()
	elif event.is_action_pressed("rotate_left"):
		cam.rotate_view(-1)
	elif event.is_action_pressed("rotate_right"):
		cam.rotate_view(1)
	elif event.is_action_pressed("end_turn"):
		_try_end_turn()
	elif event.is_action_pressed("restart"):
		get_tree().reload_current_scene()


func _track_device(event: InputEvent) -> void:
	var pad := event is InputEventJoypadButton
	if event is InputEventJoypadMotion:
		pad = absf((event as InputEventJoypadMotion).axis_value) > 0.5
	var kb := event is InputEventKey or event is InputEventMouseButton
	if event is InputEventMouseMotion:
		kb = (event as InputEventMouseMotion).relative.length() > 2.0
	if pad and not using_gamepad:
		using_gamepad = true
		_update_hud()
	elif kb and using_gamepad:
		using_gamepad = false
		_update_hud()


func _process(delta: float) -> void:
	cam.focus = _focus_point()
	var zoom := Input.get_action_strength("zoom_out") - Input.get_action_strength("zoom_in")
	if zoom != 0.0:
		cam.zoom_by(zoom * 8.0 * delta)
	var s := 1.0 + 0.05 * sin(Time.get_ticks_msec() * 0.008)
	_cursor_node.scale = Vector3(s, 1.0, s)

	# Held direction -> repeated cursor steps (d-pad, stick, WASD, arrows).
	var h := Input.get_action_strength("cursor_right") - Input.get_action_strength("cursor_left")
	var v := Input.get_action_strength("cursor_down") - Input.get_action_strength("cursor_up")
	var d := Vector2i.ZERO
	if absf(h) > 0.0 and absf(h) >= absf(v):
		d = Vector2i(int(signf(h)), 0)
	elif absf(v) > 0.0:
		d = Vector2i(0, int(signf(v)))
	if d == Vector2i.ZERO:
		_held_dir = Vector2i.ZERO
		return
	if d != _held_dir:
		_held_dir = d
		_repeat_timer = REPEAT_FIRST
		_move_cursor(d)
	else:
		_repeat_timer -= delta
		if _repeat_timer <= 0.0:
			_repeat_timer = REPEAT_NEXT
			_move_cursor(d)


## Camera target: follows the cursor, but is pulled toward the map centre
## so we don't stare at empty space near the edges.
func _focus_point() -> Vector3:
	var centre := Vector3(grid.size.x * 0.5, 0.5, grid.size.y * 0.5)
	return centre + (grid.cell_to_world(cursor_cell) - centre) * 0.6


func _move_cursor(screen_dir: Vector2i) -> void:
	_set_cursor(cursor_cell + cam.screen_to_grid(screen_dir))


func _set_cursor(c: Vector2i) -> void:
	if not grid.in_bounds(c):
		return
	cursor_cell = c
	_cursor_node.position = grid.cell_to_world(c) + Vector3(0, 0.03, 0)
	_update_hud()


## Which tile is under this screen position? Casts a ray against every tile column.
func _pick_cell(screen_pos: Vector2) -> Vector2i:
	var origin := cam.camera.project_ray_origin(screen_pos)
	var dir := cam.camera.project_ray_normal(screen_pos)
	var best := Vector2i(-1, -1)
	var best_d := INF
	for y in grid.size.y:
		for x in grid.size.x:
			var c := Vector2i(x, y)
			var box := AABB(Vector3(x, 0, y), Vector3(1, grid.surface_y(c), 1))
			var hit: Variant = box.intersects_ray(origin, dir)
			if hit != null:
				var d := origin.distance_to(hit as Vector3)
				if d < best_d:
					best_d = d
					best = c
	return best


# ================================================================ player actions

func _is_ready_player(u: BattleUnit) -> bool:
	return u != null and u.team == BattleUnit.Team.PLAYER and not u.has_acted and u.is_alive()


func _on_confirm(cell: Vector2i) -> void:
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
		State.PLAYER_TARGET:
			if clicked != null and clicked in current_targets:
				_attack(clicked)
	_refresh_all()


func _select(u: BattleUnit) -> void:
	_unmark_selected()
	selected = u
	origin_cell = u.cell
	move_cells = grid.reachable_cells(u)
	current_targets.clear()
	state = State.PLAYER_MOVE
	views[u].set_selected(true)
	_refresh_all()


func _unmark_selected() -> void:
	if selected != null and views.has(selected):
		views[selected].set_selected(false)


func _deselect() -> void:
	_unmark_selected()
	selected = null
	move_cells.clear()
	current_targets.clear()
	state = State.PLAYER_IDLE
	_refresh_all()


func _move_selected(cell: Vector2i) -> void:
	var u := selected
	var path := grid.path_to(u, cell)
	move_cells.clear()
	current_targets.clear()
	state = State.ANIMATING
	_refresh_all()
	await _animate_move(u, path)
	if not is_inside_tree():
		return
	current_targets = grid.targets_from(u.cell, u)
	if current_targets.is_empty():
		_finish_unit()
	else:
		state = State.PLAYER_TARGET
		_set_cursor(current_targets[0].cell)
		_refresh_all()


func _animate_move(u: BattleUnit, path: Array[Vector2i]) -> void:
	var view: UnitView = views[u]
	for step in path:
		u.cell = step
		await view.hop_to(grid.cell_to_world(step))
		if not is_inside_tree():
			return


func _attack(target: BattleUnit) -> void:
	current_targets.clear()
	state = State.ANIMATING
	_refresh_all()
	await _do_attack(selected, target)
	if not is_inside_tree():
		return
	_finish_unit()


## Plays out one attack (and the counter, if any). Used by players and enemies.
func _do_attack(attacker: BattleUnit, defender: BattleUnit) -> void:
	var av: UnitView = views[attacker]
	var dv: UnitView = views[defender]
	var attacker_hp := attacker.hp
	_log(grid.resolve_attack(attacker, defender))
	await av.lunge(dv.position)
	dv.refresh_hp()
	dv.flash()
	_rumble(0.2, 0.5, 0.15)
	_update_hud()
	if not defender.is_alive():
		_rumble(0.5, 0.9, 0.35)
		await dv.die()
	elif attacker.hp < attacker_hp:
		await get_tree().create_timer(0.15).timeout
		await dv.lunge(av.position)
		av.refresh_hp()
		av.flash()
		if not attacker.is_alive():
			await av.die()
	else:
		await get_tree().create_timer(0.2).timeout
	_cleanup_dead()


func _cleanup_dead() -> void:
	grid.remove_dead()
	for u in views.keys():
		if not u.is_alive():
			views.erase(u)


func _wait() -> void:
	if state == State.PLAYER_MOVE:
		_move_selected(selected.cell)
	elif state == State.PLAYER_TARGET:
		_finish_unit()


func _cancel() -> void:
	if state == State.PLAYER_MOVE:
		_deselect()
	elif state == State.PLAYER_TARGET:
		# Undo the move and go back to choosing where to move.
		var u := selected
		u.cell = origin_cell
		views[u].position = grid.cell_to_world(origin_cell)
		_select(u)
		_set_cursor(origin_cell)


## Jump the cursor to the next unit that can act (or the next target when attacking).
func _cycle() -> void:
	var list: Array[BattleUnit] = []
	if state == State.PLAYER_TARGET:
		list = current_targets
	elif state == State.PLAYER_IDLE or state == State.PLAYER_MOVE:
		for u in grid.units:
			if _is_ready_player(u):
				list.append(u)
	if list.is_empty():
		return
	var idx := -1
	for i in list.size():
		if list[i].cell == cursor_cell:
			idx = i
	_set_cursor(list[(idx + 1) % list.size()].cell)


func _finish_unit() -> void:
	if selected != null:
		selected.has_acted = true
		if views.has(selected):
			views[selected].set_dimmed(true)
	_deselect()
	_cleanup_dead()
	if not _check_game_over():
		var any_left := false
		for u in grid.units:
			if _is_ready_player(u):
				any_left = true
		if not any_left:
			_end_player_phase()
		else:
			_cycle_to_first_ready()
	_refresh_all()


func _cycle_to_first_ready() -> void:
	for u in grid.units:
		if _is_ready_player(u):
			_set_cursor(u.cell)
			return


func _try_end_turn() -> void:
	if state != State.PLAYER_IDLE and state != State.PLAYER_MOVE:
		return
	var waiting := 0
	for u in grid.units:
		if _is_ready_player(u):
			waiting += 1
	var now := Time.get_ticks_msec()
	if waiting > 0 and now - _end_armed_at > 2500:
		_end_armed_at = now
		_log("%d unit(s) haven't acted. Press End Turn again to confirm." % waiting)
		_update_hud()
		return
	_end_armed_at = -100000
	_deselect()
	_end_player_phase()


# ================================================================ turn flow

func _start_player_phase() -> void:
	turn += 1
	for u in grid.units:
		if u.team == BattleUnit.Team.PLAYER:
			u.has_acted = false
			views[u].set_dimmed(false)
	state = State.PLAYER_IDLE
	_log("-- Turn %d: your phase --" % turn)
	_cycle_to_first_ready()
	_refresh_all()


func _end_player_phase() -> void:
	_run_enemy_phase()


func _run_enemy_phase() -> void:
	state = State.ENEMY_PHASE
	_log("-- Enemy phase --")
	_refresh_all()
	var enemies: Array[BattleUnit] = []
	for u in grid.units:
		if u.team == BattleUnit.Team.ENEMY:
			enemies.append(u)
	for e in enemies:
		await get_tree().create_timer(0.25).timeout
		if not is_inside_tree() or state == State.GAME_OVER:
			return
		if e.is_alive():
			await _enemy_act(e)
			if not is_inside_tree():
				return
			_refresh_all()
	if state != State.GAME_OVER:
		await get_tree().create_timer(0.3).timeout
		if is_inside_tree() and state != State.GAME_OVER:
			_start_player_phase()


func _check_game_over() -> bool:
	if grid.count_team(BattleUnit.Team.ENEMY) == 0:
		state = State.GAME_OVER
		_log("VICTORY! Press R / Create to restart.")
		return true
	if grid.count_team(BattleUnit.Team.PLAYER) == 0:
		state = State.GAME_OVER
		_log("DEFEAT... Press R / Create to restart.")
		return true
	return false


# ================================================================ enemy AI

func _enemy_act(e: BattleUnit) -> void:
	var reach := grid.reachable_cells(e)
	var best_cell := e.cell
	var best_target: BattleUnit = null
	var best_score := -INF

	# 1) Prefer a cell from which we can attack: kills first, then damage,
	#    then good defensive terrain / high ground.
	for key in reach.keys():
		var c: Vector2i = key
		for t in grid.targets_from(c, e):
			var dmg := grid.calc_damage(e, t)
			var score := float(dmg) + grid.get_terrain(c).defense_bonus * 0.5 \
				+ grid.get_height(c) * 0.3 - float(reach[c]) * 0.01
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

	_set_cursor(e.cell)
	if best_cell != e.cell:
		await _animate_move(e, grid.path_to(e, best_cell))
		if not is_inside_tree():
			return
	if best_target != null:
		_set_cursor(best_target.cell)
		await _do_attack(e, best_target)
		if is_inside_tree():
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


# ================================================================ feedback & HUD

func _rumble(weak: float, strong: float, duration: float) -> void:
	for id in Input.get_connected_joypads():
		Input.start_joy_vibration(id, weak, strong, duration)


func _on_joy_changed(device: int, connected: bool) -> void:
	if connected:
		_log("Controller connected: %s" % Input.get_joy_name(device))
	else:
		_log("Controller disconnected.")
	_update_hud()


func _log(msg: String) -> void:
	_log_lines.append(msg)
	while _log_lines.size() > 8:
		_log_lines.remove_at(0)


func _refresh_all() -> void:
	for c in _highlights:
		_highlights[c].visible = false
	for key in move_cells.keys():
		_show_highlight(key, _mat_move)
	for t in current_targets:
		_show_highlight(t.cell, _mat_target)
	_cursor_node.position = grid.cell_to_world(cursor_cell) + Vector3(0, 0.03, 0)
	_update_hud()


func _show_highlight(c: Vector2i, mat: StandardMaterial3D) -> void:
	var q: MeshInstance3D = _highlights[c]
	q.material_override = mat
	q.visible = true


func _phase_name() -> String:
	match state:
		State.PLAYER_IDLE:
			return "Your phase: pick a unit"
		State.PLAYER_MOVE:
			return "Choose where to move"
		State.PLAYER_TARGET:
			return "Choose a target (wait to skip)"
		State.ANIMATING:
			return "..."
		State.ENEMY_PHASE:
			return "Enemy phase"
	return "Game over"


func _update_hud() -> void:
	if _hud_info == null:
		return
	var lines := PackedStringArray()
	lines.append("Turn %d  -  %s" % [turn, _phase_name()])
	if grid.in_bounds(cursor_cell):
		var t := grid.get_terrain(cursor_cell)
		lines.append("%s   height %d   (move cost %d, defense +%d)" % [
			t.display_name, grid.get_height(cursor_cell), t.move_cost, t.defense_bonus])
		var u := grid.unit_at(cursor_cell)
		if u != null:
			var d := u.data
			lines.append("%s   HP %d/%d   ATK %d   DEF %d   MOV %d   JMP %d   RNG %d-%d" % [
				d.display_name, u.hp, d.max_hp, d.attack, d.defense, d.move, d.jump, d.min_range, d.max_range])
			if state == State.PLAYER_TARGET and selected != null and u in current_targets:
				var dmg := grid.calc_damage(selected, u)
				var line := "Attack: %d damage (HP %d -> %d)" % [dmg, u.hp, maxi(0, u.hp - dmg)]
				if dmg < u.hp and grid.can_counter(selected, u):
					line += "   Counter: %d" % grid.calc_damage(u, selected)
				lines.append(line)
	_hud_info.text = "\n".join(lines)
	_hud_log.text = "\n".join(_log_lines)
	if using_gamepad:
		_hud_hint.text = "D-pad / Left stick: cursor    Cross: select / confirm    Circle: cancel\nSquare: wait    Triangle: next unit    L1 / R1: rotate    L2 / R2: zoom    Options: end turn"
	else:
		_hud_hint.text = "WASD / Arrows / Mouse: cursor    Enter / Click: select / confirm    Esc / Right-click: cancel\nSpace: wait    Tab: next unit    Q / E: rotate    - / =: zoom    T: end turn    R: restart"
