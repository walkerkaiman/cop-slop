extends Node
## Walk-away timer for the cabinet. Counts down while the shop is open or a
## live run is being driven by nobody, then asks main to fall back to the
## title. A held stick or pedal is not idle. Runs while the tree is paused
## (the shop freezes the world).

signal idle_expired
const Cabinet := preload("res://scripts/cabinet.gd")
const DRIVE_ACTIONS := ["throttle", "brake", "steer_left", "steer_right"]

var idle_seconds := 0.0
var _last_activity := 0
var _watching := false

func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Before any node (shop, card, HUD) can swallow the event.
	get_window().window_input.connect(_on_window_input)

func _on_window_input(event: InputEvent) -> void:
	if Cabinet.active(event): _last_activity = Time.get_ticks_msec()

func _is_unattended() -> bool:
	var main := get_parent()
	if OS.has_environment("COPSLOP_AUTO") or get_tree().get_first_node_in_group("intro_video") != null:
		return false
	if main.get_node_or_null("ShopLayer") != null:
		return true
	if main.get_node_or_null("Attract") != null or main.get_node_or_null("BustLayer") != null:
		return false  # the title and the end card run their own demo timer
	return main.get("car") != null and not main.get("caught") and not main.get("_attract_on")

func _process(_delta: float) -> void:
	if idle_seconds <= 0:
		return
	var now := Time.get_ticks_msec()
	var watching := _is_unattended()
	for action in DRIVE_ACTIONS:
		if Input.is_action_pressed(action): _last_activity = now
	if watching and not _watching: _last_activity = now
	_watching = watching
	if watching and now - _last_activity > idle_seconds * 1000.0:
		_watching = false
		get_tree().paused = false
		idle_expired.emit()
