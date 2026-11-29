class_name Fx
extends Node3D
## المؤثرات: طلقات، قذائف، صواريخ، مضاد طيران، انفجارات، دخان ونار، آثار حروق، حطام،
## وقدرات القائد (ضربة جوية، قصف مدفعي، إنزال إمدادات، الصاروخ الاستراتيجي).

var main: Node
var projectiles: Array = []
var temps: Array = []        # [node, time_left, kind, total]
var movers: Array = []       # طائرات وصواريخ كبيرة: {node, from, to, t, dur, on_done, ...}
var decals: Array = []

var _tracer_mesh: BoxMesh
var _shell_mesh: SphereMesh
var _rocket_mesh: BoxMesh
var _flash_mesh: SphereMesh
var _quad: QuadMesh
var _fire_mat: StandardMaterial3D
var _smoke_mat: StandardMaterial3D
var _dust_mat: StandardMaterial3D
var _fire_grad: Gradient
var _smoke_grad: Gradient
var _dust_grad: Gradient
var _scale_curve: Curve
var _scorch_tex: Texture2D


func _ready() -> void:
	_tracer_mesh = BoxMesh.new()
	_tracer_mesh.size = Vector3(0.07, 0.07, 1.0)
	_shell_mesh = SphereMesh.new()
	_shell_mesh.radius = 0.16
	_shell_mesh.height = 0.32
	_shell_mesh.radial_segments = 6
	_shell_mesh.rings = 3
	_rocket_mesh = BoxMesh.new()
	_rocket_mesh.size = Vector3(0.14, 0.14, 0.6)
	_flash_mesh = SphereMesh.new()
	_flash_mesh.radius = 0.3
	_flash_mesh.height = 0.6
	_flash_mesh.radial_segments = 6
	_flash_mesh.rings = 3
	_quad = QuadMesh.new()
	_quad.size = Vector2(1, 1)
	_fire_mat = _particle_mat(true)
	_smoke_mat = _particle_mat(false)
	_dust_mat = _particle_mat(false)
	_fire_grad = Gradient.new()
	_fire_grad.set_color(0, Color(1.0, 0.9, 0.5, 1.0))
	_fire_grad.set_color(1, Color(0.6, 0.1, 0.0, 0.0))
	_fire_grad.add_point(0.35, Color(1.0, 0.45, 0.1, 0.9))
	_smoke_grad = Gradient.new()
	_smoke_grad.set_color(0, Color(0.22, 0.2, 0.18, 0.75))
	_smoke_grad.set_color(1, Color(0.3, 0.3, 0.3, 0.0))
	_dust_grad = Gradient.new()
	_dust_grad.set_color(0, Color(0.62, 0.55, 0.42, 0.45))
	_dust_grad.set_color(1, Color(0.62, 0.55, 0.42, 0.0))
	_scale_curve = Curve.new()
	_scale_curve.add_point(Vector2(0, 0.4))
	_scale_curve.add_point(Vector2(0.3, 1.0))
	_scale_curve.add_point(Vector2(1, 1.4))
	_scorch_tex = _make_scorch()


func _particle_mat(additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var img := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var d := Vector2(x - 15.5, y - 15.5).length() / 16.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	m.albedo_texture = ImageTexture.create_from_image(img)
	return m


func _make_scorch() -> Texture2D:
	var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.15
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
			var a := clampf(1.0 - d + noise.get_noise_2d(x, y) * 0.35, 0.0, 1.0)
			img.set_pixel(x, y, Color(0.06, 0.05, 0.04, smoothstep(0.0, 0.6, a) * 0.85))
	return ImageTexture.create_from_image(img)


func _mesh_node(mesh: Mesh, c: Color, emit: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Models.mat(c, 1.0, 0.0, emit, true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


# ------------------------------------------------------------------ الإطلاق

func shot(from: Vector3, to: Vector3, kind: String, target, dmg: float, attacker) -> void:
	_flash(from, 0.06, Color(1.0, 0.85, 0.4))
	match kind:
		"bullet", "flak":
			var mi := _mesh_node(_tracer_mesh, Color(1.0, 0.9, 0.5), 4.0)
			var len := from.distance_to(to)
			mi.position = (from + to) * 0.5
			if absf((to - from).normalized().y) < 0.98:
				mi.look_at_from_position(mi.position, to, Vector3.UP)
			mi.scale = Vector3(1, 1, len)
			temps.append([mi, 0.05, "plain", 0.05])
			main.apply_hit(target, dmg, attacker)
			if kind == "flak":
				explosion(to + Vector3(randf_range(-1, 1), randf_range(-0.5, 0.5), randf_range(-1, 1)), 0.18, false)
		"shell":
			var mi := _mesh_node(_shell_mesh, Color(1.0, 0.7, 0.3), 5.0)
			mi.position = from
			projectiles.append({"node": mi, "from": from, "to": to, "t": 0.0,
				"dur": from.distance_to(to) / 55.0, "arc": 0.4, "target": target, "dmg": dmg,
				"attacker": attacker, "boom": 0.7})
		"rocket":
			var mi := _mesh_node(_rocket_mesh, Color(1.0, 0.95, 0.8), 2.0)
			mi.position = from
			mi.add_child(_trail())
			projectiles.append({"node": mi, "from": from, "to": to, "t": 0.0,
				"dur": from.distance_to(to) / 30.0, "arc": 1.2, "target": target, "dmg": dmg,
				"attacker": attacker, "boom": 0.9})


func _trail() -> CPUParticles3D:
	var trail := CPUParticles3D.new()
	trail.mesh = _quad
	trail.material_override = _smoke_mat
	trail.amount = 24
	trail.lifetime = 0.7
	trail.local_coords = false
	trail.direction = Vector3(0, 1, 0)
	trail.spread = 30.0
	trail.initial_velocity_min = 0.2
	trail.initial_velocity_max = 0.6
	trail.gravity = Vector3(0, 0.5, 0)
	trail.scale_amount_min = 0.4
	trail.scale_amount_max = 0.8
	trail.scale_amount_curve = _scale_curve
	trail.color_ramp = _smoke_grad
	return trail


func _flash(p: Vector3, life: float, c: Color) -> void:
	var mi := _mesh_node(_flash_mesh, c, 6.0)
	mi.position = p
	temps.append([mi, life, "plain", life])


func explosion(p: Vector3, size: float, ground := true) -> void:
	var fire := _burst(p, _fire_mat, _fire_grad, int(12 + 20 * size), 0.5 + 0.25 * size,
		Vector2(3.0, 8.0) * size, Vector2(0.9, 1.8) * size, Vector3(0, 1.5, 0))
	fire.emitting = true
	var fl := _mesh_node(_flash_mesh, Color(1.0, 0.75, 0.35), 8.0)
	fl.position = p + Vector3(0, 0.5, 0)
	fl.scale = Vector3.ONE * (1.4 + size * 2.5)
	temps.append([fl, 0.12, "shrink", 0.12])
	temps.append([fire, 1.2 + size, "plain", 1.0])
	if size >= 0.25:
		var smoke := _burst(p + Vector3(0, 0.5, 0), _smoke_mat, _smoke_grad, int(8 + 10 * size), 1.6 + 0.8 * size,
			Vector2(0.8, 2.5) * size, Vector2(1.4, 2.8) * size, Vector3(0, 2.2, 0))
		smoke.emitting = true
		temps.append([smoke, 2.8 + size, "plain", 1.0])
	if size >= 0.9:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.6, 0.25)
		light.light_energy = 3.0 * size
		light.omni_range = 6.0 + size * 5.0
		light.position = p + Vector3(0, 2, 0)
		add_child(light)
		temps.append([light, 0.25, "plain", 0.25])
		if main.input_ctrl:
			main.input_ctrl.shake(minf(0.25 * size, 1.0), p)
	if ground and size >= 0.2:
		scorch(p, 1.0 + size * 2.5)


func _burst(p: Vector3, m: Material, grad: Gradient, amount: int, life: float, vel: Vector2,
		scl: Vector2, grav: Vector3) -> CPUParticles3D:
	var c := CPUParticles3D.new()
	c.mesh = _quad
	c.material_override = m
	c.one_shot = true
	c.explosiveness = 0.92
	c.amount = amount
	c.lifetime = life
	c.direction = Vector3(0, 1, 0)
	c.spread = 75.0
	c.initial_velocity_min = vel.x
	c.initial_velocity_max = vel.y
	c.gravity = grav
	c.damping_min = 2.0
	c.damping_max = 4.0
	c.scale_amount_min = scl.x
	c.scale_amount_max = scl.y
	c.scale_amount_curve = _scale_curve
	c.color_ramp = grad
	c.position = p
	add_child(c)
	return c


## أثر حرق على الأرض (حد أقصى 40 أثراً)
func scorch(p: Vector3, size: float) -> void:
	var d := Decal.new()
	d.texture_albedo = _scorch_tex
	d.size = Vector3(size * 2.0, 4.0, size * 2.0)
	d.position = Vector3(p.x, main.ground_y(p.x, p.z), p.z)
	d.rotation.y = randf() * TAU
	d.cull_mask = 1
	add_child(d)
	decals.append(d)
	if decals.size() > 40:
		(decals.pop_front() as Node).queue_free()


func make_dust() -> CPUParticles3D:
	var c := CPUParticles3D.new()
	c.mesh = _quad
	c.material_override = _dust_mat
	c.amount = 10
	c.lifetime = 1.2
	c.local_coords = false
	c.emitting = false
	c.direction = Vector3(0, 1, 0)
	c.spread = 50.0
	c.initial_velocity_min = 0.3
	c.initial_velocity_max = 1.0
	c.gravity = Vector3(0, 0.3, 0)
	c.scale_amount_min = 0.8
	c.scale_amount_max = 1.6
	c.scale_amount_curve = _scale_curve
	c.color_ramp = _dust_grad
	c.position = Vector3(0, 0.3, -1.2)
	return c


func make_fire(size: float) -> Node3D:
	var n := Node3D.new()
	var fire := CPUParticles3D.new()
	fire.mesh = _quad
	fire.material_override = _fire_mat
	fire.amount = 18
	fire.lifetime = 0.8
	fire.direction = Vector3(0, 1, 0)
	fire.spread = 15.0
	fire.initial_velocity_min = 1.0
	fire.initial_velocity_max = 2.5
	fire.gravity = Vector3(0, 1, 0)
	fire.scale_amount_min = 0.6 * size
	fire.scale_amount_max = 1.2 * size
	fire.scale_amount_curve = _scale_curve
	fire.color_ramp = _fire_grad
	fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fire.emission_sphere_radius = 0.6 * size
	n.add_child(fire)
	var smoke := CPUParticles3D.new()
	smoke.mesh = _quad
	smoke.material_override = _smoke_mat
	smoke.amount = 14
	smoke.lifetime = 3.0
	smoke.local_coords = false
	smoke.direction = Vector3(0, 1, 0)
	smoke.spread = 12.0
	smoke.initial_velocity_min = 1.5
	smoke.initial_velocity_max = 2.5
	smoke.gravity = Vector3(0.4, 0.6, 0)
	smoke.scale_amount_min = 1.2 * size
	smoke.scale_amount_max = 2.4 * size
	smoke.scale_amount_curve = _scale_curve
	smoke.color_ramp = _smoke_grad
	smoke.position.y = 0.8
	n.add_child(smoke)
	return n


## حطام محترق يبقى ويدخّن ثم يغوص في الأرض
func wreck(u: Unit) -> void:
	var w := Node3D.new()
	add_child(w)
	w.global_transform = u.body.global_transform
	var m: Node3D = u.body.duplicate()
	m.transform = Transform3D.IDENTITY
	w.add_child(m)
	Models.char_model(m)
	if u.air:
		w.position.y = main.ground_y(w.position.x, w.position.z)
		w.rotation.z = randf_range(-0.6, 0.6)
	var f := make_fire(0.8)
	f.position.y = 1.0
	w.add_child(f)
	temps.append([w, 22.0, "sink", 22.0])
	temps.append([f, 8.0, "plain", 8.0])


## جندي يسقط
func corpse(u: Unit) -> void:
	var w := Node3D.new()
	add_child(w)
	w.global_transform = u.body.global_transform
	var m: Node3D = u.body.duplicate()
	m.transform = Transform3D.IDENTITY
	w.add_child(m)
	temps.append([w, 6.0, "fall", 6.0])


func marker(p: Vector3, c: Color) -> void:
	var r := Models.ring(1.2)
	r.material_override = Models.mat(c, 1.0, 0.0, 0.0, true)
	r.position = Vector3(p.x, main.ground_y(p.x, p.z) + 0.15, p.z)
	add_child(r)
	temps.append([r, 0.45, "shrink", 0.45])


# ------------------------------------------------------------------ قدرات القائد

## طائرة تعبر فوق الهدف وتلقي قنابل على امتداد خط
func airstrike(team: int, target: Vector3) -> void:
	var dir := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
	var from := target - dir * 140.0 + Vector3(0, 28, 0)
	var to := target + dir * 140.0 + Vector3(0, 28, 0)
	var jet := _jet(Data.TEAM_COLORS[team])
	add_child(jet)
	movers.append({"node": jet, "from": from, "to": to, "t": 0.0, "dur": 4.5, "kind": "jet",
		"team": team, "target": target, "dir": dir, "dropped": false})


func _jet(tc: Color) -> Node3D:
	var j := Models.jet_model(tc)
	var flame := _mesh_node(_flash_mesh, Color(1.0, 0.6, 0.2), 6.0)
	remove_child(flame)
	j.add_child(flame)
	flame.position = Vector3(0, 0, -3.8)
	flame.scale = Vector3(0.9, 0.9, 1.6)
	return j


## قصف مدفعي: قذائف تسقط عشوائياً حول الهدف
func artillery(team: int, target: Vector3) -> void:
	for i in 10:
		var off := Vector3(randf_range(-8, 8), 0, randf_range(-8, 8))
		var p := target + off
		p.y = main.ground_y(p.x, p.z)
		var mi := _mesh_node(_shell_mesh, Color(1.0, 0.6, 0.2), 6.0)
		mi.position = p + Vector3(0, 60, 0)
		mi.visible = false
		movers.append({"node": mi, "from": p + Vector3(-8, 60, -8), "to": p, "t": -i * 0.35 - 0.8, "dur": 1.2,
			"kind": "shell", "team": team, "dmg": 150.0, "radius": 4.5})


## الصاروخ الاستراتيجي
func strategic_missile(team: int, from: Vector3, target: Vector3) -> void:
	var m := Node3D.new()
	var body := Models.missile_model(Data.TEAM_COLORS[team])
	body.rotation.x = PI / 2
	body.position.z = -3.6
	m.add_child(body)
	var tr := _trail()
	tr.amount = 60
	tr.lifetime = 2.0
	tr.scale_amount_min = 2.0
	tr.scale_amount_max = 3.5
	tr.position = Vector3(0, 0, -3.5)
	m.add_child(tr)
	add_child(m)
	m.position = from
	movers.append({"node": m, "from": from, "to": target, "t": 0.0, "dur": 7.0, "kind": "missile",
		"team": team, "arc": 70.0})


## صندوق إمدادات بالمظلة
func supply_drop(p: Vector3) -> void:
	var c := Models.crate_model()
	add_child(c)
	var g: float = main.ground_y(p.x, p.z)
	movers.append({"node": c, "from": Vector3(p.x, g + 40, p.z), "to": Vector3(p.x, g + 0.5, p.z), "t": 0.0,
		"dur": 4.0, "kind": "crate"})
	c.position = Vector3(p.x, g + 40, p.z)


func _process(delta: float) -> void:
	for i in range(temps.size() - 1, -1, -1):
		var t: Array = temps[i]
		t[1] -= delta
		var n: Node3D = t[0]
		match t[2]:
			"shrink":
				n.scale = n.scale * (1.0 - delta * 3.0)
			"sink":
				if t[1] < 4.0:
					n.position.y -= delta * 0.6
			"fall":
				if n.rotation.x > -1.45:
					n.rotation.x -= delta * 5.0
				if t[1] < 2.0:
					n.position.y -= delta * 0.3
		if t[1] <= 0.0:
			n.queue_free()
			temps.remove_at(i)
	for i in range(projectiles.size() - 1, -1, -1):
		var pr: Dictionary = projectiles[i]
		pr.t += delta
		var target = pr.target
		if Entity.valid(target):
			pr.to = target.aim_point()
		var k := clampf(pr.t / maxf(pr.dur, 0.01), 0.0, 1.0)
		var from: Vector3 = pr.from
		var to: Vector3 = pr.to
		var pos := from.lerp(to, k) + Vector3(0, sin(k * PI) * pr.arc, 0)
		var node: Node3D = pr.node
		var dir := pos - node.position
		if dir.length_squared() > 0.0001 and absf(dir.normalized().y) < 0.98:
			node.look_at_from_position(node.position, pos, Vector3.UP)
		node.position = pos
		if k >= 1.0:
			main.apply_hit(target, pr.dmg, pr.attacker)
			var on_ground: bool = not (Entity.valid(target) and target.is_air())
			explosion(to, 0.25 * pr.boom, on_ground)
			node.queue_free()
			projectiles.remove_at(i)
	for i in range(movers.size() - 1, -1, -1):
		var mv: Dictionary = movers[i]
		mv.t += delta
		var node: Node3D = mv.node
		if mv.t < 0.0:
			continue
		node.visible = true
		var k := clampf(mv.t / mv.dur, 0.0, 1.0)
		var from: Vector3 = mv.from
		var to: Vector3 = mv.to
		var pos := from.lerp(to, k)
		match mv.kind:
			"jet":
				var tgt: Vector3 = mv.target
				if not mv.dropped and k > 0.42:
					mv.dropped = true
					for b in 6:
						var bp: Vector3 = tgt + (mv.dir as Vector3) * (-9.0 + b * 3.0)
						bp.y = main.ground_y(bp.x, bp.z)
						var bomb := _mesh_node(_shell_mesh, Color(0.2, 0.2, 0.2), 0.0)
						movers.append({"node": bomb, "from": pos + (mv.dir as Vector3) * (b * 2.0), "to": bp,
							"t": -b * 0.12, "dur": 1.1, "kind": "shell", "team": mv.team, "dmg": 230.0, "radius": 5.0})
						bomb.visible = false
			"shell":
				pass
			"missile":
				pos.y += sin(k * PI) * mv.arc
			"crate":
				pass
		var d := pos - node.position
		if mv.kind != "crate" and d.length_squared() > 0.0001 and absf(d.normalized().y) < 0.995:
			node.look_at_from_position(node.position, pos, Vector3.UP, true)
		node.position = pos
		if k >= 1.0:
			match mv.kind:
				"shell":
					explosion(to, 1.0)
					main.area_damage(to, mv.radius, mv.dmg, mv.team)
				"missile":
					explosion(to, 3.5)
					for b in 8:
						var off := Vector3(randf_range(-10, 10), 0, randf_range(-10, 10))
						explosion(to + off, 1.4)
					main.area_damage(to, 20.0, 2600.0, mv.team)
				"crate":
					temps.append([node, 8.0, "plain", 8.0])
					movers.remove_at(i)
					continue
			node.queue_free()
			movers.remove_at(i)
