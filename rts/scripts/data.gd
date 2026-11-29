class_name Data
extends RefCounted
## كل أرقام التوازن في مكان واحد: الوحدات، المباني، الأسلحة.

const CELL := 2.0
const MAP_W := 96
const MAP_H := 96
const BUILD_RADIUS := 14.0        # أقصى بعد (متر) لمبنى جديد عن مبانيك
const HARVEST_CAP := 300.0        # حمولة الحاصدة
const HARVEST_RATE := 25.0        # كل نصف ثانية
const START_MONEY := 2500.0

const TEAM_COLORS := [Color(0.18, 0.48, 1.0), Color(0.92, 0.2, 0.14)]
const TEAM_NAMES := ["جبهة الصقر", "تحالف العقرب"]

const ARMOR_LIGHT := 0
const ARMOR_HEAVY := 1
const ARMOR_BUILDING := 2

## mult = مضاعف الضرر حسب الدرع [خفيف، ثقيل، مبنى]
const WEAPONS := {
	"rifle": {"damage": 9.0, "range": 9.0, "cooldown": 0.7, "mult": [1.0, 0.25, 0.3], "fx": "bullet"},
	"rocket": {"damage": 55.0, "range": 11.0, "cooldown": 2.2, "mult": [0.3, 1.0, 0.75], "fx": "rocket"},
	"mg": {"damage": 7.0, "range": 10.0, "cooldown": 0.3, "mult": [1.0, 0.2, 0.15], "fx": "bullet"},
	"cannon": {"damage": 58.0, "range": 12.0, "cooldown": 1.7, "mult": [0.45, 1.0, 0.9], "fx": "shell"},
	"turret": {"damage": 48.0, "range": 15.0, "cooldown": 1.3, "mult": [0.8, 1.0, 0.6], "fx": "shell"},
}

const UNITS := {
	"rifle": {"name": "جندي مشاة", "cost": 100, "time": 4.0, "hp": 110.0, "armor": 0, "speed": 4.2,
		"sight": 14.0, "radius": 0.5, "weapon": "rifle", "producer": "barracks", "requires": []},
	"rocket": {"name": "قاذف صواريخ", "cost": 250, "time": 6.0, "hp": 95.0, "armor": 0, "speed": 3.8,
		"sight": 14.0, "radius": 0.5, "weapon": "rocket", "producer": "barracks", "requires": []},
	"jeep": {"name": "عربة استطلاع", "cost": 400, "time": 7.0, "hp": 260.0, "armor": 1, "speed": 9.5,
		"sight": 20.0, "radius": 1.1, "weapon": "mg", "producer": "factory", "requires": []},
	"tank": {"name": "دبابة قتال", "cost": 800, "time": 11.0, "hp": 640.0, "armor": 1, "speed": 5.6,
		"sight": 15.0, "radius": 1.4, "weapon": "cannon", "producer": "factory", "requires": []},
	"harvester": {"name": "حاصدة موارد", "cost": 800, "time": 12.0, "hp": 900.0, "armor": 1, "speed": 4.6,
		"sight": 10.0, "radius": 1.5, "weapon": "", "producer": "hq", "requires": ["refinery"]},
}

const BUILDINGS := {
	"hq": {"name": "مركز القيادة", "cost": 0, "time": 0.0, "hp": 3000.0, "size": Vector2i(4, 4),
		"power": 20, "sight": 18.0, "requires": [], "height": 5.6},
	"power": {"name": "محطة طاقة", "cost": 300, "time": 6.0, "hp": 700.0, "size": Vector2i(3, 3),
		"power": 100, "sight": 9.0, "requires": [], "height": 3.8},
	"refinery": {"name": "مصفاة", "cost": 1400, "time": 12.0, "hp": 1200.0, "size": Vector2i(4, 3),
		"power": -30, "sight": 10.0, "requires": ["power"], "height": 4.2},
	"barracks": {"name": "ثكنة", "cost": 400, "time": 7.0, "hp": 900.0, "size": Vector2i(3, 3),
		"power": -20, "sight": 10.0, "requires": ["power"], "height": 3.2},
	"factory": {"name": "مصنع المركبات", "cost": 1600, "time": 14.0, "hp": 1600.0, "size": Vector2i(4, 4),
		"power": -40, "sight": 10.0, "requires": ["refinery", "barracks"], "height": 4.6},
	"turret": {"name": "برج دفاع", "cost": 600, "time": 8.0, "hp": 800.0, "size": Vector2i(2, 2),
		"power": -25, "sight": 16.0, "requires": ["barracks"], "height": 2.4, "weapon": "turret"},
}

const BUILD_MENU := ["power", "refinery", "barracks", "factory", "turret"]
const UNIT_MENU := ["rifle", "rocket", "jeep", "tank", "harvester"]

const DIFFICULTY_NAMES := ["سهل", "متوسط", "صعب"]


static func req_names(reqs: Array) -> String:
	var out: PackedStringArray = []
	for r in reqs:
		out.append(BUILDINGS[r].name)
	return "، ".join(out)
