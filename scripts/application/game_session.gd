extends RefCounted

const AuthoredHeroAdapter = preload("res://scripts/infrastructure/content/authored_hero_adapter.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const CreatureContentAdapter = preload("res://scripts/infrastructure/content/creature_content_adapter.gd")
const BattleOutcomeApplier = preload("res://scripts/application/battle_outcome_applier.gd")
const BattleResultService = preload("res://scripts/application/battle_result_service.gd")
const EncounterBuilder = preload("res://scripts/domain/combat/encounter_builder.gd")
const CharacterInitiativeService = preload("res://scripts/domain/character/character_initiative_service.gd")
const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const CharacterLifeService = preload("res://scripts/domain/character/character_life_service.gd")
const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const EventBus = preload("res://scripts/application/event_bus.gd")
const HeroGenerator = preload("res://scripts/domain/heroes/hero_generator.gd")
const GachaService = preload("res://scripts/domain/gacha/gacha_service.gd")
const CivilianService = preload("res://scripts/domain/civilians/civilian_service.gd")
const CitizenGenerator = preload("res://scripts/domain/civilians/citizen_generator.gd")
const UnifiedSummonService = preload("res://scripts/domain/summon/unified_summon_service.gd")
const SparkService = preload("res://scripts/domain/summon/spark_service.gd")
const CitizenContentAdapter = preload("res://scripts/infrastructure/content/citizen_content_adapter.gd")
const GuildSimulationService = preload("res://scripts/domain/guild/guild_simulation_service.gd")
# Единственное статическое обращение к загрузчику — чистая функция форматирования
# текста событий (`render_text`), без файлового I/O; сами данные событий
# загружаются через ContentRegistry (адаптер `hub_events`).
const HubEventsLoader = preload("res://scripts/infrastructure/hub_events_loader.gd")
const HubService = preload("res://scripts/domain/hub/hub_service.gd")
const MissionService = preload("res://scripts/domain/missions/mission_service.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
const RpgSkillCheckService = preload("res://scripts/domain/rpg/rpg_skill_check_service.gd")
const SaveApplier = preload("res://scripts/application/save_applier.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")
const SaveMigrations = preload("res://scripts/infrastructure/save_migrations.gd")
const SaveRepository = preload("res://scripts/infrastructure/save_repository.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")
const FloorRunRules = preload("res://scripts/domain/exploration/floor_run_rules.gd")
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
# Допустимые направления взгляда в секции exploration (схема v3).
const FACINGS_FOR_SAVE := ["down", "up", "left", "right"]
# Этап 52 (hotfix V2): тег архивной копии доавторского сохранения рядом с сейвом.
const PRE_V2_ARCHIVE_TAG := "pre_v2_archive"

var save_manager: SaveManager
var save_repository: SaveRepository:
	set(value):
		save_repository = value
		if value is SaveManager:
			save_manager = value
		else:
			save_manager = null
var battle_result_service := BattleResultService.new()
var character_life_service := CharacterLifeService.new()
var character_initiative_service := CharacterInitiativeService.new()
var hero_generator = HeroGenerator.new()
var rpg_progression_service := RpgProgressionService.new()
var rpg_skill_check_service := RpgSkillCheckService.new()
var guild_simulation_service := GuildSimulationService.new()
var gacha_service := GachaService.new()
var unified_summon_service := UnifiedSummonService.new()
var spark_service := SparkService.new()
var mission_service := MissionService.new()
var hub_service := HubService.new()
var civilian_service := CivilianService.new()
var citizen_generator := CitizenGenerator.new()
var _life_model := CharacterLifeModel.new()
var _rpg_model := RpgProfileModel.new()
# Application-шина событий и ContentRegistry (этап 1): владелец — сессия, без autoload.
var event_bus = EventBus.new()
var content_registry = null
var authored_hero_adapter = null
var floor_content_adapter = null
var creature_content_adapter = null
var citizen_content_adapter = null
var save_applier = null
# История событий «Дня гильдии» у жителей (этап 41): кольцевой буфер
# последних записей в рамках сессии (не сохраняется, сейвы не меняются).
var hub_events_history: Array = []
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
# Этап N3a: Печати Зова, искры персонажей, состояние единого призыва, туториал.
var zov_seals := 0
var character_sparks: Dictionary = {}
var zov_summon_state: Dictionary = {"total_pulls": 0, "pulls_since_sr_plus": 0, "pulls_since_ssr": 0}
var unified_summon_history: Array = []
var last_unified_summon_result: Dictionary = {}
var tutorial_done := false
var load_notice := ""
# Этап 52: итог политики апгрейда pre-V2 сохранения на старте.
var legacy_upgrade_archive_path := ""
var legacy_upgrade_performed := false
var legacy_upgrade_notice := ""
# Этап 52: архив pre-V2 не создан — первое сохранение старой игры сначала
# повторяет архивацию; пока архива нет, оригинал не перезаписывается.
var _legacy_archive_pending := false
# Этап 52 (аудит M-1): файловые проверки контента (сырые PNG/сцена) в runtime
# включены в редакторе/десктоп-разработке (не template) и отключены в
# экспортированной сборке (APK/PCK: PNG только импортированы, сырых файлов
# нет). Тесты export-подобной среды выставляют флаг вручную.
var use_strict_content_file_checks := not OS.has_feature("template")
# Одиночный старт: seed генерации стартового героя (0 — случайный при новой
# игре; ненулевой — детерминированный для тестов/симуляторов) и признак того,
# что партия создана новым стартом с одним героем (старые сейвы — false).
var new_game_seed := 0
var starter_seed := 0
var solo_start := false
# Кэш view-моделей авторских героев (этап H1); сбрасывается в load_or_create.
var _authored_view_cache: Dictionary = {}
# Журнал мира (этап 2B; с этапа 3 сохраняется в секции exploration схемы v3):
# ключи наград floors/<floor>/rewards/<id>, встреч floors/<floor>/encounters/<id>,
# собранные предметы. Синхронизируется в exploration_state (_refresh_exploration_ledger_state).
var _world_reward_claims: Dictionary = {}
var _world_encounter_clears: Dictionary = {}
var world_items: Dictionary = {}
# Этап 4: идемпотентность применения EncounterResult в рамках сессии (request_id →
# true). Сбрасывается при load_or_create; персистентное состояние исхода —
# encounters_done/flags/reward_claims/encounters в exploration (v3).
var _encounter_results_applied: Dictionary = {}
var encounter_builder := EncounterBuilder.new()
var battle_outcome_applier := BattleOutcomeApplier.new()
# Кэш нормализованных моделей этажей в рамках сессии (этап 2B: не перечитывать
# JSON/PNG на каждую награду/встречу); сбрасывается в load_or_create.
var _world_model_cache: Dictionary = {}
# Кэш нормализованных моделей существ на сессию (этап 4: EncounterBuilder не
# перечитывает creature.json/PNG на каждый триггер встречи); сбрасывается в load_or_create.
var _creature_model_cache: Dictionary = {}
# Явный world_seed (этап 1, директива V2): выводится детерминированно из
# сохранённого starter_seed (schema v2 хранит starter_seed; в v3 — отдельное поле).
# Все производные seed (бой/призыв) считаются из него, без randomize() по умолчанию.
var world_seed := SeedPolicy.DEFAULT_WORLD_SEED
# Схема сохранения v3 (этап 3; docs/SAVE_SYSTEM_V3.md): аддитивные секции.
# content_version на диск пишется текущей версией контента (current_content_version);
# поле хранит версию, загруженную из сейва (диагностика).
var content_version := ""
# Этап N3b: постоянный мета-прогресс забегов этажей (Save v3, аддитивно).
var floor_progress_state: Dictionary = SaveMigrations.default_floor_progress_state()
var exploration_state: Dictionary = SaveMigrations.default_exploration_state()
var narrative_state: Dictionary = SaveMigrations.default_narrative_state()
var npcs_state: Dictionary = {}
var presentation_state: Dictionary = SaveMigrations.default_presentation_state()

# --- Фасады к ContentRegistry (совместимость внутренних полей/загрузчиков) ------
# Реальные ленивые кэши, ошибки и загрузчики контента живут в ContentRegistry
# (legacy-адаптеры над 10 загрузчиками `data/*.json` / `data/rpg/*`). Эти
# свойства — тонкие прокси без собственной логики загрузки/файлового I/O.
var battle_rules_loader:
	get:
		return content_registry.legacy_loader("battle_rules")
	set(value):
		content_registry.set_legacy_loader("battle_rules", value)
var hero_generator_config_loader:
	get:
		return content_registry.legacy_loader("hero_generator_config")
	set(value):
		content_registry.set_legacy_loader("hero_generator_config", value)
var guild_activities_loader:
	get:
		return content_registry.legacy_loader("guild_activities")
	set(value):
		content_registry.set_legacy_loader("guild_activities", value)
var hero_content_loader:
	get:
		return content_registry.legacy_loader("hero_content")
	set(value):
		content_registry.set_legacy_loader("hero_content", value)
var gacha_content_loader:
	get:
		return content_registry.legacy_loader("gacha")
	set(value):
		content_registry.set_legacy_loader("gacha", value)
var missions_loader:
	get:
		return content_registry.legacy_loader("missions")
	set(value):
		content_registry.set_legacy_loader("missions", value)
var hub_loader:
	get:
		return content_registry.legacy_loader("hub")
	set(value):
		content_registry.set_legacy_loader("hub", value)
var hub_events_loader:
	get:
		return content_registry.legacy_loader("hub_events")
	set(value):
		content_registry.set_legacy_loader("hub_events", value)
var professions_loader:
	get:
		return content_registry.legacy_loader("professions")
	set(value):
		content_registry.set_legacy_loader("professions", value)
var _rpg_loader:
	get:
		return content_registry.legacy_loader("rpg_catalogs")
	set(value):
		content_registry.set_legacy_loader("rpg_catalogs", value)

var _battle_rules: Dictionary:
	get:
		var value: Variant = content_registry.legacy_adapter("battle_rules").peek_data()
		return value if typeof(value) == TYPE_DICTIONARY else {}
	set(value):
		content_registry.set_legacy_data("battle_rules", value)
var _battle_rules_error: String:
	get:
		return content_registry.legacy_error("battle_rules")
	set(value):
		content_registry.set_legacy_error("battle_rules", value)
var _battle_rules_attempted: bool:
	get:
		return content_registry.legacy_attempted("battle_rules")
	set(value):
		content_registry.set_legacy_attempted("battle_rules", value)
var _hero_generator_config: Dictionary:
	get:
		var value: Variant = content_registry.legacy_adapter("hero_generator_config").peek_data()
		return value if typeof(value) == TYPE_DICTIONARY else {}
	set(value):
		content_registry.set_legacy_data("hero_generator_config", value)
var _hero_generator_config_error: String:
	get:
		return content_registry.legacy_error("hero_generator_config")
	set(value):
		content_registry.set_legacy_error("hero_generator_config", value)
var _hero_generator_config_attempted: bool:
	get:
		return content_registry.legacy_attempted("hero_generator_config")
	set(value):
		content_registry.set_legacy_attempted("hero_generator_config", value)
var _rpg_catalogs: Dictionary:
	get:
		var value: Variant = content_registry.legacy_adapter("rpg_catalogs").peek_data()
		return value if typeof(value) == TYPE_DICTIONARY else {}
	set(value):
		content_registry.set_legacy_data("rpg_catalogs", value)
var _rpg_catalogs_error: String:
	get:
		return content_registry.legacy_error("rpg_catalogs")
	set(value):
		content_registry.set_legacy_error("rpg_catalogs", value)
var _gacha_content: Dictionary:
	get:
		var value: Variant = content_registry.legacy_adapter("gacha").peek_data()
		return value if typeof(value) == TYPE_DICTIONARY else {}
	set(value):
		content_registry.set_legacy_data("gacha", value)
var _gacha_content_error: String:
	get:
		return content_registry.legacy_error("gacha")
	set(value):
		content_registry.set_legacy_error("gacha", value)
var _gacha_content_attempted: bool:
	get:
		return content_registry.legacy_attempted("gacha")
	set(value):
		content_registry.set_legacy_attempted("gacha", value)
var _missions: Array[Dictionary]:
	get:
		var value: Variant = content_registry.legacy_adapter("missions").peek_data()
		if typeof(value) != TYPE_ARRAY:
			return []
		var result: Array[Dictionary] = []
		for raw in (value as Array):
			if typeof(raw) == TYPE_DICTIONARY:
				result.append(raw)
		return result
	set(value):
		content_registry.set_legacy_data("missions", value)
var _missions_error: String:
	get:
		return content_registry.legacy_error("missions")
	set(value):
		content_registry.set_legacy_error("missions", value)
var _missions_attempted: bool:
	get:
		return content_registry.legacy_attempted("missions")
	set(value):
		content_registry.set_legacy_attempted("missions", value)
var _hub_content: Dictionary:
	get:
		var value: Variant = content_registry.legacy_adapter("hub").peek_data()
		return value if typeof(value) == TYPE_DICTIONARY else {}
	set(value):
		content_registry.set_legacy_data("hub", value)
var _hub_content_error: String:
	get:
		return content_registry.legacy_error("hub")
	set(value):
		content_registry.set_legacy_error("hub", value)
var _hub_content_attempted: bool:
	get:
		return content_registry.legacy_attempted("hub")
	set(value):
		content_registry.set_legacy_attempted("hub", value)
var _hub_events_content: Dictionary:
	get:
		var value: Variant = content_registry.legacy_adapter("hub_events").peek_data()
		return value if typeof(value) == TYPE_DICTIONARY else {}
	set(value):
		content_registry.set_legacy_data("hub_events", value)
var _hub_events_error: String:
	get:
		return content_registry.legacy_error("hub_events")
	set(value):
		content_registry.set_legacy_error("hub_events", value)
var _hub_events_attempted: bool:
	get:
		return content_registry.legacy_attempted("hub_events")
	set(value):
		content_registry.set_legacy_attempted("hub_events", value)
var _professions_content: Dictionary:
	get:
		var value: Variant = content_registry.legacy_adapter("professions").peek_data()
		return value if typeof(value) == TYPE_DICTIONARY else {}
	set(value):
		content_registry.set_legacy_data("professions", value)
var _professions_error: String:
	get:
		return content_registry.legacy_error("professions")
	set(value):
		content_registry.set_legacy_error("professions", value)
var _professions_attempted: bool:
	get:
		return content_registry.legacy_attempted("professions")
	set(value):
		content_registry.set_legacy_attempted("professions", value)

func _init(save_path: String = "", repository: SaveRepository = null) -> void:
	content_registry = ContentRegistry.new(event_bus)
	# Валидатор authored-героев (kind "heroes") для content_registry.validate_all().
	# Адаптер хранится в сессии: Callable валидатора должен жить, пока жив реестр.
	authored_hero_adapter = AuthoredHeroAdapter.new()
	authored_hero_adapter.register(content_registry)
	# Валидаторы мира (kind "floors"/"environments") для content_registry.validate_all().
	floor_content_adapter = FloorContentAdapter.new()
	floor_content_adapter.register(content_registry)
	# Валидатор существ (kind "creatures") — этап 2B.
	creature_content_adapter = CreatureContentAdapter.new()
	creature_content_adapter.register(content_registry)
	# Валидатор авторских не-бойцов (kind "citizens") — этап N3a.
	citizen_content_adapter = CitizenContentAdapter.new()
	citizen_content_adapter.register(content_registry)
	save_applier = SaveApplier.new(content_registry)
	if repository != null:
		save_repository = repository
		return
	if save_path.is_empty():
		save_manager = SaveManager.new()
	else:
		save_manager = SaveManager.new(save_path)
	save_repository = save_manager

## Загрузка или новая игра. `upgrade_legacy_pre_v2 = true` включает политику
## старта этапа 52 (hotfix V2): если сохранение — доавторская версия (ни один
## герой отряда/резерва не входит в authored-пул content/heroes), исходный файл
## сохраняется байт-в-байт в архив рядом с сейвом, после чего создаётся новая
## игра V2 со стартовым пулом (Магнус). Прямые вызовы без аргумента (тесты
## SaveManager/SaveMigrations/сессий) сохраняют прежнее поведение загрузки.
func load_or_create(upgrade_legacy_pre_v2: bool = false) -> void:
	load_notice = ""
	legacy_upgrade_archive_path = ""
	legacy_upgrade_performed = false
	legacy_upgrade_notice = ""
	_legacy_archive_pending = false
	# In-memory журнал TD-35 привязан к состоянию текущей загрузки/новой игры.
	character_life_service.reset_event_ledger()
	guild_time = 0
	floor_number = 1
	gold = 100
	starter_seed = 0
	solo_start = false
	_authored_view_cache.clear()
	reserve.clear()
	gacha_state = gacha_service.default_state()
	missions_state = mission_service.default_state()
	hub_state = hub_service.default_state()
	hub_events_history.clear()
	residents.clear()
	civilian_state = civilian_service.default_state()
	# N3a: Печати Зова, искры, единый призыв и туториал сбрасываются к дефолтам.
	zov_seals = 0
	character_sparks = {}
	zov_summon_state = unified_summon_service.default_state()
	unified_summon_history.clear()
	last_unified_summon_result = {}
	tutorial_done = false
	# Схема v3 (этап 3): секции состояния мира/нарратива/презентации.
	floor_progress_state = SaveMigrations.default_floor_progress_state()
	exploration_state = SaveMigrations.default_exploration_state()
	narrative_state = SaveMigrations.default_narrative_state()
	npcs_state = {}
	presentation_state = SaveMigrations.default_presentation_state()
	content_version = ""
	# Журнал мира (этап 2B/3): полученные награды, побеждённые встречи,
	# собранные предметы. При загрузке v3 восстанавливается из exploration.
	_world_reward_claims.clear()
	_world_encounter_clears.clear()
	world_items.clear()
	_world_model_cache.clear()
	_creature_model_cache.clear()
	_encounter_results_applied.clear()
	# Сброс ленивого кэша контента, который прежний load_or_create сбрасывал
	# (rpg_catalogs и guild_activities не сбрасывались — семантика сохранена).
	for kind in ["gacha", "missions", "hub", "hub_events", "professions", "hero_generator_config", "battle_rules", "hero_content", "zov_economy"]:
		content_registry.reset_legacy(kind)
	var saved: Dictionary = save_repository.load_game()
	var loaded: Dictionary = save_applier.apply_loaded(saved, save_repository)
	var upgraded_legacy := false
	var previous_notice := String(loaded.get("load_notice", ""))
	# Апгрейд pre-V2 выполняется только если доступен стартовый пул authored-
	# героев (иначе новая игра получила бы fallback-героя — см. needs_pre_v2_upgrade
	# и аудит H-1: повторный апгрейд fallback-старта недопустим).
	if upgrade_legacy_pre_v2 and bool(loaded.get("loaded", false)) and needs_pre_v2_upgrade(loaded) and get_authored_starter_pool_ids().size() > 0:
		var archive_path := String(save_repository.archive_legacy_copy(PRE_V2_ARCHIVE_TAG))
		if not archive_path.is_empty():
			# Архив создан и проверен побайтно — можно начинать новую игру V2.
			legacy_upgrade_archive_path = archive_path
			legacy_upgrade_performed = true
			upgraded_legacy = true
			saved = {}
			loaded = {"loaded": false, "load_notice": ""}
		else:
			# Архив не создан: оригинал не трогаем, старая игра остаётся как была,
			# а запись поверх оригинала блокируется до успешной архивации.
			_legacy_archive_pending = true
			legacy_upgrade_notice = "Не удалось сохранить архив старого сохранения (%s) — загружена прежняя игра без изменений; сохранение заблокировано до создания архива." % String(save_repository.last_archive_error)
	if not bool(loaded.get("loaded", false)):
		_create_starting_party()
		load_notice = previous_notice
		world_seed = SeedPolicy.world_seed_from_starter(starter_seed)
		content_version = current_content_version()
		if upgraded_legacy:
			var starter_name := "Герой"
			if not heroes.is_empty():
				starter_name = String((heroes[0] as Dictionary).get("name", starter_name)).strip_edges()
				if starter_name.is_empty():
					starter_name = "Герой"
			legacy_upgrade_notice = "Старое сохранение сохранено в архив: %s. Начата новая игра V2: %s." % [legacy_upgrade_archive_path, starter_name]
			# Новая игра V2 сразу фиксируется на диске (старый файл уже в архиве,
			# SaveManager сохранит его и в .bak): повторный запуск не запускает
			# апгрейд заново и не создаёт новых архивов.
			if not save_progress():
				legacy_upgrade_notice += " Новая игра V2 не сохранена на диск (%s) — при следующем запуске апгрейд повторится." % String(save_repository.last_save_error)
			load_notice = _combine_notices(previous_notice, "[color=#f6cf83]%s[/color]" % legacy_upgrade_notice)
		return
	if not legacy_upgrade_notice.is_empty():
		load_notice = _combine_notices(previous_notice, "[color=#ffd37a]%s[/color]" % legacy_upgrade_notice)
	heroes.clear()
	for hero_entry in (loaded.get("heroes", []) as Array):
		if typeof(hero_entry) == TYPE_DICTIONARY:
			heroes.append(hero_entry)
	reserve.clear()
	for reserve_entry in (loaded.get("reserve", []) as Array):
		if typeof(reserve_entry) == TYPE_DICTIONARY:
			reserve.append(reserve_entry)
	_normalize_party_limit()
	var loaded_gacha: Variant = loaded.get("gacha_state", null)
	if typeof(loaded_gacha) == TYPE_DICTIONARY:
		gacha_state = loaded_gacha
	var loaded_missions: Variant = loaded.get("missions_state", null)
	if typeof(loaded_missions) == TYPE_DICTIONARY:
		missions_state = loaded_missions
	var loaded_hub: Variant = loaded.get("hub_state", null)
	if typeof(loaded_hub) == TYPE_DICTIONARY:
		hub_state = loaded_hub
	residents.clear()
	for resident_entry in (loaded.get("residents", []) as Array):
		if typeof(resident_entry) == TYPE_DICTIONARY:
			residents.append(resident_entry)
	var loaded_civilian: Variant = loaded.get("civilian_state", null)
	if typeof(loaded_civilian) == TYPE_DICTIONARY:
		civilian_state = loaded_civilian
	floor_number = int(loaded.get("floor_number", 1))
	gold = int(loaded.get("gold", 100))
	var loaded_zov: Variant = loaded.get("zov_state", null)
	if typeof(loaded_zov) == TYPE_DICTIONARY:
		var zov_source: Dictionary = loaded_zov
		var loaded_seals: Variant = zov_source.get("seals", 0)
		zov_seals = clampi(int(loaded_seals), 0, 2147483647) if SaveMigrations.is_integral_int32(loaded_seals) else 0
		character_sparks = spark_service.normalize_state(zov_source.get("sparks", {}))
		zov_summon_state = unified_summon_service.normalize_state(zov_source.get("summon", {}))
	tutorial_done = bool(loaded.get("tutorial_done", true))
	guild_time = int(loaded.get("guild_time", 0))
	starter_seed = int(loaded.get("starter_seed", 0))
	solo_start = bool(loaded.get("solo_start", false))
	load_notice = String(loaded.get("load_notice", ""))
	var loaded_world_seed := int(loaded.get("world_seed", 0))
	world_seed = loaded_world_seed if loaded_world_seed > 0 else SeedPolicy.world_seed_from_starter(starter_seed)
	var loaded_content_version: Variant = loaded.get("content_version", "")
	if typeof(loaded_content_version) == TYPE_STRING and not String(loaded_content_version).is_empty():
		content_version = String(loaded_content_version)
	else:
		content_version = current_content_version()
	exploration_state = _section_with_defaults(loaded.get("exploration_state", null), SaveMigrations.default_exploration_state())
	narrative_state = _section_with_defaults(loaded.get("narrative_state", null), SaveMigrations.default_narrative_state())
	npcs_state = _section_with_defaults(loaded.get("npcs_state", null), {})
	presentation_state = _section_with_defaults(loaded.get("presentation_state", null), SaveMigrations.default_presentation_state())
	floor_progress_state = _section_with_defaults(loaded.get("floor_progress_state", null), SaveMigrations.default_floor_progress_state())
	_migrate_legacy_floor_progress()
	_load_world_ledgers_from_exploration()

func save_progress() -> bool:
	# Аудит L-4: если pre-V2 архив ещё не создан (ошибка на старте), перед
	# любой записью поверх старого сейва повторяем архивацию; без архива
	# оригинал не перезаписывается (возврат false + причина).
	if _legacy_archive_pending:
		var archived := String(save_repository.archive_legacy_copy(PRE_V2_ARCHIVE_TAG))
		if archived.is_empty():
			var pending_error := "Старое сохранение не сохранено в архив (%s) — запись отменена, чтобы не перезаписать оригинал." % String(save_repository.last_archive_error)
			save_repository.last_save_error = pending_error
			event_bus.publish("save_failed", {"ok": false, "error": pending_error})
			return false
		_legacy_archive_pending = false
		legacy_upgrade_archive_path = archived
	_refresh_exploration_ledger_state()
	var saved_ok: bool = save_repository.save_game(save_applier.build_snapshot({
		"heroes": heroes,
		"reserve": reserve,
		"gacha_state": gacha_state,
		"missions_state": missions_state,
		"hub_state": hub_state,
		"residents": residents,
		"civilian_state": civilian_state,
		"floor_number": floor_number,
		"gold": gold,
		"guild_time": guild_time,
		"starter_seed": starter_seed,
		"solo_start": solo_start,
		"content_version": current_content_version(),
		"world_seed": world_seed,
		"exploration_state": exploration_state,
		"narrative_state": narrative_state,
		"npcs_state": npcs_state,
		"presentation_state": presentation_state,
		"zov_state": {
			"seals": zov_seals,
			"sparks": character_sparks.duplicate(true),
			"summon": unified_summon_service.banner_pity(zov_summon_state)
		},
		"tutorial_done": tutorial_done,
		"floor_progress_state": floor_progress_state
	}))
	if saved_ok:
		event_bus.publish("save_completed", {"ok": true, "error": ""})
	else:
		event_bus.publish("save_failed", {"ok": false, "error": String(save_repository.last_save_error)})
	return saved_ok

## Детерминированный seed следующего боя (world_seed + этаж + день гильдии).
func derive_battle_seed() -> int:
	return SeedPolicy.battle_seed_for(world_seed, floor_number, guild_time)

## Этап N2: инвариант «в отряде не больше MAX_PARTY_SIZE героев». SaveManager
## уже переносит «лишних» героев старых 5-геройных сейвов в резерв при
## валидации; эта страховка нужна для сессий, собранных в обход загрузки
## (тесты/фикстуры): герой не теряется, а встаёт в конец резерва.
func _normalize_party_limit() -> void:
	while heroes.size() > SaveManager.MAX_PARTY_SIZE:
		var extra: Dictionary = heroes[heroes.size() - 1]
		heroes.remove_at(heroes.size() - 1)
		reserve.append(extra)

# --- Одиночный старт и сольные этажи ---------------------------------------

## Правила боя (data/battle_rules.json): ленивая загрузка и кэш. Используются
## для рубежа сольных этажей (`solo_floor_limit`).
func _get_battle_rules() -> Dictionary:
	var loaded: Variant = content_registry.legacy_data("battle_rules")
	return loaded if typeof(loaded) == TYPE_DICTIONARY else {}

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

# --- Хаб-лобби (2D-локация гильдии у подножия Башни) ----------------------

# Контент хаба (data/hub_locations.json): ленивая загрузка и кэш через
# ContentRegistry (адаптер `hub`); наружу отдаётся глубокая копия.
# При ошибке — пустой словарь, текст в get_hub_error().
func get_hub_content() -> Dictionary:
	return _get_hub_content().duplicate(true)

func get_hub_error() -> String:
	_get_hub_content()
	return _hub_content_error

func _get_hub_content() -> Dictionary:
	var loaded: Variant = content_registry.legacy_data("hub")
	return loaded if typeof(loaded) == TYPE_DICTIONARY else {}

# Контент событий «Дня гильдии» у жителей (data/hub_events.json): ленивая
# загрузка и кэш через ContentRegistry (адаптер `hub_events`, индекс профессий
# берётся адаптером из реестра); наружу отдаётся глубокая копия. При ошибке —
# пустой словарь, текст в get_hub_events_error().
func get_hub_events_content() -> Dictionary:
	return _get_hub_events_content().duplicate(true)

func get_hub_events_error() -> String:
	_get_hub_events_content()
	return _hub_events_error

func _get_hub_events_content() -> Dictionary:
	var loaded: Variant = content_registry.legacy_data("hub_events")
	return loaded if typeof(loaded) == TYPE_DICTIONARY else {}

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
	var loaded: Variant = content_registry.legacy_data("professions")
	return loaded if typeof(loaded) == TYPE_DICTIONARY else {}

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
	var authored_citizen := String(resident.get("authored_citizen", "")).strip_edges()
	var portrait_path := ""
	if not authored_citizen.is_empty():
		portrait_path = citizen_content_adapter.portrait_res_path(authored_citizen)
	return {
		"id": String(resident.get("id", "")).strip_edges(),
		"name": String(resident.get("name", "")).strip_edges(),
		"profession_id": profession_id,
		"profession_name": profession_name,
		"is_unprofessed": profession_id.is_empty(),
		"authored_citizen": authored_citizen,
		"portrait_path": portrait_path,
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
		assign_reason = "no_profession" if not String(resident.get("authored_citizen", "")).is_empty() else "professions_unavailable"
	else:
		var check: Dictionary = civilian_service.check_assignment(resident, assignments, profession, locations_index)
		assign_reason = String(check.get("reason", ""))
	var can_unassign := not assigned_location.is_empty()
	var train_reason := _train_class_block_reason(resident, index, professions_index)
	# Этап H1: в игре с авторским ростером обучение жителя в процедурного героя
	# недоступно (решение владельца — без случайных героев в основном ростере).
	# Этап N3a: авторский не-боец (authored_citizen) — не процедурный герой:
	# его боевой класс собирается по авторскому таланту, поэтому H1 его не блокирует.
	var authored_citizen := String(resident.get("authored_citizen", "")).strip_edges()
	if _has_authored_roster_hero() and not is_guild_locked() and train_reason.is_empty() and authored_citizen.is_empty():
		train_reason = "authored_roster_only"
	# Этап N3a: обучение профессии для персонажа «без профессии».
	var profession_options: Array = []
	var train_profession_reason := ""
	if is_guild_locked():
		train_profession_reason = "guild_locked"
	elif not profession_id.is_empty():
		train_profession_reason = "already_has_profession"
	elif professions_index.is_empty():
		train_profession_reason = "professions_unavailable"
	else:
		for profession_entry in (_get_professions_content().get("professions", []) as Array):
			if typeof(profession_entry) != TYPE_DICTIONARY:
				continue
			var option: Dictionary = profession_entry
			if String(option.get("rarity", "")).strip_edges() != String(resident.get("rarity", "")).strip_edges():
				continue
			profession_options.append({
				"id": String(option.get("id", "")).strip_edges(),
				"name": String(option.get("name", "")).strip_edges(),
				"description": String(option.get("description", "")).strip_edges()
			})
		if profession_options.is_empty():
			train_profession_reason = "no_available_professions"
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
		"quotes": quotes,
		"authored_citizen": authored_citizen,
		"is_unprofessed": profession_id.is_empty(),
		"portrait_path": citizen_content_adapter.portrait_res_path(authored_citizen) if not authored_citizen.is_empty() else "",
		"can_train_profession": train_profession_reason.is_empty() and not profession_options.is_empty(),
		"train_profession_reason": train_profession_reason,
		"profession_options": profession_options,
		"sparks": int(character_sparks.get(authored_citizen, 0)) if not authored_citizen.is_empty() else 0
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

# Есть ли в ростере (отряд/резерв) герой авторского нового старта (этап H1:
# content_source "authored" или аварийный "authored_fallback"): для таких игр
# процедурная генерация в ростер (train_resident_class) заблокирована до
# решения владельца; legacy-сейвы без таких героев работают как раньше.
func _has_authored_roster_hero() -> bool:
	for hero in heroes:
		if String(hero.get("content_source", "")).begins_with("authored"):
			return true
	for hero in reserve:
		if String(hero.get("content_source", "")).begins_with("authored"):
			return true
	return false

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
		used_seed = _generate_gacha_seed(resolved_banner_id)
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
## `guild_locked`, `authored_roster_only`, `resident_not_found`,
## `no_combat_talent`, `class_unavailable`, `roster_full`,
## `professions_unavailable`, `generator_unavailable`,
## `catalogs_unavailable`, `not_enough_gold`, `generation_failed`.
## Этап H1: в играх с авторским ростером (есть герой с `content_source =
## "authored"`) процедурно сгенерированные герои не допускаются в основной
## ростер до отдельного решения владельца (`authored_roster_only`); старые
## сейвы без авторских героев сохраняют прежнее поведение (совместимость).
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
	var resident_authored := ""
	if resident_index >= 0:
		resident_authored = String((residents[resident_index] as Dictionary).get("authored_citizen", "")).strip_edges()
	# Этап H1: в играх с авторским ростером процедурно сгенерированные герои не
	# допускаются в основной ростер до отдельного решения владельца.
	# Этап N3a: авторский не-боец (authored_citizen) — не процедурный герой.
	if _has_authored_roster_hero() and resident_authored.is_empty():
		result["reason"] = "authored_roster_only"
		return result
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
	# Этап N3a: обученный авторский не-боец сохраняет личность/портрет и получает
	# маркер authored_citizen (не процедурный герой; H1-запрет не применяется).
	var authored_citizen := String(resident.get("authored_citizen", "")).strip_edges()
	if not authored_citizen.is_empty():
		hero["content_source"] = "authored_citizen"
		hero["authored_citizen"] = authored_citizen
		hero["citizen_portrait"] = citizen_content_adapter.portrait_res_path(authored_citizen)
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
	result["authored_citizen"] = authored_citizen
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
	var result: Array[Dictionary] = []
	for activity in guild_activities:
		result.append(activity.duplicate(true))
	return result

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
	var loaded: Variant = content_registry.legacy_data("gacha")
	return loaded if typeof(loaded) == TYPE_DICTIONARY else {}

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
		used_seed = _generate_gacha_seed(resolved_banner_id)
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

## Детерминированный seed призыва при `seed == 0` (world_seed + баннер + число
## призывов + день гильдии; без Time/randi — директива V2 §4.4).
func _generate_gacha_seed(banner_id: String = "") -> int:
	var total_pulls := 0
	var raw_total: Variant = gacha_state.get("total_pulls", 0)
	if typeof(raw_total) == TYPE_INT or typeof(raw_total) == TYPE_FLOAT:
		total_pulls = int(raw_total)
	return SeedPolicy.gacha_seed_for(world_seed, banner_id, total_pulls, guild_time)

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
	var loaded: Variant = content_registry.legacy_data("missions")
	if typeof(loaded) != TYPE_ARRAY:
		return []
	var result: Array[Dictionary] = []
	for raw_mission in (loaded as Array):
		if typeof(raw_mission) == TYPE_DICTIONARY:
			result.append(raw_mission)
	return result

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

## RPG-каталоги: контракт «только чтение» (возвращается живой кэш без глубокой
## копии — каталоги ~8.8 МиБ, копия на каждый вызов недопустима по памяти/времени;
## так было и до этапа 1). Вызывающие не мутируют результат.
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

func _get_rpg_catalogs() -> Dictionary:
	var loaded: Variant = content_registry.legacy_data("rpg_catalogs")
	return loaded if typeof(loaded) == TYPE_DICTIONARY else {}

func _ensure_guild_activities() -> void:
	if not guild_activities.is_empty():
		return
	var loaded: Variant = content_registry.legacy_data("guild_activities")
	if typeof(loaded) != TYPE_ARRAY or (loaded as Array).is_empty():
		return
	guild_activities.clear()
	for raw_activity in (loaded as Array):
		if typeof(raw_activity) == TYPE_DICTIONARY:
			guild_activities.append(raw_activity)

# Новая игра (этап H1; docs/AUTHORED_HEROES.md): ровно один герой — случайный
# герой из НАСТРАИВАЕМОГО стартового пула авторских героев
# (content/heroes/starter_pool.json). Выбор детерминирован по seed новой игры
# (SeedPolicy.starter_pool_index): при пуле из 1 героя — всегда он, при 2+ —
# разные seed дают разных героев. HeroGenerator для новых игр не используется
# (остаётся для инструментов/тестов/совместимости старых сохранений).
# Seed выбирается случайно (или инъектируется через `new_game_seed` для
# тестов/симуляторов) и сохраняется в сейве (`starter_seed`).
func _create_starting_party() -> void:
	heroes.clear()
	var used_seed := _generate_new_game_seed()
	# Инъектированный seed потребляется один раз (фактический сохраняется в starter_seed).
	new_game_seed = 0
	var starter_hero := _pick_authored_starter(used_seed)
	if starter_hero.is_empty():
		# Последний рубеж (авторский контент недоступен): минимальная валидная
		# запись героя без RPG-блока; это не случайно сгенерированный герой.
		starter_hero = SaveApplier.make_hero("hero_00000001", "Путник", "Воин", 100, 12, 5)
		starter_hero["rarity"] = "N"
		starter_hero["life"] = _life_model.default_life()
		# Маркер нового авторского старта (не процедурная генерация): сохраняет
		# запрет генерации в ростер (train_resident_class) до решения владельца.
		starter_hero["content_source"] = "authored_fallback"
	heroes.append(starter_hero)
	starter_seed = used_seed
	solo_start = true

# Выбор стартового героя из стартового пула по seed новой игры.
func _pick_authored_starter(seed_value: int) -> Dictionary:
	var pool_ids := get_authored_starter_pool_ids()
	if pool_ids.is_empty():
		push_warning("Authored starter pool unavailable: using minimal fallback starter.")
		return {}
	var hero_id: String = hero_content_loader.select_starter_hero_id(pool_ids, seed_value)
	if hero_id.is_empty():
		return {}
	var starter := _load_authored_hero_runtime(hero_id)
	if starter.is_empty():
		push_warning("Authored starter '%s' unavailable: using minimal fallback starter." % hero_id)
	return starter

## Настраиваемый стартовый пул авторских героев: content/heroes/starter_pool.json
## (через ContentRegistry.get_index("heroes", "starter_pool")). Пустой список,
## если пул недоступен или некорректен (ошибка фиксируется в ContentRegistry).
## Runtime-фильтр: дубликаты id пропускаются, неизвестные индексу герои
## отбрасываются с предупреждением (валидатор ловит их заранее), чтобы
## повреждённый пул не приводил к fallback при наличии валидных героев.
func get_authored_starter_pool_ids() -> Array[String]:
	var result: Array[String] = []
	var pool_index: Dictionary = content_registry.get_index("heroes", "starter_pool")
	var raw_heroes: Variant = pool_index.get("heroes", null)
	if typeof(raw_heroes) != TYPE_ARRAY:
		return result
	var seen := {}
	for raw_id in (raw_heroes as Array):
		if typeof(raw_id) != TYPE_STRING:
			continue
		var hero_id := String(raw_id).strip_edges()
		if hero_id.is_empty() or seen.has(hero_id):
			continue
		seen[hero_id] = true
		if not content_registry.has("heroes", hero_id):
			push_warning("Authored starter pool references unknown hero '%s'; skipped." % hero_id)
			continue
		result.append(hero_id)
	return result

# Конвертирует authored-героя content/heroes/<id>/hero.json в runtime-запись
# героя (id/name/class/rarity/hp/attack/defense/rpg/life/appearance).
func _load_authored_hero_runtime(hero_id: String) -> Dictionary:
	var normalized_id := hero_id.strip_edges()
	if normalized_id.is_empty() or not content_registry.has("heroes", normalized_id):
		return {}
	var entity: Dictionary = content_registry.get_entity("heroes", normalized_id)
	if entity.is_empty():
		return {}
	var converted: Dictionary = hero_content_loader.authored_hero_to_runtime(entity, content_registry.base_dir, _get_rpg_catalogs())
	if not bool(converted.get("ok", false)):
		push_warning("Authored hero '%s' is invalid: %s" % [normalized_id, String(converted.get("error", ""))])
		return {}
	var hero: Variant = converted.get("hero", {})
	return hero if typeof(hero) == TYPE_DICTIONARY else {}

## Этап 52: нужно ли апгрейдить загруженное сохранение по политике V2.
## Истина только для непустого состава героев, в котором НЕТ ни одного
## authored-героя (content/heroes: magnus и т.п.): legacy h001–h005 и
## сгенерированные hero_* не считаются авторскими. Если authored-контент
## недоступен (пустой индекс), политика не применяется (безопасно).
func needs_pre_v2_upgrade(loaded: Dictionary) -> bool:
	var authored_ids := {}
	for raw_id in content_registry.list_ids("heroes"):
		var id_text := String(raw_id).strip_edges()
		if not id_text.is_empty():
			authored_ids[id_text] = true
	if authored_ids.is_empty():
		return false
	var raw_heroes: Variant = loaded.get("heroes", [])
	if typeof(raw_heroes) != TYPE_ARRAY or (raw_heroes as Array).is_empty():
		return false
	for source in [raw_heroes, loaded.get("reserve", [])]:
		if typeof(source) != TYPE_ARRAY:
			continue
		for entry in (source as Array):
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var hero: Dictionary = entry
			var hero_id := String(hero.get("id", "")).strip_edges()
			if authored_ids.has(hero_id):
				return false
			# Аудит H-1: герой, созданный V2-стартом (в т.ч. fallback-стартер
			# «авторский старт недоступен»), — маркер уже V2-игры, повторный
			# апгрейд/архив на каждом запуске недопустим.
			if String(hero.get("content_source", "")).strip_edges() in ["authored", "authored_fallback"]:
				return false
	return true

func _combine_notices(first: String, second: String) -> String:
	var a := first.strip_edges()
	var b := second.strip_edges()
	if a.is_empty():
		return b
	if b.is_empty():
		return a
	return a + "\n" + b

## Id героев authored-контента (content/heroes/*), пустой массив при
## недоступном контенте.
func get_authored_hero_ids() -> Array[String]:
	var result: Array[String] = []
	for raw_id in content_registry.list_ids("heroes"):
		var id_text := String(raw_id).strip_edges()
		if not id_text.is_empty() and not result.has(id_text):
			result.append(id_text)
	return result

## Путь к кадру анимации authored-героя из манифеста (для арены/хаба:
## `idle`, кадр 0 и т.п.). "" — для legacy-героя/недоступного кадра.
func get_authored_hero_sprite_path(hero_id: String, animation: String = "idle", frame_index: int = 0) -> String:
	var normalized_id := hero_id.strip_edges()
	if normalized_id.is_empty():
		return ""
	if not _authored_view_cache.has(normalized_id):
		get_authored_hero_view(normalized_id)
	if not _authored_view_cache.has(normalized_id):
		return ""
	var cached_view: Variant = _authored_view_cache[normalized_id]
	if typeof(cached_view) != TYPE_DICTIONARY:
		return ""
	var view: Dictionary = cached_view
	var raw_animations: Variant = view.get("animations", {})
	if typeof(raw_animations) != TYPE_DICTIONARY:
		return ""
	var raw_anim: Variant = (raw_animations as Dictionary).get(animation, null)
	if typeof(raw_anim) != TYPE_DICTIONARY:
		return ""
	var raw_frames: Variant = (raw_anim as Dictionary).get("frames", [])
	if typeof(raw_frames) != TYPE_ARRAY or (raw_frames as Array).is_empty():
		return ""
	var frames: Array = raw_frames
	var index := clampi(frame_index, 0, frames.size() - 1)
	return String(frames[index]).strip_edges()

## View-модель авторского героя для UI: identity-пути, манифест анимаций
## (fps/loop/кадры/события), подписи диалогов. Пути разрешены infrastructure-
## загрузчиком относительно content base_dir. Пустой словарь — герой не
## authored (legacy h001..h005, g101..g119, сгенерированные hero_<hex>).
func get_authored_hero_view(hero_id: String) -> Dictionary:
	var normalized_id := hero_id.strip_edges()
	if normalized_id.is_empty():
		return {}
	if _authored_view_cache.has(normalized_id):
		var cached: Variant = _authored_view_cache[normalized_id]
		return (cached as Dictionary).duplicate(true) if typeof(cached) == TYPE_DICTIONARY else {}
	if not content_registry.has("heroes", normalized_id):
		return {}
	var entity: Dictionary = content_registry.get_entity("heroes", normalized_id)
	if entity.is_empty():
		return {}
	var view: Dictionary = hero_content_loader.build_authored_hero_view(entity, content_registry.base_dir)
	if not bool(view.get("available", false)):
		return {}
	_authored_view_cache[normalized_id] = view.duplicate(true)
	return view

## View-модели авторских героев {hero_id: view} только для authored-героев из
## переданного списка id (identity, анимации по манифесту; для UI/витрины).
func get_authored_views(hero_ids: Array) -> Dictionary:
	var result := {}
	for raw_id in hero_ids:
		if typeof(raw_id) != TYPE_STRING:
			continue
		var normalized_id := String(raw_id).strip_edges()
		if normalized_id.is_empty() or result.has(normalized_id):
			continue
		var view := get_authored_hero_view(normalized_id)
		if not view.is_empty():
			result[normalized_id] = view
	return result

## Карта identity-ассетов {hero_id: {portrait, card, full_art, icon}} только для
## авторских героев из переданного списка id (для карточек/панелей UI).
func get_authored_identity_map(hero_ids: Array) -> Dictionary:
	var result := {}
	for raw_id in hero_ids:
		if typeof(raw_id) != TYPE_STRING:
			continue
		var normalized_id := String(raw_id).strip_edges()
		if normalized_id.is_empty() or result.has(normalized_id):
			continue
		var view := get_authored_hero_view(normalized_id)
		if view.is_empty():
			continue
		var raw_identity: Variant = view.get("identity", null)
		if typeof(raw_identity) == TYPE_DICTIONARY:
			result[normalized_id] = (raw_identity as Dictionary).duplicate(true)
	return result

func _generate_new_game_seed() -> int:
	if new_game_seed != 0:
		var forced := absi(new_game_seed) & 0x7fffffff
		return forced if forced != 0 else 1
	# Единственное место с энтропией: явное создание новой игры (результат
	# сохраняется в starter_seed, из него выводится world_seed).
	return SeedPolicy.new_game_entropy_seed(int(Time.get_ticks_usec()), int(randi()), int(randi()))

func _get_hero_generator_config() -> Dictionary:
	var loaded: Variant = content_registry.legacy_data("hero_generator_config")
	return loaded if typeof(loaded) == TYPE_DICTIONARY else {}

# --- Мир и исследование (этап 2A) ---------------------------------------------

## Загружает нормализованную модель локации через FloorContentLoader
## (ContentRegistry -> floors/<floor_id>). Возвращает {ok, errors, model}.
## Успешная модель кэшируется на сессию (копия наружу); ошибки не кэшируются.
func load_world_model(floor_id: String) -> Dictionary:
	var key := floor_id.strip_edges()
	if not key.is_empty() and _world_model_cache.has(key):
		return {"ok": true, "errors": [], "model": (_world_model_cache[key] as Dictionary).duplicate(true)}
	# Этап 52 (hotfix Android/export): в экспортированной сборке (APK/PCK) PNG
	# контента лежат только импортированными ресурсами (.ctex/.import), исходных
	# PNG нет — проверки наличия файлов (check_files=true) там всегда падали и
	# мир не открывался. В template-сборке runtime строит модель без файловых
	# проверок (JSON/структура валидируются, сцена проверяется WorldScreen,
	# текстуры грузятся через ResourceLoader/AssetLibrary); в редакторе/на
	# десктопе и в тестах сохраняются строгие проверки (fallback на меню при
	# ошибке контента). Полная файловая валидация — validate_content.gd/тесты.
	var result: Dictionary = floor_content_adapter.load_floor(content_registry, key, {"check_files": use_strict_content_file_checks})
	if bool(result.get("ok", false)) and typeof(result.get("model", null)) == TYPE_DICTIONARY:
		_world_model_cache[key] = (result.get("model", {}) as Dictionary).duplicate(true)
	return result

## Id локаций/этажей, доступных в контенте (отсортировано).
func get_world_floor_ids() -> PackedStringArray:
	return content_registry.list_ids("floors")

# --- Сохранение v3: секции состояния мира/нарратива/презентации (этап 3) ------

## Текущая версия контента из ContentRegistry (fallback "0.0.0" без контента).
func current_content_version() -> String:
	var version := ""
	if content_registry != null and content_registry.has_method("content_version"):
		version = String(content_registry.content_version()).strip_edges()
	if version.is_empty():
		version = SaveMigrations.DEFAULT_CONTENT_VERSION
	return version

func _section_with_defaults(raw: Variant, defaults: Dictionary) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return defaults.duplicate(true)
	var result: Dictionary = (raw as Dictionary).duplicate(true)
	for key in defaults.keys():
		if not result.has(key):
			result[key] = defaults[key]
	return result.duplicate(true)

func get_exploration_state() -> Dictionary:
	return exploration_state.duplicate(true)

func get_narrative_state() -> Dictionary:
	return narrative_state.duplicate(true)

func get_npcs_state() -> Dictionary:
	return npcs_state.duplicate(true)

func get_presentation_state() -> Dictionary:
	return presentation_state.duplicate(true)

func _load_world_ledgers_from_exploration() -> void:
	_world_reward_claims.clear()
	_world_encounter_clears.clear()
	world_items.clear()
	var raw_claims: Variant = exploration_state.get("reward_claims", {})
	if typeof(raw_claims) == TYPE_DICTIONARY:
		for key in (raw_claims as Dictionary).keys():
			if typeof((raw_claims as Dictionary)[key]) == TYPE_BOOL and bool((raw_claims as Dictionary)[key]):
				_world_reward_claims[String(key)] = true
	var raw_done: Variant = exploration_state.get("encounters_done", [])
	if typeof(raw_done) == TYPE_ARRAY:
		for raw_ref in (raw_done as Array):
			var ref := String(raw_ref).strip_edges()
			if not ref.is_empty():
				_world_encounter_clears[ref] = true
	var raw_encounters: Variant = exploration_state.get("encounters", {})
	if typeof(raw_encounters) == TYPE_DICTIONARY:
		for key in (raw_encounters as Dictionary).keys():
			var entry: Variant = (raw_encounters as Dictionary)[key]
			if typeof(entry) == TYPE_DICTIONARY and bool((entry as Dictionary).get("cleared", false)):
				_world_encounter_clears[String(key)] = true
	var raw_items: Variant = exploration_state.get("world_items", {})
	if typeof(raw_items) == TYPE_DICTIONARY:
		for key in (raw_items as Dictionary).keys():
			if typeof((raw_items as Dictionary)[key]) == TYPE_DICTIONARY:
				world_items[String(key)] = ((raw_items as Dictionary)[key] as Dictionary).duplicate(true)
	_refresh_exploration_ledger_state()

func _refresh_exploration_ledger_state() -> void:
	if typeof(exploration_state) != TYPE_DICTIONARY or (exploration_state as Dictionary).is_empty():
		exploration_state = SaveMigrations.default_exploration_state()
	var defaults := SaveMigrations.default_exploration_state()
	for key in defaults.keys():
		if not exploration_state.has(key):
			exploration_state[key] = defaults[key]
	var claims := {}
	for key in _world_reward_claims.keys():
		if bool(_world_reward_claims[key]):
			claims[String(key)] = true
	exploration_state["reward_claims"] = claims
	var items := {}
	for key in world_items.keys():
		if typeof(world_items[key]) == TYPE_DICTIONARY:
			items[String(key)] = (world_items[key] as Dictionary).duplicate(true)
	exploration_state["world_items"] = items
	var done_map := {}
	for key in _world_encounter_clears.keys():
		if bool(_world_encounter_clears[key]):
			done_map[String(key)] = true
	var encounters_section: Variant = exploration_state.get("encounters", {})
	if typeof(encounters_section) == TYPE_DICTIONARY:
		for key in (encounters_section as Dictionary).keys():
			var entry: Variant = (encounters_section as Dictionary)[key]
			if typeof(entry) == TYPE_DICTIONARY and bool((entry as Dictionary).get("cleared", false)):
				done_map[String(key)] = true
	var done_list: Array = done_map.keys()
	done_list.sort()
	exploration_state["encounters_done"] = done_list

## Локация для продолжения: сохранённый exploration.location_ref, если он есть
## в контенте; "" → новая игра/неизвестная локация (лагерь по умолчанию).
func get_world_resume_floor_id() -> String:
	var loc_ref := ""
	if typeof(exploration_state) == TYPE_DICTIONARY:
		loc_ref = String(exploration_state.get("location_ref", "")).strip_edges()
	if not loc_ref.begins_with("floors/"):
		return ""
	var floor_id := loc_ref.substr(7).strip_edges()
	if floor_id.is_empty():
		return ""
	var available := get_world_floor_ids()
	if not available.has(floor_id):
		return ""
	return floor_id

## Сводка сохранённой точки продолжения ({} если сохранённая локация недоступна).
func get_world_resume_info() -> Dictionary:
	var floor_id := get_world_resume_floor_id()
	if floor_id.is_empty():
		return {}
	var floor_ref := "floors/%s" % floor_id
	if typeof(exploration_state) != TYPE_DICTIONARY or String(exploration_state.get("location_ref", "")).strip_edges() != floor_ref:
		return {}
	var info := {
		"floor_id": floor_id,
		"location_ref": floor_ref,
		"room_ref": String(exploration_state.get("room_ref", "")).strip_edges(),
		"facing": String(exploration_state.get("facing", "down")).strip_edges(),
		"leader_hero_id": String(exploration_state.get("leader_hero_id", "")).strip_edges()
	}
	var raw_pos: Variant = exploration_state.get("position", {})
	if typeof(raw_pos) == TYPE_DICTIONARY:
		info["position"] = Vector2(float((raw_pos as Dictionary).get("x", 0.0)), float((raw_pos as Dictionary).get("y", 0.0)))
	else:
		info["position"] = Vector2.ZERO
	return info

## Восстанавливает сохранённое состояние исследования в сервис этажа
## (flags/rooms/objects/encounters/triggers/discovered + npcs) и, если это
## сохранённая текущая локация и не задан явный spawn_id, комнату/позицию.
func restore_exploration_into_service(service, floor_id: String, spawn_id: String = "") -> Dictionary:
	if service == null or not service.has_method("restore_persisted_state"):
		return {"ok": false, "reason": "no_service", "restored": {}, "restored_position": false, "room_id": "", "entered_room": false}
	var floor := floor_id.strip_edges()
	var state_copy := _section_with_defaults(exploration_state, SaveMigrations.default_exploration_state())
	var state_result: Dictionary = service.restore_persisted_state(state_copy, npcs_state.duplicate(true))
	var info := {
		"ok": bool(state_result.get("ok", false)),
		"reason": String(state_result.get("reason", "")),
		"restored": state_result.get("restored", {}),
		"restored_position": false,
		"room_id": "",
		"entered_room": false
	}
	if not bool(info["ok"]):
		return info
	var floor_ref := "floors/%s" % floor
	var loc_ref := String(exploration_state.get("location_ref", "")).strip_edges()
	if spawn_id.strip_edges().is_empty() and loc_ref == floor_ref:
		var room_ref := String(exploration_state.get("room_ref", "")).strip_edges()
		var rooms_prefix := floor_ref + "/rooms/"
		var room_id := ""
		if room_ref.begins_with(rooms_prefix):
			room_id = room_ref.substr(rooms_prefix.length()).strip_edges()
		info["room_id"] = room_id
		if not room_id.is_empty():
			var pos := Vector2.ZERO
			var raw_pos: Variant = exploration_state.get("position", {})
			if typeof(raw_pos) == TYPE_DICTIONARY:
				pos = Vector2(float((raw_pos as Dictionary).get("x", 0.0)), float((raw_pos as Dictionary).get("y", 0.0)))
			var facing := String(exploration_state.get("facing", "down")).strip_edges()
			if service.restore_position(room_id, pos, facing):
				info["restored_position"] = true
			else:
				var entered: Dictionary = service.enter_room(room_id, "")
				info["entered_room"] = bool(entered.get("ok", false))
	return info

## Переносит живое состояние исследования (snapshot_state сервиса) в каноническую
## секцию exploration текущей сессии (этап 3). Ключи — канонические ссылки:
## floors/<floor>/rooms/<id>, /objects/<persistence_id>, /encounters/<id>,
## /triggers/<id>; флаги — общие; NPC met/talk_count → секция npcs.
func capture_exploration(snapshot: Dictionary, floor_id: String, leader_hero_id: String = "") -> void:
	if typeof(exploration_state) != TYPE_DICTIONARY or (exploration_state as Dictionary).is_empty():
		exploration_state = SaveMigrations.default_exploration_state()
	var defaults := SaveMigrations.default_exploration_state()
	for key in defaults.keys():
		if not exploration_state.has(key):
			exploration_state[key] = defaults[key]
	var floor := floor_id.strip_edges()
	if floor.is_empty():
		var loc_hint := String(snapshot.get("location_ref", "")).strip_edges()
		if loc_hint.begins_with("floors/"):
			floor = loc_hint.substr(7).strip_edges()
	if floor.is_empty():
		return
	var floor_ref := "floors/%s" % floor
	exploration_state["location_ref"] = floor_ref
	var snapshot_room_ref := String(snapshot.get("room_ref", "")).strip_edges()
	if not snapshot_room_ref.is_empty():
		exploration_state["room_ref"] = snapshot_room_ref
	var snapshot_position: Variant = snapshot.get("position", null)
	if typeof(snapshot_position) == TYPE_DICTIONARY:
		exploration_state["position"] = {
			"x": float((snapshot_position as Dictionary).get("x", 0.0)),
			"y": float((snapshot_position as Dictionary).get("y", 0.0))
		}
	var snapshot_facing := String(snapshot.get("facing", "")).strip_edges()
	if FACINGS_FOR_SAVE.has(snapshot_facing):
		exploration_state["facing"] = snapshot_facing
	var leader := leader_hero_id.strip_edges()
	if not leader.is_empty():
		exploration_state["leader_hero_id"] = leader
	elif String(exploration_state.get("leader_hero_id", "")).strip_edges().is_empty() and not heroes.is_empty():
		exploration_state["leader_hero_id"] = String((heroes[0] as Dictionary).get("id", "")).strip_edges()
	var visited_locations: Array = exploration_state["visited_locations"] if typeof(exploration_state["visited_locations"]) == TYPE_ARRAY else []
	if not visited_locations.has(floor_ref):
		visited_locations.append(floor_ref)
	exploration_state["visited_locations"] = visited_locations
	var flags_section: Dictionary = exploration_state["flags"] if typeof(exploration_state["flags"]) == TYPE_DICTIONARY else {}
	var snapshot_flags: Variant = snapshot.get("flags", {})
	if typeof(snapshot_flags) == TYPE_DICTIONARY:
		for raw_flag in (snapshot_flags as Dictionary).keys():
			if typeof((snapshot_flags as Dictionary)[raw_flag]) == TYPE_BOOL and bool((snapshot_flags as Dictionary)[raw_flag]):
				var flag_text := String(raw_flag).strip_edges()
				if not flag_text.is_empty():
					flags_section[flag_text] = true
	exploration_state["flags"] = flags_section
	var rooms_section: Dictionary = exploration_state["rooms"] if typeof(exploration_state["rooms"]) == TYPE_DICTIONARY else {}
	var snapshot_rooms: Variant = snapshot.get("rooms", {})
	if typeof(snapshot_rooms) == TYPE_DICTIONARY:
		for raw_room_id in (snapshot_rooms as Dictionary).keys():
			var room_id := String(raw_room_id).strip_edges()
			if room_id.is_empty():
				continue
			var raw_room_entry: Variant = (snapshot_rooms as Dictionary)[raw_room_id]
			var visited := true
			var cleared := false
			if typeof(raw_room_entry) == TYPE_DICTIONARY:
				visited = bool((raw_room_entry as Dictionary).get("visited", true))
				cleared = bool((raw_room_entry as Dictionary).get("cleared", false))
			rooms_section["%s/rooms/%s" % [floor_ref, room_id]] = {"visited": visited, "cleared": cleared}
	exploration_state["rooms"] = rooms_section
	var objects_section: Dictionary = exploration_state["objects"] if typeof(exploration_state["objects"]) == TYPE_DICTIONARY else {}
	var snapshot_objects: Variant = snapshot.get("objects", {})
	if typeof(snapshot_objects) == TYPE_DICTIONARY:
		for raw_pid in (snapshot_objects as Dictionary).keys():
			var pid := String(raw_pid).strip_edges()
			if pid.is_empty():
				continue
			var raw_piece: Variant = (snapshot_objects as Dictionary)[raw_pid]
			if typeof(raw_piece) != TYPE_DICTIONARY:
				continue
			var piece: Dictionary = raw_piece
			var state_text := String(piece.get("state", "")).strip_edges()
			var interactions := maxi(0, int(piece.get("interactions", 0)))
			if pid.find("/npcs/") >= 0:
				var previous_npc := {}
				if typeof(npcs_state.get(pid, null)) == TYPE_DICTIONARY:
					previous_npc = (npcs_state[pid] as Dictionary).duplicate(true)
				var previous_count := maxi(0, int(previous_npc.get("talk_count", 0)))
				npcs_state[pid] = {"met": true, "talk_count": maxi(previous_count, interactions)}
			elif pid.find("/objects/") >= 0:
				var consumed := false
				if typeof(objects_section.get(pid, null)) == TYPE_DICTIONARY:
					consumed = bool((objects_section[pid] as Dictionary).get("consumed", false))
				objects_section[pid] = {"state": state_text, "interactions": interactions, "consumed": consumed}
	exploration_state["objects"] = objects_section
	var triggers_section: Dictionary = exploration_state["triggers"] if typeof(exploration_state["triggers"]) == TYPE_DICTIONARY else {}
	var snapshot_triggers: Variant = snapshot.get("triggers", {})
	# Синхронизация триггеров этапа: снятые в домене (например, освобождённый
	# триггер встречи после поражения) удаляются из секции, активные — пишутся.
	var triggers_prefix := "%s/triggers/" % floor_ref
	var snapshot_true := {}
	if typeof(snapshot_triggers) == TYPE_DICTIONARY:
		for raw_trigger_id in (snapshot_triggers as Dictionary).keys():
			if typeof((snapshot_triggers as Dictionary)[raw_trigger_id]) != TYPE_BOOL or not bool((snapshot_triggers as Dictionary)[raw_trigger_id]):
				continue
			var trigger_id := String(raw_trigger_id).strip_edges()
			if not trigger_id.is_empty():
				snapshot_true[trigger_id] = true
	for existing_key in triggers_section.keys():
		var key_text := String(existing_key)
		if key_text.begins_with(triggers_prefix):
			var existing_id := key_text.substr(triggers_prefix.length())
			if not snapshot_true.has(existing_id):
				triggers_section.erase(existing_key)
	for raw_trigger_id in snapshot_true.keys():
		triggers_section["%s%s" % [triggers_prefix, String(raw_trigger_id)]] = true
	exploration_state["triggers"] = triggers_section
	var encounters_section_capture: Dictionary = exploration_state["encounters"] if typeof(exploration_state["encounters"]) == TYPE_DICTIONARY else {}
	var snapshot_encounters: Variant = snapshot.get("encounters", {})
	if typeof(snapshot_encounters) == TYPE_DICTIONARY:
		for raw_encounter_id in (snapshot_encounters as Dictionary).keys():
			var encounter_id := String(raw_encounter_id).strip_edges()
			if encounter_id.is_empty():
				continue
			var raw_enc_entry: Variant = (snapshot_encounters as Dictionary)[raw_encounter_id]
			if typeof(raw_enc_entry) != TYPE_DICTIONARY:
				continue
			var enc_entry: Dictionary = raw_enc_entry
			var enc_ref := "%s/encounters/%s" % [floor_ref, encounter_id]
			var previous_enc := {}
			if typeof(encounters_section_capture.get(enc_ref, null)) == TYPE_DICTIONARY:
				previous_enc = (encounters_section_capture[enc_ref] as Dictionary).duplicate(true)
			var session_cleared := _world_encounter_clears.has(enc_ref)
			var cleared_value := bool(enc_entry.get("cleared", false)) or bool(previous_enc.get("cleared", false)) or session_cleared
			# Незавершённая встреча не должна сохранять stale triggered=true
			# (иначе после загрузки одноразовый триггер навсегда блокирует повтор).
			var triggered_value := cleared_value if cleared_value else bool(enc_entry.get("triggered", false))
			var trigger_ref_value := String(enc_entry.get("trigger_ref", "")).strip_edges()
			if trigger_ref_value.is_empty():
				trigger_ref_value = String(previous_enc.get("trigger_ref", "")).strip_edges()
			var captured_entry := {"triggered": triggered_value, "cleared": cleared_value, "trigger_ref": trigger_ref_value}
			# Этап 4: счётчик попыток (аддитивное поле v3) сохраняется при
			# синхронизации снимка домена, чтобы retry после поражения менял seed.
			var attempts_value := maxi(0, int(previous_enc.get("attempts", 0)))
			if enc_entry.has("attempts"):
				attempts_value = maxi(attempts_value, maxi(0, int(enc_entry.get("attempts", 0))))
			if attempts_value > 0:
				captured_entry["attempts"] = attempts_value
			encounters_section_capture[enc_ref] = captured_entry
	exploration_state["encounters"] = encounters_section_capture
	var discovered_section: Dictionary = exploration_state["discovered"] if typeof(exploration_state["discovered"]) == TYPE_DICTIONARY else {}
	var snapshot_discovered: Variant = snapshot.get("discovered", {})
	if typeof(snapshot_discovered) == TYPE_DICTIONARY:
		for raw_room_ref in (snapshot_discovered as Dictionary).keys():
			if typeof((snapshot_discovered as Dictionary)[raw_room_ref]) == TYPE_BOOL and bool((snapshot_discovered as Dictionary)[raw_room_ref]):
				var room_ref_key := String(raw_room_ref).strip_edges()
				if not room_ref_key.is_empty():
					discovered_section[room_ref_key] = true
	exploration_state["discovered"] = discovered_section
	_refresh_exploration_ledger_state()

# --- Существа (этап 2B) ---------------------------------------------------------

## Загружает нормализованную модель существа (CreatureContentLoader). {ok, errors, model}.
func load_creature_model(creature_id: String) -> Dictionary:
	var key := creature_id.strip_edges()
	if not key.is_empty() and _creature_model_cache.has(key):
		return {"ok": true, "errors": [], "model": (_creature_model_cache[key] as Dictionary).duplicate(true)}
	# Этап 52: runtime без файловых проверок сырых PNG (см. load_world_model и
	# hotfix Android/export); JSON существ в PCK включены, спрайты — импортом.
	var result: Dictionary = creature_content_adapter.load_creature(content_registry, key, {"check_files": use_strict_content_file_checks})
	if bool(result.get("ok", false)) and typeof(result.get("model", null)) == TYPE_DICTIONARY:
		_creature_model_cache[key] = (result.get("model", {}) as Dictionary).duplicate(true)
	return result

## Id существ, доступных в контенте (отсортировано).
func get_creature_ids() -> PackedStringArray:
	return content_registry.list_ids("creatures")

# --- Награды/встречи мира (этап 2B; in-memory, персистентность — этап 3) --------

func _parse_floor_sub_ref(ref_value: String, section: String) -> Dictionary:
	var normalized := ref_value.strip_edges()
	var parts := normalized.split("/", true)
	if parts.size() != 4 or String(parts[0]) != "floors" or String(parts[2]) != section:
		return {}
	var floor_id := String(parts[1]).strip_edges()
	var entry_id := String(parts[3]).strip_edges()
	if floor_id.is_empty() or entry_id.is_empty():
		return {}
	return {"ref": normalized, "floor_id": floor_id, "id": entry_id}

func _first_model_error(model_result: Dictionary) -> String:
	var raw_errors: Variant = model_result.get("errors", [])
	if typeof(raw_errors) == TYPE_ARRAY and not (raw_errors as Array).is_empty():
		var first: Variant = (raw_errors as Array)[0]
		if typeof(first) == TYPE_DICTIONARY:
			return String((first as Dictionary).get("message", "Ошибка контента"))
	return "Модель этажа недоступна"

# --- Этап N3b: забеги этажей, звёзды, первое/повторное прохождение ----------------

## Конфигурация забегов/повторов из data/zov_economy.json → floor_runs (с
## дефолтами при отсутствии секции: старые/тестовые конфиги).
func _heroes_total_xp() -> int:
	var total := 0
	for raw_hero in heroes:
		if typeof(raw_hero) == TYPE_DICTIONARY:
			total += maxi(0, int((raw_hero as Dictionary).get("xp", 0)))
	return total

func _floor_runs_config() -> Dictionary:
	var economy := _get_zov_economy()
	var raw: Variant = economy.get("floor_runs", null) if typeof(economy) == TYPE_DICTIONARY else null
	if typeof(raw) == TYPE_DICTIONARY:
		var source: Dictionary = raw
		var categories: Array = ["book", "equipment"]
		var raw_categories: Variant = source.get("unique_item_categories", null)
		if typeof(raw_categories) == TYPE_ARRAY:
			categories = []
			for raw_category in (raw_categories as Array):
				var category := String(raw_category).strip_edges()
				if not category.is_empty() and not categories.has(category):
					categories.append(category)
		return {
			"repeat_gold": maxi(0, int(source.get("repeat_gold", 25))),
			"unique_item_repeat_gold": maxi(0, int(source.get("unique_item_repeat_gold", 50))),
			"unique_item_categories": categories,
			"auto_report_max_ticks": maxi(100, int(source.get("auto_report_max_ticks", 90000)))
		}
	return {"repeat_gold": 25, "unique_item_repeat_gold": 50, "unique_item_categories": ["book", "equipment"], "auto_report_max_ticks": 90000}

## Печати Зова за повторное прохождение этажа (zov_economy.seals.floor_repeat_reward).
func _repeat_seals_reward() -> int:
	var seals_config := _zov_seals_config()
	return maxi(0, int(seals_config.get("floor_repeat_reward", 0)))

func _ensure_floor_progress_state() -> void:
	if typeof(floor_progress_state) != TYPE_DICTIONARY or (floor_progress_state as Dictionary).is_empty():
		floor_progress_state = SaveMigrations.default_floor_progress_state()
	var defaults := SaveMigrations.default_floor_progress_state()
	for key in defaults.keys():
		if not floor_progress_state.has(key):
			floor_progress_state[key] = defaults[key]
	if typeof(floor_progress_state.get("floors", null)) != TYPE_DICTIONARY:
		floor_progress_state["floors"] = {}
	if typeof(floor_progress_state.get("last_report", null)) != TYPE_DICTIONARY:
		floor_progress_state["last_report"] = {}

## Запись меты этажа внутри floor_progress_state (живая ссылка при create=true).
func _floor_meta_map(floor_id: String, create: bool = true) -> Dictionary:
	_ensure_floor_progress_state()
	var floors: Dictionary = floor_progress_state["floors"]
	var key := floor_id.strip_edges()
	if key.is_empty():
		return {}
	if not floors.has(key):
		if not create:
			return {}
		floors[key] = FloorRunRules.empty_floor_entry()
		return floors[key]
	if not create:
		# Чтение не мутирует состояние сессии (без normalize-записи в floors).
		return FloorRunRules.normalize_floor_entry(floors[key])
	floors[key] = FloorRunRules.normalize_floor_entry(floors[key])
	return floors[key]

func _floor_best_stars(floor_id: String) -> int:
	var entry := get_floor_progress_entry(floor_id)
	return int(entry.get("best_stars", 0))

## Миграция прогресса старых сейвов (v2/v3 без floor_progress): если этаж уже
## завершён по флагам (clear-флаги/floor_cleared/guardian_defeated) —
## first_clear=true, clears>=1, best_stars>=1 (пересчёт по флагам/комнатам).
func _migrate_legacy_floor_progress() -> void:
	_ensure_floor_progress_state()
	var floors: Dictionary = floor_progress_state["floors"]
	var normalized_floors := {}
	for raw_key in floors.keys():
		var floor_key := String(raw_key).strip_edges()
		if floor_key.is_empty():
			continue
		normalized_floors[floor_key] = FloorRunRules.normalize_floor_entry(floors[raw_key])
	for raw_floor_id in get_world_floor_ids():
		var floor_id := String(raw_floor_id).strip_edges()
		if floor_id.is_empty() or floor_id == "camp_foothold" or is_tutorial_floor(floor_id):
			continue
		var model_result: Dictionary = load_world_model(floor_id)
		if not bool(model_result.get("ok", false)):
			continue
		var model: Dictionary = model_result.get("model", {}) if typeof(model_result.get("model", null)) == TYPE_DICTIONARY else {}
		if not FloorRunRules.is_tower_floor(floor_id, model):
			continue
		# Важно: legacy-восстановление применяется ТОЛЬКО к отсутствующей записи
		# этажа (старый сейв без floor_progress для этого этажа). Уже существующая
		# запись (современный сейв, где забег начат/идёт) не мутируется по
		# generic-флагам: победа над Хранителем до активации печати не должна
		# превращаться в first_clear (иначе теряется уникальная награда первого
		# прохождения и ломается repeat-логика).
		if normalized_floors.has(floor_id):
			normalized_floors[floor_id] = FloorRunRules.normalize_floor_entry(normalized_floors[floor_id])
			continue
		var legacy_cleared := _legacy_floor_cleared(floor_id, model)
		if not legacy_cleared:
			continue
		var fresh := FloorRunRules.empty_floor_entry()
		fresh["first_clear"] = true
		fresh["clears"] = 1
		var flags_map: Dictionary = exploration_state.get("flags", {}) if typeof(exploration_state.get("flags", null)) == TYPE_DICTIONARY else {}
		var flags_for_stars: Dictionary = flags_map.duplicate(true)
		# Legacy-завершение могло быть зафиксировано generic-флагами
		# (floor_cleared/guardian_defeated) без clear-флага этажа — для расчёта
		# звёзд подставляем синтетический clear-флаг (в сейв не пишется).
		var has_clear_flag := false
		for raw_clear_flag in FloorRunRules.clear_flags(floor_id, model):
			if bool(flags_for_stars.get(String(raw_clear_flag), false)):
				has_clear_flag = true
				break
		if not has_clear_flag:
			flags_for_stars["%s_completed" % floor_id] = true
		var visited := FloorRunRules.visited_rooms_from_exploration(floor_id, exploration_state)
		var breakdown := FloorRunRules.stars_breakdown(floor_id, model, flags_for_stars, visited)
		var legacy_stars := maxi(1, int(breakdown.get("stars", 0)))
		fresh["best_stars"] = legacy_stars
		fresh["last_run"] = {"run_id": 0, "stars": legacy_stars, "cleared": true, "first_clear": true, "result": "completed"}
		normalized_floors[floor_id] = fresh
	floor_progress_state["floors"] = normalized_floors

func _legacy_floor_cleared(floor_id: String, model: Dictionary) -> bool:
	var flags_map: Variant = exploration_state.get("flags", {})
	if typeof(flags_map) != TYPE_DICTIONARY:
		return false
	var flags: Dictionary = flags_map
	for raw_flag in FloorRunRules.clear_flags(floor_id, model):
		if bool(flags.get(String(raw_flag), false)):
			return true
	for generic in ["floor_cleared", "guardian_defeated"]:
		if bool(flags.get(generic, false)):
			return true
	return false

## Копия меты всех этажей (floor_progress).
func get_floor_progress() -> Dictionary:
	_ensure_floor_progress_state()
	return floor_progress_state.duplicate(true)

func get_floor_progress_entry(floor_id: String) -> Dictionary:
	var meta := _floor_meta_map(floor_id, false)
	return FloorRunRules.normalize_floor_entry(meta) if not meta.is_empty() else FloorRunRules.empty_floor_entry()

## Активный забег ({} если нет): {floor_id, run_id}.
func get_active_floor_run() -> Dictionary:
	if typeof(exploration_state) != TYPE_DICTIONARY:
		return {}
	var floor_id := String(exploration_state.get("run_floor_id", "")).strip_edges()
	if floor_id.is_empty():
		return {}
	return {"floor_id": floor_id, "run_id": maxi(0, int(exploration_state.get("run_id", 0)))}

func has_active_floor_run(floor_id: String) -> bool:
	var active := get_active_floor_run()
	return not active.is_empty() and String(active.get("floor_id", "")) == floor_id.strip_edges()

## Сводка этажа для карты/UI/автоотчёта.
func get_floor_run_info(floor_id: String) -> Dictionary:
	var normalized := floor_id.strip_edges()
	var entry := get_floor_progress_entry(normalized)
	var active := get_active_floor_run()
	var active_here := not active.is_empty() and String(active.get("floor_id", "")) == normalized
	var any_active := not active.is_empty()
	var first_clear := bool(entry.get("first_clear", false))
	return {
		"floor_id": normalized,
		"first_clear": first_clear,
		"clears": int(entry.get("clears", 0)),
		"best_stars": int(entry.get("best_stars", 0)),
		"runs": int(entry.get("runs", 0)),
		"stars_text": FloorRunRules.stars_text(int(entry.get("best_stars", 0))),
		"active_run": active_here,
		"any_active_run": any_active,
		"active_floor_id": String(active.get("floor_id", "")),
		"active_run_id": int(active.get("run_id", 0)),
		"can_auto_report": first_clear and not any_active,
		"can_start_new_run": not active_here and not any_active,
		"last_run": (entry.get("last_run", {}) as Dictionary).duplicate(true) if typeof(entry.get("last_run", null)) == TYPE_DICTIONARY else {}
	}

## unlocked-механика: этаж N (floor_00N) открыт по прогрессу, если предыдущий
## этаж Башни пройден (first_clear). Для floor_001 — доступ по обучению
## (get_floor_access). Контент этажа при этом может отсутствовать («Скоро»).
func is_floor_progress_unlocked(floor_id: String) -> bool:
	var normalized := floor_id.strip_edges()
	if not normalized.begins_with("floor_"):
		return true
	var digits := normalized.substr(6)
	if digits.is_empty():
		return true
	for index in range(digits.length()):
		var code := digits.unicode_at(index)
		if code < 48 or code > 57:
			return true
	var ordinal := int(digits)
	if ordinal <= 1:
		return true
	var previous_id := "floor_%03d" % (ordinal - 1)
	return bool(get_floor_progress_entry(previous_id).get("first_clear", false))

## Начать новый забег этажа или продолжить активный. Возвращает
## {ok, action: "started"|"resumed"|"none", floor_id, floor_ref, run_id, first_clear}.
func begin_or_resume_floor_run(floor_id: String, model: Dictionary = {}) -> Dictionary:
	var normalized := floor_id.strip_edges()
	if normalized.is_empty():
		return {"ok": false, "reason": "bad_floor_id", "action": "none", "floor_id": "", "run_id": 0}
	if model.is_empty():
		var loaded: Dictionary = load_world_model(normalized)
		if bool(loaded.get("ok", false)) and typeof(loaded.get("model", null)) == TYPE_DICTIONARY:
			model = loaded.get("model", {})
	if not FloorRunRules.is_tower_floor(normalized, model):
		return {"ok": true, "reason": "", "action": "none", "floor_id": normalized, "floor_ref": "floors/%s" % normalized, "run_id": 0, "first_clear": bool(get_floor_progress_entry(normalized).get("first_clear", false))}
	if has_active_floor_run(normalized):
		return {"ok": true, "reason": "", "action": "resumed", "floor_id": normalized, "floor_ref": "floors/%s" % normalized, "run_id": int(exploration_state.get("run_id", 0)), "first_clear": bool(get_floor_progress_entry(normalized).get("first_clear", false))}
	# Одновременно активен только один забег: забег на другом этаже прерывается.
	var active := get_active_floor_run()
	if not active.is_empty():
		abort_floor_run(String(active.get("floor_id", "")), "superseded")
	return _start_new_floor_run(normalized, model)

func _start_new_floor_run(floor_id: String, model: Dictionary) -> Dictionary:
	_ensure_floor_progress_state()
	var meta := _floor_meta_map(floor_id, true)
	var next_counter := maxi(1, int(floor_progress_state.get("run_counter", 0)) + 1)
	floor_progress_state["run_counter"] = next_counter
	meta["runs"] = maxi(0, int(meta.get("runs", 0))) + 1
	(floor_progress_state["floors"] as Dictionary)[floor_id] = meta
	_reset_floor_run_state(floor_id, model)
	exploration_state["run_floor_id"] = floor_id
	# Базовая линия забега для итогового отчёта (дельты золота/Печатей/опыта/искр).
	exploration_state["run_baseline"] = {
		"gold": gold,
		"seals": zov_seals,
		"xp": _heroes_total_xp(),
		"sparks": _sparks_total()
	}
	var entry := _apply_floor_entry_point(floor_id, model)
	exploration_state["run_id"] = next_counter
	event_bus.publish("floor_run_started", {
		"floor_id": floor_id,
		"run_id": next_counter,
		"runs": int(meta["runs"]),
		"first_clear_before": bool(meta.get("first_clear", false)),
		"entry": entry.duplicate(true)
	})
	return {"ok": true, "reason": "", "action": "started", "floor_id": floor_id, "floor_ref": "floors/%s" % floor_id, "run_id": next_counter, "first_clear": bool(meta.get("first_clear", false)), "entry": entry}

## Сброс состояния забега этажа: комнаты/объекты/встречи/триггеры/флаги этажа/
## награды за забег/world-items-за-забег очищаются; мета (floor_progress, zov,
## жители/герои, награды первого прохождения, туториал, сюжетные флаги) — нет.
func _reset_floor_run_state(floor_id: String, model: Dictionary) -> void:
	if typeof(exploration_state) != TYPE_DICTIONARY or (exploration_state as Dictionary).is_empty():
		exploration_state = SaveMigrations.default_exploration_state()
	var defaults := SaveMigrations.default_exploration_state()
	for key in defaults.keys():
		if not exploration_state.has(key):
			exploration_state[key] = defaults[key]
	var floor_ref := "floors/%s" % floor_id
	var floor_flags := FloorRunRules.floor_run_flags(floor_id, model)
	var kept_flags := {}
	if typeof(exploration_state.get("flags", null)) == TYPE_DICTIONARY:
		for raw_flag in (exploration_state["flags"] as Dictionary).keys():
			var flag_text := String(raw_flag).strip_edges()
			if flag_text.is_empty():
				continue
			if not floor_flags.has(flag_text) and bool((exploration_state["flags"] as Dictionary)[raw_flag]):
				kept_flags[flag_text] = true
	exploration_state["flags"] = kept_flags
	var section_names := {"rooms": "rooms", "objects": "objects", "encounters": "encounters", "triggers": "triggers", "discovered": "rooms", "reward_claims": "rewards"}
	for section_key in section_names.keys():
		var section_name := String(section_names[section_key])
		var prefix := "%s/%s/" % [floor_ref, section_name]
		var section_value: Variant = exploration_state.get(section_key, {})
		var kept_section := {}
		if typeof(section_value) == TYPE_DICTIONARY:
			for raw_key in (section_value as Dictionary).keys():
				var key_text := String(raw_key).strip_edges()
				if not key_text.begins_with(prefix):
					kept_section[key_text] = (section_value as Dictionary)[raw_key]
		exploration_state[section_key] = kept_section
	# Журнал очищенных встреч (encounters_done) — только записи других этажей.
	var encounters_prefix := "%s/encounters/" % floor_ref
	var kept_done: Array = []
	var raw_done: Variant = exploration_state.get("encounters_done", [])
	if typeof(raw_done) == TYPE_ARRAY:
		for raw_entry in (raw_done as Array):
			var ref := String(raw_entry).strip_edges()
			if not ref.is_empty() and not ref.begins_with(encounters_prefix) and not kept_done.has(ref):
				kept_done.append(ref)
	kept_done.sort()
	exploration_state["encounters_done"] = kept_done
	# NPC этажа (met/talk_count) — состояние забега: сбрасывается для этажа,
	# чтобы диалоги/условия NPC не «протекали» между забегами будущих этажей.
	var npcs_prefix := "%s/npcs/" % floor_ref
	for raw_npc_key in npcs_state.keys():
		if String(raw_npc_key).begins_with(npcs_prefix):
			npcs_state.erase(raw_npc_key)
	# In-memory журналы: награды/встречи этажа сбрасываются (повторный забег
	# снова открывает сундуки/встречи; уникальные награды защищены метой).
	var rewards_prefix := "%s/rewards/" % floor_ref
	for raw_key in _world_reward_claims.keys():
		if String(raw_key).begins_with(rewards_prefix):
			_world_reward_claims.erase(raw_key)
	for raw_key in _world_encounter_clears.keys():
		if String(raw_key).begins_with(encounters_prefix):
			_world_encounter_clears.erase(raw_key)
	_encounter_results_applied.clear()
	# world_items — постоянная коллекция (мета), не сбрасывается.
	_refresh_exploration_ledger_state()
	exploration_state["location_ref"] = floor_ref
	exploration_state["room_ref"] = ""
	exploration_state["position"] = {"x": 0.0, "y": 0.0}
	exploration_state["facing"] = "down"

## Точка входа забега (entry_point этажа): комната/спавн/позиция.
func _apply_floor_entry_point(floor_id: String, model: Dictionary) -> Dictionary:
	var floor_ref := "floors/%s" % floor_id
	var room_id := ""
	var spawn_id := ""
	var raw_entry: Variant = model.get("entry", null)
	if typeof(raw_entry) == TYPE_DICTIONARY:
		room_id = String((raw_entry as Dictionary).get("room_id", "")).strip_edges()
		spawn_id = String((raw_entry as Dictionary).get("spawn_id", "")).strip_edges()
	var rooms: Dictionary = model.get("rooms", {}) if typeof(model.get("rooms", null)) == TYPE_DICTIONARY else {}
	if room_id.is_empty() or not rooms.has(room_id):
		var order: Variant = model.get("room_order", [])
		room_id = ""
		if typeof(order) == TYPE_ARRAY and not (order as Array).is_empty():
			room_id = String((order as Array)[0])
	if room_id.is_empty() or not rooms.has(room_id):
		return {"room_id": "", "spawn_id": "", "room_ref": "", "position": {"x": 0.0, "y": 0.0}}
	var room: Dictionary = rooms[room_id]
	var spawns: Dictionary = room.get("spawns", {}) if typeof(room.get("spawns", null)) == TYPE_DICTIONARY else {}
	var used_spawn := spawn_id
	if used_spawn.is_empty() or not spawns.has(used_spawn):
		var spawn_keys: Array = spawns.keys()
		spawn_keys.sort()
		used_spawn = String(spawn_keys[0]) if not spawn_keys.is_empty() else ""
	var pos := Vector2.ZERO
	if not used_spawn.is_empty():
		var raw_pos: Variant = spawns[used_spawn]
		if typeof(raw_pos) == TYPE_VECTOR2:
			pos = raw_pos
	exploration_state["location_ref"] = floor_ref
	exploration_state["room_ref"] = "%s/rooms/%s" % [floor_ref, room_id]
	exploration_state["position"] = {"x": pos.x, "y": pos.y}
	exploration_state["facing"] = "down"
	var visited_locations: Array = exploration_state.get("visited_locations", []) if typeof(exploration_state.get("visited_locations", null)) == TYPE_ARRAY else []
	if not visited_locations.has(floor_ref):
		visited_locations.append(floor_ref)
	exploration_state["visited_locations"] = visited_locations
	return {"room_id": room_id, "spawn_id": used_spawn, "room_ref": "%s/rooms/%s" % [floor_ref, room_id], "position": {"x": pos.x, "y": pos.y}}

## Прерывание активного забега (отзыв отряда/поражение/замена другим забегом):
## без наград за прохождение. Состояние забега сохраняется до следующего входа
## (там будет сброшено новым забегом); активный маркер снимается — новый старт
## не блокируется.
func abort_floor_run(floor_id: String, reason: String = "aborted") -> Dictionary:
	var normalized := floor_id.strip_edges()
	var active := get_active_floor_run()
	if active.is_empty() or String(active.get("floor_id", "")) != normalized:
		return {"ok": false, "reason": "no_active_run", "floor_id": normalized}
	var run_id := int(active.get("run_id", 0))
	exploration_state["run_floor_id"] = ""
	exploration_state["run_id"] = 0
	exploration_state["run_baseline"] = {}
	var meta := _floor_meta_map(normalized, false)
	if not meta.is_empty():
		meta["last_run"] = {"run_id": run_id, "stars": 0, "cleared": false, "first_clear": false, "result": "aborted"}
		(floor_progress_state["floors"] as Dictionary)[normalized] = meta
	event_bus.publish("floor_run_aborted", {"floor_id": normalized, "run_id": run_id, "reason": reason})
	return {"ok": true, "reason": "", "floor_id": normalized, "run_id": run_id, "abort_reason": reason}

## Расчёт звёзд забега по флагам/посещённым комнатам (по умолчанию — из
## текущего exploration_state с добавлением переданных флагов).
func compute_floor_stars(floor_id: String, flags: Dictionary = {}, visited_rooms: Array = []) -> Dictionary:
	var normalized := floor_id.strip_edges()
	var model_result: Dictionary = load_world_model(normalized)
	var model: Dictionary = model_result.get("model", {}) if bool(model_result.get("ok", false)) and typeof(model_result.get("model", null)) == TYPE_DICTIONARY else {}
	var merged := {}
	if typeof(exploration_state) == TYPE_DICTIONARY and typeof(exploration_state.get("flags", null)) == TYPE_DICTIONARY:
		for raw_key in (exploration_state["flags"] as Dictionary).keys():
			if bool((exploration_state["flags"] as Dictionary)[raw_key]):
				merged[String(raw_key)] = true
	for raw_key in flags.keys():
		if typeof(flags[raw_key]) == TYPE_BOOL and bool(flags[raw_key]):
			merged[String(raw_key)] = true
	var visits: Array = visited_rooms
	if visits.is_empty():
		visits = FloorRunRules.visited_rooms_from_exploration(normalized, exploration_state if typeof(exploration_state) == TYPE_DICTIONARY else {})
	return FloorRunRules.stars_breakdown(normalized, model, merged, visits)

## Финализация забега при завершении этажа (идемпотентно по run_id): звёзды,
## best_stars=max, clears+=1, first_clear=false→true, last_run, снятие активного
## маркера. Повторный вызов для того же run_id — {ok:false, reason:"already_finalized"}.
func _finalize_floor_run(floor_id: String, model: Dictionary, extra_flags: Dictionary = {}) -> Dictionary:
	var normalized := floor_id.strip_edges()
	_ensure_floor_progress_state()
	var active := get_active_floor_run()
	var active_matches := not active.is_empty() and String(active.get("floor_id", "")) == normalized
	var run_id := int(active.get("run_id", 0)) if active_matches else 0
	var meta := _floor_meta_map(normalized, true)
	if run_id > 0 and int(meta.get("last_finalized_run_id", 0)) == run_id:
		return {"ok": false, "reason": "already_finalized", "floor_id": normalized, "run_id": run_id}
	var merged_flags := {}
	if typeof(exploration_state.get("flags", null)) == TYPE_DICTIONARY:
		for raw_key in (exploration_state["flags"] as Dictionary).keys():
			if bool((exploration_state["flags"] as Dictionary)[raw_key]):
				merged_flags[String(raw_key)] = true
	for raw_key in extra_flags.keys():
		if typeof(extra_flags[raw_key]) == TYPE_BOOL and bool(extra_flags[raw_key]):
			merged_flags[String(raw_key)] = true
	var visited := FloorRunRules.visited_rooms_from_exploration(normalized, exploration_state)
	var breakdown := FloorRunRules.stars_breakdown(normalized, model, merged_flags, visited)
	var stars := int(breakdown.get("stars", 0))
	var was_first_clear := not bool(meta.get("first_clear", false))
	# Дельты забега относительно базовой линии (до сброса baseline).
	var deltas := {"gold": 0, "seals": 0, "xp": 0, "sparks": 0}
	if typeof(exploration_state.get("run_baseline", null)) == TYPE_DICTIONARY:
		var baseline: Dictionary = exploration_state.get("run_baseline", {})
		if not baseline.is_empty():
			deltas = {
				"gold": maxi(0, gold - int(baseline.get("gold", gold))),
				"seals": maxi(0, zov_seals - int(baseline.get("seals", zov_seals))),
				"xp": maxi(0, _heroes_total_xp() - int(baseline.get("xp", _heroes_total_xp()))),
				"sparks": maxi(0, _sparks_total() - int(baseline.get("sparks", _sparks_total())))
			}
	meta["first_clear"] = true
	meta["clears"] = maxi(0, int(meta.get("clears", 0))) + 1
	meta["best_stars"] = maxi(int(meta.get("best_stars", 0)), stars)
	meta["last_finalized_run_id"] = maxi(int(meta.get("last_finalized_run_id", 0)), run_id)
	meta["last_run"] = {"run_id": run_id, "stars": stars, "cleared": true, "first_clear": was_first_clear, "result": "completed"}
	(floor_progress_state["floors"] as Dictionary)[normalized] = meta
	if run_id > 0 or active_matches:
		exploration_state["run_floor_id"] = ""
		exploration_state["run_id"] = 0
	exploration_state["run_baseline"] = {}
	return {
		"ok": true,
		"reason": "",
		"floor_id": normalized,
		"run_id": run_id,
		"stars": stars,
		"best_stars": int(meta["best_stars"]),
		"clears": int(meta["clears"]),
		"first_clear": bool(meta["first_clear"]),
		"first_clear_run": was_first_clear,
		"deltas": deltas,
		"breakdown": breakdown,
		"visited_rooms": visited
	}

## Сохранение последнего отчёта забега/автоотчёта (сводка для UI и сейва).
func set_last_floor_report(report: Dictionary) -> void:
	_ensure_floor_progress_state()
	floor_progress_state["last_report"] = report.duplicate(true)

func get_last_floor_report() -> Dictionary:
	_ensure_floor_progress_state()
	return (floor_progress_state.get("last_report", {}) as Dictionary).duplicate(true) if typeof(floor_progress_state.get("last_report", null)) == TYPE_DICTIONARY else {}

## Применяет награду этажа (gold/flag/item) один раз за забег (in-memory журнал).
## Возвращает {ok, reason, reward_ref, floor_id, reward_id, gold, seals, items,
## converted_items, flags, repeat, stars, best_stars, first_clear_run, floor_run, message}.
func apply_world_reward(reward_ref: String) -> Dictionary:
	var parsed := _parse_floor_sub_ref(reward_ref, "rewards")
	if parsed.is_empty():
		return {"ok": false, "reason": "bad_reward_ref", "reward_ref": reward_ref, "message": "Некорректная ссылка награды."}
	var normalized := String(parsed["ref"])
	if _world_reward_claims.has(normalized):
		return {"ok": false, "reason": "already_claimed", "reward_ref": normalized, "message": "Награда уже получена ранее."}
	var model_result: Dictionary = load_world_model(String(parsed["floor_id"]))
	if not bool(model_result.get("ok", false)):
		return {"ok": false, "reason": "model_unavailable", "reward_ref": normalized, "message": _first_model_error(model_result)}
	var model: Dictionary = model_result.get("model", {})
	var rewards: Dictionary = model.get("rewards", {})
	var reward: Dictionary = rewards.get(String(parsed["id"]), {})
	if reward.is_empty():
		return {"ok": false, "reason": "unknown_reward", "reward_ref": normalized, "message": "Награда не найдена в этаже."}
	var floor_id := String(parsed["floor_id"])
	var reward_id := String(parsed["id"])
	var reward_kind := String(reward.get("reward_kind", "")).strip_edges()
	var tower_floor := FloorRunRules.is_tower_floor(floor_id, model)
	var meta: Dictionary = _floor_meta_map(floor_id, true) if tower_floor else {}
	var first_clear_before := bool(meta.get("first_clear", false)) if tower_floor else false
	var is_floor_clear_reward := tower_floor and reward_kind == "floor_clear"
	var repeat_mode := is_floor_clear_reward and first_clear_before
	var entries: Array = reward.get("entries", [])
	var gold_gain := 0
	var seals_gain := 0
	var items_gain: Array = []
	var flags_gain: Array = []
	for raw_entry in entries:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		if entry.has("gold"):
			var amount := int(entry.get("gold", 0))
			if amount < 0:
				return {"ok": false, "reason": "bad_reward_entry", "reward_ref": normalized, "message": "Некорректная награда золота."}
			gold_gain += amount
		elif entry.has("seals"):
			# Этап N3a: Печати Зова в наградах этажей (например, первое
			# прохождение этажа 1 — reward_floor_clear).
			var seals_amount := int(entry.get("seals", 0))
			if seals_amount < 0:
				return {"ok": false, "reason": "bad_reward_entry", "reward_ref": normalized, "message": "Некорректная награда Печатей Зова."}
			seals_gain += seals_amount
		elif entry.has("flag"):
			var flag := String(entry.get("flag", "")).strip_edges()
			if not flag.is_empty() and not flags_gain.has(flag):
				flags_gain.append(flag)
		elif entry.has("item"):
			var raw_item: Variant = entry.get("item", null)
			if typeof(raw_item) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = raw_item
			var item_id := String(item.get("id", "")).strip_edges()
			if item_id.is_empty():
				continue
			var quantity := maxi(1, int(item.get("quantity", 1)))
			items_gain.append({
				"id": item_id,
				"name": String(item.get("name", item_id)),
				"quantity": quantity,
				"category": String(item.get("category", "loot")),
			})
	# Этап N3b: повторное прохождение этажа. Уникальная награда завершения
	# (gold/seals/item reward_floor_clear) не дублируется: вместо неё — repeat-награда
	# из data/zov_economy.json (Печати floor_repeat_reward + золото floor_runs.repeat_gold)
	# и флаги этапа (флаг очистки этажа для текущего забега).
	var runs_config := _floor_runs_config()
	if repeat_mode:
		gold_gain = maxi(0, int(runs_config.get("repeat_gold", 0)))
		seals_gain = _repeat_seals_reward()
	# Этап N3b: уникальные предметы (категории из floor_runs.unique_item_categories,
	# напр. book/equipment) выдаются один раз на этаж (мета unique_items); на
	# повторе (этаж уже пройден) или при повторной попытке — конвертируются в золото.
	var unique_categories: Array = runs_config.get("unique_item_categories", [])
	var unique_gold := maxi(0, int(runs_config.get("unique_item_repeat_gold", 50)))
	var unique_map: Dictionary = {}
	if tower_floor and typeof(meta.get("unique_items", null)) == TYPE_DICTIONARY:
		unique_map = (meta.get("unique_items", {}) as Dictionary).duplicate(true)
	var final_items: Array = []
	var converted_items: Array = []
	if not items_gain.is_empty():
		for raw_item_gain in items_gain:
			var item_entry: Dictionary = raw_item_gain
			var item_category := String(item_entry.get("category", "loot"))
			var item_key := String(item_entry["id"])
			if tower_floor and unique_categories.has(item_category):
				if unique_map.has(item_key) or first_clear_before:
					var bonus := unique_gold * int(item_entry.get("quantity", 1))
					gold_gain += bonus
					converted_items.append({
						"id": item_key,
						"name": String(item_entry["name"]),
						"quantity": int(item_entry.get("quantity", 1)),
						"gold": bonus,
						"reason": "unique_repeat"
					})
					continue
				unique_map[item_key] = true
			final_items.append(item_entry)
	if gold_gain > 0 and gold > 2147483647 - gold_gain:
		return {"ok": false, "reason": "gold_limit", "reward_ref": normalized, "message": "Достигнут предел золота."}
	if seals_gain > 0 and zov_seals > 2147483647 - seals_gain:
		return {"ok": false, "reason": "seals_limit", "reward_ref": normalized, "message": "Достигнут предел Печатей Зова."}
	gold += gold_gain
	zov_seals += seals_gain
	for raw_item_gain in final_items:
		var item_entry: Dictionary = raw_item_gain
		var item_key := String(item_entry["id"])
		var current: Dictionary = {}
		if typeof(world_items.get(item_key, null)) == TYPE_DICTIONARY:
			current = (world_items[item_key] as Dictionary).duplicate(true)
		current["id"] = item_key
		current["name"] = String(item_entry["name"])
		current["category"] = String(item_entry["category"])
		current["quantity"] = int(current.get("quantity", 0)) + int(item_entry["quantity"])
		world_items[item_key] = current
	_world_reward_claims[normalized] = true
	if tower_floor:
		meta["unique_items"] = unique_map
		(floor_progress_state["floors"] as Dictionary)[floor_id] = meta
	# Схема v3: флаги награды и журнал наград/предметов синхронизируются с exploration.
	if typeof(exploration_state) != TYPE_DICTIONARY or (exploration_state as Dictionary).is_empty():
		exploration_state = SaveMigrations.default_exploration_state()
	var reward_flags_section: Dictionary = exploration_state["flags"] if typeof(exploration_state.get("flags", null)) == TYPE_DICTIONARY else {}
	for raw_flag in flags_gain:
		var flag_text := String(raw_flag).strip_edges()
		if not flag_text.is_empty():
			reward_flags_section[flag_text] = true
	exploration_state["flags"] = reward_flags_section
	_refresh_exploration_ledger_state()
	# Этап N3b: завершение этажа (floor_clear) фиксирует забег и звёзды в мете.
	var floor_run_result: Dictionary = {}
	if is_floor_clear_reward:
		var extra_flags := {}
		for raw_flag in flags_gain:
			extra_flags[String(raw_flag)] = true
		floor_run_result = _finalize_floor_run(floor_id, model, extra_flags)
		if bool(floor_run_result.get("ok", false)):
			event_bus.publish("floor_run_finalized", floor_run_result.duplicate(true))
	var parts := PackedStringArray()
	if repeat_mode:
		parts.append("повторное прохождение")
	if gold_gain > 0:
		parts.append("%d золота" % gold_gain)
	if seals_gain > 0:
		parts.append("%d Печатей Зова" % seals_gain)
	for raw_item_gain in final_items:
		var item_entry: Dictionary = raw_item_gain
		parts.append("%s ×%d" % [String(item_entry["name"]), int(item_entry["quantity"])])
	for raw_converted in converted_items:
		var converted: Dictionary = raw_converted
		parts.append("%s (уникальный предмет → %d золота)" % [String(converted["name"]), int(converted["gold"])])
	for raw_flag in flags_gain:
		parts.append("флаг «%s»" % String(raw_flag))
	if bool(floor_run_result.get("ok", false)):
		parts.append("звёзды: %s" % FloorRunRules.stars_text(int(floor_run_result.get("stars", 0))))
	var message := "Награда получена"
	if not parts.is_empty():
		message += ": " + ", ".join(parts) + "."
	else:
		message += "."
	event_bus.publish("world_reward_granted", {
		"reward_ref": normalized,
		"floor_id": floor_id,
		"reward_id": reward_id,
		"gold": gold_gain,
		"seals": seals_gain,
		"items": final_items.duplicate(true),
		"converted_items": converted_items.duplicate(true),
		"flags": flags_gain.duplicate(),
		"repeat": repeat_mode,
		"stars": int(floor_run_result.get("stars", 0)),
		"floor_run": floor_run_result.duplicate(true),
		"message": message,
	})
	var result := {
		"ok": true,
		"reason": "",
		"reward_ref": normalized,
		"floor_id": floor_id,
		"reward_id": reward_id,
		"reward_kind": reward_kind,
		"gold": gold_gain,
		"seals": seals_gain,
		"items": final_items,
		"converted_items": converted_items,
		"flags": flags_gain,
		"repeat": repeat_mode,
		"stars": int(floor_run_result.get("stars", 0)),
		"best_stars": int(floor_run_result.get("best_stars", _floor_best_stars(floor_id))) if tower_floor else 0,
		"first_clear_run": bool(floor_run_result.get("first_clear_run", false)),
		"floor_run": floor_run_result,
		"message": message,
	}
	return result

## Завершает встречу (этап 2B — тестовый API/заглушка без реального боя):
## применяет on_victory.flags, награду (однократно) и floor_cleared.
func complete_world_encounter(encounter_ref: String) -> Dictionary:
	var parsed := _parse_floor_sub_ref(encounter_ref, "encounters")
	if parsed.is_empty():
		return {"ok": false, "reason": "bad_encounter_ref", "encounter_ref": encounter_ref, "message": "Некорректная ссылка встречи."}
	var normalized := String(parsed["ref"])
	var model_result: Dictionary = load_world_model(String(parsed["floor_id"]))
	if not bool(model_result.get("ok", false)):
		return {"ok": false, "reason": "model_unavailable", "encounter_ref": normalized, "message": _first_model_error(model_result)}
	var model: Dictionary = model_result.get("model", {})
	var encounters: Dictionary = model.get("encounters", {})
	var encounter: Dictionary = encounters.get(String(parsed["id"]), {})
	if encounter.is_empty():
		return {"ok": false, "reason": "unknown_encounter", "encounter_ref": normalized, "message": "Встреча не найдена в этаже."}
	var on_victory: Dictionary = {}
	if typeof(encounter.get("on_victory", null)) == TYPE_DICTIONARY:
		on_victory = encounter.get("on_victory") as Dictionary
	var flags: Array = []
	for raw_flag in (on_victory.get("flags", []) as Array):
		var flag := String(raw_flag).strip_edges()
		if not flag.is_empty() and not flags.has(flag):
			flags.append(flag)
	var floor_cleared := bool(on_victory.get("floor_cleared", false))
	if _world_encounter_clears.has(normalized):
		# Идемпотентно возвращаем on_victory-флаги: после переоткрытия мира домен
		# нового визита «чистый», и приложению нужно восстановить флаг победы (напр. guardian_defeated).
		return {
			"ok": false,
			"reason": "already_cleared",
			"encounter_ref": normalized,
			"floor_id": String(parsed["floor_id"]),
			"encounter_id": String(parsed["id"]),
			"flags": flags,
			"floor_cleared": floor_cleared,
			"message": "Встреча уже побеждена.",
		}
	var reward_result: Dictionary = {}
	var reward_ref := String(on_victory.get("reward_ref", "")).strip_edges()
	if not reward_ref.is_empty():
		reward_result = apply_world_reward(reward_ref)
		if not bool(reward_result.get("ok", false)) and String(reward_result.get("reason", "")) != "already_claimed":
			return {
				"ok": false,
				"reason": "reward_failed",
				"reward_reason": String(reward_result.get("reason", "")),
				"encounter_ref": normalized,
				"reward": reward_result,
				"flags": [],
				"floor_cleared": false,
				"message": "Награда встречи не выдана: %s" % String(reward_result.get("message", "")),
			}
	_world_encounter_clears[normalized] = true
	# Схема v3: завершённая встреча/флаги/награда фиксируются в exploration.
	if typeof(exploration_state) != TYPE_DICTIONARY or (exploration_state as Dictionary).is_empty():
		exploration_state = SaveMigrations.default_exploration_state()
	var encounter_flags_section: Dictionary = exploration_state["flags"] if typeof(exploration_state.get("flags", null)) == TYPE_DICTIONARY else {}
	for raw_flag in flags:
		var flag_text := String(raw_flag).strip_edges()
		if not flag_text.is_empty():
			encounter_flags_section[flag_text] = true
	exploration_state["flags"] = encounter_flags_section
	var encounter_section: Dictionary = exploration_state["encounters"] if typeof(exploration_state.get("encounters", null)) == TYPE_DICTIONARY else {}
	var previous_encounter := {}
	if typeof(encounter_section.get(normalized, null)) == TYPE_DICTIONARY:
		previous_encounter = encounter_section[normalized]
	var completed_entry := {
		"triggered": true,
		"cleared": true,
		"trigger_ref": String(previous_encounter.get("trigger_ref", "")).strip_edges()
	}
	var previous_attempts := maxi(0, int(previous_encounter.get("attempts", 0)))
	if previous_attempts > 0:
		completed_entry["attempts"] = previous_attempts
	encounter_section[normalized] = completed_entry
	exploration_state["encounters"] = encounter_section
	_refresh_exploration_ledger_state()
	var message := "Встреча пройдена: %s." % String(encounter.get("title", String(parsed["id"])))
	if bool(reward_result.get("ok", false)):
		message += " " + String(reward_result.get("message", ""))
	if floor_cleared:
		message += " Этаж пройден!"
	event_bus.publish("world_encounter_completed", {
		"encounter_ref": normalized,
		"floor_id": String(parsed["floor_id"]),
		"encounter_id": String(parsed["id"]),
		"flags": flags.duplicate(),
		"floor_cleared": floor_cleared,
		"reward": reward_result.duplicate(true),
		"message": message,
	})
	return {
		"ok": true,
		"reason": "",
		"encounter_ref": normalized,
		"floor_id": String(parsed["floor_id"]),
		"encounter_id": String(parsed["id"]),
		"flags": flags,
		"reward": reward_result,
		"floor_cleared": floor_cleared,
		"message": message,
	}

func world_reward_claimed(reward_ref: String) -> bool:
	return _world_reward_claims.has(reward_ref.strip_edges())

func world_encounter_cleared(encounter_ref: String) -> bool:
	return _world_encounter_clears.has(encounter_ref.strip_edges())

func get_world_items() -> Dictionary:
	return world_items.duplicate(true)

func get_world_reward_claims() -> Dictionary:
	return _world_reward_claims.duplicate(true)

func get_world_encounter_clears() -> Dictionary:
	return _world_encounter_clears.duplicate(true)

# --- Встречи и бой из мира (этап 4) -----------------------------------------------

func get_world_seed() -> int:
	return world_seed

## Счётчик попыток встречи (0 — ещё не запускалась/не завершалась). Хранится в
## exploration.encounters[ref].attempts (аддитивное поле схемы v3).
func get_encounter_attempts(encounter_ref: String) -> int:
	var normalized := encounter_ref.strip_edges()
	if normalized.is_empty() or typeof(exploration_state) != TYPE_DICTIONARY:
		return 0
	var raw_section: Variant = exploration_state.get("encounters", {})
	if typeof(raw_section) != TYPE_DICTIONARY:
		return 0
	var raw_entry: Variant = (raw_section as Dictionary).get(normalized, null)
	if typeof(raw_entry) != TYPE_DICTIONARY:
		return 0
	return maxi(0, int((raw_entry as Dictionary).get("attempts", 0)))

## Фиксирует завершение попытки встречи: attempts = max(prev, attempt); победа —
## cleared=true/triggered=true, поражение — cleared=false/triggered=false (встреча
## доступна для повтора). Возвращает запись encounters[ref].
func record_encounter_attempt(encounter_ref: String, attempt: int, cleared: bool, trigger_ref: String = "") -> Dictionary:
	var normalized := encounter_ref.strip_edges()
	if normalized.is_empty():
		return {}
	if typeof(exploration_state) != TYPE_DICTIONARY or (exploration_state as Dictionary).is_empty():
		exploration_state = SaveMigrations.default_exploration_state()
	var raw_section: Variant = exploration_state.get("encounters", {})
	var section: Dictionary = (raw_section as Dictionary).duplicate(true) if typeof(raw_section) == TYPE_DICTIONARY else {}
	var entry: Dictionary = {}
	if typeof(section.get(normalized, null)) == TYPE_DICTIONARY:
		entry = (section[normalized] as Dictionary).duplicate(true)
	var previous_attempts := maxi(0, int(entry.get("attempts", 0)))
	entry["attempts"] = maxi(previous_attempts, maxi(1, attempt))
	if cleared:
		entry["triggered"] = true
		entry["cleared"] = true
	else:
		entry["triggered"] = false
		entry["cleared"] = false
	var previous_trigger_ref := String(entry.get("trigger_ref", "")).strip_edges()
	var trigger_text := trigger_ref.strip_edges()
	if trigger_text.is_empty():
		trigger_text = previous_trigger_ref
	entry["trigger_ref"] = trigger_text
	section[normalized] = entry
	exploration_state["encounters"] = section
	_refresh_exploration_ledger_state()
	return entry.duplicate(true)

## Добавляет флаги мира в exploration.flags (идемпотентно). Возвращает список
## реально добавленных (нормализованных) флагов.
func add_world_flags(flags: Array) -> Array:
	if typeof(exploration_state) != TYPE_DICTIONARY or (exploration_state as Dictionary).is_empty():
		exploration_state = SaveMigrations.default_exploration_state()
	var raw_flags: Variant = exploration_state.get("flags", {})
	var section: Dictionary = (raw_flags as Dictionary).duplicate(true) if typeof(raw_flags) == TYPE_DICTIONARY else {}
	var added: Array = []
	for raw_flag in flags:
		var flag_text := String(raw_flag).strip_edges()
		if flag_text.is_empty():
			continue
		if not bool(section.get(flag_text, false)):
			added.append(flag_text)
		section[flag_text] = true
	exploration_state["flags"] = section
	return added

## Строит EncounterRequest из контента встречи + content/creatures (EncounterBuilder).
## options: room_ref, trigger_id, source, position/context, attempt (иначе
## attempts+1), seed (явный override), modifiers, flags. Возвращает
## {ok, request, errors:[{code, message}]}; неизвестные ссылки — безопасная ошибка.
func build_encounter_request(encounter_ref: String, options: Dictionary = {}) -> Dictionary:
	var normalized_ref := encounter_ref.strip_edges()
	var parsed := _parse_floor_sub_ref(normalized_ref, "encounters")
	if parsed.is_empty():
		return {"ok": false, "request": {}, "errors": [{"code": "bad_encounter_ref", "message": "Некорректная ссылка встречи."}]}
	var floor_id := String(parsed["floor_id"])
	var encounter_id := String(parsed["id"])
	var model_result: Dictionary = load_world_model(floor_id)
	if not bool(model_result.get("ok", false)):
		return {"ok": false, "request": {}, "errors": [{"code": "model_unavailable", "message": _first_model_error(model_result)}]}
	var model: Dictionary = model_result.get("model", {}) if typeof(model_result.get("model", null)) == TYPE_DICTIONARY else {}
	var encounters: Dictionary = model.get("encounters", {}) if typeof(model.get("encounters", null)) == TYPE_DICTIONARY else {}
	var encounter_model: Dictionary = encounters.get(encounter_id, {}) if typeof(encounters.get(encounter_id, null)) == TYPE_DICTIONARY else {}
	if encounter_model.is_empty():
		return {"ok": false, "request": {}, "errors": [{"code": "unknown_encounter", "message": "Встреча не найдена в этаже."}]}
	var creature_ids: Array = []
	var raw_waves: Variant = encounter_model.get("waves", [])
	if typeof(raw_waves) == TYPE_ARRAY:
		for raw_wave in (raw_waves as Array):
			if typeof(raw_wave) != TYPE_DICTIONARY:
				continue
			var raw_entries: Variant = (raw_wave as Dictionary).get("entries", [])
			if typeof(raw_entries) != TYPE_ARRAY:
				continue
			for raw_entry in (raw_entries as Array):
				if typeof(raw_entry) != TYPE_DICTIONARY:
					continue
				var creature_ref := String((raw_entry as Dictionary).get("creature_ref", "")).strip_edges()
				var creature_id := creature_ref.get_file()
				if not creature_id.is_empty() and not creature_ids.has(creature_id):
					creature_ids.append(creature_id)
	var creature_models: Dictionary = {}
	var load_errors: Array = []
	for creature_id in creature_ids:
		var loaded: Dictionary = load_creature_model(String(creature_id))
		if bool(loaded.get("ok", false)) and typeof(loaded.get("model", null)) == TYPE_DICTIONARY:
			creature_models[String(creature_id)] = loaded.get("model", {})
		else:
			load_errors.append({"code": "creature_unavailable", "message": "Существо '%s' недоступно в контенте." % String(creature_id)})
	if not load_errors.is_empty():
		return {"ok": false, "request": {}, "errors": load_errors}
	var party_ids: Array = []
	for hero in heroes:
		var hero_id := String(hero.get("id", "")).strip_edges()
		if not hero_id.is_empty():
			party_ids.append(hero_id)
	var attempt := maxi(1, int(options.get("attempt", get_encounter_attempts(normalized_ref) + 1)))
	var builder_options := {
		"encounter_ref": normalized_ref,
		"encounter_id": encounter_id,
		"floor_id": floor_id,
		"location_ref": "floors/%s" % floor_id,
		"room_ref": String(options.get("room_ref", "")).strip_edges(),
		"trigger_id": String(options.get("trigger_id", "")).strip_edges(),
		"source": String(options.get("source", "trigger")).strip_edges(),
		"party": party_ids,
		"leader_id": String(party_ids[0]) if not party_ids.is_empty() else "",
		"world_seed": world_seed,
		"attempt": attempt,
		"guild_day": guild_time,
		"title": String(options.get("title", encounter_model.get("title", ""))),
		"modifiers": options.get("modifiers", {}),
		"flags": options.get("flags", {}),
		"context": options.get("context", {"floor": floor_id, "guild_day": guild_time}),
	}
	if options.has("seed") and int(options.get("seed", 0)) > 0:
		builder_options["seed"] = int(options.get("seed", 0))
	else:
		# Seed встречи считается в application через SeedPolicy (domain-билдер
		# получает готовое значение и не зависит от infrastructure).
		var seed_salt := String(encounter_model.get("seed_salt", "")).strip_edges()
		builder_options["seed"] = SeedPolicy.encounter_seed_for(world_seed, normalized_ref, seed_salt, attempt)
	return encounter_builder.build_request(encounter_model, creature_models, builder_options)

## Применяет EncounterResult (победа/поражение) через BattleOutcomeApplier.
func apply_encounter_result(result: Variant) -> Dictionary:
	return battle_outcome_applier.apply(self, result)

func is_encounter_result_applied(result_id: String) -> bool:
	return _encounter_results_applied.has(result_id.strip_edges())

func mark_encounter_result_applied(result_id: String) -> void:
	var normalized := result_id.strip_edges()
	if not normalized.is_empty():
		_encounter_results_applied[normalized] = true

## Начисляет опыт отряду за победу во встрече (RpgProgressionService, тот же путь,
## что apply_battle_result). Возвращает {xp_reward, xp_events, xp_applied,
## level_ups, xp_skipped}.
func apply_encounter_xp(xp_amount: int) -> Dictionary:
	var result := {
		"xp_reward": maxi(0, xp_amount),
		"xp_events": [],
		"xp_applied": 0,
		"level_ups": 0,
		"xp_skipped": false
	}
	if xp_amount <= 0:
		return result
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		push_warning("Encounter progression skipped: RPG catalogs unavailable (%s)" % _rpg_catalogs_error)
		result["xp_skipped"] = true
		return result
	for hero in heroes:
		var xp_event: Dictionary = rpg_progression_service.apply_xp(hero, xp_amount, catalogs)
		(result["xp_events"] as Array).append(xp_event)
		if bool(xp_event.get("ok", false)):
			result["xp_applied"] = int(result["xp_applied"]) + 1
			result["level_ups"] = int(result["level_ups"]) + int(xp_event.get("levels_gained", 0))
		else:
			push_warning("Encounter progression skipped for %s: %s" % [String(hero.get("id", "")), String(xp_event.get("error", ""))])
	return result

## Прогресс заданий от победы/поражения во встрече (тот же MissionService, что
## apply_battle_result): победа → событие battle_victory, поражение — no-op.
func apply_encounter_mission_event(victory: bool, floor_number_value: int = 1) -> Dictionary:
	if victory:
		return _apply_mission_event({"type": "battle_victory", "floor": maxi(1, floor_number_value)})
	return _mission_noop_result("battle_defeat")

## События Character Life для отряда от встречи (event_id — TD-35 идемпотентность;
## при размере отряда > 1 герой получает базовое отношение к напарнику по кругу).
## Возвращает {applied, duplicates, failed, goals_progressed, goals_completed,
## memories_added}.
func apply_encounter_life_event(event_type: String, event_id: String, encounter_context: String, participants: Array = []) -> Dictionary:
	var summary := {
		"applied": 0,
		"duplicates": 0,
		"failed": 0,
		"goals_progressed": 0,
		"goals_completed": 0,
		"memories_added": 0
	}
	var party_ids: Array = []
	for hero in heroes:
		var hero_id := String(hero.get("id", "")).strip_edges()
		if not hero_id.is_empty():
			party_ids.append(hero_id)
	var all_participants: Array = []
	for raw_id in participants:
		var text := String(raw_id).strip_edges()
		if not text.is_empty() and not all_participants.has(text):
			all_participants.append(text)
	for raw_id in party_ids:
		if not all_participants.has(raw_id):
			all_participants.append(raw_id)
	for index in range(heroes.size()):
		var hero: Dictionary = heroes[index]
		var hero_id := String(hero.get("id", "")).strip_edges()
		var event := {
			"type": event_type,
			"event_id": event_id,
			"context": encounter_context,
			"participants": all_participants.duplicate(),
			"game_time": maxi(0, guild_time)
		}
		if party_ids.size() > 1:
			var participant_index := (index + 1) % party_ids.size()
			if participant_index == index:
				participant_index = (index + 1) % party_ids.size()
			var partner_id := String(party_ids[participant_index])
			if partner_id != hero_id:
				event["participant_id"] = partner_id
		var life_result: Dictionary = character_life_service.apply_event(hero, event)
		if bool(life_result.get("applied", false)):
			summary["applied"] = int(summary["applied"]) + 1
			summary["goals_progressed"] = int(summary["goals_progressed"]) + (life_result.get("goals_progressed", []) as Array).size()
			summary["goals_completed"] = int(summary["goals_completed"]) + (life_result.get("goals_completed", []) as Array).size()
			if bool(life_result.get("memory_added", false)):
				summary["memories_added"] = int(summary["memories_added"]) + 1
		elif String(life_result.get("reason", "")) == "duplicate_event":
			summary["duplicates"] = int(summary["duplicates"]) + 1
		else:
			summary["failed"] = int(summary["failed"]) + 1
	return summary

## Списывает расходники, потраченные в бою (тот же путь, что apply_battle_result).
func apply_encounter_consumables(consumable_usage: Dictionary) -> Dictionary:
	var spent: Array = _apply_rpg_consumable_usage(consumable_usage)
	var total := 0
	for spent_entry in spent:
		total += int((spent_entry as Dictionary).get("quantity", 0))
	return {"consumables_spent": spent, "consumables_spent_total": total}

# --- Этап N3a: Печати Зова, единый призыв, искры, авторские не-бойцы, туториал ---

func _get_zov_economy() -> Dictionary:
	var loaded: Variant = content_registry.legacy_data("zov_economy")
	return loaded if typeof(loaded) == TYPE_DICTIONARY else {}

func get_zov_economy_error() -> String:
	_get_zov_economy()
	return content_registry.legacy_error("zov_economy")

func _zov_seals_config() -> Dictionary:
	var economy := _get_zov_economy()
	if economy.is_empty():
		return {}
	var raw: Variant = economy.get("seals", null)
	return raw if typeof(raw) == TYPE_DICTIONARY else {}

func _zov_sparks_config() -> Dictionary:
	var economy := _get_zov_economy()
	if economy.is_empty():
		return {}
	var raw: Variant = economy.get("sparks", null)
	return raw if typeof(raw) == TYPE_DICTIONARY else {}

func _zov_summon_config() -> Dictionary:
	var economy := _get_zov_economy()
	if economy.is_empty():
		return {}
	var raw: Variant = economy.get("summon", null)
	return raw if typeof(raw) == TYPE_DICTIONARY else {}

func _zov_tutorial_config() -> Dictionary:
	var economy := _get_zov_economy()
	if economy.is_empty():
		return {}
	var raw: Variant = economy.get("tutorial", null)
	return raw if typeof(raw) == TYPE_DICTIONARY else {}

## Стоимость/выгода вложения искр бойца (data/zov_economy.json → sparks).
func get_spark_invest_cost() -> int:
	var config := _zov_sparks_config()
	if config.is_empty():
		return 0
	return maxi(0, int(config.get("invest_cost", 0)))

func get_spark_invest_xp() -> int:
	var config := _zov_sparks_config()
	if config.is_empty():
		return 0
	return maxi(0, int(config.get("invest_xp", 0)))

func get_zov_seals() -> int:
	return zov_seals

## Сводка валют для верхней панели/тестов.
func get_zov_status() -> Dictionary:
	return {
		"seals": zov_seals,
		"gold": gold,
		"tutorial_done": tutorial_done,
		"sparks_total": _sparks_total(),
		"sparks": character_sparks.duplicate(true),
		"summon": unified_summon_service.banner_pity(zov_summon_state)
	}

func _sparks_total() -> int:
	var total := 0
	for key in character_sparks.keys():
		total += int(character_sparks[key])
	return total

## Обмен золота на Печати Зова по фиксированному курсу из data/zov_economy.json
## (`exchange_gold_cost` золота → `exchange_seals_gain` Печатей за 1 единицу
## обмена; `units` — число единиц). Операция атомарна: при нехватке золота,
## неверном количестве или переполнении состояние не меняется. Обратный обмен
## не предусмотрен. Возвращает `{ok, reason, units, gold_cost, seals_gain,
## gold_before, gold_after, seals_before, seals_after}`.
func exchange_gold_for_seals(units: int = 1) -> Dictionary:
	var result := {
		"ok": false,
		"reason": "",
		"units": units,
		"gold_cost": 0,
		"seals_gain": 0,
		"gold_before": gold,
		"gold_after": gold,
		"seals_before": zov_seals,
		"seals_after": zov_seals
	}
	var config := _zov_seals_config()
	if config.is_empty():
		result["reason"] = "economy_unavailable"
		return result
	var gold_cost_unit := int(config.get("exchange_gold_cost", 0))
	var seals_gain_unit := int(config.get("exchange_seals_gain", 0))
	if gold_cost_unit < 1 or seals_gain_unit < 1:
		result["reason"] = "economy_unavailable"
		return result
	if units < 1 or units > 1000:
		result["reason"] = "invalid_units"
		return result
	if gold_cost_unit > 2147483647 / units or seals_gain_unit > 2147483647 / units:
		result["reason"] = "invalid_units"
		return result
	var gold_cost := gold_cost_unit * units
	var seals_gain := seals_gain_unit * units
	result["gold_cost"] = gold_cost
	result["seals_gain"] = seals_gain
	if gold < gold_cost:
		result["reason"] = "not_enough_gold"
		return result
	if zov_seals > 2147483647 - seals_gain:
		result["reason"] = "seals_limit"
		return result
	gold -= gold_cost
	zov_seals += seals_gain
	result["ok"] = true
	result["gold_after"] = gold
	result["seals_after"] = zov_seals
	return result

# --- Туториал и гейты старта -------------------------------------------------------

func is_tutorial_pending() -> bool:
	return not tutorial_done

func _tutorial_floor_id() -> String:
	return get_tutorial_floor_id()

func get_tutorial_floor_id() -> String:
	var config := _zov_tutorial_config()
	var floor_id := String(config.get("floor_id", "")).strip_edges()
	return floor_id if not floor_id.is_empty() else "tutorial_floor"

func is_tutorial_floor(floor_id: String) -> bool:
	return floor_id.strip_edges() == _tutorial_floor_id()

## Доступ к этажу: туториальный этаж и лагерь доступны всегда; остальные этажи
## (в том числе floor_001) — только после завершения обучения. Гейт применяется
## UI/запуском приключения; прямой внутренний переход по миру не блокируется.
func get_floor_access(floor_id: String) -> Dictionary:
	var normalized := floor_id.strip_edges()
	if normalized.is_empty() or normalized == "camp_foothold" or is_tutorial_floor(normalized):
		return {"allowed": true, "reason": "", "message": ""}
	if not tutorial_done:
		return {"allowed": false, "reason": "tutorial_required", "message": "Сначала пройдите обучение — оно откроет Призыв и этаж 1."}
	return {"allowed": true, "reason": "", "message": ""}

## Представление туториала для UI/тестов: статус, этаж, награда, подсказки, гейты.
func get_tutorial_view() -> Dictionary:
	var config := _zov_tutorial_config()
	var seals_config := _zov_seals_config()
	var hints: Array = []
	var raw_hints: Variant = config.get("hints", [])
	if typeof(raw_hints) == TYPE_ARRAY:
		for raw_hint in (raw_hints as Array):
			if typeof(raw_hint) == TYPE_STRING and not String(raw_hint).strip_edges().is_empty():
				hints.append(String(raw_hint).strip_edges())
	return {
		"done": tutorial_done,
		"pending": not tutorial_done,
		"floor_id": _tutorial_floor_id(),
		"title": String(config.get("title", "Обучение")),
		"reward_seals": int(seals_config.get("tutorial_reward", 0)),
		"hints": hints,
		"gates": {"summons_locked": not tutorial_done, "floor_locked": not tutorial_done},
		"message": ("Обучение пройдено." if tutorial_done else "Пройдите обучение: отряд сам исследует тренировочный двор.")
	}

## Завершение обучения (идемпотентно): один раз начисляет `tutorial_reward`
## Печатей Зова, ставит `tutorial_done = true` и снимает сольную блокировку
## старта (гильдия/Призыв открываются). При отказе состояние не меняется.
func complete_tutorial() -> Dictionary:
	var result := {
		"ok": false,
		"reason": "",
		"tutorial_done": tutorial_done,
		"seals_before": zov_seals,
		"seals_after": zov_seals,
		"reward_seals": 0
	}
	if tutorial_done:
		result["reason"] = "already_done"
		return result
	var seals_config := _zov_seals_config()
	if seals_config.is_empty():
		result["reason"] = "economy_unavailable"
		return result
	var reward := maxi(0, int(seals_config.get("tutorial_reward", 0)))
	if reward > 0 and zov_seals > 2147483647 - reward:
		result["reason"] = "seals_limit"
		return result
	zov_seals += reward
	tutorial_done = true
	# Обучение открывает гильдейский хаб: сольная фаза старта завершается.
	solo_start = false
	result["ok"] = true
	result["tutorial_done"] = true
	result["seals_after"] = zov_seals
	result["reward_seals"] = reward
	return result

# --- Единый общий призыв -----------------------------------------------------------

## Пул единого призыва по трём категориям: бойцы (`fighter`), рабочие профессий
## (`worker`), персонажи без профессии (`unprofessed`). Бойцы — авторские герои
## из конфига (`fighter_authored_heroes`, напр. magnus) + временный legacy-пул
## фиксированных шаблонов data/gacha_heroes.json (`fighter_include_legacy_templates`);
## не-бойцы — content/citizens (kind `citizens`).
func _build_unified_summon_pool() -> Dictionary:
	var pool := {"fighter": [], "worker": [], "unprofessed": []}
	var seen := {}
	var summon_config := _zov_summon_config()
	var authored_ids: Variant = summon_config.get("fighter_authored_heroes", [])
	if typeof(authored_ids) == TYPE_ARRAY:
		for raw_id in (authored_ids as Array):
			var hero_id := String(raw_id).strip_edges()
			if hero_id.is_empty() or seen.has(hero_id) or not content_registry.has("heroes", hero_id):
				continue
			var runtime := _load_authored_hero_runtime(hero_id)
			if runtime.is_empty():
				continue
			var authored_rarity := String(runtime.get("rarity", "SSR")).strip_edges()
			if authored_rarity.is_empty():
				authored_rarity = "SSR"
			seen[hero_id] = true
			(pool["fighter"] as Array).append({
				"id": hero_id,
				"name": String(runtime.get("name", hero_id)).strip_edges(),
				"class": String(runtime.get("class", "")).strip_edges(),
				"rarity": authored_rarity,
				"source": "authored",
				"category": "fighter"
			})
	if bool(summon_config.get("fighter_include_legacy_templates", false)):
		var content := _get_gacha_content()
		var raw_templates: Variant = content.get("heroes", null)
		if typeof(raw_templates) == TYPE_DICTIONARY:
			for key in (raw_templates as Dictionary).keys():
				var template_value: Variant = (raw_templates as Dictionary)[key]
				if typeof(template_value) != TYPE_DICTIONARY:
					continue
				var template: Dictionary = template_value
				var template_id := String(template.get("id", key)).strip_edges()
				if template_id.is_empty() or seen.has(template_id):
					continue
				var template_rarity := String(template.get("rarity", "")).strip_edges()
				if not UnifiedSummonService.RARITIES.has(template_rarity):
					continue
				seen[template_id] = true
				(pool["fighter"] as Array).append({
					"id": template_id,
					"name": String(template.get("name", template_id)).strip_edges(),
					"class": String(template.get("class", "")).strip_edges(),
					"rarity": template_rarity,
					"source": "legacy_template",
					"category": "fighter"
				})
	for raw_citizen_id in content_registry.list_ids("citizens"):
		var citizen_id := String(raw_citizen_id).strip_edges()
		if citizen_id.is_empty() or seen.has(citizen_id):
			continue
		var loaded: Dictionary = citizen_content_adapter.load_citizen(content_registry, citizen_id, {"check_files": use_strict_content_file_checks})
		if not bool(loaded.get("ok", false)):
			continue
		var model: Dictionary = loaded.get("model", {})
		var category := String(model.get("category", "")).strip_edges()
		if category != "worker" and category != "unprofessed":
			continue
		seen[citizen_id] = true
		(pool[category] as Array).append({
			"id": citizen_id,
			"name": String(model.get("name", citizen_id)).strip_edges(),
			"title": String(model.get("title", "")).strip_edges(),
			"rarity": String(model.get("rarity", "N")).strip_edges(),
			"profession_id": String(model.get("profession_id", "")).strip_edges(),
			"class_id": String(model.get("class_id", "")).strip_edges(),
			"source": "authored_citizen",
			"category": category
		})
	return pool

func _build_authored_citizen_talent(model: Dictionary) -> Dictionary:
	var profession_id := String(model.get("profession_id", "")).strip_edges()
	if not profession_id.is_empty():
		var professions_index := _professions_index()
		var raw_profession: Variant = professions_index.get(profession_id, null)
		var profession: Dictionary = raw_profession if typeof(raw_profession) == TYPE_DICTIONARY else {}
		var profession_name := String(profession.get("name", profession_id)).strip_edges()
		return {"type": "craft", "craft_id": profession_id, "label": "Ремесло: %s" % profession_name}
	var class_id := String(model.get("class_id", "")).strip_edges()
	return {"type": "class", "class_id": class_id, "label": "Боевой талант: %s" % _class_display_name(class_id)}

func _class_display_name(class_id: String) -> String:
	var normalized := class_id.strip_edges()
	if normalized.is_empty():
		return ""
	var class_map := _class_names_map()
	return String(class_map.get(normalized, normalized)).strip_edges()

func _authored_citizen_life(model: Dictionary, resident_id: String) -> Dictionary:
	var life: Dictionary = _life_model.default_life()
	var raw_personality: Variant = model.get("personality", null)
	if typeof(raw_personality) == TYPE_DICTIONARY:
		var personality: Dictionary = raw_personality
		var life_personality: Dictionary = life.get("personality", {}) if typeof(life.get("personality", null)) == TYPE_DICTIONARY else {}
		for key in ["traits", "values"]:
			if typeof(personality.get(key, null)) != TYPE_DICTIONARY:
				continue
			var target_map: Dictionary = {}
			if typeof(life_personality.get(key, null)) == TYPE_DICTIONARY:
				target_map = (life_personality[key] as Dictionary).duplicate(true)
			var source_map: Dictionary = personality[key]
			for map_key in source_map.keys():
				target_map[String(map_key)] = int(source_map[map_key])
			life_personality[key] = target_map
		for key in ["bio", "strengths", "weaknesses", "preferences"]:
			if personality.has(key):
				var value: Variant = personality[key]
				life_personality[key] = (value as Array).duplicate(true) if typeof(value) == TYPE_ARRAY else String(value)
		life["personality"] = life_personality
	var validated: Dictionary = _life_model.validate(life, resident_id)
	if not bool(validated.get("ok", false)):
		return {}
	return validated["life"]

## Собирает запись жителя (`civ_<citizen_id>`) из авторского гражданина.
func _build_authored_citizen_resident(citizen_id: String) -> Dictionary:
	var loaded: Dictionary = citizen_content_adapter.load_citizen(content_registry, citizen_id, {"check_files": use_strict_content_file_checks})
	if not bool(loaded.get("ok", false)):
		return {"ok": false, "reason": "citizen_content_invalid", "resident": {}}
	var model: Dictionary = loaded.get("model", {})
	var resident_id := "civ_" + citizen_id
	if resident_id.length() > 64 or _resident_id_taken(resident_id, residents):
		return {"ok": false, "reason": "generation_failed", "resident": {}}
	var life := _authored_citizen_life(model, resident_id)
	if life.is_empty():
		return {"ok": false, "reason": "generation_failed", "resident": {}}
	var seed_value := 1
	for index in range(citizen_id.length()):
		seed_value = (seed_value * 31 + citizen_id.unicode_at(index)) & 0x7fffffff
	if seed_value == 0:
		seed_value = 1
	var raw_appearance: Variant = model.get("appearance", null)
	var resident := {
		"id": resident_id,
		"name": String(model.get("name", citizen_id)).strip_edges(),
		"profession_id": String(model.get("profession_id", "")).strip_edges(),
		"rarity": String(model.get("rarity", "N")).strip_edges(),
		"talent": _build_authored_citizen_talent(model),
		"mastery": 0,
		"mastery_level": "apprentice",
		"generation_seed": seed_value,
		"appearance": (raw_appearance as Dictionary).duplicate(true) if typeof(raw_appearance) == TYPE_DICTIONARY else {},
		"life": life,
		"authored_citizen": citizen_id
	}
	var record_check: Dictionary = civilian_service.validate_resident_record(resident)
	if not bool(record_check.get("ok", false)):
		return {"ok": false, "reason": "generation_failed", "resident": {}}
	return {"ok": true, "reason": "", "resident": record_check["resident"]}

## Единый общий призыв за Печати Зова (`multi=false` — одиночный `single_cost`,
## `multi=true` — `multi_count` за `multi_cost`). Случайный результат одной из
## трёх категорий (боец / рабочий профессии / без профессии). Все выпадающие —
## уникальные персонажи: повторный выпад НЕ создаёт второй экземпляр, а даёт
## искры развития персонажа (`sparks_by_rarity`); для нового бойца нужен слот
## отряда/резерва (`roster_full`), для нового жителя — место жителей
## (`residents_full`). При любом отказе (`tutorial_required`, `guild_locked`,
## `not_enough_seals`, `pool_unavailable`, `roster_full`, `residents_full`,
## `spark_limit`, …) состояние не меняется: списание Печатей, выдача персонажей
## и искр выполняются только после успешной проверки всего пакета.
func summon_unified(multi: bool = false, seed: int = 0) -> Dictionary:
	var summon_config := _zov_summon_config()
	var seals_before := zov_seals
	var result := {
		"ok": false,
		"reason": "",
		"banner_id": String(summon_config.get("id", "")).strip_edges(),
		"banner_name": String(summon_config.get("name", "")).strip_edges(),
		"multi": multi,
		"count": 0,
		"total_cost": 0,
		"seals_before": seals_before,
		"seals_after": seals_before,
		"seed": 0,
		"results": [],
		"new_characters": [],
		"new_character_count": 0,
		"duplicate_count": 0,
		"sparks_total": 0,
		"sparks": character_sparks.duplicate(true),
		"pity": unified_summon_service.banner_pity(zov_summon_state),
		"missions": {}
	}
	if is_tutorial_pending():
		result["reason"] = "tutorial_required"
		return result
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	if summon_config.is_empty():
		result["reason"] = "economy_unavailable"
		return result
	if not bool(unified_summon_service.validate_config(summon_config).get("ok", false)):
		result["reason"] = "invalid_banner"
		return result
	var pull_count := 1
	var total_cost := int(summon_config.get("single_cost", 0))
	if multi:
		pull_count = int(summon_config.get("multi_count", 0))
		total_cost = int(summon_config.get("multi_cost", 0))
	result["count"] = pull_count
	result["total_cost"] = total_cost
	if zov_seals < total_cost:
		result["reason"] = "not_enough_seals"
		return result
	var pool := _build_unified_summon_pool()
	var pool_total := (pool["fighter"] as Array).size() + (pool["worker"] as Array).size() + (pool["unprofessed"] as Array).size()
	if pool_total <= 0:
		result["reason"] = "pool_unavailable"
		return result
	var used_seed := seed
	if used_seed == 0:
		var total_pulls := int(unified_summon_service.normalize_state(zov_summon_state)["total_pulls"])
		used_seed = unified_summon_service.derive_seed(world_seed, total_pulls, guild_time, String(summon_config.get("id", "zov_call")))
	var roll: Dictionary = unified_summon_service.roll_batch(summon_config, pool, zov_summon_state, pull_count, used_seed)
	if not bool(roll.get("ok", false)):
		result["reason"] = "roll_failed"
		return result
	result["seed"] = used_seed
	var pool_index := {}
	for category_key in ["fighter", "worker", "unprofessed"]:
		for raw_entry in (pool[category_key] as Array):
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw_entry
			pool_index[String(entry.get("id", ""))] = entry
	var raw_templates: Variant = _get_gacha_content().get("heroes", null)
	var legacy_templates: Dictionary = raw_templates if typeof(raw_templates) == TYPE_DICTIONARY else {}
	var raw_sparks_cfg: Variant = summon_config.get("sparks_by_rarity", null)
	var sparks_cfg: Dictionary = raw_sparks_cfg if typeof(raw_sparks_cfg) == TYPE_DICTIONARY else {}
	var professions_index := _professions_index()
	var max_residents := _resident_limit()
	# Рабочие копии — изменения применяются только после успешной проверки пакета.
	var working_heroes: Array = []
	for raw_hero in heroes:
		if typeof(raw_hero) == TYPE_DICTIONARY:
			working_heroes.append((raw_hero as Dictionary).duplicate(true))
	var working_reserve: Array = []
	for raw_hero in reserve:
		if typeof(raw_hero) == TYPE_DICTIONARY:
			working_reserve.append((raw_hero as Dictionary).duplicate(true))
	var working_residents: Array = []
	for raw_resident in residents:
		if typeof(raw_resident) == TYPE_DICTIONARY:
			working_residents.append((raw_resident as Dictionary).duplicate(true))
	var working_sparks: Dictionary = spark_service.normalize_state(character_sparks)
	# Уникальность: уже полученные персонажи (герои, жители, обученные бойцы).
	var owned_templates := {}
	for raw_hero in working_heroes + working_reserve:
		var hero_entry: Dictionary = raw_hero
		var hero_key := String(hero_entry.get("id", "")).strip_edges()
		if not hero_key.is_empty():
			owned_templates[hero_key] = true
		var hero_authored := String(hero_entry.get("authored_citizen", "")).strip_edges()
		if not hero_authored.is_empty():
			owned_templates[hero_authored] = true
	for raw_resident in working_residents:
		var resident_entry: Dictionary = raw_resident
		var resident_authored := String(resident_entry.get("authored_citizen", "")).strip_edges()
		if not resident_authored.is_empty():
			owned_templates[resident_authored] = true
	var party_slots := maxi(0, SaveManager.MAX_PARTY_SIZE - working_heroes.size())
	var reserve_slots := maxi(0, SaveManager.MAX_RESERVE_SIZE - working_reserve.size())
	var processed: Array = []
	var new_characters: Array = []
	var duplicate_count := 0
	var sparks_total := 0
	var raw_results: Variant = roll.get("results", [])
	if typeof(raw_results) != TYPE_ARRAY:
		result["reason"] = "roll_failed"
		return result
	for index in range((raw_results as Array).size()):
		var raw_roll_entry: Variant = (raw_results as Array)[index]
		if typeof(raw_roll_entry) != TYPE_DICTIONARY:
			continue
		var roll_entry: Dictionary = raw_roll_entry
		var character_id := String(roll_entry.get("character_id", "")).strip_edges()
		var category := String(roll_entry.get("category", "")).strip_edges()
		var rarity := String(roll_entry.get("rarity", "")).strip_edges()
		if not pool_index.has(character_id):
			result["reason"] = "pool_entry_missing"
			return result
		var pool_entry: Dictionary = pool_index[character_id]
		var display_name := String(pool_entry.get("name", character_id)).strip_edges()
		var pool_profession_id := String(pool_entry.get("profession_id", "")).strip_edges()
		var pool_profession_name := ""
		if not pool_profession_id.is_empty() and professions_index.has(pool_profession_id):
			pool_profession_name = String((professions_index[pool_profession_id] as Dictionary).get("name", "")).strip_edges()
		var entry_result := {
			"slot": int(roll_entry.get("slot", index)),
			"category": category,
			"character_id": character_id,
			"name": display_name,
			"title": String(pool_entry.get("title", "")).strip_edges(),
			"class": String(pool_entry.get("class", "")).strip_edges(),
			"profession_id": pool_profession_id,
			"profession_name": pool_profession_name,
			"rarity": rarity,
			"pity": String(roll_entry.get("pity", "")),
			"is_new": false,
			"duplicate": false,
			"sparks": 0,
			"sparks_total": 0,
			"storage": "",
			"resident_id": ""
		}
		if owned_templates.has(character_id):
			var gain := maxi(0, int(sparks_cfg.get(rarity, 0)))
			if gain > 0:
				var added: Dictionary = spark_service.add(working_sparks, character_id, gain)
				if not bool(added.get("ok", false)):
					result["reason"] = "spark_limit"
					return result
				working_sparks = added["sparks"]
			duplicate_count += 1
			sparks_total += gain
			entry_result["duplicate"] = true
			entry_result["sparks"] = gain
			entry_result["sparks_total"] = int(working_sparks.get(character_id, 0))
			processed.append(entry_result)
			continue
		if category == "fighter":
			var hero_template: Dictionary = {}
			if String(pool_entry.get("source", "")) == "authored":
				hero_template = _load_authored_hero_runtime(character_id)
			elif legacy_templates.has(character_id) and typeof(legacy_templates[character_id]) == TYPE_DICTIONARY:
				hero_template = (legacy_templates[character_id] as Dictionary).duplicate(true)
			if hero_template.is_empty():
				result["reason"] = "hero_template_missing"
				return result
			var storage := ""
			if party_slots > 0:
				party_slots -= 1
				storage = "party"
				working_heroes.append(hero_template)
			elif reserve_slots > 0:
				reserve_slots -= 1
				storage = "reserve"
				working_reserve.append(hero_template)
			else:
				result["reason"] = "roster_full"
				return result
			owned_templates[character_id] = true
			entry_result["is_new"] = true
			entry_result["storage"] = storage
			processed.append(entry_result)
			new_characters.append({
				"character_id": character_id,
				"name": display_name,
				"category": category,
				"rarity": rarity,
				"storage": storage,
				"resident_id": ""
			})
			continue
		# worker / unprofessed: авторский гражданин → житель гильдии.
		if working_residents.size() >= max_residents:
			result["reason"] = "residents_full"
			return result
		var resident_result := _build_authored_citizen_resident(character_id)
		if not bool(resident_result.get("ok", false)):
			result["reason"] = String(resident_result.get("reason", "generation_failed"))
			return result
		var resident: Dictionary = resident_result["resident"]
		working_residents.append(resident)
		owned_templates[character_id] = true
		entry_result["is_new"] = true
		entry_result["storage"] = "residents"
		entry_result["resident_id"] = String(resident.get("id", ""))
		entry_result["profession_id"] = String(resident.get("profession_id", "")).strip_edges()
		entry_result["profession_name"] = ""
		if not String(entry_result["profession_id"]).is_empty() and professions_index.has(String(entry_result["profession_id"])):
			entry_result["profession_name"] = String((professions_index[String(entry_result["profession_id"])] as Dictionary).get("name", "")).strip_edges()
		processed.append(entry_result)
		new_characters.append({
			"character_id": character_id,
			"name": display_name,
			"category": category,
			"rarity": rarity,
			"storage": "residents",
			"resident_id": String(resident.get("id", ""))
		})
	# Коммит: списание Печатей, ростёр/жители, искры, состояние pity.
	zov_seals = seals_before - total_cost
	heroes.clear()
	for raw_hero in working_heroes:
		heroes.append(raw_hero)
	reserve.clear()
	for raw_hero in working_reserve:
		reserve.append(raw_hero)
	residents.clear()
	for raw_resident in working_residents:
		residents.append(raw_resident)
	character_sparks = working_sparks
	var next_state: Variant = roll.get("state", {})
	zov_summon_state = unified_summon_service.normalize_state(next_state)
	result["ok"] = true
	result["reason"] = ""
	result["seals_after"] = zov_seals
	result["results"] = processed
	result["new_characters"] = new_characters
	result["new_character_count"] = new_characters.size()
	result["duplicate_count"] = duplicate_count
	result["sparks_total"] = sparks_total
	result["sparks"] = character_sparks.duplicate(true)
	result["pity"] = unified_summon_service.banner_pity(zov_summon_state)
	result["missions"] = _apply_mission_event({"type": "summon_result", "count": pull_count})
	# Новые бойцы в отряде обновляют цель `party_size` (как в legacy summon_heroes).
	var party_roster_changed := false
	for raw_new in new_characters:
		if typeof(raw_new) == TYPE_DICTIONARY and String((raw_new as Dictionary).get("storage", "")) == "party":
			party_roster_changed = true
			break
	if party_roster_changed:
		result["roster_missions"] = _apply_mission_event({"type": "roster_update", "party_size": heroes.size(), "reserve_size": reserve.size()})
	_push_unified_history(processed, used_seed, multi)
	last_unified_summon_result = result.duplicate(true)
	return result

func _push_unified_history(processed: Array, used_seed: int, multi: bool) -> void:
	var limit := maxi(0, int(_zov_summon_config().get("history_limit", 20)))
	for raw_entry in processed:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		unified_summon_history.push_front({
			"character_id": String(entry.get("character_id", "")),
			"name": String(entry.get("name", "")),
			"category": String(entry.get("category", "")),
			"rarity": String(entry.get("rarity", "")),
			"is_new": bool(entry.get("is_new", false)),
			"duplicate": bool(entry.get("duplicate", false)),
			"sparks": int(entry.get("sparks", 0)),
			"pity": String(entry.get("pity", "")),
			"seed": used_seed,
			"multi": multi
		})
	while unified_summon_history.size() > limit:
		unified_summon_history.pop_back()

## Представление единого призыва для UI/тестов: валюта/цены/шансы/пул/история/
## гейты/обмен золота/последний результат.
func get_unified_summon_view() -> Dictionary:
	var summon_config := _zov_summon_config()
	var seals_config := _zov_seals_config()
	var pool := _build_unified_summon_pool()
	var single_cost := int(summon_config.get("single_cost", 0))
	var multi_cost := int(summon_config.get("multi_cost", 0))
	var multi_count := int(summon_config.get("multi_count", 0))
	var tutorial_pending := is_tutorial_pending()
	var guild_locked := is_guild_locked()
	var config_valid := not summon_config.is_empty() and bool(unified_summon_service.validate_config(summon_config).get("ok", false))
	var pool_total := (pool["fighter"] as Array).size() + (pool["worker"] as Array).size() + (pool["unprofessed"] as Array).size()
	var can_pull := config_valid and pool_total > 0 and not tutorial_pending and not guild_locked
	var odds: Dictionary
	if summon_config.is_empty():
		odds = {"categories": [], "by_category": {}, "overall": [], "pity": {"sr_plus_pulls": 0, "ssr_pulls": 0}}
	else:
		odds = unified_summon_service.odds_view(summon_config, pool)
	var exchange_gold_cost := int(seals_config.get("exchange_gold_cost", 0))
	var exchange_seals_gain := int(seals_config.get("exchange_seals_gain", 0))
	var message := "Печати Зова открывают общий призыв: боец, рабочий или персонаж без профессии."
	if tutorial_pending:
		message = "Призыв откроется после обучения."
	elif guild_locked:
		message = guild_lock_hint()
	return {
		"banner_id": String(summon_config.get("id", "")).strip_edges(),
		"banner_name": String(summon_config.get("name", "")).strip_edges(),
		"seals": zov_seals,
		"gold": gold,
		"single_cost": single_cost,
		"multi_count": multi_count,
		"multi_cost": multi_cost,
		"can_pull": can_pull,
		"can_pull_single": can_pull and single_cost > 0 and zov_seals >= single_cost,
		"can_pull_multi": can_pull and multi_cost > 0 and multi_count > 0 and zov_seals >= multi_cost,
		"tutorial_required": tutorial_pending,
		"tutorial_message": "Призыв откроется после обучения." if tutorial_pending else "",
		"guild_locked": guild_locked,
		"lock_hint": guild_lock_hint(),
		"exchange_gold_cost": exchange_gold_cost,
		"exchange_seals_gain": exchange_seals_gain,
		"can_exchange": exchange_gold_cost > 0 and exchange_seals_gain > 0 and gold >= exchange_gold_cost and zov_seals <= 2147483647 - exchange_seals_gain,
		"odds": odds,
		"pool_counts": {
			"fighter": (pool["fighter"] as Array).size(),
			"worker": (pool["worker"] as Array).size(),
			"unprofessed": (pool["unprofessed"] as Array).size()
		},
		"pity": unified_summon_service.banner_pity(zov_summon_state),
		"history": unified_summon_history.duplicate(true),
		"last_result": last_unified_summon_result.duplicate(true),
		"sparks": character_sparks.duplicate(true),
		"message": message,
		"economy_error": get_zov_economy_error() if summon_config.is_empty() else ""
	}

# --- Искры развития -----------------------------------------------------------------

func get_character_spark_count(character_id: String) -> int:
	return spark_service.get_count(character_sparks, character_id)

## Ключ искр для персонажа: для обученного авторского не-бойца (hero с
## authored_citizen) искры живут на id шаблона `cit_*` (как у жителя/дубликатов),
## для остальных героев — на id героя. Так искры не «теряются» после обучения
## классу и продолжают начисляться дубликатами.
func get_character_spark_key(character_id: String) -> String:
	var normalized := character_id.strip_edges()
	if normalized.is_empty():
		return ""
	for hero in heroes + reserve:
		if String(hero.get("id", "")).strip_edges() == normalized:
			var authored := String(hero.get("authored_citizen", "")).strip_edges()
			return authored if not authored.is_empty() else normalized
	return normalized

## Список накопленных искр с именами персонажей (для UI/тестов).
func get_character_sparks_view() -> Dictionary:
	var names := {}
	for hero in heroes + reserve:
		var hero_id := String(hero.get("id", "")).strip_edges()
		names[hero_id] = String(hero.get("name", ""))
		var hero_authored := String(hero.get("authored_citizen", "")).strip_edges()
		if not hero_authored.is_empty():
			names[hero_authored] = String(hero.get("name", ""))
	for resident in residents:
		var authored := String(resident.get("authored_citizen", "")).strip_edges()
		if not authored.is_empty():
			names[authored] = String(resident.get("name", ""))
	var items: Array = []
	for raw_key in character_sparks.keys():
		var character_id := String(raw_key)
		items.append({
			"character_id": character_id,
			"name": String(names.get(character_id, character_id)),
			"sparks": int(character_sparks[raw_key])
		})
	items.sort_custom(func(a, b): return String(a["character_id"]) < String(b["character_id"]))
	return {"sparks": character_sparks.duplicate(true), "items": items, "total": _sparks_total()}

## Вложение искр бойца: списывает `sparks.invest_cost` искр персонажа и даёт
## `sparks.invest_xp` опыта через RpgProgressionService (hero в отряде/резерве).
## При отказе (`economy_unavailable`, `hero_not_found`, `not_enough_sparks`,
## `catalogs_unavailable`, `progression_failed`) состояние не меняется.
## Для не-бойцов искры только копятся/отображаются (трата — этап N5).
func invest_character_sparks(hero_id: String) -> Dictionary:
	var normalized_id := hero_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"hero_id": normalized_id,
		"hero_name": "",
		"sparks_before": 0,
		"sparks_after": 0,
		"sparks_cost": 0,
		"xp_gained": 0,
		"xp_before": 0,
		"xp_after": 0,
		"level_before": 0,
		"level_after": 0,
		"levels_gained": 0
	}
	var sparks_config := _zov_sparks_config()
	if sparks_config.is_empty():
		result["reason"] = "economy_unavailable"
		return result
	var cost := maxi(1, int(sparks_config.get("invest_cost", 5)))
	var xp_gain := maxi(1, int(sparks_config.get("invest_xp", 60)))
	result["sparks_cost"] = cost
	result["xp_gained"] = xp_gain
	var hero_index := -1
	var in_party := true
	for index in range(heroes.size()):
		if String(heroes[index].get("id", "")).strip_edges() == normalized_id:
			hero_index = index
			in_party = true
			break
	if hero_index < 0:
		for index in range(reserve.size()):
			if String(reserve[index].get("id", "")).strip_edges() == normalized_id:
				hero_index = index
				in_party = false
				break
	if hero_index < 0:
		result["reason"] = "hero_not_found"
		return result
	var hero: Dictionary = heroes[hero_index] if in_party else reserve[hero_index]
	result["hero_name"] = String(hero.get("name", normalized_id))
	# Ключ искр: у обученного авторского не-бойца — id шаблона `cit_*`.
	var spark_key := String(hero.get("authored_citizen", "")).strip_edges()
	if spark_key.is_empty():
		spark_key = normalized_id
	result["spark_key"] = spark_key
	var current_sparks := spark_service.get_count(character_sparks, spark_key)
	result["sparks_before"] = current_sparks
	result["sparks_after"] = current_sparks
	if current_sparks < cost:
		result["reason"] = "not_enough_sparks"
		return result
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		result["reason"] = "catalogs_unavailable"
		return result
	var hero_copy: Dictionary = hero.duplicate(true)
	var xp_event: Dictionary = rpg_progression_service.apply_xp(hero_copy, xp_gain, catalogs)
	if not bool(xp_event.get("ok", false)):
		result["reason"] = "progression_failed"
		return result
	var spent: Dictionary = spark_service.spend(character_sparks, spark_key, cost)
	if not bool(spent.get("ok", false)):
		result["reason"] = "not_enough_sparks"
		return result
	character_sparks = spent["sparks"]
	if in_party:
		heroes[hero_index] = hero_copy
	else:
		reserve[hero_index] = hero_copy
	result["ok"] = true
	result["sparks_after"] = int(character_sparks.get(spark_key, 0))
	result["xp_before"] = int(xp_event.get("xp_before", 0))
	result["xp_after"] = int(xp_event.get("xp_after", 0))
	result["level_before"] = int(xp_event.get("level_before", 0))
	result["level_after"] = int(xp_event.get("level_after", 0))
	result["levels_gained"] = int(xp_event.get("levels_gained", 0))
	return result

# --- Обучение авторских не-бойцов профессии ----------------------------------------

## Обучает персонажа «без профессии» (authored_citizen) выбранной профессии из
## доступных его редкости: становится рабочим (житель с профессией и ремесленным
## талантом). Личность/имя/портрет сохраняются. При отказе (`guild_locked`,
## `resident_not_found`, `already_has_profession`, `profession_not_found`,
## `rarity_mismatch`, `invalid_resident`) состояние не меняется.
func train_resident_profession(citizen_id: String, profession_id: String) -> Dictionary:
	var normalized_id := citizen_id.strip_edges()
	var normalized_profession := profession_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"citizen_id": normalized_id,
		"citizen_name": "",
		"profession_id": normalized_profession,
		"profession_name": "",
		"resident": {},
		"missions": {}
	}
	if is_guild_locked():
		result["reason"] = "guild_locked"
		return result
	var index := _resident_index_of(normalized_id)
	if index < 0:
		result["reason"] = "resident_not_found"
		return result
	var resident: Dictionary = residents[index]
	result["citizen_name"] = String(resident.get("name", ""))
	if not String(resident.get("profession_id", "")).strip_edges().is_empty():
		result["reason"] = "already_has_profession"
		return result
	var professions_index := _professions_index()
	if professions_index.is_empty():
		result["reason"] = "professions_unavailable"
		return result
	if normalized_profession.is_empty() or not professions_index.has(normalized_profession):
		result["reason"] = "profession_not_found"
		return result
	var profession: Dictionary = professions_index[normalized_profession]
	if String(profession.get("rarity", "")).strip_edges() != String(resident.get("rarity", "")).strip_edges():
		result["reason"] = "rarity_mismatch"
		return result
	var profession_name := String(profession.get("name", normalized_profession)).strip_edges()
	var updated: Dictionary = resident.duplicate(true)
	updated["profession_id"] = normalized_profession
	updated["talent"] = {"type": "craft", "craft_id": normalized_profession, "label": "Ремесло: %s" % profession_name}
	updated["mastery"] = 0
	updated["mastery_level"] = "apprentice"
	var validated: Dictionary = civilian_service.validate_resident_record(updated)
	if not bool(validated.get("ok", false)):
		result["reason"] = "invalid_resident"
		return result
	residents[index] = validated["resident"]
	result["ok"] = true
	result["profession_name"] = profession_name
	result["resident"] = _enrich_resident(residents[index], professions_index, false)
	result["missions"] = _mission_noop_result("resident_trained")
	return result
