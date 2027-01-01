extends "res://scripts/infrastructure/save_repository.gd"

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const CivilianService = preload("res://scripts/domain/civilians/civilian_service.gd")
const MissionService = preload("res://scripts/domain/missions/mission_service.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const SaveMigrations = preload("res://scripts/infrastructure/save_migrations.gd")

const SAVE_PATH := "user://save_v1.json"
const SAVE_VERSION := 1
const SAVE_SCHEMA_VERSION := SaveMigrations.LATEST_SCHEMA_VERSION
const DEFAULT_PROFILE_ID := "local-profile"
const DEFAULT_CLIENT_ID := "local-client"
const BACKUP_SUFFIX := ".bak"
const TEMP_SUFFIX := ".tmp"

const REQUIRED_HERO_FIELDS := ["id", "name", "class", "level", "hp", "max_hp", "attack", "defense", "alive", "xp"]
const HERO_RARITIES := ["N", "R", "SR", "SSR"]
const HERO_APPEARANCE_FIELDS := ["hair", "eyes", "build", "feature", "height_cm"]
const MAX_PARTY_SIZE := 5
const MAX_RESERVE_SIZE := 20
const MAX_GACHA_BANNERS := 64
const MAX_GACHA_DUPLICATE_KEYS := 256
const MAX_MISSION_KEYS := 256
const MAX_HUB_KEYS := 64
const MAX_HUB_ID_LENGTH := 64
# Обыватели и ремесленники (этап 38): лимит жителей и состояния назначений.
const MAX_RESIDENTS := 30
const MAX_CITIZEN_ASSIGNMENTS := 256

var save_path: String
var profile_id: String = DEFAULT_PROFILE_ID
var client_id: String = DEFAULT_CLIENT_ID
var revision: int = 0
var _life_model := CharacterLifeModel.new()
var _civilian_service := CivilianService.new()
var _mission_service := MissionService.new()
var _migrations := SaveMigrations.new()
var _rpg_loader = RpgCatalogLoader.new()
var _rpg_model := RpgProfileModel.new()
var _rpg_catalogs: Dictionary = {}
var _rpg_catalogs_error := ""

func _init(path: String = SAVE_PATH, client_id_value: String = DEFAULT_CLIENT_ID) -> void:
	save_path = path
	var trimmed_client := client_id_value.strip_edges()
	client_id = trimmed_client if not trimmed_client.is_empty() else DEFAULT_CLIENT_ID

func save_game(state: Dictionary) -> bool:
	last_save_error = ""
	last_archived_path = ""
	var prepared := _prepare_payload(state)
	if not bool(prepared["ok"]):
		last_save_error = String(prepared["error"])
		push_error("Save validation failed: %s" % last_save_error)
		return false
	var payload: Dictionary = prepared["payload"]
	var temp_path := save_path + TEMP_SUFFIX
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		last_save_error = "Не удалось открыть временный файл для записи (код %d)." % FileAccess.get_open_error()
		push_error(last_save_error)
		return false
	# In Godot 4.3 get_error() may remain OK after a failed fwrite/fflush,
	# so the read-back verification below is the primary integrity check.
	file.store_string(JSON.stringify(payload, "\t"))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		_remove_file(temp_path)
		last_save_error = "Ошибка записи временного файла (код %d)." % write_error
		push_error(last_save_error)
		return false
	var verification := _read_file(temp_path)
	if int(verification["status"]) != LOAD_OK:
		_remove_file(temp_path)
		last_save_error = "Записанный файл не прошёл проверку: %s" % String(verification["error"])
		push_error(last_save_error)
		return false
	if FileAccess.file_exists(save_path):
		var existing := _read_file(save_path)
		if int(existing["status"]) == LOAD_OK:
			if not _replace_file_copy(save_path, save_path + BACKUP_SUFFIX):
				_remove_file(temp_path)
				last_save_error = "Не удалось создать резервную копию предыдущего сохранения."
				push_error(last_save_error)
				return false
		else:
			var archived := _archive_file(save_path, "damaged")
			if archived.is_empty():
				_remove_file(temp_path)
				last_save_error = "Не удалось сохранить копию повреждённого файла перед заменой."
				push_error(last_save_error)
				return false
			last_archived_path = archived
		if not _remove_file(save_path):
			_remove_file(temp_path)
			last_save_error = "Не удалось подготовить файл сохранения к замене."
			push_error(last_save_error)
			return false
	var rename_error := _rename_file(temp_path, save_path)
	if rename_error != OK:
		_remove_file(temp_path)
		if not FileAccess.file_exists(save_path) and FileAccess.file_exists(save_path + BACKUP_SUFFIX):
			_replace_file_copy(save_path + BACKUP_SUFFIX, save_path)
		last_save_error = "Не удалось заменить файл сохранения (код %d)." % rename_error
		push_error(last_save_error)
		return false
	profile_id = String(payload["profile_id"])
	client_id = String(payload["client_id"])
	revision = int(payload["revision"])
	return true

func load_game() -> Dictionary:
	last_load_status = LOAD_NOT_FOUND
	last_archived_path = ""
	last_found_version = -1
	profile_id = DEFAULT_PROFILE_ID
	revision = 0
	var primary := _read_file(save_path)
	var primary_status := int(primary["status"])
	if primary_status == LOAD_OK:
		last_load_status = LOAD_OK
		return _remember_metadata(primary["payload"])
	if primary_status == LOAD_NOT_FOUND:
		var backup := _read_file(save_path + BACKUP_SUFFIX)
		if int(backup["status"]) == LOAD_OK:
			last_load_status = LOAD_RECOVERED_FROM_BACKUP
			push_warning("Primary save is missing; loaded backup.")
			return _remember_metadata(backup["payload"])
		last_load_status = LOAD_NOT_FOUND
		return {}
	if primary_status == LOAD_UNSUPPORTED_VERSION:
		last_found_version = int(primary.get("found_version", -1))
		last_load_status = LOAD_UNSUPPORTED_VERSION
		last_archived_path = _archive_and_remove_primary("v%d" % last_found_version)
		push_warning("Unsupported save version %d." % last_found_version)
		return {}
	if primary_status == LOAD_CORRUPT or primary_status == LOAD_INVALID_STRUCTURE:
		last_archived_path = _archive_and_remove_primary("corrupt")
		var backup := _read_file(save_path + BACKUP_SUFFIX)
		if int(backup["status"]) == LOAD_OK:
			last_load_status = LOAD_RECOVERED_FROM_BACKUP
			push_warning("Primary save is damaged; loaded backup.")
			return _remember_metadata(backup["payload"])
		last_load_status = primary_status
		push_warning("Save file is invalid: %s" % String(primary["error"]))
		return {}
	last_load_status = LOAD_READ_ERROR
	push_warning("Unable to read save file: %s" % String(primary["error"]))
	return {}

func _remember_metadata(payload: Dictionary) -> Dictionary:
	profile_id = String(payload.get("profile_id", DEFAULT_PROFILE_ID))
	client_id = String(payload.get("client_id", client_id))
	revision = int(payload.get("revision", 0))
	return payload

func _prepare_payload(state: Dictionary) -> Dictionary:
	var next_revision := revision + 1
	var base_revision := revision
	if state.has("base_revision") and _is_integral_number(state["base_revision"]):
		base_revision = maxi(0, int(state["base_revision"]))
	var next_profile_id := String(state.get("profile_id", profile_id)).strip_edges()
	if next_profile_id.is_empty():
		next_profile_id = DEFAULT_PROFILE_ID
	var next_client_id := String(state.get("client_id", client_id)).strip_edges()
	if next_client_id.is_empty():
		next_client_id = DEFAULT_CLIENT_ID
	var operation_id := String(state.get("operation_id", "")).strip_edges()
	if operation_id.is_empty():
		operation_id = "op-%d-%d" % [int(Time.get_unix_time_from_system()), Time.get_ticks_usec()]
	var updated_at := String(state.get("updated_at", "")).strip_edges()
	if updated_at.is_empty():
		updated_at = Time.get_datetime_string_from_system(true, true)
	var candidate := {
		"version": SAVE_VERSION,
		"schema_version": SAVE_SCHEMA_VERSION,
		"profile_id": next_profile_id,
		"revision": next_revision,
		"base_revision": base_revision,
		"client_id": next_client_id,
		"operation_id": operation_id,
		"updated_at": updated_at,
		"heroes": state.get("heroes", []),
		"reserve": state.get("reserve", []),
		"gacha": state.get("gacha", _default_gacha_state()),
		"missions": state.get("missions", _default_missions_state()),
		"hub": state.get("hub", _default_hub_state()),
		"residents": state.get("residents", []),
		"civilian": state.get("civilian", _default_civilian_state()),
		"floor": state.get("floor", 1),
		"gold": state.get("gold", 0),
		"guild_time": state.get("guild_time", 0),
		"starter_seed": state.get("starter_seed", 0),
		"solo_start": state.get("solo_start", false)
	}
	var result := _validate_payload(candidate)
	if int(result["status"]) != LOAD_OK:
		return {"ok": false, "payload": {}, "error": String(result["error"])}
	return {"ok": true, "payload": result["payload"], "error": ""}

func _validate_payload(parsed: Variant) -> Dictionary:
	if typeof(parsed) != TYPE_DICTIONARY:
		return _invalid("корень сохранения не является объектом")
	var root: Dictionary = parsed
	if not root.has("version") or not _is_integral_number(root["version"]):
		return _invalid("отсутствует или некорректна версия формата")
	var version := int(root["version"])
	if version != SAVE_VERSION:
		return {
			"status": LOAD_UNSUPPORTED_VERSION,
			"payload": {},
			"error": "неподдерживаемая версия сохранения: %d" % version,
			"found_version": version
		}
	var migration := _migrations.migrate(root)
	if not bool(migration["ok"]):
		if String(migration.get("error_code", "")) == "unsupported_schema_version":
			return {
				"status": LOAD_UNSUPPORTED_VERSION,
				"payload": {},
				"error": String(migration["error"]),
				"found_version": int(migration.get("found_schema_version", -1))
			}
		return _invalid(String(migration["error"]))
	root = migration["root"]
	var raw_heroes: Variant = root.get("heroes", null)
	if typeof(raw_heroes) != TYPE_ARRAY:
		return _invalid("поле heroes отсутствует или не является массивом")
	var raw_heroes_array: Array = raw_heroes
	if raw_heroes_array.is_empty():
		return _invalid("список героев пуст")
	if raw_heroes_array.size() > MAX_PARTY_SIZE:
		return _invalid("в сохранении больше %d героев" % MAX_PARTY_SIZE)
	var normalized_heroes: Array[Dictionary] = []
	for index in range(raw_heroes_array.size()):
		var hero_result := _validate_hero(raw_heroes_array[index], index)
		if not bool(hero_result["ok"]):
			return _invalid(String(hero_result["error"]))
		var normalized_hero: Dictionary = hero_result["hero"]
		normalized_heroes.append(normalized_hero)
	var owned_ids := {}
	for normalized_hero in normalized_heroes:
		var normalized_id := String(normalized_hero["id"]).strip_edges()
		if owned_ids.has(normalized_id):
			return _invalid("дублирующийся id героя: %s" % normalized_id)
		owned_ids[normalized_id] = true
	var reserve_result := _validate_reserve(root.get("reserve", null), owned_ids)
	if not bool(reserve_result["ok"]):
		return _invalid(String(reserve_result["error"]))
	var normalized_reserve: Array = reserve_result["reserve"]
	var gacha_result := _validate_gacha(root.get("gacha", null))
	if not bool(gacha_result["ok"]):
		return _invalid(String(gacha_result["error"]))
	var normalized_gacha: Dictionary = gacha_result["gacha"]
	var missions_result := _validate_missions(root.get("missions", null))
	if not bool(missions_result["ok"]):
		return _invalid(String(missions_result["error"]))
	var normalized_missions: Dictionary = missions_result["missions"]
	var hub_result := _validate_hub(root.get("hub", null))
	if not bool(hub_result["ok"]):
		return _invalid(String(hub_result["error"]))
	var normalized_hub: Dictionary = hub_result["hub"]
	var all_hero_ids := owned_ids.duplicate()
	for normalized_reserve_hero in normalized_reserve:
		all_hero_ids[String((normalized_reserve_hero as Dictionary).get("id", "")).strip_edges()] = true
	var residents_result := _validate_residents(root.get("residents", null), all_hero_ids)
	if not bool(residents_result["ok"]):
		return _invalid(String(residents_result["error"]))
	var normalized_residents: Array = residents_result["residents"]
	var civilian_result := _validate_civilian(root.get("civilian", null), residents_result["resident_ids"])
	if not bool(civilian_result["ok"]):
		return _invalid(String(civilian_result["error"]))
	var normalized_civilian: Dictionary = civilian_result["civilian"]
	if not root.has("floor") or not _is_integral_number(root["floor"]):
		return _invalid("поле floor отсутствует или не является целым числом")
	var floor_value := int(root["floor"])
	if floor_value < 1:
		return _invalid("этаж должен быть не меньше 1")
	if not root.has("gold") or not _is_integral_number(root["gold"]):
		return _invalid("поле gold отсутствует или не является целым числом")
	var gold_value := int(root["gold"])
	if gold_value < 0:
		return _invalid("золото не может быть отрицательным")
	var guild_time_value := 0
	if root.has("guild_time"):
		if not _is_integral_number(root["guild_time"]):
			return _invalid("поле guild_time должно быть целым числом")
		guild_time_value = int(root["guild_time"])
		if guild_time_value < 0:
			return _invalid("guild_time не может быть отрицательным")
	# Одиночный старт (сольные этажи): необязательные аддитивные поля схемы v2.
	# Старые сохранения без них получают 0/false и работают как раньше.
	var starter_seed_value := 0
	if root.has("starter_seed"):
		if not _is_integral_number(root["starter_seed"]):
			return _invalid("поле starter_seed должно быть целым числом")
		starter_seed_value = int(root["starter_seed"])
		if starter_seed_value < 0:
			return _invalid("starter_seed не может быть отрицательным")
	var solo_start_value := false
	if root.has("solo_start"):
		if typeof(root["solo_start"]) != TYPE_BOOL:
			return _invalid("поле solo_start должно быть bool")
		solo_start_value = bool(root["solo_start"])
	var metadata_result := _extract_metadata(root)
	if not bool(metadata_result["ok"]):
		return _invalid(String(metadata_result["error"]))
	var metadata: Dictionary = metadata_result["metadata"]
	return {
		"status": LOAD_OK,
		"payload": {
			"version": SAVE_VERSION,
			"schema_version": int(metadata["schema_version"]),
			"profile_id": String(metadata["profile_id"]),
			"revision": int(metadata["revision"]),
			"base_revision": int(metadata["base_revision"]),
			"client_id": String(metadata["client_id"]),
			"operation_id": String(metadata["operation_id"]),
			"updated_at": String(metadata["updated_at"]),
			"heroes": normalized_heroes,
			"reserve": normalized_reserve,
			"gacha": normalized_gacha,
			"missions": normalized_missions,
			"hub": normalized_hub,
			"residents": normalized_residents,
			"civilian": normalized_civilian,
			"floor": floor_value,
			"gold": gold_value,
			"guild_time": guild_time_value,
			"starter_seed": starter_seed_value,
			"solo_start": solo_start_value
		},
		"error": ""
	}

func _default_gacha_state() -> Dictionary:
	return {"total_pulls": 0, "banners": {}, "duplicates": {}}

func _default_missions_state() -> Dictionary:
	return _mission_service.default_state()

func _default_hub_state() -> Dictionary:
	return {"visited": {}, "last_location": ""}

func _default_civilian_state() -> Dictionary:
	return {"assignments": {}}

# Обыватели и ремесленники (необязательное аддитивное поле сейва схемы v2;
# старые сейвы без него получают пустой список). Массив записей жителей не
# более MAX_RESIDENTS; каждая запись проверяется структурно
# `CivilianService.validate_resident_record` (id `civ_*`, имя, профессия,
# редкость N/R, талант, мастерство, мастерство-уровень, внешность и личность).
# Id жителей уникальны и не пересекаются с id героев отряда/резерва.
func _validate_residents(raw: Variant, owned_hero_ids: Dictionary) -> Dictionary:
	if raw == null:
		return {"ok": true, "error": "", "residents": [], "resident_ids": {}}
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "поле residents должно быть массивом", "residents": [], "resident_ids": {}}
	var residents_array: Array = raw
	if residents_array.size() > MAX_RESIDENTS:
		return {"ok": false, "error": "жителей больше %d" % MAX_RESIDENTS, "residents": [], "resident_ids": {}}
	var result: Array = []
	var resident_ids := {}
	for index in range(residents_array.size()):
		var validated: Dictionary = _civilian_service.validate_resident_record(residents_array[index])
		if not bool(validated["ok"]):
			return {"ok": false, "error": "житель #%d: %s" % [index + 1, String(validated["error"])], "residents": [], "resident_ids": {}}
		var resident: Dictionary = validated["resident"]
		var resident_id := String(resident["id"]).strip_edges()
		if owned_hero_ids.has(resident_id):
			return {"ok": false, "error": "житель #%d: id %s совпадает с id героя" % [index + 1, resident_id], "residents": [], "resident_ids": {}}
		if resident_ids.has(resident_id):
			return {"ok": false, "error": "житель #%d: дублирующийся id жителя: %s" % [index + 1, resident_id], "residents": [], "resident_ids": {}}
		resident_ids[resident_id] = true
		result.append(resident)
	return {"ok": true, "error": "", "residents": result, "resident_ids": resident_ids}

# Состояние обывателей (необязательное аддитивное поле сейва схемы v2):
# `assignments` — объект `id жителя → id рабочей точки хаба`. Назначение
# неизвестного жителя отклоняется (сначала идёт проверка residents);
# неизвестные точки хаба отфильтровывает GameSession по контенту.
func _validate_civilian(raw: Variant, resident_ids: Dictionary) -> Dictionary:
	if raw == null:
		return {"ok": true, "error": "", "civilian": _default_civilian_state()}
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "поле civilian должно быть объектом", "civilian": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if String(key) != "assignments":
			return {"ok": false, "error": "неизвестное поле civilian: %s" % String(key), "civilian": {}}
	var assignments_result := _civilian_service.validate_assignments(source.get("assignments", null), resident_ids)
	if not bool(assignments_result["ok"]):
		return {"ok": false, "error": String(assignments_result["error"]), "civilian": {}}
	return {"ok": true, "error": "", "civilian": {"assignments": assignments_result["assignments"]}}

# Состояние хаба-лобби (необязательное поле сейва; старые сейвы получают
# пустое состояние): `visited` — объект `id точки → true` (непустой slug,
# не более MAX_HUB_KEYS записей, уникальные после trim), `last_location` —
# строка (trim, до MAX_HUB_ID_LENGTH символов, может быть пустой).
# Неизвестные поля и неверные типы отклоняются.
func _validate_hub(raw: Variant) -> Dictionary:
	if raw == null:
		return {"ok": true, "error": "", "hub": _default_hub_state()}
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "поле hub должно быть объектом", "hub": {}}
	var source: Dictionary = raw
	for key in source.keys():
		var key_text := String(key)
		if key_text != "visited" and key_text != "last_location":
			return {"ok": false, "error": "неизвестное поле hub: %s" % key_text, "hub": {}}
	var visited := {}
	if source.has("visited"):
		var raw_visited: Variant = source["visited"]
		if typeof(raw_visited) != TYPE_DICTIONARY:
			return {"ok": false, "error": "hub.visited должен быть объектом", "hub": {}}
		var visited_map: Dictionary = raw_visited
		if visited_map.size() > MAX_HUB_KEYS:
			return {"ok": false, "error": "hub.visited: слишком много записей", "hub": {}}
		for raw_key in visited_map.keys():
			if typeof(raw_key) != TYPE_STRING:
				return {"ok": false, "error": "hub.visited: ключ точки должен быть строкой", "hub": {}}
			var location_id := String(raw_key).strip_edges()
			if location_id.is_empty():
				return {"ok": false, "error": "hub.visited: пустой id точки", "hub": {}}
			if location_id.length() > MAX_HUB_ID_LENGTH:
				return {"ok": false, "error": "hub.visited: слишком длинный id точки", "hub": {}}
			if visited.has(location_id):
				return {"ok": false, "error": "hub.visited: дублирующийся id точки после нормализации: %s" % location_id, "hub": {}}
			var value: Variant = visited_map[raw_key]
			if typeof(value) != TYPE_BOOL or not bool(value):
				return {"ok": false, "error": "hub.visited.%s должен быть true" % location_id, "hub": {}}
			visited[location_id] = true
	var last_location := ""
	if source.has("last_location"):
		var raw_last: Variant = source["last_location"]
		if typeof(raw_last) != TYPE_STRING:
			return {"ok": false, "error": "hub.last_location должен быть строкой", "hub": {}}
		last_location = String(raw_last).strip_edges()
		if last_location.length() > MAX_HUB_ID_LENGTH:
			return {"ok": false, "error": "hub.last_location: слишком длинный id точки", "hub": {}}
	return {"ok": true, "error": "", "hub": {"visited": visited, "last_location": last_location}}

# Состояние заданий гильдии (система миссий): необязательное поле сейва.
# `missions.progress` — объект `id задания → неотрицательное целое (int32)`,
# `missions.claimed` — объект `id задания → true` (полученная награда).
# Ключи — непустые строки, уникальные после trim; лимит MAX_MISSION_KEYS на
# каждый объект; неизвестные поля и неверные типы отклоняются. Отсутствующее
# поле (старые сейвы) даёт пустое состояние.
func _validate_missions(raw: Variant) -> Dictionary:
	if raw == null:
		return {"ok": true, "error": "", "missions": _default_missions_state()}
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "поле missions должно быть объектом", "missions": {}}
	var source: Dictionary = raw
	for key in source.keys():
		var key_text := String(key)
		if key_text != "progress" and key_text != "claimed":
			return {"ok": false, "error": "неизвестное поле missions: %s" % key_text, "missions": {}}
	var progress_result := _validate_mission_progress(source)
	if not bool(progress_result["ok"]):
		return {"ok": false, "error": String(progress_result["error"]), "missions": {}}
	var claimed_result := _validate_mission_claimed(source)
	if not bool(claimed_result["ok"]):
		return {"ok": false, "error": String(claimed_result["error"]), "missions": {}}
	return {
		"ok": true,
		"error": "",
		"missions": {
			"progress": progress_result["progress"],
			"claimed": claimed_result["claimed"]
		}
	}

func _validate_mission_progress(source: Dictionary) -> Dictionary:
	if not source.has("progress"):
		return {"ok": true, "error": "", "progress": {}}
	var raw_map: Variant = source["progress"]
	if typeof(raw_map) != TYPE_DICTIONARY:
		return {"ok": false, "error": "missions.progress должен быть объектом", "progress": {}}
	var map: Dictionary = raw_map
	if map.size() > MAX_MISSION_KEYS:
		return {"ok": false, "error": "missions.progress: слишком много записей", "progress": {}}
	var result := {}
	for raw_key in map.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "missions.progress: ключ задания должен быть строкой", "progress": {}}
		var mission_id := String(raw_key).strip_edges()
		if mission_id.is_empty():
			return {"ok": false, "error": "missions.progress: пустой id задания", "progress": {}}
		if result.has(mission_id):
			return {"ok": false, "error": "missions.progress: дублирующийся id задания после нормализации: %s" % mission_id, "progress": {}}
		var value: Variant = map[raw_key]
		if not _is_integral_number(value) or int(value) < 0:
			return {"ok": false, "error": "missions.progress.%s должен быть неотрицательным целым" % mission_id, "progress": {}}
		result[mission_id] = int(value)
	return {"ok": true, "error": "", "progress": result}

func _validate_mission_claimed(source: Dictionary) -> Dictionary:
	if not source.has("claimed"):
		return {"ok": true, "error": "", "claimed": {}}
	var raw_map: Variant = source["claimed"]
	if typeof(raw_map) != TYPE_DICTIONARY:
		return {"ok": false, "error": "missions.claimed должен быть объектом", "claimed": {}}
	var map: Dictionary = raw_map
	if map.size() > MAX_MISSION_KEYS:
		return {"ok": false, "error": "missions.claimed: слишком много записей", "claimed": {}}
	var result := {}
	for raw_key in map.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "missions.claimed: ключ задания должен быть строкой", "claimed": {}}
		var mission_id := String(raw_key).strip_edges()
		if mission_id.is_empty():
			return {"ok": false, "error": "missions.claimed: пустой id задания", "claimed": {}}
		if result.has(mission_id):
			return {"ok": false, "error": "missions.claimed: дублирующийся id задания после нормализации: %s" % mission_id, "claimed": {}}
		var value: Variant = map[raw_key]
		if typeof(value) != TYPE_BOOL or not bool(value):
			return {"ok": false, "error": "missions.claimed.%s должен быть true" % mission_id, "claimed": {}}
		result[mission_id] = true
	return {"ok": true, "error": "", "claimed": result}

# Резерв героев (Gacha): массив записей героев того же формата, что и отряд,
# не более MAX_RESERVE_SIZE; id героев уникальны среди отряда и резерва.
func _validate_reserve(raw: Variant, owned_ids: Dictionary) -> Dictionary:
	if raw == null:
		return {"ok": true, "error": "", "reserve": []}
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "поле reserve должно быть массивом", "reserve": []}
	var reserve_array: Array = raw
	if reserve_array.size() > MAX_RESERVE_SIZE:
		return {"ok": false, "error": "в резерве больше %d героев" % MAX_RESERVE_SIZE, "reserve": []}
	var result: Array = []
	var seen_ids := owned_ids.duplicate()
	for index in range(reserve_array.size()):
		var hero_result := _validate_hero(reserve_array[index], index)
		if not bool(hero_result["ok"]):
			return {"ok": false, "error": "резерв: %s" % String(hero_result["error"]), "reserve": []}
		var hero: Dictionary = hero_result["hero"]
		var hero_id := String(hero["id"]).strip_edges()
		if seen_ids.has(hero_id):
			return {"ok": false, "error": "резерв: дублирующийся id героя: %s" % hero_id, "reserve": []}
		seen_ids[hero_id] = true
		result.append(hero)
	return {"ok": true, "error": "", "reserve": result}

# Состояние призыва: счётчик всего призывов, счётчики pity по баннерам и
# счётчики полученных дубликатов по героям. Поле необязательно (старые
# сохранения без gacha получают значения по умолчанию).
func _validate_gacha(raw: Variant) -> Dictionary:
	if raw == null:
		return {"ok": true, "error": "", "gacha": _default_gacha_state()}
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "поле gacha должно быть объектом", "gacha": {}}
	var source: Dictionary = raw
	for key in source.keys():
		var key_text := String(key)
		if key_text != "total_pulls" and key_text != "banners" and key_text != "duplicates":
			return {"ok": false, "error": "неизвестное поле gacha: %s" % key_text, "gacha": {}}
	var total_pulls := 0
	if source.has("total_pulls"):
		if not _is_integral_number(source["total_pulls"]) or int(source["total_pulls"]) < 0:
			return {"ok": false, "error": "gacha.total_pulls должен быть неотрицательным целым", "gacha": {}}
		total_pulls = int(source["total_pulls"])
	var banners := {}
	if source.has("banners"):
		if typeof(source["banners"]) != TYPE_DICTIONARY:
			return {"ok": false, "error": "gacha.banners должен быть объектом", "gacha": {}}
		var raw_banners: Dictionary = source["banners"]
		if raw_banners.size() > MAX_GACHA_BANNERS:
			return {"ok": false, "error": "gacha.banners: слишком много записей", "gacha": {}}
		for banner_key in raw_banners.keys():
			if typeof(banner_key) != TYPE_STRING:
				return {"ok": false, "error": "gacha.banners: ключ баннера должен быть строкой", "gacha": {}}
			var banner_id := String(banner_key).strip_edges()
			if banner_id.is_empty():
				return {"ok": false, "error": "gacha.banners: пустой id баннера", "gacha": {}}
			if banners.has(banner_id):
				return {"ok": false, "error": "gacha.banners: дублирующийся id баннера после нормализации: %s" % banner_id, "gacha": {}}
			var raw_entry: Variant = raw_banners[banner_key]
			if typeof(raw_entry) != TYPE_DICTIONARY:
				return {"ok": false, "error": "gacha.banners.%s должен быть объектом" % banner_id, "gacha": {}}
			var entry_source: Dictionary = raw_entry
			for entry_key in entry_source.keys():
				var entry_key_text := String(entry_key)
				if entry_key_text != "pulls_since_sr_plus" and entry_key_text != "pulls_since_ssr":
					return {"ok": false, "error": "gacha.banners.%s: неизвестное поле %s" % [banner_id, entry_key_text], "gacha": {}}
			var sr_value := 0
			var ssr_value := 0
			if entry_source.has("pulls_since_sr_plus"):
				if not _is_integral_number(entry_source["pulls_since_sr_plus"]) or int(entry_source["pulls_since_sr_plus"]) < 0:
					return {"ok": false, "error": "gacha.banners.%s.pulls_since_sr_plus должен быть неотрицательным целым" % banner_id, "gacha": {}}
				sr_value = int(entry_source["pulls_since_sr_plus"])
			if entry_source.has("pulls_since_ssr"):
				if not _is_integral_number(entry_source["pulls_since_ssr"]) or int(entry_source["pulls_since_ssr"]) < 0:
					return {"ok": false, "error": "gacha.banners.%s.pulls_since_ssr должен быть неотрицательным целым" % banner_id, "gacha": {}}
				ssr_value = int(entry_source["pulls_since_ssr"])
			banners[banner_id] = {"pulls_since_sr_plus": sr_value, "pulls_since_ssr": ssr_value}
	var duplicates := {}
	if source.has("duplicates"):
		if typeof(source["duplicates"]) != TYPE_DICTIONARY:
			return {"ok": false, "error": "gacha.duplicates должен быть объектом", "gacha": {}}
		var raw_duplicates: Dictionary = source["duplicates"]
		if raw_duplicates.size() > MAX_GACHA_DUPLICATE_KEYS:
			return {"ok": false, "error": "gacha.duplicates: слишком много записей", "gacha": {}}
		for hero_key in raw_duplicates.keys():
			if typeof(hero_key) != TYPE_STRING:
				return {"ok": false, "error": "gacha.duplicates: ключ героя должен быть строкой", "gacha": {}}
			var hero_id := String(hero_key).strip_edges()
			if hero_id.is_empty():
				return {"ok": false, "error": "gacha.duplicates: пустой id героя", "gacha": {}}
			if duplicates.has(hero_id):
				return {"ok": false, "error": "gacha.duplicates: дублирующийся id героя после нормализации: %s" % hero_id, "gacha": {}}
			var count_value: Variant = raw_duplicates[hero_key]
			if not _is_integral_number(count_value) or int(count_value) < 0:
				return {"ok": false, "error": "gacha.duplicates.%s должен быть неотрицательным целым" % hero_id, "gacha": {}}
			duplicates[hero_id] = int(count_value)
	return {
		"ok": true,
		"error": "",
		"gacha": {"total_pulls": total_pulls, "banners": banners, "duplicates": duplicates}
	}

func _extract_metadata(root: Dictionary) -> Dictionary:
	# schema_version is already normalized by SaveMigrations in _validate_payload;
	# this check stays as a defensive guard for direct metadata extraction.
	var schema_version := SAVE_SCHEMA_VERSION
	if root.has("schema_version"):
		if not _is_integral_number(root["schema_version"]):
			return {"ok": false, "error": "поле schema_version должно быть целым числом", "metadata": {}}
		schema_version = int(root["schema_version"])
		if schema_version != SAVE_SCHEMA_VERSION:
			return {"ok": false, "error": "неподдерживаемая schema_version: %d" % schema_version, "metadata": {}}
	var meta_profile := DEFAULT_PROFILE_ID
	if root.has("profile_id"):
		if typeof(root["profile_id"]) != TYPE_STRING or String(root["profile_id"]).strip_edges().is_empty():
			return {"ok": false, "error": "поле profile_id должно быть непустой строкой", "metadata": {}}
		meta_profile = String(root["profile_id"]).strip_edges()
	var meta_client := DEFAULT_CLIENT_ID
	if root.has("client_id"):
		if typeof(root["client_id"]) != TYPE_STRING or String(root["client_id"]).strip_edges().is_empty():
			return {"ok": false, "error": "поле client_id должно быть непустой строкой", "metadata": {}}
		meta_client = String(root["client_id"]).strip_edges()
	var meta_revision := 0
	if root.has("revision"):
		if not _is_integral_number(root["revision"]) or int(root["revision"]) < 0:
			return {"ok": false, "error": "поле revision должно быть неотрицательным целым числом", "metadata": {}}
		meta_revision = int(root["revision"])
	var meta_base_revision := 0
	if root.has("base_revision"):
		if not _is_integral_number(root["base_revision"]) or int(root["base_revision"]) < 0:
			return {"ok": false, "error": "поле base_revision должно быть неотрицательным целым числом", "metadata": {}}
		meta_base_revision = int(root["base_revision"])
	var meta_operation := ""
	if root.has("operation_id"):
		if typeof(root["operation_id"]) != TYPE_STRING or String(root["operation_id"]).strip_edges().is_empty():
			return {"ok": false, "error": "поле operation_id должно быть непустой строкой", "metadata": {}}
		meta_operation = String(root["operation_id"]).strip_edges()
	var meta_updated_at := ""
	if root.has("updated_at"):
		if typeof(root["updated_at"]) != TYPE_STRING or String(root["updated_at"]).strip_edges().is_empty():
			return {"ok": false, "error": "поле updated_at должно быть непустой строкой", "metadata": {}}
		meta_updated_at = String(root["updated_at"]).strip_edges()
	return {
		"ok": true,
		"error": "",
		"metadata": {
			"schema_version": schema_version,
			"profile_id": meta_profile,
			"revision": meta_revision,
			"base_revision": meta_base_revision,
			"client_id": meta_client,
			"operation_id": meta_operation,
			"updated_at": meta_updated_at
		}
	}

func _validate_hero(raw: Variant, index: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "герой #%d не является объектом" % (index + 1), "hero": {}}
	var hero: Dictionary = raw
	for field in REQUIRED_HERO_FIELDS:
		if not hero.has(field):
			return {"ok": false, "error": "у героя #%d отсутствует поле %s" % [index + 1, field], "hero": {}}
	for field in ["id", "name", "class"]:
		if typeof(hero[field]) != TYPE_STRING or String(hero[field]).strip_edges().is_empty():
			return {"ok": false, "error": "у героя #%d поле %s должно быть непустой строкой" % [index + 1, field], "hero": {}}
	if typeof(hero["alive"]) != TYPE_BOOL:
		return {"ok": false, "error": "у героя #%d поле alive должно быть bool" % (index + 1), "hero": {}}
	for field in ["level", "hp", "max_hp", "attack", "defense", "xp"]:
		if not _is_integral_number(hero[field]):
			return {"ok": false, "error": "у героя #%d поле %s должно быть целым числом" % [index + 1, field], "hero": {}}
	var level := int(hero["level"])
	var hp := int(hero["hp"])
	var max_hp := int(hero["max_hp"])
	var attack := int(hero["attack"])
	var defense := int(hero["defense"])
	var xp := int(hero["xp"])
	if level < 1 or level > RpgProfileModel.MAX_LEVEL:
		return {"ok": false, "error": "у героя #%d уровень должен быть от 1 до %d" % [index + 1, RpgProfileModel.MAX_LEVEL], "hero": {}}
	if max_hp < 1:
		return {"ok": false, "error": "у героя #%d max_hp должен быть не меньше 1" % (index + 1), "hero": {}}
	if hp < 0 or hp > max_hp:
		return {"ok": false, "error": "у героя #%d hp вне диапазона 0..max_hp" % (index + 1), "hero": {}}
	if attack < 0 or defense < 0 or xp < 0:
		return {"ok": false, "error": "у героя #%d отрицательные характеристики" % (index + 1), "hero": {}}
	var normalized: Dictionary = hero.duplicate(true)
	normalized["id"] = String(hero["id"]).strip_edges()
	normalized["level"] = level
	normalized["hp"] = hp
	normalized["max_hp"] = max_hp
	normalized["attack"] = attack
	normalized["defense"] = defense
	normalized["xp"] = xp
	normalized["alive"] = bool(hero["alive"])
	var life_result := _life_model.validate(hero.get("life", null), String(normalized["id"]))
	if not bool(life_result["ok"]):
		return {"ok": false, "error": "у героя #%d некорректные данные личности: %s" % [index + 1, String(life_result["error"])], "hero": {}}
	normalized["life"] = life_result["life"]
	# Необязательные поля сгенерированного героя: редкость, seed генерации и
	# внешность проверяются строго, чтобы повреждённый сейв не ломал UI.
	if hero.has("rarity"):
		if typeof(hero["rarity"]) != TYPE_STRING:
			return {"ok": false, "error": "у героя #%d поле rarity должно быть строкой" % (index + 1), "hero": {}}
		var rarity_text := String(hero["rarity"]).strip_edges()
		if not HERO_RARITIES.has(rarity_text):
			return {"ok": false, "error": "у героя #%d редкость должна быть одной из N/R/SR/SSR" % (index + 1), "hero": {}}
		normalized["rarity"] = rarity_text
	if hero.has("generation_seed"):
		if not _is_integral_number(hero["generation_seed"]):
			return {"ok": false, "error": "у героя #%d поле generation_seed должно быть целым числом" % (index + 1), "hero": {}}
		var generation_seed_value := int(hero["generation_seed"])
		if generation_seed_value < 0:
			return {"ok": false, "error": "у героя #%d generation_seed не может быть отрицательным" % (index + 1), "hero": {}}
		normalized["generation_seed"] = generation_seed_value
	if hero.has("appearance"):
		if hero["appearance"] == null:
			normalized.erase("appearance")
		else:
			var appearance_result := _validate_hero_appearance(hero["appearance"], index)
			if not bool(appearance_result["ok"]):
				return {"ok": false, "error": String(appearance_result["error"]), "hero": {}}
			normalized["appearance"] = appearance_result["appearance"]
	# Опциональные мета-поля авторского героя (H2): stars/element/roles —
	# проверяются типы/диапазоны, значения нормализуются (trim), чтобы
	# повреждённый сейв не ломал UI.
	if hero.has("stars"):
		if not _is_integral_number(hero["stars"]) or int(hero["stars"]) < 1 or int(hero["stars"]) > 6:
			return {"ok": false, "error": "у героя #%d поле stars должно быть целым 1..6" % (index + 1), "hero": {}}
		normalized["stars"] = int(hero["stars"])
	if hero.has("element"):
		if typeof(hero["element"]) != TYPE_STRING or String(hero["element"]).strip_edges().is_empty() or String(hero["element"]).strip_edges().length() > 32:
			return {"ok": false, "error": "у героя #%d поле element должно быть непустой строкой (до 32 символов)" % (index + 1), "hero": {}}
		normalized["element"] = String(hero["element"]).strip_edges()
	if hero.has("roles"):
		var raw_roles: Variant = hero["roles"]
		if typeof(raw_roles) != TYPE_ARRAY or (raw_roles as Array).is_empty() or (raw_roles as Array).size() > 3:
			return {"ok": false, "error": "у героя #%d поле roles должно быть массивом из 1..3 строк" % (index + 1), "hero": {}}
		var normalized_roles: Array = []
		for raw_role in (raw_roles as Array):
			if typeof(raw_role) != TYPE_STRING or String(raw_role).strip_edges().is_empty() or String(raw_role).strip_edges().length() > 32:
				return {"ok": false, "error": "у героя #%d поле roles должно содержать непустые строки (до 32 символов)" % (index + 1), "hero": {}}
			var role_text := String(raw_role).strip_edges()
			if normalized_roles.has(role_text):
				return {"ok": false, "error": "у героя #%d поле roles содержит дублирующуюся роль %s" % [index + 1, role_text], "hero": {}}
			normalized_roles.append(role_text)
		normalized["roles"] = normalized_roles
	if hero.has("rpg") and hero["rpg"] != null:
		var catalogs := _get_rpg_catalogs()
		if catalogs.is_empty():
			return {"ok": false, "error": "у героя #%d не удалось загрузить RPG-каталоги: %s" % [index + 1, _rpg_catalogs_error], "hero": {}}
		var rpg_result: Dictionary = _rpg_model.validate(hero["rpg"], catalogs, level, "у героя #%d rpg" % (index + 1))
		if not bool(rpg_result["ok"]):
			return {"ok": false, "error": String(rpg_result["error"]), "hero": {}}
		normalized["rpg"] = rpg_result["profile"]
	else:
		normalized.erase("rpg")
	return {"ok": true, "error": "", "hero": normalized}

func _validate_hero_appearance(raw: Variant, index: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "у героя #%d поле appearance должно быть объектом" % (index + 1), "appearance": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if not HERO_APPEARANCE_FIELDS.has(String(key)):
			return {"ok": false, "error": "у героя #%d appearance: неизвестное поле %s" % [index + 1, String(key)], "appearance": {}}
	var appearance := {}
	for field in ["hair", "eyes", "build", "feature"]:
		if typeof(source.get(field, null)) != TYPE_STRING or String(source[field]).strip_edges().is_empty():
			return {"ok": false, "error": "у героя #%d appearance.%s должен быть непустой строкой" % [index + 1, field], "appearance": {}}
		appearance[field] = String(source[field]).strip_edges()
	if not _is_integral_number(source.get("height_cm", null)):
		return {"ok": false, "error": "у героя #%d appearance.height_cm должен быть целым числом" % (index + 1), "appearance": {}}
	var height := int(source["height_cm"])
	if height < 50 or height > 250:
		return {"ok": false, "error": "у героя #%d appearance.height_cm должен быть в диапазоне 50..250" % (index + 1), "appearance": {}}
	appearance["height_cm"] = height
	return {"ok": true, "error": "", "appearance": appearance}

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
	return SaveMigrations.is_integral_int32(value)

func _invalid(reason: String) -> Dictionary:
	return {"status": LOAD_INVALID_STRUCTURE, "payload": {}, "error": reason}

func _read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"status": LOAD_NOT_FOUND, "payload": {}, "error": "файл не найден"}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"status": LOAD_READ_ERROR, "payload": {}, "error": "не удалось открыть файл (код %d)" % FileAccess.get_open_error()}
	var text := file.get_as_text()
	file.close()
	if text.strip_edges().is_empty():
		return {"status": LOAD_CORRUPT, "payload": {}, "error": "файл пуст"}
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return {"status": LOAD_CORRUPT, "payload": {}, "error": "ошибка JSON (строка %d): %s" % [json.get_error_line(), json.get_error_message()]}
	return _validate_payload(json.data)

func _archive_and_remove_primary(tag: String) -> String:
	var archived := _archive_file(save_path, tag)
	if not archived.is_empty():
		_remove_file(save_path)
	return archived

func _global_path(path: String) -> String:
	return ProjectSettings.globalize_path(path)

func _copy_file(from_path: String, to_path: String) -> bool:
	var error := DirAccess.copy_absolute(_global_path(from_path), _global_path(to_path))
	if error != OK:
		push_error("Unable to copy %s to %s (error %d)." % [from_path, to_path, error])
		return false
	return true

func _rename_file(from_path: String, to_path: String) -> Error:
	return DirAccess.rename_absolute(_global_path(from_path), _global_path(to_path))

func _replace_file_copy(from_path: String, to_path: String) -> bool:
	var temp_path := to_path + TEMP_SUFFIX
	var rollback_path := to_path + ".old"
	if FileAccess.file_exists(temp_path) and not _remove_file(temp_path):
		return false
	if not _copy_file(from_path, temp_path):
		_remove_file(temp_path)
		return false
	var verification := _read_file(temp_path)
	if int(verification["status"]) != LOAD_OK:
		_remove_file(temp_path)
		push_error("Refusing to replace %s: copied file failed validation: %s" % [to_path, String(verification["error"])])
		return false
	var had_destination := FileAccess.file_exists(to_path)
	if had_destination:
		if FileAccess.file_exists(rollback_path) and not _remove_file(rollback_path):
			_remove_file(temp_path)
			return false
		if not _copy_file(to_path, rollback_path):
			_remove_file(rollback_path)
			_remove_file(temp_path)
			return false
	var rename_error := _rename_file(temp_path, to_path)
	if rename_error == OK:
		if FileAccess.file_exists(rollback_path):
			_remove_file(rollback_path)
		return true
	if FileAccess.file_exists(to_path):
		_remove_file(temp_path)
		if FileAccess.file_exists(rollback_path):
			_remove_file(rollback_path)
		push_error("Unable to replace %s (error %d); previous file kept." % [to_path, rename_error])
		return false
	if not had_destination:
		_remove_file(temp_path)
		push_error("Unable to replace %s (error %d)." % [to_path, rename_error])
		return false
	if FileAccess.file_exists(rollback_path):
		var restore_error := _rename_file(rollback_path, to_path)
		if restore_error != OK:
			push_error("Unable to replace %s (error %d) and unable to restore previous file (error %d)." % [to_path, rename_error, restore_error])
			return false
		_remove_file(temp_path)
		push_error("Unable to replace %s (error %d); previous file restored." % [to_path, rename_error])
		return false
	_remove_file(temp_path)
	push_error("Unable to replace %s (error %d); previous file is missing." % [to_path, rename_error])
	return false

func _remove_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return true
	var error := DirAccess.remove_absolute(_global_path(path))
	if error != OK:
		push_error("Unable to remove %s (error %d)." % [path, error])
		return false
	return true

func _archive_file(path: String, tag: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var archive_path := "%s.%s-%s" % [path, tag, stamp]
	var suffix := 1
	while FileAccess.file_exists(archive_path):
		archive_path = "%s.%s-%s-%d" % [path, tag, stamp, suffix]
		suffix += 1
	if not _copy_file(path, archive_path):
		return ""
	return archive_path
