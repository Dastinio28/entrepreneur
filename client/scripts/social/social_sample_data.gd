class_name SocialSampleData
extends RefCounted
## Fixture data in the exact shapes of the round 4 contract (view.founder, view.social, clock,
## presence_update): used by the unit tests and by the developer preview
## (`ENTREPRENEUR_FIXTURE=social`, see SocialPreview) that renders the HUD, the social panel and a
## second founder without a running server. Never shown in a normal game.

const ME: String = "seat1"
const FRIEND: String = "seat2"
const RIVAL: String = "ai_3"


static func clock(day: int = 12, hour: int = 7, minute: int = 45) -> Dictionary:
	return {"msPerDay": 300_000, "day": day, "hour": hour, "minute": minute, "isNight": GameClock.is_night_hour(hour + minute / 60.0), "startedAtMs": 0}


static func founder(energy: int = 72, physical: int = 35, mental: int = 15) -> Dictionary:
	return {
		"energy": energy, "physical": physical, "mental": mental, "activity": "working", "placeId": null,
		"productivityBp": 8500, "workedHoursToday": 3, "sleptHoursToday": 7, "burnoutUntilDay": null,
		"isNight": false, "homeSlot": 0,
	}


static func social() -> Dictionary:
	return {
		"reputation": 64,
		"relations": [
			{"participantId": FRIEND, "name": "Ava Stone", "kind": "human", "companyName": "Lumen Works", "score": 56, "tier": "friend", "incomingRequest": false, "outgoingRequest": false, "peaceProposed": false},
			{"participantId": "seat4", "name": "Milo Hart", "kind": "human", "companyName": "Kestrel Apps", "score": 24, "tier": "acquaintance", "incomingRequest": true, "outgoingRequest": false, "peaceProposed": false},
			{"participantId": RIVAL, "name": "Soren Nguyen", "kind": "ai", "companyName": "Plumeline", "score": -42, "tier": "rival", "incomingRequest": false, "outgoingRequest": false, "peaceProposed": false},
			{"participantId": "ai_5", "name": "Ines Rocha", "kind": "ai", "companyName": "Fernlane", "score": -75, "tier": "enemy", "incomingRequest": false, "outgoingRequest": false, "peaceProposed": false},
		],
		"partnerships": [
			{"id": "pship_1", "kind": "co_marketing", "partnerId": FRIEND, "partnerName": "Ava Stone", "status": "active", "endsDay": 40, "budgetCents": 300_000},
			{"id": "pship_2", "kind": "referral", "partnerId": "seat4", "partnerName": "Milo Hart", "status": "proposed", "endsDay": 60, "budgetCents": 0, "incoming": true},
		],
		"founderLoans": [
			{"id": "floan_1", "lenderId": FRIEND, "lenderName": "Ava Stone", "borrowerId": ME, "borrowerName": "Dastan", "amountCents": 500_000, "rateBp": 400, "termDays": 60, "status": "active", "outstandingCents": 350_000},
		],
		"hostile": [
			{"id": "smear_1", "kind": "smear", "byId": RIVAL, "byName": "Soren Nguyen", "targetId": ME, "status": "active", "endsDay": 15, "counterable": true},
			{"id": "poach_1", "kind": "poach", "byId": "ai_5", "byName": "Ines Rocha", "targetId": ME, "status": "pending", "endsDay": 13, "counterable": true, "employeeId": "emp_1", "employeeName": "Luca Singh"},
		],
		"blocked": [],
		"muted": [],
		"feed": [
			{"day": 12, "hour": 7, "text": "Soren Nguyen launched a smear campaign against Northwind Labs.", "kind": "hostile"},
			{"day": 11, "hour": 18, "text": "Ava Stone and Dastan started a co-marketing partnership.", "kind": "partnership"},
			{"day": 10, "hour": 13, "text": "Dastan and Ava Stone are now friends.", "kind": "friendship"},
		],
	}


## A full view: the UI sample state plus the round 4 blocks.
static func state() -> Dictionary:
	var s: Dictionary = UISampleData.state()
	s["day"] = 12
	s["founder"] = founder()
	s["social"] = social()
	s["world"] = {"homeSlot": 0, "places": []}
	return s


## A presence entry as the server sends it (before parsing).
static func presence_entry(id: String, name_text: String, x: float, z: float, company: String = "", kind: String = "human", anim: String = "idle", activity: String = "idle") -> Dictionary:
	return {"id": id, "name": name_text, "kind": kind, "x": x, "z": z, "yaw": 180.0, "anim": anim, "district": "residential",
		"activity": activity, "online": true, "homeSlot": 1, "company": company}


static func presence_update(entries: Array) -> Dictionary:
	return {"serverTimeMs": 0, "clock": clock(), "players": entries}
