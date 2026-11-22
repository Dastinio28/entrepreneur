extends TestCase
## AudioManager: every sound file exists and loads, unknown names are refused, the procedural
## ambience loops are looping streams, and buttons get wired automatically.

const MANAGER: String = "res://scripts/audio/audio_manager.gd"


func _manager() -> Node:
	# Not added to the tree: the runner starts before the tree is live, so _ready is called by hand.
	var script: GDScript = load(MANAGER)
	var m: Node = script.new()
	m._ready()
	return m


func _release(m: Node) -> void:
	m.finish_synthesis()
	m.free()


func test_every_declared_sound_file_loads() -> void:
	var script: GDScript = load(MANAGER)
	for sound_name: String in script.UI_SOUNDS:
		var path: String = script.UI_DIR + str(script.UI_SOUNDS[sound_name][0])
		assert_true(load(path) is AudioStream, "ui sound %s loads" % sound_name)
	for surface: String in [AudioZones.WOOD, AudioZones.CONCRETE]:
		for i: int in range(script.STEP_VARIANTS):
			var path: String = "%sfootstep_%s_%03d.ogg" % [script.STEP_DIR, surface, i]
			assert_true(load(path) is AudioStream, "footstep %s %d loads" % [surface, i])


func test_play_ui_and_play_footstep() -> void:
	var m: Node = _manager()
	# Streams resolve for every known name; playback itself needs a live tree, which the runner lacks.
	assert_true(m._ui_stream("click") is AudioStream, "click resolves")
	assert_true(m._ui_stream("confirm") is AudioStream, "confirm resolves")
	assert_false(m.play_ui("no-such-sound"), "unknown sound refused")
	assert_true(m._step_stream(AudioZones.WOOD, 2) is AudioStream, "wood step resolves")
	assert_true(m._step_stream(AudioZones.CONCRETE, 4) is AudioStream, "concrete step resolves")
	assert_false(m.play_footstep("lava", 3.2), "unknown surface refused")
	_release(m)


func test_players_are_routed_to_the_right_buses() -> void:
	var m: Node = _manager()
	var buses: Dictionary = {}
	for child: Node in m.get_children():
		if child is AudioStreamPlayer:
			buses[child.bus] = int(buses.get(child.bus, 0)) + 1
	assert_true(buses.has(AudioBuses.UI) and buses.has(AudioBuses.SFX), "ui and sfx players")
	assert_eq(int(buses.get(AudioBuses.AMBIENCE, 0)), 2, "two ambience players")
	_release(m)


func test_buttons_are_wired_when_they_enter_the_tree() -> void:
	var m: Node = _manager()
	var button: Button = Button.new()
	m._on_node_added(button) # what the SceneTree.node_added hook calls for every new node
	assert_true(button.pressed.get_connections().size() > 0, "pressed is wired")
	assert_true(button.mouse_entered.get_connections().size() > 0, "hover is wired")
	var slider: HSlider = HSlider.new()
	m._on_node_added(slider)
	assert_true(slider.drag_ended.get_connections().size() > 0, "slider release is wired")
	button.free()
	slider.free()
	_release(m)


func test_office_loop_is_a_looping_quiet_stream() -> void:
	_check_loop(AmbienceSynth.office_loop())


func test_street_loop_is_a_looping_stream() -> void:
	_check_loop(AmbienceSynth.street_loop())


func test_loops_are_deterministic() -> void:
	assert_eq(AmbienceSynth.office_loop().data, AmbienceSynth.office_loop().data, "same samples every time")


func _check_loop(stream: AudioStreamWAV) -> void:
	var samples: int = int(AmbienceSynth.MIX_RATE * AmbienceSynth.LOOP_SECONDS)
	assert_eq(stream.data.size(), samples * 2, "16-bit mono length")
	assert_eq(stream.loop_mode, AudioStreamWAV.LOOP_FORWARD, "loops")
	assert_eq(stream.loop_end, samples, "loop covers the whole buffer")
	var peak: int = 0
	var energy: float = 0.0
	for i: int in range(0, samples, 7):
		var v: int = stream.data.decode_s16(i * 2)
		peak = maxi(peak, absi(v))
		energy += float(v) * float(v)
	assert_true(peak > 500, "audible, peak %d" % peak)
	assert_true(peak <= 16500, "headroom kept, peak %d" % peak)
	assert_true(energy > 0.0, "not silent")
	# The seam: the jump from the last sample back to the first stays within the signal's own motion.
	var last: int = stream.data.decode_s16((samples - 1) * 2)
	var first: int = stream.data.decode_s16(0)
	assert_true(absi(last - first) < peak / 2 + 100, "loop seam is smooth (jump %d, peak %d)" % [absi(last - first), peak])
