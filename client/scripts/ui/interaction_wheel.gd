class_name InteractionWheel
extends Control
## E next to another founder (round 4 §3.7): a wheel of twelve actions around a card with their
## name, company, relation tier and score. Actions the tier does not allow stay visible, dimmed,
## with the reason. Talk/compliment/insult/requests go out at once; partnership, loan, poach,
## smear and price war open a short form in the centre. Block and mute are per-account lists.

signal closed

const RADIUS: float = 250.0
const RING_SIZE: Vector2 = Vector2(760, 640)
const BUTTON_SIZE: Vector2 = Vector2(176, 44)
const ICONS: Dictionary = {
	"talk": "message", "compliment": "heart", "insult": "flame", "accept_friend": "check", "friend_request": "user-plus",
	"accept_peace": "shield", "make_peace": "shield", "declare_rivalry": "flame", "partnership": "briefcase", "loan": "coins",
	"poach": "user-plus", "smear": "news", "price_war": "trending-down", "block": "ban", "mute": "volume-off",
}
const OK_TEXT: Dictionary = {"talk": "You talked", "compliment": "Compliment given", "insult": "Insult thrown"}

var api: ApiClient
var commands: WorldCommands
var target: Dictionary = {}
var relation: Dictionary = {}
var _ring: Control
var _center: VBoxContainer
var _info: Label
var _form: VBoxContainer
var _buttons: Dictionary = {} # action id -> Button
var _state: Dictionary = {}


func _init() -> void:
	theme = UITheme.load_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var dim: ColorRect = UIKit.blur_backdrop(Color(0.03, 0.04, 0.06, 0.40))
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			close_wheel())
	add_child(dim)
	var holder: CenterContainer = CenterContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	_ring = Control.new()
	_ring.custom_minimum_size = RING_SIZE
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_ring)
	var card: PanelContainer = PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(300, 0)
	card.position = RING_SIZE * 0.5 - Vector2(150, 120)
	card.resized.connect(func() -> void: card.position = (RING_SIZE * 0.5 - card.size * 0.5).round())
	_ring.add_child(card)
	_center = UIKit.vbox(UITheme.S8)
	card.add_child(_center)


func setup(client: ApiClient, sender: WorldCommands) -> void:
	api = client
	commands = sender


## Opens the wheel for a founder (a presence entry) with the current view.
func open_for(founder: Dictionary, state: Dictionary) -> void:
	target = founder
	_state = state
	relation = SocialViewModel.relation_with(state, target_id())
	_build_center()
	_build_buttons()
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if is_inside_tree():
		UIKit.fade_in(_ring, UITheme.MOTION_FAST)


func target_id() -> String:
	return str(target.get("id", ""))


func close_wheel() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func button(action_id: String) -> Button:
	return _buttons.get(action_id)


func _build_center() -> void:
	for child: Node in _center.get_children():
		_center.remove_child(child)
		child.queue_free()
	var tier: String = RelationTiers.tier_of(relation)
	_center.add_child(UIKit.label(str(target.get("name", "Founder")), "Heading"))
	var company: String = str(target.get("company", relation.get("companyName", "")))
	_center.add_child(UIKit.label(company if company != "" else "No company yet", "Muted"))
	var row: HBoxContainer = UIKit.hbox(UITheme.S8)
	row.add_child(UIKit.pill(RelationTiers.label(tier), RelationTiers.tone(tier)))
	row.add_child(UIKit.label("Relation %+d" % int(relation.get("score", 0)), "Muted"))
	if str(target.get("kind", "")) == "ai":
		row.add_child(UIKit.pill("AI", "info"))
	_center.add_child(row)
	_info = UIKit.label("Pick an action. Esc to close.", "Faint", true)
	_info.custom_minimum_size.x = 260
	_center.add_child(_info)
	_form = UIKit.vbox(UITheme.S8)
	_center.add_child(_form)


func _build_buttons() -> void:
	for b: Button in _buttons.values():
		_ring.remove_child(b)
		b.queue_free()
	_buttons.clear()
	var id: String = target_id()
	var actions: Array[Dictionary] = RelationTiers.actions(relation, SocialViewModel.is_blocked(_state, id), SocialViewModel.is_muted(_state, id))
	for i: int in range(actions.size()):
		var a: Dictionary = actions[i]
		var angle: float = -PI / 2.0 + TAU * i / actions.size()
		var b: Button = UIKit.button(str(a["label"]), "", str(ICONS.get(str(a["id"]), "")))
		b.custom_minimum_size = BUTTON_SIZE
		b.size = BUTTON_SIZE
		b.position = RING_SIZE * 0.5 + Vector2(cos(angle) * RADIUS * 1.18, sin(angle) * RADIUS) - BUTTON_SIZE * 0.5
		b.disabled = not bool(a["enabled"])
		b.tooltip_text = str(a["reason"])
		var action_id: String = str(a["id"])
		var reason: String = str(a["reason"])
		b.mouse_entered.connect(func() -> void:
			if reason != "":
				_info.text = reason)
		b.pressed.connect(func() -> void: choose(action_id))
		_ring.add_child(b)
		_buttons[action_id] = b


## Runs one wheel action (also called by tests).
func choose(action_id: String) -> void:
	var id: String = target_id()
	var name_text: String = str(target.get("name", "them"))
	match action_id:
		"talk", "compliment", "insult":
			_send(SocialViewModel.interact(id, action_id), "%s: %s" % [OK_TEXT[action_id], name_text])
		"friend_request":
			_send(SocialViewModel.friend_request(id), "Friend request sent to %s" % name_text)
		"accept_friend":
			_send(SocialViewModel.respond_friend(id, true), "You and %s are friends" % name_text)
		"declare_rivalry":
			_confirm_form("Declare a rivalry with %s? It is public news, and it unlocks hostile actions on both sides." % name_text, "Declare rivalry", SocialViewModel.declare_rivalry(id), "Rivalry declared")
		"make_peace":
			_send(SocialViewModel.make_peace(id), "Peace proposed to %s" % name_text)
		"accept_peace":
			_send(SocialViewModel.respond_peace(id, true), "Peace made with %s" % name_text)
		"partnership":
			_partnership_form()
		"loan":
			_loan_form()
		"poach":
			_poach_form()
		"smear":
			_budget_form("Smear campaign against %s. It lowers their awareness and reputation for a while; they can answer with PR." % name_text, "Launch smear", func(cents: int) -> Dictionary: return SocialViewModel.smear(id, cents))
		"price_war":
			_price_war_form()
		"block", "mute":
			_toggle_list(action_id)


func _send(command: Dictionary, ok_text: String) -> void:
	if commands != null:
		commands.send(command, ok_text)
	close_wheel()


func _toggle_list(list: String) -> void:
	var id: String = target_id()
	var on: bool = not (SocialViewModel.is_blocked(_state, id) if list == "block" else SocialViewModel.is_muted(_state, id))
	var sent: bool = false
	if api != null:
		sent = api.block(id, on) if list == "block" else api.mute(id, on)
	if commands != null and commands.toasts != null:
		var verb: String = ("Blocked" if on else "Unblocked") if list == "block" else ("Muted" if on else "Unmuted")
		commands.toasts.show_toast("%s %s" % [verb, target.get("name", "")] if sent else "Not connected to the server", "info" if sent else "bad")
	close_wheel()


# ------------------------------------------------------------------ forms
## Replaces the wheel by a form in the centre card (with a Back button to the wheel).
func _clear_form(text: String) -> void:
	for child: Node in _form.get_children():
		_form.remove_child(child)
		child.queue_free()
	_info.text = text
	for b: Button in _buttons.values():
		b.visible = false
	_form.add_child(UIKit.button("Back", "GhostButton", "", func() -> void:
		_build_center()
		for b: Button in _buttons.values():
			b.visible = true))


func _confirm_form(text: String, button_text: String, command: Dictionary, ok_text: String) -> void:
	_clear_form(text)
	_form.add_child(UIKit.button(button_text, "DangerButton", "", func() -> void: _send(command, ok_text)))


func _partnership_form() -> void:
	_clear_form("Propose a partnership. Co-marketing: you both pay half the budget and both gain awareness. Referral: you share new customers in common segments.")
	var kind: OptionButton = OptionButton.new()
	kind.add_item("Co-marketing")
	kind.add_item("Referral")
	_form.add_child(UIKit.field("Kind", kind))
	var days: SpinBox = _number_spin(7, 90, 30, " days")
	_form.add_child(UIKit.field("Duration", days))
	var budget: SpinBox = UIKit.euro_spin(100, 50_000, 2_000, 100)
	_form.add_child(UIKit.field("Budget (co-marketing)", budget))
	var id: String = target_id()
	_form.add_child(UIKit.button("Propose", "PrimaryButton", "", func() -> void:
		var k: String = "co_marketing" if kind.selected == 0 else "referral"
		_send(SocialViewModel.propose_partnership(id, k, int(days.value), int(budget.value) * 100), "Partnership proposed")))


func _loan_form() -> void:
	_clear_form("Lend to their company. Repayments follow the schedule; a default hurts the relation and their reputation.")
	var amount: SpinBox = UIKit.euro_spin(500, 100_000, 5_000, 500)
	_form.add_child(UIKit.field("Amount", amount))
	var rate: SpinBox = _number_spin(0, 20, 4, " % a year")
	_form.add_child(UIKit.field("Interest", rate))
	var term: SpinBox = _number_spin(7, 120, 30, " days")
	_form.add_child(UIKit.field("Term", term))
	var id: String = target_id()
	_form.add_child(UIKit.button("Offer loan", "PrimaryButton", "", func() -> void:
		_send(SocialViewModel.offer_loan(id, int(amount.value) * 100, int(rate.value) * 100, int(term.value)), "Loan offered")))


func _poach_form() -> void:
	var staff: Array = relation.get("employees", []) if relation.get("employees") is Array else []
	if staff.is_empty():
		_clear_form("Their staff list is not public yet, so there is nobody to approach.")
		return
	_clear_form("Offer one of their employees a job. A recruiter fee is charged now; they may answer with a retention bonus.")
	var who: OptionButton = OptionButton.new()
	for e: Variant in staff:
		var emp: Dictionary = e
		who.add_item("%s (%s)" % [emp.get("name", ""), UIKit.nice(emp.get("role", ""))])
	_form.add_child(UIKit.field("Employee", who))
	var salary: SpinBox = UIKit.euro_spin(500, 30_000, int(int((staff[0] as Dictionary).get("salaryCents", 400_000)) * 1.2 / 100), 100)
	_form.add_child(UIKit.field("Monthly salary offered", salary))
	var id: String = target_id()
	_form.add_child(UIKit.button("Poach", "DangerButton", "", func() -> void:
		var emp_id: String = str((staff[who.selected] as Dictionary).get("id", ""))
		_send(SocialViewModel.poach(id, emp_id, int(salary.value) * 100), "Poaching attempt started")))


func _budget_form(text: String, button_text: String, build: Callable) -> void:
	_clear_form(text)
	var budget: SpinBox = UIKit.euro_spin(100, 50_000, 2_000, 100)
	_form.add_child(UIKit.field("Budget", budget))
	_form.add_child(UIKit.button(button_text, "DangerButton", "", func() -> void:
		_send(build.call(int(budget.value) * 100), button_text)))


func _price_war_form() -> void:
	var segments: Array = _state.get("market", []) if _state.get("market") is Array else []
	if segments.is_empty():
		_clear_form("No market segment is known yet.")
		return
	_clear_form("Declare a price war in one segment for 30 days: customers there watch prices much more closely, for both of you. Public.")
	var seg: OptionButton = OptionButton.new()
	for s: Variant in segments:
		seg.add_item(str((s as Dictionary).get("name", (s as Dictionary).get("id", ""))))
	_form.add_child(UIKit.field("Segment", seg))
	var id: String = target_id()
	_form.add_child(UIKit.button("Declare price war", "DangerButton", "", func() -> void:
		_send(SocialViewModel.price_war(id, str((segments[seg.selected] as Dictionary).get("id", ""))), "Price war declared")))


static func _number_spin(min_value: int, max_value: int, value: int, suffix: String) -> SpinBox:
	var sp: SpinBox = SpinBox.new()
	sp.min_value = min_value
	sp.max_value = max_value
	sp.value = value
	sp.suffix = suffix
	sp.custom_minimum_size = Vector2(160, 40)
	return sp


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_wheel()
