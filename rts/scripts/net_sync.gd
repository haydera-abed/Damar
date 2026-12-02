class_name NetSync
extends RefCounted
## مزامنة المعركة الجماعية:
## المضيف: يبني لقطة الحالة لكل عميل، وينفذ أوامر العملاء على جيوشهم.
## العميل: يطبق اللقطات (ينشئ/يحدّث/يخفي الوحدات والمباني)، ويعيد تشغيل أحداث المؤثرات.
## أرقام الفرق في الشبكة دائماً «حقيقية»، والعميل يحولها لأرقامه المحلية بـ Net.swap.

const US := 13      # قيم كل وحدة في اللقطة
const BS := 15      # قيم كل مبنى
const TEAM_SKIP := ["id", "faction", "alliance", "tunnel_pool"]

var g                       # Game
var ukinds: Array
var bkinds: Array
var _team_props: Array = []


func _init(game) -> void:
	g = game
	ukinds = Data.UNITS.keys()
	bkinds = Data.BUILDINGS.keys()
	for p in Team.new(0).get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and not p.name in TEAM_SKIP:
			_team_props.append(p.name)


# ------------------------------------------------------------------ المضيف

func snapshot(for_team: int, with_teams: bool) -> Dictionary:
	var u := PackedFloat32Array()
	for e in g.units:
		if not e.alive:
			continue
		u.append_array([e.nid, ukinds.find(e.kind), e.team, e.position.x, e.position.y, e.position.z, e.heading,
			e.turret.rotation.y if e.turret else 0.0, e.hp, e.max_hp, e.rank, e.stun_t,
			1.0 if e.state == Unit.ATTACK else 0.0])
	var b := PackedFloat32Array()
	var queues := {}
	for e in g.buildings:
		if not e.alive:
			continue
		b.append_array([e.nid, bkinds.find(e.kind), e.team, e.origin.x, e.origin.y, e.hp, e.max_hp, e.progress,
			1.0 if e.complete else 0.0, e.turret.rotation.y if e.turret else 0.0, e.rally.x, e.rally.z,
			e.occupants.size(), e.charge, 1.0 if Entity.valid(e.target) else 0.0])
		if e.team == for_team and (not e.queue.is_empty() or e.is_producer()):
			queues[int(e.nid)] = [e.queue.duplicate(), e.qprog]
	var s := PackedInt32Array()
	for st in g.structures:
		s.append(st.team)
		s.append(st.occupants.size())
	var d := {"time": g.time, "u": u, "b": b, "q": queues, "s": s}
	if with_teams:
		var ts: Array = []
		for t in g.teams:
			var td := {}
			for k in _team_props:
				td[k] = t.get(k)
			ts.append(td)
		d.t = ts
	return d


## تنفيذ أمر عميل على جيشه (team رقم حقيقي = رقم محلي عند المضيف)
func exec(team: int, c: Dictionary) -> void:
	var f: String = c.get("f", "")
	var a: Array = c.get("a", [])
	match f:
		"unit":
			var u = g.by_nid.get(int(a[0]))
			if not (u is Unit) or not u.alive or u.team != team:
				return
			var m: String = a[1]
			var args: Array = decode(a[2], false)
			if m in ["cmd_move", "cmd_attack", "cmd_gather", "cmd_build", "cmd_enter", "cmd_stop", "cmd_guard"]:
				u.guarding = false
				u.waypoints.clear()
			if m in ["cmd_move", "cmd_attack", "cmd_gather", "cmd_build", "cmd_enter", "cmd_stop", "cmd_guard", "add_waypoint", "unload"]:
				u.net_remote = true
				u.callv(m, args)
				u.net_remote = false
		"bld":
			var b = g.by_nid.get(int(a[0]))
			if b == null or not is_instance_valid(b) or not b.alive:
				return
			if b.team != team:
				return
			var m2: String = a[1]
			var args2: Array = decode(a[2], false)
			match m2:
				"rally":
					b.rally = args2[0]
				"eject", "tunnel_exit":
					b.callv(m2, args2)
				"sell":
					g.sell_building(team, b)
		"main":
			var m3: String = a[0]
			var args3: Array = decode(a[1], false)
			if m3 in ["queue_unit", "cancel_unit", "queue_upgrade", "use_power", "order_build", "launch_silo"]:
				args3.push_front(team)
				g.net_remote = true
				g.callv(m3, args3)
				g.net_remote = false
		"choose":
			g.teams[team].choose(String(a[0]))
		"stance":
			g.teams[team].stance = String(a[0])


# ------------------------------------------------------------------ العميل

var _last := {}     # nid -> آخر وقت ظهر في لقطة


func apply(d: Dictionary) -> void:
	g.time = float(d.time)
	var now := Time.get_ticks_msec()
	var u: PackedFloat32Array = d.u
	for i in range(0, u.size(), US):
		var nid := int(u[i])
		var e = g.by_nid.get(nid)
		if e == null or not is_instance_valid(e):
			var kind: String = ukinds[int(u[i + 1])]
			e = g.net_spawn_unit(nid, kind, Net.swap(int(u[i + 2])), Vector3(u[i + 3], u[i + 4], u[i + 5]))
		e.net_pos = Vector3(u[i + 3], u[i + 4], u[i + 5])
		e.net_heading = u[i + 6]
		e.net_tyaw = u[i + 7]
		var nh := u[i + 8]
		if nh < e.hp - 0.5:
			e.last_damaged = g.time
		e.hp = nh
		e.max_hp = u[i + 9]
		if int(u[i + 10]) != e.rank:
			e.rank = int(u[i + 10])
		e.stun_t = u[i + 11]
		e.net_firing = u[i + 12] > 0.5
		e.net_seen = true
		_last[nid] = now
	var b: PackedFloat32Array = d.b
	var qd: Dictionary = d.q
	for i in range(0, b.size(), BS):
		var nid := int(b[i])
		var e = g.by_nid.get(nid)
		if e == null or not is_instance_valid(e):
			var kind: String = bkinds[int(b[i + 1])]
			e = g.net_place_building(nid, kind, Net.swap(int(b[i + 2])), Vector2i(int(b[i + 3]), int(b[i + 4])))
		var nh := b[i + 5]
		if nh < e.hp - 0.5:
			e.last_damaged = g.time
		e.hp = nh
		e.max_hp = b[i + 6]
		if not e.complete:
			e.progress = b[i + 7]
			e._apply_progress()
			if b[i + 8] > 0.5:
				e._complete()
		e.net_tyaw = b[i + 9]
		e.rally = Vector3(b[i + 10], 0, b[i + 11])
		e.net_occ = int(b[i + 12])
		e.charge = b[i + 13]
		e.net_firing = b[i + 14] > 0.5
		if qd.has(nid):
			e.queue = qd[nid][0]
			e.qprog = float(qd[nid][1])
		elif e.team == 0:
			e.queue = []
		_last[nid] = now
	var s: PackedInt32Array = d.s
	for i in range(0, mini(s.size() / 2, g.structures.size())):
		var st = g.structures[i]
		var nt := Net.swap(s[i * 2])
		if nt != st.team:
			st.team = nt
			st._update_flag()
		st.net_occ = s[i * 2 + 1]
	if d.has("t"):
		var ts: Array = d.t
		for ri in ts.size():
			var li := Net.swap(ri)
			if li >= g.teams.size():
				continue
			var t = g.teams[li]
			for k in ts[ri]:
				t.set(k, ts[ri][k])
	# الوحدات الغائبة عن اللقطة (داخل ناقلة أو مبنى) تُخفى، والمحذوفة نهائياً تأتي بحدث rm
	for e in g.units:
		e.net_hidden = now - int(_last.get(e.nid, now)) > 400


## أحداث المؤثرات من المضيف
func event(name: String, args: Array) -> void:
	if name == "rm":
		var e = g.by_nid.get(int(args[0]))
		if e != null and is_instance_valid(e):
			g.net_remove(e)
		return
	if name == "ore":
		var c := Vector2i(int(args[0]), int(args[1]))
		if g.grid.in_bounds(c):
			g.grid.ore[g.grid.idx(c)] = float(args[2])
			g.on_ore_changed(c)
		return
	var dec := decode(args, true)
	if name in ["wreck", "corpse", "building_destroyed"] and (dec.is_empty() or dec[0] == null):
		return
	for v in dec:
		if v is Object and not is_instance_valid(v):
			return
	g.fx.net_replay = true
	g.fx.callv(name, dec)
	g.fx.net_replay = false


# ------------------------------------------------------------------ الترميز

## الكيانات تُرسل برقمها، والفرق تُرسل بعلامة حتى يحوّلها العميل
static func encode(args: Array) -> Array:
	var out: Array = []
	for v in args:
		if v is Entity:
			out.append({"e": v.nid})
		elif v is Object:
			out.append(null)
		elif v is Array:
			out.append(encode(v))
		else:
			out.append(v)
	return out


func decode(args: Array, swap_teams: bool) -> Array:
	var out: Array = []
	for v in args:
		if v is Dictionary and v.has("e"):
			var e = g.by_nid.get(int(v.e))
			out.append(e if e != null and is_instance_valid(e) else null)
		elif v is Dictionary and v.has("team"):
			out.append(Net.swap(int(v.team)) if swap_teams else int(v.team))
		else:
			out.append(v)
	return out
