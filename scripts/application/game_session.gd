extends RefCounted

const BattleResultService = preload("res://scripts/application/battle_result_service.gd")
const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const CharacterInitiativeService = preload("res://scripts/domain/character/character_initiative_service.gd")
const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const CharacterLifeService = preload("res://scripts/domain/character/character_life_service.gd")
const GachaContentLoader = preload("res://scripts/infrastructure/gacha_content_loader.gd")
const HeroGenerator = preload("res://scripts/domain/heroes/hero_generator.gd")
const HeroGeneratorConfigLoader = preload("res://scripts/infrastructure/hero_generator_config_loader.gd")
const GachaService = preload("res://scripts/domain/gacha/gacha_service.gd")
const CivilianService = preload("res://scripts/domain/civilians/civilian_service.gd")
const CitizenGenerator = preload("res://scripts/domain/civilians/citizen_generator.gd")
const ProfessionsLoader = preload("res://scripts/infrastructure/professions_loader.gd")
const GuildActivitiesLoader = preload("res://scripts/infrastructure/guild_activities_loader.gd")
const GuildSimulationService = preload("res://scripts/domain/guild/guild_simulation_service.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const HubLoader = preload("res://scripts/infrastructure/hub_loader.gd")
const HubEventsLoader = preload("res://scripts/infrastructure/hub_events_loader.gd")
const HubService = preload("res://scripts/domain/hub/hub_service.gd")
const MissionService = preload("res://scripts/domain/missions/mission_service.gd")
const MissionsLoader = preload("res://scripts/infrastructure/missions_loader.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
const RpgSkillCheckService = preload("res://scripts/domain/rpg/rpg_skill_check_service.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")
const SaveRepository = preload("res://scripts/infrastructure/save_repository.gd")
# Commander influence actions map to CharacterLifeService events.
const COMMANDER_ACTION_EVENTS := {
	"praise": "commander_praise",
	"reprimand": "commander_unfair",
	"rest": "rest"
}
# Пополнение расходников (TD-44): победа на этаже, кратном шагу, выдаёт герою
# без лечебных расходников 1 «Настой восстановления» (если предмет валиден в
# каталоге и в инвентаре есть место).
const CONSUMABLE_RESTOCK_FLOOR_STEP := 3
const CONSUMABLE_RESTOCK_ITEM_ID := "item_restoration_draught"
# Действия смены состава отряда (TD-45, срез 2): резерв → отряд, отряд → резерв,
# атомарный обмен «резерв ↔ отряд» (поле `action` результата).
const ROSTER_ACTION_PROMOTE := "promote"
const ROSTER_ACTION_DEMOTE := "demote"
const ROSTER_ACTION_SWAP := "swap"
# Одиночный старт: если правила боя недоступны, используется встроенный
# fallback `BattleRulesLoader.fallback_rules()` (сольный рубеж 5).
const SOLO_FLOOR_LIMIT_FALLBACK := 5
# Обыватели и ремесленники (этап 38): fallback-лимит жителей и предел
# попыток подобрать уникальный id/seed сгенерированного жителя или героя.
const RESIDENTS_LIMIT_FALLBACK := 30
const GENERATION_ATTEMPTS := 8
# Причина отказа призыва обывателей, когда баннер другой категории.
const REASON_BANNER_CATEGORY_MISMATCH := "banner_category_mismatch"
# Живое лобби (этап 41): предел истории событий дня гильдии и настроение
# жителя по умолчанию, если в профиле `life` нет корректного значения.
const HUB_EVENTS_HISTORY_LIMIT := 24
const HUB_MOOD_FALLBACK := 60

var save_manager: SaveManager
var save_repository: SaveRepository:
	set(value):
		save_repository = value
		if value is SaveManager:
			save_manager = value
		else:
			save_manager = null
var battle_result_service := BattleResultService.new()
var battle_rules_loader = BattleRulesLoader.new()
var character_life_service := CharacterLifeService.new()
var character_initiative_service := CharacterInitiativeService.new()
var hero_generator = HeroGenerator.new()
var hero_generator_config_loader = HeroGeneratorConfigLoader.new()
var _hero_generator_config: Dictionary = {}
var _hero_generator_config_error := ""
var _hero_generator_config_attempted := false
var _battle_rules: Dictionary = {}
var _battle_rules_error := ""
var _battle_rules_attempted := false
var rpg_progression_service := RpgProgressionService.new()
var rpg_skill_check_service := RpgSkillCheckService.new()
var guild_activities_loader = GuildActivitiesLoader.new()
var guild_simulation_service := GuildSimulationService.new()
var hero_content_loader = HeroContentLoader.new()
var gacha_content_loader = GachaContentLoader.new()
var gacha_service := GachaService.new()
var missions_loader = MissionsLoader.new()
var mission_service := MissionService.new()
var hub_loader = HubLoader.new()
var hub_events_loader = HubEventsLoader.new()
var hub_service := HubService.new()
var professions_loader = ProfessionsLoader.new()
var civilian_service := CivilianService.new()
var citizen_generator := CitizenGenerator.new()
var _life_model := CharacterLifeModel.new()
var _rpg_loader = RpgCatalogLoader.new()
var _rpg_model := RpgProfileModel.new()
var _rpg_catalogs: Dictionary = {}
var _rpg_catalogs_error := ""
var _gacha_content: Dictionary = {}
var _gacha_content_error := ""
var _gacha_content_attempted := false
var _missions: Array[Dictionary] = []
var _missions_error := ""
var _missions_attempted := false
var _hub_content: Dictionary = {}
var _hub_content_error := ""
var _hub_content_attempted := false
var _hub_events_content: Dictionary = {}
var _hub_events_error := ""
var _hub_events_attempted := false
var _hub_events_warning_logged := false
# История событий «Дня гильдии» у жителей (этап 41): кольцевой буфер
# последних записей в рамках сессии (не сохраняется, сейвы не меняются).
var hub_events_history: Array = []
var _professions_content: Dictionary = {}
var _professions_error := ""
var _professions_attempted := false
var _professions_warning_logged := false
var _content_lives := {}
var _content_rpgs := {}
var _content_heroes_attempted := false
var _content_loader_owner: Object = null
var guild_activities: Array[Dictionary] = []
var guild_time := 0
var heroes: Array[Dictionary] = []
var reserve: Array[Dictionary] = []
var gacha_state: Dictionary = {"total_pulls": 0, "banners": {}, "duplicates": {}}
var missions_state: Dictionary = {"progress": {}, "claimed": {}}
var hub_state: Dictionary = {"visited": {}, "last_location": ""}
var residents: Array[Dictionary] = []
var civilian_state: Dictionary = {"assignments": {}}
var floor_number := 1
var gold := 100
var load_notice := ""
# Одиночный старт: seed генерации стартового героя (0 — случайный при новой
# игре; ненулевой — детерминированный для тестов/симуляторов) и признак того,
# что партия создана новым стартом с одним героем (старые сейвы — false).
var new_game_seed := 0
var starter_seed := 0
var solo_start := false

func _init(save_path: String = "", repository: SaveRepository = null) -> void:
	if repository != null:
		save_repository = repository
		return
	if save_path.is_empty():
		save_manager = SaveManager.new()
	else:
		save_manager = SaveManager.new(save_path)
	save_repository = save_manager

func load_or_create() -> void:
	load_notice = ""
	guild_time = 0
	floor_number = 1
	gold = 100
	starter_seed = 0
	solo_start = false
	reserve.clear()
	gacha_state = gacha_service.default_state()
	_gacha_content = {}
	_gacha_content_error = ""
	_gacha_content_attempted = false
	missions_state = mission_service.default_state()
	_missions = []
	_missions_error = ""
	_missions_attempted = false
	hub_state = hub_service.default_state()
	_hub_content = {}
	_hub_content_error = ""
	_hub_content_attempted = false
	_hub_events_content = {}
	_hub_events_error = ""
	_hub_events_attempted = false
	_hub_events_warning_logged = false
	hub_events_history.clear()
	residents.clear()
	civilian_state = civilian_service.default_state()
	_professions_content = {}
	_professions_error = ""
	_professions_attempted = false
	_professions_warning_logged = false
	_hero_generator_config = {}
	_hero_generator_config_error = ""
	_hero_generator_config_attempted = false
	_battle_rules = {}
	_battle_rules_error = ""
	_battle_rules_attempted = false
	_content_heroes_attempted = false
	if not is_same(_content_loader_owner, hero_content_loader):
		_content_lives.clear()
		_content_rpgs.clear()
		_content_loader_owner = hero_content_loader
	var saved: Dictionary = save_repository.load_game()
	if saved.is_empty():
		_create_starting_party()
		load_notice = _build_load_notice()
		return
	heroes.clear()
	var loaded_heroes: Variant = saved.get("heroes", [])
	if typeof(loaded_heroes) == TYPE_ARRAY:
		for hero_data in loaded_heroes:
			if typeof(hero_data) == TYPE_DICTIONARY:
				var hero: Dictionary = hero_data
				_migrate_legacy_life(hero)
				_migrate_legacy_rpg(hero)
				heroes.append(hero)
	if heroes.is_empty():
		_create_starting_party()
		load_notice = _build_load_notice()
		return
	var raw_reserve: Variant = saved.get("reserve", null)
	if typeof(raw_reserve) == TYPE_ARRAY:
		for raw_reserve_hero in (raw_reserve as Array):
			if typeof(raw_reserve_hero) == TYPE_DICTIONARY:
				reserve.append((raw_reserve_hero as Dictionary).duplicate(true))
	gacha_state = gacha_service.normalize_state(saved.get("gacha", null))
	missions_state = mission_service.normalize_state(saved.get("missions", null))
	hub_state = hub_service.normalize_state(saved.get("hub", null))
	_load_residents_and_civilian(saved.get("residents", null), saved.get("civilian", null))
	floor_number = maxi(1, int(saved.get("floor", 1)))
	gold = maxi(0, int(saved.get("gold", 100)))
	guild_time = maxi(0, int(saved.get("guild_time", 0)))
	starter_seed = maxi(0, int(saved.get("starter_seed", 0)))
	var raw_solo_start: Variant = saved.get("solo_start", false)
	solo_start = bool(raw_solo_start) if typeof(raw_solo_start) == TYPE_BOOL else false
	if save_repository.last_load_status == SaveRepository.LOAD_RECOVERED_FROM_BACKUP:
		load_notice = _build_load_notice()

func save_progress() -> bool:
	return save_repository.save_game({
		"heroes": heroes,
		"reserve": reserve,
		"gacha": gacha_state,
		"missions": _missions_state_for_save(),
		"hub": _hub_state_for_save(),
		"residents": _residents_for_save(),
		"civilian": _civilian_state_for_save(),
		"floor": floor_number,
		"gold": gold,
		"guild_time": guild_time,
		"starter_seed": starter_seed,
		"solo_start": solo_start
	})

# --- Одиночный старт и сольные этажи ---------------------------------------

## Правила боя (data/battle_rules.json): ленивая загрузка и кэш. Используются
## для рубежа сольных этажей (`solo_floor_limit`).
func _get_battle_rules() -> Dictionary:
	if _battle_rules_attempted:
		return _battle_rules
	var loaded: Dictionary = battle_rules_loader.load_rules()
	if not loaded.is_empty():
		_battle_rules = loaded
		_battle_rules_attempted = true
		_battle_rules_error = ""
		return _battle_rules
	var rules_error := String(battle_rules_loader.last_error).strip_edges()
	_battle_rules_error = rules_error if not rules_error.is_empty() else "правила боя недоступны"
	push_warning("Battle rules unavailable (%s); using built-in fallback rules." % _battle_rules_error)
	# Fallback согласован с гейтингом и сольными наградами (этапы 1..5).
	_battle_rules = BattleRulesLoader.fallback_rules()
	return _battle_rules

func get_battle_rules() -> Dictionary:
	return _get_battle_rules().duplicate(true)

func get_battle_rules_error() -> String:
	_get_battle_rules()
	return _battle_rules_error

## Рубеж сольных этажей (data-driven `solo_floor_limit`; при недоступных
## правилах — консервативный fallback 5).
func get_solo_floor_limit() -> int:
	var rules := _get_battle_rules()
	if rules.is_empty():
		return SOLO_FLOOR_LIMIT_FALLBACK
	return maxi(0, int(rules.get("solo_floor_limit", SOLO_FLOOR_LIMIT_FALLBACK)))

## Идёт ли одиночный старт: новая игра с одним героем до прохождения рубежа.
## Инвариант одиночной фазы включает состав (отряд ≤ 1 герой, резерв пуст):
## при рассинхроне сейва (solo_start и >1 герой на этаже ≤ рубежа) состояние
## трактуется как обычная групповая игра — UI, гейтинг и бой согласованы.
func is_solo_phase() -> bool:
	if not solo_start:
		return false
	if floor_number > get_solo_floor_limit():
		return false
	return heroes.size() <= 1 and reserve.is_empty()

## Закрыта ли гильдия (призыв, состав отряда, доска заказов): в одиночной фазе.
func is_guild_locked() -> bool:
	return is_solo_phase()

## Подсказка для закрытых гильдейских точек/кнопок.
func guild_lock_hint() -> String:
	var limit := get_solo_floor_limit()
	if limit <= 0:
		return ""
	return "Откроется после этажа %d" % maxi(1, limit)

## Представление одиночного старта для UI/тестов.
func get_solo_start_view() -> Dictionary:
	var limit := get_solo_floor_limit()
	var solo_phase := is_solo_phase()
	var locked := is_guild_locked()
	return {
		"solo_start": solo_start,
		"solo_phase": solo_phase,
		"guild_locked": locked,
		"solo_floor_limit": limit,
		"current_floor": floor_number,
		"floors_remaining": maxi(0, limit - floor_number + 1) if solo_phase else 0,
		"guild_unlocked": not locked,
		"lock_hint": guild_lock_hint()
	}

# Состояние заданий для записи в сейв: при доступном контенте неизвестные id
# (не входящие в текущий каталог) отбрасываются, чтобы ограничение
# `SaveManager.MAX_MISSION_KEYS` не могло быть превышено при добавлении
# прогресса по известным заданиям. Если контент недоступен, состояние
# возвращается как есть (новые события/награды в этом случае не применяются).
func _missions_state_for_save() -> Dictionary:
	var missions := _get_missions()
	if missions.is_empty():
		return missions_state
	var known_ids := {}
	for mission in missions:
		var mission_id := String(mission.get("id", "")).strip_edges()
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

# --- Хаб-лобби (2D-локация гильдии у подножия Башни) ----------------------

# Состояние хаба для записи в сейв: при доступном контенте неизвестные id
# точек отбрасываются (visited/last_location), чтобы состояние не росло от
# посторонних ключей; при недоступном контенте возвращается нормализованная
# копия. Лимит ключей SaveManager.MAX_HUB_KEYS соблюдается.
func _hub_state_for_save() -> Dictionary:
	var normalized := hub_service.normalize_state(hub_state)
	var content := _get_hub_content()
	if content.is_empty():
		return normalized
	var locations: Array = content.get("locations", [])
	if locations.is_empty():
		return normalized
	var known_ids := {}
	for raw_location in locations:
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

# Контент хаба (data/hub_locations.json): ленивая загрузка и кэш; наружу
# отдаётся глубокая копия. При ошибке — пустой словарь, текст в get_hub_error().
func get_hub_content() -> Dictionary:
	return _get_hub_content().duplicate(true)

func get_hub_error() -> String:
	_get_hub_content()
	return _hub_content_error

func _get_hub_content() -> Dictionary:
	if _hub_content_attempted:
		return _hub_content
	var loaded: Variant = hub_loader.load_hub()
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		_hub_content = (loaded as Dictionary).duplicate(true)
		_hub_content_attempted = true
		_hub_content_error = ""
		return _hub_content
	_hub_content = {}
	var loader_error := String(hub_loader.last_error).strip_edges()
	if loader_error.is_empty():
		loader_error = "каталог хаба недоступен"
	_hub_content_error = loader_error
	push_warning("Hub content unavailable: %s" % _hub_content_error)
	return _hub_content

# Контент событий «Дня гильдии» у жителей (data/hub_events.json): ленивая
# загрузка и кэш; наружу отдаётся глубокая копия. При ошибке — пустой словарь,
# текст в get_hub_events_error(); ошибка не кэшируется (как у заданий/призыва).
func get_hub_events_content() -> Dictionary:
	return _get_hub_events_content().duplicate(true)

func get_hub_events_error() -> String:
	_get_hub_events_content()
	return _hub_events_error

func _get_hub_events_content() -> Dictionary:
	if _hub_events_attempted:
		return _hub_events_content
	var professions_index := _professions_index()
	var loaded: Variant = hub_events_loader.load_events(HubEventsLoader.DEFAULT_PATH, professions_index)
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		_hub_events_content = (loaded as Dictionary).duplicate(true)
		_hub_events_attempted = true
		_hub_events_error = ""
		_hub_events_warning_logged = false
		return _hub_events_content
	_hub_events_content = {}
	var loader_error := String(hub_events_loader.last_error).strip_edges()
	if loader_error.is_empty():
		loader_error = "каталог событий хаба недоступен"
	_hub_events_error = loader_error
	# Ошибка не кэшируется (повторная попытка при следующем обращении), но
	# предупреждение пишется один раз за сессию: get_hub_view вызывается часто.
	if not _hub_events_warning_logged:
		_hub_events_warning_logged = true
		push_warning("Hub events content unavailable: %s" % _hub_events_error)
	return _hub_events_content

# История событий «Дня гильдии» у жителей за текущую сессию (последние
# `HUB_EVENTS_HISTORY_LIMIT` записей; копия). В сохранение не входит.
func get_hub_events_history() -> Array:
	return hub_events_history.duplicate(true)

# Представление хаба для UI/тестов: `{hub, locations, visited, last_location,
# summary, schedule}`; каждая точка дополняется `visited` (bool) и `residents`
# (герои отряда и резерва, живущие в этой точке: `{id, name, class, rarity}`).
# `schedule` — расписание жителей на текущую фазу дня (этап 41).
# Пустой словарь, если контент недоступен.
func get_hub_view() -> Dictionary:
	var content := _get_hub_content()
	if content.is_empty():
		return {}
	var raw_locations: Variant = content.get("locations", [])
	if typeof(raw_locations) != TYPE_ARRAY:
		return {}
	var locations: Array = raw_locations
	var state := hub_service.normalize_state(hub_state)
	var visited: Dictionary = state["visited"]
	var all_heroes: Array = []
	for hero in heroes:
		all_heroes.append(hero)
	for hero in reserve:
		all_heroes.append(hero)
	# Гейтинг одиночного старта: точки с `requires_solo_clear` закрыты, пока
	# гильдия не открыта; жилые закрытые точки не расселяют героев (в начале
	# игры единственный герой живёт в доступной таверне).
	var guild_locked := is_guild_locked()
	var lock_hint := guild_lock_hint()
	var residents_locations: Array = []
	var locked_flags := {}
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location_copy: Dictionary = (raw_location as Dictionary).duplicate(true)
		var location_id := String(location_copy.get("id", "")).strip_edges()
		var location_locked := guild_locked and bool(location_copy.get("requires_solo_clear", false))
		locked_flags[location_id] = location_locked
		if location_locked:
			location_copy["heroes_reside"] = false
		residents_locations.append(location_copy)
	var residents_by_location := hub_service.residents_by_location(all_heroes, residents_locations)
	# Обыватели и ремесленники (этап 38): у рабочих точек хаба показываются
	# жители профессии (назначенные и ожидающие), у закрытых до открытия
	# гильдии точек — пусто; `work_slots`/`profession_id` берутся из контента.
	var professions_index := _professions_index()
	var location_profession := _location_profession_map()
	var locations_by_id := {}
	for raw_location in locations:
		if typeof(raw_location) == TYPE_DICTIONARY:
			var raw_location_id := String((raw_location as Dictionary).get("id", "")).strip_edges()
			if not raw_location_id.is_empty() and not locations_by_id.has(raw_location_id):
				locations_by_id[raw_location_id] = raw_location
	var assignments: Dictionary = _effective_civilian_assignments(professions_index, locations_by_id)
	var locations_view: Array = []
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location_entry: Dictionary = (raw_location as Dictionary).duplicate(true)
		var location_id := String(location_entry.get("id", "")).strip_edges()
		var location_locked := bool(locked_flags.get(location_id, false))
		location_entry["visited"] = visited.has(location_id)
		location_entry["locked"] = location_locked
		location_entry["locked_hint"] = lock_hint if location_locked else ""
		var raw_residents: Variant = residents_by_location.get(location_id, [])
		location_entry["residents"] = _copy_residents(raw_residents)
		var work_slots := maxi(0, int(location_entry.get("work_slots", 0)))
		var profession_id := String(location_profession.get(location_id, ""))
		location_entry["work_slots"] = work_slots
		location_entry["profession_id"] = profession_id
		var workers: Array = []
		var citizens: Array = []
		var assigned_here := 0
		if not location_locked and work_slots > 0:
			for resident in residents:
				var citizen_id := String(resident.get("id", "")).strip_edges()
				var resident_assignment := civilian_service.assigned_location(assignments, citizen_id)
				var is_assigned_here := resident_assignment == location_id
				if is_assigned_here:
					assigned_here += 1
				var resident_profession := String(resident.get("profession_id", "")).strip_edges()
				var home_location := ""
				if professions_index.has(resident_profession):
					home_location = String((professions_index[resident_profession] as Dictionary).get("hub_location", "")).strip_edges()
				var is_present := is_assigned_here or (resident_assignment.is_empty() and home_location == location_id)
				if not is_present:
					continue
				var entry := _enrich_resident(resident, professions_index, is_assigned_here)
				citizens.append(entry)
				if is_assigned_here:
					workers.append(entry.duplicate(true))
		location_entry["workers"] = workers
		location_entry["citizens"] = citizens
		location_entry["assigned_count"] = assigned_here
		locations_view.append(location_entry)
	var hub_meta: Dictionary = {}
	var raw_hub: Variant = content.get("hub", {})
	if typeof(raw_hub) == TYPE_DICTIONARY:
		hub_meta = (raw_hub as Dictionary).duplicate(true)
	# Живое лобби (этап 41): расписание жителей и героев на текущую фазу дня
	# (детерминированно от id, guild_time и доступности точек).
	var schedule := _build_hub_schedule(all_heroes, residents_by_location, locations_view, professions_index, assignments, guild_time)
	return {
		"hub": hub_meta,
		"locations": locations_view,
		"visited": visited.duplicate(true),
		"last_location": String(state["last_location"]),
		"summary": hub_service.summary(state, locations),
		"schedule": schedule
	}

# Расписание жителей и героев хаба (этап 41, живое лобби): `{phase, guild_time,
# actors: [{kind, id, name, class, rarity, profession_id, profession_name,
# mastery_level, assigned, home_location, location_id, activity, quote, mood,
# icon}]}`. Точки, закрытые до открытия гильдии, не показывают жителей;
# порядок актёров — сначала герои отряда/резерва, затем обыватели в порядке
# жителей; всего не более `HubService.MAX_SCHEDULE_ACTORS`.
func _build_hub_schedule(all_heroes: Array, residents_by_location: Dictionary, locations_view: Array, professions_index: Dictionary, assignments: Dictionary, current_time: int) -> Dictionary:
	var phase := hub_service.day_phase(current_time)
	var available_locations: Array = []
	for raw_location in locations_view:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location: Dictionary = raw_location
		if bool(location.get("locked", false)):
			continue
		available_locations.append(location)
	var hero_home := {}
	for raw_home_key in residents_by_location.keys():
		var raw_entries: Variant = residents_by_location.get(raw_home_key, [])
		if typeof(raw_entries) != TYPE_ARRAY:
			continue
		var home_id := String(raw_home_key).strip_edges()
		for raw_entry in (raw_entries as Array):
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var entry_id := String((raw_entry as Dictionary).get("id", "")).strip_edges()
			if entry_id.is_empty() or hero_home.has(entry_id):
				continue
			hero_home[entry_id] = home_id
	var events_content := _get_hub_events_content()
	var hero_quote_texts: Array[String] = []
	var raw_quotes: Variant = events_content.get("hero_quotes", [])
	if typeof(raw_quotes) == TYPE_ARRAY:
		for raw_quote in (raw_quotes as Array):
			if typeof(raw_quote) == TYPE_STRING:
				var quote_text := String(raw_quote).strip_edges()
				if not quote_text.is_empty():
					hero_quote_texts.append(quote_text)
	var actors: Array = []
	var seen_ids := {}
	for raw_hero in all_heroes:
		if actors.size() >= HubService.MAX_SCHEDULE_ACTORS:
			break
		if typeof(raw_hero) != TYPE_DICTIONARY:
			continue
		var hero: Dictionary = raw_hero
		var hero_id := String(hero.get("id", "")).strip_edges()
		if hero_id.is_empty() or seen_ids.has(hero_id):
			continue
		seen_ids[hero_id] = true
		var home_location := String(hero_home.get(hero_id, ""))
		var hero_schedule: Dictionary = hub_service.hero_schedule(hero_id, home_location, available_locations, current_time, phase)
		var hero_location := String(hero_schedule.get("location_id", ""))
		if hero_location.is_empty():
			continue
		var hero_name := String(hero.get("name", "")).strip_edges()
		if hero_name.is_empty():
			hero_name = hero_id
		actors.append({
			"kind": "hero",
			"id": hero_id,
			"name": hero_name,
			"class": String(hero.get("class", "")).strip_edges(),
			"rarity": String(hero.get("rarity", "")).strip_edges(),
			"profession_id": "",
			"profession_name": "",
			"mastery_level": "",
			"assigned": false,
			"home_location": home_location,
			"location_id": hero_location,
			"activity": String(hero_schedule.get("activity", "")),
			"quote": _hub_quote_from(hero_quote_texts, "%s|%d" % [hero_id, current_time]),
			"mood": _actor_mood(hero),
			"icon": ""
		})
	for raw_resident in residents:
		if actors.size() >= HubService.MAX_SCHEDULE_ACTORS:
			break
		if typeof(raw_resident) != TYPE_DICTIONARY:
			continue
		var resident: Dictionary = raw_resident
		var citizen_id := String(resident.get("id", "")).strip_edges()
		var profession_id := String(resident.get("profession_id", "")).strip_edges()
		if citizen_id.is_empty() or seen_ids.has(citizen_id) or not professions_index.has(profession_id):
			continue
		seen_ids[citizen_id] = true
		var profession: Variant = professions_index[profession_id]
		if typeof(profession) != TYPE_DICTIONARY:
			continue
		var profession_map: Dictionary = profession
		var citizen_schedule: Dictionary = hub_service.citizen_schedule(citizen_id, profession_map, available_locations, current_time, phase)
		var citizen_location := String(citizen_schedule.get("location_id", ""))
		if citizen_location.is_empty():
			continue
		var citizen_name := String(resident.get("name", "")).strip_edges()
		if citizen_name.is_empty():
			citizen_name = citizen_id
		var assignment_location := civilian_service.assigned_location(assignments, citizen_id)
		var assigned_here := not assignment_location.is_empty() and assignment_location == citizen_location
		var citizen_activity := String(citizen_schedule.get("activity", ""))
		# Житель на своей точке днём, но без назначения на смену: он не работает
		# (выработки нет), поэтому занятие — «ждёт назначения», а не «работает».
		if citizen_activity == HubService.ACTIVITY_WORK and not assigned_here:
			citizen_activity = HubService.ACTIVITY_WAIT
		actors.append({
			"kind": "citizen",
			"id": citizen_id,
			"name": citizen_name,
			"class": "",
			"rarity": String(resident.get("rarity", "N")).strip_edges(),
			"profession_id": profession_id,
			"profession_name": String(profession_map.get("name", "")).strip_edges(),
			"mastery_level": String(resident.get("mastery_level", "apprentice")).strip_edges(),
			"assigned": assigned_here,
			"home_location": String(profession_map.get("hub_location", "")).strip_edges(),
			"location_id": citizen_location,
			"activity": citizen_activity,
			"quote": civilian_service.quote_for_resident(resident, profession_map, current_time),
			"mood": _actor_mood(resident),
			"icon": String(profession_map.get("icon", "")).strip_edges()
		})
	return {"phase": phase, "guild_time": current_time, "actors": actors}

# Настроение актёра (0..100) из профиля `life.state.mood`; отсутствие или
# повреждённое значение → `HUB_MOOD_FALLBACK`.
func _actor_mood(actor: Dictionary) -> int:
	var raw_life: Variant = actor.get("life", null)
	if typeof(raw_life) != TYPE_DICTIONARY:
		return HUB_MOOD_FALLBACK
	var raw_state: Variant = (raw_life as Dictionary).get("state", null)
	if typeof(raw_state) != TYPE_DICTIONARY:
		return HUB_MOOD_FALLBACK
	var raw_mood: Variant = (raw_state as Dictionary).get("mood", null)
	if typeof(raw_mood) == TYPE_INT:
		return clampi(int(raw_mood), 0, 100)
	if typeof(raw_mood) == TYPE_FLOAT:
		var number := float(raw_mood)
		if is_finite(number):
			return clampi(int(round(number)), 0, 100)
	return HUB_MOOD_FALLBACK

# Детерминированный выбор реплики из пула по стабильному хешу строки-семени
# (`id|день`); пустой пул → "".
func _hub_quote_from(quote_texts: Array[String], seed_text: String) -> String:
	if quote_texts.is_empty():
		return ""
	return quote_texts[hub_service.stable_hash(seed_text) % quote_texts.size()]

func _copy_residents(raw_residents: Variant) -> Array:
	var result: Array = []
	if typeof(raw_residents) != TYPE_ARRAY:
		return result
	for raw_entry in (raw_residents as Array):
		if typeof(raw_entry) == TYPE_DICTIONARY:
			result.append((raw_entry as Dictionary).duplicate(true))
	return result

# --- Обыватели и ремесленники (этап 38) ---------------------------------------
# Жители гильдии: генерация по seed, призыв отдельным баннером, назначение на
# рабочие точки хаба, дневная выработка за «День в гильдии», мастерство и
# обучение (мастер профессии / боевой класс по предрасположенности).

# Контент профессий (data/professions.json): ленивая загрузка и кэш; наружу
# отдаётся глубокая копия. При ошибке — пустой словарь и текст в
# get_professions_error().
func get_professions_content() -> Dictionary:
	return _get_professions_content().duplicate(true)

func get_professions_error() -> String:
	_get_professions_content()
	return _professions_error

func _get_professions_content() -> Dictionary:
	if _professions_attempted:
		return _professions_content
	var loaded: Variant = professions_loader.load_professions()
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		_professions_content = (loaded as Dictionary).duplicate(true)
		_professions_attempted = true
		_professions_error = ""
		return _professions_content
	_professions_content = {}
	var loader_error := String(professions_loader.last_error).strip_edges()
	if loader_error.is_empty():
		loader_error = "каталог профессий недоступен"
	_professions_error = loader_error
	if not _professions_warning_logged:
		_professions_warning_logged = true
		push_warning("Professions content unavailable: %s" % _professions_error)
	return _professions_content

func _professions_index() -> Dictionary:
	var content := _get_professions_content()
	if content.is_empty():
		return {}
	var raw_index: Variant = content.get("index", null)
	if typeof(raw_index) == TYPE_DICTIONARY:
		return raw_index
	return {}

func _professions_progression() -> Dictionary:
	var content := _get_professions_content()
	if content.is_empty():
		return {}
	var raw: Variant = content.get("progression", null)
	return raw if typeof(raw) == TYPE_DICTIONARY else {}

func _resident_limit() -> int:
	var content := _get_professions_content()
	if content.is_empty():
		return RESIDENTS_LIMIT_FALLBACK
	return clampi(int(content.get("max_residents", RESIDENTS_LIMIT_FALLBACK)), 1, SaveManager.MAX_RESIDENTS)

# Карта `{location_id: profession_id}` из контента профессий (точка — дом
# профессии; одна точка в текущем контенте соответствует одной профессии).
func _location_profession_map() -> Dictionary:
	var result := {}
	var professions_index := _professions_index()
	for profession_id in professions_index.keys():
		var profession: Variant = professions_index[profession_id]
		if typeof(profession) != TYPE_DICTIONARY:
			continue
		var location_id := String((profession as Dictionary).get("hub_location", "")).strip_edges()
		if location_id.is_empty() or result.has(location_id):
			continue
		result[location_id] = String(profession_id)
	return result

# Индекс точек хаба `{location_id: location}` (копия контента).
func _hub_locations_index() -> Dictionary:
	var content := _get_hub_content()
	if content.is_empty():
		return {}
	var raw_locations: Variant = content.get("locations", null)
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

# Действующие назначения жителей с учётом лимитов рабочих мест: переполнение
# слотов (например, из отредактированного сейва) не даёт выработки/скидки и
# не показывается как рабочая смена; при сохранении лишние назначения
# отфильтровываются.
func _effective_civilian_assignments(professions_index: Dictionary, locations_index: Dictionary) -> Dictionary:
	var raw_assignments: Dictionary = civilian_service.normalize_state(civilian_state)["assignments"]
	if professions_index.is_empty() or locations_index.is_empty():
		return raw_assignments
	return civilian_service.enforce_slot_limits(residents, raw_assignments, professions_index, locations_index)

func _class_names_map() -> Dictionary:
	var names := {}
	var catalogs := _get_rpg_catalogs()
	var raw_classes: Variant = catalogs.get("classes", [])
	if typeof(raw_classes) != TYPE_ARRAY:
		return names
	for raw_entry in (raw_classes as Array):
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var class_id := String(entry.get("id", "")).strip_edges()
		var class_title := String(entry.get("name", "")).strip_edges()
		if not class_id.is_empty() and not class_title.is_empty():
			names[class_id] = class_title
	return names

# Загрузка жителей и назначений из сейва: структурно уже проверено SaveManager;
# неизвестные контенту профессии/точки отфильтровываются (если контент
# доступен). При недоступном контенте данные сохраняются как есть.
func _load_residents_and_civilian(raw_residents: Variant, raw_civilian: Variant) -> void:
	residents.clear()
	var professions_index := _professions_index()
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
			residents.append(resident)
	civilian_state = civilian_service.normalize_state(raw_civilian)
	if professions_index.is_empty():
		return
	# Неизвестные контенту назначения отфильтровываются без обращения к контенту
	# хаба: допустима только рабочая точка профессии жителя. Проверка слотов
	# выполняется при сохранении/назначении (когда контент хаба доступен).
	var assignments: Dictionary = (civilian_state["assignments"] as Dictionary)
	var filtered := {}
	for key in assignments.keys():
		var citizen_id := String(key).strip_edges()
		var location_id := String(assignments[key]).strip_edges()
		if not seen_ids.has(citizen_id):
			continue
		var resident_index := _resident_index_of(citizen_id)
		if resident_index < 0:
			continue
		var resident: Dictionary = residents[resident_index]
		var profession_id := String(resident.get("profession_id", "")).strip_edges()
		if not professions_index.has(profession_id):
			continue
		var profession: Dictionary = professions_index[profession_id]
		if String(profession.get("hub_location", "")).strip_edges() != location_id:
			continue
		filtered[citizen_id] = location_id
	civilian_state = {"assignments": filtered}

# Жители для записи в сейв: при доступном контенте профессий остаются только
# записи, валидные для контента (неизвестные id отфильтровываются).
func _residents_for_save() -> Array:
	var professions_index := _professions_index()
	var result: Array = []
	var seen_ids := {}
	for resident in residents:
		var validated: Dictionary = civilian_service.validate_resident_record(resident)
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
		# Не обрезаем жителей по контентному лимиту при сохранении (иначе
		# снижение max_residents в контенте молча теряло бы жителей); предел —
		# только жёсткий лимит схемы SaveManager.
		if result.size() >= SaveManager.MAX_RESIDENTS:
			break
	return result

# Состояние назначений для сейва: только известные жители и рабочие точки
# профессий (при доступном контенте), не более лимита слотов.
func _civilian_state_for_save() -> Dictionary:
	var normalized := civilian_service.normalize_state(civilian_state)
	var raw_assignments: Dictionary = normalized["assignments"]
	if raw_assignments.is_empty():
		return {"assignments": {}}
	var professions_index := _professions_index()
	var locations_index := _hub_locations_index()
	if professions_index.is_empty() or locations_index.is_empty():
		return {"assignments": raw_assignments.duplicate(true)}
	var filtered := {}
	for key in raw_assignments.keys():
		var citizen_id := String(key).strip_edges()
		var location_id := String(raw_assignments[key]).strip_edges()
		var resident_index := _resident_index_of(citizen_id)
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

func _resident_index_of(citizen_id: String) -> int:
	var normalized_id := citizen_id.strip_edges()
	if normalized_id.is_empty():
		return -1
	for index in range(residents.size()):
		var resident: Dictionary = residents[index]
		if String(resident.get("id", "")).strip_edges() == normalized_id:
			return index
	return -1

# Обогащённая запись жителя для представлений (без мутации исходника).
func _enrich_resident(resident: Dictionary, professions_index: Dictionary, assigned_here: bool) -> Dictionary:
	var profession_id := String(resident.get("profession_id", "")).strip_edges()
	var profession_name := ""
	if professions_index.has(profession_id):
		profession_name = String((professions_index[profession_id] as Dictionary).get("name", "")).strip_edges()
	var talent: Variant = resident.get("talent", {})
	var talent_map: Dictionary = talent if typeof(talent) == TYPE_DICTIONARY else {}
	var talent_type := String(talent_map.get("type", "")).strip_edges()
	var talent_target := ""
	if talent_type == "class":
		talent_target = String(talent_map.get("class_id", "")).strip_edges()
	elif talent_type == "craft":
		talent_target = String(talent_map.get("craft_id", "")).strip_edges()
	return {
		"id": String(resident.get("id", "")).strip_edges(),
		"name": String(resident.get("name", "")).strip_edges(),
		"profession_id": profession_id,
		"profession_name": profession_name,
		"rarity": String(resident.get("rarity", "")).strip_edges(),
		"mastery": int(resident.get("mastery", 0)),
		"mastery_level": String(resident.get("mastery_level", "apprentice")).strip_edges(),
		"talent_type": talent_type,
		"talent_target": talent_target,
		"talent_label": String(talent_map.get("label", "")).strip_edges(),
		"assigned": assigned_here,
		"assigned_location": civilian_service.assigned_location(civilian_service.normalize_state(civilian_state)["assignments"], String(resident.get("id", "")))
	}

# Копия списка жителей для UI/тестов.
func get_residents() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for resident in residents:
		result.append(resident.duplicate(true))
	return result

func get_resident(citizen_id: String) -> Dictionary:
	var index := _resident_index_of(citizen_id)
	if index < 0:
		return {}
	return (residents[index] as Dictionary).duplicate(true)

## Сводка по жителям: `{count, limit, assigned, discount_percent}`.
func get_residents_summary() -> Dictionary:
	var assignments: Dictionary = civilian_service.normalize_state(civilian_state)["assignments"]
	var assigned := 0
	for resident in residents:
		if not civilian_service.assigned_location(assignments, String(resident.get("id", ""))).is_empty():
			assigned += 1
	return {
		"count": residents.size(),
		"limit": _resident_limit(),
		"assigned": assigned,
		"discount_percent": get_training_discount_percent()
	}

## Представление жителя для панелей обучения/назначения: профессия, точка,
## назначение, доступность обучения в бойца/мастера с ценой и причиной отказа,
## реплики. Пустой словарь, если житель не найден.
func get_resident_view(citizen_id: String) -> Dictionary:
	var index := _resident_index_of(citizen_id)
	if index < 0:
		return {}
	var resident: Dictionary = residents[index]
	var professions_index := _professions_index()
	var locations_index := _hub_locations_index()
	var assignments: Dictionary = civilian_service.normalize_state(civilian_state)["assignments"]
	var assigned_location := civilian_service.assigned_location(assignments, String(resident.get("id", "")))
	var enriched := _enrich_resident(resident, professions_index, not assigned_location.is_empty())
	var profession_id := String(resident.get("profession_id", "")).strip_edges()
	var profession: Dictionary = {}
	if professions_index.has(profession_id):
		profession = (professions_index[profession_id] as Dictionary).duplicate(true)
	var location_id := String(profession.get("hub_location", "")).strip_edges()
	var location: Dictionary = {}
	if locations_index.has(location_id):
		location = (locations_index[location_id] as Dictionary).duplicate(true)
	var progression := _professions_progression()
	var assign_reason := ""
	if is_guild_locked():
		assign_reason = "guild_locked"
	elif profession.is_empty():
		assign_reason = "professions_unavailable"
	else:
		var check: Dictionary = civilian_service.check_assignment(resident, assignments, profession, locations_index)
		assign_reason = String(check.get("reason", ""))
	var can_unassign := not assigned_location.is_empty()
	var train_reason := _train_class_block_reason(resident, index, professions_index)
	var train_cost := get_combat_train_cost()
	var raw_talent: Variant = resident.get("talent", {})
	var talent_map: Dictionary = raw_talent if typeof(raw_talent) == TYPE_DICTIONARY else {}
	var train_class_id := String(talent_map.get("class_id", "")).strip_edges() if String(talent_map.get("type", "")) == "class" else ""
	var promote_reason := _promote_master_block_reason(resident, index, professions_index)
	var promote_cost := get_master_promote_cost()
	var quotes: Array = []
	if typeof(profession.get("quotes", null)) == TYPE_ARRAY:
		for raw_quote in (profession["quotes"] as Array):
			if typeof(raw_quote) == TYPE_STRING:
				quotes.append(String(raw_quote))
	return {
		"ok": true,
		"resident": enriched,
		"profession": profession,
		"location": location,
		"assigned_location": assigned_location,
		"can_assign": assign_reason.is_empty(),
		"assign_reason": assign_reason,
		"can_unassign": can_unassign,
		"unassign_reason": "" if can_unassign else "not_assigned",
		"can_train_class": train_reason.is_empty(),
		"train_reason": train_reason,
		"train_class_id": train_class_id,
		"train_class_name": String(_class_names_map().get(train_class_id, train_class_id)),
		"train_cost": train_cost,
		"can_promote_master": promote_reason.is_empty(),
		"promote_reason": promote_reason,
		"promote_cost": promote_cost,
		"mastery_max": int(progression.get("mastery_max", 0)),
		"master_threshold": int(progression.get("master_threshold", 0)),
		"quotes": quotes
	}

## Список представлений всех жителей (порядок жителей).
func get_residents_view() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for resident in residents:
		var view := get_resident_view(String(resident.get("id", "")).strip_edges())
		if not view.is_empty():
			result.append(view)
	return result

## Вклад в обучение (скидка в процентах) от работающих жителей.
func get_training_discount_percent() -> int:
	var professions := _get_professions_content()
	if professions.is_empty():
		return 0
	var progression := _professions_progression()
	var assignments: Dictionary = civilian_service.normalize_state(civilian_state)["assignments"]
	return civilian_service.training_discount_percent(
		residents,
		assignments,
		professions.get("index", {}),
		int(progression.get("training_discount_cap_percent", 0)),
		_hub_locations_index()
	)

func get_combat_train_cost() -> int:
	var progression := _professions_progression()
	var base_cost := maxi(1, int(progression.get("combat_train_cost_gold", 120)))
	return civilian_service.discounted_cost(base_cost, get_training_discount_percent())

func get_master_promote_cost() -> int:
	var progression := _professions_progression()
	var base_cost := maxi(0, int(progression.get("promote_cost_gold", 60)))
	return civilian_service.discounted_cost(base_cost, get_training_discount_percent())

func _roster_space_storage() -> String:
	if heroes.size() < SaveManager.MAX_PARTY_SIZE:
		return "party"
	if reserve.size() < SaveManager.MAX_RESERVE_SIZE:
		return "reserve"
	return ""

func _train_class_block_reason(resident: Dictionary, resident_index: int, professions_index: Dictionary) -> String:
	if is_guild_locked():
		return "guild_locked"
	if professions_index.is_empty():
		return "professions_unavailable"
	var talent: Variant = resident.get("talent", {})
	if typeof(talent) != TYPE_DICTIONARY or String((talent as Dictionary).get("type", "")) != "class":
		return "no_combat_talent"
	var class_id := String((talent as Dictionary).get("class_id", "")).strip_edges()
	if class_id.is_empty():
		return "no_combat_talent"
	if not _class_names_map().has(class_id):
		return "class_unavailable"
	# Класс должен поддерживаться генератором героев (иначе он молча выбрал бы
	# другой класс): сверка с class_ids конфигурации генератора.
	var generator_config := _get_hero_generator_config()
	var config_classes: Variant = generator_config.get("class_ids", [])
	if typeof(config_classes) != TYPE_ARRAY or not (config_classes as Array).has(class_id):
		return "class_unavailable"
	if _roster_space_storage().is_empty():
		return "roster_full"
	if generator_config.is_empty():
		return "generator_unavailable"
	if _get_rpg_catalogs().is_empty():
		return "catalogs_unavailable"
	if gold < get_combat_train_cost():
		return "not_enough_gold"
	if resident_index < 0:
		return "resident_not_found"
	return ""

func _promote_master_block_reason(resident: Dictionary, resident_index: int, professions_index: Dictionary) -> String:
	if is_guild_locked():
		return "guild_locked"
	if professions_index.is_empty():
		return "professions_unavailable"
	if resident_index < 0:
		return "resident_not_found"
	if String(resident.get("mastery_level", "apprentice")) == "master":
		return "already_master"
	var progression := _professions_progression()
	var threshold := maxi(0, int(progression.get("master_threshold", 0)))
	if int(resident.get("mastery", 0)) < threshold:
		return "not_enough_mastery"
	if gold < get_master_promote_cost():
		return "not_enough_gold"
	return ""

# --- Призыв обывателей (баннер категории `civilian`) -------------------------

func _banner_category(banner: Dictionary) -> String:
	var raw: Variant = banner.get("category", "hero")
	if typeof(raw) == TYPE_STRING:
		var category := String(raw).strip_edges()
		if not category.is_empty():
			return category
	return "hero"

func _gacha_banner_exists(content: Dictionary, banner_id: String) -> bool:
	var raw_banners: Variant = content.get("banners", [])
	if typeof(raw_banners) != TYPE_ARRAY:
		return false
	for raw_banner in (raw_banners as Array):
		if typeof(raw_banner) == TYPE_DICTIONARY and String((raw_banner as Dictionary).get("id", "")).strip_edges() == banner_id:
			return true
	return false

func _citizen_seed_for(base_seed: int, slot: int, profession_id: String) -> int:
	var text := "citizen|%d|%d|%s" % [base_seed, slot, profession_id]
	var h := 2166136261
	for i in range(text.length()):
		h = h ^ text.unicode_at(i)
		h = (h * 16777619) & 0xFFFFFFFF
	var value := h & 0x7fffffff
	return value if value != 0 else 1

func _resident_id_taken(candidate_id: String, candidate_list: Array) -> bool:
	var normalized_id := candidate_id.strip_edges()
	if normalized_id.is_empty():
		return true
	for hero in heroes:
		if String(hero.get("id", "")).strip_edges() == normalized_id:
			return true
	for hero in reserve:
		if String(hero.get("id", "")).strip_edges() == normalized_id:
			return true
	for raw_entry in candidate_list:
		if typeof(raw_entry) == TYPE_DICTIONARY and String((raw_entry as Dictionary).get("id", "")).strip_edges() == normalized_id:
			return true
	return false

func _hero_id_taken(candidate_id: String) -> bool:
	var normalized_id := candidate_id.strip_edges()
	if normalized_id.is_empty():
		return true
	for hero in heroes:
		if String(hero.get("id", "")).strip_edges() == normalized_id:
			return true
	for hero in reserve:
		if String(hero.get("id", "")).strip_edges() == normalized_id:
			return true
	for resident in residents:
		if String(resident.get("id", "")).strip_edges() == normalized_id:
			return true
	return false

## Призыв обывателей/ремесленников на баннере категории `civilian`.
## Стоимость и pity — из баннера; счётчик pity баннера независим от баннеров
## героев (`gacha_state.banners[banner_id]`). Каждый слот генерирует жителя по
## детерминированному seed (`seed != 0` — воспроизводимо). Дубликат — житель с
## той же профессией и предрасположенностью: вместо нового жителя он получает
## прогресс мастерства (N/R: `mastery_duplicate_gain`), а мастер на максимуме
## получает малую компенсацию золотом (`duplicate_gold`). Золото, жители и
## состояние меняются только после успешной проверки всего пакета; при
## отказе (`guild_locked`, `not_enough_gold`, `residents_full`, ...) состояние
## не меняется.
## Возвращает `{ok, reason, banner_id, banner_name, category, multi, count,
## total_cost, gold_before, gold_after, seed, results[], new_residents[],
## new_resident_count, duplicate_count, duplicate_gold_total, pity, missions}`.
func summon_civilians(banner_id: String = "", multi: bool = false, seed: int = 0) -> Dictionary:
	var normalized_banner_id := banner_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"banner_id": normalized_banner_id,
		"banner_name": "",
		"category": "civilian",
		"multi": multi,
		"count": 0,
		"total_cost": 0,
		"gold_before": gold,
		"gold_after": gold,
		"seed": 0,
		"results": [],
		"new_residents": [],
		"new_resident_count": 0,
		"duplicate_count": 0,
		"duplicate_gold_total": 0,
		"pity": {},
		"missions": {}
	}
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	var content := _get_gacha_content()
	if content.is_empty():
		result["reason"] = "gacha_content_unavailable"
		return result
	var banner := _find_gacha_banner(content, normalized_banner_id, "civilian")
	if banner.is_empty():
		result["reason"] = REASON_BANNER_CATEGORY_MISMATCH if (not normalized_banner_id.is_empty() and _gacha_banner_exists(content, normalized_banner_id)) else "banner_not_found"
		return result
	var resolved_banner_id := String(banner.get("id", "")).strip_edges()
	result["banner_id"] = resolved_banner_id
	result["banner_name"] = String(banner.get("name", "")).strip_edges()
	var pull_count := 1
	var total_cost := 0
	if multi:
		pull_count = int(banner.get("multi_pull_count", 0))
		total_cost = int(banner.get("multi_pull_cost_gold", 0))
	else:
		total_cost = int(banner.get("cost_gold", 0))
	result["count"] = pull_count
	result["total_cost"] = total_cost
	if pull_count < 1 or total_cost < 1:
		result["reason"] = "invalid_banner"
		return result
	if gold < total_cost:
		result["reason"] = "not_enough_gold"
		return result
	var professions := _get_professions_content()
	if professions.is_empty():
		result["reason"] = "professions_unavailable"
		return result
	var professions_index: Dictionary = professions.get("index", {})
	var progression: Dictionary = professions.get("progression", {})
	var talent_config: Dictionary = professions.get("talent", {})
	var generator_config := _get_hero_generator_config()
	if generator_config.is_empty():
		result["reason"] = "generator_unavailable"
		return result
	var used_seed := seed
	if used_seed == 0:
		used_seed = _generate_gacha_seed()
	var roll: Dictionary = gacha_service.roll_batch(banner, gacha_state, pull_count, used_seed)
	if not bool(roll.get("ok", false)):
		result["reason"] = "roll_failed"
		return result
	result["seed"] = used_seed
	var raw_results: Variant = roll.get("results", [])
	if typeof(raw_results) != TYPE_ARRAY:
		result["reason"] = "roll_failed"
		return result
	var mastery_max := maxi(1, int(progression.get("mastery_max", 100)))
	var duplicate_gain: Variant = progression.get("mastery_duplicate_gain", {})
	var duplicate_gain_map: Dictionary = duplicate_gain if typeof(duplicate_gain) == TYPE_DICTIONARY else {}
	var duplicate_gold_cfg: Variant = progression.get("duplicate_gold", {})
	var duplicate_gold_map: Dictionary = duplicate_gold_cfg if typeof(duplicate_gold_cfg) == TYPE_DICTIONARY else {}
	var class_names := _class_names_map()
	var max_residents := _resident_limit()
	var working: Array = []
	for resident in residents:
		working.append(resident.duplicate(true))
	var processed: Array = []
	var new_residents: Array = []
	var duplicate_count := 0
	var duplicate_gold_total := 0
	for index in range((raw_results as Array).size()):
		var raw_entry: Variant = (raw_results as Array)[index]
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var roll_entry: Dictionary = raw_entry
		var profession_id := String(roll_entry.get("profession_id", "")).strip_edges()
		var rarity := String(roll_entry.get("rarity", "")).strip_edges()
		var slot := int(roll_entry.get("slot", index))
		if not professions_index.has(profession_id):
			result["reason"] = "profession_missing"
			return result
		var profession: Dictionary = professions_index[profession_id]
		if String(profession.get("rarity", "")).strip_edges() != rarity:
			result["reason"] = "roll_failed"
			return result
		var base_seed := _citizen_seed_for(used_seed, slot, profession_id)
		var candidate: Dictionary = {}
		var generated_ok := false
		var duplicate_index := -1
		for attempt in range(GENERATION_ATTEMPTS):
			var generation: Dictionary = citizen_generator.generate(base_seed + attempt, profession, generator_config, {
				"talent": talent_config,
				"class_names": class_names
			})
			if not bool(generation.get("ok", false)):
				result["reason"] = "generation_failed"
				return result
			var generated_resident: Variant = generation.get("resident", {})
			if typeof(generated_resident) != TYPE_DICTIONARY:
				result["reason"] = "generation_failed"
				return result
			candidate = generated_resident
			# Дубликат определяется профессией и предрасположенностью: если такой
			# житель уже есть, id кандидата не важен (идёт прогресс мастерства).
			duplicate_index = civilian_service.find_duplicate_index(working, profession_id, candidate.get("talent", {}))
			if duplicate_index >= 0:
				generated_ok = true
				break
			if not _resident_id_taken(String(candidate.get("id", "")), working):
				generated_ok = true
				break
		if not generated_ok:
			result["reason"] = "generation_failed"
			return result
		if duplicate_index >= 0:
			var existing: Dictionary = working[duplicate_index]
			var mastery_before := clampi(int(existing.get("mastery", 0)), 0, mastery_max)
			var gain := maxi(0, int(duplicate_gain_map.get(rarity, 0)))
			var mastery_after := clampi(mastery_before + gain, 0, mastery_max)
			existing["mastery"] = mastery_after
			var applied_gain := mastery_after - mastery_before
			var dup_gold := 0
			if String(existing.get("mastery_level", "apprentice")) == "master" and mastery_after >= mastery_max:
				dup_gold = maxi(0, int(duplicate_gold_map.get(rarity, 0)))
			duplicate_gold_total += dup_gold
			duplicate_count += 1
			processed.append({
				"slot": slot,
				"profession_id": profession_id,
				"profession_name": String(profession.get("name", "")),
				"rarity": rarity,
				"pity": String(roll_entry.get("pity", "")),
				"is_new": false,
				"duplicate": true,
				"citizen_id": String(existing.get("id", "")),
				"citizen_name": String(existing.get("name", "")),
				"mastery_gain": applied_gain,
				"duplicate_gold": dup_gold,
				"mastery_level": String(existing.get("mastery_level", "apprentice"))
			})
			continue
		if working.size() >= max_residents:
			result["reason"] = "residents_full"
			return result
		working.append(candidate)
		var candidate_talent_label := ""
		var candidate_talent: Variant = candidate.get("talent", null)
		if typeof(candidate_talent) == TYPE_DICTIONARY:
			candidate_talent_label = String((candidate_talent as Dictionary).get("label", ""))
		var new_entry := {
			"slot": slot,
			"profession_id": profession_id,
			"profession_name": String(profession.get("name", "")),
			"rarity": rarity,
			"pity": String(roll_entry.get("pity", "")),
			"is_new": true,
			"duplicate": false,
			"citizen_id": String(candidate.get("id", "")),
			"citizen_name": String(candidate.get("name", "")),
			"talent_label": candidate_talent_label,
			"mastery_gain": 0,
			"duplicate_gold": 0,
			"mastery_level": "apprentice"
		}
		processed.append(new_entry)
		new_residents.append({
			"citizen_id": String(candidate.get("id", "")),
			"citizen_name": String(candidate.get("name", "")),
			"profession_id": profession_id,
			"profession_name": String(profession.get("name", "")),
			"rarity": rarity,
			"talent_label": String(new_entry["talent_label"])
		})
	if duplicate_gold_total < 0 or duplicate_gold_total > 2147483647:
		result["reason"] = "gold_limit"
		return result
	if gold > 2147483647 - duplicate_gold_total + total_cost:
		result["reason"] = "gold_limit"
		return result
	var gold_after := gold - total_cost + duplicate_gold_total
	if gold_after < 0 or gold_after > 2147483647:
		result["reason"] = "gold_limit"
		return result
	# Изменения применяются только после успешной проверки всего пакета.
	gold = gold_after
	residents.clear()
	for raw_resident in working:
		if typeof(raw_resident) == TYPE_DICTIONARY:
			residents.append(raw_resident)
	var next_state := {}
	var raw_next_state: Variant = roll.get("state", null)
	if typeof(raw_next_state) == TYPE_DICTIONARY:
		next_state = (raw_next_state as Dictionary).duplicate(true)
	gacha_state = gacha_service.normalize_state(next_state)
	result["ok"] = true
	result["reason"] = ""
	result["results"] = processed
	result["new_residents"] = new_residents
	result["new_resident_count"] = new_residents.size()
	result["duplicate_count"] = duplicate_count
	result["duplicate_gold_total"] = duplicate_gold_total
	result["gold_after"] = gold
	result["pity"] = gacha_service.banner_pity(resolved_banner_id, gacha_state)
	result["missions"] = _mission_noop_result("summon_residents")
	return result

# --- Назначение жителей на рабочие точки --------------------------------------

## Назначает жителя на его рабочую точку (профессия → `hub_location`) или на
## явно указанную точку. При отказе состояние не меняется. Причины:
## `guild_locked`, `resident_not_found`, `professions_unavailable`,
## `hub_unavailable`, `already_assigned`, `location_not_found`,
## `not_profession_workplace`, `not_workplace`, `no_free_slot`.
func assign_resident(citizen_id: String, location_id: String = "") -> Dictionary:
	var normalized_id := citizen_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"citizen_id": normalized_id,
		"citizen_name": "",
		"location_id": location_id.strip_edges(),
		"location_name": ""
	}
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	var resident_index := _resident_index_of(normalized_id)
	if resident_index < 0:
		result["reason"] = "resident_not_found"
		return result
	var resident: Dictionary = residents[resident_index]
	result["citizen_name"] = String(resident.get("name", ""))
	var professions_index := _professions_index()
	if professions_index.is_empty():
		result["reason"] = "professions_unavailable"
		return result
	var locations_index := _hub_locations_index()
	if locations_index.is_empty():
		result["reason"] = "hub_unavailable"
		return result
	var profession_id := String(resident.get("profession_id", "")).strip_edges()
	if not professions_index.has(profession_id):
		result["reason"] = "professions_unavailable"
		return result
	var profession: Dictionary = professions_index[profession_id]
	var assignments: Dictionary = (civilian_service.normalize_state(civilian_state)["assignments"] as Dictionary).duplicate(true)
	var requested_location := location_id.strip_edges()
	if not civilian_service.assigned_location(assignments, normalized_id).is_empty():
		result["reason"] = "already_assigned"
		result["location_id"] = civilian_service.assigned_location(assignments, normalized_id)
		return result
	if not requested_location.is_empty() and not locations_index.has(requested_location):
		result["reason"] = "location_not_found"
		result["location_id"] = requested_location
		return result
	var profession_location := String(profession.get("hub_location", "")).strip_edges()
	if not requested_location.is_empty() and requested_location != profession_location:
		result["reason"] = "not_profession_workplace"
		result["location_id"] = requested_location
		return result
	var check: Dictionary = civilian_service.check_assignment(resident, assignments, profession, locations_index)
	var target_location := String(check.get("location_id", "")).strip_edges()
	if not requested_location.is_empty():
		target_location = requested_location
	if not bool(check.get("ok", false)):
		result["reason"] = String(check.get("reason", "no_free_slot"))
		result["location_id"] = target_location
		return result
	var location: Dictionary = locations_index[target_location]
	var work_slots := maxi(0, int(location.get("work_slots", 0)))
	if work_slots <= 0:
		result["reason"] = "not_workplace"
		result["location_id"] = target_location
		return result
	if civilian_service.assigned_count_at(assignments, target_location) >= work_slots:
		result["reason"] = "no_free_slot"
		result["location_id"] = target_location
		return result
	assignments[normalized_id] = target_location
	civilian_state = {"assignments": assignments}
	result["ok"] = true
	result["reason"] = ""
	result["location_id"] = target_location
	result["location_name"] = String(location.get("name", ""))
	return result

## Снимает жителя с рабочей точки. Причины отказа: `resident_not_found`,
## `not_assigned`.
func unassign_resident(citizen_id: String) -> Dictionary:
	var normalized_id := citizen_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"citizen_id": normalized_id,
		"citizen_name": "",
		"location_id": ""
	}
	var resident_index := _resident_index_of(normalized_id)
	if resident_index < 0:
		result["reason"] = "resident_not_found"
		return result
	var resident: Dictionary = residents[resident_index]
	result["citizen_name"] = String(resident.get("name", ""))
	var assignments: Dictionary = (civilian_service.normalize_state(civilian_state)["assignments"] as Dictionary).duplicate(true)
	if not assignments.has(normalized_id):
		result["reason"] = "not_assigned"
		return result
	result["location_id"] = String(assignments[normalized_id])
	assignments.erase(normalized_id)
	civilian_state = {"assignments": assignments}
	result["ok"] = true
	result["reason"] = ""
	return result

## Быстрое назначение: первый (в порядке жителей) неназначенный житель, чья
## профессия привязана к точке. Причины отказа добавляют `no_resident_available`.
func assign_first_unassigned_at(location_id: String) -> Dictionary:
	var normalized_location := location_id.strip_edges()
	if is_guild_locked():
		return {"ok": false, "reason": "guild_locked", "citizen_id": "", "citizen_name": "", "location_id": normalized_location, "location_name": ""}
	var professions_index := _professions_index()
	var locations_index := _hub_locations_index()
	if professions_index.is_empty():
		return {"ok": false, "reason": "professions_unavailable", "citizen_id": "", "citizen_name": "", "location_id": normalized_location, "location_name": ""}
	if not locations_index.has(normalized_location):
		return {"ok": false, "reason": "location_not_found", "citizen_id": "", "citizen_name": "", "location_id": normalized_location, "location_name": ""}
	var assignments: Dictionary = civilian_service.normalize_state(civilian_state)["assignments"]
	for resident in residents:
		var citizen_id := String(resident.get("id", "")).strip_edges()
		if not civilian_service.assigned_location(assignments, citizen_id).is_empty():
			continue
		var profession_id := String(resident.get("profession_id", "")).strip_edges()
		if not professions_index.has(profession_id):
			continue
		var profession: Dictionary = professions_index[profession_id]
		if String(profession.get("hub_location", "")).strip_edges() != normalized_location:
			continue
		return assign_resident(citizen_id, normalized_location)
	return {"ok": false, "reason": "no_resident_available", "citizen_id": "", "citizen_name": "", "location_id": normalized_location, "location_name": ""}

## Быстрое снятие: последний назначенный на точку житель (в порядке жителей).
func unassign_last_at(location_id: String) -> Dictionary:
	var normalized_location := location_id.strip_edges()
	var assignments: Dictionary = civilian_service.normalize_state(civilian_state)["assignments"]
	var target_id := ""
	for resident in residents:
		var citizen_id := String(resident.get("id", "")).strip_edges()
		if civilian_service.assigned_location(assignments, citizen_id) == normalized_location:
			target_id = citizen_id
	if target_id.is_empty():
		return {"ok": false, "reason": "no_worker_at_location", "citizen_id": "", "citizen_name": "", "location_id": normalized_location, "location_name": ""}
	return unassign_resident(target_id)

# --- Обучение: боевой класс и мастер профессии --------------------------------

## Обучает обывателя в боевой класс по его предрасположенности: списывает
## золото (`combat_train_cost_gold` со скидкой работающих мастеров), создаёт
## героя 1 уровня с валидным RPG-профилем (через `HeroGenerator`), сохраняя
## имя, внешность, характер (жизненный профиль), память и отношения; герой
## встаёт в свободный слот отряда (или резерва), житель убирается из
## жителей и назначений. При отказе состояние не меняется. Причины:
## `guild_locked`, `resident_not_found`, `no_combat_talent`, `class_unavailable`,
## `roster_full`, `professions_unavailable`, `generator_unavailable`,
## `catalogs_unavailable`, `not_enough_gold`, `generation_failed`.
func train_resident_class(citizen_id: String) -> Dictionary:
	var normalized_id := citizen_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"citizen_id": normalized_id,
		"citizen_name": "",
		"hero_id": "",
		"hero_name": "",
		"class_id": "",
		"class_name": "",
		"rarity": "",
		"cost": 0,
		"gold_before": gold,
		"gold_after": gold,
		"storage": "",
		"memory_added": false,
		"missions": {}
	}
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	var resident_index := _resident_index_of(normalized_id)
	if resident_index < 0:
		result["reason"] = "resident_not_found"
		return result
	var resident: Dictionary = residents[resident_index]
	result["citizen_name"] = String(resident.get("name", ""))
	var professions_index := _professions_index()
	var block_reason := _train_class_block_reason(resident, resident_index, professions_index)
	if not block_reason.is_empty():
		result["reason"] = block_reason
		return result
	var talent: Dictionary = resident.get("talent", {})
	var class_id := String(talent.get("class_id", "")).strip_edges()
	var class_title := String(_class_names_map().get(class_id, class_id))
	result["class_id"] = class_id
	result["class_name"] = class_title
	var config := _get_hero_generator_config()
	var catalogs := _get_rpg_catalogs()
	var storage := _roster_space_storage()
	if storage.is_empty():
		result["reason"] = "roster_full"
		return result
	var cost := get_combat_train_cost()
	result["cost"] = cost
	if gold < cost:
		result["reason"] = "not_enough_gold"
		return result
	var rarity := String(resident.get("rarity", "N")).strip_edges()
	if rarity.is_empty():
		rarity = "N"
	result["rarity"] = rarity
	var base_seed := int(resident.get("generation_seed", 1)) ^ 0x5f3759df
	base_seed = base_seed & 0x7fffffff
	if base_seed == 0:
		base_seed = 1
	var hero: Dictionary = {}
	var generated_ok := false
	for attempt in range(GENERATION_ATTEMPTS):
		var generation: Dictionary = hero_generator.generate(base_seed + attempt, catalogs, config, {
			"class_id": class_id,
			"rarity": rarity
		})
		if not bool(generation.get("ok", false)):
			continue
		var candidate: Variant = generation.get("hero", {})
		if typeof(candidate) != TYPE_DICTIONARY:
			continue
		hero = candidate
		if not _hero_id_taken(String(hero.get("id", ""))):
			generated_ok = true
			break
	if not generated_ok or hero.is_empty():
		result["reason"] = "generation_failed"
		return result
	# Сгенерированный профиль должен соответствовать выбранному классу
	# (защита от рассинхрона контента профессий и генератора героев).
	var rpg_profile: Variant = hero.get("rpg", null)
	if typeof(rpg_profile) != TYPE_DICTIONARY or String((rpg_profile as Dictionary).get("class_id", "")).strip_edges() != class_id:
		result["reason"] = "generation_failed"
		return result
	var hero_id := String(hero.get("id", "")).strip_edges()
	hero["name"] = String(resident.get("name", "")).strip_edges()
	hero["rarity"] = rarity
	if typeof(resident.get("appearance", null)) == TYPE_DICTIONARY:
		hero["appearance"] = (resident["appearance"] as Dictionary).duplicate(true)
	var life_result: Dictionary = _life_model.validate(resident.get("life", null), normalized_id)
	var life: Dictionary = {}
	if bool(life_result["ok"]):
		life = (life_result["life"] as Dictionary).duplicate(true)
	else:
		life = _life_model.default_life()
	# Отношения жителя сохраняются; связь с собственным новым id героя
	# невозможна (id сменился с civ_* на hero_*).
	var relationships: Dictionary = life["relationships"]
	if relationships.has(hero_id):
		relationships.erase(hero_id)
	var memories: Array = life["memories"]
	memories.append({
		"type": "achievement",
		"participants": [normalized_id],
		"game_time": maxi(0, guild_time),
		"valence": 35,
		"importance": 40,
		"context": "Обучен(а) в гильдии: %s" % class_title
	})
	while memories.size() > CharacterLifeModel.MAX_MEMORIES:
		memories.remove_at(0)
	var hero_life_result: Dictionary = _life_model.validate(life, hero_id)
	if not bool(hero_life_result["ok"]):
		result["reason"] = "generation_failed"
		return result
	hero["life"] = hero_life_result["life"]
	result["memory_added"] = true
	# Применение изменений (атомарно после всех проверок).
	var gold_before := gold
	gold -= cost
	residents.remove_at(resident_index)
	var assignments: Dictionary = (civilian_service.normalize_state(civilian_state)["assignments"] as Dictionary).duplicate(true)
	if assignments.has(normalized_id):
		assignments.erase(normalized_id)
		civilian_state = {"assignments": assignments}
	if storage == "party":
		heroes.append(hero)
	else:
		reserve.append(hero)
	result["ok"] = true
	result["reason"] = ""
	result["hero_id"] = hero_id
	result["hero_name"] = String(hero["name"])
	result["gold_before"] = gold_before
	result["gold_after"] = gold
	result["storage"] = storage
	if storage == "party":
		result["missions"] = _apply_mission_event({"type": "roster_update", "party_size": heroes.size(), "reserve_size": reserve.size()})
	else:
		result["missions"] = _mission_noop_result("roster_update")
	return result

## Повышает подмастерье до мастера профессии: требуется накопленное мастерство
## (`master_threshold`) и плата (`promote_cost_gold` со скидкой работающих
## мастеров). Мастер получает усиленную дневную выработку и скидку обучения.
## При отказе состояние не меняется. Причины: `guild_locked`,
## `resident_not_found`, `professions_unavailable`, `already_master`,
## `not_enough_mastery`, `not_enough_gold`.
func promote_resident_master(citizen_id: String) -> Dictionary:
	var normalized_id := citizen_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"citizen_id": normalized_id,
		"citizen_name": "",
		"profession_id": "",
		"profession_name": "",
		"mastery_level": "",
		"mastery": 0,
		"cost": 0,
		"gold_before": gold,
		"gold_after": gold
	}
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	var resident_index := _resident_index_of(normalized_id)
	if resident_index < 0:
		result["reason"] = "resident_not_found"
		return result
	var resident: Dictionary = residents[resident_index]
	result["citizen_name"] = String(resident.get("name", ""))
	var profession_id := String(resident.get("profession_id", "")).strip_edges()
	result["profession_id"] = profession_id
	var professions_index := _professions_index()
	if professions_index.has(profession_id):
		result["profession_name"] = String((professions_index[profession_id] as Dictionary).get("name", ""))
	var block_reason := _promote_master_block_reason(resident, resident_index, professions_index)
	if not block_reason.is_empty():
		result["reason"] = block_reason
		return result
	var progression := _professions_progression()
	var mastery_max := maxi(1, int(progression.get("mastery_max", 100)))
	var cost := get_master_promote_cost()
	result["cost"] = cost
	if gold < cost:
		result["reason"] = "not_enough_gold"
		return result
	var gold_before := gold
	gold -= cost
	resident["mastery_level"] = "master"
	resident["mastery"] = clampi(int(resident.get("mastery", 0)), 0, mastery_max)
	result["ok"] = true
	result["reason"] = ""
	result["mastery_level"] = "master"
	result["mastery"] = int(resident["mastery"])
	result["gold_before"] = gold_before
	result["gold_after"] = gold
	return result

# --- День гильдии: работа обывателей ------------------------------------------

# Начисляет дневную выработку работающих жителей за `cycles` дней гильдии:
# золото (с ограничением int32), лечение отряда (распределяется по раненым
# героям), настроение отряда (life.state.mood, 0..100), прирост мастерства
# работающих жителей, короткие реплики. Результат добавляется в отчёт дня как
# `workshops`; при недоступном контенте профессий — `{ok: false, ...}`.
# Живое лобби (этап 41): в `workshops` добавляются `day`, `events` (события
# работавших жителей из data/hub_events.json) и `hero_events` (события героев);
# это описательные события в рамках уже начисленных production-эффектов —
# числа выработки, золото, лечение, настроение и мастерство не меняются.
func _simulate_civilian_work(report: Dictionary, cycles: int) -> void:
	var workshops := {
		"ok": true,
		"reason": "",
		"workers": [],
		"worked": 0,
		"gold_gained": 0,
		"heal_total": 0,
		"healed": [],
		"mood_total": 0,
		"mood_changed": 0,
		"mood_heroes": 0,
		"mastery_gained": {},
		"lines": [],
		"day": guild_time,
		"events": [],
		"hero_events": []
	}
	report["workshops"] = workshops
	var processed_days: Array[int] = []
	var first_day := guild_time - maxi(0, cycles) + 1
	for cycle_index in range(maxi(0, cycles)):
		processed_days.append(first_day + cycle_index)
	if not processed_days.is_empty():
		workshops["day"] = processed_days[processed_days.size() - 1]
	if residents.is_empty():
		# Жителей нет — событие героя на каждый день всё равно возможно.
		_finish_idle_workshops(workshops, processed_days)
		return
	var professions := _get_professions_content()
	if professions.is_empty():
		workshops["ok"] = false
		workshops["reason"] = "professions_unavailable"
		return
	var professions_index: Dictionary = professions.get("index", {})
	var progression: Dictionary = professions.get("progression", {})
	var locations_index := _hub_locations_index()
	if locations_index.is_empty():
		workshops["ok"] = false
		workshops["reason"] = "hub_unavailable"
		return
	var assignments: Dictionary = civilian_service.normalize_state(civilian_state)["assignments"]
	if assignments.is_empty():
		_finish_idle_workshops(workshops, processed_days)
		return
	# Переполнение слотов из отредактированного сейва не даёт выработки:
	# работают только жители в пределах work_slots (порядок — порядок жителей).
	assignments = civilian_service.enforce_slot_limits(residents, assignments, professions_index, locations_index)
	if assignments.is_empty():
		_finish_idle_workshops(workshops, processed_days)
		return
	# События дня (этап 41): для каждого дня — сначала события работавших
	# жителей, затем событие героя; история сессии пополняется в этом же
	# хронологическом порядке и только для успешно обработанных дней.
	var history_entries: Array = []
	for cycle_index in range(processed_days.size()):
		var day := processed_days[cycle_index]
		var plan: Array = civilian_service.production_plan(residents, assignments, professions_index, locations_index, progression, day)
		var day_events: Array = []
		for raw_entry in plan:
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw_entry
			var citizen_id := String(entry.get("citizen_id", "")).strip_edges()
			var output_type := String(entry.get("output_type", ""))
			var amount := maxi(0, int(entry.get("amount", 0)))
			var worker_entry := entry.duplicate(true)
			worker_entry["day"] = day
			(workshops["workers"] as Array).append(worker_entry)
			workshops["worked"] = int(workshops["worked"]) + 1
			match output_type:
				"gold":
					var room := 2147483647 - gold
					var gained := mini(amount, room)
					if gained > 0:
						gold += gained
					workshops["gold_gained"] = int(workshops["gold_gained"]) + gained
				"heal_hp":
					workshops["heal_total"] = int(workshops["heal_total"]) + amount
					var healed_entries: Array = _apply_party_heal(amount)
					for healed_entry in healed_entries:
						(workshops["healed"] as Array).append(healed_entry)
				"morale":
					workshops["mood_total"] = int(workshops["mood_total"]) + amount
					var mood_result: Dictionary = _apply_party_mood(amount)
					workshops["mood_changed"] = int(workshops["mood_changed"]) + int(mood_result.get("changed", 0))
					workshops["mood_heroes"] = int(workshops["mood_heroes"]) + int(mood_result.get("heroes", 0))
				_:
					pass
			# Прирост мастерства работающего жителя.
			var resident_index := _resident_index_of(citizen_id)
			if resident_index >= 0:
				var resident: Dictionary = residents[resident_index]
				var before := int(resident.get("mastery", 0))
				var after := int(entry.get("mastery_after", before))
				resident["mastery"] = after
				if after > before:
					var gains: Dictionary = workshops["mastery_gained"]
					gains[citizen_id] = int(gains.get(citizen_id, 0)) + (after - before)
			var quote := String(entry.get("quote", "")).strip_edges()
			if not quote.is_empty():
				(workshops["lines"] as Array).append("%s (%s): %s" % [String(entry.get("name", "")), String(entry.get("profession_name", "")), quote])
			# Событие дня гильдии у этого жителя (этап 41, живое лобби).
			var worker_event: Dictionary = _hub_worker_event(entry, day)
			if not worker_event.is_empty():
				(workshops["events"] as Array).append(worker_event)
				day_events.append(worker_event)
		var hero_event: Dictionary = _hub_hero_event(day)
		if not hero_event.is_empty():
			(workshops["hero_events"] as Array).append(hero_event)
			day_events.append(hero_event)
		for day_event in day_events:
			history_entries.append((day_event as Dictionary).duplicate(true))
	_push_hub_event_history(history_entries)

# День без работавших жителей (нет жителей/назначений): отчёт успешен, событий
# жителей нет, для каждого дня добавляется событие героя; история пополняется.
func _finish_idle_workshops(workshops: Dictionary, processed_days: Array[int]) -> void:
	var history_entries: Array = []
	for processed_day in processed_days:
		var hero_event: Dictionary = _hub_hero_event(processed_day)
		if hero_event.is_empty():
			continue
		(workshops["hero_events"] as Array).append(hero_event)
		history_entries.append(hero_event.duplicate(true))
	_push_hub_event_history(history_entries)

# Событие «Дня гильдии» для работавшего жителя: детерминированный выбор из
# `data/hub_events.json` по профессии, id жителя и дню. Возвращает запись
# `{id, kind, citizen_id, name, profession_id, profession_name, location_id,
# location_name, day, text, effect: {type, amount}}` или `{}`.
func _hub_worker_event(entry: Dictionary, day: int) -> Dictionary:
	var events_content := _get_hub_events_content()
	if events_content.is_empty():
		return {}
	var raw_index: Variant = events_content.get("index", null)
	if typeof(raw_index) != TYPE_DICTIONARY:
		return {}
	var profession_id := String(entry.get("profession_id", "")).strip_edges()
	if profession_id.is_empty() or not (raw_index as Dictionary).has(profession_id):
		return {}
	var raw_candidates: Variant = (raw_index as Dictionary)[profession_id]
	if typeof(raw_candidates) != TYPE_ARRAY or (raw_candidates as Array).is_empty():
		return {}
	var candidates: Array = raw_candidates
	var citizen_id := String(entry.get("citizen_id", "")).strip_edges()
	var pick_index := int(hub_service.stable_hash("%s|%s|%d" % [citizen_id, profession_id, day]) % candidates.size())
	var raw_event: Variant = candidates[pick_index]
	if typeof(raw_event) != TYPE_DICTIONARY:
		return {}
	var event: Dictionary = raw_event
	var actor_name := String(entry.get("name", "")).strip_edges()
	if actor_name.is_empty():
		actor_name = citizen_id
	var text := HubEventsLoader.render_text(String(event.get("text", "")), actor_name)
	if text.is_empty():
		return {}
	return {
		"id": String(event.get("id", "")).strip_edges(),
		"kind": "work",
		"citizen_id": citizen_id,
		"name": actor_name,
		"profession_id": profession_id,
		"profession_name": String(entry.get("profession_name", "")).strip_edges(),
		"location_id": String(entry.get("location_id", "")).strip_edges(),
		"location_name": String(entry.get("location_name", "")).strip_edges(),
		"day": day,
		"text": text,
		"effect": {
			"type": String(entry.get("output_type", "")).strip_edges(),
			"amount": maxi(0, int(entry.get("amount", 0)))
		}
	}

# Событие «Дня гильдии» для героя отряда: один герой (детерминированно по дню)
# и одна строка из `hero_events` (с учётом фазы дня). Возвращает запись
# `{id, kind: "hero", hero_id, hero_name, day, phase, text}` или `{}`.
func _hub_hero_event(day: int) -> Dictionary:
	if heroes.is_empty():
		return {}
	var events_content := _get_hub_events_content()
	if events_content.is_empty():
		return {}
	var raw_candidates: Variant = events_content.get("hero_events", [])
	if typeof(raw_candidates) != TYPE_ARRAY:
		return {}
	var phase := hub_service.day_phase(day)
	var candidates: Array = []
	for raw_candidate in (raw_candidates as Array):
		if typeof(raw_candidate) != TYPE_DICTIONARY:
			continue
		var candidate: Dictionary = raw_candidate
		var candidate_phase := String(candidate.get("phase", "any")).strip_edges()
		if candidate_phase == "any" or candidate_phase == phase:
			candidates.append(candidate)
	if candidates.is_empty():
		return {}
	var hero_index := int(hub_service.stable_hash("hero_event|%d" % day) % heroes.size())
	if hero_index < 0 or hero_index >= heroes.size():
		return {}
	var hero: Dictionary = heroes[hero_index]
	var hero_id := String(hero.get("id", "")).strip_edges()
	if hero_id.is_empty():
		return {}
	var hero_name := String(hero.get("name", "")).strip_edges()
	if hero_name.is_empty():
		hero_name = hero_id
	var event_index := int(hub_service.stable_hash("%s|%d" % [hero_id, day]) % candidates.size())
	var picked: Dictionary = candidates[event_index]
	var text := HubEventsLoader.render_text(String(picked.get("text", "")), hero_name)
	if text.is_empty():
		return {}
	return {
		"id": String(picked.get("id", "")).strip_edges(),
		"kind": "hero",
		"hero_id": hero_id,
		"hero_name": hero_name,
		"day": day,
		"phase": phase,
		"text": text
	}

# Добавляет записи в историю событий сессии (в переданном порядке — по дням и
# жителям) и ограничивает её длину `HUB_EVENTS_HISTORY_LIMIT` (кольцевой буфер).
func _push_hub_event_history(entries: Array) -> void:
	for raw_entry in entries:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		hub_events_history.append((raw_entry as Dictionary).duplicate(true))
	while hub_events_history.size() > HUB_EVENTS_HISTORY_LIMIT:
		hub_events_history.pop_front()

# Лечит раненых героев отряда суммарно на `pool` HP (в порядке убывания
# недостающего здоровья, при равенстве — в порядке отряда). Возвращает
# список `{hero_id, hero_name, amount}` фактически вылеченных.
func _apply_party_heal(pool: int) -> Array:
	var healed: Array = []
	var remaining := maxi(0, pool)
	if remaining <= 0:
		return healed
	var candidates: Array = []
	for index in range(heroes.size()):
		var hero: Dictionary = heroes[index]
		var missing := maxi(0, int(hero.get("max_hp", 0)) - int(hero.get("hp", 0)))
		if missing <= 0:
			continue
		candidates.append({"index": index, "missing": missing})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["missing"]) != int(b["missing"]):
			return int(a["missing"]) > int(b["missing"])
		return int(a["index"]) < int(b["index"])
	)
	for raw_candidate in candidates:
		if remaining <= 0:
			break
		var candidate: Dictionary = raw_candidate
		var hero_index := int(candidate["index"])
		if hero_index < 0 or hero_index >= heroes.size():
			continue
		var hero: Dictionary = heroes[hero_index]
		var missing := maxi(0, int(hero.get("max_hp", 0)) - int(hero.get("hp", 0)))
		var amount := mini(missing, remaining)
		if amount <= 0:
			continue
		hero["hp"] = int(hero.get("hp", 0)) + amount
		remaining -= amount
		healed.append({
			"hero_id": String(hero.get("id", "")),
			"hero_name": String(hero.get("name", "")),
			"amount": amount
		})
	return healed

# Повышает настроение героев отряда (life.state.mood, 0..100) на `amount`.
# Возвращает `{changed, heroes}` — суммарный прирост настроения и число
# затронутых героев.
func _apply_party_mood(amount: int) -> Dictionary:
	var changed_total := 0
	var heroes_changed := 0
	var delta := maxi(0, amount)
	if delta <= 0:
		return {"changed": 0, "heroes": 0}
	for hero in heroes:
		var hero_id := String(hero.get("id", "")).strip_edges()
		var life_result: Dictionary = _life_model.validate(hero.get("life", null), hero_id)
		if not bool(life_result["ok"]):
			continue
		var life: Dictionary = (life_result["life"] as Dictionary).duplicate(true)
		var state: Dictionary = life["state"]
		var before := int(state.get("mood", 0))
		var after := clampi(before + delta, 0, 100)
		if after == before:
			continue
		state["mood"] = after
		var validation: Dictionary = _life_model.validate(life, hero_id)
		if not bool(validation["ok"]):
			continue
		hero["life"] = validation["life"]
		changed_total += after - before
		heroes_changed += 1
	return {"changed": changed_total, "heroes": heroes_changed}

# Отмечает точку хаба посещённой (выбор/вход в точку). При отказе
# (`hub_unavailable`, `location_not_found`, `visited_limit`) состояние не
# меняется. Возвращает `{ok, reason, location_id, first_visit, changed}`.
func visit_hub_location(location_id: String) -> Dictionary:
	var normalized_id := location_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"location_id": normalized_id,
		"first_visit": false,
		"changed": false
	}
	var content := _get_hub_content()
	if content.is_empty():
		result["reason"] = "hub_unavailable"
		return result
	var raw_locations: Variant = content.get("locations", [])
	var locations: Array = raw_locations if typeof(raw_locations) == TYPE_ARRAY else []
	var visit: Dictionary = hub_service.mark_visited(hub_state, normalized_id, locations)
	if not bool(visit.get("ok", false)):
		result["reason"] = String(visit.get("reason", "location_not_found"))
		return result
	hub_state = hub_service.normalize_state(visit.get("state", hub_state))
	result["ok"] = true
	result["location_id"] = String(visit.get("location_id", normalized_id))
	result["first_visit"] = bool(visit.get("first_visit", false))
	result["changed"] = bool(visit.get("changed", false))
	return result

func apply_battle_result(victory: bool, rules: Dictionary = {}, consumable_usage: Dictionary = {}) -> Dictionary:
	var guild_locked_before := is_guild_locked()
	var floor_before := floor_number
	var result: Dictionary = battle_result_service.apply_battle_result(heroes, floor_number, gold, victory, rules)
	floor_number = int(result.get("floor", floor_number))
	gold = int(result.get("gold", gold))
	var xp_reward := int(result.get("xp_reward", 0))
	var xp_events: Array = []
	var xp_applied := 0
	var level_ups := 0
	if victory and xp_reward > 0:
		var catalogs := _get_rpg_catalogs()
		if catalogs.is_empty():
			push_warning("Progression skipped: RPG catalogs unavailable (%s)" % _rpg_catalogs_error)
			result["xp_skipped"] = true
		else:
			for hero in heroes:
				var xp_event: Dictionary = rpg_progression_service.apply_xp(hero, xp_reward, catalogs)
				xp_events.append(xp_event)
				if bool(xp_event.get("ok", false)):
					xp_applied += 1
					level_ups += int(xp_event.get("levels_gained", 0))
				else:
					push_warning("Progression skipped for %s: %s" % [
						String(hero.get("id", "")), String(xp_event.get("error", ""))
					])
	result["xp_events"] = xp_events
	result["xp_applied"] = xp_applied
	result["level_ups"] = level_ups
	var event_type := "battle_victory" if victory else "battle_defeat"
	var life_events_applied := 0
	var goals_progressed := 0
	var goals_completed := 0
	for hero in heroes:
		var life_result := character_life_service.apply_event(hero, {"type": event_type})
		if bool(life_result.get("applied", false)):
			life_events_applied += 1
			var progressed: Array = life_result.get("goals_progressed", [])
			var completed: Array = life_result.get("goals_completed", [])
			goals_progressed += progressed.size()
			goals_completed += completed.size()
	result["life_events_applied"] = life_events_applied
	result["goals_progressed"] = goals_progressed
	result["goals_completed"] = goals_completed
	# Расходники, потраченные в бою, списываются из persistent-инвентаря героев
	# (независимо от исхода боя); usage приходит из BattleManager.get_rpg_consumable_usage().
	var spent: Array = _apply_rpg_consumable_usage(consumable_usage)
	var spent_total := 0
	for spent_entry in spent:
		spent_total += int((spent_entry as Dictionary).get("quantity", 0))
	result["consumables_spent"] = spent
	result["consumables_spent_total"] = spent_total
	# Пополнение расходников: победа на каждом CONSUMABLE_RESTOCK_FLOOR_STEP-м
	# этаже (этаж победы — floor_before) выдаёт героям без лечебных расходников
	# по 1 «Настою восстановления». Идёт после списания usage, поэтому герой,
	# израсходовавший последний настой в этом бою, получает новый.
	var granted: Array = []
	if victory and CONSUMABLE_RESTOCK_FLOOR_STEP > 0 and floor_before > 0 and floor_before % CONSUMABLE_RESTOCK_FLOOR_STEP == 0:
		granted = _restock_rpg_consumables()
	var granted_total := 0
	for granted_entry in granted:
		granted_total += int((granted_entry as Dictionary).get("quantity", 0))
	result["consumables_granted"] = granted
	result["consumables_granted_total"] = granted_total
	# Задания гильдии: победа засчитывает `win_battles` и достигнутый этаж
	# (floor_number уже новый номер этажа после победы); поражение прогресс не
	# меняет. Награды выдаются отдельно (`claim_mission`/`claim_completed_missions`).
	if victory:
		result["missions"] = _apply_mission_event({"type": "battle_victory", "floor": floor_number})
	else:
		result["missions"] = _mission_noop_result("battle_defeat")
	# Одиночный старт: победа на рубеже сольных этажей открывает гильдию.
	result["guild_unlocked_now"] = guild_locked_before and not is_guild_locked()
	result["solo_floor_limit"] = get_solo_floor_limit()
	return result

# Выдаёт по 1 «Настою восстановления» героям с валидным `hero.rpg` (непустой
# словарь) без лечебных расходников в `inventory`. Пропускаются: герои без
# непустого `id`, без `rpg`/с пустым `rpg`/с не-массивом `inventory`, герои с
# любым лечебным расходником (`RpgProfileModel.is_healing_consumable`: предмет
# каталога `potion` + тег `consumable` + непустой `heal_dice`), герои с полным
# инвентарём (`MAX_INVENTORY_ITEMS`). Отсутствующий `inventory` создаётся как `[]`.
# Возвращает список выданных записей `{hero_id, hero_name, item_id, item_name,
# quantity}` (пустой, если каталоги недоступны или предмет каталога невалиден).
func _restock_rpg_consumables() -> Array:
	var granted: Array = []
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		return granted
	var items_index := {}
	var raw_items: Variant = catalogs.get("items", [])
	if typeof(raw_items) == TYPE_ARRAY:
		for item_entry in (raw_items as Array):
			if typeof(item_entry) == TYPE_DICTIONARY and typeof(item_entry.get("id")) == TYPE_STRING:
				items_index[String(item_entry["id"]).strip_edges()] = item_entry
	if not items_index.has(CONSUMABLE_RESTOCK_ITEM_ID):
		return granted
	var restock_item: Dictionary = items_index[CONSUMABLE_RESTOCK_ITEM_ID]
	if not _is_healing_consumable_item(restock_item):
		return granted
	var item_name := String(restock_item.get("name", CONSUMABLE_RESTOCK_ITEM_ID)).strip_edges()
	if item_name.is_empty():
		item_name = CONSUMABLE_RESTOCK_ITEM_ID
	for hero in heroes:
		var hero_id := String(hero.get("id", "")).strip_edges()
		if hero_id.is_empty():
			continue
		var raw_rpg: Variant = hero.get("rpg", null)
		if typeof(raw_rpg) != TYPE_DICTIONARY:
			continue
		var rpg: Dictionary = raw_rpg
		if rpg.is_empty():
			continue
		var raw_inventory: Variant = rpg.get("inventory", null)
		var inventory: Array = []
		if raw_inventory != null:
			if typeof(raw_inventory) != TYPE_ARRAY:
				continue
			inventory = raw_inventory
		var has_healing_consumable := false
		for entry_value in inventory:
			if typeof(entry_value) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = entry_value
			var entry_item_id := String(entry.get("item_id", "")).strip_edges()
			if entry_item_id.is_empty():
				continue
			if entry_item_id == CONSUMABLE_RESTOCK_ITEM_ID:
				has_healing_consumable = true
				break
			if items_index.has(entry_item_id) and _is_healing_consumable_item(items_index[entry_item_id]):
				has_healing_consumable = true
				break
		if has_healing_consumable:
			continue
		if inventory.size() >= RpgProfileModel.MAX_INVENTORY_ITEMS:
			continue
		inventory.append({"item_id": CONSUMABLE_RESTOCK_ITEM_ID, "quantity": 1})
		rpg["inventory"] = inventory
		granted.append({
			"hero_id": hero_id,
			"hero_name": String(hero.get("name", "Герой")),
			"item_id": CONSUMABLE_RESTOCK_ITEM_ID,
			"item_name": item_name,
			"quantity": 1
		})
	return granted

func _is_healing_consumable_item(item: Dictionary) -> bool:
	return _rpg_model.is_healing_consumable(item)

# Покупка лечебного расходника за золото (TD-44, срез 9): цена — `value_gp`
# предмета каталога `items` (положительное целое), предмет добавляется в
# `hero.rpg.inventory` (стек до `MAX_ITEM_QUANTITY`, не более
# `MAX_INVENTORY_ITEMS` уникальных позиций). Возвращает результат
# `{ok, reason, hero_id, hero_name, item_id, item_name, quantity, unit_price,
# total_cost, gold, quantity_after}`; при отказе золото и инвентарь не меняются.
# Причины отказа: invalid_quantity (не целое 1..MAX_ITEM_QUANTITY),
# hero_not_found, hero_without_rpg, invalid_inventory (инвентарь не проходит
# валидацию RpgProfileModel: не-массив, > MAX_INVENTORY_ITEMS, не-объект, лишние
# поля, пустой/нестроковый/неизвестный/нелечебный item_id, дубли, количество не
# целое 1..MAX_ITEM_QUANTITY), catalogs_unavailable, item_not_found,
# item_not_purchasable (не лечебный расходник или цена не целое 1..int32),
# total_cost_limit (стоимость unit_price * quantity > int32), not_enough_gold,
# quantity_limit (стек превысит MAX_ITEM_QUANTITY), inventory_full (8 позиций).
# Отсутствующий inventory создаётся; hero_id и item_id нормализуются trim.
# Инвентарь проверяется целиком до мутации, чтобы после покупки профиль
# оставался валидным для SaveManager/RpgProfileModel.
func buy_item(hero_id: String, item_id: String = CONSUMABLE_RESTOCK_ITEM_ID, quantity: Variant = 1) -> Dictionary:
	var normalized_hero_id := hero_id.strip_edges()
	var normalized_item_id := item_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"hero_id": normalized_hero_id,
		"hero_name": "",
		"item_id": normalized_item_id,
		"item_name": "",
		"quantity": 0,
		"unit_price": 0,
		"total_cost": 0,
		"gold": gold,
		"quantity_after": 0
	}
	if not _is_positive_int(quantity) or int(quantity) > RpgProfileModel.MAX_ITEM_QUANTITY:
		result["reason"] = "invalid_quantity"
		return result
	var buy_quantity := int(quantity)
	result["quantity"] = buy_quantity
	var hero: Dictionary = _find_hero(normalized_hero_id)
	if hero.is_empty():
		result["reason"] = "hero_not_found"
		return result
	result["hero_name"] = String(hero.get("name", "Герой"))
	var raw_rpg: Variant = hero.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY or (raw_rpg as Dictionary).is_empty():
		result["reason"] = "hero_without_rpg"
		return result
	var rpg: Dictionary = raw_rpg
	var raw_inventory: Variant = rpg.get("inventory", null)
	var inventory: Array = []
	if raw_inventory != null:
		if typeof(raw_inventory) != TYPE_ARRAY:
			result["reason"] = "invalid_inventory"
			return result
		inventory = raw_inventory
	if inventory.size() > RpgProfileModel.MAX_INVENTORY_ITEMS:
		result["reason"] = "invalid_inventory"
		return result
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		result["reason"] = "catalogs_unavailable"
		return result
	var items_index := _items_index_from_catalogs(catalogs)
	var item_info := _resolve_healing_item(normalized_item_id, items_index)
	result["item_name"] = String(item_info.get("item_name", ""))
	if not bool(item_info.get("ok", false)):
		if String(item_info.get("reason", "")) == "item_not_found":
			result["reason"] = "item_not_found"
		else:
			result["reason"] = "item_not_purchasable"
		return result
	var item_entry: Dictionary = item_info["item_entry"]
	var raw_price: Variant = item_entry.get("value_gp", null)
	if not _is_positive_int(raw_price):
		result["reason"] = "item_not_purchasable"
		return result
	var unit_price := int(raw_price)
	if unit_price > 2147483647:
		result["reason"] = "item_not_purchasable"
		return result
	var total_cost := unit_price * buy_quantity
	if total_cost > 2147483647:
		result["reason"] = "total_cost_limit"
		return result
	result["unit_price"] = unit_price
	result["total_cost"] = total_cost
	var inventory_info := _validate_healing_inventory(inventory, items_index, normalized_item_id)
	if not bool(inventory_info.get("valid", false)):
		result["reason"] = "invalid_inventory"
		return result
	var stack_index := int(inventory_info.get("stack_index", -1))
	var stack_quantity := int(inventory_info.get("stack_quantity", 0))
	if gold < total_cost:
		result["reason"] = "not_enough_gold"
		return result
	if stack_index >= 0:
		if stack_quantity + buy_quantity > RpgProfileModel.MAX_ITEM_QUANTITY:
			result["reason"] = "quantity_limit"
			return result
	elif inventory.size() >= RpgProfileModel.MAX_INVENTORY_ITEMS:
		result["reason"] = "inventory_full"
		return result
	# Изменения применяются только после успешной проверки всех условий.
	gold -= total_cost
	if stack_index >= 0:
		var stack_entry: Dictionary = inventory[stack_index]
		stack_entry["quantity"] = stack_quantity + buy_quantity
		inventory[stack_index] = stack_entry
		result["quantity_after"] = stack_quantity + buy_quantity
	else:
		inventory.append({"item_id": normalized_item_id, "quantity": buy_quantity})
		result["quantity_after"] = buy_quantity
	rpg["inventory"] = inventory
	result["ok"] = true
	result["gold"] = gold
	return result

# Продажа лечебного расходника из инвентаря героя (TD-44, срез 10): цена продажи —
# половина `value_gp` предмета (целочисленное деление, минимум 1), золото
# увеличивается, стек уменьшается или удаляется. Результат
# `{ok, reason, hero_id, hero_name, item_id, item_name, quantity, unit_price,
# total_gold, gold, quantity_after}`; при отказе золото и инвентарь не меняются.
# Причины: invalid_quantity, hero_not_found, hero_without_rpg, invalid_inventory,
# catalogs_unavailable, item_not_found, item_not_allowed (не лечебный расходник
# или некорректная цена), not_enough_item, gold_limit (переполнение запаса золота).
func sell_item(hero_id: String, item_id: String = CONSUMABLE_RESTOCK_ITEM_ID, quantity: Variant = 1) -> Dictionary:
	var normalized_hero_id := hero_id.strip_edges()
	var normalized_item_id := item_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"hero_id": normalized_hero_id,
		"hero_name": "",
		"item_id": normalized_item_id,
		"item_name": "",
		"quantity": 0,
		"unit_price": 0,
		"total_gold": 0,
		"gold": gold,
		"quantity_after": 0
	}
	if not _is_positive_int(quantity) or int(quantity) > RpgProfileModel.MAX_ITEM_QUANTITY:
		result["reason"] = "invalid_quantity"
		return result
	var sell_quantity := int(quantity)
	result["quantity"] = sell_quantity
	var hero: Dictionary = _find_hero(normalized_hero_id)
	if hero.is_empty():
		result["reason"] = "hero_not_found"
		return result
	result["hero_name"] = String(hero.get("name", "Герой"))
	var raw_rpg: Variant = hero.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY or (raw_rpg as Dictionary).is_empty():
		result["reason"] = "hero_without_rpg"
		return result
	var rpg: Dictionary = raw_rpg
	var raw_inventory: Variant = rpg.get("inventory", null)
	var inventory: Array = []
	if raw_inventory != null:
		if typeof(raw_inventory) != TYPE_ARRAY:
			result["reason"] = "invalid_inventory"
			return result
		inventory = raw_inventory
	if inventory.size() > RpgProfileModel.MAX_INVENTORY_ITEMS:
		result["reason"] = "invalid_inventory"
		return result
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		result["reason"] = "catalogs_unavailable"
		return result
	var items_index := _items_index_from_catalogs(catalogs)
	var item_info := _resolve_healing_item(normalized_item_id, items_index)
	result["item_name"] = String(item_info.get("item_name", ""))
	if not bool(item_info.get("ok", false)):
		result["reason"] = String(item_info.get("reason", "item_not_found"))
		return result
	var item_entry: Dictionary = item_info["item_entry"]
	var raw_price: Variant = item_entry.get("value_gp", null)
	if not _is_positive_int(raw_price) or int(raw_price) > 2147483647:
		result["reason"] = "item_not_allowed"
		return result
	var sell_price := maxi(1, int(floor(float(raw_price) / 2.0)))
	var total_gold := sell_price * sell_quantity
	if total_gold > 2147483647 or gold > 2147483647 - total_gold:
		result["reason"] = "gold_limit"
		return result
	var inventory_info := _validate_healing_inventory(inventory, items_index, normalized_item_id)
	if not bool(inventory_info.get("valid", false)):
		result["reason"] = "invalid_inventory"
		return result
	var stack_index := int(inventory_info.get("stack_index", -1))
	var stack_quantity := int(inventory_info.get("stack_quantity", 0))
	if stack_index < 0 or stack_quantity < sell_quantity:
		result["reason"] = "not_enough_item"
		return result
	result["unit_price"] = sell_price
	result["total_gold"] = total_gold
	# Изменения применяются только после всех проверок.
	var remaining := stack_quantity - sell_quantity
	if remaining <= 0:
		inventory.remove_at(stack_index)
	else:
		var stack_entry: Dictionary = inventory[stack_index]
		stack_entry["quantity"] = remaining
		inventory[stack_index] = stack_entry
	rpg["inventory"] = inventory
	gold += total_gold
	result["ok"] = true
	result["gold"] = gold
	result["quantity_after"] = maxi(0, remaining)
	return result

# Передача лечебного расходника от одного героя другому (TD-44, срез 10):
# инвентарь источника и получателя проверяются целиком до мутации; стек
# получателя ограничен `MAX_ITEM_QUANTITY`, число позиций — `MAX_INVENTORY_ITEMS`
# (отсутствующий `inventory` получателя создаётся). Результат
# `{ok, reason, from_hero_id, from_hero_name, to_hero_id, to_hero_name, item_id,
# item_name, quantity, from_quantity_after, to_quantity_after}`; при отказе оба
# инвентаря не меняются. Причины: invalid_quantity, hero_not_found,
# target_hero_not_found, same_hero, hero_without_rpg, target_hero_without_rpg,
# invalid_inventory, target_invalid_inventory, catalogs_unavailable,
# item_not_found, item_not_allowed, not_enough_item, target_quantity_limit,
# target_inventory_full.
func transfer_item(from_hero_id: String, to_hero_id: String, item_id: String = CONSUMABLE_RESTOCK_ITEM_ID, quantity: Variant = 1) -> Dictionary:
	var from_id := from_hero_id.strip_edges()
	var to_id := to_hero_id.strip_edges()
	var normalized_item_id := item_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"from_hero_id": from_id,
		"from_hero_name": "",
		"to_hero_id": to_id,
		"to_hero_name": "",
		"item_id": normalized_item_id,
		"item_name": "",
		"quantity": 0,
		"from_quantity_after": 0,
		"to_quantity_after": 0
	}
	if not _is_positive_int(quantity) or int(quantity) > RpgProfileModel.MAX_ITEM_QUANTITY:
		result["reason"] = "invalid_quantity"
		return result
	var transfer_quantity := int(quantity)
	result["quantity"] = transfer_quantity
	var from_hero: Dictionary = _find_hero(from_id)
	if from_hero.is_empty():
		result["reason"] = "hero_not_found"
		return result
	result["from_hero_name"] = String(from_hero.get("name", "Герой"))
	var to_hero: Dictionary = _find_hero(to_id)
	if to_hero.is_empty():
		result["reason"] = "target_hero_not_found"
		return result
	result["to_hero_name"] = String(to_hero.get("name", "Герой"))
	if from_id == to_id:
		result["reason"] = "same_hero"
		return result
	var raw_from_rpg: Variant = from_hero.get("rpg", null)
	if typeof(raw_from_rpg) != TYPE_DICTIONARY or (raw_from_rpg as Dictionary).is_empty():
		result["reason"] = "hero_without_rpg"
		return result
	var from_rpg: Dictionary = raw_from_rpg
	var raw_from_inventory: Variant = from_rpg.get("inventory", null)
	var from_inventory: Array = []
	if raw_from_inventory != null:
		if typeof(raw_from_inventory) != TYPE_ARRAY:
			result["reason"] = "invalid_inventory"
			return result
		from_inventory = raw_from_inventory
	if from_inventory.size() > RpgProfileModel.MAX_INVENTORY_ITEMS:
		result["reason"] = "invalid_inventory"
		return result
	var raw_to_rpg: Variant = to_hero.get("rpg", null)
	if typeof(raw_to_rpg) != TYPE_DICTIONARY or (raw_to_rpg as Dictionary).is_empty():
		result["reason"] = "target_hero_without_rpg"
		return result
	var to_rpg: Dictionary = raw_to_rpg
	var raw_to_inventory: Variant = to_rpg.get("inventory", null)
	var to_inventory: Array = []
	if raw_to_inventory != null:
		if typeof(raw_to_inventory) != TYPE_ARRAY:
			result["reason"] = "target_invalid_inventory"
			return result
		to_inventory = raw_to_inventory
	if to_inventory.size() > RpgProfileModel.MAX_INVENTORY_ITEMS:
		result["reason"] = "target_invalid_inventory"
		return result
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		result["reason"] = "catalogs_unavailable"
		return result
	var items_index := _items_index_from_catalogs(catalogs)
	var item_info := _resolve_healing_item(normalized_item_id, items_index)
	result["item_name"] = String(item_info.get("item_name", ""))
	if not bool(item_info.get("ok", false)):
		result["reason"] = String(item_info.get("reason", "item_not_found"))
		return result
	var from_info := _validate_healing_inventory(from_inventory, items_index, normalized_item_id)
	if not bool(from_info.get("valid", false)):
		result["reason"] = "invalid_inventory"
		return result
	var from_index := int(from_info.get("stack_index", -1))
	var from_quantity := int(from_info.get("stack_quantity", 0))
	if from_index < 0 or from_quantity < transfer_quantity:
		result["reason"] = "not_enough_item"
		return result
	var to_info := _validate_healing_inventory(to_inventory, items_index, normalized_item_id)
	if not bool(to_info.get("valid", false)):
		result["reason"] = "target_invalid_inventory"
		return result
	var to_index := int(to_info.get("stack_index", -1))
	var to_quantity := int(to_info.get("stack_quantity", 0))
	if to_index >= 0:
		if to_quantity + transfer_quantity > RpgProfileModel.MAX_ITEM_QUANTITY:
			result["reason"] = "target_quantity_limit"
			return result
	elif to_inventory.size() >= RpgProfileModel.MAX_INVENTORY_ITEMS:
		result["reason"] = "target_inventory_full"
		return result
	# Изменения применяются только после всех проверок.
	var from_remaining := from_quantity - transfer_quantity
	if from_remaining <= 0:
		from_inventory.remove_at(from_index)
	else:
		var from_entry: Dictionary = from_inventory[from_index]
		from_entry["quantity"] = from_remaining
		from_inventory[from_index] = from_entry
	from_rpg["inventory"] = from_inventory
	var to_after := 0
	if to_index >= 0:
		to_after = to_quantity + transfer_quantity
		var to_entry: Dictionary = to_inventory[to_index]
		to_entry["quantity"] = to_after
		to_inventory[to_index] = to_entry
	else:
		to_after = transfer_quantity
		to_inventory.append({"item_id": normalized_item_id, "quantity": transfer_quantity})
	to_rpg["inventory"] = to_inventory
	result["ok"] = true
	result["from_quantity_after"] = maxi(0, from_remaining)
	result["to_quantity_after"] = to_after
	return result

# Выдача лечебного расходника без оплаты (TD-44, срез 10): API для будущих
# наград/событий (в UI не выведена). Золото не меняется; те же проверки
# инвентаря, что у покупки/передачи. Результат
# `{ok, reason, hero_id, hero_name, item_id, item_name, quantity, quantity_after}`.
# Причины: invalid_quantity, hero_not_found, hero_without_rpg, invalid_inventory,
# catalogs_unavailable, item_not_found, item_not_allowed, quantity_limit,
# inventory_full.
func grant_item(hero_id: String, item_id: String = CONSUMABLE_RESTOCK_ITEM_ID, quantity: Variant = 1) -> Dictionary:
	var normalized_hero_id := hero_id.strip_edges()
	var normalized_item_id := item_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"hero_id": normalized_hero_id,
		"hero_name": "",
		"item_id": normalized_item_id,
		"item_name": "",
		"quantity": 0,
		"quantity_after": 0
	}
	if not _is_positive_int(quantity) or int(quantity) > RpgProfileModel.MAX_ITEM_QUANTITY:
		result["reason"] = "invalid_quantity"
		return result
	var grant_quantity := int(quantity)
	result["quantity"] = grant_quantity
	var hero: Dictionary = _find_hero(normalized_hero_id)
	if hero.is_empty():
		result["reason"] = "hero_not_found"
		return result
	result["hero_name"] = String(hero.get("name", "Герой"))
	var raw_rpg: Variant = hero.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY or (raw_rpg as Dictionary).is_empty():
		result["reason"] = "hero_without_rpg"
		return result
	var rpg: Dictionary = raw_rpg
	var raw_inventory: Variant = rpg.get("inventory", null)
	var inventory: Array = []
	if raw_inventory != null:
		if typeof(raw_inventory) != TYPE_ARRAY:
			result["reason"] = "invalid_inventory"
			return result
		inventory = raw_inventory
	if inventory.size() > RpgProfileModel.MAX_INVENTORY_ITEMS:
		result["reason"] = "invalid_inventory"
		return result
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		result["reason"] = "catalogs_unavailable"
		return result
	var items_index := _items_index_from_catalogs(catalogs)
	var item_info := _resolve_healing_item(normalized_item_id, items_index)
	result["item_name"] = String(item_info.get("item_name", ""))
	if not bool(item_info.get("ok", false)):
		result["reason"] = String(item_info.get("reason", "item_not_found"))
		return result
	var inventory_info := _validate_healing_inventory(inventory, items_index, normalized_item_id)
	if not bool(inventory_info.get("valid", false)):
		result["reason"] = "invalid_inventory"
		return result
	var stack_index := int(inventory_info.get("stack_index", -1))
	var stack_quantity := int(inventory_info.get("stack_quantity", 0))
	if stack_index >= 0:
		if stack_quantity + grant_quantity > RpgProfileModel.MAX_ITEM_QUANTITY:
			result["reason"] = "quantity_limit"
			return result
	elif inventory.size() >= RpgProfileModel.MAX_INVENTORY_ITEMS:
		result["reason"] = "inventory_full"
		return result
	# Изменения применяются только после всех проверок.
	if stack_index >= 0:
		var stack_entry: Dictionary = inventory[stack_index]
		stack_entry["quantity"] = stack_quantity + grant_quantity
		inventory[stack_index] = stack_entry
		result["quantity_after"] = stack_quantity + grant_quantity
	else:
		inventory.append({"item_id": normalized_item_id, "quantity": grant_quantity})
		result["quantity_after"] = grant_quantity
	rpg["inventory"] = inventory
	result["ok"] = true
	return result

# Индекс предметов каталога `items` по нормализованному id (первая валидная
# запись; не-словарные и пустые id пропускаются).
# Индекс предметов каталога `items` по нормализованному id: последняя валидная
# запись (как в RpgProfileModel.validate и остальных индексах сессии; дубли id
# в штатных каталогах отклоняются RpgCatalogLoader). Пустые/нестроковые id
# пропускаются.
func _items_index_from_catalogs(catalogs: Dictionary) -> Dictionary:
	var items_index := {}
	var raw_items: Variant = catalogs.get("items", [])
	if typeof(raw_items) != TYPE_ARRAY:
		return items_index
	for raw_item in (raw_items as Array):
		if typeof(raw_item) != TYPE_DICTIONARY:
			continue
		var raw_id: Variant = raw_item.get("id", null)
		if typeof(raw_id) != TYPE_STRING:
			continue
		var id_key := String(raw_id).strip_edges()
		if not id_key.is_empty():
			items_index[id_key] = raw_item
	return items_index

# Проверка предмета каталога для операций с инвентарём (sell/transfer/grant):
# известный лечебный расходник. Возвращает `{ok, reason, item_name, item_entry}`
# с причинами item_not_found / item_not_allowed.
func _resolve_healing_item(normalized_item_id: String, items_index: Dictionary) -> Dictionary:
	if not items_index.has(normalized_item_id):
		return {"ok": false, "reason": "item_not_found", "item_name": "", "item_entry": {}}
	var item_entry: Dictionary = items_index[normalized_item_id]
	var item_name := String(item_entry.get("name", normalized_item_id)).strip_edges()
	if item_name.is_empty():
		item_name = normalized_item_id
	if not _is_healing_consumable_item(item_entry):
		return {"ok": false, "reason": "item_not_allowed", "item_name": item_name, "item_entry": item_entry}
	return {"ok": true, "reason": "", "item_name": item_name, "item_entry": item_entry}

# Полная валидация инвентаря (те же правила, что RpgProfileModel.validate):
# не более MAX_INVENTORY_ITEMS записей; все записи — объекты строго с
# item_id/quantity, уникальные, известные лечебные расходники, количество целое
# 1..MAX_ITEM_QUANTITY. Возвращает `{valid, stack_index, stack_quantity}` для
# стека запрошенного item_id (`stack_index = -1`, если стека нет).
func _validate_healing_inventory(inventory: Array, items_index: Dictionary, item_id: String) -> Dictionary:
	var info := {"valid": false, "stack_index": -1, "stack_quantity": 0}
	if inventory.size() > RpgProfileModel.MAX_INVENTORY_ITEMS:
		return info
	var seen_inventory_ids := {}
	for index in range(inventory.size()):
		var entry_value: Variant = inventory[index]
		if typeof(entry_value) != TYPE_DICTIONARY:
			return info
		var entry: Dictionary = entry_value
		for key in entry.keys():
			var key_text := str(key)
			if key_text != "item_id" and key_text != "quantity":
				return info
		if not entry.has("item_id") or not entry.has("quantity"):
			return info
		var raw_entry_item_id: Variant = entry["item_id"]
		if typeof(raw_entry_item_id) != TYPE_STRING:
			return info
		var entry_item_id := String(raw_entry_item_id).strip_edges()
		if entry_item_id.is_empty() or seen_inventory_ids.has(entry_item_id):
			return info
		if not items_index.has(entry_item_id) or not _is_healing_consumable_item(items_index[entry_item_id]):
			return info
		var entry_quantity_raw: Variant = entry["quantity"]
		if not _is_positive_int(entry_quantity_raw) or int(entry_quantity_raw) > RpgProfileModel.MAX_ITEM_QUANTITY:
			return info
		seen_inventory_ids[entry_item_id] = true
		if entry_item_id == item_id:
			info["stack_index"] = index
			info["stack_quantity"] = int(entry_quantity_raw)
	info["valid"] = true
	return info

# Decrements hero.rpg.inventory quantities according to battle usage:
# usage = {hero_id: {item_id: used_count}}. Unknown heroes, items missing from
# the hero's inventory and invalid counts are ignored; zero quantities remove
# the inventory entry; overspend is clamped to the available amount. Intended to
# be called once per battle (repeat calls with the same usage consume again).
# Returns the list of actually consumed records
# {hero_id, hero_name, item_id, item_name, quantity}.
func _apply_rpg_consumable_usage(usage: Dictionary) -> Array:
	var spent: Array = []
	if usage.is_empty():
		return spent
	var items_index := {}
	var catalogs := _get_rpg_catalogs()
	if not catalogs.is_empty():
		var raw_items: Variant = catalogs.get("items", [])
		if typeof(raw_items) == TYPE_ARRAY:
			for item_entry in (raw_items as Array):
				if typeof(item_entry) == TYPE_DICTIONARY and typeof(item_entry.get("id")) == TYPE_STRING:
					items_index[String(item_entry["id"]).strip_edges()] = item_entry
	for hero_id_key in usage.keys():
		var hero_id := String(hero_id_key).strip_edges()
		var raw_items_used: Variant = usage[hero_id_key]
		if hero_id.is_empty() or typeof(raw_items_used) != TYPE_DICTIONARY:
			continue
		var hero: Dictionary = {}
		for candidate in heroes:
			if String(candidate.get("id", "")).strip_edges() == hero_id:
				hero = candidate
				break
		if hero.is_empty():
			continue
		var raw_rpg: Variant = hero.get("rpg", null)
		if typeof(raw_rpg) != TYPE_DICTIONARY:
			continue
		var rpg: Dictionary = raw_rpg
		var raw_inventory: Variant = rpg.get("inventory", null)
		if typeof(raw_inventory) != TYPE_ARRAY:
			continue
		var inventory: Array = raw_inventory
		var hero_name := String(hero.get("name", "Герой"))
		for item_id_key in (raw_items_used as Dictionary).keys():
			var item_id := String(item_id_key).strip_edges()
			var used_value: Variant = (raw_items_used as Dictionary)[item_id_key]
			if item_id.is_empty() or not _is_positive_int(used_value):
				continue
			var used := int(used_value)
			for index in range(inventory.size() - 1, -1, -1):
				var entry_value: Variant = inventory[index]
				if typeof(entry_value) != TYPE_DICTIONARY:
					continue
				var entry: Dictionary = entry_value
				if String(entry.get("item_id", "")).strip_edges() != item_id:
					continue
				var available := int(entry.get("quantity", 0))
				if available <= 0:
					inventory.remove_at(index)
					continue
				var actual := mini(available, used)
				var remaining := available - actual
				if remaining <= 0:
					inventory.remove_at(index)
				else:
					entry["quantity"] = remaining
					inventory[index] = entry
				var item_name := item_id
				if items_index.has(item_id):
					var catalog_name := String((items_index[item_id] as Dictionary).get("name", "")).strip_edges()
					if not catalog_name.is_empty():
						item_name = catalog_name
				spent.append({
					"hero_id": hero_id,
					"hero_name": hero_name,
					"item_id": item_id,
					"item_name": item_name,
					"quantity": actual
				})
				break
		rpg["inventory"] = inventory
		hero["rpg"] = rpg
	return spent

func _is_positive_int(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return value > 0
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= 1.0 and number <= 2147483647.0
	return false

func suggest_party_initiatives(options: Array[Dictionary]) -> Array[Dictionary]:
	var suggestions: Array[Dictionary] = []
	for hero in heroes:
		var initiative: Dictionary = character_initiative_service.choose_initiative(hero, options)
		suggestions.append({
			"hero_id": String(hero.get("id", "")),
			"name": String(hero.get("name", "")),
			"initiative": initiative
		})
	return suggestions

# Запускает `cycles` дней гильдии и после успешной симуляции проводит навыковые
# проверки разведки (герои, выбравшие `explore`, бросают Выживание против DC 12;
# успех приносит золото). Проверки детерминированы (seed от игрового времени,
# героя и навыка), не зависят от `rpg_abilities_enabled` боя; способность
# «Заклятый враг» (`ability_favored_enemy`) даёт +2 к проверке Выживания.
# В отчёт добавляются `skill_checks` (список проверок) и `exploration_gold`
# (суммарное начисленное золото); при недоступных каталогах проверки безопасно
# пропускаются (`skill_checks: []`, `exploration_gold: 0`).
func simulate_guild_cycle(cycles: int = 1) -> Dictionary:
	_ensure_guild_activities()
	var report: Dictionary = guild_simulation_service.simulate(heroes, guild_activities, cycles, guild_time)
	if bool(report.get("ok", false)):
		guild_time = int(report.get("game_time", guild_time))
		_resolve_guild_skill_checks(report)
		var explore_successes := 0
		var raw_checks: Variant = report.get("skill_checks", [])
		if typeof(raw_checks) == TYPE_ARRAY:
			for check in (raw_checks as Array):
				if typeof(check) == TYPE_DICTIONARY and bool((check as Dictionary).get("success", false)):
					explore_successes += 1
		report["missions"] = _apply_mission_event({
			"type": "guild_day",
			"days": int(cycles),
			"explore_successes": explore_successes
		})
		# Обыватели и ремесленники: дневная выработка работающих жителей.
		_simulate_civilian_work(report, int(cycles))
	return report

func _resolve_guild_skill_checks(report: Dictionary) -> void:
	report["skill_checks"] = []
	report["exploration_gold"] = 0
	var raw_events: Variant = report.get("events", [])
	if typeof(raw_events) != TYPE_ARRAY:
		return
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		return
	var checks: Array = []
	var total_gold := 0
	for event_value in (raw_events as Array):
		if typeof(event_value) != TYPE_DICTIONARY:
			continue
		var event: Dictionary = event_value
		if String(event.get("type", "")) != "explore":
			continue
		var hero_id := String(event.get("hero_id", "")).strip_edges()
		var hero: Dictionary = _find_hero(hero_id)
		if hero.is_empty():
			continue
		# Штатный GuildSimulationService всегда пишет game_time события (день
		# цикла); при его отсутствии берём guild_time — для одного цикла это
		# совпадает с днём события, для нескольких — последний день.
		var check_game_time := int(event.get("game_time", guild_time))
		var check: Dictionary = rpg_skill_check_service.explore_check(hero, catalogs, check_game_time)
		if not bool(check.get("ok", false)):
			continue
		check["hero_id"] = hero_id
		check["hero_name"] = String(hero.get("name", "Герой"))
		check["cycle"] = int(event.get("cycle", 0))
		check["game_time"] = check_game_time
		total_gold += maxi(0, int(check.get("reward_gold", 0)))
		checks.append(check)
	var gold_before := gold
	if total_gold > 0:
		gold = mini(2147483647, gold + total_gold)
	report["skill_checks"] = checks
	# Фактический прирост золота (с учётом clamp по int32); в записях проверок
	# reward_gold остаётся номинальной наградой (EXPLORE_GOLD_REWARD).
	report["exploration_gold"] = gold - gold_before

func get_guild_activities() -> Array[Dictionary]:
	_ensure_guild_activities()
	return guild_activities

# Applies one commander influence action (praise/reprimand/rest) to a selected hero through
# CharacterLifeService. The hero profile is mutated only when the event was validated and
# applied; guild_time is recorded as the event's game_time for memories/goals.
func apply_commander_action(hero_id: String, action: String) -> Dictionary:
	var event_type := String(COMMANDER_ACTION_EVENTS.get(action, ""))
	var target_id := hero_id.strip_edges()
	var base := {
		"ok": false,
		"reason": "",
		"action": action,
		"event_type": event_type,
		"hero_id": target_id,
		"hero_name": "",
		"state_changes": {},
		"memory_added": false,
		"goals_progressed": [],
		"goals_completed": []
	}
	if event_type.is_empty():
		base["reason"] = "unknown_action"
		return base
	var hero: Dictionary = _find_hero(target_id)
	if hero.is_empty():
		base["reason"] = "hero_not_found"
		return base
	base["hero_name"] = String(hero.get("name", ""))
	var result: Dictionary = character_life_service.apply_event(hero, {"type": event_type, "game_time": guild_time})
	if not bool(result.get("applied", false)):
		base["reason"] = String(result.get("reason", "not_applied"))
		return base
	var state_changes: Variant = result.get("state_changes", {})
	var goals_progressed: Variant = result.get("goals_progressed", [])
	var goals_completed: Variant = result.get("goals_completed", [])
	var memory_added := bool(result.get("memory_added", false))
	var changed_state := typeof(state_changes) == TYPE_DICTIONARY and not (state_changes as Dictionary).is_empty()
	var progressed_goal := typeof(goals_progressed) == TYPE_ARRAY and not (goals_progressed as Array).is_empty()
	var completed_goal := typeof(goals_completed) == TYPE_ARRAY and not (goals_completed as Array).is_empty()
	if not changed_state and not progressed_goal and not completed_goal and not memory_added:
		base["reason"] = "no_effect"
		return base
	base["ok"] = true
	base["reason"] = ""
	base["state_changes"] = state_changes
	base["memory_added"] = memory_added
	base["goals_progressed"] = goals_progressed
	base["goals_completed"] = goals_completed
	return base

# Контент призыва (баннеры + шаблоны героев), загружается лениво и кэшируется.
# При ошибке возвращает пустой словарь; текст ошибки — в _gacha_content_error.
# Наружу отдаётся глубокая копия, чтобы вызов не мог испортить кэш сессии.
func get_gacha_content() -> Dictionary:
	return _get_gacha_content().duplicate(true)

func _get_gacha_content() -> Dictionary:
	if _gacha_content_attempted:
		return _gacha_content
	var loaded: Variant = gacha_content_loader.load_content()
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		_gacha_content = loaded
		_gacha_content_attempted = true
		_gacha_content_error = ""
	else:
		_gacha_content = {}
		var loader_error := String(gacha_content_loader.last_error).strip_edges()
		if loader_error.is_empty():
			loader_error = "каталог призыва недоступен"
		_gacha_content_error = loader_error
		push_warning("Gacha content unavailable: %s" % _gacha_content_error)
	return _gacha_content

# Призыв героев (Gacha / Summon), вертикальный срез:
# - `multi=false` — одиночный призыв (`cost_gold`), `multi=true` — пакетный
#   (`multi_pull_count` героев за `multi_pull_cost_gold`);
# - золото списывается только при успехе; при отказе состояние не меняется;
# - новый герой добавляется в отряд, если в нём меньше 5 героев, иначе в
#   резерв (до `SaveManager.MAX_RESERVE_SIZE`); при нехватке мест призыв
#   отклоняется целиком (`roster_full`) до любых изменений;
# - дубликат (герой уже в отряде или резерве, включая полученного в этом же
#   пакете) приносит золото по редкости (`duplicate_gold`) и увеличивает
#   счётчик дубликатов героя;
# - `seed != 0` задаёт детерминированный розыгрыш; `seed == 0` — случайный,
#   фактический seed возвращается в результате;
# - счётчики pity обновляются и сохраняются в `gacha_state`;
# - переполнение счётчиков int32 (`pulls_since_*`, `duplicates`, золото)
#   отклоняется (`roll_failed`/`duplicate_limit`/`gold_limit`) без изменений.
# Возвращает `{ok, reason, banner_id, banner_name, multi, count, total_cost,
# gold_before, gold_after, seed, results[], new_heroes[], new_hero_count,
# duplicate_count, duplicate_gold_total, pity}`.
func summon_heroes(banner_id: String = "", multi: bool = false, seed: int = 0) -> Dictionary:
	var normalized_banner_id := banner_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"banner_id": normalized_banner_id,
		"banner_name": "",
		"multi": multi,
		"count": 0,
		"total_cost": 0,
		"gold_before": gold,
		"gold_after": gold,
		"seed": 0,
		"results": [],
		"new_heroes": [],
		"new_hero_count": 0,
		"duplicate_count": 0,
		"duplicate_gold_total": 0,
		"pity": {},
		"missions": {}
	}
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	var content := _get_gacha_content()
	if content.is_empty():
		result["reason"] = "gacha_content_unavailable"
		return result
	var banner := _find_gacha_banner(content, normalized_banner_id, "hero")
	if banner.is_empty():
		result["reason"] = REASON_BANNER_CATEGORY_MISMATCH if (not normalized_banner_id.is_empty() and _gacha_banner_exists(content, normalized_banner_id)) else "banner_not_found"
		return result
	var resolved_banner_id := String(banner.get("id", "")).strip_edges()
	result["banner_id"] = resolved_banner_id
	result["banner_name"] = String(banner.get("name", "")).strip_edges()
	var pull_count := 1
	var total_cost := 0
	if multi:
		pull_count = int(banner.get("multi_pull_count", 0))
		total_cost = int(banner.get("multi_pull_cost_gold", 0))
	else:
		total_cost = int(banner.get("cost_gold", 0))
	result["count"] = pull_count
	result["total_cost"] = total_cost
	if pull_count < 1 or total_cost < 1:
		result["reason"] = "invalid_banner"
		return result
	if gold < total_cost:
		result["reason"] = "not_enough_gold"
		return result
	var used_seed := seed
	if used_seed == 0:
		used_seed = _generate_gacha_seed()
	var roll: Dictionary = gacha_service.roll_batch(banner, gacha_state, pull_count, used_seed)
	if not bool(roll.get("ok", false)):
		result["reason"] = "roll_failed"
		return result
	result["seed"] = used_seed
	var hero_templates: Variant = content.get("heroes", {})
	if typeof(hero_templates) != TYPE_DICTIONARY:
		result["reason"] = "gacha_content_unavailable"
		return result
	var templates: Dictionary = hero_templates
	var duplicate_gold_table: Dictionary = {}
	var raw_duplicate_gold: Variant = banner.get("duplicate_gold", {})
	if typeof(raw_duplicate_gold) == TYPE_DICTIONARY:
		duplicate_gold_table = raw_duplicate_gold
	var owned := {}
	for hero in heroes:
		var hero_id_key := String(hero.get("id", "")).strip_edges()
		if not hero_id_key.is_empty():
			owned[hero_id_key] = true
	for hero in reserve:
		var hero_id_key := String(hero.get("id", "")).strip_edges()
		if not hero_id_key.is_empty():
			owned[hero_id_key] = true
	var party_slots := maxi(0, SaveManager.MAX_PARTY_SIZE - heroes.size())
	var reserve_slots := maxi(0, SaveManager.MAX_RESERVE_SIZE - reserve.size())
	var new_party_heroes: Array[Dictionary] = []
	var new_reserve_heroes: Array[Dictionary] = []
	var duplicates_map := {}
	var raw_duplicates: Variant = gacha_state.get("duplicates", null)
	if typeof(raw_duplicates) == TYPE_DICTIONARY:
		duplicates_map = (raw_duplicates as Dictionary).duplicate(true)
	var processed: Array = []
	var new_heroes: Array = []
	var duplicate_count := 0
	var duplicate_gold_total := 0
	var raw_results: Variant = roll.get("results", [])
	if typeof(raw_results) != TYPE_ARRAY:
		result["reason"] = "roll_failed"
		return result
	for index in range((raw_results as Array).size()):
		var raw_roll_entry: Variant = (raw_results as Array)[index]
		if typeof(raw_roll_entry) != TYPE_DICTIONARY:
			continue
		var roll_entry: Dictionary = raw_roll_entry
		var hero_id := String(roll_entry.get("hero_id", "")).strip_edges()
		var rarity := String(roll_entry.get("rarity", "")).strip_edges()
		if not templates.has(hero_id):
			result["reason"] = "hero_template_missing"
			return result
		var template_value: Variant = templates[hero_id]
		if typeof(template_value) != TYPE_DICTIONARY:
			result["reason"] = "hero_template_missing"
			return result
		var hero_template: Dictionary = template_value
		var hero_name := String(hero_template.get("name", hero_id)).strip_edges()
		if hero_name.is_empty():
			hero_name = hero_id
		var entry_result := {
			"slot": int(roll_entry.get("slot", index)),
			"hero_id": hero_id,
			"hero_name": hero_name,
			"rarity": rarity,
			"pity": String(roll_entry.get("pity", "")),
			"is_new": false,
			"duplicate": false,
			"duplicate_gold": 0,
			"storage": ""
		}
		if owned.has(hero_id):
			var duplicate_count_before := int(duplicates_map.get(hero_id, 0))
			if duplicate_count_before >= 2147483647:
				result["reason"] = "duplicate_limit"
				return result
			var duplicate_gold := maxi(0, int(duplicate_gold_table.get(rarity, 0)))
			duplicate_gold_total += duplicate_gold
			duplicate_count += 1
			duplicates_map[hero_id] = duplicate_count_before + 1
			entry_result["duplicate"] = true
			entry_result["duplicate_gold"] = duplicate_gold
		else:
			var storage := ""
			if party_slots > 0:
				party_slots -= 1
				storage = "party"
				new_party_heroes.append(hero_template.duplicate(true))
			elif reserve_slots > 0:
				reserve_slots -= 1
				storage = "reserve"
				new_reserve_heroes.append(hero_template.duplicate(true))
			else:
				result["reason"] = "roster_full"
				return result
			owned[hero_id] = true
			entry_result["is_new"] = true
			entry_result["storage"] = storage
			new_heroes.append({
				"hero_id": hero_id,
				"hero_name": hero_name,
				"rarity": rarity,
				"storage": storage
			})
		processed.append(entry_result)
	var gold_after := gold - total_cost + duplicate_gold_total
	if gold_after < 0 or gold_after > 2147483647:
		result["reason"] = "gold_limit"
		return result
	# Изменения применяются только после успешной проверки всего пакета.
	gold = gold_after
	for new_hero in new_party_heroes:
		heroes.append(new_hero)
	for new_hero in new_reserve_heroes:
		reserve.append(new_hero)
	var next_state := {}
	var raw_next_state: Variant = roll.get("state", null)
	if typeof(raw_next_state) == TYPE_DICTIONARY:
		next_state = (raw_next_state as Dictionary).duplicate(true)
	next_state["duplicates"] = duplicates_map
	gacha_state = gacha_service.normalize_state(next_state)
	result["ok"] = true
	result["reason"] = ""
	result["results"] = processed
	result["new_heroes"] = new_heroes
	result["new_hero_count"] = new_heroes.size()
	result["duplicate_count"] = duplicate_count
	result["duplicate_gold_total"] = duplicate_gold_total
	result["gold_after"] = gold
	result["pity"] = gacha_service.banner_pity(resolved_banner_id, gacha_state)
	# Задания гильдии: успешный призыв засчитывает цель `summon_heroes`;
	# новые герои в отряде обновляют цель `party_size` (событие состава).
	result["missions"] = _apply_mission_event({"type": "summon_result", "count": pull_count})
	if not new_party_heroes.is_empty():
		result["roster_missions"] = _apply_mission_event({"type": "roster_update", "party_size": heroes.size(), "reserve_size": reserve.size()})
	return result

# --- Состав отряда и коллекция героев (TD-45, срез 2) ----------------------
# Смена состава меняет только принадлежность героя (его словарь переносится
# между `heroes` и `reserve` без изменения данных профиля/прогресса).
# Инварианты: в отряде 1..MAX_PARTY_SIZE героев, в резерве 0..MAX_RESERVE_SIZE,
# id героев уникальны среди отряда и резерва. При отказе состояние не
# меняется; результат всегда содержит `ok`, `reason`, `action`, `hero_id`,
# `hero_name`, `from`, `to`, `party_hero_id`, `party_hero_name`, `party_index`,
# `reserve_index`, `party_size`, `reserve_size`.
# `hero_id`/`party_hero_id` нормализуются trim.

# Перевод героя из резерва в отряд (в конец отряда), если есть свободное место
# (< MAX_PARTY_SIZE). Причины отказа: invalid_hero_id, reserve_hero_not_found,
# hero_already_in_party, party_full.
func promote_reserve_hero(hero_id: String) -> Dictionary:
	var normalized_id := hero_id.strip_edges()
	var result := _roster_result(ROSTER_ACTION_PROMOTE, normalized_id)
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	if normalized_id.is_empty():
		result["reason"] = "invalid_hero_id"
		return result
	var reserve_index := _reserve_index_of(normalized_id)
	if reserve_index < 0:
		result["reason"] = "hero_already_in_party" if _party_index_of(normalized_id) >= 0 else "reserve_hero_not_found"
		return result
	if _count_id_in(reserve, normalized_id) > 1:
		result["reason"] = "duplicate_hero_id"
		return result
	if _party_index_of(normalized_id) >= 0:
		result["reason"] = "hero_already_in_party"
		return result
	if heroes.size() >= SaveManager.MAX_PARTY_SIZE:
		result["reason"] = "party_full"
		return result
	var hero: Dictionary = reserve[reserve_index]
	result["hero_name"] = _hero_display_name(hero, normalized_id)
	reserve.remove_at(reserve_index)
	heroes.append(hero)
	result["ok"] = true
	result["from"] = "reserve"
	result["to"] = "party"
	result["party_index"] = heroes.size() - 1
	result["reserve_index"] = reserve_index
	result["party_size"] = heroes.size()
	result["reserve_size"] = reserve.size()
	result["missions"] = _apply_mission_event({"type": "roster_update", "party_size": heroes.size(), "reserve_size": reserve.size()})
	return result

# Перевод героя из отряда в резерв (в конец резерва). В отряде должен остаться
# хотя бы один герой, резерв ограничен MAX_RESERVE_SIZE. Причины отказа:
# invalid_hero_id, party_hero_not_found, hero_already_in_reserve,
# party_too_small, reserve_full.
func demote_party_hero(hero_id: String) -> Dictionary:
	var normalized_id := hero_id.strip_edges()
	var result := _roster_result(ROSTER_ACTION_DEMOTE, normalized_id)
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	if normalized_id.is_empty():
		result["reason"] = "invalid_hero_id"
		return result
	var party_index := _party_index_of(normalized_id)
	if party_index < 0:
		result["reason"] = "hero_already_in_reserve" if _reserve_index_of(normalized_id) >= 0 else "party_hero_not_found"
		return result
	if _count_id_in(heroes, normalized_id) > 1:
		result["reason"] = "duplicate_hero_id"
		return result
	if _reserve_index_of(normalized_id) >= 0:
		result["reason"] = "hero_already_in_reserve"
		return result
	if heroes.size() <= 1:
		result["reason"] = "party_too_small"
		return result
	if reserve.size() >= SaveManager.MAX_RESERVE_SIZE:
		result["reason"] = "reserve_full"
		return result
	var hero: Dictionary = heroes[party_index]
	result["hero_name"] = _hero_display_name(hero, normalized_id)
	heroes.remove_at(party_index)
	reserve.append(hero)
	result["ok"] = true
	result["from"] = "party"
	result["to"] = "reserve"
	result["party_index"] = party_index
	result["reserve_index"] = reserve.size() - 1
	result["party_size"] = heroes.size()
	result["reserve_size"] = reserve.size()
	result["missions"] = _apply_mission_event({"type": "roster_update", "party_size": heroes.size(), "reserve_size": reserve.size()})
	return result

# Атомарный обмен: герой из резерва занимает место указанного героя отряда
# (тот же слот `party_index`), а герой отряда встаёт на место резервиста (тот
# же слот `reserve_index`). Размеры отряда и резерва не меняются. Причины
# отказа: invalid_hero_id, same_hero, reserve_hero_not_found,
# party_hero_not_found, hero_already_in_party, hero_already_in_reserve.
func swap_reserve_and_party(reserve_hero_id: String, party_hero_id: String) -> Dictionary:
	var normalized_reserve := reserve_hero_id.strip_edges()
	var normalized_party := party_hero_id.strip_edges()
	var result := _roster_result(ROSTER_ACTION_SWAP, normalized_reserve)
	result["party_hero_id"] = normalized_party
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	if normalized_reserve.is_empty() or normalized_party.is_empty():
		result["reason"] = "invalid_hero_id"
		return result
	if normalized_reserve == normalized_party:
		result["reason"] = "same_hero"
		return result
	var reserve_index := _reserve_index_of(normalized_reserve)
	if reserve_index < 0:
		result["reason"] = "hero_already_in_party" if _party_index_of(normalized_reserve) >= 0 else "reserve_hero_not_found"
		return result
	var party_index := _party_index_of(normalized_party)
	if party_index < 0:
		result["reason"] = "hero_already_in_reserve" if _reserve_index_of(normalized_party) >= 0 else "party_hero_not_found"
		return result
	if _count_id_in(reserve, normalized_reserve) > 1 or _count_id_in(heroes, normalized_party) > 1:
		result["reason"] = "duplicate_hero_id"
		return result
	if _party_index_of(normalized_reserve) >= 0:
		result["reason"] = "hero_already_in_party"
		return result
	if _reserve_index_of(normalized_party) >= 0:
		result["reason"] = "hero_already_in_reserve"
		return result
	var reserve_hero: Dictionary = reserve[reserve_index]
	var party_hero: Dictionary = heroes[party_index]
	result["hero_name"] = _hero_display_name(reserve_hero, normalized_reserve)
	result["party_hero_name"] = _hero_display_name(party_hero, normalized_party)
	heroes[party_index] = reserve_hero
	reserve[reserve_index] = party_hero
	result["ok"] = true
	result["from"] = "reserve"
	result["to"] = "party"
	result["party_index"] = party_index
	result["reserve_index"] = reserve_index
	result["party_size"] = heroes.size()
	result["reserve_size"] = reserve.size()
	result["missions"] = _apply_mission_event({"type": "roster_update", "party_size": heroes.size(), "reserve_size": reserve.size()})
	return result

func _roster_result(action: String, hero_id: String) -> Dictionary:
	return {
		"ok": false,
		"reason": "",
		"action": action,
		"hero_id": hero_id,
		"hero_name": "",
		"from": "",
		"to": "",
		"party_hero_id": "",
		"party_hero_name": "",
		"party_index": -1,
		"reserve_index": -1,
		"party_size": heroes.size(),
		"reserve_size": reserve.size()
	}

func _party_index_of(hero_id: String) -> int:
	for index in range(heroes.size()):
		if _trimmed_string(heroes[index].get("id", "")) == hero_id:
			return index
	return -1

func _reserve_index_of(hero_id: String) -> int:
	for index in range(reserve.size()):
		if _trimmed_string(reserve[index].get("id", "")) == hero_id:
			return index
	return -1

func _count_id_in(list: Array[Dictionary], hero_id: String) -> int:
	var count := 0
	for hero in list:
		if _trimmed_string(hero.get("id", "")) == hero_id:
			count += 1
	return count

func _hero_display_name(hero: Dictionary, fallback_id: String) -> String:
	var hero_name := _trimmed_string(hero.get("name", ""))
	if hero_name.is_empty():
		hero_name = fallback_id
	if hero_name.is_empty():
		hero_name = "Герой"
	return hero_name

# Безопасное чтение строкового поля: нестроковые значения дают fallback
# (String(5) в GDScript — ошибка конструктора).
func _trimmed_string(value: Variant) -> String:
	if typeof(value) == TYPE_STRING:
		return String(value).strip_edges()
	return ""

# Представление коллекции героев для UI/тестов: сначала отряд (в порядке
# слотов), затем резерв; каждая запись — новый словарь (копия значений, не
# ссылка на данные сессии): `{hero_id, name, class, rarity, level, xp, hp,
# max_hp, attack, defense, alive, location, slot, in_party, duplicate_count}`;
# `location` — "party"/"reserve", `slot` — индекс с 0, `duplicate_count` — из
# `gacha_state.duplicates`. Некорректные/отсутствующие числовые поля
# нормализуются безопасно (неотрицательные, уровень ≥ 1, hp в 0..max_hp).
func get_collection_view() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var duplicates: Dictionary = {}
	var raw_duplicates: Variant = gacha_state.get("duplicates", {})
	if typeof(raw_duplicates) == TYPE_DICTIONARY:
		duplicates = raw_duplicates
	for index in range(heroes.size()):
		entries.append(_collection_entry(heroes[index], "party", index, duplicates))
	for index in range(reserve.size()):
		entries.append(_collection_entry(reserve[index], "reserve", index, duplicates))
	return entries

func _collection_entry(hero: Dictionary, location: String, slot: int, duplicates: Dictionary) -> Dictionary:
	var hero_id := _trimmed_string(hero.get("id", ""))
	var hero_name := _trimmed_string(hero.get("name", ""))
	if hero_name.is_empty():
		hero_name = hero_id if not hero_id.is_empty() else "Герой"
	var max_hp := _safe_non_negative_int(hero.get("max_hp", 0))
	var hp := clampi(_safe_non_negative_int(hero.get("hp", 0)), 0, max_hp)
	var alive_value: Variant = hero.get("alive", true)
	var alive := bool(alive_value) if typeof(alive_value) == TYPE_BOOL else true
	var duplicate_count := 0
	if not hero_id.is_empty() and duplicates.has(hero_id):
		var raw_count: Variant = duplicates[hero_id]
		if typeof(raw_count) == TYPE_INT:
			duplicate_count = maxi(0, int(raw_count))
		elif typeof(raw_count) == TYPE_FLOAT and is_finite(float(raw_count)):
			duplicate_count = maxi(0, int(raw_count))
	return {
		"hero_id": hero_id,
		"name": hero_name,
		"class": _trimmed_string(hero.get("class", "")),
		"rarity": _trimmed_string(hero.get("rarity", "")),
		"level": maxi(1, _safe_non_negative_int(hero.get("level", 1))),
		"xp": _safe_non_negative_int(hero.get("xp", 0)),
		"hp": hp,
		"max_hp": max_hp,
		"attack": _safe_non_negative_int(hero.get("attack", 0)),
		"defense": _safe_non_negative_int(hero.get("defense", 0)),
		"alive": alive,
		"location": location,
		"slot": maxi(0, slot),
		"in_party": location == "party",
		"duplicate_count": duplicate_count
	}

func _safe_non_negative_int(value: Variant) -> int:
	if typeof(value) == TYPE_INT:
		return maxi(0, int(value))
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		if is_finite(number):
			return maxi(0, mini(2147483647, int(number)))
	return 0

func _find_gacha_banner(content: Dictionary, banner_id: String, category: String = "") -> Dictionary:
	var raw_banners: Variant = content.get("banners", [])
	if typeof(raw_banners) != TYPE_ARRAY:
		return {}
	var banners: Array = raw_banners
	if banners.is_empty():
		return {}
	if banner_id.is_empty():
		for raw_banner in banners:
			if typeof(raw_banner) != TYPE_DICTIONARY:
				continue
			var candidate: Dictionary = raw_banner
			if category.is_empty() or _banner_category(candidate) == category:
				return candidate
		return {}
	for raw_banner in banners:
		if typeof(raw_banner) != TYPE_DICTIONARY:
			continue
		var banner: Dictionary = raw_banner
		if String(banner.get("id", "")).strip_edges() == banner_id:
			if category.is_empty() or _banner_category(banner) == category:
				return banner
			return {}
	return {}

func _generate_gacha_seed() -> int:
	var generated := int(Time.get_ticks_usec()) ^ (int(randi()) << 1)
	if generated == 0:
		generated = 1
	return generated

# Контент заданий гильдии (data/missions.json): ленивая загрузка и кэш.
# При ошибке возвращает пустой список; текст ошибки — в get_missions_error();
# неудачная загрузка не кэшируется и повторяется при следующем вызове.
# Наружу отдаётся глубокая копия, чтобы вызов не мог испортить кэш сессии.
func get_missions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for mission in _get_missions():
		result.append(mission.duplicate(true))
	return result

func get_missions_error() -> String:
	_get_missions()
	return _missions_error

func _get_missions() -> Array[Dictionary]:
	if _missions_attempted:
		return _missions
	var loaded: Variant = missions_loader.load_missions()
	if typeof(loaded) == TYPE_ARRAY and not (loaded as Array).is_empty():
		var normalized: Array[Dictionary] = []
		for raw_mission in (loaded as Array):
			if typeof(raw_mission) == TYPE_DICTIONARY:
				normalized.append((raw_mission as Dictionary).duplicate(true))
		if not normalized.is_empty():
			_missions = normalized
			_missions_attempted = true
			_missions_error = ""
			return _missions
	_missions = []
	var loader_error := String(missions_loader.last_error).strip_edges()
	if loader_error.is_empty():
		loader_error = "каталог заданий недоступен"
	_missions_error = loader_error
	push_warning("Missions content unavailable: %s" % _missions_error)
	return _missions

# Представление заданий для UI/тестов: список с прогрессом, статусом
# завершения и доступностью награды (пустой, если контент недоступен).
func get_missions_view() -> Array[Dictionary]:
	var missions := _get_missions()
	if missions.is_empty():
		return []
	return mission_service.list_missions(missions, missions_state)

func get_claimable_mission_count() -> int:
	var count := 0
	for entry in get_missions_view():
		if bool(entry.get("claimable", false)):
			count += 1
	return count

# Применяет событие к прогрессу заданий (см. MissionService.apply_event).
# Если контент недоступен — возвращает отказ `missions_unavailable` без
# изменения состояния. При успехе состояние сессии обновляется.
func _apply_mission_event(event: Dictionary) -> Dictionary:
	var missions := _get_missions()
	if missions.is_empty():
		return {
			"ok": false,
			"reason": "missions_unavailable",
			"event_type": String(event.get("type", "")),
			"changed": false,
			"progressed": [],
			"completed": []
		}
	var result: Dictionary = mission_service.apply_event(missions, missions_state, event)
	if bool(result.get("ok", false)):
		var next_state: Variant = result.get("state", null)
		if typeof(next_state) == TYPE_DICTIONARY:
			missions_state = next_state
	return result

func _mission_noop_result(event_type: String) -> Dictionary:
	return {
		"ok": true,
		"reason": "",
		"event_type": event_type,
		"changed": false,
		"progressed": [],
		"completed": []
	}

# Получение награды за одно завершённое задание: золото начисляется только
# после проверки домена и переполнения int32; при отказе состояние и золото не
# меняются. Результат `{ok, reason, mission_id, title, reward_gold, gold}`.
func claim_mission(mission_id: String) -> Dictionary:
	var normalized_id := mission_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"mission_id": normalized_id,
		"title": "",
		"reward_gold": 0,
		"gold": gold
	}
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	var missions := _get_missions()
	if missions.is_empty():
		result["reason"] = "missions_unavailable"
		return result
	var plan: Dictionary = mission_service.claim_mission(missions, missions_state, normalized_id)
	result["reason"] = String(plan.get("reason", ""))
	result["mission_id"] = String(plan.get("mission_id", normalized_id))
	result["title"] = String(plan.get("title", ""))
	result["reward_gold"] = int(plan.get("reward_gold", 0))
	if not bool(plan.get("ok", false)):
		return result
	var reward_gold := maxi(0, int(plan.get("reward_gold", 0)))
	if reward_gold > 2147483647 or gold > 2147483647 - reward_gold:
		result["reason"] = "gold_limit"
		return result
	var next_state: Variant = plan.get("state", null)
	if typeof(next_state) != TYPE_DICTIONARY:
		result["reason"] = "missions_unavailable"
		return result
	missions_state = next_state
	gold += reward_gold
	result["ok"] = true
	result["reason"] = ""
	result["gold"] = gold
	return result

# Получение наград за все завершённые задания без полученной награды (в
# порядке контента). Золото и состояние меняются только при успехе и
# отсутствии переполнения int32 (иначе `gold_limit` без изменений).
# Результат `{ok, reason, missions[], count, total_gold, gold}`.
func claim_completed_missions() -> Dictionary:
	var result := {
		"ok": false,
		"reason": "",
		"missions": [],
		"count": 0,
		"total_gold": 0,
		"gold": gold
	}
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	var missions := _get_missions()
	if missions.is_empty():
		result["reason"] = "missions_unavailable"
		return result
	var plan: Dictionary = mission_service.claim_completed(missions, missions_state)
	result["reason"] = String(plan.get("reason", ""))
	if not bool(plan.get("ok", false)):
		return result
	var total_gold := int(plan.get("total_gold", 0))
	if total_gold < 0 or total_gold > 2147483647 or gold > 2147483647 - total_gold:
		result["reason"] = "gold_limit"
		return result
	var next_state: Variant = plan.get("state", null)
	if typeof(next_state) != TYPE_DICTIONARY:
		result["reason"] = "missions_unavailable"
		return result
	missions_state = next_state
	gold += total_gold
	result["ok"] = true
	result["reason"] = ""
	result["missions"] = plan.get("missions", [])
	result["count"] = int(plan.get("count", 0))
	result["total_gold"] = total_gold
	result["gold"] = gold
	return result

func _find_hero(hero_id: String) -> Dictionary:
	var normalized_id := hero_id.strip_edges()
	if normalized_id.is_empty():
		return {}
	for hero in heroes:
		if String(hero.get("id", "")).strip_edges() == normalized_id:
			return hero
	return {}

func get_rpg_catalogs() -> Dictionary:
	return _get_rpg_catalogs()

func get_progression_summary(hero_id: String) -> Dictionary:
	var hero: Dictionary = _find_hero(hero_id.strip_edges())
	if hero.is_empty():
		return _progression_summary_failure("hero_not_found", "герой не найден")
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		return _progression_summary_failure("catalogs_unavailable", "RPG-каталоги недоступны: %s" % _rpg_catalogs_error)
	return rpg_progression_service.progression_summary(hero, catalogs)

func _progression_summary_failure(reason: String, message: String) -> Dictionary:
	return {
		"ok": false,
		"error": message,
		"reason": reason,
		"level": 0,
		"xp": 0,
		"max_level": 0,
		"xp_for_current_level": 0,
		"xp_for_next_level": 0,
		"next_level_xp": 0,
		"at_max_level": false,
		"proficiency_bonus": 0,
		"spell_slots": {}
	}

# Saves created before the Character Life foundation get a neutral default life from SaveManager.
# Match such heroes to data/heroes.json by id and restore the authored personality, goals and
# (when still untouched) state, while preserving any progress/memories the legacy save already has.
# Saves created on the TD-31 branch may contain Mira's goal with the old "shared_training"
# trigger; her goal now follows the solo/guild "training" activity event.
func _migrate_legacy_life(hero: Dictionary) -> void:
	_migrate_neutral_placeholder_life(hero)
	_migrate_legacy_goal_triggers(hero)

func _migrate_neutral_placeholder_life(hero: Dictionary) -> void:
	var raw_life: Variant = hero.get("life", null)
	if typeof(raw_life) != TYPE_DICTIONARY:
		return
	var life: Dictionary = (raw_life as Dictionary).duplicate(true)
	if not _life_model.is_neutral_placeholder(life):
		return
	var hero_id := String(hero.get("id", "")).strip_edges()
	if hero_id.is_empty():
		return
	var content_life := _content_life_for_hero(hero_id)
	if content_life.is_empty():
		return
	var raw_content_personality: Variant = content_life.get("personality", null)
	var raw_content_goals: Variant = content_life.get("goals", null)
	var raw_content_state: Variant = content_life.get("state", null)
	if typeof(raw_content_personality) != TYPE_DICTIONARY or typeof(raw_content_goals) != TYPE_ARRAY or typeof(raw_content_state) != TYPE_DICTIONARY:
		push_warning("Legacy life migration skipped for %s: content life has unexpected structure" % hero_id)
		return
	var default_life: Dictionary = _life_model.default_life()
	var merged: Dictionary = life.duplicate(true)
	merged["personality"] = (raw_content_personality as Dictionary).duplicate(true)
	merged["goals"] = (raw_content_goals as Array).duplicate(true)
	if (life.get("state", {}) as Dictionary) == (default_life["state"] as Dictionary):
		merged["state"] = (raw_content_state as Dictionary).duplicate(true)
	var validation := _life_model.validate(merged, hero_id)
	if not bool(validation["ok"]):
		push_warning("Legacy life migration failed for %s: %s" % [hero_id, String(validation["error"])])
		return
	hero["life"] = validation["life"]

func _ensure_content_heroes() -> void:
	if _content_heroes_attempted:
		return
	_content_heroes_attempted = true
	var content_heroes: Variant = hero_content_loader.load_starting_party()
	if typeof(content_heroes) != TYPE_ARRAY or (content_heroes as Array).is_empty():
		return
	for content_hero in (content_heroes as Array):
		if typeof(content_hero) != TYPE_DICTIONARY:
			continue
		var content_id := String((content_hero as Dictionary).get("id", ""))
		if content_id.is_empty():
			continue
		var raw_life: Variant = (content_hero as Dictionary).get("life", null)
		if typeof(raw_life) == TYPE_DICTIONARY:
			var life_validation := _life_model.validate(raw_life, content_id)
			if bool(life_validation["ok"]):
				_content_lives[content_id] = (life_validation["life"] as Dictionary).duplicate(true)
			else:
				push_warning("Hero content life for %s is invalid: %s" % [content_id, String(life_validation["error"])])
		var raw_rpg: Variant = (content_hero as Dictionary).get("rpg", null)
		if typeof(raw_rpg) == TYPE_DICTIONARY and not (raw_rpg as Dictionary).is_empty():
			_content_rpgs[content_id] = (raw_rpg as Dictionary).duplicate(true)

func _content_life_for_hero(hero_id: String) -> Dictionary:
	_ensure_content_heroes()
	if _content_lives.has(hero_id):
		return (_content_lives[hero_id] as Dictionary).duplicate(true)
	return {}

func _get_rpg_catalogs() -> Dictionary:
	if not _rpg_catalogs.is_empty():
		return _rpg_catalogs
	var loaded: Dictionary = _rpg_loader.load_all()
	if loaded.is_empty():
		_rpg_catalogs_error = _rpg_loader.last_error
		return {}
	_rpg_catalogs = loaded
	_rpg_catalogs_error = ""
	return _rpg_catalogs

func _content_rpg_for_hero(hero_id: String) -> Dictionary:
	_ensure_content_heroes()
	if _content_rpgs.has(hero_id):
		return (_content_rpgs[hero_id] as Dictionary).duplicate(true)
	return {}

# Legacy saves (schema v1) have no hero.rpg block; restore the authored RPG profile
# from data/heroes.json by hero id the same way legacy life is restored. Unknown ids
# and saves that already carry a non-empty rpg are left untouched. Restored profiles
# are validated against the RPG catalogs at the hero level; invalid content is skipped.
func _migrate_legacy_rpg(hero: Dictionary) -> void:
	var raw_existing: Variant = hero.get("rpg", null)
	if raw_existing != null:
		if not (typeof(raw_existing) == TYPE_DICTIONARY and (raw_existing as Dictionary).is_empty()):
			return
		hero.erase("rpg")
	var hero_id := String(hero.get("id", "")).strip_edges()
	if hero_id.is_empty():
		return
	var content_rpg := _content_rpg_for_hero(hero_id)
	if content_rpg.is_empty():
		return
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		push_warning("Legacy rpg migration skipped for %s: RPG catalogs unavailable (%s)" % [hero_id, _rpg_catalogs_error])
		return
	var hero_level: Variant = hero.get("level", 1)
	var validation: Dictionary = _rpg_model.validate(content_rpg, catalogs, hero_level, "hero %s rpg" % hero_id)
	if not bool(validation["ok"]):
		push_warning("Legacy rpg migration skipped for %s: %s" % [hero_id, String(validation["error"])])
		return
	hero["rpg"] = (validation["profile"] as Dictionary).duplicate(true)

func _migrate_legacy_goal_triggers(hero: Dictionary) -> void:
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

func _ensure_guild_activities() -> void:
	if not guild_activities.is_empty():
		return
	var loaded: Array[Dictionary] = guild_activities_loader.load_activities()
	if not loaded.is_empty():
		guild_activities = loaded
		return
	push_warning("Guild activities failed (%s); using built-in fallback." % guild_activities_loader.last_error)
	guild_activities = [
		{"id": "guild_rest", "type": "rest", "label": "Отдых", "description": "Восстановить силы."},
		{"id": "guild_training", "type": "training", "label": "Тренировка", "description": "Поддержать боевую форму."},
		{"id": "guild_study", "type": "study", "label": "Учёба", "description": "Изучать записи и руны."},
		{"id": "guild_social", "type": "social", "label": "Общение", "description": "Провести время с товарищами."},
		{"id": "guild_explore", "type": "explore", "label": "Разведка", "description": "Исследовать окрестности."}
	]

# Новая игра: ровно один СЛУЧАЙНО СГЕНЕРИРОВАННЫЙ герой (не из фиксированного
# ростера h001–h005/g101–g104). Seed выбирается случайно (или инъектируется
# через `new_game_seed` для тестов/симуляторов) и сохраняется в сейве.
func _create_starting_party() -> void:
	heroes.clear()
	var used_seed := _generate_new_game_seed()
	# Инъектированный seed потребляется один раз (фактический сохраняется в starter_seed).
	new_game_seed = 0
	var starter_hero: Dictionary = {}
	var catalogs := _get_rpg_catalogs()
	var config := _get_hero_generator_config()
	if catalogs.is_empty():
		push_warning("Hero generator skipped: RPG catalogs unavailable (%s)" % _rpg_catalogs_error)
	elif config.is_empty():
		push_warning("Hero generator skipped: config unavailable (%s)" % _hero_generator_config_error)
	else:
		var generated: Dictionary = hero_generator.generate(used_seed, catalogs, config)
		if bool(generated.get("ok", false)):
			var candidate: Variant = generated.get("hero", {})
			if typeof(candidate) == TYPE_DICTIONARY:
				starter_hero = candidate
		else:
			push_warning("Hero generator failed (%s); using fallback starter." % String(generated.get("error", "")))
	if starter_hero.is_empty():
		var fallback: Dictionary = hero_generator.generate_fallback(used_seed)
		var fallback_hero: Variant = fallback.get("hero", {})
		if typeof(fallback_hero) == TYPE_DICTIONARY:
			starter_hero = fallback_hero
	if starter_hero.is_empty():
		# Последний рубеж: минимальная валидная запись героя без RPG-блока.
		starter_hero = _make_hero("hero_00000001", "Путник", "Воин", 100, 12, 5)
		starter_hero["rarity"] = "N"
		starter_hero["life"] = _life_model.default_life()
	heroes.append(starter_hero)
	starter_seed = used_seed
	solo_start = true

func _generate_new_game_seed() -> int:
	if new_game_seed != 0:
		var forced := absi(new_game_seed) & 0x7fffffff
		return forced if forced != 0 else 1
	var generated := int(Time.get_ticks_usec()) ^ (int(randi()) << 1) ^ absi(int(randi()))
	generated = generated & 0x7fffffff
	if generated == 0:
		generated = 1
	return generated

func _get_hero_generator_config() -> Dictionary:
	if _hero_generator_config_attempted:
		return _hero_generator_config
	var loaded: Dictionary = hero_generator_config_loader.load_config()
	if not loaded.is_empty():
		_hero_generator_config = loaded
		_hero_generator_config_attempted = true
		_hero_generator_config_error = ""
		return _hero_generator_config
	_hero_generator_config = {}
	var loader_error := String(hero_generator_config_loader.last_error).strip_edges()
	_hero_generator_config_error = loader_error if not loader_error.is_empty() else "конфигурация генератора недоступна"
	push_warning("Hero generator config unavailable: %s" % _hero_generator_config_error)
	return _hero_generator_config

func _build_load_notice() -> String:
	match save_repository.last_load_status:
		SaveRepository.LOAD_RECOVERED_FROM_BACKUP:
			return "[color=#f6cf83]Основное сохранение отсутствует или повреждено — загружена резервная копия.[/color]"
		SaveRepository.LOAD_CORRUPT, SaveRepository.LOAD_INVALID_STRUCTURE:
			if save_repository.last_archived_path != "":
				return "[color=#ff9d9d]Сохранение повреждено и не может быть загружено. Копия файла сохранена: %s. Начата новая игра.[/color]" % save_repository.last_archived_path
			return "[color=#ff9d9d]Сохранение повреждено и не может быть загружено. Начата новая игра.[/color]"
		SaveRepository.LOAD_UNSUPPORTED_VERSION:
			if save_repository.last_archived_path != "":
				return "[color=#f6cf83]Версия сохранения %d не поддерживается. Копия файла сохранена: %s. Начата новая игра.[/color]" % [save_repository.last_found_version, save_repository.last_archived_path]
			return "[color=#f6cf83]Версия сохранения %d не поддерживается. Начата новая игра.[/color]" % save_repository.last_found_version
		SaveRepository.LOAD_READ_ERROR:
			return "[color=#ff9d9d]Не удалось прочитать сохранение. Начата новая игра.[/color]"
	return ""

func _make_hero(id: String, hero_name: String, hero_class: String, hp: int, attack: int, defense: int) -> Dictionary:
	return {"id": id, "name": hero_name, "class": hero_class, "level": 1, "hp": hp, "max_hp": hp, "attack": attack, "defense": defense, "alive": true, "xp": 0}
