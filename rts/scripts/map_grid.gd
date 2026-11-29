class_name MapGrid
extends RefCounted
## شبكة الخريطة: الخلايا المحجوبة، الموارد، وإيجاد المسار (A*).

const FREE := 0
const TERRAIN := 1
const BUILDING := 2

var w: int
var h: int
var cell: float
var blocked := PackedByteArray()
var ore := PackedFloat32Array()
var ore_init := PackedFloat32Array()
var astar := AStarGrid2D.new()


func _init(width: int, height: int, cell_size: float) -> void:
	w = width
	h = height
	cell = cell_size
	blocked.resize(w * h)
	ore.resize(w * h)
	ore_init.resize(w * h)
	astar.region = Rect2i(0, 0, w, h)
	astar.cell_size = Vector2(1, 1)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()


func idx(c: Vector2i) -> int:
	return c.y * w + c.x


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h


func to_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / cell), floori(p.z / cell))


func to_world(c: Vector2i) -> Vector3:
	return Vector3((c.x + 0.5) * cell, 0.0, (c.y + 0.5) * cell)


func is_free(c: Vector2i) -> bool:
	return in_bounds(c) and blocked[idx(c)] == FREE


func set_block(c: Vector2i, v: int) -> void:
	blocked[idx(c)] = v
	astar.set_point_solid(c, v != FREE)


func ore_at(c: Vector2i) -> float:
	return ore[idx(c)] if in_bounds(c) else 0.0


func nearest_free(c: Vector2i, max_r := 20) -> Vector2i:
	if is_free(c):
		return c
	for r in range(1, max_r + 1):
		var best := Vector2i(-1, -1)
		var bd := INF
		for i in range(-r, r + 1):
			for cand: Vector2i in [Vector2i(c.x + i, c.y - r), Vector2i(c.x + i, c.y + r),
					Vector2i(c.x - r, c.y + i), Vector2i(c.x + r, c.y + i)]:
				if is_free(cand):
					var d := Vector2(cand - c).length_squared()
					if d < bd:
						bd = d
						best = cand
		if best.x >= 0:
			return best
	return c


## خلايا حرة مرتبة حسب القرب من المركز (لتوزيع المجموعات عند التحرك).
func free_slots(center: Vector2i, n: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var c := nearest_free(center)
	if is_free(c):
		out.append(c)
	var r := 1
	while out.size() < n and r < 14:
		var ring: Array[Vector2i] = []
		for i in range(-r, r + 1):
			for cand: Vector2i in [Vector2i(c.x + i, c.y - r), Vector2i(c.x + i, c.y + r)]:
				if is_free(cand):
					ring.append(cand)
			if i > -r and i < r:
				for cand: Vector2i in [Vector2i(c.x - r, c.y + i), Vector2i(c.x + r, c.y + i)]:
					if is_free(cand):
						ring.append(cand)
		ring.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return Vector2(a - c).length_squared() < Vector2(b - c).length_squared())
		out.append_array(ring)
		r += 1
	return out


func find_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var a := nearest_free(to_cell(from))
	var target_cell := to_cell(to)
	var b := nearest_free(target_cell)
	if not is_free(a) or not is_free(b):
		return pts
	var ids := astar.get_id_path(a, b, true)
	if ids.is_empty():
		return pts
	var raw: Array[Vector3] = []
	for id in ids:
		raw.append(to_world(id))
	if b == target_cell:
		raw[raw.size() - 1] = Vector3(to.x, 0.0, to.z)
	# تنعيم المسار: نتخطى النقاط ما دام الخط المستقيم مفتوحاً
	var anchor := Vector3(from.x, 0.0, from.z)
	var k := 0
	while k < raw.size():
		var j := k
		while j + 1 < raw.size() and j - k < 10 and line_clear(anchor, raw[j + 1]):
			j += 1
		pts.append(raw[j])
		anchor = raw[j]
		k = j + 1
	return pts


func line_clear(a: Vector3, b: Vector3) -> bool:
	var d := b - a
	var steps := int(ceil(d.length() / (cell * 0.35)))
	for s in range(1, steps):
		if not is_free(to_cell(a + d * (float(s) / steps))):
			return false
	return true


## هل يمكن الوصول من خلية إلى أخرى (بحث بالعرض) — للتحقق من الخريطة المولّدة.
func connected(a: Vector2i, b: Vector2i) -> bool:
	a = nearest_free(a)
	b = nearest_free(b)
	var seen := PackedByteArray()
	seen.resize(w * h)
	var q: Array[Vector2i] = [a]
	seen[idx(a)] = 1
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var head := 0
	while head < q.size():
		var c := q[head]
		head += 1
		if c == b:
			return true
		for d in dirs:
			var n := c + d
			if is_free(n) and seen[idx(n)] == 0:
				seen[idx(n)] = 1
				q.append(n)
	return false
