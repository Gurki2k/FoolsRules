extends Node3D
## The main menu's 3D backdrop (scenes/menu_world.tscn). Only the motion lives here.

@onready var _cam: Camera3D = $Camera
@onready var _lamp: SpotLight3D = $Lamp
@onready var _cam_y := _cam.position.y
@onready var _lamp_energy := _lamp.light_energy
var _t := 0.0


func _ready() -> void:
	_cam.make_current()


func _process(delta: float) -> void:
	_t += delta
	# idle camera breathing
	_cam.position.y = _cam_y + sin(_t * 0.5) * 0.015
	_cam.rotation_degrees.y = sin(_t * 0.17) * 0.6
	# the bulb over the table stutters now and then
	var flick := 1.0 if fmod(_t, 7.3) > 0.25 else 0.35 + 0.65 * absf(sin(_t * 60.0))
	_lamp.light_energy = _lamp_energy * flick
