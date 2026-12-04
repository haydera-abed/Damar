class_name ModelStyle
extends RefCounted
## مولَّد بـ tools/model_stats.py --gd: تصحيح سطوع وتشبّع كل نموذج ليبدو الجميع من عالم واحد

const K := {
	"apc": [1.14, 1.20],
	"artillery": [1.25, 0.98],
	"bomber": [1.23, 1.35],
	"buggy": [1.13, 0.84],
	"conscript": [1.16, 0.91],
	"dozer": [0.89, 0.86],
	"drone": [0.91, 1.35],
	"fighter": [1.12, 1.35],
	"flak_tank": [1.14, 1.20],
	"flamer": [1.14, 0.71],
	"gunship": [1.35, 1.35],
	"harvester": [0.83, 0.92],
	"heavy_tank": [0.80, 0.95],
	"heli": [1.22, 0.93],
	"jeep": [0.99, 0.94],
	"laser_tank": [1.35, 1.35],
	"militia": [1.24, 1.07],
	"missile_carrier": [0.93, 1.34],
	"mlrs": [1.32, 1.10],
	"mortar": [0.90, 1.35],
	"old_tank": [1.06, 0.83],
	"quad": [1.12, 1.03],
	"rifle": [0.83, 0.81],
	"rocket": [0.97, 0.84],
	"rpg_militia": [0.96, 0.85],
	"shock_trooper": [1.35, 1.23],
	"sniper": [1.11, 0.88],
	"tank": [0.88, 0.85],
	"tank_destroyer": [1.15, 1.35],
	"mountain_tank": [0.8, 1.2],
	"eagle_tank_hunter": [1.3, 1.1],
	"technical": [1.12, 1.25],
	"aa": [1.15, 1.05],
	"airfield": [1.07, 1.35],
	"barracks": [0.92, 0.93],
	"bunker": [0.84, 1.35],
	"factory": [1.02, 1.02],
	"gatling": [1.18, 1.13],
	"hacker": [0.98, 1.35],
	"hq": [1.01, 1.09],
	"power": [1.00, 1.03],
	"radar": [0.93, 1.35],
	"refinery": [0.89, 1.08],
	"silo": [0.96, 1.35],
	"strategy": [0.74, 1.35],
	"tunnel": [0.92, 1.24],
	"turret": [1.06, 1.25],
	"stinger": [0.72, 1.3],
	"flak_cannon": [0.72, 1.3],
	"apartment": [0.88, 1.35],
	"arty_platform": [1.10, 1.01],
	"hospital": [0.72, 0.79],
	"house": [0.82, 0.70],
	"oil": [1.35, 1.35],
	"reinforce_pad": [0.94, 1.35],
	"repair_bay": [1.35, 1.28],
}


static func bright(kind: String) -> float:
	return K.get(kind, [1.0, 1.0])[0]


static func sat(kind: String) -> float:
	return K.get(kind, [1.0, 1.0])[1]

