class_name TouchButton
extends Button
## زر بمساحة لمس أكبر من حجمه المرئي: الإصبع على الهاتف أعرض من مؤشر الفأرة

@export var touch_pad := 10.0


func _has_point(p: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).grow(touch_pad).has_point(p)
