class_name Entity
extends Node3D
## الأساس المشترك للوحدات والمباني: الفريق، الصحة، الدرع، مدى الرؤية.

var main: Node
var team := 0
var kind := ""
var data: Dictionary
var hp := 100.0
var max_hp := 100.0
var armor := 0
var sight := 10.0
var radius := 1.0
var alive := true
var selected := false
var ring: Node3D
var last_damaged := -100.0
var last_attacker = null
var bar_height := 2.0


static func valid(e) -> bool:
	return e != null and is_instance_valid(e) and e.alive


func is_building() -> bool:
	return false


func edge_distance(p: Vector3) -> float:
	return maxf(0.0, Vector2(p.x - position.x, p.z - position.z).length() - radius)


func approach_point(_from: Vector3) -> Vector3:
	return position


func take_damage(amount: float, attacker) -> void:
	if not alive:
		return
	hp -= amount
	last_damaged = main.time
	if valid(attacker):
		last_attacker = attacker
	_on_damaged(attacker)
	if hp <= 0.0:
		hp = 0.0
		alive = false
		main.on_entity_died(self, attacker)


func _on_damaged(_attacker) -> void:
	pass


func set_selected(v: bool) -> void:
	selected = v
	if ring:
		ring.visible = v
