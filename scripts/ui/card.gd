class_name CardView
extends Sprite2D
## One card's view. Game logic uses CardData and never touches this.

# Layout state, set by whoever is placing the card (the board, the archive).
var home_pos := Vector2.ZERO # where it rests
var home_scale := Vector2.ONE
var motion: Tween # the tween currently moving it, if any
var held := false # dropped on the table, waiting for the move to land

# Deck skin: <suit>_<rank>.png + back_*.png.
const CARD_SET := "og_set"
const BACK := "back_red"

const _RANK_TOKENS := {11: "J", 12: "Q", 13: "K", 14: "A"}
var _joker := false


## The engine's Joker is rank 15, seen before set_special() runs.
func _is_joker() -> bool:
	return _joker or rank == CardData.JOKER_RANK

# One ShaderMaterial per card, since tilt, bend and status are per-card params.
const _CARD_FX_SHADER := preload("res://shaders/card_fx.gdshader")
var _fx: ShaderMaterial

@export_enum("clubs", "diamonds", "hearts", "spades") var suit := "clubs":
	set(value):
		suit = value
		_refresh_texture()
@export_range(2, 15) var rank := 6:
	set(value):
		rank = value
		_refresh_texture()
@export var face_up := true:
	set(value):
		face_up = value
		_refresh_texture()


func _ready() -> void:
	_refresh_texture()


func setup(card_suit: String, card_rank: int, is_face_up := true) -> void:
	suit = card_suit
	rank = card_rank
	face_up = is_face_up


## Special frame and nameplate, drawn in card_fx.gdshader. The name renders once
## into NameView and goes to the shader as a texture, so it tilts with the card.
func set_special(id: StringName) -> void:
	var known := SpecialCards.exists(id)
	if (id == &"joker") != _joker:
		_joker = id == &"joker"
		_refresh_texture()
	if known:
		var view: SubViewport = $NameView
		var label := $NameView/SpecialLabel as Label
		# dual cards stack both names, single names get one big line
		var card_name: String = SpecialCards.DEFS[id].name
		var dual := card_name.contains(" / ")
		label.text = card_name.replace(" / ", "\n")
		label.add_theme_font_size_override("font_size", 42 if dual else (60 if card_name.length() <= 10 else 50))
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		_fx_material().set_shader_parameter("name_tex", view.get_texture())
		var family: int = SpecialCards.DEFS[id].family
		var paint: Color = SpecialCards.FAMILY_COLORS[family]
		_fx_material().set_shader_parameter("family_color", paint)
		_fx_material().set_shader_parameter("family_outline",
			SpecialCards.FAMILY_OUTLINES.get(family, paint.darkened(0.55)))
		_fx_material().set_shader_parameter("stripes", 1.0 if family in SpecialCards.FAMILY_STRIPES else 0.0)
	if known or _fx != null:
		# the Joker gets gold metal instead of a frame
		var is_joker := id == &"joker"
		var framed := known and not is_joker
		_fx_material().set_shader_parameter("joker", 1.0 if is_joker else 0.0)
		_fx_material().set_shader_parameter("glass", 1.0 if id == &"glass" else 0.0)
		if _framed and not framed:
			_shed_frame() # a spent special burns its paint off
		else:
			_fx_material().set_shader_parameter("special", 1.0 if framed else 0.0)
		_framed = framed


const SHED_TIME := 0.9
var _framed := false


## The burn's char front eats the frame and nameplate, leaving a plain card.
func _shed_frame() -> void:
	Sfx.fire()
	var tween := create_tween()
	tween.tween_method(func(v: float): _fx_material().set_shader_parameter("shed", v), 0.0, 1.0, SHED_TIME)
	tween.tween_callback(func():
		_fx_material().set_shader_parameter("special", 0.0)
		_fx_material().set_shader_parameter("shed", 0.0))


## Shared hover (draft overlay, Card Archive): ease to `home_pos`, lift and grow
## when hovered, tilt toward the mouse. `mouse` is in the parent's space.
func hover_follow(mouse: Vector2, hovered: bool, home_pos: Vector2, home_scale: Vector2,
		weight: float, grow := 1.18, lift := 31.0, tilt_deg := 14.0, idle_tilt := Vector2.ZERO) -> void:
	var half := texture.get_size() * home_scale * 0.5
	var goal := home_pos
	var tilt := idle_tilt
	if hovered:
		var lean := ((mouse - home_pos) / half).clamp(-Vector2.ONE, Vector2.ONE)
		goal += Vector2(0, -lift)
		tilt = Vector2(deg_to_rad(tilt_deg) * -lean.y, deg_to_rad(tilt_deg) * lean.x)
	position = position.lerp(goal, weight)
	scale = scale.lerp(home_scale * (grow if hovered else 1.0), weight)
	set_hover_tilt(tilt.x, tilt.y, weight)
	set_lifted(hovered, weight)


func set_status(status: StringName) -> void:
	if _fx == null and status == &"":
		return
	_fx_material().set_shader_parameter("irradiated", 1.0 if status == &"irradiated" else 0.0)
	_fx_material().set_shader_parameter("frozen", 1.0 if status == &"frozen" else 0.0)


func set_sticky(on: bool) -> void:
	if _fx == null and not on:
		return
	_fx_material().set_shader_parameter("sticky", 1.0 if on else 0.0)


## 0..1, how far the card has burned away.
func set_burn(amount: float) -> void:
	_fx_material().set_shader_parameter("burn", amount)


func set_shatter(amount: float) -> void:
	_fx_material().set_shader_parameter("shatter", amount)


## Drop shadow, pushed further out while lifted.
const SHADOW_REST := Vector2(16, 22)
const SHADOW_LIFTED := Vector2(40, 58)
var _shadow: Sprite2D
func set_lifted(on: bool, weight := 1.0) -> void:
	if _shadow:
		_shadow.position = _shadow.position.lerp(SHADOW_LIFTED if on else SHADOW_REST, weight)


func set_trump_shimmer(enabled: bool) -> void:
	_fx_material().set_shader_parameter("trump", 1.0 if enabled else 0.0)


func _fx_material() -> ShaderMaterial:
	if _fx == null:
		_fx = ShaderMaterial.new()
		_fx.shader = _CARD_FX_SHADER
		_fx.set_shader_parameter("seed", Vector2(randf(), randf()) * 100.0) # cosmetic, not game RNG
		material = _fx
	return _fx


## Greys the card out for "can't play this".
func set_invalid(is_invalid: bool) -> void:
	_fx_material().set_shader_parameter("invalid", 1.0 if is_invalid else 0.0)


func set_bend(amount: float) -> void:
	if _fx == null and amount == 0.0:
		return
	_fx_material().set_shader_parameter("bend", amount)


## Fake-3D hover tilt in radians. weight 1.0 snaps, less springs with a little overshoot.
const TILT_STIFFNESS := 170.0
const TILT_DAMPING := 19.0 # critical ~26, lower = more overshoot
var _tilt := Vector2.ZERO
var _tilt_vel := Vector2.ZERO
func set_hover_tilt(rot_x: float, rot_y: float, weight := 1.0) -> void:
	if _fx == null and rot_x == 0.0 and rot_y == 0.0 and _tilt == Vector2.ZERO:
		return # no FX material needed for an untilted card
	var target := Vector2(rot_x, rot_y)
	if weight >= 1.0:
		_tilt = target
		_tilt_vel = Vector2.ZERO
	else:
		var dt := minf(get_process_delta_time(), 1.0 / 30.0) # clamp so a hitch can't explode the spring
		_tilt_vel += ((target - _tilt) * TILT_STIFFNESS - _tilt_vel * TILT_DAMPING) * dt
		_tilt += _tilt_vel * dt
	var mat := _fx_material()
	mat.set_shader_parameter("rot_x", _tilt.x)
	mat.set_shader_parameter("rot_y", _tilt.y)


## Margin around the card (texture px) that the tilted card draws into.
const PAD := 64.0

func _refresh_texture() -> void:
	texture = load(_texture_path())
	var padded := Rect2(-Vector2.ONE * PAD, texture.get_size() + Vector2.ONE * PAD * 2.0)
	region_enabled = true
	region_rect = padded
	# backs get no shadow, piles would blob
	if face_up and _shadow == null:
		_shadow = Sprite2D.new()
		_shadow.show_behind_parent = true
		_shadow.use_parent_material = true # same warp as the card
		_shadow.modulate = Color(0, 0, 0, 0.35)
		_shadow.position = SHADOW_REST
		add_child(_shadow)
	if _shadow:
		_shadow.texture = texture
		_shadow.region_enabled = true
		_shadow.region_rect = padded
		_shadow.visible = face_up
	# backs are drawn by the FX shader too
	_fx_material().set_shader_parameter("face", 1.0 if face_up else 0.0)
	if face_up:
		_refresh_rank()


## Corner ranks in the game font: rendered once into RankView, in the suit's ink.
const RED_INK := Color(0.78, 0.05, 0.05)
## Theme font with lining figures (`lnum`), so a 10 stands as tall as a K.
static var _rank_font: FontVariation
static func rank_font(base: Font) -> FontVariation:
	if _rank_font == null:
		_rank_font = FontVariation.new()
		_rank_font.base_font = base
		var ts := TextServerManager.get_primary_interface()
		_rank_font.opentype_features = {ts.name_to_tag("lnum"): 1}
	return _rank_font
const BLACK_INK := Color(0.08, 0.07, 0.06)
func _refresh_rank() -> void:
	var view := get_node_or_null("RankView") as SubViewport
	if view == null:
		return
	if _is_joker(): # the Joker art has no rank
		_fx_material().set_shader_parameter("use_rank", 0.0)
		return
	var label := view.get_node("RankLabel") as Label
	label.text = _RANK_TOKENS.get(rank, str(rank))
	var font := rank_font(label.get_theme_font("font"))
	label.add_theme_font_override("font", font)
	# Fit the glyph to the box using font metrics. Shrink if too wide ("10").
	var box := Vector2(view.size)
	var fs := int(box.y * 0.88 / 0.7)
	var w := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if w > box.x * 0.96:
		fs = int(fs * box.x * 0.96 / w)
	# Q's tail drops below the baseline, so make it smaller and lift it
	var baseline := box.y * 0.94
	if label.text == "Q":
		fs = int(fs * 0.74)
		baseline = box.y * 0.66
	label.add_theme_font_size_override("font_size", fs)
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.size = Vector2(box.x, font.get_height(fs))
	label.position = Vector2(0, baseline - font.get_ascent(fs))
	label.add_theme_color_override("font_color", RED_INK if suit in ["hearts", "diamonds"] else BLACK_INK)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	_fx_material().set_shader_parameter("rank_tex", view.get_texture())
	_fx_material().set_shader_parameter("use_rank", 1.0)


func _texture_path() -> String:
	if not face_up:
		return "res://assets/cards/%s/%s.png" % [CARD_SET, BACK]
	if _is_joker():
		return "res://assets/cards/%s/joker_black.png" % CARD_SET
	var rank_token: String = _RANK_TOKENS.get(rank, str(rank))
	return "res://assets/cards/%s/%s_%s.png" % [CARD_SET, suit, rank_token]
