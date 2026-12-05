class_name Hud
extends CanvasLayer
## الواجهة: شريط علوي (مال، طاقة، رتبة القائد)، قدرات القائد على اليسار،
## وشريط أوامر سفلي (خريطة مصغرة، لوحة التحديد، شبكة أوامر حسب السياق).

const GRID_COLS := 6
const GRID_SLOTS := 12

var main: Node
var root: Control
var theme_res: Theme
var top_bar: PanelContainer
var bottom: PanelContainer
var powers_box: VBoxContainer
var place_bar: PanelContainer
var money_lbl: Label
var power_bar: Control
var rank_lbl: Label
var msg_lbl: Label
var alert_lbl: Label
var btn_box: Button
var grid_box: GridContainer
var slots: Array[CmdButton] = []
var power_btns := {}
var launch_btn: CmdButton
var sel_panel: SelPanel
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
var ctx_src = null
var build_page := 0
var group_box: HBoxContainer
var group_btns: Array = []
var legend: PanelContainer
var legend_rows: Array = []
var intro_lbl: Label
var intro_t := 0.0
var flash_rect: ColorRect           # المبنى المحدد الذي تُعرض وحداته


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme_res = _make_theme()
	root = Control.new()
	root.theme = theme_res
	# الهواتف بلغة عربية تعكس ترتيب الواجهة تلقائياً (فتخرج أزرار القدرات من حافة الشاشة):
	# نثبّت الترتيب كما صُمم، والنصوص العربية تبقى من اليمين لليسار
	root.layout_direction = Control.LAYOUT_DIRECTION_LTR
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	overlay = Overlay.new()
	overlay.main = main
	# تعتيم خفيف لأطراف الشاشة (Vignette) تحت الواجهة
	var vig := TextureRect.new()
	var vg := GradientTexture2D.new()
	vg.fill = GradientTexture2D.FILL_RADIAL
	vg.fill_from = Vector2(0.5, 0.5)
	vg.fill_to = Vector2(1.05, 1.05)
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0))
	g.set_color(1, Color(0, 0, 0, 0.42))
	g.add_point(0.55, Color(0, 0, 0, 0))
	vg.gradient = g
	vig.texture = vg
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.stretch_mode = TextureRect.STRETCH_SCALE
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vig)
	root.add_child(overlay)
	_build_top()
	_build_powers()
	_build_bottom()
	_build_place_bar()
	msg_lbl = _label(22, Color.WHITE)
	msg_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	msg_lbl.position = Vector2(-320, 70)
	msg_lbl.size = Vector2(640, 40)
	msg_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	msg_lbl.add_theme_constant_override("outline_size", 6)
	msg_lbl.add_theme_stylebox_override("normal", _band_style())
	msg_lbl.position = Vector2(-380, 64)
	msg_lbl.size = Vector2(760, 44)
	msg_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(msg_lbl)
	alert_lbl = _label(20, Color(1.0, 0.4, 0.3))
	alert_lbl.anchor_left = 1.0
	alert_lbl.anchor_right = 1.0
	alert_lbl.offset_left = -420
	alert_lbl.offset_right = -14
	alert_lbl.offset_top = 12
	alert_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	alert_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	alert_lbl.add_theme_constant_override("outline_size", 6)
	root.add_child(alert_lbl)
	flash_rect = ColorRect.new()
	flash_rect.color = Color(1, 0.97, 0.9, 0.0)
	flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(flash_rect)
	_build_menu()
	_build_pause()
	_build_end()
	refresh_commands()


func _label(sz: int, col: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## صفيحة معدنية عسكرية مرسومة بالكود: تدرّج، حافة مضيئة أعلى وظل أسفل، زوايا مشطوفة، مسامير صغيرة وخط ذهبي
static func _ui_plate(top: Color, bottom: Color, edge: Color, rivets := true, chamfer := 5) -> ImageTexture:
	var n := 48
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.35
	for y in n:
		for x in n:
			var cx: int = mini(x, n - 1 - x)
			var cy: int = mini(y, n - 1 - y)
			# زوايا مشطوفة شفافة
			if cx + cy < chamfer:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var c := top.lerp(bottom, float(y) / (n - 1))
			c = c.lightened(noise.get_noise_2d(x, y) * 0.04)
			var d: int = mini(cx, cy)
			if cx + cy == chamfer or d == 0:
				c = edge
			elif d == 1:
				c = c.lightened(0.18) if y < n / 2 else c.darkened(0.35)
			elif d == 2:
				c = c.lightened(0.06) if y < n / 2 else c.darkened(0.12)
			if rivets and ((x == 6 or x == n - 7) and (y == 6 or y == n - 7)):
				c = edge.darkened(0.2)
			if rivets and ((x == 7 or x == n - 6) and (y == 7 or y == n - 6)):
				c = c.darkened(0.5)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _plate_box(tex: Texture2D, margin := 4.0) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = 10
	sb.texture_margin_right = 10
	sb.texture_margin_top = 10
	sb.texture_margin_bottom = 10
	sb.content_margin_left = margin + 4
	sb.content_margin_right = margin + 4
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	return sb


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = load("res://assets/fonts/Cairo.ttf")
	t.default_font_size = 18
	var gold := Color(0.78, 0.62, 0.3)
	var sb := _plate_box(_ui_plate(Color(0.24, 0.25, 0.22), Color(0.13, 0.14, 0.12), Color(0.45, 0.42, 0.33)))
	var hv := _plate_box(_ui_plate(Color(0.3, 0.31, 0.27), Color(0.17, 0.18, 0.15), gold))
	var pr := _plate_box(_ui_plate(Color(0.42, 0.33, 0.14), Color(0.24, 0.18, 0.07), Color(1.0, 0.8, 0.35)))
	var ds := _plate_box(_ui_plate(Color(0.11, 0.11, 0.1, 0.9), Color(0.07, 0.07, 0.07, 0.9), Color(0.25, 0.25, 0.23), false))
	t.set_stylebox("normal", "Button", sb)
	t.set_stylebox("hover", "Button", hv)
	t.set_stylebox("pressed", "Button", pr)
	t.set_stylebox("hover_pressed", "Button", pr)
	t.set_stylebox("disabled", "Button", ds)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", Color(0.95, 0.91, 0.82))
	t.set_color("font_hover_color", "Button", Color(1.0, 0.92, 0.7))
	t.set_color("font_pressed_color", "Button", Color(1.0, 0.9, 0.6))
	t.set_color("font_disabled_color", "Button", Color(0.5, 0.5, 0.5))
	t.set_color("font_outline_color", "Button", Color(0, 0, 0, 0.8))
	t.set_constant("outline_size", "Button", 3)
	var panel := _plate_box(_ui_plate(Color(0.1, 0.11, 0.1, 0.93), Color(0.05, 0.055, 0.05, 0.93), gold, true, 7), 6.0)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.75))
	t.set_constant("outline_size", "Label", 3)
	return t


func _btn(text: String, cb: Callable, min_size := Vector2(92, 48)) -> Button:
	var b := TouchButton.new()
	b.touch_pad = 6.0
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


# ------------------------------------------------------------------ البناء

func _build_top() -> void:
	top_bar = PanelContainer.new()
	top_bar.position = Vector2(6, 4)
	root.add_child(top_bar)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	top_bar.add_child(hb)
	hb.add_child(_btn("⏸", func() -> void: main.toggle_pause(), Vector2(48, 40)))
	money_lbl = _label(23, Color(1.0, 0.85, 0.35))
	money_lbl.custom_minimum_size.x = 120
	hb.add_child(money_lbl)
	power_bar = Control.new()
	power_bar.custom_minimum_size = Vector2(150, 34)
	power_bar.draw.connect(_draw_power)
	hb.add_child(power_bar)
	rank_lbl = _label(16, Color(1.0, 0.85, 0.4))
	rank_lbl.custom_minimum_size.x = 120
	hb.add_child(rank_lbl)
	btn_box = _btn("تحديد بالسحب", func() -> void: main.input_ctrl.box_mode = btn_box.button_pressed, Vector2(120, 40))
	btn_box.toggle_mode = true
	btn_box.add_theme_font_size_override("font_size", 15)
	hb.add_child(btn_box)
	var home := _btn("⌂ القاعدة", func() -> void: main.go_home(), Vector2(96, 40))
	home.add_theme_font_size_override("font_size", 15)
	hb.add_child(home)
	var army := _btn("كل الجيش", func() -> void: main.select_army(), Vector2(96, 40))
	army.add_theme_font_size_override("font_size", 15)
	hb.add_child(army)


func _draw_power() -> void:
	var t: Team = main.teams[0]
	var font := theme_res.default_font
	var r := Rect2(0, 20, power_bar.size.x, 10)
	power_bar.draw_rect(r, Color(0, 0, 0, 0.6))
	var mx := maxf(float(maxi(t.power_made, t.power_used)), 1.0)
	power_bar.draw_rect(Rect2(r.position, Vector2(r.size.x * t.power_made / mx, r.size.y)), Color(0.3, 0.75, 1.0))
	var ux := r.size.x * t.power_used / mx
	power_bar.draw_rect(Rect2(r.position.x + ux - 2, r.position.y - 3, 4, r.size.y + 6), Color(1, 0.35, 0.3) if t.low_power() else Color.WHITE)
	power_bar.draw_string(font, Vector2(0, 15), "الطاقة %d / %d" % [t.power_used, t.power_made],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.4, 0.35) if t.low_power() else Color(0.6, 0.9, 1.0))


func _build_powers() -> void:
	powers_box = VBoxContainer.new()
	powers_box.position = Vector2(8, 62)
	powers_box.add_theme_constant_override("separation", 6)
	root.add_child(powers_box)
	launch_btn = CmdButton.new(Vector2(76, 76))
	launch_btn.configure("launch", null, "السلاح الاستراتيجي")
	launch_btn.tapped.connect(func(_id: String) -> void: main.player_launch())
	launch_btn.visible = false
	powers_box.add_child(launch_btn)
	# مجموعات التحكم: نقرة تحدد، نقرتان تنقل الكاميرا، ضغطة مطولة تحفظ
	group_box = HBoxContainer.new()
	group_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	group_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	group_box.offset_top = 92
	group_box.offset_right = -8
	group_box.add_theme_constant_override("separation", 10)
	root.add_child(group_box)
	for i in 4:
		var gb := CmdButton.new(Vector2(58, 50))
		gb.touch_pad = 5.0
		gb.configure("g%d" % i, null, str(i + 1))
		gb.tapped.connect(func(_id: String) -> void: main.group_tap(i))
		gb.long_pressed.connect(func(_id: String) -> void: main.group_assign(i))
		group_box.add_child(gb)
		group_btns.append(gb)


## أزرار قدرات القائد حسب جيش اللاعب (تُبنى عند بدء المعركة)
## اسم الفريق كما يراه اللاعب: أنت / الحليف الأحمر / الخصم الأخضر
func team_name(t: int) -> String:
	if t == 0:
		return "أنت"
	return ("الحليف " if main.allied(0, t) else "الخصم ") + Data.COLOR_NAMES[t]


func faction_name(t: int) -> String:
	return Data.FACTIONS[main.teams[t].faction].name


## قائمة الفرق وجيوشها أعلى يمين الشاشة، ولافتة البداية
func _build_legend() -> void:
	if legend:
		legend.queue_free()
	legend_rows.clear()
	legend = PanelContainer.new()
	legend.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	legend.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	legend.position = Vector2(-6, 4)
	legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(legend)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	legend.add_child(vb)
	var parts: PackedStringArray = []
	for t in main.teams.size():
		var row := HBoxContainer.new()
		row.layout_direction = Control.LAYOUT_DIRECTION_RTL
		row.add_theme_constant_override("separation", 6)
		var sw := ColorRect.new()
		sw.color = Data.TEAM_COLORS[t]
		sw.custom_minimum_size = Vector2(14, 14)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sw)
		var l := _label(14, Color(0.92, 0.92, 0.92))
		l.text = "%s: %s" % [team_name(t), faction_name(t)]
		row.add_child(l)
		vb.add_child(row)
		legend_rows.append(l)
		if t > 0:
			parts.append("%s (%s)" % [Data.COLOR_NAMES[t], faction_name(t)])
	if intro_lbl == null:
		intro_lbl = _label(24, Color(1.0, 0.88, 0.5))
		intro_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
		intro_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		intro_lbl.offset_left = -450.0
		intro_lbl.offset_right = 450.0
		intro_lbl.offset_top = 110.0
		intro_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
		intro_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		intro_lbl.add_theme_constant_override("outline_size", 6)
		intro_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		intro_lbl.add_theme_stylebox_override("normal", _band_style())
		intro_lbl.add_theme_constant_override("line_spacing", 4)
		root.add_child(intro_lbl)
	intro_lbl.text = "جيشك: %s\nفي مواجهة: %s" % [faction_name(0), "، ".join(parts)]
	intro_t = 6.0


func on_game_start() -> void:
	_build_legend()
	rebuild_powers()
	var args := OS.get_cmdline_user_args()
	if "--shot-pick" in args or "--shot-unlock" in args:
		main.teams[0].cmd_points = Data.COMMANDER_RANK_PTS[2] + 10.0
		if "--shot-pick" in args:
			show_pick.call_deferred(true)
		else:
			(func() -> void: show_unlock("ترقية! رتبة القائد ★★", "لديك نقطة جنرال — قدرات متاحة الآن:", ["artillery", "paradrop", "emp", "ambush"], true)).call_deferred()


var pick_btn: CmdButton
var pick_panel: Control
var _pick_shown := -1


## أزرار القدرات المختارة + زر «نقاط الجنرال» عند توفر نقطة
func rebuild_powers() -> void:
	for k in power_btns:
		power_btns[k].queue_free()
	power_btns.clear()
	var i := 0
	for k in main.teams[0].powers():
		var b := CmdButton.new(Vector2(76, 76))
		b.configure(k, _power_icon(k), Data.POWERS[k].name)
		b.tapped.connect(func(_id: String) -> void: main.player_power(k))
		powers_box.add_child(b)
		powers_box.move_child(b, i)
		power_btns[k] = b
		i += 1
	if pick_btn == null:
		pick_btn = CmdButton.new(Vector2(76, 76))
		pick_btn.configure("pick", null, "نقاط الجنرال")
		pick_btn.tapped.connect(func(_id: String) -> void: show_pick(true))
		powers_box.add_child(pick_btn)
	powers_box.move_child(pick_btn, i)


func _choose_power(k: String) -> void:
	if main.net_client:
		main.net_cmd_simple("choose", k)
	if main.teams[0].choose(k):
		show_unlock("قدرة جديدة: " + Data.POWERS[k].name, Data.POWER_DESC.get(k, ""), [k])
		rebuild_powers()
		show_pick.call_deferred(main.teams[0].points_left() > 0)


func show_pick(v: bool) -> void:
	if pick_panel:
		pick_panel.queue_free()
		pick_panel = null
	if not v:
		return
	var t: Team = main.teams[0]
	pick_panel = _modal()
	pick_panel.visible = true
	var p := _center_panel(1000, 620)
	pick_panel.add_child(p)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	p.add_child(vb)
	var head := HBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", 18)
	vb.add_child(head)
	head.add_child(_title("قدرات القائد", 28, Color(1.0, 0.85, 0.35)))
	var stars := _title("رتبة %s   •   نقاط متاحة: %d" % ["★".repeat(t.rank()), t.points_left()], 18, Color(1.0, 0.95, 0.8))
	head.add_child(stars)
	vb.add_child(_title("كل رتبة جديدة تمنحك نقطة. القدرات المميزة بالذهبي خاصة بجيشك.", 14, Color(0.8, 0.8, 0.78)))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	vb.add_child(grid)
	for k in Data.POWERS:
		grid.add_child(_power_card(k, t))
	var close := _btn("إغلاق", func() -> void: show_pick(false), Vector2(200, 48))
	var cc := CenterContainer.new()
	cc.add_child(close)
	vb.add_child(cc)


## صورة القدرة (مشهد من المعركة)، أو أيقونتها إن لم توجد الصورة
func power_art(k: String) -> Texture2D:
	var pth := "res://assets/powers/%s.jpg" % k
	return load(pth) if ResourceLoader.exists(pth) else null


## بطاقة قدرة: صورة، اسم، وصف، وحالة (مكتسبة / متاحة / مقفلة حتى رتبة)
func _power_card(k: String, t: Team) -> Control:
	var owned: bool = k in t.chosen
	var need: int = Data.POWERS[k].rank
	var locked: bool = t.rank() < need
	var mine: bool = k in Data.FACTIONS[t.faction].powers
	var b := TouchButton.new()
	b.custom_minimum_size = Vector2(236, 232)
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = not t.can_choose(k)
	b.pressed.connect(_choose_power.bind(k))
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 6
	col.offset_right = -6
	col.offset_top = 6
	col.offset_bottom = -6
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(col)
	var frame := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color(0, 0, 0)
	fsb.border_color = Color(1.0, 0.78, 0.3) if mine else Color(0.35, 0.35, 0.33)
	fsb.set_border_width_all(2)
	frame.add_theme_stylebox_override("panel", fsb)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(frame)
	var img := TextureRect.new()
	img.texture = power_art(k) if power_art(k) else _power_icon(k)
	img.custom_minimum_size = Vector2(220, 124)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if locked:
		img.modulate = Color(0.35, 0.35, 0.38)
	elif owned:
		img.modulate = Color(0.75, 0.9, 0.75)
	frame.add_child(img)
	var badge := _label(13, Color.WHITE)
	badge.text = "✓ مكتسبة" if owned else ("🔒 رتبة %d" % need if locked else ("★ متاحة" if t.points_left() > 0 else "رتبة %d" % need))
	badge.add_theme_color_override("font_color", Color(0.5, 1.0, 0.55) if owned else (Color(1, 0.55, 0.45) if locked else Color(1.0, 0.85, 0.35)))
	badge.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	badge.add_theme_constant_override("outline_size", 5)
	badge.position = Vector2(8, 4)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	img.add_child(badge)
	var nm := _title(Data.POWERS[k].name, 18, Color(1.0, 0.85, 0.4) if mine else Color(1, 1, 1))
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(nm)
	var ds := _label(13, Color(0.85, 0.85, 0.82))
	ds.text = "%s\nإعادة الشحن: %d ث" % [Data.POWER_DESC.get(k, ""), int(Data.POWERS[k].cooldown)]
	ds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ds.autowrap_mode = TextServer.AUTOWRAP_WORD
	ds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(ds)
	if t.can_choose(k):
		_add_glow(b)
		b.set_meta("pulse", true)
	return b


var unlock_panel: Control
var unlock_t := 0.0


## إعلان على الشاشة: ترقية الرتبة أو قدرة جديدة، مع صورة القدرة
func show_unlock(title: String, sub: String, keys: Array, with_pick := false) -> void:
	if main.demo:
		return
	if unlock_panel:
		unlock_panel.queue_free()
	unlock_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.055, 0.045, 0.92)
	sb.border_color = Color(1.0, 0.78, 0.3)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.shadow_color = Color(1.0, 0.7, 0.2, 0.35)
	sb.shadow_size = 16
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	unlock_panel.add_theme_stylebox_override("panel", sb)
	unlock_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	unlock_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	unlock_panel.offset_top = 110
	root.add_child(unlock_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	unlock_panel.add_child(vb)
	vb.add_child(_title(title, 24, Color(1.0, 0.85, 0.35)))
	if sub != "":
		vb.add_child(_title(sub, 15, Color(0.9, 0.9, 0.86)))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	row.add_theme_constant_override("separation", 10)
	vb.add_child(row)
	for k in keys.slice(0, 4):
		var c := VBoxContainer.new()
		var tr := TextureRect.new()
		tr.texture = power_art(k) if power_art(k) else _power_icon(k)
		tr.custom_minimum_size = Vector2(168, 94)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		c.add_child(tr)
		c.add_child(_title(Data.POWERS[k].name, 14, Color.WHITE))
		row.add_child(c)
	if with_pick:
		var cc := CenterContainer.new()
		cc.add_child(_btn("اختر قدرة الآن", func() -> void:
			unlock_t = 0.0
			show_pick(true), Vector2(220, 46)))
		vb.add_child(cc)
	unlock_panel.modulate.a = 0.0
	create_tween().tween_property(unlock_panel, "modulate:a", 1.0, 0.35)
	unlock_t = 7.0


func _power_icon(k: String) -> Texture2D:
	var art := "res://assets/powers/%s_icon.jpg" % k
	if ResourceLoader.exists(art):
		return load(art)
	var key: String = {"carpet": "p_artillery", "ambush": "militia", "paradrop": "p_airstrike", "emp": "laser_tank",
		"reinforce": "tank_destroyer"}.get(k, "p_" + k)
	return main.icons.get_icon(key)


func _build_bottom() -> void:
	bottom = PanelContainer.new()
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.anchor_right = 1.0
	bottom.offset_top = -180
	bottom.offset_left = 4
	bottom.offset_right = -4
	bottom.offset_bottom = -2
	root.add_child(bottom)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	bottom.add_child(hb)
	minimap = Minimap.new()
	minimap.setup(main, 166)
	hb.add_child(minimap)
	sel_panel = SelPanel.new()
	sel_panel.main = main
	sel_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(sel_panel)
	grid_box = GridContainer.new()
	grid_box.columns = GRID_COLS
	grid_box.add_theme_constant_override("h_separation", 5)
	grid_box.add_theme_constant_override("v_separation", 5)
	hb.add_child(grid_box)
	for i in GRID_SLOTS:
		var b := CmdButton.new(Vector2(84, 80))
		b.tapped.connect(_on_cmd)
		b.long_pressed.connect(_on_cmd_long)
		grid_box.add_child(b)
		slots.append(b)


func _build_place_bar() -> void:
	place_bar = PanelContainer.new()
	place_bar.anchor_left = 0.5
	place_bar.anchor_right = 0.5
	place_bar.anchor_top = 1.0
	place_bar.anchor_bottom = 1.0
	place_bar.offset_left = -130
	place_bar.offset_right = 100
	place_bar.offset_top = -252
	place_bar.offset_bottom = -188
	place_bar.visible = false
	root.add_child(place_bar)
	var hb := HBoxContainer.new()
	place_bar.add_child(hb)
	var ok := _btn("✔ ضع المبنى", func() -> void: main.confirm_place(), Vector2(150, 52))
	ok.add_theme_color_override("font_color", Color(0.5, 1, 0.6))
	ok.name = "ok"
	hb.add_child(ok)
	hb.add_child(_btn("✖ إلغاء", func() -> void: main.cancel_modes(), Vector2(80, 52)))


## سطر إعداد: عنوان وشريط تمرير
func _slider_row(vb: VBoxContainer, title: String, value: float, lo: float, hi: float, cb: Callable) -> void:
	var row := HBoxContainer.new()
	row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	row.add_theme_constant_override("separation", 10)
	var l := _label(16, Color(0.95, 0.9, 0.8))
	l.text = title
	l.custom_minimum_size.x = 110
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.05
	s.value = value
	s.custom_minimum_size = Vector2(220, 36)
	s.layout_direction = Control.LAYOUT_DIRECTION_LTR
	s.focus_mode = Control.FOCUS_NONE
	s.value_changed.connect(cb)
	row.add_child(s)
	vb.add_child(row)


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
	var l := _label(sz, col)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


var menu_map := 0
var menu_faction := 0
var menu_teams := false
var map_btns: Array[Button] = []
var fac_btns: Array[Button] = []
var mode_btns: Array[Button] = []
var map_desc: Label
var fac_desc: Label
var mode_row: HBoxContainer


func _row(vb: VBoxContainer, title: String) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.layout_direction = Control.LAYOUT_DIRECTION_RTL
	line.add_theme_constant_override("separation", 8)
	var l := _label(17, Color(1.0, 0.85, 0.45))
	l.text = title
	l.custom_minimum_size.x = 110
	line.add_child(l)
	vb.add_child(line)
	return line


var cmd_portrait: TextureRect
var cmd_faction: Label
var cmd_name: Label
var cmd_quote: Label
var cmd_super: Label
var fac_thumbs: Array[Control] = []
var map_preview: TextureRect


func _build_menu() -> void:
	menu_map = Game.saved_map
	menu_faction = Game.saved_faction if not Store.faction_locked(Game.saved_faction) else 0
	menu_teams = Game.saved_teams
	menu_panel = _modal()
	(menu_panel as ColorRect).color = Color(0, 0, 0, 0.18)
	# تعتيم متدرج من الأسفل والأعلى ليبرز الشعار والقائمة فوق المعركة الحية
	var grad := TextureRect.new()
	var gt := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.75))
	g.set_color(1, Color(0, 0, 0, 0.1))
	g.add_point(0.5, Color(0, 0, 0, 0.35))
	gt.gradient = g
	gt.fill_from = Vector2(0, 1)
	gt.fill_to = Vector2(0, 0)
	grad.texture = gt
	grad.set_anchors_preset(Control.PRESET_FULL_RECT)
	grad.stretch_mode = TextureRect.STRETCH_SCALE
	grad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_panel.add_child(grad)
	# الشعار
	var logo := HBoxContainer.new()
	logo.alignment = BoxContainer.ALIGNMENT_CENTER
	logo.add_theme_constant_override("separation", 18)
	logo.set_anchors_preset(Control.PRESET_CENTER_TOP)
	logo.offset_left = -400
	logo.offset_right = 400
	logo.offset_top = 0
	logo.offset_bottom = 84
	logo.layout_direction = Control.LAYOUT_DIRECTION_RTL
	var t1 := _title("دمار", 54, Color(1.0, 0.72, 0.25))
	t1.add_theme_constant_override("outline_size", 8)
	t1.add_theme_color_override("font_outline_color", Color(0.12, 0.03, 0.0))
	logo.add_child(t1)
	var t2 := _title("جبهة النار", 30, Color(1.0, 0.9, 0.7))
	logo.add_child(t2)
	menu_panel.add_child(logo)
	# اللوحة الرئيسية
	var p := PanelContainer.new()
	p.set_anchors_preset(Control.PRESET_FULL_RECT)
	p.offset_left = 26
	p.offset_right = -26
	p.offset_top = 88
	p.offset_bottom = -10
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.06, 0.06, 0.05, 0.78)
	psb.border_color = Color(0.75, 0.58, 0.3, 0.9)
	psb.set_border_width_all(2)
	psb.set_corner_radius_all(6)
	psb.set_content_margin_all(14)
	p.add_theme_stylebox_override("panel", psb)
	menu_panel.add_child(p)
	var hb := HBoxContainer.new()
	hb.layout_direction = Control.LAYOUT_DIRECTION_RTL
	hb.add_theme_constant_override("separation", 18)
	p.add_child(hb)
	# عمود القائد
	var cv := VBoxContainer.new()
	cv.custom_minimum_size.x = 290
	cv.add_theme_constant_override("separation", 3)
	hb.add_child(cv)
	var frame := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color(0, 0, 0)
	fsb.border_color = Color(0.85, 0.65, 0.3)
	fsb.set_border_width_all(3)
	fsb.shadow_color = Color(0, 0, 0, 0.6)
	fsb.shadow_size = 8
	frame.add_theme_stylebox_override("panel", fsb)
	cmd_portrait = TextureRect.new()
	cmd_portrait.custom_minimum_size = Vector2(284, 350)
	cmd_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cmd_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	frame.add_child(cmd_portrait)
	cv.add_child(frame)
	cmd_faction = _title("", 26, Color(1.0, 0.8, 0.4))
	cv.add_child(cmd_faction)
	cmd_name = _title("", 17, Color(0.95, 0.95, 0.95))
	cv.add_child(cmd_name)
	cmd_quote = _title("", 15, Color(0.8, 0.78, 0.7))
	cmd_quote.autowrap_mode = TextServer.AUTOWRAP_WORD
	cv.add_child(cmd_quote)
	cmd_super = _title("", 14, Color(1.0, 0.55, 0.4))
	cv.add_child(cmd_super)
	# عمود الخيارات
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 10)
	hb.add_child(vb)
	var frow := _row(vb, "جيشك")
	for i in Data.FACTIONS.size():
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(112, 160)
		b.pressed.connect(_pick_faction.bind(i))
		var tr := TextureRect.new()
		tr.texture = Data.portrait(i)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.offset_left = 5
		tr.offset_right = -5
		tr.offset_top = 5
		tr.offset_bottom = -30
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(tr)
		var nl := _title(Data.FACTIONS[i].name, 13, Color(1, 1, 1))
		nl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		nl.offset_top = -29
		nl.offset_bottom = -3
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(nl)
		if Store.faction_locked(i):
			var lk := _title("🔒", 30, Color(1.0, 0.85, 0.4))
			lk.set_anchors_preset(Control.PRESET_TOP_WIDE)
			lk.offset_top = 46
			lk.offset_bottom = 90
			lk.mouse_filter = Control.MOUSE_FILTER_IGNORE
			lk.name = "lock"
			b.add_child(lk)
		_add_glow(b)
		frow.add_child(b)
		fac_btns.append(b)
		fac_thumbs.append(tr)
	fac_desc = _label(14, Color(0.88, 0.88, 0.85))
	fac_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fac_desc.autowrap_mode = TextServer.AUTOWRAP_WORD
	fac_desc.custom_minimum_size.y = 38
	vb.add_child(fac_desc)
	var mline := _row(vb, "الخريطة")
	var mgrid := GridContainer.new()
	mgrid.columns = 3
	mgrid.add_theme_constant_override("h_separation", 6)
	mgrid.add_theme_constant_override("v_separation", 6)
	mgrid.layout_direction = Control.LAYOUT_DIRECTION_RTL
	mline.add_child(mgrid)
	for i in Maps.LIST.size():
		var md: Dictionary = Maps.LIST[i]
		var big: bool = md.get("size", 96) > 96
		var sub := ("%d لاعبين" % md.players if md.players > 2 else "لاعبان") + (" • كبيرة" if big else "")
		var b := _btn("", _pick_map.bind(i), Vector2(146, 58))
		b.toggle_mode = true
		var mv := VBoxContainer.new()
		mv.set_anchors_preset(Control.PRESET_FULL_RECT)
		mv.alignment = BoxContainer.ALIGNMENT_CENTER
		mv.add_theme_constant_override("separation", 1)
		mv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var mt1 := _title(md.name, 15, Color(1.0, 0.95, 0.85))
		mt1.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var mt2 := _label(13, Color(1.0, 0.86, 0.5))
		mt2.text = sub
		mt2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mt2.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		mt2.add_theme_constant_override("outline_size", 4)
		mt2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mv.add_child(mt1)
		mv.add_child(mt2)
		b.add_child(mv)
		_add_glow(b)
		mgrid.add_child(b)
		map_btns.append(b)
	# معاينة الخريطة المختارة
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 4)
	var pframe := PanelContainer.new()
	var psb2 := StyleBoxFlat.new()
	psb2.bg_color = Color(0, 0, 0)
	psb2.border_color = Color(0.85, 0.65, 0.3)
	psb2.set_border_width_all(2)
	pframe.add_theme_stylebox_override("panel", psb2)
	map_preview = TextureRect.new()
	map_preview.custom_minimum_size = Vector2(300, 152)
	map_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pframe.add_child(map_preview)
	pv.add_child(pframe)
	map_desc = _label(14, Color(0.85, 0.85, 0.85))
	map_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	map_desc.autowrap_mode = TextServer.AUTOWRAP_WORD
	map_desc.custom_minimum_size.x = 300
	pv.add_child(map_desc)
	mline.add_child(pv)
	var orow := _row(vb, "الصعوبة")
	for i in 3:
		var b := _btn(Data.DIFFICULTY_NAMES[i], _pick_diff.bind(i), Vector2(96, 44))
		b.toggle_mode = true
		orow.add_child(b)
		diff_btns.append(b)
	mode_row = HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 6)
	var sep := _label(17, Color(1.0, 0.85, 0.45))
	sep.text = "   الأسلوب"
	mode_row.add_child(sep)
	for i in 2:
		var b := _btn(["كل ضد الكل", "أنت وحليف ضد اثنين"][i], _pick_mode.bind(i == 1), Vector2(170, 44))
		b.toggle_mode = true
		mode_row.add_child(b)
		mode_btns.append(b)
	orow.add_child(mode_row)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)
	_pick_diff(main.difficulty)
	_pick_map(menu_map)
	_pick_faction(menu_faction)
	_pick_mode(menu_teams)
	var start := _btn("ابدأ المعركة", func() -> void: main.start_from_menu(menu_map, menu_faction, menu_teams), Vector2(210, 58))
	start.add_theme_font_size_override("font_size", 24)
	start.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	var c := HBoxContainer.new()
	c.alignment = BoxContainer.ALIGNMENT_CENTER
	c.layout_direction = Control.LAYOUT_DIRECTION_RTL
	c.add_theme_constant_override("separation", 12)
	c.add_child(start)
	if SaveGame.exists():
		var resume := _btn("متابعة المعركة المحفوظة", func() -> void: main.resume_saved(), Vector2(240, 58))
		resume.add_theme_font_size_override("font_size", 17)
		c.add_child(resume)
	var tut := _btn("الدرس التعليمي", func() -> void: main.start_tutorial(), Vector2(140, 58))
	tut.add_theme_font_size_override("font_size", 17)
	c.add_child(tut)
	var camp := _btn("الحملة", func() -> void: show_campaign(true), Vector2(120, 58))
	camp.add_theme_font_size_override("font_size", 20)
	camp.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	c.add_child(camp)
	c.move_child(camp, 0)
	var mp := _btn("لعب جماعي\n(واي فاي)", func() -> void: _open_lobby(), Vector2(130, 58))
	mp.add_theme_font_size_override("font_size", 15)
	mp.add_theme_color_override("font_color", Color(0.6, 0.9, 1.0))
	c.add_child(mp)
	if "--shot-store" in OS.get_cmdline_user_args():
		open_store.call_deferred("armies")
	if "--shot-lobby" in OS.get_cmdline_user_args():
		(func() -> void:
			_open_lobby()
			Net.host_room("أحمد", menu_faction)
			Net.opts.map = 2
			Net.lobby.append({"id": 2, "name": "علي", "faction": 4})
			lobby_ui.view = "room"
			lobby_ui._refresh()).call_deferred()
	if Store.enabled():
		var shop := _btn("المتجر", func() -> void: open_store(""), Vector2(110, 58))
		shop.add_theme_font_size_override("font_size", 18)
		shop.add_theme_color_override("font_color", Color(0.5, 1.0, 0.6))
		c.add_child(shop)
	var trl := _btn("شاهد العرض", func() -> void: main.replay_trailer(), Vector2(120, 58))
	trl.add_theme_font_size_override("font_size", 17)
	c.add_child(trl)
	vb.add_child(c)


var lobby_ui: LobbyUI


func _open_lobby() -> void:
	if lobby_ui == null:
		lobby_ui = LobbyUI.new()
		root.add_child(lobby_ui)
		lobby_ui.setup(self)
	lobby_ui.open()


func _pick_map(i: int) -> void:
	menu_map = i
	for j in map_btns.size():
		map_btns[j].button_pressed = j == i
	map_desc.text = Maps.LIST[i].desc
	var pp := "res://assets/map_previews/m%d.jpg" % i
	map_preview.texture = load(pp) if ResourceLoader.exists(pp) else null
	if map_preview.is_inside_tree():
		map_preview.modulate.a = 0.3
		create_tween().tween_property(map_preview, "modulate:a", 1.0, 0.3)
	if mode_row:
		mode_row.visible = Maps.LIST[i].players == 4


func _pick_faction(i: int) -> void:
	if Store.faction_locked(i):
		open_store("armies")
		i = menu_faction if not Store.faction_locked(menu_faction) else 0
	menu_faction = i
	if Net.mode != Net.OFF and not Net.in_match:
		Net.set_faction(i)
	for j in fac_btns.size():
		fac_btns[j].button_pressed = j == i
		fac_thumbs[j].modulate = Color.WHITE if j == i else Color(0.55, 0.55, 0.55)
	var f: Dictionary = Data.FACTIONS[i]
	fac_desc.text = f.desc
	cmd_portrait.texture = Data.portrait(i)
	cmd_faction.text = f.name
	cmd_name.text = Data.COMMANDERS[i].name
	cmd_quote.text = Data.COMMANDERS[i].quote
	cmd_super.text = "السلاح الخارق: " + f.super.weapon
	if cmd_portrait.is_inside_tree():
		cmd_portrait.modulate.a = 0.3
		create_tween().tween_property(cmd_portrait, "modulate:a", 1.0, 0.35)


func _pick_mode(teams: bool) -> void:
	menu_teams = teams
	for j in mode_btns.size():
		mode_btns[j].button_pressed = (j == 1) == teams


func _pick_diff(i: int) -> void:
	main.difficulty = i
	for j in diff_btns.size():
		diff_btns[j].button_pressed = j == i


# ------------------------------------------------------------------ المتجر

var store_panel: Control
var store_box: VBoxContainer
var store_msg: Label


func open_store(focus: String) -> void:
	if store_panel == null:
		store_panel = _modal()
		store_panel.z_index = 50
		var p := _center_panel(620, 560)
		store_panel.add_child(p)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 10)
		p.add_child(vb)
		vb.add_child(_title("المتجر", 30, Color(1.0, 0.8, 0.35)))
		store_box = VBoxContainer.new()
		store_box.add_theme_constant_override("separation", 8)
		vb.add_child(store_box)
		store_msg = _title("", 15, Color(1.0, 0.7, 0.5))
		store_msg.autowrap_mode = TextServer.AUTOWRAP_WORD
		vb.add_child(store_msg)
		var close := _btn("إغلاق", func() -> void: store_panel.visible = false, Vector2(200, 50))
		close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		vb.add_child(close)
	for c in store_box.get_children():
		c.queue_free()
	store_msg.text = ""
	var order := ["full", "armies", "campaign", "no_ads"]
	if focus != "" and focus in order:
		order.erase(focus)
		order.insert(0, focus)
		if focus != "full":
			order.erase("full")
			order.insert(1, "full")
	for k in order:
		var pd: Dictionary = Store.PRODUCTS[k]
		var row := HBoxContainer.new()
		row.layout_direction = Control.LAYOUT_DIRECTION_RTL
		row.add_theme_constant_override("separation", 12)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var nm := _label(19, Color(1.0, 0.85, 0.45) if k == focus or (focus == "" and k == "full") else Color.WHITE)
		nm.text = pd.name
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		info.add_child(nm)
		var ds := _label(13, Color(0.78, 0.78, 0.75))
		ds.text = pd.desc
		ds.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		info.add_child(ds)
		row.add_child(info)
		var owned: bool = Store.owns(k)
		var buy := _btn("مملوك ✔" if owned else pd.price, _buy.bind(k), Vector2(120, 52))
		buy.disabled = owned
		buy.add_theme_font_size_override("font_size", 18)
		row.add_child(buy)
		store_box.add_child(row)
	store_panel.visible = true


func _buy(product: String) -> void:
	if not Store.billing_available():
		store_msg.text = "الشراء متاح في نسخة اللعبة من متجر Google Play."
		return
	store_msg.text = "جارٍ فتح نافذة الدفع..."
	Store.purchase(product, func(ok: bool) -> void:
		store_msg.text = "تم الشراء، شكراً لدعمك!" if ok else "لم يكتمل الشراء."
		if ok:
			open_store(product)
			_refresh_locks())


func _refresh_locks() -> void:
	for j in fac_btns.size():
		var lk := fac_btns[j].get_node_or_null("lock")
		if lk and not Store.faction_locked(j):
			lk.queue_free()
	if camp_panel and camp_panel.visible:
		show_campaign(true)


# ------------------------------------------------------------------ الحملة

var next_btn: Button
var again_btn: Button
var watch_btn: Button
var camp_panel: Control
var camp_btns: Array[Button] = []
var brief_pic: TextureRect
var brief_title: Label
var brief_speaker: Label
var brief_text: Label
var brief_objs: Label
var brief_start: Button
var camp_sel := 0


func _build_campaign() -> void:
	camp_panel = _modal()
	(camp_panel as ColorRect).color = Color(0, 0, 0, 0.82)
	var p := PanelContainer.new()
	p.set_anchors_preset(Control.PRESET_FULL_RECT)
	p.offset_left = 26
	p.offset_right = -26
	p.offset_top = 16
	p.offset_bottom = -12
	camp_panel.add_child(p)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	p.add_child(outer)
	outer.add_child(_title("الحملة: عاصفة الحديد", 32, Color(1.0, 0.75, 0.3)))
	var hb := HBoxContainer.new()
	hb.layout_direction = Control.LAYOUT_DIRECTION_RTL
	hb.add_theme_constant_override("separation", 18)
	hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(hb)
	# قائمة المهمات
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.custom_minimum_size.x = 280
	hb.add_child(list)
	for i in Campaign.MISSIONS.size():
		var b := _btn("", _pick_mission.bind(i), Vector2(280, 62))
		b.toggle_mode = true
		b.add_theme_font_size_override("font_size", 16)
		list.add_child(b)
		camp_btns.append(b)
	# الإيجاز
	var bv := HBoxContainer.new()
	bv.add_theme_constant_override("separation", 14)
	bv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(bv)
	var frame := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color(0, 0, 0)
	fsb.border_color = Color(0.85, 0.65, 0.3)
	fsb.set_border_width_all(2)
	frame.add_theme_stylebox_override("panel", fsb)
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	brief_pic = TextureRect.new()
	brief_pic.custom_minimum_size = Vector2(200, 260)
	brief_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	brief_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	frame.add_child(brief_pic)
	bv.add_child(frame)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_theme_constant_override("separation", 6)
	bv.add_child(tv)
	brief_title = _label(26, Color(1.0, 0.82, 0.4))
	tv.add_child(brief_title)
	brief_speaker = _label(15, Color(0.75, 0.75, 0.72))
	tv.add_child(brief_speaker)
	brief_text = _label(16, Color(0.93, 0.93, 0.9))
	brief_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	brief_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(brief_text)
	brief_objs = _label(16, Color(0.6, 1.0, 0.6))
	brief_objs.autowrap_mode = TextServer.AUTOWRAP_WORD
	tv.add_child(brief_objs)
	for l in [brief_title, brief_speaker, brief_text, brief_objs]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	outer.add_child(row)
	row.add_child(_btn("رجوع", func() -> void: show_campaign(false), Vector2(160, 56)))
	brief_start = _btn("ابدأ المهمة", func() -> void:
		if Store.mission_locked(camp_sel):
			open_store("campaign")
		else:
			main.start_mission(camp_sel), Vector2(260, 56))
	brief_start.add_theme_font_size_override("font_size", 22)
	brief_start.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	row.add_child(brief_start)


func show_campaign(v: bool) -> void:
	if camp_panel == null:
		_build_campaign()
	camp_panel.visible = v
	menu_panel.visible = not v
	if v:
		var un := Campaign.unlocked()
		for i in camp_btns.size():
			var md: Dictionary = Campaign.MISSIONS[i]
			var b := camp_btns[i]
			b.disabled = i > un and not Store.mission_locked(i)
			var tag := ("  ✔" if i < un else "") if i <= un else "  🔒"
			if Store.mission_locked(i):
				tag = "  🔒 مدفوعة"
			b.text = ("%d. %s" % [i + 1, md.title]) + tag
		_pick_mission(mini(un, Campaign.MISSIONS.size() - 1))


func _pick_mission(i: int) -> void:
	camp_sel = i
	for j in camp_btns.size():
		camp_btns[j].button_pressed = j == i
	var md: Dictionary = Campaign.MISSIONS[i]
	var sp := int(md.get("speaker", 0))
	brief_pic.texture = Data.portrait(sp)
	brief_title.text = "المهمة %d: %s" % [i + 1, md.title]
	brief_speaker.text = "إيجاز من %s — %s • الخريطة: %s" % [Data.COMMANDERS[sp].name, Data.FACTIONS[sp].name, Maps.LIST[md.map].name]
	brief_text.text = md.briefing
	var ob := "الأهداف:"
	for o in md.objectives:
		ob += "\n◆ " + String(o.text)
	if md.has("time_limit"):
		ob += "\n⏱ الوقت المتاح: %d دقيقة" % int(float(md.time_limit) / 60.0)
	brief_objs.text = ob
	if Store.mission_locked(i):
		brief_start.disabled = false
		brief_start.text = "افتح الحملة كاملة"
	else:
		brief_start.disabled = i > Campaign.unlocked()
		brief_start.text = "ابدأ المهمة"


func _build_pause() -> void:
	pause_panel = _modal()
	var p := _center_panel(380, 650)
	pause_panel.add_child(p)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	p.add_child(vb)
	vb.add_child(_title("متوقفة مؤقتاً", 30, Color.WHITE))
	vb.add_child(_btn("متابعة", func() -> void: main.toggle_pause(), Vector2(300, 54)))
	var q := _btn("", func() -> void: pass, Vector2(300, 54))
	Game.load_quality()
	q.text = "جودة الرسوم: " + Game.QUALITY_NAMES[Game.quality]
	q.pressed.connect(func() -> void:
		main.toggle_quality()
		q.text = "جودة الرسوم: " + Game.QUALITY_NAMES[Game.quality])
	vb.add_child(q)
	var snd := _btn("", func() -> void: pass, Vector2(300, 54))
	snd.text = "المؤثرات والأصوات: " + ("تشغيل" if Sfx.enabled else "إيقاف")
	snd.pressed.connect(func() -> void:
		Sfx.enabled = not Sfx.enabled
		snd.text = "المؤثرات والأصوات: " + ("تشغيل" if Sfx.enabled else "إيقاف"))
	vb.add_child(snd)
	var mus := _btn("", func() -> void: pass, Vector2(300, 54))
	mus.text = "الموسيقى: " + ("تشغيل" if Sfx.music_on else "إيقاف")
	mus.pressed.connect(func() -> void:
		Sfx.music_on = not Sfx.music_on
		main.audio.refresh_music_volume()
		mus.text = "الموسيقى: " + ("تشغيل" if Sfx.music_on else "إيقاف"))
	vb.add_child(mus)
	Game.load_settings()
	_slider_row(vb, "الموسيقى", Game.music_vol, 0.0, 1.0, func(v: float) -> void:
		Game.music_vol = v
		Game.apply_audio_volumes()
		Game.save_settings())
	_slider_row(vb, "المؤثرات", Game.sfx_vol, 0.0, 1.0, func(v: float) -> void:
		Game.sfx_vol = v
		Game.apply_audio_volumes()
		Game.save_settings())
	_slider_row(vb, "سرعة الكاميرا", Game.cam_speed, 0.6, 1.8, func(v: float) -> void:
		Game.cam_speed = v
		Game.save_settings())
	var vib := _btn("الاهتزاز: يعمل" if Game.vibration else "الاهتزاز: متوقف", func() -> void: pass, Vector2(300, 48))
	vib.pressed.connect(func() -> void:
		Game.vibration = not Game.vibration
		vib.text = "الاهتزاز: يعمل" if Game.vibration else "الاهتزاز: متوقف"
		Game.save_settings())
	vb.add_child(vib)
	vb.add_child(_btn("إعادة المعركة", func() -> void: main.restart(true), Vector2(300, 54)))
	vb.add_child(_btn("حفظ والخروج للقائمة", func() -> void: main.save_and_quit(), Vector2(300, 54)))


func _build_end() -> void:
	end_panel = _modal()
	var p := _center_panel(460, 400)
	end_panel.add_child(p)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	p.add_child(vb)
	end_title = _title("", 44, Color.WHITE)
	vb.add_child(end_title)
	end_stats = _label(17, Color.WHITE)
	vb.add_child(end_stats)
	end_stats.autowrap_mode = TextServer.AUTOWRAP_WORD
	end_stats.custom_minimum_size.x = 420
	next_btn = _btn("المهمة التالية ◀", func() -> void: main.start_mission(main.campaign_mission + 1), Vector2(300, 54))
	next_btn.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	vb.add_child(next_btn)
	again_btn = _btn("معركة جديدة", func() -> void: main.restart(true), Vector2(300, 54))
	vb.add_child(again_btn)
	watch_btn = _btn("متابعة مشاهدة المعركة", func() -> void: end_panel.visible = false, Vector2(300, 54))
	vb.add_child(watch_btn)
	vb.add_child(_btn("القائمة الرئيسية", func() -> void: main.restart(false), Vector2(300, 54)))


# ------------------------------------------------------------------ العرض

func on_icons_ready() -> void:
	for k in power_btns:
		power_btns[k].icon_tex = _power_icon(k)
	launch_btn.icon_tex = main.icons.get_icon("launch")
	refresh_commands()


func show_menu(v: bool) -> void:
	menu_panel.visible = v
	top_bar.visible = not v
	bottom.visible = not v
	powers_box.visible = not v


func show_pause(v: bool) -> void:
	pause_panel.visible = v


func show_end(won: bool, stats: String) -> void:
	end_panel.visible = true
	end_title.text = "النصر!" if won else "الهزيمة"
	var camp: bool = main.campaign_mission >= 0
	if camp:
		end_title.text = "أُنجزت المهمة!" if won else "فشلت المهمة"
	next_btn.visible = camp and won and main.campaign_mission + 1 < Campaign.MISSIONS.size()
	again_btn.text = "أعد المهمة" if camp else "معركة جديدة"
	var net: bool = main.net_host or main.net_client
	again_btn.visible = not net
	watch_btn.visible = net and not main.game_over
	end_title.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5) if won else Color(1.0, 0.4, 0.3))
	end_stats.text = stats


## وميض أبيض يملأ الشاشة (الصاروخ الاستراتيجي)
func flash_screen() -> void:
	flash_rect.color.a = 0.9
	var tw := create_tween()
	tw.tween_property(flash_rect, "color:a", 0.0, 1.6).set_ease(Tween.EASE_OUT)


## إطار ذهبي متوهج: يظهر بنعومة عند مرور الفأرة، ويبقى نابضاً خفيفاً حول العنصر المختار
func _add_glow(b: Button) -> void:
	var gp := Panel.new()
	gp.set_anchors_preset(Control.PRESET_FULL_RECT)
	gp.offset_left = -3
	gp.offset_top = -3
	gp.offset_right = 3
	gp.offset_bottom = 3
	gp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = Color(1.0, 0.82, 0.35)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.shadow_color = Color(1.0, 0.72, 0.2, 0.55)
	sb.shadow_size = 12
	gp.add_theme_stylebox_override("panel", sb)
	gp.modulate.a = 0.0
	b.add_child(gp)
	b.set_meta("glow", gp)
	b.add_to_group("glow_btn")
	b.mouse_entered.connect(func(): b.set_meta("hover", true))
	b.mouse_exited.connect(func(): b.set_meta("hover", false))


func _update_glows(delta: float) -> void:
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.004)
	for b in get_tree().get_nodes_in_group("glow_btn"):
		if not is_instance_valid(b) or not b.has_meta("glow"):
			continue
		var gp: Control = b.get_meta("glow")
		var want := 1.0 if b.get_meta("hover", false) else (0.7 * pulse if b.button_pressed or b.get_meta("pulse", false) else 0.0)
		gp.modulate.a = move_toward(gp.modulate.a, want, delta * 6.0)


## خلفية متدرجة داكنة خلف النصوص الوسطى (تتلاشى نحو الأطراف) لتبقى مقروءة فوق الرمل
func _band_style() -> StyleBoxTexture:
	var g := Gradient.new()
	g.set_color(0, Color(0.03, 0.03, 0.03, 0.0))
	g.set_color(1, Color(0.03, 0.03, 0.03, 0.0))
	g.add_point(0.22, Color(0.04, 0.035, 0.03, 0.72))
	g.add_point(0.78, Color(0.04, 0.035, 0.03, 0.72))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	var sb := StyleBoxTexture.new()
	sb.texture = gt
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.content_margin_left = 60
	sb.content_margin_right = 60
	return sb


func msg(text: String, col := Color.WHITE) -> void:
	if main and main.demo:
		return
	msg_lbl.text = text
	msg_lbl.add_theme_color_override("font_color", col)
	msg_t = 3.5


func blocks(p: Vector2) -> bool:
	for c: Control in [top_bar, bottom, powers_box, place_bar, menu_panel, pause_panel, end_panel]:
		if c.visible and c.get_global_rect().has_point(p):
			return true
	if pick_panel and pick_panel.visible:
		return true
	if camp_panel and camp_panel.visible:
		return true
	if group_box and group_box.visible and group_box.get_global_rect().has_point(p):
		return true
	return false


func selection_changed() -> void:
	refresh_commands()


## يملأ شبكة الأوامر حسب ما هو محدد (مثل ألعاب الاستراتيجية)
func refresh_commands() -> void:
	if main == null or slots.is_empty():
		return
	var entries: Array = []   # [id, icon_key, title, sub]
	var sel: Array = main.selection.filter(func(e) -> bool: return Entity.valid(e) and e.team == 0)
	ctx_src = null
	if sel.is_empty():
		for k in ["hq", "barracks", "factory", "airfield"]:
			if main.teams[0].count(k) > 0:
				entries.append(["s:" + k, k, Data.building_name(k, main.teams[0].faction), ""])
		if _has_unit("dozer"):
			entries.append(["s:dozer", "dozer", "الجرافات", ""])
		if _has_unit("harvester"):
			entries.append(["s:harvester", "harvester", "الشاحنات", ""])
		entries.append(["c:army", "", "كل الجيش", ""])
		entries.append(["c:idle", "", "الوحدات العاطلة", ""])
		entries.append(["c:damaged", "", "المتضررة", ""])
	elif sel[0] is Structure:
		if not sel[0].is_oil() and sel[0].occ_count() > 0:
			entries.append(["c:eject", "", "إخلاء المبنى", ""])
	elif sel[0].is_building():
		var b: Building = sel[0]
		if b.complete and b.is_producer():
			ctx_src = b
			for k in main.teams[0].produces(b.kind):
				entries.append(["u:" + k, k, Data.UNITS[k].name, "$%d" % main.cost_of(0, k)])
		if b.complete:
			ctx_src = b
			for k in b.upgrades_here():
				if main.upgrade_state(0, k) < 2:
					entries.append(["r:" + k, "", Data.UPGRADES[k].name, "$%d" % Data.UPGRADES[k].cost])
		if b.kind == "silo" and b.complete:
			entries.append(["c:launch", "launch", "إطلاق", ""])
		if b.kind == "radar" and b.complete:
			var cd := maxf(0.0, main.scan_ready - main.time)
			entries.append(["c:scan", "", "مسح راداري", "جاهز" if cd <= 0.0 else "%d ث" % int(cd)])
		if b.kind == "hacker" and b.complete:
			var cd2 := maxf(0.0, main.hack_ready - main.time)
			entries.append(["c:hack", "", "اختراق الاستطلاع", "جاهز" if cd2 <= 0.0 else "%d ث" % int(cd2)])
		if b.occ_count() > 0:
			entries.append(["c:eject", "", "إخلاء المخبأ", ""])
		if b.kind == "tunnel" and b.complete and not main.teams[0].tunnel_pool.is_empty():
			entries.append(["c:tunnel_exit", "", "إخراج هنا (%d)" % main.teams[0].tunnel_pool.size(), ""])
		if b.kind == "strategy" and b.complete:
			for k in Data.STANCES:
				entries.append(["c:st_" + k, "", Data.STANCES[k].name, "✓" if main.teams[0].stance == k else ""])
		if b.kind != "hq":
			entries.append(["c:sell", "", "بيع" if b.complete else "إلغاء البناء", ""])
	else:
		var has_dozer := false
		var has_army := false
		for e in sel:
			if e.is_dozer():
				has_dozer = true
			if e.can_attack():
				has_army = true
		if has_dozer:
			# صفحتان: المباني الأساسية، والدفاعات
			for k in main.teams[0].build_menu():
				if Data.BUILDINGS[k].has("def") == (build_page == 1):
					entries.append(["b:" + k, k, Data.building_name(k, main.teams[0].faction), "$%d" % Data.BUILDINGS[k].cost])
			entries.append(["c:page", "", "الدفاعات ←" if build_page == 0 else "المباني ←", ""])
		if has_army:
			entries.append(["c:amove", "", "هجوم وتقدّم", ""])
			entries.append(["c:guard", "", "حراسة", ""])
		entries.append(["c:wp", "", "نقاط مسار", ""])
		if sel.size() > 1:
			entries.append(["c:form", "", "التشكيل", main.FORMATIONS[main.formation]])
		for e in sel:
			if e is Unit and not e.passengers.is_empty():
				entries.append(["c:unload", "", "إنزال الركاب", ""])
				break
		entries.append(["c:stop", "", "توقف", ""])
		if not has_dozer:
			entries.append(["c:army", "", "كل الجيش", ""])
			entries.append(["c:damaged", "", "المتضررة", ""])
	for i in slots.size():
		var b := slots[i]
		if i < entries.size():
			var e: Array = entries[i]
			b.configure(e[0], main.icons.get_icon(e[1]) if e[1] != "" else null, e[2], e[3])
			b.visible = true
			b.modulate.a = 1.0
		else:
			b.configure("", null, "")
			b.modulate.a = 0.25
			b.visible = true


func _has_unit(k: String) -> bool:
	for u in main.units:
		if u.team == 0 and u.kind == k:
			return true
	return false


func _on_cmd(id: String) -> void:
	if id == "":
		return
	main.audio.ui_sound("click")
	var parts := id.split(":")
	var k := parts[1]
	match parts[0]:
		"b":
			main.player_choose_building(k)
		"u":
			main.player_queue_unit(k, ctx_src)
		"r":
			if main.queue_upgrade(0, k, ctx_src):
				msg("بدأ البحث: %s — %s" % [Data.UPGRADES[k].name, Data.UPGRADES[k].desc], Color(0.7, 0.9, 1.0))
			elif main.teams[0].money < Data.UPGRADES[k].cost:
				main.audio.say("no_money")
		"s":
			main.select_kind(k)
		"c":
			match k:
				"army":
					main.select_army()
				"idle":
					main.select_idle()
				"damaged":
					main.select_damaged()
				"form":
					main.cycle_formation()
				"stop":
					main.stop_selected()
				"sell":
					main.sell_selected()
				"launch":
					main.player_launch()
				"scan":
					main.player_scan()
				"hack":
					main.player_hack()
				"eject":
					main.eject_selected()
				"unload":
					for e in main.selection:
						if Entity.valid(e) and e is Unit and not e.passengers.is_empty():
							e.unload()
					refresh_commands()
				"amove":
					main.player_attack_move()
				"guard":
					main.player_guard()
				"page":
					build_page = 1 - build_page
					refresh_commands()
				"tunnel_exit":
					if Entity.valid(ctx_src) and ctx_src.kind == "tunnel":
						ctx_src.tunnel_exit()
					refresh_commands()
				"st_attack", "st_defense", "st_scout":
					var sk: String = k.substr(3)
					main.teams[0].stance = sk
					if main.net_client:
						main.net_cmd_simple("stance", sk)
					msg("وضعية الجيش: %s — %s" % [Data.STANCES[sk].name, Data.STANCES[sk].desc], Color(1.0, 0.85, 0.4))
					refresh_commands()
				"wp":
					main.toggle_waypoints()


func _on_cmd_long(id: String) -> void:
	var parts := id.split(":")
	if parts.size() == 2 and parts[0] == "u":
		main.player_cancel_unit(parts[1], ctx_src)
	elif parts.size() == 2 and parts[0] == "r" and Entity.valid(ctx_src):
		main.cancel_unit(0, "@" + parts[1], ctx_src)


func _process(delta: float) -> void:
	_update_glows(delta)
	if unlock_panel and unlock_t > 0.0:
		if main == null or main.shot_path == "":
			unlock_t -= delta
		if unlock_t <= 0.6:
			unlock_panel.modulate.a = maxf(0.0, unlock_t / 0.6)
		if unlock_t <= 0.0:
			unlock_panel.queue_free()
			unlock_panel = null
	if main == null or main.teams.is_empty():
		return
	if msg_t > 0.0:
		msg_t -= delta
		msg_lbl.modulate.a = clampf(msg_t, 0.0, 1.0)
	msg_lbl.visible = msg_t > 0.0 and msg_lbl.text != ""
	if intro_lbl:
		# حد للخطوة: أول إطار بعد التحميل قد يكون طويلاً
		intro_t = maxf(0.0, intro_t - minf(delta, 0.1))
		intro_lbl.modulate.a = clampf(intro_t, 0.0, 1.0)
		intro_lbl.visible = intro_t > 0.0 and main.running
	if legend:
		legend.visible = top_bar.visible
		for i in legend_rows.size():
			var tm: Team = main.teams[i]
			(legend_rows[i] as Label).modulate.a = 0.45 if tm.defeated else 1.0
	var t: Team = main.teams[0]
	shown_money = move_toward(shown_money, t.money, maxf(absf(t.money - shown_money) * delta * 6.0, 30.0 * delta))
	money_lbl.text = "$ %d" % int(round(shown_money))
	power_bar.queue_redraw()
	var rk := t.rank()
	var nxt := "" if rk >= 3 else " (%d%%)" % int(clampf(t.cmd_points / Data.COMMANDER_RANK_PTS[rk + 1], 0.0, 1.0) * 100)
	rank_lbl.text = "رتبة القائد " + "★".repeat(rk) + nxt
	place_bar.visible = main.placing != ""
	# تحذير صاروخ العدو
	var eta: float = main.enemy_silo_eta()
	if eta < INF:
		alert_lbl.text = "سلاح العدو الاستراتيجي: %d:%02d" % [int(eta) / 60, int(eta) % 60] if eta > 0.5 else "سلاح العدو الاستراتيجي جاهز!"
	else:
		alert_lbl.text = ""
	if group_box:
		group_box.visible = top_bar.visible
		if legend:
			group_box.offset_top = legend.position.y + legend.size.y + 6
		for i in group_btns.size():
			var n: int = main.group_members(i).size() if Engine.get_process_frames() % 15 == 0 else (group_btns[i] as CmdButton).count
			(group_btns[i] as CmdButton).count = n
			(group_btns[i] as CmdButton).locked = n == 0
	# قدرات القائد ونقاط الجنرال
	if pick_btn:
		var pl := t.points_left()
		pick_btn.visible = pl > 0 and top_bar.visible
		pick_btn.flash = pl > 0
		pick_btn.sub = "%d" % pl
	for k in power_btns:
		var b: CmdButton = power_btns[k]
		var need: int = Data.POWERS[k].rank
		b.locked = rk < need
		b.sub = ("رتبة %d" % need) if rk < need else ""
		var left: float = t.power_ready[k] - main.time
		b.cooldown = clampf(left / Data.POWERS[k].cooldown, 0.0, 1.0) if not b.locked else 0.0
		b.flash = main.targeting == k
	var silo = main.own_silo()
	launch_btn.visible = silo != null
	if silo:
		launch_btn.progress = clampf(silo.charge / silo.data.charge, 0.0, 1.0)
		launch_btn.flash = silo.silo_ready()
	# حالة أزرار الشبكة
	for b in slots:
		if b.id == "":
			continue
		var parts := b.id.split(":")
		var k := parts[1]
		match parts[0]:
			"b":
				b.locked = not main.can_build(0, k) or t.money < Data.BUILDINGS[k].cost
				b.flash = main.placing == k
			"r":
				var st: int = main.upgrade_state(0, k)
				b.locked = st == 0 and t.money < Data.UPGRADES[k].cost
				b.flash = false
				if Entity.valid(ctx_src):
					b.count = ctx_src.queue.count("@" + k)
					b.progress = ctx_src.qprog if (ctx_src.queue.size() > 0 and ctx_src.queue[0] == "@" + k) else 0.0
			"u":
				b.locked = not main.can_queue(0, k) or t.money < main.cost_of(0, k)
				if Entity.valid(ctx_src):
					b.count = ctx_src.queue.count(k)
					b.progress = ctx_src.qprog if (ctx_src.queue.size() > 0 and ctx_src.queue[0] == k) else 0.0
			"c":
				if k == "launch":
					var s = main.own_silo()
					b.progress = clampf(s.charge / s.data.charge, 0.0, 1.0) if s else 0.0
					b.flash = s != null and s.silo_ready()
				elif k == "amove":
					b.flash = main.targeting == "amove"
				elif k == "guard":
					b.flash = main.targeting == "guard"
				elif k.begins_with("st_"):
					b.flash = main.teams[0].stance == k.substr(3)
				elif k == "wp":
					b.flash = main.waypoint_mode
