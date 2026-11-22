class_name WorldCommands
extends RefCounted
## Sends the commands of the in-world panels (places, interaction wheel, social panel) and turns
## their results into toasts over the city. Results are matched to what was sent here by command
## type, so the computer's own commands are not announced twice.

var api: ApiClient
var toasts: ToastHost
var _pending: Array[Dictionary] = [] # {type, text}


func _init(client: ApiClient, toast_host: ToastHost) -> void:
	api = client
	toasts = toast_host
	if api != null:
		api.command_finished.connect(_on_result)


func send(command: Dictionary, ok_text: String = "Done") -> void:
	if api == null:
		return
	_pending.append({"type": str(command.get("type", "")), "text": ok_text})
	api.send_command(command) # offline: answered at once with an OFFLINE refusal


func pending_count() -> int:
	return _pending.size()


func _on_result(result: Dictionary) -> void:
	var type: String = str(result.get("type", ""))
	for i: int in range(_pending.size()):
		if str(_pending[i]["type"]) == type:
			var text: String = str(_pending[i]["text"])
			_pending.remove_at(i)
			if toasts == null:
				return
			if bool(result.get("ok", false)):
				toasts.show_toast(CommandText.success(result, api.state if api != null else {}, text), "good")
			else:
				toasts.show_toast(CommandText.failure(result), "bad")
			return
