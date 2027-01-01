extends RefCounted
## CreatureContentAdapter — тонкий адаптер ContentRegistry для вида "creatures" (этап 2B).
## Регистрирует kind-валидатор CreatureContentLoader: validate_all() проверяет
## content/creatures/<id>/creature.json и PNG-спрайт 48×48.

const CreatureContentLoader = preload("res://scripts/infrastructure/content/creature_content_loader.gd")
const CREATURES_KIND := "creatures"

var loader: Object

func _init(loader_override: Variant = null) -> void:
	loader = loader_override if loader_override != null else CreatureContentLoader.new()

func register(registry) -> bool:
	if registry == null or not registry.has_method("set_kind_validator"):
		return false
	return bool(registry.set_kind_validator(CREATURES_KIND, Callable(self, "_validate_creature")))

func _validate_creature(registry, kind: String, id: String, entity: Dictionary) -> Array:
	return loader.validate_creature_entity(registry, kind, id, entity)

func load_creature(registry, creature_id: String, opts: Dictionary = {}) -> Dictionary:
	return loader.load_creature(registry, creature_id, opts)

func validate_creatures(registry) -> Array:
	return loader.validate_creatures(registry)
