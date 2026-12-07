@tool
class_name VATModel
extends Resource
## Output of [code]tools/vat_baker.gd[/code]: a static mesh plus the vertex animation
## textures and the clip table needed to play its animations on the GPU.

## Mesh with the VAT [ShaderMaterial] on every surface. UV2.x holds the vertex index.
@export var mesh: ArrayMesh
## Skinned vertex positions, one texel per vertex, [member rows_per_frame] rows per frame.
@export var positions: Texture2D
## Skinned vertex normals, same layout as [member positions].
@export var normals: Texture2D
@export var fps: float = 30.0
@export var rows_per_frame: int = 1
@export var vertex_count: int = 0

@export_group("Clips")
@export var animation_names: PackedStringArray = PackedStringArray()
## First frame of each clip.
@export var animation_starts: PackedInt32Array = PackedInt32Array()
## Number of frames of each clip (both ends included).
@export var animation_frame_counts: PackedInt32Array = PackedInt32Array()
## Whether each clip loops by default.
@export var animation_loops: Array[bool] = []


func get_animation_count() -> int:
	return animation_names.size()


## Index of a clip by name (case-insensitive), or -1.
func find_animation(anim_name: String) -> int:
	var idx := animation_names.find(anim_name)
	if idx >= 0:
		return idx
	for i in animation_names.size():
		if animation_names[i].nocasecmp_to(anim_name) == 0:
			return i
	return -1


## Clip length in seconds at speed 1.
func get_animation_length(index: int) -> float:
	return maxf(animation_frame_counts[index] - 1, 0) / fps
