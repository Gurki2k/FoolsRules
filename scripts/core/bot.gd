class_name Bot
## Simple heuristic AI. Never deflects, prefers passing over throwing in.

## One legal action for the bot that should move now, or {} if only `excluded_seats`
## (humans) have moves.
static func pick(game: DurakGame, excluded_seats: Array = []) -> Dictionary:
	var actions: Array[Dictionary] = []
	for seat in game.num_players:
		if seat not in excluded_seats:
			actions.append_array(game.get_legal_actions(seat))
	if actions.is_empty():
		return {}

	var trump: int = game.trump_suit

	# Draft picks first, or a busy table could starve them.
	var drafts := actions.filter(func(action): return action.type == "draft_pick")
	if not drafts.is_empty():
		# Plain randi(), not game._rng: bots run on the host only, so using the shared
		# RNG would desync everyone else.
		return drafts[randi_range(0, drafts.size() - 1)]
		# Pending special choices are handled the same way.
	var specials := actions.filter(func(action): return action.type == "special_choice")
	if not specials.is_empty():
		return specials[randi_range(0, specials.size() - 1)] # see above

	# Defend with the cheapest card that works.
	var defends := actions.filter(func(action): return action.type == "defend")
	if not defends.is_empty():
		return _cheapest(defends, trump)

	var attacks := actions.filter(func(action): return action.type == "attack")

	# Lead the cheapest card.
	if game.table.is_empty() and not attacks.is_empty():
		return _cheapest(attacks, trump)

	# Prefer passing...
	var passes := actions.filter(func(action): return action.type == "pass")
	if not passes.is_empty():
		return passes[0]

	# ...but if forced, throw in the cheapest non-trump.
	var non_trump_throws := attacks.filter(func(action): return action.card.suit != trump)
	if not non_trump_throws.is_empty():
		return _cheapest(non_trump_throws, trump)

	# Otherwise take.
	var takes := actions.filter(func(action): return action.type == "take")
	if not takes.is_empty():
		return takes[0]

	for action in actions:
		if action.type != "deflect":
			return action
	return actions[0]


static func _cheapest(card_actions: Array, trump: int) -> Dictionary:
	var best: Dictionary = card_actions[0]
	for action in card_actions:
		if _card_value(action.card, trump) < _card_value(best.card, trump):
			best = action
	return best


static func _card_value(card: CardData, trump: int) -> int:
	if card.special == &"joker":
		return 1000
	return card.rank + (100 if card.suit == trump else 0)
