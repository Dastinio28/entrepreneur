class_name GameClock
extends RefCounted
## The authoritative game clock (round 4, docs/MULTIPLAYER.md "Time"): one game day lasts
## `msPerDay` real milliseconds (5 minutes by default), night is 22:00-06:00. The server sends
## `clock { msPerDay, day, hour, minute, isNight, startedAtMs }` with every snapshot, tick and
## presence update; between two frames the client advances the time smoothly from the server's
## epoch (`startedAtMs` = real ms of game day 0, 00:00) so the sun and the HUD clock never jump.
## Pure: every function takes the local time as an argument, so it is unit-tested headless.

const HOURS_PER_DAY: int = 24
const NIGHT_START_HOUR: int = 22
const NIGHT_END_HOUR: int = 6
const DEFAULT_MS_PER_DAY: int = 300_000
## The local estimate never runs more than this many game hours past the last frame (a stalled
## or paused server freezes the clock instead of letting it drift).
const MAX_LEAD_HOURS: float = 1.0
## When the epoch-based estimate disagrees with the reported day/hour by more than this, the
## reported calendar wins (the server paused, or the PC clocks differ wildly).
const MAX_DISAGREEMENT_HOURS: float = 1.0

var ms_per_day: int = DEFAULT_MS_PER_DAY
var started_at_ms: int = 0
## Server clock minus local clock, learned from `serverTimeMs` (0 until known).
var server_offset_ms: int = 0
var known: bool = false
var _anchor_hours: float = 0.0
var _anchor_local_ms: int = 0


## Reads a `clock` dictionary. `server_time_ms` is the frame's `serverTimeMs` when it has one.
## Returns false (and keeps the previous time) for a missing or malformed clock.
func apply(clock: Variant, local_now_ms: int, server_time_ms: int = 0) -> bool:
	if not (clock is Dictionary):
		return false
	var c: Dictionary = clock
	if not c.has("day") or not c.has("hour"):
		return false
	ms_per_day = maxi(int(c.get("msPerDay", ms_per_day)), 1000)
	started_at_ms = int(c.get("startedAtMs", started_at_ms))
	if server_time_ms > 0:
		server_offset_ms = server_time_ms - local_now_ms
	var reported: float = float(int(c["day"]) * HOURS_PER_DAY + int(c["hour"])) + float(int(c.get("minute", 0))) / 60.0
	var hours: float = reported
	if started_at_ms > 0 and (server_time_ms > 0 or known):
		var estimate: float = float(local_now_ms + server_offset_ms - started_at_ms) / ms_per_hour(ms_per_day)
		if absf(estimate - reported) <= MAX_DISAGREEMENT_HOURS:
			hours = estimate
	_anchor_hours = hours
	_anchor_local_ms = local_now_ms
	known = true
	return true


## Total game hours since day 0, 00:00 at the local time `local_now_ms`.
func game_hours_at(local_now_ms: int) -> float:
	if not known:
		return 0.0
	var elapsed: float = float(maxi(local_now_ms - _anchor_local_ms, 0)) / ms_per_hour(ms_per_day)
	return _anchor_hours + minf(elapsed, MAX_LEAD_HOURS)


## Hour of the day (0 to 24, fractional) at `local_now_ms`.
func hour_of_day(local_now_ms: int) -> float:
	return fposmod(game_hours_at(local_now_ms), float(HOURS_PER_DAY))


func day_at(local_now_ms: int) -> int:
	return int(floor(game_hours_at(local_now_ms) / HOURS_PER_DAY))


## "Day 12 · 07:45" at `local_now_ms` (empty until the server sent a clock).
func label_at(local_now_ms: int) -> String:
	if not known:
		return ""
	return format(day_at(local_now_ms), hour_of_day(local_now_ms))


static func ms_per_hour(ms_day: int) -> float:
	return float(maxi(ms_day, 1)) / HOURS_PER_DAY


## "Day 12 · 07:45" from a day and an hour of day (0-24, fractional; minutes are floored).
static func format(day: int, hours_of_day: float) -> String:
	var total_minutes: int = int(floor(fposmod(hours_of_day, float(HOURS_PER_DAY)) * 60.0 + 0.0001))
	return "Day %d · %02d:%02d" % [day, total_minutes / 60, total_minutes % 60]


## Night is 22:00 to 06:00 (the server's `isNight` uses the same window).
static func is_night_hour(hours_of_day: float) -> bool:
	var h: float = fposmod(hours_of_day, float(HOURS_PER_DAY))
	return h >= NIGHT_START_HOUR or h < NIGHT_END_HOUR


## Real seconds until the next `target_hour` (e.g. the 07:00 wake-up) from `hours_of_day`.
static func seconds_until(hours_of_day: float, target_hour: float, ms_day: int) -> float:
	var wait: float = fposmod(target_hour - hours_of_day, float(HOURS_PER_DAY))
	return wait * ms_per_hour(ms_day) / 1000.0
