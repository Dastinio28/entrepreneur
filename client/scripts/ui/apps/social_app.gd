class_name SocialApp
extends UIApp
## Social: reputation, everything waiting for an answer (friend requests, peace, partnerships,
## founder loans, attacks to counter), relations with their tier, partnerships, founder loans and
## the public feed. Used on the computer and in the in-world social panel (Tab). Every button sends
## a validated server command (SocialViewModel builds them); nothing here changes a number itself.

const COUNTER_DEFAULT_EUROS: int = 2_000
const COUNTER_MAX_EUROS: int = 100_000


func _init() -> void:
	super()
	app_id = "social"
	app_title = "Social"
	app_subtitle = "Friends, rivals, partnerships and the city's news"
	app_icon = "users"


func _build() -> void:
	if not SocialViewModel.has_social(state):
		add_child(UIKit.empty_state("users", "No social data yet", "Relations, partnerships and the news feed appear here once the server runs the shared city."))
		return
	add_child(_stats())
	var waiting: UIKit.Card = _waiting_card()
	if waiting != null:
		add_child(waiting)
	add_child(_relations_card())
	add_child(_partnerships_card())
	add_child(_feed_card())


func _stats() -> Control:
	var rel: Array[Dictionary] = SocialViewModel.relations(state)
	var friends: int = 0
	var rivals: int = 0
	for r: Dictionary in rel:
		if RelationTiers.is_friendly(str(r["tier"])):
			friends += 1
		elif RelationTiers.is_hostile(str(r["tier"])):
			rivals += 1
	var active: int = 0
	for p: Dictionary in SocialViewModel.partnerships(state):
		if str(p.get("status", "")) == "active":
			active += 1
	var rep: int = SocialViewModel.reputation(state)
	var grid: UIKit.ResponsiveGrid = UIKit.responsive_grid(200, 4)
	grid.add_child(UIKit.kpi_card("Reputation", "%d / 100" % rep, "trophy", "Public: everyone sees it", "muted", tone_for_ratio(rep, 60, 35)))
	grid.add_child(UIKit.kpi_card("Friends", str(friends), "users", "Friend or ally tier"))
	grid.add_child(UIKit.kpi_card("Rivals", str(rivals), "alert-triangle", "Rival or enemy tier", "muted", "bad" if rivals > 0 else ""))
	grid.add_child(UIKit.kpi_card("Partnerships", str(active), "rocket", "Active now"))
	return grid


## Everything that needs our answer, or null when nothing does.
func _waiting_card() -> UIKit.Card:
	var rows: Array[Control] = []
	for r: Dictionary in SocialViewModel.incoming_friend_requests(state):
		var from_id: String = str(r.get("participantId", ""))
		rows.append(_answer_row("Friend request from %s" % r.get("name", ""), str(r.get("companyName", "")),
			SocialViewModel.respond_friend(from_id, true), SocialViewModel.respond_friend(from_id, false), "Friend request answered"))
	for r: Dictionary in SocialViewModel.incoming_peace(state):
		var peace_id: String = str(r.get("participantId", ""))
		rows.append(_answer_row("%s proposes peace" % r.get("name", ""), "Accepting resets your relation to 0 and ends a price war.",
			SocialViewModel.respond_peace(peace_id, true), SocialViewModel.respond_peace(peace_id, false), "Peace answered"))
	for p: Dictionary in SocialViewModel.partnerships(state):
		if SocialViewModel.awaits_my_answer(p, state):
			var pid: String = str(p.get("id", ""))
			rows.append(_answer_row(SocialViewModel.partnership_title(p) + " (proposed)", _partnership_terms(p),
				SocialViewModel.respond_partnership(pid, true), SocialViewModel.respond_partnership(pid, false), "Partnership answered"))
	for l: Dictionary in SocialViewModel.founder_loans(state):
		if SocialViewModel.awaits_my_answer(l, state):
			var lid: String = str(l.get("id", ""))
			rows.append(_answer_row("Loan offer from %s" % l.get("lenderName", "a founder"), _loan_terms(l),
				SocialViewModel.respond_loan(lid, true), SocialViewModel.respond_loan(lid, false), "Loan offer answered"))
	for h: Dictionary in SocialViewModel.counterable(state):
		rows.append(_counter_row(h))
	if rows.is_empty():
		return null
	var card: UIKit.Card = UIKit.card("Waiting for you", "Answer before it expires.")
	for row: Control in rows:
		card.body.add_child(row)
	return card


func _answer_row(title: String, detail: String, accept: Dictionary, decline: Dictionary, ok_text: String) -> Control:
	var row: HBoxContainer = _row(title, detail)
	row.add_child(UIKit.button("Decline", "GhostButton", "", func() -> void: send(decline, ok_text)))
	row.add_child(UIKit.button("Accept", "PrimaryButton", "check", func() -> void: send(accept, ok_text)))
	return _inset(row)


func _counter_row(h: Dictionary) -> Control:
	var kind: String = str(h.get("kind", ""))
	var detail: String = "Ends on day %d." % int(h.get("endsDay", 0))
	if kind == "poach" and str(h.get("employeeName", "")) != "":
		detail = "They want %s. A retention bonus keeps them. %s" % [h["employeeName"], detail]
	var row: HBoxContainer = _row(SocialViewModel.hostile_title(h), detail)
	if kind == "price_war":
		var cmd: Dictionary = SocialViewModel.counter_command(h, 0)
		row.add_child(UIKit.button("Propose peace", "PrimaryButton", "", func() -> void: send(cmd, "Peace proposed")))
		return _inset(row)
	if SocialViewModel.counter_command(h, 100).is_empty():
		row.add_child(UIKit.pill("Cannot be countered", "warn"))
		return _inset(row)
	var key: String = "counter_%s" % h.get("id", "")
	var spin: SpinBox = draft_spin(key, 100, COUNTER_MAX_EUROS, COUNTER_DEFAULT_EUROS, 100)
	row.add_child(spin)
	var label: String = "Retention bonus" if kind == "poach" else "PR response"
	row.add_child(UIKit.button(label, "PrimaryButton", "", func() -> void:
		send(SocialViewModel.counter_command(h, int(spin.value) * 100), label + " sent")))
	return _inset(row)


func _relations_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Relations", "From -100 (enemy) to +100 (ally). Talk, compliments and partnerships build them.")
	var rel: Array[Dictionary] = SocialViewModel.relations(state)
	if rel.is_empty():
		card.body.add_child(UIKit.label("You have not met anyone yet. Walk to a café or the plaza and press E next to a founder.", "Muted", true))
		return card
	for r: Dictionary in rel:
		var id: String = str(r.get("participantId", ""))
		var who: String = "%s%s" % [r.get("name", ""), "  (AI)" if str(r.get("kind", "")) == "ai" else ""]
		var row: HBoxContainer = _row(who, str(r.get("companyName", "")))
		var meter: RelationBar = RelationBar.new(int(r["score"]))
		meter.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		meter.custom_minimum_size.x = 120
		row.add_child(meter)
		row.add_child(AvatarBadge.new(str(r.get("name", "")), 34))
		row.move_child(row.get_child(row.get_child_count() - 1), 0)
		var tags: Array[String] = []
		if SocialViewModel.is_blocked(state, id):
			tags.append("Blocked")
		if SocialViewModel.is_muted(state, id):
			tags.append("Muted")
		if bool(r.get("outgoingRequest", false)):
			tags.append("Request sent")
		for tag: String in tags:
			row.add_child(UIKit.pill(tag, ""))
		row.add_child(UIKit.pill(str(r["tierLabel"]), RelationTiers.tone(str(r["tier"]))))
		var score: Label = UIKit.tone_label("%+d" % int(r["score"]), "good" if int(r["score"]) >= 20 else ("bad" if int(r["score"]) <= -20 else ""))
		score.custom_minimum_size.x = 48
		score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(score)
		card.body.add_child(_inset(row))
	return card


func _partnerships_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Partnerships and founder loans", "Between friends: co-marketing, referrals and loans, all booked in the ledger.")
	var any: bool = false
	for p: Dictionary in SocialViewModel.partnerships(state):
		if SocialViewModel.awaits_my_answer(p, state):
			continue
		any = true
		var row: HBoxContainer = _row(SocialViewModel.partnership_title(p), _partnership_terms(p))
		var status: String = str(p.get("status", ""))
		row.add_child(UIKit.pill(status.capitalize(), "good" if status == "active" else ""))
		if status == "active":
			var pid: String = str(p.get("id", ""))
			row.add_child(UIKit.confirm_button("End", func() -> void: send(SocialViewModel.end_partnership(pid), "Partnership ended")))
		card.body.add_child(_inset(row))
	for l: Dictionary in SocialViewModel.founder_loans(state):
		if SocialViewModel.awaits_my_answer(l, state):
			continue
		any = true
		var me: String = SocialViewModel.my_id(state)
		var title: String = "Loan from %s" % l.get("lenderName", "") if str(l.get("borrowerId", "")) == me else "Loan to %s" % l.get("borrowerName", "")
		var row: HBoxContainer = _row(title, _loan_terms(l))
		row.add_child(UIKit.pill(str(l.get("status", "")).capitalize(), ""))
		card.body.add_child(_inset(row))
	if not any:
		card.body.add_child(UIKit.label("None yet. Become friends with a founder (relation 50+) and press E next to them to propose one.", "Muted", true))
	return card


func _feed_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("City news", "Public: friendships, rivalries, partnerships and attacks.")
	var lines: Array[String] = SocialViewModel.feed_lines(state)
	if lines.is_empty():
		card.body.add_child(UIKit.label("Nothing has happened between founders yet.", "Muted", true))
	for line: String in lines.slice(0, 20):
		card.body.add_child(UIKit.label(line, "", true))
	return card


func _partnership_terms(p: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if int(p.get("budgetCents", 0)) > 0:
		parts.append("Budget %s (half each)" % UIKit.money(p["budgetCents"]))
	if p.get("endsDay") != null:
		parts.append("until day %d" % int(p["endsDay"]))
	return ", ".join(parts)


func _loan_terms(l: Dictionary) -> String:
	var text: String = "%s at %s a year over %d days" % [UIKit.money(l.get("amountCents", 0)), UIKit.percent_bp(l.get("rateBp", 0)), int(l.get("termDays", 0))]
	if l.has("outstandingCents"):
		text += ", %s left to repay" % UIKit.money(l["outstandingCents"])
	return text


func _row(title: String, detail: String) -> HBoxContainer:
	var row: HBoxContainer = UIKit.hbox(UITheme.S12)
	var left: VBoxContainer = UIKit.vbox(2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(UIKit.label(title, "Subheading"))
	if detail != "":
		left.add_child(UIKit.label(detail, "Muted", true))
	row.add_child(left)
	return row


func _inset(content: Control) -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.theme_type_variation = "Inset"
	panel.add_child(content)
	return panel
