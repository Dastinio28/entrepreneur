extends SceneTree
## End-to-end check of ApiClient against a REAL server (started by tools/net-smoke.mjs, which also
## restarts the server in the middle). Not part of the unit tests: run it with
##   node tools/net-smoke.mjs
## It prints SMOKE lines that the Node script watches, and exits 0 only if every step worked:
## account registration (email + password), WebSocket connect with the session token, a command with its
## result, a pushed day update, automatic reconnection after the server process was killed and restarted
## (the stored session token must still be valid), the company surviving the restart, then sign-out and a
## new password sign-in that finds the same company.

const EMAIL: String = "smoke@example.com"
const PASSWORD: String = "smoke-password-1"

const TIMEOUT_SECONDS: float = 90.0

var api: ApiClient
var phase: int = 0
var elapsed: float = 0.0
var day_at_create: int = -1
var company_name: String = ""


func _initialize() -> void:
	api = ApiClient.new()
	api.profile_path = "user://net_smoke_profile.cfg"
	api.session_path = "user://net_smoke_session.cfg"
	SessionStore.clear(api.session_path)
	root.add_child(api)
	api.connection_changed.connect(_on_connection)
	api.auth_changed.connect(_on_auth)
	api.state_updated.connect(_on_state)
	api.command_finished.connect(_on_command)
	await process_frame # the root enters the tree after _initialize; HTTPRequest needs it
	api.register(EMAIL, PASSWORD, "SmokeTester")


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


func _on_auth(signed_in: bool, display_name: String, error: String) -> void:
	print("SMOKE auth signed_in=%s name=%s error=%s" % [signed_in, display_name, error])
	if phase == 0 and not signed_in and error != "":
		print("SMOKE_FAIL registration refused: %s" % error)
		quit(1)
	elif phase == 6 and not signed_in and error == "":
		phase = 7 # signed out on purpose
		api.login_with_password(EMAIL, PASSWORD)
	elif phase == 7 and signed_in:
		phase = 8 # signed in again: the next view must still hold the company
	elif phase == 7 and error != "":
		print("SMOKE_FAIL second sign-in refused: %s" % error)
		quit(1)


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
	elif phase == 8 and state.get("company") != null:
		if str(state["company"]["name"]) == "Smoke Co":
			print("SMOKE after sign-out and sign-in the company is still there")
			print("SMOKE_PASS")
			quit(0)
		else:
			print("SMOKE_FAIL wrong company after the second sign-in")
			quit(1)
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
			phase = 6
			print("SMOKE signing out")
			api.logout()
		else:
			print("SMOKE_FAIL top up refused: %s" % result)
			quit(1)
