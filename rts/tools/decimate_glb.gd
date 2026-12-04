extends SceneTree
## يبسّط نموذج GLB ثقيلاً (مئات آلاف المثلثات) إلى عدد مناسب للجوال، مع الحفاظ على حواف الخامة،
## باستعمال مولّد مستويات التفاصيل في Godot (meshoptimizer). ويحوّل النماذج المظلّلة مسبقاً
## (لونها في emissive واللون الأساسي أسود) إلى خامة لون عادية تتأثر بإضاءة اللعبة.
## godot --headless --path rts --script tools/decimate_glb.gd -- in.glb out.glb [target_tris=24000]

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var src := a[0]
	var dst := a[1]
	var target := int(a[2]) if a.size() > 2 else 24000
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(src, st) != OK:
		push_error("load failed")
		quit(1)
		return
	var out_mesh := ArrayMesh.new()
	var total_in := 0
	var total_out := 0
	for gm in st.get_meshes():
		var im: ImporterMesh = gm.mesh
		im.generate_lods(25.0, 60.0, [])
		for s in im.get_surface_count():
			var arrays := im.get_surface_arrays(s)
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			total_in += idx.size() / 3
			# اختيار أقرب مستوى تبسيط إلى العدد المطلوب
			var best := idx
			for l in im.get_surface_lod_count(s):
				var li: PackedInt32Array = im.get_surface_lod_indices(s, l)
				if li.size() / 3 >= target and li.size() < best.size():
					best = li
			if best.size() / 3 > target * 2:
				for l in im.get_surface_lod_count(s):
					var li2: PackedInt32Array = im.get_surface_lod_indices(s, l)
					if absi(li2.size() / 3 - target) < absi(best.size() / 3 - target):
						best = li2
			# ضغط الرؤوس: إبقاء المستعمل منها فقط
			var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var nor := PackedVector3Array()
			if arrays[Mesh.ARRAY_NORMAL] != null:
				nor = arrays[Mesh.ARRAY_NORMAL]
			var uv := PackedVector2Array()
			if arrays[Mesh.ARRAY_TEX_UV] != null:
				uv = arrays[Mesh.ARRAY_TEX_UV]
			var remap := {}
			var np := PackedVector3Array()
			var nn := PackedVector3Array()
			var nu := PackedVector2Array()
			var ni := PackedInt32Array()
			ni.resize(best.size())
			for i in best.size():
				var v: int = best[i]
				if not remap.has(v):
					remap[v] = np.size()
					np.append(pos[v])
					if nor.size() > 0:
						nn.append(nor[v])
					if uv.size() > 0:
						nu.append(uv[v])
				ni[i] = remap[v]
			var na := []
			na.resize(Mesh.ARRAY_MAX)
			na[Mesh.ARRAY_VERTEX] = np
			if nn.size() > 0:
				na[Mesh.ARRAY_NORMAL] = nn
			if nu.size() > 0:
				na[Mesh.ARRAY_TEX_UV] = nu
			na[Mesh.ARRAY_INDEX] = ni
			out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, na)
			total_out += ni.size() / 3
			# المادة: إن كان اللون في emissive ننقله إلى الخامة الأساسية
			var m: Material = im.get_surface_material(s)
			var sm := StandardMaterial3D.new()
			if m is StandardMaterial3D:
				var om := m as StandardMaterial3D
				if om.albedo_texture:
					sm.albedo_texture = om.albedo_texture
				elif om.emission_texture:
					sm.albedo_texture = om.emission_texture
				if om.normal_texture:
					sm.normal_enabled = true
					sm.normal_texture = om.normal_texture
			sm.roughness = 0.8
			sm.metallic = 0.1
			out_mesh.surface_set_material(out_mesh.get_surface_count() - 1, sm)
	print("tris %d -> %d, verts out %d" % [total_in, total_out, out_mesh.surface_get_array_len(0)])
	var root := Node3D.new()
	root.name = "model"
	var mi := MeshInstance3D.new()
	mi.name = "mesh"
	mi.mesh = out_mesh
	root.add_child(mi)
	var doc2 := GLTFDocument.new()
	var st2 := GLTFState.new()
	doc2.append_from_scene(root, st2)
	var err := doc2.write_to_filesystem(st2, dst)
	print("write ", dst, " err=", err)
	quit(0)
