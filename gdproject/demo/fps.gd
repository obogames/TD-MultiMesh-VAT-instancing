extends Label

@export var output_interval: float = 0.5
var time := 0.0

func _process(delta: float) -> void:
	time+= delta
	if time > output_interval:
		time = 0
		text = "FPS: " + str(Engine.get_frames_per_second())
