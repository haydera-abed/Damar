class_name Tutorial
extends Node
## الدرس التعليمي: خطوات متتالية تشرح اللعب، وكل خطوة تكتمل تلقائياً حين ينفذها اللاعب.
## الخصم لا يهاجم حتى يصل اللاعب إلى خطوة الهجوم.

var main: Node
var step := 0
var panel: PanelContainer
var title_lbl: Label
var body_lbl: Label
var check_t := 0.0
var done_t := 0.0
var start_counts := {}

const STEPS := [
	{"t": "مرحباً بك أيها القائد", "b": "اسحب بإصبع واحد لتحريك الكاميرا، وبإصبعين للتقريب. حرّك الكاميرا قليلاً للمتابعة.", "k": "camera"},
	{"t": "الجرافة", "b": "الجرافة تبني القاعدة. انقر عليها لتحديدها، أو اضغط زر «الجرافات» في الأسفل.", "k": "select_dozer"},
	{"t": "محطة الطاقة", "b": "كل المباني تحتاج طاقة. اختر «محطة طاقة» من أزرار الجرافة ثم انقر مكاناً قرب قاعدتك، وانقر مرة ثانية للتأكيد.", "k": "power"},
	{"t": "مركز الإمداد", "b": "مركز الإمداد يُخرج شاحنة تجمع المال من صناديق الإمداد. ابنِ «مركز الإمداد».", "k": "refinery"},
	{"t": "الثكنة", "b": "ابنِ «ثكنة» لتدريب الجنود.", "k": "barracks"},
	{"t": "درّب الجنود", "b": "حدّد الثكنة ثم اضغط على صورة الجندي ثلاث مرات. الضغط المطوّل يلغي التدريب.", "k": "train"},
	{"t": "حرّك جيشك", "b": "حدّد جنودك (زر «كل الجيش» أو انقر عليهم) ثم انقر على الأرض لتحريكهم.", "k": "move"},
	{"t": "مصنع المركبات", "b": "ابنِ «مصنع المركبات» (يحتاج مركز إمداد وثكنة).", "k": "factory"},
	{"t": "الدبابة", "b": "حدّد المصنع وأنتج دبابة.", "k": "tank"},
	{"t": "مجموعات التحكم", "b": "حدّد جيشك ثم اضغط مطولاً على الرقم 1 أعلى اليمين لحفظه. بعدها نقرة واحدة على 1 تحدده فوراً.", "k": "group"},
	{"t": "الهجوم!", "b": "العدو في الزاوية المقابلة من الخريطة. حدّد جيشك واضغط «هجوم وتقدّم» ثم انقر قرب قاعدة العدو. دمّر مبانيه لتنتصر.", "k": "attack"},
]


func setup(m: Node) -> void:
	main = m
	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.offset_left = -330
	panel.offset_right = 330
	panel.offset_top = 64
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	panel.add_child(vb)
	title_lbl = main.hud._label(20, Color(1.0, 0.85, 0.4))
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title_lbl)
	body_lbl = main.hud._label(15, Color(0.95, 0.93, 0.88))
	body_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	body_lbl.custom_minimum_size.x = 640
	vb.add_child(body_lbl)
	main.hud.root.add_child(panel)
	main.hud.intro_t = 0.0
	_show()


func _show() -> void:
	if step >= STEPS.size():
		title_lbl.text = "أحسنت أيها القائد!"
		body_lbl.text = "أكملت الدرس التعليمي. دمّر قاعدة العدو لتنهي المعركة، ثم جرّب الجيوش والخرائط الأخرى من القائمة."
		return
	var s: Dictionary = STEPS[step]
	title_lbl.text = "الخطوة %d من %d: %s" % [step + 1, STEPS.size(), s.t]
	body_lbl.text = s.b
	start_counts = {"units": _count_inf(), "cam": main.input_ctrl.focus}


func _count_inf() -> int:
	var n := 0
	for u in main.units:
		if u.team == 0 and u.is_infantry():
			n += 1
	return n


func _has(kind: String) -> bool:
	for b in main.buildings:
		if b.team == 0 and b.kind == kind:
			return true
	return false


func _done(k: String) -> bool:
	var sel: Array = main.selection.filter(func(e) -> bool: return Entity.valid(e))
	match k:
		"camera":
			return (main.input_ctrl.focus as Vector3).distance_to(start_counts.cam) > 6.0
		"select_dozer":
			return sel.any(func(e) -> bool: return e is Unit and e.is_dozer())
		"power", "refinery", "barracks", "factory":
			return _has(k)
		"train":
			return _count_inf() >= int(start_counts.units) + 3
		"move":
			for u in main.units:
				if u.team == 0 and u.is_infantry() and u.state == Unit.MOVE:
					return true
			return false
		"tank":
			for u in main.units:
				if u.team == 0 and u.is_vehicle and not u.is_dozer() and not u.is_harvester():
					return true
			return false
		"group":
			for i in 4:
				if not main.group_members(i).is_empty():
					return true
			return false
		"attack":
			return false
	return false


func _process(delta: float) -> void:
	if main == null or not main.running or step >= STEPS.size():
		return
	panel.visible = main.hud.top_bar.visible
	if done_t > 0.0:
		done_t -= delta
		if done_t <= 0.0:
			step += 1
			_show()
		return
	check_t -= delta
	if check_t > 0.0:
		return
	check_t = 0.3
	if _done(STEPS[step].k):
		title_lbl.text = "✓ " + title_lbl.text
		main.audio.ui_sound("click")
		done_t = 1.2


## الخصم ينتظر حتى خطوة الهجوم
func enemy_active() -> bool:
	return step >= STEPS.size() - 1
