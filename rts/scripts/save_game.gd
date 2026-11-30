class_name SaveGame
extends RefCounted
## حفظ المعركة ومتابعتها: يحفظ حالة الفرق والمباني والوحدات والموارد والضباب في ملف،
## ويعيد بناءها فوق خريطة مولَّدة من جديد بنفس البذرة.

const PATH := "user://battle.save"
const VERSION := 1


static func exists() -> bool:
	return FileAccess.file_exists(PATH)


static func delete() -> void:
	if exists():
		DirAccess.remove_absolute(PATH)


static func read() -> Dictionary:
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return {}
	var d = f.get_var()
	return d if d is Dictionary and d.get("v", 0) == VERSION else {}


static func write(main: Node) -> bool:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_var(capture(main))
	return true


# ------------------------------------------------------------------ الالتقاط

static func _unit(u: Unit) -> Dictionary:
	var d := {"k": u.kind, "t": u.team, "x": u.position.x, "z": u.position.z, "h": u.heading,
		"hp": u.hp, "mhp": u.max_hp, "r": u.rank, "xp": u.xp, "c": u.cargo}
	if not u.passengers.is_empty():
		d.pass = u.passengers.filter(func(p) -> bool: return is_instance_valid(p)).map(func(p) -> Dictionary: return _unit(p))
	return d


static func capture(main: Node) -> Dictionary:
	var now: float = main.time
	var teams: Array = []
	for t: Team in main.teams:
		var pr := {}
		for k in t.power_ready:
			pr[k] = maxf(0.0, t.power_ready[k] - now)
		teams.append({"f": t.faction, "a": t.alliance, "m": t.money, "cp": t.cmd_points, "up": t.upgrades.keys(),
			"ch": t.chosen, "st": t.stance, "pr": pr, "def": t.defeated, "hv": t.harvested, "ub": t.units_built,
			"ul": t.units_lost, "k": t.kills, "bl": t.buildings_lost,
			"tp": t.tunnel_pool.filter(func(u) -> bool: return is_instance_valid(u)).map(func(u) -> Dictionary: return _unit(u))})
	var blds: Array = []
	for b: Building in main.buildings:
		if not b.alive:
			continue
		blds.append({"k": b.kind, "t": b.team, "ox": b.origin.x, "oy": b.origin.y, "hp": b.hp, "mhp": b.max_hp,
			"c": b.complete, "p": b.progress, "q": b.queue.duplicate(), "qp": b.qprog, "ch": b.charge,
			"rx": b.rally.x, "rz": b.rally.z,
			"occ": b.occupants.filter(func(u) -> bool: return is_instance_valid(u)).map(func(u) -> Dictionary: return _unit(u))})
	var units: Array = []
	for u: Unit in main.units:
		if u.alive:
			units.append(_unit(u))
	var structs: Array = []
	for s: Structure in main.structures:
		structs.append({"t": s.team, "hp": s.hp, "occ": s.occupants.filter(func(u) -> bool: return is_instance_valid(u)).map(
			func(u) -> Dictionary: return _unit(u))})
	return {"v": VERSION, "map": main.map_index, "tm": main.team_mode, "dif": main.difficulty, "time": now,
		"teams": teams, "b": blds, "u": units, "s": structs, "ore": main.grid.ore, "fog": main.fog.explored}


# ------------------------------------------------------------------ الاستعادة

static func _make_unit(main: Node, d: Dictionary) -> Unit:
	var u: Unit = main.spawn_at(int(d.t), d.k, Vector3(d.x, 0, d.z))
	main.teams[int(d.t)].units_built -= 1
	u.heading = d.h
	u.rank = int(d.r)
	u.xp = d.xp
	u.max_hp = d.mhp
	u.hp = d.hp
	u.cargo = d.c
	for pd in d.get("pass", []):
		u.load_unit(_make_unit(main, pd))
	return u


## يُستدعى بعد توليد الخريطة وقبل بدء المعركة
static func restore(main: Node, d: Dictionary) -> void:
	main.loading = true
	# إزالة البداية الافتراضية
	for u in main.units.duplicate():
		main.units.erase(u)
		u.queue_free()
	for b in main.buildings.duplicate():
		main._remove_building(b)
	main.time = d.time
	for i in mini(main.teams.size(), d.teams.size()):
		var t: Team = main.teams[i]
		var td: Dictionary = d.teams[i]
		t.faction = td.f
		t.alliance = td.a
		t.money = td.m
		t.cmd_points = td.cp
		t.upgrades = {}
		for k in td.up:
			t.upgrades[k] = true
		t.chosen = td.ch
		t.stance = td.st
		for k in td.pr:
			t.power_ready[k] = main.time + float(td.pr[k])
		t.defeated = td.def
		t.harvested = td.hv
		t.units_built = td.ub
		t.units_lost = td.ul
		t.kills = td.k
		t.buildings_lost = td.bl
	for bd in d.b:
		var b: Building = main.place_site(int(bd.t), bd.k, Vector2i(bd.ox, bd.oy))
		if bd.c:
			b.finish_instantly()
		else:
			b.progress = bd.p
			b._apply_progress()
		b.max_hp = bd.mhp
		b.hp = bd.hp
		b.queue = bd.q
		b.qprog = bd.qp
		b.charge = bd.ch
		b.rally = Vector3(bd.rx, 0, bd.rz)
		for ud in bd.occ:
			b.enter(_make_unit(main, ud))
	for ud in d.u:
		var u := _make_unit(main, ud)
		if u.is_harvester():
			u.auto_gather()
	for i in mini(main.structures.size(), d.s.size()):
		var s: Structure = main.structures[i]
		var sd: Dictionary = d.s[i]
		if int(sd.t) >= 0:
			if s.is_oil():
				s.team = int(sd.t)
				s._update_flag()
			else:
				for ud in sd.occ:
					s.enter(_make_unit(main, ud))
	for i in mini(main.teams.size(), d.teams.size()):
		var t: Team = main.teams[i]
		var tunnel = null
		for b in main.buildings:
			if b.team == i and b.kind == "tunnel" and b.complete:
				tunnel = b
		for ud in d.teams[i].tp:
			if tunnel:
				tunnel.enter(_make_unit(main, ud))
	# الموارد والضباب
	var ore: PackedFloat32Array = d.ore
	if ore.size() == main.grid.ore.size():
		for i in ore.size():
			if main.grid.ore[i] != ore[i]:
				main.grid.ore[i] = ore[i]
				main.ore_dirty[i] = true
		main._flush_ore()
	var fe: PackedByteArray = d.fog
	if fe.size() == main.fog.explored.size():
		main.fog.explored = fe
	# الكاميرا على مركز قيادة اللاعب
	for b in main.buildings:
		if b.team == 0 and b.kind == "hq":
			main.input_ctrl.center_on(b.position + Vector3(8, 0, -6))
			break
	main.loading = false
