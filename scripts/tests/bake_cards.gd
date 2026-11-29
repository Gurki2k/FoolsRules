extends SceneTree
## Bakes in-game cards (card_fx shader, wear, corner ranks) to PNGs in assets/cards/baked/.
## Run windowed: godot --path . --script res://scripts/tests/bake_cards.gd

const OUT := "res://assets/cards/baked/"
const SUITS := ["clubs", "diamonds", "hearts", "spades"]


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var jobs := [["back_red", "clubs", 6, false]]
	for s in SUITS:
		for r in range(6, 15):
			jobs.append(["%s_%s" % [s, {11: "J", 12: "Q", 13: "K", 14: "A"}.get(r, str(r))], s, r, true])
	for j in jobs:
		await _bake(j[0], j[1], j[2], j[3])
	print("baked %d cards to %s" % [jobs.size(), OUT])
	quit()


func _bake(file: String, suit: String, rank: int, face_up: bool) -> void:
	var vp := SubViewport.new()
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var card: Sprite2D = load("res://scenes/card.tscn").instantiate()
	vp.add_child(card)
	card.setup(suit, rank, face_up)
	var size := Vector2i(card.texture.get_size())
	vp.size = size
	card.position = Vector2(size) / 2.0 # the padded region is centred on the card
	for c in card.get_children():
		if c is Sprite2D:
			c.visible = false # no drop shadow in the texture
	for i in 4: # let RankView render, then the card
		await process_frame
	vp.get_texture().get_image().save_png(OUT + file + ".png")
	vp.queue_free()
