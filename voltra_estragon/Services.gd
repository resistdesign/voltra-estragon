extends RefCounted
## Scoped named service registry. Own one per application/session or feature.

const Service = preload("Service.gd")
const Config = preload("ServiceConfig.gd")
var _services: Dictionary = {}
var _owner: WeakRef

func _init(owner: Node) -> void:
	_owner = weakref(owner)

func register(identifier: StringName, config: Config) -> Service:
	var owner: Node = _owner.get_ref()
	var service: Service = null
	if is_instance_valid(owner):
		service = Service.new(owner, config)
		_services[identifier] = service
	return service

func get_service(identifier: StringName) -> Service:
	return _services.get(identifier)

func remove(identifier: StringName) -> void:
	_services.erase(identifier)

func clear() -> void:
	_services.clear()
