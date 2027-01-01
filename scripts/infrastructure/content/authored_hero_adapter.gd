extends RefCounted
## AuthoredHeroAdapter — тонкий адаптер между ContentRegistry (kind "heroes") и
## существующим HeroContentLoader (этап H1; docs/AUTHORED_HEROES.md §3).
## Не дублирует загрузчик и не читает файлы сам: только связывает
## ContentRegistry.set_kind_validator("heroes", ...) с проверками
## HeroContentLoader и проверяет стандартный путь сущности heroes/<id>/hero.json.

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const HEROES_KIND := "heroes"

var loader: Object

func _init(loader_override: Variant = null) -> void:
	loader = loader_override if loader_override != null else HeroContentLoader.new()

## Регистрирует валидатор вида "heroes" в ContentRegistry.
func register(registry) -> bool:
	if registry == null or not registry.has_method("set_kind_validator"):
		return false
	return bool(registry.set_kind_validator(HEROES_KIND, Callable(self, "_validate_entity")))

## Валидатор сущности authored-героя для ContentRegistry.validate_all():
## стандартный путь, схема hero.json, ссылки RPG, личность, ресурсы.
func _validate_entity(registry, kind: String, id: String, entity: Dictionary) -> Array:
	var errors: Array = []
	var base_dir := String(registry.base_dir).trim_suffix("/")
	var expected_path := "%s/%s/hero.json" % [HEROES_KIND, id]
	var actual_path := ""
	var index: Dictionary = registry.read_index(kind)
	var raw_entries: Variant = index.get("entries", [])
	if typeof(raw_entries) == TYPE_ARRAY:
		for raw_entry in (raw_entries as Array):
			if typeof(raw_entry) == TYPE_DICTIONARY and String((raw_entry as Dictionary).get("id", "")) == id:
				actual_path = String((raw_entry as Dictionary).get("path", ""))
				break
	if actual_path != expected_path:
		errors.append({
			"code": "bad_entity_path",
			"kind": kind,
			"id": id,
			"file": base_dir.path_join(expected_path),
			"field": "path",
			"message": "Стандарт authored-героя: сущность должна лежать в %s (индекс указывает '%s')" % [expected_path, actual_path],
			"hint": "Переместите файл в heroes/<id>/hero.json и поправьте content/heroes/index.json",
		})
	var catalogs: Dictionary = {}
	var raw_catalogs: Variant = registry.legacy_data("rpg_catalogs")
	if typeof(raw_catalogs) == TYPE_DICTIONARY:
		catalogs = raw_catalogs
	errors.append_array(loader.validate_authored_hero(base_dir, id, entity, catalogs))
	return errors

## Валидация стартового пула content/heroes/starter_pool.json против индекса вида "heroes".
func validate_starter_pool(registry) -> Array:
	var base_dir := String(registry.base_dir).trim_suffix("/")
	var read: Dictionary = loader.read_authored_starter_pool(base_dir)
	if not bool(read["ok"]):
		return read["errors"]
	var known_hero_ids: Array = []
	for raw_id in registry.list_ids(HEROES_KIND):
		known_hero_ids.append(String(raw_id))
	return loader.validate_starter_pool(base_dir, read["pool"], known_hero_ids)
