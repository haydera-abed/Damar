extends SceneTree
## معاينة حركات الجنود: يرسم لقطات متتالية لكل حركة من الجانب.
## godot --path rts --script tools/anim_preview.gd -- out.png kind clip1 clip2 ...

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	var kind := args[1]
	var clips := args.slice(2)
	var frames := 5
	var cell := 240
	var img := Image.create_empty(frames * cell, clips.size() * cell, false, Image.FORMAT_RGBA8)
	var vp := SubViewport.new()
	vp.size = Vector2i(cell, cell)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.5, 0.42)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.WHITE
	e.ambient_light_energy = 0.7
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 35.0
	vp.add_child(cam)
	cam.position = Vector3(4.2, 2.0, 1.2)
	cam.look_at(Vector3(0, 0.9, 0.2), Vector3.UP)
	var d: Dictionary = Models.unit_model(kind, Data.TEAM_COLORS[0])
	var body: Node3D = d.root
	vp.add_child(body)
	var ap: AnimationPlayer = d.anim
	var skel: Skeleton3D = d.skel
	var ids: Dictionary = d.rig.ids
	var w: Node3D = d.weapon_node
	for ci in clips.size():
		var clip: String = "rig/" + clips[ci]
		var a := ap.get_animation(clip)
		for f in frames:
			ap.play(clip)
			ap.seek(a.length * f / float(frames) * (0.999 if a.loop_mode == Animation.LOOP_NONE else 1.0), true)
			if clips[ci] == "run" and not kind in Models.LAUNCHERS:
				var rh := SoldierRig.bone_pos(skel, body, ids.RightHand)
				var lh := SoldierRig.bone_pos(skel, body, ids.LeftHand)
				w.basis = Basis.looking_at((lh - rh).normalized(), Vector3.UP, true)
				w.position = rh
			elif not clips[ci].begins_with("die"):
				SoldierRig.apply(d.rig, skel, body, kind)
				w.position = SoldierRig.bone_pos(skel, body, ids.RightHand)
				w.rotation = Vector3(0.08, 0, 0)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			img.blit_rect(vp.get_texture().get_image(), Rect2i(0, 0, cell, cell), Vector2i(f * cell, ci * cell))
	img.save_png(out)
	quit()
