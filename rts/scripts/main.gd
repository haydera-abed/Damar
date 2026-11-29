class_name Game
extends Node3D
## قلب اللعبة: يولّد الخريطة، يدير الفرق والوحدات والمباني والإنتاج والتحديد والأوامر.

static var saved_difficulty := 1
static var skip_menu := false

const C := Data.CELL

var difficulty := 1
var grid: MapGrid
var teams: Array[Team] = []
var units: Array = []
var buildings: Array = []
var selection: Array = []
var time := 0.0
var running := false
var game_over := false
var fx: Fx
var fog: Fog
var ais: Array[AI] = []
var hud: Hud
var input_ctrl: InputCtrl
var camera: Camera3D
var world: Node3D
var ore_mm: MultiMesh
var ore_inst := {}          # فهرس الخلية -> [فهارس البلورات]
var ore_xf := {}            # فهرس البلورة -> التحويل الأصلي
var ore_dirty := {}
var buckets := {}
var placing := ""
var ghost: MeshInstance3D
var ghost_cell := Vector2i(-1, -1)
var ghost_ok_mat: StandardMaterial3D
var ghost_bad_mat: StandardMaterial3D
var fog_t := 0.0
var fog_mats: Array[ShaderMaterial] = []
var autotest := false
var autotest_limit := 1500.0
var report_t := 0.0
var attack_msg_t := -100.0
var base_cells := [Vector2i(12, 82), Vector2i(84, 14)]
var shot_path := ""
var shot_time := 0.0
var shot_menu := false
var shot_done := false


func _ready() -> void:
	difficulty = saved_difficulty
	autotest = "--autotest" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autotest-time="):
			autotest_limit = float(a.split("=")[1])
		elif a.begins_with("--shot="):
			shot_path = a.split("=")[1]
		elif a.begins_with("--shot-time="):
			shot_time = float(a.split("=")[1])
		elif a == "--shot-menu":
			shot_menu = true
	_build_environment()
	grid = MapGrid.new(Data.MAP_W, Data.MAP_H, C)
	fog = Fog.new(Data.MAP_W, Data.MAP_H)
	world = Node3D.new()
	add_child(world)
	fx = Fx.new()
	fx.main = self
	add_child(fx)
	_generate_map()
	for i in 2:
		teams.append(Team.new(i))
	_spawn_start(0)
	_spawn_start(1)
	ghost_ok_mat = Models.mat(Color(0.3, 1.0, 0.4, 0.45), 1.0, 0.0, 0.0, true)
	ghost_bad_mat = Models.mat(Color(1.0, 0.25, 0.2, 0.45), 1.0, 0.0, 0.0, true)
	ghost = MeshInstance3D.new()
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.visible = false
	add_child(ghost)
	input_ctrl = InputCtrl.new()
	add_child(input_ctrl)
	input_ctrl.setup(self, camera)
	input_ctrl.center_on(grid.to_world(base_cells[0]) + Vector3(6, 0, -6))
	hud = Hud.new()
	hud.main = self
	add_child(hud)
	fog.update(self, 0)
	_apply_visibility()
	if shot_path != "":
		if shot_menu:
			hud.show_menu(true)
			_take_shot.call_deferred()
			return
		autotest = true
		autotest_limit = 1e9
		Engine.time_scale = 5.0
		start_game()
	elif autotest:
		fog.reveal_all = true
		Engine.time_scale = 6.0
		start_game()
	elif skip_menu:
		start_game()
	else:
		hud.show_menu(true)
		fog.reveal_all = true
		fog.update(self, 0)
		fog.reveal_all = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and running and not game_over:
		toggle_pause()


# ------------------------------------------------------------------ البيئة والخريطة

func _build_environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.5, 0.78)
	sm.sky_horizon_color = Color(0.78, 0.74, 0.66)
	sm.ground_horizon_color = Color(0.6, 0.55, 0.45)
	sm.ground_bottom_color = Color(0.3, 0.27, 0.22)
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.45
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 0.9
	e.glow_enabled = true
	e.glow_intensity = 0.6
	e.glow_bloom = 0.05
	e.fog_enabled = false
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 38, 0)
	sun.light_energy = 1.05
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)
	camera = Camera3D.new()
	camera.fov = 42.0
	camera.far = 400.0
	add_child(camera)


func _fog_mat(c: Color, emit := 0.0, rough := 0.85, metal := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/fog_obj.gdshader")
	m.set_shader_parameter("fog_tex", fog.tex)
	m.set_shader_parameter("map_size", Vector2(Data.MAP_W, Data.MAP_H) * C)
	m.set_shader_parameter("base_color", c)
	m.set_shader_parameter("emission_strength", emit)
	m.set_shader_parameter("roughness", rough)
	m.set_shader_parameter("metallic", metal)
	fog_mats.append(m)
	return m


func _multimesh(mesh: Mesh, m: Material, xfs: Array, cols: Array) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		mm.set_instance_color(i, cols[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = m
	world.add_child(mi)
	return mm


func _generate_map() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261129
	var size := Vector2(Data.MAP_W, Data.MAP_H) * C
	# الأرض
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	ground.mesh = pm
	ground.position = Vector3(size.x * 0.5, 0, size.y * 0.5)
	var gm := ShaderMaterial.new()
	gm.shader = load("res://shaders/ground.gdshader")
	var nt := NoiseTexture2D.new()
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	nt.noise = noise
	nt.seamless = true
	nt.width = 512
	nt.height = 512
	nt.generate_mipmaps = true
	gm.set_shader_parameter("noise_tex", nt)
	gm.set_shader_parameter("fog_tex", fog.tex)
	gm.set_shader_parameter("map_size", size)
	ground.material_override = gm
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(ground)
	# الموارد: [المركز، نصف القطر، الكمية]
	var fields := [[Vector2i(24, 70), 4.5, 650.0], [Vector2i(72, 26), 4.5, 650.0],
		[Vector2i(48, 48), 6.5, 900.0], [Vector2i(20, 28), 5.0, 800.0], [Vector2i(76, 68), 5.0, 800.0],
		[Vector2i(10, 56), 3.5, 600.0], [Vector2i(86, 40), 3.5, 600.0]]
	for f in fields:
		var c: Vector2i = f[0]
		var r: float = f[1]
		var ri := int(ceil(r))
		for y in range(-ri, ri + 1):
			for x in range(-ri, ri + 1):
				var p := c + Vector2i(x, y)
				var d := Vector2(x, y).length()
				if grid.in_bounds(p) and d <= r * rng.randf_range(0.7, 1.05):
					var amt: float = f[2] * (1.0 - d / r * 0.5)
					grid.ore[grid.idx(p)] = amt
					grid.ore_init[grid.idx(p)] = amt
	# الصخور والأشجار (عوائق)
	var rock_xf: Array = []
	var rock_col: Array = []
	var trunk_xf: Array = []
	var leaf_xf: Array = []
	var leaf_col: Array = []
	var white: Array = []
	var placed := 0
	var tries := 0
	while placed < 46 and tries < 800:
		tries += 1
		var c := Vector2i(rng.randi_range(3, Data.MAP_W - 4), rng.randi_range(3, Data.MAP_H - 4))
		if not _clear_of_reserved(c, fields, 3):
			continue
		var is_tree := placed % 3 == 0
		var r := rng.randi_range(1, 3)
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				var p := c + Vector2i(x, y)
				if not grid.in_bounds(p) or Vector2(x, y).length() > r * rng.randf_range(0.6, 1.1):
					continue
				if grid.ore[grid.idx(p)] > 0.0 or not _clear_of_reserved(p, fields, 1):
					continue
				grid.set_block(p, MapGrid.TERRAIN)
				var wp := grid.to_world(p)
				if is_tree:
					for k in 2:
						var tp := wp + Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6))
						var s := rng.randf_range(0.8, 1.35)
						trunk_xf.append(Transform3D(Basis().scaled(Vector3(s, s, s)), tp + Vector3(0, 0.6 * s, 0)))
						white.append(Color(1, 1, 1))
						leaf_xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.3), s)), tp + Vector3(0, 2.4 * s, 0)))
						leaf_col.append(Color(0.22, 0.36, 0.16).lerp(Color(0.35, 0.42, 0.18), rng.randf()))
				else:
					var s := Vector3(rng.randf_range(1.0, 1.7), rng.randf_range(0.6, 1.5), rng.randf_range(1.0, 1.7))
					var b := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.2, 0.2))
					rock_xf.append(Transform3D(b.scaled(s), wp + Vector3(0, s.y * 0.35, 0)))
					rock_col.append(Color(0.5, 0.47, 0.42).lerp(Color(0.38, 0.36, 0.34), rng.randf()))
		placed += 1
	# تأكد أن القاعدتين متصلتان
	if not grid.connected(base_cells[0] + Vector2i(2, -3), base_cells[1] + Vector2i(2, 6)):
		push_warning("map not connected, clearing lane")
		var a := Vector2(base_cells[0])
		var b := Vector2(base_cells[1])
		for i in 200:
			var p := Vector2i(a.lerp(b, i / 199.0))
			for y in range(-2, 3):
				for x in range(-2, 3):
					var q := p + Vector2i(x, y)
					if grid.in_bounds(q) and grid.blocked[grid.idx(q)] == MapGrid.TERRAIN:
						grid.set_block(q, MapGrid.FREE)
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.9
	rock_mesh.height = 1.4
	rock_mesh.radial_segments = 7
	rock_mesh.rings = 4
	_multimesh(rock_mesh, _fog_mat(Color.WHITE), rock_xf, rock_col)
	_multimesh(Models.cyl_mesh(0.14, 0.22, 1.2, 6), _fog_mat(Color(0.36, 0.25, 0.16)), trunk_xf, white)
	_multimesh(Models.cyl_mesh(0.0, 1.1, 3.2, 7), _fog_mat(Color.WHITE), leaf_xf, leaf_col)
	# بلورات الموارد
	var ore_xfs: Array = []
	var ore_cols: Array = []
	for i in grid.w * grid.h:
		if grid.ore[i] <= 0.0:
			continue
		var cp := grid.to_world(Vector2i(i % grid.w, i / grid.w))
		var list: Array = []
		for k in 3:
			var off := Vector3(rng.randf_range(-0.75, 0.75), 0, rng.randf_range(-0.75, 0.75))
			var s := rng.randf_range(0.5, 1.0)
			var bs := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.35, 0.35))
			var xf := Transform3D(bs.scaled(Vector3(s, s * rng.randf_range(1.0, 1.8), s)), cp + off)
			list.append(ore_xfs.size())
			ore_xf[ore_xfs.size()] = xf
			ore_xfs.append(xf)
			ore_cols.append(Color(1.0, 0.78, 0.25).lerp(Color(0.95, 0.55, 0.15), rng.randf()))
		ore_inst[i] = list
	var crystal := Models.cyl_mesh(0.0, 0.45, 1.3, 5)
	ore_mm = _multimesh(crystal, _fog_mat(Color.WHITE, 0.35, 0.35, 0.2), ore_xfs, ore_cols)


func _clear_of_reserved(c: Vector2i, fields: Array, margin: int) -> bool:
	for b in base_cells:
		if Vector2(c - b).length() < 15:
			return false
	for f in fields:
		if Vector2(c - (f[0] as Vector2i)).length() < f[1] + margin:
			return false
	return true


func _spawn_start(t: int) -> void:
	var b: Vector2i = base_cells[t]
	var hq := _create_building(t, "hq", b - Vector2i(2, 2))
	hq.rise = 1.0
	hq.model.root.scale.y = 1.0
	var h := spawn_unit(t, "harvester", hq)
	h.auto_gather()
	for i in 3:
		var u := spawn_unit(t, "rifle", hq)
		u.cmd_move(hq.dock_point() + Vector3(-3 + i * 3, 0, 4 if t == 0 else -10))


# ------------------------------------------------------------------ بدء/إيقاف

func start_game() -> void:
	saved_difficulty = difficulty
	running = true
	hud.show_menu(false)
	ais.clear()
	ais.append(AI.new(self, 1, difficulty))
	if autotest:
		ais.append(AI.new(self, 0, 1))
	hud.msg("ابنِ محطة طاقة ثم مصفاة — ودمّر قاعدة العدو!", Color(1.0, 0.85, 0.4))
	hud.selection_changed()


func toggle_pause() -> void:
	if game_over or not running:
		return
	get_tree().paused = not get_tree().paused
	hud.show_pause(get_tree().paused)


func restart(skip: bool) -> void:
	skip_menu = skip
	saved_difficulty = difficulty
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()


func on_key(k: Key) -> void:
	match k:
		KEY_ESCAPE, KEY_P:
			toggle_pause()
		KEY_Q:
			select_army()
		KEY_X:
			stop_selected()
		KEY_H:
			for b in buildings:
				if b.team == 0 and b.kind == "hq":
					input_ctrl.center_on(b.position)


# ------------------------------------------------------------------ الحلقة الرئيسية

func _physics_process(delta: float) -> void:
	if not running or game_over:
		return
	time += delta
	_rebuild_buckets()
	for u in units.duplicate():
		if u.alive:
			u.tick(delta)
	_separate()
	for b in buildings.duplicate():
		if b.alive:
			b.tick(delta)
	for t in teams:
		_update_production(t, delta)
	for ai in ais:
		ai.tick(delta)
	fog_t -= delta
	if fog_t <= 0.0:
		fog_t = 0.25
		fog.update(self, 0)
		_apply_visibility()
		_flush_ore()
	if placing != "":
		_update_ghost_validity()
	if shot_path != "":
		if time >= shot_time and not shot_done:
			shot_done = true
			Engine.time_scale = 1.0
			_frame_battle()
			_take_shot.call_deferred()
	elif autotest:
		_autotest_step(delta)


func _rebuild_buckets() -> void:
	buckets.clear()
	for u in units:
		var k := Vector2i(floori(u.position.x / 8.0), floori(u.position.z / 8.0))
		if buckets.has(k):
			buckets[k].append(u)
		else:
			buckets[k] = [u]


func _separate() -> void:
	for k in buckets:
		var here: Array = buckets[k]
		for u in here:
			if not u.alive:
				continue
			var uid: int = u.get_instance_id()
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var nk: Vector2i = k + Vector2i(dx, dy)
					if not buckets.has(nk):
						continue
					for v in buckets[nk]:
						if v.get_instance_id() <= uid or not v.alive:
							continue
						var dvec := Vector2(v.position.x - u.position.x, v.position.z - u.position.z)
						var md: float = u.radius + v.radius
						var dd := dvec.length_squared()
						if dd >= md * md:
							continue
						var d := sqrt(dd)
						var n := dvec / d if d > 0.001 else Vector2(randf() - 0.5, randf() - 0.5).normalized()
						var overlap := (md - d) * 0.5
						var wu: float = v.radius / md
						var wv: float = u.radius / md
						# الوحدة الواقفة تُزاح أكثر من المتحركة
						if u.moving and not v.moving:
							wu *= 0.4
						elif v.moving and not u.moving:
							wv *= 0.4
						u.position = resolve_move(u.position, u.position - Vector3(n.x, 0, n.y) * overlap * wu)
						v.position = resolve_move(v.position, v.position + Vector3(n.x, 0, n.y) * overlap * wv)


func resolve_move(from: Vector3, to: Vector3) -> Vector3:
	var lim := Vector2(Data.MAP_W, Data.MAP_H) * C
	to.x = clampf(to.x, 0.5, lim.x - 0.5)
	to.z = clampf(to.z, 0.5, lim.y - 0.5)
	to.y = 0.0
	if grid.is_free(grid.to_cell(to)) or not grid.is_free(grid.to_cell(from)):
		return to
	var tx := Vector3(to.x, 0, from.z)
	if grid.is_free(grid.to_cell(tx)):
		return tx
	var tz := Vector3(from.x, 0, to.z)
	if grid.is_free(grid.to_cell(tz)):
		return tz
	return from


func _apply_visibility() -> void:
	for u in units:
		if u.team != 0:
			u.visible = fog.is_visible(grid.to_cell(u.position))
			if not u.visible and u.selected:
				selection.erase(u)
				u.set_selected(false)
	for b in buildings:
		if b.team != 0:
			if not b.seen:
				for y in range(b.size.y):
					for x in range(b.size.x):
						if fog.is_visible(b.origin + Vector2i(x, y)):
							b.seen = true
			b.visible = b.seen or fog.reveal_all


func visible_to_player(e: Entity) -> bool:
	if e.team == 0:
		return true
	if e.is_building():
		return e.seen or fog.reveal_all
	return fog.is_visible(grid.to_cell(e.position))


# ------------------------------------------------------------------ الاستعلامات

func find_enemy(p: Vector3, team: int, r: float):
	var best = null
	var best_score := INF
	var br := int(ceil(r / 8.0))
	var bk := Vector2i(floori(p.x / 8.0), floori(p.z / 8.0))
	for dy in range(-br, br + 1):
		for dx in range(-br, br + 1):
			var k := bk + Vector2i(dx, dy)
			if not buckets.has(k):
				continue
			for u in buckets[k]:
				if u.team == team or not u.alive:
					continue
				var d: float = u.edge_distance(p)
				if d > r:
					continue
				var score := d + (0.0 if u.can_attack() else 6.0)
				if score < best_score:
					best_score = score
					best = u
	for b in buildings:
		if b.team == team or not b.alive or b.rise < 0.3:
			continue
		var d: float = b.edge_distance(p)
		if d > r:
			continue
		var score := d + (2.0 if b.kind == "turret" else 12.0)
		if score < best_score:
			best_score = score
			best = b
	return best


func find_ore(p: Vector3, max_r: int) -> Vector2i:
	var c := grid.to_cell(p)
	if grid.ore_at(c) > 0.0:
		return c
	for r in range(1, max_r + 1):
		var best := Vector2i(-1, -1)
		var bd := INF
		for i in range(-r, r + 1):
			for cand: Vector2i in [Vector2i(c.x + i, c.y - r), Vector2i(c.x + i, c.y + r),
					Vector2i(c.x - r, c.y + i), Vector2i(c.x + r, c.y + i)]:
				if grid.ore_at(cand) > 0.0:
					var d := Vector2(cand - c).length_squared()
					if d < bd:
						bd = d
						best = cand
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


func find_dock(team: int, p: Vector3):
	var best = null
	var bd := INF
	for b in buildings:
		if b.team == team and b.alive and (b.kind == "refinery" or b.kind == "hq"):
			var d: float = b.position.distance_squared_to(p) * (1.0 if b.kind == "refinery" else 1.6)
			if d < bd:
				bd = d
				best = b
	return best


func on_ore_changed(c: Vector2i) -> void:
	ore_dirty[grid.idx(c)] = true


func _flush_ore() -> void:
	for i in ore_dirty:
		if not ore_inst.has(i):
			continue
		var f: float = clampf(grid.ore[i] / maxf(grid.ore_init[i], 1.0), 0.0, 1.0)
		var s := 0.001 if f <= 0.0 else 0.35 + 0.65 * sqrt(f)
		for k in ore_inst[i]:
			var xf: Transform3D = ore_xf[k]
			ore_mm.set_instance_transform(k, Transform3D(xf.basis.scaled(Vector3(s, s, s)), xf.origin))
	ore_dirty.clear()


func deposit(team: int, amount: float) -> void:
	var t := teams[team]
	var v := amount * t.income_mult
	t.money += v
	t.harvested += v


func apply_hit(target, dmg: float, attacker) -> void:
	if Entity.valid(target):
		target.take_damage(dmg, attacker if is_instance_valid(attacker) else null)


func on_entity_died(e: Entity, attacker) -> void:
	var t := teams[e.team]
	if Entity.valid(attacker) and attacker.team != e.team:
		teams[attacker.team].kills += 1
	if e in selection:
		selection.erase(e)
		hud.selection_changed()
	if e.is_building():
		fx.explosion(e.position + Vector3(0, 1.5, 0), 2.2)
		_remove_building(e)
		t.buildings_lost += 1
		if e.team == 0:
			hud.msg("فقدنا: " + e.data.name, Color(1, 0.5, 0.4))
	else:
		fx.explosion(e.position + Vector3(0, 0.8, 0), 0.9 if e.is_vehicle else 0.35)
		units.erase(e)
		t.units_lost += 1
		e.queue_free()
	_check_victory()


func _remove_building(b: Building) -> void:
	buildings.erase(b)
	for y in b.size.y:
		for x in b.size.x:
			grid.set_block(b.origin + Vector2i(x, y), MapGrid.FREE)
	teams[b.team].remove_building(b.kind)
	b.queue_free()


func _check_victory() -> void:
	if game_over:
		return
	var alive := [0, 0]
	for b in buildings:
		alive[b.team] += 1
	if alive[0] > 0 and alive[1] > 0:
		return
	game_over = true
	var won: bool = alive[1] == 0
	var p := teams[0]
	var stats := "المدة: %d:%02d\nالموارد المحصودة: $%d\nالوحدات المنتجة: %d\nالوحدات المفقودة: %d\nالأعداء المدمَّرون: %d" % [
		int(time) / 60, int(time) % 60, int(p.harvested), p.units_built, p.units_lost, p.kills]
	if autotest:
		print("AUTOTEST GAME OVER winner=%d time=%.0f" % [0 if won else 1, time])
		_print_report()
		get_tree().quit(0)
		return
	fog.reveal_all = true
	fog.update(self, 0)
	_apply_visibility()
	hud.show_end(won, stats)


# ------------------------------------------------------------------ البناء والإنتاج

func _create_building(team: int, kind: String, o: Vector2i) -> Building:
	var b := Building.new()
	b.setup(self, team, kind, o)
	world.add_child(b)
	buildings.append(b)
	for y in b.size.y:
		for x in b.size.x:
			grid.set_block(o + Vector2i(x, y), MapGrid.BUILDING)
	teams[team].add_building(kind)
	return b


func can_build(team: int, kind: String) -> bool:
	var t := teams[team]
	return t.building_count() > 0 and t.has_all(Data.BUILDINGS[kind].requires)


func can_queue(team: int, kind: String) -> bool:
	var d: Dictionary = Data.UNITS[kind]
	var t := teams[team]
	return t.count(d.producer) > 0 and t.has_all(d.requires)


func start_build(team: int, kind: String) -> bool:
	var t := teams[team]
	var cost: float = Data.BUILDINGS[kind].cost
	if t.build_kind != "" or not can_build(team, kind) or t.money < cost:
		return false
	t.money -= cost
	t.build_kind = kind
	t.build_progress = 0.0
	t.build_ready = false
	return true


func cancel_build(team: int) -> void:
	var t := teams[team]
	if t.build_kind == "":
		return
	t.money += Data.BUILDINGS[t.build_kind].cost
	t.build_kind = ""
	t.build_progress = 0.0
	t.build_ready = false


func can_place(team: int, kind: String, o: Vector2i, margin := 0) -> bool:
	var s: Vector2i = Data.BUILDINGS[kind].size
	for y in range(-margin, s.y + margin):
		for x in range(-margin, s.x + margin):
			var c := o + Vector2i(x, y)
			var inside := x >= 0 and y >= 0 and x < s.x and y < s.y
			if inside:
				if not grid.is_free(c) or grid.ore[grid.idx(c)] > 0.0:
					return false
			elif grid.in_bounds(c) and grid.blocked[grid.idx(c)] == MapGrid.BUILDING:
				return false
	var r := Rect2(o.x * C, o.y * C, s.x * C, s.y * C)
	for u in units:
		if r.grow(0.3).has_point(Vector2(u.position.x, u.position.z)):
			return false
	for b in buildings:
		if b.team == team and b.alive and b.rect().grow(Data.BUILD_RADIUS).intersects(r):
			return true
	return false


func place_building(team: int, kind: String, o: Vector2i) -> bool:
	var t := teams[team]
	if t.build_kind != kind or not t.build_ready or not can_place(team, kind, o):
		return false
	var b := _create_building(team, kind, o)
	t.build_kind = ""
	t.build_ready = false
	t.build_progress = 0.0
	if kind == "refinery":
		var h := spawn_unit(team, "harvester", b)
		h.auto_gather()
	return true


func queue_unit(team: int, kind: String) -> bool:
	var t := teams[team]
	var d: Dictionary = Data.UNITS[kind]
	var q: Array = t.queues[d.producer]
	if not can_queue(team, kind) or t.money < d.cost or q.size() >= 9:
		return false
	t.money -= d.cost
	q.append(kind)
	return true


func cancel_unit(team: int, kind: String) -> bool:
	var t := teams[team]
	var d: Dictionary = Data.UNITS[kind]
	var q: Array = t.queues[d.producer]
	var i := q.rfind(kind)
	if i < 0:
		return false
	q.remove_at(i)
	t.money += d.cost
	if i == 0:
		t.progress[d.producer] = 0.0
	return true


func _update_production(t: Team, delta: float) -> void:
	var mult := (0.5 if t.low_power() else 1.0) * t.prod_mult
	# دخل ثابت صغير من مركز القيادة حتى لا يعلق الفريق بلا مال ولا حاصدات
	if t.count("hq") > 0:
		t.money += 4.0 * delta
	if t.build_kind != "" and not t.build_ready:
		t.build_progress += delta * mult / Data.BUILDINGS[t.build_kind].time
		if t.build_progress >= 1.0:
			t.build_progress = 1.0
			t.build_ready = true
			if t.id == 0:
				hud.msg("جاهز: %s — اضغط زره لاختيار مكانه" % Data.BUILDINGS[t.build_kind].name, Color(0.5, 1.0, 0.6))
	for prod in t.queues:
		var q: Array = t.queues[prod]
		if q.is_empty():
			continue
		var n := t.count(prod)
		if n <= 0:
			continue
		t.progress[prod] += delta * mult * (1.0 + 0.5 * (n - 1)) / Data.UNITS[q[0]].time
		if t.progress[prod] >= 1.0:
			var src = null
			for b in buildings:
				if b.team == t.id and b.kind == prod and b.alive:
					src = b
					break
			var kind: String = q.pop_front()
			t.progress[prod] = 0.0
			var u := spawn_unit(t.id, kind, src)
			if kind == "harvester":
				u.auto_gather()
			else:
				u.cmd_move(src.rally + Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5)))
			if t.id == 0 and src.kind != "hq":
				hud.msg("وحدة جاهزة: " + Data.UNITS[kind].name, Color(0.7, 0.9, 1.0))


func spawn_unit(team: int, kind: String, src: Building) -> Unit:
	var u := Unit.new()
	u.setup(self, team, kind)
	world.add_child(u)
	var c := grid.nearest_free(grid.to_cell(src.dock_point()))
	u.position = grid.to_world(c) + Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))
	u.heading = 0.0
	u.body.rotation.y = 0.0
	units.append(u)
	teams[team].units_built += 1
	return u


# ------------------------------------------------------------------ أوامر اللاعب

func player_build(kind: String) -> void:
	var t := teams[0]
	if t.build_kind == kind and t.build_ready:
		_begin_place(kind)
	elif t.build_kind == "":
		if not can_build(0, kind):
			hud.msg("يتطلب: " + Data.req_names(Data.BUILDINGS[kind].requires), Color(1, 0.6, 0.4))
		elif not start_build(0, kind):
			hud.msg("لا يكفي المال", Color(1, 0.5, 0.4))
	elif t.build_kind == kind:
		hud.msg("جاري التجهيز… (ضغطة مطولة للإلغاء)")
	else:
		hud.msg("انتظر انتهاء: " + Data.BUILDINGS[t.build_kind].name)


func player_cancel_build(kind: String) -> void:
	if teams[0].build_kind == kind:
		cancel_place()
		cancel_build(0)
		hud.msg("أُلغي البناء واسترجعت المال")


func player_queue_unit(kind: String) -> void:
	var d: Dictionary = Data.UNITS[kind]
	if not can_queue(0, kind):
		var need: Array = [d.producer] + d.requires
		hud.msg("يتطلب: " + Data.req_names(need), Color(1, 0.6, 0.4))
	elif not queue_unit(0, kind):
		hud.msg("لا يكفي المال" if teams[0].money < d.cost else "الطابور ممتلئ", Color(1, 0.5, 0.4))


func player_cancel_unit(kind: String) -> void:
	if cancel_unit(0, kind):
		hud.msg("أُلغيت وحدة: " + Data.UNITS[kind].name)


func _begin_place(kind: String) -> void:
	placing = kind
	var s: Vector2i = Data.BUILDINGS[kind].size
	ghost.mesh = Models.box_mesh(Vector3(s.x * C, 1.2, s.y * C))
	var center = input_ctrl.screen_to_ground(get_viewport().get_visible_rect().size * Vector2(0.4, 0.5))
	var o := grid.to_cell(center if center != null else camera.position) - s / 2
	# ابحث عن أقرب مكان صالح حول وسط الشاشة
	var found := false
	for r in range(0, 10):
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				if maxi(absi(x), absi(y)) != r:
					continue
				if can_place(0, kind, o + Vector2i(x, y)):
					o = o + Vector2i(x, y)
					found = true
					break
			if found:
				break
		if found:
			break
	_set_ghost(o)
	ghost.visible = true
	hud.msg("انقر لتحريك المبنى، ثم «ضع المبنى»", Color(0.6, 1.0, 0.7))


func _set_ghost(o: Vector2i) -> void:
	ghost_cell = o
	var s: Vector2i = Data.BUILDINGS[placing].size
	ghost.position = Vector3((o.x + s.x * 0.5) * C, 0.6, (o.y + s.y * 0.5) * C)
	_update_ghost_validity()


func _update_ghost_validity() -> void:
	ghost.material_override = ghost_ok_mat if can_place(0, placing, ghost_cell) else ghost_bad_mat


func confirm_place() -> void:
	if placing == "":
		return
	if place_building(0, placing, ghost_cell):
		cancel_place()
	else:
		hud.msg("لا يمكن البناء هنا — قرب قاعدتك وعلى أرض فارغة", Color(1, 0.5, 0.4))


func cancel_place() -> void:
	placing = ""
	ghost.visible = false


func on_tap(sp: Vector2, dbl: bool) -> void:
	var p = input_ctrl.screen_to_ground(sp)
	if p == null:
		return
	if placing != "":
		var s: Vector2i = Data.BUILDINGS[placing].size
		var o: Vector2i = grid.to_cell(p) - s / 2
		if o == ghost_cell:
			confirm_place()
		else:
			_set_ghost(o)
		return
	var hit = pick_entity(p)
	if hit and hit.team == 0:
		if dbl and not hit.is_building():
			var same: Array = []
			var vs := get_viewport().get_visible_rect()
			for u in units:
				if u.team == 0 and u.kind == hit.kind and vs.has_point(camera.unproject_position(u.position)):
					same.append(u)
			select(same)
		else:
			select([hit])
		return
	_command(p, hit)


func on_command(sp: Vector2) -> void:
	var p = input_ctrl.screen_to_ground(sp)
	if p == null:
		return
	if placing != "":
		cancel_place()
		return
	_command(p, pick_entity(p))


func _command(p: Vector3, hit) -> void:
	var sel: Array = selection.filter(func(e) -> bool: return Entity.valid(e) and e.team == 0)
	if sel.is_empty():
		if hit:
			select([hit])
		return
	if sel[0].is_building():
		var b: Building = sel[0]
		if b.is_producer():
			b.rally = Vector3(p.x, 0, p.z)
			fx.marker(p, Color(0.4, 1.0, 0.5))
		elif hit:
			select([hit])
		return
	if hit and hit.team != 0:
		var any := false
		for u in sel:
			if u.can_attack():
				u.cmd_attack(hit)
				any = true
		if any:
			fx.marker(hit.position, Color(1, 0.3, 0.25))
			return
	var c := grid.to_cell(p)
	if grid.ore_at(c) > 0.0:
		var others: Array = []
		for u in sel:
			if u.is_harvester():
				u.cmd_gather(c)
			else:
				others.append(u)
		fx.marker(p, Color(1.0, 0.8, 0.3))
		if others.is_empty():
			return
		sel = others
	_group_move(sel, p)
	fx.marker(p, Color(0.4, 1.0, 0.5))


func _group_move(list: Array, p: Vector3) -> void:
	var slots := grid.free_slots(grid.to_cell(p), list.size())
	if slots.is_empty():
		return
	# الأقرب للمركز يذهب للخانات الأقرب
	var sorted := list.duplicate()
	sorted.sort_custom(func(a, b) -> bool: return a.position.distance_squared_to(p) < b.position.distance_squared_to(p))
	for i in sorted.size():
		var slot: Vector2i = slots[mini(i, slots.size() - 1)]
		var tp := grid.to_world(slot) if i > 0 else Vector3(p.x, 0, p.z)
		sorted[i].cmd_move(tp)


func pick_entity(p: Vector3):
	var best = null
	var bd := INF
	for u in units:
		if not u.alive or (u.team != 0 and not u.visible):
			continue
		var d: float = Vector2(u.position.x - p.x, u.position.z - p.z).length()
		if d < u.radius + 1.0 and d < bd:
			bd = d
			best = u
	if best:
		return best
	for b in buildings:
		if b.alive and (b.team == 0 or b.visible) and b.rect().grow(0.3).has_point(Vector2(p.x, p.z)):
			return b
	return null


func select(list: Array) -> void:
	for e in selection:
		if Entity.valid(e):
			e.set_selected(false)
	selection = []
	for e in list:
		if Entity.valid(e):
			selection.append(e)
			e.set_selected(true)
	hud.selection_changed()


func box_select(r: Rect2) -> void:
	var picked: Array = []
	var combat := false
	for u in units:
		if u.team != 0 or not u.alive or camera.is_position_behind(u.position):
			continue
		if r.has_point(camera.unproject_position(u.position)):
			picked.append(u)
			if u.can_attack():
				combat = true
	if combat:
		picked = picked.filter(func(u) -> bool: return u.can_attack())
	select(picked)


func select_army() -> void:
	select(units.filter(func(u) -> bool: return u.team == 0 and u.can_attack()))


func stop_selected() -> void:
	for e in selection:
		if Entity.valid(e) and not e.is_building():
			e.cmd_stop()


func sell_selected() -> void:
	if selection.size() != 1 or not selection[0].is_building():
		return
	var b: Building = selection[0]
	if b.team != 0 or b.kind == "hq":
		return
	teams[0].money += Data.BUILDINGS[b.kind].cost * 0.5 * (b.hp / b.max_hp)
	hud.msg("بِيع: " + b.data.name)
	select([])
	b.alive = false
	fx.explosion(b.position, 0.6)
	_remove_building(b)
	_check_victory()


func notify_enemy_wave() -> void:
	if time - attack_msg_t > 20.0:
		attack_msg_t = time
		hud.msg("تحذير: العدو يرسل قوة هجومية!", Color(1.0, 0.45, 0.35))


# ------------------------------------------------------------------ الاختبار الآلي

func _autotest_step(delta: float) -> void:
	report_t -= delta
	if report_t <= 0.0:
		report_t = 60.0
		_print_report()
	if time > autotest_limit:
		print("AUTOTEST TIMEOUT time=%.0f" % time)
		_print_report()
		get_tree().quit(0)


## لقطة شاشة للتوثيق: نوجّه الكاميرا لأقرب اشتباك ونحدد بعض الوحدات
func _frame_battle() -> void:
	ais.clear()
	var best = null
	var best_n := 0
	for u in units:
		if u.team != 0:
			continue
		var n := 0
		for v in units:
			if v.position.distance_to(u.position) < 22.0:
				n += 1 if v.team != 0 else 0
		if n > best_n:
			best_n = n
			best = u
	if best:
		input_ctrl.center_on(best.position + Vector3(0, 0, -4))
	else:
		input_ctrl.center_on(grid.to_world(base_cells[0]) + Vector3(8, 0, -8))
	input_ctrl.dist = 46.0
	input_ctrl._apply()
	var near: Array = []
	for u in units:
		if u.team == 0 and u.can_attack() and u.position.distance_to(input_ctrl.focus) < 25.0:
			near.append(u)
	select(near)


func _take_shot() -> void:
	for i in 30:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png(shot_path)
	print("SHOT saved ", shot_path)
	get_tree().quit(0)


func _print_report() -> void:
	for t in teams:
		var n := 0
		for u in units:
			if u.team == t.id:
				n += 1
		print("t=%4.0f team%d money=%5d power=%d/%d buildings=%s units=%d built=%d lost=%d kills=%d harvested=%d" % [
			time, t.id, int(t.money), t.power_used, t.power_made, t.counts, n, t.units_built,
			t.units_lost, t.kills, int(t.harvested)])
