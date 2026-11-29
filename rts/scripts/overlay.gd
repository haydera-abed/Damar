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
			if not e.alive or not e.visible:
				continue
			if not e.selected and e.hp >= e.max_hp:
				continue
			var wp: Vector3 = e.position + Vector3(0, e.bar_height, 0)
			if cam.is_position_behind(wp):
				continue
			var sp := cam.unproject_position(wp)
			var w := 46.0 if e.is_building() else (30.0 if e.is_vehicle else 20.0)
			var r := Rect2(sp - Vector2(w * 0.5, 0), Vector2(w, 5))
			draw_rect(r.grow(1), Color(0, 0, 0, 0.75))
			var f: float = e.hp / e.max_hp
			var c := Color(0.3, 0.95, 0.35) if f > 0.6 else (Color(1.0, 0.8, 0.2) if f > 0.3 else Color(1, 0.25, 0.2))
			draw_rect(Rect2(r.position, Vector2(w * f, 5)), c)
			if not e.is_building() and e.kind == "harvester" and e.team == 0:
				var cf: float = e.cargo / Data.HARVEST_CAP
				draw_rect(Rect2(r.position + Vector2(0, 7), Vector2(w, 3)), Color(0, 0, 0, 0.7))
				draw_rect(Rect2(r.position + Vector2(0, 7), Vector2(w * cf, 3)), Color(1.0, 0.75, 0.2))
	# نقطة التجمع للمبنى المحدد
	if main.selection.size() == 1 and main.selection[0].is_building() and main.selection[0].is_producer():
		var b: Building = main.selection[0]
		if b.team == 0 and not cam.is_position_behind(b.rally):
			var a := cam.unproject_position(b.position)
			var z := cam.unproject_position(b.rally)
			draw_dashed_line(a, z, Color(0.4, 1.0, 0.5, 0.8), 2.0, 8.0)
			draw_circle(z, 5, Color(0.4, 1.0, 0.5))
	var ic: InputCtrl = main.input_ctrl
	if ic.box_active:
		var br := Rect2(ic.box_a, Vector2.ZERO).expand(ic.box_b)
		draw_rect(br, Color(0.4, 1.0, 0.5, 0.15))
		draw_rect(br, Color(0.4, 1.0, 0.5, 0.9), false, 2.0)
