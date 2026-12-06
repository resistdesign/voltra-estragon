extends SceneTree

func _initialize() -> void:
	var report: Dictionary = preload("res://addons/estragon/editor/build_service.gd").run_build()
	print(JSON.stringify(report))
	if report.get("ok", false):
		print("VOLTRA_BUILD_OK")
	quit(0 if report.get("ok", false) else 1)
