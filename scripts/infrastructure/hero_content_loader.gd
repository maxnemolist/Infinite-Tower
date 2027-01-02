extends RefCounted

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const DEFAULT_PATH := "res://data/heroes.json"

# --- Авторские герои (этап H1; docs/AUTHORED_HEROES.md) -----------------------
# Legacy-методы выше (load_starting_party / load_hero_templates) не изменены:
# они читают data/heroes.json и data/gacha_heroes.json. Ниже — загрузка/валидация
# authored-героев из content/heroes/<id>/ (единый загрузчик, без дублирования).
const HEROES_KIND := "heroes"
const AUTHORED_STARTER_POOL := "starter_pool"
const AUTHORED_SCHEMA_VERSION := 1
const AUTHORED_SPRITE_FRAME := Vector2i(48, 48)
const AUTHORED_ANCHOR := Vector2i(24, 46)
const AUTHORED_MAX_FPS := 30
const AUTHORED_MIN_FPS := 1
const AUTHORED_RARITIES := ["N", "R", "SR", "SSR"]
const AUTHORED_IDENTITY_SPECS := {
	"portrait": Vector2i(64, 64),
	"card": Vector2i(96, 128),
	"full_art": Vector2i(128, 192),
	"icon": Vector2i(24, 24),
}
# Этап H2 (концепт-пакет владельца): full_art — полноценная иллюстрация с гибкими
# пропорциями. Минимум 128x128 / максимум 1024x1024, соотношение сторон 0.5..2.0
# (H1-эталон 128x192 остаётся валидным; Магнус H2 — 480x519 из исходника 1206x1305).
const AUTHORED_FULL_ART_MIN := Vector2i(128, 128)
const AUTHORED_FULL_ART_MAX := Vector2i(1024, 1024)
const AUTHORED_FULL_ART_MIN_ASPECT := 0.5
const AUTHORED_FULL_ART_MAX_ASPECT := 2.0
# Этап H2: опциональные мета-поля authored-героя (обратно-совместимы).
const AUTHORED_ELEMENTS := ["light", "dark", "fire", "frost", "nature", "arcane", "neutral"]
const AUTHORED_ROLES := ["tank", "support", "damage", "control", "healer", "scout"]
const AUTHORED_STARS_MIN := 1
const AUTHORED_STARS_MAX := 6
const AUTHORED_ANIMATION_NAMES := ["idle", "walk", "attack", "skill", "hurt", "death"]
const AUTHORED_ANIMATION_SPECS := {
	"idle": {"min_frames": 4, "loop": true},
	"walk": {"min_frames": 6, "loop": true},
	"attack": {"min_frames": 5, "loop": false},
	"skill": {"min_frames": 6, "loop": false},
	"hurt": {"min_frames": 2, "loop": false},
	"death": {"min_frames": 5, "loop": false},
}
const AUTHORED_BATTLE_SITUATIONS := ["battle_start", "ally_hurt", "low_hp", "skill_use", "victory", "defeat"]
const AUTHORED_HERO_FIELDS := [
	"schema_version", "kind", "id", "name", "title", "class", "rarity", "hp", "attack", "defense",
	"rpg", "life", "identity", "behavior", "assets", "costumes",
	"stars", "element", "roles",
]
const AUTHORED_HERO_REQUIRED := [
	"schema_version", "kind", "id", "name", "title", "class", "rarity", "hp", "attack", "defense",
	"rpg", "life", "identity", "behavior", "assets",
]
const AUTHORED_IDENTITY_FIELDS := [
	"origin", "affiliation", "biography", "history", "personality_summary", "appearance", "starting_abilities",
]
const AUTHORED_IDENTITY_REQUIRED := [
	"biography", "history", "personality_summary", "appearance", "starting_abilities",
]
const AUTHORED_APPEARANCE_FIELDS := ["height_cm", "build", "hair", "eyes", "feature", "palette"]
const AUTHORED_APPEARANCE_REQUIRED := ["height_cm", "build", "hair", "eyes", "feature", "palette"]
const AUTHORED_STARTING_FIELDS := ["spells", "abilities", "signature_techniques", "equipment", "inventory"]
const AUTHORED_STARTING_REQUIRED := ["spells", "abilities", "signature_techniques", "equipment", "inventory"]
const AUTHORED_SIGNATURE_FIELDS := ["name", "type", "id", "description"]
const AUTHORED_BEHAVIOR_FIELDS := [
	"role", "temperament", "decision_style", "combat_priorities", "preferred_activities",
	"initiative_bias", "refusal_triggers", "battle_lines",
]
const AUTHORED_BEHAVIOR_REQUIRED := [
	"role", "temperament", "decision_style", "combat_priorities", "preferred_activities",
	"initiative_bias", "refusal_triggers", "battle_lines",
]
const AUTHORED_ASSETS_FIELDS := ["identity", "sprites_dir", "animations", "audio", "dialogue"]
const AUTHORED_EXPECTED_SPRITES_DIR := "sprites"
const AUTHORED_EXPECTED_ANIMATIONS := "animations/animations.json"
const AUTHORED_EXPECTED_VOICE_DIR := "audio/voice"
const AUTHORED_EXPECTED_EFFECTS_DIR := "audio/effects"
const AUTHORED_EXPECTED_INTRODUCTION := "dialogue/introduction.json"
const AUTHORED_EXPECTED_PERSONAL_STORY := "dialogue/personal_story.json"
const AUTHORED_ANIMATION_MANIFEST_FIELDS := ["schema_version", "hero_id", "frame_size", "anchor", "animations", "note"]
const AUTHORED_ANIMATION_ENTRY_FIELDS := ["fps", "loop", "frames", "events"]
const AUTHORED_EVENT_FIELDS := ["frame", "type", "name"]
const AUTHORED_STARTER_POOL_FIELDS := ["schema_version", "kind", "note", "heroes"]
const AUTHORED_PNG_SIGNATURE: Array[int] = [137, 80, 78, 71, 13, 10, 26, 10]

const SUPPORTED_SCHEMA_VERSION := 1
const MAX_PARTY_SIZE := 5
const MAX_TEMPLATE_COUNT := 40
const REQUIRED_STRING_FIELDS := ["id", "name", "class", "rarity"]
const REQUIRED_NUMERIC_FIELDS := ["hp", "attack", "defense"]

var last_error := ""
var _life_model := CharacterLifeModel.new()
var _rpg_loader = RpgCatalogLoader.new()
var _rpg_model := RpgProfileModel.new()
var _rpg_catalogs: Dictionary = {}
var _rpg_catalogs_error := ""

func load_starting_party(path: String = DEFAULT_PATH) -> Array[Dictionary]:
	return _load_heroes(path, MAX_PARTY_SIZE, "стартовом отряде")

# Шаблоны героев для призыва (Gacha): тот же формат и валидация, что и у
# стартового отряда, но без ограничения в 5 героев.
func load_hero_templates(path: String) -> Array[Dictionary]:
	return _load_heroes(path, MAX_TEMPLATE_COUNT, "каталоге шаблонов")

func _load_heroes(path: String, max_count: int, list_label: String) -> Array[Dictionary]:
	last_error = ""
	if not FileAccess.file_exists(path):
		return _fail("файл контента не найден: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("не удалось открыть файл контента: %s (код %d)" % [path, FileAccess.get_open_error()])
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return _fail("ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()])
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("корень файла героев должен быть объектом")
	var root: Dictionary = data
	var version_value: Variant = root.get("schema_version", null)
	if not _is_integral_number(version_value):
		return _fail("отсутствует или некорректна schema_version")
	if int(version_value) != SUPPORTED_SCHEMA_VERSION:
		return _fail("неподдерживаемая schema_version: %d" % int(version_value))
	var raw_heroes: Variant = root.get("heroes", null)
	if typeof(raw_heroes) != TYPE_ARRAY:
		return _fail("поле heroes отсутствует или не является массивом")
	var raw_array: Array = raw_heroes
	if raw_array.is_empty():
		return _fail("список героев пуст")
	if raw_array.size() > max_count:
		return _fail("в %s больше %d героев" % [list_label, max_count])
	var result: Array[Dictionary] = []
	var seen_ids := {}
	for index in range(raw_array.size()):
		var hero_result := _normalize_hero(raw_array[index], index)
		if not bool(hero_result["ok"]):
			return _fail(String(hero_result["error"]))
		var hero: Dictionary = hero_result["hero"]
		var hero_id := String(hero["id"])
		if seen_ids.has(hero_id):
			return _fail("дублирующийся id героя: %s" % hero_id)
		seen_ids[hero_id] = true
		result.append(hero)
	return result

func _normalize_hero(raw: Variant, index: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "герой #%d не является объектом" % (index + 1), "hero": {}}
	var source: Dictionary = raw
	for field in REQUIRED_STRING_FIELDS:
		if not source.has(field) or typeof(source[field]) != TYPE_STRING or String(source[field]).strip_edges().is_empty():
			return {"ok": false, "error": "у героя #%d поле %s должно быть непустой строкой" % [index + 1, field], "hero": {}}
	for field in REQUIRED_NUMERIC_FIELDS:
		if not source.has(field) or not _is_integral_number(source[field]):
			return {"ok": false, "error": "у героя #%d поле %s должно быть целым числом" % [index + 1, field], "hero": {}}
	var hp := int(source["hp"])
	var attack := int(source["attack"])
	var defense := int(source["defense"])
	if hp < 1:
		return {"ok": false, "error": "у героя #%d hp должен быть не меньше 1" % (index + 1), "hero": {}}
	if attack < 0 or defense < 0:
		return {"ok": false, "error": "у героя #%d отрицательные характеристики" % (index + 1), "hero": {}}
	var hero_id := String(source["id"]).strip_edges()
	var life_result := _life_model.validate(source.get("life", null), hero_id)
	if not bool(life_result["ok"]):
		return {"ok": false, "error": "у героя #%d некорректные данные личности: %s" % [index + 1, String(life_result["error"])], "hero": {}}
	var rpg_result := _normalize_rpg(source, hero_id, index)
	if not bool(rpg_result["ok"]):
		return {"ok": false, "error": String(rpg_result["error"]), "hero": {}}
	var hero := {
		"id": hero_id,
		"name": String(source["name"]).strip_edges(),
		"class": String(source["class"]).strip_edges(),
		"rarity": String(source["rarity"]).strip_edges(),
		"level": 1,
		"hp": hp,
		"max_hp": hp,
		"attack": attack,
		"defense": defense,
		"alive": true,
		"xp": 0,
		"life": life_result["life"]
	}
	if not (rpg_result["rpg"] as Dictionary).is_empty():
		hero["rpg"] = rpg_result["rpg"]
	return {"ok": true, "error": "", "hero": hero}

func _normalize_rpg(source: Dictionary, hero_id: String, index: int) -> Dictionary:
	if not source.has("rpg") or source["rpg"] == null:
		return {"ok": true, "rpg": {}}
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		return {"ok": false, "error": "у героя #%d не удалось загрузить RPG-каталоги: %s" % [index + 1, _rpg_catalogs_error], "rpg": {}}
	var result: Dictionary = _rpg_model.validate(source["rpg"], catalogs, 1, "герой #%d (%s) rpg" % [index + 1, hero_id])
	if not bool(result["ok"]):
		return {"ok": false, "error": String(result["error"]), "rpg": {}}
	return {"ok": true, "rpg": result["profile"]}

func _get_rpg_catalogs() -> Dictionary:
	# Cache only successful catalog loads; a failed load is retried on the next call.
	if not _rpg_catalogs.is_empty():
		return _rpg_catalogs
	var loaded: Dictionary = _rpg_loader.load_all()
	if loaded.is_empty():
		_rpg_catalogs_error = _rpg_loader.last_error
		return {}
	_rpg_catalogs = loaded
	_rpg_catalogs_error = ""
	return _rpg_catalogs

func _is_integral_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _fail(message: String) -> Array[Dictionary]:
	last_error = message
	push_warning("Hero content error: %s" % message)
	return []

# =============================================================================
# Авторские герои: content/heroes/<id>/ (этап H1, docs/AUTHORED_HEROES.md)
# =============================================================================

## Детерминированный выбор id героя из стартового пула по seed новой игры.
## Пул из одного героя всегда возвращает его; пул из 2+ героев использует
## SeedPolicy.starter_pool_index (одинаковый seed — один и тот же герой).
func select_starter_hero_id(pool_ids: Array, seed_value: int) -> String:
	if pool_ids.is_empty():
		return ""
	var ids: Array[String] = []
	for raw_id in pool_ids:
		if typeof(raw_id) == TYPE_STRING:
			var text := String(raw_id).strip_edges()
			if not text.is_empty():
				ids.append(text)
	if ids.is_empty():
		return ""
	if ids.size() == 1:
		return ids[0]
	var index := SeedPolicy.starter_pool_index(seed_value, ids.size())
	if index < 0 or index >= ids.size():
		index = 0
	return ids[index]

## Преобразует authored-героя (hero.json) в runtime-запись героя, совместимую
## с GameSession, сохранениями (SaveManager/SaveApplier), CharacterLifeModel и
## RPG-каталогами. Валидирует данные и ссылки (без файлового I/O по PNG/WAV —
## экспортированная сборка хранит их импортированными ресурсами, см.
## docs/AUTHORED_HEROES.md §6); при ошибке возвращает {ok:false, error, errors, hero:{}}.
## Полная проверка файлов/размеров/кадров/аудио — validate_authored_hero(..., true)
## в CLI `tools/validate_content.gd`, ContentRegistry.validate_all и тестах.
func authored_hero_to_runtime(entity: Dictionary, base_dir: String, catalogs: Dictionary) -> Dictionary:
	var hero_id := String(entity.get("id", "")).strip_edges()
	if catalogs.is_empty():
		return {"ok": false, "error": "RPG-каталоги недоступны для authored-героя: %s" % hero_id, "errors": [], "hero": {}}
	var errors := validate_authored_hero(base_dir, hero_id, entity, catalogs, false)
	if not errors.is_empty():
		var first: Dictionary = errors[0]
		return {"ok": false, "error": String(first.get("message", "некорректный authored-герой")), "errors": errors, "hero": {}}
	var life_result: Dictionary = _life_model.validate(entity.get("life", null), hero_id)
	var rpg_result: Dictionary = _rpg_model.validate(entity.get("rpg", null), catalogs, 1, "герой %s rpg" % hero_id)
	if not bool(life_result["ok"]) or not bool(rpg_result["ok"]):
		return {"ok": false, "error": "не удалось нормализовать life/rpg authored-героя %s" % hero_id, "errors": errors, "hero": {}}
	var hp := int(entity["hp"])
	var identity: Dictionary = entity["identity"]
	var appearance_src: Dictionary = identity["appearance"]
	var hero := {
		"id": hero_id,
		"name": String(entity["name"]).strip_edges(),
		"title": String(entity["title"]).strip_edges(),
		"class": String(entity["class"]).strip_edges(),
		"rarity": String(entity["rarity"]).strip_edges(),
		"level": 1,
		"hp": hp,
		"max_hp": hp,
		"attack": int(entity["attack"]),
		"defense": int(entity["defense"]),
		"alive": true,
		"xp": 0,
		"life": (life_result["life"] as Dictionary).duplicate(true),
		"rpg": (rpg_result["profile"] as Dictionary).duplicate(true),
		"appearance": {
			"hair": String(appearance_src.get("hair", "")),
			"eyes": String(appearance_src.get("eyes", "")),
			"build": String(appearance_src.get("build", "")),
			"feature": String(appearance_src.get("feature", "")),
			"height_cm": int(appearance_src.get("height_cm", 170)),
		},
		"content_source": "authored",
	}
	if entity.has("stars"):
		hero["stars"] = int(entity["stars"])
	if entity.has("element"):
		hero["element"] = String(entity["element"]).strip_edges()
	if entity.has("roles"):
		hero["roles"] = _normalized_roles(entity.get("roles", []))
	return {"ok": true, "error": "", "errors": [], "hero": hero}

## Нормализованный список ролей authored-героя (trim, только строки, без дублей).
func _normalized_roles(raw: Variant) -> Array:
	if typeof(raw) != TYPE_ARRAY:
		return []
	var result: Array = []
	for item in (raw as Array):
		if typeof(item) != TYPE_STRING:
			continue
		var role_text := String(item).strip_edges()
		if not role_text.is_empty() and not result.has(role_text):
			result.append(role_text)
	return result

## View-модель authored-героя для UI (пути ресурсов разрешены относительно
## base_dir; жёстких путей в игровых системах нет). Возвращает {available:false}
## для героев без authored-контента (legacy h001..h005, g101..g119, hero_<hex>).
func build_authored_hero_view(entity: Dictionary, base_dir: String) -> Dictionary:
	var hero_id := String(entity.get("id", "")).strip_edges()
	if hero_id.is_empty():
		return {"available": false}
	var hero_dir := _authored_hero_dir(base_dir, hero_id)
	var identity_paths := {}
	var appearance := {}
	var assets: Dictionary = {}
	var raw_assets: Variant = entity.get("assets", null)
	if typeof(raw_assets) == TYPE_DICTIONARY:
		assets = raw_assets
	var raw_identity: Variant = assets.get("identity", null)
	if typeof(raw_identity) == TYPE_DICTIONARY:
		for key in AUTHORED_IDENTITY_SPECS.keys():
			var rel := String((raw_identity as Dictionary).get(String(key), "")).strip_edges()
			if _is_safe_relative_path(rel):
				identity_paths[String(key)] = hero_dir.path_join(rel)
	var raw_entity_identity: Variant = entity.get("identity", null)
	if typeof(raw_entity_identity) == TYPE_DICTIONARY:
		var raw_appearance: Variant = (raw_entity_identity as Dictionary).get("appearance", null)
		if typeof(raw_appearance) == TYPE_DICTIONARY:
			appearance = (raw_appearance as Dictionary).duplicate(true)
	var animations := {}
	var frame_size := {"width": AUTHORED_SPRITE_FRAME.x, "height": AUTHORED_SPRITE_FRAME.y}
	var anchor := {"x": AUTHORED_ANCHOR.x, "y": AUTHORED_ANCHOR.y}
	var frame_size_value: Vector2i = AUTHORED_SPRITE_FRAME
	var animations_rel := String(assets.get("animations", "")).strip_edges()
	if _is_safe_relative_path(animations_rel):
		var manifest_read := _read_json_file(hero_dir.path_join(animations_rel))
		if bool(manifest_read["ok"]) and typeof(manifest_read["data"]) == TYPE_DICTIONARY:
			var manifest: Dictionary = manifest_read["data"]
			var raw_frame_size: Variant = manifest.get("frame_size", null)
			if typeof(raw_frame_size) == TYPE_DICTIONARY:
				var fw := int((raw_frame_size as Dictionary).get("width", frame_size_value.x))
				var fh := int((raw_frame_size as Dictionary).get("height", frame_size_value.y))
				frame_size = {"width": fw, "height": fh}
				frame_size_value = Vector2i(fw, fh)
			var raw_frame_anchor: Variant = manifest.get("anchor", null)
			if typeof(raw_frame_anchor) == TYPE_DICTIONARY:
				anchor = {
					"x": int((raw_frame_anchor as Dictionary).get("x", AUTHORED_ANCHOR.x)),
					"y": int((raw_frame_anchor as Dictionary).get("y", AUTHORED_ANCHOR.y)),
				}
			var raw_animations: Variant = manifest.get("animations", null)
			if typeof(raw_animations) == TYPE_DICTIONARY:
				for raw_name in (raw_animations as Dictionary).keys():
					var entry_value: Variant = (raw_animations as Dictionary)[raw_name]
					if typeof(entry_value) != TYPE_DICTIONARY:
						continue
					var entry: Dictionary = entry_value
					var frames: Array = []
					var raw_frames: Variant = entry.get("frames", [])
					if typeof(raw_frames) == TYPE_ARRAY:
						for raw_frame in (raw_frames as Array):
							if typeof(raw_frame) == TYPE_STRING and _is_safe_relative_path(String(raw_frame)):
								frames.append(hero_dir.path_join(String(raw_frame)))
					var events: Array = []
					var raw_events: Variant = entry.get("events", [])
					if typeof(raw_events) == TYPE_ARRAY:
						events = (raw_events as Array).duplicate(true)
					animations[String(raw_name)] = {
						"fps": maxi(1, int(entry.get("fps", 8))),
						"loop": bool(entry.get("loop", false)),
						"frames": frames,
						"events": events,
					}
	var dialogue_titles := {}
	var raw_dialogue: Variant = assets.get("dialogue", null)
	if typeof(raw_dialogue) == TYPE_DICTIONARY:
		for key in ["introduction", "personal_story"]:
			var rel := String((raw_dialogue as Dictionary).get(key, "")).strip_edges()
			if not _is_safe_relative_path(rel):
				continue
			var dialogue_read := _read_json_file(hero_dir.path_join(rel))
			if bool(dialogue_read["ok"]) and typeof(dialogue_read["data"]) == TYPE_DICTIONARY:
				dialogue_titles[key] = String((dialogue_read["data"] as Dictionary).get("title", ""))
	return {
		"available": true,
		"hero_id": hero_id,
		"name": String(entity.get("name", "")).strip_edges(),
		"title": String(entity.get("title", "")).strip_edges(),
		"class": String(entity.get("class", "")).strip_edges(),
		"rarity": String(entity.get("rarity", "")).strip_edges(),
		"stars": int(entity.get("stars", 0)) if _is_integral_number(entity.get("stars", 0)) else 0,
		"element": String(entity.get("element", "")).strip_edges() if typeof(entity.get("element", null)) == TYPE_STRING else "",
		"roles": _normalized_roles(entity.get("roles", [])),
		"identity": identity_paths,
		"appearance": appearance,
		"animations": animations,
		"frame_size": frame_size,
		"anchor": anchor,
		"dialogue_titles": dialogue_titles,
		"hero_dir": hero_dir,
	}

## Разрешение относительного пути ресурса authored-героя (без выхода из папки героя).
func resolve_authored_asset_path(base_dir: String, hero_id: String, relative: String) -> String:
	if not _is_valid_slug(hero_id):
		return ""
	var rel := relative.strip_edges()
	if not _is_safe_relative_path(rel):
		return ""
	return _authored_hero_dir(base_dir, hero_id).path_join(rel)

## Полная валидация authored-героя (схема hero.json, ссылки RPG, личность,
## ресурсы identity, кадры/манифест анимаций, аудио, диалоги, костюмы).
## Возвращает массив структурированных ошибок ([] — чисто).
## `check_assets = false` — только данные/структура/ссылки без файлового I/O
## (используется runtime-конвертацией в экспортированной сборке, где PNG/WAV
## упакованы импортированными ресурсами; полная проверка файлов — CLI/валидатор/тесты).
func validate_authored_hero(base_dir: String, hero_id: String, entity: Dictionary, catalogs: Dictionary, check_assets: bool = true) -> Array:
	var errors: Array = []
	var hero_dir := _authored_hero_dir(base_dir, hero_id)
	var hero_file := hero_dir.path_join("hero.json")
	if not _is_valid_slug(hero_id):
		errors.append(_ae("bad_id", hero_id, hero_file, "id", "Некорректный id authored-героя: '%s'" % hero_id, "id: [a-z0-9_]+, до 64 символов"))
		return errors
	_check_fields(entity, AUTHORED_HERO_FIELDS, AUTHORED_HERO_REQUIRED, hero_id, hero_file, "", errors)
	if entity.has("schema_version"):
		if not _is_integral_number(entity["schema_version"]) or int(entity["schema_version"]) != AUTHORED_SCHEMA_VERSION:
			errors.append(_ae("schema_version_unsupported", hero_id, hero_file, "schema_version", "authored hero.json: поддерживается schema_version %d" % AUTHORED_SCHEMA_VERSION, ""))
	if entity.has("kind") and String(entity.get("kind", "")) != "hero":
		errors.append(_ae("bad_type", hero_id, hero_file, "kind", "kind authored-героя должен быть 'hero'", ""))
	if String(entity.get("id", "")).strip_edges() != hero_id:
		errors.append(_ae("bad_id", hero_id, hero_file, "id", "id героя '%s' не совпадает с id в индексе '%s'" % [String(entity.get("id", "")), hero_id], ""))
	for field_name in ["name", "title", "class"]:
		if typeof(entity.get(field_name, null)) != TYPE_STRING or String(entity.get(field_name, "")).strip_edges().is_empty():
			errors.append(_ae("bad_type", hero_id, hero_file, field_name, "Поле %s должно быть непустой строкой" % field_name, ""))
	if typeof(entity.get("rarity", null)) != TYPE_STRING or not AUTHORED_RARITIES.has(String(entity.get("rarity", "")).strip_edges()):
		errors.append(_ae("bad_type", hero_id, hero_file, "rarity", "Редкость должна быть одной из: %s" % str(AUTHORED_RARITIES), ""))
	for stat_name in ["hp", "attack", "defense"]:
		if not _is_integral_number(entity.get(stat_name, null)):
			errors.append(_ae("bad_type", hero_id, hero_file, stat_name, "Поле %s должно быть целым числом" % stat_name, ""))
			continue
		var stat_value := int(entity[stat_name])
		if stat_name == "hp" and stat_value < 1:
			errors.append(_ae("bad_value", hero_id, hero_file, stat_name, "hp должен быть не меньше 1", ""))
		if (stat_name == "attack" or stat_name == "defense") and stat_value < 0:
			errors.append(_ae("bad_value", hero_id, hero_file, stat_name, "%s не может быть отрицательным" % stat_name, ""))

	var normalized_rpg: Dictionary = {}
	var rpg_valid := false
	var raw_rpg: Variant = entity.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY:
		errors.append(_ae("missing_field", hero_id, hero_file, "rpg", "У authored-героя отсутствует блок rpg", "Скопируйте rpg-профиль из RPG-каталогов"))
	elif catalogs.is_empty():
		errors.append(_ae("rpg_catalogs_unavailable", hero_id, hero_file, "rpg", "RPG-каталоги недоступны для проверки rpg", "Проверьте data/rpg/*"))
	else:
		var rpg_result: Dictionary = _rpg_model.validate(raw_rpg, catalogs, 1, "герой %s rpg" % hero_id)
		if not bool(rpg_result["ok"]):
			errors.append(_ae("invalid_rpg", hero_id, hero_file, "rpg", String(rpg_result["error"]), "Исправьте rpg по каталогам data/rpg/*"))
		else:
			rpg_valid = true
			normalized_rpg = rpg_result["profile"]
			var class_id := String(normalized_rpg.get("class_id", ""))
			var class_title := _catalog_entry_name(catalogs, "classes", class_id)
			if not class_title.is_empty() and class_title != String(entity.get("class", "")).strip_edges():
				errors.append(_ae("class_label_mismatch", hero_id, hero_file, "class", "Поле class '%s' не совпадает с названием класса '%s' (%s)" % [String(entity.get("class", "")), class_title, class_id], "Приведите class к названию из data/rpg/classes.json"))

	var raw_life: Variant = entity.get("life", null)
	if typeof(raw_life) != TYPE_DICTIONARY:
		errors.append(_ae("missing_field", hero_id, hero_file, "life", "У authored-героя отсутствует блок life", "Задайте характер/цели/состояние по CharacterLifeModel"))
	else:
		var life_result: Dictionary = _life_model.validate(raw_life, hero_id)
		if not bool(life_result["ok"]):
			errors.append(_ae("invalid_life", hero_id, hero_file, "life", String(life_result["error"]), "Исправьте life по docs/CHARACTER_LIFE_SYSTEM.md"))
		else:
			var normalized_life: Dictionary = life_result["life"]
			var personality: Dictionary = normalized_life.get("personality", {})
			if String(personality.get("bio", "")).strip_edges().is_empty():
				errors.append(_ae("missing_authored_personality", hero_id, hero_file, "life.personality.bio", "У authored-героя должна быть авторская биография личности (life.personality.bio)", ""))

	var raw_identity: Variant = entity.get("identity", null)
	if typeof(raw_identity) != TYPE_DICTIONARY:
		errors.append(_ae("missing_field", hero_id, hero_file, "identity", "У authored-героя отсутствует блок identity", ""))
	else:
		_validate_identity(raw_identity, hero_id, hero_file, catalogs, rpg_valid, normalized_rpg, errors)

	var raw_behavior: Variant = entity.get("behavior", null)
	if typeof(raw_behavior) != TYPE_DICTIONARY:
		errors.append(_ae("missing_field", hero_id, hero_file, "behavior", "У authored-героя отсутствует блок behavior", ""))
	else:
		_validate_behavior(raw_behavior, hero_id, hero_file, errors)

	var raw_assets: Variant = entity.get("assets", null)
	if typeof(raw_assets) != TYPE_DICTIONARY:
		errors.append(_ae("missing_field", hero_id, hero_file, "assets", "У authored-героя отсутствует блок assets", ""))
	else:
		_validate_assets(raw_assets, hero_dir, hero_id, hero_file, errors, check_assets)

	if entity.has("costumes"):
		_validate_costumes(entity["costumes"], hero_dir, hero_id, hero_file, errors, check_assets)
	_validate_hero_meta(entity, hero_id, hero_file, errors)
	return errors

# Опциональные мета-поля authored-героя (этап H2): звёзды редкости, стихия, роли.
func _validate_hero_meta(entity: Dictionary, hero_id: String, hero_file: String, errors: Array) -> void:
	if entity.has("stars"):
		var raw_stars: Variant = entity["stars"]
		if not _is_integral_number(raw_stars) or int(raw_stars) < AUTHORED_STARS_MIN or int(raw_stars) > AUTHORED_STARS_MAX:
			errors.append(_ae("bad_value", hero_id, hero_file, "stars", "stars должен быть целым в диапазоне %d..%d" % [AUTHORED_STARS_MIN, AUTHORED_STARS_MAX], ""))
	if entity.has("element"):
		var raw_element: Variant = entity["element"]
		if typeof(raw_element) != TYPE_STRING or not AUTHORED_ELEMENTS.has(String(raw_element).strip_edges()):
			errors.append(_ae("bad_value", hero_id, hero_file, "element", "element должен быть одним из: %s" % str(AUTHORED_ELEMENTS), ""))
	if entity.has("roles"):
		var raw_roles: Variant = entity["roles"]
		if typeof(raw_roles) != TYPE_ARRAY or (raw_roles as Array).is_empty() or (raw_roles as Array).size() > 3:
			errors.append(_ae("bad_value", hero_id, hero_file, "roles", "roles должен быть массивом из 1..3 ролей: %s" % str(AUTHORED_ROLES), ""))
		else:
			var seen_roles := {}
			for index in range((raw_roles as Array).size()):
				var raw_role: Variant = (raw_roles as Array)[index]
				if typeof(raw_role) != TYPE_STRING or not AUTHORED_ROLES.has(String(raw_role).strip_edges()):
					errors.append(_ae("bad_value", hero_id, hero_file, "roles[%d]" % index, "Недопустимая роль '%s'; допустимы: %s" % [str(raw_role), str(AUTHORED_ROLES)], ""))
					continue
				var role_text := String(raw_role).strip_edges()
				if seen_roles.has(role_text):
					errors.append(_ae("duplicate_id", hero_id, hero_file, "roles[%d]" % index, "Дублирующаяся роль: %s" % role_text, ""))
				seen_roles[role_text] = true

## Чтение файла стартового пула content/heroes/starter_pool.json.
## Возвращает {ok, error, errors, pool}: структурированные ошибки при отсутствии/битом JSON.
func read_authored_starter_pool(base_dir: String) -> Dictionary:
	var pool_file := String(base_dir).trim_suffix("/").path_join("heroes").path_join(AUTHORED_STARTER_POOL + ".json")
	var read := _read_json_file(pool_file)
	if not bool(read["ok"]):
		var message := String(read["error"])
		return {"ok": false, "error": message, "errors": [_ae(String(read["code"]), AUTHORED_STARTER_POOL, pool_file, "", message, "Создайте content/heroes/starter_pool.json по docs/AUTHORED_HEROES.md")], "pool": {}}
	if typeof(read["data"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "Стартовый пул должен быть объектом", "errors": [_ae("bad_type", AUTHORED_STARTER_POOL, pool_file, "", "Стартовый пул должен быть объектом", "")], "pool": {}}
	return {"ok": true, "error": "", "errors": [], "pool": read["data"]}

## Валидация стартового пула (content/heroes/starter_pool.json).
func validate_starter_pool(base_dir: String, pool: Dictionary, known_hero_ids: Array) -> Array:
	var errors: Array = []
	var pool_file := base_dir.path_join("heroes").path_join(AUTHORED_STARTER_POOL + ".json")
	_check_fields(pool, AUTHORED_STARTER_POOL_FIELDS, ["schema_version", "kind", "heroes"], "", pool_file, "", errors)
	if not pool.has("schema_version") or not _is_integral_number(pool.get("schema_version", null)) or int(pool.get("schema_version", 0)) != AUTHORED_SCHEMA_VERSION:
		errors.append(_ae("schema_version_unsupported", AUTHORED_STARTER_POOL, pool_file, "schema_version", "starter_pool: поддерживается schema_version %d" % AUTHORED_SCHEMA_VERSION, ""))
	if pool.has("kind") and String(pool.get("kind", "")) != AUTHORED_STARTER_POOL:
		errors.append(_ae("bad_type", AUTHORED_STARTER_POOL, pool_file, "kind", "kind стартового пула должен быть '%s'" % AUTHORED_STARTER_POOL, ""))
	var raw_heroes: Variant = pool.get("heroes", null)
	if typeof(raw_heroes) != TYPE_ARRAY:
		errors.append(_ae("bad_type", AUTHORED_STARTER_POOL, pool_file, "heroes", "Поле heroes стартового пула должно быть массивом id", ""))
		return errors
	var heroes_array: Array = raw_heroes
	if heroes_array.is_empty():
		errors.append(_ae("empty_list", AUTHORED_STARTER_POOL, pool_file, "heroes", "Стартовый пул не должен быть пустым", "Добавьте хотя бы одного авторского героя"))
		return errors
	var seen := {}
	for index in range(heroes_array.size()):
		var raw_id: Variant = heroes_array[index]
		var field := "heroes[%d]" % index
		if typeof(raw_id) != TYPE_STRING or not _is_valid_slug(String(raw_id).strip_edges()):
			errors.append(_ae("bad_id", AUTHORED_STARTER_POOL, pool_file, field, "Некорректный id героя в стартовом пуле: %s" % str(raw_id), ""))
			continue
		var hero_id := String(raw_id).strip_edges()
		if seen.has(hero_id):
			errors.append(_ae("duplicate_id", AUTHORED_STARTER_POOL, pool_file, field, "Дублирующийся id героя в стартовом пуле: %s" % hero_id, ""))
			continue
		seen[hero_id] = true
		if not known_hero_ids.has(hero_id):
			errors.append(_ae("unknown_ref", AUTHORED_STARTER_POOL, pool_file, field, "Герой '%s' из стартового пула отсутствует в content/heroes/index.json" % hero_id, "Добавьте героя в индекс или уберите из пула"))
	return errors

# --- Внутренние валидаторы authored-героя -------------------------------------

func _validate_identity(identity: Dictionary, hero_id: String, hero_file: String, catalogs: Dictionary, rpg_valid: bool, normalized_rpg: Dictionary, errors: Array) -> void:
	_check_fields(identity, AUTHORED_IDENTITY_FIELDS, AUTHORED_IDENTITY_REQUIRED, hero_id, hero_file, "identity", errors)
	for field_name in ["origin", "affiliation"]:
		if identity.has(field_name) and (typeof(identity[field_name]) != TYPE_STRING or String(identity[field_name]).strip_edges().is_empty()):
			errors.append(_ae("bad_type", hero_id, hero_file, "identity.%s" % field_name, "Поле identity.%s должно быть непустой строкой" % field_name, ""))
	if typeof(identity.get("biography", null)) != TYPE_STRING or String(identity.get("biography", "")).strip_edges().length() < 40:
		errors.append(_ae("bad_value", hero_id, hero_file, "identity.biography", "identity.biography должна быть авторской биографией (не короче 40 символов)", ""))
	if typeof(identity.get("personality_summary", null)) != TYPE_STRING or String(identity.get("personality_summary", "")).strip_edges().is_empty():
		errors.append(_ae("bad_type", hero_id, hero_file, "identity.personality_summary", "identity.personality_summary должно быть непустой строкой", ""))
	var history_value: Variant = identity.get("history", null)
	if typeof(history_value) != TYPE_ARRAY:
		errors.append(_ae("bad_type", hero_id, hero_file, "identity.history", "identity.history должно быть массивом строк", ""))
	else:
		var history: Array = history_value
		if history.size() < 2 or history.size() > 8:
			errors.append(_ae("bad_value", hero_id, hero_file, "identity.history", "identity.history: от 2 до 8 значимых событий (сейчас %d)" % history.size(), ""))
		for index in range(history.size()):
			var item: Variant = history[index]
			if typeof(item) != TYPE_STRING or String(item).strip_edges().is_empty():
				errors.append(_ae("bad_type", hero_id, hero_file, "identity.history[%d]" % index, "Элемент history должен быть непустой строкой", ""))
	# Внешность (совместима с SaveManager appearance: hair/eyes/build/feature/height_cm)
	var raw_appearance: Variant = identity.get("appearance", null)
	if typeof(raw_appearance) != TYPE_DICTIONARY:
		errors.append(_ae("bad_type", hero_id, hero_file, "identity.appearance", "identity.appearance должно быть объектом", ""))
	else:
		var appearance: Dictionary = raw_appearance
		_check_fields(appearance, AUTHORED_APPEARANCE_FIELDS, AUTHORED_APPEARANCE_REQUIRED, hero_id, hero_file, "identity.appearance", errors)
		for field_name in ["build", "hair", "eyes", "feature"]:
			if typeof(appearance.get(field_name, null)) != TYPE_STRING or String(appearance.get(field_name, "")).strip_edges().is_empty():
				errors.append(_ae("bad_type", hero_id, hero_file, "identity.appearance.%s" % field_name, "identity.appearance.%s должен быть непустой строкой" % field_name, ""))
		var raw_height: Variant = appearance.get("height_cm", null)
		if not _is_integral_number(raw_height) or int(raw_height) < 50 or int(raw_height) > 250:
			errors.append(_ae("bad_value", hero_id, hero_file, "identity.appearance.height_cm", "height_cm должен быть целым в диапазоне 50..250", ""))
		var raw_palette: Variant = appearance.get("palette", null)
		if typeof(raw_palette) != TYPE_ARRAY or (raw_palette as Array).size() < 3 or (raw_palette as Array).size() > 8:
			errors.append(_ae("bad_value", hero_id, hero_file, "identity.appearance.palette", "palette должна содержать от 3 до 8 цветов #rrggbb", ""))
		else:
			var palette: Array = raw_palette
			for index in range(palette.size()):
				var raw_color: Variant = palette[index]
				if typeof(raw_color) != TYPE_STRING or not _is_hex_color(String(raw_color)):
					errors.append(_ae("bad_type", hero_id, hero_file, "identity.appearance.palette[%d]" % index, "Цвет палитры должен быть строкой вида #rrggbb: %s" % str(raw_color), ""))
	# Стартовые способности: согласованы с rpg и существуют в каталогах
	var raw_starting: Variant = identity.get("starting_abilities", null)
	if typeof(raw_starting) != TYPE_DICTIONARY:
		errors.append(_ae("bad_type", hero_id, hero_file, "identity.starting_abilities", "identity.starting_abilities должно быть объектом", ""))
		return
	var starting: Dictionary = raw_starting
	_check_fields(starting, AUTHORED_STARTING_FIELDS, AUTHORED_STARTING_REQUIRED, hero_id, hero_file, "identity.starting_abilities", errors)
	for field_name in ["spells", "abilities"]:
		var list_value: Variant = starting.get(field_name, null)
		if typeof(list_value) != TYPE_ARRAY:
			errors.append(_ae("bad_type", hero_id, hero_file, "identity.starting_abilities.%s" % field_name, "Поле %s должно быть массивом id" % field_name, ""))
			continue
		for index in range((list_value as Array).size()):
			var item: Variant = (list_value as Array)[index]
			if typeof(item) != TYPE_STRING or String(item).strip_edges().is_empty():
				errors.append(_ae("bad_type", hero_id, hero_file, "identity.starting_abilities.%s[%d]" % [field_name, index], "Ожидалась непустая строка id", ""))
	if rpg_valid:
		_compare_starting_abilities(starting, normalized_rpg, hero_id, hero_file, errors)
	var techniques_value: Variant = starting.get("signature_techniques", null)
	if typeof(techniques_value) != TYPE_ARRAY or (techniques_value as Array).is_empty() or (techniques_value as Array).size() > 6:
		errors.append(_ae("bad_value", hero_id, hero_file, "identity.starting_abilities.signature_techniques", "signature_techniques: от 1 до 6 авторских приёмов", ""))
		return
	var known_spells: Array = normalized_rpg.get("known_spells", []) if rpg_valid else []
	var known_abilities: Array = normalized_rpg.get("abilities", []) if rpg_valid else []
	for index in range((techniques_value as Array).size()):
		var raw_tech: Variant = (techniques_value as Array)[index]
		var tech_field := "identity.starting_abilities.signature_techniques[%d]" % index
		if typeof(raw_tech) != TYPE_DICTIONARY:
			errors.append(_ae("bad_type", hero_id, hero_file, tech_field, "Приём должен быть объектом", ""))
			continue
		var tech: Dictionary = raw_tech
		_check_fields(tech, AUTHORED_SIGNATURE_FIELDS, AUTHORED_SIGNATURE_FIELDS, hero_id, hero_file, tech_field, errors)
		for field_name in AUTHORED_SIGNATURE_FIELDS:
			if typeof(tech.get(field_name, null)) != TYPE_STRING or String(tech.get(field_name, "")).strip_edges().is_empty():
				errors.append(_ae("bad_type", hero_id, hero_file, "%s.%s" % [tech_field, field_name], "Поле %s должно быть непустой строкой" % field_name, ""))
		var tech_type := String(tech.get("type", ""))
		var tech_id := String(tech.get("id", "")).strip_edges()
		if tech_type == "ability":
			if not catalogs.is_empty() and not _catalog_has_id(catalogs, "class_abilities", tech_id):
				errors.append(_ae("unknown_ref", hero_id, hero_file, "%s.id" % tech_field, "Способность '%s' отсутствует в каталоге class_abilities" % tech_id, ""))
			if rpg_valid and not known_abilities.has(tech_id):
				errors.append(_ae("unknown_ref", hero_id, hero_file, "%s.id" % tech_field, "Способность '%s' не входит в стартовые способности героя (rpg.abilities)" % tech_id, ""))
		elif tech_type == "spell":
			if not catalogs.is_empty() and not _catalog_has_id(catalogs, "spells", tech_id):
				errors.append(_ae("unknown_ref", hero_id, hero_file, "%s.id" % tech_field, "Заклинание '%s' отсутствует в каталоге spells" % tech_id, ""))
			if rpg_valid and not known_spells.has(tech_id):
				errors.append(_ae("unknown_ref", hero_id, hero_file, "%s.id" % tech_field, "Заклинание '%s' не входит в стартовые заклинания героя (rpg.known_spells)" % tech_id, ""))
		elif not tech_type.is_empty():
			errors.append(_ae("bad_value", hero_id, hero_file, "%s.type" % tech_field, "type приёма должен быть 'ability' или 'spell'", ""))

func _compare_starting_abilities(starting: Dictionary, rpg: Dictionary, hero_id: String, hero_file: String, errors: Array) -> void:
	for pair in [["spells", "known_spells"], ["abilities", "abilities"]]:
		var start_list: Variant = starting.get(pair[0], [])
		var rpg_list: Variant = rpg.get(pair[1], [])
		if typeof(start_list) == TYPE_ARRAY and not _same_id_set(start_list, rpg_list):
			errors.append(_ae("starting_abilities_mismatch", hero_id, hero_file, "identity.starting_abilities.%s" % pair[0], "identity.starting_abilities.%s не совпадает с rpg.%s" % [pair[0], pair[1]], "Синхронизируйте стартовые способности с rpg-профилем"))
	var raw_equipment: Variant = starting.get("equipment", null)
	if typeof(raw_equipment) != TYPE_DICTIONARY or not _same_equipment(raw_equipment, rpg.get("equipment", {})):
		errors.append(_ae("starting_abilities_mismatch", hero_id, hero_file, "identity.starting_abilities.equipment", "identity.starting_abilities.equipment не совпадает с rpg.equipment", ""))
	var raw_inventory: Variant = starting.get("inventory", null)
	if typeof(raw_inventory) != TYPE_ARRAY or not _same_inventory(raw_inventory, rpg.get("inventory", [])):
		errors.append(_ae("starting_abilities_mismatch", hero_id, hero_file, "identity.starting_abilities.inventory", "identity.starting_abilities.inventory не совпадает с rpg.inventory", ""))

func _validate_behavior(behavior: Dictionary, hero_id: String, hero_file: String, errors: Array) -> void:
	_check_fields(behavior, AUTHORED_BEHAVIOR_FIELDS, AUTHORED_BEHAVIOR_REQUIRED, hero_id, hero_file, "behavior", errors)
	for field_name in ["role", "temperament", "decision_style"]:
		if typeof(behavior.get(field_name, null)) != TYPE_STRING or String(behavior.get(field_name, "")).strip_edges().is_empty():
			errors.append(_ae("bad_type", hero_id, hero_file, "behavior.%s" % field_name, "behavior.%s должен быть непустой строкой" % field_name, ""))
	for field_name in ["combat_priorities", "refusal_triggers"]:
		var list_value: Variant = behavior.get(field_name, null)
		if typeof(list_value) != TYPE_ARRAY or (list_value as Array).is_empty():
			errors.append(_ae("bad_value", hero_id, hero_file, "behavior.%s" % field_name, "behavior.%s должен быть непустым массивом строк" % field_name, ""))
			continue
		for index in range((list_value as Array).size()):
			var item: Variant = (list_value as Array)[index]
			if typeof(item) != TYPE_STRING or String(item).strip_edges().is_empty():
				errors.append(_ae("bad_type", hero_id, hero_file, "behavior.%s[%d]" % [field_name, index], "Ожидалась непустая строка", ""))
	var activities_value: Variant = behavior.get("preferred_activities", null)
	if typeof(activities_value) != TYPE_ARRAY or (activities_value as Array).is_empty():
		errors.append(_ae("bad_value", hero_id, hero_file, "behavior.preferred_activities", "behavior.preferred_activities должен быть непустым массивом активностей", ""))
	else:
		for index in range((activities_value as Array).size()):
			var raw_activity: Variant = (activities_value as Array)[index]
			if typeof(raw_activity) != TYPE_STRING or not CharacterLifeModel.ACTIVITY_TYPES.has(String(raw_activity)):
				errors.append(_ae("bad_value", hero_id, hero_file, "behavior.preferred_activities[%d]" % index, "Недопустимая активность '%s'; допустимы: %s" % [str(raw_activity), str(CharacterLifeModel.ACTIVITY_TYPES)], ""))
	var bias_value: Variant = behavior.get("initiative_bias", null)
	if typeof(bias_value) != TYPE_DICTIONARY:
		errors.append(_ae("bad_type", hero_id, hero_file, "behavior.initiative_bias", "behavior.initiative_bias должен быть объектом активность→0..100", ""))
	else:
		for raw_key in (bias_value as Dictionary).keys():
			var key := String(raw_key)
			if not CharacterLifeModel.ACTIVITY_TYPES.has(key):
				errors.append(_ae("bad_type", hero_id, hero_file, "behavior.initiative_bias.%s" % key, "Неизвестная активность в initiative_bias: %s" % key, ""))
				continue
			var raw_score: Variant = (bias_value as Dictionary)[raw_key]
			if not _is_integral_number(raw_score) or int(raw_score) < 0 or int(raw_score) > 100:
				errors.append(_ae("bad_value", hero_id, hero_file, "behavior.initiative_bias.%s" % key, "Значение initiative_bias.%s должно быть целым 0..100" % key, ""))
	var lines_value: Variant = behavior.get("battle_lines", null)
	if typeof(lines_value) != TYPE_ARRAY or (lines_value as Array).is_empty() or (lines_value as Array).size() > 12:
		errors.append(_ae("bad_value", hero_id, hero_file, "behavior.battle_lines", "behavior.battle_lines: от 1 до 12 реплик", ""))
		return
	for index in range((lines_value as Array).size()):
		var raw_line: Variant = (lines_value as Array)[index]
		var line_field := "behavior.battle_lines[%d]" % index
		if typeof(raw_line) != TYPE_DICTIONARY:
			errors.append(_ae("bad_type", hero_id, hero_file, line_field, "Реплика должна быть объектом {situation, text}", ""))
			continue
		var line: Dictionary = raw_line
		_check_fields(line, ["situation", "text"], ["situation", "text"], hero_id, hero_file, line_field, errors)
		var situation := String(line.get("situation", ""))
		if not AUTHORED_BATTLE_SITUATIONS.has(situation):
			errors.append(_ae("bad_value", hero_id, hero_file, "%s.situation" % line_field, "Недопустимая ситуация реплики '%s'; допустимы: %s" % [situation, str(AUTHORED_BATTLE_SITUATIONS)], ""))
		if typeof(line.get("text", null)) != TYPE_STRING or String(line.get("text", "")).strip_edges().is_empty():
			errors.append(_ae("bad_type", hero_id, hero_file, "%s.text" % line_field, "Текст реплики должен быть непустой строкой", ""))

func _validate_assets(assets: Dictionary, hero_dir: String, hero_id: String, hero_file: String, errors: Array, check_files: bool = true) -> void:
	_check_fields(assets, AUTHORED_ASSETS_FIELDS, AUTHORED_ASSETS_FIELDS, hero_id, hero_file, "assets", errors)
	var raw_identity: Variant = assets.get("identity", null)
	if typeof(raw_identity) != TYPE_DICTIONARY:
		errors.append(_ae("bad_type", hero_id, hero_file, "assets.identity", "assets.identity должен быть объектом", ""))
	else:
		var identity_assets: Dictionary = raw_identity
		var identity_keys: Array = AUTHORED_IDENTITY_SPECS.keys()
		_check_fields(identity_assets, identity_keys, identity_keys, hero_id, hero_file, "assets.identity", errors)
		for key in identity_keys:
			var expected_rel := "identity/%s.png" % String(key)
			var actual_rel := String(identity_assets.get(key, "")).strip_edges()
			if actual_rel != expected_rel:
				errors.append(_ae("bad_value", hero_id, hero_file, "assets.identity.%s" % String(key), "Стандарт authored-героя: %s = '%s' (получено '%s')" % [String(key), expected_rel, actual_rel], ""))
				continue
			if not check_files:
				continue
			var expected_size: Vector2i = AUTHORED_IDENTITY_SPECS[key]
			if key == "full_art":
				_validate_png(hero_dir.path_join(expected_rel), expected_size, hero_id, "assets.identity.%s" % String(key), errors, true)
			else:
				_validate_png(hero_dir.path_join(expected_rel), expected_size, hero_id, "assets.identity.%s" % String(key), errors)
	if String(assets.get("sprites_dir", "")).strip_edges() != AUTHORED_EXPECTED_SPRITES_DIR:
		errors.append(_ae("bad_value", hero_id, hero_file, "assets.sprites_dir", "Стандарт authored-героя: sprites_dir = '%s'" % AUTHORED_EXPECTED_SPRITES_DIR, ""))
	if String(assets.get("animations", "")).strip_edges() != AUTHORED_EXPECTED_ANIMATIONS:
		errors.append(_ae("bad_value", hero_id, hero_file, "assets.animations", "Стандарт authored-героя: animations = '%s'" % AUTHORED_EXPECTED_ANIMATIONS, ""))
	var raw_audio: Variant = assets.get("audio", null)
	if typeof(raw_audio) != TYPE_DICTIONARY:
		errors.append(_ae("bad_type", hero_id, hero_file, "assets.audio", "assets.audio должен быть объектом {voice, effects}", ""))
	else:
		var audio: Dictionary = raw_audio
		_check_fields(audio, ["voice", "effects"], ["voice", "effects"], hero_id, hero_file, "assets.audio", errors)
		if String(audio.get("voice", "")).strip_edges() != AUTHORED_EXPECTED_VOICE_DIR:
			errors.append(_ae("bad_value", hero_id, hero_file, "assets.audio.voice", "Стандарт authored-героя: voice = '%s'" % AUTHORED_EXPECTED_VOICE_DIR, ""))
		if String(audio.get("effects", "")).strip_edges() != AUTHORED_EXPECTED_EFFECTS_DIR:
			errors.append(_ae("bad_value", hero_id, hero_file, "assets.audio.effects", "Стандарт authored-героя: effects = '%s'" % AUTHORED_EXPECTED_EFFECTS_DIR, ""))
	if check_files:
		_validate_audio_dir(hero_dir.path_join(AUTHORED_EXPECTED_VOICE_DIR), hero_id, "assets.audio.voice", errors)
		_validate_audio_dir(hero_dir.path_join(AUTHORED_EXPECTED_EFFECTS_DIR), hero_id, "assets.audio.effects", errors)
	var raw_dialogue: Variant = assets.get("dialogue", null)
	if typeof(raw_dialogue) != TYPE_DICTIONARY:
		errors.append(_ae("bad_type", hero_id, hero_file, "assets.dialogue", "assets.dialogue должен быть объектом {introduction, personal_story}", ""))
	else:
		var dialogue: Dictionary = raw_dialogue
		_check_fields(dialogue, ["introduction", "personal_story"], ["introduction", "personal_story"], hero_id, hero_file, "assets.dialogue", errors)
		if String(dialogue.get("introduction", "")).strip_edges() != AUTHORED_EXPECTED_INTRODUCTION:
			errors.append(_ae("bad_value", hero_id, hero_file, "assets.dialogue.introduction", "Стандарт authored-героя: introduction = '%s'" % AUTHORED_EXPECTED_INTRODUCTION, ""))
		if String(dialogue.get("personal_story", "")).strip_edges() != AUTHORED_EXPECTED_PERSONAL_STORY:
			errors.append(_ae("bad_value", hero_id, hero_file, "assets.dialogue.personal_story", "Стандарт authored-героя: personal_story = '%s'" % AUTHORED_EXPECTED_PERSONAL_STORY, ""))
		if check_files:
			_validate_dialogue(hero_dir.path_join(AUTHORED_EXPECTED_INTRODUCTION), "introduction", hero_id, "assets.dialogue.introduction", errors)
			_validate_dialogue(hero_dir.path_join(AUTHORED_EXPECTED_PERSONAL_STORY), "personal_story", hero_id, "assets.dialogue.personal_story", errors)
	if check_files:
		_validate_animations(hero_dir, hero_id, errors)
		_validate_asset_tree(hero_dir, hero_id, hero_file, errors)

func _validate_animations(hero_dir: String, hero_id: String, errors: Array) -> void:
	var manifest_path := hero_dir.path_join(AUTHORED_EXPECTED_ANIMATIONS)
	var read := _read_json_file(manifest_path)
	if not bool(read["ok"]):
		errors.append(_ae(String(read["code"]), hero_id, manifest_path, "assets.animations", String(read["error"]), "Создайте анимационный манифест"))
		return
	if typeof(read["data"]) != TYPE_DICTIONARY:
		errors.append(_ae("bad_type", hero_id, manifest_path, "animations", "Манифест анимаций должен быть объектом", ""))
		return
	var manifest: Dictionary = read["data"]
	_check_fields(manifest, AUTHORED_ANIMATION_MANIFEST_FIELDS, ["schema_version", "hero_id", "frame_size", "anchor", "animations"], hero_id, manifest_path, "", errors)
	if not _is_integral_number(manifest.get("schema_version", null)) or int(manifest.get("schema_version", 0)) != AUTHORED_SCHEMA_VERSION:
		errors.append(_ae("schema_version_unsupported", hero_id, manifest_path, "schema_version", "animations.json: поддерживается schema_version %d" % AUTHORED_SCHEMA_VERSION, ""))
	if String(manifest.get("hero_id", "")).strip_edges() != hero_id:
		errors.append(_ae("bad_id", hero_id, manifest_path, "hero_id", "hero_id манифеста '%s' не совпадает с id героя" % String(manifest.get("hero_id", "")), ""))
	var actual_frame := Vector2i(0, 0)
	var raw_frame_size: Variant = manifest.get("frame_size", null)
	if typeof(raw_frame_size) != TYPE_DICTIONARY:
		errors.append(_ae("bad_type", hero_id, manifest_path, "frame_size", "frame_size должен быть объектом {width, height}", ""))
	else:
		var fs: Dictionary = raw_frame_size
		_check_fields(fs, ["width", "height"], ["width", "height"], hero_id, manifest_path, "frame_size", errors)
		if _is_integral_number(fs.get("width", null)) and _is_integral_number(fs.get("height", null)):
			actual_frame = Vector2i(int(fs["width"]), int(fs["height"]))
		if actual_frame != AUTHORED_SPRITE_FRAME:
			errors.append(_ae("bad_value", hero_id, manifest_path, "frame_size", "Стандарт authored-героя: кадр %dx%d (получено %dx%d)" % [AUTHORED_SPRITE_FRAME.x, AUTHORED_SPRITE_FRAME.y, actual_frame.x, actual_frame.y], ""))
	var raw_anchor: Variant = manifest.get("anchor", null)
	if typeof(raw_anchor) != TYPE_DICTIONARY:
		errors.append(_ae("bad_type", hero_id, manifest_path, "anchor", "anchor должен быть объектом {x, y} — точка привязки (ступни) в кадре", ""))
	else:
		var anchor: Dictionary = raw_anchor
		_check_fields(anchor, ["x", "y"], ["x", "y"], hero_id, manifest_path, "anchor", errors)
		if not _is_integral_number(anchor.get("x", null)) or not _is_integral_number(anchor.get("y", null)):
			errors.append(_ae("bad_type", hero_id, manifest_path, "anchor", "anchor.x/anchor.y должны быть целыми", ""))
		else:
			var ax := int(anchor["x"])
			var ay := int(anchor["y"])
			if ax != AUTHORED_ANCHOR.x or ay != AUTHORED_ANCHOR.y:
				errors.append(_ae("bad_value", hero_id, manifest_path, "anchor", "Стандарт authored-героя: anchor = (%d, %d) внутри кадра %dx%d" % [AUTHORED_ANCHOR.x, AUTHORED_ANCHOR.y, AUTHORED_SPRITE_FRAME.x, AUTHORED_SPRITE_FRAME.y], ""))
	var raw_animations: Variant = manifest.get("animations", null)
	if typeof(raw_animations) != TYPE_DICTIONARY:
		errors.append(_ae("bad_type", hero_id, manifest_path, "animations", "animations должен быть объектом", ""))
		return
	var animations: Dictionary = raw_animations
	for raw_name in animations.keys():
		if not AUTHORED_ANIMATION_NAMES.has(String(raw_name)):
			errors.append(_ae("unknown_animation", hero_id, manifest_path, "animations.%s" % String(raw_name), "Неизвестная анимация '%s'; стандарт: %s" % [String(raw_name), str(AUTHORED_ANIMATION_NAMES)], ""))
	for anim_name in AUTHORED_ANIMATION_NAMES:
		var entry_field := "animations.%s" % String(anim_name)
		if not animations.has(anim_name):
			errors.append(_ae("missing_field", hero_id, manifest_path, entry_field, "В манифесте отсутствует обязательная анимация '%s'" % String(anim_name), ""))
			continue
		var raw_entry: Variant = animations[anim_name]
		if typeof(raw_entry) != TYPE_DICTIONARY:
			errors.append(_ae("bad_type", hero_id, manifest_path, entry_field, "Анимация должна быть объектом", ""))
			continue
		var entry: Dictionary = raw_entry
		var spec: Dictionary = AUTHORED_ANIMATION_SPECS[String(anim_name)]
		_check_fields(entry, AUTHORED_ANIMATION_ENTRY_FIELDS, ["fps", "loop", "frames"], hero_id, manifest_path, entry_field, errors)
		var raw_fps: Variant = entry.get("fps", null)
		if not _is_integral_number(raw_fps) or int(raw_fps) < AUTHORED_MIN_FPS or int(raw_fps) > AUTHORED_MAX_FPS:
			errors.append(_ae("bad_value", hero_id, manifest_path, "%s.fps" % entry_field, "fps должен быть целым %d..%d" % [AUTHORED_MIN_FPS, AUTHORED_MAX_FPS], ""))
		if typeof(entry.get("loop", null)) != TYPE_BOOL:
			errors.append(_ae("bad_type", hero_id, manifest_path, "%s.loop" % entry_field, "loop должен быть bool", ""))
		elif bool(entry["loop"]) != bool(spec["loop"]):
			errors.append(_ae("bad_loop", hero_id, manifest_path, "%s.loop" % entry_field, "Стандарт authored-героя: loop для '%s' должен быть %s" % [String(anim_name), str(spec["loop"])], ""))
		var raw_frames: Variant = entry.get("frames", null)
		if typeof(raw_frames) != TYPE_ARRAY:
			errors.append(_ae("bad_type", hero_id, manifest_path, "%s.frames" % entry_field, "frames должен быть массивом путей кадров", ""))
		else:
			var frames: Array = raw_frames
			if frames.size() < int(spec["min_frames"]):
				errors.append(_ae("bad_value", hero_id, manifest_path, "%s.frames" % entry_field, "Стандарт authored-героя: минимум %d кадров для '%s' (сейчас %d)" % [int(spec["min_frames"]), String(anim_name), frames.size()], ""))
			var referenced := {}
			for index in range(frames.size()):
				var expected_rel := "sprites/%s/%03d.png" % [String(anim_name), index]
				var actual_rel := ""
				if typeof(frames[index]) == TYPE_STRING:
					actual_rel = String(frames[index]).strip_edges()
				var frame_field := "%s.frames[%d]" % [entry_field, index]
				if actual_rel != expected_rel:
					errors.append(_ae("bad_value", hero_id, manifest_path, frame_field, "Кадр должен быть '%s' (получено '%s')" % [expected_rel, actual_rel], "Последовательность кадров: sprites/<анимация>/NNN.png с 000"))
					continue
				referenced[expected_rel] = true
				_validate_png(hero_dir.path_join(expected_rel), AUTHORED_SPRITE_FRAME, hero_id, frame_field, errors)
			var sprite_dir_rel := "sprites/%s" % String(anim_name)
			var listed := _list_dir_files(hero_dir.path_join(sprite_dir_rel))
			for file_name in listed:
				if not String(file_name).ends_with(".png"):
					continue
				var rel := "%s/%s" % [sprite_dir_rel, String(file_name)]
				if not referenced.has(rel):
					errors.append(_ae("orphan_frame", hero_id, hero_dir.path_join(rel), "%s.frames" % entry_field, "Лишний кадр '%s' не указан в манифесте анимаций" % rel, "Удалите файл или добавьте кадр в animations.json"))
		var raw_events: Variant = entry.get("events", [])
		if raw_events != null:
			if typeof(raw_events) != TYPE_ARRAY:
				errors.append(_ae("bad_type", hero_id, manifest_path, "%s.events" % entry_field, "events должен быть массивом", ""))
			else:
				var frame_count := frames_count_of(entry)
				for index in range((raw_events as Array).size()):
					var raw_event: Variant = (raw_events as Array)[index]
					var event_field := "%s.events[%d]" % [entry_field, index]
					if typeof(raw_event) != TYPE_DICTIONARY:
						errors.append(_ae("bad_type", hero_id, manifest_path, event_field, "Событие анимации должно быть объектом {frame, type[, name]}", ""))
						continue
					var event: Dictionary = raw_event
					_check_fields(event, AUTHORED_EVENT_FIELDS, ["frame", "type"], hero_id, manifest_path, event_field, errors)
					var raw_event_frame: Variant = event.get("frame", null)
					if not _is_integral_number(raw_event_frame) or int(raw_event_frame) < 0 or int(raw_event_frame) >= frame_count:
						errors.append(_ae("bad_value", hero_id, manifest_path, "%s.frame" % event_field, "frame события вне диапазона кадров анимации", ""))
					if typeof(event.get("type", null)) != TYPE_STRING or String(event.get("type", "")).strip_edges().is_empty():
						errors.append(_ae("bad_type", hero_id, manifest_path, "%s.type" % event_field, "type события должен быть непустой строкой", ""))
					if event.has("name") and (typeof(event["name"]) != TYPE_STRING or String(event["name"]).strip_edges().is_empty()):
						errors.append(_ae("bad_type", hero_id, manifest_path, "%s.name" % event_field, "name события должно быть непустой строкой", ""))

func frames_count_of(entry: Dictionary) -> int:
	var raw_frames: Variant = entry.get("frames", [])
	return (raw_frames as Array).size() if typeof(raw_frames) == TYPE_ARRAY else 0

## Лишние/неизвестные файлы и каталоги внутри папки героя (стандарт строгий):
## identity/ — только portrait/card/full_art/icon.png; sprites/ — только 6 папок
## анимаций и без PNG в корне; прочие PNG (кроме кадров) не допускаются.
func _validate_asset_tree(hero_dir: String, hero_id: String, hero_file: String, errors: Array) -> void:
	var identity_dir := hero_dir.path_join("identity")
	var allowed_identity := {}
	for key in AUTHORED_IDENTITY_SPECS.keys():
		allowed_identity["%s.png" % String(key)] = true
	for file_name in _list_dir_files(identity_dir):
		if String(file_name).ends_with(".png") and not allowed_identity.has(String(file_name)):
			errors.append(_ae("orphan_asset", hero_id, identity_dir.path_join(String(file_name)), "assets.identity", "Лишний PNG в identity/: %s (стандарт: portrait/card/full_art/icon.png)" % String(file_name), "Удалите файл или опишите его в стандарте"))
	var sprites_dir := hero_dir.path_join("sprites")
	for raw_sub in _list_dir_subdirs(sprites_dir):
		var sub := String(raw_sub)
		if not AUTHORED_ANIMATION_NAMES.has(sub):
			errors.append(_ae("orphan_asset", hero_id, sprites_dir.path_join(sub), "assets.sprites_dir", "Неизвестная папка анимации sprites/%s (стандарт: %s)" % [sub, str(AUTHORED_ANIMATION_NAMES)], "Удалите папку или используйте стандартную анимацию"))
	for file_name in _list_dir_files(sprites_dir):
		if String(file_name).ends_with(".png"):
			errors.append(_ae("orphan_asset", hero_id, sprites_dir.path_join(String(file_name)), "assets.sprites_dir", "PNG в корне sprites/: %s (кадры должны лежать в sprites/<анимация>/NNN.png)" % String(file_name), ""))
	# Корень героя: только hero.json (+ .import-файлы игнорируются).
	for file_name in _list_dir_files(hero_dir):
		if String(file_name) != "hero.json" and not String(file_name).ends_with(".import"):
			errors.append(_ae("orphan_asset", hero_id, hero_dir.path_join(String(file_name)), "assets", "Лишний файл в папке героя: %s (стандарт: hero.json, identity/, sprites/, animations/, audio/, dialogue/)" % String(file_name), ""))
	# animations/: только animations.json.
	var animations_dir := hero_dir.path_join("animations")
	for file_name in _list_dir_files(animations_dir):
		if String(file_name) != "animations.json" and not String(file_name).ends_with(".import"):
			errors.append(_ae("orphan_asset", hero_id, animations_dir.path_join(String(file_name)), "assets.animations", "Лишний файл в animations/: %s (стандарт: animations.json)" % String(file_name), ""))
	for raw_sub in _list_dir_subdirs(animations_dir):
		errors.append(_ae("orphan_asset", hero_id, animations_dir.path_join(String(raw_sub)), "assets.animations", "Лишний каталог в animations/: %s" % String(raw_sub), ""))
	# audio/: только каталоги voice/ и effects/.
	var audio_dir := hero_dir.path_join("audio")
	for raw_sub in _list_dir_subdirs(audio_dir):
		if String(raw_sub) != "voice" and String(raw_sub) != "effects":
			errors.append(_ae("orphan_asset", hero_id, audio_dir.path_join(String(raw_sub)), "assets.audio", "Лишний каталог в audio/: %s (стандарт: voice/, effects/)" % String(raw_sub), ""))
	for file_name in _list_dir_files(audio_dir):
		if not String(file_name).ends_with(".import"):
			errors.append(_ae("orphan_asset", hero_id, audio_dir.path_join(String(file_name)), "assets.audio", "Лишний файл в корне audio/: %s (аудио — в audio/voice/ или audio/effects/)" % String(file_name), ""))
	# dialogue/: только introduction.json и personal_story.json.
	var dialogue_dir := hero_dir.path_join("dialogue")
	for file_name in _list_dir_files(dialogue_dir):
		if String(file_name) != "introduction.json" and String(file_name) != "personal_story.json" and not String(file_name).ends_with(".import"):
			errors.append(_ae("orphan_asset", hero_id, dialogue_dir.path_join(String(file_name)), "assets.dialogue", "Лишний файл в dialogue/: %s (стандарт: introduction.json, personal_story.json)" % String(file_name), ""))
	for raw_sub in _list_dir_subdirs(dialogue_dir):
		errors.append(_ae("orphan_asset", hero_id, dialogue_dir.path_join(String(raw_sub)), "assets.dialogue", "Лишний каталог в dialogue/: %s" % String(raw_sub), ""))

func _list_dir_subdirs(path: String) -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(path)
	if dir == null:
		return result
	dir.list_dir_begin()
	var entry_name := dir.get_next()
	while not entry_name.is_empty():
		if dir.current_is_dir() and not entry_name.begins_with("."):
			result.append(entry_name)
		entry_name = dir.get_next()
	dir.list_dir_end()
	result.sort()
	return result

func _validate_png(path: String, expected_size: Vector2i, hero_id: String, field: String, errors: Array, flexible := false) -> void:
	if not FileAccess.file_exists(path):
		errors.append(_ae("missing_asset", hero_id, path, field, "PNG-файл не найден: %s" % path, "Сгенерируйте ресурсы: tools/build_hero_assets.gd"))
		return
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 33:
		errors.append(_ae("invalid_png", hero_id, path, field, "Файл слишком мал для PNG: %s" % path, ""))
		return
	for i in range(AUTHORED_PNG_SIGNATURE.size()):
		if int(bytes[i]) != AUTHORED_PNG_SIGNATURE[i]:
			errors.append(_ae("invalid_png", hero_id, path, field, "Некорректная сигнатура PNG: %s" % path, ""))
			return
	var width := (int(bytes[16]) << 24) | (int(bytes[17]) << 16) | (int(bytes[18]) << 8) | int(bytes[19])
	var height := (int(bytes[20]) << 24) | (int(bytes[21]) << 16) | (int(bytes[22]) << 8) | int(bytes[23])
	var bit_depth := int(bytes[24])
	var color_type := int(bytes[25])
	if flexible:
		if width < AUTHORED_FULL_ART_MIN.x or height < AUTHORED_FULL_ART_MIN.y or width > AUTHORED_FULL_ART_MAX.x or height > AUTHORED_FULL_ART_MAX.y:
			errors.append(_ae("bad_asset_size", hero_id, path, field, "Размер full_art %dx%d вне стандарта %dx%d..%dx%d: %s" % [width, height, AUTHORED_FULL_ART_MIN.x, AUTHORED_FULL_ART_MIN.y, AUTHORED_FULL_ART_MAX.x, AUTHORED_FULL_ART_MAX.y, path], "full_art: 128..1024 px по стороне"))
		elif height <= 0 or float(width) / float(height) < AUTHORED_FULL_ART_MIN_ASPECT or float(width) / float(height) > AUTHORED_FULL_ART_MAX_ASPECT:
			errors.append(_ae("bad_asset_size", hero_id, path, field, "Пропорции full_art %dx%d вне допустимых (соотношение сторон %.2f..%.2f): %s" % [width, height, AUTHORED_FULL_ART_MIN_ASPECT, AUTHORED_FULL_ART_MAX_ASPECT, path], "Сохраняйте пропорции исходника"))
	elif width != expected_size.x or height != expected_size.y:
		errors.append(_ae("bad_asset_size", hero_id, path, field, "Размер PNG %dx%d не соответствует стандарту %dx%d: %s" % [width, height, expected_size.x, expected_size.y, path], ""))
	if bit_depth != 8 or color_type != 6:
		errors.append(_ae("bad_asset_format", hero_id, path, field, "PNG должен быть 8-bit RGBA (color type 6, прозрачный фон): %s" % path, ""))
		return
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK:
		errors.append(_ae("invalid_png", hero_id, path, field, "Не удалось декодировать PNG: %s" % path, ""))
		return
	if image.get_width() != width or image.get_height() != height:
		errors.append(_ae("invalid_png", hero_id, path, field, "Размер декодированного PNG %dx%d не совпадает с заголовком %dx%d: %s" % [image.get_width(), image.get_height(), width, height, path], ""))
		return
	if not _image_has_alpha_extremes(image):
		errors.append(_ae("bad_asset_alpha", hero_id, path, field, "PNG должен иметь прозрачный фон и непрозрачные пиксели персонажа: %s" % path, ""))

func _image_has_alpha_extremes(image: Image) -> bool:
	var has_transparent := false
	var has_opaque := false
	var w := image.get_width()
	var h := image.get_height()
	for y in range(h):
		for x in range(w):
			var alpha := image.get_pixel(x, y).a
			if alpha <= 0.001:
				has_transparent = true
			elif alpha >= 0.5:
				has_opaque = true
			if has_transparent and has_opaque:
				return true
	return has_transparent and has_opaque

func _validate_audio_dir(dir_path: String, hero_id: String, field: String, errors: Array) -> void:
	if not _dir_exists(dir_path):
		errors.append(_ae("missing_asset", hero_id, dir_path, field, "Каталог аудио не найден: %s" % dir_path, "Создайте каталог и добавьте WAV/OGG ресурсы"))
		return
	var files := _list_dir_files(dir_path)
	var audio_count := 0
	for raw_name in files:
		var file_name := String(raw_name)
		var full_path := dir_path.path_join(file_name)
		if file_name.ends_with(".wav"):
			audio_count += 1
			if not _has_wav_header(full_path):
				errors.append(_ae("invalid_audio", hero_id, full_path, field, "Повреждённый WAV (нет заголовка RIFF/WAVE): %s" % full_path, ""))
		elif file_name.ends_with(".ogg"):
			audio_count += 1
			if not _has_ogg_header(full_path):
				errors.append(_ae("invalid_audio", hero_id, full_path, field, "Повреждённый OGG (нет заголовка OggS): %s" % full_path, ""))
		elif not file_name.begins_with(".") and not file_name.ends_with(".import"):
			errors.append(_ae("unsupported_audio_format", hero_id, full_path, field, "Поддерживаются только .wav и .ogg: %s" % file_name, ""))
	if audio_count == 0:
		errors.append(_ae("missing_asset", hero_id, dir_path, field, "В каталоге аудио нет файлов: %s" % dir_path, ""))

func _has_wav_header(path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 12:
		return false
	return bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WAVE"

func _has_ogg_header(path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 4:
		return false
	return bytes.slice(0, 4).get_string_from_ascii() == "OggS"

func _validate_dialogue(path: String, kind: String, hero_id: String, field: String, errors: Array) -> void:
	var read := _read_json_file(path)
	if not bool(read["ok"]):
		errors.append(_ae(String(read["code"]), hero_id, path, field, String(read["error"]), "Проверьте файл диалога"))
		return
	if typeof(read["data"]) != TYPE_DICTIONARY:
		errors.append(_ae("bad_type", hero_id, path, field, "Файл диалога должен быть объектом", ""))
		return
	var data: Dictionary = read["data"]
	var allowed: Array = ["schema_version", "hero_id", "title", "lines"]
	var required: Array = ["schema_version", "hero_id", "title", "lines"]
	if kind == "introduction":
		allowed = ["schema_version", "hero_id", "dialogue_id", "title", "context", "lines", "next"]
	else:
		allowed = ["schema_version", "hero_id", "story_id", "title", "chapters"]
		required = ["schema_version", "hero_id", "title", "chapters"]
	_check_fields(data, allowed, required, hero_id, path, "", errors)
	if not _is_integral_number(data.get("schema_version", null)) or int(data.get("schema_version", 0)) != AUTHORED_SCHEMA_VERSION:
		errors.append(_ae("schema_version_unsupported", hero_id, path, "schema_version", "Диалог: поддерживается schema_version %d" % AUTHORED_SCHEMA_VERSION, ""))
	if String(data.get("hero_id", "")).strip_edges() != hero_id:
		errors.append(_ae("bad_id", hero_id, path, "hero_id", "hero_id диалога '%s' не совпадает с id героя" % String(data.get("hero_id", "")), ""))
	if typeof(data.get("title", null)) != TYPE_STRING or String(data.get("title", "")).strip_edges().is_empty():
		errors.append(_ae("bad_type", hero_id, path, "title", "title диалога должен быть непустой строкой", ""))
	if kind == "introduction":
		_validate_dialogue_lines(data.get("lines", null), hero_id, path, "lines", errors)
		return
	var raw_chapters: Variant = data.get("chapters", null)
	if typeof(raw_chapters) != TYPE_ARRAY or (raw_chapters as Array).is_empty():
		errors.append(_ae("bad_value", hero_id, path, "chapters", "personal_story: chapters должен быть непустым массивом", ""))
		return
	var seen_chapter_ids := {}
	for index in range((raw_chapters as Array).size()):
		var raw_chapter: Variant = (raw_chapters as Array)[index]
		var chapter_field := "chapters[%d]" % index
		if typeof(raw_chapter) != TYPE_DICTIONARY:
			errors.append(_ae("bad_type", hero_id, path, chapter_field, "Глава должна быть объектом", ""))
			continue
		var chapter: Dictionary = raw_chapter
		_check_fields(chapter, ["id", "title", "trigger", "required_level", "lines"], ["id", "title", "lines"], hero_id, path, chapter_field, errors)
		var chapter_id := String(chapter.get("id", "")).strip_edges()
		if chapter_id.is_empty():
			errors.append(_ae("bad_type", hero_id, path, "%s.id" % chapter_field, "id главы должен быть непустой строкой", ""))
		elif seen_chapter_ids.has(chapter_id):
			errors.append(_ae("duplicate_id", hero_id, path, "%s.id" % chapter_field, "Дублирующийся id главы: %s" % chapter_id, ""))
		seen_chapter_ids[chapter_id] = true
		if typeof(chapter.get("title", null)) != TYPE_STRING or String(chapter.get("title", "")).strip_edges().is_empty():
			errors.append(_ae("bad_type", hero_id, path, "%s.title" % chapter_field, "title главы должен быть непустой строкой", ""))
		if chapter.has("trigger") and (typeof(chapter["trigger"]) != TYPE_STRING or String(chapter["trigger"]).strip_edges().is_empty()):
			errors.append(_ae("bad_type", hero_id, path, "%s.trigger" % chapter_field, "trigger главы должен быть непустой строкой", ""))
		if chapter.has("required_level") and (not _is_integral_number(chapter["required_level"]) or int(chapter["required_level"]) < 1 or int(chapter["required_level"]) > 20):
			errors.append(_ae("bad_value", hero_id, path, "%s.required_level" % chapter_field, "required_level должен быть целым 1..20", ""))
		_validate_dialogue_lines(chapter.get("lines", null), hero_id, path, "%s.lines" % chapter_field, errors)

func _validate_dialogue_lines(raw_lines: Variant, hero_id: String, path: String, prefix: String, errors: Array) -> void:
	if typeof(raw_lines) != TYPE_ARRAY or (raw_lines as Array).is_empty():
		errors.append(_ae("bad_value", hero_id, path, prefix, "Список реплик должен быть непустым массивом", ""))
		return
	var seen_ids := {}
	for index in range((raw_lines as Array).size()):
		var raw_line: Variant = (raw_lines as Array)[index]
		var line_field := "%s[%d]" % [prefix, index]
		if typeof(raw_line) != TYPE_DICTIONARY:
			errors.append(_ae("bad_type", hero_id, path, line_field, "Реплика должна быть объектом", ""))
			continue
		var line: Dictionary = raw_line
		_check_fields(line, ["id", "speaker", "emotion", "text", "portrait"], ["id", "speaker", "text"], hero_id, path, line_field, errors)
		var line_id := String(line.get("id", "")).strip_edges()
		if line_id.is_empty():
			errors.append(_ae("bad_type", hero_id, path, "%s.id" % line_field, "id реплики должен быть непустой строкой", ""))
		elif seen_ids.has(line_id):
			errors.append(_ae("duplicate_id", hero_id, path, "%s.id" % line_field, "Дублирующийся id реплики: %s" % line_id, ""))
		seen_ids[line_id] = true
		if typeof(line.get("speaker", null)) != TYPE_STRING or String(line.get("speaker", "")).strip_edges().is_empty():
			errors.append(_ae("bad_type", hero_id, path, "%s.speaker" % line_field, "speaker должен быть непустой строкой", ""))
		if typeof(line.get("text", null)) != TYPE_STRING or String(line.get("text", "")).strip_edges().is_empty():
			errors.append(_ae("bad_type", hero_id, path, "%s.text" % line_field, "text реплики должен быть непустой строкой", ""))
		if line.has("emotion") and (typeof(line["emotion"]) != TYPE_STRING or String(line["emotion"]).strip_edges().is_empty()):
			errors.append(_ae("bad_type", hero_id, path, "%s.emotion" % line_field, "emotion должен быть непустой строкой", ""))
		if line.has("portrait"):
			if typeof(line["portrait"]) != TYPE_STRING:
				errors.append(_ae("bad_type", hero_id, path, "%s.portrait" % line_field, "portrait должен быть строкой", ""))
			else:
				var rel := String(line["portrait"]).strip_edges()
				if not _is_safe_relative_path(rel):
					errors.append(_ae("bad_value", hero_id, path, "%s.portrait" % line_field, "Некорректный путь портрета реплики", ""))

func _validate_costumes(raw_costumes: Variant, hero_dir: String, hero_id: String, hero_file: String, errors: Array, check_files: bool = true) -> void:
	if typeof(raw_costumes) != TYPE_ARRAY:
		errors.append(_ae("bad_type", hero_id, hero_file, "costumes", "costumes должно быть массивом (может быть пустым)", ""))
		return
	var costumes: Array = raw_costumes
	if costumes.size() > 4:
		errors.append(_ae("bad_value", hero_id, hero_file, "costumes", "costumes: не более 4 костюмов", ""))
		return
	var seen := {}
	for index in range(costumes.size()):
		var raw_costume: Variant = costumes[index]
		var field := "costumes[%d]" % index
		if typeof(raw_costume) != TYPE_DICTIONARY:
			errors.append(_ae("bad_type", hero_id, hero_file, field, "Костюм должен быть объектом {id, name, dir}", ""))
			continue
		var costume: Dictionary = raw_costume
		_check_fields(costume, ["id", "name", "dir"], ["id", "name", "dir"], hero_id, hero_file, field, errors)
		var costume_id := String(costume.get("id", "")).strip_edges()
		if not _is_valid_slug(costume_id):
			errors.append(_ae("bad_id", hero_id, hero_file, "%s.id" % field, "Некорректный id костюма: '%s'" % costume_id, ""))
		elif seen.has(costume_id):
			errors.append(_ae("duplicate_id", hero_id, hero_file, "%s.id" % field, "Дублирующийся id костюма: %s" % costume_id, ""))
		seen[costume_id] = true
		if typeof(costume.get("name", null)) != TYPE_STRING or String(costume.get("name", "")).strip_edges().is_empty():
			errors.append(_ae("bad_type", hero_id, hero_file, "%s.name" % field, "name костюма должен быть непустой строкой", ""))
		var dir_rel := String(costume.get("dir", "")).strip_edges()
		if not _is_safe_relative_path(dir_rel):
			errors.append(_ae("bad_value", hero_id, hero_file, "%s.dir" % field, "Некорректный каталог костюма", ""))
		elif check_files and not _dir_exists(hero_dir.path_join(dir_rel)):
			errors.append(_ae("missing_asset", hero_id, hero_dir.path_join(dir_rel), "%s.dir" % field, "Каталог костюма не найден: %s" % dir_rel, ""))

# --- Вспомогательные функции authored-героев ----------------------------------

func _ae(code: String, hero_id: String, file: String, field: String, message: String, hint: String) -> Dictionary:
	return {"code": code, "kind": HEROES_KIND, "id": hero_id, "file": file, "field": field, "message": message, "hint": hint}

func _authored_hero_dir(base_dir: String, hero_id: String) -> String:
	return String(base_dir).trim_suffix("/").path_join("heroes").path_join(hero_id)

## Безопасный относительный путь внутри папки героя (без ведущего `/`, `..`, `\`, `:`).
func _is_safe_relative_path(rel: String) -> bool:
	if rel.is_empty() or rel.length() > 256:
		return false
	if rel.begins_with("/") or rel.contains("..") or rel.contains("\\") or rel.contains(":"):
		return false
	return true

func _check_fields(source: Dictionary, allowed: Array, required: Array, hero_id: String, file: String, prefix: String, errors: Array) -> void:
	for raw_key in source.keys():
		var key := String(raw_key)
		if not allowed.has(key):
			var unknown_field := key if prefix.is_empty() else prefix + "." + key
			errors.append(_ae("unknown_field", hero_id, file, unknown_field, "Недопустимое поле '%s'" % unknown_field, "Допустимые поля: %s" % str(allowed)))
	for raw_required in required:
		var required_key := String(raw_required)
		if not source.has(required_key):
			var missing_field := required_key if prefix.is_empty() else prefix + "." + required_key
			errors.append(_ae("missing_field", hero_id, file, missing_field, "Отсутствует обязательное поле '%s'" % missing_field, ""))

func _is_valid_slug(value: String) -> bool:
	if value.is_empty() or value.length() > 64:
		return false
	for index in range(value.length()):
		var code := value.unicode_at(index)
		var is_lower := code >= 97 and code <= 122
		var is_digit := code >= 48 and code <= 57
		if not is_lower and not is_digit and code != 95:
			return false
	return true

func _is_hex_color(value: String) -> bool:
	if value.length() != 7 or not value.begins_with("#"):
		return false
	for index in range(1, 7):
		var code := value.unicode_at(index)
		var is_digit := code >= 48 and code <= 57
		var is_lower_hex := code >= 97 and code <= 102
		var is_upper_hex := code >= 65 and code <= 70
		if not is_digit and not is_lower_hex and not is_upper_hex:
			return false
	return true

func _catalog_entry_name(catalogs: Dictionary, catalog_name: String, entry_id: String) -> String:
	var raw: Variant = catalogs.get(catalog_name, null)
	if typeof(raw) != TYPE_ARRAY:
		return ""
	for entry in (raw as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")).strip_edges() == entry_id:
			return String((entry as Dictionary).get("name", "")).strip_edges()
	return ""

func _catalog_has_id(catalogs: Dictionary, catalog_name: String, entry_id: String) -> bool:
	var raw: Variant = catalogs.get(catalog_name, null)
	if typeof(raw) != TYPE_ARRAY:
		return false
	for entry in (raw as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")).strip_edges() == entry_id:
			return true
	return false

func _same_id_set(a: Variant, b: Variant) -> bool:
	if typeof(a) != TYPE_ARRAY or typeof(b) != TYPE_ARRAY:
		return false
	var left: Array = []
	var right: Array = []
	for item in (a as Array):
		if typeof(item) == TYPE_STRING:
			left.append(String(item).strip_edges())
	for item in (b as Array):
		if typeof(item) == TYPE_STRING:
			right.append(String(item).strip_edges())
	left.sort()
	right.sort()
	return left == right

func _same_equipment(a: Variant, b: Variant) -> bool:
	if typeof(a) != TYPE_DICTIONARY or typeof(b) != TYPE_DICTIONARY:
		return false
	var left: Dictionary = a
	var right: Dictionary = b
	var left_keys: Array = []
	for key in left.keys():
		if left[key] != null and String(left[key]).strip_edges() != "":
			left_keys.append(String(key))
	var right_keys: Array = []
	for key in right.keys():
		if right[key] != null and String(right[key]).strip_edges() != "":
			right_keys.append(String(key))
	left_keys.sort()
	right_keys.sort()
	if left_keys != right_keys:
		return false
	for key in left_keys:
		if String(left[key]).strip_edges() != String(right[key]).strip_edges():
			return false
	return true

func _same_inventory(a: Variant, b: Variant) -> bool:
	if typeof(a) != TYPE_ARRAY or typeof(b) != TYPE_ARRAY:
		return false
	var left := {}
	var right := {}
	for item in (a as Array):
		if typeof(item) != TYPE_DICTIONARY:
			return false
		var item_id := String((item as Dictionary).get("item_id", "")).strip_edges()
		if not _is_integral_number((item as Dictionary).get("quantity", null)):
			return false
		left[item_id] = int((item as Dictionary)["quantity"])
	for item in (b as Array):
		if typeof(item) != TYPE_DICTIONARY:
			return false
		var item_id := String((item as Dictionary).get("item_id", "")).strip_edges()
		if not _is_integral_number((item as Dictionary).get("quantity", null)):
			return false
		right[item_id] = int((item as Dictionary)["quantity"])
	if left.size() != right.size():
		return false
	for key in left.keys():
		if not right.has(key) or int(right[key]) != int(left[key]):
			return false
	return true

func _read_json_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "code": "file_not_found", "error": "Файл не найден: %s" % path, "data": null}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "code": "file_not_found", "error": "Не удалось открыть файл %s (код %d)" % [path, FileAccess.get_open_error()], "data": null}
	var text := file.get_as_text()
	file.close()
	if text.strip_edges().is_empty():
		return {"ok": false, "code": "invalid_json", "error": "Файл пуст: %s" % path, "data": null}
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return {"ok": false, "code": "invalid_json", "error": "Ошибка JSON в %s (строка %d): %s" % [path, parser.get_error_line(), parser.get_error_message()], "data": null}
	return {"ok": true, "code": "", "error": "", "data": parser.data}

func _dir_exists(path: String) -> bool:
	var dir := DirAccess.open(path)
	return dir != null

func _list_dir_files(path: String) -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(path)
	if dir == null:
		return result
	dir.list_dir_begin()
	var entry_name := dir.get_next()
	while not entry_name.is_empty():
		if not dir.current_is_dir() and not entry_name.begins_with("."):
			result.append(entry_name)
		entry_name = dir.get_next()
	dir.list_dir_end()
	result.sort()
	return result
