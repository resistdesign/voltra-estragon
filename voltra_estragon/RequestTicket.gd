extends RefCounted
## A single HTTP operation. Completion is retained even if it happened before wait().

const Result = preload("RequestResult.gd")
signal completed(result: Dictionary)
var done: bool = false
var result: Dictionary = {}
var _node: WeakRef

func _attach(node: HTTPRequest) -> void:
	_node = weakref(node)

func wait() -> Dictionary:
	var outcome: Dictionary
	if done:
		outcome = result
	else:
		outcome = await completed
	return outcome

func cancel() -> void:
	if not done:
		var node: HTTPRequest = _node.get_ref() if _node != null else null
		if is_instance_valid(node):
			node.cancel_request()
		_finish(Result.cancelled())

func _finish(outcome: Dictionary) -> void:
	if not done:
		done = true
		result = outcome
		var node: HTTPRequest = _node.get_ref() if _node != null else null
		_node = null
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.queue_free()
		completed.emit(result)
