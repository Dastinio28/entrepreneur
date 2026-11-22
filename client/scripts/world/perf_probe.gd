class_name PerfProbe
extends Node
## Developer probe: walks the founder along a fixed route (office, out of the door, along the
## street and back) while the camera orbits, records the frame time of every frame for
## DURATION seconds, prints the result and quits. Enabled with ENTREPRENEUR_PERF=1 (vsync
## off, to measure real headroom) or ENTREPRENEUR_PERF=vsync (vsync as configured).

const DURATION: float = 12.0
const WARMUP: float = 1.5
const SPEED: float = 3.2

var player: Player
var _route: Array[Vector3] = [
	Vector3(0.2, 0.05, 0.6), Vector3(1.8, 0.05, 0.4), Vector3(3.0, 0.05, 2.0), Vector3(3.0, 0.05, 5.0),
	Vector3(3.5, 0.05, 9.0), Vector3(10.0, 0.05, 5.0), Vector3(3.0, 0.05, 5.0), Vector3(3.0, 0.05, 1.5),
	Vector3(-1.0, 0.05, 0.0), Vector3(-2.0, 0.05, -1.0),
]
var _leg: int = 0
var _elapsed: float = 0.0
var _frame_times: PackedFloat32Array = PackedFloat32Array()


static func requested() -> String:
	return OS.get_environment("ENTREPRENEUR_PERF")


func _ready() -> void:
	if requested() != "vsync":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_apply_experiments(OS.get_environment("ENTREPRENEUR_FX").split(",", false))


## Switches single effects off to see what each costs: noshadow, nossao, noglow, nomsaa, nofog.
func _apply_experiments(flags: PackedStringArray) -> void:
	var scene: Node = get_tree().current_scene
	var world_env: WorldEnvironment = scene.get_node_or_null("WorldEnvironment")
	var sun: DirectionalLight3D = scene.get_node_or_null("Sun")
	for flag: String in flags:
		match flag:
			"noshadow":
				sun.shadow_enabled = false
			"nossao":
				world_env.environment.ssao_enabled = false
			"noglow":
				world_env.environment.glow_enabled = false
			"nofog":
				world_env.environment.fog_enabled = false
			"nomsaa":
				get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			"noadjust":
				world_env.environment.adjustment_enabled = false


func _process(delta: float) -> void:
	_elapsed += delta
	_walk(delta)
	player.rig.set_speed(SPEED)
	player._yaw += delta * 0.35
	if _elapsed > WARMUP:
		_frame_times.append(delta)
	if _elapsed >= DURATION + WARMUP:
		_report()


func _walk(delta: float) -> void:
	var target: Vector3 = _route[(_leg + 1) % _route.size()]
	var to_target: Vector3 = target - player.global_position
	to_target.y = 0.0
	if to_target.length() < 0.15:
		_leg = (_leg + 1) % _route.size()
		return
	var step: Vector3 = to_target.normalized() * SPEED * delta
	player.global_position += step
	player.rig.rotation.y = Player.facing_yaw(to_target)


static func summarize(frame_times: PackedFloat32Array) -> Dictionary:
	var total: float = 0.0
	var worst: float = 0.0
	var sorted: Array = Array(frame_times)
	sorted.sort()
	for t: float in frame_times:
		total += t
		worst = maxf(worst, t)
	var count: int = frame_times.size()
	var low_index: int = maxi(0, int(count * 0.99) - 1)
	var avg: float = count / total if total > 0.0 else 0.0
	var low_1pct: float = 1.0 / float(sorted[low_index]) if count > 0 else 0.0
	return {"frames": count, "seconds": total, "avg_fps": avg, "p1_low_fps": low_1pct, "worst_ms": worst * 1000.0}


func _report() -> void:
	var s: Dictionary = summarize(_frame_times)
	var info: String = "%s | %s" % [RenderingServer.get_video_adapter_name(), WorldQuality.active_name()]
	var draw_calls: int = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var primitives: int = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	info += " | draw_calls=%d primitives=%d" % [draw_calls, primitives]
	print("PERF %s | frames=%d seconds=%.1f avg_fps=%.1f p1_low_fps=%.1f worst_ms=%.1f window=%s" % [info, s.frames, s.seconds, s.avg_fps, s.p1_low_fps, s.worst_ms, str(get_window().size)])
	get_tree().quit()
