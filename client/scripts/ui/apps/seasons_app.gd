class_name SeasonsApp
extends UIApp
## Seasons: this player's finished seasons (`seasonHistory`), newest first, and a way back to the
## result of the season that just ended.


func _init() -> void:
	super()
	app_id = "seasons"
	app_title = "Seasons"
	app_subtitle = "Your results from every finished season"
	app_icon = "history"


func _build() -> void:
	if UIViewModel.season_ended(state):
		add_child(_ended_banner())
	var history: Array = UIViewModel.season_history(state).duplicate()
	if history.is_empty():
		add_child(UIKit.empty_state("history", "No finished seasons yet",
			"When a season ends, your final rank, MRR and valuation are saved here so you can compare seasons."))
		return
	history.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("endedDay", 0)) > int(b.get("endedDay", 0)))
	add_child(_summary(history))
	add_child(_table_card(history))


func _ended_banner() -> Control:
	var banner: PanelContainer = PanelContainer.new()
	banner.theme_type_variation = "BannerInfo"
	var row: HBoxContainer = UIKit.hbox(UITheme.S12)
	row.add_child(UIKit.icon_chip("trophy", "info", 34))
	var text: Label = UIKit.label("The current season is over. See the final podium and your rank.", "Subheading", true)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	row.add_child(UIKit.button("Show result", "PrimaryButton", "", func() -> void: go("season_result")))
	banner.add_child(row)
	return banner


func _summary(history: Array) -> Control:
	var best_rank: int = 1 << 30
	var best_valuation: int = 0
	for h: Variant in history:
		var s: Dictionary = h
		best_rank = mini(best_rank, int(s.get("rank", best_rank)))
		best_valuation = maxi(best_valuation, int(s.get("valuationCents", 0)))
	var grid: UIKit.ResponsiveGrid = UIKit.responsive_grid(240, 3)
	grid.add_child(UIKit.kpi_card("Seasons played", str(history.size()), "history", "Finished seasons"))
	grid.add_child(UIKit.kpi_card("Best rank", "#%d" % best_rank, "trophy", "Across all seasons"))
	grid.add_child(UIKit.kpi_card("Best valuation", UIKit.compact(best_valuation), "target", "At the end of a season"))
	return grid


func _table_card(history: Array) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("History", "One row per finished season")
	var rows: Array = []
	for h: Variant in history:
		var s: Dictionary = h
		rows.append([str(s.get("name", s.get("seasonId", "Season"))), "Day %d" % int(s.get("endedDay", 0)), str(s.get("companyName", "")),
			"#%d of %d" % [int(s.get("rank", 0)), int(s.get("competitors", 0))], str(int(s.get("scorePoints", 0))),
			UIKit.compact(s.get("mrrCents", 0)), UIKit.compact(s.get("valuationCents", 0))])
	card.body.add_child(UIKit.table([
		{"title": "Season", "ratio": 2.0}, {"title": "Ended", "ratio": 1.0, "num": true}, {"title": "Company", "ratio": 2.0},
		{"title": "Rank", "ratio": 1.2, "num": true}, {"title": "Score", "ratio": 0.9, "align": "right", "num": true},
		{"title": "MRR", "ratio": 1.0, "align": "right", "num": true}, {"title": "Valuation", "ratio": 1.1, "align": "right", "num": true},
	], rows))
	return card
