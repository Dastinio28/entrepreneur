class_name AvatarInterpolator
extends RefCounted
## Smooth motion for a remote founder from ~10 Hz presence samples: the avatar is drawn slightly
## in the past (DELAY_MS) between the two samples around that moment, extrapolates briefly when
## samples are late, and snaps on teleports (taxi rides, corrections). Pure: times are passed in.

const DELAY_MS: int = 120
const MAX_EXTRAPOLATE_MS: int = 250
## A jump longer than this between two samples is a teleport: no sliding across the city.
const SNAP_DISTANCE: float = 12.0
const MAX_SAMPLES: int = 12

var _samples: Array[Dictionary] = [] # {t, pos: Vector3, yaw: float (degrees)}


## Records a sample received at local time `t_ms`.
func push(t_ms: int, pos: Vector3, yaw_deg: float) -> void:
	if not _samples.is_empty():
		var last: Dictionary = _samples.back()
		if t_ms <= int(last["t"]):
			t_ms = int(last["t"]) + 1
		if (pos - (last["pos"] as Vector3)).length() > SNAP_DISTANCE:
			_samples.clear()
	_samples.append({"t": t_ms, "pos": pos, "yaw": yaw_deg})
	while _samples.size() > MAX_SAMPLES:
		_samples.pop_front()


func has_samples() -> bool:
	return not _samples.is_empty()


func latest_position() -> Vector3:
	return (_samples.back()["pos"] as Vector3) if not _samples.is_empty() else Vector3.ZERO


## `{pos, yaw}` to draw at local time `now_ms`.
func sample(now_ms: int) -> Dictionary:
	if _samples.is_empty():
		return {"pos": Vector3.ZERO, "yaw": 0.0}
	var t: int = now_ms - DELAY_MS
	var first: Dictionary = _samples[0]
	if _samples.size() == 1 or t <= int(first["t"]):
		return {"pos": first["pos"], "yaw": float(first["yaw"])}
	for i: int in range(_samples.size() - 1):
		var a: Dictionary = _samples[i]
		var b: Dictionary = _samples[i + 1]
		if t <= int(b["t"]):
			var w: float = float(t - int(a["t"])) / float(maxi(int(b["t"]) - int(a["t"]), 1))
			return _blend(a, b, w)
	# Past the newest sample: continue along the last velocity for a short while, then hold.
	var prev: Dictionary = _samples[_samples.size() - 2]
	var last: Dictionary = _samples.back()
	var span: int = maxi(int(last["t"]) - int(prev["t"]), 1)
	var over: int = mini(t - int(last["t"]), MAX_EXTRAPOLATE_MS)
	return _blend(prev, last, 1.0 + float(over) / float(span))


## Ground speed (m/s) between the last two samples, for the walk/run blend.
func speed() -> float:
	if _samples.size() < 2:
		return 0.0
	var a: Dictionary = _samples[_samples.size() - 2]
	var b: Dictionary = _samples.back()
	var seconds: float = float(maxi(int(b["t"]) - int(a["t"]), 1)) / 1000.0
	return ((b["pos"] as Vector3) - (a["pos"] as Vector3)).length() / seconds


static func _blend(a: Dictionary, b: Dictionary, w: float) -> Dictionary:
	var pos: Vector3 = (a["pos"] as Vector3).lerp(b["pos"] as Vector3, w)
	var yaw: float = rad_to_deg(lerp_angle(deg_to_rad(float(a["yaw"])), deg_to_rad(float(b["yaw"])), clampf(w, 0.0, 1.0)))
	return {"pos": pos, "yaw": yaw}
