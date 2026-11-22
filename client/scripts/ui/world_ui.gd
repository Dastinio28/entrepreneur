class_name WorldUi
extends Control
## Every 2D layer over the city, in drawing order: HUD (clock, cash, needs), minimap, chat box,
## toasts, then the modal panels (place, taxi, social panel, interaction wheel) and the sleep / taxi
## fade on top. The world script (main.gd) feeds it and asks `blocks_world_input()` before moving
## the founder or handling E.

var api: ApiClient
var layout: LayoutView
var hud: WorldHud
var minimap: Minimap
var chat: ChatBox
var toasts: ToastHost
var commands: WorldCommands
var place_panel: PlacePanel
var taxi_panel: TaxiPanel
var social_panel: SocialPanel
var wheel: InteractionWheel
var sleep_overlay: SleepOverlay


func _init(client: ApiClient, city: LayoutView) -> void:
	api = client
	layout = city
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud = WorldHud.new()
	add_child(hud)
	minimap = Minimap.new(layout)
	add_child(minimap)
	chat = ChatBox.new()
	add_child(chat)
	toasts = ToastHost.new()
	toasts.theme = UITheme.load_theme()
	add_child(toasts)
	commands = WorldCommands.new(api, toasts)
	place_panel = PlacePanel.new()
	place_panel.setup(api, commands, layout)
	add_child(place_panel)
	taxi_panel = TaxiPanel.new()
	add_child(taxi_panel)
	social_panel = SocialPanel.new()
	add_child(social_panel)
	wheel = InteractionWheel.new()
	wheel.setup(api, commands)
	add_child(wheel)
	sleep_overlay = SleepOverlay.new()
	add_child(sleep_overlay)
	if api != null:
		chat.setup(api)
		social_panel.setup(api, commands)


## True while a panel, the wheel, the chat input or the night overlay owns the keyboard.
func blocks_world_input() -> bool:
	return place_panel.visible or taxi_panel.visible or social_panel.visible or wheel.visible or chat.is_open or sleep_overlay.visible


func any_modal_visible() -> bool:
	return place_panel.visible or taxi_panel.visible or social_panel.visible or wheel.visible


## Applies a new server view to the HUD, the chat filters and the open panels.
func show_state(state: Dictionary) -> void:
	hud.show_state(state)
	var hidden: Array[String] = []
	for key: String in ["blocked", "muted"]:
		for id: Variant in SocialViewModel.social(state).get(key, []):
			hidden.append(str(id))
	chat.hidden_ids = hidden
	chat.contacts = ChatBox.contacts_from(state)


func close_all() -> void:
	place_panel.close_modal()
	taxi_panel.close_modal()
	social_panel.close_modal()
	wheel.close_wheel()
	chat.close_input()
