class_name LayoutView
extends RefCounted
## Read-only view of the city contract `res://data/city_layout.json` (round 4 §1.2): districts,
## homes, places with the commands they gate, taxi stands and movement limits. The client uses it
## for gates on the computer ("Go to the Career Center (Tech Campus) to hire."), place panels,
## the taxi list, the minimap and the district banner. The 3D city itself is the world track's
## CityBuilder; this file only reads the shared data.

const PATH: String = "res://data/city_layout.json"

## What each gated command does, for the "Go to ..." hints.
const ACTION_TEXT: Dictionary = {
	"HIRE_CANDIDATE": "hire", "MAKE_HIRE_OFFER": "make a hiring offer", "WITHDRAW_HIRE_OFFER": "withdraw a hiring offer",
	"SET_MARKETING_BUDGET": "change the marketing budget", "REQUEST_LOAN": "ask for a bank loan",
	"REQUEST_FINANCING": "pitch investors", "ACCEPT_OFFER": "accept an investor offer", "DECLINE_OFFER": "decline an investor offer",
	"MEET_CLIENTS": "meet clients", "SET_OUTSOURCED_DEV_BUDGET": "change the outsourced development budget",
}

var data: Dictionary = {}
var _gate_place: Dictionary = {} # command type -> place id


static func load_default() -> LayoutView:
	var view: LayoutView = LayoutView.new()
	if FileAccess.file_exists(PATH):
		view.load_text(FileAccess.get_file_as_string(PATH))
	return view


## Parses the layout JSON. Returns false (and stays empty) when it is not a layout.
func load_text(text: String) -> bool:
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary) or not ((parsed as Dictionary).get("places") is Array):
		return false
	data = parsed
	_gate_place.clear()
	for place: Dictionary in places():
		for command: Variant in place.get("gatedCommands", []):
			_gate_place[str(command)] = str(place.get("id", ""))
	return true


func is_loaded() -> bool:
	return not data.is_empty()


func districts() -> Array:
	return data.get("districts", [])


func places() -> Array:
	return data.get("places", [])


func homes() -> Array:
	return data.get("homes", [])


func taxi_stands() -> Array:
	return data.get("taxiStands", [])


func movement(key: String, fallback: float) -> float:
	return float(data.get("movement", {}).get(key, fallback))


func bounds() -> Rect2:
	var b: Dictionary = data.get("bounds", {})
	var min_x: float = float(b.get("minX", -300))
	var min_z: float = float(b.get("minZ", -240))
	return Rect2(min_x, min_z, float(b.get("maxX", 300)) - min_x, float(b.get("maxZ", 160)) - min_z)


func place(place_id: String) -> Dictionary:
	return _find(places(), "id", place_id)


func district(district_id: String) -> Dictionary:
	return _find(districts(), "id", district_id)


func stand(stand_id: String) -> Dictionary:
	return _find(taxi_stands(), "id", stand_id)


func home(slot: int) -> Dictionary:
	for h: Variant in homes():
		if h is Dictionary and int((h as Dictionary).get("slot", -1)) == slot:
			return h
	return {}


func district_name(district_id: String) -> String:
	return str(district(district_id).get("name", ""))


## The district whose rectangle contains the floor point (x, z), or "" (streets between districts).
func district_at(x: float, z: float) -> String:
	for d: Variant in districts():
		var r: Dictionary = (d as Dictionary).get("rect", {})
		if x >= float(r.get("minX", 0)) and x <= float(r.get("maxX", 0)) and z >= float(r.get("minZ", 0)) and z <= float(r.get("maxZ", 0)):
			return str((d as Dictionary).get("id", ""))
	return ""


## The place whose radius contains (x, z) (the nearest when several do), or {}.
func place_at(x: float, z: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for p: Variant in places():
		var pd: Dictionary = p
		var d: float = Vector2(x - float(pd.get("x", 0)), z - float(pd.get("z", 0))).length()
		if d <= float(pd.get("radius", 0)) and d < best_d:
			best = pd
			best_d = d
	return best


## The place where a gated command must be sent, or "" when it can be sent from anywhere.
func gate_place_id(command_type: String) -> String:
	return str(_gate_place.get(command_type, ""))


func is_gated(command_type: String) -> bool:
	return _gate_place.has(command_type)


## "Career Center (Tech Campus)".
func place_title(place_id: String) -> String:
	var p: Dictionary = place(place_id)
	if p.is_empty():
		return ""
	var where: String = district_name(str(p.get("district", "")))
	return "%s (%s)" % [p.get("label", place_id), where] if where != "" else str(p.get("label", place_id))


## "Go to the Career Center (Tech Campus) to hire." for a gated command, or "".
func gate_hint(command_type: String) -> String:
	var place_id: String = gate_place_id(command_type)
	if place_id == "":
		return ""
	var action: String = str(ACTION_TEXT.get(command_type, "do this"))
	return "Go to the %s to %s." % [place_title(place_id), action]


## Every gated command of a list of command types, as one hint per place (no duplicates).
func hints_for(command_types: Array) -> Array[String]:
	var out: Array[String] = []
	for command: Variant in command_types:
		var hint: String = gate_hint(str(command))
		if hint != "" and not out.has(hint):
			out.append(hint)
	return out


## Taxi stands other than `from_id`, each with its district name, for the taxi list.
func other_stands(from_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s: Variant in taxi_stands():
		var sd: Dictionary = s
		if str(sd.get("id", "")) == from_id:
			continue
		out.append({"id": str(sd.get("id", "")), "district": str(sd.get("district", "")), "name": district_name(str(sd.get("district", "")))})
	return out


static func _find(list: Array, key: String, value: String) -> Dictionary:
	for item: Variant in list:
		if item is Dictionary and str((item as Dictionary).get(key, "")) == value:
			return item
	return {}
