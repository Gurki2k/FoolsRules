class_name DurakGame
extends RefCounted
## Rules engine: headless pass-on Durak plus special card hooks. No UI.
##
## SpecialEffects is the other half of the rules and changes this state directly
## (refill order, turn order, the RNG, pending choices). Members it uses are public
## for that reason. Leading underscores mean nothing outside this file touches them.

signal state_changed
signal game_over(loser: int) # -1 = draw

const HAND_SIZE := 6 # base refill target
const MIN_RANK := 6 # <=4 players: 36-card deck (6..A)
const MIN_RANK_BIG := 2 # 5+ players: 2..A, more decks if needed
const MAX_PLAYERS := 24 # tuned for ~6

const DRAFT_ROUNDS := 6 # picks per game: two sessions of DRAFT_SESSION_PICKS
const DRAFT_SESSION_PICKS := 3 # at the deal, and again once half the talon is gone
const RESERVE_CAP := 6 # follows from DRAFT_ROUNDS
const DRAFT_OFFER_SIZE := 3
const DRAFT_CATCHUP_SIZE := 4 # the player holding the most cards gets a 4th

## Draftable specials (boons only, curses are seeded into the talon).
const DRAFT_POOL: Array[StringName] = [
	&"overwhelm_bulwark", &"glass",
	&"sift", &"barbed_cull", &"greedy_last",
	&"holdout", &"tithe",
	&"compel_sidestep", &"riveted_rebound", &"singleout_ricochet", &"scramble_turnabout",
	&"palm", &"stack", &"forge", &"mirror",
	&"requisition", &"samizdat", &"solidarity", &"black_market", &"ration_card", &"samogon",
	&"denunciation", &"propaganda", &"iron_curtain",
	&"flame_hazard", &"fallout", &"frostbite", &"blackout", &"purge",
]
## Curses, seeded into the talon at deal time. See _seed_talon_curses().
const CURSE_POOL: Array[StringName] = [&"deadweight", &"millstone", &"muzzle"]
## Leans defensive, for the catch-up 4th slot.
const DRAFT_DEFENSIVE_IDS: Array[StringName] = [
	&"overwhelm_bulwark", &"barbed_cull", &"sift",
]
## Dull refill cards: offered at REFILL_WEIGHT odds, and not when the talon is thin.
const REFILL_IDS: Array[StringName] = [&"greedy_last", &"barbed_cull", &"ration_card"]
const REFILL_WEIGHT := 0.35

enum Phase { ATTACK, DEFEND, TAKING, SPECIAL_CHOICE, GAME_OVER }

## Special card trigger points, fired through fire(). While-held effects are
## queried instead (_refill_target / _attack_cap).
enum Trigger {
	ON_REFILL, # ctx = {seat, drawn}
	ON_PICKUP, # ctx = {seat, cards}
	ON_DEFENSE_SUCCESS, # ctx = {defender, attacks, defenses}
	ON_DEFENSE_PLAYED, # ctx = {seat, card, target}
	ON_THROW_IN, # ctx = {seat, card}
	ON_ATTACK_END, # ctx = {defender, beaten}
}

var num_players: int
var hands: Array[Array] = []
var deck: Array[CardData] = [] # draw from the back, deck[0] is the trump card
var discard: Array[CardData] = []
## Out of the game for good. Still counted for card conservation.
var burned: Array[CardData] = []
## Spilt Samogon cards on the table edge: [{card, bouts}]. At 0 they rejoin the
## next attack (_resurface_stuck()).
var stuck: Array[Dictionary] = []
var trump_card: CardData # kept for display after it's drawn
var trump_suit: int

# Current bout
var table: Array[Dictionary] = [] # [{attack, defense|null}, ...]
var attacker: int # opens the bout, refills first
var defender: int
var phase: int = Phase.ATTACK
var attack_limit: int # set when the defender is set
var passed: Dictionary = {} # cleared on every table change

var is_out: Array[bool] = [] # empty hand, empty talon
var finish_order: Array[int] = [] # durak is last
var loser: int = -1
var seed_used: int

## Public notes on what specials just did. Cleared each apply_action().
var effect_log: Array[String] = []

## Private notes for one seat (Mirror's peeks): {seat, text}.
var private_log: Array[Dictionary] = []

## Pending special choice, {} = none. Blocks the whole table until the deciding seat
## answers. `pending_fire` holds other cards from the same batch still waiting their turn.
var special_choice: Dictionary = {}

## Seat order for Scramble/Turnabout. Only _next_active()/_step_seat() read it.
var turn_order: Array[int] = []
var turn_direction: int = 1

## Forge/Propaganda overrides {card, rank, suit}, reverted when the bout resolves.
var forge_overrides: Array[Dictionary] = []

# One-shot modifiers a special writes and the engine consumes once.
var refill_target_override: Dictionary = {} # consumed by _refill_target()
var refill_priority_seat: int = -1 # this round only
var refill_last_seat: int = -1 # this round only
var throw_in_locked: Dictionary = {} # Iron Curtain, this bout only
var joker_shut := false # no more attacks this bout
var refill_from_discard: Dictionary = {} # Black Market
var denounced_seat: int = -1 # Denunciation, -1 = none
var last_throw_in_special: StringName = &"" # for Samizdat
var _reserve_drawn_this_round: Dictionary = {} # one reserve draw per round
var glass_short: Dictionary = {} # seat -> cards fewer at this round's refill (Glass)

## Reserve, one array per seat even in vanilla play so nothing needs a null guard.
var reserves: Array[Array] = [] # <= RESERVE_CAP
var draft_offers: Array[Array] = [] # [] = none pending
var draft_picks_used: Array[int] = []
var draft_session_left: Array[int] = [] # picks left in the current draft
var draft_reroll_ready: Array[bool] = [] # one reroll per draft
var reserve_cards_created := 0 # card conservation total grows by this

# Refills are staged so they can pause for a choice (Forge, Black Market).
var _refill_pending: Array[int] = []

## This bout's refill order, kept for the view's animation.
var last_refill_order: Array[int] = []
var _pending_attacker: int = -1 # next attacker, once refills finish

var _midgame_draft_at := -1 # talon size that triggers the second draft, -1 = done

## SpecialEffects instance, or null for vanilla. Passed to _init() since specials
## are part of the deck from the deal.
var effects: Object = null

var rng := RandomNumberGenerator.new()


func _init(players: int = 4, game_seed: int = 0, game_effects: Object = null) -> void:
	num_players = clampi(players, 2, MAX_PLAYERS)
	seed_used = game_seed if game_seed != 0 else \
		int(Time.get_unix_time_from_system() * 1000.0) & 0x7fffffff
	rng.seed = seed_used
	effects = game_effects
	_build_and_deal()


# ------------------------------------------------------------------ public query

func get_legal_actions(seat: int) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	if phase == Phase.GAME_OVER or is_out[seat]:
		return actions

	# A pending draft blocks everything else, for everyone.
	if draft_pause_active():
		for card in draft_offers[seat]:
			actions.append({type = "draft_pick", player = seat, card = card})
		if draft_reroll_ready[seat] and not draft_offers[seat].is_empty():
			actions.append({type = "draft_reroll", player = seat})
		return actions

	# So does a pending special choice.
	if phase == Phase.SPECIAL_CHOICE:
		if seat == special_choice.seat and effects != null:
			return effects.special_choice_actions(special_choice, self, seat)
		return actions

	if seat == defender:
		if phase == Phase.DEFEND:
			for slot in table.size():
				if table[slot].defense == null:
					for card in hands[seat]:
						if card.beats(table[slot].attack, trump_suit) and can_play_defense(card):
							actions.append({type = "defend", player = seat, card = card, target = slot})
					# Rebound: send it back instead of beating it
					if _can_rebound(slot):
						for card in hands[seat]:
							if card.special == &"riveted_rebound" and card.status != &"frozen":
								actions.append({type = "rebound", player = seat, card = card, target = slot})
			if _can_deflect():
				var lead_rank: int = table[0].attack.rank
				for card in hands[seat]:
					if card.rank != lead_rank and not _deflect_rank_ok(card):
						continue
					if card.status == &"frozen":
						continue
					var landing := _deflect_landing(card)
					if landing == seat or landing == attacker:
						continue
					if hands[landing].size() >= table.size() + 1:
						actions.append({type = "deflect", player = seat, card = card})
			# take only while something's unbeaten. Compel can block it.
			if _unbeaten_count() > 0 and _can_take():
				actions.append({type = "take", player = seat})
		return actions

	# attacking side
	if table.is_empty():
		# lead: primary attacker only. Muzzle/Iron Curtain block throw-ins, never the lead,
		# or nobody might be able to move.
		if seat == attacker and can_add_attack(seat):
			for card in hands[seat]:
				if _can_play_attack(card, true):
					actions.append({type = "attack", player = seat, card = card})
		return actions

	# throw in a rank already on the table, or pass
	if joker_shut:
		return actions
	if can_add_attack(seat) and not throw_in_locked.has(seat) and not is_muzzled(seat):
		var ranks_on_table := table_ranks()
		var any_rank: bool = effects != null and effects.any_rank_throw_in(self) # Blackout
		for card in hands[seat]:
			if (any_rank or card.rank in ranks_on_table) and _can_play_attack(card, false):
				actions.append({type = "attack", player = seat, card = card})
	if not passed.has(seat) and not hands[seat].is_empty():
		actions.append({type = "pass", player = seat})
	return actions


func get_all_legal_actions() -> Array[Dictionary]:
	var all_actions: Array[Dictionary] = []
	for seat in num_players:
		all_actions.append_array(get_legal_actions(seat))
	return all_actions


func talon_count() -> int:
	return deck.size()


func is_finished() -> bool:
	return phase == Phase.GAME_OVER


func total_card_count() -> int: # always == pool_size() + reserve_cards_created
	var total := deck.size() + discard.size() + burned.size() + stuck.size()
	for pair in table:
		total += 1
		if pair.defense != null:
			total += 1
	for hand in hands:
		total += hand.size()
	for reserve in reserves:
		total += reserve.size()
	return total


# ------------------------------------------------------------------ public apply

func apply_action(action: Dictionary) -> bool:
	if phase == Phase.GAME_OVER:
		return false
	if not _is_legal(action):
		return false
	effect_log.clear()
	private_log.clear()
	match action.type:
		"attack": _apply_attack(action.player, action.card)
		"defend": _apply_defend(action.player, action.card, action.target)
		"deflect": _apply_deflect(action.player, action.card)
		"rebound": _apply_rebound(action.player, action.card, action.target)
		"take": _apply_take(action.player)
		"pass": _apply_pass(action.player)
		"draft_pick": _apply_draft_pick(action.player, action.card)
		"draft_reroll": _apply_draft_reroll(action.player)
		"special_choice": _apply_special_choice(action)
		_: return false
	return true


# ------------------------------------------------------------------ setup

func _build_and_deal() -> void:
	for seat in num_players:
		hands.append([] as Array[CardData])
		is_out.append(false)
		reserves.append([] as Array[CardData])
		draft_offers.append([] as Array[CardData])
		draft_picks_used.append(0)
		draft_session_left.append(0)
		draft_reroll_ready.append(false)
		turn_order.append(seat)

	# <=4 players: one 36-card deck. 5+: 2..A, stacking decks as needed.
	var min_rank := MIN_RANK if num_players <= 4 else MIN_RANK_BIG
	var per_deck := 4 * (15 - min_rank)
	var decks := maxi(1, ceili(float(pool_size()) / per_deck))
	for _copy in decks:
		for suit in 4:
			for rank in range(min_rank, 15):
				deck.append(CardData.new(suit, rank))
	shuffle(deck)
	if deck.size() > pool_size():
		deck.resize(pool_size())
	_seed_talon_curses()

	trump_card = deck[0]
	trump_suit = trump_card.suit

	for _round in HAND_SIZE:
		for seat in num_players:
			hands[seat].append(deck.pop_back())

	attacker = _find_first_attacker()
	defender = _next_active(attacker)
	set_attack_limit()
	_midgame_draft_at = deck.size() / 2
	_start_draft() # the opening draft


## 6 per player plus 12.
func pool_size() -> int:
	return 6 * num_players + 12


## Swap some talon cards for curses (a swap, so the pool size holds). One curse per
## two seats, rounded up. Index 0 is skipped since it becomes the trump card.
func _seed_talon_curses() -> void:
	if effects == null or CURSE_POOL.is_empty() or deck.size() < 2:
		return
	var count: int = mini(ceili(num_players / 2.0), deck.size() - 2)
	var slots: Array = range(1, deck.size())
	shuffle(slots)
	for i in count:
		var id: StringName = CURSE_POOL[rng.randi_range(0, CURSE_POOL.size() - 1)]
		deck[slots[i]] = _make_special_card(id)
	# the Joker, swapped in the same way
	deck[slots[count]] = CardData.new(0, CardData.JOKER_RANK, &"joker")


# --------------------------------------------------------------- reserve / draft

## True while any seat has an unpicked draft offer.
func draft_pause_active() -> bool:
	for seat in num_players:
		# an out seat can't pick, so its offer must not block the table
		if not is_out[seat] and not draft_offers[seat].is_empty():
			return true
	return false


## The second draft, once half the talon is gone.
func _maybe_start_midgame_draft() -> void:
	if _midgame_draft_at >= 0 and deck.size() <= _midgame_draft_at:
		_midgame_draft_at = -1
		_start_draft()


## Every seat still drafting gets DRAFT_SESSION_PICKS offers in a row and a fresh reroll.
func _start_draft() -> void:
	if effects == null or deck.is_empty():
		return
	for seat in num_players:
		if is_out[seat] or draft_picks_used[seat] >= DRAFT_ROUNDS:
			continue
		draft_session_left[seat] = mini(DRAFT_SESSION_PICKS, DRAFT_ROUNDS - draft_picks_used[seat])
		draft_reroll_ready[seat] = true
		_offer_next(seat)


func _offer_next(seat: int, exclude: Array = []) -> void:
	var size := DRAFT_CATCHUP_SIZE if seat == _catchup_seat() else DRAFT_OFFER_SIZE
	draft_offers[seat] = _roll_offer(seat, size, exclude)


## The seat with the most cards gets a 4th option, but only if someone's actually
## ahead. Ties go to the lowest seat. -1 = nobody.
func _catchup_seat() -> int:
	var sizes := {}
	for seat in num_players:
		if is_out[seat] or draft_picks_used[seat] >= DRAFT_ROUNDS:
			continue
		sizes[seat] = hands[seat].size()
	if sizes.is_empty():
		return -1
	var max_size: int = sizes.values().max()
	if max_size == sizes.values().min():
		return -1
	for seat in sizes:
		if sizes[seat] == max_size:
			return seat
	return -1


func _roll_offer(seat: int, size: int, exclude: Array = []) -> Array[CardData]:
	# ponytail: "too thin" = fewer cards than seats, tune if refill cards still feel wasted late
	var refills_ok := deck.size() >= num_players
	var pool := DRAFT_POOL.filter(func(id): return (refills_ok or id not in REFILL_IDS) and id not in exclude)
	var chosen: Array[StringName] = []
	for _i in mini(size, DRAFT_OFFER_SIZE):
		if pool.is_empty():
			break
		var id := _pick_weighted(pool)
		pool.erase(id)
		chosen.append(id)
	if size > DRAFT_OFFER_SIZE: # the catch-up slot leans defensive
		var defensive: Array[StringName] = DRAFT_DEFENSIVE_IDS.filter(
			func(id): return id not in chosen and (refills_ok or id not in REFILL_IDS))
		if defensive.is_empty():
			defensive = pool.filter(func(id): return id not in chosen)
		if not defensive.is_empty():
			chosen.append(defensive[rng.randi_range(0, defensive.size() - 1)])
	var offer: Array[CardData] = []
	for id in chosen:
		offer.append(_make_special_card(id))
	return offer


func _pick_weighted(pool: Array) -> StringName:
	var total := 0.0
	for id in pool:
		total += REFILL_WEIGHT if id in REFILL_IDS else 1.0
	var r := rng.randf() * total
	for id in pool:
		r -= REFILL_WEIGHT if id in REFILL_IDS else 1.0
		if r < 0.0:
			return id
	return pool[-1]


## A new special for the draft. Rank is its rank_hint, suit is random.
func _make_special_card(id: StringName) -> CardData:
	var rank: int = clampi(SpecialCards.DEFS[id].rank_hint, MIN_RANK, 14)
	return CardData.new(rng.randi_range(0, 3), rank, id)


func set_attack_limit() -> void:
	attack_limit = _attack_cap(defender)


func shuffle(cards: Array) -> void:
	for i in range(cards.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Variant = cards[i]
		cards[i] = cards[j]
		cards[j] = swap


func _find_first_attacker() -> int:
	var best_seat := 0
	var best_rank := 99
	for seat in num_players:
		for card in hands[seat]:
			if card.suit == trump_suit and card.rank < best_rank:
				best_rank = card.rank
				best_seat = seat
	return best_seat


# ------------------------------------------------------------------ rules helpers

## Next live seat in turn_order / turn_direction. Identical to a plain
## (seat+1) % n walk until Scramble/Turnabout changes things.
func _next_active(after_seat: int) -> int:
	var n := turn_order.size()
	var pos := turn_order.find(after_seat)
	var idx := pos
	for _i in n:
		idx = ((idx + turn_direction) % n + n) % n
		var seat: int = turn_order[idx]
		if not is_out[seat] or seat == after_seat:
			return seat
	return after_seat


## One raw step in turn order, out seats included. For building the refill order.
func _step_seat(seat: int) -> int:
	var n := turn_order.size()
	var idx := ((turn_order.find(seat) + turn_direction) % n + n) % n
	return turn_order[idx]


func _active_count() -> int:
	var count := 0
	for finished in is_out:
		if not finished:
			count += 1
	return count


func _unbeaten_count() -> int:
	var count := 0
	for pair in table:
		if pair.defense == null:
			count += 1
	return count


func table_ranks() -> Array:
	var ranks := {}
	for pair in table:
		ranks[pair.attack.rank] = true
		if pair.defense != null:
			ranks[pair.defense.rank] = true
	return ranks.keys()


## Sticky pass: a seat that passed stays passed, unless a new rank lands that it holds.
func _reopen_pass_for_new_ranks(ranks_before: Array) -> void:
	var new_ranks: Array = []
	for rank in table_ranks():
		if rank not in ranks_before:
			new_ranks.append(rank)
	if new_ranks.is_empty():
		return
	for seat in passed.keys().duplicate():
		for card in hands[seat]:
			if card.rank in new_ranks:
				passed.erase(seat)
				break


func can_add_attack(seat: int) -> bool:
	if hands[seat].is_empty():
		return false
	return table.size() < _current_attack_cap()


## Live attack cap: attack_limit plus any Overwhelm/Bulwark now on the table.
func _current_attack_cap() -> int:
	if effects == null:
		return attack_limit
	return effects.attack_cap(defender, self, attack_limit)


## Pass-on is allowed while every card is the lead rank and nothing's beaten.
## Riveted blocks it. Per-card checks are in _deflect_rank_ok()/_deflect_landing().
func _can_deflect() -> bool:
	if phase != Phase.DEFEND or table.is_empty():
		return false
	var lead_rank: int = table[0].attack.rank
	for pair in table:
		if pair.defense != null:
			return false
		if pair.attack.rank != lead_rank and not _deflect_rank_ok(pair.attack):
			return false
		if pair.attack.special == &"riveted_rebound":
			return false
	return true


## Sidestep: may deflect with any rank.
func _deflect_rank_ok(card: CardData) -> bool:
	if effects == null:
		return false
	return effects.can_deflect_any_rank(card, self)


## Ricochet: lands one seat further.
func _deflect_landing(card: CardData) -> int:
	var landing := _next_active(defender)
	if effects != null and effects.deflect_skips_one(card, self):
		landing = _next_active(landing)
	return landing


## Compel can block taking.
func _can_take() -> bool:
	if effects == null:
		return true
	return effects.can_take(self)


## Rebound: once per attack card, while it's unbeaten.
func _can_rebound(slot: int) -> bool:
	return table[slot].defense == null and not table[slot].get("rebounded", false)


## Can `seat` beat every unbeaten attack with distinct cards? (bipartite matching, for Compel)
func can_full_defense(seat: int) -> bool:
	var unbeaten: Array[int] = []
	for i in table.size():
		if table[i].defense == null:
			unbeaten.append(i)
	if unbeaten.is_empty():
		return true
	var assigned := {} # slot -> hand index
	for slot in unbeaten:
		if not _try_assign_defense(seat, slot, assigned, {}):
			return false
	return true


func _try_assign_defense(seat: int, slot: int, assigned: Dictionary, visited: Dictionary) -> bool:
	var hand: Array = hands[seat]
	for hi in hand.size():
		if visited.has(hi):
			continue
		var card: CardData = hand[hi]
		if not card.beats(table[slot].attack, trump_suit) or not can_play_defense(card):
			continue
		visited[hi] = true
		var rival_slot := -1
		for s in assigned:
			if assigned[s] == hi:
				rival_slot = s
				break
		if rival_slot == -1 or _try_assign_defense(seat, rival_slot, assigned, visited):
			assigned[slot] = hi
			return true
	return false


# ------------------------------------------------------------------ action apply

func _apply_attack(seat: int, card: CardData) -> void:
	var ranks_before := table_ranks()
	var is_lead := table.is_empty()
	hands[seat].erase(card)
	table.append({attack = card, defense = null, thrower = seat, rebounded = false})
	if is_lead:
		_resurface_stuck(seat)
	_reopen_pass_for_new_ranks(ranks_before)
	if phase == Phase.ATTACK:
		phase = Phase.DEFEND
	state_changed.emit()
	fire(Trigger.ON_THROW_IN, [card], {seat = seat, card = card})
	# a special choice pauses here, resumed via _apply_special_choice("attack_resolve")
	if phase == Phase.SPECIAL_CHOICE:
		return
	_resolve_after_throw_in()


## Shared tail after a throw-in: it may have been the last possible attack.
func _resolve_after_throw_in() -> void:
	if phase == Phase.TAKING:
		_maybe_resolve_taking()
	else:
		_maybe_resolve_defense()


func _apply_defend(seat: int, card: CardData, target: int) -> void:
	var ranks_before := table_ranks()
	hands[seat].erase(card)
	table[target].defense = card
	_reopen_pass_for_new_ranks(ranks_before)
	state_changed.emit()
	fire(Trigger.ON_DEFENSE_PLAYED, [card], {seat = seat, card = card, target = target})
	if card.special == &"joker" and phase == Phase.DEFEND and not joker_shut:
		# The Joker beats its card and shuts the attack. What's left still has to be
		# beaten or taken.
		joker_shut = true
		effect_log.append("Joker shuts the attack: no more throw-ins")
	_maybe_resolve_defense()


## Rebound: send `slot`'s attack back to its thrower and spend the Rebound card.
func _apply_rebound(seat: int, card: CardData, slot: int) -> void:
	var pair: Dictionary = table[slot]
	var thrower: int = pair.thrower
	hands[seat].erase(card)
	discard.append(card)
	hands[thrower].append(pair.attack)
	table.remove_at(slot)
	effect_log.append("Rebound returns a card to P%d" % thrower)
	state_changed.emit()
	fire(Trigger.ON_DEFENSE_PLAYED, [card], {seat = seat, card = card, target = slot})
	_maybe_resolve_defense()


func _apply_deflect(seat: int, card: CardData) -> void:
	var ranks_before := table_ranks()
	hands[seat].erase(card)
	table.append({attack = card, defense = null, thrower = seat, rebounded = false})
	defender = _deflect_landing(card) # old defender becomes an attacker
	set_attack_limit()
	_reopen_pass_for_new_ranks(ranks_before)
	state_changed.emit()
	fire(Trigger.ON_THROW_IN, [card], {seat = seat, card = card})


func _apply_take(seat: int) -> void:
	phase = Phase.TAKING
	passed.clear()
	state_changed.emit()
	_maybe_resolve_taking()


func _apply_pass(seat: int) -> void:
	passed[seat] = true
	state_changed.emit()
	if phase == Phase.TAKING:
		_maybe_resolve_taking()
	else:
		_maybe_resolve_defense()


func _apply_draft_pick(seat: int, card: CardData) -> void:
	reserves[seat].append(card)
	draft_offers[seat] = []
	draft_picks_used[seat] += 1
	draft_session_left[seat] -= 1
	reserve_cards_created += 1
	effect_log.append("P%d drafts a card into their reserve" % seat) # which one stays secret
	if draft_session_left[seat] > 0:
		_offer_next(seat)
	state_changed.emit()


## Swap the current offer for new cards. Spends this draft's one reroll.
func _apply_draft_reroll(seat: int) -> void:
	draft_reroll_ready[seat] = false
	_offer_next(seat, draft_offers[seat].map(func(c): return c.special))
	state_changed.emit()


## Pause the table for a special choice. `then` = what to resume afterwards:
## "attack_resolve", "refill_continue" or "none".
func request_special_choice(seat: int, kind: String, data: Dictionary, then: String) -> void:
	special_choice = {seat = seat, kind = kind, then = then, resume_phase = phase}
	for key in data:
		special_choice[key] = data[key]
	phase = Phase.SPECIAL_CHOICE
	state_changed.emit()


## Apply one choice step via SpecialEffects. Resume the paused action once resolved.
func _apply_special_choice(action: Dictionary) -> void:
	var then: String = special_choice.then
	var resume_phase: int = special_choice.resume_phase
	var done := true
	if effects != null:
		done = effects.apply_special_choice(special_choice, self, action.player, action)
	state_changed.emit()
	if not done:
		return # multi-step choice, more to come
	var pending_fire: Dictionary = special_choice.get("pending_fire", {})
	special_choice = {}
	phase = resume_phase
	if not pending_fire.is_empty():
		fire(pending_fire.trigger, pending_fire.cards, pending_fire.ctx)
		if phase == Phase.SPECIAL_CHOICE:
			return # another card in the batch wants a choice
	match then:
		"attack_resolve": _resolve_after_throw_in()
		"refill_continue": _advance_refill()
		_: pass


# ------------------------------------------------------------------ bout resolution

func _maybe_resolve_defense() -> void:
	if phase != Phase.DEFEND or _unbeaten_count() > 0:
		return
	if _someone_may_still_attack():
		return
	_resolve_bout(false)


func _maybe_resolve_taking() -> void:
	if _someone_may_still_attack():
		return
	_resolve_bout(true)


func _someone_may_still_attack() -> bool:
	if joker_shut:
		return false
	for seat in num_players:
		if seat == defender or is_out[seat] or hands[seat].is_empty():
			continue
		if not passed.has(seat) and can_add_attack(seat):
			return true
	return false


func _resolve_bout(defender_took: bool) -> void:
	# Forge/Propaganda revert here, before anything below reads the cards.
	for entry in forge_overrides:
		entry.card.rank = entry.rank
		entry.card.suit = entry.suit
	forge_overrides.clear()

	for entry in stuck:
		entry.bouts -= 1

	var bout_attacks: Array[CardData] = []
	var bout_defenses: Array[CardData] = []
	var bout_pairs: Array = table.duplicate(true)
	for pair in table:
		bout_attacks.append(pair.attack)
		if pair.defense != null:
			bout_defenses.append(pair.defense)
	var taken: Array[CardData] = bout_attacks + bout_defenses
	var destination: Array = hands[defender] if defender_took else discard
	destination.append_array(taken)
	table.clear()
	passed.clear()

	if defender_took:
		fire(Trigger.ON_PICKUP, taken, {seat = defender, cards = taken, defender = defender, pairs = bout_pairs})
	else:
		for card in taken:
			clear_status(card) # discarded cards lose their status
		fire(Trigger.ON_DEFENSE_SUCCESS, taken,
			{defender = defender, attacks = bout_attacks, defenses = bout_defenses, pairs = bout_pairs})

	# Frozen / irradiated cards count down and recover.
	for hand in hands:
		for card in hand:
			if card.status != &"":
				card.status_rounds -= 1
				if card.status_rounds <= 0:
					clear_status(card)

	_pending_attacker = _next_active(defender) if defender_took else defender

	throw_in_locked = {} # Iron Curtain lasts this bout only
	joker_shut = false

	# Draft before refill, while hand sizes still differ.
	_maybe_start_midgame_draft()

	# Refill order: next attacker first, its defender last.
	var new_defender := _next_active(_pending_attacker)
	_refill_pending = []
	var seat := _pending_attacker
	for _step in num_players:
		if not is_out[seat]:
			_refill_pending.append(seat)
		seat = _step_seat(seat)
	_refill_pending.erase(new_defender)
	if not is_out[new_defender]:
		_refill_pending.append(new_defender)

	# Greedy/Last: one-shot, consumed whether or not they apply.
	if refill_priority_seat != -1 and _refill_pending.has(refill_priority_seat):
		_refill_pending.erase(refill_priority_seat)
		_refill_pending.push_front(refill_priority_seat)
	if refill_last_seat != -1 and _refill_pending.has(refill_last_seat):
		_refill_pending.erase(refill_last_seat)
		_refill_pending.push_back(refill_last_seat)
	refill_priority_seat = -1
	refill_last_seat = -1
	last_refill_order = _refill_pending.duplicate() # for the view

	_advance_refill()


## Refill seat by seat: the oldest reserve card first (one per round), then the talon.
## Once the talon's dry, the reserve is that seat's backup talon.
func _advance_refill() -> void:
	while not _refill_pending.is_empty():
		var seat: int = _refill_pending[0]
		# once per seat: _refill_target() consumes one-shot overrides
		var target := _refill_target(seat)
		var drawn: Array[CardData] = []

		# Black Market: one card from the discard's last 5 first, the talon covers the rest.
		if refill_from_discard.has(seat) and hands[seat].size() < target and not discard.is_empty():
			refill_from_discard.erase(seat)
			refill_target_override[seat] = target # re-read on resume
			var n := mini(5, discard.size())
			request_special_choice(seat, "black_market", {
				pool = discard.slice(discard.size() - n), picks = 1,
				taken = []}, "refill_continue")
			return

		while hands[seat].size() < target:
			var talon_left := not deck.is_empty()
			var reserve_left := not reserves[seat].is_empty()
			var card: CardData
			if reserve_left and (not talon_left or not _reserve_drawn_this_round.has(seat)):
				# oldest drafted card first. Backup talon once the talon's dry.
				card = reserves[seat].pop_front()
				_reserve_drawn_this_round[seat] = true
			elif talon_left:
				card = deck.pop_back()
			else:
				break # nothing left to draw
			hands[seat].append(card)
			drawn.append(card)

		# fired after drawing, so on-draw specials see themselves
		if not drawn.is_empty():
			fire(Trigger.ON_REFILL, drawn, {seat = seat, drawn = drawn})

		# Forge or Black Market may pause here. Resuming re-enters this loop.
		if phase == Phase.SPECIAL_CHOICE:
			return

		_refill_pending.pop_front()
	_finish_new_bout()


func _finish_new_bout() -> void:
	_update_out()

	if _active_count() <= 1:
		phase = Phase.GAME_OVER
		loser = _last_active()
		if loser >= 0 and not finish_order.has(loser):
			finish_order.append(loser) # the durak, last
		state_changed.emit()
		game_over.emit(loser)
		return

	refill_target_override.clear() # one-shot targets last one round
	glass_short.clear()
	_reserve_drawn_this_round.clear()
	refill_from_discard.clear()

	var next_attacker := _pending_attacker
	if is_out[next_attacker]:
		next_attacker = _next_active(next_attacker)
	attacker = _skip_stuck_leader(next_attacker)
	defender = _next_active(attacker)
	# Denunciation: the named player defends, if they can
	if denounced_seat >= 0 and not is_out[denounced_seat] and denounced_seat != attacker:
		defender = denounced_seat
	denounced_seat = -1
	set_attack_limit()
	phase = Phase.ATTACK
	state_changed.emit()


## A hand that can't lead (only the Joker) passes the lead on.
func _skip_stuck_leader(seat: int) -> int:
	for _i in num_players:
		if hands[seat].is_empty() or hands[seat].any(func(c): return _can_play_attack(c, true)):
			return seat
		seat = _next_active(seat)
	return seat


## Muzzle: no throw-ins while it's in your hand. Leading or defending with it gets rid of it.
func is_muzzled(seat: int) -> bool:
	return hands[seat].any(func(c): return c.special == &"muzzle")


## Spilt Samogon: a stuck card whose wait is over joins the new bout if there's
## room under the cap. It comes back plain, so it only sticks once.
func _resurface_stuck(lead_seat: int) -> void:
	for entry in stuck.duplicate():
		if entry.bouts > 0 or table.size() >= _current_attack_cap():
			continue
		stuck.erase(entry)
		entry.card.special = &"" # spent, a plain card from now on
		table.append({attack = entry.card, defense = null, thrower = lead_seat, rebounded = false})
		effect_log.append("Spilt Samogon comes unstuck. P%d has another card to beat" % defender)


## Move a card out of the game for good, wherever it is.
## Out of the game for good. Safe to call twice (Glass caught in a Flame Hazard pair).
func burn(card: CardData) -> void:
	if card in burned:
		return
	for hand in hands:
		hand.erase(card)
	discard.erase(card)
	deck.erase(card)
	clear_status(card)
	burned.append(card)


func set_status(card: CardData, status: StringName, rounds := 0) -> void:
	card.status = status
	card.status_rounds = rounds


func clear_status(card: CardData) -> void:
	card.status = &""
	card.status_rounds = 0


func _update_out() -> void:
	if not deck.is_empty():
		return
	for seat in num_players:
		# the reserve has to be empty too before you're out
		if not is_out[seat] and hands[seat].is_empty() and reserves[seat].is_empty():
			is_out[seat] = true
			finish_order.append(seat)
			# an out seat's offer would block the draft forever
			draft_offers[seat] = []
			draft_session_left[seat] = 0


func _last_active() -> int:
	for seat in num_players:
		if not is_out[seat]:
			return seat
	return -1


# ------------------------------------------------------------ special-card hooks
# All no-ops while `effects` is null.

## Fire `trigger` for just the specials in `cards`, never a scan of every special in play.
func fire(trigger: int, cards: Array[CardData], ctx: Dictionary) -> void:
	if effects == null:
		return
	for i in cards.size():
		var card: CardData = cards[i]
		if not card.is_special():
			continue
		effects.handle(card.special, card, trigger, self, ctx)
		if phase == Phase.SPECIAL_CHOICE:
			# This card paused for a choice. Stash the rest of the batch on it to replay
			# afterwards. Handling them now would clobber the pending choice.
			if i + 1 < cards.size():
				special_choice.pending_fire = {
					trigger = trigger, cards = cards.slice(i + 1), ctx = ctx}
			return


## Refill target. Millstone raises it, a one-shot override wins, Glass takes one off.
## Both one-shots are consumed, so a re-read (Black Market) can't apply them twice.
func _refill_target(seat: int) -> int:
	var target := HAND_SIZE
	if refill_target_override.has(seat):
		target = refill_target_override[seat]
		refill_target_override.erase(seat)
	elif effects != null:
		target = effects.refill_target(seat, self, HAND_SIZE)
	var short: int = glass_short.get(seat, 0)
	glass_short.erase(seat)
	return maxi(target - short, 0)


## Attack cap: the defender's hand. Bulwark lowers it, Overwhelm raises it.
func _attack_cap(defender_seat: int) -> int:
	var base := hands[defender_seat].size()
	if effects == null:
		return base
	return effects.attack_cap(defender_seat, self, base)


## Can `card` attack now? `is_lead` = opening a bout. Deadweight is lead-only.
func _can_play_attack(card: CardData, is_lead: bool) -> bool:
	if card.status == &"frozen" and not is_lead:
		return false # frozen: can lead, can't be thrown in
	if effects == null:
		return true
	return effects.can_play_attack(card, is_lead, self)


## Can `card` defend now? Deadweight never can.
func can_play_defense(card: CardData) -> bool:
	if card.status == &"frozen" or card.status == &"irradiated":
		return false
	if effects == null:
		return true
	return effects.can_play_defense(card, self)


# ------------------------------------------------------------------ validation

func _is_legal(action: Dictionary) -> bool:
	if not action.has("type") or not action.has("player"):
		return false
	for candidate in get_legal_actions(action.player):
		if candidate.type != action.type:
			continue
		if candidate.get("card") != action.get("card"):
			continue
		if candidate.get("target", -1) != action.get("target", -1):
			continue
		return true
	return false
