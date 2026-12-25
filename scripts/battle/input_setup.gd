class_name InputSetup
extends RefCounted
## Registers the game's input actions (keyboard + DualSense/gamepad) in code.
## Safe to call more than once. Gamepad names follow Godot's layout:
## Cross = JOY_BUTTON_A, Circle = B, Square = X, Triangle = Y,
## L1/R1 = shoulders, Options = Start, Create = Back, L2/R2 = trigger axes.

static func ensure_actions() -> void:
	if InputMap.has_action("confirm"):
		return
	_add("cursor_up", [_key(KEY_W), _key(KEY_UP), _button(JOY_BUTTON_DPAD_UP), _axis(JOY_AXIS_LEFT_Y, -1.0)])
	_add("cursor_down", [_key(KEY_S), _key(KEY_DOWN), _button(JOY_BUTTON_DPAD_DOWN), _axis(JOY_AXIS_LEFT_Y, 1.0)])
	_add("cursor_left", [_key(KEY_A), _key(KEY_LEFT), _button(JOY_BUTTON_DPAD_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)])
	_add("cursor_right", [_key(KEY_D), _key(KEY_RIGHT), _button(JOY_BUTTON_DPAD_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)])
	_add("confirm", [_key(KEY_ENTER), _key(KEY_KP_ENTER), _button(JOY_BUTTON_A)])           # Cross
	_add("cancel", [_key(KEY_ESCAPE), _key(KEY_BACKSPACE), _button(JOY_BUTTON_B)])          # Circle
	_add("wait", [_key(KEY_SPACE), _button(JOY_BUTTON_X)])                                   # Square
	_add("cycle_unit", [_key(KEY_TAB), _button(JOY_BUTTON_Y)])                               # Triangle
	_add("end_turn", [_key(KEY_T), _button(JOY_BUTTON_START)])                               # Options
	_add("rotate_left", [_key(KEY_Q), _button(JOY_BUTTON_LEFT_SHOULDER)])                    # L1
	_add("rotate_right", [_key(KEY_E), _button(JOY_BUTTON_RIGHT_SHOULDER)])                  # R1
	_add("zoom_in", [_key(KEY_EQUAL), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)])                   # R2
	_add("zoom_out", [_key(KEY_MINUS), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)])                   # L2
	_add("restart", [_key(KEY_R), _button(JOY_BUTTON_BACK)])                                 # Create


static func _add(action: String, events: Array, deadzone: float = 0.5) -> void:
	InputMap.add_action(action, deadzone)
	for e in events:
		InputMap.action_add_event(action, e)


static func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e


static func _button(index: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = -1
	e.button_index = index
	return e


static func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.device = -1
	e.axis = axis
	e.axis_value = value
	return e
