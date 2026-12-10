class_name BoardNet
extends Node
## Multiplayer sync. Singleplayer and the MP host are the authority: they apply
## moves and broadcast them. Clients send moves to the host and only apply what it
## broadcasts back. Same seed + same moves in order = identical boards.

var board: Board

var _incoming_requests: Array = [] # host: player requests in arrival order
var _draining_requests := false
var incoming_acts := {} # client: move number -> wire
var _draining_acts := false
var action_log: Array = [] # every move this game (wire form), for rejoins
var pending_wire := {} # client: our move, not yet confirmed
var _asked_from := -1 # client: where we last asked the host to resend from
var last_host_key := 0
var applied_wire := {} # the last applied move, described before applying
var _net_trace := "--net-trace" in OS.get_cmdline_user_args() # print every move + fingerprint
var _test_desync_at := -1 # test: corrupt our board after move n

## The host is the truth: a drifted player rebuilds from the host's log. Only repeated
## failures send them to the menu.
var _rebuilds := 0
var _rebuilding := false


func _init(owner_board: Board) -> void:
	board = owner_board


## Every multiplayer message lands here. Moves are queued and applied one at a time
## so applies never interleave.
func on_net_message(sender: int, msg: Dictionary) -> void:
	var from_host := sender == Net.host_key()
	match str(msg.get("t", "")):
		"ready":
			if board.is_authority(): board.pregame.host_on_ready(sender, msg)
		"ready_state":
			if from_host:
				for seat in msg.get("seats", []):
					board.pregame.ready_seats[int(seat)] = true
				board.pregame.refresh_rows()
		"start":
			if from_host: board.pregame.client_on_start(msg.get("botified", []))
		"sync":
			if from_host: _client_on_sync(msg)
		"req":
			if board.is_authority():
				var seat := seat_of(sender, msg)
				if seat >= 0:
					_incoming_requests.append({wire = msg.get("w", {}), seat = seat, from = sender})
					if not _draining_requests:
						_drain_incoming_requests()
		"act":
			if from_host: _queue_acts(int(msg.get("n", -1)), [msg.get("w", {})])
		"resync": # a player drifted: send the whole log
			if board.is_authority():
				Net.send_to(sender, {t = "sync", rebuild = true, botified = board.pregame.botified,
					bots = NetSession.seat_is_bot, log = action_log})
		"need":
			if board.is_authority():
				var start := clampi(int(msg.get("from", 0)), 0, action_log.size())
				Net.send_to(sender, {t = "fill", from = start, log = action_log.slice(start)})
		"fill":
			if from_host: _queue_acts(int(msg.get("from", 0)), msg.get("log", []))
		"seat":
			if from_host: set_seat_bot(int(msg.get("seat", -1)), bool(msg.get("bot", true)))
		"host": # new host: line move logs up
			if from_host: _client_on_new_host(sender, int(msg.get("n", 0)))
		"nack": # the host refused our move
			if from_host and board.awaiting_ack:
				board.awaiting_ack = false
				pending_wire = {}
				if not board.busy:
					board.resync()
		"extra": # moves the new host missed
			if board.is_authority(): _host_on_extra(int(msg.get("from", 0)), msg.get("log", []))


## Late join / rejoin / gap: replay the host's whole move log instantly.
func _client_on_sync(msg: Dictionary) -> void:
	var bots: Array = msg.get("bots", [])
	for seat in mini(bots.size(), NetSession.seat_is_bot.size()):
		NetSession.seat_is_bot[seat] = bool(bots[seat])
	NetSession.seat_is_bot[board.human_seat] = false
	var log: Array = msg.get("log", [])
	if msg.get("rebuild", false):
		_rebuilding = false
		board.clear_board()
		board.new_game(log)
		print("[net] rebuilt from the host's %d moves" % log.size())
		if board.headless:
			run_client_autoplay.call_deferred()
		return
	if not board.pregame.started:
		board.pregame.started = true
		board.pregame.botified = msg.get("botified", [])
		if log.is_empty():
			board.pregame.run_countdown() # the host is just dealing, start like everyone else
			return
		if is_instance_valid(board.pregame.overlay):
			board.pregame.overlay.queue_free()
		board.new_game(log)
		return
	_queue_acts(0, log) # already playing: fill in what we're missing


## If the host never answers, unstick our input instead of freezing.
func await_ack(action: Dictionary) -> void:
	await get_tree().create_timer(6.0).timeout # real seconds, even headless
	if not is_inside_tree():
		return
	if board.awaiting_ack:
		push_warning("[net] host never answered a %s" % action.type)
		board.awaiting_ack = false
		if not board.busy: # mid-animation, its own resync settles it
			board.resync()


func _drain_incoming_requests() -> void:
	_draining_requests = true
	while not _incoming_requests.is_empty():
		while board.busy and is_inside_tree(): # resolve against a settled state
			await get_tree().process_frame
		if not is_inside_tree():
			return
		var entry: Dictionary = _incoming_requests.pop_front()
		var action := resolve_wire_action(entry.wire, entry.seat)
		if action.is_empty():
			# stale or illegal: tell them now so their card goes home
			Net.send_to(entry.from, {t = "nack", w = entry.wire})
			continue
		board.turn_epoch += 1 # a network move pre-empts the bot loop too
		if await board.apply_and_animate(action):
			broadcast_applied(action)
		else:
			Net.send_to(entry.from, {t = "nack", w = entry.wire})
	_draining_requests = false
	board.run_bot_turns()


## Host -> everyone: the move, its number, and a state fingerprint to catch drift.
func broadcast_applied(_action: Dictionary) -> void:
	var wire := applied_wire.duplicate() # described before applying
	action_log.append(wire)
	var sent := wire.duplicate()
	sent["fp"] = _state_fingerprint()
	if _net_trace:
		print("[trace] n=%d %s fp=%d | %s" % [action_log.size() - 1, wire, sent.fp, state_debug()])
	Net.broadcast({t = "act", n = action_log.size() - 1, w = sent})


## Client: numbered moves from the host, applied in order. A gap asks for a resend.
func _queue_acts(first: int, wires: Array) -> void:
	if first < 0 or board.game == null or _rebuilding:
		return
	for i in wires.size():
		var n := first + i
		if n >= action_log.size():
			incoming_acts[n] = wires[i]
	drain_incoming_acts()


func drain_incoming_acts() -> void:
	if _draining_acts or board.game == null:
		return
	_draining_acts = true
	while true:
		var n := action_log.size()
		if not incoming_acts.has(n):
			if not incoming_acts.is_empty() and _asked_from != n:
				_asked_from = n # missed one: ask from here
				Net.send_to_host({t = "need", from = n})
			break
		while board.busy and is_inside_tree():
			await get_tree().process_frame
		if not is_inside_tree():
			return
		var wire: Dictionary = incoming_acts[n]
		incoming_acts.erase(n)
		var seat: int = int(wire.get("player", -1))
		var action := resolve_wire_action(wire, seat)
		if seat == board.human_seat:
			board.awaiting_ack = false
			pending_wire = {}
		if action.is_empty():
			push_error("[net] DESYNC: can't apply move %d %s | %s" % [n, wire, state_debug()])
			bail_desync()
			return
		var clean := wire.duplicate()
		clean.erase("fp")
		action_log.append(clean)
		await board.apply_and_animate(action)
		if n == _test_desync_at and not board.game.discard.is_empty():
			board.game.discard.pop_back() # test hook: desync on purpose
			_test_desync_at = -1
		if _net_trace:
			print("[trace] n=%d %s fp=%d | %s" % [n, clean, _state_fingerprint(), state_debug()])
		if wire.has("fp") and int(wire.fp) != _state_fingerprint():
			push_error("[net] DESYNC after move %d %s: host fp=%d mine=%d | %s" % [
				n, wire, int(wire.fp), _state_fingerprint(), state_debug()])
			bail_desync()
			return
	_draining_acts = false


func bail_desync() -> void:
	_draining_acts = false
	incoming_acts.clear()
	_rebuilds += 1
	if board.is_authority() or _rebuilds > 3 or not Net.host_reachable():
		board.on_disconnected_unexpectedly("Lost sync with the host. Back to the menu.")
		return
	push_warning("[net] out of sync - rebuilding from the host's moves (try %d)" % _rebuilds)
	_rebuilding = true # moves arriving meanwhile are in the rebuild
	board.awaiting_ack = false
	pending_wire = {}
	Net.send_to_host({t = "resync"})


## Sender -> seat: Steam ID or ENet peer. On LAN the seat comes in "ready".
func seat_of(key: int, msg: Dictionary = {}) -> int:
	var seat := NetSession.seat_steam_id.find(key) if Net.mode == Net.Mode.STEAM else NetSession.seat_peer_id.find(key)
	if seat < 0 and Net.mode == Net.Mode.LAN and msg.has("seat"):
		seat = int(msg.seat)
		if seat >= 0 and seat < NetSession.seat_peer_id.size():
			NetSession.seat_peer_id[seat] = key
	return seat


## Switch a seat between person and bot. The host decides and tells everyone.
func set_seat_bot(seat: int, bot: bool) -> void:
	if seat < 0 or seat >= NetSession.seat_is_bot.size() or seat == board.human_seat and bot:
		return
	if NetSession.seat_is_bot[seat] == bot:
		return
	NetSession.seat_is_bot[seat] = bot
	var who := NetSession.player_names[seat] if NetSession.player_names[seat] != "" else "P%d" % seat
	var line := "%s left, a bot took their seat" % who if bot else "%s is back" % who
	board.hud.flash_effect([line])
	print("[net] seat %d: %s" % [seat, line])
	if board.game != null:
		board.hud.update_seat_label(seat)
	if board.is_authority():
		Net.broadcast({t = "seat", seat = seat, bot = bot})
		board.turn_epoch += 1
		board.run_bot_turns()


## Host: someone left. Before the start they're unready, mid-game a bot takes over.
func on_member_left(key: int) -> void:
	if not board.is_authority():
		return
	var seat := seat_of(key)
	if seat < 0 or seat == board.human_seat:
		return
	if not board.pregame.started:
		board.pregame.ready_seats.erase(seat)
		board.pregame.refresh_rows()
		return
	set_seat_bot(seat, true)


## The host left and Steam picked a new owner. Everyone has the full game, so play
## continues: the new host bots the old host's seat and lines up move logs.
func on_host_changed(new_key: int) -> void:
	var old_seat := seat_of(last_host_key)
	last_host_key = new_key
	if board.game == null or not Net.is_host():
		if not pending_wire.is_empty(): # our move went to the old host: resend
			Net.send_to_host({t = "req", w = pending_wire})
		return
	print("[net] host left - taking over at move %d" % action_log.size())
	board.hud.flash_effect(["The host left. You're hosting now."])
	_draining_acts = false
	incoming_acts.clear()
	Net.broadcast({t = "host", n = action_log.size()})
	if old_seat >= 0:
		set_seat_bot(old_seat, true)
	if not pending_wire.is_empty(): # our move was never confirmed: apply it ourselves
		var action := resolve_wire_action(pending_wire, board.human_seat)
		pending_wire = {}
		board.awaiting_ack = false
		if not action.is_empty():
			await board.perform(action)
	board.run_bot_turns()


## Client after a host change: catch up, or hand the new host moves it missed.
func _client_on_new_host(_host: int, host_n: int) -> void:
	_asked_from = -1
	if action_log.size() > host_n:
		Net.send_to_host({t = "extra", from = host_n, log = action_log.slice(host_n)})
	elif action_log.size() < host_n:
		Net.send_to_host({t = "need", from = action_log.size()})


## New host: apply moves the old host had already validated but we never got.
func _host_on_extra(from: int, wires: Array) -> void:
	for i in wires.size():
		if from + i != action_log.size():
			continue # already have it
		while board.busy and is_inside_tree():
			await get_tree().process_frame
		if not is_inside_tree():
			return
		var action := resolve_wire_action(wires[i], int(wires[i].get("player", -1)))
		if action.is_empty():
			push_error("[net] can't take over move %d %s" % [from + i, wires[i]])
			return
		if await board.apply_and_animate(action):
			broadcast_applied(action)


## Cheap order-sensitive hash of the state every peer must agree on.
func _state_fingerprint() -> int:
	var parts: Array = [
		board.game.attacker, board.game.defender, board.game.phase,
		board.game.deck.size(), board.game.discard.size(), board.game.attack_limit,
	]
	parts.append_array(board.game.is_out)
	parts.append_array(board.game.finish_order)
	parts.append(board.game.passed.keys().size())
	for pair in board.game.table:
		parts.append("%d%s" % [pair.attack.suit * 100 + pair.attack.rank, pair.attack.special])
		parts.append("-" if pair.defense == null else "%d%s" % [pair.defense.suit * 100 + pair.defense.rank, pair.defense.special])
	for hand in board.game.hands:
		var ranks: Array = []
		for c in hand:
			ranks.append("%d%s" % [c.suit * 100 + c.rank, c.special]) # specials too, same-looking cards can differ
		ranks.sort()
		parts.append(ranks)
	return str(parts).hash()


func state_debug() -> String:
	var sizes: Array = []
	for hand in board.game.hands:
		sizes.append(hand.size())
	return "atk=%d def=%d phase=%d talon=%d discard=%d out=%s finish=%s hands=%s table=%d" % [
		board.game.attacker, board.game.defender, board.game.phase, board.game.deck.size(), board.game.discard.size(),
		board.game.is_out, board.game.finish_order, sizes, board.game.table.size()]


## Headless test hook: plays our seat like a bot, through the normal perform() path.
func run_client_autoplay() -> void:
	var quit_after := -1
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--desync-at="):
			_test_desync_at = int(str(a).get_slice("=", 1))
		if str(a).begins_with("--lan-quit-after="):
			quit_after = int(str(a).get_slice("=", 1))
	var moves := 0
	while board.game == null:
		await board.wait(0.05) # a guest's board only exists once the host lets it in
	var run_id := board.game_id
	while board.game != null and not board.game.is_finished():
		if run_id != board.game_id:
			return
		if board.input_locked() or _draining_acts or not incoming_acts.is_empty():
			await board.wait(0.02)
			continue
		var only_this_seat: Array = []
		for seat in board.game.num_players:
			if seat != board.human_seat:
				only_this_seat.append(seat)
		var action := Bot.pick(board.game, only_this_seat)
		if action.is_empty():
			await board.wait(0.02)
			continue
		await board.perform(action)
		moves += 1
		if moves == quit_after:
			print("[lan] seat %d walking out after %d moves" % [board.human_seat, moves])
			get_tree().quit()
			return
		if board.is_authority():
			# a real host does this in submit()
			board.run_bot_turns()


## Actions hold CardData refs, which mean nothing on other peers. Wire form is suit/rank.
func action_to_wire(action: Dictionary) -> Dictionary:
	var wire := {type = action.type, player = action.player}
	if action.get("card") != null:
		wire.suit = action.card.suit
		wire.rank = action.card.rank
		if action.card.special != &"":
			wire.sp = str(action.card.special) # draft offers can share suit + rank
		# which copy: Forge/Propaganda can leave twins in a hand, and hand order matches
		# on every peer
		var at: int = board.game.hands[action.player].find(action.card) if action.player >= 0 else -1
		if at >= 0:
			wire.hi = at
	if action.has("target"):
		wire.target = action.target
	return wire


## Turn a wire action back into a real legal action on this peer. Doubles as
## validation: stale or fake actions match nothing.
func resolve_wire_action(wire: Dictionary, seat: int) -> Dictionary:
	if seat < 0 or board.game == null:
		return {}
	for candidate in board.game.get_legal_actions(seat):
		if candidate.type != wire.get("type"):
			continue
		if candidate.get("target", -1) != wire.get("target", -1):
			continue
		var wants_card: bool = wire.has("suit")
		if candidate.has("card") != wants_card:
			continue
		if wants_card and (candidate.card.suit != wire.suit or candidate.card.rank != wire.rank):
			continue
		if wants_card and str(candidate.card.special) != str(wire.get("sp", "")):
			continue # same suit + rank, different special
		if wire.has("hi") and board.game.hands[seat].find(candidate.card) != int(wire.hi):
			continue # the other copy of a forged card
		return candidate
	return {}
