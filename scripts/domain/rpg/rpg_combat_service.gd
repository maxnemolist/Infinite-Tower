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
## проверка попадания заклинаний, остальные классы/подклассы и спасброски — TD-43.
## Состояния в бою (срез 11): заклинания с `condition_ids` (`spell_shield_of_faith` →
## `condition_shielded`, `spell_guiding_bolt` → `condition_helped`); нормализация
## эффектов состояний (`defense_bonus`, `attack_advantage`, `attack_disadvantage`,
## `movement` без боевого эффекта) выполняется здесь, применение и длительность
## раундов — в BattleManager. Цель состояний: `enemy` (attack_advantage/
## attack_disadvantage) или `self` (defense_bonus); смешанные/несовместимые с
## типом заклинания комбинации не подключаются. С этапа 35 в каталоге 20
## состояний: боевые (`defense_bonus`/`attack_advantage`/`attack_disadvantage`)
## исполняются, справочные (`movement`/`rule_note`) не блокируют уроновые и
## лечащие заклинания; чистый контроль — без урона/лечения при валидном
## спасброске (`pure_control`).
## Расходники в бою (consumable_state): предметы из `hero.rpg.inventory`
## (в срезе — только `potion` с `heal_dice`) дают лечение по кубику предмета;
## невалидные записи инвентаря отсекаются валидацией профиля, а предметы
## каталога с отсутствующим/невалидным `heal_dice` пропускаются в состоянии.
## Заклинания в бою (spell_state): все заклинания каталога из
## `hero.rpg.known_spells` с поддерживаемой механикой (этап 35: полный импорт
## dnd.su — 528 заклинаний; действие — урон/лечение/self-бафф/чистый контроль
## `pure_control`; защитные реакции `spell_warding_veil`/`spell_shield` — бонус
## защиты) и ячейки заклинаний из `data/rpg/progression.json` на текущий бой.
## Спасброски (срез 12): для
## заклинаний с `saving_throw` — характеристика спасброска и сложность
## `save_dc` (8 + бонус мастерства уровня + модификатор кастера);
## `unit_save_modifier` — модификатор спасброска героя (эффективная
## характеристика) или врага (характеристики монстра из каталога `monsters`
## по имени юнита).
## Не зависит от UI/файлов; при отсутствии/невалидности `hero.rpg` или каталогов
## возвращает пустое состояние (старое поведение боя сохраняется).
## Предусловие: `catalogs` — результат `RpgCatalogLoader.load_all()`.

const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
# Полный импорт dnd.su (этап 35): список поддерживаемых заклинаний больше не
# жёстко задан — подключаются все записи каталога `spells`, чья механика
# укладывается в модель боя (урон/лечение/состояние/защита, время действия).
const MAX_SPELL_DEFENSE_BONUS := 20
const ABILITY_IDS := ["STR", "DEX", "CON", "INT", "WIS", "CHA"]
const SUPPORTED_ABILITY_IDS := [
	"ability_second_wind",
	"ability_action_surge",
	"ability_mending_prayer",
	"ability_lay_on_hands",
	"ability_arcane_recovery",
	# Homebrew-классы (этап 39): активные сигнатурные способности.
	"ability_alchemist_acid_bomb",
	"ability_alchemist_healing_salve",
	"ability_blood_hunter_crimson_rite",
	"ability_blood_hunter_blood_curse",
	"ability_shaman_healing_totem",
	"ability_shaman_spirit_ward",
	"ability_warlord_command_strike",
	"ability_stargazer_fate_seal",
	"ability_stargazer_astral_ward",
	"ability_magus_arcane_strike",
	# Homebrew-классы (этап 40): оставшиеся 9 играбельных классов.
	"ability_mystic_psychic_blade",
	"ability_mystic_mind_barrier",
	"ability_jaeger_aimed_shot",
	"ability_runekeeper_rune_of_flame",
	"ability_savant_analytic_strike",
	"ability_alt_barbarian_rage",
	"ability_alt_barbarian_frenzied_blow",
	"ability_alt_fighter_second_wind",
	"ability_alt_fighter_power_strike",
	"ability_alt_monk_flurry",
	"ability_alt_rogue_sneak_strike",
	"ability_alt_rogue_evasion",
	"ability_lingering_soul_phantom_call",
	"ability_lingering_soul_spectral_form",
]
const PASSIVE_ABILITY_IDS := [
	"ability_colossus_slayer",
	"ability_hearth_ward",
	"ability_extra_attack",
	"ability_improved_critical",
	# Homebrew-классы (этап 39): пассивные сигнатурные способности.
	"ability_warlord_tactical_stance",
	"ability_magus_runic_ward",
	# Homebrew-классы (этап 40): пассивные сигнатурные способности.
	"ability_jaeger_beast_companion",
	"ability_runekeeper_rune_of_warding",
	"ability_savant_predictive_ward",
	"ability_alt_monk_breath_ward",
]

var _profile_model = RpgProfileModel.new()
var _progression_service = RpgProgressionService.new()
var _dice_regex := RegEx.new()
var _dice_regex_ready := false
# Индекс монстров по имени для спасбросков (полный бестиарий >2600 записей):
# пересобирается только при смене массива каталога (is_same).
var _monster_index_source: Variant = null
var _monster_index: Dictionary = {}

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
## Опции: `conditions_enabled` (bool, по умолчанию true) — включать заклинания
## с `condition_ids`; при false такие заклинания пропускаются (откат условий).
func spell_state(hero: Variant, catalogs: Dictionary, options: Dictionary = {}) -> Dictionary:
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
	var conditions_catalog := _index_catalog(catalogs, "conditions")
	var conditions_enabled := true
	if options.has("conditions_enabled") and typeof(options["conditions_enabled"]) == TYPE_BOOL:
		conditions_enabled = bool(options["conditions_enabled"])
	var known_spells: Variant = profile.get("known_spells", [])
	if typeof(known_spells) != TYPE_ARRAY:
		return {}
	# Сложность спасбросков заклинаний героя: 8 + бонус мастерства (по уровню
	# героя из progression.json) + модификатор заклинательной характеристики.
	var current_level: Variant = hero_dict.get("level", null)
	var proficiency_bonus := _progression_service.proficiency_bonus_for_level(current_level, catalogs)
	var effective_scores: Dictionary = _profile_model.effective_ability_scores(profile, catalogs)
	var casting_modifier := 0
	if effective_scores.has(casting_ability) and _is_integral_number(effective_scores[casting_ability]):
		casting_modifier = _profile_model.ability_modifier(int(effective_scores[casting_ability]))
	var spell_save_dc := 8 + proficiency_bonus + casting_modifier
	var spells_state := {}
	for spell_value in (known_spells as Array):
		var spell_id := String(spell_value)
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
		# Состояния заклинания (`condition_ids`): только поддерживаемые условия
		# из каталога `conditions` с известными эффектами; при отключённых
		# условиях или неизвестном состоянии заклинание не подключается.
		var raw_condition_ids: Variant = entry.get("condition_ids", [])
		if typeof(raw_condition_ids) != TYPE_ARRAY:
			continue
		var has_condition_ids: bool = not (raw_condition_ids as Array).is_empty()
		var spell_conditions: Array = []
		var spell_condition_ids: Array = []
		if conditions_enabled:
			var parsed_conditions := _spell_conditions(entry, conditions_catalog)
			spell_conditions = parsed_conditions["conditions"]
			spell_condition_ids = parsed_conditions["ids"]
		# Заклинания с состояниями не подключаются, если состояния выключены
		# (откат) или состояние/эффект не поддержаны каталогом.
		if has_condition_ids and spell_conditions.is_empty():
			continue
		# Цель состояний заклинания: все состояния одного типа — "enemy"
		# (дебафф на цель: attack_advantage/attack_disadvantage) или "self"
		# (бафф на заклинателя: defense_bonus); смешанные/неопределённые
		# комбинации не подключаются.
		var condition_target := _spell_condition_target(spell_conditions)
		if not spell_conditions.is_empty() and condition_target.is_empty():
			# Смешанные боевые состояния (и self, и enemy) — ошибка данных,
			# заклинание не подключается. Состояния только со справочным
			# эффектом (rule_note/movement) в бою не исполняются: уроновое или
			# лечащее заклинание подключается без них, чистое воздействие без
			# урона/лечения пропускается.
			if _conditions_have_combat_effect(spell_conditions):
				continue
			if damage_dice.is_empty() and healing_dice.is_empty():
				continue
			spell_conditions = []
			spell_condition_ids = []
			condition_target = ""
		# Спасбросок цели (срез 12): характеристика из `saving_throw` (STR..CHA,
		# иначе пусто) и сложность `save_dc` (0 для заклинаний без спасброска).
		var saving_throw := _optional_string(entry, "saving_throw")
		if not ABILITY_IDS.has(saving_throw):
			saving_throw = ""
		# Без валидного бонуса мастерства (нет/повреждён progression или уровень
		# вне таблицы) спасбросок не подключается — заклинание работает как до
		# среза 12 (полный урон, без бросков).
		if proficiency_bonus <= 0:
			saving_throw = ""
		var stored_save_dc := spell_save_dc if not saving_throw.is_empty() else 0
		# Чистый контроль: заклинание без урона и лечения, накладывающее
		# вражеское состояние через спасбросок (Hold Person, Web и т.п.).
		var pure_control := (
			damage_dice.is_empty()
			and healing_dice.is_empty()
			and condition_target == "enemy"
			and not saving_throw.is_empty()
		)
		# В бою исполняются заклинания с действием (action: урон/лечение по кубикам,
		# бафф-состояние на себя или чистый контроль с спасброском) и реакции
		# защиты (reaction: `defense_bonus` из effects); бонусные действия и прочие
		# типы не поддерживаются и пропускаются. Несовместимые с типом исполнения
		# состояния отклоняются: лечение не накладывает вражеские состояния, урон —
		# self-состояния, заклинание без кубиков — только self-бафф или контроль.
		var casting_time := _optional_string(entry, "casting_time")
		if casting_time.is_empty():
			casting_time = "action"
		var stored_defense_bonus := defense_bonus
		if casting_time == "action":
			if damage_dice.is_empty() and healing_dice.is_empty() and spell_conditions.is_empty():
				continue
			if damage_dice.is_empty() and healing_dice.is_empty() and condition_target != "self" and not pure_control:
				continue
			if not healing_dice.is_empty() and condition_target == "enemy":
				continue
			if not damage_dice.is_empty() and condition_target == "self":
				continue
			# `defense_bonus` относится только к реакциям; у action-заклинаний поле 0.
			stored_defense_bonus = 0
		elif casting_time == "reaction":
			if defense_bonus <= 0 or not spell_conditions.is_empty():
				continue
		else:
			continue
		var requires_attack_roll_value: Variant = entry.get("requires_attack_roll", false)
		var requires_attack_roll: bool = typeof(requires_attack_roll_value) == TYPE_BOOL and bool(requires_attack_roll_value)
		var raw_area_radius: Variant = entry.get("area_radius_ft", 0)
		var area_radius := 0
		if _is_integral_number(raw_area_radius):
			area_radius = clampi(int(raw_area_radius), 0, 300)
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
			"requires_attack_roll": requires_attack_roll,
			"saving_throw": saving_throw,
			"save_dc": stored_save_dc,
			"condition_ids": spell_condition_ids,
			"conditions": spell_conditions,
			"condition_target": condition_target,
			"pure_control": pure_control,
			"area_radius_ft": area_radius,
			"area": area_radius > 0
		}
	if spells_state.is_empty():
		return {}
	var slots := _normalize_spell_slots(_progression_service.spell_slots_for(hero, catalogs))
	return {
		"spells": spells_state,
		"slots_max": slots.duplicate(true),
		"slots_remaining": slots,
		"casting_ability": casting_ability,
		"casting_modifier": casting_modifier
	}

# Модификатор спасброска юнита по характеристике (STR..CHA):
# - герой с валидным `rpg`: модификатор эффективной характеристики (с бонусом народа);
# - враг: характеристика из каталога `monsters` по имени юнита (имена врагов в
#   `battle_rules.json` совпадают с именами монстров каталога), модификатор
#   `ability_modifier`; неизвестный юнит/имя/характеристика → 0.
func unit_save_modifier(unit: Variant, ability_id: String, catalogs: Dictionary) -> int:
	if typeof(unit) != TYPE_DICTIONARY or catalogs.is_empty():
		return 0
	if not ABILITY_IDS.has(ability_id):
		return 0
	var unit_dict: Dictionary = unit
	var raw_rpg: Variant = unit_dict.get("rpg", null)
	if typeof(raw_rpg) == TYPE_DICTIONARY:
		var validation: Dictionary = _profile_model.validate(
			raw_rpg,
			catalogs,
			unit_dict.get("level", null),
			"save rpg"
		)
		if not bool(validation["ok"]):
			# Юнит с полем `rpg` — герой; невалидный профиль не подменяется
			# поиском монстра по имени (модификатор 0).
			return 0
		var scores: Dictionary = _profile_model.effective_ability_scores(validation["profile"], catalogs)
		var hero_score: Variant = scores.get(ability_id, null)
		if not _is_integral_number(hero_score):
			return 0
		return _profile_model.ability_modifier(clampi(int(hero_score), 1, 30))
	var unit_name := _optional_string(unit_dict, "name")
	if unit_name.is_empty():
		return 0
	var monster_value: Variant = _monster_by_name_index(catalogs).get(unit_name, null)
	if typeof(monster_value) != TYPE_DICTIONARY:
		return 0
	var monster: Dictionary = monster_value
	var raw_scores: Variant = monster.get("ability_scores", {})
	if typeof(raw_scores) != TYPE_DICTIONARY:
		return 0
	var monster_score: Variant = (raw_scores as Dictionary).get(ability_id, null)
	if not _is_integral_number(monster_score):
		return 0
	return _profile_model.ability_modifier(clampi(int(monster_score), 1, 30))


func _monster_by_name_index(catalogs: Dictionary) -> Dictionary:
	var raw: Variant = catalogs.get("monsters", null)
	if typeof(raw) != TYPE_ARRAY:
		return {}
	if _monster_index_source == null or not is_same(raw, _monster_index_source):
		_monster_index_source = raw
		_monster_index = {}
		for monster_value in (raw as Array):
			if typeof(monster_value) != TYPE_DICTIONARY:
				continue
			var monster: Dictionary = monster_value
			var monster_name := _optional_string(monster, "name")
			if monster_name.is_empty() or _monster_index.has(monster_name):
				continue
			_monster_index[monster_name] = monster
	return _monster_index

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

# Состояния заклинания из `condition_ids`: только состояния каталога `conditions`
# с известными эффектами (жёсткий список id удалён в этапе 35). Любая
# неизвестная/малформленная ссылка обнуляет список (заклинание не подключается).
# Возвращает `{conditions, ids}`.
func _spell_conditions(entry: Dictionary, conditions_catalog: Dictionary) -> Dictionary:
	var empty_result := {"conditions": [], "ids": []}
	var raw_ids: Variant = entry.get("condition_ids", [])
	if typeof(raw_ids) != TYPE_ARRAY:
		return empty_result
	var result := {"conditions": [], "ids": []}
	var seen := {}
	for value in (raw_ids as Array):
		if typeof(value) != TYPE_STRING:
			return empty_result
		var condition_id := String(value).strip_edges()
		if condition_id.is_empty() or seen.has(condition_id):
			return empty_result
		var condition_entry := _spell_condition_entry(condition_id, conditions_catalog)
		if condition_entry.is_empty():
			return empty_result
		seen[condition_id] = true
		(result["ids"] as Array).append(condition_id)
		(result["conditions"] as Array).append(condition_entry)
	return result

# Нормализованное состояние для боя: `id`, `name`, `duration_rounds`,
# `defense_bonus` (сумма defense_bonus), `attack_advantage`,
# `attack_disadvantage`. `movement` в бою не моделируется и сохраняется без
# эффекта. Неподдерживаемые типы эффектов или малформленные поля → {}.
func _spell_condition_entry(condition_id: String, conditions_catalog: Dictionary) -> Dictionary:
	if not conditions_catalog.has(condition_id):
		return {}
	var raw_entry: Variant = conditions_catalog[condition_id]
	if typeof(raw_entry) != TYPE_DICTIONARY:
		return {}
	var entry: Dictionary = raw_entry
	var raw_effects: Variant = entry.get("effects", [])
	if typeof(raw_effects) != TYPE_ARRAY or (raw_effects as Array).is_empty():
		return {}
	var defense_bonus := 0
	var attack_advantage := false
	var attack_disadvantage := false
	for effect in (raw_effects as Array):
		if typeof(effect) != TYPE_DICTIONARY:
			return {}
		var effect_dict: Dictionary = effect
		var effect_type := String(effect_dict.get("type", ""))
		match effect_type:
			"defense_bonus":
				var amount_value: Variant = effect_dict.get("amount", null)
				if not _is_integral_number(amount_value):
					return {}
				var amount := int(amount_value)
				if amount < -99 or amount > 99:
					return {}
				defense_bonus += amount
			"attack_advantage":
				attack_advantage = true
			"attack_disadvantage":
				attack_disadvantage = true
			"movement", "rule_note":
				pass
			_:
				return {}
	var duration_value: Variant = entry.get("duration_rounds", 0)
	if not _is_integral_number(duration_value):
		return {}
	var duration_rounds := int(duration_value)
	if duration_rounds < 0 or duration_rounds > 100000:
		return {}
	var condition_name := _optional_string(entry, "name")
	if condition_name.is_empty():
		condition_name = condition_id
	return {
		"id": condition_id,
		"name": condition_name,
		"duration_rounds": duration_rounds,
		"defense_bonus": defense_bonus,
		"attack_advantage": attack_advantage,
		"attack_disadvantage": attack_disadvantage
	}

# Цель набора состояний заклинания: "enemy" — все состояния дебаффы на цель
# (attack_advantage/attack_disadvantage без defense_bonus), "self" — все баффы
# на заклинателя (defense_bonus без attack_*); пустой список → ""; смешанные,
# пустые по боевому эффекту (только movement) или малформленные → "".
func _conditions_have_combat_effect(conditions: Array) -> bool:
	for condition in conditions:
		if typeof(condition) != TYPE_DICTIONARY:
			return true
		var entry: Dictionary = condition
		if bool(entry.get("attack_advantage", false)) or bool(entry.get("attack_disadvantage", false)) or int(entry.get("defense_bonus", 0)) != 0:
			return true
	return false


func _spell_condition_target(conditions: Array) -> String:
	if conditions.is_empty():
		return ""
	var target := ""
	for condition in conditions:
		if typeof(condition) != TYPE_DICTIONARY:
			return ""
		var entry: Dictionary = condition
		var is_enemy: bool = bool(entry.get("attack_advantage", false)) or bool(entry.get("attack_disadvantage", false))
		var is_self: bool = int(entry.get("defense_bonus", 0)) != 0
		var condition_kind := ""
		if is_enemy and not is_self:
			condition_kind = "enemy"
		elif is_self and not is_enemy:
			condition_kind = "self"
		else:
			return ""
		if target.is_empty():
			target = condition_kind
		elif target != condition_kind:
			return ""
	return target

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
		var state_entry := {
			"id": ability_id,
			"name": String(entry.get("name", ability_id)),
			"activation": activation,
			"uses_per_rest": uses_per_rest,
			"uses_remaining": uses_per_rest,
			"effects": effects
		}
		# Нормализация condition_apply (этап 39): состояние из каталога conditions
		# + цель (self — defense_bonus без attack_*; enemy — attack_advantage/
		# attack_disadvantage). Невалидная ссылка → способность не подключается.
		var conditions_catalog := _index_catalog(catalogs, "conditions")
		var normalized_conditions: Array = []
		var condition_ids: Array = []
		var condition_target := ""
		var invalid_condition := false
		for effect in effects:
			if typeof(effect) != TYPE_DICTIONARY:
				continue
			var effect_dict: Dictionary = effect
			if String(effect_dict.get("type", "")) != "condition_apply":
				continue
			var condition_id := String(effect_dict.get("value", "")).strip_edges()
			var condition_entry := _spell_condition_entry(condition_id, conditions_catalog)
			if condition_entry.is_empty() or condition_ids.has(condition_id):
				invalid_condition = true
				break
			var condition_kind := condition_target_kind(condition_entry)
			if condition_kind.is_empty():
				invalid_condition = true
				break
			if condition_target.is_empty():
				condition_target = condition_kind
			elif condition_target != condition_kind:
				invalid_condition = true
				break
			condition_ids.append(condition_id)
			normalized_conditions.append(condition_entry)
		if invalid_condition:
			continue
		if not normalized_conditions.is_empty():
			state_entry["conditions"] = normalized_conditions
			state_entry["condition_ids"] = condition_ids
			state_entry["condition_target"] = condition_target
		state[ability_id] = state_entry
	return state


## Цель набора состояний способности: "self" — бафф защиты (defense_bonus без
## attack_*), "enemy" — дебафф цели (attack_advantage/attack_disadvantage),
## смешанные/справочные без боевого эффекта — "".
func condition_target_kind(condition_entry: Dictionary) -> String:
	var defense_bonus := int(condition_entry.get("defense_bonus", 0))
	var attack_advantage := bool(condition_entry.get("attack_advantage", false))
	var attack_disadvantage := bool(condition_entry.get("attack_disadvantage", false))
	var has_attack: bool = attack_advantage or attack_disadvantage
	# Смешанное состояние (и защита, и влияние на атаки) не подключается.
	if has_attack and defense_bonus != 0:
		return ""
	if has_attack:
		return "enemy"
	if defense_bonus != 0:
		return "self"
	return ""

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
