extends SceneTree

const GAMES := 3000
## Random play can run very long (reserves add cards). Hitting this guard is
## counted separately, not as a failure.
const STEP_GUARD := 100000
const PLAYER_COUNTS := [2, 3, 4, 5, 6, 8, 12]


## Coverage tallies (games where each thing happened), not assertions.
static var _deflect_seen := 0

static var _overwhelm_bulwark_seen := 0

static var _draft_pick_seen := 0
static var _reserve_draw_seen := 0

## while_held specials seen in a hand
const WHILE_HELD_IDS: Array[StringName] = [&"light", &"millstone", &"deadweight", &"muzzle"]
static var _while_held_seen := {}

## Event specials that logged something (logs start with the card name).
const EVENT_KEYWORDS := ["Sift", "Barbed", "Cull", "Greedy", "Last", "Holdout", "Tithe",
	"Rebound", "Singleout", "Scramble", "Turnabout", "Palm", "Forge", "Stack",
	"Requisition", "Samizdat", "Solidarity", "Black Market", "Ration Card", "Denunciation",
	"Propaganda", "Iron Curtain", "Flame Hazard", "Fallout", "Frostbite", "Purge", "Joker",
	"Spilt Samogon sticks", "Spilt Samogon comes"]
static var _event_seen := {}

## Query-only specials seen on the table (they never log).
const QUERY_ONLY_IDS: Array[StringName] = [&"compel_sidestep", &"riveted_rebound", &"blackout"]
static var _query_only_seen := {}


func _initialize() -> void:
	var failures := 0
	var capped := 0
	var longest := 0
	var by_count := {}

	for i in GAMES:
		var players: int = PLAYER_COUNTS[i % PLAYER_COUNTS.size()]
		var result := _play_random_game(i + 1, players)
		longest = maxi(longest, result.steps)
		by_count[players] = by_count.get(players, 0) + 1
		if result.get("capped", false):
			capped += 1
		elif not result.ok:
			failures += 1
			push_error("seed %d (%dp), step %d: %s" % [i + 1, players, result.steps, result.msg])
		if (i + 1) % 500 == 0:
			print("... %d / %d games (failures %d, capped %d so far)" % [i + 1, GAMES, failures, capped])

	print("ran %d games | failures: %d | hit the step guard (not a failure - see STEP_GUARD's doc comment): %d | longest game: %d steps" % [
		GAMES, failures, capped, longest])
	print("games per player count: %s" % by_count)
	print("games where deflect was offered: %d / %d" % [_deflect_seen, GAMES])
	print("games where overwhelm_bulwark was played: %d / %d" % [_overwhelm_bulwark_seen, GAMES])
	print("games where a draft pick was made: %d / %d" % [_draft_pick_seen, GAMES])
	print("games where a reserve card was drawn: %d / %d" % [_reserve_draw_seen, GAMES])
	print("games where each while-held special was active: %s / %d" % [_while_held_seen, GAMES])
	print("games where each event-fired special logged an effect: %s / %d" % [_event_seen, GAMES])
	print("games where each query-only special was on the table: %s / %d" % [_query_only_seen, GAMES])
	quit(1 if failures > 0 else 0)


var _this_game_saw_deflect := false
var _this_game_saw_overwhelm_bulwark := false
var _this_game_while_held: Dictionary = {}
var _this_game_events: Dictionary = {}
var _this_game_query_only: Dictionary = {}
var _this_game_drafted := false
var _this_game_drew_reserve := false
var _this_game_stuck: Dictionary = {} # true while stuck, false once back


func _play_random_game(game_seed: int, players: int) -> Dictionary:
	seed(game_seed)
	var game := DurakGame.new(players, game_seed, SpecialEffects.new())
	var steps := 0
	_this_game_saw_deflect = false
	_this_game_saw_overwhelm_bulwark = false
	_this_game_while_held = {}
	_this_game_events = {}
	_this_game_query_only = {}
	_this_game_drafted = false
	_this_game_drew_reserve = false
	_this_game_stuck = {}

	while not game.is_finished():
		steps += 1
		if steps > STEP_GUARD:
			# slow, not stuck, see STEP_GUARD
			return {ok = true, steps = steps, capped = true}

		var problem := _check_invariants(game)
		if problem != "":
			return {ok = false, steps = steps, msg = problem}

		# Spilt Samogon sticks once
		var now_stuck := game.stuck.map(func(e): return e.card)
		for card in _this_game_stuck:
			if card not in now_stuck:
				_this_game_stuck[card] = false
		for card in now_stuck:
			if _this_game_stuck.get(card, true) == false:
				return {ok = false, steps = steps, msg = "Spilt Samogon %s stuck a second time" % card}
			_this_game_stuck[card] = true

		if not _this_game_saw_overwhelm_bulwark:
			for pair in game.table:
				if pair.attack.special == &"overwhelm_bulwark" \
				or (pair.defense != null and pair.defense.special == &"overwhelm_bulwark"):
					_this_game_saw_overwhelm_bulwark = true
					_overwhelm_bulwark_seen += 1
					break

		for id in QUERY_ONLY_IDS:
			if _this_game_query_only.has(id):
				continue
			for pair in game.table:
				if pair.attack.special == id or (pair.defense != null and pair.defense.special == id):
					_this_game_query_only[id] = true
					_query_only_seen[id] = _query_only_seen.get(id, 0) + 1
					break

		for id in WHILE_HELD_IDS:
			if _this_game_while_held.has(id):
				continue
			for hand in game.hands:
				if hand.any(func(c): return c.special == id):
					_this_game_while_held[id] = true
					_while_held_seen[id] = _while_held_seen.get(id, 0) + 1
					break

		var legal := game.get_all_legal_actions()
		if legal.is_empty():
			return {ok = false, steps = steps,
				msg = "no legal action, phase=%d, not finished" % game.phase}

		var saw_deflect := false
		for action in legal:
			if action.type == "take" and _unbeaten_count(game) == 0:
				return {ok = false, steps = steps,
					msg = "take offered on a fully-beaten table"}
			if action.type == "deflect":
				saw_deflect = true
		if saw_deflect and not _this_game_saw_deflect:
			_this_game_saw_deflect = true
			_deflect_seen += 1

		var action: Dictionary = legal[randi() % legal.size()]
		var reserve_before := 0
		for r in game.reserves:
			reserve_before += r.size()
		if not game.apply_action(action):
			return {ok = false, steps = steps,
				msg = "apply_action rejected a legal action: %s" % action}

		if action.type == "draft_pick" and not _this_game_drafted:
			_this_game_drafted = true
			_draft_pick_seen += 1
		var reserve_after := 0
		for r in game.reserves:
			reserve_after += r.size()
		if reserve_after < reserve_before and not _this_game_drew_reserve:
			_this_game_drew_reserve = true
			_reserve_draw_seen += 1

		for msg in game.effect_log:
			for kw in EVENT_KEYWORDS:
				if not _this_game_events.has(kw) and msg.begins_with(kw):
					_this_game_events[kw] = true
					_event_seen[kw] = _event_seen.get(kw, 0) + 1

	var problem := _check_invariants(game)
	if problem != "":
		return {ok = false, steps = steps, msg = "post-game: " + problem}

	var sorted_order: Array = game.finish_order.duplicate()
	sorted_order.sort()
	var expected: Array = range(game.num_players)
	if sorted_order != expected:
		return {ok = false, steps = steps,
			msg = "finish_order not a permutation of %s: %s" % [expected, game.finish_order]}

	return {ok = true, steps = steps, loser = game.loser}


func _check_invariants(game: DurakGame) -> String:
	# reserve cards are made on the spot, so the total grows with each pick
	var pool: int = game.pool_size() + game.reserve_cards_created
	if game.total_card_count() != pool:
		return "card count = %d (pool %d)" % [game.total_card_count(), pool]

	if _all_cards(game).size() != pool:
		return "loose card count = %d (pool %d)" % [_all_cards(game).size(), pool]

	# exactly one Joker per game
	var jokers := _all_cards(game).filter(func(c): return c.special == &"joker").size()
	if jokers != 1:
		return "%d Jokers in play (want exactly 1)" % jokers

	# frozen cards never defend or get thrown in, irradiated never defend.
	# Skipped when no card has a status, for speed.
	var any_status := false
	for hand in game.hands:
		if hand.any(func(c): return c.status != &""):
			any_status = true
			break
	for action in (game.get_all_legal_actions() if any_status else []):
		if not action.has("card"):
			continue
		var st: StringName = action.card.status
		if action.type == "defend" and st != &"":
			return "%s card offered as a defend" % st
		if action.type == "attack" and st == &"frozen" and not game.table.is_empty():
			return "frozen card offered as a throw-in"

	if not game.is_finished():
		if game.defender == game.attacker:
			return "defender == attacker"
		if game.is_out[game.defender] or game.is_out[game.attacker]:
			return "an out player is attacking/defending"

	var reserve_problem := _check_reserve(game)
	if reserve_problem != "":
		return reserve_problem
	var cap_problem := _check_attack_cap(game)
	if cap_problem != "":
		return cap_problem
	var deadweight_problem := _check_deadweight(game)
	if deadweight_problem != "":
		return deadweight_problem
	return _check_muzzle(game)


## Draft/reserve: picks <= DRAFT_ROUNDS, reserve <= RESERVE_CAP, only real
## non-curse specials offered, nobody goes out with reserve cards left.
func _check_reserve(game: DurakGame) -> String:
	for seat in game.num_players:
		if game.is_out[seat] and not game.reserves[seat].is_empty():
			return "seat %d is out with %d cards still in reserve" % [
				seat, game.reserves[seat].size()]
		if game.draft_picks_used[seat] > DurakGame.DRAFT_ROUNDS:
			return "seat %d has drafted %d times (cap %d)" % [
				seat, game.draft_picks_used[seat], DurakGame.DRAFT_ROUNDS]
		if game.reserves[seat].size() > DurakGame.RESERVE_CAP:
			return "seat %d's reserve holds %d cards (cap %d)" % [
				seat, game.reserves[seat].size(), DurakGame.RESERVE_CAP]
		for card in game.reserves[seat]:
			if not card.is_special():
				return "seat %d's reserve holds a non-special card" % seat
		for card in game.draft_offers[seat]:
			if not card.is_special():
				return "seat %d was offered a non-special card" % seat
			if card.special in DurakGame.CURSE_POOL:
				return "seat %d was offered a curse (%s) by the draft" % [seat, card.special]
	return ""


## Overwhelm/Bulwark: once at the cap, no more attacks are offered.
func _check_attack_cap(game: DurakGame) -> String:
	# a count, since each Overwhelm on the table adds +2
	var overwhelm_count := 0
	var has_bulwark := false
	for pair in game.table:
		if pair.attack.special == &"overwhelm_bulwark":
			overwhelm_count += 1
		if pair.defense != null and pair.defense.special == &"overwhelm_bulwark":
			has_bulwark = true
	if overwhelm_count == 0 and not has_bulwark:
		return ""

	var cap := game.attack_limit + overwhelm_count * 2
	if has_bulwark:
		cap = mini(cap, 4)
	if game.table.size() < cap:
		return ""

	for seat in game.num_players:
		if seat == game.defender or game.is_out[seat] or game.hands[seat].is_empty():
			continue
		for action in game.get_legal_actions(seat):
			if action.type == "attack":
				return "seat %d offered an attack at the cap (%d, overwhelm_count=%d bulwark=%s)" % [
					seat, cap, overwhelm_count, has_bulwark]
	return ""


## Deadweight: never a defence, never a throw-in. Skipped when none is in play, for speed.
func _check_deadweight(game: DurakGame) -> String:
	var in_play := false
	for hand in game.hands:
		if hand.any(func(c): return c.special == &"deadweight"):
			in_play = true
			break
	if not in_play:
		for pair in game.table:
			if pair.attack.special == &"deadweight" \
			or (pair.defense != null and pair.defense.special == &"deadweight"):
				in_play = true
				break
	if not in_play:
		return ""

	for action in game.get_all_legal_actions():
		if action.type == "defend" and action.card.special == &"deadweight":
			return "Deadweight offered as a defend"
		if action.type == "attack" and action.card.special == &"deadweight" and not game.table.is_empty():
			return "Deadweight offered as a throw-in (table not empty)"
	return ""


## Muzzle / Iron Curtain: no throw-ins offered to a locked seat. Leading is fine.
func _check_muzzle(game: DurakGame) -> String:
	if game.table.is_empty():
		return ""
	for seat in game.num_players:
		if not game._throw_in_locked.has(seat) and not game.is_muzzled(seat):
			continue
		for action in game.get_legal_actions(seat):
			if action.type == "attack":
				return "seat %d muzzled but offered an attack" % seat
	return ""


func _unbeaten_count(game: DurakGame) -> int:
	var count := 0
	for pair in game.table:
		if pair.defense == null:
			count += 1
	return count


func _all_cards(game: DurakGame) -> Array:
	var cards: Array = []
	cards.append_array(game.deck)
	cards.append_array(game.discard)
	for hand in game.hands:
		cards.append_array(hand)
	for pair in game.table:
		cards.append(pair.attack)
		if pair.defense != null:
			cards.append(pair.defense)
	for reserve in game.reserves:
		cards.append_array(reserve)
	cards.append_array(game.burned)
	for entry in game.stuck:
		cards.append(entry.card)
	return cards
