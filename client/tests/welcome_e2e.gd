extends SceneTree
## End-to-end check of the first launch: the welcome page starts the bundled server (LocalServer),
## a new player creates an account, and the world opens signed in to that account.
##   node tools/godot.mjs --headless --path client --script res://tests/welcome_e2e.gd
## Prints E2E_PASS or E2E_FAIL <reason>. Uses the repository server (node from PATH).

const TIMEOUT_SECONDS: float = 60.0

var _elapsed: float = 0.0
var _step: String = "boot"
var _boot: Node


func _initialize() -> void:
	if root.get_node_or_null("LocalServer") == null:
		var server: Node = (load("res://scripts/core/local_server.gd") as Script).new()
		server.name = "LocalServer"
		root.add_child(server)
	_boot = (load("res://scenes/boot/boot.tscn") as PackedScene).instantiate()
	root.add_child(_boot)
	current_scene = _boot


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > TIMEOUT_SECONDS:
		print("E2E_FAIL timeout at step ", _step)
		_finish()
		return true
	match _step:
		"boot":
			var state: String = str(root.get_node("LocalServer").get("state"))
			if state == "failed":
				print("E2E_FAIL local server: ", root.get_node("LocalServer").get("message"))
				_finish()
				return true
			if state == "ready" or state == "external":
				print("E2E local server ", state)
				var stamp: String = str(Time.get_unix_time_from_system()).replace(".", "")
				(_boot.get("_name_edit") as LineEdit).text = "E2E Tester"
				(_boot.get("_email_edit") as LineEdit).text = "e2e%s@example.com" % stamp
				(_boot.get("_password_edit") as LineEdit).text = "Correct-Horse-42"
				(_boot.get("_confirm_edit") as LineEdit).text = "Correct-Horse-42"
				_boot.call("_submit")
				_step = "register"
		"register":
			if current_scene != null and current_scene.scene_file_path == "res://scenes/world/main.tscn":
				print("E2E world opened after account creation")
				_step = "world"
		"world":
			var api: Node = current_scene.get("api") as Node
			if api != null and bool(api.get("account_mode")) and bool(api.get("online")):
				print("E2E_PASS signed in as ", api.get("account_name"))
				_finish()
				return true
	return false


func _finish() -> void:
	var server: Node = root.get_node_or_null("LocalServer")
	if server != null:
		server.call("stop")
	quit()
