class_name AudioDirector
extends Node
## مدير الصوت: الموسيقى (تنتقل بنعومة بين هادئة وحماسية حسب شدة القتال قربك)،
## أصوات الجنود بالعربية عند التحديد والأوامر، تنبيهات القاعدة، وأصوات الواجهة.

const MUSIC_DB := -9.0
const VOICE_DB := -1.0

## مفاتيح الأصوات -> ملفات assets/audio/voice/*.ogg
const VOICES := {
	"select_inf": ["inf_select_1", "inf_select_2"],
	"move_inf": ["inf_move_1", "inf_move_2", "inf_move_3"],
	"attack_inf": ["inf_attack_1", "inf_attack_2"],
	"select_veh": ["veh_select_1"],
	"move_veh": ["veh_move_1", "inf_move_1"],
	"attack_veh": ["veh_attack_1", "inf_attack_2"],
	"built": ["ann_built"],
	"unit_ready": ["ann_unit_ready"],
	"base_attack": ["ann_base_attack"],
	"no_money": ["ann_no_money"],
	"low_power": ["ann_low_power"],
	"power_ready": ["ann_power_ready"],
	"enemy_missile": ["ann_enemy_missile"],
	"missile_ready": ["ann_missile_ready"],
	"rank_up": ["ann_rank_up"],
	"victory": ["ann_victory"],
	"defeat": ["ann_defeat"],
	"oil": ["ann_oil"],
}
## أقل مدة بين تكرار التنبيه نفسه (ثوانٍ)
const GAPS := {"base_attack": 30.0, "no_money": 6.0, "low_power": 25.0, "unit_ready": 5.0, "built": 2.0,
	"power_ready": 10.0, "enemy_missile": 20.0, "missile_ready": 30.0}

var main: Node
var music: Array[AudioStreamPlayer] = []
var active := 0
var current := ""
var tracks := {}
var voice: AudioStreamPlayer
var ui: AudioStreamPlayer
var lines := {}
var last_said := {}
var intensity := 0.0
var last_combat := -1000.0
var calm_since := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.load_settings()
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		p.volume_db = -80.0
		add_child(p)
		music.append(p)
	voice = AudioStreamPlayer.new()
	voice.bus = "Effects"
	voice.volume_db = VOICE_DB
	add_child(voice)
	ui = AudioStreamPlayer.new()
	ui.bus = "Effects"
	ui.volume_db = -6.0
	add_child(ui)
	for t in ["menu", "battle_calm", "battle_action", "victory", "defeat"]:
		var s := Sfx.load_stream("res://assets/audio/music/%s.ogg" % t)
		if s:
			if s is AudioStreamOggVorbis:
				(s as AudioStreamOggVorbis).loop = t in ["menu", "battle_calm", "battle_action"]
			tracks[t] = s
	for k in VOICES:
		var list: Array = []
		for f in VOICES[k]:
			var s := Sfx.load_stream("res://assets/audio/voice/%s.ogg" % f)
			if s:
				list.append(s)
		if not list.is_empty():
			lines[k] = list
	for k in Sfx.UI_FILES:
		var s := Sfx.load_stream("res://assets/audio/sfx/%s.ogg" % Sfx.UI_FILES[k])
		if s:
			lines["ui_" + k] = [s]


# ------------------------------------------------------------------ الموسيقى

func play_music(name: String, fade := 2.5) -> void:
	if name == current or not tracks.has(name):
		return
	current = name
	var old := music[active]
	active = 1 - active
	var nw := music[active]
	nw.stream = tracks[name]
	nw.volume_db = -40.0
	nw.play()
	var tw := create_tween().set_parallel(true)
	tw.tween_property(nw, "volume_db", MUSIC_DB if Sfx.music_on else -80.0, fade)
	tw.tween_property(old, "volume_db", -60.0, fade)
	tw.chain().tween_callback(old.stop)


func refresh_music_volume() -> void:
	music[active].volume_db = MUSIC_DB if Sfx.music_on else -80.0


## حدث قتالي يخص اللاعب (إصابة وحداته أو مبانيه أو إطلاقها النار)
func combat() -> void:
	if main == null or not main.running:
		return
	intensity = minf(intensity + 1.0, 30.0)
	last_combat = main.time


func _process(delta: float) -> void:
	if main == null or not main.running or main.game_over:
		return
	intensity = maxf(0.0, intensity - delta * 0.6)
	if current == "battle_calm" and intensity > 8.0:
		play_music("battle_action", 1.5)
	elif current == "battle_action" and main.time - last_combat > 25.0 and intensity < 1.0:
		play_music("battle_calm", 4.0)


# ------------------------------------------------------------------ الأصوات

## صوت بشري: لا يقطع صوتاً آخر إلا التنبيهات المهمة
func say(key: String, important := false) -> void:
	if not Sfx.enabled or not lines.has(key) or (main and main.demo):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(last_said.get(key, -1000.0)) < GAPS.get(key, 1.2):
		return
	if voice.playing and not important:
		return
	last_said[key] = now
	var list: Array = lines[key]
	voice.stream = list[randi() % list.size()]
	voice.pitch_scale = randf_range(0.97, 1.03)
	voice.play()


## رد الوحدة حسب نوعها: مشاة أو مركبة
func unit_voice(u, action: String) -> void:
	if u == null:
		return
	var veh: bool = u.is_vehicle
	say(action + ("_veh" if veh else "_inf"))


func ui_sound(name: String) -> void:
	if not Sfx.enabled or not lines.has("ui_" + name):
		return
	ui.stream = lines["ui_" + name][0]
	ui.play()
