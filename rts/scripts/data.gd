class_name Data
extends RefCounted
## كل أرقام التوازن في مكان واحد: الوحدات، المباني، الأسلحة، قدرات القائد.

const CELL := 2.0
## مقاس الخريطة بالخلايا (يتغير حسب الخريطة المختارة)
static var MAP_W := 96
static var MAP_H := 96
const BUILD_RADIUS := 16.0        # أقصى بعد (متر) لمبنى جديد عن مبانيك المكتملة
const HARVEST_CAP := 300.0
const HARVEST_RATE := 25.0
const START_MONEY := 3000.0
const AIR_HEIGHT := 9.0

const TEAM_COLORS := [Color(0.2, 0.5, 1.0), Color(0.92, 0.22, 0.15), Color(0.25, 0.8, 0.3), Color(0.95, 0.78, 0.15)]
const TEAM_LABELS := ["أنت", "الخصم الأحمر", "الخصم الأخضر", "الخصم الأصفر"]
const COLOR_NAMES := ["الأزرق", "الأحمر", "الأخضر", "الأصفر"]

const ARMOR_LIGHT := 0
const ARMOR_HEAVY := 1
const ARMOR_BUILDING := 2
const ARMOR_AIR := 3

## mult = مضاعف الضرر حسب الدرع [خفيف، ثقيل، مبنى، جوي] — صفر يعني لا يستطيع إصابته
const WEAPONS := {
	"rifle": {"damage": 9.0, "range": 9.0, "cooldown": 0.7, "mult": [1.0, 0.25, 0.3, 0.35], "fx": "bullet"},
	"rocket": {"damage": 55.0, "range": 11.0, "cooldown": 2.2, "mult": [0.3, 1.0, 0.75, 1.0], "fx": "rocket"},
	"mg": {"damage": 7.0, "range": 10.0, "cooldown": 0.3, "mult": [1.0, 0.2, 0.15, 0.8], "fx": "bullet"},
	"cannon105": {"damage": 64.0, "range": 13.0, "cooldown": 1.8, "mult": [0.45, 1.0, 1.35, 0.0], "fx": "shell"},
	"cannon": {"damage": 58.0, "range": 12.0, "cooldown": 1.7, "mult": [0.45, 1.0, 1.35, 0.0], "fx": "shell"},
	"turret": {"damage": 80.0, "range": 20.0, "cooldown": 1.5, "mult": [0.6, 1.0, 0.75, 0.0], "fx": "shell"},
	"flak": {"damage": 34.0, "range": 18.0, "cooldown": 0.45, "mult": [0.0, 0.0, 0.0, 1.0], "fx": "flak"},
	"sam": {"damage": 75.0, "range": 26.0, "cooldown": 1.1, "mult": [0.0, 0.0, 0.0, 1.0], "fx": "rocket"},
	"heli": {"damage": 40.0, "range": 13.0, "cooldown": 1.1, "mult": [0.7, 1.0, 0.8, 0.0], "fx": "rocket"},
	# الفيلق الحديدي
	"twin_cannon": {"damage": 70.0, "range": 13.0, "cooldown": 2.0, "mult": [0.5, 1.0, 1.35, 0.0], "fx": "shell", "shots": 2},
	"howitzer": {"damage": 120.0, "range": 30.0, "min_range": 8.0, "cooldown": 4.5, "mult": [1.0, 0.7, 1.0, 0.0],
		"fx": "artillery", "splash": 4.0},
	"salvo": {"damage": 34.0, "range": 25.0, "min_range": 6.0, "cooldown": 7.0, "mult": [1.0, 0.6, 0.9, 0.0],
		"fx": "salvo", "salvo": 8, "splash": 3.0},
	"flak_mobile": {"damage": 20.0, "range": 18.0, "cooldown": 0.4, "mult": [0.35, 0.1, 0.1, 1.0], "fx": "flak"},
	# كتائب الصحراء
	"hmg": {"damage": 10.0, "range": 11.0, "cooldown": 0.25, "mult": [1.0, 0.3, 0.25, 0.8], "fx": "bullet"},
	"buggy_rockets": {"damage": 32.0, "range": 14.0, "cooldown": 2.0, "mult": [0.5, 1.0, 0.8, 0.6], "fx": "salvo",
		"salvo": 3, "splash": 1.5},
	"light_cannon": {"damage": 40.0, "range": 11.0, "cooldown": 1.5, "mult": [0.5, 1.0, 1.25, 0.0], "fx": "shell"},
	# سرب العقاب
	"sniper": {"damage": 75.0, "range": 19.0, "cooldown": 2.6, "mult": [1.0, 0.05, 0.05, 0.0], "fx": "snipe"},
	"drone_missile": {"damage": 48.0, "range": 14.0, "cooldown": 2.6, "mult": [0.6, 1.0, 0.7, 0.0], "fx": "rocket"},
	"gunship_guns": {"damage": 13.0, "range": 13.0, "cooldown": 0.22, "mult": [1.0, 0.45, 0.4, 0.0], "fx": "bullet", "shots": 2},
	# درع البرق
	"arc": {"damage": 34.0, "range": 7.5, "cooldown": 1.2, "mult": [1.0, 0.75, 0.5, 0.0], "fx": "arc"},
	"laser": {"damage": 34.0, "range": 13.0, "cooldown": 0.9, "mult": [0.8, 1.0, 1.15, 0.0], "fx": "laser"},
	"guided": {"damage": 62.0, "range": 22.0, "cooldown": 3.4, "mult": [0.25, 1.0, 0.6, 1.0], "fx": "rocket", "shots": 2},
	# الحرس الجبلي
	"mortar": {"damage": 48.0, "range": 22.0, "min_range": 6.0, "cooldown": 4.0, "mult": [1.0, 0.4, 0.8, 0.0],
		"fx": "artillery", "splash": 3.0},
	"flame": {"damage": 19.0, "range": 6.5, "cooldown": 0.35, "mult": [1.0, 0.35, 1.2, 0.0], "fx": "flame"},
	"jet_missiles": {"damage": 85.0, "range": 16.0, "cooldown": 0.35, "mult": [0.6, 1.0, 0.8, 1.0], "fx": "rocket"},
	"bomb_bay": {"damage": 380.0, "range": 6.0, "cooldown": 0.45, "mult": [1.0, 1.0, 1.2, 0.0], "fx": "bomb", "splash": 6.0},
	"gatling": {"damage": 13.0, "range": 18.0, "cooldown": 0.1, "mult": [1.0, 0.25, 0.25, 1.0], "fx": "bullet"},
	# أسلحة الوحدات والمباني الخاصة بكل جيش
	"flame_cannon": {"damage": 34.0, "range": 8.0, "cooldown": 0.3, "mult": [1.4, 0.5, 1.4, 0.0], "fx": "flame"},
	"kamikaze": {"damage": 0.0, "range": 1.2, "cooldown": 1.0, "mult": [1.0, 1.0, 1.0, 0.0], "fx": "bullet"},
	"tesla_arc": {"damage": 72.0, "range": 12.0, "cooldown": 1.2, "mult": [1.5, 0.7, 0.8, 0.0], "fx": "arc"},
	"tesla_aa": {"damage": 30.0, "range": 18.0, "cooldown": 0.5, "mult": [0.3, 0.1, 0.1, 1.0], "fx": "arc"},
	"tesla_small": {"damage": 40.0, "range": 9.0, "cooldown": 1.0, "mult": [1.4, 0.9, 0.7, 0.0], "fx": "arc"},
	"fire_base_gun": {"damage": 95.0, "range": 32.0, "min_range": 9.0, "cooldown": 3.4, "mult": [1.0, 0.6, 0.9, 0.0],
		"fx": "shell", "splash": 3.2, "arc": 9.0},
	# دفاعات خاصة بكل جيش
	"patriot": {"damage": 62.0, "range": 26.0, "cooldown": 1.3, "mult": [0.35, 0.6, 0.5, 1.0], "fx": "rocket"},
	"fortress": {"damage": 75.0, "range": 21.0, "cooldown": 1.9, "mult": [0.5, 1.0, 0.9, 0.0], "fx": "shell"},
	"stinger": {"damage": 40.0, "range": 22.0, "cooldown": 0.9, "mult": [0.25, 0.6, 0.5, 1.0], "fx": "rocket"},
	"hidden_gun": {"damage": 75.0, "range": 18.0, "cooldown": 1.6, "mult": [0.5, 1.0, 0.7, 0.0], "fx": "shell"},
	"tower_sniper": {"damage": 115.0, "range": 26.0, "cooldown": 1.7, "mult": [1.6, 0.1, 0.05, 0.0], "fx": "snipe"},
	"atgm": {"damage": 62.0, "range": 20.0, "cooldown": 2.6, "mult": [0.25, 1.15, 0.7, 0.0], "fx": "rocket"},
	"tow": {"damage": 66.0, "range": 24.0, "cooldown": 2.3, "mult": [0.3, 1.1, 0.7, 0.0], "fx": "rocket"},
	"laser_def": {"damage": 38.0, "range": 20.0, "cooldown": 0.7, "mult": [0.6, 0.85, 0.7, 0.9], "fx": "laser"},
	"flak_def": {"damage": 30.0, "range": 24.0, "cooldown": 0.32, "mult": [0.0, 0.0, 0.0, 1.0], "fx": "flak"},
	"flame_def": {"damage": 30.0, "range": 10.0, "cooldown": 0.25, "mult": [1.5, 0.3, 1.0, 0.0], "fx": "flame"},
	# أسلحة الأبطال
	"commando": {"damage": 55.0, "range": 15.0, "cooldown": 0.45, "mult": [1.8, 0.15, 0.05, 0.0], "fx": "snipe"},
	"hunter": {"damage": 120.0, "range": 22.0, "cooldown": 2.0, "mult": [1.5, 0.35, 0.05, 0.0], "fx": "snipe"},
	"mega_cannon": {"damage": 150.0, "range": 15.0, "cooldown": 1.8, "mult": [0.6, 1.0, 1.35, 0.0], "fx": "shell", "shots": 2},
	"storm_laser": {"damage": 85.0, "range": 16.0, "cooldown": 0.7, "mult": [0.9, 1.0, 0.9, 0.0], "fx": "laser"},
	"td_gun": {"damage": 115.0, "range": 16.0, "cooldown": 2.6, "mult": [0.3, 1.0, 1.0, 0.0], "fx": "shell"},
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
		"sight": 20.0, "radius": 1.1, "weapon": "mg", "producer": "factory", "requires": [], "detector": 14.0},
	# وحدات خاصة بكل جيش
	"ambulance": {"name": "عربة إسعاف ميداني", "cost": 600, "time": 8.0, "hp": 450.0, "armor": 1, "speed": 9.0,
		"sight": 14.0, "radius": 1.2, "weapon": "", "producer": "factory", "requires": [],
		"model": "apc", "scale": 0.9, "heal_inf": 14.0},
	"flame_tank": {"name": "دبابة اللهب", "cost": 900, "time": 11.0, "hp": 900.0, "armor": 1, "speed": 4.6,
		"sight": 12.0, "radius": 1.6, "weapon": "flame_cannon", "producer": "factory", "requires": [],
		"model": "tank", "scale": 1.05},
	"bomb_truck": {"name": "شاحنة مفخخة", "cost": 700, "time": 8.0, "hp": 380.0, "armor": 1, "speed": 9.5,
		"sight": 14.0, "radius": 1.2, "weapon": "kamikaze", "producer": "factory", "requires": [],
		"model": "technical", "kamikaze": true},
	"stealth_drone": {"name": "مسيّرة شبح", "cost": 700, "time": 8.0, "hp": 200.0, "armor": 3, "speed": 15.0,
		"sight": 24.0, "radius": 1.2, "weapon": "drone_missile", "producer": "airfield", "requires": [], "air": true,
		"model": "drone", "scale": 1.1, "stealth": true, "detector": 18.0},
	"tesla_tank": {"name": "دبابة الصواعق", "cost": 850, "time": 10.0, "hp": 620.0, "armor": 1, "speed": 6.2,
		"sight": 13.0, "radius": 1.5, "weapon": "tesla_small", "producer": "factory", "requires": [],
		"model": "laser_tank", "scale": 0.88},
	"mountain_mlrs": {"name": "راجمة جبلية", "cost": 1000, "time": 12.0, "hp": 360.0, "armor": 1, "speed": 5.5,
		"sight": 16.0, "radius": 1.6, "weapon": "salvo", "producer": "factory", "requires": ["refinery"],
		"model": "mlrs", "scale": 0.95},
	"mountain_tank": {"name": "دبابة الذئب الأبيض", "cost": 900, "time": 11.0, "hp": 740.0, "armor": 1, "speed": 5.4,
		"sight": 15.0, "radius": 1.5, "weapon": "cannon105", "producer": "factory", "requires": []},
	"eagle_tank_hunter": {"name": "صائدة الدبابات «المخلب»", "cost": 800, "time": 9.0, "hp": 420.0, "armor": 1, "speed": 8.6,
		"sight": 20.0, "radius": 1.3, "weapon": "atgm", "producer": "factory", "requires": []},
	# الأبطال: بطل واحد لكل جيش، قوي ومكلف، يتطلب مركز الاستراتيجية
	"commando": {"name": "قائد الصاعقة (بطل)", "cost": 1800, "time": 16.0, "hp": 420.0, "armor": 0, "speed": 5.6,
		"sight": 18.0, "radius": 0.5, "weapon": "commando", "producer": "barracks", "requires": ["strategy"],
		"model": "rifle", "scale": 1.15, "hero": true, "stealth": true, "c4": true},
	"agent": {"name": "عميلة النخبة (بطلة)", "cost": 1800, "time": 16.0, "hp": 400.0, "armor": 0, "speed": 5.8,
		"sight": 19.0, "radius": 0.5, "weapon": "commando", "producer": "barracks", "requires": ["strategy"],
		"model": "sniper", "scale": 1.12, "hero": true, "stealth": true, "c4": true},
	"wolf": {"name": "الذئب (بطل)", "cost": 1500, "time": 14.0, "hp": 360.0, "armor": 0, "speed": 5.4,
		"sight": 22.0, "radius": 0.5, "weapon": "hunter", "producer": "barracks", "requires": ["strategy"],
		"model": "militia", "scale": 1.15, "hero": true, "stealth": true},
	"hunter": {"name": "صياد الجبال (بطل)", "cost": 1600, "time": 15.0, "hp": 420.0, "armor": 0, "speed": 4.8,
		"sight": 23.0, "radius": 0.5, "weapon": "hunter", "producer": "barracks", "requires": ["strategy"],
		"model": "conscript", "scale": 1.15, "hero": true, "stealth": true},
	"mega_tank": {"name": "الدبابة العملاقة (بطل)", "cost": 3000, "time": 25.0, "hp": 3600.0, "armor": 1, "speed": 3.4,
		"sight": 16.0, "radius": 2.6, "weapon": "mega_cannon", "producer": "factory", "requires": ["strategy"],
		"model": "heavy_tank", "scale": 1.45, "hero": true},
	"storm_tank": {"name": "مدمّرة البرق (بطل)", "cost": 2600, "time": 22.0, "hp": 2600.0, "armor": 1, "speed": 4.5,
		"sight": 17.0, "radius": 2.3, "weapon": "storm_laser", "producer": "factory", "requires": ["strategy"],
		"model": "laser_tank", "scale": 1.35, "hero": true},
	"tank": {"name": "دبابة قتال", "cost": 850, "time": 11.0, "hp": 680.0, "armor": 1, "speed": 5.6,
		"sight": 15.0, "radius": 1.5, "weapon": "cannon", "producer": "factory", "requires": []},
	"heli": {"name": "مروحية هجومية", "cost": 1300, "time": 14.0, "hp": 420.0, "armor": 3, "speed": 11.0,
		"sight": 18.0, "radius": 1.6, "weapon": "heli", "producer": "airfield", "requires": [], "air": true},
	# الفيلق الحديدي: ثقيل وبطيء وقوي
	"conscript": {"name": "مجنّد", "cost": 80, "time": 3.5, "hp": 105.0, "armor": 0, "speed": 4.0,
		"sight": 13.0, "radius": 0.5, "weapon": "rifle", "producer": "barracks", "requires": []},
	"heavy_tank": {"name": "دبابة ثقيلة", "cost": 1150, "time": 14.0, "hp": 1250.0, "armor": 1, "speed": 4.0,
		"sight": 15.0, "radius": 1.8, "weapon": "twin_cannon", "producer": "factory", "requires": []},
	"lightning_aa": {"name": "عربة الصاعقة المضادة للطيران", "cost": 800, "time": 9.0, "hp": 480.0, "armor": 1, "speed": 5.8,
		"sight": 20.0, "radius": 1.5, "weapon": "tesla_aa", "producer": "factory", "requires": []},
	"flak_tank": {"name": "مدفع مضاد للطائرات", "cost": 750, "time": 9.0, "hp": 450.0, "armor": 1, "speed": 5.5,
		"sight": 20.0, "radius": 1.5, "weapon": "flak_mobile", "producer": "factory", "requires": []},
	"artillery": {"name": "مدفع ذاتي الحركة", "cost": 1200, "time": 13.0, "hp": 380.0, "armor": 1, "speed": 4.2,
		"sight": 16.0, "radius": 1.6, "weapon": "howitzer", "producer": "factory", "requires": ["refinery"]},
	"mlrs": {"name": "راجمة صواريخ", "cost": 1100, "time": 12.0, "hp": 320.0, "armor": 1, "speed": 5.5,
		"sight": 16.0, "radius": 1.6, "weapon": "salvo", "producer": "factory", "requires": ["refinery"]},
	# كتائب الصحراء: رخيصة وسريعة
	"militia": {"name": "مقاتل", "cost": 70, "time": 3.0, "hp": 95.0, "armor": 0, "speed": 4.7,
		"sight": 14.0, "radius": 0.5, "weapon": "rifle", "producer": "barracks", "requires": []},
	"rpg_militia": {"name": "قاذف آر بي جي", "cost": 210, "time": 5.5, "hp": 95.0, "armor": 0, "speed": 4.4,
		"sight": 14.0, "radius": 0.5, "weapon": "rocket", "producer": "barracks", "requires": []},
	"quad": {"name": "دراجة رباعية", "cost": 250, "time": 4.5, "hp": 160.0, "armor": 1, "speed": 12.5,
		"sight": 22.0, "radius": 0.9, "weapon": "mg", "producer": "factory", "requires": [], "detector": 12.0},
	"technical": {"name": "سيارة مسلحة", "cost": 350, "time": 5.5, "hp": 320.0, "armor": 1, "speed": 10.5,
		"sight": 18.0, "radius": 1.2, "weapon": "hmg", "producer": "factory", "requires": []},
	"buggy": {"name": "عربة صواريخ", "cost": 600, "time": 8.0, "hp": 240.0, "armor": 1, "speed": 9.5,
		"sight": 17.0, "radius": 1.2, "weapon": "buggy_rockets", "producer": "factory", "requires": []},
	"old_tank": {"name": "دبابة قديمة", "cost": 550, "time": 8.0, "hp": 560.0, "armor": 1, "speed": 5.8,
		"sight": 14.0, "radius": 1.4, "weapon": "light_cannon", "producer": "factory", "requires": []},
	# سرب العقاب: قوة جوية
	"sniper": {"name": "قنّاص", "cost": 300, "time": 6.0, "hp": 80.0, "armor": 0, "speed": 4.0,
		"sight": 21.0, "radius": 0.5, "weapon": "sniper", "producer": "barracks", "requires": []},
	"apc": {"name": "ناقلة جند مدرعة", "cost": 650, "time": 8.0, "hp": 620.0, "armor": 1, "speed": 9.0,
		"sight": 17.0, "radius": 1.5, "weapon": "mg", "producer": "factory", "requires": [], "transport": 5},
	"drone": {"name": "طائرة مسيّرة", "cost": 550, "time": 7.0, "hp": 170.0, "armor": 3, "speed": 14.0,
		"sight": 24.0, "radius": 1.2, "weapon": "drone_missile", "producer": "airfield", "requires": [], "air": true, "detector": 16.0},
	"gunship": {"name": "مروحية حربية ثقيلة", "cost": 1700, "time": 16.0, "hp": 950.0, "armor": 3, "speed": 7.5,
		"sight": 18.0, "radius": 2.2, "weapon": "gunship_guns", "producer": "airfield", "requires": ["refinery"], "air": true},
	# الطائرات النفاثة: تقلع من المطار، تهاجم بذخيرة محدودة، ثم تعود لإعادة التذخير
	"fighter": {"name": "مقاتلة نفاثة", "cost": 1400, "time": 13.0, "hp": 320.0, "armor": 3, "speed": 26.0,
		"sight": 22.0, "radius": 1.6, "weapon": "jet_missiles", "producer": "airfield", "requires": [], "air": true,
		"jet": true, "ammo": 4},
	"bomber": {"name": "قاذفة استراتيجية", "cost": 2200, "time": 18.0, "hp": 520.0, "armor": 3, "speed": 19.0,
		"sight": 20.0, "radius": 2.4, "weapon": "bomb_bay", "producer": "airfield", "requires": ["refinery"], "air": true,
		"jet": true, "ammo": 2},
	# درع البرق: سلاح متطور
	"shock_trooper": {"name": "جندي الصاعقة", "cost": 300, "time": 6.0, "hp": 160.0, "armor": 0, "speed": 4.0,
		"sight": 13.0, "radius": 0.5, "weapon": "arc", "producer": "barracks", "requires": []},
	"laser_tank": {"name": "دبابة ليزر", "cost": 1000, "time": 12.0, "hp": 640.0, "armor": 1, "speed": 6.0,
		"sight": 16.0, "radius": 1.5, "weapon": "laser", "producer": "factory", "requires": []},
	"missile_carrier": {"name": "حاملة صواريخ موجّهة", "cost": 1100, "time": 12.0, "hp": 360.0, "armor": 1, "speed": 6.5,
		"sight": 20.0, "radius": 1.6, "weapon": "guided", "producer": "factory", "requires": ["refinery"]},
	# الحرس الجبلي: مشاة ومدفعية خفيفة
	"mortar": {"name": "فريق هاون", "cost": 350, "time": 6.5, "hp": 95.0, "armor": 0, "speed": 3.6,
		"sight": 15.0, "radius": 0.5, "weapon": "mortar", "producer": "barracks", "requires": []},
	"flamer": {"name": "قاذف لهب", "cost": 260, "time": 5.0, "hp": 150.0, "armor": 0, "speed": 4.1,
		"sight": 12.0, "radius": 0.5, "weapon": "flame", "producer": "barracks", "requires": []},
	"tank_destroyer": {"name": "مدمّرة دبابات", "cost": 1000, "time": 12.0, "hp": 680.0, "armor": 1, "speed": 5.2,
		"sight": 17.0, "radius": 1.5, "weapon": "td_gun", "producer": "factory", "requires": []},
}

## الجيوش الثلاثة (أصلية): ما ينتجه كل مبنى، قائمة البناء، القدرات، والمزايا
## قائد كل جيش: الاسم والرتبة والشعار (صورته في assets/portraits/f<i>.jpg)
const COMMANDERS := [
	{"name": "اللواء ناصر الحدّاد", "quote": "«التوازن مفتاح النصر: الأرض والسماء معاً.»"},
	{"name": "الفريق كارل شتاينر", "quote": "«الفولاذ لا يتراجع.»"},
	{"name": "القائد سليم الجارح", "quote": "«الصحراء تبتلع الغزاة.»"},
	{"name": "العقيد ليلى فارس", "quote": "«من يملك السماء يملك المعركة.»"},
	{"name": "الجنرال آدم فولت", "quote": "«المستقبل لا يُهزم.»"},
	{"name": "اللواء بوران الجبلي", "quote": "«الجبال لا تنحني.»"},
]


static func portrait(i: int) -> Texture2D:
	var p := "res://assets/portraits/f%d.jpg" % i
	return load(p) if ResourceLoader.exists(p) else null


const FACTIONS := [
	{"name": "جبهة الصقر", "desc": "جيش حديث متوازن: دبابات، عربات، ومروحيات هجومية.\n✔ بناء وإنتاج أسرع 15% ومشاة أمتن 10%   ✘ بلا ميزة خاصة في المركبات",
		"produces": {"hq": ["dozer", "harvester"], "refinery": ["harvester"], "barracks": ["rifle", "rocket", "commando"], "factory": ["jeep", "tank", "ambulance"], "airfield": ["heli", "fighter", "bomber"]},
		"build": ["power", "radar", "refinery", "barracks", "factory", "airfield", "turret", "patriot", "bunker", "wall", "minefield", "tunnel", "hacker", "strategy", "drop_zone", "silo"],
		"powers": ["supply", "artillery", "airstrike"], "hp_mult": 1.0, "cost_mult": 1.0, "power_mult": 1.0, "camo": Color(0.5, 0.56, 0.32, 0.6), "traits": {"build_mult": 1.15, "def_hp": 1.0, "inf_hp": 1.1}, "super": {"id": "beam", "name": "مدفع الجسيمات", "weapon": "شعاع الجسيمات"}},
	{"name": "الفيلق الحديدي", "desc": "قوة ثقيلة بطيئة: دبابات ضخمة، مدفعية بعيدة المدى وراجمات صواريخ.\n✔ دبابات ثقيلة وصحة عالية   ✘ أبطأ 15% وأغلى 15% وسلاح جو ضعيف",
		"produces": {"hq": ["dozer", "harvester"], "refinery": ["harvester"], "barracks": ["conscript", "rocket"], "factory": ["heavy_tank", "flak_tank", "flame_tank", "artillery", "mlrs", "mega_tank"], "airfield": ["fighter"]},
		"build": ["power", "radar", "refinery", "barracks", "factory", "airfield", "fortress_cannon", "gatling", "bunker", "wall", "minefield", "tunnel", "hacker", "strategy", "reactor", "silo"],
		"powers": ["supply", "artillery", "carpet"], "hp_mult": 1.0, "cost_mult": 1.15, "power_mult": 1.0, "camo": Color(0.42, 0.44, 0.42, 0.78), "traits": {"speed_mult": 0.85}, "super": {"id": "nuke", "name": "منصة الصاروخ النووي", "weapon": "الصاروخ النووي"}},
	{"name": "كتائب الصحراء", "desc": "مقاتلون سريعون رخيصون: سيارات مسلحة، عربات صواريخ، وكمائن. مبانيها تستهلك طاقة أقل.\n✔ أسرع 15% وأرخص وأمتن 15% وكمائن   ✘ بلا طيران",
		"produces": {"hq": ["dozer", "harvester"], "refinery": ["harvester"], "barracks": ["militia", "rpg_militia", "wolf"], "factory": ["quad", "technical", "buggy", "bomb_truck", "old_tank"]},
		"build": ["power", "radar", "refinery", "barracks", "factory", "hidden_cannon", "stinger", "demo_trap", "wall", "tunnel", "hacker", "strategy", "black_market", "silo"],
		"powers": ["supply", "ambush", "artillery"], "hp_mult": 0.95, "cost_mult": 0.75, "power_mult": 0.5, "camo": Color(1.0, 0.8, 0.5, 0.7), "traits": {"speed_mult": 1.15, "inf_hp": 1.15, "veh_hp": 1.15}, "super": {"id": "scud", "name": "منصة عاصفة الصواريخ", "weapon": "عاصفة الصواريخ"}},
	{"name": "سرب العقاب", "desc": "قوة جوية: مسيّرات ومروحيات حربية ثقيلة، قنّاصون، وإنزال مظلي خلف خطوط العدو. طائراتها أرخص بـ45%.\n✔ طائرات أمتن 80% وأقوى 30% وأرخص   ✘ مركبات أرضية أضعف 5%",
		"produces": {"hq": ["dozer", "harvester"], "refinery": ["harvester"], "barracks": ["rifle", "sniper", "rocket", "agent"], "factory": ["apc", "jeep", "eagle_tank_hunter"],
			"airfield": ["drone", "stealth_drone", "heli", "gunship", "fighter", "bomber"]},
		"build": ["power", "radar", "refinery", "barracks", "factory", "airfield", "missile_tower", "aa", "sniper_tower", "wall", "minefield", "tunnel", "hacker", "strategy", "air_control", "silo"],
		"powers": ["supply", "paradrop", "airstrike"], "hp_mult": 1.0, "cost_mult": 1.0, "power_mult": 1.0, "air_cost_mult": 0.55, "camo": Color(0.45, 0.53, 0.66, 0.78), "traits": {"air_hp": 1.8, "air_dmg": 1.3, "ground_veh_hp": 0.95}, "super": {"id": "bomber", "name": "مطار القاذفة الثقيلة", "weapon": "القاذفة الثقيلة"}},
	{"name": "درع البرق", "desc": "سلاح متطور: دبابات ليزر، جنود الصاعقة الكهربائية، صواريخ موجّهة، ونبضة تشلّ مركبات العدو.\n✔ ضرر أعلى 30% ومركبات أمتن 10%   ✘ مبانيها تستهلك طاقة أكثر 10%",
		"produces": {"hq": ["dozer", "harvester"], "refinery": ["harvester"], "barracks": ["rifle", "shock_trooper", "rocket"],
			"factory": ["jeep", "tesla_tank", "lightning_aa", "laser_tank", "missile_carrier", "storm_tank"]},
		"build": ["power", "radar", "refinery", "barracks", "factory", "laser_turret", "tesla", "wall", "minefield", "tunnel", "hacker", "strategy", "silo"],
		"powers": ["supply", "emp", "airstrike"], "hp_mult": 1.1, "cost_mult": 1.0, "power_mult": 1.0, "camo": Color(0.28, 0.4, 0.85, 0.78), "traits": {"dmg_mult": 1.3, "veh_hp": 1.1, "power_hungry": 1.1}, "super": {"id": "storm", "name": "مولّد عاصفة البرق", "weapon": "عاصفة البرق"}},
	{"name": "الحرس الجبلي", "desc": "مشاة أشداء ومدفعية خفيفة: فرق هاون، قاذفو لهب، مدمّرات دبابات، وتعزيزات سريعة. تمويه ثلجي أبيض.\n✔ دفاعات أمتن 5% ومشاة رخيصة كثيرة   ✘ مركبات أبطأ وبلا طيران",
		"produces": {"hq": ["dozer", "harvester"], "refinery": ["harvester"], "barracks": ["conscript", "flamer", "mortar", "rocket", "hunter"],
			"factory": ["jeep", "mountain_tank", "tank_destroyer", "flak_tank", "mountain_mlrs"]},
		"build": ["power", "radar", "refinery", "barracks", "factory", "fire_base", "flak_cannon", "flame_tower", "bunker", "wall", "minefield", "tunnel", "hacker", "strategy", "silo"],
		"powers": ["supply", "artillery", "reinforce"], "hp_mult": 1.05, "cost_mult": 1.0, "power_mult": 1.0, "camo": Color(0.95, 0.97, 1.0, 0.8), "traits": {"def_hp": 1.05, "veh_speed": 0.9}, "super": {"id": "barrage", "name": "مركز القصف الشامل", "weapon": "القصف الشامل"}},
]

## مبانٍ محايدة على الخريطة: يحتلها المشاة للتحصن، وآبار نفط تعطي دخلاً لمن يسيطر عليها
const STRUCTURES := {
	"house": {"name": "بيت", "hp": 1400.0, "size": Vector2i(3, 3), "slots": 4, "height": 3.5},
	"apartment": {"name": "عمارة سكنية", "hp": 2400.0, "size": Vector2i(4, 4), "slots": 8, "height": 7.0},
	"oil": {"name": "بئر نفط", "hp": 99999.0, "size": Vector2i(2, 2), "slots": 0, "height": 4.0, "income": 9.0,
		"capture": true},
	# مبانٍ تقنية محايدة: يسيطر عليها المشاة فتخدم فريقهم
	"hospital": {"name": "مستشفى ميداني", "hp": 99999.0, "size": Vector2i(3, 3), "slots": 0, "height": 3.5,
		"capture": true, "desc": "يعالج مشاتك القريبين"},
	"repair_bay": {"name": "ورشة إصلاح", "hp": 99999.0, "size": Vector2i(3, 3), "slots": 0, "height": 4.0,
		"capture": true, "desc": "يصلح مركباتك القريبة"},
	"reinforce_pad": {"name": "منصة تعزيزات", "hp": 99999.0, "size": Vector2i(3, 3), "slots": 0, "height": 3.0,
		"capture": true, "desc": "ترسل مركبة مجانية كل 90 ثانية"},
	"arty_platform": {"name": "منصة مدفعية", "hp": 99999.0, "size": Vector2i(3, 3), "slots": 0, "height": 3.5,
		"capture": true, "desc": "تقصف الأعداء حتى 34 متراً"},
}

const BUILDINGS := {
	"hq": {"name": "مركز القيادة", "desc": "ينتج الجرافات وشاحنات الإمداد، ويبحث «تحصين المباني»", "cost": 0, "time": 0.0, "hp": 3500.0, "size": Vector2i(4, 4),
		"power": 20, "sight": 18.0, "requires": [], "height": 6.0},
	"power": {"name": "محطة طاقة", "desc": "يمد القاعدة بالطاقة. ابحث «قضبان التحكم» لزيادتها 60%", "cost": 400, "time": 7.0, "hp": 700.0, "size": Vector2i(3, 3),
		"power": 100, "sight": 9.0, "requires": [], "height": 4.0},
	"refinery": {"name": "مركز الإمداد", "desc": "تفرغ فيه الشاحنات الإمداد فيتحول إلى مال، وينتج الشاحنات", "cost": 1400, "time": 12.0, "hp": 1300.0, "size": Vector2i(4, 3),
		"power": -30, "sight": 10.0, "requires": ["power"], "height": 4.4},
	"barracks": {"name": "ثكنة", "desc": "يدرّب المشاة والبطل، ويبحث تحسينات المشاة", "cost": 500, "time": 8.0, "hp": 950.0, "size": Vector2i(3, 3),
		"power": -20, "sight": 10.0, "requires": ["power"], "height": 3.4},
	"factory": {"name": "مصنع المركبات", "desc": "ينتج المركبات والدبابات، ويبحث تحسينات المركبات", "cost": 1800, "time": 14.0, "hp": 1700.0, "size": Vector2i(4, 4),
		"power": -40, "sight": 10.0, "requires": ["refinery", "barracks"], "height": 4.8},
	"airfield": {"name": "مهبط الطائرات", "desc": "ينتج الطائرات ويعيد تسليحها على مواقفها", "cost": 1600, "time": 14.0, "hp": 1600.0, "size": Vector2i(8, 7),
		"power": -40, "sight": 12.0, "requires": ["factory"], "height": 3.0},
	"turret": {"name": "برج مدفعي", "desc": "مدفعان ثقيلان يتصديان للمركبات", "cost": 700, "time": 9.0, "hp": 1800.0, "size": Vector2i(2, 2),
		"power": -25, "sight": 22.0, "requires": ["barracks"], "height": 2.6, "weapon": "turret", "def": "at"},
	"aa": {"name": "منصة صواريخ دفاع جوي", "desc": "رشقات صاروخين على الطائرات، بأبعد مدى", "cost": 650, "time": 8.0, "hp": 1300.0, "size": Vector2i(2, 2),
		"power": -25, "sight": 28.0, "requires": ["barracks"], "height": 2.8, "weapon": "sam", "def": "aa", "pair": true},
	"gatling": {"name": "رشاش غاتلينغ", "desc": "رشاش سريع ضد المشاة والطائرات", "cost": 800, "time": 10.0, "hp": 1600.0, "size": Vector2i(2, 2),
		"power": -30, "sight": 22.0, "requires": ["barracks"], "height": 2.8, "weapon": "gatling", "def": "ai"},
	"bunker": {"name": "مخبأ محصّن", "desc": "يتحصن فيه المشاة ويطلقون بقوة أكبر", "cost": 500, "time": 8.0, "hp": 3200.0, "size": Vector2i(2, 2),
		"power": 0, "sight": 18.0, "requires": ["barracks"], "height": 2.0, "slots": 4, "def": "garrison"},
	"wall": {"name": "جدار خرساني", "desc": "يسد الطريق أمام العدو", "cost": 100, "time": 2.5, "hp": 3000.0, "size": Vector2i(1, 1),
		"power": 0, "sight": 3.0, "requires": [], "height": 2.2, "def": "wall"},
	"radar": {"name": "محطة رادار", "desc": "يفعّل الخريطة المصغرة، ويكشف الخفيين، ويقوم بمسح راداري", "cost": 500, "time": 8.0, "hp": 900.0, "size": Vector2i(2, 2),
		"power": -20, "sight": 22.0, "requires": ["power"], "height": 5.0, "detector": 26.0},
	# مبانٍ خاصة بكل جيش
	"drop_zone": {"name": "منطقة إنزال الإمداد", "desc": "إنزال إمداد جوي دوري", "cost": 2000, "time": 14.0, "hp": 1400.0, "size": Vector2i(4, 4),
		"power": -20, "sight": 12.0, "requires": ["refinery"], "height": 4.0, "drop": 600.0},
	"reactor": {"name": "مفاعل نووي", "desc": "طاقة هائلة، لكنه ينفجر إن دُمّر", "cost": 1000, "time": 12.0, "hp": 1600.0, "size": Vector2i(4, 4),
		"power": 250, "sight": 9.0, "requires": [], "height": 6.0, "meltdown": true},
	"black_market": {"name": "السوق السوداء", "desc": "دخل مستمر كبير", "cost": 2500, "time": 14.0, "hp": 1200.0, "size": Vector2i(4, 4),
		"power": 0, "sight": 10.0, "requires": ["barracks"], "height": 4.0, "income": 7.0},
	"air_control": {"name": "برج التحكم الجوي", "desc": "يصلح الطائرات القريبة ويكشف الخفيين", "cost": 1200, "time": 12.0, "hp": 1100.0, "size": Vector2i(4, 4),
		"power": -25, "sight": 26.0, "requires": ["airfield"], "height": 8.0, "heal_air": 18.0, "detector": 30.0},
	"tesla": {"name": "برج تسلا", "desc": "صواعق قوية قصيرة المدى", "cost": 900, "time": 10.0, "hp": 1500.0, "size": Vector2i(2, 2),
		"power": -40, "sight": 16.0, "requires": ["barracks"], "height": 4.0, "weapon": "tesla_arc", "def": "ai"},
	"fire_base": {"name": "قاعدة نيران", "desc": "مدفع بعيد المدى يقصف الأعداء", "cost": 1200, "time": 12.0, "hp": 1700.0, "size": Vector2i(3, 3),
		"power": -30, "sight": 20.0, "requires": ["barracks"], "height": 3.0, "weapon": "fire_base_gun", "def": "at"},
	"patriot": {"name": "منظومة باتريوت", "desc": "صواريخ مزدوجة بعيدة المدى ضد الطائرات، وتصيب الأرض أيضاً", "cost": 900, "time": 10.0, "hp": 1500.0,
		"size": Vector2i(2, 2), "power": -30, "sight": 28.0, "requires": ["barracks"], "height": 3.0, "weapon": "patriot", "def": "aa", "pair": true},
	"fortress_cannon": {"name": "قلعة المدفع المزدوج", "desc": "حصن ثقيل بمدفعين ضخمين، يتحمل ضرراً هائلاً", "cost": 1000, "time": 11.0, "hp": 2800.0,
		"size": Vector2i(2, 2), "power": -30, "sight": 22.0, "requires": ["barracks"], "height": 2.8, "weapon": "fortress", "def": "at", "pair": true},
	"stinger": {"name": "موقع ستينغر", "desc": "جنود بصواريخ محمولة خلف أكياس الرمل: ضد الطائرات والمركبات", "cost": 600, "time": 7.0, "hp": 1100.0,
		"size": Vector2i(2, 2), "power": 0, "sight": 24.0, "requires": ["barracks"], "height": 1.6, "weapon": "stinger", "def": "aa", "pair": true},
	"hidden_cannon": {"name": "مدفع مموّه", "desc": "مدفع تحت شبكة تمويه، خفي عن العدو حتى يطلق النار", "cost": 750, "time": 9.0, "hp": 1400.0,
		"size": Vector2i(2, 2), "power": 0, "sight": 20.0, "requires": ["barracks"], "height": 1.5, "weapon": "hidden_gun", "def": "at", "stealth": true},
	"demo_trap": {"name": "فخ متفجرات", "desc": "عبوة خفية ضخمة تنسف كل ما يقترب منها", "cost": 400, "time": 4.0, "hp": 150.0, "size": Vector2i(2, 2),
		"power": 0, "sight": 4.0, "requires": ["barracks"], "height": 0.8, "mine": true, "stealth": true, "mine_dmg": 900.0, "mine_r": 6.0, "def": "mine"},
	"sniper_tower": {"name": "برج القنّاص", "desc": "برج مراقبة عالٍ بقنّاص يصطاد المشاة من بعيد", "cost": 650, "time": 8.0, "hp": 1200.0,
		"size": Vector2i(2, 2), "power": -10, "sight": 30.0, "requires": ["barracks"], "height": 4.4, "weapon": "tower_sniper", "def": "ai"},
	"missile_tower": {"name": "برج الصواريخ الموجّهة", "desc": "صواريخ مضادة للدروع موجّهة بالليزر", "cost": 850, "time": 10.0, "hp": 1500.0,
		"size": Vector2i(2, 2), "power": -25, "sight": 24.0, "requires": ["barracks"], "height": 2.8, "weapon": "tow", "def": "at", "pair": true},
	"laser_turret": {"name": "برج الليزر", "desc": "شعاع ليزر سريع ضد المركبات والطائرات", "cost": 950, "time": 10.0, "hp": 1500.0,
		"size": Vector2i(2, 2), "power": -45, "sight": 22.0, "requires": ["barracks"], "height": 3.2, "weapon": "laser_def", "def": "at"},
	"flak_cannon": {"name": "مدفع مضاد للطائرات", "desc": "مدفع رباعي يملأ السماء بالشظايا", "cost": 700, "time": 8.0, "hp": 1500.0,
		"size": Vector2i(2, 2), "power": -25, "sight": 26.0, "requires": ["barracks"], "height": 2.6, "weapon": "flak_def", "def": "aa", "pair": true},
	"flame_tower": {"name": "برج اللهب", "desc": "قاذف لهب محصّن يحرق المشاة والمباني القريبة", "cost": 600, "time": 8.0, "hp": 1800.0,
		"size": Vector2i(2, 2), "power": -15, "sight": 16.0, "requires": ["barracks"], "height": 2.4, "weapon": "flame_def", "def": "ai"},
	"minefield": {"name": "حقل ألغام", "desc": "ألغام خفية تنفجر تحت العدو", "cost": 300, "time": 4.0, "hp": 150.0, "size": Vector2i(2, 2),
		"power": 0, "sight": 3.0, "requires": ["barracks"], "height": 0.6, "mine": true, "stealth": true, "def": "mine"},
	"tunnel": {"name": "مدخل شبكة الأنفاق", "desc": "أدخل الوحدات لتخرج من أي نفق آخر", "cost": 800, "time": 10.0, "hp": 1300.0, "size": Vector2i(2, 2),
		"power": 0, "sight": 12.0, "requires": ["barracks"], "height": 2.0},
	"hacker": {"name": "مركز الإنترنت", "desc": "دخل مستمر، واختراق يكشف قواعد العدو", "cost": 1200, "time": 14.0, "hp": 1000.0, "size": Vector2i(3, 3),
		"power": -40, "sight": 10.0, "requires": ["factory"], "height": 4.0, "income": 6.0},
	"strategy": {"name": "مركز الاستراتيجية", "desc": "يغيّر أسلوب القتال (هجوم/دفاع/استطلاع) ويتيح البطل", "cost": 1500, "time": 18.0, "hp": 1600.0, "size": Vector2i(3, 3),
		"power": -30, "sight": 12.0, "requires": ["factory"], "height": 4.5},
	"silo": {"name": "منصة الصواريخ", "desc": "السلاح الاستراتيجي للجيش", "cost": 4500, "time": 30.0, "hp": 2200.0, "size": Vector2i(4, 4),
		"power": -100, "sight": 10.0, "requires": ["factory", "refinery"], "height": 3.0, "charge": 240.0},
}

const BUILD_MENU := ["power", "radar", "refinery", "barracks", "factory", "airfield", "turret", "aa", "gatling", "bunker", "wall", "minefield", "tunnel", "hacker", "strategy", "silo"]
const PRODUCES := {
	"hq": ["dozer", "harvester"],
	"refinery": ["harvester"],
	"barracks": ["rifle", "rocket"],
	"factory": ["jeep", "tank"],
	"airfield": ["heli"],
}

## قدرات القائد: تُفتح بالرتبة (نقاط من تدمير العدو) ولها زمن إعادة شحن
const POWERS := {
	"supply": {"name": "إنزال إمدادات", "rank": 1, "cooldown": 150.0, "target": false},
	"artillery": {"name": "قصف مدفعي", "rank": 2, "cooldown": 150.0, "target": true},
	"airstrike": {"name": "ضربة جوية", "rank": 3, "cooldown": 200.0, "target": true},
	"carpet": {"name": "قصف سجادي", "rank": 3, "cooldown": 220.0, "target": true},
	"ambush": {"name": "كمين", "rank": 2, "cooldown": 130.0, "target": true},
	"paradrop": {"name": "إنزال مظلي", "rank": 2, "cooldown": 150.0, "target": true},
	"emp": {"name": "نبضة كهرومغناطيسية", "rank": 2, "cooldown": 170.0, "target": true},
	"reinforce": {"name": "تعزيزات", "rank": 3, "cooldown": 200.0, "target": false},
}
## الترقيات والأبحاث: تُبحث في مبنى (مرة واحدة لكل فريق) وتقوّي الجيش كله
const UPGRADES := {
	"body_armor": {"name": "سترات واقية", "desc": "+20% صحة المشاة", "cost": 800, "time": 18.0, "at": "barracks"},
	"ap_rockets": {"name": "صواريخ خارقة", "desc": "+25% ضرر الصواريخ", "cost": 1000, "time": 20.0, "at": "barracks"},
	"composite": {"name": "دروع مركّبة", "desc": "+25% صحة المركبات", "cost": 1200, "time": 24.0, "at": "factory"},
	"ap_rounds": {"name": "ذخيرة خارقة", "desc": "+20% ضرر الرصاص والقذائف", "cost": 1000, "time": 20.0, "at": "factory"},
	"supply_lines": {"name": "خطوط إمداد", "desc": "+25% من حمولة الشاحنات", "cost": 800, "time": 20.0, "at": "refinery"},
	"air_missiles": {"name": "تسليح جوي محسّن", "desc": "+25% ضرر الطائرات", "cost": 1200, "time": 22.0, "at": "airfield"},
	"control_rods": {"name": "قضبان تحكم محسّنة", "desc": "+60% من طاقة محطات الطاقة", "cost": 800, "time": 20.0, "at": "power"},
	"fortify": {"name": "تحصين المباني", "desc": "+30% صحة المباني والأبراج", "cost": 1000, "time": 22.0, "at": "hq"},
}


## اسم المبنى حسب الجيش (السلاح الاستراتيجي يختلف لكل جيش)
## دفاع الجيش المكافئ لدفاع عام (turret=مضاد دروع، aa=مضاد جو، gatling=مضاد مشاة)
static func faction_defense(generic: String, faction: int) -> String:
	var build: Array = FACTIONS[faction].build
	if generic in build:
		return generic
	var role: String = {"turret": "at", "aa": "aa", "gatling": "ai", "bunker": "garrison", "minefield": "mine"}.get(generic, "")
	if role == "":
		return generic
	for k in build:
		if BUILDINGS[k].get("def", "") == role:
			return k
	# بديل: أي دفاع مسلح عند الجيش
	for k in build:
		if BUILDINGS[k].has("weapon") and BUILDINGS[k].has("def"):
			return k
	return ""


static func building_name(k: String, faction: int) -> String:
	if k == "silo":
		return FACTIONS[faction].super.name
	return BUILDINGS[k].name


## وضعيات مركز الاستراتيجية: تؤثر على الجيش كله ما دام المركز قائماً
const STANCES := {
	"attack": {"name": "هجوم شامل", "desc": "+20% ضرر لكل الوحدات"},
	"defense": {"name": "خط الدفاع", "desc": "-20% ضرر تتلقاه وحداتك ومبانيك"},
	"scout": {"name": "بحث وتدمير", "desc": "+20% سرعة و+25% مدى رؤية"},
}


## زمن إنتاج عنصر في طابور المبنى: وحدة أو ترقية (تبدأ بـ @)
static func item_time(k: String) -> float:
	if k.begins_with("@"):
		return UPGRADES[k.substr(1)].time
	return UNITS[k].time


const POWER_DESC := {
	"supply": "صناديق إمداد تضيف 1500$",
	"artillery": "10 قذائف مدفعية على منطقة",
	"airstrike": "طائرة تُسقط 6 قنابل في خط",
	"carpet": "18 قذيفة ثقيلة في خط طويل",
	"ambush": "6 مقاتلين يخرجون من الغبار عند الهدف",
	"paradrop": "طائرة نقل تُسقط 6 جنود بالمظلات",
	"emp": "تشلّ مركبات العدو في المنطقة 10 ثوانٍ",
	"reinforce": "مركبتان و4 جنود قرب مركز القيادة",
}

const COMMANDER_RANK_PTS := [0.0, 0.0, 4000.0, 11000.0]

const DIFFICULTY_NAMES := ["سهل", "متوسط", "صعب"]


static func info(kind: String) -> Dictionary:
	if UNITS.has(kind):
		return UNITS[kind]
	return BUILDINGS[kind] if BUILDINGS.has(kind) else STRUCTURES[kind]


## تكلفة وحدة لفريق حسب جيشه
static func unit_cost(kind: String, faction: int) -> int:
	var m: float = FACTIONS[faction].cost_mult
	if UNITS[kind].get("air", false):
		m *= FACTIONS[faction].get("air_cost_mult", 1.0)
	return int(round(UNITS[kind].cost * m / 5.0) * 5.0)


static func req_names(reqs: Array) -> String:
	var out: PackedStringArray = []
	for r in reqs:
		out.append(BUILDINGS[r].name)
	return "، ".join(out)
