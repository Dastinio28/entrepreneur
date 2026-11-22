class_name OnlineConfig
extends RefCounted
## The public "Play online" server (res://data/online.json) and its pinned certificate.
## The host PC publishes it with Tailscale Funnel (HTTPS with a public certificate, see
## docs/MULTIPLAYER.md §16). online.json: {"address": "https://host:443"}, plus optionally
## "certificate" (a res:// PEM to pin) and "commonName" for a self-signed host; an empty address
## hides the mode.

const PATH: String = "res://data/online.json"

static var _cache: Dictionary = {}
static var _loaded: bool = false


static func data() -> Dictionary:
	if not _loaded:
		_loaded = true
		var text: String = FileAccess.get_file_as_string(PATH)
		var parsed: Variant = JSON.parse_string(text) if text != "" else null
		_cache = parsed if parsed is Dictionary else {}
	return _cache


## "https://host:port", or "" when no public server is configured.
static func address() -> String:
	return NetProtocol.base_url_from_address(str(data().get("address", "")))


static func available() -> bool:
	return address().begins_with("https://")


## TLS settings for `base_url`: the official server is checked against the system certificate
## authorities (or its pinned certificate when online.json names one); any other https server is
## encrypted without identity check (a friend's self-signed host); plain http gets null (no TLS).
static func tls_for(base_url: String) -> TLSOptions:
	if not base_url.begins_with("https://"):
		return null
	if available() and base_url == address():
		var pin: String = str(data().get("certificate", ""))
		if pin != "":
			var cert: X509Certificate = X509Certificate.new()
			if cert.load_from_string(FileAccess.get_file_as_string(pin)) == OK:
				return TLSOptions.client(cert, str(data().get("commonName", "")))
		return TLSOptions.client()
	return TLSOptions.client_unsafe()
