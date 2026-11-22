class_name CommandText
extends RefCounted
## Human wording for command results. The server answers every command with
## `{ok, commandId, type, targetId?, message, error?}`; the toast names what happened, using the
## target's name from the latest view when the server reports a `targetId`.

const DONE: Dictionary = {
	"CREATE_COMPANY": "Company created",
	"TOP_UP_CAPITAL": "Capital added to the company",
	"CREATE_PRODUCT": "Product created",
	"SET_PRODUCT_PRICE": "Price updated",
	"LAUNCH_PRODUCT": "Product launched",
	"SET_MARKETING_BUDGET": "Marketing budget updated",
	"HIRE_CANDIDATE": "Candidate hired",
	"MAKE_HIRE_OFFER": "Offer sent",
	"WITHDRAW_HIRE_OFFER": "Offer withdrawn",
	"FIRE_EMPLOYEE": "Employee let go",
	"SET_EMPLOYEE_SALARY": "Salary updated",
	"REQUEST_FINANCING": "Financing requested",
	"ACCEPT_OFFER": "Investor offer accepted",
	"DECLINE_OFFER": "Investor offer declined",
	"REQUEST_LOAN": "Loan granted",
	"SET_OUTSOURCED_DEV_BUDGET": "Agency budget updated",
	"MEET_CLIENTS": "Client meetings booked for today",
	"SEND_FRIEND_REQUEST": "Friend request sent",
	"RESPOND_FRIEND_REQUEST": "Friend request answered",
	"DECLARE_RIVALRY": "Rivalry declared",
	"MAKE_PEACE": "Peace proposed",
	"RESPOND_PEACE": "Peace proposal answered",
	"PROPOSE_PARTNERSHIP": "Partnership proposed",
	"RESPOND_PARTNERSHIP": "Partnership answered",
	"END_PARTNERSHIP": "Partnership ended",
	"OFFER_FOUNDER_LOAN": "Loan offered",
	"RESPOND_FOUNDER_LOAN": "Loan offer answered",
	"POACH_EMPLOYEE": "Poaching attempt started",
	"RETENTION_BONUS": "Retention bonus paid",
	"SMEAR_CAMPAIGN": "Smear campaign launched",
	"PR_RESPONSE": "PR response launched",
	"DECLARE_PRICE_WAR": "Price war declared",
}
## Where the target of a command lives in the view, so its name can follow the sentence.
const NAME_LOOKUP: Dictionary = {
	"CREATE_PRODUCT": "product", "SET_PRODUCT_PRICE": "product", "LAUNCH_PRODUCT": "product", "SET_MARKETING_BUDGET": "product",
	"HIRE_CANDIDATE": "candidate", "FIRE_EMPLOYEE": "employee", "SET_EMPLOYEE_SALARY": "employee",
	"MAKE_HIRE_OFFER": "hire_offer", "WITHDRAW_HIRE_OFFER": "hire_offer", "ACCEPT_OFFER": "offer", "DECLINE_OFFER": "offer",
}


## The toast text for a successful result. `fallback` is the wording the app queued when it sent the command.
static func success(result: Dictionary, state: Dictionary, fallback: String = "") -> String:
	var type: String = str(result.get("type", ""))
	if DONE.has(type):
		var text: String = str(DONE[type])
		var target: String = name_of(str(result.get("targetId", "")), str(NAME_LOOKUP.get(type, "")), state)
		return "%s: %s" % [text, target] if target != "" else text
	var message: String = str(result.get("message", ""))
	if message != "" and message.to_lower() != "ok":
		return message
	return fallback if fallback != "" else "Done"


## The toast text for a refused command: the server's reason, never a made-up one.
static func failure(result: Dictionary) -> String:
	var err: Variant = result.get("error")
	if err is Dictionary and str((err as Dictionary).get("message", "")) != "":
		return str((err as Dictionary).message)
	var message: String = str(result.get("message", ""))
	return message if message != "" else "The server refused the command."


## Display name of a product, employee, candidate, investor offer or hiring offer; "" when unknown.
static func name_of(target_id: String, kind: String, state: Dictionary) -> String:
	if target_id == "" or kind == "":
		return ""
	var company: Dictionary = UIViewModel.company(state)
	match kind:
		"product":
			return _find(company.get("products", []), target_id, "name")
		"employee":
			return _find(company.get("employees", []), target_id, "name")
		"candidate":
			return _find(state.get("candidates", []), target_id, "name")
		"offer":
			return _find(company.get("offers", []), target_id, "investorName")
		"hire_offer":
			return _find(UIViewModel.hire_offers(state), target_id, "candidateName")
	return ""


static func _find(list: Variant, id: String, key: String) -> String:
	if list is Array:
		for entry: Variant in list:
			if entry is Dictionary and str((entry as Dictionary).get("id", "")) == id:
				return str((entry as Dictionary).get(key, ""))
	return ""
