extends RefCounted

## Доменный генератор обывателя/ремесленника (этап 38, слой Domain).
## По детерминированному seed создаёт запись жителя гильдии:
## id `civ_<hex>`, оригинальное имя из пулов генератора героев (через
## `HeroGenerator.generate_person_name`), профессию из `data/professions.json`,
## редкость N/R профессии, предрасположенность (талант к одному из 5 боевых
## классов ИЛИ к ремеслу), характер/жизненный профиль (`CharacterLifeModel`,
## валиден) и внешность для процедурного портрета/спрайта. Входные словари не
## мутируются; PRNG собственный (xorshift32 + FNV-1a), не зависит от
## глобального RNG движка и версии Godot.

const HeroGenerator = preload("res://scripts/domain/heroes/hero_generator.gd")
const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")

const RARITIES := ["N", "R"]
const NAME_MIN_LENGTH := 3
const NAME_MAX_LENGTH := 12
const DEFAULT_SEED_STATE := 0x9E3779B9
const TALENT_CLASS := "class"
const TALENT_CRAFT := "craft"
const MAX_ID_LENGTH := 64

var last_error := ""

var _hero_generator = HeroGenerator.new()
var _life_model = CharacterLifeModel.new()
var _rng_state := DEFAULT_SEED_STATE

## Генерирует жителя. `seed_value` — целое (приводится к 31-битному диапазону).
## `profession` — запись профессии из `data/professions.json`. `config` —
## конфигурация генератора героев (`data/hero_generator.json`: пулы имён,
## внешности и черт характера). `options` (необязательно): `talent`
## (`{class_chance_percent, class_ids}` из professions.json), `class_names`
## (`{class_id: отображаемое имя}`), `force_talent_type` (`class`/`craft`
## для тестов и инструментов), `force_class_id`.
## Возвращает `{ok, error, seed, resident}`; при ошибке `ok=false`, `error`
## содержит причину, `resident={}`.
func generate(seed_value: Variant, profession: Dictionary, config: Dictionary, options: Dictionary = {}) -> Dictionary:
	last_error = ""
	var normalized_seed := _normalize_seed(seed_value)
	if normalized_seed == 0:
		normalized_seed = 1
	_rng_state = _mix_seed(normalized_seed, "citizen_generator")
	var profession_check := _check_profession(profession)
	if not profession_check.is_empty():
		return _fail(profession_check)
	var config_check := _check_config(config)
	if not config_check.is_empty():
		return _fail(config_check)
	var talent_options := _resolve_talent_options(options)
	if not bool(talent_options["ok"]):
		return _fail(String(talent_options["error"]))
	var resident_id := _resident_id_for_seed(normalized_seed)
	if resident_id.is_empty() or resident_id.length() > MAX_ID_LENGTH or not _is_slug(resident_id):
		return _fail("не удалось построить корректный id жителя")
	var profession_id := String(profession["id"]).strip_edges()
	var profession_name := String(profession["name"]).strip_edges()
	var rarity := String(profession["rarity"]).strip_edges()
	var resident_name := _generate_name(config, normalized_seed, resident_id)
	if resident_name.is_empty():
		return _fail("не удалось сгенерировать имя жителя")
	var talent := _build_talent(profession_id, profession_name, options, talent_options)
	if String(talent.get("type", "")).is_empty():
		return _fail("не удалось определить предрасположенность жителя")
	var appearance := _build_appearance(config)
	var appearance_error := validate_appearance(appearance)
	if not appearance_error.is_empty():
		return _fail(appearance_error)
	var life := _build_life(resident_id, resident_name, profession, config)
	if life.is_empty():
		return _fail("не удалось собрать валидный профиль личности жителя")
	return {
		"ok": true,
		"error": "",
		"seed": normalized_seed,
		"resident": {
			"id": resident_id,
			"name": resident_name,
			"profession_id": profession_id,
			"rarity": rarity,
			"talent": talent,
			"mastery": 0,
			"mastery_level": "apprentice",
			"generation_seed": normalized_seed,
			"appearance": appearance,
			"life": life
		}
	}

## Проверка внешности жителя (совместима с полями appearance героя).
func validate_appearance(raw: Variant) -> String:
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

# --- Сборка частей записи ----------------------------------------------------

func _generate_name(config: Dictionary, seed_number: int, resident_id: String) -> String:
	var name_seed := _fnv1a32("citizen_name|%d|%s" % [seed_number, resident_id]) & 0x7fffffff
	if name_seed == 0:
		name_seed = 1
	var generated := _hero_generator.generate_person_name(name_seed, config)
	if generated.is_empty():
		var suffix := resident_id.trim_prefix("civ_").substr(0, 4).to_upper()
		generated = "Житель-%s" % suffix
	return generated

func _build_talent(profession_id: String, profession_name: String, options: Dictionary, talent_options: Dictionary) -> Dictionary:
	var forced_type := String(options.get("force_talent_type", "")).strip_edges()
	var class_ids: Array = talent_options["class_ids"]
	var class_names: Dictionary = talent_options["class_names"]
	var is_class := false
	if forced_type == TALENT_CLASS:
		is_class = true
	elif forced_type == TALENT_CRAFT:
		is_class = false
	else:
		var chance := int(talent_options["class_chance_percent"])
		var roll := _randi_range(1, 100)
		is_class = roll <= chance
	if is_class:
		var class_id := ""
		var forced_class := String(options.get("force_class_id", "")).strip_edges()
		if not forced_class.is_empty() and class_ids.has(forced_class):
			class_id = forced_class
		elif not class_ids.is_empty():
			class_id = String(class_ids[_randi_range(0, class_ids.size() - 1)])
		if class_id.is_empty():
			return {}
		var label := String(class_names.get(class_id, "")).strip_edges()
		if label.is_empty():
			label = class_id
		return {"type": TALENT_CLASS, "class_id": class_id, "label": label}
	var craft_label := "Ремесло: %s" % profession_name
	return {"type": TALENT_CRAFT, "craft_id": profession_id, "label": craft_label}

func _build_appearance(config: Dictionary) -> Dictionary:
	var appearance_config: Dictionary = config["appearance"]
	return {
		"hair": String(_pick_from_array(appearance_config["hair_colors"])),
		"eyes": String(_pick_from_array(appearance_config["eye_colors"])),
		"build": String(_pick_from_array(appearance_config["builds"])),
		"height_cm": _randi_range(int(appearance_config["min_height_cm"]), int(appearance_config["max_height_cm"])),
		"feature": String(_pick_from_array(appearance_config["features"]))
	}

func _build_life(resident_id: String, resident_name: String, profession: Dictionary, config: Dictionary) -> Dictionary:
	var score_min := int(config["personality_score_min"])
	var score_max := int(config["personality_score_max"])
	var traits := {}
	for key in CharacterLifeModel.TRAIT_KEYS:
		traits[key] = _randi_range(score_min, score_max)
	var values := {}
	for key in CharacterLifeModel.VALUE_KEYS:
		values[key] = _randi_range(score_min, score_max)
	var personality_config: Dictionary = config["personality"]
	var bio_templates: Array = profession.get("bios", [])
	var bio := ""
	if not bio_templates.is_empty():
		var template := String(bio_templates[_randi_range(0, bio_templates.size() - 1)])
		bio = template.replace("{name}", resident_name).replace("{profession}", String(profession.get("name", ""))).strip_edges()
	if bio.is_empty():
		bio = "%s — житель(ница) гильдии у подножия Башни, мастер профессии «%s»." % [resident_name, String(profession.get("name", "Ремесло"))]
	var life := {
		"personality": {
			"traits": traits,
			"values": values,
			"bio": bio,
			"strengths": _pick_distinct(personality_config["strengths"], 2),
			"weaknesses": _pick_distinct(personality_config["weaknesses"], 2),
			"preferences": _pick_distinct(personality_config["preferences"], 2)
		},
		"state": _life_model.default_life()["state"],
		"goals": [],
		"memories": [],
		"relationships": {}
	}
	var validation: Dictionary = _life_model.validate(life, resident_id)
	if bool(validation["ok"]):
		return validation["life"]
	# Запасной вариант: нейтральная личность с той же биографией.
	var fallback_life: Dictionary = _life_model.default_life()
	fallback_life["personality"]["bio"] = bio
	var fallback_validation: Dictionary = _life_model.validate(fallback_life, resident_id)
	if bool(fallback_validation["ok"]):
		return fallback_validation["life"]
	return {}

func _resolve_talent_options(options: Dictionary) -> Dictionary:
	var class_names := {}
	var raw_names: Variant = options.get("class_names", {})
	if typeof(raw_names) == TYPE_DICTIONARY:
		for key in (raw_names as Dictionary).keys():
			var label := String((raw_names as Dictionary)[key]).strip_edges()
			if not label.is_empty():
				class_names[String(key)] = label
	var talent_config := {}
	var raw_talent: Variant = options.get("talent", {})
	if typeof(raw_talent) == TYPE_DICTIONARY:
		talent_config = raw_talent
	var chance := 60
	if _is_integral(talent_config.get("class_chance_percent", null)):
		chance = clampi(int(talent_config["class_chance_percent"]), 0, 100)
	var class_ids: Array = []
	var raw_ids: Variant = talent_config.get("class_ids", [])
	if typeof(raw_ids) == TYPE_ARRAY:
		for entry in (raw_ids as Array):
			if typeof(entry) == TYPE_STRING and not String(entry).strip_edges().is_empty() and not class_ids.has(String(entry).strip_edges()):
				class_ids.append(String(entry).strip_edges())
	if class_ids.is_empty():
		for key in class_names.keys():
			class_ids.append(String(key))
	if class_ids.is_empty():
		return {"ok": false, "error": "не заданы классы для предрасположенности (talent.class_ids)", "class_chance_percent": chance, "class_ids": [], "class_names": class_names}
	return {"ok": true, "error": "", "class_chance_percent": chance, "class_ids": class_ids, "class_names": class_names}

# --- Проверки конфигурации ---------------------------------------------------

func _check_profession(profession: Dictionary) -> String:
	if typeof(profession) != TYPE_DICTIONARY or (profession as Dictionary).is_empty():
		return "профессия не задана"
	var source: Dictionary = profession
	var raw_id: Variant = source.get("id", null)
	if typeof(raw_id) != TYPE_STRING:
		return "профессия: id должен быть строкой"
	var profession_id := String(raw_id).strip_edges()
	if profession_id.is_empty() or profession_id.length() > MAX_ID_LENGTH or not _is_slug(profession_id):
		return "профессия: недопустимый id"
	if typeof(source.get("name", null)) != TYPE_STRING or String(source["name"]).strip_edges().is_empty():
		return "профессия: name должен быть непустой строкой"
	if typeof(source.get("rarity", null)) != TYPE_STRING or not RARITIES.has(String(source["rarity"]).strip_edges()):
		return "профессия: rarity должна быть N или R"
	return ""

func _check_config(config: Dictionary) -> String:
	if typeof(config) != TYPE_DICTIONARY or (config as Dictionary).is_empty():
		return "конфигурация генератора не загружена"
	var source: Dictionary = config
	for field in ["name_onsets", "name_vowels", "personality_score_min", "personality_score_max", "appearance", "personality"]:
		if not source.has(field):
			return "в конфигурации генератора отсутствует поле %s" % field
	if not _is_string_array(source["name_onsets"], false) or not _is_string_array(source["name_vowels"], false):
		return "пулы имён генератора должны быть массивами непустых строк"
	if not _is_integral(source["personality_score_min"]) or not _is_integral(source["personality_score_max"]):
		return "personality_score_min/max должны быть целыми"
	if int(source["personality_score_min"]) < 0 or int(source["personality_score_max"]) > 100 or int(source["personality_score_min"]) > int(source["personality_score_max"]):
		return "personality_score_min/max должны быть в диапазоне 0..100 (min <= max)"
	if typeof(source["appearance"]) != TYPE_DICTIONARY:
		return "appearance должен быть объектом"
	var appearance_value: Dictionary = source["appearance"]
	for key in ["min_height_cm", "max_height_cm"]:
		if not _is_integral(appearance_value.get(key, null)):
			return "appearance.%s должен быть целым" % key
	if int(appearance_value["min_height_cm"]) < 50 or int(appearance_value["max_height_cm"]) > 250 or int(appearance_value["min_height_cm"]) > int(appearance_value["max_height_cm"]):
		return "appearance: некорректный диапазон роста"
	for list_field in ["hair_colors", "eye_colors", "builds", "features"]:
		if not _is_string_array(appearance_value.get(list_field, null), false):
			return "appearance.%s должен быть массивом непустых строк" % list_field
	if typeof(source["personality"]) != TYPE_DICTIONARY:
		return "personality должен быть объектом"
	var personality_value: Dictionary = source["personality"]
	for list_field in ["strengths", "weaknesses", "preferences"]:
		if not _is_string_array(personality_value.get(list_field, null), false):
			return "personality.%s должен быть массивом непустых строк" % list_field
	return ""

func _is_string_array(raw: Variant, allow_empty_list: bool) -> bool:
	if typeof(raw) != TYPE_ARRAY:
		return false
	var values: Array = raw
	if values.is_empty():
		return allow_empty_list
	for value in values:
		if typeof(value) != TYPE_STRING or String(value).strip_edges().is_empty():
			return false
	return true

# --- Вспомогательные ---------------------------------------------------------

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

func _pick_from_array(source: Variant) -> String:
	if typeof(source) != TYPE_ARRAY or (source as Array).is_empty():
		return ""
	var array: Array = source
	return String(array[_randi_range(0, array.size() - 1)])

func _shuffle(values: Array) -> void:
	for index in range(values.size() - 1, 0, -1):
		var other := _randi_range(0, index)
		var temp: Variant = values[index]
		values[index] = values[other]
		values[other] = temp

# --- Детерминированный PRNG --------------------------------------------------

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

func _resident_id_for_seed(seed_number: int) -> String:
	var hash_value := _fnv1a32("citizen_id|%d" % seed_number)
	return "civ_%08x" % hash_value

func _fnv1a32(text: String) -> int:
	var hash_value := 2166136261
	for index in range(text.length()):
		hash_value = hash_value ^ text.unicode_at(index)
		hash_value = (hash_value * 16777619) & 0xFFFFFFFF
	return hash_value & 0xFFFFFFFF

func _is_slug(text: String) -> bool:
	if text.is_empty():
		return false
	for i in range(text.length()):
		var code := text.unicode_at(i)
		var is_digit := code >= 48 and code <= 57
		var is_lower := code >= 97 and code <= 122
		if not (is_digit or is_lower or code == 95):
			return false
	return true

func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return int(value) >= -2147483648 and int(value) <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _fail(message: String) -> Dictionary:
	last_error = message
	return {"ok": false, "error": message, "seed": 0, "resident": {}}
