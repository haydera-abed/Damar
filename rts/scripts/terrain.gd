class_name Terrain
extends RefCounted
## أرض المعركة: تلال، سلاسل صخرية لا تُعبر، طرق ترابية، وخامات حقيقية.
## يبني الشبكة ثلاثية الأبعاد ويحدد الخلايا المحجوبة في MapGrid.

const STEP := 1.5                 # المسافة بين رؤوس الشبكة (متر)
const RIDGE_HEIGHT := 11.0

var size: Vector2
var n: int                        # عدد الرؤوس في كل ضلع
var heights := PackedFloat32Array()
var ridge := PackedFloat32Array() # 0..1 كثافة الجبل عند كل رأس
var roads: Array = []             # [[Vector2 a, Vector2 b], ...] بالمتر
var keep_zones: Array = []        # [[Vector2 center, radius]] مناطق مسطحة (قواعد، موارد)
var river: Array = []             # نقاط مجرى النهر (بالمتر)
var bridges: Array = []           # مراكز الجسور (بالمتر)
var lakes: Array = []             # [[Vector2 مركز, نصف القطر]] بالمتر
var mountains := 0.12             # كلما زاد كثرت الجبال
var theme: Dictionary = {}
const RIVER_W := 7.0
var mask_img: Image
var mask_tex: ImageTexture
var material: ShaderMaterial


func _init(map_size: Vector2) -> void:
	size = map_size
	n = int(size.x / STEP) + 1


# ------------------------------------------------------------------ التوليد

func _road_dist(p: Vector2) -> float:
	var best := INF
	for r in roads:
		var a: Vector2 = r[0]
		var b: Vector2 = r[1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


func river_dist(p: Vector2) -> float:
	var best := INF
	for i in river.size() - 1:
		var a: Vector2 = river[i]
		var b: Vector2 = river[i + 1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


## المسافة إلى حافة أقرب بحيرة (سالبة داخلها)
func lake_dist(p: Vector2) -> float:
	var best := INF
	for l in lakes:
		best = minf(best, p.distance_to(l[0]) - float(l[1]))
	return best


func on_bridge(p: Vector2) -> bool:
	for b in bridges:
		if absf(p.y - (b as Vector2).y) < 4.5 and absf(p.x - (b as Vector2).x) < RIVER_W + 6.0:
			return true
	return false


func _keep_factor(p: Vector2) -> float:
	# 0 داخل المناطق المحفوظة والطرق (أرض مسطحة)، 1 بعيداً عنها
	var f := smoothstep(4.0, 14.0, _road_dist(p))
	for z in keep_zones:
		var c: Vector2 = z[0]
		var r: float = z[1]
		f = minf(f, smoothstep(r, r + 12.0, p.distance_to(c)))
	return f


func generate(seed_value: int) -> void:
	var hills := FastNoiseLite.new()
	hills.seed = seed_value
	hills.frequency = 0.018
	hills.fractal_octaves = 3
	var mount := FastNoiseLite.new()
	mount.seed = seed_value + 11
	mount.frequency = 0.022
	mount.fractal_octaves = 4
	mount.fractal_gain = 0.45
	var detail := FastNoiseLite.new()
	detail.seed = seed_value + 23
	detail.frequency = 0.09
	heights.resize(n * n)
	ridge.resize(n * n)
	for j in n:
		for i in n:
			var x := i * STEP
			var z := j * STEP
			var p := Vector2(x, z)
			var keep := _keep_factor(p)
			# حافة الخريطة: جبال تحيط بالساحة
			var edge := minf(minf(x, size.x - x), minf(z, size.y - z))
			var border := 1.0 - smoothstep(4.0, 16.0, edge)
			var lo := 0.24 - mountains
			var m := smoothstep(lo, lo + 0.3, mount.get_noise_2d(x, z)) * keep
			m = maxf(m, border)
			var h := hills.get_noise_2d(x, z) * 1.6 * (0.35 + 0.65 * keep)
			h += m * (RIDGE_HEIGHT + detail.get_noise_2d(x, z) * 3.5)
			if not river.is_empty():
				var rd := river_dist(p)
				if rd < RIVER_W + 5.0 and not on_bridge(p):
					var k := 1.0 - smoothstep(RIVER_W * 0.6, RIVER_W + 5.0, rd)
					h = lerpf(h, -2.2, k)
					m *= 1.0 - k
				elif on_bridge(p) and rd < RIVER_W + 5.0:
					h = 0.35
					m = 0.0
				else:
					h = maxf(h, -0.5)
			if not lakes.is_empty():
				var ld := lake_dist(p)
				if ld < 7.0:
					var k := 1.0 - smoothstep(-4.0, 7.0, ld)
					h = lerpf(h, -2.4, k)
					m *= 1.0 - k
			heights[j * n + i] = h
			ridge[j * n + i] = m


func height(x: float, z: float) -> float:
	var fx := clampf(x / STEP, 0.0, n - 1.001)
	var fz := clampf(z / STEP, 0.0, n - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var h00 := heights[j * n + i]
	var h10 := heights[j * n + i + 1]
	var h01 := heights[(j + 1) * n + i]
	var h11 := heights[(j + 1) * n + i + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


func normal(x: float, z: float) -> Vector3:
	var e := 1.0
	var hx := height(x + e, z) - height(x - e, z)
	var hz := height(x, z + e) - height(x, z - e)
	return Vector3(-hx, 2.0 * e, -hz).normalized()


func ridge_at(x: float, z: float) -> float:
	var i := clampi(roundi(x / STEP), 0, n - 1)
	var j := clampi(roundi(z / STEP), 0, n - 1)
	return ridge[j * n + i]


## يحجب الخلايا الجبلية والشديدة الانحدار
func mark_blocked(grid: MapGrid) -> void:
	for cy in grid.h:
		for cx in grid.w:
			var c := Vector2i(cx, cy)
			var w := grid.to_world(c)
			var r := 0.0
			for o: Vector2 in [Vector2(-0.8, -0.8), Vector2(0.8, -0.8), Vector2(-0.8, 0.8), Vector2(0.8, 0.8), Vector2.ZERO]:
				r = maxf(r, ridge_at(w.x + o.x, w.z + o.y))
			var slope := 1.0 - normal(w.x, w.z).y
			var wet := not river.is_empty() and river_dist(Vector2(w.x, w.z)) < RIVER_W + 1.5 and not on_bridge(Vector2(w.x, w.z))
			wet = wet or (not lakes.is_empty() and lake_dist(Vector2(w.x, w.z)) < 1.5)
			if r > 0.3 or slope > 0.28 or wet:
				grid.set_block(c, MapGrid.TERRAIN)


## تقاطع شعاع الكاميرا مع الأرض
func raycast(o: Vector3, d: Vector3):
	if d.y >= -0.0001:
		return null
	# نبدأ من مستوى أعلى قمة ممكنة
	var top := RIDGE_HEIGHT + 6.0
	var t := maxf(0.0, (o.y - top) / -d.y)
	var prev := o + d * t
	for k in 600:
		t += 1.0
		var p := o + d * t
		if p.y <= height(p.x, p.z):
			var lo := t - 1.0
			var hi := t
			for b in 12:
				var mid := (lo + hi) * 0.5
				var q := o + d * mid
				if q.y <= height(q.x, q.z):
					hi = mid
				else:
					lo = mid
			return o + d * hi
		prev = p
	return null


# ------------------------------------------------------------------ الرسم

func build_mask() -> void:
	var res := 256
	var data := PackedByteArray()
	data.resize(res * res)
	var px := size.x / res
	for y in res:
		for x in res:
			var p := Vector2((x + 0.5) * px, (y + 0.5) * px)
			var d := _road_dist(p)
			data[y * res + x] = int(clampf(1.0 - smoothstep(2.2, 4.6, d), 0.0, 1.0) * 255.0)
	mask_img = Image.create_from_data(res, res, false, Image.FORMAT_L8, data)
	mask_img.generate_mipmaps()
	mask_tex = ImageTexture.create_from_image(mask_img)


const CHUNK := 16                 # مربعات في كل قطعة من الأرض
var chunks := {}                  # Vector2i -> MeshInstance3D
var root_node: Node3D


## يبني قطعة واحدة من الأرض (لتحديث جزء صغير فقط عند تسوية الأرض تحت مبنى)
func _chunk_mesh(ci: int, cj: int) -> ArrayMesh:
	var i0 := ci * CHUNK
	var j0 := cj * CHUNK
	var i1 := mini(i0 + CHUNK, n - 1)
	var j1 := mini(j0 + CHUNK, n - 1)
	var w := i1 - i0 + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var x := i * STEP
			var z := j * STEP
			verts.append(Vector3(x, heights[j * n + i], z))
			# المتجه العمودي من فروق الارتفاع المجاورة (أسرع من أخذ العينات)
			var hl := heights[j * n + maxi(i - 1, 0)]
			var hr := heights[j * n + mini(i + 1, n - 1)]
			var hd := heights[maxi(j - 1, 0) * n + i]
			var hu := heights[mini(j + 1, n - 1) * n + i]
			norms.append(Vector3(hl - hr, 2.0 * STEP, hd - hu).normalized())
	for j in range(j1 - j0):
		for i in range(i1 - i0):
			var a := j * w + i
			idx.append_array([a, a + 1, a + w, a + 1, a + w + 1, a + w])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## تسوية الأرض تحت مبنى إلى ارتفاع واحد مع انحدار ناعم حوله
func flatten(r: Rect2, y: float, margin: float) -> void:
	var g := r.grow(margin)
	var i0 := clampi(floori(g.position.x / STEP), 0, n - 1)
	var i1 := clampi(ceili(g.end.x / STEP), 0, n - 1)
	var j0 := clampi(floori(g.position.y / STEP), 0, n - 1)
	var j1 := clampi(ceili(g.end.y / STEP), 0, n - 1)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var p := Vector2(i * STEP, j * STEP)
			var cx := clampf(p.x, r.position.x, r.end.x)
			var cz := clampf(p.y, r.position.y, r.end.y)
			var d := Vector2(p.x - cx, p.y - cz).length()
			var k := smoothstep(0.0, margin, d)
			heights[j * n + i] = lerpf(y, heights[j * n + i], k)
	if root_node == null:
		return
	for cj in range(j0 / CHUNK, j1 / CHUNK + 1):
		for ci in range(i0 / CHUNK, i1 / CHUNK + 1):
			# القطعة تبدأ عند حدها وتشاركه مع جارتها، فنحدّث الجارة السابقة أيضاً
			for key: Vector2i in [Vector2i(ci, cj), Vector2i(ci - 1, cj), Vector2i(ci, cj - 1), Vector2i(ci - 1, cj - 1)]:
				if chunks.has(key):
					(chunks[key] as MeshInstance3D).mesh = _chunk_mesh(key.x, key.y)


## أرض ممتدة خارج حدود الخريطة: جبال وتلال حتى الأفق، فلا تظهر نهاية الخريطة
func build_skirt() -> MeshInstance3D:
	var margin := 160.0
	var step := 6.0
	var noise := FastNoiseLite.new()
	noise.seed = 77
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	var nx := int((size.x + margin * 2.0) / step) + 1
	var nz := int((size.y + margin * 2.0) / step) + 1
	var hts := PackedFloat32Array()
	hts.resize(nx * nz)
	for j in nz:
		for i in nx:
			var x := -margin + i * step
			var z := -margin + j * step
			# المسافة إلى خارج الحدود (0 على الحافة)
			var dx := maxf(maxf(-x, x - size.x), 0.0)
			var dz := maxf(maxf(-z, z - size.y), 0.0)
			var d := Vector2(dx, dz).length()
			var edge_h := height(clampf(x, 0.0, size.x), clampf(z, 0.0, size.y))
			var far_h := 10.0 + (noise.get_noise_2d(x, z) * 0.5 + 0.5) * 26.0 + d * 0.06
			hts[j * nx + i] = lerpf(edge_h, far_h, smoothstep(0.0, 45.0, d)) - (0.4 if d < 0.01 else 0.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in nz - 1:
		for i in nx - 1:
			var x0 := -margin + i * step
			var z0 := -margin + j * step
			# نتخطى المربعات الواقعة بالكامل داخل ساحة المعركة
			if x0 >= 0.0 and x0 + step <= size.x and z0 >= 0.0 and z0 + step <= size.y:
				continue
			var p := [Vector3(x0, hts[j * nx + i], z0), Vector3(x0 + step, hts[j * nx + i + 1], z0),
				Vector3(x0, hts[(j + 1) * nx + i], z0 + step), Vector3(x0 + step, hts[(j + 1) * nx + i + 1], z0 + step)]
			for k in [0, 1, 2, 1, 3, 2]:
				st.add_vertex(p[k])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := material.duplicate() as ShaderMaterial
	m.set_shader_parameter("outside", true)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func build_mesh(fog_tex: Texture2D) -> Node3D:
	material = ShaderMaterial.new()
	material.shader = load("res://shaders/terrain.gdshader")
	var T := "res://assets/textures/"
	var th: Dictionary = theme if not theme.is_empty() else Maps.THEMES.desert
	material.set_shader_parameter("sand_d", load(T + th.sand + "/diff.jpg"))
	material.set_shader_parameter("sand_n", load(T + th.sand + "/nor.jpg"))
	material.set_shader_parameter("dry_d", load(T + th.dry + "/diff.jpg"))
	material.set_shader_parameter("road_d", load(T + th.road + "/diff.jpg"))
	material.set_shader_parameter("road_n", load(T + th.road + "/nor.jpg"))
	material.set_shader_parameter("rock_d", load(T + th.rock + "/diff.jpg"))
	material.set_shader_parameter("rock_n", load(T + th.rock + "/nor.jpg"))
	material.set_shader_parameter("rock_tint", th.get("rock_tint", 0.7))
	material.set_shader_parameter("ground_tint", th.get("ground_tint", Vector3.ONE))
	material.set_shader_parameter("dry_tint", th.get("dry_tint", Vector3.ONE))
	material.set_shader_parameter("burn_d", load(T + "burned_ground_01/diff.jpg"))
	var nt := NoiseTexture2D.new()
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = 0.02
	noise.fractal_octaves = 3
	nt.noise = noise
	nt.seamless = true
	nt.width = 256
	nt.height = 256
	nt.generate_mipmaps = true
	material.set_shader_parameter("noise_tex", nt)
	material.set_shader_parameter("mask_tex", mask_tex)
	material.set_shader_parameter("fog_tex", fog_tex)
	material.set_shader_parameter("map_size", size)
	root_node = Node3D.new()
	var nc := ceili(float(n - 1) / CHUNK)
	for cj in nc:
		for ci in nc:
			var mi := MeshInstance3D.new()
			mi.mesh = _chunk_mesh(ci, cj)
			mi.material_override = material
			mi.layers = 3      # الطبقة 2 تخص طبقات الأرض (آثار الحروق وأرضيات المباني)
			root_node.add_child(mi)
			chunks[Vector2i(ci, cj)] = mi
	return root_node
