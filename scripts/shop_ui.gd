extends CanvasLayer
## shop_ui: the POWER-UPS perk shop, a paused-style overlay on the frozen run
## (Slice 3: the real table — 4 category columns x 3 tier rows, read straight
## off perk_tree.CATEGORIES).
##
## Layout follows .hermes/plans/roguelike/mockups/shop.html: header with the
## wallet on the right, one card per perk (name / desc / cost button), a chevron
## marking the tier chain, GO RACING bottom-right. Owned rows are permanent and
## tinted green; the next tier is dimmed + LOCKED until perk_tree.tier_ok says
## otherwise; an affordable unlocked row gets a BUY button.
## Talks to meta_state only; emits `closed` when GO RACING is pressed.

signal closed

const PerkTreeScript := preload("res://scripts/perk_tree.gd")
const UiSkin := preload("res://scripts/ui_skin.gd")

const CARD_FILL := Color(0.075, 0.08, 0.1, 1.0)

var meta: RefCounted = null
var _wallet_label: Label
# id -> {panel, name, desc, button, perk}
var _rows := {}
var _built := false
var _shop_shotted := false

## (re)build the screen for this meta instance, then refresh every row.
func open(m: RefCounted) -> void:
	meta = m
	if not _built:
		_build()
		_built = true
	_refresh()

func _build() -> void:
	UiSkin.install()
	var dim := ColorRect.new()
	dim.color = Color(UiSkin.INK, 0.93)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 44)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 20)
	margin.add_child(col)

	# head: title left, wallet right (mockup .head)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 40)
	col.add_child(head)
	var title := Label.new()
	title.text = "POWER-UPS — WHAT YOU BUY IS FOREVER"
	UiSkin.heading(title, 50)          # red is kept for what can be bought
	title.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	_wallet_label = Label.new()
	_wallet_label.add_theme_font_override("font", UiSkin.mono(800))
	_wallet_label.add_theme_font_size_override("font_size", 34)
	_wallet_label.add_theme_color_override("font_color", UiSkin.GREEN)
	_wallet_label.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(_wallet_label)

	# grid: one column per category, in CATEGORIES order — so the ENGINE column
	# is first, which is what the loop probe's first-BUY-button click relies on
	var grid := HBoxContainer.new()
	grid.add_theme_constant_override("separation", 18)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(grid)
	for cat in PerkTreeScript.CATEGORIES:
		grid.add_child(_column(String(cat), PerkTreeScript.CATEGORIES[cat] as Array))

	var exit_row := HBoxContainer.new()
	col.add_child(exit_row)
	var exit_spacer := Control.new()
	exit_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	exit_row.add_child(exit_spacer)
	var go := Button.new()
	go.text = "GO RACING >>"
	go.custom_minimum_size = Vector2(320, 64)
	go.add_theme_font_size_override("font_size", 26)
	UiSkin.primary(go)
	go.pressed.connect(_on_go_racing)
	exit_row.add_child(go)

## One category column: header + a card per tier row, chevrons between rows.
func _column(cat: String, perks: Array) -> Control:
	var box := VBoxContainer.new()
	box.name = "Cat_%s" % cat.to_upper()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	var head := Label.new()
	head.text = cat.to_upper()
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiSkin.heading(head, 28, UiSkin.MUTED)
	box.add_child(head)
	for i in perks.size():
		var perk: Dictionary = perks[i]
		box.add_child(_card(perk))
		if i < perks.size() - 1:
			var chev := Label.new()
			chev.text = "↓"
			chev.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			chev.add_theme_font_size_override("font_size", 18)
			chev.add_theme_color_override("font_color", UiSkin.DIM)
			box.add_child(chev)
	return box

## One perk card: name + desc, plus the cost/OWNED/LOCKED button.
func _card(perk: Dictionary) -> Control:
	var id := String(perk["id"])
	var panel := PanelContainer.new()
	panel.name = "Perk_%s" % id
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL   # three tiers share the column height
	var sb := UiSkin.box(CARD_FILL, UiSkin.LINE, 2, 8, 16.0, 14.0)
	panel.add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	var name_lbl := Label.new()
	name_lbl.text = String(perk["name"])
	name_lbl.add_theme_font_override("font", UiSkin.mono(700))
	name_lbl.add_theme_font_size_override("font_size", 21)
	box.add_child(name_lbl)
	var desc_lbl := Label.new()
	desc_lbl.text = String(perk["desc"])
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL   # pins the button to the card foot
	desc_lbl.add_theme_font_size_override("font_size", 16)
	desc_lbl.add_theme_color_override("font_color", UiSkin.MUTED)
	box.add_child(desc_lbl)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 42)
	btn.add_theme_font_size_override("font_size", 18)
	btn.pressed.connect(_buy.bind(id))
	box.add_child(btn)
	_rows[id] = {"panel": panel, "name": name_lbl, "desc": desc_lbl,
		"button": btn, "style": sb, "perk": perk}
	return panel

## meta.buy -> refresh rows + wallet. Purchases are saved immediately: the GO
## RACING reload re-enters main._ready, which re-reads the save and re-applies
## the tree to a fresh tuning (no process-static carry-over).
func _buy(id: String) -> void:
	if meta == null:
		return
	var row: Dictionary = _rows.get(id, {})
	if row.is_empty():
		return
	if meta.buy(row["perk"]):
		meta.save_now()
		_play_buy_blip()
	_refresh()

## Slice 6: one synth blip on a successful buy (no audio assets yet — the
## engine/siren are runtime-synthesized too). COPSLOP_QUIET suppresses it.
func _play_buy_blip() -> void:
	if OS.has_environment("COPSLOP_QUIET"):
		return
	var rate := 22050
	var n := int(rate * 0.16)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var f := 660.0 if t < 0.07 else 990.0
		var env := minf(1.0, t * 40.0) * minf(1.0, (0.16 - t) * 12.0)
		var s := sin(TAU * f * t) * 0.28 * env
		bytes.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32000))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = bytes
	var pl := AudioStreamPlayer.new()
	pl.stream = stream
	add_child(pl)
	pl.play()
	pl.finished.connect(pl.queue_free)

func _on_go_racing() -> void:
	emit_signal("closed")

func _refresh() -> void:
	if meta == null:
		return
	_wallet_label.text = "WALLET   $%d" % int(meta.wallet)
	for id in _rows:
		var row: Dictionary = _rows[id]
		var perk: Dictionary = row["perk"]
		var btn: Button = row["button"]
		var name_lbl: Label = row["name"]
		var desc_lbl: Label = row["desc"]
		var sb: StyleBoxFlat = row["style"]
		var cost := int(perk["cost"])
		name_lbl.text = String(perk["name"])
		# four states, each with its own border, button and text weight:
		#   OWNED green  |  BUY red + filled button  |  short of cash: amber price
		#   LOCKED: greyed, but the description stays readable for planning
		var border := UiSkin.LINE
		var fill := CARD_FILL
		var name_color := UiSkin.TEXT
		var desc_color := UiSkin.MUTED
		var price_color := UiSkin.MUTED
		btn.disabled = true
		for key in ["normal", "hover", "pressed"]:
			btn.remove_theme_stylebox_override(key)
		if meta.owns(id):
			# permanent: owned-ness comes from the save file (meta.perks)
			name_lbl.text = "%s   OWNED" % String(perk["name"])
			btn.text = "OWNED"
			border = UiSkin.GREEN
			fill = Color(0.07, 0.15, 0.11, 1.0)
			price_color = UiSkin.GREEN
		elif not PerkTreeScript.tier_ok(id, meta.perks):
			btn.text = "LOCKED  $%d" % cost
			border = Color(UiSkin.LINE, 0.55)
			fill = Color(0.05, 0.055, 0.07, 1.0)
			name_color = UiSkin.MUTED
			desc_color = UiSkin.DIM.lightened(0.25)
			price_color = UiSkin.DIM.lightened(0.25)
		elif meta.can_buy(perk):
			btn.text = "BUY  $%d" % cost
			btn.disabled = false
			border = UiSkin.RED
			fill = Color(0.12, 0.07, 0.075, 1.0)
			UiSkin.primary(btn)
		else:
			# unlocked but out of reach: the price, and how far off it is
			btn.text = "$%d  ·  $%d short" % [cost, cost - int(meta.wallet)]
			price_color = UiSkin.AMBER
		sb.border_color = border
		sb.bg_color = fill
		name_lbl.add_theme_color_override("font_color", name_color)
		desc_lbl.add_theme_color_override("font_color", desc_color)
		btn.add_theme_color_override("font_disabled_color", price_color)
	# dev shot hook (slice-3 proof): AFTER button text is written, two frames
	# out, save the built shop to /tmp/cop_slop_shop.png.
	if OS.has_environment("COPSLOP_SHOT_SHOP") and not _shop_shotted:
		_shop_shotted = true
		await get_tree().process_frame
		await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png("/tmp/cop_slop_shop.png")
		print("[shopshot] saved /tmp/cop_slop_shop.png")
