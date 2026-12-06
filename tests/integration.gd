extends SceneTree
const Application = preload("res://voltra_estragon/generated/Application.gd")
const Loader = preload("res://voltra_estragon/generated/ApplicationStateLoader.gd")
const ServiceConfig = preload("res://voltra_estragon/ServiceConfig.gd")
const ORM = preload("res://voltra_estragon/TypeInfoORMClient.gd")
const RPC = preload("res://voltra_estragon/RemoteProcedureCall.gd")
const Navigation = preload("res://voltra_estragon/generated/Navigation.gd")
var failures: Array[String] = []
var checks: int = 0

func _initialize() -> void:
	_run.call_deferred()

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		printerr("FAIL: " + message)

func settle(frames: int = 5) -> void:
	for _i in range(frames):
		await process_frame

func _run() -> void:
	var owner: Node = Node.new()
	root.add_child(owner)
	var app = Application.new(owner)
	var config = ServiceConfig.new("127.0.0.1", "/api/", "http", int(OS.get_environment("VOLTRA_TEST_PORT")))
	var api = app.services.register(&"api", config)
	check(app.services.get_service(&"api") == api, "stable service identity")
	check(config.get_full_url("/echo").ends_with("/api/echo"), "URL normalization")
	var bad_config = ServiceConfig.new("example.com/foreign")
	check(bad_config.get_full_url().is_empty(), "reject invalid host")
	var state = app.state.get_value(&"shared", "initial")
	check(state == app.state.get_value(&"shared", "ignored"), "stable state identity")
	check(not state.modified and state.value == "initial", "initial value")
	state.value = "edited"
	check(state.modified and state.value == "edited", "local writes mark dirty")
	state.publish("server")
	check(not state.modified and state.value == "server", "remote publish clears dirty")
	state.update(func(previous): return str(previous) + "-edit")
	check(state.modified and state.value == "server-edit", "functional update")
	var result: Dictionary = await api.make_request("/get")
	check(result.get("status") == "success" and result.get("value", {}).get("method") == "GET", "generic GET")
	result = await api.make_remote_procedure_call("/echo", ["abc", {"x": 2}])
	var echoed: Variant = result.get("value")
	var echoed_args: Array = echoed.get("args", []) if echoed is Dictionary else []
	check(result.get("status") == "success" and echoed_args.size() == 2 and echoed_args[0] == "abc" and echoed_args[1] is Dictionary and echoed_args[1].get("x") == 2.0, "RPC positional JSON array")
	if echoed_args.size() != 2:
		print("RPC diagnostic: ", result)
	config.authorization = "fixture-token"
	result = await api.make_remote_procedure_call("echo")
	check(result.get("status") == "error" and result.get("error", {}).get("kind") == "configuration", "reject insecure bearer by default")
	result = await api.make_remote_procedure_call("echo", [], {"allow_insecure_auth": true})
	check(result.get("status") == "success" and result.get("value", {}).get("authorization") == "Bearer fixture-token", "explicit loopback-only authorization exception")
	config.authorization = ""
	var rpc = RPC.new(api, "echo", ["default"])
	result = await rpc.make_request()
	check(result.get("value", {}).get("args") == ["default"], "reusable RPC descriptor")
	result = await api.make_remote_procedure_call("fail")
	check(result.get("status") == "error" and result.get("status_code") == 422, "structured HTTP failure")
	result = await api.make_remote_procedure_call("invalid")
	check(result.get("status") == "error" and result.get("error", {}).get("kind") == "decode", "invalid JSON")
	if result.get("status") != "error" or result.get("error", {}).get("kind") != "decode":
		print("Malformed response diagnostic: ", result)
	result = await api.make_remote_procedure_call("empty")
	check(result.get("status") == "success" and result.get("value") == null, "empty response")
	var loader = Loader.new(state, api, "slow", {"manual": true})
	loader.make_request(["older", 0.2])
	check(loader.loading, "loader enters loading synchronously")
	await create_timer(0.04).timeout
	result = await loader.make_request(["newer", 0])
	await create_timer(0.25).timeout
	check(result.get("status") == "success" and state.value == "newer" and not loader.loading and not loader.modified, "latest response wins even if older request finishes later")
	var failure_loader = Loader.new(state, api, "fail", {"manual": true})
	result = await failure_loader.make_request()
	check(result.get("status") == "error" and failure_loader.latest_error != null and state.value == "newer", "loader preserves prior value on error")
	var resetting_loader = Loader.new(state, api, "fail", {"manual": true, "reset_on_error": true})
	await resetting_loader.make_request()
	check(state.value == null and not state.modified, "reset on error")
	loader.make_request(["cancel-me", 0.2])
	loader.cancel_pending_request()
	await create_timer(0.25).timeout
	check(loader.status == "cancelled" and state.value == null, "cancel suppresses publication")
	var first = api.start_remote_procedure_call("slow", ["one", 0.2], {"cancel_pending_on_new_request": true})
	var second = api.start_remote_procedure_call("slow", ["two", 0], {"cancel_pending_on_new_request": true})
	result = await first.wait()
	check(result.get("status") == "cancelled", "transport cancellation")
	result = await second.wait()
	check(result.get("value") == "two", "replacement request")
	var automatic = Loader.new(app.state.get_value(&"auto"), api, "profile")
	await create_timer(0.2).timeout
	check(automatic.status == "success" and automatic.value is Dictionary, "automatic loading")
	automatic.invalidate()
	await create_timer(0.2).timeout
	check(automatic.status == "success", "invalidation reload")
	var orm = ORM.new(api, "orm")
	result = await orm.read("User", "id")
	check(result.get("value", {}).get("route") == "read" and result.get("value", {}).get("args") == ["User", "id"], "ORM optional arguments omitted")
	result = await orm.list_related_items({"typeName": "User"}, ["id"])
	check(result.get("value", {}).get("route") == "list-related-items" and result.get("value", {}).get("args") == [{"typeName": "User"}, ["id"]], "ORM related items")
	result = await orm.create_relationship({"from": "x", "to": "y"})
	check(result.get("value", {}).get("route") == "create-relationship", "ORM relationship route")
	app.navigation.push("/users/42")
	check(app.navigation.can_go_back and Navigation.match_path("/users/:id", app.navigation.path).get("params", {}).get("id") == "42", "route parameter")
	app.navigation.back()
	check(app.navigation.path == "/" and app.navigation.can_go_forward, "history back")
	app.navigation.push("/settings")
	check(not app.navigation.can_go_forward, "new navigation truncates forward history")
	# Real compiled GGX tree: verify actual retained native view changes without manual refresh.
	var scene: PackedScene = load("res://examples/profile/Profile.tscn")
	var profile_view: Node = scene.instantiate()
	root.add_child(profile_view)
	await settle()
	var label: Node = profile_view.find_child("ObservedProfile", true, false)
	check(label != null and label.get("text") == "No profile loaded", "GGX initial native output")
	var previous_id: int = label.get_instance_id() if label != null else 0
	await profile_view.refresh_profile()
	await settle()
	label = profile_view.find_child("ObservedProfile", true, false)
	check(label != null and label.get("text") == "Sample Explorer" and label.get_instance_id() == previous_id, "remote reactive native update and retained identity")
	profile_view.clear_profile()
	await settle()
	check(label != null and label.get("text") == "No profile loaded", "local reactive update")
	profile_view.queue_free()
	automatic.dispose()
	loader.dispose()
	failure_loader.dispose()
	resetting_loader.dispose()
	var dying = api.start_remote_procedure_call("slow", ["late", 0.4])
	owner.queue_free()
	result = await dying.wait()
	check(result.get("status") == "cancelled", "owner exit cancels transport")
	await settle()
	print("VOLTRA_INTEGRATION_CHECKS ", checks, " failures=", failures)
	if failures.is_empty():
		print("VOLTRA_INTEGRATION_OK")
	quit(0 if failures.is_empty() else 1)
