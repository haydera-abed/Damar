class_name Game
extends Node3D
## قلب اللعبة: يولّد الأرض، يدير الفرق والوحدات والمباني والتشييد والإنتاج،
## قدرات القائد والصاروخ الاستراتيجي، التحديد والأوامر.

static var saved_difficulty := 1
static var skip_menu := false
static var high_quality := true
## جودة الرسوم: 0 منخفضة، 1 متوسطة، 2 عالية (تُحفظ بين الجلسات)
static var quality := -1
const QUALITY_NAMES := ["منخفضة", "متوسطة", "عالية", "فائقة"]


## الجودة الفائقة متاحة فقط مع المُصيّر المتقدم (نسخة «ألترا» من اللعبة)
static func ultra_available() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"


static func max_quality() -> int:
	return 3 if ultra_available() else 2


static func load_quality() -> void:
	if quality >= 0:
		return
	var cf := ConfigFile.new()
	# أول تشغيل: الجودة المتوسطة، أو المنخفضة على الهواتف الضعيفة (ذاكرة قليلة أو أنوية قليلة)،
	# ثم تُضبط تلقائياً حسب سرعة الإطارات في المعركة حتى يغيّرها اللاعب بنفسه
	quality = 0 if low_end_device() else 1
	auto_quality = true
	if cf.load("user://settings.cfg") == OK and int(cf.get_value("gfx", "ver", 0)) >= 2:
		quality = int(cf.get_value("gfx", "quality", quality))
		auto_quality = bool(cf.get_value("gfx", "auto", false))
	quality = mini(quality, max_quality())
	high_quality = quality > 0


static var auto_quality := false


static func low_end_device() -> bool:
	if not OS.has_feature("mobile"):
		return false
	var mem: int = int(OS.get_memory_info().get("physical", 0))
	return OS.get_processor_count() <= 4 or (mem > 0 and mem < 3500000000)


static func save_quality(manual := true) -> void:
	if manual:
		auto_quality = false
	var cf := ConfigFile.new()
	cf.load("user://settings.cfg")
	cf.set_value("gfx", "quality", quality)
	cf.set_value("gfx", "auto", auto_quality)
	cf.set_value("gfx", "ver", 2)
	cf.save("user://settings.cfg")


## إعدادات اللاعب: مستوى الموسيقى والمؤثرات وسرعة الكاميرا (تُحفظ بين الجلسات)
static var music_vol := 0.8
static var sfx_vol := 1.0
static var cam_speed := 1.0
static var _settings_loaded := false


static func load_settings() -> void:
	if _settings_loaded:
		return
	_settings_loaded = true
	var cf := ConfigFile.new()
	if cf.load("user://settings.cfg") == OK:
		music_vol = float(cf.get_value("audio", "music", 0.8))
		sfx_vol = float(cf.get_value("audio", "sfx", 1.0))
		cam_speed = float(cf.get_value("input", "cam_speed", 1.0))
		vibration = bool(cf.get_value("input", "vibration", true))
	apply_audio_volumes()


static func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.load("user://settings.cfg")
	cf.set_value("audio", "music", music_vol)
	cf.set_value("audio", "sfx", sfx_vol)
	cf.set_value("input", "cam_speed", cam_speed)
	cf.set_value("input", "vibration", vibration)
	cf.save("user://settings.cfg")


## قناتا صوت منفصلتان: الموسيقى، والمؤثرات (مع الأصوات البشرية والواجهة)
static func ensure_buses() -> void:
	for bn in ["Music", "Effects"]:
		if AudioServer.get_bus_index(bn) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bn)
			AudioServer.set_bus_send(i, "Master")


static func apply_audio_volumes() -> void:
	ensure_buses()
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), linear_to_db(maxf(music_vol, 0.001)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Effects"), linear_to_db(maxf(sfx_vol, 0.001)))
static var saved_map := 0
static var saved_faction := 0
static var saved_teams := false       # في خرائط الأربعة: أنت وحليف ضد اثنين
static var campaign_mission := -1    # رقم مهمة الحملة الجارية (-1 = معركة حرة)
var mission: Dictionary = {}
var campaign: Campaign

const C := Data.CELL

var difficulty := 1
var map_index := 0
var map_def: Dictionary
var player_faction := 0
var team_mode := false
var structures: Array = []
var grid: MapGrid
var terrain: Terrain
var teams: Array[Team] = []
var units: Array = []
var buildings: Array = []
var selection: Array = []
var time := 0.0
var loading := false
static var pending_load := {}
static var tutorial_mode := false
var tutorial: Tutorial
var autosave_t := 60.0
var duel: Array = []        # اختبار توازن: نوع الوحدة، عددها، نوع الدفاع، عدده
var _duel_step := 0
var _duel_u: Array = []
var _duel_d: Array = []
## اللعب الجماعي عبر الواي فاي
var net_host := false        # هذا الجهاز يشغّل المعركة
var net_client := false      # هذا الجهاز يعرض لقطات المضيف ويرسل أوامره
var net_remote := false      # أمر وارد من عميل يُنفَّذ الآن عند المضيف
var ns: NetSync
var by_nid := {}
var next_nid := 1
var running := false
var demo := false             # معركة العرض خلف القائمة
static var trailer_played := false
var trailer: Trailer
var game_over := false
var fx: Fx
var audio: AudioDirector
var fog: Fog
var ais: Array[AI] = []
var hud: Hud
var icons: Icons
var input_ctrl: InputCtrl
var camera: Camera3D
var sun: DirectionalLight3D
var env_res: Environment
var world: Node3D
var ore_mm: MultiMesh
var ore_inst := {}
var ore_xf := {}
var ore_dirty := {}
var buckets := {}
var props: Array = []          # [node, cell]
var placing := ""
var place_dozers: Array = []
var targeting := ""            # artillery / airstrike / supply / silo / amove
var ghost: MeshInstance3D
var ghost_cell := Vector2i(-1, -1)
var ghost_ok_mat: StandardMaterial3D
var ghost_bad_mat: StandardMaterial3D
var fog_t := 0.0
var _victory_t := 2.0
var autotest := false
var autotest_limit := 1500.0
var enemy_faction := -1
var report_t := 0.0
var attack_msg_t := -100.0
var silo_warned := {}
var base_cells := [Vector2i(14, 80), Vector2i(80, 14)]
var shot_path := ""
var shot_time := 0.0
var shot_menu := false
var shot_done := false
var shot_base := false
var shot_dist := 40.0
var shot_showcase := false
var reveal_map := false
var shot_trailer := -1.0
var shot_preview := false
var shot_fxt := ""          # اختبار المؤثرات: boom=T أو nuke=T أو missile=T
var shot_fxt_t := 1.0
var shot_lay: Array = []
var shot_run := false
var shot_wait := 0.0
var shot_fx := false
var shot_at := Vector2(-1, -1)
var shot_frames := 40


func _ready() -> void:
	load_settings()
	difficulty = saved_difficulty
	autotest = "--autotest" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autotest-time="):
			autotest_limit = float(a.split("=")[1])
		elif a.begins_with("--map="):
			saved_map = int(a.split("=")[1])
		elif a.begins_with("--faction="):
			saved_faction = int(a.split("=")[1])
		elif a == "--teams":
			saved_teams = true
		elif a.begins_with("--shot-at="):
			var xy := a.split("=")[1].split(",")
			shot_at = Vector2(float(xy[0]), float(xy[1]))
		elif a.begins_with("--shot="):
			shot_path = a.split("=")[1]
		elif a.begins_with("--shot-time="):
			shot_time = float(a.split("=")[1])
		elif a == "--shot-menu":
			shot_menu = true
		elif a == "--shot-base":
			shot_base = true
		elif a == "--shot-showcase":
			shot_showcase = true
		elif a.begins_with("--shot-trailer="):
			shot_trailer = float(a.split("=")[1])
		elif a.begins_with("--shot-fxt="):
			var kv := a.split("=")[1].split(":")
			shot_fxt = kv[0]
			shot_fxt_t = float(kv[1])
		elif a == "--shot-preview":
			shot_preview = true
		elif a.begins_with("--difficulty="):
			saved_difficulty = int(a.split("=")[1])
			difficulty = saved_difficulty
		elif a.begins_with("--campaign="):
			campaign_mission = int(a.split("=")[1])
		elif a == "--reveal":
			reveal_map = true
		elif a.begins_with("--shot-wait="):
			shot_wait = float(a.split("=")[1])
		elif a.begins_with("--enemy-faction="):
			enemy_faction = int(a.split("=")[1])
		elif a == "--jet-test":
			jet_test = true
		elif a == "--tutorial":
			tutorial_mode = true
		elif a == "--save-test":
			save_test = true
		elif a == "--feature-test":
			feature_test = true
		elif a.begins_with("--quality="):
			quality = int(a.split("=")[1])
		elif a == "--shot-damage":
			shot_damage = true
		elif a == "--shot-defs":
			shot_defs = true
		elif a == "--shot-jets":
			shot_jets = true
		elif a == "--shot-pick":
			shot_pick = true
		elif a == "--super-test":
			super_test = true
		elif a == "--shot-run":
			shot_run = true
		elif a.begins_with("--shot-lay="):
			shot_showcase = true
			shot_lay = Array(a.split("=")[1].split(","))
		elif a.begins_with("--duel="):
			duel = a.split("=")[1].split(",")
			autotest = true
			reveal_map = true
		elif a == "--shot-fx":
			shot_fx = true
			shot_showcase = true
		elif a.begins_with("--shot-frames="):
			shot_frames = int(a.split("=")[1])
		elif a.begins_with("--shot-dist="):
			shot_dist = float(a.split("=")[1])
	if campaign_mission >= 0 and campaign_mission < Campaign.MISSIONS.size():
		mission = Campaign.MISSIONS[campaign_mission]
		saved_map = int(mission.map)
	else:
		campaign_mission = -1
	map_index = clampi(saved_map, 0, Maps.LIST.size() - 1)
	map_def = Maps.LIST[map_index]
	player_faction = saved_faction
	team_mode = saved_teams and map_def.players == 4
	base_cells = map_def.bases.duplicate()
	if not mission.is_empty():
		# المهمة تحدد القواعد المستخدمة وجيوشها وتحالفاتها
		base_cells = []
		for bi in mission.bases:
			base_cells.append(map_def.bases[bi])
		player_faction = int(mission.factions[0])
		difficulty = int(mission.difficulty)
		team_mode = false
		for ti in range(1, base_cells.size()):
			if int(mission.alliance[ti]) == int(mission.alliance[0]):
				team_mode = true
	var netm: bool = Net.in_match and not Net.setup.is_empty()
	if netm:
		net_host = Net.is_host()
		net_client = Net.is_client()
		team_mode = bool(Net.setup.teams)
		difficulty = int(Net.setup.difficulty)
		base_cells = []
		for i in int(Net.setup.n):
			base_cells.append(map_def.bases[Net.swap(i)])
		Net.game = self
	Data.MAP_W = map_def.get("size", 96)
	Data.MAP_H = map_def.get("size", 96)
	_build_environment()
	grid = MapGrid.new(Data.MAP_W, Data.MAP_H, C)
	fog = Fog.new(Data.MAP_W, Data.MAP_H)
	world = Node3D.new()
	add_child(world)
	fx = Fx.new()
	fx.main = self
	add_child(fx)
	audio = AudioDirector.new()
	audio.main = self
	add_child(audio)
	_generate_map()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in base_cells.size():
		var t := Team.new(i)
		t.faction = player_faction if i == 0 else rng.randi() % Data.FACTIONS.size()
		if i > 0 and enemy_faction >= 0:
			t.faction = enemy_faction
		# خرائط الأربعة بالفرق: أنت (0) مع الحليف (2) ضد (1) و(3)
		t.alliance = (i % 2) if team_mode else i
		if not mission.is_empty():
			t.faction = int(mission.factions[i])
			t.alliance = int(mission.alliance[i])
		if netm:
			t.faction = int(Net.setup.factions[Net.swap(i)])
			t.alliance = int(Net.setup.alliances[Net.swap(i)])
		teams.append(t)
	if netm:
		ns = NetSync.new(self)
		for si in structures.size():
			structures[si].nid = 1000000 + si
			by_nid[structures[si].nid] = structures[si]
	if not net_client:
		for i in teams.size():
			_spawn_start(i)
	if not mission.is_empty():
		teams[0].money = float(mission.get("money", teams[0].money))
	ghost_ok_mat = Models.mat(Color(0.3, 1.0, 0.4, 0.4), 1.0, 0.0, 0.0, true)
	ghost_bad_mat = Models.mat(Color(1.0, 0.25, 0.2, 0.4), 1.0, 0.0, 0.0, true)
	ghost = MeshInstance3D.new()
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.visible = false
	add_child(ghost)
	input_ctrl = InputCtrl.new()
	add_child(input_ctrl)
	input_ctrl.setup(self, camera)
	input_ctrl.center_on(grid.to_world(base_cells[0]) + Vector3(8, 0, -6))
	icons = Icons.new()
	add_child(icons)
	hud = Hud.new()
	hud.main = self
	add_child(hud)
	icons.finished.connect(hud.on_icons_ready)
	icons.build()
	if reveal_map:
		fog.reveal_all = true
	fog.update(self, 0)
	_apply_visibility()
	if not pending_load.is_empty():
		print("SAVETEST restoring")
		SaveGame.restore(self, pending_load)
		print("SAVETEST restored units=%d buildings=%d money=%d time=%.0f" % [units.size(), buildings.size(), int(teams[0].money), time])
		pending_load = {}
		fog.update(self, 0)
		_apply_visibility()
	if shot_path != "":
		if shot_preview:
			_preview_shot.call_deferred()
			return
		if shot_fxt != "":
			_fx_test.call_deferred()
			return
		if shot_menu or shot_trailer >= 0.0:
			start_demo(shot_trailer >= 0.0)
			if "--shot-campaign" in OS.get_cmdline_user_args():
				hud.show_campaign(true)
			_shot_when_trailer.call_deferred()
			return
		autotest = true
		autotest_limit = 1e9
		Engine.time_scale = 5.0
		start_game()
	elif autotest:
		fog.reveal_all = true
		Engine.time_scale = 6.0
		start_game()
	elif skip_menu:
		start_game()
	else:
		start_demo(not trailer_played)


func _notification(what: int) -> void:
	# حفظ عند إغلاق اللعبة أو انتقالها للخلفية (مكالمة، تطبيق آخر)
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		if running and not game_over and not autotest and not demo and mission.is_empty() and shot_path == "" and not (net_host or net_client):
			SaveGame.write(self)
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and running and not game_over:
		if placing != "" or targeting != "":
			cancel_modes()
		else:
			toggle_pause()


# ------------------------------------------------------------------ البيئة والخريطة

func _build_environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	var th: Dictionary = Maps.THEMES[map_def.theme]
	sm.sky_top_color = th.sky_top
	sm.sky_horizon_color = th.horizon
	sm.ground_horizon_color = Color(0.7, 0.62, 0.5)
	sm.ground_bottom_color = Color(0.35, 0.3, 0.24)
	sm.sun_angle_max = 20.0
	sky.sky_material = sm
	# سماء حقيقية مصوّرة (HDRI من Poly Haven): تعطي إضاءة محيطة وانعكاسات واقعية
	var hdri_path := "res://assets/sky/%s.hdr" % th.get("hdri", "")
	if ResourceLoader.exists(hdri_path):
		var pm := PanoramaSkyMaterial.new()
		pm.panorama = load(hdri_path)
		pm.energy_multiplier = th.get("hdri_energy", 1.0)
		sky.sky_material = pm
		sky.radiance_size = Sky.RADIANCE_SIZE_128
		sky.process_mode = Sky.PROCESS_MODE_QUALITY
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.48
	e.ambient_light_sky_contribution = 0.85
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 0.95
	e.tonemap_white = 6.0
	e.glow_enabled = true
	e.glow_intensity = 0.3
	e.glow_bloom = 0.03
	e.fog_enabled = true
	e.fog_light_color = th.fog
	e.fog_density = 0.0009
	e.fog_sky_affect = 0.3
	e.adjustment_enabled = true
	e.adjustment_contrast = 1.1
	e.adjustment_saturation = 0.98
	# تدرّج لوني سينمائي: ظلال تميل للزرقة الخفيفة وإضاءات دافئة
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.03, 0.06))
	grad.set_color(1, Color(1.0, 0.98, 0.93))
	grad.add_point(0.25, Color(0.2, 0.22, 0.25))
	grad.add_point(0.6, Color(0.62, 0.6, 0.56))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	gt.width = 256
	e.adjustment_color_correction = gt
	env.environment = e
	env_res = e
	add_child(env)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 36, 0)     # ظلال أطول قليلاً تعطي عمقاً وتربط الأجسام بالأرض
	sun.light_energy = 1.45
	sun.light_color = th.sun
	sun.shadow_enabled = true
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.0     # انحياز أقل = لا "طفو" للأجسام فوق ظلالها
	sun.directional_shadow_max_distance = 110.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)
	apply_quality()
	camera = Camera3D.new()
	camera.attributes = CameraAttributesPractical.new()
	camera.fov = 38.0
	camera.far = 500.0
	add_child(camera)


## جودة الرسوم:
## منخفضة: بلا ظلال ولا ضباب ولا توهج، ودقة عرض أقل (للهواتف الضعيفة)
## متوسطة: ظلال وتوهج ومضاد تعرّج خفيف
## عالية: ظلال أدق وأنعم بثلاثة مستويات، تنعيم 4x، توهج أقوى للانفجارات، وظلال تلامس تحت الوحدات
func apply_quality() -> void:
	load_quality()
	high_quality = quality > 0
	var vp := get_viewport()
	# الجودة الفائقة: ظلال محيطية، إضاءة منعكسة بين الأسطح، انعكاسات، وضباب حجمي بأشعة شمس مرئية
	var ultra := quality == 3
	# SSAO يعمل فقط في عارض Forward+ (نسخة ألترا): نفعّله من الجودة العالية فيها
	var fplus := RenderingServer.get_current_rendering_method() == "forward_plus"
	env_res.ssao_enabled = ultra or (fplus and quality >= 2)
	env_res.ssao_radius = 1.2
	env_res.ssao_intensity = 2.6
	env_res.ssao_light_affect = 0.15
	env_res.ssao_power = 1.4
	env_res.ssao_detail = 0.6
	env_res.ssil_enabled = ultra
	env_res.ssil_radius = 6.0
	env_res.ssil_intensity = 0.8
	env_res.ssr_enabled = ultra
	env_res.ssr_max_steps = 48
	env_res.volumetric_fog_enabled = ultra
	env_res.volumetric_fog_density = 0.006
	env_res.volumetric_fog_albedo = env_res.fog_light_color
	env_res.volumetric_fog_anisotropy = 0.6
	env_res.volumetric_fog_length = 160.0
	env_res.volumetric_fog_sky_affect = 0.2
	sun.light_volumetric_fog_energy = 1.4
	vp.use_taa = ultra
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if ultra else vp.screen_space_aa
	sun.shadow_enabled = quality > 0
	env_res.fog_enabled = quality > 0
	env_res.glow_enabled = quality > 0
	env_res.glow_intensity = 0.45 if quality >= 2 else 0.3
	env_res.glow_bloom = 0.06 if quality >= 2 else 0.03
	env_res.glow_hdr_threshold = 1.25 if quality >= 2 else 1.4
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_2X][quality]
	vp.scaling_3d_scale = 0.8 if quality == 0 else 1.0
	vp.anisotropic_filtering_level = Viewport.ANISOTROPY_4X if quality >= 2 else Viewport.ANISOTROPY_2X
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if quality >= 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_blur = 1.6 if quality >= 2 else 1.0
	# ظلال ناعمة واقعية (تتسع حوافها مع البعد عن الجسم وتبقى حادة عند نقطة التلامس)
	var mobile := OS.has_feature("mobile")
	# ظلال PCSS (حواف ناعمة متغيرة) مكلفة: على الهاتف للجودة الفائقة فقط
	sun.light_angular_distance = 0.6 if quality >= (3 if mobile else 2) else 0.0
	# دقة خريطة الظلال: 4096 على الحاسوب، و2048 على الهاتف (توفير ذاكرة الرسوم والبطارية)، و1024 للمتوسطة على الهاتف
	RenderingServer.directional_shadow_atlas_set_size((2048 if quality >= 2 else 1024) if mobile else (4096 if quality >= 2 else 2048), true)
	if mobile and quality < 3:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	# SSAO بنصف الدقة وجودة منخفضة على الهاتف: نفس العمق تقريباً بربع الكلفة
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_LOW if mobile else RenderingServer.ENV_SSAO_QUALITY_MEDIUM,
		mobile, 0.5, 2, 50.0, 300.0)
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH if quality >= 2 else RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	get_tree().call_group("contact_shadow", "set_visible", quality > 0)
	_apply_vegetation_quality()
	if terrain and terrain.material:
		terrain.material.set_shader_parameter("hq", quality > 0)


## ضبط الجودة تلقائياً: إن بقيت سرعة الإطارات منخفضة في المعركة تُخفَّض الجودة درجة (مرتين على الأكثر)
var _aq_t := 0.0
var _aq_frames := 0
var _aq_last := 0


func _auto_quality_tick(delta: float) -> void:
	if not Game.auto_quality or Game.quality <= 0 or shot_path != "" or autotest or demo:
		return
	_aq_t += delta
	var f := Engine.get_frames_drawn()
	if _aq_t < 6.0:
		_aq_last = f     # تجاهل الثواني الأولى (تحميل الخامات والمؤثرات)
		return
	if _aq_t >= 18.0:
		var fps := (f - _aq_last) / 12.0
		_aq_t = 0.0
		if fps < 22.0:
			Game.quality -= 1
			Game.save_quality(false)
			apply_quality()
			hud.msg("خُفّضت جودة الرسوم تلقائياً إلى «%s» لتكون اللعبة أنعم (يمكن تغييرها من الإعدادات)" % Game.QUALITY_NAMES[Game.quality], Color(1, 0.85, 0.4))


func toggle_quality() -> void:
	load_quality()
	quality = (quality + 1) % (max_quality() + 1)
	save_quality()
	apply_quality()


func _multimesh(mesh: Mesh, m: Material, xfs: Array, cols: Array) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		mm.set_instance_color(i, cols[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = m
	world.add_child(mi)
	return mm


func ground_y(x: float, z: float) -> float:
	return terrain.height(x, z)


func _generate_map() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261129
	var size := Vector2(Data.MAP_W, Data.MAP_H) * C
	terrain = Terrain.new(size)
	rng.seed = int(map_def.seed)
	# الطرق والمناطق المسطحة (القواعد، حقول الإمداد، المباني المدنية) والنهر من تعريف الخريطة
	terrain.roads = map_def.roads.duplicate()
	terrain.mountains = map_def.mountains
	terrain.theme = Maps.THEMES[map_def.theme]
	terrain.river = map_def.get("river", [])
	terrain.bridges = map_def.get("bridges", [])
	terrain.lakes = map_def.get("lakes", [])
	var center := size * 0.5
	for bc in base_cells:
		var bp := Vector2(bc) * C
		terrain.keep_zones.append([bp + (center - bp).normalized() * 5.0, 36.0])
	var fields: Array = map_def.fields
	for f in fields:
		terrain.keep_zones.append([Vector2(f[0]) * C, (f[1] as float) * C + 4.0])
	for st in map_def.get("structures", []) + map_def.get("oil", []).map(func(c) -> Array: return ["oil", c]):
		var sz: Vector2i = Data.STRUCTURES[st[0]].size
		terrain.keep_zones.append([(Vector2(st[1]) + Vector2(sz) * 0.5) * C, maxf(sz.x, sz.y) * C * 0.6 + 2.0])
	terrain.generate(int(map_def.seed))
	terrain.mark_blocked(grid)
	terrain.build_mask()
	world.add_child(terrain.build_mesh(fog.tex))
	world.add_child(terrain.build_skirt())
	if not terrain.river.is_empty() or not terrain.lakes.is_empty():
		_build_river()
	# حقول الموارد
	for f in fields:
		var c: Vector2i = f[0]
		var r: float = f[1]
		var ri := int(ceil(r))
		for y in range(-ri, ri + 1):
			for x in range(-ri, ri + 1):
				var p := c + Vector2i(x, y)
				var d := Vector2(x, y).length()
				if grid.is_free(p) and d <= r * rng.randf_range(0.7, 1.05):
					var amt: float = f[2] * (1.0 - d / r * 0.5)
					grid.ore[grid.idx(p)] = amt
					grid.ore_init[grid.idx(p)] = amt
	# المباني المدنية وآبار النفط
	for st in map_def.get("structures", []):
		_place_structure(st[0], st[1])
	for c in map_def.get("oil", []):
		_place_structure("oil", c)
	if map_def.get("palms", false) and not ResourceLoader.exists("res://assets/trees/palm.glb"):
		_place_palms(rng)
	_place_trees(rng)
	for i in range(1, base_cells.size()):
		if not grid.connected(base_cells[0] + Vector2i(0, 0), base_cells[i]):
			push_warning("map %s: base %d not connected" % [map_def.name, i])

	# صخور الزينة على أطراف الجبال وبعض الحصى في السهل
	var rock_xf: Array = []
	var rock_col: Array = []
	var tries := 0
	var rock_n := int(420 * Data.MAP_W * Data.MAP_H / (96.0 * 96.0))
	while rock_xf.size() < rock_n and tries < rock_n * 15:
		tries += 1
		var x := rng.randf_range(4, size.x - 4)
		var z := rng.randf_range(4, size.y - 4)
		var rd := terrain.ridge_at(x, z)
		var big := rd > 0.12 and rd < 0.75
		if not big and rng.randf() > 0.12:
			continue
		var c := grid.to_cell(Vector3(x, 0, z))
		if not big and (not grid.is_free(c) or grid.ore_at(c) > 0.0 or _near_base(c, 18)):
			continue
		# الصخور الكبيرة بعيدة عن مواقع القواعد: تسوية الأرض للمباني كانت تتركها معلقة في الهواء
		if big and _near_base(c, 10):
			continue
		if not terrain.lakes.is_empty() and terrain.lake_dist(Vector2(x, z)) < 1.0:
			continue
		var s := rng.randf_range(1.2, 3.2) if big else rng.randf_range(0.3, 0.7)
		var sc := Vector3(s * rng.randf_range(0.8, 1.3), s * rng.randf_range(0.5, 1.0), s * rng.randf_range(0.8, 1.3))
		var b := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.25, 0.25))
		# على المنحدر: الصخرة تُغرس عند أخفض نقطة تحت حافتها وإلا بقي طرفها السفلي معلقاً في الهواء
		var fr := maxf(sc.x, sc.z) * 0.8
		var hc := terrain.height(x, z)
		var gy := hc
		for k in 8:
			var a := k * TAU / 8.0
			gy = minf(gy, terrain.height(x + cos(a) * fr, z + sin(a) * fr))
		# بين المركز وأخفض نقطة: لا تعلق في الهواء ولا تختفي داخل الجبل
		gy = lerpf(gy, hc, 0.4) - s * 0.08
		rock_xf.append(Transform3D(b.scaled(sc), Vector3(x, gy, z)))
		rock_col.append(Color(1, 1, 1).darkened(rng.randf_range(0.0, 0.25)))
	var rm := ShaderMaterial.new()
	rm.shader = load("res://shaders/rock.gdshader")
	rm.set_shader_parameter("rock_d", Models.tex("rock_boulder_dry", "diff"))
	rm.set_shader_parameter("rock_n", Models.tex("rock_boulder_dry", "nor"))
	rm.set_shader_parameter("fog_tex", fog.tex)
	rm.set_shader_parameter("map_size", size)
	var half := rock_xf.size() / 2
	rock_mms = [_multimesh(Models.rock_mesh(3), rm, rock_xf.slice(0, half), rock_col.slice(0, half)),
		_multimesh(Models.rock_mesh(8), rm, rock_xf.slice(half), rock_col.slice(half))]
	# الإمداد: منصات صناديق عسكرية حقيقية تتحول إلى صناديق ثم كومة صغيرة مع الجمع
	if _place_supply_models(rng):
		_place_props(rng)
		_place_vegetation(rng)
		return
	var ore_xfs: Array = []
	var ore_cols: Array = []
	var crate_cols := [Color(0.42, 0.44, 0.3), Color(0.5, 0.45, 0.32), Color(0.36, 0.4, 0.33), Color(0.55, 0.5, 0.38)]
	for i in grid.w * grid.h:
		if grid.ore[i] <= 0.0:
			continue
		var cp := grid.to_world(Vector2i(i % grid.w, i / grid.w))
		var list: Array = []
		var n := 2 + int(grid.ore[i] / 400.0)
		for k in n:
			var big := rng.randf() < 0.5
			var s := Vector3(1.1, 0.75, 0.8) if big else Vector3(0.7, 0.55, 0.7)
			var off := Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5))
			var pos := cp + off
			var stack := k / 2
			pos.y = terrain.height(pos.x, pos.z) + s.y * 0.5 + stack * 0.62
			var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(-0.4, 0.4) + (PI / 2 if k % 2 else 0.0)).scaled(s), pos)
			list.append(ore_xfs.size())
			ore_xf[ore_xfs.size()] = xf
			ore_xfs.append(xf)
			ore_cols.append(crate_cols[rng.randi() % crate_cols.size()])
		ore_inst[i] = list
	var om := ShaderMaterial.new()
	om.shader = load("res://shaders/tri_fog.gdshader")
	om.set_shader_parameter("albedo_tex", Models.tex("metal_plate", "diff"))
	om.set_shader_parameter("normal_tex", Models.tex("metal_plate", "nor"))
	om.set_shader_parameter("fog_tex", fog.tex)
	om.set_shader_parameter("map_size", size)
	ore_mm = _multimesh(Models.box_mesh(Vector3.ONE), om, ore_xfs, ore_cols)
	_place_props(rng)
	_place_vegetation(rng)


const SUPPLY_KINDS := ["supply_pallet", "supply_crates", "supply_pile"]
const SUPPLY_HEIGHT := [1.7, 1.25, 0.75]
var ore_models := false
var ore_mms: Array = []          # MultiMesh لكل شكل
var ore_vxf: Array = [[], [], []] # تحويلات كل شكل
var ore_cells := {}               # خلية → {slots, base}


func _place_supply_models(rng: RandomNumberGenerator) -> bool:
	var assets: Array = []
	for v in 3:
		var a := _tree_asset(SUPPLY_KINDS[v], "res://assets/supplies/%s.glb" % SUPPLY_KINDS[v], SUPPLY_HEIGHT[v], 0.0)
		if a.is_empty():
			return false
		assets.append(a)
	for i in grid.w * grid.h:
		if grid.ore[i] <= 0.0:
			continue
		var cp := grid.to_world(Vector2i(i % grid.w, i / grid.w))
		var pos := cp + Vector3(rng.randf_range(-0.25, 0.25), 0, rng.randf_range(-0.25, 0.25))
		pos.y = terrain.height(pos.x, pos.z) - 0.05
		# صفوف مرتبة كمستودع ميداني مع انحراف بسيط
		var yaw := rng.randi_range(0, 3) * PI * 0.5 + rng.randf_range(-0.18, 0.18)
		var amt: float = grid.ore_init[i]
		var base := 3 if amt >= 550.0 else (2 if amt >= 420.0 else 1)
		var slots: Array = []
		for v in 3:
			var sc := rng.randf_range(0.9, 1.1)
			var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), pos) * (assets[v].norm as Transform3D)
			slots.append(ore_vxf[v].size())
			ore_vxf[v].append(xf)
		ore_cells[i] = {"slots": slots, "base": base}
		ore_dirty[i] = true
	for v in 3:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = assets[v].mesh
		mm.instance_count = ore_vxf[v].size()
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		world.add_child(mi)
		ore_mms.append(mm)
	ore_models = true
	_flush_ore()
	return true


func _place_structure(kind: String, o: Vector2i) -> void:
	var sz: Vector2i = Data.STRUCTURES[kind].size
	for y in sz.y:
		for x in sz.x:
			var c := o + Vector2i(x, y)
			if not grid.is_free(c) or grid.ore_at(c) > 0.0:
				push_warning("structure %s at %s blocked" % [kind, o])
				return
	var s := Structure.new()
	var y := _ground_level(o, sz)
	s.setup(self, kind, o, y)
	world.add_child(s)
	_settle(s, o, sz, y)
	structures.append(s)
	for yy in sz.y:
		for xx in sz.x:
			grid.set_block(o + Vector2i(xx, yy), MapGrid.BUILDING)


## سطح الماء والجسور
func _build_river() -> void:
	var size := Vector2(Data.MAP_W, Data.MAP_H) * C
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	pm.subdivide_width = 24
	pm.subdivide_depth = 24
	water.mesh = pm
	water.position = Vector3(size.x * 0.5, -0.9, size.y * 0.5)
	var wm := ShaderMaterial.new()
	wm.shader = load("res://shaders/water.gdshader")
	wm.set_shader_parameter("fog_tex", fog.tex)
	wm.set_shader_parameter("map_size", size)
	if map_def.get("ice", false):
		wm.set_shader_parameter("ice", true)
	water.material_override = wm
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(water)
	# جسر خرساني: سطح أسفلتي فوق مستوى الأرض قليلاً، عوارض جانبية تنزل إلى الماء، دعامات، ودرابزين
	var deck := Models.tmat("asphalt_02", Color(0.55, 0.55, 0.55), 0.6, 0.0)
	var conc := Models.concrete(Models.CONCRETE.darkened(0.15))
	var dark := Models.concrete(Models.CONCRETE.darkened(0.4))
	var rail := Models.tmat("metal_plate", Color(0.5, 0.52, 0.5), 0.8, 0.6)
	var stripe := Models.mat(Color(0.95, 0.85, 0.35), 0.6, 0.0)
	for b: Vector2 in terrain.bridges:
		var n := Node3D.new()
		n.position = Vector3(b.x, 0.0, b.y)
		var span := (Terrain.RIVER_W + 6.0) * 2.0
		var top := 0.47
		Models.bx(n, Vector3(span, 0.3, 7.6), Vector3(0, top - 0.15, 0), deck)
		# خط أصفر في المنتصف
		for i in int(span / 3.0):
			Models.bx(n, Vector3(1.4, 0.02, 0.16), Vector3(-span * 0.5 + 1.5 + i * 3.0, top + 0.01, 0), stripe)
		for z in [-1.0, 1.0]:
			# حافة الرصيف والعارضة الجانبية حتى الماء
			Models.bx(n, Vector3(span, 0.3, 0.6), Vector3(0, top + 0.15, z * 3.95), conc)
			Models.bx(n, Vector3(span, 2.0, 0.5), Vector3(0, top - 1.15, z * 3.85), dark)
			# درابزين: أعمدة وقضيبان
			var posts := int(span / 2.0)
			for i in posts + 1:
				Models.bx(n, Vector3(0.12, 0.9, 0.12), Vector3(-span * 0.5 + i * span / posts, top + 0.75, z * 3.95), rail)
			Models.bx(n, Vector3(span, 0.08, 0.1), Vector3(0, top + 1.15, z * 3.95), rail)
			Models.bx(n, Vector3(span, 0.06, 0.08), Vector3(0, top + 0.75, z * 3.95), rail)
		# دعامات في النهر
		for x in [-span * 0.18, span * 0.18]:
			Models.bx(n, Vector3(1.6, 3.4, 8.4), Vector3(x, top - 2.0, 0), conc)
			Models.bx(n, Vector3(2.0, 0.4, 8.8), Vector3(x, -1.0, 0), dark)
		# كتل الطرفين
		for x in [-span * 0.5, span * 0.5]:
			Models.bx(n, Vector3(1.0, 1.2, 8.6), Vector3(x, top - 0.5, 0), conc)
		world.add_child(n)


## نخيل للواحة
func _place_palms(rng: RandomNumberGenerator) -> void:
	var trunks: Array = []
	var leaves: Array = []
	var white: Array = []
	var leaf_col: Array = []
	var tries := 0
	while trunks.size() < 70 and tries < 3000:
		tries += 1
		var p := Vector2(rng.randf_range(6, terrain.size.x - 6), rng.randf_range(6, terrain.size.y - 6))
		var rd := minf(terrain.river_dist(p), terrain.lake_dist(p) + Terrain.RIVER_W)
		if rd < Terrain.RIVER_W + 2.0 or rd > 26.0 or terrain.on_bridge(p):
			continue
		var c := grid.to_cell(Vector3(p.x, 0, p.y))
		if not grid.is_free(c) or grid.ore_at(c) > 0.0:
			continue
		var h := rng.randf_range(4.0, 6.5)
		var lean := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.05, 0.2))
		var base := Vector3(p.x, terrain.height(p.x, p.y), p.y)
		trunks.append(Transform3D(lean.scaled(Vector3(1, h / 4.0, 1)), base + lean * Vector3(0, h * 0.5, 0)))
		white.append(Color(1, 1, 1))
		var top: Vector3 = base + lean * Vector3(0, h, 0)
		for k in 6:
			var yaw := k * TAU / 6.0 + rng.randf() * 0.4
			var fb := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, 0.5)
			leaves.append(Transform3D(fb, top + fb * Vector3(0, 0, 1.3)))
			leaf_col.append(Color(0.13, 0.22, 0.07).lerp(Color(0.2, 0.26, 0.08), rng.randf()))
	if trunks.is_empty():
		return
	var tm := Models.tmat("metal_plate", Color(0.45, 0.33, 0.2), 1.5, 0.0)
	_multimesh(Models.cyl_mesh(0.16, 0.24, 4.0, 7), tm, trunks, white)
	var lm := StandardMaterial3D.new()
	lm.vertex_color_use_as_albedo = true
	lm.roughness = 0.8
	lm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_multimesh(Models.box_mesh(Vector3(0.7, 0.05, 2.8)), lm, leaves, leaf_col)


## الأشجار: غابات كثيفة لا تُعبر (تحجب الخلايا) وأشجار متفرقة للزينة، بنماذج حقيقية حسب البيئة
const TREE_HEIGHT := {"pine": 11.0, "snow_pine": 10.0, "oak": 8.5, "palm": 8.0, "dead_tree": 6.5, "bush": 1.6}
const THEME_TREES := {"desert": ["dead_tree", "bush"], "oasis": ["palm", "bush"], "city": ["oak", "bush", "dead_tree"],
	"snow": ["snow_pine", "dead_tree"]}
var tree_count := 0


func _tree_asset(kind: String, path := "", height := 0.0, sway := -1.0) -> Dictionary:
	if path == "":
		path = "res://assets/trees/%s.glb" % kind
	if not ResourceLoader.exists(path):
		return {}
	var root: Node3D = (load(path) as PackedScene).instantiate()
	var mi: MeshInstance3D = null
	var stack: Array = [root]
	while not stack.is_empty() and mi == null:
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			mi = n
		stack.append_array(n.get_children())
	if mi == null:
		root.free()
		return {}
	var mesh: Mesh = mi.mesh
	var xf := Models._rel_xform(mi, root)
	var aabb := xf * mesh.get_aabb()
	var mats: Array = []
	for i in mesh.get_surface_count():
		var src := mi.get_active_material(i)
		var sm := ShaderMaterial.new()
		sm.shader = preload("res://shaders/tree.gdshader")
		sm.set_shader_parameter("fog_tex", fog.tex)
		sm.set_shader_parameter("map_size", terrain.size)
		if src is BaseMaterial3D:
			var b := src as BaseMaterial3D
			sm.set_shader_parameter("albedo_tex", b.albedo_texture)
			sm.set_shader_parameter("tint", b.albedo_color)
			if b.normal_enabled and b.normal_texture:
				sm.set_shader_parameter("normal_tex", b.normal_texture)
				sm.set_shader_parameter("use_normal", true)
		sm.set_shader_parameter("sway", sway if sway >= 0.0 else (0.0 if kind == "dead_tree" else 1.0))
		sm.set_shader_parameter("height", height if height > 0.0 else TREE_HEIGHT.get(kind, 8.0))
		mats.append(sm)
	root.free()
	if mesh is ArrayMesh:
		mesh = mesh.duplicate()
		for i in mats.size():
			(mesh as ArrayMesh).surface_set_material(i, mats[i])
	var h := maxf(aabb.size.y, 0.01)
	var s: float = (height if height > 0.0 else TREE_HEIGHT.get(kind, 8.0)) / h
	# تحويل يجعل قاعدة الشجرة عند الأصل وبالارتفاع المطلوب
	var c := aabb.get_center()
	var norm := Transform3D(Basis().scaled(Vector3.ONE * s), Vector3(-c.x, -aabb.position.y, -c.z) * s) * xf
	return {"mesh": mesh, "mats": mats, "norm": norm}


func _tree_ok(p: Vector2, kind: String, dense: bool) -> bool:
	var size := terrain.size
	if p.x < 6 or p.y < 6 or p.x > size.x - 6 or p.y > size.y - 6:
		return false
	var cell := grid.to_cell(Vector3(p.x, 0, p.y))
	if not grid.is_free(cell) or grid.ore_at(cell) > 0.0 or _near_base(cell, 22 if dense else 14):
		return false
	if terrain._road_dist(p) < (6.0 if kind != "bush" else 4.0) or terrain.on_bridge(p):
		return false
	if not terrain.river.is_empty() and terrain.river_dist(p) < Terrain.RIVER_W + 2.5:
		return false
	if not terrain.lakes.is_empty() and terrain.lake_dist(p) < 2.5:
		return false
	if terrain.ridge_at(p.x, p.y) > 0.5:
		return false
	for z in terrain.keep_zones:
		if p.distance_to(z[0]) < float(z[1]) * (0.8 if dense else 0.55):
			return false
	return true


func _place_trees(rng: RandomNumberGenerator) -> void:
	var th: Dictionary = Maps.THEMES[map_def.theme]
	var kinds: Array = th.get("trees", THEME_TREES.get(map_def.theme, []))
	var assets := {}
	for k in kinds:
		var a := _tree_asset(k)
		if not a.is_empty():
			assets[k] = a
	if assets.is_empty():
		return
	var tall: Array = assets.keys().filter(func(k) -> bool: return k != "bush")
	if tall.is_empty():
		tall = assets.keys()
	var xfs := {}
	for k in assets:
		xfs[k] = []
	var blocked := {}
	var size := terrain.size
	var plan: Array = []   # [p, kind, dense]
	# الغابات الكثيفة
	for f in map_def.get("forests", []):
		var ctr: Vector2 = f[0]
		var r: float = f[1]
		var count := int(r * r * PI / 18.0 * float(f[2]))
		for i in count:
			var a := rng.randf() * TAU
			var d := sqrt(rng.randf()) * r
			var p := ctr + Vector2(cos(a), sin(a) * 0.85) * d
			var kind: String = tall[rng.randi() % tall.size()]
			if assets.has("bush") and rng.randf() < 0.2:
				kind = "bush"
			plan.append([p, kind, true])
	# أشجار متفرقة في مجموعات صغيرة
	var scatter := int(float(map_def.get("scatter_trees", 40)) * Data.MAP_W * Data.MAP_H / (96.0 * 96.0))
	var keys: Array = assets.keys()
	for i in scatter:
		var p := Vector2(rng.randf_range(6, size.x - 6), rng.randf_range(6, size.y - 6))
		var kind: String = keys[rng.randi() % keys.size()]
		if kind == "palm" and (not terrain.river.is_empty() or not terrain.lakes.is_empty()) \
				and minf(terrain.river_dist(p) - Terrain.RIVER_W, terrain.lake_dist(p)) > 26.0:
			continue
		for k in rng.randi_range(1, 3):
			plan.append([p + Vector2(rng.randf_range(-4, 4), rng.randf_range(-4, 4)), kind, false])
	for e in plan:
		var p: Vector2 = e[0]
		var kind: String = e[1]
		if not _tree_ok(p, kind, e[2]):
			continue
		var s := rng.randf_range(0.75, 1.25)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.1), s))
		var y := terrain.height(p.x, p.y) - 0.15
		xfs[kind].append(Transform3D(b, Vector3(p.x, y, p.y)) * assets[kind].norm)
		if e[2] and kind != "bush":
			blocked[grid.to_cell(Vector3(p.x, 0, p.y))] = true
	# الأشجار الكثيفة تحجب الحركة، مع إبقاء القواعد متصلة
	for cell in blocked:
		grid.set_block(cell, MapGrid.TERRAIN)
	for i in range(1, base_cells.size()):
		if not grid.connected(base_cells[0], base_cells[i]):
			push_warning("trees cut base %d; unblocking forests" % i)
			for cell in blocked:
				grid.set_block(cell, MapGrid.FREE)
			break
	for k in assets:
		var list: Array = xfs[k]
		if list.is_empty():
			continue
		var a: Dictionary = assets[k]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = a.mesh
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		world.add_child(mi)
		tree_count += list.size()
	print("trees: %d (%d blocking)" % [tree_count, blocked.size()])


func _near_base(c: Vector2i, r: float) -> bool:
	for b in base_cells:
		if Vector2(c - b).length() < r:
			return true
	return false


## براميل وصناديق عسكرية وإطارات (Poly Haven CC0) حول الساحة
var vegetation: Array = []


## صورة خصلة عشب: أوراق رفيعة مدببة تتفرع من القاعدة
func _grass_texture() -> Texture2D:
	var W := 64
	var img := Image.create_empty(W, W, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var r := RandomNumberGenerator.new()
	r.seed = 99
	for b in 16:
		var x0 := r.randf_range(18, 46)
		var lean := r.randf_range(-0.45, 0.45)
		var h := r.randf_range(30, 62)
		var wid := r.randf_range(1.6, 2.6)
		for y in int(h):
			var k := float(y) / h
			var cx := x0 + lean * y + lean * y * k * 0.6
			var half := wid * (1.0 - k)
			for x in range(int(cx - half - 1), int(cx + half + 2)):
				if x < 0 or x >= W:
					continue
				if absf(x - cx) <= half + 0.3:
					var c := Color(0.85, 0.85, 0.8).lerp(Color(1, 1, 0.9), k) * r.randf_range(0.85, 1.0)
					img.set_pixel(x, W - 1 - y, Color(c.r, c.g, c.b, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## خصلة: ثلاثة مستويات متقاطعة
func _tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var a := i * PI / 3.0
		var d := Vector3(cos(a), 0, sin(a)) * 0.5
		var v := [-d, d, d + Vector3(0, 1, 0), -d + Vector3(0, 1, 0)]
		var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_uv(uv[idx])
			st.add_vertex(v[idx])
	return st.commit()


## غطاء نباتي وحصى حسب البيئة: عشب جاف في الصحراء، أخضر كثيف في الواحة، أعشاب ضارة في المدينة
func _place_vegetation(rng: RandomNumberGenerator) -> void:
	var theme: String = map_def.theme
	var cfg := {"desert": [2200, Color(0.78, 0.66, 0.42), Color(0.62, 0.55, 0.36)],
		"oasis": [5200, Color(0.42, 0.55, 0.22), Color(0.6, 0.62, 0.3)],
		"city": [1100, Color(0.55, 0.55, 0.32), Color(0.68, 0.6, 0.4)],
		"snow": [700, Color(0.7, 0.62, 0.45), Color(0.55, 0.5, 0.4)],
		"forest": [6500, Color(0.3, 0.42, 0.16), Color(0.46, 0.5, 0.22)],
		"grassland": [7500, Color(0.42, 0.56, 0.2), Color(0.62, 0.62, 0.28)],
		"dunes": [900, Color(0.8, 0.68, 0.44), Color(0.64, 0.56, 0.36)],
		"alpine": [500, Color(0.68, 0.62, 0.48), Color(0.52, 0.5, 0.42)]}
	var c: Array = cfg.get(theme, cfg.desert).duplicate()
	# الكثافة نفسها على الخرائط الكبيرة
	c[0] = int(c[0] * Data.MAP_W * Data.MAP_H / (96.0 * 96.0))
	var xfs: Array = []
	var cols: Array = []
	var pebbles: Array = []
	var pcols: Array = []
	var world_size := Vector2(Data.MAP_W, Data.MAP_H) * Data.CELL
	var tries := 0
	while xfs.size() < int(c[0]) and tries < int(c[0]) * 6:
		tries += 1
		# خصلات متجمعة في بقع طبيعية
		var p := Vector2(rng.randf_range(4, world_size.x - 4), rng.randf_range(4, world_size.y - 4))
		var cell := grid.to_cell(Vector3(p.x, 0, p.y))
		if not grid.is_free(cell) or grid.ore_at(cell) > 0.0 or _near_base(cell, 9):
			continue
		if terrain._road_dist(p) < 3.5:
			continue
		var n := rng.randi_range(2, 6)
		for k in n:
			var q := p + Vector2(rng.randf_range(-1.8, 1.8), rng.randf_range(-1.8, 1.8))
			var y := terrain.height(q.x, q.y)
			var s := rng.randf_range(0.35, 0.75) * (1.25 if theme == "oasis" else 1.0)
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.3, s, s * 1.3))
			xfs.append(Transform3D(b, Vector3(q.x, y - 0.03, q.y)))
			cols.append((c[1] as Color).lerp(c[2], rng.randf()))
		if rng.randf() < 0.45:
			var q2 := p + Vector2(rng.randf_range(-2.5, 2.5), rng.randf_range(-2.5, 2.5))
			var s2 := rng.randf_range(0.08, 0.22)
			pebbles.append(Transform3D(Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU).scaled(Vector3(s2, s2 * 0.6, s2)),
				Vector3(q2.x, terrain.height(q2.x, q2.y) + s2 * 0.1, q2.y)))
			pcols.append(Color(0.62, 0.58, 0.52).darkened(rng.randf() * 0.35))
	var gm := ShaderMaterial.new()
	gm.shader = preload("res://shaders/grass.gdshader")
	gm.set_shader_parameter("tex", _grass_texture())
	var mm := _multimesh(_tuft_mesh(), gm, xfs, cols)
	vegetation.append(mm)
	var rm := Models.tmat("rock_boulder_dry", Color(0.85, 0.82, 0.78), 1.0, 0.9)
	rm.vertex_color_use_as_albedo = true
	var pm := _multimesh(Models.rock_mesh(5), rm, pebbles, pcols)
	vegetation.append(pm)
	_apply_vegetation_quality()


func _apply_vegetation_quality() -> void:
	for mm in vegetation:
		var m := mm as MultiMesh
		m.visible_instance_count = 0 if quality == 0 else (int(m.instance_count * 0.55) if quality == 1 else -1)


func _place_props(rng: RandomNumberGenerator) -> void:
	var scenes := {}
	for n in ["Barrel_01", "old_military_crate", "wooden_military_crate", "old_tyre"]:
		var path := "res://assets/models/%s/%s_1k.gltf" % [n, n]
		if ResourceLoader.exists(path):
			scenes[n] = load(path)
	if scenes.is_empty():
		return
	var names: Array = scenes.keys()
	var placed := 0
	var tries := 0
	while placed < 26 and tries < 2000:
		tries += 1
		var c := Vector2i(rng.randi_range(6, Data.MAP_W - 7), rng.randi_range(6, Data.MAP_H - 7))
		if not grid.is_free(c) or grid.ore_at(c) > 0.0 or _near_base(c, 16):
			continue
		var cluster := rng.randi_range(2, 4)
		var base := grid.to_world(c)
		for k in cluster:
			var nm: String = names[rng.randi() % names.size()]
			var node: Node3D = scenes[nm].instantiate()
			var p := base + Vector3(rng.randf_range(-1.6, 1.6), 0, rng.randf_range(-1.6, 1.6))
			p.y = terrain.height(p.x, p.z)
			node.position = p
			node.rotation.y = rng.randf() * TAU
			if nm == "old_tyre" and rng.randf() < 0.6:
				node.rotation.x = PI / 2
				node.position.y += 0.1
			node.visible = false
			world.add_child(node)
			props.append([node, grid.to_cell(p)])
		placed += 1


func _spawn_start(t: int) -> void:
	var b: Vector2i = base_cells[t]
	var hq := place_site(t, "hq", b - Vector2i(2, 2))
	hq.finish_instantly()
	var d := spawn_unit(t, "dozer", hq)
	d.position += Vector3(-3, 0, 0)
	var h := spawn_unit(t, "harvester", hq)
	h.auto_gather()
	var inf: String = teams[t].produces("barracks")[0]
	var out := (hq.dock_point() - hq.position).normalized()
	for i in 4:
		var u := spawn_unit(t, inf, hq)
		u.cmd_move(hq.dock_point() + out * 5.0 + Vector3(-4.5 + i * 3, 0, 0))


# ------------------------------------------------------------------ بدء/إيقاف

func start_game() -> void:
	saved_difficulty = difficulty
	running = true
	hud.show_menu(false)
	ais.clear()
	if net_host or net_client:
		# اللعب الجماعي: الكمبيوتر يدير الفرق الشاغرة فقط (عند المضيف)
		if net_host:
			for i in Net.setup.ai:
				ais.append(AI.new(self, int(i), difficulty))
	else:
		for i in range(1, teams.size()):
			# الحليف الآلي بصعوبة متوسطة؛ الخصوم بالصعوبة المختارة
			ais.append(AI.new(self, i, 1 if allied(0, i) else difficulty))
	if autotest:
		ais.append(AI.new(self, 0, 1))
	hud.on_game_start()
	if not mission.is_empty():
		campaign = Campaign.new()
		add_child(campaign)
		campaign.setup(self, campaign_mission)
	if tutorial_mode:
		tutorial_mode = false
		tutorial = Tutorial.new()
		add_child(tutorial)
		tutorial.setup(self)
	audio.play_music("battle_calm", 2.0)
	hud.msg("اختر الجرافة وابنِ محطة طاقة، ثم مركز إمداد", Color(1.0, 0.85, 0.4))
	hud.selection_changed()


## لقطة اختبار للمؤثرات بعد زمن محدد من إطلاقها
func _fx_test() -> void:
	fog.reveal_all = true
	fog.update(self, 0)
	_apply_visibility()
	hud.root.visible = false
	running = true
	var c := grid.to_world(grid.nearest_free(Vector2i(Data.MAP_W / 2, Data.MAP_H / 2)))
	c.y = ground_y(c.x, c.z)
	var cam := Camera3D.new()
	cam.fov = 50.0
	cam.far = 900.0
	add_child(cam)
	cam.make_current()
	# تسخين: أول ظهور للمواد يُترجم المظلّلات ويبطئ الإطار كثيراً
	for i in 20:
		await get_tree().process_frame
	fx.explosion(c + Vector3(0, 0, -300), 2.5)
	if shot_fxt == "nuke":
		fx._nuke(c + Vector3(0, 0, -400), 1)
	for i in 30:
		await get_tree().process_frame
	if shot_fxt.begins_with("w_"):
		await _weapon_portrait(shot_fxt.substr(2), c, cam)
		return
	if shot_fxt.begins_with("p_"):
		# بطاقة قدرة القائد: مشهد حقيقي من المعركة يُصوَّر لحظة الذروة
		var k := shot_fxt.substr(2)
		# أرض مكشوفة بلا صناديق إمداد ولا عوائق حول الهدف
		var best_c := grid.to_cell(c)
		var best_s := -1
		for yy in range(8, Data.MAP_H - 8, 3):
			for xx in range(8, Data.MAP_W - 8, 3):
				var ok := 0
				for dy in range(-7, 8):
					for dx in range(-7, 8):
						var cc := Vector2i(xx + dx, yy + dy)
						if grid.is_free(cc) and grid.ore_at(cc) <= 0.0:
							ok += 1
				if ok > best_s:
					best_s = ok
					best_c = Vector2i(xx, yy)
		c = grid.to_world(best_c)
		c.y = ground_y(c.x, c.z)
		var cp: Vector3 = {"airstrike": Vector3(-10, 9, 17), "carpet": Vector3(-13, 11, 21), "artillery": Vector3(-9, 7, 15),
			"supply": Vector3(-6, 5, 10), "paradrop": Vector3(-12, 6, 18), "ambush": Vector3(-6, 4, 9),
			"emp": Vector3(-10, 8, 16), "reinforce": Vector3(-8, 6, 13)}.get(k, Vector3(0, 14, 26))
		cam.position = c + cp
		cam.look_at(c + Vector3(2, 2.5 if k != "paradrop" else 9.0, 0))
		if k in ["airstrike", "carpet", "artillery", "emp"]:
			for i in 4:
				var u := spawn_at(1, ["tank", "heavy_tank", "flak_tank", "jeep"][i], c + Vector3(-6 + i * 4, 0, randf_range(-3, 3)))
				u.heading = 0.6
				u.cmd_stop()
			for i in 3:
				var b := place_site(1, "turret", grid.nearest_free(grid.to_cell(c + Vector3(-8 + i * 8, 0, -9))))
				b.finish_instantly()
		teams[0].chosen = Data.POWERS.keys()
		teams[0].cmd_points = 1.0e7
		match k:
			"supply":
				fx.supply_drop(c)
			"reinforce":
				for i in 6:
					var p2 := c + Vector3(-5 + (i % 3) * 5, 0, -2 + (i / 3) * 5)
					fx.ambush_dust(p2)
					spawn_at(0, ["tank", "tank", "rifle", "rifle", "rocket", "rifle"][i], p2)
			_:
				use_power(0, k, c)
	match shot_fxt:
		"boom":
			cam.position = c + Vector3(0, 14, 26)
			cam.look_at(c + Vector3(0, 3, 0))
			fx.explosion(c + Vector3(-10, 0, 0), 0.4)
			fx.explosion(c, 1.2)
			fx.explosion(c + Vector3(14, 0, 8), 2.5)
		"nuke":
			cam.position = c + Vector3(0, 30, 110)
			cam.look_at(c + Vector3(0, 22, 0))
			fx._nuke(c, 1)
		"missile":
			cam.position = c + Vector3(-20, 18, 50)
			cam.look_at(c + Vector3(10, 10, 0))
			fx.superweapon("scud", 1, c + Vector3(-40, 2, 0), c + Vector3(30, 0, 0))
			fx.strategic_missile(1, c + Vector3(-30, 2, 10), c + Vector3(60, 0, -20))
	# يُشغَّل مع --fixed-fps 30 فيتقدم كل إطار 1/30 ثانية بالضبط
	for i in int(shot_fxt_t * 30.0):
		await get_tree().process_frame
	shot_frames = 1
	_take_shot()


## صورة جوية للخريطة كاملة (لمعاينتها في القائمة)
func _preview_shot() -> void:
	fog.reveal_all = true
	fog.update(self, 0)
	_apply_visibility()
	hud.root.visible = false
	var size := Vector3(Data.MAP_W, 0, Data.MAP_H) * Data.CELL
	var c := size * 0.5
	var cam := Camera3D.new()
	cam.fov = 45.0
	cam.far = 1500.0
	cam.attributes = CameraAttributesPractical.new()
	add_child(cam)
	cam.position = c + Vector3(0, size.x * 0.7, size.z * 0.6)
	cam.look_at(c + Vector3(0, 0, size.z * 0.04), Vector3.UP)
	cam.make_current()
	for i in 40:
		await get_tree().process_frame
	_take_shot()


func _shot_when_trailer() -> void:
	while trailer.t < shot_trailer and (trailer.playing or shot_trailer > 0.0) and not (shot_trailer == 0.0 and trailer.menu_mode):
		await get_tree().process_frame
		if not trailer.playing and trailer.menu_mode and shot_trailer > 0.0 and trailer.t < shot_trailer:
			break
	for i in (3 if shot_trailer >= 0.0 else 20):
		await get_tree().process_frame
	_take_shot()


func replay_trailer() -> void:
	trailer_played = false
	restart(false)


## معركة العرض: كل الجيوش يقودها الكمبيوتر، قواعد جاهزة وجيشان يتصادمان في الوسط،
## تُعرض خلف القائمة الرئيسية وفي العرض الافتتاحي
func start_demo(with_trailer: bool) -> void:
	demo = true
	running = true
	difficulty = saved_difficulty
	fog.reveal_all = true
	ais.clear()
	for i in teams.size():
		ais.append(AI.new(self, i, 2))
		teams[i].money += 3000
	_demo_setup()
	hud.show_menu(false)
	hud.top_bar.visible = false
	hud.bottom.visible = false
	hud.powers_box.visible = false
	hud.overlay.visible = false
	trailer = Trailer.new()
	trailer.main = self
	add_child(trailer)
	if with_trailer:
		trailer_played = true
		trailer.play()
	else:
		trailer.to_menu(false)


func _demo_setup() -> void:
	for t in teams.size():
		var ai: AI = ais[t]
		for k0 in ["power", "barracks", "refinery", "factory", "power", "turret"]:
			var k := Data.faction_defense(k0, teams[t].faction)
			if not k in Data.FACTIONS[teams[t].faction].build and k != "power":
				continue
			var c := ai._find_spot(k)
			if c.x >= 0:
				place_site(t, k, c).finish_instantly()
	# جيشان متقابلان قرب الوسط
	var a := grid.to_world(base_cells[0])
	var b := grid.to_world(base_cells[1])
	for side in 2:
		var team := side
		var fac: Dictionary = Data.FACTIONS[teams[team].faction]
		var veh: Array = fac.produces.factory.filter(func(k) -> bool: return not Data.UNITS[k].get("jet", false))
		var inf: Array = fac.produces.barracks
		var from := a.lerp(b, 0.3 if side == 0 else 0.7)
		var to := b if side == 0 else a
		var dir := (to - from).normalized()
		var right := dir.cross(Vector3.UP)
		var list: Array = []
		for i in 5:
			list.append(veh[(i + 1) % veh.size()])
		for i in 8:
			list.append(inf[i % inf.size()])
		for i in list.size():
			var row := i / 4
			var col := i % 4
			var p := from - dir * row * 5.0 + right * (col - 1.5) * 5.0
			var cell := grid.nearest_free(grid.to_cell(p))
			var u := spawn_at(team, list[i], grid.to_world(cell))
			u.heading = atan2(dir.x, dir.z)
			u.cmd_move(to, true)


## نهاية مهمة في الحملة
func campaign_end(won: bool, reason: String) -> void:
	if game_over:
		return
	game_over = true
	var p := teams[0]
	var stats := "المدة: %d:%02d\nالوحدات المنتجة: %d\nالوحدات المفقودة: %d\nالأعداء المدمَّرون: %d" % [
		int(time) / 60, int(time) % 60, p.units_built, p.units_lost, p.kills]
	if won:
		Campaign.save_progress(campaign_mission)
		if mission.has("outro"):
			stats = String(mission.outro) + "\n\n" + stats
	else:
		stats = reason + "\n\n" + stats
		if mission.has("time_limit") and time >= float(mission.time_limit):
			fx.superweapon("nuke", 1, grid.to_world(base_cells[1]) + Vector3(0, 4, 0), grid.to_world(base_cells[0]))
	if autotest:
		print("CAMPAIGN END won=%s mission=%d time=%.0f %s" % [won, campaign_mission, time, reason])
		_print_report()
		get_tree().quit(0)
		return
	fog.reveal_all = true
	fog.update(self, 0)
	_apply_visibility()
	hud.show_end(won, stats)
	audio.play_music("victory" if won else "defeat", 1.0)
	audio.say("victory" if won else "defeat", true)


func start_mission(i: int) -> void:
	campaign_mission = i
	tutorial_mode = false
	restart(true)


func hostile(a: int, b: int) -> bool:
	return a >= 0 and b >= 0 and teams[a].alliance != teams[b].alliance


func allied(a: int, b: int) -> bool:
	return a >= 0 and b >= 0 and teams[a].alliance == teams[b].alliance


## يبدأ معركة جديدة بإعدادات القائمة (خريطة، جيش، فرق) بإعادة تحميل المشهد
func start_from_menu(map_i: int, faction: int, teams_mode: bool) -> void:
	campaign_mission = -1
	saved_map = map_i
	saved_faction = faction
	saved_teams = teams_mode
	if demo:
		restart(true)
	elif map_i == map_index and faction == player_faction and (teams_mode and map_def.players == 4) == team_mode:
		start_game()
	else:
		restart(true)


## الدرس التعليمي: خريطة الصحراء، جبهة الصقر، خصم سهل لا يهاجم حتى النهاية
func start_tutorial() -> void:
	campaign_mission = -1
	saved_map = 0
	saved_faction = 0
	saved_teams = false
	difficulty = 0
	tutorial_mode = true
	restart(true)


## متابعة المعركة المحفوظة من القائمة الرئيسية
func resume_saved() -> void:
	var d := SaveGame.read()
	if d.is_empty():
		hud.msg("لا توجد معركة محفوظة صالحة", Color(1, 0.5, 0.4))
		return
	saved_map = int(d.map)
	saved_teams = bool(d.tm)
	saved_faction = int(d.teams[0].f)
	difficulty = int(d.dif)
	pending_load = d
	campaign_mission = -1
	restart(true)


func save_and_quit() -> void:
	if running and not game_over:
		SaveGame.write(self)
	restart(false)


## يحفظ عند إغلاق اللعبة أو انتقالها للخلفية (مكالمة، تطبيق آخر)
func toggle_pause() -> void:
	if game_over or not running:
		return
	if net_host or net_client:
		# اللعب الجماعي: القائمة تظهر لكن المعركة لا تتوقف
		hud.show_pause(not hud.pause_panel.visible)
		return
	get_tree().paused = not get_tree().paused
	hud.show_pause(get_tree().paused)


func restart(skip: bool) -> void:
	if net_host or net_client:
		Net.leave()
	skip_menu = skip
	if not skip:
		campaign_mission = -1
	saved_difficulty = difficulty
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()


func on_key(k: Key) -> void:
	match k:
		KEY_ESCAPE:
			if placing != "" or targeting != "":
				cancel_modes()
			else:
				toggle_pause()
		KEY_P:
			toggle_pause()
		KEY_Q:
			select_army()
		KEY_X:
			stop_selected()
		KEY_H:
			for b in buildings:
				if b.team == 0 and b.kind == "hq":
					input_ctrl.center_on(b.position)


# ------------------------------------------------------------------ الحلقة الرئيسية

func _physics_process(delta: float) -> void:
	if not running or game_over:
		return
	time += delta
	_auto_quality_tick(delta)
	# حفظ تلقائي كل دقيقة (لا يحفظ في الاختبارات واللقطات)
	autosave_t -= delta
	if autosave_t <= 0.0:
		autosave_t = 60.0
		if not autotest and not demo and mission.is_empty() and shot_path == "" and not (net_host or net_client):
			SaveGame.write(self)
	if net_client:
		_client_tick(delta)
		return
	_rebuild_buckets()
	for u in units.duplicate():
		if u.alive:
			u.tick(delta)
	_separate()
	for b in buildings.duplicate():
		if b.alive:
			b.tick(delta)
	for st in structures:
		st.tick(delta)
	for t in teams:
		if t.count("hq") > 0:
			t.money += 4.0 * delta
	for ai in ais:
		# في الدرس التعليمي: الخصم يبني فقط ولا يهاجم حتى خطوة الهجوم
		if tutorial and not tutorial.enemy_active() and ai.team != 0:
			continue
		ai.tick(delta)
	_silo_warnings()
	_announcer_checks()
	_factory_repair(delta)
	fog_t -= delta
	if fog_t <= 0.0:
		fog_t = 0.25
		_victory_t -= 0.25
		if _victory_t <= 0.0:
			_victory_t = 2.0
			_check_victory()
		fog.update(self, 0)
		_apply_visibility()
		_flush_ore()
	if placing != "":
		_update_ghost_validity()
	if shot_path != "" and not demo and shot_fxt == "":
		if time >= shot_time and not shot_done:
			shot_done = true
			Engine.time_scale = 1.0
			if shot_showcase or shot_jets:
				running = true
			_frame_battle()
			_take_shot.call_deferred()
	elif autotest:
		_autotest_step(delta)


func build_speed(team: int) -> float:
	var t := teams[team]
	return (0.5 if t.low_power() else 1.0) * t.prod_mult * t.ftrait("build_mult")


func _rebuild_buckets() -> void:
	buckets.clear()
	for u in units:
		var k := Vector2i(floori(u.position.x / 8.0), floori(u.position.z / 8.0))
		if buckets.has(k):
			buckets[k].append(u)
		else:
			buckets[k] = [u]


func _separate() -> void:
	for k in buckets:
		var here: Array = buckets[k]
		for u in here:
			if not u.alive:
				continue
			var uid: int = u.get_instance_id()
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var nk: Vector2i = k + Vector2i(dx, dy)
					if not buckets.has(nk):
						continue
					for v in buckets[nk]:
						if v.get_instance_id() <= uid or not v.alive or v.air != u.air:
							continue
						# طائرات المطار على الأرض تصطف بنفسها على الممر والمدرج
						if (u.jet and u.gphase != "") or (v.jet and v.gphase != ""):
							continue
						var dvec := Vector2(v.position.x - u.position.x, v.position.z - u.position.z)
						var md: float = u.radius + v.radius
						var dd := dvec.length_squared()
						if dd >= md * md:
							continue
						var d := sqrt(dd)
						var n := dvec / d if d > 0.001 else Vector2(randf() - 0.5, randf() - 0.5).normalized()
						var overlap := (md - d) * 0.5
						var wu: float = v.radius / md
						var wv: float = u.radius / md
						if u.moving and not v.moving:
							wu *= 0.4
						elif v.moving and not u.moving:
							wv *= 0.4
						var pu: Vector3 = u.position - Vector3(n.x, 0, n.y) * overlap * wu
						var pv: Vector3 = v.position + Vector3(n.x, 0, n.y) * overlap * wv
						if u.air:
							u.position = clamp_to_map(pu)
							v.position = clamp_to_map(pv)
						else:
							u.position = resolve_move(u.position, pu)
							v.position = resolve_move(v.position, pv)


func clamp_to_map(p: Vector3) -> Vector3:
	var lim := Vector2(Data.MAP_W, Data.MAP_H) * C
	return Vector3(clampf(p.x, 2.0, lim.x - 2.0), p.y, clampf(p.z, 2.0, lim.y - 2.0))


func resolve_move(from: Vector3, to: Vector3) -> Vector3:
	var lim := Vector2(Data.MAP_W, Data.MAP_H) * C
	to.x = clampf(to.x, 0.5, lim.x - 0.5)
	to.z = clampf(to.z, 0.5, lim.y - 0.5)
	to.y = from.y
	if grid.is_free(grid.to_cell(to)) or not grid.is_free(grid.to_cell(from)):
		return to
	var tx := Vector3(to.x, from.y, from.z)
	if grid.is_free(grid.to_cell(tx)):
		return tx
	var tz := Vector3(from.x, from.y, to.z)
	if grid.is_free(grid.to_cell(tz)):
		return tz
	return from


func _apply_visibility() -> void:
	for u in units:
		if not allied(u.team, 0):
			u.visible = fog.is_visible(grid.to_cell(u.position)) and (not u.stealthed() or detected(u, 0))
			if not u.visible and u.selected:
				selection.erase(u)
				u.set_selected(false)
	for s in structures:
		if not s.seen and fog.is_explored(s.origin):
			s.seen = true
		s.visible = s.seen or fog.reveal_all
	for b in buildings:
		if not allied(b.team, 0):
			if not b.seen:
				for y in range(b.size.y):
					for x in range(b.size.x):
						if fog.is_visible(b.origin + Vector2i(x, y)):
							b.seen = true
			b.visible = b.seen or fog.reveal_all
			if b.stealthed():
				b.visible = detected(b, 0)
	for i in range(props.size() - 1, -1, -1):
		var p: Array = props[i]
		if not is_instance_valid(p[0]):
			props.remove_at(i)
		elif fog.is_explored(p[1]):
			(p[0] as Node3D).visible = true
			props.remove_at(i)


func visible_to_player(e: Entity) -> bool:
	if allied(e.team, 0):
		return true
	if e.is_building():
		return e.seen or fog.reveal_all
	return fog.is_visible(grid.to_cell(e.position))


# ------------------------------------------------------------------ الاستعلامات

## هل يكشف الفريق هذا الكيان الخفيّ؟ (رادار، وحدات استطلاع، أو قرب شديد)
func detected(e: Entity, team: int) -> bool:
	var p := e.position
	for b in buildings:
		var dr: float = b.data.get("detector", 0.0)
		if dr > 0.0 and b.complete and allied(b.team, team) and b.position.distance_to(p) < dr:
			return true
	for u in units:
		if not u.alive or not allied(u.team, team):
			continue
		var r: float = u.data.get("detector", 0.0) if not u.stealthed() else 0.0
		if Vector2(u.position.x - p.x, u.position.z - p.z).length() < maxf(r, 2.2):
			return true
	return false


func find_enemy(p: Vector3, team: int, r: float, weapon: Dictionary):
	var best = null
	var best_score := INF
	var min_r: float = weapon.get("min_range", 0.0)
	var br := int(ceil(r / 8.0))
	var bk := Vector2i(floori(p.x / 8.0), floori(p.z / 8.0))
	for dy in range(-br, br + 1):
		for dx in range(-br, br + 1):
			var k := bk + Vector2i(dx, dy)
			if not buckets.has(k):
				continue
			for u in buckets[k]:
				if not hostile(u.team, team) or not u.alive or not u.hittable_by(weapon):
					continue
				if u.stealthed() and not detected(u, team):
					continue
				var d: float = u.edge_distance(p)
				if d > r or d < min_r:
					continue
				var score := d + (0.0 if u.can_attack() else 6.0)
				if score < best_score:
					best_score = score
					best = u
	if weapon.mult[Data.ARMOR_BUILDING] > 0.0:
		for b in buildings:
			if not hostile(b.team, team) or not b.alive:
				continue
			if b.stealthed() and not detected(b, team):
				continue
			var d: float = b.edge_distance(p)
			if d > r or d < min_r:
				continue
			var score := d + (2.0 if b.weapon.size() > 0 else 12.0)
			if score < best_score:
				best_score = score
				best = b
		# المباني المدنية التي يحتلها العدو
		for s in structures:
			if s.alive and s.hittable_by(weapon) and hostile(s.team, team):
				var d: float = s.edge_distance(p)
				if d <= r and d >= min_r and d + 1.0 < best_score:
					best_score = d + 1.0
					best = s
	return best


func find_ore(p: Vector3, max_r: int) -> Vector2i:
	var c := grid.to_cell(p)
	if grid.ore_at(c) > 0.0:
		return c
	for r in range(1, max_r + 1):
		var best := Vector2i(-1, -1)
		var bd := INF
		for i in range(-r, r + 1):
			for cand: Vector2i in [Vector2i(c.x + i, c.y - r), Vector2i(c.x + i, c.y + r),
					Vector2i(c.x - r, c.y + i), Vector2i(c.x + r, c.y + i)]:
				if grid.ore_at(cand) > 0.0:
					var d := Vector2(cand - c).length_squared()
					if d < bd:
						bd = d
						best = cand
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


func find_dock(team: int, p: Vector3):
	var best = null
	var bd := INF
	for b in buildings:
		if b.team == team and b.alive and b.complete and (b.kind == "refinery" or b.kind == "hq"):
			var d: float = b.position.distance_squared_to(p) * (1.0 if b.kind == "refinery" else 1.6)
			if d < bd:
				bd = d
				best = b
	return best


func on_ore_changed(c: Vector2i) -> void:
	if net_host:
		net_emit("ore", [c.x, c.y, grid.ore_at(c)])
	ore_dirty[grid.idx(c)] = true


func _flush_ore() -> void:
	if ore_models:
		var hidden := Basis().scaled(Vector3.ONE * 0.001)
		for i in ore_dirty:
			if not ore_cells.has(i):
				continue
			var c: Dictionary = ore_cells[i]
			var f: float = clampf(grid.ore[i] / maxf(grid.ore_init[i], 1.0), 0.0, 1.0)
			var base: int = c.base
			var lvl := 0 if grid.ore[i] <= 0.0 else clampi(ceili(f * base), 1, base)
			for v in 3:
				var slot: int = c.slots[v]
				var xf: Transform3D = ore_vxf[v][slot]
				var show := lvl > 0 and v == 3 - lvl
				(ore_mms[v] as MultiMesh).set_instance_transform(slot, xf if show else Transform3D(hidden, xf.origin))
		ore_dirty.clear()
		return
	for i in ore_dirty:
		if not ore_inst.has(i):
			continue
		var f: float = clampf(grid.ore[i] / maxf(grid.ore_init[i], 1.0), 0.0, 1.0)
		var list: Array = ore_inst[i]
		var keep := int(ceil(f * list.size()))
		for j in list.size():
			var k: int = list[j]
			var xf: Transform3D = ore_xf[k]
			# الصناديق العلوية تختفي أولاً
			var s := 1.0 if j < keep else 0.001
			ore_mm.set_instance_transform(k, Transform3D(xf.basis.scaled(Vector3(s, s, s)), xf.origin))
	ore_dirty.clear()


func deposit(team: int, amount: float) -> void:
	if net_client:
		return
	var t := teams[team]
	var v := amount * t.income_mult * (1.25 if t.has_up("supply_lines") else 1.0)
	t.money += v
	t.harvested += v


func apply_hit(target, dmg: float, attacker) -> void:
	if net_client:
		if Entity.valid(target) and allied(target.team, 0):
			audio.combat()
		return
	if Entity.valid(target):
		if allied(target.team, 0) or (is_instance_valid(attacker) and allied(attacker.team, 0)):
			audio.combat()
		target.take_damage(dmg, attacker if is_instance_valid(attacker) else null)


## ضرر منطقة (قصف، قنابل، الصاروخ الاستراتيجي) لكل ما ليس من الفريق
func area_damage(p: Vector3, r: float, dmg: float, team: int) -> void:
	splash_damage(p, r, dmg, team, null, 0.6)


## ضرر منطقة لكل ما هو معادٍ للفريق (قصف، مدفعية، راجمات، قنابل)
func splash_damage(p: Vector3, r: float, dmg: float, team: int, attacker, falloff := 0.5) -> void:
	if net_client:
		return
	for list: Array in [units.duplicate(), buildings.duplicate(), structures]:
		for e in list:
			if not e.alive or (team >= 0 and not hostile(e.team, team)):
				continue
			if e is Structure and (e.team < 0 or e.is_oil()):
				continue
			var d: float = e.edge_distance(p)
			if d > r:
				continue
			var f := 1.0 - d / r * falloff
			if e.is_air():
				f *= 0.4
			var was_alive: bool = e.alive
			e.take_damage(dmg * f, attacker if Entity.valid(attacker) else null)
			if was_alive and not e.alive and team >= 0 and not Entity.valid(attacker):
				teams[team].cmd_points += e.cost()
				teams[team].kills += 1


func on_entity_died(e: Entity, attacker) -> void:
	var t := teams[e.team]
	if Entity.valid(attacker) and attacker.team != e.team:
		var at := teams[attacker.team]
		at.kills += 1
		at.cmd_points += e.cost()
		var rk := at.rank()
		attacker.gain_xp(e.cost())
		if attacker.team == 0 and at.rank() > rk:
			pass
	if e in selection:
		selection.erase(e)
		hud.selection_changed()
	if e.is_building():
		if e is Building and not e.occupants.is_empty():
			e.eject(0.5)
		# آخر مدخل للأنفاق: تضيع الوحدات بداخلها
		if e is Building and e.kind == "tunnel":
			var left := 0
			for b2 in buildings:
				if b2 != e and b2.team == e.team and b2.kind == "tunnel" and b2.alive:
					left += 1
			if left == 0:
				for lu in t.tunnel_pool:
					if is_instance_valid(lu):
						lu.queue_free()
				t.tunnel_pool.clear()
		fx.building_destroyed(e)
		if e.data.get("meltdown", false):
			# انهيار المفاعل: انفجار هائل وإشعاع يؤذي كل من حوله
			fx.explosion(e.position + Vector3(0, 2, 0), 3.5)
			splash_damage(e.position, 14.0, 900.0, -1, null, 0.6)
			fx.zones.append({"kind": "radiation", "team": -1, "t": 0.0, "dur": 15.0, "pos": e.position, "r": 10.0, "dps": 40.0, "tick": 1.0})
		_remove_building(e)
		t.buildings_lost += 1
		if e.team == 0:
			hud.msg("فقدنا: " + e.data.name, Color(1, 0.5, 0.4))
	else:
		var u: Unit = e
		if not u.passengers.is_empty():
			u.unload(0.5)
		if u.is_vehicle:
			fx.explosion(e.position + Vector3(0, 0.8, 0), 1.0)
			fx.wreck(u)
		else:
			fx.explosion(e.position + Vector3(0, 0.6, 0), 0.15, false)
			fx.corpse(u)
		units.erase(e)
		t.units_lost += 1
		net_emit("rm", [e.nid])
		by_nid.erase(e.nid)
		e.queue_free()
	_check_victory()


func on_rank_up(e: Entity) -> void:
	if e.team == 0 and e.visible:
		fx.marker(e.position, Color(1.0, 0.85, 0.3))


func _remove_building(b: Building) -> void:
	net_emit("rm", [b.nid])
	by_nid.erase(b.nid)
	buildings.erase(b)
	for y in b.size.y:
		for x in b.size.x:
			grid.set_block(b.origin + Vector2i(x, y), MapGrid.FREE)
	if b.complete:
		teams[b.team].remove_building(b.kind)
	b.queue_free()


func _check_victory() -> void:
	if game_over or demo:
		return
	# الفريق يُهزم إذا لم يبقَ له مبنى حقيقي (غير الجدران والألغام) ولا جرافة
	var alive := {}
	var left := {}          # الأهداف المتبقية لكل فريق
	for b in buildings:
		if b.alive and not b.kind in ["wall", "minefield", "demo_trap"]:
			alive[b.team] = true
			left[b.team] = left.get(b.team, []) + [b]
	for u in units:
		if u.alive and u.is_dozer():
			alive[u.team] = true
			left[u.team] = left.get(u.team, []) + [u]
	_reveal_last(left)
	for t in teams:
		if not t.defeated and not alive.has(t.id):
			t.defeated = true
			if t.id != 0:
				hud.msg(("سقط حليفك: " if allied(t.id, 0) else "هُزم: ") + Data.TEAM_LABELS[t.id], Color(1.0, 0.8, 0.4))
	var alliances := {}
	for t in teams:
		if not t.defeated:
			alliances[t.alliance] = true
	if not mission.is_empty():
		# في الحملة يحدد مدير المهمة النصر؛ الهزيمة عند سقوط قاعدتك (وحليفك إن وُجد)
		var lost := teams[0].defeated
		if lost and team_mode:
			for t in teams:
				if allied(t.id, 0) and not t.defeated:
					lost = false
		if lost:
			campaign_end(false, "سقطت قاعدتك.")
		return
	if net_host:
		# اللعب الجماعي: لا تنتهي المعركة حتى يبقى تحالف واحد، ولو هُزم المضيف
		if teams[0].defeated and not _net_lost_shown:
			_net_lost_shown = true
			fog.reveal_all = true
			hud.show_end(false, "هُزم جيشك — المعركة مستمرة بين البقية")
		if alliances.size() > 1:
			return
		var win_all: int = alliances.keys()[0] if alliances.size() == 1 else -1
		Net.send_over(win_all)
		net_over(win_all)
		return
	if alliances.size() > 1 and not teams[0].defeated:
		return
	if alliances.size() > 1 and teams[0].defeated and team_mode:
		# حليفك ما زال يقاتل
		var ally_alive := false
		for t in teams:
			if allied(t.id, 0) and not t.defeated:
				ally_alive = true
		if ally_alive:
			return
	game_over = true
	SaveGame.delete()
	var won: bool = alliances.has(teams[0].alliance) and alliances.size() == 1
	var p := teams[0]
	var stats := "المدة: %d:%02d\nالموارد المحصودة: $%d\nالوحدات المنتجة: %d\nالوحدات المفقودة: %d\nالأعداء المدمَّرون: %d\nرتبة القائد: %d" % [
		int(time) / 60, int(time) % 60, int(p.harvested), p.units_built, p.units_lost, p.kills, p.rank()]
	if autotest:
		var winner := -1
		for t in teams:
			if not t.defeated:
				winner = t.alliance
		print("AUTOTEST GAME OVER winner_alliance=%d time=%.0f map=%s" % [winner, time, map_def.name])
		_print_report()
		get_tree().quit(0)
		return
	fog.reveal_all = true
	fog.update(self, 0)
	_apply_visibility()
	hud.show_end(won, stats)
	audio.play_music("victory" if won else "defeat", 1.0)
	audio.say("victory" if won else "defeat", true)


# ------------------------------------------------------------------ التشييد والإنتاج

func _footprint_y(kind: String, o: Vector2i) -> float:
	var s: Vector2i = Data.BUILDINGS[kind].size
	return _ground_level(o, s)


var rock_mms: Array = []


## الصخور فوق أرض انخفضت (تسوية لمبنى): تُنزل حتى تلامس أخفض نقطة تحت حافتها، وتُخفى إن غاصت كلها
func _drop_rocks(r: Rect2) -> void:
	for mm: MultiMesh in rock_mms:
		for i in mm.instance_count:
			var xf := mm.get_instance_transform(i)
			var sc := xf.basis.get_scale()
			if sc.x < 0.01:
				continue
			var p := Vector2(xf.origin.x, xf.origin.z)
			var rad := maxf(sc.x, sc.z) * 0.8
			if not r.grow(rad).has_point(p):
				continue
			var lo := terrain.height(p.x, p.y)
			for k in 8:
				var a := k * TAU / 8.0
				lo = minf(lo, terrain.height(p.x + cos(a) * rad, p.y + sin(a) * rad))
			var want := lo - sc.y * 0.12
			if xf.origin.y > want + 0.05:
				xf.origin.y = want
				if xf.origin.y + sc.y * 0.6 < terrain.height(p.x, p.y):
					xf.basis = Basis().scaled(Vector3.ZERO)
				mm.set_instance_transform(i, xf)


## الارتفاع الذي تُسوّى إليه الأرض تحت مبنى (متوسط الأركان والوسط)
func _ground_level(o: Vector2i, s: Vector2i) -> float:
	var y := 0.0
	for p: Vector2 in [Vector2(o.x, o.y), Vector2(o.x + s.x, o.y), Vector2(o.x, o.y + s.y), Vector2(o.x + s.x, o.y + s.y),
			Vector2(o.x + s.x * 0.5, o.y + s.y * 0.5)]:
		y += terrain.height(p.x * C, p.y * C)
	return y / 5.0


## يسوّي الأرض تحت المبنى ويضع أرضية ترابية/خرسانية تمزجه بما حوله
func _settle(e: Node3D, o: Vector2i, s: Vector2i, y: float) -> void:
	var r := Rect2(Vector2(o) * C, Vector2(s) * C)
	terrain.flatten(r.grow(0.4), y, 3.5)
	_drop_rocks(r.grow(4.5))
	e.add_child(Models.ground_pad(s.x * C, s.y * C))


## يضع موقع بناء (المال يُخصم من المستدعي)
func place_site(team: int, kind: String, o: Vector2i) -> Building:
	var b := Building.new()
	var gy := _footprint_y(kind, o)
	b.setup(self, team, kind, o, gy)
	_reg(b)
	world.add_child(b)
	_settle(b, o, b.size, gy)
	buildings.append(b)
	for y in b.size.y:
		for x in b.size.x:
			if not Data.BUILDINGS[kind].get("mine", false):   # الألغام لا تعيق الحركة
				grid.set_block(o + Vector2i(x, y), MapGrid.BUILDING)
	# أزل الزينة تحت المبنى
	var r := b.rect().grow(0.5)
	for n in world.get_children():
		if n is Node3D and not (n is Entity) and not (n is MultiMeshInstance3D) and not (n is MeshInstance3D):
			if r.has_point(Vector2(n.position.x, n.position.z)):
				n.queue_free()
	return b


func on_building_complete(b: Building) -> void:
	var t := teams[b.team]
	t.add_building(b.kind)
	if loading:
		return
	if b.kind == "refinery" and not net_client:
		var h := spawn_unit(b.team, "harvester", b)
		h.auto_gather()
	if b.team == 0 and running:
		hud.msg("اكتمل بناء: " + b.data.name, Color(0.5, 1.0, 0.6))
		hud.refresh_commands()
		audio.say("built")
		haptic(30)


func can_build(team: int, kind: String) -> bool:
	var t := teams[team]
	if team == 0 and mission.has("builds") and not kind in mission.builds:
		# قائمة المهمة تذكر الدفاعات العامة: نقبل الدفاع المكافئ لجيش اللاعب
		var ok := false
		for g in mission.builds:
			if Data.faction_defense(g, t.faction) == kind:
				ok = true
		if not ok:
			return false
	return t.building_count() > 0 and t.has_all(Data.BUILDINGS[kind].requires)


func can_place(team: int, kind: String, o: Vector2i, margin := 0) -> bool:
	var s: Vector2i = Data.BUILDINGS[kind].size
	for y in range(-margin, s.y + margin):
		for x in range(-margin, s.x + margin):
			var c := o + Vector2i(x, y)
			var inside := x >= 0 and y >= 0 and x < s.x and y < s.y
			if inside:
				if not grid.is_free(c) or grid.ore[grid.idx(c)] > 0.0:
					return false
			elif grid.in_bounds(c) and grid.blocked[grid.idx(c)] == MapGrid.BUILDING:
				return false
	var r := Rect2(o.x * C, o.y * C, s.x * C, s.y * C)
	for u in units:
		if not u.air and r.grow(0.3).has_point(Vector2(u.position.x, u.position.z)):
			return false
	for b in buildings:
		if b.team == team and b.alive and b.complete and b.rect().grow(Data.BUILD_RADIUS).intersects(r):
			return true
	return false


## يبدأ مبنى جديداً: يخصم المال ويرسل الجرافات
func order_build(team: int, kind: String, o: Vector2i, dozers: Array) -> Building:
	if net_client:
		if can_place(0, kind, o) and teams[0].money >= Data.BUILDINGS[kind].cost:
			net_cmd_main("order_build", [kind, o, dozers])
			return _net_dummy()
		return null
	var t := teams[team]
	var cost: float = Data.BUILDINGS[kind].cost
	if t.money < cost or not can_build(team, kind) or not can_place(team, kind, o):
		return null
	t.money -= cost
	var site := place_site(team, kind, o)
	for d in dozers:
		if Entity.valid(d):
			d.cmd_build(site)
	return site


func can_queue(team: int, kind: String) -> bool:
	var d: Dictionary = Data.UNITS[kind]
	var t := teams[team]
	if d.get("hero", false):
		# بطل واحد فقط في كل مرة
		for u in units:
			if u.alive and u.team == team and u.kind == kind:
				return false
		for b in buildings:
			if b.team == team and b.alive and kind in b.queue:
				return false
	return kind in t.produces(d.producer) and t.count(d.producer) > 0 and t.has_all(d.requires)


func cost_of(team: int, kind: String) -> int:
	return Data.unit_cost(kind, teams[team].faction)


func _producer_for(team: int, kind: String):
	var best = null
	var bq := 999
	for b in buildings:
		if b.team == team and b.alive and b.can_produce(kind) and b.queue.size() < bq:
			bq = b.queue.size()
			best = b
	return best


func queue_unit(team: int, kind: String, src = null) -> bool:
	if net_client:
		net_cmd_main("queue_unit", [kind, src])
		return true
	var t := teams[team]
	var d: Dictionary = Data.UNITS[kind]
	if src == null:
		src = _producer_for(team, kind)
	var c := cost_of(team, kind)
	if src == null or not can_queue(team, kind) or t.money < c or src.queue.size() >= 9:
		return false
	t.money -= c
	src.queue.append(kind)
	return true


## هل الترقية قيد البحث أو مكتملة؟
func upgrade_state(team: int, k: String) -> int:
	if teams[team].has_up(k):
		return 2
	for b in buildings:
		if b.team == team and ("@" + k) in b.queue:
			return 1
	return 0


func can_research(team: int, k: String) -> bool:
	return upgrade_state(team, k) == 0 and teams[team].count(Data.UPGRADES[k].at) > 0


func queue_upgrade(team: int, k: String, src = null) -> bool:
	if net_client:
		net_cmd_main("queue_upgrade", [k, src])
		return true
	var t := teams[team]
	var u: Dictionary = Data.UPGRADES[k]
	if src == null:
		for b in buildings:
			if b.team == team and b.complete and b.kind == u.at:
				src = b
				break
	if src == null or not can_research(team, k) or t.money < u.cost or src.queue.size() >= 9:
		return false
	t.money -= u.cost
	src.queue.append("@" + k)
	return true


func on_upgrade_done(team: int, k: String) -> void:
	var t := teams[team]
	t.upgrades[k] = true
	# ترقيات ظاهرة: أكياس رمل حول المباني، ودروع إضافية على جوانب المركبات
	if k == "control_rods":
		# الطاقة الإضافية للمحطات الموجودة
		t.power_made += int(Data.BUILDINGS.power.power * 0.6) * t.count("power")
	if k == "fortify":
		for b in buildings:
			if b.team == team and b.complete and b.alive:
				b.fortify_visual()
	if k == "composite":
		for u in units:
			if u.team == team and u.alive and u.is_vehicle and not u.air:
				u.armor_visual()
	# تطبيق زيادة الصحة على ما هو موجود الآن
	for list: Array in [units, buildings]:
		for e in list:
			if e.team != team or not e.alive:
				continue
			var before: float = e.max_hp
			var want: float = 1.0
			match k:
				"composite":
					want = 1.25 if (e is Unit and e.is_vehicle and not e.air) else 1.0
				"body_armor":
					want = 1.2 if (e is Unit and not e.is_vehicle) else 1.0
				"fortify":
					want = 1.3 if e.is_building() else 1.0
			if want != 1.0:
				e.max_hp = before * want
				e.hp *= want
	if team == 0:
		hud.msg("اكتمل البحث: " + Data.UPGRADES[k].name, Color(0.6, 1.0, 0.7))
		audio.say("built")
		haptic(30)
		hud.refresh_commands()


func cancel_unit(team: int, kind: String, src) -> bool:
	if net_client:
		net_cmd_main("cancel_unit", [kind, src])
		return true
	if src == null:
		return false
	var i: int = src.queue.rfind(kind)
	if i < 0:
		return false
	src.queue.remove_at(i)
	teams[team].money += Data.UPGRADES[kind.substr(1)].cost if kind.begins_with("@") else cost_of(team, kind)
	if i == 0:
		src.qprog = 0.0
	return true


func on_unit_produced(b: Building, kind: String) -> void:
	b.open_door()
	var u := spawn_unit(b.team, kind, b)
	if u.jet:
		# الطائرة النفاثة تقف على مدرج المطار حتى تُرسل
		u.position = b.position
		u.assign_pad()
		u.position = u.pad
		u.landed = true
		u.heading = u.pad_heading
		u.gphase = "park" if u.home != null else ""
		u.alt = u.GROUND_ALT
	elif kind == "harvester":
		u.auto_gather()
	elif kind != "dozer":
		u.cmd_move(b.rally + Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5)))
	if b.team == 0:
		hud.msg("وحدة جاهزة: " + Data.UNITS[kind].name, Color(0.7, 0.9, 1.0))
		audio.say("unit_ready")


func spawn_unit(team: int, kind: String, src: Building) -> Unit:
	var u := Unit.new()
	u.setup(self, team, kind)
	_reg(u)
	world.add_child(u)
	var c := grid.nearest_free(grid.to_cell(src.dock_point()))
	u.position = grid.to_world(c) + Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))
	u.position.y = ground_y(u.position.x, u.position.z)
	u.heading = 0.0
	units.append(u)
	teams[team].units_built += 1
	if teams[team].has_up("composite"):
		u.armor_visual()
	return u


# ------------------------------------------------------------------ قدرات القائد والصاروخ

func use_power(team: int, k: String, target: Vector3) -> bool:
	if net_client:
		net_cmd_main("use_power", [k, target])
		return true
	var t := teams[team]
	if not t.power_available(k, time):
		return false
	t.power_ready[k] = time + Data.POWERS[k].cooldown
	match k:
		"supply":
			var hq = null
			for b in buildings:
				if b.team == team and b.kind == "hq":
					hq = b
			var p: Vector3 = (hq.dock_point() + Vector3(4, 0, 2)) if hq else target
			fx.supply_drop(p)
			t.money += 1500.0
			if team == 0:
				hud.msg("وصلت الإمدادات: +$1500", Color(1.0, 0.85, 0.4))
		"artillery":
			fx.artillery(team, target)
		"airstrike":
			fx.airstrike(team, target)
		"carpet":
			fx.carpet(team, target)
		"ambush":
			fx.ambush_dust(target)
			var inf: Array = teams[team].produces("barracks")
			var cells := grid.free_slots(grid.to_cell(target), 6)
			for i in cells.size():
				spawn_at(team, inf[0] if i % 3 else inf[inf.size() - 1], grid.to_world(cells[i]))
		"paradrop":
			var inf: Array = teams[team].produces("barracks")
			var kinds: Array = []
			for i in 6:
				kinds.append(inf[1] if i % 3 == 2 else inf[0])
			fx.paradrop(team, target, kinds)
		"emp":
			fx.emp(target)
			for u in units:
				if u.alive and u.is_vehicle and hostile(u.team, team) and u.position.distance_to(target) < 14.0:
					u.stun(10.0)
		"reinforce":
			var hq = null
			for b in buildings:
				if b.team == team and b.kind == "hq":
					hq = b
			if hq:
				var p: Vector3 = hq.dock_point() + Vector3(6, 0, 4)
				var veh: Array = teams[team].produces("factory")
				var inf: Array = teams[team].produces("barracks")
				var cells := grid.free_slots(grid.to_cell(p), 6)
				for i in mini(cells.size(), 6):
					var uk: String = veh[mini(1, veh.size() - 1)] if i < 2 else inf[0]
					fx.ambush_dust(grid.to_world(cells[i]))
					spawn_at(team, uk, grid.to_world(cells[i]))
				if team == 0:
					hud.msg("وصلت التعزيزات قرب مركز القيادة", Color(0.6, 1.0, 0.7))
	if team == 0 and k == "supply":
		audio.ui_sound("cash")
	if hostile(team, 0) and k != "supply":
		hud.msg("تحذير: العدو يستخدم " + Data.POWERS[k].name + "!", Color(1.0, 0.45, 0.35))
	return true


## وحدة تظهر مباشرة (كمين، إنزال مظلي، تعزيزات)
func spawn_at(team: int, kind: String, p: Vector3) -> Unit:
	var u := Unit.new()
	u.setup(self, team, kind)
	_reg(u)
	world.add_child(u)
	u.position = p
	u.position.y = ground_y(p.x, p.z)
	units.append(u)
	teams[team].units_built += 1
	if teams[team].has_up("composite"):
		u.armor_visual()
	return u


func launch_silo(team: int, b: Building, target: Vector3) -> bool:
	if net_client:
		net_cmd_main("launch_silo", [b, target])
		return true
	if not Entity.valid(b) or not b.silo_ready():
		return false
	b.fire_silo()
	var sw: Dictionary = Data.FACTIONS[teams[team].faction].super
	fx.superweapon(sw.id, team, b.position + Vector3(0, 4, 0), Vector3(target.x, ground_y(target.x, target.z), target.z))
	if hostile(team, 0):
		audio.ui_sound("siren")
		audio.say("enemy_missile", true)
	hud.msg(("أُطلق: " + sw.weapon + "!") if allied(team, 0) else ("تحذير: العدو أطلق " + sw.weapon + "!"),
		Color(1.0, 0.4, 0.3))
	return true


var _ann_t := 0.0
var _was_low := false
var _rank_seen := 1
var _power_seen := {}
var _silo_announced := false


var _frep_t := 0.0


## المركبات المتوقفة قرب مصنع فريقها تُصلَح ببطء (2.5% من صحتها كل ثانية)
func _factory_repair(delta: float) -> void:
	_frep_t -= delta
	if _frep_t > 0.0:
		return
	_frep_t = 1.0
	var facs: Array = []
	for b in buildings:
		if b.alive and b.kind == "factory" and b.complete:
			facs.append(b)
	if facs.is_empty():
		return
	for u in units:
		if not u.alive or not u.is_vehicle or u.air or u.hp >= u.max_hp or u.state != Unit.IDLE:
			continue
		if main_hostile_near(u):
			continue
		for f in facs:
			if f.team == u.team and u.position.distance_to(f.position) < 13.0:
				u.hp = minf(u.max_hp, u.hp + u.max_hp * 0.025)
				if u.visible and randf() < 0.3:
					fx.heal_fx(u.position + Vector3(0, 1.2, 0), false)
				break


## لا إصلاح تحت النار: الوحدة تضررت خلال آخر 5 ثوانٍ
func main_hostile_near(u) -> bool:
	return time - u.last_damaged < 5.0


## تنبيهات صوتية للاعب: هجوم على القاعدة، طاقة منخفضة، قدرة جاهزة، صاروخ جاهز، ترقية الرتبة
func _announcer_checks() -> void:
	# معركة العرض خلف القائمة: لا تنبيهات ولا نوافذ ترقية فوق القائمة
	if demo:
		return
	if time - _ann_t < 1.0:
		return
	_ann_t = time
	var t := teams[0]
	for b in buildings:
		if b.team == 0 and time - b.last_damaged < 1.5 and Entity.valid(b.last_attacker) and hostile(b.last_attacker.team, 0):
			audio.say("base_attack", true)
			audio.combat()
			break
	var low := t.low_power()
	if low and not _was_low:
		audio.say("low_power")
	_was_low = low
	var rk := t.rank()
	if rk > _rank_seen:
		audio.say("rank_up", true)
		var opened: Array = []
		for k in Data.POWERS:
			if Data.POWERS[k].rank == rk and not k in t.chosen:
				opened.append(k)
		hud.show_unlock("ترقية! رتبة القائد %s" % "★".repeat(rk), "لديك نقطة جنرال — قدرات متاحة الآن:" if not opened.is_empty() else "لديك نقطة جنرال جديدة", opened, true)
	_rank_seen = rk
	for k in t.powers():
		var ready := t.power_available(k, time)
		if ready and not _power_seen.get(k, true) and k != "supply":
			audio.say("power_ready")
		_power_seen[k] = ready
	var s = own_silo()
	var sr: bool = s != null and s.silo_ready()
	if sr and not _silo_announced:
		audio.say("missile_ready", true)
	_silo_announced = sr


func _silo_warnings() -> void:
	for b in buildings:
		if b.kind == "silo" and hostile(b.team, 0) and b.complete and not silo_warned.has(b.get_instance_id()):
			silo_warned[b.get_instance_id()] = true
			hud.msg("تحذير: العدو أكمل سلاحاً استراتيجياً: " + b.data.name + "!", Color(1.0, 0.4, 0.3))


func enemy_silo_eta() -> float:
	var best := INF
	for b in buildings:
		if b.kind == "silo" and hostile(b.team, 0) and b.complete:
			best = minf(best, b.data.charge - b.charge)
	return best


func own_silo():
	for b in buildings:
		if b.kind == "silo" and b.team == 0 and b.complete:
			return b
	return null


# ------------------------------------------------------------------ أوامر اللاعب

func player_choose_building(kind: String) -> void:
	var t := teams[0]
	if not can_build(0, kind):
		hud.msg("يتطلب: " + Data.req_names(Data.BUILDINGS[kind].requires), Color(1, 0.6, 0.4))
		return
	if t.money < Data.BUILDINGS[kind].cost:
		hud.msg("لا يكفي المال", Color(1, 0.5, 0.4))
		audio.say("no_money")
		return
	place_dozers = selection.filter(func(e) -> bool: return Entity.valid(e) and not e.is_building() and e.is_dozer())
	_begin_place(kind)


func player_queue_unit(kind: String, src) -> void:
	var d: Dictionary = Data.UNITS[kind]
	if not can_queue(0, kind):
		hud.msg("يتطلب: " + Data.req_names(d.requires), Color(1, 0.6, 0.4))
	elif not queue_unit(0, kind, src):
		hud.msg("لا يكفي المال" if teams[0].money < cost_of(0, kind) else "الطابور ممتلئ", Color(1, 0.5, 0.4))
		if teams[0].money < cost_of(0, kind):
			audio.say("no_money")


func player_cancel_unit(kind: String, src) -> void:
	if cancel_unit(0, kind, src):
		hud.msg("أُلغيت وحدة: " + Data.UNITS[kind].name)


func player_power(k: String) -> void:
	var t := teams[0]
	if t.rank() < Data.POWERS[k].rank:
		hud.msg("تحتاج رتبة القائد %d — دمّر المزيد من قوات العدو" % Data.POWERS[k].rank, Color(1, 0.7, 0.4))
		return
	if not t.power_available(k, time):
		hud.msg("القدرة تُشحن: %d ث" % int(t.power_ready[k] - time))
		return
	if Data.POWERS[k].target:
		cancel_modes()
		targeting = k
		hud.msg("اختر الهدف على الخريطة", Color(1.0, 0.8, 0.4))
	else:
		use_power(0, k, Vector3.ZERO)


func player_launch() -> void:
	var s = own_silo()
	if s == null or not s.silo_ready():
		hud.msg("السلاح الاستراتيجي لم يُشحن بعد")
		return
	cancel_modes()
	targeting = "silo"
	hud.msg("اختر هدف " + Data.FACTIONS[teams[0].faction].super.weapon, Color(1.0, 0.45, 0.35))


func player_attack_move() -> void:
	cancel_modes()
	targeting = "amove"
	hud.msg("انقر لنقطة الهجوم: ستهاجم الوحدات كل ما تصادفه", Color(1.0, 0.7, 0.4))


func cancel_modes() -> void:
	placing = ""
	targeting = ""
	ghost.visible = false


func _begin_place(kind: String) -> void:
	cancel_modes()
	placing = kind
	var s: Vector2i = Data.BUILDINGS[kind].size
	ghost.mesh = Models.box_mesh(Vector3(s.x * C, 2.0, s.y * C))
	var center = input_ctrl.screen_to_ground(get_viewport().get_visible_rect().size * Vector2(0.5, 0.42))
	var o := grid.to_cell(center if center != null else camera.position) - s / 2
	var found := false
	for r in range(0, 12):
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				if maxi(absi(x), absi(y)) != r:
					continue
				if can_place(0, kind, o + Vector2i(x, y)):
					o = o + Vector2i(x, y)
					found = true
					break
			if found:
				break
		if found:
			break
	_set_ghost(o)
	ghost.visible = true
	hud.msg("انقر لتحريك المبنى، ثم «ضع المبنى»", Color(0.6, 1.0, 0.7))


func _set_ghost(o: Vector2i) -> void:
	ghost_cell = o
	var s: Vector2i = Data.BUILDINGS[placing].size
	ghost.position = Vector3((o.x + s.x * 0.5) * C, _footprint_y(placing, o) + 1.0, (o.y + s.y * 0.5) * C)
	_update_ghost_validity()


func _update_ghost_validity() -> void:
	ghost.material_override = ghost_ok_mat if can_place(0, placing, ghost_cell) else ghost_bad_mat


func confirm_place() -> void:
	if placing == "":
		return
	var dozers := place_dozers.filter(func(d) -> bool: return Entity.valid(d))
	if dozers.is_empty():
		var near = _nearest_dozer(0, grid.to_world(ghost_cell))
		if near:
			dozers = [near]
	if dozers.is_empty():
		hud.msg("تحتاج جرافة بناء — أنتجها من مركز القيادة", Color(1, 0.5, 0.4))
		return
	if order_build(0, placing, ghost_cell, dozers):
		hud.msg("الجرافة في طريقها للبناء")
		cancel_modes()
	elif teams[0].money < Data.BUILDINGS[placing].cost:
		hud.msg("لا يكفي المال", Color(1, 0.5, 0.4))
		audio.say("no_money")
	else:
		hud.msg("لا يمكن البناء هنا — قرب مبانيك المكتملة وعلى أرض مستوية", Color(1, 0.5, 0.4))


func _nearest_dozer(team: int, p: Vector3):
	var best = null
	var bd := INF
	for u in units:
		if u.team == team and u.is_dozer():
			var d: float = u.position.distance_squared_to(p) * (1.0 if u.state == Unit.IDLE else 3.0)
			if d < bd:
				bd = d
				best = u
	return best


func on_tap(sp: Vector2, dbl: bool) -> void:
	var p = input_ctrl.screen_to_ground(sp)
	if p == null:
		return
	if placing != "":
		var s: Vector2i = Data.BUILDINGS[placing].size
		var o: Vector2i = grid.to_cell(p) - s / 2
		if o == ghost_cell:
			confirm_place()
		else:
			_set_ghost(o)
		return
	if targeting != "":
		_use_target(p)
		return
	if waypoint_mode:
		var us: Array = selection.filter(func(e) -> bool: return Entity.valid(e) and e.team == 0 and e is Unit)
		if us.is_empty():
			waypoint_mode = false
		else:
			for i in us.size():
				us[i].add_waypoint(p + Vector3(cos(i * 2.4), 0, sin(i * 2.4)) * (0.8 + i * 0.3))
			fx.marker(p, Color(0.6, 0.9, 1.0))
			return
	var hit = pick_entity(p)
	if hit is Structure:
		var inf: Array = selection.filter(func(e) -> bool: return Entity.valid(e) and e.team == 0 and not e.is_building() and e.is_infantry())
		if not inf.is_empty() and (hit.is_oil() or not hostile(hit.team, 0)):
			if hit.is_oil():
				inf.sort_custom(func(a, b) -> bool: return a.position.distance_squared_to(hit.position) < b.position.distance_squared_to(hit.position))
				inf[0].cmd_enter(hit)
			else:
				var room: int = hit.slots - hit.occupants.size()
				for i in mini(room, inf.size()):
					inf[i].cmd_enter(hit)
			fx.marker(hit.position, Color(0.5, 1.0, 0.6))
			return
		if not hostile(hit.team, 0):
			select([hit])
			return
	if hit and hit.team == 0:
		# مشاة يدخلون المخبأ أو يركبون ناقلة الجند (والمركبات تدخل الأنفاق)
		if (hit is Unit or (hit is Building and hit.complete)) and hit.capacity() > 0:
			var tun: bool = hit is Building and hit.kind == "tunnel"
			var riders: Array = selection.filter(func(e) -> bool: return Entity.valid(e) and e != hit and not e.is_building() and (e.is_infantry() or (tun and e.is_vehicle and not e.air and not e.is_dozer() and not e.is_harvester())))
			if not riders.is_empty():
				var room: int = (Team.TUNNEL_CAP - teams[0].tunnel_pool.size()) if tun else (hit.capacity() - (hit.passengers.size() if hit is Unit else hit.occupants.size()))
				for i in mini(room, riders.size()):
					riders[i].cmd_enter(hit)
				fx.marker(hit.position, Color(0.5, 1.0, 0.6))
				return
		var dozers_sel := selection.filter(func(e) -> bool: return Entity.valid(e) and not e.is_building() and e.is_dozer())
		if hit.is_building() and (not hit.complete or hit.hp < hit.max_hp) and not dozers_sel.is_empty():
			for d in dozers_sel:
				d.cmd_build(hit)
			fx.marker(hit.position, Color(1.0, 0.85, 0.3))
			return
		if dbl and not hit.is_building():
			var same: Array = []
			var vs := get_viewport().get_visible_rect()
			for u in units:
				if u.team == 0 and u.kind == hit.kind and vs.has_point(camera.unproject_position(u.position)):
					same.append(u)
			select(same)
		else:
			select([hit])
		return
	_command(p, hit)


## المسح الراداري والاختراق: كشف مناطق مؤقتاً
var scan_points: Array = []    # [موضع، ينتهي عند، نصف القطر بالخلايا]
var scan_ready := 0.0
var hack_ready := 0.0


func player_scan() -> void:
	if time < scan_ready:
		hud.msg("المسح الراداري يُعاد شحنه (%d ث)" % int(scan_ready - time), Color(1, 0.7, 0.4))
		return
	targeting = "scan"
	hud.msg("انقر على الخريطة لمسحها", Color(0.7, 0.9, 1.0))


func player_hack() -> void:
	if time < hack_ready:
		hud.msg("الاختراق يُعاد شحنه (%d ث)" % int(hack_ready - time), Color(1, 0.7, 0.4))
		return
	hack_ready = time + 120.0
	var n := 0
	for b in buildings:
		if b.alive and hostile(b.team, 0) and b.kind == "hq":
			scan_points.append([b.position, time + 15.0, 12])
			n += 1
	hud.msg("اختُرقت أنظمة العدو: كُشفت %d قاعدة لمدة 15 ثانية" % n, Color(0.6, 1.0, 0.6))
	fog.update(self, 0)
	_apply_visibility()


func _use_target(p: Vector3) -> void:
	var k := targeting
	targeting = ""
	match k:
		"scan":
			scan_ready = time + 60.0
			scan_points.append([p, time + 12.0, 11])
			fx.marker(p, Color(0.4, 0.9, 1.0))
			fog.update(self, 0)
			_apply_visibility()
		"silo":
			launch_silo(0, own_silo(), p)
		"amove":
			var sel := selection.filter(func(e) -> bool: return Entity.valid(e) and not e.is_building() and e.can_attack())
			for u in sel:
				u.guarding = false
				u.waypoints.clear()
				u.cmd_move(p + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3)), true)
			fx.marker(p, Color(1, 0.4, 0.3))
		"guard":
			var sel := selection.filter(func(e) -> bool: return Entity.valid(e) and e.team == 0 and not e.is_building() and e.can_attack())
			for i in sel.size():
				var off := Vector3(cos(i * 2.4), 0, sin(i * 2.4)) * (1.2 + i * 0.35)
				sel[i].cmd_guard(p + off)
			fx.marker(p, Color(0.5, 0.8, 1.0))
			if not sel.is_empty():
				audio.unit_voice(sel[0], "move")
		_:
			use_power(0, k, p)
	hud.refresh_commands()


func on_command(sp: Vector2) -> void:
	var p = input_ctrl.screen_to_ground(sp)
	if p == null:
		return
	if placing != "" or targeting != "":
		cancel_modes()
		return
	_command(p, pick_entity(p))


func _command(p: Vector3, hit) -> void:
	var sel: Array = selection.filter(func(e) -> bool: return Entity.valid(e) and e.team == 0)
	# أمر جديد من اللاعب يلغي الحراسة والمسار السابق
	for e in sel:
		if e is Unit:
			e.guarding = false
			e.waypoints.clear()
	if sel.is_empty():
		if hit:
			select([hit])
		return
	if sel[0] is Structure:
		return
	if sel[0].is_building():
		var b: Building = sel[0]
		if b.is_producer():
			b.rally = Vector3(p.x, 0, p.z)
			if net_client:
				net_cmd_bld(b, "rally", [b.rally])
			fx.marker(p, Color(0.4, 1.0, 0.5))
		elif hit:
			select([hit])
		return
	if hit and hostile(hit.team, 0):
		var any := false
		for u in sel:
			if u.can_hit(hit):
				u.cmd_attack(hit)
				any = true
		if any:
			fx.marker(hit.position, Color(1, 0.3, 0.25))
			audio.unit_voice(sel[0], "attack")
			return
	var c := grid.to_cell(p)
	if grid.ore_at(c) > 0.0:
		var others: Array = []
		for u in sel:
			if u.is_harvester():
				u.cmd_gather(c)
			else:
				others.append(u)
		fx.marker(p, Color(1.0, 0.8, 0.3))
		if others.is_empty():
			return
		sel = others
	_group_move(sel, p)
	fx.marker(p, Color(0.4, 1.0, 0.5))
	audio.unit_voice(sel[0], "move")


## التشكيل: 0 حر، 1 خط مواجهة، 2 صفوف (المدرعات أمام والمشاة خلفها والمدفعية في الخلف)
var formation := 0
const FORMATIONS := ["حر", "خط", "صفوف"]


func cycle_formation() -> void:
	formation = (formation + 1) % FORMATIONS.size()
	hud.msg("التشكيل: %s%s" % [FORMATIONS[formation], "" if formation == 0 else " — تسير المجموعة معاً بسرعة أبطأ وحداتها"], Color(0.6, 0.9, 1.0))
	hud.refresh_commands()


func _rank_of(u) -> int:
	if float(u.weapon.get("range", 0.0)) >= 22.0:
		return 2
	if u.is_infantry():
		return 1
	return 0


func _formation_move(ground: Array, p: Vector3) -> void:
	var c := Vector3.ZERO
	for u in ground:
		c += u.position
	c /= ground.size()
	var dir := Vector3(p.x - c.x, 0, p.z - c.z)
	dir = dir.normalized() if dir.length() > 0.5 else Vector3(0, 0, 1)
	var side := dir.cross(Vector3.UP).normalized()
	var rows: Array = []
	if formation == 1:
		var per := 10
		var i := 0
		while i < ground.size():
			rows.append(ground.slice(i, i + per))
			i += per
	else:
		for r in 3:
			var rank: Array = ground.filter(func(u) -> bool: return _rank_of(u) == r)
			var per := maxi(4, ceili(sqrt(ground.size() * 2.0)))
			var j := 0
			while j < rank.size():
				rows.append(rank.slice(j, j + per))
				j += per
	var slowest := INF
	for u in ground:
		slowest = minf(slowest, u.speed)
	var used := {}
	for ri in rows.size():
		var row: Array = rows[ri]
		# الأقرب يميناً يأخذ الموضع الأيمن (تقليل تقاطع المسارات)
		row.sort_custom(func(a, b) -> bool: return side.dot(a.position - c) < side.dot(b.position - c))
		for ci in row.size():
			var u = row[ci]
			var sp: float = 2.4 if u.is_infantry() else 3.2
			var tp: Vector3 = p - dir * (ri * 3.4) + side * ((ci - (row.size() - 1) * 0.5) * sp)
			var cell := grid.nearest_free(grid.to_cell(tp))
			while used.has(cell):
				cell = grid.nearest_free(cell + Vector2i(randi_range(-1, 1), randi_range(-1, 1)))
				if used.size() > 400:
					break
			used[cell] = true
			u.cmd_move(grid.to_world(cell))
			if ground.size() > 1 and not net_client:
				u.speed_cap = slowest


func _group_move(list: Array, p: Vector3) -> void:
	var ground: Array = list.filter(func(u) -> bool: return not u.air)
	var air: Array = list.filter(func(u) -> bool: return u.air)
	for i in air.size():
		var a := TAU * i / maxf(air.size(), 1)
		air[i].cmd_move(p + Vector3(cos(a), 0, sin(a)) * (0.0 if i == 0 else 3.5))
	if ground.is_empty():
		return
	if formation > 0 and ground.size() > 1:
		_formation_move(ground, p)
		return
	var slots := grid.free_slots(grid.to_cell(p), ground.size())
	if slots.is_empty():
		return
	ground.sort_custom(func(a, b) -> bool: return a.position.distance_squared_to(p) < b.position.distance_squared_to(p))
	for i in ground.size():
		var slot: Vector2i = slots[mini(i, slots.size() - 1)]
		var tp := grid.to_world(slot) if i > 0 else Vector3(p.x, 0, p.z)
		ground[i].cmd_move(tp)


func pick_entity(p: Vector3):
	var best = null
	var bd := INF
	for u in units:
		if not u.alive or (not allied(u.team, 0) and not u.visible):
			continue
		var d: float = Vector2(u.position.x - p.x, u.position.z - p.z).length()
		var r: float = u.radius + (2.2 if u.air else 1.0)
		if d < r and d < bd:
			bd = d
			best = u
	if best:
		return best
	for b in buildings:
		if b.alive and (b.team == 0 or b.visible) and b.rect().grow(0.3).has_point(Vector2(p.x, p.z)):
			return b
	for st in structures:
		if st.alive and st.visible and st.rect().grow(0.3).has_point(Vector2(p.x, p.z)):
			return st
	return null


func eject_selected() -> void:
	for e in selection:
		if (e is Structure or e is Building) and e.team == 0:
			e.eject()
	select([])


## زر «القاعدة»: الكاميرا تعود إلى مركز القيادة (أو أي مبنى متبقٍ)
func go_home() -> void:
	var best = null
	for b in buildings:
		if b.team == 0 and b.alive:
			if best == null or b.kind == "hq":
				best = b
			if b.kind == "hq":
				break
	if best:
		input_ctrl.center_on(best.position)
		haptic(15)


## اهتزاز خفيف (على الهاتف فقط، ويمكن إيقافه من الإعدادات)
static var vibration := true
var _haptic_cool := 0.0


func haptic(ms: int) -> void:
	if not vibration or not OS.has_feature("mobile") or autotest or demo:
		return
	if ms >= 40 and time < _haptic_cool:
		return
	if ms >= 40:
		_haptic_cool = time + 0.35
	Input.vibrate_handheld(ms, 0.6 if ms < 40 else 1.0)


func select(list: Array) -> void:
	waypoint_mode = false
	for e in selection:
		if Entity.valid(e):
			e.set_selected(false)
	selection = []
	for e in list:
		if Entity.valid(e):
			selection.append(e)
			e.set_selected(true)
	if placing != "":
		cancel_modes()
	if not selection.is_empty() and not selection[0].is_building() and selection[0].team == 0 and running:
		audio.unit_voice(selection[0], "select")
	hud.selection_changed()


func box_select(r: Rect2) -> void:
	var picked: Array = []
	var combat := false
	for u in units:
		if u.team != 0 or not u.alive or camera.is_position_behind(u.position):
			continue
		if r.has_point(camera.unproject_position(u.position)):
			picked.append(u)
			if u.can_attack():
				combat = true
	if combat:
		picked = picked.filter(func(u) -> bool: return u.can_attack())
	select(picked)


# ------------------------------------------------------------------ مجموعات التحكم

var groups: Array = [[], [], [], []]


func group_members(i: int) -> Array:
	groups[i] = (groups[i] as Array).filter(func(u) -> bool: return Entity.valid(u) and u.team == 0 and u in units)
	return groups[i]


## حفظ الوحدات المحددة في مجموعة
func group_assign(i: int) -> void:
	var us: Array = selection.filter(func(e) -> bool: return Entity.valid(e) and e.team == 0 and e is Unit)
	if us.is_empty():
		hud.msg("حدّد وحدات أولاً ثم اضغط مطولاً على رقم المجموعة لحفظها", Color(1.0, 0.8, 0.5))
		return
	groups[i] = us.duplicate()
	hud.msg("حُفظت المجموعة %d (%d وحدة)" % [i + 1, us.size()], Color(0.6, 1.0, 0.7))


## نقرة: تحديد المجموعة، ونقرة ثانية: تحريك الكاميرا إليها. فارغة: تُحفظ فيها الوحدات المحددة
func group_tap(i: int) -> void:
	var g := group_members(i)
	if g.is_empty():
		group_assign(i)
		return
	var same: bool = selection.size() == g.size() and g.all(func(u) -> bool: return u in selection)
	if same:
		var c := Vector3.ZERO
		for u in g:
			c += u.position
		input_ctrl.center_on(c / g.size())
	else:
		select(g)


func select_army() -> void:
	select(units.filter(func(u) -> bool: return u.team == 0 and u.can_attack()))


## الوحدات المتضررة (أقل من 60%): لإرسالها للإصلاح
func select_damaged() -> void:
	var l: Array = units.filter(func(u) -> bool: return u.team == 0 and u.alive and u.can_attack() and u.hp < u.max_hp * 0.6)
	if l.is_empty():
		hud.msg("لا توجد وحدات متضررة", Color(0.7, 1.0, 0.7))
		return
	select(l)
	hud.msg("%d وحدة متضررة — أرسلها قرب المصنع أو ورشة الإصلاح لتُصلَح" % l.size(), Color(1.0, 0.8, 0.5))


## الوحدات القتالية الواقفة بلا عمل
func select_idle() -> void:
	var l: Array = units.filter(func(u) -> bool: return u.team == 0 and u.alive and u.can_attack() and u.state == Unit.IDLE and not u.guarding)
	if l.is_empty():
		hud.msg("كل الوحدات مشغولة", Color(0.7, 1.0, 0.7))
		return
	select(l)
	input_ctrl.center_on(l[0].position)


func select_kind(kind: String) -> void:
	var list: Array = []
	for b in buildings:
		if b.team == 0 and b.kind == kind:
			list.append(b)
	for u in units:
		if u.team == 0 and u.kind == kind:
			list.append(u)
	if list.is_empty():
		return
	if list[0].is_building():
		# انتقل بين مباني النوع نفسه في كل نقرة
		var idx := 0
		if selection.size() == 1 and selection[0] in list:
			idx = (list.find(selection[0]) + 1) % list.size()
		select([list[idx]])
		input_ctrl.center_on(list[idx].position)
	else:
		select(list)
		input_ctrl.center_on(list[0].position)


func stop_selected() -> void:
	waypoint_mode = false
	for e in selection:
		if Entity.valid(e) and not e.is_building():
			e.guarding = false
			e.waypoints.clear()
			e.cmd_stop()


var waypoint_mode := false


func player_guard() -> void:
	cancel_modes()
	targeting = "guard"
	hud.msg("انقر النقطة التي تحرسها الوحدات", Color(0.6, 0.9, 1.0))


func toggle_waypoints() -> void:
	cancel_modes()
	waypoint_mode = not waypoint_mode
	hud.msg("وضع نقاط المسار: انقر الأرض لإضافة نقاط بالترتيب" if waypoint_mode else "انتهى وضع نقاط المسار",
		Color(0.6, 0.9, 1.0))
	hud.refresh_commands()


func sell_selected() -> void:
	if selection.size() != 1 or not selection[0].is_building():
		return
	var b: Building = selection[0]
	if b.team != 0 or b.kind == "hq":
		return
	select([])
	if net_client:
		net_cmd_bld(b, "sell", [])
		hud.msg("بِيع: %s" % b.data.name)
		return
	var refund := sell_building(0, b)
	hud.msg("بِيع: %s (+$%d)" % [b.data.name, int(refund)])


## بيع مبنى: يعيد جزءاً من ثمنه وثمن طابوره
func sell_building(team: int, b: Building) -> float:
	if not b.alive or b.team != team or b.kind == "hq":
		return 0.0
	var refund: float = Data.BUILDINGS[b.kind].cost * (0.5 * (b.hp / b.max_hp) if b.complete else 0.75 * b.progress + 0.25)
	teams[team].money += refund
	for k in b.queue:
		teams[team].money += Data.UPGRADES[k.substr(1)].cost if k.begins_with("@") else Data.UNITS[k].cost
	b.alive = false
	fx.explosion(b.position, 0.6)
	_remove_building(b)
	_check_victory()
	return refund


## حين تقل أهداف الخصم المتبقية تُكشف مواقعها على الخريطة حتى يستطيع اللاعب إنهاء المعركة
var reveal_targets: Array = []
var _reveal_told := {}


func _reveal_last(left: Dictionary) -> void:
	reveal_targets.clear()
	for t in teams:
		if t.defeated or not hostile(t.id, 0) or not left.has(t.id):
			continue
		var l: Array = left[t.id]
		if l.size() <= 4:
			reveal_targets.append_array(l)
			if not _reveal_told.has(t.id) and running:
				_reveal_told[t.id] = true
				hud.msg("بقي للعدو %d أهداف فقط — ظهرت مواقعها على الخريطة" % l.size(), Color(1.0, 0.85, 0.4))


func notify_enemy_wave() -> void:
	if time - attack_msg_t > 20.0:
		attack_msg_t = time
		hud.msg("تحذير: العدو يرسل قوة هجومية!", Color(1.0, 0.45, 0.35))


# ------------------------------------------------------------------ الاختبار الآلي واللقطات

var super_test := false
var _super_i := 0


var feature_test := false
var _vt_step := 0
var _vt_dozer: Unit


## اختبار النصر: يبقى للخصم جرافة مختبئة وجدار وحقل ألغام فقط
var _form_units: Array = []
var _form_dst := Vector3.ZERO
var _form_t := -1.0


## اختبار التشكيل: دبابات ومشاة ومدفعية تتحرك بتشكيل «صفوف» وتُفحص مواقعها
func _form_step() -> void:
	if _form_t < 0.0 and time > 3.0:
		var hq0 = null
		for b in buildings:
			if b.team == 0 and b.kind == "hq":
				hq0 = b
		var kinds := ["tank", "tank", "tank", "rifle", "rifle", "rifle", "rifle", "artillery", "artillery", "jeep"]
		for i in kinds.size():
			var u := spawn_unit(0, kinds[i], hq0)
			u.position = hq0.position + Vector3(randf_range(-8, 8), 0, randf_range(6, 14))
			_form_units.append(u)
		var dst: Vector3 = hq0.position + Vector3(0, 0, 40)
		dst = grid.to_world(grid.nearest_free(grid.to_cell(dst)))
		_form_dst = dst
		formation = 2
		select(_form_units)
		_group_move(_form_units, dst)
		_form_t = time
		print("FORMTEST start caps=", _form_units.map(func(u): return snappedf(u.speed_cap, 0.1)))
	elif _form_t > 0.0 and time - _form_t > 25.0:
		var c := Vector3.ZERO
		for u in _form_units:
			c += u.position
		for u in _form_units:
			print("FORMTEST %s rank=%d st=%d dz=%.1f" % [u.kind, _rank_of(u), u.state, u.position.z - _form_dst.z])
		_form_t = 1e9
		get_tree().quit(0)


func _victory_step() -> void:
	if _vt_step == 0 and time > 4.0:
		_vt_step = 1
		var c := grid.to_cell(grid.to_world(base_cells[1]))
		var w := place_site(1, "wall", grid.nearest_free(c + Vector2i(-12, 6)))
		w.finish_instantly()
		var m := place_site(1, "minefield", grid.nearest_free(c + Vector2i(-10, 10)))
		m.finish_instantly()
		for b in buildings.duplicate():
			if b.team == 1 and not b.kind in ["wall", "minefield", "demo_trap"]:
				b.take_damage(1e7, null)
		for u in units.duplicate():
			if u.team == 1:
				if u.is_dozer() and _vt_dozer == null:
					_vt_dozer = u
					u.position = grid.to_world(grid.nearest_free(Vector2i(Data.MAP_W / 2, Data.MAP_H - 6)))
					u.cmd_stop()
				else:
					u.take_damage(1e7, null)
		for a in ais.duplicate():
			if a.team == 1:
				ais.erase(a)
	elif _vt_step == 1 and time > 8.0:
		_vt_step = 2
		print("VICTORY revealed=%d dozer_revealed=%s game_over=%s" % [reveal_targets.size(), _vt_dozer in reveal_targets, game_over])
		_vt_dozer.take_damage(1e7, null)
	elif _vt_step == 2 and time > 12.0:
		_vt_step = 3
		print("VICTORY after_dozer game_over=%s" % game_over)


var _st_step := 0
var _st: Dictionary = {}


## اختبار التخفي والكشف والألغام والعبوات الناسفة
func _stealth_step() -> void:
	var mid := grid.to_world(grid.nearest_free(Vector2i(Data.MAP_W - 22, Data.MAP_H - 22)))
	if _st_step == 0 and time > 3.0:
		_st_step = 1
		var c := spawn_at(1, "commando", mid)
		var r := spawn_at(0, "tank", mid + Vector3(22, 0, 0))
		r.cmd_stop()
		c.cmd_stop()
		_st = {"c": c, "r": r}
	elif _st_step == 1 and time > 5.0:
		_st_step = 2
		var e = find_enemy(_st.r.position, 0, 30.0, _st.r.weapon)
		print("STEALTH hidden_from_tank=%s" % (e != _st.c))
		var j := spawn_at(0, "jeep", mid + Vector3(8, 0, 4))
		j.cmd_stop()
	elif _st_step == 2 and time > 7.0:
		_st_step = 3
		var e = find_enemy(_st.r.position, 0, 30.0, _st.r.weapon)
		print("STEALTH detected_by_jeep=%s" % (e == _st.c))
		if Entity.valid(_st.c):
			_st.c.take_damage(99999.0, null)
		var mc := grid.nearest_free(grid.to_cell(mid + Vector3(-20, 0, 0)))
		var mb := place_site(1, "minefield", mc)
		mb.finish_instantly()
		_st.mine = mb
		var t := spawn_at(0, "tank", mb.position + Vector3(-3.5, 0, 0))
		t.cmd_move(mb.position + Vector3(3.5, 0, 0))
		print("MINE tank_start_dist=%.1f mine_cell_free=%s path=%d" % [t.position.distance_to(mb.position), grid.is_free(grid.to_cell(mb.position)), t.path.size() if t.get("path") != null else -1])
		_st.tank = t
		print("MINE stealthed=%s visible_to_player=%s" % [mb.stealthed(), detected(mb, 0)])
	elif _st_step == 3 and time > 16.0:
		_st_step = 4
		print("MINE exploded=%s tank_hp=%.0f/%.0f tank_dist=%.1f mine_alive=%s" % [not Entity.valid(_st.mine), _st.tank.hp, _st.tank.max_hp, _st.tank.position.distance_to(_st.mine.position) if Entity.valid(_st.mine) else -1.0, Entity.valid(_st.mine)])
		# العبوة الناسفة: البطل يهاجم مبنى معادياً
		var hq1 = null
		for b in buildings:
			if b.team == 1 and b.kind == "hq":
				hq1 = b
		var cm := spawn_at(0, "commando", hq1.position + Vector3(9, 0, 9))
		cm.cmd_attack(hq1)
		_st.hq = hq1
		_st.hq_hp = hq1.hp
	elif _st_step == 4 and time > 32.0:
		_st_step = 5
		print("C4 hq_hp %.0f -> %.0f" % [_st.hq_hp, _st.hq.hp if Entity.valid(_st.hq) else 0.0])
var save_test := false
var jet_test := false
static var _save_test_done := false
var _ft := {}


## اختبار الميزات: ركوب الناقلة وإصلاح المباني
func _feature_step() -> void:
	var hq = null
	for b in buildings:
		if b.team == 0 and b.kind == "hq":
			hq = b
	if hq == null:
		return
	if time > 12.0 and not _ft.has("spawn"):
		_ft.spawn = true
		var base: Vector3 = hq.dock_point() + Vector3(8, 0, 6)
		_ft.apc = spawn_at(0, "apc", base)
		_ft.inf = []
		for i in 3:
			var r := spawn_at(0, "rifle", base + Vector3(-4 - i, 0, 3))
			r.cmd_enter(_ft.apc)
			_ft.inf.append(r)
		var bk := Building.new()
		var bc: Vector2i = grid.to_cell(hq.dock_point() + Vector3(-10, 0, 8))
		_ft.bunker = bk
		bk.setup(self, 0, "bunker", bc, ground_y(bc.x * Data.CELL, bc.y * Data.CELL))
		world.add_child(bk)
		buildings.append(bk)
		bk.complete = true
		bk.hp = bk.max_hp
		for i in 2:
			var r2 := spawn_at(0, "rifle", base + Vector3(-12, 0, 6 + i))
			r2.cmd_enter(bk)
		var tns: Array = []
		for off in [Vector2i(-6, 12), Vector2i(10, -14)]:
			var tc: Vector2i = grid.to_cell(hq.position) + off
			var tb := Building.new()
			tb.setup(self, 0, "tunnel", tc, ground_y(tc.x * Data.CELL, tc.y * Data.CELL))
			world.add_child(tb)
			buildings.append(tb)
			tb.complete = true
			tns.append(tb)
		_ft.tunnels = tns
		var tk := spawn_at(0, "tank", tns[0].dock_point() + Vector3(2, 0, 2))
		tk.cmd_enter(tns[0])
		_ft.tk = tk
		teams[0].stance = "defense"
		teams[0].counts["strategy"] = 1
		hq.take_damage(hq.max_hp * 0.5, null)
		_ft.hp0 = hq.hp
		for u in units:
			if u.team == 0 and u.is_dozer():
				u.cmd_build(hq)
	if time > 44.0 and _ft.has("check") and not _ft.has("check2"):
		_ft.check2 = true
		var g0: Unit = _ft.inf[0]
		var w0: Unit = _ft.inf[1]
		print("FEATURE guard_dist=%.1f guarding=%s wp_dist=%.1f wps_left=%d" % [
			Vector2(g0.position.x - _ft.guard_p.x, g0.position.z - _ft.guard_p.z).length(), g0.guarding,
			Vector2(w0.position.x - _ft.wp_end.x, w0.position.z - _ft.wp_end.z).length(), w0.waypoints.size()])
	if time > 30.0 and not _ft.has("check"):
		_ft.check = true
		print("FEATURE apc_passengers=%d hq_hp %.0f -> %.0f bunker=%d" % [_ft.apc.passengers.size(), _ft.hp0, hq.hp, _ft.bunker.occupants.size()])
		_ft.apc.unload()
		var g0: Unit = _ft.inf[0]
		g0.cmd_guard(g0.position + Vector3(6, 0, 0))
		_ft.guard_p = g0.guard_pos
		var w0: Unit = _ft.inf[1]
		w0.add_waypoint(w0.position + Vector3(8, 0, 0))
		w0.add_waypoint(w0.position + Vector3(8, 0, 8))
		_ft.wp_end = w0.position + Vector3(8, 0, 8)
		print("FEATURE after_unload=%d units_has=%s" % [_ft.apc.passengers.size(), _ft.inf[0] in units])
		print("FEATURE tunnel_pool=%d stance_def=%s" % [teams[0].tunnel_pool.size(), teams[0].stance_on("defense")])
		_ft.tunnels[1].tunnel_exit()
		print("FEATURE tunnel_exit pool=%d tank_at_exit=%.1f" % [teams[0].tunnel_pool.size(), _ft.tk.position.distance_to(_ft.tunnels[1].position)])


func _tech_owned(tm: int) -> Array:
	var out: Array = []
	for st in structures:
		if st.team == tm and st.kind != "oil" and st.is_oil():
			out.append(st.kind)
	return out


func _count_garr(tm: int) -> int:
	var n := 0
	for b in buildings:
		if b.team == tm:
			n += b.occupants.size()
	return n


func _count_apc(tm: int) -> int:
	var n := 0
	for u in units:
		if u.team == tm:
			n += u.passengers.size()
	return n


func _jet_step() -> void:
	var hq = null
	for b in buildings:
		if b.team == 0 and b.kind == "hq":
			hq = b
	if hq == null:
		return
	if time > 8.0 and not _ft.has("af"):
		_ft.af = true
		var c: Vector2i = grid.to_cell(hq.position) + Vector2i(8, -10)
		var af := place_site(0, "airfield", c)
		af.finish_instantly()
		on_unit_produced(af, "fighter")
		on_unit_produced(af, "bomber")
		_ft.jets = units.filter(func(u) -> bool: return u.jet)
		var enemy = null
		for b in buildings:
			if b.team == 1 and b.kind == "hq":
				enemy = b
		_ft.enemy = enemy
		_ft.ehp = enemy.hp
		for j in _ft.jets:
			if "--jet-guard" in OS.get_cmdline_user_args():
				_ft.gp = af.position + Vector3(-40, 0, -30)
				j.cmd_guard(_ft.gp)
			else:
				j.cmd_attack(enemy)
		print("JET launched ", _ft.jets.size(), " landed=", _ft.jets[0].landed)
	if _ft.has("gp") and time > 40.0 and not _ft.has("gtank"):
		_ft.gtank = spawn_at(1, "tank", _ft.gp + Vector3(6, 0, 4))
		print("JET enemy tank spawned near guard point")
	if _ft.has("gp") and int(time) % 2 == 0 and not _ft.has("g%d" % int(time)):
		_ft["g%d" % int(time)] = true
		for j in _ft.jets:
			if is_instance_valid(j):
				print("JETG t=%d %s ph=%s st=%d ammo=%d dist=%.1f alt=%.1f tank_hp=%s" % [time, j.kind, j.gphase, j.state, j.ammo,
					Vector2(j.position.x - _ft.gp.x, j.position.z - _ft.gp.z).length(), j.alt,
					str(_ft.gtank.hp) if _ft.has("gtank") and is_instance_valid(_ft.gtank) and _ft.gtank.alive else "-"])
		return
	if _ft.has("af") and int(time) % 2 == 0 and not _ft.has("t%d" % int(time)):
		_ft["t%d" % int(time)] = true
		for j in _ft.jets:
			if is_instance_valid(j):
				print("JET t=%d %s ph=%s pos=(%.0f,%.0f) ammo=%d landed=%s alt=%.1f state=%d enemy_hp=%.0f/%.0f r=%s h=%.2f" % [time, j.kind, j.gphase, j.position.x, j.position.z, j.ammo, j.landed, j.alt, j.state, _ft.enemy.hp if is_instance_valid(_ft.enemy) else -1, _ft.ehp, str(j.groute), j.heading])


func _duel_tick() -> void:
	if _duel_step == 0 and time > 2.0:
		_duel_step = 1
		ais.clear()
		var mid := grid.to_world(grid.nearest_free(Vector2i(Data.MAP_W / 2, Data.MAP_H / 2)))
		for i in int(duel[3]):
			var c := grid.nearest_free(grid.to_cell(mid + Vector3(-3 + i * 6, 0, 0)))
			var b := place_site(1, duel[2], c)
			b.finish_instantly()
			_duel_d.append(b)
		teams[1].power_made += 500
		for i in int(duel[1]):
			var u := spawn_at(0, duel[0], mid + Vector3(-6 + i * 3, 0, 40))
			_duel_u.append(u)
		for u in _duel_u:
			u.cmd_attack(_duel_d[0])
	elif _duel_step == 1:
		var du := _duel_u.filter(func(u) -> bool: return Entity.valid(u))
		var dd := _duel_d.filter(func(b) -> bool: return Entity.valid(b))
		for u in du:
			if u.state == Unit.IDLE and not dd.is_empty():
				u.cmd_attack(dd[0])
		if du.is_empty() or dd.is_empty() or time > 200.0:
			_duel_step = 2
			print("DUEL %s x%s vs %s x%s -> units_left=%d defs_left=%d t=%.0f" % [duel[0], duel[1], duel[2], duel[3], du.size(), dd.size(), time])
			get_tree().quit(0)


func _autotest_step(delta: float) -> void:
	if not duel.is_empty():
		_duel_tick()
		return
	if jet_test:
		_jet_step()
	if save_test and time > 90.0 and not _save_test_done:
		_save_test_done = true
		SaveGame.write(self)
		print("SAVETEST saved units=%d buildings=%d money=%d" % [units.size(), buildings.size(), int(teams[0].money)])
		var d := SaveGame.read()
		pending_load = d
		saved_map = int(d.map)
		autotest_limit = 1e9
		get_tree().reload_current_scene()
		return
	if feature_test:
		_feature_step()
	if "--stealth-test" in OS.get_cmdline_user_args():
		_stealth_step()
	if "--victory-test" in OS.get_cmdline_user_args():
		_victory_step()
	if "--form-test" in OS.get_cmdline_user_args():
		_form_step()
	# اختبار الأسلحة الاستراتيجية: يطلق كل سلاح على قاعدة الخصم بالتتابع
	if super_test and time > 20.0 + _super_i * 12.0 and _super_i < Data.FACTIONS.size():
		var tgt := Vector3(Data.MAP_W, 0, Data.MAP_H) * Data.CELL * 0.5
		tgt.y = ground_y(tgt.x, tgt.z)
		print("SUPER ", Data.FACTIONS[_super_i].super.id)
		fx.superweapon(Data.FACTIONS[_super_i].super.id, 0, tgt + Vector3(0, 4, -30), tgt)
		_super_i += 1
	if "--prod-debug" in OS.get_cmdline_user_args() and int(time) % 30 == 0 and not has_meta("pd%d" % int(time)):
		set_meta("pd%d" % int(time), true)
		for b in buildings:
			if b.team == 0 and b.kind in ["airfield", "factory", "barracks"]:
				print("PROD t=%d %s complete=%s q=%s prog=%.2f money=%d saving=%s" % [time, b.kind, b.complete, b.queue, b.get("prod_t") if b.get("prod_t") != null else -1, teams[0].money, ais[ais.size() - 1].saving_for])
	if "--harv-debug" in OS.get_cmdline_user_args() and int(time) % 15 == 0 and not has_meta("hd%d" % int(time)):
		set_meta("hd%d" % int(time), true)
		for u in units:
			if u.kind == "harvester":
				print("HARV t=%d team%d st=%d pos=(%.0f,%.0f) ore=%s cargo=%.0f dock=%s path=%d" % [time, u.team, u.state, u.position.x, u.position.z, u.ore_cell, u.cargo, u.dock.kind if Entity.valid(u.dock) else "-", u.path.size()])
	report_t -= delta
	if report_t <= 0.0:
		report_t = 60.0
		_print_report()
	if time > autotest_limit:
		print("AUTOTEST TIMEOUT time=%.0f" % time)
		_print_report()
		get_tree().quit(0)


var shot_pick := false
var shot_jets := false
var shot_defs := false
var shot_damage := false


func _frame_battle() -> void:
	ais.clear()
	if shot_defs:
		var hq0 = null
		for b in buildings:
			if b.team == 0 and b.kind == "hq":
				hq0 = b
		var c0: Vector2i = grid.to_cell(hq0.position) + Vector2i(6, -8)
		var i := 0
		for k in ["radar", "tunnel", "hacker", "strategy"]:
			var o: Vector2i = c0 + Vector2i([0, 3, 6, 10][i], 0)
			var bk := place_site(0, k, o)
			bk.add_progress(999.0)
			if shot_damage:
				bk.hp = bk.max_hp * [0.9, 0.55, 0.2, 0.25][i]
				bk._update_fire()
			i += 1
		input_ctrl.center_on(grid.to_world(c0 + Vector2i(5, 0)))
		input_ctrl.dist = shot_dist
		input_ctrl._apply()
		return
	if shot_jets:
		var hqj = null
		for b in buildings:
			if b.team == 0 and b.kind == "hq":
				hqj = b
		var cj: Vector2i = grid.to_cell(hqj.position) + Vector2i(8, -10)
		var af := place_site(0, "airfield", cj)
		af.finish_instantly()
		var pj: Array = []
		for k in ["fighter", "fighter"]:
			on_unit_produced(af, k)
			pj.append(units[-1])
		# الأولى تتحرك فوراً (درج ثم إقلاع)، وقاذفة عائدة بلا ذخيرة تهبط على المدرج
		pj[0].cmd_move(af.position + Vector3(-70, 0, -70))
		var fb: Unit = spawn_at(0, "bomber", af.position + Vector3(-60, 0, 10))
		fb.home = null
		fb.landed = false
		fb.alt = Data.AIR_HEIGHT + 5.0
		fb.ammo = 0
		fb.state = Unit.IDLE
		input_ctrl.center_on(af.position)
		input_ctrl.dist = shot_dist
		input_ctrl._apply()
		return
	if shot_pick:
		teams[0].cmd_points = 11000.0
		hud.rebuild_powers()
		hud.show_pick(true)
	if shot_at.x >= 0.0:
		input_ctrl.center_on(Vector3(shot_at.x, 0, shot_at.y))
		input_ctrl.dist = shot_dist
		input_ctrl._apply()
		return
	if shot_showcase:
		var hq = null
		for b in buildings:
			if b.team == 0 and b.kind == "hq":
				hq = b
		var c: Vector3 = hq.position + Vector3(10, 0, -12)
		var made: Array = []
		var lay := [["tank", Vector3(0, 0, 0)], ["rifle", Vector3(-3.5, 0, 3)], ["rifle", Vector3(-2, 0, 3.6)],
			["rocket", Vector3(-0.5, 0, 3.8)], ["rifle", Vector3(1.2, 0, 3.6)], ["rocket", Vector3(2.8, 0, 3.2)],
			["jeep", Vector3(4.5, 0, -0.5)], ["heavy_tank", Vector3(-6.0, 0, -1.0)],
			["old_tank", Vector3(-1.0, 0, -6.5)], ["flak_tank", Vector3(5.0, 0, -6.0)],
			["technical", Vector3(9.5, 0, 2.0)]]
		if not shot_lay.is_empty():
			lay = []
			for i in shot_lay.size():
				lay.append([shot_lay[i], Vector3((i % 4) * 5.5 - 8.0, 0, floorf(i / 4.0) * -6.0 + 3.0)])
		if not shot_lay.is_empty() and Data.BUILDINGS.has(shot_lay[0]):
			# لقطة مبانٍ: صف من المباني المطلوبة أمام القاعدة
			var c0 := grid.to_cell(c) + Vector2i(-3, 7)
			var ox := 0
			for k in shot_lay:
				var bsz: Vector2i = Data.BUILDINGS[k].size
				var bb := place_site(0, k, c0 + Vector2i(ox, 0))
				bb.finish_instantly()
				ox += bsz.x + (1 if k != "wall" else 0)
			input_ctrl.center_on(grid.to_world(c0 + Vector2i(ox / 2, 1)))
			input_ctrl.dist = shot_dist
			input_ctrl._apply()
			return
		for l in lay:
			var u := spawn_unit(0, l[0], hq)
			u.position = c + (l[1] as Vector3)
			u.position.y = ground_y(u.position.x, u.position.z)
			u.heading = 0.4
			u.cmd_stop()
			made.append(u)
		if shot_lay.is_empty():
			for k in [[0, -1.1], [6, -1.3]]:
				if made[k[0]].turret:
					made[k[0]].turret.rotation.y = k[1]
		var turn := 1.2
		for u in (made if not shot_lay.is_empty() else made.slice(7)):
			if u.turret:
				u.turret.rotation.y = turn
				turn = -turn * 0.9
		if shot_fx:
			var tank: Unit = made[0]
			var tn: Node3D = tank.turret if tank.turret else tank.model.root
			var dir := (tn.global_transform.basis * Vector3(0, 0, 1))
			fx.shot(tn.global_transform * (tank.model.muzzle as Vector3), tank.position + Vector3(dir.x, 0, dir.z).normalized() * 30.0, "shell", null, 0.0, tank)
			fx.explosion(c + Vector3(-7, 0.5, -5), 1.3)
			fx.explosion(c + Vector3(9, 0.5, -9), 0.5)
			var r: Unit = made[3]
			fx.shot(r.position + Vector3(0, 1.7, 0.5), c + Vector3(-12, 1, -22), "rocket", null, 0.0, r)
			for b in buildings:
				if b.team == 0 and b.kind == "power":
					fx.building_destroyed(b)
					_remove_building(b)
					break
			# نبطئ الزمن جداً حتى تلتقط اللقطة المؤثرات في ذروتها (العرض البرمجي بطيء)
			set_deferred("_slow_mo", true)
		for u in units:
			if not u in made:
				u.cmd_stop()
		if shot_run:
			for u in made:
				u.cmd_move(u.position + Vector3(-40, 0, -6))
		input_ctrl.center_on(c + Vector3(0, 0, 1.5))
		input_ctrl.dist = shot_dist
		input_ctrl._apply()
		select([made[1]])
		return
	if shot_base:
		for b in buildings:
			if b.team == 0 and b.kind == "hq":
				input_ctrl.center_on(b.position + Vector3(4, 0, -2))
		input_ctrl.dist = 44.0
		input_ctrl._apply()
		for u in units:
			if u.team == 0 and u.is_dozer():
				select([u])
				return
		return
	var best = null
	var best_n := 0
	for u in units:
		if u.team != 0:
			continue
		var n := 0
		for v in units:
			if v.team != 0 and v.position.distance_to(u.position) < 22.0:
				n += 1
		if n > best_n:
			best_n = n
			best = u
	if best:
		input_ctrl.center_on(best.position + Vector3(0, 0, -4))
	else:
		input_ctrl.center_on(grid.to_world(base_cells[0]) + Vector3(10, 0, -10))
	input_ctrl.dist = shot_dist
	input_ctrl._apply()
	var near: Array = []
	for u in units:
		if u.team == 0 and u.can_attack() and u.position.distance_to(input_ctrl.focus) < 25.0:
			near.append(u)
	select(near)


var _slow_mo := false


func _take_shot() -> void:
	if shot_fx:
		await get_tree().process_frame
		Engine.time_scale = 0.03
	for i in shot_frames:
		await get_tree().process_frame
	if shot_wait > 0.0:
		# يترك المشهد يجري (مثلاً الطائرات تدرج وتقلع) قبل التصوير
		# المدة تُحسب من لحظة تجهيز المشهد (shot_time)
		while time - shot_time < shot_wait:
			await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png(shot_path)
	print("SHOT saved ", shot_path)
	get_tree().quit(0)


func _print_report() -> void:
	var wet := 0
	var wk := {}
	for u in units:
		if u.alive and not u.air and not grid.is_free(grid.to_cell(u.position)) and u.garrison == null:
			wet += 1
			wk[u.kind] = wk.get(u.kind, 0) + 1
	print("BLOCKED_UNITS n=%d %s" % [wet, wk])
	print("PERF t=%.0f fps=%.0f objects=%d nodes=%d draw_calls=%d prims=%d fx_temps=%d" % [time, Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		fx.temps.size()])
	for t in teams:
		var n := 0
		var kinds := {}
		for u in units:
			if u.team == t.id:
				n += 1
				kinds[u.kind] = kinds.get(u.kind, 0) + 1
		print("t=%4.0f team%d money=%5d power=%d/%d rank=%d buildings=%s units=%d %s built=%d lost=%d kills=%d harvested=%d ups=%s pw=%s garr=%d apc=%d tech=%s" % [
			time, t.id, int(t.money), t.power_used, t.power_made, t.rank(), t.counts, n, kinds, t.units_built,
			t.units_lost, t.kills, int(t.harvested), t.upgrades.keys(), t.chosen, _count_garr(t.id), _count_apc(t.id), _tech_owned(t.id)])


# ------------------------------------------------------------------ اللعب الجماعي (واي فاي)

var _dummy_b: Building


func _net_dummy() -> Building:
	if _dummy_b == null:
		_dummy_b = Building.new()
	return _dummy_b


func _reg(e: Entity) -> void:
	if net_client:
		return
	e.nid = next_nid
	next_nid += 1
	by_nid[e.nid] = e


## المضيف: حدث مؤثرات يُعاد تشغيله عند العملاء
func net_emit(name: String, args: Array) -> void:
	if net_host:
		Net.emit_event(name, NetSync.encode(args))


func net_cmd_main(f: String, args: Array) -> void:
	Net.send_cmd({"f": "main", "a": [f, NetSync.encode(args)]})


func net_cmd_unit(u: Unit, m: String, args: Array) -> void:
	Net.send_cmd({"f": "unit", "a": [u.nid, m, NetSync.encode(args)]})


func net_cmd_bld(b: Entity, m: String, args: Array) -> void:
	Net.send_cmd({"f": "bld", "a": [b.nid, m, NetSync.encode(args)]})


func net_cmd_simple(f: String, v) -> void:
	Net.send_cmd({"f": f, "a": [v]})


func net_snapshot(for_team: int, with_teams: bool) -> Dictionary:
	return ns.snapshot(for_team, with_teams)


func net_exec(team: int, c: Dictionary) -> void:
	ns.exec(team, c)


func net_apply(d: Dictionary) -> void:
	if ns:
		ns.apply(d)


func net_event(name: String, args: Array) -> void:
	if ns:
		ns.event(name, args)


## العميل: وحدة جديدة رآها في لقطة المضيف
func net_spawn_unit(nid: int, kind: String, team: int, p: Vector3) -> Unit:
	var u := Unit.new()
	u.setup(self, team, kind)
	u.nid = nid
	by_nid[nid] = u
	world.add_child(u)
	u.position = p
	u.net_pos = p
	units.append(u)
	if team == 0 and running and time > 3.0:
		audio.say("unit_ready")
	return u


func net_place_building(nid: int, kind: String, team: int, o: Vector2i) -> Building:
	var b := place_site(team, kind, o)
	b.nid = nid
	by_nid[nid] = b
	return b


func net_remove(e: Entity) -> void:
	by_nid.erase(e.nid)
	if e in selection:
		selection.erase(e)
		e.set_selected(false)
		hud.selection_changed()
	e.alive = false
	if e is Building:
		buildings.erase(e)
		for y in e.size.y:
			for x in e.size.x:
				grid.set_block(e.origin + Vector2i(x, y), MapGrid.FREE)
	else:
		units.erase(e)
	e.queue_free()


## العميل: لا محاكاة؛ تحريك الوحدات نحو مواقعها المستلمة وتحديث المؤثرات والضباب
func _client_tick(delta: float) -> void:
	time += delta
	for u in units:
		if u.alive:
			u.net_tick(delta)
	for b in buildings:
		if b.alive:
			b.net_tick(delta)
	_announcer_checks()
	fog_t -= delta
	if fog_t <= 0.0:
		fog_t = 0.25
		_victory_t -= 0.25
		if _victory_t <= 0.0:
			_victory_t = 2.0
			_net_defeat_check()
		fog.update(self, 0)
		_apply_visibility()
		_flush_ore()
	if placing != "":
		_update_ghost_validity()


var _net_lost_shown := false


## هزيمة اللاعب في معركة جماعية: تظهر الشاشة لكن المعركة تستمر حتى يبقى تحالف واحد
func _net_defeat_check() -> void:
	if _net_lost_shown or game_over:
		return
	var alive := false
	for b in buildings:
		if b.team == 0 and b.alive and not b.kind in ["wall", "minefield", "demo_trap"]:
			alive = true
	for u in units:
		if u.team == 0 and u.alive and u.is_dozer():
			alive = true
	if not alive and time > 10.0:
		_net_lost_shown = true
		fog.reveal_all = true
		hud.show_end(false, "هُزم جيشك — المعركة مستمرة بين البقية")


func net_over(alliance: int) -> void:
	if game_over:
		return
	game_over = true
	var won: bool = alliance == teams[0].alliance
	fog.reveal_all = true
	fog.update(self, 0)
	_apply_visibility()
	var p := teams[0]
	hud.show_end(won, "المدة: %d:%02d\nالوحدات المنتجة: %d\nالأعداء المدمَّرون: %d" % [int(time) / 60, int(time) % 60, p.units_built, p.kills])
	audio.play_music("victory" if won else "defeat", 1.0)
	audio.say("victory" if won else "defeat", true)


## المضيف: لاعب خرج من المعركة فيتولى الكمبيوتر جيشه
func net_player_left(team: int) -> void:
	ais.append(AI.new(self, team, 1))
	hud.msg("خرج لاعب — الكمبيوتر يقود جيشه الآن", Color(1.0, 0.8, 0.4))


func net_host_lost() -> void:
	if game_over:
		return
	game_over = true
	hud.show_end(false, "انقطع الاتصال بالمضيف")


# ------------------------------------------------------------------ صور قدرات القائد (السلاح نفسه)

## أرض مكشوفة بلا موارد ولا عوائق (لتصوير البطاقات)
func _open_ground(c: Vector3) -> Vector3:
	var best_c := grid.to_cell(c)
	var best_s := -1
	for yy in range(8, Data.MAP_H - 8, 3):
		for xx in range(8, Data.MAP_W - 8, 3):
			var ok := 0
			for dy in range(-7, 8, 2):
				for dx in range(-7, 8, 2):
					var cc := Vector2i(xx + dx, yy + dy)
					if grid.is_free(cc) and grid.ore_at(cc) <= 0.0:
						ok += 1
			if ok > best_s:
				best_s = ok
				best_c = Vector2i(xx, yy)
	var p := grid.to_world(best_c)
	p.y = ground_y(p.x, p.z)
	return p


## وحدة مجمّدة للتصوير: بلا منطق ولا حركة، في موضع واتجاه محددين
var _posed: Array = []


func _pose_unit(kind: String, p: Vector3, yaw: float, air := false) -> Unit:
	var u := spawn_at(0, kind, p)
	u.set_process(false)
	u.set_physics_process(false)
	units.erase(u)      # خارج منطق المعركة: لا يتحرك ولا يُستهدف
	_posed.append(u)
	u.heading = yaw
	u.body.rotation.y = yaw
	if air:
		u.global_position = p
	# الصورة للسلاح وحده: بلا حلقات تحديد أو ظلال أرضية أو علامات
	for ch in u.get_children():
		if ch != u.body and ch is Node3D:
			ch.visible = false
	for ch in u.body.get_children():
		if ch is MeshInstance3D and ch.material_override is ShaderMaterial and (ch.material_override as ShaderMaterial).shader.resource_path.contains("sel_ring"):
			ch.visible = false
	return u


func _world_aabb(n: Node, acc: Array) -> void:
	if n is VisualInstance3D and n.visible and not (n is Decal) and not (n is Light3D) and not (n is GPUParticles3D) and not (n is CPUParticles3D):
		var b: AABB = (n as VisualInstance3D).global_transform * (n as VisualInstance3D).get_aabb()
		if b.size.length() < 80.0:
			acc[0] = b if acc[0] == null else (acc[0] as AABB).merge(b)
	for ch in n.get_children():
		_world_aabb(ch, acc)


## مظلة فوق جسم معلّق
func _canopy(parent: Node3D, top: float, r: float, col: Color) -> void:
	var cn := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r
	sm.is_hemisphere = true
	cn.mesh = sm
	cn.material_override = Models.mat(col, 0.9)
	cn.position.y = top + r * 1.3
	parent.add_child(cn)
	for i in 4:
		var a := i * PI / 2 + PI / 4
		var ln := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.02
		cm.bottom_radius = 0.02
		var tip := Vector3(cos(a) * r * 0.9, top + r * 1.3, sin(a) * r * 0.9)
		var base := Vector3(0, top, 0)
		cm.height = tip.distance_to(base)
		ln.mesh = cm
		ln.material_override = Models.mat(Color(0.15, 0.15, 0.13))
		parent.add_child(ln)
		ln.position = (tip + base) * 0.5
		# محور الأسطوانة (Y) على امتداد الحبل
		var ax := (tip - base).normalized()
		var side := ax.cross(Vector3.FORWARD).normalized()
		ln.basis = Basis(side, ax, side.cross(ax)).orthonormalized()


func _weapon_portrait(k: String, c: Vector3, cam: Camera3D) -> void:
	c = _open_ground(c)
	var sky := c + Vector3(0, 60, 0)
	# الكاميرا من جهة الشمس (مع ميل جانبي) فتظهر تفاصيل السلاح مضاءة
	var sd := sun.global_transform.basis.z
	var az := atan2(sd.x, sd.z) + 0.55
	var fwd := Vector3(sin(az), 0, cos(az))       # من الهدف نحو الكاميرا
	var rgt := Vector3.UP.cross(fwd).normalized()
	# موضع نسبي للكاميرا: x يمين الصورة، y أعلى، z بعيداً عن الكاميرا
	var fr := func(x: float, y: float, z: float) -> Vector3: return rgt * -x + Vector3.UP * y - fwd * z
	var face := az     # اتجاه يواجه الكاميرا
	var focus: Array = []
	var elev := 0.15
	var fill := 0.9
	var flash_at: Unit = null
	var aim := k in ["ambush", "reinforce", "artillery"]
	# إضاءة استوديو خفيفة من جهة الكاميرا تُظهر تفاصيل الجوانب المظللة
	var fl := DirectionalLight3D.new()
	fl.light_energy = 0.55
	fl.shadow_enabled = false
	add_child(fl)
	match k:
		"airstrike":
			focus.append(_pose_unit("fighter", sky, face - 0.75, true))
			var w := _pose_unit("fighter", sky + fr.call(-5.5, 1.6, 7.0), face - 0.75, true)
			w.body.rotation.z = 0.12
			elev = 0.0
			fill = 1.45
		"carpet":
			focus.append(_pose_unit("bomber", sky, face - 1.1, true))
			fill = 1.2
			for i in 6:
				var bomb := Models.missile_model(Color(0.25, 0.27, 0.22))
				bomb.scale = Vector3.ONE * 0.15
				for ch in bomb.get_children():
					if ch is MeshInstance3D:
						ch.material_override = Models.mat(Color(0.24, 0.26, 0.2), 0.6, 0.4)
				bomb.rotation.x = PI
				world.add_child(bomb)
				bomb.global_position = sky + fr.call(1.5 - i * 0.7, -1.6 - i * 1.1, 0.5 + i * 0.6)
				if i in [0, 3]:
					focus.append(bomb)
			elev = -0.12
		"paradrop":
			_pose_unit("bomber", sky + fr.call(-9.0, 9.0, 26.0), face - 1.3, true)
			for i in 3:
				var sp := _pose_unit(["rifle", "rocket", "rifle"][i], sky + fr.call(-3.2 + i * 3.2, -absf(i - 1.0) * 1.8, absf(i - 1.0) * 2.0), face - 0.3 + i * 0.3, true)
				_canopy(sp, 2.0, 1.5, Color(0.55, 0.56, 0.44))
				focus.append(sp)
			elev = 0.0
			fill = 0.85
		"supply":
			_pose_unit("bomber", sky + fr.call(-10.0, 11.0, 30.0), face - 1.3, true)
			for i in 2:
				var crate: Node3D = load("res://assets/models/wooden_military_crate/wooden_military_crate_1k.gltf").instantiate()
				var holder := Node3D.new()
				world.add_child(holder)
				holder.add_child(crate)
				var acc: Array = [null]
				_world_aabb(crate, acc)
				var sz: float = (acc[0] as AABB).size.x if acc[0] != null else 1.0
				crate.scale = Vector3.ONE * (2.6 / maxf(sz, 0.01))
				holder.global_position = sky + fr.call(-1.6 + i * 3.4, -i * 1.6, i * 2.0)
				holder.rotation.y = face + 0.5 + i * 0.4
				_canopy(holder, 1.3, 1.9, Color(0.86, 0.84, 0.76))
				focus.append(holder)
			elev = 0.0
			fill = 1.15
		"emp":
			var m := Models.missile_model(Color(0.2, 0.5, 1.0))
			# جسم معدني داكن بأحزمة متوهجة
			var gun := Models.mat(Color(0.16, 0.17, 0.19), 0.45, 0.7)
			for ch in m.get_children():
				if ch is MeshInstance3D:
					ch.material_override = gun
			var glow := Models.mat(Color(0.4, 0.75, 1.0), 1.0, 0.0, 4.0, true)
			for y in [1.6, 3.4, 5.2]:
				Models.cy(m, 0.6, 0.22, Vector3(0, y, 0), glow)
			Models.add(m, Models.cyl_mesh(0.0, 0.58, 1.4, 12), glow, Vector3(0, 7.2, 0))
			m.scale = Vector3.ONE * 0.6
			world.add_child(m)
			m.global_position = sky
			m.basis = Basis.looking_at(fr.call(0.8, -1.0, 0.5).normalized(), Vector3.UP) * Basis(Vector3.RIGHT, -PI / 2)
			var lt := OmniLight3D.new()
			lt.light_color = Color(0.4, 0.7, 1.0)
			lt.light_energy = 4.0
			lt.omni_range = 9.0
			lt.position.y = 5.0
			m.add_child(lt)
			for i in 4:
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 1.3 + i * 0.9
				tm.outer_radius = 1.42 + i * 0.9
				ring.mesh = tm
				ring.material_override = Models.mat(Color(0.45, 0.75, 1.0), 1.0, 0.0, 3.2 - i * 0.6, true)
				m.add_child(ring)
				ring.position.y = 8.2 + i * 1.3
			focus.append(m)
			_pose_unit("bomber", sky + fr.call(-9.0, 9.0, 18.0), face - 1.3, true)
			elev = 0.05
			fill = 0.95
		"artillery":
			var a := _pose_unit("artillery", c, face - 0.9)
			focus.append(a)
			_pose_unit("artillery", c + fr.call(-5.0, 0.0, 7.0), face - 0.9)
			elev = 0.18
			fill = 1.15
			flash_at = a
		"ambush":
			var kinds := ["rpg_militia", "militia", "rpg_militia", "militia"]
			for i in 4:
				var s2 := _pose_unit(kinds[i], c + fr.call(-2.1 + i * 1.4, 0.0, (i % 2) * 1.2), face - 0.4 + i * 0.15)
				focus.append(s2)
			elev = 0.12
			fill = 1.15
		"reinforce":
			focus.append(_pose_unit("tank", c, face - 0.7))
			_pose_unit("tank", c + fr.call(-5.0, 0.0, 6.0), face - 0.7)
			for i in 3:
				_pose_unit("rifle", c + fr.call(1.8 + i * 1.2, 0.0, -1.5 + i * 0.6), face - 0.5)
			elev = 0.2
			fill = 0.9
	fl.look_at_from_position(c + fwd * 10.0 + Vector3(0, 6, 0), c, Vector3.UP)
	for i in 24:
		for u in _posed:
			if aim and u.model.get("skel"):
				u.state = Unit.ATTACK
				u.target = u
			u._animate(1.0 / 30.0)
		await get_tree().process_frame
	var acc2: Array = [null]
	for n in focus:
		_world_aabb(n.body if n is Unit else n, acc2)
	var bb: AABB = acc2[0] if acc2[0] != null else AABB(c, Vector3.ONE * 4)
	var ctr := bb.get_center()
	var rad := bb.size.length() * 0.5
	var dist := rad / tan(deg_to_rad(cam.fov * 0.5)) / fill
	cam.position = ctr + (fwd + Vector3(0, elev, 0)).normalized() * dist
	cam.look_at(ctr)
	if flash_at:
		# طلقة لحظة التصوير: لهب الفوهة ودخانها عند طرف السبطانة
		var src: Node3D = flash_at.turret if flash_at.turret else flash_at.body
		var mz: Vector3 = src.global_transform * (flash_at.model.muzzle as Vector3)
		if flash_at.model.get("tip"):
			mz = (flash_at.model.tip as Node3D).global_position
		var fd := (mz - src.global_position)
		fd.y = 0.0
		fx._muzzle_blast(mz, fd.normalized() + Vector3(0, 0.3, 0), 1.8)
	for i in 10 if flash_at == null else 3:
		await get_tree().process_frame
	shot_frames = 1
	_take_shot()
