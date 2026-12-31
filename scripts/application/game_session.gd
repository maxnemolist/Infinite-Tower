extends RefCounted

const BattleResultService = preload("res://scripts/application/battle_result_service.gd")
const CharacterInitiativeService = preload("res://scripts/domain/character/character_initiative_service.gd")
const CharacterLifeService = preload("res://scripts/domain/character/character_life_service.gd")
const GuildActivitiesLoader = preload("res://scripts/infrastructure/guild_activities_loader.gd")
const GuildSimulationService = preload("res://scripts/domain/guild/guild_simulation_service.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")

var save_manager: SaveManager
var battle_result_service := BattleResultService.new()
var character_life_service := CharacterLifeService.new()
var character_initiative_service := CharacterInitiativeService.new()
var guild_activities_loader = GuildActivitiesLoader.new()
var guild_simulation_service := GuildSimulationService.new()
var hero_content_loader := HeroContentLoader.new()
var guild_activities: Array[Dictionary] = []
var guild_time := 0
var heroes: Array[Dictionary] = []
var floor_number := 1
var gold := 100
var load_notice := ""

func _init(save_path: String = "") -> void:
	if save_path.is_empty():
		save_manager = SaveManager.new()
	else:
		save_manager = SaveManager.new(save_path)

func load_or_create() -> void:
	load_notice = ""
	guild_time = 0
	var saved: Dictionary = save_manager.load_game()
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
				heroes.append(hero)
	if heroes.is_empty():
		_create_starting_party()
		load_notice = _build_load_notice()
		return
	floor_number = maxi(1, int(saved.get("floor", 1)))
	gold = maxi(0, int(saved.get("gold", 100)))
	guild_time = maxi(0, int(saved.get("guild_time", 0)))
	if save_manager.last_load_status == SaveManager.LOAD_RECOVERED_FROM_BACKUP:
		load_notice = _build_load_notice()

func save_progress() -> bool:
	return save_manager.save_game({"heroes": heroes, "floor": floor_number, "gold": gold, "guild_time": guild_time})

func apply_battle_result(victory: bool, rules: Dictionary = {}) -> Dictionary:
	var result: Dictionary = battle_result_service.apply_battle_result(heroes, floor_number, gold, victory, rules)
	floor_number = int(result.get("floor", floor_number))
	gold = int(result.get("gold", gold))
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
	return result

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

func simulate_guild_cycle(cycles: int = 1) -> Dictionary:
	_ensure_guild_activities()
	var report: Dictionary = guild_simulation_service.simulate(heroes, guild_activities, cycles, guild_time)
	if bool(report.get("ok", false)):
		guild_time = int(report.get("game_time", guild_time))
	return report

# Saves created on the TD-31 branch may contain Mira's goal with the old "shared_training"
# trigger. Her goal now follows the solo/guild "training" activity event.
func _migrate_legacy_life(hero: Dictionary) -> void:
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

func _create_starting_party() -> void:
	var loaded_heroes: Array[Dictionary] = hero_content_loader.load_starting_party()
	if not loaded_heroes.is_empty():
		heroes = loaded_heroes
		return
	push_warning("Hero content failed (%s); using built-in fallback party." % hero_content_loader.last_error)
	heroes = [
		_make_hero("h001", "Рейн", "Воин", 145, 22, 8),
		_make_hero("h002", "Лира", "Лучник", 95, 27, 3),
		_make_hero("h003", "Элвин", "Маг", 82, 31, 2),
		_make_hero("h004", "Мира", "Поддержка", 105, 12, 4),
		_make_hero("h005", "Бран", "Страж", 190, 15, 13)
	]

func _build_load_notice() -> String:
	match save_manager.last_load_status:
		SaveManager.LOAD_RECOVERED_FROM_BACKUP:
			return "[color=#f6cf83]Основное сохранение отсутствует или повреждено — загружена резервная копия.[/color]"
		SaveManager.LOAD_CORRUPT, SaveManager.LOAD_INVALID_STRUCTURE:
			if save_manager.last_archived_path != "":
				return "[color=#ff9d9d]Сохранение повреждено и не может быть загружено. Копия файла сохранена: %s. Начата новая игра.[/color]" % save_manager.last_archived_path
			return "[color=#ff9d9d]Сохранение повреждено и не может быть загружено. Начата новая игра.[/color]"
		SaveManager.LOAD_UNSUPPORTED_VERSION:
			if save_manager.last_archived_path != "":
				return "[color=#f6cf83]Версия сохранения %d не поддерживается. Копия файла сохранена: %s. Начата новая игра.[/color]" % [save_manager.last_found_version, save_manager.last_archived_path]
			return "[color=#f6cf83]Версия сохранения %d не поддерживается. Начата новая игра.[/color]" % save_manager.last_found_version
		SaveManager.LOAD_READ_ERROR:
			return "[color=#ff9d9d]Не удалось прочитать сохранение. Начата новая игра.[/color]"
	return ""

func _make_hero(id: String, hero_name: String, hero_class: String, hp: int, attack: int, defense: int) -> Dictionary:
	return {"id": id, "name": hero_name, "class": hero_class, "level": 1, "hp": hp, "max_hp": hp, "attack": attack, "defense": defense, "alive": true, "xp": 0}
