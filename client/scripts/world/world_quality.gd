class_name WorldQuality
extends RefCounted
## Rendering quality presets for the 3D world. "medium" is the default and targets 60 FPS on
## the reference machine (Ryzen 7 7730U, Radeon Vega iGPU); "high" is for discrete GPUs and
## "low" drops the costly screen-space effects. Override with ENTREPRENEUR_QUALITY=low|medium|high.

const PRESETS: Dictionary = {
	"low": {"ssao": false, "glow": true, "shadow_size": 2048, "shadow_splits": 2, "shadow_distance": 40.0, "msaa": 0, "taa": false, "omni_shadows": false},
	"medium": {"ssao": true, "glow": true, "shadow_size": 2048, "shadow_splits": 2, "shadow_distance": 55.0, "msaa": 1, "taa": false, "omni_shadows": false},
	"high": {"ssao": true, "glow": true, "shadow_size": 4096, "shadow_splits": 4, "shadow_distance": 90.0, "msaa": 2, "taa": true, "omni_shadows": true},
}
const DEFAULT_PRESET: String = "medium"


## Name of the active preset (environment variable first, then the default).
static func active_name() -> String:
	var wanted: String = OS.get_environment("ENTREPRENEUR_QUALITY").to_lower()
	return wanted if PRESETS.has(wanted) else DEFAULT_PRESET


static func settings(preset_name: String = "") -> Dictionary:
	var key: String = preset_name if PRESETS.has(preset_name) else active_name()
	return PRESETS[key]
