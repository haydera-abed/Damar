class_name Building
extends Entity
## مبنى: يُشيَّد على مراحل بالجرافة، ثم ينتج وحدات أو يدافع أو يشحن الصاروخ الاستراتيجي.

var size := Vector2i(2, 2)
var origin := Vector2i.ZERO
var model: Dictionary
var turret: Node3D
var weapon: Dictionary = {}
var cooldown := 0.0
var target = null
var scan_t := 0.0
var rally := Vector3.ZERO
var seen := false
var complete := false
var progress := 0.0
var scaffold: Node3D
var queue: Array = []
var qprog := 0.0
var charge := 0.0            # الصاروخ الاستراتيجي
var fire_fx: Node3D
var flash_t := 0.0


func setup(m: Node, t: int, k: String, o: Vector2i, base_y: float) -> void:
	main = m
	team = t
	kind = k
	data = Data.BUILDINGS[k]
	if k == "silo":
		data = data.duplicate()
		data.name = Data.building_name(k, m.teams[t].faction)
	origin = o
	size = data.size
	max_hp = data.hp * Data.FACTIONS[m.teams[t].faction].hp_mult * m.teams[t].hp_mult_for(self)
	hp = max_hp * 0.1
	armor = Data.ARMOR_BUILDING
	sight = data.sight
	radius = maxf(size.x, size.y) * Data.CELL * 0.5
	if data.has("weapon"):
		weapon = Data.WEAPONS[data.weapon]
	position = Vector3((o.x + size.x * 0.5) * Data.CELL, base_y, (o.y + size.y * 0.5) * Data.CELL)
	rally = dock_point() + Vector3(randf_range(-2, 2), 0, 3.0)
	Models.cur_faction = m.teams[t].faction
	model = Models.building_model(k, size, Data.TEAM_COLORS[t])
	Models.apply_camo(model.root, Data.FACTIONS[m.teams[t].faction].camo, ModelStyle.sat(k))
	add_child(model.root)
	turret = model.turret
	bar_height = data.height + 1.2
	ring = Models.rect_ring(size.x * Data.CELL + 0.4, size.y * Data.CELL + 0.4)
	ring.visible = false
	add_child(ring)
	scaffold = Models.scaffold(size.x * Data.CELL, size.y * Data.CELL, data.height)
	add_child(scaffold)
	_apply_progress()


func finish_instantly() -> void:
	progress = 1.0
	hp = max_hp
	_complete()


func is_building() -> bool:
	return true


func stealthed() -> bool:
	return complete and super()


var mine_t := 0.0


## حقل الألغام: ينفجر عند مرور عدو أرضي فوقه
func _tick_mine(delta: float) -> void:
	mine_t -= delta
	if mine_t > 0.0:
		return
	mine_t = 0.2
	for u in main.units:
		if u.alive and not u.air and main.hostile(u.team, team) and Vector2(u.position.x - position.x, u.position.z - position.z).length() < 2.8:
			main.fx.explosion(position + Vector3(0, 0.3, 0), 1.4)
			main.area_damage(position, 3.8, 480.0, team)
			take_damage(max_hp * 10.0, null)
			return


func is_producer() -> bool:
	return Data.PRODUCES.has(kind)


# ------------------------------------------------------------------ المخبأ: يدخله المشاة ويطلقون منه

var occupants: Array = []


func is_oil() -> bool:
	return false


func capacity() -> int:
	if kind == "tunnel":
		return Team.TUNNEL_CAP if complete else 0
	return data.get("slots", 0) if complete else 0


func has_room() -> bool:
	if kind == "tunnel":
		return complete and main.teams[team].tunnel_pool.size() < Team.TUNNEL_CAP
	return occupants.size() < capacity()


## الأنفاق: تخرج كل الوحدات المخزنة من هذا المدخل
func tunnel_exit() -> void:
	var pool: Array = main.teams[team].tunnel_pool
	occupants = pool.duplicate()
	pool.clear()
	eject()


func enter(u) -> void:
	if not has_room() or main.hostile(team, u.team):
		return
	if kind == "tunnel":
		main.teams[team].tunnel_pool.append(u)
	else:
		occupants.append(u)
	main.units.erase(u)
	if u in main.selection:
		main.selection.erase(u)
		u.set_selected(false)
		main.hud.selection_changed()
	u.visible = false
	u.state = Unit.IDLE
	u.garrison = self
	if team == 0:
		if kind == "tunnel":
			main.hud.msg("دخل الأنفاق: %d/%d — اختر أي مدخل لإخراجها" % [main.teams[team].tunnel_pool.size(), Team.TUNNEL_CAP], Color(0.6, 1.0, 0.7))
		else:
			main.hud.msg("دخل المخبأ: %d/%d" % [occupants.size(), capacity()], Color(0.6, 1.0, 0.7))


func eject(damage_frac := 0.0) -> void:
	var g: MapGrid = main.grid
	var cells := g.free_slots(g.to_cell(dock_point()), occupants.size())
	for i in occupants.size():
		var u: Unit = occupants[i]
		if not is_instance_valid(u):
			continue
		u.garrison = null
		u.visible = true
		var c: Vector2i = cells[mini(i, cells.size() - 1)] if not cells.is_empty() else g.to_cell(dock_point())
		u.position = g.to_world(c)
		u.position.y = main.ground_y(u.position.x, u.position.z)
		main.units.append(u)
		if damage_frac > 0.0:
			u.take_damage(u.max_hp * damage_frac, null)
	occupants.clear()


func _occupants_fire(delta: float) -> void:
	for u in occupants:
		if not is_instance_valid(u) or u.weapon.is_empty():
			continue
		u.cooldown -= delta
		if u.cooldown > 0.0:
			continue
		var t = main.find_enemy(position, team, u.weapon.range + 3.0 + radius, u.weapon)
		if t == null:
			u.cooldown = 0.4
			continue
		u.cooldown = u.weapon.cooldown
		var dir: Vector3 = (t.position - position)
		dir.y = 0.0
		dir = dir.normalized()
		var from := position + dir * radius * 0.8 + Vector3(0, 1.1, 0)
		# الجدران الخرسانية تحمي، والسلاح أقوى قليلاً من المخبأ
		# المشاة المتحصنون أقوى بكثير (حماية وموقع مرتفع)
		var dmg: float = u.weapon.damage * u.weapon.mult[t.armor] * (1.7 if kind == "bunker" else 1.25) * u.damage_mult()
		if u.weapon.has("splash"):
			main.fx.heavy_shot(from, t.aim_point(), u.weapon, t, dmg, u)
		else:
			main.fx.shot(from, t.aim_point(), u.weapon.fx, t, dmg, u)


## الترقيات المتاحة للبحث في هذا المبنى
func upgrades_here() -> Array:
	var out: Array = []
	for k in Data.UPGRADES:
		if Data.UPGRADES[k].at == kind:
			out.append(k)
	return out


func rect() -> Rect2:
	return Rect2(origin.x * Data.CELL, origin.y * Data.CELL, size.x * Data.CELL, size.y * Data.CELL)


func edge_distance(p: Vector3) -> float:
	var r := rect()
	var cx := clampf(p.x, r.position.x, r.end.x)
	var cz := clampf(p.z, r.position.y, r.end.y)
	return Vector2(p.x - cx, p.z - cz).length()


func approach_point(p: Vector3) -> Vector3:
	var r := rect().grow(1.4)
	return Vector3(clampf(p.x, r.position.x, r.end.x), 0, clampf(p.z, r.position.y, r.end.y))


func aim_point() -> Vector3:
	return position + Vector3(0, minf(2.0, data.height * 0.5), 0)


## نقطة الخروج والتفريغ: في الجهة المواجهة لوسط الخريطة
func dock_point() -> Vector3:
	var dz := 1.0 if position.z < Data.MAP_H * Data.CELL * 0.5 else -1.0
	return position + Vector3(0, 0, dz * (size.y * Data.CELL * 0.5 + 1.8))


# ------------------------------------------------------------------ التشييد

func add_progress(amount: float) -> void:
	if complete:
		return
	var step: float = amount / maxf(data.time, 0.1)
	progress = minf(1.0, progress + step)
	hp = minf(max_hp, hp + max_hp * step * 0.9)
	_apply_progress()
	if progress >= 1.0:
		_complete()


func _apply_progress() -> void:
	model.root.scale.y = maxf(0.03, progress)
	model.root.position.y = 0.0


func _complete() -> void:
	complete = true
	model.root.scale.y = 1.0
	if scaffold:
		scaffold.queue_free()
		scaffold = null
	main.on_building_complete(self)


# ------------------------------------------------------------------ الإنتاج

func can_produce(k: String) -> bool:
	return complete and is_producer() and k in main.teams[team].produces(kind)


func tick(delta: float) -> void:
	if not complete:
		return
	var t: Team = main.teams[team]
	var low := t.low_power()
	if model.spinner:
		model.spinner.rotate_y(delta * (0.3 if low else 1.1))
	if model.glow:
		model.glow.visible = not low or fmod(main.time, 1.0) < 0.5
	_update_fire()
	if not queue.is_empty():
		qprog += delta * main.build_speed(team) / Data.item_time(queue[0])
		if qprog >= 1.0:
			var k: String = queue.pop_front()
			qprog = 0.0
			if k.begins_with("@"):
				main.on_upgrade_done(team, k.substr(1))
			else:
				main.on_unit_produced(self, k)
	if kind == "silo":
		_tick_silo(delta, low)
	if data.get("mine", false) and complete:
		_tick_mine(delta)
	if not occupants.is_empty():
		_occupants_fire(delta)
	if data.has("income") and complete:
		main.teams[team].money += data.income * delta * main.teams[team].income_mult * (0.5 if low else 1.0)
	if weapon.is_empty():
		return
	if cooldown > 0.0:
		cooldown -= delta * (0.5 if low else 1.0)
	scan_t -= delta
	var rng: float = weapon.range
	if not Entity.valid(target) or target.edge_distance(position) > rng:
		target = null
		if scan_t <= 0.0:
			scan_t = 0.35
			target = main.find_enemy(position, team, rng, weapon)
	if target == null:
		turret.rotation.y += delta * 0.3
		return
	var to: Vector3 = target.position - position
	var want := atan2(to.x, to.z)
	turret.rotation.y = lerp_angle(turret.rotation.y, want, minf(1.0, delta * 5.0))
	if model.get("barrels"):
		# سبطانات الرشاش تدور أثناء الاشتباك
		(model.barrels as Node3D).rotate_object_local(Vector3(0, 0, 1), delta * 22.0)
	if cooldown <= 0.0 and absf(wrapf(turret.rotation.y - want, -PI, PI)) < 0.15:
		cooldown = weapon.cooldown
		var muzzle: Vector3 = turret.global_transform * (model.muzzle as Vector3)
		var dmg: float = weapon.damage * weapon.mult[target.armor] * damage_mult()
		if kind == "aa":
			# رشقة صاروخين من القاذفين الأيمن والأيسر
			var side: Vector3 = turret.global_transform.basis.x.normalized() * 0.7
			main.fx.shot(muzzle + side, target.aim_point(), weapon.fx, target, dmg * 0.5, self)
			main.fx.shot(muzzle - side, target.aim_point(), weapon.fx, target, dmg * 0.5, self)
		else:
			main.fx.shot(muzzle, target.aim_point(), weapon.fx, target, dmg, self)


var dmg_stage := 0
var smoke_fx: Node3D
var stage_nodes: Array = []


## مراحل تضرر المبنى: دخان أسود وحروق على السطح، ثم نيران إضافية وميلان وأنقاض عند القاعدة
func _update_stage() -> void:
	var f := hp / max_hp
	var st := 0 if f > 0.66 else (1 if f > 0.33 else 2)
	if st == dmg_stage or not complete:
		return
	dmg_stage = st
	for n in stage_nodes:
		if is_instance_valid(n):
			n.queue_free()
	stage_nodes.clear()
	if smoke_fx:
		smoke_fx.queue_free()
		smoke_fx = null
	model.root.rotation = Vector3.ZERO
	if st == 0:
		return
	var w: float = size.x * Data.CELL
	var dd: float = size.y * Data.CELL
	smoke_fx = main.fx.make_smoke_column(0.8 + st * 0.5)
	smoke_fx.position = Vector3(randf_range(-w, w) * 0.2, data.height * 0.9, randf_range(-dd, dd) * 0.2)
	add_child(smoke_fx)
	for i in st + 1:
		var sc: Decal = main.fx.roof_scorch(Vector2(w, dd) * randf_range(0.35, 0.55))
		sc.position = Vector3(randf_range(-w, w) * 0.25, data.height + 2.0, randf_range(-dd, dd) * 0.25)
		add_child(sc)
		stage_nodes.append(sc)
	if st == 2:
		# ميلان خفيف وأنقاض متناثرة حول القاعدة
		model.root.rotation = Vector3(randf_range(-0.035, 0.035), 0, randf_range(-0.035, 0.035))
		var extra: Node3D = main.fx.make_fire(maxf(size.x, size.y) * 0.35)
		extra.position = Vector3(-w * 0.25, data.height * 0.5, dd * 0.25)
		add_child(extra)
		stage_nodes.append(extra)
		for i in 6:
			var deb := MeshInstance3D.new()
			deb.mesh = Models.box_mesh(Vector3(randf_range(0.3, 0.9), randf_range(0.15, 0.4), randf_range(0.3, 0.9)))
			deb.material_override = Models.concrete(Color(0.35, 0.33, 0.3))
			var a := randf() * TAU
			deb.position = Vector3(cos(a) * w * 0.55, 0.1, sin(a) * dd * 0.55)
			deb.rotation = Vector3(randf() * 0.4, randf() * TAU, randf() * 0.4)
			add_child(deb)
			stage_nodes.append(deb)


func _update_fire() -> void:
	_update_stage()
	var burning := hp < max_hp * 0.5
	if burning and fire_fx == null:
		fire_fx = main.fx.make_fire(maxf(size.x, size.y) * 0.5)
		fire_fx.position = Vector3(randf_range(-1, 1), data.height * 0.8, randf_range(-1, 1))
		add_child(fire_fx)
	elif not burning and fire_fx:
		fire_fx.queue_free()
		fire_fx = null


func _tick_silo(delta: float, low: bool) -> void:
	var full: float = data.charge
	if charge < full:
		charge = minf(full, charge + delta * (0.5 if low else 1.0))
	var open := charge >= full
	for i in model.doors.size():
		var door: Node3D = model.doors[i]
		var want := (1.0 if i == 0 else -1.0) * (1.3 if open else 0.0)
		door.rotation.z = lerpf(door.rotation.z, want, delta * 1.5)
	var mis: Node3D = model.missile
	mis.visible = open
	mis.position.y = lerpf(mis.position.y, -1.5 if open else -6.0, delta * 1.0)


func silo_ready() -> bool:
	return kind == "silo" and complete and charge >= data.charge


func fire_silo() -> void:
	charge = 0.0
	model.missile.visible = false
	model.missile.position.y = -6.0
