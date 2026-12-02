class_name InputCtrl
extends Node
## الكاميرا والتحكم: لمس (سحب، قرص للتكبير، نقر، تحديد بالمربع) وفأرة ولوحة مفاتيح.

const PITCH := deg_to_rad(50.0)
const MIN_DIST := 16.0
const MAX_DIST := 72.0
const TAP_SLOP := 14.0

var main: Node
var cam: Camera3D
var focus := Vector3(40, 0, 150)
var dist := 36.0
var vel := Vector3.ZERO       # عطالة السحب
var shake_amt := 0.0
var dragging := false

var touches := {}
var tap_start := Vector2.ZERO
var tap_moved := false
var tap_index := -1
var pinch_d := 0.0
var pinch_dist0 := 0.0
var ignored := {}

var box_mode := false     # زر «تحديد بالسحب» للهاتف
var box_active := false
var box_a := Vector2.ZERO
var box_b := Vector2.ZERO

var mouse_left := false
var mouse_mid := false
var mouse_start := Vector2.ZERO
var mouse_moved := false

var last_tap_t := -10.0
var last_tap_pos := Vector2.ZERO


func setup(m: Node, c: Camera3D) -> void:
	main = m
	cam = c
	_apply()


func _apply() -> void:
	var size: Vector3 = Vector3(Data.MAP_W, 0, Data.MAP_H) * Data.CELL
	focus.x = clampf(focus.x, 12.0, size.x - 12.0)
	focus.z = clampf(focus.z, 14.0, size.z - 6.0)
	dist = clampf(dist, MIN_DIST, MAX_DIST)
	if main and main.terrain:
		focus.y = lerpf(focus.y, maxf(0.0, main.terrain.height(focus.x, focus.z)), 0.1)
	var sh := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake_amt
	# زاوية أخفض قليلاً عند التقريب لإحساس سينمائي
	var pitch := PITCH - (1.0 - (dist - MIN_DIST) / (MAX_DIST - MIN_DIST)) * deg_to_rad(8.0)
	cam.position = focus + Vector3(0, sin(pitch) * dist, cos(pitch) * dist) + sh
	cam.look_at(focus + sh, Vector3.UP)
	# مسافة الظلال تتبع تقريب الكاميرا: ظلال أدق وأقل كلفة عند التقريب، وتغطي المشهد عند الابتعاد
	if main and main.sun:
		main.sun.directional_shadow_max_distance = clampf(dist * 2.4, 50.0, 140.0)
	# عمق ميدان خفيف: الأفق البعيد يتموّه قليلاً فتتركز العين على المعركة (جودة عالية فما فوق)
	var ca := cam.attributes as CameraAttributesPractical
	if ca:
		ca.dof_blur_far_enabled = Game.quality >= 2
		ca.dof_blur_far_distance = dist * 1.55
		ca.dof_blur_far_transition = dist * 1.2
		ca.dof_blur_amount = 0.06


func shake(amount: float, at: Vector3) -> void:
	if Vector2(at.x - focus.x, at.z - focus.z).length() < dist * 1.5:
		shake_amt = maxf(shake_amt, amount)
		# اهتزاز الهاتف مع الانفجارات القريبة الكبيرة فقط
		if amount >= 0.25 and main:
			main.haptic(int(clampf(amount * 160.0, 40.0, 120.0)))


func center_on(p: Vector3) -> void:
	focus = Vector3(p.x, focus.y, p.z)
	vel = Vector3.ZERO
	_apply()


## نقطة الأرض تحت الشاشة (مع التلال)
func screen_to_ground(sp: Vector2):
	var o := cam.project_ray_origin(sp)
	var n := cam.project_ray_normal(sp)
	if main and main.terrain:
		var hit = main.terrain.raycast(o, n)
		if hit != null:
			return hit
	return _plane_point(sp, 0.0)


func _plane_point(sp: Vector2, y: float):
	var o := cam.project_ray_origin(sp)
	var n := cam.project_ray_normal(sp)
	if absf(n.y) < 0.0001:
		return null
	var t := (y - o.y) / n.y
	if t < 0.0:
		return null
	return o + n * t


func _pan_screen(prev: Vector2, cur: Vector2) -> void:
	var a = _plane_point(prev, focus.y)
	var b = _plane_point(cur, focus.y)
	if a == null or b == null:
		return
	var mv: Vector3 = (a - b) * Game.cam_speed
	mv.y = 0.0
	focus += mv
	var dt := maxf(get_process_delta_time(), 0.008)
	vel = vel.lerp(mv / dt, 0.5)
	_apply()


## ضغطة مطولة بإصبع واحد ثم سحب = مربع تحديد (بلا حاجة لزر «تحديد بالسحب»)
const HOLD_SELECT := 0.42
var hold_t := -1.0


func _process(delta: float) -> void:
	if not main.running or get_tree().paused:
		return
	if touches.size() == 1 and not tap_moved and not box_active and hold_t >= 0.0:
		hold_t += delta
		if hold_t >= HOLD_SELECT:
			hold_t = -1.0
			box_active = true
			box_a = tap_start
			box_b = tap_start
			main.haptic(25)
	elif touches.size() != 1:
		hold_t = -1.0
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
		v.x -= 1
	if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
		v.x += 1
	if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W):
		v.y -= 1
	if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
		v.y += 1
	if v != Vector2.ZERO:
		vel = Vector3.ZERO
		focus += Vector3(v.x, 0, v.y) * dist * 1.1 * delta
	elif not dragging and vel.length() > 0.2:
		focus += vel * delta
		vel *= exp(-5.0 * delta)
	shake_amt = move_toward(shake_amt, 0.0, delta * 1.5)
	_apply()


func _tap(pos: Vector2) -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	var dbl := now - last_tap_t < 0.35 and pos.distance_to(last_tap_pos) < 40.0
	last_tap_t = now
	last_tap_pos = pos
	main.on_tap(pos, dbl)


func _finish_box() -> void:
	box_active = false
	var r := Rect2(box_a, Vector2.ZERO).expand(box_b)
	if r.size.length() > 10.0:
		main.box_select(r)
	elif not box_mode:
		# ضغطة مطولة بلا سحب: تُعامل كنقرة عادية
		_tap(box_a)


func _unhandled_input(ev: InputEvent) -> void:
	if not main.running or get_tree().paused:
		return
	# ---- اللمس
	if ev is InputEventScreenTouch:
		var st := ev as InputEventScreenTouch
		if st.pressed:
			if main.hud.blocks(st.position):
				ignored[st.index] = true
				return
			touches[st.index] = st.position
			dragging = true
			vel = Vector3.ZERO
			if touches.size() == 1:
				tap_start = st.position
				tap_moved = false
				tap_index = st.index
				hold_t = 0.0
				if box_mode:
					box_active = true
					box_a = st.position
					box_b = st.position
			elif touches.size() == 2:
				tap_moved = true
				box_active = false
				var ps: Array = touches.values()
				pinch_dist0 = (ps[0] as Vector2).distance_to(ps[1])
				pinch_d = dist
		else:
			if ignored.has(st.index):
				ignored.erase(st.index)
				return
			if touches.size() == 1 and st.index == tap_index:
				if box_active:
					_finish_box()
				elif not tap_moved:
					_tap(st.position)
			touches.erase(st.index)
			if touches.is_empty():
				box_active = false
				dragging = false
			else:
				vel = Vector3.ZERO
		return
	if ev is InputEventScreenDrag:
		var sd := ev as InputEventScreenDrag
		if ignored.has(sd.index) or not touches.has(sd.index):
			return
		var prev: Vector2 = touches[sd.index]
		if touches.size() == 1:
			if sd.position.distance_to(tap_start) > TAP_SLOP:
				tap_moved = true
			if box_active:
				box_b = sd.position
			elif tap_moved:
				_pan_screen(prev, sd.position)
			touches[sd.index] = sd.position
		elif touches.size() >= 2:
			var ps_before: Array = touches.values()
			var mid_before: Vector2 = ((ps_before[0] as Vector2) + (ps_before[1] as Vector2)) * 0.5
			touches[sd.index] = sd.position
			var ps: Array = touches.values()
			var mid: Vector2 = ((ps[0] as Vector2) + (ps[1] as Vector2)) * 0.5
			var d: float = (ps[0] as Vector2).distance_to(ps[1])
			if pinch_dist0 > 10.0:
				dist = pinch_d * pinch_dist0 / maxf(d, 10.0)
			_pan_screen(mid_before, mid)
		return
	# ---- الفأرة (نتجاهل الفأرة المحاكاة من اللمس)
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					mouse_left = true
					mouse_start = mb.position
					mouse_moved = false
				elif mouse_left:
					mouse_left = false
					if box_active:
						_finish_box()
					elif not mouse_moved:
						_tap(mb.position)
			MOUSE_BUTTON_RIGHT:
				if mb.pressed:
					main.on_command(mb.position)
			MOUSE_BUTTON_MIDDLE:
				mouse_mid = mb.pressed
				dragging = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					dist *= 0.9
					_apply()
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					dist *= 1.1
					_apply()
		return
	if ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if mouse_mid:
			_pan_screen(mm.position - mm.relative, mm.position)
		elif mouse_left:
			if not mouse_moved and mm.position.distance_to(mouse_start) > TAP_SLOP:
				mouse_moved = true
				box_active = true
				box_a = mouse_start
			if box_active:
				box_b = mm.position
		return
	if ev is InputEventKey and ev.pressed and not ev.echo:
		main.on_key(ev.keycode)


func is_dragging_box() -> bool:
	return box_active
