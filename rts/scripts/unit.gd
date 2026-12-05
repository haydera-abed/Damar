class_name Unit
extends Entity
## وحدة متحركة: مشاة، مركبات، مروحيات، جرافات، شاحنات إمداد. آلة حالات بسيطة.

enum { IDLE, MOVE, ATTACK, GATHER_GO, GATHER, RETURN, BUILD, ENTER }

var state := IDLE
var speed := 4.0
var weapon: Dictionary = {}
## حد السرعة عند التحرك في تشكيل (تسير المجموعة بسرعة أبطأ وحداتها)
var speed_cap := 0.0
var path := PackedVector3Array()
var path_i := 0
var goal := Vector3.ZERO
var attack_move := false
var target = null
var forced_target := false
var cooldown := 0.0
var scan_t := 0.0
var repath_t := 0.0
var model: Dictionary
var body: Node3D
var turret: Node3D
var heading := 0.0
var moving := false
var anim_t := 0.0
var is_vehicle := false
var air := false
var alt := 0.0
var stuck_t := 0.0
var progress_ref := Vector3.ZERO
var progress_t := 0.0
var recoil := 0.0
var pitch := 0.0
var drive_t := 0.0
var last_pos := Vector3.ZERO
var last_spd := 0.0
var mark_pos := Vector3.ZERO
const TRACKED := ["tank", "heavy_tank", "old_tank", "flak_tank", "artillery", "laser_tank", "tank_destroyer", "dozer", "mlrs", "lightning_aa", "mountain_tank"]


## آثار الجنازير أو العجلات على الأرض خلف المركبة
func _track_marks() -> void:
	if position.distance_to(mark_pos) < 1.6:
		return
	mark_pos = position
	var tracked: bool = kind in TRACKED
	main.fx.track_mark(position, heading, radius * (1.3 if tracked else 1.0), tracked)
var dust: CPUParticles3D
var engine: AudioStreamPlayer3D
var engine_t := 0.0
var stun_t := 0.0
## اللعب الجماعي (العميل): الموقع والاتجاه المستلمان من المضيف
var net_pos := Vector3.ZERO
var net_heading := 0.0
var net_hidden := false
var net_seen := false
var net_remote := false
# شاحنة الإمداد
var cargo := 0.0
var ore_cell := Vector2i(-1, -1)
var gather_t := 0.0
var dock = null
# الجرافة
var site = null
# الدخول إلى مبنى مدني أو السيطرة على بئر نفط
var enter_target = null
var garrison = null


func setup(m: Node, t: int, k: String) -> void:
	main = m
	team = t
	kind = k
	data = Data.UNITS[k]
	max_hp = data.hp
	hp = max_hp
	armor = data.armor
	sight = data.sight
	radius = data.radius
	speed = data.speed * m.teams[t].ftrait("speed_mult") * (m.teams[t].ftrait("veh_speed") if data.armor == Data.ARMOR_HEAVY else 1.0)
	air = data.get("air", false)
	jet = data.get("jet", false)
	ammo = data.get("ammo", 0)
	is_vehicle = armor == Data.ARMOR_HEAVY or air
	if data.weapon != "":
		weapon = Data.WEAPONS[data.weapon]
	var hm: float = m.teams[t].hp_mult_for(self)
	max_hp *= hm
	hp = max_hp
	Models.cur_faction = m.teams[t].faction
	model = Models.unit_model(k, Data.TEAM_COLORS[t])
	# تمويه الجيش للمركبات، وتوحيد التشبّع لكل النماذج (والجنود بلا تمويه)
	var camo: Color = Data.FACTIONS[m.teams[t].faction].camo if not Models.base_kind(k) in Models.SOLDIERS else Color(1, 1, 1, 0)
	if is_vehicle:
		# لون الفريق: البرج كله، وشريطان على هيكل المركبة
		var tc: Color = Data.TEAM_COLORS[t]
		if model.get("turret"):
			Models.apply_camo(model.turret, camo, ModelStyle.sat(k), tc, 2)
		Models.apply_camo(model.root, camo, ModelStyle.sat(k), tc, 1)
		Models.set_team_band(model.root, k)
	else:
		Models.apply_camo(model.root, camo, ModelStyle.sat(k))
	body = model.root
	if not air:
		var cs := Models.contact_shadow(radius * 2.6 + (0.6 if is_vehicle else 0.3), radius * (3.2 if is_vehicle else 2.6) + 0.6)
		cs.position.y = 0.3
		cs.visible = Game.quality > 0
		body.add_child(cs)
	add_child(body)
	turret = model.turret
	bar_height = model.height + 0.6
	ring = Models.ring(radius + 0.3)
	ring.visible = false
	add_child(ring)
	heading = randf() * TAU
	body.rotation.y = heading
	if is_vehicle and not air:
		dust = main.fx.make_dust()
		add_child(dust)
	if is_vehicle and k != "harvester":
		var s := Sfx.loop_stream("heli_loop" if air else "tank_loop")
		if jet:
			s = Sfx.loop_stream("jet")
		if s:
			engine = AudioStreamPlayer3D.new()
			engine.bus = "Effects"
			engine.stream = s
			engine.unit_size = 14.0
			engine.max_distance = 90.0
			engine.volume_db = -10.0 if not air else -6.0
			engine.pitch_scale = randf_range(0.9, 1.1) * (1.15 if armor == Data.ARMOR_HEAVY and speed > 8.0 else 1.0)
			add_child(engine)


func is_harvester() -> bool:
	return kind == "harvester"


func is_dozer() -> bool:
	return kind == "dozer"


func is_infantry() -> bool:
	return armor == Data.ARMOR_LIGHT and not air


func can_attack() -> bool:
	return not weapon.is_empty()


func can_hit(e) -> bool:
	return can_attack() and e.hittable_by(weapon)


func aim_point() -> Vector3:
	return position + Vector3(0, 1.4 if air else (1.0 if is_vehicle else 0.9), 0)


# ------------------------------------------------------------------ الأوامر

func cmd_move(p: Vector3, amove := false) -> void:
	if main.net_client:
		main.net_cmd_unit(self, "cmd_move", [p, amove])
		return
	goal = p
	speed_cap = 0.0
	attack_move = amove
	target = null
	forced_target = false
	site = null
	_set_path(p)
	state = MOVE


func cmd_attack(e: Entity) -> void:
	if main.net_client:
		main.net_cmd_unit(self, "cmd_attack", [e])
		return
	if not can_hit(e):
		return
	target = e
	forced_target = true
	attack_move = false
	repath_t = 0.0
	path = PackedVector3Array()
	state = ATTACK


func cmd_gather(c: Vector2i) -> void:
	if main.net_client:
		main.net_cmd_unit(self, "cmd_gather", [c])
		return
	if not is_harvester():
		return
	ore_cell = c
	state = GATHER_GO
	_set_path(main.grid.to_world(c))


func cmd_build(b) -> void:
	if main.net_client:
		main.net_cmd_unit(self, "cmd_build", [b])
		return
	if not is_dozer():
		return
	site = b
	state = BUILD
	_set_path(b.approach_point(position))


## دخول مبنى مدني أو السيطرة على بئر نفط
func cmd_enter(s) -> void:
	if main.net_client:
		main.net_cmd_unit(self, "cmd_enter", [s])
		return
	if s == self:
		return
	var tunnel: bool = s is Building and s.kind == "tunnel"
	if not is_infantry() and not (tunnel and not air and not is_dozer() and not is_harvester()):
		return
	enter_target = s
	target = null
	state = ENTER
	_set_path(s.approach_point(position))


func cmd_stop() -> void:
	if main.net_client:
		main.net_cmd_unit(self, "cmd_stop", [])
		return
	state = IDLE
	path = PackedVector3Array()
	target = null
	site = null


func auto_gather() -> void:
	var c: Vector2i = main.find_ore(position, 45)
	if c.x >= 0:
		cmd_gather(c)


func _set_path(p: Vector3) -> void:
	if air:
		path = PackedVector3Array([Vector3(p.x, 0, p.z)])
	else:
		path = main.grid.find_path(position, p)
	path_i = 0
	stuck_t = 0.0
	progress_ref = position
	progress_t = 0.0


# ------------------------------------------------------------------ التحديث

# ------------------------------------------------------------------ الطائرات النفاثة

var jet := false
var ammo := 0
var landed := true
var pad_index := -1
var home = null
var pad := Vector3.ZERO
var reload_t := 0.0
var bank := 0.0
var pad_heading := 0.0


## مكان الطائرة في أحد مواقف مطار فريقها (ثلاثة مواقف مرقمة I و II و III)
func assign_pad() -> void:
	home = null
	var best := INF
	for b in main.buildings:
		if b.team == team and b.kind == "airfield" and b.complete and b.alive:
			var taken := {}
			for u in main.units:
				if u != self and u.jet and u.alive and u.home == b:
					taken[u.pad_index] = true
			var used := -1
			for pi in AF_BAY_U.size():
				if not taken.has(pi):
					used = pi
					break
			if used < 0:
				continue
			var d: float = b.position.distance_to(position)
			if d < best:
				best = d
				home = b
				pad_index = used
	if home != null:
		pad = _af(AF_BAY_U[pad_index], AF_BAY_V)
		var fwd := _af(AF_BAY_U[pad_index], AF_RWY_V) - pad
		pad_heading = atan2(fwd.x, fwd.z)


# ------------------------------------------------------------------ المدرج: الدرج والإقلاع والهبوط

## نقاط المطار بإحداثيات نسبية من مسقط النموذج: u بعرض المطار، v بعمقه (من الخلف للأمام)
const AF_BAY_U := [0.422, 0.565, 0.709]     # مراكز المواقف I و II و III
const AF_BAY_V := 0.458
const AF_TAXI_V := 0.608                    # ممر الدرج بين المواقف والمدرج
const AF_RWY_V := 0.784                     # خط وسط المدرج
const AF_RWY_U0 := 0.07                     # بداية المدرج (الإقلاع والهبوط باتجاه u المتزايد)
const AF_RWY_U1 := 0.93
const AF_TOUCH_U := 0.14                    # نقطة ملامسة العجلات
const AF_EXIT_U := 0.74                     # مخرج المدرج بعد الهبوط
const AF_GROUND_SCALE := 0.62               # الطائرة على الأرض أصغر قليلاً حتى تسع المواقف
const TAXI_SPEED := 4.0
const GROUND_ALT := 0.42

var gphase := ""            # "" في الجو، park، taxi_out، roll، approach، final، land_roll، taxi_in
var groute: Array = []
var gspeed := 0.0
var galt := 0.0


func _af(u: float, v: float) -> Vector3:
	if not Entity.valid(home):
		return position
	var sz: Vector3 = home.model.get("af_size", Vector3.ZERO)
	if sz == Vector3.ZERO:
		sz = Vector3(home.size.x * Data.CELL, 0, home.size.y * Data.CELL) * 0.95
	var w: Vector3 = (home.model.root as Node3D).global_transform * Vector3((u - 0.5) * sz.x, 0, (v - 0.5) * sz.z)
	w.y = main.ground_y(w.x, w.z)
	return w


func _rwy_dir() -> Vector3:
	var d := _af(AF_RWY_U1, AF_RWY_V) - _af(AF_RWY_U0, AF_RWY_V)
	d.y = 0.0
	return d.normalized()


## المدرج لطائرة واحدة في كل مرة (إقلاع أو هبوط)؛ القفل ينتهي وحده إن تعطلت الطائرة
func _rwy_free() -> bool:
	if not Entity.valid(home):
		return true
	var by = home.get_meta("rwy_by") if home.has_meta("rwy_by") else null
	var t: float = home.get_meta("rwy_t", -100.0)
	return by == null or by == self or not is_instance_valid(by) or not by.alive or main.time - t > 14.0


func _rwy_take() -> void:
	home.set_meta("rwy_by", self)
	home.set_meta("rwy_t", main.time)


func _rwy_release() -> void:
	if Entity.valid(home) and home.has_meta("rwy_by") and home.get_meta("rwy_by") == self:
		home.set_meta("rwy_by", null)


## يتبع نقاط المسار على الأرض بسرعة الدرج؛ يعيد true عند الوصول لآخر نقطة
func _follow_route(delta: float, spd: float) -> bool:
	while not groute.is_empty():
		var t: Vector3 = groute[0]
		var to := Vector2(t.x - position.x, t.z - position.z)
		if to.length() < 0.35:
			groute.pop_front()
			continue
		# ينتظر خلف طائرة أخرى على الممر بدل أن يصطدم بها
		var fw := Vector2(sin(heading), cos(heading))
		for u in main.units:
			if u != self and u.jet and u.alive and u.home == home and u.gphase in ["taxi_out", "taxi_in", "roll", "land_roll"]:
				var rel := Vector2(u.position.x - position.x, u.position.z - position.z)
				if rel.length() < 3.2 and rel.normalized().dot(fw) > 0.6:
					moving = false
					return false
		var want := atan2(to.x, to.y)
		heading = rotate_toward(heading, want, 3.2 * delta)
		# يبطئ عند الانعطاف الحاد ويتقدم باتجاه مقدمته
		var face := absf(wrapf(want - heading, -PI, PI))
		var step := minf(to.length(), spd * delta * clampf(1.2 - face, 0.15, 1.0))
		position += Vector3(sin(heading), 0, cos(heading)) * step
		moving = true
		return false
	return true


func _start_taxi_out() -> void:
	landed = false
	gphase = "taxi_out"
	var bu: float = AF_BAY_U[maxi(pad_index, 0)]
	groute = [_af(bu, AF_TAXI_V), _af(AF_RWY_U0 + 0.03, AF_TAXI_V), _af(AF_RWY_U0, AF_RWY_V - 0.06)]


func _start_taxi_in() -> void:
	gphase = "taxi_in"
	var bu: float = AF_BAY_U[maxi(pad_index, 0)]
	groute = [_af(AF_EXIT_U, AF_TAXI_V), _af(bu, AF_TAXI_V), _af(bu, AF_BAY_V)]


## مراحل الطائرة على الأرض وقرب المدرج؛ يعيد true إن تولّت الحركة في هذا الإطار
func _ground_tick(delta: float) -> bool:
	if gphase == "" or gphase == "park":
		return false
	if not Entity.valid(home):
		# دُمّر المطار: تقلع فوراً
		gphase = ""
		galt = 0.0
		return false
	var liftoff: float = speed * 0.6
	match gphase:
		"taxi_out":
			var done := _follow_route(delta, TAXI_SPEED)
			galt = GROUND_ALT
			if groute.size() <= 1 and not _rwy_free():
				# ينتظر عند مدخل المدرج حتى يفرغ
				groute = [groute[0]] if not groute.is_empty() else []
				moving = false
				return true
			if done:
				if not _rwy_free():
					moving = false
					return true
				_rwy_take()
				position = _af(AF_RWY_U0, AF_RWY_V)
				heading = atan2(_rwy_dir().x, _rwy_dir().z)
				gspeed = TAXI_SPEED
				gphase = "roll"
		"roll":
			# تسارع على المدرج ثم ترتفع بعد منتصفه
			_rwy_take()
			var dir := _rwy_dir()
			heading = rotate_toward(heading, atan2(dir.x, dir.z), 2.0 * delta)
			gspeed = minf(speed, gspeed + (liftoff * liftoff / 22.0) * delta)
			position += Vector3(sin(heading), 0, cos(heading)) * gspeed * delta
			var a := _af(AF_RWY_U0, AF_RWY_V)
			var run := (_af(AF_RWY_U1, AF_RWY_V) - a).length()
			var prog := Vector2(position.x - a.x, position.z - a.z).dot(Vector2(dir.x, dir.z)) / maxf(run, 0.1)
			galt = GROUND_ALT + pow(clampf((prog - 0.5) / 0.5, 0.0, 1.0), 1.6) * 6.0
			moving = true
			if prog >= 1.0 or gspeed >= speed:
				gphase = ""
				_rwy_release()
		"approach":
			# أمر جديد أثناء العودة (وفيها ذخيرة): تلغي الهبوط وتنفذه
			var busy: bool = ammo > 0 and ((state == ATTACK and Entity.valid(target)) or state == MOVE or guarding)
			if busy:
				gphase = ""
				_rwy_release()
				return false
			# يصطف مع المدرج من بعيد: نقطة بعيدة ثم نقطة قريبة على امتداده
			var dir2 := _rwy_dir()
			var t := _af(AF_TOUCH_U, AF_RWY_V)
			var far := t - dir2 * 46.0
			var near := t - dir2 * 24.0
			var goal_p: Vector3 = far if groute.is_empty() else near
			var to := Vector2(goal_p.x - position.x, goal_p.z - position.z)
			if to.length() < 7.0:
				if groute.is_empty():
					groute = [near]
				else:
					var al := absf(wrapf(atan2(dir2.x, dir2.z) - heading, -PI, PI))
					if al < 0.7 and _rwy_free():
						_rwy_take()
						groute.clear()
						gphase = "final"
					else:
						groute.clear()    # إعادة المحاولة من النقطة البعيدة
			_fly_toward(goal_p, delta, speed * 0.5, 2.6)
			galt = Data.AIR_HEIGHT + 5.0
		"final":
			# هبوط تدريجي على امتداد المدرج حتى نقطة الملامسة
			_rwy_take()
			var t2 := _af(AF_TOUCH_U, AF_RWY_V)
			var d2 := Vector2(t2.x - position.x, t2.z - position.z).length()
			_fly_toward(t2 + _rwy_dir() * 3.0, delta, speed * 0.45, 2.6)
			galt = GROUND_ALT + clampf(d2 / 24.0, 0.0, 1.0) * (Data.AIR_HEIGHT + 5.0 - GROUND_ALT)
			if d2 < 1.6:
				gphase = "land_roll"
				gspeed = speed * 0.45
				bank = 0.0
		"land_roll":
			# تمشي على المدرج وتبطئ حتى المخرج
			_rwy_take()
			var dir3 := _rwy_dir()
			heading = rotate_toward(heading, atan2(dir3.x, dir3.z), 2.0 * delta)
			gspeed = maxf(TAXI_SPEED, gspeed - 7.0 * delta)
			position += Vector3(sin(heading), 0, cos(heading)) * gspeed * delta
			galt = GROUND_ALT
			moving = true
			var ex := _af(AF_EXIT_U, AF_RWY_V)
			if Vector2(ex.x - position.x, ex.z - position.z).dot(Vector2(dir3.x, dir3.z)) <= 0.0:
				_rwy_release()
				_start_taxi_in()
		"taxi_in":
			galt = GROUND_ALT
			if _follow_route(delta, TAXI_SPEED):
				# تستدير في موقفها ومقدمتها نحو المدرج
				heading = rotate_toward(heading, pad_heading, 2.0 * delta)
				moving = absf(wrapf(pad_heading - heading, -PI, PI)) > 0.05
				if not moving:
					heading = pad_heading
					position = Vector3(pad.x, position.y, pad.z)
					gphase = "park"
					landed = true
					state = IDLE
					target = null
	return true


func _fly_toward(dest: Vector3, delta: float, spd: float, turn: float) -> void:
	var want := atan2(dest.x - position.x, dest.z - position.z)
	var diff := wrapf(want - heading, -PI, PI)
	heading += clampf(diff, -turn * delta, turn * delta)
	bank = lerpf(bank, clampf(diff, -0.6, 0.6), minf(1.0, delta * 3.0))
	position = main.clamp_to_map(position + Vector3(sin(heading), 0, cos(heading)) * spd * delta)
	moving = true


func _jet_tick(delta: float) -> void:
	if cooldown > 0.0:
		cooldown -= delta
	if home == null or not Entity.valid(home):
		assign_pad()
	var max_ammo: int = data.get("ammo", 2)
	if landed:
		moving = false
		# إعادة التذخير على المدرج
		if ammo < max_ammo:
			reload_t += delta * main.build_speed(team)
			if reload_t >= 2.5:
				reload_t = 0.0
				ammo += 1
		var go: bool = (state == ATTACK and Entity.valid(target) and ammo > 0) or state == MOVE
		# الحراسة: تعود لنقطتها بعد إعادة التذخير كاملة
		if guarding and ammo >= max_ammo:
			go = true
		if not go:
			state = IDLE
			if not Entity.valid(home):
				landed = false
				gphase = ""
			return
		# الإقلاع: تخرج من موقفها وتمشي على ممر الدرج إلى بداية المدرج
		_start_taxi_out()
	if _ground_tick(delta):
		return
	var dest := position
	var returning: bool = ammo <= 0 or state == IDLE or state == GATHER_GO
	if state == ATTACK and not Entity.valid(target):
		state = IDLE
		returning = true
	if guarding and ammo > 0:
		returning = false
		if state == ATTACK and Entity.valid(target) and not forced_target \
				and Vector2(target.position.x - guard_pos.x, target.position.z - guard_pos.z).length() > GUARD_ORBIT + 22.0:
			# ابتعد الهدف كثيراً عن نقطة الحراسة: تتركه وتعود للدوران
			target = null
			state = IDLE
		if state != ATTACK:
			_guard_orbit(delta)
			return
	if not returning and state == ATTACK:
		dest = target.position
		var to := Vector2(target.position.x - position.x, target.position.z - position.z)
		var face := absf(wrapf(atan2(to.x, to.y) - heading, -PI, PI))
		if to.length() < weapon.range and cooldown <= 0.0 and face < 0.6:
			_jet_fire()
			if ammo <= 0:
				state = IDLE
	elif not returning and state == MOVE:
		dest = goal
		if Vector2(goal.x - position.x, goal.z - position.z).length() < 6.0:
			state = IDLE
	if returning:
		if Entity.valid(home):
			# العودة: الاصطفاف مع المدرج ثم الهبوط عليه
			gphase = "approach"
			groute.clear()
			_ground_tick(delta)
			return
		else:
			# بلا مطار: تحوم في مكانها
			dest = position + Vector3(sin(heading + 0.8), 0, cos(heading + 0.8)) * 10.0
	var want := atan2(dest.x - position.x, dest.z - position.z)
	var diff := wrapf(want - heading, -PI, PI)
	var turn := 2.0 if data.get("ammo", 2) > 2 else 1.4
	heading += clampf(diff, -turn * delta, turn * delta)
	bank = lerpf(bank, clampf(diff, -0.6, 0.6), minf(1.0, delta * 3.0))
	var spd: float = speed
	position = main.clamp_to_map(position + Vector3(sin(heading), 0, cos(heading)) * spd * delta)
	moving = true


## الحراسة بالطائرات: تدور فوق النقطة وتنقض على أي عدو يقترب منها
const GUARD_ORBIT := 18.0
var guard_scan_t := 0.0


func _guard_orbit(delta: float) -> void:
	state = IDLE
	guard_scan_t -= delta
	if guard_scan_t <= 0.0:
		guard_scan_t = 0.4
		var e = main.find_enemy(guard_pos, team, GUARD_ORBIT + 10.0, weapon)
		if e:
			target = e
			forced_target = false
			state = ATTACK
			return
	var rel := Vector2(position.x - guard_pos.x, position.z - guard_pos.z)
	var dest: Vector3
	if rel.length() > GUARD_ORBIT + 12.0:
		dest = guard_pos
	else:
		# نقطة متقدمة على الدائرة (عكس عقارب الساعة) فيبقى يدور حولها
		var a := atan2(rel.x, rel.y) + 0.55
		dest = guard_pos + Vector3(sin(a), 0, cos(a)) * GUARD_ORBIT
	_fly_toward(dest, delta, speed * 0.8, 2.0 if data.get("ammo", 2) > 2 else 1.5)


func _jet_fire() -> void:
	cooldown = weapon.cooldown
	ammo -= 1
	var muzzle := position + Vector3(sin(heading), -0.3, cos(heading)) * 1.5
	var dmg: float = weapon.damage * weapon.mult[target.armor] * damage_mult()
	if weapon.has("splash"):
		main.fx.heavy_shot(muzzle, target.aim_point(), weapon, target, dmg, self)
	else:
		main.fx.shot(muzzle, target.aim_point(), weapon.fx, target, dmg, self)


## الارتفاع: على المدرج قرب الأرض، وفي الجو أعلى من المروحيات؛ ميلان عند الانعطاف
func _place_jet(delta: float) -> void:
	var g: float = main.ground_y(position.x, position.z)
	var top := Data.AIR_HEIGHT + 5.0
	var ground := landed or gphase in ["park", "taxi_out", "taxi_in", "land_roll"]
	var want_alt: float = GROUND_ALT if ground else (galt if gphase in ["roll", "final"] else top)
	var climbing := alt < want_alt - 0.3
	alt = move_toward(alt, want_alt, delta * (12.0 if gphase in ["roll", "final"] else (4.0 if ground else 7.0)))
	position.y = g + alt
	var pitch := 0.0
	if not ground and climbing:
		pitch = -0.25
	elif gphase == "final":
		pitch = 0.08
	body.rotation = Vector3(pitch, heading, -bank if not ground else 0.0)
	_jet_scale()


## الطائرة أصغر قليلاً على الأرض (حتى تسع مواقف المطار) وتعود لحجمها كلما ارتفعت
func _jet_scale() -> void:
	var k := clampf((alt - GROUND_ALT) / 6.0, 0.0, 1.0)
	body.scale = Vector3.ONE * lerpf(AF_GROUND_SCALE, 1.0, k)


# ------------------------------------------------------------------ الحراسة ونقاط المسار

var guarding := false
var guard_pos := Vector3.ZERO
var waypoints: Array = []


func cmd_guard(p: Vector3) -> void:
	if main.net_client:
		main.net_cmd_unit(self, "cmd_guard", [p])
		return
	waypoints.clear()
	guarding = true
	guard_pos = Vector3(p.x, 0, p.z)
	target = null
	forced_target = false
	attack_move = false
	_set_path(guard_pos)
	state = MOVE


## يضيف نقطة لمسار الوحدة (أول نقطة تبدأ الحركة فوراً)
func add_waypoint(p: Vector3) -> void:
	if main.net_client:
		main.net_cmd_unit(self, "add_waypoint", [p])
		return
	guarding = false
	if state == MOVE or (state == ATTACK and not waypoints.is_empty()):
		waypoints.append(p)
	else:
		waypoints.clear()
		cmd_move(p)


# ------------------------------------------------------------------ ناقلة الجند

var passengers: Array = []


func capacity() -> int:
	return data.get("transport", 0)


func has_room() -> bool:
	return passengers.size() < capacity()


func load_unit(u: Unit) -> void:
	if not has_room():
		return
	passengers.append(u)
	main.units.erase(u)
	if u in main.selection:
		main.selection.erase(u)
		u.set_selected(false)
		main.hud.selection_changed()
	u.visible = false
	u.state = IDLE
	u.path = PackedVector3Array()
	u.garrison = self
	if team == 0:
		main.hud.msg("ركب الناقلة: %d/%d" % [passengers.size(), capacity()], Color(0.6, 1.0, 0.7))


func unload(damage_frac := 0.0) -> void:
	if main.net_client:
		main.net_cmd_unit(self, "unload", [damage_frac])
		return
	var g: MapGrid = main.grid
	var cells := g.free_slots(g.to_cell(position - Vector3(sin(heading), 0, cos(heading)) * (radius + 1.5)), passengers.size())
	for i in passengers.size():
		var uv = passengers[i]
		if not is_instance_valid(uv) or not uv.alive:
			continue
		var u: Unit = uv
		u.garrison = null
		u.visible = true
		var c: Vector2i = cells[mini(i, cells.size() - 1)] if not cells.is_empty() else g.to_cell(position)
		u.position = g.to_world(c)
		u.position.y = main.ground_y(u.position.x, u.position.z)
		if not u in main.units:
			main.units.append(u)
		if damage_frac > 0.0:
			u.take_damage(u.max_hp * damage_frac, null)
	passengers.clear()


## الركاب يطلقون النار من فتحات الناقلة
func _passengers_fire(delta: float) -> void:
	for u in passengers:
		if not is_instance_valid(u) or u.weapon.is_empty():
			continue
		u.cooldown -= delta
		if u.cooldown > 0.0:
			continue
		var t = main.find_enemy(position, team, u.weapon.range + 1.0, u.weapon)
		if t == null:
			u.cooldown = 0.4
			continue
		u.cooldown = u.weapon.cooldown
		var from := position + Vector3(randf_range(-0.6, 0.6), 1.8, randf_range(-0.6, 0.6))
		var dmg: float = u.weapon.damage * u.weapon.mult[t.armor] * u.damage_mult()
		if u.weapon.has("splash"):
			main.fx.heavy_shot(from, t.aim_point(), u.weapon, t, dmg, u)
		else:
			main.fx.shot(from, t.aim_point(), u.weapon.fx, t, dmg, u)


## شلل مؤقت بالنبضة الكهرومغناطيسية (المركبات فقط)
func stun(t: float) -> void:
	stun_t = maxf(stun_t, t)


var heal_t := 0.0


func tick(delta: float) -> void:
	if data.has("heal_inf"):
		heal_t -= delta
		if heal_t <= 0.0:
			heal_t = 1.0
			# عربة الإسعاف: تعالج المشاة الحلفاء القريبين
			for u in main.units:
				if u.alive and u.is_infantry() and main.allied(u.team, team) and u.hp < u.max_hp \
						and u.position.distance_to(position) < 9.0:
					u.hp = minf(u.max_hp, u.hp + data.heal_inf)
					if randf() < 0.3:
						main.fx.heal_fx(u.position, true)
	if jet:
		_jet_tick(delta)
		_place_jet(delta)
		_animate(delta)
		return
	if stun_t > 0.0:
		stun_t -= delta
		moving = false
		if randf() < delta * 3.0 and visible:
			main.fx.zap_spark(position + Vector3(randf_range(-1, 1), 1.2, randf_range(-1, 1)))
		_place_on_ground(delta)
		return
	if cooldown > 0.0:
		cooldown -= delta
	if not passengers.is_empty():
		_passengers_fire(delta)
	if rank >= 3 and hp < max_hp:
		hp = minf(max_hp, hp + max_hp * 0.01 * delta)
	moving = false
	match state:
		IDLE:
			if guarding:
				# الحراسة: يهاجم ما يقترب من النقطة، ويعود إليها
				if can_attack() and _scan(delta, weapon.range + 8.0):
					pass
				elif Vector2(position.x - guard_pos.x, position.z - guard_pos.z).length() > 3.0:
					_set_path(guard_pos)
					state = MOVE
			elif can_attack():
				_scan(delta, maxf(weapon.range, sight * 0.85))
		MOVE:
			if attack_move and can_attack() and _scan(delta, weapon.range + 2.0):
				pass
			elif _follow(delta):
				state = IDLE
				# نقاط المسار: ينتقل للنقطة التالية
				if not waypoints.is_empty():
					var nxt: Vector3 = waypoints.pop_front()
					goal = nxt
					_set_path(nxt)
					state = MOVE
		ATTACK:
			_attack(delta)
		GATHER_GO:
			_gather_go(delta)
		GATHER:
			_gather(delta)
		RETURN:
			_return(delta)
		BUILD:
			_build(delta)
		ENTER:
			_enter(delta)
	_place_on_ground(delta)
	_animate(delta)


func _place_on_ground(delta: float) -> void:
	var g: float = main.ground_y(position.x, position.z)
	if air:
		alt = lerpf(alt, Data.AIR_HEIGHT + sin(main.time * 1.3 + get_instance_id()) * 0.3, minf(1.0, delta * 2.0))
		position.y = g + alt
		var tilt := -0.18 if moving else 0.0
		body.rotation = Vector3(lerpf(body.rotation.x, -tilt, delta * 3.0), heading, 0)
		return
	position.y = g
	if is_vehicle:
		var nrm: Vector3 = main.terrain.normal(position.x, position.z)
		var q := Quaternion(Vector3.UP, nrm)
		# التعليق: اهتزاز خفيف أثناء السير، ميلان للخلف عند الانطلاق وللأمام عند التوقف، وارتداد عند الإطلاق
		var spd := Vector2(position.x - last_pos.x, position.z - last_pos.z).length() / maxf(delta, 0.001)
		var accel := (spd - last_spd) / maxf(delta, 0.001)
		last_spd = lerpf(last_spd, spd, minf(1.0, delta * 6.0))
		pitch = lerpf(pitch, clampf(-accel * 0.004, -0.05, 0.05), minf(1.0, delta * 4.0))
		var bump := 0.0
		if moving:
			drive_t += delta * spd * 1.6
			bump = sin(drive_t) * 0.012 + sin(drive_t * 2.3) * 0.006
		var kick := recoil * 0.22
		body.basis = Basis(q) * Basis(Vector3.UP, heading) * Basis(Vector3.RIGHT, pitch + bump - kick)
		body.position.z = -recoil
		body.position.y = absf(bump) * 0.6
		last_pos = position
		if moving and spd > 0.5 and Game.quality > 0 and visible:
			_track_marks()
	else:
		body.rotation.y = heading


func _scan(delta: float, r: float) -> bool:
	scan_t -= delta
	if scan_t > 0.0:
		return false
	scan_t = 0.3 + randf() * 0.2
	var e = main.find_enemy(position, team, r, weapon)
	if e:
		target = e
		forced_target = false
		state = ATTACK
		repath_t = 0.0
		return true
	return false


func _drop_target() -> void:
	target = null
	if attack_move:
		state = MOVE
		_set_path(goal)
	else:
		state = IDLE
		path = PackedVector3Array()


func _attack(delta: float) -> void:
	if not Entity.valid(target) or (team == 0 and not forced_target and not main.visible_to_player(target)):
		_drop_target()
		return
	if guarding and not forced_target and Vector2(position.x - guard_pos.x, position.z - guard_pos.z).length() > 18.0:
		# ابتعد كثيراً عن نقطة الحراسة: يترك الهدف ويعود
		_drop_target()
		return
	var d: float = target.edge_distance(position)
	var rng: float = weapon.range
	if data.get("c4", false) and target.is_building():
		rng = 3.2       # يقترب ليزرع العبوة الناسفة
	var min_r: float = weapon.get("min_range", 0.0)
	if d < min_r:
		# قريب جداً للمدفعية: نتراجع قليلاً
		var away: Vector3 = (position - target.position)
		away.y = 0.0
		if path_i >= path.size():
			_set_path(position + away.normalized() * (min_r + 3.0))
		_follow(delta)
		return
	if d > rng:
		if not forced_target and d > sight + 8.0:
			_drop_target()
			return
		repath_t -= delta
		if repath_t <= 0.0 or path_i >= path.size():
			repath_t = 0.9
			_set_path(target.approach_point(position))
		_follow(delta)
		_aim(delta, target.position, false)
	else:
		path = PackedVector3Array()
		path_i = 0
		var aimed := _aim(delta, target.position, true)
		if cooldown <= 0.0 and aimed:
			_fire()


func _aim(delta: float, p: Vector3, rotate_body: bool) -> bool:
	var to := p - position
	var want := atan2(to.x, to.z)
	if turret:
		var local := wrapf(want - heading, -PI, PI)
		turret.rotation.y = lerp_angle(turret.rotation.y, local, minf(1.0, delta * 7.0))
		return absf(wrapf(turret.rotation.y - local, -PI, PI)) < 0.2
	if rotate_body:
		heading = lerp_angle(heading, want, minf(1.0, delta * (4.0 if is_vehicle else 9.0)))
	return absf(wrapf(heading - want, -PI, PI)) < 0.3


func _fire() -> void:
	cooldown = weapon.cooldown * randf_range(0.92, 1.08)
	if data.get("kamikaze", false):
		# الشاحنة المفخخة: تنفجر عند الهدف
		main.fx.explosion(position + Vector3(0, 0.8, 0), 3.0)
		main.splash_damage(position, 7.0, 950.0, team, self, 0.5)
		take_damage(max_hp * 10.0, null)
		return
	reveal_until = main.time + 2.0    # إطلاق النار يكشف الوحدة الخفية
	if data.get("c4", false) and target.is_building():
		if not target.has_meta("c4"):
			target.set_meta("c4", true)
			main.fx.marker(target.position + Vector3(0, 1.0, 0), Color(1.0, 0.3, 0.2))
			if team == 0:
				main.hud.msg("زُرعت عبوة ناسفة! تنفجر خلال 4 ثوانٍ", Color(1.0, 0.6, 0.3))
			get_tree().create_timer(4.0).timeout.connect(_c4_blast.bind(target))
		cooldown = 1.0
		return
	fire_kick = 1.0
	var src: Node3D = turret if turret else body
	var muzzle: Vector3 = src.global_transform * (model.muzzle as Vector3)
	if model.get("tip"):
		muzzle = (model.tip as Node3D).global_position
	var dmg: float = weapon.damage * weapon.mult[target.armor] * damage_mult()
	if weapon.has("splash"):
		main.fx.heavy_shot(muzzle, target.aim_point(), weapon, target, dmg, self)
	else:
		main.fx.shot(muzzle, target.aim_point(), weapon.fx, target, dmg, self)
		if weapon.get("shots", 1) > 1:
			var side: Vector3 = (target.position - position).cross(Vector3.UP).normalized() * 0.35
			main.fx.shot(muzzle + side, target.aim_point(), weapon.fx, target, dmg, self)
	if kind in ["tank", "heavy_tank", "old_tank", "tank_destroyer", "mountain_tank"]:
		recoil = 0.25
	if air:
		# المروحية تطلق من الجناحين بالتناوب
		model.muzzle = Vector3(-(model.muzzle as Vector3).x, (model.muzzle as Vector3).y, (model.muzzle as Vector3).z)


var _plated := false


## ألواح دروع مركّبة على جانبي المركبة بعد ترقية الدروع
func armor_visual() -> void:
	if _plated or not is_vehicle or air:
		return
	_plated = true
	var m := Models.tmat("metal_plate", Color(0.32, 0.33, 0.3), 1.0, 0.4)
	var r := radius * 0.95
	for sx in [-1.0, 1.0]:
		for k in 3:
			var pl := Models.bx(body, Vector3(0.08, 0.42, r * 0.55), Vector3(sx * r * 0.78, 0.62, (k - 1) * r * 0.58), m)
			pl.rotation.z = sx * 0.12


func _c4_blast(b) -> void:
	if Entity.valid(b):
		b.remove_meta("c4")
		main.fx.explosion(b.position + Vector3(0, 1.0, 0), 2.6)
		b.take_damage(b.max_hp * 0.55 + 900.0, self if is_instance_valid(self) else null)


func _follow(delta: float) -> bool:
	if path_i >= path.size():
		return true
	var tgt := path[path_i]
	var to := tgt - position
	to.y = 0.0
	var d := to.length()
	var spd := minf(speed, speed_cap) if speed_cap > 0.0 and state == MOVE else speed
	var step := spd * delta * (1.2 if main.teams[team].stance_on("scout") else 1.0)
	var last := path_i == path.size() - 1
	if d <= maxf(step, 0.25) or (not last and d < 1.2):
		path_i += 1
		return path_i >= path.size()
	progress_t += delta
	if progress_t > 1.2 and not air:
		var moved := Vector2(position.x - progress_ref.x, position.z - progress_ref.z).length()
		if moved < speed * 0.25:
			if last and d < 4.0:
				path_i = path.size()
				return true
			stuck_t += 1.0
			if stuck_t > 2.0:
				_set_path(path[path.size() - 1])
				return false
		progress_ref = position
		progress_t = 0.0
	_step(to / d, step, delta)
	return false


func _step(dir: Vector3, step: float, delta: float) -> void:
	var want := atan2(dir.x, dir.z)
	var turn := 3.5 if air else (5.0 if is_vehicle else 12.0)
	heading = lerp_angle(heading, want, minf(1.0, delta * turn))
	if is_vehicle and not air:
		var facing := Vector3(sin(heading), 0, cos(heading))
		step *= clampf(facing.dot(dir), 0.15, 1.0)
	if air:
		position = main.clamp_to_map(position + dir * step)
	else:
		position = main.resolve_move(position, position + dir * step)
	moving = true


func _animate(delta: float) -> void:
	recoil = move_toward(recoil, 0.0, delta * 1.2)
	if model.legs.size() > 0:
		if moving:
			anim_t += delta * 11.0
			model.legs[0].rotation.x = sin(anim_t) * 0.6
			model.legs[1].rotation.x = -sin(anim_t) * 0.6
			body.position.y = absf(sin(anim_t)) * 0.06
		else:
			model.legs[0].rotation.x = lerpf(model.legs[0].rotation.x, 0.0, delta * 8.0)
			model.legs[1].rotation.x = lerpf(model.legs[1].rotation.x, 0.0, delta * 8.0)
			body.position.y = 0.0
	var skel: Skeleton3D = model.get("skel")
	var ap: AnimationPlayer = model.get("anim")
	if skel:
		_animate_soldier(delta, skel, ap)
	elif ap:
		if moving:
			if not ap.is_playing():
				var names := ap.get_animation_list()
				for n in names:
					if n != "RESET":
						ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
						ap.play(n)
						break
		elif ap.is_playing():
			ap.pause()
	if model.rotor:
		model.rotor.rotate_y(delta * 28.0)
		if model.get("tail_rotor"):
			model.tail_rotor.rotate_x(delta * 40.0)
		if model.get("rotor2"):
			(model.rotor2 as Node3D).rotate_y(-delta * 28.0)
	if model.get("prop"):
		(model.prop as Node3D).rotate_z(delta * 45.0)
	if model.load:
		model.load.visible = cargo > 1.0
		model.load.scale.y = clampf(cargo / Data.HARVEST_CAP, 0.2, 1.0)
	if model.blade:
		model.blade.position.y = 0.55 + (sin(main.time * 6.0) * 0.12 if state == BUILD and path_i >= path.size() else 0.0)
	if dust:
		dust.emitting = moving and visible
	if engine:
		engine_t -= delta
		if engine_t <= 0.0:
			engine_t = 0.5
			# المحرك يُسمع فقط قرب الكاميرا (توفير لموارد الهاتف)
			var near: bool = Vector2(position.x - main.input_ctrl.focus.x, position.z - main.input_ctrl.focus.z).length() < 55.0
			var want: bool = Sfx.enabled and visible and near and (moving or air)
			if want and not engine.playing:
				engine.play(randf() * 3.0)
			elif not want and engine.playing:
				engine.stop()


func _on_damaged(attacker) -> void:
	# ارتداد الجندي عند إصابته (إن لم يكن يتحرك)
	if not is_vehicle and alive and hp > 0.0 and not moving and hit_t <= 0.0 and visible:
		var ap: AnimationPlayer = model.get("anim")
		if ap and ap.has_animation("rig/hit") and randf() < 0.5:
			clip = "rig/hit"
			ap.play("rig/hit", 0.08)
			hit_t = minf(0.6, ap.get_animation("rig/hit").length)
	if state == IDLE and can_attack() and Entity.valid(attacker) and attacker.team != team and can_hit(attacker):
		target = attacker
		forced_target = false
		state = ATTACK
		repath_t = 0.0


# ------------------------------------------------------------------ البناء

func _build(delta: float) -> void:
	if not Entity.valid(site) or (site.complete and site.hp >= site.max_hp):
		site = null
		state = IDLE
		return
	if site.edge_distance(position) > 2.8:
		if _follow(delta):
			_set_path(site.approach_point(position))
		return
	path_i = path.size()
	var to: Vector3 = site.position - position
	heading = lerp_angle(heading, atan2(to.x, to.z), minf(1.0, delta * 5.0))
	if site.complete:
		# إصلاح مبنى متضرر (مجاناً كما في الألعاب الكلاسيكية)
		site.hp = minf(site.max_hp, site.hp + site.max_hp * 0.04 * delta)
		if visible and randf() < delta * 4.0:
			main.fx.zap_spark(site.position + Vector3(randf_range(-1.5, 1.5), randf_range(1.0, 3.0), randf_range(-1.5, 1.5)))
	else:
		site.add_progress(delta * main.build_speed(team))
	if visible:
		main.fx.sfx.play("construction", site.position, -8.0)


# ------------------------------------------------------------------ الحصاد

func _gather_go(delta: float) -> void:
	if ore_cell.x < 0 or main.grid.ore_at(ore_cell) <= 0.0:
		ore_cell = main.find_ore(position, 16)
		if ore_cell.x < 0:
			if cargo > 0.0:
				_begin_return()
			else:
				state = IDLE
			return
		_set_path(main.grid.to_world(ore_cell))
	var cp: Vector3 = main.grid.to_world(ore_cell)
	if Vector2(position.x - cp.x, position.z - cp.z).length() < 1.8:
		state = GATHER
		gather_t = 0.0
		return
	if _follow(delta):
		if Vector2(position.x - cp.x, position.z - cp.z).length() < 4.0:
			state = GATHER
			gather_t = 0.0
		else:
			_set_path(cp)


func _gather(delta: float) -> void:
	gather_t += delta
	if gather_t < 0.5:
		return
	gather_t = 0.0
	var g: MapGrid = main.grid
	var avail := g.ore_at(ore_cell)
	var take := minf(minf(Data.HARVEST_RATE, avail), Data.HARVEST_CAP - cargo)
	if take > 0.0:
		g.ore[g.idx(ore_cell)] = avail - take
		cargo += take
		main.on_ore_changed(ore_cell)
	if cargo >= Data.HARVEST_CAP - 0.01:
		_begin_return()
	elif g.ore_at(ore_cell) <= 0.0:
		ore_cell = main.find_ore(position, 10)
		if ore_cell.x < 0:
			if cargo > 0.0:
				_begin_return()
			else:
				state = IDLE
		else:
			state = GATHER_GO
			_set_path(g.to_world(ore_cell))


func _begin_return() -> void:
	dock = main.find_dock(team, position)
	if dock == null:
		state = IDLE
		return
	state = RETURN
	_set_path(_dock_spot())


func _return(delta: float) -> void:
	if not Entity.valid(dock):
		_begin_return()
		return
	# نقطة التفريغ تبعد حتى 3.4 م عن جدار المقر والمصفاة (طول الشاحنة)
	if dock.edge_distance(position) < 4.4:
		main.deposit(team, cargo)
		cargo = 0.0
		state = GATHER_GO
		if ore_cell.x < 0 or main.grid.ore_at(ore_cell) <= 0.0:
			ore_cell = main.find_ore(position, 45)
		if ore_cell.x < 0:
			state = IDLE
		else:
			_set_path(main.grid.to_world(ore_cell))
		return
	if _follow(delta):
		_set_path(_dock_spot())



## الجندي المولَّد: ركض واقعي بالسلاح، وقوف يتنفس، ووقفة قتال عند الاشتباك.
## الذراعان تمسكان السلاح من الحركة نفسها أثناء الركض، وفي وضعية تصويب ثابتة عند الوقوف.
var clip := ""
var anim_acc := 0.0
var fire_kick := 0.0
var hit_t := 0.0


func _animate_soldier(delta: float, skel: Skeleton3D, ap: AnimationPlayer) -> void:
	if not visible:
		return
	var rigged: bool = ap != null and ap.has_animation("rig/run")
	if rigged:
		var want := "rig/idle"
		if moving:
			# تقدّم مع الإطلاق عند الهجوم، وركض عادي في غير ذلك
			want = "rig/advance" if (attack_move or state == ATTACK) and ap.has_animation("rig/advance") else "rig/run"
		elif state == ATTACK and Entity.valid(target):
			want = "rig/aim"
		if hit_t > 0.0:
			hit_t -= delta
			want = clip
		if want != clip:
			clip = want
			ap.play(want, 0.25)
			if want == "rig/idle":
				ap.seek(randf() * 3.0, true)
		ap.speed_scale = clampf(speed / 4.6, 0.75, 1.3) if moving else 1.0
		# الجنود البعيدون عن الكاميرا تُحدَّث حركتهم أقل (توفير لموارد الهاتف)
		anim_acc += delta
		var far: bool = Vector2(position.x - main.input_ctrl.focus.x, position.z - main.input_ctrl.focus.z).length() > 60.0
		if far and anim_acc < 0.15:
			return
		ap.advance(anim_acc)
		anim_acc = 0.0
	elif ap:
		if moving:
			if not ap.is_playing():
				for n in ap.get_animation_list():
					if n != "RESET":
						ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
						ap.play(n)
						break
			ap.advance(delta)
		elif ap.is_playing():
			ap.stop()
			skel.reset_bone_poses()
	var ids: Dictionary = model.rig.ids
	var w: Node3D = model.weapon_node
	var launcher: bool = kind in Models.LAUNCHERS
	if rigged and (clip == "rig/run" or clip == "rig/advance" or clip == "rig/hit") and not launcher:
		# السلاح بين اليدين كما في حركة الركض
		var rh := SoldierRig.bone_pos(skel, body, ids.RightHand)
		var lh := SoldierRig.bone_pos(skel, body, ids.LeftHand)
		var dir := lh - rh
		if dir.length_squared() > 0.0004:
			w.basis = Basis.looking_at(dir.normalized(), Vector3.UP, true)
		w.position = rh
		return
	SoldierRig.apply(model.rig, skel, body, kind)
	if fire_kick > 0.0:
		SoldierRig.recoil(model.rig, skel, body, fire_kick)
		fire_kick = maxf(0.0, fire_kick - delta * 7.0)
	if launcher:
		w.position = SoldierRig.bone_pos(skel, body, ids.RightShoulder) + Vector3(0, 0.12, 0.05)
		w.rotation = Vector3.ZERO
	else:
		w.position = SoldierRig.bone_pos(skel, body, ids.RightHand)
		w.rotation = Vector3(0.08, 0, 0)


func _enter(delta: float) -> void:
	var s = enter_target
	if s == null or not is_instance_valid(s) or not s.alive:
		state = IDLE
		return
	if s is Unit or s is Building:
		# ركوب ناقلة الجند أو دخول المخبأ
		if not s.has_room() or main.hostile(s.team, team):
			state = IDLE
			return
		var near: float = s.edge_distance(position) if s is Building else position.distance_to(s.position) - s.radius
		if near < 2.0:
			if s is Building:
				s.enter(self)
			else:
				s.load_unit(self)
			return
		if _follow(delta) or repath_t <= 0.0:
			repath_t = 0.8
			_set_path(s.approach_point(position) if s is Building else s.position)
		repath_t -= delta
		return
	if s.is_oil():
		if s.edge_distance(position) < 2.5:
			s.capture(self)
			state = IDLE
			path = PackedVector3Array()
			return
	else:
		if s.team >= 0 and main.hostile(s.team, team):
			state = IDLE
			return
		if not s.has_room():
			state = IDLE
			return
		if s.edge_distance(position) < 2.2:
			s.enter(self)
			return
	if _follow(delta):
		_set_path(s.approach_point(position))


## العميل: تتحرك الوحدة بنعومة نحو آخر حالة أرسلها المضيف، مع نفس الحركة والمؤثرات المحلية
func net_tick(delta: float) -> void:
	var to := net_pos
	var dx := Vector2(to.x - position.x, to.z - position.z)
	var d := dx.length()
	var k := minf(1.0, delta * 9.0)
	if d > 10.0:
		position = to
	else:
		position.x = lerpf(position.x, to.x, k)
		position.z = lerpf(position.z, to.z, k)
	heading = lerp_angle(heading, net_heading, k)
	if turret:
		turret.rotation.y = lerp_angle(turret.rotation.y, net_tyaw, k)
	if net_hidden:
		visible = false
	elif main.allied(team, 0):
		visible = true
	state = ATTACK if net_firing else (MOVE if d > 0.06 else IDLE)
	target = self if net_firing else null
	if stun_t > 0.0:
		stun_t -= delta
		if randf() < delta * 3.0 and visible:
			main.fx.zap_spark(position + Vector3(randf_range(-1, 1), 1.2, randf_range(-1, 1)))
	if jet:
		moving = d > 0.06
		position.y = lerpf(position.y, to.y, k)
		body.rotation = Vector3(0, heading, 0)
		alt = position.y - main.ground_y(position.x, position.z)
		_jet_scale()
		_animate(delta)
		return
	moving = d > 0.06
	_place_on_ground(delta)
	_animate(delta)


## موقف الشاحنة أمام مركز الإمداد: كل شاحنة تقف في مسار جانبي مختلف حتى لا تتكدس فوق بعضها
func _dock_spot() -> Vector3:
	var lane := float(get_instance_id() % 3) - 1.0
	return dock.dock_point() + Vector3(lane * 2.6, 0, 0)
