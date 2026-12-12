extends RefCounted
## One cabinet action. Gamepads use the south button by default; encoders can
## instead report a different zero-based button or keyboard Space/Enter.
static var _configured := false
static var button := int(JOY_BUTTON_A)
var _held := Vector2i.ZERO

static func install() -> void:
	if _configured: return
	_configured = true
	var setting := OS.get_environment("COPSLOP_BUTTON")
	if setting.is_valid_int() and setting.to_int() >= 0:
		button = setting.to_int()
	for spec in [["throttle",JOY_AXIS_LEFT_Y,-1,JOY_BUTTON_DPAD_UP],
			["brake",JOY_AXIS_LEFT_Y,1,JOY_BUTTON_DPAD_DOWN],
			["steer_left",JOY_AXIS_LEFT_X,-1,JOY_BUTTON_DPAD_LEFT],
			["steer_right",JOY_AXIS_LEFT_X,1,JOY_BUTTON_DPAD_RIGHT]]:
		var motion := InputEventJoypadMotion.new()
		motion.device = -1
		motion.axis = spec[1]
		motion.axis_value = spec[2]
		InputMap.action_add_event(spec[0], motion)
		var pad := InputEventJoypadButton.new()
		pad.device = -1
		pad.button_index = spec[3]
		InputMap.action_add_event(spec[0], pad)

static func confirm(e: InputEvent) -> bool:
	if e is InputEventJoypadButton:
		return e.pressed and e.button_index == button
	return e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]

static func active(e: InputEvent) -> bool:
	if e is InputEventJoypadMotion:
		return e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y] and absf(e.axis_value) >= 0.55
	return e.is_pressed() and not e.is_echo() and (e is InputEventKey or e is InputEventJoypadButton or e is InputEventMouseButton)

## One move per detent. Consume even the neutral and held samples so Godot
## can't apply a second ui_left/ui_accept to a different focused control.
func read_move(e: InputEvent) -> Vector2i:
	if e is InputEventJoypadMotion and e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		var axis := int(e.axis)
		if absf(e.axis_value)<0.3: _held[axis] = 0
		if absf(e.axis_value)<0.55 or _held[axis]==signf(e.axis_value): return Vector2i.ZERO
		_held[axis] = int(signf(e.axis_value))
		return Vector2i(_held.x,0) if axis==0 else Vector2i(0,_held.y)
	if not active(e): return Vector2i.ZERO
	if e is InputEventKey:
		match e.keycode:
			KEY_LEFT, KEY_A: return Vector2i.LEFT
			KEY_RIGHT, KEY_D: return Vector2i.RIGHT
			KEY_UP, KEY_W: return Vector2i.UP
			KEY_DOWN, KEY_S: return Vector2i.DOWN
	if e is InputEventJoypadButton:
		match e.button_index:
			JOY_BUTTON_DPAD_LEFT: return Vector2i.LEFT
			JOY_BUTTON_DPAD_RIGHT: return Vector2i.RIGHT
			JOY_BUTTON_DPAD_UP: return Vector2i.UP
			JOY_BUTTON_DPAD_DOWN: return Vector2i.DOWN
	return Vector2i.ZERO
