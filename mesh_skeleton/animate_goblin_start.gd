extends Node

# example script that just starts the animation
@export var goblin: Node3D
@onready var animplayer: AnimationPlayer = goblin.get_node("Mesh/AnimationPlayer")


func _ready() -> void:
	print("!!! Animations: ", animplayer.get_animation_list())
	animplayer.play("Walking/mixamo_com")
