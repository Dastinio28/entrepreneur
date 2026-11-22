class_name Onboarding
extends RefCounted
## First-steps guide: reads the server view of the player's company and names the one next action
## that moves the business forward. Returns an empty string once the basics are in place.

const LAUNCH_QUALITY: int = 150


static func next_step(company: Variant) -> String:
	if not company is Dictionary:
		return "Step 1 of 5 — Found your company: name it and move part of your €10,000 into it."
	var products: Array = company.get("products", [])
	if products.is_empty():
		return "Step 2 of 5 — Create your first SaaS product in the Product tab: pick its segments and a monthly price."
	var live: Array = products.filter(func(p: Dictionary) -> bool: return p.get("status") == "live")
	if live.is_empty():
		var best: int = 0
		for p: Dictionary in products:
			best = maxi(best, int(p.get("quality", 0)))
		if best < LAUNCH_QUALITY:
			return "Step 3 of 5 — Build the product: you code every day (quality %d / %d). A developer or an agency budget goes faster." % [best, LAUNCH_QUALITY]
		return "Step 3 of 5 — Quality %d reached: launch your product in the Product tab." % best
	var marketing: int = 0
	for p: Dictionary in live:
		marketing += int(p.get("marketingDailyCents", 0))
	if marketing == 0:
		return "Step 4 of 5 — Nobody knows you yet: set a daily marketing budget in the Product tab."
	if (company.get("employees", []) as Array).is_empty():
		return "Step 5 of 5 — Hire your first employee in the Team tab: developers raise quality, sales managers close business deals."
	return ""
