class_name SpecialEffects
extends RefCounted
## All special card behaviour lives here. special_cards.gd is the data.
## Works on DurakGame's public rule state directly, see the note at the top of that file.

## Trace every fired trigger to the console.
const TRACE := false

## Throw-in effects that do something: what Samizdat copies and Solidarity re-fires.
const THROW_IN_EFFECTS: Array[StringName] = [
	&"greedy_last", &"holdout", &"singleout_ricochet", &"palm", &"stack", &"mirror",
	&"black_market", &"ration_card", &"denunciation", &"propaganda", &"frostbite",
]
const CURSES: Array[StringName] = [&"deadweight", &"millstone", &"muzzle"]


func handle(id: StringName, card: CardData, trigger: int, game, ctx: Dictionary) -> void:
	if TRACE:
		print("[fx] %s <- trigger %d" % [id, trigger])
	if trigger == DurakGame.Trigger.ON_THROW_IN and id in THROW_IN_EFFECTS:
		game.last_throw_in_special = id # for Samizdat
	match id:
		&"sift":
			if trigger == DurakGame.Trigger.ON_PICKUP:
				_sift(game, card)
		&"barbed_cull":
			if trigger != DurakGame.Trigger.ON_DEFENSE_SUCCESS:
				return
			if card in ctx.attacks:
				_barbed(game, ctx.defender)
			elif card in ctx.defenses:
				_cull(game, ctx.defender)
		&"greedy_last":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				_greedy(game, ctx.seat)
			elif trigger == DurakGame.Trigger.ON_DEFENSE_PLAYED:
				_last(game)
		&"holdout":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				_holdout(game, ctx.seat)
		&"tithe":
			if trigger == DurakGame.Trigger.ON_REFILL:
				_tithe(game)
		&"singleout_ricochet":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				_request_singleout(game, ctx.seat)
		&"scramble_turnabout":
			if trigger == DurakGame.Trigger.ON_DEFENSE_SUCCESS and card in ctx.attacks:
				_scramble(game)
			elif trigger == DurakGame.Trigger.ON_DEFENSE_PLAYED:
				_turnabout(game)
		&"palm":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				_request_palm(game, ctx.seat)
		&"stack":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				_request_stack(game, ctx.seat)
		&"forge":
			if trigger == DurakGame.Trigger.ON_REFILL:
				_request_forge(game, ctx.seat)
		&"mirror":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				_mirror_attack(game, ctx.seat)
			elif trigger == DurakGame.Trigger.ON_DEFENSE_PLAYED:
				_mirror_defense(game, ctx.seat)
		&"samogon":
			if trigger == DurakGame.Trigger.ON_DEFENSE_SUCCESS and card in ctx.attacks and card in game.discard:
				game.discard.erase(card)
				game.clear_status(card)
				game.stuck.append({card = card, bouts = 2})
				game.effect_log.append("Spilt Samogon sticks to the table. It'll be back in two attacks")
		&"requisition":
			if trigger == DurakGame.Trigger.ON_DEFENSE_SUCCESS:
				_requisition(game, card, ctx)
		&"samizdat":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				_samizdat(game, card, ctx)
		&"solidarity":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				_solidarity(game, card, ctx)
		&"black_market":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				game.refill_from_discard[ctx.seat] = true
				game.effect_log.append("Black Market: P%d picks their refill from the discard pile this round" % ctx.seat)
		&"ration_card":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				_ration_card(game, ctx.seat)
		&"denunciation":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				game.request_special_choice(ctx.seat, "denounce", {}, "attack_resolve")
		&"propaganda":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				_propaganda(game, card)
		&"iron_curtain":
			if trigger == DurakGame.Trigger.ON_DEFENSE_PLAYED:
				for seat in game.num_players:
					if seat != game.attacker and seat != game.defender:
						game.throw_in_locked[seat] = true # this bout only
				game.effect_log.append("Iron Curtain: only P%d may throw in until this attack ends" % game.attacker)
		&"flame_hazard":
			if trigger == DurakGame.Trigger.ON_DEFENSE_SUCCESS:
				_flame_hazard(game, card, ctx)
		&"fallout":
			if trigger == DurakGame.Trigger.ON_PICKUP:
				_fallout(game, card, ctx)
		&"glass":
			if trigger in [DurakGame.Trigger.ON_DEFENSE_SUCCESS, DurakGame.Trigger.ON_PICKUP]:
				_glass(game, card, ctx)
		&"frostbite":
			if trigger == DurakGame.Trigger.ON_THROW_IN:
				_frostbite(game)
		&"purge":
			if trigger == DurakGame.Trigger.ON_REFILL:
				_purge(game, ctx.seat)
		_:
			pass # query hooks or engine rules only, no event


func refill_target(seat: int, game, base: int) -> int:
	# Millstone is while_held
	var target := base
	for c in game.hands[seat]:
		if c.special == &"millstone":
			target = 7
	return target


func attack_cap(_defender: int, game, base: int) -> int:
	# Overwhelm / Bulwark, checked live on every _can_add_attack().
	var result := base
	for pair in game.table:
		if pair.attack.special == &"overwhelm_bulwark":
			result += 2
	for pair in game.table:
		if pair.defense != null and pair.defense.special == &"overwhelm_bulwark":
			result = mini(result, 4) # Bulwark wins a tie with Overwhelm
	return result


## Deadweight leads only. The Joker defends only.
func can_play_attack(card: CardData, is_lead: bool, _game) -> bool:
	if card.special == &"deadweight":
		return is_lead
	if card.special == &"joker":
		return false
	return true


## Deadweight can't defend. The Joker can't be your last card once the talon's dry.
func can_play_defense(card: CardData, game) -> bool:
	if card.special == &"deadweight":
		return false
	if card.special == &"joker":
		for seat in game.num_players:
			if card in game.hands[seat]:
				return not (game.hands[seat].size() == 1 and game.deck.is_empty() \
					and game.reserves[seat].is_empty())
	return true


func any_rank_throw_in(game) -> bool:
	for pair in game.table:
		if pair.attack.special == &"blackout":
			return true
	return false


## Compel: the defender can't take while a Compel attack is unbeaten and a full
## defence is still possible.
func can_take(game) -> bool:
	var has_compel := false
	for pair in game.table:
		if pair.defense == null and pair.attack.special == &"compel_sidestep":
			has_compel = true
			break
	if not has_compel:
		return true
	return not game.can_full_defense(game.defender)


## Sidestep: this card may deflect without matching rank.
func can_deflect_any_rank(card: CardData, _game) -> bool:
	return card.special == &"compel_sidestep"


## Ricochet: this card's deflect lands one seat further.
func deflect_skips_one(card: CardData, _game) -> bool:
	return card.special == &"singleout_ricochet"


# --- Economy --------------------------------------------------------------

## Fires once per copy, then the card goes plain. Otherwise it could be thrown
## in and picked up again forever.
func _sift(game, card: CardData) -> void:
	var moved := mini(3, game.discard.size())
	for _i in moved:
		var idx: int = game.rng.randi_range(0, game.discard.size() - 1)
		game.deck.append(game.discard.pop_at(idx))
	if moved > 0:
		game.shuffle(game.deck)
		game.effect_log.append(
			"Sift shuffles %d card%s from the discard back into the talon" % [
				moved, "" if moved == 1 else "s"])
	else:
		# log the no-op too, so it doesn't look broken
		game.effect_log.append("Sift finds nothing in the discard to shuffle")
	card.special = &"" # spent, a plain card from now on


func _barbed(game, defender: int) -> void:
	game.refill_target_override[defender] = 7
	game.effect_log.append("Barbed refills P%d to 7 this round" % defender)


func _cull(game, seat: int) -> void:
	var hand: Array = game.hands[seat]
	if hand.is_empty():
		return
	var trump: int = game.trump_suit
	var worst: CardData = hand[0]
	for c in hand:
		if _card_price(c, trump) < _card_price(worst, trump):
			worst = c
	hand.erase(worst)
	game.discard.append(worst)
	game.effect_log.append("Cull discards P%d's %s" % [seat, str(worst)])


func _greedy(game, seat: int) -> void:
	game.refill_priority_seat = seat
	game.effect_log.append("Greedy gives P%d refill priority this round" % seat)


func _last(game) -> void:
	game.refill_last_seat = game.attacker
	game.effect_log.append("Last pushes P%d to refill last this round" % game.attacker)


# --- Payload ---------------------------------------------------------------
# Deadweight: can_play_*(). Millstone: refill_target(). Muzzle: DurakGame.is_muzzled().


func _card_price(card: CardData, trump: int) -> int:
	return card.rank + (100 if card.suit == trump else 0)


# --- Sleight ----------------------------------------------------------------

func _holdout(game, seat: int) -> void:
	if game.discard.is_empty():
		game.effect_log.append("Holdout finds nothing in the discard to take")
		return
	var idx: int = game.rng.randi_range(0, game.discard.size() - 1)
	var card: CardData = game.discard.pop_at(idx)
	game.hands[seat].append(card)
	game.effect_log.append("Holdout takes a card from the discard into P%d's hand" % seat)


## Every player discards their priciest card, Tithe included.
func _tithe(game) -> void:
	var trump: int = game.trump_suit
	var count := 0
	for seat in game.num_players:
		if game.is_out[seat] or game.hands[seat].is_empty():
			continue
		var hand: Array = game.hands[seat]
		var best: CardData = hand[0]
		for c in hand:
			if _card_price(c, trump) > _card_price(best, trump):
				best = c
		hand.erase(best)
		game.discard.append(best)
		count += 1
	if count > 0:
		game.effect_log.append("Tithe collects each player's highest card")
	else:
		game.effect_log.append("Tithe finds no hands to collect from")


# --- Mid-effect player choices ---------------------------------------------
# DurakGame pauses and resumes. What a choice offers and does is decided here.

## Legal "special_choice" actions for the deciding seat.
func special_choice_actions(choice: Dictionary, game, seat: int) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	match choice.kind:
		"palm", "singleout", "denounce":
			for other in game.num_players:
				if other == seat or game.is_out[other]:
					continue
				if choice.kind == "palm" and game.hands[other].is_empty():
					continue
				# never make the attacker defend
				if choice.kind == "singleout" and other == game.attacker:
					continue
				actions.append({type = "special_choice", player = seat, target = other})
		"stack", "black_market":
			for card in choice.pool:
				actions.append({type = "special_choice", player = seat, card = card})
		"forge_target":
			for card in game.hands[seat]:
				actions.append({type = "special_choice", player = seat, card = card})
		"forge_source":
			for card in game.hands[seat]:
				if card == choice.target:
					continue
				actions.append({type = "special_choice", player = seat, card = card, target = 0}) # rank
				if card.suit != game.trump_suit:
					actions.append({type = "special_choice", player = seat, card = card, target = 1}) # suit
	return actions


## Apply one choice step. true = resolved, false = more steps (state kept in `choice`).
func apply_special_choice(choice: Dictionary, game, seat: int, action: Dictionary) -> bool:
	match choice.kind:
		"palm":
			_finish_palm(game, seat, action.target)
			return true
		"singleout":
			_finish_singleout(game, seat, action.target)
			return true
		"denounce":
			_finish_denounce(game, action.target)
			return true
		"stack":
			choice.order.append(action.card)
			choice.pool.erase(action.card)
			if not choice.pool.is_empty():
				return false
			_finish_stack(game, seat, choice.order)
			return true
		"black_market":
			choice.pool.erase(action.card)
			choice.taken.append(action.card)
			game.discard.erase(action.card)
			game.hands[seat].append(action.card)
			if choice.taken.size() < choice.picks and not choice.pool.is_empty():
				return false
			game.effect_log.append("Black Market: P%d takes %d card%s from the discard" % [
				seat, choice.taken.size(), "" if choice.taken.size() == 1 else "s"])
			return true
		"forge_target":
			choice.kind = "forge_source"
			choice.target = action.card
			return false
		"forge_source":
			var mode := "suit" if action.get("target", 0) == 1 else "rank"
			_finish_forge(game, seat, choice.target, action.card, mode)
			return true
	return true


## Palm: swap a random card with a chosen opponent. No-op if nobody has cards,
## since a choice with no targets would deadlock the table.
func _request_palm(game, seat: int) -> void:
	var has_target := false
	for other in game.num_players:
		if other != seat and not game.is_out[other] and not game.hands[other].is_empty():
			has_target = true
			break
	if not has_target:
		game.effect_log.append("Palm finds no one to trade with")
		return
	game.request_special_choice(seat, "palm", {}, "attack_resolve")


func _finish_palm(game, seat: int, target: int) -> void:
	var mine: Array = game.hands[seat]
	var theirs: Array = game.hands[target]
	if mine.is_empty() or theirs.is_empty():
		return
	var mine_card: CardData = mine[game.rng.randi_range(0, mine.size() - 1)]
	var their_card: CardData = theirs[game.rng.randi_range(0, theirs.size() - 1)]
	mine.erase(mine_card)
	theirs.erase(their_card)
	mine.append(their_card)
	theirs.append(mine_card)
	game.effect_log.append("Palm trades a card between P%d and P%d" % [seat, target])


## Singleout: the thrower picks who defends. Always has a valid target.
func _request_singleout(game, seat: int) -> void:
	game.request_special_choice(seat, "singleout", {}, "attack_resolve")


func _finish_singleout(game, _seat: int, target: int) -> void:
	game.defender = target
	game.set_attack_limit()
	game.effect_log.append("Singleout makes P%d the defender this bout" % target)


## Stack: reorder the talon's top 5, one pick at a time. Skipped on an empty talon.
func _request_stack(game, seat: int) -> void:
	if game.deck.is_empty():
		game.effect_log.append("Stack finds an empty talon to look at")
		return
	var n: int = mini(5, game.deck.size())
	var pool: Array = game.deck.slice(game.deck.size() - n, game.deck.size())
	game.request_special_choice(seat, "stack", {pool = pool, order = []}, "attack_resolve")


func _finish_stack(game, seat: int, order: Array) -> void:
	var n: int = order.size()
	for i in n:
		game.deck[game.deck.size() - n + i] = order[n - 1 - i] # order[0] = drawn first
	game.effect_log.append("Stack rearranges the talon's top %d cards for P%d" % [n, seat])


## Forge: a card copies another's rank or suit until the bout ends. Needs a second
## card to copy from.
func _request_forge(game, seat: int) -> void:
	if game.hands[seat].size() < 2:
		game.effect_log.append("Forge finds nothing else in P%d's hand to copy" % seat)
		return
	game.request_special_choice(seat, "forge_target", {}, "refill_continue")


func _finish_forge(game, seat: int, target: CardData, source: CardData, mode: String) -> void:
	game.forge_overrides.append({card = target, rank = target.rank, suit = target.suit})
	var was := str(target)
	if mode == "rank":
		target.rank = source.rank
	else:
		target.suit = source.suit
	game.effect_log.append("Forge turns P%d's %s into %s" % [seat, was, str(target)])


## Scramble: shuffle the seating for the rest of the match, 4+ players only.
func _scramble(game) -> void:
	if game.num_players < 4:
		game.effect_log.append("Scramble needs at least 4 players to shuffle seating")
		return
	game.shuffle(game.turn_order)
	game.effect_log.append("Scramble shuffles the seating order for the rest of the match")


func _turnabout(game) -> void:
	game.turn_direction *= -1
	game.effect_log.append("Turnabout reverses the direction of play")


## Mirror: peeks go to private_log so only the peeker sees them.
func _mirror_attack(game, seat: int) -> void:
	var defender_hand: Array = game.hands[game.defender]
	if defender_hand.is_empty():
		return
	var pool: Array = defender_hand.duplicate()
	game.shuffle(pool)
	var peek: Array = pool.slice(0, mini(3, pool.size()))
	var shown: Array = peek.map(func(c): return str(c))
	# `picks` feed the dossier, `text` the log
	game.private_log.append({seat = seat, target = game.defender,
		picks = peek.map(func(c): return {card = c, owner = game.defender}),
		text = "Mirror reveals %d of P%d's cards: %s" % [peek.size(), game.defender, ", ".join(shown)]})


func _mirror_defense(game, seat: int) -> void:
	var lines: Array[String] = []
	var picks: Array = []
	for other in game.num_players:
		if other == seat or game.is_out[other] or game.hands[other].is_empty():
			continue
		var pool: Array = game.hands[other]
		var card: CardData = pool[game.rng.randi_range(0, pool.size() - 1)]
		lines.append("P%d: %s" % [other, str(card)])
		picks.append({card = card, owner = other})
	if not lines.is_empty():
		game.private_log.append({seat = seat, target = -1, picks = picks,
			text = "Mirror peeks at one card from each opponent - %s" % ", ".join(lines)})


# --- Cross-family + Hazards --------------------------------------------------

## Requisition: beating a special with it keeps that special.
func _requisition(game, card: CardData, ctx: Dictionary) -> void:
	for pair in ctx.pairs:
		if pair.defense == card and pair.attack.is_special() and pair.attack in game.discard:
			game.discard.erase(pair.attack)
			game.hands[ctx.defender].append(pair.attack)
			game.effect_log.append("Requisition seizes %s for P%d" % [
				SpecialCards.DEFS[pair.attack.special].name, ctx.defender])


## Samizdat: re-runs the last special thrown in, for its own thrower.
func _samizdat(game, card: CardData, ctx: Dictionary) -> void:
	var copy: StringName = game.last_throw_in_special
	if copy == &"":
		game.effect_log.append("Samizdat finds nothing to copy yet")
		return
	game.effect_log.append("Samizdat copies %s" % SpecialCards.DEFS[copy].name)
	handle(copy, card, DurakGame.Trigger.ON_THROW_IN, game, ctx)


## Solidarity: other specials on the table re-fire for its thrower, via _fire()
## so choices pause as usual.
func _solidarity(game, card: CardData, ctx: Dictionary) -> void:
	var others: Array[CardData] = []
	for pair in game.table:
		if pair.attack != card and pair.attack.special in THROW_IN_EFFECTS:
			others.append(pair.attack)
	if others.is_empty():
		game.effect_log.append("Solidarity has no comrades on the table")
		return
	game.effect_log.append("Solidarity rallies %d special%s on the table" % [
		others.size(), "" if others.size() == 1 else "s"])
	game.fire(DurakGame.Trigger.ON_THROW_IN, others, ctx)


func _ration_card(game, seat: int) -> void:
	for s in game.num_players:
		game.refill_target_override[s] = 5
	game.refill_priority_seat = seat
	game.effect_log.append("Ration Card: everyone refills to 5 this round, P%d first" % seat)


func _finish_denounce(game, target: int) -> void:
	game.denounced_seat = target
	var cursed: bool = game.hands[target].any(func(c): return c.special in CURSES)
	game.effect_log.append("Denunciation names P%d to defend next. %s" % [
		target, "They hold a Curse" if cursed else "No Curses on them"])


## Propaganda: counts as trump until the bout ends, reverted like Forge.
func _propaganda(game, card: CardData) -> void:
	if card.suit == game.trump_suit:
		game.effect_log.append("Propaganda is already a trump")
		return
	game.forge_overrides.append({card = card, rank = card.rank, suit = card.suit})
	card.suit = game.trump_suit
	game.effect_log.append("Propaganda: this card counts as a trump until the round ends")


## Flame Hazard: every pair it was in burns.
func _flame_hazard(game, card: CardData, ctx: Dictionary) -> void:
	for pair in ctx.pairs:
		if pair.attack != card and pair.defense != card:
			continue
		var burnt: Array[String] = []
		for c in [pair.attack, pair.defense]:
			if c != null and c in game.discard:
				game.burn(c)
				burnt.append(str(c))
		if not burnt.is_empty():
			game.effect_log.append("Flame Hazard burns %s" % " and ".join(burnt))


## Fallout: 1-2 picked-up cards (via game.rng so peers agree) get irradiated.
func _fallout(game, card: CardData, ctx: Dictionary) -> void:
	var pool: Array = ctx.cards.filter(func(c): return c != card and c in game.hands[ctx.seat] and c.status == &"")
	if pool.is_empty():
		game.effect_log.append("Fallout finds nothing to irradiate")
		return
	game.shuffle(pool)
	var count := clampi(roundi(ctx.cards.size() * 0.1), 1, 2)
	for c in pool.slice(0, count):
		game.set_status(c, &"irradiated", 2)
	game.effect_log.append("Fallout irradiates %d of P%d's cards for two attacks. They can't defend" % [
		mini(count, pool.size()), ctx.seat])


## Glass: shatters whenever it leaves the table. Whoever played it refills one fewer.
func _glass(game, card: CardData, ctx: Dictionary) -> void:
	var owner: int = ctx.defender # a defence card can only be the defender's
	for pair in ctx.pairs:
		if pair.attack == card:
			owner = pair.thrower
	game.burn(card)
	game.glass_short[owner] = game.glass_short.get(owner, 0) + 1
	game.effect_log.append("Glass shatters. P%d refills one card fewer" % owner)


func _frostbite(game) -> void:
	var hand: Array = game.hands[game.defender]
	var best: CardData = null
	for c in hand:
		if c.status == &"frozen" or c.special == &"joker":
			continue
		if best == null or _card_price(c, game.trump_suit) > _card_price(best, game.trump_suit):
			best = c
	if best == null:
		game.effect_log.append("Frostbite finds nothing to freeze")
		return
	game.set_status(best, &"frozen", 2)
	game.effect_log.append("Frostbite freezes P%d's best card" % game.defender)


func _purge(game, seat: int) -> void:
	var burnt := 0
	for c in game.hands[seat].duplicate():
		if c.special in CURSES:
			game.burn(c)
			burnt += 1
		elif c.status != &"":
			game.clear_status(c)
	game.effect_log.append("Purge burns %d Curse%s in P%d's hand" % [burnt, "" if burnt == 1 else "s", seat])
