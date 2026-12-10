class_name ImpactFx
## Reusable "weight" effects: dust, shake, jostle, hit-stop. Visual only.

const DUST_COLOR := Color(0.52, 0.47, 0.38, 0.55)


## A puff of grey grit spreading out from under a rect.
static func dust(parent: Node, pos: Vector2, angle: float, size: Vector2, z: int, amount := 22,
		color := DUST_COLOR) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = amount
	p.lifetime = 0.55
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = size * 0.45
	p.spread = 180.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 20.0
	p.initial_velocity_max = 60.0
	p.radial_accel_min = 120.0
	p.radial_accel_max = 260.0
	p.damping_min = 90.0
	p.damping_max = 140.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 5.0
	p.color = color
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = fade
	p.position = pos
	p.rotation = angle
	p.z_index = z
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.emitting = true
	return p


## Rattle `node` around its current position and settle back.
static func shake(node: Node2D, strength: float, duration := 0.18) -> void:
	if strength <= 0.0:
		return
	if not node.has_meta("shake_home"): # overlapping shakes share one rest spot
		node.set_meta("shake_home", node.position)
	var home: Vector2 = node.get_meta("shake_home")
	node.create_tween().tween_method(func(t: float):
		var k := strength * (1.0 - t)
		node.position = home + Vector2(randf_range(-k, k), randf_range(-k, k)),
		0.0, 1.0, duration).finished.connect(func():
			node.position = home
			node.remove_meta("shake_home"))


## Freeze game time for a beat so a big hit lands. Real time, so it always ends.
static func hit_stop(tree: SceneTree, seconds: float) -> void:
	if seconds <= 0.0:
		return
	Engine.time_scale = 0.0
	await tree.create_timer(seconds, true, false, true).timeout
	Engine.time_scale = 1.0
