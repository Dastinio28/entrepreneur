extends TestCase
## Onboarding guide: one next step per stage of a new company, silent once the basics are done.


func test_steps_follow_the_company_lifecycle() -> void:
	assert_true(Onboarding.next_step(null).begins_with("Step 1"), "no company")
	var company: Dictionary = {"products": [], "employees": []}
	assert_true(Onboarding.next_step(company).begins_with("Step 2"), "no product")
	company.products = [{"status": "in_development", "quality": 40, "marketingDailyCents": 0}]
	assert_true(Onboarding.next_step(company).contains("40 / 150"), "building")
	company.products[0].quality = 160
	assert_true(Onboarding.next_step(company).contains("launch"), "ready to launch")
	company.products[0].status = "live"
	assert_true(Onboarding.next_step(company).begins_with("Step 4"), "no marketing")
	company.products[0].marketingDailyCents = 5000
	assert_true(Onboarding.next_step(company).begins_with("Step 5"), "no team")
	company.employees = [{"id": "e1"}]
	assert_eq(Onboarding.next_step(company), "", "basics done")
