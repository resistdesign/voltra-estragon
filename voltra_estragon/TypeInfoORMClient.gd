extends RefCounted
## One-to-one client for Voltra TypeInfoORM's nine public RPC routes.
const Service = preload("Service.gd")
var service: Service
var route_prefix: String

func _init(target: Service, prefix: String = "") -> void:
	service = target
	route_prefix = prefix.trim_suffix("/")

func make_request(route: String, args: Array = []) -> Dictionary:
	var path: String = route if route_prefix.is_empty() else route_prefix + "/" + route
	return await service.make_remote_procedure_call(path, args)

func create(type_name: String, item: Dictionary) -> Dictionary:
	return await make_request("create", [type_name, item])

func read(type_name: String, primary_field_value: Variant, selected_fields: Variant = null) -> Dictionary:
	var args: Array = [type_name, primary_field_value]
	if selected_fields != null:
		args.append(selected_fields)
	return await make_request("read", args)

func update(type_name: String, item: Dictionary, update_config: Variant = null) -> Dictionary:
	var args: Array = [type_name, item]
	if update_config != null:
		args.append(update_config)
	return await make_request("update", args)

func delete(type_name: String, primary_field_value: Variant) -> Dictionary:
	return await make_request("delete", [type_name, primary_field_value])

func list(type_name: String, config: Dictionary, selected_fields: Variant = null) -> Dictionary:
	var args: Array = [type_name, config]
	if selected_fields != null:
		args.append(selected_fields)
	return await make_request("list", args)

func create_relationship(item: Dictionary) -> Dictionary:
	return await make_request("create-relationship", [item])

func delete_relationship(item: Dictionary) -> Dictionary:
	return await make_request("delete-relationship", [item])

func list_relationships(config: Dictionary) -> Dictionary:
	return await make_request("list-relationships", [config])

func list_related_items(config: Dictionary, selected_fields: Variant = null) -> Dictionary:
	var args: Array = [config]
	if selected_fields != null:
		args.append(selected_fields)
	return await make_request("list-related-items", args)
