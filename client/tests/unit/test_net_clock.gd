extends TestCase
## GameClock: 5-minute days, smooth interpolation from the server epoch, night window, labels.

const DAY_MS: int = 300_000
const HOUR_MS: int = 12_500


func test_format_pads_hours_and_minutes() -> void:
	assert_eq(GameClock.format(12, 7.75), "Day 12 · 07:45", "brief example")
	assert_eq(GameClock.format(0, 0.0), "Day 0 · 00:00", "midnight")
	assert_eq(GameClock.format(3, 23.999), "Day 3 · 23:59", "minutes are floored")


func test_night_is_22_to_6() -> void:
	assert_true(GameClock.is_night_hour(22.0), "22:00 is night")
	assert_true(GameClock.is_night_hour(3.5), "03:30 is night")
	assert_false(GameClock.is_night_hour(6.0), "06:00 is day")
	assert_false(GameClock.is_night_hour(21.99), "21:59 is day")


func test_hour_lasts_12_5_seconds_by_default() -> void:
	assert_eq(GameClock.ms_per_hour(DAY_MS), 12_500.0, "5 min / 24")


func test_epoch_drives_a_smooth_clock() -> void:
	var c: GameClock = GameClock.new()
	var started: int = 1_000_000
	var server_now: int = started + 12 * DAY_MS + 7 * HOUR_MS # day 12, 07:00
	assert_true(c.apply({"msPerDay": DAY_MS, "day": 12, "hour": 7, "minute": 0, "startedAtMs": started}, 5_000, server_now), "applied")
	assert_eq(c.server_offset_ms, server_now - 5_000, "offset learned")
	assert_eq(c.label_at(5_000), "Day 12 · 07:00", "at the frame")
	assert_eq(c.label_at(5_000 + HOUR_MS / 2), "Day 12 · 07:30", "half an hour later, between frames")
	assert_eq(c.day_at(5_000), 12, "day")


func test_clock_freezes_one_hour_after_the_last_frame() -> void:
	var c: GameClock = GameClock.new()
	c.apply({"msPerDay": DAY_MS, "day": 2, "hour": 10, "minute": 0}, 0)
	assert_eq(c.label_at(HOUR_MS * 5), "Day 2 · 11:00", "a stalled server does not let the clock run away")


func test_reported_calendar_wins_over_a_wrong_epoch() -> void:
	var c: GameClock = GameClock.new()
	c.apply({"msPerDay": DAY_MS, "day": 5, "hour": 9, "minute": 30, "startedAtMs": 1}, 0, 999_999_999)
	assert_eq(c.label_at(0), "Day 5 · 09:30", "disagreement: the reported time is used")


func test_bad_clock_is_ignored() -> void:
	var c: GameClock = GameClock.new()
	assert_false(c.apply(null, 0), "null")
	assert_false(c.apply({"msPerDay": DAY_MS}, 0), "no day")
	assert_false(c.known, "still unknown")
	assert_eq(c.label_at(0), "", "no label before a clock")


func test_seconds_until_wake_up() -> void:
	assert_eq(GameClock.seconds_until(23.0, 7.0, DAY_MS), 100.0, "8 game hours = 100 s")
	assert_eq(GameClock.seconds_until(6.0, 7.0, DAY_MS), 12.5, "one hour")


func test_api_client_reads_clock_and_you() -> void:
	var client: ApiClient = ApiClient.new()
	client._on_frame({"type": "welcome", "seq": 1, "payload": {"you": {"participantId": "seat3", "homeSlot": 2}}})
	assert_eq(client.participant_id, "seat3", "participant id")
	assert_eq(client.home_slot, 2, "home slot")
	client._on_frame({"type": "tick_update", "seq": 2, "payload": {"tick": 295, "clock": SocialSampleData.clock(12, 7, 45)}})
	assert_true(client.clock.known, "clock from a tick")
	var hour: float = client.clock.hour_of_day(ApiClient._now_ms())
	assert_eq(client.clock.day_at(ApiClient._now_ms()), 12, "day from the tick")
	assert_true(hour >= 7.74 and hour < 8.0, "hour from the tick: %f" % hour)
	client.free()
