class_name Structure
extends Entity
## مبنى محايد على الخريطة:
## - بيت/عمارة: يدخلها المشاة فيصبح المبنى لفريقهم، ويطلقون النار من النوافذ بمدى وضرر أكبر.
## - بئر نفط: يسيطر عليها المشاة فتعطي فريقهم دخلاً مستمراً.
## team = -1 يعني محايد.

var size := Vector2i(2, 2)
var origin := Vector2i.ZERO
var model: Dictionary
var occupants: Array = []
var slots := 0
var seen := false
var flag: MeshInstance3D
var smoke: Node3D
var capture_t := 0.0
# توافق مع واجهة المباني
var complete := true
var progress := 1.0
var queue: Array = []


func setup(m: Node, k: String, o: Vector2i, base_y: float) -> void:
	main = m
	team = -1
	kind = k
	data = Data.STRUCTURES[k]
	origin = o
	size = data.size
	max_hp = data.hp
	hp = max_hp
	armor = Data.ARMOR_BUILDING
	sight = 6.0
	slots = data.slots
	radius = maxf(size.x, size.y) * Data.CELL * 0.5
	position = Vector3((o.x + size.x * 0.5) * Data.CELL, base_y, (o.y + size.y * 0.5) * Data.CELL)
	bar_height = data.height + 1.0
	model = Models.structure_model(k, size)
	Models.apply_camo(model.root, Color(1, 1, 1, 0), ModelStyle.sat(k))
	add_child(model.root)
	flag = model.flag
	ring = Models.rect_ring(size.x * Data.CELL + 0.4, size.y * Data.CELL + 0.4)
	ring.visible = false
	add_child(ring)
	_update_flag()


func is_building() -> bool:
	return true


func is_structure() -> bool:
	return true


## مبنى يُسيطر عليه (بئر نفط أو مبنى تقني) — لا يُدمَّر ولا يُحتل
func is_oil() -> bool:
	return data.get("capture", false)


var tech_t := 0.0


func is_producer() -> bool:
	return false


func cost() -> float:
	return 400.0


func hittable_by(weapon: Dictionary) -> bool:
	# المبنى المحايد أو بئر النفط لا يُستهدف تلقائياً؛ المبنى المحتل يُستهدف
	return not is_oil() and team >= 0 and weapon.mult[Data.ARMOR_BUILDING] > 0.0


func rect() -> Rect2:
	return Rect2(origin.x * Data.CELL, origin.y * Data.CELL, size.x * Data.CELL, size.y * Data.CELL)


func edge_distance(p: Vector3) -> float:
	var r := rect()
	return Vector2(p.x - clampf(p.x, r.position.x, r.end.x), p.z - clampf(p.z, r.position.y, r.end.y)).length()


func approach_point(p: Vector3) -> Vector3:
	var r := rect().grow(1.4)
	return Vector3(clampf(p.x, r.position.x, r.end.x), 0, clampf(p.z, r.position.y, r.end.y))


func aim_point() -> Vector3:
	return position + Vector3(0, minf(3.0, data.height * 0.5), 0)


func has_room() -> bool:
	return occupants.size() < slots


func _update_flag() -> void:
	if flag:
		flag.visible = team >= 0
		if team >= 0 and model.has("flag_mat"):
			(model.flag_mat as ShaderMaterial).set_shader_parameter("tex",
				Models.flag_texture(Data.TEAM_COLORS[team], main.teams[team].faction))


# ------------------------------------------------------------------ الاحتلال

func enter(u: Unit) -> void:
	if not has_room() or (team >= 0 and main.hostile(team, u.team)):
		return
	occupants.append(u)
	main.units.erase(u)
	if u in main.selection:
		main.selection.erase(u)
		u.set_selected(false)
	u.visible = false
	u.state = Unit.IDLE
	u.garrison = self
	team = u.team
	_update_flag()
	if team == 0:
		main.hud.msg("دخل المشاة: " + data.name + " (%d/%d)" % [occupants.size(), slots], Color(0.6, 1.0, 0.7))


func eject(damage_frac := 0.0) -> void:
	if main.net_client:
		main.net_cmd_bld(self, "eject", [damage_frac])
		return
	var g: MapGrid = main.grid
	var slots_out := g.free_slots(g.to_cell(position + Vector3(0, 0, size.y * Data.CELL * 0.5 + 2.0)), occupants.size())
	for i in occupants.size():
		var uv = occupants[i]
		if not is_instance_valid(uv) or not uv.alive:
			continue
		var u: Unit = uv
		u.garrison = null
		u.visible = true
		var c: Vector2i = slots_out[mini(i, slots_out.size() - 1)] if not slots_out.is_empty() else g.to_cell(position)
		u.position = g.to_world(c)
		u.position.y = main.ground_y(u.position.x, u.position.z)
		if not u in main.units:
			main.units.append(u)
		if damage_frac > 0.0:
			u.take_damage(u.max_hp * damage_frac, null)
	occupants.clear()
	team = -1
	_update_flag()


func capture(u: Unit) -> void:
	if team == u.team:
		return
	team = u.team
	_update_flag()
	tech_t = 5.0
	if u.team == 0:
		if kind == "oil":
			main.hud.msg("سيطرتَ على بئر نفط: +$%d/ث" % int(data.income), Color(1.0, 0.85, 0.4))
			main.audio.say("oil", true)
		else:
			main.hud.msg("سيطرتَ على %s: %s" % [data.name, data.desc], Color(1.0, 0.85, 0.4))
			main.audio.say("built", true)
	elif main.hostile(0, u.team) and team >= 0:
		main.hud.msg("العدو سيطر على " + data.name + "!", Color(1.0, 0.5, 0.4))


func take_damage(amount: float, attacker) -> void:
	if not alive or is_oil():
		return
	hp -= amount
	last_damaged = main.time
	if Entity.valid(attacker):
		last_attacker = attacker
	if hp < max_hp * 0.4 and smoke == null:
		smoke = main.fx.make_fire(1.0)
		smoke.position = Vector3(0, data.height * 0.7, 0)
		add_child(smoke)
	if hp <= 0.0:
		# المبنى ينهار: يخرج من فيه مصابين، ويبقى ركاماً بلا فائدة
		main.fx.explosion(position + Vector3(0, 2, 0), 1.6)
		eject(0.6)
		hp = max_hp * 0.25
		max_hp = max_hp * 0.25
		slots = 0
		model.root.scale.y = 0.4
		Models.char_model(model.root)


func tick(delta: float) -> void:
	if team < 0:
		return
	if is_oil():
		_tech_tick(delta)
		return
	# كل جندي بالداخل يطلق من نافذة
	for u in occupants:
		if not is_instance_valid(u) or u.weapon.is_empty():
			continue
		u.cooldown -= delta
		if u.cooldown > 0.0:
			continue
		var rng: float = u.weapon.range + 3.0
		var t = main.find_enemy(position, team, rng + radius, u.weapon)
		if t == null:
			u.cooldown = 0.4
			continue
		u.cooldown = u.weapon.cooldown
		var dir: Vector3 = (t.position - position)
		dir.y = 0.0
		dir = dir.normalized()
		var from := position + dir * radius * 0.85 + Vector3(randf_range(-1, 1), randf_range(1.5, data.height * 0.8), randf_range(-1, 1))
		var dmg: float = u.weapon.damage * u.weapon.mult[t.armor] * 1.25 * u.damage_mult()
		main.fx.shot(from, t.aim_point(), u.weapon.fx, t, dmg, u)


## خدمة المباني التقنية للفريق المسيطر
func _tech_tick(delta: float) -> void:
	match kind:
		"oil":
			main.teams[team].money += data.income * delta * main.teams[team].income_mult
			return
	tech_t -= delta
	if tech_t > 0.0:
		return
	match kind:
		"hospital", "repair_bay":
			tech_t = 1.0
			var heal_inf: bool = kind == "hospital"
			for u in main.units:
				if u.team != team or not u.alive or u.hp >= u.max_hp:
					continue
				if heal_inf != (not u.is_vehicle) or u.air:
					continue
				if u.position.distance_to(position) < 16.0:
					u.hp = minf(u.max_hp, u.hp + u.max_hp * 0.06)
					if u.visible and randf() < 0.4:
						main.fx.heal_fx(u.position + Vector3(0, 1.2, 0), heal_inf)
		"reinforce_pad":
			tech_t = 90.0
			var veh: Array = main.teams[team].produces("factory")
			if veh.is_empty():
				return
			var k: String = veh[mini(1, veh.size() - 1)]
			var g: MapGrid = main.grid
			var c: Vector2i = g.nearest_free(g.to_cell(position + Vector3(0, 0, size.y * Data.CELL * 0.5 + 2.5)))
			main.fx.ambush_dust(g.to_world(c))
			var u: Unit = main.spawn_at(team, k, g.to_world(c))
			if team == 0:
				main.hud.msg("وصلت تعزيزات من المنصة: " + u.data.name, Color(0.6, 1.0, 0.7))
		"arty_platform":
			var w: Dictionary = Data.WEAPONS.howitzer
			var t = main.find_enemy(position, team, 34.0, w)
			if t == null or t.is_air():
				tech_t = 1.0
				return
			tech_t = 6.0
			main.fx.heavy_shot(position + Vector3(0, 3.0, 0), t.aim_point(), w, t, w.damage, self)
