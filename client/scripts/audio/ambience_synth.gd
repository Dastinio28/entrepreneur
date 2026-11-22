class_name AmbienceSynth
extends RefCounted
## Procedural ambience loops (no recorded material): a quiet office room tone and a street bed
## with distant traffic swells, a few cars passing and faint birds. Both are mono 16-bit
## AudioStreamWAV loops built from seeded noise, so they are identical on every run and cost
## nothing to ship. The loop seam is hidden by an equal-power crossfade of the tail into the head.

const MIX_RATE: int = 16000
const LOOP_SECONDS: float = 8.0
const CROSSFADE_SECONDS: float = 1.0
## Level trims measured with ffmpeg ebur128 so each bed plays at -30 LUFS integrated with its
## player at 0 dB (see assets/audio/LEVELS.md). Re-measure after changing the synthesis.
const OFFICE_GAIN_DB: float = -10.6
const STREET_GAIN_DB: float = -8.4


## Quiet interior: warm low room tone plus a faint ventilation hum that breathes once per loop.
static func office_loop() -> AudioStreamWAV:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7301
	var n: int = int(MIX_RATE * LOOP_SECONDS)
	var fade: int = int(MIX_RATE * CROSSFADE_SECONDS)
	var tone: PackedFloat32Array = _lowpassed_noise(rng, n + fade, 220.0, 3.2)
	var air: PackedFloat32Array = _lowpassed_noise(rng, n + fade, 2400.0, 0.5)
	var raw: PackedFloat32Array = PackedFloat32Array()
	raw.resize(n + fade)
	for i: int in range(n + fade):
		var t: float = float(i) / MIX_RATE
		var breathe: float = 0.75 + 0.25 * sin(TAU * t / LOOP_SECONDS)
		var hum: float = 0.018 * sin(TAU * 96.0 * t) + 0.009 * sin(TAU * 192.0 * t)
		raw[i] = tone[i] * 0.5 + air[i] * 0.05 * breathe + hum * breathe
	return _to_stream(_loop_seamless(raw, n, fade), 0.5, OFFICE_GAIN_DB)


## Street bed: wind-like mid noise, low traffic rumble that swells, cars passing, soft birds.
static func street_loop() -> AudioStreamWAV:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9127
	var n: int = int(MIX_RATE * LOOP_SECONDS)
	var fade: int = int(MIX_RATE * CROSSFADE_SECONDS)
	var total: int = n + fade
	var wind: PackedFloat32Array = _lowpassed_noise(rng, total, 1100.0, 1.4)
	var rumble: PackedFloat32Array = _lowpassed_noise(rng, total, 140.0, 6.0)
	var pass_noise: PackedFloat32Array = _lowpassed_noise(rng, total, 1500.0, 1.1)
	var raw: PackedFloat32Array = PackedFloat32Array()
	raw.resize(total)
	# Cars: centre time (s), width (s), level. Placed inside the loop so the crossfade stays quiet.
	var cars: Array = [[2.3, 0.9, 0.55], [5.6, 1.2, 0.4]]
	# Birds: start time (s), base frequency (Hz).
	var birds: Array = [[3.4, 3300.0], [3.62, 3700.0], [6.9, 2900.0]]
	for i: int in range(total):
		var t: float = float(i) / MIX_RATE
		var swell: float = 0.7 + 0.3 * sin(TAU * t / LOOP_SECONDS * 2.0 + 0.8)
		var v: float = wind[i] * 0.22 * (0.8 + 0.2 * sin(TAU * t / LOOP_SECONDS * 3.0)) + rumble[i] * 0.55 * swell
		for car: Array in cars:
			var d: float = (t - float(car[0])) / float(car[1])
			v += pass_noise[i] * float(car[2]) * exp(-d * d) * 0.55
		for bird: Array in birds:
			var bt: float = t - float(bird[0])
			if bt >= 0.0 and bt < 0.12:
				var env: float = sin(PI * bt / 0.12)
				v += 0.025 * env * sin(TAU * (float(bird[1]) + 900.0 * bt) * bt) * (0.6 + 0.4 * sin(TAU * 38.0 * bt))
		raw[i] = v
	return _to_stream(_loop_seamless(raw, n, fade), 0.5, STREET_GAIN_DB)


## One-pole low-passed white noise, rescaled so its typical level is about `gain`.
static func _lowpassed_noise(rng: RandomNumberGenerator, count: int, cutoff_hz: float, gain: float) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(count)
	var a: float = 1.0 - exp(-TAU * cutoff_hz / MIX_RATE)
	var state: float = 0.0
	# Noise power after a one-pole filter shrinks by about sqrt(a / 2); compensate so `gain` is meaningful.
	var norm: float = gain / sqrt(a / 2.0) * 0.5
	for i: int in range(count):
		state += a * (rng.randf_range(-1.0, 1.0) - state)
		out[i] = state * norm
	return out


## Returns `length` samples whose end flows into their start: the first `fade` samples are an
## equal-power blend of the head with the extra tail that follows the loop.
static func _loop_seamless(raw: PackedFloat32Array, length: int, fade: int) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(length)
	for i: int in range(length):
		out[i] = raw[i]
	for i: int in range(fade):
		var t: float = float(i) / float(fade)
		out[i] = raw[i] * sin(t * PI * 0.5) + raw[length + i] * cos(t * PI * 0.5)
	return out


## Packs float samples (peak-limited to `peak`, then trimmed by `gain_db`) into a looping 16-bit mono stream.
static func _to_stream(samples: PackedFloat32Array, peak: float, gain_db: float = 0.0) -> AudioStreamWAV:
	var biggest: float = 0.0001
	for v: float in samples:
		biggest = maxf(biggest, absf(v))
	var scale: float = minf(1.0, peak / biggest) * db_to_linear(gain_db) * 32767.0
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i: int in range(samples.size()):
		bytes.encode_s16(i * 2, int(clampf(samples[i] * scale, -32767.0, 32767.0)))
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = bytes
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = samples.size()
	return stream
