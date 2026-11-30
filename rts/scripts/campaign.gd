class_name Campaign
extends Node
## الحملة القصصية «عاصفة الحديد»: مهمات متتالية بإيجاز قبل كل مهمة، أهداف تُتابَع أثناء اللعب،
## رسائل لاسلكية من القادة، موجات هجوم مُعدّة مسبقاً، ومؤقت للمهمات الحرجة.
## صور المتحدثين من صور القادة (Data.portrait)، والمتحدث رقم جيشه.

const SAVE := "user://campaign.cfg"

## أنواع الأهداف:
##  destroy_all            : هزيمة كل الأعداء
##  destroy {kinds, team}   : تدمير مبانٍ معيّنة لفريق معيّن
##  survive {secs}          : الصمود حتى انتهاء الوقت
##  capture {kind, n}       : السيطرة على عدد من المباني المحايدة (آبار النفط...)
## time_limit + fail_text : إن انتهى الوقت قبل إتمام الأهداف تفشل المهمة
const MISSIONS := [
	{
		"title": "الشرارة الأولى", "map": 0, "difficulty": 0, "money": 4000,
		"bases": [0, 1], "factions": [0, 2], "alliance": [0, 1],
		"speaker": 0,
		"briefing": "قبل ثلاثة أيام هاجمت كتائب الصحراء قوافل إمدادنا قرب الحدود، وتقول تقارير الاستخبارات إن الفيلق الحديدي يموّلها بالسلاح.\n\nأيها القائد، أنشئ قاعدة متقدمة في عاصفة الصحراء ودمّر معسكر الكتائب بالكامل. هذه أولى خطواتنا لكشف من يقف وراءهم.",
		"objectives": [{"type": "destroy_all", "text": "دمّر معسكر كتائب الصحراء"}],
		"builds": ["power", "refinery", "barracks", "factory", "turret", "wall", "bunker"],
		"radio": [[3.0, 0, "ابدأ بمحطة طاقة ثم مركز إمداد. نحتاج اقتصاداً قوياً قبل الهجوم."],
			[90.0, 2, "هذه الصحراء لنا! ارجعوا من حيث أتيتم."],
			[240.0, 0, "استطلاعنا رصد المعسكر في الزاوية الشمالية الشرقية. اجمع دبابات ومشاة ثم اضرب."]],
	},
	{
		"title": "جسور الواحة", "map": 1, "difficulty": 1, "money": 5000,
		"bases": [0, 1], "factions": [0, 1], "alliance": [0, 1],
		"speaker": 0,
		"briefing": "اعترفت أسرى الكتائب: الفيلق الحديدي بقيادة الفريق كارل شتاينر يزحف نحو واحة النهر للسيطرة على الجسور الثلاثة.\n\nإن سقطت الجسور انقطع طريقنا إلى الجنوب. حصّن ضفتك واصمد ثماني دقائق حتى تصل التعزيزات. الجسور هي مفتاح الدفاع.",
		"objectives": [{"type": "survive", "secs": 480.0, "text": "اصمد 8 دقائق حتى وصول التعزيزات"}],
		"builds": ["power", "refinery", "barracks", "factory", "turret", "aa", "gatling", "bunker", "wall", "radar"],
		"waves": [[100.0, 1, ["heavy_tank", "conscript", "conscript", "rocket"]],
			[200.0, 1, ["heavy_tank", "heavy_tank", "artillery", "conscript", "conscript"]],
			[300.0, 1, ["heavy_tank", "mlrs", "flak_tank", "conscript", "conscript", "conscript"]],
			[400.0, 1, ["heavy_tank", "heavy_tank", "heavy_tank", "artillery", "rocket", "rocket"]]],
		"radio": [[3.0, 0, "الفيلق سيعبر الجسور. ضع أبراجك عند مداخلها."],
			[95.0, 1, "استسلموا. الفولاذ لا يتراجع."],
			[290.0, 0, "صمدتم نصف الوقت! التعزيزات في الطريق."],
			[470.0, 0, "التعزيزات وصلت! أحسنت أيها القائد."]],
	},
	{
		"title": "شريان النفط", "map": 4, "difficulty": 1, "money": 4500,
		"bases": [0, 1], "factions": [0, 2], "alliance": [0, 1],
		"speaker": 0,
		"briefing": "بعد فشله على الجسور، يحاول شتاينر تمويل حربه من آبار النفط عند مفترق الطرق، وقد كلّف كتائب الصحراء بحراستها.\n\nسيطر على ثلاث آبار نفط بإرسال المشاة إليها، ثم امحُ وجود الكتائب من المنطقة. كل بئر تحت سيطرتك تمدّك بالمال باستمرار.",
		"objectives": [{"type": "capture", "kind": "oil", "n": 3, "text": "سيطر على 3 آبار نفط"},
			{"type": "destroy_all", "text": "دمّر قوات كتائب الصحراء"}],
		"radio": [[3.0, 0, "المشاة وحدهم يستطيعون السيطرة على الآبار. احمِهم بالمركبات."],
			[150.0, 2, "النفط مقابل السلاح... صفقة لن تفسدوها!"]],
	},
	{
		"title": "العاصفة الزرقاء", "map": 7, "difficulty": 1, "money": 6000,
		"bases": [0, 1], "factions": [0, 4], "alliance": [0, 1],
		"speaker": 0,
		"briefing": "اكتشفنا أن درع البرق بقيادة الجنرال آدم فولت يبيع للفيلق تقنية الليزر والنبضة الكهرومغناطيسية من مصانعه في الريف الأخضر.\n\nدمّر مصنع المركبات ومركز الاستراتيجية التابعين لدرع البرق. احذر النبضة التي تشلّ مركباتك، ونوّع جيشك بالمشاة.",
		"objectives": [{"type": "destroy", "kinds": ["factory", "strategy"], "team": 1, "text": "دمّر مصنع ومركز استراتيجية درع البرق"}],
		"enemy_extra": {1: ["factory", "strategy", "turret", "turret"]},
		"radio": [[3.0, 0, "النبضة تشلّ المركبات لا المشاة. اجعل جنودك في المقدمة."],
			[120.0, 4, "المستقبل لا يُهزم أيها القائد."]],
	},
	{
		"title": "حلفاء السماء", "map": 6, "difficulty": 1, "money": 6000,
		"bases": [0, 1, 2, 3], "factions": [0, 1, 3, 5], "alliance": [0, 1, 0, 1],
		"speaker": 3,
		"briefing": "العقيد ليلى فارس، قائدة سرب العقاب، تنضم إلينا ضد تحالف الفيلق الحديدي والحرس الجبلي في بحر الكثبان.\n\nتعاون مع حليفتك (القاعدة الخضراء) لهزيمة القاعدتين المعاديتين. السيطرة على السماء مفتاح النصر، فلا تُهمل الدفاع الجوي.",
		"objectives": [{"type": "destroy_all", "text": "اهزم الفيلق الحديدي والحرس الجبلي"}],
		"radio": [[3.0, 3, "سربي جاهز. سأضرب من الجو، وأنت تقدّم على الأرض."],
			[200.0, 5, "الجبال لا تنحني... ولا الرمال!"],
			[400.0, 3, "دفاعاتهم الجوية ضعيفة في الشرق. هاجم من هناك."]],
	},
	{
		"title": "الضربة الأخيرة", "map": 5, "difficulty": 2, "money": 8000,
		"bases": [0, 1], "factions": [0, 1], "alliance": [0, 1],
		"speaker": 0,
		"briefing": "شتاينر محاصر في قاعدته داخل الغابة الكثيفة، وقد جهّز منصة صاروخ نووي موجّهة نحو مدننا.\n\nلديك 15 دقيقة فقط لتدمير منصة الصاروخ ومركز قيادة الفيلق. إن انتهى الوقت أطلق شتاينر صاروخه. الغابات تحجب المركبات، فاستخدم الطرق والجسور.",
		"objectives": [{"type": "destroy", "kinds": ["silo"], "team": 1, "text": "دمّر منصة الصاروخ النووي"},
			{"type": "destroy", "kinds": ["hq"], "team": 1, "text": "دمّر مركز قيادة الفيلق"}],
		"enemy_extra": {1: ["silo", "turret", "turret", "aa", "bunker", "gatling"]},
		"time_limit": 900.0, "fail_text": "أطلق شتاينر الصاروخ النووي... فشلت المهمة.",
		"radio": [[3.0, 0, "هذه معركتنا الأخيرة. المنصة خلف دفاعات كثيفة، فاجمع قوة ضاربة."],
			[60.0, 1, "سترى ما يفعله الفولاذ حين يُحاصر."],
			[600.0, 0, "بقيت خمس دقائق! اضرب المنصة الآن!"],
			[840.0, 0, "دقيقة واحدة! كل شيء نحو المنصة!"]],
		"outro": "سقط الفيلق الحديدي، واستسلم الفريق كارل شتاينر. عادت الطرق آمنة، وانتهت عاصفة الحديد.\n\nأحسنت أيها القائد. التاريخ سيذكر اسمك.",
	},
]

var main: Node
var m: Dictionary
var index := 0
var objs: Array = []
var radio_i := 0
var wave_i := 0
var check_t := 0.0
var seen := {}        # أنواع المباني المستهدفة التي ظهرت فعلاً
var panel: PanelContainer
var rows: Array = []
var timer_lbl: Label
var radio_box: PanelContainer
var radio_pic: TextureRect
var radio_name: Label
var radio_text: Label
var radio_t := 0.0


static func unlocked() -> int:
	var cf := ConfigFile.new()
	if cf.load(SAVE) != OK:
		return 0
	return int(cf.get_value("c", "unlocked", 0))


static func save_progress(done_index: int) -> void:
	var cf := ConfigFile.new()
	cf.load(SAVE)
	cf.set_value("c", "unlocked", maxi(unlocked(), done_index + 1))
	cf.save(SAVE)


func setup(mn: Node, i: int) -> void:
	main = mn
	index = i
	m = MISSIONS[i]
	for o in m.objectives:
		objs.append({"def": o, "done": false})
	_build_ui()
	_prebuild()


## مبانٍ جاهزة للأعداء (أهداف المهمة) قرب قواعدهم
func _prebuild() -> void:
	var extra: Dictionary = m.get("enemy_extra", {})
	for team in extra:
		if team >= main.ais.size() + 1 or team >= main.teams.size():
			continue
		var ai: AI = null
		for a in main.ais:
			if a.team == team:
				ai = a
		if ai == null:
			continue
		for k in extra[team]:
			var c: Vector2i = ai._find_spot(k)
			if c.x >= 0:
				var b: Building = main.place_site(team, k, c)
				b.finish_instantly()
				seen[k] = true


func _build_ui() -> void:
	var hud: Hud = main.hud
	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.position = Vector2(-6, 150)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	panel.add_child(vb)
	var tl := hud._label(15, Color(1.0, 0.82, 0.4))
	tl.text = "المهمة %d: %s" % [index + 1, m.title]
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vb.add_child(tl)
	for o in objs:
		var l := hud._label(13, Color(0.92, 0.92, 0.9))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		vb.add_child(l)
		rows.append(l)
	timer_lbl = hud._label(14, Color(1.0, 0.55, 0.4))
	timer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vb.add_child(timer_lbl)
	hud.root.add_child(panel)
	# رسالة لاسلكية: صورة المتحدث واسمه ونص الرسالة
	radio_box = PanelContainer.new()
	radio_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	radio_box.offset_left = -330
	radio_box.offset_right = 330
	radio_box.offset_top = -290
	radio_box.offset_bottom = -200
	radio_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hb := HBoxContainer.new()
	hb.layout_direction = Control.LAYOUT_DIRECTION_RTL
	hb.add_theme_constant_override("separation", 10)
	radio_box.add_child(hb)
	radio_pic = TextureRect.new()
	radio_pic.custom_minimum_size = Vector2(62, 78)
	radio_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	radio_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	hb.add_child(radio_pic)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(tv)
	radio_name = hud._label(15, Color(1.0, 0.82, 0.4))
	tv.add_child(radio_name)
	radio_text = hud._label(15, Color(0.95, 0.95, 0.92))
	radio_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	tv.add_child(radio_text)
	radio_box.modulate.a = 0.0
	hud.root.add_child(radio_box)
	_refresh()


func radio(speaker: int, text: String) -> void:
	radio_pic.texture = Data.portrait(speaker)
	radio_name.text = "%s — %s" % [Data.COMMANDERS[speaker].name, Data.FACTIONS[speaker].name]
	radio_text.text = text
	radio_t = 7.0
	main.audio.ui_sound("click")


func _process(delta: float) -> void:
	if main == null or not main.running:
		return
	radio_t -= delta
	radio_box.modulate.a = clampf(radio_t / 0.6, 0.0, 1.0) if radio_t < 6.4 else clampf((7.0 - radio_t) / 0.4, 0.0, 1.0)
	panel.visible = main.hud.top_bar.visible
	if main.game_over:
		return
	var radios: Array = m.get("radio", [])
	while radio_i < radios.size() and main.time >= float(radios[radio_i][0]):
		radio(int(radios[radio_i][1]), radios[radio_i][2])
		radio_i += 1
	var waves: Array = m.get("waves", [])
	while wave_i < waves.size() and main.time >= float(waves[wave_i][0]):
		_spawn_wave(waves[wave_i])
		wave_i += 1
	check_t -= delta
	if check_t <= 0.0:
		check_t = 0.5
		_evaluate()
		_refresh()
		if complete():
			main.campaign_end(true, "")
		elif m.has("time_limit") and main.time >= float(m.time_limit):
			main.campaign_end(false, m.get("fail_text", "انتهى الوقت."))


## موجة هجوم: وحدات تظهر عند قاعدة العدو وتتقدم نحو مركز قيادتك
func _spawn_wave(w: Array) -> void:
	var team: int = w[0 + 1]
	if team >= main.teams.size() or main.teams[team].defeated:
		return
	var from: Vector3 = main.grid.to_world(main.base_cells[team])
	var to: Vector3 = main.grid.to_world(main.base_cells[0])
	var dir := (to - from).normalized()
	var start := from + dir * 18.0
	for i in (w[2] as Array).size():
		var k: String = w[2][i]
		var p := start + dir.cross(Vector3.UP) * ((i % 4) - 1.5) * 4.0 - dir * (i / 4) * 4.0
		var cell: Vector2i = main.grid.nearest_free(main.grid.to_cell(p))
		var u: Unit = main.spawn_at(team, k, main.grid.to_world(cell))
		u.cmd_move(to, true)
	main.hud.msg("موجة هجوم معادية تقترب!", Color(1.0, 0.45, 0.35))
	main.audio.say("base_attack", true)


func _evaluate() -> void:
	for o in objs:
		var d: Dictionary = o.def
		match d.type:
			"destroy_all":
				var all := true
				for t in main.teams:
					if main.hostile(0, t.id) and not t.defeated:
						all = false
				o.done = all
			"destroy":
				var left := 0
				for b in main.buildings:
					if b.alive and b.team == int(d.team) and b.kind in d.kinds:
						left += 1
						seen[b.kind] = true
				o.done = left == 0 and not seen.is_empty()
			"survive":
				o.done = main.time >= float(d.secs)
			"capture":
				var n := 0
				for s in main.structures:
					if s.kind == d.kind and s.team == 0:
						n += 1
				o.set("count", n)
				o.done = n >= int(d.n)


func complete() -> bool:
	for o in objs:
		if not o.done:
			return false
	return true


func _refresh() -> void:
	for i in objs.size():
		var o: Dictionary = objs[i]
		var txt: String = o.def.text
		if o.def.type == "capture":
			txt += " (%d/%d)" % [int(o.get("count", 0)), int(o.def.n)]
		elif o.def.type == "survive" and not o.done:
			var left := maxf(0.0, float(o.def.secs) - main.time)
			txt += " — %d:%02d" % [int(left) / 60, int(left) % 60]
		rows[i].text = ("✔ " if o.done else "◆ ") + txt
		rows[i].add_theme_color_override("font_color", Color(0.55, 1.0, 0.55) if o.done else Color(0.92, 0.92, 0.9))
	if m.has("time_limit"):
		var left := maxf(0.0, float(m.time_limit) - main.time)
		timer_lbl.text = "الوقت المتبقي: %d:%02d" % [int(left) / 60, int(left) % 60]
	else:
		timer_lbl.text = ""
