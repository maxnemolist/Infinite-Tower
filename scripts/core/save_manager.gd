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
# Этап N2 (UX-каркас V2.1): активный отряд — 4 героя (лидер + 3 спутника).
# Старые сейвы с 5 героями не теряют героев: при загрузке/валидации «лишний»
# герой автоматически переносится в резерв (см. _validate_payload). Резерв
# увеличен до 21, чтобы старый полный набор 5+20 = 25 героев помещался без
# потерь (4 + 21).
const MAX_PARTY_SIZE := 4
const LEGACY_MAX_PARTY_SIZE := 5
const MAX_RESERVE_SIZE := 21
const MAX_GACHA_BANNERS := 64
const MAX_GACHA_DUPLICATE_KEYS := 256
const MAX_MISSION_KEYS := 256
const MAX_HUB_KEYS := 64
const MAX_HUB_ID_LENGTH := 64
# Обыватели и ремесленники (этап 38): лимит жителей и состояния назначений.
const MAX_RESIDENTS := 30
const MAX_CITIZEN_ASSIGNMENTS := 256
# Схема v3 (этап 3): секции content_version/world_seed/exploration/narrative/npcs/presentation.
const CONTENT_VERSION_MAX_LENGTH := 32
const MAX_REF_LENGTH := 160
const MAX_SAVE_ID_LENGTH := 64
const MAX_VISITED_LOCATIONS := 64
const MAX_EXPLORATION_ROOMS := 512
const MAX_EXPLORATION_OBJECTS := 1024
const MAX_EXPLORATION_ENCOUNTERS := 256
const MAX_EXPLORATION_TRIGGERS := 512
const MAX_EXPLORATION_FLAGS := 512
const MAX_EXPLORATION_DISCOVERED := 512
const MAX_REWARD_CLAIMS := 512
const MAX_WORLD_ITEMS := 256
const MAX_NPC_ENTRIES := 512
const MAX_NARRATIVE_FLAGS := 512
const MAX_NARRATIVE_LIST := 512
const MAX_NARRATIVE_ENTRY_LENGTH := 128
const MAX_NARRATIVE_HERO_BEATS_KEYS := 64
const MAX_NARRATIVE_HERO_BEAT_ITEMS := 64
const MAX_PRESENTATION_COSTUMES := 128
const MAX_PRESENTATION_SETTINGS := 64
const MAX_PRESENTATION_SETTING_STRING := 128
# Этап N3a: аддитивная секция `zov` (Печати Зова, искры, единый призыв).
const MAX_ZOV_SPARK_KEYS := 512
const MAX_ZOV_SPARK_VALUE := 1000000
const MAX_ZOV_COUNTER := 2147483647
const ZOV_FIELDS := ["seals", "sparks", "summon"]
const ZOV_SUMMON_FIELDS := ["total_pulls", "pulls_since_sr_plus", "pulls_since_ssr"]
const FACINGS := ["down", "up", "left", "right"]
const SAVE_ROOT_FIELDS := [
	"version", "schema_version", "profile_id", "revision", "base_revision", "client_id",
	"operation_id", "updated_at", "heroes", "reserve", "gacha", "missions", "hub",
	"residents", "civilian", "floor", "gold", "guild_time", "starter_seed", "solo_start",
	"content_version", "world_seed", "exploration", "narrative", "npcs", "presentation",
	"zov", "tutorial_done", "floor_progress"
]
const EXPLORATION_FIELDS := [
	"location_ref", "room_ref", "position", "facing", "leader_hero_id", "visited_locations",
	"rooms", "objects", "encounters_done", "flags", "discovered", "triggers",
	"encounters", "reward_claims", "world_items", "run_floor_id", "run_id", "run_baseline"
]
const FLOOR_PROGRESS_FIELDS := ["run_counter", "floors", "last_report"]
const FLOOR_ENTRY_FIELDS := ["first_clear", "clears", "best_stars", "runs", "unique_items", "last_run", "last_finalized_run_id"]
const FLOOR_LAST_RUN_FIELDS := ["run_id", "stars", "cleared", "first_clear", "result"]
const FLOOR_REPORT_FIELDS := [
	"floor_id", "floor_name", "mode", "run_id", "stars", "best_stars", "first_clear",
	"cleared", "repeat", "run_seed", "rooms_visited", "chests_opened", "chests_total",
	"encounters_won", "encounters_lost", "steps", "gold_delta", "seals_delta",
	"xp_delta", "sparks_delta", "result", "summary_text"
]
const MAX_FLOOR_PROGRESS_FLOORS := 64
const MAX_FLOOR_UNIQUE_ITEMS := 128
const MAX_FLOOR_COUNTER := 1000000000
const NARRATIVE_FIELDS := ["flags", "seen", "codex", "arc", "hero_beats"]
const PRESENTATION_FIELDS := ["visual_costumes", "locale", "settings"]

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
	var starter_seed_candidate: Variant = state.get("starter_seed", 0)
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
		"starter_seed": starter_seed_candidate,
		"solo_start": state.get("solo_start", false),
		"content_version": state.get("content_version", SaveMigrations.DEFAULT_CONTENT_VERSION),
		"world_seed": state.get("world_seed", SaveMigrations.default_world_seed_for(starter_seed_candidate)),
		"exploration": state.get("exploration", SaveMigrations.default_exploration_state()),
		"narrative": state.get("narrative", SaveMigrations.default_narrative_state()),
		"npcs": state.get("npcs", {}),
		"presentation": state.get("presentation", SaveMigrations.default_presentation_state()),
		"zov": state.get("zov", SaveMigrations.default_zov_state()),
		"tutorial_done": state.get("tutorial_done", true),
		"floor_progress": state.get("floor_progress", SaveMigrations.default_floor_progress_state())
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
	for root_key in root.keys():
		if typeof(root_key) != TYPE_STRING or not SAVE_ROOT_FIELDS.has(String(root_key)):
			return _invalid("неизвестное поле сохранения: %s" % String(root_key))
	var raw_heroes: Variant = root.get("heroes", null)
	if typeof(raw_heroes) != TYPE_ARRAY:
		return _invalid("поле heroes отсутствует или не является массивом")
	var raw_heroes_array: Array = raw_heroes
	if raw_heroes_array.is_empty():
		return _invalid("список героев пуст")
	if raw_heroes_array.size() > LEGACY_MAX_PARTY_SIZE:
		return _invalid("в сохранении больше %d героев" % LEGACY_MAX_PARTY_SIZE)
	var normalized_heroes: Array[Dictionary] = []
	for index in range(raw_heroes_array.size()):
		var hero_result := _validate_hero(raw_heroes_array[index], index)
		if not bool(hero_result["ok"]):
			return _invalid(String(hero_result["error"]))
		var normalized_hero: Dictionary = hero_result["hero"]
		normalized_heroes.append(normalized_hero)
	# Этап N2: лимит активного отряда снижен 5 → 4. Старый сейв с 5 героями
	# сохраняет всех: герои сверх MAX_PARTY_SIZE переносятся в конец резерва
	# (без потери данных); порядок отряда не меняется.
	var carried_over: Array = []
	while normalized_heroes.size() > MAX_PARTY_SIZE:
		carried_over.append(normalized_heroes[MAX_PARTY_SIZE])
		normalized_heroes.remove_at(MAX_PARTY_SIZE)
	var owned_ids := {}
	for normalized_hero in normalized_heroes:
		var normalized_id := String(normalized_hero["id"]).strip_edges()
		if owned_ids.has(normalized_id):
			return _invalid("дублирующийся id героя: %s" % normalized_id)
		owned_ids[normalized_id] = true
	var raw_reserve_value: Variant = root.get("reserve", null)
	if not carried_over.is_empty():
		var reserve_list: Array = []
		if typeof(raw_reserve_value) == TYPE_ARRAY:
			reserve_list = (raw_reserve_value as Array).duplicate()
		elif raw_reserve_value != null:
			return _invalid("поле reserve должно быть массивом")
		reserve_list.append_array(carried_over)
		raw_reserve_value = reserve_list
	var reserve_result := _validate_reserve(raw_reserve_value, owned_ids)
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
	# --- Схема v3 (этап 3): обязательные секции после миграции 2→3 ---------------
	for required_field in ["content_version", "world_seed", "exploration", "narrative", "npcs", "presentation"]:
		if not root.has(required_field):
			return _invalid("отсутствует поле %s" % required_field)
	var content_version_result := _validate_content_version(root.get("content_version", null))
	if not bool(content_version_result["ok"]):
		return _invalid(String(content_version_result["error"]))
	var world_seed_result := _validate_world_seed(root.get("world_seed", null))
	if not bool(world_seed_result["ok"]):
		return _invalid(String(world_seed_result["error"]))
	var exploration_result := _validate_exploration(root.get("exploration", null))
	if not bool(exploration_result["ok"]):
		return _invalid(String(exploration_result["error"]))
	var narrative_result := _validate_narrative(root.get("narrative", null))
	if not bool(narrative_result["ok"]):
		return _invalid(String(narrative_result["error"]))
	var npcs_result := _validate_npcs(root.get("npcs", null))
	if not bool(npcs_result["ok"]):
		return _invalid(String(npcs_result["error"]))
	var presentation_result := _validate_presentation(root.get("presentation", null))
	if not bool(presentation_result["ok"]):
		return _invalid(String(presentation_result["error"]))
	# Этап N3a: аддитивные поля v3 `zov` и `tutorial_done`. Старые v3-сохранения
	# без них получают дефолты (zov — нули; tutorial_done = true, чтобы не
	# блокировать уже идущую игру обучением).
	var zov_result := _validate_zov(root.get("zov", null))
	if not bool(zov_result["ok"]):
		return _invalid(String(zov_result["error"]))
	var tutorial_done_value := true
	if root.has("tutorial_done"):
		if typeof(root["tutorial_done"]) != TYPE_BOOL:
			return _invalid("поле tutorial_done должно быть bool")
		tutorial_done_value = bool(root["tutorial_done"])
	# Этап N3b: аддитивная секция floor_progress (мета забегов этажей).
	var floor_progress_result := _validate_floor_progress(root.get("floor_progress", null))
	if not bool(floor_progress_result["ok"]):
		return _invalid(String(floor_progress_result["error"]))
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
			"solo_start": solo_start_value,
			"content_version": String(content_version_result["value"]),
			"world_seed": int(world_seed_result["value"]),
			"exploration": exploration_result["exploration"],
			"narrative": narrative_result["narrative"],
			"npcs": npcs_result["npcs"],
			"presentation": presentation_result["presentation"],
			"zov": zov_result["zov"],
			"tutorial_done": tutorial_done_value,
			"floor_progress": floor_progress_result["floor_progress"]
		},
		"error": ""
	}

# Этап N3b: секция `floor_progress` — `{run_counter, floors:{floor_id:{first_clear,
# clears, best_stars, runs, unique_items, last_run, last_finalized_run_id}},
# last_report}`. Строгая проверка типов/ключей/лимитов; отсутствующая секция
# даёт дефолт (старые v2/v3-сейвы).
func _validate_floor_progress(raw: Variant) -> Dictionary:
	if raw == null:
		return {"ok": true, "error": "", "floor_progress": SaveMigrations.default_floor_progress_state()}
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "поле floor_progress должно быть объектом", "floor_progress": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if typeof(key) != TYPE_STRING or not FLOOR_PROGRESS_FIELDS.has(String(key)):
			return {"ok": false, "error": "неизвестное поле floor_progress: %s" % String(key), "floor_progress": {}}
	var run_counter := 0
	if source.has("run_counter"):
		var raw_counter: Variant = source["run_counter"]
		if not _is_integral_number(raw_counter) or int(raw_counter) < 0 or int(raw_counter) > MAX_FLOOR_COUNTER:
			return {"ok": false, "error": "floor_progress.run_counter должен быть целым 0..%d" % MAX_FLOOR_COUNTER, "floor_progress": {}}
		run_counter = int(raw_counter)
	var floors_result := _validate_floor_progress_floors(source.get("floors", {}))
	if not bool(floors_result["ok"]):
		return {"ok": false, "error": String(floors_result["error"]), "floor_progress": {}}
	var report_result := _validate_floor_report(source.get("last_report", {}))
	if not bool(report_result["ok"]):
		return {"ok": false, "error": String(report_result["error"]), "floor_progress": {}}
	return {
		"ok": true,
		"error": "",
		"floor_progress": {
			"run_counter": run_counter,
			"floors": floors_result["floors"],
			"last_report": report_result["report"]
		}
	}

func _validate_floor_progress_floors(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "floor_progress.floors должен быть объектом", "floors": {}}
	var source: Dictionary = raw
	if source.size() > MAX_FLOOR_PROGRESS_FLOORS:
		return {"ok": false, "error": "floor_progress.floors: слишком много этажей", "floors": {}}
	var result := {}
	for raw_key in source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "floor_progress.floors: ключ должен быть строкой", "floors": {}}
		var floor_id := String(raw_key).strip_edges()
		if not _is_save_segment(floor_id):
			return {"ok": false, "error": "floor_progress.floors: некорректный id этажа %s" % floor_id, "floors": {}}
		if result.has(floor_id):
			return {"ok": false, "error": "floor_progress.floors: дублирующийся id этажа %s" % floor_id, "floors": {}}
		var raw_entry: Variant = source[raw_key]
		if typeof(raw_entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "floor_progress.floors.%s должен быть объектом" % floor_id, "floors": {}}
		var entry: Dictionary = raw_entry
		for entry_key in entry.keys():
			if typeof(entry_key) != TYPE_STRING or not FLOOR_ENTRY_FIELDS.has(String(entry_key)):
				return {"ok": false, "error": "floor_progress.floors.%s: неизвестное поле %s" % [floor_id, String(entry_key)], "floors": {}}
		var normalized := {"first_clear": false, "clears": 0, "best_stars": 0, "runs": 0, "unique_items": {}, "last_run": {}, "last_finalized_run_id": 0}
		if entry.has("first_clear"):
			if typeof(entry["first_clear"]) != TYPE_BOOL:
				return {"ok": false, "error": "floor_progress.floors.%s.first_clear должен быть bool" % floor_id, "floors": {}}
			normalized["first_clear"] = bool(entry["first_clear"])
		for field in ["clears", "best_stars", "runs", "last_finalized_run_id"]:
			if not entry.has(field):
				continue
			var value: Variant = entry[field]
			if not _is_integral_number(value) or int(value) < 0 or int(value) > MAX_FLOOR_COUNTER:
				return {"ok": false, "error": "floor_progress.floors.%s.%s должен быть целым 0..%d" % [floor_id, field, MAX_FLOOR_COUNTER], "floors": {}}
			normalized[field] = int(value)
		if int(normalized["best_stars"]) > 3:
			return {"ok": false, "error": "floor_progress.floors.%s.best_stars должен быть 0..3" % floor_id, "floors": {}}
		if entry.has("unique_items"):
			var raw_unique: Variant = entry["unique_items"]
			if typeof(raw_unique) != TYPE_DICTIONARY:
				return {"ok": false, "error": "floor_progress.floors.%s.unique_items должен быть объектом" % floor_id, "floors": {}}
			var unique_source: Dictionary = raw_unique
			if unique_source.size() > MAX_FLOOR_UNIQUE_ITEMS:
				return {"ok": false, "error": "floor_progress.floors.%s.unique_items: слишком много записей" % floor_id, "floors": {}}
			var unique := {}
			for raw_item_key in unique_source.keys():
				if typeof(raw_item_key) != TYPE_STRING:
					return {"ok": false, "error": "floor_progress.floors.%s.unique_items: ключ должен быть строкой" % floor_id, "floors": {}}
				var item_key := String(raw_item_key).strip_edges()
				if not _is_save_segment(item_key):
					return {"ok": false, "error": "floor_progress.floors.%s.unique_items: некорректный id предмета %s" % [floor_id, item_key], "floors": {}}
				if typeof(unique_source[raw_item_key]) != TYPE_BOOL or not bool(unique_source[raw_item_key]):
					return {"ok": false, "error": "floor_progress.floors.%s.unique_items.%s должен быть true" % [floor_id, item_key], "floors": {}}
				unique[item_key] = true
			normalized["unique_items"] = unique
		if entry.has("last_run"):
			var raw_last: Variant = entry["last_run"]
			if typeof(raw_last) != TYPE_DICTIONARY:
				return {"ok": false, "error": "floor_progress.floors.%s.last_run должен быть объектом" % floor_id, "floors": {}}
			var last_source: Dictionary = raw_last
			for last_key in last_source.keys():
				if typeof(last_key) != TYPE_STRING or not FLOOR_LAST_RUN_FIELDS.has(String(last_key)):
					return {"ok": false, "error": "floor_progress.floors.%s.last_run: неизвестное поле %s" % [floor_id, String(last_key)], "floors": {}}
			var last_run := {"run_id": 0, "stars": 0, "cleared": false, "first_clear": false, "result": ""}
			if last_source.has("run_id"):
				if not _is_integral_number(last_source["run_id"]) or int(last_source["run_id"]) < 0 or int(last_source["run_id"]) > MAX_FLOOR_COUNTER:
					return {"ok": false, "error": "floor_progress.floors.%s.last_run.run_id должен быть целым 0..%d" % [floor_id, MAX_FLOOR_COUNTER], "floors": {}}
				last_run["run_id"] = int(last_source["run_id"])
			if last_source.has("stars"):
				if not _is_integral_number(last_source["stars"]) or int(last_source["stars"]) < 0 or int(last_source["stars"]) > 3:
					return {"ok": false, "error": "floor_progress.floors.%s.last_run.stars должен быть 0..3" % floor_id, "floors": {}}
				last_run["stars"] = int(last_source["stars"])
			for bool_field in ["cleared", "first_clear"]:
				if not last_source.has(bool_field):
					continue
				if typeof(last_source[bool_field]) != TYPE_BOOL:
					return {"ok": false, "error": "floor_progress.floors.%s.last_run.%s должен быть bool" % [floor_id, bool_field], "floors": {}}
				last_run[bool_field] = bool(last_source[bool_field])
			if last_source.has("result"):
				var result_text: Variant = last_source["result"]
				if typeof(result_text) != TYPE_STRING or not ["", "completed", "aborted", "failed"].has(String(result_text)):
					return {"ok": false, "error": "floor_progress.floors.%s.last_run.result: недопустимое значение" % floor_id, "floors": {}}
				last_run["result"] = String(result_text)
			normalized["last_run"] = last_run
		result[floor_id] = normalized
	return {"ok": true, "error": "", "floors": result}

func _validate_floor_report(raw: Variant) -> Dictionary:
	if raw == null:
		return {"ok": true, "error": "", "report": {}}
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "floor_progress.last_report должен быть объектом", "report": {}}
	var source: Dictionary = raw
	if source.is_empty():
		return {"ok": true, "error": "", "report": {}}
	for key in source.keys():
		if typeof(key) != TYPE_STRING or not FLOOR_REPORT_FIELDS.has(String(key)):
			return {"ok": false, "error": "floor_progress.last_report: неизвестное поле %s" % String(key), "report": {}}
	var result := {}
	for field in ["floor_id", "floor_name", "mode", "result", "summary_text"]:
		if not source.has(field):
			continue
		if typeof(source[field]) != TYPE_STRING:
			return {"ok": false, "error": "floor_progress.last_report.%s должен быть строкой" % field, "report": {}}
		var text := String(source[field]).strip_edges()
		if field == "floor_id" and not text.is_empty() and not _is_save_segment(text):
			return {"ok": false, "error": "floor_progress.last_report.floor_id: некорректный id", "report": {}}
		if field == "mode" and not ["", "live", "auto"].has(text):
			return {"ok": false, "error": "floor_progress.last_report.mode: недопустимое значение", "report": {}}
		if field == "result" and not ["", "completed", "failed", "aborted"].has(text):
			return {"ok": false, "error": "floor_progress.last_report.result: недопустимое значение", "report": {}}
		var max_len := 2048 if field == "summary_text" else 128
		if text.length() > max_len:
			return {"ok": false, "error": "floor_progress.last_report.%s: слишком длинная строка" % field, "report": {}}
		result[field] = text
	for field in ["run_id", "run_seed", "rooms_visited", "chests_opened", "chests_total", "encounters_won", "encounters_lost", "steps", "gold_delta", "seals_delta", "xp_delta", "sparks_delta"]:
		if not source.has(field):
			continue
		var value: Variant = source[field]
		if not _is_integral_number(value) or int(value) < 0 or int(value) > 2147483647:
			return {"ok": false, "error": "floor_progress.last_report.%s должен быть неотрицательным целым" % field, "report": {}}
		result[field] = int(value)
	if source.has("stars"):
		if not _is_integral_number(source["stars"]) or int(source["stars"]) < 0 or int(source["stars"]) > 3:
			return {"ok": false, "error": "floor_progress.last_report.stars должен быть 0..3", "report": {}}
		result["stars"] = int(source["stars"])
	if source.has("best_stars"):
		if not _is_integral_number(source["best_stars"]) or int(source["best_stars"]) < 0 or int(source["best_stars"]) > 3:
			return {"ok": false, "error": "floor_progress.last_report.best_stars должен быть 0..3", "report": {}}
		result["best_stars"] = int(source["best_stars"])
	for field in ["first_clear", "cleared", "repeat"]:
		if not source.has(field):
			continue
		if typeof(source[field]) != TYPE_BOOL:
			return {"ok": false, "error": "floor_progress.last_report.%s должен быть bool" % field, "report": {}}
		result[field] = bool(source[field])
	return {"ok": true, "error": "", "report": result}

# Этап N3a: секция `zov` — `{seals: int 0..2^31-1, sparks: {character_id: int
# 0..MAX_ZOV_SPARK_VALUE}, summon: {total_pulls, pulls_since_sr_plus,
# pulls_since_ssr}}`. Строгая проверка типов/ключей/лимитов; отсутствующая
# секция даёт дефолты (старые v2/v3-сейвы).
func _validate_zov(raw: Variant) -> Dictionary:
	if raw == null:
		return {"ok": true, "error": "", "zov": SaveMigrations.default_zov_state()}
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "поле zov должно быть объектом", "zov": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if typeof(key) != TYPE_STRING or not ZOV_FIELDS.has(String(key)):
			return {"ok": false, "error": "неизвестное поле zov: %s" % String(key), "zov": {}}
	var seals_value := 0
	if source.has("seals"):
		var raw_seals: Variant = source["seals"]
		if not _is_integral_number(raw_seals) or int(raw_seals) < 0 or int(raw_seals) > MAX_ZOV_COUNTER:
			return {"ok": false, "error": "zov.seals должен быть целым 0..%d" % MAX_ZOV_COUNTER, "zov": {}}
		seals_value = int(raw_seals)
	var sparks_value := {}
	if source.has("sparks"):
		var raw_sparks: Variant = source["sparks"]
		if typeof(raw_sparks) != TYPE_DICTIONARY:
			return {"ok": false, "error": "zov.sparks должен быть объектом", "zov": {}}
		var sparks_source: Dictionary = raw_sparks
		if sparks_source.size() > MAX_ZOV_SPARK_KEYS:
			return {"ok": false, "error": "zov.sparks: слишком много записей (максимум %d)" % MAX_ZOV_SPARK_KEYS, "zov": {}}
		for raw_key in sparks_source.keys():
			if typeof(raw_key) != TYPE_STRING:
				return {"ok": false, "error": "zov.sparks: ключ должен быть строкой", "zov": {}}
			var character_id := String(raw_key).strip_edges()
			if not _is_save_segment(character_id):
				return {"ok": false, "error": "zov.sparks: некорректный id персонажа '%s'" % String(raw_key), "zov": {}}
			var count_value: Variant = sparks_source[raw_key]
			if not _is_integral_number(count_value) or int(count_value) < 0 or int(count_value) > MAX_ZOV_SPARK_VALUE:
				return {"ok": false, "error": "zov.sparks.%s должен быть целым 0..%d" % [character_id, MAX_ZOV_SPARK_VALUE], "zov": {}}
			if sparks_value.has(character_id):
				return {"ok": false, "error": "zov.sparks: дублирующийся id после нормализации: %s" % character_id, "zov": {}}
			if int(count_value) > 0:
				sparks_value[character_id] = int(count_value)
	var summon_value := {"total_pulls": 0, "pulls_since_sr_plus": 0, "pulls_since_ssr": 0}
	if source.has("summon"):
		var raw_summon: Variant = source["summon"]
		if typeof(raw_summon) != TYPE_DICTIONARY:
			return {"ok": false, "error": "zov.summon должен быть объектом", "zov": {}}
		var summon_source: Dictionary = raw_summon
		for key in summon_source.keys():
			if typeof(key) != TYPE_STRING or not ZOV_SUMMON_FIELDS.has(String(key)):
				return {"ok": false, "error": "zov.summon: неизвестное поле %s" % String(key), "zov": {}}
		for field in ZOV_SUMMON_FIELDS:
			if not summon_source.has(field):
				continue
			var counter_value: Variant = summon_source[field]
			if not _is_integral_number(counter_value) or int(counter_value) < 0 or int(counter_value) > MAX_ZOV_COUNTER:
				return {"ok": false, "error": "zov.summon.%s должен быть целым 0..%d" % [String(field), MAX_ZOV_COUNTER], "zov": {}}
			summon_value[String(field)] = int(counter_value)
	return {"ok": true, "error": "", "zov": {"seals": seals_value, "sparks": sparks_value, "summon": summon_value}}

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
	# Этап N3a: маркеры авторского происхождения героя (в т.ч. обученного
	# авторского не-бойца) проверяются строго: типы, slug id шаблона и безопасный
	# путь портрета — повреждённый сейв не должен влиять на уникальность/H1/UI.
	if hero.has("content_source"):
		if typeof(hero["content_source"]) != TYPE_STRING or not _is_save_segment(String(hero["content_source"]).strip_edges()):
			return {"ok": false, "error": "у героя #%d поле content_source должно быть непустым slug [a-z0-9_]" % (index + 1), "hero": {}}
		normalized["content_source"] = String(hero["content_source"]).strip_edges()
	if hero.has("authored_citizen"):
		if typeof(hero["authored_citizen"]) != TYPE_STRING or not _is_save_segment(String(hero["authored_citizen"]).strip_edges()):
			return {"ok": false, "error": "у героя #%d поле authored_citizen должно быть непустым slug [a-z0-9_]" % (index + 1), "hero": {}}
		normalized["authored_citizen"] = String(hero["authored_citizen"]).strip_edges()
	if hero.has("citizen_portrait"):
		var portrait_text: Variant = hero["citizen_portrait"]
		var portrait_ok := typeof(portrait_text) == TYPE_STRING
		if portrait_ok:
			var portrait_path := String(portrait_text).strip_edges()
			portrait_ok = not portrait_path.is_empty() and portrait_path.length() <= MAX_REF_LENGTH and portrait_path.begins_with("res://content/citizens/") and portrait_path.ends_with("/portrait.png") and not portrait_path.contains("..") and not portrait_path.contains("\\")
		if not portrait_ok:
			return {"ok": false, "error": "у героя #%d поле citizen_portrait должно быть путём res://content/citizens/<id>/portrait.png" % (index + 1), "hero": {}}
		normalized["citizen_portrait"] = String(portrait_text).strip_edges()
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

# --- Схема v3: content_version / world_seed / exploration / narrative / npcs / presentation ---

func _validate_content_version(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_STRING:
		return {"ok": false, "error": "поле content_version должно быть строкой", "value": ""}
	var text := String(raw).strip_edges()
	if text.is_empty():
		return {"ok": false, "error": "поле content_version не может быть пустым", "value": ""}
	if text.length() > CONTENT_VERSION_MAX_LENGTH:
		return {"ok": false, "error": "поле content_version: слишком длинная строка", "value": ""}
	return {"ok": true, "error": "", "value": text}

func _validate_world_seed(raw: Variant) -> Dictionary:
	if not _is_integral_number(raw):
		return {"ok": false, "error": "поле world_seed должно быть целым числом", "value": 0}
	var value := int(raw)
	if value < 1:
		return {"ok": false, "error": "world_seed должен быть положительным", "value": 0}
	return {"ok": true, "error": "", "value": value}

func _is_save_segment(text: String) -> bool:
	if text.is_empty() or text.length() > MAX_SAVE_ID_LENGTH:
		return false
	for index in range(text.length()):
		var code := text.unicode_at(index)
		if (code >= 48 and code <= 57) or (code >= 97 and code <= 122) or code == 95:
			continue
		return false
	return true

func _is_floor_ref(ref: String) -> bool:
	if ref.length() > MAX_REF_LENGTH:
		return false
	var parts := ref.split("/", true)
	return parts.size() == 2 and String(parts[0]) == "floors" and _is_save_segment(String(parts[1]))

func _is_floor_sub_ref(ref: String, section: String) -> bool:
	if ref.length() > MAX_REF_LENGTH:
		return false
	var parts := ref.split("/", true)
	return parts.size() == 4 and String(parts[0]) == "floors" and _is_save_segment(String(parts[1])) and String(parts[2]) == section and _is_save_segment(String(parts[3]))

func _check_map_key(kind: String, text: String) -> bool:
	match kind:
		"flag", "slug":
			return not text.is_empty() and text.length() <= MAX_SAVE_ID_LENGTH
		"room_ref":
			return _is_floor_sub_ref(text, "rooms")
		"trigger_ref":
			return _is_floor_sub_ref(text, "triggers")
		"reward_ref":
			return _is_floor_sub_ref(text, "rewards")
	return false

func _validate_true_map(raw: Variant, label: String, max_keys: int, key_kind: String) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "%s должен быть объектом" % label, "map": {}}
	var source: Dictionary = raw
	if source.size() > max_keys:
		return {"ok": false, "error": "%s: слишком много записей" % label, "map": {}}
	var result := {}
	for raw_key in source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "%s: ключ должен быть строкой" % label, "map": {}}
		var key_text := String(raw_key).strip_edges()
		if not _check_map_key(key_kind, key_text):
			return {"ok": false, "error": "%s: некорректный ключ %s" % [label, key_text], "map": {}}
		if result.has(key_text):
			return {"ok": false, "error": "%s: дублирующийся ключ после нормализации: %s" % [label, key_text], "map": {}}
		var value: Variant = source[raw_key]
		if typeof(value) != TYPE_BOOL or not bool(value):
			return {"ok": false, "error": "%s.%s должен быть true" % [label, key_text], "map": {}}
		result[key_text] = true
	return {"ok": true, "error": "", "map": result}

func _validate_ref_list(raw: Variant, label: String, section: String, max_items: int, allow_location: bool = false) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "%s должен быть массивом" % label, "list": []}
	var items: Array = raw
	if items.size() > max_items:
		return {"ok": false, "error": "%s: слишком много элементов" % label, "list": []}
	var seen := {}
	var result: Array = []
	for raw_item in items:
		if typeof(raw_item) != TYPE_STRING:
			return {"ok": false, "error": "%s: элементы должны быть строками" % label, "list": []}
		var ref := String(raw_item).strip_edges()
		var valid := _is_floor_ref(ref) if allow_location else _is_floor_sub_ref(ref, section)
		if not valid:
			return {"ok": false, "error": "%s: некорректная ссылка %s" % [label, ref], "list": []}
		if seen.has(ref):
			return {"ok": false, "error": "%s: дублирующаяся ссылка %s" % [label, ref], "list": []}
		seen[ref] = true
		result.append(ref)
	return {"ok": true, "error": "", "list": result}

func _validate_exploration_position(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "exploration.position должен быть объектом", "position": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if typeof(key) != TYPE_STRING or not ["x", "y"].has(String(key)):
			return {"ok": false, "error": "exploration.position: неизвестное поле %s" % String(key), "position": {}}
	if not source.has("x") or not source.has("y"):
		return {"ok": false, "error": "exploration.position: требуются поля x и y", "position": {}}
	var coords := {}
	for field in ["x", "y"]:
		var value: Variant = source[field]
		if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
			return {"ok": false, "error": "exploration.position.%s должен быть числом" % field, "position": {}}
		var number := float(value)
		if not is_finite(number) or absf(number) > 1000000.0:
			return {"ok": false, "error": "exploration.position.%s вне допустимого диапазона" % field, "position": {}}
		coords[field] = number
	return {"ok": true, "error": "", "position": coords}

func _validate_exploration_rooms(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "exploration.rooms должен быть объектом", "rooms": {}}
	var source: Dictionary = raw
	if source.size() > MAX_EXPLORATION_ROOMS:
		return {"ok": false, "error": "exploration.rooms: слишком много записей", "rooms": {}}
	var result := {}
	for raw_key in source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "exploration.rooms: ключ должен быть строкой", "rooms": {}}
		var ref := String(raw_key).strip_edges()
		if not _is_floor_sub_ref(ref, "rooms"):
			return {"ok": false, "error": "exploration.rooms: некорректная ссылка комнаты %s" % ref, "rooms": {}}
		if result.has(ref):
			return {"ok": false, "error": "exploration.rooms: дублирующийся ключ после нормализации: %s" % ref, "rooms": {}}
		var raw_entry: Variant = source[raw_key]
		if typeof(raw_entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "exploration.rooms.%s должен быть объектом" % ref, "rooms": {}}
		var entry: Dictionary = raw_entry
		for entry_key in entry.keys():
			if typeof(entry_key) != TYPE_STRING or not ["visited", "cleared"].has(String(entry_key)):
				return {"ok": false, "error": "exploration.rooms.%s: неизвестное поле %s" % [ref, String(entry_key)], "rooms": {}}
		var visited := false
		var cleared := false
		if entry.has("visited"):
			if typeof(entry["visited"]) != TYPE_BOOL:
				return {"ok": false, "error": "exploration.rooms.%s.visited должен быть bool" % ref, "rooms": {}}
			visited = bool(entry["visited"])
		if entry.has("cleared"):
			if typeof(entry["cleared"]) != TYPE_BOOL:
				return {"ok": false, "error": "exploration.rooms.%s.cleared должен быть bool" % ref, "rooms": {}}
			cleared = bool(entry["cleared"])
		result[ref] = {"visited": visited, "cleared": cleared}
	return {"ok": true, "error": "", "rooms": result}

func _validate_exploration_objects(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "exploration.objects должен быть объектом", "objects": {}}
	var source: Dictionary = raw
	if source.size() > MAX_EXPLORATION_OBJECTS:
		return {"ok": false, "error": "exploration.objects: слишком много записей", "objects": {}}
	var result := {}
	for raw_key in source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "exploration.objects: ключ должен быть строкой", "objects": {}}
		var ref := String(raw_key).strip_edges()
		if not _is_floor_sub_ref(ref, "objects"):
			return {"ok": false, "error": "exploration.objects: некорректный persistence_id %s" % ref, "objects": {}}
		if result.has(ref):
			return {"ok": false, "error": "exploration.objects: дублирующийся ключ после нормализации: %s" % ref, "objects": {}}
		var raw_entry: Variant = source[raw_key]
		if typeof(raw_entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "exploration.objects.%s должен быть объектом" % ref, "objects": {}}
		var entry: Dictionary = raw_entry
		for entry_key in entry.keys():
			if typeof(entry_key) != TYPE_STRING or not ["state", "interactions", "consumed"].has(String(entry_key)):
				return {"ok": false, "error": "exploration.objects.%s: неизвестное поле %s" % [ref, String(entry_key)], "objects": {}}
		var state_text := ""
		if entry.has("state"):
			if typeof(entry["state"]) != TYPE_STRING:
				return {"ok": false, "error": "exploration.objects.%s.state должен быть строкой" % ref, "objects": {}}
			state_text = String(entry["state"]).strip_edges()
			if state_text.length() > 32:
				return {"ok": false, "error": "exploration.objects.%s.state: слишком длинная строка" % ref, "objects": {}}
		var interactions := 0
		if entry.has("interactions"):
			if not _is_integral_number(entry["interactions"]) or int(entry["interactions"]) < 0:
				return {"ok": false, "error": "exploration.objects.%s.interactions должен быть неотрицательным целым" % ref, "objects": {}}
			interactions = int(entry["interactions"])
		var consumed := false
		if entry.has("consumed"):
			if typeof(entry["consumed"]) != TYPE_BOOL:
				return {"ok": false, "error": "exploration.objects.%s.consumed должен быть bool" % ref, "objects": {}}
			consumed = bool(entry["consumed"])
		result[ref] = {"state": state_text, "interactions": interactions, "consumed": consumed}
	return {"ok": true, "error": "", "objects": result}

func _validate_exploration_encounters(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "exploration.encounters должен быть объектом", "encounters": {}}
	var source: Dictionary = raw
	if source.size() > MAX_EXPLORATION_ENCOUNTERS:
		return {"ok": false, "error": "exploration.encounters: слишком много записей", "encounters": {}}
	var result := {}
	for raw_key in source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "exploration.encounters: ключ должен быть строкой", "encounters": {}}
		var ref := String(raw_key).strip_edges()
		if not _is_floor_sub_ref(ref, "encounters"):
			return {"ok": false, "error": "exploration.encounters: некорректная ссылка встречи %s" % ref, "encounters": {}}
		if result.has(ref):
			return {"ok": false, "error": "exploration.encounters: дублирующийся ключ после нормализации: %s" % ref, "encounters": {}}
		var raw_entry: Variant = source[raw_key]
		if typeof(raw_entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "exploration.encounters.%s должен быть объектом" % ref, "encounters": {}}
		var entry: Dictionary = raw_entry
		for entry_key in entry.keys():
			if typeof(entry_key) != TYPE_STRING or not ["triggered", "cleared", "trigger_ref", "attempts"].has(String(entry_key)):
				return {"ok": false, "error": "exploration.encounters.%s: неизвестное поле %s" % [ref, String(entry_key)], "encounters": {}}
		var triggered := false
		var cleared := false
		var trigger_ref := ""
		var attempts := 0
		if entry.has("triggered"):
			if typeof(entry["triggered"]) != TYPE_BOOL:
				return {"ok": false, "error": "exploration.encounters.%s.triggered должен быть bool" % ref, "encounters": {}}
			triggered = bool(entry["triggered"])
		if entry.has("cleared"):
			if typeof(entry["cleared"]) != TYPE_BOOL:
				return {"ok": false, "error": "exploration.encounters.%s.cleared должен быть bool" % ref, "encounters": {}}
			cleared = bool(entry["cleared"])
		if entry.has("trigger_ref"):
			if typeof(entry["trigger_ref"]) != TYPE_STRING:
				return {"ok": false, "error": "exploration.encounters.%s.trigger_ref должен быть строкой" % ref, "encounters": {}}
			trigger_ref = String(entry["trigger_ref"]).strip_edges()
			if trigger_ref.length() > MAX_REF_LENGTH:
				return {"ok": false, "error": "exploration.encounters.%s.trigger_ref: слишком длинная строка" % ref, "encounters": {}}
		if entry.has("attempts"):
			# Этап 4: счётчик попыток встречи (аддитивное поле v3; retry меняет seed).
			if typeof(entry["attempts"]) == TYPE_BOOL or not SaveMigrations.is_integral_int32(entry["attempts"]):
				return {"ok": false, "error": "exploration.encounters.%s.attempts должен быть целым числом" % ref, "encounters": {}}
			attempts = int(entry["attempts"])
			if attempts < 0 or attempts > 1000000:
				return {"ok": false, "error": "exploration.encounters.%s.attempts вне допустимого диапазона" % ref, "encounters": {}}
		var normalized_entry := {"triggered": triggered, "cleared": cleared, "trigger_ref": trigger_ref}
		if attempts > 0:
			normalized_entry["attempts"] = attempts
		result[ref] = normalized_entry
	return {"ok": true, "error": "", "encounters": result}

func _validate_world_items(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "exploration.world_items должен быть объектом", "items": {}}
	var source: Dictionary = raw
	if source.size() > MAX_WORLD_ITEMS:
		return {"ok": false, "error": "exploration.world_items: слишком много записей", "items": {}}
	var result := {}
	for raw_key in source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "exploration.world_items: ключ должен быть строкой", "items": {}}
		var item_key := String(raw_key).strip_edges()
		if not _is_save_segment(item_key):
			return {"ok": false, "error": "exploration.world_items: некорректный id предмета %s" % item_key, "items": {}}
		if result.has(item_key):
			return {"ok": false, "error": "exploration.world_items: дублирующийся ключ после нормализации: %s" % item_key, "items": {}}
		var raw_entry: Variant = source[raw_key]
		if typeof(raw_entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "exploration.world_items.%s должен быть объектом" % item_key, "items": {}}
		var entry: Dictionary = raw_entry
		for entry_key in entry.keys():
			if typeof(entry_key) != TYPE_STRING or not ["id", "name", "category", "quantity"].has(String(entry_key)):
				return {"ok": false, "error": "exploration.world_items.%s: неизвестное поле %s" % [item_key, String(entry_key)], "items": {}}
		for required in ["id", "name", "category", "quantity"]:
			if not entry.has(required):
				return {"ok": false, "error": "exploration.world_items.%s: отсутствует поле %s" % [item_key, required], "items": {}}
		if typeof(entry["id"]) != TYPE_STRING or String(entry["id"]).strip_edges() != item_key:
			return {"ok": false, "error": "exploration.world_items.%s.id должен совпадать с ключом" % item_key, "items": {}}
		if typeof(entry["name"]) != TYPE_STRING or String(entry["name"]).strip_edges().is_empty() or String(entry["name"]).strip_edges().length() > 128:
			return {"ok": false, "error": "exploration.world_items.%s.name должен быть непустой строкой" % item_key, "items": {}}
		if typeof(entry["category"]) != TYPE_STRING or String(entry["category"]).strip_edges().is_empty() or String(entry["category"]).strip_edges().length() > 32:
			return {"ok": false, "error": "exploration.world_items.%s.category должен быть непустой строкой" % item_key, "items": {}}
		if not _is_integral_number(entry["quantity"]) or int(entry["quantity"]) < 1:
			return {"ok": false, "error": "exploration.world_items.%s.quantity должен быть положительным целым" % item_key, "items": {}}
		result[item_key] = {
			"id": item_key,
			"name": String(entry["name"]).strip_edges(),
			"category": String(entry["category"]).strip_edges(),
			"quantity": int(entry["quantity"])
		}
	return {"ok": true, "error": "", "items": result}

func _validate_exploration(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "поле exploration должно быть объектом", "exploration": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if typeof(key) != TYPE_STRING or not EXPLORATION_FIELDS.has(String(key)):
			return {"ok": false, "error": "неизвестное поле exploration: %s" % String(key), "exploration": {}}
	var location_ref := SaveMigrations.DEFAULT_LOCATION_REF
	if source.has("location_ref"):
		if typeof(source["location_ref"]) != TYPE_STRING:
			return {"ok": false, "error": "exploration.location_ref должен быть строкой", "exploration": {}}
		location_ref = String(source["location_ref"]).strip_edges()
		if not location_ref.is_empty() and not _is_floor_ref(location_ref):
			return {"ok": false, "error": "exploration.location_ref: некорректная ссылка %s" % location_ref, "exploration": {}}
	var room_ref := ""
	if source.has("room_ref"):
		if typeof(source["room_ref"]) != TYPE_STRING:
			return {"ok": false, "error": "exploration.room_ref должен быть строкой", "exploration": {}}
		room_ref = String(source["room_ref"]).strip_edges()
		if not room_ref.is_empty() and not _is_floor_sub_ref(room_ref, "rooms"):
			return {"ok": false, "error": "exploration.room_ref: некорректная ссылка %s" % room_ref, "exploration": {}}
	if not room_ref.is_empty():
		if location_ref.is_empty() or not room_ref.begins_with(location_ref + "/rooms/"):
			return {"ok": false, "error": "exploration.room_ref не относится к exploration.location_ref", "exploration": {}}
	var position := {"x": 0.0, "y": 0.0}
	if source.has("position"):
		var position_result := _validate_exploration_position(source["position"])
		if not bool(position_result["ok"]):
			return {"ok": false, "error": String(position_result["error"]), "exploration": {}}
		position = position_result["position"]
	var facing := "down"
	if source.has("facing"):
		if typeof(source["facing"]) != TYPE_STRING or not FACINGS.has(String(source["facing"])):
			return {"ok": false, "error": "exploration.facing должен быть одним из down/up/left/right", "exploration": {}}
		facing = String(source["facing"])
	var leader_hero_id := ""
	if source.has("leader_hero_id"):
		if typeof(source["leader_hero_id"]) != TYPE_STRING:
			return {"ok": false, "error": "exploration.leader_hero_id должен быть строкой", "exploration": {}}
		leader_hero_id = String(source["leader_hero_id"]).strip_edges()
		if leader_hero_id.length() > MAX_SAVE_ID_LENGTH:
			return {"ok": false, "error": "exploration.leader_hero_id: слишком длинный id", "exploration": {}}
	var visited_result := _validate_ref_list(source.get("visited_locations", []), "exploration.visited_locations", "", MAX_VISITED_LOCATIONS, true)
	if not bool(visited_result["ok"]):
		return {"ok": false, "error": String(visited_result["error"]), "exploration": {}}
	var rooms_result := _validate_exploration_rooms(source.get("rooms", {}))
	if not bool(rooms_result["ok"]):
		return {"ok": false, "error": String(rooms_result["error"]), "exploration": {}}
	var objects_result := _validate_exploration_objects(source.get("objects", {}))
	if not bool(objects_result["ok"]):
		return {"ok": false, "error": String(objects_result["error"]), "exploration": {}}
	var encounters_done_result := _validate_ref_list(source.get("encounters_done", []), "exploration.encounters_done", "encounters", MAX_EXPLORATION_ENCOUNTERS)
	if not bool(encounters_done_result["ok"]):
		return {"ok": false, "error": String(encounters_done_result["error"]), "exploration": {}}
	var flags_result := _validate_true_map(source.get("flags", {}), "exploration.flags", MAX_EXPLORATION_FLAGS, "flag")
	if not bool(flags_result["ok"]):
		return {"ok": false, "error": String(flags_result["error"]), "exploration": {}}
	var discovered_result := _validate_true_map(source.get("discovered", {}), "exploration.discovered", MAX_EXPLORATION_DISCOVERED, "room_ref")
	if not bool(discovered_result["ok"]):
		return {"ok": false, "error": String(discovered_result["error"]), "exploration": {}}
	var triggers_result := _validate_true_map(source.get("triggers", {}), "exploration.triggers", MAX_EXPLORATION_TRIGGERS, "trigger_ref")
	if not bool(triggers_result["ok"]):
		return {"ok": false, "error": String(triggers_result["error"]), "exploration": {}}
	var encounters_result := _validate_exploration_encounters(source.get("encounters", {}))
	if not bool(encounters_result["ok"]):
		return {"ok": false, "error": String(encounters_result["error"]), "exploration": {}}
	var reward_claims_result := _validate_true_map(source.get("reward_claims", {}), "exploration.reward_claims", MAX_REWARD_CLAIMS, "reward_ref")
	if not bool(reward_claims_result["ok"]):
		return {"ok": false, "error": String(reward_claims_result["error"]), "exploration": {}}
	var world_items_result := _validate_world_items(source.get("world_items", {}))
	if not bool(world_items_result["ok"]):
		return {"ok": false, "error": String(world_items_result["error"]), "exploration": {}}
	# Этап N3b: маркер активного забега этажа (аддитивные поля v3).
	var run_floor_id := ""
	if source.has("run_floor_id"):
		if typeof(source["run_floor_id"]) != TYPE_STRING:
			return {"ok": false, "error": "exploration.run_floor_id должен быть строкой", "exploration": {}}
		run_floor_id = String(source["run_floor_id"]).strip_edges()
		if not run_floor_id.is_empty() and not _is_save_segment(run_floor_id):
			return {"ok": false, "error": "exploration.run_floor_id: некорректный id этажа %s" % run_floor_id, "exploration": {}}
	var run_id := 0
	if source.has("run_id"):
		var raw_run_id: Variant = source["run_id"]
		if typeof(raw_run_id) == TYPE_BOOL or not _is_integral_number(raw_run_id) or int(raw_run_id) < 0 or int(raw_run_id) > 1000000000:
			return {"ok": false, "error": "exploration.run_id должен быть целым 0..1000000000", "exploration": {}}
		run_id = int(raw_run_id)
	if run_floor_id.is_empty():
		run_id = 0
	elif run_id < 1:
		# Инвариант: активный забег всегда имеет положительный номер (run_counter
		# начинается с 1). Маркер без номера — повреждённый/залипший сейв.
		return {"ok": false, "error": "exploration.run_id должен быть >= 1 при активном run_floor_id", "exploration": {}}
	# Этап N3b: базовая линия забега (дельты отчёта); пустой объект или 4 счётчика.
	var run_baseline := {}
	if source.has("run_baseline"):
		var raw_baseline: Variant = source["run_baseline"]
		if typeof(raw_baseline) != TYPE_DICTIONARY:
			return {"ok": false, "error": "exploration.run_baseline должен быть объектом", "exploration": {}}
		var baseline_source: Dictionary = raw_baseline
		if not baseline_source.is_empty():
			for baseline_key in baseline_source.keys():
				if typeof(baseline_key) != TYPE_STRING or not ["gold", "seals", "xp", "sparks"].has(String(baseline_key)):
					return {"ok": false, "error": "exploration.run_baseline: неизвестное поле %s" % String(baseline_key), "exploration": {}}
			for baseline_field in ["gold", "seals", "xp", "sparks"]:
				if not baseline_source.has(baseline_field):
					return {"ok": false, "error": "exploration.run_baseline: отсутствует поле %s" % baseline_field, "exploration": {}}
				var baseline_value: Variant = baseline_source[baseline_field]
				if typeof(baseline_value) == TYPE_BOOL or not _is_integral_number(baseline_value) or int(baseline_value) < 0 or int(baseline_value) > 2147483647:
					return {"ok": false, "error": "exploration.run_baseline.%s должен быть неотрицательным целым" % baseline_field, "exploration": {}}
				run_baseline[baseline_field] = int(baseline_value)
		if run_floor_id.is_empty():
			run_baseline = {}
	return {
		"ok": true,
		"error": "",
		"exploration": {
			"location_ref": location_ref,
			"room_ref": room_ref,
			"position": position,
			"facing": facing,
			"leader_hero_id": leader_hero_id,
			"visited_locations": visited_result["list"],
			"rooms": rooms_result["rooms"],
			"objects": objects_result["objects"],
			"encounters_done": encounters_done_result["list"],
			"flags": flags_result["map"],
			"discovered": discovered_result["map"],
			"triggers": triggers_result["map"],
			"encounters": encounters_result["encounters"],
			"reward_claims": reward_claims_result["map"],
			"world_items": world_items_result["items"],
			"run_floor_id": run_floor_id,
			"run_id": run_id,
			"run_baseline": run_baseline
		}
	}

func _validate_string_list(raw: Variant, label: String, max_items: int, max_length: int) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "%s должен быть массивом" % label, "list": []}
	var items: Array = raw
	if items.size() > max_items:
		return {"ok": false, "error": "%s: слишком много элементов" % label, "list": []}
	var seen := {}
	var result: Array = []
	for raw_item in items:
		if typeof(raw_item) != TYPE_STRING:
			return {"ok": false, "error": "%s: элементы должны быть строками" % label, "list": []}
		var text := String(raw_item).strip_edges()
		if text.is_empty() or text.length() > max_length:
			return {"ok": false, "error": "%s: некорректная строка" % label, "list": []}
		if seen.has(text):
			return {"ok": false, "error": "%s: дублирующаяся строка %s" % [label, text], "list": []}
		seen[text] = true
		result.append(text)
	return {"ok": true, "error": "", "list": result}

func _validate_narrative(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "поле narrative должно быть объектом", "narrative": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if typeof(key) != TYPE_STRING or not NARRATIVE_FIELDS.has(String(key)):
			return {"ok": false, "error": "неизвестное поле narrative: %s" % String(key), "narrative": {}}
	var flags_result := _validate_true_map(source.get("flags", {}), "narrative.flags", MAX_NARRATIVE_FLAGS, "flag")
	if not bool(flags_result["ok"]):
		return {"ok": false, "error": String(flags_result["error"]), "narrative": {}}
	var seen_result := _validate_string_list(source.get("seen", []), "narrative.seen", MAX_NARRATIVE_LIST, MAX_NARRATIVE_ENTRY_LENGTH)
	if not bool(seen_result["ok"]):
		return {"ok": false, "error": String(seen_result["error"]), "narrative": {}}
	var codex_result := _validate_string_list(source.get("codex", []), "narrative.codex", MAX_NARRATIVE_LIST, MAX_NARRATIVE_ENTRY_LENGTH)
	if not bool(codex_result["ok"]):
		return {"ok": false, "error": String(codex_result["error"]), "narrative": {}}
	var arc := ""
	if source.has("arc"):
		if typeof(source["arc"]) != TYPE_STRING:
			return {"ok": false, "error": "narrative.arc должен быть строкой", "narrative": {}}
		arc = String(source["arc"]).strip_edges()
		if arc.length() > MAX_SAVE_ID_LENGTH:
			return {"ok": false, "error": "narrative.arc: слишком длинная строка", "narrative": {}}
	var beats := {}
	var raw_beats: Variant = source.get("hero_beats", {})
	if typeof(raw_beats) != TYPE_DICTIONARY:
		return {"ok": false, "error": "narrative.hero_beats должен быть объектом", "narrative": {}}
	var beats_source: Dictionary = raw_beats
	if beats_source.size() > MAX_NARRATIVE_HERO_BEATS_KEYS:
		return {"ok": false, "error": "narrative.hero_beats: слишком много записей", "narrative": {}}
	for raw_key in beats_source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "narrative.hero_beats: ключ должен быть строкой", "narrative": {}}
		var hero_id := String(raw_key).strip_edges()
		if not _is_save_segment(hero_id):
			return {"ok": false, "error": "narrative.hero_beats: некорректный id героя %s" % hero_id, "narrative": {}}
		if beats.has(hero_id):
			return {"ok": false, "error": "narrative.hero_beats: дублирующийся id героя после нормализации: %s" % hero_id, "narrative": {}}
		var list_result := _validate_string_list(beats_source[raw_key], "narrative.hero_beats.%s" % hero_id, MAX_NARRATIVE_HERO_BEAT_ITEMS, MAX_NARRATIVE_ENTRY_LENGTH)
		if not bool(list_result["ok"]):
			return {"ok": false, "error": String(list_result["error"]), "narrative": {}}
		beats[hero_id] = list_result["list"]
	return {
		"ok": true,
		"error": "",
		"narrative": {
			"flags": flags_result["map"],
			"seen": seen_result["list"],
			"codex": codex_result["list"],
			"arc": arc,
			"hero_beats": beats
		}
	}

func _validate_npcs(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "поле npcs должно быть объектом", "npcs": {}}
	var source: Dictionary = raw
	if source.size() > MAX_NPC_ENTRIES:
		return {"ok": false, "error": "npcs: слишком много записей", "npcs": {}}
	var result := {}
	for raw_key in source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "npcs: ключ должен быть строкой", "npcs": {}}
		var ref := String(raw_key).strip_edges()
		if not _is_floor_sub_ref(ref, "npcs"):
			return {"ok": false, "error": "npcs: некорректный persistence_id %s" % ref, "npcs": {}}
		if result.has(ref):
			return {"ok": false, "error": "npcs: дублирующийся ключ после нормализации: %s" % ref, "npcs": {}}
		var raw_entry: Variant = source[raw_key]
		if typeof(raw_entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "npcs.%s должен быть объектом" % ref, "npcs": {}}
		var entry: Dictionary = raw_entry
		for entry_key in entry.keys():
			if typeof(entry_key) != TYPE_STRING or not ["met", "talk_count"].has(String(entry_key)):
				return {"ok": false, "error": "npcs.%s: неизвестное поле %s" % [ref, String(entry_key)], "npcs": {}}
		var met := false
		var talk_count := 0
		if entry.has("met"):
			if typeof(entry["met"]) != TYPE_BOOL:
				return {"ok": false, "error": "npcs.%s.met должен быть bool" % ref, "npcs": {}}
			met = bool(entry["met"])
		if entry.has("talk_count"):
			if not _is_integral_number(entry["talk_count"]) or int(entry["talk_count"]) < 0:
				return {"ok": false, "error": "npcs.%s.talk_count должен быть неотрицательным целым" % ref, "npcs": {}}
			talk_count = int(entry["talk_count"])
		result[ref] = {"met": met, "talk_count": talk_count}
	return {"ok": true, "error": "", "npcs": result}

func _is_locale_text(text: String) -> bool:
	if text.is_empty() or text.length() > 16:
		return false
	for index in range(text.length()):
		var code := text.unicode_at(index)
		if (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or code == 95 or code == 45:
			continue
		return false
	return true

func _validate_presentation(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "поле presentation должно быть объектом", "presentation": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if typeof(key) != TYPE_STRING or not PRESENTATION_FIELDS.has(String(key)):
			return {"ok": false, "error": "неизвестное поле presentation: %s" % String(key), "presentation": {}}
	var costumes := {}
	var raw_costumes: Variant = source.get("visual_costumes", {})
	if typeof(raw_costumes) != TYPE_DICTIONARY:
		return {"ok": false, "error": "presentation.visual_costumes должен быть объектом", "presentation": {}}
	var costumes_source: Dictionary = raw_costumes
	if costumes_source.size() > MAX_PRESENTATION_COSTUMES:
		return {"ok": false, "error": "presentation.visual_costumes: слишком много записей", "presentation": {}}
	for raw_key in costumes_source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "presentation.visual_costumes: ключ должен быть строкой", "presentation": {}}
		var hero_id := String(raw_key).strip_edges()
		if not _is_save_segment(hero_id):
			return {"ok": false, "error": "presentation.visual_costumes: некорректный id героя %s" % hero_id, "presentation": {}}
		if costumes.has(hero_id):
			return {"ok": false, "error": "presentation.visual_costumes: дублирующийся id героя после нормализации: %s" % hero_id, "presentation": {}}
		var raw_costume: Variant = costumes_source[raw_key]
		if typeof(raw_costume) != TYPE_STRING:
			return {"ok": false, "error": "presentation.visual_costumes.%s должен быть строкой" % hero_id, "presentation": {}}
		var costume_id := String(raw_costume).strip_edges()
		if not _is_save_segment(costume_id):
			return {"ok": false, "error": "presentation.visual_costumes.%s: некорректный id костюма %s" % [hero_id, costume_id], "presentation": {}}
		costumes[hero_id] = costume_id
	var locale := "ru"
	if source.has("locale"):
		if typeof(source["locale"]) != TYPE_STRING:
			return {"ok": false, "error": "presentation.locale должен быть строкой", "presentation": {}}
		locale = String(source["locale"]).strip_edges()
		if not _is_locale_text(locale):
			return {"ok": false, "error": "presentation.locale: некорректная локаль", "presentation": {}}
	var settings := {}
	var raw_settings: Variant = source.get("settings", {})
	if typeof(raw_settings) != TYPE_DICTIONARY:
		return {"ok": false, "error": "presentation.settings должен быть объектом", "presentation": {}}
	var settings_source: Dictionary = raw_settings
	if settings_source.size() > MAX_PRESENTATION_SETTINGS:
		return {"ok": false, "error": "presentation.settings: слишком много записей", "presentation": {}}
	for raw_key in settings_source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "presentation.settings: ключ должен быть строкой", "presentation": {}}
		var setting_key := String(raw_key).strip_edges()
		if setting_key.is_empty() or setting_key.length() > MAX_SAVE_ID_LENGTH:
			return {"ok": false, "error": "presentation.settings: некорректный ключ %s" % setting_key, "presentation": {}}
		if settings.has(setting_key):
			return {"ok": false, "error": "presentation.settings: дублирующийся ключ после нормализации: %s" % setting_key, "presentation": {}}
		var value: Variant = settings_source[raw_key]
		var value_type := typeof(value)
		if value_type == TYPE_BOOL:
			settings[setting_key] = bool(value)
		elif value_type == TYPE_STRING:
			var text := String(value).strip_edges()
			if text.length() > MAX_PRESENTATION_SETTING_STRING:
				return {"ok": false, "error": "presentation.settings.%s: слишком длинная строка" % setting_key, "presentation": {}}
			settings[setting_key] = text
		elif value_type == TYPE_INT:
			settings[setting_key] = int(value)
		elif value_type == TYPE_FLOAT:
			var number := float(value)
			if not is_finite(number):
				return {"ok": false, "error": "presentation.settings.%s: недопустимое число" % setting_key, "presentation": {}}
			if number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0:
				settings[setting_key] = int(number)
			else:
				settings[setting_key] = number
		else:
			return {"ok": false, "error": "presentation.settings.%s: недопустимый тип значения" % setting_key, "presentation": {}}
	return {
		"ok": true,
		"error": "",
		"presentation": {
			"visual_costumes": costumes,
			"locale": locale,
			"settings": settings
		}
	}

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

## Архивная копия основного файла сохранения (этап 52, hotfix «старые сейвы»):
## байт-в-байт копия рядом с сейвом (`<basename>.<tag>-<timestamp>.json`).
## Идемпотентно: если архив с таким же содержимым уже есть, он переиспользуется
## (повторный запуск не плодит архивы). Возвращает путь архива или "" при
## ошибке (тогда оригинал не трогается вызывающим кодом).
func archive_legacy_copy(tag: String = "pre_v2_archive") -> String:
	last_archive_error = ""
	last_archived_path = ""
	var normalized_tag := tag.strip_edges()
	if normalized_tag.is_empty():
		normalized_tag = "pre_v2_archive"
	# Источник архива: основной файл, а если его нет (повреждён/удалён и
	# загрузка восстановлена из резервной копии) — сам `.bak` (аудит M-3).
	var source_path := save_path
	if not FileAccess.file_exists(source_path) and FileAccess.file_exists(save_path + BACKUP_SUFFIX):
		source_path = save_path + BACKUP_SUFFIX
	if not FileAccess.file_exists(source_path):
		last_archive_error = "основной файл сохранения не найден"
		return ""

	var source_bytes := FileAccess.get_file_as_bytes(source_path)
	if source_bytes.is_empty():
		last_archive_error = "не удалось прочитать основной файл сохранения"
		return ""

	var existing := _find_identical_archive(normalized_tag, source_bytes)
	if not existing.is_empty():
		last_archived_path = existing
		return existing

	var base := save_path.get_basename()
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var candidates: Array[String] = ["%s.%s-%s.json" % [base, normalized_tag, stamp]]
	for index in range(1, 1000):
		candidates.append("%s.%s-%s-%d.json" % [base, normalized_tag, stamp, index])
	for candidate in candidates:
		if FileAccess.file_exists(candidate):
			continue
		if not _copy_file(source_path, candidate):
			# Аудит L-1: при сбое копирования не оставляем частичный файл.
			_remove_file(candidate)
			last_archive_error = "не удалось скопировать файл сохранения в архив"
			return ""
		var copied_bytes := FileAccess.get_file_as_bytes(candidate)
		if copied_bytes != source_bytes:
			_remove_file(candidate)
			last_archive_error = "архивная копия не совпала с оригиналом побайтно"
			return ""
		last_archived_path = candidate
		return candidate
	last_archive_error = "не найдено свободное имя для архива"
	return ""

func _find_identical_archive(tag: String, source_bytes: PackedByteArray) -> String:
	if source_bytes.is_empty():
		return ""
	var dir_path := save_path.get_base_dir()
	# Аудит L-2: граница тега — только файлы `<base>.<tag>-<...>.json`.
	var prefix := save_path.get_file().get_basename() + "." + tag + "-"
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return ""
	for file_name in dir.get_files():
		if not String(file_name).begins_with(prefix) or not String(file_name).ends_with(".json"):
			continue
		var candidate := dir_path.path_join(String(file_name))
		if FileAccess.get_file_as_bytes(candidate) == source_bytes:
			return candidate
	return ""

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
