extends Node3D
## 3D battle: a 2D grid with elevations connected by ramps. Tiles are 3D columns, units are
## screen-facing pixel sprites, props can be 3D models (e.g. from Blockbench).
## Fire Emblem-style flow: pick a unit -> move -> action menu (Attack / Items / Wait)
## -> choose a target with a combat forecast. Mouse, keyboard or gamepad (DualSense).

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
	{"cell": Vector2i(6, 0), "kind": "tree", "model": "res://assets/models/tree.glb"},
	{"cell": Vector2i(10, 6), "kind": "tree", "model": "res://assets/models/tree.glb"},
	{"cell": Vector2i(5, 3), "kind": "rock", "model": "res://assets/models/rock.glb"},
]

enum State { PLAYER_IDLE, PLAYER_MOVE, PLAYER_MENU, PLAYER_TARGET, ANIMATING, ENEMY_PHASE, GAME_OVER }

var grid: BattleGrid
var combat: Combat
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

# Menu state: kind is "action", "items" or "weapons"
var menu_kind: String = ""
var menu_entries: Array[Dictionary] = []
var menu_index: int = 0

const REPEAT_FIRST := 0.28
const REPEAT_NEXT := 0.11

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
var _menu_panel: PanelContainer
var _menu_box: VBoxContainer
var _menu_desc: Label
var _menu_rows: Array[Label] = []
var _fc_panel: PanelContainer
var _fc_cols: Array[Label] = []


func _ready() -> void:
	InputSetup.ensure_actions()
	grid = BattleGrid.from_map(MAP_DATA)
	combat = Combat.new(grid)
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
					tm.cull_mode = BaseMaterial3D.CULL_DISABLED
					pair.append(tm)
				top_mats[t] = pair

			var is_ramp := grid.is_ramp(c)
			# Solid column. For ramps it stops where the slope begins.
			var col_h := grid.base_y(c) if is_ramp else grid.surface_y(c)
			var body := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(1, col_h, 1)
			body.mesh = box
			body.material_override = side_mats[t]
			body.position = Vector3(x + 0.5, col_h * 0.5, y + 0.5)
			root.add_child(body)

			var top := MeshInstance3D.new()
			if is_ramp:
				top.mesh = _make_ramp_mesh(grid.ramp_dir[c])
				top.position = Vector3(x + 0.5, col_h, y + 0.5)
			else:
				var plane := PlaneMesh.new()
				plane.size = Vector2(1, 1)
				top.mesh = plane
				top.position = Vector3(x + 0.5, col_h + 0.002, y + 0.5)
			top.material_override = top_mats[t][(x + y) % 2]
			root.add_child(top)


## A wedge that rises by one height level toward `up` (a grid direction).
func _make_ramp_mesh(up: Vector2i) -> ArrayMesh:
	var step := BattleGrid.HEIGHT_STEP
	var ux := float(up.x)
	var uz := float(up.y)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var corners: Array[Vector2] = [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]
	var tops: Array[Vector3] = []
	var bottoms: Array[Vector3] = []
	for p in corners:
		var h := step * (p.x * ux + p.y * uz + 0.5)
		tops.append(Vector3(p.x, h, p.y))
		bottoms.append(Vector3(p.x, 0.0, p.y))

	var n_top := Vector3(-step * ux, 1.0, -step * uz).normalized()
	for idx in [0, 1, 2, 0, 2, 3]:
		st.set_normal(n_top)
		st.set_uv(Vector2(corners[idx].x + 0.5, corners[idx].y + 0.5))
		st.add_vertex(tops[idx])

	# Vertical faces under each edge (skipped when the slope has no height there).
	var edge_normals: Array[Vector3] = [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0)]
	for i in 4:
		var j := (i + 1) % 4
		if tops[i].y < 0.001 and tops[j].y < 0.001:
			continue
		var quad: Array[Vector3] = [bottoms[i], bottoms[j], tops[j], bottoms[i], tops[j], tops[i]]
		for v in quad:
			st.set_normal(edge_normals[i])
			st.set_uv(Vector2(v.x + 0.5, v.z + 0.5))
			st.add_vertex(v)
	return st.commit()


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


## Lay a flat marker on a tile, tilted to follow ramps.
func _place_flat(node: Node3D, c: Vector2i, lift: float) -> void:
	var n := grid.surface_normal(c)
	node.basis = Basis(Quaternion(Vector3.UP, n))
	node.position = grid.cell_to_world(c) + n * lift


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
			_place_flat(q, c, 0.02)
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


func _spawn(data: UnitData, team: BattleUnit.Team, cell: Vector2i) -> BattleUnit:
	var u := BattleUnit.new(data, team, cell)
	grid.units.append(u)
	var v := UnitView.new()
	_units_root.add_child(v)
	v.setup(u, PLAYER_COLOR if team == BattleUnit.Team.PLAYER else ENEMY_COLOR)
	v.position = grid.cell_to_world(cell)
	views[u] = v
	return u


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

	# Action / item menu (positioned next to the selected unit).
	_menu_panel = PanelContainer.new()
	_menu_panel.visible = false
	_menu_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu_panel.add_theme_stylebox_override("panel", _panel_style())
	var menu_wrap := VBoxContainer.new()
	menu_wrap.add_theme_constant_override("separation", 6)
	_menu_panel.add_child(menu_wrap)
	_menu_box = VBoxContainer.new()
	menu_wrap.add_child(_menu_box)
	_menu_desc = Label.new()
	_menu_desc.add_theme_font_size_override("font_size", 13)
	_menu_desc.add_theme_color_override("font_color", Color(0.7, 0.75, 0.85))
	_menu_desc.custom_minimum_size = Vector2(240, 0)
	_menu_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_wrap.add_child(_menu_desc)
	layer.add_child(_menu_panel)

	# Combat forecast (right side of the screen).
	_fc_panel = PanelContainer.new()
	_fc_panel.visible = false
	_fc_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fc_panel.add_theme_stylebox_override("panel", _panel_style())
	_fc_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_fc_panel.offset_left = -380
	_fc_panel.offset_right = -16
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	_fc_panel.add_child(hb)
	for i in 3:
		var l := Label.new()
		l.add_theme_font_size_override("font_size", 16)
		if i == 0:
			l.add_theme_color_override("font_color", Color(0.65, 0.7, 0.8))
		elif i == 1:
			l.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
		else:
			l.add_theme_color_override("font_color", Color(1.0, 0.65, 0.6))
		hb.add_child(l)
		_fc_cols.append(l)
	layer.add_child(_fc_panel)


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
		if grid.in_bounds(c) and c != cursor_cell and state != State.PLAYER_MENU:
			_set_cursor(c)
		return
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				var c := _pick_cell(mb.position)
				if grid.in_bounds(c) and state != State.PLAYER_MENU:
					_set_cursor(c)
					_on_confirm(c)
			MOUSE_BUTTON_RIGHT:
				_cancel()
			MOUSE_BUTTON_WHEEL_UP:
				cam.zoom_by(-1.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				cam.zoom_by(1.0)
		return

	if state == State.PLAYER_MENU:
		if event.is_action_pressed("cursor_up"):
			_menu_move(-1)
			return
		if event.is_action_pressed("cursor_down"):
			_menu_move(1)
			return

	if event.is_action_pressed("confirm"):
		if state == State.PLAYER_MENU:
			_menu_activate()
		else:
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
	_position_menu()

	if state == State.PLAYER_MENU:
		_held_dir = Vector2i.ZERO
		return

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
	_place_flat(_cursor_node, c, 0.03)
	_update_hud()


## Which tile is under this screen position? Casts a ray against every tile column,
## and against the real sloped surface of ramps.
func _pick_cell(screen_pos: Vector2) -> Vector2i:
	var origin := cam.camera.project_ray_origin(screen_pos)
	var dir := cam.camera.project_ray_normal(screen_pos)
	var best := Vector2i(-1, -1)
	var best_d := INF
	for y in grid.size.y:
		for x in grid.size.x:
			var c := Vector2i(x, y)
			var column_h := grid.base_y(c) if grid.is_ramp(c) else grid.surface_y(c)
			var box := AABB(Vector3(x, 0, y), Vector3(1, column_h, 1))
			var hit: Variant = box.intersects_ray(origin, dir)
			if hit != null:
				var d := origin.distance_to(hit as Vector3)
				if d < best_d:
					best_d = d
					best = c
			if grid.is_ramp(c):
				var n := grid.surface_normal(c)
				var denom := dir.dot(n)
				if absf(denom) > 0.0001:
					var t := (grid.cell_to_world(c) - origin).dot(n) / denom
					if t > 0.0 and t < best_d:
						var p := origin + dir * t
						if p.x >= x and p.x <= x + 1 and p.z >= y and p.z <= y + 1:
							best_d = t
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
	_set_cursor(u.cell)
	_open_menu("action")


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


## Plays out one full exchange (attack, counter, double). Used by players and enemies.
func _do_attack(attacker: BattleUnit, defender: BattleUnit) -> void:
	var events := combat.resolve(attacker, defender)
	for ev in events:
		var a: BattleUnit = ev["attacker"]
		var d: BattleUnit = ev["defender"]
		var av: UnitView = views[a]
		var dv: UnitView = views[d]
		await av.lunge(dv.position)
		if ev["hit"]:
			dv.refresh_hp(ev["defender_hp"])
			dv.flash()
			if ev["crit"]:
				_popup(dv, "CRIT %d" % ev["damage"], Color(1.0, 0.85, 0.2))
				_log("%s lands a critical hit on %s for %d!" % [a.data.display_name, d.data.display_name, ev["damage"]])
				_rumble(0.4, 0.9, 0.3)
			else:
				_popup(dv, str(ev["damage"]), Color(1, 1, 1))
				_log("%s hits %s for %d." % [a.data.display_name, d.data.display_name, ev["damage"]])
				_rumble(0.2, 0.5, 0.15)
		else:
			_popup(dv, "MISS", Color(0.7, 0.75, 0.8))
			_log("%s misses %s." % [a.data.display_name, d.data.display_name])
		if ev["broke"] != "":
			_log("%s's %s broke!" % [a.data.display_name, ev["broke"]])
		_update_hud()
		if ev["killed"]:
			_log("%s is defeated!" % d.data.display_name)
			_rumble(0.5, 0.9, 0.35)
			await dv.die()
			break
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
	elif state == State.PLAYER_MENU and menu_kind == "action":
		_finish_unit()
		_refresh_all()


func _cancel() -> void:
	match state:
		State.PLAYER_MOVE:
			_deselect()
		State.PLAYER_MENU:
			_menu_back()
		State.PLAYER_TARGET:
			current_targets.clear()
			_open_menu("action")
			_set_cursor(selected.cell)


func _undo_move() -> void:
	var u := selected
	_close_menu()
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
	_close_menu()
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


# ================================================================ action menu

## Weapons in `u`'s inventory that have at least one enemy in range from where it stands.
func _attack_options(u: BattleUnit) -> Array[ItemInstance]:
	var result: Array[ItemInstance] = []
	for inst in u.inventory:
		if inst.is_weapon() and not grid.targets_for(u.cell, u, inst.weapon()).is_empty():
			result.append(inst)
	return result


func _weapon_summary(w: WeaponData) -> String:
	var rng := "%d" % w.max_range if w.min_range == w.max_range else "%d-%d" % [w.min_range, w.max_range]
	return "Mt %d  Hit %d  Crt %d  Wt %d  Rng %s" % [w.might, w.hit, w.crit, w.weight, rng]


func _build_entries(kind: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	match kind:
		"action":
			entries.append({"id": "attack", "label": "Attack", "enabled": not _attack_options(selected).is_empty(),
				"desc": "Attack an enemy in range."})
			entries.append({"id": "items", "label": "Items", "enabled": not selected.inventory.is_empty(),
				"desc": "Equip a weapon or use an item."})
			entries.append({"id": "wait", "label": "Wait", "enabled": true, "desc": "End this unit's turn."})
		"items":
			var equipped := selected.equipped_weapon()
			for i in BattleUnit.INVENTORY_SIZE:
				if i < selected.inventory.size():
					var inst := selected.inventory[i]
					var tag := "E  " if inst == equipped else "    "
					var enabled := true
					var desc := inst.data.description
					if inst.is_weapon():
						desc = "%s  [%s]\n%s" % [inst.data.display_name, _weapon_summary(inst.weapon()), desc]
						if inst == equipped:
							desc += "\n(already equipped)"
					elif inst.data is ConsumableData:
						enabled = selected.hp < selected.data.max_hp
						if not enabled:
							desc += "\n(HP is already full)"
					entries.append({"id": "item", "inst": inst, "label": tag + inst.label(), "enabled": enabled, "desc": desc})
				else:
					entries.append({"id": "empty", "label": "    -- empty --", "enabled": false, "desc": ""})
		"weapons":
			for inst in _attack_options(selected):
				var w := inst.weapon()
				entries.append({"id": "weapon", "inst": inst, "enabled": true,
					"label": "%s  %d/%d" % [w.display_name, inst.uses, w.max_uses],
					"desc": _weapon_summary(w)})
	return entries


func _open_menu(kind: String) -> void:
	menu_kind = kind
	menu_entries = _build_entries(kind)
	menu_index = 0
	for i in menu_entries.size():
		if _entry_enabled(i):
			menu_index = i
			break
	state = State.PLAYER_MENU
	_rebuild_menu_ui()
	_refresh_all()


func _close_menu() -> void:
	menu_kind = ""
	menu_entries.clear()
	if _menu_panel != null:
		_menu_panel.visible = false


func _entry_enabled(i: int) -> bool:
	return i >= 0 and i < menu_entries.size() and menu_entries[i]["enabled"]


func _menu_move(dir: int) -> void:
	if menu_entries.is_empty():
		return
	var n := menu_entries.size()
	var i := menu_index
	for _step in n:
		i = posmod(i + dir, n)
		if _entry_enabled(i):
			menu_index = i
			break
	_style_menu_rows()


func _menu_activate() -> void:
	if not _entry_enabled(menu_index):
		return
	var e := menu_entries[menu_index]
	match menu_kind:
		"action":
			match e["id"]:
				"attack":
					var opts := _attack_options(selected)
					if opts.size() == 1:
						_begin_targeting(opts[0])
					else:
						_open_menu("weapons")
				"items":
					_open_menu("items")
				"wait":
					_finish_unit()
		"items":
			var inst: ItemInstance = e["inst"]
			if inst.is_weapon():
				selected.equip(inst)
				_log("%s equips %s." % [selected.data.display_name, inst.data.display_name])
				_refresh_views_for(selected)
				_open_menu("items")
			else:
				_use_consumable(inst)
		"weapons":
			_begin_targeting(e["inst"])
	_refresh_all()


func _menu_back() -> void:
	match menu_kind:
		"action":
			_undo_move()
		"items", "weapons":
			_open_menu("action")


func _begin_targeting(inst: ItemInstance) -> void:
	selected.equip(inst)
	_refresh_views_for(selected)
	current_targets = grid.targets_for(selected.cell, selected, inst.weapon())
	_close_menu()
	state = State.PLAYER_TARGET
	if not current_targets.is_empty():
		_set_cursor(current_targets[0].cell)
	_refresh_all()


func _refresh_views_for(_u: BattleUnit) -> void:
	pass  # (hook: swap the sprite when the equipped weapon changes)


func _use_consumable(inst: ItemInstance) -> void:
	var c := inst.data as ConsumableData
	var healed := selected.heal(c.heal_amount)
	inst.uses -= 1
	if inst.uses <= 0:
		selected.remove_item(inst)
	views[selected].refresh_hp()
	_popup(views[selected], "+%d" % healed, Color(0.4, 1.0, 0.5))
	_log("%s uses %s and recovers %d HP." % [selected.data.display_name, c.display_name, healed])
	_finish_unit()


func _rebuild_menu_ui() -> void:
	for n in _menu_box.get_children():
		_menu_box.remove_child(n)
		n.queue_free()
	_menu_rows.clear()
	for i in menu_entries.size():
		var l := Label.new()
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		l.add_theme_font_size_override("font_size", 17)
		l.gui_input.connect(_on_menu_row_input.bind(i))
		_menu_box.add_child(l)
		_menu_rows.append(l)
	_menu_panel.visible = true
	_menu_panel.reset_size()
	_style_menu_rows()


func _style_menu_rows() -> void:
	for i in mini(_menu_rows.size(), menu_entries.size()):
		var e := menu_entries[i]
		var l := _menu_rows[i]
		var picked := i == menu_index
		l.text = ("> " if picked else "  ") + String(e["label"])
		if not e["enabled"]:
			l.add_theme_color_override("font_color", Color(0.45, 0.47, 0.52))
		elif picked:
			l.add_theme_color_override("font_color", Color(1.0, 0.9, 0.35))
		else:
			l.add_theme_color_override("font_color", Color(0.92, 0.94, 1.0))
	if menu_index >= 0 and menu_index < menu_entries.size():
		_menu_desc.text = String(menu_entries[menu_index].get("desc", ""))
	_menu_desc.visible = _menu_desc.text != ""


func _on_menu_row_input(event: InputEvent, i: int) -> void:
	if event is InputEventMouseMotion:
		if _entry_enabled(i) and menu_index != i:
			menu_index = i
			_style_menu_rows()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and _entry_enabled(i):
			menu_index = i
			_menu_activate()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_menu_back()


## Dock the menu on the side of the screen away from the selected unit, so it never
## covers the unit (or the enemies next to it).
func _position_menu() -> void:
	if _menu_panel == null or not _menu_panel.visible or selected == null or not views.has(selected):
		return
	var screen := cam.camera.unproject_position(views[selected].position)
	var vp := get_viewport().get_visible_rect().size
	var sz := _menu_panel.size
	var x := vp.x - sz.x - 40.0 if screen.x < vp.x * 0.5 else 40.0
	_menu_panel.position = Vector2(x, clampf(250.0, 8.0, maxf(8.0, vp.y - sz.y - 8.0)))


func _panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.15, 0.94)
	sb.border_color = Color(0.45, 0.55, 0.8, 1.0)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(10)
	return sb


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
	_set_cursor(e.cell)

	# Badly hurt and holding a potion? Drink it.
	if e.hp * 100 <= e.data.max_hp * 35:
		for inst in e.inventory:
			if inst.data is ConsumableData:
				var c := inst.data as ConsumableData
				var healed := e.heal(c.heal_amount)
				inst.uses -= 1
				if inst.uses <= 0:
					e.remove_item(inst)
				views[e].refresh_hp()
				_popup(views[e], "+%d" % healed, Color(0.4, 1.0, 0.5))
				_log("%s uses %s and recovers %d HP." % [e.data.display_name, c.display_name, healed])
				await get_tree().create_timer(0.4).timeout
				return

	var reach := grid.reachable_cells(e)
	var home := e.cell
	var home_weapon := e.equipped_weapon()
	var best_cell := e.cell
	var best_target: BattleUnit = null
	var best_weapon: ItemInstance = null
	var best_score := -INF

	# 1) Look for the best (weapon, tile, target) combination using the real forecast.
	for inst in e.inventory.duplicate():
		if not inst.is_weapon():
			continue
		e.equip(inst)
		for key in reach.keys():
			var cell: Vector2i = key
			e.cell = cell
			for t in grid.targets_for(cell, e, inst.weapon()):
				var f := combat.forecast(e, t)
				var a: CombatStats = f[0]
				var d: CombatStats = f[1]
				var score := a.expected_damage() - 0.6 * d.expected_damage()
				if a.damage * a.strikes >= t.hp:
					score += 60.0 * a.hit / 100.0  # a decent shot at a kill
				var terrain := grid.get_terrain(cell)
				score += terrain.defense_bonus * 0.5 + terrain.avoid_bonus / 20.0 \
					+ grid.get_height(cell) * 0.3 - float(reach[cell]) * 0.01
				if score > best_score:
					best_score = score
					best_cell = cell
					best_target = t
					best_weapon = inst
	e.cell = home
	if home_weapon != null:
		e.equip(home_weapon)

	# 2) Nobody to hit: advance along the real walkable route toward the nearest player.
	if best_target == null:
		var goals: Array[Vector2i] = []
		for u in grid.units:
			if u.team == BattleUnit.Team.PLAYER and u.is_alive():
				goals.append(u.cell)
		var dist := grid.distance_map(goals)
		var best_d := 1000000
		for key in reach.keys():
			var cell: Vector2i = key
			var dd: int = int(dist.get(cell, 999999))
			if dd < best_d:
				best_d = dd
				best_cell = cell

	if best_cell != e.cell:
		await _animate_move(e, grid.path_to(e, best_cell))
		if not is_inside_tree():
			return
	if best_target != null:
		e.equip(best_weapon)
		_set_cursor(best_target.cell)
		await _do_attack(e, best_target)
		if is_inside_tree():
			_check_game_over()


# ================================================================ feedback & HUD

func _popup(view: UnitView, text: String, color: Color) -> void:
	if view == null or not is_instance_valid(view):
		return
	var l := Label3D.new()
	l.text = text
	l.font_size = 40
	l.pixel_size = 0.012
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 1)
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.position = view.position + Vector3(0, 1.5, 0)
	add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "position:y", l.position.y + 0.6, 0.8)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.8).set_delay(0.3)
	tw.tween_callback(l.queue_free)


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
	_place_flat(_cursor_node, cursor_cell, 0.03)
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
		State.PLAYER_MENU:
			return "Choose an action"
		State.PLAYER_TARGET:
			return "Choose a target"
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
		var tline := "%s   height %d   (move %d, def +%d, avoid +%d)" % [
			t.display_name, grid.get_height(cursor_cell), t.move_cost, t.defense_bonus, t.avoid_bonus]
		if grid.is_ramp(cursor_cell):
			tline += "   [ramp: connects height %d and %d]" % [
				grid.get_height(cursor_cell), grid.get_height(cursor_cell) + 1]
		lines.append(tline)
		var u := grid.unit_at(cursor_cell)
		if u != null:
			var d := u.data
			lines.append("%s   HP %d/%d   STR %d  SKL %d  SPD %d  LCK %d  DEF %d  MOV %d" % [
				d.display_name, u.hp, d.max_hp, d.strength, d.skill, d.speed, d.luck, d.defense, d.move])
			var equipped := u.equipped_weapon()
			for i in BattleUnit.INVENTORY_SIZE:
				if i < u.inventory.size():
					var inst := u.inventory[i]
					var line := ("  [E] " if inst == equipped else "      ") + inst.label()
					if inst.is_weapon():
						line += "    " + _weapon_summary(inst.weapon())
					lines.append(line)
				else:
					lines.append("      -")
	_hud_info.text = "\n".join(lines)
	_hud_log.text = "\n".join(_log_lines)
	_update_forecast()

	var pad := using_gamepad
	match state:
		State.PLAYER_MENU:
			_hud_hint.text = ("D-pad: choose    Cross: confirm    Circle: back" if pad
				else "W/S or Up/Down: choose    Enter / Click: confirm    Esc / Right-click: back")
		State.PLAYER_TARGET:
			_hud_hint.text = ("D-pad: move cursor    Triangle: next target    Cross: attack    Circle: back" if pad
				else "Arrows: cursor    Tab: next target    Enter / Click: attack    Esc: back")
		_:
			if pad:
				_hud_hint.text = "D-pad / Left stick: cursor    Cross: select / confirm    Circle: cancel\nSquare: wait    Triangle: next unit    L1 / R1: rotate    L2 / R2: zoom    Options: end turn"
			else:
				_hud_hint.text = "WASD / Arrows / Mouse: cursor    Enter / Click: select / confirm    Esc / Right-click: cancel\nSpace: wait    Tab: next unit    Q / E: rotate    - / =: zoom    T: end turn    R: restart"


func _update_forecast() -> void:
	if _fc_panel == null:
		return
	var tgt := grid.unit_at(cursor_cell)
	if state != State.PLAYER_TARGET or selected == null or tgt == null or not (tgt in current_targets):
		_fc_panel.visible = false
		return
	var f := combat.forecast(selected, tgt)
	var a: CombatStats = f[0]
	var d: CombatStats = f[1]
	var labels := ["", "HP", "Weapon", "Damage", "Hit", "Crit"]
	var col_a := _forecast_column(selected, a)
	var col_d := _forecast_column(tgt, d)
	_fc_cols[0].text = "\n".join(labels)
	_fc_cols[1].text = "\n".join(col_a)
	_fc_cols[2].text = "\n".join(col_d)
	_fc_panel.visible = true


func _forecast_column(u: BattleUnit, s: CombatStats) -> PackedStringArray:
	var col := PackedStringArray()
	col.append(u.data.display_name)
	col.append("%d / %d" % [u.hp, u.data.max_hp])
	col.append(s.weapon.display_name if s.weapon != null else "-")
	if s.strikes == 0:
		col.append("-")
		col.append("-")
		col.append("-")
	else:
		col.append("%d%s" % [s.damage, " x2" if s.strikes == 2 else ""])
		col.append("%d%%" % s.hit)
		col.append("%d%%" % s.crit)
	return col
