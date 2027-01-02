extends RefCounted

const CharacterDecisionService = preload("res://scripts/domain/character/character_decision_service.gd")
const RpgCombatService = preload("res://scripts/domain/rpg/rpg_combat_service.gd")
const RpgEquipmentService = preload("res://scripts/domain/rpg/rpg_equipment_service.gd")
const BattleOrderService = preload("res://scripts/domain/combat/battle_order_service.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

signal battle_event(event: Dictionary)
signal state_changed
signal battle_finished(victory: bool)

const DEFAULT_TURN_INTERVAL := 0.85
const MAX_ADVANCE_DELTA := 1.0
const MAX_ROUNDS_PER_ADVANCE := 4
const HERO_DAMAGE_SPREAD := 3
const ENEMY_DAMAGE_SPREAD := 2
# Fallback-значения совпадают с `data/battle_rules.json` (этап 17 и этап 21: `enemy_hp_per_floor` 10→12; этап 27: 12→11 под спасброски заклинаний, `docs/BALANCE_PASS.md` §12).
const ENEMY_BASE_HP := 55
const ENEMY_HP_PER_FLOOR := 11
const ENEMY_HP_PER_INDEX := 8
const ENEMY_BASE_ATTACK := 8
const ENEMY_ATTACK_PER_FLOOR := 1
const ENEMY_BASE_DEFENSE := 2
const ENEMY_DEFENSE_PER_FLOOR := 1
const ENEMY_NAMES := ["Пещерный зверь", "Теневой охотник", "Страж руин"]
# Этап N2 (V2.1): полный активный отряд — 4 героя (лимит снижен 5→4);
# база масштабирования числа врагов для неполного отряда после сольного рубежа.
const FULL_PARTY_SIZE := 4
const HEAL_ABILITY_IDS := ["ability_second_wind", "ability_mending_prayer", "ability_lay_on_hands"]
# Этап N4a: предел истории событий приказов (отказы хранятся отдельно и не
# теряются при усечении истории; `order_summary.history_truncated` сигналит).
const MAX_ORDER_HISTORY := 512

var party: Array[Dictionary] = []
var enemies: Array[Dictionary] = []
var floor_number := 1
var paused := false
var active := false
var elapsed := 0.0
# Этап 4: счётчик раундов/времени боя для EncounterResult (детерминированно от
# входных delta, без системных часов) и признак явного roster врагов из контента.
var rounds_played := 0
var total_elapsed := 0.0
var initial_seed := 0
var explicit_enemy_roster := false
var turn_interval := DEFAULT_TURN_INTERVAL
var max_advance_delta := MAX_ADVANCE_DELTA
var max_rounds_per_advance := MAX_ROUNDS_PER_ADVANCE
var hero_damage_spread := HERO_DAMAGE_SPREAD
var enemy_damage_spread := ENEMY_DAMAGE_SPREAD
var focus_order := false
# Этап N4a: активный боевой приказ отряду и история приказов/отказов боя.
# Приказ — модификатор решений, не сохраняется между боями (сбрасывается в
# `_reset_state`/`setup`); legacy-флаг `focus_order` синхронизируется с
# активным приказом `focus_target`.
var active_order: Dictionary = {}
var order_history: Array = []
var _order_refusals: Dictionary = {}
var _order_sequence := 0
var finished := false
var rng := RandomNumberGenerator.new()
var rules: Dictionary = {}
var rpg_abilities_enabled := true
var rpg_equipment_enabled := true
var rpg_consumables_enabled := true
var rpg_critical_enabled := false
var rpg_spells_enabled := false
var rpg_attack_rolls_enabled := false
var rpg_conditions_enabled := false
var rpg_saving_throws_enabled := false
var rpg_consumable_usage: Dictionary = {}
# `spell_warding_veil`: индекс героя в `party` → бонус защиты, активный до
# начала его следующего хода (в текущей тиковой модели — до конца фазы врагов).
var rpg_warding_active: Dictionary = {}
var rpg_catalogs: Dictionary = {}
var decision_service := CharacterDecisionService.new()
var rpg_service := RpgCombatService.new()
var rpg_equipment_service := RpgEquipmentService.new()

func _init(seed_value: int = 0) -> void:
	# Детерминизм (этап 1, директива V2 §4.4): 0/отсутствие seed не включает
	# randomize() — используется стабильный DEFAULT_BATTLE_SEED; ненулевой seed
	# задаёт воспроизводимую последовательность как раньше.
	if seed_value != 0:
		rng.seed = seed_value
		initial_seed = seed_value
	else:
		rng.seed = SeedPolicy.DEFAULT_BATTLE_SEED
		initial_seed = SeedPolicy.DEFAULT_BATTLE_SEED

## setup — обратно-совместимое расширение этапа 4: необязательный `enemy_roster`
## (массив записей EncounterBuilder/EncounterRequest: id/creature_id/variant/name/
## hp/attack/defense/...). Пустой roster — прежний тиковый путь с врагами по
## battle_rules (legacy «Начать бой» и старые тесты не меняются).
func setup(source_party: Array[Dictionary], source_floor: int, source_rules: Dictionary = {}, source_rpg_catalogs: Dictionary = {}, enemy_roster: Array = []) -> void:
	_reset_state()
	rounds_played = 0
	total_elapsed = 0.0
	explicit_enemy_roster = false
	rpg_consumable_usage.clear()
	rpg_warding_active.clear()
	floor_number = maxi(1, source_floor)
	rpg_catalogs = source_rpg_catalogs
	_apply_rules(source_rules)
	party.clear()
	for source_hero in source_party:
		var hero_copy: Dictionary = source_hero.duplicate(true)
		# Runtime combat state from a previous battle must never be trusted from input.
		hero_copy.erase("rpg_abilities")
		hero_copy.erase("rpg_equipment")
		hero_copy.erase("rpg_passives")
		hero_copy.erase("rpg_passive_round")
		hero_copy.erase("rpg_consumables")
		hero_copy.erase("rpg_spells")
		hero_copy.erase("rpg_conditions")
		party.append(hero_copy)
	enemies.clear()
	if not enemy_roster.is_empty():
		# Явный roster (даже если все записи оказались некорректными) не должен
		# молча подменяться legacy-врагами по battle_rules.
		explicit_enemy_roster = true
		_build_enemies_from_roster(enemy_roster)
	for hero in party:
		hero["alive"] = int(hero.get("hp", 0)) > 0
	if explicit_enemy_roster:
		_init_rpg_equipment_state()
		_init_rpg_ability_state()
		_init_rpg_consumable_state()
		_init_rpg_spell_state()
		return
	var enemy_names := _rule_names()
	# Сольные этажи 1..solo_floor_limit: пока отряд состоит из одного героя,
	# враги масштабируются по отдельным data-driven параметрам (слабее
	# групповых); старые сейвы с отрядом > 1 и этажи после рубежа используют
	# прежние групповые формулы.
	var solo_limit := _rule_int("solo_floor_limit", 0)
	var solo_phase := solo_limit > 0 and floor_number <= solo_limit and party.size() <= 1
	var count_base := _rule_int("enemy_count_base", 3)
	var count_divisor := maxi(1, _rule_int("enemy_count_floor_divisor", 3))
	var count_max := maxi(1, _rule_int("enemy_count_max", 6))
	var hp_base := _rule_int("enemy_hp_base", ENEMY_BASE_HP)
	var hp_per_floor := _rule_int("enemy_hp_per_floor", ENEMY_HP_PER_FLOOR)
	var hp_per_index := _rule_int("enemy_hp_per_index", ENEMY_HP_PER_INDEX)
	var attack_base := _rule_int("enemy_attack_base", ENEMY_BASE_ATTACK)
	var attack_per_floor := _rule_int("enemy_attack_per_floor", ENEMY_ATTACK_PER_FLOOR)
	var defense_base := _rule_int("enemy_defense_base", ENEMY_BASE_DEFENSE)
	var defense_per_floor := _rule_int("enemy_defense_per_floor", ENEMY_DEFENSE_PER_FLOOR)
	var enemy_count := mini(count_base + int(floor_number / count_divisor), count_max)
	if solo_phase:
		enemy_count = maxi(1, _rule_int("solo_enemy_count", 1))
		hp_base = _rule_int("solo_enemy_hp_base", ENEMY_BASE_HP)
		hp_per_floor = _rule_int("solo_enemy_hp_per_floor", ENEMY_HP_PER_FLOOR)
		hp_per_index = 0
		attack_base = _rule_int("solo_enemy_attack_base", ENEMY_BASE_ATTACK)
		attack_per_floor = _rule_int("solo_enemy_attack_per_floor", ENEMY_ATTACK_PER_FLOOR)
		defense_base = _rule_int("solo_enemy_defense_base", ENEMY_BASE_DEFENSE)
		defense_per_floor = _rule_int("solo_enemy_defense_per_floor", ENEMY_DEFENSE_PER_FLOOR)
	elif solo_limit > 0 and floor_number > solo_limit and party.size() < FULL_PARTY_SIZE:
		# Групповые этажи после рубежа: неполный отряд получает пропорционально
		# меньше врагов. Этап N2 (V2.1): полный активный отряд — 4 героя
		# (лимит снижен 5→4), поэтому база масштабирования — FULL_PARTY_SIZE.
		enemy_count = maxi(1, enemy_count - (FULL_PARTY_SIZE - party.size()))
	for i in range(enemy_count):
		var hp := hp_base + floor_number * hp_per_floor + i * hp_per_index
		enemies.append({
			"id": "e%d" % i,
			"name": enemy_names[i % enemy_names.size()],
			"hp": hp,
			"max_hp": hp,
			"attack": attack_base + floor_number * attack_per_floor,
			"defense": defense_base + floor_number * defense_per_floor
		})
	for hero in party:
		hero["alive"] = int(hero.get("hp", 0)) > 0
	_init_rpg_equipment_state()
	_init_rpg_ability_state()
	_init_rpg_consumable_state()
	_init_rpg_spell_state()

## Сборка врагов из явного roster (EncounterBuilder/EncounterRequest): сохраняет
## идентичность контента (enemy_id, creature_id, variant, level, abilities,
## tactical_preferences, behavior, sprite_path), чтобы события боя и EncounterResult
## несли её, а не только отображаемое имя. Некорректные записи пропускаются.
func _build_enemies_from_roster(enemy_roster: Array) -> void:
	for index in range(enemy_roster.size()):
		var raw: Variant = enemy_roster[index]
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var source: Dictionary = raw
		var enemy_id := String(source.get("id", source.get("enemy_id", ""))).strip_edges()
		if enemy_id.is_empty():
			enemy_id = "e%d" % enemies.size()
		var max_hp := maxi(1, int(source.get("max_hp", source.get("hp", 1))))
		var hp := clampi(int(source.get("hp", max_hp)), 0, max_hp)
		var enemy := {
			"id": enemy_id,
			"enemy_id": enemy_id,
			"name": String(source.get("name", "Противник")),
			"creature_id": String(source.get("creature_id", "")).strip_edges(),
			"variant": String(source.get("variant", "")).strip_edges(),
			"creature_ref": String(source.get("creature_ref", "")).strip_edges(),
			"creature_name": String(source.get("creature_name", "")),
			"level": maxi(1, int(source.get("level", 1))),
			"hp": hp,
			"max_hp": max_hp,
			"attack": maxi(0, int(source.get("attack", 1))),
			"defense": maxi(0, int(source.get("defense", 0))),
			"speed": maxi(0, int(source.get("speed", 0))),
			"is_elite": bool(source.get("is_elite", false)),
			"is_boss": bool(source.get("is_boss", false)),
			"flags": (source.get("flags", []) as Array).duplicate() if typeof(source.get("flags", [])) == TYPE_ARRAY else [],
			"abilities": (source.get("abilities", []) as Array).duplicate(true) if typeof(source.get("abilities", [])) == TYPE_ARRAY else [],
			"tactical_preferences": (source.get("tactical_preferences", {}) as Dictionary).duplicate(true) if typeof(source.get("tactical_preferences", {})) == TYPE_DICTIONARY else {},
			"behavior": (source.get("behavior", {}) as Dictionary).duplicate(true) if typeof(source.get("behavior", {})) == TYPE_DICTIONARY else {},
			"sprite_path": String(source.get("sprite_path", "")).strip_edges(),
			"wave_index": int(source.get("wave_index", 0)),
		}
		enemies.append(enemy)
		if enemies.size() >= 24:
			break

func _init_rpg_equipment_state() -> void:
	for hero in party:
		hero.erase("rpg_equipment")
	if not rpg_equipment_enabled or rpg_catalogs.is_empty():
		return
	for hero in party:
		var modifiers: Dictionary = rpg_equipment_service.equipment_modifiers(hero, rpg_catalogs)
		if modifiers.is_empty():
			continue
		var attack_bonus := int(modifiers.get("attack_bonus", 0))
		var defense_bonus := int(modifiers.get("defense_bonus", 0))
		if attack_bonus == 0 and defense_bonus == 0 and String(modifiers.get("weapon_id", "")).is_empty() and String(modifiers.get("armor_id", "")).is_empty():
			continue
		hero["rpg_equipment"] = modifiers
		hero["attack"] = int(hero.get("attack", 0)) + attack_bonus
		hero["defense"] = int(hero.get("defense", 0)) + defense_bonus

func _init_rpg_ability_state() -> void:
	for hero in party:
		hero.erase("rpg_abilities")
		hero.erase("rpg_passives")
		hero.erase("rpg_passive_round")
	if not rpg_abilities_enabled or rpg_catalogs.is_empty():
		return
	for hero in party:
		var state: Dictionary = rpg_service.ability_state(hero, rpg_catalogs)
		if not state.is_empty():
			hero["rpg_abilities"] = state
		var passives: Dictionary = rpg_service.passive_state(hero, rpg_catalogs)
		if not passives.is_empty():
			hero["rpg_passives"] = passives

func _init_rpg_consumable_state() -> void:
	for hero in party:
		hero.erase("rpg_consumables")
	if not rpg_consumables_enabled or rpg_catalogs.is_empty():
		return
	for hero in party:
		var state: Dictionary = rpg_service.consumable_state(hero, rpg_catalogs)
		if not state.is_empty():
			hero["rpg_consumables"] = state

func _init_rpg_spell_state() -> void:
	for hero in party:
		hero.erase("rpg_spells")
	if not rpg_spells_enabled or rpg_catalogs.is_empty():
		return
	for hero in party:
		var state: Dictionary = rpg_service.spell_state(hero, rpg_catalogs, {"conditions_enabled": rpg_conditions_enabled})
		if not state.is_empty():
			hero["rpg_spells"] = state

func _apply_rules(source_rules: Dictionary) -> void:
	rules = source_rules.duplicate(true) if not source_rules.is_empty() else {}
	turn_interval = _rule_float("turn_interval", DEFAULT_TURN_INTERVAL)
	max_advance_delta = _rule_float("max_advance_delta", MAX_ADVANCE_DELTA)
	max_rounds_per_advance = _rule_int("max_rounds_per_advance", MAX_ROUNDS_PER_ADVANCE)
	hero_damage_spread = _rule_int("hero_damage_spread", HERO_DAMAGE_SPREAD)
	enemy_damage_spread = _rule_int("enemy_damage_spread", ENEMY_DAMAGE_SPREAD)
	rpg_abilities_enabled = _rule_bool("rpg_abilities_enabled", true)
	rpg_equipment_enabled = _rule_bool("rpg_equipment_enabled", true)
	rpg_consumables_enabled = _rule_bool("rpg_consumables_enabled", true)
	rpg_critical_enabled = _rule_bool("rpg_critical_enabled", false)
	rpg_spells_enabled = _rule_bool("rpg_spells_enabled", false)
	rpg_attack_rolls_enabled = _rule_bool("rpg_attack_rolls_enabled", false)
	rpg_conditions_enabled = _rule_bool("rpg_conditions_enabled", false)
	rpg_saving_throws_enabled = _rule_bool("rpg_saving_throws_enabled", false)

func _rule_bool(key: String, default_value: bool) -> bool:
	if rules.has(key) and typeof(rules[key]) == TYPE_BOOL:
		return bool(rules[key])
	return default_value

func _rule_float(key: String, default_value: float) -> float:
	if rules.has(key) and (typeof(rules[key]) == TYPE_INT or typeof(rules[key]) == TYPE_FLOAT):
		return float(rules[key])
	return default_value

func _rule_int(key: String, default_value: int) -> int:
	if rules.has(key) and (typeof(rules[key]) == TYPE_INT or typeof(rules[key]) == TYPE_FLOAT):
		return int(rules[key])
	return default_value

func _rule_names() -> Array[String]:
	var result: Array[String] = []
	var value: Variant = rules.get("enemy_names", null)
	if typeof(value) == TYPE_ARRAY and not (value as Array).is_empty():
		for entry in value:
			result.append(String(entry))
		return result
	for entry in ENEMY_NAMES:
		result.append(String(entry))
	return result

func start() -> void:
	active = true
	paused = false
	finished = false
	elapsed = 0.0
	# Приказ можно отдать до первого тика (и до start): активный приказ
	# сохраняется, а ручной legacy-флаг `focus_order` без приказа сбрасывается.
	focus_order = String(active_order.get("id", BattleOrderService.ORDER_FREE_TACTICS)) == BattleOrderService.ORDER_FOCUS_TARGET
	battle_event.emit({"type": "battle_started", "floor": floor_number})

func advance(delta: float) -> void:
	if not active or paused or finished:
		return
	var clamped_delta := clampf(delta, 0.0, max_advance_delta)
	elapsed += clamped_delta
	total_elapsed += clamped_delta
	var rounds := 0
	while elapsed >= turn_interval and rounds < max_rounds_per_advance:
		elapsed -= turn_interval
		rounds += 1
		_process_round()
		state_changed.emit()
		if _check_end():
			break
	if rounds >= max_rounds_per_advance and elapsed >= turn_interval:
		elapsed = fmod(elapsed, turn_interval)

func _reset_state() -> void:
	active = false
	paused = false
	finished = false
	elapsed = 0.0
	focus_order = false
	active_order = _default_order_state()
	order_history.clear()
	_order_refusals.clear()
	_order_sequence = 0

func _default_order_state() -> Dictionary:
	return {
		"id": BattleOrderService.ORDER_FREE_TACTICS,
		"target_id": "",
		"instance": "",
		"round": 0,
	}

func _process_round() -> void:
	rounds_played += 1
	var living_enemies := _living(enemies)
	if living_enemies.is_empty():
		return
	# Завеса действует до начала следующего хода героя — к новому раунду истекает.
	rpg_warding_active.clear()
	for hero in party:
		if not bool(hero.get("alive", true)):
			continue
		living_enemies = _living(enemies)
		if living_enemies.is_empty():
			break
		if rpg_abilities_enabled and hero.has("rpg_passives"):
			hero["rpg_passive_round"] = {"slayer_used": false}
		else:
			hero.erase("rpg_passive_round")
		_process_rpg_arcane_recovery(hero)
		var ability_decision: Dictionary = _choose_ability_decision(hero)
		var spell_decision: Dictionary = _choose_spell_decision(hero)
		var consumable_decision: Dictionary = _choose_consumable_decision(hero)
		var result := 0
		var ability_id := ""
		if String(ability_decision.get("action", "")) == "ability":
			ability_id = String(ability_decision.get("ability_id", ""))
		var ability_is_heal := _ability_is_heal(hero, ability_id)
		var spell_action := String(spell_decision.get("action", ""))
		var spell_category := String(spell_decision.get("category", ""))
		# Порядок за ход: лечащая способность → лечащее заклинание → расходник →
		# «Рывок действия» / атакующее заклинание → обычная атака. Коды результата:
		# 0 — не применено, 1 — применено без расхода действия, 2 — действие израсходовано.
		# Если лечение не применилось (например, нулевой бросок), цепочка продолжается.
		# Расходник с этапа 18 возвращает 1 (не тратит действие), поэтому после него
		# цепочка продолжается к «Рывку действия»/атакующему заклинанию/обычной атаке.
		if ability_is_heal:
			result = _process_rpg_ability(hero, ability_decision)
		if result == 0 and spell_action == "spell" and spell_category == "heal":
			result = _process_rpg_spell(hero, spell_decision)
		if result == 0 and String(consumable_decision.get("action", "")) == "consumable":
			result = _process_rpg_consumable(hero, consumable_decision)
		if result != 2:
			if String(ability_decision.get("action", "")) == "ability" and not ability_is_heal:
				var ability_result := _process_rpg_ability(hero, ability_decision)
				if ability_result == 2:
					result = 2
				elif ability_result == 1:
					result = 1
				# ability_result == 0 (например, способность не сработала) —
				# действие ещё доступно, пробуем заклинание/обычную атаку.
			if result != 2 and spell_action == "spell" and (spell_category == "damage" or spell_category == "buff" or spell_category == "control"):
				var spell_result := _process_rpg_spell(hero, spell_decision)
				if spell_result == 2:
					result = 2
		var attack_consumed := result == 2
		living_enemies = _living(enemies)
		if living_enemies.is_empty():
			break
		if attack_consumed:
			continue
		var decision: Dictionary = decision_service.choose_attack_target(hero, party, enemies, _attack_decision_context(hero))
		var target: Dictionary = _find_living_enemy_by_id(enemies, String(decision.get("target_id", "")))
		if target.is_empty():
			target = living_enemies[0]
		_perform_hero_attack(hero, target, decision)
		var extra_attacks := _passive_extra_attacks(hero)
		for _index in range(extra_attacks):
			if not bool(hero.get("alive", true)) or _living(enemies).is_empty():
				break
			var follow_decision: Dictionary = decision_service.choose_attack_target(hero, party, enemies, _attack_decision_context(hero))
			var follow_target: Dictionary = _find_living_enemy_by_id(enemies, String(follow_decision.get("target_id", "")))
			if follow_target.is_empty():
				follow_target = _living(enemies)[0]
			_perform_hero_attack(hero, follow_target, follow_decision)
	for enemy in enemies:
		if int(enemy.hp) <= 0:
			continue
		var targets := _living(party)
		if targets.is_empty():
			break
		var target: Dictionary = _pick_random_unit(targets)
		var enemy_attack_roll := 0
		var enemy_attack_rolls: Array = []
		var enemy_attack_mode := ""
		var warding_bonus := 0
		# Защита цели с учётом состояний (например, «Под защитой» +2).
		var target_defense := _effective_defense(target)
		# Приказ `protect_ally`: живой союзник-защитник даёт цели +1 защиты
		# (в рамках существующих механик защиты; не накапливается).
		var guard_bonus := _protect_ally_guard_bonus(target)
		if rpg_attack_rolls_enabled:
			var roll_result := _roll_attack_d20(_condition_attack_advantage(target), _condition_attack_disadvantage(enemy))
			enemy_attack_roll = int(roll_result["roll"])
			enemy_attack_rolls = roll_result["rolls"]
			enemy_attack_mode = String(roll_result["mode"])
			_consume_attack_advantage(target)
			if not _attack_roll_hits(int(enemy.attack), target_defense + guard_bonus, enemy_attack_roll):
				# Промах без завесы — реакция не срабатывает и ячейка не тратится.
				battle_event.emit(_enemy_attack_event_fields(_with_guard_fields(_with_enemy_identity({
					"type": "enemy_attack",
					"actor": String(enemy.name),
					"actor_id": String(enemy.get("id", "")),
					"target": String(target.name),
					"target_id": String(target.get("id", "")),
					"damage": 0,
					"target_hp": int(target.hp),
					"miss": true
				}, enemy, "actor"), guard_bonus), enemy_attack_roll, enemy_attack_rolls, enemy_attack_mode))
				continue
			# Атака попала бы без завесы — реакция срабатывает (если есть завеса и
			# ячейка), затем попадание проверяется уже с бонусом к защите (порог и урон).
			warding_bonus = _rpg_warding_veil_bonus(target, enemy, true)
			if not _attack_roll_hits(int(enemy.attack), target_defense + guard_bonus + warding_bonus, enemy_attack_roll):
				battle_event.emit(_enemy_attack_event_fields(_with_guard_fields(_with_enemy_identity({
					"type": "enemy_attack",
					"actor": String(enemy.name),
					"actor_id": String(enemy.get("id", "")),
					"target": String(target.name),
					"target_id": String(target.get("id", "")),
					"damage": 0,
					"target_hp": int(target.hp),
					"miss": true
				}, enemy, "actor"), guard_bonus), enemy_attack_roll, enemy_attack_rolls, enemy_attack_mode))
				continue
		else:
			warding_bonus = _rpg_warding_veil_bonus(target, enemy)
		var damage := maxi(1, int(enemy.attack) - (target_defense + guard_bonus + warding_bonus) + rng.randi_range(-enemy_damage_spread, enemy_damage_spread))
		target.hp = maxi(0, int(target.hp) - damage)
		if int(target.hp) == 0:
			target.alive = false
			var defeat_event := _enemy_attack_event_fields(_with_guard_fields(_with_enemy_identity({
				"type": "hero_defeated",
				"actor": String(enemy.name),
				"actor_id": String(enemy.get("id", "")),
				"target": String(target.name),
				"target_id": String(target.get("id", "")),
				"damage": damage
			}, enemy, "actor"), guard_bonus), enemy_attack_roll, enemy_attack_rolls, enemy_attack_mode)
			battle_event.emit(defeat_event)
		else:
			var enemy_attack_event := _enemy_attack_event_fields(_with_guard_fields(_with_enemy_identity({
				"type": "enemy_attack",
				"actor": String(enemy.name),
				"actor_id": String(enemy.get("id", "")),
				"target": String(target.name),
				"target_id": String(target.get("id", "")),
				"damage": damage,
				"target_hp": int(target.hp)
			}, enemy, "actor"), guard_bonus), enemy_attack_roll, enemy_attack_rolls, enemy_attack_mode)
			battle_event.emit(enemy_attack_event)
	_tick_conditions()

# Защитная реакция (`spell_warding_veil`, `spell_shield` и любые другие
# заклинания каталога с `casting_time: reaction` и `defense_bonus`): герой с
# известной реакцией и ячейкой получает `defense_bonus` к защите до начала
# своего следующего хода (до конца фазы врагов текущего раунда). Ячейка
# тратится один раз; повторные атаки в этом же раунде бонус не списывают.
# Активные реакции ключуются по индексу героя в `party` (уникален и не зависит
# от id/имени). Возвращает активный бонус защиты (0 — нет).
# Триггер: без проверки попадания d20 (`rpg_attack_rolls_enabled=false`) —
# вражеская атака пробивает защиту (`enemy.attack > defense`); с проверкой
# попадания вызывается с `force_trigger=true` только после того, как бросок
# попал бы без реакции (промах без реакции ячейку не тратит).
func _rpg_warding_veil_bonus(target: Dictionary, enemy: Dictionary, force_trigger: bool = false) -> int:
	if not rpg_spells_enabled:
		return 0
	var target_index := _party_index_of(target)
	if target_index < 0:
		return 0
	if rpg_warding_active.has(target_index):
		return int(rpg_warding_active[target_index])
	if not force_trigger and int(enemy.get("attack", 0)) <= _effective_defense(target):
		return 0
	if not target.has("rpg_spells"):
		return 0
	var state_value: Variant = target.get("rpg_spells", {})
	if typeof(state_value) != TYPE_DICTIONARY or (state_value as Dictionary).is_empty():
		return 0
	var state: Dictionary = state_value
	var spells_value: Variant = state.get("spells", {})
	if typeof(spells_value) != TYPE_DICTIONARY:
		return 0
	var spells: Dictionary = spells_value
	var candidate := _reaction_defense_spell(spells, state)
	if candidate.is_empty():
		return 0
	var spell_id := String(candidate.get("spell_id", ""))
	var spell: Dictionary = candidate.get("spell", {})
	var spell_level := int(candidate.get("spell_level", 0))
	var bonus := int(candidate.get("bonus", 0))
	var slot_remaining := _consume_spell_slot(state, spell_level)
	rpg_warding_active[target_index] = bonus
	var actor_name := String(target.get("name", ""))
	battle_event.emit({
		"type": "spell_cast",
		"spell_id": spell_id,
		"spell_name": String(spell.get("name", spell_id)),
		"spell_level": spell_level,
		"category": "defense",
		"actor": actor_name,
		"actor_id": String(target.get("id", "")),
		"target": actor_name,
		"damage": 0,
		"target_hp": 0,
		"heal": 0,
		"hp": int(target.get("hp", 0)),
		"area": false,
		"defense_bonus": bonus,
		"slot_remaining": slot_remaining,
		"decision_reason": "reaction_defense",
		"explanation": "Атака «%s»." % String(enemy.get("name", ""))
	})
	return bonus


# Кандидат реакции защиты: приоритет у `spell_warding_veil` (совместимость),
# затем остальные заклинания в детерминированном порядке id. Заклинание должно
# быть reaction, иметь целый `level` 0..9, `defense_bonus` 1..20 и доступную
# ячейку (для заговора уровня 0 ячейка не нужна).
func _reaction_defense_spell(spells: Dictionary, state: Dictionary) -> Dictionary:
	var ids: Array = []
	var others: Array = []
	for key in spells.keys():
		var spell_id := String(key)
		if spell_id == "spell_warding_veil":
			ids.append(spell_id)
		else:
			others.append(spell_id)
	others.sort()
	ids.append_array(others)
	for spell_id in ids:
		var spell_value: Variant = spells.get(spell_id, null)
		if typeof(spell_value) != TYPE_DICTIONARY:
			continue
		var spell: Dictionary = spell_value
		if String(spell.get("casting_time", "")) != "reaction":
			continue
		var level_value: Variant = spell.get("level", 1)
		if typeof(level_value) != TYPE_INT:
			continue
		var spell_level := int(level_value)
		if spell_level < 0 or spell_level > 9:
			continue
		var bonus_value: Variant = spell.get("defense_bonus", 0)
		if typeof(bonus_value) != TYPE_INT:
			continue
		var bonus := int(bonus_value)
		if bonus <= 0 or bonus > 20:
			continue
		if spell_level > 0 and not _spell_slot_available(state, spell_level):
			continue
		return {
			"spell_id": String(spell_id),
			"spell": spell,
			"spell_level": spell_level,
			"bonus": bonus,
		}
	return {}

func _party_index_of(target: Dictionary) -> int:
	for index in range(party.size()):
		if is_same(party[index], target):
			return index
	return -1

# Магическое восстановление (Маг; адаптация rest-способности `ability_arcane_recovery`
# из каталога: `resource_grant` `spell_slot` 1, 1 применение). В начале хода героя,
# если все ячейки заклинаний исчерпаны и способность ещё не использована,
# восстанавливает 1 ячейку минимального доступного уровня (не выше `slots_max`) и
# расходует применение. Действие не тратит; работает только при включённых
# способностях (`rpg_abilities_enabled`) и заклинаниях (`rpg_spells_enabled`).
# Количество восстанавливаемых ячеек — 1 (осознанное упрощение по каталогу:
# `resource_grant` `spell_slot` amount = 1, как и жёсткая 1 доп. атака у
# `ability_action_surge`); при изменении каталога нужна правка здесь.
func _process_rpg_arcane_recovery(hero: Dictionary) -> void:
	if not rpg_abilities_enabled or not rpg_spells_enabled:
		return
	if not hero.has("rpg_abilities") or not hero.has("rpg_spells"):
		return
	var abilities_value: Variant = hero.get("rpg_abilities", {})
	if typeof(abilities_value) != TYPE_DICTIONARY:
		return
	var abilities: Dictionary = abilities_value
	if not abilities.has("ability_arcane_recovery") or typeof(abilities["ability_arcane_recovery"]) != TYPE_DICTIONARY:
		return
	var ability: Dictionary = abilities["ability_arcane_recovery"]
	if int(ability.get("uses_remaining", 0)) <= 0:
		return
	var state_value: Variant = hero.get("rpg_spells", {})
	if typeof(state_value) != TYPE_DICTIONARY:
		return
	var state: Dictionary = state_value
	var slots_max_value: Variant = state.get("slots_max", {})
	var slots_remaining_value: Variant = state.get("slots_remaining", {})
	if typeof(slots_max_value) != TYPE_DICTIONARY or typeof(slots_remaining_value) != TYPE_DICTIONARY:
		return
	var slots_max: Dictionary = slots_max_value
	var slots_remaining: Dictionary = slots_remaining_value
	var target_key: Variant = null
	var target_level := 0
	var target_max := 0
	for key_value in slots_max.keys():
		var key_text := str(key_value).strip_edges()
		if not key_text.is_valid_int():
			continue
		var level := int(key_text)
		if level <= 0:
			continue
		var max_value: Variant = slots_max[key_value]
		if typeof(max_value) != TYPE_INT or int(max_value) <= 0:
			continue
		# Ключ остатка: канонический строковый, иначе исходный ключ `slots_max`.
		var write_key: Variant = key_text
		var current := 0
		if slots_remaining.has(key_text):
			write_key = key_text
			current = _rpg_slot_amount(slots_remaining[key_text])
		elif slots_remaining.has(key_value):
			write_key = key_value
			current = _rpg_slot_amount(slots_remaining[key_value])
		if current > 0:
			return
		if target_level == 0 or level < target_level:
			target_level = level
			target_key = write_key
			target_max = int(max_value)
	if target_level == 0 or target_key == null:
		return
	var current_target := 0
	if slots_remaining.has(target_key):
		current_target = _rpg_slot_amount(slots_remaining[target_key])
	var restored := mini(target_max, current_target + 1)
	if restored <= current_target:
		return
	slots_remaining[target_key] = restored
	state["slots_remaining"] = slots_remaining
	ability["uses_remaining"] = int(ability["uses_remaining"]) - 1
	var actor_name := String(hero.get("name", ""))
	battle_event.emit({
		"type": "ability_used",
		"ability_id": "ability_arcane_recovery",
		"ability_name": String(ability.get("name", "Магическое восстановление")),
		"actor": actor_name,
		"actor_id": String(hero.get("id", "")),
		"target": actor_name,
		"heal": 0,
		"hp": int(hero.get("hp", 0)),
		"uses_remaining": int(ability["uses_remaining"]),
		"slot_restored": restored - current_target,
		"slot_level": target_level,
		"slot_remaining": restored,
		"decision_reason": "arcane_recovery",
		"explanation": "Ячейки заклинаний исчерпаны."
	})

# Значение остатка ячейки как неотрицательное целое (int или целочисленный float;
# нечисловые/отрицательные/NaN/INF → 0) — безопасно к малформленному state.
func _rpg_slot_amount(value: Variant) -> int:
	if typeof(value) == TYPE_INT:
		return maxi(0, int(value))
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		if is_finite(number) and number == floor(number):
			return maxi(0, int(number))
	return 0

func _choose_ability_decision(hero: Dictionary) -> Dictionary:
	if not rpg_abilities_enabled or not hero.has("rpg_abilities"):
		return {}
	var state: Variant = hero.get("rpg_abilities", {})
	if typeof(state) != TYPE_DICTIONARY or (state as Dictionary).is_empty():
		return {}
	return decision_service.choose_rpg_ability(hero, party, enemies, {
		"abilities": state,
		"conditions_enabled": rpg_conditions_enabled,
		"order": _hero_order_context(hero),
	})

func _choose_consumable_decision(hero: Dictionary) -> Dictionary:
	if not rpg_consumables_enabled or not hero.has("rpg_consumables"):
		return {}
	var state: Variant = hero.get("rpg_consumables", {})
	if typeof(state) != TYPE_DICTIONARY or (state as Dictionary).is_empty():
		return {}
	return decision_service.choose_rpg_consumable(hero, enemies, {"consumables": state, "order": _hero_order_context(hero)})

func _choose_spell_decision(hero: Dictionary) -> Dictionary:
	if not rpg_spells_enabled or not hero.has("rpg_spells"):
		return {}
	var state: Variant = hero.get("rpg_spells", {})
	if typeof(state) != TYPE_DICTIONARY or (state as Dictionary).is_empty():
		return {}
	var order := _hero_order_context(hero)
	var decision: Dictionary = decision_service.choose_rpg_spell(hero, party, enemies, {"spells": state, "order": order})
	if not order.is_empty() and String(decision.get("action", "")) != "none":
		decision["order_id"] = String(order.get("id", ""))
		var order_target_id := String(order.get("target_id", ""))
		if not order_target_id.is_empty():
			decision["order_target_id"] = order_target_id
	return decision

func _spell_slot_available(state: Dictionary, spell_level: int) -> bool:
	if spell_level <= 0:
		return true
	var slots: Variant = state.get("slots_remaining", {})
	if typeof(slots) != TYPE_DICTIONARY:
		return false
	return int((slots as Dictionary).get(str(spell_level), 0)) > 0

# Списывает ячейку заклинания (для заговоров уровня 0 не требуется) и возвращает
# остаток ячейки (-1 для заговоров/при отсутствии ячейки).
func _consume_spell_slot(state: Dictionary, spell_level: int) -> int:
	if spell_level <= 0:
		return -1
	var slots: Variant = state.get("slots_remaining", {})
	if typeof(slots) != TYPE_DICTIONARY:
		return -1
	var slot_dict: Dictionary = slots
	var key := str(spell_level)
	var remaining := int(slot_dict.get(key, 0))
	if remaining <= 0:
		return -1
	slot_dict[key] = remaining - 1
	state["slots_remaining"] = slot_dict
	return remaining - 1

## Заклинание героя (срез 6): лечение (`spell_mending_light`: кубик лечения +
# модификатор заклинательной характеристики) или урон (база обычной атаки +
# кубик урона; `spell_cinder_fan` — по всем живым врагам, кубик урона бросается
# один раз). Расходует действие героя и ячейку (кроме заговоров уровня 0).
# Возвращает код результата: 0 — не применено, 2 — действие израсходовано.
func _process_rpg_spell(hero: Dictionary, decision: Dictionary) -> int:
	if not rpg_spells_enabled or not hero.has("rpg_spells"):
		return 0
	var state_value: Variant = hero.get("rpg_spells", {})
	if typeof(state_value) != TYPE_DICTIONARY or (state_value as Dictionary).is_empty():
		return 0
	var state: Dictionary = state_value
	var spells_value: Variant = state.get("spells", {})
	if typeof(spells_value) != TYPE_DICTIONARY:
		return 0
	var spells: Dictionary = spells_value
	var spell_id := String(decision.get("spell_id", ""))
	if spell_id.is_empty() or not spells.has(spell_id):
		return 0
	if typeof(spells[spell_id]) != TYPE_DICTIONARY:
		return 0
	var spell: Dictionary = spells[spell_id]
	if String(spell.get("casting_time", "action")) != "action":
		return 0
	var spell_level := int(spell.get("level", 0))
	if not _spell_slot_available(state, spell_level):
		return 0
	var spell_name := String(spell.get("name", spell_id))
	var category := String(decision.get("category", ""))
	var reason := String(decision.get("reason", ""))
	var explanation := String(decision.get("explanation", ""))
	var actor_name := String(hero.get("name", ""))
	# Заклинание-состояние на себя (Щит веры): тратит действие и ячейку,
	# накладывает состояния из `spell.conditions` (цель — заклинатель).
	if category == "buff":
		if not rpg_conditions_enabled:
			return 0
		var buff_conditions: Array = _spell_condition_list(spell, "self")
		if buff_conditions.is_empty():
			return 0
		var buff_slot_remaining := _consume_spell_slot(state, spell_level)
		battle_event.emit(_add_decision_order_fields({
			"type": "spell_cast",
			"spell_id": spell_id,
			"spell_name": spell_name,
			"spell_level": spell_level,
			"category": "buff",
			"actor": actor_name,
			"actor_id": String(hero.get("id", "")),
			"target": actor_name,
			"heal": 0,
			"hp": int(hero.get("hp", 0)),
			"damage": 0,
			"target_hp": 0,
			"target_id": "",
			"area": false,
			"slot_remaining": buff_slot_remaining,
			"decision_reason": reason,
			"explanation": explanation
		}, decision))
		for condition in buff_conditions:
			_apply_condition(hero, condition, spell_id)
		return 2
	if category == "heal":
		var healing_dice := String(spell.get("healing_dice", ""))
		var heal_roll: int = rpg_service.roll_dice(healing_dice, rng)
		if heal_roll <= 0:
			return 0
		var heal_amount := maxi(0, heal_roll + int(state.get("casting_modifier", 0)))
		if heal_amount <= 0:
			return 0
		var hp_before := int(hero.get("hp", 0))
		var max_hp := maxi(1, int(hero.get("max_hp", hp_before)))
		var hp_after := mini(max_hp, hp_before + heal_amount)
		var actual_heal := hp_after - hp_before
		if actual_heal <= 0:
			return 0
		var heal_conditions: Array = _spell_condition_list(spell, "self")
		var heal_slot_remaining := _consume_spell_slot(state, spell_level)
		hero["hp"] = hp_after
		battle_event.emit(_add_decision_order_fields({
			"type": "spell_cast",
			"spell_id": spell_id,
			"spell_name": spell_name,
			"spell_level": spell_level,
			"category": "heal",
			"actor": actor_name,
			"actor_id": String(hero.get("id", "")),
			"target": actor_name,
			"heal": actual_heal,
			"hp": hp_after,
			"damage": 0,
			"target_hp": 0,
			"target_id": "",
			"area": false,
			"slot_remaining": heal_slot_remaining,
			"decision_reason": reason,
			"explanation": explanation
		}, decision))
		# Self-состояния лечащего заклинания (например, «Щит веры» на «Тёплом
		# свете») накладываются на заклинателя после успешного лечения.
		for condition in heal_conditions:
			_apply_condition(hero, condition, spell_id)
		return 2
	# Чистый контроль (срез расширения каталогов): заклинание без урона и лечения
	# с вражескими состояниями (Hold Person, Web, Blindness/Deafness и т.п.).
	# Тратит действие и ячейку, цель проходит спасбросок (если задан); состояния
	# накладываются только при провале спасброска (или без спасброска).
	if category == "control":
		if not rpg_conditions_enabled:
			return 0
		var control_conditions: Array = _spell_condition_list(spell, "enemy")
		if control_conditions.is_empty():
			return 0
		# Цель контроля — живой враг, у которого ещё нет всех состояний этого
		# заклинания (иначе контроль тратился бы на уже подконтрольную цель).
		var control_target: Dictionary = _control_target_for_spell(enemies, spell, _order_preferred_enemy_id(hero))
		if control_target.is_empty():
			return 0
		if int(control_target.get("hp", 0)) <= 0 or not bool(control_target.get("alive", true)):
			return 0
		var control_slot_remaining := _consume_spell_slot(state, spell_level)
		var control_save_ability := _spell_save_ability(spell)
		var control_save_dc := int(spell.get("save_dc", 0))
		var control_use_saves: bool = rpg_saving_throws_enabled and not control_save_ability.is_empty() and control_save_dc > 0
		var control_save := {}
		if control_use_saves:
			control_save = _roll_spell_save(control_target, control_save_ability, control_save_dc)
		var control_event := _with_enemy_identity({
			"type": "spell_cast",
			"spell_id": spell_id,
			"spell_name": spell_name,
			"spell_level": spell_level,
			"category": "control",
			"actor": actor_name,
			"actor_id": String(hero.get("id", "")),
			"target": String(control_target.get("name", "")),
			"target_id": String(control_target.get("id", "")),
			"damage": 0,
			"target_hp": int(control_target.get("hp", 0)),
			"heal": 0,
			"hp": int(hero.get("hp", 0)),
			"area": false,
			"slot_remaining": control_slot_remaining,
			"decision_reason": reason,
			"explanation": explanation
		}, control_target, "target")
		if not control_save.is_empty():
			control_event["save_ability"] = control_save_ability
			control_event["save_roll"] = int(control_save["roll"])
			control_event["save_modifier"] = int(control_save["modifier"])
			control_event["save_total"] = int(control_save["total"])
			control_event["save_dc"] = control_save_dc
			control_event["saved"] = bool(control_save["saved"])
		battle_event.emit(_add_decision_order_fields(control_event, decision))
		var control_saved := not control_save.is_empty() and bool(control_save.get("saved", false))
		if not control_saved:
			for condition in control_conditions:
				_apply_condition(control_target, condition, spell_id)
		return 2
	if category != "damage":
		return 0
	var damage_dice := String(spell.get("damage_dice", ""))
	var spell_damage_roll := 0
	if not damage_dice.is_empty():
		spell_damage_roll = rpg_service.roll_dice(damage_dice, rng)
	if spell_damage_roll <= 0:
		return 0
	var area := bool(decision.get("area", false))
	var targets: Array[Dictionary] = []
	if area:
		targets = _living(enemies)
	else:
		var target_decision: Dictionary = decision_service.choose_attack_target(hero, party, enemies, _attack_decision_context(hero))
		var primary_target: Dictionary = _find_living_enemy_by_id(enemies, String(target_decision.get("target_id", "")))
		if primary_target.is_empty():
			var living := _living(enemies)
			if living.is_empty():
				return 0
			primary_target = living[0]
		targets.append(primary_target)
	if targets.is_empty():
		return 0
	var slot_remaining := _consume_spell_slot(state, spell_level)
	var damage_conditions: Array = _spell_condition_list(spell, "enemy")
	# Спасбросок цели (срез 12): для заклинаний с `saving_throw` при включённом
	# правиле `rpg_saving_throws_enabled` каждая цель бросает d20 + модификатор
	# спасброска против `save_dc`; успех — урон вдвое меньше (минимум 1), провал —
	# полный урон. Без правила броски не выполняются (старое поведение).
	var save_ability := _spell_save_ability(spell)
	var save_dc := int(spell.get("save_dc", 0))
	var use_saves: bool = rpg_saving_throws_enabled and not save_ability.is_empty() and save_dc > 0
	for target in targets:
		if int(target.get("hp", 0)) <= 0 or not bool(target.get("alive", true)):
			continue
		var base_damage := maxi(1, int(hero.get("attack", 0)) - _effective_defense(target) + rng.randi_range(-hero_damage_spread, hero_damage_spread))
		var damage := base_damage + spell_damage_roll
		var save_result := {}
		if use_saves:
			save_result = _roll_spell_save(target, save_ability, save_dc)
			if bool(save_result.get("saved", false)):
				damage = maxi(1, damage / 2)
		target["hp"] = maxi(0, int(target["hp"]) - damage)
		var spell_event := _with_enemy_identity({
			"type": "spell_cast",
			"spell_id": spell_id,
			"spell_name": spell_name,
			"spell_level": spell_level,
			"category": "damage",
			"actor": actor_name,
			"actor_id": String(hero.get("id", "")),
			"target": String(target.get("name", "")),
			"target_id": String(target.get("id", "")),
			"damage": damage,
			"target_hp": int(target["hp"]),
			"heal": 0,
			"hp": 0,
			"area": area,
			"slot_remaining": slot_remaining,
			"decision_reason": reason,
			"explanation": explanation
		}, target, "target")
		if not save_result.is_empty():
			spell_event["save_ability"] = save_ability
			spell_event["save_roll"] = int(save_result["roll"])
			spell_event["save_modifier"] = int(save_result["modifier"])
			spell_event["save_total"] = int(save_result["total"])
			spell_event["save_dc"] = save_dc
			spell_event["saved"] = bool(save_result["saved"])
		battle_event.emit(_add_decision_order_fields(spell_event, decision))
		if int(target["hp"]) == 0:
			battle_event.emit(_enemy_defeated_event(target))
		else:
			# Состояние на цель («Наведённая цель» и дебаффы вроде «Отравления»):
			# только по выжившей цели и только если она не преуспела в спасброске.
			var target_saved := use_saves and bool(save_result.get("saved", false))
			if not target_saved:
				for condition in damage_conditions:
					_apply_condition(target, condition, spell_id)
	return 2

# Характеристика спасброска заклинания из состояния `spell_state` (STR..CHA);
# пустая строка — заклинание без спасброска.
func _spell_save_ability(spell: Dictionary) -> String:
	var raw: Variant = spell.get("saving_throw", "")
	if typeof(raw) != TYPE_STRING:
		return ""
	var ability := String(raw).strip_edges()
	if not RpgCombatService.ABILITY_IDS.has(ability):
		return ""
	return ability

# Бросок спасброска цели против `dc`: d20 (`rng.randi_range(1, 20)`) +
# модификатор спасброска юнита (`RpgCombatService.unit_save_modifier`), успех
# при `total >= dc` (без автоуспеха/автопровала на 1/20). Возвращает
# `{roll, modifier, total, saved}`; `rng` расходуется ровно один раз.
func _roll_spell_save(target: Dictionary, ability_id: String, dc: int) -> Dictionary:
	var roll := rng.randi_range(1, 20)
	var modifier := 0
	if not rpg_catalogs.is_empty():
		modifier = rpg_service.unit_save_modifier(target, ability_id, rpg_catalogs)
	var total := roll + modifier
	return {
		"roll": roll,
		"modifier": modifier,
		"total": total,
		"saved": total >= dc
	}

## Расходник лечит владельца по `heal_dice` предмета. С этапа 18 (балансовый
## проход, `docs/BALANCE_PASS.md` / `docs/RPG_INVENTORY_CONSUMABLES.md`) приём
## расходника не расходует действие героя (адаптация: «зелье — бонусное
## действие»): после него герой в этом же ходу может применить «Рывок
## действия»/атакующее заклинание/обычную атаку; лечащая способность или
## лечащее заклинание с `activation: "action"` по-прежнему тратят действие и
## заменяют расходник в цепочке приоритетов. Возвращает код результата:
## 0 — не применено, 1 — применено без расхода действия.
func _process_rpg_consumable(hero: Dictionary, decision: Dictionary) -> int:
	if not rpg_consumables_enabled or not hero.has("rpg_consumables"):
		return 0
	var state: Variant = hero.get("rpg_consumables", {})
	if typeof(state) != TYPE_DICTIONARY or (state as Dictionary).is_empty():
		return 0
	var consumables: Dictionary = state
	if String(decision.get("action", "")) != "consumable":
		return 0
	var item_id := String(decision.get("item_id", ""))
	if not consumables.has(item_id):
		return 0
	if typeof(consumables[item_id]) != TYPE_DICTIONARY:
		return 0
	var item: Dictionary = consumables[item_id]
	if int(item.get("quantity_remaining", 0)) <= 0:
		return 0
	var heal_dice := String(item.get("heal_dice", ""))
	var heal_amount: int = rpg_service.roll_dice(heal_dice, rng)
	if heal_amount <= 0:
		return 0
	var hp_before := int(hero.get("hp", 0))
	var max_hp := maxi(1, int(hero.get("max_hp", hp_before)))
	var hp_after := mini(max_hp, hp_before + heal_amount)
	var actual_heal := hp_after - hp_before
	if actual_heal <= 0:
		return 0
	item["quantity_remaining"] = int(item["quantity_remaining"]) - 1
	hero["hp"] = hp_after
	_record_consumable_use(String(hero.get("id", "")), item_id)
	battle_event.emit(_add_decision_order_fields({
		"type": "consumable_used",
		"item_id": item_id,
		"item_name": String(item.get("name", item_id)),
		"actor": String(hero.get("name", "")),
		"actor_id": String(hero.get("id", "")),
		"target": String(hero.get("name", "")),
		"heal": actual_heal,
		"hp": hp_after,
		"quantity_remaining": int(item["quantity_remaining"]),
		"decision_reason": String(decision.get("reason", "")),
		"explanation": String(decision.get("explanation", ""))
	}, decision))
	return 1

func _record_consumable_use(hero_id: String, item_id: String) -> void:
	var normalized_hero_id := hero_id.strip_edges()
	var normalized_item_id := item_id.strip_edges()
	if normalized_hero_id.is_empty() or normalized_item_id.is_empty():
		return
	if not rpg_consumable_usage.has(normalized_hero_id):
		rpg_consumable_usage[normalized_hero_id] = {}
	var usage: Dictionary = rpg_consumable_usage[normalized_hero_id]
	usage[normalized_item_id] = int(usage.get(normalized_item_id, 0)) + 1
	rpg_consumable_usage[normalized_hero_id] = usage

## Копия карты израсходованных за бой предметов: `hero_id → {item_id: count}`.
func get_rpg_consumable_usage() -> Dictionary:
	return rpg_consumable_usage.duplicate(true)

## Возвращает код результата: 0 — не применено, 1 — применено без расхода
## действия (доп. атака «Рывка действия», лечение с не-action активацией),
## 2 — действие израсходовано (обычная атака в этом раунде пропускается).
## Обработка активной способности героя. Возвращает код результата:
## 0 — не применено, 1 — применено без расхода действия (bonus/free),
## 2 — действие израсходовано (action).
## Семантика по эффектам каталога (этап 39 — обобщение для homebrew-классов):
## - `action_grant` (`extra_action`): дополнительная атака (как «Рывок действия»);
## - `heal`: лечение по кубику (Второе дыхание/Молитва/Возложение рук/мази/тотемы);
## - `damage_bonus`: атакующая способность («база обычной атаки + кубик» по
##   выбранной цели, как атакующие заклинания); при `self_damage` герой сначала
##   платит HP (не ниже 1 HP — цена не убивает);
## - `condition_apply`: наложение состояния из каталога `conditions`: на врага
##   (attack_advantage/attack_disadvantage) или на себя (defense_bonus).
func _process_rpg_ability(hero: Dictionary, decision: Dictionary) -> int:
	if not rpg_abilities_enabled or not hero.has("rpg_abilities"):
		return 0
	var state: Variant = hero.get("rpg_abilities", {})
	if typeof(state) != TYPE_DICTIONARY or (state as Dictionary).is_empty():
		return 0
	var abilities: Dictionary = state
	if String(decision.get("action", "")) != "ability":
		return 0
	var ability_id := String(decision.get("ability_id", ""))
	if not abilities.has(ability_id):
		return 0
	if typeof(abilities[ability_id]) != TYPE_DICTIONARY:
		return 0
	var ability: Dictionary = abilities[ability_id]
	if int(ability.get("uses_remaining", 0)) <= 0:
		return 0
	var ability_name := String(ability.get("name", ability_id))
	var reason := String(decision.get("reason", ""))
	var explanation := String(decision.get("explanation", ""))
	var activation := String(ability.get("activation", "action"))
	var result_code := 2 if activation == "action" else 1
	var effects := _ability_effects(ability)
	# 1) Дополнительное действие (Рывок действия / Приказ: удар).
	if _effects_contain_type(effects, "action_grant"):
		var grant_value := _first_effect_string(effects, "action_grant", "value")
		if grant_value == "extra_action":
			ability["uses_remaining"] = int(ability["uses_remaining"]) - 1
			battle_event.emit(_add_decision_order_fields({
				"type": "ability_used",
				"ability_id": ability_id,
				"ability_name": ability_name,
				"actor": String(hero.get("name", "")),
				"actor_id": String(hero.get("id", "")),
				"target": "",
				"heal": 0,
				"hp": int(hero.get("hp", 0)),
				"uses_remaining": int(ability["uses_remaining"]),
				"decision_reason": reason,
				"explanation": explanation
			}, decision))
			var living_enemies := _living(enemies)
			if living_enemies.is_empty():
				return 0
			var extra_decision: Dictionary = decision_service.choose_attack_target(hero, party, enemies, _attack_decision_context(hero))
			var extra_target: Dictionary = _find_living_enemy_by_id(enemies, String(extra_decision.get("target_id", "")))
			if extra_target.is_empty():
				extra_target = living_enemies[0]
			_perform_hero_attack(hero, extra_target, extra_decision)
			return 1
	# 2) Лечащие способности по эффекту `heal` из каталога.
	if _effects_contain_type(effects, "heal"):
		var heal_amount: int = rpg_service.heal_roll(ability, rng)
		if heal_amount <= 0:
			return 0
		heal_amount += _passive_heal_bonus(hero)
		var hp_before := int(hero.get("hp", 0))
		var max_hp := maxi(1, int(hero.get("max_hp", hp_before)))
		var hp_after := mini(max_hp, hp_before + heal_amount)
		var actual_heal := hp_after - hp_before
		if actual_heal <= 0:
			return 0
		ability["uses_remaining"] = int(ability["uses_remaining"]) - 1
		hero["hp"] = hp_after
		battle_event.emit(_add_decision_order_fields({
			"type": "ability_used",
			"ability_id": ability_id,
			"ability_name": ability_name,
			"actor": String(hero.get("name", "")),
			"actor_id": String(hero.get("id", "")),
			"target": String(hero.get("name", "")),
			"heal": actual_heal,
			"hp": hp_after,
			"uses_remaining": int(ability["uses_remaining"]),
			"decision_reason": reason,
			"explanation": explanation
		}, decision))
		return 2 if activation == "action" else 1
	# 3) Атакующая способность (`damage_bonus` + опционально `self_damage`).
	var damage_dice := _first_effect_string(effects, "damage_bonus", "value")
	if not damage_dice.is_empty():
		var living_enemies := _living(enemies)
		if living_enemies.is_empty():
			return 0
		var dice_roll: int = rpg_service.roll_dice(damage_dice, rng)
		if dice_roll <= 0:
			return 0
		var target_decision: Dictionary = decision_service.choose_attack_target(hero, party, enemies, _attack_decision_context(hero))
		var target: Dictionary = _find_living_enemy_by_id(enemies, String(target_decision.get("target_id", "")))
		if target.is_empty():
			target = living_enemies[0]
		var self_cost := _first_effect_int(effects, "self_damage", "amount")
		var actual_self_damage := 0
		var hp_before := int(hero.get("hp", 0))
		if self_cost > 0 and hp_before > 1:
			actual_self_damage = mini(self_cost, hp_before - 1)
			hero["hp"] = hp_before - actual_self_damage
		var base_damage := maxi(1, int(hero.get("attack", 0)) - _effective_defense(target) + rng.randi_range(-hero_damage_spread, hero_damage_spread))
		var total_damage := base_damage + dice_roll
		target["hp"] = maxi(0, int(target.get("hp", 0)) - total_damage)
		ability["uses_remaining"] = int(ability["uses_remaining"]) - 1
		battle_event.emit(_add_decision_order_fields(_with_enemy_identity({
			"type": "ability_used",
			"ability_id": ability_id,
			"ability_name": ability_name,
			"actor": String(hero.get("name", "")),
			"actor_id": String(hero.get("id", "")),
			"target": String(target.get("name", "")),
			"target_id": String(target.get("id", "")),
			"damage": total_damage,
			"target_hp": int(target.get("hp", 0)),
			"self_damage": actual_self_damage,
			"heal": 0,
			"hp": int(hero.get("hp", 0)),
			"uses_remaining": int(ability["uses_remaining"]),
			"decision_reason": reason,
			"explanation": explanation
		}, target, "target"), decision))
		if int(target.get("hp", 0)) == 0:
			battle_event.emit(_enemy_defeated_event(target))
		return result_code
	# 4) Наложение состояния (`condition_apply`): на себя (бафф защиты) или на
	# врага (дебафф: преимущество/помеха).
	if _effects_contain_type(effects, "condition_apply"):
		if not rpg_conditions_enabled:
			return 0
		var condition_target := String(ability.get("condition_target", ""))
		var raw_conditions: Variant = ability.get("conditions", [])
		if typeof(raw_conditions) != TYPE_ARRAY or (raw_conditions as Array).is_empty():
			return 0
		var conditions_list: Array = raw_conditions
		var raw_condition_ids: Variant = ability.get("condition_ids", [])
		var condition_ids: Array = raw_condition_ids if typeof(raw_condition_ids) == TYPE_ARRAY else []
		var first_condition_id := ""
		var first_condition_name := ""
		if not conditions_list.is_empty() and typeof(conditions_list[0]) == TYPE_DICTIONARY:
			first_condition_id = String((conditions_list[0] as Dictionary).get("id", ""))
			first_condition_name = String((conditions_list[0] as Dictionary).get("name", first_condition_id))
		if condition_target == "self":
			var active: Dictionary = _conditions_of(hero)
			var all_active := true
			for condition_id_value in condition_ids:
				if not active.has(String(condition_id_value)):
					all_active = false
					break
			if all_active:
				return 0
			ability["uses_remaining"] = int(ability["uses_remaining"]) - 1
			for condition in conditions_list:
				if typeof(condition) == TYPE_DICTIONARY:
					_apply_condition(hero, condition, ability_id)
			battle_event.emit(_add_decision_order_fields({
				"type": "ability_used",
				"ability_id": ability_id,
				"ability_name": ability_name,
				"actor": String(hero.get("name", "")),
				"actor_id": String(hero.get("id", "")),
				"target": String(hero.get("name", "")),
				"condition_id": first_condition_id,
				"condition_name": first_condition_name,
				"heal": 0,
				"hp": int(hero.get("hp", 0)),
				"uses_remaining": int(ability["uses_remaining"]),
				"decision_reason": reason,
				"explanation": explanation
			}, decision))
			return result_code
		if condition_target == "enemy":
			var target := _condition_ability_target(enemies, condition_ids, _order_preferred_enemy_id(hero))
			if target.is_empty():
				return 0
			ability["uses_remaining"] = int(ability["uses_remaining"]) - 1
			for condition in conditions_list:
				if typeof(condition) == TYPE_DICTIONARY:
					_apply_condition(target, condition, ability_id)
			battle_event.emit(_add_decision_order_fields(_with_enemy_identity({
				"type": "ability_used",
				"ability_id": ability_id,
				"ability_name": ability_name,
				"actor": String(hero.get("name", "")),
				"actor_id": String(hero.get("id", "")),
				"target": String(target.get("name", "")),
				"target_id": String(target.get("id", "")),
				"condition_id": first_condition_id,
				"condition_name": first_condition_name,
				"damage": 0,
				"target_hp": int(target.get("hp", 0)),
				"heal": 0,
				"hp": int(hero.get("hp", 0)),
				"uses_remaining": int(ability["uses_remaining"]),
				"decision_reason": reason,
				"explanation": explanation
			}, target, "target"), decision))
			return result_code
		return 0
	return 0

func _ability_is_heal(hero: Dictionary, ability_id: String) -> bool:
	if ability_id.is_empty() or not hero.has("rpg_abilities"):
		return false
	var abilities_value: Variant = hero.get("rpg_abilities", {})
	if typeof(abilities_value) != TYPE_DICTIONARY or not (abilities_value as Dictionary).has(ability_id):
		return false
	var ability_value: Variant = (abilities_value as Dictionary)[ability_id]
	if typeof(ability_value) != TYPE_DICTIONARY:
		return false
	return _effects_contain_type(_ability_effects(ability_value as Dictionary), "heal")

func _ability_effects(ability: Dictionary) -> Array:
	var raw: Variant = ability.get("effects", [])
	if typeof(raw) != TYPE_ARRAY:
		return []
	return raw as Array

func _effects_contain_type(effects: Array, effect_type: String) -> bool:
	for effect in effects:
		if typeof(effect) == TYPE_DICTIONARY and String((effect as Dictionary).get("type", "")) == effect_type:
			return true
	return false

func _first_effect_string(effects: Array, effect_type: String, key: String) -> String:
	for effect in effects:
		if typeof(effect) == TYPE_DICTIONARY and String((effect as Dictionary).get("type", "")) == effect_type:
			var value: Variant = (effect as Dictionary).get(key, "")
			if typeof(value) == TYPE_STRING:
				return String(value).strip_edges()
	return ""

func _first_effect_int(effects: Array, effect_type: String, key: String) -> int:
	for effect in effects:
		if typeof(effect) == TYPE_DICTIONARY and String((effect as Dictionary).get("type", "")) == effect_type:
			var value: Variant = (effect as Dictionary).get(key, 0)
			if typeof(value) == TYPE_INT:
				return int(value)
			if typeof(value) == TYPE_FLOAT and is_finite(float(value)) and float(value) == floor(float(value)):
				return int(value)
	return 0

func _condition_ability_target(enemies: Array[Dictionary], condition_ids: Array, preferred_enemy_id: String = "") -> Dictionary:
	var living := _living(enemies)
	if living.is_empty():
		return {}
	# Приказ focus_target: если приоритетная цель ещё не под нужным состоянием —
	# способность направляется в неё (если допустимо), иначе обычный выбор.
	if not preferred_enemy_id.is_empty() and not condition_ids.is_empty():
		var preferred := _find_living_enemy_by_id(enemies, preferred_enemy_id)
		if not preferred.is_empty():
			var preferred_active: Dictionary = _conditions_of(preferred)
			var preferred_lacks := false
			for condition_value in condition_ids:
				if not preferred_active.has(String(condition_value)):
					preferred_lacks = true
					break
			if preferred_lacks:
				return preferred
	if condition_ids.is_empty():
		return living[0]
	for enemy in living:
		var active: Dictionary = _conditions_of(enemy)
		var has_all := true
		for condition_value in condition_ids:
			if not active.has(String(condition_value)):
				has_all = false
				break
		if not has_all:
			return enemy
	return {}

# Проверка попадания d20 (правило `rpg_attack_rolls_enabled`, этап 24):
# натуральная 1 — промах, натуральная 20 — попадание; иначе попадание при
# `roll + attack >= 10 + defense` (AC = defense + 10). Урон при попадании и
# крит считаются как раньше; заклинания проверку попадания не используют.
# С этапа 26 (срез 11) `defense` — эффективная защита цели с учётом состояний
# (`defense_bonus`, например «Под защитой» +2), а бросок может идти с
# преимуществом/помехой (`_roll_attack_d20`).
func _attack_roll_hits(attack_value: int, defense_value: int, roll: int) -> bool:
	if roll <= 1:
		return false
	if roll >= 20:
		return true
	return roll + attack_value >= 10 + defense_value

# Бросок d20 атаки с преимуществом/помехой (срез 11): преимущество — лучший из
# двух d20, помеха — худший из двух; преимущество и помеха взаимно гасятся
# (один d20, как в источнике). Возвращает `{roll, rolls, mode}`: `mode` —
# "advantage", "disadvantage" или "" (обычный бросок); `rolls` — выпавшие кости.
func _roll_attack_d20(advantage: bool, disadvantage: bool) -> Dictionary:
	var first := rng.randi_range(1, 20)
	if advantage == disadvantage:
		return {"roll": first, "rolls": [first], "mode": ""}
	var second := rng.randi_range(1, 20)
	if advantage:
		return {"roll": maxi(first, second), "rolls": [first, second], "mode": "advantage"}
	return {"roll": mini(first, second), "rolls": [first, second], "mode": "disadvantage"}

# --- Состояния в бою (срез 11, TD-43) ---------------------------------------
# Runtime-состояния юнита: `unit["rpg_conditions"]` = {condition_id: {id, name,
# remaining_rounds, duration_rounds, defense_bonus, attack_advantage,
# attack_disadvantage}}. Накладываются заклинаниями с `condition_ids`
# («Щит веры» → «Под защитой», «Путеводный луч» → «Наведённая цель»);
# `remaining_rounds == 0` — до конца боя. Условие `attack_advantage` на юните
# означает преимущество атакующих по нему (расходуется после первого броска
# атаки по нему); `attack_disadvantage` — помеха его собственным броскам атаки.

func _conditions_of(unit: Dictionary) -> Dictionary:
	var raw: Variant = unit.get("rpg_conditions", null)
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	return raw

# Накладывает нормализованное состояние (`RpgCombatService.spell_state`) на
# юнита; повторное наложение заменяет запись и обновляет длительность.
func _apply_condition(unit: Dictionary, condition: Dictionary, source: String = "") -> void:
	if not rpg_conditions_enabled:
		return
	var condition_id := String(condition.get("id", "")).strip_edges()
	if condition_id.is_empty():
		return
	var duration_rounds := maxi(0, int(condition.get("duration_rounds", 0)))
	var entry := {
		"id": condition_id,
		"name": String(condition.get("name", condition_id)),
		"remaining_rounds": duration_rounds,
		"duration_rounds": duration_rounds,
		"defense_bonus": int(condition.get("defense_bonus", 0)),
		"attack_advantage": bool(condition.get("attack_advantage", false)),
		"attack_disadvantage": bool(condition.get("attack_disadvantage", false)),
		# Преимущество «Наведённой цели» расходуется первым броском атаки по
		# цели; постоянные состояния (blinded/restrained/prone/stunned/
		# paralyzed) дают преимущество до конца длительности.
		"consume_advantage": bool(condition.get("consume_advantage", condition_id == "condition_helped"))
	}
	var conditions: Dictionary = _conditions_of(unit)
	conditions[condition_id] = entry
	unit["rpg_conditions"] = conditions
	battle_event.emit(_with_enemy_identity({
		"type": "condition_applied",
		"condition_id": condition_id,
		"condition_name": String(entry["name"]),
		"target": String(unit.get("name", "")),
		"target_id": String(unit.get("id", "")),
		"source": source,
		"duration_rounds": duration_rounds
	}, unit, "target"))

# Снимает состояние с юнита (ключ — исходный ключ словаря `rpg_conditions`,
# включая нестроковый у малформленной записи); при `emit_expired` эмитит
# `condition_expired` (`reason`: "consumed" — использовано атакой, "expired" —
# истекла длительность).
func _remove_condition(unit: Dictionary, condition_id: Variant, emit_expired: bool = false, reason: String = "expired") -> void:
	var conditions: Dictionary = _conditions_of(unit)
	if not conditions.has(condition_id):
		return
	var raw_entry: Variant = conditions[condition_id]
	var event_condition_id := str(condition_id)
	var condition_name := event_condition_id
	if typeof(raw_entry) == TYPE_DICTIONARY:
		var entry_dict: Dictionary = raw_entry
		event_condition_id = str(entry_dict.get("id", condition_id))
		condition_name = str(entry_dict.get("name", event_condition_id))
	conditions.erase(condition_id)
	unit["rpg_conditions"] = conditions
	if emit_expired:
		battle_event.emit(_with_enemy_identity({
			"type": "condition_expired",
			"condition_id": event_condition_id,
			"condition_name": condition_name,
			"target": String(unit.get("name", "")),
			"target_id": String(unit.get("id", "")),
			"reason": reason
		}, unit, "target"))

# Расходует преимущество атакующих против цели («Наведённая цель») после броска
# атаки по ней — независимо от попадания (как `_consume_helped` в источнике).
# Снимаются только расходуемые состояния с флагом `attack_advantage`
# (`consume_advantage`: по умолчанию true только для `condition_helped`;
# blinded/restrained/prone/stunned/paralyzed сохраняются до конца длительности).
# Остальные эффекты, включая defense_bonus, не затрагиваются.
func _consume_attack_advantage(target: Dictionary) -> void:
	if not rpg_conditions_enabled:
		return
	var conditions: Dictionary = _conditions_of(target)
	var to_remove: Array = []
	for key in conditions.keys():
		var entry: Variant = conditions[key]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var entry_dict: Dictionary = entry
		if not bool(entry_dict.get("attack_advantage", false)):
			continue
		var consumes := false
		if entry_dict.has("consume_advantage"):
			consumes = bool(entry_dict.get("consume_advantage", false))
		else:
			consumes = String(entry_dict.get("id", "")) == "condition_helped"
		if consumes:
			to_remove.append(key)
	for condition_key in to_remove:
		_remove_condition(target, condition_key, true, "consumed")

# Конец раунда: состояния с ограниченной длительностью теряют 1 раунд;
# достигшие 0 снимаются с событием `condition_expired` (reason "expired").
# Погибшие юниты не тикаются (события для них не эмитятся).
func _tick_conditions() -> void:
	if not rpg_conditions_enabled:
		return
	for unit in party:
		_tick_unit_conditions(unit)
	for enemy in enemies:
		_tick_unit_conditions(enemy)

func _tick_unit_conditions(unit: Dictionary) -> void:
	if int(unit.get("hp", 0)) <= 0 or not bool(unit.get("alive", true)):
		return
	var conditions: Dictionary = _conditions_of(unit)
	if conditions.is_empty():
		return
	var expired: Array = []
	for key in conditions.keys():
		var entry: Variant = conditions[key]
		if typeof(entry) != TYPE_DICTIONARY:
			expired.append(key)
			continue
		var entry_dict: Dictionary = entry
		var remaining := int(entry_dict.get("remaining_rounds", 0))
		if remaining <= 0:
			continue
		remaining -= 1
		entry_dict["remaining_rounds"] = remaining
		conditions[key] = entry_dict
		if remaining <= 0:
			expired.append(key)
	unit["rpg_conditions"] = conditions
	for condition_key in expired:
		_remove_condition(unit, condition_key, true, "expired")

func _condition_defense_bonus(unit: Dictionary) -> int:
	if not rpg_conditions_enabled:
		return 0
	var total := 0
	for entry in _conditions_of(unit).values():
		if typeof(entry) == TYPE_DICTIONARY:
			total += int((entry as Dictionary).get("defense_bonus", 0))
	return total

# Защита с учётом состояний (`defense_bonus`), используется в проверке
# попадания и расчёте урона (аналогично бонусу экипировки и завесы).
func _effective_defense(unit: Dictionary) -> int:
	# Пассивные способности защиты (этап 39: homebrew defense_bonus) учитываются
	# в эффективной защите героя; у врагов rpg_passives нет.
	var passive_bonus := 0
	if unit.has("rpg_passives"):
		passive_bonus = maxi(0, rpg_service.passive_amount(_passive_state_of(unit), "defense_bonus"))
	return int(unit.get("defense", 0)) + _condition_defense_bonus(unit) + passive_bonus

# Есть ли у атакующих преимущество против этого юнита (`attack_advantage`).
func _condition_attack_advantage(unit: Dictionary) -> bool:
	if not rpg_conditions_enabled:
		return false
	for entry in _conditions_of(unit).values():
		if typeof(entry) == TYPE_DICTIONARY and bool((entry as Dictionary).get("attack_advantage", false)):
			return true
	return false

# Есть ли у юнита помеха на его броски атаки (`attack_disadvantage`).
func _condition_attack_disadvantage(unit: Dictionary) -> bool:
	if not rpg_conditions_enabled:
		return false
	for entry in _conditions_of(unit).values():
		if typeof(entry) == TYPE_DICTIONARY and bool((entry as Dictionary).get("attack_disadvantage", false)):
			return true
	return false

# Живая цель для заклинания контроля: первый враг, у которого нет всех
# состояний `condition_ids` заклинания; если таких нет — первая живая цель.
func _control_target_for_spell(enemies: Array[Dictionary], spell: Dictionary, preferred_enemy_id: String = "") -> Dictionary:
	var living := _living(enemies)
	if living.is_empty():
		return {}
	var raw_ids: Variant = spell.get("condition_ids", [])
	if typeof(raw_ids) != TYPE_ARRAY or (raw_ids as Array).is_empty():
		return living[0]
	# Приказ focus_target: контроль направляется в приоритетную цель, если она
	# ещё не под всеми состояниями заклинания; иначе — обычный выбор.
	if not preferred_enemy_id.is_empty():
		var preferred := _find_living_enemy_by_id(enemies, preferred_enemy_id)
		if not preferred.is_empty():
			var preferred_active: Dictionary = _conditions_of(preferred)
			var preferred_lacks := false
			for condition_value in (raw_ids as Array):
				if not preferred_active.has(String(condition_value)):
					preferred_lacks = true
					break
			if preferred_lacks:
				return preferred
	for enemy in living:
		var active: Dictionary = _conditions_of(enemy)
		var has_all := true
		for condition_value in (raw_ids as Array):
			if not active.has(String(condition_value)):
				has_all = false
				break
		if not has_all:
			return enemy
	return living[0]

# Нормализованные состояния заклинания для указанной цели ("self" | "enemy").
func _spell_condition_list(spell: Dictionary, target_kind: String) -> Array:
	if String(spell.get("condition_target", "")) != target_kind:
		return []
	var raw: Variant = spell.get("conditions", [])
	if typeof(raw) != TYPE_ARRAY:
		return []
	return raw as Array

# Добавляет к событию вражеской атаки поля броска d20 при включённом правиле.
## Добавляет к событию идентичность существа из контента (creature_id/variant),
## если юнит — враг из явного roster (этап 4). Префикс "actor"/"target" отличает
## сторону события; для legacy-врагов без creature_id поля не добавляются.
func _with_enemy_identity(event: Dictionary, unit: Dictionary, prefix: String) -> Dictionary:
	var creature_id := String(unit.get("creature_id", "")).strip_edges()
	var variant := String(unit.get("variant", "")).strip_edges()
	if not creature_id.is_empty() or not variant.is_empty():
		event["%s_creature_id" % prefix] = creature_id
		event["%s_variant" % prefix] = variant
	return event

## Событие поражения врага: несёт enemy_id/creature_id/variant (не только name),
## чтобы UI/EncounterResult сопоставляли существ по id даже при одинаковых именах.
func _enemy_defeated_event(target: Dictionary) -> Dictionary:
	var enemy_id := String(target.get("id", target.get("enemy_id", ""))).strip_edges()
	var creature_id := String(target.get("creature_id", "")).strip_edges()
	var variant := String(target.get("variant", "")).strip_edges()
	var event := {
		"type": "enemy_defeated",
		"target": String(target.get("name", "")),
		"target_id": enemy_id,
		"enemy_id": enemy_id,
		"creature_id": creature_id,
		"variant": variant,
		"target_creature_id": creature_id,
		"target_variant": variant,
	}
	return event

func _enemy_attack_event_fields(base: Dictionary, roll: int, rolls: Array, mode: String) -> Dictionary:
	if rpg_attack_rolls_enabled:
		base["attack_roll"] = roll
		base["attack_rolls"] = rolls
		if not mode.is_empty():
			base["attack_mode"] = mode
	return base

func _perform_hero_attack(hero: Dictionary, target: Dictionary, decision: Dictionary) -> void:
	if int(target.get("hp", 0)) <= 0 or not bool(target.get("alive", true)):
		return
	var attack_roll := 0
	var attack_rolls: Array = []
	var attack_mode := ""
	# Защита цели фиксируется до броска/расходования преимущества (симметрично
	# фазе врагов: снятие состояния не меняет защиту в этом же ударе).
	var target_defense := _effective_defense(target)
	if rpg_attack_rolls_enabled:
		var roll_result := _roll_attack_d20(_condition_attack_advantage(target), _condition_attack_disadvantage(hero))
		attack_roll = int(roll_result["roll"])
		attack_rolls = roll_result["rolls"]
		attack_mode = String(roll_result["mode"])
		_consume_attack_advantage(target)
		if not _attack_roll_hits(int(hero.attack), target_defense, attack_roll):
			var miss_event := _with_enemy_identity({
				"type": "hero_attack",
				"actor": String(hero.name),
				"actor_id": String(hero.get("id", "")),
				"target": String(target.name),
				"target_id": String(target.get("id", "")),
				"damage": 0,
				"target_hp": int(target.hp),
				"miss": true,
				"attack_roll": attack_roll,
				"attack_rolls": attack_rolls,
				"decision_reason": String(decision.get("reason", "")),
				"decision_score": float(decision.get("score", 0.0))
			}, target, "target")
			_add_decision_order_fields(miss_event, decision)
			if not attack_mode.is_empty():
				miss_event["attack_mode"] = attack_mode
			battle_event.emit(miss_event)
			return
	var base_damage := maxi(1, int(hero.attack) - target_defense + rng.randi_range(-hero_damage_spread, hero_damage_spread))
	var critical := false
	var critical_roll := 0
	var critical_threshold := 20
	if rpg_critical_enabled:
		critical_roll = rng.randi_range(1, 20)
		critical_threshold = _critical_threshold(hero)
		critical = critical_roll >= critical_threshold
	var passive_bonus := _consume_passive_damage_bonus(hero, target)
	var damage := base_damage + passive_bonus
	if critical:
		damage *= 2
	target.hp = maxi(0, int(target.hp) - damage)
	var attack_event := _with_enemy_identity({
		"type": "hero_attack",
		"actor": String(hero.name),
		"actor_id": String(hero.get("id", "")),
		"target": String(target.name),
		"target_id": String(target.get("id", "")),
		"damage": damage,
		"target_hp": int(target.hp),
		"decision_reason": String(decision.get("reason", "")),
		"decision_score": float(decision.get("score", 0.0))
	}, target, "target")
	_add_decision_order_fields(attack_event, decision)
	if rpg_attack_rolls_enabled:
		attack_event["attack_roll"] = attack_roll
		attack_event["attack_rolls"] = attack_rolls
		if not attack_mode.is_empty():
			attack_event["attack_mode"] = attack_mode
	if rpg_critical_enabled:
		attack_event["critical_roll"] = critical_roll
		attack_event["critical_threshold"] = critical_threshold
		if critical:
			attack_event["critical"] = true
	if passive_bonus > 0:
		attack_event["passive_bonus"] = passive_bonus
		attack_event["passive_id"] = "ability_colossus_slayer"
	battle_event.emit(attack_event)
	if int(target.hp) == 0:
		battle_event.emit(_enemy_defeated_event(target))

# Порог критического удара d20: 20 по умолчанию, ниже при пассивке
# ability_improved_critical (эффект critical_range из каталога). Принимаются
# только значения из whitelist каталога (15..20); берётся минимальный порог.
func _critical_threshold(hero: Dictionary) -> int:
	var threshold := 20
	var passives: Variant = _passive_state_of(hero)
	if typeof(passives) != TYPE_DICTIONARY:
		return threshold
	for entry in (passives as Dictionary).values():
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var effects: Variant = (entry as Dictionary).get("effects", [])
		if typeof(effects) != TYPE_ARRAY:
			continue
		for effect in (effects as Array):
			if typeof(effect) != TYPE_DICTIONARY:
				continue
			var effect_dict: Dictionary = effect
			if String(effect_dict.get("type", "")) != "critical_range":
				continue
			var amount: Variant = effect_dict.get("amount", 0)
			var is_integral: bool = typeof(amount) == TYPE_INT or (typeof(amount) == TYPE_FLOAT and is_finite(float(amount)) and float(amount) == floor(float(amount)))
			if not is_integral:
				continue
			var value := int(amount)
			if value >= 15 and value <= 20 and value < threshold:
				threshold = value
	return threshold

func _passive_state_of(hero: Dictionary) -> Variant:
	if not rpg_abilities_enabled:
		return {}
	return hero.get("rpg_passives", {})

func _passive_extra_attacks(hero: Dictionary) -> int:
	return maxi(0, rpg_service.passive_amount(_passive_state_of(hero), "extra_attack"))

func _passive_heal_bonus(hero: Dictionary) -> int:
	return maxi(0, rpg_service.passive_amount(_passive_state_of(hero), "heal_bonus"))

# Добивающий удар: +1d8 урона по уже раненой цели, не чаще одного раза за ход героя.
func _consume_passive_damage_bonus(hero: Dictionary, target: Dictionary) -> int:
	var dice := rpg_service.passive_dice(_passive_state_of(hero), "damage_bonus")
	if dice.is_empty():
		return 0
	var target_hp := int(target.get("hp", 0))
	var target_max_hp := int(target.get("max_hp", target_hp))
	if target_hp <= 0 or target_hp >= target_max_hp:
		return 0
	var round_state: Variant = hero.get("rpg_passive_round", {})
	if typeof(round_state) != TYPE_DICTIONARY:
		return 0
	var state: Dictionary = round_state
	if bool(state.get("slayer_used", false)):
		return 0
	var bonus := maxi(0, rpg_service.roll_dice(dice, rng))
	if bonus <= 0:
		return 0
	state["slayer_used"] = true
	hero["rpg_passive_round"] = state
	return bonus

## Legacy-адаптер: старый «Тактический приказ» = приказ `focus_target` без
## явной цели (первая живая цель) + прежнее событие `focus_order`.
func issue_focus_order() -> void:
	var result: Dictionary = issue_order(BattleOrderService.ORDER_FOCUS_TARGET)
	if bool(result.get("ok", false)):
		battle_event.emit({"type": "focus_order"})

## Отдаёт приказ отряду (этап N4a). `order_type` — один из 5 типов (см.
## BattleOrderService). options: `{target_id}` — явная цель/союзник; пусто —
## разумный дефолт (первая живая цель / самый уязвимый союзник).
## Эмитит `order_issued`, затем по каждому живому герою (в порядке отряда)
## `order_refused` (объяснимый отказ) или `intent_decided` (принятие).
## Возвращает `{ok, order, order_id, order_instance, target_id, target_name,
## refusals, accepted}`. Неизвестный приказ не меняет активный приказ.
func issue_order(order_type: String, options: Dictionary = {}) -> Dictionary:
	var normalized := BattleOrderService.normalize_order_id(order_type)
	if normalized.is_empty():
		var unknown_event := {
			"type": "order_refused",
			"hero_id": "",
			"hero_name": "",
			"order": order_type,
			"order_id": order_type,
			"order_name": order_type,
			"order_instance": "",
			"target_id": "",
			"target_name": "",
			"target": "",
			"reason": "unknown_order",
			"explanation": "Неизвестный приказ: %s." % order_type,
			"score_factors": {},
			"round": rounds_played,
		}
		battle_event.emit(unknown_event)
		return {"ok": false, "reason": "unknown_order", "order": order_type, "refusals": [], "accepted": []}
	if finished:
		return {"ok": false, "reason": "battle_finished", "order": normalized, "refusals": [], "accepted": []}
	var target_id := ""
	if typeof(options) == TYPE_DICTIONARY:
		target_id = String((options as Dictionary).get("target_id", "")).strip_edges()
	var target_kind := BattleOrderService.target_kind(normalized)
	if target_kind == "enemy":
		if target_id.is_empty() or _find_living_enemy_by_id(enemies, target_id).is_empty():
			target_id = ""
	elif target_kind == "ally":
		if target_id.is_empty() or _find_living_hero_by_id(target_id).is_empty():
			target_id = ""
	else:
		target_id = ""
	_order_sequence += 1
	var instance := "order_%d" % _order_sequence
	active_order = {
		"id": normalized,
		"target_id": target_id,
		"instance": instance,
		"round": rounds_played,
	}
	focus_order = normalized == BattleOrderService.ORDER_FOCUS_TARGET
	var order_name := BattleOrderService.order_name(normalized)
	var target_name := _order_target_display_name(normalized, target_id)
	var issued_event := {
		"type": "order_issued",
		"order": normalized,
		"order_id": normalized,
		"order_name": order_name,
		"order_instance": instance,
		"target_id": target_id,
		"target_name": target_name,
		"target": target_name,
		"round": rounds_played,
		"explanation": BattleOrderService.order_explanation(normalized, target_name),
	}
	_record_order_event(issued_event)
	battle_event.emit(issued_event.duplicate(true))
	var refusals: Array = []
	var accepted: Array = []
	if normalized != BattleOrderService.ORDER_FREE_TACTICS:
		for hero in party:
			if not bool(hero.get("alive", true)) or int(hero.get("hp", 0)) <= 0:
				continue
			var hero_id := String(hero.get("id", ""))
			var hero_ctx := {
				"allies": party,
				"enemies": enemies,
				"target_id": _resolve_order_target_for_hero(normalized, target_id, hero),
				"hero_already_refused": _order_refusals.has(hero_id),
			}
			var evaluation := BattleOrderService.evaluate_order(hero, normalized, hero_ctx)
			var eval_target_id := String(hero_ctx.get("target_id", ""))
			var eval_target_name := _unit_display_name_by_id(eval_target_id)
			if bool(evaluation.get("refused", false)):
				var refusal_record := {
					"type": "order_refused",
					"hero_id": hero_id,
					"hero_name": String(hero.get("name", "")),
					"order": normalized,
					"order_id": normalized,
					"order_name": order_name,
					"order_instance": instance,
					"target_id": eval_target_id,
					"target_name": eval_target_name,
					"target": eval_target_name,
					"reason": String(evaluation.get("reason", "")),
					"explanation": String(evaluation.get("explanation", "")),
					"score_factors": (evaluation.get("score_factors", {}) as Dictionary).duplicate(true),
					"round": rounds_played,
				}
				_order_refusals[hero_id] = refusal_record.duplicate(true)
				refusals.append(refusal_record.duplicate(true))
				_record_order_event(refusal_record)
				battle_event.emit(refusal_record.duplicate(true))
			else:
				var intent_record := {
					"type": "intent_decided",
					"hero_id": hero_id,
					"hero_name": String(hero.get("name", "")),
					"order": normalized,
					"order_id": normalized,
					"order_name": order_name,
					"order_instance": instance,
					"target_id": eval_target_id,
					"target_name": eval_target_name,
					"target": eval_target_name,
					"reason": String(evaluation.get("reason", "")),
					"explanation": String(evaluation.get("explanation", "")),
					"score_factors": (evaluation.get("score_factors", {}) as Dictionary).duplicate(true),
					"accepted": true,
					"round": rounds_played,
				}
				accepted.append(intent_record.duplicate(true))
				_record_order_event(intent_record)
				battle_event.emit(intent_record.duplicate(true))
	return {
		"ok": true,
		"reason": "",
		"order": normalized,
		"order_id": normalized,
		"order_instance": instance,
		"target_id": target_id,
		"target_name": target_name,
		"refusals": refusals,
		"accepted": accepted,
	}

## История приказов/отказов/намерений текущего боя (копия).
func get_order_history() -> Array:
	return order_history.duplicate(true)

## Карта первых отказов боя: `hero_id → запись отказа` (копия).
func get_order_refusals() -> Dictionary:
	return _order_refusals.duplicate(true)

## Сводка приказов боя для EncounterResult (`order_summary`): активный приказ,
## выданные/отказы/принятые намерения, история и флаг сигнала отступления.
func get_order_summary() -> Dictionary:
	var issued: Array = []
	var accepted: Array = []
	for raw_record in order_history:
		if typeof(raw_record) != TYPE_DICTIONARY:
			continue
		var record: Dictionary = raw_record
		match String(record.get("type", "")):
			"order_issued":
				issued.append(record.duplicate(true))
			"order_refused":
				pass
			"intent_decided":
				accepted.append(record.duplicate(true))
	# Отказы хранятся отдельной картой (≤1 на героя, не теряются при усечении
	# истории) и всегда присутствуют в сводке.
	var refusals: Array = []
	for raw_refusal in _order_refusals.values():
		if typeof(raw_refusal) == TYPE_DICTIONARY:
			refusals.append((raw_refusal as Dictionary).duplicate(true))
	return {
		"active": get_active_order_view(),
		"issued": issued,
		"refusals": refusals,
		"accepted": accepted,
		"history": order_history.duplicate(true),
		"history_truncated": order_history.size() >= MAX_ORDER_HISTORY,
		"retreat_signal": is_retreat_signal(),
		"refused_hero_ids": _order_refusals.keys(),
	}

## Текущее представление активного приказа для UI/событий/результата.
func get_active_order_view() -> Dictionary:
	var order_id := String(active_order.get("id", BattleOrderService.ORDER_FREE_TACTICS))
	if order_id.is_empty():
		order_id = BattleOrderService.ORDER_FREE_TACTICS
	var explicit_target_id := String(active_order.get("target_id", ""))
	var resolved_target_id := ""
	var auto := false
	if order_id == BattleOrderService.ORDER_FOCUS_TARGET:
		if not explicit_target_id.is_empty() and not _find_living_enemy_by_id(enemies, explicit_target_id).is_empty():
			resolved_target_id = explicit_target_id
		else:
			auto = true
			var living_enemies := _living(enemies)
			if not living_enemies.is_empty():
				resolved_target_id = String((living_enemies[0] as Dictionary).get("id", ""))
	elif order_id == BattleOrderService.ORDER_PROTECT_ALLY:
		if not explicit_target_id.is_empty() and not _find_living_hero_by_id(explicit_target_id).is_empty():
			resolved_target_id = explicit_target_id
		else:
			auto = true
			resolved_target_id = _most_vulnerable_living_hero_id("")
	var target_name := _unit_display_name_by_id(resolved_target_id)
	var refused_ids: Array = []
	var accepted_ids: Array = []
	if order_id != BattleOrderService.ORDER_FREE_TACTICS:
		for hero in party:
			if not bool(hero.get("alive", true)) or int(hero.get("hp", 0)) <= 0:
				continue
			var hero_id := String(hero.get("id", ""))
			if _hero_refused_current_instance(hero_id):
				refused_ids.append(hero_id)
			else:
				accepted_ids.append(hero_id)
	return {
		"id": order_id,
		"order_id": order_id,
		"name": BattleOrderService.order_name(order_id),
		"instance": String(active_order.get("instance", "")),
		# `target_id` — фактически действующая цель (как `target_name`); явная
		# сохранённая цель приказа — в `explicit_target_id` (может устареть/быть
		# пустой для авто-режима).
		"target_id": resolved_target_id,
		"explicit_target_id": explicit_target_id,
		"resolved_target_id": resolved_target_id,
		"target_name": target_name,
		"auto": auto,
		"active": order_id != BattleOrderService.ORDER_FREE_TACTICS,
		"explanation": BattleOrderService.order_explanation(order_id, target_name),
		"accepted_hero_ids": accepted_ids,
		"refused_hero_ids": refused_ids,
	}

## Флаг отступления для результата: активен приказ retreat_regroup, ему следует
## хотя бы один живой герой, и отряд в тяжёлом положении (кто-то выведен из
## строя или средняя доля HP живых ≤ 40%). Бой это не завершает.
func is_retreat_signal() -> bool:
	if String(active_order.get("id", "")) != BattleOrderService.ORDER_RETREAT_REGROUP:
		return false
	var living_heroes := _living(party)
	if living_heroes.is_empty():
		return false
	var any_following := false
	for hero in living_heroes:
		if not _hero_refused_current_instance(String(hero.get("id", ""))):
			any_following = true
			break
	if not any_following:
		return false
	if living_heroes.size() < party.size():
		return true
	var total_ratio := 0.0
	for hero in living_heroes:
		var max_hp := maxi(1, int(hero.get("max_hp", 1)))
		total_ratio += clampf(float(int(hero.get("hp", 0))) / float(max_hp), 0.0, 1.0)
	return total_ratio / float(living_heroes.size()) <= 0.4

func _record_order_event(event: Dictionary) -> void:
	if order_history.size() >= MAX_ORDER_HISTORY:
		return
	order_history.append(event.duplicate(true))

func _hero_refused_current_instance(hero_id: String) -> bool:
	if hero_id.is_empty():
		return false
	var raw: Variant = _order_refusals.get(hero_id, null)
	if typeof(raw) != TYPE_DICTIONARY:
		return false
	var refusal: Dictionary = raw
	return String(refusal.get("order_instance", "")) == String(active_order.get("instance", ""))

func _attack_decision_context(hero: Dictionary) -> Dictionary:
	var follows_focus := focus_order and not _hero_refused_current_instance(String(hero.get("id", "")))
	return {
		"focus_order": follows_focus,
		"order": _hero_order_context(hero),
	}

func _hero_order_context(hero: Dictionary) -> Dictionary:
	var order_type := String(active_order.get("id", BattleOrderService.ORDER_FREE_TACTICS))
	if order_type.is_empty() or order_type == BattleOrderService.ORDER_FREE_TACTICS:
		if focus_order and not _hero_refused_current_instance(String(hero.get("id", ""))):
			return {"id": BattleOrderService.ORDER_FOCUS_TARGET, "target_id": "", "instance": ""}
		return {}
	if _hero_refused_current_instance(String(hero.get("id", ""))):
		return {}
	var target_id := _resolve_order_target_for_hero(order_type, String(active_order.get("target_id", "")), hero)
	return {
		"id": order_type,
		"target_id": target_id,
		"instance": String(active_order.get("instance", "")),
	}

func _resolve_order_target_for_hero(order_type: String, explicit_target_id: String, hero: Dictionary) -> String:
	match order_type:
		BattleOrderService.ORDER_FOCUS_TARGET:
			if not explicit_target_id.is_empty() and not _find_living_enemy_by_id(enemies, explicit_target_id).is_empty():
				return explicit_target_id
			var living_enemies := _living(enemies)
			if living_enemies.is_empty():
				return ""
			return String((living_enemies[0] as Dictionary).get("id", ""))
		BattleOrderService.ORDER_PROTECT_ALLY:
			if not explicit_target_id.is_empty() and not _find_living_hero_by_id(explicit_target_id).is_empty():
				return explicit_target_id
			var hero_id := String(hero.get("id", ""))
			var fallback := _most_vulnerable_living_hero_id(hero_id)
			if not fallback.is_empty():
				return fallback
			return hero_id
	return ""

func _most_vulnerable_living_hero_id(exclude_hero_id: String) -> String:
	var best_id := ""
	var best_ratio := 2.0
	for hero in party:
		if not bool(hero.get("alive", true)) or int(hero.get("hp", 0)) <= 0:
			continue
		var hero_id := String(hero.get("id", ""))
		if not exclude_hero_id.is_empty() and hero_id == exclude_hero_id:
			continue
		var max_hp := maxi(1, int(hero.get("max_hp", 1)))
		var ratio := clampf(float(int(hero.get("hp", 0))) / float(max_hp), 0.0, 1.0)
		if ratio < best_ratio:
			best_ratio = ratio
			best_id = hero_id
	return best_id

func _find_living_hero_by_id(hero_id: String) -> Dictionary:
	if hero_id.is_empty():
		return {}
	for hero in party:
		if String(hero.get("id", "")) == hero_id and int(hero.get("hp", 0)) > 0 and bool(hero.get("alive", true)):
			return hero
	return {}

func _unit_display_name_by_id(unit_id: String) -> String:
	if unit_id.is_empty():
		return ""
	var enemy := _find_living_enemy_by_id(enemies, unit_id)
	if not enemy.is_empty():
		return String(enemy.get("name", ""))
	var hero := _find_living_hero_by_id(unit_id)
	if not hero.is_empty():
		return String(hero.get("name", ""))
	return ""

func _order_target_display_name(order_type: String, target_id: String) -> String:
	if target_id.is_empty():
		return ""
	if order_type == BattleOrderService.ORDER_FOCUS_TARGET:
		var enemy := _find_living_enemy_by_id(enemies, target_id)
		return String(enemy.get("name", "")) if not enemy.is_empty() else ""
	if order_type == BattleOrderService.ORDER_PROTECT_ALLY:
		var hero := _find_living_hero_by_id(target_id)
		return String(hero.get("name", "")) if not hero.is_empty() else ""
	return ""

# Приказ `protect_ally`: живой союзник-защитник (не сама цель), следующий
# приказу, даёт цели +1 к защите от вражеских атак (не суммируется).
func _protect_ally_guard_bonus(target: Dictionary) -> int:
	if String(active_order.get("id", "")) != BattleOrderService.ORDER_PROTECT_ALLY:
		return 0
	var target_id := String(target.get("id", ""))
	if target_id.is_empty():
		return 0
	for hero in party:
		if not bool(hero.get("alive", true)) or int(hero.get("hp", 0)) <= 0:
			continue
		var hero_id := String(hero.get("id", ""))
		if hero_id == target_id:
			continue
		if _hero_refused_current_instance(hero_id):
			continue
		var resolved := _resolve_order_target_for_hero(BattleOrderService.ORDER_PROTECT_ALLY, String(active_order.get("target_id", "")), hero)
		if resolved == target_id:
			return 1
	return 0

func _order_preferred_enemy_id(hero: Dictionary) -> String:
	var order := _hero_order_context(hero)
	if String(order.get("id", "")) != BattleOrderService.ORDER_FOCUS_TARGET:
		return ""
	var target_id := String(order.get("target_id", ""))
	if not target_id.is_empty() and not _find_living_enemy_by_id(enemies, target_id).is_empty():
		return target_id
	var living_enemies := _living(enemies)
	if living_enemies.is_empty():
		return ""
	return String((living_enemies[0] as Dictionary).get("id", ""))

# Добавляет к событию действия героя поля приказа (если решение принято под
# приказом): `order_id` (тип приказа) и `order_target_id` (цель приказа).
func _add_decision_order_fields(event: Dictionary, decision: Dictionary) -> Dictionary:
	var order_id := String(decision.get("order_id", ""))
	if not order_id.is_empty() and order_id != BattleOrderService.ORDER_FREE_TACTICS:
		event["order_id"] = order_id
	var order_target_id := String(decision.get("order_target_id", ""))
	if not order_target_id.is_empty():
		event["order_target_id"] = order_target_id
	return event

func _with_guard_fields(event: Dictionary, guard_bonus: int) -> Dictionary:
	if guard_bonus > 0:
		event["guard_bonus"] = guard_bonus
	return event

func _pick_random_unit(units: Array[Dictionary]) -> Dictionary:
	return units[rng.randi_range(0, units.size() - 1)]

func _find_living_enemy_by_id(enemies: Array[Dictionary], enemy_id: String) -> Dictionary:
	for enemy in enemies:
		if String(enemy.get("id", "")) == enemy_id and int(enemy.get("hp", 0)) > 0 and bool(enemy.get("alive", true)):
			return enemy
	return {}

func _living(units: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in units:
		if int(unit.hp) > 0 and bool(unit.get("alive", true)):
			result.append(unit)
	return result

func _check_end() -> bool:
	if _living(enemies).is_empty():
		active = false
		finished = true
		battle_finished.emit(true)
		return true
	if _living(party).is_empty():
		active = false
		finished = true
		battle_finished.emit(false)
		return true
	return false
