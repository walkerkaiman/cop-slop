extends CanvasLayer
## Grid follows the perk table. Every card is reachable, even if the only
## possible purchase is in another column. The footer explains the selection.
signal closed
signal activity
const Perks := preload("res://scripts/perk_tree.gd")
const Ui := preload("res://scripts/ui_skin.gd")
const Cabinet := preload("res://scripts/cabinet.gd")
const INKS := [Ui.SUN, Ui.MINT, Color("8cbefa"), Color("ff8970")]
const PITCH := Vector2(375,126)
const LEFT := 59
var meta: RefCounted
var _wallet: Label
var _detail: Label
var _note: Label
var _go: Button
var _columns := []
var _nav := Cabinet.new()
var _at := Vector2i.ZERO
var _closing := false
var _shop_shotted := false

func open(m: RefCounted) -> void:
	meta = m
	if _columns.is_empty(): _build()
	_refresh()
	var first := _go
	for column in _columns:
		for cell in column:
			if meta.can_buy(cell.perk):
				first = cell.button
				break
		if first != _go: break
	first.grab_focus()

func _build() -> void:
	Ui.install()
	Ui.block(self,Rect2(0,0,1600,900),Ui.NAVY)
	var art := Ui.cover(self)
	art.modulate = Color(1,1,1,0.25)
	Ui.block(self,Rect2(0,140,1600,760),Color("090f20f8"))
	Ui.print_label(self,"POWER-UPS",Rect2(LEFT,17,397,96),78,Ui.PAPER,true)
	Ui.block(self,Rect2(448,42,3,60),Ui.CORAL)
	Ui.print_label(self,"Spend your bail fund.\nUpgrades last this session.",Rect2(477,30,640,80),20,Ui.PAPER)
	Ui.print_label(self,"WALLET",Rect2(1100,24,441,30),17,Ui.PAPER).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_wallet = Ui.print_label(self,"",Rect2(980,43,561,73),57,Ui.MINT,true)
	_wallet.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for category in Perks.CATEGORIES:
		var x := _columns.size()
		var start := LEFT + x * PITCH.x
		var ink: Color = INKS[x]
		var icon := TextureRect.new()
		icon.texture = load("res://assets/ui/%s.svg" % category)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.position = Vector2(start,157)
		icon.size = Vector2(41,41)
		icon.modulate = ink
		add_child(icon)
		Ui.print_label(self,category.to_upper(),Rect2(start+55,149,300,54),33,ink,true)
		var column := []
		for perk in Perks.CATEGORIES[category]:
			column.append(_card(perk,Vector2i(x,column.size()),ink))
		_columns.append(column)
	Ui.block(self,Rect2(LEFT,730,1482,2),Color("344259"))
	_detail = Ui.print_label(self,"",Rect2(LEFT,749,1080,49),29,Ui.PAPER,true)
	_note = Ui.print_label(self,"",Rect2(LEFT,808,1090,44),20,Ui.SUN)
	_go = Button.new()
	_go.text = "GO RACING  >>"
	_go.position = Vector2(1184,761)
	_go.size = Vector2(356,90)
	_go.add_theme_font_override("font",Ui.display())
	_go.add_theme_font_size_override("font_size",34)
	for state in ["normal","hover","pressed"]:
		_go.add_theme_stylebox_override(state,Ui.box(Ui.CORAL,Ui.CORAL,0,6))
	for state in ["font_color","font_hover_color","font_focus_color","font_pressed_color"]:
		_go.add_theme_color_override(state,Ui.NAVY)
	_go.add_theme_stylebox_override("focus",Ui.cabinet_focus())
	_go.pressed.connect(_race)
	_go.focus_entered.connect(_go_focus)
	add_child(_go)

func _card(perk: Dictionary, pos: Vector2i, ink: Color) -> Dictionary:
	var b := Button.new()
	b.name = "Perk_" + perk.id
	b.position = Vector2(LEFT,217)+Vector2(pos)*PITCH
	b.size = Vector2(357,110)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_override("font",Ui.mono(800))
	b.add_theme_font_size_override("font_size",18)
	b.add_theme_stylebox_override("focus",Ui.cabinet_focus())
	add_child(b)
	var title := Ui.print_label(b,perk.name,Rect2(19,7,331,48),29,Ui.PAPER,true)
	var tier := Ui.print_label(b,"%02d" % (pos.y+1),Rect2(276,59,60,35),19,ink)
	tier.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	Ui.block(b,Rect2(0,12,4,86),ink)
	b.focus_entered.connect(_select.bind(pos))
	b.pressed.connect(_buy.bind(pos))
	return {"button":b,"perk":perk,"title":title}

func _select(pos: Vector2i) -> void:
	_at = pos
	var perk: Dictionary = _columns[pos.x][pos.y].perk
	_detail.text = perk.desc
	var action := "BUTTON: BUY"
	if meta.owns(perk.id): action = "INSTALLED"
	elif not Perks.tier_ok(perk.id,meta.perks): action = "NEEDS " + Perks.BY_ID[perk.prev].name
	elif not meta.can_buy(perk): action = "$%d SHORT" % (perk.cost-meta.wallet)
	_note.text = "STICK: MOVE    /    %s    /    UP FROM TOP: GO RACING" % action

func _go_focus() -> void:
	_detail.text = "Start the next chase. Unspent cash stays in your wallet."
	_note.text = "STICK: RETURN TO GRID    /    BUTTON: GO RACING"

func _input(event: InputEvent) -> void:
	if not visible or _closing or event is InputEventMouse: return
	get_viewport().set_input_as_handled()
	if Cabinet.active(event): activity.emit()
	var move := _nav.read_move(event)
	if Cabinet.confirm(event):
		if _go.has_focus(): _race()
		else: _buy(_at)
	elif move != Vector2i.ZERO:
		var x := posmod(_at.x+move.x,_columns.size())
		var last: int = _columns[x].size()-1
		var y := _at.y + move.y
		if _go.has_focus(): y = last if move.y < 0 else 0
		if y<0 or y>last: _go.grab_focus()
		else: _columns[x][y].button.grab_focus()

func _buy(pos: Vector2i) -> void:
	var cell: Dictionary = _columns[pos.x][pos.y]
	cell.button.grab_focus()
	if not meta.buy(cell.perk): return
	meta.save_now()
	_play_buy_blip()
	_refresh()
	_select(pos)

func _race() -> void:
	if _closing: return
	_closing = true
	closed.emit()

func _refresh() -> void:
	_wallet.text = "$%d" % meta.wallet
	for column in _columns:
		for cell in column:
			var b: Button = cell.button
			var perk: Dictionary = cell.perk
			var ink := Ui.SUN
			var fill := Color("1d2a40")
			var title_color := Ui.PAPER
			b.text = "BUY  $%d" % perk.cost
			if meta.owns(perk.id):
				b.text = "OWNED"
				fill = Color("12353a")
				ink = Ui.MINT
			elif not Perks.tier_ok(perk.id,meta.perks):
				b.text = "LOCKED  $%d" % perk.cost
				fill = Color("111a2e")
				title_color = Color("a3afc2")
				ink = Color("91a0b8")
			elif not meta.can_buy(perk):
				b.text = "$%d  /  $%d SHORT" % [perk.cost,perk.cost-meta.wallet]
				ink = Color("ff967c")
			cell.title.add_theme_color_override("font_color",title_color)
			for state in ["normal","pressed","hover"]:
				var color := fill if state=="normal" else fill.lightened(0.08)
				var box := Ui.box(color,Color.TRANSPARENT,0,6,19,0)
				box.content_margin_top = 50
				b.add_theme_stylebox_override(state,box)
			for key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
				b.add_theme_color_override(key,ink)
	# dev shot hook (slice-3 proof): AFTER button text is written, two frames
	# out, save the built shop to /tmp/cop_slop_shop.png.
	if OS.has_environment("COPSLOP_SHOT_SHOP") and not _shop_shotted:
		_shop_shotted = true
		await get_tree().process_frame
		await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png("/tmp/cop_slop_shop.png")
		print("[shopshot] saved /tmp/cop_slop_shop.png")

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
