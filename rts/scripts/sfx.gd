class_name Sfx
extends Node3D
## أصوات المعركة مُركَّبة بالكود عند البدء (بلا ملفات): انفجارات، مدفع دبابة، بنادق، رشاش،
## إطلاق صواريخ، مضاد طيران، طائرة نفاثة. تُشغَّل من مواقعها في العالم (صوت ثلاثي الأبعاد).

const RATE := 22050
const POOL := 20

static var enabled := true
static var music_on := true

## الأصوات الواقعية المولَّدة (assets/audio/sfx) تحل محل المركَّبة إن وُجدت
const FILES := {
	"explosion": ["explosion_big", "explosion_med"],
	"explosion_small": ["explosion_small"],
	"explosion_huge": ["nuke"],
	"cannon": ["cannon"],
	"howitzer": ["howitzer"],
	"rifle": ["rifle"],
	"mg": ["mg"],
	"rocket": ["rocket"],
	"flak": ["flak"],
	"jet": ["jet"],
	"collapse": ["collapse"],
	"construction": ["construction"],
	"ricochet": ["ricochet"],
	"whistle": ["shell_whistle"],
	"missile_launch": ["missile_launch"],
	"laser": ["laser"],
	"zap": ["zap"],
	"flame": ["flame"],
}
const UI_FILES := {"click": "click", "cash": "cash", "siren": "siren"}
var streams := {}
var players: Array[AudioStreamPlayer3D] = []
var next := 0
var last_play := {}


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	streams["explosion"] = [_boom(rng, 1.8, 0.0035, 1.0), _boom(rng, 2.2, 0.0025, 1.0)]
	streams["explosion_small"] = [_boom(rng, 0.9, 0.009, 0.7), _boom(rng, 0.8, 0.012, 0.7)]
	streams["explosion_huge"] = [_boom(rng, 4.5, 0.0016, 1.0)]
	streams["cannon"] = [_cannon(rng), _cannon(rng)]
	streams["rifle"] = [_shot(rng, 0.11, 0.25, 0.9), _shot(rng, 0.1, 0.28, 0.85), _shot(rng, 0.12, 0.22, 0.9)]
	streams["mg"] = [_shot(rng, 0.07, 0.35, 0.75), _shot(rng, 0.07, 0.32, 0.75)]
	streams["rocket"] = [_whoosh(rng, 1.1, true)]
	streams["flak"] = [_shot(rng, 0.18, 0.12, 0.9), _shot(rng, 0.16, 0.14, 0.9)]
	streams["jet"] = [_whoosh(rng, 3.2, false)]
	_load_files()
	for i in POOL:
		var p := AudioStreamPlayer3D.new()
		p.bus = "Effects"
		p.unit_size = 30.0
		p.max_distance = 260.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.panning_strength = 0.7
		add_child(p)
		players.append(p)


func _load_files() -> void:
	for k in FILES:
		var list: Array = []
		for f in FILES[k]:
			var path := "res://assets/audio/sfx/%s.ogg" % f
			if ResourceLoader.exists(path):
				list.append(load(path))
		if not list.is_empty():
			streams[k] = list
	if not streams.has("howitzer") and streams.has("cannon"):
		streams["howitzer"] = streams["cannon"]


static func load_stream(path: String) -> AudioStream:
	return load(path) if ResourceLoader.exists(path) else null


static var _loops := {}


## صوت متكرر (محرك دبابة، مروحية) مشترك بين كل الوحدات
static func loop_stream(name: String) -> AudioStream:
	if not _loops.has(name):
		var s := load_stream("res://assets/audio/sfx/%s.ogg" % name)
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		_loops[name] = s
	return _loops[name]


## يشغّل صوتاً في موقع (مع حد لتكرار الصوت نفسه حتى لا يعلو الضجيج)
func play(kind: String, at: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	if not enabled or not streams.has(kind):
		return
	var now := Time.get_ticks_msec()
	var gap := 110 if kind in ["rifle", "mg"] else (2800 if kind == "construction" else (300 if kind == "ricochet" else 25))
	if now - int(last_play.get(kind, -1000)) < gap:
		return
	last_play[kind] = now
	var list: Array = streams[kind]
	var p := players[next]
	next = (next + 1) % players.size()
	p.stream = list[randi() % list.size()]
	p.position = at
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.92, 1.08)
	p.play()


# ------------------------------------------------------------------ التركيب

func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	var peak := 0.001
	for s in samples:
		peak = maxf(peak, absf(s))
	var g := 0.9 / peak
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i] * g, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w


## انفجار: ضجيج بني منخفض التردد مع فرقعة أولى وتلاشٍ طويل وهدير
func _boom(rng: RandomNumberGenerator, dur: float, lp: float, crack: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lo := 0.0
	var lo2 := 0.0
	var hi := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lo += (w - lo) * lp * (1.0 + 6.0 * exp(-t * 8.0))
		lo2 += (lo - lo2) * 0.05
		hi += (w - hi) * 0.25
		var env := exp(-t * 3.2 / dur * 2.0) * minf(1.0, t * 400.0)
		var c := hi * exp(-t * 40.0) * crack
		var rumble := sin(TAU * 38.0 * t + sin(t * 9.0)) * exp(-t * 2.5) * 0.25
		out[i] = (lo2 * 9.0 + c * 0.8 + rumble) * env
	return _wav(out)


## مدفع الدبابة: ضربة حادة ثم دوي منخفض وصدى
func _cannon(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(1.3 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lo := 0.0
	var hi := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lo += (w - lo) * 0.02
		hi += (w - hi) * 0.5
		var thump := sin(TAU * (70.0 - 30.0 * t) * t) * exp(-t * 7.0)
		var echo := 0.0
		if t > 0.18:
			echo = lo * exp(-(t - 0.18) * 4.0) * 0.5
		out[i] = (hi * exp(-t * 60.0) * 1.2 + lo * 5.0 * exp(-t * 5.0) + thump * 0.9 + echo) * minf(1.0, t * 800.0)
	return _wav(out)


## طلقة: نقرة عالية التردد سريعة التلاشي مع ذيل قصير
func _shot(rng: RandomNumberGenerator, dur: float, tone: float, tail: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var f := 0.0
	var lo := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		f += (w - f) * tone * 2.0
		lo += (w - lo) * 0.06
		out[i] = (f * exp(-t * 55.0) + lo * 2.5 * exp(-t * 18.0) * tail) * minf(1.0, t * 3000.0)
	return _wav(out)


## صفير وهدير: إطلاق صاروخ (تصاعدي) أو عبور طائرة (يقترب ثم يبتعد)
func _whoosh(rng: RandomNumberGenerator, dur: float, launch: bool) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var a := 0.0
	var b := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := t / dur
		var w := rng.randf_range(-1.0, 1.0)
		var cut := (0.05 + 0.25 * k) if launch else (0.04 + 0.2 * sin(k * PI))
		a += (w - a) * cut
		b += (a - b) * cut
		var env := (minf(1.0, t * 30.0) * exp(-k * 2.5)) if launch else pow(sin(k * PI), 2.0)
		var ign := rng.randf_range(-1.0, 1.0) * exp(-t * 30.0) if launch else 0.0
		out[i] = (a - b * 0.5) * env * 3.0 + ign
	return _wav(out)
