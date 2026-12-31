extends RefCounted

## Навыковые проверки вне боя (TD-43, срез 10): d20 + модификатор навыка.
## Модификатор = модификатор характеристики навыка (эффективные характеристики
## героя с расовыми бонусами) + бонус мастерства (если навык есть в
## `hero.rpg.skills`) + сумма пассивных способностей с эффектом
## `skill_bonus` для этого навыка (например, `ability_favored_enemy`: +2 к
## `skill_survival`; учитывается при `abilities_enabled`, по умолчанию true;
## сумма ограничена MAX_SKILL_BONUS = 20). Профиль героя валидируется
## `RpgProfileModel` против каталогов; невалидный профиль/каталоги/навык дают
## `{ok: false, reason}` без броска.
## Проверка детерминирована: `roll_skill_check` использует локальный
## `RandomNumberGenerator` с переданным seed; `check_seed` строит seed из
## соли, героя, навыка и игрового времени.
## Геймплейная интеграция (день гильдии): разведка (`explore`) героя — проверка
## `skill_survival` против EXPLORE_DC = 12; успех даёт EXPLORE_GOLD_REWARD = 10
## золота (`GameSession.simulate_guild_cycle`).
## Предусловие: `catalogs` — результат `RpgCatalogLoader.load_all()`.

const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")

const MAX_SKILL_BONUS := 20
const MAX_INT32 := 2147483647
const MIN_INT32 := -2147483648
const EXPLORE_SKILL_ID := "skill_survival"
const EXPLORE_DC := 12
const EXPLORE_GOLD_REWARD := 10
const ABILITY_IDS := ["STR", "DEX", "CON", "INT", "WIS", "CHA"]

var _profile_model = RpgProfileModel.new()

## Модификатор проверки навыка без броска. Возвращает
## `{ok, reason, skill_id, skill_name, ability_id, ability_modifier, proficient,
## proficiency_bonus, ability_bonus, ability_bonus_ids, ability_bonus_names,
## total_modifier}`. `options.abilities_enabled` (bool, по умолчанию true)
## отключает бонусы способностей (например, `ability_favored_enemy`).
func skill_check_modifier(hero: Variant, skill_id: String, catalogs: Dictionary, options: Dictionary = {}) -> Dictionary:
	var normalized_skill_id := skill_id.strip_edges()
	if typeof(hero) != TYPE_DICTIONARY or catalogs.is_empty() or normalized_skill_id.is_empty():
		return _empty_result(normalized_skill_id, "invalid_input")
	var hero_dict: Dictionary = hero
	var raw_rpg: Variant = hero_dict.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY:
		return _empty_result(normalized_skill_id, "invalid_rpg")
	var validation: Dictionary = _profile_model.validate(raw_rpg, catalogs, hero_dict.get("level", null), "skill check rpg")
	if not bool(validation["ok"]):
		return _empty_result(normalized_skill_id, "invalid_rpg")
	var profile: Dictionary = validation["profile"]
	var skills_index := _index_catalog(catalogs, "skills")
	if not skills_index.has(normalized_skill_id):
		return _empty_result(normalized_skill_id, "unknown_skill")
	var skill_entry: Dictionary = skills_index[normalized_skill_id]
	var ability_id := String(skill_entry.get("ability_id", "")).strip_edges()
	if not ABILITY_IDS.has(ability_id):
		return _empty_result(normalized_skill_id, "invalid_skill")
	var skill_name := String(skill_entry.get("name", normalized_skill_id)).strip_edges()
	if skill_name.is_empty():
		skill_name = normalized_skill_id
	var scores: Dictionary = _profile_model.effective_ability_scores(profile, catalogs)
	var raw_score: Variant = scores.get(ability_id, 10)
	var ability_score := 10
	if typeof(raw_score) == TYPE_INT or typeof(raw_score) == TYPE_FLOAT:
		ability_score = int(raw_score)
	var ability_modifier := _profile_model.ability_modifier(ability_score)
	var proficient := false
	var raw_skills: Variant = profile.get("skills", [])
	if typeof(raw_skills) == TYPE_ARRAY:
		for raw_skill in (raw_skills as Array):
			if String(raw_skill).strip_edges() == normalized_skill_id:
				proficient = true
				break
	var raw_level: Variant = hero_dict.get("level", 1)
	var level := int(raw_level) if _is_integral(raw_level) else 1
	var proficiency_bonus := 0
	if proficient:
		proficiency_bonus = maxi(0, _profile_model.proficiency_bonus(level, catalogs))
	var abilities_enabled := true
	if options.has("abilities_enabled") and typeof(options["abilities_enabled"]) == TYPE_BOOL:
		abilities_enabled = bool(options["abilities_enabled"])
	var ability_bonus := 0
	var ability_bonus_ids: Array = []
	var ability_bonus_names: Array = []
	if abilities_enabled:
		var abilities_index := _index_catalog(catalogs, "class_abilities")
		var raw_abilities: Variant = profile.get("abilities", [])
		if typeof(raw_abilities) == TYPE_ARRAY:
			for raw_ability in (raw_abilities as Array):
				var ability_value := String(raw_ability).strip_edges()
				if not abilities_index.has(ability_value):
					continue
				var ability_entry: Dictionary = abilities_index[ability_value]
				if String(ability_entry.get("activation", "passive")).strip_edges() != "passive":
					continue
				var raw_effects: Variant = ability_entry.get("effects", [])
				if typeof(raw_effects) != TYPE_ARRAY:
					continue
				var matched := false
				for raw_effect in (raw_effects as Array):
					if typeof(raw_effect) != TYPE_DICTIONARY:
						continue
					var effect: Dictionary = raw_effect
					if String(effect.get("type", "")).strip_edges() != "skill_bonus":
						continue
					if String(effect.get("value", "")).strip_edges() != normalized_skill_id:
						continue
					var raw_amount: Variant = effect.get("amount", null)
					if not _is_integral(raw_amount):
						continue
					var amount := int(raw_amount)
					if amount < 1 or amount > MAX_SKILL_BONUS:
						continue
					ability_bonus += amount
					matched = true
				if matched and not ability_bonus_ids.has(ability_value):
					ability_bonus_ids.append(ability_value)
					var ability_name := String(ability_entry.get("name", ability_value)).strip_edges()
					if ability_name.is_empty():
						ability_name = ability_value
					ability_bonus_names.append(ability_name)
		ability_bonus = mini(ability_bonus, MAX_SKILL_BONUS)
	var total_modifier := ability_modifier + proficiency_bonus + ability_bonus
	return {
		"ok": true,
		"reason": "",
		"skill_id": normalized_skill_id,
		"skill_name": skill_name,
		"ability_id": ability_id,
		"ability_modifier": ability_modifier,
		"proficient": proficient,
		"proficiency_bonus": proficiency_bonus,
		"ability_bonus": ability_bonus,
		"ability_bonus_ids": ability_bonus_ids,
		"ability_bonus_names": ability_bonus_names,
		"total_modifier": total_modifier
	}

## Детерминированный бросок d20 (1..20) + модификатор против сложности `dc`.
## Возвращает результат `skill_check_modifier` плюс `roll`, `dc`, `total`,
## `success` (total >= dc), `seed`. При невалидном `dc`/`seed` — `{ok: false}`.
func roll_skill_check(hero: Variant, skill_id: String, catalogs: Dictionary, dc: Variant, seed_value: Variant, options: Dictionary = {}) -> Dictionary:
	var modifier: Dictionary = skill_check_modifier(hero, skill_id, catalogs, options)
	if not bool(modifier.get("ok", false)):
		return modifier
	if not _is_integral(dc):
		return _empty_result(String(modifier.get("skill_id", "")), "invalid_dc")
	if not _is_integral(seed_value):
		return _empty_result(String(modifier.get("skill_id", "")), "invalid_seed")
	var dc_value := int(dc)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(seed_value)
	var roll := rng.randi_range(1, 20)
	var total := roll + int(modifier.get("total_modifier", 0))
	var result: Dictionary = modifier.duplicate(true)
	result["roll"] = roll
	result["dc"] = dc_value
	result["total"] = total
	result["success"] = total >= dc_value
	result["seed"] = int(seed_value)
	return result

## Проверка разведки героя (навык Выживание, DC 12) для дня гильдии:
## детерминированный seed из соли/героя/навыка/игрового времени; успех даёт
## `reward_gold = EXPLORE_GOLD_REWARD` (иначе 0).
func explore_check(hero: Variant, catalogs: Dictionary, game_time: int, options: Dictionary = {}) -> Dictionary:
	var hero_id := ""
	if typeof(hero) == TYPE_DICTIONARY:
		hero_id = String((hero as Dictionary).get("id", "")).strip_edges()
	var seed_value := check_seed("guild_explore", hero_id, EXPLORE_SKILL_ID, game_time)
	var result: Dictionary = roll_skill_check(hero, EXPLORE_SKILL_ID, catalogs, EXPLORE_DC, seed_value, options)
	if not bool(result.get("ok", false)):
		return result
	result["game_time"] = game_time
	result["reward_gold"] = EXPLORE_GOLD_REWARD if bool(result.get("success", false)) else 0
	return result

# Детерминированный seed (не зависит от встроенного хеширования строк):
# полиномиальное смешивание кодов символов.
func check_seed(salt: String, hero_id: String, skill_id: String, game_time: int) -> int:
	var text := "%s|%s|%s|%d" % [salt, hero_id, skill_id, game_time]
	var value := 17
	for index in range(text.length()):
		value = (value * 31 + text.unicode_at(index)) % 2147483647
	return value

func _empty_result(skill_id: String, reason: String) -> Dictionary:
	return {
		"ok": false,
		"reason": reason,
		"skill_id": skill_id,
		"skill_name": "",
		"ability_id": "",
		"ability_modifier": 0,
		"proficient": false,
		"proficiency_bonus": 0,
		"ability_bonus": 0,
		"ability_bonus_ids": [],
		"ability_bonus_names": [],
		"total_modifier": 0
	}

func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return value >= MIN_INT32 and value <= MAX_INT32
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= float(MIN_INT32) and number <= float(MAX_INT32)
	return false

func _index_catalog(catalogs: Dictionary, catalog_name: String) -> Dictionary:
	var index := {}
	var raw: Variant = catalogs.get(catalog_name, null)
	if typeof(raw) != TYPE_ARRAY:
		return index
	for entry in (raw as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var raw_id: Variant = entry.get("id", null)
		if typeof(raw_id) != TYPE_STRING:
			continue
		var id := String(raw_id).strip_edges()
		if not id.is_empty():
			index[id] = entry
	return index
