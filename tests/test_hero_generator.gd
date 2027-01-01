extends SceneTree

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const HeroGenerator = preload("res://scripts/domain/heroes/hero_generator.gd")
const HeroGeneratorConfigLoader = preload("res://scripts/infrastructure/hero_generator_config_loader.gd")
const ProceduralArt = preload("res://scripts/presentation/ui/procedural_art.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const TEST_DIR := "user://hero_generator_tests"
const TEST_SAVE_PATH := "user://hero_generator_tests/generated_starter.json"
const SEED_COUNT := 250
const FIXED_ROSTER_IDS := ["h001", "h002", "h003", "h004", "h005", "g101", "g102", "g103", "g104", "g105", "g106", "g107", "g108", "g109", "g110", "g111", "g112", "g113", "g114", "g115", "g116", "g117", "g118", "g119"]
const FIXED_ROSTER_NAMES := ["Рейн", "Лира", "Элвин", "Мира", "Бран", "Тим", "Кай", "Ная", "Вейла", "Сольвей", "Роган", "Тайра", "Годвин", "Астерия", "Ксандр", "Нирея", "Таврин", "Бромир", "Селла", "Громар", "Дагрин", "Риан", "Летта", "Морвейн"]

var _passed := 0
var _failed := 0
var _catalogs: Dictionary = {}
var _config: Dictionary = {}
var _generator = HeroGenerator.new()
var _profile_model = RpgProfileModel.new()
var _life_model = CharacterLifeModel.new()

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	var catalog_loader = RpgCatalogLoader.new()
	_catalogs = catalog_loader.load_all()
	if _catalogs.is_empty():
		printerr("FAIL: RPG catalogs failed: %s" % catalog_loader.last_error)
		quit(1)
		return
	var config_loader = HeroGeneratorConfigLoader.new()
	_config = config_loader.load_config()
	if _config.is_empty():
		printerr("FAIL: generator config failed: %s" % config_loader.last_error)
		quit(1)
		return
	_test_config_loader()
	_test_generation_validity_and_diversity()
	_test_determinism_and_options()
	_test_no_input_mutation()
	_test_invalid_inputs()
	_test_validate_hero_rejections()
	_test_fallback_hero()
	_test_generated_hero_saves()
	_test_visual_params_supported()
	_cleanup()
	print("\nHeroGenerator tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _write_config_case(payload: Variant, file_name: String) -> String:
	var path := "%s/%s" % [TEST_DIR, file_name]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_check(false, "write config case: %s" % file_name)
		return ""
	file.store_string(JSON.stringify(payload))
	file.close()
	return path

func _config_copy() -> Dictionary:
	return _config.duplicate(true)

func _test_config_loader() -> void:
	var loader = HeroGeneratorConfigLoader.new()
	var config: Dictionary = loader.load_config()
	_check(not config.is_empty() and loader.last_error.is_empty(), "config: real file loads")
	_check(int(config.get("schema_version", 0)) == 1, "config: schema version 1")
	var weights: Array = config.get("rarity_weights", [])
	_check(weights.size() == 2, "config: two rarity weights (N/R)")
	_check(String((weights[0] as Dictionary).get("rarity", "")) == "N" and String((weights[1] as Dictionary).get("rarity", "")) == "R", "config: rarities N and R only")
	var class_ids: Array = config.get("class_ids", [])
	_check(class_ids.size() == 20, "config: five base + fifteen homebrew playable classes")
	for class_id in ["class_warrior", "class_archer", "class_mage", "class_support", "class_guardian"]:
		_check(class_ids.has(class_id), "config: class %s listed" % class_id)
	for class_id in ["class_alchemist", "class_blood_hunter", "class_shaman", "class_warlord", "class_stargazer", "class_magus", "class_mystic", "class_jaeger", "class_runekeeper", "class_savant", "class_alternate_barbarian", "class_alternate_fighter", "class_alternate_monk", "class_alternate_rogue", "class_the_lingering_soul"]:
		_check(class_ids.has(class_id), "config: homebrew class %s listed" % class_id)
	_check((config.get("race_ids", []) as Array).size() == 7, "config: seven core races")
	_check((config.get("background_ids", []) as Array).size() == 10, "config: ten original backgrounds")
	var array: Array = config.get("standard_array", [])
	var sorted: Array = array.duplicate()
	sorted.sort()
	_check(sorted == [8, 10, 12, 13, 14, 15], "config: standard array 15/14/13/12/10/8")
	_check(int(config.get("potion_quantity", 0)) == 2, "config: two starter potions")
	_check(String(config.get("potion_item_id", "")) == "item_restoration_draught", "config: potion item id")
	_check((config.get("goal_templates", []) as Array).size() >= 4, "config: goal templates present")
	_check((config.get("forbidden_names", []) as Array).has("Рейн"), "config: roster name in forbidden list")

	# Негативные случаи: загрузчик отклоняет некорректные данные без ослабления проверок.
	var missing_loader = HeroGeneratorConfigLoader.new()
	var missing: Dictionary = missing_loader.load_config("user://hero_generator_tests/absent_generator.json")
	_check(missing.is_empty() and not missing_loader.last_error.is_empty(), "config: missing file rejected")

	var invalid_cases: Array[Dictionary] = []
	var wrong_version := _config_copy()
	wrong_version["schema_version"] = 2
	invalid_cases.append({"name": "unsupported schema", "payload": wrong_version})
	var unknown_field := _config_copy()
	unknown_field["extra"] = 1
	invalid_cases.append({"name": "unknown field", "payload": unknown_field})
	var missing_field := _config_copy()
	missing_field.erase("class_templates")
	invalid_cases.append({"name": "missing field", "payload": missing_field})
	var bad_rarity := _config_copy()
	bad_rarity["rarity_weights"] = [{"rarity": "SSR", "weight": 10}]
	invalid_cases.append({"name": "bad rarity", "payload": bad_rarity})
	var zero_weight := _config_copy()
	zero_weight["rarity_weights"] = [{"rarity": "N", "weight": 0}, {"rarity": "R", "weight": 1}]
	invalid_cases.append({"name": "zero weight", "payload": zero_weight})
	var dup_class := _config_copy()
	dup_class["class_ids"] = ["class_warrior", "class_warrior"]
	invalid_cases.append({"name": "duplicate class id", "payload": dup_class})
	var bad_slug := _config_copy()
	bad_slug["race_ids"] = ["Race-Human"]
	invalid_cases.append({"name": "non slug race", "payload": bad_slug})
	var bad_array := _config_copy()
	bad_array["standard_array"] = [15, 14, 13, 12, 10, 99]
	invalid_cases.append({"name": "standard array out of range", "payload": bad_array})
	var short_array := _config_copy()
	short_array["standard_array"] = [15, 14, 13]
	invalid_cases.append({"name": "standard array wrong size", "payload": short_array})
	var missing_template := _config_copy()
	(missing_template["class_templates"] as Dictionary).erase("class_guardian")
	invalid_cases.append({"name": "missing class template", "payload": missing_template})
	var bad_priority := _config_copy()
	((bad_priority["class_templates"] as Dictionary)["class_warrior"] as Dictionary)["ability_priority"] = ["STR", "STR", "DEX", "CON", "INT", "WIS"]
	invalid_cases.append({"name": "duplicate ability priority", "payload": bad_priority})
	var bad_potion := _config_copy()
	bad_potion["potion_quantity"] = 0
	invalid_cases.append({"name": "potion quantity zero", "payload": bad_potion})
	var bad_trigger := _config_copy()
	((bad_trigger["goal_templates"] as Array)[0] as Dictionary)["trigger"] = "teleport"
	invalid_cases.append({"name": "bad goal trigger", "payload": bad_trigger})
	var empty_names := _config_copy()
	empty_names["name_onsets"] = []
	invalid_cases.append({"name": "empty name onsets", "payload": empty_names})
	var dup_forbidden := _config_copy()
	dup_forbidden["forbidden_names"] = ["Рейн", "Рейн"]
	invalid_cases.append({"name": "duplicate forbidden name", "payload": dup_forbidden})
	var bad_pick := _config_copy()
	((bad_pick["class_templates"] as Dictionary)["class_mage"] as Dictionary)["spell_pick"] = 99
	invalid_cases.append({"name": "spell pick out of range", "payload": bad_pick})
	var bad_rarity_bonus := _config_copy()
	(bad_rarity_bonus["rarity_bonuses"] as Dictionary)["R"] = {"hp": -5, "attack": 0, "defense": 0}
	invalid_cases.append({"name": "negative rarity bonus", "payload": bad_rarity_bonus})
	var empty_appearance := _config_copy()
	((empty_appearance["appearance"] as Dictionary) as Dictionary)["hair_colors"] = []
	invalid_cases.append({"name": "empty appearance pool", "payload": empty_appearance})
	var empty_personality := _config_copy()
	empty_personality["personality"] = (_config["personality"] as Dictionary).duplicate(true)
	(empty_personality["personality"] as Dictionary)["bios"] = []
	invalid_cases.append({"name": "empty personality pool", "payload": empty_personality})
	var too_many_guaranteed := _config_copy()
	((too_many_guaranteed["class_templates"] as Dictionary)["class_mage"] as Dictionary)["guaranteed_spells"] = ["spell_ember_bolt", "spell_warding_veil", "spell_ray_of_frost", "spell_magic_missile"]
	invalid_cases.append({"name": "guaranteed spells exceed pick", "payload": too_many_guaranteed})
	var too_many_spells := _config_copy()
	((too_many_spells["class_templates"] as Dictionary)["class_mage"] as Dictionary)["spell_pick"] = 12
	invalid_cases.append({"name": "spell pick exceeds pool", "payload": too_many_spells})
	var too_many_abilities := _config_copy()
	((too_many_abilities["class_templates"] as Dictionary)["class_warrior"] as Dictionary)["ability_pick"] = 2
	invalid_cases.append({"name": "ability pick exceeds pool", "payload": too_many_abilities})
	var index := 0
	for case in invalid_cases:
		index += 1
		var before_payload := JSON.stringify(case["payload"])
		var path := _write_config_case(case["payload"], "invalid_%d.json" % index)
		var case_loader = HeroGeneratorConfigLoader.new()
		var loaded: Dictionary = case_loader.load_config(path)
		_check(loaded.is_empty() and not case_loader.last_error.is_empty(), "config invalid (%s): rejected" % String(case["name"]))
		_check(JSON.stringify(case["payload"]) == before_payload, "config invalid (%s): payload not mutated" % String(case["name"]))

func _catalog_index(catalog_name: String) -> Dictionary:
	var index := {}
	for entry in ((_catalogs.get(catalog_name, [])) as Array):
		if typeof(entry) == TYPE_DICTIONARY and typeof(entry.get("id", null)) == TYPE_STRING:
			index[String(entry["id"])] = entry
	return index

func _test_generation_validity_and_diversity() -> void:
	var classes_index := _catalog_index("classes")
	var races_index := _catalog_index("races")
	var backgrounds_index := _catalog_index("backgrounds")
	var skills_index := _catalog_index("skills")
	var abilities_index := _catalog_index("class_abilities")
	var spells_index := _catalog_index("spells")
	var items_index := _catalog_index("items")
	var class_by_name := {}
	for class_entry in classes_index.values():
		class_by_name[String((class_entry as Dictionary).get("name", ""))] = class_entry
	var config_races: Array = _config["race_ids"]
	var config_backgrounds: Array = _config["background_ids"]
	var standard_sorted: Array = (_config["standard_array"] as Array).duplicate()
	standard_sorted.sort()
	var ids := {}
	var names := {}
	var classes_seen := {}
	var races_seen := {}
	var backgrounds_seen := {}
	var rarities_seen := {}
	var triggers_seen := {}
	var weapons_seen := {}
	var colors_seen := {}
	var all_valid := true
	var all_schema_ok := true
	var forbidden_lower := {}
	for entry in (_config["forbidden_names"] as Array):
		forbidden_lower[String(entry).to_lower()] = true
	for fixed_name in FIXED_ROSTER_NAMES:
		forbidden_lower[fixed_name.to_lower()] = true
	for seed_value in range(1, SEED_COUNT + 1):
		var result: Dictionary = _generator.generate(seed_value, _catalogs, _config)
		if not bool(result.get("ok", false)):
			all_valid = false
			printerr("FAIL: seed %d generation failed: %s" % [seed_value, String(result.get("error", ""))])
			continue
		var hero: Dictionary = result["hero"]
		var validation: Dictionary = _generator.validate_hero(hero, _catalogs)
		if not bool(validation.get("ok", false)):
			all_valid = false
			printerr("FAIL: seed %d hero invalid: %s" % [seed_value, String(validation.get("error", ""))])
			continue
		var profile_validation: Dictionary = _profile_model.validate(hero.get("rpg", null), _catalogs, int(hero.get("level", 0)), "seed %d" % seed_value)
		if not bool(profile_validation.get("ok", false)):
			all_valid = false
			printerr("FAIL: seed %d RpgProfileModel: %s" % [seed_value, String(profile_validation.get("error", ""))])
			continue
		var life_validation: Dictionary = _life_model.validate(hero.get("life", null), String(hero.get("id", "")))
		if not bool(life_validation.get("ok", false)):
			all_valid = false
			printerr("FAIL: seed %d CharacterLifeModel: %s" % [seed_value, String(life_validation.get("error", ""))])
			continue

		var hero_id := String(hero.get("id", ""))
		var hero_name := String(hero.get("name", ""))
		var hero_class := String(hero.get("class", ""))
		var rarity := String(hero.get("rarity", ""))
		var rpg: Dictionary = hero.get("rpg", {})
		var life: Dictionary = hero.get("life", {})
		# Идентификатор и имя
		var id_ok := hero_id.begins_with("hero_") and hero_id.length() == 13 and hero_id.substr(5).is_valid_hex_number()
		if not id_ok:
			all_schema_ok = false
			printerr("FAIL: seed %d bad id %s" % [seed_value, hero_id])
		if ids.has(hero_id):
			all_schema_ok = false
			printerr("FAIL: seed %d duplicate id %s" % [seed_value, hero_id])
		ids[hero_id] = true
		if not FIXED_ROSTER_IDS.has(hero_id):
			pass
		else:
			all_schema_ok = false
			printerr("FAIL: seed %d id collides with fixed roster" % seed_value)
		if hero_name.is_empty() or hero_name.length() < 3 or forbidden_lower.has(hero_name.to_lower()):
			all_schema_ok = false
			printerr("FAIL: seed %d bad name %s" % [seed_value, hero_name])
		names[hero_name] = true
		# Класс/народ/предыстория/редкость
		if not class_by_name.has(hero_class):
			all_schema_ok = false
			printerr("FAIL: seed %d class %s not in playable catalog" % [seed_value, hero_class])
		classes_seen[hero_class] = true
		if not config_races.has(String(rpg.get("race_id", ""))) or not races_index.has(String(rpg.get("race_id", ""))):
			all_schema_ok = false
			printerr("FAIL: seed %d race %s invalid" % [seed_value, String(rpg.get("race_id", ""))])
		races_seen[String(rpg.get("race_id", ""))] = true
		if not config_backgrounds.has(String(rpg.get("background_id", ""))) or not backgrounds_index.has(String(rpg.get("background_id", ""))):
			all_schema_ok = false
			printerr("FAIL: seed %d background %s invalid" % [seed_value, String(rpg.get("background_id", ""))])
		backgrounds_seen[String(rpg.get("background_id", ""))] = true
		if rarity != "N" and rarity != "R":
			all_schema_ok = false
			printerr("FAIL: seed %d rarity %s" % [seed_value, rarity])
		rarities_seen[rarity] = true
		# Базовые числовые поля
		if int(hero.get("level", 0)) != 1 or int(hero.get("xp", -1)) != 0:
			all_schema_ok = false
			printerr("FAIL: seed %d level/xp" % seed_value)
		if int(hero.get("hp", 0)) != int(hero.get("max_hp", -1)) or int(hero.get("max_hp", 0)) < 1:
			all_schema_ok = false
			printerr("FAIL: seed %d hp/max_hp" % seed_value)
		if int(hero.get("attack", -1)) < 0 or int(hero.get("defense", -1)) < 0 or not bool(hero.get("alive", false)):
			all_schema_ok = false
			printerr("FAIL: seed %d attack/defense/alive" % seed_value)
		# Характеристики: перестановка стандартного массива
		var scores: Dictionary = rpg.get("ability_scores", {})
		var score_values: Array = []
		for ability_id in ["STR", "DEX", "CON", "INT", "WIS", "CHA"]:
			if not scores.has(ability_id):
				all_schema_ok = false
				printerr("FAIL: seed %d missing ability %s" % [seed_value, ability_id])
				continue
			var score := int(scores[ability_id])
			if score < 3 or score > 20:
				all_schema_ok = false
				printerr("FAIL: seed %d ability %s out of range" % [seed_value, ability_id])
			score_values.append(score)
		score_values.sort()
		if score_values != standard_sorted:
			all_schema_ok = false
			printerr("FAIL: seed %d scores are not standard array permutation" % seed_value)
		# Навыки
		var class_entry: Dictionary = classes_index.get(String(rpg.get("class_id", "")), {})
		if String(class_entry.get("name", "")) != hero_class:
			all_schema_ok = false
			printerr("FAIL: seed %d class name does not match catalog class" % seed_value)
		var background: Dictionary = backgrounds_index.get(String(rpg.get("background_id", "")), {})
		var skills: Array = rpg.get("skills", [])
		for background_skill in (background.get("skill_ids", []) as Array):
			if not skills.has(String(background_skill)):
				all_schema_ok = false
				printerr("FAIL: seed %d missing background skill %s" % [seed_value, String(background_skill)])
		var choice_options: Array = ((class_entry.get("skill_choices", {}) as Dictionary).get("options", []) as Array)
		var choice_limit := int((class_entry.get("skill_choices", {}) as Dictionary).get("choose", 0))
		var extras := 0
		for skill_id in skills:
			if not skills_index.has(String(skill_id)):
				all_schema_ok = false
				printerr("FAIL: seed %d unknown skill %s" % [seed_value, String(skill_id)])
			if (background.get("skill_ids", []) as Array).has(String(skill_id)):
				continue
			if not choice_options.has(String(skill_id)):
				all_schema_ok = false
				printerr("FAIL: seed %d skill %s not in class options" % [seed_value, String(skill_id)])
			extras += 1
		if extras > choice_limit:
			all_schema_ok = false
			printerr("FAIL: seed %d too many class skills" % seed_value)
		# Владения
		var proficiencies: Array = rpg.get("proficiencies", [])
		var class_proficiencies: Array = class_entry.get("proficiencies", [])
		# Homebrew-класс может не иметь владений (например, «Неупокоенная душа»):
		# пустой список допустим только если он пуст и у класса-источника.
		if proficiencies.size() != class_proficiencies.size() or (proficiencies.is_empty() and not class_proficiencies.is_empty()):
			all_schema_ok = false
			printerr("FAIL: seed %d proficiencies mismatch" % seed_value)
		for proficiency in proficiencies:
			if not class_proficiencies.has(String(proficiency)):
				all_schema_ok = false
				printerr("FAIL: seed %d proficiency %s not in class" % [seed_value, String(proficiency)])
		# Заклинания
		var spells: Array = rpg.get("known_spells", [])
		var class_spells: Array = class_entry.get("spell_ids", [])
		for spell_id in spells:
			if not class_spells.has(String(spell_id)) or not spells_index.has(String(spell_id)):
				all_schema_ok = false
				printerr("FAIL: seed %d spell %s invalid for class" % [seed_value, String(spell_id)])
				continue
			var spell_level := int((spells_index[String(spell_id)] as Dictionary).get("level", 99))
			if spell_level > 1:
				all_schema_ok = false
				printerr("FAIL: seed %d spell %s level %d > 1" % [seed_value, String(spell_id), spell_level])
		if class_entry.has("spellcasting_ability"):
			if spells.size() < 3:
				all_schema_ok = false
				printerr("FAIL: seed %d caster has fewer than 3 spells" % seed_value)
		elif not spells.is_empty():
			all_schema_ok = false
			printerr("FAIL: seed %d non-caster has spells" % seed_value)
		# Способности: число равно ability_pick шаблона класса (1 у базовых, 2 у
		# homebrew-классов этапа 39), все min_level <= 1 и принадлежат классу.
		var abilities: Array = rpg.get("abilities", [])
		var template_for_class: Dictionary = (_config["class_templates"] as Dictionary).get(String(class_entry.get("id", "")), {})
		var expected_ability_count := int(template_for_class.get("ability_pick", 1))
		if abilities.size() != expected_ability_count:
			all_schema_ok = false
			printerr("FAIL: seed %d expected %d level-1 abilities (got %d)" % [seed_value, expected_ability_count, abilities.size()])
		for ability_id in abilities:
			if not class_entry.get("ability_ids", []).has(String(ability_id)) or not abilities_index.has(String(ability_id)):
				all_schema_ok = false
				printerr("FAIL: seed %d ability %s invalid" % [seed_value, String(ability_id)])
				continue
			if int((abilities_index[String(ability_id)] as Dictionary).get("min_level", 99)) > 1:
				all_schema_ok = false
				printerr("FAIL: seed %d ability %s requires higher level" % [seed_value, String(ability_id)])
		# Экипировка и инвентарь
		var equipment: Dictionary = rpg.get("equipment", {})
		if equipment.has("weapon") and equipment["weapon"] != null:
			var weapon_id := String(equipment["weapon"])
			if not items_index.has(weapon_id) or String((items_index[weapon_id] as Dictionary).get("item_type", "")) != "weapon":
				all_schema_ok = false
				printerr("FAIL: seed %d weapon %s invalid" % [seed_value, weapon_id])
			weapons_seen[weapon_id] = true
		if equipment.has("armor") and equipment["armor"] != null:
			var armor_id := String(equipment["armor"])
			if not items_index.has(armor_id) or not ["armor", "shield"].has(String((items_index[armor_id] as Dictionary).get("item_type", ""))):
				all_schema_ok = false
				printerr("FAIL: seed %d armor %s invalid" % [seed_value, armor_id])
		if not equipment.has("trinket") or equipment["trinket"] == null or not items_index.has(String(equipment["trinket"])):
			all_schema_ok = false
			printerr("FAIL: seed %d trinket invalid" % seed_value)
		var inventory: Array = rpg.get("inventory", [])
		if inventory.size() != 1 or String((inventory[0] as Dictionary).get("item_id", "")) != "item_restoration_draught" or int((inventory[0] as Dictionary).get("quantity", 0)) != 2:
			all_schema_ok = false
			printerr("FAIL: seed %d starter inventory" % seed_value)
		# Личность
		var personality: Dictionary = life.get("personality", {})
		if String(personality.get("bio", "")).is_empty():
			all_schema_ok = false
			printerr("FAIL: seed %d empty bio" % seed_value)
		for list_field in ["strengths", "weaknesses", "preferences"]:
			var list_values: Array = personality.get(list_field, [])
			if list_values.is_empty() or list_values.size() > 8:
				all_schema_ok = false
				printerr("FAIL: seed %d %s size" % [seed_value, list_field])
		var traits: Dictionary = personality.get("traits", {})
		if traits.size() != 9:
			all_schema_ok = false
			printerr("FAIL: seed %d traits count" % seed_value)
		for trait_key in CharacterLifeModel.TRAIT_KEYS:
			var trait_value := int(traits.get(trait_key, -1))
			if trait_value < 20 or trait_value > 90:
				all_schema_ok = false
				printerr("FAIL: seed %d trait %s out of range" % [seed_value, trait_key])
		if (personality.get("values", {}) as Dictionary).size() != CharacterLifeModel.VALUE_KEYS.size():
			all_schema_ok = false
			printerr("FAIL: seed %d values count" % seed_value)
		var default_state: Dictionary = _life_model.default_life()["state"]
		if (life.get("state", {}) as Dictionary) != default_state:
			all_schema_ok = false
			printerr("FAIL: seed %d state is not default" % seed_value)
		var goals: Array = life.get("goals", [])
		if goals.size() != 1:
			all_schema_ok = false
			printerr("FAIL: seed %d expected one personal goal" % seed_value)
		else:
			var goal: Dictionary = goals[0]
			if int(goal.get("progress", -1)) != 0 or String(goal.get("status", "")) != "active" or String(goal.get("title", "")).is_empty():
				all_schema_ok = false
				printerr("FAIL: seed %d goal fields" % seed_value)
			if not CharacterLifeModel.GOAL_TRIGGERS.has(String(goal.get("trigger", ""))):
				all_schema_ok = false
				printerr("FAIL: seed %d goal trigger" % seed_value)
			triggers_seen[String(goal.get("trigger", ""))] = true
		if (life.get("memories", []) as Array).size() != 0:
			all_schema_ok = false
			printerr("FAIL: seed %d memories should be empty" % seed_value)
		# Внешность
		var appearance: Variant = hero.get("appearance", null)
		if typeof(appearance) != TYPE_DICTIONARY:
			all_schema_ok = false
			printerr("FAIL: seed %d appearance missing" % seed_value)
		else:
			var appearance_dict: Dictionary = appearance
			if String(appearance_dict.get("hair", "")).is_empty() or String(appearance_dict.get("eyes", "")).is_empty() or String(appearance_dict.get("build", "")).is_empty() or String(appearance_dict.get("feature", "")).is_empty():
				all_schema_ok = false
				printerr("FAIL: seed %d appearance fields" % seed_value)
			var height := int(appearance_dict.get("height_cm", 0))
			if height < 152 or height > 196:
				all_schema_ok = false
				printerr("FAIL: seed %d height" % seed_value)
			colors_seen["%s|%s" % [String(appearance_dict.get("hair", "")), String(appearance_dict.get("eyes", ""))]] = true
	_check(all_valid, "seeds %d..%d: 100%% heroes generated and valid" % [1, SEED_COUNT])
	_check(all_schema_ok, "seeds %d..%d: schema/content invariants hold for every hero" % [1, SEED_COUNT])
	_check(ids.size() == SEED_COUNT, "diversity: all %d generated ids unique (got %d)" % [SEED_COUNT, ids.size()])
	_check(classes_seen.size() == 20, "diversity: all twenty classes occur (got %d)" % classes_seen.size())
	for class_display in ["Воин", "Лучник", "Маг", "Поддержка", "Страж", "Алхимик", "Кровавый охотник", "Шаман", "Воевода", "Звездочёт", "Магус", "Мистик", "Егерь", "Хранитель рун", "Савант", "Альтернативный Варвар", "Альтернативный Воин", "Альтернативный монах", "Альтернативный Плут", "Неупокоенная душа"]:
		_check(classes_seen.has(class_display), "diversity: class %s occurs" % class_display)
	_check(races_seen.size() >= 5, "diversity: at least five different races occur (got %d)" % races_seen.size())
	_check(backgrounds_seen.size() >= 6, "diversity: at least six different backgrounds occur (got %d)" % backgrounds_seen.size())
	_check(rarities_seen.has("N") and rarities_seen.has("R"), "diversity: both N and R rarities occur")
	_check(names.size() >= 150, "diversity: at least 150 distinct names of %d (got %d)" % [SEED_COUNT, names.size()])
	_check(triggers_seen.size() >= 3, "diversity: at least three personal goal triggers (got %d)" % triggers_seen.size())
	_check(weapons_seen.size() >= 5, "diversity: at least five different weapons (got %d)" % weapons_seen.size())
	_check(colors_seen.size() >= 8, "diversity: appearance varies (got %d combinations)" % colors_seen.size())

func _test_determinism_and_options() -> void:
	var first: Dictionary = _generator.generate(4242, _catalogs, _config)
	var second: Dictionary = _generator.generate(4242, _catalogs, _config)
	_check(bool(first.get("ok", false)) and bool(second.get("ok", false)), "determinism: same seed succeeds")
	_check(JSON.stringify(first["hero"]) == JSON.stringify(second["hero"]), "determinism: same seed yields identical hero")
	var other: Dictionary = _generator.generate(4243, _catalogs, _config)
	_check(JSON.stringify(first["hero"]) != JSON.stringify(other["hero"]), "determinism: different seeds differ")
	_check(String(first["hero"]["id"]) != String(other["hero"]["id"]), "determinism: different seeds yield different ids")
	_check(int(first["seed"]) == 4242 and int((first["hero"] as Dictionary).get("generation_seed", 0)) == 4242, "determinism: seed stored in hero")
	# Принудительный класс/редкость (для симуляторов и тестов сольного баланса).
	for class_id in ["class_warrior", "class_archer", "class_mage", "class_support", "class_guardian"]:
		var forced: Dictionary = _generator.generate(777, _catalogs, _config, {"class_id": class_id})
		_check(bool(forced.get("ok", false)) and String((forced["hero"]["rpg"] as Dictionary).get("class_id", "")) == class_id, "options: forced class %s" % class_id)
	var forced_rarity: Dictionary = _generator.generate(777, _catalogs, _config, {"rarity": "R"})
	_check(bool(forced_rarity.get("ok", false)) and String(forced_rarity["hero"]["rarity"]) == "R", "options: forced rarity R")
	var forced_mage: Dictionary = _generator.generate(777, _catalogs, _config, {"class_id": "class_mage"})
	_check(String(forced_mage["hero"]["class"]) == "Маг", "options: class name matches catalog")
	# Нулевой/отрицательный/строковый seed нормализуются детерминированно.
	var zero_a: Dictionary = _generator.generate(0, _catalogs, _config)
	var zero_b: Dictionary = _generator.generate("0", _catalogs, _config)
	_check(bool(zero_a.get("ok", false)) and JSON.stringify(zero_a["hero"]) == JSON.stringify(zero_b["hero"]), "determinism: seed 0 and '0' normalize identically")
	var negative: Dictionary = _generator.generate(-5, _catalogs, _config)
	_check(bool(negative.get("ok", false)) and int(negative["seed"]) == 5, "determinism: negative seed normalized")

func _test_no_input_mutation() -> void:
	var catalogs_before := JSON.stringify(_catalogs)
	var config_before := JSON.stringify(_config)
	_generator.generate(9999, _catalogs, _config, {"class_id": "class_support"})
	_generator.generate_fallback(5)
	_check(JSON.stringify(_catalogs) == catalogs_before, "immutability: RPG catalogs not mutated")
	_check(JSON.stringify(_config) == config_before, "immutability: generator config not mutated")

func _test_invalid_inputs() -> void:
	var no_catalogs: Dictionary = _generator.generate(1, {}, _config)
	_check(not bool(no_catalogs.get("ok", true)) and not String(no_catalogs.get("error", "")).is_empty(), "invalid: empty catalogs rejected")
	var no_config: Dictionary = _generator.generate(1, _catalogs, {})
	_check(not bool(no_config.get("ok", true)) and not String(no_config.get("error", "")).is_empty(), "invalid: empty config rejected")
	var broken_config := _config_copy()
	(broken_config["race_ids"] as Array).append("race_missing")
	var unknown_race: Dictionary = _generator.generate(1, _catalogs, broken_config)
	_check(not bool(unknown_race.get("ok", true)) and String(unknown_race.get("error", "")).contains("race_missing"), "invalid: unknown race rejected")
	var bad_class := _config_copy()
	(bad_class["class_ids"] as Array).append("class_missing")
	(bad_class["class_templates"] as Dictionary)["class_missing"] = (_config["class_templates"] as Dictionary)["class_warrior"].duplicate(true)
	var unknown_class: Dictionary = _generator.generate(1, _catalogs, bad_class)
	_check(not bool(unknown_class.get("ok", true)) and String(unknown_class.get("error", "")).contains("class_missing"), "invalid: unknown class rejected")
	var bad_weapon := _config_copy()
	((bad_weapon["class_templates"] as Dictionary)["class_warrior"] as Dictionary)["weapon_pool"] = ["item_leather_armor"]
	var wrong_weapon: Dictionary = _generator.generate(1, _catalogs, bad_weapon)
	_check(not bool(wrong_weapon.get("ok", true)) and String(wrong_weapon.get("error", "")).contains("item_leather_armor"), "invalid: non-weapon in weapon_pool rejected")
	var unknown_weapon := _config_copy()
	((unknown_weapon["class_templates"] as Dictionary)["class_warrior"] as Dictionary)["weapon_pool"] = ["item_unknown_weapon"]
	var unknown_weapon_result: Dictionary = _generator.generate(1, _catalogs, unknown_weapon)
	_check(not bool(unknown_weapon_result.get("ok", true)) and String(unknown_weapon_result.get("error", "")).contains("item_unknown_weapon"), "invalid: unknown weapon in weapon_pool rejected")
	# Оружие/броня вне владений класса (категория) отклоняются генератором.
	var proficiencies_weapon := _config_copy()
	((proficiencies_weapon["class_templates"] as Dictionary)["class_mage"] as Dictionary)["weapon_pool"] = ["item_longbow"]
	var weapon_prof_result: Dictionary = _generator.generate(1, _catalogs, proficiencies_weapon)
	_check(not bool(weapon_prof_result.get("ok", true)) and String(weapon_prof_result.get("error", "")).contains("владения"), "invalid: martial weapon for mage rejected (%s)" % String(weapon_prof_result.get("error", "")))
	var proficiencies_armor := _config_copy()
	((proficiencies_armor["class_templates"] as Dictionary)["class_mage"] as Dictionary)["armor_pool"] = ["item_leather_armor"]
	var armor_prof_result: Dictionary = _generator.generate(1, _catalogs, proficiencies_armor)
	_check(not bool(armor_prof_result.get("ok", true)) and String(armor_prof_result.get("error", "")).contains("владения"), "invalid: armor for mage (no armor proficiency) rejected")
	var proficiencies_shield := _config_copy()
	((proficiencies_shield["class_templates"] as Dictionary)["class_archer"] as Dictionary)["armor_pool"] = ["item_guard_shield"]
	var shield_ok: Dictionary = _generator.generate(1, _catalogs, proficiencies_shield, {"class_id": "class_archer"})
	_check(bool(shield_ok.get("ok", false)), "invalid: shield allowed by archer proficiency")
	var wrong_shield := _config_copy()
	((wrong_shield["class_templates"] as Dictionary)["class_mage"] as Dictionary)["armor_pool"] = ["item_guard_shield"]
	var shield_bad: Dictionary = _generator.generate(1, _catalogs, wrong_shield, {"class_id": "class_mage"})
	_check(not bool(shield_bad.get("ok", true)) and String(shield_bad.get("error", "")).contains("владения"), "invalid: shield for mage rejected")
	# Глубокая проверка конфигурации при прямом вызове generate (без загрузчика).
	var malformed := _config_copy()
	(malformed["appearance"] as Dictionary).erase("hair_colors")
	var malformed_result: Dictionary = _generator.generate(1, _catalogs, malformed)
	_check(not bool(malformed_result.get("ok", true)) and not String(malformed_result.get("error", "")).is_empty(), "invalid: malformed appearance rejected without runtime error")
	var malformed_personality := _config_copy()
	(malformed_personality["personality"] as Dictionary)["bios"] = []
	var malformed_personality_result: Dictionary = _generator.generate(1, _catalogs, malformed_personality)
	_check(not bool(malformed_personality_result.get("ok", true)), "invalid: empty personality pool rejected without runtime error")
	var malformed_goals := _config_copy()
	((malformed_goals["goal_templates"] as Array)[0] as Dictionary)["trigger"] = "unknown_trigger"
	var malformed_goals_result: Dictionary = _generator.generate(1, _catalogs, malformed_goals)
	_check(not bool(malformed_goals_result.get("ok", true)), "invalid: unknown goal trigger rejected without runtime error")
	var bad_spell := _config_copy()
	((bad_spell["class_templates"] as Dictionary)["class_mage"] as Dictionary)["spell_pool"] = ["spell_fireball"]
	var wrong_spell: Dictionary = _generator.generate(1, _catalogs, bad_spell)
	_check(not bool(wrong_spell.get("ok", true)) and String(wrong_spell.get("error", "")).contains("spell_fireball"), "invalid: level-3 spell rejected")
	var bad_ability := _config_copy()
	((bad_ability["class_templates"] as Dictionary)["class_warrior"] as Dictionary)["ability_pool"] = ["ability_extra_attack"]
	var wrong_ability: Dictionary = _generator.generate(1, _catalogs, bad_ability)
	_check(not bool(wrong_ability.get("ok", true)) and String(wrong_ability.get("error", "")).contains("ability_extra_attack"), "invalid: level-5 ability rejected")
	var bad_background := _config_copy()
	(bad_background["background_ids"] as Array).append("background_missing")
	var wrong_background: Dictionary = _generator.generate(1, _catalogs, bad_background)
	_check(not bool(wrong_background.get("ok", true)) and String(wrong_background.get("error", "")).contains("background_missing"), "invalid: unknown background rejected")
	var bad_potion := _config_copy()
	bad_potion["potion_item_id"] = "item_guard_blade"
	var wrong_potion: Dictionary = _generator.generate(1, _catalogs, bad_potion)
	_check(not bool(wrong_potion.get("ok", true)) and not String(wrong_potion.get("error", "")).is_empty(), "invalid: non-healing potion rejected")

func _test_validate_hero_rejections() -> void:
	var base: Dictionary = (_generator.generate(31337, _catalogs, _config)["hero"] as Dictionary).duplicate(true)
	_check(bool(_generator.validate_hero(base, _catalogs).get("ok", false)), "validate_hero: generated hero accepted")
	var cases: Array[Dictionary] = []
	var wrong_level := base.duplicate(true)
	wrong_level["level"] = 2
	cases.append({"name": "level 2", "hero": wrong_level})
	var wrong_xp := base.duplicate(true)
	wrong_xp["xp"] = 10
	cases.append({"name": "non-zero xp", "hero": wrong_xp})
	var wrong_hp := base.duplicate(true)
	wrong_hp["hp"] = int(wrong_hp["max_hp"]) + 1
	cases.append({"name": "hp above max", "hero": wrong_hp})
	var negative_attack := base.duplicate(true)
	negative_attack["attack"] = -1
	cases.append({"name": "negative attack", "hero": negative_attack})
	var empty_name := base.duplicate(true)
	empty_name["name"] = " "
	cases.append({"name": "empty name", "hero": empty_name})
	var bad_life := base.duplicate(true)
	bad_life["life"] = {"personality": {"traits": {"courage": 500}}}
	cases.append({"name": "bad life", "hero": bad_life})
	var bad_rpg := base.duplicate(true)
	(bad_rpg["rpg"] as Dictionary)["race_id"] = "race_missing"
	cases.append({"name": "bad rpg race", "hero": bad_rpg})
	var bad_rarity := base.duplicate(true)
	bad_rarity["rarity"] = "mythic"
	cases.append({"name": "unknown rarity", "hero": bad_rarity})
	var bad_seed_field := base.duplicate(true)
	bad_seed_field["generation_seed"] = -1
	cases.append({"name": "negative generation seed", "hero": bad_seed_field})
	var bad_appearance := base.duplicate(true)
	bad_appearance["appearance"] = {"hair": "русые", "eyes": "серые", "build": "крепкая", "feature": "", "height_cm": 170}
	cases.append({"name": "empty appearance feature", "hero": bad_appearance})
	var bad_height := base.duplicate(true)
	bad_height["appearance"] = {"hair": "русые", "eyes": "серые", "build": "крепкая", "feature": "шрам", "height_cm": 999}
	cases.append({"name": "appearance height out of range", "hero": bad_height})
	for case in cases:
		var result: Dictionary = _generator.validate_hero(case["hero"], _catalogs)
		_check(not bool(result.get("ok", true)), "validate_hero rejects %s" % String(case["name"]))
	_check(not bool(_generator.validate_hero(base, {}).get("ok", true)), "validate_hero: empty catalogs rejected for rpg hero")

func _test_fallback_hero() -> void:
	var first: Dictionary = _generator.generate_fallback(123)
	var second: Dictionary = _generator.generate_fallback(123)
	_check(bool(first.get("ok", false)) and bool(second.get("ok", false)), "fallback: generated")
	_check(JSON.stringify(first["hero"]) == JSON.stringify(second["hero"]), "fallback: deterministic")
	var hero: Dictionary = first["hero"]
	_check(String(hero.get("id", "")).begins_with("hero_"), "fallback: generated id")
	_check(not FIXED_ROSTER_NAMES.has(String(hero.get("name", ""))), "fallback: name not from roster")
	_check(int(hero.get("level", 0)) == 1 and int(hero.get("hp", 0)) == int(hero.get("max_hp", -1)), "fallback: level/hp")
	_check(bool(_life_model.validate(hero.get("life", null), String(hero.get("id", ""))).get("ok", false)), "fallback: life valid")
	_check(not hero.has("rpg"), "fallback: no rpg block (no catalogs needed)")
	var classes_seen := {}
	for seed_value in range(1, 61):
		var generated: Dictionary = _generator.generate_fallback(seed_value)
		classes_seen[String((generated["hero"] as Dictionary).get("class", ""))] = true
	_check(classes_seen.size() == 5, "fallback: all five classes represented (got %d)" % classes_seen.size())
	_check(not FIXED_ROSTER_NAMES.has(String(hero.get("name", ""))), "fallback: generated name not from fixed roster")
	_check(bool(_generator.validate_hero(hero, {}).get("ok", false)), "fallback: validate_hero accepts hero without rpg")
	# Fallback-герой (без rpg) сохраняется и загружается SaveManager.
	_cleanup()
	var fallback_manager = SaveManagerScript.new(TEST_SAVE_PATH)
	var fallback_saved: bool = fallback_manager.save_game({"heroes": [hero], "reserve": [], "floor": 1, "gold": 100, "starter_seed": 123, "solo_start": true})
	_check(fallback_saved, "fallback: SaveManager accepts hero without rpg (%s)" % fallback_manager.last_save_error)
	if fallback_saved:
		var fallback_loader = SaveManagerScript.new(TEST_SAVE_PATH)
		var fallback_loaded: Dictionary = fallback_loader.load_game()
		var fallback_heroes: Array = fallback_loaded.get("heroes", [])
		_check(fallback_heroes.size() == 1 and String((fallback_heroes[0] as Dictionary).get("id", "")) == String(hero.get("id", "")), "fallback: saved hero restored")
		_check(fallback_heroes.size() == 1 and not (fallback_heroes[0] as Dictionary).has("rpg"), "fallback: restored hero has no rpg block")
		_check(int(fallback_loaded.get("starter_seed", -1)) == 123 and bool(fallback_loaded.get("solo_start", false)), "fallback: solo fields restored")

func _test_generated_hero_saves() -> void:
	_cleanup()
	var generated: Dictionary = _generator.generate(20260101, _catalogs, _config)
	_check(bool(generated.get("ok", false)), "save: hero generated")
	var hero: Dictionary = generated["hero"]
	var manager = SaveManagerScript.new(TEST_SAVE_PATH)
	var saved: bool = manager.save_game({
		"heroes": [hero],
		"reserve": [],
		"floor": 1,
		"gold": 100,
		"starter_seed": 20260101,
		"solo_start": true
	})
	_check(saved, "save: generated hero accepted by SaveManager (%s)" % manager.last_save_error)
	if not saved:
		return
	var loader = SaveManagerScript.new(TEST_SAVE_PATH)
	var loaded: Dictionary = loader.load_game()
	_check(not loaded.is_empty(), "save: roundtrip loads")
	var loaded_heroes: Array = loaded.get("heroes", [])
	_check(loaded_heroes.size() == 1, "save: one hero restored")
	if loaded_heroes.size() == 1:
		var restored: Dictionary = loaded_heroes[0]
		_check(String(restored.get("id", "")) == String(hero.get("id", "")), "save: id restored")
		_check(String(restored.get("name", "")) == String(hero.get("name", "")), "save: name restored")
		_check(String(restored.get("class", "")) == String(hero.get("class", "")), "save: class restored")
		_check(String(restored.get("rarity", "")) == String(hero.get("rarity", "")), "save: rarity restored")
		_check(int(restored.get("generation_seed", 0)) == 20260101, "save: generation seed restored")
		var original_appearance: Dictionary = hero.get("appearance", {})
		var restored_appearance: Dictionary = restored.get("appearance", {})
		_check(String(restored_appearance.get("hair", "")) == String(original_appearance.get("hair", ""))
			and String(restored_appearance.get("eyes", "")) == String(original_appearance.get("eyes", ""))
			and String(restored_appearance.get("build", "")) == String(original_appearance.get("build", ""))
			and String(restored_appearance.get("feature", "")) == String(original_appearance.get("feature", ""))
			and int(restored_appearance.get("height_cm", 0)) == int(original_appearance.get("height_cm", -1)), "save: appearance restored")
		_check(JSON.stringify(restored.get("rpg", {})) == JSON.stringify(hero.get("rpg", {})), "save: rpg restored")
		_check(JSON.stringify(restored.get("life", {})) == JSON.stringify(hero.get("life", {})), "save: life restored")
	_check(int(loaded.get("starter_seed", -1)) == 20260101, "save: root starter_seed restored")
	_check(typeof(loaded.get("solo_start", null)) == TYPE_BOOL and bool(loaded.get("solo_start", false)), "save: root solo_start restored")
	# Негативные случаи: испорченные rpg/редкость/seed/внешность отклоняются SaveManager.
	var broken_cases: Array[Dictionary] = []
	var broken: Dictionary = hero.duplicate(true)
	(broken["rpg"] as Dictionary)["class_id"] = "class_missing"
	broken_cases.append({"name": "broken rpg", "hero": broken})
	var broken_rarity: Dictionary = hero.duplicate(true)
	broken_rarity["rarity"] = "mythic"
	broken_cases.append({"name": "unknown rarity", "hero": broken_rarity})
	var broken_rarity_type: Dictionary = hero.duplicate(true)
	broken_rarity_type["rarity"] = 5
	broken_cases.append({"name": "non-string rarity", "hero": broken_rarity_type})
	var broken_seed: Dictionary = hero.duplicate(true)
	broken_seed["generation_seed"] = -3
	broken_cases.append({"name": "negative generation_seed", "hero": broken_seed})
	var broken_seed_type: Dictionary = hero.duplicate(true)
	broken_seed_type["generation_seed"] = "123"
	broken_cases.append({"name": "string generation_seed", "hero": broken_seed_type})
	var broken_appearance: Dictionary = hero.duplicate(true)
	broken_appearance["appearance"] = {"hair": "русые", "eyes": "серые", "build": "крепкая", "feature": "шрам", "height_cm": 500}
	broken_cases.append({"name": "appearance height", "hero": broken_appearance})
	var broken_appearance_key: Dictionary = hero.duplicate(true)
	(broken_appearance_key["appearance"] as Dictionary)["extra"] = "поле"
	broken_cases.append({"name": "appearance unknown field", "hero": broken_appearance_key})
	var broken_appearance_type: Dictionary = hero.duplicate(true)
	broken_appearance_type["appearance"] = "не объект"
	broken_cases.append({"name": "appearance non-dict", "hero": broken_appearance_type})
	for case in broken_cases:
		var broken_manager = SaveManagerScript.new(TEST_SAVE_PATH + ".broken")
		_check(not broken_manager.save_game({"heroes": [case["hero"]], "floor": 1, "gold": 100}), "save: %s rejected" % String(case["name"]))

func _test_visual_params_supported() -> void:
	var generated: Dictionary = _generator.generate(55, _catalogs, _config)
	var hero: Dictionary = generated["hero"]
	var hero_id := String(hero.get("id", ""))
	var hero_class := String(hero.get("class", ""))
	var rarity := String(hero.get("rarity", ""))
	_check(not ProceduralArt.safe_slug(hero_id).is_empty(), "visual: generated id is a safe slug")
	var portrait: Image = ProceduralArt.hero_portrait(hero_id, hero_class, rarity)
	_check(portrait != null and portrait.get_width() == ProceduralArt.HERO_PORTRAIT_SIZE and portrait.get_height() == ProceduralArt.HERO_PORTRAIT_SIZE, "visual: procedural portrait generated for arbitrary id")
	var sprite: Image = ProceduralArt.battle_hero_sprite(hero_id, hero_class, rarity)
	_check(sprite != null and sprite.get_size() == ProceduralArt.BATTLE_SPRITE_SIZE, "visual: procedural battle sprite generated for arbitrary id")
	var portrait_again: Image = ProceduralArt.hero_portrait(hero_id, hero_class, rarity)
	_check(portrait.get_data() == portrait_again.get_data(), "visual: procedural portrait deterministic")
