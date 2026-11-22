class_name SocialViewModel
extends RefCounted
## Reads `view.social` (round 4 §3.4): reputation, relations, partnerships, founder loans, hostile
## actions, block/mute lists and the public feed. Also builds the social commands of §3.3, so the
## wheel, the social panel and the Social app send exactly the same payloads.

const FEED_MAX: int = 50
const HOSTILE_TEXT: Dictionary = {"poach": "Poaching attempt", "smear": "Smear campaign", "price_war": "Price war"}
const PARTNERSHIP_TEXT: Dictionary = {"co_marketing": "Co-marketing", "referral": "Referral"}
const OPEN_STATUSES: Array[String] = ["proposed", "pending", "offered"]


static func social(state: Dictionary) -> Dictionary:
	var s: Variant = state.get("social")
	return s if s is Dictionary else {}


static func has_social(state: Dictionary) -> bool:
	return not social(state).is_empty()


static func my_id(state: Dictionary) -> String:
	var me: Variant = state.get("me")
	return str((me as Dictionary).get("id", "")) if me is Dictionary else ""


static func reputation(state: Dictionary) -> int:
	return clampi(int(social(state).get("reputation", 0)), 0, 100)


## Relations, best first; each gains `tier` (validated) and `tierLabel`.
static func relations(state: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Variant in social(state).get("relations", []):
		if not (entry is Dictionary):
			continue
		var r: Dictionary = (entry as Dictionary).duplicate()
		r["score"] = clampi(int(r.get("score", 0)), -100, 100)
		r["tier"] = RelationTiers.tier_of(r)
		r["tierLabel"] = RelationTiers.label(str(r["tier"]))
		out.append(r)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["score"]) > int(b["score"]))
	return out


static func relation_with(state: Dictionary, participant_id: String) -> Dictionary:
	for r: Dictionary in relations(state):
		if str(r.get("participantId", "")) == participant_id:
			return r
	return {}


static func incoming_friend_requests(state: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r: Dictionary in relations(state):
		if bool(r.get("incomingRequest", false)):
			out.append(r)
	return out


## Peace proposals made to us: `incomingPeace: true`, or `peaceProposedBy` naming the other founder.
static func incoming_peace(state: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r: Dictionary in relations(state):
		if is_incoming_peace(r):
			out.append(r)
	return out


static func is_incoming_peace(r: Dictionary) -> bool:
	if bool(r.get("incomingPeace", false)):
		return true
	var by: String = str(r.get("peaceProposedBy", ""))
	return by != "" and by == str(r.get("participantId", ""))


static func is_blocked(state: Dictionary, participant_id: String) -> bool:
	return _ids(social(state).get("blocked", [])).has(participant_id)


static func is_muted(state: Dictionary, participant_id: String) -> bool:
	return _ids(social(state).get("muted", [])).has(participant_id)


static func partnerships(state: Dictionary) -> Array[Dictionary]:
	return _dicts(social(state).get("partnerships", []))


static func founder_loans(state: Dictionary) -> Array[Dictionary]:
	return _dicts(social(state).get("founderLoans", []))


static func hostile(state: Dictionary) -> Array[Dictionary]:
	return _dicts(social(state).get("hostile", []))


## Hostile actions aimed at us that we can still answer (retention bonus, PR response, peace).
static func counterable(state: Dictionary) -> Array[Dictionary]:
	var me: String = my_id(state)
	var out: Array[Dictionary] = []
	for h: Dictionary in hostile(state):
		if bool(h.get("counterable", false)) and (me == "" or str(h.get("targetId", "")) == me):
			out.append(h)
	return out


## Whether an open proposal (partnership or loan) waits for OUR answer. The server marks it with
## `incoming`; without that flag, a proposal made by someone else is assumed to be for us.
static func awaits_my_answer(entry: Dictionary, state: Dictionary) -> bool:
	if not OPEN_STATUSES.has(str(entry.get("status", ""))):
		return false
	if entry.has("incoming"):
		return bool(entry["incoming"])
	var by: String = str(entry.get("proposedById", entry.get("lenderId", "")))
	return by != "" and by != my_id(state)


static func partnership_title(p: Dictionary) -> String:
	return "%s with %s" % [PARTNERSHIP_TEXT.get(str(p.get("kind", "")), "Partnership"), p.get("partnerName", "a founder")]


static func hostile_title(h: Dictionary) -> String:
	return "%s by %s" % [HOSTILE_TEXT.get(str(h.get("kind", "")), "Hostile action"), h.get("byName", "a founder")]


## The command that answers a hostile action, or {} when none applies.
static func counter_command(h: Dictionary, budget_cents: int) -> Dictionary:
	match str(h.get("kind", "")):
		"poach":
			if str(h.get("employeeId", "")) == "":
				return {}
			return {"type": "RETENTION_BONUS", "employeeId": str(h["employeeId"]), "bonusCents": budget_cents}
		"smear":
			return {"type": "PR_RESPONSE", "campaignId": str(h.get("id", "")), "budgetCents": budget_cents}
		"price_war":
			return {"type": "MAKE_PEACE", "targetId": str(h.get("byId", ""))}
	return {}


## Feed lines "Day 12 · 14:00  Ava and Bo are now friends.", newest first, at most FEED_MAX.
static func feed_lines(state: Dictionary) -> Array[String]:
	var entries: Array[Dictionary] = _dicts(social(state).get("feed", []))
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("day", 0)) * 24 + int(a.get("hour", 0)) > int(b.get("day", 0)) * 24 + int(b.get("hour", 0)))
	var out: Array[String] = []
	for e: Dictionary in entries.slice(0, FEED_MAX):
		out.append("%s   %s" % [GameClock.format(int(e.get("day", 0)), float(int(e.get("hour", 0)))), e.get("text", "")])
	return out


# ------------------------------------------------------------------ commands (§3.3)
static func interact(target_id: String, kind: String) -> Dictionary:
	return {"type": "SOCIAL_INTERACT", "targetId": target_id, "kind": kind}


static func friend_request(target_id: String) -> Dictionary:
	return {"type": "SEND_FRIEND_REQUEST", "targetId": target_id}


static func respond_friend(from_id: String, accept: bool) -> Dictionary:
	return {"type": "RESPOND_FRIEND_REQUEST", "fromId": from_id, "accept": accept}


static func declare_rivalry(target_id: String) -> Dictionary:
	return {"type": "DECLARE_RIVALRY", "targetId": target_id}


static func make_peace(target_id: String) -> Dictionary:
	return {"type": "MAKE_PEACE", "targetId": target_id}


static func respond_peace(from_id: String, accept: bool) -> Dictionary:
	return {"type": "RESPOND_PEACE", "fromId": from_id, "accept": accept}


static func propose_partnership(target_id: String, kind: String, days: int, budget_cents: int) -> Dictionary:
	var c: Dictionary = {"type": "PROPOSE_PARTNERSHIP", "targetId": target_id, "kind": kind, "days": days}
	if kind == "co_marketing":
		c["budgetCents"] = budget_cents
	return c


static func respond_partnership(partnership_id: String, accept: bool) -> Dictionary:
	return {"type": "RESPOND_PARTNERSHIP", "partnershipId": partnership_id, "accept": accept}


static func end_partnership(partnership_id: String) -> Dictionary:
	return {"type": "END_PARTNERSHIP", "partnershipId": partnership_id}


static func offer_loan(target_id: String, amount_cents: int, rate_bp: int, term_days: int) -> Dictionary:
	return {"type": "OFFER_FOUNDER_LOAN", "targetId": target_id, "amountCents": amount_cents, "rateBp": rate_bp, "termDays": term_days}


static func respond_loan(loan_id: String, accept: bool) -> Dictionary:
	return {"type": "RESPOND_FOUNDER_LOAN", "loanId": loan_id, "accept": accept}


static func poach(target_id: String, employee_id: String, salary_cents: int) -> Dictionary:
	return {"type": "POACH_EMPLOYEE", "targetId": target_id, "employeeId": employee_id, "salaryCents": salary_cents}


static func smear(target_id: String, budget_cents: int) -> Dictionary:
	return {"type": "SMEAR_CAMPAIGN", "targetId": target_id, "budgetCents": budget_cents}


static func price_war(target_id: String, segment_id: String) -> Dictionary:
	return {"type": "DECLARE_PRICE_WAR", "targetId": target_id, "segmentId": segment_id}


static func _dicts(list: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if list is Array:
		for e: Variant in list:
			if e is Dictionary:
				out.append(e)
	return out


static func _ids(list: Variant) -> Array[String]:
	var out: Array[String] = []
	if list is Array:
		for e: Variant in list:
			out.append(str(e))
	return out
