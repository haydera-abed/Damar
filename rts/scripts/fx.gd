class_name Fx
extends Node3D
## المؤثرات: طلقات، قذائف، صواريخ، انفجارات، وعلامات الأوامر.

var main: Node
var projectiles: Array = []
var temps: Array = []   # [node, time_left, kind, total]

var _tracer_mesh: BoxMesh
var _shell_mesh: SphereMesh
var _rocket_mesh: BoxMesh
var _flash_mesh: SphereMesh
var _quad: QuadMesh
var _fire_mat: StandardMaterial3D
var _smoke_mat: StandardMaterial3D
var _fire_grad: Gradient
var _smoke_grad: Gradient
var _scale_curve: Curve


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
	_quad.material = _fire_mat
	_fire_grad = Gradient.new()
	_fire_grad.set_color(0, Color(1.0, 0.9, 0.5, 1.0))
	_fire_grad.set_color(1, Color(0.6, 0.1, 0.0, 0.0))
	_fire_grad.add_point(0.35, Color(1.0, 0.45, 0.1, 0.9))
	_smoke_grad = Gradient.new()
	_smoke_grad.set_color(0, Color(0.25, 0.23, 0.2, 0.7))
	_smoke_grad.set_color(1, Color(0.3, 0.3, 0.3, 0.0))
	_scale_curve = Curve.new()
	_scale_curve.add_point(Vector2(0, 0.4))
	_scale_curve.add_point(Vector2(0.3, 1.0))
	_scale_curve.add_point(Vector2(1, 1.3))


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


func _mesh_node(mesh: Mesh, c: Color, emit: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Models.mat(c, 1.0, 0.0, emit, true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## إطلاق: الضرر يطبق عند الوصول
func shot(from: Vector3, to: Vector3, kind: String, target, dmg: float, attacker) -> void:
	_flash(from, 0.06, Color(1.0, 0.85, 0.4))
	match kind:
		"bullet":
			var mi := _mesh_node(_tracer_mesh, Color(1.0, 0.9, 0.5), 4.0)
			var len := from.distance_to(to)
			mi.position = (from + to) * 0.5
			mi.look_at_from_position(mi.position, to, Vector3.UP)
			mi.scale = Vector3(1, 1, len)
			temps.append([mi, 0.05, "plain", 0.05])
			main.apply_hit(target, dmg, attacker)
		"shell":
			var mi := _mesh_node(_shell_mesh, Color(1.0, 0.7, 0.3), 5.0)
			mi.position = from
			projectiles.append({"node": mi, "from": from, "to": to, "t": 0.0,
				"dur": from.distance_to(to) / 55.0, "arc": 0.4, "target": target, "dmg": dmg,
				"attacker": attacker, "boom": 0.7})
		"rocket":
			var mi := _mesh_node(_rocket_mesh, Color(1.0, 0.95, 0.8), 2.0)
			mi.position = from
			var trail := CPUParticles3D.new()
			trail.mesh = _quad
			trail.material_override = _smoke_mat
			trail.amount = 24
			trail.lifetime = 0.6
			trail.local_coords = false
			trail.direction = Vector3(0, 1, 0)
			trail.spread = 30.0
			trail.initial_velocity_min = 0.2
			trail.initial_velocity_max = 0.6
			trail.gravity = Vector3(0, 0.5, 0)
			trail.scale_amount_min = 0.4
			trail.scale_amount_max = 0.7
			trail.scale_amount_curve = _scale_curve
			trail.color_ramp = _smoke_grad
			mi.add_child(trail)
			projectiles.append({"node": mi, "from": from, "to": to, "t": 0.0,
				"dur": from.distance_to(to) / 28.0, "arc": 1.6, "target": target, "dmg": dmg,
				"attacker": attacker, "boom": 0.9})


func _flash(p: Vector3, life: float, c: Color) -> void:
	var mi := _mesh_node(_flash_mesh, c, 6.0)
	mi.position = p
	temps.append([mi, life, "plain", life])


func explosion(p: Vector3, size: float) -> void:
	var fire := _burst(p, _fire_mat, _fire_grad, int(14 + 18 * size), 0.55 + 0.25 * size,
		Vector2(3.0, 8.0) * size, Vector2(0.9, 1.7) * size, Vector3(0, 1.5, 0))
	fire.emitting = true
	var smoke := _burst(p + Vector3(0, 0.5, 0), _smoke_mat, _smoke_grad, int(8 + 10 * size), 1.4 + 0.6 * size,
		Vector2(0.8, 2.5) * size, Vector2(1.4, 2.6) * size, Vector3(0, 2.2, 0))
	smoke.emitting = true
	var fl := _mesh_node(_flash_mesh, Color(1.0, 0.75, 0.35), 8.0)
	fl.position = p + Vector3(0, 0.6, 0)
	fl.scale = Vector3.ONE * (1.5 + size * 2.5)
	temps.append([fl, 0.12, "shrink", 0.12])
	temps.append([fire, 1.2 + size, "plain", 1.0])
	temps.append([smoke, 2.4 + size, "plain", 1.0])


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


## علامة مكان الأمر
func marker(p: Vector3, c: Color) -> void:
	var r := Models.ring(1.2)
	r.material_override = Models.mat(c, 1.0, 0.0, 0.0, true)
	r.position = Vector3(p.x, 0.12, p.z)
	add_child(r)
	temps.append([r, 0.45, "shrink", 0.45])


func _process(delta: float) -> void:
	for i in range(temps.size() - 1, -1, -1):
		var t: Array = temps[i]
		t[1] -= delta
		if t[2] == "shrink" and t[1] > 0.0:
			var n: Node3D = t[0]
			n.scale = n.scale * (1.0 - delta * 3.0)
		if t[1] <= 0.0:
			(t[0] as Node).queue_free()
			temps.remove_at(i)
	for i in range(projectiles.size() - 1, -1, -1):
		var pr: Dictionary = projectiles[i]
		pr.t += delta
		var target = pr.target
		if Entity.valid(target):
			pr.to = target.position + Vector3(0, 1.0, 0)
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
			explosion(to, 0.25 * pr.boom)
			node.queue_free()
			projectiles.remove_at(i)
