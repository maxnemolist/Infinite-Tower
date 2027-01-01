extends SceneTree

const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")

const TEST_DIR := "user://rpg_catalog_tests"
const SOURCE_DIR := "res://data/rpg"
const CATALOGS := [
	"abilities", "skills", "races", "classes", "subclasses", "backgrounds",
	"class_abilities", "spells", "items", "monsters", "conditions", "feats", "progression",
]

var _passed := 0
var _failed := 0

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_run_tests()
	_cleanup()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR))
	print("\nRpgCatalogLoader tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_real_catalogs()
	_test_manifest_content()
	_test_cross_references_and_semantics()
	_test_no_runtime_dependency()
	_test_manifest_negative_cases()
	_test_catalog_negative_cases()
	_test_cross_catalog_negative_cases()
	_test_new_race_effect_fixtures()
	_test_positive_custom_fixtures()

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

func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_failed += 1
		printerr("FAIL: unable to write %s" % path)
		return false
	file.store_string(text)
	file.close()
	return true

func _read_text(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_failed += 1
		printerr("FAIL: unable to read %s" % path)
		return ""
	var text := file.get_as_text()
	file.close()
	return text

func _read_json(path: String) -> Dictionary:
	var json := JSON.new()
	var error := json.parse(_read_text(path))
	if error != OK or typeof(json.data) != TYPE_DICTIONARY:
		_failed += 1
		printerr("FAIL: unable to parse JSON %s" % path)
		return {}
	return json.data

func _sha256(text: String) -> String:
	var context := HashingContext.new()
	if context.start(HashingContext.HASH_SHA256) != OK:
		_failed += 1
		return ""
	if context.update(text.to_utf8_buffer()) != OK:
		_failed += 1
		return ""
	return context.finish().hex_encode()

func _prepare_real_fixture() -> void:
	_cleanup()
	for file_name in DirAccess.get_files_at(SOURCE_DIR):
		if not file_name.ends_with(".json"):
			continue
		var text := _read_text(SOURCE_DIR.path_join(file_name))
		_write_text(TEST_DIR.path_join(file_name), text)

func _update_manifest_entry(manifest: Dictionary, catalog: String, raw: String, override_count: int = -1) -> bool:
	for entry in manifest["catalogs"]:
		if String(entry["catalog"]) == catalog:
			entry["sha256"] = _sha256(raw)
			if override_count >= 0:
				entry["entry_count"] = override_count
			return true
	return false

func _expect_catalog_invalid(case_name: String, catalog: String, root: Dictionary, update_count: bool = false) -> void:
	var raw := JSON.stringify(root)
	if not _write_text(TEST_DIR.path_join(catalog + ".json"), raw):
		return
	var manifest := _read_json(TEST_DIR.path_join("manifest.json"))
	var override_count := -1
	if update_count:
		if catalog == "progression":
			override_count = (root["levels"] as Array).size()
		else:
			override_count = (root["entries"] as Array).size()
	if not _update_manifest_entry(manifest, catalog, raw, override_count):
		_failed += 1
		printerr("FAIL: manifest entry %s not found" % catalog)
		return
	_write_text(TEST_DIR.path_join("manifest.json"), JSON.stringify(manifest))
	var loader = RpgCatalogLoader.new()
	var data: Dictionary = loader.load_all(TEST_DIR)
	_check(data.is_empty(), "invalid %s (%s): rejected" % [catalog, case_name])
	_check(not loader.last_error.is_empty(), "invalid %s (%s): error reported" % [catalog, case_name])

func _fixture_catalog(case_name: String, catalog: String, mutator: Callable, update_count: bool = false) -> void:
	_prepare_real_fixture()
	var root := _read_json(TEST_DIR.path_join(catalog + ".json"))
	mutator.call(root)
	_expect_catalog_invalid(case_name, catalog, root, update_count)

func _fixture_catalog_valid(case_name: String, catalog: String, mutator: Callable) -> Dictionary:
	_prepare_real_fixture()
	var root := _read_json(TEST_DIR.path_join(catalog + ".json"))
	mutator.call(root)
	var raw := JSON.stringify(root)
	if not _write_text(TEST_DIR.path_join(catalog + ".json"), raw):
		return {}
	var manifest := _read_json(TEST_DIR.path_join("manifest.json"))
	var override_count := -1
	if catalog == "progression":
		override_count = (root["levels"] as Array).size()
	else:
		override_count = (root["entries"] as Array).size()
	if not _update_manifest_entry(manifest, catalog, raw, override_count):
		_failed += 1
		printerr("FAIL: manifest entry %s not found (valid fixture %s)" % [catalog, case_name])
		return {}
	_write_text(TEST_DIR.path_join("manifest.json"), JSON.stringify(manifest))
	var loader = RpgCatalogLoader.new()
	var data: Dictionary = loader.load_all(TEST_DIR)
	_check(not data.is_empty(), "valid %s (%s): loaded" % [catalog, case_name])
	_check(loader.last_error.is_empty(), "valid %s (%s): no error" % [catalog, case_name])
	if not loader.last_error.is_empty():
		printerr("  error: %s" % loader.last_error)
	return data

func _fixture_manifest_invalid(case_name: String, mutator: Callable) -> void:
	_prepare_real_fixture()
	var manifest := _read_json(TEST_DIR.path_join("manifest.json"))
	mutator.call(manifest)
	_write_text(TEST_DIR.path_join("manifest.json"), JSON.stringify(manifest))
	var loader = RpgCatalogLoader.new()
	var data: Dictionary = loader.load_all(TEST_DIR)
	_check(data.is_empty(), "invalid manifest (%s): rejected" % case_name)
	_check(not loader.last_error.is_empty(), "invalid manifest (%s): error reported" % case_name)

func _find_entry(entries: Array, entry_id: String) -> Dictionary:
	for entry in entries:
		if typeof(entry) == TYPE_DICTIONARY and String(entry.get("id", "")) == entry_id:
			return entry
	return {}

func _test_real_catalogs() -> void:
	var loader = RpgCatalogLoader.new()
	var data: Dictionary = loader.load_all()
	_check(loader.last_error.is_empty(), "real: no error")
	_check(not data.is_empty(), "real: loaded")
	if data.is_empty():
		return
	for catalog in CATALOGS:
		_check(data.has(catalog), "real: catalog %s present" % catalog)
	_check((data["abilities"] as Array).size() == 6, "real: 6 abilities")
	_check((data["skills"] as Array).size() == 18, "real: 18 skills")
	_check((data["races"] as Array).size() == 87, "real: 87 races")
	_check((data["classes"] as Array).size() == 36, "real: 36 classes (5 base + 16 dnd.su + 15 homebrew)")
	_check((data["subclasses"] as Array).size() == 241, "real: 241 subclasses (3 base + 118 dnd.su + 120 homebrew)")
	_check((data["backgrounds"] as Array).size() == 86, "real: 86 backgrounds")
	_check((data["class_abilities"] as Array).size() == 40, "real: 40 class abilities (10 base + 30 homebrew)")
	_check((data["spells"] as Array).size() == 528, "real: 528 spells")
	_check((data["items"] as Array).size() == 929, "real: 929 items")
	_check((data["monsters"] as Array).size() == 2675, "real: 2675 monsters")
	_check((data["conditions"] as Array).size() == 20, "real: 20 conditions")
	_check((data["feats"] as Array).size() == 105, "real: 105 feats")
	var progression: Dictionary = data["progression"]
	_check(int(progression.get("max_level", 0)) == 20, "real: progression max_level 20")
	_check((progression.get("levels", []) as Array).size() == 20, "real: 20 progression levels")

	var ability_ids := []
	for ability in data["abilities"]:
		ability_ids.append(String(ability["id"]))
		_check(typeof(ability["id"]) == TYPE_STRING and not String(ability["name"]).is_empty(), "ability: normalized fields")
	for required_id in ["STR", "DEX", "CON", "INT", "WIS", "CHA"]:
		_check(ability_ids.has(required_id), "ability %s present" % required_id)

	var skill_abilities := {}
	for skill in data["skills"]:
		skill_abilities[String(skill["id"])] = String(skill["ability_id"])
	_check(skill_abilities.get("skill_athletics", "") == "STR", "skill athletics -> STR")
	_check(skill_abilities.get("skill_perception", "") == "WIS", "skill perception -> WIS")
	_check(skill_abilities.get("skill_arcana", "") == "INT", "skill arcana -> INT")
	_check(skill_abilities.get("skill_persuasion", "") == "CHA", "skill persuasion -> CHA")
	_check(skill_abilities.get("skill_stealth", "") == "DEX", "skill stealth -> DEX")
	_check(skill_abilities.get("skill_survival", "") == "WIS", "skill survival -> WIS")
	_check(skill_abilities.get("skill_acrobatics", "") == "DEX", "skill acrobatics -> DEX")
	_check(skill_abilities.get("skill_sleight_of_hand", "") == "DEX", "skill sleight of hand -> DEX")
	_check(skill_abilities.get("skill_history", "") == "INT", "skill history -> INT")
	_check(skill_abilities.get("skill_investigation", "") == "INT", "skill investigation -> INT")
	_check(skill_abilities.get("skill_nature", "") == "INT", "skill nature -> INT")
	_check(skill_abilities.get("skill_religion", "") == "INT", "skill religion -> INT")
	_check(skill_abilities.get("skill_animal_handling", "") == "WIS", "skill animal handling -> WIS")
	_check(skill_abilities.get("skill_insight", "") == "WIS", "skill insight -> WIS")
	_check(skill_abilities.get("skill_medicine", "") == "WIS", "skill medicine -> WIS")
	_check(skill_abilities.get("skill_deception", "") == "CHA", "skill deception -> CHA")
	_check(skill_abilities.get("skill_intimidation", "") == "CHA", "skill intimidation -> CHA")
	_check(skill_abilities.get("skill_performance", "") == "CHA", "skill performance -> CHA")
	_check(skill_abilities.size() == 18, "skills: all 18 abilities mapped")

	var race_human := _find_entry(data["races"], "race_human")
	var race_elf := _find_entry(data["races"], "race_elf")
	var race_dwarf := _find_entry(data["races"], "race_dwarf")
	_check(not race_human.is_empty() and not race_elf.is_empty() and not race_dwarf.is_empty(), "races: expected ids")
	var race_halfling := _find_entry(data["races"], "race_halfling")
	var race_half_orc := _find_entry(data["races"], "race_half_orc")
	var race_gnome := _find_entry(data["races"], "race_gnome")
	var race_tiefling := _find_entry(data["races"], "race_tiefling")
	var race_aarakocra := _find_entry(data["races"], "race_aarakocra")
	var race_fairy := _find_entry(data["races"], "race_fairy")
	_check(not race_halfling.is_empty() and not race_half_orc.is_empty() and not race_gnome.is_empty(), "races: new small folk ids")
	_check(not race_tiefling.is_empty() and not race_aarakocra.is_empty() and not race_fairy.is_empty(), "races: new other ids")
	if not race_halfling.is_empty():
		_check(int(race_halfling["speed"]) == 25 and String(race_halfling["size"]) == "small", "race halfling: speed/size")
		_check(int((race_halfling["ability_bonuses"] as Dictionary).get("DEX", 0)) == 2, "race halfling: DEX +2")
	if not race_half_orc.is_empty():
		_check(int((race_half_orc["ability_bonuses"] as Dictionary).get("STR", 0)) == 2 and int((race_half_orc["ability_bonuses"] as Dictionary).get("CON", 0)) == 1, "race half-orc: STR +2 CON +1")
		_check(not race_half_orc.has("adaptation") and (race_half_orc["traits"] as Array).size() == 3, "race half-orc: three source traits")
	if not race_gnome.is_empty():
		_check(int((race_gnome["ability_bonuses"] as Dictionary).get("INT", 0)) == 2 and String(race_gnome["size"]) == "small", "race gnome: INT +2 small")
	if not race_tiefling.is_empty():
		_check(int((race_tiefling["ability_bonuses"] as Dictionary).get("CHA", 0)) == 2 and int((race_tiefling["ability_bonuses"] as Dictionary).get("INT", 0)) == 1, "race tiefling: CHA +2 INT +1")
		var tiefling_traits: Array = race_tiefling["traits"]
		var tiefling_fire := false
		var tiefling_cantrip := false
		for trait_entry in tiefling_traits:
			for effect in (trait_entry["effects"] as Array):
				if String(effect.get("type", "")) == "damage_resistance" and String(effect.get("value", "")) == "fire":
					tiefling_fire = true
				if String(effect.get("type", "")) == "cantrip" and String(effect.get("value", "")) == "thaumaturgy":
					tiefling_cantrip = true
		_check(tiefling_fire, "race tiefling: fire resistance trait")
		_check(tiefling_cantrip, "race tiefling: cantrip trait")
	if not race_aarakocra.is_empty():
		_check((race_aarakocra["ability_bonuses"] as Dictionary).is_empty(), "race aarakocra: empty source bonuses allowed")
		var aarakocra_flight := false
		for trait_entry in (race_aarakocra["traits"] as Array):
			for effect in (trait_entry["effects"] as Array):
				if String(effect.get("type", "")) == "flight" and int(effect.get("amount", 0)) == 50:
					aarakocra_flight = true
		_check(aarakocra_flight, "race aarakocra: flight 50")
	if not race_fairy.is_empty():
		_check((race_fairy["ability_bonuses"] as Dictionary).is_empty(), "race fairy: empty source bonuses allowed")
		_check(String(race_fairy["size"]) == "small" and int(race_fairy["speed"]) == 30, "race fairy: small speed 30")
		var fairy_flight := false
		var fairy_magic := false
		for trait_entry in (race_fairy["traits"] as Array):
			for effect in (trait_entry["effects"] as Array):
				if String(effect.get("type", "")) == "flight" and int(effect.get("amount", 0)) == 30:
					fairy_flight = true
				if String(effect.get("type", "")) == "save_advantage" and String(effect.get("value", "")) == "magic":
					fairy_magic = true
		_check(fairy_flight, "race fairy: flight 30")
		_check(fairy_magic, "race fairy: magic resistance")
	if not race_human.is_empty():
		_check(int(race_human["speed"]) == 30 and String(race_human["size"]) == "medium", "race human: speed/size")
		_check((race_human["ability_bonuses"] as Dictionary).size() == 6, "race human: six bonuses")
		_check((race_human["traits"] as Array).size() >= 1, "race human: traits")
	if not race_elf.is_empty():
		_check(int(race_elf["speed"]) == 30, "race elf: speed")
		_check(int((race_elf["ability_bonuses"] as Dictionary).get("DEX", 0)) == 2, "race elf: DEX +2")
		_check((race_elf["traits"] as Array).size() >= 1, "race elf: traits")
	if not race_dwarf.is_empty():
		_check(int(race_dwarf["speed"]) == 25, "race dwarf: speed")
		_check(int((race_dwarf["ability_bonuses"] as Dictionary).get("CON", 0)) == 2, "race dwarf: CON +2")
		_check((race_dwarf["traits"] as Array).size() >= 1, "race dwarf: traits")

	var classes := {}
	for class_entry in data["classes"]:
		classes[String(class_entry["id"])] = class_entry
	for required_class in ["class_warrior", "class_archer", "class_mage", "class_support", "class_guardian"]:
		_check(classes.has(required_class), "class %s present" % required_class)
	if classes.has("class_warrior"):
		_check(String(classes["class_warrior"]["hit_die"]) == "1d10", "class warrior: hit die")
		_check((classes["class_warrior"]["ability_ids"] as Array).size() >= 1, "class warrior: abilities")
	if classes.has("class_mage"):
		_check(String(classes["class_mage"]["hit_die"]) == "1d6", "class mage: hit die")
		_check(String(classes["class_mage"].get("spellcasting_ability", "")) == "INT", "class mage: INT casting")
		_check((classes["class_mage"]["spell_ids"] as Array).size() >= 1, "class mage: spells")
	if classes.has("class_support"):
		_check(String(classes["class_support"]["hit_die"]) == "1d8", "class support: hit die")
		_check(String(classes["class_support"].get("spellcasting_ability", "")) == "WIS", "class support: WIS casting")
		var support_spells: Array = classes["class_support"]["spell_ids"]
		_check(support_spells.size() == 7 and support_spells.has("spell_shield_of_faith") and support_spells.has("spell_guiding_bolt"), "class support: shield of faith and guiding bolt")
		_check(support_spells.has("spell_sacred_flame") and support_spells.has("spell_inflict_wounds") and support_spells.has("spell_blindness_deafness"), "class support: expanded spells")
	if classes.has("class_mage"):
		var mage_spells: Array = classes["class_mage"]["spell_ids"]
		_check(mage_spells.size() == 20 and mage_spells.has("spell_fireball") and mage_spells.has("spell_hold_person") and mage_spells.has("spell_magic_missile"), "class mage: expanded spell list")
	if classes.has("class_archer"):
		_check(String(classes["class_archer"]["hit_die"]) == "1d10", "class archer: hit die")
		_check(not classes["class_archer"].has("spellcasting_ability"), "class archer: no casting")
	if classes.has("class_guardian"):
		_check(String(classes["class_guardian"]["hit_die"]) == "1d10", "class guardian: hit die")
	# Homebrew-классы dnd.su (этап 39): 15 классов, 6 играбельных, таблицы
	# умений по уровням, источник и теги.
	var homebrew_classes := []
	var homebrew_subclasses := 0
	for class_entry in data["classes"]:
		var class_tags: Array = class_entry.get("tags", [])
		if class_tags.has("homebrew"):
			homebrew_classes.append(class_entry)
			_check(class_tags.has("dndsu"), "homebrew class %s: dndsu tag" % String(class_entry["id"]))
			_check((class_entry["feature_table"] as Array).size() == 20, "homebrew class %s: feature table 20 levels" % String(class_entry["id"]))
			_check(String(class_entry.get("source_url", "")).begins_with("https://dnd.su/homebrew/class/"), "homebrew class %s: source_url" % String(class_entry["id"]))
	for subclass_entry in data["subclasses"]:
		if (subclass_entry.get("tags", []) as Array).has("homebrew"):
			homebrew_subclasses += 1
			_check((subclass_entry.get("tags", []) as Array).has("dndsu"), "homebrew subclass %s: dndsu tag" % String(subclass_entry["id"]))
			_check(String(subclass_entry.get("source_url", "")).begins_with("https://dnd.su/homebrew/class/"), "homebrew subclass %s: source_url" % String(subclass_entry["id"]))
	_check(homebrew_classes.size() == 15, "homebrew: 15 classes")
	_check(homebrew_subclasses == 120, "homebrew: 120 subclasses")
	for playable_id in ["class_alchemist", "class_blood_hunter", "class_shaman", "class_warlord", "class_stargazer", "class_magus", "class_mystic", "class_jaeger", "class_runekeeper", "class_savant", "class_alternate_barbarian", "class_alternate_fighter", "class_alternate_monk", "class_alternate_rogue", "class_the_lingering_soul"]:
		_check(classes.has(playable_id), "homebrew playable class %s present" % playable_id)
		if classes.has(playable_id):
			_check((classes[playable_id]["ability_ids"] as Array).size() >= 1, "homebrew playable %s: abilities" % playable_id)
	if classes.has("class_shaman"):
		_check(String(classes["class_shaman"].get("spellcasting_ability", "")) == "WIS" and (classes["class_shaman"]["spell_ids"] as Array).size() >= 4, "homebrew shaman: WIS spells")
	if classes.has("class_magus"):
		_check(String(classes["class_magus"].get("spellcasting_ability", "")) == "INT" and (classes["class_magus"]["spell_ids"] as Array).size() >= 4, "homebrew magus: INT spells")
	if classes.has("class_the_lingering_soul"):
		_check((classes["class_the_lingering_soul"]["saving_throws"] as Array) == ["CON"], "homebrew lingering soul: one saving throw from source")
		_check((classes["class_the_lingering_soul"]["proficiencies"] as Array).is_empty(), "homebrew lingering soul: empty proficiencies from source")

	var abilities_by_id := {}
	for ability_entry in data["class_abilities"]:
		abilities_by_id[String(ability_entry["id"])] = ability_entry
		_check((ability_entry["effects"] as Array).size() >= 1, "class ability %s: effects" % String(ability_entry["id"]))
		_check(typeof(ability_entry["min_level"]) == TYPE_INT and int(ability_entry["min_level"]) >= 1, "class ability %s: min_level" % String(ability_entry["id"]))
	for required_ability in ["ability_second_wind", "ability_action_surge", "ability_favored_enemy", "ability_extra_attack", "ability_arcane_recovery", "ability_mending_prayer", "ability_lay_on_hands", "ability_improved_critical", "ability_hearth_ward", "ability_colossus_slayer"]:
		_check(abilities_by_id.has(required_ability), "class ability %s present" % required_ability)
	if abilities_by_id.has("ability_second_wind"):
		_check(int(abilities_by_id["ability_second_wind"]["min_level"]) == 1, "second wind: min_level 1")
	if abilities_by_id.has("ability_action_surge"):
		_check(int(abilities_by_id["ability_action_surge"]["min_level"]) == 2, "action surge: min_level 2")
	if abilities_by_id.has("ability_extra_attack"):
		_check(int(abilities_by_id["ability_extra_attack"]["min_level"]) == 5, "extra attack: min_level 5")
	for level_three_ability in ["ability_improved_critical", "ability_hearth_ward", "ability_colossus_slayer"]:
		if abilities_by_id.has(level_three_ability):
			_check(int(abilities_by_id[level_three_ability]["min_level"]) == 3, "%s: min_level 3" % level_three_ability)
	for adapted_ability in ["ability_second_wind", "ability_favored_enemy", "ability_mending_prayer", "ability_lay_on_hands", "ability_hearth_ward", "ability_colossus_slayer"]:
		if abilities_by_id.has(adapted_ability):
			_check(not String(abilities_by_id[adapted_ability].get("adaptation", "")).is_empty(), "class ability %s: adaptation note" % adapted_ability)
	for class_id in ["class_warrior", "class_archer", "class_mage", "class_support", "class_guardian"]:
		if classes.has(class_id):
			_check(not String(classes[class_id].get("adaptation", "")).is_empty(), "class %s: adaptation note" % class_id)
	for class_id in classes.keys():
		var tags: Array = classes[class_id].get("tags", [])
		if tags.has("dndsu"):
			_check((classes[class_id]["skill_choices"]["options"] as Array).size() >= 1, "imported class %s: skill options" % String(class_id))
			_check(tags.has("dndsu"), "imported class %s: dndsu tag" % String(class_id))
	var human_race := _find_entry(data["races"], "race_human")
	if not human_race.is_empty():
		_check(not String((human_race["traits"] as Array)[0].get("adaptation", "")).is_empty(), "race human: adaptation note")
	var frightened := _find_entry(data["conditions"], "condition_frightened")
	if not frightened.is_empty():
		_check(not String(frightened.get("adaptation", "")).is_empty(), "condition frightened: adaptation note")
		_check((frightened["effects"] as Array) == [{"type": "attack_disadvantage"}], "condition frightened: attack disadvantage effect")
		_check(int(frightened["duration_rounds"]) == 10, "condition frightened: 10 rounds")
	var helped := _find_entry(data["conditions"], "condition_helped")
	if not helped.is_empty():
		_check(not String(helped.get("adaptation", "")).is_empty(), "condition helped: adaptation note")
		_check((helped["effects"] as Array) == [{"type": "attack_advantage"}], "condition helped: attack advantage effect")
		_check(int(helped["duration_rounds"]) == 0, "condition helped: persists until consumed (duration 0)")
	var shielded := _find_entry(data["conditions"], "condition_shielded")
	if not shielded.is_empty():
		_check((shielded["effects"] as Array) == [{"type": "defense_bonus", "amount": 2}], "condition shielded: defense +2")
		_check(int(shielded["duration_rounds"]) == 10, "condition shielded: 10 rounds")

	for subclass in data["subclasses"]:
		_check(classes.has(String(subclass["class_id"])), "subclass %s: class exists" % String(subclass["id"]))
		var subclass_tags: Array = subclass.get("tags", [])
		if subclass_tags.has("dndsu"):
			_check(typeof(subclass["ability_ids"]) == TYPE_ARRAY and subclass_tags.has("dndsu"), "imported subclass %s: dndsu ability list" % String(subclass["id"]))
		else:
			_check((subclass["ability_ids"] as Array).size() >= 1, "subclass %s: ability" % String(subclass["id"]))
	for background in data["backgrounds"]:
		var background_skills: Array = background["skill_ids"]
		_check(background_skills.size() >= 1 and background_skills.size() <= 4, "background %s: 1..4 skills" % String(background["id"]))
		if (background.get("tags", []) as Array).has("dndsu"):
			pass
		else:
			_check(background_skills.size() == 2, "background %s: two skills" % String(background["id"]))
		_check(not String((background["feature"] as Dictionary).get("name", "")).is_empty(), "background %s: feature" % String(background["id"]))

	var spells := {}
	for spell in data["spells"]:
		spells[String(spell["id"])] = spell
	_check(spells.has("spell_ember_bolt") and spells.has("spell_warding_veil") and spells.has("spell_mending_light") and spells.has("spell_cinder_fan") and spells.has("spell_shield_of_faith") and spells.has("spell_guiding_bolt"), "spells: six expected ids")
	if spells.has("spell_shield_of_faith"):
		var shield_of_faith: Dictionary = spells["spell_shield_of_faith"]
		_check(int(shield_of_faith["level"]) == 1, "shield of faith: level 1")
		_check(String(shield_of_faith["casting_time"]) == "action" and bool(shield_of_faith["concentration"]), "shield of faith: action, concentration")
		_check(int(shield_of_faith["duration_rounds"]) == 10 and int(shield_of_faith["range_ft"]) == 60, "shield of faith: 10 rounds, 60 ft")
		_check((shield_of_faith["condition_ids"] as Array) == ["condition_shielded"], "shield of faith: shielded condition")
		_check(shield_of_faith["damage_dice"] == null and shield_of_faith["healing_dice"] == null, "shield of faith: no dice")
	if spells.has("spell_guiding_bolt"):
		var guiding_bolt: Dictionary = spells["spell_guiding_bolt"]
		_check(int(guiding_bolt["level"]) == 1, "guiding bolt: level 1")
		_check(String(guiding_bolt["damage_dice"]) == "4d6" and String(guiding_bolt["damage_type"]) == "radiant", "guiding bolt: 4d6 radiant")
		_check(bool(guiding_bolt["requires_attack_roll"]), "guiding bolt: requires attack roll")
		_check((guiding_bolt["condition_ids"] as Array) == ["condition_helped"], "guiding bolt: helped condition")
		_check(int(guiding_bolt["range_ft"]) == 120, "guiding bolt: 120 ft")
	if spells.has("spell_ember_bolt"):
		_check(String(spells["spell_ember_bolt"]["damage_dice"]) == "1d10", "ember bolt: 1d10")
		_check(bool(spells["spell_ember_bolt"]["requires_attack_roll"]), "ember bolt: attack roll")
	if spells.has("spell_warding_veil"):
		_check(int((spells["spell_warding_veil"]["effects"] as Array)[0]["amount"]) == 5, "warding veil: +5 defense")
	if spells.has("spell_mending_light"):
		_check(String(spells["spell_mending_light"]["healing_dice"]) == "1d8", "mending light: 1d8 heal")
	if spells.has("spell_cinder_fan"):
		_check(int(spells["spell_cinder_fan"]["area_radius_ft"]) == 15, "cinder fan: 15 ft area")
		_check(String(spells["spell_cinder_fan"]["saving_throw"]) == "DEX", "cinder fan: DEX save")

	var item_types := {}
	for item in data["items"]:
		item_types[String(item["item_type"])] = true
	for item_type in ["weapon", "armor", "shield", "potion", "adventuring_gear"]:
		_check(item_types.has(item_type), "items: type %s present" % item_type)
	for item in data["items"]:
		if String(item["item_type"]) == "weapon":
			_check(not String(item.get("damage_dice", "")).is_empty(), "weapon %s: damage dice" % String(item["id"]))
		elif String(item["item_type"]) == "armor":
			_check(int(item.get("base_ac", 0)) >= 10, "armor %s: base_ac" % String(item["id"]))
		elif String(item["item_type"]) == "shield":
			_check(int(item.get("defense_bonus", 0)) == 2, "shield %s: defense bonus" % String(item["id"]))
		elif String(item["item_type"]) == "potion":
			var potion_id := String(item["id"])
			if potion_id == "item_restoration_draught" or potion_id == "item_potion_of_healing":
				_check(String(item.get("heal_dice", "")) == "2d4+2", "potion %s: heal dice" % potion_id)
			elif item.has("heal_dice"):
				_check(not String(item["heal_dice"]).is_empty(), "potion %s: heal dice valid" % potion_id)

	var monsters := {}
	for monster in data["monsters"]:
		monsters[String(monster["id"])] = monster
	for required_monster in ["monster_cave_beast", "monster_shadow_hunter", "monster_ruin_guardian"]:
		_check(monsters.has(required_monster), "monster %s present" % required_monster)
	if monsters.has("monster_cave_beast"):
		_check(int(monsters["monster_cave_beast"]["hit_points"]) == 34, "cave beast: HP 34")
		_check((monsters["monster_cave_beast"]["attacks"] as Array).size() == 2, "cave beast: two attacks")
	if monsters.has("monster_shadow_hunter"):
		_check(int(monsters["monster_shadow_hunter"]["armor_class"]) == 12, "shadow hunter: AC 12")
	if monsters.has("monster_ruin_guardian"):
		_check(int(monsters["monster_ruin_guardian"]["hit_points"]) == 59, "ruin guardian: HP 59")

	var condition_ids := []
	for condition in data["conditions"]:
		condition_ids.append(String(condition["id"]))
		_check((condition["effects"] as Array).size() >= 1, "condition %s: effects" % String(condition["id"]))
	for required_condition in ["condition_slowed", "condition_shielded", "condition_frightened", "condition_helped"]:
		_check(condition_ids.has(required_condition), "condition %s present" % required_condition)

	var levels: Array = progression["levels"]
	if levels.size() == 20:
		var expected_xp := [0, 300, 900, 2700, 6500, 14000, 23000, 34000, 48000, 64000, 85000, 100000, 120000, 140000, 165000, 195000, 225000, 265000, 305000, 355000]
		var expected_pb := [2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 6, 6, 6, 6]
		var asi_indexes := [3, 7, 11, 15, 18]
		for index in range(20):
			var level: Dictionary = levels[index]
			_check(typeof(level["xp_required"]) == TYPE_INT, "progression %d: xp is int" % (index + 1))
			_check(int(level["level"]) == index + 1, "progression %d: level" % (index + 1))
			_check(int(level["xp_required"]) == int(expected_xp[index]), "progression %d: xp" % (index + 1))
			_check(int(level["proficiency_bonus"]) == int(expected_pb[index]), "progression %d: PB" % (index + 1))
			_check(bool(level["ability_score_improvement"]) == asi_indexes.has(index), "progression %d: ASI flag" % (index + 1))
			var slots: Dictionary = level["spell_slots"]
			_check(slots.has("class_mage") and slots.has("class_support"), "progression %d: caster slots" % (index + 1))
		_check((levels[0]["spell_slots"]["class_mage"] as Dictionary).get("1", 0) == 2, "progression 1: mage slots 2")
		_check((levels[4]["spell_slots"]["class_mage"] as Dictionary).get("3", 0) == 2, "progression 5: mage level-3 slots 2")
		_check((levels[4]["spell_slots"]["class_support"] as Dictionary).get("2", 0) == 3, "progression 5: support level-2 slots 3")
		_check(int(levels[19]["xp_required"]) == 355000 and int(levels[19]["proficiency_bonus"]) == 6 and not bool(levels[19]["ability_score_improvement"]), "progression 20: xp 355000, PB 6, no ASI")
		_check(bool(levels[18]["ability_score_improvement"]), "progression 19: ASI flag")
		var mage20: Dictionary = levels[19]["spell_slots"]["class_mage"]
		_check(int(mage20.get("1", 0)) == 4 and int(mage20.get("9", 0)) == 1 and mage20.size() == 9, "progression 20: mage slots 1..9 (4/…/1)")
		_check(not bool(levels[5]["ability_score_improvement"]) and not bool(levels[6]["ability_score_improvement"]) and not bool(levels[19]["ability_score_improvement"]), "progression 6/7/20 no ASI")
		_check(bool(levels[7]["ability_score_improvement"]) and bool(levels[11]["ability_score_improvement"]) and bool(levels[15]["ability_score_improvement"]) and bool(levels[18]["ability_score_improvement"]), "progression ASI at 8/12/16/19")
		# Полная таблица ячеек 20 уровней для обоих полных кастеров (уровни ячеек 1–9).
		var full_slots: Array = [{"1": 2}, {"1": 3}, {"1": 4, "2": 2}, {"1": 4, "2": 3}, {"1": 4, "2": 3, "3": 2}, {"1": 4, "2": 3, "3": 3}, {"1": 4, "2": 3, "3": 3, "4": 1}, {"1": 4, "2": 3, "3": 3, "4": 2}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 1}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 2}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 2, "6": 1}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 2, "6": 1}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 2, "6": 1, "7": 1}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 2, "6": 1, "7": 1}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 2, "6": 1, "7": 1, "8": 1}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 2, "6": 1, "7": 1, "8": 1}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 2, "6": 1, "7": 1, "8": 1, "9": 1}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 3, "6": 1, "7": 1, "8": 1, "9": 1}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 3, "6": 2, "7": 1, "8": 1, "9": 1}, {"1": 4, "2": 3, "3": 3, "4": 3, "5": 3, "6": 2, "7": 2, "8": 1, "9": 1}]
		for index in range(20):
			var level_slots: Dictionary = levels[index]["spell_slots"]
			_check(level_slots["class_mage"] == full_slots[index], "progression %d: mage full slot vector" % (index + 1))
			_check(level_slots["class_support"] == full_slots[index], "progression %d: support full slot vector" % (index + 1))

func _test_manifest_content() -> void:
	var loader = RpgCatalogLoader.new()
	var data: Dictionary = loader.load_all()
	if data.is_empty():
		_check(false, "manifest: data unavailable")
		return
	var manifest: Dictionary = data["manifest"]
	_check(int(manifest["schema_version"]) == 1, "manifest: schema_version 1")
	_check(not String(manifest["content_version"]).is_empty(), "manifest: content_version present")
	_check(String(manifest["generated_by"]).begins_with("tools/dndsu_import.py"), "manifest: generated_by")
	var sources: Array = manifest["sources"]
	_check(sources.size() == 4, "manifest: four sources (DND_Master_AI, RealmAI, dnd.su, dnd.su homebrew)")
	_check(String(sources[0]["name"]) == "DND_Master_AI", "manifest: source DND_Master_AI")
	_check(String(sources[0]["repository"]).begins_with("https://"), "manifest: DND_Master_AI repository URL")
	_check(not String(sources[0]["rights"]).is_empty(), "manifest: DND_Master_AI rights note")
	_check(String(sources[0]["commit"]).length() == 40, "manifest: DND_Master_AI commit pinned")
	var file_hashes: Dictionary = sources[0].get("file_sha256", {})
	_check(file_hashes.size() == 11, "manifest: source file hashes present")
	_check(file_hashes.has("engine/character/features.py"), "manifest: source features.py hash present")
	_check(file_hashes.has("engine/character/classes.py"), "manifest: source classes.py hash present")
	_check(file_hashes.has("app/character_builder.py"), "manifest: source character_builder.py hash present")
	var all_hashes_valid := true
	for path_key in file_hashes.keys():
		if String(file_hashes[path_key]).length() != 64:
			all_hashes_valid = false
	_check(all_hashes_valid, "manifest: source file hashes are sha256")
	_check(String(sources[1]["name"]) == "RealmAI Engine", "manifest: source RealmAI Engine")
	_check(String(sources[1]["license"]) == "MIT", "manifest: RealmAI MIT attribution")
	_check(String(sources[2]["name"]) == "dnd.su", "manifest: source dnd.su")
	_check(String(sources[2]["repository"]) == "https://dnd.su", "manifest: dnd.su repository")
	_check(not String(sources[2]["rights"]).is_empty(), "manifest: dnd.su rights note")
	_check(String(sources[2]["commit"]).begins_with("snapshot-"), "manifest: dnd.su snapshot pin")
	_check(String(sources[3]["name"]) == "dnd.su homebrew", "manifest: source dnd.su homebrew")
	_check(String(sources[3]["repository"]) == "https://dnd.su/homebrew/class/", "manifest: dnd.su homebrew repository")
	_check(not String(sources[3]["rights"]).is_empty(), "manifest: dnd.su homebrew rights note")
	_check(String(sources[3]["commit"]).begins_with("snapshot-"), "manifest: dnd.su homebrew snapshot pin")
	_check((manifest["catalogs"] as Array).size() == CATALOGS.size(), "manifest: all catalog files listed")
	var listed := {}
	for entry in manifest["catalogs"]:
		listed[String(entry["catalog"])] = entry
		_check(not String(entry["file"]).contains("/") and not String(entry["file"]).contains("\\"), "manifest: relative file name")
		_check(String(entry["sha256"]).length() == 64, "manifest: sha256 length")
	for catalog in CATALOGS:
		_check(listed.has(catalog), "manifest: catalog %s listed" % catalog)

func _test_cross_references_and_semantics() -> void:
	var loader = RpgCatalogLoader.new()
	var data: Dictionary = loader.load_all()
	if data.is_empty():
		_check(false, "semantics: data unavailable")
		return
	var skill_ids := {}
	for skill in data["skills"]:
		skill_ids[String(skill["id"])] = true
	var ability_ids := {}
	for ability in data["class_abilities"]:
		ability_ids[String(ability["id"])] = true
	var spell_ids := {}
	for spell in data["spells"]:
		spell_ids[String(spell["id"])] = true
	for class_entry in data["classes"]:
		var choices: Dictionary = class_entry["skill_choices"]
		_check(int(choices["choose"]) >= 1 and int(choices["choose"]) <= (choices["options"] as Array).size(), "semantics: %s skill choice bounds" % String(class_entry["id"]))
		for option in choices["options"]:
			_check(skill_ids.has(String(option)), "semantics: %s option %s exists" % [String(class_entry["id"]), String(option)])
		for ability_id in class_entry["ability_ids"]:
			_check(ability_ids.has(String(ability_id)), "semantics: %s ability %s exists" % [String(class_entry["id"]), String(ability_id)])
		for spell_id in class_entry["spell_ids"]:
			_check(spell_ids.has(String(spell_id)), "semantics: %s spell %s exists" % [String(class_entry["id"]), String(spell_id)])
	for background in data["backgrounds"]:
		for skill_id in background["skill_ids"]:
			_check(skill_ids.has(String(skill_id)), "semantics: background %s skill %s exists" % [String(background["id"]), String(skill_id)])
	var subclass_ids := []
	for subclass in data["subclasses"]:
		subclass_ids.append(String(subclass["id"]))
		for ability_id in subclass["ability_ids"]:
			_check(ability_ids.has(String(ability_id)), "semantics: subclass %s ability %s exists" % [String(subclass["id"]), String(ability_id)])
	_check(subclass_ids.size() == 241, "semantics: 241 subclasses")
	_check((data["feats"] as Array).size() == 105, "semantics: 105 feats")
	for feat in data["feats"]:
		_check(String(feat["id"]).begins_with("feat_"), "semantics: feat %s id prefix" % String(feat["id"]))
		_check(not String(feat["name"]).is_empty() and not String(feat["description"]).is_empty(), "semantics: feat %s name/description" % String(feat["id"]))
	for race in data["races"]:
		for trait_data in race["traits"]:
			for effect in trait_data["effects"]:
				if String(effect["type"]) == "skill_proficiency":
					_check(skill_ids.has(String(effect["value"])), "semantics: race effect skill %s exists" % String(effect["value"]))

func _test_no_runtime_dependency() -> void:
	var loader_script := _read_text("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
	_check(not loader_script.contains("DND_Master_AI_github2"), "dependency: loader has no local source path")
	_check(not loader_script.contains("D:/project") and not loader_script.contains("D:\\project"), "dependency: loader has no absolute source path")
	_check(loader_script.contains("res://data/rpg"), "dependency: loader defaults to res:// data")
	var manifest_text := _read_text(SOURCE_DIR.path_join("manifest.json"))
	_check(not manifest_text.contains("D:/project") and not manifest_text.contains("D:\\project"), "dependency: manifest has no local absolute path")
	var converter_text := _read_text("res://tools/dnd_convert.py")
	_check(not converter_text.contains("DND_Master_AI_github2"), "dependency: converter has no local source path")
	_check(not converter_text.contains("D:/project") and not converter_text.contains("D:\\project"), "dependency: converter has no absolute source path")
	var slice_doc := _read_text("res://docs/RPG_CONTENT_SLICE.md")
	_check(not slice_doc.contains("D:/project") and not slice_doc.contains("D:\\project"), "dependency: slice doc has no absolute source path")
	var data := RpgCatalogLoader.new().load_all()
	_check(not data.is_empty(), "dependency: catalogs load from res:// only")

func _test_manifest_negative_cases() -> void:
	_prepare_real_fixture()
	var remove_error := DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR.path_join("manifest.json")))
	_check(remove_error == OK, "fixture: manifest removed")
	var missing_manifest_loader = RpgCatalogLoader.new()
	_check(missing_manifest_loader.load_all(TEST_DIR).is_empty(), "invalid manifest (missing manifest): rejected")
	_check(not missing_manifest_loader.last_error.is_empty(), "invalid manifest (missing manifest): error reported")

	_prepare_real_fixture()
	_write_text(TEST_DIR.path_join("manifest.json"), "{not json")
	var bad_json_loader = RpgCatalogLoader.new()
	_check(bad_json_loader.load_all(TEST_DIR).is_empty(), "invalid manifest (bad json): rejected")
	_check(not bad_json_loader.last_error.is_empty(), "invalid manifest (bad json): error reported")

	_fixture_manifest_invalid("schema wrong", func(manifest: Dictionary) -> void:
		manifest["schema_version"] = 2
	)
	_fixture_manifest_invalid("unknown field", func(manifest: Dictionary) -> void:
		manifest["extra"] = true
	)
	_fixture_manifest_invalid("content_version empty", func(manifest: Dictionary) -> void:
		manifest["content_version"] = " "
	)
	_fixture_manifest_invalid("sources empty", func(manifest: Dictionary) -> void:
		manifest["sources"] = []
	)
	_fixture_manifest_invalid("source missing repository", func(manifest: Dictionary) -> void:
		(manifest["sources"] as Array)[0].erase("repository")
	)
	_fixture_manifest_invalid("source empty rights", func(manifest: Dictionary) -> void:
		(manifest["sources"] as Array)[0]["rights"] = ""
	)
	_fixture_manifest_invalid("source unknown field", func(manifest: Dictionary) -> void:
		(manifest["sources"] as Array)[0]["url"] = "x"
	)
	_fixture_manifest_invalid("source missing MIT attribution", func(manifest: Dictionary) -> void:
		(manifest["sources"] as Array)[1].erase("license")
	)
	_fixture_manifest_invalid("source missing owner source", func(manifest: Dictionary) -> void:
		(manifest["sources"] as Array)[0]["name"] = "Other"
	)
	_fixture_manifest_invalid("source file_sha256 empty", func(manifest: Dictionary) -> void:
		(manifest["sources"] as Array)[0]["file_sha256"] = {}
	)
	_fixture_manifest_invalid("source file_sha256 malformed hash", func(manifest: Dictionary) -> void:
		(manifest["sources"] as Array)[0]["file_sha256"]["engine/spells.py"] = "abc"
	)
	_fixture_manifest_invalid("source file_sha256 not object", func(manifest: Dictionary) -> void:
		(manifest["sources"] as Array)[0]["file_sha256"] = []
	)
	_fixture_manifest_invalid("catalog missing", func(manifest: Dictionary) -> void:
		(manifest["catalogs"] as Array).pop_back()
	)
	_fixture_manifest_invalid("catalog duplicate", func(manifest: Dictionary) -> void:
		var catalogs: Array = manifest["catalogs"]
		catalogs[1] = catalogs[0].duplicate(true)
	)
	_fixture_manifest_invalid("catalog file mismatch", func(manifest: Dictionary) -> void:
		(manifest["catalogs"] as Array)[0]["file"] = "other.json"
	)
	_fixture_manifest_invalid("catalog path traversal", func(manifest: Dictionary) -> void:
		(manifest["catalogs"] as Array)[0]["file"] = "../abilities.json"
	)
	_fixture_manifest_invalid("catalog sha malformed", func(manifest: Dictionary) -> void:
		(manifest["catalogs"] as Array)[0]["sha256"] = "abc"
	)
	_fixture_manifest_invalid("catalog entry_count mismatch", func(manifest: Dictionary) -> void:
		(manifest["catalogs"] as Array)[0]["entry_count"] = 7
	)
	_fixture_manifest_invalid("catalog schema wrong", func(manifest: Dictionary) -> void:
		(manifest["catalogs"] as Array)[0]["schema_version"] = 2
	)

	_prepare_real_fixture()
	var abilities_path := TEST_DIR.path_join("abilities.json")
	_write_text(abilities_path, _read_text(abilities_path) + "\n")
	var tampered_loader = RpgCatalogLoader.new()
	_check(tampered_loader.load_all(TEST_DIR).is_empty(), "invalid manifest (tampered file hash): rejected")
	_check(not tampered_loader.last_error.is_empty(), "invalid manifest (tampered file hash): error reported")

	_prepare_real_fixture()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR.path_join("races.json")))
	var missing_catalog_loader = RpgCatalogLoader.new()
	_check(missing_catalog_loader.load_all(TEST_DIR).is_empty(), "invalid manifest (missing catalog file): rejected")
	_check(not missing_catalog_loader.last_error.is_empty(), "invalid manifest (missing catalog file): error reported")

	_prepare_real_fixture()
	var raw_array := "[]"
	_write_text(TEST_DIR.path_join("races.json"), raw_array)
	var manifest_parse := _read_json(TEST_DIR.path_join("manifest.json"))
	_update_manifest_entry(manifest_parse, "races", raw_array)
	_write_text(TEST_DIR.path_join("manifest.json"), JSON.stringify(manifest_parse))
	var bad_root_loader = RpgCatalogLoader.new()
	_check(bad_root_loader.load_all(TEST_DIR).is_empty(), "invalid catalog (root not object): rejected")
	_check(bad_root_loader.last_error.contains("объект"), "invalid catalog (root not object): object error")

	_prepare_real_fixture()
	var raw_bad_json := "{bad"
	_write_text(TEST_DIR.path_join("races.json"), raw_bad_json)
	var manifest_bad_json := _read_json(TEST_DIR.path_join("manifest.json"))
	_update_manifest_entry(manifest_bad_json, "races", raw_bad_json)
	_write_text(TEST_DIR.path_join("manifest.json"), JSON.stringify(manifest_bad_json))
	var bad_json_catalog_loader = RpgCatalogLoader.new()
	_check(bad_json_catalog_loader.load_all(TEST_DIR).is_empty(), "invalid catalog (bad json): rejected")
	_check(bad_json_catalog_loader.last_error.contains("JSON"), "invalid catalog (bad json): JSON error")

	_prepare_real_fixture()
	var raw_x := _read_text(TEST_DIR.path_join("races.json"))
	var root_x := _read_json(TEST_DIR.path_join("races.json"))
	root_x["schema_version"] = 2
	var raw_schema := JSON.stringify(root_x)
	_write_text(TEST_DIR.path_join("races.json"), raw_schema)
	var manifest_x := _read_json(TEST_DIR.path_join("manifest.json"))
	_update_manifest_entry(manifest_x, "races", raw_schema)
	_write_text(TEST_DIR.path_join("manifest.json"), JSON.stringify(manifest_x))
	var schema_loader = RpgCatalogLoader.new()
	_check(schema_loader.load_all(TEST_DIR).is_empty(), "invalid catalog (root schema_version 2): rejected")
	_check(not schema_loader.last_error.is_empty(), "invalid catalog (root schema_version 2): error reported")
	_check(not raw_x.is_empty(), "fixture: races raw readable")

func _test_catalog_negative_cases() -> void:
	_fixture_catalog("five abilities", "abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array).pop_back()
	, true)
	_fixture_catalog("duplicate ability id", "abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[1]["id"] = "STR"
	)
	_fixture_catalog("unknown field", "abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["extra"] = 1
	)
	_fixture_catalog("empty name", "abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["name"] = " "
	)
	_fixture_catalog("unknown ability id", "abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["id"] = "LUCK"
	)
	_fixture_catalog("abilities wrong catalog field", "abilities", func(root: Dictionary) -> void:
		root["catalog"] = "skills"
	)
	_fixture_catalog("entries empty", "abilities", func(root: Dictionary) -> void:
		root["entries"] = []
	, true)
	_fixture_catalog("skills list empty", "skills", func(root: Dictionary) -> void:
		root["entries"] = []
	, true)

	_fixture_catalog("broken ability reference", "skills", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_id"] = "LUCK"
	)
	_fixture_catalog("id without prefix", "skills", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["id"] = "athletics"
	)
	_fixture_catalog("duplicate skill id", "skills", func(root: Dictionary) -> void:
		(root["entries"] as Array)[1]["id"] = "skill_athletics"
	)
	_fixture_catalog("skill empty description", "skills", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["description"] = ""
	)
	_fixture_catalog("skill tags not array", "skills", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["tags"] = "x"
	)
	_fixture_catalog("skill tags duplicate", "skills", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["tags"] = ["a", "a"]
	)

	_fixture_catalog("race bad size", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["size"] = "gigantic"
	)
	_fixture_catalog("race bad speed", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["speed"] = 0
	)
	_fixture_catalog("race bonus fractional", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_bonuses"] = {"STR": 1.5}
	)
	_fixture_catalog("race bonus unknown ability", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_bonuses"]["LUCK"] = 1
	)
	_fixture_catalog("race bonus out of range", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_bonuses"]["STR"] = 9
	)
	_fixture_catalog("race traits empty", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["traits"] = []
	)
	_fixture_catalog("race duplicate trait id", "races", func(root: Dictionary) -> void:
		var traits: Array = (root["entries"] as Array)[0]["traits"]
		traits.append(traits[0].duplicate(true))
	)
	_fixture_catalog("race trait id without prefix", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["traits"][0]["id"] = "versatility"
	)
	_fixture_catalog("race unknown effect type", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["traits"][0]["effects"] = [{"type": "teleport"}]
	)
	_fixture_catalog("race broken effect skill ref", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[1]["traits"][1]["effects"] = [{"type": "skill_proficiency", "value": "skill_missing"}]
	)
	_fixture_catalog("race effect with unknown field", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["traits"][0]["effects"] = [{"type": "skill_choice", "value": "any", "amount": 1, "extra": 1}]
	)
	_fixture_catalog("race effect amount out of range", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["traits"][0]["effects"] = [{"type": "skill_choice", "value": "any", "amount": 0}]
	)
	_fixture_catalog("race languages empty", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["languages"] = []
	)

	_fixture_catalog("condition effects empty", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = []
	)
	_fixture_catalog("condition stackable not bool", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["stackable"] = "no"
	)
	_fixture_catalog("condition duration negative", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["duration_rounds"] = -1
	)
	_fixture_catalog("condition attack advantage with amount", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[3]["effects"] = [{"type": "attack_advantage", "amount": 1}]
	)
	_fixture_catalog("condition attack disadvantage not boolean field", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[2]["effects"] = [{"type": "attack_disadvantage", "value": "yes"}]
	)
	_fixture_catalog("condition unknown effect type", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "frighten_aura"}]
	)
	_fixture_catalog("spell condition-only effect rejected", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "attack_advantage"}]
	)
	_fixture_catalog("race condition-only effect rejected", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["traits"][0]["effects"] = [{"type": "attack_disadvantage"}]
	)

	_fixture_catalog("spell unknown school", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["school"] = "chronomancy"
	)
	_fixture_catalog("spell damage without type", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["damage_type"] = null
	)
	_fixture_catalog("spell bad saving throw", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["saving_throw"] = "LUCK"
	)
	_fixture_catalog("spell unknown condition ref", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["condition_ids"] = ["condition_missing"]
	)
	_fixture_catalog("spell negative level", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["level"] = -1
	)
	_fixture_catalog("spell bad component", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["components"] = ["X"]
	)
	_fixture_catalog("spell bad damage dice", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["damage_dice"] = "1d"
	)
	_fixture_catalog("spell no mechanics", "spells", func(root: Dictionary) -> void:
		var spell: Dictionary = (root["entries"] as Array)[0]
		spell["damage_dice"] = null
		spell["damage_type"] = null
		spell["healing_dice"] = null
		spell["condition_ids"] = []
		spell["effects"] = []
	)
	_fixture_catalog("spell utility with mechanics rejected", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["tags"] = ["utility"]
	)
	_fixture_catalog("spell concentration not bool", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["concentration"] = 1
	)
	_fixture_catalog("spell bad casting time", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["casting_time"] = "minute"
	)

	_fixture_catalog("ability unknown activation", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["activation"] = "dance"
	)
	_fixture_catalog("ability uses negative", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["uses_per_rest"] = -1
	)
	_fixture_catalog("ability effects empty", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = []
	)
	_fixture_catalog("ability critical range out of bounds", "class_abilities", func(root: Dictionary) -> void:
		var abilities: Array = root["entries"]
		for entry in abilities:
			if String(entry["id"]) == "ability_improved_critical":
				entry["effects"] = [{"type": "critical_range", "amount": 25}]
	)
	_fixture_catalog("ability unknown spell grant", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "spell_grant", "value": "spell_missing"}]
	)
	_fixture_catalog("ability bad dice heal", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "heal", "value": "heal"}]
	)
	_fixture_catalog("ability note empty", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"][0]["note"] = " "
	)

	_fixture_catalog("item unknown type", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["item_type"] = "artifact"
	)
	_fixture_catalog("weapon missing damage", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0].erase("damage_dice")
	)
	_fixture_catalog("weapon bad category", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["weapon_category"] = "exotic_melee"
	)
	_fixture_catalog("weapon bad property", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["properties"] = ["explosive"]
	)
	_fixture_catalog("weapon negative range", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["range_ft"] = -5
	)
	_fixture_catalog("armor bad base ac", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[2]["base_ac"] = 0
	)
	_fixture_catalog("armor bad dex cap", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[2]["dex_cap"] = 9
	)
	_fixture_catalog("shield zero defense bonus", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[5]["defense_bonus"] = 0
	)
	_fixture_catalog("potion bad heal dice", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[3]["heal_dice"] = "2d"
	)
	_fixture_catalog("gear with weapon field", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[4]["damage_dice"] = "1d4"
	)
	_fixture_catalog("item negative weight", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["weight"] = -1.0
	)
	_fixture_catalog("item bad rarity", "items", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["rarity"] = "mythic"
	)

	_fixture_catalog("class bad hit die", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["hit_die"] = "2d6"
	)
	_fixture_catalog("class one saving throw", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["saving_throws"] = ["STR"]
	)
	_fixture_catalog("class duplicate saving throw", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["saving_throws"] = ["STR", "STR"]
	)
	_fixture_catalog("class unknown saving throw", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["saving_throws"] = ["STR", "LUCK"]
	)
	_fixture_catalog("class skill choose too high", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["skill_choices"]["options"] = ["skill_athletics", "skill_perception"]
		(root["entries"] as Array)[0]["skill_choices"]["choose"] = 3
	)
	_fixture_catalog("class unknown skill option", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["skill_choices"]["options"] = ["skill_missing"]
	)
	_fixture_catalog("class abilities not array", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_ids"] = "ability_second_wind"
	)
	_fixture_catalog("base class empty abilities", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_ids"] = []
	)
	_fixture_catalog("class unknown ability", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_ids"] = ["ability_missing"]
	)
	_fixture_catalog("class duplicate ability", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_ids"] = ["ability_second_wind", "ability_second_wind"]
	)
	_fixture_catalog("class unknown spell", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[2]["spell_ids"] = ["spell_missing"]
	)
	_fixture_catalog("class bad casting ability", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[2]["spellcasting_ability"] = "LUCK"
	)
	_fixture_catalog("class empty proficiencies", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["proficiencies"] = []
	)
	_fixture_catalog("class id without prefix", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["id"] = "warrior"
	)
	_fixture_catalog("homebrew class three saving throws", "classes", func(root: Dictionary) -> void:
		for entry in (root["entries"] as Array):
			if String((entry as Dictionary).get("id", "")) == "class_alchemist":
				(entry as Dictionary)["saving_throws"] = ["STR", "DEX", "CON"]
	)
	_fixture_catalog("homebrew class bad feature table level", "classes", func(root: Dictionary) -> void:
		for entry in (root["entries"] as Array):
			if String((entry as Dictionary).get("id", "")) == "class_alchemist":
				((entry as Dictionary)["feature_table"] as Array)[0]["level"] = 0
	)
	_fixture_catalog("homebrew class duplicate feature level", "classes", func(root: Dictionary) -> void:
		for entry in (root["entries"] as Array):
			if String((entry as Dictionary).get("id", "")) == "class_alchemist":
				((entry as Dictionary)["feature_table"] as Array)[1]["level"] = 1
	)
	_fixture_catalog("homebrew class feature table unordered", "classes", func(root: Dictionary) -> void:
		for entry in (root["entries"] as Array):
			if String((entry as Dictionary).get("id", "")) == "class_alchemist":
				var table: Array = (entry as Dictionary)["feature_table"]
				var first: Variant = table[0]
				table[0] = table[1]
				table[1] = first
	)
	_fixture_catalog("homebrew class feature non-string", "classes", func(root: Dictionary) -> void:
		for entry in (root["entries"] as Array):
			if String((entry as Dictionary).get("id", "")) == "class_alchemist":
				((entry as Dictionary)["feature_table"] as Array)[0]["features"] = [42]
	)
	_fixture_catalog("class starting equipment empty", "classes", func(root: Dictionary) -> void:
		for entry in (root["entries"] as Array):
			if String((entry as Dictionary).get("id", "")) == "class_alchemist":
				(entry as Dictionary)["starting_equipment"] = ""
	)
	_fixture_catalog("class source url empty", "classes", func(root: Dictionary) -> void:
		for entry in (root["entries"] as Array):
			if String((entry as Dictionary).get("id", "")) == "class_alchemist":
				(entry as Dictionary)["source_url"] = ""
	)
	_fixture_catalog("class ability self damage too large", "class_abilities", func(root: Dictionary) -> void:
		((root["entries"] as Array)[0]["effects"] as Array).append({"type": "self_damage", "amount": 51})
	)
	_fixture_catalog("class ability self damage zero", "class_abilities", func(root: Dictionary) -> void:
		((root["entries"] as Array)[0]["effects"] as Array).append({"type": "self_damage", "amount": 0})
	)
	_fixture_catalog("condition self damage forbidden", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "self_damage", "amount": 3}]
	)

	_fixture_catalog("subclass unknown class", "subclasses", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["class_id"] = "class_missing"
	)
	_fixture_catalog("subclass abilities not array", "subclasses", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_ids"] = "ability_second_wind"
	)
	_fixture_catalog("base subclass empty abilities", "subclasses", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_ids"] = []
	)
	_fixture_catalog("subclass unknown ability", "subclasses", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_ids"] = ["ability_missing"]
	)

	_fixture_catalog("background unknown skill", "backgrounds", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["skill_ids"] = ["skill_missing", "skill_athletics"]
	)
	_fixture_catalog("background duplicate skill", "backgrounds", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["skill_ids"] = ["skill_athletics", "skill_athletics"]
	)
	_fixture_catalog("background empty skills", "backgrounds", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["skill_ids"] = []
	)
	_fixture_catalog("background feature not object", "backgrounds", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["feature"] = "feature"
	)
	_fixture_catalog("background feature empty description", "backgrounds", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["feature"]["description"] = ""
	)

	_fixture_catalog("monster bad tier", "monsters", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["tier"] = "legendary"
	)
	_fixture_catalog("monster bad armor class", "monsters", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["armor_class"] = 0
	)
	_fixture_catalog("monster missing ability score", "monsters", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_scores"].erase("CHA")
	)
	_fixture_catalog("monster bad ability score", "monsters", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_scores"]["STR"] = 99
	)
	_fixture_catalog("monster empty attacks", "monsters", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["attacks"] = []
	)
	_fixture_catalog("monster bad attack dice", "monsters", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["attacks"][0]["damage_dice"] = "d8"
	)
	_fixture_catalog("monster bad attack range type", "monsters", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["attacks"][0]["range_type"] = "flying"
	)
	_fixture_catalog("monster bad resistance", "monsters", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["damage_resistances"] = ["sonic"]
	)
	_fixture_catalog("monster bad size", "monsters", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["size"] = "gigantic"
	)
	_fixture_catalog("monster zero hit points", "monsters", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["hit_points"] = 0
	)
	_fixture_catalog("feat missing prerequisite", "feats", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0].erase("prerequisite")
	)
	_fixture_catalog("feat empty name", "feats", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["name"] = " "
	)
	_fixture_catalog("feat prerequisite not string", "feats", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["prerequisite"] = null
	)
	_fixture_catalog("feat bad id prefix", "feats", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["id"] = "ability_actor"
	)
	_fixture_catalog("feat unknown effect", "feats", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "unknown_feat_effect"}]
	)
	_fixture_catalog("rule_note empty note", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "rule_note", "note": " "}]
	)

	_fixture_catalog("progression max_level mismatch", "progression", func(root: Dictionary) -> void:
		root["max_level"] = 4
	)
	_fixture_catalog("progression xp not increasing", "progression", func(root: Dictionary) -> void:
		(root["levels"] as Array)[2]["xp_required"] = 200
	)
	_fixture_catalog("progression level 1 xp not zero", "progression", func(root: Dictionary) -> void:
		(root["levels"] as Array)[0]["xp_required"] = 10
	)
	_fixture_catalog("progression level gap", "progression", func(root: Dictionary) -> void:
		(root["levels"] as Array)[2]["level"] = 4
	)
	_fixture_catalog("progression PB decreasing", "progression", func(root: Dictionary) -> void:
		(root["levels"] as Array)[0]["proficiency_bonus"] = 4
		(root["levels"] as Array)[1]["proficiency_bonus"] = 2
	)
	_fixture_catalog("progression ASI not bool", "progression", func(root: Dictionary) -> void:
		(root["levels"] as Array)[0]["ability_score_improvement"] = 1
	)
	_fixture_catalog("progression unknown caster", "progression", func(root: Dictionary) -> void:
		(root["levels"] as Array)[0]["spell_slots"]["class_warrior"] = {"1": 1}
	)
	_fixture_catalog("progression missing caster", "progression", func(root: Dictionary) -> void:
		(root["levels"] as Array)[0]["spell_slots"].erase("class_mage")
	)
	_fixture_catalog("progression bad slot key", "progression", func(root: Dictionary) -> void:
		(root["levels"] as Array)[0]["spell_slots"]["class_mage"] = {"0": 2}
	)
	_fixture_catalog("progression zero slots", "progression", func(root: Dictionary) -> void:
		(root["levels"] as Array)[0]["spell_slots"]["class_mage"] = {"1": 0}
	)
	_fixture_catalog("progression extra field", "progression", func(root: Dictionary) -> void:
		root["extra"] = true
	)
	_fixture_catalog("progression ASI on wrong level", "progression", func(root: Dictionary) -> void:
		(root["levels"] as Array)[1]["ability_score_improvement"] = true
	)
	_fixture_catalog("skill id empty suffix", "skills", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["id"] = "skill_"
	)
	_fixture_catalog("too many entries", "skills", func(root: Dictionary) -> void:
		var entries := []
		for index in range(RpgCatalogLoader.MAX_ENTRIES + 1):
			entries.append({"id": "skill_x%d" % index, "name": "N", "ability_id": "STR", "description": "D"})
		root["entries"] = entries
	)
	_fixture_catalog("race trait id invalid chars", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[1]["traits"][0]["id"] = "trait_bad-id"
	)
	_fixture_catalog("race trait id empty suffix", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[1]["traits"][0]["id"] = "trait_"
	)
	_fixture_catalog("race adaptation empty", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["traits"][0]["adaptation"] = " "
	)
	_fixture_catalog("race damage resistance unknown", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[2]["traits"][1]["effects"][1]["value"] = "banana"
	)
	_fixture_catalog("race sense unknown", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[1]["traits"][0]["effects"][0]["value"] = "echolocation"
	)
	_fixture_catalog("race save advantage unknown", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[1]["traits"][2]["effects"][0]["value"] = "everything"
	)
	_fixture_catalog("race expertise conditional unknown", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[2]["traits"][2]["effects"][0]["value"] = "woodwork"
	)
	_fixture_catalog("race skill choice unknown", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["traits"][0]["effects"][0]["value"] = "skill_missing"
	)
	_fixture_catalog("ability min_level zero", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["min_level"] = 0
	)
	_fixture_catalog("ability adaptation empty", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["adaptation"] = ""
	)
	_fixture_catalog("ability critical range too low", "class_abilities", func(root: Dictionary) -> void:
		var abilities: Array = root["entries"]
		for entry in abilities:
			if String(entry["id"]) == "ability_improved_critical":
				entry["effects"] = [{"type": "critical_range", "amount": 10}]
	)
	_fixture_catalog("ability heal too many dice", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "heal", "value": "21d6"}]
	)
	_fixture_catalog("ability heal modifier out of range", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "heal", "value": "1d6+999"}]
	)
	_fixture_catalog("ability action grant unknown", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[1]["effects"] = [{"type": "action_grant", "value": "teleport", "amount": 1}]
	)
	_fixture_catalog("ability resource grant unknown", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[4]["effects"] = [{"type": "resource_grant", "value": "mana", "amount": 1}]
	)
	_fixture_catalog("class spells without casting ability", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[2].erase("spellcasting_ability")
	)
	_fixture_catalog("class casting ability without spells", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["spellcasting_ability"] = "STR"
	)
	_fixture_catalog("class adaptation empty", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["adaptation"] = ""
	)
	_fixture_catalog("condition adaptation empty", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[2]["adaptation"] = " "
	)

func _test_cross_catalog_negative_cases() -> void:
	_fixture_catalog("ability granted spell broken after spell catalog", "classes", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["spell_ids"] = ["spell_ghost"]
	)
	_fixture_catalog("subclass ability broken", "subclasses", func(root: Dictionary) -> void:
		(root["entries"] as Array)[1]["ability_ids"] = ["ability_ghost"]
	)
	_fixture_catalog("class ability effect references missing skill", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[2]["effects"] = [{"type": "skill_bonus", "value": "skill_ghost", "amount": 2}]
	)
	_fixture_catalog("condition effect references missing condition", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "condition_apply", "value": "condition_ghost"}]
	)
	_fixture_catalog("spell effect references missing spell", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "spell_grant", "value": "spell_ghost"}]
	)
	_fixture_catalog("ability min_level above 20", "class_abilities", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["min_level"] = 21
	)
	_fixture_ability_min_level_above_progression_max()

func _fixture_ability_min_level_above_progression_max() -> void:
	_prepare_real_fixture()
	var progression := _read_json(TEST_DIR.path_join("progression.json"))
	(progression["levels"] as Array).pop_back()
	progression["max_level"] = 19
	var progression_raw := JSON.stringify(progression)
	_write_text(TEST_DIR.path_join("progression.json"), progression_raw)
	var ability_root := _read_json(TEST_DIR.path_join("class_abilities.json"))
	(ability_root["entries"] as Array)[0]["min_level"] = 20
	var ability_raw := JSON.stringify(ability_root)
	_write_text(TEST_DIR.path_join("class_abilities.json"), ability_raw)
	var manifest := _read_json(TEST_DIR.path_join("manifest.json"))
	_update_manifest_entry(manifest, "progression", progression_raw, 19)
	_update_manifest_entry(manifest, "class_abilities", ability_raw)
	_write_text(TEST_DIR.path_join("manifest.json"), JSON.stringify(manifest))
	var loader = RpgCatalogLoader.new()
	var data: Dictionary = loader.load_all(TEST_DIR)
	_check(data.is_empty(), "invalid class_abilities (ability min_level 20 above progression max_level 19): rejected")
	_check(not loader.last_error.is_empty() and loader.last_error.contains("progression.max_level"), "invalid class_abilities (ability min_level 20 above progression max_level 19): error reported")

func _test_new_race_effect_fixtures() -> void:
	# Новые расовые эффекты допустимы только в races, с корректными полями.
	var valid_data := _fixture_catalog_valid("new race effects", "races", func(root: Dictionary) -> void:
		var race: Dictionary = (root["entries"] as Array)[0]
		var trait_entry: Dictionary = (race["traits"] as Array)[0]
		(trait_entry["effects"] as Array).append({"type": "flight", "amount": 30})
		(trait_entry["effects"] as Array).append({"type": "reroll_nat1", "amount": 1})
		(trait_entry["effects"] as Array).append({"type": "cantrip", "value": "dancing_lights"})
	)
	_check(not valid_data.is_empty(), "new race effects: valid in races")
	if not valid_data.is_empty():
		var loaded_race: Dictionary = _find_entry(valid_data["races"], "race_human")
		var loaded_effects: Array = ((loaded_race["traits"] as Array)[0] as Dictionary).get("effects", [])
		var found_cantrip := false
		for effect in loaded_effects:
			if typeof(effect) == TYPE_DICTIONARY and String((effect as Dictionary).get("type", "")) == "cantrip":
				found_cantrip = String((effect as Dictionary).get("value", "")) == "dancing_lights"
		_check(found_cantrip, "new race effects: cantrip normalized value kept")
	_fixture_catalog_valid("empty race bonuses", "races", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["ability_bonuses"] = {}
	)
	_fixture_catalog("cantrip bad format", "races", func(root: Dictionary) -> void:
		var trait_entry: Dictionary = ((root["entries"] as Array)[0]["traits"] as Array)[0]
		(trait_entry["effects"] as Array).append({"type": "cantrip", "value": "Dancing Lights"})
	)
	_fixture_catalog("flight out of range", "races", func(root: Dictionary) -> void:
		var trait_entry: Dictionary = ((root["entries"] as Array)[0]["traits"] as Array)[0]
		(trait_entry["effects"] as Array).append({"type": "flight", "amount": 0})
	)
	_fixture_catalog("reroll nat1 out of range", "races", func(root: Dictionary) -> void:
		var trait_entry: Dictionary = ((root["entries"] as Array)[0]["traits"] as Array)[0]
		(trait_entry["effects"] as Array).append({"type": "reroll_nat1", "amount": 4})
	)
	_fixture_catalog("race-only effect outside races", "class_abilities", func(root: Dictionary) -> void:
		var ability: Dictionary = (root["entries"] as Array)[0]
		(ability["effects"] as Array).append({"type": "flight", "amount": 30})
	)
	_fixture_catalog("cantrip outside races", "class_abilities", func(root: Dictionary) -> void:
		var ability: Dictionary = (root["entries"] as Array)[0]
		(ability["effects"] as Array).append({"type": "cantrip", "value": "thaumaturgy"})
	)

func _test_positive_custom_fixtures() -> void:
	var homebrew_data := _fixture_catalog_valid("homebrew one saving throw and empty proficiencies", "classes", func(root: Dictionary) -> void:
		for entry in (root["entries"] as Array):
			if String((entry as Dictionary).get("id", "")) == "class_alchemist":
				(entry as Dictionary)["saving_throws"] = ["CON"]
				(entry as Dictionary)["proficiencies"] = []
				(entry as Dictionary)["feature_table"] = [{"level": 1, "features": ["Бомбы"]}]
				(entry as Dictionary)["starting_equipment"] = "Посох"
				(entry as Dictionary)["source_url"] = "https://dnd.su/homebrew/class/395-alchemist/"
	)
	if not homebrew_data.is_empty():
		var hb_classes := {}
		for class_entry in homebrew_data["classes"]:
			hb_classes[String(class_entry["id"])] = class_entry
		if hb_classes.has("class_alchemist"):
			var hb_entry: Dictionary = hb_classes["class_alchemist"]
			_check((hb_entry["saving_throws"] as Array) == ["CON"], "valid homebrew fixture: one saving throw allowed")
			_check((hb_entry["proficiencies"] as Array).is_empty(), "valid homebrew fixture: empty proficiencies allowed")
			_check((hb_entry["feature_table"] as Array).size() == 1, "valid homebrew fixture: feature table normalized")
			_check(String(hb_entry.get("starting_equipment", "")) == "Посох", "valid homebrew fixture: starting equipment normalized")
			_check(String(hb_entry.get("source_url", "")) == "https://dnd.su/homebrew/class/395-alchemist/", "valid homebrew fixture: source_url normalized")
	var self_damage_data := _fixture_catalog_valid("class ability self damage valid", "class_abilities", func(root: Dictionary) -> void:
		var first: Dictionary = (root["entries"] as Array)[0]
		(first["effects"] as Array).append({"type": "self_damage", "amount": 4})
	)
	if not self_damage_data.is_empty():
		var first_ability: Dictionary = (self_damage_data["class_abilities"] as Array)[0]
		var found_self_damage := false
		for effect in (first_ability["effects"] as Array):
			if String((effect as Dictionary).get("type", "")) == "self_damage":
				found_self_damage = int((effect as Dictionary).get("amount", 0)) == 4
		_check(found_self_damage, "valid self_damage fixture: normalized")
	var condition_data := _fixture_catalog_valid("condition_apply within conditions", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "condition_apply", "value": "condition_frightened"}]
	)
	if not condition_data.is_empty():
		var slowed := _find_entry(condition_data["conditions"], "condition_slowed")
		_check(String((slowed["effects"] as Array)[0]["value"]) == "condition_frightened", "valid condition_apply fixture: normalized effect")
	var roll_mode_data := _fixture_catalog_valid("attack disadvantage effect fixture", "conditions", func(root: Dictionary) -> void:
		(root["entries"] as Array)[1]["effects"] = [{"type": "attack_disadvantage"}]
	)
	if not roll_mode_data.is_empty():
		var fixture_condition := _find_entry(roll_mode_data["conditions"], "condition_shielded")
		_check((fixture_condition["effects"] as Array) == [{"type": "attack_disadvantage"}], "valid attack_disadvantage fixture: normalized effect")
	var spell_data := _fixture_catalog_valid("spell_grant within spells", "spells", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["effects"] = [{"type": "spell_grant", "value": "spell_cinder_fan"}]
	)
	if not spell_data.is_empty():
		var ember := _find_entry(spell_data["spells"], "spell_ember_bolt")
		_check(String((ember["effects"] as Array)[0]["value"]) == "spell_cinder_fan", "valid spell_grant fixture: normalized effect")
	var progression_data := _fixture_catalog_valid("empty caster slots allowed", "progression", func(root: Dictionary) -> void:
		(root["levels"] as Array)[0]["spell_slots"]["class_support"] = {}
	)
	if not progression_data.is_empty():
		var level_one: Dictionary = (progression_data["progression"]["levels"] as Array)[0]
		_check((level_one["spell_slots"]["class_support"] as Dictionary).is_empty(), "valid empty slots fixture: accepted")
	var monster_data := _fixture_catalog_valid("reach range type", "monsters", func(root: Dictionary) -> void:
		(root["entries"] as Array)[0]["attacks"][0]["range_type"] = "reach"
	)
	if not monster_data.is_empty():
		var beast: Dictionary = (monster_data["monsters"] as Array)[0]
		_check(String((beast["attacks"] as Array)[0]["range_type"]) == "reach", "valid reach fixture: accepted")
	var utility_data := _fixture_catalog_valid("utility spell without mechanics", "spells", func(root: Dictionary) -> void:
		var spell: Dictionary = (root["entries"] as Array)[0]
		spell["damage_dice"] = null
		spell["damage_type"] = null
		spell["healing_dice"] = null
		spell["saving_throw"] = null
		spell["requires_attack_roll"] = false
		spell["condition_ids"] = []
		spell["effects"] = []
		spell["tags"] = ["utility"]
	)
	if not utility_data.is_empty():
		var utility_spell := _find_entry(utility_data["spells"], "spell_ember_bolt")
		_check((utility_spell["tags"] as Array).has("utility") and utility_spell["damage_dice"] == null, "valid utility fixture: accepted without mechanics")
