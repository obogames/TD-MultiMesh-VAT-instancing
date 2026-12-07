extends Node3D
## VAT crowd demo: type a unit count and press Apply (or Enter). Extra units are added,
## surplus units are removed; the rest keep their state. Every unit is one instance
## of a single MultiMesh, animated on the GPU from the baked goblin.tres.

const MIXED := 0 # first entry of the animation menu

@export var crowd: VATCrowd
@export var spacing: float = 1.1
@export var walk_speed: float = 0.9 ## m/s, roughly matches the Walk clip
## Direction the baked model faces in its own space.
@export var model_forward: Vector3 = Vector3.BACK
## Clips used by "Mixed" (looping ones only).
@export var mixed_clips: PackedStringArray = ["Idle", "Walk", "Attack"]
@export var death_clip: String = "Dead"
@export var corpse_time: float = 1.5 ## seconds a corpse stays after the death clip

@onready var _count_spin: SpinBox = %CountSpin
@onready var _anim_option: OptionButton = %AnimOption
@onready var _move_check: CheckBox = %MoveCheck
@onready var _units_label: Label = %UnitsLabel

# Per-unit state, index-aligned with the crowd's instances.
var _pos := PackedVector3Array()
var _yaw := PackedFloat32Array()
var _clip := PackedInt32Array()
var _dying := PackedFloat32Array() # seconds since death, -1 while alive
var _dying_count := 0
var _walk_clip := -1
var _death_clip := -1
var _mixed_ids := PackedInt32Array()
var _mesh_triangles := 0


func _ready() -> void:
	var model := crowd.model
	_walk_clip = model.find_animation("Walk")
	_death_clip = model.find_animation(death_clip)
	for n in mixed_clips:
		var a := model.find_animation(n)
		if a >= 0:
			_mixed_ids.append(a)
	if _mixed_ids.is_empty():
		_mixed_ids.append(0)

	for s in model.mesh.get_surface_count():
		_mesh_triangles += (model.mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3

	_anim_option.clear()
	_anim_option.add_item("Mixed")
	for a in model.get_animation_count():
		_anim_option.add_item(model.animation_names[a])

	%ApplyButton.pressed.connect(func(): set_unit_count(int(_count_spin.value)))
	_count_spin.get_line_edit().text_submitted.connect(func(_t): _count_spin.apply(); set_unit_count(int(_count_spin.value)))
	for b: Button in %Presets.get_children():
		b.pressed.connect(func(): _count_spin.value = b.text.to_int(); set_unit_count(b.text.to_int()))
	%KillButton.pressed.connect(_kill_fraction.bind(0.1))
	%ReplayButton.pressed.connect(_reassign_animations)
	set_unit_count(int(_count_spin.value))


## Grows or shrinks the crowd to [param n] units.
func set_unit_count(n: int) -> void:
	n = maxi(n, 0)
	crowd.reserve(n)
	while crowd.count > n:
		_remove_unit(crowd.count - 1)
	while crowd.count < n:
		_spawn_unit()
	_update_label()


func _spawn_unit() -> void:
	var i := crowd.count
	# Sunflower spiral: the density stays even however many units there are.
	var r := sqrt(i + 0.5) * spacing * 0.56
	var ang := i * 2.39996323 # golden angle
	var pos := Vector3(cos(ang) * r, 0.0, sin(ang) * r)
	pos += Vector3(randf_range(-0.2, 0.2), 0.0, randf_range(-0.2, 0.2)) * spacing
	var yaw := randf() * TAU
	crowd.add_instance(_unit_transform(pos, yaw))
	_pos.append(pos)
	_yaw.append(yaw)
	_clip.append(0)
	_dying.append(-1.0)
	_play(i, _pick_clip())


func _remove_unit(i: int) -> void:
	if _dying[i] >= 0.0:
		_dying_count -= 1
	var moved := crowd.remove_instance(i)
	if moved >= 0: # the last unit now lives in slot i
		_pos[i] = _pos[moved]
		_yaw[i] = _yaw[moved]
		_clip[i] = _clip[moved]
		_dying[i] = _dying[moved]
	var size := crowd.count
	_pos.resize(size)
	_yaw.resize(size)
	_clip.resize(size)
	_dying.resize(size)


func _pick_clip() -> int:
	var sel := _anim_option.selected
	if sel <= MIXED:
		return _mixed_ids[randi() % _mixed_ids.size()]
	return sel - 1


## Loops [param clip] (any clip loops when picked from the menu). With [param kill] the
## clip plays once, then the unit stays as a corpse for a while and is removed.
func _play(i: int, clip: int, kill: bool = false) -> void:
	_clip[i] = clip
	if kill:
		_dying[i] = 0.0
		_dying_count += 1
		crowd.play_once(i, clip)
	else:
		crowd.play_loop(i, clip, randf_range(0.9, 1.1))


func _reassign_animations() -> void:
	for i in crowd.count:
		if _dying[i] < 0.0:
			_play(i, _pick_clip())


func _kill_fraction(fraction: float) -> void:
	if _death_clip < 0:
		return
	var alive := PackedInt32Array()
	for i in crowd.count:
		if _dying[i] < 0.0:
			alive.append(i)
	var kills := ceili(alive.size() * fraction)
	for k in kills:
		var j := randi_range(k, alive.size() - 1) # partial Fisher-Yates
		var tmp := alive[k]
		alive[k] = alive[j]
		alive[j] = tmp
		_play(alive[k], _death_clip, true)
	_update_label()


func _process(delta: float) -> void:
	if _dying_count > 0:
		_update_dying(delta)
	if _move_check.button_pressed and _walk_clip >= 0:
		_move_walkers(delta)


func _update_dying(delta: float) -> void:
	var death_len := crowd.model.get_animation_length(_death_clip)
	var i := crowd.count - 1
	var removed := false
	while i >= 0: # backwards, so swap-removal never skips a unit
		var t := _dying[i]
		if t >= 0.0:
			var nt := t + delta
			_dying[i] = nt
			if t < death_len and nt >= death_len:
				crowd.hold_frame(i, _death_clip) # stop the one-shot from replaying later
			if nt >= death_len + corpse_time:
				_remove_unit(i)
				removed = true
		i -= 1
	if removed:
		_count_spin.set_value_no_signal(crowd.count)
		_update_label()


func _move_walkers(delta: float) -> void:
	var radius := sqrt(crowd.count + 0.5) * spacing * 0.56 + spacing
	for i in crowd.count:
		if _clip[i] != _walk_clip:
			continue
		var dir := Basis(Vector3.UP, _yaw[i]) * model_forward
		var p := _pos[i] + dir * walk_speed * delta
		if Vector2(p.x, p.z).length() > radius: # left the field: turn around
			_yaw[i] = wrapf(_yaw[i] + PI + randf_range(-0.6, 0.6), 0.0, TAU)
			p = _pos[i]
		_pos[i] = p
		crowd.set_instance_transform(i, _unit_transform(p, _yaw[i]))


func _unit_transform(pos: Vector3, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), pos)


func _update_label() -> void:
	_units_label.text = "Units: %d (dying %d)\nCapacity: %d\nTriangles: %s" % [
		crowd.count, _dying_count, crowd.multimesh.instance_count, String.num_int64(_mesh_triangles * crowd.count)]
