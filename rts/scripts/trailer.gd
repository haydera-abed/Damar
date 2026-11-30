class_name Trailer
extends CanvasLayer
## العرض الافتتاحي (تريلر): لقطات سينمائية حية من معركة حقيقية، عبارات حماسية،
## استعراض قادة الجيوش الستة، صاروخ استراتيجي، ثم شعار اللعبة. يمكن تخطيه بلمسة.
## بعده تبقى المعركة تدور خلف القائمة الرئيسية بكاميرا تدور ببطء.

const LENGTH := 33.0
const VIDEO := "res://assets/trailer/trailer.ogv"
## مع الفيديو السينمائي: عبارات فوق اللقطات، ثم القادة والشعار على خلفية سوداء
const VIDEO_CAPTIONS := [
	[0.8, 4.6, "في عالمٍ مزّقته الحروب..."],
	[5.4, 9.4, "جيوشٌ تتقدّم... وأرضٌ تحترق"],
	[10.6, 14.6, "حين تتكلم المدافع، يصمت كل شيء"],
	[15.4, 19.4, "كل قرار... يحسم المعركة"],
	[20.8, 25.0, "أطلق سلاحك الفتّاك"],
	[30.6, 36.2, "ستة جيوش. ستة قادة. أرضٌ واحدة."],
]
var video_mode := false
var video: VideoStreamPlayer
var length := LENGTH
var cap_list: Array = []
var mont_a := 9.4
var mont_b := 15.6
var title_t := 27.8

var main: Node
var cam: Camera3D
var t := 0.0
var playing := false
var menu_mode := false
var orbit_a := 0.0
var cam_pos := Vector3.ZERO
var cam_look := Vector3.ZERO
var snap := true
var fired := false
var next_boom := 0.0
var shake := 0.0

var root: Control
var bars: Array[ColorRect] = []
var fade: ColorRect
var flash: ColorRect
var caption: Label
var title: Label
var subtitle: Label
var tagline: Label
var montage: HBoxContainer
var cards: Array[Control] = []
var skip_btn: Button
var music_started := false
var boom_player: AudioStreamPlayer

const CAPTIONS := [
	[0.8, 4.0, "في عالمٍ مزّقته الحروب..."],
	[5.0, 9.0, "حين تتكلم المدافع، يصمت كل شيء"],
	[9.6, 15.2, "ستة جيوش. ستة قادة. أرضٌ واحدة."],
	[16.0, 21.0, "كل قرار... يحسم المعركة"],
	[21.8, 26.5, "أطلق سلاحك الفتّاك"],
]


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	cam = Camera3D.new()
	cam.fov = 50.0
	cam.far = 900.0
	main.add_child(cam)
	if main.input_ctrl.cam:
		cam.attributes = main.input_ctrl.cam.attributes.duplicate() if main.input_ctrl.cam.attributes else null
		if cam.attributes is CameraAttributesPractical:
			(cam.attributes as CameraAttributesPractical).dof_blur_far_enabled = false
		cam.environment = main.input_ctrl.cam.environment
	cam.make_current()
	boom_player = AudioStreamPlayer.new()
	boom_player.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
	add_child(boom_player)
	_build_ui()


func _build_ui() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = main.hud.theme_res
	add_child(root)
	fade = ColorRect.new()
	fade.color = Color(0, 0, 0, 1)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(fade)
	for top in [true, false]:
		var b := ColorRect.new()
		b.color = Color.BLACK
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.set_anchors_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		root.add_child(b)
		bars.append(b)
	_set_bars(0.0)
	caption = _lbl(38, Color(1.0, 0.92, 0.75))
	caption.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	caption.offset_left = -600
	caption.offset_right = 600
	caption.offset_top = -170
	caption.offset_bottom = -110
	root.add_child(caption)
	montage = HBoxContainer.new()
	montage.alignment = BoxContainer.ALIGNMENT_CENTER
	montage.add_theme_constant_override("separation", 14)
	montage.set_anchors_preset(Control.PRESET_CENTER)
	montage.offset_left = -640
	montage.offset_right = 640
	montage.offset_top = -205
	montage.offset_bottom = 150
	montage.layout_direction = Control.LAYOUT_DIRECTION_RTL
	montage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(montage)
	for i in Data.FACTIONS.size():
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 4)
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var frame := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0)
		sb.border_color = Data.TEAM_COLORS[0].lerp(Color(1.0, 0.8, 0.4), 0.7)
		sb.set_border_width_all(2)
		frame.add_theme_stylebox_override("panel", sb)
		var tr := TextureRect.new()
		tr.texture = Data.portrait(i)
		tr.custom_minimum_size = Vector2(186, 248)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		frame.add_child(tr)
		vb.add_child(frame)
		var n := _lbl(20, Color(1.0, 0.85, 0.45))
		n.text = Data.FACTIONS[i].name
		vb.add_child(n)
		var c := _lbl(14, Color(0.85, 0.85, 0.85))
		c.text = Data.COMMANDERS[i].name
		vb.add_child(c)
		vb.modulate.a = 0.0
		montage.add_child(vb)
		cards.append(vb)
	title = _lbl(120, Color(1.0, 0.72, 0.25))
	title.text = "دمار"
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color(0.15, 0.04, 0.0))
	title.set_anchors_preset(Control.PRESET_CENTER)
	title.offset_left = -500
	title.offset_right = 500
	title.offset_top = -170
	title.offset_bottom = 10
	title.pivot_offset = Vector2(500, 90)
	root.add_child(title)
	subtitle = _lbl(44, Color(1.0, 0.9, 0.7))
	subtitle.text = "جبهة النار"
	subtitle.set_anchors_preset(Control.PRESET_CENTER)
	subtitle.offset_left = -500
	subtitle.offset_right = 500
	subtitle.offset_top = 10
	subtitle.offset_bottom = 70
	root.add_child(subtitle)
	tagline = _lbl(22, Color(0.85, 0.85, 0.85))
	tagline.text = "ابنِ قاعدتك • قُد جيشك • اسحق أعداءك"
	tagline.set_anchors_preset(Control.PRESET_CENTER)
	tagline.offset_left = -500
	tagline.offset_right = 500
	tagline.offset_top = 86
	tagline.offset_bottom = 120
	root.add_child(tagline)
	for l in [title, subtitle, tagline]:
		l.modulate.a = 0.0
	flash = ColorRect.new()
	flash.color = Color(1.0, 0.95, 0.85, 0.0)
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(flash)
	skip_btn = main.hud._btn("تخطي  ◀◀", skip, Vector2(130, 44))
	skip_btn.position = Vector2(16, 14)
	skip_btn.modulate.a = 0.75
	root.add_child(skip_btn)
	skip_btn.visible = false


func _lbl(sz: int, col: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _set_bars(h: float) -> void:
	bars[0].offset_top = 0
	bars[0].offset_bottom = h
	bars[1].offset_top = -h
	bars[1].offset_bottom = 0


# ------------------------------------------------------------------ التشغيل

func play() -> void:
	playing = true
	t = 0.0
	skip_btn.visible = true
	cap_list = CAPTIONS
	if ResourceLoader.exists(VIDEO):
		video_mode = true
		video = VideoStreamPlayer.new()
		video.stream = load(VIDEO)
		video.expand = true
		video.set_anchors_preset(Control.PRESET_FULL_RECT)
		video.mouse_filter = Control.MOUSE_FILTER_IGNORE
		video.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
		root.add_child(video)
		root.move_child(video, 0)
		video.play()
		cap_list = VIDEO_CAPTIONS
		mont_a = 30.4
		mont_b = 36.4
		title_t = 37.0
		length = 42.0
		main.audio.play_music("battle_action", 0.3)
	else:
		main.audio.play_music("battle_action", 0.3)


func skip() -> void:
	if playing:
		to_menu(true)


func _input(ev: InputEvent) -> void:
	if not playing or t < 0.6:
		return
	if (ev is InputEventScreenTouch and ev.pressed) or (ev is InputEventMouseButton and ev.pressed):
		var p: Vector2 = ev.position
		if not skip_btn.get_global_rect().has_point(p):
			get_viewport().set_input_as_handled()
			skip()
	elif ev is InputEventKey and ev.pressed and ev.keycode in [KEY_ESCAPE, KEY_SPACE, KEY_ENTER]:
		get_viewport().set_input_as_handled()
		skip()


## ينهي العرض ويظهر القائمة فوق المعركة الحية
func to_menu(animated: bool) -> void:
	playing = false
	if video:
		video.stop()
		video.queue_free()
		video = null
	menu_mode = true
	skip_btn.visible = false
	caption.text = ""
	montage.visible = false
	for l in [title, subtitle, tagline]:
		l.modulate.a = 0.0
	_set_bars(0.0)
	orbit_a = 0.0
	snap = true
	main.audio.play_music("menu", 1.5)
	main.hud.show_menu(true)
	if animated:
		fade.color.a = 1.0
		main.hud.menu_panel.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(fade, "color:a", 0.0, 1.2)
		tw.parallel().tween_property(main.hud.menu_panel, "modulate:a", 1.0, 1.0).set_delay(0.3)
	else:
		fade.color.a = 0.0


func _process(delta: float) -> void:
	if main == null or main.terrain == null:
		return
	if playing:
		# خطوة محدودة: عند بطء الإطارات الأولى يتباطأ العرض بدل أن يقفز
		delta = minf(delta, 0.05)
		if video_mode and video and video.is_playing():
			t = maxf(t, video.stream_position)
		else:
			t += delta
		if video_mode:
			_timeline_video(delta)
		else:
			_timeline(delta)
		if t >= length:
			to_menu(true)
	elif menu_mode:
		_menu_cam(delta)
	_apply_cam(delta)


# ------------------------------------------------------------------ الكاميرا

func _ground(p: Vector3) -> Vector3:
	return Vector3(p.x, main.terrain.height(p.x, p.z), p.z)


func _army_center(team: int) -> Vector3:
	var s := Vector3.ZERO
	var n := 0
	for u in main.units:
		if u.alive and u.team == team and not u.is_dozer() and not u.is_harvester():
			s += u.position
			n += 1
	if n == 0:
		return main.grid.to_world(main.base_cells[team])
	return s / n


## مكان الاشتباك: وحدة من جيش اللاعب تقاتل الآن، وإلا مركز جيشه
var _fight := Vector3.INF


func _fight_point() -> Vector3:
	for u in main.units:
		if u.alive and u.team == 0 and u.state == Unit.ATTACK:
			var p: Vector3 = u.position
			if _fight == Vector3.INF or _fight.distance_to(p) > 25.0:
				_fight = p
			else:
				_fight = _fight.lerp(p, 0.02)
			return _ground(_fight)
	if _fight == Vector3.INF:
		_fight = _army_center(0)
	return _ground(_fight)


func _base(team: int) -> Vector3:
	return _ground(main.grid.to_world(main.base_cells[team]))


func _map_center() -> Vector3:
	return _ground(Vector3(Data.MAP_W, 0, Data.MAP_H) * Data.CELL * 0.5)


func _target(pos: Vector3, look: Vector3) -> void:
	cam_pos = pos
	cam_look = look


func _apply_cam(delta: float) -> void:
	# حركة ناعمة نحو الهدف (تمنع الاهتزاز عند تغيّر مركز الجيش)
	if snap:
		cam.position = cam_pos
		cam.position.y = maxf(cam.position.y, main.terrain.height(cam_pos.x, cam_pos.z) + 7.0)
		snap = false
		cam.look_at(cam_look, Vector3.UP)
		return
	var k := 1.0 - exp(-3.0 * delta)
	cam.position = cam.position.lerp(cam_pos, k)
	# لا تدخل الكاميرا في التلال والصخور
	var gy: float = main.terrain.height(cam.position.x, cam.position.z) + 7.0
	cam.position.y = maxf(cam.position.y, gy)
	var cur := cam.global_transform.basis
	var want := Transform3D().looking_at(cam_look - cam.position, Vector3.UP).basis
	cam.basis = cur.slerp(want.orthonormalized(), k).orthonormalized()
	shake = move_toward(shake, 0.0, delta * 1.2)
	if shake > 0.0:
		cam.position += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake


func _menu_cam(delta: float) -> void:
	orbit_a += delta * 0.035
	var c := _map_center()
	var r: float = Data.MAP_W * Data.CELL * 0.33
	_target(c + Vector3(cos(orbit_a) * r, 42.0, sin(orbit_a) * r), c + Vector3(0, 0, 0))


func _shot_change() -> void:
	snap = true


var _last_shot := -1


func _timeline(delta: float) -> void:
	var shot := 0
	for s in [4.6, 9.4, 15.6, 21.6, 27.0]:
		if t >= s:
			shot += 1
	if shot != _last_shot:
		if shot != 5:
			_shot_change()
		_last_shot = shot
	var a := _base(0)
	var b := _base(1)
	var dir := (b - a).normalized()
	var side := dir.cross(Vector3.UP)
	match shot:
		0:   # لقطة جوية تأسيسية تنزلق فوق قاعدة اللاعب نحو الميدان
			var k := t / 4.6
			var p := a.lerp(_map_center(), 0.15 + k * 0.25)
			_target(p - dir * 30.0 + side * 12.0 + Vector3(0, 46.0 - k * 10.0, 0), p + dir * 30.0)
		1:   # تتبع منخفض خلف الجيش
			var c := _army_center(0)
			var k := (t - 4.6) / 4.8
			_target(c - dir * (16.0 - k * 4.0) + side * (6.0 - k * 10.0) + Vector3(0, 5.5, 0), c + dir * 14.0 + Vector3(0, 1.0, 0))
		2:   # استعراض القادة فوق مشهد بطيء
			var c := _map_center()
			var ang := (t - 9.4) * 0.12
			_target(c + Vector3(cos(ang) * 50.0, 30.0, sin(ang) * 50.0), c)
		3:   # قلب المعركة: دوران حول الاشتباك وانفجارات
			var c := _fight_point()
			var ang := (t - 15.6) * 0.25 + 0.8
			_target(c + Vector3(cos(ang) * 30.0, 15.0, sin(ang) * 30.0), c + Vector3(0, 1.5, 0))
			if t >= next_boom:
				next_boom = t + randf_range(0.35, 0.8)
				var p := c + Vector3(randf_range(-14, 14), 0, randf_range(-14, 14))
				main.fx.explosion(_ground(p), randf_range(0.8, 1.6))
				shake = maxf(shake, 0.25)
		4:   # الصاروخ الاستراتيجي
			var tgt := _strike_point()
			var k := (t - 21.6) / 5.4
			_target(tgt - dir * (70.0 - k * 10.0) + side * 25.0 + Vector3(0, 30.0, 0), tgt + Vector3(0, 6.0 + k * 10.0, 0))
			if t > 23.4 and t - delta <= 23.4:
				shake = 1.6
				_flash(0.55, 1.4)
		5:   # الشعار
			var tgt := _strike_point()
			var k := (t - 27.0) / 6.0
			_target(tgt - dir * (75.0 + k * 25.0) + side * 30.0 + Vector3(0, 34.0 + k * 8.0, 0), tgt + Vector3(0, 14.0, 0))
	# إطلاق الصاروخ قبل اللقطة بسبع ثوانٍ (مدة طيرانه)
	if not fired and t >= 16.4:
		fired = true
		main.fx.superweapon("nuke", 0, a + Vector3(0, 4, 0), _strike_point())
	# الأشرطة السينمائية والإظلام
	_set_bars(clampf(t / 1.2, 0.0, 1.0) * 70.0 if t < 27.0 else 70.0)
	if t < 1.5:
		fade.color.a = 1.0 - t / 1.5
	elif t >= 26.6 and t < 27.4:
		fade.color.a = (t - 26.6) / 0.8
	elif t >= 27.4:
		fade.color.a = maxf(0.55, 1.0 - (t - 27.8) * 0.8) if t > 27.8 else 1.0
	else:
		fade.color.a = 0.0
	if shot == 2:
		fade.color.a = 0.55
	_captions()
	_montage()
	_title()


## العرض بالفيديو: الأشرطة السينمائية، الإظلام عند نهاية اللقطات، ثم القادة والشعار
func _timeline_video(delta: float) -> void:
	_menu_cam(delta)
	_set_bars(70.0)
	var vend := 29.6
	if video and not video.is_playing() and t < vend:
		vend = t
	if t < 0.8:
		fade.color.a = 1.0 - t / 0.8
	elif t < vend:
		fade.color.a = 0.0
	else:
		fade.color.a = clampf((t - vend) / 0.6, 0.0, 1.0)
	if video and t > vend + 0.7:
		video.visible = false
	_captions()
	_montage()
	_title()


func _strike_point() -> Vector3:
	var a := _base(0)
	var b := _base(1)
	return _ground(b.lerp(a, 0.22))


func _captions() -> void:
	var txt := ""
	var al := 0.0
	for c in cap_list:
		if t >= c[0] and t < c[1]:
			txt = c[2]
			al = clampf(minf(t - c[0], c[1] - t) / 0.5, 0.0, 1.0)
	caption.text = txt
	caption.modulate.a = al


func _montage() -> void:
	montage.visible = t >= mont_a and t < mont_b
	for i in cards.size():
		var start := mont_a + 0.4 + i * 0.6
		var k := clampf((t - start) / 0.4, 0.0, 1.0)
		if t > mont_b - 0.6:
			k = minf(k, (mont_b - t) / 0.6)
		cards[i].modulate.a = k
		if k > 0.0 and k < 1.0 and t - get_process_delta_time() < start + 0.02 and t >= start:
			main.fx.sfx.play("cannon", cam.position, -6.0, 0.7)


func _title() -> void:
	if t < title_t:
		return
	if title.modulate.a == 0.0:
		_flash(0.9, 1.6)
		_boom()
		var tw := create_tween()
		title.scale = Vector2(1.6, 1.6)
		title.modulate.a = 1.0
		tw.tween_property(title, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(subtitle, "modulate:a", 1.0, 0.5)
		tw.tween_property(tagline, "modulate:a", 1.0, 0.6).set_delay(0.4)
		shake = 1.0


func _flash(a: float, dur: float) -> void:
	flash.color.a = a
	var tw := create_tween()
	tw.tween_property(flash, "color:a", 0.0, dur).set_ease(Tween.EASE_OUT)


func _boom() -> void:
	for p in ["res://assets/audio/sfx/nuke.ogg", "res://assets/audio/sfx/explosion_big.ogg"]:
		if ResourceLoader.exists(p):
			boom_player.stream = load(p)
			boom_player.volume_db = 2.0
			boom_player.play()
			return
