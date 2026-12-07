@tool
class_name VATBaker
extends RefCounted
## Bakes an animated scene (Skeleton3D + skinned MeshInstance3D + AnimationPlayer) into
## Vertex Animation Textures, entirely inside Godot. Usually driven by a [VATBakeTool] node.
##
## For every clip and sampled frame it poses the skeleton through the scene's own
## AnimationPlayer, skins the meshes on the CPU (linear blend skinning, the same math as
## Godot's skinning shader, so it also works headless) and writes the posed vertices into
## float textures. Output in [param output_dir]:
##   <name>_positions.res   ImageTexture (RGB half or full float)
##   <name>_normals.res     ImageTexture (RGB half float)
##   <name>_material_N.tres ShaderMaterial using vat/vat.gdshader, albedo copied from the source
##   <name>_mesh.res        ArrayMesh, vertex index in UV2.x, no bones
##   <name>.tres            VATModel: links everything above, plus the clip table
##
## Positions are baked in the space of the scene root's parent, so the root's own transform
## (scale, rotation) is kept: the result looks like the scene placed at the origin.
## Every visible MeshInstance3D is merged in, skinned or not (static ones follow their
## parent nodes, e.g. a weapon under a BoneAttachment3D).
##
## Settings (all optional):
##   name: String                 base file name (default: the source file name in snake_case)
##   fps: float                   sample rate (default 30)
##   clips: Array[Dictionary]     {animation, name, loop, in_place}, in bake order
##                                (default: every animation except RESET and 1-2 frame stubs)
##   animation_player: NodePath   inside the source scene (default: the first one found)
##   root_motion_bone: String     bone used by in_place (default: the skeleton's first root bone)
##   max_texture_width: int       default 2048 (the GLES3 guaranteed minimum)
##   high_precision: bool         32-bit positions instead of 16-bit (default false)
##
## Not captured: blend shape animation, SkeletonModifier3D effects (IK, look-at),
## animated materials. Bone poses, node transforms and visibility of whole meshes are.

const VATModelScript := preload("res://vat/vat_model.gd")
const VAT_SHADER := preload("res://vat/vat.gdshader")
const MAX_TEXTURE_HEIGHT := 16384
## ShaderMaterial parameter names tried, in order, to find a source material's base texture.
const ALBEDO_PARAMS := ["albedo_texture", "texture_albedo", "albedo", "albedo_tex", "main_texture", "base_texture", "base_color_texture", "diffuse", "texture"]


## Instances [param source] under [param host] (must be inside the SceneTree), bakes it,
## frees it, and returns the saved VATModel, or null on failure.
static func bake(source: PackedScene, output_dir: String, host: Node, settings: Dictionary = {}) -> Resource:
	if source == null:
		push_error("VATBaker: no source scene")
		return null
	if not settings.has("name") or str(settings.name) == "":
		settings = settings.duplicate()
		settings["name"] = default_name(source)
	var root := source.instantiate()
	host.add_child(root)
	var result := bake_instance(root, output_dir, settings)
	host.remove_child(root)
	root.free()
	return result


static func default_name(source: PackedScene) -> String:
	return source.resource_path.get_file().get_basename().to_snake_case()


## Animation names worth baking in [param source]: all but RESET and clips shorter than
## one frame (FBX/GLB model files often carry such a stub).
static func list_animations(source: PackedScene, player_path: NodePath = NodePath(), fps: float = 30.0) -> PackedStringArray:
	var out := PackedStringArray()
	if source == null:
		return out
	var root := source.instantiate()
	var player := find_animation_player(root, player_path)
	if player:
		for n in player.get_animation_list():
			if n == "RESET" or n.ends_with("/RESET"):
				continue
			if player.get_animation(n).length * fps < 1.5:
				continue
			out.append(n)
	root.free()
	return out


## Clip name for an animation: the library name when the library holds just one animation
## ("Walking/mixamo_com" -> "Walking"), else the animation name without the library.
static func default_clip_name(player_or_null: AnimationPlayer, id: String) -> String:
	var slash := id.find("/")
	if slash < 0:
		return id
	var lib_name := id.substr(0, slash)
	if player_or_null:
		var lib := player_or_null.get_animation_library(lib_name)
		if lib and lib.get_animation_list().size() > 1:
			return id.substr(slash + 1)
	return lib_name


static func find_animation_player(root: Node, path: NodePath = NodePath()) -> AnimationPlayer:
	if not path.is_empty():
		return root.get_node_or_null(path) as AnimationPlayer
	return _find_first_player(root)


## Bakes a scene instance that is already inside the SceneTree.
static func bake_instance(root: Node, output_dir: String, settings: Dictionary = {}) -> Resource:
	var t_start := Time.get_ticks_msec()
	var fps: float = settings.get("fps", 30.0)
	var max_width: int = settings.get("max_texture_width", 2048)
	var base_name: String = settings.get("name", String(root.name).to_snake_case())

	var player := find_animation_player(root, settings.get("animation_player", NodePath()))
	if player == null:
		push_error("VATBaker: no AnimationPlayer found in '%s'" % root.name)
		return null
	_disable_animation_trees(root)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.active = true

	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(root, meshes)
	if meshes.is_empty():
		push_error("VATBaker: no visible MeshInstance3D found in '%s'" % root.name)
		return null

	# Bake space: the root's parent (keeps the root's own transform).
	var to_bake_space := Transform3D.IDENTITY
	if root is Node3D:
		to_bake_space = (root as Node3D).transform * (root as Node3D).global_transform.affine_inverse()

	# --- clip list -------------------------------------------------------------
	var clips: Array = []
	for c in settings.get("clips", []):
		var id := str(c.get("animation", ""))
		if not player.has_animation(id):
			push_error("VATBaker: '%s' has no animation '%s'. Available: %s" % [root.name, id, ", ".join(player.get_animation_list())])
			return null
		clips.append(c)
	if clips.is_empty():
		for id in player.get_animation_list():
			if id == "RESET" or id.ends_with("/RESET") or player.get_animation(id).length * fps < 1.5:
				continue
			clips.append({"animation": id, "loop": player.get_animation(id).loop_mode != Animation.LOOP_NONE})
	if clips.is_empty():
		push_error("VATBaker: no animations to bake in '%s'" % root.name)
		return null

	# Bone that in_place clips pin horizontally.
	var motion_skeleton: Skeleton3D = null
	var motion_bone := -1
	for c in clips:
		if c.get("in_place", false):
			motion_skeleton = _find_first_skeleton(root)
			if motion_skeleton:
				var bone_name: String = settings.get("root_motion_bone", "")
				motion_bone = motion_skeleton.find_bone(bone_name) if bone_name != "" else _first_root_bone(motion_skeleton)
			if motion_bone < 0:
				push_warning("VATBaker: no root motion bone found, in_place is ignored")
			break

	# --- vertex layout ---------------------------------------------------------
	var total_verts := 0
	for mi in meshes:
		for s in mi.mesh.get_surface_count():
			total_verts += mi.mesh.surface_get_array_len(s)
	var width := mini(total_verts, max_width)
	var rows := ceili(float(total_verts) / width)
	var texels_per_frame := width * rows
	var total_frames := 0
	for c in clips:
		total_frames += _frame_count(player.get_animation(c.animation), fps)
	if total_frames * rows > MAX_TEXTURE_HEIGHT:
		push_error("VATBaker: %d frames x %d rows exceeds %d texture rows; lower the fps, bake fewer clips or raise max_texture_width" % [total_frames, rows, MAX_TEXTURE_HEIGHT])
		return null
	if total_frames > 2048:
		push_warning("VATBaker: more than 2048 frames; the Compatibility renderer stores MultiMesh custom data as half floats, so clip starts above frame 2048 lose precision")
	print("VATBaker: '%s': %d vertices in %d meshes, %d clips, %d frames, texture %dx%d" % [base_name, total_verts, meshes.size(), clips.size(), total_frames, width, total_frames * rows])

	# --- sample ----------------------------------------------------------------
	var pos_bytes := PackedByteArray()
	var nrm_bytes := PackedByteArray()
	var first_pos := PackedVector3Array()
	var first_nrm := PackedVector3Array()
	var bounds := AABB()
	var has_bounds := false
	var clip_names := PackedStringArray()
	var clip_starts := PackedInt32Array()
	var clip_counts := PackedInt32Array()
	var clip_loops: Array[bool] = []
	var frame_index := 0
	var skin_data := {} # MeshInstance3D -> prepared skinning data (or null for static meshes)
	for mi in meshes:
		skin_data[mi] = _prepare_skinning(mi)

	for c in clips:
		var id: String = c.animation
		var anim := player.get_animation(id)
		var frames := _frame_count(anim, fps)
		var clip_name := str(c.get("name", ""))
		if clip_name == "":
			clip_name = default_clip_name(player, id)
		if clip_names.has(clip_name):
			clip_name = id
		clip_names.append(clip_name)
		clip_starts.append(frame_index)
		clip_counts.append(frames)
		clip_loops.append(bool(c.get("loop", anim.loop_mode != Animation.LOOP_NONE)))
		var pin := bool(c.get("in_place", false)) and motion_bone >= 0
		var pin_origin := Vector3.ZERO

		player.play(id)
		for f in frames:
			player.seek(minf(f / fps, anim.length), true)
			var shift := Transform3D.IDENTITY
			if pin:
				var bone_pos := to_bake_space * motion_skeleton.global_transform * motion_skeleton.get_bone_global_pose(motion_bone).origin
				if f == 0:
					pin_origin = bone_pos
				shift.origin = Vector3(pin_origin.x - bone_pos.x, 0.0, pin_origin.z - bone_pos.z)
			var frame_pos := PackedVector3Array()
			var frame_nrm := PackedVector3Array()
			for mi in meshes:
				var xf := shift * to_bake_space * mi.global_transform
				var nrm_xf := Transform3D(_normal_basis(xf.basis), Vector3.ZERO)
				var posed := _pose_mesh(mi, skin_data[mi])
				var p: PackedVector3Array = xf * (posed[0] as PackedVector3Array)
				var aabb := _aabb_of(p)
				bounds = bounds.merge(aabb) if has_bounds else aabb
				has_bounds = true
				frame_pos.append_array(p)
				frame_nrm.append_array(nrm_xf * (posed[1] as PackedVector3Array))
			if frame_index == 0:
				first_pos = frame_pos.duplicate()
				first_nrm = frame_nrm.duplicate()
			frame_pos.resize(texels_per_frame)
			frame_nrm.resize(texels_per_frame)
			pos_bytes.append_array(frame_pos.to_byte_array())
			nrm_bytes.append_array(frame_nrm.to_byte_array())
			frame_index += 1
	player.stop()

	# --- textures --------------------------------------------------------------
	var height := frame_index * rows
	var pos_img := Image.create_from_data(width, height, false, Image.FORMAT_RGBF, pos_bytes)
	if not settings.get("high_precision", false):
		pos_img.convert(Image.FORMAT_RGBH)
	var nrm_img := Image.create_from_data(width, height, false, Image.FORMAT_RGBF, nrm_bytes)
	nrm_img.convert(Image.FORMAT_RGBH)

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))
	var base := output_dir.path_join(base_name)
	var pos_tex := ImageTexture.create_from_image(pos_img)
	var nrm_tex := ImageTexture.create_from_image(nrm_img)
	if not _save(pos_tex, base + "_positions.res") or not _save(nrm_tex, base + "_normals.res"):
		return null

	# --- materials and mesh ----------------------------------------------------
	var materials := {} # source material (or null) -> ShaderMaterial
	var out_mesh := ArrayMesh.new()
	var offset := 0
	for mi in meshes:
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var n_verts: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var ids := PackedVector2Array()
			ids.resize(n_verts)
			for v in n_verts:
				ids[v] = Vector2(offset + v, 0.0)
			arrays[Mesh.ARRAY_VERTEX] = first_pos.slice(offset, offset + n_verts)
			arrays[Mesh.ARRAY_NORMAL] = first_nrm.slice(offset, offset + n_verts)
			arrays[Mesh.ARRAY_TEX_UV2] = ids
			arrays[Mesh.ARRAY_TANGENT] = null
			arrays[Mesh.ARRAY_BONES] = null
			arrays[Mesh.ARRAY_WEIGHTS] = null
			out_mesh.add_surface_from_arrays(mi.mesh.surface_get_primitive_type(s), arrays)

			var src_mat := mi.get_active_material(s)
			if not materials.has(src_mat):
				var mat := _make_material(src_mat, pos_tex, nrm_tex, fps, rows)
				if not _save(mat, "%s_material_%d.tres" % [base, materials.size()]):
					return null
				materials[src_mat] = mat
			var surf := out_mesh.get_surface_count() - 1
			out_mesh.surface_set_material(surf, materials[src_mat])
			out_mesh.surface_set_name(surf, "%s_%d" % [mi.name, s])
			offset += n_verts
	# Vertices move in the shader, so the culling box must hold every baked frame.
	out_mesh.custom_aabb = bounds.grow(0.05 * bounds.get_longest_axis_size())
	if not _save(out_mesh, base + "_mesh.res"):
		return null

	# --- model -----------------------------------------------------------------
	var model: Resource = VATModelScript.new()
	model.mesh = out_mesh
	model.positions = pos_tex
	model.normals = nrm_tex
	model.fps = fps
	model.rows_per_frame = rows
	model.vertex_count = total_verts
	model.animation_names = clip_names
	model.animation_starts = clip_starts
	model.animation_frame_counts = clip_counts
	model.animation_loops = clip_loops
	if not _save(model, base + ".tres"):
		return null

	print("VATBaker: saved %s.tres in %d ms" % [base, Time.get_ticks_msec() - t_start])
	for i in clip_names.size():
		print("  clip %d '%s': frames %d..%d (%.2fs)%s" % [i, clip_names[i], clip_starts[i], clip_starts[i] + clip_counts[i] - 1, (clip_counts[i] - 1) / fps, " loop" if clip_loops[i] else ""])
	return model


# --- skinning ------------------------------------------------------------------

## Gathers what the per-frame skinning needs: rest vertices and normals of all surfaces,
## and per vertex the non-zero (bind, weight) pairs. Returns null for a static mesh.
static func _prepare_skinning(mi: MeshInstance3D) -> Variant:
	var mesh := mi.mesh
	var rest_pos := PackedVector3Array()
	var rest_nrm := PackedVector3Array()
	var inf_start := PackedInt32Array() # per vertex: first influence, plus a final end marker
	var inf_bind := PackedInt32Array()
	var inf_weight := PackedFloat32Array()
	var skinned := false
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var n = arrays[Mesh.ARRAY_NORMAL]
		if not (n is PackedVector3Array) or n.size() != p.size():
			n = PackedVector3Array()
			n.resize(p.size())
			n.fill(Vector3.UP)
		rest_pos.append_array(p)
		rest_nrm.append_array(n)
		var bones = arrays[Mesh.ARRAY_BONES]
		var weights = arrays[Mesh.ARRAY_WEIGHTS]
		var per_vertex := 0
		if bones != null and weights != null and p.size() > 0:
			per_vertex = (weights as PackedFloat32Array).size() / p.size()
			skinned = true
		for v in p.size():
			inf_start.append(inf_bind.size())
			for k in per_vertex:
				var w: float = weights[v * per_vertex + k]
				if w > 0.0:
					inf_bind.append(bones[v * per_vertex + k])
					inf_weight.append(w)
	inf_start.append(inf_bind.size())
	if not skinned:
		return null

	var skeleton := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	if skeleton == null:
		push_warning("VATBaker: '%s' has bone weights but no Skeleton3D, baked as static" % mi.name)
		return null
	# Godot's rule: with no Skin, bone index i binds to bone i at its rest pose.
	var bind_bones := PackedInt32Array()
	var bind_poses: Array[Transform3D] = []
	if mi.skin:
		for b in mi.skin.get_bind_count():
			var bone := mi.skin.get_bind_bone(b)
			if bone < 0:
				bone = skeleton.find_bone(mi.skin.get_bind_name(b))
			bind_bones.append(bone)
			bind_poses.append(mi.skin.get_bind_pose(b))
	else:
		for b in skeleton.get_bone_count():
			bind_bones.append(b)
			bind_poses.append(skeleton.get_bone_global_rest(b).affine_inverse())
	return {
		"skeleton": skeleton, "rest_pos": rest_pos, "rest_nrm": rest_nrm,
		"inf_start": inf_start, "inf_bind": inf_bind, "inf_weight": inf_weight,
		"bind_bones": bind_bones, "bind_poses": bind_poses,
	}


## Positions and normals of the mesh at the skeleton's current pose, in the
## MeshInstance3D's local space: [PackedVector3Array, PackedVector3Array].
static func _pose_mesh(mi: MeshInstance3D, data: Variant) -> Array:
	if data == null:
		var pos := PackedVector3Array()
		var nrm := PackedVector3Array()
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			pos.append_array(p)
			var n = arrays[Mesh.ARRAY_NORMAL]
			if not (n is PackedVector3Array) or n.size() != p.size():
				n = PackedVector3Array()
				n.resize(p.size())
				n.fill(Vector3.UP)
			nrm.append_array(n)
		return [pos, nrm]

	var skeleton: Skeleton3D = data.skeleton
	var bind_bones: PackedInt32Array = data.bind_bones
	var bind_poses: Array[Transform3D] = data.bind_poses
	var mats: Array[Transform3D] = []
	mats.resize(bind_bones.size())
	for b in bind_bones.size():
		var bone := bind_bones[b]
		mats[b] = (skeleton.get_bone_global_pose(bone) if bone >= 0 else Transform3D.IDENTITY) * bind_poses[b]

	var rest_pos: PackedVector3Array = data.rest_pos
	var rest_nrm: PackedVector3Array = data.rest_nrm
	var inf_start: PackedInt32Array = data.inf_start
	var inf_bind: PackedInt32Array = data.inf_bind
	var inf_weight: PackedFloat32Array = data.inf_weight
	var count := rest_pos.size()
	var out_pos := PackedVector3Array()
	var out_nrm := PackedVector3Array()
	out_pos.resize(count)
	out_nrm.resize(count)
	for v in count:
		var from := inf_start[v]
		var to := inf_start[v + 1]
		if from == to:
			out_pos[v] = rest_pos[v]
			out_nrm[v] = rest_nrm[v]
			continue
		var p := rest_pos[v]
		var n := rest_nrm[v]
		var sp := Vector3.ZERO
		var sn := Vector3.ZERO
		for k in range(from, to):
			var m := mats[inf_bind[k]]
			var w := inf_weight[k]
			sp += (m * p) * w
			sn += (m.basis * n) * w
		out_pos[v] = sp
		out_nrm[v] = sn
	return [out_pos, out_nrm]


static func _aabb_of(points: PackedVector3Array) -> AABB:
	if points.is_empty():
		return AABB()
	var lo := points[0]
	var hi := points[0]
	for p in points:
		lo = lo.min(p)
		hi = hi.max(p)
	return AABB(lo, hi - lo)


# --- helpers -------------------------------------------------------------------

static func _frame_count(anim: Animation, fps: float) -> int:
	# Samples 0, 1/fps, ... and always the exact end, so cyclic clips loop seamlessly.
	return maxi(1, ceili(anim.length * fps - 0.001) + 1)


static func _normal_basis(b: Basis) -> Basis:
	var nb := b.inverse().transposed()
	var s := nb.get_scale()
	var avg := (absf(s.x) + absf(s.y) + absf(s.z)) / 3.0
	return nb * (1.0 / avg) if avg > 0.0 else nb


static func _find_first_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for c in node.get_children():
		var found := _find_first_player(c)
		if found:
			return found
	return null


static func _find_first_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var found := _find_first_skeleton(c)
		if found:
			return found
	return null


static func _first_root_bone(skeleton: Skeleton3D) -> int:
	var roots := skeleton.get_parentless_bones()
	return roots[0] if roots.size() > 0 else -1


static func _disable_animation_trees(node: Node) -> void:
	if node is AnimationTree:
		(node as AnimationTree).active = false
	for c in node.get_children():
		_disable_animation_trees(c)


static func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D and node.mesh != null and node.mesh.get_surface_count() > 0 and (node as MeshInstance3D).is_visible_in_tree():
		out.append(node)
	for c in node.get_children():
		_collect_meshes(c, out)


static func _make_material(src: Material, pos_tex: Texture2D, nrm_tex: Texture2D, fps: float, rows: int) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = VAT_SHADER
	mat.set_shader_parameter("vat_positions", pos_tex)
	mat.set_shader_parameter("vat_normals", nrm_tex)
	mat.set_shader_parameter("vat_fps", fps)
	mat.set_shader_parameter("vat_rows_per_frame", rows)
	# Unset uniforms are saved as null and load as 0, not as the shader default:
	# a zero one-shot window would break play_once (mod by zero).
	mat.set_shader_parameter("vat_clock", -1.0)
	mat.set_shader_parameter("vat_one_shot_window", 60.0)
	if src is BaseMaterial3D:
		var bm := src as BaseMaterial3D
		mat.set_shader_parameter("albedo_texture", bm.albedo_texture)
		mat.set_shader_parameter("albedo_color", bm.albedo_color)
		mat.set_shader_parameter("roughness", bm.roughness)
		mat.set_shader_parameter("metallic", bm.metallic)
		mat.set_shader_parameter("specular", bm.metallic_specular)
	elif src is ShaderMaterial:
		for pname in ALBEDO_PARAMS:
			var tex = (src as ShaderMaterial).get_shader_parameter(pname)
			if tex is Texture2D:
				mat.set_shader_parameter("albedo_texture", tex)
				break
	return mat


static func _save(res: Resource, path: String) -> bool:
	res.take_over_path(path)
	var err := ResourceSaver.save(res, path)
	if err != OK:
		push_error("VATBaker: could not save '%s' (%s)" % [path, error_string(err)])
		return false
	return true
