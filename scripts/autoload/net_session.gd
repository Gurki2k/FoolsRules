extends Node
## Autoload: who plays which seat, passed from the menu to the board.

var active := false ## launched from a multiplayer lobby
var num_players := 4
var local_seat := 0 ## the seat this client controls
var seat_is_bot: Array[bool] = []
var player_names: Array[String] = [] ## "" = bot
var seat_steam_id: Array[int] = [] ## 0 = bot
var seat_peer_id: Array[int] = [] ## LAN test only, 0 = bot
var seed := 0 ## same seed so every peer deals identically
var pending_message := "" ## notice for the menu after an unexpected return


func _reset(players: int) -> void:
	num_players = clampi(players, 2, DurakGame.MAX_PLAYERS)
	seat_is_bot = []
	player_names = []
	seat_steam_id = []
	seat_peer_id = []
	for _s in num_players:
		seat_is_bot.append(true)
		player_names.append("")
		seat_steam_id.append(0)
		seat_peer_id.append(0)


func configure_singleplayer(players: int = 4) -> void:
	active = false
	seed = 0
	_reset(players)
	local_seat = 0
	seat_is_bot[0] = false
	player_names[0] = "You"


func configure_multiplayer(seat_map: Dictionary, names: Dictionary, my_steam_id: int, game_seed: int, players: int) -> void:
	active = true
	seed = game_seed
	_reset(players)
	for steam_id in seat_map:
		var seat: int = seat_map[steam_id]
		if seat < 0 or seat >= num_players:
			continue
		seat_is_bot[seat] = false
		seat_steam_id[seat] = steam_id
		player_names[seat] = str(names.get(steam_id, "P%d" % seat))
		if steam_id == my_steam_id:
			local_seat = seat


## No-Steam LAN test: host is seat 0, guests pick theirs. Missing guests become bots.
func configure_lan_test(seat: int, players := 2) -> void:
	active = true
	seed = 918273645 # only needs to match on every side
	_reset(players)
	local_seat = seat
	for s in num_players:
		seat_is_bot[s] = false
		player_names[s] = "Host" if s == 0 else "Guest %d" % s
	seat_peer_id[0] = 1 # ENet server is always peer 1
