class_name BoardPregame
extends Node
## Everything between pressing Play and the deal: the seat plates, the
## multiplayer ready-up handshake, the countdown.

const PREGAME_TIMEOUT := 30.0 ## MP host: wait this long on a slow loader before offering options

var board: Board
var overlay: Control
var _title: Label
var _rows: HFlowContainer
var _status: Label
var _actions: HBoxContainer
var ready_seats := {} # seat -> loaded
var started := false
var botified: Array = [] # MP: humans who never loaded, bots at start


func _init(owner_board: Board) -> void:
	board = owner_board


## Singleplayer waits for the Play button, warming the card shader meanwhile.
## Multiplayer waits for every client to load, then the host starts everyone's
## countdown together.
func start() -> void:
	_build_overlay()
	await _warm_up_card_shader()
	board.reveal_ready = true
	if not NetSession.active:
		# singleplayer: a Play button
		for seat in NetSession.num_players:
			ready_seats[seat] = true
		refresh_rows()
		_title.text = "Ready when you are"
		_status.text = ""
		var play := Button.new()
		play.text = "Play"
		play.custom_minimum_size = Vector2(240, 64)
		play.pressed.connect(func():
			if started:
				return
			started = true
			run_countdown(0.0))
		_actions.add_child(play)
		_actions.visible = true
		play.grab_focus() # Enter / Space press it
	elif board.is_authority():
		ready_seats[board.human_seat] = true
		_host_check_ready()
		_host_wait_timeout()
	else:
		refresh_rows()
		client_announce_ready()


func _build_overlay() -> void:
	Sfx.fan(-6.0)
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	board.ui_root.add_child(overlay)
	board.ui_root.move_child(overlay, board.hud.pause_overlay.get_index()) # under the pause menu
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(dim)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"PlatePanel"
	panel.custom_minimum_size = Vector2(640, 0)
	overlay.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	panel.add_child(box)
	_title = Label.new()
	_title.theme_type_variation = &"Heading"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.text = "Waiting for players..." if NetSession.active else "Shuffling the deck..."
	box.add_child(_title)
	_rows = HFlowContainer.new()
	_rows.alignment = FlowContainer.ALIGNMENT_CENTER
	_rows.add_theme_constant_override("h_separation", 14)
	_rows.add_theme_constant_override("v_separation", 10)
	box.add_child(_rows)
	_status = Label.new()
	_status.theme_type_variation = &"Toast"
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_status)
	_actions = HBoxContainer.new()
	_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_actions.add_theme_constant_override("separation", 16)
	_actions.visible = false
	box.add_child(_actions)
	for seat in NetSession.num_players:
		var plate := Label.new()
		plate.theme_type_variation = &"SeatPlate"
		_rows.add_child(plate)
	refresh_rows()
	# centre once containers have sized
	await get_tree().process_frame
	panel.position = (Vector2(1920, 1080) - panel.size) * 0.5


func _seat_ready(seat: int) -> bool:
	return ready_seats.has(seat) or (NetSession.active and seat < NetSession.seat_is_bot.size() \
		and NetSession.seat_is_bot[seat])


func refresh_rows() -> void:
	if _rows == null:
		return
	for seat in _rows.get_child_count():
		var plate := _rows.get_child(seat) as Label
		var is_bot: bool = seat != board.human_seat and (not NetSession.active \
			or (seat < NetSession.seat_is_bot.size() and NetSession.seat_is_bot[seat]))
		var state := "BOT" if is_bot else ("READY" if _seat_ready(seat) else "LOADING...")
		plate.text = "%s  ·  %s" % [board.display_name(seat), state]
		plate.theme_type_variation = &"SeatPlateDefend" if state == "READY" else &"SeatPlate"


## Draw one card invisibly so card_fx compiles under the loading screen.
func _warm_up_card_shader() -> void:
	var probe := board.instance_card()
	probe.setup("hearts", 12, true)
	probe.set_trump_shimmer(true)
	probe.position = board.BOARD_CENTER
	probe.modulate.a = 0.02
	add_child(probe)
	for i in 3:
		await get_tree().process_frame
	probe.queue_free()


func run_countdown(seconds := board.pregame_seconds) -> void:
	if NetSession.active:
		print("[net] start: everyone ready, counting down (bots for %s)" % [botified])
	for seat in botified:
		NetSession.seat_is_bot[seat] = true
	if overlay == null: # headless guest
		board.new_game()
		return
	_actions.visible = false
	_title.text = "Shuffling the deck..." if not NetSession.active else "Everyone's in"
	refresh_rows()
	var end := Time.get_ticks_msec() / 1000.0 + seconds
	while true:
		var left := end - Time.get_ticks_msec() / 1000.0
		if left <= 0.0:
			break
		_status.text = "Dealing in %d..." % ceili(left)
		board.hud.countdown_tick("start", left)
		await get_tree().process_frame
	var fade := create_tween()
	fade.tween_property(overlay, "modulate:a", 0.0, 0.25)
	fade.tween_callback(overlay.queue_free)
	board.new_game()


## Client: keep telling the host we're loaded until it answers with "start" or "sync".
func client_announce_ready() -> void:
	while not started and is_inside_tree():
		if Net.host_reachable():
			Net.send_to_host({t = "ready", seat = board.human_seat})
		await get_tree().create_timer(1.0).timeout


## Host: a board loaded. Before the start that's a ready-up, after it they get the
## whole game so far.
func host_on_ready(sender: int, msg: Dictionary) -> void:
	var seat := board.net.seat_of(sender, msg)
	if seat < 0:
		return
	if started:
		Net.send_to(sender, {t = "sync", botified = botified, bots = NetSession.seat_is_bot, log = board.net.action_log})
		if NetSession.seat_is_bot[seat] and board.game != null:
			board.net.set_seat_bot(seat, false) # back from a drop
		return
	if not ready_seats.has(seat):
		ready_seats[seat] = true
		print("[net] start: seat %d loaded" % seat)
	_host_check_ready()


## Steam seats whose player left between Start and loading in.
func absent_seats() -> Array:
	var out: Array = []
	if Net.mode != Net.Mode.STEAM:
		return out
	var here: Array = SteamLobby.members.map(func(m): return m.steam_id)
	for seat in NetSession.num_players:
		var sid: int = NetSession.seat_steam_id[seat]
		if sid != 0 and not NetSession.seat_is_bot[seat] and sid not in here:
			out.append(seat)
	return out


func _host_check_ready() -> void:
	for seat in absent_seats(): # gone before loading: a bot plays
		if seat not in botified:
			botified.append(seat)
		NetSession.seat_is_bot[seat] = true
	refresh_rows()
	Net.broadcast({t = "ready_state", seats = ready_seats.keys()})
	for seat in NetSession.num_players:
		if not _seat_ready(seat):
			if _status != null:
				_status.text = "Waiting for everyone's game to load..."
			return
	_host_start()


func _host_start() -> void:
	if started:
		return
	started = true
	Net.broadcast({t = "start", botified = botified})
	run_countdown()


## After PREGAME_TIMEOUT the host can play on with bots or go back to the menu.
func _host_wait_timeout() -> void:
	await get_tree().create_timer(PREGAME_TIMEOUT).timeout
	if started or not is_inside_tree():
		return
	_status.text = "Someone's game hasn't loaded yet."
	var bots := Button.new()
	bots.text = "Play on with bots"
	bots.pressed.connect(func():
		for seat in NetSession.num_players:
			if not _seat_ready(seat):
				botified.append(seat)
		_host_start())
	var back := Button.new()
	back.text = "Back to menu"
	back.pressed.connect(board.to_menu)
	_actions.add_child(bots)
	_actions.add_child(back)
	_actions.visible = true


func client_on_start(botified: Array) -> void:
	if started:
		return
	started = true
	botified = botified
	run_countdown()
