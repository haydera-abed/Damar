class_name Building
extends Entity
## مبنى ثابت: يشغل خلايا على الشبكة، قد ينتج وحدات أو يدافع بسلاح.

var size := Vector2i(2, 2)
var origin := Vector2i.ZERO
var rise := 0.0
var model: Dictionary
var turret: Node3D
var weapon: Dictionary = {}
var cooldown := 0.0
var target = null
var scan_t := 0.0
var rally := Vector3.ZERO
var seen := false   # هل رآه اللاعب (لضباب الحرب)


func setup(m: Node, t: int, k: String, o: Vector2i) -> void:
	main = m
	team = t
	kind = k
	data = Data.BUILDINGS[k]
	origin = o
	size = data.size
	max_hp = data.hp
	hp = max_hp
	armor = Data.ARMOR_BUILDING
	sight = data.sight
	radius = maxf(size.x, size.y) * Data.CELL * 0.5
	if data.has("weapon"):
		weapon = Data.WEAPONS[data.weapon]
	position = Vector3((o.x + size.x * 0.5) * Data.CELL, 0, (o.y + size.y * 0.5) * Data.CELL)
	rally = dock_point() + Vector3(randf_range(-2, 2), 0, 3.0)
	model = Models.building_model(k, size, Data.TEAM_COLORS[t])
	add_child(model.root)
	turret = model.turret
	bar_height = data.height + 1.0
	ring = Models.rect_ring(size.x * Data.CELL + 0.4, size.y * Data.CELL + 0.4)
	ring.visible = false
	add_child(ring)
	model.root.scale.y = 0.02


func is_building() -> bool:
	return true


func rect() -> Rect2:
	return Rect2(origin.x * Data.CELL, origin.y * Data.CELL, size.x * Data.CELL, size.y * Data.CELL)


func edge_distance(p: Vector3) -> float:
	var r := rect()
	var cx := clampf(p.x, r.position.x, r.end.x)
	var cz := clampf(p.z, r.position.y, r.end.y)
	return Vector2(p.x - cx, p.z - cz).length()


func approach_point(p: Vector3) -> Vector3:
	var r := rect().grow(1.2)
	return Vector3(clampf(p.x, r.position.x, r.end.x), 0, clampf(p.z, r.position.y, r.end.y))


func contains(p: Vector3) -> bool:
	return rect().has_point(Vector2(p.x, p.z))


## نقطة خروج الوحدات وتفريغ الحاصدات (أمام المبنى)
func dock_point() -> Vector3:
	return position + Vector3(0, 0, size.y * Data.CELL * 0.5 + 1.6)


func is_producer() -> bool:
	return kind in ["hq", "barracks", "factory"]


func tick(delta: float) -> void:
	if rise < 1.0:
		rise = minf(1.0, rise + delta / 1.3)
		model.root.scale.y = maxf(0.02, ease(rise, 0.5))
	if model.spinner:
		model.spinner.rotate_y(delta * 1.1)
	if model.glow:
		var low: bool = main.teams[team].low_power()
		model.glow.visible = not low or fmod(main.time, 1.0) < 0.5
	if weapon.is_empty() or rise < 1.0:
		return
	if cooldown > 0.0:
		cooldown -= delta * (0.5 if main.teams[team].low_power() else 1.0)
	scan_t -= delta
	var rng: float = weapon.range
	if not Entity.valid(target) or target.edge_distance(position) > rng:
		target = null
		if scan_t <= 0.0:
			scan_t = 0.35
			target = main.find_enemy(position, team, rng)
	if target == null:
		turret.rotation.y += delta * 0.3
		return
	var to: Vector3 = target.position - position
	var want := atan2(to.x, to.z)
	turret.rotation.y = lerp_angle(turret.rotation.y, want, minf(1.0, delta * 5.0))
	if cooldown <= 0.0 and absf(wrapf(turret.rotation.y - want, -PI, PI)) < 0.15:
		cooldown = weapon.cooldown
		var muzzle: Vector3 = turret.global_transform * (model.muzzle as Vector3)
		var dmg: float = weapon.damage * weapon.mult[target.armor]
		main.fx.shot(muzzle, target.position + Vector3(0, 1.0, 0), weapon.fx, target, dmg, self)
