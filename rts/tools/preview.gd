extends SceneTree
## معاينة النماذج المولَّدة: يرسم كل نموذج من الأعلى مع سهم أحمر نحو +Z (أمام اللعبة).
## godot --path rts --script tools/preview.gd -- out.png kind1 kind2 ...

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	var kinds := args.slice(1)
	var vp := SubViewport.new()
	var cols := 4
	var cell := 320
	var rows := int(ceil(kinds.size() / float(cols)))
	var img := Image.create_empty(cols * cell, rows * cell, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.22, 0.25))
	vp.size = Vector2i(cell, cell)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.3, 0.32, 0.35)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.WHITE
	e.ambient_light_energy = 0.8
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 40
	vp.add_child(cam)
	for i in kinds.size():
		var k: String = kinds[i]
		var holder := Node3D.new()
		vp.add_child(holder)
		var span := 6.0
		var d: Dictionary
		if ModelLib.UNITS.has(k):
			d = ModelLib.instance(k, Color(0.2, 0.5, 1.0))
		else:
			d = ModelLib.instance(k, Color(0.2, 0.5, 1.0), Vector2(8, 8))
		if d.is_empty() and Data.BUILDINGS.has(k):
			var sz2: Vector2i = Data.BUILDINGS[k].size
			var bmd: Dictionary = Models.building_model(k, sz2, Color(0.2, 0.5, 1.0))
			d = {"root": bmd.root, "size": Vector3(sz2.x * Data.CELL, 3.0, sz2.y * Data.CELL)}
		if d.is_empty():
			continue
		holder.add_child(d.root)
		var sz: Vector3 = d.size
		span = maxf(sz.x, maxf(sz.y, sz.z))
		var arrow := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(span * 0.06, 0.05, span * 0.9)
		arrow.mesh = bm
		var am := StandardMaterial3D.new()
		am.albedo_color = Color.RED
		am.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		arrow.material_override = am
		arrow.position = Vector3(0, 0.02, span * 0.45)
		holder.add_child(arrow)
		cam.look_at_from_position(Vector3(span * 1.1, span * 1.3, span * 0.9), Vector3(0, sz.y * 0.3, 0))
		for f in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		var shot := vp.get_texture().get_image()
		shot.convert(Image.FORMAT_RGBA8)
		img.blit_rect(shot, Rect2i(0, 0, cell, cell), Vector2i((i % cols) * cell, (i / cols) * cell))
		holder.queue_free()
	img.save_png(out)
	print("PREVIEW ", out)
	quit()
