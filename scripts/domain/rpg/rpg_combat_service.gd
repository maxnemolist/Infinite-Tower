extends RefCounted

## Доменный помощник боевой адаптации RPG-профиля (этап 4).
## Поддерживает активные способности:
## - ability_second_wind (Воин: лечение 1d10, 2 применения);
## - ability_action_surge (Воин: одна дополнительная атака, 1 применение);
## - ability_mending_prayer (Поддержка: лечение 1d4, 2 применения);
## - ability_lay_on_hands (Страж: лечение 1d8, 1 применение);
## - ability_arcane_recovery (Маг: rest-способность, `resource_grant` `spell_slot` 1,
##   1 применение; адаптация в бою — при исчерпании ячеек восстанавливает 1 ячейку).
## Поддерживает пассивные способности в бою (passive_state):
## - ability_colossus_slayer (добивающий удар: +1d8 по уже раненой цели раз за раунд);
## - ability_hearth_ward (тепло очага: +2 к лечению своих способностей);
## - ability_extra_attack (дополнительная атака: +1 обычная атака за ход);
## - ability_improved_critical (точный расчёт: критический удар d20 на 19–20
##   при включённом правиле `rpg_critical_enabled`).
## Вне боя: ability_favored_enemy (навыковые проверки, +2 к Выживанию) подключена
## через RpgSkillCheckService (`scripts/domain/rpg/rpg_skill_check_service.gd`);
## в бою способность не действует и в passive_state не входит. Остаются
## AC/d20-проверки попадания/преимущество и состояния — TD-43.
## Расходники в бою (consumable_state): предметы из `hero.rpg.inventory`
## (в срезе — только `potion` с `heal_dice`) дают лечение по кубику предмета;
## невалидные записи инвентаря отсекаются валидацией профиля, а предметы
## каталога с отсутствующим/невалидным `heal_dice` пропускаются в состоянии.
## Заклинания в бою (spell_state): поддерживаемые заклинания из `hero.rpg.known_spells`
## (`spell_ember_bolt`, `spell_cinder_fan`, `spell_mending_light` — действие;
## `spell_warding_veil` — реакция, бонус защиты) и ячейки заклинаний из
## `data/rpg/progression.json` на текущий бой.
## Не зависит от UI/файлов; при отсутствии/невалидности `hero.rpg` или каталогов
## возвращает пустое состояние (старое поведение боя сохраняется).
## Предусловие: `catalogs` — результат `RpgCatalogLoader.load_all()`.

const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
const SUPPORTED_SPELL_IDS := [
	"spell_ember_bolt",
	"spell_cinder_fan",
	"spell_mending_light",
	"spell_warding_veil"
]
const MAX_SPELL_DEFENSE_BONUS := 20
const SUPPORTED_ABILITY_IDS := [
	"ability_second_wind",
	"ability_action_surge",
	"ability_mending_prayer",
	"ability_lay_on_hands",
	"ability_arcane_recovery"
]
const PASSIVE_ABILITY_IDS := [
	"ability_colossus_slayer",
	"ability_hearth_ward",
	"ability_extra_attack",
	"ability_improved_critical"
]

var _profile_model = RpgProfileModel.new()
var _progression_service = RpgProgressionService.new()
var _dice_regex := RegEx.new()
var _dice_regex_ready := false

func _init() -> void:
	_dice_regex_ready = _dice_regex.compile("^([1-9][0-9]{0,2})d([1-9][0-9]{0,2})([+-][0-9]{1,5})?$") == OK

func ability_state(hero: Variant, catalogs: Dictionary) -> Dictionary:
	return _collect_abilities(hero, catalogs, SUPPORTED_ABILITY_IDS)

func passive_state(hero: Variant, catalogs: Dictionary) -> Dictionary:
	return _collect_abilities(hero, catalogs, PASSIVE_ABILITY_IDS)

## Состояние расходуемых предметов героя для боя: `id`, `name`, `heal_dice`,
## `quantity`, `quantity_remaining`. Только после полной валидации `hero.rpg`
## и только предметы с валидным `heal_dice` из каталога `items`.
func consumable_state(hero: Variant, catalogs: Dictionary) -> Dictionary:
	if typeof(hero) != TYPE_DICTIONARY or catalogs.is_empty():
		return {}
	var hero_dict: Dictionary = hero
	var raw_rpg: Variant = hero_dict.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY:
		return {}
	var validation: Dictionary = _profile_model.validate(
		raw_rpg,
		catalogs,
		hero_dict.get("level", null),
		"combat rpg"
	)
	if not bool(validation["ok"]):
		return {}
	var profile: Dictionary = validation["profile"]
	var raw_inventory: Variant = profile.get("inventory", [])
	if typeof(raw_inventory) != TYPE_ARRAY:
		return {}
	var items_catalog := _index_items(catalogs)
	var state := {}
	for entry in (raw_inventory as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var item_id := String((entry as Dictionary).get("item_id", "")).strip_edges()
		var quantity := int((entry as Dictionary).get("quantity", 0))
		if item_id.is_empty() or quantity <= 0 or state.has(item_id):
			continue
		if not items_catalog.has(item_id):
			continue
		var item: Dictionary = items_catalog[item_id]
		var heal_dice := String(item.get("heal_dice", "")).strip_edges()
		if heal_dice.is_empty() or not _matches_dice_expression(heal_dice):
			continue
		state[item_id] = {
			"id": item_id,
			"name": String(item.get("name", item_id)),
			"heal_dice": heal_dice,
			"quantity": quantity,
			"quantity_remaining": quantity
		}
	return state

## Состояние заклинаний героя для боя: `spells` (поддерживаемые известные
## заклинания из каталога), `slots_remaining`/`slots_max` (ячейки по уровням
## из progression.json), `casting_ability`/`casting_modifier`. Пустой словарь,
## если герой не кастер, не знает поддерживаемых заклинаний или данные невалидны.
func spell_state(hero: Variant, catalogs: Dictionary) -> Dictionary:
	if typeof(hero) != TYPE_DICTIONARY or catalogs.is_empty():
		return {}
	var hero_dict: Dictionary = hero
	var raw_rpg: Variant = hero_dict.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY:
		return {}
	var validation: Dictionary = _profile_model.validate(
		raw_rpg,
		catalogs,
		hero_dict.get("level", null),
		"combat rpg"
	)
	if not bool(validation["ok"]):
		return {}
	var profile: Dictionary = validation["profile"]
	var classes_catalog := _index_catalog(catalogs, "classes")
	var class_id := String(profile.get("class_id", ""))
	if not classes_catalog.has(class_id):
		return {}
	var class_entry: Dictionary = classes_catalog[class_id]
	var casting_ability := _optional_string(class_entry, "spellcasting_ability")
	if casting_ability.is_empty():
		return {}
	var spells_catalog := _index_catalog(catalogs, "spells")
	var known_spells: Variant = profile.get("known_spells", [])
	if typeof(known_spells) != TYPE_ARRAY:
		return {}
	var spells_state := {}
	for spell_value in (known_spells as Array):
		var spell_id := String(spell_value)
		if not SUPPORTED_SPELL_IDS.has(spell_id):
			continue
		if not spells_catalog.has(spell_id):
			continue
		var entry: Dictionary = spells_catalog[spell_id]
		var damage_dice := _optional_string(entry, "damage_dice")
		var healing_dice := _optional_string(entry, "healing_dice")
		if not damage_dice.is_empty() and not _matches_dice_expression(damage_dice):
			damage_dice = ""
		if not healing_dice.is_empty() and not _matches_dice_expression(healing_dice):
			healing_dice = ""
		var defense_bonus := _spell_defense_bonus(entry)
		var level_value: Variant = entry.get("level", null)
		if not _is_integral_number(level_value):
			continue
		var spell_level := int(level_value)
		if spell_level < 0 or spell_level > 9:
			continue
		# В бою исполняются заклинания с действием (action: урон/лечение по кубикам)
		# и реакции защиты (reaction: `defense_bonus` из effects); бонусные действия
		# и прочие типы не поддерживаются и пропускаются.
		var casting_time := _optional_string(entry, "casting_time")
		if casting_time.is_empty():
			casting_time = "action"
		var stored_defense_bonus := defense_bonus
		if casting_time == "action":
			if damage_dice.is_empty() and healing_dice.is_empty():
				continue
			# `defense_bonus` относится только к реакциям; у action-заклинаний поле 0.
			stored_defense_bonus = 0
		elif casting_time == "reaction":
			if defense_bonus <= 0:
				continue
		else:
			continue
		var requires_attack_roll_value: Variant = entry.get("requires_attack_roll", false)
		var requires_attack_roll: bool = typeof(requires_attack_roll_value) == TYPE_BOOL and bool(requires_attack_roll_value)
		var spell_name := _optional_string(entry, "name")
		if spell_name.is_empty():
			spell_name = spell_id
		spells_state[spell_id] = {
			"id": spell_id,
			"name": spell_name,
			"level": spell_level,
			"casting_time": casting_time,
			"damage_dice": damage_dice,
			"healing_dice": healing_dice,
			"defense_bonus": stored_defense_bonus,
			"requires_attack_roll": requires_attack_roll
		}
	if spells_state.is_empty():
		return {}
	var slots := _normalize_spell_slots(_progression_service.spell_slots_for(hero, catalogs))
	var effective_scores: Dictionary = _profile_model.effective_ability_scores(profile, catalogs)
	var casting_modifier := 0
	if effective_scores.has(casting_ability) and _is_integral_number(effective_scores[casting_ability]):
		casting_modifier = _profile_model.ability_modifier(int(effective_scores[casting_ability]))
	return {
		"spells": spells_state,
		"slots_max": slots.duplicate(true),
		"slots_remaining": slots,
		"casting_ability": casting_ability,
		"casting_modifier": casting_modifier
	}

# Бонус защиты из эффектов заклинания (`effects[].type == "defense_bonus"`):
# максимальный целочисленный `amount` в диапазоне 1..MAX_SPELL_DEFENSE_BONUS.
func _spell_defense_bonus(entry: Dictionary) -> int:
	var effects_value: Variant = entry.get("effects", [])
	if typeof(effects_value) != TYPE_ARRAY:
		return 0
	var best := 0
	for effect in (effects_value as Array):
		if typeof(effect) != TYPE_DICTIONARY:
			continue
		var effect_dict: Dictionary = effect
		if String(effect_dict.get("type", "")) != "defense_bonus":
			continue
		var amount_value: Variant = effect_dict.get("amount", null)
		if not _is_integral_number(amount_value):
			continue
		var amount := int(amount_value)
		if amount >= 1 and amount <= MAX_SPELL_DEFENSE_BONUS and amount > best:
			best = amount
	return best

func _optional_string(entry: Dictionary, key: String) -> String:
	var value: Variant = entry.get(key, null)
	if typeof(value) != TYPE_STRING:
		return ""
	return String(value).strip_edges()

func _normalize_spell_slots(raw: Variant) -> Dictionary:
	var result := {}
	if typeof(raw) != TYPE_DICTIONARY:
		return result
	for key in (raw as Dictionary).keys():
		var level_key := String(key).strip_edges()
		var amount_value: Variant = (raw as Dictionary)[key]
		if level_key.is_empty() or not _is_integral_number(amount_value):
			continue
		var amount := int(amount_value)
		if amount > 0:
			result[level_key] = amount
	return result

func _is_integral_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _collect_abilities(hero: Variant, catalogs: Dictionary, supported_ids: Array) -> Dictionary:
	if typeof(hero) != TYPE_DICTIONARY or catalogs.is_empty():
		return {}
	var hero_dict: Dictionary = hero
	var raw_rpg: Variant = hero_dict.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY:
		return {}
	var validation: Dictionary = _profile_model.validate(
		raw_rpg,
		catalogs,
		hero_dict.get("level", null),
		"combat rpg"
	)
	if not bool(validation["ok"]):
		return {}
	var profile: Dictionary = validation["profile"]
	var raw_abilities: Variant = profile.get("abilities", [])
	if typeof(raw_abilities) != TYPE_ARRAY:
		return {}
	var abilities_catalog := _index_abilities(catalogs)
	var state := {}
	for ability_value in (raw_abilities as Array):
		var ability_id := String(ability_value)
		if not supported_ids.has(ability_id):
			continue
		if not abilities_catalog.has(ability_id):
			continue
		var entry: Dictionary = abilities_catalog[ability_id]
		var raw_effects: Variant = entry.get("effects", [])
		if typeof(raw_effects) != TYPE_ARRAY:
			continue
		var activation := String(entry.get("activation", "passive"))
		var uses_per_rest := maxi(0, int(entry.get("uses_per_rest", 1)))
		if activation != "passive":
			uses_per_rest = maxi(1, uses_per_rest)
		var effects: Array = []
		for effect in (raw_effects as Array):
			if typeof(effect) == TYPE_DICTIONARY:
				effects.append((effect as Dictionary).duplicate(true))
		state[ability_id] = {
			"id": ability_id,
			"name": String(entry.get("name", ability_id)),
			"activation": activation,
			"uses_per_rest": uses_per_rest,
			"uses_remaining": uses_per_rest,
			"effects": effects
		}
	return state

## Сумма целочисленных `amount` эффектов заданного типа по всем пассивным
## способностям героя (например, `extra_attack` → 1, `heal_bonus` → 2).
func passive_amount(passives: Variant, effect_type: String) -> int:
	if typeof(passives) != TYPE_DICTIONARY or (passives as Dictionary).is_empty():
		return 0
	var total := 0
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
			if String(effect_dict.get("type", "")) != effect_type:
				continue
			var amount: Variant = effect_dict.get("amount", 0)
			if typeof(amount) == TYPE_INT or (typeof(amount) == TYPE_FLOAT and is_finite(float(amount)) and float(amount) == floor(float(amount))):
				var value_int := int(amount)
				if value_int > 0:
					total += value_int
	return total

## Кубик урона пассивной способности (например, `damage_bonus` → `"1d8"`).
func passive_dice(passives: Variant, effect_type: String) -> String:
	if typeof(passives) != TYPE_DICTIONARY or (passives as Dictionary).is_empty():
		return ""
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
			if String(effect_dict.get("type", "")) != effect_type:
				continue
			var raw_value: Variant = effect_dict.get("value", null)
			if typeof(raw_value) != TYPE_STRING:
				continue
			var value := String(raw_value).strip_edges()
			if value.is_empty() or not _matches_dice_expression(value):
				continue
			return value
	return ""

func _matches_dice_expression(expression: String) -> bool:
	if not _dice_regex_ready:
		return false
	return _dice_regex.search(expression.strip_edges()) != null

func roll_dice(expression: String, rng: RandomNumberGenerator) -> int:
	if rng == null or not _dice_regex_ready:
		return 0
	var match_result := _dice_regex.search(expression.strip_edges())
	if match_result == null:
		return 0
	var dice_count := int(match_result.get_string(1))
	var dice_sides := int(match_result.get_string(2))
	var modifier := 0
	var modifier_text := match_result.get_string(3)
	if not modifier_text.is_empty():
		modifier = int(modifier_text)
	var total := modifier
	for _index in range(dice_count):
		total += rng.randi_range(1, dice_sides)
	return total

func heal_roll(ability_entry: Dictionary, rng: RandomNumberGenerator) -> int:
	var effects: Variant = ability_entry.get("effects", [])
	if typeof(effects) != TYPE_ARRAY:
		return 0
	for effect in (effects as Array):
		if typeof(effect) != TYPE_DICTIONARY:
			continue
		var effect_dict: Dictionary = effect
		if String(effect_dict.get("type", "")) != "heal":
			continue
		var expression := String(effect_dict.get("value", ""))
		var amount := roll_dice(expression, rng)
		if amount > 0:
			return amount
	return 0

func _index_abilities(catalogs: Dictionary) -> Dictionary:
	return _index_catalog(catalogs, "class_abilities")

func _index_items(catalogs: Dictionary) -> Dictionary:
	return _index_catalog(catalogs, "items")

func _index_catalog(catalogs: Dictionary, catalog_name: String) -> Dictionary:
	var result := {}
	var raw: Variant = catalogs.get(catalog_name, null)
	if typeof(raw) != TYPE_ARRAY:
		return result
	for entry in (raw as Array):
		if typeof(entry) == TYPE_DICTIONARY and typeof(entry.get("id")) == TYPE_STRING:
			result[String(entry["id"]).strip_edges()] = entry
	return result
