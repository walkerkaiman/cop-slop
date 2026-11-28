extends CanvasLayer
## shop_ui: "THE TREE" perk shop, a paused-style overlay on the frozen run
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
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.01, 0.02, 0.92)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 36)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	margin.add_child(col)

	# head: title left, wallet right (mockup .head)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 40)
	col.add_child(head)
	var title := Label.new()
	title.text = "THE TREE — WHAT YOU BUY IS FOREVER"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(0.92, 0.12, 0.1))
	head.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	_wallet_label = Label.new()
	_wallet_label.add_theme_font_size_override("font_size", 34)
	_wallet_label.add_theme_color_override("font_color", Color(0.49, 0.99, 0.6))
	_wallet_label.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(_wallet_label)

	# grid: one column per category, in CATEGORIES order — so the ENGINE column
	# is first, which is what the loop probe's first-BUY-button click relies on
	var grid := HBoxContainer.new()
	grid.add_theme_constant_override("separation", 14)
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
	go.custom_minimum_size = Vector2(300, 60)
	go.add_theme_font_size_override("font_size", 28)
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
	head.add_theme_font_size_override("font_size", 20)
	head.add_theme_color_override("font_color", Color(0.7, 0.7, 0.74))
	box.add_child(head)
	for i in perks.size():
		var perk: Dictionary = perks[i]
		box.add_child(_card(perk))
		if i < perks.size() - 1:
			var chev := Label.new()
			chev.text = "↓"
			chev.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			chev.add_theme_font_size_override("font_size", 16)
			chev.add_theme_color_override("font_color", Color(0.5, 0.5, 0.55))
			box.add_child(chev)
	return box

## One perk card: name + desc, plus the cost/OWNED/LOCKED button.
func _card(perk: Dictionary) -> Control:
	var id := String(perk["id"])
	var panel := PanelContainer.new()
	panel.name = "Perk_%s" % id
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.06, 0.08, 1.0)
	sb.border_color = Color(0.3, 0.3, 0.34, 1.0)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	var name_lbl := Label.new()
	name_lbl.text = String(perk["name"])
	name_lbl.add_theme_font_size_override("font_size", 20)
	box.add_child(name_lbl)
	var desc_lbl := Label.new()
	desc_lbl.text = String(perk["desc"])
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_font_size_override("font_size", 14)
	desc_lbl.add_theme_color_override("font_color", Color(0.66, 0.66, 0.7))
	box.add_child(desc_lbl)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 34)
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
		var sb: StyleBoxFlat = row["style"]
		var panel: PanelContainer = row["panel"]
		if meta.owns(id):
			# permanent: owned-ness comes from the save file (meta.perks)
			name_lbl.text = "%s   OWNED" % String(perk["name"])
			btn.text = "OWNED"
			btn.disabled = true
			sb.border_color = Color(0.49, 0.99, 0.6)
			sb.bg_color = Color(0.09, 0.16, 0.12, 1.0)
			panel.modulate = Color(1, 1, 1)
		elif not PerkTreeScript.tier_ok(id, meta.perks):
			name_lbl.text = String(perk["name"])
			btn.text = "LOCKED  $%d" % int(perk["cost"])
			btn.disabled = true
			sb.border_color = Color(0.3, 0.3, 0.34, 1.0)
			sb.bg_color = Color(0.06, 0.06, 0.08, 1.0)
			panel.modulate = Color(0.38, 0.38, 0.42)  # dimmed tier chain
		elif meta.can_buy(perk):
			name_lbl.text = String(perk["name"])
			btn.text = "BUY  $%d" % int(perk["cost"])
			btn.disabled = false
			sb.border_color = Color(0.92, 0.12, 0.1)
			sb.bg_color = Color(0.1, 0.06, 0.07, 1.0)
			panel.modulate = Color(1, 1, 1)
		else:
			# unlocked but out of reach: shows the price, no BUY
			name_lbl.text = String(perk["name"])
			btn.text = "$%d" % int(perk["cost"])
			btn.disabled = true
			sb.border_color = Color(0.3, 0.3, 0.34, 1.0)
			sb.bg_color = Color(0.06, 0.06, 0.08, 1.0)
			panel.modulate = Color(1, 1, 1)
	# dev shot hook (slice-3 proof): AFTER button text is written, two frames
	# out, save the built shop to /tmp/cop_slop_shop.png.
	if OS.has_environment("COPSLOP_SHOT_SHOP") and not _shop_shotted:
		_shop_shotted = true
		await get_tree().process_frame
		await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png("/tmp/cop_slop_shop.png")
		print("[shopshot] saved /tmp/cop_slop_shop.png")
