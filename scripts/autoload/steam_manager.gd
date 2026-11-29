extends Node
## Autoload: the one entry point for Steam. A safe no-op without Steam.

## 480 = Spacewar, Steam's test app, until we have a real App ID.
## Must match steam_appid.txt for editor/headless runs.
const APP_ID := 480

## Emitted once init resolves, Steam or not.
signal steam_ready(available: bool)
## The game should pause while the overlay is open.
signal overlay_toggled(active: bool)

var available := false
var steam_id: int = 0
var persona_name := ""
var stats_ready := false

var _steam: Object = null


## The Steam API to call: GodotSteam, or the fake for tests (`-- --fake-steam=<n>`).
## null without Steam.
func api() -> Object:
	return _steam


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--fake-steam="):
			_steam = load("res://scripts/tests/fake_steam.gd").new(int(str(a).get_slice("=", 1)))
	if _steam == null and not Engine.has_singleton("Steam"):
		push_warning("[Steam] GodotSteam extension not present - running standalone.")
		steam_ready.emit(false)
		return

	if _steam == null:
		_steam = Engine.get_singleton("Steam")

	var res: Dictionary = _steam.steamInitEx(APP_ID, false)
	if int(res.get("status", 1)) != 0:
		push_warning("[Steam] init failed (%s) - running standalone." % res.get("verbal", res))
		_steam = null
		steam_ready.emit(false)
		return

	available = true
	process_mode = Node.PROCESS_MODE_ALWAYS # pump callbacks even while paused
	steam_id = int(_steam.getSteamID())
	persona_name = str(_steam.getPersonaName())
	print("[Steam] ready as %s (%d)" % [persona_name, steam_id])

	# Warm up Steam's relay network early.
	if _steam.has_method("initRelayNetworkAccess"):
		_steam.initRelayNetworkAccess()

	_steam.connect("user_stats_received", _on_user_stats_received)
	_steam.connect("overlay_toggled", _on_overlay_toggled)
	_steam.requestUserStats(steam_id) # needed before setAchievement

	steam_ready.emit(true)


func _process(_delta: float) -> void:
	if available:
		_steam.run_callbacks()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		if available and _steam != null and _steam.has_method("steamShutdown"):
			_steam.steamShutdown()


# --- Stats / achievements ---------------------------------------------------
# Define names on the Steamworks site first. App 480 only has Spacewar's.

func unlock(api_name: String) -> void:
	if not available:
		return
	var cur: Variant = _steam.getAchievement(api_name)
	if cur is Dictionary and cur.get("achieved", false):
		return
	if _steam.setAchievement(api_name):
		_steam.storeStats()


func clear_achievement(api_name: String) -> void:
	if not available:
		return
	_steam.clearAchievement(api_name)
	_steam.storeStats()


func add_stat(api_name: String, delta: int) -> void:
	if not available:
		return
	_steam.setStatInt(api_name, int(_steam.getStatInt(api_name)) + delta)
	_steam.storeStats()


## Raise an INT stat to `value` if it's a new high.
func set_stat_max(api_name: String, value: int) -> void:
	if not available:
		return
	if value > int(_steam.getStatInt(api_name)):
		_steam.setStatInt(api_name, value)
		_steam.storeStats()


## Dev helper: wipe the local user's stats and achievements.
func reset_all_stats() -> void:
	if not available:
		return
	_steam.resetAllStats(true)
	_steam.storeStats()


# --- Overlay --------------------------------------------------------------

func open_overlay(to: String = "") -> void:
	if available:
		_steam.activateGameOverlay(to)


func overlay_enabled() -> bool:
	return available and bool(_steam.isOverlayEnabled())




# --- Callbacks -------------------------------------------------------------

func _on_user_stats_received(_game: int, result: int, _user: int) -> void:
	if result == 1: # k_EResultOK
		stats_ready = true


func _on_overlay_toggled(active: bool, _user_initiated: bool = false, _app_id: int = 0) -> void:
	overlay_toggled.emit(active)


# --- Dev status probe (debug builds) ---------------------------------------
# F9 prints Steam status.

func _unhandled_key_input(event: InputEvent) -> void:
	if not OS.is_debug_build() or not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_F9:
		print("[Steam] available=%s id=%d name=%s overlay_enabled=%s stats_ready=%s"
			% [available, steam_id, persona_name, overlay_enabled(), stats_ready])
