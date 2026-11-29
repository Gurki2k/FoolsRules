extends Control
## Test scene for name/splash screenshots. Left/Right cycles names, F12 saves a PNG.
## `-- --shots=<dir>` saves every name to <dir> and quits.

const NAMES := ["Fools & Comrades|ochre", "Fools & Comrades|olive", "Fools & Comrades|cream",
		"Samizdat", "Super Serious Eastern European Card Game", "Dead Hand"]

const RED := Color(0.72, 0.22, 0.16) # attack seat plate rim
const INK := Color(0.92, 0.88, 0.76) # UI text cream
const COMRADES := { # hazard ochre, olive drab, khaki plate rim
	"olive": Color(0.54, 0.54, 0.33), "ochre": Color(0.80, 0.62, 0.16), "cream": Color(0.82, 0.76, 0.58),
}

var _i := 0
@onready var _title: Label = $Title
@onready var _logo: HBoxContainer = $Logo


func _ready() -> void:
	Dither.layer = Dither.MENU_LAYER
	_show(0)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_save_all(a.trim_prefix("--shots="))


func _show(i: int) -> void:
	_i = posmod(i, NAMES.size())
	var parts: PackedStringArray = NAMES[_i].split("|")
	_logo.visible = parts.size() > 1
	_title.visible = not _logo.visible
	if _logo.visible:
		_build_logo(COMRADES[parts[1]])
		return
	_title.text = parts[0]
	_title.add_theme_font_size_override("font_size", 190 if parts[0].length() <= 12 else (150 if parts[0].length() <= 22 else 120))


## "Fools" with a red outline and offset red shadow, a small "&", "Comrades" in `col`.
func _build_logo(col: Color) -> void:
	for c in _logo.get_children():
		c.free()
	_logo.add_child(_word("Fools", INK, RED, RED, 170))
	_logo.add_child(_word("&", INK.darkened(0.35), Color.TRANSPARENT, Color(0, 0, 0, 0.5), 110))
	_logo.add_child(_word("Comrades", col, col.darkened(0.6), Color(0, 0, 0, 0.55), 170))


func _word(text: String, fill: Color, outline: Color, shadow: Color, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", fill)
	l.add_theme_color_override("font_outline_color", outline)
	l.add_theme_constant_override("outline_size", 10 if outline.a > 0.0 else 0)
	l.add_theme_color_override("font_shadow_color", shadow)
	l.add_theme_constant_override("shadow_offset_x", 9)
	l.add_theme_constant_override("shadow_offset_y", 11)
	l.add_theme_constant_override("shadow_outline_size", 10)
	return l


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_right"):
		_show(_i + 1)
	elif event.is_action_pressed("ui_left"):
		_show(_i - 1)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_F12:
		_save(OS.get_user_data_dir())


func _save(dir: String) -> void:
	var path := dir.path_join(NAMES[_i].replace("|", "_").to_snake_case() + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _save_all(dir: String) -> void:
	for i in NAMES.size():
		_show(i)
		await get_tree().create_timer(1.5).timeout # let the CRT/wear settle
		_save(dir)
	await get_tree().create_timer(5.0).timeout
	get_tree().quit()
