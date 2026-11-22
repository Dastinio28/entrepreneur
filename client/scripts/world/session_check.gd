class_name SessionCheck
extends Node
## Developer check (ENTREPRENEUR_SESSIONCHECK=1, with ENTREPRENEUR_SPAWN near the desk): presses E,
## expects the founder to sit and the computer UI to open, closes the UI, expects the founder to
## stand and control to return, then prints the verdict and quits.

var main: Node
var _elapsed: float = 0.0
var _stage: int = 0
var _log: Array[String] = []


func _process(delta: float) -> void:
	_elapsed += delta
	match _stage:
		0:
			if _elapsed > 1.0:
				_press_e()
				_stage = 1
		1:
			if _elapsed > 2.6:
				_expect(main.player.is_seated, "founder sits after E")
				_expect(main.computer_ui.visible, "computer UI opens once seated")
				_expect(not main.player.input_enabled, "walking is disabled at the desk")
				main.computer_ui.closed.emit()
				_stage = 2
		2:
			if _elapsed > 4.2:
				_expect(not main.player.is_seated, "founder stands after closing")
				_expect(main.player.input_enabled, "control returns")
				_expect(not main.computer_ui.visible, "computer UI is hidden")
				_expect(main.player.camera.fov == Player.NORMAL_FOV, "camera field of view restored")
				_expect(not main.player.camera.top_level, "camera is back on the spring arm")
				_finish()


func _press_e() -> void:
	for pressed: bool in [true, false]:
		var event: InputEventKey = InputEventKey.new()
		event.physical_keycode = KEY_E
		event.keycode = KEY_E
		event.pressed = pressed
		Input.parse_input_event(event)


func _expect(condition: bool, label: String) -> void:
	_log.append("%s  %s" % ["ok  " if condition else "FAIL", label])


func _finish() -> void:
	var failed: bool = false
	for line: String in _log:
		print("SESSIONCHECK ", line)
		failed = failed or line.begins_with("FAIL")
	print("SESSIONCHECK %s" % ("FAILED" if failed else "ok"))
	get_tree().quit(1 if failed else 0)
