extends SceneTree
## معاينة ملفات GLB خام من أي مكان (للمقارنة قبل إدخالها في اللعبة)، مع سهم أحمر نحو +Z.
## godot --path rts --script tools/glb_view.gd -- out.png a.glb b.glb ...

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	var files := args.slice(1)
	var cell := 512
	var cols := mini(files.size(), 2)
	var rows := int(ceil(files.size() / float(cols)))
	var img := Image.create_empty(cols * cell, rows * cell, false, Image.FORMAT_RGBA8)
	var vp := SubViewport.new()
	vp.size = Vector2i(cell, cell)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.53, 0.5)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.WHITE
	e.ambient_light_energy = 0.6
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.2
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 35
	vp.add_child(cam)
	for i in files.size():
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_file(files[i], st) != OK:
			continue
		var n: Node3D = doc.generate_scene(st)
		vp.add_child(n)
		var acc: Array = []
		ModelLib._aabb(n, Transform3D.IDENTITY, acc)
		var span := 2.0
		if not acc.is_empty():
			var bx: AABB = acc[0]
			span = maxf(bx.size.x, maxf(bx.size.y, bx.size.z)) * 0.75
			n.position = -Vector3(bx.get_center().x, bx.position.y, bx.get_center().z)
		var arrow := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.08, 0.01, 2.5)
		arrow.mesh = bm
		var am := StandardMaterial3D.new()
		am.albedo_color = Color.RED
		am.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		arrow.material_override = am
		arrow.position = Vector3(0, 0.0, 1.25)
		n.add_child(arrow)
		cam.look_at_from_position(Vector3(span * 1.8, span * 1.5, span * 2.1), Vector3(0, span * 0.4, 0))
		for f in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		var shot := vp.get_texture().get_image()
		shot.convert(Image.FORMAT_RGBA8)
		img.blit_rect(shot, Rect2i(0, 0, cell, cell), Vector2i((i % cols) * cell, (i / cols) * cell))
		n.queue_free()
	img.save_png(out)
	print("VIEW ", out)
	quit()
