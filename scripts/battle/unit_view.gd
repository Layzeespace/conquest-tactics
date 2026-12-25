class_name UnitView
extends Node3D
## The 3D presentation of one BattleUnit: a screen-facing pixel sprite
## (billboard, stays upright), a team-colored base ring and an HP bar.
## The node's origin sits on the tile surface.

const PIXEL := 1.0 / 16.0  # 16 sprite pixels = 1 tile

var unit: BattleUnit
var sprite: Sprite3D
var hp_sprite: Sprite3D
var base_ring: MeshInstance3D

var _rest_y: float = 0.0
var _dimmed: bool = false
var _hp_tex: ImageTexture
var _bob: Tween


func setup(p_unit: BattleUnit, team_color: Color) -> void:
	unit = p_unit
	var data := unit.data
	var tex: Texture2D = data.sprite
	if tex == null:
		var weapon := unit.equipped_weapon_data()
		tex = PixelArt.unit_texture(team_color, data.accent_color, weapon != null and weapon.max_range > 1)
	var height := tex.get_height() * PIXEL

	# Team-colored ring on the ground.
	base_ring = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(0.9, 0.9)
	base_ring.mesh = plane
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_texture = PixelArt.circle_texture()
	ring_mat.albedo_color = Color(team_color.r, team_color.g, team_color.b, 0.6)
	ring_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	base_ring.material_override = ring_mat
	base_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	base_ring.position.y = 0.03
	add_child(base_ring)

	# The character: always faces the screen, never tilts.
	sprite = Sprite3D.new()
	sprite.texture = tex
	sprite.pixel_size = PIXEL
	sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.shaded = false
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rest_y = height * 0.5
	sprite.position.y = _rest_y
	add_child(sprite)

	# HP bar floating above the head.
	_hp_tex = ImageTexture.create_from_image(PixelArt.hp_bar_image(1.0))
	hp_sprite = Sprite3D.new()
	hp_sprite.texture = _hp_tex
	hp_sprite.pixel_size = PIXEL * 0.75
	hp_sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	hp_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	hp_sprite.shaded = false
	hp_sprite.no_depth_test = true
	hp_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hp_sprite.position.y = height + 0.22
	add_child(hp_sprite)


## Redraw the HP bar. Pass `hp` to show a specific value (used to step the bar down
## one strike at a time); otherwise the unit's current HP is shown.
func refresh_hp(hp: int = -1) -> void:
	var shown := unit.hp if hp < 0 else hp
	_hp_tex.update(PixelArt.hp_bar_image(float(shown) / float(unit.data.max_hp)))


func set_dimmed(on: bool) -> void:
	_dimmed = on
	sprite.modulate = _base_modulate()


func set_selected(on: bool) -> void:
	if _bob != null and _bob.is_valid():
		_bob.kill()
	sprite.position.y = _rest_y
	if on:
		_bob = create_tween().set_loops()
		_bob.tween_property(sprite, "position:y", _rest_y + 0.07, 0.3).set_trans(Tween.TRANS_SINE)
		_bob.tween_property(sprite, "position:y", _rest_y, 0.3).set_trans(Tween.TRANS_SINE)


func hop_to(target: Vector3, duration: float = 0.14) -> void:
	var start := position
	var tw := create_tween()
	tw.tween_method(_hop_step.bind(start, target), 0.0, 1.0, duration)
	await tw.finished
	position = target


func _hop_step(t: float, a: Vector3, b: Vector3) -> void:
	position = a.lerp(b, t) + Vector3.UP * sin(t * PI) * 0.18


func lunge(toward: Vector3) -> void:
	var start := position
	var dir := toward - position
	dir.y = 0.0
	dir = dir.normalized()
	var tw := create_tween()
	tw.tween_property(self, "position", start + dir * 0.35, 0.08)
	tw.tween_property(self, "position", start, 0.12)
	await tw.finished


func flash() -> void:
	sprite.modulate = Color(1.0, 0.25, 0.25)
	create_tween().tween_property(sprite, "modulate", _base_modulate(), 0.3)


func die() -> void:
	set_selected(false)
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED  # allow smooth fading
	base_ring.visible = false
	hp_sprite.visible = false
	var tw := create_tween()
	tw.tween_property(sprite, "modulate:a", 0.0, 0.45)
	await tw.finished
	queue_free()


func _base_modulate() -> Color:
	return Color(0.55, 0.55, 0.6) if _dimmed else Color.WHITE
