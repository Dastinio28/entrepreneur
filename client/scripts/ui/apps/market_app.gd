class_name MarketApp
extends UIApp
## Market: every segment's demand, reference price and the live products competing in it.


func _init() -> void:
	super()
	app_id = "market"
	app_title = "Market"
	app_subtitle = "Segments, prices and your competitors' live products"
	app_icon = "chart-pie"


func _build() -> void:
	var segments: Array = state.get("market", [])
	if segments.is_empty():
		add_child(UIKit.empty_state("chart-pie", "No market data", "The server has not published any segment yet."))
		return
	var mine: String = str(UIViewModel.company(state).get("name", ""))
	for seg: Variant in segments:
		add_child(_segment_card(seg as Dictionary, mine))


@warning_ignore("integer_division")
func _segment_card(seg: Dictionary, mine: String) -> UIKit.Card:
	var potential: int = int(seg.get("potentialCustomers", 0))
	var card: UIKit.Card = UIKit.card(str(seg.get("name", "Segment")), "%s potential customers" % UIKit.count(potential))
	var live: Array = seg.get("products", [])
	var total: int = 0
	for p: Variant in live:
		total += int((p as Dictionary).get("customers", 0))
	var penetration_bp: int = total * 10000 / maxi(potential, 1)
	card.header.add_child(UIKit.pill("%s of the segment served" % UIKit.percent_bp(penetration_bp), "info"))
	var facts: UIKit.ResponsiveGrid = UIKit.responsive_grid(200, 3)
	facts.add_child(_fact("Reference price", UIKit.money(seg.get("referencePriceCents", 0)), "per month"))
	facts.add_child(_fact("Quality expected", str(int(seg.get("qualityExpectation", 0))), "out of 1,000"))
	facts.add_child(_fact("Sales team", UIKit.nice(seg.get("salesRequirement", "none")), "needed to close deals"))
	card.body.add_child(facts)
	if live.is_empty():
		card.body.add_child(UIKit.label("No live product competes here yet. Launch one to be first in this segment.", "Muted", true))
		return card
	var sorted: Array = live.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("customers", 0)) > int(b.get("customers", 0)))
	var reference: int = int(seg.get("referencePriceCents", 0))
	var rows: Array = []
	var highlight: int = -1
	for i: int in range(sorted.size()):
		var p: Dictionary = sorted[i]
		var is_mine: bool = mine != "" and str(p.get("company", "")) == mine
		if is_mine:
			highlight = i
		var name_cell: HBoxContainer = UIKit.hbox(UITheme.S8)
		name_cell.add_child(UIKit.label(str(p.get("name", "")), "Subheading"))
		if is_mine:
			name_cell.add_child(UIKit.pill("You", "info"))
		var customers: int = int(p.get("customers", 0))
		rows.append([name_cell, str(p.get("company", "")), _price_cell(int(p.get("priceCents", 0)), reference), UIKit.count(customers), _share_cell(customers, total)])
	card.body.add_child(UIKit.table([
		{"title": "Product", "ratio": 2.4}, {"title": "Company", "ratio": 2.0}, {"title": "Price per month", "ratio": 1.8, "align": "right"},
		{"title": "Customers", "ratio": 1.0, "align": "right", "num": true}, {"title": "Share of customers", "ratio": 2.0, "align": "right"},
	], rows, highlight))
	return card


func _fact(title: String, value: String, hint: String) -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.theme_type_variation = "Inset"
	var box: VBoxContainer = UIKit.vbox(2)
	panel.add_child(box)
	box.add_child(UIKit.label(title, "Caption"))
	box.add_child(UIKit.label(value, "Heading"))
	box.add_child(UIKit.label(hint, "Faint"))
	return panel


func _price_cell(price: int, reference: int) -> Control:
	var box: VBoxContainer = UIKit.vbox(0)
	var top: Label = UIKit.label(UIKit.money(price), "Num")
	top.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(top)
	var diff: int = price - reference
	if reference > 0 and diff != 0:
		var l: Label = UIKit.tone_label("%s%s vs reference" % ["+" if diff > 0 else "-", UIKit.money(absi(diff))], "muted", "Faint")
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		box.add_child(l)
	return box


@warning_ignore("integer_division")
func _share_cell(customers: int, total: int) -> Control:
	var row: HBoxContainer = UIKit.hbox(UITheme.S8)
	row.custom_minimum_size.x = 160
	row.add_child(UIKit.bar(customers, maxi(total, 1), "", -1.0, 6))
	var share_bp: int = customers * 10000 / maxi(total, 1)
	var l: Label = UIKit.label(UIKit.percent_bp(share_bp), "NumMuted")
	l.custom_minimum_size.x = 64
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(l)
	return row
