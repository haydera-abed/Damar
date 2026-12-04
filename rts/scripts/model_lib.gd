class_name ModelLib
extends RefCounted
## نماذج واقعية مولَّدة (GLB) في assets/units و assets/buildings.
## يحمّل النموذج، يضبط حجمه ليطابق مقاس اللعبة، يضعه على الأرض، ويلوّنه خفيفاً بلون الفريق.
## إن لم يوجد الملف تعود اللعبة للنماذج المبنية بالكود.

## الطول المطلوب (متر) لأطول بعد أفقي، وتصحيح الاتجاه (اللعبة تعتبر +Z الأمام)
const UNITS := {
	"tank": {"len": 4.4, "yaw": PI / 2},
	"jeep": {"len": 3.4, "yaw": PI / 2},
	"harvester": {"len": 4.6, "yaw": PI / 2},
	"dozer": {"len": 3.9, "yaw": PI / 2},
	"heli": {"len": 8.0, "yaw": PI / 2},
	"rifle": {"height": 2.0, "yaw": 0.0},
	"rocket": {"height": 2.0, "yaw": 0.0},
	"heavy_tank": {"len": 5.0, "yaw": PI / 2},
	"artillery": {"len": 5.2, "yaw": PI / 2},
	"mlrs": {"len": 4.8, "yaw": PI / 2},
	"flak_tank": {"len": 4.2, "yaw": PI / 2},
	"conscript": {"height": 2.0, "yaw": 0.0},
	"technical": {"len": 3.8, "yaw": PI / 2},
	"buggy": {"len": 3.0, "yaw": PI / 2},
	"quad": {"len": 2.0, "yaw": PI / 2},
	"old_tank": {"len": 3.8, "yaw": PI / 2},
	"militia": {"height": 1.95, "yaw": 0.0},
	"rpg_militia": {"height": 1.95, "yaw": 0.0},
	"sniper": {"height": 1.95, "yaw": 0.0},
	"shock_trooper": {"height": 2.0, "yaw": 0.0},
	"mortar": {"height": 1.95, "yaw": 0.0},
	"flamer": {"height": 2.0, "yaw": 0.0},
	"apc": {"len": 4.6, "yaw": PI / 2},
	"drone": {"len": 4.6, "yaw": PI / 2},
	"gunship": {"len": 9.5, "yaw": PI / 2},
	"laser_tank": {"len": 4.6, "yaw": PI / 2},
	"missile_carrier": {"len": 5.0, "yaw": PI / 2},
	"tank_destroyer": {"len": 4.6, "yaw": PI / 2},
	"fighter": {"len": 4.3, "yaw": PI / 2},
	"bomber": {"len": 5.2, "yaw": PI / 2},
	"lightning_aa": {"len": 4.3, "yaw": 0.0},
	"mountain_tank": {"len": 4.5, "yaw": 0.0},
	"eagle_tank_hunter": {"len": 4.2, "yaw": 0.0},
}
const MAP_OBJECTS := ["house", "apartment", "oil", "hospital", "repair_bay", "reinforce_pad", "arty_platform"]
## تقسيم النموذج إلى هيكل وبرج دوّار (بإحداثيات النموذج الأصلية، قبل التدوير والتحجيم)
const TURRET_SPLIT := {
	# رشاش العربة: سبطانته في النموذج تتجه للخلف فنديره نصف دورة (flip)
	"jeep": {"y": 0.36, "min_y": 0.34, "x0": -0.36, "x1": 0.32, "z": 0.28, "barrel_z": 0.0, "barrel_y": 9.0,
		"pivot": Vector3(-0.02, 0.0, -0.04), "muzzle": Vector3(-0.32, 0.47, -0.1)},
	# رشاش السيارة المسلحة: كتلة بلا سبطانة واضحة فنضيف سبطانة حقيقية [الارتفاع، الطول، نصف القطر]
	"technical": {"y": 0.25, "min_y": 0.235, "x0": 0.15, "x1": 0.97, "z": 0.16, "barrel_z": 0.0, "barrel_y": 9.0,
		"pivot": Vector3(0.45, 0.0, 0.0), "muzzle": Vector3(0.95, 0.35, 0.0), "flip": true},
}
static var _split_cache := {}

const BUILDINGS := ["hq", "power", "refinery", "barracks", "factory", "airfield", "turret", "aa", "silo", "bunker", "gatling", "radar", "tunnel", "hacker", "strategy", "drop_zone", "reactor", "black_market", "air_control", "stinger", "flame_tower", "flak_cannon", "fire_base", "tesla", "laser_turret", "sniper_tower", "missile_tower", "patriot", "fortress_cannon", "gatling", "hidden_cannon"]
## دوران النماذج المولَّدة للمباني حتى تتجه فوهاتها إلى +Z
const BUILDING_YAW := {"stinger": PI / 2, "flak_cannon": PI}

## أقصى ارتفاع (متر) للدفاعات المصممة حتى تبقى أصغر بوضوح من المصانع والمباني (المصنع نحو 6 أمتار)
const DEF_MAX_H := {"sniper_tower": 4.4, "tesla": 4.2, "fire_base": 2.8, "patriot": 2.8, "aa": 2.8, "stinger": 2.0, "fortress_cannon": 2.8}
const DEF_FILL := 0.82
static var _scenes := {}
static var _info := {}
static var _yaw := {}


static func path_for(kind: String) -> String:
	var dir := "units" if UNITS.has(kind) else ("map" if kind in MAP_OBJECTS else "buildings")
	return "res://assets/%s/%s.glb" % [dir, kind]


static func has(kind: String) -> bool:
	if not _scenes.has(kind):
		var p := path_for(kind)
		_scenes[kind] = load(p) if ResourceLoader.exists(p) else null
		if _scenes[kind]:
			_fix_materials((_scenes[kind] as PackedScene).instantiate(), {}, ModelStyle.bright(kind))
			# النماذج المصممة بمئات الأجزاء المنفصلة: ندمجها في شبكة لكل مادة (أقل استدعاءات رسم على الجوال)
			if Models.GLB_DEFENSES.has(kind) or kind in ["wall", "minefield", "bunker"]:
				_scenes[kind] = _merged((_scenes[kind] as PackedScene), SPIN_PARTS.get(kind, AABB()))
	return _scenes[kind] != null


## أجزاء تدور أثناء الإطلاق (بإحداثيات النموذج): الأجزاء الواقعة بالكامل داخل هذا الصندوق تُفصل في محور دوران
const SPIN_PARTS := {"gatling": AABB(Vector3(-0.235, 0.58, 0.3), Vector3(0.47, 0.47, 1.9))}


static func _merged(ps: PackedScene, spin_box := AABB()) -> PackedScene:
	var src: Node = ps.instantiate()
	var tools := {}    # المادة -> SurfaceTool
	var mats := {}
	var stools := {}
	var smats := {}
	_collect(src, Transform3D.IDENTITY, tools, mats, spin_box, stools, smats)
	src.free()
	var root := Node3D.new()
	root.name = "merged"
	var mesh := ArrayMesh.new()
	for key in tools:
		var st: SurfaceTool = tools[key]
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mats[key])
	var mi := MeshInstance3D.new()
	mi.name = "mesh"
	mi.mesh = mesh
	root.add_child(mi)
	mi.owner = root
	if not stools.is_empty():
		# محور الدوران في مركز الصندوق (محور السبطانات)، والشبكة مزاحة عكسه
		var c := spin_box.get_center()
		var pv := Node3D.new()
		pv.name = "spin_pivot"
		pv.position = Vector3(c.x, c.y, 0.0)
		root.add_child(pv)
		pv.owner = root
		var smesh := ArrayMesh.new()
		for key in stools:
			var st: SurfaceTool = stools[key]
			st.commit(smesh)
			smesh.surface_set_material(smesh.get_surface_count() - 1, smats[key])
		var smi := MeshInstance3D.new()
		smi.name = "spin"
		smi.mesh = smesh
		smi.position = -Vector3(c.x, c.y, 0.0)
		pv.add_child(smi)
		smi.owner = root
	var out := PackedScene.new()
	out.pack(root)
	root.free()
	return out


static func _collect(n: Node, xf: Transform3D, tools: Dictionary, mats: Dictionary,
		spin_box := AABB(), stools := {}, smats := {}) -> void:
	if n is Node3D:
		xf = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var mesh := (n as MeshInstance3D).mesh
		var wb: AABB = xf * mesh.get_aabb()
		if spin_box.size != Vector3.ZERO and spin_box.grow(0.01).encloses(wb):
			tools = stools
			mats = smats
		for i in mesh.get_surface_count():
			var m: Material = (n as MeshInstance3D).get_active_material(i)
			var key: int = m.get_instance_id() if m else 0
			if not tools.has(key):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[key] = st
				mats[key] = m
			(tools[key] as SurfaceTool).append_from(mesh, i, xf)
	for c in n.get_children():
		_collect(c, xf, tools, mats, spin_box, stools, smats)


## مواد النماذج المولَّدة لامعة وفاتحة أكثر من اللازم تحت شمس الصحراء: نجعلها مطفأة وأغمق قليلاً.
## المواد مشتركة بين كل نسخ المشهد، فيكفي تعديلها مرة واحدة.
static func _fix_materials(n: Node, done: Dictionary, bright := 1.0) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var mesh := (n as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			var m := mesh.surface_get_material(i)
			if m is BaseMaterial3D and not done.has(m) and (m as BaseMaterial3D).albedo_texture != null:
				done[m] = true
				var bm := m as BaseMaterial3D
				# السطوع موحّد حسب جدول الأسلوب (ModelStyle)
				# لا نفتّح النماذج أكثر من حدّ معتدل حتى لا تبهت تحت الشمس
				bm.albedo_color = Color(0.82, 0.8, 0.77) * minf(bright, 1.08)
				bm.roughness = maxf(bm.roughness, 0.85)
				bm.metallic = minf(bm.metallic, 0.15)
				bm.metallic_specular = 0.3
	for c in n.get_children():
		_fix_materials(c, done, bright)
	if n.get_parent() == null:
		n.queue_free()


## تصحيح اتجاه يُحمَّل من ملف (يُضبط بعد معاينة النماذج)
static func set_yaw(kind: String, yaw: float) -> void:
	_yaw[kind] = yaw


static func _aabb(n: Node, xf: Transform3D, acc: Array) -> void:
	if n is Node3D:
		xf = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var mi := n as MeshInstance3D
		# الشبكة المربوطة بهيكل عظمي تُرسم بإحداثياتها الأصلية (الهيكل قد يكون بالسنتيمتر)
		var a: AABB = mi.mesh.get_aabb() if mi.skin != null or mi.skeleton != NodePath("..") and mi.get_parent() is Skeleton3D else xf * mi.mesh.get_aabb()
		if acc.is_empty():
			acc.append(a)
		else:
			acc[0] = (acc[0] as AABB).merge(a)
	for c in n.get_children():
		_aabb(c, xf, acc)


static func _tint(n: Node, overlay: Material) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).material_overlay = overlay
	for c in n.get_children():
		_tint(c, overlay)


static func find_anim(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var a := find_anim(c)
		if a:
			return a
	return null


## يعيد {root, aabb} — root حاوية؛ النموذج بداخلها مضبوط الحجم والموضع
static func instance(kind: String, tc: Color, fit: Vector2 = Vector2.ZERO) -> Dictionary:
	if not has(kind):
		return {}
	var model: Node3D = (_scenes[kind] as PackedScene).instantiate()
	var holder := Node3D.new()
	var spin := Node3D.new()
	holder.add_child(spin)
	spin.add_child(model)
	spin.rotation.y = _yaw.get(kind, BUILDING_YAW.get(kind, UNITS.get(kind, {}).get("yaw", 0.0)))
	var acc: Array = []
	_aabb(model, Transform3D.IDENTITY, acc)
	if acc.is_empty():
		return {}
	var box: AABB = acc[0]
	var s := 1.0
	if fit != Vector2.ZERO:
		# المبنى: يملأ مساحته على الأرض
		s = minf(fit.x / maxf(box.size.x, 0.01), fit.y / maxf(box.size.z, 0.01))
		# النماذج النحيلة (برج المراقبة) لا تتضخم إلى ارتفاع غير منطقي
		var mh: float = float(Data.BUILDINGS.get(kind, {}).get("height", 0.0)) * 1.7
		if kind == "bunker":
			s *= 0.86
		if Models.GLB_DEFENSES.has(kind):
			# الدفاعات أصغر من المصانع والمباني: تملأ جزءاً من أرضها وارتفاعها محدود
			s *= DEF_FILL * (1.18 if kind == "hidden_cannon" else 1.0)
			mh = DEF_MAX_H.get(kind, 2.6)
		if mh > 0.0 and box.size.y * s > mh:
			s = mh / box.size.y
	elif UNITS[kind].has("height"):
		s = UNITS[kind].height / maxf(box.size.y, 0.01)
	else:
		s = UNITS[kind].len / maxf(maxf(box.size.x, box.size.z), 0.01)
	var sv := Vector3.ONE * s
	if fit != Vector2.ZERO and not Models.GLB_DEFENSES.has(kind):
		# المباني الطويلة النحيلة (الثكنة): نمدّ البعد القصير قليلاً حتى تملأ أرضها دون تشوّه ظاهر
		var sx := fit.x / maxf(box.size.x, 0.01)
		var sz := fit.y / maxf(box.size.z, 0.01)
		sv.x = s * minf(sx / s, 1.3)
		sv.z = s * minf(sz / s, 1.3)
		sv.y = s * sqrt(maxf(sv.x, sv.z) / s)
	model.scale = sv
	var c := box.get_center() * sv
	model.position = Vector3(-c.x, -box.position.y * sv.y, -c.z)
	var overlay := StandardMaterial3D.new()
	overlay.albedo_color = Color(tc.r, tc.g, tc.b, 0.07 if fit != Vector2.ZERO else 0.13)
	overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	overlay.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	var out := {"root": holder, "spin": spin, "size": box.size * sv, "anim": find_anim(model)}
	if TURRET_SPLIT.has(kind):
		var pv := _split_turret(model, kind)
		if pv:
			out.turret = pv
			var m: Vector3 = (TURRET_SPLIT[kind].muzzle as Vector3) - (TURRET_SPLIT[kind].pivot as Vector3)
			if TURRET_SPLIT[kind].get("flip", false):
				m = Vector3(-m.x, m.y, -m.z)
			out.muzzle = m
	# لا صبغة لونية فوق النماذج (كانت تجعلها باهتة)؛ الفريق يُعرف بالعلم والحلقة الأرضية
	return out


static func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var m := _first_mesh(c)
		if m:
			return m
	return null


static func _is_turret(v: Vector3, cfg: Dictionary) -> bool:
	if v.y < cfg.y:
		return false
	if v.x > cfg.x0 and v.x < cfg.x1 and absf(v.z) < cfg.z:
		return true
	return v.x <= cfg.x0 and absf(v.z) < cfg.barrel_z and v.y > cfg.barrel_y


## يفصل مثلثات البرج والمدفع في شبكة مستقلة تدور حول محورها
static func _split_turret(model: Node3D, kind: String) -> Node3D:
	var mi := _first_mesh(model)
	if mi == null:
		return null
	var cfg: Dictionary = TURRET_SPLIT[kind]
	if not _split_cache.has(kind):
		var src := mi.mesh
		var hull := ArrayMesh.new()
		var tur := ArrayMesh.new()
		for s in src.get_surface_count():
			var arr := src.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			if idx.is_empty():
				idx.resize(verts.size())
				for i in verts.size():
					idx[i] = i
			var hi := PackedInt32Array()
			var ti := PackedInt32Array()
			for t in range(0, idx.size(), 3):
				var a := idx[t]
				var b := idx[t + 1]
				var c := idx[t + 2]
				var is_t := false
				if cfg.has("min_y"):
					var lo := minf(verts[a].y, minf(verts[b].y, verts[c].y))
					is_t = lo >= cfg.min_y and _is_turret((verts[a] + verts[b] + verts[c]) / 3.0, cfg)
				else:
					is_t = _is_turret(verts[a], cfg) and _is_turret(verts[b], cfg) and _is_turret(verts[c], cfg)
				if is_t:
					ti.append_array([a, b, c])
				else:
					hi.append_array([a, b, c])
			for pair: Array in [[hull, hi], [tur, ti]]:
				if (pair[1] as PackedInt32Array).is_empty():
					continue
				var a2 := arr.duplicate()
				a2[Mesh.ARRAY_INDEX] = pair[1]
				(pair[0] as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a2)
				(pair[0] as ArrayMesh).surface_set_material((pair[0] as ArrayMesh).get_surface_count() - 1, src.surface_get_material(s))
		_split_cache[kind] = [hull, tur]
	mi.mesh = _split_cache[kind][0]
	var pivot := Node3D.new()
	pivot.transform = mi.transform * Transform3D(Basis(), cfg.pivot)
	mi.get_parent().add_child(pivot)
	var tm := MeshInstance3D.new()
	tm.mesh = _split_cache[kind][1]
	var pv: Vector3 = cfg.pivot
	if cfg.get("flip", false):
		# نصف دورة حول محور البرج: v' = R(π)·(v − pivot)
		tm.rotation.y = PI
		tm.position = Vector3(pv.x, 0.0, pv.z)
	else:
		tm.position = -pv
	pivot.add_child(tm)
	if cfg.has("barrel"):
		var bcfg: Array = cfg.barrel
		var b := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = bcfg[2]
		cm.bottom_radius = bcfg[2]
		cm.height = bcfg[1]
		cm.radial_segments = 8
		b.mesh = cm
		b.material_override = Models.mat(Color(0.07, 0.07, 0.07), 0.5, 0.6)
		b.rotation.z = PI / 2
		b.position = Vector3(-bcfg[1] * 0.5, bcfg[0], 0.0)
		pivot.add_child(b)
		var box := MeshInstance3D.new()
		box.mesh = Models.box_mesh(Vector3(0.09, 0.05, 0.04))
		box.material_override = b.material_override
		box.position = Vector3(0.02, bcfg[0], 0.0)
		pivot.add_child(box)
	return pivot
