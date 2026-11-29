class_name Unit
extends Entity
## وحدة متحركة: مشاة، مركبات، حاصدات. آلة حالات بسيطة.

enum { IDLE, MOVE, ATTACK, GATHER_GO, GATHER, RETURN }

var state := IDLE
var speed := 4.0
var weapon: Dictionary = {}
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
var stuck_t := 0.0
var progress_ref := Vector3.ZERO
var progress_t := 0.0
# الحاصدة
var cargo := 0.0
var ore_cell := Vector2i(-1, -1)
var gather_t := 0.0
var dock = null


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
	speed = data.speed
	is_vehicle = armor == Data.ARMOR_HEAVY
	if data.weapon != "":
		weapon = Data.WEAPONS[data.weapon]
	model = Models.unit_model(k, Data.TEAM_COLORS[t])
	body = model.root
	add_child(body)
	turret = model.turret
	bar_height = model.height + 0.5
	ring = Models.ring(radius + 0.3)
	ring.visible = false
	add_child(ring)
	heading = randf() * TAU
	body.rotation.y = heading


func is_harvester() -> bool:
	return kind == "harvester"


func can_attack() -> bool:
	return not weapon.is_empty()


# ------------------------------------------------------------------ الأوامر

func cmd_move(p: Vector3, amove := false) -> void:
	goal = p
	attack_move = amove
	target = null
	forced_target = false
	_set_path(p)
	state = MOVE


func cmd_attack(e: Entity) -> void:
	if not can_attack():
		return
	target = e
	forced_target = true
	attack_move = false
	repath_t = 0.0
	path = PackedVector3Array()
	state = ATTACK


func cmd_gather(c: Vector2i) -> void:
	if not is_harvester():
		return
	ore_cell = c
	state = GATHER_GO
	_set_path(main.grid.to_world(c))


func cmd_stop() -> void:
	state = IDLE
	path = PackedVector3Array()
	target = null


func auto_gather() -> void:
	var c: Vector2i = main.find_ore(position, 45)
	if c.x >= 0:
		cmd_gather(c)


func _set_path(p: Vector3) -> void:
	path = main.grid.find_path(position, p)
	path_i = 0
	stuck_t = 0.0
	progress_ref = position
	progress_t = 0.0


# ------------------------------------------------------------------ التحديث

func tick(delta: float) -> void:
	if cooldown > 0.0:
		cooldown -= delta
	moving = false
	match state:
		IDLE:
			if can_attack():
				_scan(delta, maxf(weapon.range, sight * 0.85))
		MOVE:
			if attack_move and can_attack() and _scan(delta, weapon.range + 2.0):
				pass
			elif _follow(delta):
				state = IDLE
		ATTACK:
			_attack(delta)
		GATHER_GO:
			_gather_go(delta)
		GATHER:
			_gather(delta)
		RETURN:
			_return(delta)
	_animate(delta)


func _scan(delta: float, r: float) -> bool:
	scan_t -= delta
	if scan_t > 0.0:
		return false
	scan_t = 0.3 + randf() * 0.2
	var e = main.find_enemy(position, team, r)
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
	var d: float = target.edge_distance(position)
	var rng: float = weapon.range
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


## يدير البرج (أو الجسم) نحو الهدف؛ يعيد true إن كان مصوّباً.
func _aim(delta: float, p: Vector3, rotate_body: bool) -> bool:
	var to := p - position
	var want := atan2(to.x, to.z)
	if turret:
		var local := wrapf(want - heading, -PI, PI)
		turret.rotation.y = lerp_angle(turret.rotation.y, local, minf(1.0, delta * 7.0))
		return absf(wrapf(turret.rotation.y - local, -PI, PI)) < 0.2
	if rotate_body:
		heading = lerp_angle(heading, want, minf(1.0, delta * 9.0))
		body.rotation.y = heading
	return absf(wrapf(heading - want, -PI, PI)) < 0.3


func _fire() -> void:
	cooldown = weapon.cooldown * randf_range(0.92, 1.08)
	var src: Node3D = turret if turret else body
	var muzzle: Vector3 = src.global_transform * (model.muzzle as Vector3)
	if not turret:
		muzzle = body.global_transform * (model.muzzle as Vector3)
	var aim_pt: Vector3 = target.position + Vector3(0, 0.9 if not target.is_building() else 1.5, 0)
	var dmg: float = weapon.damage * weapon.mult[target.armor]
	main.fx.shot(muzzle, aim_pt, weapon.fx, target, dmg, self)


func _follow(delta: float) -> bool:
	if path_i >= path.size():
		return true
	var tgt := path[path_i]
	var to := tgt - position
	to.y = 0.0
	var d := to.length()
	var step := speed * delta
	var last := path_i == path.size() - 1
	if d <= maxf(step, 0.25) or (not last and d < 1.2):
		path_i += 1
		return path_i >= path.size()
	# كشف التعلق: إن لم نتقدم، نصل إن كنا قريبين أو نعيد حساب المسار
	progress_t += delta
	if progress_t > 1.2:
		var moved := position.distance_to(progress_ref)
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
	var turn := 6.0 if is_vehicle else 12.0
	heading = lerp_angle(heading, want, minf(1.0, delta * turn))
	body.rotation.y = heading
	if is_vehicle:
		# المركبة تبطئ عند الدوران الحاد
		var facing := Vector3(sin(heading), 0, cos(heading))
		step *= clampf(facing.dot(dir), 0.15, 1.0)
	position = main.resolve_move(position, position + dir * step)
	moving = true


func _animate(delta: float) -> void:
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
	if model.load:
		model.load.visible = cargo > 1.0
		model.load.scale.y = clampf(cargo / Data.HARVEST_CAP, 0.15, 1.0)


func _on_damaged(attacker) -> void:
	if state == IDLE and can_attack() and Entity.valid(attacker) and attacker.team != team:
		target = attacker
		forced_target = false
		state = ATTACK
		repath_t = 0.0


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
	if position.distance_to(cp) < 1.8:
		state = GATHER
		gather_t = 0.0
		return
	if _follow(delta):
		if position.distance_to(cp) < 4.0:
			state = GATHER
			gather_t = 0.0
		else:
			_set_path(cp)


func _gather(delta: float) -> void:
	gather_t += delta
	body.position.y = absf(sin(main.time * 8.0)) * 0.05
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
	_set_path(dock.dock_point())


func _return(delta: float) -> void:
	if not Entity.valid(dock):
		_begin_return()
		return
	if dock.edge_distance(position) < 2.6:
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
		_set_path(dock.dock_point())
