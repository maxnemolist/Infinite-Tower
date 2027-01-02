extends SceneTree
## Этап N4a (V2.1): пять боевых приказов и объяснимые отказы в автономном бою.
## Домен: BattleOrderService (контракт/отказы), CharacterDecisionService и
## BattleManager (влияние на цель/способности/заклинания/расходники/защиту),
## контракт событий, EncounterResult.order_summary, UI панели приказов (wide и
## compact), E2E: встреча floor_001 → приказы из UI/API → победа → возврат в мир
## без поломки наград/сейва.

const BattleOrderService = preload("res://scripts/domain/combat/battle_order_service.gd")
const BattleManager = preload("res://scripts/combat/battle_manager.gd")
const CharacterDecisionService = preload("res://scripts/domain/character/character_decision_service.gd")
const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const RpgCombatService = preload("res://scripts/domain/rpg/rpg_combat_service.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const EventLogFormatter = preload("res://scripts/presentation/event_log_formatter.gd")
const BattleArena = preload("res://scripts/presentation/ui/battle_arena.gd")
const EncounterContracts = preload("res://scripts/domain/combat/encounter_contracts.gd")

const TEST_DIR := "user://battle_orders_tests"
const SAVE_DIR := TEST_DIR + "/saves"
const UI_SAVE := SAVE_DIR + "/ui_legacy_save.json"
const COMPACT_SAVE := SAVE_DIR + "/compact_save.json"
const E2E_SAVE := SAVE_DIR + "/e2e_save.json"
const PATROL_REF := "floors/floor_001/encounters/encounter_patrol_corridors"
const NEW_GAME_SEED := 424242

var _passed := 0
var _failed := 0
var _catalogs: Dictionary = {}
var _heroes: Array[Dictionary] = []
var _decision := CharacterDecisionService.new()
var _combat := RpgCombatService.new()
var _formatter := EventLogFormatter.new()

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var catalog_loader = RpgCatalogLoader.new()
	_catalogs = catalog_loader.load_all()
	if _catalogs.is_empty():
		printerr("FAIL: unable to load RPG catalogs: %s" % catalog_loader.last_error)
		quit(1)
		return
	var content_loader = HeroContentLoader.new()
	_heroes = content_loader.load_starting_party()
	if _heroes.size() < 4:
		printerr("FAIL: unable to load starting heroes: %s" % content_loader.last_error)
		quit(1)
		return
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	if dir_error != OK and DirAccess.open(SAVE_DIR) == null:
		printerr("FAIL: unable to create test directory %s" % SAVE_DIR)
		quit(1)
		return
	_cleanup()
	_test_order_contract_and_labels()
	_test_refusal_rules_and_rare()
	_test_refusal_hp_critical_and_once_per_battle()
	await _test_legacy_focus_order_adapter()
	_test_focus_target_decision()
	_test_protect_ally_decision()
	_test_hold_position_decision()
	_test_retreat_regroup_decision()
	_test_free_tactics_decision_regression()
	_test_ability_thresholds_by_order()
	_test_spell_and_consumable_thresholds_by_order()
	_test_generic_ability_priority_and_risk()
	_test_battle_focus_target_changes_target()
	_test_battle_protect_ally_guard_and_target()
	_test_battle_protect_ally_heals_earlier()
	_test_battle_hold_position_uses_ability_earlier()
	_test_battle_retreat_regroup_and_signal()
	_test_battle_free_tactics_regression()
	_test_battle_switch_reset_and_prestart()
	_test_battle_unknown_order_and_contract_events()
	_test_battle_determinism_same_seed()
	_test_encounter_result_order_summary()
	_test_audit_edge_cases()
	await _test_ui_wide_orders_and_refusal()
	await _test_ui_compact_orders()
	await _test_world_encounter_e2e()
	_cleanup()
	print("\nBattle orders (N4a) tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_DIR + "/" + String(file_name)))

func _clone_hero(hero_id: String) -> Dictionary:
	for hero in _heroes:
		if String(hero.get("id", "")) == hero_id:
			return hero.duplicate(true)
	return {}

func _make_hero(hero_id: String, hp: int = 100, attack: int = 10, defense: int = 0, life: Variant = null) -> Dictionary:
	var hero := {
		"id": hero_id,
		"name": "Герой %s" % hero_id,
		"hp": hp,
		"max_hp": 100,
		"attack": attack,
		"defense": defense,
		"alive": hp > 0,
	}
	if life != null:
		hero["life"] = life
	return hero

func _hero_with_life(hero_id: String, traits: Dictionary = {}, values: Dictionary = {}, state: Dictionary = {}, relationships: Dictionary = {}) -> Dictionary:
	var model = CharacterLifeModel.new()
	var life: Dictionary = model.default_life()
	for key in traits.keys():
		(life["personality"]["traits"] as Dictionary)[key] = int(traits[key])
	for key in values.keys():
		(life["personality"]["values"] as Dictionary)[key] = int(values[key])
	for key in state.keys():
		(life["state"] as Dictionary)[key] = int(state[key])
	life["relationships"] = relationships.duplicate(true)
	return _make_hero(hero_id, 100, 10, 0, life)

func _make_enemy(enemy_id: String, hp: int, attack: int, defense: int = 0, name: String = "") -> Dictionary:
	return {
		"id": enemy_id,
		"name": name if not name.is_empty() else "Враг %s" % enemy_id,
		"hp": hp,
		"max_hp": hp,
		"attack": attack,
		"defense": defense,
		"alive": hp > 0,
	}

func _order_rules(overrides: Dictionary = {}) -> Dictionary:
	var rules := {
		"turn_interval": 0.85,
		"max_advance_delta": 1.0,
		"max_rounds_per_advance": 4,
		"hero_damage_spread": 0,
		"enemy_damage_spread": 0,
		"enemy_count_base": 1,
		"enemy_count_floor_divisor": 100,
		"enemy_count_max": 1,
		"enemy_hp_base": 100,
		"enemy_hp_per_floor": 0,
		"enemy_hp_per_index": 0,
		"enemy_attack_base": 0,
		"enemy_attack_per_floor": 0,
		"enemy_defense_base": 0,
		"enemy_defense_per_floor": 0,
		"enemy_names": ["Манекен"],
		"rpg_abilities_enabled": false,
		"rpg_equipment_enabled": false,
		"rpg_consumables_enabled": false,
		"rpg_critical_enabled": false,
		"rpg_spells_enabled": false,
		"rpg_attack_rolls_enabled": false,
		"rpg_conditions_enabled": false,
	}
	for key in overrides.keys():
		rules[key] = overrides[key]
	return rules

func _setup_battle(party: Array[Dictionary], roster: Array, seed_value: int = 7, rules_overrides: Dictionary = {}, catalogs: Dictionary = {}) -> Dictionary:
	var battle = BattleManager.new(seed_value)
	battle.setup(party, 1, _order_rules(rules_overrides), catalogs, roster)
	var events: Array = []
	battle.battle_event.connect(func(event: Dictionary) -> void:
		events.append(event.duplicate(true))
	)
	return {"battle": battle, "events": events}

func _events_of_type(events: Array, event_type: String) -> Array:
	var result: Array = []
	for event in events:
		if typeof(event) == TYPE_DICTIONARY and String((event as Dictionary).get("type", "")) == event_type:
			result.append(event)
	return result

# --- 1. Контракт и метки ------------------------------------------------------

func _test_order_contract_and_labels() -> void:
	_check(BattleOrderService.ORDER_IDS.size() == 5, "contract: five order types")
	for order_id in ["focus_target", "protect_ally", "hold_position", "retreat_regroup", "free_tactics"]:
		_check(BattleOrderService.ORDER_IDS.has(order_id), "contract: id %s present" % order_id)
		_check(not BattleOrderService.order_name(order_id).is_empty(), "contract: name for %s" % order_id)
		_check(not BattleOrderService.order_explanation(order_id).is_empty(), "contract: explanation for %s" % order_id)
	_check(BattleOrderService.normalize_order_id("focus_order") == "focus_target", "contract: legacy alias focus_order → focus_target")
	_check(BattleOrderService.normalize_order_id("focus") == "focus_target", "contract: alias focus")
	_check(BattleOrderService.normalize_order_id("reset") == "free_tactics", "contract: alias reset → free_tactics")
	_check(BattleOrderService.normalize_order_id("nonsense") == "", "contract: unknown id rejected")
	_check(BattleOrderService.target_kind("focus_target") == "enemy", "contract: focus target kind enemy")
	_check(BattleOrderService.target_kind("protect_ally") == "ally", "contract: protect target kind ally")
	_check(BattleOrderService.target_kind("hold_position") == "", "contract: hold has no target kind")
	_check(BattleOrderService.ORDER_NAMES["focus_target"] == "Атаковать приоритетную цель", "contract: ru name focus")
	_check(BattleOrderService.ORDER_NAMES["protect_ally"] == "Защищать союзника", "contract: ru name protect")
	_check(BattleOrderService.ORDER_NAMES["hold_position"] == "Удерживать позицию", "contract: ru name hold")
	_check(BattleOrderService.ORDER_NAMES["retreat_regroup"] == "Отступить и перегруппироваться", "contract: ru name retreat")
	_check(BattleOrderService.ORDER_NAMES["free_tactics"] == "Свободная тактика", "contract: ru name free")
	var hero := _make_hero("hx")
	var unknown: Dictionary = BattleOrderService.evaluate_order(hero, "nonsense", {})
	_check(not bool(unknown.get("accepted", true)) and not bool(unknown.get("refused", true)) and String(unknown.get("reason", "")) == "unknown_order", "contract: evaluate unknown order")
	var free: Dictionary = BattleOrderService.evaluate_order(hero, "free_tactics", {})
	_check(bool(free.get("accepted", false)) and not bool(free.get("refused", true)) and String(free.get("reason", "")) == "free_tactics", "contract: free tactics accepted")
	# Форматтер/арена: новые события приказов.
	var issued_line: String = _formatter.format_battle_event({"type": "order_issued", "order_id": "hold_position", "order_name": "Удерживать позицию", "explanation": "Держать оборону."})
	_check(issued_line.contains("Приказ:") and issued_line.contains("Удерживать позицию"), "formatter: order_issued line")
	var refused_line: String = _formatter.format_battle_event({"type": "order_refused", "hero_name": "Марк", "order_name": "Отступить и перегруппироваться", "reason": "no_abandon_allies", "explanation": "Не бросает союзника в опасности."})
	_check(refused_line.contains("Марк") and refused_line.contains("отказывается") and refused_line.contains("Не бросает союзника"), "formatter: order_refused line")
	_check(refused_line.to_lower().contains("не бросает союзника"), "formatter: refusal reason label")
	var intent_line: String = _formatter.format_battle_event({"type": "intent_decided", "hero_name": "Марк", "order_name": "Защищать союзника", "target_name": "Аня", "explanation": "Приказ принят: прикрывать союзника."})
	_check(intent_line.contains("Марк") and intent_line.contains("принимает приказ") and intent_line.contains("Аня"), "formatter: intent_decided line")
	_check(_formatter.decision_reason_label("order_protect_ally").contains("защищает"), "formatter: decision reason order_protect_ally")
	_check(_formatter.decision_reason_label("order_hold_position").contains("удерживает"), "formatter: decision reason order_hold_position")
	_check(_formatter.decision_reason_label("order_retreat_regroup").contains("отходит"), "formatter: decision reason order_retreat_regroup")
	_check(_formatter.order_refusal_reason_label("too_reckless").contains("неосторожен"), "formatter: refusal label too_reckless")
	var arena = BattleArena.new()
	root.add_child(arena)
	var arena_issued: Dictionary = arena.play_event({"type": "order_issued", "order_id": "focus_target", "order_name": "Атаковать приоритетную цель"})
	_check(String(arena_issued.get("effect", "")) == "order", "arena: order_issued effect order")
	var arena_refused: Dictionary = arena.play_event({"type": "order_refused", "hero_id": "h004", "hero_name": "Марк", "reason": "no_abandon_allies", "explanation": "Не бросает союзника в опасности."})
	_check(String(arena_refused.get("effect", "")) == "refusal", "arena: order_refused effect refusal")
	arena.queue_free()

# --- 2. Объяснимые отказы (домен) --------------------------------------------

func _test_refusal_rules_and_rare() -> void:
	var ally_full := _make_hero("ally", 100)
	# retreat_regroup: преданный герой не бросает союзника.
	var devoted := _hero_with_life("devoted", {}, {"loyalty": 75, "mutual_aid": 85})
	var retreat_refused: Dictionary = BattleOrderService.evaluate_order(devoted, "retreat_regroup", {"allies": [devoted, ally_full]})
	_check(bool(retreat_refused.get("refused", false)) and not bool(retreat_refused.get("accepted", true)), "refusal retreat: devoted refuses with living ally")
	_check(String(retreat_refused.get("reason", "")) == "no_abandon_allies", "refusal retreat: reason no_abandon_allies")
	_check(String(retreat_refused.get("explanation", "")).contains("Не бросает союзника"), "refusal retreat: explanation explains")
	_check(typeof(retreat_refused.get("score_factors", null)) == TYPE_DICTIONARY and int((retreat_refused["score_factors"] as Dictionary).get("devotion", 0)) >= 65, "refusal retreat: score_factors devotion")
	var retreat_alone: Dictionary = BattleOrderService.evaluate_order(devoted, "retreat_regroup", {"allies": [devoted]})
	_check(bool(retreat_alone.get("accepted", false)) and not bool(retreat_alone.get("refused", false)), "refusal retreat: alone accepts (nobody to abandon)")
	var loyal_70 := _hero_with_life("loyal70", {}, {"loyalty": 70, "mutual_aid": 50})
	var ally_wounded := _make_hero("ally", 30)
	_check(bool(BattleOrderService.evaluate_order(loyal_70, "retreat_regroup", {"allies": [loyal_70, ally_full]}).get("accepted", false)), "refusal retreat: loyalty 70 accepts with healthy ally")
	_check(bool(BattleOrderService.evaluate_order(loyal_70, "retreat_regroup", {"allies": [loyal_70, _make_hero("ally", 50)]}).get("accepted", false)), "refusal retreat: moderately wounded ally (50%) is not enough (rare refusals)")
	_check(bool(BattleOrderService.evaluate_order(loyal_70, "retreat_regroup", {"allies": [loyal_70, ally_wounded]}).get("refused", false)), "refusal retreat: loyalty 70 refuses with heavily wounded ally (<40%)")
	var neutral := _make_hero("neutral")
	_check(bool(BattleOrderService.evaluate_order(neutral, "retreat_regroup", {"allies": [neutral, ally_full]}).get("accepted", false)), "refusal retreat: neutral hero accepts")
	# hold_position: безрассудный решителен — не хочет отсиживаться.
	var reckless := _hero_with_life("reckless", {"caution": 15, "ambition": 80})
	var hold_refused: Dictionary = BattleOrderService.evaluate_order(reckless, "hold_position", {})
	_check(bool(hold_refused.get("refused", false)) and String(hold_refused.get("reason", "")) == "too_reckless", "refusal hold: reckless refuses too_reckless")
	_check(String(hold_refused.get("explanation", "")).contains("неосторожен"), "refusal hold: explanation")
	var cautious := _hero_with_life("cautious", {"caution": 80, "ambition": 20})
	_check(bool(BattleOrderService.evaluate_order(cautious, "hold_position", {}).get("accepted", false)), "refusal hold: cautious accepts")
	# focus_target: слишком независимый и недоверчивый.
	var independent := _hero_with_life("indep", {"independence": 90, "discipline": 20}, {}, {"trust_in_commander": 20})
	var focus_refused: Dictionary = BattleOrderService.evaluate_order(independent, "focus_target", {})
	_check(bool(focus_refused.get("refused", false)) and String(focus_refused.get("reason", "")) == "distrusts_command", "refusal focus: independent/distrusting refuses")
	_check(String(focus_refused.get("explanation", "")).contains("не доверяет приказу"), "refusal focus: explanation")
	var disciplined := _hero_with_life("disc", {"independence": 40, "discipline": 90}, {}, {"trust_in_commander": 70})
	_check(bool(BattleOrderService.evaluate_order(disciplined, "focus_target", {}).get("accepted", false)), "refusal focus: disciplined accepts")
	# protect_ally: недоверие к конкретному союзнику.
	var distrustful := _hero_with_life("distrust", {"empathy": 20}, {"loyalty": 30}, {}, {"ally": {"trust": 10, "respect": 20, "affection": 10, "rivalry": 40, "tension": 80, "gratitude": 0}})
	var protect_refused: Dictionary = BattleOrderService.evaluate_order(distrustful, "protect_ally", {"target_id": "ally"})
	_check(bool(protect_refused.get("refused", false)) and String(protect_refused.get("reason", "")) == "distrusts_ally", "refusal protect: distrusts_ally")
	_check(String(protect_refused.get("explanation", "")).contains("Не доверяет"), "refusal protect: explanation")
	_check(int((protect_refused.get("score_factors", {}) as Dictionary).get("target_trust", -1)) == 10, "refusal protect: score_factors trust")
	_check(bool(BattleOrderService.evaluate_order(distrustful, "protect_ally", {"target_id": "other"}).get("accepted", false)), "refusal protect: no relationship accepts")
	_check(bool(BattleOrderService.evaluate_order(distrustful, "protect_ally", {"target_id": "distrust"}).get("accepted", false)), "refusal protect: self target accepts")
	# Герой без life (fallback) — приказы принимаются, отказов нет.
	var no_life := _make_hero("nolife")
	for order_id in ["focus_target", "protect_ally", "hold_position", "retreat_regroup", "free_tactics"]:
		var eval_no_life: Dictionary = BattleOrderService.evaluate_order(no_life, order_id, {"allies": [no_life, ally_full], "target_id": "ally"})
		_check(bool(eval_no_life.get("accepted", false)) and not bool(eval_no_life.get("refused", true)), "refusal fallback: no-life hero accepts %s" % order_id)
	# Детерминизм: повторная оценка даёт идентичный результат.
	var first_eval: String = JSON.stringify(BattleOrderService.evaluate_order(devoted, "retreat_regroup", {"allies": [devoted, ally_full]}))
	var deterministic := true
	for _i in range(5):
		if JSON.stringify(BattleOrderService.evaluate_order(devoted, "retreat_regroup", {"allies": [devoted, ally_full]})) != first_eval:
			deterministic = false
	_check(deterministic, "refusal: deterministic repeated evaluation")
	# Редкость: обычные герои не отказывают на пустом месте.
	var h001 := _clone_hero("h001")
	var h002 := _clone_hero("h002")
	var h003 := _clone_hero("h003")
	_check(bool(BattleOrderService.evaluate_order(h001, "retreat_regroup", {"allies": [h001, ally_full]}).get("accepted", false)), "refusal rare: h001 accepts retreat at full ally")
	_check(bool(BattleOrderService.evaluate_order(h002, "hold_position", {}).get("accepted", false)), "refusal rare: h002 accepts hold")
	_check(bool(BattleOrderService.evaluate_order(h003, "focus_target", {}).get("accepted", false)), "refusal rare: h003 accepts focus")
	_check(bool(BattleOrderService.evaluate_order(h003, "protect_ally", {"target_id": "h001"}).get("accepted", false)), "refusal rare: h003 accepts protect")

func _test_refusal_hp_critical_and_once_per_battle() -> void:
	var ally_full := _make_hero("ally", 100)
	var devoted := _hero_with_life("devoted", {}, {"loyalty": 80, "mutual_aid": 85})
	# HP < 20%: критическое состояние — приказ исполняется без отказа.
	var critical_hero: Dictionary = devoted.duplicate(true)
	critical_hero["hp"] = 19
	var critical_eval: Dictionary = BattleOrderService.evaluate_order(critical_hero, "retreat_regroup", {"allies": [critical_hero, ally_full]})
	_check(bool(critical_eval.get("accepted", false)) and not bool(critical_eval.get("refused", true)) and String(critical_eval.get("reason", "")) == "critical_hp", "hp<20: order executed despite devotion (reason critical_hp)")
	_check(int((critical_eval.get("score_factors", {}) as Dictionary).get("critical_hp", 0)) == 1, "hp<20: score_factors marks critical")
	# Ровно 20% — ещё не критическое состояние (порог строго < 20%).
	var boundary_hero: Dictionary = devoted.duplicate(true)
	boundary_hero["hp"] = 20
	var boundary_eval: Dictionary = BattleOrderService.evaluate_order(boundary_hero, "retreat_regroup", {"allies": [boundary_hero, ally_full]})
	_check(bool(boundary_eval.get("refused", false)), "hp=20%: not critical, devotion refusal still applies")
	# После отказа герой принимает приказ (не чаще 1 отказа за бой).
	var accepted_after: Dictionary = BattleOrderService.evaluate_order(devoted, "retreat_regroup", {"allies": [devoted, ally_full], "hero_already_refused": true})
	_check(bool(accepted_after.get("accepted", false)) and not bool(accepted_after.get("refused", true)) and String(accepted_after.get("reason", "")) == "already_refused", "refusal: already refused hero accepts next order")
	# Бой: h004 отказывает retreat_regroup один раз, затем принимает другие приказы.
	var h004 := _clone_hero("h004")
	var h001 := _clone_hero("h001")
	var setup: Dictionary = _setup_battle([h004, h001], [{"id": "e0", "name": "Манекен", "hp": 500, "max_hp": 500, "attack": 0, "defense": 0}], 11)
	var battle = setup["battle"]
	var events: Array = setup["events"]
	battle.start()
	var first: Dictionary = battle.issue_order("retreat_regroup")
	_check(bool(first.get("ok", false)) and (first.get("refusals", []) as Array).size() == 1, "battle refusal: h004 refuses retreat")
	var refused_events_first := _events_of_type(events, "order_refused")
	_check(refused_events_first.size() == 1, "battle refusal: one order_refused event")
	if refused_events_first.size() == 1:
		var refused_event: Dictionary = refused_events_first[0]
		_check(String(refused_event.get("hero_id", "")) == "h004", "battle refusal: hero_id h004")
		_check(String(refused_event.get("order", "")) == "retreat_regroup", "battle refusal: order field")
		_check(String(refused_event.get("reason", "")) == "no_abandon_allies", "battle refusal: reason")
		_check(not String(refused_event.get("explanation", "")).is_empty(), "battle refusal: explanation")
		_check(typeof(refused_event.get("score_factors", null)) == TYPE_DICTIONARY, "battle refusal: score_factors")
		_check(refused_event.has("target_id") and refused_event.has("target_name"), "battle refusal: target fields present")
	var accepted_events_first := _events_of_type(events, "intent_decided")
	_check(accepted_events_first.size() == 1 and String((accepted_events_first[0] as Dictionary).get("hero_id", "")) == "h001", "battle refusal: other hero accepted intent_decided")
	# Повторный retreat (новый экземпляр приказа): h004 теперь принимает.
	var second: Dictionary = battle.issue_order("retreat_regroup")
	_check(bool(second.get("ok", false)) and (second.get("refusals", []) as Array).is_empty(), "battle refusal: repeat order accepted (no second refusal)")
	battle.issue_order("hold_position")
	battle.issue_order("focus_target")
	battle.issue_order("protect_ally", {"target_id": "h001"})
	battle.issue_order("retreat_regroup")
	_check(_events_of_type(events, "order_refused").size() == 1, "battle refusal: at most one refusal per hero per battle")
	_check(battle.get_order_refusals().size() == 1 and battle.get_order_refusals().has("h004"), "battle refusal: refusal map has only h004")
	_check(int(battle.get_order_summary().get("refusals", []).size()) == 1, "battle refusal: summary refusals size 1")
	# h004 не следует отклонённому приказу: его контекст решений — свободная тактика.
	battle.issue_order("retreat_regroup")
	# Первый экземпляр уже заменён; проверяем на новом бою, что отказ действует только на свой экземпляр.
	var setup2: Dictionary = _setup_battle([h004, h001], [{"id": "e0", "name": "Манекен", "hp": 500, "max_hp": 500, "attack": 0, "defense": 0}], 11)
	var battle2 = setup2["battle"]
	battle2.start()
	battle2.issue_order("retreat_regroup")
	var h004_refused_ctx: Dictionary = battle2._hero_order_context(battle2.party[0])
	_check(h004_refused_ctx.is_empty(), "battle refusal: refused hero falls back to free tactics context")
	var h001_ctx: Dictionary = battle2._hero_order_context(battle2.party[1])
	_check(String(h001_ctx.get("id", "")) == "retreat_regroup", "battle refusal: accepting hero follows order context")
	battle2.issue_order("hold_position")
	var h004_new_ctx: Dictionary = battle2._hero_order_context(battle2.party[0])
	_check(String(h004_new_ctx.get("id", "")) == "hold_position", "battle refusal: new order accepted by previously refused hero")
	# HP<20% в бою: h004 исполняет retreat даже при живом союзнике.
	var setup3: Dictionary = _setup_battle([h004, h001], [{"id": "e0", "name": "Манекен", "hp": 500, "max_hp": 500, "attack": 0, "defense": 0}], 11)
	var battle3 = setup3["battle"]
	battle3.start()
	battle3.party[0]["hp"] = 5
	var low: Dictionary = battle3.issue_order("retreat_regroup")
	_check(bool(low.get("ok", false)), "battle refusal: hp<20% order issued")
	var h004_refused_low := false
	for raw_refusal in (low.get("refusals", []) as Array):
		if String((raw_refusal as Dictionary).get("hero_id", "")) == "h004":
			h004_refused_low = true
	_check(not h004_refused_low, "battle refusal: hp<20% h004 executes retreat (no refusal)")
	var low_intents := _events_of_type(setup3["events"], "intent_decided")
	var found_low_critical := false
	for intent in low_intents:
		if String((intent as Dictionary).get("hero_id", "")) == "h004" and String((intent as Dictionary).get("reason", "")) == "critical_hp":
			found_low_critical = true
	_check(found_low_critical, "battle refusal: h004 intent reason critical_hp")

# --- 3. Legacy focus_order адаптер --------------------------------------------

func _test_legacy_focus_order_adapter() -> void:
	var h001 := _make_hero("h001", 100, 1000, 0)
	var party: Array[Dictionary] = [h001]
	var roster: Array = [
		{"id": "e0", "name": "Первый", "hp": 500, "max_hp": 500, "attack": 0, "defense": 0},
		{"id": "e1", "name": "Второй", "hp": 500, "max_hp": 500, "attack": 0, "defense": 0},
	]
	var setup: Dictionary = _setup_battle(party, roster, 11)
	var battle = setup["battle"]
	var events: Array = setup["events"]
	battle.start()
	battle.issue_focus_order()
	_check(battle.focus_order, "legacy: issue_focus_order sets focus_order")
	_check(String(battle.active_order.get("id", "")) == "focus_target", "legacy: adapter activates focus_target order")
	_check(_events_of_type(events, "focus_order").size() == 1, "legacy: focus_order event emitted once")
	_check(_events_of_type(events, "order_issued").size() == 1, "legacy: order_issued emitted")
	_check(String(battle.get_active_order_view().get("order_id", "")) == "focus_target", "legacy: active order view focus_target")
	battle.advance(0.9)
	var attacks := _events_of_type(events, "hero_attack")
	_check(not attacks.is_empty() and String((attacks[0] as Dictionary).get("decision_reason", "")) == "commander_focus_order", "legacy: decision reason commander_focus_order")
	_check(String((attacks[0] as Dictionary).get("order_id", "")) == "focus_target", "legacy: decision event carries order_id focus_target")
	_check(String((attacks[0] as Dictionary).get("target_id", "")) == "e0", "legacy: first living target attacked")
	# Сброс при setup/start и смена приказа снимает legacy-флаг.
	battle.issue_order("hold_position")
	_check(not battle.focus_order, "legacy: switching order clears focus_order")
	battle.focus_order = true
	battle.setup(party, 1, _order_rules())
	_check(not battle.focus_order and String(battle.active_order.get("id", "")) == "free_tactics", "legacy: setup resets order state")

# --- 4. Решения (CharacterDecisionService) ------------------------------------

func _test_focus_target_decision() -> void:
	var hero := _make_hero("hero", 100, 10)
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 10, 2, 0, "Слабак"),
		_make_enemy("e1", 100, 12, 0, "Громила"),
	]
	var allies: Array[Dictionary] = [hero]
	var baseline: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {})
	_check(String(baseline.get("target_id", "")) == "e0", "decide focus: baseline finishes weak enemy")
	var explicit: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {"order": {"id": "focus_target", "target_id": "e1"}})
	_check(String(explicit.get("target_id", "")) == "e1", "decide focus: explicit target overrides decision")
	_check(String(explicit.get("reason", "")) == "commander_focus_order", "decide focus: reason commander_focus_order")
	_check(is_equal_approx(float(explicit.get("score", 0.0)), 100.0), "decide focus: fixed score 100")
	_check(String(explicit.get("order_id", "")) == "focus_target", "decide focus: order_id exposed")
	_check(String(explicit.get("explanation", "")).contains("Громила"), "decide focus: explanation names target")
	var auto: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {"order": {"id": "focus_target", "target_id": ""}})
	_check(String(auto.get("target_id", "")) == "e0", "decide focus: auto picks first living enemy")
	var dead_target: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {"order": {"id": "focus_target", "target_id": "dead"}})
	_check(String(dead_target.get("target_id", "")) == "e0", "decide focus: missing target falls back to first living")
	var legacy: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {"focus_order": true})
	_check(String(legacy.get("target_id", "")) == "e0" and String(legacy.get("reason", "")) == "commander_focus_order", "decide focus: legacy focus_order context compatible")

func _test_protect_ally_decision() -> void:
	var hero := _make_hero("hero", 100, 10)
	var weak_ally := _make_hero("ally", 20)
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 10, 2, 0, "Слабак"),
		_make_enemy("e1", 100, 12, 0, "Громила"),
	]
	var allies: Array[Dictionary] = [hero, weak_ally]
	var baseline: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {})
	_check(String(baseline.get("target_id", "")) == "e0", "decide protect: baseline finishes weak enemy")
	var protected: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {"order": {"id": "protect_ally", "target_id": "ally"}})
	_check(String(protected.get("target_id", "")) == "e1", "decide protect: prioritizes threat to protected ally")
	_check(String(protected.get("reason", "")) == "order_protect_ally", "decide protect: reason order_protect_ally")
	_check(String(protected.get("order_target_id", "")) == "ally", "decide protect: order_target_id carried")
	var components: Dictionary = protected.get("components", {})
	_check(float(components.get("order", 0.0)) > 0.0 and float(components.get("total", 0.0)) > float(baseline.get("score", 0.0)), "decide protect: order component adds to total")
	var auto: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {"order": {"id": "protect_ally", "target_id": ""}})
	_check(String(auto.get("target_id", "")) == "e1" and String(auto.get("order_target_id", "")) == "ally", "decide protect: auto resolves most vulnerable ally")
	_check(String(protected.get("explanation", "")).contains("Защищать союзника"), "decide protect: explanation mentions order")

func _test_hold_position_decision() -> void:
	var hero := _make_hero("hero", 100, 10)
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 100, 12, 0, "Громила"),
		_make_enemy("e1", 100, 1, 0, "Тихоня"),
	]
	var allies: Array[Dictionary] = [hero]
	var baseline: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {})
	_check(String(baseline.get("target_id", "")) == "e0", "decide hold: baseline targets biggest threat")
	var held: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {"order": {"id": "hold_position", "target_id": ""}})
	_check(String(held.get("target_id", "")) == "e1", "decide hold: cautious target avoids high threat")
	_check(String(held.get("reason", "")) == "order_hold_position", "decide hold: reason order_hold_position")
	_check(String(held.get("order_id", "")) == "hold_position", "decide hold: order_id exposed")

func _test_retreat_regroup_decision() -> void:
	var hero := _make_hero("hero", 100, 10)
	var weak_ally := _make_hero("ally", 20)
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 10, 2, 0, "Слабак"),
		_make_enemy("e1", 100, 12, 0, "Громила"),
	]
	var allies: Array[Dictionary] = [hero, weak_ally]
	var baseline: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {})
	_check(String(baseline.get("target_id", "")) == "e0", "decide retreat: baseline finishes weak enemy")
	var retreated: Dictionary = _decision.choose_attack_target(hero, allies, enemies, {"order": {"id": "retreat_regroup", "target_id": ""}})
	_check(String(retreated.get("target_id", "")) == "e1", "decide retreat: removes main threat for survival")
	_check(String(retreated.get("reason", "")) == "order_retreat_regroup", "decide retreat: reason order_retreat_regroup")
	_check(String(retreated.get("order_id", "")) == "retreat_regroup", "decide retreat: order_id exposed")
	var no_wounded_allies: Array[Dictionary] = [hero]
	var solo_retreat: Dictionary = _decision.choose_attack_target(hero, no_wounded_allies, enemies, {"order": {"id": "retreat_regroup", "target_id": ""}})
	_check(String(solo_retreat.get("target_id", "")) == "e1", "decide retreat: solo still targets main threat")

func _test_free_tactics_decision_regression() -> void:
	var hero := _make_hero("hero", 100, 10)
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 10, 2, 0, "Слабак"),
		_make_enemy("e1", 100, 12, 0, "Громила"),
	]
	var allies: Array[Dictionary] = [hero]
	var no_order: String = JSON.stringify(_decision.choose_attack_target(hero, allies, enemies, {}))
	var free_explicit: String = JSON.stringify(_decision.choose_attack_target(hero, allies, enemies, {"order": {"id": "free_tactics", "target_id": ""}}))
	_check(no_order == free_explicit, "decide free: explicit free_tactics equals no-order behavior")

func _test_ability_thresholds_by_order() -> void:
	var enemies: Array[Dictionary] = [_make_enemy("e0", 1000, 0)]
	var abilities := {
		"ability_mending_prayer": {
			"id": "ability_mending_prayer", "name": "Молитва восстановления", "activation": "action",
			"uses_remaining": 1, "effects": [{"type": "heal", "value": "1d4"}]
		},
		"ability_second_wind": {
			"id": "ability_second_wind", "name": "Второе дыхание", "activation": "bonus_action",
			"uses_remaining": 1, "effects": [{"type": "heal", "value": "1d10"}]
		},
	}
	var actor := _make_hero("hero", 60, 10)
	var baseline: Dictionary = _decision.choose_rpg_ability(actor, [], enemies, {"abilities": abilities})
	_check(String(baseline.get("action", "")) == "none", "ability threshold: at 60%% hp free tactics does not heal")
	for order_id in ["protect_ally", "hold_position", "retreat_regroup"]:
		var decided: Dictionary = _decision.choose_rpg_ability(actor, [], enemies, {"abilities": abilities, "order": {"id": order_id, "target_id": ""}})
		_check(String(decided.get("action", "")) == "ability" and String(decided.get("ability_id", "")) == "ability_second_wind", "ability threshold: %s heals at 60%%" % order_id)
		_check(String(decided.get("order_id", "")) == order_id, "ability threshold: %s tags order_id" % order_id)
	var focus_decided: Dictionary = _decision.choose_rpg_ability(actor, [], enemies, {"abilities": abilities, "order": {"id": "focus_target", "target_id": ""}})
	_check(String(focus_decided.get("action", "")) == "none", "ability threshold: focus_target keeps default heal threshold")
	# Явный context override важнее приказа.
	var override_decided: Dictionary = _decision.choose_rpg_ability(actor, [], enemies, {"abilities": abilities, "order": {"id": "retreat_regroup", "target_id": ""}, "heal_threshold": 0.3, "second_wind_threshold": 0.3})
	_check(String(override_decided.get("action", "")) == "none", "ability threshold: explicit override beats order threshold")

func _test_spell_and_consumable_thresholds_by_order() -> void:
	var enemies: Array[Dictionary] = [_make_enemy("e0", 1000, 0)]
	var actor := _make_hero("hero", 60, 10)
	var consumables := {
		"item_restoration_draught": {
			"id": "item_restoration_draught", "name": "Настой восстановления",
			"heal_dice": "2d4+2", "quantity": 1, "quantity_remaining": 1
		}
	}
	var consumable_free: Dictionary = _decision.choose_rpg_consumable(actor, enemies, {"consumables": consumables})
	_check(String(consumable_free.get("action", "")) == "none", "consumable threshold: free tactics at 60%% does not drink")
	for order_id in ["hold_position", "retreat_regroup"]:
		var consumable_order: Dictionary = _decision.choose_rpg_consumable(actor, enemies, {"consumables": consumables, "order": {"id": order_id, "target_id": ""}})
		_check(String(consumable_order.get("action", "")) == "consumable", "consumable threshold: %s drinks at 60%%" % order_id)
		_check(String(consumable_order.get("order_id", "")) == order_id, "consumable threshold: %s tags order_id" % order_id)
	var protect_consumable: Dictionary = _decision.choose_rpg_consumable(_make_hero("hero", 50, 10), enemies, {"consumables": consumables, "order": {"id": "protect_ally", "target_id": ""}})
	_check(String(protect_consumable.get("action", "")) == "consumable", "consumable threshold: protect_ally drinks at 50%%")
	var spell_state := {
		"spells": {
			"spell_mending_light": {
				"id": "spell_mending_light", "name": "Малый лечащий свет", "level": 1,
				"casting_time": "action", "healing_dice": "1d8", "damage_dice": "",
				"condition_ids": [], "conditions": [], "condition_target": "", "area": false
			}
		},
		"slots_remaining": {"1": 1},
		"slots_max": {"1": 1},
		"casting_modifier": 0,
	}
	var spell_free: Dictionary = _decision.choose_rpg_spell(actor, [], enemies, {"spells": spell_state})
	_check(String(spell_free.get("action", "")) == "none", "spell threshold: free tactics at 60%% does not heal")
	for order_id in ["protect_ally", "hold_position", "retreat_regroup"]:
		var spell_order: Dictionary = _decision.choose_rpg_spell(actor, [], enemies, {"spells": spell_state, "order": {"id": order_id, "target_id": ""}})
		_check(String(spell_order.get("action", "")) == "spell" and String(spell_order.get("spell_id", "")) == "spell_mending_light", "spell threshold: %s heals at 60%%" % order_id)

func _test_generic_ability_priority_and_risk() -> void:
	var enemies: Array[Dictionary] = [_make_enemy("e0", 1000, 0)]
	var control_ability := {
		"id": "ability_control_x", "name": "Оковы", "activation": "action", "uses_remaining": 1,
		"condition_target": "enemy", "condition_ids": ["condition_slowed"],
		"effects": [{"type": "condition_apply", "value": "condition_slowed"}],
		"conditions": [{"id": "condition_slowed", "name": "Замедление", "duration_rounds": 1, "defense_bonus": 0, "attack_advantage": true, "attack_disadvantage": false}]
	}
	var buff_ability := {
		"id": "ability_buff_x", "name": "Стойка", "activation": "action", "uses_remaining": 1,
		"condition_target": "self", "condition_ids": ["condition_shielded"],
		"effects": [{"type": "condition_apply", "value": "condition_shielded"}],
		"conditions": [{"id": "condition_shielded", "name": "Под защитой", "duration_rounds": 1, "defense_bonus": 2, "attack_advantage": false, "attack_disadvantage": false}]
	}
	var both_abilities := {"ability_control_x": control_ability, "ability_buff_x": buff_ability}
	var actor := _make_hero("hero", 100, 10)
	var baseline: Dictionary = _decision.choose_rpg_ability(actor, [], enemies, {"abilities": both_abilities, "conditions_enabled": true})
	_check(String(baseline.get("ability_id", "")) == "ability_control_x", "ability priority: free picks control first")
	for order_id in ["protect_ally", "hold_position", "retreat_regroup"]:
		var defensive: Dictionary = _decision.choose_rpg_ability(actor, [], enemies, {"abilities": both_abilities, "conditions_enabled": true, "order": {"id": order_id, "target_id": ""}})
		_check(String(defensive.get("ability_id", "")) == "ability_buff_x", "ability priority: %s picks self defense buff first" % order_id)
		_check(String(defensive.get("category", "")) == "buff", "ability priority: %s category buff" % order_id)
	# Рискованная способность с ценой HP: при оборонительном приказе не применяется на 40% HP.
	var risky := {
		"id": "ability_risky_x", "name": "Кровавый удар", "activation": "action", "uses_remaining": 1,
		"effects": [{"type": "damage_bonus", "value": "1d6"}, {"type": "self_damage", "amount": 5}]
	}
	var wounded := _make_hero("hero", 40, 10)
	var risky_free: Dictionary = _decision.choose_rpg_ability(wounded, [], enemies, {"abilities": {"ability_risky_x": risky}})
	_check(String(risky_free.get("ability_id", "")) == "ability_risky_x", "ability risk: free uses self-damage ability at 40%% hp")
	var risky_hold: Dictionary = _decision.choose_rpg_ability(wounded, [], enemies, {"abilities": {"ability_risky_x": risky}, "order": {"id": "hold_position", "target_id": ""}})
	_check(String(risky_hold.get("action", "")) == "none", "ability risk: hold_position avoids self-damage ability at 40%% hp")

# --- 5. Бой (BattleManager): влияние приказов --------------------------------

func _test_battle_focus_target_changes_target() -> void:
	var roster: Array = [
		{"id": "e0", "name": "Слабак", "hp": 10, "max_hp": 10, "attack": 2, "defense": 0},
		{"id": "e1", "name": "Громила", "hp": 100, "max_hp": 100, "attack": 12, "defense": 0},
	]
	var party: Array[Dictionary] = [_make_hero("hero", 100, 50)]
	var baseline_data: Dictionary = _setup_battle(party, roster, 13)
	var baseline_battle = baseline_data["battle"]
	baseline_battle.start()
	baseline_battle.advance(0.85)
	var baseline_attacks := _events_of_type(baseline_data["events"], "hero_attack")
	_check(not baseline_attacks.is_empty() and String((baseline_attacks[0] as Dictionary).get("target_id", "")) == "e0", "battle focus: baseline attacks weak enemy")
	var focus_data: Dictionary = _setup_battle(party, roster, 13)
	var focus_battle = focus_data["battle"]
	focus_battle.start()
	var issued: Dictionary = focus_battle.issue_order("focus_target", {"target_id": "e1"})
	_check(bool(issued.get("ok", false)) and String(issued.get("order_id", "")) == "focus_target", "battle focus: order issued")
	_check(focus_battle.focus_order, "battle focus: focus_order legacy flag true")
	var issued_events := _events_of_type(focus_data["events"], "order_issued")
	_check(issued_events.size() == 1 and String((issued_events[0] as Dictionary).get("order", "")) == "focus_target", "battle focus: order_issued event")
	_check(String((issued_events[0] as Dictionary).get("target_id", "")) == "e1", "battle focus: order_issued carries target_id")
	var intents := _events_of_type(focus_data["events"], "intent_decided")
	_check(intents.size() == 1, "battle focus: intent_decided per living hero")
	if intents.size() == 1:
		var intent: Dictionary = intents[0]
		_check(String(intent.get("hero_id", "")) == "hero" and String(intent.get("order", "")) == "focus_target" and String(intent.get("target_id", "")) == "e1", "battle focus: intent hero/order/target")
		_check(not String(intent.get("reason", "")).is_empty() and not String(intent.get("explanation", "")).is_empty() and typeof(intent.get("score_factors", null)) == TYPE_DICTIONARY, "battle focus: intent reason/explanation/score_factors")
	focus_battle.advance(0.85)
	var focus_attacks := _events_of_type(focus_data["events"], "hero_attack")
	_check(not focus_attacks.is_empty(), "battle focus: hero attacked")
	if not focus_attacks.is_empty():
		var attack_event: Dictionary = focus_attacks[0]
		_check(String(attack_event.get("target_id", "")) == "e1", "battle focus: explicit focus target attacked instead of weak")
		_check(String(attack_event.get("decision_reason", "")) == "commander_focus_order", "battle focus: decision reason commander_focus_order")
		_check(String(attack_event.get("order_id", "")) == "focus_target", "battle focus: attack event tagged order_id")
		_check(String(attack_event.get("order_target_id", "")) == "e1", "battle focus: attack event carries order_target_id")
	_check(int(focus_battle.enemies[1].get("hp", 100)) < 100 and int(focus_battle.enemies[0].get("hp", 100)) == 10, "battle focus: target hp changed, weak enemy untouched")

func _test_battle_protect_ally_guard_and_target() -> void:
	var roster: Array = [
		{"id": "e0", "name": "Слабак", "hp": 10, "max_hp": 10, "attack": 2, "defense": 0},
		{"id": "e1", "name": "Громила", "hp": 100, "max_hp": 100, "attack": 12, "defense": 0},
	]
	var party: Array[Dictionary] = [_make_hero("hero", 100, 10), _make_hero("ally", 20, 1)]
	var baseline_data: Dictionary = _setup_battle(party, roster, 17)
	var baseline_battle = baseline_data["battle"]
	baseline_battle.start()
	baseline_battle.advance(0.85)
	var baseline_attacks := _events_of_type(baseline_data["events"], "hero_attack")
	_check(not baseline_attacks.is_empty() and String((baseline_attacks[0] as Dictionary).get("target_id", "")) == "e0", "battle protect: baseline attacks weak enemy")
	var protect_data: Dictionary = _setup_battle(party, roster, 17)
	var protect_battle = protect_data["battle"]
	protect_battle.start()
	var issued: Dictionary = protect_battle.issue_order("protect_ally", {"target_id": "ally"})
	_check(bool(issued.get("ok", false)) and (issued.get("refusals", []) as Array).is_empty(), "battle protect: order issued and accepted")
	_check(protect_battle._protect_ally_guard_bonus(protect_battle.party[1]) == 1, "battle protect: guard bonus +1 on protected ally")
	_check(protect_battle._protect_ally_guard_bonus(protect_battle.party[0]) == 0, "battle protect: protector does not guard self")
	protect_battle.advance(0.85)
	var protect_attacks := _events_of_type(protect_data["events"], "hero_attack")
	var hero_attack_event: Dictionary = {}
	for raw_attack in protect_attacks:
		if String((raw_attack as Dictionary).get("actor_id", "")) == "hero":
			hero_attack_event = raw_attack
	_check(not hero_attack_event.is_empty() and String(hero_attack_event.get("target_id", "")) == "e1", "battle protect: hero attacks threat to protected ally")
	_check(String(hero_attack_event.get("decision_reason", "")) == "order_protect_ally", "battle protect: decision reason order_protect_ally")
	_check(String(hero_attack_event.get("order_id", "")) == "protect_ally" and String(hero_attack_event.get("order_target_id", "")) == "ally", "battle protect: attack event tagged order/target")
	# Guard в фазе врагов: ищем seed, где враг бьёт прикрываемого союзника.
	var guard_seen := false
	for seed_value in range(1, 41):
		var guard_data: Dictionary = _setup_battle(party, [{"id": "e0", "name": "Громила", "hp": 500, "max_hp": 500, "attack": 12, "defense": 0}], seed_value)
		var guard_battle = guard_data["battle"]
		guard_battle.start()
		guard_battle.issue_order("protect_ally", {"target_id": "ally"})
		guard_battle.advance(0.85)
		for raw_event in guard_data["events"]:
			if typeof(raw_event) != TYPE_DICTIONARY:
				continue
			var event: Dictionary = raw_event
			if String(event.get("type", "")) == "enemy_attack" and String(event.get("target_id", "")) == "ally" and int(event.get("guard_bonus", 0)) == 1:
				guard_seen = true
				break
		if guard_seen:
			break
	_check(guard_seen, "battle protect: enemy attack on guarded ally carries guard_bonus 1")
	# Без приказа защиты guard_bonus отсутствует.
	var no_guard_data: Dictionary = _setup_battle(party, [{"id": "e0", "name": "Громила", "hp": 500, "max_hp": 500, "attack": 12, "defense": 0}], 1)
	var no_guard_battle = no_guard_data["battle"]
	no_guard_battle.start()
	no_guard_battle.advance(0.85)
	var any_guard_without_order := false
	for raw_event in no_guard_data["events"]:
		if typeof(raw_event) == TYPE_DICTIONARY and (raw_event as Dictionary).has("guard_bonus"):
			any_guard_without_order = true
	_check(not any_guard_without_order, "battle protect: no guard bonus without protect order")

func _test_battle_protect_ally_heals_earlier() -> void:
	var h004 := _clone_hero("h004")
	var max_hp := int(h004.get("max_hp", 100))
	h004["hp"] = int(round(float(max_hp) * 0.6))
	var roster: Array = [{"id": "e0", "name": "Манекен", "hp": 1000, "max_hp": 1000, "attack": 0, "defense": 0}]
	var rules := {"rpg_abilities_enabled": true}
	var baseline_data: Dictionary = _setup_battle([h004], roster, 21, rules, _catalogs)
	var baseline_battle = baseline_data["battle"]
	baseline_battle.start()
	baseline_battle.advance(0.85)
	_check(_events_of_type(baseline_data["events"], "ability_used").is_empty(), "battle protect heal: free tactics does not heal at 60%%")
	var protect_data: Dictionary = _setup_battle([h004], roster, 21, rules, _catalogs)
	var protect_battle = protect_data["battle"]
	protect_battle.start()
	protect_battle.party[0]["hp"] = int(round(float(max_hp) * 0.6))
	protect_battle.issue_order("protect_ally", {})
	protect_battle.advance(0.85)
	var ability_events := _events_of_type(protect_data["events"], "ability_used")
	_check(ability_events.size() == 1, "battle protect heal: heals at 60%% under protect_ally (threshold 0.65)")
	if ability_events.size() == 1:
		var event: Dictionary = ability_events[0]
		_check(String(event.get("ability_id", "")) == "ability_mending_prayer", "battle protect heal: mending prayer used")
		_check(String(event.get("order_id", "")) == "protect_ally", "battle protect heal: ability event tagged order_id")
		_check(int(protect_battle.party[0].get("hp", 0)) > int(round(float(max_hp) * 0.6)), "battle protect heal: hp restored")

func _test_battle_hold_position_uses_ability_earlier() -> void:
	var h001 := _clone_hero("h001")
	var max_hp := int(h001.get("max_hp", 100))
	var hp_60 := int(round(float(max_hp) * 0.6))
	h001["hp"] = hp_60
	var roster: Array = [{"id": "e0", "name": "Манекен", "hp": 1000, "max_hp": 1000, "attack": 0, "defense": 0}]
	var rules := {"rpg_abilities_enabled": true}
	var baseline_data: Dictionary = _setup_battle([h001], roster, 23, rules, _catalogs)
	var baseline_battle = baseline_data["battle"]
	baseline_battle.start()
	baseline_battle.advance(0.85)
	_check(_events_of_type(baseline_data["events"], "ability_used").is_empty(), "battle hold: free tactics does not heal at 60%%")
	var hold_data: Dictionary = _setup_battle([h001], roster, 23, rules, _catalogs)
	var hold_battle = hold_data["battle"]
	hold_battle.start()
	hold_battle.party[0]["hp"] = hp_60
	var issued: Dictionary = hold_battle.issue_order("hold_position")
	_check(bool(issued.get("ok", false)) and (issued.get("refusals", []) as Array).is_empty(), "battle hold: h001 accepts hold_position")
	hold_battle.advance(0.85)
	var ability_events := _events_of_type(hold_data["events"], "ability_used")
	_check(ability_events.size() == 1 and String((ability_events[0] as Dictionary).get("ability_id", "")) == "ability_second_wind", "battle hold: second wind used earlier at 60%%")
	if ability_events.size() == 1:
		_check(String((ability_events[0] as Dictionary).get("order_id", "")) == "hold_position", "battle hold: ability event tagged order_id")

func _test_battle_retreat_regroup_and_signal() -> void:
	var h004 := _clone_hero("h004")
	var max_hp := int(h004.get("max_hp", 100))
	h004["hp"] = int(round(float(max_hp) * 0.6))
	var roster: Array = [{"id": "e0", "name": "Манекен", "hp": 1000, "max_hp": 1000, "attack": 0, "defense": 0}]
	var rules := {"rpg_abilities_enabled": true}
	var retreat_data: Dictionary = _setup_battle([h004], roster, 29, rules, _catalogs)
	var retreat_battle = retreat_data["battle"]
	retreat_battle.start()
	retreat_battle.party[0]["hp"] = int(round(float(max_hp) * 0.6))
	var issued: Dictionary = retreat_battle.issue_order("retreat_regroup")
	_check(bool(issued.get("ok", false)) and (issued.get("refusals", []) as Array).is_empty(), "battle retreat: solo hero accepts retreat")
	_check(not retreat_battle.is_retreat_signal(), "battle retreat: signal false at healthy party")
	retreat_battle.advance(0.85)
	var ability_events := _events_of_type(retreat_data["events"], "ability_used")
	_check(ability_events.size() == 1 and String((ability_events[0] as Dictionary).get("ability_id", "")) == "ability_mending_prayer", "battle retreat: heals at 60%% (threshold 0.75)")
	if ability_events.size() == 1:
		_check(String((ability_events[0] as Dictionary).get("order_id", "")) == "retreat_regroup", "battle retreat: ability event tagged order_id")
	# Сигнал отступления при тяжёлом положении (средняя доля HP ≤ 40%).
	retreat_battle.party[0]["hp"] = 30
	_check(retreat_battle.is_retreat_signal(), "battle retreat: signal true at low party hp")
	_check(bool(retreat_battle.get_order_summary().get("retreat_signal", false)), "battle retreat: summary carries retreat_signal")
	_check(bool(retreat_battle.get_active_order_view().get("active", false)), "battle retreat: active order view")
	# Сигнал не срабатывает без приказа retreat_regroup.
	retreat_battle.issue_order("hold_position")
	_check(not retreat_battle.is_retreat_signal(), "battle retreat: signal false for non-retreat order")

func _test_battle_free_tactics_regression() -> void:
	var roster: Array = [
		{"id": "e0", "name": "Слабак", "hp": 10, "max_hp": 10, "attack": 2, "defense": 0},
		{"id": "e1", "name": "Громила", "hp": 100, "max_hp": 100, "attack": 12, "defense": 0},
	]
	var party: Array[Dictionary] = [_make_hero("hero", 100, 50), _make_hero("ally", 60, 20)]
	var baseline_data: Dictionary = _setup_battle(party, roster, 31)
	var baseline_battle = baseline_data["battle"]
	baseline_battle.start()
	for _round in range(3):
		baseline_battle.advance(0.85)
	var free_data: Dictionary = _setup_battle(party, roster, 31)
	var free_battle = free_data["battle"]
	free_battle.start()
	free_battle.issue_order("hold_position")
	free_battle.issue_order("retreat_regroup")
	var reset_result: Dictionary = free_battle.issue_order("free_tactics")
	_check(bool(reset_result.get("ok", false)) and String(free_battle.active_order.get("id", "")) == "free_tactics", "battle free: order reset to free_tactics")
	_check(not free_battle.focus_order, "battle free: focus_order false")
	_check(not bool(free_battle.get_active_order_view().get("active", true)), "battle free: active view false")
	for _round in range(3):
		free_battle.advance(0.85)
	var order_types := ["order_issued", "order_refused", "intent_decided", "focus_order"]
	var baseline_events: Array = []
	for event in baseline_data["events"]:
		if not order_types.has(String((event as Dictionary).get("type", ""))):
			baseline_events.append(event)
	var free_events: Array = []
	for event in free_data["events"]:
		if not order_types.has(String((event as Dictionary).get("type", ""))):
			free_events.append(event)
	_check(JSON.stringify(baseline_events) == JSON.stringify(free_events), "battle free: combat events identical to baseline after reset")
	_check(JSON.stringify(baseline_battle.enemies) == JSON.stringify(free_battle.enemies), "battle free: enemies state identical after reset")
	_check(JSON.stringify(baseline_battle.party) == JSON.stringify(free_battle.party), "battle free: party state identical after reset")

func _test_battle_switch_reset_and_prestart() -> void:
	var roster: Array = [{"id": "e0", "name": "Манекен", "hp": 500, "max_hp": 500, "attack": 0, "defense": 0}]
	var party: Array[Dictionary] = [_make_hero("hero", 100, 10)]
	var setup: Dictionary = _setup_battle(party, roster, 37)
	var battle = setup["battle"]
	# Приказ до старта боя (до первого тика) сохраняется после start().
	var pre: Dictionary = battle.issue_order("focus_target", {"target_id": "e0"})
	_check(bool(pre.get("ok", false)), "battle prestart: order issued before start")
	battle.start()
	_check(String(battle.active_order.get("id", "")) == "focus_target" and battle.focus_order, "battle prestart: order persists after start")
	battle.issue_order("protect_ally", {"target_id": "hero"})
	_check(String(battle.active_order.get("id", "")) == "protect_ally" and not battle.focus_order, "battle switch: protect replaces focus")
	battle.issue_order("hold_position")
	_check(String(battle.active_order.get("id", "")) == "hold_position", "battle switch: hold replaces protect")
	battle.issue_order("free_tactics")
	_check(String(battle.active_order.get("id", "")) == "free_tactics" and not bool(battle.get_active_order_view().get("active", true)), "battle switch: free resets")
	battle.issue_order("focus_target")
	_check(battle.focus_order, "battle switch: focus re-issued")
	battle.setup(party, 1, _order_rules(), {}, roster)
	_check(String(battle.active_order.get("id", "")) == "free_tactics" and not battle.focus_order, "battle reset: setup resets active order")
	_check(battle.get_order_history().is_empty() and battle.get_order_refusals().is_empty(), "battle reset: setup clears order history/refusals")

func _test_battle_unknown_order_and_contract_events() -> void:
	var roster: Array = [{"id": "e0", "name": "Манекен", "hp": 500, "max_hp": 500, "attack": 0, "defense": 0}]
	var party: Array[Dictionary] = [_make_hero("hero", 100, 10)]
	var setup: Dictionary = _setup_battle(party, roster, 41)
	var battle = setup["battle"]
	battle.start()
	var before: String = JSON.stringify(battle.active_order)
	var unknown: Dictionary = battle.issue_order("dance")
	_check(not bool(unknown.get("ok", true)) and String(unknown.get("reason", "")) == "unknown_order", "battle unknown: rejected")
	_check(JSON.stringify(battle.active_order) == before, "battle unknown: active order unchanged")
	var unknown_events := _events_of_type(setup["events"], "order_refused")
	_check(unknown_events.size() == 1 and String((unknown_events[0] as Dictionary).get("reason", "")) == "unknown_order", "battle unknown: order_refused event")
	var issued: Dictionary = battle.issue_order("hold_position", {"target_id": "e0"})
	_check(bool(issued.get("ok", false)) and String(issued.get("target_id", "")) == "", "battle contract: non-target order clears target")
	var intent_events := _events_of_type(setup["events"], "intent_decided")
	_check(intent_events.size() == 1, "battle contract: intent event")
	if intent_events.size() == 1:
		var intent: Dictionary = intent_events[0]
		for key in ["hero_id", "order", "order_id", "target_id", "reason", "explanation", "score_factors"]:
			_check(intent.has(key), "battle contract: intent has %s" % key)
	# После завершения боя приказы недоступны.
	for enemy in battle.enemies:
		enemy["hp"] = 0
		enemy["alive"] = false
	battle._check_end()
	var after_finish: Dictionary = battle.issue_order("focus_target")
	_check(not bool(after_finish.get("ok", true)) and String(after_finish.get("reason", "")) == "battle_finished", "battle finished: order rejected")

func _test_battle_determinism_same_seed() -> void:
	var roster: Array = [
		{"id": "e0", "name": "Первый", "hp": 60, "max_hp": 60, "attack": 8, "defense": 1},
		{"id": "e1", "name": "Второй", "hp": 80, "max_hp": 80, "attack": 10, "defense": 1},
	]
	var party: Array[Dictionary] = [_clone_hero("h001"), _clone_hero("h004")]
	var results: Array = []
	for _run in range(2):
		var setup: Dictionary = _setup_battle(party, roster, 43, {"rpg_abilities_enabled": true}, _catalogs)
		var battle = setup["battle"]
		battle.start()
		battle.issue_order("focus_target", {"target_id": "e1"})
		battle.advance(0.85)
		battle.issue_order("hold_position")
		battle.advance(0.85)
		battle.issue_order("retreat_regroup")
		battle.advance(0.85)
		results.append({
			"events": setup["events"],
			"enemies": battle.enemies,
			"party": battle.party,
			"order_summary": battle.get_order_summary(),
			"active_order": battle.active_order,
		})
	_check(JSON.stringify(results[0]) == JSON.stringify(results[1]), "determinism: identical events/state/summary for same seed and orders")
	_check(not (results[0]["events"] as Array).is_empty(), "determinism: events captured")
	_check((results[0]["order_summary"] as Dictionary).get("issued", []).size() == 3, "determinism: three issued orders recorded")
	_check(_events_of_type(results[0]["events"], "hero_attack").size() >= 4, "determinism: combat happened under orders")

func _test_encounter_result_order_summary() -> void:
	var request := EncounterContracts.make_request({
		"request_id": "req1", "encounter_ref": "floors/floor_001/encounters/x", "encounter_id": "x",
		"floor_id": "floor_001", "seed": 5, "party": ["h001"],
		"enemies": [{"id": "e0", "name": "Враг", "hp": 10, "max_hp": 10}],
	})
	var orders: Array = [{"type": "order_issued", "order": "focus_target"}]
	var summary := {"active": {"id": "focus_target"}, "issued": orders, "refusals": [], "retreat_signal": false}
	var result: Dictionary = EncounterContracts.make_result({
		"request": request, "outcome": "victory", "orders": orders, "order_summary": summary,
	})
	_check((result.get("orders", []) as Array).size() == 1, "contract result: orders carried")
	_check(String((result.get("order_summary", {}) as Dictionary).get("active", {}).get("id", "")) == "focus_target", "contract result: order_summary carried")
	var plain: Dictionary = EncounterContracts.make_result({"request": request, "outcome": "victory"})
	_check(typeof(plain.get("order_summary", null)) == TYPE_DICTIONARY and (plain.get("order_summary", {}) as Dictionary).is_empty(), "contract result: order_summary defaults empty")
	_check((plain.get("orders", []) as Array).is_empty(), "contract result: orders defaults empty")
	_check(bool(EncounterContracts.validate_result(result).get("ok", false)), "contract result: validation unaffected")

# --- 6. UI (GameView/Game) ----------------------------------------------------

# Краевые случаи по итогам независимого аудита N4a.
func _test_audit_edge_cases() -> void:
	# critical_hp имеет приоритет над already_refused.
	var devoted := _hero_with_life("devoted", {}, {"loyalty": 80, "mutual_aid": 85})
	var critical_already: Dictionary = devoted.duplicate(true)
	critical_already["hp"] = 10
	var critical_eval: Dictionary = BattleOrderService.evaluate_order(critical_already, "retreat_regroup", {"allies": [critical_already, _make_hero("ally", 100)], "hero_already_refused": true})
	_check(String(critical_eval.get("reason", "")) == "critical_hp" and bool(critical_eval.get("accepted", false)), "audit: critical_hp wins over already_refused")
	# order_target_id у способностей/заклинаний/расходников под приказом.
	var enemies: Array[Dictionary] = [_make_enemy("e0", 1000, 0)]
	var actor := _make_hero("hero", 60, 10)
	var abilities := {
		"ability_mending_prayer": {
			"id": "ability_mending_prayer", "name": "Молитва восстановления", "activation": "action",
			"uses_remaining": 1, "effects": [{"type": "heal", "value": "1d4"}]
		}
	}
	var ability_order: Dictionary = _decision.choose_rpg_ability(actor, [], enemies, {"abilities": abilities, "order": {"id": "protect_ally", "target_id": "ally"}})
	_check(String(ability_order.get("order_id", "")) == "protect_ally" and String(ability_order.get("order_target_id", "")) == "ally", "audit: ability decision carries order_target_id")
	var consumables := {
		"item_restoration_draught": {
			"id": "item_restoration_draught", "name": "Настой", "heal_dice": "2d4+2",
			"quantity": 1, "quantity_remaining": 1
		}
	}
	var wounded_drinker := _make_hero("hero", 50, 10)
	var consumable_order: Dictionary = _decision.choose_rpg_consumable(wounded_drinker, enemies, {"consumables": consumables, "order": {"id": "protect_ally", "target_id": "ally"}})
	_check(String(consumable_order.get("order_id", "")) == "protect_ally" and String(consumable_order.get("order_target_id", "")) == "ally", "audit: consumable decision carries order_target_id")
	var spell_state := {
		"spells": {
			"spell_mending_light": {
				"id": "spell_mending_light", "name": "Малый лечащий свет", "level": 1,
				"casting_time": "action", "healing_dice": "1d8", "damage_dice": "",
				"condition_ids": [], "conditions": [], "condition_target": "", "area": false
			}
		},
		"slots_remaining": {"1": 1}, "slots_max": {"1": 1}, "casting_modifier": 0,
	}
	var spell_order: Dictionary = _decision.choose_rpg_spell(actor, [], enemies, {"spells": spell_state, "order": {"id": "protect_ally", "target_id": "ally"}})
	_check(String(spell_order.get("action", "")) == "spell" and String(spell_order.get("spell_id", "")) == "spell_mending_light", "audit: spell order chooses heal")
	var spell_battle_data: Dictionary = _setup_battle(
		[{"id": "hero", "name": "Герой", "hp": 60, "max_hp": 100, "attack": 10, "defense": 0, "alive": true}],
		[{"id": "e0", "name": "Манекен", "hp": 1000, "max_hp": 1000, "attack": 0, "defense": 0}],
		51,
		{"rpg_spells_enabled": true, "rpg_abilities_enabled": false},
		_catalogs
	)
	var spell_battle = spell_battle_data["battle"]
	spell_battle.party[0]["rpg_spells"] = spell_state.duplicate(true)
	spell_battle.start()
	spell_battle.issue_order("protect_ally", {})
	spell_battle.advance(0.85)
	var spell_events := _events_of_type(spell_battle_data["events"], "spell_cast")
	_check(spell_events.size() == 1, "audit: spell cast under protect order")
	if spell_events.size() == 1:
		_check(String((spell_events[0] as Dictionary).get("order_id", "")) == "protect_ally", "audit: spell_cast event carries order_id")
		_check(String((spell_events[0] as Dictionary).get("order_target_id", "")) == "hero", "audit: spell_cast event carries order_target_id")
	# Невалидный target_id → авто; цель умерла в середине боя → fallback на живую.
	var roster: Array = [
		{"id": "e0", "name": "Первый", "hp": 500, "max_hp": 500, "attack": 0, "defense": 0},
		{"id": "e1", "name": "Второй", "hp": 500, "max_hp": 500, "attack": 0, "defense": 0},
	]
	var fallback_data: Dictionary = _setup_battle([_make_hero("hero", 100, 10)], roster, 53)
	var fallback_battle = fallback_data["battle"]
	fallback_battle.start()
	var invalid_target: Dictionary = fallback_battle.issue_order("focus_target", {"target_id": "no_such_enemy"})
	_check(bool(invalid_target.get("ok", false)) and String(invalid_target.get("target_id", "x")) == "", "audit: invalid focus target falls back to auto")
	var dead_target_order: Dictionary = fallback_battle.issue_order("focus_target", {"target_id": "e1"})
	_check(bool(dead_target_order.get("ok", false)) and String(dead_target_order.get("target_id", "")) == "e1", "audit: explicit live target stored")
	var active_before: Dictionary = fallback_battle.get_active_order_view()
	_check(String(active_before.get("target_id", "")) == "e1" and String(active_before.get("explicit_target_id", "")) == "e1" and not bool(active_before.get("auto", true)), "audit: active view explicit target")
	fallback_battle.enemies[1]["hp"] = 0
	fallback_battle.enemies[1]["alive"] = false
	var active_after: Dictionary = fallback_battle.get_active_order_view()
	_check(String(active_after.get("target_id", "")) == "e0" and String(active_after.get("resolved_target_id", "")) == "e0" and String(active_after.get("explicit_target_id", "")) == "e1" and bool(active_after.get("auto", false)), "audit: dead explicit target resolves to living fallback with consistent id/name")
	_check(String(active_after.get("target_name", "")) == "Первый", "audit: dead target fallback name matches resolved id")
	fallback_battle.advance(0.85)
	var fallback_attacks := _events_of_type(fallback_data["events"], "hero_attack")
	_check(not fallback_attacks.is_empty() and String((fallback_attacks[0] as Dictionary).get("target_id", "")) == "e0", "audit: decisions attack living fallback after explicit target dies")
	# Все герои выбыли: issue_order не падает и не эмитит intent/refusal.
	var dead_party: Array[Dictionary] = [_make_hero("hero", 100, 10)]
	var dead_data: Dictionary = _setup_battle(dead_party, roster, 53)
	var dead_battle = dead_data["battle"]
	dead_battle.start()
	dead_battle.party[0]["hp"] = 0
	dead_battle.party[0]["alive"] = false
	var dead_issue: Dictionary = dead_battle.issue_order("hold_position")
	_check(bool(dead_issue.get("ok", false)) and (dead_issue.get("accepted", []) as Array).is_empty() and (dead_issue.get("refusals", []) as Array).is_empty(), "audit: issue_order with all heroes dead emits no hero intents")
	_check(_events_of_type(dead_data["events"], "intent_decided").is_empty() and _events_of_type(dead_data["events"], "order_refused").is_empty(), "audit: no intent/refusal events for dead party")
	# issue_focus_order после конца боя не эмитит focus_order.
	var finished_data: Dictionary = _setup_battle(dead_party, roster, 53)
	var finished_battle = finished_data["battle"]
	finished_battle.start()
	for enemy in finished_battle.enemies:
		enemy["hp"] = 0
		enemy["alive"] = false
	finished_battle._check_end()
	finished_battle.issue_focus_order()
	_check(_events_of_type(finished_data["events"], "focus_order").is_empty(), "audit: legacy focus adapter emits focus_order only when order applied")
	# Неизвестный приказ: форматтер не показывает ложного «героя-отказника».
	var unknown_line: String = _formatter.format_battle_event({"type": "order_refused", "hero_id": "", "order": "dance", "reason": "unknown_order", "explanation": "Неизвестный приказ."})
	_check(unknown_line.contains("Неизвестный приказ") and not unknown_line.contains("отказывается"), "audit: unknown order log is not a hero refusal")
	# Усечение истории не теряет отказы в сводке.
	var cap_data: Dictionary = _setup_battle([_clone_hero("h004"), _clone_hero("h001")], [{"id": "e0", "name": "Манекен", "hp": 1000, "max_hp": 1000, "attack": 0, "defense": 0}], 59)
	var cap_battle = cap_data["battle"]
	cap_battle.start()
	cap_battle.issue_order("retreat_regroup")
	for _i in range(200):
		cap_battle.issue_order("hold_position")
	var cap_summary: Dictionary = cap_battle.get_order_summary()
	_check((cap_summary.get("refusals", []) as Array).size() == 1 and (cap_summary.get("refused_hero_ids", []) as Array).has("h004"), "audit: refusals survive history truncation")
	_check(bool(cap_summary.get("history_truncated", false)), "audit: history truncation flagged")
	_check(int((cap_summary.get("history", []) as Array).size()) <= 512, "audit: history bounded")
	_check(int((cap_summary.get("issued", []) as Array).size()) >= 1, "audit: summary issued present after many orders")
	_check(not (cap_summary.get("history", []) as Array).is_empty(), "audit: history kept")


func _write_legacy_save(save_path: String) -> bool:
	var heroes := HeroContentLoader.new().load_starting_party()
	var payload := {
		"version": 1,
		"schema_version": 2,
		"heroes": heroes,
		"floor": 1,
		"gold": 100,
	}
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true

func _spawn_game(viewport_size: Vector2i, save_path: String, with_legacy_save: bool = true) -> Dictionary:
	if with_legacy_save:
		_write_legacy_save(save_path)
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = save_path
	game.start_in_lobby = false
	game.start_tutorial_on_new_game = false
	game.force_manual_world = true
	game.upgrade_legacy_save_on_start = false
	game.session.new_game_seed = NEW_GAME_SEED
	viewport.add_child(game)
	await process_frame
	await process_frame
	return {"viewport": viewport, "game": game}

func _free_game(spawned: Dictionary) -> void:
	var viewport: SubViewport = spawned["viewport"]
	var game: Node = spawned["game"]
	if is_instance_valid(game) and game.get_parent() != null:
		game.get_parent().remove_child(game)
	if is_instance_valid(game):
		game.free()
	if is_instance_valid(viewport):
		viewport.queue_free()
	await process_frame

func _test_ui_wide_orders_and_refusal() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720), UI_SAVE)
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	var view = game.view
	_check(view.layout_mode == "wide", "ui wide: layout wide")
	_check(view.battle_orders_panel != null and not view.battle_orders_panel.visible, "ui wide: orders panel hidden before battle")
	_check(view.compact_battle_orders_bar != null and not view.compact_battle_orders_bar.visible, "ui wide: compact bar hidden")
	game.battle_seed = 1
	game.start_button.pressed.emit()
	await process_frame
	_check(game.battle_running and game.battle != null, "ui wide: battle started")
	_check(view.battle_orders_panel.visible, "ui wide: orders panel visible during battle")
	_check(not view.compact_battle_orders_bar.visible, "ui wide: compact bar still hidden in wide")
	_check(view.battle_order_panel_buttons.size() == 5, "ui wide: five order buttons")
	var all_touch := true
	var all_no_focus := true
	var all_tooltips := true
	for order_id in view.battle_order_panel_buttons.keys():
		var button: Button = view.battle_order_panel_buttons[order_id]
		if button.custom_minimum_size.y < 48.0 or button.size.y < 48.0:
			all_touch = false
		if button.focus_mode != Control.FOCUS_NONE:
			all_no_focus = false
		if button.tooltip_text.strip_edges().is_empty() or button.text.strip_edges().is_empty():
			all_tooltips = false
	_check(all_touch, "ui wide: order buttons touch-friendly >=48")
	_check(all_no_focus, "ui wide: order buttons never take focus (no hover dependency)")
	_check(all_tooltips, "ui wide: order buttons have captions and tooltips")
	_check(view.battle_orders_status_label.text.contains("Свободная тактика"), "ui wide: status shows default free tactics")
	# Нажатие «Атаковать»: первый раз — авто-цель, второй — цикл к явной цели.
	var focus_button: Button = view.battle_order_panel_buttons["focus_target"]
	focus_button.pressed.emit()
	await process_frame
	_check(String(game.battle.active_order.get("id", "")) == "focus_target" and game.battle.focus_order, "ui wide: focus order issued via button")
	_check(String(game.battle.active_order.get("target_id", "")) == "", "ui wide: first focus press uses auto target")
	_check(view.battle_orders_status_label.text.contains("Атаковать приоритетную цель"), "ui wide: status shows active order name")
	_check(view.battle_orders_status_label.text.contains("(авто)"), "ui wide: status marks auto target")
	_check(game.log_box.get_parsed_text().contains("Приказ"), "ui wide: order issued logged")
	_check(game.log_box.get_parsed_text().contains("принимает приказ"), "ui wide: intent logged")
	_check(game.focus_button.disabled and game.focus_button.text == "Приказ активен", "ui wide: legacy focus button synced")
	focus_button.pressed.emit()
	await process_frame
	var living_ids: Array = []
	for enemy in game.battle.enemies:
		if int(enemy.get("hp", 0)) > 0 and bool(enemy.get("alive", true)):
			living_ids.append(String(enemy.get("id", "")))
	_check(not (living_ids as Array).is_empty(), "ui wide: living enemies exist")
	if not living_ids.is_empty():
		_check(String(game.battle.active_order.get("target_id", "")) == String(living_ids[0]), "ui wide: second focus press cycles to explicit target")
	# «Защищать» — смена приказа, legacy focus сбрасывается.
	view.battle_order_panel_buttons["protect_ally"].pressed.emit()
	await process_frame
	_check(String(game.battle.active_order.get("id", "")) == "protect_ally" and not game.battle.focus_order, "ui wide: protect order replaces focus")
	_check(view.battle_orders_status_label.text.contains("Защищать союзника"), "ui wide: status shows protect order")
	_check(not game.focus_button.disabled and game.focus_button.text == "Тактический приказ", "ui wide: legacy focus button reset after switch")
	# «Отойти» — h004 (преданный соратник) отказывает, отказ виден в логе/статусе.
	view.battle_order_panel_buttons["retreat_regroup"].pressed.emit()
	await process_frame
	_check(String(game.battle.active_order.get("id", "")) == "retreat_regroup", "ui wide: retreat order issued")
	var summary: Dictionary = game.battle.get_order_summary()
	_check((summary.get("refusals", []) as Array).size() == 1, "ui wide: exactly one refusal in default party")
	var refused_h004 := false
	for raw_refusal in (summary.get("refusals", []) as Array):
		if String((raw_refusal as Dictionary).get("hero_id", "")) == "h004" and String((raw_refusal as Dictionary).get("reason", "")) == "no_abandon_allies":
			refused_h004 = true
	_check(refused_h004, "ui wide: h004 refuses retreat (no_abandon_allies)")
	_check(game.log_box.get_parsed_text().contains("отказывается"), "ui wide: refusal logged")
	_check(game.log_box.get_parsed_text().contains("Не бросает союзника"), "ui wide: refusal explanation logged")
	_check(view.battle_orders_status_label.text.contains("Отказ"), "ui wide: status shows last refusal")
	# Пауза не мешает отдать приказ; результат — кнопки недоступны.
	game._on_pause()
	_check(game.battle.paused, "ui wide: battle paused")
	var pause_order: Dictionary = game.issue_battle_order("hold_position")
	_check(bool(pause_order.get("ok", false)) and String(game.battle.active_order.get("id", "")) == "hold_position", "ui wide: order can be issued during pause")
	_check(view.battle_orders_status_label.text.contains("Удерживать позицию"), "ui wide: status updates on pause order")
	game._on_pause()
	# Сброс свободной тактикой.
	view.battle_order_panel_buttons["free_tactics"].pressed.emit()
	await process_frame
	_check(String(game.battle.active_order.get("id", "")) == "free_tactics", "ui wide: free tactics button resets order")
	_check(view.battle_orders_status_label.text.contains("Свободная тактика"), "ui wide: status reset to free tactics")
	# Завершение боя: панель остаётся на результате, кнопки disabled.
	for enemy in game.battle.enemies:
		enemy["hp"] = 0
		enemy["alive"] = false
	game.battle._check_end()
	await process_frame
	await process_frame
	_check(not game.battle_running, "ui wide: battle finished")
	_check(view.battle_orders_panel.visible, "ui wide: panel visible on result frame")
	_check(view.battle_order_panel_buttons["focus_target"].disabled, "ui wide: order buttons disabled after finish")
	_check(view.battle_orders_status_label.text.contains("Бой завершён"), "ui wide: status shows battle finished")
	# Следующее действие (сохранение) снимает удержание результата — панель скрывается.
	game.save_button.pressed.emit()
	await process_frame
	_check(not view.battle_orders_panel.visible, "ui wide: orders panel hidden after result released")
	await _free_game(spawned)

func _test_ui_compact_orders() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(800, 450), COMPACT_SAVE)
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	var view = game.view
	_check(view.layout_mode == "compact", "ui compact: layout compact")
	_check(not view.compact_battle_orders_bar.visible, "ui compact: orders bar hidden before battle")
	game.battle_seed = 1
	game.start_button.pressed.emit()
	await process_frame
	_check(game.battle_running, "ui compact: battle started")
	_check(view.compact_battle_orders_bar.visible, "ui compact: orders bar visible in battle tab")
	_check(view.center_panel.visible and view.compact_battle_orders_bar.is_inside_tree(), "ui compact: bar inside battle panel")
	_check(view.compact_battle_orders_bar.global_position.y >= view.center_panel.global_position.y, "ui compact: bar below panel top")
	_check(view.compact_battle_orders_bar.global_position.x + view.compact_battle_orders_bar.size.x <= view.center_panel.global_position.x + view.center_panel.size.x + 1.0, "ui compact: bar inside panel width")
	_check(view.compact_battle_order_buttons.size() == 5, "ui compact: five order buttons")
	var all_touch := true
	var all_no_focus := true
	for order_id in view.compact_battle_order_buttons.keys():
		var button: Button = view.compact_battle_order_buttons[order_id]
		if button.custom_minimum_size.y < 48.0 or button.size.y < 48.0:
			all_touch = false
		if button.focus_mode != Control.FOCUS_NONE:
			all_no_focus = false
	_check(all_touch, "ui compact: order buttons >=48 touch height")
	_check(all_no_focus, "ui compact: order buttons never take focus")
	_check(view.compact_battle_orders_status_label.text.contains("Свободная тактика"), "ui compact: status default free tactics")
	var hold_button: Button = view.compact_battle_order_buttons["hold_position"]
	hold_button.pressed.emit()
	await process_frame
	_check(String(game.battle.active_order.get("id", "")) == "hold_position", "ui compact: hold order via compact button")
	_check(view.compact_battle_orders_status_label.text.contains("Удерживать позицию"), "ui compact: status updated")
	var focus_button: Button = view.compact_battle_order_buttons["focus_target"]
	focus_button.pressed.emit()
	await process_frame
	_check(String(game.battle.active_order.get("id", "")) == "focus_target", "ui compact: focus order via compact button")
	_check(game.log_box.get_parsed_text().contains("Приказ"), "ui compact: order logged")
	# Переключение вкладок не ломает панель/арену.
	view.set_compact_tab("controls")
	await process_frame
	_check(view.controls_panel.visible and not view.center_panel.visible, "ui compact: controls tab")
	_check(view.battle_orders_panel.visible, "ui compact: controls panel also has order buttons")
	view.battle_order_panel_buttons["retreat_regroup"].pressed.emit()
	await process_frame
	_check(String(game.battle.active_order.get("id", "")) == "retreat_regroup", "ui compact: order via controls panel")
	view.set_compact_tab("battle")
	await process_frame
	_check(view.center_panel.visible and view.compact_battle_orders_bar.visible, "ui compact: bar still visible after tab roundtrip")
	_check(view.compact_battle_orders_status_label.text.contains("Отступить"), "ui compact: status reflects retreat after roundtrip")
	await _free_game(spawned)

# --- 7. E2E: бой из мира с приказами -----------------------------------------

func _key(keycode: int, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	return event

func _teleport_room(game, room_id: String, position: Vector2, facing: String = "down") -> void:
	var ws = game.view.world_screen
	ws.service.restore_position(room_id, position, facing)
	ws._on_room_changed(ws.service.current_room_model(), "")
	await process_frame

func _test_world_encounter_e2e() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720), E2E_SAVE, false)
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	var ws = game.view.world_screen
	var view = game.view
	_check(game.session.heroes.size() >= 1, "e2e: new game has starter hero")
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "e2e: camp opened")
	# Лагерь → Врата → floor_001.
	await _teleport_room(game, "room_gate_path", Vector2(352, 122), "up")
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "floor_001", "e2e: entered floor_001 through gate")
	# Встреча патруля в коридорах.
	await _teleport_room(game, "room_ruined_corridors", Vector2(396, 150), "right")
	var xp_before: int = int((game.session.heroes[0] as Dictionary).get("xp", 0))
	var step_result: Dictionary = ws.service.step({"dx": 1.0, "dy": 0.0, "dt": 0.05})
	ws.handle_move_result(step_result)
	await process_frame
	_check(game.battle_running and game.is_world_battle_active(), "e2e: world encounter battle started")
	_check(game.screen_stack.ids() == PackedStringArray(["main", "world", "battle"]), "e2e: battle screen on stack")
	var request: Dictionary = game._world_battle.get("request", {})
	_check(String(request.get("encounter_ref", "")) == PATROL_REF, "e2e: patrol encounter request")
	_check(view.battle_orders_panel.visible, "e2e: orders panel visible in world battle")
	var world_battle_events: Array = game._world_battle_events
	# Приказы через UI-кнопки: focus_target (авто), затем цикл цели, затем protect/hold/retreat.
	view.battle_order_panel_buttons["focus_target"].pressed.emit()
	await process_frame
	_check(String(game.battle.active_order.get("id", "")) == "focus_target", "e2e: focus order via UI in world battle")
	_check(not _events_of_type(world_battle_events, "order_issued").is_empty(), "e2e: order_issued captured in world battle events")
	_check(not _events_of_type(world_battle_events, "intent_decided").is_empty(), "e2e: intent_decided captured in world battle events")
	view.battle_order_panel_buttons["focus_target"].pressed.emit()
	await process_frame
	var enemy_ids: Array = []
	for enemy in game.battle.enemies:
		if int(enemy.get("hp", 0)) > 0:
			enemy_ids.append(String(enemy.get("id", "")))
	if not enemy_ids.is_empty():
		_check(String(game.battle.active_order.get("target_id", "")) == String(enemy_ids[0]), "e2e: focus target cycles to explicit enemy")
	var protect_result: Dictionary = game.issue_battle_order("protect_ally", "")
	_check(bool(protect_result.get("ok", false)) and String(game.battle.active_order.get("id", "")) == "protect_ally", "e2e: protect order via API")
	var hold_result: Dictionary = game.issue_battle_order("hold_position")
	_check(bool(hold_result.get("ok", false)) and String(game.battle.active_order.get("id", "")) == "hold_position", "e2e: hold order via API")
	var retreat_result: Dictionary = game.issue_battle_order("retreat_regroup")
	_check(bool(retreat_result.get("ok", false)) and String(game.battle.active_order.get("id", "")) == "retreat_regroup", "e2e: retreat order via API")
	# Несколько тиков боя под приказом (детерминированно от состояния).
	game.battle.advance(0.85)
	game.battle.advance(0.85)
	await process_frame
	_check(_events_of_type(world_battle_events, "order_issued").size() >= 4, "e2e: multiple order_issued events")
	# Принудительная победа → EncounterResult с приказами → применение наград.
	for enemy in game.battle.enemies:
		enemy["hp"] = 0
		enemy["alive"] = false
	game.battle._check_end()
	await process_frame
	await process_frame
	_check(game._world_battle_pending_return, "e2e: pending return after victory")
	var battle_result: Dictionary = game._world_battle.get("result", {})
	_check(String(battle_result.get("outcome", "")) == "victory", "e2e: EncounterResult victory")
	_check((battle_result.get("orders", []) as Array).size() >= 4, "e2e: EncounterResult carries orders history")
	var order_summary: Dictionary = battle_result.get("order_summary", {})
	_check((order_summary.get("issued", []) as Array).size() >= 4, "e2e: EncounterResult order_summary.issued")
	_check((order_summary.get("accepted", []) as Array).size() >= 4, "e2e: EncounterResult order_summary.accepted")
	_check(String((order_summary.get("active", {}) as Dictionary).get("id", "")) == "retreat_regroup", "e2e: summary active order retreat_regroup")
	var outcome: Dictionary = game._last_world_encounter_outcome
	_check(bool(outcome.get("ok", false)) and String(outcome.get("outcome", "")) == "victory", "e2e: outcome applied")
	_check(game.session.world_encounter_cleared(PATROL_REF), "e2e: patrol cleared in session")
	_check(int(outcome.get("xp_reward", 0)) > 0 and int((game.session.heroes[0] as Dictionary).get("xp", 0)) > xp_before, "e2e: xp granted")
	_check(FileAccess.file_exists(E2E_SAVE), "e2e: autosave written")
	var saved_text: String = FileAccess.get_file_as_string(E2E_SAVE)
	_check(saved_text.contains("\"schema_version\": 3") or saved_text.contains("\"schema_version\":3"), "e2e: save is schema v3")
	_check(not saved_text.contains("order_summary") and not saved_text.contains("active_order"), "e2e: orders are not persisted in save")
	# Возврат в мир: боевая панель скрыта, мир возобновлён, награда в мире.
	var returned: Dictionary = game.continue_world_after_battle()
	await process_frame
	await process_frame
	_check(bool(returned.get("ok", false)), "e2e: continue_world_after_battle ok")
	_check(ws.is_open() and not ws.is_paused(), "e2e: world resumed")
	_check(game.screen_stack.ids() == PackedStringArray(["main", "world"]), "e2e: battle popped from stack")
	_check(not view.battle_orders_panel.visible and not view.compact_battle_orders_bar.visible, "e2e: orders panel hidden after return to world")
	_check(ws.dialogue_text().contains("Победа"), "e2e: victory notice in world")
	await _free_game(spawned)
