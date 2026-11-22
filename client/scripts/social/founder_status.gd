class_name FounderStatus
extends RefCounted
## Reads `view.founder` (round 4 §3.4): energy, physical and mental health (0-100), the activity
## the server derived, productivity, burnout. Decides the HUD bar colours and whether the bed
## offers "Sleep" (21:00-09:00, or energy below 30) or a disabled "Nap".

const AMBER_BELOW: int = 40
const RED_BELOW: int = 20
const SLEEP_FROM_HOUR: float = 21.0
const SLEEP_UNTIL_HOUR: float = 9.0
const TIRED_ENERGY: int = 30
const WAKE_HOUR: float = 7.0
const BAR_GOOD: Color = Color("#3DDC97")
const BAR_AMBER: Color = Color("#FFB547")
const BAR_RED: Color = Color("#FF5C5C")
const ACTIVITY_LABELS: Dictionary = {
	"sleeping": "Sleeping", "working": "Working", "gym": "Training at the gym", "park": "Relaxing in the park",
	"cafe": "At the café", "socialising": "Socialising", "commuting": "Commuting", "idle": "Idle",
	"burnout": "Burnout: resting at home",
}


static func founder(state: Dictionary) -> Dictionary:
	var f: Variant = state.get("founder")
	return f if f is Dictionary else {}


static func has_founder(state: Dictionary) -> bool:
	return not founder(state).is_empty()


## A need (energy, physical, mental) clamped to 0..100; -1 when the server did not send it.
static func need(state: Dictionary, key: String) -> int:
	var f: Dictionary = founder(state)
	if not f.has(key) or f[key] == null:
		return -1
	return clampi(int(f[key]), 0, 100)


## "good" from 40, "warn" (amber) below 40, "bad" (red) below 20.
static func bar_tone(value: int) -> String:
	if value < RED_BELOW:
		return "bad"
	if value < AMBER_BELOW:
		return "warn"
	return "good"


static func bar_color(value: int) -> Color:
	match bar_tone(value):
		"bad":
			return BAR_RED
		"warn":
			return BAR_AMBER
	return BAR_GOOD


static func activity_label(activity: String) -> String:
	return str(ACTIVITY_LABELS.get(activity, activity.capitalize() if activity != "" else "Idle"))


## "Productivity 85%" from `productivityBp` (10 000 = 100 %), or "".
static func productivity_text(state: Dictionary) -> String:
	var f: Dictionary = founder(state)
	if not f.has("productivityBp") or f["productivityBp"] == null:
		return ""
	return "Productivity %d%%" % int(round(int(f["productivityBp"]) / 100.0))


## Burnout text "Burnout until day 14" when the founder is forced to rest, else "".
static func burnout_text(state: Dictionary) -> String:
	var until: Variant = founder(state).get("burnoutUntilDay")
	return "Burnout until day %d" % int(until) if until != null else ""


static func is_sleep_hour(hours_of_day: float) -> bool:
	var h: float = fposmod(hours_of_day, 24.0)
	return h >= SLEEP_FROM_HOUR or h < SLEEP_UNTIL_HOUR


## What the bed offers now: `{allowed, label, reason}`. Energy -1 (unknown) only uses the hour.
static func sleep_option(hours_of_day: float, energy: int) -> Dictionary:
	if is_sleep_hour(hours_of_day) or (energy >= 0 and energy < TIRED_ENERGY):
		return {"allowed": true, "label": "Sleep", "reason": ""}
	return {"allowed": false, "label": "Nap", "reason": "You can sleep from 21:00 to 09:00, or when energy is below %d." % TIRED_ENERGY}


## Whether a sleeping founder should wake up now: at 07:00 (the hour has just passed WAKE_HOUR
## while sleeping) — `previous_hours` is the hour of day at the last check.
static func should_wake(previous_hours: float, hours_now: float) -> bool:
	var prev: float = fposmod(previous_hours, 24.0)
	var now: float = fposmod(hours_now, 24.0)
	if prev <= now:
		return prev < WAKE_HOUR and now >= WAKE_HOUR
	return now >= WAKE_HOUR or prev < WAKE_HOUR # wrapped past midnight
