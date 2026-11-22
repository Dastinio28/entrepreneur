extends Node
## Autoload "LocalServer": starts the game server that ships next to the game, so a player only
## launches ENTREPRENEUR.exe (no .bat, no Node install).
##
## Exported game layout (tools/package-windows.mjs):
##   ENTREPRENEUR.exe
##   server/node.exe                 portable Node runtime
##   server/server/src/main.ts       authoritative server (+ shared/, data/, node_modules/)
## From the editor / `npm run client:run` it uses `node` from PATH and the repository sources.
##
## The server keeps its saves in user://server-data (%APPDATA%\Godot\app_userdata\ENTREPRENEUR),
## so they survive a new download of the game. When the game closes (or crashes) the server notices
## within 2 s through ENTREPRENEUR_PARENT_PID, saves and exits by itself.

signal status_changed(state: String, message: String)

const PORT: int = 7420
const START_TIMEOUT_SECONDS: float = 25.0
const POLL_SECONDS: float = 0.5

## "idle" | "starting" | "ready" | "failed" | "external" (a server already answered on the port).
var state: String = "idle"
var message: String = ""
var running: bool = false
var lan: bool = false
## Address friends type in "Join a friend" when hosting on the local network, e.g. 192.168.1.20:7420.
var lan_address: String = ""

var _pid: int = -1
var _waited: float = 0.0
var _poll_in: float = 0.0
var _probe: HTTPRequest
var _probing: bool = false
var _check_existing: bool = false


func _ready() -> void:
	_probe = HTTPRequest.new()
	_probe.timeout = 2.0
	add_child(_probe)
	_probe.request_completed.connect(_on_probe_done)
	lan_address = "%s:%d" % [local_ipv4(), PORT]
	set_process(false)


## Makes sure a server answers on 127.0.0.1:7420. `lan_mode` binds it to every interface so
## friends on the same network can join. Restarts our own server if the mode changed.
func ensure_running(lan_mode: bool = false) -> void:
	if _pid > 0 and OS.is_process_running(_pid):
		if lan_mode == lan:
			_set_state("ready", _ready_text())
			return
		stop()
	lan = lan_mode
	_set_state("starting", "Starting the game server…")
	_waited = 0.0
	_poll_in = 0.0
	_probing = false
	_check_existing = true
	set_process(true)



func _process(delta: float) -> void:
	if _probing:
		return
	_poll_in -= delta
	_waited += delta
	if _poll_in > 0.0:
		return
	_poll_in = POLL_SECONDS
	if state == "starting" and _waited > START_TIMEOUT_SECONDS:
		set_process(false)
		_set_state("failed", "The game server did not start. Is port %d used by another program?" % PORT)
		return
	_probing = true
	if _probe.request("http://127.0.0.1:%d/health" % PORT) != OK:
		_probing = false


func _on_probe_done(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_probing = false
	var up: bool = result == HTTPRequest.RESULT_SUCCESS and code == 200
	if _check_existing:
		_check_existing = false
		if up:
			# Something already serves the port: a dev server, or our own from a crashed run.
			set_process(false)
			running = true
			_set_state("external", "Connected to the server already running on this PC.")
			return
		if not _spawn():
			set_process(false)
			return
		return
	if up:
		set_process(false)
		running = true
		_set_state("ready", _ready_text())
	elif _pid > 0 and not OS.is_process_running(_pid):
		set_process(false)
		_pid = -1
		_set_state("failed", "The game server stopped while starting. Port %d may be in use." % PORT)


func _spawn() -> bool:
	var cmd: Dictionary = command()
	if cmd.is_empty():
		_set_state("failed", "Game server files are missing next to ENTREPRENEUR.exe (folder server).")
		return false
	OS.set_environment("ENTREPRENEUR_PORT", str(PORT))
	OS.set_environment("ENTREPRENEUR_HOST", "0.0.0.0" if lan else "127.0.0.1")
	OS.set_environment("ENTREPRENEUR_DATA", ProjectSettings.globalize_path("user://server-data"))
	OS.set_environment("ENTREPRENEUR_PARENT_PID", str(OS.get_process_id()))
	_pid = OS.create_process(str(cmd["exe"]), PackedStringArray(cmd["args"]), false)
	if _pid <= 0:
		_set_state("failed", "Could not start the game server (%s)." % cmd["exe"])
		return false
	return true


## The program and arguments that run the server, or {} when the files are missing.
static func command() -> Dictionary:
	if OS.has_feature("template"):
		var dir: String = OS.get_executable_path().get_base_dir().path_join("server")
		var node_exe: String = dir.path_join("node.exe")
		var main: String = dir.path_join("server/src/main.ts")
		if FileAccess.file_exists(node_exe) and FileAccess.file_exists(main):
			return {"exe": node_exe, "args": [main]}
		return {}
	var repo: String = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var src: String = repo.path_join("server/src/main.ts")
	if not FileAccess.file_exists(src):
		return {}
	return {"exe": "node", "args": [src]}


func stop() -> void:
	set_process(false)
	if _pid > 0 and OS.is_process_running(_pid):
		OS.kill(_pid)
	_pid = -1
	running = false
	_set_state("idle", "")


func _ready_text() -> String:
	return "Hosting for friends on %s" % lan_address if lan else "Game server running on this PC."


func _set_state(value: String, text: String) -> void:
	state = value
	message = text
	status_changed.emit(value, text)


## First private IPv4 of this PC (what a friend on the same network types), or 127.0.0.1.
static func local_ipv4() -> String:
	for ip: String in IP.get_local_addresses():
		if ip.begins_with("192.168.") or ip.begins_with("10."):
			return ip
		if ip.begins_with("172."):
			var second: int = int(ip.split(".")[1])
			if second >= 16 and second <= 31:
				return ip
	return "127.0.0.1"
