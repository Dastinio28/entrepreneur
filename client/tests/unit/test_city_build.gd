extends TestCase
## The district city builds from the layout contract and exposes its hooks.


func test_city_builds_with_places_stands_and_home() -> void:
	var root: Node3D = Node3D.new()
	var world: WorldBuilder = WorldBuilder.new(root)
	world.build_city("low")
	var city: CityBuilder = world.city
	var layout: Dictionary = city.layout
	assert_true(city.buildings_placed > 0, "city has buildings")
	assert_eq(city.place_nodes.size(), layout.get("places", []).size(), "every place has an anchor")
	assert_eq(city.taxi_stand_nodes.size(), layout.get("taxiStands", []).size(), "every taxi stand has an anchor")
	assert_true(city.day_night != null, "day/night cycle exists")
	var home: OfficeBuilder = city.build_home_interior(0)
	assert_true(home != null and home.bed_meshes.size() > 0, "home has a bed")
	assert_true(home.bed_position != Vector3.ZERO, "bed sleep spot is set")
	root.free()
