class_name TeamApp
extends UIApp
## Team: your employees (productivity, motivation, salary, firing) and the shared candidate market.

const CANDIDATES_SHOWN: int = 10
const ROLE_HINTS: Dictionary = {
	"developer": "Raises product quality every day",
	"sales_manager": "Closes deals in the business segments",
	"marketing_specialist": "Makes each marketing euro work harder",
}


func _init() -> void:
	super()
	app_id = "team"
	app_title = "Team"
	app_subtitle = "Hire, motivate and pay your people"
	app_icon = "users"


func _build() -> void:
	if not require_company():
		return
	var c: Dictionary = UIViewModel.company(state)
	var employees: Array = c.get("employees", [])
	var candidates: Array = state.get("candidates", [])
	var stats: UIKit.ResponsiveGrid = UIKit.responsive_grid(240, 3)
	stats.add_child(UIKit.kpi_card("Team size", str(employees.size()), "users", "You plus %d employee%s" % [employees.size(), "" if employees.size() == 1 else "s"]))
	stats.add_child(UIKit.kpi_card("Monthly burn", UIKit.money(c.get("monthlyBurnCents", 0)), "coins", "All recurring costs"))
	stats.add_child(UIKit.kpi_card("Candidates", str(candidates.size()), "user-plus", "Shared with every company"))
	add_child(stats)
	add_child(_employees_card(employees))
	if _offers_supported(c):
		add_child(_offers_card())
	add_child(_candidates_card(candidates))


@warning_ignore("integer_division")
func _employees_card(employees: Array) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Your team", "Pay above the market raises motivation; a pay cut hurts it at once. Payroll adds 30% employer costs.")
	if employees.is_empty():
		card.body.add_child(UIKit.label("Just you for now. Hiring costs one month of salary as a recruitment fee.", "Muted", true))
		return card
	var rows: Array = []
	for e: Variant in employees:
		var emp: Dictionary = e
		var eid: String = str(emp.get("id"))
		var emp_range: Dictionary = UIViewModel.salary_range(state, str(emp.get("role", "")))
		var salary: SpinBox = draft_spin("salary_" + eid, int(emp_range.minCents) / 100, int(emp_range.maxCents) / 100, int(emp.get("salaryCents", 0)) / 100, 50)
		if bool(emp_range.known):
			salary.tooltip_text = "Allowed range: %s to %s" % [UIKit.money(emp_range.minCents), UIKit.money(emp_range.maxCents)]
		salary.custom_minimum_size.x = 140
		var salary_cell: HBoxContainer = UIKit.hbox(UITheme.S8)
		salary_cell.add_child(salary)
		salary_cell.add_child(UIKit.button("Set", "", "", func() -> void:
			send({"type": "SET_EMPLOYEE_SALARY", "employeeId": eid, "salaryCents": int(salary.value) * 100}, "Salary updated")
			clear_draft("salary_" + eid)))
		var fire: Button = UIKit.confirm_button("Fire", func() -> void: send({"type": "FIRE_EMPLOYEE", "employeeId": eid}, "Employee let go"))
		rows.append([_person_cell(emp), _meter_cell(int(emp.get("skill", 0)), 100, ""), _meter_cell(int(emp.get("motivation", 0)), 100, "motivation"),
			"%s" % UIKit.percent_bp(emp.get("productivityBp", 0)), salary_cell, fire])
	card.body.add_child(UIKit.table([
		{"title": "Employee", "ratio": 2.2}, {"title": "Skill", "ratio": 1.4}, {"title": "Motivation", "ratio": 1.4},
		{"title": "Productivity", "ratio": 1.0, "align": "right", "num": true}, {"title": "Salary per month", "ratio": 2.6, "align": "right"}, {"title": "", "ratio": 1.0, "align": "right"},
	], rows))
	return card


func _person_cell(person: Dictionary) -> Control:
	var box: VBoxContainer = UIKit.vbox(0)
	box.add_child(UIKit.label(str(person.get("name", "")), "Subheading"))
	box.add_child(UIKit.label(UIKit.nice(person.get("role", "")), "Faint"))
	return box


## A value out of `max_value` as a number plus bar; "motivation" colours low values as warnings.
func _meter_cell(value: int, max_value: int, kind: String) -> Control:
	var box: HBoxContainer = UIKit.hbox(UITheme.S8)
	var tone: String = ""
	if kind == "motivation":
		tone = tone_for_ratio(float(value), 60.0, 35.0)
	var meter: ProgressBar = UIKit.bar(value, max_value, tone, -1.0, 6)
	meter.custom_minimum_size.x = 90
	box.add_child(meter)
	var l: Label = UIKit.label(str(value), "Num")
	l.custom_minimum_size.x = 28
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(l)
	return box


## True when the server supports hiring offers (it sends `hireOffers`); otherwise candidates are
## hired instantly at their asking salary.
func _offers_supported(c: Dictionary) -> bool:
	return c.get("hireOffers") is Array


func _candidates_card(candidates: Array) -> UIKit.Card:
	var c: Dictionary = UIViewModel.company(state)
	var offers_on: bool = _offers_supported(c)
	var days: int = UIViewModel.offer_resolution_days(state)
	var subtitle: String = "Everyone looking for a job this season, visible to every company. First to hire wins."
	if offers_on:
		subtitle = "Make an offer: after %s each candidate picks the best offer from every company, human or AI." % ("%d days" % days if days >= 0 else "a few days")
	var card: UIKit.Card = UIKit.card("Candidates", subtitle)
	if candidates.is_empty():
		card.body.add_child(UIKit.label("No candidates are on the market right now. New ones appear every few days.", "Muted", true))
		return card
	var pending_for: Dictionary = {}
	for o: Variant in UIViewModel.pending_hire_offers(state):
		pending_for[str((o as Dictionary).get("candidateId"))] = true
	var sorted: Array = candidates.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("skill", 0)) > int(b.get("skill", 0)))
	var show_all: bool = bool(_draft.get("show_all", false))
	var shown: Array = sorted if show_all else sorted.slice(0, CANDIDATES_SHOWN)
	var rows: Array = []
	for cand: Variant in shown:
		var person: Dictionary = cand
		var cid: String = str(person.get("id"))
		var role: String = str(person.get("role", ""))
		var info: VBoxContainer = UIKit.vbox(0)
		info.add_child(UIKit.label(str(person.get("name", "")), "Subheading"))
		info.add_child(UIKit.label("%s · %s" % [UIKit.nice(role), ROLE_HINTS.get(role, "")], "Faint"))
		var row: Array = [info, _meter_cell(int(person.get("skill", 0)), 100, ""), "%d yrs" % int(person.get("experienceYears", 0)), UIKit.money(person.get("askingSalaryCents", 0))]
		if offers_on:
			row.append(_competition_cell(person))
			row.append(_offer_cell(person, role, cid, pending_for.has(cid)))
		else:
			var hire: Button = UIKit.button("Hire", "PrimaryButton", "user-plus", func() -> void:
				send({"type": "HIRE_CANDIDATE", "candidateId": cid}, "Candidate hired"))
			hire.tooltip_text = "Hires at the asking salary. You can adjust the salary afterwards."
			row.append(hire)
		rows.append(row)
	var columns: Array = [
		{"title": "Candidate", "ratio": 3.0}, {"title": "Skill", "ratio": 1.4}, {"title": "Experience", "ratio": 1.0, "align": "right", "num": true},
		{"title": "Asking per month", "ratio": 1.4, "align": "right", "num": true}]
	if offers_on:
		columns.append({"title": "Competing offers", "ratio": 1.2, "align": "right"})
		columns.append({"title": "Your offer per month", "ratio": 3.0, "align": "right"})
	else:
		columns.append({"title": "", "ratio": 1.2, "align": "right"})
	card.body.add_child(UIKit.table(columns, rows))
	if sorted.size() > CANDIDATES_SHOWN:
		card.body.add_child(UIKit.button("Show fewer" if show_all else "Show all %d candidates" % sorted.size(), "GhostButton", "", func() -> void:
			_draft["show_all"] = not show_all
			render(state, true)))
	return card


## How many other offers the candidate has already received; "Unknown" when the server does not say.
func _competition_cell(person: Dictionary) -> Control:
	var n: int = UIViewModel.competing_offers(person)
	if n < 0:
		return UIKit.label("Unknown", "Faint")
	if n == 0:
		return UIKit.label("None yet", "Muted")
	return UIKit.pill("%d competing" % n, "warn")


@warning_ignore("integer_division")
func _offer_cell(person: Dictionary, role: String, cid: String, has_pending: bool) -> Control:
	if has_pending:
		return UIKit.pill("Offer pending", "info")
	var salary_range: Dictionary = UIViewModel.salary_range(state, role)
	var min_euros: int = int(salary_range.minCents) / 100
	var max_euros: int = int(salary_range.maxCents) / 100
	var asking: int = clampi(int(person.get("askingSalaryCents", 0)) / 100, min_euros, maxi(max_euros, min_euros))
	var box: HBoxContainer = UIKit.hbox(UITheme.S8)
	box.alignment = BoxContainer.ALIGNMENT_END
	var spin: SpinBox = draft_spin("offer_" + cid, min_euros, max_euros, asking, 50)
	spin.custom_minimum_size.x = 130
	if bool(salary_range.known):
		spin.tooltip_text = "%s salary range: %s to %s" % [UIKit.nice(role), UIKit.money(salary_range.minCents), UIKit.money(salary_range.maxCents)]
	box.add_child(spin)
	box.add_child(UIKit.button("Make offer", "PrimaryButton", "user-plus", func() -> void:
		send({"type": "MAKE_HIRE_OFFER", "candidateId": cid, "salaryCents": int(spin.value) * 100}, "Offer sent")
		clear_draft("offer_" + cid)))
	if bool(salary_range.known):
		var wrap: VBoxContainer = UIKit.vbox(2)
		wrap.add_child(box)
		var hint: Label = UIKit.label("Range %s to %s" % [UIKit.money(salary_range.minCents), UIKit.money(salary_range.maxCents)], "Faint")
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		wrap.add_child(hint)
		return wrap
	return box


const OFFER_TONES: Dictionary = {"pending": "info", "accepted": "good", "rejected": "bad", "withdrawn": "", "expired": "warn"}
const OFFERS_HISTORY_SHOWN: int = 6


## Your hiring offers: pending ones first with the day they resolve, then the latest outcomes.
func _offers_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Your hiring offers", "Offers are decided when they resolve. A withdrawn offer costs nothing.")
	var offers: Array = UIViewModel.hire_offers(state).duplicate()
	if offers.is_empty():
		card.body.add_child(UIKit.label("No offers yet. Pick a candidate below and make an offer.", "Muted", true))
		return card
	var today: int = int(state.get("day", 0))
	offers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: bool = str(a.get("status")) == "pending"
		var pb: bool = str(b.get("status")) == "pending"
		if pa != pb:
			return pa
		return int(a.get("createdDay", 0)) > int(b.get("createdDay", 0)))
	var rows: Array = []
	var done_shown: int = 0
	for o: Variant in offers:
		var offer: Dictionary = o
		var status: String = str(offer.get("status", ""))
		if status != "pending":
			if done_shown >= OFFERS_HISTORY_SHOWN:
				continue
			done_shown += 1
		var oid: String = str(offer.get("id"))
		var who: VBoxContainer = UIKit.vbox(0)
		who.add_child(UIKit.label(str(offer.get("candidateName", "")), "Subheading"))
		who.add_child(UIKit.label(UIKit.nice(offer.get("role", "")), "Faint"))
		var resolves: String = "-"
		if status == "pending":
			var left: int = int(offer.get("resolvesDay", today)) - today
			resolves = "Day %d (%s)" % [int(offer.get("resolvesDay", 0)), "today" if left <= 0 else "in %d day%s" % [left, "" if left == 1 else "s"]]
		var action: Control = Control.new()
		if status == "pending":
			action = UIKit.button("Withdraw", "", "x", func() -> void: send({"type": "WITHDRAW_HIRE_OFFER", "offerId": oid}, "Offer withdrawn"))
		rows.append([who, UIKit.money(offer.get("salaryCents", 0)), "Day %d" % int(offer.get("createdDay", 0)), resolves, UIKit.pill(UIKit.nice(status), OFFER_TONES.get(status, "")), action])
	card.body.add_child(UIKit.table([
		{"title": "Candidate", "ratio": 2.4}, {"title": "Offered per month", "ratio": 1.5, "align": "right", "num": true}, {"title": "Made", "ratio": 1.0, "num": true},
		{"title": "Resolves", "ratio": 1.8}, {"title": "Status", "ratio": 1.2}, {"title": "", "ratio": 1.2, "align": "right"},
	], rows))
	return card
