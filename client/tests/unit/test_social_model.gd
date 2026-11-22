extends TestCase
## Relation tiers, wheel actions, view.social reading and the social commands of the contract.


func test_tier_boundaries_follow_the_contract() -> void:
	var cases: Dictionary = {-100: "enemy", -60: "enemy", -59: "rival", -20: "rival", -19: "neutral", 0: "neutral",
		19: "neutral", 20: "acquaintance", 49: "acquaintance", 50: "friend", 79: "friend", 80: "ally", 100: "ally"}
	for score: int in cases:
		assert_eq(RelationTiers.tier_for_score(score), cases[score], "score %d" % score)


func test_server_tier_wins_over_score() -> void:
	assert_eq(RelationTiers.tier_of({"score": 10, "tier": "friend"}), "friend", "server tier")
	assert_eq(RelationTiers.tier_of({"score": 85, "tier": "bogus"}), "ally", "unknown tier: from score")


func test_tier_colours_are_distinct_for_friends_and_enemies() -> void:
	assert_true(RelationTiers.color("enemy") != RelationTiers.color("friend"), "colours differ")
	assert_eq(RelationTiers.tone("rival"), "warn", "rival amber")
	assert_eq(RelationTiers.label("ally"), "Ally", "label")


func _action(actions: Array[Dictionary], id: String) -> Dictionary:
	for a: Dictionary in actions:
		if a["id"] == id:
			return a
	return {}


func test_wheel_for_a_stranger() -> void:
	var actions: Array[Dictionary] = RelationTiers.actions({}, false, false)
	assert_eq(actions.size(), 12, "twelve slots")
	assert_true(bool(_action(actions, "talk")["enabled"]), "talk")
	assert_false(bool(_action(actions, "friend_request")["enabled"]), "friend request needs 20")
	assert_true(str(_action(actions, "friend_request")["reason"]).contains("20"), "reason given")
	assert_false(bool(_action(actions, "loan")["enabled"]), "loan needs friends")
	assert_false(bool(_action(actions, "poach")["enabled"]), "poach needs rivals")
	assert_true(bool(_action(actions, "declare_rivalry")["enabled"]), "rivalry possible")


func test_wheel_for_friends_and_rivals() -> void:
	var friend: Array[Dictionary] = RelationTiers.actions({"score": 60, "tier": "friend"}, false, false)
	assert_true(bool(_action(friend, "partnership")["enabled"]), "partnership")
	assert_true(bool(_action(friend, "loan")["enabled"]), "loan")
	assert_false(bool(_action(friend, "friend_request")["enabled"]), "already friends")
	var rival: Array[Dictionary] = RelationTiers.actions({"score": -40, "tier": "rival"}, true, false)
	assert_true(bool(_action(rival, "smear")["enabled"]), "smear")
	assert_true(_action(rival, "make_peace").size() > 0, "peace instead of rivalry")
	assert_eq(_action(rival, "block")["label"], "Unblock", "block toggles")
	var asked: Array[Dictionary] = RelationTiers.actions({"score": 25, "incomingRequest": true}, false, false)
	assert_true(_action(asked, "accept_friend").size() > 0, "accept an incoming request")
	var peace: Array[Dictionary] = RelationTiers.actions({"participantId": "x", "score": -50, "peaceProposedBy": "x"}, false, false)
	assert_true(_action(peace, "accept_peace").size() > 0, "accept a peace proposal")


func test_view_social_reading() -> void:
	var s: Dictionary = SocialSampleData.state()
	assert_eq(SocialViewModel.reputation(s), 64, "reputation")
	var rel: Array[Dictionary] = SocialViewModel.relations(s)
	assert_eq(rel[0]["name"], "Ava Stone", "best relation first")
	assert_eq(rel[rel.size() - 1]["tier"], "enemy", "worst last")
	assert_eq(SocialViewModel.incoming_friend_requests(s).size(), 1, "one request")
	assert_eq(SocialViewModel.counterable(s).size(), 2, "two counterable attacks on me")
	assert_eq(SocialViewModel.relation_with(s, SocialSampleData.RIVAL)["tierLabel"], "Rival", "lookup")
	assert_false(SocialViewModel.is_blocked(s, SocialSampleData.FRIEND), "not blocked")
	assert_eq(SocialViewModel.relations({}).size(), 0, "no social block: empty")


func test_proposals_waiting_for_me() -> void:
	var s: Dictionary = SocialSampleData.state()
	var ps: Array[Dictionary] = SocialViewModel.partnerships(s)
	assert_false(SocialViewModel.awaits_my_answer(ps[0], s), "active partnership")
	assert_true(SocialViewModel.awaits_my_answer(ps[1], s), "incoming proposal")
	assert_false(SocialViewModel.awaits_my_answer({"status": "proposed", "proposedById": SocialSampleData.ME}, s), "my own proposal")


func test_feed_lines_newest_first_with_clock() -> void:
	var lines: Array[String] = SocialViewModel.feed_lines(SocialSampleData.state())
	assert_eq(lines.size(), 3, "three lines")
	assert_true(lines[0].begins_with("Day 12 · 07:00"), "newest first: %s" % lines[0])


func test_commands_match_the_contract() -> void:
	assert_eq(SocialViewModel.interact("seat2", "talk"), {"type": "SOCIAL_INTERACT", "targetId": "seat2", "kind": "talk"}, "interact")
	assert_eq(SocialViewModel.respond_friend("seat4", true), {"type": "RESPOND_FRIEND_REQUEST", "fromId": "seat4", "accept": true}, "respond")
	assert_eq(SocialViewModel.propose_partnership("seat2", "referral", 30, 5000), {"type": "PROPOSE_PARTNERSHIP", "targetId": "seat2", "kind": "referral", "days": 30}, "referral has no budget")
	assert_eq(SocialViewModel.propose_partnership("seat2", "co_marketing", 30, 5000)["budgetCents"], 5000, "co-marketing budget")
	assert_eq(SocialViewModel.offer_loan("seat2", 100, 300, 30)["type"], "OFFER_FOUNDER_LOAN", "loan")
	assert_eq(SocialViewModel.price_war("ai_3", "freelancers"), {"type": "DECLARE_PRICE_WAR", "targetId": "ai_3", "segmentId": "freelancers"}, "price war")


func test_counter_commands() -> void:
	var h: Array[Dictionary] = SocialViewModel.counterable(SocialSampleData.state())
	assert_eq(SocialViewModel.counter_command(h[0], 2000), {"type": "PR_RESPONSE", "campaignId": "smear_1", "budgetCents": 2000}, "PR response")
	assert_eq(SocialViewModel.counter_command(h[1], 9000), {"type": "RETENTION_BONUS", "employeeId": "emp_1", "bonusCents": 9000}, "retention bonus")
	assert_eq(SocialViewModel.counter_command({"kind": "poach"}, 1), {}, "no employee id: no counter")
	assert_eq(SocialViewModel.counter_command({"kind": "price_war", "byId": "ai_3"}, 0)["type"], "MAKE_PEACE", "price war answered with peace")
