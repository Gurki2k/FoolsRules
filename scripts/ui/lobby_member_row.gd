extends HBoxContainer
## One lobby member row: name, seat picker, Ready toggle.

signal seat_picked(seat: int)
signal ready_toggled(on: bool)


## `mine`: the local player's row, so it's interactive. `taken`: SteamLobby.seats_taken().
func setup(member: Dictionary, mine: bool, taken: Dictionary, seats: int) -> void:
	var name_label: Label = $NameLabel
	var seat_pick: OptionButton = $SeatPick
	var ready_check: CheckButton = $ReadyCheck

	name_label.text = "%s%s%s" % [
		member.name, "  (host)" if member.is_host else "", "  ✓" if member.ready else ""]

	seat_pick.clear()
	seat_pick.add_item("no seat", -1)
	seat_pick.set_item_id(0, -1)
	var selected := 0
	for i in seats:
		var idx := seat_pick.item_count
		seat_pick.add_item("Seat %d" % (i + 1), i)
		var others_have: bool = taken.has(i) and taken[i] != member.steam_id
		seat_pick.set_item_disabled(idx, others_have)
		if member.seat == i:
			selected = idx
	seat_pick.selected = selected
	seat_pick.disabled = not mine
	if mine:
		seat_pick.item_selected.connect(func(idx: int): seat_picked.emit(seat_pick.get_item_id(idx)))

	ready_check.visible = mine
	ready_check.button_pressed = member.ready
	if mine:
		ready_check.toggled.connect(ready_toggled.emit)
