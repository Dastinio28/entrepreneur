extends TestCase
## Indoor / outdoor zones, ambience crossfade and footstep timing.


func test_office_is_indoor_with_wood_and_the_street_is_concrete() -> void:
	assert_true(AudioZones.is_indoor(Vector3(0.2, 0.05, 0.6)), "spawn is indoor")
	assert_eq(AudioZones.surface_at(Vector3(-3.5, 0.0, -2.5)), AudioZones.WOOD, "office floor is wood")
	assert_false(AudioZones.is_indoor(Vector3(3.0, 0.05, 5.0)), "doorstep is outside")
	assert_eq(AudioZones.surface_at(Vector3(3.5, 0.0, 9.0)), AudioZones.CONCRETE, "pavement is concrete")


func test_indoor_factor_fades_through_the_door() -> void:
	assert_eq(AudioZones.indoor_factor(Vector3(0.0, 0.0, 0.0)), 1.0, "inside is 1")
	assert_eq(AudioZones.indoor_factor(Vector3(0.0, 0.0, 20.0)), 0.0, "far out is 0")
	var half: float = AudioZones.indoor_factor(Vector3(3.0, 0.0, 3.0 + AudioZones.CROSSFADE_DISTANCE * 0.5))
	assert_true(half > 0.3 and half < 0.7, "halfway is in between")
	var near: float = AudioZones.indoor_factor(Vector3(3.0, 0.0, 3.5))
	var far: float = AudioZones.indoor_factor(Vector3(3.0, 0.0, 5.5))
	assert_true(near > far, "monotonic")


func test_ambience_levels_blend_between_office_and_street() -> void:
	var inside: Array[float] = AudioZones.ambience_levels(1.0)
	assert_eq(inside[0], 1.0, "office tone full indoors")
	assert_true(absf(inside[1] - AudioZones.STREET_BLEED) < 0.0001, "street leaks through windows")
	var outside: Array[float] = AudioZones.ambience_levels(0.0)
	assert_eq(outside[0], 0.0, "no office tone outdoors")
	assert_eq(outside[1], 1.0, "street full outdoors")


func test_step_interval_follows_the_animation_cycles() -> void:
	assert_eq(FootstepLogic.step_interval(0.0), 0.0, "no steps standing still")
	assert_true(absf(FootstepLogic.step_interval(CharacterRig.WALK_SPEED) - FootstepLogic.WALK_CYCLE * 0.5) < 0.0001, "two steps per walk cycle")
	assert_true(absf(FootstepLogic.step_interval(CharacterRig.RUN_SPEED) - FootstepLogic.SPRINT_CYCLE * 0.5) < 0.0001, "two steps per sprint cycle")
	assert_true(FootstepLogic.step_interval(CharacterRig.RUN_SPEED) < FootstepLogic.step_interval(CharacterRig.WALK_SPEED), "running steps faster")
	assert_true(FootstepLogic.step_volume_db(CharacterRig.RUN_SPEED) > FootstepLogic.step_volume_db(CharacterRig.WALK_SPEED), "running is louder")


func test_steps_fire_at_the_cadence() -> void:
	var phase: float = 0.0
	var steps: int = 0
	var delta: float = 1.0 / 60.0
	for i: int in range(120): # two seconds of walking
		var r: Array = FootstepLogic.advance(phase, delta, CharacterRig.WALK_SPEED)
		phase = float(r[0])
		if bool(r[1]):
			steps += 1
	assert_true(steps >= 5 and steps <= 7, "about six steps in two seconds of walking, got %d" % steps)
	var idle: Array = FootstepLogic.advance(0.9, delta, 0.0)
	assert_false(bool(idle[1]), "no step when idle")


func test_emitter_counts_steps_only_on_the_floor() -> void:
	var emitter: FootstepEmitter = FootstepEmitter.new()
	var fired: int = 0
	for i: int in range(120):
		if emitter.update(1.0 / 60.0, CharacterRig.RUN_SPEED, true, Vector3.ZERO):
			fired += 1
	assert_true(fired >= 6, "running produces steps, got %d" % fired)
	assert_eq(fired, emitter.steps_played, "counter matches")
	assert_false(emitter.update(1.0, CharacterRig.RUN_SPEED, false, Vector3.ZERO), "no step in the air")
	emitter.free()
