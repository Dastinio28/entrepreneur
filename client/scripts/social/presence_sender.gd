class_name PresenceSender
extends RefCounted
## Decides when our position goes to the server: at most 10 times a second (the server accepts
## 15/s), only when something changed (moved 5 cm, turned 3 degrees, new animation or spot), plus
## a keep-alive every second so a standing founder is not taken for disconnected.

const INTERVAL_S: float = 0.1
const KEEPALIVE_S: float = 1.0
const MOVE_EPSILON: float = 0.05
const TURN_EPSILON_DEG: float = 3.0

var _last: Dictionary = {}
var _last_sent_s: float = -INF


## True when `sample` ({x, z, yaw, anim, at}) should be sent at `now_s`; records it as sent.
func should_send(now_s: float, sample: Dictionary) -> bool:
	if now_s - _last_sent_s < INTERVAL_S:
		return false
	if not _last.is_empty() and not changed(_last, sample) and now_s - _last_sent_s < KEEPALIVE_S:
		return false
	_last = sample.duplicate()
	_last_sent_s = now_s
	return true


## Forget the last sample (after a reconnect or a correction) so the next one goes out at once.
func reset() -> void:
	_last = {}
	_last_sent_s = -INF


static func changed(a: Dictionary, b: Dictionary) -> bool:
	if str(a.get("anim", "")) != str(b.get("anim", "")) or str(a.get("at", "")) != str(b.get("at", "")):
		return true
	var moved: float = Vector2(float(a.get("x", 0.0)) - float(b.get("x", 0.0)), float(a.get("z", 0.0)) - float(b.get("z", 0.0))).length()
	if moved >= MOVE_EPSILON:
		return true
	return absf(angle_difference(deg_to_rad(float(a.get("yaw", 0.0))), deg_to_rad(float(b.get("yaw", 0.0))))) >= deg_to_rad(TURN_EPSILON_DEG)


## The animation name of the protocol for a founder's state.
static func anim_for(speed: float, seated: bool, sleeping: bool) -> String:
	if sleeping:
		return "sleep"
	if seated:
		return "sit"
	if speed > 4.6:
		return "run"
	if speed > 0.3:
		return "walk"
	return "idle"
