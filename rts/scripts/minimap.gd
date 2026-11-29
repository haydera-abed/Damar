class_name Minimap
extends Control
## الخريطة المصغرة: الأرض والضباب ونقاط الوحدات وإطار الكاميرا. انقر/اسحب لتحريك الكاميرا.

var main: Node
var base := PackedByteArray()
var pixels := PackedByteArray()
var img: Image
var tex: ImageTexture
var refresh_t := 0.0
var dragging := false


func setup(m: Node, px := 212) -> void:
	main = m
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var g: MapGrid = main.grid
	base.resize(g.w * g.h * 3)
	pixels.resize(g.w * g.h * 3)
	for i in g.w * g.h:
		var c := Color(0.5, 0.46, 0.32)
		if g.blocked[i] == MapGrid.TERRAIN:
			c = Color(0.3, 0.29, 0.27)
		var n := float((i * 7919) % 13) / 13.0
		c = c.darkened(n * 0.08)
		base[i * 3] = c.r8
		base[i * 3 + 1] = c.g8
		base[i * 3 + 2] = c.b8
	img = Image.create_from_data(g.w, g.h, false, Image.FORMAT_RGB8, base)
	tex = ImageTexture.create_from_image(img)


func _process(delta: float) -> void:
	if main == null:
		return
	refresh_t -= delta
	if refresh_t <= 0.0:
		refresh_t = 0.5
		_rebuild()
	queue_redraw()


func _rebuild() -> void:
	var g: MapGrid = main.grid
	var fog: Fog = main.fog
	for i in g.w * g.h:
		var r: int = base[i * 3]
		var gg: int = base[i * 3 + 1]
		var b: int = base[i * 3 + 2]
		if g.ore[i] > 0.0:
			r = 230
			gg = 180
			b = 50
		var f := 1.0
		if not fog.reveal_all:
			if fog.vis[i] == 0:
				f = 0.5 if fog.explored[i] else 0.06
		pixels[i * 3] = int(r * f)
		pixels[i * 3 + 1] = int(gg * f)
		pixels[i * 3 + 2] = int(b * f)
	img.set_data(g.w, g.h, false, Image.FORMAT_RGB8, pixels)
	tex.update(img)


func _to_map(p: Vector3) -> Vector2:
	var world := Vector2(Data.MAP_W, Data.MAP_H) * Data.CELL
	return Vector2(p.x / world.x, p.z / world.y) * size


func _draw() -> void:
	if tex == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size).grow(2), Color(0, 0, 0, 0.8))
	draw_texture_rect(tex, Rect2(Vector2.ZERO, size), false)
	# بلا رادار (أو مع نقص الطاقة): الأرض فقط بلا وحدات ولا مبانٍ
	var t0: Team = main.teams[0]
	var radar: bool = (t0.count("radar") > 0 and not t0.low_power()) or main.fog.reveal_all
	if not radar:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.45))
		var font := get_theme_font("font")
		draw_string(font, Vector2(0, size.y * 0.5), "ابنِ محطة رادار" if t0.count("radar") == 0 else "الرادار متوقف: الطاقة منخفضة",
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, Color(1.0, 0.8, 0.5))
		_draw_view_frame()
		return
	for b in main.buildings:
		if not main.allied(b.team, 0) and not (b.seen or main.fog.reveal_all):
			continue
		var r: Rect2 = b.rect()
		var a := _to_map(Vector3(r.position.x, 0, r.position.y))
		var e := _to_map(Vector3(r.end.x, 0, r.end.y))
		draw_rect(Rect2(a, e - a), Data.TEAM_COLORS[b.team].lightened(0.2))
	for st in main.structures:
		if not (st.seen or main.fog.reveal_all):
			continue
		var sr: Rect2 = st.rect()
		var sa := _to_map(Vector3(sr.position.x, 0, sr.position.y))
		var se := _to_map(Vector3(sr.end.x, 0, sr.end.y))
		var sc: Color = Color(0.75, 0.72, 0.6) if st.team < 0 else Data.TEAM_COLORS[st.team]
		if st.is_oil():
			draw_circle((sa + se) * 0.5, 3.0, Color(0.1, 0.1, 0.1))
			draw_circle((sa + se) * 0.5, 2.0, sc)
		else:
			draw_rect(Rect2(sa, se - sa), sc.darkened(0.2))
	for u in main.units:
		if not main.allied(u.team, 0) and not u.visible:
			continue
		var p := _to_map(u.position)
		var s := 3.0 if u.is_vehicle else 2.0
		var c: Color = Data.TEAM_COLORS[u.team].lightened(0.35)
		if u.selected:
			c = Color(0.6, 1.0, 0.6)
		draw_rect(Rect2(p - Vector2(s, s) * 0.5, Vector2(s, s)), c)
	_draw_view_frame()


func _draw_view_frame() -> void:
	# إطار الكاميرا
	var ic: InputCtrl = main.input_ctrl
	var vs := get_viewport().get_visible_rect().size
	var corners: Array = [Vector2(0, 0), Vector2(vs.x, 0), vs, Vector2(0, vs.y)]
	var pts := PackedVector2Array()
	for c in corners:
		var gp = ic.screen_to_ground(c)
		if gp == null:
			return
		pts.append(_to_map(gp).clamp(Vector2.ZERO, size))
	pts.append(pts[0])
	draw_polyline(pts, Color(1, 1, 1, 0.85), 1.5)


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		dragging = ev.pressed
		if dragging:
			_jump(ev.position)
		accept_event()
	elif ev is InputEventMouseMotion and dragging:
		_jump(ev.position)
		accept_event()


func _jump(local: Vector2) -> void:
	var world := Vector2(Data.MAP_W, Data.MAP_H) * Data.CELL
	var p := local / size * world
	main.input_ctrl.center_on(Vector3(p.x, 0, p.y))
