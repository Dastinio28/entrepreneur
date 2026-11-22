extends TestCase
## Round 3 audio: footsteps locked to the animation phase, positional steps for other walkers,
## normalised mix offsets and ambience trims.


func test_footfall_fires_when_the_cycle_crosses_half_or_zero() -> void:
	assert_true(FootstepLogic.footfall_crossed(0.45, 0.55), "crossing phase 0.5")
	assert_true(FootstepLogic.footfall_crossed(0.95, 0.05), "crossing the wrap at 0.0")
	assert_false(FootstepLogic.footfall_crossed(0.10, 0.20), "mid-stride")
	assert_false(FootstepLogic.footfall_crossed(0.60, 0.70), "mid-stride, second half")


func test_two_footfalls_per_cycle() -> void:
	var phase: float = 0.0
	var count: int = 0
	for i: int in range(200): # 2 cycles at 1% per step
		var next: float = fmod(phase + 0.01, 1.0)
		if FootstepLogic.footfall_crossed(phase, next):
			count += 1
		phase = next
	assert_eq(count, 4, "two feet per cycle over two cycles")


func test_emitter_without_animation_uses_the_clip_cadence() -> void:
	var emitter: FootstepEmitter = FootstepEmitter.new()
	assert_true(emitter.rig == null, "no rig by default")
	var fired: int = 0
	for i: int in range(120):
		if emitter.update(1.0 / 60.0, CharacterRig.WALK_SPEED, true, Vector3.ZERO):
			fired += 1
	assert_true(fired >= 5 and fired <= 7, "fallback cadence, got %d" % fired)
	emitter.free()


func test_rig_outside_the_tree_has_no_phase() -> void:
	var rig: CharacterRig = CharacterRig.new("male-d")
	assert_eq(rig.locomotion_phase(), -1.0, "no phase before the tree runs")
	rig.free()


func test_locomotion_blend_is_synchronised() -> void:
	var graph: AnimationNodeStateMachine = CharacterRig._build_graph()
	var loco: AnimationNodeBlendSpace1D = graph.get_node("locomotion")
	assert_true(loco.sync, "walk and sprint share one phase")


func test_footstep_loudness_offsets_stay_within_three_decibels() -> void:
	var walk: float = FootstepLogic.step_volume_db(CharacterRig.WALK_SPEED)
	var run: float = FootstepLogic.step_volume_db(CharacterRig.RUN_SPEED)
	assert_true(walk < run, "running is louder")
	assert_true(absf(walk) <= 3.0 and absf(run) <= 3.0, "offsets %f / %f against the normalised files" % [walk, run])


func test_positional_steps_refuse_unknown_surfaces_and_a_missing_tree() -> void:
	var script: GDScript = load("res://scripts/audio/audio_manager.gd")
	var m: Node = script.new()
	m._ready()
	assert_eq(m._step_players_3d.size(), script.STEP_3D_POOL, "capped voice pool")
	assert_false(m.play_footstep_at("lava", Vector3.ZERO), "unknown surface")
	assert_false(m.play_footstep_at(AudioZones.WOOD, Vector3.ZERO), "not in a tree: nothing plays")
	for p: AudioStreamPlayer3D in m._step_players_3d:
		assert_eq(p.bus, AudioBuses.SFX, "3D steps use the SFX bus")
		assert_eq(p.max_distance, script.STEP_3D_MAX_DISTANCE, "audible range is bounded")
	m.finish_synthesis()
	m.free()


func test_ui_mix_offsets_are_small() -> void:
	var script: GDScript = load("res://scripts/audio/audio_manager.gd")
	for sound_name: String in script.UI_SOUNDS:
		var offset: float = float(script.UI_SOUNDS[sound_name][1])
		assert_true(offset <= 0.0 and offset >= -10.0, "%s offset %f" % [sound_name, offset])


func test_pedestrians_get_a_positional_emitter() -> void:
	var person: Pedestrian = Pedestrian.new()
	person.setup("male-e", Vector3.ZERO, Vector3(5.0, 0.0, 0.0), 1.5)
	assert_true(person.footsteps != null and person.footsteps.positional, "positional footsteps")
	assert_true(person.footsteps.rig == person.rig, "driven by the pedestrian's own animation")
	person.free()


func test_default_volumes_play_files_at_their_target_level() -> void:
	var s: GameSettings = GameSettings.new()
	assert_eq(s.master_volume, 1.0, "master")
	assert_eq(s.sfx_volume, 1.0, "sfx")
	assert_eq(s.ambience_volume, 1.0, "ambience")
	assert_eq(s.ui_volume, 1.0, "ui")


func test_ambience_trims_leave_headroom() -> void:
	for stream: AudioStreamWAV in [AmbienceSynth.office_loop(), AmbienceSynth.street_loop()]:
		var peak: int = 0
		for i: int in range(0, stream.data.size() / 2, 5):
			peak = maxi(peak, absi(stream.data.decode_s16(i * 2)))
		assert_true(float(peak) / 32767.0 < 0.3, "bed peaks stay low, got %d" % peak)
