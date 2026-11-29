class_name AI
extends RefCounted
## خصم آلي: يبني قاعدته، يحصد الموارد، ينتج جيشاً ويهاجم بموجات تكبر تدريجياً.

var main: Node
var team: int
var t: Team
var think_t := 2.0
var think_every := 1.0
var wave_size := 6
var wave_max := 18
var build_list := ["power", "refinery", "barracks", "power", "factory", "turret", "power",
	"refinery", "turret", "barracks", "factory", "power", "turret", "power", "turret"]
var waves_sent := 0


func _init(m: Node, team_id: int, difficulty: int) -> void:
	main = m
	team = team_id
	t = main.teams[team_id]
	match difficulty:
		0:
			wave_size = 8
			t.income_mult = 0.75
			t.prod_mult = 0.8
			think_every = 1.6
		1:
			wave_size = 6
		2:
			wave_size = 5
			wave_max = 24
			t.income_mult = 1.35
			t.prod_mult = 1.25
			t.money += 1500.0
			think_every = 0.7


func tick(delta: float) -> void:
	think_t -= delta
	if think_t > 0.0:
		return
	think_t = think_every
	_build()
	_produce()
	_army()


func _hq() -> Building:
	for b in main.buildings:
		if b.team == team and b.alive and b.kind == "hq":
			return b
	for b in main.buildings:
		if b.team == team and b.alive:
			return b
	return null


func _enemy_base() -> Vector3:
	var best := Vector3(Data.MAP_W, 0, Data.MAP_H) * Data.CELL * 0.5
	for b in main.buildings:
		if b.team != team and b.alive and b.kind == "hq":
			return b.position
	for b in main.buildings:
		if b.team != team and b.alive:
			return b.position
	return best


# ------------------------------------------------------------------ البناء

func _next_building() -> String:
	if t.power_made - t.power_used < 10 and t.count("power") < 8 and t.building_count() > 1:
		return "power"
	var tally := {}
	for k in build_list:
		tally[k] = tally.get(k, 0) + 1
		if t.count(k) < tally[k]:
			return k
	if t.money > 2500.0 and t.count("turret") < 7:
		return "turret"
	return ""


func _build() -> void:
	if t.build_ready:
		var spot: Vector2i = _find_spot(t.build_kind)
		if spot.x >= 0:
			main.place_building(team, t.build_kind, spot)
		else:
			main.cancel_build(team)
		return
	if t.build_kind != "":
		return
	var k := _next_building()
	if k == "" or not main.can_build(team, k):
		return
	if t.money >= Data.BUILDINGS[k].cost:
		main.start_build(team, k)


func _find_spot(kind: String) -> Vector2i:
	var hq := _hq()
	if hq == null:
		return Vector2i(-1, -1)
	var g: MapGrid = main.grid
	var size: Vector2i = Data.BUILDINGS[kind].size
	var center := g.to_cell(hq.position)
	var to_enemy := (_enemy_base() - hq.position)
	var ang0 := atan2(to_enemy.z, to_enemy.x)
	var r_min := 4
	if kind == "turret":
		r_min = 7
	for r in range(r_min, 22):
		var steps := 10 + r * 2
		for s in steps:
			# نبدأ باتجاه العدو للأبراج، وبعكسه لبقية المباني
			var off := (float(s) / steps) * TAU
			var a := ang0 + (off if kind == "turret" else PI + off)
			if kind == "turret" and s > steps / 3:
				break
			var c := center + Vector2i(roundi(cos(a) * r), roundi(sin(a) * r)) - size / 2
			if main.can_place(team, kind, c, 1):
				return c
	return Vector2i(-1, -1)


# ------------------------------------------------------------------ الإنتاج

func _produce() -> void:
	var harvesters := 0
	var enemy_vehicles := 0
	var enemy_inf := 0
	for u in main.units:
		if u.team == team and u.kind == "harvester":
			harvesters += 1
		elif u.team != team:
			if u.is_vehicle:
				enemy_vehicles += 1
			else:
				enemy_inf += 1
	var reserve := 0.0
	var nb := _next_building()
	if t.build_kind == "" and nb != "" and main.can_build(team, nb):
		reserve = minf(Data.BUILDINGS[nb].cost * 0.6, 900.0)
	var want_h := mini(1 + t.count("refinery") * 2, 5)
	if harvesters < want_h and t.queues.hq.is_empty() and main.can_queue(team, "harvester"):
		if t.money >= Data.UNITS.harvester.cost:
			main.queue_unit(team, "harvester")
		return
	if t.count("barracks") > 0 and t.queues.barracks.size() < 2:
		var k := "rifle"
		if enemy_vehicles > 0 and (randf() < 0.5 or enemy_vehicles > enemy_inf):
			k = "rocket"
		if t.money - reserve >= Data.UNITS[k].cost:
			main.queue_unit(team, k)
	if t.count("factory") > 0 and t.queues.factory.size() < 2:
		var k := "tank" if randf() < 0.72 else "jeep"
		if t.money - reserve >= Data.UNITS[k].cost:
			main.queue_unit(team, k)


# ------------------------------------------------------------------ الجيش

func _army() -> void:
	var hq := _hq()
	if hq == null:
		return
	var army: Array = []
	for u in main.units:
		if u.team == team and u.alive and u.can_attack():
			army.append(u)
	# نقطة تجمع أمام القاعدة نحو العدو
	var dir := (_enemy_base() - hq.position).normalized()
	var gather := hq.position + dir * 16.0
	for b in main.buildings:
		if b.team == team and b.is_producer():
			b.rally = gather + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
	# الدفاع: من يهاجم مبانينا أو حاصداتنا؟
	var threat = null
	for list: Array in [main.buildings, main.units]:
		for e in list:
			if e.team == team and e.alive and main.time - e.last_damaged < 4.0 and Entity.valid(e.last_attacker):
				if e.position.distance_to(hq.position) < 50.0:
					threat = e.last_attacker
					break
		if threat:
			break
	if threat:
		for u in army:
			if u.position.distance_to(threat.position) < 60.0 and (u.state == Unit.IDLE or u.state == Unit.MOVE):
				u.cmd_attack(threat)
		return
	var idle_home: Array = []
	for u in army:
		if u.state != Unit.IDLE:
			continue
		if u.position.distance_to(hq.position) < 40.0:
			idle_home.append(u)
		else:
			# وحدات في أرض العدو أنهت هدفها: الهدف التالي
			var nt = _nearest_enemy_building(u.position)
			if nt:
				u.cmd_move(nt.position, true)
	if idle_home.size() >= wave_size:
		var target = _nearest_enemy_building(hq.position)
		if target:
			for u in idle_home:
				var off := Vector3(randf_range(-5, 5), 0, randf_range(-5, 5))
				u.cmd_move(target.position + off, true)
			waves_sent += 1
			wave_size = mini(wave_size + 2, wave_max)
			if team == 1:
				main.notify_enemy_wave()


func _nearest_enemy_building(p: Vector3):
	var best = null
	var bd := INF
	for b in main.buildings:
		if b.team != team and b.alive:
			var d: float = b.position.distance_squared_to(p)
			if d < bd:
				bd = d
				best = b
	return best
