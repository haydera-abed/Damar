class_name InputCtrl
extends Node
## الكاميرا والتحكم: لمس (سحب، قرص للتكبير، نقر، تحديد بالمربع) وفأرة ولوحة مفاتيح.

const PITCH := deg_to_rad(57.0)
const MIN_DIST := 22.0
const MAX_DIST := 95.0
const TAP_SLOP := 14.0

var main: Node
var cam: Camera3D
var focus := Vector3(40, 0, 150)
var dist := 52.0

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
	focus.x = clampf(focus.x, 0.0, size.x)
	focus.z = clampf(focus.z, 0.0, size.z)
	dist = clampf(dist, MIN_DIST, MAX_DIST)
	cam.position = focus + Vector3(0, sin(PITCH) * dist, cos(PITCH) * dist)
	cam.look_at(focus, Vector3.UP)


func center_on(p: Vector3) -> void:
	focus = Vector3(p.x, 0, p.z)
	_apply()


func screen_to_ground(sp: Vector2):
	var o := cam.project_ray_origin(sp)
	var n := cam.project_ray_normal(sp)
	if absf(n.y) < 0.0001:
		return null
	var t := -o.y / n.y
	if t < 0.0:
		return null
	return o + n * t


func _pan_screen(prev: Vector2, cur: Vector2) -> void:
	var a = screen_to_ground(prev)
	var b = screen_to_ground(cur)
	if a == null or b == null:
		return
	focus += a - b
	_apply()


func _process(delta: float) -> void:
	if not main.running or get_tree().paused:
		return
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
		focus += Vector3(v.x, 0, v.y) * dist * 1.1 * delta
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
			if touches.size() == 1:
				tap_start = st.position
				tap_moved = false
				tap_index = st.index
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
