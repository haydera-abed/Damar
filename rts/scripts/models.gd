class_name Models
extends RefCounted
## النماذج ثلاثية الأبعاد مبنية بالكود مع خامات حقيقية (Poly Haven CC0): معدن مطلي، خرسانة، صفيح مموج.

static var _mats := {}
static var _meshes := {}
static var _tex := {}

const DARK := Color(0.1, 0.1, 0.09)
const METAL := Color(0.45, 0.46, 0.47)
const CONCRETE := Color(0.72, 0.68, 0.6)
const OLIVE := Color(0.33, 0.35, 0.24)
const KHAKI := Color(0.62, 0.55, 0.4)
const SKIN := Color(0.8, 0.62, 0.46)
const GLASS := Color(0.2, 0.3, 0.38)
const HAZARD := Color(0.95, 0.72, 0.08)
const SAND_BAG := Color(0.62, 0.56, 0.42)


# ------------------------------------------------------------------ المواد

static func tex(name: String, map: String) -> Texture2D:
	var key := name + "/" + map
	if not _tex.has(key):
		var p := "res://assets/textures/%s/%s.jpg" % [name, map]
		if not ResourceLoader.exists(p):
			# بعض الخامات بلا خريطة نتوءات/خشونة: نستعير خريطة خامة مشابهة بدل الخطأ
			p = "res://assets/textures/%s/%s.jpg" % [{"nor": "rocky_trail", "arm": "concrete_wall_008"}.get(map, name), map]
		_tex[key] = load(p) if ResourceLoader.exists(p) else null
	return _tex[key]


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


## مادة بخامة حقيقية (إسقاط ثلاثي المحاور فلا تحتاج إحداثيات UV)
static func tmat(tname: String, tint: Color, scale := 0.5, metal := 0.1) -> StandardMaterial3D:
	var key := "T%s|%s|%.2f|%.2f" % [tname, tint.to_html(), scale, metal]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex(tname, "diff")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = tex(tname, "nor")
	m.roughness_texture = tex(tname, "arm")
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = 1.0
	m.metallic = metal
	m.uv1_triplanar = true
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE * scale
	_mats[key] = m
	return m


## درع عسكري واقعي (shaders/armor.gdshader): فولاذ مُخدّش بتمويه الجيش واتساخ
static func armor_mat(c: Color, camo := 1.0, metal := 0.35, wear := 1.0, tname := "metal_plate", dust := false) -> ShaderMaterial:
	var key := "A%s|%.2f|%.2f|%.2f|%s|%s" % [c.to_html(), camo, metal, wear, tname, dust]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/armor.gdshader")
	m.set_shader_parameter("albedo_tex", tex(tname, "diff"))
	m.set_shader_parameter("normal_tex", tex(tname, "nor"))
	var arm := tname if ResourceLoader.exists("res://assets/textures/%s/arm.jpg" % tname) else "metal_plate"
	m.set_shader_parameter("rough_tex", tex(arm, "arm"))
	m.set_shader_parameter("paint", Vector3(c.r, c.g, c.b))
	var c2 := c.darkened(0.3).lerp(Color(0.25, 0.22, 0.15), 0.25)
	var c3 := c.darkened(0.55)
	m.set_shader_parameter("camo2", Vector3(c2.r, c2.g, c2.b))
	m.set_shader_parameter("camo3", Vector3(c3.r, c3.g, c3.b))
	m.set_shader_parameter("camo_amt", camo)
	m.set_shader_parameter("metal", metal)
	m.set_shader_parameter("wear", wear)
	m.set_shader_parameter("seed", randf() * 10.0)
	m.set_shader_parameter("height_dust", dust)
	_mats[key] = m
	return m


## لون طلاء دفاعات الجيش من لون تمويهه (مكتوم وواقعي)
static func faction_paint(f: int) -> Color:
	var cm: Color = Data.FACTIONS[f].camo
	var c := Color(cm.r, cm.g, cm.b)
	return c.lerp(Color(0.42, 0.41, 0.33), 0.45).darkened(0.12)


static func paint(c: Color) -> StandardMaterial3D:
	return tmat("metal_plate", c.lightened(0.25), 0.9, 0.3)


static func concrete(c := CONCRETE) -> StandardMaterial3D:
	return tmat("concrete_wall_008", c, 0.35, 0.0)


static func roof(c := Color(0.75, 0.75, 0.72)) -> StandardMaterial3D:
	return tmat("corrugated_iron", c, 0.6, 0.4)


# ------------------------------------------------------------------ الأشكال

## صندوق بحواف مشطوفة (كألواح الدرع الملحومة): وجوه رئيسية + شطوف الحواف + مثلثات الزوايا
static func bevel_box_mesh(sz: Vector3, b: float) -> ArrayMesh:
	var key := "bb%s|%.3f" % [sz, b]
	if _meshes.has(key):
		return _meshes[key]
	var h := sz * 0.5
	var c := {}
	for sx in [-1, 1]:
		for sy in [-1, 1]:
			for sz2 in [-1, 1]:
				var k := Vector3i(sx, sy, sz2)
				c[k] = [Vector3(sx * h.x, sy * (h.y - b), sz2 * (h.z - b)), Vector3(sx * (h.x - b), sy * h.y, sz2 * (h.z - b)),
					Vector3(sx * (h.x - b), sy * (h.y - b), sz2 * h.z)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var polys: Array = []
	# الوجوه الرئيسية
	for ax in 3:
		for sg in [-1, 1]:
			var pts: Array = []
			for u in [-1, 1]:
				for v in [-1, 1]:
					var k := Vector3i(sg, u, v) if ax == 0 else (Vector3i(u, sg, v) if ax == 1 else Vector3i(u, v, sg))
					pts.append(c[k][ax])
			polys.append([pts[0], pts[1], pts[3], pts[2]])
	# شطوف الحواف: حافة موازية للمحور ax بين الوجهين a1 و a2
	for ax in 3:
		var a1 := (ax + 1) % 3
		var a2 := (ax + 2) % 3
		for s1 in [-1, 1]:
			for s2 in [-1, 1]:
				var k0 := Vector3i.ZERO
				var k1 := Vector3i.ZERO
				k0[a1] = s1
				k0[a2] = s2
				k0[ax] = -1
				k1 = k0
				k1[ax] = 1
				polys.append([c[k0][a1], c[k0][a2], c[k1][a2], c[k1][a1]])
	# مثلثات الزوايا
	for k in c:
		polys.append([c[k][0], c[k][1], c[k][2]])
	for poly in polys:
		var cen := Vector3.ZERO
		for q in poly:
			cen += q
		cen /= poly.size()
		var n: Vector3 = (poly[1] - poly[0]).cross(poly[2] - poly[0]).normalized()
		if n.dot(cen) < 0.0:
			poly.reverse()
			n = -n
		for i in range(1, poly.size() - 1):
			for q in [poly[0], poly[i + 1], poly[i]]:
				st.set_normal(n)
				var an := n.abs()
				var uv := Vector2(q.z, q.y) if an.x >= an.y and an.x >= an.z else (Vector2(q.x, q.z) if an.y >= an.z else Vector2(q.x, q.y))
				st.set_uv(uv * 0.5)
				st.add_vertex(q)
	st.generate_tangents()
	var m := st.commit()
	_meshes[key] = m
	return m


## صندوق مشطوف الحواف (مثل bx)
static func bbx(p: Node3D, s: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var b := clampf(minf(s.x, minf(s.y, s.z)) * 0.18, 0.01, 0.09)
	return add(p, bevel_box_mesh(s, b), m, pos, rot)


static func box_mesh(s: Vector3) -> BoxMesh:
	var key := "b%s" % s
	if not _meshes.has(key):
		var m := BoxMesh.new()
		m.size = s
		_meshes[key] = m
	return _meshes[key]


static func cyl_mesh(rt: float, rb: float, h: float, seg := 12) -> CylinderMesh:
	var key := "c%.3f_%.3f_%.3f_%d" % [rt, rb, h, seg]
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
	var key := "s%.3f_%d" % [r, seg]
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


static func bx(p: Node3D, s: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	return add(p, box_mesh(s), m, pos, rot)


static func box(p: Node3D, s: Vector3, pos: Vector3, c: Color, rot := Vector3.ZERO, metal := 0.15, emit := 0.0) -> MeshInstance3D:
	return add(p, box_mesh(s), mat(c, 0.7, metal, emit), pos, rot)


static func cy(p: Node3D, r: float, h: float, pos: Vector3, m: Material, rot := Vector3.ZERO, rt := -1.0, seg := 12) -> MeshInstance3D:
	return add(p, cyl_mesh(r if rt < 0.0 else rt, r, h, seg), m, pos, rot)


static func cyl(p: Node3D, r: float, h: float, pos: Vector3, c: Color, rot := Vector3.ZERO, rt := -1.0, seg := 12) -> MeshInstance3D:
	return cy(p, r, h, pos, mat(c, 0.6, 0.25), rot, rt, seg)


static func ball(p: Node3D, r: float, pos: Vector3, c: Color, emit := 0.0) -> MeshInstance3D:
	return add(p, sphere_mesh(r), mat(c, 0.7, 0.0, emit), pos)


static func pivot(p: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	p.add_child(n)
	return n


static func vehicle_color(tc: Color) -> Color:
	return tc.lerp(Color(0.42, 0.42, 0.34), 0.5)


static func sandbags(p: Node3D, from: Vector3, to: Vector3) -> void:
	var d := to - from
	var count := maxi(2, int(d.length() / 0.55))
	var ang := atan2(d.x, d.z)
	var m := mat(SAND_BAG, 0.95)
	for row in 2:
		for i in count:
			var t := (i + 0.5 * row) / count
			if t > 1.0:
				continue
			var mi := add(p, sphere_mesh(0.3, 6), m, from + d * t + Vector3(0, 0.18 + row * 0.26, 0), Vector3(0, ang, 0))
			mi.scale = Vector3(0.95, 0.5, 1.6)


## حلقة تحديد ناعمة متوهجة تنبض (shaders/sel_ring.gdshader)
static func _sel_quad(half: Vector2, shape: int, width: float) -> MeshInstance3D:
	var pm := PlaneMesh.new()
	var pad := width * 4.0 + 0.7
	pm.size = (half + Vector2(pad, pad)) * 2.0
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/sel_ring.gdshader")
	m.set_shader_parameter("shape", shape)
	m.set_shader_parameter("half_size", half)
	m.set_shader_parameter("width", width)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = 0.12
	return mi


static func ring(r: float) -> MeshInstance3D:
	return _sel_quad(Vector2(r, r), 0, 0.085)


static func rect_ring(w: float, d: float) -> Node3D:
	var mi := _sel_quad(Vector2(w, d) * 0.5, 1, 0.16)
	mi.position.y = 0.35
	return mi


# ------------------------------------------------------------------ الوحدات

## يعيد {root, turret, muzzle, height, legs, load, rotor, tail_rotor}
const FALLBACK := {"heavy_tank": "tank", "artillery": "tank", "flak_tank": "tank", "old_tank": "tank",
	"mlrs": "harvester", "technical": "jeep", "buggy": "jeep", "quad": "jeep",
	"conscript": "rifle", "militia": "rifle", "rpg_militia": "rocket",
	"sniper": "rifle", "shock_trooper": "rifle", "flamer": "rifle", "mortar": "rocket",
	"apc": "jeep", "drone": "heli", "gunship": "heli", "laser_tank": "tank", "missile_carrier": "harvester",
	"tank_destroyer": "tank", "mountain_tank": "tank", "lightning_aa": "tank", "eagle_tank_hunter": "jeep"}


static func base_kind(kind: String) -> String:
	return Data.UNITS.get(kind, {}).get("model", kind)


static func unit_model(kind: String, tc: Color) -> Dictionary:
	var ud: Dictionary = Data.UNITS.get(kind, {})
	if ud.has("model"):
		var hd := unit_model(ud.model, tc)
		(hd.root as Node3D).scale *= float(ud.get("scale", 1.0))
		hd.height = float(hd.get("height", 2.0)) * float(ud.get("scale", 1.0))
		hd.muzzle = (hd.get("muzzle", Vector3.ZERO) as Vector3)
		return hd
	var gen := _generated_unit(kind, tc)
	if not gen.is_empty():
		return gen
	if kind in ["fighter", "bomber"]:
		# نموذج احتياطي للطائرات النفاثة
		var jr := Node3D.new()
		var jm := jet_model(tc)
		jm.scale = Vector3.ONE * (1.0 if kind == "fighter" else 1.5)
		jr.add_child(jm)
		return {"root": jr, "turret": null, "muzzle": Vector3(0, 0, 3), "height": 1.5, "legs": [], "load": null,
			"rotor": null, "tail_rotor": null, "blade": null, "anim": null}
	if FALLBACK.has(kind):
		var d := unit_model(FALLBACK[kind], tc)
		if kind in ["heavy_tank", "artillery"]:
			(d.root as Node3D).scale = Vector3.ONE * 1.15
		elif kind in ["quad"]:
			(d.root as Node3D).scale = Vector3.ONE * 0.7
		return d
	var root := Node3D.new()
	var d := {"root": root, "turret": null, "muzzle": Vector3(0, 1.2, 0.8), "height": 2.0, "legs": [],
		"load": null, "rotor": null, "tail_rotor": null, "blade": null, "anim": null}
	var vc := vehicle_color(tc)
	var pm := paint(vc)
	var pm_dark := paint(vc.darkened(0.25))
	var track := tmat("metal_plate", Color(0.22, 0.22, 0.21), 1.4, 0.5)
	var rubber := mat(Color(0.08, 0.08, 0.08), 0.9)
	var stripe := mat(tc, 0.6, 0.1, 0.5)
	match kind:
		"rifle", "rocket":
			var s := Node3D.new()
			s.scale = Vector3.ONE * 1.35
			root.add_child(s)
			var uni := tc.lerp(KHAKI, 0.55)
			for x in [-0.1, 0.1]:
				var leg := pivot(s, Vector3(x, 0.72, 0))
				box(leg, Vector3(0.15, 0.72, 0.2), Vector3(0, -0.36, 0), KHAKI.darkened(0.3))
				box(leg, Vector3(0.16, 0.14, 0.26), Vector3(0, -0.68, 0.03), DARK)
				d.legs.append(leg)
			box(s, Vector3(0.44, 0.56, 0.27), Vector3(0, 1.0, 0), uni)
			box(s, Vector3(0.48, 0.3, 0.3), Vector3(0, 1.08, 0.0), OLIVE.darkened(0.2))   # سترة
			box(s, Vector3(0.36, 0.4, 0.2), Vector3(0, 1.05, -0.22), OLIVE.darkened(0.35)) # حقيبة
			box(s, Vector3(0.46, 0.08, 0.29), Vector3(0, 0.76, 0), DARK)
			for x in [-0.28, 0.28]:
				box(s, Vector3(0.12, 0.48, 0.14), Vector3(x, 0.98, 0.08), uni.darkened(0.1), Vector3(-0.4, 0, 0))
			ball(s, 0.14, Vector3(0, 1.42, 0), SKIN)
			add(s, sphere_mesh(0.18), mat(OLIVE.darkened(0.1)), Vector3(0, 1.49, 0)).scale = Vector3(1.05, 0.62, 1.1)
			box(s, Vector3(0.06, 0.08, 0.75), Vector3(0.16, 1.05, 0.3), DARK, Vector3.ZERO, 0.4)
			if kind == "rocket":
				cyl(s, 0.1, 1.1, Vector3(-0.22, 1.32, 0.05), OLIVE.darkened(0.1), Vector3(PI / 2, 0, 0))
				cyl(s, 0.12, 0.2, Vector3(-0.22, 1.32, 0.62), DARK, Vector3(PI / 2, 0, 0))
				ball(s, 0.08, Vector3(-0.22, 1.32, 0.68), Color(0.7, 0.2, 0.1))
				d.muzzle = Vector3(-0.3, 1.78, 0.95)
			else:
				d.muzzle = Vector3(0.22, 1.42, 0.95)
			d.height = 2.2
		"tank":
			for sx in [-1, 1]:
				bx(root, Vector3(0.52, 0.72, 3.7), Vector3(sx * 1.17, 0.42, 0), track)
				for i in 6:
					cy(root, 0.29, 0.1, Vector3(sx * 1.44, 0.34, -1.45 + i * 0.58), pm_dark, Vector3(0, 0, PI / 2), -1.0, 10)
				cy(root, 0.24, 0.12, Vector3(sx * 1.44, 0.56, 1.75), pm_dark, Vector3(0, 0, PI / 2), -1.0, 10)
				bx(root, Vector3(0.06, 0.42, 2.9), Vector3(sx * 1.5, 0.7, -0.1), pm)          # تنورة جانبية
				bx(root, Vector3(0.5, 0.06, 3.9), Vector3(sx * 1.22, 0.95, 0), pm_dark)       # رفرف
			bx(root, Vector3(2.0, 0.55, 3.5), Vector3(0, 0.72, 0), pm)
			bx(root, Vector3(2.0, 0.14, 1.1), Vector3(0, 0.92, 1.55), pm, Vector3(-0.32, 0, 0))
			bx(root, Vector3(2.0, 0.22, 1.5), Vector3(0, 1.08, -0.95), pm_dark)
			for x in [-0.55, 0.55]:
				bx(root, Vector3(0.5, 0.12, 0.6), Vector3(x, 1.24, -1.2), mat(DARK.lightened(0.05), 0.5, 0.6))
			bx(root, Vector3(0.6, 0.3, 0.4), Vector3(0.75, 1.15, -1.65), pm_dark)        # صندوق عدة
			var tur := pivot(root, Vector3(0, 1.18, -0.25))
			bx(tur, Vector3(1.5, 0.52, 1.7), Vector3(0, 0.27, -0.1), pm)
			for sx in [-1, 1]:
				bx(tur, Vector3(0.62, 0.48, 0.95), Vector3(sx * 0.42, 0.25, 0.85), pm, Vector3(0, -sx * 0.38, 0))
				for k in 3:
					cy(tur, 0.05, 0.22, Vector3(sx * 0.78, 0.42, 0.35 + k * 0.12), mat(DARK), Vector3(PI / 2.6, 0, sx * 0.3))
			bx(tur, Vector3(1.3, 0.42, 0.7), Vector3(0, 0.24, -1.2), pm_dark)              # خزانة خلفية
			bx(tur, Vector3(0.62, 0.46, 0.32), Vector3(0, 0.26, 1.18), pm_dark)             # درع المدفع
			cy(tur, 0.1, 2.6, Vector3(0, 0.27, 2.55), mat(DARK.lightened(0.08), 0.5, 0.5), Vector3(PI / 2, 0, 0))
			cy(tur, 0.14, 0.38, Vector3(0, 0.27, 3.7), mat(DARK, 0.5, 0.5), Vector3(PI / 2, 0, 0))
			cy(tur, 0.27, 0.22, Vector3(0.38, 0.62, -0.35), pm_dark)                       # قبة القائد
			box(tur, Vector3(0.06, 0.06, 0.5), Vector3(0.38, 0.82, -0.15), DARK)
			cy(tur, 0.012, 2.0, Vector3(-0.55, 1.4, -1.25), mat(DARK), Vector3(-0.12, 0, 0), -1.0, 4)
			bx(tur, Vector3(1.54, 0.12, 0.45), Vector3(0, 0.33, -0.55), stripe)
			d.turret = tur
			d.muzzle = Vector3(0, 0.27, 3.95)
			d.height = 2.4
		"jeep":
			for sx in [-1, 1]:
				for z in [-0.95, 1.0]:
					cy(root, 0.44, 0.34, Vector3(sx * 0.88, 0.44, z), rubber, Vector3(0, 0, PI / 2), -1.0, 12)
					cy(root, 0.22, 0.36, Vector3(sx * 0.88, 0.44, z), pm_dark, Vector3(0, 0, PI / 2), -1.0, 8)
			bx(root, Vector3(1.75, 0.6, 3.0), Vector3(0, 0.88, 0), pm)
			bx(root, Vector3(1.7, 0.25, 1.0), Vector3(0, 1.2, 1.1), pm, Vector3(-0.12, 0, 0))
			bx(root, Vector3(1.65, 0.65, 1.2), Vector3(0, 1.48, -0.1), pm)
			bx(root, Vector3(1.5, 0.42, 0.06), Vector3(0, 1.55, 0.52), mat(GLASS, 0.15, 0.5), Vector3(-0.25, 0, 0))
			for sx in [-1, 1]:
				bx(root, Vector3(0.06, 0.32, 0.8), Vector3(sx * 0.83, 1.55, -0.1), mat(GLASS, 0.15, 0.5))
			bx(root, Vector3(1.8, 0.2, 0.2), Vector3(0, 0.75, 1.55), mat(DARK, 0.6, 0.4))
			bx(root, Vector3(1.78, 0.1, 0.35), Vector3(0, 1.15, -1.2), stripe)
			var tur := pivot(root, Vector3(0, 1.82, -0.2))
			cy(tur, 0.35, 0.12, Vector3(0, 0.05, 0), pm_dark)
			bx(tur, Vector3(0.7, 0.45, 0.06), Vector3(0, 0.35, 0.25), pm_dark)
			box(tur, Vector3(0.14, 0.16, 1.1), Vector3(0, 0.38, 0.6), DARK, Vector3.ZERO, 0.5)
			d.turret = tur
			d.muzzle = Vector3(0, 0.38, 1.2)
			d.height = 2.4
		"harvester":
			for sx in [-1, 1]:
				for z in [-1.4, -0.4, 1.3]:
					cy(root, 0.46, 0.36, Vector3(sx * 1.0, 0.46, z), rubber, Vector3(0, 0, PI / 2), -1.0, 12)
			bx(root, Vector3(1.9, 0.35, 4.2), Vector3(0, 0.85, 0), pm_dark)
			bx(root, Vector3(2.0, 1.25, 1.3), Vector3(0, 1.55, 1.45), pm)
			bx(root, Vector3(1.8, 0.5, 0.06), Vector3(0, 1.85, 2.11), mat(GLASS, 0.15, 0.5))
			bx(root, Vector3(2.05, 0.2, 0.15), Vector3(0, 0.85, 2.15), mat(DARK, 0.6, 0.4))
			bx(root, Vector3(2.1, 0.12, 2.7), Vector3(0, 1.08, -0.65), pm_dark)
			for sx in [-1, 1]:
				bx(root, Vector3(0.08, 0.7, 2.7), Vector3(sx * 1.02, 1.45, -0.65), pm)
			bx(root, Vector3(2.1, 0.7, 0.08), Vector3(0, 1.45, -2.0), pm)
			bx(root, Vector3(2.04, 0.14, 0.4), Vector3(0, 2.25, 1.2), stripe)
			var load := Node3D.new()
			root.add_child(load)
			var crate := tmat("metal_plate", Color(0.55, 0.45, 0.25), 1.0, 0.1)
			for i in 4:
				bx(load, Vector3(0.85, 0.65, 0.95), Vector3(-0.45 + (i % 2) * 0.9, 1.5, -1.2 + (i / 2) * 1.05), crate)
			load.visible = false
			d.load = load
			d.height = 2.6
		"dozer":
			for sx in [-1, 1]:
				bx(root, Vector3(0.55, 0.7, 3.0), Vector3(sx * 1.05, 0.4, -0.2), track)
				for i in 4:
					cy(root, 0.26, 0.1, Vector3(sx * 1.34, 0.33, -1.3 + i * 0.7), pm_dark, Vector3(0, 0, PI / 2), -1.0, 8)
			var yellow := paint(HAZARD.lerp(vc, 0.25))
			bx(root, Vector3(1.6, 0.7, 2.6), Vector3(0, 0.95, -0.4), yellow)
			bx(root, Vector3(1.3, 1.0, 1.1), Vector3(0, 1.75, -0.75), yellow)
			bx(root, Vector3(1.22, 0.55, 1.12), Vector3(0, 1.95, -0.75), mat(GLASS, 0.15, 0.5))
			bx(root, Vector3(1.4, 0.08, 1.2), Vector3(0, 2.3, -0.75), yellow)
			cy(root, 0.08, 0.9, Vector3(0.55, 1.7, 0.4), mat(DARK, 0.5, 0.5))
			var blade := pivot(root, Vector3(0, 0.55, 1.6))
			bx(blade, Vector3(2.8, 0.95, 0.18), Vector3(0, 0.1, 0.0), paint(METAL), Vector3(-0.15, 0, 0))
			bx(blade, Vector3(2.8, 0.12, 0.3), Vector3(0, -0.35, 0.1), mat(DARK, 0.5, 0.6))
			for sx in [-0.6, 0.6]:
				bx(root, Vector3(0.14, 0.14, 1.1), Vector3(sx, 0.75, 1.0), pm_dark, Vector3(0.3, 0, 0))
			bx(root, Vector3(1.62, 0.12, 0.3), Vector3(0, 1.32, -1.6), stripe)
			d.blade = blade
			d.height = 2.7
		"heli":
			var body := Node3D.new()
			root.add_child(body)
			add(body, sphere_mesh(0.95, 14), pm, Vector3(0, 0, 0.3)).scale = Vector3(1.0, 1.0, 2.0)
			add(body, sphere_mesh(0.7, 12), mat(GLASS, 0.1, 0.6), Vector3(0, 0.25, 1.5)).scale = Vector3(0.9, 0.8, 1.2)
			cy(body, 0.35, 4.2, Vector3(0, 0.25, -2.6), pm, Vector3(PI / 2 + 0.06, 0, 0), 0.15)
			bx(body, Vector3(0.08, 1.2, 0.8), Vector3(0, 0.75, -4.4), pm, Vector3(-0.35, 0, 0))
			bx(body, Vector3(1.6, 0.06, 0.5), Vector3(0, 0.35, -4.2), pm)
			bx(body, Vector3(2.8, 0.1, 0.6), Vector3(0, -0.1, 0.1), pm_dark)   # جناحان قصيران
			for sx in [-1, 1]:
				cy(body, 0.2, 1.1, Vector3(sx * 1.3, -0.3, 0.2), mat(DARK.lightened(0.1), 0.5, 0.5), Vector3(PI / 2, 0, 0))
				bx(body, Vector3(0.08, 0.08, 2.6), Vector3(sx * 0.65, -1.05, 0.2), mat(DARK, 0.5, 0.5))
				bx(body, Vector3(0.06, 0.5, 0.06), Vector3(sx * 0.6, -0.8, 0.8), mat(DARK, 0.5, 0.5))
				bx(body, Vector3(0.06, 0.5, 0.06), Vector3(sx * 0.6, -0.8, -0.4), mat(DARK, 0.5, 0.5))
			bx(body, Vector3(0.6, 0.12, 0.9), Vector3(0, 0.95, 0.1), stripe)
			cy(body, 0.18, 0.4, Vector3(0, 1.05, 0.3), mat(DARK, 0.5, 0.5))
			var rotor := pivot(body, Vector3(0, 1.3, 0.3))
			for i in 4:
				bx(rotor, Vector3(0.28, 0.04, 6.4), Vector3(0, 0, 0), mat(DARK.lightened(0.05), 0.6, 0.3), Vector3(0, i * PI / 4, 0))
			var tail := pivot(body, Vector3(0.12, 0.85, -4.5))
			for i in 2:
				bx(tail, Vector3(0.04, 1.3, 0.14), Vector3.ZERO, mat(DARK, 0.6, 0.3), Vector3(i * PI / 2, 0, 0))
			d.turret = null
			d.rotor = rotor
			d.tail_rotor = tail
			d.muzzle = Vector3(1.3, -0.3, 0.9)
			d.height = 2.0
			body.position.y = 1.2
	return d


# ------------------------------------------------------------------ المباني

## يعيد {root, turret, spinner, muzzle, glow, doors, missile}
static func building_model(kind: String, size: Vector2i, tc: Color) -> Dictionary:
	var root := Node3D.new()
	var w := size.x * Data.CELL
	var dd := size.y * Data.CELL
	var gen := _generated_building(kind, size, tc)
	if not gen.is_empty():
		return gen
	var d := {"root": root, "turret": null, "spinner": null, "muzzle": Vector3.ZERO, "glow": null,
		"doors": [], "missile": null}
	var wall := concrete(CONCRETE.lerp(tc, 0.12))
	var wall_dark := concrete(CONCRETE.darkened(0.25))
	var rf := roof()
	var trim := mat(tc, 0.6, 0.1, 0.7)
	var steel := tmat("metal_plate", METAL, 0.8, 0.6)
	var window := mat(Color(1.0, 0.85, 0.55), 0.3, 0.0, 1.4)
	# أساس خرساني يمتد تحت الأرض لتغطية الانحدار
	bx(root, Vector3(w - 0.3, 1.6, dd - 0.3), Vector3(0, -0.82, 0), concrete(CONCRETE.darkened(0.35)))
	match kind:
		"hq":
			bx(root, Vector3(w * 0.84, 3.0, dd * 0.62), Vector3(0, 1.8, -0.6), wall)
			bx(root, Vector3(w * 0.86, 0.3, dd * 0.64), Vector3(0, 3.42, -0.6), wall_dark)
			for sx in [-1, 1]:
				bx(root, Vector3(1.0, 2.2, dd * 0.62), Vector3(sx * w * 0.44, 1.4, -0.6), wall_dark, Vector3(0, 0, sx * 0.25))
			bx(root, Vector3(w * 0.4, 2.2, dd * 0.34), Vector3(-0.9, 4.6, -1.1), wall)
			bx(root, Vector3(w * 0.42, 0.2, dd * 0.36), Vector3(-0.9, 5.8, -1.1), rf)
			for i in 3:
				bx(root, Vector3(0.7, 0.35, 0.06), Vector3(-2.0 + i * 1.0, 4.8, -1.1 + dd * 0.17 + 0.01), window)
			for i in 5:
				bx(root, Vector3(0.75, 0.3, 0.06), Vector3(-2.8 + i * 1.4, 2.4, dd * 0.31 - 0.58), window)
			bx(root, Vector3(w * 0.86, 0.28, 0.1), Vector3(0, 1.3, dd * 0.31 - 0.55), trim)
			bx(root, Vector3(2.4, 1.9, 1.0), Vector3(0, 1.0, dd * 0.31 + 0.1), wall_dark)
			bx(root, Vector3(1.6, 1.4, 0.08), Vector3(0, 0.75, dd * 0.31 + 0.62), mat(DARK.lightened(0.1), 0.5, 0.6))
			var sp := pivot(root, Vector3(2.2, 3.6, -1.8))
			cy(sp, 0.12, 1.4, Vector3(0, 0.7, 0), steel)
			add(sp, cyl_mesh(1.1, 0.25, 0.4, 16), mat(Color(0.88, 0.88, 0.86), 0.4, 0.3), Vector3(0, 1.7, 0.2), Vector3(-0.9, 0, 0))
			d.spinner = sp
			for x in [-2.8, -2.2]:
				cy(root, 0.04, 3.0, Vector3(x, 7.0, -1.4), steel, Vector3.ZERO, -1.0, 4)
			d.glow = ball(root, 0.14, Vector3(-2.8, 8.55, -1.4), Color(1, 0.2, 0.1), 3.0)
			cy(root, 0.05, 4.0, Vector3(3.4, 2.0, 3.4), steel, Vector3.ZERO, -1.0, 6)
			bx(root, Vector3(0.04, 0.7, 1.1), Vector3(3.4, 3.6, 2.85), trim)
			sandbags(root, Vector3(-3.6, 0, 3.6), Vector3(-1.5, 0, 3.6))
			sandbags(root, Vector3(1.5, 0, 3.6), Vector3(2.9, 0, 3.6))
		"power":
			bx(root, Vector3(w * 0.45, 2.2, dd * 0.8), Vector3(1.4, 1.1, 0), wall)
			bx(root, Vector3(w * 0.47, 0.15, dd * 0.82), Vector3(1.4, 2.28, 0), rf, Vector3(0, 0, 0.08))
			for z in [-1.2, 1.2]:
				add(root, cyl_mesh(0.85, 1.2, 3.8, 16), concrete(CONCRETE.lightened(0.05)), Vector3(-1.3, 1.9, z))
				add(root, cyl_mesh(0.7, 0.7, 0.08, 16), mat(DARK), Vector3(-1.3, 3.82, z))
			d.glow = bx(root, Vector3(0.5, 1.0, 0.5), Vector3(1.4, 2.9, 0.8), mat(tc.lightened(0.3), 0.3, 0.0, 3.0))
			bx(root, Vector3(w * 0.46, 0.22, 0.1), Vector3(1.4, 1.75, dd * 0.4), trim)
			cy(root, 0.2, 2.4, Vector3(0.0, 1.2, 0), steel, Vector3(0, 0, PI / 2))
			for z in [-2.3, 2.3]:
				bx(root, Vector3(0.8, 1.0, 0.6), Vector3(2.4, 0.5, z), steel)
		"refinery":
			bx(root, Vector3(w * 0.55, 3.0, dd * 0.6), Vector3(1.6, 1.5, -0.9), wall)
			add(root, prism_mesh(Vector3(dd * 0.64, 0.8, w * 0.57)), rf, Vector3(1.6, 3.4, -0.9), Vector3(0, PI / 2, 0))
			bx(root, Vector3(2.4, 2.0, 0.1), Vector3(1.6, 1.0, 0.92), mat(DARK.lightened(0.12), 0.5, 0.6))
			for x in [-2.6, -1.2]:
				cy(root, 0.85, 3.4, Vector3(x, 1.7, -1.6), tmat("metal_plate", Color(0.8, 0.8, 0.78), 0.7, 0.5), Vector3.ZERO, -1.0, 14)
				add(root, sphere_mesh(0.85, 14), steel, Vector3(x, 3.4, -1.6)).scale = Vector3(1, 0.35, 1)
			bx(root, Vector3(w - 0.8, 0.12, 2.0), Vector3(0, 0.08, 1.9), concrete(CONCRETE.darkened(0.1)))
			for i in 7:
				bx(root, Vector3(0.45, 0.14, 0.18), Vector3(-3.0 + i * 1.0, 0.16, 2.8), mat(HAZARD, 0.7))
			var crate := tmat("metal_plate", Color(0.55, 0.45, 0.28), 1.0, 0.1)
			for i in 3:
				bx(root, Vector3(0.9, 0.9, 0.9), Vector3(-2.8 + i * 0.95, 0.45, 0.4), crate)
			bx(root, Vector3(0.9, 0.9, 0.9), Vector3(-2.35, 1.35, 0.4), crate)
			bx(root, Vector3(w * 0.56, 0.25, 0.1), Vector3(1.6, 2.4, -0.9 + dd * 0.3 + 0.01), trim)
			d.glow = ball(root, 0.14, Vector3(3.6, 3.2, 0.0), Color(1, 0.6, 0.1), 3.0)
		"barracks":
			bx(root, Vector3(w * 0.8, 2.0, dd * 0.65), Vector3(0, 1.0, -0.3), concrete(CONCRETE.lerp(OLIVE, 0.4)))
			add(root, prism_mesh(Vector3(dd * 0.7, 1.1, w * 0.86)), roof(OLIVE.lightened(0.3)), Vector3(0, 2.55, -0.3), Vector3(0, PI / 2, 0))
			bx(root, Vector3(1.1, 1.4, 0.1), Vector3(0, 0.7, dd * 0.325 - 0.25), mat(DARK.lightened(0.1), 0.6, 0.4))
			for x in [-1.8, 1.8]:
				bx(root, Vector3(0.8, 0.5, 0.06), Vector3(x, 1.3, dd * 0.325 - 0.27), window)
			bx(root, Vector3(w * 0.82, 0.2, 0.1), Vector3(0, 1.85, dd * 0.325 - 0.25), trim)
			cy(root, 0.05, 4.0, Vector3(2.4, 2.0, 2.4), steel, Vector3.ZERO, -1.0, 6)
			bx(root, Vector3(0.04, 0.6, 1.0), Vector3(2.4, 3.65, 1.9), trim)
			sandbags(root, Vector3(-2.6, 0, 2.6), Vector3(-0.9, 0, 2.6))
			sandbags(root, Vector3(0.9, 0, 2.6), Vector3(1.9, 0, 2.6))
		"factory":
			add(root, cyl_mesh(dd * 0.38, dd * 0.38, w * 0.86, 18), roof(), Vector3(0, 1.4, -0.5), Vector3(0, 0, PI / 2))
			bx(root, Vector3(w * 0.86, 1.4, dd * 0.76), Vector3(0, 0.7, -0.5), wall)
			bx(root, Vector3(0.2, 3.4, dd * 0.78), Vector3(-w * 0.43, 1.7, -0.5), wall_dark)
			bx(root, Vector3(0.2, 3.4, dd * 0.78), Vector3(w * 0.43, 1.7, -0.5), wall_dark)
			bx(root, Vector3(w * 0.84, 3.2, 0.2), Vector3(0, 1.6, dd * 0.38 - 0.45), wall_dark)
			bx(root, Vector3(4.0, 2.8, 0.1), Vector3(0, 1.4, dd * 0.38 - 0.33), mat(DARK.lightened(0.12), 0.5, 0.6))
			for i in 5:
				bx(root, Vector3(4.0, 0.05, 0.12), Vector3(0, 0.4 + i * 0.55, dd * 0.38 - 0.27), steel)
			bx(root, Vector3(w * 0.86, 0.28, 0.1), Vector3(0, 3.3, dd * 0.38 - 0.33), trim)
			cy(root, 0.38, 3.0, Vector3(-2.8, 4.2, -2.4), steel)
			d.glow = bx(root, Vector3(0.3, 0.3, 0.1), Vector3(2.6, 3.0, dd * 0.38 - 0.3), mat(HAZARD, 0.3, 0.0, 3.0))
		"airfield":
			bx(root, Vector3(w - 0.4, 0.14, dd - 0.4), Vector3(0, 0.12, 0), concrete(CONCRETE.darkened(0.15)))
			var white := mat(Color(0.92, 0.92, 0.88), 0.7)
			add(root, TorusMesh.new(), white, Vector3(0.6, 0.2, 0.6)).scale = Vector3(2.3, 0.1, 2.3)
			bx(root, Vector3(0.3, 0.04, 2.0), Vector3(0.1, 0.22, 0.6), white)
			bx(root, Vector3(0.3, 0.04, 2.0), Vector3(1.1, 0.22, 0.6), white)
			bx(root, Vector3(1.0, 0.04, 0.3), Vector3(0.6, 0.22, 0.6), white)
			bx(root, Vector3(1.8, 3.4, 1.8), Vector3(-2.8, 1.7, -2.8), wall)
			bx(root, Vector3(2.2, 1.0, 2.2), Vector3(-2.8, 3.9, -2.8), mat(GLASS, 0.1, 0.6))
			bx(root, Vector3(2.4, 0.15, 2.4), Vector3(-2.8, 4.45, -2.8), rf)
			var sp := pivot(root, Vector3(-2.8, 4.55, -2.8))
			bx(sp, Vector3(1.6, 0.3, 0.1), Vector3(0, 0.35, 0), steel)
			d.spinner = sp
			for z in [-2.8, -1.6]:
				cy(root, 0.55, 1.4, Vector3(3.2, 0.7, z), steel)
			cy(root, 0.04, 2.5, Vector3(3.6, 1.25, 3.4), steel, Vector3.ZERO, -1.0, 4)
			add(root, cyl_mesh(0.06, 0.22, 0.9, 6), mat(Color(1, 0.4, 0.1)), Vector3(3.6, 2.3, 3.0), Vector3(PI / 2, 0, 0))
			bx(root, Vector3(1.84, 0.25, 0.1), Vector3(-2.8, 2.4, -1.9), trim)
			d.glow = ball(root, 0.12, Vector3(-3.7, 4.7, -1.9), Color(0.3, 1.0, 0.4), 3.0)
		"turret":
			add(root, cyl_mesh(1.3, 1.6, 1.1, 10), concrete(), Vector3(0, 0.55, 0))
			add(root, cyl_mesh(1.4, 1.4, 0.16, 10), trim, Vector3(0, 1.15, 0))
			var tur := pivot(root, Vector3(0, 1.25, 0))
			var tp := paint(vehicle_color(tc))
			bx(tur, Vector3(1.3, 0.75, 1.5), Vector3(0, 0.38, 0), tp)
			bx(tur, Vector3(1.0, 0.45, 0.6), Vector3(0, 0.45, 0.9), tp)
			for x in [-0.25, 0.25]:
				cy(tur, 0.1, 2.2, Vector3(x, 0.45, 2.0), mat(DARK, 0.5, 0.5), Vector3(PI / 2, 0, 0))
			d.turret = tur
			d.muzzle = Vector3(0, 0.45, 3.1)
			sandbags(root, Vector3(-1.8, 0, 1.8), Vector3(1.8, 0, 1.8))
		"gatling":
			add(root, cyl_mesh(1.2, 1.5, 0.9, 10), concrete(), Vector3(0, 0.45, 0))
			add(root, cyl_mesh(1.25, 1.25, 0.14, 10), trim, Vector3(0, 0.95, 0))
			var tur := pivot(root, Vector3(0, 1.05, 0))
			var tp := paint(vehicle_color(tc))
			bx(tur, Vector3(1.0, 0.8, 1.2), Vector3(0, 0.4, 0), tp)
			for i in 6:
				var a := i * TAU / 6.0
				cy(tur, 0.05, 1.6, Vector3(cos(a) * 0.14, 0.5 + sin(a) * 0.14, 1.3), mat(DARK, 0.5, 0.5), Vector3(PI / 2, 0, 0), -1.0, 6)
			cy(tur, 0.24, 0.2, Vector3(0, 0.5, 0.65), steel, Vector3(PI / 2, 0, 0))
			d.turret = tur
			d.muzzle = Vector3(0, 0.5, 2.1)
			sandbags(root, Vector3(-1.6, 0, 1.6), Vector3(1.6, 0, 1.6))
		"bunker":
			bx(root, Vector3(w * 0.86, 1.5, dd * 0.86), Vector3(0, 0.75, 0), wall)
			bx(root, Vector3(w * 0.92, 0.35, dd * 0.92), Vector3(0, 1.65, 0), wall_dark)
			for sx in [-1, 1]:
				bx(root, Vector3(w * 0.5, 0.18, 0.08), Vector3(0, 1.1, sx * dd * 0.43), mat(Color(0.05, 0.05, 0.05)))
				bx(root, Vector3(0.08, 0.18, dd * 0.5), Vector3(sx * w * 0.43, 1.1, 0), mat(Color(0.05, 0.05, 0.05)))
			sandbags(root, Vector3(-1.9, 0, 1.9), Vector3(1.9, 0, 1.9))
			sandbags(root, Vector3(-1.9, 0, -1.9), Vector3(1.9, 0, -1.9))
		"radar", "tunnel", "hacker", "strategy":
			# نموذج بسيط احتياطي (النموذج الواقعي يُحمَّل إن وُجد)
			var hh: float = Data.BUILDINGS[kind].height * 0.7
			bx(root, Vector3(w * 0.8, hh, dd * 0.8), Vector3(0, hh * 0.5, 0), wall)
			bx(root, Vector3(w * 0.84, 0.2, dd * 0.84), Vector3(0, hh + 0.1, 0), rf)
			if kind == "radar":
				cy(root, 0.08, 2.5, Vector3(0, hh + 1.2, 0), steel)
				d.spinner = pivot(root, Vector3(0, hh + 2.5, 0))
				bx(d.spinner, Vector3(2.4, 1.0, 0.1), Vector3.ZERO, steel)
		"minefield":
			# ألغام مدفونة: أقراص معدنية صغيرة نصف ظاهرة، ولافتة تحذير صغيرة
			var mm := mat(Color(0.32, 0.34, 0.26), 0.6, 0.4)
			for i in 6:
				var a := i * TAU / 6.0 + 0.4
				cy(root, 0.26, 0.08, Vector3(cos(a) * w * 0.28, 0.03, sin(a) * dd * 0.28), mm, Vector3.ZERO, -1.0, 10)
				cy(root, 0.06, 0.04, Vector3(cos(a) * w * 0.28, 0.08, sin(a) * dd * 0.28), mat(tc, 0.5), Vector3.ZERO, -1.0, 6)
			cy(root, 0.03, 0.8, Vector3(w * 0.4, 0.4, dd * 0.4), mat(DARK, 0.6))
			bx(root, Vector3(0.45, 0.32, 0.03), Vector3(w * 0.4, 0.75, dd * 0.4), mat(Color(0.9, 0.75, 0.15), 0.6))
		"demo_trap":
			# فخ متفجرات: براميل وعبوات مدفونة جزئياً بأسلاك، مغطاة بالتراب
			var dirt := tmat("burned_ground_01", Color(0.6, 0.5, 0.36), 1.2, 0.0)
			add(root, sphere_mesh(1.1, 10), dirt, Vector3(0, -0.35, 0)).scale = Vector3(1.4, 0.55, 1.2)
			for i in 3:
				var a := i * TAU / 3.0
				var bar := cy(root, 0.32, 0.8, Vector3(cos(a) * 0.55, 0.15, sin(a) * 0.55), mat(Color(0.35, 0.33, 0.22), 0.6, 0.3), Vector3(0.3, a, 0.25), -1.0, 10)
				bar.name = "barrel"
			for i in 4:
				bx(root, Vector3(0.6, 0.22, 0.3), Vector3(-0.9 + i * 0.6, 0.08, 1.0), mat(Color(0.55, 0.5, 0.35), 0.8))
			for i in 3:
				cy(root, 0.012, 1.6, Vector3(-0.3 + i * 0.3, 0.12, 0.2), mat(Color(0.7, 0.1, 0.1), 0.6), Vector3(PI / 2, i * 0.5, 0), -1.0, 4)
			bx(root, Vector3(0.3, 0.2, 0.2), Vector3(0.2, 0.35, -0.1), mat(DARK, 0.5, 0.5))
			d.glow = ball(root, 0.05, Vector3(0.2, 0.48, -0.1), Color(1, 0.1, 0.05), 3.0)
		"wall" when ModelLib.has("wall"):
			# حاجز خرساني على شكل T (نموذج مصمم): يُدار ليصطف مع الجدران المجاورة (Building.orient_wall)
			var spin := pivot(root, Vector3.ZERO)
			var inst: Node3D = (ModelLib._scenes["wall"] as PackedScene).instantiate()
			spin.add_child(inst)
			var acc: Array = []
			ModelLib._aabb(inst, Transform3D.IDENTITY, acc)
			var box: AABB = acc[0]
			var sx := (w + 0.06) / box.size.x
			inst.scale = Vector3(sx, sx * 1.3, sx)
			inst.position = Vector3(-box.get_center().x * sx, -box.position.y * sx * 1.3, -box.get_center().z * sx)
			var conc := armor_mat(Color(0.4, 0.4, 0.36), 0.0, 0.0, 1.0, "concrete_wall_008")
			var rust := armor_mat(Color(0.36, 0.2, 0.12), 0.0, 0.6, 1.0)
			_override_named(inst, conc, rust)
			# شريط رفيع بلون الفريق على حافة الجدار العليا
			var top := box.end.y * sx * 1.3
			bx(spin, Vector3(w * 0.8, 0.08, 0.34), Vector3(0, top + 0.03, 0), mat(tc.darkened(0.15), 0.6))
			d.wall_spin = spin
		"wall":
			# جدار خرساني متين يتصل بجيرانه في كل الاتجاهات: قاعدة عريضة، جسم مشطوف، غطاء وحلقات رفع
			var cw := concrete(Color(0.72, 0.7, 0.66))
			bx(root, Vector3(w, 0.9, dd), Vector3(0, 0.45, 0), cw)
			bx(root, Vector3(w - 0.35, 1.9, dd - 0.35), Vector3(0, 1.85, 0), cw)
			bx(root, Vector3(w - 0.2, 0.18, dd - 0.2), Vector3(0, 2.86, 0), concrete(Color(0.6, 0.58, 0.55)))
			bx(root, Vector3(w + 0.02, 0.16, dd + 0.02), Vector3(0, 0.7, 0), mat(tc, 0.6, 0.0, 0.2))
			cy(root, 0.08, 0.05, Vector3(0, 2.98, 0), mat(DARK, 0.5, 0.6), Vector3(0, 0, PI / 2), -1.0, 8)
		"aa":
			add(root, cyl_mesh(1.1, 1.5, 0.9, 10), concrete(), Vector3(0, 0.45, 0))
			add(root, cyl_mesh(1.2, 1.2, 0.14, 10), trim, Vector3(0, 0.95, 0))
			var tur := pivot(root, Vector3(0, 1.05, 0))
			var tp := paint(vehicle_color(tc))
			bx(tur, Vector3(1.2, 0.7, 1.0), Vector3(0, 0.35, 0), tp)
			for sx in [-1, 1]:
				var pod := pivot(tur, Vector3(sx * 0.75, 0.55, 0.1))
				pod.rotation.x = -0.6
				bx(pod, Vector3(0.35, 0.35, 0.8), Vector3.ZERO, tp)
				for k in 2:
					cy(pod, 0.05, 1.6, Vector3(-0.07 + k * 0.14, 0.05, 1.1), mat(DARK, 0.5, 0.5), Vector3(PI / 2, 0, 0), -1.0, 6)
			cy(tur, 0.35, 0.1, Vector3(0, 0.9, -0.3), steel, Vector3(0.6, 0, 0))
			d.turret = tur
			d.muzzle = Vector3(0, 1.5, 1.6)
		"silo":
			bx(root, Vector3(w - 0.4, 0.6, dd - 0.4), Vector3(0, 0.3, 0), concrete(CONCRETE.darkened(0.1)))
			for i in 10:
				bx(root, Vector3(0.5, 0.06, 0.25), Vector3(-2.6 + i * 0.58, 0.64, 3.45), mat(HAZARD, 0.7))
			var hatch := mat(DARK.lightened(0.15), 0.5, 0.7)
			for sx in [-1, 1]:
				var door := pivot(root, Vector3(sx * 2.0, 0.65, 0))
				bx(door, Vector3(2.0, 0.25, 4.0), Vector3(-sx * 1.0, 0.0, 0), hatch)
				d.doors.append(door)
			var missile := pivot(root, Vector3(0, -6.0, 0))
			cy(missile, 0.55, 6.5, Vector3(0, 3.25, 0), mat(Color(0.9, 0.9, 0.88), 0.4, 0.3))
			add(missile, cyl_mesh(0.0, 0.55, 1.4, 12), mat(tc, 0.4, 0.2, 0.3), Vector3(0, 7.2, 0))
			missile.visible = false
			d.missile = missile
			bx(root, Vector3(1.6, 2.2, 1.4), Vector3(-2.8, 1.1, -2.9), wall)
			for x in [-3.5, 3.5]:
				cy(root, 0.05, 2.5, Vector3(x, 1.25, 3.5), steel, Vector3.ZERO, -1.0, 4)
			d.glow = ball(root, 0.22, Vector3(3.5, 2.6, 3.5), Color(1, 0.15, 0.05), 4.0)
	return d


## سقالة تظهر أثناء البناء
static func scaffold(w: float, dd: float, h: float) -> Node3D:
	var n := Node3D.new()
	var m := mat(Color(0.55, 0.5, 0.4), 0.8, 0.4)
	for x in [-w / 2 + 0.2, w / 2 - 0.2]:
		for z in [-dd / 2 + 0.2, dd / 2 - 0.2]:
			add(n, cyl_mesh(0.06, 0.06, h, 4), m, Vector3(x, h / 2, z))
	for y in [h * 0.33, h * 0.66, h]:
		for z in [-dd / 2 + 0.2, dd / 2 - 0.2]:
			add(n, box_mesh(Vector3(w - 0.4, 0.08, 0.08)), m, Vector3(0, y, z))
		for x in [-w / 2 + 0.2, w / 2 - 0.2]:
			add(n, box_mesh(Vector3(0.08, 0.08, dd - 0.4)), m, Vector3(x, y, 0))
	return n


## يحوّل نموذجاً إلى حطام محترق
static func char_model(n: Node) -> void:
	var m := mat(Color(0.09, 0.08, 0.07), 0.95, 0.1)
	for c in n.get_children():
		# حلقات التحديد والفريق وظلال التلامس لا تُحرق (كانت تظهر مربعات رمادية تحت الحطام)
		if c is Decal or (c is MeshInstance3D and (c as MeshInstance3D).material_override is ShaderMaterial):
			c.queue_free()
			continue
		if c is MeshInstance3D:
			(c as MeshInstance3D).material_override = m
		char_model(c)


## صخرة منخفضة المضلعات مشوهة بالضجيج
static func rock_mesh(seed_value: int) -> ArrayMesh:
	var key := "rock%d" % seed_value
	if _meshes.has(key):
		return _meshes[key]
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 9
	sm.rings = 6
	var arrays := sm.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.9
	for i in verts.size():
		var v := verts[i]
		var k := 1.0 + noise.get_noise_3dv(v * 1.3) * 0.45
		v *= k
		if v.y < -0.2:
			v.y = -0.2 + (v.y + 0.2) * 0.3
		verts[i] = v
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in idx:
		st.add_vertex(verts[i])
	st.generate_normals()
	var mesh := st.commit()
	_meshes[key] = mesh
	return mesh


# ------------------------------------------------------------------ نماذج القدرات

static func jet_model(tc: Color) -> Node3D:
	var j := Node3D.new()
	var pm := paint(vehicle_color(tc))
	add(j, cyl_mesh(0.35, 0.55, 7.0, 10), pm, Vector3.ZERO, Vector3(PI / 2, 0, 0))
	add(j, cyl_mesh(0.0, 0.35, 1.6, 10), pm, Vector3(0, 0, 4.3), Vector3(PI / 2, 0, 0))
	bx(j, Vector3(7.5, 0.12, 2.2), Vector3(0, 0, -0.6), pm)
	bx(j, Vector3(2.8, 0.1, 1.0), Vector3(0, 0.1, -3.2), pm)
	bx(j, Vector3(0.1, 1.5, 1.2), Vector3(0, 0.8, -3.0), pm)
	bx(j, Vector3(0.6, 0.08, 1.2), Vector3(0, 0.62, -0.5), mat(tc, 0.6, 0.1, 0.6))
	add(j, sphere_mesh(0.4), mat(GLASS, 0.1, 0.6), Vector3(0, 0.35, 2.4)).scale = Vector3(0.8, 0.6, 1.8)
	return j


static func shells_model() -> Node3D:
	var n := Node3D.new()
	var brass := mat(Color(0.8, 0.62, 0.25), 0.35, 0.8)
	for i in 3:
		var x := -0.5 + i * 0.5
		cy(n, 0.18, 1.0, Vector3(x, 0.5, 0), brass)
		add(n, cyl_mesh(0.0, 0.18, 0.4, 12), mat(DARK.lightened(0.2), 0.5, 0.6), Vector3(x, 1.2, 0))
	return n


static func crate_model() -> Node3D:
	var n := Node3D.new()
	bx(n, Vector3(1.4, 1.0, 1.4), Vector3(0, 0.5, 0), tmat("metal_plate", Color(0.5, 0.48, 0.3), 1.0, 0.1))
	add(n, sphere_mesh(1.8, 12), mat(Color(0.92, 0.92, 0.88), 0.8), Vector3(0, 3.6, 0)).scale = Vector3(1, 0.45, 1)
	for sx in [-0.6, 0.6]:
		for sz in [-0.6, 0.6]:
			cy(n, 0.02, 2.6, Vector3(sx, 2.2, sz), mat(DARK), Vector3(sz * 0.5, 0, -sx * 0.5), -1.0, 4)
	return n


static func missile_model(tc: Color) -> Node3D:
	var n := Node3D.new()
	cy(n, 0.55, 6.5, Vector3(0, 3.25, 0), mat(Color(0.9, 0.9, 0.88), 0.4, 0.3))
	add(n, cyl_mesh(0.0, 0.55, 1.4, 12), mat(tc, 0.4, 0.2, 0.3), Vector3(0, 7.2, 0))
	for i in 4:
		bx(n, Vector3(0.06, 1.0, 0.9), Vector3(0, 0.6, 0), mat(DARK.lightened(0.2)), Vector3(0, i * PI / 2, 0)).position = Vector3(cos(i * PI / 2) * 0.6, 0.6, sin(i * PI / 2) * 0.6)
	return n



# ------------------------------------------------------------------ النماذج الواقعية المولَّدة

const SOLDIERS := ["rifle", "rocket", "conscript", "militia", "rpg_militia", "sniper", "shock_trooper", "mortar", "flamer"]
const LAUNCHERS := ["rocket", "rpg_militia", "mortar"]


static func _generated_unit(kind: String, tc: Color) -> Dictionary:
	var g := ModelLib.instance(kind, tc)
	if g.is_empty():
		return {}
	var size: Vector3 = g.size
	var root: Node3D = g.root
	var d := {"root": root, "turret": null, "muzzle": Vector3(0, size.y * 0.6, size.z * 0.5), "height": size.y,
		"legs": [], "load": null, "rotor": null, "tail_rotor": null, "blade": null, "anim": g.anim}
	if g.has("turret"):
		d.turret = g.turret
		d.muzzle = g.muzzle
	if kind in SOLDIERS:
		d.muzzle = Vector3(0.15, size.y * 0.7, 0.6)
		var skel := SoldierRig.find_skeleton(root)
		var rig := SoldierRig.setup(skel) if skel else {}
		if not rig.is_empty():
			var w := SoldierRig.launcher_model() if kind in LAUNCHERS else SoldierRig.rifle_model()
			(w.node as Node3D).name = "Weapon"
			root.add_child(w.node)
			d.skel = skel
			d.rig = rig
			d.weapon_node = w.node
			d.tip = w.tip
			if g.anim:
				var ap: AnimationPlayer = g.anim
				ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
				var lib := SoldierRig.library()
				if lib.has_animation("run") and not ap.has_animation_library("rig"):
					ap.add_animation_library("rig", lib)
	if kind in ["heli", "gunship"]:
		# مروحة دوّارة فوق النموذج (النموذج المولَّد ثابت)
		var rotor := pivot(root, Vector3(0, size.y * 0.98, 0))
		var blade_m := mat(Color(0.08, 0.08, 0.08), 0.6, 0.3)
		for i in 2:
			bx(rotor, Vector3(0.22, 0.04, size.z * 0.95), Vector3.ZERO, blade_m, Vector3(0, i * PI / 2, 0))
		var disc := add(rotor, cyl_mesh(size.z * 0.48, size.z * 0.48, 0.02, 24), mat(Color(0.1, 0.1, 0.1, 0.18), 1.0, 0.0, 0.0, true), Vector3.ZERO)
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tail := pivot(root, Vector3(0.3, size.y * 0.6, -size.z * 0.46))
		for i in 2:
			bx(tail, Vector3(0.03, 1.1, 0.12), Vector3.ZERO, blade_m, Vector3(i * PI / 2, 0, 0))
		d.rotor = rotor
		d.tail_rotor = tail
		d.muzzle = Vector3(size.x * 0.3, size.y * 0.3, size.z * 0.3)
	elif kind == "drone":
		var prop := pivot(root, Vector3(0, size.y * 0.5, -size.z * 0.5))
		var pm2 := mat(Color(0.1, 0.1, 0.1), 0.6, 0.3)
		for i in 2:
			bx(prop, Vector3(0.06, 0.7, 0.03), Vector3.ZERO, pm2, Vector3(0, 0, i * PI / 2))
		d.prop = prop
		d.muzzle = Vector3(size.x * 0.25, size.y * 0.2, size.z * 0.1)
	# علامة الفريق: حلقة ملونة رفيعة على الأرض تحت الوحدة
	var r := maxf(size.x, size.z) * 0.5 + 0.15
	if kind in SOLDIERS:
		r = 0.55
	var tag := ring(r)
	var tm := tag.material_override as ShaderMaterial
	tm.set_shader_parameter("col", Color(tc.r, tc.g, tc.b, 0.55))
	tm.set_shader_parameter("pulse_on", false)
	tm.set_shader_parameter("width", 0.08)
	tm.set_shader_parameter("intensity", 1.0)
	tag.position.y = 0.06
	var is_air: bool = Data.UNITS.has(kind) and Data.UNITS[kind].get("air", false)
	if is_air:
		# الطائرات: حلقة الفريق حول جسمها في الجو
		tag.position.y = size.y * 0.35
	root.add_child(tag)
	_team_marks(d, kind, size, tc, is_air)
	return d


## علامات الفريق الظاهرة من الأعلى: شارة على ذراعي الجندي، وراية على هوائي المركبة
static func _team_marks(d: Dictionary, kind: String, size: Vector3, tc: Color, is_air: bool) -> void:
	var root: Node3D = d.root
	var team_mat := mat(tc, 0.6, 0.0, 0.0)
	team_mat.emission_enabled = true
	team_mat.emission = tc
	team_mat.emission_energy_multiplier = 0.35
	if kind in SOLDIERS:
		var skel: Skeleton3D = d.get("skel")
		if skel == null:
			return
		for side in [["LeftArm", "LeftForeArm"], ["RightArm", "RightForeArm"]]:
			var b := skel.find_bone(side[0])
			var c := skel.find_bone(side[1])
			if b < 0 or c < 0:
				continue
			var rb := skel.get_bone_global_rest(b)
			var rc := skel.get_bone_global_rest(c)
			var dir := rc.origin - rb.origin
			var len := dir.length()
			if len < 0.0001:
				continue
			var att := BoneAttachment3D.new()
			att.bone_name = side[0]
			skel.add_child(att)
			var band := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = len * 0.34
			cm.bottom_radius = len * 0.34
			cm.height = len * 0.42
			cm.radial_segments = 10
			band.mesh = cm
			band.material_override = team_mat
			band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# من إحداثيات الهيكل في وضع الراحة إلى إحداثيات العظمة
			var up := dir / len
			var side_v := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
			var bas := Basis(side_v, up, side_v.cross(up)).orthonormalized()
			band.transform = rb.affine_inverse() * Transform3D(bas, rb.origin + dir * 0.35)
			att.add_child(band)
		return
	if is_air:
		return
	# هوائي خلفي عليه راية بلون الفريق
	var base := Vector3(size.x * 0.3, size.y * 0.75, -size.z * 0.36)
	var fl := make_flag(tc, cur_faction, 1.7, 0.75, 0.46, false)
	(fl.root as Node3D).position = base
	(fl.root as Node3D).rotation.y = PI * 0.5
	root.add_child(fl.root)



## تمويه الجيش: يضرب ألوان خامات النموذج بلون الجيش (لا يمس علامات الفريق ذات المادة الخاصة)
static var _camo_cache := {}


static func apply_camo(n: Node, camo: Color, sat := 1.0, team := Color.WHITE, team_mode := 0, realism := false) -> void:
	if camo.a <= 0.0 and absf(sat - 1.0) < 0.03 and team_mode == 0 and not realism:
		return
	if n is MeshInstance3D and (n as MeshInstance3D).material_override == null and (n as MeshInstance3D).mesh:
		var mi := n as MeshInstance3D
		var bb: AABB = mi.mesh.get_aabb()
		for s in mi.mesh.get_surface_count():
			if mi.get_surface_override_material(s) != null:
				continue
			var m := mi.get_active_material(s)
			if not (m is StandardMaterial3D) or (m as StandardMaterial3D).albedo_texture == null:
				continue
			var key := "%d_%s_%.2f_%s_%d_%d_%s" % [m.get_instance_id(), camo.to_html(), sat, team.to_html(), team_mode, mi.mesh.get_instance_id(), realism]
			if not _camo_cache.has(key):
				var sm := m as StandardMaterial3D
				var cm := ShaderMaterial.new()
				cm.shader = preload("res://shaders/building_realism.gdshader") if realism else preload("res://shaders/camo.gdshader")
				cm.set_shader_parameter("albedo_tex", sm.albedo_texture)
				cm.set_shader_parameter("base_col", sm.albedo_color)
				cm.set_shader_parameter("camo", Vector3(camo.r, camo.g, camo.b))
				cm.set_shader_parameter("strength", camo.a)
				cm.set_shader_parameter("sat", sat)
				cm.set_shader_parameter("team", Vector3(team.r, team.g, team.b))
				cm.set_shader_parameter("team_mode", team_mode)
				cm.set_shader_parameter("yr", Vector2(bb.position.y, bb.end.y))
				cm.set_shader_parameter("xr", Vector2(bb.position.x, bb.end.x))
				if sm.normal_enabled and sm.normal_texture:
					cm.set_shader_parameter("normal_tex", sm.normal_texture)
					cm.set_shader_parameter("has_normal", true)
				if sm.roughness_texture:
					cm.set_shader_parameter("rough_tex", sm.roughness_texture)
					cm.set_shader_parameter("has_rough", true)
				_camo_cache[key] = cm
			mi.set_surface_override_material(s, _camo_cache[key])
	for c in n.get_children():
		apply_camo(c, camo, sat, team, team_mode, realism)


## شريط لون الفريق للنماذج المصنوعة قطعة واحدة (البرج ليس جزءاً منفصلاً): [بداية، نهاية] من الارتفاع، بلا تقطيع
const TEAM_BAND := {"mountain_tank": Vector2(0.46, 0.53)}


static func set_team_band(n: Node, kind: String) -> void:
	if not TEAM_BAND.has(kind):
		return
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		for s in mi.get_surface_override_material_count():
			var m := mi.get_surface_override_material(s)
			if m is ShaderMaterial:
				(m as ShaderMaterial).set_shader_parameter("band_y", TEAM_BAND[kind])
				(m as ShaderMaterial).set_shader_parameter("band_seg", false)
	for c in n.get_children():
		set_team_band(c, kind)


## ارتفاع قاعدة المبنى لكل نسخة (لغبار الارتفاع في building_realism و armor)
static func set_base_y(n: Node, y: float) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).set_instance_shader_parameter("base_y", y)
	for c in n.get_children():
		set_base_y(c, y)


## دفاعات لها نماذج واقعية مصممة (GLB) بدل الرأس المبني بالكود: "static" = موقع ثابت لا يدور كله
const GLB_DEFENSES := {"stinger": "static", "flame_tower": "turret", "flak_cannon": "turret", "fire_base": "turret", "tesla": "static", "laser_turret": "turret", "sniper_tower": "static", "aa": "turret", "missile_tower": "turret", "patriot": "turret", "turret": "turret", "fortress_cannon": "turret", "gatling": "turret", "hidden_cannon": "static"}
## ارتفاع الفوهة ومدى تقدّمها (نسبة من حجم النموذج) للنماذج الدوّارة
const GLB_MUZZLE := {"flame_tower": Vector3(0, 0.36, 0.5), "flak_cannon": Vector3(0, 0.9, 0.45), "fire_base": Vector3(0, 0.85, 0.5), "tesla": Vector3(0, 0.9, 0.0), "laser_turret": Vector3(0, 0.47, 0.5), "sniper_tower": Vector3(0, 0.8, 0.25), "aa": Vector3(0, 0.75, 0.4), "missile_tower": Vector3(0, 0.55, 0.45), "patriot": Vector3(0, 0.75, 0.45), "turret": Vector3(0, 0.36, 0.5), "fortress_cannon": Vector3(0, 0.5, 0.5), "gatling": Vector3(0, 0.42, 0.5), "hidden_cannon": Vector3(0, 0.55, 0.5)}


## نماذج ملوّنة بألوان الرؤوس (بلا خامة): مادة تستعمل لون الرأس مع تفاصيل سطح بإسقاط ثلاثي
const VCOL_MODELS := ["demo_trap", "hidden_cannon"]
## مبانٍ مصممة بألوان مسطحة (بلا خامات) خارج الدفاعات المسلحة: تُكسى بخامات حسب اسم المادة
const FLAT_MODELS := ["bunker"]


static func _vcol(n: Node) -> void:
	if not _mats.has("vcol"):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 0.88
		m.metallic = 0.15
		m.normal_enabled = true
		m.normal_texture = tex("burned_ground_01", "nor")
		m.normal_scale = 0.8
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(1.6, 1.6, 1.6)
		_mats["vcol"] = m
	if n is MeshInstance3D:
		(n as MeshInstance3D).material_override = _mats["vcol"]
	for c in n.get_children():
		_vcol(c)


## نماذج مصممة بألوان مسطحة (بلا خامات): نحوّل كل مادة إلى درع واقعي بخامة واتساخ،
## ونترك الزجاج والأجزاء المضيئة كما هي
static func _texturize(n: Node) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var sm := mi.get_active_material(i) as StandardMaterial3D
			if sm == null or sm.albedo_texture != null or sm.emission_enabled:
				continue
			var nm := sm.resource_name.to_lower()
			if "glass" in nm or "lens" in nm:
				# زجاج عاكس داكن (نوافذ، عدسات)
				var gm := StandardMaterial3D.new()
				gm.albedo_color = sm.albedo_color.linear_to_srgb().darkened(0.2)
				gm.metallic = 0.6
				gm.roughness = 0.08
				gm.metallic_specular = 0.8
				mi.set_surface_override_material(i, gm)
				continue
			if "amber" in nm or "ceramic" in nm:
				continue
			var c := sm.albedo_color
			if nm == "neutral":
				c = Color(0.16, 0.17, 0.1)    # مادة بلا لون في التصميم: طلاء زيتوني (قيمة خطية)
			var metallic := "steel" in nm or "metal" in nm or "pewter" in nm or "iron" in nm or "graphite" in nm
			var armor := "armor" in nm or "olive" in nm or "coating" in nm or "drab" in nm
			# ألوان glTF خطية: نحوّلها لفضاء الألوان المعتاد مع تشبّع أوضح قليلاً
			c = c.linear_to_srgb()
			c = Color.from_hsv(c.h, minf(1.0, c.s * 1.7), minf(1.0, c.v * 0.95))
			if "concrete" in nm or "stone" in nm or "ballast" in nm:
				mi.set_surface_override_material(i, armor_mat(c.darkened(0.42), 0.0, 0.0, 1.3, "concrete_wall_008", true))
				continue
			if "canvas" in nm or "scrim" in nm or "cord" in nm or "hessian" in nm or "sand" in nm:
				var fc := Color.from_hsv(c.h, minf(1.0, c.s * 1.3), c.v * (0.62 if "scrim" in nm else 0.8))
				mi.set_surface_override_material(i, armor_mat(fc, 0.0, 0.0, 0.5, "forest_ground_04" if "scrim" in nm else "burned_ground_01"))
				continue
			if metallic:
				# السبطانات والأجزاء الميكانيكية: معدن مدفع داكن مائل للزرقة
				c = c.lerp(Color(0.2, 0.21, 0.23), 0.55)
			mi.set_surface_override_material(i, armor_mat(c, 0.25 if armor else 0.0, 0.75 if metallic else 0.25, 0.7 if metallic else 1.0, "metal_plate", true))
	for ch in n.get_children():
		_texturize(ch)


## يستبدل مواد النموذج المصمم: الأجزاء المعدنية (اسم مادتها فيه steel/metal) بالمعدن، والباقي بالمادة الأساسية
static func _override_named(n: Node, base: Material, metal: Material) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var sm: Material = mi.mesh.surface_get_material(i)
			var nm := (sm.resource_name if sm else "").to_lower()
			mi.set_surface_override_material(i, metal if ("steel" in nm or "metal" in nm or "iron" in nm) else base)
	for c in n.get_children():
		_override_named(c, base, metal)


static func _generated_building(kind: String, size: Vector2i, tc: Color) -> Dictionary:
	if kind == "wall":
		return {}    # الحاجز الخرساني يُبنى في building_model ليصطف مع جيرانه
	var w := size.x * Data.CELL
	var dd := size.y * Data.CELL
	var gun: bool = kind in ["turret", "aa", "gatling", "tesla", "fire_base"] or (Data.BUILDINGS.has(kind) and Data.BUILDINGS[kind].has("weapon"))
	if gun and not (GLB_DEFENSES.has(kind) and ModelLib.has(kind)):
		return _defense_building(kind, w, dd, tc)
	if kind == "airfield":
		return _airfield_building(w, dd, tc)
	var g := ModelLib.instance(kind, tc, Vector2(w, dd) * 0.99)
	if g.is_empty():
		return {}
	if kind in VCOL_MODELS:
		_vcol(g.root)
	var root := Node3D.new()
	var d := {"root": root, "turret": null, "spinner": null, "muzzle": Vector3.ZERO, "glow": null,
		"doors": [], "missile": null}
	bx(root, Vector3(w - 0.3, 1.6, dd - 0.3), Vector3(0, -0.82, 0), concrete(CONCRETE.darkened(0.35)))
	if not gun and not Data.BUILDINGS.get(kind, {}).get("mine", false):
		# قاعدة خرسانية فاتحة بحافة مشطوفة تبرز قليلاً حول المبنى (تفصل المبنى بصرياً عن الرمل)
		bbx(root, Vector3(w - 0.05, 0.42, dd - 0.05), Vector3(0, -0.13, 0), armor_mat(Color(0.24, 0.23, 0.21), 0.0, 0.0, 1.4, "concrete_wall_008"))
	var model: Node3D = g.root
	model.position.y = 0.0
	if kind in FLAT_MODELS:
		_texturize(model)
	var lift := 0.0
	if gun and not Data.BUILDINGS.get(kind, {}).get("stealth", false):
		lift = _fort_base(root, minf(w, dd) * 0.5, tc, GLB_DEFENSES.get(kind, "") == "static")
	model.position.y = lift
	root.add_child(model)
	var gs: Vector3 = g.size
	if gun:
		if GLB_DEFENSES.get(kind, "") == "static":
			# موقع ثابت (القاذفات جزء من النموذج): محور تصويب غير مرئي يطلق من ارتفاع القاذفات
			var aim := pivot(root, Vector3(0, lift, 0))
			d.turret = aim
			var sf: Vector3 = GLB_MUZZLE.get(kind, Vector3(0, 0.8, 0.3))
			d.muzzle = Vector3(0, gs.y * sf.y, minf(gs.x, gs.z) * sf.z)
		else:
			d.turret = model
			var mf: Vector3 = GLB_MUZZLE.get(kind, Vector3(0, 0.6, 0.55))
			d.muzzle = Vector3(0, gs.y * mf.y, gs.z * mf.z)
			# سبطانات دوّارة (الغاتلينغ): المحور المفصول عند تحميل النموذج
			var sp := model.find_child("spin_pivot", true, false)
			if sp:
				d.barrels = sp
		_texturize(model)
	if kind == "silo":
		var missile := pivot(root, Vector3(0, -6.0, 0))
		cy(missile, 0.55, 6.5, Vector3(0, 3.25, 0), mat(Color(0.9, 0.9, 0.88), 0.4, 0.3))
		add(missile, cyl_mesh(0.0, 0.55, 1.4, 12), mat(tc, 0.4, 0.2, 0.3), Vector3(0, 7.2, 0))
		missile.visible = false
		d.missile = missile
	# علم الفريق عند الزاوية
	var small: bool = kind in ["turret", "aa", "gatling", "bunker", "wall", "tunnel", "radar", "demo_trap"] or GLB_DEFENSES.has(kind)
	if kind != "wall" and not Data.BUILDINGS.get(kind, {}).get("stealth", false):
		var fl := make_flag(tc, cur_faction, 3.0 if small else 5.0, 1.0 if small else 1.9, 0.62 if small else 1.15)
		(fl.root as Node3D).position = Vector3(w * 0.42, 0, dd * 0.42)
		(fl.root as Node3D).rotation.y = randf_range(-0.4, 0.4) - PI * 0.75
		root.add_child(fl.root)
	# شريط بلون الفريق حول قاعدة المبنى
	var band_m := mat(tc, 0.6, 0.0, 0.5)
	bx(root, Vector3(w - 0.25, 0.22, 0.06), Vector3(0, -0.08, dd * 0.5 - 0.17), band_m)
	bx(root, Vector3(w - 0.25, 0.22, 0.06), Vector3(0, -0.08, -dd * 0.5 + 0.17), band_m)
	bx(root, Vector3(0.06, 0.22, dd - 0.25), Vector3(w * 0.5 - 0.17, -0.08, 0), band_m)
	bx(root, Vector3(0.06, 0.22, dd - 0.25), Vector3(-w * 0.5 + 0.17, -0.08, 0), band_m)
	return d



## برج دفاعي: منصة محصّنة ورأس دوّار مبني بدقة (مدفع ثقيل، قاذف صواريخ جوية، رشاش دوّار)
static func _defense_building(kind: String, w: float, dd: float, tc: Color) -> Dictionary:
	var root := Node3D.new()
	var d := {"root": root, "turret": null, "spinner": null, "muzzle": Vector3.ZERO, "glow": null,
		"doors": [], "missile": null, "barrels": null}
	bx(root, Vector3(w - 0.3, 1.6, dd - 0.3), Vector3(0, -0.82, 0), concrete(CONCRETE.darkened(0.35)))
	var r := minf(w, dd) * 0.5
	var lift := _fort_base(root, r, tc)
	var tur := pivot(root, Vector3(0, lift, 0))
	tur.scale = Vector3.ONE * 1.05
	var pc := faction_paint(cur_faction)
	var armor := armor_mat(pc)
	var armor_d := armor_mat(pc.darkened(0.15), 0.7)
	var steel := armor_mat(Color(0.27, 0.27, 0.26), 0.0, 0.7, 0.6)
	var team := armor_mat(tc.lerp(pc, 0.4).darkened(0.1), 0.0, 0.3, 0.8)
	cy(tur, r * 0.5, 0.25, Vector3(0, 0.12, 0), steel, Vector3.ZERO, -1.0, 16)
	match kind:
		"turret":
			# بيت مدفع مدرع بزوايا مائلة ومدفعان طويلان
			bbx(tur, Vector3(1.9, 0.8, 2.0), Vector3(0, 0.65, -0.1), armor)
			bbx(tur, Vector3(1.9, 0.55, 0.9), Vector3(0, 0.82, 0.95), armor, Vector3(-0.55, 0, 0))
			bbx(tur, Vector3(1.5, 0.32, 1.5), Vector3(0, 1.2, -0.25), armor_d)
			bbx(tur, Vector3(2.1, 0.5, 1.6), Vector3(0, 0.55, -0.2), armor_d, Vector3(0, 0, 0))
			bbx(tur, Vector3(1.05, 0.55, 0.4), Vector3(0, 0.78, 1.15), steel)
			for sx in [-1.0, 1.0]:
				cy(tur, 0.12, 2.6, Vector3(sx * 0.3, 0.8, 2.45), steel, Vector3(PI / 2, 0, 0), 0.1, 10)
				cy(tur, 0.17, 0.45, Vector3(sx * 0.3, 0.8, 2.6), steel, Vector3(PI / 2, 0, 0), -1.0, 12)
				bbx(tur, Vector3(0.3, 0.24, 0.42), Vector3(sx * 0.3, 0.8, 3.75), steel)
				cy(tur, 0.15, 0.5, Vector3(sx * 0.3, 0.8, 1.5), armor_d, Vector3(PI / 2, 0, 0), -1.0, 10)
				bbx(tur, Vector3(0.05, 0.2, 1.3), Vector3(sx * 1.07, 0.6, -0.1), team)
			cy(tur, 0.26, 0.12, Vector3(0.45, 1.42, -0.5), armor_d, Vector3.ZERO, -1.0, 12)
			bbx(tur, Vector3(0.22, 0.25, 0.2), Vector3(-0.45, 1.48, -0.2), steel)
			bbx(tur, Vector3(1.4, 0.3, 0.5), Vector3(0, 0.75, -1.25), steel)
			_turret_kit(tur, Vector3(0, 1.36, -0.25), 0.75, 0.75, steel, armor_d)
			d.muzzle = Vector3(0, 0.8, 4.0)
		"aa":
			# حاملة قاذفين بأربعة صواريخ لكل منهما ورادار دوّار
			bbx(tur, Vector3(1.0, 0.7, 1.1), Vector3(0, 0.6, 0), armor)
			bbx(tur, Vector3(2.4, 0.25, 0.5), Vector3(0, 0.95, 0.1), steel)
			for sx in [-1.0, 1.0]:
				var pod := pivot(tur, Vector3(sx * 0.95, 1.15, 0.1))
				pod.rotation.x = -0.45
				bbx(pod, Vector3(0.72, 0.72, 1.9), Vector3.ZERO, armor)
				bbx(pod, Vector3(0.05, 0.18, 1.4), Vector3(sx * 0.37, 0.15, 0), team)
				for k in 4:
					var q := Vector3(-0.17 + (k % 2) * 0.34, -0.17 + (k / 2) * 0.34, 0.96)
					cy(pod, 0.13, 0.04, q, mat(Color(0.85, 0.85, 0.8), 0.6), Vector3(PI / 2, 0, 0), -1.0, 10)
					cy(pod, 0.06, 0.05, q + Vector3(0, 0, 0.02), mat(Color(0.7, 0.15, 0.1), 0.5), Vector3(PI / 2, 0, 0), -1.0, 8)
			cy(tur, 0.06, 1.0, Vector3(0, 1.4, -0.45), steel)
			var dish := pivot(tur, Vector3(0, 1.95, -0.45))
			add(dish, cyl_mesh(0.55, 0.2, 0.18, 14), steel, Vector3(0, 0, 0.05), Vector3(PI / 2 - 0.3, 0, 0))
			cy(dish, 0.03, 0.4, Vector3(0, 0.05, 0.25), steel, Vector3(PI / 2, 0, 0))
			d.spinner = dish
			d.muzzle = Vector3(0, 1.4, 1.3)
		"tesla":
			# برج تسلا: عمود عازل بحلقات نحاسية وكرة توهج زرقاء في القمة
			var copper := mat(Color(0.72, 0.45, 0.25), 0.4, 0.8)
			cy(tur, 0.32, 2.2, Vector3(0, 1.2, 0), steel, Vector3.ZERO, 0.42, 12)
			for k in 5:
				cy(tur, 0.55 - k * 0.06, 0.12, Vector3(0, 0.6 + k * 0.42, 0), copper, Vector3.ZERO, -1.0, 16)
			var orb := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.42
			sm.height = 0.84
			orb.mesh = sm
			orb.material_override = mat(Color(0.45, 0.7, 1.0), 0.2, 0.0, 3.0)
			orb.position = Vector3(0, 2.55, 0)
			tur.add_child(orb)
			d.glow = orb
			d.muzzle = Vector3(0, 2.55, 0)
		"fire_base":
			# قاعدة نيران: مدفع هاوتزر طويل على منصة مدرعة
			bbx(tur, Vector3(1.8, 0.7, 1.9), Vector3(0, 0.6, -0.2), armor)
			bbx(tur, Vector3(1.6, 0.9, 0.2), Vector3(0, 1.0, 0.75), armor_d, Vector3(-0.2, 0, 0))
			cy(tur, 0.17, 3.6, Vector3(0, 1.35, 2.2), steel, Vector3(PI / 2 - 0.3, 0, 0), 0.14, 12)
			bbx(tur, Vector3(0.38, 0.34, 0.5), Vector3(0, 1.88, 3.9), steel, Vector3(-0.3, 0, 0))
			bbx(tur, Vector3(0.05, 0.25, 1.2), Vector3(0.92, 0.6, -0.2), team)
			d.muzzle = Vector3(0, 2.0, 4.0)
		"gatling":
			# رشاش دوّار بستة سبطانات، درع أمامي، وصندوق ذخيرة
			bbx(tur, Vector3(1.1, 0.8, 1.3), Vector3(0, 0.6, -0.1), armor)
			bbx(tur, Vector3(1.6, 1.0, 0.16), Vector3(0, 0.75, 0.62), armor_d, Vector3(-0.15, 0, 0))
			cy(tur, 0.38, 0.55, Vector3(-0.85, 0.6, -0.1), armor_d, Vector3(0, 0, PI / 2), -1.0, 14)
			bbx(tur, Vector3(0.5, 0.12, 0.35), Vector3(-0.45, 0.8, 0.1), steel)
			bbx(tur, Vector3(0.05, 0.22, 1.0), Vector3(0.56, 0.62, -0.1), team)
			var bar := pivot(tur, Vector3(0, 0.78, 0.7))
			cy(bar, 0.22, 0.5, Vector3(0, 0, 0.2), steel, Vector3(PI / 2, 0, 0), -1.0, 12)
			for k in 6:
				var a := k * TAU / 6.0
				cy(bar, 0.055, 1.9, Vector3(cos(a) * 0.15, sin(a) * 0.15, 1.2), steel, Vector3(PI / 2, 0, 0), -1.0, 6)
			cy(bar, 0.24, 0.1, Vector3(0, 0, 1.25), steel, Vector3(PI / 2, 0, 0), -1.0, 12)
			cy(bar, 0.24, 0.12, Vector3(0, 0, 2.05), steel, Vector3(PI / 2, 0, 0), -1.0, 12)
			d.barrels = bar
			d.muzzle = Vector3(0, 0.78, 2.6)
		"patriot":
			# منظومة باتريوت: قاعدة مدرعة وحاوية إطلاق مائلة بأربع خلايا ورادار مسطّح
			bbx(tur, Vector3(1.5, 0.55, 1.8), Vector3(0, 0.45, -0.1), armor)
			var box := pivot(tur, Vector3(0, 0.95, -0.2))
			box.rotation.x = -0.6
			bbx(box, Vector3(1.7, 0.9, 2.4), Vector3(0, 0.45, 0.3), armor)
			bbx(box, Vector3(0.05, 0.25, 2.0), Vector3(0.86, 0.5, 0.3), team)
			for k in 4:
				var q := Vector3(-0.42 + (k % 2) * 0.84, 0.22 + (k / 2) * 0.46, 1.52)
				bbx(box, Vector3(0.7, 0.36, 0.04), q, steel)
				cy(box, 0.13, 0.05, q + Vector3(0, 0, 0.02), mat(Color(0.75, 0.75, 0.7), 0.6), Vector3(PI / 2, 0, 0), -1.0, 10)
			bbx(tur, Vector3(1.1, 1.0, 0.12), Vector3(0, 1.0, -1.15), mat(Color(0.35, 0.37, 0.33), 0.5, 0.4), Vector3(0.25, 0, 0))
			for x in [-0.3, 0.0, 0.3]:
				for y in [0.75, 1.05, 1.3]:
					bbx(tur, Vector3(0.22, 0.2, 0.02), Vector3(x, y, -1.07), mat(Color(0.2, 0.22, 0.2), 0.4, 0.5), Vector3(0.25, 0, 0))
			d.muzzle = Vector3(0, 2.0, 1.6)
			d.pair_gap = 0.5
		"fortress_cannon":
			# قلعة: بيت مدفع خرساني سميك بزوايا مائلة ومدفعان ضخمان بمكابح فوهة
			var conc := concrete(CONCRETE.darkened(0.05))
			bbx(tur, Vector3(2.2, 0.9, 2.2), Vector3(0, 0.55, -0.1), conc)
			bbx(tur, Vector3(2.2, 0.7, 0.9), Vector3(0, 0.75, 1.05), conc, Vector3(-0.6, 0, 0))
			bbx(tur, Vector3(1.8, 0.4, 1.8), Vector3(0, 1.15, -0.25), armor_d)
			for sx in [-1.0, 1.0]:
				bbx(tur, Vector3(0.5, 0.5, 0.5), Vector3(sx * 0.5, 0.85, 1.25), steel)
				cy(tur, 0.16, 2.9, Vector3(sx * 0.5, 0.85, 2.7), steel, Vector3(PI / 2, 0, 0), 0.13, 12)
				cy(tur, 0.22, 0.5, Vector3(sx * 0.5, 0.85, 2.9), steel, Vector3(PI / 2, 0, 0), -1.0, 12)
				bbx(tur, Vector3(0.42, 0.3, 0.5), Vector3(sx * 0.5, 0.85, 4.15), steel)
				bbx(tur, Vector3(0.05, 0.22, 1.6), Vector3(sx * 1.11, 0.6, -0.1), team)
			cy(tur, 0.3, 0.2, Vector3(0, 1.45, -0.5), armor_d, Vector3.ZERO, 0.25, 12)
			_turret_kit(tur, Vector3(0, 1.35, -0.25), 0.9, 0.9, steel, armor_d)
			d.muzzle = Vector3(0, 0.85, 4.4)
			d.pair_gap = 0.65
		"stinger":
			# موقع ستينغر: حفرة بأكياس رمل وقاذفان على حاملين ثلاثيين وصناديق صواريخ
			var tube := mat(Color(0.32, 0.36, 0.26), 0.6, 0.2)
			for sx in [-1.0, 1.0]:
				for k in 3:
					var a := k * TAU / 3.0
					cy(tur, 0.03, 0.9, Vector3(sx * 0.6 + cos(a) * 0.25, 0.4, sin(a) * 0.25), steel, Vector3(cos(a) * 0.3, 0, sin(a) * -0.3), -1.0, 5)
				cy(tur, 0.11, 1.5, Vector3(sx * 0.6, 0.95, 0.2), tube, Vector3(PI / 2 - 0.35, 0, 0), -1.0, 10)
				cy(tur, 0.15, 0.25, Vector3(sx * 0.6, 1.2, 0.85), tube, Vector3(PI / 2 - 0.35, 0, 0), 0.11, 10)
				bbx(tur, Vector3(0.12, 0.2, 0.18), Vector3(sx * 0.75, 0.95, 0.0), steel)
			var crate := tmat("metal_plate", Color(0.4, 0.42, 0.28), 1.0, 0.1)
			bbx(tur, Vector3(0.9, 0.35, 0.45), Vector3(0, 0.18, -0.7), crate)
			bbx(tur, Vector3(0.9, 0.35, 0.45), Vector3(0.1, 0.5, -0.7), crate)
			bbx(tur, Vector3(0.05, 0.12, 0.4), Vector3(0.56, 0.5, -0.7), team)
			d.muzzle = Vector3(0, 1.25, 1.0)
			d.pair_gap = 0.78
		"hidden_cannon":
			# مدفع منخفض تحت شبكة تمويه (الشبكة لا تدور)
			bbx(tur, Vector3(1.4, 0.45, 1.6), Vector3(0, 0.3, -0.1), armor_d)
			bbx(tur, Vector3(1.2, 0.5, 0.15), Vector3(0, 0.45, 0.65), armor, Vector3(-0.3, 0, 0))
			cy(tur, 0.13, 2.6, Vector3(0, 0.45, 2.0), steel, Vector3(PI / 2, 0, 0), 0.11, 10)
			bbx(tur, Vector3(0.3, 0.22, 0.35), Vector3(0, 0.45, 3.3), steel)
			bbx(tur, Vector3(0.05, 0.15, 1.0), Vector3(0.71, 0.35, -0.1), team)
			# شبكة تمويه متدلّية بملمس أوراق وبقع ألوان الجيش
			var net := armor_mat(pc.lerp(Color(0.4, 0.38, 0.24), 0.5), 1.0, 0.0, 0.2, "forest_ground_04")
			var tent := add(root, prism_mesh(Vector3(w * 1.05, 0.9, dd * 1.05)), net, Vector3(0, lift + 1.3, 0))
			tent.rotation.y = 0.25
			var tent2 := add(root, prism_mesh(Vector3(w * 0.9, 0.7, dd * 0.8)), net, Vector3(0.3, lift + 1.4, -0.2))
			tent2.rotation.y = PI / 2 + 0.1
			for k in 7:
				var a := k * TAU / 7.0
				var rag := bx(root, Vector3(0.6, 0.04, 0.5), Vector3(cos(a) * w * 0.35, lift + 1.05 + (k % 3) * 0.12, sin(a) * dd * 0.35),
					mat(Color(0.36, 0.4, 0.24) if k % 2 == 0 else Color(0.6, 0.52, 0.34), 0.95))
				rag.rotation = Vector3(randf_range(-0.4, 0.4), a, randf_range(-0.3, 0.3))
			for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				cy(root, 0.05, 1.3, Vector3(c.x * w * 0.4, lift + 0.6, c.y * dd * 0.4), mat(Color(0.35, 0.27, 0.18), 0.9))
			_turret_kit(tur, Vector3(0, 0.53, -0.3), 0.7, 0.6, steel, armor_d)
			d.muzzle = Vector3(0, 0.45, 3.5)
		"sniper_tower":
			# برج مراقبة عالٍ: أربعة أرجل فولاذية، سلّم، وغرفة محصّنة بأكياس رمل في القمة
			var leg := mat(Color(0.33, 0.33, 0.3), 0.6, 0.5)
			var hgt := 3.4
			for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				cy(root, 0.09, hgt, Vector3(c.x * 0.95, lift + hgt * 0.5, c.y * 0.95), leg, Vector3(c.y * -0.06, 0, c.x * 0.06), -1.0, 6)
			for y in [1.0, 2.2]:
				for sx in [-1.0, 1.0]:
					bx(root, Vector3(0.05, 0.05, 1.9), Vector3(sx * 0.92, lift + y, 0), leg, Vector3(0.9 * sx, 0, 0))
					bx(root, Vector3(1.9, 0.05, 0.05), Vector3(0, lift + y, sx * 0.92), leg, Vector3(0, 0, 0.9 * sx))
			for k in 9:
				bx(root, Vector3(0.5, 0.04, 0.06), Vector3(0.4, lift + 0.3 + k * 0.36, 1.15), leg)
			bx(root, Vector3(2.4, 0.15, 2.4), Vector3(0, lift + hgt, 0), concrete(CONCRETE.darkened(0.2)))
			var sand := tmat("burned_ground_01", Color(0.78, 0.68, 0.5), 1.2, 0.0)
			for sx in [-1.0, 1.0]:
				bx(root, Vector3(2.3, 0.55, 0.35), Vector3(0, lift + hgt + 0.35, sx * 1.0), sand)
				bx(root, Vector3(0.35, 0.55, 1.6), Vector3(sx * 1.0, lift + hgt + 0.35, 0), sand)
			for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				cy(root, 0.05, 1.3, Vector3(c.x * 1.05, lift + hgt + 0.7, c.y * 1.05), leg, Vector3.ZERO, -1.0, 5)
			add(root, prism_mesh(Vector3(2.7, 0.6, 2.7)), mat(Color(0.42, 0.4, 0.3), 0.9), Vector3(0, lift + hgt + 1.65, 0))
			tur.position.y = lift + hgt + 0.1
			tur.scale = Vector3.ONE
			bbx(tur, Vector3(0.45, 0.6, 0.35), Vector3(0, 0.55, -0.1), mat(Color(0.42, 0.42, 0.3), 0.9))
			cy(tur, 0.04, 1.3, Vector3(0, 0.75, 0.6), steel, Vector3(PI / 2, 0, 0), -1.0, 6)
			cy(tur, 0.06, 0.35, Vector3(0, 0.85, 0.25), steel, Vector3(PI / 2, 0, 0), -1.0, 8)
			bbx(tur, Vector3(0.05, 0.25, 0.3), Vector3(0.23, 0.55, -0.1), team)
			d.muzzle = Vector3(0, 0.75, 1.25) / 1.05
		"missile_tower":
			# برج صواريخ موجّهة: عمود قصير، حاضنتا صواريخ أنبوبيتان وجهاز توجيه بصري
			bbx(tur, Vector3(1.1, 0.8, 1.2), Vector3(0, 0.55, -0.1), armor)
			cy(tur, 0.35, 0.3, Vector3(0, 1.1, -0.1), steel, Vector3.ZERO, -1.0, 12)
			bbx(tur, Vector3(0.5, 0.45, 0.6), Vector3(0, 1.45, 0.0), armor_d)
			cy(tur, 0.14, 0.2, Vector3(0, 1.5, 0.35), mat(Color(0.2, 0.5, 0.6), 0.1, 0.4, 0.6), Vector3(PI / 2, 0, 0), -1.0, 10)
			for sx in [-1.0, 1.0]:
				var tb := pivot(tur, Vector3(sx * 0.85, 1.15, 0.1))
				tb.rotation.x = -0.12
				for k in 2:
					cy(tb, 0.16, 1.9, Vector3(0, k * 0.34 - 0.17, 0.2), armor, Vector3(PI / 2, 0, 0), -1.0, 10)
					cy(tb, 0.1, 0.04, Vector3(0, k * 0.34 - 0.17, 1.16), mat(Color(0.7, 0.15, 0.1), 0.5), Vector3(PI / 2, 0, 0), -1.0, 8)
				bbx(tb, Vector3(0.05, 0.4, 1.2), Vector3(sx * 0.19, 0, 0.2), team)
			_turret_kit(tur, Vector3(0, 0.95, -0.4), 0.55, 0.5, steel, armor_d)
			d.muzzle = Vector3(0, 1.15, 1.4)
			d.pair_gap = 1.1
		"laser_turret":
			# برج ليزر: عمود مضلّع، رأس كروي بعدسة متوهجة وزعانف تبريد
			cy(tur, 0.45, 1.3, Vector3(0, 0.75, 0), steel, Vector3.ZERO, 0.6, 8)
			var head := MeshInstance3D.new()
			var hs := SphereMesh.new()
			hs.radius = 0.62
			hs.height = 1.1
			head.mesh = hs
			head.material_override = armor_mat(pc.lightened(0.08), 0.6, 0.5, 0.8)
			head.position = Vector3(0, 1.75, 0)
			tur.add_child(head)
			for k in 5:
				bbx(tur, Vector3(0.04, 0.5, 0.6), Vector3(-0.3 + k * 0.15, 1.85, -0.55), steel)
			cy(tur, 0.17, 1.2, Vector3(0, 1.75, 0.9), steel, Vector3(PI / 2, 0, 0), 0.12, 10)
			var lens := cy(tur, 0.13, 0.06, Vector3(0, 1.75, 1.5), mat(Color(1.0, 0.25, 0.2), 0.1, 0.0, 4.0), Vector3(PI / 2, 0, 0), -1.0, 10)
			d.glow = lens
			bbx(tur, Vector3(0.05, 0.2, 0.7), Vector3(0.63, 1.75, 0), team)
			d.muzzle = Vector3(0, 1.75, 1.55)
		"flak_cannon":
			# مدفع م/ط رباعي: مقعد رامٍ ومجموعتا سبطانتين مرفوعتين
			bbx(tur, Vector3(1.4, 0.5, 1.4), Vector3(0, 0.4, 0), armor)
			bbx(tur, Vector3(1.6, 0.9, 0.12), Vector3(0, 0.85, 0.55), armor_d, Vector3(-0.25, 0, 0))
			bbx(tur, Vector3(0.45, 0.5, 0.45), Vector3(0, 0.85, -0.3), steel)
			for sx in [-1.0, 1.0]:
				var gp := pivot(tur, Vector3(sx * 0.55, 1.0, 0.2))
				gp.rotation.x = -0.75
				bbx(gp, Vector3(0.38, 0.4, 0.8), Vector3.ZERO, armor_d)
				for k in 2:
					cy(gp, 0.05, 1.7, Vector3(-0.09 + k * 0.18, 0.08, 1.2), steel, Vector3(PI / 2, 0, 0), -1.0, 6)
					cy(gp, 0.075, 0.25, Vector3(-0.09 + k * 0.18, 0.08, 2.0), steel, Vector3(PI / 2, 0, 0), -1.0, 6)
				bbx(gp, Vector3(0.05, 0.18, 0.6), Vector3(sx * 0.2, 0, 0), team)
			_turret_kit(tur, Vector3(0, 0.65, -0.1), 0.7, 0.6, steel, armor_d)
			d.muzzle = Vector3(0, 2.1, 1.3)
			d.pair_gap = 0.7
		"flame_tower":
			# برج لهب: مخبأ خرساني منخفض، خزانا وقود، وقاذف لهب بفوهة متوهجة
			var conc := concrete(CONCRETE.darkened(0.1))
			cy(tur, 0.85, 0.9, Vector3(0, 0.5, -0.1), conc, Vector3.ZERO, 0.75, 10)
			for sx in [-1.0, 1.0]:
				cy(tur, 0.26, 1.0, Vector3(sx * 0.45, 1.25, -0.6), armor_mat(Color(0.42, 0.2, 0.13), 0.0, 0.4, 1.0), Vector3(PI / 2, 0, 0), -1.0, 12)
				for e in [-0.38, 0.38]:
					cy(tur, 0.27, 0.05, Vector3(sx * 0.45, 1.25, -0.6 + e), steel, Vector3(PI / 2, 0, 0), -1.0, 12)
				cy(tur, 0.04, 0.6, Vector3(sx * 0.3, 1.2, -0.1), steel, Vector3(0, 0, PI / 2), -1.0, 6)
			bbx(tur, Vector3(0.6, 0.45, 0.7), Vector3(0, 1.05, 0.55), armor_d)
			cy(tur, 0.09, 1.2, Vector3(0, 1.05, 1.3), steel, Vector3(PI / 2, 0, 0), 0.14, 10)
			var pilot := cy(tur, 0.11, 0.08, Vector3(0, 1.05, 1.92), mat(Color(1.0, 0.55, 0.15), 0.2, 0.0, 3.0), Vector3(PI / 2, 0, 0), -1.0, 8)
			d.glow = pilot
			bbx(tur, Vector3(0.05, 0.2, 0.8), Vector3(0.84, 0.6, -0.1), team)
			d.muzzle = Vector3(0, 1.05, 2.0)
	if kind != "sniper_tower":
		_base_clutter(root, r, lift)
	d.turret = tur
	d.muzzle = (d.muzzle as Vector3) * 1.05
	var fl := make_flag(tc, cur_faction, 2.4, 0.75, 0.47)
	(fl.root as Node3D).position = Vector3(w * 0.42, 0, dd * 0.42)
	(fl.root as Node3D).rotation.y = randf_range(-0.4, 0.4) - PI * 0.75
	root.add_child(fl.root)
	return d


## تفاصيل عسكرية فوق رأس الدفاع: فتحة قائد بمقبض، مناظير، هوائي، قاذفات دخان، وصندوق عدّة
static func _turret_kit(tur: Node3D, top: Vector3, hw: float, hd: float, steel: Material, dark: Material) -> void:
	cy(tur, 0.26, 0.1, top + Vector3(hw * 0.45, 0.05, -hd * 0.3), dark, Vector3.ZERO, -1.0, 14)
	cy(tur, 0.22, 0.06, top + Vector3(hw * 0.45, 0.13, -hd * 0.3), steel, Vector3(0.0, 0, 0.0), -1.0, 14)
	bbx(tur, Vector3(0.18, 0.03, 0.03), top + Vector3(hw * 0.45, 0.18, -hd * 0.3), steel)
	for i in 3:
		var a := -0.6 + i * 0.6
		bbx(tur, Vector3(0.09, 0.08, 0.06), top + Vector3(hw * 0.45 + sin(a) * 0.3, 0.07, -hd * 0.3 + cos(a) * 0.3), mat(Color(0.12, 0.16, 0.18), 0.15, 0.6))
	bbx(tur, Vector3(0.22, 0.14, 0.18), top + Vector3(-hw * 0.4, 0.07, hd * 0.25), dark)
	bbx(tur, Vector3(0.16, 0.06, 0.02), top + Vector3(-hw * 0.4, 0.09, hd * 0.25 + 0.1), mat(Color(0.15, 0.2, 0.22), 0.1, 0.6))
	cy(tur, 0.05, 0.12, top + Vector3(-hw * 0.7, 0.06, -hd * 0.7), steel, Vector3.ZERO, -1.0, 6)
	cy(tur, 0.012, 1.6, top + Vector3(-hw * 0.7, 0.9, -hd * 0.7), mat(Color(0.1, 0.1, 0.1), 0.6), Vector3(0.12, 0, 0), -1.0, 4)
	for sx in [-1.0, 1.0]:
		for k in 3:
			cy(tur, 0.045, 0.22, Vector3(sx * (hw + 0.02), top.y - 0.18, top.z + hd * 0.1 + k * 0.1), dark, Vector3(-0.6, 0, sx * -0.5), -1.0, 6)
		bbx(tur, Vector3(0.08, 0.22, hd * 0.9), Vector3(sx * (hw + 0.05), top.y - 0.35, top.z - hd * 0.35), dark)
	bbx(tur, Vector3(hw * 1.1, 0.06, 0.04), top + Vector3(0, 0.02, -hd * 0.95), steel)


## ذخيرة وعتاد حول قاعدة الدفاع: صناديق ذخيرة، جراكن وقود، وشبكة تمويه ملفوفة
static func _base_clutter(root: Node3D, r: float, lift: float) -> void:
	var crate := tmat("metal_plate", Color(0.36, 0.38, 0.26), 1.3, 0.2)
	var can := mat(Color(0.3, 0.33, 0.22), 0.55, 0.3)
	var a0 := randf() * TAU
	for i in 2:
		var a := a0 + i * 2.4
		var p := Vector3(cos(a) * r * 0.62, lift, sin(a) * r * 0.62)
		var b := bx(root, Vector3(0.5, 0.26, 0.3), p + Vector3(0, 0.13, 0), crate)
		b.rotation.y = a
		var b2 := bx(root, Vector3(0.5, 0.26, 0.3), p + Vector3(0.05, 0.39, 0.02), crate)
		b2.rotation.y = a + 0.15
		var j := bx(root, Vector3(0.12, 0.34, 0.24), p + Vector3(0.38 * cos(a + 1.6), 0.17, 0.38 * sin(a + 1.6)), can)
		j.rotation.y = a


## المطار: ساحة أسفلت أمامية بثلاثة مواقف مرقّمة للطائرات، وحظيرة وبرج مراقبة في الخلف (+Z هو الأمام)
const AIRFIELD_PADS := [Vector3(-4.6, 0, 3.0), Vector3(0, 0, 3.0), Vector3(4.6, 0, 3.0)]


static func _airfield_building(w: float, dd: float, tc: Color) -> Dictionary:
	var root := Node3D.new()
	var d := {"root": root, "turret": null, "spinner": null, "muzzle": Vector3.ZERO, "glow": null,
		"doors": [], "missile": null}
	bx(root, Vector3(w - 0.2, 1.6, dd - 0.2), Vector3(0, -0.78, 0), concrete(CONCRETE.darkened(0.2)))
	var yellow := mat(Color(0.95, 0.78, 0.15), 0.6, 0.0, 0.15)
	var white := mat(Color(0.92, 0.92, 0.9), 0.6)
	# النموذج المصمم بخامة مأخوذة من صورته الأصلية: برج مراقبة ورادار، حظيرة مقوسة، صهريج وقود،
	# مواقف مرقمة، ومدرج بعلاماته وأضوائه. الطائرات تصطف على المدرج الأمامي (AIRFIELD_PADS)
	var g := ModelLib.instance("airfield", tc, Vector2(w * 0.99, dd * 0.99))
	if not g.is_empty():
		root.add_child(g.root)
		d.af_size = g.size     # لحساب مواقع المواقف والمدرج (unit.gd: _af)
	else:
		_airfield_procedural(root, d, w, dd, tc, yellow, white)
	var band_m := mat(tc, 0.6, 0.0, 0.5)
	bx(root, Vector3(w - 0.25, 0.22, 0.06), Vector3(0, -0.08, -dd * 0.5 + 0.17), band_m)
	var fl := make_flag(tc, cur_faction, 5.0, 1.9, 1.15)
	(fl.root as Node3D).position = Vector3(-w * 0.44, 0, -dd * 0.42)
	(fl.root as Node3D).rotation.y = -PI * 0.75
	root.add_child(fl.root)
	return d


## المهبط القديم المبني بالكود (احتياطي إن غاب النموذج)
static func _airfield_procedural(root: Node3D, d: Dictionary, w: float, dd: float, tc: Color, yellow: Material, white: Material) -> void:
	var asphalt := tmat("asphalt_02", Color(0.5, 0.5, 0.5), 0.5, 0.0)
	# الساحة الأمامية
	bx(root, Vector3(w - 0.3, 0.06, dd * 0.55), Vector3(0, 0.03, dd * 0.21), asphalt)
	for i in AIRFIELD_PADS.size():
		var p: Vector3 = AIRFIELD_PADS[i]
		# إطار الموقف وخط الدخول ورقم بسيط
		for sx in [-1.0, 1.0]:
			bx(root, Vector3(0.12, 0.02, 4.4), Vector3(p.x + sx * 2.15, 0.075, p.z), yellow)
		bx(root, Vector3(4.4, 0.02, 0.12), Vector3(p.x, 0.075, p.z - 2.2), yellow)
		bx(root, Vector3(0.1, 0.02, 2.6), Vector3(p.x, 0.075, p.z + 1.2), white)
		for k in i + 1:
			bx(root, Vector3(0.12, 0.02, 0.55), Vector3(p.x - 1.5 + k * 0.25, 0.075, p.z - 1.5), white)
	# الحظيرة وبرج المراقبة
	bx(root, Vector3(w * 0.6, 3.0, dd * 0.4), Vector3(-w * 0.15, 1.5, -dd * 0.27), tmat("corrugated_iron", Color(0.6, 0.62, 0.55), 1.0, 0.3))
	var tx := w * 0.36
	var tz := -dd * 0.3
	bx(root, Vector3(1.4, 4.6, 1.4), Vector3(tx, 2.3, tz), concrete(CONCRETE))
	bx(root, Vector3(2.2, 1.2, 2.2), Vector3(tx, 5.2, tz), mat(Color(0.25, 0.4, 0.5), 0.15, 0.4, 0.3))
	bx(root, Vector3(2.5, 0.2, 2.5), Vector3(tx, 5.9, tz), concrete(CONCRETE.darkened(0.2)))
	d.spinner = pivot(root, Vector3(tx, 6.3, tz))
	bx(d.spinner, Vector3(1.6, 0.5, 0.08), Vector3.ZERO, mat(Color(0.3, 0.3, 0.3), 0.5, 0.6))


## منصة دفاعية محصّنة: قاعدة خرسانية ثمانية الأضلاع، حلقة مزدوجة من أكياس الرمل، وحزام بلون الفريق.
## تعيد ارتفاع سطح المنصة الذي يجلس عليه البرج.
static func _fort_base(root: Node3D, r: float, tc: Color, light := false) -> float:
	# قاعدة دفاع واقعية منصوبة في الأرض: بلاطة خرسانية مثمنة بحافة مشطوفة تبرز قليلاً فوق التراب،
	# حولها ساتر ترابي منخفض وأكياس رمل متفرقة، وحلقة دوران فولاذية تحت الرأس
	var h := 0.22
	var conc := armor_mat(Color(0.36, 0.35, 0.32), 0.0, 0.0, 1.2, "concrete_wall_008")
	# البلاطة الخرسانية (جزء منها تحت الأرض)
	cy(root, r * 0.82, h + 0.3, Vector3(0, (h - 0.3) * 0.5, 0), conc, Vector3.ZERO, r * 0.86, 8)
	cy(root, r * 0.78, 0.05, Vector3(0, h + 0.005, 0), armor_mat(Color(0.32, 0.31, 0.29), 0.0, 0.0, 1.4, "concrete_wall_008"), Vector3.ZERO, r * 0.82, 8)
	# شريط رفيع بلون الفريق على حافة البلاطة
	cy(root, r * 0.83, 0.05, Vector3(0, h - 0.06, 0), mat(tc.darkened(0.3), 0.7), Vector3.ZERO, r * 0.87, 8)
	if light:
		return h
	# حلقة الدوران الفولاذية ومسامير التثبيت
	var steel := armor_mat(Color(0.26, 0.26, 0.25), 0.0, 0.7, 0.7)
	cy(root, r * 0.5, 0.08, Vector3(0, h + 0.04, 0), steel, Vector3.ZERO, r * 0.52, 20)
	for i in 8:
		var a := i * TAU / 8.0 + 0.2
		cy(root, 0.05, 0.06, Vector3(cos(a) * r * 0.62, h + 0.03, sin(a) * r * 0.62), steel, Vector3.ZERO, -1.0, 6)
	# أكياس رمل متفرقة على الساتر (ليست حلقة كاملة)
	var sand := tmat("burned_ground_01", Color(0.74, 0.64, 0.47), 1.2, 0.0)
	var a0 := randf() * TAU
	for seg in 3:
		var base_a := a0 + seg * TAU / 3.0
		for k in 4:
			var a := base_a + k * 0.16
			for layer in 2:
				var bag := bx(root, Vector3(0.66, 0.26, 0.4), Vector3(cos(a + layer * 0.08) * r * 0.95, 0.17 + layer * 0.24, sin(a + layer * 0.08) * r * 0.95), sand)
				bag.rotation.y = -a + PI * 0.5
				bag.scale = Vector3.ONE * randf_range(0.9, 1.08)
	return h


## مبنى مدني أو بئر نفط: نموذج مولَّد إن وُجد، وإلا مبنى بسيط بخامات حقيقية. مع علم يظهر عند الاحتلال.
static func structure_model(kind: String, size: Vector2i) -> Dictionary:
	var w := size.x * Data.CELL
	var dd := size.y * Data.CELL
	var root := Node3D.new()
	bx(root, Vector3(w - 0.3, 1.4, dd - 0.3), Vector3(0, -0.72, 0), concrete(CONCRETE.darkened(0.3)))
	var g := ModelLib.instance(kind, Color(0.7, 0.7, 0.7), Vector2(w, dd) * 0.95)
	var h: float = Data.STRUCTURES[kind].height
	if not g.is_empty():
		(g.root as Node3D).position.y = 0.0
		root.add_child(g.root)
		h = (g.size as Vector3).y
	elif kind == "oil":
		cy(root, 0.8, 2.4, Vector3(-0.8, 1.2, -0.6), tmat("metal_plate", Color(0.6, 0.6, 0.55), 0.8, 0.5))
		bx(root, Vector3(0.3, 3.2, 0.3), Vector3(0.9, 1.6, 0.4), tmat("metal_plate", METAL, 0.8, 0.6))
		bx(root, Vector3(0.25, 0.3, 2.6), Vector3(0.9, 3.3, 0.4), tmat("metal_plate", Color(0.15, 0.15, 0.15), 0.8, 0.6), Vector3(0.25, 0, 0))
	else:
		bx(root, Vector3(w * 0.85, h, dd * 0.85), Vector3(0, h * 0.5, 0), concrete(Color(0.78, 0.72, 0.62)))
		for i in 3:
			bx(root, Vector3(0.8, 0.6, 0.08), Vector3(-w * 0.28 + i * w * 0.28, h * 0.6, dd * 0.43), mat(Color(0.08, 0.08, 0.08)))
	var fl := make_flag(Color.WHITE, 0, 3.2, 1.3, 0.8)
	(fl.root as Node3D).position = Vector3(w * 0.42, h - 0.2, dd * 0.42)
	(fl.root as Node3D).rotation.y = -PI * 0.75
	root.add_child(fl.root)
	(fl.cloth as Node3D).visible = false
	return {"root": root, "flag": fl.cloth, "flag_mat": fl.mat, "height": h}



# ------------------------------------------------------------------ الأعلام

## الجيش الحالي عند بناء النموذج (لشعار العلم)
static var cur_faction := 0
static var _flag_tex := {}


## صورة العلم: لون الفريق، شريطان داكنان، وشعار الجيش بالأبيض والذهبي
static func flag_texture(tc: Color, faction: int) -> Texture2D:
	var key := "%s_%d" % [tc.to_html(), faction]
	if _flag_tex.has(key):
		return _flag_tex[key]
	var W := 96
	var H := 60
	var img := Image.create_empty(W, H, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.2
	var gold := Color(1.0, 0.82, 0.35)
	for y in H:
		for x in W:
			var c := tc
			if y < 6 or y >= H - 6:
				c = tc.darkened(0.45)
			elif y < 8 or y >= H - 8:
				c = gold
			# الشعار في الثلث القريب من السارية
			var ex := (x - 30.0) / 17.0
			var ey := (y - 30.0) / 17.0
			if _emblem(faction, ex, ey):
				c = Color(0.97, 0.96, 0.92)
			c = c.lightened(noise.get_noise_2d(x, y) * 0.05)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_flag_tex[key] = t
	return t


## شعار كل جيش: شيفرون، درع، هلال، جناحان، برق، قمة جبل
static func _emblem(f: int, x: float, y: float) -> bool:
	var r := sqrt(x * x + y * y)
	match f:
		0:  # جبهة الصقر: شيفرون (رأس سهم)
			return absf(y - absf(x) * 0.9 + 0.3) < 0.22 and absf(x) < 0.85
		1:  # الفيلق الحديدي: درع
			return absf(x) < 0.6 - maxf(0.0, y) * 0.55 and y > -0.7 and y < 0.85 and not (absf(x) < 0.38 - maxf(0.0, y) * 0.4 and y > -0.48 and y < 0.55)
		2:  # كتائب الصحراء: هلال
			return r < 0.8 and sqrt((x - 0.32) * (x - 0.32) + y * y) > 0.62
		3:  # سرب العقاب: جناحان
			return absf(y + absf(x) * 0.35 - 0.1) < 0.16 and absf(x) < 0.95 or r < 0.22
		4:  # درع البرق: برق متعرج
			return absf(x - (0.35 if y < 0.0 else -0.35) + y * 0.6) < 0.18 and absf(y) < 0.9
		5:  # الحرس الجبلي: قمة جبل
			return y > -0.7 + absf(x) * 1.4 and y < 0.7 and absf(x) < 1.0
	return r < 0.5


## علم يرفرف على سارية بقمة ذهبية. length/height مقاس القماش بالمتر
static func make_flag(tc: Color, faction: int, pole_h: float, length: float, height: float, finial := true) -> Dictionary:
	var root := Node3D.new()
	var steel := mat(Color(0.55, 0.55, 0.52), 0.35, 0.85)
	cy(root, 0.035 if pole_h > 2.0 else 0.022, pole_h, Vector3(0, pole_h * 0.5, 0), steel, Vector3.ZERO, -1.0, 6)
	if finial:
		ball(root, 0.07, Vector3(0, pole_h + 0.05, 0), Color(1.0, 0.8, 0.3), 0.0)
	var q := QuadMesh.new()
	q.size = Vector2(length, height)
	q.subdivide_width = 10
	q.subdivide_depth = 3
	var cloth := MeshInstance3D.new()
	cloth.mesh = q
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/flag.gdshader")
	sm.set_shader_parameter("tex", flag_texture(tc, faction))
	sm.set_shader_parameter("phase", randf() * TAU)
	sm.set_shader_parameter("amp", 0.09 * length)
	sm.set_shader_parameter("freq", 4.0 / maxf(length, 0.3))
	cloth.material_override = sm
	cloth.position = Vector3(length * 0.5 + 0.03, pole_h - height * 0.5 - 0.05, 0)
	cloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(cloth)
	return {"root": root, "cloth": cloth, "mat": sm}


static var _panel_tex := {}


## تحويل عقدة بالنسبة لأحد أسلافها (تعمل قبل إضافة النموذج للمشهد)
static func _rel_xform(n: Node3D, ancestor: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur and cur != ancestor:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t


static var _hazard: StandardMaterial3D


## خامة شرائط التحذير المائلة الصفراء/السوداء
static func hazard_mat() -> StandardMaterial3D:
	if _hazard == null:
		var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 64:
				var on := int(floor((x + y) / 16.0)) % 2 == 0
				var c := Color(0.92, 0.72, 0.1) if on else Color(0.08, 0.08, 0.07)
				img.set_pixel(x, y, c.darkened(randf() * 0.12))
		img.generate_mipmaps()
		_hazard = StandardMaterial3D.new()
		_hazard.albedo_texture = ImageTexture.create_from_image(img)
		_hazard.roughness = 0.75
		_hazard.uv1_triplanar = true
		_hazard.uv1_scale = Vector3(1.2, 1.2, 1.2)
	return _hazard


## ضوء تحذير صغير متوهج (يومض عبر Building)
static func beacon(p: Node3D, pos: Vector3, c: Color, size := 0.11) -> MeshInstance3D:
	var b := ball(p, size, pos, c, 4.0)
	b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cy(p, size * 0.9, size * 0.6, pos - Vector3(0, size * 0.9, 0), mat(Color(0.15, 0.15, 0.15), 0.6, 0.5), Vector3.ZERO, -1.0, 8)
	return b


static var _blend_mat: ShaderMaterial


## دمج القاعدة مع الأرض: شبكة رقيقة تتبع ارتفاع الأرض حول المبنى (تعمل على كل أنواع العرض، بعكس Decal)
## center: موضع المبنى في العالم، half: نصف أبعاد القاعدة، round: قاعدة دائرية (الأبراج)
static func ground_blend(main: Node, center: Vector3, half: Vector2, margin: float, round := false, mode := 0,
		track_len := 9.0, dir := 1.0) -> MeshInstance3D:
	if _blend_mat == null:
		_blend_mat = ShaderMaterial.new()
		_blend_mat.shader = preload("res://shaders/ground_blend.gdshader")
		_blend_mat.set_shader_parameter("dirt_tex", tex("dry_ground_01", "diff"))
		_blend_mat.set_shader_parameter("dirt_nor", tex("rocky_trail", "nor"))
		_blend_mat.set_shader_parameter("grav_tex", tex("gravelly_sand", "diff"))
		_blend_mat.render_priority = -2
	var m: ShaderMaterial = _blend_mat.duplicate()
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("half_size", half)
	m.set_shader_parameter("margin", margin)
	m.set_shader_parameter("round_shape", round)
	m.set_shader_parameter("seed", randf() * 10.0)
	m.set_shader_parameter("track_len", track_len)
	var ex := half + Vector2(margin, margin)
	if mode == 1:
		ex = Vector2(1.6, track_len)
	var step := 0.6
	var nx := maxi(2, int(ceil(ex.x * 2.0 / step)) + 1)
	var nz := maxi(2, int(ceil(ex.y * 2.0 / step)) + 1)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z0 := -ex.y if mode == 0 else 0.0
	var zl := ex.y * 2.0 if mode == 0 else ex.y
	for j in nz:
		for i in nx:
			var x := -ex.x + ex.x * 2.0 * i / (nx - 1)
			var z := (z0 + zl * j / (nz - 1)) * dir
			var y: float = main.ground_y(center.x + x, center.z + z) - center.y + 0.05
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(x, y, z))
	for j in nz - 1:
		for i in nx - 1:
			var k := j * nx + i
			st.add_index(k)
			st.add_index(k + 1)
			st.add_index(k + nx)
			st.add_index(k + 1)
			st.add_index(k + nx + 1)
			st.add_index(k + nx)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static var _blob_tex: Texture2D


## ظل تلامس ناعم تحت الوحدة (يحاكي الإطباق المحيطي): بقعة داكنة تُسقط على الأرض فقط
static func contact_shadow(w: float, l: float) -> Decal:
	if _blob_tex == null:
		var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 64:
				var dx := (x - 31.5) / 32.0
				var dy := (y - 31.5) / 32.0
				var r := sqrt(dx * dx + dy * dy)
				var a := clampf(1.0 - r, 0.0, 1.0)
				img.set_pixel(x, y, Color(0, 0, 0, pow(a, 1.6) * 0.75))
		_blob_tex = ImageTexture.create_from_image(img)
	var d := Decal.new()
	d.texture_albedo = _blob_tex
	d.size = Vector3(w, 2.0, l)
	d.cull_mask = 2
	d.upper_fade = 0.5
	d.lower_fade = 0.5
	d.add_to_group("contact_shadow")
	return d


static var _pad_tex: Texture2D


## أرضية تحت المبنى: تراب مدكوك وخرسانة بحواف ناعمة تتلاشى في الأرض (تُسقط على الأرض فقط)
static func ground_pad(w: float, dd: float) -> Decal:
	if _pad_tex == null:
		var src: Image = (tex("concrete_wall_008", "diff") as Texture2D).get_image()
		if src.is_compressed():
			src.decompress()
		src = src.duplicate()
		src.resize(128, 128)
		var noise := FastNoiseLite.new()
		noise.frequency = 0.08
		var img := Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
		for y in 128:
			for x in 128:
				var u := absf(x - 63.5) / 64.0
				var v := absf(y - 63.5) / 64.0
				var edge := maxf(u, v)
				var nz := noise.get_noise_2d(x, y) * 0.12
				var a := 1.0 - smoothstep(0.62 + nz, 0.98, edge)
				var c := src.get_pixel(x, y)
				# أغمق قليلاً قرب الجدران (اتساخ وظل)
				var dark := lerpf(0.62, 0.85, smoothstep(0.35, 0.7, edge))
				img.set_pixel(x, y, Color(c.r * dark, c.g * dark * 0.97, c.b * dark * 0.92, a * 0.92))
		_pad_tex = ImageTexture.create_from_image(img)
	var d := Decal.new()
	d.texture_albedo = _pad_tex
	d.size = Vector3(w + 4.0, 3.0, dd + 4.0)
	d.cull_mask = 2
	d.upper_fade = 0.3
	d.lower_fade = 0.3
	return d
