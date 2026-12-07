@tool
class_name VATBakeTool
extends Node
## Bakes one animated model into Vertex Animation Textures from the Inspector.
##
## 1. Add a VATBakeTool node to any scene (tools/vat_bake.tscn holds one per model).
## 2. Set [member source_scene]: a .tscn, .glb or .fbx with a Skeleton3D and an AnimationPlayer.
## 3. Press "Load Animations", then rename clips, untick loop on one-shot clips (death),
##    tick in_place on walk/run clips that move the character forward.
## 4. Press "Bake". The result is <output_dir>/<output_name>.tres, a VATModel for VATCrowd.

@export_tool_button("Load Animations", "Reload") var _load_button := load_animations
@export_tool_button("Bake", "Bake") var _bake_button := bake

## Scene with a Skeleton3D, skinned MeshInstance3D(s) and an AnimationPlayer.
@export var source_scene: PackedScene:
	set(value):
		source_scene = value
		update_configuration_warnings()
## Output folder. Empty: a "vat" folder next to the source scene.
@export_dir var output_dir: String = ""
## Base name of the output files. Empty: the source file name in snake_case.
@export var output_name: String = ""
## Sample rate. Higher is smoother and costs texture memory; the shader blends between frames.
@export_range(1.0, 120.0, 1.0) var fps: float = 30.0

## Animations to bake, in order (the order sets the clip index). Empty: bake all.
@export var clips: Array[VATBakeClip] = []

@export_group("Advanced")
## AnimationPlayer inside the source scene. Empty: the first one found.
@export var animation_player: NodePath
## Bone pinned by clips with in_place. Empty: the skeleton's first root bone (Hips for Mixamo).
@export var root_motion_bone: String = ""
## Texture width. Vertices wrap onto extra rows past it. 2048 is safe on every GPU.
@export_range(256, 16384, 256) var max_texture_width: int = 2048
## Store positions as 32-bit floats (2x memory). 16-bit is enough for human-sized models.
@export var high_precision: bool = false

## Result of the last bake.
@export_multiline var last_bake: String = ""


func _validate_property(property: Dictionary) -> void:
	if property.name == "last_bake":
		property.usage |= PROPERTY_USAGE_READ_ONLY


func _get_configuration_warnings() -> PackedStringArray:
	if source_scene == null:
		return ["Set a source scene, then press Load Animations and Bake in the Inspector."]
	return []


func get_output_dir() -> String:
	if output_dir != "":
		return output_dir
	if source_scene:
		return source_scene.resource_path.get_base_dir().path_join("vat")
	return ""


## Fills [member clips] from the source scene, keeping settings of clips already listed.
func load_animations() -> void:
	if source_scene == null:
		push_warning("VATBakeTool '%s': set a source scene first" % name)
		return
	var root := source_scene.instantiate()
	var player := VATBaker.find_animation_player(root, animation_player)
	var ids := VATBaker.list_animations(source_scene, animation_player, fps)
	var kept := {}
	for c in clips:
		if c:
			kept[c.animation] = c
	var new_clips: Array[VATBakeClip] = []
	for id in ids:
		if kept.has(id):
			new_clips.append(kept[id])
			continue
		var anim := player.get_animation(id)
		var clip_name := VATBaker.default_clip_name(player, id)
		# Imported clips rarely carry a loop flag; assume looping unless it reads like a death.
		var looping := anim.loop_mode != Animation.LOOP_NONE or not _looks_one_shot(clip_name)
		new_clips.append(VATBakeClip.new(id, clip_name, looping))
	root.free()
	clips = new_clips
	notify_property_list_changed()
	print("VATBakeTool '%s': %d animations: %s" % [name, ids.size(), ", ".join(ids)])
	if ids.is_empty():
		push_warning("VATBakeTool '%s': no AnimationPlayer or no animations in %s" % [name, source_scene.resource_path])


## Bakes [member source_scene] into [method get_output_dir]. Returns the VATModel or null.
func bake() -> Resource:
	if source_scene == null:
		push_error("VATBakeTool '%s': no source scene" % name)
		return null
	var clip_list: Array = []
	for c in clips:
		if c and c.animation != "":
			clip_list.append({"animation": c.animation, "name": c.clip_name, "loop": c.loop, "in_place": c.in_place})
	var settings := {
		"name": output_name if output_name != "" else VATBaker.default_name(source_scene),
		"fps": fps,
		"clips": clip_list,
		"animation_player": animation_player,
		"root_motion_bone": root_motion_bone,
		"max_texture_width": max_texture_width,
		"high_precision": high_precision,
	}
	# In the editor the instance must not appear in the edited scene, so it goes under the editor UI.
	var host: Node = self
	if Engine.is_editor_hint():
		host = EditorInterface.get_base_control()
	var t0 := Time.get_ticks_msec()
	var model = VATBaker.bake(source_scene, get_output_dir(), host, settings)
	if model == null:
		last_bake = "FAILED, see the Output panel."
		return null
	last_bake = _summary(model, get_output_dir().path_join(settings.name + ".tres"), Time.get_ticks_msec() - t0)
	if Engine.is_editor_hint():
		EditorInterface.get_resource_filesystem().scan()

	print("Baked %s" % [model.resource_path])
	return model


func _summary(model: Resource, path: String, ms: int) -> String:
	var tex: Texture2D = model.positions
	var lines := PackedStringArray([
		"%s  (%d ms, %s)" % [path, ms, Time.get_datetime_string_from_system(false, true)],
		"%d vertices, texture %dx%d, %d frames at %d fps" % [model.vertex_count, tex.get_width(), tex.get_height(), tex.get_height() / model.rows_per_frame, model.fps],
	])
	for i in model.get_animation_count():
		lines.append("  %d %s: frames %d-%d, %.2fs%s" % [i, model.animation_names[i], model.animation_starts[i],
				model.animation_starts[i] + model.animation_frame_counts[i] - 1, model.get_animation_length(i),
				", loop" if model.animation_loops[i] else ""])
	return "\n".join(lines)


static func _looks_one_shot(clip_name: String) -> bool:
	var n := clip_name.to_lower()
	for word in ["death", "dead", "die", "dying", "hit", "spawn", "emote"]:
		if n.contains(word):
			return true
	return false
