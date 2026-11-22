extends TestCase
## Volume and appearance settings: persistence, migration of the original master volume, clamping,
## and the settings menu wiring.

const TMP: String = "user://test_settings_audio.cfg"


func _menu() -> SettingsMenu:
	# The runner starts before the tree is live, so Range does not emit by itself: tests emit the
	# signals the controls would.
	var menu: SettingsMenu = SettingsMenu.new()
	menu.save_path = TMP
	menu.setup(GameSettings.new())
	(Engine.get_main_loop() as SceneTree).root.add_child(menu)
	return menu


func _drop(menu: SettingsMenu) -> void:
	menu.get_parent().remove_child(menu)
	menu.free()
	_cleanup()


func _cleanup() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))


func test_new_settings_round_trip() -> void:
	var s: GameSettings = GameSettings.new()
	s.master_volume = 0.55
	s.sfx_volume = 0.35
	s.ambience_volume = 0.25
	s.ui_volume = 0.15
	s.appearance = "female-b"
	assert_eq(s.save_to(TMP), OK, "saved")
	var back: GameSettings = GameSettings.load_from(TMP)
	assert_true(absf(back.master_volume - 0.55) < 0.0001, "master")
	assert_true(absf(back.sfx_volume - 0.35) < 0.0001, "sfx")
	assert_true(absf(back.ambience_volume - 0.25) < 0.0001, "ambience")
	assert_true(absf(back.ui_volume - 0.15) < 0.0001, "ui")
	assert_eq(back.appearance, "female-b", "appearance")
	_cleanup()


func test_old_single_volume_file_migrates() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("audio", "master_volume", 0.3)
	cfg.set_value("controls", "mouse_sensitivity", 0.002)
	cfg.save(TMP)
	var s: GameSettings = GameSettings.load_from(TMP)
	assert_true(absf(s.master_volume - 0.3) < 0.0001, "old volume becomes the Master level")
	assert_eq(s.sfx_volume, GameSettings.DEFAULT_SFX, "new volumes take defaults")
	assert_eq(s.ambience_volume, GameSettings.DEFAULT_AMBIENCE, "ambience default")
	assert_eq(s.ui_volume, GameSettings.DEFAULT_UI, "ui default")
	assert_eq(s.appearance, GameSettings.DEFAULT_APPEARANCE, "appearance default")
	_cleanup()


func test_out_of_range_values_are_clamped_and_unknown_look_falls_back() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("audio", "sfx_volume", 4.0)
	cfg.set_value("audio", "ambience_volume", -2.0)
	cfg.set_value("player", "appearance", "robot-z")
	cfg.save(TMP)
	var s: GameSettings = GameSettings.load_from(TMP)
	assert_eq(s.sfx_volume, 1.0, "sfx clamped")
	assert_eq(s.ambience_volume, 0.0, "ambience clamped")
	assert_eq(s.appearance, GameSettings.DEFAULT_APPEARANCE, "unknown look replaced")
	_cleanup()


func test_menu_has_a_slider_per_bus_and_a_chip_per_look() -> void:
	var menu: SettingsMenu = _menu()
	assert_eq(menu.sliders.size(), 4, "four volume sliders")
	for property: String in ["master_volume", "sfx_volume", "ambience_volume", "ui_volume"]:
		assert_true(menu.sliders.has(property), "slider for %s" % property)
	assert_eq(menu.appearance_chips.size(), CharacterRig.VARIANTS.size(), "one chip per founder look")
	_drop(menu)


func test_moving_a_slider_applies_to_the_bus_and_saves() -> void:
	var menu: SettingsMenu = _menu()
	(menu.sliders["sfx_volume"] as HSlider).value_changed.emit(0.2)
	assert_true(absf(AudioBuses.get_volume(AudioBuses.SFX) - 0.2) < 0.001, "SFX bus follows the slider")
	assert_true(absf(GameSettings.load_from(TMP).sfx_volume - 0.2) < 0.0001, "persisted")
	(menu.sliders["ambience_volume"] as HSlider).value_changed.emit(0.0)
	assert_eq(AudioBuses.get_volume(AudioBuses.AMBIENCE), 0.0, "ambience muted at zero")
	GameSettings.new().apply_audio()
	_drop(menu)


func test_picking_a_look_saves_it_and_signals_once() -> void:
	var menu: SettingsMenu = _menu()
	var picked: Array[String] = []
	menu.appearance_changed.connect(func(v: String) -> void: picked.append(v))
	(menu.appearance_chips["female-c"] as Button).toggled.emit(true)
	assert_eq(picked, ["female-c"], "signal carries the variant")
	assert_eq(GameSettings.load_from(TMP).appearance, "female-c", "persisted")
	assert_eq(menu.settings.appearance, "female-c", "settings updated")
	_drop(menu)
