class_name Overlay
extends Control
## طبقة رسم فوق العالم: أشرطة الصحة، مربع التحديد، ونقطة التجمع.

var main: Node


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(_d: float) -> void:
	queue_redraw()


func _draw() -> void:
	if main == null or not main.running:
		return
	var cam: Camera3D = main.camera
	for list: Array in [main.buildings, main.units]:
		for e in list:
			if not e.alive or not e.is_visible_in_tree():
				continue
			var building: bool = e.is_building()
			var unfinished: bool = building and not e.complete
			if not e.selected and e.hp >= e.max_hp and not unfinished and e.rank == 0:
				continue
			var wp: Vector3 = e.position + Vector3(0, e.bar_height, 0)
			if cam.is_position_behind(wp):
				continue
			var sp := cam.unproject_position(wp)
			var w := 46.0 if building else (28.0 if e.is_vehicle else 18.0)
			var bh := 4.0 if building or e.is_vehicle else 3.0
			var r := Rect2(sp - Vector2(w * 0.5, 0), Vector2(w, bh))
			# مجموعة كبيرة محددة بصحة كاملة: لا أشرطة للمشاة (تزدحم الشاشة)، وتكفي الحلقات
			var crowd: bool = e.selected and e.hp >= e.max_hp and not building and not e.is_vehicle and main.selection.size() > 6
			if (e.selected or e.hp < e.max_hp or unfinished) and not crowd:
				draw_rect(r.grow(1), Color(0.02, 0.03, 0.03, 0.7))
				var f: float = e.hp / e.max_hp
				var c := Color(0.38, 0.9, 0.42) if f > 0.6 else (Color(1.0, 0.78, 0.22) if f > 0.3 else Color(1, 0.28, 0.22))
				draw_rect(Rect2(r.position, Vector2(w * f, bh)), c)
				# لمعة علوية رفيعة تعطي الشريط عمقاً
				draw_rect(Rect2(r.position, Vector2(w * f, 1)), Color(1, 1, 1, 0.28))
				# تقسيمات صغيرة للمباني والمركبات (قراءة أسرع لكمية الصحة)
				if w >= 28.0:
					var seg := 4 if building else 3
					for i in range(1, seg):
						var x := r.position.x + w * i / seg
						draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(0, 0, 0, 0.45), 1.0)
			if unfinished:
				draw_rect(Rect2(r.position + Vector2(0, 7), Vector2(w, 4)), Color(0, 0, 0, 0.7))
				draw_rect(Rect2(r.position + Vector2(0, 7), Vector2(w * e.progress, 4)), Color(1.0, 0.75, 0.2))
			elif not building and e.kind == "harvester" and e.team == 0:
				var cf: float = e.cargo / Data.HARVEST_CAP
				draw_rect(Rect2(r.position + Vector2(0, 7), Vector2(w, 3)), Color(0, 0, 0, 0.7))
				draw_rect(Rect2(r.position + Vector2(0, 7), Vector2(w * cf, 3)), Color(1.0, 0.75, 0.2))
			if e.rank > 0:
				for i in e.rank:
					var p := r.position + Vector2(w + 3 + i * 7, 6)
					draw_colored_polygon(PackedVector2Array([p, p + Vector2(3, -4), p + Vector2(6, 0), p + Vector2(6, 3),
						p + Vector2(3, -1), p + Vector2(0, 3)]), Color(1.0, 0.82, 0.25))
	# نقطة التجمع للمبنى المحدد
	if main.selection.size() == 1 and main.selection[0].is_building() and main.selection[0].is_producer():
		var b: Building = main.selection[0]
		var rp := Vector3(b.rally.x, main.ground_y(b.rally.x, b.rally.z), b.rally.z)
		if b.team == 0 and not cam.is_position_behind(rp):
			var a := cam.unproject_position(b.position)
			var z := cam.unproject_position(rp)
			draw_dashed_line(a, z, Color(0.4, 1.0, 0.5, 0.8), 2.0, 8.0)
			draw_circle(z, 5, Color(0.4, 1.0, 0.5))
	var ic: InputCtrl = main.input_ctrl
	if ic.box_active:
		var br := Rect2(ic.box_a, Vector2.ZERO).expand(ic.box_b)
		# مربع تحديد واضح على الهاتف: تعبئة خفيفة، حد متوهج سميك، وزوايا بارزة
		draw_rect(br, Color(0.4, 1.0, 0.5, 0.14))
		draw_rect(br.grow(2.0), Color(0.4, 1.0, 0.5, 0.25), false, 6.0)
		draw_rect(br, Color(0.55, 1.0, 0.6, 0.95), false, 2.5)
		var cl := minf(18.0, minf(br.size.x, br.size.y) * 0.4)
		for c in [br.position, Vector2(br.end.x, br.position.y), br.end, Vector2(br.position.x, br.end.y)]:
			var sx := 1.0 if c.x <= br.get_center().x else -1.0
			var sy := 1.0 if c.y <= br.get_center().y else -1.0
			draw_line(c, c + Vector2(cl * sx, 0), Color(1, 1, 1, 0.95), 4.0)
			draw_line(c, c + Vector2(0, cl * sy), Color(1, 1, 1, 0.95), 4.0)
