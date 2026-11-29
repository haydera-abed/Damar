class_name ModelStyle
extends RefCounted
## مولَّد بـ tools/model_stats.py --gd: تصحيح سطوع وتشبّع كل نموذج ليبدو الجميع من عالم واحد

const K := {
	"apc": [1.22, 1.03],
	"artillery": [1.25, 0.98],
	"buggy": [1.13, 0.84],
	"conscript": [1.19, 1.02],
	"dozer": [0.78, 0.70],
	"drone": [0.91, 1.35],
	"flak_tank": [1.14, 1.20],
	"flamer": [1.35, 1.29],
	"gunship": [1.30, 1.26],
	"harvester": [0.88, 0.85],
	"heavy_tank": [1.23, 1.10],
	"heli": [1.01, 0.93],
	"jeep": [0.89, 0.77],
	"laser_tank": [1.14, 1.20],
	"militia": [0.86, 0.94],
	"missile_carrier": [1.19, 1.35],
	"mlrs": [1.29, 0.99],
	"mortar": [0.86, 1.25],
	"old_tank": [1.10, 0.80],
	"quad": [1.15, 0.85],
	"rifle": [0.91, 0.96],
	"rocket": [0.96, 0.87],
	"rpg_militia": [0.99, 0.83],
	"shock_trooper": [1.35, 1.21],
	"sniper": [1.00, 0.97],
	"tank": [0.78, 0.77],
	"tank_destroyer": [1.18, 1.35],
	"technical": [0.97, 1.07],
	"aa": [1.15, 1.05],
	"airfield": [1.07, 1.35],
	"barracks": [1.04, 0.89],
	"bunker": [0.84, 1.35],
	"factory": [1.16, 1.06],
	"gatling": [1.18, 1.13],
	"hacker": [0.98, 1.35],
	"hq": [0.88, 1.21],
	"power": [0.97, 1.35],
	"radar": [0.93, 1.35],
	"refinery": [1.17, 1.15],
	"silo": [0.96, 1.35],
	"strategy": [0.74, 1.35],
	"tunnel": [0.92, 1.24],
	"turret": [1.06, 1.25],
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

