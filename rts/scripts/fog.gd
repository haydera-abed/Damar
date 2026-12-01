class_name Fog
extends RefCounted
## ضباب الحرب للاعب: ما تراه وحداتك الآن، وما استكشفته سابقاً.
## يُرسم في نسيج واحد: R = الرؤية، G = كثافة الموارد (لتلوين الأرض).

var w: int
var h: int
var vis := PackedByteArray()
var explored := PackedByteArray()
var pixels := PackedByteArray()
var img: Image
var tex: ImageTexture
var big: Image                 # نسخة مكبّرة ناعمة للعرض (حواف ضباب دائرية بدل المربعات)
const UP := 4
var reveal_all := false
var _stamps := {}


func _init(width: int, height: int) -> void:
	w = width
	h = height
	vis.resize(w * h)
	explored.resize(w * h)
	pixels.resize(w * h * 2)
	img = Image.create_from_data(w, h, false, Image.FORMAT_RG8, pixels)
	big = img.duplicate()
	big.resize(w * UP, h * UP, Image.INTERPOLATE_CUBIC)
	tex = ImageTexture.create_from_image(big)


func _stamp_offsets(r: int) -> Array[Vector2i]:
	if _stamps.has(r):
		return _stamps[r]
	var out: Array[Vector2i] = []
	for y in range(-r, r + 1):
		for x in range(-r, r + 1):
			if x * x + y * y <= r * r + r:
				out.append(Vector2i(x, y))
	_stamps[r] = out
	return out


func update(main: Node, team: int) -> void:
	vis.fill(0)
	var g: MapGrid = main.grid
	for list: Array in [main.units, main.buildings, main.structures]:
		for e in list:
			if not e.alive or not main.allied(e.team, team):
				continue
			var c := g.to_cell(e.position)
			var r := int(ceil(e.sight * (1.25 if main.teams[e.team].stance_on("scout") else 1.0) / Data.CELL))
			for o in _stamp_offsets(r):
				var p := c + o
				if p.x >= 0 and p.y >= 0 and p.x < w and p.y < h:
					vis[p.y * w + p.x] = 1
	# مسح راداري واختراق: مناطق مكشوفة مؤقتاً
	for sp in main.scan_points:
		if main.time < float(sp[1]):
			var c := g.to_cell(sp[0])
			for o in _stamp_offsets(int(sp[2])):
				var p := c + o
				if p.x >= 0 and p.y >= 0 and p.x < w and p.y < h:
					vis[p.y * w + p.x] = 1
	# الأهداف الأخيرة للخصم مكشوفة دائماً
	for e in main.reveal_targets:
		if is_instance_valid(e) and e.alive:
			var c := g.to_cell(e.position)
			for o in _stamp_offsets(4):
				var p := c + o
				if p.x >= 0 and p.y >= 0 and p.x < w and p.y < h:
					vis[p.y * w + p.x] = 1
	var n := w * h
	for i in n:
		var v := 255 if (vis[i] or reveal_all) else 0
		if v:
			explored[i] = 1
		elif explored[i]:
			v = 140
		pixels[i * 2] = v
		pixels[i * 2 + 1] = int(clampf(g.ore[i] / 700.0, 0.0, 1.0) * 255.0)
	img.set_data(w, h, false, Image.FORMAT_RG8, pixels)
	big.copy_from(img)
	big.resize(w * UP, h * UP, Image.INTERPOLATE_CUBIC)
	tex.update(big)


func is_visible(c: Vector2i) -> bool:
	if reveal_all:
		return true
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h and vis[c.y * w + c.x] == 1


func is_explored(c: Vector2i) -> bool:
	if reveal_all:
		return true
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h and explored[c.y * w + c.x] == 1
