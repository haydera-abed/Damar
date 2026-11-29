class_name Data
extends RefCounted
## كل أرقام التوازن في مكان واحد: الوحدات، المباني، الأسلحة، قدرات القائد.

const CELL := 2.0
const MAP_W := 96
const MAP_H := 96
const BUILD_RADIUS := 16.0        # أقصى بعد (متر) لمبنى جديد عن مبانيك المكتملة
const HARVEST_CAP := 300.0
const HARVEST_RATE := 25.0
const START_MONEY := 3000.0
const AIR_HEIGHT := 9.0

const TEAM_COLORS := [Color(0.2, 0.5, 1.0), Color(0.92, 0.22, 0.15)]
const TEAM_NAMES := ["جبهة الصقر", "تحالف العقرب"]

const ARMOR_LIGHT := 0
const ARMOR_HEAVY := 1
const ARMOR_BUILDING := 2
const ARMOR_AIR := 3

## mult = مضاعف الضرر حسب الدرع [خفيف، ثقيل، مبنى، جوي] — صفر يعني لا يستطيع إصابته
const WEAPONS := {
	"rifle": {"damage": 9.0, "range": 9.0, "cooldown": 0.7, "mult": [1.0, 0.25, 0.3, 0.35], "fx": "bullet"},
	"rocket": {"damage": 55.0, "range": 11.0, "cooldown": 2.2, "mult": [0.3, 1.0, 0.75, 1.0], "fx": "rocket"},
	"mg": {"damage": 7.0, "range": 10.0, "cooldown": 0.3, "mult": [1.0, 0.2, 0.15, 0.8], "fx": "bullet"},
	"cannon": {"damage": 58.0, "range": 12.0, "cooldown": 1.7, "mult": [0.45, 1.0, 0.9, 0.0], "fx": "shell"},
	"turret": {"damage": 50.0, "range": 15.0, "cooldown": 1.3, "mult": [0.8, 1.0, 0.6, 0.0], "fx": "shell"},
	"flak": {"damage": 26.0, "range": 18.0, "cooldown": 0.45, "mult": [0.0, 0.0, 0.0, 1.0], "fx": "flak"},
	"heli": {"damage": 40.0, "range": 13.0, "cooldown": 1.1, "mult": [0.7, 1.0, 0.8, 0.0], "fx": "rocket"},
}

## الرتب: خبرة لازمة (مضاعف لتكلفة الوحدة) ومكافأة الضرر
const RANK_XP := [0.0, 1.0, 2.5, 5.0]
const RANK_DAMAGE := [1.0, 1.15, 1.3, 1.5]

const UNITS := {
	"rifle": {"name": "جندي مشاة", "cost": 100, "time": 4.0, "hp": 110.0, "armor": 0, "speed": 4.2,
		"sight": 14.0, "radius": 0.5, "weapon": "rifle", "producer": "barracks", "requires": []},
	"rocket": {"name": "قاذف صواريخ", "cost": 250, "time": 6.0, "hp": 95.0, "armor": 0, "speed": 3.8,
		"sight": 14.0, "radius": 0.5, "weapon": "rocket", "producer": "barracks", "requires": []},
	"dozer": {"name": "جرافة البناء", "cost": 700, "time": 9.0, "hp": 520.0, "armor": 1, "speed": 5.2,
		"sight": 10.0, "radius": 1.3, "weapon": "", "producer": "hq", "requires": []},
	"harvester": {"name": "شاحنة الإمداد", "cost": 800, "time": 11.0, "hp": 800.0, "armor": 1, "speed": 5.5,
		"sight": 10.0, "radius": 1.4, "weapon": "", "producer": "hq", "requires": ["refinery"]},
	"jeep": {"name": "عربة استطلاع", "cost": 450, "time": 7.0, "hp": 280.0, "armor": 1, "speed": 10.0,
		"sight": 20.0, "radius": 1.1, "weapon": "mg", "producer": "factory", "requires": []},
	"tank": {"name": "دبابة قتال", "cost": 850, "time": 11.0, "hp": 680.0, "armor": 1, "speed": 5.6,
		"sight": 15.0, "radius": 1.5, "weapon": "cannon", "producer": "factory", "requires": []},
	"heli": {"name": "مروحية هجومية", "cost": 1300, "time": 14.0, "hp": 420.0, "armor": 3, "speed": 11.0,
		"sight": 18.0, "radius": 1.6, "weapon": "heli", "producer": "airfield", "requires": [], "air": true},
}

const BUILDINGS := {
	"hq": {"name": "مركز القيادة", "cost": 0, "time": 0.0, "hp": 3500.0, "size": Vector2i(4, 4),
		"power": 20, "sight": 18.0, "requires": [], "height": 6.0},
	"power": {"name": "محطة طاقة", "cost": 400, "time": 7.0, "hp": 700.0, "size": Vector2i(3, 3),
		"power": 100, "sight": 9.0, "requires": [], "height": 4.0},
	"refinery": {"name": "مركز الإمداد", "cost": 1400, "time": 12.0, "hp": 1300.0, "size": Vector2i(4, 3),
		"power": -30, "sight": 10.0, "requires": ["power"], "height": 4.4},
	"barracks": {"name": "ثكنة", "cost": 500, "time": 8.0, "hp": 950.0, "size": Vector2i(3, 3),
		"power": -20, "sight": 10.0, "requires": ["power"], "height": 3.4},
	"factory": {"name": "مصنع المركبات", "cost": 1800, "time": 14.0, "hp": 1700.0, "size": Vector2i(4, 4),
		"power": -40, "sight": 10.0, "requires": ["refinery", "barracks"], "height": 4.8},
	"airfield": {"name": "مهبط الطائرات", "cost": 1600, "time": 14.0, "hp": 1400.0, "size": Vector2i(4, 4),
		"power": -40, "sight": 12.0, "requires": ["factory"], "height": 3.0},
	"turret": {"name": "برج مدفعي", "cost": 700, "time": 9.0, "hp": 850.0, "size": Vector2i(2, 2),
		"power": -25, "sight": 16.0, "requires": ["barracks"], "height": 2.6, "weapon": "turret"},
	"aa": {"name": "برج دفاع جوي", "cost": 650, "time": 8.0, "hp": 700.0, "size": Vector2i(2, 2),
		"power": -25, "sight": 20.0, "requires": ["barracks"], "height": 2.8, "weapon": "flak"},
	"silo": {"name": "منصة الصواريخ", "cost": 4500, "time": 30.0, "hp": 2200.0, "size": Vector2i(4, 4),
		"power": -100, "sight": 10.0, "requires": ["factory", "airfield"], "height": 3.0, "charge": 240.0},
}

const BUILD_MENU := ["power", "refinery", "barracks", "factory", "airfield", "turret", "aa", "silo"]
const PRODUCES := {
	"hq": ["dozer", "harvester"],
	"barracks": ["rifle", "rocket"],
	"factory": ["jeep", "tank"],
	"airfield": ["heli"],
}

## قدرات القائد: تُفتح بالرتبة (نقاط من تدمير العدو) ولها زمن إعادة شحن
const POWERS := {
	"supply": {"name": "إنزال إمدادات", "rank": 1, "cooldown": 150.0, "target": false},
	"artillery": {"name": "قصف مدفعي", "rank": 2, "cooldown": 150.0, "target": true},
	"airstrike": {"name": "ضربة جوية", "rank": 3, "cooldown": 200.0, "target": true},
}
const POWER_ORDER := ["supply", "artillery", "airstrike"]
const COMMANDER_RANK_PTS := [0.0, 0.0, 4000.0, 11000.0]

const DIFFICULTY_NAMES := ["سهل", "متوسط", "صعب"]


static func info(kind: String) -> Dictionary:
	return UNITS[kind] if UNITS.has(kind) else BUILDINGS[kind]


static func req_names(reqs: Array) -> String:
	var out: PackedStringArray = []
	for r in reqs:
		out.append(BUILDINGS[r].name)
	return "، ".join(out)
