class_name GameSettings
extends RefCounted
## Player preferences stored in user://settings.cfg: mouse sensitivity, the four volume levels
## (Master, SFX, Ambience, UI), the founder's look and fullscreen.
## Presentation only: nothing here touches the economy.
##
## File layout: [audio] master_volume (the original single volume setting, kept as the Master
## level so existing files migrate untouched) plus sfx_volume, ambience_volume and ui_volume;
## [player] appearance; [controls] mouse_sensitivity; [display] fullscreen.

const PATH: String = "user://settings.cfg"
const SENSITIVITY_MIN: float = 0.0005
const SENSITIVITY_MAX: float = 0.006
const DEFAULT_SENSITIVITY: float = 0.0025
## The sound files and loops are normalised (assets/audio/LEVELS.md), so every slider at 1.0 plays
## each category at its target loudness; players only turn things down from there.
const DEFAULT_MASTER: float = 1.0
const DEFAULT_SFX: float = 1.0
const DEFAULT_AMBIENCE: float = 1.0
const DEFAULT_UI: float = 1.0
const DEFAULT_APPEARANCE: String = "male-d"

var mouse_sensitivity: float = DEFAULT_SENSITIVITY
var master_volume: float = DEFAULT_MASTER
var sfx_volume: float = DEFAULT_SFX
var ambience_volume: float = DEFAULT_AMBIENCE
var ui_volume: float = DEFAULT_UI
## Founder look: one of CharacterRig.VARIANTS.
var appearance: String = DEFAULT_APPEARANCE
var fullscreen: bool = false
## Welcome page: one of WelcomeMode.ALL, and the last "Join a friend" address.
var play_mode: String = "" # "" = the default (online when the game ships a public server)
var join_address: String = ""


static func load_from(path: String = PATH) -> GameSettings:
	var s: GameSettings = GameSettings.new()
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(path) == OK:
		s.mouse_sensitivity = float(cfg.get_value("controls", "mouse_sensitivity", DEFAULT_SENSITIVITY))
		s.master_volume = float(cfg.get_value("audio", "master_volume", DEFAULT_MASTER))
		s.sfx_volume = float(cfg.get_value("audio", "sfx_volume", DEFAULT_SFX))
		s.ambience_volume = float(cfg.get_value("audio", "ambience_volume", DEFAULT_AMBIENCE))
		s.ui_volume = float(cfg.get_value("audio", "ui_volume", DEFAULT_UI))
		s.appearance = str(cfg.get_value("player", "appearance", DEFAULT_APPEARANCE))
		s.fullscreen = bool(cfg.get_value("display", "fullscreen", false))
		s.play_mode = str(cfg.get_value("play", "mode", ""))
		s.join_address = str(cfg.get_value("play", "join_address", ""))
	s.clamp_values()
	return s


func clamp_values() -> void:
	mouse_sensitivity = clampf(mouse_sensitivity, SENSITIVITY_MIN, SENSITIVITY_MAX)
	master_volume = clampf(master_volume, 0.0, 1.0)
	sfx_volume = clampf(sfx_volume, 0.0, 1.0)
	ambience_volume = clampf(ambience_volume, 0.0, 1.0)
	ui_volume = clampf(ui_volume, 0.0, 1.0)
	if not CharacterRig.VARIANTS.has(appearance):
		appearance = DEFAULT_APPEARANCE
	play_mode = WelcomeMode.normalize(play_mode)


func save_to(path: String = PATH) -> Error:
	clamp_values()
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "ambience_volume", ambience_volume)
	cfg.set_value("audio", "ui_volume", ui_volume)
	cfg.set_value("player", "appearance", appearance)
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("play", "mode", play_mode)
	cfg.set_value("play", "join_address", join_address)
	return cfg.save(path)


## Linear volume of one bus (see AudioBuses) as stored in these settings.
func volume_for(bus_name: StringName) -> float:
	match bus_name:
		AudioBuses.MASTER:
			return master_volume
		AudioBuses.SFX:
			return sfx_volume
		AudioBuses.AMBIENCE:
			return ambience_volume
		AudioBuses.UI:
			return ui_volume
	return 1.0


## Applies the four bus volumes (no window changes).
func apply_audio() -> void:
	for bus_name: StringName in AudioBuses.ALL:
		AudioBuses.set_volume(bus_name, volume_for(bus_name))


## Applies volumes and window mode to the running game.
func apply() -> void:
	apply_audio()
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
