extends RefCounted
## CitizenContentLoader — загрузчик и валидатор авторских не-бойцов (этап N3a).
## Слой: Infrastructure (Content System); данные читает только через
## ContentRegistry (пути от registry.base_dir).
##
## Структура: content/citizens/<citizen_id>/citizen.json + portrait.png (48×48,
## оригинальный процедурный портрет из tools/build_citizen_assets.gd).
## Авторский персонаж-гражданин:
##  - `profession_id` непустой — рабочий профессии (валидируется по data/professions.json:
##    профессия существует и её редкость совпадает с редкостью персонажа);
##  - `profession_id` пустой — персонаж «без профессии» (обязателен `class_id` —
##    боевой талант из поддерживаемых генератором классов, чтобы его можно было
##    обучить профессии или боевому классу).
## `personality` — компактный шаблон личности (traits/values/bio/strengths/
## weaknesses/preferences), совместимый с CharacterLifeModel; при появлении в
## ростере разворачивается в полный life-профиль.
## Ошибки — структурированные словари {code, kind, id, file, field, message, hint}.

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")

const CITIZENS_KIND := "citizens"
const SUPPORTED_SCHEMA_VERSION := 1
const PORTRAIT_SIZE := 48
const MAX_JSON_FILE_BYTES := 8 * 1024 * 1024
const RARITIES := ["N", "R"]
const MAX_ID_LENGTH := 64
const MAX_TEXT_LENGTH := 600
const MAX_LIST_ITEMS := 4
const REQUIRED_FIELDS := ["schema_version", "id", "name", "title", "rarity", "profession_id", "class_id", "biography", "quote", "personality", "appearance", "portrait"]
const PERSONALITY_FIELDS := ["traits", "values", "bio", "strengths", "weaknesses", "preferences"]
const APPEARANCE_FIELDS := ["hair", "eyes", "build", "feature", "height_cm"]

## Загружает нормализованную модель автора-гражданина. {ok, errors, model}.
func load_citizen(registry, citizen_id_value: String, opts: Dictionary = {}) -> Dictionary:
	var citizen_id := citizen_id_value.strip_edges()
	var check_files := bool(opts.get("check_files", true))
	var errors: Array = []
	if registry == null or not registry.has_method("get_entity"):
		errors.append(_err("bad_registry", CITIZENS_KIND, citizen_id, "", "", "ContentRegistry недоступен", ""))
		return {"ok": false, "errors": errors, "model": {}}
	if citizen_id.is_empty() or not registry.has("citizens", citizen_id):
		errors.append(_err("unknown_ref", CITIZENS_KIND, citizen_id, "", "id", "Гражданин 'citizens/%s' не найден в индексе citizens" % citizen_id, "Добавьте запись в content/citizens/index.json"))
		return {"ok": false, "errors": errors, "model": {}}
	var entity: Dictionary = registry.get_entity("citizens", citizen_id)
	if entity.is_empty():
		var base_dir_missing := String(registry.base_dir).trim_suffix("/")
		errors.append(_err("file_not_found", CITIZENS_KIND, citizen_id, base_dir_missing.path_join("citizens").path_join(citizen_id).path_join("citizen.json"), "", "Не удалось прочитать citizen.json для '%s'" % citizen_id, "Проверьте файл и индекс citizens"))
		return {"ok": false, "errors": errors, "model": {}}
	var base_dir := String(registry.base_dir).trim_suffix("/")
	var file := base_dir.path_join("citizens").path_join(citizen_id).path_join("citizen.json")
	var result := _build_citizen(registry, base_dir, citizen_id, file, entity, check_files)
	return {"ok": bool(result["ok"]), "errors": result["errors"], "model": result["model"]}

## Валидатор вида "citizens" для ContentRegistry.validate_all().
func validate_citizen_entity(registry, _kind: String, id: String, entity: Dictionary) -> Array:
	var base_dir := String(registry.base_dir).trim_suffix("/")
	var file := base_dir.path_join("citizens").path_join(id).path_join("citizen.json")
	return _build_citizen(registry, base_dir, id, file, entity, true)["errors"]

## Полная проверка всех граждан (CLI/тесты).
func validate_citizens(registry) -> Array:
	var errors: Array = []
	if registry == null:
		return errors
	for raw_id in registry.list_ids("citizens"):
		var citizen_id := String(raw_id)
		var entity: Dictionary = registry.get_entity("citizens", citizen_id)
		if entity.is_empty():
			errors.append(_err("file_not_found", CITIZENS_KIND, citizen_id, "", "", "Не удалось прочитать гражданина '%s'" % citizen_id, ""))
			continue
		errors.append_array(validate_citizen_entity(registry, CITIZENS_KIND, citizen_id, entity))
	return errors

func _build_citizen(registry, base_dir: String, citizen_id: String, file: String, raw: Dictionary, check_files: bool) -> Dictionary:
	var errors: Array = []
	if not raw.has("schema_version") or not _is_int(raw.get("schema_version", null)):
		errors.append(_err("missing_field", CITIZENS_KIND, citizen_id, file, "schema_version", "Отсутствует или некорректна schema_version", ""))
	elif int(raw.get("schema_version", 0)) != SUPPORTED_SCHEMA_VERSION:
		errors.append(_err("bad_value", CITIZENS_KIND, citizen_id, file, "schema_version", "Неподдерживаемая schema_version: %d" % int(raw.get("schema_version", 0)), ""))
	for key in raw.keys():
		if not REQUIRED_FIELDS.has(String(key)):
			errors.append(_err("unknown_field", CITIZENS_KIND, citizen_id, file, String(key), "Неизвестное поле citizen.json: %s" % String(key), ""))
	for field in REQUIRED_FIELDS:
		if not raw.has(field):
			errors.append(_err("missing_field", CITIZENS_KIND, citizen_id, file, String(field), "В citizen.json отсутствует поле %s" % String(field), ""))
	if _text(raw, "id", "") != citizen_id:
		errors.append(_err("bad_id", CITIZENS_KIND, citizen_id, file, "id", "id citizen.json '%s' не совпадает с '%s'" % [_text(raw, "id", ""), citizen_id], ""))
	for field in ["name", "title", "biography", "quote"]:
		_require_text(raw, field, citizen_id, file, errors)
	var rarity := _text(raw, "rarity", "")
	if not RARITIES.has(rarity):
		errors.append(_err("bad_value", CITIZENS_KIND, citizen_id, file, "rarity", "rarity гражданина должна быть N или R (получено '%s')" % rarity, ""))
	var professions_index := _professions_index(registry)
	var profession_id := _text(raw, "profession_id", "")
	if not _is_valid_profession_id(profession_id):
		errors.append(_err("bad_id", CITIZENS_KIND, citizen_id, file, "profession_id", "profession_id должен быть пустой строкой или slug [a-z0-9_]", ""))
	elif not profession_id.is_empty():
		if professions_index.is_empty():
			errors.append(_err("content_unavailable", CITIZENS_KIND, citizen_id, file, "profession_id", "Каталог профессий недоступен для проверки profession_id", ""))
		elif not professions_index.has(profession_id):
			errors.append(_err("unknown_ref", CITIZENS_KIND, citizen_id, file, "profession_id", "Профессия '%s' отсутствует в data/professions.json" % profession_id, ""))
		else:
			var profession_rarity := String((professions_index[profession_id] as Dictionary).get("rarity", "")).strip_edges()
			if profession_rarity != rarity:
				errors.append(_err("bad_value", CITIZENS_KIND, citizen_id, file, "rarity", "Редкость гражданина '%s' не совпадает с редкостью профессии '%s' (%s)" % [rarity, profession_id, profession_rarity], "Сделайте редкость профессии и персонажа одинаковой"))
	var class_id := _text(raw, "class_id", "")
	if not class_id.is_empty():
		if not _is_slug(class_id):
			errors.append(_err("bad_id", CITIZENS_KIND, citizen_id, file, "class_id", "class_id должен быть slug [a-z0-9_]", ""))
		elif not _supported_class_ids(registry).has(class_id):
			errors.append(_err("unknown_ref", CITIZENS_KIND, citizen_id, file, "class_id", "Боевой класс '%s' не поддерживается генератором (talent.class_ids)" % class_id, ""))
	elif profession_id.is_empty():
		errors.append(_err("missing_field", CITIZENS_KIND, citizen_id, file, "class_id", "Персонаж без профессии должен иметь боевой талант (class_id)", "Укажите class_id из professions.talent.class_ids"))
	var personality := _validate_personality(raw.get("personality", null), citizen_id, file, errors)
	var appearance := _validate_appearance(raw.get("appearance", null), citizen_id, file, errors)
	var portrait_rel := _text(raw, "portrait", "")
	var portrait_ref := ""
	if portrait_rel != "portrait.png":
		errors.append(_err("bad_value", CITIZENS_KIND, citizen_id, file, "portrait", "portrait должен быть 'portrait.png' (канонический портрет гражданина 48×48)", "Используйте portrait.png и tools/build_citizen_assets.gd"))
	else:
		portrait_ref = base_dir.path_join("citizens").path_join(citizen_id).path_join(portrait_rel)
		if check_files and not _png_size_ok(portrait_ref):
			errors.append(_err("file_not_found", CITIZENS_KIND, citizen_id, file, "portrait", "Портрет не найден или не %d×%d PNG: %s" % [PORTRAIT_SIZE, PORTRAIT_SIZE, portrait_ref], "Запустите tools/build_citizen_assets.gd"))
	if not errors.is_empty():
		return {"ok": false, "errors": errors, "model": {}}
	var model := {
		"id": citizen_id,
		"name": _text(raw, "name", ""),
		"title": _text(raw, "title", ""),
		"rarity": rarity,
		"profession_id": profession_id,
		"class_id": class_id,
		"category": "unprofessed" if profession_id.is_empty() else "worker",
		"biography": _text(raw, "biography", ""),
		"quote": _text(raw, "quote", ""),
		"personality": personality,
		"appearance": appearance,
		"portrait_path": "res://content/citizens/%s/%s" % [citizen_id, portrait_rel],
		"portrait_rel": portrait_rel
	}
	return {"ok": true, "errors": [], "model": model}

func _validate_personality(raw: Variant, citizen_id: String, file: String, errors: Array) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		errors.append(_err("bad_type", CITIZENS_KIND, citizen_id, file, "personality", "personality должен быть объектом", ""))
		return {}
	var source: Dictionary = raw
	for key in source.keys():
		if not PERSONALITY_FIELDS.has(String(key)):
			errors.append(_err("unknown_field", CITIZENS_KIND, citizen_id, file, "personality.%s" % String(key), "Неизвестное поле personality: %s" % String(key), ""))
	var result := {}
	var traits := _validate_score_map(source.get("traits", null), CharacterLifeModel.TRAIT_KEYS, citizen_id, file, "personality.traits", errors)
	if not traits.is_empty():
		result["traits"] = traits
	var values := _validate_score_map(source.get("values", null), CharacterLifeModel.VALUE_KEYS, citizen_id, file, "personality.values", errors)
	if not values.is_empty():
		result["values"] = values
	var bio := _text(source, "bio", "")
	if bio.is_empty() or bio.length() > MAX_TEXT_LENGTH:
		errors.append(_err("bad_value", CITIZENS_KIND, citizen_id, file, "personality.bio", "personality.bio должен быть непустой строкой до %d символов" % MAX_TEXT_LENGTH, ""))
	result["bio"] = bio
	for field in ["strengths", "weaknesses", "preferences"]:
		var items := _string_list(source.get(field, null), citizen_id, file, "personality.%s" % field, errors)
		result[field] = items
	return result

func _validate_score_map(raw: Variant, allowed_keys: Array, citizen_id: String, file: String, label: String, errors: Array) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		errors.append(_err("bad_type", CITIZENS_KIND, citizen_id, file, label, "%s должен быть объектом" % label, ""))
		return {}
	var source: Dictionary = raw
	var result := {}
	for key in source.keys():
		if not allowed_keys.has(String(key)):
			errors.append(_err("unknown_field", CITIZENS_KIND, citizen_id, file, "%s.%s" % [label, String(key)], "Неизвестный ключ %s" % String(key), ""))
			continue
		var value: Variant = source[key]
		if not _is_int(value) or int(value) < 0 or int(value) > 100:
			errors.append(_err("bad_value", CITIZENS_KIND, citizen_id, file, "%s.%s" % [label, String(key)], "Оценка должна быть целым 0..100", ""))
			continue
		result[String(key)] = int(value)
	for key in allowed_keys:
		if not source.has(String(key)):
			errors.append(_err("missing_field", CITIZENS_KIND, citizen_id, file, "%s.%s" % [label, String(key)], "Отсутствует ключ %s" % String(key), ""))
	return result

func _string_list(raw: Variant, citizen_id: String, file: String, label: String, errors: Array) -> Array:
	if typeof(raw) != TYPE_ARRAY:
		errors.append(_err("bad_type", CITIZENS_KIND, citizen_id, file, label, "%s должен быть массивом строк" % label, ""))
		return []
	var items: Array = []
	for raw_item in (raw as Array):
		if typeof(raw_item) != TYPE_STRING or String(raw_item).strip_edges().is_empty() or String(raw_item).strip_edges().length() > 80:
			errors.append(_err("bad_value", CITIZENS_KIND, citizen_id, file, label, "Элементы %s должны быть непустыми строками до 80 символов" % label, ""))
			continue
		items.append(String(raw_item).strip_edges())
	if items.is_empty() or items.size() > MAX_LIST_ITEMS:
		errors.append(_err("bad_value", CITIZENS_KIND, citizen_id, file, label, "%s должен содержать 1..%d элементов" % [label, MAX_LIST_ITEMS], ""))
	return items

func _validate_appearance(raw: Variant, citizen_id: String, file: String, errors: Array) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		errors.append(_err("bad_type", CITIZENS_KIND, citizen_id, file, "appearance", "appearance должен быть объектом", ""))
		return {}
	var source: Dictionary = raw
	for key in source.keys():
		if not APPEARANCE_FIELDS.has(String(key)):
			errors.append(_err("unknown_field", CITIZENS_KIND, citizen_id, file, "appearance.%s" % String(key), "Неизвестное поле appearance: %s" % String(key), ""))
	var result := {}
	for field in ["hair", "eyes", "build", "feature"]:
		if typeof(source.get(field, null)) != TYPE_STRING or String(source.get(field, "")).strip_edges().is_empty() or String(source.get(field, "")).strip_edges().length() > MAX_ID_LENGTH:
			errors.append(_err("bad_value", CITIZENS_KIND, citizen_id, file, "appearance.%s" % field, "appearance.%s должен быть непустой строкой до %d символов" % [field, MAX_ID_LENGTH], ""))
			continue
		result[field] = String(source[field]).strip_edges()
	var height: Variant = source.get("height_cm", null)
	if not _is_int(height) or int(height) < 50 or int(height) > 250:
		errors.append(_err("bad_value", CITIZENS_KIND, citizen_id, file, "appearance.height_cm", "appearance.height_cm должен быть целым 50..250", ""))
	else:
		result["height_cm"] = int(height)
	return result

func _professions_index(registry) -> Dictionary:
	if registry == null or not registry.has_method("legacy_data"):
		return {}
	var content: Variant = registry.legacy_data("professions")
	if typeof(content) != TYPE_DICTIONARY:
		return {}
	var index: Variant = (content as Dictionary).get("index", null)
	return index if typeof(index) == TYPE_DICTIONARY else {}

func _supported_class_ids(registry) -> Array:
	if registry == null or not registry.has_method("legacy_data"):
		return []
	var content: Variant = registry.legacy_data("professions")
	if typeof(content) != TYPE_DICTIONARY:
		return []
	var talent: Variant = (content as Dictionary).get("talent", null)
	if typeof(talent) != TYPE_DICTIONARY:
		return []
	var class_ids: Variant = (talent as Dictionary).get("class_ids", [])
	return class_ids if typeof(class_ids) == TYPE_ARRAY else []

func _png_size_ok(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	# Читаем PNG байтами (load_png_from_buffer): без runtime-предупреждений
	# «Loaded resource as image file» и без зависимости от импорта ресурса.
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return false
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK:
		return false
	return image.get_width() == PORTRAIT_SIZE and image.get_height() == PORTRAIT_SIZE

func _is_valid_profession_id(value: String) -> bool:
	return value.is_empty() or _is_slug(value)

func _is_slug(value: String) -> bool:
	if value.is_empty() or value.length() > MAX_ID_LENGTH:
		return false
	for index in range(value.length()):
		var code := value.unicode_at(index)
		var is_lower := code >= 97 and code <= 122
		var is_digit := code >= 48 and code <= 57
		if not (is_lower or is_digit or code == 95):
			return false
	return true

func _text(source: Dictionary, key: String, fallback: String = "") -> String:
	var value: Variant = source.get(key, fallback)
	if typeof(value) != TYPE_STRING:
		return fallback
	return String(value).strip_edges()

func _require_text(source: Dictionary, key: String, citizen_id: String, file: String, errors: Array) -> void:
	if not source.has(key) or typeof(source[key]) != TYPE_STRING:
		errors.append(_err("missing_field", CITIZENS_KIND, citizen_id, file, key, "%s должен быть непустой строкой" % key, ""))
		return
	var text := String(source[key]).strip_edges()
	if text.is_empty():
		errors.append(_err("missing_field", CITIZENS_KIND, citizen_id, file, key, "%s должен быть непустой строкой" % key, ""))
	elif text.length() > MAX_TEXT_LENGTH:
		errors.append(_err("bad_value", CITIZENS_KIND, citizen_id, file, key, "%s длиннее %d символов" % [key, MAX_TEXT_LENGTH], ""))

func _is_int(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _err(code: String, kind: String, id: String, file: String, field: String, message: String, hint: String) -> Dictionary:
	return {"code": code, "kind": kind, "id": id, "file": file, "field": field, "message": message, "hint": hint}
