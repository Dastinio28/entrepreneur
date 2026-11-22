extends TestCase
## Bus layout (Master / Music-Ambience / SFX / UI), volume mapping and the settings that drive it.


func test_layout_declares_the_four_buses_routed_to_master() -> void:
	assert_true(AudioBuses.has_layout(), "all four buses exist")
	assert_eq(AudioServer.get_bus_index(AudioBuses.MASTER), 0, "Master is bus 0")
	for bus_name: StringName in [AudioBuses.AMBIENCE, AudioBuses.SFX, AudioBuses.UI]:
		var index: int = AudioServer.get_bus_index(bus_name)
		assert_true(index > 0, "%s exists" % bus_name)
		assert_eq(AudioServer.get_bus_send(index), AudioBuses.MASTER, "%s sends to Master" % bus_name)


func test_linear_to_db_mapping() -> void:
	assert_eq(AudioBuses.to_db(0.0), AudioBuses.SILENCE_DB, "zero is silence")
	assert_eq(AudioBuses.to_db(-1.0), AudioBuses.SILENCE_DB, "negative is silence")
	assert_true(absf(AudioBuses.to_db(1.0)) < 0.001, "full volume is 0 dB")
	assert_true(absf(AudioBuses.to_db(0.5) + 6.0206) < 0.01, "half volume is about -6 dB")


func test_set_volume_moves_the_bus_and_mutes_at_zero() -> void:
	assert_true(AudioBuses.set_volume(AudioBuses.SFX, 0.5), "set")
	assert_true(absf(AudioBuses.get_volume(AudioBuses.SFX) - 0.5) < 0.001, "reads back")
	AudioBuses.set_volume(AudioBuses.SFX, 0.0)
	assert_eq(AudioBuses.get_volume(AudioBuses.SFX), 0.0, "muted")
	assert_true(AudioServer.is_bus_mute(AudioServer.get_bus_index(AudioBuses.SFX)), "mute flag")
	assert_false(AudioBuses.set_volume(&"Nope", 0.5), "unknown bus refused")
	AudioBuses.set_volume(AudioBuses.SFX, GameSettings.DEFAULT_SFX)


func test_settings_apply_to_every_bus() -> void:
	var s: GameSettings = GameSettings.new()
	s.master_volume = 0.4
	s.sfx_volume = 0.3
	s.ambience_volume = 0.2
	s.ui_volume = 0.1
	s.apply_audio()
	assert_true(absf(AudioBuses.get_volume(AudioBuses.MASTER) - 0.4) < 0.001, "master")
	assert_true(absf(AudioBuses.get_volume(AudioBuses.SFX) - 0.3) < 0.001, "sfx")
	assert_true(absf(AudioBuses.get_volume(AudioBuses.AMBIENCE) - 0.2) < 0.001, "ambience")
	assert_true(absf(AudioBuses.get_volume(AudioBuses.UI) - 0.1) < 0.001, "ui")
	GameSettings.new().apply_audio()
