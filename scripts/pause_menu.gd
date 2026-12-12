extends CanvasLayer
## pause_menu: ESC/P pauses the run and pops this overlay. Built in code like
## the shop (no scene assets). PROCESS_MODE_ALWAYS so it runs while the tree
## is paused; everything else freezes.
##
## Sections: SYSTEM (resume / restart), SAVE (meta.save_now), SETTINGS
## (master volume, persisted to user://settings.json via game_settings.gd).
## Ignored while the shop overlay is open — the shop owns the pause state.

const SettingsScript := preload("res://scripts/game_settings.gd")
const UiSkin := preload("res://scripts/ui_skin.gd")

var meta: RefCounted = null       # main hands its meta_state instance
var _panel: Control
signal idle_expired
var idle_seconds := 0.0
var _last_activity := 0
var _open := false
var _saved_lbl: Label
var _slider: HSlider
var _master := 1.0

func _ready() -> void:
	layer = 20
	_master = float(SettingsScript.load_all().get("master", 1.0))
	SettingsScript.apply_master(_master)   # boot restores persisted volume
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false
	# dev shot hook: auto-open ~2 s after boot and save /tmp/cop_slop_pause.png
	if OS.has_environment("COPSLOP_SHOT_PAUSE"):
		_auto_pause_shot()

func _auto_pause_shot() -> void:
	await get_tree().create_timer(2.0).timeout
	_toggle()
	await get_tree().process_frame
	await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png("/tmp/cop_slop_pause.png")
	print("[pauseshot] saved /tmp/cop_slop_pause.png")

const Cabinet := preload("res://scripts/cabinet.gd")
var _nav := Cabinet.new()
var _options: Array[Control] = []

const DRIVE_ACTIONS := ["throttle", "brake", "steer_left", "steer_right"]
var _watching := false

func _enter_tree() -> void:
	# Before any node (shop, card, HUD) can swallow the event.
	get_window().window_input.connect(_on_window_input)

func _on_window_input(event: InputEvent) -> void:
	if Cabinet.active(event): _last_activity = Time.get_ticks_msec()

## Walk-away timer. Counts down while the pause menu or shop is up, and while
## a live run is being driven by nobody. A held stick or pedal is not idle.
func _is_unattended() -> bool:
	var main := get_parent()
	if OS.has_environment("COPSLOP_AUTO") or get_tree().get_first_node_in_group("intro_video") != null:
		return false
	if _open or main.get_node_or_null("ShopLayer") != null:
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
		_open = false
		_watching = false
		get_tree().paused = false
		idle_expired.emit()

func _input(event: InputEvent) -> void:
	var main := get_parent()
	if main.get_node_or_null("Attract") != null or main.get_node_or_null("ShopLayer") != null \
			or main.get_node_or_null("BustLayer") != null or get_tree().get_first_node_in_group("intro_video") != null:
		return
	if event.is_action_pressed("pause_menu") or (not _open and Cabinet.confirm(event) and (event is InputEventJoypadButton or event.keycode != KEY_SPACE)):
		get_viewport().set_input_as_handled()
		_toggle()
		return
	if not _open or event is InputEventMouse: return
	get_viewport().set_input_as_handled()
	var selected := maxi(0, _options.find(get_viewport().gui_get_focus_owner()))
	var move := _nav.read_move(event)
	if move.y:
		_options[posmod(selected + move.y, _options.size())].grab_focus()
	elif move.x and _options[selected] == _slider:
		_slider.value += move.x * _slider.step
	elif Cabinet.confirm(event):
		if _options[selected] is Button: (_options[selected] as Button).pressed.emit()
		else: _options[0].grab_focus()

func _toggle() -> void:
	if get_tree() == null:
		return
	if not _open and get_node_or_null("../ShopLayer") != null:
		return  # shop owns the freeze; ESC there belongs to its own flow
	_open = not _open
	visible = _open
	get_tree().paused = _open
	var hud_layer := get_node_or_null("../HudLayer") as CanvasLayer
	if hud_layer != null:
		hud_layer.visible = not _open   # the menu owns the screen; no readouts ghosting behind it
	if _open:
		_last_activity = Time.get_ticks_msec()
		_nav = Cabinet.new()
		_options[0].grab_focus()
	else:
		get_viewport().gui_release_focus()
		# Flos caches input edges. Do not resume with a stale held throttle.
		for action in ["throttle", "brake", "steer_left", "steer_right", "handbrake"]:
			if get_parent().has_method("_auto_act"): get_parent()._auto_act(action, false)
	if _open and _saved_lbl != null:
		_saved_lbl.text = "wallet $%d   runs %d   best %d:%02d" % [
			int(meta.wallet) if meta != null else 0,
			int(meta.runs) if meta != null else 0,
			int(meta.best_survival) / 60 if meta != null else 0,
			int(meta.best_survival) % 60 if meta != null else 0]

## Settings seam: master volume slider (0..1) -> Master bus + persisted.
func _set_master_volume(v: float) -> void:
	_master = clampf(v, 0.0, 1.0)
	SettingsScript.apply_master(_master)
	SettingsScript.save_all({master = _master})

func _resume() -> void:
	_toggle()  # only when open; closing unpauses

func _restart_run() -> void:
	_open = false
	visible = false
	get_tree().paused = false
	get_tree().reload_current_scene()

func _do_save() -> void:
	if meta != null:
		meta.save_now()
	if _saved_lbl != null:
		_saved_lbl.text = "SAVED"
	# wallet line returns on next open; keep it simple
	meta = meta  # no-op, keeps lints quiet

# ---------- layout ----------

func _build() -> void:
	_panel = Control.new()
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_panel)
	UiSkin.install()
	var dim := ColorRect.new()
	dim.color = Color(UiSkin.INK, 0.8)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.add_child(center)
	# one framed card holds everything, settings included
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiSkin.box(Color(UiSkin.INK, 0.96), UiSkin.LINE, 2, 10, 44.0, 34.0))
	center.add_child(card)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(520, 0)
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)

	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiSkin.heading(title, 72)          # neutral: pausing is not a failure state
	box.add_child(title)

	var stat := Label.new()
	stat.name = "Stats"
	stat.text = ""
	stat.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stat.add_theme_font_size_override("font_size", 18)
	stat.add_theme_color_override("font_color", UiSkin.MUTED)
	box.add_child(stat)
	_saved_lbl = stat

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	box.add_child(gap)
	var resume := _menu_button("RESUME", _resume)
	UiSkin.primary(resume)
	box.add_child(resume)
	box.add_child(_menu_button("SAVE", _do_save))
	box.add_child(_menu_button("RESTART RUN", _restart_run))
	# No exit-to-desktop button on the public cabinet.

	var sethead := Label.new()
	sethead.text = "SETTINGS"
	sethead.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiSkin.heading(sethead, 28, UiSkin.MUTED)
	var rule := HSeparator.new()
	rule.add_theme_constant_override("separation", 22)
	box.add_child(rule)
	box.add_child(sethead)

	var volrow := HBoxContainer.new()
	volrow.add_theme_constant_override("separation", 12)
	box.add_child(volrow)
	var vlab := Label.new()
	vlab.text = "MASTER"
	vlab.custom_minimum_size = Vector2(130, 0)
	volrow.add_child(vlab)
	_slider = HSlider.new()
	_slider.min_value = 0.0
	_slider.max_value = 1.0
	_slider.step = 0.05
	_slider.value = _master
	_slider.custom_minimum_size = Vector2(300, 28)
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.value_changed.connect(_set_master_volume)
	volrow.add_child(_slider)
	_slider.add_theme_stylebox_override("focus", UiSkin.cabinet_focus())
	_options.append(_slider)

func _menu_button(label: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(0, 56)
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(action)
	b.add_theme_stylebox_override("focus", UiSkin.cabinet_focus())
	_options.append(b)
	return b
