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
	grid.add_child(UIKit.kpi_card("Cash", UIKit.money(cash), "coins", "Burn %s / month" % UIKit.compact(c.get("monthlyBurnCents", 0)), "muted", "bad" if cash < 0 else ""))
	var mrr: int = int(k.get("mrrCents", 0))
	var mrr_delta: Array = _delta_text(mrr, "mrrCents", "Recurring revenue / month")
	grid.add_child(UIKit.kpi_card("MRR", UIKit.money(mrr), "trending-up", str(mrr_delta[0]), str(mrr_delta[1])))
	grid.add_child(UIKit.kpi_card("Customers", UIKit.count(k.get("customers", 0)), "users", "Market share %s" % UIKit.percent_bp(k.get("marketShareBp", 0))))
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
