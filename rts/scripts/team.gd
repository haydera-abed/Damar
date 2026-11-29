class_name Team
extends RefCounted
## حالة كل فريق: المال، الطاقة، رتبة القائد وقدراته، والإحصاءات.

var id := 0
var faction := 0
var alliance := 0
var defeated := false
var money := Data.START_MONEY
var power_made := 0
var power_used := 0
var counts := {}                 # المباني المكتملة: النوع -> العدد
var income_mult := 1.0
var prod_mult := 1.0
var cmd_points := 0.0            # قيمة ما دمّره الفريق
var power_ready := {}            # القدرة -> الوقت الذي تصبح فيه جاهزة

var harvested := 0.0
var units_built := 0
var units_lost := 0
var kills := 0
var buildings_lost := 0


func _init(team_id: int) -> void:
	id = team_id
	for k in Data.POWERS:
		power_ready[k] = 0.0


func low_power() -> bool:
	return power_used > power_made


func count(kind: String) -> int:
	return counts.get(kind, 0)


func has_all(reqs: Array) -> bool:
	for r in reqs:
		if count(r) <= 0:
			return false
	return true


func powers() -> Array:
	return Data.FACTIONS[faction].powers


func produces(producer: String) -> Array:
	return Data.FACTIONS[faction].produces.get(producer, [])


func build_menu() -> Array:
	return Data.FACTIONS[faction].build


func _bpower(kind: String) -> int:
	var p: int = Data.BUILDINGS[kind].power
	return p if p >= 0 else int(round(p * Data.FACTIONS[faction].power_mult))


func add_building(kind: String) -> void:
	counts[kind] = count(kind) + 1
	_power(_bpower(kind), 1)


func remove_building(kind: String) -> void:
	counts[kind] = maxi(0, count(kind) - 1)
	_power(_bpower(kind), -1)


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


func rank() -> int:
	var r := 1
	for i in range(1, Data.COMMANDER_RANK_PTS.size()):
		if cmd_points >= Data.COMMANDER_RANK_PTS[i]:
			r = i
	return r


func power_available(k: String, now: float) -> bool:
	return rank() >= Data.POWERS[k].rank and now >= power_ready[k]
