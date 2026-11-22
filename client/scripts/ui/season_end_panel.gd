class_name SeasonEndPanel
extends Control
## Modal over the OS when the season is over: final podium, the player's rank and key numbers.
## Everything comes from `seasonResult` (final rankings, my rank, field size, end day); when the
## server sent no result block the final standings of `rankings.overall` are shown instead.

signal dismissed
signal history_requested

const PODIUM_ORDER: Array[int] = [1, 0, 2] # silver, gold, bronze left to right
const BLOCK_HEIGHTS: Array[int] = [150, 110, 80]

var _card: PanelContainer


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.03, 0.04, 0.06, 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	_card = PanelContainer.new()
	_card.theme_type_variation = "Card"
	_card.custom_minimum_size = Vector2(760, 0)
	center.add_child(_card)
	hide()


func card_node() -> PanelContainer:
	return _card


## The standings to show: the server's final rankings, else the live overall table.
static func standings(state: Dictionary) -> Array:
	var result: Dictionary = UIViewModel.season_result(state)
	var final_rows: Variant = result.get("finalRankings")
	if final_rows is Array and not (final_rows as Array).is_empty():
		return final_rows
	var overall: Variant = state.get("rankings", {}).get("overall", [])
	return overall if overall is Array else []


func show_result(state: Dictionary) -> void:
	for child: Node in _card.get_children():
		_card.remove_child(child)
		child.queue_free()
	var rows: Array = standings(state)
	var result: Dictionary = UIViewModel.season_result(state)
	var col: VBoxContainer = UIKit.vbox(UITheme.S16)
	_card.add_child(col)
	col.add_child(_head(state, result))
	if rows.is_empty():
		col.add_child(UIKit.label("The server sent no final standings for this season.", "Muted", true))
	else:
		col.add_child(_podium(rows))
		var mine: Dictionary = _mine(rows, result)
		if mine.is_empty():
			col.add_child(UIKit.label("You did not found a company this season, so there is no rank to show.", "Muted", true))
		else:
			col.add_child(_my_numbers(mine, rows.size(), result))
	var actions: HBoxContainer = UIKit.hbox(UITheme.S12)
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_child(UIKit.button("Season history", "", "history", func() -> void: history_requested.emit()))
	actions.add_child(UIKit.button("Close", "PrimaryButton", "", func() -> void: dismissed.emit()))
	col.add_child(actions)
	show()
	UIKit.fade_in(self, UITheme.MOTION_SLOW)


func _head(state: Dictionary, result: Dictionary) -> Control:
	var box: VBoxContainer = UIKit.vbox(UITheme.S4)
	box.add_child(UIKit.label("Season complete", "Title"))
	var day: int = int(result.get("endedDay", state.get("endDay", state.get("day", 0))))
	box.add_child(UIKit.label("The season ended on day %d. These are the final standings." % day, "Muted", true))
	return box


func _mine(rows: Array, result: Dictionary) -> Dictionary:
	for r: Variant in rows:
		if r is Dictionary and bool((r as Dictionary).get("isMe", false)):
			return r
	var my_rank: int = int(result.get("myRank", 0))
	if my_rank > 0 and my_rank <= rows.size() and rows[my_rank - 1] is Dictionary:
		return rows[my_rank - 1]
	return {}


func _podium(rows: Array) -> Control:
	var wrap: HBoxContainer = UIKit.hbox(UITheme.S16)
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for place: int in PODIUM_ORDER:
		if place >= rows.size():
			continue
		wrap.add_child(_podium_column(rows[place] as Dictionary, place))
	return wrap


func _podium_column(r: Dictionary, place: int) -> Control:
	var mine: bool = bool(r.get("isMe", false))
	var col: VBoxContainer = UIKit.vbox(UITheme.S4)
	col.custom_minimum_size.x = 200
	col.alignment = BoxContainer.ALIGNMENT_END
	var name_label: Label = UIKit.label(str(r.get("companyName", "")), "Subheading")
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	col.add_child(name_label)
	var founder: Label = UIKit.label(str(r.get("founder", "")) + (" (you)" if mine else ""), "Faint")
	founder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(founder)
	var block: PanelContainer = PanelContainer.new()
	block.theme_type_variation = "BannerInfo" if mine else "TableHead"
	block.custom_minimum_size.y = BLOCK_HEIGHTS[place] if place < BLOCK_HEIGHTS.size() else 60
	var inner: VBoxContainer = UIKit.vbox(0)
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	var rank: Label = UIKit.label("#%d" % (place + 1), "KpiValue")
	rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(rank)
	var score: Label = UIKit.label("%d pts" % int(r.get("score", 0)), "Muted")
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(score)
	block.add_child(inner)
	col.add_child(block)
	return col


func _my_numbers(mine: Dictionary, field: int, result: Dictionary) -> Control:
	var card: UIKit.Card = UIKit.card("Your result", "You finished #%d of %d" % [int(result.get("myRank", mine.get("rank", 0))), int(result.get("competitors", field))])
	var grid: UIKit.ResponsiveGrid = UIKit.responsive_grid(150, 4)
	grid.add_child(UIKit.kpi_card("Score", str(int(mine.get("score", 0))), "trophy"))
	grid.add_child(UIKit.kpi_card("MRR", UIKit.compact(mine.get("mrrCents", 0)), "cash"))
	grid.add_child(UIKit.kpi_card("Valuation", UIKit.compact(mine.get("valuationCents", 0)), "target"))
	grid.add_child(UIKit.kpi_card("Market share", UIKit.percent_bp(mine.get("marketShareBp", 0)), "chart-pie"))
	card.body.add_child(grid)
	return card
