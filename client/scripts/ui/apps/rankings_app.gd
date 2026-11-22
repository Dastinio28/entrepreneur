class_name RankingsApp
extends UIApp
## Rankings: the overall season table, the five category leaders and past seasons.

const CATEGORIES: Array = [
	["highest_growth", "Highest growth", "trending-up", "bp"],
	["highest_profitability", "Highest profitability", "cash", "bp"],
	["largest_market_share", "Largest market share", "chart-pie", "bp"],
	["best_innovation", "Best innovation", "rocket", "points"],
	["best_financial_management", "Best financial management", "report-money", "points"],
]


func _init() -> void:
	super()
	app_id = "rankings"
	app_title = "Rankings"
	app_subtitle = "Where every company stands this season"
	app_icon = "trophy"


func _build() -> void:
	var seat_line: String = UIViewModel.seats_text(state)
	if seat_line != "":
		add_child(_seats_banner(seat_line))
	var rankings: Dictionary = state.get("rankings", {})
	var overall: Array = rankings.get("overall", [])
	if overall.is_empty():
		add_child(UIKit.empty_state("trophy", "No ranking yet", "Rankings appear once companies exist and the first day has been simulated."))
	else:
		add_child(_overall_card(overall))
	var secondary: Dictionary = rankings.get("secondary", {})
	if not secondary.is_empty():
		add_child(_category_grid(secondary))
	var archive: Array = state.get("archive", [])
	if not archive.is_empty():
		add_child(_archive_card(archive))


func _seats_banner(text: String) -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.theme_type_variation = "BannerInfo"
	var row: HBoxContainer = UIKit.hbox(UITheme.S12)
	panel.add_child(row)
	var icon: TextureRect = UIIcons.rect("users", 22, UITheme.tone_color("info"))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var texts: VBoxContainer = UIKit.vbox(2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_child(UIKit.label("Season seats", "Subheading"))
	texts.add_child(UIKit.label(text, "Muted", true))
	row.add_child(texts)
	return panel


func _overall_card(overall: Array) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Season ranking", "Score out of 1,000: founder stake value, profitability, growth, market share, stability and sustainability")
	var rows: Array = []
	var highlight: int = -1
	for i: int in range(overall.size()):
		var r: Dictionary = overall[i]
		if bool(r.get("isMe", false)):
			highlight = i
		var company_cell: HBoxContainer = UIKit.hbox(UITheme.S8)
		company_cell.add_child(UIKit.label(str(r.get("companyName", "")), "Subheading"))
		if bool(r.get("isMe", false)):
			company_cell.add_child(UIKit.pill("You", "info"))
		elif r.get("kind") == "ai":
			company_cell.add_child(UIKit.pill("AI"))
		if r.get("status") == "bankrupt":
			company_cell.add_child(UIKit.pill("Bankrupt", "bad"))
		rows.append(["#%d" % int(r.get("rank", 0)), company_cell, str(r.get("founder", "")), _score_cell(int(r.get("score", 0))),
			UIKit.compact(r.get("mrrCents", 0)), UIKit.compact(r.get("valuationCents", 0)), UIKit.percent_bp(r.get("marketShareBp", 0))])
	card.body.add_child(UIKit.table([
		{"title": "Rank", "ratio": 0.6, "num": true}, {"title": "Company", "ratio": 2.6}, {"title": "Founder", "ratio": 1.6}, {"title": "Score", "ratio": 2.0, "align": "right"},
		{"title": "MRR", "ratio": 1.0, "align": "right", "num": true}, {"title": "Valuation", "ratio": 1.1, "align": "right", "num": true}, {"title": "Share", "ratio": 0.9, "align": "right", "num": true},
	], rows, highlight))
	return card


func _score_cell(score: int) -> Control:
	var row: HBoxContainer = UIKit.hbox(UITheme.S8)
	row.custom_minimum_size.x = 170
	row.add_child(UIKit.bar(score, 1000, "", -1.0, 6))
	var l: Label = UIKit.label(str(score), "Num")
	l.custom_minimum_size.x = 40
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(l)
	return row


func _category_grid(secondary: Dictionary) -> Control:
	var grid: UIKit.ResponsiveGrid = UIKit.responsive_grid(340, 3)
	for cat: Array in CATEGORIES:
		var list: Array = secondary.get(str(cat[0]), [])
		var card: UIKit.Card = UIKit.card()
		var head: HBoxContainer = UIKit.hbox(UITheme.S12)
		head.add_child(UIKit.icon_chip(str(cat[2]), "info", 32))
		head.add_child(UIKit.label(str(cat[1]), "Subheading"))
		card.body.add_child(head)
		if list.is_empty():
			card.body.add_child(UIKit.label("No leader yet.", "Muted"))
		for i: int in range(mini(list.size(), 3)):
			var entry: Dictionary = list[i]
			var shown: Dictionary = _entry_value(entry, str(cat[3]))
			var row: HBoxContainer = UIKit.hbox(UITheme.S8)
			row.add_child(UIKit.label("%d" % (i + 1), "NumMuted"))
			var n: Label = UIKit.label(str(entry.get("companyName", "")), "Subheading" if i == 0 else "")
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			n.clip_text = true
			row.add_child(n)
			var value_label: Label = UIKit.label(str(shown.text), "NumMuted" if bool(shown.muted) else "Num")
			value_label.tooltip_text = str(shown.hint)
			row.add_child(value_label)
			card.body.add_child(row)
		grid.add_child(card)
	return grid


## {text, muted, hint} for a leaderboard value. The server's `display` string (units included)
## wins; a null value is "n/a" (not enough data yet) and shown muted; old views fall back to the number.
func _entry_value(entry: Dictionary, kind: String) -> Dictionary:
	var display: Variant = entry.get("display")
	var value: Variant = entry.get("value")
	var unit: String = str(entry.get("unit", ""))
	var hint: String = ""
	if display is String and display != "":
		var text: String = display
		var missing: bool = value == null or text.to_lower() == "n/a"
		if missing:
			hint = "Not enough data yet"
		elif unit != "":
			hint = unit
		return {"text": text, "muted": missing, "hint": hint}
	if value == null:
		return {"text": "n/a", "muted": true, "hint": "Not enough data yet"}
	return {"text": UIKit.percent_bp(value) if kind == "bp" else UIKit.count(value), "muted": false, "hint": ""}


func _archive_card(archive: Array) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Past seasons", "Final standings of finished seasons")
	for a: Variant in archive:
		var ranks: Array = (a as Dictionary).get("rankings", [])
		if ranks.is_empty():
			continue
		var podium: PackedStringArray = PackedStringArray()
		for i: int in range(mini(3, ranks.size())):
			podium.append("%d. %s" % [i + 1, (ranks[i] as Dictionary).get("companyName", "")])
		card.body.add_child(UIKit.stat_row(str((a as Dictionary).get("seasonId", "Season")), " · ".join(podium)))
	return card
