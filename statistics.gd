@tool
extends Label

@export var update_interval := 0.2

var timer := 0.0

func _process(delta: float) -> void:
	timer += delta

	if timer < update_interval:
		return

	timer = 0.0

	var primitives = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	var objects = Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	var draw_calls = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var fps := str(Engine.get_frames_per_second())

	text = "Primitives: %s\nObjects: %s\nDraw Calls: %s\nFPS: %s" % [
		primitives,
		objects,
		draw_calls,
		fps
	]
