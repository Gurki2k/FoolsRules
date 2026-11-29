@tool
extends Node3D
## A menu backdrop prop: shows only LOD0 of the model below it and lays snow and grime over it.

const OVERLAY := preload("res://shaders/snow_overlay.gdshader")

@export var snow := false:
	set(v):
		snow = v
		_apply()
@export_range(0.0, 1.0) var grime := 0.0:
	set(v):
		grime = v
		_apply()


func _ready() -> void:
	_apply()


func _apply() -> void:
	if not is_inside_tree():
		return
	var mat: ShaderMaterial = null
	if snow or grime > 0.0:
		mat = ShaderMaterial.new()
		mat.shader = OVERLAY
		mat.set_shader_parameter("amount", 0.85 if snow else 0.0)
		mat.set_shader_parameter("grime", grime)
	for m: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if "LOD" in m.name and not "LOD0" in m.name:
			m.visible = false
		elif not _has_alpha(m): # the overlay can't see cut-out leaves and would paint over the gaps
			m.material_overlay = mat


func _has_alpha(m: MeshInstance3D) -> bool:
	for i in m.get_surface_override_material_count():
		var mat := m.get_active_material(i) as BaseMaterial3D
		if mat and mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return true
	return false
