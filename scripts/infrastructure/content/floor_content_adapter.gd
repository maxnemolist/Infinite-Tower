extends RefCounted
## FloorContentAdapter — адаптер и валидаторы ContentRegistry для видов
## "floors" (локации/этажи) и "environments" (окружения) — этап 2A.
## Регистрирует kind-валидаторы FloorContentLoader в ContentRegistry:
## validate_all() проверяет floor.json вместе со всеми комнатами, объектами,
## NPC, переходами и окружением; окружения проверяются схемой тайлсета/спрайтов.
## docs/WORLD_EXPLORATION.md, docs/CONTENT_ARCHITECTURE.md §5.

const FloorContentLoader = preload("res://scripts/infrastructure/content/floor_content_loader.gd")
const FLOORS_KIND := "floors"
const ENVIRONMENTS_KIND := "environments"

var loader: Object

func _init(loader_override: Variant = null) -> void:
	loader = loader_override if loader_override != null else FloorContentLoader.new()

## Регистрирует валидаторы видов "floors" и "environments" в ContentRegistry.
func register(registry) -> bool:
	if registry == null or not registry.has_method("set_kind_validator"):
		return false
	var floors_ok: bool = bool(registry.set_kind_validator(FLOORS_KIND, Callable(self, "_validate_floor")))
	var envs_ok: bool = bool(registry.set_kind_validator(ENVIRONMENTS_KIND, Callable(self, "_validate_environment")))
	return floors_ok and envs_ok

func _validate_floor(registry, kind: String, id: String, entity: Dictionary) -> Array:
	return loader.validate_floor_entity(registry, kind, id, entity)

func _validate_environment(registry, kind: String, id: String, entity: Dictionary) -> Array:
	return loader.validate_environment_entity(registry, kind, id, entity)

## Загружает модель локации через общий загрузчик (удобный фасад для тестов/рантайма).
func load_floor(registry, floor_id: String, opts: Dictionary = {}) -> Dictionary:
	return loader.load_floor(registry, floor_id, opts)

## Загружает нормализованную модель окружения.
func load_environment(registry, env_id: String, opts: Dictionary = {}) -> Dictionary:
	return loader.load_environment(registry, env_id, opts)

## Полная проверка пространственного контента (все окружения и локации).
func validate_world(registry) -> Array:
	return loader.validate_world(registry)
