class_name WelcomeMode
extends RefCounted
## Where the game runs, as chosen on the welcome page: this PC, hosting for friends on the LAN, or
## joining a friend's address. The choice is remembered in `GameSettings.play_mode`.

const LOCAL: String = "local"
const HOST: String = "host"
const JOIN: String = "join"
const ALL: Array[String] = [LOCAL, HOST, JOIN]
const LOCAL_ADDRESS: String = "127.0.0.1:7420"


static func normalize(mode: String) -> String:
	return mode if ALL.has(mode) else LOCAL


static func title(mode: String) -> String:
	match mode:
		HOST: return "Host for friends"
		JOIN: return "Join a friend"
	return "On this PC"


static func detail(mode: String) -> String:
	match mode:
		HOST: return "Your PC runs the city. Friends on your network join with this address."
		JOIN: return "Type the address your friend's game shows."
	return "A private city on your own PC. Nothing to set up."


static func icon(mode: String) -> String:
	match mode:
		HOST: return "server"
		JOIN: return "wifi"
	return "device-desktop"


## The server address the client should use. Local and LAN hosting both talk to this PC.
static func address_for(mode: String, join_address: String) -> String:
	if mode == JOIN:
		return join_address.strip_edges()
	return LOCAL_ADDRESS


static func needs_local_server(mode: String) -> bool:
	return mode == LOCAL or mode == HOST


static func wants_lan(mode: String) -> bool:
	return mode == HOST


static func is_valid_address(address: String) -> bool:
	return NetProtocol.base_url_from_address(address.strip_edges()) != ""
