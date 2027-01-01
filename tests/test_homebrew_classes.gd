extends SceneTree

## Тесты этапа 39: импорт хоумбрю-классов dnd.su (каталоги/источники/полнота),
## играбельные хоумбрю-классы (генерация, детерминизм, бой/способности/заклинания),
## призыв «Зов Башни» (пул/достижимость) и сохранение/загрузка.

const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const HeroGeneratorConfigLoader = preload("res://scripts/infrastructure/hero_generator_config_loader.gd")
const HeroGenerator = preload("res://scripts/domain/heroes/hero_generator.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const BattleManagerScript = preload("res://scripts/combat/battle_manager.gd")
const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")
const GachaContentLoader = preload("res://scripts/infrastructure/gacha_content_loader.gd")
const GachaService = preload("res://scripts/domain/gacha/gacha_service.gd")
const ProceduralArt = preload("res://scripts/presentation/ui/procedural_art.gd")
const EventLogFormatter = preload("res://scripts/presentation/event_log_formatter.gd")
const RpgCombatService = preload("res://scripts/domain/rpg/rpg_combat_service.gd")

const PLAYABLE_HOMEBREW := [
	{
		"class_id": "class_alchemist",
		"name": "Алхимик",
		"abilities": ["ability_alchemist_acid_bomb", "ability_alchemist_healing_salve"],
		"passives": [],
		"caster": false,
		"defense_passive": 0,
		"heal_abilities": ["ability_alchemist_healing_salve"],
	},
	{
		"class_id": "class_blood_hunter",
		"name": "Кровавый охотник",
		"abilities": ["ability_blood_hunter_crimson_rite", "ability_blood_hunter_blood_curse"],
		"passives": [],
		"caster": false,
		"defense_passive": 0,
		"heal_abilities": [],
	},
	{
		"class_id": "class_shaman",
		"name": "Шаман",
		"abilities": ["ability_shaman_healing_totem", "ability_shaman_spirit_ward"],
		"passives": [],
		"caster": true,
		"defense_passive": 0,
		"heal_abilities": ["ability_shaman_healing_totem"],
	},
	{
		"class_id": "class_warlord",
		"name": "Воевода",
		"abilities": ["ability_warlord_command_strike"],
		"passives": ["ability_warlord_tactical_stance"],
		"caster": false,
		"defense_passive": 2,
		"heal_abilities": [],
	},
	{
		"class_id": "class_stargazer",
		"name": "Звездочёт",
		"abilities": ["ability_stargazer_fate_seal", "ability_stargazer_astral_ward"],
		"passives": [],
		"caster": true,
		"defense_passive": 0,
		"heal_abilities": [],
	},
	{
		"class_id": "class_magus",
		"name": "Магус",
		"abilities": ["ability_magus_arcane_strike"],
		"passives": ["ability_magus_runic_ward"],
		"caster": true,
		"defense_passive": 1,
		"heal_abilities": [],
	},
	{
		"class_id": "class_mystic",
		"name": "Мистик",
		"abilities": ["ability_mystic_psychic_blade", "ability_mystic_mind_barrier"],
		"passives": [],
		"caster": false,
		"defense_passive": 0,
		"heal_abilities": [],
	},
	{
		"class_id": "class_jaeger",
		"name": "Егерь",
		"abilities": ["ability_jaeger_aimed_shot"],
		"passives": ["ability_jaeger_beast_companion"],
		"caster": false,
		"defense_passive": 1,
		"heal_abilities": [],
	},
	{
		"class_id": "class_runekeeper",
		"name": "Хранитель рун",
		"abilities": ["ability_runekeeper_rune_of_flame"],
		"passives": ["ability_runekeeper_rune_of_warding"],
		"caster": false,
		"defense_passive": 2,
		"heal_abilities": [],
	},
	{
		"class_id": "class_savant",
		"name": "Савант",
		"abilities": ["ability_savant_analytic_strike"],
		"passives": ["ability_savant_predictive_ward"],
		"caster": false,
		"defense_passive": 1,
		"heal_abilities": [],
	},
	{
		"class_id": "class_alternate_barbarian",
		"name": "Альтернативный Варвар",
		"abilities": ["ability_alt_barbarian_rage", "ability_alt_barbarian_frenzied_blow"],
		"passives": [],
		"caster": false,
		"defense_passive": 0,
		"heal_abilities": [],
	},
	{
		"class_id": "class_alternate_fighter",
		"name": "Альтернативный Воин",
		"abilities": ["ability_alt_fighter_second_wind", "ability_alt_fighter_power_strike"],
		"passives": [],
		"caster": false,
		"defense_passive": 0,
		"heal_abilities": ["ability_alt_fighter_second_wind"],
	},
	{
		"class_id": "class_alternate_monk",
		"name": "Альтернативный монах",
		"abilities": ["ability_alt_monk_flurry"],
		"passives": ["ability_alt_monk_breath_ward"],
		"caster": false,
		"defense_passive": 2,
		"heal_abilities": [],
	},
	{
		"class_id": "class_alternate_rogue",
		"name": "Альтернативный Плут",
		"abilities": ["ability_alt_rogue_sneak_strike", "ability_alt_rogue_evasion"],
		"passives": [],
		"caster": false,
		"defense_passive": 0,
		"heal_abilities": [],
	},
	{
		"class_id": "class_the_lingering_soul",
		"name": "Неупокоенная душа",
		"abilities": ["ability_lingering_soul_phantom_call", "ability_lingering_soul_spectral_form"],
		"passives": [],
		"caster": false,
		"defense_passive": 0,
		"heal_abilities": [],
	},
]
const HOMEBREW_HERO_IDS := ["g105", "g106", "g107", "g108", "g109", "g110", "g111", "g112", "g113", "g114", "g115", "g116", "g117", "g118", "g119"]
const FIXED_IDS := ["h001", "h002", "h003", "h004", "h005", "g101", "g102", "g103", "g104"]
const TEST_DIR := "user://homebrew_classes_tests"
const TEST_SAVE_PATH := "user://homebrew_classes_tests/save.json"

var _passed := 0
var _failed := 0
var _catalogs: Dictionary = {}
var _config: Dictionary = {}
var _rules: Dictionary = {}
var _generator = HeroGenerator.new()
var _profile_model = RpgProfileModel.new()
var _life_model = CharacterLifeModel.new()

func _init() -> void:
	var loader = RpgCatalogLoader.new()
	_catalogs = loader.load_all()
	if _catalogs.is_empty():
		printerr("FAIL: unable to load RPG catalogs: %s" % loader.last_error)
		quit(1)
		return
	var config_loader = HeroGeneratorConfigLoader.new()
	_config = config_loader.load_config()
	if _config.is_empty():
		printerr("FAIL: unable to load hero generator config: %s" % config_loader.last_error)
		quit(1)
		return
	var rules_loader = BattleRulesLoader.new()
	_rules = rules_loader.load_rules()
	if _rules.is_empty():
		printerr("FAIL: unable to load battle rules: %s" % rules_loader.last_error)
		quit(1)
		return
	_run_tests()
	_cleanup()
	print("\nHomebrewClasses tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_catalog_composition()
	_test_catalog_integrity_and_sources()
	_test_generator_config_and_many_seeds()
	_test_determinism_and_visuals()
	_test_signature_abilities_in_battle()
	_test_all_twenty_playable_classes()
	_test_audit_hardening()
	_test_gacha_pool_and_reachability()
	_test_save_load_roundtrip()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _index(entries: Array) -> Dictionary:
	var result := {}
	for entry in entries:
		if typeof(entry) == TYPE_DICTIONARY:
			result[String((entry as Dictionary).get("id", ""))] = entry
	return result

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _generate_for_class(class_id: String, seed_value: int) -> Dictionary:
	return _generator.generate(seed_value, _catalogs, _config, {"class_id": class_id})

func _battle_rules_for_dummy() -> Dictionary:
	var rules: Dictionary = _rules.duplicate(true)
	rules["solo_floor_limit"] = 0
	rules["enemy_count_base"] = 1
	rules["enemy_count_floor_divisor"] = 1000
	rules["enemy_count_max"] = 1
	rules["enemy_hp_base"] = 5000
	rules["enemy_hp_per_floor"] = 0
	rules["enemy_hp_per_index"] = 0
	rules["enemy_attack_base"] = 1
	rules["enemy_attack_per_floor"] = 0
	rules["enemy_defense_base"] = 0
	rules["enemy_defense_per_floor"] = 0
	rules["enemy_names"] = ["Манекен"]
	rules["rpg_abilities_enabled"] = true
	rules["rpg_spells_enabled"] = true
	rules["rpg_conditions_enabled"] = true
	rules["rpg_saving_throws_enabled"] = true
	rules["rpg_attack_rolls_enabled"] = true
	rules["rpg_critical_enabled"] = true
	return rules

# --- 1. Каталоги ------------------------------------------------------------

func _test_catalog_composition() -> void:
	var classes: Array = _catalogs["classes"]
	var subclasses: Array = _catalogs["subclasses"]
	var class_abilities: Array = _catalogs["class_abilities"]
	_check(classes.size() == 36, "catalog: 36 classes (5 base + 16 official + 15 homebrew)")
	_check(subclasses.size() == 241, "catalog: 241 subclasses (3 base + 118 official + 120 homebrew)")
	_check(class_abilities.size() == 40, "catalog: 40 class abilities (10 base + 30 homebrew)")
	var by_id := _index(classes)
	var preserved := [
		"class_warrior", "class_archer", "class_mage", "class_support", "class_guardian",
		"class_sorcerer", "class_warlock", "class_wizard", "class_artificer",
		"class_expert_sidekick", "class_spellcaster_sidekick", "class_warrior_sidekick",
		"class_barbarian", "class_bard", "class_cleric", "class_druid", "class_fighter",
		"class_monk", "class_paladin", "class_ranger", "class_rogue",
	]
	for class_id in preserved:
		_check(by_id.has(class_id), "catalog: preserved class %s" % class_id)
	var expected_homebrew := [
		"class_alchemist", "class_alternate_barbarian", "class_alternate_fighter",
		"class_alternate_monk", "class_alternate_rogue", "class_warlord", "class_jaeger",
		"class_stargazer", "class_blood_hunter", "class_magus", "class_mystic",
		"class_the_lingering_soul", "class_savant", "class_runekeeper", "class_shaman",
	]
	for class_id in expected_homebrew:
		_check(by_id.has(class_id), "catalog: homebrew class %s present" % class_id)
	var base_subclasses := 0
	var official_subclasses := 0
	var homebrew_subclasses := 0
	var homebrew_sub_counts := {}
	var subclass_ids := {}
	for subclass in subclasses:
		var sid := String((subclass as Dictionary).get("id", ""))
		subclass_ids[sid] = true
		var tags: Array = (subclass as Dictionary).get("tags", [])
		if tags.has("homebrew"):
			homebrew_subclasses += 1
			var cid := String((subclass as Dictionary).get("class_id", ""))
			homebrew_sub_counts[cid] = int(homebrew_sub_counts.get(cid, 0)) + 1
		elif tags.has("dndsu"):
			official_subclasses += 1
		else:
			base_subclasses += 1
	_check(base_subclasses == 3 and official_subclasses == 118 and homebrew_subclasses == 120, "catalog: subclass split 3/118/120")
	_check(subclass_ids.size() == subclasses.size(), "catalog: unique subclass ids")
	_check(int(homebrew_sub_counts.get("class_alchemist", 0)) == 11, "catalog: alchemist 11 subclasses")
	_check(int(homebrew_sub_counts.get("class_blood_hunter", 0)) == 4, "catalog: blood hunter 4 subclasses")
	_check(int(homebrew_sub_counts.get("class_shaman", 0)) == 4, "catalog: shaman 4 subclasses")
	_check(int(homebrew_sub_counts.get("class_stargazer", 0)) == 4, "catalog: stargazer 4 subclasses")
	_check(int(homebrew_sub_counts.get("class_warlord", 0)) == 12, "catalog: warlord 12 subclasses")
	_check(int(homebrew_sub_counts.get("class_magus", 0)) == 7, "catalog: magus 7 subclasses")
	_check(subclass_ids.has("subclass_vanguard"), "catalog: base subclass vanguard preserved")
	_check(subclass_ids.has("subclass_wizard_evocation"), "catalog: official subclass evocation preserved")
	_check(subclass_ids.has("subclass_alchemist_amorist"), "catalog: homebrew subclass amorist imported")

# --- 2. Целостность и источники --------------------------------------------

func _test_catalog_integrity_and_sources() -> void:
	var classes := _index(_catalogs["classes"])
	var subclasses := _index(_catalogs["subclasses"])
	var class_abilities := _index(_catalogs["class_abilities"])
	var spells_index := _index(_catalogs["spells"])
	var hb_class_count := 0
	for class_id in classes.keys():
		var entry: Dictionary = classes[class_id]
		var tags: Array = entry.get("tags", [])
		if not tags.has("homebrew"):
			continue
		hb_class_count += 1
		_check(tags.has("dndsu"), "integrity: %s has dndsu tag" % class_id)
		_check(String(entry.get("source_url", "")).begins_with("https://dnd.su/homebrew/class/"), "integrity: %s source_url" % class_id)
		_check(String(entry.get("name", "")) != "", "integrity: %s name" % class_id)
		_check(String(entry.get("description", "")) != "", "integrity: %s description" % class_id)
		_check(String(entry.get("hit_die", "")) in ["1d6", "1d8", "1d10", "1d12"], "integrity: %s hit_die" % class_id)
		var table: Array = entry.get("feature_table", [])
		_check(table.size() == 20, "integrity: %s feature_table has 20 levels" % class_id)
		for index_value in range(table.size()):
			var row: Dictionary = table[index_value]
			_check(int(row.get("level", 0)) == index_value + 1, "integrity: %s feature_table level %d" % [class_id, index_value + 1])
			_check(typeof(row.get("features", null)) == TYPE_ARRAY, "integrity: %s feature_table features array %d" % [class_id, index_value + 1])
		_check(String(entry.get("starting_equipment", "")) != "", "integrity: %s starting_equipment" % class_id)
		var saves: Array = entry.get("saving_throws", [])
		_check(saves.size() >= 1 and saves.size() <= 2, "integrity: %s saving throws 1..2" % class_id)
		var choices: Dictionary = entry.get("skill_choices", {})
		_check(int(choices.get("choose", 0)) >= 1 and typeof(choices.get("options", null)) == TYPE_ARRAY, "integrity: %s skill choices" % class_id)
	_check(hb_class_count == 15, "integrity: 15 homebrew classes tagged")
	if classes.has("class_stargazer"):
		_check(String(classes["class_stargazer"].get("adaptation", "")).to_lower().contains("скимитар"), "integrity: stargazer proficiency adaptation documented")
	if classes.has("class_the_lingering_soul"):
		_check(String(classes["class_the_lingering_soul"].get("adaptation", "")).to_lower().contains("один спасбросок"), "integrity: lingering soul adaptation documented")
	for class_id in classes.keys():
		var hb_entry: Dictionary = classes[class_id]
		if (hb_entry.get("tags", []) as Array).has("homebrew"):
			_check(String(hb_entry.get("starting_equipment", "")) != "" and not String(hb_entry.get("starting_equipment", "")).contains("…"), "integrity: %s clean starting_equipment" % class_id)
	var expected_proficiencies := {
		"class_alchemist": ["armor_light", "weapons_simple"],
		"class_blood_hunter": ["armor_light", "armor_medium", "shield", "weapons_simple", "weapons_martial"],
		"class_shaman": ["armor_light", "shield", "weapons_simple"],
		"class_warlord": ["armor_light", "armor_medium", "shield", "weapons_simple", "weapons_martial"],
		"class_stargazer": ["armor_light", "weapons_simple", "weapons_martial"],
		"class_magus": ["armor_light", "armor_medium", "shield", "weapons_simple", "weapons_martial"],
		"class_mystic": ["armor_light", "weapons_simple"],
		"class_jaeger": ["armor_light", "armor_medium", "weapons_simple", "weapons_martial"],
		"class_runekeeper": ["armor_light", "armor_medium", "shield", "weapons_simple", "weapons_martial"],
		"class_savant": ["armor_light", "weapons_simple", "weapons_martial"],
		"class_alternate_barbarian": ["armor_light", "armor_medium", "shield", "weapons_simple", "weapons_martial"],
		"class_alternate_fighter": ["armor_light", "armor_medium", "armor_heavy", "shield", "weapons_simple", "weapons_martial"],
		"class_alternate_monk": ["weapons_simple", "weapons_martial"],
		"class_alternate_rogue": ["armor_light", "weapons_simple", "weapons_martial"],
		"class_the_lingering_soul": [],
	}
	for playable in PLAYABLE_HOMEBREW:
		var class_id := String(playable["class_id"])
		var entry: Dictionary = classes.get(class_id, {})
		_check(not entry.is_empty(), "integrity: playable %s exists" % class_id)
		_check((entry.get("proficiencies", []) as Array) == (expected_proficiencies[class_id] as Array), "integrity: %s proficiencies" % class_id)
		var expected_ability_ids: Array = (playable["abilities"] as Array) + (playable["passives"] as Array)
		_check((entry.get("ability_ids", []) as Array) == expected_ability_ids, "integrity: %s ability_ids mapping" % class_id)
		var casting_expected := bool(playable["caster"])
		if casting_expected:
			_check(entry.has("spellcasting_ability"), "integrity: %s is caster" % class_id)
			_check((entry.get("spell_ids", []) as Array).size() >= 4, "integrity: %s spell list" % class_id)
			for spell_id in entry.get("spell_ids", []):
				_check(spells_index.has(String(spell_id)), "integrity: %s spell %s exists" % [class_id, String(spell_id)])
		else:
			_check(not entry.has("spellcasting_ability"), "integrity: %s non-caster" % class_id)
			_check((entry.get("spell_ids", []) as Array).is_empty(), "integrity: %s no spell list" % class_id)
		for ability_id in (playable["abilities"] as Array) + (playable["passives"] as Array):
			_check(class_abilities.has(String(ability_id)), "integrity: ability %s in catalog" % String(ability_id))
			if class_abilities.has(String(ability_id)):
				_check(int(class_abilities[String(ability_id)].get("min_level", 0)) == 1, "integrity: %s min_level 1" % String(ability_id))
	for catalog_name in ["races", "backgrounds", "spells", "items", "monsters", "conditions", "feats"]:
		var count := 0
		for entry in _catalogs[catalog_name]:
			if ((entry as Dictionary).get("tags", []) as Array).has("homebrew"):
				count += 1
		_check(count == 0, "integrity: no homebrew tags in %s" % catalog_name)
	var sources: Array = _catalogs["manifest"]["sources"]
	_check(sources.size() == 4, "source: 4 manifest sources")
	var hb_source := {}
	for source in sources:
		if String((source as Dictionary).get("name", "")) == "dnd.su homebrew":
			hb_source = source
	_check(not hb_source.is_empty(), "source: dnd.su homebrew present")
	_check(String(hb_source.get("repository", "")) == "https://dnd.su/homebrew/class/", "source: homebrew repository url")
	_check(String(hb_source.get("commit", "")).begins_with("snapshot-"), "source: homebrew snapshot date")
	_check(String(hb_source.get("rights", "")).to_lower().contains("polite"), "source: homebrew rights/politeness note")
	_check(String(_catalogs["manifest"].get("content_version", "")) == "2.1.0", "source: content_version 2.1.0")
	var hb_sub_count := 0
	for subclass_id in subclasses.keys():
		var subclass: Dictionary = subclasses[subclass_id]
		_check(classes.has(String(subclass.get("class_id", ""))), "integrity: subclass %s class exists" % subclass_id)
		if (subclass.get("tags", []) as Array).has("homebrew"):
			hb_sub_count += 1
			_check(String(subclass.get("source_url", "")).begins_with("https://dnd.su/homebrew/class/"), "integrity: subclass %s source_url" % subclass_id)
	_check(hb_sub_count == 120, "integrity: 120 homebrew subclasses")

# --- 3. Генератор: конфиг, 240 seed, валидность ----------------------------

func _test_generator_config_and_many_seeds() -> void:
	var class_ids: Array = _config["class_ids"]
	_check(class_ids.size() == 20, "generator: 20 playable classes in config")
	var classes := _index(_catalogs["classes"])
	var backgrounds := _index(_catalogs["backgrounds"])
	var items_index := _index(_catalogs["items"])
	for playable in PLAYABLE_HOMEBREW:
		var class_id := String(playable["class_id"])
		_check(class_ids.has(class_id), "generator: config lists %s" % class_id)
		var template: Dictionary = (_config["class_templates"] as Dictionary).get(class_id, {})
		_check(not template.is_empty(), "generator: template for %s" % class_id)
		_check((template.get("ability_pool", []) as Array).size() == 2, "generator: %s two signature abilities" % class_id)
		_check(int(template.get("ability_pick", 0)) == 2, "generator: %s picks both abilities" % class_id)
	var total_seeds := 0
	var total_valid := 0
	for class_index in range(PLAYABLE_HOMEBREW.size()):
		var playable: Dictionary = PLAYABLE_HOMEBREW[class_index]
		var class_id := String(playable["class_id"])
		var hero_class_name := String(playable["name"])
		var class_entry: Dictionary = classes.get(class_id, {})
		_check(String(class_entry.get("name", "")) == hero_class_name, "generator: class display name %s" % hero_class_name)
		var seen_names := {}
		var seen_races := {}
		var seen_backgrounds := {}
		var seen_weapons := {}
		var class_template: Dictionary = (_config["class_templates"] as Dictionary).get(class_id, {})
		var weapon_pool: Array = class_template.get("weapon_pool", [])
		for seed_offset in range(40):
			total_seeds += 1
			var seed_value := 91000 + class_index * 1000 + seed_offset
			var generated := _generate_for_class(class_id, seed_value)
			if not bool(generated.get("ok", false)):
				_check(false, "seed %s/%d: generation failed: %s" % [class_id, seed_value, String(generated.get("error", ""))])
				continue
			var hero: Dictionary = generated["hero"]
			var validation: Dictionary = _generator.validate_hero(hero, _catalogs)
			if not bool(validation.get("ok", false)):
				_check(false, "seed %s/%d: validate_hero: %s" % [class_id, seed_value, String(validation.get("error", ""))])
				continue
			var rpg: Dictionary = hero.get("rpg", {})
			var rpg_validation: Dictionary = _profile_model.validate(rpg, _catalogs, 1, "homebrew %s/%d" % [class_id, seed_value])
			if not bool(rpg_validation.get("ok", false)):
				_check(false, "seed %s/%d: RpgProfileModel: %s" % [class_id, seed_value, String(rpg_validation.get("error", ""))])
				continue
			var life_validation: Dictionary = _life_model.validate(hero.get("life", null), String(hero.get("id", "")))
			if not bool(life_validation.get("ok", false)):
				_check(false, "seed %s/%d: CharacterLifeModel: %s" % [class_id, seed_value, String(life_validation.get("error", ""))])
				continue
			total_valid += 1
			seen_names[String(hero.get("name", ""))] = true
			seen_races[String(rpg.get("race_id", ""))] = true
			seen_backgrounds[String(rpg.get("background_id", ""))] = true
			var equipment: Dictionary = rpg.get("equipment", {})
			if equipment.get("weapon", null) != null:
				seen_weapons[String(equipment["weapon"])] = true
			var abilities: Array = rpg.get("abilities", [])
			if abilities.size() != 2:
				_check(false, "seed %s/%d: two signature abilities expected (%s)" % [class_id, seed_value, str(abilities)])
			for ability_id in playable["abilities"]:
				if not abilities.has(String(ability_id)):
					_check(false, "seed %s/%d: ability %s present" % [class_id, seed_value, String(ability_id)])
			if String(rpg.get("class_id", "")) != class_id:
				_check(false, "seed %s/%d: class_id" % [class_id, seed_value])
			if String(hero.get("class", "")) != hero_class_name:
				_check(false, "seed %s/%d: hero class name" % [class_id, seed_value])
			var skills: Array = rpg.get("skills", [])
			if skills.size() < 3:
				_check(false, "seed %s/%d: skills present" % [class_id, seed_value])
			var background: Dictionary = backgrounds.get(String(rpg.get("background_id", "")), {})
			for skill_id in background.get("skill_ids", []):
				if not skills.has(String(skill_id)):
					_check(false, "seed %s/%d: missing background skill %s" % [class_id, seed_value, String(skill_id)])
			var spells: Array = rpg.get("known_spells", [])
			if bool(playable["caster"]):
				if spells.size() != 4:
					_check(false, "seed %s/%d: caster knows 4 spells (got %d)" % [class_id, seed_value, spells.size()])
				for spell_id in spells:
					if not (class_entry.get("spell_ids", []) as Array).has(String(spell_id)):
						_check(false, "seed %s/%d: spell %s belongs to class" % [class_id, seed_value, String(spell_id)])
			elif not spells.is_empty():
				_check(false, "seed %s/%d: non-caster has no spells" % [class_id, seed_value])
			if not (equipment.has("trinket") and equipment["trinket"] != null):
				_check(false, "seed %s/%d: trinket" % [class_id, seed_value])
			# Щит не сочетается с двуручным/дальнобойным (ammunition) оружием.
			if equipment.get("armor", null) == "item_guard_shield" and equipment.get("weapon", null) != null:
				var shield_weapon: Dictionary = items_index.get(String(equipment["weapon"]), {})
				var weapon_props: Array = shield_weapon.get("properties", [])
				if weapon_props.has("two_handed") or weapon_props.has("ammunition"):
					_check(false, "seed %s/%d: shield conflicts with %s" % [class_id, seed_value, String(equipment["weapon"])])
			var inventory: Array = rpg.get("inventory", [])
			if inventory.size() != 1 or String((inventory[0] as Dictionary).get("item_id", "")) != "item_restoration_draught" or int((inventory[0] as Dictionary).get("quantity", 0)) != 2:
				_check(false, "seed %s/%d: starter potions" % [class_id, seed_value])
		_check(seen_names.size() >= 30, "%s: names vary across 40 seeds (got %d)" % [class_id, seen_names.size()])
		_check(seen_races.size() >= 4, "%s: races vary (got %d)" % [class_id, seen_races.size()])
		_check(seen_backgrounds.size() >= 5, "%s: backgrounds vary (got %d)" % [class_id, seen_backgrounds.size()])
		if weapon_pool.is_empty():
			_check(seen_weapons.is_empty(), "%s: no weapon (class without weapon proficiencies)" % class_id)
		else:
			_check(seen_weapons.size() >= 2, "%s: weapons vary (got %d)" % [class_id, seen_weapons.size()])
	_check(total_seeds == 600, "generator: 600 seeds generated (15 classes x 40)")
	_check(total_valid == 600, "generator: all 600 generated homebrew heroes valid (got %d)" % total_valid)

# --- 4. Детерминизм и визуал ------------------------------------------------

func _test_determinism_and_visuals() -> void:
	for playable in PLAYABLE_HOMEBREW:
		var class_id := String(playable["class_id"])
		var first := _generate_for_class(class_id, 424242)
		var second := _generate_for_class(class_id, 424242)
		var other := _generate_for_class(class_id, 424243)
		_check(bool(first.get("ok", false)) and bool(second.get("ok", false)) and bool(other.get("ok", false)), "%s: determinism generation ok" % class_id)
		if not bool(first.get("ok", false)) or not bool(second.get("ok", false)) or not bool(other.get("ok", false)):
			continue
		_check(JSON.stringify(first["hero"]) == JSON.stringify(second["hero"]), "%s: same seed -> identical hero" % class_id)
		_check(JSON.stringify(first["hero"]) != JSON.stringify(other["hero"]), "%s: different seed -> different hero" % class_id)
		var hero: Dictionary = first["hero"]
		var hero_id := String(hero.get("id", ""))
		var portrait: Image = ProceduralArt.hero_portrait(hero_id, String(hero.get("class", "")), String(hero.get("rarity", "")))
		var sprite: Image = ProceduralArt.battle_hero_sprite(hero_id, String(hero.get("class", "")), String(hero.get("rarity", "")))
		_check(portrait != null and portrait.get_size() == Vector2i(96, 96), "%s: procedural portrait for generated hero" % class_id)
		_check(sprite != null and sprite.get_size() == Vector2i(96, 128), "%s: procedural battle sprite for generated hero" % class_id)
		var probe_id := "homebrew_probe_" + class_id
		var kind_portrait: Image = ProceduralArt.hero_portrait(probe_id, String(playable["name"]), "SR")
		var kind_sprite: Image = ProceduralArt.battle_hero_sprite(probe_id, String(playable["name"]), "SR")
		_check(kind_portrait != null and kind_sprite != null, "%s: procedural art by class name" % class_id)

# --- 5. Бой: способности, пассивки, заклинания --------------------------------

func _run_battle_for(class_id: String, seed_value: int, hp_ratio: float = 1.0) -> Dictionary:
	var generated := _generate_for_class(class_id, seed_value)
	if not bool(generated.get("ok", false)):
		return {"ok": false, "error": String(generated.get("error", "")), "events": [], "battle": null, "hero": {}}
	var hero: Dictionary = generated["hero"]
	if hp_ratio < 1.0:
		hero["hp"] = maxi(1, int(float(hero["max_hp"]) * hp_ratio))
	var battle = BattleManagerScript.new(seed_value * 7 + 13)
	var events: Array = []
	battle.battle_event.connect(func(event: Dictionary) -> void:
		events.append(event.duplicate(true))
	)
	battle.setup([hero], 1, _battle_rules_for_dummy(), _catalogs)
	battle.start()
	for _round in range(10):
		if bool(battle.finished):
			break
		battle.advance(0.85)
	var party_hero: Dictionary = battle.party[0] if battle.party.size() > 0 else {}
	return {"ok": true, "error": "", "events": events, "battle": battle, "hero": party_hero}

func _events_of(events: Array, event_type: String) -> Array:
	var result: Array = []
	for event in events:
		if typeof(event) == TYPE_DICTIONARY and String((event as Dictionary).get("type", "")) == event_type:
			result.append(event)
	return result

func _ability_events(events: Array, ability_id: String) -> Array:
	var result: Array = []
	for event in _events_of(events, "ability_used"):
		if String((event as Dictionary).get("ability_id", "")) == ability_id:
			result.append(event)
	return result

func _condition_events(events: Array, condition_id: String) -> Array:
	var result: Array = []
	for event in _events_of(events, "condition_applied"):
		if String((event as Dictionary).get("condition_id", "")) == condition_id:
			result.append(event)
	return result

func _test_signature_abilities_in_battle() -> void:
	for class_index in range(PLAYABLE_HOMEBREW.size()):
		var playable: Dictionary = PLAYABLE_HOMEBREW[class_index]
		var class_id := String(playable["class_id"])
		var start_ratio := 0.4 if not (playable["heal_abilities"] as Array).is_empty() else 1.0
		var run := _run_battle_for(class_id, 77000 + class_index, start_ratio)
		_check(bool(run["ok"]), "%s: battle setup ok (%s)" % [class_id, String(run.get("error", ""))])
		if not bool(run["ok"]):
			continue
		var events: Array = run["events"]
		var min_ability_uses := (playable["abilities"] as Array).size()
		_check(_events_of(events, "ability_used").size() >= min_ability_uses, "%s: at least %d ability uses in battle (got %d)" % [class_id, min_ability_uses, _events_of(events, "ability_used").size()])
		for ability_id in playable["abilities"]:
			var uses := _ability_events(events, String(ability_id))
			_check(uses.size() >= 1, "%s: ability %s fired in battle (got %d)" % [class_id, String(ability_id), uses.size()])
			var ability_entry: Dictionary = _index(_catalogs["class_abilities"]).get(String(ability_id), {})
			var max_uses := int(ability_entry.get("uses_per_rest", 0))
			_check(max_uses >= 1 and uses.size() <= max_uses, "%s: ability %s respects uses_per_rest %d (used %d)" % [class_id, String(ability_id), max_uses, uses.size()])
		for heal_id in playable["heal_abilities"]:
			var heal_events := _ability_events(events, String(heal_id))
			var healed := false
			for event in heal_events:
				if int((event as Dictionary).get("heal", 0)) > 0:
					healed = true
			_check(healed, "%s: heal ability %s restores HP" % [class_id, String(heal_id)])
		var defense_passive := int(playable["defense_passive"])
		var battle_model = run["battle"]
		var party_hero: Dictionary = run["hero"]
		if defense_passive > 0 and battle_model != null:
			var expected_defense := int(party_hero.get("defense", 0)) + defense_passive
			var condition_bonus := int(battle_model._condition_defense_bonus(party_hero))
			_check(int(battle_model._effective_defense(party_hero)) == expected_defense + condition_bonus, "%s: passive defense +%d in effective defense" % [class_id, defense_passive])
		match class_id:
			"class_alchemist":
				var bombs := _ability_events(events, "ability_alchemist_acid_bomb")
				var damaged := false
				for event in bombs:
					if int((event as Dictionary).get("damage", 0)) > 0:
						damaged = true
				_check(damaged, "alchemist: acid bomb deals damage")
			"class_blood_hunter":
				var rites := _ability_events(events, "ability_blood_hunter_crimson_rite")
				var paid := false
				var dealt := false
				for event in rites:
					if int((event as Dictionary).get("self_damage", 0)) == 4:
						paid = true
					if int((event as Dictionary).get("damage", 0)) > 0:
						dealt = true
				_check(paid, "blood hunter: crimson rite costs 4 HP")
				_check(dealt, "blood hunter: crimson rite deals damage")
				var curse_events := _ability_events(events, "ability_blood_hunter_blood_curse")
				_check(curse_events.size() >= 1, "blood hunter: blood curse used")
				var fear_events := _condition_events(events, "condition_frightened")
				_check(fear_events.size() >= 1, "blood hunter: blood curse applies frightened")
				if curse_events.size() >= 1 and fear_events.size() >= 1:
					_check(String((fear_events[0] as Dictionary).get("source", "")) == "ability_blood_hunter_blood_curse", "blood hunter: frightened sourced from blood curse")
					_check(String((fear_events[0] as Dictionary).get("target", "")) != String((curse_events[0] as Dictionary).get("actor", "")), "blood hunter: frightened applied to enemy")
			"class_shaman":
				var ward_events := _condition_events(events, "condition_shielded")
				var ward_used := false
				for event in ward_events:
					if String((event as Dictionary).get("source", "")) == "ability_shaman_spirit_ward":
						ward_used = true
				_check(ward_used, "shaman: spirit ward applies shielded")
				_check(_events_of(events, "spell_cast").size() >= 1, "shaman: casts a spell in battle")
			"class_warlord":
				var strike_events := _ability_events(events, "ability_warlord_command_strike")
				_check(strike_events.size() >= 1, "warlord: command strike used")
				_check(_events_of(events, "hero_attack").size() >= 2, "warlord: command strike yields extra attack")
			"class_stargazer":
				var fate_events := _condition_events(events, "condition_frightened")
				_check(fate_events.size() >= 1, "stargazer: fate seal applies frightened")
				var ward_events := _condition_events(events, "condition_shielded")
				_check(ward_events.size() >= 1, "stargazer: astral ward applies shielded")
				_check(_events_of(events, "spell_cast").size() >= 1, "stargazer: casts a spell in battle")
			"class_magus":
				var strikes := _ability_events(events, "ability_magus_arcane_strike")
				var damaged := false
				for event in strikes:
					if int((event as Dictionary).get("damage", 0)) > 0:
						damaged = true
				_check(damaged, "magus: arcane strike deals damage")
				_check(_events_of(events, "spell_cast").size() >= 1, "magus: casts a spell in battle")
			"class_mystic":
				var blades := _ability_events(events, "ability_mystic_psychic_blade")
				var blade_damaged := false
				for event in blades:
					if int((event as Dictionary).get("damage", 0)) > 0:
						blade_damaged = true
				_check(blade_damaged, "mystic: psychic blade deals damage")
				var bar_events := _condition_events(events, "condition_shielded")
				var bar_used := false
				for event in bar_events:
					if String((event as Dictionary).get("source", "")) == "ability_mystic_mind_barrier":
						bar_used = true
				_check(bar_used, "mystic: mind barrier applies shielded")
			"class_jaeger":
				var shots := _ability_events(events, "ability_jaeger_aimed_shot")
				var shot_damaged := false
				for event in shots:
					if int((event as Dictionary).get("damage", 0)) > 0:
						shot_damaged = true
				_check(shot_damaged, "jaeger: aimed shot deals damage")
			"class_runekeeper":
				var runes := _ability_events(events, "ability_runekeeper_rune_of_flame")
				var rune_damaged := false
				for event in runes:
					if int((event as Dictionary).get("damage", 0)) > 0:
						rune_damaged = true
				_check(rune_damaged, "runekeeper: rune of flame deals damage")
			"class_savant":
				var strikes := _ability_events(events, "ability_savant_analytic_strike")
				var strike_damaged := false
				for event in strikes:
					if int((event as Dictionary).get("damage", 0)) > 0:
						strike_damaged = true
				_check(strike_damaged, "savant: analytic strike deals damage")
			"class_alternate_barbarian":
				var rage_events := _ability_events(events, "ability_alt_barbarian_rage")
				_check(rage_events.size() >= 1, "alt barbarian: rage used")
				_check(_events_of(events, "hero_attack").size() >= 2, "alt barbarian: rage yields extra attack")
				var frenzied := _ability_events(events, "ability_alt_barbarian_frenzied_blow")
				var frenzied_damaged := false
				for event in frenzied:
					if int((event as Dictionary).get("damage", 0)) > 0:
						frenzied_damaged = true
				_check(frenzied_damaged, "alt barbarian: frenzied blow deals damage")
			"class_alternate_fighter":
				var wind_events := _ability_events(events, "ability_alt_fighter_second_wind")
				var wind_healed := false
				for event in wind_events:
					if int((event as Dictionary).get("heal", 0)) > 0:
						wind_healed = true
				_check(wind_healed, "alt fighter: second wind restores HP")
				var power_events := _ability_events(events, "ability_alt_fighter_power_strike")
				var power_damaged := false
				for event in power_events:
					if int((event as Dictionary).get("damage", 0)) > 0:
						power_damaged = true
				_check(power_damaged, "alt fighter: power strike deals damage")
			"class_alternate_monk":
				var flurry_events := _ability_events(events, "ability_alt_monk_flurry")
				_check(flurry_events.size() >= 1, "alt monk: flurry used")
				_check(_events_of(events, "hero_attack").size() >= 2, "alt monk: flurry yields extra attack")
			"class_alternate_rogue":
				var sneak_events := _ability_events(events, "ability_alt_rogue_sneak_strike")
				var sneak_damaged := false
				for event in sneak_events:
					if int((event as Dictionary).get("damage", 0)) > 0:
						sneak_damaged = true
				_check(sneak_damaged, "alt rogue: sneak strike deals damage")
				var evade_events := _condition_events(events, "condition_shielded")
				var evade_used := false
				for event in evade_events:
					if String((event as Dictionary).get("source", "")) == "ability_alt_rogue_evasion":
						evade_used = true
				_check(evade_used, "alt rogue: evasion applies shielded")
			"class_the_lingering_soul":
				var calls := _ability_events(events, "ability_lingering_soul_phantom_call")
				var call_paid := false
				var call_damaged := false
				for event in calls:
					if int((event as Dictionary).get("self_damage", 0)) == 3:
						call_paid = true
					if int((event as Dictionary).get("damage", 0)) > 0:
						call_damaged = true
				_check(call_paid, "lingering soul: phantom call costs 3 HP")
				_check(call_damaged, "lingering soul: phantom call deals damage")
				var form_events := _condition_events(events, "condition_shielded")
				var form_used := false
				for event in form_events:
					if String((event as Dictionary).get("source", "")) == "ability_lingering_soul_spectral_form":
						form_used = true
				_check(form_used, "lingering soul: spectral form applies shielded")

# --- 5a. Все 20 играбельных классов: генерация, детерминизм, бой, сохранение --

func _test_all_twenty_playable_classes() -> void:
	var class_ids: Array = _config["class_ids"]
	_check(class_ids.size() == 20, "all playable: 20 classes in config")
	var templates: Dictionary = _config["class_templates"]
	var classes := _index(_catalogs["classes"])
	var valid_seeds := 0
	var battle_runs := 0
	var save_roundtrips := 0
	for class_index in range(class_ids.size()):
		var class_id := String(class_ids[class_index])
		_check(classes.has(class_id), "all playable: class %s exists in catalog" % class_id)
		_check(templates.has(class_id), "all playable: template %s exists" % class_id)
		var first := _generate_for_class(class_id, 88000 + class_index)
		var second := _generate_for_class(class_id, 88000 + class_index)
		var other := _generate_for_class(class_id, 99000 + class_index)
		var gen_ok := bool(first.get("ok", false)) and bool(second.get("ok", false)) and bool(other.get("ok", false))
		_check(gen_ok, "all playable: %s generation ok (%s)" % [class_id, String(first.get("error", ""))])
		if not gen_ok:
			continue
		_check(JSON.stringify(first["hero"]) == JSON.stringify(second["hero"]), "all playable: %s deterministic" % class_id)
		_check(JSON.stringify(first["hero"]) != JSON.stringify(other["hero"]), "all playable: %s different seed differs" % class_id)
		for offset in range(1, 6):
			var extra := _generate_for_class(class_id, 88000 + class_index + offset)
			if not bool(extra.get("ok", false)):
				_check(false, "all playable: %s seed +%d failed: %s" % [class_id, offset, String(extra.get("error", ""))])
				continue
			var extra_validation: Dictionary = _generator.validate_hero(extra["hero"], _catalogs)
			if not bool(extra_validation.get("ok", false)):
				_check(false, "all playable: %s seed +%d invalid: %s" % [class_id, offset, String(extra_validation.get("error", ""))])
				continue
			valid_seeds += 1
		var hero: Dictionary = first["hero"]
		# Бой: старт с 40% HP, чтобы у лечащих классов сработали heal-способности,
		# и проверяем, что бой реально идёт и герой действует (атака/способность/заклинание).
		var run := _run_battle_for(class_id, 88000 + class_index, 0.4)
		_check(bool(run["ok"]), "all playable: %s battle setup ok (%s)" % [class_id, String(run.get("error", ""))])
		if bool(run["ok"]):
			battle_runs += 1
			var events: Array = run["events"]
			var action_events := _events_of(events, "hero_attack").size() + _events_of(events, "ability_used").size() + _events_of(events, "spell_cast").size()
			_check(action_events >= 1, "all playable: %s acts in battle (%d events)" % [class_id, action_events])
			var state_events: Dictionary = {}
			for event in events:
				if typeof(event) == TYPE_DICTIONARY:
					state_events[String((event as Dictionary).get("type", ""))] = true
			_check(state_events.has("battle_started"), "all playable: %s battle_started emitted" % class_id)
		# Сохранение/загрузка сгенерированного героя.
		var save_path := "%s_all20_%d.json" % [TEST_SAVE_PATH, class_index]
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
		var manager = SaveManagerScript.new(save_path)
		var saved: bool = manager.save_game({
			"heroes": [hero],
			"reserve": [],
			"floor": 1,
			"gold": 100,
			"starter_seed": int(hero.get("generation_seed", 0)),
			"solo_start": true,
		})
		_check(saved, "all playable: %s saved (%s)" % [class_id, manager.last_save_error])
		if saved:
			var loader = SaveManagerScript.new(save_path)
			var loaded: Dictionary = loader.load_game()
			var loaded_heroes: Array = loaded.get("heroes", [])
			if loaded_heroes.size() == 1:
				var restored: Dictionary = loaded_heroes[0]
				_check(JSON.stringify(restored.get("rpg", {})) == JSON.stringify(hero.get("rpg", {})), "all playable: %s rpg restored" % class_id)
				_check(builder_validate(restored), "all playable: %s restored hero valid" % class_id)
				save_roundtrips += 1
			else:
				_check(false, "all playable: %s restored one hero (got %d)" % [class_id, loaded_heroes.size()])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	_check(valid_seeds == 100, "all playable: 100 extra seeds valid (20 classes x 5), got %d" % valid_seeds)
	_check(battle_runs == 20, "all playable: 20 battles ran, got %d" % battle_runs)
	_check(save_roundtrips == 20, "all playable: 20 save roundtrips, got %d" % save_roundtrips)

func builder_validate(hero: Dictionary) -> bool:
	return bool(_generator.validate_hero(hero, _catalogs).get("ok", false))

# --- 5b. Аудит-упрочнение: форматтер, негативы, условия, self_damage --------

func _test_audit_hardening() -> void:
	# Форматтер ability_used: урон, цена HP, состояние; прежние ветки целы.
	var formatter = EventLogFormatter.new()
	var damage_line: String = formatter.format_battle_event({
		"type": "ability_used", "actor": "Алхимик", "ability_name": "Кислотная бомба",
		"target": "Манекен", "damage": 12, "self_damage": 0, "heal": 0, "hp": 90,
	})
	_check(damage_line.contains("Манекен получает 12 урона."), "formatter: ability_used damage")
	var price_line: String = formatter.format_battle_event({
		"type": "ability_used", "actor": "Кровавый охотник", "ability_name": "Алый обряд",
		"target": "Манекен", "damage": 9, "self_damage": 4, "heal": 0, "hp": 80,
	})
	_check(price_line.contains("Манекен получает 9 урона.") and price_line.contains("Цена: 4 HP."), "formatter: ability_used self_damage price")
	var condition_line: String = formatter.format_battle_event({
		"type": "ability_used", "actor": "Звездочёт", "ability_name": "Печать судьбы",
		"target": "Манекен", "condition_name": "Испуг", "heal": 0, "hp": 90,
	})
	_check(condition_line.contains("Состояние: «Испуг»."), "formatter: ability_used condition")
	var heal_line: String = formatter.format_battle_event({
		"type": "ability_used", "actor": "Шаман", "ability_name": "Целебный тотем",
		"target": "Шаман", "heal": 5, "hp": 55,
	})
	_check(heal_line.contains("Восстановлено HP: 5.") and not heal_line.contains("Цена:") and not heal_line.contains("Состояние:"), "formatter: ability_used heal unchanged")

	# Смешанное состояние (defense_bonus + attack_*) не подключается к способности.
	var combat = RpgCombatService.new()
	_check(combat.condition_target_kind({"defense_bonus": 2, "attack_advantage": true}) == "", "ability state: mixed condition rejected")
	_check(combat.condition_target_kind({"defense_bonus": 2}) == "self", "ability state: defense-only is self")
	_check(combat.condition_target_kind({"attack_disadvantage": true}) == "enemy", "ability state: attack-only is enemy")
	_check(combat.condition_target_kind({"rule_note": "x"}) == "", "ability state: reference-only condition rejected")

	# self_damage не убивает героя (пол HP 1) и списывает применение.
	var blood_generated := _generate_for_class("class_blood_hunter", 31415)
	_check(bool(blood_generated.get("ok", false)), "self_damage: blood hunter generated")
	if bool(blood_generated.get("ok", false)):
		var low_hero: Dictionary = blood_generated["hero"]
		low_hero["hp"] = 3
		var battle = BattleManagerScript.new(4242)
		var low_events: Array = []
		battle.battle_event.connect(func(event: Dictionary) -> void:
			low_events.append(event.duplicate(true))
		)
		battle.setup([low_hero], 1, _battle_rules_for_dummy(), _catalogs)
		var party_hero: Dictionary = battle.party[0]
		var ability: Dictionary = party_hero["rpg_abilities"]["ability_blood_hunter_crimson_rite"]
		var result: int = battle._process_rpg_ability(party_hero, {
			"action": "ability",
			"ability_id": "ability_blood_hunter_crimson_rite",
			"reason": "test",
			"explanation": "test",
		})
		_check(result == 2, "self_damage: action ability consumes action")
		_check(int(party_hero.get("hp", 0)) == 1, "self_damage: hp floor is 1 (got %d)" % int(party_hero.get("hp", 0)))
		_check(int(ability.get("uses_remaining", 0)) == 1, "self_damage: use consumed once")
		var low_used := _events_of(low_events, "ability_used")
		_check(low_used.size() == 1 and int((low_used[0] as Dictionary).get("self_damage", 0)) == 2, "self_damage: event reports clamped cost 2")

	# Активные состояния не перерасходуют применения (Испуг 10 раундов, щит 10 раундов).
	var blood_run := _run_battle_for("class_blood_hunter", 77101, 1.0)
	if bool(blood_run["ok"]):
		_check(_condition_events(blood_run["events"], "condition_frightened").size() == 1, "blood hunter: frightened applied once per 10 rounds")
		_check(_ability_events(blood_run["events"], "ability_blood_hunter_blood_curse").size() == 1, "blood hunter: blood curse single use")
	var star_run := _run_battle_for("class_stargazer", 77104, 1.0)
	if bool(star_run["ok"]):
		_check(_condition_events(star_run["events"], "condition_shielded").size() == 1, "stargazer: shielded applied once per 10 rounds")
		_check(_ability_events(star_run["events"], "ability_stargazer_astral_ward").size() == 1, "stargazer: astral ward not reapplied while active")

	# Бонусная способность не блокирует action-заклинание в тот же ход.
	var star_generated := _generate_for_class("class_stargazer", 77104)
	if bool(star_generated.get("ok", false)):
		var star_hero: Dictionary = star_generated["hero"]
		var battle2 = BattleManagerScript.new(5151)
		var star_events: Array = []
		battle2.battle_event.connect(func(event: Dictionary) -> void:
			star_events.append(event.duplicate(true))
		)
		battle2.setup([star_hero], 1, _battle_rules_for_dummy(), _catalogs)
		battle2.start()
		battle2.advance(0.85)  # раунд 1: печать судьбы (action) контролирует врага
		battle2.advance(0.85)  # раунд 2: звёздный оберег (bonus) + заклинание (action)
		var ward_events := _ability_events(star_events, "ability_stargazer_astral_ward")
		var spell_events := _events_of(star_events, "spell_cast")
		_check(ward_events.size() >= 1, "stargazer: astral ward fired by round 2")
		_check(spell_events.size() >= 1, "stargazer: bonus ward allows action spell in same round")

	# rpg_conditions_enabled=false: condition-способности пропускаются, атакующие работают.
	var rules_no_conditions := _battle_rules_for_dummy()
	rules_no_conditions["rpg_conditions_enabled"] = false
	var blood_generated2 := _generate_for_class("class_blood_hunter", 77102)
	if bool(blood_generated2.get("ok", false)):
		var battle3 = BattleManagerScript.new(6161)
		var events3: Array = []
		battle3.battle_event.connect(func(event: Dictionary) -> void:
			events3.append(event.duplicate(true))
		)
		battle3.setup([blood_generated2["hero"]], 1, rules_no_conditions, _catalogs)
		battle3.start()
		for _round in range(5):
			battle3.advance(0.85)
		_check(_ability_events(events3, "ability_blood_hunter_blood_curse").is_empty(), "conditions disabled: blood curse skipped")
		_check(_condition_events(events3, "condition_frightened").is_empty(), "conditions disabled: no frightened applied")
		var rites := _ability_events(events3, "ability_blood_hunter_crimson_rite")
		_check(rites.size() >= 1, "conditions disabled: blood hunter uses crimson rite instead of stalling")
	var star_generated2 := _generate_for_class("class_stargazer", 77105)
	if bool(star_generated2.get("ok", false)):
		var battle4 = BattleManagerScript.new(7171)
		var events4: Array = []
		battle4.battle_event.connect(func(event: Dictionary) -> void:
			events4.append(event.duplicate(true))
		)
		battle4.setup([star_generated2["hero"]], 1, rules_no_conditions, _catalogs)
		battle4.start()
		for _round in range(4):
			battle4.advance(0.85)
		_check(_ability_events(events4, "ability_stargazer_fate_seal").is_empty(), "conditions disabled: fate seal skipped")
		_check(_ability_events(events4, "ability_stargazer_astral_ward").is_empty(), "conditions disabled: astral ward skipped")
		_check(_events_of(events4, "spell_cast").size() >= 1, "conditions disabled: stargazer casts spells")

	# Новые condition-классы при rpg_conditions_enabled=false: condition-способности
	# пропускаются, атакующие работают; состояния не накладываются.
	var new_condition_cases := [
		{"class_id": "class_mystic", "condition_ability": "ability_mystic_mind_barrier", "attack_ability": "ability_mystic_psychic_blade"},
		{"class_id": "class_alternate_rogue", "condition_ability": "ability_alt_rogue_evasion", "attack_ability": "ability_alt_rogue_sneak_strike"},
		{"class_id": "class_the_lingering_soul", "condition_ability": "ability_lingering_soul_spectral_form", "attack_ability": "ability_lingering_soul_phantom_call"},
	]
	var case_index := 0
	for new_case in new_condition_cases:
		var case_class_id := String(new_case["class_id"])
		var generated_case := _generate_for_class(case_class_id, 78200 + case_index)
		case_index += 1
		_check(bool(generated_case.get("ok", false)), "conditions disabled: %s generated" % case_class_id)
		if not bool(generated_case.get("ok", false)):
			continue
		var battle_case = BattleManagerScript.new(8181 + case_index)
		var case_events: Array = []
		battle_case.battle_event.connect(func(event: Dictionary) -> void:
			case_events.append(event.duplicate(true))
		)
		battle_case.setup([generated_case["hero"]], 1, rules_no_conditions, _catalogs)
		battle_case.start()
		for _round in range(5):
			battle_case.advance(0.85)
		_check(_ability_events(case_events, String(new_case["condition_ability"])).is_empty(), "conditions disabled: %s skipped" % String(new_case["condition_ability"]))
		_check(_condition_events(case_events, "condition_shielded").is_empty(), "conditions disabled: %s no condition applied" % case_class_id)
		_check(_ability_events(case_events, String(new_case["attack_ability"])).size() >= 1, "conditions disabled: %s uses attack ability" % case_class_id)

	# Зов фантома (Неупокоенная душа): цена 3 HP не убивает (пол HP 1), применение расходуется.
	var soul_generated := _generate_for_class("class_the_lingering_soul", 31515)
	_check(bool(soul_generated.get("ok", false)), "self_damage: lingering soul generated")
	if bool(soul_generated.get("ok", false)):
		var soul_hero: Dictionary = soul_generated["hero"]
		soul_hero["hp"] = 3
		var soul_battle = BattleManagerScript.new(4343)
		var soul_events: Array = []
		soul_battle.battle_event.connect(func(event: Dictionary) -> void:
			soul_events.append(event.duplicate(true))
		)
		soul_battle.setup([soul_hero], 1, _battle_rules_for_dummy(), _catalogs)
		var soul_party_hero: Dictionary = soul_battle.party[0]
		var soul_ability: Dictionary = soul_party_hero["rpg_abilities"]["ability_lingering_soul_phantom_call"]
		var soul_result: int = soul_battle._process_rpg_ability(soul_party_hero, {
			"action": "ability",
			"ability_id": "ability_lingering_soul_phantom_call",
			"reason": "test",
			"explanation": "test",
		})
		_check(soul_result == 2, "self_damage: lingering phantom call consumes action")
		_check(int(soul_party_hero.get("hp", 0)) == 1, "self_damage: lingering phantom call floor is 1 HP (got %d)" % int(soul_party_hero.get("hp", 0)))
		_check(int(soul_ability.get("uses_remaining", 0)) == 1, "self_damage: lingering phantom call use consumed once")
		var soul_used := _events_of(soul_events, "ability_used")
		_check(soul_used.size() == 1 and int((soul_used[0] as Dictionary).get("self_damage", 0)) == 2, "self_damage: lingering phantom call event reports clamped cost 2")

	# M-1 аудита: homebrew-класс с непустыми владениями не принимает пустые proficiencies.
	var alch_generated := _generate_for_class("class_alchemist", 9191)
	_check(bool(alch_generated.get("ok", false)), "proficiencies: alchemist generated")
	if bool(alch_generated.get("ok", false)):
		var empty_prof_rpg: Dictionary = (alch_generated["hero"]["rpg"] as Dictionary).duplicate(true)
		empty_prof_rpg["proficiencies"] = []
		var empty_prof_result: Dictionary = _profile_model.validate(empty_prof_rpg, _catalogs, 1, "alchemist empty proficiencies")
		_check(not bool(empty_prof_result.get("ok", true)), "proficiencies: empty list rejected for homebrew class with proficiencies")

	# Справочный homebrew-класс без владений (Неупокоенная душа) — пустые proficiencies допустимы.
	var lingering: Dictionary = _index(_catalogs["classes"]).get("class_the_lingering_soul", {})
	if not lingering.is_empty():
		var options: Array = (lingering.get("skill_choices", {}) as Dictionary).get("options", [])
		var extra_skill := "skill_perception"
		for option in options:
			if not ["skill_arcana", "skill_history"].has(String(option)):
				extra_skill = String(option)
				break
		var profile := {
			"race_id": "race_human",
			"class_id": "class_the_lingering_soul",
			"subclass_id": null,
			"background_id": "background_sage",
			"ability_scores": {"STR": 10, "DEX": 12, "CON": 13, "INT": 14, "WIS": 15, "CHA": 8},
			"skills": ["skill_arcana", "skill_history", extra_skill],
			"proficiencies": [],
			"known_spells": [],
			"abilities": [],
			"equipment": {"weapon": null, "armor": null, "trinket": "item_scout_lantern"},
			"inventory": [],
		}
		var lingering_validation: Dictionary = _profile_model.validate(profile, _catalogs, 1, "lingering soul")
		_check(bool(lingering_validation.get("ok", false)), "homebrew reference profile: empty proficiencies allowed (%s)" % String(lingering_validation.get("error", "")))

# --- 6. Призыв: пул и достижимость ------------------------------------------

func _test_gacha_pool_and_reachability() -> void:
	var loader = GachaContentLoader.new()
	var content: Dictionary = loader.load_content()
	_check(not content.is_empty(), "gacha: content loads (%s)" % loader.last_error)
	if content.is_empty():
		return
	var heroes: Dictionary = content.get("heroes", {})
	for hero_id in FIXED_IDS:
		_check(heroes.has(hero_id), "gacha: preserved hero template %s" % hero_id)
	for hero_id in HOMEBREW_HERO_IDS:
		_check(heroes.has(hero_id), "gacha: homebrew hero template %s present" % hero_id)
		if heroes.has(hero_id):
			var hero: Dictionary = heroes[hero_id]
			var rpg: Dictionary = hero.get("rpg", {})
			_check(String(rpg.get("class_id", "")) in [
				"class_alchemist", "class_blood_hunter", "class_shaman",
				"class_warlord", "class_stargazer", "class_magus",
				"class_mystic", "class_jaeger", "class_runekeeper", "class_savant",
				"class_alternate_barbarian", "class_alternate_fighter",
				"class_alternate_monk", "class_alternate_rogue",
				"class_the_lingering_soul",
			], "gacha: %s homebrew class_id" % hero_id)
			_check(not (rpg.get("abilities", []) as Array).is_empty(), "gacha: %s has abilities" % hero_id)
			_check(not String(hero.get("name", "")).is_empty(), "gacha: %s name" % hero_id)
	var banners: Array = content.get("banners", [])
	_check(banners.size() >= 1, "gacha: banners loaded")
	if banners.is_empty():
		return
	var banner: Dictionary = {}
	for candidate in banners:
		if String((candidate as Dictionary).get("id", "")) == "banner_tower_call":
			banner = candidate
	_check(not banner.is_empty(), "gacha: banner_tower_call present")
	if banner.is_empty():
		return
	var pool: Array = banner.get("pool", [])
	var pool_by_id := {}
	for entry in pool:
		pool_by_id[String((entry as Dictionary).get("hero_id", ""))] = String((entry as Dictionary).get("rarity", ""))
	_check(pool.size() == 24, "gacha: pool has 24 heroes")
	for hero_id in FIXED_IDS:
		_check(pool_by_id.has(hero_id), "gacha: preserved pool hero %s" % hero_id)
	for hero_id in HOMEBREW_HERO_IDS:
		_check(pool_by_id.has(hero_id), "gacha: homebrew pool hero %s" % hero_id)
		if pool_by_id.has(hero_id) and heroes.has(hero_id):
			_check(pool_by_id[hero_id] == String((heroes[hero_id] as Dictionary).get("rarity", "")), "gacha: %s rarity matches template" % hero_id)
	var service = GachaService.new()
	var state: Dictionary = service.default_state()
	var seen := {}
	for batch_index in range(24):
		var roll: Dictionary = service.roll_batch(banner, state, 100, 20270101 + batch_index * 977)
		_check(bool(roll.get("ok", false)), "gacha: batch %d roll ok (%s)" % [batch_index, String(roll.get("error", ""))])
		if not bool(roll.get("ok", false)):
			break
		state = roll["state"]
		for result in roll.get("results", []):
			seen[String((result as Dictionary).get("hero_id", ""))] = true
	for hero_id in FIXED_IDS + HOMEBREW_HERO_IDS:
		_check(seen.has(hero_id), "gacha: hero %s is reachable via deterministic rolls (2400 pulls)" % hero_id)

# --- 7. Сохранение/загрузка -------------------------------------------------

func _test_save_load_roundtrip() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	for class_index in range(PLAYABLE_HOMEBREW.size()):
		var playable: Dictionary = PLAYABLE_HOMEBREW[class_index]
		var class_id := String(playable["class_id"])
		var generated := _generate_for_class(class_id, 55000 + class_index)
		_check(bool(generated.get("ok", false)), "%s: hero generated for save" % class_id)
		if not bool(generated.get("ok", false)):
			continue
		var hero: Dictionary = generated["hero"]
		var save_path := "%s_%d.json" % [TEST_SAVE_PATH, class_index]
		var manager = SaveManagerScript.new(save_path)
		var saved: bool = manager.save_game({
			"heroes": [hero],
			"reserve": [],
			"floor": 1,
			"gold": 100,
			"starter_seed": int(hero.get("generation_seed", 0)),
			"solo_start": true,
		})
		_check(saved, "%s: SaveManager accepts generated hero (%s)" % [class_id, manager.last_save_error])
		if not saved:
			continue
		var loader = SaveManagerScript.new(save_path)
		var loaded: Dictionary = loader.load_game()
		var loaded_heroes: Array = loaded.get("heroes", [])
		_check(loaded_heroes.size() == 1, "%s: one hero restored" % class_id)
		if loaded_heroes.size() == 1:
			var restored: Dictionary = loaded_heroes[0]
			_check(String(restored.get("id", "")) == String(hero.get("id", "")), "%s: restored id" % class_id)
			_check(String(restored.get("class", "")) == String(hero.get("class", "")), "%s: restored class" % class_id)
			_check(JSON.stringify(restored.get("rpg", {})) == JSON.stringify(hero.get("rpg", {})), "%s: restored rpg" % class_id)
			_check(JSON.stringify(restored.get("life", {})) == JSON.stringify(hero.get("life", {})), "%s: restored life" % class_id)
			var restored_validation: Dictionary = _generator.validate_hero(restored, _catalogs)
			_check(bool(restored_validation.get("ok", false)), "%s: restored hero valid (%s)" % [class_id, String(restored_validation.get("error", ""))])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	var content_loader = HeroContentLoader.new()
	var templates: Array = content_loader.load_hero_templates("res://data/gacha_heroes.json")
	_check(templates.size() == 19, "save: 19 gacha hero templates loaded (%s)" % content_loader.last_error)
	var by_id := {}
	for template in templates:
		by_id[String((template as Dictionary).get("id", ""))] = template
	for hero_id in HOMEBREW_HERO_IDS:
		_check(by_id.has(hero_id), "save: template %s loaded" % hero_id)
		if not by_id.has(hero_id):
			continue
		var template_hero: Dictionary = (by_id[hero_id] as Dictionary).duplicate(true)
		var manager = SaveManagerScript.new(TEST_SAVE_PATH)
		var saved: bool = manager.save_game({"heroes": [template_hero], "reserve": [], "floor": 6, "gold": 0})
		_check(saved, "save: template %s accepted by SaveManager (%s)" % [hero_id, manager.last_save_error])
		if saved:
			var loader = SaveManagerScript.new(TEST_SAVE_PATH)
			var loaded: Dictionary = loader.load_game()
			var heroes: Array = loaded.get("heroes", [])
			_check(heroes.size() == 1 and String((heroes[0] as Dictionary).get("id", "")) == hero_id, "save: template %s restored" % hero_id)
	_cleanup()
