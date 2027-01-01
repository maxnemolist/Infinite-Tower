extends SceneTree

## Тесты полного импорта справочников dnd.su (этап 35): полнота каталогов,
## разобранные механики и адаптация игровых сервисов под новые данные.

const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const RpgCombatService = preload("res://scripts/domain/rpg/rpg_combat_service.gd")
const CharacterDecisionService = preload("res://scripts/domain/character/character_decision_service.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const BattleManager = preload("res://scripts/combat/battle_manager.gd")

var _passed := 0
var _failed := 0
var _catalogs: Dictionary = {}
var _heroes: Array[Dictionary] = []
var _model := RpgProfileModel.new()
var _combat := RpgCombatService.new()
var _decision := CharacterDecisionService.new()

func _init() -> void:
	var loader = RpgCatalogLoader.new()
	_catalogs = loader.load_all()
	if _catalogs.is_empty():
		printerr("FAIL: unable to load RPG catalogs: %s" % loader.last_error)
		quit(1)
		return
	var content_loader = HeroContentLoader.new()
	_heroes = content_loader.load_starting_party()
	if _heroes.size() != 5:
		printerr("FAIL: unable to load hero content: %s" % content_loader.last_error)
		quit(1)
		return
	_run_tests()
	print("\nDndSuImport tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_full_composition()
	_test_catalog_invariants()
	_test_imported_mechanics()
	_test_game_services_adaptation()
	_test_imported_shield_battle()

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

func _clone_hero(hero_id: String) -> Dictionary:
	for hero in _heroes:
		if String(hero.get("id", "")) == hero_id:
			return hero.duplicate(true)
	return {}

func _test_full_composition() -> void:
	_check((_catalogs["abilities"] as Array).size() == 6, "composition: 6 abilities")
	_check((_catalogs["skills"] as Array).size() == 18, "composition: 18 skills")
	_check((_catalogs["races"] as Array).size() == 87, "composition: 87 races")
	_check((_catalogs["classes"] as Array).size() == 36, "composition: 36 classes (5 base + 16 dnd.su + 15 homebrew)")
	_check((_catalogs["subclasses"] as Array).size() == 241, "composition: 241 subclasses (3 base + 118 dnd.su + 120 homebrew)")
	_check((_catalogs["backgrounds"] as Array).size() == 86, "composition: 86 backgrounds")
	_check((_catalogs["class_abilities"] as Array).size() == 40, "composition: 40 class abilities (10 base + 30 homebrew)")
	_check((_catalogs["spells"] as Array).size() == 528, "composition: 528 spells")
	_check((_catalogs["items"] as Array).size() == 929, "composition: 929 items")
	_check((_catalogs["monsters"] as Array).size() == 2675, "composition: 2675 monsters")
	_check((_catalogs["conditions"] as Array).size() == 20, "composition: 20 conditions")
	_check((_catalogs["feats"] as Array).size() == 105, "composition: 105 feats")
	_check((_catalogs["manifest"]["sources"] as Array).size() == 4, "composition: four manifest sources")
	var dndsu_counts := {}
	var homebrew_counts := {}
	for catalog_name in ["races", "classes", "subclasses", "backgrounds", "spells", "items", "monsters", "conditions", "feats"]:
		var count := 0
		var hb_count := 0
		for entry in (_catalogs[catalog_name] as Array):
			var entry_tags: Array = (entry as Dictionary).get("tags", [])
			if entry_tags.has("dndsu"):
				count += 1
			if entry_tags.has("homebrew"):
				hb_count += 1
		dndsu_counts[catalog_name] = count
		homebrew_counts[catalog_name] = hb_count
	_check(int(dndsu_counts["spells"]) == 502, "composition: 502 imported spells")
	_check(int(dndsu_counts["items"]) == 901, "composition: 901 imported items")
	_check(int(dndsu_counts["monsters"]) == 2657, "composition: 2657 imported monsters")
	_check(int(dndsu_counts["classes"]) == 31, "composition: 16 official + 15 homebrew imported classes")
	_check(int(dndsu_counts["subclasses"]) == 238, "composition: 118 official + 120 homebrew imported subclasses")
	_check(int(dndsu_counts["races"]) == 78, "composition: 78 imported races/subraces")
	_check(int(dndsu_counts["backgrounds"]) == 76, "composition: 76 imported backgrounds")
	_check(int(dndsu_counts["conditions"]) == 8, "composition: 8 imported conditions")
	_check(int(dndsu_counts["feats"]) == 105, "composition: 105 imported feats")
	_check(int(homebrew_counts["classes"]) == 15, "composition: 15 homebrew classes")
	_check(int(homebrew_counts["subclasses"]) == 120, "composition: 120 homebrew subclasses")
	for other_catalog in ["races", "backgrounds", "spells", "items", "monsters", "conditions", "feats"]:
		_check(int(homebrew_counts[other_catalog]) == 0, "composition: homebrew tag only on classes/subclasses (%s)" % other_catalog)

func _test_catalog_invariants() -> void:
	var bracket_names: Array = []
	for catalog_name in ["abilities", "skills", "races", "classes", "subclasses", "backgrounds", "class_abilities", "spells", "items", "monsters", "conditions", "feats"]:
		for entry in (_catalogs[catalog_name] as Array):
			var entry_name := String((entry as Dictionary).get("name", ""))
			if entry_name.contains("[") or entry_name.contains("]"):
				bracket_names.append("%s.%s=%s" % [catalog_name, String(entry.get("id", "")), entry_name])
			if catalog_name == "races":
				for trait_entry in (entry["traits"] as Array):
					var trait_name := String((trait_entry as Dictionary).get("name", ""))
					if trait_name.contains("[") or trait_name.contains("]"):
						bracket_names.append("%s.%s.trait=%s" % [catalog_name, String(entry.get("id", "")), trait_name])
	_check(bracket_names.is_empty(), "invariants: no truncated bracket names (%s)" % str(bracket_names.slice(0, 3)))
	var items := _index(_catalogs["items"])
	var rarity_counts := {}
	for item in (_catalogs["items"] as Array):
		var rarity := String((item as Dictionary).get("rarity", ""))
		rarity_counts[rarity] = int(rarity_counts.get(rarity, 0)) + 1
	for required_rarity in ["common", "uncommon", "rare", "very_rare", "legendary", "artifact", "varies"]:
		_check(int(rarity_counts.get(required_rarity, 0)) > 0, "invariants: rarity %s present" % required_rarity)
	_check(String(items.get("item_efreeti_chain", {}).get("rarity", "")) == "legendary", "invariants: efreeti chain legendary")
	_check(int(items.get("item_staff_of_fire", {}).get("value_gp", 0)) >= 5000, "invariants: staff of fire price parsed")
	_check(int(items.get("item_ring_of_protection", {}).get("value_gp", 0)) >= 500, "invariants: ring of protection price parsed")
	_check(String(items.get("item_arrow_catching_shield", {}).get("item_type", "")) == "shield", "invariants: arrow catching shield is shield")
	_check(String(items.get("item_cloak_of_invisibility", {}).get("rarity", "")) == "legendary", "invariants: cloak of invisibility legendary")
	var spells := _index(_catalogs["spells"])
	_check(String(spells.get("spell_alarm", {}).get("school", "")) == "abjuration", "invariants: alarm is abjuration")
	_check(String(spells.get("spell_detect_magic", {}).get("school", "")) == "divination", "invariants: detect magic is divination")
	_check(String(spells.get("spell_identify", {}).get("school", "")) == "divination", "invariants: identify is divination")
	var chaos_dice := String(spells.get("spell_chaos_bolt", {}).get("damage_dice", ""))
	_check(chaos_dice == "2d8" and not chaos_dice.ends_with("+1"), "invariants: compound dice 2d8+1d6 not parsed as +1")
	for utility_id in ["spell_wish", "spell_animate_objects", "spell_tenser_s_transformation", "spell_fire_shield", "spell_prismatic_spray"]:
		var utility_spell: Dictionary = spells.get(utility_id, {})
		_check(utility_spell.get("damage_dice") == null and utility_spell.get("healing_dice") == null and (utility_spell.get("tags", []) as Array).has("utility"), "invariants: %s is utility without damage/heal" % utility_id)
	for no_heal_id in ["spell_sleep", "spell_color_spray"]:
		var no_heal_spell: Dictionary = spells.get(no_heal_id, {})
		_check(no_heal_spell.get("healing_dice") == null and no_heal_spell.get("damage_dice") == null, "invariants: %s has no false heal/damage" % no_heal_id)
	for no_damage_id in ["spell_alter_self", "spell_contact_other_plane", "spell_create_homunculus", "spell_control_water"]:
		var no_damage_spell: Dictionary = spells.get(no_damage_id, {})
		_check(no_damage_spell.get("damage_dice") == null, "invariants: %s has no false damage" % no_damage_id)
	var utility_with_mechanics: Array = []
	for spell_entry in (_catalogs["spells"] as Array):
		if ((spell_entry as Dictionary).get("tags", []) as Array).has("utility"):
			if spell_entry.get("damage_dice") != null or spell_entry.get("healing_dice") != null or not (spell_entry.get("condition_ids", []) as Array).is_empty() or not (spell_entry.get("effects", []) as Array).is_empty():
				utility_with_mechanics.append(String(spell_entry.get("id", "")))
	_check(utility_with_mechanics.is_empty(), "invariants: utility spells have no combat mechanics (%s)" % str(utility_with_mechanics.slice(0, 3)))
	var conditions := _index(_catalogs["conditions"])
	_check(not String(conditions.get("condition_invisible", {}).get("adaptation", "")).is_empty(), "invariants: invisible condition adaptation documented")
	_check(not String(conditions.get("condition_unconscious", {}).get("adaptation", "")).is_empty(), "invariants: unconscious condition adaptation documented")
	_check((conditions.get("condition_invisible", {}).get("effects", []) as Array).size() >= 1, "invariants: invisible condition reference effect present")


func _test_imported_mechanics() -> void:
	var spells := _index(_catalogs["spells"])
	var cure_wounds: Dictionary = spells.get("spell_cure_wounds", {})
	_check(String(cure_wounds.get("healing_dice", "")) == "1d8" and int(cure_wounds.get("level", -1)) == 1, "spells: cure wounds 1d8 level 1")
	_check(int(cure_wounds.get("duration_rounds", -1)) == 0 and String(cure_wounds.get("school", "")) == "evocation", "spells: cure wounds instant evocation")
	var shield: Dictionary = spells.get("spell_shield", {})
	_check(String(shield.get("casting_time", "")) == "reaction" and (shield.get("effects", []) as Array).size() == 1, "spells: shield reaction effect")
	if (shield.get("effects", []) as Array).size() == 1:
		_check(String(shield["effects"][0].get("type", "")) == "defense_bonus" and int(shield["effects"][0].get("amount", 0)) == 5, "spells: shield +5 defense")
	var detect_magic: Dictionary = spells.get("spell_detect_magic", {})
	_check((detect_magic.get("tags", []) as Array).has("utility") and detect_magic.get("damage_dice") == null, "spells: detect magic is utility")
	var fireball: Dictionary = spells.get("spell_fireball", {})
	_check(String(fireball.get("damage_dice", "")) == "8d6" and int(fireball.get("area_radius_ft", 0)) == 20 and String(fireball.get("saving_throw", "")) == "DEX", "spells: fireball 8d6 fire DEX area 20")
	var items := _index(_catalogs["items"])
	var healing_potion: Dictionary = items.get("item_potion_of_healing", {})
	_check(String(healing_potion.get("item_type", "")) == "potion" and String(healing_potion.get("heal_dice", "")) == "2d4+2", "items: potion of healing 2d4+2")
	_check((healing_potion.get("tags", []) as Array).has("consumable") and int(healing_potion.get("value_gp", 0)) == 50, "items: potion of healing consumable price 50")
	_check(String(items.get("item_ring_of_protection", {}).get("item_type", "")) == "ring", "items: ring of protection catalogued")
	_check(String(items.get("item_bag_of_holding", {}).get("item_type", "")) == "wondrous_item", "items: bag of holding wondrous item")
	var monsters := _index(_catalogs["monsters"])
	var dragon: Dictionary = monsters.get("monster_adult_red_dragon", {})
	_check(int(dragon.get("armor_class", 0)) == 19 and int(dragon.get("hit_points", 0)) == 256, "monsters: adult red dragon 19/256")
	_check(int((dragon.get("ability_scores", {}) as Dictionary).get("STR", 0)) == 27 and int((dragon.get("attacks", []) as Array).size()) >= 2, "monsters: adult red dragon STR 27 and attacks")
	var aarakocra: Dictionary = monsters.get("monster_aarakocra", {})
	_check(int(aarakocra.get("armor_class", 0)) == 12 and int(aarakocra.get("hit_points", 0)) == 13, "monsters: aarakocra 12/13")
	var races := _index(_catalogs["races"])
	var mountain_dwarf: Dictionary = races.get("race_dwarf_mountain", {})
	_check(int((mountain_dwarf.get("ability_bonuses", {}) as Dictionary).get("STR", 0)) == 2 and int((mountain_dwarf.get("ability_bonuses", {}) as Dictionary).get("CON", 0)) == 2, "races: mountain dwarf STR+2 CON+2")
	_check((mountain_dwarf.get("traits", []) as Array).size() >= 5, "races: mountain dwarf traits parsed")
	var aasimar: Dictionary = races.get("race_aasimar", {})
	_check(int((aasimar.get("ability_bonuses", {}) as Dictionary).get("CHA", 0)) == 2 and (aasimar.get("ability_bonuses", {}) as Dictionary).size() == 1, "races: aasimar CHA+2 only")
	var classes := _index(_catalogs["classes"])
	var wizard: Dictionary = classes.get("class_wizard", {})
	_check(String(wizard.get("hit_die", "")) == "1d6" and (wizard.get("saving_throws", []) as Array) == ["INT", "WIS"], "classes: wizard d6 INT/WIS")
	_check(String(wizard.get("spellcasting_ability", "")) == "INT" and (wizard.get("spell_ids", []) as Array).size() > 100, "classes: wizard spell list imported")
	_check((wizard.get("spell_ids", []) as Array).has("spell_fireball"), "classes: wizard knows fireball reference")
	var paladin: Dictionary = classes.get("class_paladin", {})
	_check(String(paladin.get("hit_die", "")) == "1d10" and String(paladin.get("spellcasting_ability", "")) == "CHA", "classes: paladin d10 CHA")
	_check(classes.has("class_expert_sidekick") and classes.has("class_spellcaster_sidekick") and classes.has("class_warrior_sidekick"), "classes: sidekick classes imported")
	var alchemist: Dictionary = classes.get("class_alchemist", {})
	_check(String(alchemist.get("name", "")) == "Алхимик" and String(alchemist.get("hit_die", "")) == "1d6", "homebrew: alchemist d6")
	_check((alchemist.get("saving_throws", []) as Array) == ["DEX", "INT"] and (alchemist.get("skill_choices", {}) as Dictionary).get("choose", 0) == 3, "homebrew: alchemist saves and skills")
	_check((alchemist.get("tags", []) as Array).has("homebrew") and String(alchemist.get("source_url", "")).ends_with("/homebrew/class/395-alchemist/"), "homebrew: alchemist tags and source_url")
	_check((alchemist.get("feature_table", []) as Array).size() == 20 and ((alchemist.get("feature_table", []) as Array)[0] as Dictionary).get("features", []) == ["Бомбы", "Естествоиспытатель"], "homebrew: alchemist feature table")
	_check(String(alchemist.get("starting_equipment", "")).contains("Кожаный доспех") or String(alchemist.get("starting_equipment", "")).to_lower().contains("кожаный доспех"), "homebrew: alchemist equipment")
	_check((alchemist.get("ability_ids", []) as Array).has("ability_alchemist_acid_bomb") and (alchemist.get("ability_ids", []) as Array).has("ability_alchemist_healing_salve"), "homebrew: alchemist signature abilities")
	var shaman: Dictionary = classes.get("class_shaman", {})
	_check(String(shaman.get("spellcasting_ability", "")) == "WIS" and (shaman.get("spell_ids", []) as Array).has("spell_cure_wounds"), "homebrew: shaman WIS spell list")
	var sanguine: Dictionary = classes.get("class_blood_hunter", {})
	_check((sanguine.get("ability_ids", []) as Array).has("ability_blood_hunter_crimson_rite"), "homebrew: blood hunter signature ability")
	var lingering: Dictionary = classes.get("class_the_lingering_soul", {})
	_check((lingering.get("saving_throws", []) as Array) == ["CON"] and (lingering.get("proficiencies", []) as Array).is_empty(), "homebrew: lingering soul source-faithful saves/proficiencies")
	var abilities_catalog := _index(_catalogs["class_abilities"])
	var crimson_rite: Dictionary = abilities_catalog.get("ability_blood_hunter_crimson_rite", {})
	_check((crimson_rite.get("effects", []) as Array).size() == 2 and String(((crimson_rite.get("effects", []) as Array)[0] as Dictionary).get("type", "")) == "self_damage" and int(((crimson_rite.get("effects", []) as Array)[0] as Dictionary).get("amount", 0)) == 4, "homebrew: crimson rite self_damage effect")
	var subclasses := _index(_catalogs["subclasses"])
	var evocation: Dictionary = subclasses.get("subclass_wizard_evocation", {})
	_check(String(evocation.get("class_id", "")) == "class_wizard", "subclasses: evocation belongs to wizard")
	var amorist: Dictionary = subclasses.get("subclass_alchemist_amorist", {})
	_check(String(amorist.get("class_id", "")) == "class_alchemist" and (amorist.get("tags", []) as Array).has("homebrew"), "homebrew: alchemist subclass imported")
	var course_binder: Dictionary = subclasses.get("subclass_shaman_curse_binder", {})
	_check(String(course_binder.get("class_id", "")) == "class_shaman", "homebrew: shaman subclass imported")
	var backgrounds := _index(_catalogs["backgrounds"])
	var sailor: Dictionary = backgrounds.get("background_sailor", {})
	_check((sailor.get("skill_ids", []) as Array).has("skill_athletics") and (sailor.get("skill_ids", []) as Array).has("skill_perception"), "backgrounds: sailor athletics+perception")
	var feats := _index(_catalogs["feats"])
	var actor: Dictionary = feats.get("feat_actor", {})
	_check(not actor.is_empty() and not String(actor.get("description", "")).is_empty() and typeof(actor.get("prerequisite", null)) == TYPE_STRING, "feats: actor imported")
	var conditions := _index(_catalogs["conditions"])
	var grappled: Dictionary = conditions.get("condition_grappled", {})
	_check((grappled.get("effects", []) as Array).size() >= 1 and String(grappled["effects"][0].get("type", "")) == "rule_note", "conditions: grappled reference note")
	var unconscious: Dictionary = conditions.get("condition_unconscious", {})
	var has_advantage := false
	for effect_entry in (unconscious.get("effects", []) as Array):
		if String(effect_entry.get("type", "")) == "attack_advantage":
			has_advantage = true
	_check(has_advantage, "conditions: unconscious grants attack advantage")
	var levels: Array = _catalogs["progression"]["levels"]
	var level_one_slots: Dictionary = levels[0]["spell_slots"]
	_check((level_one_slots.get("class_wizard", {}) as Dictionary) == {"1": 2}, "progression: wizard level 1 slots")
	_check((level_one_slots.get("class_paladin", {}) as Dictionary).is_empty(), "progression: paladin level 1 has no slots")
	_check((level_one_slots.get("class_artificer", {}) as Dictionary) == {"1": 2}, "progression: artificer level 1 slots")
	_check((level_one_slots.get("class_warlock", {}) as Dictionary) == {"1": 1}, "progression: warlock level 1 pact slot")
	_check((levels[4]["spell_slots"].get("class_paladin", {}) as Dictionary) == {"1": 4, "2": 2}, "progression: paladin level 5 slots")
	_check((levels[19]["spell_slots"].get("class_wizard", {}) as Dictionary).size() == 9, "progression: wizard level 20 slots 1..9")
	_check((level_one_slots.get("class_shaman", {}) as Dictionary).is_empty(), "progression: shaman level 1 has no slots (source)")
	_check((levels[1]["spell_slots"].get("class_shaman", {}) as Dictionary) == {"1": 2}, "progression: shaman level 2 half-caster slots")
	_check((level_one_slots.get("class_stargazer", {}) as Dictionary) == {"1": 2}, "progression: stargazer level 1 adapted full-caster slots")
	_check((level_one_slots.get("class_magus", {}) as Dictionary).is_empty() and (levels[1]["spell_slots"].get("class_magus", {}) as Dictionary) == {"1": 2}, "progression: magus half-caster slots")

func _test_imported_shield_battle() -> void:
	# Приоритет реакции: spell_warding_veil выбирается раньше остальных (даже
	# если id другой реакции лексикографически меньше).
	var priority_battle = BattleManager.new(1)
	var priority_spells := {
		"spell_shield": {"name": "Щит", "casting_time": "reaction", "level": 1, "defense_bonus": 5},
		"spell_warding_veil": {"name": "Мерцающая завеса", "casting_time": "reaction", "level": 1, "defense_bonus": 7},
	}
	var priority_pick: Dictionary = priority_battle._reaction_defense_spell(priority_spells, {"slots_remaining": {"1": 2}})
	_check(String(priority_pick.get("spell_id", "")) == "spell_warding_veil" and int(priority_pick.get("bonus", 0)) == 7, "battle: spell_warding_veil priority preserved when both reactions known")
	var mage := _clone_hero("h003")
	var rpg: Dictionary = mage["rpg"]
	rpg["class_id"] = "class_wizard"
	rpg["background_id"] = "background_sage"
	rpg["skills"] = ["skill_arcana", "skill_history"]
	rpg["abilities"] = []
	rpg["known_spells"] = ["spell_shield", "spell_ray_of_frost"]
	mage["hp"] = 82
	mage["max_hp"] = 82
	mage["alive"] = true
	var rules := {
		"turn_interval": 0.85,
		"max_advance_delta": 1.0,
		"max_rounds_per_advance": 4,
		"hero_damage_spread": 0,
		"enemy_damage_spread": 0,
		"enemy_count_base": 1,
		"enemy_count_floor_divisor": 100,
		"enemy_count_max": 1,
		"enemy_hp_base": 1000,
		"enemy_hp_per_floor": 0,
		"enemy_hp_per_index": 0,
		"enemy_attack_base": 25,
		"enemy_attack_per_floor": 0,
		"enemy_defense_base": 0,
		"enemy_defense_per_floor": 0,
		"enemy_names": ["Страж руин"],
		"rpg_abilities_enabled": false,
		"rpg_equipment_enabled": false,
		"rpg_consumables_enabled": false,
		"rpg_critical_enabled": false,
		"rpg_attack_rolls_enabled": false,
		"rpg_spells_enabled": true,
		"rpg_conditions_enabled": false
	}
	var battle = BattleManager.new(501)
	battle.setup([mage], 1, rules, _catalogs)
	var events: Array = []
	battle.battle_event.connect(func(event: Dictionary) -> void:
		events.append(event.duplicate(true))
	)
	battle.start()
	for _round in range(3):
		battle.advance(0.85)
	var defense_events: Array = []
	for event in events:
		if String((event as Dictionary).get("type", "")) == "spell_cast" and String((event as Dictionary).get("category", "")) == "defense":
			defense_events.append(event)
	_check(defense_events.size() == 2, "battle: imported spell_shield reaction triggers twice (two slots)")
	if defense_events.size() == 2:
		var first_shield: Dictionary = defense_events[0]
		var second_shield: Dictionary = defense_events[1]
		_check(String(first_shield.get("spell_id", "")) == "spell_shield", "battle: imported shield spell id in event")
		_check(int(first_shield.get("defense_bonus", 0)) == 5 and int(first_shield.get("slot_remaining", -1)) == 1, "battle: shield +5 and first slot spent")
		_check(int(second_shield.get("slot_remaining", -1)) == 0, "battle: shield second slot spent")
		_check(String(first_shield.get("decision_reason", "")) == "reaction_defense", "battle: shield reaction reason")
	var enemy_attacks: Array = []
	for event in events:
		if String((event as Dictionary).get("type", "")) == "enemy_attack":
			enemy_attacks.append(event)
	_check(enemy_attacks.size() == 3, "battle: three enemy attacks")
	var base_defense := int(battle.party[0].get("defense", 0))
	if enemy_attacks.size() == 3:
		_check(int((enemy_attacks[0] as Dictionary).get("damage", 0)) == maxi(1, 25 - (base_defense + 5)), "battle: first attack warded by shield")
		_check(int((enemy_attacks[1] as Dictionary).get("damage", 0)) == maxi(1, 25 - (base_defense + 5)), "battle: second attack warded by shield")
		_check(int((enemy_attacks[2] as Dictionary).get("damage", 0)) == maxi(1, 25 - base_defense), "battle: third attack unwarded (no slots)")
	_check(int(battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 0, "battle: imported wizard slots depleted")


func _test_game_services_adaptation() -> void:
	# Импортированное лечащее заклинание подключается к бою и выбирается решением.
	var support := _clone_hero("h004")
	var support_rpg: Dictionary = support["rpg"]
	support_rpg["class_id"] = "class_cleric"
	support_rpg["subclass_id"] = null
	support_rpg["background_id"] = "background_acolyte"
	support_rpg["skills"] = ["skill_insight", "skill_religion"]
	support_rpg["abilities"] = []
	support_rpg["known_spells"] = ["spell_cure_wounds"]
	var cure_state: Dictionary = _combat.spell_state(support, _catalogs)
	_check((cure_state.get("spells", {}) as Dictionary).has("spell_cure_wounds"), "adaptation: imported cure wounds enters spell_state")
	var wounded := {"id": "hx", "hp": 10, "max_hp": 50, "alive": true}
	var enemies: Array[Dictionary] = [{"id": "e0", "hp": 40, "max_hp": 40, "alive": true}]
	var choice: Dictionary = _decision.choose_rpg_spell(wounded, [], enemies, {"spells": cure_state})
	_check(String(choice.get("spell_id", "")) == "spell_cure_wounds" and String(choice.get("category", "")) == "heal", "adaptation: decision picks imported cure wounds")
	# Импортированная защитная реакция (Щит) подключается к spell_state.
	var mage := _clone_hero("h003")
	var mage_rpg: Dictionary = mage["rpg"]
	mage_rpg["class_id"] = "class_wizard"
	mage_rpg["background_id"] = "background_sage"
	mage_rpg["skills"] = ["skill_arcana", "skill_history"]
	mage_rpg["abilities"] = []
	mage_rpg["known_spells"] = ["spell_shield"]
	var shield_state: Dictionary = _combat.spell_state(mage, _catalogs)
	var shield_entry: Dictionary = (shield_state.get("spells", {}) as Dictionary).get("spell_shield", {})
	_check(int(shield_entry.get("defense_bonus", 0)) == 5 and String(shield_entry.get("casting_time", "")) == "reaction", "adaptation: imported spell_shield reaction defense +5")
	# Справочное заклинание без боевой механики не попадает в бой.
	var utility_mage := _clone_hero("h003")
	var utility_rpg: Dictionary = utility_mage["rpg"]
	utility_rpg["class_id"] = "class_wizard"
	utility_rpg["background_id"] = "background_sage"
	utility_rpg["skills"] = ["skill_arcana", "skill_history"]
	utility_rpg["abilities"] = []
	utility_rpg["known_spells"] = ["spell_detect_magic"]
	var utility_state: Dictionary = _combat.spell_state(utility_mage, _catalogs)
	_check((utility_state.get("spells", {}) as Dictionary).is_empty(), "adaptation: imported utility spell not combat-ready")
	# Импортированный лечебный расходник работает в бою.
	var potion_hero := _clone_hero("h004")
	(potion_hero["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_potion_of_healing", "quantity": 1}]
	var consumables: Dictionary = _combat.consumable_state(potion_hero, _catalogs)
	_check((consumables.get("item_potion_of_healing", {}) as Dictionary).get("heal_dice", "") == "2d4+2", "adaptation: imported healing potion consumable")
	# Характеристики импортированных монстров используются в спасбросках.
	_check(_combat.unit_save_modifier({"name": "Взрослый красный дракон"}, "STR", _catalogs) == 8, "adaptation: imported dragon STR save +8")
	_check(_combat.unit_save_modifier({"name": "Взрослый красный дракон"}, "DEX", _catalogs) == 0, "adaptation: imported dragon DEX save +0")
	_check(_combat.unit_save_modifier({"name": "Ааракокра"}, "DEX", _catalogs) == 2, "adaptation: imported aarakocra DEX save +2")
	# Профиль героя с импортированными народом/классом/предысторией/подклассом валиден.
	var hero := _clone_hero("h001")
	var rpg: Dictionary = hero["rpg"]
	rpg["race_id"] = "race_dwarf_mountain"
	rpg["class_id"] = "class_fighter"
	rpg["subclass_id"] = "subclass_fighter_champion"
	rpg["background_id"] = "background_sailor"
	rpg["ability_scores"] = {"STR": 15, "DEX": 14, "CON": 13, "INT": 12, "WIS": 10, "CHA": 8}
	rpg["abilities"] = []
	var validation: Dictionary = _model.validate(rpg, _catalogs, int(hero.get("level", 1)), "dndsu profile")
	_check(bool(validation.get("ok", false)), "adaptation: profile with imported catalogs valid")
	if bool(validation.get("ok", false)):
		var effective: Dictionary = _model.effective_ability_scores(validation["profile"], _catalogs)
		_check(int(effective.get("STR", 0)) == 17 and int(effective.get("CON", 0)) == 15, "adaptation: imported mountain dwarf bonuses applied")
