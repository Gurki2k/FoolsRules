class_name BoardHud
extends Node
## Everything drawn over the table: turn banner, buttons, timers, seat plates,
## tooltips, the effect toast and log, the draft overlay, pause and end screens.

const TICK_FROM := 5
const EFFECT_TOAST_SECONDS := 2.2 ## per queued effect message
const LOG_LINES := 12

const DRAG_GRACE_SECONDS := 2.0

## Choices made by picking cards in the draft overlay.
const OVERLAY_CHOICES := ["stack", "black_market"]
const DRAFT_CARD_HEIGHT := 300.0
const DRAFT_CARD_SPACING := 250.0

var board: Board

# scene nodes, laid out in game.tscn
@onready var turn_banner: Label = board.get_node("UI/Root/TurnBanner") # only while you can act
@onready var _effect_toast: Label = board.get_node("UI/Root/EffectToast")
@onready var _card_tooltip: VBoxContainer = board.get_node("UI/Root/CardTooltip")
@onready var draft_overlay: Control = board.get_node("UI/Root/DraftOverlay")
@onready var _draft_title: Label = board.get_node("UI/Root/DraftOverlay/Title")
@onready var _draft_countdown: Label = board.get_node("UI/Root/DraftOverlay/Countdown")
@onready var draft_reroll: Button = board.get_node("UI/Root/DraftOverlay/Reroll")
@onready var reserve_label: Label = board.get_node("UI/Root/ReserveLabel")
@onready var talon_label: Label = board.get_node("UI/Root/TalonLabel")
@onready var discard_label: Label = board.get_node("UI/Root/DiscardLabel")
## ensure_seat_labels() grows this past the scene's 4.
@onready var seat_labels: Array[Label] = [
	board.get_node("UI/Root/SeatLabel0"), board.get_node("UI/Root/SeatLabel1"),
	board.get_node("UI/Root/SeatLabel2"), board.get_node("UI/Root/SeatLabel3")]
@onready var hand_sort_button: Button = board.get_node("UI/Root/HandSortButton")
@onready var confirm_button: Button = board.get_node("UI/Root/ConfirmButton")
@onready var take_button: Button = board.get_node("UI/Root/TakeButton")
@onready var pass_button: Button = board.get_node("UI/Root/PassButton")
@onready var deflect_strip: Panel = board.get_node("UI/Root/DeflectStrip") # ghost pass slot right of the attack row
@onready var end_screen: ColorRect = board.get_node("UI/Root/EndScreen")
@onready var _end_title: Label = board.get_node("UI/Root/EndScreen/EndTitle")
@onready var _end_standings: Label = board.get_node("UI/Root/EndScreen/EndStandings")
@onready var again_button: Button = board.get_node("UI/Root/EndScreen/AgainButton")
@onready var menu_button: Button = board.get_node("UI/Root/EndScreen/MenuButton")
@onready var pause_button: Button = board.get_node("UI/Root/PauseButton")
@onready var pause_overlay: Control = board.get_node("UI/Root/PauseOverlay")
@onready var pause_resume: Button = board.get_node("UI/Root/PauseOverlay/Panel/Box/ResumeButton")
@onready var pause_restart: Button = board.get_node("UI/Root/PauseOverlay/Panel/Box/RestartButton")
@onready var pause_quit: Button = board.get_node("UI/Root/PauseOverlay/Panel/Box/QuitButton")
@onready var music_slider: HSlider = board.get_node("UI/Root/PauseOverlay/Panel/Box/MusicRow/MusicSlider")

var draft_card_views: Dictionary = {} # draft overlay cards, rebuilt when the offer changes
var _draft_buttons: Array[Control] = [] # click targets over draft_card_views
var _throw_in_deadline := -1.0 # -1 = no timer
var _draft_deadline := -1.0
var _special_choice_deadline := -1.0
var _last_tick := {}
var _effect_queue: Array[String] = []
var _effect_toast_until := 0.0

var _card_token := RegEx.create_from_string("\\b(10|[2-9JQKA]|Jk)([CDHS])\\b")
var _effect_history: Array[String] = []
var _log_panel: PanelContainer
var _log_list: VBoxContainer

## Rebuilt only when the hovered special changes.
var _tooltip_for := ""

## Forge step 2: a card copyable both ways asks rank or suit. `forge_pick` = that card.
var forge_pick: CardData = null
var _forge_modes: HBoxContainer = null


func _init(owner_board: Board) -> void:
	board = owner_board


func _ready() -> void:
	# tunable exports, not baked into the scene
	confirm_button.position = board.confirm_pass_pos
	pass_button.position = board.confirm_pass_pos
	take_button.position = board.take_button_pos

	hand_sort_button.pressed.connect(on_hand_sort_pressed)
	confirm_button.pressed.connect(on_confirm)
	take_button.pressed.connect(on_take)
	draft_reroll.pressed.connect(on_draft_reroll)
	pass_button.pressed.connect(on_pass)
	again_button.pressed.connect(board.restart)
	menu_button.pressed.connect(board.to_menu)
	pause_button.pressed.connect(open_menu)
	pause_resume.pressed.connect(close_menu)
	pause_restart.pressed.connect(board.restart)
	pause_quit.pressed.connect(board.to_menu)
	music_slider.value = Music.volume
	music_slider.value_changed.connect(Music.set_volume)
	build_log()


func _process(_delta: float) -> void:
	update_effect_toast()
	update_card_tooltip()
	update_throw_in_timer()
	update_draft_timer()
	update_special_choice_timer()
	var pulse := 1.0 + 0.25 * (0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0))
	var targets := choice_target_seats()
	for seat in seat_labels.size():
		seat_labels[seat].modulate = Color(pulse, pulse, pulse) if targets.has(seat) and not board.busy else Color.WHITE


## Pause menu. The game keeps running underneath, the overlay just eats board input.
func open_menu() -> void:
	Sfx.fan(-6.0)
	board.menu_open = true
	board.input.drag = {} # drop any held card
	pause_restart.visible = not NetSession.active # no synced redeal in multiplayer
	pause_overlay.visible = true


func close_menu() -> void:
	board.menu_open = false
	pause_overlay.visible = false


## "1st", "2nd", "3rd", "4th"...
func _ordinal(n: int) -> String:
	if n % 100 in [11, 12, 13]:
		return "%dth" % n
	match n % 10:
		1: return "%dst" % n
		2: return "%dnd" % n
		3: return "%drd" % n
		_: return "%dth" % n


func show_end_screen(loser: int) -> void:
	var shown_for := board.game_id
	await get_tree().create_timer(0.55).timeout
	if shown_for != board.game_id:
		return
	if loser < 0:
		_end_title.text = "Draw"
	elif board.human_seat == loser:
		_end_title.text = "You are the durak"
	elif board.human_seat >= 0:
		var place := board.game.finish_order.find(board.human_seat)
		_end_title.text = "You got out %s" % _ordinal(maxi(place, 0) + 1)
	else:
		_end_title.text = "%s is the durak" % board.display_name(loser)
	if NetSession.active and SteamLobby.in_lobby:
		menu_button.text = "Back to lobby"
	var rows: Array[String] = []
	for i in board.game.finish_order.size():
		var seat: int = board.game.finish_order[i]
		var who := board.display_name(seat)
		var outcome := "durak" if i == board.game.finish_order.size() - 1 else "safe"
		rows.append("%d.  %s  —  %s" % [i + 1, who, outcome])
	_end_standings.text = "\n".join(rows)
	close_menu() # the game may have ended with the menu up
	pause_button.visible = false
	end_screen.visible = true


## Pen click on each of a timer's last TICK_FROM seconds. `key` names the timer.
func countdown_tick(key: String, remaining: float) -> void:
	var sec := ceili(remaining)
	if sec != _last_tick.get(key, -1) and sec > 0 and sec <= TICK_FROM:
		Sfx.click()
	_last_tick[key] = sec


func on_confirm() -> void:
	if board.input_locked() or not board.move_pending:
		return
	board.release_to_bots()


func on_take() -> void:
	for action in board.human_actions():
		if action.type == "take":
			board.submit(action)
			return


func on_draft_reroll() -> void:
	for action in board.human_actions():
		if action.type == "draft_reroll":
			board.submit(action)
			return


func on_pass() -> void:
	for action in board.human_actions():
		if action.type == "pass":
			board.submit(action)
			return


## Local display only, never touches game.hands.
func on_hand_sort_pressed() -> void:
	board.hand_sort = "suit" if board.hand_sort == "rank" else "rank"
	hand_sort_button.text = "Sort: %s" % board.hand_sort.capitalize()
	if not board.busy:
		board.resync() # re-fan right away


## Mirror peeks: mine merge into one dossier, others show a sealed folder.
func show_peeks(entries: Array) -> void:
	var mine: Array = []
	var single_target := true
	var first_target := -2
	for entry in entries:
		if not entry.has("picks"):
			continue
		if entry.seat == board.human_seat:
			mine.append_array(entry.picks)
			if first_target == -2:
				first_target = entry.target
			single_target = single_target and entry.target >= 0 and entry.target == first_target
			_effect_history_add("[peek] " + _pretty(entry.text))
		else:
			var targets := {}
			for pick in entry.picks:
				targets[pick.owner] = true
			for target in targets:
				board.special_ui.sealed(target, entry.seat)
	if mine.is_empty():
		return
	var title := "Mirror: one card from each player"
	var about := -1
	if single_target:
		about = first_target
		title = "Mirror: %s's cards" % board.display_name(first_target)
	board.special_ui.peek(title, mine, about)


## Queue effect log lines over the table one at a time, and keep them in the Log.
func flash_effect(messages: Array[String], toast := true) -> void:
	for msg in messages:
		var text := _pretty(msg)
		if toast:
			_effect_queue.append(text)
		_effect_history_add(text)


## Engine log line -> readable: names for seats, "6C" -> "6♣", "You" grammar.
func _pretty(text: String) -> String:
	var t := _localize_seat_names(text)
	var found := _card_token.search_all(t)
	found.reverse() # back to front so offsets stay valid
	for m in found:
		var suit := "CDHS".find(m.get_string(2))
		var rank := "Joker" if m.get_string(1) == "Jk" else m.get_string(1)
		t = t.substr(0, m.get_start()) + rank + board.SUIT_GLYPHS[suit] + t.substr(m.get_end())
	if t.begins_with("You drafts"):
		t = t.replace("You drafts", "You draft").replace("their reserve", "your reserve")
	t = t.replace("You's", "your").replace(" You ", " you ").replace(" You.", " you.")
	if t.ends_with(" You"):
		t = t.left(-3) + "you"
	return t


func build_log() -> void:
	var button: Button = pause_button.duplicate()
	button.text = "Log"
	button.offset_left = pause_button.offset_left - 108.0
	button.offset_right = pause_button.offset_left - 12.0
	board.ui_root.add_child(button)
	button.pressed.connect(func(): _log_panel.visible = not _log_panel.visible)
	_log_panel = PanelContainer.new()
	_log_panel.theme_type_variation = &"PlatePanel"
	_log_panel.visible = false
	_log_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_log_panel.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed:
			_log_panel.visible = false)
	_log_list = VBoxContainer.new()
	_log_panel.add_child(_log_list)
	board.ui_root.add_child(_log_panel)
	_refresh_log()


func _effect_history_add(text: String) -> void:
	_effect_history.append(text)
	if _effect_history.size() > LOG_LINES:
		_effect_history.pop_front()
	_refresh_log()


func _refresh_log() -> void:
	if _log_list == null:
		return
	for child in _log_list.get_children():
		_log_list.remove_child(child)
		child.queue_free()
	var lines := _effect_history.duplicate()
	lines.reverse()
	if lines.is_empty():
		lines = ["Nothing yet. Special card effects show up here."]
	for i in lines.size():
		var label := Label.new()
		label.theme_type_variation = &"HudLabel"
		label.add_theme_font_size_override("font_size", 22)
		label.text = lines[i]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 560
		label.modulate.a = 1.0 if i == 0 else 0.75
		_log_list.add_child(label)
	_log_panel.reset_size()
	_log_panel.position = Vector2(1920.0 - 40.0 - _log_panel.size.x, 90.0)


func update_effect_toast() -> void:
	if _effect_toast == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if _effect_toast.text != "" and now > _effect_toast_until:
		_effect_toast.text = ""
	if _effect_toast.text == "" and not _effect_queue.is_empty():
		_effect_toast.text = _effect_queue.pop_front()
		_effect_toast_until = now + EFFECT_TOAST_SECONDS


## Hover tooltip for any face-up special, anywhere on the board.
func update_card_tooltip() -> void:
	if _card_tooltip == null:
		return
	if not board.menu_open and (not board.input.touch or board.input.holding()):
		var mouse := board.input.mouse_pos()
		# draft cards first, the overlay sits on top
		for views in [draft_card_views, board.card_views]:
			for card in views:
				var view: CardView = views[card]
				if not is_instance_valid(view) or view.texture == null or not view.visible:
					continue
				var special: StringName = card.special if card.is_special() and SpecialCards.exists(card.special) else &""
				# the "why not" box: my hand only, never in the draft
				var why := _unplayable_reason(card) if is_same(views, board.card_views) and not draft_overlay.visible and board.input.hand_slots.any(
					func(sl): return sl.card == card and not sl.playable) else ""
				if special == &"" and why == "":
					continue
				if board.input.view_rect(view).has_point(mouse):
					_build_card_tooltip(special, why)
					var tip_size := _card_tooltip.get_combined_minimum_size()
					var pos := mouse + Vector2(20, 24)
					if board.input.touch: # above the finger
						pos = mouse - Vector2(tip_size.x * 0.5, tip_size.y + 140.0)
					pos = pos.max(Vector2(20, 20))
					pos.x = minf(pos.x, 1920.0 - tip_size.x - 20.0)
					pos.y = minf(pos.y, 1080.0 - tip_size.y - 20.0)
					_card_tooltip.position = pos
					_card_tooltip.z_index = 10
					_card_tooltip.visible = true
					return
	_card_tooltip.visible = false


## `why` adds a "Can't play" box.
func _build_card_tooltip(id: StringName, why := "") -> void:
	var key := "%s|%s" % [id, why]
	if key == _tooltip_for:
		return
	_tooltip_for = key
	for child in _card_tooltip.get_children():
		_card_tooltip.remove_child(child)
		child.queue_free()
	if id != &"":
		for box in CardInfo.boxes(id):
			_card_tooltip.add_child(box)
	if why != "":
		_card_tooltip.add_child(CardInfo.box("Can't play this", why, &"TooltipCard"))


## True while the human could pass on a throw-in. Reuses "pass is legal", so the
## sticky-pass rule also restarts this timer.
func _human_has_throw_in_choice() -> bool:
	for action in board.human_actions():
		if action.type == "pass":
			return true
	return false


## Auto-pass an idle throw-in choice after throw_in_seconds. The clock holds while
## the defender still has unbeaten cards, so attackers get their full window.
func update_throw_in_timer() -> void:
	var defender_still_working := board.game != null and board.game.phase == DurakGame.Phase.DEFEND \
		and board.unbeaten_count() > 0
	if board.throw_in_seconds <= 0.0 or board.busy or board.menu_open or board.awaiting_ack \
	or defender_still_working or not _human_has_throw_in_choice():
		_throw_in_deadline = -1.0
		if pass_button.visible:
			pass_button.text = "Pass"
		return

	var now := Time.get_ticks_msec() / 1000.0
	if _throw_in_deadline < 0.0:
		_throw_in_deadline = now + board.throw_in_seconds

	var remaining := _throw_in_deadline - now
	pass_button.text = "Pass (%d)" % ceili(maxf(remaining, 0.0))
	countdown_tick("throw_in", remaining)
	if remaining <= 0.0:
		# a card mid-drag at the buzzer gets a short grace to land
		if not board.input.drag.is_empty() and remaining > -DRAG_GRACE_SECONDS:
			return
		_throw_in_deadline = -1.0
		for action in board.human_actions():
			if action.type == "pass":
				board.submit(action)
				return


## On expiry a random offer is picked. Client-side UI choice, so no game.rng.
func update_draft_timer() -> void:
	var offers := board.draft_pick_actions()
	if board.draft_seconds <= 0.0 or board.busy or board.menu_open or board.awaiting_ack or offers.is_empty():
		_draft_deadline = -1.0
		if _draft_countdown != null:
			_draft_countdown.text = ""
		return
	var now := Time.get_ticks_msec() / 1000.0
	if _draft_deadline < 0.0:
		_draft_deadline = now + board.draft_seconds

	var remaining := _draft_deadline - now
	if _draft_countdown != null:
		_draft_countdown.text = "auto-picks in %d..." % ceili(maxf(remaining, 0.0))
	countdown_tick("draft", remaining)
	if remaining <= 0.0:
		_draft_deadline = -1.0
		board.submit(offers[randi() % offers.size()])


## Special choices pause the table, so they auto-pick at random when left idle.
func update_special_choice_timer() -> void:
	var choices := board.special_choice_actions()
	if board.special_choice_seconds <= 0.0 or board.busy or board.menu_open or board.awaiting_ack or choices.is_empty():
		_special_choice_deadline = -1.0
		return
	var now := Time.get_ticks_msec() / 1000.0
	if _special_choice_deadline < 0.0:
		_special_choice_deadline = now + board.special_choice_seconds
	var remaining := _special_choice_deadline - now
	var shown := "%s   %d" % [_choice_banner(), ceili(maxf(remaining, 0.0))]
	if _choice_kind() in OVERLAY_CHOICES:
		turn_banner.visible = false # the overlay's title says it
	elif turn_banner.text != shown:
		turn_banner.text = shown
		turn_banner.reset_size()
		turn_banner.position.x = 960.0 - turn_banner.size.x * 0.5
	if draft_overlay.visible and board.draft_pick_actions().is_empty():
		_draft_countdown.text = "auto-picks in %d..." % ceili(maxf(remaining, 0.0))
	countdown_tick("special", remaining)
	if remaining <= 0.0:
		_special_choice_deadline = -1.0
		forge_pick = null
		board.submit(choices[randi() % choices.size()])


## The pending choice's kind if it's ours to make, else "".
func _choice_kind() -> String:
	if board.game == null or board.game.phase != DurakGame.Phase.SPECIAL_CHOICE or board.special_choice_actions().is_empty():
		return ""
	return board.game.special_choice.get("kind", "")


func _choice_banner() -> String:
	match _choice_kind():
		"palm": return "PALM  ·  PICK WHO TO SWAP WITH"
		"singleout": return "SINGLEOUT  ·  PICK WHO DEFENDS"
		"denounce": return "DENUNCIATION  ·  PICK WHO DEFENDS NEXT"
		"stack": return "STACK  ·  SET THE TALON'S ORDER"
		"black_market": return "BLACK MARKET  ·  PICK FROM THE DISCARD"
		"forge_target": return "FORGE  ·  PICK A CARD TO CHANGE"
		"forge_source": return "FORGE  ·  PICK A CARD TO COPY FROM"
	return "YOUR MOVE  ·  CHOOSE"


func choice_target_seats() -> Dictionary:
	var seats := {}
	if _choice_kind() in ["palm", "singleout", "denounce"]:
		for action in board.special_choice_actions():
			seats[action.target] = action
	return seats


## A seat's plate or its fan.
func seat_click_rect(seat: int) -> Rect2:
	var plate: Control = seat_labels[seat]
	var rect := Rect2(plate.position, plate.get_combined_minimum_size()).grow(8.0)
	var fan := Rect2(board.seat_layout(seat).origin - Vector2(130, 130), Vector2(260, 260))
	return rect.merge(fan)


func rebuild_forge_modes() -> void:
	if _forge_modes != null:
		_forge_modes.queue_free()
		_forge_modes = null
	if _choice_kind() != "forge_source" or forge_pick == null:
		forge_pick = null
		return
	var target: CardData = board.game.special_choice.get("target")
	_forge_modes = HBoxContainer.new()
	_forge_modes.add_theme_constant_override("separation", 16)
	for action in board.special_choice_actions():
		if action.card != forge_pick:
			continue
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		var rank_name: String = CardData.RANK_NAMES.get(forge_pick.rank, str(forge_pick.rank))
		b.text = "Copy rank (%s)" % rank_name if action.target == 0 else "Copy suit (%s)" % board.SUIT_GLYPHS[forge_pick.suit]
		b.pressed.connect(func():
			forge_pick = null
			board.submit(action))
		_forge_modes.add_child(b)
	var hint := Label.new()
	hint.theme_type_variation = &"Toast"
	hint.text = "onto your %s" % _pretty(str(target)) if target != null else ""
	_forge_modes.add_child(hint)
	board.ui_root.add_child(_forge_modes)
	_forge_modes.size = _forge_modes.get_combined_minimum_size()
	_forge_modes.position = Vector2(960.0 - _forge_modes.size.x * 0.5, 740.0)


## Why `card` can't be played now, for the tooltip. "" when it's not my move.
func _unplayable_reason(card: CardData) -> String:
	if not board.waiting_for_human or board.human_seat < 0 or board.game.phase == DurakGame.Phase.SPECIAL_CHOICE:
		return ""
	var joker := card.special == &"joker" or card.rank == CardData.JOKER_RANK
	if board.game.phase == DurakGame.Phase.DEFEND and board.human_seat == board.game.defender:
		if card.status == &"frozen":
			return "Frozen. It can't defend until it thaws."
		if card.status == &"irradiated":
			return "Irradiated. It can't defend until it wears off."
		if joker:
			return "The Joker can't be your last card."
		if not board.game.can_play_defense(card):
			return "This card can't be used to defend."
		return "Doesn't beat anything on the table. You need a higher card of the same suit, or a trump."
	if joker:
		return "The Joker only defends. It can't attack or be thrown in."
	if board.game.is_muzzled(board.human_seat) and not board.game.table.is_empty():
		return "Muzzled. No throw-ins while you hold the Muzzle. Lead or defend with it to get rid of it."
	if board.game.throw_in_locked.has(board.human_seat):
		return "Iron Curtain. Only the lead attacker can throw in this attack."
	if board.game.table.is_empty():
		return "This card can't lead an attack."
	if card.status == &"frozen":
		return "Frozen. It can lead, but not be thrown in."
	if not board.game.can_add_attack(board.human_seat):
		return "The table's full. The defender can't take any more."
	var ranks: Array = board.game.table_ranks()
	if not ranks.has(card.rank):
		ranks.sort()
		var names := ranks.map(func(r): return CardData.RANK_NAMES.get(r, str(r)))
		return "Only ranks already on the table can be thrown in, %s." % ", ".join(names)
	return "This card can't be thrown in right now."


## Swap "P<n>" in engine messages for display names.
func _localize_seat_names(text: String) -> String:
	var result := text
	if board.game == null:
		return result # the board doesn't exist yet
	# highest seat first, "P10" contains "P1"
	for seat in range(board.game.num_players - 1, -1, -1):
		result = result.replace("P%d" % seat, board.display_name(seat))
	return result


## The scene has 4 seat labels. Clone SeatLabel0 for more.
func ensure_seat_labels(count: int) -> void:
	while seat_labels.size() < count:
		var l := Label.new()
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.theme_type_variation = &"SeatPlate"
		board.ui_root.add_child(l)
		seat_labels.append(l)


## Seat plate: name, card count, role. Styled in game_theme.tres, placed clear of
## the card fans.
func update_seat_label(seat: int) -> void:
	var layout := board.seat_layout(seat)
	var role := ""
	var plate := &"SeatPlate"
	if not board.game.is_finished():
		if seat == board.game.attacker:
			role = "ATTACKING"
			plate = &"SeatPlateAttack"
		elif seat == board.game.defender:
			role = "DEFENDING"
			plate = &"SeatPlateDefend"
	var label := seat_labels[seat]
	label.text = "%s  ·  %d" % [board.display_name(seat), board.game.hands[seat].size()]
	if seat != board.near_seat() and not board.game.reserves[seat].is_empty():
		label.text += "  ·  RESERVE %d" % board.game.reserves[seat].size() # drafted specials held
	if role != "":
		label.text += "   %s" % role
	if choice_target_seats().has(seat):
		label.text += "   ◂ PICK"
		plate = &"SeatPlateAttack"
	label.theme_type_variation = plate
	label.visible = true
	label.reset_size()
	var size := label.get_combined_minimum_size()

	if seat == board.near_seat():
		label.position = Vector2(24, 860)
		return
	var card_h := board.opponent_card_height * board.opp_scale()
	var card_w := card_h * 500.0 / 726.0
	var span := board.opp_spacing(board.game.hands[seat].size()) * maxf(board.game.hands[seat].size() - 1, 0)
	if layout.vertical: # side fan: plate above it
		label.position = layout.origin + Vector2(-size.x * 0.5, -span * 0.5 - card_w * 0.5 - 12.0 - size.y)
	else: # top fan: plate below it
		label.position = layout.origin + Vector2(-size.x * 0.5, card_h * 0.5 + 10.0)
	label.position.x = clampf(label.position.x, 12.0, 1908.0 - size.x)


## Turn banner, shown only while it's your move.
func update_status() -> void:
	var text := ""
	if not board.game.is_finished() and board.waiting_for_human and not board.game.draft_pause_active() and not board.human_actions().is_empty():
		match board.game.phase:
			DurakGame.Phase.SPECIAL_CHOICE:
				text = "" if _choice_kind() in OVERLAY_CHOICES else _choice_banner()
			_:
				text = "YOUR MOVE  ·  DEFEND" if board.human_seat == board.game.defender else "YOUR MOVE  ·  ATTACK"
	turn_banner.visible = text != ""
	if text == "":
		return
	turn_banner.text = text
	turn_banner.theme_type_variation = &"TurnBannerDefend" if board.human_seat == board.game.defender else &"TurnBannerAttack"
	turn_banner.reset_size()
	turn_banner.position = Vector2(960.0 - turn_banner.size.x * 0.5, board.table_drop_rect.position.y + 14.0)


func update_buttons() -> void:
	var actions := board.human_actions()
	var offered := func(action_type: String) -> bool:
		return actions.any(func(action): return action.type == action_type)
	# Confirm ends a staged attack, standing in for Pass
	confirm_button.visible = board.move_pending and not board.game.is_finished()
	pass_button.visible = offered.call("pass") and not board.move_pending
	take_button.visible = offered.call("take") \
		and (board.game.phase == DurakGame.Phase.TAKING or board.unbeaten_count() > 0)
	# pass slot right of the attack row. Any free table space also passes
	deflect_strip.visible = offered.call("deflect")
	if deflect_strip.visible:
		var size := Vector2(board.table_card_height * 500.0 / 726.0, board.table_card_height)
		deflect_strip.size = size
		# where the next card would land
		var n := board.game.table.size()
		deflect_strip.position = board.table_slot_pos(n, n + 1 if n >= board.TABLE_ROW_MAX else n, false) - size * 0.5


## Reserve plate and the draft overlay. The overlay shows offers as real card sprites
## with the usual hover and tooltip.
func update_reserve_ui() -> void:
	reserve_label.visible = board.human_seat >= 0 and board.game != null
	if reserve_label.visible:
		var names: Array = []
		for card in board.game.reserves[board.human_seat]:
			names.append(SpecialCards.DEFS[card.special].name)
		# the cards sit on the shelf, the plate is just a label
		reserve_label.text = "RESERVE  ·  %d" % names.size() if not names.is_empty() else "RESERVE  ·  empty"
		reserve_label.reset_size() # plate hugs its text

	# the overlay stays up until everyone's picked, not just you
	var draft_actions := board.draft_pick_actions()
	draft_overlay.visible = board.game.draft_pause_active()
	_draft_title.text = "Waiting for other players..." if draft_actions.is_empty() else "Draft, pick %d of %d" % [
		DurakGame.DRAFT_SESSION_PICKS - board.game.draft_session_left[board.human_seat] + 1, DurakGame.DRAFT_SESSION_PICKS]
	# one reroll per draft, the button stays to show it's spent
	var can_reroll := board.human_seat >= 0 and board.game.draft_reroll_ready[board.human_seat]
	draft_reroll.visible = not draft_actions.is_empty()
	draft_reroll.disabled = not can_reroll
	draft_reroll.text = "Reroll" if can_reroll else "Rerolled"
	if _choice_kind() in OVERLAY_CHOICES:
		draft_reroll.visible = false
	if _choice_kind() == "stack":
		# Stack: the talon's top cards, click in draw order. Placed ones sit below, numbered
		draft_actions = board.special_choice_actions()
		var placed: Array = board.game.special_choice.get("order", [])
		draft_overlay.visible = true
		_draft_title.text = "Stack: pick the %s card off the talon" % _ordinal(placed.size() + 1)
		_rebuild_draft_cards(draft_actions, placed)
		return
	if _choice_kind() == "black_market":
		# Black Market: the discard's last cards, click the ones you want
		draft_overlay.visible = true
		_draft_title.text = "Black Market: take one from the discard"
		_rebuild_draft_cards(board.special_choice_actions())
		return
	_rebuild_draft_cards(draft_actions)


## Rebuild the overlay's cards each call (at most 4). Each card gets an invisible
## click target on top, since sprites have no click signal.
func _rebuild_draft_cards(actions: Array, placed: Array = []) -> void:
	var shown: Array = actions.map(func(a): return a.card) + placed
	if shown == draft_card_views.keys():
		return # same offer, a bot picking elsewhere mustn't reset it
	for view in draft_card_views.values():
		view.queue_free()
	draft_card_views.clear()
	for b in _draft_buttons:
		b.queue_free()
	_draft_buttons.clear()

	var start_x := 960.0 - float(actions.size() - 1) * DRAFT_CARD_SPACING * 0.5
	for i in actions.size():
		var action: Dictionary = actions[i]
		var card: CardData = action.card
		var center := Vector2(start_x + i * DRAFT_CARD_SPACING, 610) # clear of the countdown when lifted

		var view := board.instance_card()
		view.setup(CardData.SUIT_NAMES[card.suit], card.rank, true)
		board.dress(view, card)
		view.scale = Vector2.ONE * (DRAFT_CARD_HEIGHT / maxf(view.texture.get_height(), 1.0))
		view.position = center
		view.home_pos = center
		view.home_scale = view.scale
		draft_overlay.add_child(view)
		draft_card_views[card] = view

		var hit_size: Vector2 = view.texture.get_size() * view.scale
		var hit := Button.new()
		hit.flat = true
		hit.modulate = Color(1, 1, 1, 0) # invisible, the sprite underneath is the visual
		# covers the hovered pose too
		var grown := hit_size * board.hover_scale + Vector2(0, board.hover_raise * 0.5)
		hit.custom_minimum_size = grown
		hit.position = center - Vector2(grown.x * 0.5, hit_size.y * board.hover_scale * 0.5 + board.hover_raise * 0.5)
		hit.pressed.connect(func(): board.submit(action))
		draft_overlay.add_child(hit)
		_draft_buttons.append(hit)

	# Stack's placed cards, small and numbered
	for i in placed.size():
		var card: CardData = placed[i]
		var view := board.instance_card()
		view.setup(CardData.SUIT_NAMES[card.suit], card.rank, true)
		board.dress(view, card)
		view.scale = Vector2.ONE * (130.0 / maxf(view.texture.get_height(), 1.0))
		view.position = Vector2(960.0 - (placed.size() - 1) * 55.0 + i * 110.0, 900)
		view.home_pos = view.position
		view.home_scale = view.scale
		draft_overlay.add_child(view)
		draft_card_views[card] = view
		var num := Label.new()
		num.theme_type_variation = &"Toast"
		num.text = _ordinal(i + 1)
		num.position = view.position + Vector2(-30, -110)
		draft_overlay.add_child(num)
		_draft_buttons.append(num)
