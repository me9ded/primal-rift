extends RefCounted
## Type-safe reads of values from a parsed save. A hand-edited or damaged
## save can hold any JSON type where a number or string is expected, and
## int() / float() / String() on an Array or Dictionary is a script error
## that would abandon the load halfway. These return `fallback` instead.


static func to_int(v, fallback: int = 0) -> int:
	match typeof(v):
		TYPE_INT, TYPE_BOOL:
			return int(v)
		TYPE_FLOAT:
			return int(v) if is_finite(v) else fallback
		TYPE_STRING, TYPE_STRING_NAME:
			var s := String(v)
			if s.is_valid_int():
				return s.to_int()
			if s.is_valid_float():
				return int(s.to_float())
	return fallback


static func to_float(v, fallback: float = 0.0) -> float:
	match typeof(v):
		TYPE_INT, TYPE_BOOL:
			return float(v)
		TYPE_FLOAT:
			return v if is_finite(v) else fallback
		TYPE_STRING, TYPE_STRING_NAME:
			if String(v).is_valid_float():
				var f := String(v).to_float()
				return f if is_finite(f) else fallback
	return fallback


static func to_str(v, fallback: String = "") -> String:
	match typeof(v):
		TYPE_STRING, TYPE_STRING_NAME:
			return String(v)
		TYPE_INT, TYPE_FLOAT:
			return str(v)
	return fallback


static func to_bool(v, fallback: bool = false) -> bool:
	match typeof(v):
		TYPE_BOOL:
			return v
		TYPE_INT, TYPE_FLOAT:
			return v != 0
	return fallback


static func to_array(v) -> Array:
	return v if typeof(v) == TYPE_ARRAY else []


static func to_dict(v) -> Dictionary:
	return v if typeof(v) == TYPE_DICTIONARY else {}
