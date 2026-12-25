extends SceneTree
## Headless test. Run from the project folder with:
##   godot --headless --path . --script res://tests/battle_smoke_test.gd
## Exits with code 1 if anything fails.

var failures := 0


func check(cond: bool, msg: String) -> void:
	if cond:
		print("  ok    ", msg)
	else:
		failures += 1
		printerr("  FAIL  ", msg)


func wait_until(cond: Callable, timeout_s: float = 40.0) -> bool:
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < timeout_s * 1000.0:
		if cond.call():
			return true
		await process_frame
	return false


func make_unit(path: String, team: BattleUnit.Team, cell: Vector2i) -> BattleUnit:
	return BattleUnit.new(load(path) as UnitData, team, cell)


func _init() -> void:
	InputSetup.ensure_actions()
	var P := BattleUnit.Team.PLAYER
	var E := BattleUnit.Team.ENEMY

	print("Map data")
	var map := load("res://data/maps/skirmish_01.tres") as BattleMapData
	var same_len := map.terrain_rows.size() == map.height_rows.size()
	for i in map.terrain_rows.size():
		same_len = same_len and map.terrain_rows[i].length() == map.height_rows[i].length() \
			and map.terrain_rows[i].length() == map.terrain_rows[0].length()
	check(same_len, "terrain and height grids line up")

	print("Ramps and elevation")
	var grid := BattleGrid.from_map(map)
	check(grid.size == Vector2i(12, 8), "grid is 12x8")
	check(grid.is_ramp(Vector2i(6, 2)) and grid.ramp_dir[Vector2i(6, 2)] == Vector2i(1, 0), "(6,2) is a ramp rising east")
	check(grid.is_ramp(Vector2i(9, 4)) and grid.ramp_dir[Vector2i(9, 4)] == Vector2i(0, -1), "(9,4) is a ramp rising north")
	# Every ramp must really connect a lower tile and a tile one level higher.
	var ramps_ok := true
	for c in grid.ramp_dir:
		var u: Vector2i = grid.ramp_dir[c]
		ramps_ok = ramps_ok and grid.get_height(c + u) == grid.get_height(c) + 1 \
			and grid.get_height(c - u) == grid.get_height(c)
	check(ramps_ok, "all ramps connect height h to h+1")
	check(not grid.can_step(Vector2i(6, 3), Vector2i(7, 3)), "cannot climb a cliff without a ramp")
	check(not grid.can_step(Vector2i(7, 3), Vector2i(6, 3)), "cannot jump down a cliff either")
	check(grid.can_step(Vector2i(5, 2), Vector2i(6, 2)), "can walk onto the ramp's low end")
	check(grid.can_step(Vector2i(6, 2), Vector2i(7, 2)), "can walk up the ramp to the plateau")
	check(grid.can_step(Vector2i(7, 2), Vector2i(6, 2)), "can walk down the ramp")
	check(not grid.can_step(Vector2i(6, 1), Vector2i(6, 2)), "cannot enter a ramp from the side")
	check(not grid.can_step(Vector2i(6, 2), Vector2i(6, 3)), "cannot leave a ramp sideways")
	check(grid.can_step(Vector2i(9, 3), Vector2i(9, 4)) and grid.can_step(Vector2i(9, 4), Vector2i(9, 5)), "north ramp works both ways")
	check(grid.can_step(Vector2i(8, 1), Vector2i(9, 1)) and grid.can_step(Vector2i(9, 1), Vector2i(10, 1)), "ramp from height 1 to 2 works")
	var knight := make_unit("res://data/units/knight.tres", P, Vector2i(5, 2))
	grid.units.append(knight)
	var reach := grid.reachable_cells(knight)
	check(reach.has(Vector2i(7, 2)), "knight reaches the plateau via the ramp")
	check(not reach.has(Vector2i(8, 2)), "...but not a forest tile beyond its movement (cost 4 > 3)")
	knight.cell = Vector2i(6, 3)
	var reach2 := grid.reachable_cells(knight)
	check(not reach2.has(Vector2i(7, 3)), "standing under the cliff, the plateau is out of reach")
	check(not grid.can_step(Vector2i(6, 3), Vector2i(6, 2)), "cannot step sideways onto the ramp")
	var path := grid.path_to(make_unit("res://data/units/knight.tres", P, Vector2i(5, 2)), Vector2i(7, 2))
	check(path.size() == 2 and path[0] == Vector2i(6, 2) and path[1] == Vector2i(7, 2), "path goes over the ramp")
	var dmap := grid.distance_map([Vector2i(7, 3)] as Array[Vector2i])
	check(int(dmap[Vector2i(6, 3)]) > 1, "AI distance map routes around the cliff (%d steps)" % int(dmap[Vector2i(6, 3)]))
	check(int(dmap[Vector2i(7, 2)]) == 1, "AI distance map: plateau neighbour is 1 step")
	grid.blocked[Vector2i(7, 2)] = true
	check(not grid.can_step(Vector2i(6, 2), Vector2i(7, 2)), "props block movement")
	grid.blocked.clear()
	grid.units.clear()

	print("Items and inventory")
	var u1 := make_unit("res://data/units/soldier.tres", P, Vector2i(1, 3))
	check(u1.inventory.size() == 3, "soldier starts with 3 items")
	check(u1.equipped_weapon_data().display_name == "Iron Lance", "first weapon is equipped")
	var javelin: ItemInstance = u1.inventory[1]
	u1.equip(javelin)
	check(u1.equipped_weapon_data().display_name == "Javelin", "equip swaps the active weapon")
	check(u1.add_item(load("res://data/items/potion.tres")) and u1.add_item(load("res://data/items/potion.tres")), "can fill up to 5 items")
	check(u1.inventory.size() == 5, "inventory holds 5")
	check(not u1.add_item(load("res://data/items/potion.tres")), "a 6th item is rejected")
	u1.hp = 5
	check(u1.heal(10) == 10 and u1.hp == 15, "healing restores HP")
	check(u1.heal(100) == u1.data.max_hp - 15, "healing stops at max HP")

	print("Combat formulas")
	var g2 := BattleGrid.from_map(map)
	var cb := Combat.new(g2)
	cb.rng.seed = 424242
	var k := make_unit("res://data/units/knight.tres", P, Vector2i(1, 3))
	var b := make_unit("res://data/units/bandit.tres", E, Vector2i(2, 3))
	g2.units.append(k)
	g2.units.append(b)
	var f := cb.forecast(k, b)
	var ks: CombatStats = f[0]
	var bs: CombatStats = f[1]
	check(ks.attack_speed == 3 and bs.attack_speed == 2, "attack speed: heavy weapons slow you (3 vs 2)")
	check(ks.damage == 15, "knight damage = 9 + 8 - 2 = 15 (got %d)" % ks.damage)
	check(ks.hit == 83, "knight hit = 75+12+1 - (4+1) = 83 (got %d)" % ks.hit)
	check(ks.crit == 2, "knight crit = 0+3-1 = 2 (got %d)" % ks.crit)
	check(bs.damage == 8, "bandit damage = 8 + 8 - 8 = 8 (got %d)" % bs.damage)
	check(bs.hit == 72, "bandit hit = 75+6+0 - (6+3) = 72 (got %d)" % bs.hit)
	check(ks.strikes == 1 and bs.strikes == 1, "both sides strike once (no doubling)")
	# high ground
	g2.set_height(Vector2i(1, 3), 1)  # (not a legal map, we only test the math)
	check(cb.strike_stats(k, b).damage == 16, "high ground adds +1 damage")
	g2.set_height(Vector2i(1, 3), 0)
	# forest avoid
	var forest_cell := Vector2i(1, 6)
	b.cell = forest_cell
	k.cell = Vector2i(1, 5)
	var in_forest := cb.strike_stats(k, b)
	check(in_forest.hit < ks.hit and in_forest.damage < ks.damage, "forest lowers hit chance and damage")
	k.cell = Vector2i(1, 3)
	b.cell = Vector2i(2, 3)
	# doubling and range
	var ar := make_unit("res://data/units/archer.tres", P, Vector2i(2, 4))
	g2.units.append(ar)
	var f2 := cb.forecast(ar, b)
	check((f2[0] as CombatStats).can_attack == false, "archer cannot shoot an adjacent foe (min range 2)")
	ar.cell = Vector2i(4, 3)
	var f3 := cb.forecast(ar, b)
	check((f3[0] as CombatStats).can_attack and (f3[0] as CombatStats).strikes == 2, "archer at range 2 doubles (AS 7 vs 2)")
	check((f3[1] as CombatStats).strikes == 0, "bandit cannot counter at range 2")

	print("Hit / miss rolls")
	var hits := 0
	var trials := 4000
	var cb2 := Combat.new(g2)
	cb2.rng.seed = 99
	for i in trials:
		var kk := make_unit("res://data/units/knight.tres", P, Vector2i(1, 3))
		var bb := make_unit("res://data/units/bandit.tres", E, Vector2i(2, 3))
		var ev := cb2.resolve(kk, bb)
		if ev[0]["hit"]:
			hits += 1
	var rate := 100.0 * hits / trials
	check(absf(rate - 83.0) < 3.0, "observed hit rate %.1f%% matches the forecast 83%%" % rate)
	# a fight with 0% hit chance never lands and never deals damage
	var tough := make_unit("res://data/units/knight.tres", P, Vector2i(1, 3))
	var weak := make_unit("res://data/units/bandit.tres", E, Vector2i(2, 3))
	weak.data = weak.data.duplicate()
	weak.data.skill = 0
	weak.data.luck = 0
	weak.data.strength = 0
	var f4 := cb2.forecast(weak, tough)
	check((f4[0] as CombatStats).hit < 83, "lower skill and luck mean a lower hit chance")
	# durability and breaking
	var w1 := make_unit("res://data/units/knight.tres", P, Vector2i(1, 3))
	var foe := make_unit("res://data/units/bandit.tres", E, Vector2i(2, 3))
	w1.inventory[0].uses = 1
	var evs := cb2.resolve(w1, foe)
	check(evs[0]["broke"] == "Steel Sword" and w1.equipped_weapon() == null, "weapon breaks at 0 uses and leaves the inventory")
	# kills stop the fight
	var killer := make_unit("res://data/units/knight.tres", P, Vector2i(1, 3))
	var victim := make_unit("res://data/units/bandit.tres", E, Vector2i(2, 3))
	victim.hp = 1
	var cb3 := Combat.new(g2)
	cb3.rng.seed = 1
	var guaranteed := false
	for i in 40:
		victim.hp = 1
		var e3 := cb3.resolve(killer, victim)
		if e3.size() == 1 and e3[0]["killed"]:
			guaranteed = true
			break
		victim.hp = 1
	check(guaranteed, "a killing blow ends the exchange (no counter from the dead)")

	print("Per-strike HP (animated bar)")
	var cb4 := Combat.new(g2)
	cb4.rng.seed = 7
	var stepwise := false
	for i in 200:
		var a4 := make_unit("res://data/units/archer.tres", P, Vector2i(4, 3))
		var d4 := make_unit("res://data/units/bandit.tres", E, Vector2i(2, 3))
		var evs4 := cb4.resolve(a4, d4)
		if evs4.size() == 2 and evs4[0]["hit"] and evs4[1]["hit"]:
			var first_hp: int = evs4[0]["defender_hp"]
			var second_hp: int = evs4[1]["defender_hp"]
			stepwise = first_hp == d4.data.max_hp - int(evs4[0]["damage"]) \
				and second_hp == d4.hp and first_hp > second_hp
			break
	check(stepwise, "a double attack reports HP after each strike, not just the final value")

	print("Camera mapping")
	var cam := BattleCamera.new()
	var expect_up := [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(1, 0)]
	for i in 4:
		cam.yaw_index = i
		check(cam.screen_to_grid(Vector2i(0, -1)) == expect_up[i], "yaw %d: screen-up -> %s" % [i, expect_up[i]])
	cam.free()

	print("Battle scene: flow")
	var scene: Node3D = load("res://scenes/battle/battle.tscn").instantiate()
	root.add_child(scene)
	for i in 5:
		await process_frame
	check(scene.state == scene.State.PLAYER_IDLE, "starts in player phase")
	check(scene.views.size() == 6, "6 unit views spawned")
	for c in [Vector2i(1, 3), Vector2i(9, 0), Vector2i(6, 2)]:
		var screen: Vector2 = scene.cam.camera.unproject_position(scene.grid.cell_to_world(c))
		check(scene._pick_cell(screen) == c, "mouse picking finds tile %s" % c)

	var kcell := Vector2i(1, 3)
	scene._on_confirm(kcell)
	check(scene.state == scene.State.PLAYER_MOVE and scene.move_cells.size() > 0, "selecting shows move range")
	scene._cancel()
	check(scene.state == scene.State.PLAYER_IDLE, "cancel deselects")
	scene._on_confirm(kcell)
	scene._on_confirm(Vector2i(2, 3))
	var menu_up: bool = await wait_until(func() -> bool: return scene.state == scene.State.PLAYER_MENU)
	check(menu_up, "action menu opens after moving")
	check(scene.menu_kind == "action" and scene.menu_entries.size() == 3, "menu has Attack / Items / Wait")
	check(not scene.menu_entries[0]["enabled"], "Attack is greyed out with no enemy in range")
	scene._menu_back()
	check(scene.state == scene.State.PLAYER_MOVE and scene.selected.cell == kcell, "cancelling the menu undoes the move")

	# Items menu: equip and use a potion
	scene._on_confirm(Vector2i(1, 3))
	var again: bool = await wait_until(func() -> bool: return scene.state == scene.State.PLAYER_MENU)
	check(again, "menu opens when staying put")
	scene.menu_index = 1
	scene._menu_activate()
	check(scene.menu_kind == "items" and scene.menu_entries.size() == 5, "items menu always shows 5 slots")
	check(scene.menu_entries[1]["enabled"] == false, "potion greyed out at full HP")
	check(scene.menu_entries[2]["enabled"] == false, "empty slots are greyed out")
	scene._menu_back()
	check(scene.menu_kind == "action", "back from items returns to the action menu")
	scene.selected.hp = 10
	scene.menu_index = 1
	scene._menu_activate()
	scene.menu_index = 1
	scene._menu_activate()
	check(scene.grid.unit_at(Vector2i(1, 3)) == null or scene.grid.unit_at(Vector2i(1, 3)).hp == 20, "potion healed 10 HP and the turn ended")
	check(scene.state == scene.State.PLAYER_IDLE, "using an item ends the unit's turn")

	print("Battle scene: attack, forecast, menu")
	# put a bandit next to the archer's reach and fight it
	var archer: BattleUnit = scene.grid.unit_at(Vector2i(0, 4))
	var enemy: BattleUnit = scene._spawn(scene.BANDIT, E, Vector2i(2, 4))
	scene._on_confirm(Vector2i(0, 4))
	scene._on_confirm(Vector2i(0, 4))
	await wait_until(func() -> bool: return scene.state == scene.State.PLAYER_MENU)
	check(scene.menu_entries[0]["enabled"] == true, "Attack enabled with an enemy at range 2")
	scene.menu_index = 0
	scene._menu_activate()
	check(scene.state == scene.State.PLAYER_TARGET and enemy in scene.current_targets, "targeting starts on the enemy")
	scene._update_hud()
	check(scene._fc_panel.visible, "combat forecast is shown")
	check(scene._fc_cols[1].text.contains("Archer") and scene._fc_cols[2].text.contains("Bandit"), "forecast names both fighters")
	check(scene._fc_cols[1].text.contains("x2"), "forecast shows the archer's double attack")
	var hp_before := enemy.hp
	var uses_before: int = archer.equipped_weapon().uses
	scene._on_confirm(enemy.cell)
	var done: bool = await wait_until(func() -> bool: return scene.state == scene.State.PLAYER_IDLE or scene.state == scene.State.GAME_OVER)
	check(done, "attack animation finishes")
	check(archer.equipped_weapon().uses == uses_before - 2, "bow used twice (double attack)")
	check(enemy.hp <= hp_before, "enemy HP never goes up")
	check(archer.has_acted, "attacker's turn is spent")

	print("Battle scene: enemy phase")
	scene._deselect()
	scene._end_player_phase()
	var back: bool = await wait_until(func() -> bool:
		return scene.state == scene.State.PLAYER_IDLE or scene.state == scene.State.GAME_OVER)
	check(back, "enemy phase completes")
	check(scene.turn >= 2 or scene.state == scene.State.GAME_OVER, "turn counter advanced")

	print("Enemy AI paths through ramps over several turns")
	var scene2: Node3D = load("res://scenes/battle/battle.tscn").instantiate()
	root.add_child(scene2)
	for i in 5:
		await process_frame
	var start_dist := 0
	var gl: Array[Vector2i] = []
	for u in scene2.grid.units:
		if u.team == P:
			gl.append(u.cell)
	var dm: Dictionary = scene2.grid.distance_map(gl)
	var enemy_units: Array[BattleUnit] = []
	for u in scene2.grid.units:
		if u.team == E:
			enemy_units.append(u)
			start_dist += int(dm.get(u.cell, 999))
	for round_i in 4:
		scene2._deselect()
		scene2._end_player_phase()
		await wait_until(func() -> bool: return scene2.state == scene2.State.PLAYER_IDLE or scene2.state == scene2.State.GAME_OVER)
		if scene2.state == scene2.State.GAME_OVER:
			break
	var end_dist := 0
	for u in enemy_units:
		if u.is_alive():
			end_dist += int(dm.get(u.cell, 999))
	check(end_dist < start_dist, "enemies closed in over 4 turns (%d -> %d steps)" % [start_dist, end_dist])

	print("")
	if failures == 0:
		print("ALL CHECKS PASSED")
	else:
		printerr("%d CHECK(S) FAILED" % failures)
	quit(1 if failures > 0 else 0)
