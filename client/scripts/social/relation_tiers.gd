class_name RelationTiers
extends RefCounted
## Relation score (-100..+100) between two founders and its tiers (round 4 §1.5):
## enemy <= -60 < rival <= -20 < neutral < 20 <= acquaintance < 50 <= friend < 80 <= ally.
## The server sends both `score` and `tier`; the tier it sends wins, the score is the fallback.
## Also decides which actions of the interaction wheel a tier allows (the server checks again).

const TIERS: Array[String] = ["enemy", "rival", "neutral", "acquaintance", "friend", "ally"]
const LABELS: Dictionary = {
	"enemy": "Enemy", "rival": "Rival", "neutral": "Neutral",
	"acquaintance": "Acquaintance", "friend": "Friend", "ally": "Ally",
}
## Name-plate and pill colours: hostile reds and ambers, neutral grey, friendly blues and greens.
const COLORS: Dictionary = {
	"enemy": Color("#FF5C5C"), "rival": Color("#FF9F43"), "neutral": Color("#C9D1DB"),
	"acquaintance": Color("#6BA0FF"), "friend": Color("#3DDC97"), "ally": Color("#2EC4B6"),
}
const TONES: Dictionary = {
	"enemy": "bad", "rival": "warn", "neutral": "", "acquaintance": "info", "friend": "good", "ally": "good",
}
const FRIEND_REQUEST_MIN: int = 20


static func tier_for_score(score: int) -> String:
	if score <= -60:
		return "enemy"
	if score <= -20:
		return "rival"
	if score < 20:
		return "neutral"
	if score < 50:
		return "acquaintance"
	if score < 80:
		return "friend"
	return "ally"


## The tier of a relation entry: the server's `tier` when it is a known one, else from `score`.
static func tier_of(relation: Dictionary) -> String:
	var tier: String = str(relation.get("tier", ""))
	return tier if TIERS.has(tier) else tier_for_score(int(relation.get("score", 0)))


static func label(tier: String) -> String:
	return str(LABELS.get(tier, "Neutral"))


static func color(tier: String) -> Color:
	return COLORS.get(tier, COLORS["neutral"])


static func tone(tier: String) -> String:
	return str(TONES.get(tier, ""))


static func is_friendly(tier: String) -> bool:
	return tier == "friend" or tier == "ally"


static func is_hostile(tier: String) -> bool:
	return tier == "rival" or tier == "enemy"


## Every wheel action for a relation, in wheel order: `{id, label, enabled, reason}`.
## `relation` may be empty (a founder we never met: score 0, neutral).
static func actions(relation: Dictionary, blocked: bool, muted: bool) -> Array[Dictionary]:
	var tier: String = tier_of(relation)
	var score: int = int(relation.get("score", 0))
	var friendly: bool = is_friendly(tier)
	var hostile: bool = is_hostile(tier)
	var out: Array[Dictionary] = []
	out.append(_action("talk", "Talk", true))
	out.append(_action("compliment", "Compliment", true))
	out.append(_action("insult", "Insult", true))
	if bool(relation.get("incomingRequest", false)):
		out.append(_action("accept_friend", "Accept friend request", true))
	elif friendly:
		out.append(_action("friend_request", "Friend request", false, "You are already friends."))
	elif bool(relation.get("outgoingRequest", false)):
		out.append(_action("friend_request", "Friend request", false, "Request sent, waiting for an answer."))
	else:
		out.append(_action("friend_request", "Friend request", score >= FRIEND_REQUEST_MIN, "Needs a relation of %d or more (now %d)." % [FRIEND_REQUEST_MIN, score]))
	var peace_by: String = str(relation.get("peaceProposedBy", ""))
	if bool(relation.get("incomingPeace", false)) or (peace_by != "" and peace_by == str(relation.get("participantId", ""))):
		out.append(_action("accept_peace", "Accept peace", true))
	elif hostile:
		var proposed: bool = bool(relation.get("peaceProposed", false))
		out.append(_action("make_peace", "Make peace", not proposed, "Peace already proposed."))
	else:
		out.append(_action("declare_rivalry", "Declare rivalry", true))
	var friend_reason: String = "Only between friends (relation 50 or more)."
	out.append(_action("partnership", "Propose partnership", friendly, friend_reason))
	out.append(_action("loan", "Offer loan", friendly, friend_reason))
	var rival_reason: String = "Only against rivals or enemies (declare a rivalry first)."
	out.append(_action("poach", "Poach", hostile, rival_reason))
	out.append(_action("smear", "Smear", hostile, rival_reason))
	out.append(_action("price_war", "Price war", hostile, rival_reason))
	out.append(_action("block", "Unblock" if blocked else "Block", true))
	out.append(_action("mute", "Unmute" if muted else "Mute", true))
	return out


static func _action(id: String, text: String, enabled: bool, reason: String = "") -> Dictionary:
	return {"id": id, "label": text, "enabled": enabled, "reason": "" if enabled else reason}
