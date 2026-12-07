extends Camera3D
## Orbit camera: right or middle mouse drag rotates, wheel zooms, WASD/arrows pan.

@export var target := Vector3.ZERO
@export var distance: float = 25.0
@export var yaw: float = 0.6
@export var pitch: float = -0.6
@export var pan_speed: float = 1.0 ## multiplied by distance

var _dragging := false


func _ready() -> void:
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				_dragging = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				distance = maxf(distance * 0.9, 2.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				distance = minf(distance * 1.1, 500.0)
		_apply()
	elif event is InputEventMouseMotion and _dragging:
		yaw -= event.relative.x * 0.005
		pitch = clampf(pitch - event.relative.y * 0.005, -1.5, -0.05)
		_apply()


func _process(delta: float) -> void:
	var v := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if Input.is_physical_key_pressed(KEY_A): v.x -= 1
	if Input.is_physical_key_pressed(KEY_D): v.x += 1
	if Input.is_physical_key_pressed(KEY_W): v.y -= 1
	if Input.is_physical_key_pressed(KEY_S): v.y += 1
	if v != Vector2.ZERO:
		var flat := Basis(Vector3.UP, yaw)
		target += flat * Vector3(v.x, 0, v.y).limit_length(1.0) * distance * pan_speed * delta
		_apply()


func _apply() -> void:
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	global_transform = Transform3D(b, target + b * Vector3(0, 0, distance))
