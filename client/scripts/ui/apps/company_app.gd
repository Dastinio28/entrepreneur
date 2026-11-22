class_name CompanyApp
extends UIApp
## Company: found it, top up its capital, and read the cap table.

const INCORPORATION_FEE_EUROS: int = 250


func _init() -> void:
	super()
	app_id = "company"
	app_title = "Company"
	app_subtitle = "Incorporation, capital and ownership"
	app_icon = "building-skyscraper"


func _build() -> void:
	if not UIViewModel.has_company(state):
		_found_view()
		return
	var c: Dictionary = UIViewModel.company(state)
	if str(c.get("status", "active")) == "bankrupt":
		var banner: PanelContainer = PanelContainer.new()
		banner.theme_type_variation = "BannerBad"
		banner.add_child(UIKit.label("%s is bankrupt. Its products are retired and the season continues without it." % c.get("name", "The company"), "Subheading", true))
		add_child(banner)
	var row: UIKit.ResponsiveGrid = UIKit.responsive_grid(460, 2)
	row.add_child(_profile_card(c))
	row.add_child(_cap_table_card(c))
	add_child(row)
	add_child(_top_up_card())


func _personal_cash() -> int:
	return int(state.get("me", {}).get("personalCashCents", 0))


func _found_view() -> void:
	var tip: String = Onboarding.next_step(null)
	var banner: PanelContainer = PanelContainer.new()
	banner.theme_type_variation = "BannerInfo"
	banner.add_child(UIKit.label(tip, "Subheading", true))
	add_child(banner)
	var card: UIKit.Card = UIKit.card("Found your company", "You start the season with personal cash only. What you contribute becomes the company's share capital.")
	card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	card.custom_minimum_size.x = 520
	var cash: int = _personal_cash()
	card.body.add_child(UIKit.stat_row("Personal cash", UIKit.money(cash)))
	var name_edit: LineEdit = draft_edit("found_name", "Company name")
	card.body.add_child(UIKit.field("Company name", name_edit))
	var max_euros: int = maxi(cash / 100, INCORPORATION_FEE_EUROS + 1)
	var amount: SpinBox = draft_spin("found_amount", INCORPORATION_FEE_EUROS + 1, max_euros, mini(8_000, max_euros))
	card.body.add_child(UIKit.field("Contribution", amount, "€%d of it pays the incorporation fee; the rest is working capital." % INCORPORATION_FEE_EUROS))
	var create: Button = UIKit.button("Create company", "PrimaryButton", "rocket", func() -> void:
		send({"type": "CREATE_COMPANY", "name": name_edit.text, "contributionCents": int(amount.value) * 100}, "Company created")
		clear_draft("found_"))
	card.body.add_child(create)
	add_child(card)


func _profile_card(c: Dictionary) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card(str(c.get("name", "")), "Your company")
	var active: bool = str(c.get("status", "active")) == "active"
	card.header.add_child(UIKit.pill("Active" if active else "Bankrupt", "good" if active else "bad"))
	var balance: Dictionary = c.get("balance", {})
	card.body.add_child(UIKit.stat_row("Company cash", UIKit.money(balance.get("cashCents", 0)), "bad" if int(balance.get("cashCents", 0)) < 0 else ""))
	card.body.add_child(UIKit.stat_row("Share capital", UIKit.money(balance.get("shareCapitalCents", 0))))
	card.body.add_child(UIKit.stat_row("Monthly burn", UIKit.money(c.get("monthlyBurnCents", 0))))
	card.body.add_child(UIKit.stat_row("Your personal cash", UIKit.money(_personal_cash())))
	card.body.add_child(UIKit.stat_row("Products / employees", "%d / %d" % [(c.get("products", []) as Array).size(), (c.get("employees", []) as Array).size()]))
	return card


func _cap_table_card(c: Dictionary) -> UIKit.Card:
	var founder_bp: int = clampi(int(c.get("founderStakeBp", 10000)), 0, 10000)
	var outside_bp: int = 10000 - founder_bp
	var card: UIKit.Card = UIKit.card("Cap table", "Who owns the company")
	var stake: HBoxContainer = UIKit.hbox(2)
	stake.custom_minimum_size.y = 14
	var you: ColorRect = ColorRect.new()
	you.color = UITheme.ACCENT
	you.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	you.size_flags_stretch_ratio = maxf(float(founder_bp), 0.001)
	stake.add_child(you)
	if outside_bp > 0:
		var others: ColorRect = ColorRect.new()
		others.color = UITheme.WARNING
		others.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		others.size_flags_stretch_ratio = float(outside_bp)
		stake.add_child(others)
	card.body.add_child(stake)
	card.body.add_child(_legend_row("You (founder)", UIKit.percent_bp(founder_bp), UITheme.ACCENT))
	card.body.add_child(_legend_row("Outside investors", UIKit.percent_bp(outside_bp), UITheme.WARNING))
	var k: Dictionary = UIViewModel.kpis(state)
	card.body.add_child(UIKit.stat_row("Your stake is worth", UIKit.money(k.get("founderStakeValueCents", 0)), "good"))
	if outside_bp == 0:
		card.body.add_child(UIKit.label("No outside investors yet: you own everything. Selling equity funds growth but dilutes you.", "Faint", true))
	return card


func _legend_row(caption: String, value: String, color: Color) -> HBoxContainer:
	var row: HBoxContainer = UIKit.stat_row(caption, value)
	var dot: ColorRect = ColorRect.new()
	dot.color = color
	dot.custom_minimum_size = Vector2(10, 10)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	row.move_child(dot, 0)
	return row


func _top_up_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Add capital", "Move personal cash into the company as share capital. It does not change ownership.")
	var cash: int = _personal_cash()
	if cash < 100:
		card.body.add_child(UIKit.label("You have no personal cash left to contribute.", "Muted"))
		return card
	var row: HBoxContainer = UIKit.hbox(UITheme.S12)
	var amount: SpinBox = draft_spin("topup_amount", 1, cash / 100, mini(1_000, cash / 100))
	row.add_child(UIKit.field("Amount", amount))
	var button: Button = UIKit.button("Contribute", "PrimaryButton", "plus", func() -> void:
		send({"type": "TOP_UP_CAPITAL", "amountCents": int(amount.value) * 100}, "Capital added")
		clear_draft("topup_"))
	button.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(button)
	card.body.add_child(row)
	card.body.add_child(UIKit.label("Available: %s" % UIKit.money(cash), "Faint"))
	return card
