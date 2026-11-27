extends CanvasLayer
## shop_ui: "THE TREE" perk shop, a paused-style overlay on the frozen run.
##
## SLICE 2 STATE: the wallet and the owned list are REAL (they come from
## meta_state's save file) and the one buyable row debits through meta.buy.
## The list itself is still the hardcoded two-row seed — Slice 3 rebuilds the
## columns/rows from perk_tree.CATEGORIES with tier-chain gating.
## Talks to meta_state only; emits `closed` when GO RACING is pressed.

signal closed

# Slice 2's hardcoded rows — same dict shape as the final perk record (id /
# name / desc / cost / tier / prev), meta_state.can_buy reads the tier chain
# through `prev`, so v8_swap (owned in the seeded save) unlocks nitro_injection.
const ROWS := [
	{"id": "v8_swap", "name": "V8 SWAP", "desc": "engine tier 1", "cost": 150, "tier": 0, "prev": ""},
	{"id": "nitro_injection", "name": "NITRO INJECTION", "desc": "engine tier 2  +12% pull", "cost": 150, "tier": 1, "prev": "v8_swap"},
]

var meta: RefCounted = null
var _wallet_label: Label
var _row_label := {}
var _row_button := {}
var _built := false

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

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	center.add_child(col)

	var title := Label.new()
	title.text = "THE TREE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 76)
	title.add_theme_color_override("font_color", Color(0.92, 0.12, 0.1))
	col.add_child(title)

	_wallet_label = Label.new()
	_wallet_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wallet_label.add_theme_font_size_override("font_size", 34)
	_wallet_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.4))
	col.add_child(_wallet_label)

	for r in ROWS:
		var row_data: Dictionary = r
		var id: String = String(row_data["id"])
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 20)
		col.add_child(hbox)
		var lbl := Label.new()
		lbl.text = "%s   %s" % [row_data["name"], row_data["desc"]]
		lbl.add_theme_font_size_override("font_size", 30)
		hbox.add_child(lbl)
		_row_label[id] = lbl
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(220, 56)
		btn.add_theme_font_size_override("font_size", 26)
		btn.pressed.connect(_buy.bind(id))
		hbox.add_child(btn)
		_row_button[id] = btn

	var go := Button.new()
	go.text = "GO RACING"
	go.custom_minimum_size = Vector2(360, 64)
	go.add_theme_font_size_override("font_size", 30)
	go.pressed.connect(_on_go_racing)
	col.add_child(go)

func _buy(id: String) -> void:
	if meta == null:
		return
	for r in ROWS:
		var row_data: Dictionary = r
		if String(row_data["id"]) == id:
			meta.buy(row_data)
			break
	_refresh()

func _on_go_racing() -> void:
	emit_signal("closed")

func _refresh() -> void:
	if meta == null:
		return
	_wallet_label.text = "WALLET   $%d" % int(meta.wallet)
	for r in ROWS:
		var row_data: Dictionary = r
		var id: String = String(row_data["id"])
		var lbl: Label = _row_label[id]
		var btn: Button = _row_button[id]
		if meta.owns(id):
			# owned-ness comes from the save file (meta.perks), not the row list
			lbl.text = "%s   %s   OWNED" % [row_data["name"], row_data["desc"]]
			btn.text = "OWNED"
			btn.disabled = true
		elif meta.can_buy(row_data):
			lbl.text = "%s   %s" % [row_data["name"], row_data["desc"]]
			btn.text = "BUY  $%d" % int(row_data["cost"])
			btn.disabled = false
		else:
			lbl.text = "%s   %s" % [row_data["name"], row_data["desc"]]
			btn.text = "LOCKED  $%d" % int(row_data["cost"])
			btn.disabled = true
