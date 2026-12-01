class_name SelPanel
extends Control
## لوحة التحديد: صورة الوحدة، الاسم، الصحة، الرتبة، الحالة — أو أيقونات المجموعة.

var main: Node


func _ready() -> void:
	custom_minimum_size = Vector2(300, 160)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(_d: float) -> void:
	queue_redraw()


func _chevrons(at: Vector2, n: int, s := 7.0) -> void:
	for i in n:
		var p := at + Vector2(i * (s + 3), 0)
		draw_colored_polygon(PackedVector2Array([p, p + Vector2(s * 0.5, -s * 0.6), p + Vector2(s, 0),
			p + Vector2(s, s * 0.45), p + Vector2(s * 0.5, -s * 0.15), p + Vector2(0, s * 0.45)]), Color(1.0, 0.82, 0.25))


func _state_text(e) -> String:
	if e is Structure:
		if e.is_oil():
			if e.team < 0:
				return "محايد — أرسل جندياً للسيطرة عليه"
			if e.kind == "oil":
				return "دخل: $%d/ث" % int(e.data.income)
			return e.data.get("desc", "")
		if e.team < 0:
			return "فارغ — أرسل المشاة للتحصن (%d أماكن)" % e.slots
		return "بداخله %d/%d من المشاة" % [e.occupants.size(), e.slots]
	if e.is_building():
		if not e.complete:
			return "قيد البناء %d%%" % int(e.progress * 100)
		if e.kind == "tunnel" and e.complete:
			return "في الأنفاق: %d/%d — اختر وحدات ثم انقره" % [main.teams[e.team].tunnel_pool.size(), Team.TUNNEL_CAP]
		if e.capacity() > 0:
			return "بداخله %d/%d من المشاة — اختر مشاة ثم انقره" % [e.occupants.size(), e.capacity()]
		if e.data.has("income") and e.complete:
			return "دخل: $%d/ث" % int(e.data.income)
		if e.kind == "silo":
			return "الشحن: %d%%" % int(e.charge / e.data.charge * 100)
		if e.queue.size() > 0:
			var q0: String = e.queue[0]
			var qn: String = ("يبحث: " + Data.UPGRADES[q0.substr(1)].name) if q0.begins_with("@") else ("ينتج: " + Data.UNITS[q0].name)
			return "%s (%d%%)" % [qn, int(e.qprog * 100)]
		if e.is_producer() and e.team == 0:
			return e.data.get("desc", "") + " — انقر الأرض لنقطة التجمع"
		return e.data.get("desc", "")
	if e.capacity() > 0 and e.team == 0:
		var load_txt := "الركاب: %d/%d" % [e.passengers.size(), e.capacity()]
		if e.state == Unit.MOVE:
			return "يتحرك — " + load_txt
		return load_txt + (" — اختر مشاة ثم انقر الناقلة" if e.passengers.is_empty() else "")
	match e.state:
		Unit.MOVE:
			return "يتحرك"
		Unit.ATTACK:
			return "يهاجم"
		Unit.GATHER_GO, Unit.GATHER:
			return "يجمع الإمدادات (%d)" % int(e.cargo)
		Unit.RETURN:
			return "يعود بالإمدادات (%d)" % int(e.cargo)
		Unit.BUILD:
			return "يبني" if Entity.valid(e.site) else ""
	return "جاهز"


func _draw() -> void:
	if main == null:
		return
	var font := get_theme_font("font")
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.25))
	var sel: Array = main.selection.filter(func(e) -> bool: return Entity.valid(e))
	if sel.is_empty():
		draw_string(font, Vector2(0, size.y * 0.5), "لم تحدد شيئاً", HORIZONTAL_ALIGNMENT_CENTER, size.x, 16, Color(0.7, 0.7, 0.7))
		draw_string(font, Vector2(0, size.y * 0.5 + 24), "انقر وحدة أو مبنى", HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, Color(0.55, 0.55, 0.55))
		return
	if sel.size() == 1:
		var e = sel[0]
		var tex: Texture2D = main.icons.get_icon(e.kind)
		var pr := Rect2(6, 8, 104, 104)
		draw_rect(pr, Color(0.08, 0.1, 0.12, 0.9))
		if tex:
			draw_texture_rect(tex, pr, false)
		draw_rect(pr, Data.TEAM_COLORS[e.team], false, 2.0)
		var x := 120.0
		draw_string(font, Vector2(x, 28), e.data.name, HORIZONTAL_ALIGNMENT_LEFT, size.x - x - 4, 19, Color.WHITE)
		var f: float = e.hp / e.max_hp
		var bar := Rect2(x, 40, size.x - x - 10, 10)
		draw_rect(bar, Color(0, 0, 0, 0.7))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * f, bar.size.y)),
			Color(0.3, 0.95, 0.35) if f > 0.6 else (Color(1.0, 0.8, 0.2) if f > 0.3 else Color(1, 0.25, 0.2)))
		draw_string(font, Vector2(x, 70), "%d / %d" % [int(e.hp), int(e.max_hp)], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.8, 0.8, 0.8))
		# الفريق والجيش (لوحدات ومباني الآخرين)
		if e.team > 0:
			var who: String = "%s — %s" % [main.hud.team_name(e.team), main.hud.faction_name(e.team)]
			draw_string(font, Vector2(6, 124), who, HORIZONTAL_ALIGNMENT_LEFT, size.x - 12, 13, Data.TEAM_COLORS[e.team].lightened(0.35))
		if e.rank > 0:
			_chevrons(Vector2(x + 90, 66), e.rank)
		draw_string(font, Vector2(x, 94), _state_text(e), HORIZONTAL_ALIGNMENT_LEFT, size.x - x - 4, 14, Color(0.7, 0.9, 1.0))
		if e.is_building() and e.complete and e.queue.size() > 1:
			for i in range(1, mini(e.queue.size(), 7)):
				var qt: Texture2D = main.icons.get_icon(e.queue[i]) if not (e.queue[i] as String).begins_with("@") else null
				var qr := Rect2(x + (i - 1) * 28, 104, 26, 26)
				draw_rect(qr, Color(0, 0, 0, 0.5))
				if qt:
					draw_texture_rect(qt, qr, false)
		if not e.is_building() and e.can_attack():
			var w: Dictionary = e.weapon
			var air: bool = w.mult[Data.ARMOR_AIR] > 0.0
			var gr: bool = w.mult[Data.ARMOR_LIGHT] > 0.0
			var t := "يهاجم: " + ("أرض وجو" if air and gr else ("جو فقط" if air else "أرض فقط"))
			draw_string(font, Vector2(6, 140), t, HORIZONTAL_ALIGNMENT_LEFT, size.x - 12, 13, Color(0.75, 0.75, 0.75))
		return
	# مجموعة: أيقونة لكل نوع مع العدد
	var groups := {}
	var order: Array = []
	for e in sel:
		if not groups.has(e.kind):
			groups[e.kind] = 0
			order.append(e.kind)
		groups[e.kind] += 1
	var cell := Vector2(70, 70)
	for i in order.size():
		var k: String = order[i]
		var p := Vector2(6 + (i % 4) * (cell.x + 4), 6 + (i / 4) * (cell.y + 4))
		var r := Rect2(p, cell)
		draw_rect(r, Color(0.08, 0.1, 0.12, 0.9))
		var tex: Texture2D = main.icons.get_icon(k)
		if tex:
			draw_texture_rect(tex, r, false)
		else:
			draw_string(font, p + Vector2(0, 40), Data.UNITS[k].name, HORIZONTAL_ALIGNMENT_CENTER, cell.x, 11)
		draw_circle(p + Vector2(cell.x - 12, 12), 11, Color(0.92, 0.6, 0.1))
		draw_string(font, p + Vector2(cell.x - 23, 17), str(groups[k]), HORIZONTAL_ALIGNMENT_CENTER, 22, 13, Color.BLACK)
	draw_string(font, Vector2(6, size.y - 6), "محدد: %d وحدة" % sel.size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.75, 0.75, 0.75))


func _gui_input(ev: InputEvent) -> void:
	# نقرة على أيقونة نوع في المجموعة = تحديد هذا النوع فقط
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		var sel: Array = main.selection.filter(func(e) -> bool: return Entity.valid(e))
		if sel.size() <= 1:
			return
		var order: Array = []
		for e in sel:
			if not e.kind in order:
				order.append(e.kind)
		var p: Vector2 = ev.position - Vector2(6, 6)
		var i := int(p.x / 74.0) + int(p.y / 74.0) * 4
		if p.x >= 0 and p.y >= 0 and i < order.size():
			main.select(sel.filter(func(e) -> bool: return e.kind == order[i]))
		accept_event()
