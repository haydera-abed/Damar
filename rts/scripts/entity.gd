class_name Entity
extends Node3D
## الأساس المشترك للوحدات والمباني: الفريق، الصحة، الدرع، الرؤية، والخبرة.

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
var xp := 0.0
var rank := 0
var reveal_until := -100.0
## اللعب الجماعي: رقم الكيان الموحد بين الأجهزة، وقيم مستلمة من المضيف (عند العميل)
var nid := 0
var net_tyaw := 0.0
var net_firing := false
var net_occ := 0


## خفيّ عن الأعداء (وحدات التخفي والألغام) ما لم يُطلق النار مؤخراً
func stealthed() -> bool:
	return data.get("stealth", false) and main != null and main.time > reveal_until


static func valid(e) -> bool:
	return e != null and is_instance_valid(e) and e.alive


func is_building() -> bool:
	return false


func is_air() -> bool:
	return armor == Data.ARMOR_AIR


func cost() -> float:
	return float(data.cost)


## هل يستطيع هذا السلاح إصابتي؟
func hittable_by(weapon: Dictionary) -> bool:
	return weapon.mult[armor] > 0.0


func edge_distance(p: Vector3) -> float:
	return maxf(0.0, Vector2(p.x - position.x, p.z - position.z).length() - radius)


func approach_point(_from: Vector3) -> Vector3:
	return position


func aim_point() -> Vector3:
	return position + Vector3(0, 1.0, 0)


func take_damage(amount: float, attacker) -> void:
	if not alive:
		return
	if team >= 0 and main and team < main.teams.size() and main.teams[team].stance_on("defense"):
		amount *= 0.8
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


func gain_xp(v: float) -> void:
	xp += v
	var r := 0
	for i in Data.RANK_XP.size():
		if xp >= Data.RANK_XP[i] * maxf(cost(), 200.0):
			r = i
	if r > rank:
		rank = r
		max_hp *= 1.1
		hp = minf(max_hp, hp + max_hp * 0.3)
		main.on_rank_up(self)


func damage_mult() -> float:
	var m: float = Data.RANK_DAMAGE[rank]
	if team >= 0 and main and team < main.teams.size():
		m *= main.teams[team].weapon_mult_for(self)
	return m


func set_selected(v: bool) -> void:
	selected = v
	if ring:
		ring.visible = v


## عدد الجنود بالداخل (عند العميل يأتي من المضيف)
func occ_count() -> int:
	if main and main.net_client:
		return net_occ
	var occ = get("occupants")
	return occ.size() if occ is Array else 0
