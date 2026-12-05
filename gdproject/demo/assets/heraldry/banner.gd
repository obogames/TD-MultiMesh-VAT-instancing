extends Node3D
class_name Banner

@export var tex : Texture2D

func _ready() -> void:
	# tODO: disable local to scene & only duplicate in global texture cache (there are 5 flags)
	var material = $flag.get_surface_override_material(0)#.duplicate()

	var flag_scale = Vector2(global_transform.basis.x.length(), global_transform.basis.y.length());
	material.set("shader_paramater/tex_scale", flag_scale);
	
	#$flag.set_surface_override_material(0, material)
	
	if tex:
		material.set("shader_parameter/tex", tex);

	var rng = RandomNumberGenerator.new()
	rng.randomize()
	material.set("shader_parameter/phase", rng.randf_range(0.0, 2.0));
