extends SceneTree
## Throwaway: load the menu, wait, save a screenshot, linger. A 2nd arg "close" zooms on the cig pack.
func _initialize() -> void:
	var menu: Node = load("res://scenes/menu.tscn").instantiate()
	root.add_child(menu)
	await create_timer(1.0).timeout
	var args := OS.get_cmdline_user_args()
	if args.size() > 1:
		var cam := root.get_camera_3d()
		cam.set_process(false)
		menu.get_node("World").set_process(false)
		cam.position = Vector3(1.25, 1.25, -2.4)
		cam.look_at(Vector3(1.25, 0.72, -2.9))
		cam.fov = 40.0
	await create_timer(4.0).timeout
	root.get_texture().get_image().save_png(args[0])
	await create_timer(5.0).timeout
	quit()
