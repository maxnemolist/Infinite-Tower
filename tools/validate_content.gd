extends SceneTree
## Валидатор контента content/ (этап H1; docs/AUTHORED_HEROES.md; этап 2A: floors/environments).
## Проверяет: manifest.json, индексы видов, сущности, ссылки `*_ref`/`*_refs`,
## authored-героев (схема hero.json, RPG-ссылки, CharacterLife, identity PNG,
## кадры и манифест анимаций, аудио WAV/OGG, диалоги, костюмы), глобальную
## уникальность id, стартовый пул content/heroes/starter_pool.json,
## локации/этажи (content/floors/): floor.json, map/, комнаты, коллизии,
## спавны в проходимой зоне, переходы, объекты, NPC, встречи/награды;
## окружения (content/environments/): тайлсет 16 px, спрайты, палитра.
##
## Запуск (из корня проекта):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/validate_content.gd -- --check
## Код возврата: 0 — ошибок нет; 1 — найдены ошибки (печатаются структурированно).
## Необязательный аргумент `--base=<путь>` проверяет другой каталог контента.

const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const AuthoredHeroAdapter = preload("res://scripts/infrastructure/content/authored_hero_adapter.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const CreatureContentAdapter = preload("res://scripts/infrastructure/content/creature_content_adapter.gd")
const CitizenContentAdapter = preload("res://scripts/infrastructure/content/citizen_content_adapter.gd")
const HEROES_KIND := "heroes"
const FLOORS_KIND := "floors"
const ENVIRONMENTS_KIND := "environments"
const CREATURES_KIND := "creatures"
const CITIZENS_KIND := "citizens"
const REQUIRED_KINDS := [HEROES_KIND, FLOORS_KIND, ENVIRONMENTS_KIND, CREATURES_KIND, CITIZENS_KIND]

func _init() -> void:
	var requested_base := ""
	for arg in OS.get_cmdline_user_args():
		var text := String(arg)
		if text.begins_with("--base="):
			requested_base = text.trim_prefix("--base=")
	var registry = ContentRegistry.new()
	if not requested_base.is_empty():
		registry.configure(requested_base, {})
	var base_dir := String(registry.base_dir).trim_suffix("/")
	var adapter = AuthoredHeroAdapter.new()
	adapter.register(registry)
	var floor_adapter = FloorContentAdapter.new()
	floor_adapter.register(registry)
	var creature_adapter = CreatureContentAdapter.new()
	creature_adapter.register(registry)
	var citizen_adapter = CitizenContentAdapter.new()
	citizen_adapter.register(registry)
	var errors: Array = []
	if not registry.load_manifest():
		errors = registry.errors().duplicate(true)
	else:
		errors.append_array(_manifest_kind_errors(base_dir))
		errors.append_array(registry.validate_all())
		errors.append_array(adapter.validate_starter_pool(registry))
	errors.append_array(_index_errors(base_dir, HEROES_KIND))
	errors.append_array(_index_errors(base_dir, FLOORS_KIND))
	errors.append_array(_index_errors(base_dir, ENVIRONMENTS_KIND))
	errors.append_array(_index_errors(base_dir, CREATURES_KIND))
	errors.append_array(_index_errors(base_dir, CITIZENS_KIND))
	if errors.is_empty():
		var hero_ids: PackedStringArray = registry.list_ids(HEROES_KIND)
		var floor_ids: PackedStringArray = registry.list_ids(FLOORS_KIND)
		var env_ids: PackedStringArray = registry.list_ids(ENVIRONMENTS_KIND)
		var creature_ids: PackedStringArray = registry.list_ids(CREATURES_KIND)
		var citizen_ids: PackedStringArray = registry.list_ids(CITIZENS_KIND)
		var content_version := _content_version(base_dir)
		print("Content validation passed: content_version=%s, kinds=%s, heroes=%d, floors=%d, environments=%d, creatures=%d, citizens=%d, errors=0" % [content_version, str(registry.available_kinds()), hero_ids.size(), floor_ids.size(), env_ids.size(), creature_ids.size(), citizen_ids.size()])
		quit(0)
		return
	for raw_error in errors:
		if typeof(raw_error) != TYPE_DICTIONARY:
			printerr("Content validation error: %s" % str(raw_error))
			continue
		var entry: Dictionary = raw_error
		var field := String(entry.get("field", ""))
		var file := String(entry.get("file", ""))
		var location := file if field.is_empty() else "%s#%s" % [file, field]
		var hint := String(entry.get("hint", ""))
		printerr("CONTENT_ERROR [%s] %s/%s %s: %s%s" % [
			String(entry.get("code", "")),
			String(entry.get("kind", "")),
			String(entry.get("id", "")),
			location,
			String(entry.get("message", "")),
			(" | hint: " + hint) if not hint.is_empty() else "",
		])
	printerr("Content validation FAILED: %d error(s)" % errors.size())
	quit(1)

func _content_version(base_dir: String) -> String:
	var manifest_path := base_dir.path_join("manifest.json")
	if not FileAccess.file_exists(manifest_path):
		return "?"
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if typeof(parsed) == TYPE_DICTIONARY:
		return String((parsed as Dictionary).get("content_version", "?"))
	return "?"

func _manifest_kind_errors(base_dir: String) -> Array:
	var errors: Array = []
	var manifest_path := base_dir.path_join("manifest.json")
	if not FileAccess.file_exists(manifest_path):
		return errors
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return errors
	var raw_kinds: Variant = (parsed as Dictionary).get("kinds", [])
	for required_kind in REQUIRED_KINDS:
		var found := false
		if typeof(raw_kinds) == TYPE_ARRAY:
			for raw_kind in (raw_kinds as Array):
				if typeof(raw_kind) == TYPE_STRING and String(raw_kind) == String(required_kind):
					found = true
		if not found:
			errors.append({
				"code": "missing_field",
				"kind": "manifest",
				"id": "manifest",
				"file": manifest_path,
				"field": "kinds",
				"message": "content/manifest.json: в kinds отсутствует вид '%s'" % String(required_kind),
				"hint": "Добавьте \"%s\" в manifest.kinds" % String(required_kind),
			})
	return errors

func _index_errors(base_dir: String, kind: String) -> Array:
	var errors: Array = []
	var index_path := base_dir.path_join(kind).path_join("index.json")
	if not FileAccess.file_exists(index_path):
		errors.append({
			"code": "file_not_found",
			"kind": kind,
			"id": "index",
			"file": index_path,
			"field": "",
			"message": "content/%s/index.json не найден" % kind,
			"hint": "Создайте индекс вида %s" % kind,
		})
		return errors
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(index_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return errors
	var raw_entries: Variant = (parsed as Dictionary).get("entries", [])
	var raw_ids: Variant = (parsed as Dictionary).get("ids", [])
	var has_entries := typeof(raw_entries) == TYPE_ARRAY and not (raw_entries as Array).is_empty()
	var has_ids := typeof(raw_ids) == TYPE_ARRAY and not (raw_ids as Array).is_empty()
	if not has_entries and not has_ids:
		errors.append({
			"code": "empty_list",
			"kind": kind,
			"id": "index",
			"file": index_path,
			"field": "entries",
			"message": "content/%s/index.json: entries/ids не должен быть пустым" % kind,
			"hint": "Добавьте хотя бы одну сущность вида %s" % kind,
		})
	return errors
