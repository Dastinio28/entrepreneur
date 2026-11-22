extends TestCase
## Settings menu: values are clamped, saved and reloaded; the menu builds its controls.

const TMP: String = "user://test_settings.cfg"


func test_settings_round_trip_and_clamp() -> void:
	var s: GameSettings = GameSettings.new()
	s.mouse_sensitivity = 1.0
	s.master_volume = -3.0
	s.fullscreen = true
	assert_eq(s.save_to(TMP), OK, "saved")
	var back: GameSettings = GameSettings.load_from(TMP)
	assert_eq(back.mouse_sensitivity, GameSettings.SENSITIVITY_MAX, "sensitivity clamped")
	assert_eq(back.master_volume, 0.0, "volume clamped")
	assert_true(back.fullscreen, "fullscreen kept")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))


func test_missing_file_gives_defaults() -> void:
	var s: GameSettings = GameSettings.load_from("user://does_not_exist.cfg")
	assert_eq(s.mouse_sensitivity, GameSettings.DEFAULT_SENSITIVITY, "default sensitivity")
	assert_false(s.fullscreen, "windowed by default")


func test_menu_builds_controls() -> void:
	var menu: SettingsMenu = SettingsMenu.new()
	menu.setup(GameSettings.new())
	assert_true(menu.get_child_count() >= 2, "shade and panel")
	menu.free()
