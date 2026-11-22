class_name WelcomeMode
extends RefCounted
## Where the game runs, as chosen on the welcome page: the public online city, this PC, hosting for
## friends on the LAN, or joining a friend's address. The choice is remembered in `GameSettings.play_mode`.

const ONLINE: String = "online"
const LOCAL: String = "local"
const HOST: String = "host"
const JOIN: String = "join"
const ALL: Array[String] = [ONLINE, LOCAL, HOST, JOIN]
const LOCAL_ADDRESS: String = "127.0.0.1:7420"


## The modes shown: "Play online" only when the game ships a public server address.
static func available_modes() -> Array[String]:
	var modes: Array[String] = []
	for m: String in ALL:
		if m != ONLINE or OnlineConfig.available():
			modes.append(m)
	return modes


static func default_mode() -> String:
	return ONLINE if OnlineConfig.available() else LOCAL


static func normalize(mode: String) -> String:
	return mode if available_modes().has(mode) else default_mode()


static func title(mode: String) -> String:
	match mode:
		ONLINE: return "Play online"
		HOST: return "Host for friends"
		JOIN: return "Join a friend"
	return "On this PC"


static func detail(mode: String) -> String:
	match mode:
		ONLINE: return "The shared city on the internet, with every player. Encrypted connection."
		HOST: return "Your PC runs the city. Friends on your network join with this address."
		JOIN: return "Type the address your friend's game shows."
	return "A private city on your own PC. Nothing to set up."


static func icon(mode: String) -> String:
	match mode:
		ONLINE: return "shield"
		HOST: return "server"
		JOIN: return "wifi"
	return "device-desktop"


## The server address the client should use. Local and LAN hosting both talk to this PC.
static func address_for(mode: String, join_address: String) -> String:
	if mode == JOIN:
		return join_address.strip_edges()
	if mode == ONLINE:
		return OnlineConfig.address()
	return LOCAL_ADDRESS


static func needs_local_server(mode: String) -> bool:
	return mode == LOCAL or mode == HOST


static func wants_lan(mode: String) -> bool:
	return mode == HOST


static func is_valid_address(address: String) -> bool:
	return NetProtocol.base_url_from_address(address.strip_edges()) != ""
