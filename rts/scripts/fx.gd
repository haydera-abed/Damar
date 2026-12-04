class_name Fx
extends Node3D
## مؤثرات المعركة: وميض الفوهة، قذائف متوهجة، صواريخ بلهب ودخان باقٍ، شرر وغبار عند الإصابة،
## انفجارات بطبقات (وميض وضوء، كرة نار، شظايا، شرر، موجة صدمة، دخان كثيف يرتفع)،
## أبراج دبابات تطير عند تدميرها، أنقاض مشتعلة للمباني، وقدرات القائد والصاروخ الاستراتيجي.

var main: Node
var sfx: Sfx
var projectiles: Array = []
var temps: Array = []        # [node, time_left, kind, total, extra]
var movers: Array = []
var decals: Array = []
## اللعب الجماعي: عمق الاستدعاءات المرسلة (لا نرسل ما تستدعيه داخلياً)، وتحديث المؤثرات الذاتي لا يُرسل
var _fxd := 0
var _in_update := false
var net_replay := false
var tosses: Array = []       # أجسام مقذوفة: {node, vel, spin}
var zones: Array = []        # مناطق تأثير مستمر: إشعاع، شعاع الجسيمات، عاصفة البرق

var _quad: QuadMesh
var _tracer_mesh: BoxMesh
var _debris_mesh: BoxMesh
var _fire_mat: StandardMaterial3D
var _smoke_mat: StandardMaterial3D
var _dust_mat: StandardMaterial3D
var _spark_mat: StandardMaterial3D
var _flash_mat: StandardMaterial3D
var _debris_mat: StandardMaterial3D
var _dirt_mat: StandardMaterial3D
var _scorch_tex: Texture2D
var _ring_tex: Texture2D
var _fire_grad: Gradient
var _smoke_grad: Gradient
var _black_smoke_grad: Gradient
var _dust_grad: Gradient
var _spark_grad: Gradient
var _rad_grad: Gradient
var _grow: Curve
var _shrink: Curve
var _fb_curve: Curve
var _trail_curve: Curve
var _trail_grad: Gradient
var _fb_explo_mat: StandardMaterial3D   # صفيحة حركة كرة النار (مرسومة حجمياً)
var _streak_mat: StandardMaterial3D
var _streak_mesh: BoxMesh
var _nuke_stem_grad: Gradient
var _nuke_cap_grad: Gradient
var _noise_tex: NoiseTexture2D
var seqs: Array = []         # تسلسلات طويلة (الانفجار النووي)


func _ready() -> void:
	sfx = Sfx.new()
	add_child(sfx)
	_quad = QuadMesh.new()
	_quad.size = Vector2(1, 1)
	_tracer_mesh = BoxMesh.new()
	_tracer_mesh.size = Vector3(0.05, 0.05, 1.0)
	_debris_mesh = BoxMesh.new()
	_debris_mesh.size = Vector3(0.22, 0.14, 0.3)
	_fire_mat = _pmat(_tex_fire(), true)
	_smoke_mat = _fbmat("smoke", _tex_smoke(7))
	_dust_mat = _fbmat("smoke", _tex_smoke(19))
	_fb_explo_mat = _fbmat("explosion", _tex_fire())
	_streak_mat = StandardMaterial3D.new()
	_streak_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_streak_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_streak_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_streak_mat.vertex_color_use_as_albedo = true
	_streak_mat.albedo_color = Color(1.4, 1.1, 0.8)
	_streak_mesh = BoxMesh.new()
	_streak_mesh.size = Vector3(0.05, 0.75, 0.05)
	_spark_mat = _pmat(_tex_spark(), true)
	_flash_mat = _pmat(_tex_star(), true)
	_flash_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_pools_init.call_deferred()
	_debris_mat = Models.mat(Color(0.1, 0.09, 0.08), 0.9, 0.2)
	_debris_mat.vertex_color_use_as_albedo = false
	_dirt_mat = Models.mat(Color(0.42, 0.34, 0.24), 1.0, 0.0)
	_scorch_tex = _tex_scorch()
	_ring_tex = _tex_ring()
	_fire_grad = _grad([[0.0, Color(1.0, 0.95, 0.75, 1.0)], [0.15, Color(1.0, 0.7, 0.25, 0.95)],
		[0.45, Color(0.9, 0.3, 0.05, 0.7)], [0.75, Color(0.3, 0.1, 0.03, 0.35)], [1.0, Color(0.1, 0.08, 0.06, 0.0)]])
	_smoke_grad = _grad([[0.0, Color(0.25, 0.22, 0.2, 0.0)], [0.08, Color(0.22, 0.2, 0.18, 0.75)],
		[0.6, Color(0.35, 0.33, 0.31, 0.45)], [1.0, Color(0.45, 0.43, 0.4, 0.0)]])
	_black_smoke_grad = _grad([[0.0, Color(0.26, 0.23, 0.2, 0.0)], [0.15, Color(0.28, 0.25, 0.22, 0.5)],
		[0.6, Color(0.38, 0.36, 0.33, 0.32)], [1.0, Color(0.46, 0.44, 0.41, 0.0)]])
	_dust_grad = _grad([[0.0, Color(0.62, 0.53, 0.4, 0.0)], [0.1, Color(0.6, 0.52, 0.4, 0.6)],
		[1.0, Color(0.65, 0.58, 0.46, 0.0)]])
	_rad_grad = _grad([[0.0, Color(0.5, 0.9, 0.3, 0.0)], [0.2, Color(0.45, 0.85, 0.25, 0.35)], [1.0, Color(0.4, 0.7, 0.2, 0.0)]])
	_spark_grad = _grad([[0.0, Color(1.0, 0.95, 0.7, 1.0)], [0.5, Color(1.0, 0.6, 0.2, 0.9)], [1.0, Color(0.8, 0.2, 0.05, 0.0)]])
	_grow = Curve.new()
	_grow.max_value = 3.0
	_grow.add_point(Vector2(0, 0.3))
	_grow.add_point(Vector2(0.25, 0.9))
	_grow.add_point(Vector2(1, 1.6))
	_shrink = Curve.new()
	_shrink.add_point(Vector2(0, 1.0))
	_shrink.add_point(Vector2(1, 0.1))
	_fb_curve = Curve.new()
	_fb_curve.max_value = 3.0
	_fb_curve.add_point(Vector2(0, 0.85))
	_fb_curve.add_point(Vector2(1, 1.25))
	_trail_curve = Curve.new()
	_trail_curve.max_value = 3.0
	_trail_curve.add_point(Vector2(0, 0.35))
	_trail_curve.add_point(Vector2(0.3, 1.1))
	_trail_curve.add_point(Vector2(1, 1.9))
	_trail_grad = _grad([[0.0, Color(1.0, 0.85, 0.6, 0.0)], [0.04, Color(0.95, 0.92, 0.88, 0.85)],
		[0.4, Color(0.8, 0.78, 0.76, 0.5)], [1.0, Color(0.72, 0.71, 0.7, 0.0)]])
	_nuke_stem_grad = _grad([[0.0, Color(1.0, 0.6, 0.25, 0.0)], [0.08, Color(0.95, 0.5, 0.22, 0.85)],
		[0.35, Color(0.5, 0.4, 0.33, 0.75)], [1.0, Color(0.55, 0.52, 0.5, 0.0)]])
	_nuke_cap_grad = _grad([[0.0, Color(1.0, 0.62, 0.28, 0.0)], [0.1, Color(0.9, 0.52, 0.28, 0.9)],
		[0.45, Color(0.58, 0.5, 0.44, 0.78)], [1.0, Color(0.62, 0.6, 0.58, 0.0)]])


# ------------------------------------------------------------------ الخامات المولَّدة

func _grad(pts: Array) -> Gradient:
	var g := Gradient.new()
	g.set_offset(0, pts[0][0])
	g.set_color(0, pts[0][1])
	g.set_offset(1, pts[pts.size() - 1][0])
	g.set_color(1, pts[pts.size() - 1][1])
	for i in range(1, pts.size() - 1):
		g.add_point(pts[i][0], pts[i][1])
	return g


func _pmat(tex: Texture2D, additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = tex
	m.disable_receive_shadows = true
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m


## مادة صفيحة حركة 8×8 (انفجار/دخان مرسوم حجمياً)، وإن لم توجد نستعمل الخامة البديلة
func _fbmat(name: String, fallback: Texture2D) -> StandardMaterial3D:
	var path := "res://assets/fx/%s.png" % name
	if not ResourceLoader.exists(path):
		return _pmat(fallback, false)
	var m := _pmat(load(path), false)
	m.particles_anim_h_frames = 8
	m.particles_anim_v_frames = 8
	m.particles_anim_loop = false
	# حواف ناعمة عند ملامسة الأرض والمباني (بدل خط مقطوع حاد)
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 1.6
	m.set_meta("fb", true)
	return m


## يجعل باعث الجسيمات يعرض صفيحة الحركة كاملة على مدى عمر الجسيم
func _fbize(c: CPUParticles3D) -> void:
	var m := c.material_override as BaseMaterial3D
	if m and m.has_meta("fb"):
		c.anim_speed_min = 1.0
		c.anim_speed_max = 1.0
		# الحجم داخل الشبكة نفسها: بعض المصيّرات (OpenGL) تتجاهل مقياس الجسيمات في وضع اللوحة
		var avg := (c.scale_amount_min + c.scale_amount_max) * 0.75
		c.mesh = _sized_quad(avg)
		c.scale_amount_min = c.scale_amount_min * 1.5 / avg
		c.scale_amount_max = c.scale_amount_max * 1.5 / avg
		c.scale_amount_curve = _trail_curve if c.color_ramp == _trail_grad else _fb_curve


var _quads := {}


func _sized_quad(size: float) -> QuadMesh:
	var k := snappedf(maxf(size, 0.1), 0.25)
	if not _quads.has(k):
		var q := QuadMesh.new()
		q.size = Vector2(k, k)
		_quads[k] = q
	return _quads[k]


func _tex_smoke(seed_value: int) -> Texture2D:
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.frequency = 0.09
	n.fractal_octaves = 4
	var s := 64
	var img := Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var d := Vector2(x - s * 0.5 + 0.5, y - s * 0.5 + 0.5).length() / (s * 0.5)
			var nv := n.get_noise_2d(x, y) * 0.5 + 0.5
			var a := clampf((1.0 - d) * 1.6 - (1.0 - nv) * 0.9, 0.0, 1.0)
			var shade := 0.75 + 0.25 * nv - (0.2 if y > s * 0.55 else 0.0) * d
			img.set_pixel(x, y, Color(shade, shade, shade, a * a))
	return ImageTexture.create_from_image(img)


func _tex_fire() -> Texture2D:
	var n := FastNoiseLite.new()
	n.seed = 3
	n.frequency = 0.12
	var s := 64
	var img := Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var d := Vector2(x - s * 0.5 + 0.5, y - s * 0.5 + 0.5).length() / (s * 0.5)
			var nv := n.get_noise_2d(x, y) * 0.5 + 0.5
			var a := clampf(1.0 - d * (1.1 - nv * 0.5), 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, pow(a, 1.6)))
	return ImageTexture.create_from_image(img)


func _tex_spark() -> Texture2D:
	var s := 16
	var img := Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var d := Vector2(x - 7.5, y - 7.5).length() / 8.0
			img.set_pixel(x, y, Color(1, 1, 1, pow(clampf(1.0 - d, 0.0, 1.0), 2.5)))
	return ImageTexture.create_from_image(img)


func _tex_star() -> Texture2D:
	var s := 64
	var img := Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var p := Vector2(x - 31.5, y - 31.5) / 32.0
			var core := clampf(1.0 - p.length() * 2.2, 0.0, 1.0)
			var rays := clampf(1.0 - absf(p.x) * 14.0, 0.0, 1.0) * clampf(1.0 - absf(p.y), 0.0, 1.0)
			rays = maxf(rays, clampf(1.0 - absf(p.y) * 14.0, 0.0, 1.0) * clampf(1.0 - absf(p.x), 0.0, 1.0))
			var a := clampf(core + rays * 0.8, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)


func _tex_scorch() -> Texture2D:
	var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.15
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
			var a := clampf(1.0 - d + noise.get_noise_2d(x, y) * 0.35, 0.0, 1.0)
			img.set_pixel(x, y, Color(0.05, 0.04, 0.035, smoothstep(0.0, 0.6, a) * 0.88))
	return ImageTexture.create_from_image(img)


func _tex_ring() -> Texture2D:
	var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
			var a := clampf(1.0 - absf(d - 0.8) * 6.0, 0.0, 1.0) * clampf(d * 1.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(0.85, 0.78, 0.65, a * 0.8))
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------ أدوات الجسيمات

## مجمّع الجسيمات (Object Pooling): الباعثات المنتهية تُعاد للاستعمال بدل حذفها وإنشاء غيرها مع كل انفجار
var _ps_pool: Array[CPUParticles3D] = []
const PS_POOL_MAX := 96


## نسبة عدد الجسيمات حسب جودة الرسوم (شاشات الهاتف الصغيرة لا تحتاج كثافة الحاسوب)
func _pmul() -> float:
	return [0.4, 0.6, 0.85, 1.0][clampi(Game.quality, 0, 3)]


func _ps(p: Vector3, mat: Material, grad: Gradient, amount: int, life: float, vel: Vector2, scl: Vector2,
		grav := Vector3.ZERO, spread := 75.0, dir := Vector3.UP, mesh: Mesh = null, one_shot := true) -> CPUParticles3D:
	var c: CPUParticles3D
	var pooled := one_shot and not _ps_pool.is_empty()
	if pooled:
		c = _ps_pool.pop_back()
		c.visible = true
	else:
		c = CPUParticles3D.new()
	if one_shot:
		c.set_meta("pool", true)
		amount = maxi(1, int(round(amount * _pmul())))
	c.mesh = mesh if mesh else _quad
	c.material_override = mat
	c.one_shot = one_shot
	c.explosiveness = 0.9 if one_shot else 0.0
	c.amount = maxi(1, amount)
	c.lifetime = life
	c.direction = dir
	c.spread = spread
	c.initial_velocity_min = vel.x
	c.initial_velocity_max = vel.y
	c.gravity = grav
	c.damping_min = 1.0
	c.damping_max = 3.0
	c.scale_amount_min = scl.x
	c.scale_amount_max = scl.y
	c.scale_amount_curve = _grow if mesh == null else _shrink
	c.color_ramp = grad
	# قيم قد يغيّرها مستدعٍ سابق لنفس الباعث المعاد استعماله
	c.particle_flag_align_y = false
	c.flatness = 0.0
	c.anim_speed_min = 0.0
	c.anim_speed_max = 0.0
	c.angle_min = 0.0
	c.angle_max = 360.0
	c.position = p
	c.local_coords = false
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if mesh == null:
		_fbize(c)
	if not pooled:
		add_child(c)
	c.restart()
	c.emitting = true
	temps.append([c, life + 0.3 if one_shot else 1e9, "plain", life])
	return c


func _light(p: Vector3, energy: float, rng: float, life: float, col := Color(1.0, 0.62, 0.28)) -> void:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	l.position = p
	add_child(l)
	temps.append([l, life, "light", life, energy])


# ------------------------------------------------------------------ مجمّعات MultiMesh (أداء)
## كل ومضات الفوهات تُرسم باستدعاء رسم واحد، وكذلك كل خطوط الرصاص المضيئة:
## بدل إنشاء عقدة ومادة جديدة لكل طلقة (الرشاش يطلق 10 طلقات في الثانية)
const POOL_MAX := 256
var _flash_mm: MultiMeshInstance3D
var _tracer_mm: MultiMeshInstance3D
var _flashes: Array = []     # [موضع، حجم، عمر، عمر كامل، لون، دوران]
var _tracers: Array = []     # [تحويل، عمر، لون]


func _make_pool(mesh: Mesh, mat: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = POOL_MAX
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.extra_cull_margin = 16384.0    # المجمّع يغطي الخريطة كلها
	add_child(mmi)
	return mmi


func _pools_init() -> void:
	var fm := _flash_mat.duplicate() as StandardMaterial3D
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.billboard_keep_scale = true
	fm.vertex_color_use_as_albedo = true
	_flash_mm = _make_pool(_quad, fm)
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.vertex_color_use_as_albedo = true
	tm.albedo_color = Color(4.0, 4.0, 4.0)    # ألوان أعلى من 1 ليلتقطها التوهج
	tm.disable_receive_shadows = true
	_tracer_mm = _make_pool(_tracer_mesh, tm)


func _pools_process(delta: float) -> void:
	if _flash_mm == null:
		return
	var mm := _flash_mm.multimesh
	var n := 0
	for i in range(_flashes.size() - 1, -1, -1):
		var f: Array = _flashes[i]
		f[2] -= delta
		if f[2] <= 0.0:
			_flashes.remove_at(i)
	for f in _flashes:
		if n >= POOL_MAX:
			break
		var k: float = clampf(f[2] / f[3], 0.0, 1.0)
		var sc: float = f[1] * (1.0 + (1.0 - k) * 0.5)
		var bas := Basis(Vector3.FORWARD, f[5]).scaled(Vector3.ONE * sc)
		mm.set_instance_transform(n, Transform3D(bas, f[0]))
		var c: Color = f[4]
		mm.set_instance_color(n, Color(c.r, c.g, c.b, k))
		n += 1
	mm.visible_instance_count = n
	var tmm := _tracer_mm.multimesh
	n = 0
	for i in range(_tracers.size() - 1, -1, -1):
		_tracers[i][1] -= delta
		if _tracers[i][1] <= 0.0:
			_tracers.remove_at(i)
	for t in _tracers:
		if n >= POOL_MAX:
			break
		tmm.set_instance_transform(n, t[0])
		tmm.set_instance_color(n, t[2])
		n += 1
	tmm.visible_instance_count = n


func _billboard(p: Vector3, size: float, life: float, col: Color) -> void:
	if _flash_mm:
		if _flashes.size() < POOL_MAX:
			_flashes.append([p, size, life, life, col, randf() * TAU])
		return
	var mi := MeshInstance3D.new()
	mi.mesh = _quad
	var m := _flash_mat.duplicate() as StandardMaterial3D
	m.vertex_color_use_as_albedo = false
	m.albedo_color = col
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = p
	mi.scale = Vector3.ONE * size
	mi.rotation.z = randf() * TAU
	add_child(mi)
	temps.append([mi, life, "fade", life, m])


func _shockwave(p: Vector3, radius: float, life: float) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2, 2)
	mi.mesh = pm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = _ring_tex
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(p.x, main.ground_y(p.x, p.z) + 0.3, p.z)
	mi.scale = Vector3.ONE * 0.3
	add_child(mi)
	temps.append([mi, life, "wave", life, [m, radius]])


# ------------------------------------------------------------------ الإطلاق والإصابة

## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func shot(from: Vector3, to: Vector3, kind: String, target, dmg: float, attacker) -> void:
	_fw("shot", [from, to, kind, target, dmg, attacker])
	_fxd += 1
	_shot_impl(from, to, kind, target, dmg, attacker)
	_fxd -= 1


func _shot_impl(from: Vector3, to: Vector3, kind: String, target, dmg: float, attacker) -> void:
	var dir := (to - from).normalized()
	match kind:
		"bullet":
			_billboard(from + dir * 0.15, 0.55, 0.05, Color(1.0, 0.8, 0.45))
			if randf() < 0.45:
				_tracer(from, to, Color(1.0, 0.85, 0.45))
			sfx.play("rifle" if not (Entity.valid(attacker) and attacker.kind == "jeep") else "mg", from, -6.0)
			main.apply_hit(target, dmg, attacker)
			_impact(to, target, 0.4)
		"flak":
			_billboard(from + dir * 0.3, 1.0, 0.06, Color(1.0, 0.8, 0.45))
			_tracer(from, to, Color(1.0, 0.75, 0.35))
			sfx.play("flak", from, -2.0)
			main.apply_hit(target, dmg, attacker)
			var burst := to + Vector3(randf_range(-1.5, 1.5), randf_range(-0.5, 1.0), randf_range(-1.5, 1.5))
			_billboard(burst, 1.6, 0.08, Color(1.0, 0.75, 0.4))
			_ps(burst, _smoke_mat, _black_smoke_grad, 4, 2.2, Vector2(0.2, 0.8), Vector2(1.2, 2.0), Vector3(0, 0.3, 0), 180.0)
		"shell":
			var big: bool = Entity.valid(attacker) and attacker.is_building()
			_muzzle_blast(from, dir, 1.0 if big else 1.3)
			sfx.play("cannon", from, 2.0)
			var mi := MeshInstance3D.new()
			mi.mesh = _tracer_mesh
			mi.material_override = Models.mat(Color(1.0, 0.75, 0.35), 1.0, 0.0, 6.0, true)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.scale = Vector3(2.5, 2.5, 1.6)
			add_child(mi)
			mi.position = from
			projectiles.append({"node": mi, "from": from, "to": to, "t": 0.0,
				"dur": from.distance_to(to) / 75.0, "arc": 0.3, "target": target, "dmg": dmg,
				"attacker": attacker, "boom": 0.45, "kind": "shell"})
		"snipe":
			_billboard(from + dir * 0.15, 0.7, 0.05, Color(1.0, 0.85, 0.5))
			_tracer(from, to, Color(1.0, 0.9, 0.6))
			sfx.play("rifle", from, 2.0, 0.72)
			main.apply_hit(target, dmg, attacker)
			_impact(to, target, 0.5)
		"laser":
			_beam(from, to, Color(0.35, 0.75, 1.0), 0.14, 0.12)
			_beam(from, to, Color(0.9, 0.97, 1.0), 0.05, 0.12)
			_billboard(from + dir * 0.2, 1.0, 0.1, Color(0.5, 0.8, 1.0))
			_billboard(to, 1.4, 0.15, Color(0.6, 0.85, 1.0))
			_light(to, 2.0, 6.0, 0.12, Color(0.5, 0.75, 1.0))
			sfx.play("laser", from, -1.0)
			main.apply_hit(target, dmg, attacker)
			_impact(to, target, 0.6)
		"arc":
			for n in 2:
				_lightning(from, to)
			_billboard(to, 1.2, 0.1, Color(0.7, 0.85, 1.0))
			_light(to, 2.2, 6.0, 0.1, Color(0.55, 0.7, 1.0))
			sfx.play("zap", from, -2.0)
			main.apply_hit(target, dmg, attacker)
		"flame":
			var dist := from.distance_to(to)
			_ps(from + dir * 0.3, _fire_mat, _fire_grad, 9, 0.4, Vector2(dist / 0.4 * 0.75, dist / 0.4 * 1.05),
				Vector2(0.35, 0.9), Vector3(0, 1.5, 0), 7.0, dir)
			_ps(to, _fire_mat, _fire_grad, 4, 0.5, Vector2(0.5, 1.5), Vector2(0.6, 1.1), Vector3(0, 2.0, 0), 60.0)
			_light(to, 1.6, 5.0, 0.2)
			sfx.play("flame", from, -3.0)
			main.apply_hit(target, dmg, attacker)
		"rocket":
			_billboard(from + dir * 0.3, 1.2, 0.08, Color(1.0, 0.8, 0.5))
			_ps(from - dir * 0.6, _dust_mat, _smoke_grad, 6, 1.4, Vector2(0.5, 1.5), Vector2(0.8, 1.4), Vector3(0, 0.3, 0), 60.0, -dir)
			sfx.play("rocket", from, -1.0)
			var r := _rocket_node()
			r.position = from
			projectiles.append({"node": r, "from": from, "to": to, "t": 0.0,
				"dur": from.distance_to(to) / 26.0, "arc": 1.0, "target": target, "dmg": dmg,
				"attacker": attacker, "boom": 0.7, "kind": "rocket", "wob": randf() * TAU})


## مدفعية (قوس عالٍ بطيء) وراجمات (رشقة صواريخ متتالية) — ضرر منطقة عند الارتطام
## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func heavy_shot(from: Vector3, to: Vector3, weapon: Dictionary, target, dmg: float, attacker) -> void:
	_fw("heavy_shot", [from, to, weapon, target, dmg, attacker])
	_fxd += 1
	_heavy_shot_impl(from, to, weapon, target, dmg, attacker)
	_fxd -= 1


func _heavy_shot_impl(from: Vector3, to: Vector3, weapon: Dictionary, target, dmg: float, attacker) -> void:
	var team: int = attacker.team if Entity.valid(attacker) else -1
	var splash: float = weapon.get("splash", 3.0)
	if weapon.fx == "bomb":
		# قنبلة تسقط من الطائرة إلى الهدف
		var land := to + Vector3(randf_range(-1.0, 1.0), 0, randf_range(-1.0, 1.0))
		land.y = main.ground_y(land.x, land.z)
		var bomb := MeshInstance3D.new()
		bomb.mesh = Models.cyl_mesh(0.22, 0.22, 1.2, 8)
		bomb.material_override = Models.mat(Color(0.2, 0.21, 0.18), 0.6, 0.4)
		add_child(bomb)
		bomb.position = from
		movers.append({"node": bomb, "from": from, "to": land, "t": 0.0, "dur": 0.9, "kind": "shell", "team": team,
			"dmg": dmg, "radius": splash, "size": 1.8})
		return
	if weapon.fx == "artillery":
		var dir := (to - from).normalized()
		_muzzle_blast(from, dir, 1.6)
		sfx.play("howitzer", from, 4.0)
		var mi := MeshInstance3D.new()
		mi.mesh = _tracer_mesh
		mi.material_override = Models.mat(Color(1.0, 0.7, 0.3), 1.0, 0.0, 6.0, true)
		mi.scale = Vector3(3, 3, 1.4)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mi.position = from
		var land := to + Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5))
		land.y = main.ground_y(land.x, land.z)
		projectiles.append({"node": mi, "from": from, "to": land, "t": 0.0,
			"dur": 1.2 + from.distance_to(land) / 40.0, "arc": from.distance_to(land) * 0.4, "target": null, "dmg": dmg,
			"attacker": attacker, "boom": 1.0, "kind": "shell", "splash": splash, "team": team})
	else:
		var n: int = weapon.get("salvo", 4)
		sfx.play("rocket", from, 2.0, 0.9)
		for i in n:
			var land := to + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
			land.y = main.ground_y(land.x, land.z)
			var r := _rocket_node()
			r.position = from
			r.visible = false
			projectiles.append({"node": r, "from": from + Vector3(randf_range(-0.4, 0.4), randf_range(0, 0.4), 0), "to": land,
				"t": -i * 0.18, "dur": from.distance_to(land) / 30.0, "arc": from.distance_to(land) * 0.25,
				"target": null, "dmg": dmg, "attacker": attacker, "boom": 0.7, "kind": "rocket", "wob": randf() * TAU,
				"splash": splash, "team": team})


## شعاع مستقيم متوهج (ليزر)
func _beam(from: Vector3, to: Vector3, c: Color, width: float, life: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _tracer_mesh
	mi.material_override = Models.mat(c, 1.0, 0.0, 8.0, true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.position = (from + to) * 0.5
	if absf((to - from).normalized().y) < 0.98:
		mi.look_at_from_position(mi.position, to, Vector3.UP)
	mi.scale = Vector3(width / 0.05, width / 0.05, from.distance_to(to))
	temps.append([mi, life, "plain", life])


## صاعقة كهربائية متعرجة
func _lightning(from: Vector3, to: Vector3) -> void:
	var n := 6
	var prev := from
	for i in range(1, n + 1):
		var k := float(i) / n
		var p := from.lerp(to, k)
		if i < n:
			p += Vector3(randf_range(-0.5, 0.5), randf_range(-0.4, 0.4), randf_range(-0.5, 0.5))
		_beam(prev, p, Color(0.65, 0.8, 1.0), 0.07, 0.09)
		prev = p


## علاج (صليب أخضر) أو إصلاح (شرر وأدوات)
## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func heal_fx(p: Vector3, infantry: bool) -> void:
	_fw("heal_fx", [p, infantry])
	_fxd += 1
	_heal_fx_impl(p, infantry)
	_fxd -= 1


func _heal_fx_impl(p: Vector3, infantry: bool) -> void:
	if infantry:
		_billboard(p, 0.8, 0.5, Color(0.4, 1.0, 0.5))
	else:
		_ps(p, _spark_mat, _spark_grad, 4, 0.4, Vector2(1.5, 3.0), Vector2(0.06, 0.12), Vector3(0, -6.0, 0), 60.0)


func zap_spark(p: Vector3) -> void:
	_ps(p, _spark_mat, _spark_grad, 4, 0.3, Vector2(2.0, 5.0), Vector2(0.06, 0.12), Vector3(0, -6.0, 0), 90.0)
	_billboard(p, 0.8, 0.06, Color(0.6, 0.8, 1.0))


func _tracer(from: Vector3, to: Vector3, c: Color) -> void:
	if _tracer_mm:
		if _tracers.size() < POOL_MAX:
			var len := minf(from.distance_to(to), 4.0)
			var mid := (from + to) * 0.5
			var xf := Transform3D(Basis(), mid)
			if absf((to - from).normalized().y) < 0.98 and from.distance_to(to) > 0.01:
				xf = xf.looking_at(to, Vector3.UP)
			xf.basis = xf.basis.scaled(Vector3(1, 1, len))
			_tracers.append([xf, 0.05, Color(c.r, c.g, c.b, 1.0) * 0.4])
		return
	var mi := MeshInstance3D.new()
	mi.mesh = _tracer_mesh
	mi.material_override = Models.mat(c, 1.0, 0.0, 5.0, true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var len := from.distance_to(to)
	mi.position = (from + to) * 0.5
	if absf((to - from).normalized().y) < 0.98:
		mi.look_at_from_position(mi.position, to, Vector3.UP)
	mi.scale = Vector3(1, 1, minf(len, 4.0))
	temps.append([mi, 0.05, "plain", 0.05])


## وميض فوهة المدفع: نجمة ضوء، كرة لهب صغيرة، دخان وغبار من الأرض
func _muzzle_blast(p: Vector3, dir: Vector3, size: float) -> void:
	_billboard(p + dir * 0.4, 2.2 * size, 0.07, Color(1.0, 0.82, 0.5))
	_ps(p + dir * 0.5, _fire_mat, _fire_grad, 6, 0.25, Vector2(3.0, 7.0), Vector2(0.4, 0.8) * size, Vector3.ZERO, 18.0, dir)
	_ps(p + dir * 0.8, _smoke_mat, _smoke_grad, 7, 1.8, Vector2(1.0, 3.0), Vector2(0.9, 1.6) * size, Vector3(0, 0.5, 0), 35.0, dir)
	var g: float = main.ground_y(p.x, p.z)
	_ps(Vector3(p.x, g + 0.3, p.z) + dir * 1.5, _dust_mat, _dust_grad, 8, 1.6, Vector2(2.0, 4.0), Vector2(1.0, 2.0) * size,
		Vector3(0, 0.2, 0), 80.0, Vector3(dir.x, 0.15, dir.z).normalized())
	_light(p + dir * 0.5, 2.5 * size, 7.0, 0.08)


## أثر الإصابة: شرر على المعدن والمباني، غبار على المشاة والأرض
func _impact(p: Vector3, target, size: float) -> void:
	var metal := false
	if Entity.valid(target):
		metal = target.is_building() or target.is_vehicle
	if metal:
		if randf() < 0.3:
			sfx.play("ricochet", p, -6.0)
		_ps(p, _spark_mat, _spark_grad, 5, 0.35, Vector2(3.0, 7.0), Vector2(0.08, 0.16) * (1.0 + size), Vector3(0, -9.0, 0), 70.0)
	else:
		_ps(Vector3(p.x, main.ground_y(p.x, p.z) + 0.2, p.z), _dust_mat, _dust_grad, 3, 0.8, Vector2(0.5, 1.5), Vector2(0.4, 0.7), Vector3(0, 0.4, 0), 40.0)


func _rocket_node() -> Node3D:
	var r := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = Models.cyl_mesh(0.07, 0.07, 0.7, 8)
	body.material_override = Models.mat(Color(0.35, 0.36, 0.3), 0.6, 0.3)
	body.rotation.x = PI / 2
	r.add_child(body)
	var nose := MeshInstance3D.new()
	nose.mesh = Models.cyl_mesh(0.0, 0.07, 0.18, 8)
	nose.material_override = Models.mat(Color(0.2, 0.2, 0.18), 0.6, 0.3)
	nose.rotation.x = PI / 2
	nose.position.z = 0.44
	r.add_child(nose)
	var flame := MeshInstance3D.new()
	flame.mesh = _quad
	var fm := _flash_mat.duplicate() as StandardMaterial3D
	fm.vertex_color_use_as_albedo = false
	fm.albedo_color = Color(1.0, 0.7, 0.3)
	flame.material_override = fm
	flame.position.z = -0.45
	flame.scale = Vector3.ONE * 0.7
	r.add_child(flame)
	var trail := CPUParticles3D.new()
	trail.mesh = _quad
	trail.material_override = _smoke_mat
	trail.amount = 70
	trail.lifetime = 2.2
	trail.local_coords = false
	trail.direction = Vector3(0, 0, -1)
	trail.spread = 12.0
	trail.initial_velocity_min = 0.3
	trail.initial_velocity_max = 0.8
	trail.gravity = Vector3(0.3, 0.4, 0)
	trail.damping_min = 1.0
	trail.damping_max = 2.0
	trail.scale_amount_min = 0.35
	trail.scale_amount_max = 0.6
	trail.scale_amount_curve = _grow
	trail.color_ramp = _trail_grad
	trail.angle_max = 360.0
	trail.position.z = -0.5
	_fbize(trail)
	r.add_child(trail)
	add_child(r)
	return r


# ------------------------------------------------------------------ الانفجارات

## انفجار بطبقات. size: 0.2 قذيفة، 1 مركبة/قنبلة، 2.5+ مبنى/صاروخ
## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func explosion(p: Vector3, size: float, ground := true) -> void:
	_fw("explosion", [p, size, ground])
	_fxd += 1
	_explosion_impl(p, size, ground)
	_fxd -= 1


func _explosion_impl(p: Vector3, size: float, ground := true) -> void:
	var gy: float = main.ground_y(p.x, p.z)
	var on_ground := ground and p.y - gy < 3.0
	# وميض أبيض قصير وضوء قوي يضيء ما حوله
	_billboard(p + Vector3(0, 0.5, 0), 3.0 + size * 5.0, 0.07 + size * 0.04, Color(1.0, 0.9, 0.7))
	_light(p + Vector3(0, 1.0 + size, 0), 4.0 + size * 5.0, 7.0 + size * 9.0, 0.2 + size * 0.15)
	# كرة النار: إطارات مرسومة حجمياً تتمدد ثم تبرد وتتحول إلى دخان أسود
	_ps(p + Vector3(0, 0.3 * size, 0), _fb_explo_mat, null, clampi(int(2 + 3.5 * size), 2, 14), 0.8 + 0.45 * size,
		Vector2(0.4, 1.8) * (0.5 + 0.6 * size), Vector2(1.1, 1.7) * (0.55 + 0.85 * size), Vector3(0, 1.5, 0), 75.0)
	if size >= 1.0:
		# كرات نار صغيرة تُقذف للخارج
		_ps(p + Vector3(0, 0.5, 0), _fb_explo_mat, null, int(3 + 2 * size), 0.7, Vector2(5.0, 9.0) * (0.6 + 0.2 * size),
			Vector2(0.5, 0.8) * (0.6 + 0.3 * size), Vector3(0, -5.0, 0), 60.0)
	# شرر متطاير على شكل خطوط مضيئة
	var sp := _ps(p, _streak_mat, _spark_grad, int(8 + 18 * size), 0.75, Vector2(7.0, 16.0) * (0.6 + size * 0.35),
		Vector2(0.6, 1.1), Vector3(0, -9.8, 0), 70.0, Vector3.UP, _streak_mesh)
	sp.particle_flag_align_y = true
	# دخان أسود كثيف يرتفع ببطء ويبقى
	if size >= 0.3:
		_ps(p + Vector3(0, 0.8, 0), _smoke_mat, _black_smoke_grad, int(3 + 5 * size), 4.0 + 2.5 * size,
			Vector2(0.6, 2.0) * (0.5 + size * 0.5), Vector2(1.3, 2.0) * (0.5 + size * 0.8), Vector3(0.5, 1.2, 0), 35.0)
	if on_ground:
		var g := Vector3(p.x, gy + 0.2, p.z)
		# حلقة غبار تندفع على الأرض
		var dr := _ps(g, _dust_mat, _dust_grad, int(5 + 9 * size), 1.6 + 0.9 * size, Vector2(3.0, 7.0) * (0.5 + size * 0.5),
			Vector2(0.9, 1.5) * (0.5 + size * 0.6), Vector3(0, 0.4, 0), 180.0, Vector3(1, 0, 0))
		dr.flatness = 1.0
		_ps(g, _dirt_mat, null, int(4 + 10 * size), 1.4, Vector2(5.0, 11.0) * (0.6 + size * 0.3),
			Vector2(0.4, 1.0), Vector3(0, -9.8, 0), 40.0, Vector3.UP, _debris_mesh)
		if size >= 0.2:
			scorch(p, 0.8 + size * 2.2)
		if size >= 0.8:
			_shockwave(p, 5.0 + size * 5.0, 0.5 + size * 0.1)
	if size >= 0.8:
		# شظايا معدنية سوداء
		_ps(p + Vector3(0, 0.5, 0), _debris_mat, null, int(6 + 8 * size), 2.0, Vector2(6.0, 13.0),
			Vector2(0.6, 1.4), Vector3(0, -9.8, 0), 55.0, Vector3.UP, _debris_mesh)
		if main.input_ctrl:
			main.input_ctrl.shake(minf(0.2 * size, 1.2), p)
	if size >= 3.0:
		sfx.play("explosion_huge", p, 8.0)
	elif size >= 0.75:
		sfx.play("explosion", p, 2.0 + size)
	elif size >= 0.18:
		sfx.play("explosion_small", p, -3.0)


var _track_tex: Texture2D
var tracks: Array = []


func _make_track_tex() -> Texture2D:
	var img := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			# خطوط عرضية متكررة مثل أسنان الجنزير
			var band := 1.0 if (y % 6) < 3 else 0.55
			var edge := 1.0 - absf(x - 15.5) / 16.0
			img.set_pixel(x, y, Color(0.12, 0.1, 0.08, 0.38 * band * smoothstep(0.0, 0.25, edge)))
	return ImageTexture.create_from_image(img)


func track_mark(p: Vector3, heading: float, half_w: float, tracked: bool) -> void:
	if _track_tex == null:
		_track_tex = _make_track_tex()
	for side in [-1.0, 1.0]:
		var d := Decal.new()
		d.texture_albedo = _track_tex
		d.size = Vector3(0.45 if tracked else 0.28, 2.0, 1.7)
		var off: Vector3 = Vector3(cos(heading), 0, -sin(heading)) * side * half_w * 0.62
		d.position = Vector3(p.x + off.x, main.ground_y(p.x + off.x, p.z + off.z), p.z + off.z)
		d.rotation.y = heading
		d.cull_mask = 2
		d.modulate = Color(1, 1, 1, 1.0 if tracked else 0.6)
		add_child(d)
		tracks.append([d, 14.0])
	while tracks.size() > 160:
		(tracks.pop_front()[0] as Node).queue_free()


func _fade_tracks(delta: float) -> void:
	for i in range(tracks.size() - 1, -1, -1):
		var t: Array = tracks[i]
		t[1] -= delta
		var d: Decal = t[0]
		if t[1] <= 0.0:
			d.queue_free()
			tracks.remove_at(i)
		elif t[1] < 4.0:
			d.modulate.a = minf(d.modulate.a, t[1] / 4.0)


var _scorch_mat: StandardMaterial3D


## أثر احتراق وحفرة سوداء على الأرض: شبكة صغيرة تتبع ارتفاع الأرض (تعمل على كل أنواع العرض، بعكس Decal)
func scorch(p: Vector3, size: float) -> void:
	if _scorch_mat == null:
		_scorch_mat = StandardMaterial3D.new()
		_scorch_mat.albedo_texture = _scorch_tex
		_scorch_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_scorch_mat.roughness = 1.0
		_scorch_mat.render_priority = -1
		_scorch_mat.no_depth_test = false
	var r := size
	var n := 7
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rot := randf() * TAU
	for j in n:
		for i in n:
			var lx := (i / float(n - 1) * 2.0 - 1.0) * r
			var lz := (j / float(n - 1) * 2.0 - 1.0) * r
			var wx := p.x + lx * cos(rot) - lz * sin(rot)
			var wz := p.z + lx * sin(rot) + lz * cos(rot)
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(i / float(n - 1), j / float(n - 1)))
			st.add_vertex(Vector3(wx, main.ground_y(wx, wz) + 0.07, wz))
	for j in n - 1:
		for i in n - 1:
			var k := j * n + i
			for q in [k, k + 1, k + n, k + 1, k + n + 1, k + n]:
				st.add_index(q)
	var d := MeshInstance3D.new()
	d.mesh = st.commit()
	d.material_override = _scorch_mat
	d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(d)
	decals.append(d)
	if decals.size() > 50:
		(decals.pop_front() as Node).queue_free()


func make_dust() -> CPUParticles3D:
	var c := CPUParticles3D.new()
	c.mesh = _quad
	c.material_override = _dust_mat
	c.amount = 12
	c.lifetime = 1.6
	c.local_coords = false
	c.emitting = false
	c.direction = Vector3(0, 1, 0)
	c.spread = 50.0
	c.initial_velocity_min = 0.3
	c.initial_velocity_max = 1.0
	c.gravity = Vector3(0, 0.3, 0)
	c.scale_amount_min = 1.0
	c.scale_amount_max = 2.0
	c.scale_amount_curve = _grow
	c.color_ramp = _dust_grad
	c.angle_max = 360.0
	c.position = Vector3(0, 0.3, -1.4)
	_fbize(c)
	return c


## بخار أبيض خفيف يتصاعد من مداخن محطات الطاقة والمفاعلات
func make_steam(size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = _quad
	p.material_override = _smoke_mat
	p.color_ramp = _grad([[0.0, Color(0.95, 0.95, 0.95, 0.0)], [0.15, Color(0.92, 0.92, 0.9, 0.42)],
		[1.0, Color(0.85, 0.85, 0.85, 0.0)]])
	p.amount = 8
	p.lifetime = 4.5
	p.direction = Vector3(0.1, 1, 0)
	p.spread = 10.0
	p.initial_velocity_min = 1.0 * size
	p.initial_velocity_max = 1.8 * size
	p.gravity = Vector3(0.5, 0.25, 0)
	p.scale_amount_min = 1.0 * size
	p.scale_amount_max = 1.7 * size
	p.angle_max = 360.0
	p.local_coords = false
	_fbize(p)
	return p


## نار ودخان دائمان (مبنى متضرر، حطام)
## عمود دخان أسود يتصاعد من مبنى متضرر
func make_smoke_column(size: float) -> Node3D:
	var p := CPUParticles3D.new()
	p.mesh = _quad
	p.material_override = _smoke_mat
	p.color_ramp = _black_smoke_grad
	p.amount = 18
	p.lifetime = 6.0
	p.direction = Vector3(0.15, 1, 0)
	p.spread = 12.0
	p.initial_velocity_min = 1.5 * size
	p.initial_velocity_max = 2.5 * size
	p.gravity = Vector3(0.4, 0.3, 0)
	p.scale_amount_min = 1.5 * size
	p.scale_amount_max = 2.6 * size
	p.scale_amount_curve = _grow
	p.angle_max = 360.0
	_fbize(p)
	return p


## أثر حريق على سطح المبنى (يُسقط على المبنى نفسه)
func roof_scorch(sz: Vector2) -> Decal:
	var d := Decal.new()
	d.texture_albedo = _scorch_tex
	d.size = Vector3(sz.x, 6.0, sz.y)
	d.cull_mask = 1
	d.rotation.y = randf() * TAU
	d.modulate = Color(1, 1, 1, 0.85)
	return d


func make_fire(size: float) -> Node3D:
	var n := Node3D.new()
	for spec: Array in [[_fire_mat, _fire_grad, 16, 0.9, Vector2(1.0, 2.5), Vector2(0.7, 1.4) * size, Vector3(0, 1.5, 0)],
			[_smoke_mat, _black_smoke_grad, 18, 4.0, Vector2(1.5, 2.8), Vector2(1.6, 3.0) * size, Vector3(0.6, 0.8, 0)]]:
		var c := CPUParticles3D.new()
		c.mesh = _quad
		c.material_override = spec[0]
		c.color_ramp = spec[1]
		c.amount = spec[2]
		c.lifetime = spec[3]
		c.local_coords = false
		c.direction = Vector3.UP
		c.spread = 14.0
		c.initial_velocity_min = (spec[4] as Vector2).x
		c.initial_velocity_max = (spec[4] as Vector2).y
		c.scale_amount_min = (spec[5] as Vector2).x
		c.scale_amount_max = (spec[5] as Vector2).y
		c.scale_amount_curve = _grow
		c.gravity = spec[6]
		c.angle_max = 360.0
		c.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		c.emission_sphere_radius = 0.6 * size
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(c)
	return n


# ------------------------------------------------------------------ الحطام

## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func wreck(u: Unit) -> void:
	_fw("wreck", [u])
	_fxd += 1
	_wreck_impl(u)
	_fxd -= 1


func _wreck_impl(u: Unit) -> void:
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
		explosion(w.position + Vector3(0, 0.5, 0), 1.2)
	# برج الدبابة يُقذف في الهواء
	if u.turret and u.kind in ["tank", "heavy_tank", "old_tank", "flak_tank", "mountain_tank"]:
		var tur_path := u.body.get_path_to(u.turret)
		var copy: Node3D = m.get_node_or_null(tur_path)
		if copy:
			var gt := copy.global_transform
			copy.get_parent().remove_child(copy)
			add_child(copy)
			copy.global_transform = gt
			tosses.append({"node": copy, "vel": Vector3(randf_range(-3, 3), randf_range(9, 13), randf_range(-3, 3)),
				"spin": Vector3(randf_range(-6, 6), randf_range(-4, 4), randf_range(-6, 6))})
			temps.append([copy, 24.0, "sink", 24.0])
			var tf := make_fire(0.5)
			copy.add_child(tf)
	var f := make_fire(0.9)
	f.position.y = 1.0
	w.add_child(f)
	temps.append([w, 24.0, "sink", 24.0])
	temps.append([f, 10.0, "plain", 10.0])


## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func corpse(u: Unit) -> void:
	_fw("corpse", [u])
	_fxd += 1
	_corpse_impl(u)
	_fxd -= 1


func _corpse_impl(u: Unit) -> void:
	var w := Node3D.new()
	add_child(w)
	w.global_transform = u.body.global_transform
	var m: Node3D = u.body.duplicate()
	m.transform = Transform3D.IDENTITY
	w.add_child(m)
	# الجندي يسقط بحركة واقعية (للأمام أو للخلف) ويسقط سلاحه أرضاً
	var ap := ModelLib.find_anim(m) as AnimationPlayer
	if ap and ap.has_animation("rig/die_b"):
		ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
		ap.speed_scale = randf_range(0.95, 1.15)
		ap.play("rig/die_f" if randf() < 0.45 else "rig/die_b", 0.1)
		var wpn := m.find_child("Weapon", true, false) as Node3D
		if wpn:
			var lay := wpn.position
			lay.y = 0.08
			lay += Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))
			var tw := create_tween()
			tw.tween_property(wpn, "position", lay, 0.5).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(wpn, "rotation", Vector3(0, randf() * TAU, PI / 2), 0.5)
		temps.append([w, 9.0, "sink", 9.0])
		return
	temps.append([w, 7.0, "fall", 7.0])


## انهيار مبنى: سلسلة انفجارات، عمود دخان، أنقاض متفحمة مشتعلة
## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func building_destroyed(b: Building) -> void:
	_fw("building_destroyed", [b])
	_fxd += 1
	_building_destroyed_impl(b)
	_fxd -= 1


func _building_destroyed_impl(b: Building) -> void:
	var p := b.position
	sfx.play("collapse", p, 6.0)
	var half := Vector2(b.size) * Data.CELL * 0.4
	explosion(p + Vector3(0, 1.5, 0), 2.2)
	for i in 5:
		var off := Vector3(randf_range(-half.x, half.x), randf_range(0.5, 2.5), randf_range(-half.y, half.y))
		movers.append({"node": null, "t": -0.25 - i * 0.3, "dur": 0.0, "kind": "boom", "pos": p + off,
			"size": randf_range(0.9, 1.4)})
	var rubble := Node3D.new()
	add_child(rubble)
	rubble.global_transform = b.global_transform
	var m: Node3D = (b.model.root as Node3D).duplicate()
	rubble.add_child(m)
	# انهيار تدريجي: المبنى يهبط ويتحطم وسط سحابة غبار، ثم يبقى ركاماً متفحماً
	var tw := create_tween()
	tw.tween_interval(0.35)
	tw.tween_property(m, "scale", Vector3(1.04, 0.32, 1.04), 1.6).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_property(m, "rotation", Vector3(randf_range(-0.08, 0.08), 0, randf_range(-0.08, 0.08)), 1.6)
	tw.tween_callback(Models.char_model.bind(m))
	_ps(Vector3(p.x, main.ground_y(p.x, p.z) + 0.5, p.z), _dust_mat, _dust_grad, 30, 4.5, Vector2(3.0, 8.0),
		Vector2(3.0, 6.0) * maxf(half.x, half.y) * 0.35, Vector3(0, 0.25, 0), 88.0)
	var fire := make_fire(1.4)
	fire.position.y = 1.2
	rubble.add_child(fire)
	temps.append([rubble, 40.0, "sink", 40.0])
	temps.append([fire, 25.0, "plain", 25.0])


func marker(p: Vector3, c: Color) -> void:
	var r := Models.ring(1.2)
	(r.material_override as ShaderMaterial).set_shader_parameter("col", c)
	r.position = Vector3(p.x, main.ground_y(p.x, p.z) + 0.15, p.z)
	add_child(r)
	temps.append([r, 0.45, "shrink", 0.45])


# ------------------------------------------------------------------ قدرات القائد

# ------------------------------------------------------------------ الأسلحة الاستراتيجية (واحد لكل جيش)

## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func superweapon(id: String, team: int, from: Vector3, target: Vector3) -> void:
	_fw("superweapon", [id, {"team": team}, from, target])
	_fxd += 1
	_superweapon_impl(id, team, from, target)
	_fxd -= 1


func _superweapon_impl(id: String, team: int, from: Vector3, target: Vector3) -> void:
	match id:
		"nuke":
			strategic_missile(team, from, target)
			sfx.play("missile_launch", from, 10.0)
		"scud":
			sfx.play("missile_launch", from, 10.0)
			for i in 9:
				var off := Vector3(randf_range(-14, 14), 0, randf_range(-14, 14))
				var to := target + off
				to.y = main.ground_y(to.x, to.z)
				var m := _scud_node(team)
				m.position = from
				m.visible = false
				add_child(m)
				movers.append({"node": m, "from": from + Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5)), "to": to,
					"t": -i * 0.35, "dur": 5.0 + randf() * 0.8, "kind": "missile", "team": team, "arc": 45.0, "small": true})
		"bomber":
			airstrike(team, target, 14, 650.0, 6.5, 2.6)
		"barrage":
			sfx.play("whistle", target + Vector3(0, 10, 0), 8.0)
			for i in 40:
				var p := target + Vector3(randf_range(-18, 18), 0, randf_range(-18, 18))
				p.y = main.ground_y(p.x, p.z)
				var mi := MeshInstance3D.new()
				mi.mesh = _tracer_mesh
				mi.material_override = Models.mat(Color(1.0, 0.7, 0.3), 1.0, 0.0, 6.0, true)
				mi.scale = Vector3(3, 3, 3)
				mi.visible = false
				add_child(mi)
				movers.append({"node": mi, "from": p + Vector3(-10, 70, -10), "to": p, "t": -i * 0.2 - 1.5, "dur": 1.1,
					"kind": "shell", "team": team, "dmg": 320.0, "radius": 5.0})
		"beam":
			var dir := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
			var beam := _beam_node()
			add_child(beam)
			_light(target + Vector3(0, 6, 0), 10.0, 40.0, 0.5, Color(0.6, 0.8, 1.0))
			sfx.play("laser", target, 12.0, 0.5)
			zones.append({"kind": "beam", "team": team, "t": 0.0, "dur": 5.0, "from": target - dir * 11.0,
				"to": target + dir * 11.0, "node": beam, "tick": 0.0})
		"storm":
			emp(target)
			for u in main.units:
				if u.alive and u.is_vehicle and main.hostile(u.team, team) and u.position.distance_to(target) < 18.0:
					u.stun(12.0)
			zones.append({"kind": "storm", "team": team, "t": 0.0, "dur": 7.0, "pos": target, "tick": 0.0})


func _scud_node(team: int) -> Node3D:
	var m := Node3D.new()
	var body := Models.missile_model(Data.TEAM_COLORS[team])
	body.rotation.x = PI / 2
	body.scale = Vector3.ONE * 0.45
	body.position.z = -1.6
	m.add_child(body)
	var trail := CPUParticles3D.new()
	trail.mesh = _quad
	trail.material_override = _smoke_mat
	trail.color_ramp = _trail_grad
	trail.amount = 120
	trail.lifetime = 3.0
	trail.local_coords = false
	trail.direction = Vector3(0, 0, -1)
	trail.spread = 8.0
	trail.initial_velocity_min = 0.5
	trail.initial_velocity_max = 1.5
	trail.scale_amount_min = 1.0
	trail.scale_amount_max = 2.0
	trail.scale_amount_curve = _grow
	trail.position = Vector3(0, 0, -1.8)
	_fbize(trail)
	m.add_child(trail)
	return m


func _beam_node() -> Node3D:
	var n := Node3D.new()
	var core := MeshInstance3D.new()
	core.mesh = Models.cyl_mesh(0.8, 0.8, 80.0, 12)
	core.material_override = Models.mat(Color(0.75, 0.9, 1.0), 1.0, 0.0, 10.0, true)
	core.position.y = 40.0
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(core)
	var glow := MeshInstance3D.new()
	glow.mesh = Models.cyl_mesh(2.2, 2.2, 80.0, 12)
	var gm := Models.mat(Color(0.4, 0.65, 1.0, 0.35), 1.0, 0.0, 4.0, true)
	glow.material_override = gm
	glow.position.y = 40.0
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(glow)
	var l := OmniLight3D.new()
	l.light_color = Color(0.6, 0.8, 1.0)
	l.light_energy = 8.0
	l.omni_range = 20.0
	l.position.y = 2.0
	n.add_child(l)
	return n


func _process_zones(delta: float) -> void:
	for i in range(zones.size() - 1, -1, -1):
		var z: Dictionary = zones[i]
		z.t += delta
		z.tick -= delta
		var done: bool = z.t >= z.dur
		match z.kind:
			"beam":
				var k := clampf(z.t / z.dur, 0.0, 1.0)
				var p: Vector3 = (z.from as Vector3).lerp(z.to, k)
				p.y = main.ground_y(p.x, p.z)
				(z.node as Node3D).position = p
				if z.tick <= 0.0:
					z.tick = 0.15
					main.area_damage(p, 5.0, 220.0, z.team)
					explosion(p + Vector3(randf_range(-1, 1), 0.3, randf_range(-1, 1)), 0.9)
					scorch(p, 1.4)
				if done:
					(z.node as Node3D).queue_free()
			"storm":
				if z.tick <= 0.0:
					z.tick = 0.22
					var q: Vector3 = (z.pos as Vector3) + Vector3(randf_range(-16, 16), 0, randf_range(-16, 16))
					q.y = main.ground_y(q.x, q.z)
					_lightning(q + Vector3(randf_range(-4, 4), 34, randf_range(-4, 4)), q)
					_lightning(q + Vector3(randf_range(-4, 4), 34, randf_range(-4, 4)), q)
					_billboard(q + Vector3(0, 1, 0), 4.0, 0.15, Color(0.7, 0.85, 1.0))
					_light(q + Vector3(0, 3, 0), 6.0, 18.0, 0.2, Color(0.6, 0.75, 1.0))
					explosion(q, 0.7)
					sfx.play("zap", q, 8.0, 0.7)
					main.area_damage(q, 5.0, 260.0, z.team)
			"radiation":
				if z.tick <= 0.0:
					z.tick = 1.0
					main.area_damage(z.pos, z.r, z.dps, z.team)
					_ps((z.pos as Vector3) + Vector3(randf_range(-6, 6), 0.5, randf_range(-6, 6)), _dust_mat, _rad_grad, 4, 3.0,
						Vector2(0.2, 0.6), Vector2(3.0, 5.0), Vector3(0, 0.3, 0), 90.0)
		if done:
			zones.remove_at(i)


## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func airstrike(team: int, target: Vector3, bombs := 6, dmg := 230.0, radius := 5.0, scale := 1.0) -> void:
	_fw("airstrike", [{"team": team}, target, bombs, dmg, radius, scale])
	_fxd += 1
	_airstrike_impl(team, target, bombs, dmg, radius, scale)
	_fxd -= 1


func _airstrike_impl(team: int, target: Vector3, bombs := 6, dmg := 230.0, radius := 5.0, scale := 1.0) -> void:
	var dir := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
	var from := target - dir * 140.0 + Vector3(0, 28, 0)
	var to := target + dir * 140.0 + Vector3(0, 28, 0)
	var jet := Models.jet_model(Data.TEAM_COLORS[team])
	jet.scale = Vector3.ONE * scale
	var flame := MeshInstance3D.new()
	flame.mesh = _quad
	var fm := _flash_mat.duplicate() as StandardMaterial3D
	fm.vertex_color_use_as_albedo = false
	fm.albedo_color = Color(1.0, 0.6, 0.25)
	flame.material_override = fm
	flame.position = Vector3(0, 0, -3.8)
	flame.scale = Vector3.ONE * 1.6
	jet.add_child(flame)
	add_child(jet)
	movers.append({"node": jet, "from": from, "to": to, "t": 0.0, "dur": 4.5, "kind": "jet",
		"team": team, "target": target, "dir": dir, "dropped": false, "heard": false,
		"bombs": bombs, "dmg": dmg, "radius": radius, "big": scale})


## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func artillery(team: int, target: Vector3) -> void:
	_fw("artillery", [{"team": team}, target])
	_fxd += 1
	_artillery_impl(team, target)
	_fxd -= 1


func _artillery_impl(team: int, target: Vector3) -> void:
	sfx.play("whistle", target + Vector3(0, 10, 0), 6.0)
	for i in 10:
		var off := Vector3(randf_range(-8, 8), 0, randf_range(-8, 8))
		var p := target + off
		p.y = main.ground_y(p.x, p.z)
		var mi := MeshInstance3D.new()
		mi.mesh = _tracer_mesh
		mi.material_override = Models.mat(Color(1.0, 0.7, 0.3), 1.0, 0.0, 6.0, true)
		mi.scale = Vector3(3, 3, 3)
		mi.visible = false
		add_child(mi)
		movers.append({"node": mi, "from": p + Vector3(-10, 70, -10), "to": p, "t": -i * 0.35 - 0.8, "dur": 1.1,
			"kind": "shell", "team": team, "dmg": 150.0, "radius": 4.5})


## قصف سجادي: خط طويل من القذائف الثقيلة
## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func carpet(team: int, target: Vector3) -> void:
	_fw("carpet", [{"team": team}, target])
	_fxd += 1
	_carpet_impl(team, target)
	_fxd -= 1


func _carpet_impl(team: int, target: Vector3) -> void:
	var dir := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
	for i in 18:
		var p := target + dir * (-18.0 + i * 2.1) + Vector3(randf_range(-2, 2), 0, randf_range(-2, 2))
		p.y = main.ground_y(p.x, p.z)
		var mi := MeshInstance3D.new()
		mi.mesh = _tracer_mesh
		mi.material_override = Models.mat(Color(1.0, 0.7, 0.3), 1.0, 0.0, 6.0, true)
		mi.scale = Vector3(3, 3, 3)
		mi.visible = false
		add_child(mi)
		movers.append({"node": mi, "from": p + Vector3(-12, 75, -12), "to": p, "t": -i * 0.16 - 0.8, "dur": 1.1,
			"kind": "shell", "team": team, "dmg": 170.0, "radius": 4.5})


## نبضة كهرومغناطيسية: موجة زرقاء تشلّ مركبات العدو
## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func emp(p: Vector3) -> void:
	_fw("emp", [p])
	_fxd += 1
	_emp_impl(p)
	_fxd -= 1


func _emp_impl(p: Vector3) -> void:
	p.y = main.ground_y(p.x, p.z)
	_shockwave(p, 14.0, 0.9)
	_billboard(p + Vector3(0, 3, 0), 12.0, 0.35, Color(0.5, 0.75, 1.0))
	_light(p + Vector3(0, 4, 0), 6.0, 30.0, 0.6, Color(0.5, 0.7, 1.0))
	for i in 10:
		var q := p + Vector3(randf_range(-10, 10), randf_range(0.5, 3.0), randf_range(-10, 10))
		_lightning(q, q + Vector3(randf_range(-3, 3), randf_range(-1, 2), randf_range(-3, 3)))
	sfx.play("zap", p, 10.0, 0.6)
	sfx.play("explosion_small", p, 4.0, 0.7)


## إنزال مظلي: طائرة نقل تعبر وتُسقط جنوداً بالمظلات
## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func paradrop(team: int, target: Vector3, kinds: Array) -> void:
	_fw("paradrop", [{"team": team}, target, kinds])
	_fxd += 1
	_paradrop_impl(team, target, kinds)
	_fxd -= 1


func _paradrop_impl(team: int, target: Vector3, kinds: Array) -> void:
	var dir := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
	var from := target - dir * 140.0 + Vector3(0, 32, 0)
	var to := target + dir * 140.0 + Vector3(0, 32, 0)
	var plane := Models.jet_model(Data.TEAM_COLORS[team])
	plane.scale = Vector3.ONE * 1.6
	add_child(plane)
	movers.append({"node": plane, "from": from, "to": to, "t": 0.0, "dur": 6.0, "kind": "transport",
		"team": team, "target": target, "dir": dir, "dropped": false, "heard": false, "kinds": kinds})


func _chute_node(team: int) -> Node3D:
	var n := Node3D.new()
	var canopy := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.3
	sm.height = 1.3
	sm.is_hemisphere = true
	canopy.mesh = sm
	canopy.material_override = Models.mat(Color(0.75, 0.72, 0.6).lerp(Data.TEAM_COLORS[team], 0.35), 0.9)
	canopy.position.y = 2.6
	n.add_child(canopy)
	var man := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.25
	cm.height = 1.6
	man.mesh = cm
	man.material_override = Models.mat(Color(0.3, 0.32, 0.25), 0.9)
	man.position.y = 0.8
	n.add_child(man)
	return n


## كمين: مقاتلون يخرجون من الغبار عند الهدف
## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func ambush_dust(p: Vector3) -> void:
	_fw("ambush_dust", [p])
	_fxd += 1
	_ambush_dust_impl(p)
	_fxd -= 1


func _ambush_dust_impl(p: Vector3) -> void:
	_ps(Vector3(p.x, main.ground_y(p.x, p.z) + 0.3, p.z), _dust_mat, _dust_grad, 24, 2.5, Vector2(2.0, 5.0),
		Vector2(2.0, 3.5), Vector3(0, 0.2, 0), 88.0)


## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func strategic_missile(team: int, from: Vector3, target: Vector3) -> void:
	_fw("strategic_missile", [{"team": team}, from, target])
	_fxd += 1
	_strategic_missile_impl(team, from, target)
	_fxd -= 1


func _strategic_missile_impl(team: int, from: Vector3, target: Vector3) -> void:
	var m := Node3D.new()
	var body := Models.missile_model(Data.TEAM_COLORS[team])
	body.rotation.x = PI / 2
	body.position.z = -3.6
	m.add_child(body)
	var trail := CPUParticles3D.new()
	trail.mesh = _quad
	trail.material_override = _smoke_mat
	trail.color_ramp = _trail_grad
	trail.amount = 90
	trail.lifetime = 4.0
	trail.local_coords = false
	trail.direction = Vector3(0, 0, -1)
	trail.spread = 10.0
	trail.initial_velocity_min = 1.0
	trail.initial_velocity_max = 2.0
	trail.scale_amount_min = 2.0
	trail.scale_amount_max = 3.5
	trail.scale_amount_curve = _grow
	trail.angle_max = 360.0
	trail.position = Vector3(0, 0, -3.8)
	trail.amount = 220
	trail.lifetime = 6.0
	_fbize(trail)
	m.add_child(trail)
	var ml := OmniLight3D.new()
	ml.light_color = Color(1.0, 0.65, 0.3)
	ml.light_energy = 5.0
	ml.omni_range = 16.0
	ml.position = Vector3(0, 0, -4.5)
	m.add_child(ml)
	var flame := MeshInstance3D.new()
	flame.mesh = _quad
	var fm := _flash_mat.duplicate() as StandardMaterial3D
	fm.vertex_color_use_as_albedo = false
	fm.albedo_color = Color(1.0, 0.7, 0.35)
	flame.material_override = fm
	flame.position = Vector3(0, 0, -4.0)
	flame.scale = Vector3.ONE * 3.0
	m.add_child(flame)
	add_child(m)
	m.position = from
	_ps(from, _smoke_mat, _smoke_grad, 30, 5.0, Vector2(3.0, 8.0), Vector2(3.0, 5.0), Vector3(0, 0.5, 0), 90.0)
	sfx.play("rocket", from, 8.0, 0.6)
	movers.append({"node": m, "from": from, "to": target, "t": 0.0, "dur": 7.0, "kind": "missile",
		"team": team, "arc": 70.0})


func _nuke(p: Vector3, team: int) -> void:
	var g: float = main.ground_y(p.x, p.z)
	p.y = g
	explosion(p + Vector3(0, 1, 0), 3.5)
	for b in 6:
		explosion(p + Vector3(randf_range(-12, 12), randf_range(0, 2), randf_range(-12, 12)), 1.4)
	if _noise_tex == null:
		_noise_tex = NoiseTexture2D.new()
		var nz := FastNoiseLite.new()
		nz.frequency = 0.02
		nz.fractal_octaves = 4
		_noise_tex.noise = nz
		_noise_tex.seamless = true
		_noise_tex.width = 128
		_noise_tex.height = 128
		_noise_tex.generate_mipmaps = true
	# كرة النار
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 32
	sm.rings = 16
	ball.mesh = sm
	var bm := ShaderMaterial.new()
	bm.shader = preload("res://shaders/nuke_ball.gdshader")
	bm.set_shader_parameter("noise_tex", _noise_tex)
	ball.material_override = bm
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball.position = p + Vector3(0, 2, 0)
	ball.scale = Vector3.ONE * 2.0
	add_child(ball)
	# قبة التكاثف (موجة الضغط)
	var dome := MeshInstance3D.new()
	dome.mesh = sm
	var dm := ShaderMaterial.new()
	dm.shader = preload("res://shaders/shock_dome.gdshader")
	dome.material_override = dm
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dome.position = p
	add_child(dome)
	# عمود الفطر: دخان مضاء بالنار يصعد من الأرض
	var stem := _ps(p + Vector3(0, 1, 0), _smoke_mat, _nuke_stem_grad, 70, 6.0, Vector2(5.0, 9.0), Vector2(3.5, 5.5),
		Vector3(0.3, 0.0, 0), 8.0, Vector3.UP, null, false)
	stem.damping_min = 0.1
	stem.damping_max = 0.3
	stem.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	stem.emission_sphere_radius = 2.5
	# قبعة الفطر: حلقة دخان تتدحرج حول كرة النار الصاعدة
	var cap := _ps(ball.position, _smoke_mat, _nuke_cap_grad, 120, 7.0, Vector2(1.0, 3.0), Vector2(5.5, 8.5),
		Vector3(0.6, 0.25, 0), 70.0, Vector3.UP, null, false)
	cap.damping_min = 0.3
	cap.damping_max = 0.8
	cap.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	cap.emission_ring_axis = Vector3.UP
	cap.emission_ring_height = 2.0
	cap.emission_ring_radius = 4.0
	cap.emission_ring_inner_radius = 2.0
	cap.emitting = false
	# موجة غبار هائلة تندفع على الأرض
	var ring := _ps(p + Vector3(0, 0.8, 0), _dust_mat, _dust_grad, 80, 4.5, Vector2(26.0, 42.0), Vector2(4.0, 6.5),
		Vector3(0, 0.6, 0), 180.0, Vector3(1, 0, 0))
	ring.flatness = 1.0
	ring.damping_min = 6.0
	ring.damping_max = 9.0
	# حرائق باقية على الأرض
	for f in 6:
		var fp := p + Vector3(randf_range(-14, 14), 0, randf_range(-14, 14))
		fp.y = main.ground_y(fp.x, fp.z)
		var fire := make_fire(randf_range(1.2, 2.2))
		fire.position = fp
		add_child(fire)
		temps.append([fire, randf_range(12.0, 20.0), "plain", 16.0])
	_shockwave(p, 48.0, 1.6)
	_light(p + Vector3(0, 12, 0), 30.0, 150.0, 3.0, Color(1.0, 0.82, 0.6))
	seqs.append({"t": 0.0, "p": p, "ball": ball, "bm": bm, "dome": dome, "dm": dm, "stem": stem, "cap": cap,
		"light": null})
	if main.input_ctrl:
		main.input_ctrl.shake(2.0, p)
	if main.hud:
		main.hud.flash_screen()
	main.area_damage(p, 20.0, 2600.0, team)
	# إشعاع يبقى بعد الانفجار ويؤذي من يدخل المنطقة
	zones.append({"kind": "radiation", "team": team, "t": 0.0, "dur": 20.0, "pos": p, "r": 13.0, "dps": 70.0, "tick": 1.0})


func _process_seqs(delta: float) -> void:
	for i in range(seqs.size() - 1, -1, -1):
		var q: Dictionary = seqs[i]
		q.t += delta
		var t: float = q.t
		var p: Vector3 = q.p
		var ball: MeshInstance3D = q.ball
		var rise := 34.0 * (1.0 - exp(-t / 4.5))
		var r := 2.0 + minf(t / 0.6, 1.0) * 9.0 + rise * 0.12
		ball.position = p + Vector3(0, 2.0 + rise, 0)
		ball.scale = Vector3(r, r * lerpf(1.0, 0.72, minf(t / 5.0, 1.0)), r)
		(q.bm as ShaderMaterial).set_shader_parameter("heat", clampf(1.0 - t / 7.0, 0.0, 1.0))
		(q.bm as ShaderMaterial).set_shader_parameter("alpha", clampf(1.8 - t / 8.0, 0.0, 1.0))
		var dome: MeshInstance3D = q.dome
		if t < 1.4:
			dome.scale = Vector3.ONE * (3.0 + t / 1.4 * 52.0)
			(q.dm as ShaderMaterial).set_shader_parameter("alpha", 0.6 * (1.0 - t / 1.4))
		else:
			dome.visible = false
		var cap: CPUParticles3D = q.cap
		cap.position = ball.position
		cap.emission_ring_radius = 3.0 + rise * 0.32
		cap.emission_ring_inner_radius = cap.emission_ring_radius * 0.5
		cap.emitting = t > 0.8 and t < 11.0
		(q.stem as CPUParticles3D).emitting = t < 9.0
		if t > 24.0:
			for k in ["ball", "dome", "stem", "cap"]:
				if is_instance_valid(q[k]):
					q[k].queue_free()
			seqs.remove_at(i)


## (لعب جماعي) يُرسل للعملاء ثم يُنفَّذ محلياً
func supply_drop(p: Vector3) -> void:
	_fw("supply_drop", [p])
	_fxd += 1
	_supply_drop_impl(p)
	_fxd -= 1


func _supply_drop_impl(p: Vector3) -> void:
	var c := Models.crate_model()
	add_child(c)
	var g: float = main.ground_y(p.x, p.z)
	c.position = Vector3(p.x, g + 40, p.z)
	movers.append({"node": c, "from": Vector3(p.x, g + 40, p.z), "to": Vector3(p.x, g + 0.5, p.z), "t": 0.0,
		"dur": 4.0, "kind": "crate"})


# ------------------------------------------------------------------ التحديث

func _fw(name: String, args: Array) -> void:
	if _fxd == 0 and not _in_update and not net_replay and main.net_host:
		main.net_emit(name, args)


func _process(delta: float) -> void:
	_in_update = true
	_process_body(delta)
	_in_update = false


func _process_body(delta: float) -> void:
	_pools_process(delta)
	_process_zones(delta)
	_process_seqs(delta)
	_fade_tracks(delta)
	for i in range(temps.size() - 1, -1, -1):
		var t: Array = temps[i]
		t[1] -= delta
		var n = t[0]
		if not is_instance_valid(n):
			temps.remove_at(i)
			continue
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
			"fade":
				var k: float = clampf(t[1] / t[3], 0.0, 1.0)
				(t[4] as StandardMaterial3D).albedo_color.a = k
				n.scale = n.scale * (1.0 + delta * 4.0)
			"light":
				(n as OmniLight3D).light_energy = t[4] * clampf(t[1] / t[3], 0.0, 1.0)
			"wave":
				var k: float = 1.0 - clampf(t[1] / t[3], 0.0, 1.0)
				var r: float = t[4][1]
				n.scale = Vector3.ONE * maxf(0.3, r * sqrt(k))
				(t[4][0] as StandardMaterial3D).albedo_color.a = 1.0 - k
		if t[1] <= 0.0:
			if n is CPUParticles3D and n.has_meta("pool") and n.get_parent() == self and _ps_pool.size() < PS_POOL_MAX:
				(n as CPUParticles3D).emitting = false
				n.visible = false
				_ps_pool.append(n)
			else:
				n.queue_free()
			temps.remove_at(i)
	for i in range(tosses.size() - 1, -1, -1):
		var o: Dictionary = tosses[i]
		var node = o.node
		if not is_instance_valid(node):
			tosses.remove_at(i)
			continue
		o.vel += Vector3(0, -9.8, 0) * delta
		node.position += o.vel * delta
		node.rotation += o.spin * delta
		var g: float = main.ground_y(node.position.x, node.position.z)
		if node.position.y <= g + 0.3 and o.vel.y < 0.0:
			node.position.y = g + 0.3
			explosion(node.position, 0.3)
			tosses.remove_at(i)
	for i in range(projectiles.size() - 1, -1, -1):
		var pr: Dictionary = projectiles[i]
		pr.t += delta
		if pr.t < 0.0:
			continue
		(pr.node as Node3D).visible = true
		var target = pr.target
		if Entity.valid(target):
			pr.to = target.aim_point()
		var k := clampf(pr.t / maxf(pr.dur, 0.01), 0.0, 1.0)
		var from: Vector3 = pr.from
		var to: Vector3 = pr.to
		var pos := from.lerp(to, k) + Vector3(0, sin(k * PI) * pr.arc, 0)
		if pr.kind == "rocket":
			var side := (to - from).cross(Vector3.UP).normalized()
			pos += side * sin(pr.t * 9.0 + pr.wob) * 0.25 * (1.0 - k)
		var node: Node3D = pr.node
		var dir := pos - node.position
		if dir.length_squared() > 0.0001 and absf(dir.normalized().y) < 0.98:
			node.look_at_from_position(node.position, pos, Vector3.UP, true)
		node.position = pos
		if k >= 1.0:
			if pr.has("splash"):
				main.splash_damage(to, pr.splash, pr.dmg, pr.team, pr.attacker)
			else:
				main.apply_hit(target, pr.dmg, pr.attacker)
			var air_hit: bool = Entity.valid(target) and target.is_air()
			explosion(to, pr.boom, not air_hit)
			_impact(to, target, 1.0)
			if pr.kind == "rocket":
				# نترك الدخان يتلاشى بدل أن يختفي فجأة
				var trail: Node = node.get_child(node.get_child_count() - 1)
				(trail as CPUParticles3D).emitting = false
				for c in node.get_children():
					if c != trail:
						c.queue_free()
				temps.append([node, 2.8, "plain", 2.8])
			else:
				node.queue_free()
			projectiles.remove_at(i)
	for i in range(movers.size() - 1, -1, -1):
		var mv: Dictionary = movers[i]
		mv.t += delta
		if mv.t < 0.0:
			continue
		if mv.kind == "boom":
			explosion(mv.pos, mv.size)
			movers.remove_at(i)
			continue
		var node: Node3D = mv.node
		node.visible = true
		var k := clampf(mv.t / mv.dur, 0.0, 1.0)
		var from: Vector3 = mv.from
		var to: Vector3 = mv.to
		var pos := from.lerp(to, k)
		match mv.kind:
			"jet":
				if not mv.heard and k > 0.25:
					mv.heard = true
					sfx.play("jet", mv.target, 6.0)
				var tgt: Vector3 = mv.target
				if not mv.dropped and k > 0.42:
					mv.dropped = true
					var nb: int = mv.get("bombs", 6)
					var sp: float = 3.0 if nb <= 6 else 2.6
					for b in nb:
						var bp: Vector3 = tgt + (mv.dir as Vector3) * (-sp * (nb - 1) * 0.5 + b * sp)
						bp.y = main.ground_y(bp.x, bp.z)
						var bomb := MeshInstance3D.new()
						bomb.mesh = Models.cyl_mesh(0.18, 0.18, 1.0, 8)
						bomb.material_override = Models.mat(Color(0.2, 0.21, 0.18), 0.6, 0.4)
						bomb.visible = false
						add_child(bomb)
						movers.append({"node": bomb, "from": pos + (mv.dir as Vector3) * (b * 2.0), "to": bp,
							"t": -b * 0.12, "dur": 1.1, "kind": "shell", "team": mv.team, "dmg": mv.get("dmg", 230.0),
							"radius": mv.get("radius", 5.0), "size": 1.0 if mv.get("big", 1.0) <= 1.0 else 1.8})
			"missile":
				pos.y += sin(k * PI) * mv.arc
			"transport":
				if not mv.heard and k > 0.25:
					mv.heard = true
					sfx.play("jet", mv.target, 4.0, 0.8)
				if not mv.dropped and k > 0.45:
					mv.dropped = true
					var tgt: Vector3 = mv.target
					var g: MapGrid = main.grid
					var cells := g.free_slots(g.to_cell(tgt), (mv.kinds as Array).size())
					for c in mini(cells.size(), (mv.kinds as Array).size()):
						var land: Vector3 = g.to_world(cells[c])
						land.y = main.ground_y(land.x, land.z)
						var ch := _chute_node(mv.team)
						ch.visible = false
						add_child(ch)
						movers.append({"node": ch, "from": pos + Vector3(randf_range(-2, 2), -2, randf_range(-2, 2)), "to": land,
							"t": -c * 0.25, "dur": 3.2, "kind": "chute", "team": mv.team, "unit": mv.kinds[c]})
		var d := pos - node.position
		if mv.kind == "chute":
			node.position = pos
			node.rotation = Vector3(0, 0, sin(mv.t * 2.0) * 0.12)
			if k >= 1.0:
				if not main.net_client:
					main.spawn_at(mv.team, mv.unit, to)
				_ps(to + Vector3(0, 0.3, 0), _dust_mat, _dust_grad, 5, 1.0, Vector2(0.5, 1.5), Vector2(0.8, 1.4), Vector3.ZERO, 88.0)
				node.queue_free()
				movers.remove_at(i)
			continue
		if mv.kind != "crate" and d.length_squared() > 0.0001 and absf(d.normalized().y) < 0.995:
			node.look_at_from_position(node.position, pos, Vector3.UP, true)
		node.position = pos
		if k >= 1.0:
			match mv.kind:
				"shell":
					explosion(to, mv.get("size", 1.0))
					main.area_damage(to, mv.radius, mv.dmg, mv.team)
				"missile":
					if mv.get("small", false):
						explosion(to, 2.2)
						_shockwave(to, 12.0, 0.8)
						if main.input_ctrl:
							main.input_ctrl.shake(0.5, to)
						main.area_damage(to, 8.0, 750.0, mv.team)
					else:
						_nuke(to, mv.team)
				"crate":
					_ps(to, _dust_mat, _dust_grad, 10, 1.5, Vector2(1.0, 3.0), Vector2(1.0, 2.0), Vector3.ZERO, 88.0)
					temps.append([node, 8.0, "plain", 8.0])
					movers.remove_at(i)
					continue
			node.queue_free()
			movers.remove_at(i)
