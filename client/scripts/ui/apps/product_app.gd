class_name ProductApp
extends UIApp
## Product: create SaaS products, tune price and marketing, launch, and fund outsourced development.

const MAX_QUALITY: int = 1000
const DEFAULT_SEGMENTS: Array[String] = ["freelancers", "small_business", "medium_business"]


func _init() -> void:
	super()
	app_id = "product"
	app_title = "Product"
	app_subtitle = "Build, price and launch your software"
	app_icon = "package"


func _build() -> void:
	if not require_company():
		return
	var c: Dictionary = UIViewModel.company(state)
	var products: Array = c.get("products", [])
	if products.is_empty():
		add_child(UIKit.empty_state("package", "No product yet", "Create your first SaaS product below. You and your developers build it day by day, then you launch it to start earning."))
	for p: Variant in products:
		add_child(_product_card(p as Dictionary))
	if not products.is_empty():
		add_child(_outsourcing_card(c))
	var max_products: int = UIViewModel.rule_int(state, "maxProductsPerCompany", UIViewModel.FALLBACK_MAX_PRODUCTS)
	if products.size() < max_products:
		add_child(_new_product_card())
	elif UIViewModel.has_rule(state, "maxProductsPerCompany"):
		add_child(UIKit.label("You run the maximum of %d products. Retire one before creating another." % max_products, "Muted", true))


@warning_ignore("integer_division")
func _product_card(p: Dictionary) -> UIKit.Card:
	var pid: String = str(p.get("id"))
	var live: bool = p.get("status") == "live"
	var card: UIKit.Card = UIKit.card(str(p.get("name", "Product")), "%s per month" % UIKit.money(p.get("priceCents", 0)))
	card.header.add_child(UIKit.pill("Live" if live else "In development", "good" if live else "warn"))
	var split: HBoxContainer = UIKit.hbox(UITheme.S24)
	card.body.add_child(split)
	var left: VBoxContainer = UIKit.vbox(UITheme.S12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.4
	split.add_child(left)
	var quality: int = int(p.get("quality", 0))
	var q_row: HBoxContainer = UIKit.hbox(UITheme.S12)
	q_row.add_child(UIKit.label("Quality", "Muted"))
	q_row.add_child(UIKit.spacer())
	q_row.add_child(UIKit.label("%d / %d" % [quality, MAX_QUALITY], "Num"))
	left.add_child(q_row)
	var marker: float = -1.0 if live else float(Onboarding.LAUNCH_QUALITY) / float(MAX_QUALITY)
	left.add_child(UIKit.bar(quality, MAX_QUALITY, "good" if quality >= Onboarding.LAUNCH_QUALITY else "", marker, 10))
	if not live:
		left.add_child(UIKit.label("The white mark is the launch threshold (%d). You code every day; developers and an agency speed it up." % Onboarding.LAUNCH_QUALITY, "Faint", true))
	var customers: Dictionary = p.get("customers", {})
	var awareness: Dictionary = p.get("awarenessBp", {})
	var rows: Array = []
	for seg: Variant in p.get("segments", []):
		var sid: String = str(seg)
		rows.append([UIViewModel.segment_name(state, sid), UIKit.count(customers.get(sid, 0)), _awareness_cell(int(awareness.get(sid, 0)))])
	left.add_child(UIKit.table([
		{"title": "Segment", "ratio": 1.6}, {"title": "Customers", "ratio": 1.0, "align": "right", "num": true}, {"title": "Awareness", "ratio": 1.6, "align": "right"},
	], rows))
	var right: VBoxContainer = UIKit.vbox(UITheme.S12)
	right.custom_minimum_size.x = 340
	split.add_child(right)
	var price: SpinBox = draft_spin("price_" + pid, _min_price_euros(), _max_price_euros(), int(p.get("priceCents", 0)) / 100)
	right.add_child(_control_row("Price per month", price, "Set price", func() -> void:
		send({"type": "SET_PRODUCT_PRICE", "productId": pid, "priceCents": int(price.value) * 100}, "Price updated")
		clear_draft("price_" + pid), _price_hint()))
	var budget: SpinBox = draft_spin("mkt_" + pid, 0, _max_marketing_euros(), int(p.get("marketingDailyCents", 0)) / 100)
	right.add_child(_control_row("Marketing per day", budget, "Set budget", func() -> void:
		send({"type": "SET_MARKETING_BUDGET", "productId": pid, "dailyBudgetCents": int(budget.value) * 100}, "Marketing budget updated")
		clear_draft("mkt_" + pid), _marketing_hint()))
	if not live:
		var launch: Button = UIKit.button("Launch product", "PrimaryButton", "rocket", func() -> void:
			send({"type": "LAUNCH_PRODUCT", "productId": pid}, "Product launched"))
		launch.disabled = quality < Onboarding.LAUNCH_QUALITY
		launch.tooltip_text = "" if not launch.disabled else "Needs quality %d" % Onboarding.LAUNCH_QUALITY
		right.add_child(launch)
	return card


func _awareness_cell(bp: int) -> Control:
	var row: HBoxContainer = UIKit.hbox(UITheme.S8)
	row.custom_minimum_size.x = 150
	row.add_child(UIKit.bar(bp, 10000, "", -1.0, 6))
	var l: Label = UIKit.label(UIKit.percent_bp(bp), "NumMuted")
	l.custom_minimum_size.x = 64
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(l)
	return row


## Caption above an input with its action button on the same line.
func _control_row(caption: String, input: Control, action_text: String, action: Callable, hint: String = "") -> VBoxContainer:
	var box: VBoxContainer = UIKit.vbox(UITheme.S4)
	box.add_child(UIKit.label(caption, "Caption"))
	var row: HBoxContainer = UIKit.hbox(UITheme.S8)
	row.add_child(input)
	row.add_child(UIKit.button(action_text, "", "", action))
	box.add_child(row)
	if hint != "":
		box.add_child(UIKit.label(hint, "Faint"))
	return box


# Limits come from the server's `rules`; the fallbacks only size the input box.
func _min_price_euros() -> int:
	return maxi(1, ceili(UIViewModel.rule_int(state, "minPriceCents", UIViewModel.FALLBACK_MIN_PRICE_CENTS) / 100.0))


func _max_price_euros() -> int:
	return UIViewModel.rule_int(state, "maxPriceCents", UIViewModel.FALLBACK_MAX_PRICE_CENTS) / 100


func _max_marketing_euros() -> int:
	return UIViewModel.rule_int(state, "maxDailyMarketingCents", UIViewModel.FALLBACK_MAX_MARKETING_CENTS) / 100


func _price_hint() -> String:
	if not (UIViewModel.has_rule(state, "minPriceCents") and UIViewModel.has_rule(state, "maxPriceCents")):
		return ""
	return "Allowed: %s to %s" % [UIKit.money(UIViewModel.rule_int(state, "minPriceCents", 0)), UIKit.money(UIViewModel.rule_int(state, "maxPriceCents", 0))]


func _marketing_hint() -> String:
	if not UIViewModel.has_rule(state, "maxDailyMarketingCents"):
		return ""
	return "Up to %s per day" % UIKit.money(UIViewModel.rule_int(state, "maxDailyMarketingCents", 0))


@warning_ignore("integer_division")
func _outsourcing_card(c: Dictionary) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Outsourced development", "Hire an agency to add development points every day.")
	var cap_cents: int = int(UIViewModel.outsourcing_max(state).cents)
	var budget: SpinBox = draft_spin("outsourced", 0, cap_cents / 100, int(c.get("outsourcedMonthlyCents", 0)) / 100, 100)
	var row: HBoxContainer = UIKit.hbox(UITheme.S12)
	row.add_child(UIKit.field("Agency budget per month", budget))
	var apply: Button = UIKit.button("Set budget", "", "", func() -> void:
		send({"type": "SET_OUTSOURCED_DEV_BUDGET", "monthlyBudgetCents": int(budget.value) * 100}, "Agency budget updated")
		clear_draft("outsourced"))
	apply.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(apply)
	card.body.add_child(row)
	var pricing: String = UIViewModel.outsourcing_pricing_text(state)
	var note: String = "Paid daily from company cash"
	if pricing != "":
		note += ": " + pricing
	if bool(UIViewModel.outsourcing_max(state).known):
		note += ". Maximum budget %s a month" % UIKit.money(cap_cents)
	card.body.add_child(UIKit.label(note + ". Days the company cannot pay are skipped.", "Faint", true))
	return card


func _new_product_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("New SaaS product", "Pick the customer segments you want to serve and a starting price.")
	card.body.add_child(UIKit.field("Product name", draft_edit("new_name", "Product name")))
	var chips: HBoxContainer = UIKit.hbox(UITheme.S8)
	var segment_ids: Array[String] = []
	var segment_chips: Array[Button] = []
	var ids: Array[String] = []
	for seg: Variant in state.get("market", []):
		ids.append(str((seg as Dictionary).get("id")))
	if ids.is_empty():
		ids = DEFAULT_SEGMENTS
	for sid: String in ids:
		var chip: Button = draft_chip("new_seg_" + sid, UIViewModel.segment_name(state, sid), sid == ids[0])
		segment_ids.append(sid)
		segment_chips.append(chip)
		chips.add_child(chip)
	card.body.add_child(UIKit.field("Segments", chips))
	var price: SpinBox = draft_spin("new_price", _min_price_euros(), _max_price_euros(), clampi(19, _min_price_euros(), _max_price_euros()))
	var row: HBoxContainer = UIKit.hbox(UITheme.S12)
	row.add_child(UIKit.field("Price per month", price, _price_hint()))
	var create: Button = UIKit.button("Create product", "PrimaryButton", "plus", func() -> void:
		var chosen: Array[String] = []
		for i: int in range(segment_ids.size()):
			if segment_chips[i].button_pressed:
				chosen.append(segment_ids[i])
		send({"type": "CREATE_PRODUCT", "name": str(_draft.get("new_name", "")), "segments": chosen, "priceCents": int(price.value) * 100}, "Product created")
		clear_draft("new_"))
	create.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(create)
	card.body.add_child(row)
	return card
