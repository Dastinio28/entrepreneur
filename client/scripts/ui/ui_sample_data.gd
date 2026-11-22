class_name UISampleData
extends RefCounted
## Sample participant views (the shape of server/src/networking/view.ts): the UI unit tests and the
## developer preview scene (PREVIEW_FIXTURE=1) share them, so the screenshots show what the tests check.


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
			"secondary": {"highest_growth": [{"companyName": "Skyloom", "value": 10000}], "highest_profitability": [], "largest_market_share": [{"companyName": "Plumeline", "value": 3147}], "best_innovation": [{"companyName": "Skyloom", "value": 648}], "best_financial_management": [{"companyName": "Skyloom", "value": 612.4, "display": "612.4 pts", "unit": "pts"}]},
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




# ------------------------------------------------------------------ contract v2 (round 2)
static func rules() -> Dictionary:
	return {
		"maxProductsPerCompany": 3, "minPriceCents": 100, "maxPriceCents": 200_000, "maxDailyMarketingCents": 500_000,
		"salaryRanges": {
			"developer": {"minCents": 350_000, "maxCents": 900_000},
			"sales_manager": {"minCents": 300_000, "maxCents": 800_000},
			"marketing_specialist": {"minCents": 300_000, "maxCents": 750_000},
		},
		"bankruptcy": {"insolvencyGraceDays": 30, "bankruptcyDays": 60},
		"hiring": {"offerResolutionDays": 3},
		"company": {"incorporationFeeCents": 25_000, "minCapitalCents": 100_000},
		"loans": {"minPrincipalCents": 100_000, "maxPrincipalCents": 20_000_000, "termMonths": [12, 24, 36], "minRateBp": 600, "maxRateBp": 1400},
		"outsourcing": {"maxMonthlyCents": 2_000_000, "tiers": [{"upToMonthlyBudgetCents": 300_000, "centsPerPoint": 3_000}, {"upToMonthlyBudgetCents": null, "centsPerPoint": 4_500}]},
		"seats": {"registrationDays": 14},
	}


static func notifications() -> Array:
	return [
		{"id": "n_9", "day": 250, "kind": "hire_offer_accepted", "severity": "info", "title": "Offer accepted", "body": "Luca Singh joins Northwind Labs as a developer."},
		{"id": "n_8", "day": 250, "kind": "investor_offer", "severity": "info", "title": "New investor offer", "body": "Business Angel offers €25,000 for 30% of the company."},
		{"id": "n_7", "day": 248, "kind": "low_runway", "severity": "warning", "title": "Runway is getting short", "body": "About 2.6 months of cash left at the current burn."},
		{"id": "n_6", "day": 245, "kind": "hire_offer_rejected", "severity": "info", "title": "Offer rejected", "body": "Ines Okafor chose another company that paid more."},
		{"id": "n_5", "day": 240, "kind": "payroll_missed", "severity": "critical", "title": "Payroll could not be paid", "body": "Add cash within 30 days to avoid insolvency."},
		{"id": "n_4", "day": 236, "kind": "event", "severity": "info", "title": "Market event: Budget tightening", "body": "Medium businesses cut software spending until day 262."},
	]


static func hire_offers() -> Array:
	return [
		{"id": "ho_3", "candidateId": "cand_2", "candidateName": "Bruno Horvat", "role": "marketing_specialist", "salaryCents": 560_000, "status": "pending", "createdDay": 249, "resolvesDay": 252},
		{"id": "ho_2", "candidateId": "cand_9", "candidateName": "Luca Singh", "role": "developer", "salaryCents": 500_000, "status": "accepted", "createdDay": 7, "resolvesDay": 10},
		{"id": "ho_1", "candidateId": "cand_8", "candidateName": "Ines Okafor", "role": "developer", "salaryCents": 480_000, "status": "rejected", "createdDay": 243, "resolvesDay": 246},
	]


static func secondary_v2() -> Dictionary:
	return {
		"highest_growth": [{"companyName": "Skyloom", "value": 3420, "display": "+34.2%/yr", "unit": "%/yr"}, {"companyName": "Plumeline", "value": 1810, "display": "+18.1%/yr", "unit": "%/yr"}],
		"highest_profitability": [{"companyName": "Plumeline", "value": 2210, "display": "22.1% margin", "unit": "% margin"}, {"companyName": "Northwind Labs", "value": null, "display": "n/a", "unit": "% margin"}],
		"largest_market_share": [{"companyName": "Plumeline", "value": 3147, "display": "31.47%", "unit": "%"}],
		"best_innovation": [{"companyName": "Skyloom", "value": 648, "display": "648 pts", "unit": "pts"}],
		"best_financial_management": [{"companyName": "Fernlane", "value": 587.9, "display": "587.9 pts", "unit": "pts"}],
	}


static func seasonal_rows() -> Array:
	var names: Array = [["Plumeline", "Soren Nguyen", "ai", 790, 860_000, 41_200_000, 3147], ["Skyloom", "Mira Castellanos", "ai", 702, 640_000, 30_400_000, 2210],
		["Northwind Labs", "Dastan", "human", 640, 520_000, 22_800_000, 1450], ["Fernlane", "Tomas Brandt", "ai", 588, 410_000, 18_900_000, 980],
		["Brightpath", "Aiko Tanaka", "ai", 470, 260_000, 9_400_000, 610], ["Cobalt Desk", "Yusuf Demir", "ai", 395, 180_000, 6_100_000, 420],
		["Harbor & Pine", "Lena Fischer", "ai", 301, 90_000, 2_800_000, 190], ["Tidewell", "Omar Haddad", "ai", 188, 31_000, 900_000, 60]]
	var out: Array = []
	for i: int in range(names.size()):
		var n: Array = names[i]
		out.append({"rank": i + 1, "companyName": n[0], "founder": n[1], "kind": n[2], "status": "active", "score": n[3], "mrrCents": n[4], "valuationCents": n[5], "marketShareBp": n[6], "isMe": n[0] == "Northwind Labs"})
	return out


## `state()` plus every field of the round-2 server contract.
static func state_v2() -> Dictionary:
	var s: Dictionary = state()
	s["rules"] = rules()
	s["seats"] = {"total": 8, "humans": 1, "ai": 7, "open": 0, "registrationEndsDay": 14}
	s["notifications"] = notifications()
	s["company"]["hireOffers"] = hire_offers()
	s["company"]["history"] = history(14)
	s["candidates"] = [
		{"id": "cand_1", "name": "Valentina Dlamini", "role": "sales_manager", "skill": 78, "experienceYears": 8, "askingSalaryCents": 594_000, "competingOffers": 2},
		{"id": "cand_2", "name": "Bruno Horvat", "role": "marketing_specialist", "skill": 73, "experienceYears": 5, "askingSalaryCents": 526_000, "competingOffers": 1},
		{"id": "cand_3", "name": "Priya Raman", "role": "developer", "skill": 91, "experienceYears": 11, "askingSalaryCents": 780_000, "competingOffers": 4},
		{"id": "cand_4", "name": "Jonas Weber", "role": "developer", "skill": 64, "experienceYears": 3, "askingSalaryCents": 430_000, "competingOffers": 0},
	]
	var rankings: Dictionary = s["rankings"]
	rankings["overall"] = seasonal_rows()
	rankings["secondary"] = secondary_v2()
	s["seasonHistory"] = [
		{"seasonId": "season_0", "name": "Season 0", "endedDay": 720, "rank": 3, "competitors": 8, "scorePoints": 612, "mrrCents": 410_000, "valuationCents": 15_600_000, "companyName": "Northwind Labs"},
		{"seasonId": "season_00", "name": "Founders Cup", "endedDay": 720, "rank": 5, "competitors": 8, "scorePoints": 455, "mrrCents": 190_000, "valuationCents": 7_200_000, "companyName": "Kestrel Works"},
	]
	return s


## A season that just finished: status ended plus the result block.
static func ended_state() -> Dictionary:
	var s: Dictionary = state_v2()
	s["status"] = "ended"
	s["day"] = 720
	var rows: Array = seasonal_rows()
	s["seasonResult"] = {"finalRankings": rows, "myRank": 3, "competitors": rows.size(), "endedDay": 720}
	return s
