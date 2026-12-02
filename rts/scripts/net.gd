extends Node
## اللعب الجماعي عبر شبكة الواي فاي المحلية (يُحمَّل تلقائياً باسم Net).
## الهاتف المضيف يشغّل المعركة كاملة (المحاكاة، الذكاء الآلي، الضرر) ويرسل لقطة للحالة 10 مرات في الثانية،
## والهواتف الأخرى تعرض اللقطات وترسل أوامر لاعبيها فقط إلى المضيف.
## كل جهاز يرى فريقه رقم 0 محلياً (تبديل الأرقام swap) حتى تعمل الواجهة كما في اللعب الفردي.

signal lobby_changed
signal found_changed
signal status(text: String)

const PORT := 7777
const DISC_PORT := 7778
const SNAP_HZ := 10.0
enum { OFF, HOST, CLIENT }

var mode := OFF
var peer: ENetMultiplayerPeer
var my_name := "لاعب"
var my_faction := 0
## اللاعبون في الغرفة: [{id, name, faction}] (المضيف أولاً)
var lobby: Array = []
## إعدادات الغرفة (يحددها المضيف)
var opts := {"map": 0, "teams": false, "ai": true, "difficulty": 1}
## إعداد المعركة الجارية (يبقى بعد إعادة تحميل المشهد)
var setup := {}
var my_team := 0          # رقم فريقي الحقيقي (عند المضيف)
var in_match := false
var game: Node            # Game الحالية

var found := {}           # ip -> {name, map, n, t}
var _disc: PacketPeerUDP
var _beacon: PacketPeerUDP
var _beacon_t := 0.0
var _snap_t := 0.0
var _team_t := 0.0
var _outbox: Array = []   # أحداث المؤثرات للعملاء (يرسلها المضيف)
var _peer_team := {}      # peer id -> الفريق الحقيقي


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(func() -> void:
		status.emit("متصل — بانتظار المضيف")
		_rpc_host("hello", {"name": my_name, "faction": my_faction}))
	multiplayer.connection_failed.connect(func() -> void:
		status.emit("فشل الاتصال")
		leave())
	multiplayer.server_disconnected.connect(_on_server_lost)
	# اختبار آلي: نسختان على نفس الجهاز (--net-host-test و --net-join-test=IP)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--net-test-time="):
			test_len = float(arg.split("=")[1])
		elif arg.begins_with("--net-test-map="):
			opts.map = int(arg.split("=")[1])
			opts.ai = true
			opts.difficulty = 2
		if arg == "--net-host-test":
			test_mode = "host"
			if not arg in ["--net-test-map"]:
				pass
			host_room.call_deferred("مضيف", 1)
			lobby_changed.connect(func() -> void:
				if lobby.size() >= 2 and not in_match:
					start_match.call_deferred())
		elif arg.begins_with("--net-join-test="):
			test_mode = "client"
			join.call_deferred(arg.split("=")[1], "ضيف", 4)


var test_mode := ""
var test_len := 0.0
var ev_count := 0
var _test_t := 0.0
var _test_step := 0
var _test_unit_nid := 0
var _test_from := Vector3.ZERO


func _test_tick(delta: float) -> void:
	if not in_match or game == null or not game.running:
		return
	_test_t += delta
	var g = game
	if test_mode == "client":
		if _test_step == 0 and _test_t > 6.0:
			_test_step = 1
			var own := 0
			var other := 0
			for u in g.units:
				if u.team == 0:
					own += 1
				else:
					other += 1
			print("NETTEST client units own=%d other=%d buildings=%d money=%d faction=%s" % [own, other, g.buildings.size(), int(g.teams[0].money), Data.FACTIONS[g.teams[0].faction].name])
			for u in g.units:
				if u.team == 0 and not u.is_dozer() and not u.is_harvester():
					_test_unit_nid = u.nid
					_test_from = u.position
					g.select([u])
					g._command(u.position + Vector3(14, 0, 10), null)
					print("NETTEST client ordered move nid=%d from=%s" % [u.nid, u.position])
					break
			var hq = null
			for b in g.buildings:
				if b.team == 0 and b.kind == "hq":
					hq = b
			if hq:
				g.queue_unit(0, "dozer", hq)
				print("NETTEST client queued dozer")
		elif _test_step == 1 and test_len > 0.0 and _test_t > test_len:
			_test_step = 2
			var by := {}
			for x in g.units:
				by[x.team] = by.get(x.team, 0) + 1
			print("NETTEST client LONG units_by_team=%s buildings=%d events=%d kills=%d lost=%d defeated0=%s" % [by, g.buildings.size(), ev_count, g.teams[0].kills, g.teams[0].units_lost, g.teams[0].defeated])
			if "--net-shot" in OS.get_cmdline_user_args():
				g.fog.reveal_all = true
				for x in g.units:
					if x.team != 0 and x.visible == false:
						pass
				await get_tree().create_timer(0.5).timeout
				var img := get_viewport().get_texture().get_image()
				img.save_png(OS.get_cmdline_user_args()[OS.get_cmdline_user_args().find("--net-shot") + 1])
			get_tree().quit(0)
		elif _test_step == 1 and test_len <= 0.0 and _test_t > 22.0:
			_test_step = 2
			var u = g.by_nid.get(_test_unit_nid)
			var dozers := 0
			for x in g.units:
				if x.team == 0 and x.is_dozer():
					dozers += 1
			print("NETTEST client moved=%.1f dozers=%d money=%d fx_temps=%d" % [u.position.distance_to(_test_from) if u else -1.0, dozers, int(g.teams[0].money), g.fx.temps.size()])
			get_tree().quit(0)
	elif test_mode == "host":
		if _test_step == 0 and _test_t > 21.0:
			_test_step = 1
			var by_team := {}
			for u in g.units:
				by_team[u.team] = by_team.get(u.team, 0) + 1
			print("NETTEST host units_by_team=%s money1=%d" % [by_team, int(g.teams[1].money)])
		elif _test_step == 1 and _test_t > (test_len + 60.0 if test_len > 0.0 else 26.0):
			get_tree().quit(0)


func is_host() -> bool:
	return mode == HOST


func is_client() -> bool:
	return mode == CLIENT


func active() -> bool:
	return mode != OFF and in_match


## تبديل رقم الفريق بين الحقيقي والمحلي (الدالة عكس نفسها)
func swap(t: int) -> int:
	if t < 0 or mode != CLIENT:
		return t
	if t == my_team:
		return 0
	if t == 0:
		return my_team
	return t


# ------------------------------------------------------------------ الغرفة

func host_room(pname: String, faction: int) -> bool:
	leave()
	my_name = pname
	my_faction = faction
	peer = ENetMultiplayerPeer.new()
	if peer.create_server(PORT, 3) != OK:
		status.emit("تعذر إنشاء الغرفة")
		return false
	multiplayer.multiplayer_peer = peer
	mode = HOST
	lobby = [{"id": 1, "name": pname, "faction": faction}]
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	_beacon.set_dest_address("255.255.255.255", DISC_PORT)
	status.emit("الغرفة مفتوحة — عنوانك: " + local_ip())
	lobby_changed.emit()
	return true


func join(ip: String, pname: String, faction: int) -> bool:
	leave_lobby_only()
	my_name = pname
	my_faction = faction
	peer = ENetMultiplayerPeer.new()
	if peer.create_client(ip, PORT) != OK:
		status.emit("عنوان غير صالح")
		return false
	multiplayer.multiplayer_peer = peer
	mode = CLIENT
	status.emit("جارٍ الاتصال بـ " + ip)
	return true


func leave_lobby_only() -> void:
	if peer:
		peer.close()
	peer = null
	multiplayer.multiplayer_peer = null
	mode = OFF
	lobby.clear()
	_beacon = null


func leave() -> void:
	leave_lobby_only()
	in_match = false
	setup = {}
	stop_search()


func local_ip() -> String:
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			return a
	return "127.0.0.1"


func start_search() -> void:
	stop_search()
	found.clear()
	_disc = PacketPeerUDP.new()
	if _disc.bind(DISC_PORT) != OK:
		_disc = null
		status.emit("تعذر البحث التلقائي — أدخل العنوان يدوياً")


func stop_search() -> void:
	if _disc:
		_disc.close()
	_disc = null


func set_faction(f: int) -> void:
	my_faction = f
	if mode == HOST:
		lobby[0].faction = f
		_broadcast_lobby()
	elif mode == CLIENT:
		_rpc_host("hello", {"name": my_name, "faction": f})


func set_opts(o: Dictionary) -> void:
	opts.merge(o, true)
	_broadcast_lobby()


func _on_peer_connected(id: int) -> void:
	if mode == HOST and (in_match or lobby.size() >= 4):
		peer.disconnect_peer(id)


func _on_peer_disconnected(id: int) -> void:
	if mode != HOST:
		return
	for i in lobby.size():
		if lobby[i].id == id:
			lobby.remove_at(i)
			break
	_broadcast_lobby()
	if in_match and _peer_team.has(id) and game:
		# اللاعب خرج: يتولى الكمبيوتر جيشه
		var t: int = _peer_team[id]
		_peer_team.erase(id)
		game.net_player_left(t)


func _on_server_lost() -> void:
	var was := in_match
	leave()
	status.emit("انقطع الاتصال بالمضيف")
	if was and game:
		game.net_host_lost()


func _broadcast_lobby() -> void:
	if mode != HOST:
		return
	lobby_changed.emit()
	for p in lobby:
		if p.id != 1:
			_send(p.id, "lobby", {"lobby": lobby, "opts": opts})


## يبدأ المعركة: الفرق، الجيوش، التحالفات، ومن يديره الكمبيوتر
func start_match() -> void:
	if mode != HOST or lobby.size() < 2:
		return
	var md: Dictionary = Maps.LIST[int(opts.map)]
	var teams_mode: bool = opts.teams and md.players == 4
	var humans := lobby.size()
	var n: int = md.players if opts.ai else maxi(2, humans)
	n = clampi(maxi(n, humans), 2, md.players)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var factions: Array = []
	var alliances: Array = []
	var ai: Array = []
	var owners: Array = []
	for i in n:
		alliances.append((i % 2) if teams_mode else i)
		if i < humans:
			factions.append(int(lobby[i].faction))
			owners.append(lobby[i].id)
		else:
			factions.append(rng.randi() % Data.FACTIONS.size())
			owners.append(0)
			ai.append(i)
	var s := {"map": int(opts.map), "teams": teams_mode, "difficulty": int(opts.difficulty), "n": n,
		"factions": factions, "alliances": alliances, "ai": ai, "owners": owners}
	_peer_team.clear()
	for i in humans:
		var pid: int = lobby[i].id
		if pid != 1:
			_peer_team[pid] = i
			var cs: Dictionary = s.duplicate(true)
			cs.my_team = i
			_send(pid, "start", cs)
	s.my_team = 0
	_begin(s)


func _begin(s: Dictionary) -> void:
	setup = s
	my_team = int(s.my_team)
	in_match = true
	_beacon = null
	stop_search()
	Game.saved_map = int(s.map)
	Game.saved_difficulty = int(s.difficulty)
	Game.campaign_mission = -1
	Game.skip_menu = true
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()


# ------------------------------------------------------------------ الرسائل

@rpc("any_peer", "call_remote", "reliable")
func _msg(kind: String, data: Dictionary) -> void:
	var from := multiplayer.get_remote_sender_id()
	match kind:
		"hello":
			if mode != HOST:
				return
			var known := false
			for p in lobby:
				if p.id == from:
					p.name = String(data.get("name", "لاعب"))
					p.faction = int(data.get("faction", 0))
					known = true
			if not known and not in_match and lobby.size() < 4:
				lobby.append({"id": from, "name": String(data.get("name", "لاعب")), "faction": int(data.get("faction", 0))})
			_broadcast_lobby()
		"lobby":
			lobby = data.lobby
			opts = data.opts
			lobby_changed.emit()
		"start":
			if mode == CLIENT:
				_begin(data)
		"cmd":
			if mode == HOST and in_match and game and _peer_team.has(from):
				game.net_exec(int(_peer_team[from]), data)
		"ev":
			if mode == CLIENT and game:
				for e in data.list:
					ev_count += 1
					game.net_event(e[0], e[1])
		"over":
			if mode == CLIENT and game:
				game.net_over(int(data.alliance))


@rpc("authority", "call_remote", "unreliable_ordered")
func _snap(data: Dictionary) -> void:
	if mode == CLIENT and game and in_match:
		game.net_apply(data)


func _send(pid: int, kind: String, data: Dictionary) -> void:
	_msg.rpc_id(pid, kind, data)


func _rpc_host(kind: String, data: Dictionary) -> void:
	if mode == CLIENT and multiplayer.multiplayer_peer:
		_msg.rpc_id(1, kind, data)


## العميل: يرسل أمراً للمضيف
func send_cmd(data: Dictionary) -> void:
	_rpc_host("cmd", data)


## المضيف: يسجل حدث مؤثرات ليُرسل لكل العملاء
func emit_event(name: String, args: Array) -> void:
	if mode == HOST and in_match and not _peer_team.is_empty():
		_outbox.append([name, args])


func send_over(alliance: int) -> void:
	for pid in _peer_team:
		_send(pid, "over", {"alliance": alliance})


func _process(delta: float) -> void:
	if test_mode != "":
		_test_tick(delta)
	# إعلان الغرفة على الشبكة المحلية
	if mode == HOST and not in_match and _beacon:
		_beacon_t -= delta
		if _beacon_t <= 0.0:
			_beacon_t = 1.0
			var md: Dictionary = Maps.LIST[int(opts.map)]
			var msg := JSON.stringify({"g": "damar", "name": my_name, "map": md.name, "n": lobby.size(), "max": md.players})
			_beacon.put_packet(msg.to_utf8_buffer())
	if _disc:
		while _disc.get_available_packet_count() > 0:
			var pkt := _disc.get_packet()
			var ip := _disc.get_packet_ip()
			var d = JSON.parse_string(pkt.get_string_from_utf8())
			if d is Dictionary and d.get("g", "") == "damar":
				d.t = Time.get_ticks_msec()
				var fresh: bool = not found.has(ip)
				found[ip] = d
				if fresh:
					found_changed.emit()
		for ip in found.keys():
			if Time.get_ticks_msec() - int(found[ip].t) > 4000:
				found.erase(ip)
				found_changed.emit()
	# المضيف أثناء المعركة: لقطات وأحداث
	if mode == HOST and in_match and game and game.running and not _peer_team.is_empty():
		if not _outbox.is_empty():
			var batch := _outbox
			_outbox = []
			for pid in _peer_team:
				_send(pid, "ev", {"list": batch})
		_snap_t -= delta
		_team_t -= delta
		if _snap_t <= 0.0:
			_snap_t = 1.0 / SNAP_HZ
			var with_teams := _team_t <= 0.0
			if with_teams:
				_team_t = 0.5
			for pid in _peer_team:
				_snap.rpc_id(pid, game.net_snapshot(int(_peer_team[pid]), with_teams))
