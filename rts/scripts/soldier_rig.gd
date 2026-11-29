class_name SoldierRig
extends RefCounted
## وضعية حمل السلاح للجنود المولَّدين: يدير عظام الذراعين نحو اتجاهات محددة (نحو الأمام)،
## ويثبّت السلاح في يد الجندي أو على كتفه. يعمل فوق حركة المشي.

const ARM_CHAINS := [["RightArm", "RightForeArm"], ["RightForeArm", "RightHand"],
	["LeftArm", "LeftForeArm"], ["LeftForeArm", "LeftHand"]]

## الاتجاهات بمحاور الجندي: (يمين، أعلى، أمام)
const POSES := {
	"rifle": [Vector3(0.2, -0.85, 0.45), Vector3(-0.35, 0.12, 0.95), Vector3(-0.15, -0.6, 0.8), Vector3(0.6, 0.12, 0.85)],
	"rocket": [Vector3(0.35, -0.45, 0.25), Vector3(-0.15, 0.85, 0.45), Vector3(-0.1, -0.6, 0.75), Vector3(0.55, 0.45, 0.75)],
}


## حركات واقعية مشتركة لكل الجنود (نفس الهيكل العظمي): ركض بالسلاح، وقوف، وقفة قتال، سقوط
const CLIPS := {"run": true, "idle": true, "aim": true, "die_b": false, "die_f": false,
	"advance": true, "hit": false}
static var _lib: AnimationLibrary


static func library() -> AnimationLibrary:
	if _lib:
		return _lib
	_lib = AnimationLibrary.new()
	for k in CLIPS:
		var path := "res://assets/anims/%s.glb" % k
		if not ResourceLoader.exists(path):
			continue
		var inst: Node = (load(path) as PackedScene).instantiate()
		var ap := ModelLib.find_anim(inst) as AnimationPlayer
		if ap:
			for n in ap.get_animation_list():
				if n == "RESET":
					continue
				var a: Animation = ap.get_animation(n).duplicate()
				a.loop_mode = Animation.LOOP_LINEAR if CLIPS[k] else Animation.LOOP_NONE
				_lib.add_animation(k, a)
				break
		inst.free()
	return _lib


static func find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := find_skeleton(c)
		if s:
			return s
	return null


## يجهّز بيانات الهيكل: أرقام العظام وأي جهة هي «يمين» الجندي
static func setup(skel: Skeleton3D) -> Dictionary:
	var ids := {}
	var spine := skel.find_bone("Spine02")
	for name in ["Hips", "RightShoulder", "RightArm", "RightForeArm", "RightHand", "LeftArm", "LeftForeArm", "LeftHand"]:
		ids[name] = skel.find_bone(name)
	if ids.values().has(-1):
		return {}
	return {"ids": ids, "spine": spine}


## ارتداد السلاح: الجذع يرتد للخلف لحظة الإطلاق (يُضاف فوق الحركة الحالية)
static func recoil(rig: Dictionary, skel: Skeleton3D, body: Node3D, kick: float) -> void:
	var sp: int = rig.get("spine", -1)
	if sp < 0 or kick <= 0.001:
		return
	var to_skel := skel.global_transform.basis.inverse() * body.global_transform.basis
	var right := (to_skel * Vector3(1, 0, 0)).normalized()
	var gb := skel.get_bone_global_pose(sp)
	var axis := (gb.basis.inverse() * right).normalized()
	skel.set_bone_pose_rotation(sp, skel.get_bone_pose_rotation(sp) * Quaternion(axis, -0.14 * kick))


## يطبّق وضعية الذراعين. body = عقدة الجندي (أمامها +Z)
static func apply(rig: Dictionary, skel: Skeleton3D, body: Node3D, kind: String) -> void:
	var ids: Dictionary = rig.ids
	var to_skel := skel.global_transform.basis.inverse() * body.global_transform.basis
	var fwd := (to_skel * Vector3(0, 0, 1)).normalized()
	var up := (to_skel * Vector3(0, 1, 0)).normalized()
	var xs := (to_skel * Vector3(1, 0, 0)).normalized()
	if not rig.has("side"):
		var rh := skel.get_bone_global_rest(ids.RightHand).origin
		var hp := skel.get_bone_global_rest(ids.Hips).origin
		rig.side = 1.0 if (rh - hp).dot(xs) > 0.0 else -1.0
	var right: Vector3 = xs * rig.side
	var targets: Array = POSES.rocket if kind in Models.LAUNCHERS else POSES.rifle
	for i in ARM_CHAINS.size():
		var b: int = ids[ARM_CHAINS[i][0]]
		var c: int = ids[ARM_CHAINS[i][1]]
		var t: Vector3 = targets[i]
		var want := (right * t.x + up * t.y + fwd * t.z).normalized()
		var gb := skel.get_bone_global_pose(b)
		var cur := skel.get_bone_global_pose(c).origin - gb.origin
		if cur.length_squared() < 1e-8:
			continue
		var q := Quaternion(cur.normalized(), want)
		var new_basis := Basis(q) * gb.basis
		var parent := skel.get_bone_parent(b)
		var pb := skel.get_bone_global_pose(parent).basis if parent >= 0 else Basis()
		skel.set_bone_pose_rotation(b, (pb.inverse() * new_basis).orthonormalized().get_rotation_quaternion())
		skel.force_update_all_bone_transforms()


## موضع عظمة في إحداثيات body
static func bone_pos(skel: Skeleton3D, body: Node3D, bone: int) -> Vector3:
	var g := skel.global_transform * skel.get_bone_global_pose(bone).origin
	return body.global_transform.affine_inverse() * g


# ------------------------------------------------------------------ الأسلحة (بالمتر، الأمام +Z، المقبض عند الأصل)

static func rifle_model() -> Dictionary:
	var n := Node3D.new()
	var black := Models.mat(Color(0.07, 0.07, 0.07), 0.55, 0.5)
	var dark := Models.mat(Color(0.16, 0.15, 0.13), 0.6, 0.3)
	var tan := Models.mat(Color(0.45, 0.38, 0.27), 0.7, 0.1)
	Models.bx(n, Vector3(0.06, 0.09, 0.42), Vector3(0, 0.03, 0.12), black)        # جسم السلاح
	Models.bx(n, Vector3(0.05, 0.07, 0.26), Vector3(0, 0.02, -0.2), tan)          # الأخمص
	Models.bx(n, Vector3(0.045, 0.12, 0.05), Vector3(0, -0.05, 0.0), black)       # المقبض
	Models.bx(n, Vector3(0.04, 0.14, 0.06), Vector3(0, -0.06, 0.14), dark, Vector3(0.25, 0, 0))  # المخزن
	Models.bx(n, Vector3(0.065, 0.075, 0.2), Vector3(0, 0.03, 0.42), tan)         # الواقي الأمامي
	Models.cy(n, 0.012, 0.32, Vector3(0, 0.04, 0.66), black, Vector3(PI / 2, 0, 0), -1.0, 6)
	Models.bx(n, Vector3(0.035, 0.04, 0.12), Vector3(0, 0.1, 0.12), black)        # المنظار
	var tip := Node3D.new()
	tip.position = Vector3(0, 0.04, 0.84)
	n.add_child(tip)
	return {"node": n, "tip": tip}


static func launcher_model() -> Dictionary:
	var n := Node3D.new()
	var olive := Models.mat(Color(0.3, 0.32, 0.22), 0.7, 0.2)
	var black := Models.mat(Color(0.08, 0.08, 0.08), 0.55, 0.5)
	Models.cy(n, 0.07, 1.15, Vector3(0, 0, 0.12), olive, Vector3(PI / 2, 0, 0), -1.0, 10)
	Models.cy(n, 0.095, 0.18, Vector3(0, 0, 0.66), black, Vector3(PI / 2, 0, 0), -1.0, 10)
	Models.cy(n, 0.085, 0.14, Vector3(0, 0, -0.45), black, Vector3(PI / 2, 0, 0), -1.0, 10)
	Models.bx(n, Vector3(0.05, 0.1, 0.12), Vector3(-0.08, 0.07, 0.25), black)     # المنظار
	Models.bx(n, Vector3(0.04, 0.12, 0.04), Vector3(0, -0.1, 0.1), black)         # المقبض
	var tip := Node3D.new()
	tip.position = Vector3(0, 0, 0.78)
	n.add_child(tip)
	return {"node": n, "tip": tip}
