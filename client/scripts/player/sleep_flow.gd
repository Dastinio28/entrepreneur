class_name SleepFlow
extends Node
## Going to bed (round 4 §3.7): "Sleep" from 21:00 to 09:00 or when energy is below 30, otherwise
## a disabled "Nap" with the reason. Asleep, the founder lies in bed (`at: "bed"`), the screen
## fades to the night view with a running clock and the energy bar; any key or 07:00 wakes up.

signal woke_up

var api: ApiClient
var player: Player
var overlay: SleepOverlay
var driver: PresenceDriver
var bed_position: Vector3 = Vector3.ZERO
var bed_yaw_deg: float = 0.0
var asleep: bool = false
var busy: bool = false
var _last_hour: float = -1.0


func setup(client: ApiClient, founder: Player, night: SleepOverlay, presence: PresenceDriver) -> void:
	api = client
	player = founder
	overlay = night
	driver = presence
	overlay.wake_requested.connect(wake)


## Current hour of day from the server clock, or -1 when no clock arrived yet.
func hour_now() -> float:
	if api == null or not api.clock.known:
		return -1.0
	return api.clock.hour_of_day(ApiClient._now_ms())


## What the bed offers now: `{allowed, label, reason}`.
func option() -> Dictionary:
	var hour: float = hour_now()
	if hour < 0.0:
		return {"allowed": false, "label": "Sleep", "reason": "Not connected: the night follows the server clock."}
	return FounderStatus.sleep_option(hour, FounderStatus.need(api.state, "energy"))


## The bed's prompt: "Sleep", or "Nap (unavailable)".
func prompt_text() -> String:
	var o: Dictionary = option()
	return str(o["label"]) if bool(o["allowed"]) else "%s (unavailable)" % o["label"]


## Goes to bed when allowed; returns the refusal reason otherwise ("" when it starts).
func try_sleep() -> String:
	if asleep or busy:
		return ""
	var o: Dictionary = option()
	if not bool(o["allowed"]):
		return str(o["reason"])
	busy = true
	asleep = true
	driver.spot = "bed"
	_last_hour = hour_now()
	overlay.begin_sleep()
	await player.lie_down(bed_position, bed_yaw_deg)
	busy = false
	return ""


func wake() -> void:
	if not asleep or busy:
		return
	busy = true
	overlay.end_sleep()
	driver.spot = ""
	await player.get_up(bed_position, bed_yaw_deg)
	asleep = false
	busy = false
	woke_up.emit()


func _process(_delta: float) -> void:
	if not asleep or api == null:
		return
	var hour: float = hour_now()
	overlay.update_status(api.clock.label_at(ApiClient._now_ms()), FounderStatus.need(api.state, "energy"))
	if hour >= 0.0 and _last_hour >= 0.0 and FounderStatus.should_wake(_last_hour, hour):
		wake()
	_last_hour = hour
