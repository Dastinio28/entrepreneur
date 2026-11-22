class_name GameSettings
extends RefCounted
## Player preferences stored in user://settings.cfg: mouse sensitivity, master volume, fullscreen.
## Presentation only: nothing here touches the economy.

const PATH: String = "user://settings.cfg"
const SENSITIVITY_MIN: float = 0.0005
const SENSITIVITY_MAX: float = 0.006
const DEFAULT_SENSITIVITY: float = 0.0025

var mouse_sensitivity: float = DEFAULT_SENSITIVITY
var master_volume: float = 0.8
var fullscreen: bool = false


static func load_from(path: String = PATH) -> GameSettings:
	var s: GameSettings = GameSettings.new()
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(path) == OK:
		s.mouse_sensitivity = float(cfg.get_value("controls", "mouse_sensitivity", DEFAULT_SENSITIVITY))
		s.master_volume = float(cfg.get_value("audio", "master_volume", 0.8))
		s.fullscreen = bool(cfg.get_value("display", "fullscreen", false))
	s.clamp_values()
	return s


func clamp_values() -> void:
	mouse_sensitivity = clampf(mouse_sensitivity, SENSITIVITY_MIN, SENSITIVITY_MAX)
	master_volume = clampf(master_volume, 0.0, 1.0)


func save_to(path: String = PATH) -> Error:
	clamp_values()
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("display", "fullscreen", fullscreen)
	return cfg.save(path)


## Applies volume and window mode to the running game.
func apply() -> void:
	var bus: int = AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(master_volume, 0.0001)))
	AudioServer.set_bus_mute(bus, master_volume <= 0.0)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
