extends SceneTree

## Тесты расширения D&D-контента (этап 34): новые народы/предыстории/навыки/
## предметы/монстры/заклинания/состояния и их потребление игровыми сервисами.

const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
const RpgCombatService = preload("res://scripts/domain/rpg/rpg_combat_service.gd")
const RpgEquipmentService = preload("res://scripts/domain/rpg/rpg_equipment_service.gd")
const RpgSkillCheckService = preload("res://scripts/domain/rpg/rpg_skill_check_service.gd")
const CharacterDecisionService = preload("res://scripts/domain/character/character_decision_service.gd")
const EventLogFormatter = preload("res://scripts/presentation/event_log_formatter.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const BattleManager = preload("res://scripts/combat/battle_manager.gd")

var _passed := 0
var _failed := 0
var _catalogs: Dictionary = {}
var _heroes: Array[Dictionary] = []
var _model := RpgProfileModel.new()
var _progression := RpgProgressionService.new()
var _combat := RpgCombatService.new()
var _equipment := RpgEquipmentService.new()
var _skills := RpgSkillCheckService.new()
var _decision := CharacterDecisionService.new()
var _formatter := EventLogFormatter.new()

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
	print("\nRpgContentExpansion tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_profile_content()
	_test_catalog_metadata()
	_test_equipment_and_monster_catalog()
	_test_skill_checks()
	_test_expanded_spell_state()
	_test_condition_catalog()
	_test_expanded_battle_spells()
	_test_control_saves()
	_test_generic_spell_decision()
	_test_formatter_control()
	_test_gacha_reachability()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _clone_hero(hero_id: String) -> Dictionary:
	for hero in _heroes:
		if String(hero.get("id", "")) == hero_id:
			return hero.duplicate(true)
	return {}

func _hero_at_level(hero_id: String, xp_amount: int) -> Dictionary:
	var hero := _clone_hero(hero_id)
	var report: Dictionary = _progression.apply_xp(hero, xp_amount, _catalogs)
	if not bool(report.get("ok", false)):
		_failed += 1
		printerr("FAIL: test setup unable to level %s: %s" % [hero_id, String(report.get("error", ""))])
	return hero

func _combat_rules(overrides: Dictionary = {}) -> Dictionary:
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
		"enemy_attack_base": 0,
		"enemy_attack_per_floor": 0,
		"enemy_defense_base": 0,
		"enemy_defense_per_floor": 0,
		"enemy_names": ["Цель"],
		"rpg_abilities_enabled": false,
		"rpg_equipment_enabled": false,
		"rpg_consumables_enabled": false,
		"rpg_critical_enabled": false,
		"rpg_spells_enabled": true,
		"rpg_attack_rolls_enabled": false,
		"rpg_conditions_enabled": true,
		"rpg_saving_throws_enabled": true
	}
	for key in overrides.keys():
		rules[key] = overrides[key]
	return rules

func _setup_battle(heroes: Array[Dictionary], rules: Dictionary, seed_value: int, catalogs: Dictionary = {}) -> Dictionary:
	var battle = BattleManager.new(seed_value)
	var use_catalogs: Dictionary = _catalogs if catalogs.is_empty() else catalogs
	battle.setup(heroes, 1, rules, use_catalogs)
	var events: Array = []
	battle.battle_event.connect(func(event: Dictionary) -> void:
		events.append(event.duplicate(true))
	)
	battle.start()
	return {"battle": battle, "events": events}

func _events_of_type(events: Array, event_type: String) -> Array:
	var result: Array = []
	for event in events:
		if typeof(event) == TYPE_DICTIONARY and String((event as Dictionary).get("type", "")) == event_type:
			result.append(event)
	return result

func _catalogs_with_dummy_enemy(ability_score: int) -> Dictionary:
	var copy: Dictionary = _catalogs.duplicate(true)
	var monsters: Array = copy["monsters"]
	monsters.append({
		"id": "monster_test_dummy",
		"name": "Цель",
		"description": "Тестовая цель.",
		"tier": "minion",
		"challenge_rating": "0",
		"creature_type": "test",
		"size": "medium",
		"armor_class": 10,
		"hit_points": 1000,
		"speed_ft": 30,
		"ability_scores": {
			"STR": ability_score, "DEX": ability_score, "CON": ability_score,
			"INT": ability_score, "WIS": ability_score, "CHA": ability_score
		},
		"multiattack_count": 1,
		"attacks": [{
			"name": "Удар", "damage_dice": "1d4", "damage_type": "bludgeoning",
			"to_hit_bonus": 0, "range_type": "melee", "range_ft": 0
		}],
		"damage_resistances": [], "damage_immunities": [], "damage_vulnerabilities": [],
		"tags": ["test"]
	})
	return copy

func _test_profile_content() -> void:
	# Новый народ/предыстория/навыки проходят полную валидацию профиля.
	var rpg: Dictionary = _clone_hero("h001")["rpg"].duplicate(true)
	rpg["race_id"] = "race_halfling"
	rpg["background_id"] = "background_soldier"
	rpg["skills"] = ["skill_athletics", "skill_intimidation", "skill_acrobatics"]
	rpg["equipment"] = {"weapon": "item_rapier", "armor": "item_plate"}
	rpg["inventory"] = []
	var result: Dictionary = _model.validate(rpg, _catalogs, 1)
	_check(bool(result.get("ok", false)), "profile: halfling soldier with new skills/items valid")
	if bool(result.get("ok", false)):
		var effective: Dictionary = _model.effective_ability_scores(result["profile"], _catalogs)
		_check(int(effective.get("DEX", 0)) == 14, "profile: halfling DEX +2 applied (12 -> 14)")
		_check(int(effective.get("STR", 0)) == 15, "profile: halfling drops human +1 (base 15)")
	# Народ без бонусов характеристик (Aarakocra) допустим.
	var no_bonus: Dictionary = _clone_hero("h001")["rpg"].duplicate(true)
	no_bonus["race_id"] = "race_aarakocra"
	var no_bonus_result: Dictionary = _model.validate(no_bonus, _catalogs, 1)
	_check(bool(no_bonus_result.get("ok", false)), "profile: aarakocra with empty race bonuses valid")
	if bool(no_bonus_result.get("ok", false)):
		var no_bonus_effective: Dictionary = _model.effective_ability_scores(no_bonus_result["profile"], _catalogs)
		_check(int(no_bonus_effective.get("STR", 0)) == 15, "profile: aarakocra has no ability bonuses")
	# Предыстория требует свои навыки.
	var missing_skill: Dictionary = rpg.duplicate(true)
	missing_skill["skills"] = ["skill_athletics", "skill_acrobatics"]
	_check(not bool(_model.validate(missing_skill, _catalogs, 1).get("ok", true)), "profile: soldier requires intimidation")
	# Новый навык из расширенного каталога не входит в варианты класса — отклоняется.
	var foreign_skill: Dictionary = rpg.duplicate(true)
	foreign_skill["skills"] = ["skill_athletics", "skill_intimidation", "skill_medicine"]
	_check(not bool(_model.validate(foreign_skill, _catalogs, 1).get("ok", true)), "profile: medicine not in fighter options rejected")
	# Фон sage + маг.
	var mage: Dictionary = _clone_hero("h003")["rpg"].duplicate(true)
	mage["background_id"] = "background_sage"
	mage["skills"] = ["skill_arcana", "skill_history"]
	var mage_result: Dictionary = _model.validate(mage, _catalogs, 1)
	_check(bool(mage_result.get("ok", false)), "profile: sage mage with history valid")

func _test_catalog_metadata() -> void:
	# Адаптированные длительности записываются в каталог заклинаний (10 раундов)
	# и совпадают с длительностями накладываемых состояний.
	var spells_index := {}
	for entry in (_catalogs["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY:
			spells_index[String((entry as Dictionary).get("id", ""))] = entry
	for spell_id in ["spell_ray_of_sickness", "spell_blindness_deafness", "spell_web"]:
		_check(spells_index.has(spell_id), "catalog: %s present" % spell_id)
		if spells_index.has(spell_id):
			_check(int((spells_index[spell_id] as Dictionary).get("duration_rounds", -1)) == 10, "catalog: %s adapted duration 10" % spell_id)
	var conditions_index := {}
	for entry in (_catalogs["conditions"] as Array):
		if typeof(entry) == TYPE_DICTIONARY:
			conditions_index[String((entry as Dictionary).get("id", ""))] = entry
	for condition_id in ["condition_poisoned", "condition_blinded", "condition_restrained"]:
		_check(int((conditions_index.get(condition_id, {}) as Dictionary).get("duration_rounds", -1)) == 10, "catalog: %s duration 10 matches spell" % condition_id)
	_check(int((conditions_index.get("condition_paralyzed", {}) as Dictionary).get("duration_rounds", -1)) == 10, "catalog: paralyzed duration 10 matches hold person")
	_check(int((conditions_index.get("condition_mocked", {}) as Dictionary).get("duration_rounds", -1)) == 1, "catalog: mocked duration 1 matches vicious mockery")
	_check(int((conditions_index.get("condition_frostbitten", {}) as Dictionary).get("duration_rounds", -1)) == 1, "catalog: frostbitten duration 1 matches frostbite")

func _test_equipment_and_monster_catalog() -> void:
	var hero := _clone_hero("h001")
	hero["rpg"]["equipment"] = {"weapon": "item_rapier", "armor": "item_plate"}
	var mods: Dictionary = _equipment.equipment_modifiers(hero, _catalogs)
	_check(String(mods.get("weapon_id", "")) == "item_rapier" and int(mods.get("attack_bonus", 0)) == 4, "equipment: rapier 1d8 -> +4 attack bonus")
	_check(String(mods.get("weapon_damage_type", "")) == "piercing", "equipment: rapier piercing type")
	_check(String(mods.get("armor_id", "")) == "item_plate" and int(mods.get("defense_bonus", 0)) == 8, "equipment: plate base_ac 18 -> +8 defense")
	var greataxe_hero := _clone_hero("h001")
	greataxe_hero["rpg"]["equipment"] = {"weapon": "item_greataxe"}
	var greataxe_mods: Dictionary = _equipment.equipment_modifiers(greataxe_hero, _catalogs)
	_check(int(greataxe_mods.get("attack_bonus", 0)) == 6, "equipment: greataxe 1d12 -> +6 attack bonus")
	# Новые монстры используются как источник модификаторов спасброска по имени.
	_check(_combat.unit_save_modifier({"name": "Гоблин-налётчик"}, "DEX", _catalogs) == 2, "monsters: goblin DEX 14 -> save modifier +2")
	_check(_combat.unit_save_modifier({"name": "Гоблин-налётчик"}, "WIS", _catalogs) == -1, "monsters: goblin WIS 8 -> save modifier -1")
	_check(_combat.unit_save_modifier({"name": "Молодой багровый дракон"}, "CON", _catalogs) == 5, "monsters: young dragon CON 21 -> save modifier +5")
	# Предметы остаются доступны через поиск по каталогу.
	var item_ids := {}
	for item in (_catalogs["items"] as Array):
		item_ids[String((item as Dictionary).get("id", ""))] = true
	_check(item_ids.has("item_longbow") and item_ids.has("item_chain_mail") and item_ids.has("item_arrows"), "items: new weapons/armor/ammunition present")

func _test_skill_checks() -> void:
	var support := _clone_hero("h004")
	var result: Dictionary = _model.validate(support["rpg"], _catalogs, int(support.get("level", 1)))
	_check(bool(result.get("ok", false)), "skill checks: base support valid")
	(support["rpg"] as Dictionary)["skills"] = ["skill_arcana", "skill_persuasion", "skill_history"]
	var history: Dictionary = _skills.skill_check_modifier(support, "skill_history", _catalogs)
	_check(bool(history.get("ok", false)) and String(history.get("skill_name", "")) == "История", "skill checks: new skill history resolved from catalog")
	_check(String(history.get("ability_id", "")) == "INT" and int(history.get("total_modifier", 0)) == 2, "skill checks: history INT 0 + PB 2")
	var religion: Dictionary = _skills.skill_check_modifier(support, "skill_religion", _catalogs)
	_check(bool(religion.get("ok", false)) and String(religion.get("ability_id", "")) == "INT" and not bool(religion.get("proficient", true)), "skill checks: new non-proficient skill supported")

func _test_expanded_spell_state() -> void:
	var mage := _hero_at_level("h003", 6500)  # level 5: slots 4/3/2
	(mage["rpg"] as Dictionary)["known_spells"] = [
		"spell_magic_missile", "spell_thunderwave", "spell_hold_person",
		"spell_ray_of_sickness", "spell_fireball", "spell_web"
	]
	var state: Dictionary = _combat.spell_state(mage, _catalogs)
	_check(not state.is_empty(), "spell state: expanded mage state built")
	var spells: Dictionary = state.get("spells", {})
	_check(spells.size() == 6, "spell state: all six expanded spells supported")
	if spells.has("spell_magic_missile"):
		var magic_missile: Dictionary = spells["spell_magic_missile"]
		_check(String(magic_missile.get("damage_dice", "")) == "3d4+3", "spell state: magic missile 3d4+3")
		_check(String(magic_missile.get("saving_throw", "")) == "" and int(magic_missile.get("save_dc", -1)) == 0, "spell state: magic missile has no save")
		_check(not bool(magic_missile.get("area", true)) and not bool(magic_missile.get("pure_control", true)), "spell state: magic missile single-target damage")
	if spells.has("spell_thunderwave"):
		var thunderwave: Dictionary = spells["spell_thunderwave"]
		_check(String(thunderwave.get("saving_throw", "")) == "CON" and int(thunderwave.get("save_dc", 0)) == 14, "spell state: thunderwave CON save DC 14 (level 5, INT 17, PB 3)")
		_check(bool(thunderwave.get("area", false)) and int(thunderwave.get("area_radius_ft", 0)) == 15, "spell state: thunderwave area 15 ft")
	if spells.has("spell_hold_person"):
		var hold: Dictionary = spells["spell_hold_person"]
		_check(bool(hold.get("pure_control", false)) and String(hold.get("condition_target", "")) == "enemy", "spell state: hold person pure enemy control")
		_check((hold.get("condition_ids", []) as Array) == ["condition_paralyzed"], "spell state: hold person paralyzed condition")
		var hold_conditions: Array = hold.get("conditions", [])
		_check(hold_conditions.size() == 1 and bool((hold_conditions[0] as Dictionary).get("attack_advantage", false)) and int((hold_conditions[0] as Dictionary).get("duration_rounds", 0)) == 10, "spell state: paralyzed gives attack advantage 10 rounds")
	if spells.has("spell_ray_of_sickness"):
		var sickness: Dictionary = spells["spell_ray_of_sickness"]
		var sick_conditions: Array = sickness.get("conditions", [])
		_check(sick_conditions.size() == 1 and bool((sick_conditions[0] as Dictionary).get("attack_disadvantage", false)) and int((sick_conditions[0] as Dictionary).get("duration_rounds", 0)) == 10, "spell state: ray of sickness poisoned disadvantage 10 rounds")
	if spells.has("spell_fireball"):
		var fireball: Dictionary = spells["spell_fireball"]
		_check(bool(fireball.get("area", false)) and int(fireball.get("area_radius_ft", 0)) == 20 and String(fireball.get("damage_dice", "")) == "8d6", "spell state: fireball area 20 ft 8d6")
	if spells.has("spell_web"):
		var web: Dictionary = spells["spell_web"]
		var web_conditions: Array = web.get("conditions", [])
		_check(bool(web.get("pure_control", false)) and web_conditions.size() == 1, "spell state: web pure control")
		if web_conditions.size() == 1:
			var restrained: Dictionary = web_conditions[0]
			_check(bool(restrained.get("attack_advantage", false)) and bool(restrained.get("attack_disadvantage", false)) and int(restrained.get("duration_rounds", 0)) == 10, "spell state: restrained gives both advantage and disadvantage")
	# Отключение состояний отбрасывает контроль и заклинания с состояниями.
	var no_conditions: Dictionary = _combat.spell_state(mage, _catalogs, {"conditions_enabled": false})
	var no_cond_spells: Dictionary = no_conditions.get("spells", {})
	_check(no_cond_spells.has("spell_magic_missile") and no_cond_spells.has("spell_thunderwave") and no_cond_spells.has("spell_fireball"), "spell state: plain damage spells kept with conditions off")
	_check(not no_cond_spells.has("spell_hold_person") and not no_cond_spells.has("spell_web") and not no_cond_spells.has("spell_ray_of_sickness"), "spell state: condition and control spells skipped with conditions off")
	# Маг-поддержка: слепота, священное пламя, рана.
	var support := _hero_at_level("h004", 6500)
	(support["rpg"] as Dictionary)["known_spells"] = ["spell_sacred_flame", "spell_inflict_wounds", "spell_blindness_deafness"]
	var support_state: Dictionary = _combat.spell_state(support, _catalogs)
	var support_spells: Dictionary = support_state.get("spells", {})
	_check(support_spells.size() == 3, "spell state: support expanded spells supported")
	if support_spells.has("spell_blindness_deafness"):
		var blindness: Dictionary = support_spells["spell_blindness_deafness"]
		var blind_conditions: Array = blindness.get("conditions", [])
		_check(bool(blindness.get("pure_control", false)) and blind_conditions.size() == 1, "spell state: blindness pure control")
		if blind_conditions.size() == 1:
			_check(bool((blind_conditions[0] as Dictionary).get("attack_advantage", false)) and bool((blind_conditions[0] as Dictionary).get("attack_disadvantage", false)), "spell state: blinded affects attacks both ways")
	_check((support_state.get("slots_max", {}) as Dictionary).get("2", 0) == 3, "spell state: support level 5 has three second-level slots")
	# Контроль без валидного спасброска не подключается (нужен спасбросок).
	var broken_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (broken_catalogs["spells"] as Array):
		if String((entry as Dictionary).get("id", "")) == "spell_hold_person":
			(entry as Dictionary)["saving_throw"] = null
	var broken_mage := _hero_at_level("h003", 6500)
	(broken_mage["rpg"] as Dictionary)["known_spells"] = ["spell_hold_person"]
	_check(not (_combat.spell_state(broken_mage, broken_catalogs).get("spells", {}) as Dictionary).has("spell_hold_person"), "spell state: pure control without save skipped")
	# Контроль с состоянием только на движение (без боевого эффекта) не подключается.
	var slowed_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (slowed_catalogs["spells"] as Array):
		if String((entry as Dictionary).get("id", "")) == "spell_hold_person":
			(entry as Dictionary)["condition_ids"] = ["condition_slowed"]
	var slowed_mage := _hero_at_level("h003", 6500)
	(slowed_mage["rpg"] as Dictionary)["known_spells"] = ["spell_hold_person"]
	_check(not (_combat.spell_state(slowed_mage, slowed_catalogs).get("spells", {}) as Dictionary).has("spell_hold_person"), "spell state: control with non-combat condition skipped")

func _test_condition_catalog() -> void:
	var index := {}
	for entry in (_catalogs["conditions"] as Array):
		if typeof(entry) == TYPE_DICTIONARY:
			index[String((entry as Dictionary).get("id", ""))] = entry
	_check(index.size() == 20, "conditions: 20 catalog entries (12 base + 8 dnd.su)")
	for condition_id in ["condition_unconscious", "condition_exhaustion", "condition_invisible", "condition_incapacitated", "condition_deafened", "condition_petrified", "condition_charmed", "condition_grappled"]:
		_check(index.has(condition_id), "conditions: dnd.su %s present" % condition_id)
	for condition_id in ["condition_poisoned", "condition_blinded", "condition_restrained", "condition_stunned", "condition_paralyzed", "condition_prone", "condition_mocked", "condition_frostbitten"]:
		_check(index.has(condition_id), "conditions: %s present" % condition_id)
		if index.has(condition_id):
			_check(not String((index[condition_id] as Dictionary).get("adaptation", "")).is_empty(), "conditions: %s adaptation documented" % condition_id)
	var stunned: Dictionary = _combat._spell_condition_entry("condition_stunned", index)
	_check(bool(stunned.get("attack_advantage", false)) and not bool(stunned.get("attack_disadvantage", true)) and int(stunned.get("duration_rounds", 0)) == 10, "conditions: stunned attack advantage 10 rounds")
	var prone: Dictionary = _combat._spell_condition_entry("condition_prone", index)
	_check(bool(prone.get("attack_advantage", false)) and bool(prone.get("attack_disadvantage", false)) and int(prone.get("duration_rounds", 0)) == 10, "conditions: prone both attack flags 10 rounds")
	var mocked: Dictionary = _combat._spell_condition_entry("condition_mocked", index)
	_check(bool(mocked.get("attack_disadvantage", false)) and not bool(mocked.get("attack_advantage", true)) and int(mocked.get("duration_rounds", 0)) == 1, "conditions: mocked disadvantage 1 round")
	var frostbitten: Dictionary = _combat._spell_condition_entry("condition_frostbitten", index)
	_check(bool(frostbitten.get("attack_disadvantage", false)) and int(frostbitten.get("duration_rounds", 0)) == 1, "conditions: frostbitten disadvantage 1 round")
	var blinded: Dictionary = _combat._spell_condition_entry("condition_blinded", index)
	_check(bool(blinded.get("attack_advantage", false)) and bool(blinded.get("attack_disadvantage", false)) and int(blinded.get("duration_rounds", 0)) == 10, "conditions: blinded both flags 10 rounds")
	_check(int(_combat._spell_condition_entry("condition_slowed", index).get("defense_bonus", -1)) == 0 and not bool(_combat._spell_condition_entry("condition_slowed", index).get("attack_advantage", true)), "conditions: slowed remains movement-only")

func _test_expanded_battle_spells() -> void:
	# Magic Missile: урон без спасброска, тратит ячейку 1 уровня.
	var mage := _hero_at_level("h003", 6500)
	(mage["rpg"] as Dictionary)["known_spells"] = ["spell_magic_missile"]
	mage["hp"] = 80
	mage["max_hp"] = 80
	mage["alive"] = true
	var magic_data := _setup_battle([mage], _combat_rules(), 211)
	magic_data["battle"].advance(0.85)
	var magic_casts := _events_of_type(magic_data["events"], "spell_cast")
	_check(magic_casts.size() == 1, "battle expanded: magic missile cast once")
	if magic_casts.size() == 1:
		var magic_event: Dictionary = magic_casts[0]
		_check(String(magic_event.get("spell_id", "")) == "spell_magic_missile" and String(magic_event.get("category", "")) == "damage", "battle expanded: magic missile id/category")
		_check(not magic_event.has("saved"), "battle expanded: magic missile no saving throw")
		var magic_damage := int(magic_event.get("damage", 0))
		_check(magic_damage >= 41 and magic_damage <= 50, "battle expanded: magic missile damage (base + 3d4+3) in range")
		_check(int(magic_event.get("slot_remaining", -1)) == 3, "battle expanded: magic missile uses level-1 slot")
	_check(int(magic_data["battle"].party[0]["rpg_spells"]["slots_remaining"]["1"]) == 3, "battle expanded: magic missile slot-1 remaining 3")
	# Thunderwave: область по двум врагам, один бросок урона, спасбросок CON у каждого.
	var aoe_mage := _hero_at_level("h003", 6500)
	(aoe_mage["rpg"] as Dictionary)["known_spells"] = ["spell_thunderwave"]
	aoe_mage["hp"] = 80
	aoe_mage["max_hp"] = 80
	aoe_mage["alive"] = true
	var aoe_rules := _combat_rules({"enemy_count_base": 2, "enemy_count_max": 2, "enemy_names": ["Цель A", "Цель B"]})
	var aoe_data := _setup_battle([aoe_mage], aoe_rules, 223)
	aoe_data["battle"].advance(0.85)
	var aoe_casts := _events_of_type(aoe_data["events"], "spell_cast")
	_check(aoe_casts.size() == 2, "battle expanded: thunderwave hits both enemies")
	if aoe_casts.size() == 2:
		var first: Dictionary = aoe_casts[0]
		var second: Dictionary = aoe_casts[1]
		_check(String(first.get("spell_id", "")) == "spell_thunderwave" and bool(first.get("area", false)) and bool(second.get("area", false)), "battle expanded: thunderwave area flags")
		_check(String(first.get("target_id", "")) != String(second.get("target_id", "")), "battle expanded: thunderwave targets differ")
		_check(first.has("saved") and String(first.get("save_ability", "")) == "CON" and int(first.get("save_dc", 0)) == 14, "battle expanded: thunderwave CON save DC 14")
		_check(String((second as Dictionary).get("save_ability", "")) == "CON", "battle expanded: thunderwave second target save CON")
		var first_damage := int(first.get("damage", 0))
		var attack_power := maxi(1, int(aoe_mage.get("attack", 0)))
		var full_min := attack_power + 2
		var full_max := attack_power + 16
		_check(first_damage >= maxi(1, full_min / 2) and first_damage <= full_max, "battle expanded: thunderwave damage base + 2d8 (or half) in range")
		if bool(first.get("saved", false)):
			_check(first_damage <= maxi(1, full_max / 2), "battle expanded: thunderwave saved damage is halved")
		else:
			_check(first_damage >= full_min, "battle expanded: thunderwave failed save takes full damage")
	_check(int(aoe_data["battle"].party[0]["rpg_spells"]["slots_remaining"]["1"]) == 3, "battle expanded: thunderwave uses one level-1 slot")
	# Ray of Sickness: у заклинания нет спасброска (только requires_attack_roll, который для
	# заклинаний не моделируется), поэтому состояние «Отравление» накладывается на выжившую цель.
	var sick_mage := _hero_at_level("h003", 6500)  # level 5 mage
	(sick_mage["rpg"] as Dictionary)["known_spells"] = ["spell_ray_of_sickness"]
	sick_mage["hp"] = 80
	sick_mage["max_hp"] = 80
	sick_mage["alive"] = true
	var fail_catalogs := _catalogs_with_dummy_enemy(1)
	var sick_data := _setup_battle([sick_mage], _combat_rules(), 227, fail_catalogs)
	sick_data["battle"].advance(0.85)
	var applied := _events_of_type(sick_data["events"], "condition_applied")
	_check(applied.size() == 1 and String((applied[0] as Dictionary).get("condition_id", "")) == "condition_poisoned", "battle expanded: ray of sickness applies poisoned")
	var sick_target: Dictionary = sick_data["battle"].enemies[0]
	var target_conditions: Dictionary = sick_target.get("rpg_conditions", {})
	_check(target_conditions.has("condition_poisoned"), "battle expanded: target has poisoned runtime condition")
	if target_conditions.has("condition_poisoned"):
			_check(int((target_conditions["condition_poisoned"] as Dictionary).get("remaining_rounds", 0)) == 9 and bool((target_conditions["condition_poisoned"] as Dictionary).get("attack_disadvantage", false)), "battle expanded: poisoned runtime duration (10 - end-of-round tick) and disadvantage flag")
	# Vicious Mockery: спасбросок WIS провален -> mocked; проверяем набор эффекта.
	var mock_mage := _hero_at_level("h003", 6500)
	(mock_mage["rpg"] as Dictionary)["ability_scores"]["INT"] = 20  # DC 16 vs dummy WIS 1: always fails
	(mock_mage["rpg"] as Dictionary)["known_spells"] = ["spell_vicious_mockery"]
	mock_mage["hp"] = 80
	mock_mage["max_hp"] = 80
	mock_mage["alive"] = true
	var mock_data := _setup_battle([mock_mage], _combat_rules(), 229, fail_catalogs)
	mock_data["battle"].advance(0.85)
	var mock_applied := _events_of_type(mock_data["events"], "condition_applied")
	_check(mock_applied.size() == 1 and String((mock_applied[0] as Dictionary).get("condition_id", "")) == "condition_mocked", "battle expanded: vicious mockery applies mocked on failed save")
	# При успехе спасброска состояние не накладывается (и урон вдвое меньше).
	var mage_save := _hero_at_level("h003", 900)  # level 3
	(mage_save["rpg"] as Dictionary)["ability_scores"]["INT"] = 3
	(mage_save["rpg"] as Dictionary)["known_spells"] = ["spell_vicious_mockery"]
	mage_save["hp"] = 80
	mage_save["max_hp"] = 80
	mage_save["alive"] = true
	var save_catalogs := _catalogs_with_dummy_enemy(20)
	var save_data := _setup_battle([mage_save], _combat_rules(), 233, save_catalogs)
	save_data["battle"].advance(0.85)
	var save_casts := _events_of_type(save_data["events"], "spell_cast")
	_check(save_casts.size() == 1 and bool((save_casts[0] as Dictionary).get("saved", false)), "battle expanded: mockery save succeeds on low DC vs high WIS")
	_check(_events_of_type(save_data["events"], "condition_applied").is_empty(), "battle expanded: no condition when target saves")

func _test_control_saves() -> void:
	# Hold Person (чистый контроль): провал спасброска -> паралич (преимущество атакующим).
	var fail_mage := _hero_at_level("h003", 6500)  # level 5
	(fail_mage["rpg"] as Dictionary)["ability_scores"]["INT"] = 20  # DC 16; dummy WIS 1 -> always fails
	(fail_mage["rpg"] as Dictionary)["known_spells"] = ["spell_hold_person"]
	fail_mage["hp"] = 80
	fail_mage["max_hp"] = 80
	fail_mage["alive"] = true
	var fail_catalogs := _catalogs_with_dummy_enemy(1)
	var fail_data := _setup_battle([fail_mage], _combat_rules(), 241, fail_catalogs)
	fail_data["battle"].advance(0.85)
	var fail_casts := _events_of_type(fail_data["events"], "spell_cast")
	_check(fail_casts.size() == 1 and String((fail_casts[0] as Dictionary).get("category", "")) == "control", "control: hold person cast category")
	if fail_casts.size() == 1:
		var control_event: Dictionary = fail_casts[0]
		_check(String(control_event.get("spell_id", "")) == "spell_hold_person" and int(control_event.get("damage", -1)) == 0, "control: hold person zero damage")
		_check(String(control_event.get("save_ability", "")) == "WIS" and bool(control_event.get("saved", true)) == false, "control: hold person WIS save failed")
		_check(int(control_event.get("slot_remaining", -1)) == 2, "control: hold person consumes level-2 slot")
	var fail_applied := _events_of_type(fail_data["events"], "condition_applied")
	_check(fail_applied.size() == 1 and String((fail_applied[0] as Dictionary).get("condition_id", "")) == "condition_paralyzed", "control: hold person applies paralyzed on failed save")
	var fail_enemy: Dictionary = fail_data["battle"].enemies[0]
	_check(int(fail_enemy.get("hp", 0)) == 1000, "control: control spell does not damage target")
	_check((fail_enemy.get("rpg_conditions", {}) as Dictionary).has("condition_paralyzed"), "control: paralyzed condition stored on target")
	# Успех спасброска -> состояния нет, ячейка всё равно потрачена.
	var save_mage := _hero_at_level("h003", 900)  # level 3, PB2
	(save_mage["rpg"] as Dictionary)["ability_scores"]["INT"] = 3  # DC = 8 + 2 - 4 = 6
	(save_mage["rpg"] as Dictionary)["known_spells"] = ["spell_hold_person"]
	save_mage["hp"] = 80
	save_mage["max_hp"] = 80
	save_mage["alive"] = true
	var save_catalogs := _catalogs_with_dummy_enemy(20)  # WIS 20 -> +5, min total 6 >= DC 6
	var save_data := _setup_battle([save_mage], _combat_rules(), 251, save_catalogs)
	save_data["battle"].advance(0.85)
	var save_casts := _events_of_type(save_data["events"], "spell_cast")
	_check(save_casts.size() == 1 and bool((save_casts[0] as Dictionary).get("saved", false)), "control: hold person save succeeds against low DC")
	_check(_events_of_type(save_data["events"], "condition_applied").is_empty(), "control: no condition on successful save")
	_check((save_data["battle"].enemies[0].get("rpg_conditions", {}) as Dictionary).is_empty(), "control: target has no conditions after save")
	_check(int(save_data["battle"].party[0]["rpg_spells"]["slots_remaining"]["2"]) == 1, "control: slot still consumed on successful save")
	# Постоянное состояние (паралич) не расходуется первым броском атаки, в отличие
	# от «Наведённой цели»: после атаки с преимуществом состояние остаётся.
	var attack_rules := _combat_rules({"rpg_attack_rolls_enabled": true})
	var persistent_data := _setup_battle([fail_mage.duplicate(true)], attack_rules, 263, fail_catalogs)
	persistent_data["battle"].advance(0.85)  # hold person (control) -> paralyzed applied
	persistent_data["battle"].advance(0.85)  # next round: normal attack with advantage
	var persistent_attacks := _events_of_type(persistent_data["events"], "hero_attack")
	var persistent_enemy_conditions: Dictionary = persistent_data["battle"].enemies[0].get("rpg_conditions", {})
	_check(persistent_attacks.size() >= 1 and String((persistent_attacks[0] as Dictionary).get("attack_mode", "")) == "advantage", "control: paralyzed grants advantage on next hero attack")
	_check(persistent_enemy_conditions.has("condition_paralyzed"), "control: paralyzed persists after attack roll (not consumed)")
	var consumed_paralyzed := false
	for expired_event in _events_of_type(persistent_data["events"], "condition_expired"):
		if String((expired_event as Dictionary).get("condition_id", "")) == "condition_paralyzed" and String((expired_event as Dictionary).get("reason", "")) == "consumed":
			consumed_paralyzed = true
	_check(not consumed_paralyzed, "control: paralyzed is not expired as consumed")
	# Два врага: первый уже под параличом, второй свободен — контроль обязан
	# выбрать свободную цель и не тратить заклинание на уже подконтрольного.
	var two_control_rules := _combat_rules({"enemy_count_base": 2, "enemy_count_max": 2, "enemy_names": ["Цель A", "Цель B"]})
	var two_control_data := _setup_battle([fail_mage.duplicate(true)], two_control_rules, 269, fail_catalogs)
	var two_control_battle = two_control_data["battle"]
	two_control_battle.start()
	two_control_battle._apply_condition(two_control_battle.enemies[0], {"id": "condition_paralyzed", "name": "Паралич", "duration_rounds": 10, "defense_bonus": 0, "attack_advantage": true, "attack_disadvantage": false}, "preexisting")
	(two_control_data["events"] as Array).clear()
	two_control_battle.advance(0.85)
	var two_control_applied := _events_of_type(two_control_data["events"], "condition_applied")
	_check(two_control_applied.size() == 1 and String((two_control_applied[0] as Dictionary).get("target_id", "")) == "e1", "control: picks uncontrolled enemy when first enemy is already paralyzed")
	_check((two_control_battle.enemies[0].get("rpg_conditions", {}) as Dictionary).has("condition_paralyzed") and (two_control_battle.enemies[1].get("rpg_conditions", {}) as Dictionary).has("condition_paralyzed"), "control: both enemies paralyzed after targeting the free one")
	# Без правила спасбросков контроль не бросает спасбросок и накладывает состояние.
	var no_save_rules := _combat_rules({"rpg_saving_throws_enabled": false})
	var no_save_data := _setup_battle([fail_mage.duplicate(true)], no_save_rules, 257, fail_catalogs)
	no_save_data["battle"].advance(0.85)
	var no_save_casts := _events_of_type(no_save_data["events"], "spell_cast")
	_check(no_save_casts.size() == 1 and not (no_save_casts[0] as Dictionary).has("saved"), "control: saving throws rule off skips save roll")
	_check(_events_of_type(no_save_data["events"], "condition_applied").size() == 1, "control: disabled saves still apply control condition")

func _test_generic_spell_decision() -> void:
	# Реальный spell_state: контроль выбирается, пока цель не под состоянием; затем — урон.
	var mage := _hero_at_level("h003", 6500)
	(mage["rpg"] as Dictionary)["known_spells"] = ["spell_hold_person", "spell_ray_of_frost"]
	var state: Dictionary = _combat.spell_state(mage, _catalogs)
	var enemy_clean: Dictionary = {"id": "e0", "hp": 50, "max_hp": 50, "alive": true}
	var enemies: Array[Dictionary] = [enemy_clean]
	var choice_control: Dictionary = _decision.choose_rpg_spell(mage, [], enemies, {"spells": state})
	_check(String(choice_control.get("spell_id", "")) == "spell_hold_person" and String(choice_control.get("category", "")) == "control" and String(choice_control.get("reason", "")) == "spell_control", "decision: generic control chosen first for uncontrolled enemy")
	var enemy_controlled: Dictionary = {"id": "e0", "hp": 50, "max_hp": 50, "alive": true, "rpg_conditions": {"condition_paralyzed": {"id": "condition_paralyzed"}}}
	var controlled_enemies: Array[Dictionary] = [enemy_controlled]
	var choice_damage: Dictionary = _decision.choose_rpg_spell(mage, [], controlled_enemies, {"spells": state})
	_check(String(choice_damage.get("spell_id", "")) == "spell_ray_of_frost" and String(choice_damage.get("category", "")) == "damage", "decision: generic damage chosen when target already controlled")
	# Приоритет площади при 2+ врагах на синтетическом состоянии.
	var synthetic_state := {
		"spells": {
			"spell_area_weak": {"id": "spell_area_weak", "name": "Область", "level": 1, "casting_time": "action", "damage_dice": "2d6", "healing_dice": "", "area": true, "area_radius_ft": 10, "condition_target": "", "conditions": [], "condition_ids": [], "pure_control": false},
			"spell_single_strong": {"id": "spell_single_strong", "name": "Одиночное", "level": 1, "casting_time": "action", "damage_dice": "3d8", "healing_dice": "", "area": false, "area_radius_ft": 0, "condition_target": "", "conditions": [], "condition_ids": [], "pure_control": false}
		},
		"slots_remaining": {"1": 2}
	}
	var actor := {"id": "hx", "hp": 50, "max_hp": 50, "alive": true}
	var two_enemies: Array[Dictionary] = [{"id": "e1", "hp": 50, "max_hp": 50, "alive": true}, {"id": "e2", "hp": 50, "max_hp": 50, "alive": true}]
	var area_choice: Dictionary = _decision.choose_rpg_spell(actor, [], two_enemies, {"spells": synthetic_state})
	_check(String(area_choice.get("spell_id", "")) == "spell_area_weak" and bool(area_choice.get("area", false)), "decision: generic prefers area spell at 2+ enemies")
	var one_enemy: Array[Dictionary] = [{"id": "e1", "hp": 50, "max_hp": 50, "alive": true}]
	var single_choice: Dictionary = _decision.choose_rpg_spell(actor, [], one_enemy, {"spells": synthetic_state})
	_check(String(single_choice.get("spell_id", "")) == "spell_single_strong" and not bool(single_choice.get("area", true)), "decision: generic picks highest damage single-target spell")
	# Обобщённое лечение при ранении (если нет именного заклинания).
	var heal_state := {
		"spells": {
			"spell_generic_heal": {"id": "spell_generic_heal", "name": "Лечение", "level": 1, "casting_time": "action", "damage_dice": "", "healing_dice": "1d8", "area": false, "area_radius_ft": 0, "condition_target": "", "conditions": [], "condition_ids": [], "pure_control": false}
		},
		"slots_remaining": {"1": 1}
	}
	var wounded := {"id": "hx", "hp": 10, "max_hp": 50, "alive": true}
	var heal_choice: Dictionary = _decision.choose_rpg_spell(wounded, [], one_enemy, {"spells": heal_state})
	_check(String(heal_choice.get("spell_id", "")) == "spell_generic_heal" and String(heal_choice.get("category", "")) == "heal", "decision: generic heal spell chosen when wounded")
	var full_hp := {"id": "hx", "hp": 50, "max_hp": 50, "alive": true}
	var no_heal_choice: Dictionary = _decision.choose_rpg_spell(full_hp, [], one_enemy, {"spells": heal_state})
	_check(String(no_heal_choice.get("action", "")) == "none", "decision: full HP generic heal not used")

func _gacha_hero(hero_id: String) -> Dictionary:
	var loader = HeroContentLoader.new()
	var templates: Array = loader.load_hero_templates("res://data/gacha_heroes.json")
	for hero in templates:
		if typeof(hero) == TYPE_DICTIONARY and String((hero as Dictionary).get("id", "")) == hero_id:
			return (hero as Dictionary).duplicate(true)
	return {}

func _test_gacha_reachability() -> void:
	# Расширенные заклинания доступны игроку через призванных героев g103/g104,
	# и обобщённый выбор реально выбирает их в бою.
	var g103 := _gacha_hero("g103")
	var g104 := _gacha_hero("g104")
	_check(not g103.is_empty() and not g104.is_empty(), "gacha: g103/g104 templates loaded")
	if g103.is_empty() or g104.is_empty():
		return
	var g103_spells: Array = (g103["rpg"] as Dictionary).get("known_spells", [])
	_check(g103_spells.has("spell_sacred_flame") and g103_spells.has("spell_inflict_wounds") and g103_spells.has("spell_blindness_deafness"), "gacha: g103 knows expanded support spells")
	var g104_spells: Array = (g104["rpg"] as Dictionary).get("known_spells", [])
	_check(g104_spells.has("spell_ray_of_frost") and g104_spells.has("spell_magic_missile") and g104_spells.has("spell_hold_person"), "gacha: g104 knows expanded mage spells")
	for hero in [g103, g104]:
		var hero_id := String((hero as Dictionary).get("id", ""))
		var validation: Dictionary = _model.validate(hero["rpg"], _catalogs, int(hero.get("level", 1)))
		_check(bool(validation.get("ok", false)), "gacha: %s rpg profile valid with expanded catalogs" % hero_id)
	var one_enemy: Array[Dictionary] = [{"id": "e0", "hp": 100, "max_hp": 100, "alive": true}]
	# g103: щит уже активен, HP полное, 1 враг, ячейки 1 ур. есть -> «Рана» (3d10 > 4d6 «Путеводного луча»).
	var g103_state: Dictionary = _combat.spell_state(g103, _catalogs)
	_check(not g103_state.is_empty(), "gacha: g103 spell state built")
	var g103_actor: Dictionary = g103.duplicate(true)
	g103_actor["hp"] = 50
	g103_actor["max_hp"] = 50
	g103_actor["alive"] = true
	g103_actor["rpg_conditions"] = {"condition_shielded": {"id": "condition_shielded", "remaining_rounds": 10}}
	var g103_choice: Dictionary = _decision.choose_rpg_spell(g103_actor, [], one_enemy, {"spells": g103_state})
	_check(String(g103_choice.get("spell_id", "")) == "spell_inflict_wounds" and String(g103_choice.get("category", "")) == "damage", "gacha: g103 chooses expanded inflict wounds over guiding bolt")
	# g103 без ячеек 1 ур.: «Священное пламя» (заговор) вместо недоступного «Путеводного луча».
	var g103_no_slots: Dictionary = g103_state.duplicate(true)
	g103_no_slots["slots_remaining"] = {"1": 0}
	var g103_cantrip_choice: Dictionary = _decision.choose_rpg_spell(g103_actor, [], one_enemy, {"spells": g103_no_slots})
	_check(String(g103_cantrip_choice.get("spell_id", "")) == "spell_sacred_flame" and String(g103_cantrip_choice.get("category", "")) == "damage", "gacha: g103 falls back to expanded sacred flame cantrip")
	# g104: уровень 1, 1 враг -> «Волшебные стрелы» (3d4+3 > 1d10 «Уголька»).
	var g104_state: Dictionary = _combat.spell_state(g104, _catalogs)
	_check(not g104_state.is_empty(), "gacha: g104 spell state built")
	var g104_actor: Dictionary = g104.duplicate(true)
	g104_actor["hp"] = 50
	g104_actor["max_hp"] = 50
	g104_actor["alive"] = true
	var g104_choice: Dictionary = _decision.choose_rpg_spell(g104_actor, [], one_enemy, {"spells": g104_state})
	_check(String(g104_choice.get("spell_id", "")) == "spell_magic_missile" and String(g104_choice.get("category", "")) == "damage", "gacha: g104 chooses expanded magic missile over ember bolt")
	# g104 3 уровня (ячейки 2 ур.): выбран «Оцепенение» (чистый контроль).
	var g104_level3: Dictionary = g104.duplicate(true)
	var level_report: Dictionary = _progression.apply_xp(g104_level3, 900, _catalogs)
	_check(bool(level_report.get("ok", false)) and int(g104_level3.get("level", 0)) == 3, "gacha: g104 leveled to 3")
	g104_level3["hp"] = 50
	g104_level3["max_hp"] = 50
	g104_level3["alive"] = true
	var g104_level3_state: Dictionary = _combat.spell_state(g104_level3, _catalogs)
	var g104_control_choice: Dictionary = _decision.choose_rpg_spell(g104_level3, [], one_enemy, {"spells": g104_level3_state})
	_check(String(g104_control_choice.get("spell_id", "")) == "spell_hold_person" and String(g104_control_choice.get("category", "")) == "control", "gacha: g104 level 3 chooses expanded hold person control")

func _test_formatter_control() -> void:
	var failed: Dictionary = {
		"type": "spell_cast", "spell_id": "spell_hold_person", "spell_name": "Оцепенение",
		"category": "control", "actor": "Маг", "target": "Гоблин", "damage": 0,
		"save_ability": "WIS", "save_roll": 5, "save_modifier": -1, "save_total": 4,
		"save_dc": 13, "saved": false
	}
	var failed_line: String = _formatter.format_battle_event(failed)
	_check(failed_line.contains("применяет «Оцепенение»") and failed_line.contains("Гоблин") and failed_line.contains("провал"), "formatter: control failed save line")
	_check(not failed_line.contains("урона"), "formatter: control line has no damage wording")
	var saved: Dictionary = failed.duplicate(true)
	saved["saved"] = true
	saved["save_roll"] = 18
	saved["save_total"] = 17
	var saved_line: String = _formatter.format_battle_event(saved)
	_check(saved_line.contains("успех") and not saved_line.contains("урон вдвое меньше"), "formatter: control saved line says success without half damage")
	var damage_saved: Dictionary = {
		"type": "spell_cast", "spell_id": "spell_thunderwave", "spell_name": "Громовая волна",
		"category": "damage", "actor": "Маг", "target": "Гоблин", "damage": 5,
		"save_ability": "CON", "save_roll": 18, "save_modifier": 0, "save_total": 18,
		"save_dc": 13, "saved": true
	}
	var damage_line: String = _formatter.format_battle_event(damage_saved)
	_check(damage_line.contains("урон вдвое меньше") and damage_line.contains("получает 5 урона"), "formatter: damage save still reports half damage")
