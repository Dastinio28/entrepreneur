class_name TaxiPanel
extends WorldModal
## E at a taxi stand: the other stands of the city, one button each. Choosing one emits
## `travel_requested`; the world fades out, sends `travel` and fades back in when the server
## answers with the new position (free, about 2 seconds).

signal travel_requested(stand_id: String)

var layout: LayoutView
var from_stand: String = ""


func _init() -> void:
	super(Vector2(560, 520))
	set_body_height(380)


func open_stand(stand_id: String, city: LayoutView, online: bool) -> void:
	layout = city
	from_stand = stand_id
	var here: String = layout.district_name(str(layout.stand(stand_id).get("district", "")))
	set_header("rocket", "Taxi", "From %s. Free, about two seconds." % here if here != "" else "Free, about two seconds.")
	clear_body()
	if not online:
		body.add_child(UIKit.label("Taxis need the server: you are not connected.", "Muted", true))
	for s: Dictionary in layout.other_stands(stand_id):
		var target: String = str(s["id"])
		var b: Button = UIKit.button(str(s["name"]), "PrimaryButton" if online else "", "chevron-right", func() -> void: _choose(target))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = not online
		body.add_child(b)
	open_modal()


func destinations() -> Array[String]:
	var out: Array[String] = []
	for child: Node in body.get_children():
		if child is Button:
			out.append((child as Button).text)
	return out


func _choose(stand_id: String) -> void:
	close_modal()
	travel_requested.emit(stand_id)
