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
const FALLBACK_INCORPORATION_FEE_CENTS: int = 25_000
const FALLBACK_LOAN_MIN_CENTS: int = 100_000
const FALLBACK_LOAN_MAX_CENTS: int = 20_000_000
const FALLBACK_OUTSOURCED_MAX_CENTS: int = 2_000_000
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


## A nested rules block (`company`, `loans`, `outsourcing`, `seats`), or {} when the view lacks it.
static func rule_block(state: Dictionary, key: String) -> Dictionary:
	var b: Variant = rules(state).get(key)
	return b if b is Dictionary else {}


static func _num(d: Dictionary, key: String) -> bool:
	var v: Variant = d.get(key)
	return v is float or v is int


## Incorporation fee in cents from `rules.company`; `known` is false when the server sent none
## (the fallback then only sizes the input, it is never displayed).
static func incorporation_fee(state: Dictionary) -> Dictionary:
	var c: Dictionary = rule_block(state, "company")
	if _num(c, "incorporationFeeCents"):
		return {"cents": int(c.incorporationFeeCents), "known": true}
	return {"cents": FALLBACK_INCORPORATION_FEE_CENTS, "known": false}


## Smallest contribution accepted when founding: `rules.company.minCapitalCents` (total contribution)
## or just above the fee. `known` mirrors the server sending the value.
static func min_contribution(state: Dictionary) -> Dictionary:
	var c: Dictionary = rule_block(state, "company")
	var fee: int = int(incorporation_fee(state).cents)
	if _num(c, "minCapitalCents"):
		return {"cents": maxi(int(c.minCapitalCents), fee + 1), "known": true}
	return {"cents": fee + 1, "known": false}


## {minCents, maxCents, terms: Array[int], rate_text: String, known: bool} for bank loans.
## `rate_text` is empty unless the server published a rate; the text is built only from sent values.
static func loan_rules(state: Dictionary) -> Dictionary:
	var l: Dictionary = rule_block(state, "loans")
	var out: Dictionary = {"minCents": FALLBACK_LOAN_MIN_CENTS, "maxCents": FALLBACK_LOAN_MAX_CENTS, "terms": [], "rate_text": "", "known": not l.is_empty(), "has_min": false, "has_max": false}
	if _num(l, "minPrincipalCents"):
		out["minCents"] = int(l.minPrincipalCents)
		out["has_min"] = true
	if _num(l, "maxPrincipalCents"):
		out["maxCents"] = int(l.maxPrincipalCents)
		out["has_max"] = true
	var terms: Variant = l.get("termMonths")
	if terms is Array:
		for t: Variant in terms:
			if t is float or t is int:
				out["terms"].append(int(t))
	elif terms is float or terms is int:
		out["terms"].append(int(terms))
	if _num(l, "annualRateBp"):
		out["rate_text"] = "%s a year" % UIKit.percent_bp(int(l.annualRateBp))
	else:
		var lo: Variant = l.get("minRateBp")
		var hi: Variant = l.get("maxRateBp")
		if (lo is float or lo is int) and (hi is float or hi is int):
			out["rate_text"] = "%s to %s a year depending on risk" % [UIKit.percent_bp(int(lo)), UIKit.percent_bp(int(hi))]
		elif l.get("annualRateBp") is Dictionary:
			var r: Dictionary = l.annualRateBp
			if _num(r, "min") and _num(r, "max"):
				out["rate_text"] = "%s to %s a year depending on risk" % [UIKit.percent_bp(int(r.min)), UIKit.percent_bp(int(r.max))]
	return out


## Maximum agency budget per month: `rules.outsourcing.maxMonthlyCents`, else the older flat key.
static func outsourcing_max(state: Dictionary) -> Dictionary:
	var o: Dictionary = rule_block(state, "outsourcing")
	if _num(o, "maxMonthlyCents"):
		return {"cents": int(o.maxMonthlyCents), "known": true}
	if has_rule(state, "maxOutsourcedMonthlyCents"):
		return {"cents": rule_int(state, "maxOutsourcedMonthlyCents", 0), "known": true}
	return {"cents": FALLBACK_OUTSOURCED_MAX_CENTS, "known": false}


## One sentence on how the agency is paid, built only from the published price tiers; "" when none.
static func outsourcing_pricing_text(state: Dictionary) -> String:
	var tiers: Variant = rule_block(state, "outsourcing").get("tiers")
	if not (tiers is Array) or (tiers as Array).is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	for i: int in range((tiers as Array).size()):
		var t: Variant = (tiers as Array)[i]
		if not (t is Dictionary) or not _num(t, "centsPerPoint"):
			return ""
		var price: String = UIKit.money(int(t.centsPerPoint))
		var bound: Variant = t.get("upToPoints")
		var bound_budget: Variant = t.get("upToMonthlyBudgetCents")
		if bound is float or bound is int:
			parts.append("%s per development point up to %s points" % [price, UIKit.count(int(bound))])
		elif bound_budget is float or bound_budget is int:
			parts.append("%s per development point up to %s a month" % [price, UIKit.money(int(bound_budget))])
		elif i == 0:
			parts.append("%s per development point" % price)
		else:
			parts.append("%s per point above that" % price)
	return ", ".join(parts)


## {total, humans, ai, open, registrationEndsDay} from `rules.seats` or the view's `seats`; {} when absent.
static func seats(state: Dictionary) -> Dictionary:
	var s: Variant = state.get("seats")
	if not (s is Dictionary):
		s = rule_block(state, "seats")
	if not (s is Dictionary) or not _num(s, "total"):
		return {}
	var d: Dictionary = s
	return {"total": int(d.total), "humans": int(d.get("humans", 0)), "ai": int(d.get("ai", 0)), "open": int(d.get("open", 0)),
		"registrationEndsDay": int(d.get("registrationEndsDay", 0)) if _num(d, "registrationEndsDay") else -1}


## "8 companies · 1 human · 7 AI · registration closes day 14" (or "registration closed"); "" when unknown.
static func seats_text(state: Dictionary) -> String:
	var s: Dictionary = seats(state)
	if s.is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	parts.append("%d %s" % [s.total, "company" if s.total == 1 else "companies"])
	parts.append("%d %s" % [s.humans, "human" if s.humans == 1 else "humans"])
	parts.append("%d AI" % s.ai)
	if int(s.open) > 0:
		parts.append("%d open" % s.open)
	var ends: int = int(s.registrationEndsDay)
	if ends >= 0:
		parts.append("registration closes day %d" % ends if int(state.get("day", 0)) < ends else "registration closed")
	return " · ".join(parts)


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
