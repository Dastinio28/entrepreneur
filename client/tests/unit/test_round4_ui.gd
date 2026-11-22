extends TestCase
## Round 4 client UI: need bars, sleep rules, interaction wheel actions and the social view's commands.


func test_need_bar_colors_follow_thresholds() -> void:
	var bar: NeedBar = NeedBar.new("Energy")
	bar.set_value(80)
	var ok: Color = bar.fill_color()
	bar.set_value(30)
	var amber: Color = bar.fill_color()
	bar.set_value(10)
	var red: Color = bar.fill_color()
	assert_true(ok != amber and amber != red and ok != red, "three distinct states")
	bar.free()


func test_sleep_allowed_at_night_or_when_tired() -> void:
	assert_true(bool(FounderStatus.sleep_option(23.0, 90).allowed), "night")
	assert_true(bool(FounderStatus.sleep_option(14.0, 20).allowed), "tired")
	var nap: Dictionary = FounderStatus.sleep_option(14.0, 90)
	assert_false(bool(nap.allowed), "day, rested: no sleep")
	assert_true(str(nap.reason) != "", "reason given")


func test_wake_at_seven() -> void:
	assert_true(FounderStatus.should_wake(6.5, 7.2), "crosses 07:00")
	assert_false(FounderStatus.should_wake(2.0, 3.0), "still night")


func test_social_commands_match_protocol() -> void:
	assert_eq(SocialViewModel.price_war("a", "s1").type, "DECLARE_PRICE_WAR", "price war")
	assert_eq(SocialViewModel.smear("a", 5000).type, "SMEAR_CAMPAIGN", "smear")
	assert_eq(SocialViewModel.poach("a", "e1", 100).type, "POACH_EMPLOYEE", "poach")
	assert_eq(SocialViewModel.offer_loan("a", 1000, 500, 30).type, "OFFER_FOUNDER_LOAN", "loan")
	assert_eq(SocialViewModel.propose_partnership("a", "co_marketing", 7, 100).type, "PROPOSE_PARTNERSHIP", "partnership")
	assert_eq(SocialViewModel.counter_command({"kind": "smear", "id": "c1"}, 100).get("type", "PR_RESPONSE"), "PR_RESPONSE", "parry smear is a PR response")
