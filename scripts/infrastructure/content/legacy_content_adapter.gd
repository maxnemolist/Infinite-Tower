extends RefCounted
## LegacyContentAdapter — адаптер ContentRegistry над существующим загрузчиком
## `data/*.json` / `data/rpg/*` (этап 1; docs/CONTENT_ARCHITECTURE.md §7.1, §8).
## Переносит из application-сессии ленивую загрузку, кэш, тексты ошибок и
## fallback-политики без изменения поведения: те же данные, та же семантика
## «ошибка не кэшируется, успех кэшируется», те же сообщения об ошибках.
## Формат ошибок — строковый `error` (совместимость с существующими
## загрузчиками); структурированные ошибки ведёт ContentRegistry.

const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const GachaContentLoader = preload("res://scripts/infrastructure/gacha_content_loader.gd")
const GuildActivitiesLoader = preload("res://scripts/infrastructure/guild_activities_loader.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const HeroGeneratorConfigLoader = preload("res://scripts/infrastructure/hero_generator_config_loader.gd")
const HubEventsLoader = preload("res://scripts/infrastructure/hub_events_loader.gd")
const HubLoader = preload("res://scripts/infrastructure/hub_loader.gd")
const MissionsLoader = preload("res://scripts/infrastructure/missions_loader.gd")
const ProfessionsLoader = preload("res://scripts/infrastructure/professions_loader.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const ZovEconomyLoader = preload("res://scripts/infrastructure/zov_economy_loader.gd")

const KIND_BATTLE_RULES := "battle_rules"
const KIND_HUB := "hub"
const KIND_HUB_EVENTS := "hub_events"
const KIND_PROFESSIONS := "professions"
const KIND_GACHA := "gacha"
const KIND_MISSIONS := "missions"
const KIND_RPG_CATALOGS := "rpg_catalogs"
const KIND_HERO_CONTENT := "hero_content"
const KIND_GUILD_ACTIVITIES := "guild_activities"
const KIND_HERO_GENERATOR_CONFIG := "hero_generator_config"
const KIND_ZOV_ECONOMY := "zov_economy"

const ALL_KINDS := [
	KIND_BATTLE_RULES,
	KIND_GUILD_ACTIVITIES,
	KIND_GACHA,
	KIND_HERO_CONTENT,
	KIND_HERO_GENERATOR_CONFIG,
	KIND_HUB,
	KIND_HUB_EVENTS,
	KIND_MISSIONS,
	KIND_PROFESSIONS,
	KIND_RPG_CATALOGS,
	KIND_ZOV_ECONOMY
]

var kind := ""
var loader = null
var registry = null
var attempted := false
var data: Variant = {}
var error := ""
var warning_logged := false

func _init(kind_value: String = "") -> void:
	kind = kind_value
	loader = _default_loader(kind)
	data = _default_data(kind)

## Замена загрузчика (инъекция тестовых/альтернативных адаптеров): кэш сбрасывается,
## следующий запрос загружает данные новым загрузчиком.
func set_loader(value: Variant) -> void:
	loader = value
	reset()

## Сброс ленивого кэша и ошибок (как при перезагрузке сессии для контента).
func reset() -> void:
	attempted = false
	error = ""
	warning_logged = false
	data = _default_data(kind)

## Сырые данные кэша без загрузки (для фасадов сессии и тестовых прокси).
func peek_data() -> Variant:
	return data

func set_data(value: Variant) -> void:
	data = value
	attempted = _value_has_data(value)

func set_error(value: String) -> void:
	error = value

func set_attempted(value: bool) -> void:
	attempted = value

func is_attempted() -> bool:
	return attempted

## Ленивая загрузка с той же семантикой, что прежние `_get_*` методы сессии.
func load_data() -> Variant:
	match kind:
		KIND_BATTLE_RULES:
			return _load_battle_rules()
		KIND_HUB:
			return _load_hub()
		KIND_HUB_EVENTS:
			return _load_hub_events()
		KIND_PROFESSIONS:
			return _load_professions()
		KIND_GACHA:
			return _load_gacha()
		KIND_MISSIONS:
			return _load_missions()
		KIND_RPG_CATALOGS:
			return _load_rpg_catalogs()
		KIND_HERO_CONTENT:
			return _load_hero_content()
		KIND_GUILD_ACTIVITIES:
			return _load_guild_activities()
		KIND_HERO_GENERATOR_CONFIG:
			return _load_hero_generator_config()
		KIND_ZOV_ECONOMY:
			return _load_zov_economy()
	return data

func _default_loader(kind_value: String) -> Object:
	match kind_value:
		KIND_BATTLE_RULES:
			return BattleRulesLoader.new()
		KIND_HUB:
			return HubLoader.new()
		KIND_HUB_EVENTS:
			return HubEventsLoader.new()
		KIND_PROFESSIONS:
			return ProfessionsLoader.new()
		KIND_GACHA:
			return GachaContentLoader.new()
		KIND_MISSIONS:
			return MissionsLoader.new()
		KIND_RPG_CATALOGS:
			return RpgCatalogLoader.new()
		KIND_HERO_CONTENT:
			return HeroContentLoader.new()
		KIND_GUILD_ACTIVITIES:
			return GuildActivitiesLoader.new()
		KIND_HERO_GENERATOR_CONFIG:
			return HeroGeneratorConfigLoader.new()
		KIND_ZOV_ECONOMY:
			return ZovEconomyLoader.new()
	return null

func _default_data(kind_value: String) -> Variant:
	match kind_value:
		KIND_MISSIONS, KIND_HERO_CONTENT, KIND_GUILD_ACTIVITIES:
			return _empty_dict_array()
	return {}

func _empty_dict_array() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	return result

func _load_battle_rules() -> Dictionary:
	if attempted:
		return data if typeof(data) == TYPE_DICTIONARY else {}
	var loaded: Variant = loader.load_rules()
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		data = loaded
		attempted = true
		error = ""
		return data
	var rules_error := String(loader.get("last_error")).strip_edges()
	error = rules_error if not rules_error.is_empty() else "правила боя недоступны"
	push_warning("Battle rules unavailable (%s); using built-in fallback rules." % error)
	# Fallback согласован с гейтингом и сольными наградами; попытка не кэшируется
	# (как и раньше: attempted остаётся false, повторное обращение пробует снова).
	data = BattleRulesLoader.fallback_rules()
	return data

func _load_hub() -> Dictionary:
	if attempted:
		return data if typeof(data) == TYPE_DICTIONARY else {}
	var loaded: Variant = loader.load_hub()
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		data = (loaded as Dictionary).duplicate(true)
		attempted = true
		error = ""
		return data
	data = {}
	var loader_error := String(loader.get("last_error")).strip_edges()
	if loader_error.is_empty():
		loader_error = "каталог хаба недоступен"
	error = loader_error
	push_warning("Hub content unavailable: %s" % error)
	return data

func _load_hub_events() -> Dictionary:
	if attempted:
		return data if typeof(data) == TYPE_DICTIONARY else {}
	var loaded: Variant = loader.load_events(HubEventsLoader.DEFAULT_PATH, _professions_index())
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		data = (loaded as Dictionary).duplicate(true)
		attempted = true
		error = ""
		warning_logged = false
		return data
	data = {}
	var loader_error := String(loader.get("last_error")).strip_edges()
	if loader_error.is_empty():
		loader_error = "каталог событий хаба недоступен"
	error = loader_error
	# Ошибка не кэшируется (повторная попытка при следующем обращении), но
	# предупреждение пишется один раз за сессию: get_hub_view вызывается часто.
	if not warning_logged:
		warning_logged = true
		push_warning("Hub events content unavailable: %s" % error)
	return data

func _load_professions() -> Dictionary:
	if attempted:
		return data if typeof(data) == TYPE_DICTIONARY else {}
	var loaded: Variant = loader.load_professions()
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		data = (loaded as Dictionary).duplicate(true)
		attempted = true
		error = ""
		return data
	data = {}
	var loader_error := String(loader.get("last_error")).strip_edges()
	if loader_error.is_empty():
		loader_error = "каталог профессий недоступен"
	error = loader_error
	if not warning_logged:
		warning_logged = true
		push_warning("Professions content unavailable: %s" % error)
	return data

func _load_gacha() -> Dictionary:
	if attempted:
		return data if typeof(data) == TYPE_DICTIONARY else {}
	var loaded: Variant = loader.load_content()
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		data = loaded
		attempted = true
		error = ""
		return data
	data = {}
	var loader_error := String(loader.get("last_error")).strip_edges()
	if loader_error.is_empty():
		loader_error = "каталог призыва недоступен"
	error = loader_error
	push_warning("Gacha content unavailable: %s" % error)
	return data

func _load_missions() -> Array[Dictionary]:
	if attempted:
		return data if typeof(data) == TYPE_ARRAY else _empty_dict_array()
	var loaded: Variant = loader.load_missions()
	if typeof(loaded) == TYPE_ARRAY and not (loaded as Array).is_empty():
		var normalized: Array[Dictionary] = []
		for raw_mission in (loaded as Array):
			if typeof(raw_mission) == TYPE_DICTIONARY:
				normalized.append((raw_mission as Dictionary).duplicate(true))
		if not normalized.is_empty():
			data = normalized
			attempted = true
			error = ""
			return data
	data = _empty_dict_array()
	var loader_error := String(loader.get("last_error")).strip_edges()
	if loader_error.is_empty():
		loader_error = "каталог заданий недоступен"
	error = loader_error
	push_warning("Missions content unavailable: %s" % error)
	return data

func _load_rpg_catalogs() -> Dictionary:
	# Кэшируется только успешная загрузка; ошибка пробуется заново при следующем вызове.
	if typeof(data) == TYPE_DICTIONARY and not (data as Dictionary).is_empty():
		return data
	var loaded: Variant = loader.load_all()
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		data = loaded
		attempted = true
		error = ""
		return data
	data = {}
	attempted = false
	error = String(loader.get("last_error"))
	return data

func _load_hero_content() -> Array[Dictionary]:
	if attempted:
		return data if typeof(data) == TYPE_ARRAY else _empty_dict_array()
	attempted = true
	var loaded: Variant = loader.load_starting_party()
	if typeof(loaded) == TYPE_ARRAY and not (loaded as Array).is_empty():
		var normalized: Array[Dictionary] = []
		for raw_hero in (loaded as Array):
			if typeof(raw_hero) == TYPE_DICTIONARY:
				normalized.append(raw_hero)
		data = normalized
		error = ""
		return data
	data = _empty_dict_array()
	error = String(loader.get("last_error")).strip_edges()
	return data

func _load_guild_activities() -> Array[Dictionary]:
	if typeof(data) == TYPE_ARRAY and not (data as Array).is_empty():
		return data
	var loaded: Variant = loader.load_activities()
	if typeof(loaded) == TYPE_ARRAY and not (loaded as Array).is_empty():
		data = loaded
		attempted = true
		error = ""
		return data
	error = String(loader.get("last_error"))
	push_warning("Guild activities failed (%s); using built-in fallback." % error)
	var fallback: Array[Dictionary] = [
		{"id": "guild_rest", "type": "rest", "label": "Отдых", "description": "Восстановить силы."},
		{"id": "guild_training", "type": "training", "label": "Тренировка", "description": "Поддержать боевую форму."},
		{"id": "guild_study", "type": "study", "label": "Учёба", "description": "Изучать записи и руны."},
		{"id": "guild_social", "type": "social", "label": "Общение", "description": "Провести время с товарищами."},
		{"id": "guild_explore", "type": "explore", "label": "Разведка", "description": "Исследовать окрестности."}
	]
	data = fallback
	# Fallback кэшируется как рабочая замена (как раньше в сессии); повторной
	# попытки до reset/замены загрузчика нет.
	attempted = true
	return data

func _load_zov_economy() -> Dictionary:
	if attempted:
		return data if typeof(data) == TYPE_DICTIONARY else {}
	var loaded: Variant = loader.load_economy()
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		data = (loaded as Dictionary).duplicate(true)
		attempted = true
		error = ""
		return data
	data = {}
	var loader_error := String(loader.get("last_error")).strip_edges()
	if loader_error.is_empty():
		loader_error = "экономика Печатей Зова недоступна"
	error = loader_error
	# Предупреждение один раз за сессию (get_unified_summon_view вызывается на
	# каждом обновлении UI; ошибка при этом не кэшируется — повтор возможен).
	if not warning_logged:
		warning_logged = true
		push_warning("Zov economy unavailable: %s" % error)
	return data

func _load_hero_generator_config() -> Dictionary:
	if attempted:
		return data if typeof(data) == TYPE_DICTIONARY else {}
	var loaded: Variant = loader.load_config()
	if typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty():
		data = loaded
		attempted = true
		error = ""
		return data
	data = {}
	var loader_error := String(loader.get("last_error")).strip_edges()
	error = loader_error if not loader_error.is_empty() else "конфигурация генератора недоступна"
	push_warning("Hero generator config unavailable: %s" % error)
	return data

func _value_has_data(value: Variant) -> bool:
	if typeof(value) == TYPE_DICTIONARY:
		return not (value as Dictionary).is_empty()
	if typeof(value) == TYPE_ARRAY:
		return not (value as Array).is_empty()
	return false

func _professions_index() -> Dictionary:
	if registry == null:
		return {}
	var content: Variant = registry.legacy_data(KIND_PROFESSIONS)
	if typeof(content) != TYPE_DICTIONARY or (content as Dictionary).is_empty():
		return {}
	var raw_index: Variant = (content as Dictionary).get("index", null)
	return raw_index if typeof(raw_index) == TYPE_DICTIONARY else {}
