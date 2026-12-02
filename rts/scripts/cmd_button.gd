class_name CmdButton
extends Button
## زر أوامر بأيقونة: نقرة = تنفيذ، ضغطة مطولة = إلغاء. يرسم التقدم والعدد والقفل وإعادة الشحن.

signal tapped(id: String)
signal long_pressed(id: String)

var id := ""
var icon_tex: Texture2D
var title := ""
var sub := ""
var progress := 0.0
var count := 0
var locked := false
var flash := false
var cooldown := 0.0          # 0..1 المتبقي من إعادة الشحن
var held := -1.0
var _consumed := false


func _init(min_size := Vector2(80, 78)) -> void:
	custom_minimum_size = min_size
	focus_mode = Control.FOCUS_NONE
	text = ""
	button_down.connect(_on_down)
	button_up.connect(_on_up)


## مساحة لمس موسّعة (بنصف المسافة بين الأزرار حتى لا تتداخل مع جيرانها)
var touch_pad := 3.0


func _has_point(p: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).grow(touch_pad).has_point(p)


func configure(new_id: String, tex: Texture2D, t: String, s := "") -> void:
	id = new_id
	icon_tex = tex
	title = t
	sub = s
	progress = 0.0
	count = 0
	locked = false
	flash = false
	cooldown = 0.0
	queue_redraw()


func _on_down() -> void:
	held = 0.0
	_consumed = false


func _on_up() -> void:
	if not _consumed and held >= 0.0:
		tapped.emit(id)
	held = -1.0


func _process(delta: float) -> void:
	if held >= 0.0:
		held += delta
		if held > 0.6 and not _consumed:
			_consumed = true
			long_pressed.emit(id)
	if visible:
		queue_redraw()


func _draw() -> void:
	var font := get_theme_font("font")
	var pad := 3.0
	var label_h := 17.0 if title != "" else 0.0
	if icon_tex:
		var area := Rect2(pad, pad, size.x - pad * 2, size.y - pad * 2 - label_h)
		var ts := icon_tex.get_size()
		var sc := minf(area.size.x / ts.x, area.size.y / ts.y)
		var ds := ts * sc
		draw_texture_rect(icon_tex, Rect2(area.position + (area.size - ds) * 0.5, ds), false,
			Color(0.45, 0.45, 0.45) if locked else Color.WHITE)
	elif title != "":
		var col := Color(0.6, 0.6, 0.6) if locked else Color(0.95, 0.92, 0.85)
		# يقسم العنوان على سطرين أو ثلاثة ويصغّر الخط حتى يتسع داخل الزر
		var words: Array = Array(title.split(" ", false))
		var lines: Array = [title]
		var fs := 15
		if font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > size.x - 6 and words.size() > 1:
			var half := int(ceil(words.size() / 2.0))
			lines = [" ".join(words.slice(0, half)), " ".join(words.slice(half))]
		var widest := 0.0
		for ln in lines:
			widest = maxf(widest, font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		while widest > size.x - 6 and fs > 10:
			fs -= 1
			widest = 0.0
			for ln in lines:
				widest = maxf(widest, font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		var lh := fs + 5
		var y0 := size.y * 0.5 + fs * 0.4 - (lines.size() - 1) * lh * 0.5
		for li in lines.size():
			draw_string_outline(font, Vector2(0, y0 + li * lh), lines[li], HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, 3, Color(0, 0, 0, 0.7))
			draw_string(font, Vector2(0, y0 + li * lh), lines[li], HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, col)
	if icon_tex and title != "":
		draw_rect(Rect2(0, size.y - label_h - 1, size.x, label_h + 1), Color(0, 0, 0, 0.55))
		draw_string(font, Vector2(0, size.y - 4), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, 12,
			Color(0.65, 0.65, 0.65) if locked else Color(0.95, 0.92, 0.85))
	if sub != "":
		draw_string(font, Vector2(4, 14), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.85, 0.35))
	if locked:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
	if cooldown > 0.0:
		draw_rect(Rect2(0, 0, size.x, size.y * cooldown), Color(0, 0, 0, 0.55))
	if progress > 0.0:
		draw_rect(Rect2(0, 0, size.x * (1.0 - progress), size.y - label_h), Color(0, 0, 0, 0.3))
		draw_rect(Rect2(0, size.y - label_h - 5, size.x * progress, 4), Color(0.35, 0.95, 0.45))
	if flash:
		var a := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 140.0)
		draw_rect(Rect2(Vector2(1, 1), size - Vector2(2, 2)), Color(1.0, 0.85, 0.3, 0.4 + 0.6 * a), false, 3.0)
	if count > 0:
		draw_circle(Vector2(size.x - 13, 13), 11, Color(0.92, 0.6, 0.1))
		draw_string(font, Vector2(size.x - 24, 18), str(count), HORIZONTAL_ALIGNMENT_CENTER, 22, 13, Color.BLACK)
