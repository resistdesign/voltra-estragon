extends RefCounted
## Generic HTTP transport and Voltra's POST-with-JSON-array RPC contract.

const Config = preload("ServiceConfig.gd")
const Ticket = preload("RequestTicket.gd")
const Result = preload("RequestResult.gd")
var config: Config
var _owner: WeakRef
var _active: Dictionary = {}

func _init(owner: Node, service_config: Config) -> void:
	_owner = weakref(owner)
	config = service_config

func start_request(path: String, method: int = HTTPClient.METHOD_GET, body: Variant = null, options: Dictionary = {}) -> Ticket:
	var ticket: Ticket = Ticket.new()
	var owner: Node = _owner.get_ref()
	var url: String = config.get_full_url(path)
	var token: String = config.get_token()
	var error: String = ""
	var headers: PackedStringArray = PackedStringArray(["Accept: application/json"])
	var payload: String = ""
	if not is_instance_valid(owner) or not owner.is_inside_tree() or owner.is_queued_for_deletion():
		error = "The service owner must be inside the SceneTree."
	elif url.is_empty():
		error = "Invalid service configuration or request path."
	elif token.contains("\r") or token.contains("\n"):
		error = "Invalid authorization token."
	elif not token.is_empty() and not url.begins_with("https://") and not options.get("allow_insecure_auth", false):
		error = "Bearer authentication requires HTTPS."
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	if body != null or options.get("send_json_null", false):
		headers.append("Content-Type: application/json")
		payload = JSON.stringify(body)
	for header in options.get("headers", []):
		var line: String = str(header)
		var name: String = line.get_slice(":", 0).strip_edges().to_lower()
		if line.contains("\r") or line.contains("\n") or not line.contains(":") or name in ["", "authorization", "content-type", "host", "content-length", "transfer-encoding"]:
			error = "Invalid or reserved custom request header."
		else:
			headers.append(line)
	if not error.is_empty():
		ticket._finish(Result.failure("configuration", error))
	else:
		var request: HTTPRequest = HTTPRequest.new()
		request.timeout = config.timeout_seconds
		request.body_size_limit = config.body_size_limit
		# Never forward credentials to an unverified redirect destination.
		request.max_redirects = 0
		owner.add_child(request)
		ticket._attach(request)
		request.tree_exiting.connect(ticket.cancel, CONNECT_ONE_SHOT)
		request.request_completed.connect(_on_request_completed.bind(ticket, options.get("response_type", "json")), CONNECT_ONE_SHOT)
		var key: String = str(method) + ":" + url
		if options.get("cancel_pending_on_new_request", false):
			var old_ref: WeakRef = _active.get(key)
			var previous: Ticket = old_ref.get_ref() if old_ref != null else null
			_active[key] = weakref(ticket)
			ticket.completed.connect(_forget.bind(key, ticket.get_instance_id()), CONNECT_ONE_SHOT)
			if previous != null:
				previous.cancel()
		if not ticket.done:
			var code: int = request.request(url, headers, method, payload)
			if code != OK:
				ticket._finish(Result.failure("transport", "HTTP request could not start.", 0, code))
	return ticket

func _forget(_outcome: Dictionary, key: String, identity: int) -> void:
	var current: WeakRef = _active.get(key)
	var ticket: Ticket = current.get_ref() if current != null else null
	if ticket == null or ticket.get_instance_id() == identity:
		_active.erase(key)

func make_request(path: String, method: int = HTTPClient.METHOD_GET, body: Variant = null, options: Dictionary = {}) -> Dictionary:
	return await start_request(path, method, body, options).wait()

func start_remote_procedure_call(path: String, args: Array = [], options: Dictionary = {}) -> Ticket:
	return start_request(path, HTTPClient.METHOD_POST, args, options)

func make_remote_procedure_call(path: String, args: Array = [], options: Dictionary = {}) -> Dictionary:
	return await start_remote_procedure_call(path, args, options).wait()

func _on_request_completed(transport: int, status_code: int, headers: PackedStringArray, body: PackedByteArray, ticket: Ticket, response_type: String) -> void:
	var outcome: Dictionary
	if transport != HTTPRequest.RESULT_SUCCESS:
		outcome = Result.failure("transport", "HTTP transport failed.", status_code, transport, headers)
	else:
		var raw: String = body.get_string_from_utf8()
		var value: Variant = null
		var valid_json: bool = true
		if response_type == "bytes":
			value = body
		elif response_type == "text":
			value = raw
		elif not raw.strip_edges().is_empty():
			var parser: JSON = JSON.new()
			valid_json = parser.parse(raw) == OK
			value = parser.data if valid_json else raw
		if status_code < 200 or status_code >= 300:
			outcome = Result.failure("http", "HTTP " + str(status_code), status_code, value, headers)
		elif not valid_json:
			outcome = Result.failure("decode", "Expected a valid JSON response.", status_code, null, headers)
		else:
			outcome = Result.success(value, status_code, headers)
	ticket._finish(outcome)
