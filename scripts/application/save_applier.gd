extends RefCounted
## SaveApplier — application-слой сохранения (этап 1; docs/ARCHITECTURE.md §6 шаг 2).
## Единственная точка:
## - формирования снапшота сохранения (18 корневых полей схемы v3: 12 полей v2
##   без изменения + content_version/world_seed/exploration/narrative/npcs/presentation);
## - применения загруженного состояния (миграции legacy `life`/`rpg`, нормализация
##   состояний gacha/missions/hub/residents/civilian, floor/gold/guild_time/seed);
## - сообщения о статусе загрузки (`_build_load_notice`).
## Бизнес-правила наград/боя и файловый I/O сюда не входят (SaveRepository/SaveManager).
## GameSession делегирует сюда и остаётся владельцем мутабельных полей состояния.

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const CivilianService = preload("res://scripts/domain/civilians/civilian_service.gd")
const GachaService = preload("res://scripts/domain/gacha/gacha_service.gd")
const HubService = preload("res://scripts/domain/hub/hub_service.gd")
const MissionService = preload("res://scripts/domain/missions/mission_service.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const SaveMigrations = preload("res://scripts/infrastructure/save_migrations.gd")
const SaveRepository = preload("res://scripts/infrastructure/save_repository.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")

var content_registry = null
var life_model = CharacterLifeModel.new()
var rpg_model = RpgProfileModel.new()
var civilian_service = CivilianService.new()
var gacha_service = GachaService.new()
var hub_service = HubService.new()
var mission_service = MissionService.new()

func _init(registry = null) -> void:
	content_registry = registry

## Снапшот сохранения: 12 корневых полей схемы v2 в прежнем порядке/значениях
## + 6 аддитивных секций схемы v3 (content_version/world_seed/exploration/narrative/
## npcs/presentation; этап 3, docs/SAVE_SYSTEM_V3.md).
## `state` — словарь текущих значений сессии: heroes, reserve, gacha_state,
## missions_state, hub_state, residents, civilian_state, floor_number, gold,
## guild_time, starter_seed, solo_start, content_version, world_seed,
## exploration_state, narrative_state, npcs_state, presentation_state.
func build_snapshot(state: Dictionary) -> Dictionary:
	var residents: Array = state.get("residents", [])
	var starter_seed_candidate: Variant = state.get("starter_seed", 0)
	return {
		"heroes": state.get("heroes", []),
		"reserve": state.get("reserve", []),
		"gacha": state.get("gacha_state", gacha_service.default_state()),
		"missions": missions_state_for_save(state.get("missions_state", {})),
		"hub": hub_state_for_save(state.get("hub_state", {})),
		"residents": residents_for_save(residents),
		"civilian": civilian_state_for_save(state.get("civilian_state", {}), residents),
		"floor": int(state.get("floor_number", 1)),
		"gold": int(state.get("gold", 100)),
		"guild_time": int(state.get("guild_time", 0)),
		"starter_seed": int(starter_seed_candidate),
		"solo_start": bool(state.get("solo_start", false)),
		"content_version": String(state.get("content_version", SaveMigrations.DEFAULT_CONTENT_VERSION)),
		"world_seed": int(state.get("world_seed", SaveMigrations.default_world_seed_for(starter_seed_candidate))),
		"exploration": _copy_section(state.get("exploration_state", null), SaveMigrations.default_exploration_state()),
		"narrative": _copy_section(state.get("narrative_state", null), SaveMigrations.default_narrative_state()),
		"npcs": _copy_section(state.get("npcs_state", null), {}),
		"presentation": _copy_section(state.get("presentation_state", null), SaveMigrations.default_presentation_state()),
		"zov": _copy_section(state.get("zov_state", null), SaveMigrations.default_zov_state()),
		"tutorial_done": bool(state.get("tutorial_done", true)),
		"floor_progress": _copy_section(state.get("floor_progress_state", null), SaveMigrations.default_floor_progress_state())
	}

func _copy_section(raw: Variant, defaults: Dictionary) -> Dictionary:
	if typeof(raw) == TYPE_DICTIONARY:
		var result: Dictionary = (raw as Dictionary).duplicate(true)
		for key in defaults.keys():
			if not result.has(key):
				result[key] = defaults[key]
		return result
	return defaults.duplicate(true)

## Применение загруженного состояния: возвращает нормализованный результат.
## `loaded=false` — сохранение пустое/без героев (новая игра создаётся вызывающим).
func apply_loaded(saved: Dictionary, repository = null) -> Dictionary:
	var result := {
		"loaded": false,
		"heroes": [],
		"reserve": [],
		"gacha_state": gacha_service.default_state(),
		"missions_state": mission_service.default_state(),
		"hub_state": hub_service.default_state(),
		"residents": [],
		"civilian_state": civilian_service.default_state(),
		"floor_number": 1,
		"gold": 100,
		"guild_time": 0,
		"starter_seed": 0,
		"solo_start": false,
		"content_version": "",
		"world_seed": 0,
		"exploration_state": SaveMigrations.default_exploration_state(),
		"narrative_state": SaveMigrations.default_narrative_state(),
		"npcs_state": {},
		"presentation_state": SaveMigrations.default_presentation_state(),
		"zov_state": SaveMigrations.default_zov_state(),
		"tutorial_done": true,
		"floor_progress_state": SaveMigrations.default_floor_progress_state(),
		"load_notice": ""
	}
	if saved.is_empty():
		result["load_notice"] = build_load_notice(repository)
		return result
	var loaded_heroes: Array[Dictionary] = []
	var raw_heroes: Variant = saved.get("heroes", [])
	if typeof(raw_heroes) == TYPE_ARRAY:
		for hero_data in (raw_heroes as Array):
			if typeof(hero_data) == TYPE_DICTIONARY:
				# Копия: миграции не мутируют словарь, возвращённый репозиторием.
				var hero: Dictionary = (hero_data as Dictionary).duplicate(true)
				migrate_legacy_life(hero)
				migrate_legacy_rpg(hero)
				loaded_heroes.append(hero)
	if loaded_heroes.is_empty():
		result["load_notice"] = build_load_notice(repository)
		return result
	# Резерв копируется без legacy-миграций life/rpg (как в прежнем load_or_create:
	# резерв появился позже legacy-схемы v1, старые сейвы имеют пустой резерв).
	var loaded_reserve: Array[Dictionary] = []
	var raw_reserve: Variant = saved.get("reserve", null)
	if typeof(raw_reserve) == TYPE_ARRAY:
		for raw_reserve_hero in (raw_reserve as Array):
			if typeof(raw_reserve_hero) == TYPE_DICTIONARY:
				loaded_reserve.append((raw_reserve_hero as Dictionary).duplicate(true))
	var residents_result := load_residents_and_civilian(saved.get("residents", null), saved.get("civilian", null))
	var raw_solo_start: Variant = saved.get("solo_start", false)
	var solo_start_value := bool(raw_solo_start) if typeof(raw_solo_start) == TYPE_BOOL else false
	result["loaded"] = true
	result["heroes"] = loaded_heroes
	result["reserve"] = loaded_reserve
	result["gacha_state"] = gacha_service.normalize_state(saved.get("gacha", null))
	result["missions_state"] = mission_service.normalize_state(saved.get("missions", null))
	result["hub_state"] = hub_service.normalize_state(saved.get("hub", null))
	result["residents"] = residents_result["residents"]
	result["civilian_state"] = residents_result["civilian_state"]
	result["floor_number"] = maxi(1, int(saved.get("floor", 1)))
	result["gold"] = maxi(0, int(saved.get("gold", 100)))
	result["guild_time"] = maxi(0, int(saved.get("guild_time", 0)))
	result["starter_seed"] = maxi(0, int(saved.get("starter_seed", 0)))
	result["solo_start"] = solo_start_value
	var raw_content_version: Variant = saved.get("content_version", "")
	result["content_version"] = String(raw_content_version).strip_edges() if typeof(raw_content_version) == TYPE_STRING else ""
	var raw_world_seed: Variant = saved.get("world_seed", 0)
	var world_seed_value := 0
	if typeof(raw_world_seed) == TYPE_INT or typeof(raw_world_seed) == TYPE_FLOAT:
		world_seed_value = maxi(0, int(raw_world_seed))
	result["world_seed"] = world_seed_value
	result["exploration_state"] = _copy_section(saved.get("exploration", null), SaveMigrations.default_exploration_state())
	result["narrative_state"] = _copy_section(saved.get("narrative", null), SaveMigrations.default_narrative_state())
	result["npcs_state"] = _copy_section(saved.get("npcs", null), {})
	result["presentation_state"] = _copy_section(saved.get("presentation", null), SaveMigrations.default_presentation_state())
	# Этап N3a: zov-секция и флаг туториала; старые сейвы без них — дефолты
	# (tutorial_done = true, чтобы не блокировать уже идущую игру обучением).
	result["zov_state"] = _copy_section(saved.get("zov", null), SaveMigrations.default_zov_state())
	var raw_tutorial_done: Variant = saved.get("tutorial_done", true)
	result["tutorial_done"] = bool(raw_tutorial_done) if typeof(raw_tutorial_done) == TYPE_BOOL else true
	# Этап N3b: мета забегов этажей (аддитивная секция v3); старые сейвы — дефолт.
	result["floor_progress_state"] = _copy_section(saved.get("floor_progress", null), SaveMigrations.default_floor_progress_state())
	if repository != null and int(repository.get("last_load_status")) == SaveRepository.LOAD_RECOVERED_FROM_BACKUP:
		result["load_notice"] = build_load_notice(repository)
	return result

## Сообщение о статусе загрузки (как прежний GameSession._build_load_notice).
func build_load_notice(repository) -> String:
	if repository == null:
		return ""
	var status := int(repository.get("last_load_status"))
	var archived_path := String(repository.get("last_archived_path"))
	match status:
		SaveRepository.LOAD_RECOVERED_FROM_BACKUP:
			return "[color=#f6cf83]Основное сохранение отсутствует или повреждено — загружена резервная копия.[/color]"
		SaveRepository.LOAD_CORRUPT, SaveRepository.LOAD_INVALID_STRUCTURE:
			if archived_path != "":
				return "[color=#ff9d9d]Сохранение повреждено и не может быть загружено. Копия файла сохранена: %s. Начата новая игра.[/color]" % archived_path
			return "[color=#ff9d9d]Сохранение повреждено и не может быть загружено. Начата новая игра.[/color]"
		SaveRepository.LOAD_UNSUPPORTED_VERSION:
			var found_version := int(repository.get("last_found_version"))
			if archived_path != "":
				return "[color=#f6cf83]Версия сохранения %d не поддерживается. Копия файла сохранена: %s. Начата новая игра.[/color]" % [found_version, archived_path]
			return "[color=#f6cf83]Версия сохранения %d не поддерживается. Начата новая игра.[/color]" % found_version
		SaveRepository.LOAD_READ_ERROR:
			return "[color=#ff9d9d]Не удалось прочитать сохранение. Начата новая игра.[/color]"
	return ""

## --- Снапшот: нормализация/фильтрация контентных состояний ---------------------

func missions_state_for_save(missions_state: Dictionary) -> Dictionary:
	var missions: Variant = content_registry.legacy_data("missions") if content_registry != null else []
	if typeof(missions) != TYPE_ARRAY or (missions as Array).is_empty():
		return missions_state
	var known_ids := {}
	for raw_mission in (missions as Array):
		if typeof(raw_mission) != TYPE_DICTIONARY:
			continue
		var mission_id := String((raw_mission as Dictionary).get("id", "")).strip_edges()
		if not mission_id.is_empty():
			known_ids[mission_id] = true
	var progress := {}
	var raw_progress: Variant = missions_state.get("progress", {})
	if typeof(raw_progress) == TYPE_DICTIONARY:
		for key in (raw_progress as Dictionary).keys():
			var mission_id := String(key).strip_edges()
			if known_ids.has(mission_id):
				progress[mission_id] = int((raw_progress as Dictionary)[key])
	var claimed := {}
	var raw_claimed: Variant = missions_state.get("claimed", {})
	if typeof(raw_claimed) == TYPE_DICTIONARY:
		for key in (raw_claimed as Dictionary).keys():
			var mission_id := String(key).strip_edges()
			if known_ids.has(mission_id) and bool((raw_claimed as Dictionary)[key]):
				claimed[mission_id] = true
	return {"progress": progress, "claimed": claimed}

func hub_state_for_save(hub_state: Dictionary) -> Dictionary:
	var normalized := hub_service.normalize_state(hub_state)
	var content: Variant = content_registry.legacy_data("hub") if content_registry != null else {}
	if typeof(content) != TYPE_DICTIONARY or (content as Dictionary).is_empty():
		return normalized
	var locations: Variant = (content as Dictionary).get("locations", [])
	if typeof(locations) != TYPE_ARRAY or (locations as Array).is_empty():
		return normalized
	var known_ids := {}
	for raw_location in (locations as Array):
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location_id := String((raw_location as Dictionary).get("id", "")).strip_edges()
		if not location_id.is_empty():
			known_ids[location_id] = true
	var visited := {}
	var raw_visited: Dictionary = normalized["visited"]
	for location_id in raw_visited.keys():
		if known_ids.has(location_id) and visited.size() < SaveManager.MAX_HUB_KEYS:
			visited[location_id] = true
	var last_location := String(normalized["last_location"])
	if not known_ids.has(last_location):
		last_location = ""
	return {"visited": visited, "last_location": last_location}

func residents_for_save(residents: Array) -> Array:
	var professions_index := professions_index_of_content()
	var result: Array = []
	var seen_ids := {}
	for raw_resident in residents:
		if typeof(raw_resident) != TYPE_DICTIONARY:
			continue
		var validated: Dictionary = civilian_service.validate_resident_record(raw_resident)
		if not bool(validated["ok"]):
			continue
		var normalized: Dictionary = validated["resident"]
		if not professions_index.is_empty():
			var content_check: Dictionary = civilian_service.validate_with_content(normalized, professions_index)
			if not bool(content_check["ok"]):
				continue
		var resident_id := String(normalized.get("id", "")).strip_edges()
		if resident_id.is_empty() or seen_ids.has(resident_id):
			continue
		seen_ids[resident_id] = true
		result.append(normalized)
		# Не обрезаем жителей по контентному лимиту при сохранении (иначе снижение
		# max_residents в контенте молча теряло бы жителей); предел — жёсткий лимит схемы.
		if result.size() >= SaveManager.MAX_RESIDENTS:
			break
	return result

func civilian_state_for_save(civilian_state: Dictionary, residents: Array) -> Dictionary:
	var normalized := civilian_service.normalize_state(civilian_state)
	var raw_assignments: Dictionary = normalized["assignments"]
	if raw_assignments.is_empty():
		return {"assignments": {}}
	var professions_index := professions_index_of_content()
	var locations_index := hub_locations_index_of_content()
	if professions_index.is_empty() or locations_index.is_empty():
		return {"assignments": raw_assignments.duplicate(true)}
	var filtered := {}
	for key in raw_assignments.keys():
		var citizen_id := String(key).strip_edges()
		var location_id := String(raw_assignments[key]).strip_edges()
		var resident_index := resident_index_of(residents, citizen_id)
		if resident_index < 0:
			continue
		if not locations_index.has(location_id):
			continue
		var location: Dictionary = locations_index[location_id]
		var work_slots := maxi(0, int(location.get("work_slots", 0)))
		if work_slots <= 0:
			continue
		var resident: Dictionary = residents[resident_index]
		var profession_id := String(resident.get("profession_id", "")).strip_edges()
		if not professions_index.has(profession_id):
			continue
		var profession: Dictionary = professions_index[profession_id]
		if String(profession.get("hub_location", "")).strip_edges() != location_id:
			continue
		if civilian_service.assigned_count_at(filtered, location_id) >= work_slots:
			continue
		if filtered.size() >= SaveManager.MAX_CITIZEN_ASSIGNMENTS:
			break
		filtered[citizen_id] = location_id
	return {"assignments": filtered}

## --- Загрузка: жители/назначения и legacy-миграции -----------------------------

func load_residents_and_civilian(raw_residents: Variant, raw_civilian: Variant) -> Dictionary:
	var residents_list: Array[Dictionary] = []
	var professions_index := professions_index_of_content()
	var seen_ids := {}
	if typeof(raw_residents) == TYPE_ARRAY:
		for raw_entry in (raw_residents as Array):
			var validated: Dictionary = civilian_service.validate_resident_record(raw_entry)
			if not bool(validated["ok"]):
				continue
			var resident: Dictionary = validated["resident"]
			if not professions_index.is_empty():
				var content_check: Dictionary = civilian_service.validate_with_content(resident, professions_index)
				if not bool(content_check["ok"]):
					continue
			var resident_id := String(resident.get("id", "")).strip_edges()
			if resident_id.is_empty() or seen_ids.has(resident_id):
				continue
			seen_ids[resident_id] = true
			residents_list.append(resident)
	var civilian_state_value: Dictionary = civilian_service.normalize_state(raw_civilian)
	if not professions_index.is_empty():
		# Неизвестные контенту назначения отфильтровываются без обращения к контенту
		# хаба: допустима только рабочая точка профессии жителя.
		var assignments: Dictionary = civilian_state_value["assignments"]
		var filtered := {}
		for key in assignments.keys():
			var citizen_id := String(key).strip_edges()
			var location_id := String(assignments[key]).strip_edges()
			if not seen_ids.has(citizen_id):
				continue
			var resident_index := resident_index_of(residents_list, citizen_id)
			if resident_index < 0:
				continue
			var resident: Dictionary = residents_list[resident_index]
			var profession_id := String(resident.get("profession_id", "")).strip_edges()
			if not professions_index.has(profession_id):
				continue
			var profession: Dictionary = professions_index[profession_id]
			if String(profession.get("hub_location", "")).strip_edges() != location_id:
				continue
			filtered[citizen_id] = location_id
		civilian_state_value = {"assignments": filtered}
	return {"residents": residents_list, "civilian_state": civilian_state_value}

# Saves created before the Character Life foundation get a neutral default life from SaveManager.
# Match such heroes to data/heroes.json by id and restore the authored personality, goals and
# (when still untouched) state, while preserving any progress/memories the legacy save already has.
# Saves created on the TD-31 branch may contain Mira's goal with the old "shared_training"
# trigger; her goal now follows the solo/guild "training" activity event.
func migrate_legacy_life(hero: Dictionary) -> void:
	migrate_neutral_placeholder_life(hero)
	migrate_legacy_goal_triggers(hero)

func migrate_neutral_placeholder_life(hero: Dictionary) -> void:
	var raw_life: Variant = hero.get("life", null)
	if typeof(raw_life) != TYPE_DICTIONARY:
		return
	var life: Dictionary = (raw_life as Dictionary).duplicate(true)
	if not life_model.is_neutral_placeholder(life):
		return
	var hero_id := String(hero.get("id", "")).strip_edges()
	if hero_id.is_empty():
		return
	var content_life := content_life_for_hero(hero_id)
	if content_life.is_empty():
		return
	var raw_content_personality: Variant = content_life.get("personality", null)
	var raw_content_goals: Variant = content_life.get("goals", null)
	var raw_content_state: Variant = content_life.get("state", null)
	if typeof(raw_content_personality) != TYPE_DICTIONARY or typeof(raw_content_goals) != TYPE_ARRAY or typeof(raw_content_state) != TYPE_DICTIONARY:
		push_warning("Legacy life migration skipped for %s: content life has unexpected structure" % hero_id)
		return
	var default_life: Dictionary = life_model.default_life()
	var merged: Dictionary = life.duplicate(true)
	merged["personality"] = (raw_content_personality as Dictionary).duplicate(true)
	merged["goals"] = (raw_content_goals as Array).duplicate(true)
	if (life.get("state", {}) as Dictionary) == (default_life["state"] as Dictionary):
		merged["state"] = (raw_content_state as Dictionary).duplicate(true)
	var validation := life_model.validate(merged, hero_id)
	if not bool(validation["ok"]):
		push_warning("Legacy life migration failed for %s: %s" % [hero_id, String(validation["error"])])
		return
	hero["life"] = validation["life"]

func migrate_legacy_rpg(hero: Dictionary) -> void:
	var raw_existing: Variant = hero.get("rpg", null)
	if raw_existing != null:
		if not (typeof(raw_existing) == TYPE_DICTIONARY and (raw_existing as Dictionary).is_empty()):
			return
		hero.erase("rpg")
	var hero_id := String(hero.get("id", "")).strip_edges()
	if hero_id.is_empty():
		return
	var content_rpg := content_rpg_for_hero(hero_id)
	if content_rpg.is_empty():
		return
	var catalogs: Variant = content_registry.legacy_data("rpg_catalogs") if content_registry != null else {}
	if typeof(catalogs) != TYPE_DICTIONARY or (catalogs as Dictionary).is_empty():
		var catalogs_error := String(content_registry.legacy_error("rpg_catalogs")) if content_registry != null else ""
		push_warning("Legacy rpg migration skipped for %s: RPG catalogs unavailable (%s)" % [hero_id, catalogs_error])
		return
	var hero_level: Variant = hero.get("level", 1)
	var validation: Dictionary = rpg_model.validate(content_rpg, catalogs, hero_level, "hero %s rpg" % hero_id)
	if not bool(validation["ok"]):
		push_warning("Legacy rpg migration skipped for %s: %s" % [hero_id, String(validation["error"])])
		return
	hero["rpg"] = (validation["profile"] as Dictionary).duplicate(true)

func migrate_legacy_goal_triggers(hero: Dictionary) -> void:
	var raw_life: Variant = hero.get("life", null)
	if typeof(raw_life) != TYPE_DICTIONARY:
		return
	var raw_goals: Variant = (raw_life as Dictionary).get("goals", null)
	if typeof(raw_goals) != TYPE_ARRAY:
		return
	for goal in (raw_goals as Array):
		if typeof(goal) != TYPE_DICTIONARY:
			continue
		if String(goal.get("id", "")) != "goal_mira_care":
			continue
		if String(goal.get("trigger", "")) == "shared_training":
			goal["trigger"] = "training"

## Персоналити/цели из legacy-контента героев (data/heroes.json через ContentRegistry).
func content_life_for_hero(hero_id: String) -> Dictionary:
	var content_hero := _content_hero_entry(hero_id)
	if content_hero.is_empty():
		return {}
	var raw_life: Variant = content_hero.get("life", null)
	if typeof(raw_life) != TYPE_DICTIONARY:
		return {}
	var life_validation := life_model.validate(raw_life, hero_id)
	if bool(life_validation["ok"]):
		return (life_validation["life"] as Dictionary).duplicate(true)
	push_warning("Hero content life for %s is invalid: %s" % [hero_id, String(life_validation["error"])])
	return {}

func content_rpg_for_hero(hero_id: String) -> Dictionary:
	var content_hero := _content_hero_entry(hero_id)
	if content_hero.is_empty():
		return {}
	var raw_rpg: Variant = content_hero.get("rpg", null)
	if typeof(raw_rpg) == TYPE_DICTIONARY and not (raw_rpg as Dictionary).is_empty():
		return (raw_rpg as Dictionary).duplicate(true)
	return {}

func _content_hero_entry(hero_id: String) -> Dictionary:
	if content_registry == null:
		return {}
	var heroes_content: Variant = content_registry.legacy_data("hero_content")
	if typeof(heroes_content) != TYPE_ARRAY:
		return {}
	for raw_hero in (heroes_content as Array):
		if typeof(raw_hero) == TYPE_DICTIONARY and String((raw_hero as Dictionary).get("id", "")) == hero_id:
			return raw_hero
	return {}

## --- Вспомогательные индексы/хелперы (контент через реестр) ---------------------

func professions_index_of_content() -> Dictionary:
	if content_registry == null:
		return {}
	var content: Variant = content_registry.legacy_data("professions")
	if typeof(content) != TYPE_DICTIONARY or (content as Dictionary).is_empty():
		return {}
	var raw_index: Variant = (content as Dictionary).get("index", null)
	return raw_index if typeof(raw_index) == TYPE_DICTIONARY else {}

func hub_locations_index_of_content() -> Dictionary:
	if content_registry == null:
		return {}
	var content: Variant = content_registry.legacy_data("hub")
	if typeof(content) != TYPE_DICTIONARY or (content as Dictionary).is_empty():
		return {}
	var raw_locations: Variant = (content as Dictionary).get("locations", null)
	if typeof(raw_locations) != TYPE_ARRAY:
		return {}
	var index := {}
	for raw_location in (raw_locations as Array):
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location: Dictionary = raw_location
		var location_id := String(location.get("id", "")).strip_edges()
		if location_id.is_empty() or index.has(location_id):
			continue
		index[location_id] = location
	return index

func resident_index_of(residents: Array, citizen_id: String) -> int:
	var normalized_id := citizen_id.strip_edges()
	if normalized_id.is_empty():
		return -1
	for index in range(residents.size()):
		var resident: Variant = residents[index]
		if typeof(resident) == TYPE_DICTIONARY and String((resident as Dictionary).get("id", "")).strip_edges() == normalized_id:
			return index
	return -1

## Минимальная валидная запись героя (fallback последнего рубежа новой игры).
static func make_hero(id: String, hero_name: String, hero_class: String, hp: int, attack: int, defense: int) -> Dictionary:
	return {
		"id": id,
		"name": hero_name,
		"class": hero_class,
		"level": 1,
		"hp": hp,
		"max_hp": hp,
		"attack": attack,
		"defense": defense,
		"alive": true,
		"xp": 0
	}
