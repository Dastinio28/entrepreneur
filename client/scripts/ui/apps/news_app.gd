class_name NewsApp
extends UIApp
## News: market events that shift demand and costs, and the season's recent headlines.


func _init() -> void:
	super()
	app_id = "news"
	app_title = "News"
	app_subtitle = "Market events and what just happened"
	app_icon = "news"


func _build() -> void:
	add_child(_events_card())
	add_child(_feed_card())


func _events_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Market events", "Active right now. They change demand or costs until they end.")
	var events: Array = state.get("events", [])
	if events.is_empty():
		card.body.add_child(UIKit.label("No active event. The market is calm.", "Muted"))
		return card
	var day: int = int(state.get("day", 0))
	for e: Variant in events:
		var ev: Dictionary = e
		var panel: PanelContainer = PanelContainer.new()
		panel.theme_type_variation = "Inset"
		var row: HBoxContainer = UIKit.hbox(UITheme.S16)
		panel.add_child(row)
		row.add_child(UIKit.icon_chip("bell", "warn", 36))
		var texts: VBoxContainer = UIKit.vbox(UITheme.S4)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_child(UIKit.label(str(ev.get("name", "Event")), "Heading"))
		texts.add_child(UIKit.label(str(ev.get("description", "")), "Muted", true))
		row.add_child(texts)
		var side: VBoxContainer = UIKit.vbox(UITheme.S4)
		var left: int = maxi(0, int(ev.get("endDay", day)) - day)
		side.add_child(UIKit.pill("Ends in %d day%s" % [left, "" if left == 1 else "s"], "warn"))
		var segment: Variant = ev.get("segment")
		if segment != null and str(segment) != "":
			side.add_child(UIKit.pill(UIViewModel.segment_name(state, str(segment))))
		row.add_child(side)
		card.body.add_child(panel)
	return card


func _feed_card() -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("Headlines", "Most recent first")
	var news: Array = state.get("news", [])
	if news.is_empty():
		card.body.add_child(UIKit.label("Nothing to report yet. Headlines appear as companies hire, launch and struggle.", "Muted", true))
		return card
	for n: Variant in news:
		var item: Dictionary = n
		var row: HBoxContainer = UIKit.hbox(UITheme.S12)
		var day_chip: Label = UIKit.label("Day %d" % int(item.get("day", 0)), "Caption")
		day_chip.custom_minimum_size.x = 56
		row.add_child(day_chip)
		row.add_child(UIKit.label(str(item.get("text", "")), "", true))
		card.body.add_child(row)
	return card
