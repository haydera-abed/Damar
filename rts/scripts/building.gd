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
	# المهبط بخامة مأخوذة من صورته الأصلية (إسفلت رمادي وبرج أبيض): بلا تمويه ولا غبار ارتفاع يصبغه بالرملي
	if k != "airfield":
		Models.apply_camo(model.root, Data.FACTIONS[m.teams[t].faction].camo, ModelStyle.sat(k), Data.TEAM_COLORS[t], 3, true)
	add_child(model.root)
	if k == "airfield" and dock_point().z < position.z:
		model.root.rotation.y = PI     # الساحة الأمامية باتجاه وسط الخريطة
	turret = model.turret
	_add_ground_blend()
	if k == "wall":
		orient_wall(true)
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


## تدرّج ترابي وحصى وظل خفيف حول القاعدة يمزجها بالأرض، وآثار جنازير أمام مصنع المركبات
func _add_ground_blend() -> void:
	if kind in ["wall", "minefield", "demo_trap"]:
		return
	var w := size.x * Data.CELL
	var dd := size.y * Data.CELL
	if data.has("def") and kind != "bunker":
		var r := minf(w, dd) * 0.5
		add_child(Models.ground_blend(main, position, Vector2(r * 0.86, r * 0.86), r * 0.9, true))
	else:
		add_child(Models.ground_blend(main, position, Vector2(w, dd) * 0.46, 2.4))
	if kind in ["factory", "refinery"]:
		var dz := signf(dock_point().z - position.z)
		var start := Vector3(0, 0, dz * dd * 0.5)
		var trk := Models.ground_blend(main, position + start, Vector2.ZERO, 0.0, false, 1, 9.0, dz)
		trk.position = start
		add_child(trk)


## الحاجز الخرساني يصطف مع جيرانه: على طول X إن كانت الجدران المجاورة يميناً/يساراً، وإلا على طول Z
func orient_wall(update_neighbors := false) -> void:
	var sp: Node3D = model.get("wall_spin")
	var hx := 0
	var hz := 0
	for b in main.buildings:
		if b == self or b.kind != "wall" or not b.alive:
			continue
		var dlt: Vector2i = b.origin - origin
		if absi(dlt.x) == 1 and dlt.y == 0:
			hx += 1
			if update_neighbors:
				b.orient_wall(false)
		elif absi(dlt.y) == 1 and dlt.x == 0:
			hz += 1
			if update_neighbors:
				b.orient_wall(false)
	if sp:
		sp.rotation.y = PI / 2 if hz > hx else 0.0


func stealthed() -> bool:
	return complete and super()


var mine_t := 0.0
var special_t := 0.0
var drop_t := 40.0


## قدرات المباني الخاصة: إنزال إمداد جوي دوري، وإصلاح الطائرات القريبة
func _tick_special(delta: float, low: bool) -> void:
	if data.has("drop"):
		drop_t -= delta * (0.5 if low else 1.0)
		if drop_t <= 0.0:
			drop_t = 75.0
			var p := dock_point() + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
			main.fx.supply_drop(p)
			main.teams[team].money += data.drop * main.teams[team].income_mult
			if team == 0:
				main.hud.msg("وصل إنزال إمداد جوي: +$%d" % int(data.drop), Color(0.6, 1.0, 0.6))
	special_t -= delta
	if special_t > 0.0:
		return
	special_t = 1.0
	if data.has("heal_air"):
		for u in main.units:
			if u.alive and u.air and main.allied(u.team, team) and u.hp < u.max_hp \
					and Vector2(u.position.x - position.x, u.position.z - position.z).length() < 30.0:
				u.hp = minf(u.max_hp, u.hp + data.heal_air)


## حقل الألغام: ينفجر عند مرور عدو أرضي فوقه
func _tick_mine(delta: float) -> void:
	mine_t -= delta
	if mine_t > 0.0:
		return
	mine_t = 0.2
	for u in main.units:
		if u.alive and not u.air and main.hostile(u.team, team) and Vector2(u.position.x - position.x, u.position.z - position.z).length() < 2.8:
			var big: bool = data.has("mine_dmg")
			main.fx.explosion(position + Vector3(0, 0.3, 0), 2.4 if big else 1.4)
			main.area_damage(position, data.get("mine_r", 3.8), data.get("mine_dmg", 480.0), team)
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
	if main.net_client:
		main.net_cmd_bld(self, "tunnel_exit", [])
		return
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
	if main.net_client:
		main.net_cmd_bld(self, "eject", [damage_frac])
		return
	var g: MapGrid = main.grid
	var cells := g.free_slots(g.to_cell(dock_point()), occupants.size())
	for i in occupants.size():
		var uv = occupants[i]
		if not is_instance_valid(uv) or not uv.alive:
			continue
		var u: Unit = uv
		u.garrison = null
		u.visible = true
		var c: Vector2i = cells[mini(i, cells.size() - 1)] if not cells.is_empty() else g.to_cell(dock_point())
		u.position = g.to_world(c)
		u.position.y = main.ground_y(u.position.x, u.position.z)
		if not u in main.units:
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
	# المسافة تكفي لطول شاحنة الإمداد حتى لا تدخل مقدمتها في جدار المبنى
	return position + Vector3(0, 0, dz * (size.y * Data.CELL * 0.5 + (3.4 if kind in ["hq", "refinery"] else 1.8)))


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
	_add_life()
	main.on_building_complete(self)


# ------------------------------------------------------------------ حركة المباني

const DOORS := {"barracks": 1.7, "factory": 3.2, "airfield": 3.4, "hq": 2.4}
var door: Node3D
var door_open := 0.0       # 0 مغلق … 1 مفتوح
var door_hold := 0.0
var recoil := 0.0
var turret_base := Vector3.ZERO


## باب إنتاج يُفتح عند خروج وحدة، بخار المداخن، وأكياس رمل عند ترقية التحصين
func _add_life() -> void:
	if turret:
		turret_base = turret.position
	if DOORS.has(kind) and door == null:
		var w: float = DOORS[kind]
		# ارتفاع الباب حسب الارتفاع الفعلي لنموذج المبنى
		var h := clampf(minf(data.height * 0.36, _model_height() * 0.6), 1.0, 2.4)
		var dz := signf(dock_point().z - position.z)
		var face := dz * (size.y * Data.CELL * 0.5 + 0.06)
		var frame := Node3D.new()
		frame.position = Vector3(0, 0, face)
		add_child(frame)
		var dark := Models.mat(Color(0.12, 0.12, 0.12), 0.8)
		Models.bx(frame, Vector3(w + 0.5, 0.3, 0.2), Vector3(0, h + 0.15, 0), Models.mat(Color(0.3, 0.3, 0.28), 0.7, 0.4))
		for sx in [-1.0, 1.0]:
			Models.bx(frame, Vector3(0.25, h, 0.2), Vector3(sx * (w * 0.5 + 0.12), h * 0.5, 0), Models.mat(Color(0.3, 0.3, 0.28), 0.7, 0.4))
		door = Node3D.new()
		frame.add_child(door)
		var panel := Models.tmat("corrugated_iron", Color(0.55, 0.57, 0.5), 1.0, 0.4)
		Models.bx(door, Vector3(w, h, 0.08), Vector3(0, h * 0.5, dz * 0.02), panel)
		Models.bx(door, Vector3(w, 0.12, 0.1), Vector3(0, 0.3, dz * 0.04), Models.mat(Data.TEAM_COLORS[team], 0.6, 0.1, 0.2))
		door.set_meta("h", h)
	if kind in ["power", "reactor", "refinery"]:
		var steam: CPUParticles3D = main.fx.make_steam(1.0 if kind != "reactor" else 1.8)
		steam.position = Vector3(size.x * Data.CELL * 0.18, data.height + 0.6, -size.y * Data.CELL * 0.15)
		add_child(steam)
	if main.teams[team].has_up("fortify"):
		fortify_visual()
	_add_micro_details()


var beacons: Array = []
var _radar: Node3D


## تفاصيل حية صغيرة: شرائط تحذير وأعمدة عند بوابات المصانع، أضواء تحذير تومض، وصحن رادار يدور
func _add_micro_details() -> void:
	if kind in ["wall", "minefield", "demo_trap"]:
		return
	var w := size.x * Data.CELL
	var dd := size.y * Data.CELL
	var h := _model_height()
	var dz := signf(dock_point().z - position.z)
	if kind in ["factory", "refinery"]:
		var face := dz * (dd * 0.5 + 0.45)
		var gate_w := w * 0.52
		var strip := Models.bx(self, Vector3(gate_w, 0.04, 0.55), Vector3(0, 0.1, face), Models.hazard_mat())
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for sx in [-1.0, 1.0]:
			var post := Vector3(sx * (gate_w * 0.5 + 0.3), 0.0, face)
			Models.cy(self, 0.13, 1.1, post + Vector3(0, 0.55, 0), Models.hazard_mat(), Vector3.ZERO, -1.0, 10)
			beacons.append(Models.beacon(self, post + Vector3(0, 1.25, 0), Color(1.0, 0.6, 0.1)))
	elif data.has("def"):
		# عمود قصير بضوء أحمر عند حافة قاعدة الدفاع
		var r := minf(w, dd) * 0.5
		var mp := Vector3(r * 0.66, 0.2, -r * 0.66)
		var mh := clampf(h * 0.55, 0.9, 2.2)
		Models.cy(self, 0.035, mh, mp + Vector3(0, mh * 0.5, 0), Models.mat(Color(0.2, 0.2, 0.2), 0.6, 0.6), Vector3.ZERO, -1.0, 6)
		beacons.append(Models.beacon(self, mp + Vector3(0, mh + 0.08, 0), Color(1.0, 0.12, 0.08), 0.08))
	if false:
		# صحن رادار يدور باستمرار فوق مركز القيادة
		_radar = Node3D.new()
		_radar.position = Vector3(-w * 0.3, h - 0.1, -dd * 0.28)
		add_child(_radar)
		var steel := Models.mat(Color(0.32, 0.33, 0.32), 0.5, 0.6)
		Models.cy(_radar, 0.07, 0.9, Vector3(0, 0.45, 0), steel, Vector3.ZERO, -1.0, 8)
		var dish := Models.pivot(_radar, Vector3(0, 1.0, 0))
		Models.add(dish, Models.cyl_mesh(0.75, 0.22, 0.24, 18), Models.mat(Color(0.75, 0.75, 0.72), 0.45, 0.35), Vector3(0, 0, 0.08), Vector3(PI / 2 - 0.35, 0, 0))
		Models.cy(dish, 0.03, 0.55, Vector3(0, 0.08, 0.36), steel, Vector3(PI / 2 - 0.35, 0, 0), -1.0, 6)
	# أضواء نقطية حقيقية عند بوابات المصانع في الجودة العالية فقط (كلفة أعلى)
	if kind in ["factory", "refinery"] and Game.quality >= 2:
		var ol := OmniLight3D.new()
		ol.light_color = Color(1.0, 0.62, 0.25)
		ol.light_energy = 1.4
		ol.omni_range = 5.0
		ol.position = Vector3(0, 2.0, dz * (dd * 0.5 + 1.0))
		ol.shadow_enabled = false
		add_child(ol)
	for i in beacons.size():
		(beacons[i] as Node3D).set_meta("ph", randf() * TAU)


var _fortified := false


func fortify_visual() -> void:
	if _fortified or kind in ["wall", "minefield", "demo_trap"]:
		return
	_fortified = true
	var hw := size.x * Data.CELL * 0.5 + 0.5
	var hd := size.y * Data.CELL * 0.5 + 0.5
	var fz := signf(dock_point().z - position.z)
	var n := Node3D.new()
	add_child(n)
	# أكياس رمل حول المبنى مع فتحة عند الباب
	Models.sandbags(n, Vector3(-hw, 0, -hd * fz), Vector3(hw, 0, -hd * fz))
	Models.sandbags(n, Vector3(-hw, 0, -hd), Vector3(-hw, 0, hd))
	Models.sandbags(n, Vector3(hw, 0, -hd), Vector3(hw, 0, hd))
	Models.sandbags(n, Vector3(-hw, 0, hd * fz), Vector3(-hw * 0.35, 0, hd * fz))
	Models.sandbags(n, Vector3(hw * 0.35, 0, hd * fz), Vector3(hw, 0, hd * fz))


func _model_height() -> float:
	var top := 0.0
	var stack: Array = [model.root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			var mi := n as MeshInstance3D
			var bb := mi.global_transform * mi.mesh.get_aabb() if mi.is_inside_tree() else mi.mesh.get_aabb()
			top = maxf(top, bb.end.y - (global_position.y if is_inside_tree() else 0.0))
		stack.append_array(n.get_children())
	return top if top > 0.1 else data.height


func open_door() -> void:
	door_hold = 2.2


func _animate_life(delta: float) -> void:
	if door:
		door_hold -= delta
		var want := 1.0 if door_hold > 0.0 else 0.0
		door_open = move_toward(door_open, want, delta * 1.6)
		var h: float = door.get_meta("h")
		door.position.y = door_open * h * 0.92
		door.scale.y = 1.0 - door_open * 0.85
	if _radar:
		_radar.rotate_y(delta * 0.9)
	if not beacons.is_empty():
		var t: float = main.time
		for b in beacons:
			var ph: float = b.get_meta("ph", 0.0)
			b.visible = fmod(t * 1.3 + ph, 1.6) < 0.55
	if turret and recoil > 0.0:
		recoil = move_toward(recoil, 0.0, delta * 3.0)
		turret.position = turret_base - turret.basis.z * recoil * 0.35


# ------------------------------------------------------------------ الإنتاج

func can_produce(k: String) -> bool:
	return complete and is_producer() and k in main.teams[team].produces(kind)


func tick(delta: float) -> void:
	if not complete:
		return
	_animate_life(delta)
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
	if data.has("drop") or data.has("heal_air"):
		_tick_special(delta, low)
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
		if kind in ["turret", "fire_base", "fortress_cannon", "hidden_cannon"]:
			recoil = 1.0
		if data.get("stealth", false):
			reveal_until = main.time + 2.5    # إطلاق النار يكشف المدفع المموّه
		if weapon.has("splash"):
			main.fx.heavy_shot(muzzle, target.aim_point(), weapon, target, dmg, self)
		elif data.get("pair", false):
			# رشقة مزدوجة من القاذفين (أو السبطانتين) الأيمن والأيسر
			var side: Vector3 = turret.global_transform.basis.x.normalized() * float(model.get("pair_gap", 0.7))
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
	# أقل من 50%: دخان أسود وشرارات كهربائية، وأقل من 25%: نيران وميلان وأنقاض
	var st := 0 if f > 0.5 else (1 if f > 0.25 else 2)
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


var spark_t := 0.0
var _top_h := -1.0


func _update_fire() -> void:
	_update_stage()
	if dmg_stage > 0 and complete:
		# شرارات كهربائية متقطعة من أعلى المبنى المتضرر
		spark_t -= get_process_delta_time()
		if spark_t <= 0.0:
			spark_t = randf_range(0.6, 1.8) / dmg_stage
			var w: float = size.x * Data.CELL
			var dd: float = size.y * Data.CELL
			var hh := minf(_model_height(), data.height * 1.7) if _top_h < 0.0 else _top_h
			_top_h = hh
			main.fx.zap_spark(position + Vector3(randf_range(-w, w) * 0.3, hh * randf_range(0.55, 0.95), randf_range(-dd, dd) * 0.3))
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


## العميل: مؤثرات المبنى المحلية فقط (الأبواب، الرادار، الأضواء، الدخان والنار)، والبرج يتبع اتجاه المضيف
func net_tick(delta: float) -> void:
	if not complete:
		return
	_animate_life(delta)
	if model.spinner:
		model.spinner.rotate_y(delta * 1.1)
	_update_fire()
	if turret:
		turret.rotation.y = lerp_angle(turret.rotation.y, net_tyaw, minf(1.0, delta * 9.0))
		if net_firing and model.get("barrels"):
			(model.barrels as Node3D).rotate_object_local(Vector3(0, 0, 1), delta * 22.0)
