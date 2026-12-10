class_name CardInfo
extends RefCounted
## Effect boxes for a special card, shared by the hover tooltip and the Card Archive.

const PAPER_PANEL := preload("res://shaders/paper_panel.gdshader")
static var _paper_material: ShaderMaterial


static func boxes(id: StringName, big := false) -> Array[Control]:
	var out: Array[Control] = []
	var def: Dictionary = SpecialCards.DEFS[id]
	if def.get("dual", false):
		var names: PackedStringArray = def.name.split(" / ")
		out.append(box(names[0], def.attack.note, &"TooltipAttack", big, when_text(def.attack, "attack")))
		out.append(box(names[-1], def.defense.note, &"TooltipDefense", big, when_text(def.defense, "defense")))
	else:
		out.append(box(def.name, def.note, &"TooltipCard", big, when_text(def, "")))
	_add_tier_mark(out[0], SpecialCards.tier_of(id), big)
	return out


## Pins the tier mark at the end of a box's title row.
static func _add_tier_mark(panel: PanelContainer, tier: int, big: bool) -> void:
	if tier == 0:
		return
	var head: Label = panel.get_child(0).get_child(0)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	head.replace_by(row)
	row.add_child(head)
	var mark := TierMark.new()
	mark.tier = tier
	mark.tilt = randf_range(-0.25, 0.25) # stamped by hand, never quite straight
	mark.custom_minimum_size = Vector2.ONE * (36.0 if big else 25.0)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(mark)


## When the effect kicks in, from the trigger or the card's own `when`.
## `role` = the dual half, or "".
static func when_text(def: Dictionary, role: String) -> String:
	if def.has("when"):
		return def.when
	match def.trigger:
		&"on_throw_in": return "When you attack with it"
		&"on_defense_played": return "When you defend with it"
		&"on_defense_success":
			if role == "attack":
				return "When it's beaten as an attack"
			return "When you beat an attack with it" if role == "defense" else "When the attack is beaten off"
		&"on_pickup": return "When it's picked up off the table"
		&"on_refill": return "When you draw it"
		&"while_held": return "While it's in your hand"
	return ""


static func paper_material() -> ShaderMaterial:
	if _paper_material == null:
		_paper_material = ShaderMaterial.new()
		_paper_material.shader = PAPER_PANEL
	return _paper_material


static func box(title: String, body: String, style: StringName, big := false, when := "") -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = style
	panel.material = paper_material()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(col)
	var head := Label.new()
	head.theme_type_variation = &"TooltipTitle"
	head.text = title
	col.add_child(head)
	if when != "":
		var cue := Label.new()
		cue.theme_type_variation = &"TooltipBody"
		cue.text = when.to_upper()
		cue.modulate.a = 0.7
		cue.add_theme_font_size_override("font_size", 22 if big else 16)
		col.add_child(cue)
	# rich text so family keywords show in their colour
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.fit_content = true
	text.scroll_active = false
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.custom_minimum_size = Vector2(560 if big else 360, 0)
	text.add_theme_color_override("default_color", panel.get_theme_color("font_color", &"TooltipBody"))
	text.add_theme_font_size_override("normal_font_size", 30 if big else 22)
	text.text = colour_keywords(body[0].to_upper() + body.substr(1) if body != "" else "")
	col.add_child(text)
	if big:
		head.add_theme_font_size_override("font_size", 40)
	return panel


## Colours family keywords in `text`.
static var _keyword_re: RegEx
static func colour_keywords(text: String) -> String:
	if _keyword_re == null:
		_keyword_re = RegEx.create_from_string("\\b(Curses?|Hazards?|Tricks|Refills|Redirect|Attack Rules|Joker)\\b")
	var out := ""
	var at := 0
	for m in _keyword_re.search_all(text):
		out += text.substr(at, m.get_start() - at)
		out += "[color=#%s]%s[/color]" % [keyword_colour(m.get_string()).to_html(false), m.get_string()]
		at = m.get_end()
	return out + text.substr(at)


static func keyword_colour(word: String) -> Color:
	var family: int = {
		"Curse": SpecialCards.Family.PAYLOAD, "Curses": SpecialCards.Family.PAYLOAD,
		"Hazard": SpecialCards.Family.HAZARD, "Hazards": SpecialCards.Family.HAZARD,
		"Tricks": SpecialCards.Family.SLEIGHT, "Refills": SpecialCards.Family.ECONOMY,
		"Redirect": SpecialCards.Family.DEFLECT, "Attack Rules": SpecialCards.Family.TABLE_SHAPE,
		"Joker": SpecialCards.Family.JOKER,
	}[word]
	if family == SpecialCards.Family.PAYLOAD:
		return SpecialCards.FAMILY_OUTLINES[family] # soot won't read on paper, use the rust edge
	if family == SpecialCards.Family.JOKER:
		return Color(0.62, 0.45, 0.05)
	return (SpecialCards.FAMILY_COLORS[family] as Color).darkened(0.25)


## Tier stamp: circle, triangle, diamond, star. More corners = stronger card.
## Inked like the game's other rubber stamps: outline, smaller solid core, worn.
class TierMark extends Control:
	const CORNERS := {4: 32, 3: 3, 2: 4, 1: 5} # a circle is just a many-cornered ring
	static var _ink: ShaderMaterial
	var tier := 4
	var tilt := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		if _ink == null:
			_ink = ShaderMaterial.new()
			_ink.shader = preload("res://shaders/stamp_ink.gdshader")
			_ink.set_shader_parameter("erode", 0.12)
		material = _ink

	func _draw() -> void:
		var r := minf(size.x, size.y) * 0.5 - 1.0
		var ink: Color = SpecialCards.TIER_COLORS[tier]
		draw_set_transform(size * 0.5, tilt)
		var outline := _shape(r)
		outline.append(outline[0])
		draw_polyline(outline, ink, maxf(r * 0.1, 1.2), true)
		draw_colored_polygon(_shape(r * 0.62), ink)

	## The tier's outline at radius `r`, first corner straight up. Stars dip between points.
	func _shape(r: float) -> PackedVector2Array:
		var corners: int = CORNERS[tier]
		var radii := [r, r * 0.5] if tier == 1 else [r]
		var out := PackedVector2Array()
		var steps := corners * radii.size()
		for i in steps:
			var a := -PI * 0.5 + TAU * i / steps
			out.append(Vector2(cos(a), sin(a)) * radii[i % radii.size()])
		return out
