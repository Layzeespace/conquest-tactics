class_name PixelArt
extends RefCounted
## Generates placeholder pixel art in code, and fixes up imported 3D models
## (e.g. from Blockbench) so their textures stay crisp.

static func _fill(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in h:
		for xx in w:
			img.set_pixel(x + xx, y + yy, c)


## 16x19 placeholder character: team-colored body, class-colored accent.
static func unit_texture(body: Color, accent: Color, ranged: bool) -> ImageTexture:
	var img := Image.create_empty(16, 19, false, Image.FORMAT_RGBA8)
	var outline := Color(0.08, 0.06, 0.1)
	var skin := Color(0.96, 0.78, 0.62)
	var legs := body.darkened(0.45)
	_fill(img, 5, 0, 6, 6, outline)
	_fill(img, 6, 1, 4, 4, skin)
	_fill(img, 6, 1, 4, 2, accent)
	_fill(img, 4, 6, 8, 8, outline)
	_fill(img, 5, 7, 6, 6, body)
	_fill(img, 5, 11, 6, 1, accent)
	_fill(img, 3, 7, 1, 5, skin)
	_fill(img, 12, 7, 1, 5, skin)
	_fill(img, 5, 14, 7, 5, outline)
	_fill(img, 6, 14, 2, 4, legs)
	_fill(img, 9, 14, 2, 4, legs)
	if ranged:
		_fill(img, 13, 4, 1, 9, Color(0.55, 0.36, 0.18))  # bow
		_fill(img, 14, 5, 1, 7, Color(0.9, 0.9, 0.9))     # string
	else:
		_fill(img, 13, 2, 1, 8, Color(0.85, 0.88, 0.95))  # blade
		_fill(img, 12, 10, 3, 1, accent)                  # guard
	return ImageTexture.create_from_image(img)


static func hp_bar_image(fraction: float) -> Image:
	var img := Image.create_empty(18, 4, false, Image.FORMAT_RGBA8)
	_fill(img, 0, 0, 18, 4, Color(0.05, 0.05, 0.08))
	_fill(img, 1, 1, 16, 2, Color(0.25, 0.25, 0.3))
	var w := clampi(roundi(16.0 * fraction), 0, 16)
	if fraction > 0.0:
		w = maxi(w, 1)
	var col := Color(0.3, 0.9, 0.35)
	if fraction < 0.3:
		col = Color(0.95, 0.3, 0.25)
	elif fraction < 0.6:
		col = Color(0.95, 0.8, 0.25)
	_fill(img, 1, 1, w, 2, col)
	return img


## White tile texture with faint noise and a darker edge; tinted per terrain.
static func tile_top_texture() -> ImageTexture:
	var img := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for y in 16:
		for x in 16:
			var v := 1.0 - rng.randf() * 0.06
			if x == 0 or y == 0 or x == 15 or y == 15:
				v -= 0.10
			img.set_pixel(x, y, Color(v, v, v, 1.0))
	return ImageTexture.create_from_image(img)


## Translucent filled square with a solid border (movement / target highlights).
static func overlay_texture() -> ImageTexture:
	var img := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			var edge := x == 0 or y == 0 or x == 15 or y == 15
			img.set_pixel(x, y, Color(1, 1, 1, 1.0 if edge else 0.4))
	return ImageTexture.create_from_image(img)


## Four corner brackets (the cursor).
static func cursor_texture() -> ImageTexture:
	var img := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	var c := Color(1, 1, 1, 1)
	for i in 5:
		for t in 2:
			for corner in [Vector2i(0, 0), Vector2i(15, 0), Vector2i(0, 15), Vector2i(15, 15)]:
				var sx := 1 if corner.x == 0 else -1
				var sy := 1 if corner.y == 0 else -1
				img.set_pixel(corner.x + sx * i, corner.y + sy * t, c)
				img.set_pixel(corner.x + sx * t, corner.y + sy * i, c)
	return ImageTexture.create_from_image(img)


static func circle_texture() -> ImageTexture:
	var img := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			var dx := (x - 7.5) / 7.5
			var dy := (y - 7.5) / 7.5
			if dx * dx + dy * dy <= 1.0:
				img.set_pixel(x, y, Color(1, 1, 1, 1))
	return ImageTexture.create_from_image(img)


## Simple box-built stand-ins for props until real Blockbench models exist.
static func placeholder_prop(kind: String) -> Node3D:
	var root := Node3D.new()
	match kind:
		"tree":
			_add_box(root, Vector3(0.2, 0.5, 0.2), Vector3(0, 0.25, 0), Color(0.42, 0.28, 0.15))
			_add_box(root, Vector3(0.7, 0.55, 0.7), Vector3(0, 0.78, 0), Color(0.2, 0.5, 0.22))
			_add_box(root, Vector3(0.45, 0.4, 0.45), Vector3(0, 1.22, 0), Color(0.25, 0.58, 0.26))
		_:
			_add_box(root, Vector3(0.7, 0.4, 0.6), Vector3(0, 0.2, 0), Color(0.5, 0.5, 0.54))
			_add_box(root, Vector3(0.4, 0.3, 0.4), Vector3(0.12, 0.5, 0.05), Color(0.58, 0.58, 0.62))
	return root


static func _add_box(parent: Node3D, size: Vector3, pos: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)


## Force nearest-neighbour filtering on every material under `node`,
## so pixel-art textures on imported 3D models don't get blurry.
static func apply_nearest(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for s in mi.get_surface_override_material_count():
			var mat := mi.get_active_material(s)
			if mat is BaseMaterial3D:
				var m := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
				m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				mi.set_surface_override_material(s, m)
	for child in node.get_children():
		apply_nearest(child)
