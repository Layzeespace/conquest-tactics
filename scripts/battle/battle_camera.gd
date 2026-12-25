class_name BattleCamera
extends Node3D
## Orthographic tactics camera that orbits in 90-degree steps and glides
## toward `focus`. Structure: this node (yaw + position) -> arm (pitch) -> Camera3D.

const PITCH_DEG := -40.0
const ARM_LENGTH := 40.0
const MIN_SIZE := 5.0
const MAX_SIZE := 18.0

var camera: Camera3D
var yaw_index: int = 0
var focus: Vector3 = Vector3.ZERO

var _arm: Node3D
var _tween: Tween


func _ready() -> void:
	_arm = Node3D.new()
	_arm.rotation_degrees.x = PITCH_DEG
	add_child(_arm)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 9.0
	camera.near = 0.1
	camera.far = 150.0
	camera.position = Vector3(0, 0, ARM_LENGTH)
	_arm.add_child(camera)
	camera.current = true


func _process(delta: float) -> void:
	position = position.lerp(focus, 1.0 - exp(-10.0 * delta))


func snap_to(p: Vector3) -> void:
	focus = p
	position = p


func rotate_view(dir: int) -> void:
	yaw_index += dir
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "rotation_degrees:y", float(yaw_index * 90), 0.25) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func zoom_by(amount: float) -> void:
	camera.size = clampf(camera.size + amount, MIN_SIZE, MAX_SIZE)


## Converts a direction on screen (x right, y DOWN) into a grid direction,
## given how far the camera has been rotated.
func screen_to_grid(d: Vector2i) -> Vector2i:
	var a := deg_to_rad(90.0 * yaw_index)
	var right := Vector2(cos(a), -sin(a))
	var up := Vector2(-sin(a), -cos(a))
	return Vector2i((right * d.x + up * -d.y).round())
