extends TestCase
## Round 5 UI: ring gauges, password strength, donut / sparkline maths, the welcome page's logic
## (play-mode persistence, form checks, status pill) and the HUD built on rings.

const SCRATCH: String = "user://test_welcome_settings.cfg"


func test_ring_value_is_clamped() -> void:
	assert_eq(RingGauge.clamp_value(150), 100, "above 100")
	assert_eq(RingGauge.clamp_value(-5), -1, "negative means unknown")
	assert_eq(RingGauge.clamp_value(42), 42, "in range")
	var ring: RingGauge = RingGauge.new("bolt", "Energy")
	ring.set_value(250)
	assert_eq(ring.value, 100, "set_value clamps")
	ring.set_value(-20)
	assert_eq(ring.value, -1, "unknown")
	ring.free()


func test_ring_colour_slides_from_green_to_red() -> void:
	assert_eq(RingGauge.color_for(90), RingGauge.GOOD, "healthy is green")
	assert_eq(RingGauge.color_for(5), RingGauge.RED, "critical is red")
	var mid: Color = RingGauge.color_for(45)
	assert_true(mid != RingGauge.GOOD and mid != RingGauge.RED and mid != RingGauge.AMBER, "between green and amber is blended")
	assert_eq(RingGauge.color_for(35), RingGauge.AMBER, "amber at 35")
	assert_true(RingGauge.color_for(-1) != RingGauge.GOOD, "unknown has no health colour")


func test_ring_pulses_only_when_critical() -> void:
	assert_true(RingGauge.is_critical(24), "below 25 pulses")
	assert_false(RingGauge.is_critical(25), "25 is fine")
	assert_false(RingGauge.is_critical(-1), "unknown never pulses")


func test_password_strength_levels() -> void:
	assert_eq(PasswordStrength.score(""), 0, "empty")
	assert_eq(PasswordStrength.score("short"), 1, "too short")
	assert_eq(PasswordStrength.score("password"), 1, "common")
	assert_eq(PasswordStrength.score("abcdefghij"), 2, "long enough, one class")
	assert_eq(PasswordStrength.score("abcdefghijkl"), 3, "12 characters")
	assert_eq(PasswordStrength.score("Abcdefghij1!"), 4, "mixed and long")
	assert_eq(PasswordStrength.label_for(4), "Strong", "label")
	assert_true(PasswordStrength.color_for(1) != PasswordStrength.color_for(4), "colours differ")
	var meter: PasswordStrength.Meter = PasswordStrength.Meter.new()
	meter.update_for("Abcdefghij1!")
	assert_eq(meter.level, 4, "meter follows the score")
	meter.free()


func test_play_mode_persists_in_settings() -> void:
	var s: GameSettings = GameSettings.new()
	assert_eq(WelcomeMode.normalize(s.play_mode), WelcomeMode.default_mode(), "default is online when a public server ships, else this PC")
	s.play_mode = WelcomeMode.JOIN
	s.join_address = "192.168.1.20:7420"
	s.save_to(SCRATCH)
	var back: GameSettings = GameSettings.load_from(SCRATCH)
	assert_eq(back.play_mode, WelcomeMode.JOIN, "mode survives a reload")
	assert_eq(back.join_address, "192.168.1.20:7420", "address survives")
	var bad: GameSettings = GameSettings.new()
	bad.play_mode = "nonsense"
	bad.save_to(SCRATCH)
	assert_eq(GameSettings.load_from(SCRATCH).play_mode, WelcomeMode.default_mode(), "unknown mode falls back")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH))


func test_welcome_mode_addresses() -> void:
	assert_eq(WelcomeMode.address_for(WelcomeMode.LOCAL, "ignored:1"), WelcomeMode.LOCAL_ADDRESS, "local")
	assert_eq(WelcomeMode.address_for(WelcomeMode.HOST, ""), WelcomeMode.LOCAL_ADDRESS, "host talks to this PC")
	assert_eq(WelcomeMode.address_for(WelcomeMode.JOIN, " 10.0.0.5:7420 "), "10.0.0.5:7420", "join trims")
	assert_true(WelcomeMode.needs_local_server(WelcomeMode.HOST), "host runs a server")
	assert_false(WelcomeMode.needs_local_server(WelcomeMode.JOIN), "join does not")
	assert_true(WelcomeMode.wants_lan(WelcomeMode.HOST), "only host opens the LAN")
	assert_false(WelcomeMode.wants_lan(WelcomeMode.LOCAL), "local stays private")
	assert_false(WelcomeMode.is_valid_address(""), "empty is not an address")


func test_welcome_form_checks() -> void:
	var reg: String = BootScreen.FORM_REGISTER
	assert_true(BootScreen.form_problem(reg, "nope", "longenoughpw", "longenoughpw", "Ada") != "", "bad email")
	assert_true(BootScreen.form_problem(reg, "a@b.co", "longenoughpw", "different-pass", "Ada") != "", "passwords differ")
	assert_eq(BootScreen.form_problem(reg, "a@b.co", "longenoughpw", "longenoughpw", "Ada"), "", "valid sign-up")
	assert_eq(BootScreen.form_problem(BootScreen.FORM_SIGN_IN, "a@b.co", "x", "", ""), "", "sign-in only needs a password")
	assert_true(BootScreen.guest_name_problem("A") != "", "guest name too short")
	assert_eq(BootScreen.guest_name_problem("Ada"), "", "guest name ok")


func test_welcome_pill_status() -> void:
	var checking: Array = BootScreen.pill_status(WelcomeMode.LOCAL, "starting", "", false, false, "")
	assert_eq(int(checking[0]), ServerStatusPill.Kind.CHECKING, "starting shows the spinner")
	var ready: Array = BootScreen.pill_status(WelcomeMode.LOCAL, "ready", "", true, true, "")
	assert_eq(int(ready[0]), ServerStatusPill.Kind.READY, "reachable is green")
	var failed: Array = BootScreen.pill_status(WelcomeMode.LOCAL, "failed", "Port 7420 is busy", true, false, "")
	assert_eq(int(failed[0]), ServerStatusPill.Kind.FAILED, "failed is red")
	assert_eq(str(failed[1]), "Port 7420 is busy", "failure message shown")
	var down: Array = BootScreen.pill_status(WelcomeMode.JOIN, "", "", true, false, "10.0.0.5:7420")
	assert_eq(int(down[0]), ServerStatusPill.Kind.FAILED, "unreachable friend is red")


func test_welcome_page_builds_without_a_local_server() -> void:
	var page: BootScreen = BootScreen.new()
	page.settings_path = "user://test_welcome_page.cfg"
	page._ready() # the test runner builds nodes before the tree runs, so start the page by hand
	assert_eq(page.mode, WelcomeMode.default_mode(), "defaults to the online city when one ships, else this PC")
	page.set_mode(WelcomeMode.JOIN)
	assert_eq(GameSettings.load_from(page.settings_path).play_mode, WelcomeMode.JOIN, "the choice is saved")
	page.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_welcome_page.cfg"))


func test_donut_fractions_and_slices() -> void:
	var fr: Array[float] = DonutChart.fractions([1, 1, 2])
	assert_eq(fr[2], 0.5, "half")
	assert_eq(DonutChart.fractions([0, 0])[0], 0.0, "no total, no share")
	var donut: DonutChart = DonutChart.new()
	donut.set_slices([{"label": "a", "value": 3}, {"label": "b", "value": 0}])
	assert_eq(donut.slice_count(), 1, "zero slices are dropped")
	donut.free()


func test_sparkline_normalizes_points() -> void:
	var pts: Array[Vector2] = Sparkline.normalize([10.0, 20.0, 15.0])
	assert_eq(pts[0], Vector2(0.0, 0.0), "lowest value at the bottom")
	assert_eq(pts[1], Vector2(0.5, 1.0), "highest value at the top")
	assert_eq(Sparkline.normalize([5.0])[0].y, 0.5, "single point sits in the middle")
	assert_eq(Sparkline.normalize([]).size(), 0, "nothing in, nothing out")


func test_avatar_and_relation_bar_helpers() -> void:
	assert_eq(AvatarBadge.initial_of("  mira"), "M", "first letter, upper-cased")
	assert_eq(AvatarBadge.initial_of(""), "?", "unknown")
	assert_eq(AvatarBadge.color_for("Mira"), AvatarBadge.color_for("mira"), "stable colour per name")
	assert_eq(RelationBar.clamp_score(250), 100, "clamped high")
	assert_eq(RelationBar.fill_fraction(-50), -0.5, "negative side")


func test_hud_uses_ring_gauges_for_needs() -> void:
	var hud: WorldHud = WorldHud.new()
	hud._ready()
	hud.show_state({"founder": {"energy": 80, "physical": 10, "mental": 55}})
	assert_eq(hud.bar("energy").value, 80, "energy ring")
	assert_true(RingGauge.is_critical(hud.bar("physical").value), "physical is critical")
	assert_true(hud.bar("energy").fill_color() != hud.bar("physical").fill_color(), "colours differ")
	hud.set_clock("Day 3 · 18:00", false, 18.0)
	assert_eq(hud.clock_text(), "Day 3 · 18:00", "clock text")
	assert_eq(DayNightIcon.progress_for(18.0), 0.75, "three quarters of the day")
	hud.free()


func test_modal_pop_in_and_blur_backdrop_exist() -> void:
	var backdrop: ColorRect = UIKit.blur_backdrop()
	assert_true(backdrop.color.a > 0.0, "tinted backdrop")
	backdrop.free()
	var modal: TaxiPanel = TaxiPanel.new()
	modal.open_modal()
	assert_true(modal.visible, "opens")
	modal.close_modal()
	assert_false(modal.visible, "closes at once")
	modal.free()
