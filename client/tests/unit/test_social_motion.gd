extends TestCase
## Presence interpolation, the 10 Hz sender, the chat log and the avatar manager (fixtures).


func test_interpolates_between_samples() -> void:
	var i: AvatarInterpolator = AvatarInterpolator.new()
	i.push(1000, Vector3(0, 0, 0), 0.0)
	i.push(1100, Vector3(1, 0, 0), 90.0)
	var mid: Dictionary = i.sample(1050 + AvatarInterpolator.DELAY_MS)
	assert_true(absf((mid["pos"] as Vector3).x - 0.5) < 0.001, "half way: %s" % mid["pos"])
	assert_true(absf(float(mid["yaw"]) - 45.0) < 0.01, "yaw half way")
	assert_true(absf(i.speed() - 10.0) < 0.001, "1 m in 0.1 s")


func test_extrapolates_briefly_then_holds() -> void:
	var i: AvatarInterpolator = AvatarInterpolator.new()
	i.push(0, Vector3(0, 0, 0), 0.0)
	i.push(100, Vector3(1, 0, 0), 0.0)
	var late: Vector3 = i.sample(100 + AvatarInterpolator.DELAY_MS + 100)["pos"]
	assert_true(absf(late.x - 2.0) < 0.001, "continues for 100 ms: %s" % late)
	var very_late: Vector3 = i.sample(100 + AvatarInterpolator.DELAY_MS + 5000)["pos"]
	assert_true(very_late.x <= 1.0 + 1.0 * AvatarInterpolator.MAX_EXTRAPOLATE_MS / 100.0 + 0.001, "bounded: %s" % very_late)


func test_teleport_snaps_instead_of_sliding() -> void:
	var i: AvatarInterpolator = AvatarInterpolator.new()
	i.push(0, Vector3(0, 0, 0), 0.0)
	i.push(100, Vector3(0.5, 0, 0), 0.0)
	i.push(200, Vector3(150, 0, -100), 0.0) # taxi ride
	assert_eq(i.sample(10_000)["pos"], Vector3(150, 0, -100), "at the new stand")
	assert_eq(i.sample(150)["pos"], Vector3(150, 0, -100), "no path across the city")


func test_sender_limits_to_ten_per_second_and_skips_repeats() -> void:
	var s: PresenceSender = PresenceSender.new()
	var a: Dictionary = {"x": 0.0, "z": 0.0, "yaw": 0.0, "anim": "idle", "at": ""}
	assert_true(s.should_send(0.0, a), "first sample")
	assert_false(s.should_send(0.05, {"x": 1.0, "z": 0.0, "yaw": 0.0, "anim": "walk", "at": ""}), "too soon")
	assert_true(s.should_send(0.11, {"x": 1.0, "z": 0.0, "yaw": 0.0, "anim": "walk", "at": ""}), "changed after 100 ms")
	assert_false(s.should_send(0.25, {"x": 1.01, "z": 0.0, "yaw": 1.0, "anim": "walk", "at": ""}), "nothing changed")
	assert_true(s.should_send(1.2, {"x": 1.01, "z": 0.0, "yaw": 1.0, "anim": "walk", "at": ""}), "keep-alive after a second")
	var sent: int = 0
	for step: int in range(100):
		if s.should_send(2.0 + step * 0.01, {"x": float(step), "z": 0.0, "yaw": 0.0, "anim": "run", "at": ""}):
			sent += 1
	assert_true(sent <= 11, "at most ~10 per second while running (%d)" % sent)


func test_anim_from_state() -> void:
	assert_eq(PresenceSender.anim_for(0.0, false, false), "idle", "idle")
	assert_eq(PresenceSender.anim_for(3.2, false, false), "walk", "walk")
	assert_eq(PresenceSender.anim_for(6.0, false, false), "run", "run")
	assert_eq(PresenceSender.anim_for(0.0, true, false), "sit", "seated")
	assert_eq(PresenceSender.anim_for(0.0, true, true), "sleep", "in bed")


func test_chat_log_drops_muted_and_fades() -> void:
	var chat_log: ChatLog = ChatLog.new()
	assert_true(chat_log.add({"from": "seat2", "from_name": "Ava", "text": "hi", "scope": "local"}, 0.0), "added")
	var hidden: Array[String] = ["seat9"]
	assert_false(chat_log.add({"from": "seat9", "from_name": "Troll", "text": "spam", "scope": "local"}, 0.0, hidden), "muted sender dropped")
	assert_false(chat_log.add({"from": "seat2", "text": ""}, 0.0), "empty dropped")
	assert_eq(chat_log.visible_lines(5.0, false).size(), 1, "visible while fresh")
	assert_eq(chat_log.visible_lines(20.0, false).size(), 0, "gone after 12 s")
	assert_eq(chat_log.visible_lines(20.0, true).size(), 1, "all lines while the box is open")
	assert_eq(ChatLog.line_alpha(chat_log.entries[0], 11.0, false), 0.5, "fading")


func test_chat_private_command() -> void:
	assert_eq(ChatLog.parse_private("/w Ava see you at the plaza"), {"to_name": "Ava", "text": "see you at the plaza"}, "private")
	assert_eq(ChatLog.parse_private("hello all"), {}, "public")
	assert_eq(ChatLog.line_text({"scope": "private", "from_name": "Ava", "text": "hi"}), "[Private] Ava: hi", "private line")


func test_avatars_follow_presence_and_hide_sleepers() -> void:
	var avatars: RemoteAvatars = RemoteAvatars.new()
	avatars.my_id = SocialSampleData.ME
	var me: Dictionary = PresenceProtocol.parse_player(SocialSampleData.presence_entry(SocialSampleData.ME, "Me", 0, 0))
	var ava: Dictionary = PresenceProtocol.parse_player(SocialSampleData.presence_entry(SocialSampleData.FRIEND, "Ava Stone", 2, 1, "Lumen Works"))
	var bo: Dictionary = PresenceProtocol.parse_player(SocialSampleData.presence_entry("seat5", "Bo", 50, 1, "", "human", "sleep", "sleeping"))
	avatars.apply_tiers({SocialSampleData.FRIEND: "friend"})
	avatars.apply_players([me, ava, bo], 1000)
	assert_eq(avatars.avatars.size(), 1, "only Ava is drawn (not me, not the sleeper)")
	var a: RemoteAvatar = avatars.avatar(SocialSampleData.FRIEND)
	assert_eq(a.tier, "friend", "tier applied on creation")
	assert_eq(avatars.founders_near(0, 0, 5).size(), 1, "Ava is near")
	assert_eq(avatars.founders_near(100, 100, 5).size(), 0, "nobody far away")
	avatars.prune(1000 + RemoteAvatars.STALE_MS + 1)
	assert_eq(avatars.avatars.size(), 0, "stale founders removed")
	avatars.free()


func test_plate_text_shows_company_tier_and_ai() -> void:
	assert_eq(RemoteAvatar.plate_text("Ava", "Lumen Works", "friend", false), "Ava\nLumen Works · Friend", "friend")
	assert_eq(RemoteAvatar.plate_text("Soren", "Plumeline", "neutral", true), "Soren\nPlumeline · AI", "neutral AI")
	assert_eq(RemoteAvatar.plate_text("Bo", "", "neutral", false), "Bo", "just the name")
	assert_eq(RemoteAvatar.variant_for("seat2"), RemoteAvatar.variant_for("seat2"), "stable look")
	assert_true(CharacterRig.VARIANTS.has(RemoteAvatar.variant_for("ai_9")), "a shipped variant")
