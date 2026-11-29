class_name CardData
extends RefCounted
## Plain card value for the game logic. The view (card.tscn) draws it.

const SUIT_NAMES := ["clubs", "diamonds", "hearts", "spades"]
const RANK_NAMES := {11: "J", 12: "Q", 13: "K", 14: "A", 15: "Jk"}
const JOKER_RANK := 15 ## rankless; 15 sorts it above an Ace

var suit: int # index into SUIT_NAMES
var rank: int # 11=J 12=Q 13=K 14=A

## Effect id from SpecialCards.DEFS, or &"" for a plain card. Rules-wise still a normal card.
var special: StringName = &""

## Hazard status: &"frozen" (can't defend or be thrown in, can still lead) or
## &"irradiated" (can't defend). Wears off after `status_rounds` bouts.
var status: StringName = &""
var status_rounds := 0


func _init(card_suit: int, card_rank: int, card_special: StringName = &"") -> void:
	suit = card_suit
	rank = card_rank
	special = card_special


func is_special() -> bool:
	return special != &""


func beats(attack: CardData, trump_suit: int) -> bool:
	if special == &"joker":
		return true
	if suit == attack.suit:
		return rank > attack.rank
	return suit == trump_suit and attack.suit != trump_suit


func _to_string() -> String:
	var rank_name: String = RANK_NAMES.get(rank, str(rank))
	return "%s%s" % [rank_name, SUIT_NAMES[suit][0].to_upper()]
