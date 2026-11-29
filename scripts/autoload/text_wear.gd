extends Node
## Autoload: gives every Label/Button the worn-ink shader and every PlatePanel
## the worn-metal one, unless the node already has a material.

const WEAR := preload("res://shaders/text_wear.gdshader")
const PANEL_WEAR := preload("res://shaders/worn_panel.gdshader")
var _material: ShaderMaterial
var _panel_material: ShaderMaterial


func _ready() -> void:
	_material = ShaderMaterial.new()
	_material.shader = WEAR
	_panel_material = ShaderMaterial.new()
	_panel_material.shader = PANEL_WEAR
	get_tree().node_added.connect(_on_node_added)
	# catch nodes already in the tree
	_apply_all(get_tree().root)


func _apply_all(node: Node) -> void:
	_on_node_added(node)
	for child in node.get_children(true):
		_apply_all(child)


func _on_node_added(node: Node) -> void:
	if not node is CanvasItem or (node as CanvasItem).material != null:
		return
	if node is Label or node is Button or node is RichTextLabel:
		(node as CanvasItem).material = _material
	elif node is PanelContainer and (node as Control).theme_type_variation == &"PlatePanel":
		(node as CanvasItem).material = _panel_material
