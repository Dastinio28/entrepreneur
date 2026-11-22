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
		var salary: SpinBox = draft_spin("salary_" + eid, 500, 20_000, int(emp.get("salaryCents", 0)) / 100, 50)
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


func _candidates_card(candidates: Array) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Candidates", "Everyone looking for a job this season, visible to every company. First to hire wins.")
	if candidates.is_empty():
		card.body.add_child(UIKit.label("No candidates are on the market right now. New ones appear every few days.", "Muted", true))
		return card
	var sorted: Array = candidates.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("skill", 0)) > int(b.get("skill", 0)))
	var show_all: bool = bool(_draft.get("show_all", false))
	var shown: Array = sorted if show_all else sorted.slice(0, CANDIDATES_SHOWN)
	var rows: Array = []
	for cand: Variant in shown:
		var person: Dictionary = cand
		var cid: String = str(person.get("id"))
		var hire: Button = UIKit.button("Hire", "PrimaryButton", "user-plus", func() -> void:
			send({"type": "HIRE_CANDIDATE", "candidateId": cid}, "Candidate hired"))
		hire.tooltip_text = "Hires at the asking salary. You can adjust the salary afterwards."
		var role: String = str(person.get("role", ""))
		var info: VBoxContainer = UIKit.vbox(0)
		info.add_child(UIKit.label(str(person.get("name", "")), "Subheading"))
		info.add_child(UIKit.label("%s · %s" % [UIKit.nice(role), ROLE_HINTS.get(role, "")], "Faint"))
		rows.append([info, _meter_cell(int(person.get("skill", 0)), 100, ""), "%d yrs" % int(person.get("experienceYears", 0)), UIKit.money(person.get("askingSalaryCents", 0)), hire])
	card.body.add_child(UIKit.table([
		{"title": "Candidate", "ratio": 3.0}, {"title": "Skill", "ratio": 1.4}, {"title": "Experience", "ratio": 1.0, "align": "right", "num": true},
		{"title": "Asking per month", "ratio": 1.4, "align": "right", "num": true}, {"title": "", "ratio": 1.2, "align": "right"},
	], rows))
	if sorted.size() > CANDIDATES_SHOWN:
		card.body.add_child(UIKit.button("Show fewer" if show_all else "Show all %d candidates" % sorted.size(), "GhostButton", "", func() -> void:
			_draft["show_all"] = not show_all
			render(state, true)))
	return card
