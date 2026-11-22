class_name DashboardApp
extends UIApp
## Dashboard: KPI cards, monthly charts and alerts, all read from the participant view.

const PURPLE: Color = Color("#A78BFA")


func _init() -> void:
	super()
	app_id = "dashboard"
	app_title = "Dashboard"
	app_subtitle = "How your company is doing right now"
	app_icon = "layout-dashboard"


func _build() -> void:
	if not UIViewModel.has_company(state):
		add_child(UIKit.empty_state("building-skyscraper", "No company yet", "Found your company to start the season: your cash, customers and growth appear here.", "Found a company", func() -> void: go("company")))
		return
	_add_alerts()
	add_child(_kpis())
	add_child(_overview())
	add_child(_charts())
	var bottom: UIKit.ResponsiveGrid = UIKit.responsive_grid(520, 2)
	bottom.add_child(_leaderboard_card())
	bottom.add_child(_news_card())
	add_child(bottom)


func _banner(tone: String, title: String, text: String, target: String) -> PanelContainer:
	var variants: Dictionary = {"good": "BannerGood", "bad": "BannerBad", "warn": "BannerWarn", "info": "BannerInfo"}
	var panel: PanelContainer = PanelContainer.new()
	panel.theme_type_variation = variants.get(tone, "BannerInfo")
	var row: HBoxContainer = UIKit.hbox(UITheme.S12)
	panel.add_child(row)
	var icons: Dictionary = {"good": "circle-check", "bad": "alert-triangle", "warn": "alert-triangle", "info": "info-circle"}
	var icon: TextureRect = UIIcons.rect(icons.get(tone, "info-circle"), 22, UITheme.tone_color(tone))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var texts: VBoxContainer = UIKit.vbox(2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_child(UIKit.label(title, "Subheading"))
	texts.add_child(UIKit.label(text, "Muted", true))
	row.add_child(texts)
	if target != "":
		var go_button: Button = UIKit.button("Open", "", "chevron-right", func() -> void: go(target))
		go_button.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		go_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(go_button)
	return panel


func _add_alerts() -> void:
	for a: Dictionary in UIViewModel.alerts(state):
		add_child(_banner(str(a.tone), str(a.title), str(a.text), str(a.target)))
	var tip: String = Onboarding.next_step(UIViewModel.company(state))
	if tip != "":
		add_child(_banner("info", "Next step", tip, UIViewModel.onboarding_target(tip)))


func _kpis() -> Control:
	var c: Dictionary = UIViewModel.company(state)
	var k: Dictionary = UIViewModel.kpis(state)
	var balance: Dictionary = c.get("balance", {})
	var grid: UIKit.ResponsiveGrid = UIKit.responsive_grid(250, 6)
	var cash: int = int(balance.get("cashCents", 0))
	var cash_delta: Array = _delta_text(cash, "cashCents", "Burn %s / month" % UIKit.compact(c.get("monthlyBurnCents", 0)))
	grid.add_child(UIKit.kpi_card("Cash", UIKit.money(cash), "coins", str(cash_delta[0]), str(cash_delta[1]), "bad" if cash < 0 else "", UIViewModel.series(state, "cashCents"), _arrow(cash_delta)))
	var mrr: int = int(k.get("mrrCents", 0))
	var mrr_delta: Array = _delta_text(mrr, "mrrCents", "Recurring revenue / month")
	grid.add_child(UIKit.kpi_card("MRR", UIKit.money(mrr), "trending-up", str(mrr_delta[0]), str(mrr_delta[1]), "", UIViewModel.series(state, "mrrCents"), _arrow(mrr_delta)))
	grid.add_child(UIKit.kpi_card("Customers", UIKit.count(k.get("customers", 0)), "users", "Market share %s" % UIKit.percent_bp(k.get("marketShareBp", 0)), "muted", "", UIViewModel.series(state, "customers")))
	var runway: float = float(k.get("runwayMonths", 0))
	var runway_tone: String = "bad" if runway < UIViewModel.CRITICAL_RUNWAY_MONTHS else ("warn" if runway < UIViewModel.LOW_RUNWAY_MONTHS else "good")
	grid.add_child(UIKit.kpi_card("Runway", UIViewModel.runway_text(runway), "clock", "Net burn after revenue", "muted", runway_tone))
	var stake_value: int = int(k.get("founderStakeValueCents", 0))
	grid.add_child(UIKit.kpi_card("Valuation", UIKit.compact(k.get("valuationCents", 0)), "target", "Your stake %s = %s" % [UIKit.percent_bp(c.get("founderStakeBp", 10000)), UIKit.compact(stake_value)]))
	var rank: Dictionary = UIViewModel.my_rank(state)
	if rank.is_empty():
		grid.add_child(UIKit.kpi_card("Rank", "-", "trophy", "Rankings update daily"))
	else:
		grid.add_child(UIKit.kpi_card("Rank", "#%d" % int(rank.rank), "trophy", "of %d companies · score %d" % [int(rank.total), int(rank.score)], "muted", "good" if int(rank.rank) == 1 else ""))
	return grid


## "good" / "bad" arrow for a `_delta_text` result, "" when there is no change to show.
func _arrow(delta: Array) -> String:
	var tone: String = str(delta[1])
	return tone if tone == "good" or tone == "bad" else ""


## [text, tone] describing the change since the last monthly close.
func _delta_text(current: int, history_key: String, fallback: String) -> Array:
	var d: Variant = UIViewModel.delta_since_close(state, current, history_key)
	if d == null:
		return [fallback, "muted"]
	var amount: int = int(d)
	if amount == 0:
		return ["No change since last close", "muted"]
	return [("%s%s since last close" % ["+" if amount > 0 else "", UIKit.money(amount)]), "good" if amount > 0 else "bad"]


func _charts() -> Control:
	var grid: UIKit.ResponsiveGrid = UIKit.responsive_grid(420, 3)
	grid.add_child(_chart_card("Monthly recurring revenue", "mrrCents", UITheme.ACCENT, UIKit.compact, true))
	grid.add_child(_chart_card("Cash", "cashCents", UITheme.PROFIT, UIKit.compact, true))
	grid.add_child(_chart_card("Customers", "customers", PURPLE, UIKit.count, false))
	return grid


func _chart_card(title: String, key: String, color: Color, fmt: Callable, money: bool) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card(title, "At each monthly close")
	var values: Array = UIViewModel.series(state, key)
	if not values.is_empty():
		var last: int = int(values[values.size() - 1])
		card.header.add_child(UIKit.pill(UIKit.money(last) if money else UIKit.count(last), "info"))
	var chart: LineChart = LineChart.new()
	chart.line_color = color
	chart.formatter = fmt
	chart.custom_minimum_size.y = 220
	chart.empty_text = "The first point appears at the month-end close (day 30)"
	chart.animate_reveal = animate_in
	chart.set_data(values, UIViewModel.month_labels(state))
	card.body.add_child(chart)
	return card


func _leaderboard_card() -> UIKit.Card:
	var seat_line: String = UIViewModel.seats_text(state)
	var card: UIKit.Card = UIKit.card("Leaderboard", seat_line if seat_line != "" else "Top of the season ranking")
	card.header.add_child(UIKit.button("Rankings", "GhostButton", "chevron-right", func() -> void: go("rankings")))
	var overall: Array = state.get("rankings", {}).get("overall", [])
	if overall.is_empty():
		card.body.add_child(UIKit.label("Rankings appear once the first day has been simulated.", "Muted", true))
		return card
	var rows: Array = []
	var highlight: int = -1
	for i: int in range(mini(overall.size(), 5)):
		var r: Dictionary = overall[i]
		if bool(r.get("isMe", false)):
			highlight = i
		rows.append(["#%d" % int(r.get("rank", 0)), str(r.get("companyName", "")) + (" (you)" if bool(r.get("isMe", false)) else ""), str(int(r.get("score", 0))), UIKit.compact(r.get("valuationCents", 0))])
	card.body.add_child(UIKit.table([
		{"title": "Rank", "ratio": 0.7, "num": true}, {"title": "Company", "ratio": 3.0}, {"title": "Score", "ratio": 1.0, "align": "right", "num": true}, {"title": "Valuation", "ratio": 1.4, "align": "right", "num": true},
	], rows, highlight))
	return card


func _news_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Latest news", "What just happened in the market")
	card.header.add_child(UIKit.button("News", "GhostButton", "chevron-right", func() -> void: go("news")))
	var news: Array = state.get("news", [])
	if news.is_empty():
		card.body.add_child(UIKit.label("Nothing to report yet.", "Muted"))
		return card
	for i: int in range(mini(news.size(), 5)):
		var item: Dictionary = news[i]
		var row: HBoxContainer = UIKit.hbox(UITheme.S12)
		var day: Label = UIKit.label("Day %d" % int(item.get("day", 0)), "Caption")
		day.custom_minimum_size.x = 56
		row.add_child(day)
		row.add_child(UIKit.label(str(item.get("text", "")), "", true))
		card.body.add_child(row)
	return card


# ------------------------------------------------------------------ overview row
func _overview() -> Control:
	var grid: UIKit.ResponsiveGrid = UIKit.responsive_grid(360, 3)
	grid.add_child(_health_card())
	grid.add_child(_costs_card())
	grid.add_child(_relations_card())
	return grid


func _health_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Founder health", "Energy, body and mind decide how well you work")
	if not FounderStatus.has_founder(state):
		card.body.add_child(UIKit.label("Your founder's needs appear once you are in the city.", "Muted", true))
		return card
	var rings: HBoxContainer = UIKit.hbox(UITheme.S24)
	rings.alignment = BoxContainer.ALIGNMENT_CENTER
	for entry: Array in [["energy", "bolt", "Energy"], ["physical", "heart", "Physical"], ["mental", "bulb", "Mental"]]:
		var col: VBoxContainer = UIKit.vbox(2)
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		var ring: RingGauge = RingGauge.new(str(entry[1]), str(entry[2]), 78.0)
		ring.set_value(FounderStatus.need(state, str(entry[0])))
		col.add_child(ring)
		var caption: Label = UIKit.label(str(entry[2]), "Caption")
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(caption)
		rings.add_child(col)
	card.body.add_child(rings)
	var productivity: String = FounderStatus.productivity_text(state)
	if productivity != "":
		card.body.add_child(UIKit.pill(productivity, "info"))
	return card


## Month-to-date costs as a donut (cost of revenue, operating expenses, interest, tax).
func _costs_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Where the money goes", "Costs so far this month")
	var month: Dictionary = UIViewModel.company(state).get("monthToDate", {})
	var slices: Array = []
	var total: int = 0
	for entry: Array in [["Cost of revenue", "costOfRevenueCents", UITheme.ACCENT], ["Operating expenses", "operatingExpensesCents", PURPLE], ["Interest", "interestExpenseCents", UITheme.WARNING], ["Income tax", "incomeTaxCents", UITheme.LOSS]]:
		var cents: int = int(month.get(str(entry[1]), 0))
		if cents > 0:
			slices.append({"label": str(entry[0]), "value": cents, "color": entry[2]})
			total += cents
	if slices.is_empty():
		card.body.add_child(UIKit.label("No costs booked this month yet.", "Muted", true))
		return card
	var row: HBoxContainer = UIKit.hbox(UITheme.S16)
	var donut: DonutChart = DonutChart.new()
	donut.center_value = UIKit.compact(total)
	donut.center_title = "this month"
	donut.set_slices(slices)
	row.add_child(donut)
	var legend: VBoxContainer = donut.legend(func(v: float) -> String: return UIKit.compact(int(v)))
	legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(legend)
	card.body.add_child(row)
	return card


## Best friends and sharpest rivals with a -100..+100 bar (the Social app has the full list).
func _relations_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Relationships", "Closest friends and fiercest rivals")
	card.header.add_child(UIKit.button("Social", "GhostButton", "chevron-right", func() -> void: go("social")))
	var rel: Array[Dictionary] = SocialViewModel.relations(state)
	if rel.is_empty():
		card.body.add_child(UIKit.label("You have not met anyone yet. Press E next to a founder in the city.", "Muted", true))
		return card
	var picks: Array[Dictionary] = []
	for r: Dictionary in rel:
		if int(r["score"]) > 0 and picks.size() < 3:
			picks.append(r)
	var low: Array[Dictionary] = rel.duplicate()
	low.reverse()
	for r: Dictionary in low:
		if int(r["score"]) < 0 and picks.size() < 5 and not picks.has(r):
			picks.append(r)
	if picks.is_empty():
		picks.append(rel[0])
	for r: Dictionary in picks:
		var row: HBoxContainer = UIKit.hbox(UITheme.S12)
		row.add_child(AvatarBadge.new(str(r.get("name", "")), 34))
		var who: VBoxContainer = UIKit.vbox(0)
		who.custom_minimum_size.x = 110
		who.add_child(UIKit.label(str(r.get("name", "")), "Subheading"))
		who.add_child(UIKit.label(str(r.get("tierLabel", "")), "Caption"))
		row.add_child(who)
		row.add_child(RelationBar.new(int(r["score"])))
		var score: Label = UIKit.tone_label("%+d" % int(r["score"]), "good" if int(r["score"]) >= 20 else ("bad" if int(r["score"]) <= -20 else ""))
		score.custom_minimum_size.x = 40
		score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(score)
		card.body.add_child(row)
	return card
