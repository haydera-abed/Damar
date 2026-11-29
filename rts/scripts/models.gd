class_name Models
extends RefCounted
## نماذج ثلاثية الأبعاد مبنية بالكود (بلا ملفات خارجية) — منخفضة المضلعات ومناسبة للهاتف.

static var _mats := {}
static var _meshes := {}

const DARK := Color(0.11, 0.11, 0.1)
const METAL := Color(0.42, 0.43, 0.44)
const CONCRETE := Color(0.55, 0.54, 0.5)
const OLIVE := Color(0.3, 0.33, 0.22)
const SKIN := Color(0.82, 0.64, 0.48)
const GLASS := Color(0.35, 0.65, 0.9)
const HAZARD := Color(0.95, 0.75, 0.1)


static func mat(c: Color, rough := 0.75, metal := 0.1, emit := 0.0, unshaded := false) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f|%s" % [c.to_html(), rough, metal, emit, unshaded]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = m
	return m


static func box_mesh(s: Vector3) -> BoxMesh:
	var key := "b%s" % s
	if not _meshes.has(key):
		var m := BoxMesh.new()
		m.size = s
		_meshes[key] = m
	return _meshes[key]


static func cyl_mesh(rt: float, rb: float, h: float, seg := 12) -> CylinderMesh:
	var key := "c%.2f_%.2f_%.2f_%d" % [rt, rb, h, seg]
	if not _meshes.has(key):
		var m := CylinderMesh.new()
		m.top_radius = rt
		m.bottom_radius = rb
		m.height = h
		m.radial_segments = seg
		m.rings = 1
		_meshes[key] = m
	return _meshes[key]


static func sphere_mesh(r: float, seg := 10) -> SphereMesh:
	var key := "s%.2f_%d" % [r, seg]
	if not _meshes.has(key):
		var m := SphereMesh.new()
		m.radius = r
		m.height = r * 2.0
		m.radial_segments = seg
		m.rings = maxi(seg / 2, 3)
		_meshes[key] = m
	return _meshes[key]


static func prism_mesh(s: Vector3) -> PrismMesh:
	var key := "p%s" % s
	if not _meshes.has(key):
		var m := PrismMesh.new()
		m.size = s
		_meshes[key] = m
	return _meshes[key]


static func add(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func box(p: Node3D, s: Vector3, pos: Vector3, c: Color, rot := Vector3.ZERO, metal := 0.15, emit := 0.0) -> MeshInstance3D:
	return add(p, box_mesh(s), mat(c, 0.7, metal, emit), pos, rot)


static func cyl(p: Node3D, r: float, h: float, pos: Vector3, c: Color, rot := Vector3.ZERO, rt := -1.0, seg := 12) -> MeshInstance3D:
	return add(p, cyl_mesh(r if rt < 0.0 else rt, r, h, seg), mat(c, 0.6, 0.25), pos, rot)


static func ball(p: Node3D, r: float, pos: Vector3, c: Color, emit := 0.0) -> MeshInstance3D:
	return add(p, sphere_mesh(r), mat(c, 0.7, 0.0, emit), pos)


static func pivot(p: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	p.add_child(n)
	return n


static func vehicle_color(tc: Color) -> Color:
	return tc.lerp(Color(0.3, 0.31, 0.25), 0.5)


## حلقة التحديد تحت الوحدة
static func ring(r: float) -> MeshInstance3D:
	var t := TorusMesh.new()
	t.inner_radius = r
	t.outer_radius = r + 0.14
	t.rings = 24
	t.ring_segments = 4
	var mi := MeshInstance3D.new()
	mi.mesh = t
	mi.material_override = mat(Color(0.3, 1.0, 0.4), 1.0, 0.0, 0.0, true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = 0.08
	mi.scale.y = 0.3
	return mi


## إطار التحديد حول المبنى
static func rect_ring(w: float, d: float) -> Node3D:
	var n := Node3D.new()
	var m := mat(Color(0.3, 1.0, 0.4), 1.0, 0.0, 0.0, true)
	var t := 0.18
	for s: Array in [[Vector3(w, 0.1, t), Vector3(0, 0.35, -d / 2)], [Vector3(w, 0.1, t), Vector3(0, 0.35, d / 2)],
			[Vector3(t, 0.1, d), Vector3(-w / 2, 0.35, 0)], [Vector3(t, 0.1, d), Vector3(w / 2, 0.35, 0)]]:
		var mi := add(n, box_mesh(s[0]), m, s[1])
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


# ------------------------------------------------------------------ الوحدات

## يعيد {root, turret, muzzle, height, legs, load}
static func unit_model(kind: String, tc: Color) -> Dictionary:
	var root := Node3D.new()
	var d := {"root": root, "turret": null, "muzzle": Vector3(0, 1.2, 0.8), "height": 2.0, "legs": [], "load": null}
	var vc := vehicle_color(tc)
	match kind:
		"rifle", "rocket":
			var s := Node3D.new()
			s.scale = Vector3.ONE * 1.3
			root.add_child(s)
			for x in [-0.09, 0.09]:
				var leg := pivot(s, Vector3(x, 0.72, 0))
				box(leg, Vector3(0.15, 0.72, 0.2), Vector3(0, -0.36, 0), OLIVE.darkened(0.2))
				d.legs.append(leg)
			box(s, Vector3(0.44, 0.56, 0.27), Vector3(0, 1.0, 0), tc.lerp(OLIVE, 0.45))
			box(s, Vector3(0.46, 0.12, 0.29), Vector3(0, 0.78, 0), DARK)
			ball(s, 0.15, Vector3(0, 1.43, 0), SKIN)
			add(s, sphere_mesh(0.18), mat(OLIVE.darkened(0.15)), Vector3(0, 1.5, 0)).scale = Vector3(1, 0.6, 1)
			box(s, Vector3(0.07, 0.08, 0.7), Vector3(0.17, 1.02, 0.24), DARK, Vector3.ZERO, 0.4)
			if kind == "rocket":
				cyl(s, 0.09, 1.0, Vector3(-0.2, 1.3, 0.05), OLIVE, Vector3(PI / 2, 0, 0))
				ball(s, 0.08, Vector3(-0.2, 1.3, 0.58), Color(0.8, 0.2, 0.1))
				d.muzzle = Vector3(-0.26, 1.7, 0.9)
			else:
				d.muzzle = Vector3(0.22, 1.33, 0.8)
			d.height = 2.1
		"tank":
			for x in [-1.15, 1.15]:
				box(root, Vector3(0.6, 0.8, 3.6), Vector3(x, 0.42, 0), DARK)
				for z in [-1.2, -0.4, 0.4, 1.2]:
					cyl(root, 0.32, 0.64, Vector3(x, 0.36, z), METAL.darkened(0.3), Vector3(0, 0, PI / 2))
			box(root, Vector3(2.0, 0.7, 3.3), Vector3(0, 0.85, 0), vc)
			box(root, Vector3(2.0, 0.35, 0.8), Vector3(0, 0.95, 1.75), vc.darkened(0.1), Vector3(-0.45, 0, 0))
			box(root, Vector3(2.04, 0.12, 0.4), Vector3(0, 1.22, -1.2), tc, Vector3.ZERO, 0.1, 0.6)
			var tur := pivot(root, Vector3(0, 1.2, -0.15))
			box(tur, Vector3(1.4, 0.55, 1.7), Vector3(0, 0.28, 0), vc.lightened(0.08))
			box(tur, Vector3(1.0, 0.3, 0.6), Vector3(0, 0.3, 1.0), vc.lightened(0.04))
			cyl(tur, 0.11, 2.1, Vector3(0, 0.3, 2.1), DARK, Vector3(PI / 2, 0, 0))
			cyl(tur, 0.16, 0.4, Vector3(0, 0.3, 3.05), DARK, Vector3(PI / 2, 0, 0))
			cyl(tur, 0.3, 0.16, Vector3(-0.3, 0.62, -0.2), vc.darkened(0.15))
			box(tur, Vector3(1.44, 0.14, 0.5), Vector3(0, 0.38, -0.5), tc, Vector3.ZERO, 0.1, 0.6)
			d.turret = tur
			d.muzzle = Vector3(0, 0.3, 3.2)
			d.height = 2.2
		"jeep":
			for x in [-0.82, 0.82]:
				for z in [-0.85, 0.9]:
					cyl(root, 0.38, 0.3, Vector3(x, 0.38, z), DARK, Vector3(0, 0, PI / 2))
			box(root, Vector3(1.5, 0.55, 2.7), Vector3(0, 0.75, 0), vc)
			box(root, Vector3(1.5, 0.3, 0.8), Vector3(0, 1.1, 0.85), vc.darkened(0.1))
			box(root, Vector3(1.4, 0.5, 0.06), Vector3(0, 1.35, 0.45), GLASS.darkened(0.3), Vector3(-0.3, 0, 0))
			box(root, Vector3(1.54, 0.08, 0.3), Vector3(0, 1.04, -0.9), tc, Vector3.ZERO, 0.1, 0.6)
			var tur := pivot(root, Vector3(0, 1.1, -0.5))
			cyl(tur, 0.07, 0.5, Vector3(0, 0.25, 0), METAL)
			box(tur, Vector3(0.18, 0.18, 1.0), Vector3(0, 0.55, 0.35), DARK, Vector3.ZERO, 0.4)
			box(tur, Vector3(0.5, 0.35, 0.06), Vector3(0, 0.55, 0.0), METAL)
			d.turret = tur
			d.muzzle = Vector3(0, 0.55, 0.9)
			d.height = 1.9
		"harvester":
			for x in [-1.3, 1.3]:
				box(root, Vector3(0.55, 0.85, 3.4), Vector3(x, 0.43, 0), DARK)
			box(root, Vector3(2.2, 1.2, 3.0), Vector3(0, 1.15, -0.2), vc)
			box(root, Vector3(2.3, 0.18, 0.18), Vector3(0, 1.76, -1.6), HAZARD)
			box(root, Vector3(2.3, 0.18, 0.18), Vector3(0, 1.76, 1.2), HAZARD)
			box(root, Vector3(1.0, 0.9, 1.0), Vector3(0.6, 2.1, 1.0), vc.lightened(0.1))
			box(root, Vector3(0.9, 0.4, 0.05), Vector3(0.6, 2.25, 1.52), GLASS, Vector3.ZERO, 0.3, 0.4)
			box(root, Vector3(2.6, 0.5, 0.7), Vector3(0, 0.45, 1.85), METAL, Vector3(0.3, 0, 0), 0.5)
			box(root, Vector3(0.9, 0.12, 0.5), Vector3(-0.6, 1.85, 1.2), tc, Vector3.ZERO, 0.1, 0.6)
			var load := box(root, Vector3(1.8, 0.5, 1.9), Vector3(-0.1, 1.9, -0.7), Color(0.95, 0.72, 0.2), Vector3.ZERO, 0.4, 0.3)
			load.visible = false
			d.load = load
			d.height = 2.8
	return d


# ------------------------------------------------------------------ المباني

## يعيد {root, turret, spinner, muzzle, glow}
static func building_model(kind: String, size: Vector2i, tc: Color) -> Dictionary:
	var root := Node3D.new()
	var w := size.x * Data.CELL
	var dd := size.y * Data.CELL
	var d := {"root": root, "turret": null, "spinner": null, "muzzle": Vector3.ZERO, "glow": null}
	var wall := tc.lerp(Color(0.5, 0.49, 0.45), 0.7)
	var trim := tc
	box(root, Vector3(w - 0.2, 0.3, dd - 0.2), Vector3(0, 0.15, 0), CONCRETE.darkened(0.15))
	match kind:
		"hq":
			box(root, Vector3(w * 0.82, 3.0, dd * 0.7), Vector3(0, 1.8, -0.3), wall)
			box(root, Vector3(w * 0.84, 0.25, dd * 0.72), Vector3(0, 3.35, -0.3), wall.darkened(0.25))
			box(root, Vector3(w * 0.45, 1.6, dd * 0.38), Vector3(-0.8, 4.2, -0.8), wall.lightened(0.05))
			for i in 4:
				box(root, Vector3(0.9, 0.35, 0.06), Vector3(-2.4 + i * 1.6, 2.3, dd * 0.35 - 0.27), Color(1.0, 0.85, 0.5), Vector3.ZERO, 0.0, 1.2)
			box(root, Vector3(w * 0.84, 0.3, 0.1), Vector3(0, 1.2, dd * 0.35 - 0.25), trim, Vector3.ZERO, 0.1, 0.8)
			box(root, Vector3(2.2, 1.6, 0.6), Vector3(0, 0.95, dd * 0.35 + 0.0), wall.darkened(0.3))
			var sp := pivot(root, Vector3(2.0, 3.5, -1.5))
			cyl(sp, 0.12, 1.4, Vector3(0, 0.7, 0), METAL)
			add(sp, cyl_mesh(1.0, 0.25, 0.4, 14), mat(Color(0.85, 0.85, 0.85), 0.5, 0.3), Vector3(0, 1.6, 0.2), Vector3(-0.9, 0, 0))
			d.spinner = sp
			cyl(root, 0.06, 2.5, Vector3(-2.6, 6.0, -0.8), METAL)
			d.glow = ball(root, 0.15, Vector3(-2.6, 7.3, -0.8), Color(1, 0.2, 0.1), 3.0)
		"power":
			box(root, Vector3(w * 0.5, 1.6, dd * 0.75), Vector3(1.2, 1.1, 0), wall)
			for z in [-1.2, 1.2]:
				add(root, cyl_mesh(0.8, 1.15, 3.4, 14), mat(CONCRETE), Vector3(-1.3, 2.0, z))
				add(root, cyl_mesh(0.62, 0.62, 0.08, 14), mat(DARK), Vector3(-1.3, 3.72, z))
			d.glow = box(root, Vector3(0.6, 1.2, 0.6), Vector3(1.2, 2.4, 0), trim, Vector3.ZERO, 0.0, 2.5)
			box(root, Vector3(w * 0.52, 0.2, 0.1), Vector3(1.2, 1.6, dd * 0.375), trim, Vector3.ZERO, 0.1, 0.8)
			cyl(root, 0.18, 2.4, Vector3(0.0, 1.3, 0), METAL, Vector3(0, 0, PI / 2))
		"refinery":
			for x in [-2.3, -0.6]:
				cyl(root, 0.95, 3.8, Vector3(x, 2.2, -1.6), METAL.lightened(0.2), Vector3.ZERO, -1.0, 14)
				add(root, sphere_mesh(0.95, 14), mat(METAL.lightened(0.2), 0.5, 0.4), Vector3(x, 4.1, -1.6)).scale = Vector3(1, 0.4, 1)
			box(root, Vector3(3.0, 2.4, 2.6), Vector3(2.1, 1.5, -1.0), wall)
			box(root, Vector3(3.04, 0.25, 0.1), Vector3(2.1, 2.2, 0.32), trim, Vector3.ZERO, 0.1, 0.8)
			box(root, Vector3(w - 1.2, 0.12, 2.0), Vector3(0, 0.36, 1.6), Color(0.3, 0.3, 0.28))
			for i in 5:
				box(root, Vector3(0.5, 0.14, 0.2), Vector3(-2.6 + i * 1.3, 0.4, 2.55), HAZARD)
			cyl(root, 0.15, 3.6, Vector3(0.6, 1.8, -1.6), METAL, Vector3(0, 0, PI / 2))
			d.glow = ball(root, 0.14, Vector3(2.1, 2.9, -1.0), Color(1, 0.6, 0.1), 3.0)
		"barracks":
			box(root, Vector3(w * 0.8, 1.8, dd * 0.7), Vector3(0, 1.2, -0.2), wall.lerp(OLIVE, 0.35))
			add(root, prism_mesh(Vector3(w * 0.86, 1.1, dd * 0.76)), mat(OLIVE.darkened(0.1)), Vector3(0, 2.65, -0.2), Vector3(0, PI / 2, 0))
			box(root, Vector3(1.2, 1.3, 0.1), Vector3(0, 0.95, dd * 0.35 - 0.15), DARK)
			box(root, Vector3(w * 0.82, 0.2, 0.1), Vector3(0, 2.05, dd * 0.35 - 0.15), trim, Vector3.ZERO, 0.1, 0.8)
			cyl(root, 0.05, 3.4, Vector3(2.3, 2.0, 2.2), METAL)
			box(root, Vector3(0.05, 0.55, 0.9), Vector3(2.3, 3.4, 1.75), trim, Vector3.ZERO, 0.0, 0.5)
			for x in [-1.8, -1.2]:
				box(root, Vector3(0.5, 0.5, 0.5), Vector3(x, 0.55, 2.3), OLIVE.darkened(0.3))
		"factory":
			box(root, Vector3(w * 0.86, 3.2, dd * 0.72), Vector3(0, 1.9, -0.4), wall)
			add(root, prism_mesh(Vector3(w * 0.9, 1.2, dd * 0.76)), mat(wall.darkened(0.3)), Vector3(0, 4.1, -0.4), Vector3(0, PI / 2, 0))
			box(root, Vector3(3.6, 2.6, 0.12), Vector3(0, 1.6, dd * 0.36 - 0.35), DARK.lightened(0.08))
			for i in 4:
				box(root, Vector3(3.6, 0.06, 0.14), Vector3(0, 0.6 + i * 0.6, dd * 0.36 - 0.28), METAL.darkened(0.2))
			box(root, Vector3(w * 0.88, 0.3, 0.1), Vector3(0, 3.1, dd * 0.36 - 0.35), trim, Vector3.ZERO, 0.1, 0.8)
			cyl(root, 0.4, 2.5, Vector3(-2.6, 4.6, -2.2), METAL.darkened(0.2))
			d.glow = box(root, Vector3(0.3, 0.3, 0.1), Vector3(2.2, 2.9, dd * 0.36 - 0.3), HAZARD, Vector3.ZERO, 0.0, 3.0)
		"turret":
			add(root, cyl_mesh(1.35, 1.6, 1.1, 10), mat(CONCRETE), Vector3(0, 0.75, 0))
			add(root, cyl_mesh(1.42, 1.42, 0.16, 10), mat(trim, 0.7, 0.1, 0.6), Vector3(0, 1.2, 0))
			var tur := pivot(root, Vector3(0, 1.3, 0))
			box(tur, Vector3(1.3, 0.75, 1.5), Vector3(0, 0.38, 0), wall.darkened(0.2))
			box(tur, Vector3(1.0, 0.4, 0.6), Vector3(0, 0.5, 0.9), wall.darkened(0.3))
			for x in [-0.25, 0.25]:
				cyl(tur, 0.1, 2.0, Vector3(x, 0.45, 1.9), DARK, Vector3(PI / 2, 0, 0))
			d.turret = tur
			d.muzzle = Vector3(0, 0.45, 2.9)
	return d
