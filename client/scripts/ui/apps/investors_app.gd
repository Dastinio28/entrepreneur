class_name InvestorsApp
extends UIApp
## Investors: offers waiting for an answer and the investor types you can pitch.


func _init() -> void:
	super()
	app_id = "investors"
	app_title = "Investors"
	app_subtitle = "Sell equity to fund growth"
	app_icon = "coins"


func _build() -> void:
	if not require_company():
		return
	var c: Dictionary = UIViewModel.company(state)
	var stats: UIKit.ResponsiveGrid = UIKit.responsive_grid(240, 3)
	stats.add_child(UIKit.kpi_card("Your ownership", UIKit.percent_bp(c.get("founderStakeBp", 10000)), "target", "Falls each time you sell equity"))
	stats.add_child(UIKit.kpi_card("Stake value", UIKit.compact(UIViewModel.kpis(state).get("founderStakeValueCents", 0)), "coins", "At the current valuation"))
	stats.add_child(UIKit.kpi_card("Open offers", str(UIViewModel.pending_offers(state)), "bell", "Waiting for your answer"))
	add_child(stats)
	add_child(_offers_card(c))
	add_child(_pitch_card(c))


func _offers_card(c: Dictionary) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Offers", "Investors who came to you. An offer expires if you do not answer.")
	var offers: Array = c.get("offers", [])
	if offers.is_empty():
		card.body.add_child(UIKit.label("No offers right now. Pitch an investor below, or keep growing: good numbers attract interest.", "Muted", true))
		return card
	var day: int = int(state.get("day", 0))
	for o: Variant in offers:
		var offer: Dictionary = o
		var oid: String = str(offer.get("id"))
		var panel: PanelContainer = PanelContainer.new()
		panel.theme_type_variation = "Inset"
		var row: HBoxContainer = UIKit.hbox(UITheme.S16)
		panel.add_child(row)
		var left: VBoxContainer = UIKit.vbox(UITheme.S4)
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left.add_child(UIKit.label(str(offer.get("investorName", "Investor")), "Heading"))
		var days_left: int = maxi(0, int(offer.get("expiresDay", day)) - day)
		left.add_child(UIKit.label("%s for %s of the company, pre-money valuation %s" % [UIKit.money(offer.get("amountCents", 0)), UIKit.percent_bp(offer.get("stakeBp", 0)), UIKit.compact(offer.get("preMoneyCents", 0))], "Muted", true))
		row.add_child(left)
		row.add_child(UIKit.pill("Expires in %d day%s" % [days_left, "" if days_left == 1 else "s"], "warn" if days_left <= 5 else ""))
		row.add_child(UIKit.button("Decline", "GhostButton", "", func() -> void: send({"type": "DECLINE_OFFER", "offerId": oid}, "Offer declined")))
		row.add_child(UIKit.button("Accept", "PrimaryButton", "check", func() -> void: send({"type": "ACCEPT_OFFER", "offerId": oid}, "Offer accepted")))
		card.body.add_child(panel)
	return card


@warning_ignore("integer_division")
func _pitch_card(c: Dictionary) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Pitch an investor", "Each type has its own appetite and ticket size. A pitch can be turned down.")
	var investors: Array = c.get("investors", [])
	if investors.is_empty():
		card.body.add_child(UIKit.label("No investor type is available.", "Muted"))
		return card
	var grid: UIKit.ResponsiveGrid = UIKit.responsive_grid(380, 3)
	for i: Variant in investors:
		var inv: Dictionary = i
		var aid: String = str(inv.get("id"))
		var lo: int = int(inv.get("amountMinCents", 0)) / 100
		var hi: int = int(inv.get("amountMaxCents", 0)) / 100
		var tile: PanelContainer = PanelContainer.new()
		tile.theme_type_variation = "Inset"
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box: VBoxContainer = UIKit.vbox(UITheme.S12)
		tile.add_child(box)
		box.add_child(UIKit.label(str(inv.get("name", "Investor")), "Heading"))
		box.add_child(UIKit.label("Invests %s to %s" % [UIKit.money(inv.get("amountMinCents", 0)), UIKit.money(inv.get("amountMaxCents", 0))], "Muted"))
		var amount: SpinBox = draft_spin("pitch_" + aid, lo, hi, lo, maxi(1, (hi - lo) / 20))
		var row: HBoxContainer = UIKit.hbox(UITheme.S8)
		row.add_child(amount)
		var pitch: Button = UIKit.button("Pitch", "", "rocket", func() -> void:
			send({"type": "REQUEST_FINANCING", "archetypeId": aid, "amountCents": int(amount.value) * 100}, "Pitch sent")
			clear_draft("pitch_" + aid))
		row.add_child(pitch)
		box.add_child(row)
		grid.add_child(tile)
	card.body.add_child(grid)
	return card
