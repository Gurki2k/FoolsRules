extends CanvasLayer
## Autoload: full-screen dither, kept under the UI so text stays crisp.
## Layer 1 in game (cards on 0, UI on 2), -1 in the menu.

const GAME_LAYER := 1
const MENU_LAYER := -1

func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	layer = GAME_LAYER
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/dither.gdshader")
	var rect := ColorRect.new()
	rect.material = mat
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(rect)
