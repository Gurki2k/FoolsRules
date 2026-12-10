class_name Board
extends Node2D
## The playable board. Owns the game, the card sprites and the move pipeline: a move
## goes through perform(), apply_and_animate() plays it out, resync() settles the layout.
##
## The rest is split by job, each a child node holding its own state:
##   BoardPregame  Play button, ready-up handshake, countdown
##   BoardNet      multiplayer: move log, host/client sync, drops and rejoins
##   BoardInput    dragging, hovering, long-press
##   BoardHud      everything drawn over the table

const CARD_SCENE := preload("res://scenes/card.tscn")
const SUIT_GLYPHS := ["♣", "♦", "♥", "♠"]
const BOARD_CENTER := Vector2(960, 540)

@export var human_seat := 0 ## -1 = watch mode, all bots

@export_group("Pacing (seconds)")
@export_range(0.0, 3.0, 0.05) var bot_delay := 0.7 ## pause before each bot move
@export_range(0.0, 1.5, 0.01) var move_duration := 0.34
@export_range(0.0, 1.5, 0.01) var play_anim := 0.30
@export_range(0.0, 1.5, 0.01) var play_beat := 0.34
@export_range(0.0, 1.5, 0.01) var clear_anim := 0.40
@export_range(0.0, 1.5, 0.01) var clear_beat := 0.34
@export_range(0.0, 3.0, 0.01) var stamp_beat := 1.1 ## how long CLEARED sits before the sweep
@export_range(0.0, 1.5, 0.01) var refill_anim := 0.26
@export_range(0.0, 1.5, 0.01) var refill_beat := 0.14
@export_range(0.0, 2.5, 0.01) var special_move_anim := 0.85 ## special-effect moves, slower so they stand out
@export_range(0.0, 2.5, 0.01) var special_move_beat := 0.6 ## hold so the toast and the motion land together
@export_range(0.0, 1.0, 0.01) var deal_fly := 0.24
@export_range(0.0, 0.5, 0.01) var deal_gap := 0.045
@export_range(-1.5, 1.5, 0.05) var deal_bend := 0.6 ## peak paper flex mid-flight, 0 = off
@export_range(0.0, 0.8, 0.01) var deal_player_beat := 0.10
@export_range(0.0, 30.0, 0.5) var throw_in_seconds := 5.0 ## auto-pass an untouched throw-in after this, 0 = off
@export_range(0.0, 60.0, 1.0) var draft_seconds := 30.0 ## auto-pick a draft offer after this, 0 = off
@export_range(0.0, 60.0, 1.0) var special_choice_seconds := 15.0 ## auto-pick a special choice after this, 0 = off
@export_range(0.0, 10.0, 0.1) var pregame_seconds := 1.5 ## multiplayer countdown before the deal

@export_group("Card feel")
@export_range(0.0, 160.0, 1.0) var hover_raise := 62.0
@export_range(1.0, 1.8, 0.01) var hover_scale := 1.18
@export_range(0.0, 40.0, 0.5) var hover_tilt := 0.0
@export_range(0.0, 60.0, 1.0) var hover_3d := 14.0 ## fake-3D tilt toward the cursor
@export_range(0.0, 24.0, 0.5) var hover_float := 5.0 ## idle drift while raised
@export_range(0.05, 1.0, 0.01) var hand_follow := 0.30
@export_range(0.05, 1.0, 0.01) var drag_follow := 0.40

@export_group("Impact")
@export_range(1.0, 1.4, 0.01) var land_lift := 1.12 ## played cards arrive this much bigger, then slap down
@export_range(0, 60, 1) var land_dust := 22 ## grit particles per landing, 0 = off
@export_range(0.0, 30.0, 0.5) var jostle_px := 7.0 ## nearby table cards bump this far
@export_range(0.0, 40.0, 0.5) var knock_px := 12.0 ## a beaten attack card gets shoved this far
@export_range(0.0, 0.3, 0.01) var knock_turn := 0.09 ## ...and turned this much (radians)
@export_range(0.0, 20.0, 0.5) var heavy_shake := 5.0 ## trump and Joker beats rattle the table
@export_range(0.0, 0.2, 0.01) var heavy_hit_stop := 0.06 ## ...and freeze for this long
@export_range(0.0, 20.0, 0.5) var stamp_shake := 7.0 ## the CLEARED stamp rattles the table

@export_group("Hand fan")
@export_range(250.0, 5000.0, 10.0) var hand_fan_radius := 900.0 ## larger = flatter
@export_range(24.0, 160.0, 1.0) var hand_card_spacing := 98.0

@export_group("Card sizes (px tall)")
@export_range(40.0, 320.0, 1.0) var hand_card_height := 240.0
@export_range(40.0, 320.0, 1.0) var table_card_height := 200.0
@export_range(40.0, 320.0, 1.0) var talon_card_height := 140.0
@export_range(40.0, 320.0, 1.0) var opponent_card_height := 118.0
@export_range(40.0, 320.0, 1.0) var discard_card_height := 130.0

@export_group("Audio")
@export_range(0.0, 0.20, 0.005) var deal_stagger := 0.05 ## gap between clicks when several cards move


@export_group("Pixelate")
@export var pixelate_enabled := true:
	set(value):
		pixelate_enabled = value
		var px := get_node_or_null("Pixelate")
		if px:
			px.visible = value

@export_group("Positions")
@export var talon_pos := Vector2(250, 560)
@export var discard_pos := Vector2(1690, 560)
@export var table_drop_rect := Rect2(500, 350, 920, 380)
@export var confirm_pass_pos := Vector2(1520, 610) ## Confirm and Pass share this slot
@export var take_button_pos := Vector2(1520, 690)

var game: DurakGame

# --- persistent scene nodes (layout in game.tscn) ---------------
@onready var _slot_layer: Node2D = $SlotLayer # empty-pile outlines, behind the cards
@onready var _talon_marker: Line2D = $SlotLayer/TalonMarker
@onready var _discard_marker: Line2D = $SlotLayer/DiscardMarker
@onready var _card_layer: Node2D = $CardLayer
@onready var _ui_layer: CanvasLayer = $UI
@onready var ui_root: Control = $UI/Root
# --- view bookkeeping --------------------------------------------------------
var card_views: Dictionary = {} # one per face-up card
var _opponent_backs: Dictionary = {}
var _talon_stack: Array[CardView] = []
var _discard_stack: Array[CardView] = []

# --- move state ----------------------------------------------------------------
# `busy`: apply_and_animate() is playing a move out. Other moves and drops wait.
# `awaiting_ack`: a client sent its move and the host's copy hasn't come back yet.
# Both can be true at once (watching a bot move while ours is in flight), so they're
# two flags rather than one state. input_locked() asks the usual question.
var busy := false
var awaiting_ack := false
var waiting_for_human := false # the human has a legal move, refreshed by resync()
var move_pending := false # laid a card this turn, not yet released to the bots
var game_id := 0 # bumped per game, so coroutines from the last one stop
var turn_epoch := 0 # bumped when the human acts, so the bot loop stops
## Last resort: if an animation coroutine never returns, unstick after this long and
## log it, rather than leave the table frozen.
const BUSY_WATCHDOG := 20.0
var _busy_since := 0.0

# --- parts ---------------------------------------------------------------------
var pregame: BoardPregame
var net: BoardNet
var input: BoardInput
var hud: BoardHud
var special_ui: SpecialUI

# --- display state ---------------------------------------------------------------
var _ephemeral_views: Dictionary = {} # in-flight views not otherwise tracked
var _reserve_draws_this_action: Dictionary = {} # drawn from the reserve this action, so they fly in from there
var _knocks := {} # card -> Vector3 shove from being beaten, added to its table jitter
var hand_sort := "rank" # local display order only
var menu_open := false # blocks board input, doesn't pause
var headless := false
## Transition holds its cover until this is true.
var reveal_ready := false


func _ready() -> void:
	headless = DisplayServer.get_name() == "headless"
	if headless:
		bot_delay = 0.0 # keep headless runs fast
	pregame = BoardPregame.new(self)
	net = BoardNet.new(self)
	input = BoardInput.new(self)
	hud = BoardHud.new(self)
	for part in [pregame, net, input, hud]:
		add_child(part)

	if headless and not NetSession.active:
		human_seat = -1 # headless self-play smoke test
	elif NetSession.active:
		human_seat = NetSession.local_seat
		print("[net] multiplayer game: seat=%d host=%s mode=%d" % [human_seat, is_authority(), Net.mode])
		SteamLobby.disconnected_unexpectedly.connect(on_disconnected_unexpectedly)
		Net.message.connect(net.on_net_message)
		Net.member_left.connect(net.on_member_left)
		Net.host_changed.connect(net.on_host_changed)
		net.last_host_key = Net.host_key()
		if headless:
			# Headless peers have no UI, so a stand-in plays our seat through the normal
			# perform() path. Deferred until new_game() builds `game`.
			net.run_client_autoplay.call_deferred()

	# pause menu draws over everything
	var pause := $UI/Root/PauseOverlay
	pause.get_parent().move_child(pause, -1)
	# chalk line marking the drop zone
	var edge := $TableEdge as ColorRect
	edge.position = table_drop_rect.position
	edge.size = table_drop_rect.size
	(edge.material as ShaderMaterial).set_shader_parameter("rect_size", table_drop_rect.size)
	var px := get_node_or_null("Pixelate")
	if px:
		px.visible = pixelate_enabled and not headless

	_set_slot_marker_points(_talon_marker, talon_card_height)
	_set_slot_marker_points(_discard_marker, discard_card_height)
	_place_slots()
	special_ui = SpecialUI.new(self)
	ui_root.add_child(special_ui)
	ui_root.move_child(special_ui, hud.pause_overlay.get_index()) # under the pause menu

	RenderingServer.set_default_clear_color(Color(0.05, 0.22, 0.12))
	if headless and NetSession.active and is_authority() and "--real-pregame" in OS.get_cmdline_user_args():
		pregame.start() # test: the real ready-up a windowed host runs
	elif headless and NetSession.active and not is_authority():
		pregame.client_announce_ready() # headless guest asks in like a real one
	elif headless:
		pregame.started = true # no pre-game: a joining player just gets the move log
		new_game() # tests: no pre-game, deal at once
	else:
		pregame.start()


func _process(_delta: float) -> void:
	if busy and Time.get_ticks_msec() / 1000.0 - _busy_since > BUSY_WATCHDOG:
		push_error("[game] a move animation never finished - unsticking the board | %s" % net.state_debug())
		busy = false
		resync()
		if is_authority():
			run_bot_turns()


# a card-shaped outline marking an empty pile
func _set_slot_marker_points(marker: Line2D, card_height: float) -> void:
	var w := card_height * (500.0 / 726.0)
	var half := Vector2(w, card_height) * 0.5
	marker.points = PackedVector2Array([
		- half, Vector2(half.x, -half.y), half, Vector2(-half.x, half.y),
	])


func _place_slots() -> void:
	_talon_marker.position = talon_pos
	_discard_marker.position = discard_pos
	for l in [hud.talon_label, hud.discard_label]:
		l.reset_size() # plates hug their text
	# talon plate above the deck, clear of the left seat's plate
	hud.talon_label.position = talon_pos + Vector2(-hud.talon_label.size.x * 0.5 + 40.0,
		-talon_card_height * 0.5 - 18.0 - hud.talon_label.size.y)
	hud.discard_label.position = discard_pos + Vector2(-hud.discard_label.size.x * 0.5, discard_card_height * 0.5 + 14.0)


# ------------------------------------------------------------- game lifecycle

func new_game(replay: Array = []) -> void:
	if NetSession.active:
		print("[net] dealing" if replay.is_empty() else "[net] rejoining: replaying %d moves" % replay.size())
	net.action_log = []
	net.incoming_acts.clear()
	game_id += 1
	turn_epoch += 1
	busy = false
	move_pending = false
	awaiting_ack = false
	_knocks.clear()
	# Every peer deals identically from the same seed.
	var game_seed := NetSession.seed if NetSession.active else 0
	var players := NetSession.num_players
	# SpecialEffects is stateless (randomness goes through game.rng), so it's sync-safe.
	game = DurakGame.new(players, game_seed, SpecialEffects.new())
	special_ui.reset()
	hud.ensure_seat_labels(game.num_players)
	game.game_over.connect(_on_game_over)
	if NetSession.active and is_authority():
		for seat in pregame.absent_seats():
			net.set_seat_bot.call_deferred(seat, true)
	if not replay.is_empty():
		for wire in replay:
			var action := net.resolve_wire_action(wire, int(wire.get("player", -1)))
			if action.is_empty():
				push_error("[net] DESYNC replaying %s | %s" % [wire, net.state_debug()])
				net.bail_desync()
				return
			game.apply_action(action)
			net.action_log.append(wire)
		resync()
		net.drain_incoming_acts()
		return
	_deal_out()


## Deal order: opponents counter-clockwise, the human last.
func _deal_order() -> Array[int]:
	var order: Array[int] = []
	for relative in range(1, game.num_players):
		order.append((near_seat() + relative) % game.num_players)
	order.append(near_seat())
	return order


## The engine has already dealt. This animates it, then resync() settles the layout.
func _deal_out() -> void:
	var run_id := game_id
	busy = true
	_busy_since = Time.get_ticks_msec() / 1000.0

	if headless:
		busy = false
		resync()
		if is_authority():
			run_bot_turns()
		return

	for label in hud.seat_labels:
		label.text = ""
		label.visible = false # an empty label still draws its plate
	_sync_back_stack(_talon_stack, game.talon_count() - 1, talon_pos, talon_card_height, -1)
	_place_slots()

	for seat in _deal_order():
		var hand: Array = game.hands[seat]
		for i in hand.size():
			if run_id != game_id:
				return
			if seat == near_seat():
				var card: CardData = hand[i]
				var view := _create_view(card)
				card_views[card] = view
				view.z_index = 10 + i
				_animate_to(view, hand_slot_pos(i, hand.size()),
					hand_slot_angle(i, hand.size()),
					_fit_scale(view, hand_card_height), deal_fly, 0.0)
				_flex_in_flight(view, deal_fly)
			else:
				_opponent_backs.get_or_add(seat, [])
				var back := _new_back(talon_pos, 4)
				_opponent_backs[seat].append(back)
				# turns to face its seat mid-flight
				_animate_to(back, _opponent_slot_pos(seat, i, hand.size()),
					seat_layout(seat).facing,
					_fit_scale(back, opponent_card_height * opp_scale()), deal_fly, 0.0)
				_flex_in_flight(back, deal_fly)
			Sfx.deal()
			await wait(deal_gap)
		await wait(deal_player_beat)

	if run_id != game_id:
		return
	busy = false
	resync()
	if is_authority():
		run_bot_turns()


func restart() -> void:
	if NetSession.active:
		to_menu()
		return
	hud.close_menu()
	hud.pause_button.visible = true
	hud.end_screen.visible = false
	clear_board()
	new_game()


## Clear every sprite and bit of board state.
func clear_board() -> void:
	for view in card_views.values():
		if is_instance_valid(view):
			view.queue_free()
	card_views.clear()
	for backs in _opponent_backs.values():
		for back in backs:
			if is_instance_valid(back):
				back.queue_free()
	_opponent_backs.clear()
	for back in _talon_stack + _discard_stack:
		if is_instance_valid(back):
			back.queue_free()
	_talon_stack.clear()
	_discard_stack.clear()
	input.hand_slots.clear()
	input.open_attack_views.clear()
	input.drag = {}
	input.hovered_view = null
	if game != null and game.game_over.is_connected(_on_game_over):
		game.game_over.disconnect(_on_game_over)


func to_menu() -> void:
	if NetSession.active and SteamLobby.in_lobby and game != null and game.is_finished():
		SteamLobby.back_to_room() # same lobby, another round
	elif NetSession.active:
		SteamLobby.leave() # no-op for a LAN test
		Net.stop()
		multiplayer.multiplayer_peer = null # tears down a LAN ENet peer too
	NetSession.active = false
	Transition.change_scene("res://scenes/menu.tscn")


## Host gone, connection dead or desync: back out instead of freezing.
func on_disconnected_unexpectedly(reason: String) -> void:
	NetSession.pending_message = reason
	NetSession.active = false
	if SteamLobby.in_lobby:
		SteamLobby.leave() # free the socket for the next game
	Transition.change_scene("res://scenes/menu.tscn")


func _on_game_over(loser: int) -> void:
	print("game over - durak is %s" % ("draw" if loser < 0 else "P%d" % loser))
	if DisplayServer.get_name() == "headless":
		if NetSession.active and is_authority() and is_inside_tree():
			await get_tree().create_timer(3.0).timeout # let the last moves reach the guests
		if is_inside_tree():
			get_tree().quit()
		return
	hud.show_end_screen(loser)


# ---------------------------------------------------------------------- moves

## Let bots act one at a time until a human can move or the game ends. `bot_delay`
## only spaces consecutive bot moves. A human move bumps `turn_epoch` and this bails.
## Authority only.
func run_bot_turns() -> void:
	if game == null:
		return # pre-game
	var run_id := game_id
	var epoch := turn_epoch
	while not game.is_finished():
		if run_id != game_id or epoch != turn_epoch:
			return
		if busy: # a human move is animating, wait
			await wait(0.05)
			continue
		var excluded := _bot_excluded_seats()
		var action: Dictionary = Bot.pick(game, excluded)
		if action.is_empty():
			return # only a human can move
		await perform(action)
		if run_id != game_id or epoch != turn_epoch or game.is_finished():
			return
		var next := Bot.pick(game, excluded)
		# only space out moves people watch, draft picks are hidden
		if bot_delay > 0.0 and not next.is_empty() and next.type != "draft_pick":
			await wait(bot_delay)


## True while a move is animating or ours is waiting on the host. Input waits on this.
func input_locked() -> bool:
	return busy or awaiting_ack


## Seats bots must never move for: ours, plus other humans' in multiplayer.
func _bot_excluded_seats() -> Array:
	var excluded: Array = []
	if human_seat >= 0:
		excluded.append(human_seat)
	if NetSession.active:
		for seat in NetSession.seat_is_bot.size():
			if not NetSession.seat_is_bot[seat] and seat not in excluded:
				excluded.append(seat)
	return excluded


func is_authority() -> bool:
	return not NetSession.active or Net.is_host()


func human_actions() -> Array:
	if human_seat < 0 or game == null or game.is_finished():
		return []
	return game.get_legal_actions(human_seat)


func draft_pick_actions() -> Array:
	return human_actions().filter(func(a): return a.type == "draft_pick")


func special_choice_actions() -> Array:
	return human_actions().filter(func(a): return a.type == "special_choice")


func submit(action: Dictionary) -> void:
	if input_locked():
		return # a move is animating, or ours is in flight
	turn_epoch += 1 # pre-empt the bot loop
	input.drag = {}
	input.hovered_view = null
	move_pending = false
	await perform(action)
	if is_authority():
		run_bot_turns()


## Lay an attack card but keep the turn, so you can throw in several before Confirm.
func play_local(action: Dictionary) -> void:
	if input_locked():
		return
	turn_epoch += 1
	input.drag = {}
	input.hovered_view = null
	# set before the await, resync() shows Confirm based on it
	move_pending = true
	await perform(action)
	if is_authority() and human_actions().is_empty():
		release_to_bots() # nothing left to add, hand over


## End the staged move and let the bots run. Attackers must formally pass.
func release_to_bots() -> void:
	move_pending = false
	hud.update_buttons() # hide Confirm now
	if game != null and not game.is_finished():
		for action in human_actions():
			if action.type == "pass":
				await perform(action)
				break
	if is_authority():
		run_bot_turns()


## Every locally decided action (our drag/drop or Bot.pick) goes through here.
func perform(action: Dictionary) -> void:
	if is_authority():
		if await apply_and_animate(action) and NetSession.active:
			net.broadcast_applied(action)
	elif not Net.host_reachable():
		awaiting_ack = false
		on_disconnected_unexpectedly("Lost connection to the host.")
	else:
		awaiting_ack = true
		net.pending_wire = net.action_to_wire(action)
		Net.send_to_host({t = "req", w = net.pending_wire})
		net.await_ack(action)


## Apply one action, then animate the result in order: the played card, the table
## clearing, refills. Ends by settling every sprite.
## Serialized, since overlapping applies would desync peers. Returns false if the
## move was no longer legal by its turn.
func apply_and_animate(action: Dictionary) -> bool:
	while busy and is_inside_tree():
		await get_tree().process_frame
	# another caller may have moved first and made this stale, applying it would desync
	if game == null or not _still_legal(action):
		return false
	var run_id := game_id
	busy = true
	_busy_since = Time.get_ticks_msec() / 1000.0
	waiting_for_human = false
	var before := _snapshot()
	# where the played card sits, computed now since the Joker can clear the table at once
	var lead: CardData = action.get("card") if action.type in ["attack", "defend", "deflect"] else null
	var lead_slot := {}
	if lead != null:
		var n := game.table.size()
		var defending: bool = action.type == "defend"
		var j := _table_jitter(lead)
		var i: int = action.target if defending else n
		var count := n if defending else n + 1
		lead_slot = {pos = table_slot_pos(i, count, defending) + Vector2(j.x, j.y),
			angle = (0.14 if defending else 0.0) + j.z, z = _table_z(i, defending)}

	# describe the move before applying, while the card's still in hand with its special
	net.applied_wire = net.action_to_wire(action)
	game.apply_action(action)
	# cards that just left my hand stop being hand cards now, or the fan pulls them back
	if human_seat >= 0:
		var still_held: Array = game.hands[human_seat]
		input.hand_slots = input.hand_slots.filter(func(sl): return sl.card in still_held)
		if not input.drag.is_empty() and input.drag.card not in still_held:
			input.drag = {} # a special took the card I was holding
	# captured now, the next apply_action() clears it
	if not game.effect_log.is_empty():
		hud.flash_effect(game.effect_log.duplicate(), action.type != "draft_pick")
	# Mirror peeks: only the ones for our seat
	hud.show_peeks(game.private_log)

	# sort every moved card by what happened to it
	var played: Array[CardData] = []
	var discarded: Array[CardData] = []
	var taken: Array[CardData] = []
	var taker := -1
	var refilled := {}
	var special_moved: Array[Dictionary] = [] # moved by a special outside the normal flow
	var burned_now: Array[Dictionary] = [] # burned for good
	var stuck_moved: Array[CardData] = [] # Spilt Samogon to or from the table edge
	_reserve_draws_this_action.clear()
	var after := _snapshot()
	for card in after:
		var was: String = before.get(card, after[card])
		var now: String = after[card]
		if was == now:
			continue
		var from_hand := was.begins_with("hand:")
		var was_on_table := was == "table"
		if now == "burned":
			burned_now.append({card = card, from = was})
		elif now == "stuck" or was == "stuck":
			stuck_moved.append(card)
		elif now == "table" and from_hand:
			played.append(card)
		elif now == "discard" and was_on_table:
			discarded.append(card)
		elif now.begins_with("hand:") and was_on_table:
			taken.append(card)
			taker = now.substr(5).to_int()
		elif now.begins_with("hand:") and (was == "talon" or was.begins_with("reserve:")):
			var seat := now.substr(5).to_int()
			refilled.get_or_add(seat, [] as Array[CardData]).append(card)
			# reserve draws fly in from the reserve shelf, not the talon
			if was.begins_with("reserve:"):
				_reserve_draws_this_action[card] = true
		else:
			# moved by a special (Sift, Cull, Holdout, Tithe, Palm...): gets its own slower animation
			special_moved.append({card = card, from = was, to = now})
	# the card went hand -> table -> gone in one action (Joker): still show it landing
	if lead != null and before.get(lead, "").begins_with("hand:") and lead not in played \
			and lead not in burned_now.map(func(e): return e.card):
		special_moved = special_moved.filter(func(e): return e.card != lead)
		played.append(lead)
		var now: String = after.get(lead, "")
		if now == "discard":
			discarded.append(lead)
		elif now.begins_with("hand:"):
			taken.append(lead)
			taker = now.substr(5).to_int()

	# 0. a card I just drafted flies onto my shelf
	if human_seat >= 0:
		var shelf: Array = game.reserves[human_seat]
		for i in shelf.size():
			var card: CardData = shelf[i]
			if before.has(card) or card_views.has(card):
				continue
			var view := _create_view(card)
			var from: CardView = hud.draft_card_views.get(card)
			if from != null and is_instance_valid(from):
				view.global_position = from.global_position
			card_views[card] = view
			_animate_to(view, _shelf_slot_pos(i), _shelf_tilt(card), _fit_scale(view, SHELF_CARD_HEIGHT),
				special_move_anim, 0.0)
			Sfx.deal()

	# 1. the played card slides onto the table
	for card in played:
		var view: CardView = card_views.get(card)
		if view == null:
			view = _create_view(card)
			card_views[card] = view
			var origin_seat := _zone_seat(before.get(card, ""))
			if origin_seat >= 0:
				view.position = seat_layout(origin_seat).origin
		var slot := _table_target_for(card)
		if card == lead and not game.table.any(func(p): return p.attack == card or p.defense == card):
			slot = lead_slot
		view.z_index = slot.z
		_animate_land(view, card, slot)
	if not played.is_empty():
		if not await _hold(play_beat, run_id): return true

	# 1.25 Spilt Samogon slides on or off the table edge
	for card in stuck_moved:
		var view: CardView = card_views.get(card)
		if view == null:
			continue
		var target := {pos = view.position, angle = 0.0, height = table_card_height}
		for entry in _face_up_layout():
			if entry.card == card:
				target = {pos = entry.pos, angle = entry.rotation, height = entry.height}
		_animate_to(view, target.pos, target.angle, _fit_scale(view, target.height), special_move_anim, 0.0)
	if not stuck_moved.is_empty():
		if not await _hold(special_move_beat, run_id): return true

	# 1.5 burned cards go up in flames, Glass shatters
	if not burned_now.is_empty():
		var glass_count := burned_now.filter(func(e): return e.card.special == &"glass").size()
		if glass_count < burned_now.size():
			Sfx.fire()
		if glass_count > 0:
			Sfx.glass()
		for entry in burned_now:
			_animate_burn(entry.card, entry.from)
		if not await _hold(burn_beat, run_id): return true

	# 2. clear the table
	if not discarded.is_empty():
		# stamp it, hold, sweep. Hide the old prompt now
		for widget in [hud.turn_banner, hud.take_button, hud.pass_button, hud.confirm_button, hud.deflect_strip]:
			widget.visible = false
		var stamp := _stamp_table("CLEARED")
		if not await _hold(stamp_beat, run_id): return true
		if is_instance_valid(stamp):
			stamp.create_tween().tween_property(stamp, "modulate:a", 0.0, clear_anim).finished.connect(stamp.queue_free)
		Sfx.fan()
		if not await _hold(_sweep_to_discard(discarded), run_id): return true
		_sync_back_stack(_discard_stack, mini(game.discard.size(), 5),
			discard_pos, discard_card_height, 1)
		if not await _hold(clear_beat, run_id): return true
	elif not taken.is_empty():
		Sfx.fan()
		if taker == human_seat:
			for card in taken:
				var view: CardView = card_views.get(card)
				if view != null:
					_animate_to(view, seat_layout(human_seat).origin, 0.0,
						_fit_scale(view, hand_card_height), clear_anim, 0.0)
		else:
			for card in taken:
				_animate_view_away(card)
			_grow_opponent_backs(taker)
		if not await _hold(clear_beat, run_id): return true

	# 2.5 special effects relocate cards
	if not special_moved.is_empty():
		for entry in special_moved:
			_animate_special_move(entry.card, entry.from, entry.to)
		if not await _hold(special_move_beat, run_id): return true

	# 3. refill one seat at a time, in the engine's order
	if not refilled.is_empty():
		for seat in _refill_order():
			if not refilled.has(seat):
				continue
			if seat == human_seat:
				_draw_into_hand(seat)
			else:
				_grow_opponent_backs(seat)
			Sfx.deal_burst(refilled[seat].size(), deal_stagger)
			_sync_back_stack(_talon_stack, maxi(game.talon_count() - 1, 0),
				talon_pos, talon_card_height, -1)
			if not await _hold(refill_beat, run_id): return true

	busy = false
	if run_id != game_id:
		return true
	resync() # 4. settle and unlock input
	return true


## An ink stamp slammed over the table. Caller frees it.


## Wait out one beat of a move. False if a new game started meanwhile, so the
## animation should stop where it is.
func _hold(seconds: float, run_id: int) -> bool:
	await wait(seconds)
	return run_id == game_id


func _still_legal(action: Dictionary) -> bool:
	for candidate in game.get_legal_actions(int(action.get("player", -1))):
		if candidate.type == action.type and candidate.get("card") == action.get("card") 				and candidate.get("target", -1) == action.get("target", -1):
			return true
	return false


func _stamp_table(text: String) -> Control:
	var box := special_ui.ink_box(text, 92, 7)
	box.z_index = 900 # over every table card
	_ephemeral_views[box] = true # not a card, keep the orphan sweep off it
	box.tree_exiting.connect(func(): _ephemeral_views.erase(box))
	_card_layer.add_child(box)
	special_ui.slam(box).tween_callback(ImpactFx.shake.bind(self, stamp_shake))
	box.position = BOARD_CENTER - box.pivot_offset
	box.rotation = randf_range(-0.22, -0.1)
	return box


func wait(seconds: float) -> void:
	if not is_inside_tree():
		return # the board is gone
	if headless:
		await get_tree().process_frame
	else:
		await get_tree().create_timer(seconds).timeout


func _zone_seat(zone: String) -> int:
	return zone.substr(5).to_int() if zone.begins_with("hand:") else -1


func _snapshot() -> Dictionary:
	# CardData -> "talon" | "discard" | "table" | "hand:<seat>" | "reserve:<seat>"
	var zones := {}
	for card in game.deck:
		zones[card] = "talon"
	for card in game.discard:
		zones[card] = "discard"
	for seat in game.num_players:
		for card in game.hands[seat]:
			zones[card] = "hand:%d" % seat
		for card in game.reserves[seat]:
			zones[card] = "reserve:%d" % seat
	for card in game.burned:
		zones[card] = "burned"
	for entry in game.stuck:
		zones[entry.card] = "stuck"
	for pair in game.table:
		zones[pair.attack] = "table"
		if pair.defense != null:
			zones[pair.defense] = "table"
	return zones


## The engine's actual refill order (Scramble/Turnabout can change seating).
func _refill_order() -> Array[int]:
	return game.last_refill_order


func _table_target_for(card: CardData) -> Dictionary:
	var count := game.table.size()
	for i in count:
		var j := _table_jitter(card)
		if game.table[i].attack == card:
			return {pos = table_slot_pos(i, count, false) + Vector2(j.x, j.y), angle = j.z, z = _table_z(i, false)}
		if game.table[i].defense == card:
			return {pos = table_slot_pos(i, count, true) + Vector2(j.x, j.y), angle = 0.14 + j.z, z = _table_z(i, true)}
	return {pos = BOARD_CENTER, angle = 0.0, z = 40} # bout already cleared: a brief flash at centre


func _draw_into_hand(seat: int) -> void:
	var hand: Array = game.hands[seat]
	for i in hand.size():
		var card: CardData = hand[i]
		if card_views.has(card):
			continue
		var view := _create_view(card) # spawns at the talon, or the reserve shelf
		card_views[card] = view
		_animate_to(view, hand_slot_pos(i, hand.size()), 0.0,
			_fit_scale(view, hand_card_height), refill_anim, i * 0.04)


func _grow_opponent_backs(seat: int) -> void:
	if seat == near_seat():
		return
	if not _opponent_backs.has(seat):
		_opponent_backs[seat] = []
	var backs: Array = _opponent_backs[seat]
	var wanted: int = game.hands[seat].size()
	var facing: float = seat_layout(seat).facing
	while backs.size() < wanted:
		backs.append(_new_back(talon_pos, 4))
	for i in backs.size():
		_animate_to(backs[i], _opponent_slot_pos(seat, i, wanted), facing,
			_fit_scale(backs[i], opponent_card_height * opp_scale()), refill_anim, 0.0)


func unbeaten_count() -> int:
	var count := 0
	for pair in game.table:
		if pair.defense == null:
			count += 1
	return count


# --------------------------------------------------------------------- layout

## True while the menu or the draft overlay blocks the board.
func table_blocked() -> bool:
	return menu_open or (hud.draft_overlay != null and hud.draft_overlay.visible)


func near_seat() -> int:
	return human_seat if human_seat >= 0 else 0


## "You", a Steam name, or "P<seat>" for bots.
func display_name(seat: int) -> String:
	if seat == human_seat:
		return "You"
	if seat < NetSession.seat_is_bot.size() and not NetSession.seat_is_bot[seat]:
		var name: String = NetSession.player_names[seat]
		if name != "":
			return name
	return "P%d" % seat


func seat_layout(seat: int) -> Dictionary:
	# origin: where the seat's cards sit. vertical: back row runs down. facing: rest angle.
	# Self is bottom-centre, opponents spread over an arc across the top.
	var relative := (seat - near_seat() + game.num_players) % game.num_players
	if relative == 0:
		return {origin = Vector2(960, 965), vertical = false, facing = 0.0, label_offset = Vector2(-45, -150)}
	var others := game.num_players - 1
	var t := 0.5 if others <= 1 else float(relative - 1) / float(others - 1)
	var theta := lerpf(-PI * 0.06, -PI * 0.94, t) # left edge -> over the top -> right edge
	var origin := Vector2(960.0 + cos(theta) * 780.0, 486.0 + sin(theta) * 360.0)
	var vertical := absf(cos(theta)) > 0.5
	return {
		origin = origin,
		vertical = vertical,
		facing = cos(theta) * (PI / 2.0),
		label_offset = Vector2(-40, -150) if vertical else Vector2(-45, 78),
	}


## Opponent fans tighten as the table fills.
func opp_scale() -> float:
	return clampf(4.0 / maxf(game.num_players - 1, 1), 0.34, 1.0)


# The hand is a fan on a circle of radius `hand_fan_radius`. Larger = flatter.
func _hand_fan_step(hand_size: int) -> float:
	# angle between cards, clamped so big hands fit
	var spacing := minf(hand_card_spacing, 1100.0 / maxf(hand_size, 1))
	return spacing / maxf(hand_fan_radius, 1.0)


func hand_slot_angle(index: int, hand_size: int) -> float:
	return (index - (hand_size - 1) * 0.5) * _hand_fan_step(hand_size)


func hand_slot_pos(index: int, hand_size: int) -> Vector2:
	var pivot: Vector2 = seat_layout(near_seat()).origin + Vector2(0, hand_fan_radius)
	var angle := hand_slot_angle(index, hand_size)
	return pivot + hand_fan_radius * Vector2(sin(angle), -cos(angle))


## `seat`'s hand in display order. A copy, so game.hands never depends on it.
func display_hand(seat: int) -> Array:
	var hand: Array = game.hands[seat].duplicate()
	if hand_sort == "suit":
		hand.sort_custom(func(a: CardData, b: CardData) -> bool:
			return [a.suit, a.rank] < [b.suit, b.rank])
	else:
		hand.sort_custom(func(a: CardData, b: CardData) -> bool:
			return [a.rank, a.suit] < [b.rank, b.suit])
	return hand


## Opponent fans are bunched tight to leave table room.
const OPP_FAN_STEP := 16.0

const OPP_FAN_MAX_SPAN := 170.0

func opp_spacing(hand_size: int) -> float:
	return minf(OPP_FAN_STEP, OPP_FAN_MAX_SPAN / maxf(hand_size - 1, 1)) * opp_scale()


func _opponent_slot_pos(seat: int, index: int, hand_size: int) -> Vector2:
	var layout := seat_layout(seat)
	var spacing := opp_spacing(hand_size)
	var span := spacing * maxf(hand_size - 1, 0)
	var offset := -span * 0.5 + index * spacing
	return layout.origin + (Vector2(0, offset) if layout.vertical else Vector2(offset, 0))


## Up to TABLE_ROW_MAX attacks per row, then a second row. Defences sit offset over
## the card they beat.
const TABLE_ROW_MAX := 6

func table_slot_pos(index: int, attack_count: int, is_defense: bool) -> Vector2:
	var spacing := 205.0
	var two_rows := attack_count > TABLE_ROW_MAX
	var row := 1 if index >= TABLE_ROW_MAX else 0
	var in_row := attack_count
	if two_rows:
		in_row = TABLE_ROW_MAX if row == 0 else attack_count - TABLE_ROW_MAX
	var col := index - row * TABLE_ROW_MAX
	var left := BOARD_CENTER.x - spacing * maxf(in_row - 1, 0) * 0.5
	var y := BOARD_CENTER.y - 12.0
	if two_rows:
		y = 425.0 if row == 0 else 670.0
	return Vector2(left + col * spacing, y) + (Vector2(42, 62) if is_defense else Vector2.ZERO)


## Small per-card offset and tilt, like a person put it down. Stable, visual only.
func _table_jitter(card: CardData) -> Vector3:
	var h := hash("%s%s%d" % [str(card), card.special, card.get_instance_id()])
	var jitter := Vector3(float(h % 13) - 6.0, float((h / 13) % 13) - 6.0, (float((h / 169) % 100) / 100.0 - 0.5) * 0.08)
	return jitter + _knocks.get(card, Vector3.ZERO)


# z bands: trump 1 < piles 5 < hand 10 < table (defence one above its attack)
func _table_z(index: int, is_defense: bool) -> int:
	return 20 + index * 2 + (1 if is_defense else 0)


## The reserve shelf: drafted cards, oldest (next drawn) on the left, each tilted a bit.
const SHELF_CARD_HEIGHT := 130.0

func _shelf_slot_pos(i: int) -> Vector2:
	return Vector2(110.0 + i * 58.0, 700.0)


func _shelf_tilt(card: CardData) -> float:
	return (float(hash(str(card) + card.special) % 100) / 100.0 - 0.5) * 0.14


## Spilt Samogon cards sit along the table's bottom-left edge.
func _stuck_slot_pos(i: int) -> Vector2:
	return table_drop_rect.position + Vector2(90.0 + i * 70.0, table_drop_rect.size.y - 95.0)


func _zone_pos(zone: String) -> Vector2:
	if zone.begins_with("hand:"):
		return seat_layout(zone.substr(5).to_int()).origin
	if zone.begins_with("reserve:"):
		return hud.reserve_label.position
	if zone == "discard":
		return discard_pos
	return talon_pos


func _face_up_layout() -> Array:
	# every card shown face up, with its target transform
	var layout: Array = []
	var hand: Array = display_hand(near_seat())
	for i in hand.size():
		layout.append({
			card = hand[i], pos = hand_slot_pos(i, hand.size()),
			rotation = hand_slot_angle(i, hand.size()), height = hand_card_height, z = 10 + i,
		})
	var attack_count := game.table.size()
	for i in attack_count:
		var pair: Dictionary = game.table[i]
		var aj := _table_jitter(pair.attack)
		layout.append({
			card = pair.attack, pos = table_slot_pos(i, attack_count, false) + Vector2(aj.x, aj.y),
			rotation = aj.z, height = table_card_height, z = _table_z(i, false),
		})
		if pair.defense != null:
			var dj := _table_jitter(pair.defense)
			layout.append({
				card = pair.defense, pos = table_slot_pos(i, attack_count, true) + Vector2(dj.x, dj.y),
				rotation = 0.14 + dj.z, height = table_card_height, z = _table_z(i, true),
			})
	# my reserve: a face-up shelf left of the hand
	if human_seat >= 0:
		var shelf: Array = game.reserves[human_seat]
		for i in shelf.size():
			layout.append({
				card = shelf[i], pos = _shelf_slot_pos(i), rotation = _shelf_tilt(shelf[i]),
				height = SHELF_CARD_HEIGHT, z = 5 + i,
			})
	for i in game.stuck.size():
		layout.append({
			card = game.stuck[i].card, pos = _stuck_slot_pos(i),
			rotation = -0.18, height = table_card_height * 0.85, z = 15,
		})
	if game.trump_card in game.deck:
		layout.append({
			card = game.trump_card, pos = talon_pos + Vector2(60, 0),
			rotation = PI * 0.5, height = talon_card_height, z = 1,
		})
	return layout


func _fit_scale(view: CardView, target_height: float) -> Vector2:
	return Vector2.ONE * (target_height / maxf(view.texture.get_height(), 1.0))


# ------------------------------------------------------------------ view sync

func resync() -> void:
	if game == null:
		return
	# input is live whenever the human has a move, so throw-ins can interleave
	waiting_for_human = not human_actions().is_empty()

	var layout := _face_up_layout()
	var shown := {}
	var spawned := 0
	for entry in layout:
		shown[entry.card] = true
		var view: CardView = card_views.get(entry.card)
		var delay := 0.0
		if view == null:
			view = _create_view(entry.card)
			card_views[entry.card] = view
			delay = spawned * 0.05
			spawned += 1
		view.z_index = entry.z
		# refreshed every sync, specials and statuses change
		dress(view, entry.card)
		var target_scale: Vector2 = Vector2.ONE \
			* (float(entry.height) / maxf(view.texture.get_height(), 1.0))
		_animate_to(view, entry.pos, entry.rotation, target_scale, move_duration, delay)

	# cards that shouldn't be face up any more: send them off
	for card in card_views.keys():
		if not shown.has(card):
			_animate_view_away(card)

	_sync_back_stack(_talon_stack, maxi(game.talon_count() - 1, 0),
		talon_pos, talon_card_height, -1)
	_sync_back_stack(_discard_stack, mini(game.discard.size(), 5),
		discard_pos, discard_card_height, 1)
	hud.talon_label.text = "TALON  ·  %d     TRUMP %s" % [game.talon_count(), SUIT_GLYPHS[game.trump_suit]]
	hud.discard_label.text = "DISCARD  ·  %d" % game.discard.size()
	_place_slots()
	_sync_opponents()

	input.rebuild_input_targets()
	hud.update_status()
	hud.update_buttons()
	hud.update_reserve_ui()
	for card in card_views:
		var view: CardView = card_views[card]
		if is_instance_valid(view):
			dress(view, card)
	_prune_orphan_card_views()
	special_ui.refresh()
	if not special_choice_actions().is_empty():
		special_ui.close_dossier() # its cards stay as chips, it mustn't cover the choice
	hud.rebuild_forge_modes()

	# _process drives the hand every frame, drop the settle tween so they don't fight
	for slot in input.hand_slots:
		stop_tween(slot.view)


## Everything a card's look depends on beyond suit/rank. Applied as soon as a view
## exists so nothing pops on arrival.
func dress(view: CardView, card: CardData) -> void:
	var suit_name: String = CardData.SUIT_NAMES[card.suit]
	if view.face_up and (view.suit != suit_name or view.rank != card.rank):
		view.setup(suit_name, card.rank, true) # Forge / Propaganda re-inked it
	view.set_special(card.special)
	view.set_trump_shimmer(card.suit == game.trump_suit)
	view.set_status(card.status)
	view.set_sticky(game.stuck.any(func(e): return e.card == card))


func _create_view(card: CardData) -> CardView:
	var view := instance_card()
	view.setup(CardData.SUIT_NAMES[card.suit], card.rank, true)
	dress(view, card)
	view.position = _view_start_pos(card)
	view.scale = Vector2.ONE * (talon_card_height / maxf(view.texture.get_height(), 1.0))
	view.z_index = 10
	_card_layer.add_child(view)
	return view


func _view_start_pos(card: CardData) -> Vector2:
	# fly new cards in from wherever they plausibly came from
	for i in game.table.size():
		if game.table[i].attack == card:
			return seat_layout(game.attacker).origin
		if game.table[i].defense == card:
			return seat_layout(game.defender).origin
	if _reserve_draws_this_action.has(card):
		return hud.reserve_label.position
	return talon_pos


func _sync_back_stack(stack: Array, wanted: int, base: Vector2,
		card_height: float, lean: int) -> void:
	wanted = clampi(wanted, 0, 12)
	while stack.size() < wanted:
		stack.append(_new_back(base, 5))
	while stack.size() > wanted:
		_fade_out_and_free(stack.pop_back())
	for i in stack.size():
		var back: CardView = stack[i]
		var back_scale := Vector2.ONE * (card_height / maxf(back.texture.get_height(), 1.0))
		_animate_to(back, base + Vector2(i * 1.6 * lean, -i * 1.9),
			0.0, back_scale, move_duration, 0.0)


func _sync_opponents() -> void:
	for seat in game.num_players:
		if seat == near_seat():
			hud.seat_labels[seat].visible = human_seat >= 0
			if human_seat >= 0:
				hud.update_seat_label(seat)
			continue

		if not _opponent_backs.has(seat):
			_opponent_backs[seat] = []
		var backs: Array = _opponent_backs[seat]
		while backs.size() > game.hands[seat].size():
			_fade_out_and_free(backs.pop_back())
		_grow_opponent_backs(seat)
		hud.update_seat_label(seat)


## Safety net at the end of every resync(): free any card sprite that no tracking
## structure knows about, so ghost cards can't pile up.
func _prune_orphan_card_views() -> void:
	var known := {}
	for view in card_views.values():
		known[view] = true
	for view in hud.draft_card_views.values():
		known[view] = true
	for view in _ephemeral_views:
		known[view] = true
	for back in _talon_stack:
		known[back] = true
	for back in _discard_stack:
		known[back] = true
	for backs in _opponent_backs.values():
		for back in backs:
			known[back] = true
	for child in _card_layer.get_children():
		if not known.has(child):
			child.queue_free()


# ---------------------------------------------------------------- card motion

func instance_card() -> CardView:
	return CARD_SCENE.instantiate()


func _new_back(pos: Vector2, z: int) -> CardView:
	var back := instance_card()
	back.setup("clubs", 6, false)
	back.position = pos
	back.z_index = z
	_card_layer.add_child(back)
	return back


func _animate_to(view: CardView, pos: Vector2, angle: float,
		target_scale: Vector2, duration: float, delay: float) -> void:
	stop_tween(view)
	if view.has_method("set_hover_tilt"):
		view.set_hover_tilt(0.0, 0.0) # drop hover tilt before flying
		view.set_lifted(false)
	var tween := create_tween().set_parallel(true) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(view, "position", pos, duration).set_delay(delay)
	tween.tween_property(view, "rotation", angle, duration).set_delay(delay)
	tween.tween_property(view, "scale", target_scale, duration).set_delay(delay)
	view.motion = tween


## Bend the card and back to flat over its flight, peaking early.
func _flex_in_flight(view: CardView, duration: float) -> void:
	if deal_bend == 0.0:
		return
	view.create_tween().tween_method(
		func(t: float): view.set_bend(sin(PI * sqrt(t)) * deal_bend), 0.0, 1.0, duration)


func is_tweening(view: CardView) -> bool:
	return view.motion != null and view.motion.is_running()


func stop_tween(view: CardView) -> void:
	if view.motion != null:
		view.motion.kill()
		view.motion = null


func _fade_out_and_free(node: CardView) -> void:
	stop_tween(node)
	_ephemeral_views[node] = true # already untracked by the caller, keep it off the orphan sweep
	var tween := create_tween().set_parallel(true)
	tween.tween_property(node, "modulate:a", 0.0, 0.22)
	tween.tween_property(node, "scale", node.scale * 0.7, 0.22)
	tween.chain().tween_callback(func():
		_ephemeral_views.erase(node)
		node.queue_free())


## Fly a played card in a little oversized, slap it down, then hit the table.
func _animate_land(view: CardView, card: CardData, slot: Dictionary) -> void:
	var rest := _fit_scale(view, table_card_height)
	var fly := play_anim * 0.75
	_animate_to(view, slot.pos, slot.angle, rest * land_lift, fly, 0.0)
	var tween: Tween = view.motion
	tween.chain().tween_property(view, "scale", rest, play_anim - fly) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(_on_card_landed.bind(card, view))


func _on_card_landed(card: CardData, view: CardView) -> void:
	if headless or not is_instance_valid(view):
		return
	var pair := game.table.filter(func(p): return p.attack == card or p.defense == card)
	var beaten: CardData = pair[0].attack if not pair.is_empty() and pair[0].defense == card else null
	var heavy := beaten != null and (card.suit == game.trump_suit or card.special == &"joker")
	Sfx.deal(3.0 if heavy else 0.0)
	var size := view.texture.get_size() * view.scale * 0.8
	ImpactFx.dust(_card_layer, view.position, view.rotation, size, view.z_index - 1, land_dust)
	if beaten != null:
		_knock(beaten, view.position)
	for other in card_views:
		if other != card and other != beaten:
			_jostle(card_views[other], view.position)
	if heavy:
		ImpactFx.shake(self, heavy_shake)
		ImpactFx.hit_stop(get_tree(), heavy_hit_stop)


## Shove a beaten attack card away from what hit it. Kept in its jitter so it stays askew.
func _knock(card: CardData, from: Vector2) -> void:
	var view: CardView = card_views.get(card)
	if view == null:
		return
	var away := (view.position - from).normalized()
	var turn := knock_turn * (1.0 if away.x < 0.0 else -1.0)
	_knocks[card] = _knocks.get(card, Vector3.ZERO) + Vector3(away.x * knock_px, away.y * knock_px, turn)
	var slot := _table_target_for(card)
	_animate_to(view, slot.pos, slot.angle, view.scale, 0.12, 0.0)


## Bump a nearby table card out and let it settle back.
func _jostle(view: CardView, from: Vector2) -> void:
	if not is_instance_valid(view) or is_tweening(view) or input.hand_slots.any(func(s): return s.view == view):
		return
	var offset := view.position - from
	var reach := table_card_height * 1.3
	if offset.length() > reach:
		return
	var home := view.position
	var push := offset.normalized() * jostle_px * (1.0 - offset.length() / reach)
	var tween := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(view, "position", home + push, 0.05)
	tween.tween_property(view, "position", home, 0.22)
	view.motion = tween


## Clear a beaten table like a hand would: sweep into a pile, flip face-down,
## slide onto the discard. Returns the duration.
func _sweep_to_discard(cards: Array[CardData]) -> float:
	var gather := Vector2(discard_pos.x - 320.0, BOARD_CENTER.y)
	var sweep := clear_anim * 0.8
	var edge := 0.09
	var views: Array[CardView] = []
	for card in cards:
		var view: CardView = card_views.get(card)
		if view != null:
			card_views.erase(card)
			views.append(view)
	if views.is_empty():
		return 0.0
	var min_x: float = views.map(func(v): return v.position.x).min()
	var max_delay := 0.0
	for i in views.size():
		var view := views[i]
		_ephemeral_views[view] = true # exempt from the orphan sweep while it flies
		stop_tween(view)
		if view.has_method("set_hover_tilt"):
			view.set_hover_tilt(0.0, 0.0)
		var delay := (view.position.x - min_x) / 1400.0 * 0.3
		max_delay = maxf(max_delay, delay)
		var full_x := view.scale.x
		var t := view.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		t.tween_interval(delay)
		t.tween_property(view, "position", gather + Vector2(i * 3.0, -i * 2.0), sweep)
		t.parallel().tween_property(view, "rotation", randf_range(-0.08, 0.08), sweep)
		t.tween_property(view, "scale:x", 0.0, edge).set_ease(Tween.EASE_IN) # up on its edge
		t.tween_callback(func():
			var back := _new_back(view.position, view.z_index)
			back.rotation = view.rotation
			back.scale = Vector2(0.0, view.scale.y)
			_ephemeral_views[back] = true
			_ephemeral_views.erase(view)
			view.queue_free()
			var bt := back.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			bt.tween_property(back, "scale:x", full_x, edge) # ...and down, face-down
			var land := _fit_scale(back, discard_card_height)
			bt.tween_property(back, "position", discard_pos, clear_anim)
			bt.parallel().tween_property(back, "rotation", 0.0, clear_anim)
			bt.parallel().tween_property(back, "scale", land, clear_anim)
			bt.tween_callback(func():
				_ephemeral_views.erase(back)
				back.queue_free()))
	return max_delay + sweep + edge * 2.0 + clear_anim


func _animate_view_away(card: CardData) -> void:
	var view: CardView = card_views.get(card)
	if view == null:
		return # passed through the table without ever rendering
	card_views.erase(card)
	_ephemeral_views[view] = true # mid-fade, keep it off the orphan sweep
	var destination := talon_pos
	var destination_angle := 0.0
	if card in game.discard:
		destination = discard_pos
	else:
		for seat in game.num_players:
			if seat != near_seat() and card in game.hands[seat]:
				destination = seat_layout(seat).origin
				destination_angle = seat_layout(seat).facing
				break
	stop_tween(view)
	var tween := create_tween().set_parallel(true) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(view, "position", destination, clear_anim)
	tween.tween_property(view, "rotation", destination_angle, clear_anim)
	tween.tween_property(view, "scale", view.scale * 0.6, clear_anim)
	tween.tween_property(view, "modulate:a", 0.0, clear_anim)
	tween.chain().tween_callback(func():
		_ephemeral_views.erase(view)
		view.queue_free())


const burn_beat := 0.8

const GLINT_COLOR := Color(0.85, 0.95, 1.0, 0.9)

## A card leaving the game burns where it is, on its own view or a temporary one.
## Glass shatters instead, with a burst of glitter and a little jolt.
func _animate_burn(card: CardData, from_zone: String) -> void:
	var view: CardView = card_views.get(card)
	if view != null:
		card_views.erase(card)
	else:
		view = instance_card()
		view.setup(CardData.SUIT_NAMES[card.suit], card.rank, true)
		dress(view, card)
		view.position = _zone_pos(from_zone)
		view.scale = Vector2.ONE * (table_card_height / maxf(view.texture.get_height(), 1.0))
		_card_layer.add_child(view)
	stop_tween(view)
	view.z_index = 40
	_ephemeral_views[view] = true
	var tween := create_tween()
	if card.special == &"glass":
		tween.tween_method(view.set_shatter, 0.0, 1.0, burn_beat * 0.7)
		var size := view.texture.get_size() * view.scale * 0.7
		ImpactFx.dust(_card_layer, view.position, view.rotation, size, 41, 36, GLINT_COLOR)
		ImpactFx.shake(self, heavy_shake * 0.6)
	else:
		tween.tween_method(view.set_burn, 0.0, 1.0, burn_beat)
	await tween.finished
	_ephemeral_views.erase(view)
	if is_instance_valid(view):
		view.queue_free()


## A card moved by a special (Sift, Cull, Holdout, Palm...). Slower than a normal
## play, with a gold flash, so it reads as "a special did this".
func _animate_special_move(card: CardData, from_zone: String, to_zone: String) -> void:
	var to_near_hand := to_zone == "hand:%d" % near_seat()
	var existing: CardView = card_views.get(card)

	if existing != null and not to_near_hand:
		# headed somewhere it shouldn't show face up: fade it and stop tracking it
		_animate_view_away(card)
		return
	if existing == null and to_zone.begins_with("hand:") and not to_near_hand:
		# face-down into someone else's hand: a back makes the trip
		var back := _new_back(_zone_pos(from_zone), 30)
		back.scale = _fit_scale(back, talon_card_height)
		_ephemeral_views[back] = true
		var trip := back.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		trip.tween_property(back, "position", _zone_pos(to_zone), special_move_anim)
		trip.tween_property(back, "modulate:a", 0.0, 0.15)
		trip.tween_callback(func():
			_ephemeral_views.erase(back)
			back.queue_free())
		return

	var view: CardView = existing
	var ephemeral := view == null and not to_near_hand
	if view == null:
		view = instance_card()
		view.setup(CardData.SUIT_NAMES[card.suit], card.rank, true)
		dress(view, card)
		view.position = _zone_pos(from_zone)
		view.scale = Vector2.ONE * (talon_card_height / maxf(view.texture.get_height(), 1.0))
		view.z_index = 30
		_card_layer.add_child(view)
		if to_near_hand:
			card_views[card] = view # keep tracking, resync() takes over
	stop_tween(view)
	var target_scale := _fit_scale(view, hand_card_height if to_near_hand else talon_card_height)
	var tween := create_tween().set_parallel(true) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(view, "position", _zone_pos(to_zone), special_move_anim)
	tween.tween_property(view, "scale", target_scale, special_move_anim)
	view.motion = tween

	var flash := create_tween()
	flash.tween_property(view, "modulate", Color(1.6, 1.35, 0.5), special_move_anim * 0.35)
	flash.tween_property(view, "modulate", Color.WHITE, special_move_anim * 0.65)

	if ephemeral:
		_ephemeral_views[view] = true
		await tween.finished
		_ephemeral_views.erase(view)
		if is_instance_valid(view):
			view.queue_free()
