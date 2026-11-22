class_name UIViewModel
extends RefCounted
## Pure helpers that read the server's participant view (`ApiClient.state`) for the apps.
## Nothing here invents numbers: absent data comes back empty so the UI can show an empty state.

const BANKRUPTCY_DAYS: int = 60
const LOW_RUNWAY_MONTHS: float = 3.0
const CRITICAL_RUNWAY_MONTHS: float = 1.0
const SELF_FUNDED_RUNWAY: float = 99.0


## The player's company dictionary, or an empty dictionary before one is founded.
static func company(state: Dictionary) -> Dictionary:
	var c: Variant = state.get("company")
	return c if c is Dictionary else {}


static func has_company(state: Dictionary) -> bool:
	return not company(state).is_empty()


static func kpis(state: Dictionary) -> Dictionary:
	return company(state).get("kpis", {})


## Monthly history values for one key (mrrCents, cashCents, customers, revenueCents, ...).
static func series(state: Dictionary, key: String) -> Array:
	var out: Array = []
	for snap: Variant in company(state).get("history", []):
		if snap is Dictionary:
			out.append(int(snap.get(key, 0)))
	return out


static func month_labels(state: Dictionary) -> Array:
	var out: Array = []
	for snap: Variant in company(state).get("history", []):
		if snap is Dictionary:
			out.append("Month %d" % int(snap.get("month", out.size() + 1)))
	return out


## Current value minus the last monthly snapshot, or null when there is no snapshot yet.
static func delta_since_close(state: Dictionary, current: int, history_key: String) -> Variant:
	var values: Array = series(state, history_key)
	if values.is_empty():
		return null
	return current - int(values[values.size() - 1])


## {rank, total, score} for the player's company, or an empty dictionary.
static func my_rank(state: Dictionary) -> Dictionary:
	var rows: Array = state.get("rankings", {}).get("overall", [])
	for row: Variant in rows:
		if row is Dictionary and bool(row.get("isMe", false)):
			return {"rank": int(row.get("rank", 0)), "total": rows.size(), "score": int(row.get("score", 0))}
	return {}


static func pending_offers(state: Dictionary) -> int:
	return (company(state).get("offers", []) as Array).size()


## Display name of a market segment id ("small_business" -> "Small business" unless the view names it).
static func segment_name(state: Dictionary, segment_id: String) -> String:
	for seg: Variant in state.get("market", []):
		if seg is Dictionary and seg.get("id") == segment_id:
			return str(seg.get("name", segment_id))
	return UIKit.nice(segment_id)


static func runway_text(months: float) -> String:
	if months >= SELF_FUNDED_RUNWAY:
		return "No cash burn"
	return "%.1f months" % months


## "Day 12 of 720" style progress for the top bar.
static func day_text(state: Dictionary) -> String:
	return "Day %d / %d" % [int(state.get("day", 0)), int(state.get("endDay", 720))]


## Alerts for the dashboard, most urgent first: {tone, title, text, target}.
static func alerts(state: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var c: Dictionary = company(state)
	if c.is_empty():
		return out
	var day: int = int(state.get("day", 0))
	if str(c.get("status", "active")) == "bankrupt":
		out.append({"tone": "bad", "title": "Company bankrupt", "text": "The company could not pay its staff or loans for %d days. Products are retired." % BANKRUPTCY_DAYS, "target": "company"})
		return out
	var overdue: Variant = c.get("payrollOverdueSinceDay")
	if overdue != null:
		var left: int = maxi(0, BANKRUPTCY_DAYS - (day - int(overdue)))
		out.append({"tone": "bad", "title": "Payroll overdue", "text": "Unpaid since day %d. The company goes bankrupt in %d days unless cash covers it." % [int(overdue), left], "target": "finance"})
	var runway: float = float(kpis(state).get("runwayMonths", SELF_FUNDED_RUNWAY))
	if runway < SELF_FUNDED_RUNWAY and runway < CRITICAL_RUNWAY_MONTHS:
		out.append({"tone": "bad", "title": "Cash is almost gone", "text": "Runway is %.1f months at the current burn. Raise money or cut costs now." % runway, "target": "investors"})
	elif runway < LOW_RUNWAY_MONTHS:
		out.append({"tone": "warn", "title": "Low runway", "text": "%.1f months of cash left at the current burn." % runway, "target": "investors"})
	var offers: Array = c.get("offers", [])
	if not offers.is_empty():
		var soonest: int = 1 << 30
		for o: Variant in offers:
			soonest = mini(soonest, int((o as Dictionary).get("expiresDay", soonest)))
		out.append({"tone": "info", "title": "%d investor offer%s waiting" % [offers.size(), "" if offers.size() == 1 else "s"], "text": "The earliest expires on day %d." % soonest, "target": "investors"})
	for p: Variant in c.get("products", []):
		var prod: Dictionary = p
		if prod.get("status") == "in_development" and int(prod.get("quality", 0)) >= Onboarding.LAUNCH_QUALITY:
			out.append({"tone": "info", "title": "%s is ready to launch" % prod.get("name", "Product"), "text": "Quality %d reached. Launch it to start selling." % int(prod.get("quality", 0)), "target": "product"})
	return out


## Where the onboarding tip points: the app that moves the next step forward.
static func onboarding_target(tip: String) -> String:
	if tip.contains("Team"):
		return "team"
	if tip.contains("Product"):
		return "product"
	return "company"
