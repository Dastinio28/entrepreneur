class_name SessionStore
extends RefCounted
## The signed-in account's session token, kept in `user://session.cfg` so the next launch resumes
## without asking again. Only the opaque token, the display name and its expiry are written: the
## password is never stored (it goes to the server once and is forgotten). The token is tied to the
## server address it came from, so pointing the game at another server never sends it there.

const SECTION: String = "session"


static func save(path: String, server: String, token: String, display_name: String, expires_at_ms: int) -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(SECTION, "server", server)
	cfg.set_value(SECTION, "token", token)
	cfg.set_value(SECTION, "display_name", display_name)
	cfg.set_value(SECTION, "expires_at_ms", expires_at_ms)
	cfg.save(path)


## The stored session for `server`, or an empty Dictionary (none, other server, or expired).
static func load_for(path: String, server: String, now_ms: int) -> Dictionary:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(path) != OK:
		return {}
	if str(cfg.get_value(SECTION, "server", "")) != server:
		return {}
	var token: String = str(cfg.get_value(SECTION, "token", ""))
	var expires: int = int(cfg.get_value(SECTION, "expires_at_ms", 0))
	if token == "" or expires <= now_ms:
		return {}
	return {"token": token, "display_name": str(cfg.get_value(SECTION, "display_name", "")), "expires_at_ms": expires}


static func clear(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
