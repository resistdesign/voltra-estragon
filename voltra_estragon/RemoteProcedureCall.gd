extends RefCounted
## Reusable, transport-independent RPC description.
const Service = preload("Service.gd")
const Ticket = preload("RequestTicket.gd")
var service: Service
var path: String
var args: Array = []

func _init(target: Service, endpoint: String, default_args: Array = []) -> void:
	service = target
	path = endpoint
	args = default_args.duplicate(true)

func start_request(override_args: Variant = null, options: Dictionary = {}) -> Ticket:
	return service.start_remote_procedure_call(path, args if override_args == null else override_args, options)

func make_request(override_args: Variant = null, options: Dictionary = {}) -> Dictionary:
	return await start_request(override_args, options).wait()
