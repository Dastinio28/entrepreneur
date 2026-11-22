class_name PlacePanel
extends WorldModal
## The panel a place of the city opens with E (round 4 §3.7). Places that gate commands show the
## matching app with its live data (Team at the Career Center, Investors at the Investor Hub, the
## loan form at the Bank, Marketing at the agency, the outsourced studio at the Dev Studio), the
## Client Meeting Rooms book client meetings, the co-working space has a "Work here" toggle, and
## the other places (cafés, plaza, gym, park, data center) say what being there does and who is there.

signal work_toggled(on: bool)

## Place kind -> [UIApp script, what to do here].
const APP_PLACES: Dictionary = {
	"recruiting": [preload("res://scripts/ui/apps/team_app.gd"), "Hire developers and salespeople, make and withdraw offers."],
	"investors": [preload("res://scripts/ui/apps/investors_app.gd"), "Pitch investors and answer their offers."],
	"bank": [preload("res://scripts/ui/apps/finance_app.gd"), "Ask for a bank loan. Your accounts are shown for the banker."],
	"marketing_agency": [preload("res://scripts/ui/apps/product_app.gd"), "Set the daily marketing budget of each product."],
	"dev_studio": [preload("res://scripts/ui/apps/product_app.gd"), "Set the monthly budget of the outsourced development studio."],
}
const EFFECTS: Dictionary = {
	"cafe": "A coffee gives a small energy boost while you are here. Talking to founders counts for more in cafés.",
	"plaza": "Founders meet here. Talking counts for more at the plaza.",
	"gym": "Training here restores physical health, hour after hour.",
	"park": "Time in the park restores mental health.",
	"data_center": "Hosting for the city's startups. Nothing to manage here: infrastructure costs are on your Finance app.",
	"coworking": "Work here instead of your home desk: it counts as working time.",
	"client_meeting": "Meet prospects in person.",
}
const MEETING_ENERGY_HOURS: int = 3

var api: ApiClient
var commands: WorldCommands
var layout: LayoutView
var place: Dictionary = {}
var working_here: bool = false
var app: UIApp
var _people: Array[Dictionary] = []


func setup(client: ApiClient, sender: WorldCommands, city: LayoutView) -> void:
	api = client
	commands = sender
	layout = city
	if api != null:
		api.state_updated.connect(func(_s: Dictionary) -> void:
			if visible and app != null:
				app.render(api.state))


## Opens the panel for a place of the layout; `people` are presence entries of founders there.
func open_place(place_data: Dictionary, people: Array[Dictionary] = []) -> void:
	place = place_data
	_people = people
	var kind: String = str(place.get("kind", ""))
	var where: String = layout.district_name(str(place.get("district", ""))) if layout != null else ""
	set_header(_icon_for(kind), str(place.get("label", "Place")), where)
	rebuild()
	open_modal()


func rebuild() -> void:
	clear_body()
	app = null
	var kind: String = str(place.get("kind", ""))
	var state: Dictionary = api.state if api != null else {}
	if APP_PLACES.has(kind):
		body.add_child(UIKit.label(str(APP_PLACES[kind][1]), "Muted", true))
		app = (APP_PLACES[kind][0] as GDScript).new()
		app.command_requested.connect(_send)
		app.navigate.connect(func(target: String) -> void:
			if commands != null and commands.toasts != null:
				commands.toasts.show_toast("Open the %s app on your home computer." % target.capitalize(), "info"))
		body.add_child(app)
		app.render(state, true)
	elif kind == "client_meeting":
		body.add_child(_meeting_card(state))
	elif kind == "coworking":
		body.add_child(_coworking_card())
	else:
		body.add_child(_info_card(kind))
	body.add_child(_people_card())


func _send(command: Dictionary, ok_text: String) -> void:
	if commands != null:
		commands.send(command, ok_text)


func _meeting_card(state: Dictionary) -> Control:
	var c: UIKit.Card = UIKit.card("Meet clients", "%s It costs about %d hours of your energy and boosts your B2B pipeline and sales capacity for today." % [EFFECTS["client_meeting"], MEETING_ENERGY_HOURS])
	var energy: int = FounderStatus.need(state, "energy")
	if energy >= 0:
		c.body.add_child(UIKit.stat_row("Your energy now", "%d / 100" % energy, FounderStatus.bar_tone(energy)))
	if not UIViewModel.has_company(state):
		c.body.add_child(UIKit.label("Found a company first (on your home computer): clients meet companies.", "Muted", true))
		return c
	c.body.add_child(UIKit.button("Meet clients", "PrimaryButton", "users", func() -> void: _send({"type": "MEET_CLIENTS"}, "Client meetings booked for today")))
	return c


func _coworking_card() -> Control:
	var c: UIKit.Card = UIKit.card("Work at %s" % place.get("label", "the co-working space"), EFFECTS["coworking"])
	var toggle: Button = UIKit.button("Stop working here" if working_here else "Work here", "" if working_here else "PrimaryButton", "briefcase")
	toggle.pressed.connect(func() -> void:
		working_here = not working_here
		work_toggled.emit(working_here)
		close_modal())
	c.body.add_child(UIKit.label("You sit at a free desk; walk away (or press E again) to stop.", "Muted", true))
	c.body.add_child(toggle)
	return c


func _info_card(kind: String) -> Control:
	var c: UIKit.Card = UIKit.card("What happens here")
	c.body.add_child(UIKit.label(str(EFFECTS.get(kind, "A place of the city.")), "", true))
	c.body.add_child(UIKit.label("The server counts the time you spend here; your bars on the left show the effect.", "Muted", true))
	return c


func _people_card() -> Control:
	var c: UIKit.Card = UIKit.card("Founders here")
	if _people.is_empty():
		c.body.add_child(UIKit.label("Nobody else is here right now.", "Muted", true))
		return c
	for p: Dictionary in _people:
		var who: String = str(p.get("name", ""))
		if str(p.get("company", "")) != "":
			who += " (%s)" % p["company"]
		c.body.add_child(UIKit.label(who + ("  ·  AI" if str(p.get("kind", "")) == "ai" else ""), "", true))
	c.body.add_child(UIKit.label("Close this panel and press E next to a founder to talk.", "Faint", true))
	return c


static func _icon_for(kind: String) -> String:
	match kind:
		"recruiting":
			return "user-plus"
		"investors":
			return "coins"
		"bank":
			return "cash"
		"marketing_agency":
			return "target"
		"dev_studio":
			return "package"
		"client_meeting":
			return "briefcase"
		"coworking":
			return "building-skyscraper"
		"cafe", "plaza":
			return "users"
	return "info-circle"
