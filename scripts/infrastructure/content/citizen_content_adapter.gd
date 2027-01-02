extends RefCounted
## CitizenContentAdapter — тонкий адаптер ContentRegistry для вида "citizens"
## (этап N3a): регистрирует kind-валидатор CitizenContentLoader; validate_all()
## проверяет content/citizens/<id>/citizen.json и portrait.png 48×48.

const CitizenContentLoader = preload("res://scripts/infrastructure/content/citizen_content_loader.gd")
const CITIZENS_KIND := "citizens"

var loader: Object

func _init(loader_override: Variant = null) -> void:
	loader = loader_override if loader_override != null else CitizenContentLoader.new()

func register(registry) -> bool:
	if registry == null or not registry.has_method("set_kind_validator"):
		return false
	return bool(registry.set_kind_validator(CITIZENS_KIND, Callable(self, "_validate_citizen")))

func _validate_citizen(registry, kind: String, id: String, entity: Dictionary) -> Array:
	return loader.validate_citizen_entity(registry, kind, id, entity)

func load_citizen(registry, citizen_id: String, opts: Dictionary = {}) -> Dictionary:
	return loader.load_citizen(registry, citizen_id, opts)

func validate_citizens(registry) -> Array:
	return loader.validate_citizens(registry)

## Res-путь оригинального портрета авторского гражданина (48×48 PNG).
func portrait_res_path(citizen_id: String) -> String:
	var normalized := citizen_id.strip_edges()
	if normalized.is_empty():
		return ""
	return "res://content/citizens/%s/portrait.png" % normalized
