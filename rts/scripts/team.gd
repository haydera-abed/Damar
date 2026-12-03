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
var upgrades := {}               # الترقيات المكتملة

var harvested := 0.0
var units_built := 0
var units_lost := 0
var kills := 0
var buildings_lost := 0


func _init(team_id: int) -> void:
	id = team_id
	for k in Data.POWERS:
		power_ready[k] = 0.0


func has_up(k: String) -> bool:
	return upgrades.has(k)


## مضاعف صحة الوحدة حسب الترقيات
func hp_mult_for(e) -> float:
	var tr: Dictionary = Data.FACTIONS[faction].get("traits", {})
	if e.is_building():
		# الدفاعات المسلحة أقل صحة (توازن مع المركبات)، والمخبأ والجدار كما هما
		var dm: float = tr.get("def_hp", 1.0) * (0.65 if e.data.has("weapon") else 1.0) if e.data.has("def") else 1.0
		return (1.3 if has_up("fortify") else 1.0) * dm
	if e.air:
		return tr.get("air_hp", 1.0)
	if e.is_vehicle:
		return (1.25 if has_up("composite") else 1.0) * tr.get("veh_hp", 1.0) * tr.get("ground_veh_hp", 1.0)
	return (1.2 if has_up("body_armor") else 1.0) * tr.get("inf_hp", 1.0)


func ftrait(k: String, def := 1.0) -> float:
	return Data.FACTIONS[faction].get("traits", {}).get(k, def)


## مضاعف ضرر السلاح حسب الترقيات (وميزة الجيش)
func weapon_mult_for(e) -> float:
	if e.weapon.is_empty():
		return 1.0
	return _weapon_up(e) * ftrait("dmg_mult") * (ftrait("air_dmg") if e is Unit and e.air else 1.0)


func _weapon_up(e) -> float:
	var m := 1.0
	var fx: String = e.weapon.fx
	if not e.is_building() and e.air and has_up("air_missiles"):
		m *= 1.25
	if fx in ["rocket", "salvo"] and has_up("ap_rockets"):
		m *= 1.25
	if fx in ["bullet", "shell", "snipe", "flak"] and has_up("ap_rounds"):
		m *= 1.2
	if stance_on("attack"):
		m *= 1.2
	return m


func low_power() -> bool:
	return power_used > power_made


func count(kind: String) -> int:
	return counts.get(kind, 0)


func has_all(reqs: Array) -> bool:
	for r in reqs:
		if count(r) <= 0:
			return false
	return true


## شبكة الأنفاق: الوحدات بداخلها مشتركة بين كل المداخل
var tunnel_pool: Array = []
const TUNNEL_CAP := 10


## وضعية مركز الاستراتيجية (فعّالة فقط إن كان المركز مكتملاً)
var stance := "attack"


func stance_on(k: String) -> bool:
	return stance == k and count("strategy") > 0


## القدرات المختارة بنقاط الجنرال
var chosen: Array = ["supply"]


func powers() -> Array:
	return chosen


## نقاط الجنرال: نقطة لكل رتبة، ونقطة إضافية عند الرتبة الأعلى
func points_total() -> int:
	var r := rank()
	return r + (1 if r >= 3 else 0)


func points_left() -> int:
	return points_total() - chosen.size()


func can_choose(k: String) -> bool:
	return not k in chosen and points_left() > 0 and rank() >= Data.POWERS[k].rank


func choose(k: String) -> bool:
	if not can_choose(k):
		return false
	chosen.append(k)
	return true


## اختيار تلقائي (للكمبيوتر): قدرات الجيش المميزة أولاً
func auto_choose() -> void:
	while points_left() > 0:
		var pick := ""
		for k in Data.FACTIONS[faction].powers:
			if can_choose(k):
				pick = k
				break
		if pick == "":
			var opts: Array = Data.POWERS.keys().filter(func(x) -> bool: return can_choose(x))
			if opts.is_empty():
				return
			pick = opts[randi() % opts.size()]
		chosen.append(pick)


func produces(producer: String) -> Array:
	return Data.FACTIONS[faction].produces.get(producer, [])


func build_menu() -> Array:
	return Data.FACTIONS[faction].build


func _bpower(kind: String) -> int:
	var p: int = Data.BUILDINGS[kind].power
	if kind == "power" and has_up("control_rods"):
		p = int(p * 1.6)
	return p if p >= 0 else int(round(p * Data.FACTIONS[faction].power_mult * ftrait("power_hungry")))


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
