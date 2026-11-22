extends TestCase
## Founder needs view model: bar colours, activity labels, sleep window, wake-up at 07:00.


func test_bar_tone_turns_amber_below_40_and_red_below_20() -> void:
	assert_eq(FounderStatus.bar_tone(100), "good", "full")
	assert_eq(FounderStatus.bar_tone(40), "good", "40 is fine")
	assert_eq(FounderStatus.bar_tone(39), "warn", "39 amber")
	assert_eq(FounderStatus.bar_tone(20), "warn", "20 amber")
	assert_eq(FounderStatus.bar_tone(19), "bad", "19 red")
	assert_eq(FounderStatus.bar_color(10), FounderStatus.BAR_RED, "red colour")
	assert_eq(FounderStatus.bar_color(30), FounderStatus.BAR_AMBER, "amber colour")


func test_needs_are_read_and_clamped() -> void:
	var s: Dictionary = SocialSampleData.state()
	assert_eq(FounderStatus.need(s, "energy"), 72, "energy")
	assert_eq(FounderStatus.need({"founder": {"mental": 140}}, "mental"), 100, "clamped")
	assert_eq(FounderStatus.need({}, "energy"), -1, "unknown")
	assert_eq(FounderStatus.productivity_text(s), "Productivity 85%", "productivity")
	assert_eq(FounderStatus.burnout_text({"founder": {"burnoutUntilDay": 14}}), "Burnout until day 14", "burnout")
	assert_eq(FounderStatus.burnout_text(s), "", "no burnout")


func test_activity_labels() -> void:
	assert_eq(FounderStatus.activity_label("working"), "Working", "working")
	assert_eq(FounderStatus.activity_label("sleeping"), "Sleeping", "sleeping")
	assert_eq(FounderStatus.activity_label(""), "Idle", "empty")


func test_sleep_window_and_tired_founders() -> void:
	assert_true(bool(FounderStatus.sleep_option(21.0, 80)["allowed"]), "21:00")
	assert_true(bool(FounderStatus.sleep_option(8.9, 80)["allowed"]), "08:54")
	var noon: Dictionary = FounderStatus.sleep_option(12.0, 80)
	assert_false(bool(noon["allowed"]), "noon refused")
	assert_eq(noon["label"], "Nap", "nap label")
	assert_true(str(noon["reason"]).contains("21:00 to 09:00"), "reason")
	assert_true(bool(FounderStatus.sleep_option(12.0, 25)["allowed"]), "exhausted at noon")
	assert_false(bool(FounderStatus.sleep_option(12.0, -1)["allowed"]), "unknown energy: hour rule only")


func test_wake_up_at_seven() -> void:
	assert_true(FounderStatus.should_wake(6.9, 7.05), "crossing 07:00")
	assert_false(FounderStatus.should_wake(23.0, 23.5), "still night")
	assert_true(FounderStatus.should_wake(23.5, 7.2), "wrapped past midnight and 07:00")
	assert_false(FounderStatus.should_wake(23.5, 2.0), "wrapped, before 07:00")
	assert_false(FounderStatus.should_wake(8.0, 9.0), "already awake time")
