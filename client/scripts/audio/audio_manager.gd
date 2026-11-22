extends Node
## Autoload "AudioManager": all sound of the game in one place, on the buses of
## res://default_bus_layout.tres (Master / Music-Ambience / SFX / UI).
##
##  - play_ui("click") and friends: Kenney "Interface Sounds" / "UI Audio" (CC0). Every
##    BaseButton that enters the tree is wired automatically (hover + press), so interface
##    scripts need no calls; HSlider releases tick too.
##  - play_footstep(surface, speed): Kenney "Impact Sounds" wood / concrete footsteps.
##  - Ambience: procedural office tone and street bed (AmbienceSynth), crossfaded by where the
##    founder stands (AudioZones). They are built on a worker thread at start-up.

const UI_DIR: String = "res://assets/audio/ui/"
const STEP_DIR: String = "res://assets/audio/footsteps/"
const UI_POOL: int = 6
const STEP_POOL: int = 4
const HOVER_GAP_MSEC: int = 70
const AMBIENCE_RATE: float = 2.2
const STEP_VARIANTS: int = 5

## name -> [file, volume dB]
const UI_SOUNDS: Dictionary = {
	"click": ["click_001.ogg", -6.0],
	"press": ["click3.ogg", -6.0],
	"hover": ["rollover1.ogg", -16.0],
	"toggle": ["toggle_001.ogg", -6.0],
	"tick": ["tick_001.ogg", -8.0],
	"select": ["select_001.ogg", -8.0],
	"confirm": ["confirmation_001.ogg", -5.0],
	"error": ["error_001.ogg", -6.0],
	"open": ["open_001.ogg", -6.0],
	"close": ["close_001.ogg", -6.0],
	"back": ["back_001.ogg", -7.0],
}

var wire_buttons: bool = true
var _ui_streams: Dictionary = {}
var _step_streams: Dictionary = {}
var _ui_players: Array[AudioStreamPlayer] = []
var _step_players: Array[AudioStreamPlayer] = []
var _ui_next: int = 0
var _step_next: int = 0
var _last_step_pick: int = -1
var _last_hover_msec: int = -100000
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _office_player: AudioStreamPlayer
var _street_player: AudioStreamPlayer
var _levels: Array[float] = [0.0, 0.0]
var _task_id: int = -1
var _synth_result: Array = []
var _player: Node3D


func _ready() -> void:
	name = "AudioManager"
	_rng.randomize()
	GameSettings.load_from().apply_audio()
	for i: int in range(UI_POOL):
		_ui_players.append(_make_player(AudioBuses.UI))
	for i: int in range(STEP_POOL):
		_step_players.append(_make_player(AudioBuses.SFX))
	_office_player = _make_player(AudioBuses.AMBIENCE)
	_street_player = _make_player(AudioBuses.AMBIENCE)
	_preload_streams()
	_task_id = WorkerThreadPool.add_task(_synthesize, false, "Ambience synthesis")
	if wire_buttons and is_inside_tree():
		get_tree().node_added.connect(_on_node_added)


## Blocks until the ambience loops are built (start-up uses a worker thread; tests and
## shutdown call this before freeing the node).
func finish_synthesis() -> void:
	if _task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1


func _exit_tree() -> void:
	finish_synthesis()


func _make_player(bus_name: StringName) -> AudioStreamPlayer:
	var p: AudioStreamPlayer = AudioStreamPlayer.new()
	p.bus = bus_name
	add_child(p)
	return p


## Loads every sound up front so the first press or footstep never stalls a frame.
func _preload_streams() -> void:
	for sound_name: String in UI_SOUNDS:
		_ui_stream(sound_name)
	for surface: String in [AudioZones.WOOD, AudioZones.CONCRETE]:
		for variant: int in range(STEP_VARIANTS):
			_step_stream(surface, variant)


func _synthesize() -> void:
	_synth_result = [AmbienceSynth.office_loop(), AmbienceSynth.street_loop()]


# ---------------------------------------------------------------------------------------
# UI sounds
# ---------------------------------------------------------------------------------------

## Plays an interface sound by name (see UI_SOUNDS). Returns false for an unknown name.
func play_ui(sound_name: String) -> bool:
	if not UI_SOUNDS.has(sound_name):
		return false
	var stream: AudioStream = _ui_stream(sound_name)
	if stream == null:
		return false
	var spec: Array = UI_SOUNDS[sound_name]
	var p: AudioStreamPlayer = _ui_players[_ui_next]
	if not p.is_inside_tree():
		return false
	_ui_next = (_ui_next + 1) % _ui_players.size()
	p.stream = stream
	p.volume_db = float(spec[1])
	p.pitch_scale = _rng.randf_range(0.97, 1.03)
	p.play()
	return true


func _ui_stream(sound_name: String) -> AudioStream:
	if not _ui_streams.has(sound_name):
		var spec: Array = UI_SOUNDS[sound_name]
		_ui_streams[sound_name] = load(UI_DIR + str(spec[0])) as AudioStream
	return _ui_streams[sound_name]


func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		var button: BaseButton = node
		button.pressed.connect(_on_button_pressed.bind(button))
		button.mouse_entered.connect(_on_button_hover.bind(button))
	elif node is HSlider:
		(node as HSlider).drag_ended.connect(_on_slider_released)


func _on_button_pressed(button: BaseButton) -> void:
	play_ui("toggle" if button.toggle_mode else "click")


func _on_button_hover(button: BaseButton) -> void:
	var now: int = Time.get_ticks_msec()
	if button.disabled or now - _last_hover_msec < HOVER_GAP_MSEC:
		return
	_last_hover_msec = now
	play_ui("hover")


func _on_slider_released(_changed: bool) -> void:
	play_ui("tick")


# ---------------------------------------------------------------------------------------
# Footsteps
# ---------------------------------------------------------------------------------------

## One footfall on a surface ("wood" or "concrete"); louder when running.
func play_footstep(surface: String, speed: float) -> bool:
	var stream: AudioStream = _step_stream(surface, _pick_variant())
	if stream == null:
		return false
	var p: AudioStreamPlayer = _step_players[_step_next]
	if not p.is_inside_tree():
		return false
	_step_next = (_step_next + 1) % _step_players.size()
	p.stream = stream
	p.volume_db = FootstepLogic.step_volume_db(speed)
	p.pitch_scale = _rng.randf_range(0.93, 1.07)
	p.play()
	return true


func _pick_variant() -> int:
	var pick: int = _rng.randi_range(0, STEP_VARIANTS - 1)
	if pick == _last_step_pick:
		pick = (pick + 1 + _rng.randi_range(0, STEP_VARIANTS - 2)) % STEP_VARIANTS
	_last_step_pick = pick
	return pick


func _step_stream(surface: String, variant: int) -> AudioStream:
	if surface != AudioZones.WOOD and surface != AudioZones.CONCRETE:
		return null
	var key: String = "%s_%d" % [surface, variant]
	if not _step_streams.has(key):
		_step_streams[key] = load("%sfootstep_%s_%03d.ogg" % [STEP_DIR, surface, variant]) as AudioStream
	return _step_streams[key]


# ---------------------------------------------------------------------------------------
# Ambience
# ---------------------------------------------------------------------------------------

## Applies all four bus volumes from the settings.
func apply_settings(settings: GameSettings) -> void:
	settings.apply_audio()


## Linear levels [office, street] currently being played (after smoothing).
func ambience_levels() -> Array[float]:
	return _levels


func _process(delta: float) -> void:
	if _task_id >= 0 and WorkerThreadPool.is_task_completed(_task_id):
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
		_office_player.stream = _synth_result[0]
		_street_player.stream = _synth_result[1]
		_office_player.play()
		_street_player.play()
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D
	var target: Array[float] = [0.0, 0.0]
	if _player != null:
		target = AudioZones.ambience_levels(AudioZones.indoor_factor(_player.global_position))
	for i: int in range(2):
		_levels[i] = Player.smooth_toward(_levels[i], target[i], AMBIENCE_RATE, delta)
	_office_player.volume_db = AudioBuses.to_db(_levels[0] * 0.8)
	_street_player.volume_db = AudioBuses.to_db(_levels[1] * 0.8)
