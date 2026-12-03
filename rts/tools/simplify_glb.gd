extends SceneTree
## يبسّط نموذج GLB مبنياً من أجزاء كثيرة ملوّنة بالمواد (بلا خامات صور): يدمج الأجزاء في شبكة
## لكل مادة ثم يخفّض المثلثات إلى العدد المطلوب بمولّد التبسيط في Godot (meshoptimizer).
## الإحداثيات تبقى كما هي (فصل الأبراج الدوّارة وأجزاء الدوران في model_lib يعتمد عليها).
## godot --headless --path rts --script tools/simplify_glb.gd -- in.glb out.glb [target_tris=18000]

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var src := a[0]
	var dst := a[1]
	var target := int(a[2]) if a.size() > 2 else 18000
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(src, st) != OK:
		push_error("load failed")
		quit(1)
		return
	var scene := doc.generate_scene(st)
	var groups := {}     # مفتاح المادة -> [SurfaceTool, Material]
	_collect(scene, Transform3D.IDENTITY, groups)
	var total_in := 0
	var ims := []
	for key in groups:
		var stl: SurfaceTool = groups[key][0]
		stl.index()
		var arr := stl.commit_to_arrays()
		total_in += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		ims.append([arr, groups[key][1]])
	var ratio := minf(1.0, float(target) / maxf(total_in, 1.0))
	var out_mesh := ArrayMesh.new()
	var total_out := 0
	for e in ims:
		var arr: Array = e[0]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var want := int(idx.size() / 3 * ratio)
		var best := idx
		if ratio < 0.98 and idx.size() > 300:
			var im := ImporterMesh.new()
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
			im.generate_lods(60.0, 0.0, [])
			for l in im.get_surface_lod_count(0):
				var li: PackedInt32Array = im.get_surface_lod_indices(0, l)
				if absi(li.size() / 3 - want) < absi(best.size() / 3 - want):
					best = li
		# إبقاء الرؤوس المستعملة فقط
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var col = arr[Mesh.ARRAY_COLOR]
		var has_col: bool = col != null and (col as PackedColorArray).size() == pos.size()
		var nc := PackedColorArray()
		var remap := {}
		var np := PackedVector3Array()
		var nn := PackedVector3Array()
		var ni := PackedInt32Array()
		ni.resize(best.size())
		for i in best.size():
			var v: int = best[i]
			if not remap.has(v):
				remap[v] = np.size()
				np.append(pos[v])
				nn.append(nor[v] if nor.size() > v else Vector3.UP)
				if has_col:
					nc.append((col as PackedColorArray)[v])
			ni[i] = remap[v]
		var na := []
		na.resize(Mesh.ARRAY_MAX)
		na[Mesh.ARRAY_VERTEX] = np
		na[Mesh.ARRAY_NORMAL] = nn
		if has_col:
			na[Mesh.ARRAY_COLOR] = nc
		na[Mesh.ARRAY_INDEX] = ni
		out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, na)
		out_mesh.surface_set_material(out_mesh.get_surface_count() - 1, e[1])
		total_out += ni.size() / 3
	print("%s: tris %d -> %d (%d materials)" % [src.get_file(), total_in, total_out, ims.size()])
	var root := Node3D.new()
	root.name = "model"
	var mi := MeshInstance3D.new()
	mi.name = "mesh"
	mi.mesh = out_mesh
	root.add_child(mi)
	mi.owner = root
	var doc2 := GLTFDocument.new()
	var st2 := GLTFState.new()
	doc2.append_from_scene(root, st2)
	var err := doc2.write_to_filesystem(st2, dst)
	if err != OK:
		push_error("write failed %d" % err)
	scene.free()
	root.free()
	quit(0)


func _collect(n: Node, xf: Transform3D, groups: Dictionary) -> void:
	if n is Node3D:
		xf = xf * (n as Node3D).transform
	if n is ImporterMeshInstance3D and (n as ImporterMeshInstance3D).mesh:
		_add_mesh((n as ImporterMeshInstance3D).mesh.get_mesh(), xf, groups)
	elif n is MeshInstance3D and (n as MeshInstance3D).mesh:
		_add_mesh((n as MeshInstance3D).mesh, xf, groups)
	for c in n.get_children():
		_collect(c, xf, groups)


func _add_mesh(mesh: Mesh, xf: Transform3D, groups: Dictionary) -> void:
	var nb := xf.basis.inverse().transposed()
	for s in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var m: Material = mesh.surface_get_material(s)
		var key := _mat_key(m)
		if not groups.has(key):
			var stn := SurfaceTool.new()
			stn.begin(Mesh.PRIMITIVE_TRIANGLES)
			groups[key] = [stn, m]
		var stl: SurfaceTool = groups[key][0]
		var arr := mesh.surface_get_arrays(s)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nor = arr[Mesh.ARRAY_NORMAL]
		var col = arr[Mesh.ARRAY_COLOR]
		var idx = arr[Mesh.ARRAY_INDEX]
		var order: PackedInt32Array = idx if idx != null and (idx as PackedInt32Array).size() > 0 else PackedInt32Array(range(pos.size()))
		for i in order:
			if nor != null and (nor as PackedVector3Array).size() > i:
				stl.set_normal((nb * (nor as PackedVector3Array)[i]).normalized())
			if col != null and (col as PackedColorArray).size() > i:
				stl.set_color((col as PackedColorArray)[i])
			stl.add_vertex(xf * pos[i])


func _mat_key(m: Material) -> String:
	if m is BaseMaterial3D:
		var b := m as BaseMaterial3D
		return "%s|%.2f|%.2f|%s" % [b.albedo_color.to_html(), b.metallic, b.roughness, b.emission.to_html() if b.emission_enabled else "-"]
	return str(m.get_instance_id()) if m else "none"
