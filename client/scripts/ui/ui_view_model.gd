class_name UIViewModel
extends RefCounted
## Pure helpers that read the server's participant view (`ApiClient.state`) for the apps.
## Nothing here invents numbers: absent data comes back empty so the UI can show an empty state.

## Input-box bounds used only while the server view carries no `rules` block (older server). They are
## never shown as facts: every displayed limit comes from `rules(state)`.
const FALLBACK_MAX_PRODUCTS: int = 3
const FALLBACK_MIN_PRICE_CENTS: int = 100
const FALLBACK_MAX_PRICE_CENTS: int = 200_000
const FALLBACK_MAX_MARKETING_CENTS: int = 500_000
const FALLBACK_SALARY_MIN_CENTS: int = 50_000
const FALLBACK_SALARY_MAX_CENTS: int = 2_000_000
const FALLBACK_INSOLVENCY_DAYS: int = 30
const FALLBACK_BANKRUPTCY_DAYS: int = 60
const LOW_RUNWAY_MONTHS: float = 3.0
const CRITICAL_RUNWAY_MONTHS: float = 1.0
const SELF_FUNDED_RUNWAY: float = 99.0


## The server's rules block (`rules`), or an empty dictionary when the view has none.
static func rules(state: Dictionary) -> Dictionary:
	var r: Variant = state.get("rules")
	return r if r is Dictionary else {}


static func has_rules(state: Dictionary) -> bool:
	return not rules(state).is_empty()


## One numeric rule, or `fallback` when the view does not carry it. Use the fallback for input
## bounds only; to display a limit, check `has_rule` first.
static func rule_int(state: Dictionary, key: String, fallback: int) -> int:
	var v: Variant = rules(state).get(key)
	return int(v) if v is float or v is int else fallback


static func has_rule(state: Dictionary, key: String) -> bool:
	var v: Variant = rules(state).get(key)
	return v is float or v is int


## {minCents, maxCents} allowed for a role's salary; `known` is false when the server sent no range.
static func salary_range(state: Dictionary, role: String) -> Dictionary:
	var ranges: Variant = rules(state).get("salaryRanges")
	if ranges is Dictionary and (ranges as Dictionary).get(role) is Dictionary:
		var r: Dictionary = (ranges as Dictionary)[role]
		if (r.get("minCents") is float or r.get("minCents") is int) and (r.get("maxCents") is float or r.get("maxCents") is int):
			return {"minCents": int(r.minCents), "maxCents": int(r.maxCents), "known": true}
	return {"minCents": FALLBACK_SALARY_MIN_CENTS, "maxCents": FALLBACK_SALARY_MAX_CENTS, "known": false}


## Days of distress before the company is declared bankrupt: the `bankruptcy` rule whose name
## mentions bankruptcy, else `insolvencyGraceDays`, else the fallback.
static func bankruptcy_days(state: Dictionary) -> int:
	for key: Variant in distress_delays(state):
		if str(key).to_lower().contains("bankrupt"):
			return int(distress_delays(state)[key])
	# The server names the grace period before bankruptcy `insolvencyGraceDays`.
	if distress_delays(state).has("insolvencyGraceDays"):
		return int(distress_delays(state)["insolvencyGraceDays"])
	return FALLBACK_BANKRUPTCY_DAYS


## Every distress delay the server publishes, key to days.
static func distress_delays(state: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var b: Variant = rules(state).get("bankruptcy")
	if b is Dictionary:
		for key: Variant in (b as Dictionary):
			var v: Variant = (b as Dictionary)[key]
			if v is float or v is int:
				out[str(key)] = int(v)
	return out


## "insolvencyGraceDays" -> "Insolvency grace".
static func delay_label(key: String) -> String:
	var words: String = ""
	for i: int in range(key.length()):
		var ch: String = key[i]
		words += (" " + ch.to_lower()) if ch == ch.to_upper() and ch != ch.to_lower() and i > 0 else ch
	words = words.replace(" days", "").replace("days", "").strip_edges()
	return UIKit.nice(words)


## Days of unpaid payroll before the server flags the company insolvent, or -1 when unknown.
static func insolvency_days(state: Dictionary) -> int:
	return int(distress_delays(state).get("insolvencyGraceDays", -1))


## Days a hiring offer stays open before the candidate decides, or -1 when unknown.
static func offer_resolution_days(state: Dictionary) -> int:
	var h: Variant = rules(state).get("hiring")
	if h is Dictionary and ((h as Dictionary).get("offerResolutionDays") is float or (h as Dictionary).get("offerResolutionDays") is int):
		return int((h as Dictionary).offerResolutionDays)
	return -1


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
		out.append({"tone": "bad", "title": "Company bankrupt", "text": "The company could not pay its staff or loans for %d days. Products are retired." % bankruptcy_days(state), "target": "company"})
		return out
	var overdue: Variant = c.get("payrollOverdueSinceDay")
	if overdue != null:
		var left: int = maxi(0, bankruptcy_days(state) - (day - int(overdue)))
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


# ------------------------------------------------------------------ season end and history
static func season_ended(state: Dictionary) -> bool:
	return str(state.get("status", "")) == "ended"


## The end-of-season result, or an empty dictionary while the season runs.
static func season_result(state: Dictionary) -> Dictionary:
	var r: Variant = state.get("seasonResult")
	return r if season_ended(state) and r is Dictionary else {}


## This player's finished seasons, oldest first as the server sends them.
static func season_history(state: Dictionary) -> Array:
	var h: Variant = state.get("seasonHistory")
	return h if h is Array else []


# ------------------------------------------------------------------ hiring offers
static func hire_offers(state: Dictionary) -> Array:
	var o: Variant = company(state).get("hireOffers")
	return o if o is Array else []


static func pending_hire_offers(state: Dictionary) -> Array:
	var out: Array = []
	for o: Variant in hire_offers(state):
		if o is Dictionary and str((o as Dictionary).get("status", "")) == "pending":
			out.append(o)
	return out


## Competing offers for a candidate, or -1 when the server does not report it.
static func competing_offers(candidate: Dictionary) -> int:
	var v: Variant = candidate.get("competingOffers")
	return int(v) if v is float or v is int else -1
