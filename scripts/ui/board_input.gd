class_name BoardInput
extends Node
## Mouse and touch: dragging cards to the table, hovering the hand, long-press info.

## Touch: hold a card still for LONG_PRESS to see its info. Letting go there
## puts it back, it never plays.
const LONG_PRESS := 0.35
const LONG_PRESS_SLOP := 24.0 ## finger wander allowed
const PLAYABLE_RISE := 16.0

var board: Board
var hand_slots: Array = []
var open_attack_views: Array = [] # unbeaten attacks
var drag := {}
var hovered_view: Node = null
var touch := Display.touch()
var press_at := -1.0 # -1 = no finger down
var _press_pos := Vector2.ZERO
var _long_pressed := false


func _init(owner_board: Board) -> void:
	board = owner_board


## Hand cards ease onto their fan slots every frame, the hovered one lifts.
func _process(_delta: float) -> void:
	update_draft_hover()
	if hand_slots.is_empty():
		return

	var mouse := mouse_pos()
	var dragging: bool = not drag.is_empty()

	if dragging and is_instance_valid(drag.view) and not drag.get("dropped", false):
		var dragged: CardView = drag.view
		dragged.global_position = dragged.global_position.lerp(
			mouse - drag.grab_offset, board.drag_follow)
		if dragged.has_method("set_hover_tilt"):
			dragged.set_hover_tilt(0.0, 0.0) # flatten as it lifts off
			dragged.set_lifted(true, board.drag_follow)
		dragged.z_index = 100

	# Hover works all game. Cards a move is animating are left to their tween.
	var interactive: bool = not dragging and not board.awaiting_ack and not board.table_blocked() \
		and (not touch or press_at >= 0.0)
	# the hovered card keeps hover over its whole drawn area
	var prev := hovered_view
	hovered_view = null
	var prev_for_sound := prev
	if interactive:
		if is_instance_valid(prev) and hand_slots.any(func(sl): return sl.view == prev) and card_hit(prev, mouse):
			hovered_view = prev
		else:
			for i in range(hand_slots.size() - 1, -1, -1):
				# a slot can point at a freed view mid-animation
				if is_instance_valid(hand_slots[i].view) and hand_slot_rect(hand_slots[i]).has_point(mouse):
					hovered_view = hand_slots[i].view
					break

	if hovered_view != null and hovered_view != prev_for_sound \
			and hand_slots.any(func(sl): return sl.view == hovered_view and lifts(sl)):
		Sfx.hover()

	# ease every hand card onto its fan slot each frame
	for idx in hand_slots.size():
		var slot: Dictionary = hand_slots[idx]
		if not is_instance_valid(slot.view):
			continue # stale entry, next resync fixes it
		var view: CardView = slot.view
		if dragging and view == drag.view:
			continue
		if board.is_tweening(view):
			continue # mid-animation, the tween owns it
		if view.held:
			continue # waiting on the table for the move to land
		var raised: bool = view == hovered_view and lifts(slot)
		# lift straight off the arc
		var lift := Vector2(sin(slot.home_angle), -cos(slot.home_angle)) * board.hover_raise
		var goal: Vector2 = slot.home_pos + (lift if raised else Vector2.ZERO)
		if interactive and slot.playable and not raised:
			goal += lift * (PLAYABLE_RISE / board.hover_raise) # playable cards ride higher
		var target_angle: float = slot.home_angle
		var tilt_x := 0.0
		var tilt_y := 0.0
		if raised:
			var lean_x := clampf((mouse.x - view.global_position.x) / 110.0, -1.0, 1.0)
			var lean_y := clampf((mouse.y - view.global_position.y) / 150.0, -1.0, 1.0)
			target_angle = deg_to_rad(board.hover_tilt) * lean_x
			# perspective tilt toward the cursor
			tilt_x = deg_to_rad(board.hover_3d) * -lean_y
			tilt_y = deg_to_rad(board.hover_3d) * lean_x
			# slow idle drift, phase-offset per card
			var t := Time.get_ticks_msec() * 0.001
			goal += Vector2(sin(t * 1.7 + idx), cos(t * 2.3 + idx)) * board.hover_float
			tilt_x += sin(t * 1.3 + idx) * 0.012
			tilt_y += cos(t * 1.1 + idx) * 0.012
		view.global_position = view.global_position.lerp(goal, board.hand_follow)
		view.scale = view.scale.lerp(
			slot.home_scale * (board.hover_scale if raised else 1.0), board.hand_follow)
		view.rotation = lerp_angle(view.rotation, target_angle, board.hand_follow)
		if view.has_method("set_hover_tilt"):
			view.set_hover_tilt(tilt_x, tilt_y, board.hand_follow)
			view.set_lifted(raised, board.hand_follow)
		view.z_index = 60 if raised else 10 + idx


func _input(event: InputEvent) -> void:
	# the CRT autoload re-sends mouse events warped. Only act on the warped copy
	if event is InputEventMouse and CRT.active() and not event.has_meta("crt"):
		return
	# a release always ends a drag, even over a button
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			press_at = Time.get_ticks_msec() / 1000.0
			_press_pos = mouse_pos()
			_long_pressed = false
		else:
			press_at = -1.0
			if _long_pressed and board.hud.draft_overlay.visible:
				get_viewport().set_input_as_handled() # an info hold never picks a draft card
	if not drag.is_empty() and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		get_viewport().set_input_as_handled()
		_end_drag()


func _unhandled_input(event: InputEvent) -> void:
	if board.game != null and board.game.is_finished():
		if event is InputEventKey and event.pressed and event.keycode in \
			[KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			board.restart()
		return
	if event.is_action_pressed("ui_cancel"):
		board.hud.close_menu() if board.menu_open else board.hud.open_menu()
		return
	# cards can be picked up any time, even mid-animation. The drop checks legality
	if board.table_blocked() or board.awaiting_ack:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var targets := board.hud.choice_target_seats() if board.waiting_for_human else {}
			for seat in targets:
				if board.hud.seat_click_rect(seat).has_point(mouse_pos()):
					board.submit(targets[seat])
					return
			_begin_drag()
		else:
			_end_drag()


func holding() -> bool:
	if press_at < 0.0 or mouse_pos().distance_to(_press_pos) > LONG_PRESS_SLOP:
		return false
	if Time.get_ticks_msec() / 1000.0 - press_at >= LONG_PRESS:
		_long_pressed = true
	return _long_pressed


## Mouse in board space through the CRT warp. Never use get_global_mouse_position().
func mouse_pos() -> Vector2:
	return CRT.warp(board.get_global_mouse_position())


func _begin_drag() -> void:
	if not drag.is_empty():
		return
	var mouse := mouse_pos()
	for i in range(hand_slots.size() - 1, -1, -1):
		var slot: Dictionary = hand_slots[i]
		var hit := card_hit(slot.view, mouse) if slot.view == hovered_view else hand_slot_rect(slot).has_point(mouse)
		if lifts(slot) and hit:
			board.stop_tween(slot.view)
			drag = {
				view = slot.view, card = slot.card, home_pos = slot.home_pos,
				grab_offset = mouse - slot.view.global_position,
			}
			slot.view.z_index = 100
			board.special_ui.close_dossier()
			return


func _end_drag() -> void:
	if drag.is_empty() or drag.get("dropped", false):
		return
	var mouse := mouse_pos()
	# dropped while a bot's card is landing: hold it and play it once things settle,
	# or send it home if it's no longer legal
	if board.input_locked():
		drag.dropped = true
		var held: Dictionary = drag
		while (board.input_locked()) and is_same(drag, held):
			await get_tree().process_frame
		if not is_same(drag, held):
			return # a restart dropped it meanwhile
	if board.game.phase == DurakGame.Phase.SPECIAL_CHOICE:
		var picks := board.special_choice_actions().filter(func(a): return a.get("card") == drag.card)
		var picked: CardView = drag.view
		drag = {}
		if is_instance_valid(picked):
			picked.z_index = 0
		if picks.size() == 1:
			board.submit(picks[0])
		elif picks.size() > 1: # Forge source: rank or suit?
			board.hud.forge_pick = picks[0].card
			board.hud.rebuild_forge_modes()
		return
	var actions := board.human_actions()
	# released over the hand = changed your mind, never a play
	if _over_hand(mouse):
		actions = []

	# 1. dropped on an unbeaten attack: beat it (or Rebound it). Defence commits at once.
	for open_attack in open_attack_views:
		if view_rect(open_attack.view).grow(14).has_point(mouse):
			for kind in ["defend", "rebound"]:
				for action in actions:
					if action.type == kind and action.card == drag.card and action.target == open_attack.table_index:
						_hold_dropped()
						board.submit(action)
						return

	# 2. defender, free table space or the pass slot: pass it on. Drops near table
	# cards that can't beat them just go home.
	var on_pass_slot := board.hud.deflect_strip.visible and board.hud.deflect_strip.get_global_rect().has_point(mouse)
	if on_pass_slot or (board.table_drop_rect.has_point(mouse) and not _over_table_card(mouse)):
		for action in actions:
			if action.type == "deflect" and action.card == drag.card:
				_hold_dropped()
				board.submit(action)
				return

	# 3. attackers: anywhere on the table
	if board.table_drop_rect.has_point(mouse):
		for action in actions:
			if action.type == "attack" and action.card == drag.card:
				_hold_dropped()
				board.play_local(action)
				return

	# 4. no valid target: glide home
	var view: CardView = drag.view
	drag = {}
	if is_instance_valid(view):
		view.z_index = 0


## A dropped card stays put until the move lands, or the fan would pull it back
## while the client waits on the host (rubber banding).
func _hold_dropped() -> void:
	if is_instance_valid(drag.view):
		drag.view.held = true


func _over_hand(point: Vector2) -> bool:
	for slot in hand_slots:
		if is_instance_valid(slot.view) and point.y >= hand_slot_rect(slot).position.y:
			return true
	return false


func _over_table_card(point: Vector2) -> bool:
	for pair in board.game.table:
		for card in [pair.attack, pair.defense]:
			var view: CardView = board.card_views.get(card) if card != null else null
			if view != null and view_rect(view).grow(14).has_point(point):
				return true
	return false


## On your move only playable cards lift. Otherwise any card does.
func lifts(slot: Dictionary) -> bool:
	return slot.playable or not board.waiting_for_human


## Draft offers bob idly, the hovered one lifts and tilts toward the cursor.
func update_draft_hover() -> void:
	if board.hud.draft_card_views.is_empty() or not board.hud.draft_overlay.visible:
		return
	var mouse := mouse_pos()
	var t := Time.get_ticks_msec() * 0.001
	var idx := 0
	for card in board.hud.draft_card_views:
		var view: CardView = board.hud.draft_card_views[card]
		idx += 1
		if not is_instance_valid(view):
			continue
		var home: Vector2 = view.home_pos
		var home_scale: Vector2 = view.home_scale
		var half := view.texture.get_size() * home_scale * 0.5
		var hovered := card_hit(view, mouse) if view.z_index == 5 else Rect2(home - half, half * 2.0).has_point(mouse)
		var bob := Vector2(sin(t * 1.4 + idx * 2.1), cos(t * 1.9 + idx * 1.3)) * 4.0
		var idle := Vector2(sin(t * 1.2 + idx), cos(t * 0.9 + idx)) * 0.015
		if hovered and view.z_index != 5:
			Sfx.hover()
		view.hover_follow(mouse, hovered, home + bob, home_scale, board.hand_follow,
			board.hover_scale, board.hover_raise * 0.5, board.hover_3d, idle)
		view.z_index = 5 if hovered else 0


## Hit test against the card's full transform, not an axis-aligned box.
func card_hit(view: Node2D, point: Vector2) -> bool:
	if not is_instance_valid(view) or view.texture == null:
		return false
	var local: Vector2 = view.get_global_transform().affine_inverse() * point
	var half: Vector2 = view.texture.get_size() * 0.5
	return Rect2(-half, half * 2.0).has_point(local)


# hit box from the resting slot, not the tween pose
func hand_slot_rect(slot: Dictionary) -> Rect2:
	var size: Vector2 = slot.view.texture.get_size() * slot.home_scale
	return Rect2(slot.home_pos - size * 0.5, size)


func view_rect(view: Node2D) -> Rect2:
	var size: Vector2 = view.texture.get_size() * view.scale
	return Rect2(view.global_position - size * 0.5, size)


func rebuild_input_targets() -> void:
	hand_slots.clear()
	open_attack_views.clear()
	if board.human_seat < 0 or board.game.is_finished():
		return

	var hand: Array = board.display_hand(board.human_seat)
	if not board.awaiting_ack: # our move landed or was refused, nothing stays held
		for held_view in board.card_views.values():
			if is_instance_valid(held_view) and held_view.held:
				held_view.held = false
	var playable := _playable_cards()
	for i in hand.size():
		var card: CardData = hand[i]
		var view: CardView = board.card_views.get(card)
		if view == null:
			continue
		var can_play: bool = playable.has(card)
		# unplayable cards dim. With no card play at all the whole hand dims, so a bright
		# hand always means you can act
		view.modulate = Color.WHITE if can_play else Color(0.75, 0.75, 0.75, 0.8)
		# the stronger greyed look is only for "your move, but not this card"
		view.set_invalid(board.waiting_for_human and not can_play)
		hand_slots.append({
			view = view, card = card, home_pos = board.hand_slot_pos(i, hand.size()),
			home_angle = board.hand_slot_angle(i, hand.size()),
			home_scale = Vector2.ONE * (board.hand_card_height / maxf(view.texture.get_height(), 1.0)),
			playable = can_play,
		})

	for i in board.game.table.size():
		if board.game.table[i].defense == null:
			var view: CardView = board.card_views.get(board.game.table[i].attack)
			if view != null:
				open_attack_views.append({view = view, table_index = i})


func _playable_cards() -> Dictionary:
	var cards := {}
	for action in board.human_actions():
		if action.has("card"):
			cards[action.card] = true
	return cards
