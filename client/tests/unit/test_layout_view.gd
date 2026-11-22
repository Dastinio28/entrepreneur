extends TestCase
## LayoutView over the shipped city contract: gates, hints, districts, places and taxis.


func _layout() -> LayoutView:
	return LayoutView.load_default()


func test_layout_loads_with_six_districts() -> void:
	var l: LayoutView = _layout()
	assert_true(l.is_loaded(), "loaded")
	assert_eq(l.districts().size(), 6, "six districts")
	assert_eq(l.homes().size(), 8, "eight homes")
	assert_true(l.taxi_stands().size() >= 6, "taxi stands")


func test_gate_hint_names_the_place() -> void:
	var l: LayoutView = _layout()
	assert_eq(l.gate_hint("HIRE_CANDIDATE"), "Go to the Career Center (Tech Campus) to hire.", "brief example")
	assert_eq(l.gate_place_id("REQUEST_LOAN"), "bank", "loan at the bank")
	assert_eq(l.gate_hint("SET_PRODUCT_PRICE"), "", "not gated")
	assert_false(l.is_gated("CREATE_COMPANY"), "computer command")
	assert_eq(l.hints_for(["ACCEPT_OFFER", "DECLINE_OFFER"]).size(), 2, "one hint per command")


func test_district_and_place_lookup() -> void:
	var l: LayoutView = _layout()
	assert_eq(l.district_at(0, -140), "downtown", "plaza is downtown")
	assert_eq(l.district_at(100, -140), "", "avenue between districts")
	assert_eq(str(l.place_at(-200, -121).get("id", "")), "career_center", "inside the radius")
	assert_true(l.place_at(-180, -121).is_empty(), "outside the radius")
	assert_eq(l.place_title("gym"), "Pulse Gym (Park & Sports)", "title")


func test_other_stands_exclude_the_current_one() -> void:
	var l: LayoutView = _layout()
	var others: Array[Dictionary] = l.other_stands("taxi_downtown")
	assert_eq(others.size(), l.taxi_stands().size() - 1, "all but one")
	for s: Dictionary in others:
		assert_true(s["id"] != "taxi_downtown", "excluded")
		assert_true(str(s["name"]) != "", "district name")


func test_bad_json_is_refused() -> void:
	var l: LayoutView = LayoutView.new()
	assert_false(l.load_text("{\"nope\": 1}"), "not a layout")
	assert_false(l.is_loaded(), "empty")
	assert_eq(l.gate_hint("HIRE_CANDIDATE"), "", "no gate without a layout")
