extends RefCounted

## Доменный генератор нового стартового героя (слой Domain, без UI/файлов/RNG движка).
## По детерминированному seed создаёт полностью валидную запись героя,
## совместимую с `HeroContentLoader`/`RpgProfileModel`/`CharacterLifeModel`/
## `SaveManager`: id `hero_<hex>`, случайные имя, народ, класс (5 базовых
## архетипов), предыстория, навыки, заклинания (кастеры, уровень <= 1),
## способности (min_level <= 1), экипировка под proficiencies класса,
## стартовый инвентарь (настои), характеристики (перестановка стандартного
## массива + расовые бонусы), редкость N/R, внешность, личность и личная цель.
##
## Конфигурация (data/hero_generator.json) и каталоги `data/rpg/*` передаются
## вызывающим; входные словари/массивы не мутируются. Собственный PRNG
## (xorshift32 + FNV-1a) не зависит от глобального RNG и версии движка.

const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")

const ABILITY_IDS := ["STR", "DEX", "CON", "INT", "WIS", "CHA"]
const RARITY_N := "N"
const RARITY_R := "R"
const NAME_MIN_LENGTH := 3
const NAME_MAX_LENGTH := 12
const DEFAULT_SEED_STATE := 0x9E3779B9

var last_error := ""

var _profile_model = RpgProfileModel.new()
var _life_model = CharacterLifeModel.new()
var _rng_state := DEFAULT_SEED_STATE

## Минимальный встроенный шаблон на случай недоступности данных (новый герой
## без RPG-профиля, но с валидными обязательными полями и жизнью).
const FALLBACK_FORBIDDEN_NAMES := ["Рейн", "Лира", "Элвин", "Мира", "Бран", "Тим", "Кай", "Ная", "Вейла"]
const FALLBACK_CLASSES := [
	{"class_id": "class_warrior", "name": "Воин", "base_hp": 138, "base_attack": 20, "base_defense": 7},
	{"class_id": "class_archer", "name": "Лучник", "base_hp": 88, "base_attack": 22, "base_defense": 3},
	{"class_id": "class_mage", "name": "Маг", "base_hp": 86, "base_attack": 24, "base_defense": 3},
	{"class_id": "class_support", "name": "Поддержка", "base_hp": 104, "base_attack": 15, "base_defense": 5},
	{"class_id": "class_guardian", "name": "Страж", "base_hp": 172, "base_attack": 14, "base_defense": 10}
]

## Генерирует героя. `seed_value` — целое (приводится к 31-битному диапазону).
## `options`: необязательные `class_id` (принудительный класс из class_ids),
## `rarity` (N/R). Возвращает `{ok, error, seed, hero}`; при ошибке `ok=false`,
## `error` содержит причину, `hero={}`.
func generate(seed_value: Variant, catalogs: Dictionary, config: Dictionary, options: Dictionary = {}) -> Dictionary:
	last_error = ""
	var normalized_seed := _normalize_seed(seed_value)
	if normalized_seed == 0:
		normalized_seed = 1
	_rng_state = _mix_seed(normalized_seed, "hero_generator")
	var config_check := _check_config(config)
	if not config_check.is_empty():
		return _fail(config_check)
	if typeof(catalogs) != TYPE_DICTIONARY or (catalogs as Dictionary).is_empty():
		return _fail("RPG-каталоги не загружены")
	var catalog_data := catalogs as Dictionary
	var indexes_result := _build_indexes(catalog_data)
	if not bool(indexes_result["ok"]):
		return _fail(String(indexes_result["error"]))
	var indexes: Dictionary = indexes_result["indexes"]
	var config_check_error := _check_config_against_catalogs(config, indexes)
	if not config_check_error.is_empty():
		return _fail(config_check_error)

	var hero_id := _hero_id_for_seed(normalized_seed)
	var class_id := _pick_class_id(config, options)
	if class_id.is_empty():
		return _fail("не удалось выбрать класс героя")
	var template: Dictionary = (config["class_templates"] as Dictionary)[class_id]
	var class_entry: Dictionary = (indexes["classes"] as Dictionary)[class_id]
	var race_id := _pick_from_array(config["race_ids"])
	var background_id := _pick_from_array(config["background_ids"])
	var rarity := _pick_rarity(config, options)

	var rpg_result := _build_rpg(hero_id, class_id, class_entry, template, race_id, background_id, config, indexes)
	if not bool(rpg_result["ok"]):
		return _fail(String(rpg_result["error"]))
	var rpg: Dictionary = rpg_result["profile"]
	var rpg_validation: Dictionary = _profile_model.validate(rpg, catalog_data, 1, "hero %s rpg" % hero_id)
	if not bool(rpg_validation["ok"]):
		return _fail(String(rpg_validation["error"]))
	rpg = rpg_validation["profile"]

	var hero_name := _generate_name(config, hero_id)
	var context := {
		"name": hero_name,
		"class": String(class_entry.get("name", "Герой")),
		"race": String(((indexes["races"] as Dictionary)[race_id] as Dictionary).get("name", "народ")),
		"background": String(((indexes["backgrounds"] as Dictionary)[background_id] as Dictionary).get("name", "предыстория"))
	}
	var life_result := _build_life(hero_id, template, config, context)
	if not bool(life_result["ok"]):
		return _fail(String(life_result["error"]))
	var life_validation: Dictionary = _life_model.validate(life_result["life"], hero_id)
	if not bool(life_validation["ok"]):
		return _fail("некорректные данные личности: %s" % String(life_validation["error"]))

	var rarity_bonus: Dictionary = (config["rarity_bonuses"] as Dictionary).get(rarity, {})
	var max_hp := maxi(1, int(template["base_hp"]) + int(rarity_bonus.get("hp", 0)))
	var attack := maxi(0, int(template["base_attack"]) + int(rarity_bonus.get("attack", 0)))
	var defense := maxi(0, int(template["base_defense"]) + int(rarity_bonus.get("defense", 0)))
	var appearance: Dictionary = _build_appearance(config)
	var hero := {
		"id": hero_id,
		"name": hero_name,
		"class": context["class"],
		"rarity": rarity,
		"level": 1,
		"hp": max_hp,
		"max_hp": max_hp,
		"attack": attack,
		"defense": defense,
		"alive": true,
		"xp": 0,
		"generation_seed": normalized_seed,
		"appearance": appearance,
		"life": life_validation["life"],
		"rpg": rpg
	}
	return {"ok": true, "error": "", "seed": normalized_seed, "hero": hero}

## Резервный герой без RPG-профиля (если конфигурация или каталоги
## недоступны): гарантированно валиден для CharacterLifeModel/SaveManager.
func generate_fallback(seed_value: Variant) -> Dictionary:
	last_error = ""
	var normalized_seed := _normalize_seed(seed_value)
	if normalized_seed == 0:
		normalized_seed = 1
	_rng_state = _mix_seed(normalized_seed, "hero_fallback")
	var hero_id := _hero_id_for_seed(normalized_seed)
	var template: Dictionary = FALLBACK_CLASSES[_randi_range(0, FALLBACK_CLASSES.size() - 1)]
	var hero_name := _generate_name_from_pools(
		["б", "в", "г", "д", "ж", "з", "к", "л", "м", "н", "п", "р", "с", "т", "ф", "х", "ш"],
		["а", "е", "и", "о", "у", "я", "э", "ю"],
		["", "н", "р", "л", "с", "т", "к", "м", "ль", "нь"],
		FALLBACK_FORBIDDEN_NAMES,
		40
	)
	if hero_name.is_empty():
		hero_name = "Путник-%s" % hero_id.trim_prefix("hero_").substr(0, 4).to_upper()
	var life := _life_model.default_life()
	var personality: Dictionary = life["personality"]
	personality["bio"] = "Новый герой гильдии у подножия Бесконечной Башни. Прошлое ещё не написано."
	personality["strengths"] = ["Стойкость"]
	personality["weaknesses"] = ["Недостаточно опыта"]
	personality["preferences"] = ["Первые этажи Башни"]
	var traits: Dictionary = {}
	for key in CharacterLifeModel.TRAIT_KEYS:
		traits[key] = _randi_range(20, 90)
	personality["traits"] = traits
	var hero := {
		"id": hero_id,
		"name": hero_name,
		"class": String(template["name"]),
		"rarity": RARITY_N,
		"level": 1,
		"hp": int(template["base_hp"]),
		"max_hp": int(template["base_hp"]),
		"attack": int(template["base_attack"]),
		"defense": int(template["base_defense"]),
		"alive": true,
		"xp": 0,
		"generation_seed": normalized_seed,
		"appearance": {
			"hair": "тёмно-русые",
			"eyes": "серые",
			"build": "крепкая",
			"height_cm": _randi_range(155, 190),
			"feature": "обветренное лицо"
		},
		"life": life
	}
	return {"ok": true, "error": "", "seed": normalized_seed, "hero": hero}

## Проверка, что запись героя валидна для RPG-профиля и личности (уровень 1).
func validate_hero(hero: Variant, catalogs: Dictionary) -> Dictionary:
	if typeof(hero) != TYPE_DICTIONARY:
		return {"ok": false, "error": "герой не является объектом"}
	var source: Dictionary = hero
	for field in ["id", "name", "class", "rarity"]:
		if typeof(source.get(field, null)) != TYPE_STRING or String(source[field]).strip_edges().is_empty():
			return {"ok": false, "error": "поле %s должно быть непустой строкой" % field}
	if not _is_integral(source.get("level", null)) or int(source["level"]) != 1:
		return {"ok": false, "error": "уровень нового героя должен быть 1"}
	if not _is_integral(source.get("xp", null)) or int(source["xp"]) != 0:
		return {"ok": false, "error": "опыт нового героя должен быть 0"}
	if not _is_integral(source.get("max_hp", null)) or int(source["max_hp"]) < 1:
		return {"ok": false, "error": "max_hp должен быть не меньше 1"}
	if not _is_integral(source.get("hp", null)) or int(source["hp"]) != int(source["max_hp"]):
		return {"ok": false, "error": "hp должен совпадать с max_hp"}
	for field in ["attack", "defense"]:
		if not _is_integral(source.get(field, null)) or int(source[field]) < 0:
			return {"ok": false, "error": "%s должен быть неотрицательным целым" % field}
	if not ["N", "R", "SR", "SSR"].has(String(source["rarity"]).strip_edges()):
		return {"ok": false, "error": "rarity должна быть одной из N/R/SR/SSR"}
	if source.has("generation_seed"):
		if not _is_integral(source["generation_seed"]) or int(source["generation_seed"]) < 0:
			return {"ok": false, "error": "generation_seed должен быть неотрицательным целым"}
	if source.has("appearance"):
		var appearance_error := _validate_appearance(source["appearance"])
		if not appearance_error.is_empty():
			return {"ok": false, "error": appearance_error}
	var life_result: Dictionary = _life_model.validate(source.get("life", null), String(source["id"]).strip_edges())
	if not bool(life_result["ok"]):
		return {"ok": false, "error": "личность: %s" % String(life_result["error"])}
	if source.has("rpg"):
		if catalogs.is_empty():
			return {"ok": false, "error": "RPG-каталоги не загружены"}
		var rpg_result: Dictionary = _profile_model.validate(source["rpg"], catalogs, 1, "герой %s rpg" % String(source["id"]))
		if not bool(rpg_result["ok"]):
			return {"ok": false, "error": String(rpg_result["error"])}
	return {"ok": true, "error": ""}

func _validate_appearance(raw: Variant) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return "appearance должен быть объектом"
	var appearance: Dictionary = raw
	for key in appearance.keys():
		if not ["hair", "eyes", "build", "feature", "height_cm"].has(String(key)):
			return "appearance: неизвестное поле %s" % String(key)
	for field in ["hair", "eyes", "build", "feature"]:
		if typeof(appearance.get(field, null)) != TYPE_STRING or String(appearance[field]).strip_edges().is_empty():
			return "appearance.%s должен быть непустой строкой" % field
	if not _is_integral(appearance.get("height_cm", null)):
		return "appearance.height_cm должен быть целым числом"
	var height := int(appearance["height_cm"])
	if height < 50 or height > 250:
		return "appearance.height_cm должен быть в диапазоне 50..250"
	return ""

# --- Построение RPG-профиля -------------------------------------------------

func _build_rpg(hero_id: String, class_id: String, class_entry: Dictionary, template: Dictionary, race_id: String, background_id: String, config: Dictionary, indexes: Dictionary) -> Dictionary:
	var ability_scores := _build_ability_scores(template, config)
	var skills_result := _build_skills(class_entry, background_id, indexes)
	if not bool(skills_result["ok"]):
		return {"ok": false, "error": String(skills_result["error"]), "profile": {}}
	var proficiencies: Array = []
	var raw_proficiencies: Variant = class_entry.get("proficiencies", [])
	if typeof(raw_proficiencies) == TYPE_ARRAY:
		for entry in (raw_proficiencies as Array):
			if typeof(entry) == TYPE_STRING and not String(entry).strip_edges().is_empty():
				proficiencies.append(String(entry).strip_edges())
	var spells_result := _build_spells(class_id, class_entry, template, indexes)
	if not bool(spells_result["ok"]):
		return {"ok": false, "error": String(spells_result["error"]), "profile": {}}
	var abilities_result := _build_abilities(class_id, class_entry, template, indexes)
	if not bool(abilities_result["ok"]):
		return {"ok": false, "error": String(abilities_result["error"]), "profile": {}}
	var equipment := _build_equipment(template)
	var inventory := [{"item_id": String(config["potion_item_id"]), "quantity": int(config["potion_quantity"])}]
	return {
		"ok": true,
		"error": "",
		"profile": {
			"race_id": race_id,
			"class_id": class_id,
			"subclass_id": null,
			"background_id": background_id,
			"ability_scores": ability_scores,
			"skills": skills_result["skills"],
			"proficiencies": proficiencies,
			"known_spells": spells_result["spells"],
			"abilities": abilities_result["abilities"],
			"equipment": equipment,
			"inventory": inventory
		}
	}

func _build_ability_scores(template: Dictionary, config: Dictionary) -> Dictionary:
	var sorted_values: Array = []
	for value in (config["standard_array"] as Array):
		sorted_values.append(int(value))
	sorted_values.sort()
	sorted_values.reverse()
	var priority: Array = template["ability_priority"]
	var primary_count := clampi(int(config["primary_ability_count"]), 1, sorted_values.size())
	var rest: Array = []
	for index in range(primary_count, sorted_values.size()):
		rest.append(int(sorted_values[index]))
	_shuffle(rest)
	var scores := {}
	for index in range(priority.size()):
		var ability_id := String(priority[index])
		if index < primary_count:
			scores[ability_id] = int(sorted_values[index])
		else:
			scores[ability_id] = int(rest[index - primary_count])
	return scores

func _build_skills(class_entry: Dictionary, background_id: String, indexes: Dictionary) -> Dictionary:
	var background: Dictionary = (indexes["backgrounds"] as Dictionary)[background_id]
	var background_skills: Array = []
	var raw_background_skills: Variant = background.get("skill_ids", [])
	if typeof(raw_background_skills) == TYPE_ARRAY:
		for entry in (raw_background_skills as Array):
			if typeof(entry) == TYPE_STRING and not String(entry).strip_edges().is_empty():
				background_skills.append(String(entry).strip_edges())
	var skills: Array = []
	for skill_id in background_skills:
		if not skills.has(skill_id):
			skills.append(skill_id)
	var raw_choices: Variant = class_entry.get("skill_choices", {})
	var options: Array = []
	var choose := 0
	if typeof(raw_choices) == TYPE_DICTIONARY:
		var choices: Dictionary = raw_choices
		if typeof(choices.get("options", null)) == TYPE_ARRAY:
			for entry in (choices["options"] as Array):
				if typeof(entry) == TYPE_STRING and not String(entry).strip_edges().is_empty():
					var option := String(entry).strip_edges()
					if not background_skills.has(option) and not options.has(option):
						options.append(option)
		if _is_integral(choices.get("choose", null)):
			choose = maxi(0, int(choices["choose"]))
	var extras: Array = []
	for option in options:
		extras.append(option)
	_shuffle(extras)
	var pick_count := mini(choose, extras.size())
	for index in range(pick_count):
		if not skills.has(String(extras[index])):
			skills.append(String(extras[index]))
	return {"ok": true, "error": "", "skills": skills}

func _build_spells(class_id: String, class_entry: Dictionary, template: Dictionary, indexes: Dictionary) -> Dictionary:
	var class_spells: Array = []
	var raw_class_spells: Variant = class_entry.get("spell_ids", [])
	if typeof(raw_class_spells) == TYPE_ARRAY:
		for entry in (raw_class_spells as Array):
			if typeof(entry) == TYPE_STRING:
				class_spells.append(String(entry).strip_edges())
	var spells_index: Dictionary = indexes["spells"] as Dictionary
	var picked: Array = []
	for source_list in [template["guaranteed_spells"], template["spell_pool"]]:
		for raw_id in (source_list as Array):
			var spell_id := String(raw_id)
			if picked.has(spell_id):
				continue
			if not class_spells.has(spell_id):
				return {"ok": false, "error": "заклинание %s недоступно классу %s" % [spell_id, class_id], "spells": []}
			if not spells_index.has(spell_id):
				return {"ok": false, "error": "заклинание %s отсутствует в каталоге" % spell_id, "spells": []}
			var spell_entry: Dictionary = spells_index[spell_id]
			var level_value: Variant = spell_entry.get("level", null)
			if not _is_integral(level_value) or int(level_value) > 1 or int(level_value) < 0:
				return {"ok": false, "error": "заклинание %s должно быть уровня 0 или 1" % spell_id, "spells": []}
			picked.append(spell_id)
	var guaranteed: Array = []
	for raw_id in (template["guaranteed_spells"] as Array):
		var spell_id := String(raw_id)
		if not guaranteed.has(spell_id):
			guaranteed.append(spell_id)
	var pool: Array = []
	for raw_id in (template["spell_pool"] as Array):
		var spell_id := String(raw_id)
		if not guaranteed.has(spell_id) and not pool.has(spell_id):
			pool.append(spell_id)
	_shuffle(pool)
	var result: Array = []
	var total_limit := int(template["spell_pick"])
	if guaranteed.size() > total_limit:
		return {"ok": false, "error": "spell_pick (%d) меньше числа гарантированных заклинаний (%d)" % [total_limit, guaranteed.size()], "spells": []}
	for entry in guaranteed:
		if result.size() >= total_limit:
			break
		result.append(entry)
	for entry in pool:
		if result.size() >= total_limit:
			break
		result.append(entry)
	return {"ok": true, "error": "", "spells": result}

func _build_abilities(class_id: String, class_entry: Dictionary, template: Dictionary, indexes: Dictionary) -> Dictionary:
	var class_abilities: Array = []
	var raw_class_abilities: Variant = class_entry.get("ability_ids", [])
	if typeof(raw_class_abilities) == TYPE_ARRAY:
		for entry in (raw_class_abilities as Array):
			if typeof(entry) == TYPE_STRING:
				class_abilities.append(String(entry).strip_edges())
	var abilities_index: Dictionary = indexes["class_abilities"] as Dictionary
	var pool: Array = []
	for raw_id in (template["ability_pool"] as Array):
		var ability_id := String(raw_id)
		if not class_abilities.has(ability_id):
			return {"ok": false, "error": "способность %s не принадлежит классу %s" % [ability_id, class_id], "abilities": []}
		if not abilities_index.has(ability_id):
			return {"ok": false, "error": "способность %s отсутствует в каталоге" % ability_id, "abilities": []}
		var ability_entry: Dictionary = abilities_index[ability_id]
		var min_level_value: Variant = ability_entry.get("min_level", 1)
		if not _is_integral(min_level_value) or int(min_level_value) > 1:
			return {"ok": false, "error": "способность %s требует уровень выше 1" % ability_id, "abilities": []}
		if not pool.has(ability_id):
			pool.append(ability_id)
	_shuffle(pool)
	var pick := clampi(int(template["ability_pick"]), 0, pool.size())
	var result: Array = []
	for index in range(pick):
		result.append(pool[index])
	return {"ok": true, "error": "", "abilities": result}

func _build_equipment(template: Dictionary) -> Dictionary:
	var equipment := {}
	var weapon_pool: Array = template["weapon_pool"]
	if not weapon_pool.is_empty():
		equipment["weapon"] = _pick_from_array(weapon_pool)
	else:
		equipment["weapon"] = null
	var armor_pool: Array = template["armor_pool"]
	if not armor_pool.is_empty():
		equipment["armor"] = _pick_from_array(armor_pool)
	else:
		equipment["armor"] = null
	equipment["trinket"] = _pick_from_array(template["trinket_pool"])
	return equipment

# --- Личность, внешность, имя ----------------------------------------------

func _build_life(hero_id: String, template: Dictionary, config: Dictionary, context: Dictionary) -> Dictionary:
	var score_min := int(config["personality_score_min"])
	var score_max := int(config["personality_score_max"])
	var traits := {}
	for key in CharacterLifeModel.TRAIT_KEYS:
		traits[key] = _randi_range(score_min, score_max)
	var values := {}
	for key in CharacterLifeModel.VALUE_KEYS:
		values[key] = _randi_range(score_min, score_max)
	var personality_config: Dictionary = config["personality"]
	var bio_template := String(_pick_from_array(personality_config["bios"]))
	var bio := _format_template(bio_template, context)
	if bio.is_empty():
		bio = "Новый герой гильдии у подножия Бесконечной Башни."
	var strengths: Array = _pick_distinct(personality_config["strengths"], 2)
	var weaknesses: Array = _pick_distinct(personality_config["weaknesses"], 2)
	var preferences: Array = _pick_distinct(personality_config["preferences"], 2)
	var goals: Array = []
	var goal_templates: Array = config["goal_templates"]
	if not goal_templates.is_empty():
		var goal_template: Dictionary = goal_templates[_randi_range(0, goal_templates.size() - 1)]
		var id_suffix := String(hero_id).trim_prefix("hero_")
		goals.append({
			"id": "goal_%s_%s" % [id_suffix, String(goal_template["id_suffix"])],
			"title": _format_template(String(goal_template["title"]), context),
			"description": _format_template(String(goal_template["description"]), context),
			"progress": 0,
			"status": "active",
			"trigger": String(goal_template["trigger"]),
			"progress_per_trigger": int(goal_template["progress_per_trigger"])
		})
	var default_state: Dictionary = _life_model.default_life()["state"]
	return {
		"ok": true,
		"error": "",
		"life": {
			"personality": {
				"traits": traits,
				"values": values,
				"bio": bio,
				"strengths": strengths,
				"weaknesses": weaknesses,
				"preferences": preferences
			},
			"state": default_state,
			"goals": goals,
			"memories": [],
			"relationships": {}
		}
	}

func _build_appearance(config: Dictionary) -> Dictionary:
	var appearance_config: Dictionary = config["appearance"]
	return {
		"hair": String(_pick_from_array(appearance_config["hair_colors"])),
		"eyes": String(_pick_from_array(appearance_config["eye_colors"])),
		"build": String(_pick_from_array(appearance_config["builds"])),
		"height_cm": _randi_range(int(appearance_config["min_height_cm"]), int(appearance_config["max_height_cm"])),
		"feature": String(_pick_from_array(appearance_config["features"]))
	}

## Детерминированное имя из тех же пулов, что и у героя (используется
## генератором обывателей). Не меняет состояние RNG генератора героев и не
## требует полной валидности конфигурации: нужны только поля пулов имён.
## Возвращает "" при недоступных пулах.
func generate_person_name(seed_value: Variant, config: Dictionary) -> String:
	var normalized_seed := _normalize_seed(seed_value)
	if normalized_seed == 0:
		normalized_seed = 1
	if typeof(config.get("name_onsets", null)) != TYPE_ARRAY or (config["name_onsets"] as Array).is_empty():
		return ""
	if typeof(config.get("name_vowels", null)) != TYPE_ARRAY or (config["name_vowels"] as Array).is_empty():
		return ""
	var forbidden: Array = []
	var raw_forbidden: Variant = config.get("forbidden_names", [])
	if typeof(raw_forbidden) == TYPE_ARRAY:
		for entry in (raw_forbidden as Array):
			if typeof(entry) == TYPE_STRING:
				forbidden.append(String(entry))
	var max_attempts := 40
	if _is_integral(config.get("max_name_attempts", null)):
		max_attempts = clampi(int(config["max_name_attempts"]), 1, 100)
	var saved_state := _rng_state
	_rng_state = _mix_seed(normalized_seed, "person_name")
	var generated := _generate_name_from_pools(config["name_onsets"], config["name_vowels"], config.get("name_codas", []), forbidden, max_attempts)
	_rng_state = saved_state
	return generated

func _generate_name(config: Dictionary, hero_id: String) -> String:
	var forbidden: Array = config["forbidden_names"]
	var generated := _generate_name_from_pools(config["name_onsets"], config["name_vowels"], config["name_codas"], forbidden, int(config["max_name_attempts"]))
	if generated.is_empty():
		var suffix := hero_id.trim_prefix("hero_").substr(0, 4).to_upper()
		generated = "Путник-%s" % suffix
	return generated

func _generate_name_from_pools(onsets: Variant, vowels: Variant, codas: Variant, forbidden: Array, max_attempts: int) -> String:
	var onset_list: Array = onsets if typeof(onsets) == TYPE_ARRAY else []
	var vowel_list: Array = vowels if typeof(vowels) == TYPE_ARRAY else []
	var coda_list: Array = codas if typeof(codas) == TYPE_ARRAY else []
	if onset_list.is_empty() or vowel_list.is_empty():
		return ""
	var forbidden_lower := {}
	for entry in forbidden:
		forbidden_lower[String(entry).strip_edges().to_lower()] = true
	for _attempt in range(max_attempts):
		var syllable_count := _randi_range(2, 3)
		var text := ""
		for index in range(syllable_count):
			text += String(onset_list[_randi_range(0, onset_list.size() - 1)])
			text += String(vowel_list[_randi_range(0, vowel_list.size() - 1)])
			if not coda_list.is_empty() and _randi_range(0, 1) == 1:
				text += String(coda_list[_randi_range(0, coda_list.size() - 1)])
		if text.length() < NAME_MIN_LENGTH or text.length() > NAME_MAX_LENGTH:
			continue
		var generated := text.substr(0, 1).to_upper() + text.substr(1)
		if forbidden_lower.has(generated.to_lower()):
			continue
		return generated
	return ""

func _format_template(template: String, context: Dictionary) -> String:
	var text := template
	for key in context.keys():
		text = text.replace("{%s}" % String(key), String(context[key]))
	return text.strip_edges()

func _pick_distinct(source: Variant, count: int) -> Array:
	if typeof(source) != TYPE_ARRAY:
		return []
	var pool: Array = []
	for entry in (source as Array):
		if typeof(entry) == TYPE_STRING and not String(entry).strip_edges().is_empty():
			pool.append(String(entry).strip_edges())
	_shuffle(pool)
	var result: Array = []
	for index in range(mini(count, pool.size())):
		result.append(pool[index])
	return result

# --- Выбор из пулов ---------------------------------------------------------

func _pick_class_id(config: Dictionary, options: Dictionary) -> String:
	var class_ids: Array = config["class_ids"]
	var raw_forced: Variant = options.get("class_id", null)
	if typeof(raw_forced) == TYPE_STRING:
		var forced := String(raw_forced).strip_edges()
		if class_ids.has(forced):
			return forced
	return String(_pick_from_array(class_ids))

func _pick_rarity(config: Dictionary, options: Dictionary) -> String:
	var raw_forced: Variant = options.get("rarity", null)
	if typeof(raw_forced) == TYPE_STRING:
		var forced := String(raw_forced).strip_edges()
		if (config["rarity_bonuses"] as Dictionary).has(forced) and config_has_rarity(config, forced):
			return forced
	var entries: Array = config["rarity_weights"]
	var total := 0
	for entry in entries:
		total += int((entry as Dictionary)["weight"])
	var roll := _randi_range(1, maxi(1, total))
	var acc := 0
	for entry in entries:
		acc += int((entry as Dictionary)["weight"])
		if roll <= acc:
			return String((entry as Dictionary)["rarity"])
	return RARITY_N

func config_has_rarity(config: Dictionary, rarity: String) -> bool:
	for entry in (config["rarity_weights"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("rarity", "")) == rarity:
			return true
	return false

func _pick_from_array(source: Variant) -> String:
	if typeof(source) != TYPE_ARRAY or (source as Array).is_empty():
		return ""
	var array: Array = source
	return String(array[_randi_range(0, array.size() - 1)])

# --- Проверка конфигурации и каталогов -------------------------------------

func _check_config(config: Variant) -> String:
	if typeof(config) != TYPE_DICTIONARY or (config as Dictionary).is_empty():
		return "конфигурация генератора не загружена"
	var source: Dictionary = config
	if not _is_integral(source.get("schema_version", null)) or int(source["schema_version"]) != 1:
		return "неподдерживаемая schema_version конфигурации генератора"
	for field in ["rarity_weights", "rarity_bonuses", "class_ids", "race_ids", "background_ids", "standard_array", "primary_ability_count", "personality_score_min", "personality_score_max", "appearance", "potion_item_id", "potion_quantity", "name_onsets", "name_vowels", "name_codas", "max_name_attempts", "forbidden_names", "personality", "goal_templates", "class_templates"]:
		if not source.has(field):
			return "в конфигурации генератора отсутствует поле %s" % field
	for field in ["class_ids", "race_ids", "background_ids", "standard_array", "name_onsets", "name_vowels", "goal_templates"]:
		if typeof(source[field]) != TYPE_ARRAY or (source[field] as Array).is_empty():
			return "поле %s должно быть непустым массивом" % field
	if (source["standard_array"] as Array).size() != ABILITY_IDS.size():
		return "standard_array должен содержать 6 значений"
	for value in (source["standard_array"] as Array):
		if not _is_integral(value) or int(value) < 3 or int(value) > 20:
			return "standard_array должен содержать целые значения 3..20"
	if typeof(source["class_templates"]) != TYPE_DICTIONARY or (source["class_templates"] as Dictionary).is_empty():
		return "class_templates должен быть непустым объектом"
	for class_id_value in (source["class_ids"] as Array):
		var class_id := String(class_id_value)
		if not (source["class_templates"] as Dictionary).has(class_id):
			return "отсутствует шаблон класса %s" % class_id
		var template_value: Variant = (source["class_templates"] as Dictionary)[class_id]
		if typeof(template_value) != TYPE_DICTIONARY:
			return "class_templates.%s должен быть объектом" % class_id
		var template: Dictionary = template_value
		for field in ["base_hp", "base_attack", "base_defense", "ability_priority", "weapon_pool", "armor_pool", "trinket_pool", "spell_pool", "guaranteed_spells", "spell_pick", "ability_pool", "ability_pick"]:
			if not template.has(field):
				return "class_templates.%s: отсутствует поле %s" % [class_id, field]
		if not _is_integral(template["base_hp"]) or int(template["base_hp"]) < 1:
			return "class_templates.%s.base_hp должен быть не меньше 1" % class_id
		for stat_field in ["base_attack", "base_defense"]:
			if not _is_integral(template[stat_field]) or int(template[stat_field]) < 0:
				return "class_templates.%s.%s должен быть неотрицательным целым" % [class_id, stat_field]
		var priority_value: Variant = template["ability_priority"]
		if typeof(priority_value) != TYPE_ARRAY or (priority_value as Array).size() != ABILITY_IDS.size():
			return "class_templates.%s.ability_priority должен содержать 6 характеристик" % class_id
		var seen_abilities := {}
		for ability_value in (priority_value as Array):
			if typeof(ability_value) != TYPE_STRING or not ABILITY_IDS.has(String(ability_value)) or seen_abilities.has(String(ability_value)):
				return "class_templates.%s.ability_priority: недопустимая или повторяющаяся характеристика" % class_id
			seen_abilities[String(ability_value)] = true
		for pool_field in ["weapon_pool", "armor_pool", "trinket_pool", "spell_pool", "guaranteed_spells", "ability_pool"]:
			if typeof(template[pool_field]) != TYPE_ARRAY:
				return "class_templates.%s.%s должен быть массивом" % [class_id, pool_field]
		if (template["trinket_pool"] as Array).is_empty():
			return "class_templates.%s.trinket_pool не может быть пустым" % class_id
		if not _is_integral(template["spell_pick"]) or int(template["spell_pick"]) < 0:
			return "class_templates.%s.spell_pick должен быть неотрицательным целым" % class_id
		if not _is_integral(template["ability_pick"]) or int(template["ability_pick"]) < 0:
			return "class_templates.%s.ability_pick должен быть неотрицательным целым" % class_id
	if typeof(source["rarity_bonuses"]) != TYPE_DICTIONARY:
		return "rarity_bonuses должен быть объектом"
	if typeof(source["appearance"]) != TYPE_DICTIONARY or typeof(source["personality"]) != TYPE_DICTIONARY:
		return "appearance и personality должны быть объектами"
	if not _is_integral(source["potion_quantity"]) or int(source["potion_quantity"]) < 1 or int(source["potion_quantity"]) > 99:
		return "potion_quantity должен быть целым 1..99"
	if typeof(source["potion_item_id"]) != TYPE_STRING or String(source["potion_item_id"]).strip_edges().is_empty():
		return "potion_item_id должен быть непустой строкой"
	if not _is_integral(source["primary_ability_count"]) or int(source["primary_ability_count"]) < 1 or int(source["primary_ability_count"]) > ABILITY_IDS.size():
		return "primary_ability_count должен быть целым 1..6"
	if not _is_integral(source["personality_score_min"]) or not _is_integral(source["personality_score_max"]):
		return "personality_score_min/max должны быть целыми"
	if int(source["personality_score_min"]) < 0 or int(source["personality_score_max"]) > 100 or int(source["personality_score_min"]) > int(source["personality_score_max"]):
		return "personality_score_min/max должны быть в диапазоне 0..100 (min <= max)"
	for list_field in ["class_ids", "race_ids", "background_ids", "name_onsets", "name_vowels"]:
		if not _is_string_array(source[list_field], false):
			return "поле %s должно быть массивом непустых строк" % list_field
	if not _is_string_array(source["name_codas"], true, true) or not _is_string_array(source["forbidden_names"], true):
		return "name_codas и forbidden_names должны быть массивами строк"
	if not _is_integral(source["max_name_attempts"]) or int(source["max_name_attempts"]) < 1 or int(source["max_name_attempts"]) > 100:
		return "max_name_attempts должен быть целым 1..100"
	var weights_value: Variant = source["rarity_weights"]
	if typeof(weights_value) != TYPE_ARRAY or (weights_value as Array).is_empty():
		return "rarity_weights должен быть непустым массивом"
	for weight_entry in (weights_value as Array):
		if typeof(weight_entry) != TYPE_DICTIONARY:
			return "rarity_weights: элемент должен быть объектом"
		var weight_dict: Dictionary = weight_entry
		if not ["N", "R"].has(String(weight_dict.get("rarity", ""))):
			return "rarity_weights: редкость должна быть N или R"
		if not _is_integral(weight_dict.get("weight", null)) or int(weight_dict["weight"]) < 1:
			return "rarity_weights: вес должен быть положительным целым"
	var bonuses_value: Dictionary = source["rarity_bonuses"]
	for rarity_key in ["N", "R"]:
		if typeof(bonuses_value.get(rarity_key, null)) != TYPE_DICTIONARY:
			return "rarity_bonuses.%s должен быть объектом" % rarity_key
		var bonus_dict: Dictionary = bonuses_value[rarity_key]
		for stat_field in ["hp", "attack", "defense"]:
			if not _is_integral(bonus_dict.get(stat_field, null)) or int(bonus_dict[stat_field]) < 0:
				return "rarity_bonuses.%s.%s должен быть неотрицательным целым" % [rarity_key, stat_field]
	var appearance_value: Dictionary = source["appearance"]
	for key in ["min_height_cm", "max_height_cm"]:
		if not _is_integral(appearance_value.get(key, null)):
			return "appearance.%s должен быть целым" % key
	if int(appearance_value["min_height_cm"]) < 50 or int(appearance_value["max_height_cm"]) > 250 or int(appearance_value["min_height_cm"]) > int(appearance_value["max_height_cm"]):
		return "appearance: некорректный диапазон роста"
	for list_field in ["hair_colors", "eye_colors", "builds", "features"]:
		if not _is_string_array(appearance_value.get(list_field, null), false):
			return "appearance.%s должен быть массивом непустых строк" % list_field
	var personality_value: Dictionary = source["personality"]
	for list_field in ["bios", "strengths", "weaknesses", "preferences"]:
		if not _is_string_array(personality_value.get(list_field, null), false):
			return "personality.%s должен быть массивом непустых строк" % list_field
	for goal_template_value in (source["goal_templates"] as Array):
		if typeof(goal_template_value) != TYPE_DICTIONARY:
			return "goal_templates: элемент должен быть объектом"
		var goal_template: Dictionary = goal_template_value
		for text_field in ["id_suffix", "title", "description", "trigger"]:
			if typeof(goal_template.get(text_field, null)) != TYPE_STRING or String(goal_template[text_field]).strip_edges().is_empty():
				return "goal_templates.%s должен быть непустой строкой" % text_field
		if not CharacterLifeModel.GOAL_TRIGGERS.has(String(goal_template["trigger"]).strip_edges()):
			return "goal_templates.trigger недопустим: %s" % String(goal_template["trigger"])
		if not _is_integral(goal_template.get("progress_per_trigger", null)) or int(goal_template["progress_per_trigger"]) < 1 or int(goal_template["progress_per_trigger"]) > 100:
			return "goal_templates.progress_per_trigger должен быть целым 1..100"
	for class_id_value in (source["class_ids"] as Array):
		var class_id := String(class_id_value)
		var template: Dictionary = (source["class_templates"] as Dictionary)[class_id]
		for pool_field in ["weapon_pool", "armor_pool", "trinket_pool", "spell_pool", "guaranteed_spells", "ability_pool"]:
			if not _is_string_array(template[pool_field], true):
				return "class_templates.%s.%s должен быть массивом строк" % [class_id, pool_field]
		var guaranteed_count := (template["guaranteed_spells"] as Array).size()
		var spell_options := {}
		for spell_value in (template["guaranteed_spells"] as Array):
			spell_options[String(spell_value)] = true
		for spell_value in (template["spell_pool"] as Array):
			spell_options[String(spell_value)] = true
		var spell_pick := int(template["spell_pick"])
		if guaranteed_count > spell_pick:
			return "class_templates.%s: guaranteed_spells больше spell_pick" % class_id
		if spell_pick > spell_options.size():
			return "class_templates.%s: spell_pick больше числа доступных заклинаний" % class_id
		if int(template["ability_pick"]) > (template["ability_pool"] as Array).size():
			return "class_templates.%s: ability_pick больше ability_pool" % class_id
	return ""

func _is_string_array(raw: Variant, allow_empty_list: bool, allow_empty_items: bool = false) -> bool:
	if typeof(raw) != TYPE_ARRAY:
		return false
	var values: Array = raw
	if values.is_empty():
		return allow_empty_list
	for value in values:
		if typeof(value) != TYPE_STRING:
			return false
		if not allow_empty_items and String(value).strip_edges().is_empty():
			return false
	return true

func _check_config_against_catalogs(config: Dictionary, indexes: Dictionary) -> String:
	var classes_index: Dictionary = indexes["classes"] as Dictionary
	var races_index: Dictionary = indexes["races"] as Dictionary
	var backgrounds_index: Dictionary = indexes["backgrounds"] as Dictionary
	var skills_index: Dictionary = indexes["skills"] as Dictionary
	var items_index: Dictionary = indexes["items"] as Dictionary
	for class_id_value in (config["class_ids"] as Array):
		var class_id := String(class_id_value)
		if not classes_index.has(class_id):
			return "класс %s отсутствует в каталоге classes" % class_id
	for race_id_value in (config["race_ids"] as Array):
		if not races_index.has(String(race_id_value)):
			return "народ %s отсутствует в каталоге races" % String(race_id_value)
	for background_id_value in (config["background_ids"] as Array):
		var background_id := String(background_id_value)
		if not backgrounds_index.has(background_id):
			return "предыстория %s отсутствует в каталоге backgrounds" % background_id
		var background: Dictionary = backgrounds_index[background_id]
		var raw_skill_ids: Variant = background.get("skill_ids", [])
		if typeof(raw_skill_ids) != TYPE_ARRAY or (raw_skill_ids as Array).is_empty():
			return "предыстория %s не задаёт навыков" % background_id
		for skill_value in (raw_skill_ids as Array):
			if typeof(skill_value) != TYPE_STRING or not skills_index.has(String(skill_value).strip_edges()):
				return "навык предыстории %s отсутствует в каталоге skills" % background_id
	var potion_id := String(config["potion_item_id"])
	if not items_index.has(potion_id):
		return "предмет стартового инвентаря %s отсутствует в каталоге items" % potion_id
	if not _profile_model.is_healing_consumable(items_index[potion_id]):
		return "предмет %s не является лечебным расходуемым" % potion_id
	var class_templates: Dictionary = config["class_templates"] as Dictionary
	for class_id_value in (config["class_ids"] as Array):
		var class_id := String(class_id_value)
		var template: Dictionary = class_templates[class_id] as Dictionary
		var class_entry: Dictionary = classes_index[class_id] as Dictionary
		var class_proficiencies: Array = []
		for proficiency_value in (class_entry.get("proficiencies", []) as Array):
			class_proficiencies.append(String(proficiency_value))
		for weapon_id in (template["weapon_pool"] as Array):
			var weapon_error := _check_item_type(items_index, String(weapon_id), ["weapon"], "class_templates.%s.weapon_pool" % class_id)
			if not weapon_error.is_empty():
				return weapon_error
			var weapon_entry: Dictionary = items_index[String(weapon_id)]
			var weapon_category := String(weapon_entry.get("weapon_category", ""))
			var required_weapon_proficiency := ""
			if weapon_category.begins_with("simple_"):
				required_weapon_proficiency = "weapons_simple"
			elif weapon_category.begins_with("martial_"):
				required_weapon_proficiency = "weapons_martial"
			if required_weapon_proficiency.is_empty() or not class_proficiencies.has(required_weapon_proficiency):
				return "class_templates.%s.weapon_pool: оружие %s не входит во владения класса" % [class_id, String(weapon_id)]
		for armor_id in (template["armor_pool"] as Array):
			var armor_error := _check_item_type(items_index, String(armor_id), ["armor", "shield"], "class_templates.%s.armor_pool" % class_id)
			if not armor_error.is_empty():
				return armor_error
			var armor_entry: Dictionary = items_index[String(armor_id)]
			var required_armor_proficiency := ""
			if String(armor_entry.get("item_type", "")) == "shield":
				required_armor_proficiency = "shield"
			else:
				var armor_category := String(armor_entry.get("armor_category", ""))
				if ["light", "medium", "heavy"].has(armor_category):
					required_armor_proficiency = "armor_%s" % armor_category
			if required_armor_proficiency.is_empty() or not class_proficiencies.has(required_armor_proficiency):
				return "class_templates.%s.armor_pool: предмет %s не входит во владения класса" % [class_id, String(armor_id)]
		for trinket_id in (template["trinket_pool"] as Array):
			if not items_index.has(String(trinket_id)):
				return "class_templates.%s.trinket_pool: предмет %s отсутствует в каталоге items" % [class_id, String(trinket_id)]
		var class_spells: Array = class_entry.get("spell_ids", [])
		var spells_index: Dictionary = indexes["spells"] as Dictionary
		for source_name in ["spell_pool", "guaranteed_spells"]:
			for spell_id_value in (template[source_name] as Array):
				var spell_id := String(spell_id_value)
				if not class_spells.has(spell_id):
					return "class_templates.%s.%s: заклинание %s недоступно классу" % [class_id, source_name, spell_id]
				if not spells_index.has(spell_id):
					return "class_templates.%s.%s: заклинание %s отсутствует в каталоге spells" % [class_id, source_name, spell_id]
				var level_value: Variant = (spells_index[spell_id] as Dictionary).get("level", null)
				if not _is_integral(level_value) or int(level_value) > 1:
					return "class_templates.%s.%s: заклинание %s должно быть уровня 0 или 1" % [class_id, source_name, spell_id]
		var class_abilities: Array = class_entry.get("ability_ids", [])
		var abilities_index: Dictionary = indexes["class_abilities"] as Dictionary
		for ability_id_value in (template["ability_pool"] as Array):
			var ability_id := String(ability_id_value)
			if not class_abilities.has(ability_id):
				return "class_templates.%s.ability_pool: способность %s не принадлежит классу" % [class_id, ability_id]
			if not abilities_index.has(ability_id):
				return "class_templates.%s.ability_pool: способность %s отсутствует в каталоге" % [class_id, ability_id]
			var min_level_value: Variant = (abilities_index[ability_id] as Dictionary).get("min_level", 1)
			if not _is_integral(min_level_value) or int(min_level_value) > 1:
				return "class_templates.%s.ability_pool: способность %s требует уровень выше 1" % [class_id, ability_id]
	return ""

func _check_item_type(items_index: Dictionary, item_id: String, allowed_types: Array, label: String) -> String:
	if not items_index.has(item_id):
		return "%s: предмет %s отсутствует в каталоге items" % [label, item_id]
	var item: Dictionary = items_index[item_id]
	if not allowed_types.has(String(item.get("item_type", ""))):
		return "%s: предмет %s недопустимого типа %s" % [label, item_id, String(item.get("item_type", ""))]
	return ""

func _build_indexes(catalogs: Dictionary) -> Dictionary:
	var indexes := {}
	for catalog_name in ["classes", "races", "backgrounds", "skills", "class_abilities", "spells", "items"]:
		var raw: Variant = catalogs.get(catalog_name, null)
		if typeof(raw) != TYPE_ARRAY:
			return {"ok": false, "error": "каталог %s отсутствует или повреждён" % catalog_name, "indexes": {}}
		var index := {}
		for entry in (raw as Array):
			if typeof(entry) == TYPE_DICTIONARY and typeof(entry.get("id", null)) == TYPE_STRING:
				var entry_id := String(entry["id"]).strip_edges()
				if not entry_id.is_empty():
					index[entry_id] = entry
		if index.is_empty():
			return {"ok": false, "error": "каталог %s пуст" % catalog_name, "indexes": {}}
		indexes[catalog_name] = index
	return {"ok": true, "error": "", "indexes": indexes}

# --- Детерминированный PRNG -------------------------------------------------

func _normalize_seed(value: Variant) -> int:
	var seed_number := 0
	if typeof(value) == TYPE_INT:
		seed_number = int(value)
	elif typeof(value) == TYPE_FLOAT:
		var number := float(value)
		if is_finite(number):
			seed_number = int(number)
	elif typeof(value) == TYPE_STRING and String(value).is_valid_int():
		seed_number = String(value).to_int()
	if seed_number < 0:
		seed_number = -seed_number
	return seed_number & 0x7fffffff

func _mix_seed(seed_number: int, salt: String) -> int:
	var state := _fnv1a32("%s|%d" % [salt, seed_number])
	if state == 0:
		state = DEFAULT_SEED_STATE
	return state

func _next_u32() -> int:
	var x := _rng_state & 0xFFFFFFFF
	x = x ^ ((x << 13) & 0xFFFFFFFF)
	x = x ^ (x >> 17)
	x = x ^ ((x << 5) & 0xFFFFFFFF)
	_rng_state = x & 0xFFFFFFFF
	return _rng_state

func _randi_range(minimum: int, maximum: int) -> int:
	if maximum <= minimum:
		_next_u32()
		return minimum
	var span := maximum - minimum + 1
	return minimum + int(_next_u32() % span)

func _shuffle(values: Array) -> void:
	for index in range(values.size() - 1, 0, -1):
		var other := _randi_range(0, index)
		var temp: Variant = values[index]
		values[index] = values[other]
		values[other] = temp

func _hero_id_for_seed(seed_number: int) -> String:
	var hash_value := _fnv1a32("hero_id|%d" % seed_number)
	return "hero_%08x" % hash_value

func _fnv1a32(text: String) -> int:
	var hash_value := 2166136261
	for index in range(text.length()):
		hash_value = hash_value ^ text.unicode_at(index)
		hash_value = (hash_value * 16777619) & 0xFFFFFFFF
	return hash_value & 0xFFFFFFFF

func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return int(value) >= -2147483648 and int(value) <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _fail(message: String) -> Dictionary:
	last_error = message
	return {"ok": false, "error": message, "seed": 0, "hero": {}}
