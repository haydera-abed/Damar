class_name LobbyUI
extends Control
## شاشة اللعب الجماعي عبر الواي فاي: إنشاء غرفة، البحث عن غرف على نفس الشبكة، أو الاتصال بعنوان يدوياً،
## ثم قائمة اللاعبين وخيارات المعركة (يحددها المضيف) وزر البدء.

var hud
var panel: PanelContainer
var body: VBoxContainer
var status_lbl: Label
var name_edit: LineEdit
var ip_edit: LineEdit
var view := "home"     # home / host / join / room


func setup(h) -> void:
	hud = h
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	panel = hud._center_panel(640, 560)
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	vb.add_child(hud._title("اللعب الجماعي — شبكة الواي فاي", 26, Color(1.0, 0.85, 0.4)))
	var hint: Label = hud._label(14, Color(0.85, 0.85, 0.8))
	hint.text = "كل اللاعبين على نفس الواي فاي (أو نقطة اتصال من أحد الهواتف). المضيف يختار الخريطة من القائمة الرئيسية، وكل لاعب يختار جيشه."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(hint)
	status_lbl = hud._label(15, Color(0.6, 1.0, 0.7))
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(status_lbl)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(body)
	Net.lobby_changed.connect(_refresh)
	Net.found_changed.connect(_refresh)
	Net.status.connect(func(t: String) -> void: status_lbl.text = t)
	visible = false


func open() -> void:
	visible = true
	view = "home"
	status_lbl.text = ""
	_refresh()


func close() -> void:
	Net.leave()
	visible = false


func _clear() -> void:
	for c in body.get_children():
		c.queue_free()


func _row() -> HBoxContainer:
	var r := HBoxContainer.new()
	r.alignment = BoxContainer.ALIGNMENT_CENTER
	r.layout_direction = Control.LAYOUT_DIRECTION_RTL
	r.add_theme_constant_override("separation", 10)
	body.add_child(r)
	return r


func _player_name() -> String:
	var n := name_edit.text.strip_edges() if name_edit else ""
	return n if n != "" else "لاعب"


func _refresh() -> void:
	if not visible:
		return
	_clear()
	if Net.mode == Net.OFF:
		view = "join" if view == "join" else "home"
	match view:
		"home":
			var r0 := _row()
			var nl: Label = hud._label(16, Color.WHITE)
			nl.text = "اسمك:"
			r0.add_child(nl)
			name_edit = LineEdit.new()
			name_edit.text = Net.my_name
			name_edit.custom_minimum_size = Vector2(220, 44)
			name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
			r0.add_child(name_edit)
			var r := _row()
			r.add_child(hud._btn("إنشاء غرفة", func() -> void:
				if Net.host_room(_player_name(), hud.menu_faction):
					Net.opts.map = hud.menu_map
					Net.opts.teams = hud.menu_teams
					Net.opts.difficulty = hud.main.difficulty
					view = "room"
					_refresh(), Vector2(220, 60)))
			r.add_child(hud._btn("انضمام لغرفة", func() -> void:
				Net.my_name = _player_name()
				view = "join"
				Net.start_search()
				_refresh(), Vector2(220, 60)))
		"join":
			var t: Label = hud._label(16, Color(1.0, 0.9, 0.6))
			t.text = "الغرف المتاحة على شبكتك:" if not Net.found.is_empty() else "جارٍ البحث عن غرف على شبكتك..."
			t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			body.add_child(t)
			for ip in Net.found:
				var d: Dictionary = Net.found[ip]
				var b: Button = hud._btn("%s — %s  (%d/%d)" % [d.name, d.map, int(d.n), int(d.max)], func() -> void:
					Net.join(ip, Net.my_name, hud.menu_faction)
					view = "room"
					_refresh(), Vector2(460, 54))
				var rr := _row()
				rr.add_child(b)
			var r2 := _row()
			ip_edit = LineEdit.new()
			ip_edit.placeholder_text = "أو اكتب عنوان المضيف (مثال 192.168.1.5)"
			ip_edit.custom_minimum_size = Vector2(320, 46)
			ip_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
			r2.add_child(ip_edit)
			r2.add_child(hud._btn("اتصال", func() -> void:
				var ip := ip_edit.text.strip_edges()
				if ip != "":
					Net.join(ip, Net.my_name, hud.menu_faction)
					view = "room"
					_refresh(), Vector2(110, 46)))
		"room":
			var t2: Label = hud._label(17, Color(1.0, 0.9, 0.6))
			var md: Dictionary = Maps.LIST[int(Net.opts.map)]
			t2.text = "الخريطة: %s   •   %s" % [md.name, "فرق" if Net.opts.teams and md.players == 4 else "كل ضد الكل"]
			t2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			body.add_child(t2)
			for i in Net.lobby.size():
				var p: Dictionary = Net.lobby[i]
				var pl: Label = hud._label(18, Data.TEAM_COLORS[i].lightened(0.3))
				pl.text = "%s%s — %s" % [p.name, " (المضيف)" if p.id == 1 else "", Data.FACTIONS[int(p.faction)].name]
				pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				body.add_child(pl)
			if Net.lobby.is_empty():
				var w: Label = hud._label(15, Color(0.8, 0.8, 0.8))
				w.text = "جارٍ الاتصال..."
				w.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				body.add_child(w)
			if Net.is_host():
				var ipl: Label = hud._label(15, Color(0.6, 0.9, 1.0))
				ipl.text = "عنوانك لمن يريد الاتصال يدوياً: " + Net.local_ip()
				ipl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				body.add_child(ipl)
				var r3 := _row()
				if md.players == 4:
					r3.add_child(hud._btn("الوضع: " + ("فرق 2×2" if Net.opts.teams else "كل ضد الكل"), func() -> void:
						Net.set_opts({"teams": not Net.opts.teams})
						_refresh(), Vector2(200, 48)))
				r3.add_child(hud._btn("الخانات الفارغة: " + ("الكمبيوتر" if Net.opts.ai else "بلا"), func() -> void:
					Net.set_opts({"ai": not Net.opts.ai})
					_refresh(), Vector2(230, 48)))
				var r4 := _row()
				var go: Button = hud._btn("ابدأ المعركة", func() -> void: Net.start_match(), Vector2(240, 60))
				go.disabled = Net.lobby.size() < 2
				go.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
				r4.add_child(go)
			else:
				var wt: Label = hud._label(15, Color(0.8, 0.8, 0.8))
				wt.text = "بانتظار أن يبدأ المضيف المعركة..."
				wt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				body.add_child(wt)
	var rb := _row()
	rb.add_child(hud._btn("رجوع" if view != "home" else "إغلاق", func() -> void:
		if view == "home":
			close()
		else:
			Net.leave()
			view = "home"
			status_lbl.text = ""
			_refresh(), Vector2(160, 50)))
