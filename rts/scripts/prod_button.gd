class_name ProdButton
extends Button
## زر إنتاج: نقرة = بناء/تجنيد، ضغطة مطولة = إلغاء. يرسم شريط التقدم والعدد.

signal tapped(kind: String)
signal long_pressed(kind: String)

var kind := ""
var is_unit := false
var progress := 0.0
var count := 0
var ready_flag := false
var locked := false
var held := -1.0
var _consumed := false


func _init(k: String, unit: bool) -> void:
	kind = k
	is_unit = unit
	custom_minimum_size = Vector2(104, 66)
	focus_mode = Control.FOCUS_NONE
	clip_text = true
	var d: Dictionary = Data.UNITS[k] if unit else Data.BUILDINGS[k]
	text = "%s\n$%d" % [d.name, d.cost]
	add_theme_font_size_override("font_size", 15)
	button_down.connect(_on_down)
	button_up.connect(_on_up)


func _on_down() -> void:
	held = 0.0
	_consumed = false


func _on_up() -> void:
	if not _consumed and held >= 0.0:
		tapped.emit(kind)
	held = -1.0


func _process(delta: float) -> void:
	if held >= 0.0:
		held += delta
		if held > 0.6 and not _consumed:
			_consumed = true
			long_pressed.emit(kind)
	queue_redraw()


func _draw() -> void:
	var font := get_theme_font("font")
	if locked:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.45))
	if progress > 0.0 and not ready_flag:
		draw_rect(Rect2(0, 0, size.x * (1.0 - progress), size.y), Color(0, 0, 0, 0.35))
		draw_rect(Rect2(0, size.y - 6, size.x * progress, 6), Color(0.35, 0.95, 0.45))
	if ready_flag:
		var a := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 150.0)
		draw_rect(Rect2(Vector2(1, 1), size - Vector2(2, 2)), Color(0.4, 1.0, 0.5, 0.4 + 0.6 * a), false, 3.0)
		draw_string(font, Vector2(6, 18), "جاهز", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.5, 1, 0.6))
	if count > 0:
		draw_circle(Vector2(size.x - 14, 14), 11, Color(0.9, 0.6, 0.1))
		draw_string(font, Vector2(size.x - 24, 20), str(count), HORIZONTAL_ALIGNMENT_CENTER, 20, 14, Color.BLACK)
