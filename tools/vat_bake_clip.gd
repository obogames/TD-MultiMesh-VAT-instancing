@tool
class_name VATBakeClip
extends Resource
## One animation to bake, as listed in a [VATBakeTool]'s clip list.

## AnimationPlayer animation, e.g. "Walking/mixamo_com".
@export var animation: String = "":
	set(value):
		animation = value
		_update_name()
## Name in the baked VATModel, used by VATCrowd.play_loop(i, "Walk"). Empty: automatic.
@export var clip_name: String = "":
	set(value):
		clip_name = value
		_update_name()
## Whether VATCrowd loops this clip by default (mainly informative: play_loop/play_once decide).
@export var loop: bool = true
## Removes the root bone's horizontal travel, for walk/run clips that were not exported "in place".
@export var in_place: bool = false


func _init(p_animation: String = "", p_clip_name: String = "", p_loop: bool = true) -> void:
	animation = p_animation
	clip_name = p_clip_name
	loop = p_loop


func _update_name() -> void:
	resource_name = clip_name if clip_name != "" else animation
