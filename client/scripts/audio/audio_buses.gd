class_name AudioBuses
extends RefCounted
## Names of the audio buses declared in res://default_bus_layout.tres and the volume mapping
## used by the settings menu. Sliders are linear 0..1; buses take decibels.

const MASTER: StringName = &"Master"
const AMBIENCE: StringName = &"Music-Ambience"
const SFX: StringName = &"SFX"
const UI: StringName = &"UI"
const ALL: Array[StringName] = [MASTER, AMBIENCE, SFX, UI]
const SILENCE_DB: float = -80.0


## Decibels for a linear slider value; zero (or less) is full silence.
static func to_db(linear: float) -> float:
	if linear <= 0.0:
		return SILENCE_DB
	return maxf(linear_to_db(linear), SILENCE_DB)


static func has_layout() -> bool:
	for bus_name: StringName in ALL:
		if AudioServer.get_bus_index(bus_name) < 0:
			return false
	return true


## Sets one bus from a linear volume. Returns false when the bus does not exist.
static func set_volume(bus_name: StringName, linear: float) -> bool:
	var index: int = AudioServer.get_bus_index(bus_name)
	if index < 0:
		return false
	AudioServer.set_bus_volume_db(index, to_db(linear))
	AudioServer.set_bus_mute(index, linear <= 0.0)
	return true


static func get_volume(bus_name: StringName) -> float:
	var index: int = AudioServer.get_bus_index(bus_name)
	if index < 0 or AudioServer.is_bus_mute(index):
		return 0.0
	return db_to_linear(AudioServer.get_bus_volume_db(index))
