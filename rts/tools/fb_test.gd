extends SceneTree
## اختبار عرض صفيحة الحركة على جسيم واحد كبير
func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var out := OS.get_cmdline_user_args()[0]
	var vp := root
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.3, 0.4, 0.55)
	env.environment = e
	root.add_child(env)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(0, 0, 8)
	cam.make_current()
	for i in 3:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.vertex_color_use_as_albedo = true
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_texture = load("res://assets/fx/explosion.png")
		if i > 0:
			m.particles_anim_h_frames = 8
			m.particles_anim_v_frames = 8
		m.particles_anim_loop = false
		var c := CPUParticles3D.new()
		var q := QuadMesh.new()
		c.mesh = q
		c.material_override = m
		c.amount = 1
		c.lifetime = 3.0
		c.one_shot = true
		c.explosiveness = 1.0
		c.gravity = Vector3.ZERO
		c.initial_velocity_min = 0
		c.initial_velocity_max = 0
		c.scale_amount_min = 3.0
		c.scale_amount_max = 3.0
		if i == 1:
			var cv := Curve.new()
			cv.add_point(Vector2(0, 1))
			cv.add_point(Vector2(1, 1))
			c.scale_amount_curve = cv
		print("scale ", c.scale_amount_min, " ", c.get("scale_amount_min"))
		c.anim_speed_min = 1.0 if i < 2 else 0.0
		c.anim_speed_max = 1.0 if i < 2 else 0.0
		c.position = Vector3(-4 + i * 4, 0, 0)
		root.add_child(c)
		c.emitting = true

	for k in 5:
		await process_frame
	root.get_texture().get_image().save_png(out)
	quit()
