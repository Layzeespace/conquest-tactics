extends SceneTree
## Headless smoke test. Run from the project folder with:
##   godot --headless --path . --script res://tests/battle_smoke_test.gd
## Exits with code 1 if anything fails.

var failures := 0


func check(cond: bool, msg: String) -> void:
	if cond:
		print("  ok    ", msg)
	else:
		failures += 1
		printerr("  FAIL  ", msg)


func wait_until(cond: Callable, timeout_s: float = 30.0) -> bool:
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < timeout_s * 1000.0:
		if cond.call():
			return true
		await process_frame
	return false


func _init() -> void:
	InputSetup.ensure_actions()

	print("Map data")
	var map := load("res://data/maps/skirmish_01.tres") as BattleMapData
	check(map.terrain_rows.size() == map.height_rows.size(), "terrain and height rows match in count")
	var same_len := true
	for i in map.terrain_rows.size():
		same_len = same_len and map.terrain_rows[i].length() == map.height_rows[i].length() \
			and map.terrain_rows[i].length() == map.terrain_rows[0].length()
	check(same_len, "all rows are the same width")

	print("Grid rules")
	var grid := BattleGrid.from_map(map)
	check(grid.size == Vector2i(12, 8), "grid is 12x8")
	check(grid.get_height(Vector2i(9, 0)) == 3, "mountain peak is height 3")
	var knight := BattleUnit.new(load("res://data/units/knight.tres"), BattleUnit.Team.PLAYER, Vector2i(7, 3))
	var archer := BattleUnit.new(load("res://data/units/archer.tres"), BattleUnit.Team.PLAYER, Vector2i(7, 3))
	check(not grid.can_step(Vector2i(7, 3), Vector2i(7, 4), knight), "knight cannot climb a 2-level cliff")
	check(grid.can_step(Vector2i(7, 3), Vector2i(7, 4), archer), "archer (jump 2) can")
	check(grid.can_step(Vector2i(6, 3), Vector2i(6, 4), knight), "knight can climb 1 level")
	grid.blocked[Vector2i(8, 3)] = true
	check(not grid.can_step(Vector2i(7, 3), Vector2i(8, 3), knight), "props block movement")
	grid.blocked.clear()
	var k2 := BattleUnit.new(load("res://data/units/knight.tres"), BattleUnit.Team.PLAYER, Vector2i(1, 3))
	grid.units.append(k2)
	var reach := grid.reachable_cells(k2)
	check(reach.has(Vector2i(1, 3)) and reach.size() > 5, "knight has reachable cells (%d)" % reach.size())
	check(not reach.has(Vector2i(3, 3)), "water is not reachable")
	var dest := Vector2i(3, 4)
	var path := grid.path_to(k2, dest)
	check(path.size() > 0 and path[-1] == dest, "path ends at destination")
	var enemy := BattleUnit.new(load("res://data/units/bandit.tres"), BattleUnit.Team.ENEMY, Vector2i(2, 3))
	var flat := grid.calc_damage(k2, enemy)
	grid.set_height(Vector2i(1, 3), 1)
	check(grid.calc_damage(k2, enemy) == flat + 1, "high ground adds +1 damage")

	print("Camera mapping")
	var cam := BattleCamera.new()
	var expect_up := [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(1, 0)]
	var expect_right := [Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 1)]
	for i in 4:
		cam.yaw_index = i
		check(cam.screen_to_grid(Vector2i(0, -1)) == expect_up[i], "yaw %d: screen-up -> %s" % [i, expect_up[i]])
		check(cam.screen_to_grid(Vector2i(1, 0)) == expect_right[i], "yaw %d: screen-right -> %s" % [i, expect_right[i]])
	cam.free()

	print("Battle scene")
	var scene: Node3D = load("res://scenes/battle/battle.tscn").instantiate()
	root.add_child(scene)
	for i in 5:
		await process_frame
	check(scene.state == scene.State.PLAYER_IDLE, "starts in player phase")
	check(scene.views.size() == 6, "6 unit views spawned")
	check(scene.grid.unit_at(scene.cursor_cell) != null, "cursor starts on a player unit")

	for c in [Vector2i(1, 3), Vector2i(9, 0)]:
		var screen: Vector2 = scene.cam.camera.unproject_position(scene.grid.cell_to_world(c))
		check(scene._pick_cell(screen) == c, "mouse picking finds tile %s" % c)

	# Keyboard-style cursor movement (screen-right at yaw 0 = +x)
	var before: Vector2i = scene.cursor_cell
	scene._move_cursor(Vector2i(1, 0))
	check(scene.cursor_cell == before + Vector2i(1, 0), "cursor moves right")

	# Select -> cancel -> select -> move
	var kcell := Vector2i(1, 3)
	scene._on_confirm(kcell)
	check(scene.state == scene.State.PLAYER_MOVE and scene.move_cells.size() > 0, "selecting shows move range")
	scene._cancel()
	check(scene.state == scene.State.PLAYER_IDLE, "cancel deselects")
	scene._on_confirm(kcell)
	scene._on_confirm(Vector2i(2, 3))
	var moved: bool = await wait_until(func() -> bool: return scene.state != scene.State.ANIMATING)
	check(moved, "move animation finishes")
	check(scene.grid.unit_at(Vector2i(2, 3)) != null, "knight arrived on (2,3)")

	# Finish the turn and let the enemy phase play out.
	scene._deselect()
	scene._end_player_phase()
	var back: bool = await wait_until(func() -> bool:
		return scene.state == scene.State.PLAYER_IDLE or scene.state == scene.State.GAME_OVER)
	check(back, "enemy phase completes")
	check(scene.turn >= 2 or scene.state == scene.State.GAME_OVER, "turn counter advanced")
	var enemies_moved := false
	for u in scene.grid.units:
		if u.team == BattleUnit.Team.ENEMY and u.cell.x < 10:
			enemies_moved = true
	check(enemies_moved, "enemies advanced")

	print("")
	if failures == 0:
		print("ALL CHECKS PASSED")
	else:
		printerr("%d CHECK(S) FAILED" % failures)
	quit(1 if failures > 0 else 0)
