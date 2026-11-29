class_name Hud
extends CanvasLayer
## واجهة اللعب: الشريط العلوي، لوحة البناء الجانبية، أزرار الأوامر، القوائم.

var main: Node
var root: Control
var theme_res: Theme
var top_bar: PanelContainer
var side: PanelContainer
var actions: PanelContainer
var place_bar: PanelContainer
var money_lbl: Label
var power_lbl: Label
var msg_lbl: Label
var sel_lbl: Label
var grid_box: GridContainer
var tab_btns: Array[Button] = []
var buttons: Array[ProdButton] = []
var tab := 0
var btn_box: Button
var btn_sell: Button
var btn_stop: Button
var overlay: Overlay
var minimap: Minimap
var menu_panel: Control
var pause_panel: Control
var end_panel: Control
var end_title: Label
var end_stats: Label
var diff_btns: Array[Button] = []
var msg_t := 0.0
var shown_money := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme_res = _make_theme()
	root = Control.new()
	root.theme = theme_res
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	overlay = Overlay.new()
	overlay.main = main
	root.add_child(overlay)
	_build_top()
	_build_side()
	_build_actions()
	_build_place_bar()
	msg_lbl = Label.new()
	msg_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	msg_lbl.position = Vector2(-300, 58)
	msg_lbl.size = Vector2(600, 40)
	msg_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_lbl.add_theme_font_size_override("font_size", 22)
	msg_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	msg_lbl.add_theme_constant_override("outline_size", 6)
	msg_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(msg_lbl)
	_build_menu()
	_build_pause()
	_build_end()
	_set_tab(0)


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = load("res://assets/fonts/Cairo.ttf")
	t.default_font_size = 18
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.15, 0.17, 0.95)
	sb.border_color = Color(0.35, 0.4, 0.42)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	var hv := sb.duplicate() as StyleBoxFlat
	hv.bg_color = Color(0.2, 0.24, 0.27, 0.95)
	var pr := sb.duplicate() as StyleBoxFlat
	pr.bg_color = Color(0.16, 0.36, 0.22, 0.95)
	pr.border_color = Color(0.4, 0.9, 0.5)
	var ds := sb.duplicate() as StyleBoxFlat
	ds.bg_color = Color(0.1, 0.1, 0.1, 0.8)
	t.set_stylebox("normal", "Button", sb)
	t.set_stylebox("hover", "Button", hv)
	t.set_stylebox("pressed", "Button", pr)
	t.set_stylebox("hover_pressed", "Button", pr)
	t.set_stylebox("disabled", "Button", ds)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_disabled_color", "Button", Color(0.5, 0.5, 0.5))
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.06, 0.07, 0.08, 0.82)
	panel.border_color = Color(0.3, 0.34, 0.36, 0.9)
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(8)
	panel.set_content_margin_all(8)
	t.set_stylebox("panel", "PanelContainer", panel)
	return t


func _btn(text: String, cb: Callable, min_size := Vector2(92, 52)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


func _build_top() -> void:
	top_bar = PanelContainer.new()
	top_bar.position = Vector2(8, 6)
	root.add_child(top_bar)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	top_bar.add_child(hb)
	hb.add_child(_btn("إيقاف ⏸", func() -> void: main.toggle_pause(), Vector2(84, 40)))
	money_lbl = Label.new()
	money_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	money_lbl.add_theme_font_size_override("font_size", 22)
	money_lbl.custom_minimum_size.x = 130
	hb.add_child(money_lbl)
	power_lbl = Label.new()
	power_lbl.add_theme_font_size_override("font_size", 18)
	power_lbl.custom_minimum_size.x = 150
	hb.add_child(power_lbl)


func _build_side() -> void:
	side = PanelContainer.new()
	side.anchor_left = 1.0
	side.anchor_right = 1.0
	side.anchor_bottom = 1.0
	side.offset_left = -238
	side.offset_right = -4
	side.offset_top = 4
	side.offset_bottom = -4
	root.add_child(side)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	side.add_child(vb)
	minimap = Minimap.new()
	minimap.setup(main)
	vb.add_child(minimap)
	var tabs := HBoxContainer.new()
	tabs.layout_direction = Control.LAYOUT_DIRECTION_RTL
	vb.add_child(tabs)
	for i in 2:
		var b := _btn(["المباني", "الوحدات"][i], _set_tab.bind(i), Vector2(106, 40))
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(b)
		tab_btns.append(b)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(sc)
	grid_box = GridContainer.new()
	grid_box.columns = 2
	grid_box.layout_direction = Control.LAYOUT_DIRECTION_RTL
	grid_box.add_theme_constant_override("h_separation", 6)
	grid_box.add_theme_constant_override("v_separation", 6)
	grid_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(grid_box)
	for k in Data.BUILD_MENU:
		_add_prod(k, false)
	for k in Data.UNIT_MENU:
		_add_prod(k, true)


func _add_prod(k: String, unit: bool) -> void:
	var b := ProdButton.new(k, unit)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tapped.connect(_on_prod.bind(unit))
	b.long_pressed.connect(_on_prod_cancel.bind(unit))
	grid_box.add_child(b)
	buttons.append(b)


func _set_tab(i: int) -> void:
	tab = i
	for j in tab_btns.size():
		tab_btns[j].button_pressed = j == i
	for b in buttons:
		b.visible = b.is_unit == (i == 1)


func _build_actions() -> void:
	actions = PanelContainer.new()
	actions.anchor_top = 1.0
	actions.anchor_bottom = 1.0
	actions.offset_left = 8
	actions.offset_top = -112
	actions.offset_bottom = -8
	root.add_child(actions)
	var vb := VBoxContainer.new()
	actions.add_child(vb)
	sel_lbl = Label.new()
	sel_lbl.add_theme_font_size_override("font_size", 15)
	sel_lbl.text = "لم تحدد شيئاً"
	vb.add_child(sel_lbl)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	vb.add_child(hb)
	btn_box = _btn("تحديد بالسحب", _toggle_box)
	btn_box.toggle_mode = true
	hb.add_child(btn_box)
	hb.add_child(_btn("كل الجيش", func() -> void: main.select_army()))
	btn_stop = _btn("توقف", func() -> void: main.stop_selected())
	hb.add_child(btn_stop)
	btn_sell = _btn("بيع", func() -> void: main.sell_selected())
	hb.add_child(btn_sell)
	hb.add_child(_btn("إلغاء التحديد", func() -> void: main.select([]), Vector2(110, 52)))


func _toggle_box() -> void:
	main.input_ctrl.box_mode = btn_box.button_pressed


func _build_place_bar() -> void:
	place_bar = PanelContainer.new()
	place_bar.anchor_left = 0.5
	place_bar.anchor_right = 0.5
	place_bar.anchor_top = 1.0
	place_bar.anchor_bottom = 1.0
	place_bar.offset_left = -120
	place_bar.offset_right = 70
	place_bar.offset_top = -190
	place_bar.offset_bottom = -124
	place_bar.visible = false
	root.add_child(place_bar)
	var hb := HBoxContainer.new()
	place_bar.add_child(hb)
	var ok := _btn("✔ ضع المبنى", func() -> void: main.confirm_place(), Vector2(130, 52))
	ok.add_theme_color_override("font_color", Color(0.5, 1, 0.6))
	hb.add_child(ok)
	hb.add_child(_btn("✖", func() -> void: main.cancel_place(), Vector2(56, 52)))


func _center_panel(w: float, h: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.offset_left = -w / 2
	p.offset_right = w / 2
	p.offset_top = -h / 2
	p.offset_bottom = h / 2
	return p


func _modal() -> Control:
	var c := ColorRect.new()
	c.color = Color(0, 0, 0, 0.55)
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	c.visible = false
	root.add_child(c)
	return c


func _title(text: String, sz: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	return l


func _build_menu() -> void:
	menu_panel = _modal()
	var p := _center_panel(560, 470)
	menu_panel.add_child(p)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	p.add_child(vb)
	vb.add_child(_title("دمار: جبهة النار", 40, Color(1.0, 0.75, 0.3)))
	vb.add_child(_title("استراتيجية في الوقت الحقيقي — ابنِ قاعدتك، احصد الموارد، ودمّر قاعدة العدو", 16, Color(0.85, 0.85, 0.85)))
	var help := Label.new()
	help.text = "• اسحب بإصبع لتحريك الكاميرا، وبإصبعين للتكبير\n• انقر وحدة لتحديدها، ثم انقر الأرض للتحرك أو العدو للهجوم\n• «تحديد بالسحب» ثم اسحب لتحديد مجموعة\n• ابنِ من القائمة الجانبية؛ ضغطة مطولة تلغي"
	help.add_theme_font_size_override("font_size", 15)
	help.text_direction = Control.TEXT_DIRECTION_RTL
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vb.add_child(help)
	vb.add_child(_title("مستوى الصعوبة", 18, Color.WHITE))
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.layout_direction = Control.LAYOUT_DIRECTION_RTL
	vb.add_child(hb)
	for i in 3:
		var b := _btn(Data.DIFFICULTY_NAMES[i], _pick_diff.bind(i), Vector2(120, 50))
		b.toggle_mode = true
		hb.add_child(b)
		diff_btns.append(b)
	_pick_diff(main.difficulty)
	var start := _btn("ابدأ المعركة", func() -> void: main.start_game(), Vector2(260, 62))
	start.add_theme_font_size_override("font_size", 24)
	start.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	var c := CenterContainer.new()
	c.add_child(start)
	vb.add_child(c)


func _pick_diff(i: int) -> void:
	main.difficulty = i
	for j in diff_btns.size():
		diff_btns[j].button_pressed = j == i


func _build_pause() -> void:
	pause_panel = _modal()
	var p := _center_panel(340, 260)
	pause_panel.add_child(p)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	p.add_child(vb)
	vb.add_child(_title("متوقفة مؤقتاً", 30, Color.WHITE))
	vb.add_child(_btn("متابعة", func() -> void: main.toggle_pause(), Vector2(300, 54)))
	vb.add_child(_btn("إعادة المعركة", func() -> void: main.restart(true), Vector2(300, 54)))
	vb.add_child(_btn("القائمة الرئيسية", func() -> void: main.restart(false), Vector2(300, 54)))


func _build_end() -> void:
	end_panel = _modal()
	var p := _center_panel(460, 380)
	end_panel.add_child(p)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	p.add_child(vb)
	end_title = _title("", 44, Color.WHITE)
	vb.add_child(end_title)
	end_stats = Label.new()
	end_stats.add_theme_font_size_override("font_size", 17)
	vb.add_child(end_stats)
	vb.add_child(_btn("معركة جديدة", func() -> void: main.restart(true), Vector2(300, 54)))
	vb.add_child(_btn("القائمة الرئيسية", func() -> void: main.restart(false), Vector2(300, 54)))


# ------------------------------------------------------------------ العرض

func show_menu(v: bool) -> void:
	menu_panel.visible = v
	top_bar.visible = not v
	side.visible = not v
	actions.visible = not v


func show_pause(v: bool) -> void:
	pause_panel.visible = v


func show_end(won: bool, stats: String) -> void:
	end_panel.visible = true
	end_title.text = "النصر!" if won else "الهزيمة"
	end_title.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5) if won else Color(1.0, 0.4, 0.3))
	end_stats.text = stats


func msg(text: String, col := Color.WHITE) -> void:
	msg_lbl.text = text
	msg_lbl.add_theme_color_override("font_color", col)
	msg_t = 3.5


## هل نقطة الشاشة فوق عنصر من الواجهة (حتى لا يمر اللمس للعالم)
func blocks(p: Vector2) -> bool:
	for c: Control in [top_bar, side, actions, place_bar, menu_panel, pause_panel, end_panel]:
		if c.visible and c.get_global_rect().has_point(p):
			return true
	return false


func selection_changed() -> void:
	var sel: Array = main.selection
	btn_sell.disabled = not (sel.size() == 1 and sel[0].is_building() and sel[0].team == 0 and sel[0].kind != "hq")
	btn_stop.disabled = sel.is_empty() or sel[0].is_building()
	if sel.is_empty():
		sel_lbl.text = "لم تحدد شيئاً"
		return
	if sel[0].is_building():
		var b: Building = sel[0]
		var extra := ""
		if b.is_producer() and b.team == 0:
			extra = " — انقر الأرض لتحديد نقطة التجمع"
		sel_lbl.text = "%s (%d/%d)%s" % [b.data.name, int(b.hp), int(b.max_hp), extra]
		return
	var counts := {}
	for u in sel:
		counts[u.data.name] = counts.get(u.data.name, 0) + 1
	var parts: PackedStringArray = []
	for k in counts:
		parts.append("%d %s" % [counts[k], k])
	sel_lbl.text = "محدد: " + "، ".join(parts)


func _process(delta: float) -> void:
	if main == null or main.teams.is_empty():
		return
	if msg_t > 0.0:
		msg_t -= delta
		msg_lbl.modulate.a = clampf(msg_t, 0.0, 1.0)
	var t: Team = main.teams[0]
	shown_money = move_toward(shown_money, t.money, maxf(absf(t.money - shown_money) * delta * 6.0, 30.0 * delta))
	money_lbl.text = "$ %d" % int(round(shown_money))
	power_lbl.text = "الطاقة %d / %d" % [t.power_used, t.power_made]
	power_lbl.add_theme_color_override("font_color", Color(1, 0.35, 0.3) if t.low_power() else Color(0.5, 0.9, 1.0))
	place_bar.visible = main.placing != ""
	for b in buttons:
		if not b.visible:
			continue
		if b.is_unit:
			var d: Dictionary = Data.UNITS[b.kind]
			var prod: String = d.producer
			var q: Array = t.queues[prod]
			b.locked = not main.can_queue(0, b.kind)
			b.count = q.count(b.kind)
			b.progress = t.progress[prod] if (q.size() > 0 and q[0] == b.kind) else 0.0
			b.ready_flag = false
		else:
			b.locked = not main.can_build(0, b.kind) or (t.build_kind != "" and t.build_kind != b.kind)
			b.count = 0
			b.progress = t.build_progress if t.build_kind == b.kind else 0.0
			b.ready_flag = t.build_kind == b.kind and t.build_ready
		b.disabled = false


func _on_prod(kind: String, unit: bool) -> void:
	if unit:
		main.player_queue_unit(kind)
	else:
		main.player_build(kind)


func _on_prod_cancel(kind: String, unit: bool) -> void:
	if unit:
		main.player_cancel_unit(kind)
	else:
		main.player_cancel_build(kind)
