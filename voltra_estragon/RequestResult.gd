extends RefCounted
## Stable result envelope. HTTP status is 0 if no response arrived.

static func success(value: Variant, status_code: int = 200, headers: PackedStringArray = PackedStringArray()) -> Dictionary:
	return {"status": "success", "value": value, "error": null, "status_code": status_code, "headers": headers}

static func failure(kind: String, message: String, status_code: int = 0, data: Variant = null, headers: PackedStringArray = PackedStringArray()) -> Dictionary:
	return {"status": "error", "value": null, "error": {"kind": kind, "message": message, "data": data}, "status_code": status_code, "headers": headers}

static func cancelled() -> Dictionary:
	return {"status": "cancelled", "value": null, "error": null, "status_code": 0, "headers": PackedStringArray()}
