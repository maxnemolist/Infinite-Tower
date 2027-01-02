extends RefCounted

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const BattleOrderService = preload("res://scripts/domain/combat/battle_order_service.gd")

const LOW_ALLY_HP_RATIO := 0.5
const HEAL_ABILITY_IDS := ["ability_mending_prayer", "ability_lay_on_hands"]
const DEFAULT_HEAL_THRESHOLD := 0.5
const DEFAULT_CONSUMABLE_THRESHOLD := 0.4
const DEFAULT_SPELL_HEAL_THRESHOLD := 0.5
# Этап N4a: пороги лечения/расходников по боевому приказу (оборонительные и
# отступательные приказы лечат/пьют раньше). `free_tactics`/`focus_target`
# сохраняют прежние значения — регрессия старых тестов.
const ORDER_HEAL_THRESHOLDS := {
	"focus_target": 0.5,
	"protect_ally": 0.65,
	"hold_position": 0.65,
	"retreat_regroup": 0.75,
	"free_tactics": 0.5,
}
const ORDER_CONSUMABLE_THRESHOLDS := {
	"focus_target": 0.4,
	"protect_ally": 0.55,
	"hold_position": 0.6,
	"retreat_regroup": 0.7,
	"free_tactics": 0.4,
}
const ORDER_SPELL_HEAL_THRESHOLDS := {
	"focus_target": 0.5,
	"protect_ally": 0.65,
	"hold_position": 0.65,
	"retreat_regroup": 0.75,
	"free_tactics": 0.5,
}
const DEFENSIVE_ORDER_IDS := ["protect_ally", "hold_position", "retreat_regroup"]
const ORDER_DEFENSE_TARGET_REASONS := {
	"protect_ally": "order_protect_ally",
	"hold_position": "order_hold_position",
	"retreat_regroup": "order_retreat_regroup",
}
# Именные атакующие заклинания базового среза: их приоритет сохраняется, а новые
# заклинания каталога конкурируют с ними по среднему урону (см. choose_rpg_spell).
const LEGACY_DAMAGE_SPELL_IDS := ["spell_ember_bolt", "spell_cinder_fan", "spell_guiding_bolt"]

var _model := CharacterLifeModel.new()

func choose_rpg_ability(actor: Dictionary, _allies: Array[Dictionary], enemies: Array[Dictionary], context: Dictionary = {}) -> Dictionary:
	var actor_id := String(actor.get("id", ""))
	var empty_result := {
		"action": "none",
		"actor_id": actor_id,
		"ability_id": "",
		"ability_name": "",
		"reason": "no_ability",
		"explanation": "",
		"score": 0.0
	}
	if not bool(actor.get("alive", true)) or int(actor.get("hp", 0)) <= 0:
		return empty_result
	var abilities_value: Variant = context.get("abilities", {})
	if typeof(abilities_value) != TYPE_DICTIONARY or (abilities_value as Dictionary).is_empty():
		return empty_result
	var abilities: Dictionary = abilities_value
	var living_enemies := 0
	for enemy in enemies:
		if typeof(enemy) == TYPE_DICTIONARY and int(enemy.get("hp", 0)) > 0 and bool(enemy.get("alive", true)):
			living_enemies += 1
	if living_enemies <= 0:
		return empty_result
	var hp := int(actor.get("hp", 0))
	var max_hp := maxi(1, int(actor.get("max_hp", 1)))
	var hp_ratio := float(hp) / float(max_hp)
	var order := _order_context(context)
	var order_id := String(order.get("id", ""))
	var threshold := _order_threshold(context, "second_wind_threshold", 0.5, order_id, ORDER_HEAL_THRESHOLDS)
	var second_wind: Variant = abilities.get("ability_second_wind", null)
	if typeof(second_wind) == TYPE_DICTIONARY and int((second_wind as Dictionary).get("uses_remaining", 0)) > 0:
		if hp < max_hp and hp_ratio <= threshold:
			var second_wind_name := String((second_wind as Dictionary).get("name", "Второе дыхание"))
			return _tag_order({
				"action": "ability",
				"actor_id": actor_id,
				"ability_id": "ability_second_wind",
				"ability_name": second_wind_name,
				"reason": "wounded_self",
				"explanation": "Здоровье %s не выше порога %s." % [_percent_text(hp_ratio), _percent_text(threshold)],
				"score": 100.0,
				"hp_ratio": hp_ratio
			}, order_id, String(order.get("target_id", "")))
	var heal_threshold := _order_threshold(context, "heal_threshold", DEFAULT_HEAL_THRESHOLD, order_id, ORDER_HEAL_THRESHOLDS)
	if hp < max_hp and hp_ratio <= heal_threshold:
		var heal_ids: Array = []
		for heal_id in HEAL_ABILITY_IDS:
			heal_ids.append(heal_id)
		# Обобщённые лечащие способности (homebrew-классы этапа 39): после
		# именных id в детерминированном порядке; базовые герои не затронуты.
		var extra_heal_ids: Array = []
		for key in abilities.keys():
			var candidate_id := String(key)
			if heal_ids.has(candidate_id) or candidate_id == "ability_second_wind":
				continue
			if _ability_has_effect(abilities, candidate_id, "heal"):
				extra_heal_ids.append(candidate_id)
		extra_heal_ids.sort()
		heal_ids.append_array(extra_heal_ids)
		for heal_id in heal_ids:
			var heal_ability: Variant = abilities.get(heal_id, null)
			if typeof(heal_ability) != TYPE_DICTIONARY:
				continue
			var heal_dict: Dictionary = heal_ability
			if int(heal_dict.get("uses_remaining", 0)) <= 0:
				continue
			var heal_name := String(heal_dict.get("name", heal_id))
			return _tag_order({
				"action": "ability",
				"actor_id": actor_id,
				"ability_id": heal_id,
				"ability_name": heal_name,
				"reason": "wounded_self",
				"explanation": "Здоровье %s не выше порога %s." % [_percent_text(hp_ratio), _percent_text(heal_threshold)],
				"score": 100.0,
				"hp_ratio": hp_ratio
			}, order_id, String(order.get("target_id", "")))
	var action_surge: Variant = abilities.get("ability_action_surge", null)
	if typeof(action_surge) == TYPE_DICTIONARY and int((action_surge as Dictionary).get("uses_remaining", 0)) > 0:
		var action_surge_name := String((action_surge as Dictionary).get("name", "Рывок действия"))
		return _tag_order({
			"action": "ability",
			"actor_id": actor_id,
			"ability_id": "ability_action_surge",
			"ability_name": action_surge_name,
			"reason": "press_advantage",
			"explanation": "Есть живые противники и запас сил — дополнительная атака.",
			"score": 80.0
		}, order_id, String(order.get("target_id", "")))
	var generic_choice := _choose_generic_ability(actor_id, actor, abilities, enemies, hp_ratio, bool(context.get("conditions_enabled", true)), order_id)
	if not generic_choice.is_empty():
		return _tag_order(generic_choice, order_id, String(order.get("target_id", "")))
	return empty_result

## Обобщённый выбор сигнатурных способностей homebrew-классов (этап 39):
## контроль врага (condition_apply на enemy) → бафф защиты (self) → доп. атака
## (action_grant extra_action) → атакующая способность (damage_bonus, с учётом
## цены self_damage). Именные ветки базовых классов выше не меняются.
## При `conditions_enabled=false` способности с `condition_apply` пропускаются
## (герой выбирает атакующую/доп.-атаку, а не «застревает» на несрабатывающей).
func _choose_generic_ability(actor_id: String, actor: Dictionary, abilities: Dictionary, enemies: Array[Dictionary], hp_ratio: float, conditions_enabled: bool = true, order_id: String = "") -> Dictionary:
	var ability_ids: Array = []
	for key in abilities.keys():
		ability_ids.append(String(key))
	ability_ids.sort()
	var enemy_control_id := ""
	var self_buff_id := ""
	var extra_action_id := ""
	var attack_id := ""
	var defensive_order := DEFENSIVE_ORDER_IDS.has(order_id)
	# При оборонительном/отступательном приказе рискованная способность с
	# собственной ценой HP не применяется, пока здоровье ниже 50%.
	var self_damage_hp_ratio_limit := 0.5 if defensive_order else 0.25
	for ability_id in ability_ids:
		if ability_id in ["ability_second_wind", "ability_action_surge", "ability_arcane_recovery"] or HEAL_ABILITY_IDS.has(ability_id):
			continue
		var ability_value: Variant = abilities.get(ability_id, null)
		if typeof(ability_value) != TYPE_DICTIONARY:
			continue
		var ability: Dictionary = ability_value
		if int(ability.get("uses_remaining", 0)) <= 0:
			continue
		var activation := String(ability.get("activation", "action"))
		if activation == "passive" or activation == "rest":
			continue
		if _ability_has_effect(abilities, ability_id, "heal"):
			continue
		var condition_target := String(ability.get("condition_target", ""))
		if not conditions_enabled and not condition_target.is_empty():
			continue
		if condition_target == "enemy" and enemy_control_id.is_empty():
			if _enemy_lacks_ability_conditions(enemies, ability):
				enemy_control_id = ability_id
			continue
		if condition_target == "self" and self_buff_id.is_empty():
			if not _has_active_spell_conditions(actor, ability):
				self_buff_id = ability_id
			continue
		if condition_target.is_empty() and extra_action_id.is_empty():
			if _ability_effect_value(abilities, ability_id, "action_grant") == "extra_action":
				extra_action_id = ability_id
				continue
		if condition_target.is_empty() and attack_id.is_empty():
			if _ability_has_effect(abilities, ability_id, "damage_bonus"):
				var self_cost := _ability_self_damage(abilities, ability_id)
				var hp := int(actor.get("hp", 0))
				if self_cost > 0 and (hp <= self_cost or hp_ratio <= self_damage_hp_ratio_limit):
					continue
				attack_id = ability_id
	# При оборонительном приказе (protect_ally/hold_position/retreat_regroup)
	# защитный бафф важнее контроля врага; при free/focus — прежний порядок.
	if defensive_order and not self_buff_id.is_empty():
		var priority_buff_entry: Dictionary = abilities[self_buff_id]
		var priority_buff_name := String(priority_buff_entry.get("name", self_buff_id))
		return {
			"action": "ability",
			"actor_id": actor_id,
			"ability_id": self_buff_id,
			"ability_name": priority_buff_name,
			"category": "buff",
			"reason": "ability_buff",
			"explanation": "Приказ: сначала защита — способность «%s»." % priority_buff_name,
			"score": 84.0
		}
	if not enemy_control_id.is_empty():
		var control_entry: Dictionary = abilities[enemy_control_id]
		var control_name := String(control_entry.get("name", enemy_control_id))
		return {
			"action": "ability",
			"actor_id": actor_id,
			"ability_id": enemy_control_id,
			"ability_name": control_name,
			"category": "control",
			"reason": "ability_control",
			"explanation": "Живая цель ещё не под действием способности — «%s»." % control_name,
			"score": 82.0
		}
	if not self_buff_id.is_empty():
		var buff_entry: Dictionary = abilities[self_buff_id]
		var buff_name := String(buff_entry.get("name", self_buff_id))
		return {
			"action": "ability",
			"actor_id": actor_id,
			"ability_id": self_buff_id,
			"ability_name": buff_name,
			"category": "buff",
			"reason": "ability_buff",
			"explanation": "Защитное состояние не активно — способность «%s»." % buff_name,
			"score": 78.0
		}
	if not extra_action_id.is_empty():
		var extra_entry: Dictionary = abilities[extra_action_id]
		var extra_name := String(extra_entry.get("name", extra_action_id))
		return {
			"action": "ability",
			"actor_id": actor_id,
			"ability_id": extra_action_id,
			"ability_name": extra_name,
			"category": "extra_action",
			"reason": "press_advantage",
			"explanation": "Есть живые противники и запас сил — способность «%s»." % extra_name,
			"score": 76.0
		}
	if not attack_id.is_empty():
		var attack_entry: Dictionary = abilities[attack_id]
		var attack_name := String(attack_entry.get("name", attack_id))
		return {
			"action": "ability",
			"actor_id": actor_id,
			"ability_id": attack_id,
			"ability_name": attack_name,
			"category": "attack",
			"reason": "ability_attack",
			"explanation": "Есть живые противники — способность «%s»." % attack_name,
			"score": 74.0
		}
	return {}

func _ability_effect_values(abilities: Dictionary, ability_id: String, effect_type: String) -> Array:
	var result: Array = []
	var ability_value: Variant = abilities.get(ability_id, null)
	if typeof(ability_value) != TYPE_DICTIONARY:
		return result
	var raw_effects: Variant = (ability_value as Dictionary).get("effects", [])
	if typeof(raw_effects) != TYPE_ARRAY:
		return result
	for effect in (raw_effects as Array):
		if typeof(effect) == TYPE_DICTIONARY and String((effect as Dictionary).get("type", "")) == effect_type:
			result.append(effect)
	return result

func _ability_has_effect(abilities: Dictionary, ability_id: String, effect_type: String) -> bool:
	return not _ability_effect_values(abilities, ability_id, effect_type).is_empty()

func _ability_effect_value(abilities: Dictionary, ability_id: String, effect_type: String) -> String:
	var effects := _ability_effect_values(abilities, ability_id, effect_type)
	if effects.is_empty():
		return ""
	return String((effects[0] as Dictionary).get("value", ""))

func _ability_self_damage(abilities: Dictionary, ability_id: String) -> int:
	var effects := _ability_effect_values(abilities, ability_id, "self_damage")
	if effects.is_empty():
		return 0
	var amount_value: Variant = (effects[0] as Dictionary).get("amount", 0)
	if typeof(amount_value) == TYPE_INT:
		return maxi(0, int(amount_value))
	if typeof(amount_value) == TYPE_FLOAT and is_finite(float(amount_value)) and float(amount_value) == floor(float(amount_value)):
		return maxi(0, int(amount_value))
	return 0

func _enemy_lacks_ability_conditions(enemies: Array[Dictionary], ability: Dictionary) -> bool:
	var raw_ids: Variant = ability.get("condition_ids", [])
	if typeof(raw_ids) != TYPE_ARRAY or (raw_ids as Array).is_empty():
		return false
	for enemy in enemies:
		if typeof(enemy) != TYPE_DICTIONARY:
			continue
		var enemy_dict: Dictionary = enemy
		if int(enemy_dict.get("hp", 0)) <= 0 or not bool(enemy_dict.get("alive", true)):
			continue
		var active: Variant = enemy_dict.get("rpg_conditions", {})
		var has_all := typeof(active) == TYPE_DICTIONARY
		if has_all:
			for condition_id in (raw_ids as Array):
				if not (active as Dictionary).has(String(condition_id)):
					has_all = false
					break
		if not has_all:
			return true
	return false

func choose_rpg_consumable(actor: Dictionary, enemies: Array[Dictionary], context: Dictionary = {}) -> Dictionary:
	var actor_id := String(actor.get("id", ""))
	var empty_result := {
		"action": "none",
		"actor_id": actor_id,
		"item_id": "",
		"item_name": "",
		"reason": "no_consumable",
		"explanation": "",
		"score": 0.0
	}
	if not bool(actor.get("alive", true)) or int(actor.get("hp", 0)) <= 0:
		return empty_result
	var consumables_value: Variant = context.get("consumables", {})
	if typeof(consumables_value) != TYPE_DICTIONARY or (consumables_value as Dictionary).is_empty():
		return empty_result
	var consumables: Dictionary = consumables_value
	var living_enemies := 0
	for enemy in enemies:
		if typeof(enemy) == TYPE_DICTIONARY and int(enemy.get("hp", 0)) > 0 and bool(enemy.get("alive", true)):
			living_enemies += 1
	if living_enemies <= 0:
		return empty_result
	var hp := int(actor.get("hp", 0))
	var max_hp := maxi(1, int(actor.get("max_hp", 1)))
	if hp >= max_hp:
		return empty_result
	var hp_ratio := float(hp) / float(max_hp)
	var order := _order_context(context)
	var order_id := String(order.get("id", ""))
	var threshold := _order_threshold(context, "consumable_threshold", DEFAULT_CONSUMABLE_THRESHOLD, order_id, ORDER_CONSUMABLE_THRESHOLDS)
	if hp_ratio > threshold:
		return empty_result
	for item_value in consumables.values():
		if typeof(item_value) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = item_value
		if int(item.get("quantity_remaining", 0)) <= 0:
			continue
		var item_id := String(item.get("id", ""))
		var dice := String(item.get("heal_dice", "")).strip_edges()
		if item_id.is_empty() or dice.is_empty():
			continue
		return _tag_order({
			"action": "consumable",
			"actor_id": actor_id,
			"item_id": item_id,
			"item_name": String(item.get("name", item_id)),
			"reason": "wounded_self",
			"explanation": "Здоровье %s не выше порога %s." % [_percent_text(hp_ratio), _percent_text(threshold)],
			"score": 100.0,
			"hp_ratio": hp_ratio
		}, order_id, String(order.get("target_id", "")))
	return empty_result

func choose_rpg_spell(actor: Dictionary, _allies: Array[Dictionary], enemies: Array[Dictionary], context: Dictionary = {}) -> Dictionary:
	var actor_id := String(actor.get("id", ""))
	var empty_result := {
		"action": "none",
		"actor_id": actor_id,
		"spell_id": "",
		"spell_name": "",
		"spell_level": 0,
		"category": "",
		"area": false,
		"reason": "no_spell",
		"explanation": "",
		"score": 0.0
	}
	if not bool(actor.get("alive", true)) or int(actor.get("hp", 0)) <= 0:
		return empty_result
	var state_value: Variant = context.get("spells", {})
	if typeof(state_value) != TYPE_DICTIONARY or (state_value as Dictionary).is_empty():
		return empty_result
	var state: Dictionary = state_value
	var spells_value: Variant = state.get("spells", {})
	if typeof(spells_value) != TYPE_DICTIONARY or (spells_value as Dictionary).is_empty():
		return empty_result
	var spells: Dictionary = spells_value
	var living_enemies := 0
	for enemy in enemies:
		if typeof(enemy) == TYPE_DICTIONARY and int(enemy.get("hp", 0)) > 0 and bool(enemy.get("alive", true)):
			living_enemies += 1
	if living_enemies <= 0:
		return empty_result
	var hp := int(actor.get("hp", 0))
	var max_hp := maxi(1, int(actor.get("max_hp", 1)))
	var order := _order_context(context)
	var order_id := String(order.get("id", ""))
	if hp < max_hp:
		var heal_spell := _spell_entry(spells, "spell_mending_light")
		if not heal_spell.is_empty():
			var heal_level := int(heal_spell.get("level", 1))
			if _spell_slot_available(state, heal_level):
				var hp_ratio := float(hp) / float(max_hp)
				var threshold := _order_threshold(context, "spell_heal_threshold", DEFAULT_SPELL_HEAL_THRESHOLD, order_id, ORDER_SPELL_HEAL_THRESHOLDS)
				if hp_ratio <= threshold:
					var heal_name := String(heal_spell.get("name", "spell_mending_light"))
					return {
						"action": "spell",
						"actor_id": actor_id,
						"spell_id": "spell_mending_light",
						"spell_name": heal_name,
						"spell_level": heal_level,
						"category": "heal",
						"area": false,
						"reason": "wounded_self",
						"explanation": "Здоровье %s не выше порога %s." % [_percent_text(hp_ratio), _percent_text(threshold)],
						"score": 100.0,
						"hp_ratio": hp_ratio
					}
	# Защитное заклинание с состоянием на себя (Щит веры): пока состояние не
	# активно и есть ячейка — обновляет/накладывает защиту до атакующих заклинаний.
	var shield_spell := _spell_entry(spells, "spell_shield_of_faith")
	if not shield_spell.is_empty() and String(shield_spell.get("condition_target", "")) == "self":
		var shield_level := int(shield_spell.get("level", 1))
		if _spell_slot_available(state, shield_level) and not _has_active_spell_conditions(actor, shield_spell):
			var shield_name := String(shield_spell.get("name", "spell_shield_of_faith"))
			return {
				"action": "spell",
				"actor_id": actor_id,
				"spell_id": "spell_shield_of_faith",
				"spell_name": shield_name,
				"spell_level": shield_level,
				"category": "buff",
				"area": false,
				"reason": "defense_buff",
				"explanation": "Защитное состояние не активно — заклинание «%s»." % shield_name,
				"score": 96.0
			}
	# Обобщённый контроль (расширенные каталоги) проверяется раньше именных
	# атакующих заклинаний: цель под контролем не действует, пока состояние
	# активно (базовые герои h001–h005 контроль не знают — их выбор не меняется).
	var early_control := _choose_generic_control_spell(actor_id, state, spells, enemies)
	if not early_control.is_empty():
		return early_control
	# Расширенные атакующие заклинания конкурируют с именным выбором по среднему
	# урону: выбираются, только если доступны и сильнее именного варианта.
	var expanded_damage := _choose_generic_damage_spell(actor_id, state, spells, living_enemies, LEGACY_DAMAGE_SPELL_IDS)
	if not expanded_damage.is_empty():
		var expanded_average := float(expanded_damage.get("average", 0.0))
		expanded_damage.erase("average")
		var legacy_average := _legacy_damage_average(state, spells, living_enemies)
		if legacy_average <= 0.0 or expanded_average > legacy_average:
			return expanded_damage
	var cinder_spell := _spell_entry(spells, "spell_cinder_fan")
	if not cinder_spell.is_empty():
		var cinder_level := int(cinder_spell.get("level", 1))
		var cinder_name := String(cinder_spell.get("name", "spell_cinder_fan"))
		if living_enemies >= 2 and _spell_slot_available(state, cinder_level):
			return {
				"action": "spell",
				"actor_id": actor_id,
				"spell_id": "spell_cinder_fan",
				"spell_name": cinder_name,
				"spell_level": cinder_level,
				"category": "damage",
				"area": true,
				"reason": "area_advantage",
				"explanation": "Живых противников: %d — заклинание по площади." % living_enemies,
				"score": 95.0
			}
	# Заклинание с наведением преимущества на цель (Путеводный луч): расходует
	# ячейку, пока они есть, раньше заговоров.
	var guided_spell := _spell_entry(spells, "spell_guiding_bolt")
	if not guided_spell.is_empty():
		var guided_level := int(guided_spell.get("level", 1))
		if _spell_slot_available(state, guided_level):
			var guided_name := String(guided_spell.get("name", "spell_guiding_bolt"))
			return {
				"action": "spell",
				"actor_id": actor_id,
				"spell_id": "spell_guiding_bolt",
				"spell_name": guided_name,
				"spell_level": guided_level,
				"category": "damage",
				"area": false,
				"reason": "guided_strike",
				"explanation": "Есть живые противники — заклинание «%s»." % guided_name,
				"score": 90.0
			}
	var bolt_spell := _spell_entry(spells, "spell_ember_bolt")
	if not bolt_spell.is_empty():
		var bolt_level := int(bolt_spell.get("level", 0))
		if _spell_slot_available(state, bolt_level):
			var bolt_name := String(bolt_spell.get("name", "spell_ember_bolt"))
			return {
				"action": "spell",
				"actor_id": actor_id,
				"spell_id": "spell_ember_bolt",
				"spell_name": bolt_name,
				"spell_level": bolt_level,
				"category": "damage",
				"area": false,
				"reason": "spell_attack",
				"explanation": "Есть живые противники — заклинание «%s»." % bolt_name,
				"score": 90.0
			}
	if not cinder_spell.is_empty():
		var fallback_level := int(cinder_spell.get("level", 1))
		if _spell_slot_available(state, fallback_level):
			var fallback_name := String(cinder_spell.get("name", "spell_cinder_fan"))
			return {
				"action": "spell",
				"actor_id": actor_id,
				"spell_id": "spell_cinder_fan",
				"spell_name": fallback_name,
				"spell_level": fallback_level,
				"category": "damage",
				"area": true,
				"reason": "spell_attack",
				"explanation": "Есть живые противники — заклинание «%s»." % fallback_name,
				"score": 90.0
			}
	# --- Обобщённый выбор для расширенных каталогов заклинаний ---
	# Срабатывает только если ни одно из именных заклинаний выше не применимо:
	# лечение (любое с healing_dice), self-бафф, чистый контроль и лучшее
	# атакующее заклинание по среднему урону (по площади при 2+ врагах).
	if hp < max_hp:
		var generic_heal := _choose_generic_heal_spell(actor_id, state, spells, hp, max_hp, context)
		if not generic_heal.is_empty():
			return generic_heal
	var generic_buff := _choose_generic_buff_spell(actor, actor_id, state, spells)
	if not generic_buff.is_empty():
		return generic_buff
	var generic_control := _choose_generic_control_spell(actor_id, state, spells, enemies)
	if not generic_control.is_empty():
		return generic_control
	var generic_damage := _choose_generic_damage_spell(actor_id, state, spells, living_enemies)
	if not generic_damage.is_empty():
		generic_damage.erase("average")
		return generic_damage
	return empty_result

# --- Обобщённые помощники выбора заклинаний (расширенные каталоги) ---

func _choose_generic_heal_spell(actor_id: String, state: Dictionary, spells: Dictionary, hp: int, max_hp: int, context: Dictionary) -> Dictionary:
	var hp_ratio := float(hp) / float(max_hp)
	var order_id := String(_order_context(context).get("id", ""))
	var threshold := _order_threshold(context, "spell_heal_threshold", DEFAULT_SPELL_HEAL_THRESHOLD, order_id, ORDER_SPELL_HEAL_THRESHOLDS)
	if hp_ratio > threshold:
		return {}
	for spell_value in spells.values():
		if typeof(spell_value) != TYPE_DICTIONARY:
			continue
		var spell: Dictionary = spell_value
		if String(spell.get("casting_time", "action")) != "action":
			continue
		if String(spell.get("healing_dice", "")).strip_edges().is_empty():
			continue
		var level := int(spell.get("level", 0))
		if not _spell_slot_available(state, level):
			continue
		var spell_id := String(spell.get("id", ""))
		if spell_id.is_empty():
			continue
		var spell_name := String(spell.get("name", spell_id))
		return {
			"action": "spell",
			"actor_id": actor_id,
			"spell_id": spell_id,
			"spell_name": spell_name,
			"spell_level": level,
			"category": "heal",
			"area": false,
			"reason": "wounded_self",
			"explanation": "Здоровье %s не выше порога %s." % [_percent_text(hp_ratio), _percent_text(threshold)],
			"score": 100.0,
			"hp_ratio": hp_ratio
		}
	return {}

func _choose_generic_buff_spell(actor: Dictionary, actor_id: String, state: Dictionary, spells: Dictionary) -> Dictionary:
	for spell_value in spells.values():
		if typeof(spell_value) != TYPE_DICTIONARY:
			continue
		var spell: Dictionary = spell_value
		if String(spell.get("casting_time", "action")) != "action":
			continue
		if String(spell.get("condition_target", "")) != "self":
			continue
		var raw_conditions: Variant = spell.get("conditions", [])
		if typeof(raw_conditions) != TYPE_ARRAY or (raw_conditions as Array).is_empty():
			continue
		var level := int(spell.get("level", 0))
		if not _spell_slot_available(state, level):
			continue
		if _has_active_spell_conditions(actor, spell):
			continue
		var spell_id := String(spell.get("id", ""))
		if spell_id.is_empty():
			continue
		var spell_name := String(spell.get("name", spell_id))
		return {
			"action": "spell",
			"actor_id": actor_id,
			"spell_id": spell_id,
			"spell_name": spell_name,
			"spell_level": level,
			"category": "buff",
			"area": false,
			"reason": "defense_buff",
			"explanation": "Защитное состояние не активно — заклинание «%s»." % spell_name,
			"score": 96.0
		}
	return {}

func _choose_generic_control_spell(actor_id: String, state: Dictionary, spells: Dictionary, enemies: Array[Dictionary]) -> Dictionary:
	for spell_value in spells.values():
		if typeof(spell_value) != TYPE_DICTIONARY:
			continue
		var spell: Dictionary = spell_value
		if String(spell.get("casting_time", "action")) != "action":
			continue
		if String(spell.get("category", "")) != "control" and not bool(spell.get("pure_control", false)):
			continue
		var raw_conditions: Variant = spell.get("conditions", [])
		if typeof(raw_conditions) != TYPE_ARRAY or (raw_conditions as Array).is_empty():
			continue
		if not _enemy_lacks_spell_conditions(enemies, spell):
			continue
		var level := int(spell.get("level", 0))
		if not _spell_slot_available(state, level):
			continue
		var spell_id := String(spell.get("id", ""))
		if spell_id.is_empty():
			continue
		var spell_name := String(spell.get("name", spell_id))
		return {
			"action": "spell",
			"actor_id": actor_id,
			"spell_id": spell_id,
			"spell_name": spell_name,
			"spell_level": level,
			"category": "control",
			"area": false,
			"reason": "spell_control",
			"explanation": "Живая цель ещё не под действием контроля — заклинание «%s»." % spell_name,
			"score": 88.0
		}
	return {}

func _enemy_lacks_spell_conditions(enemies: Array[Dictionary], spell: Dictionary) -> bool:
	var raw_ids: Variant = spell.get("condition_ids", [])
	if typeof(raw_ids) != TYPE_ARRAY or (raw_ids as Array).is_empty():
		return false
	for enemy in enemies:
		if typeof(enemy) != TYPE_DICTIONARY:
			continue
		var enemy_dict: Dictionary = enemy
		if int(enemy_dict.get("hp", 0)) <= 0 or not bool(enemy_dict.get("alive", true)):
			continue
		var active: Variant = enemy_dict.get("rpg_conditions", {})
		var has_all := typeof(active) == TYPE_DICTIONARY
		if has_all:
			for condition_id in (raw_ids as Array):
				if not (active as Dictionary).has(String(condition_id)):
					has_all = false
					break
		if not has_all:
			return true
	return false

func _choose_generic_damage_spell(actor_id: String, state: Dictionary, spells: Dictionary, living_enemies: int, excluded_ids: Array = []) -> Dictionary:
	var best_id := ""
	var best_name := ""
	var best_level := 0
	var best_area := false
	var best_average := -1.0
	var best_area_id := ""
	var best_area_name := ""
	var best_area_level := 0
	var best_area_average := -1.0
	for spell_value in spells.values():
		if typeof(spell_value) != TYPE_DICTIONARY:
			continue
		var spell: Dictionary = spell_value
		if String(spell.get("casting_time", "action")) != "action":
			continue
		var dice := String(spell.get("damage_dice", "")).strip_edges()
		if dice.is_empty():
			continue
		var level := int(spell.get("level", 0))
		if not _spell_slot_available(state, level):
			continue
		var spell_id := String(spell.get("id", ""))
		if spell_id.is_empty() or excluded_ids.has(spell_id):
			continue
		var spell_name := String(spell.get("name", spell_id))
		var average := _spell_average_damage(dice)
		var is_area := bool(spell.get("area", false))
		if average > best_average:
			best_average = average
			best_id = spell_id
			best_name = spell_name
			best_level = level
			best_area = is_area
		if is_area and average > best_area_average:
			best_area_average = average
			best_area_id = spell_id
			best_area_name = spell_name
			best_area_level = level
	if best_id.is_empty():
		return {}
	var chosen_average := best_average
	if living_enemies >= 2 and not best_area_id.is_empty():
		best_id = best_area_id
		best_name = best_area_name
		best_level = best_area_level
		best_area = true
		chosen_average = best_area_average
	return {
		"action": "spell",
		"actor_id": actor_id,
		"spell_id": best_id,
		"spell_name": best_name,
		"spell_level": best_level,
		"category": "damage",
		"area": best_area and living_enemies >= 2,
		"reason": "spell_attack",
		"explanation": "Есть живые противники — заклинание «%s»." % best_name,
		"score": 85.0,
		"average": chosen_average
	}

# Средний урон именного выбора базового среза в текущем состоянии боя (порядок
# именных веток: «Веер искр» по 2+ врагам → «Путеводный луч» → «Уголёк» →
# «Веер искр» по одной цели); 0 — ни одно именное атакующее недоступно.
func _legacy_damage_average(state: Dictionary, spells: Dictionary, living_enemies: int) -> float:
	var cinder := _spell_entry(spells, "spell_cinder_fan")
	if not cinder.is_empty() and living_enemies >= 2 and _spell_slot_available(state, int(cinder.get("level", 1))):
		return _spell_average_damage(String(cinder.get("damage_dice", "")))
	var guiding := _spell_entry(spells, "spell_guiding_bolt")
	if not guiding.is_empty() and _spell_slot_available(state, int(guiding.get("level", 1))):
		return _spell_average_damage(String(guiding.get("damage_dice", "")))
	var ember := _spell_entry(spells, "spell_ember_bolt")
	if not ember.is_empty() and _spell_slot_available(state, int(ember.get("level", 0))):
		return _spell_average_damage(String(ember.get("damage_dice", "")))
	if not cinder.is_empty() and _spell_slot_available(state, int(cinder.get("level", 1))):
		return _spell_average_damage(String(cinder.get("damage_dice", "")))
	return 0.0

# Средний урон простого броска вида `NdM` или `NdM+K` (без учёта критов/спасброска);
# малформленная строка → 0.
func _spell_average_damage(dice: String) -> float:
	var regex := RegEx.new()
	if regex.compile("^([1-9][0-9]{0,2})d(4|6|8|10|12|20)([+-][0-9]{1,3})?$") != OK:
		return 0.0
	var match_result := regex.search(dice.strip_edges())
	if match_result == null:
		return 0.0
	var count := int(match_result.get_string(1))
	var sides := int(match_result.get_string(2))
	var modifier := 0
	var modifier_text := match_result.get_string(3)
	if not modifier_text.is_empty():
		modifier = int(modifier_text)
	return float(count) * float(sides + 1) / 2.0 + float(modifier)

# Запись заклинания из состояния `spell_state`; малформленные/отсутствующие → {}.
func _spell_entry(spells: Dictionary, spell_id: String) -> Dictionary:
	if not spells.has(spell_id):
		return {}
	var entry: Variant = spells[spell_id]
	if typeof(entry) != TYPE_DICTIONARY or (entry as Dictionary).is_empty():
		return {}
	return entry

func _spell_slot_available(state: Dictionary, spell_level: int) -> bool:
	if spell_level <= 0:
		return true
	var slots: Variant = state.get("slots_remaining", {})
	if typeof(slots) != TYPE_DICTIONARY:
		return false
	return int((slots as Dictionary).get(str(spell_level), 0)) > 0

# Активны ли уже все состояния заклинания у героя (runtime-поле `rpg_conditions`,
# которое ведёт BattleManager). Нет поля/пустой список состояний/малформленные
# данные → false (заклинание доступно).
func _has_active_spell_conditions(actor: Dictionary, spell_entry: Dictionary) -> bool:
	var raw_conditions: Variant = actor.get("rpg_conditions", null)
	if typeof(raw_conditions) != TYPE_DICTIONARY:
		return false
	var active: Dictionary = raw_conditions
	var raw_ids: Variant = spell_entry.get("condition_ids", [])
	if typeof(raw_ids) != TYPE_ARRAY or (raw_ids as Array).is_empty():
		return false
	for value in (raw_ids as Array):
		if typeof(value) != TYPE_STRING:
			return false
		var condition_id := String(value)
		if not active.has(condition_id):
			return false
		# Активным считается только непустая запись-словарь состояния
		# (null/пустой словарь/мусор из внешнего контекста — не активное состояние).
		var entry: Variant = active[condition_id]
		if typeof(entry) != TYPE_DICTIONARY or (entry as Dictionary).is_empty():
			return false
	return true

func _percent_text(ratio: float) -> String:
	return "%d%%" % int(round(clampf(ratio, 0.0, 1.0) * 100.0))

func choose_attack_target(actor: Dictionary, allies: Array[Dictionary], enemies: Array[Dictionary], context: Dictionary = {}) -> Dictionary:
	var actor_id := String(actor.get("id", ""))
	var life := _get_life(actor)
	var living_enemies: Array[Dictionary] = []
	for enemy in enemies:
		if typeof(enemy) == TYPE_DICTIONARY and int(enemy.get("hp", 0)) > 0 and bool(enemy.get("alive", true)):
			living_enemies.append(enemy)
	if living_enemies.is_empty():
		return {
			"action": "none",
			"target_id": "",
			"target_name": "",
			"score": 0.0,
			"reason": "no_living_enemies",
			"explanation": "Нет доступных целей.",
			"scores": {},
			"actor_id": actor_id
		}
	var order := _order_context(context)
	var order_id := String(order.get("id", ""))
	if order_id == "focus_target":
		var focus_target: Dictionary = living_enemies[0]
		var explicit_target_id := String(order.get("target_id", ""))
		var matched_explicit := false
		if not explicit_target_id.is_empty():
			for enemy in living_enemies:
				if String(enemy.get("id", "")) == explicit_target_id:
					focus_target = enemy
					matched_explicit = true
					break
		var focus_explanation := "Приказ командира: атаковать приоритетную цель «%s»." % String(focus_target.get("name", "")) if matched_explicit else "Приказ командира: атаковать первую доступную цель."
		var focus_result := _result(actor_id, focus_target, 100.0, "commander_focus_order", focus_explanation, {"focus": 100.0, "total": 100.0})
		focus_result["order_id"] = "focus_target"
		focus_result["order_target_id"] = String(focus_target.get("id", ""))
		return focus_result
	if bool(context.get("focus_order", false)):
		var legacy_focus_target: Dictionary = living_enemies[0]
		var legacy_result := _result(actor_id, legacy_focus_target, 100.0, "commander_focus_order", "Приказ командира: атаковать первую доступную цель.", {"focus": 100.0})
		legacy_result["order_id"] = "focus_target"
		legacy_result["order_target_id"] = String(legacy_focus_target.get("id", ""))
		return legacy_result
	var traits: Dictionary = life["personality"]["traits"]
	var state: Dictionary = life["state"]
	var courage := int(traits.get("courage", 50))
	var caution := int(traits.get("caution", 50))
	var ambition := int(traits.get("ambition", 50))
	var empathy := int(traits.get("empathy", 50))
	var stress := int(state.get("stress", 0))
	var confidence := int(state.get("confidence", 50))
	var defeat_memory_weight := _defeat_memory_weight(life["memories"])
	var threat_factor := (0.2 + float(caution) / 100.0 * 0.6 + float(courage) / 100.0 * 0.2) * (1.0 - float(stress) / 200.0)
	threat_factor *= 1.0 + 0.2 * defeat_memory_weight
	var ally_bond_weight := _wounded_ally_bond_weight(actor_id, allies, life["relationships"])
	var ally_needs_help := _has_wounded_ally(actor_id, allies)
	var protection_factor := float(empathy) / 100.0 * 0.5 + ally_bond_weight * 0.5
	var hero_attack := int(actor.get("attack", 0))
	var order_reason := String(ORDER_DEFENSE_TARGET_REASONS.get(order_id, ""))
	var protected_ally_id := ""
	var protected_ally_ratio := 1.0
	var wounded_ally_exists := _has_wounded_ally(actor_id, allies)
	if order_id == "protect_ally":
		protected_ally_id = String(order.get("target_id", ""))
		if protected_ally_id.is_empty() or protected_ally_id == actor_id:
			protected_ally_id = _resolve_default_protect_target(actor_id, allies)
		protected_ally_ratio = _ally_hp_ratio(protected_ally_id, actor, allies)
	var best_enemy: Dictionary = living_enemies[0]
	var best_components := {}
	var best_total := -1.0
	var best_reason := "counter_threat"
	var score_table := {}
	for enemy in living_enemies:
		var enemy_id := String(enemy.get("id", ""))
		var enemy_hp := maxi(0, int(enemy.get("hp", 0)))
		var enemy_max_hp := maxi(1, int(enemy.get("max_hp", enemy_hp)))
		var enemy_attack := maxi(0, int(enemy.get("attack", 0)))
		var enemy_defense := maxi(0, int(enemy.get("defense", 0)))
		var expected_damage := maxi(1, hero_attack - enemy_defense)
		var finish_score := 0.0
		if expected_damage >= enemy_hp:
			finish_score = 25.0 + 0.2 * float(ambition) + 0.1 * float(confidence)
		var threat_score := clampf(float(enemy_attack) * 4.0, 0.0, 100.0) * threat_factor
		var hp_ratio := clampf(float(enemy_hp) / float(enemy_max_hp), 0.0, 1.0)
		var weakness_score := (1.0 - hp_ratio) * 12.0 * (0.5 + float(ambition) / 100.0)
		var protection_score := 0.0
		if ally_needs_help and protection_factor > 0.0:
			protection_score = clampf(float(enemy_attack) * 3.0, 0.0, 100.0) * protection_factor
		var order_score := _order_target_score(order_id, enemy_attack, hp_ratio, protected_ally_ratio, wounded_ally_exists)
		var total := finish_score + threat_score + weakness_score + protection_score + order_score
		var reason := _pick_reason(finish_score, protection_score, threat_score, weakness_score)
		if order_score > 0.0 and not order_reason.is_empty():
			var best_other := maxf(maxf(finish_score, protection_score), maxf(threat_score, weakness_score))
			if order_score >= best_other:
				reason = order_reason
		var components := {
			"finish": finish_score,
			"threat": threat_score,
			"weakness": weakness_score,
			"protection": protection_score,
			"order": order_score,
			"total": total
		}
		score_table[enemy_id] = components
		if total > best_total:
			best_total = total
			best_enemy = enemy
			best_components = components
			best_reason = reason
	var result := _result(actor_id, best_enemy, best_total, best_reason, _explanation(best_reason), best_components, score_table)
	if not order_id.is_empty():
		result["order_id"] = order_id
		if order_id == "protect_ally" and not protected_ally_id.is_empty():
			result["order_target_id"] = protected_ally_id
	return result

# Вклад приказа в оценку цели (добавляется к обычным компонентам; 0 — приказ
# не влияет на выбор или не является оборонительным).
func _order_target_score(order_id: String, enemy_attack: int, enemy_hp_ratio: float, protected_ally_ratio: float, wounded_ally_exists: bool) -> float:
	match order_id:
		"protect_ally":
			var vulnerable_bonus := 15.0 if protected_ally_ratio < LOW_ALLY_HP_RATIO else 0.0
			return clampf(float(enemy_attack) * 4.0, 0.0, 100.0) * 0.85 + vulnerable_bonus
		"hold_position":
			return maxf(0.0, 15.0 - float(enemy_attack)) * 3.0 + (1.0 - enemy_hp_ratio) * 15.0
		"retreat_regroup":
			var wounded_bonus := 12.0 if wounded_ally_exists else 0.0
			return clampf(float(enemy_attack) * 4.0, 0.0, 100.0) * 0.7 + wounded_bonus
	return 0.0

# Самый уязвимый живой союзник (минимальная доля HP; при равенстве — раньше в
# отряде), исключая самого героя; если других нет — сам герой.
func _resolve_default_protect_target(actor_id: String, allies: Array[Dictionary]) -> String:
	var best_id := ""
	var best_ratio := 2.0
	var self_ratio := 1.0
	for ally in allies:
		if typeof(ally) != TYPE_DICTIONARY:
			continue
		if int(ally.get("hp", 0)) <= 0 or not bool(ally.get("alive", true)):
			continue
		var ally_id := String(ally.get("id", ""))
		var max_hp := maxi(1, int(ally.get("max_hp", 1)))
		var ratio := clampf(float(int(ally.get("hp", 0))) / float(max_hp), 0.0, 1.0)
		if ally_id == actor_id:
			self_ratio = ratio
			continue
		if ratio < best_ratio:
			best_ratio = ratio
			best_id = ally_id
	return best_id if not best_id.is_empty() else actor_id

func _ally_hp_ratio(ally_id: String, actor: Dictionary, allies: Array[Dictionary]) -> float:
	for ally in allies:
		if typeof(ally) == TYPE_DICTIONARY and String(ally.get("id", "")) == ally_id:
			var max_hp := maxi(1, int(ally.get("max_hp", 1)))
			return clampf(float(int(ally.get("hp", 0))) / float(max_hp), 0.0, 1.0)
	if String(actor.get("id", "")) == ally_id:
		var actor_max_hp := maxi(1, int(actor.get("max_hp", 1)))
		return clampf(float(int(actor.get("hp", 0))) / float(actor_max_hp), 0.0, 1.0)
	return 1.0

# Контекст боевого приказа из `context` (этап N4a): `{id, target_id}` или {}
# для свободной тактики/отсутствия приказа. Старый флаг `focus_order` без
# структурированного приказа трактуется как `focus_target` без цели.
func _order_context(context: Dictionary) -> Dictionary:
	var raw: Variant = context.get("order", null)
	if typeof(raw) == TYPE_DICTIONARY:
		var order_dict: Dictionary = raw
		var raw_id := String(order_dict.get("id", ""))
		var normalized := BattleOrderService.normalize_order_id(raw_id)
		if not normalized.is_empty() and normalized != BattleOrderService.ORDER_FREE_TACTICS:
			return {
				"id": normalized,
				"target_id": String(order_dict.get("target_id", "")),
				"instance": String(order_dict.get("instance", "")),
			}
	if bool(context.get("focus_order", false)):
		return {"id": BattleOrderService.ORDER_FOCUS_TARGET, "target_id": "", "instance": ""}
	return {}

# Порог лечения/расходника с учётом приказа: явный override в context важнее
# приказа; иначе — таблица приказа (free/focus сохраняют старые значения).
func _order_threshold(context: Dictionary, key: String, default_value: float, order_id: String, order_table: Dictionary) -> float:
	if context.has(key):
		return clampf(float(context.get(key, default_value)), 0.0, 1.0)
	var base := float(order_table.get(order_id, default_value)) if not order_id.is_empty() else default_value
	return clampf(base, 0.0, 1.0)

# Помечает решение `order_id`/`order_target_id`, если приказ активен (для
# событий боя/аудита).
func _tag_order(result: Dictionary, order_id: String, order_target_id: String = "") -> Dictionary:
	if not order_id.is_empty():
		result["order_id"] = order_id
		if not order_target_id.is_empty():
			result["order_target_id"] = order_target_id
	return result

func _get_life(actor: Dictionary) -> Dictionary:
	var result := _model.validate(actor.get("life", null), String(actor.get("id", "")))
	if bool(result["ok"]):
		return result["life"]
	return _model.default_life()

func _has_wounded_ally(actor_id: String, allies: Array[Dictionary]) -> bool:
	for ally in allies:
		if _is_wounded_ally(actor_id, ally):
			return true
	return false

func _is_wounded_ally(actor_id: String, ally: Dictionary) -> bool:
	if typeof(ally) != TYPE_DICTIONARY:
		return false
	if String(ally.get("id", "")) == actor_id:
		return false
	if not bool(ally.get("alive", true)) or int(ally.get("hp", 1)) <= 0:
		return false
	var max_hp := maxi(1, int(ally.get("max_hp", 1)))
	var ratio := float(int(ally.get("hp", 0))) / float(max_hp)
	return ratio < LOW_ALLY_HP_RATIO

func _defeat_memory_weight(memories: Array) -> float:
	var total := 0.0
	for record in memories:
		if typeof(record) != TYPE_DICTIONARY:
			continue
		var memory: Dictionary = record
		var memory_type := String(memory.get("type", ""))
		if memory_type == "defeat" or memory_type == "humiliation" or memory_type == "injustice":
			total += float(clampi(int(memory.get("importance", 0)), 0, 100))
	return clampf(total / 100.0, 0.0, 1.0)

func _wounded_ally_bond_weight(actor_id: String, allies: Array[Dictionary], relationships: Dictionary) -> float:
	var max_bond := 0.0
	for ally in allies:
		if not _is_wounded_ally(actor_id, ally):
			continue
		var other_id := String(ally.get("id", ""))
		if not relationships.has(other_id):
			continue
		var rel_value: Variant = relationships[other_id]
		if typeof(rel_value) != TYPE_DICTIONARY:
			continue
		var rel: Dictionary = rel_value
		var bond := (float(rel.get("trust", 0)) + float(rel.get("affection", 0)) + float(rel.get("gratitude", 0))) / 300.0
		max_bond = maxf(max_bond, clampf(bond, 0.0, 1.0))
	return max_bond

func _pick_reason(finish_score: float, protection_score: float, threat_score: float, weakness_score: float) -> String:
	if finish_score > 0.0 and finish_score >= protection_score and finish_score >= threat_score and finish_score >= weakness_score:
		return "finish_target"
	if protection_score > 0.0 and protection_score >= threat_score and protection_score >= weakness_score:
		return "protect_allies"
	if threat_score >= weakness_score:
		return "counter_threat"
	return "exploit_weakness"

func _explanation(reason: String) -> String:
	match reason:
		"finish_target":
			return "Цель можно добить этим ударом."
		"protect_allies":
			return "Нужно убрать угрозу для раненого союзника."
		"counter_threat":
			return "Наиболее опасный противник для отряда."
		"exploit_weakness":
			return "Ослабленный противник — выгодная цель."
		"order_protect_ally":
			return "Приказ «Защищать союзника»: убрать угрозу для прикрываемого союзника."
		"order_hold_position":
			return "Приказ «Удерживать позицию»: осторожная цель без лишнего риска."
		"order_retreat_regroup":
			return "Приказ «Отступить»: убрать главную угрозу, чтобы отряд выжил."
	return "Выбрана лучшая доступная цель."

func _result(actor_id: String, enemy: Dictionary, total: float, reason: String, explanation: String, components: Dictionary, score_table: Dictionary = {}) -> Dictionary:
	return {
		"action": "attack",
		"actor_id": actor_id,
		"target_id": String(enemy.get("id", "")),
		"target_name": String(enemy.get("name", "")),
		"score": total,
		"reason": reason,
		"explanation": explanation,
		"components": components,
		"scores": score_table
	}
