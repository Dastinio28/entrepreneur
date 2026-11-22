class_name WorldQuality
extends RefCounted
## Rendering quality presets for the 3D world. "medium" is the default and targets 60 FPS on
## the reference machine (Ryzen 7 7730U, Radeon Vega iGPU); "high" is for discrete GPUs and
## "low" drops the costly screen-space effects. Override with ENTREPRENEUR_QUALITY=low|medium|high.

const PRESETS: Dictionary = {
	"low": {"ssao": false, "ssao_quality": 0, "glow": true, "shadow_size": 2048, "shadow_splits": 1, "shadow_distance": 28.0, "msaa": 0, "fxaa": true},
	"medium": {"ssao": true, "ssao_quality": 0, "glow": true, "shadow_size": 2048, "shadow_splits": 1, "shadow_distance": 36.0, "msaa": 0, "fxaa": true},
	"high": {"ssao": true, "ssao_quality": 2, "glow": true, "shadow_size": 4096, "shadow_splits": 2, "shadow_distance": 70.0, "msaa": 1, "fxaa": false},
}
const DEFAULT_PRESET: String = "medium"


## Name of the active preset (environment variable first, then the default).
static func active_name() -> String:
	var wanted: String = OS.get_environment("ENTREPRENEUR_QUALITY").to_lower()
	return wanted if PRESETS.has(wanted) else DEFAULT_PRESET


static func settings(preset_name: String = "") -> Dictionary:
	var key: String = preset_name if PRESETS.has(preset_name) else active_name()
	return PRESETS[key]


## Applies the viewport-level parts of a preset (anti-aliasing, SSAO and shadow atlas quality).
static func apply_to_viewport(viewport: Viewport, quality: Dictionary) -> void:
	viewport.msaa_3d = int(quality["msaa"]) as Viewport.MSAA
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if bool(quality["fxaa"]) else Viewport.SCREEN_SPACE_AA_DISABLED
	RenderingServer.directional_shadow_atlas_set_size(int(quality["shadow_size"]), true)
	RenderingServer.environment_set_ssao_quality(int(quality["ssao_quality"]) as RenderingServer.EnvironmentSSAOQuality, true, 0.5, 1, 50.0, 300.0)
	RenderingServer.environment_glow_set_use_bicubic_upscale(false)
