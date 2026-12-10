class_name SpecialCards
extends RefCounted
## Special card catalogue: names, families, triggers, rules text.

## Card family. `while_held` effects have no event, the engine queries them.
enum Family { ECONOMY, TABLE_SHAPE, PAYLOAD, DEFLECT, JOKER, SLEIGHT, HAZARD }

## Frame paint per family. Muted military colours.
const FAMILY_COLORS := {
	Family.ECONOMY: Color(0.42, 0.45, 0.22),
	Family.TABLE_SHAPE: Color(0.34, 0.42, 0.50),
	Family.PAYLOAD: Color(0.17, 0.15, 0.14),
	Family.DEFLECT: Color(0.26, 0.46, 0.40),
	Family.JOKER: Color(0.56, 0.58, 0.58),
	Family.SLEIGHT: Color(0.62, 0.18, 0.14),
	Family.HAZARD: Color(0.80, 0.62, 0.16),
}
## Hazards get black/ochre stripes instead of a 7th solid colour.
const FAMILY_STRIPES := [Family.HAZARD]
## Player-facing category name and blurb (Card Archive headings).
const FAMILY_INFO := {
	Family.ECONOMY: ["Refills", "Change how many cards get drawn, and who draws first."],
	Family.TABLE_SHAPE: ["Attack Rules", "Bend an attack's rules. How big it can get, whether you can give up, how you can pass."],
	Family.DEFLECT: ["Redirect", "Change who has to defend. Send it back, skip a seat, reshuffle the seating."],
	Family.SLEIGHT: ["Tricks", "Cheat a little. Peek at hands, rig the deck, swap or steal cards."],
	Family.PAYLOAD: ["Curses", "Bad cards hidden in the deck. Get rid of them fast."],
	Family.JOKER: ["The Joker", "Unbeatable in defence. One per game."],
	Family.HAZARD: ["Hazards", "Fire, fallout, frost and glass. Dangers that burn, poison, freeze or shatter the cards themselves."],
}
const FAMILY_OUTLINES := {
	Family.PAYLOAD: Color(0.62, 0.30, 0.12),
	Family.HAZARD: Color(0.10, 0.09, 0.07),
}

## id -> {name, family, rank_hint, note, trigger}, or for dual cards
## {name, family, rank_hint, dual = true, attack = {trigger, note}, defense = {trigger, note}}.
## Optional `when` overrides the tooltip's trigger line. Lower rank_hint = stronger.
const DEFS := {
	# --- The Joker ----
	&"joker": {
		name = "Joker", family = Family.JOKER, trigger = &"on_defense_played",
		rank_hint = 0, note = "Beats anything. No more throw-ins this attack. Can't be your last card",
	},

	# --- Economy ----
	&"barbed_cull": {
		name = "Barbed / Cull", family = Family.ECONOMY, dual = true, rank_hint = 7,
		attack = {trigger = &"on_defense_success",
			note = "The defender refills to 7 this round"},
		defense = {trigger = &"on_defense_success",
			note = "Discard one card from your hand, face-up"},
	},
	&"greedy_last": {
		name = "Greedy / Last", family = Family.ECONOMY, dual = true, rank_hint = 9,
		attack = {trigger = &"on_throw_in", note = "You refill first this round"},
		defense = {trigger = &"on_defense_played",
			note = "The attacker refills last this round"},
	},
	&"sift": {
		name = "Sift", family = Family.ECONOMY, trigger = &"on_pickup",
		rank_hint = 7, note = "Shuffle 3 discarded cards back into the talon. Works once",
	},

	# --- Table-shape ----
	&"overwhelm_bulwark": {
		name = "Overwhelm / Bulwark", family = Family.TABLE_SHAPE, dual = true, rank_hint = 6,
		attack = {trigger = &"on_throw_in",
			note = "Attack with up to 2 more cards than the defender holds"},
		defense = {trigger = &"on_defense_played",
			note = "This attack caps at 4 cards"},
	},
	&"compel_sidestep": {
		name = "Compel / Sidestep", family = Family.TABLE_SHAPE, dual = true, rank_hint = 7,
		attack = {trigger = &"on_throw_in",
			note = "The defender can't take if they could beat everything"},
		defense = {trigger = &"on_defense_played",
			note = "Pass with any rank"},
	},

	# --- Payload (curses) ----
	&"deadweight": {
		name = "Deadweight", family = Family.PAYLOAD, trigger = &"while_held",
		rank_hint = 6, note = "Can only lead an attack. Never thrown in, never defends",
	},
	&"millstone": {
		name = "Millstone", family = Family.PAYLOAD, trigger = &"while_held",
		rank_hint = 6, note = "You refill to 7",
	},
	&"muzzle": {
		name = "Muzzle", family = Family.PAYLOAD, trigger = &"while_held",
		rank_hint = 7, note = "You can't throw in. Lead or defend with it to get rid of it",
	},

	# --- Deflect ----
	&"riveted_rebound": {
		name = "Riveted / Rebound", family = Family.DEFLECT, dual = true, rank_hint = 9,
		attack = {trigger = &"on_throw_in", note = "This attack can't be passed"},
		defense = {trigger = &"on_defense_played",
			note = "Pass it back to whoever attacked you, once per attack"},
	},
	&"singleout_ricochet": {
		name = "Singleout / Ricochet", family = Family.DEFLECT, dual = true, rank_hint = 9,
		attack = {trigger = &"on_throw_in",
			note = "Pick who defends this attack"},
		defense = {trigger = &"on_defense_played",
			note = "Your pass skips a player"},
	},
	&"scramble_turnabout": {
		name = "Scramble / Turnabout", family = Family.DEFLECT, dual = true, rank_hint = 6,
		attack = {trigger = &"on_defense_success",
			note = "Shuffle the seating for the rest of the game, with 4 or more players"},
		defense = {trigger = &"on_defense_played", note = "Play direction reverses for good"},
	},

	# --- Sleight ----
	&"stack": {
		name = "Stack", family = Family.SLEIGHT, trigger = &"on_throw_in",
		rank_hint = 6, note = "Reorder the talon's top 5 cards",
	},
	&"palm": {
		name = "Palm", family = Family.SLEIGHT, trigger = &"on_throw_in",
		rank_hint = 8, note = "Swap a random card with an opponent you pick",
	},
	&"holdout": {
		name = "Holdout", family = Family.SLEIGHT, trigger = &"on_throw_in",
		rank_hint = 7, note = "Take a random card from the discard",
	},
	&"mirror": {
		name = "Mirror", family = Family.SLEIGHT, dual = true, rank_hint = 9,
		attack = {trigger = &"on_throw_in", note = "Peek at 3 random cards in the defender's hand"},
		defense = {trigger = &"on_defense_played",
			note = "Peek at 1 random card from each other player"},
	},
	&"forge": {
		name = "Forge", family = Family.SLEIGHT, trigger = &"on_refill",
		rank_hint = 7, note = "One of your cards copies another's suit or rank until the next attack ends. Can't copy trump",
	},
	&"samogon": {
		name = "Spilt Samogon", family = Family.SLEIGHT, trigger = &"on_defense_success",
		when = "When it's beaten as an attack",
		rank_hint = 8, note = "Sticks to the table edge, then comes back two attacks later as a plain extra attack",
	},
	&"requisition": {
		name = "Requisition", family = Family.SLEIGHT, trigger = &"on_defense_success",
		when = "When you beat an attack with it",
		rank_hint = 9, note = "If it beat a special, you keep that special",
	},
	&"samizdat": {
		name = "Samizdat", family = Family.SLEIGHT, trigger = &"on_throw_in",
		rank_hint = 8, note = "Copies the last special thrown in",
	},
	&"solidarity": {
		name = "Solidarity", family = Family.SLEIGHT, trigger = &"on_throw_in",
		rank_hint = 7, note = "Every other special on the table fires again, for you",
	},

	# --- Refills ----
	&"black_market": {
		name = "Black Market", family = Family.ECONOMY, trigger = &"on_throw_in",
		rank_hint = 8, note = "Next refill, take 1 of the last 5 discards first",
	},
	&"ration_card": {
		name = "Ration Card", family = Family.ECONOMY, trigger = &"on_throw_in",
		rank_hint = 6, note = "Everyone refills to 5 this round, and you go first",
	},

	# --- Redirect / Attack Rules ----
	&"denunciation": {
		name = "Denunciation", family = Family.DEFLECT, trigger = &"on_throw_in",
		rank_hint = 8, note = "Pick who defends next. Everyone learns if they hold a Curse",
	},
	&"propaganda": {
		name = "Propaganda", family = Family.TABLE_SHAPE, trigger = &"on_throw_in",
		rank_hint = 7, note = "It counts as trump until this attack ends",
	},
	&"iron_curtain": {
		name = "Iron Curtain", family = Family.TABLE_SHAPE, trigger = &"on_defense_played",
		rank_hint = 9, note = "Only the lead attacker can throw in this attack",
	},

	# --- Hazards ----
	&"flame_hazard": {
		name = "Flame Hazard", family = Family.HAZARD, trigger = &"on_defense_success",
		when = "When it beats a card, or is beaten",
		rank_hint = 8, note = "Both cards burn, out of the game for good. Even a Curse",
	},
	&"fallout": {
		name = "Fallout", family = Family.HAZARD, trigger = &"on_pickup",
		rank_hint = 7, note = "1-2 of the picked-up cards can't defend for the next two attacks",
	},
	&"frostbite": {
		name = "Frostbite", family = Family.HAZARD, trigger = &"on_throw_in",
		rank_hint = 6, note = "The defender's best card is frozen until the next attack ends",
	},
	&"blackout": {
		name = "Blackout", family = Family.HAZARD, trigger = &"while_held",
		when = "While it's attacking on the table",
		rank_hint = 9, note = "Any rank can be thrown in",
	},
	&"glass": {
		name = "Glass", family = Family.HAZARD, trigger = &"on_defense_success",
		when = "When it leaves the table, beaten or picked up",
		rank_hint = 8, note = "Shatters, out of the game for good. Whoever played it refills one card fewer",
	},
	&"purge": {
		name = "Purge", family = Family.HAZARD, trigger = &"on_refill",
		rank_hint = 7, note = "Burn your Curses, cure your frozen and irradiated cards",
	},

	&"tithe": {
		name = "Tithe", family = Family.SLEIGHT, trigger = &"on_refill",
		rank_hint = 6, note = "Everyone discards their best card",
	},
}


## Power tier, visual only (tooltip mark). 1 = strongest. Joker and Curses have none.
const TIERS := {
	1: [&"blackout", &"frostbite", &"riveted_rebound", &"compel_sidestep"],
	2: [&"overwhelm_bulwark", &"singleout_ricochet", &"propaganda", &"fallout", &"black_market", &"denunciation"],
	3: [&"barbed_cull", &"iron_curtain", &"stack", &"forge", &"samizdat", &"solidarity", &"tithe", &"purge",
		&"glass", &"samogon"],
	4: [&"palm", &"mirror", &"scramble_turnabout", &"greedy_last", &"ration_card", &"flame_hazard", &"sift",
		&"holdout", &"requisition"],
}
## Stamp ink, blue-grey up to rose. Deep enough to read on the cream paper.
const TIER_COLORS := {
	1: Color(0.76, 0.32, 0.45),
	2: Color(0.50, 0.38, 0.70),
	3: Color(0.30, 0.46, 0.64),
	4: Color(0.40, 0.46, 0.52),
}


## 0 = untiered.
static func tier_of(id: StringName) -> int:
	for tier in TIERS:
		if id in TIERS[tier]:
			return tier
	return 0


static func exists(id: StringName) -> bool:
	return DEFS.has(id)


static func is_dual(id: StringName) -> bool:
	return DEFS.has(id) and DEFS[id].get("dual", false)


## `role`: &"attack" or &"defense", only used for dual cards.
static func trigger_of(id: StringName, role: StringName = &"attack") -> StringName:
	if not DEFS.has(id):
		return &""
	var def: Dictionary = DEFS[id]
	if def.get("dual", false):
		return def[role].trigger if def.has(role) else &""
	return def.get("trigger", &"")
