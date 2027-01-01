extends RefCounted
## ContentRegistry — единая точка доступа к контенту (этап 1; docs/CONTENT_ARCHITECTURE.md §7).
## Владелец — Application (GameSession); не глобальный синглтон, не autoload.
##
## Две части:
## 1) Legacy-адаптеры над существующими 10 загрузчиками `data/*.json` / `data/rpg/*`
##    (LegacyContentAdapter): ленивая загрузка, кэш, строковые ошибки, fallback —
##    та же семантика, что раньше была в GameSession (`_get_*` / `_ensure_*`).
## 2) Обобщённый контентный API (CONTENT_ARCHITECTURE §7.2): манифест, ленивые индексы
##    видов `content/<kind>/index.json`, сущности `content/<kind>/<id>.json`,
##    под-индексы, resolve_ref, validate_all, структурированные ошибки, кэш/unload.
##
## Пути `res://content` / `res://data` знает только infrastructure; бизнес-логика
## получает данные через этот реестр. `configure(base_dir, ctx)` задаёт корень контента
## (для тестов — временный каталог).

const LegacyContentAdapter = preload("res://scripts/infrastructure/content/legacy_content_adapter.gd")

const DEFAULT_BASE_DIR := "res://content"
const DEFAULT_MANIFEST_FILE := "manifest.json"
const INDEX_FILE := "index.json"
const SUPPORTED_SCHEMA_VERSIONS := [1]
const MAX_ID_LENGTH := 64
const MAX_INDEX_ENTRIES := 4096
const MAX_ERRORS := 256
const MAX_ENTITY_FILE_BYTES := 8 * 1024 * 1024
# Согласовано с SaveManager.CONTENT_VERSION_MAX_LENGTH (схема сейва v3):
# content_version манифеста должен помещаться в поле сейва.
const MAX_CONTENT_VERSION_LENGTH := 32

## Виртуальные legacy-виды RPG-каталогов (data/rpg/*, доступ через RpgCatalogAdapter).
const LEGACY_RPG_KINDS := [
	"abilities", "skills", "races", "classes", "subclasses", "backgrounds",
	"class_abilities", "spells", "items", "monsters", "conditions", "feats", "progression"
]

var base_dir := DEFAULT_BASE_DIR
var loader_ctx: Dictionary = {}
var event_bus = null

var _legacy: Dictionary = {}
var _manifest: Dictionary = {}
var _manifest_loaded := false
var _indexes: Dictionary = {}
var _sub_indexes: Dictionary = {}
var _entities: Dictionary = {}
var _errors: Array = []
var _last_error := ""
# Коллектор ошибок текущего вызова validate_all (не зависит от лимита MAX_ERRORS
# постоянной истории errors()).
var _collecting_errors := false
var _collected_errors: Array = []
# Валидаторы видов контента (этап H1): kind -> Callable(registry, kind, id, entity) -> Array ошибок.
# Регистрируются адаптерами (например, AuthoredHeroAdapter для kind "heroes"),
# чтобы ContentRegistry не зависел от конкретных схем контента.
var _kind_validators: Dictionary = {}

func _init(bus = null) -> void:
	event_bus = bus
	for kind in LegacyContentAdapter.ALL_KINDS:
		var adapter := LegacyContentAdapter.new(String(kind))
		adapter.registry = self
		_legacy[String(kind)] = adapter

## Задаёт корень обобщённого контента и контекст загрузки (например, event_bus).
## Кэш обобщённого контента сбрасывается; legacy-адаптеры не сбрасываются
## (для них есть reset_legacy / unload).
func configure(base_dir_value: String, ctx: Dictionary = {}) -> void:
	var normalized := base_dir_value.strip_edges()
	if normalized.is_empty():
		normalized = DEFAULT_BASE_DIR
	base_dir = normalized.trim_suffix("/")
	if base_dir.is_empty():
		base_dir = DEFAULT_BASE_DIR
	loader_ctx = ctx.duplicate(true)
	if ctx.has("event_bus"):
		event_bus = ctx.get("event_bus")
	_manifest = {}
	_manifest_loaded = false
	_indexes.clear()
	_sub_indexes.clear()
	_entities.clear()
	_errors.clear()
	_last_error = ""

# --- Обобщённый контент: manifest / indexes / entities -------------------------

## Читает и валидирует `<base_dir>/manifest.json` (лениво, успех кэшируется).
func load_manifest() -> bool:
	if _manifest_loaded and not _manifest.is_empty():
		return true
	var path := base_dir.path_join(DEFAULT_MANIFEST_FILE)
	var read := _read_json(path)
	if not bool(read["ok"]):
		_record_error(String(read["code"]), "manifest", "", path, "", String(read["message"]), "Проверьте наличие и корректность manifest.json контента")
		return false
	if typeof(read["data"]) != TYPE_DICTIONARY:
		_record_error("bad_type", "manifest", "", path, "", "manifest.json должен быть объектом", "")
		return false
	var manifest: Dictionary = read["data"]
	if not _validate_schema_version(manifest, "manifest", "", path):
		return false
	if not manifest.has("content_version"):
		_record_error("missing_field", "manifest", "", path, "content_version", "В manifest.json отсутствует content_version", "Добавьте semver-строку content_version")
		return false
	if typeof(manifest["content_version"]) != TYPE_STRING or String(manifest["content_version"]).strip_edges().is_empty():
		_record_error("bad_type", "manifest", "", path, "content_version", "content_version должен быть непустой строкой", "")
		return false
	if String(manifest["content_version"]).strip_edges().length() > MAX_CONTENT_VERSION_LENGTH:
		_record_error("bad_value", "manifest", "", path, "content_version", "content_version длиннее %d символов" % MAX_CONTENT_VERSION_LENGTH, "Сократите content_version (semver до 32 символов)")
		return false
	if manifest.has("packs"):
		if typeof(manifest["packs"]) != TYPE_ARRAY:
			_record_error("bad_type", "manifest", "", path, "packs", "packs должен быть массивом", "")
			return false
		for raw_pack in (manifest["packs"] as Array):
			if typeof(raw_pack) != TYPE_DICTIONARY:
				_record_error("bad_type", "manifest", "", path, "packs", "Каждый pack должен быть объектом", "")
				return false
	if manifest.has("kinds"):
		if typeof(manifest["kinds"]) != TYPE_ARRAY:
			_record_error("bad_type", "manifest", "", path, "kinds", "kinds должен быть массивом строк", "")
			return false
		for raw_kind in (manifest["kinds"] as Array):
			if typeof(raw_kind) != TYPE_STRING or not _is_valid_kind(String(raw_kind)):
				_record_error("bad_id", "manifest", String(raw_kind), path, "kinds", "Некорректный kind в manifest.kinds: %s" % String(raw_kind), "")
				return false
	_manifest = manifest.duplicate(true)
	_manifest_loaded = true
	_publish("content_loaded", {"kind": "manifest", "id": "manifest", "content_version": String(_manifest.get("content_version", ""))})
	return true

## Версия контента из manifest.json (semver-строка; "" если манифест недоступен).
## Используется схемой сохранения v3 (поле content_version на момент сохранения).
func content_version() -> String:
	if not _manifest_loaded:
		load_manifest()
	if _manifest.is_empty():
		return ""
	return String(_manifest.get("content_version", "")).strip_edges()

## Виды контента: legacy data-виды, виртуальные RPG-виды, виды манифеста и
## найденные каталоги content/<kind>/index.json (отсортировано, детерминированно).
## Это интроспекция: legacy data-виды (battle_rules, hub, professions, ...) читаются
## через legacy_data(kind), а не через read_index/get_entity; виртуальные RPG-виды
## поддерживаются и обобщённым API (get_entity/list_ids/resolve_ref).
func available_kinds() -> PackedStringArray:
	var kinds := {}
	for kind in _legacy.keys():
		kinds[String(kind)] = true
	for kind in LEGACY_RPG_KINDS:
		kinds[String(kind)] = true
	for kind in _manifest_kinds():
		kinds[kind] = true
	for kind in _scan_content_kind_dirs():
		kinds[kind] = true
	var sorted: Array[String] = []
	for kind in kinds.keys():
		sorted.append(String(kind))
	sorted.sort()
	return PackedStringArray(sorted)

## Ленивое чтение индекса вида `content/<kind>/index.json` (кэш; копия наружу).
func read_index(kind_value: String) -> Dictionary:
	var kind := _normalize_kind(kind_value)
	if kind.is_empty():
		return {}
	if _is_legacy_rpg_kind(kind) and not _content_kind_has_index(kind):
		return _build_rpg_index(kind)
	var core := _read_index_core(kind)
	if not bool(core["ok"]):
		_record_error(String(core["code"]), kind, "", String(core["file"]), "", String(core["message"]), String(core["hint"]))
		return {}
	return (core["index"] as Dictionary).duplicate(true)

## Есть ли сущность в виде (для content — по индексу, для RPG-видов — по каталогам).
func has(kind_value: String, id_value: String) -> bool:
	var kind := _normalize_kind(kind_value)
	var id := id_value.strip_edges()
	if kind.is_empty() or not _is_valid_id(id):
		return false
	if _is_legacy_rpg_kind(kind) and not _content_kind_has_index(kind):
		return bool(_lookup_rpg_entity(kind, id)["ok"])
	var core := _read_index_core(kind)
	if not bool(core["ok"]):
		return false
	return not _find_index_entry(core["index"], id).is_empty()

## Глубокая копия сущности; {} и структурированная ошибка при отсутствии/ошибке.
func get_entity(kind_value: String, id_value: String) -> Dictionary:
	var kind := _normalize_kind(kind_value)
	var id := id_value.strip_edges()
	var result := _lookup_entity(kind, id)
	if not bool(result["ok"]):
		_record_error(String(result["code"]), kind, id, String(result["file"]), String(result["field"]), String(result["message"]), String(result["hint"]))
		return {}
	return (result["entity"] as Dictionary).duplicate(true)

## Как get_entity, но дополнительно фиксирует ошибку «обязательная сущность».
func require_entity(kind_value: String, id_value: String) -> Dictionary:
	var kind := _normalize_kind(kind_value)
	var id := id_value.strip_edges()
	var entity := get_entity(kind, id)
	if entity.is_empty():
		_record_error("missing_required_entity", kind, id, "", "", "Обязательная сущность не найдена: %s/%s" % [kind, id], "Добавьте сущность в контент или исправьте ссылку")
	return entity

## Отсортированные id вида (детерминированно; для RPG-видов — из каталогов).
func list_ids(kind_value: String) -> PackedStringArray:
	var kind := _normalize_kind(kind_value)
	if kind.is_empty():
		return PackedStringArray()
	if _is_legacy_rpg_kind(kind) and not _content_kind_has_index(kind):
		return _rpg_list_ids(kind)
	var core := _read_index_core(kind)
	if not bool(core["ok"]):
		_record_error(String(core["code"]), kind, "", String(core["file"]), "", String(core["message"]), String(core["hint"]))
		return PackedStringArray()
	var ids: Array[String] = []
	for raw_id in (core["index"] as Dictionary).get("ids", []):
		ids.append(String(raw_id))
	ids.sort()
	return PackedStringArray(ids)

## Под-индекс вида: `<base_dir>/<kind>/<index_name>.json` (например
## get_index("floors/floor_001", "rooms") → content/floors/floor_001/rooms.json).
## Пустой index_name возвращает индекс вида.
func get_index(kind_value: String, index_name: String) -> Dictionary:
	var kind := _normalize_kind(kind_value, true)
	var name := index_name.strip_edges()
	if kind.is_empty():
		return {}
	if name.is_empty():
		return read_index(kind)
	if not _is_valid_relative_path(name):
		_record_error("bad_id", kind, name, "", "index_name", "Некорректное имя под-индекса: %s" % name, "")
		return {}
	var cache_key := kind + "/" + name
	var path := base_dir.path_join(cache_key + ".json")
	if _sub_indexes.has(cache_key):
		return (_sub_indexes[cache_key] as Dictionary).duplicate(true)
	var read := _read_json(path)
	if not bool(read["ok"]):
		_record_error(String(read["code"]), kind, name, path, "", String(read["message"]), "Проверьте файл под-индекса %s" % path)
		return {}
	if typeof(read["data"]) != TYPE_DICTIONARY:
		_record_error("bad_type", kind, name, path, "", "Под-индекс должен быть объектом", "")
		return {}
	var index_data: Dictionary = read["data"]
	if index_data.has("schema_version") and not _validate_schema_version(index_data, kind, name, path):
		return {}
	_sub_indexes[cache_key] = index_data.duplicate(true)
	return index_data.duplicate(true)

## Разрешение ссылки `<kind>/<id>` (или вложенного пути `floors/<floor_id>/rooms/<room_id>`).
## Возвращает копию сущности; {} + ошибка `unknown_ref`/`file_not_found` при неудаче.
func resolve_ref(ref_value: String) -> Dictionary:
	var ref := ref_value.strip_edges()
	var collected: Array = []
	var resolved := _resolve_ref_core(ref, "", "", collected)
	for raw_error in collected:
		_record_error_dict(raw_error as Dictionary)
	return resolved

## Полная проверка обобщённого контента: индексы, сущности, ссылки (`*_ref`/`*_refs`/`ref`).
## Возвращает массив ошибок, собранных за вызов ([] — чисто); ошибки также попадают в errors().
func validate_all(opts: Dictionary = {}) -> Array:
	var validate_refs := bool(opts.get("refs", true))
	var previous_collecting := _collecting_errors
	var previous_collected: Array = _collected_errors
	var collected: Array = []
	_collecting_errors = true
	_collected_errors = collected
	var global_ids := {}
	for kind in _content_validation_kinds():
		var index := read_index(kind)
		if index.is_empty():
			continue
		var raw_ids: Variant = index.get("ids", [])
		if typeof(raw_ids) != TYPE_ARRAY:
			continue
		for raw_id in (raw_ids as Array):
			var id := String(raw_id)
			if global_ids.has(id):
				_record_error("duplicate_global_id", kind, id, String(index.get("path", "")), "id", "id '%s' уже используется видом '%s' (глобальная уникальность id контента)" % [id, String(global_ids[id])], "Переименуйте id: канонический ключ <kind>/<id> должен быть уникальным")
			else:
				global_ids[id] = kind
			var entity := get_entity(kind, id)
			if entity.is_empty():
				continue
			if validate_refs:
				_validate_entity_refs(entity, kind, id, "")
			if _kind_validators.has(kind):
				_run_kind_validator(kind, id, entity)
	_collecting_errors = previous_collecting
	_collected_errors = previous_collected
	return collected

## Регистрирует валидатор вида контента: callable(registry, kind, id, entity) -> Array ошибок.
## Валидатор вызывается в validate_all() для каждой сущности вида и его ошибки
## попадают в общий структурированный список (code/kind/id/file/field/message/hint).
func set_kind_validator(kind_value: String, validator: Callable) -> bool:
	var kind := _normalize_kind(kind_value)
	if kind.is_empty() or not validator.is_valid():
		return false
	_kind_validators[kind] = validator
	return true

func clear_kind_validators() -> void:
	_kind_validators.clear()

func _run_kind_validator(kind: String, id: String, entity: Dictionary) -> void:
	var validator: Callable = _kind_validators[kind]
	var result: Variant = validator.call(self, kind, id, entity)
	if typeof(result) != TYPE_ARRAY:
		return
	for raw_error in (result as Array):
		if typeof(raw_error) == TYPE_DICTIONARY:
			_record_error_dict((raw_error as Dictionary).duplicate(true))

## Накопленные структурированные ошибки (копия).
func errors() -> Array:
	return _errors.duplicate(true)

## Текст последней ошибки (совместимость со строковым last_error загрузчиков).
func last_error() -> String:
	return _last_error

func clear_errors() -> void:
	_errors.clear()
	_last_error = ""

## Освобождение кэша вида (память Android/смена локации): индексы, под-индексы,
## сущности и (для legacy-видов) ленивый кэш адаптера.
func unload(kind_value: String) -> void:
	var kind := _normalize_kind(kind_value, true)
	if kind.is_empty():
		return
	if _legacy.has(kind):
		var adapter = _legacy[kind]
		adapter.reset()
	_indexes.erase(kind)
	var sub_keys := []
	for key in _sub_indexes.keys():
		if String(key).begins_with(kind + "/"):
			sub_keys.append(key)
	for key in sub_keys:
		_sub_indexes.erase(key)
	var entity_keys := []
	for key in _entities.keys():
		if String(key).begins_with(kind + "/"):
			entity_keys.append(key)
	for key in entity_keys:
		_entities.erase(key)

## Сводка состояния реестра (загружено/кэш/ошибки; без таймеров — детерминированно).
func stats() -> Dictionary:
	var legacy_stats := {}
	for kind in _legacy.keys():
		var adapter = _legacy[kind]
		# cached — данные в кэше/fallback непустые; attempted — успешная/окончательная
		# загрузка (battle_rules fallback оставляет attempted=false: повтор возможен).
		legacy_stats[String(kind)] = {
			"attempted": bool(adapter.attempted),
			"cached": _legacy_adapter_has_data(adapter),
			"error": String(adapter.error)
		}
	return {
		"base_dir": base_dir,
		"manifest_loaded": _manifest_loaded,
		"available_kinds": available_kinds(),
		"indexes_cached": _indexes.size(),
		"sub_indexes_cached": _sub_indexes.size(),
		"entities_cached": _entities.size(),
		"errors": _errors.size(),
		"last_error": _last_error,
		"legacy": legacy_stats
	}

# --- Legacy-адаптеры (data/*.json, data/rpg/*) --------------------------------

func legacy_kinds() -> PackedStringArray:
	var kinds: Array[String] = []
	for kind in _legacy.keys():
		kinds.append(String(kind))
	kinds.sort()
	return PackedStringArray(kinds)

func has_legacy(kind: String) -> bool:
	return _legacy.has(kind)

func legacy_adapter(kind: String) -> Object:
	return _legacy.get(kind)

## Ленивая загрузка/кэш через адаптер (та же семантика, что прежние `_get_*`).
## Возвращает внутренние данные адаптера без копирования (копии делают фасады).
func legacy_data(kind: String) -> Variant:
	var adapter = _legacy.get(kind)
	if adapter == null:
		return {}
	var had_data := _legacy_adapter_has_data(adapter)
	var before_error := String(adapter.error)
	var result: Variant = adapter.load_data()
	var has_data := _legacy_adapter_has_data(adapter)
	var after_error := String(adapter.error)
	if not after_error.is_empty():
		if after_error != before_error:
			_publish("content_error", {"kind": kind, "id": kind, "error": after_error})
	elif after_error != before_error or (has_data and not had_data):
		# Успех после ошибки (в т.ч. battle_rules: fallback → реальные правила)
		# или первая успешная загрузка.
		_publish("content_loaded", {"kind": kind, "id": kind})
	return result

## Строковая ошибка последней загрузки адаптера (без принудительной загрузки).
func legacy_error(kind: String) -> String:
	var adapter = _legacy.get(kind)
	return String(adapter.error) if adapter != null else ""

func legacy_attempted(kind: String) -> bool:
	var adapter = _legacy.get(kind)
	return bool(adapter.attempted) if adapter != null else false

func legacy_loader(kind: String) -> Variant:
	var adapter = _legacy.get(kind)
	return adapter.loader if adapter != null else null

## Замена загрузчика адаптера (инъекция тестовых/альтернативных загрузчиков);
## кэш и ошибка адаптера сбрасываются.
func set_legacy_loader(kind: String, loader: Variant) -> void:
	var adapter = _legacy.get(kind)
	if adapter == null:
		return
	adapter.set_loader(loader)

func reset_legacy(kind: String) -> void:
	var adapter = _legacy.get(kind)
	if adapter != null:
		adapter.reset()

func reset_legacy_kinds(kinds: Array) -> void:
	for raw_kind in kinds:
		reset_legacy(String(raw_kind))

func set_legacy_data(kind: String, value: Variant) -> void:
	var adapter = _legacy.get(kind)
	if adapter != null:
		adapter.set_data(value)

func set_legacy_error(kind: String, value: String) -> void:
	var adapter = _legacy.get(kind)
	if adapter != null:
		adapter.set_error(value)

func set_legacy_attempted(kind: String, value: bool) -> void:
	var adapter = _legacy.get(kind)
	if adapter != null:
		adapter.set_attempted(value)

# --- Внутренние помощники обобщённого контента ---------------------------------

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "code": "file_not_found", "message": "Файл не найден: %s" % path, "data": null}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "code": "file_not_found", "message": "Не удалось открыть файл %s (код %d)" % [path, FileAccess.get_open_error()], "data": null}
	var length := file.get_length()
	if length > MAX_ENTITY_FILE_BYTES:
		file.close()
		return {"ok": false, "code": "limit_exceeded", "message": "Файл слишком большой: %s (%d байт)" % [path, length], "data": null}
	var text := file.get_as_text()
	file.close()
	if text.strip_edges().is_empty():
		return {"ok": false, "code": "invalid_json", "message": "Файл пуст: %s" % path, "data": null}
	var parser := JSON.new()
	var parse_error := parser.parse(text)
	if parse_error != OK:
		return {"ok": false, "code": "invalid_json", "message": "Ошибка JSON в %s (строка %d): %s" % [path, parser.get_error_line(), parser.get_error_message()], "data": null}
	return {"ok": true, "code": "", "message": "", "data": parser.data}

func _validate_schema_version(data: Dictionary, kind: String, id: String, path: String) -> bool:
	if not data.has("schema_version"):
		_record_error("missing_field", kind, id, path, "schema_version", "Отсутствует обязательное поле schema_version: %s" % path, "Укажите целое schema_version (поддерживается: %s)" % str(SUPPORTED_SCHEMA_VERSIONS))
		return false
	var raw: Variant = data["schema_version"]
	if not _is_integral(raw):
		_record_error("bad_type", kind, id, path, "schema_version", "schema_version должен быть целым числом: %s" % path, "")
		return false
	var version := int(raw)
	if not SUPPORTED_SCHEMA_VERSIONS.has(version):
		_record_error("schema_version_unsupported", kind, id, path, "schema_version", "Неподдерживаемая schema_version %d: %s" % [version, path], "Поддерживаются версии: %s" % str(SUPPORTED_SCHEMA_VERSIONS))
		return false
	return true

func _normalize_kind(kind_value: String, allow_nested: bool = false) -> String:
	var kind := kind_value.strip_edges()
	if kind.is_empty():
		return ""
	if allow_nested:
		if not _is_valid_relative_path(kind):
			return ""
		return kind
	return kind if _is_valid_kind(kind) else ""

func _is_valid_kind(value: String) -> bool:
	if value.is_empty() or value.length() > MAX_ID_LENGTH:
		return false
	for index in range(value.length()):
		var code := value.unicode_at(index)
		var is_lower := code >= 97 and code <= 122
		var is_digit := code >= 48 and code <= 57
		if not is_lower and not is_digit and code != 95:
			return false
	return true

func _is_valid_id(value: String) -> bool:
	return _is_valid_kind(value)

func _is_valid_relative_path(value: String) -> bool:
	if value.is_empty() or value.length() > 256:
		return false
	if value.begins_with("/") or value.begins_with(".") or value.contains("..") or value.contains("\\") or value.contains(":") or value.contains("//"):
		return false
	for part in value.split("/", true):
		if part.is_empty() or part.begins_with(".") or part.ends_with("."):
			return false
		for index in range(part.length()):
			var code := part.unicode_at(index)
			var is_lower := code >= 97 and code <= 122
			var is_digit := code >= 48 and code <= 57
			if not is_lower and not is_digit and code != 95 and code != 46:
				return false
	return true

func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number)
	return false

func _content_kind_has_index(kind: String) -> bool:
	return FileAccess.file_exists(base_dir.path_join(kind).path_join(INDEX_FILE))

func _read_index_core(kind: String) -> Dictionary:
	if _indexes.has(kind):
		return {"ok": true, "index": _indexes[kind], "code": "", "message": "", "file": "", "hint": ""}
	var path := base_dir.path_join(kind).path_join(INDEX_FILE)
	var read := _read_json(path)
	if not bool(read["ok"]):
		return {"ok": false, "index": {}, "code": String(read["code"]), "message": String(read["message"]), "file": path, "hint": "Создайте content/%s/index.json" % kind}
	if typeof(read["data"]) != TYPE_DICTIONARY:
		return {"ok": false, "index": {}, "code": "bad_type", "message": "Индекс вида должен быть объектом: %s" % path, "file": path, "hint": ""}
	var source: Dictionary = read["data"]
	if not source.has("schema_version"):
		return {"ok": false, "index": {}, "code": "missing_field", "message": "В индексе отсутствует schema_version: %s" % path, "file": path, "hint": ""}
	if not _is_integral(source["schema_version"]):
		return {"ok": false, "index": {}, "code": "bad_type", "message": "schema_version индекса должен быть целым: %s" % path, "file": path, "hint": ""}
	if not SUPPORTED_SCHEMA_VERSIONS.has(int(source["schema_version"])):
		return {"ok": false, "index": {}, "code": "schema_version_unsupported", "message": "Неподдерживаемая schema_version индекса %d: %s" % [int(source["schema_version"]), path], "file": path, "hint": ""}
	if source.has("kind") and String(source.get("kind", "")) != kind:
		return {"ok": false, "index": {}, "code": "bad_type", "message": "kind индекса '%s' не совпадает с '%s': %s" % [String(source.get("kind", "")), kind, path], "file": path, "hint": ""}
	var entries: Array[Dictionary] = []
	if source.has("entries"):
		if typeof(source["entries"]) != TYPE_ARRAY:
			return {"ok": false, "index": {}, "code": "bad_type", "message": "index.entries должен быть массивом: %s" % path, "file": path, "hint": ""}
		for raw_entry in (source["entries"] as Array):
			if typeof(raw_entry) != TYPE_DICTIONARY:
				return {"ok": false, "index": {}, "code": "bad_type", "message": "index.entries: элемент должен быть объектом: %s" % path, "file": path, "hint": ""}
			var entry_id := String((raw_entry as Dictionary).get("id", "")).strip_edges()
			if not _is_valid_id(entry_id):
				return {"ok": false, "index": {}, "code": "bad_id", "message": "index.entries: некорректный id '%s': %s" % [entry_id, path], "file": path, "hint": ""}
			var entry_path := String((raw_entry as Dictionary).get("path", "")).strip_edges()
			if entry_path.is_empty():
				entry_path = kind.path_join(entry_id + ".json")
			if not _is_valid_relative_path(entry_path):
				return {"ok": false, "index": {}, "code": "bad_id", "message": "index.entries.%s: некорректный path '%s': %s" % [entry_id, entry_path, path], "file": path, "hint": ""}
			entries.append({"id": entry_id, "path": entry_path})
	elif source.has("ids"):
		if typeof(source["ids"]) != TYPE_ARRAY:
			return {"ok": false, "index": {}, "code": "bad_type", "message": "index.ids должен быть массивом: %s" % path, "file": path, "hint": ""}
		for raw_id in (source["ids"] as Array):
			if typeof(raw_id) != TYPE_STRING or not _is_valid_id(String(raw_id).strip_edges()):
				return {"ok": false, "index": {}, "code": "bad_id", "message": "index.ids: некорректный id '%s': %s" % [String(raw_id), path], "file": path, "hint": ""}
			var id_text := String(raw_id).strip_edges()
			entries.append({"id": id_text, "path": kind.path_join(id_text + ".json")})
	else:
		return {"ok": false, "index": {}, "code": "missing_field", "message": "В индексе нет entries/ids: %s" % path, "file": path, "hint": ""}
	if entries.size() > MAX_INDEX_ENTRIES:
		return {"ok": false, "index": {}, "code": "limit_exceeded", "message": "index: слишком много записей (%d > %d): %s" % [entries.size(), MAX_INDEX_ENTRIES, path], "file": path, "hint": ""}
	entries.sort_custom(func(a, b): return String(a["id"]) < String(b["id"]))
	var ids: Array[String] = []
	var seen := {}
	for entry in entries:
		var entry_id := String(entry["id"])
		if seen.has(entry_id):
			return {"ok": false, "index": {}, "code": "duplicate_id", "message": "index: дублирующийся id '%s': %s" % [entry_id, path], "file": path, "hint": ""}
		seen[entry_id] = true
		ids.append(entry_id)
	var index := {"schema_version": int(source["schema_version"]), "kind": kind, "ids": ids, "entries": entries, "path": path}
	_indexes[kind] = index
	_publish("content_loaded", {"kind": kind, "id": "index"})
	return {"ok": true, "index": index, "code": "", "message": "", "file": "", "hint": ""}

func _find_index_entry(index: Dictionary, id: String) -> Dictionary:
	for raw_entry in (index.get("entries", []) as Array):
		if typeof(raw_entry) == TYPE_DICTIONARY and String((raw_entry as Dictionary).get("id", "")) == id:
			return raw_entry
	return {}

func _lookup_entity(kind: String, id: String) -> Dictionary:
	if not _is_valid_kind(kind) or not _is_valid_id(id):
		return {"ok": false, "entity": {}, "code": "bad_id", "message": "Некорректный ключ сущности: '%s/%s'" % [kind, id], "file": "", "field": "", "hint": "kind/id: [a-z0-9_]+, до %d символов" % MAX_ID_LENGTH}
	if _is_legacy_rpg_kind(kind) and not _content_kind_has_index(kind):
		return _lookup_rpg_entity(kind, id)
	var cache_key := kind + "/" + id
	if _entities.has(cache_key):
		return {"ok": true, "entity": _entities[cache_key], "code": "", "message": "", "file": "", "field": "", "hint": ""}
	var index_core := _read_index_core(kind)
	if not bool(index_core["ok"]):
		return {"ok": false, "entity": {}, "code": String(index_core["code"]), "message": String(index_core["message"]), "file": String(index_core["file"]), "field": "", "hint": String(index_core["hint"])}
	var entry := _find_index_entry(index_core["index"], id)
	if entry.is_empty():
		return {"ok": false, "entity": {}, "code": "unknown_ref", "message": "Сущность '%s/%s' не найдена в индексе" % [kind, id], "file": String((index_core["index"] as Dictionary).get("path", "")), "field": "id", "hint": "Добавьте запись в content/%s/index.json" % kind}
	var path := base_dir.path_join(String(entry.get("path", "")))
	var read := _read_json(path)
	if not bool(read["ok"]):
		return {"ok": false, "entity": {}, "code": String(read["code"]), "message": String(read["message"]), "file": path, "field": "", "hint": "Проверьте файл сущности %s" % path}
	if typeof(read["data"]) != TYPE_DICTIONARY:
		return {"ok": false, "entity": {}, "code": "bad_type", "message": "Сущность должна быть объектом: %s" % path, "file": path, "field": "", "hint": ""}
	var entity: Dictionary = read["data"]
	if not entity.has("schema_version"):
		return {"ok": false, "entity": {}, "code": "missing_field", "message": "В сущности отсутствует schema_version: %s" % path, "file": path, "field": "schema_version", "hint": ""}
	if not _is_integral(entity["schema_version"]):
		return {"ok": false, "entity": {}, "code": "bad_type", "message": "schema_version сущности должен быть целым: %s" % path, "file": path, "field": "schema_version", "hint": ""}
	if not SUPPORTED_SCHEMA_VERSIONS.has(int(entity["schema_version"])):
		return {"ok": false, "entity": {}, "code": "schema_version_unsupported", "message": "Неподдерживаемая schema_version %d: %s" % [int(entity["schema_version"]), path], "file": path, "field": "schema_version", "hint": "Поддерживаются версии: %s" % str(SUPPORTED_SCHEMA_VERSIONS)}
	if entity.has("id") and String(entity.get("id", "")).strip_edges() != id:
		return {"ok": false, "entity": {}, "code": "bad_id", "message": "id сущности '%s' не совпадает с запрошенным '%s': %s" % [String(entity.get("id", "")), id, path], "file": path, "field": "id", "hint": ""}
	_entities[cache_key] = entity.duplicate(true)
	_publish("content_loaded", {"kind": kind, "id": id})
	return {"ok": true, "entity": entity, "code": "", "message": "", "file": "", "field": "", "hint": ""}

func _resolve_ref_core(ref: String, source_kind: String, field: String, collected: Array) -> Dictionary:
	if ref.is_empty():
		collected.append(_make_error("unknown_ref", source_kind, "", "", field, "Пустая ссылка", "Укажите ссылку вида <kind>/<id>"))
		return {}
	var parts := ref.split("/", true)
	if parts.size() == 2:
		var result := _lookup_entity(String(parts[0]), String(parts[1]))
		if bool(result["ok"]):
			return (result["entity"] as Dictionary).duplicate(true)
		collected.append(_make_error(String(result["code"]), String(parts[0]), String(parts[1]), String(result["file"]), field, String(result["message"]), String(result["hint"])))
		return {}
	if parts.size() >= 3 and _is_valid_relative_path(ref):
		var path := base_dir.path_join(ref + ".json")
		if FileAccess.file_exists(path):
			var read := _read_json(path)
			if not bool(read["ok"]):
				collected.append(_make_error(String(read["code"]), source_kind, ref, path, field, String(read["message"]), "Проверьте файл %s" % path))
				return {}
			if typeof(read["data"]) != TYPE_DICTIONARY:
				collected.append(_make_error("bad_type", source_kind, ref, path, field, "Сущность должна быть объектом: %s" % path, ""))
				return {}
			var nested: Dictionary = read["data"]
			if nested.has("schema_version") and not _schema_version_supported(nested, source_kind, ref, path, field, collected):
				return {}
			return nested.duplicate(true)
	collected.append(_make_error("unknown_ref", source_kind, ref, "", field, "Ссылка '%s' не разрешилась" % ref, "Проверьте <kind>/<id> и наличие сущности в контенте"))
	return {}

func _schema_version_supported(data: Dictionary, kind: String, id: String, path: String, field: String, collected: Array) -> bool:
	if not data.has("schema_version") or not _is_integral(data["schema_version"]):
		collected.append(_make_error("bad_type", kind, id, path, field, "Некорректный schema_version: %s" % path, ""))
		return false
	if not SUPPORTED_SCHEMA_VERSIONS.has(int(data["schema_version"])):
		collected.append(_make_error("schema_version_unsupported", kind, id, path, field, "Неподдерживаемая schema_version %d: %s" % [int(data["schema_version"]), path], ""))
		return false
	return true

func _validate_entity_refs(value: Variant, kind: String, id: String, field_prefix: String) -> void:
	if typeof(value) == TYPE_DICTIONARY:
		var source: Dictionary = value
		for raw_key in source.keys():
			var key := String(raw_key)
			var child: Variant = source[raw_key]
			var field := key if field_prefix.is_empty() else field_prefix + "." + key
			if _is_ref_field(key):
				_validate_ref_value(child, kind, id, field)
			else:
				_validate_entity_refs(child, kind, id, field)
	elif typeof(value) == TYPE_ARRAY:
		var items: Array = value
		for index in range(items.size()):
			var field := "%s[%d]" % [field_prefix, index]
			_validate_entity_refs(items[index], kind, id, field)

func _validate_ref_value(value: Variant, kind: String, id: String, field: String) -> void:
	if typeof(value) == TYPE_STRING:
		var ref := String(value).strip_edges()
		_validate_single_ref(ref, kind, id, field)
	elif typeof(value) == TYPE_ARRAY:
		var items: Array = value
		for index in range(items.size()):
			if typeof(items[index]) == TYPE_STRING:
				var ref := String(items[index]).strip_edges()
				_validate_single_ref(ref, kind, id, "%s[%d]" % [field, index])
			else:
				_validate_entity_refs(items[index], kind, id, "%s[%d]" % [field, index])
	elif typeof(value) == TYPE_DICTIONARY:
		_validate_entity_refs(value, kind, id, field)

func _validate_single_ref(ref: String, kind: String, id: String, field: String) -> void:
	if ref.is_empty() or ref.begins_with("legacy:"):
		return
	var collected: Array = []
	var resolved := _resolve_ref_core(ref, kind, id, collected)
	if resolved.is_empty():
		for raw_error in collected:
			var entry: Dictionary = (raw_error as Dictionary).duplicate(true)
			entry["id"] = id
			entry["field"] = field
			_record_error_dict(entry)

func _is_ref_field(key: String) -> bool:
	return key == "ref" or key.ends_with("_ref") or key.ends_with("_refs")

func _content_validation_kinds() -> Array[String]:
	var kinds := {}
	for kind in _manifest_kinds():
		kinds[kind] = true
	for kind in _scan_content_kind_dirs():
		kinds[kind] = true
	var sorted: Array[String] = []
	for kind in kinds.keys():
		sorted.append(String(kind))
	sorted.sort()
	return sorted

func _manifest_kinds() -> Array[String]:
	var kinds := {}
	if not _manifest.is_empty():
		if _manifest.has("kinds") and typeof(_manifest["kinds"]) == TYPE_ARRAY:
			for raw_kind in (_manifest["kinds"] as Array):
				if typeof(raw_kind) == TYPE_STRING and _is_valid_kind(String(raw_kind)):
					kinds[String(raw_kind)] = true
		if _manifest.has("packs") and typeof(_manifest["packs"]) == TYPE_ARRAY:
			for raw_pack in (_manifest["packs"] as Array):
				if typeof(raw_pack) == TYPE_DICTIONARY:
					var pack: Dictionary = raw_pack
					if typeof(pack.get("kinds", null)) == TYPE_ARRAY:
						for raw_kind in (pack["kinds"] as Array):
							if typeof(raw_kind) == TYPE_STRING and _is_valid_kind(String(raw_kind)):
								kinds[String(raw_kind)] = true
	var result: Array[String] = []
	for kind in kinds.keys():
		result.append(String(kind))
	result.sort()
	return result

func _scan_content_kind_dirs() -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(base_dir)
	if dir == null:
		return result
	var names: Array[String] = []
	dir.list_dir_begin()
	var name := dir.get_next()
	while not name.is_empty():
		if dir.current_is_dir() and not name.begins_with("."):
			names.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	names.sort()
	for dir_name in names:
		if not _is_valid_kind(dir_name):
			continue
		if FileAccess.file_exists(base_dir.path_join(dir_name).path_join(INDEX_FILE)):
			result.append(dir_name)
	return result

# --- Виртуальные RPG-виды (data/rpg/* через адаптер rpg_catalogs) --------------

func _is_legacy_rpg_kind(kind: String) -> bool:
	return LEGACY_RPG_KINDS.has(kind)

func _rpg_catalog_entries(kind: String) -> Array:
	var catalogs: Variant = legacy_data("rpg_catalogs")
	if typeof(catalogs) != TYPE_DICTIONARY or (catalogs as Dictionary).is_empty():
		return []
	if kind == "progression":
		var progression: Variant = (catalogs as Dictionary).get("progression", null)
		if typeof(progression) == TYPE_DICTIONARY:
			var levels: Variant = (progression as Dictionary).get("levels", null)
			return levels if typeof(levels) == TYPE_ARRAY else []
		return []
	var raw: Variant = (catalogs as Dictionary).get(kind, null)
	return raw if typeof(raw) == TYPE_ARRAY else []

func _entry_id(entry: Dictionary) -> String:
	if entry.has("id"):
		return String(entry.get("id", "")).strip_edges()
	if entry.has("level"):
		return String(entry.get("level", "")).strip_edges()
	return ""

func _lookup_rpg_entity(kind: String, id: String) -> Dictionary:
	var catalogs: Variant = legacy_data("rpg_catalogs")
	if typeof(catalogs) != TYPE_DICTIONARY or (catalogs as Dictionary).is_empty():
		return {"ok": false, "entity": {}, "code": "file_not_found", "message": "RPG-каталоги недоступны: %s" % legacy_error("rpg_catalogs"), "file": "", "field": "", "hint": "Проверьте data/rpg/manifest.json"}
	var entries := _rpg_catalog_entries(kind)
	if entries.is_empty() and kind != "progression":
		return {"ok": false, "entity": {}, "code": "unknown_ref", "message": "Вид '%s' отсутствует в RPG-каталогах" % kind, "file": "", "field": "", "hint": ""}
	var found: Variant = null
	for raw_entry in entries:
		if typeof(raw_entry) == TYPE_DICTIONARY and _entry_id(raw_entry) == id:
			found = raw_entry
	if found == null:
		return {"ok": false, "entity": {}, "code": "unknown_ref", "message": "Сущность '%s/%s' не найдена в RPG-каталогах" % [kind, id], "file": "", "field": "id", "hint": ""}
	return {"ok": true, "entity": (found as Dictionary).duplicate(true), "code": "", "message": "", "file": "", "field": "", "hint": ""}

func _rpg_list_ids(kind: String) -> PackedStringArray:
	var ids: Array[String] = []
	for raw_entry in _rpg_catalog_entries(kind):
		if typeof(raw_entry) == TYPE_DICTIONARY:
			var entry_id := _entry_id(raw_entry)
			if not entry_id.is_empty():
				ids.append(entry_id)
	ids.sort()
	return PackedStringArray(ids)

func _build_rpg_index(kind: String) -> Dictionary:
	var ids_raw: PackedStringArray = _rpg_list_ids(kind)
	var ids: Array[String] = []
	var entries: Array[Dictionary] = []
	for id in ids_raw:
		ids.append(id)
		entries.append({"id": id, "path": ""})
	return {"schema_version": 1, "kind": kind, "ids": ids, "entries": entries, "path": "data/rpg/%s.json" % kind, "legacy": true}

# --- Ошибки и события -----------------------------------------------------------

func _make_error(code: String, kind: String, id: String, file: String, field: String, message: String, hint: String) -> Dictionary:
	return {"code": code, "kind": kind, "id": id, "file": file, "field": field, "message": message, "hint": hint}

func _record_error(code: String, kind: String, id: String, file: String, field: String, message: String, hint: String) -> Dictionary:
	var entry := _make_error(code, kind, id, file, field, message, hint)
	_record_error_dict(entry)
	return entry

func _record_error_dict(entry: Dictionary) -> void:
	if _errors.size() >= MAX_ERRORS:
		_errors.pop_front()
	_errors.append(entry)
	if _collecting_errors:
		_collected_errors.append(entry.duplicate(true))
	_last_error = String(entry.get("message", ""))
	_publish("content_error", {"kind": String(entry.get("kind", "")), "id": String(entry.get("id", "")), "code": String(entry.get("code", "")), "error": _last_error})

func _publish(event_name: String, payload: Dictionary) -> void:
	if event_bus != null and event_bus.has_method("publish"):
		event_bus.publish(event_name, payload)

func _legacy_adapter_has_data(adapter: Object) -> bool:
	var data: Variant = adapter.peek_data()
	if typeof(data) == TYPE_DICTIONARY:
		return not (data as Dictionary).is_empty()
	if typeof(data) == TYPE_ARRAY:
		return not (data as Array).is_empty()
	return false
