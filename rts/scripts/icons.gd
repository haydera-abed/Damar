class_name Icons
extends Node
## يرسم أيقونة لكل وحدة ومبنى وقدرة من نموذجها ثلاثي الأبعاد (في عالم منفصل) عند بدء اللعبة.

signal finished

var tex := {}
var done := false


func build() -> void:
	if DisplayServer.get_name() == "headless":
		done = true
		finished.emit()
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(160, 160)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.75, 0.8)
	e.ambient_light_energy = 1.3
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	sun.light_energy = 2.2
	vp.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, -140, 0)
	fill.light_energy = 0.9
	vp.add_child(fill)
	var cam := Camera3D.new()
	cam.fov = 30.0
	vp.add_child(cam)
	var tc: Color = Data.TEAM_COLORS[0]
	var jobs: Array = []
	for k in Data.UNITS:
		var um: Dictionary = Models.unit_model(k, tc)
		jobs.append([k, um.root, Data.UNITS[k].radius * 2.6 + 1.6, um])
	for k in Data.BUILDINGS:
		var s: Vector2i = Data.BUILDINGS[k].size
		var m: Dictionary = Models.building_model(k, s, tc)
		if m.missile:
			m.missile.visible = true
			m.missile.position.y = -1.0
		jobs.append([k, m.root, maxf(s.x, s.y) * Data.CELL * 1.05 + 1.0])
	jobs.append(["p_airstrike", Models.jet_model(tc), 9.0])
	jobs.append(["p_artillery", Models.shells_model(), 3.2])
	jobs.append(["p_supply", Models.crate_model(), 5.0])
	jobs.append(["launch", Models.missile_model(tc), 8.5])
	for j in jobs:
		var node: Node3D = j[1]
		var span: float = j[2]
		vp.add_child(node)
		if j.size() > 3 and (j[3] as Dictionary).get("skel"):
			var um: Dictionary = j[3]
			SoldierRig.apply(um.rig, um.skel, node, j[0])
			var ids: Dictionary = um.rig.ids
			var launcher: bool = j[0] in Models.LAUNCHERS
			var bone: int = ids.RightShoulder if launcher else ids.RightHand
			(um.weapon_node as Node3D).position = SoldierRig.bone_pos(um.skel, node, bone) + (Vector3(0, 0.12, 0.05) if launcher else Vector3.ZERO)
		var h := span * 0.35
		cam.position = Vector3(span * 1.25, span * 1.05 + h * 0.3, span * 1.55)
		cam.look_at(Vector3(0, h * 0.45, 0), Vector3.UP)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		if img:
			tex[j[0]] = ImageTexture.create_from_image(img)
		node.queue_free()
	vp.queue_free()
	done = true
	finished.emit()


func get_icon(k: String) -> Texture2D:
	return tex.get(k, null)
