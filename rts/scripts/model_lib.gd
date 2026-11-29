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
}
const BUILDINGS := ["hq", "power", "refinery", "barracks", "factory", "airfield", "turret", "aa", "silo"]

static var _scenes := {}
static var _info := {}
static var _yaw := {}


static func path_for(kind: String) -> String:
	var dir := "units" if UNITS.has(kind) else "buildings"
	return "res://assets/%s/%s.glb" % [dir, kind]


static func has(kind: String) -> bool:
	if not _scenes.has(kind):
		var p := path_for(kind)
		_scenes[kind] = load(p) if ResourceLoader.exists(p) else null
		if _scenes[kind]:
			_fix_materials((_scenes[kind] as PackedScene).instantiate(), {})
	return _scenes[kind] != null


## مواد النماذج المولَّدة لامعة وفاتحة أكثر من اللازم تحت شمس الصحراء: نجعلها مطفأة وأغمق قليلاً.
## المواد مشتركة بين كل نسخ المشهد، فيكفي تعديلها مرة واحدة.
static func _fix_materials(n: Node, done: Dictionary) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var mesh := (n as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			var m := mesh.surface_get_material(i)
			if m is BaseMaterial3D and not done.has(m):
				done[m] = true
				var bm := m as BaseMaterial3D
				bm.albedo_color = Color(0.78, 0.76, 0.72)
				bm.roughness = maxf(bm.roughness, 0.85)
				bm.metallic = minf(bm.metallic, 0.15)
				bm.metallic_specular = 0.3
	for c in n.get_children():
		_fix_materials(c, done)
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
	spin.rotation.y = _yaw.get(kind, UNITS.get(kind, {}).get("yaw", 0.0))
	var acc: Array = []
	_aabb(model, Transform3D.IDENTITY, acc)
	if acc.is_empty():
		return {}
	var box: AABB = acc[0]
	var s := 1.0
	if fit != Vector2.ZERO:
		# المبنى: يملأ مساحته على الأرض
		s = minf(fit.x / maxf(box.size.x, 0.01), fit.y / maxf(box.size.z, 0.01))
	elif UNITS[kind].has("height"):
		s = UNITS[kind].height / maxf(box.size.y, 0.01)
	else:
		s = UNITS[kind].len / maxf(maxf(box.size.x, box.size.z), 0.01)
	model.scale = Vector3.ONE * s
	var c := box.get_center() * s
	model.position = Vector3(-c.x, -box.position.y * s, -c.z)
	var overlay := StandardMaterial3D.new()
	overlay.albedo_color = Color(tc.r, tc.g, tc.b, 0.07 if fit != Vector2.ZERO else 0.13)
	overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	overlay.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	_tint(model, overlay)
	var size := box.size * s
	return {"root": holder, "spin": spin, "size": size, "anim": find_anim(model)}
