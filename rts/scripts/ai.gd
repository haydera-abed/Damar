class_name AI
extends RefCounted
## خصم آلي: يبني بالجرافات، يحصد، ينتج جيشاً برياً وجوياً، يستخدم قدرات القائد
## والصاروخ الاستراتيجي، ويهاجم بموجات تكبر تدريجياً.

var main: Node
var team: int
var t: Team
var difficulty := 1
var think_t := 2.0
var think_every := 1.0
var wave_size := 6
var wave_max := 18
var build_list := ["power", "refinery", "barracks", "power", "factory", "hacker", "turret", "aa", "power",
	"refinery", "airfield", "turret", "bunker", "gatling", "power", "barracks", "factory", "aa", "power", "silo", "turret", "gatling", "strategy", "power", "turret"]
var waves_sent := 0
## مهلة قبل أول هجوم وفاصل أدنى بين الموجات (حسب الصعوبة) ليتمكن اللاعب من بناء قاعدته
const FIRST_ATTACK := [420.0, 270.0, 170.0]
const WAVE_GAP := [170.0, 120.0, 85.0]
var next_wave_t := 270.0


func _init(m: Node, team_id: int, diff: int) -> void:
	main = m
	team = team_id
	difficulty = diff
	t = main.teams[team_id]
	# كل جيش يبني دفاعاته الخاصة بدل الدفاعات العامة
	var mapped: Array = []
	for k in build_list:
		var fk := Data.faction_defense(k, t.faction)
		if fk != "":
			mapped.append(fk)
	build_list = mapped
	var special := Data.faction_defense("gatling", t.faction)
	if special != "" and not special in build_list:
		build_list.append(special)
	# الجيش الجوي يبني المطار مبكراً، ومصنعه لا يحجز المال عن الطائرات
	air_army = t.produces("airfield").size() > 3
	if air_army:
		# مطار ثانٍ بعد المصفاة الثانية: الطائرات هي جيشه الأساسي
		build_list.insert(build_list.find("refinery", build_list.find("refinery") + 1) + 1, "airfield")
	if t.produces("airfield").size() > 1:
		build_list.erase("airfield")
		build_list.insert(build_list.find("factory") + 1, "airfield")
	if air_army:
		# الطائرات غالية: المصفاة الثانية مباشرة بعد المطار الأول
		var r2 := build_list.find("refinery", build_list.find("refinery") + 1)
		if r2 >= 0:
			build_list.remove_at(r2)
			build_list.insert(build_list.find("airfield") + 1, "refinery")
	next_wave_t = FIRST_ATTACK[clampi(diff, 0, 2)]
	match diff:
		0:
			wave_size = 8
			t.income_mult = 0.75
			t.prod_mult = 0.8
			think_every = 1.6
			build_list.erase("silo")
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
	_powers()
	if randf() < 0.25:
		_structures()
	_garrison_bunkers()
	_transports()


func _hq() -> Building:
	for b in main.buildings:
		if b.team == team and b.alive and b.kind == "hq":
			return b
	for b in main.buildings:
		if b.team == team and b.alive and b.complete:
			return b
	return null


func _enemy_base() -> Vector3:
	for b in main.buildings:
		if main.hostile(b.team, team) and b.alive and b.kind == "hq":
			return b.position
	for b in main.buildings:
		if main.hostile(b.team, team) and b.alive:
			return b.position
	return Vector3(Data.MAP_W, 0, Data.MAP_H) * Data.CELL * 0.5


# ------------------------------------------------------------------ البناء

func _next_building() -> String:
	if t.power_made - t.power_used < 10 and t.count("power") < 9 and t.building_count() > 1:
		return "power"
	var tally := {}
	var menu: Array = t.build_menu()
	for k in build_list:
		if not k in menu:
			continue
		tally[k] = tally.get(k, 0) + 1
		if _count_incl_sites(k) < tally[k]:
			return k
	var at := Data.faction_defense("turret", t.faction)
	if at != "" and t.money > 3000.0 and _count_incl_sites(at) < 8:
		return at
	return ""


func _count_incl_sites(k: String) -> int:
	var n := 0
	for b in main.buildings:
		if b.team == team and b.kind == k:
			n += 1
	return n


func _dozers() -> Array:
	var out: Array = []
	for u in main.units:
		if u.team == team and u.is_dozer():
			out.append(u)
	return out


func _build() -> void:
	var dozers := _dozers()
	# مواقع غير مكتملة بلا جرافة: أرسل جرافة خاملة
	for b in main.buildings:
		if b.team == team and not b.complete:
			var busy := false
			for d in dozers:
				if d.site == b:
					busy = true
			if not busy:
				for d in dozers:
					if d.state == Unit.IDLE:
						d.cmd_build(b)
						busy = true
						break
	var idle: Array = dozers.filter(func(d) -> bool: return d.state == Unit.IDLE)
	if idle.is_empty():
		return
	# إصلاح مبنى متضرر بجرافة خاملة
	for b in main.buildings:
		if b.team == team and b.complete and b.hp < b.max_hp * 0.6 and main.time - b.last_damaged > 4.0:
			idle[0].cmd_build(b)
			return
	var k := _next_building()
	if k == "" or not main.can_build(team, k) or t.money < Data.BUILDINGS[k].cost:
		return
	# الجيش الجوي يدّخر لطائرة: الدفاعات تنتظر حتى يبقى ثمنها
	if air_army and saving_for.has("airfield") and Data.BUILDINGS[k].has("def") \
			and t.money < Data.BUILDINGS[k].cost + main.cost_of(team, saving_for["airfield"]):
		return
	var spot := _find_spot(k)
	if spot.x >= 0:
		main.order_build(team, k, spot, [idle[0]])


func _find_spot(kind: String) -> Vector2i:
	var hq := _hq()
	if hq == null:
		return Vector2i(-1, -1)
	var g: MapGrid = main.grid
	var size: Vector2i = Data.BUILDINGS[kind].size
	var center := g.to_cell(hq.position)
	var to_enemy := (_enemy_base() - hq.position)
	var ang0 := atan2(to_enemy.z, to_enemy.x)
	var defensive: bool = Data.BUILDINGS[kind].has("def") and kind != "wall"
	var r_min := 7 if defensive else 4
	for r in range(r_min, 24):
		var steps := 10 + r * 2
		for s in steps:
			var off := (float(s) / steps) * TAU
			var a := ang0 + (off * 0.5 - PI * 0.25 if defensive else PI + off)
			if defensive and s > steps / 2:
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
	var enemy_air := 0
	for u in main.units:
		if u.team == team:
			if u.kind == "harvester":
				harvesters += 1
		elif not main.hostile(u.team, team):
			continue
		elif u.air:
			enemy_air += 1
		elif u.is_vehicle:
			enemy_vehicles += 1
		else:
			enemy_inf += 1
	var dozers := _dozers().size()
	var hq_q := 0
	for b in main.buildings:
		if b.team == team and b.kind == "hq":
			hq_q += b.queue.size()
	var want_dozers := 1 if difficulty == 0 else 2
	if dozers < want_dozers and hq_q == 0 and t.money >= main.cost_of(team, "dozer"):
		main.queue_unit(team, "dozer")
		return
	var want_h := mini(1 + t.count("refinery") * 2, 5)
	if harvesters < want_h and hq_q == 0 and main.can_queue(team, "harvester"):
		if t.money >= main.cost_of(team, "harvester"):
			main.queue_unit(team, "harvester")
		return
	var reserve := 0.0
	var nb := _next_building()
	if nb != "" and main.can_build(team, nb):
		reserve = minf(Data.BUILDINGS[nb].cost * 0.4, 700.0)
		# المباني الغالية (السلاح الاستراتيجي): يدّخر ثمنها كاملاً ما دام عنده جيش يكفي للدفاع
		if Data.BUILDINGS[nb].cost >= 2500 and main.time > 300.0:
			var army := 0
			for u in main.units:
				if u.team == team and u.alive and u.can_attack() and not u.is_harvester():
					army += 1
			if army >= wave_size:
				reserve = Data.BUILDINGS[nb].cost
	var has_factory := t.count("factory") > 0
	for b in main.buildings:
		if b.team != team or not b.complete or b.queue.size() >= 2:
			continue
		# مع وجود مصنع: المشاة أقل حتى يبقى مال للمركبات
		if has_factory and b.kind == "barracks" and (b.queue.size() >= 1 or t.money < 700.0):
			continue
		# نوفّر المال لمركبة أو طائرة غالية اخترناها
		if b.kind == "barracks" and saving != "" and t.money < main.cost_of(team, saving) + 250.0:
			continue
		var k := ""
		var opts: Array = t.produces(b.kind)
		opts = opts.filter(func(x) -> bool: return main.can_queue(team, x))
		if opts.is_empty():
			continue
		match b.kind:
			"barracks":
				# الأول مشاة عادي، والأخير مضاد للدروع
				var anti: bool = enemy_vehicles + enemy_air > 0 and (randf() < 0.5 or enemy_vehicles + enemy_air > enemy_inf)
				if anti:
					k = opts[opts.size() - 1]
				elif opts.size() > 2 and randf() < 0.45:
					# وحدات خاصة (قنّاص، صاعقة، لهب، هاون)
					k = opts[1 + randi() % (opts.size() - 2)]
				else:
					k = opts[0]
			"factory", "airfield":
				var held: String = saving_for.get(b.kind, "")
				if held in opts:
					k = held
				else:
					k = _pick_vehicle(opts, enemy_air) if b.kind == "factory" else _pick_aircraft(opts)
		if k == "":
			continue
		# مبنى آخر يدّخر لوحدة غالية: لا نصرف إلا إذا بقي ثمنها (وإلا لا يجتمع المال أبداً)
		var other_save := 0.0
		for bk in saving_for:
			if bk != b.kind:
				other_save = maxf(other_save, main.cost_of(team, saving_for[bk]))
		if other_save > 0.0 and t.money - reserve < other_save + main.cost_of(team, k):
			if b.kind != "barracks" and not saving_for.has(b.kind) and not (b.kind == "factory" and air_army):
				saving_for[b.kind] = k
			continue
		if t.money - reserve >= main.cost_of(team, k):
			main.queue_unit(team, k, b)
			if saving_for.get(b.kind, "") == k:
				saving_for.erase(b.kind)
		elif b.kind != "barracks" and not (b.kind == "factory" and air_army):
			saving_for[b.kind] = k
	saving = ""
	for kk in saving_for.values():
		saving = kk
	# أبحاث وترقيات عند توفر المال
	if main.time > 180.0 and t.money > 1800.0 + reserve and randf() < 0.12:
		var ups: Array = Data.UPGRADES.keys()
		ups.shuffle()
		for k in ups:
			if main.can_research(team, k):
				main.queue_upgrade(team, k)
				break


## اختيار طائرة: المروحيات الحربية أولاً (تقاتل باستمرار)، والنفاثات بقدر مواقف المطار فقط
func _pick_aircraft(opts: Array) -> String:
	var jets := 0
	for u in main.units:
		if u.team == team and u.alive and u.jet:
			jets += 1
	var bays := t.count("airfield") * 3
	var weights := {"gunship": 5, "heli": 4, "drone": 3, "stealth_drone": 1, "fighter": 2, "bomber": 1}
	var pool: Array = opts.filter(func(o) -> bool: return not (Data.UNITS[o].get("jet", false) and jets >= bays))
	if pool.is_empty():
		return ""
	var total := 0
	for o in pool:
		total += weights.get(o, 1)
	var r := randi() % maxi(total, 1)
	for o in pool:
		r -= weights.get(o, 1)
		if r < 0:
			return o
	return pool[0]


## اختيار مركبة حسب الجيش: الأقوى غالباً، والمضاد للطائرات إذا كثرت طائرات العدو
var saving_for := {}
var air_army := false
var saving := ""


func _pick_vehicle(opts: Array, enemy_air: int) -> String:
	if enemy_air > 2:
		for aa in ["flak_tank", "lightning_aa", "missile_carrier", "jeep", "technical", "quad", "apc"]:
			if aa in opts and randf() < 0.5:
				return aa
	var weights := {"tank": 6, "jeep": 2, "heavy_tank": 5, "flak_tank": 1, "artillery": 2, "mlrs": 2,
		"quad": 2, "technical": 5, "buggy": 3, "old_tank": 6, "apc": 5, "laser_tank": 6, "missile_carrier": 3,
		"tank_destroyer": 6, "lightning_aa": 1, "mountain_tank": 6, "eagle_tank_hunter": 6}
	var total := 0
	for o in opts:
		total += weights.get(o, 1)
	var r := randi() % maxi(total, 1)
	for o in opts:
		r -= weights.get(o, 1)
		if r < 0:
			return o
	return opts[0]


# ------------------------------------------------------------------ المخابئ وناقلات الجند

func _idle_infantry() -> Array:
	var out: Array = []
	for u in main.units:
		if u.team == team and u.is_infantry() and u.state == Unit.IDLE and u.can_attack() and not u.guarding:
			out.append(u)
	return out


## يملأ المخابئ بالمشاة الخاملين القريبين (مع إبقاء مشاة كافين للهجوم)
func _garrison_bunkers() -> void:
	var inf := _idle_infantry()
	if inf.size() < 4:
		return
	for b in main.buildings:
		if b.team != team or b.kind != "bunker" or not b.complete:
			continue
		var coming := 0
		for u in main.units:
			if u.team == team and u.state == Unit.ENTER and u.enter_target == b:
				coming += 1
		var room: int = b.capacity() - b.occupants.size() - coming
		if room <= 0:
			continue
		inf.sort_custom(func(x, y) -> bool: return x.position.distance_squared_to(b.position) < y.position.distance_squared_to(b.position))
		var sent := 0
		for u in inf.duplicate():
			if sent >= room or inf.size() <= 3:
				break
			if u.position.distance_to(b.position) > 50.0:
				break
			u.cmd_enter(b)
			inf.erase(u)
			sent += 1


## ناقلات الجند: تُحمَّل بالمشاة قرب القاعدة، وتُنزلهم عند ملاقاة العدو أو عند تضررها
func _transports() -> void:
	var probe: Dictionary = Data.WEAPONS.rifle
	for apc in main.units:
		if apc.team != team or apc.capacity() <= 0 or not apc.alive:
			continue
		if not apc.passengers.is_empty():
			var near = main.find_enemy(apc.position, team, 12.0, probe)
			if near != null or apc.hp < apc.max_hp * 0.35:
				apc.unload()
			continue
		if apc.state != Unit.IDLE:
			continue
		var inf := _idle_infantry()
		inf = inf.filter(func(u) -> bool: return u.position.distance_to(apc.position) < 30.0)
		if inf.size() < 3:
			continue
		for i in mini(apc.capacity(), inf.size()):
			inf[i].cmd_enter(apc)


# ------------------------------------------------------------------ النفط والمباني المدنية

func _structures() -> void:
	var hq := _hq()
	if hq == null:
		return
	var inf: Array = []
	for u in main.units:
		if u.team == team and u.is_infantry() and u.state == Unit.IDLE and u.can_attack() and not u.guarding:
			inf.append(u)
	if inf.is_empty():
		return
	for s in main.structures:
		if not s.alive:
			continue
		var d: float = s.position.distance_to(hq.position)
		if s.is_oil() and s.team != team and d < 90.0:
			var busy := false
			for u in main.units:
				if u.team == team and u.state == Unit.ENTER and u.enter_target == s:
					busy = true
			if not busy:
				inf[0].cmd_enter(s)
				return
		elif not s.is_oil() and s.team < 0 and s.slots > 0 and d < 55.0 and inf.size() >= 4:
			for i in mini(s.slots, 3):
				inf[i].cmd_enter(s)
			return


# ------------------------------------------------------------------ الجيش

func _army() -> void:
	var hq := _hq()
	if hq == null:
		return
	var army: Array = []
	for u in main.units:
		if u.team == team and u.alive and u.can_attack() and not u.guarding:
			army.append(u)
	var dir := (_enemy_base() - hq.position).normalized()
	var gather := hq.position + dir * 16.0
	for b in main.buildings:
		if b.team == team and b.is_producer() and b.kind != "hq":
			b.rally = gather + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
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
			if u.position.distance_to(threat.position) < 60.0 and (u.state == Unit.IDLE or u.state == Unit.MOVE) and u.can_hit(threat):
				u.cmd_attack(threat)
		return
	var idle_home: Array = []
	var busy := {}
	if Entity.valid(scout):
		busy[scout] = true
	for g in wave.get("groups", []):
		for u in g.units:
			busy[u] = true
	for u in raid.get("units", []):
		busy[u] = true
	_retreat_tick(army, hq)
	for u in retreating:
		busy[u] = true
	for u in army:
		if u.state != Unit.IDLE or busy.has(u):
			continue
		if u.position.distance_to(hq.position) < 40.0:
			idle_home.append(u)
		elif main.time >= next_wave_t:
			var nt = _nearest_enemy_building(u.position)
			if nt:
				u.cmd_move(nt.position, true)
		else:
			# قبل موعد الهجوم: الوحدات البعيدة تعود إلى نقطة التجمع
			u.cmd_move(gather + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6)))
	_scout_tick(army, hq)
	_wave_tick()
	_raid_tick(army, hq, busy)
	# الجيش الجوي لا يهاجم قبل أن يملك غطاءً جوياً (وإلا تُباد مشاته أمام دفاعات العدو)
	var air_ready := true
	if air_army and main.time < 780.0:
		var air_n := 0
		for u in army:
			if u.air:
				air_n += 1
		air_ready = air_n >= 7
	if air_ready and idle_home.size() >= wave_size and main.time >= next_wave_t and wave.is_empty():
		var target = _pick_target(hq.position)
		if target:
			_launch_pincer(idle_home, target, hq.position)
			waves_sent += 1
			wave_size = mini(wave_size + 2, wave_max)
			next_wave_t = main.time + WAVE_GAP[clampi(difficulty, 0, 2)]
			if main.autotest:
				print("AIWAVE team=%d t=%.0f size=%d diff=%d" % [team, main.time, idle_home.size(), difficulty])
			if main.hostile(team, 0):
				main.notify_enemy_wave()


# ------------------------------------------------------------------ الاستطلاع والهجوم المنسّق

var scout: Unit
var scout_t := 60.0
## مواقع دفاعات العدو التي رآها الكشّاف: [موضع، وقت الرؤية]
var intel: Array = []
## الموجة الجارية: {target, groups: [{units, stage}], phase, t0}
var wave := {}


## يرسل وحدة سريعة رخيصة دورياً عبر نقاط حول قاعدة العدو، ويسجّل دفاعاته
func _scout_tick(army: Array, hq: Building) -> void:
	if Entity.valid(scout):
		for b in main.buildings:
			if main.hostile(b.team, team) and b.alive and b.data.has("weapon") \
					and b.position.distance_to(scout.position) < scout.sight + 4.0:
				var known := false
				for it in intel:
					if (it[0] as Vector3).distance_to(b.position) < 2.0:
						it[1] = main.time
						known = true
				if not known:
					intel.append([b.position, main.time])
		if scout.state == Unit.IDLE and scout.path.is_empty():
			scout.cmd_move(hq.position + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6)))
			scout = null
		return
	scout_t -= think_every
	if scout_t > 0.0:
		return
	scout_t = 110.0
	var best: Unit = null
	for u in army:
		if u.state == Unit.IDLE and not u.air and u.position.distance_to(hq.position) < 40.0:
			if best == null or u.speed > best.speed or (u.speed == best.speed and u.cost() < best.cost()):
				best = u
	if best == null:
		return
	scout = best
	var eb := _enemy_base()
	var side := (eb - hq.position).cross(Vector3.UP).normalized()
	var pts := [eb.lerp(hq.position, 0.45) + side * 22.0, eb + side * 18.0, eb - side * 18.0]
	scout.cmd_move(pts[0])
	for i in range(1, pts.size()):
		scout.waypoints.append(pts[i])
	if main.autotest:
		print("AISCOUT team=%d t=%.0f unit=%s" % [team, main.time, scout.kind])


## أفضل هدف: مبنى للعدو يقل حوله عدد الدفاعات المعروفة، ويفضّل الاقتصاد والإنتاج
func _pick_target(from: Vector3):
	var best = null
	var best_score := INF
	for b in main.buildings:
		if not main.hostile(b.team, team) or not b.alive or b.kind in ["wall", "minefield", "demo_trap"]:
			continue
		var score: float = b.position.distance_to(from) * 0.4
		for it in intel:
			if main.time - float(it[1]) < 300.0 and (it[0] as Vector3).distance_to(b.position) < 20.0:
				score += 45.0
		if b.kind in ["refinery", "factory", "power", "barracks", "airfield"]:
			score -= 25.0
		if score < best_score:
			best_score = score
			best = b
	return best if best else _nearest_enemy_building(from)


## هجوم كمّاشة: مجموعتان تتجمّعان عند نقطتين على جانبي الهدف ثم تضربان معاً
func _launch_pincer(units: Array, target, from: Vector3) -> void:
	var to: Vector3 = target.position
	var dir := (to - from).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var groups: Array = [[], []]
	units.shuffle()
	for i in units.size():
		groups[i % 2].append(units[i])
	var w := {"target": target, "phase": "stage", "t0": main.time, "groups": []}
	for gi in 2:
		var sgn := -1.0 if gi == 0 else 1.0
		var stage := to - dir * 24.0 + side * sgn * 20.0
		var c: Vector2i = main.grid.nearest_free(main.grid.to_cell(stage))
		stage = main.grid.to_world(c)
		for u in groups[gi]:
			u.cmd_move(stage + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3)))
		w.groups.append({"units": groups[gi], "stage": stage})
	wave = w
	if main.autotest:
		print("AIPINCER team=%d t=%.0f size=%d target=%s" % [team, main.time, units.size(), target.kind])


func _wave_tick() -> void:
	if wave.is_empty():
		return
	var alive := 0
	for g in wave.groups:
		g.units = (g.units as Array).filter(func(u): return Entity.valid(u))
		alive += g.units.size()
	if alive == 0:
		wave = {}
		return
	if wave.phase == "stage":
		var ready := true
		for g in wave.groups:
			var near := 0
			for u in g.units:
				if u.position.distance_to(g.stage) < 9.0:
					near += 1
			if near < int(ceil(g.units.size() * 0.6)):
				ready = false
		if ready or main.time - float(wave.t0) > 45.0:
			var tgt = wave.target if Entity.valid(wave.target) else _pick_target(_hq().position if _hq() else Vector3.ZERO)
			if tgt == null:
				wave = {}
				return
			for g in wave.groups:
				for u in g.units:
					u.cmd_move(tgt.position + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4)), true)
			wave.phase = "attack"
			wave.t0 = main.time
			if main.autotest:
				print("AISTRIKE team=%d t=%.0f units=%d" % [team, main.time, alive])
	elif main.time - float(wave.t0) > 90.0:
		wave = {}


func _nearest_enemy_building(p: Vector3):
	var best = null
	var bd := INF
	for b in main.buildings:
		if main.hostile(b.team, team) and b.alive:
			var d: float = b.position.distance_squared_to(p)
			if d < bd:
				bd = d
				best = b
	return best


# ------------------------------------------------------------------ الانسحاب للإصلاح

## المركبات المتضررة بشدة: {وحدة: true} تنسحب إلى المصنع (تُصلَح قربه) أو ورشة إصلاح مملوكة
var retreating := {}


func _repair_point(hq: Building) -> Vector3:
	for st in main.structures:
		if st.alive and st.team == team and st.kind == "repair_bay":
			return st.position + Vector3(randf_range(-5, 5), 0, randf_range(-5, 5))
	for b in main.buildings:
		if b.team == team and b.alive and b.kind == "factory" and b.complete:
			var dir: Vector3 = (hq.position - b.position).normalized()
			return b.position + dir * 7.0 + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
	return hq.position + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6))


func _retreat_tick(army: Array, hq: Building) -> void:
	# السهل لا ينسحب (خصم أبسط)
	if difficulty == 0:
		return
	for u in retreating.keys():
		if not Entity.valid(u) or u.hp >= u.max_hp * 0.85:
			retreating.erase(u)
	for u in army:
		if not u.is_vehicle or u.air or retreating.has(u) or u.is_harvester():
			continue
		if u.hp > u.max_hp * 0.3 or u.position.distance_to(hq.position) < 30.0:
			continue
		retreating[u] = true
		for g in wave.get("groups", []):
			(g.units as Array).erase(u)
		(raid.get("units", []) as Array).erase(u)
		u.cmd_move(_repair_point(hq))
		if main.autotest:
			print("AIRETREAT team=%d t=%.0f unit=%s hp=%.0f" % [team, main.time, u.kind, u.hp])


# ------------------------------------------------------------------ الغارات الجانبية

## غارة: مجموعة سريعة صغيرة تلتف من الجانب على حصّادات العدو ومصافيه أثناء انشغاله بالهجوم الرئيسي
var raid := {}
var next_raid_t := 0.0
const RAIDERS := ["jeep", "quad", "buggy", "technical", "eagle_tank_hunter", "heli", "gunship", "drone", "stealth_drone", "wolf"]


func _raid_target(from: Vector3):
	var best = null
	var bd := INF
	for u in main.units:
		if main.hostile(u.team, team) and u.alive and u.is_harvester():
			var d: float = u.position.distance_to(from)
			if d < bd:
				bd = d
				best = u
	if best:
		return best
	for b in main.buildings:
		if main.hostile(b.team, team) and b.alive and b.kind == "refinery":
			var d2: float = b.position.distance_to(from)
			if d2 < bd:
				bd = d2
				best = b
	return best


func _raid_tick(army: Array, hq: Building, busy: Dictionary) -> void:
	if difficulty == 0:
		return
	if not raid.is_empty():
		raid.units = (raid.units as Array).filter(func(u): return Entity.valid(u))
		if raid.units.is_empty() or main.time - float(raid.t0) > 110.0:
			for u in raid.units:
				u.cmd_move(hq.position + Vector3(randf_range(-8, 8), 0, randf_range(-8, 8)))
			raid = {}
			return
		var tgt = raid.target
		if not Entity.valid(tgt):
			tgt = _raid_target(raid.units[0].position)
			raid.target = tgt
			if tgt == null:
				return
			for u in raid.units:
				if u.can_hit(tgt):
					u.cmd_attack(tgt)
			return
		# بعد الالتفاف: الهجوم المباشر على الهدف
		if raid.phase == "flank":
			var near := 0
			for u in raid.units:
				if u.position.distance_to(raid.flank) < 10.0 or u.state == Unit.IDLE:
					near += 1
			if near * 2 >= raid.units.size() or main.time - float(raid.t0) > 40.0:
				raid.phase = "hit"
				for u in raid.units:
					if u.can_hit(tgt):
						u.cmd_attack(tgt)
					else:
						u.cmd_move(tgt.position, true)
		return
	# أول غارة بعد أول موجة، ثم كل 2-3 دقائق
	if waves_sent < 1 or main.time < next_raid_t:
		return
	next_raid_t = main.time + randf_range(130.0, 190.0)
	var pick: Array = []
	for u in army:
		if busy.has(u) or u.state != Unit.IDLE or not u.kind in RAIDERS:
			continue
		if u.position.distance_to(hq.position) < 45.0:
			pick.append(u)
		if pick.size() >= 5:
			break
	if pick.size() < 2:
		return
	var tgt = _raid_target(_enemy_base())
	if tgt == null:
		return
	# نقطة الالتفاف: على الجانب المعاكس للموجة الرئيسية إن وُجدت
	var to: Vector3 = tgt.position
	var dir := (to - hq.position).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var sgn := -1.0 if randf() < 0.5 else 1.0
	if not wave.is_empty() and Entity.valid(wave.target):
		sgn = -signf(side.dot((wave.target.position as Vector3) - to)) if absf(side.dot((wave.target.position as Vector3) - to)) > 1.0 else sgn
	var flank: Vector3 = to - dir * 18.0 + side * sgn * 26.0
	flank = main.grid.to_world(main.grid.nearest_free(main.grid.to_cell(flank)))
	for u in pick:
		u.cmd_move(flank + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3)))
	raid = {"units": pick, "target": tgt, "t0": main.time, "phase": "flank", "flank": flank}
	if main.autotest:
		print("AIRAID team=%d t=%.0f units=%d target=%s" % [team, main.time, pick.size(), tgt.kind])


# ------------------------------------------------------------------ القدرات

## أفضل هدف: أكبر تجمع للعدو (قيمة الوحدات والمباني خلال 10م)
func _best_cluster():
	var best = null
	var best_v := 0.0
	var cand: Array = []
	for list: Array in [main.units, main.buildings]:
		for e in list:
			if main.hostile(e.team, team) and e.alive:
				cand.append(e)
	for e in cand:
		var v := 0.0
		for o in cand:
			if o.position.distance_to(e.position) < 10.0:
				v += o.cost() + (300.0 if o.is_building() else 0.0)
		if v > best_v:
			best_v = v
			best = e
	return best


var silo_ready_since := -1.0


## أثمن تجمع للعدو داخل نصف قطر حول نقطة
func _best_cluster_near(p: Vector3, r: float):
	var best = null
	var best_v := 0.0
	var cand: Array = []
	for list: Array in [main.units, main.buildings]:
		for e in list:
			if main.hostile(e.team, team) and e.alive and e.position.distance_to(p) < r:
				cand.append(e)
	for e in cand:
		var v := 0.0
		for o in cand:
			if o.position.distance_to(e.position) < 10.0:
				v += o.cost() + (300.0 if o.is_building() else 0.0)
		if v > best_v:
			best_v = v
			best = e
	return best if best_v >= 900.0 else null


func _powers() -> void:
	t.auto_choose()
	if t.power_available("supply", main.time) and t.money < 2000.0:
		main.use_power(team, "supply", Vector3.ZERO)
	# القدرات الهجومية: تُستعمل لدعم الموجة عند لحظة الضرب، أو للدفاع إن هوجمت القاعدة
	var focus = null
	if not wave.is_empty() and wave.phase == "attack" and Entity.valid(wave.target):
		focus = _best_cluster_near(wave.target.position, 28.0)
	if focus == null and _hq():
		focus = _best_cluster_near(_hq().position, 40.0)
	for k in t.powers():
		if k == "supply":
			continue
		if not t.power_available(k, main.time):
			continue
		var tgt = focus
		# بلا معركة جارية: نادراً ما تُستعمل على أكبر تجمع للعدو
		if tgt == null and randf() < (0.04 if difficulty > 0 else 0.15):
			tgt = _best_cluster()
		if tgt:
			main.use_power(team, k, tgt.position)
			if main.autotest:
				print("AIPOWER team=%d t=%.0f power=%s" % [team, main.time, k])
			break
	for b in main.buildings:
		if b.team == team and b.kind == "silo" and b.silo_ready():
			# السلاح الخارق: يُطلق مع ضربة الموجة على أثمن تجمع قرب هدفها، أو بعد انتظار 90 ثانية
			if silo_ready_since < 0.0:
				silo_ready_since = main.time
			if difficulty > 0 and not wave.is_empty() and wave.phase == "attack" and Entity.valid(wave.target):
				var wt = _best_cluster_near(wave.target.position, 30.0)
				if wt:
					main.launch_silo(team, b, wt.position)
					silo_ready_since = -1.0
					continue
			if difficulty > 0 and main.time - silo_ready_since < 90.0:
				continue
			silo_ready_since = -1.0
			var tgt = null
			for e in main.buildings:
				if main.hostile(e.team, team) and e.alive and (e.kind == "hq" or e.kind == "factory"):
					tgt = e
					break
			if tgt == null:
				tgt = _best_cluster()
			if tgt:
				main.launch_silo(team, b, tgt.position)
