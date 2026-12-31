extends RefCounted

const CharacterDecisionService = preload("res://scripts/domain/character/character_decision_service.gd")
const RpgCombatService = preload("res://scripts/domain/rpg/rpg_combat_service.gd")
const RpgEquipmentService = preload("res://scripts/domain/rpg/rpg_equipment_service.gd")

signal battle_event(event: Dictionary)
signal state_changed
signal battle_finished(victory: bool)

const DEFAULT_TURN_INTERVAL := 0.85
const MAX_ADVANCE_DELTA := 1.0
const MAX_ROUNDS_PER_ADVANCE := 4
const HERO_DAMAGE_SPREAD := 3
const ENEMY_DAMAGE_SPREAD := 2
# Fallback-значения совпадают с `data/battle_rules.json` (этап 17 и этап 21: `enemy_hp_per_floor` 10→12, `docs/BALANCE_PASS.md`).
const ENEMY_BASE_HP := 55
const ENEMY_HP_PER_FLOOR := 12
const ENEMY_HP_PER_INDEX := 8
const ENEMY_BASE_ATTACK := 8
const ENEMY_ATTACK_PER_FLOOR := 1
const ENEMY_BASE_DEFENSE := 2
const ENEMY_DEFENSE_PER_FLOOR := 1
const ENEMY_NAMES := ["Пещерный зверь", "Теневой охотник", "Страж руин"]
const HEAL_ABILITY_IDS := ["ability_second_wind", "ability_mending_prayer", "ability_lay_on_hands"]

var party: Array[Dictionary] = []
var enemies: Array[Dictionary] = []
var floor_number := 1
var paused := false
var active := false
var elapsed := 0.0
var turn_interval := DEFAULT_TURN_INTERVAL
var max_advance_delta := MAX_ADVANCE_DELTA
var max_rounds_per_advance := MAX_ROUNDS_PER_ADVANCE
var hero_damage_spread := HERO_DAMAGE_SPREAD
var enemy_damage_spread := ENEMY_DAMAGE_SPREAD
var focus_order := false
var finished := false
var rng := RandomNumberGenerator.new()
var rules: Dictionary = {}
var rpg_abilities_enabled := true
var rpg_equipment_enabled := true
var rpg_consumables_enabled := true
var rpg_critical_enabled := false
var rpg_spells_enabled := false
var rpg_attack_rolls_enabled := false
var rpg_consumable_usage: Dictionary = {}
# `spell_warding_veil`: индекс героя в `party` → бонус защиты, активный до
# начала его следующего хода (в текущей тиковой модели — до конца фазы врагов).
var rpg_warding_active: Dictionary = {}
var rpg_catalogs: Dictionary = {}
var decision_service := CharacterDecisionService.new()
var rpg_service := RpgCombatService.new()
var rpg_equipment_service := RpgEquipmentService.new()

func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()

func setup(source_party: Array[Dictionary], source_floor: int, source_rules: Dictionary = {}, source_rpg_catalogs: Dictionary = {}) -> void:
	_reset_state()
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
		party.append(hero_copy)
	enemies.clear()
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
	var enemy_names := _rule_names()
	var enemy_count := mini(count_base + int(floor_number / count_divisor), count_max)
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
		var state: Dictionary = rpg_service.spell_state(hero, rpg_catalogs)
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
	focus_order = false
	battle_event.emit({"type": "battle_started", "floor": floor_number})

func advance(delta: float) -> void:
	if not active or paused or finished:
		return
	elapsed += clampf(delta, 0.0, max_advance_delta)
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

func _process_round() -> void:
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
		var ability_is_heal := HEAL_ABILITY_IDS.has(ability_id)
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
				result = _process_rpg_ability(hero, ability_decision)
			elif spell_action == "spell" and spell_category == "damage":
				result = _process_rpg_spell(hero, spell_decision)
		var attack_consumed := result == 2
		living_enemies = _living(enemies)
		if living_enemies.is_empty():
			break
		if attack_consumed:
			continue
		var decision: Dictionary = decision_service.choose_attack_target(hero, party, enemies, {"focus_order": focus_order})
		var target: Dictionary = _find_living_enemy_by_id(enemies, String(decision.get("target_id", "")))
		if target.is_empty():
			target = living_enemies[0]
		_perform_hero_attack(hero, target, decision)
		var extra_attacks := _passive_extra_attacks(hero)
		for _index in range(extra_attacks):
			if not bool(hero.get("alive", true)) or _living(enemies).is_empty():
				break
			var follow_decision: Dictionary = decision_service.choose_attack_target(hero, party, enemies, {"focus_order": focus_order})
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
		var warding_bonus := 0
		if rpg_attack_rolls_enabled:
			enemy_attack_roll = rng.randi_range(1, 20)
			if not _attack_roll_hits(int(enemy.attack), int(target.defense), enemy_attack_roll):
				# Промах без завесы — реакция не срабатывает и ячейка не тратится.
				battle_event.emit({
					"type": "enemy_attack",
					"actor": String(enemy.name),
					"target": String(target.name),
					"damage": 0,
					"target_hp": int(target.hp),
					"miss": true,
					"attack_roll": enemy_attack_roll
				})
				continue
			# Атака попала бы без завесы — реакция срабатывает (если есть завеса и
			# ячейка), затем попадание проверяется уже с бонусом к защите (порог и урон).
			warding_bonus = _rpg_warding_veil_bonus(target, enemy, true)
			if not _attack_roll_hits(int(enemy.attack), int(target.defense) + warding_bonus, enemy_attack_roll):
				battle_event.emit({
					"type": "enemy_attack",
					"actor": String(enemy.name),
					"target": String(target.name),
					"damage": 0,
					"target_hp": int(target.hp),
					"miss": true,
					"attack_roll": enemy_attack_roll
				})
				continue
		else:
			warding_bonus = _rpg_warding_veil_bonus(target, enemy)
		var damage := maxi(1, int(enemy.attack) - (int(target.defense) + warding_bonus) + rng.randi_range(-enemy_damage_spread, enemy_damage_spread))
		target.hp = maxi(0, int(target.hp) - damage)
		if int(target.hp) == 0:
			target.alive = false
			var defeat_event := {
				"type": "hero_defeated",
				"actor": String(enemy.name),
				"target": String(target.name),
				"damage": damage
			}
			if rpg_attack_rolls_enabled:
				defeat_event["attack_roll"] = enemy_attack_roll
			battle_event.emit(defeat_event)
		else:
			var enemy_attack_event := {
				"type": "enemy_attack",
				"actor": String(enemy.name),
				"target": String(target.name),
				"damage": damage,
				"target_hp": int(target.hp)
			}
			if rpg_attack_rolls_enabled:
				enemy_attack_event["attack_roll"] = enemy_attack_roll
			battle_event.emit(enemy_attack_event)

# Реакция `spell_warding_veil`: герой с известной завесой и ячейкой получает
# `defense_bonus` к защите до начала своего следующего хода (до конца фазы
# врагов текущего раунда). Ячейка тратится один раз; повторные атаки в этом же
# раунде бонус не списывают. Активные завесы ключуются по индексу героя в `party`
# (уникален и не зависит от id/имени). Возвращает активный бонус защиты (0 — нет).
# Триггер: без проверки попадания d20 (`rpg_attack_rolls_enabled=false`) —
# вражеская атака пробивает защиту (`enemy.attack > defense`); с проверкой
# попадания вызывается с `force_trigger=true` только после того, как бросок
# попал бы без завесы (промах без завесы ячейку не тратит).
func _rpg_warding_veil_bonus(target: Dictionary, enemy: Dictionary, force_trigger: bool = false) -> int:
	if not rpg_spells_enabled:
		return 0
	var target_index := _party_index_of(target)
	if target_index < 0:
		return 0
	if rpg_warding_active.has(target_index):
		return int(rpg_warding_active[target_index])
	if not force_trigger and int(enemy.get("attack", 0)) <= int(target.get("defense", 0)):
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
	if not spells.has("spell_warding_veil") or typeof(spells["spell_warding_veil"]) != TYPE_DICTIONARY:
		return 0
	var spell: Dictionary = spells["spell_warding_veil"]
	if String(spell.get("casting_time", "")) != "reaction":
		return 0
	var level_value: Variant = spell.get("level", 1)
	if typeof(level_value) != TYPE_INT:
		return 0
	var spell_level := int(level_value)
	if spell_level < 0 or spell_level > 9:
		return 0
	var bonus_value: Variant = spell.get("defense_bonus", 0)
	if typeof(bonus_value) != TYPE_INT:
		return 0
	var bonus := int(bonus_value)
	if bonus <= 0 or bonus > 20:
		return 0
	if not _spell_slot_available(state, spell_level):
		return 0
	var slot_remaining := _consume_spell_slot(state, spell_level)
	rpg_warding_active[target_index] = bonus
	var actor_name := String(target.get("name", ""))
	battle_event.emit({
		"type": "spell_cast",
		"spell_id": "spell_warding_veil",
		"spell_name": String(spell.get("name", "spell_warding_veil")),
		"spell_level": spell_level,
		"category": "defense",
		"actor": actor_name,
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
	return decision_service.choose_rpg_ability(hero, party, enemies, {"abilities": state})

func _choose_consumable_decision(hero: Dictionary) -> Dictionary:
	if not rpg_consumables_enabled or not hero.has("rpg_consumables"):
		return {}
	var state: Variant = hero.get("rpg_consumables", {})
	if typeof(state) != TYPE_DICTIONARY or (state as Dictionary).is_empty():
		return {}
	return decision_service.choose_rpg_consumable(hero, enemies, {"consumables": state})

func _choose_spell_decision(hero: Dictionary) -> Dictionary:
	if not rpg_spells_enabled or not hero.has("rpg_spells"):
		return {}
	var state: Variant = hero.get("rpg_spells", {})
	if typeof(state) != TYPE_DICTIONARY or (state as Dictionary).is_empty():
		return {}
	return decision_service.choose_rpg_spell(hero, party, enemies, {"spells": state})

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
		var heal_slot_remaining := _consume_spell_slot(state, spell_level)
		hero["hp"] = hp_after
		battle_event.emit({
			"type": "spell_cast",
			"spell_id": spell_id,
			"spell_name": spell_name,
			"spell_level": spell_level,
			"category": "heal",
			"actor": actor_name,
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
		})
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
		var target_decision: Dictionary = decision_service.choose_attack_target(hero, party, enemies, {"focus_order": focus_order})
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
	for target in targets:
		if int(target.get("hp", 0)) <= 0 or not bool(target.get("alive", true)):
			continue
		var base_damage := maxi(1, int(hero.get("attack", 0)) - int(target.get("defense", 0)) + rng.randi_range(-hero_damage_spread, hero_damage_spread))
		var damage := base_damage + spell_damage_roll
		target["hp"] = maxi(0, int(target["hp"]) - damage)
		battle_event.emit({
			"type": "spell_cast",
			"spell_id": spell_id,
			"spell_name": spell_name,
			"spell_level": spell_level,
			"category": "damage",
			"actor": actor_name,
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
		})
		if int(target["hp"]) == 0:
			battle_event.emit({"type": "enemy_defeated", "target": String(target.get("name", ""))})
	return 2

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
	battle_event.emit({
		"type": "consumable_used",
		"item_id": item_id,
		"item_name": String(item.get("name", item_id)),
		"actor": String(hero.get("name", "")),
		"target": String(hero.get("name", "")),
		"heal": actual_heal,
		"hp": hp_after,
		"quantity_remaining": int(item["quantity_remaining"]),
		"decision_reason": String(decision.get("reason", "")),
		"explanation": String(decision.get("explanation", ""))
	})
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
	if ability_id == "ability_action_surge":
		ability["uses_remaining"] = int(ability["uses_remaining"]) - 1
		battle_event.emit({
			"type": "ability_used",
			"ability_id": ability_id,
			"ability_name": ability_name,
			"actor": String(hero.get("name", "")),
			"target": "",
			"heal": 0,
			"hp": int(hero.get("hp", 0)),
			"uses_remaining": int(ability["uses_remaining"]),
			"decision_reason": reason,
			"explanation": explanation
		})
		var living_enemies := _living(enemies)
		if living_enemies.is_empty():
			return 0
		var extra_decision: Dictionary = decision_service.choose_attack_target(hero, party, enemies, {"focus_order": focus_order})
		var extra_target: Dictionary = _find_living_enemy_by_id(enemies, String(extra_decision.get("target_id", "")))
		if extra_target.is_empty():
			extra_target = living_enemies[0]
		_perform_hero_attack(hero, extra_target, extra_decision)
		return 1
	# Остальные поддерживаемые способности — лечение по эффекту `heal` из каталога
	# (Второе дыхание 1d10, Молитва восстановления 1d4, Возложение рук 1d8).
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
	battle_event.emit({
		"type": "ability_used",
		"ability_id": ability_id,
		"ability_name": ability_name,
		"actor": String(hero.get("name", "")),
		"target": String(hero.get("name", "")),
		"heal": actual_heal,
		"hp": hp_after,
		"uses_remaining": int(ability["uses_remaining"]),
		"decision_reason": reason,
		"explanation": explanation
	})
	return 2 if String(ability.get("activation", "")) == "action" else 1

# Проверка попадания d20 (правило `rpg_attack_rolls_enabled`, этап 24):
# натуральная 1 — промах, натуральная 20 — попадание; иначе попадание при
# `roll + attack >= 10 + defense` (AC = defense + 10). Урон при попадании и
# крит считаются как раньше; заклинания проверку попадания не используют.
func _attack_roll_hits(attack_value: int, defense_value: int, roll: int) -> bool:
	if roll <= 1:
		return false
	if roll >= 20:
		return true
	return roll + attack_value >= 10 + defense_value

func _perform_hero_attack(hero: Dictionary, target: Dictionary, decision: Dictionary) -> void:
	if int(target.get("hp", 0)) <= 0 or not bool(target.get("alive", true)):
		return
	var attack_roll := 0
	if rpg_attack_rolls_enabled:
		attack_roll = rng.randi_range(1, 20)
		if not _attack_roll_hits(int(hero.attack), int(target.defense), attack_roll):
			battle_event.emit({
				"type": "hero_attack",
				"actor": String(hero.name),
				"target": String(target.name),
				"target_id": String(target.get("id", "")),
				"damage": 0,
				"target_hp": int(target.hp),
				"miss": true,
				"attack_roll": attack_roll,
				"decision_reason": String(decision.get("reason", "")),
				"decision_score": float(decision.get("score", 0.0))
			})
			return
	var base_damage := maxi(1, int(hero.attack) - int(target.defense) + rng.randi_range(-hero_damage_spread, hero_damage_spread))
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
	var attack_event := {
		"type": "hero_attack",
		"actor": String(hero.name),
		"target": String(target.name),
		"target_id": String(target.get("id", "")),
		"damage": damage,
		"target_hp": int(target.hp),
		"decision_reason": String(decision.get("reason", "")),
		"decision_score": float(decision.get("score", 0.0))
	}
	if rpg_attack_rolls_enabled:
		attack_event["attack_roll"] = attack_roll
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
		battle_event.emit({"type": "enemy_defeated", "target": String(target.name)})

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

func issue_focus_order() -> void:
	focus_order = true
	battle_event.emit({"type": "focus_order"})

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
