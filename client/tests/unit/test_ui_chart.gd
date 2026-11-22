extends TestCase
## LineChart: axis maths and data handling (drawing itself is checked through screenshots).


func test_nice_range_rounds_to_round_steps() -> void:
	var r: Dictionary = LineChart.nice_range(0.0, 87.0, 4)
	assert_eq(float(r.min), 0.0, "min")
	assert_eq(float(r.step), 25.0, "step")
	assert_eq(float(r.max), 100.0, "max covers the data")
	var neg: Dictionary = LineChart.nice_range(-1300.0, 400.0, 4)
	assert_true(float(neg.min) <= -1300.0 and float(neg.max) >= 400.0, "range covers negative data")
	assert_eq(fmod(float(neg.max) - float(neg.min), float(neg.step)), 0.0, "bounds are multiples of the step")


func test_nice_range_handles_flat_and_tiny_data() -> void:
	var flat: Dictionary = LineChart.nice_range(5.0, 5.0, 4)
	assert_true(float(flat.max) > float(flat.min), "flat data still gets a span")
	var small: Dictionary = LineChart.nice_range(0.0, 3.0, 4)
	assert_true(float(small.step) > 0.0, "positive step")
	assert_true(float(small.max) >= 3.0, "covers 3")


func test_set_data_accepts_empty_single_and_long_series() -> void:
	var chart: LineChart = LineChart.new()
	chart.set_data([])
	assert_eq(chart.value_count(), 0, "empty")
	chart.set_data([5], ["Month 1"])
	assert_eq(chart.value_count(), 1, "single point")
	var many: Array = []
	for i: int in range(240):
		many.append(i * 1000)
	chart.set_data(many)
	assert_eq(chart.value_count(), 240, "long series")
	chart.free()


func test_formatter_is_used_for_axis_text() -> void:
	var chart: LineChart = LineChart.new()
	chart.formatter = UIKit.compact
	assert_eq(chart._format(125_000.0), "€1.2k", "compact money axis")
	chart.formatter = Callable()
	assert_eq(chart._format(1234567.0), "1,234,567", "default integer grouping")
	chart.free()
