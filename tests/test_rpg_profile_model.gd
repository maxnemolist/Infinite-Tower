extends SceneTree

const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")

var _passed := 0
var _failed := 0
var _model = RpgProfileModel.new()
var _catalogs: Dictionary = {}

func _init() -> void:
	var loader = RpgCatalogLoader.new()
	_catalogs = loader.load_all()
	if _catalogs.is_empty():
		printerr("FAIL: unable to load RPG catalogs: %s" % loader.last_error)
		quit(1)
		return
	_run_tests()
	print("\nRpgProfileModel tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_valid_profile()
	_test_normalization_and_copying()
	_test_effective_scores_and_helpers()
	_test_level_requirements_and_subclass_abilities()
	_test_required_fields_and_types()
	_test_reference_errors()
	_test_ability_score_errors()
	_test_skills_errors()
	_test_proficiencies_errors()
	_test_spells_errors()
	_test_abilities_errors()
	_test_equipment_errors()
	_test_inventory_validation()
	_test_missing_catalogs()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _profile() -> Dictionary:
	return {
		"race_id": "race_human",
		"class_id": "class_warrior",
		"subclass_id": "subclass_vanguard",
		"background_id": "background_veteran_guard",
		"ability_scores": {"STR": 15, "DEX": 12, "CON": 14, "INT": 10, "WIS": 13, "CHA": 8},
		"skills": ["skill_athletics", "skill_perception", "skill_survival"],
		"proficiencies": ["armor_light", "armor_medium", "armor_heavy", "shield", "weapons_simple", "weapons_martial"],
		"known_spells": [],
		"abilities": ["ability_second_wind"],
		"equipment": {"weapon": "item_guard_blade", "armor": "item_leather_armor", "trinket": "item_scout_lantern"}
	}

func _expect_invalid(case_name: String, raw: Variant, level: Variant = 1) -> void:
	var result: Dictionary = _model.validate(raw, _catalogs, level)
	_check(not bool(result["ok"]), "invalid (%s): rejected" % case_name)
	_check(not String(result["error"]).is_empty(), "invalid (%s): error reported" % case_name)
	_check(String(result["error"]) == _model.last_error, "invalid (%s): last_error matches" % case_name)
	_check((result["profile"] as Dictionary).is_empty(), "invalid (%s): empty profile" % case_name)

func _test_valid_profile() -> void:
	var result: Dictionary = _model.validate(_profile(), _catalogs, 1)
	_check(bool(result["ok"]), "valid: accepted")
	_check(_model.last_error.is_empty(), "valid: last_error cleared")
	var profile: Dictionary = result["profile"]
	_check(String(profile["race_id"]) == "race_human", "valid: race_id")
	_check(String(profile["class_id"]) == "class_warrior", "valid: class_id")
	_check(String(profile["subclass_id"]) == "subclass_vanguard", "valid: subclass_id")
	_check(String(profile["background_id"]) == "background_veteran_guard", "valid: background_id")
	_check((profile["ability_scores"] as Dictionary).size() == 6, "valid: six ability scores")
	_check(int((profile["ability_scores"] as Dictionary)["STR"]) == 15, "valid: STR score")
	_check((profile["skills"] as Array).size() == 3, "valid: skills")
	_check((profile["proficiencies"] as Array).size() == 6, "valid: proficiencies")
	_check((profile["known_spells"] as Array).is_empty(), "valid: no spells")
	_check((profile["abilities"] as Array) == ["ability_second_wind"], "valid: abilities")
	_check(String((profile["equipment"] as Dictionary)["weapon"]) == "item_guard_blade", "valid: equipment weapon")
	var no_subclass := _profile()
	no_subclass["subclass_id"] = null
	var no_sub_result: Dictionary = _model.validate(no_subclass, _catalogs, 1)
	_check(bool(no_sub_result["ok"]) and (no_sub_result["profile"] as Dictionary)["subclass_id"] == null, "valid: null subclass accepted")
	var absent_subclass := _profile()
	absent_subclass.erase("subclass_id")
	var absent_result: Dictionary = _model.validate(absent_subclass, _catalogs, 1)
	_check(bool(absent_result["ok"]) and (absent_result["profile"] as Dictionary)["subclass_id"] == null, "valid: absent subclass normalizes to null")
	var shield_armor := _profile()
	(shield_armor["equipment"] as Dictionary)["armor"] = "item_guard_shield"
	_check(bool(_model.validate(shield_armor, _catalogs, 1)["ok"]), "valid: shield accepted in armor slot")
	var empty_equipment := _profile()
	empty_equipment["equipment"] = {}
	_check(bool(_model.validate(empty_equipment, _catalogs, 1)["ok"]), "valid: empty equipment accepted")

func _test_normalization_and_copying() -> void:
	var raw := _profile()
	raw["ability_scores"] = {"STR": 15.0, "DEX": 12.0, "CON": 14.0, "INT": 10.0, "WIS": 13.0, "CHA": 8.0}
	raw["equipment"] = {"weapon": " item_guard_blade ", "armor": null}
	var result: Dictionary = _model.validate(raw, _catalogs, 1)
	_check(bool(result["ok"]), "normalize: floats and null slot accepted")
	if bool(result["ok"]):
		var profile: Dictionary = result["profile"]
		_check(typeof((profile["ability_scores"] as Dictionary)["STR"]) == TYPE_INT, "normalize: ability int type")
		var equipment: Dictionary = profile["equipment"]
		_check(String(equipment.get("weapon", "")) == "item_guard_blade", "normalize: equipment trimmed")
		_check(not equipment.has("armor"), "normalize: null equipment slot omitted")
		(raw["ability_scores"] as Dictionary)["STR"] = 99
		(raw["skills"] as Array).append("skill_arcana")
		_check(int((profile["ability_scores"] as Dictionary)["STR"]) == 15, "normalize: scores copied")
		_check((profile["skills"] as Array).size() == 3, "normalize: skills copied")

func _test_effective_scores_and_helpers() -> void:
	var result: Dictionary = _model.validate(_profile(), _catalogs, 1)
	var profile: Dictionary = result["profile"]
	var effective: Dictionary = _model.effective_ability_scores(profile, _catalogs)
	_check(int(effective.get("STR", 0)) == 16, "effective: human STR +1")
	_check(int(effective.get("DEX", 0)) == 13, "effective: human DEX +1")
	_check(int(effective.get("CHA", 0)) == 9, "effective: human CHA +1")
	var elf_warrior := _profile()
	elf_warrior["race_id"] = "race_elf"
	var elf_result: Dictionary = _model.validate(elf_warrior, _catalogs, 1)
	_check(bool(elf_result["ok"]), "effective: elf warrior valid")
	if bool(elf_result["ok"]):
		var elf_effective: Dictionary = _model.effective_ability_scores(elf_result["profile"], _catalogs)
		_check(int(elf_effective.get("DEX", 0)) == 14, "effective: elf DEX +2")
		_check(int(elf_effective.get("STR", 0)) == 15, "effective: elf STR unchanged")
	var dwarf_warrior := _profile()
	dwarf_warrior["race_id"] = "race_dwarf"
	var dwarf_result: Dictionary = _model.validate(dwarf_warrior, _catalogs, 1)
	_check(bool(dwarf_result["ok"]), "effective: dwarf warrior valid")
	if bool(dwarf_result["ok"]):
		var dwarf_effective: Dictionary = _model.effective_ability_scores(dwarf_result["profile"], _catalogs)
		_check(int(dwarf_effective.get("CON", 0)) == 16, "effective: dwarf CON +2")
	var capped := _profile()
	(capped["ability_scores"] as Dictionary)["STR"] = 20
	var capped_result: Dictionary = _model.validate(capped, _catalogs, 1)
	_check(bool(capped_result["ok"]), "effective: base score 20 valid")
	if bool(capped_result["ok"]):
		var capped_effective: Dictionary = _model.effective_ability_scores(capped_result["profile"], _catalogs)
		_check(int(capped_effective.get("STR", 0)) == 20, "effective: ability score capped at 20")
	_check(_model.effective_ability_scores({}, _catalogs).is_empty(), "effective: invalid profile gives empty")
	_check(_model.ability_modifier(8) == -1, "modifier: 8 -> -1")
	_check(_model.ability_modifier(9) == -1, "modifier: 9 -> -1")
	_check(_model.ability_modifier(10) == 0, "modifier: 10 -> 0")
	_check(_model.ability_modifier(11) == 0, "modifier: 11 -> 0")
	_check(_model.ability_modifier(15) == 2, "modifier: 15 -> 2")
	_check(_model.ability_modifier(20) == 5, "modifier: 20 -> 5")
	_check(_model.ability_modifier(1) == -5, "modifier: 1 -> -5")
	_check(_model.proficiency_bonus(1, _catalogs) == 2, "PB: level 1 -> 2")
	_check(_model.proficiency_bonus(4, _catalogs) == 2, "PB: level 4 -> 2")
	_check(_model.proficiency_bonus(5, _catalogs) == 3, "PB: level 5 -> 3")
	_check(_model.proficiency_bonus(6, _catalogs) == 3, "PB: level 6 -> 3")
	_check(_model.proficiency_bonus(20, _catalogs) == 6, "PB: level 20 -> 6")
	_check(_model.proficiency_bonus(21, _catalogs) == 0, "PB: unknown level 21 -> 0")
	_check(_model.proficiency_bonus(1, {}) == 0, "PB: missing catalogs -> 0")

func _test_level_requirements_and_subclass_abilities() -> void:
	var level_three := _profile()
	level_three["abilities"] = ["ability_second_wind", "ability_action_surge", "ability_improved_critical"]
	var result: Dictionary = _model.validate(level_three, _catalogs, 3)
	_check(bool(result["ok"]), "level 3: class and subclass abilities accepted")
	if bool(result["ok"]):
		_check((result["profile"]["abilities"] as Array).size() == 3, "level 3: abilities normalized")
	var sub_ability_level_one := _profile()
	sub_ability_level_one["abilities"] = ["ability_improved_critical"]
	var low_result: Dictionary = _model.validate(sub_ability_level_one, _catalogs, 1)
	_check(not bool(low_result["ok"]) and String(low_result["error"]).contains("уровень 3"), "level 1: subclass ability rejected with level requirement")
	var no_subclass := _profile()
	no_subclass["subclass_id"] = null
	no_subclass["abilities"] = ["ability_second_wind", "ability_improved_critical"]
	_expect_invalid("subclass ability without subclass", no_subclass, 3)

func _test_required_fields_and_types() -> void:
	_expect_invalid("root array", [])
	_expect_invalid("root string", "rpg")
	_expect_invalid("root null", null)
	var with_extra := _profile()
	with_extra["extra"] = true
	_expect_invalid("unknown field", with_extra)
	for field in ["race_id", "class_id", "background_id", "ability_scores", "skills", "proficiencies", "known_spells", "abilities", "equipment"]:
		var missing := _profile()
		missing.erase(field)
		_expect_invalid("missing %s" % field, missing)
	var empty_race := _profile()
	empty_race["race_id"] = " "
	_expect_invalid("empty race_id", empty_race)
	var bad_level := _profile()
	_expect_invalid("hero level 0", bad_level, 0)
	_expect_invalid("hero level 21", bad_level, 21)
	_expect_invalid("hero level float", bad_level, 1.5)
	_expect_invalid("hero level bool", bad_level, true)
	_expect_invalid("hero level null", bad_level, null)
	_expect_invalid("hero level string", bad_level, "1")
	_check(bool(_model.validate(bad_level, _catalogs, 1.0)["ok"]), "hero level integral float accepted")
	var empty_subclass := _profile()
	empty_subclass["subclass_id"] = ""
	_expect_invalid("empty subclass_id", empty_subclass)

func _test_reference_errors() -> void:
	var unknown_race := _profile()
	unknown_race["race_id"] = "race_missing"
	_expect_invalid("unknown race", unknown_race)
	var unknown_class := _profile()
	unknown_class["class_id"] = "class_missing"
	_expect_invalid("unknown class", unknown_class)
	var unknown_background := _profile()
	unknown_background["background_id"] = "background_missing"
	_expect_invalid("unknown background", unknown_background)
	var bad_subclass_type := _profile()
	bad_subclass_type["subclass_id"] = 5
	_expect_invalid("subclass_id number", bad_subclass_type)
	var unknown_subclass := _profile()
	unknown_subclass["subclass_id"] = "subclass_missing"
	_expect_invalid("unknown subclass", unknown_subclass)
	var wrong_subclass := _profile()
	wrong_subclass["subclass_id"] = "subclass_hearth_keeper"
	_expect_invalid("subclass of another class", wrong_subclass)

func _test_ability_score_errors() -> void:
	var missing_score := _profile()
	(missing_score["ability_scores"] as Dictionary).erase("CHA")
	_expect_invalid("ability score missing", missing_score)
	var extra_score := _profile()
	(extra_score["ability_scores"] as Dictionary)["LUCK"] = 10
	_expect_invalid("ability score extra", extra_score)
	var bad_type := _profile()
	bad_type["ability_scores"] = []
	_expect_invalid("ability_scores not object", bad_type)
	var fractional := _profile()
	(fractional["ability_scores"] as Dictionary)["STR"] = 15.5
	_expect_invalid("ability score fractional", fractional)
	var string_score := _profile()
	(string_score["ability_scores"] as Dictionary)["STR"] = "15"
	_expect_invalid("ability score string", string_score)
	var too_low := _profile()
	(too_low["ability_scores"] as Dictionary)["STR"] = 2
	_expect_invalid("ability score below min", too_low)
	var too_high := _profile()
	(too_high["ability_scores"] as Dictionary)["STR"] = 21
	_expect_invalid("ability score above max", too_high)
	var infinite := _profile()
	(infinite["ability_scores"] as Dictionary)["STR"] = INF
	_expect_invalid("ability score INF", infinite)
	var not_a_number := _profile()
	(not_a_number["ability_scores"] as Dictionary)["STR"] = NAN
	_expect_invalid("ability score NAN", not_a_number)

func _test_skills_errors() -> void:
	var not_array := _profile()
	not_array["skills"] = "skill_athletics"
	_expect_invalid("skills not array", not_array)
	var empty := _profile()
	empty["skills"] = []
	_expect_invalid("skills empty", empty)
	var duplicate := _profile()
	duplicate["skills"] = ["skill_athletics", "skill_perception", "skill_athletics"]
	_expect_invalid("skills duplicate", duplicate)
	var unknown := _profile()
	(unknown["skills"] as Array).append("skill_missing")
	_expect_invalid("skills unknown id", unknown)
	var missing_background := _profile()
	missing_background["skills"] = ["skill_athletics", "skill_survival"]
	_expect_invalid("skills missing background skill", missing_background)
	var not_from_class := _profile()
	not_from_class["skills"] = ["skill_athletics", "skill_perception", "skill_arcana"]
	_expect_invalid("skill not in class options or background", not_from_class)
	var too_many_class := _profile()
	too_many_class["background_id"] = "background_library_apprentice"
	too_many_class["skills"] = ["skill_arcana", "skill_persuasion", "skill_athletics", "skill_perception", "skill_survival"]
	_expect_invalid("skill choices above class limit", too_many_class)
	var too_many := _profile()
	var many := []
	for index in range(11):
		many.append("skill_%d" % index)
	too_many["skills"] = many
	_expect_invalid("skills above max size", too_many)

func _test_proficiencies_errors() -> void:
	var empty := _profile()
	empty["proficiencies"] = []
	_expect_invalid("proficiencies empty", empty)
	var duplicate := _profile()
	duplicate["proficiencies"] = ["armor_light", "armor_light"]
	_expect_invalid("proficiencies duplicate", duplicate)
	var unknown := _profile()
	(unknown["proficiencies"] as Array).append("armor_exotic")
	_expect_invalid("proficiencies unknown", unknown)
	var wrong_class := _profile()
	wrong_class["class_id"] = "class_mage"
	wrong_class["subclass_id"] = null
	wrong_class["background_id"] = "background_library_apprentice"
	wrong_class["skills"] = ["skill_arcana", "skill_persuasion"]
	wrong_class["proficiencies"] = ["armor_heavy"]
	wrong_class["known_spells"] = []
	wrong_class["abilities"] = ["ability_arcane_recovery"]
	wrong_class["equipment"] = {}
	_expect_invalid("proficiency not allowed for class", wrong_class)

func _test_spells_errors() -> void:
	var not_array := _profile()
	not_array["known_spells"] = "spell_ember_bolt"
	_expect_invalid("known_spells not array", not_array)
	var duplicate := _profile()
	duplicate["class_id"] = "class_mage"
	duplicate["subclass_id"] = null
	duplicate["background_id"] = "background_library_apprentice"
	duplicate["skills"] = ["skill_arcana", "skill_persuasion"]
	duplicate["proficiencies"] = ["weapons_simple"]
	duplicate["known_spells"] = ["spell_ember_bolt", "spell_ember_bolt"]
	duplicate["abilities"] = ["ability_arcane_recovery"]
	duplicate["equipment"] = {}
	_expect_invalid("known_spells duplicate", duplicate)
	var unknown := _profile()
	unknown["known_spells"] = ["spell_missing"]
	_expect_invalid("known_spells unknown", unknown)
	var not_available := _profile()
	not_available["known_spells"] = ["spell_ember_bolt"]
	_expect_invalid("spell not available to class", not_available)
	var too_many_spells := _profile()
	too_many_spells["class_id"] = "class_mage"
	too_many_spells["subclass_id"] = null
	too_many_spells["background_id"] = "background_library_apprentice"
	too_many_spells["skills"] = ["skill_arcana", "skill_persuasion"]
	too_many_spells["proficiencies"] = ["weapons_simple"]
	var spell_list := []
	for index in range(13):
		spell_list.append("spell_x%d" % index)
	too_many_spells["known_spells"] = spell_list
	too_many_spells["abilities"] = ["ability_arcane_recovery"]
	too_many_spells["equipment"] = {}
	_expect_invalid("known_spells above max size", too_many_spells)
	var mage_valid := _profile()
	mage_valid["class_id"] = "class_mage"
	mage_valid["subclass_id"] = null
	mage_valid["background_id"] = "background_library_apprentice"
	mage_valid["skills"] = ["skill_arcana", "skill_persuasion"]
	mage_valid["proficiencies"] = ["weapons_simple"]
	mage_valid["known_spells"] = ["spell_ember_bolt"]
	mage_valid["abilities"] = ["ability_arcane_recovery"]
	mage_valid["equipment"] = {}
	_check(bool(_model.validate(mage_valid, _catalogs, 1)["ok"]), "spells: mage spell accepted")

func _test_abilities_errors() -> void:
	var not_array := _profile()
	not_array["abilities"] = "ability_second_wind"
	_expect_invalid("abilities not array", not_array)
	var duplicate := _profile()
	duplicate["abilities"] = ["ability_second_wind", "ability_second_wind"]
	_expect_invalid("abilities duplicate", duplicate)
	var unknown := _profile()
	unknown["abilities"] = ["ability_missing"]
	_expect_invalid("abilities unknown", unknown)
	var other_class := _profile()
	other_class["abilities"] = ["ability_favored_enemy"]
	_expect_invalid("ability of another class", other_class)
	var level_too_low := _profile()
	level_too_low["abilities"] = ["ability_action_surge"]
	_expect_invalid("ability min_level above hero level", level_too_low, 1)
	var archer_extra_attack := _profile()
	archer_extra_attack["class_id"] = "class_archer"
	archer_extra_attack["subclass_id"] = null
	archer_extra_attack["background_id"] = "background_veteran_guard"
	archer_extra_attack["skills"] = ["skill_athletics", "skill_perception", "skill_stealth", "skill_survival"]
	archer_extra_attack["proficiencies"] = ["armor_light", "weapons_martial"]
	archer_extra_attack["abilities"] = ["ability_extra_attack"]
	archer_extra_attack["equipment"] = {}
	_expect_invalid("extra attack at level 1", archer_extra_attack, 1)
	_check(bool(_model.validate(archer_extra_attack, _catalogs, 5)["ok"]), "extra attack at level 5 accepted")

func _test_equipment_errors() -> void:
	var not_object := _profile()
	not_object["equipment"] = []
	_expect_invalid("equipment not object", not_object)
	var unknown_slot := _profile()
	(unknown_slot["equipment"] as Dictionary)["ring"] = "item_scout_lantern"
	_expect_invalid("equipment unknown slot", unknown_slot)
	var weapon_wrong_type := _profile()
	(weapon_wrong_type["equipment"] as Dictionary)["weapon"] = "item_leather_armor"
	_expect_invalid("equipment weapon slot wrong type", weapon_wrong_type)
	var armor_wrong_type := _profile()
	(armor_wrong_type["equipment"] as Dictionary)["armor"] = "item_guard_blade"
	_expect_invalid("equipment armor slot wrong type", armor_wrong_type)
	var unknown_item := _profile()
	(unknown_item["equipment"] as Dictionary)["weapon"] = "item_missing"
	_expect_invalid("equipment unknown item", unknown_item)
	var numeric_slot := _profile()
	(numeric_slot["equipment"] as Dictionary)["weapon"] = 5
	_expect_invalid("equipment numeric slot", numeric_slot)
	var trinket_any := _profile()
	(trinket_any["equipment"] as Dictionary)["trinket"] = "item_restoration_draught"
	_check(bool(_model.validate(trinket_any, _catalogs, 1)["ok"]), "equipment trinket accepts any item")

func _test_inventory_validation() -> void:
	var absent: Dictionary = _profile()
	var absent_result: Dictionary = _model.validate(absent, _catalogs, 1)
	_check(bool(absent_result["ok"]) and (absent_result["profile"]["inventory"] as Array).is_empty(), "inventory: absent normalizes to empty array")
	var one: Dictionary = _profile()
	one["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 2.0}]
	var one_result: Dictionary = _model.validate(one, _catalogs, 1)
	_check(bool(one_result["ok"]), "inventory: valid single entry accepted")
	if bool(one_result["ok"]):
		var normalized: Array = one_result["profile"]["inventory"]
		_check(normalized.size() == 1 and String((normalized[0] as Dictionary)["item_id"]) == "item_restoration_draught", "inventory: normalized item id")
		_check(typeof((normalized[0] as Dictionary)["quantity"]) == TYPE_INT and int((normalized[0] as Dictionary)["quantity"]) == 2, "inventory: integral float quantity normalized to int")
		_check((normalized[0] as Dictionary).size() == 2, "inventory: normalized entry has only item_id and quantity")
	(one["inventory"] as Array)[0]["quantity"] = 5
	_check(int((one_result["profile"]["inventory"] as Array)[0]["quantity"]) == 2, "inventory: normalized result copied")
	var empty: Dictionary = _profile()
	empty["inventory"] = []
	_check(bool(_model.validate(empty, _catalogs, 1)["ok"]), "inventory: empty array accepted")
	var max_qty: Dictionary = _profile()
	max_qty["inventory"] = [{"item_id": "item_restoration_draught", "quantity": RpgProfileModel.MAX_ITEM_QUANTITY}]
	var max_qty_result: Dictionary = _model.validate(max_qty, _catalogs, 1)
	_check(bool(max_qty_result["ok"]) and int((max_qty_result["profile"]["inventory"] as Array)[0]["quantity"]) == RpgProfileModel.MAX_ITEM_QUANTITY, "inventory: max quantity boundary accepted")
	var potion_no_tag_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (potion_no_tag_catalogs["items"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "item_restoration_draught":
			(entry as Dictionary)["tags"] = ["healing"]
	var no_tag: Dictionary = _profile()
	no_tag["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 1}]
	var no_tag_result: Dictionary = _model.validate(no_tag, potion_no_tag_catalogs, 1)
	_check(not bool(no_tag_result["ok"]) and not String(no_tag_result["error"]).is_empty(), "inventory: potion without consumable tag rejected")
	var potion_no_dice_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (potion_no_dice_catalogs["items"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "item_restoration_draught":
			(entry as Dictionary)["heal_dice"] = ""
	var no_dice_result: Dictionary = _model.validate(one, potion_no_dice_catalogs, 1)
	_check(not bool(no_dice_result["ok"]) and not String(no_dice_result["error"]).is_empty(), "inventory: potion without heal_dice rejected")

	var bad_type: Dictionary = _profile()
	bad_type["inventory"] = "bad"
	_expect_invalid("inventory not array string", bad_type)
	var bad_null: Dictionary = _profile()
	bad_null["inventory"] = null
	_expect_invalid("inventory null", bad_null)
	var bad_dict: Dictionary = _profile()
	bad_dict["inventory"] = {}
	_expect_invalid("inventory object", bad_dict)
	var too_many: Dictionary = _profile()
	var many: Array = []
	for index in range(RpgProfileModel.MAX_INVENTORY_ITEMS + 1):
		many.append({"item_id": "item_restoration_draught", "quantity": 1})
	too_many["inventory"] = many
	_expect_invalid("inventory too many entries", too_many)
	var entry_not_dict: Dictionary = _profile()
	entry_not_dict["inventory"] = ["item_restoration_draught"]
	_expect_invalid("inventory entry not object", entry_not_dict)
	var missing_quantity: Dictionary = _profile()
	missing_quantity["inventory"] = [{"item_id": "item_restoration_draught"}]
	_expect_invalid("inventory missing quantity", missing_quantity)
	var missing_item: Dictionary = _profile()
	missing_item["inventory"] = [{"quantity": 1}]
	_expect_invalid("inventory missing item_id", missing_item)
	var extra_field: Dictionary = _profile()
	extra_field["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 1, "note": "x"}]
	_expect_invalid("inventory extra field", extra_field)
	var bad_id: Dictionary = _profile()
	bad_id["inventory"] = [{"item_id": "", "quantity": 1}]
	_expect_invalid("inventory empty item id", bad_id)
	var non_string_id: Dictionary = _profile()
	non_string_id["inventory"] = [{"item_id": 5, "quantity": 1}]
	_expect_invalid("inventory numeric item id", non_string_id)
	var unknown_item: Dictionary = _profile()
	unknown_item["inventory"] = [{"item_id": "item_missing", "quantity": 1}]
	_expect_invalid("inventory unknown item", unknown_item)
	for non_consumable in ["item_guard_blade", "item_leather_armor", "item_scout_lantern", "item_guard_shield"]:
		var wrong_item: Dictionary = _profile()
		wrong_item["inventory"] = [{"item_id": non_consumable, "quantity": 1}]
		_expect_invalid("inventory non-consumable %s" % non_consumable, wrong_item)
	var duplicate: Dictionary = _profile()
	duplicate["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 1}, {"item_id": "item_restoration_draught", "quantity": 2}]
	_expect_invalid("inventory duplicate item id", duplicate)
	for bad_quantity in [0, -1, RpgProfileModel.MAX_ITEM_QUANTITY + 1, 1.5, "1", true, null]:
		var wrong_quantity: Dictionary = _profile()
		wrong_quantity["inventory"] = [{"item_id": "item_restoration_draught", "quantity": bad_quantity}]
		_expect_invalid("inventory bad quantity %s" % str(bad_quantity), wrong_quantity)

func _test_missing_catalogs() -> void:
	var result: Dictionary = _model.validate(_profile(), {}, 1)
	_check(not bool(result["ok"]) and String(result["error"]).contains("каталоги"), "missing catalogs: rejected")
	var partial := _catalogs.duplicate(true)
	partial.erase("spells")
	var partial_result: Dictionary = _model.validate(_profile(), partial, 1)
	_check(not bool(partial_result["ok"]) and String(partial_result["error"]).contains("spells"), "partial catalogs: rejected")
