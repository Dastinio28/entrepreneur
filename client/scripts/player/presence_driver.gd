class_name PresenceDriver
extends Node
## Sends the founder's position to the server about 10 times a second (PresenceSender decides),
## with the animation (`idle|walk|run|sit|sleep`) and the spot (`desk` while seated at the home
## computer, `bed` while asleep); applies the server's corrections (too fast, out of bounds) and
## the taxi rides (fade out, wait for the new position, fade in).

signal taxi_finished(ok: bool)

const TAXI_MIN_SECONDS: float = 2.0
const TAXI_TIMEOUT_SECONDS: float = 5.0
## Corrections smaller than this are ignored (rounding, a step of lag).
const CORRECTION_MIN_METRES: float = 0.4

var api: ApiClient
var player: Player
var fade: SleepOverlay
## Set by the world: "desk" at the home computer, "bed" asleep, "" otherwise.
var spot: String = ""
var sender: PresenceSender = PresenceSender.new()
var _clock_s: float = 0.0
var _taxi_left: float = -1.0
var _taxi_elapsed: float = 0.0
var _taxi_target: Variant = null


func setup(client: ApiClient, founder: Player, overlay: SleepOverlay) -> void:
	api = client
	player = founder
	fade = overlay
	api.presence_corrected.connect(_on_correction)
	api.connection_changed.connect(func(_online: bool, _m: String) -> void: sender.reset())


## The protocol sample for the founder's current state.
func sample() -> Dictionary:
	var pos: Vector3 = player.global_position if player.is_inside_tree() else player.position
	return {
		"x": pos.x, "z": pos.z, "yaw": player.facing_yaw_deg(),
		"anim": PresenceSender.anim_for(player.ground_speed(), player.is_seated, player.is_lying),
		"at": spot,
	}


func _physics_process(delta: float) -> void:
	_clock_s += delta
	if _taxi_left >= 0.0:
		_step_taxi(delta)
		return
	if api == null or not api.online:
		return
	var s: Dictionary = sample()
	if sender.should_send(_clock_s, s):
		api.send_presence(float(s["x"]), float(s["z"]), float(s["yaw"]), str(s["anim"]), str(s["at"]))


## Asks the server for a taxi ride; false when it could not be sent (offline).
func request_taxi(stand_id: String) -> bool:
	if api == null or not api.travel(stand_id):
		return false
	_taxi_left = TAXI_TIMEOUT_SECONDS
	_taxi_elapsed = 0.0
	_taxi_target = null
	player.input_enabled = false
	if fade != null:
		fade.fade_out(true)
	return true


func in_taxi() -> bool:
	return _taxi_left >= 0.0


func _step_taxi(delta: float) -> void:
	_taxi_left -= delta
	_taxi_elapsed += delta
	var arrived: bool = _taxi_target != null and _taxi_elapsed >= TAXI_MIN_SECONDS
	if not arrived and _taxi_left > 0.0:
		return
	if _taxi_target != null:
		player.teleport(_taxi_target)
	_taxi_left = -1.0
	player.input_enabled = true
	sender.reset()
	if fade != null:
		fade.fade_out(false)
	taxi_finished.emit(_taxi_target != null)
	_taxi_target = null


func _on_correction(x: float, z: float, _reason: String) -> void:
	var target: Vector3 = Vector3(x, 0.05, z)
	if _taxi_left >= 0.0:
		_taxi_target = target # applied behind the fade
		return
	var here: Vector3 = player.global_position if player.is_inside_tree() else player.position
	if Vector2(here.x - x, here.z - z).length() < CORRECTION_MIN_METRES or player.is_seated:
		return
	player.teleport(target)
	sender.reset()
