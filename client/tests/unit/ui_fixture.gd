class_name UIFixture
extends RefCounted
## Sample participant views (the shape of server/src/networking/view.ts) for the UI tests.


static func history(months: int) -> Array:
	var out: Array = []
	for m: int in range(1, months + 1):
		out.append({"month": m, "mrrCents": m * 10_000, "revenueCents": m * 9_000, "operatingProfitCents": m * 1_000 - 5_000,
			"cashCents": 1_000_000 - m * 40_000, "customers": m * 3, "churnedCustomers": 0, "payrollPaidOnTime": true})
	return out


static func company() -> Dictionary:
	return {
		"id": "company_1", "name": "Northwind Labs", "status": "active",
		"kpis": {"mrrCents": 80_000, "customers": 24, "valuationCents": 5_000_000, "runwayMonths": 8.5, "marketShareBp": 410, "founderStakeBp": 7000, "founderStakeValueCents": 3_500_000},
		"monthlyBurnCents": 110_000,
		"balance": {"cashCents": 900_000, "receivablesCents": 17_400, "payablesCents": 5_000, "accruedPayrollCents": 0, "shareCapitalCents": 1_000_000},
		"monthToDate": {"revenueCents": 100_000, "costOfRevenueCents": 7_000, "grossProfitCents": 93_000, "operatingExpensesCents": 38_000, "operatingProfitCents": 55_000, "interestExpenseCents": 0, "incomeTaxCents": 0, "netIncomeCents": 55_000},
		"sinceFounding": {"revenueCents": 275_000, "costOfRevenueCents": 20_000, "grossProfitCents": 255_000, "operatingExpensesCents": 764_000, "operatingProfitCents": -509_000, "interestExpenseCents": 0, "incomeTaxCents": 0, "netIncomeCents": -509_000},
		"payrollOverdueSinceDay": null,
		"founderStakeBp": 7000,
		"offers": [{"id": "offer_1", "archetypeId": "business_angel", "investorName": "Business Angel", "amountCents": 2_500_000, "preMoneyCents": 5_700_000, "stakeBp": 3000, "expiresDay": 264}],
		"loans": [{"id": "loan_1", "principalCents": 500_000, "outstandingCents": 400_000, "annualRateBp": 800, "termMonths": 24, "monthsPaid": 5}],
		"outsourcedMonthlyCents": 60_000,
		"investors": [{"id": "business_angel", "name": "Business Angel", "amountMinCents": 2_500_000, "amountMaxCents": 15_000_000}],
		"products": [
			{"id": "product_1", "name": "Beacon CRM", "status": "live", "priceCents": 2900, "quality": 467, "segments": ["freelancers", "small_business"], "marketingDailyCents": 1500, "awarenessBp": {"freelancers": 853, "small_business": 799}, "customers": {"freelancers": 22, "small_business": 17}},
			{"id": "product_2", "name": "Beacon Mail", "status": "in_development", "priceCents": 1900, "quality": 180, "segments": ["freelancers"], "marketingDailyCents": 0, "awarenessBp": {"freelancers": 0}, "customers": {"freelancers": 0}},
		],
		"employees": [{"id": "emp_1", "name": "Luca Singh", "role": "developer", "skill": 80, "experienceYears": 8, "salaryCents": 500_000, "motivation": 72, "hiredDay": 10, "productivityBp": 9100}],
		"history": history(6),
	}


static func state() -> Dictionary:
	return {
		"seasonId": "season_1", "day": 250, "endDay": 720, "status": "running",
		"me": {"id": "seat1", "name": "Dastan", "personalCashCents": 120_000},
		"company": company(),
		"market": [
			{"id": "freelancers", "name": "Freelancers", "referencePriceCents": 1900, "potentialCustomers": 124_884, "qualityExpectation": 482, "salesRequirement": "none",
				"products": [{"name": "Plumeline Solo", "company": "Plumeline", "priceCents": 1600, "customers": 543}, {"name": "Beacon CRM", "company": "Northwind Labs", "priceCents": 2900, "customers": 22}]},
			{"id": "small_business", "name": "Small businesses", "referencePriceCents": 7900, "potentialCustomers": 30_801, "qualityExpectation": 624, "salesRequirement": "helps", "products": []},
		],
		"candidates": [
			{"id": "cand_1", "name": "Valentina Dlamini", "role": "sales_manager", "skill": 78, "experienceYears": 8, "askingSalaryCents": 594_000},
			{"id": "cand_2", "name": "Bruno Horvat", "role": "marketing_specialist", "skill": 73, "experienceYears": 5, "askingSalaryCents": 526_000},
		],
		"rankings": {
			"overall": [
				{"rank": 1, "companyName": "Plumeline", "founder": "Soren Nguyen", "kind": "ai", "status": "active", "score": 790, "mrrCents": 860_000, "valuationCents": 41_200_000, "marketShareBp": 3147, "isMe": false},
				{"rank": 2, "companyName": "Northwind Labs", "founder": "Dastan", "kind": "human", "status": "active", "score": 287, "mrrCents": 80_000, "valuationCents": 5_000_000, "marketShareBp": 410, "isMe": true},
			],
			"secondary": {"highest_growth": [{"companyName": "Skyloom", "value": 10000}], "highest_profitability": [], "largest_market_share": [{"companyName": "Plumeline", "value": 3147}], "best_innovation": [{"companyName": "Skyloom", "value": 648}], "best_financial_management": [{"companyName": "Skyloom", "value": 1680}]},
		},
		"events": [{"name": "Budget tightening", "description": "Customers cut what they can.", "segment": "medium_business", "endDay": 262}],
		"news": [{"day": 236, "text": "Demand surge is over."}, {"day": 230, "text": "Remote work boom is over."}],
		"archive": [{"seasonId": "season_0", "rankings": [{"companyName": "Plumeline"}, {"companyName": "Fernlane"}]}],
	}


## A state before the player founded a company.
static func state_without_company() -> Dictionary:
	var s: Dictionary = state()
	s["company"] = null
	s["rankings"] = {"overall": [], "secondary": {}}
	return s


# ------------------------------------------------------------------ tree helpers
static func find_buttons(node: Node, text: String) -> Array[Button]:
	var out: Array[Button] = []
	_collect(node, text, out)
	return out


static func _collect(node: Node, text: String, out: Array[Button]) -> void:
	if node is Button and (node as Button).text == text:
		out.append(node as Button)
	for child: Node in node.get_children():
		_collect(child, text, out)


static func all_text(node: Node) -> String:
	var parts: PackedStringArray = PackedStringArray()
	_texts(node, parts)
	return "\n".join(parts)


static func _texts(node: Node, parts: PackedStringArray) -> void:
	if node is Label:
		parts.append((node as Label).text)
	elif node is Button:
		parts.append((node as Button).text)
	for child: Node in node.get_children():
		_texts(child, parts)


static func find_spins(node: Node) -> Array[SpinBox]:
	var out: Array[SpinBox] = []
	_spins(node, out)
	return out


static func _spins(node: Node, out: Array[SpinBox]) -> void:
	if node is SpinBox:
		out.append(node as SpinBox)
	for child: Node in node.get_children():
		_spins(child, out)
