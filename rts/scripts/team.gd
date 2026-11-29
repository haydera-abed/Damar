class_name Team
extends RefCounted
## حالة كل فريق: المال، الطاقة، طوابير الإنتاج، والإحصاءات.

var id := 0
var money := Data.START_MONEY
var power_made := 0
var power_used := 0
var counts := {}                 # نوع المبنى -> العدد
var build_kind := ""             # المبنى قيد التجهيز
var build_progress := 0.0
var build_ready := false
var queues := {"hq": [], "barracks": [], "factory": []}
var progress := {"hq": 0.0, "barracks": 0.0, "factory": 0.0}
var income_mult := 1.0
var prod_mult := 1.0

# إحصاءات نهاية المباراة
var harvested := 0.0
var units_built := 0
var units_lost := 0
var kills := 0
var buildings_lost := 0


func _init(team_id: int) -> void:
	id = team_id


func low_power() -> bool:
	return power_used > power_made


func count(kind: String) -> int:
	return counts.get(kind, 0)


func has_all(reqs: Array) -> bool:
	for r in reqs:
		if count(r) <= 0:
			return false
	return true


func add_building(kind: String) -> void:
	counts[kind] = count(kind) + 1
	_power(Data.BUILDINGS[kind].power, 1)


func remove_building(kind: String) -> void:
	counts[kind] = maxi(0, count(kind) - 1)
	_power(Data.BUILDINGS[kind].power, -1)


## dir = 1 عند الإضافة و -1 عند الإزالة
func _power(p: int, dir: int) -> void:
	if p >= 0:
		power_made = maxi(0, power_made + p * dir)
	else:
		power_used = maxi(0, power_used - p * dir)


func building_count() -> int:
	var n := 0
	for k in counts:
		n += counts[k]
	return n
