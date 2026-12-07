class_name VATCrowd
extends MultiMeshInstance3D
## Draws many animated copies of a [VATModel] in a single MultiMesh draw.
##
## Instances are packed in [0, count). Capacity doubles when needed and
## [method remove_instance] swaps the last instance into the hole, so both
## adding and removing cost O(1). Each instance plays its own clip, phase and speed.

const STRIDE := 16 # floats per instance in MultiMesh.buffer: 12 transform + 4 custom
const ONE_SHOT_WINDOW := 60.0 # must match vat_one_shot_window in vat.gdshader
const CLOCK_WRAP := 3600.0 # multiple of ONE_SHOT_WINDOW

@export var model: VATModel:
	set(value):
		model = value
		if is_node_ready():
			_setup()
@export var initial_capacity: int = 256

## Number of live instances.
var count: int = 0

# One clock shared by every crowd. Its value goes to the materials' vat_clock, so
# one-shot clips can be started at an exact moment.
static var _clock: float = 0.0
static var _clock_frame: int = -1


static func get_clock() -> float:
	return _clock


func _ready() -> void:
	_setup()


func _setup() -> void:
	count = 0
	if model == null:
		multimesh = null
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = model.mesh
	mm.instance_count = maxi(initial_capacity, 1)
	mm.visible_instance_count = 0
	multimesh = mm


func _process(delta: float) -> void:
	var frame := Engine.get_process_frames()
	if _clock_frame != frame:
		_clock_frame = frame
		_clock = fmod(_clock + delta, CLOCK_WRAP)
	if model and model.mesh:
		for s in model.mesh.get_surface_count():
			var mat := model.mesh.surface_get_material(s) as ShaderMaterial
			if mat:
				mat.set_shader_parameter("vat_clock", _clock)


# --- instances -----------------------------------------------------------------

## Adds an instance and returns its index. It starts with clip 0 looping.
func add_instance(xform: Transform3D) -> int:
	if count >= multimesh.instance_count:
		reserve(count * 2)
	var i := count
	count += 1
	multimesh.visible_instance_count = count
	multimesh.set_instance_transform(i, xform)
	play_loop(i, 0)
	return i


## Removes instance [param i] by moving the last instance into its slot.
## Returns the old index of the moved instance (now at [param i]), or -1 if none moved.
func remove_instance(i: int) -> int:
	var last := count - 1
	var moved := -1
	if i != last:
		multimesh.set_instance_transform(i, multimesh.get_instance_transform(last))
		multimesh.set_instance_custom_data(i, multimesh.get_instance_custom_data(last))
		moved = last
	count -= 1
	multimesh.visible_instance_count = count
	return moved


## Removes every instance (capacity is kept).
func clear() -> void:
	count = 0
	multimesh.visible_instance_count = 0


## Grows capacity to at least [param capacity] without losing existing instances.
func reserve(capacity: int) -> void:
	if capacity <= multimesh.instance_count:
		return
	var buf := multimesh.buffer
	multimesh.instance_count = capacity # this reallocates and clears the data
	buf.resize(capacity * STRIDE)
	multimesh.buffer = buf
	multimesh.visible_instance_count = count


func set_instance_transform(i: int, xform: Transform3D) -> void:
	multimesh.set_instance_transform(i, xform)


func get_instance_transform(i: int) -> Transform3D:
	return multimesh.get_instance_transform(i)


# --- animation -----------------------------------------------------------------

## Loops a clip (index or name). [param phase] in [0, 1); a negative value picks a random one.
func play_loop(i: int, animation: Variant, speed: float = 1.0, phase: float = -1.0) -> void:
	var a := _resolve(animation)
	if phase < 0.0:
		phase = randf()
	multimesh.set_instance_custom_data(i, Color(
			model.animation_starts[a], model.animation_frame_counts[a], phase, absf(speed)))


## Plays a clip once from its first frame, then holds the last frame.
## Call [method hold_frame] before [constant ONE_SHOT_WINDOW] seconds pass, or the clip plays again.
func play_once(i: int, animation: Variant, speed: float = 1.0) -> void:
	var a := _resolve(animation)
	multimesh.set_instance_custom_data(i, Color(
			model.animation_starts[a], model.animation_frame_counts[a],
			fmod(_clock, ONE_SHOT_WINDOW), -maxf(absf(speed), 0.001)))


## Freezes the instance on one frame of a clip (-1 = last frame).
func hold_frame(i: int, animation: Variant, frame: int = -1) -> void:
	var a := _resolve(animation)
	var frames := model.animation_frame_counts[a]
	if frame < 0 or frame >= frames:
		frame = frames - 1
	multimesh.set_instance_custom_data(i, Color(model.animation_starts[a] + frame, 1, 0, 0))


## Clip index the instance is playing (or holding), or -1.
func get_instance_animation(i: int) -> int:
	var start := int(multimesh.get_instance_custom_data(i).r + 0.5)
	for a in model.get_animation_count():
		if start >= model.animation_starts[a] and start < model.animation_starts[a] + model.animation_frame_counts[a]:
			return a
	return -1


func _resolve(animation: Variant) -> int:
	if animation is int:
		return animation
	var a := model.find_animation(str(animation))
	assert(a >= 0, "VATCrowd: unknown animation '%s'" % animation)
	return maxi(a, 0)
