extends SceneTree
## End-to-end check of ApiClient against a REAL server (started by tools/net-smoke.mjs, which also
## restarts the server in the middle). Not part of the unit tests: run it with
##   node tools/net-smoke.mjs
## It prints SMOKE lines that the Node script watches, and exits 0 only if every step worked:
## login, WebSocket connect, a command with its result, a pushed day update, automatic reconnection
## after the server process was killed and restarted, and the company surviving the restart.

const TIMEOUT_SECONDS: float = 90.0

var api: ApiClient
var phase: int = 0
var elapsed: float = 0.0
var day_at_create: int = -1
var company_name: String = ""


func _initialize() -> void:
	api = ApiClient.new()
	api.profile_path = "user://net_smoke_profile.cfg"
	root.add_child(api)
	api.connection_changed.connect(_on_connection)
	api.state_updated.connect(_on_state)
	api.command_finished.connect(_on_command)
	await process_frame # the root enters the tree after _initialize; HTTPRequest needs it
	api.login("SmokeTester")


func _process(delta: float) -> bool:
	elapsed += delta
	if elapsed > TIMEOUT_SECONDS:
		print("SMOKE_FAIL timeout in phase %d" % phase)
		quit(1)
	return false


func _on_connection(is_online: bool, message: String) -> void:
	print("SMOKE connection online=%s message=%s" % [is_online, message])
	if phase == 3 and not is_online:
		phase = 4 # the server process was killed; waiting for the automatic reconnection


func _on_state(state: Dictionary) -> void:
	var day: int = int(state.get("day", -1))
	if phase == 0 and state.get("company") == null:
		phase = 1
		day_at_create = day
		print("SMOKE snapshot day=%d seasonId=%s" % [day, state.get("seasonId")])
		api.send_command({"type": "CREATE_COMPANY", "name": "Smoke Co", "contributionCents": 600000.0})
	elif phase == 2 and day > day_at_create:
		phase = 3
		print("SMOKE push day=%d (a day update arrived without asking)" % day)
		print("SMOKE_PHASE1_DONE")
	elif phase == 4 and state.get("company") != null:
		phase = 5
		company_name = str(state["company"]["name"])
		print("SMOKE after restart company=%s day=%d cash=%d" % [company_name, day, int(state["company"]["balance"]["cashCents"])])
		if company_name != "Smoke Co":
			print("SMOKE_FAIL company lost across the restart")
			quit(1)
			return
		api.send_command({"type": "TOP_UP_CAPITAL", "amountCents": 10000})


func _on_command(result: Dictionary) -> void:
	if phase == 1:
		if not bool(result.get("ok", false)):
			print("SMOKE_FAIL create company refused: %s" % result)
			quit(1)
			return
		phase = 2
		print("SMOKE command ok id=%s sequence=%d" % [result.get("id"), int(result.get("sequence", -1))])
	elif phase == 5:
		if bool(result.get("ok", false)):
			print("SMOKE_PASS")
			quit(0)
		else:
			print("SMOKE_FAIL top up refused: %s" % result)
			quit(1)
