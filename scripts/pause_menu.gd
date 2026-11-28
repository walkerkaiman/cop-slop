extends CanvasLayer
## pause_menu: ESC/P pauses the run and pops this overlay. Built in code like
## the shop (no scene assets). PROCESS_MODE_ALWAYS so it runs while the tree
## is paused; everything else freezes.
##
## Sections: SYSTEM (resume / restart / quit), SAVE (meta.save_now), SETTINGS
## (master volume, persisted to user://settings.json via game_settings.gd).
## Ignored while the shop overlay is open — the shop owns the pause state.

const SettingsScript := preload("res://scripts/game_settings.gd")
const UiSkin := preload("res://scripts/ui_skin.gd")

var meta: RefCounted = null       # main hands its meta_state instance
var _panel: Control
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

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu"):
		get_viewport().set_input_as_handled()
		_toggle()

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

func _quit_game() -> void:
	get_tree().paused = false
	get_tree().quit()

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
	box.add_child(_menu_button("QUIT TO DESKTOP", _quit_game))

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

func _menu_button(label: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(0, 56)
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(action)
	return b
