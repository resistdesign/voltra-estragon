extends RefCounted
## Service configuration, shared by clients. Credentials are never persisted.

var protocol: String = "https"
var domain: String = ""
var port: int = 0
var base_path: String = ""
var authorization: String = ""
var authorization_provider: Callable
var timeout_seconds: float = 30.0
var body_size_limit: int = 8388608

func _init(host: String = "", prefix: String = "", scheme: String = "https", custom_port: int = 0) -> void:
	domain = host
	base_path = prefix
	protocol = scheme
	port = custom_port

func get_token() -> String:
	var token: String = authorization
	if authorization_provider.is_valid():
		var provided: Variant = authorization_provider.call()
		token = provided if provided is String else ""
	return token

func get_full_url(path: String = "") -> String:
	var scheme: String = protocol.to_lower().trim_suffix(":")
	var host: String = domain.strip_edges().trim_suffix("/")
	var valid: bool = scheme in ["http", "https"] and not host.is_empty() and port >= 0 and port <= 65535
	for forbidden in ["/", "?", "#", "@", "\\", " ", "\r", "\n", "\t"]:
		if host.contains(forbidden):
			valid = false
	# A colon belongs only to a bracketed IPv6 literal; configure other ports separately.
	if host.contains(":") and not (host.begins_with("[") and host.ends_with("]")):
		valid = false
	for segment in [base_path, path]:
		for forbidden in ["\r", "\n", "\\", "#"]:
			if segment.contains(forbidden):
				valid = false
	if base_path.contains("?") or timeout_seconds <= 0.0 or body_size_limit <= 0:
		valid = false
	var url: String = ""
	if valid:
		var prefix: String = base_path.strip_edges().trim_prefix("/").trim_suffix("/")
		var suffix: String = path.trim_prefix("/")
		while prefix.begins_with("/"):
			prefix = prefix.trim_prefix("/")
		while suffix.begins_with("/"):
			suffix = suffix.trim_prefix("/")
		var endpoint: String = prefix
		if not suffix.is_empty():
			endpoint += ("/" if not endpoint.is_empty() else "") + suffix
		url = scheme + "://" + host + (":" + str(port) if port > 0 else "") + "/" + endpoint
	return url
