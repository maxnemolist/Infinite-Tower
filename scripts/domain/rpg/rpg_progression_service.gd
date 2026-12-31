extends RefCounted

## Доменный сервис прогрессии героев (этап 3 D&D-слоя).
## Работает только с данными каталогов `data/rpg/*` (progression + классы/способности),
## не зависит от UI, файловой системы и сохранений. Детерминирован: те же входы
## дают тот же результат; при ошибке герой не мутируется.
## Предусловие: `catalogs` — результат `RpgCatalogLoader.load_all()`.

const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")

const MAX_HERO_LEVEL := 20
const MAX_XP := 2147483647
const ASI_LEVELS := [4, 8, 12, 16, 19]
const ABILITY_ORDER := ["STR", "DEX", "CON", "INT", "WIS", "CHA"]
const ABILITY_CAP := 20
const ASI_AMOUNT := 2

var last_error := ""
var _profile_model = RpgProfileModel.new()

func xp_required_for_level(level: Variant, catalogs: Dictionary) -> int:
	if not _is_integral_number(level):
		return -1
	var progression := _read_progression(catalogs)
	if not bool(progression["ok"]):
		return -1
	var wanted := int(level)
	for level_entry in (progression["levels"] as Array):
		if int(level_entry["level"]) == wanted:
			return int(level_entry["xp_required"])
	return -1

func level_for_xp(xp: Variant, catalogs: Dictionary) -> int:
	if not _is_integral_number(xp) or int(xp) < 0:
		return 0
	var progression := _read_progression(catalogs)
	if not bool(progression["ok"]):
		return 0
	var total := int(xp)
	var best := 0
	for level_entry in (progression["levels"] as Array):
		if int(level_entry["xp_required"]) <= total:
			best = maxi(best, int(level_entry["level"]))
	return best

func next_level_xp(level: Variant, xp: Variant, catalogs: Dictionary) -> int:
	if not _is_integral_number(level) or int(level) < 1 or int(level) > MAX_HERO_LEVEL:
		return -1
	if not _is_integral_number(xp) or int(xp) < 0:
		return -1
	var progression := _read_progression(catalogs)
	if not bool(progression["ok"]):
		return -1
	var current_level := int(level)
	if current_level >= int(progression["max_level"]):
		return 0
	var next_threshold := _xp_for_level_in(progression, current_level + 1)
	if next_threshold < 0:
		return 0
	return maxi(0, next_threshold - int(xp))

func proficiency_bonus_for_level(level: Variant, catalogs: Dictionary) -> int:
	if not _is_integral_number(level):
		return 0
	var progression := _read_progression(catalogs)
	if not bool(progression["ok"]):
		return 0
	var wanted := int(level)
	for level_entry in (progression["levels"] as Array):
		if int(level_entry["level"]) == wanted:
			return int(level_entry["proficiency_bonus"])
	return 0

func spell_slots_for(hero: Variant, catalogs: Dictionary) -> Dictionary:
	if typeof(hero) != TYPE_DICTIONARY:
		return {}
	var hero_dict: Dictionary = hero
	if not _is_integral_number(hero_dict.get("level", null)):
		return {}
	var raw_rpg: Variant = hero_dict.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY:
		return {}
	var class_id := String((raw_rpg as Dictionary).get("class_id", "")).strip_edges()
	if class_id.is_empty():
		return {}
	var progression := _read_progression(catalogs)
	if not bool(progression["ok"]):
		return {}
	var wanted := int(hero_dict["level"])
	for level_entry in (progression["levels"] as Array):
		if int(level_entry["level"]) == wanted:
			var slots_by_class: Dictionary = level_entry.get("spell_slots", {})
			if slots_by_class.has(class_id) and typeof(slots_by_class[class_id]) == TYPE_DICTIONARY:
				return (slots_by_class[class_id] as Dictionary).duplicate(true)
			return {}
	return {}

func progression_summary(hero: Variant, catalogs: Dictionary) -> Dictionary:
	last_error = ""
	if typeof(hero) != TYPE_DICTIONARY:
		return _fail_result("hero должен быть объектом", "invalid_hero")
	var hero_dict: Dictionary = hero
	var level_value: Variant = hero_dict.get("level", null)
	var xp_value: Variant = hero_dict.get("xp", null)
	if not _is_integral_number(level_value) or int(level_value) < 1 or int(level_value) > MAX_HERO_LEVEL:
		return _fail_result("уровень героя должен быть целым от 1 до %d" % MAX_HERO_LEVEL, "invalid_hero")
	if not _is_integral_number(xp_value) or int(xp_value) < 0:
		return _fail_result("опыт героя должен быть неотрицательным целым", "invalid_hero")
	var progression := _read_progression(catalogs)
	if not bool(progression["ok"]):
		return _fail_result(String(progression["error"]), "invalid_progression")
	var level := int(level_value)
	var xp := int(xp_value)
	var max_level := int(progression["max_level"])
	var current_threshold := _xp_for_level_in(progression, level)
	var next_threshold := _xp_for_level_in(progression, level + 1)
	var next_remaining := 0
	if next_threshold >= 0:
		next_remaining = maxi(0, next_threshold - xp)
	return {
		"ok": true,
		"error": "",
		"reason": "",
		"level": level,
		"xp": xp,
		"max_level": max_level,
		"xp_for_current_level": current_threshold if current_threshold >= 0 else 0,
		"xp_for_next_level": next_threshold if next_threshold >= 0 else 0,
		"next_level_xp": next_remaining,
		"at_max_level": next_threshold < 0,
		"proficiency_bonus": proficiency_bonus_for_level(level, catalogs),
		"spell_slots": spell_slots_for(hero_dict, catalogs),
	}

func apply_xp(hero: Variant, amount: Variant, catalogs: Dictionary) -> Dictionary:
	last_error = ""
	if typeof(hero) != TYPE_DICTIONARY:
		return _fail_result("hero должен быть объектом", "invalid_hero")
	if not _is_integral_number(amount) or int(amount) < 0:
		return _fail_result("количество опыта должно быть неотрицательным целым числом", "invalid_amount")
	if int(amount) > MAX_XP:
		return _fail_result("количество опыта превышает допустимый предел", "overflow")
	var hero_dict: Dictionary = hero
	var level_value: Variant = hero_dict.get("level", null)
	var xp_value: Variant = hero_dict.get("xp", null)
	if not _is_integral_number(level_value) or int(level_value) < 1 or int(level_value) > MAX_HERO_LEVEL:
		return _fail_result("уровень героя должен быть целым от 1 до %d" % MAX_HERO_LEVEL, "invalid_hero")
	if not _is_integral_number(xp_value) or int(xp_value) < 0:
		return _fail_result("опыт героя должен быть неотрицательным целым", "invalid_hero")
	var level_before := int(level_value)
	var xp_before := int(xp_value)
	var xp_gained := int(amount)
	if xp_before + xp_gained > MAX_XP or xp_before + xp_gained < 0:
		return _fail_result("суммарный опыт выходит за допустимый предел", "overflow")
	var progression := _read_progression(catalogs)
	if not bool(progression["ok"]):
		return _fail_result(String(progression["error"]), "invalid_progression")
	var xp_after := xp_before + xp_gained
	var max_level := int(progression["max_level"])
	var target_level := level_before
	if level_before < max_level:
		for level_entry in (progression["levels"] as Array):
			var candidate_level := int(level_entry["level"])
			if candidate_level > target_level and candidate_level <= max_level and int(level_entry["xp_required"]) <= xp_after:
				target_level = candidate_level
	# Never downgrade a hero whose saved level is already above the slice table.
	target_level = maxi(target_level, level_before)
	var levels_gained := target_level - level_before

	var rpg_context := _build_unlock_context(hero_dict, catalogs, target_level)
	var working_abilities: Array = (rpg_context["abilities"] as Array).duplicate()
	var can_unlock := bool(rpg_context["ok"])
	var level_ups: Array = []
	var unlocked_flat: Array = []
	var unlocked_ids: Array = []
	var asi_levels: Array = []
	var ability_score_improvements: Array = []
	# Рабочая копия характеристик для ASI (+2 к основной характеристике на
	# уровнях 4/8/12/16/19, потолок 20): применяется только при валидном `rpg`
	# и классе (`can_unlock`), копия фиксируется в герое после проверок.
	var working_scores: Dictionary = {}
	if can_unlock:
		var raw_context_scores: Variant = rpg_context.get("ability_scores", {})
		if typeof(raw_context_scores) == TYPE_DICTIONARY:
			working_scores = (raw_context_scores as Dictionary).duplicate(true)
	var spellcasting_ability := String(rpg_context.get("spellcasting_ability", "")).strip_edges()
	for next_level in range(level_before + 1, target_level + 1):
		var step_unlocked: Array = []
		var asi_applied: Dictionary = {}
		var level_entry := _level_entry_in(progression, next_level)
		var asi := false
		if not level_entry.is_empty():
			asi = bool(level_entry.get("ability_score_improvement", false))
		if asi:
			asi_levels.append(next_level)
			if can_unlock:
				asi_applied = _apply_asi(working_scores, spellcasting_ability)
				if not asi_applied.is_empty():
					var improvement: Dictionary = asi_applied.duplicate(true)
					improvement["level"] = next_level
					ability_score_improvements.append(improvement)
		if can_unlock:
			for ability_id in (rpg_context["allowed_ability_ids"] as Array):
				var ability_key := String(ability_id)
				if working_abilities.has(ability_key):
					continue
				var ability_entry: Variant = rpg_context["ability_catalog"].get(ability_key, null)
				if typeof(ability_entry) != TYPE_DICTIONARY:
					continue
				var min_level := int((ability_entry as Dictionary).get("min_level", 1))
				if min_level > next_level:
					continue
				working_abilities.append(ability_key)
				var item := {
					"id": ability_key,
					"name": String((ability_entry as Dictionary).get("name", ability_key))
				}
				step_unlocked.append(item)
				unlocked_flat.append(item)
				unlocked_ids.append(ability_key)
		level_ups.append({
			"level": next_level,
			"unlocked_abilities": step_unlocked,
			"ability_score_improvement": asi,
			"asi_applied": asi_applied
		})

	# All validation passed: mutate the hero deterministically.
	hero_dict["level"] = target_level
	hero_dict["xp"] = xp_after
	if can_unlock and working_abilities.size() != (rpg_context["abilities"] as Array).size():
		var raw_rpg: Dictionary = hero_dict["rpg"]
		raw_rpg["abilities"] = working_abilities.duplicate()
	if can_unlock and not ability_score_improvements.is_empty():
		var raw_rpg_scores: Variant = hero_dict.get("rpg", null)
		if typeof(raw_rpg_scores) == TYPE_DICTIONARY:
			var rpg_scores: Dictionary = raw_rpg_scores
			rpg_scores["ability_scores"] = working_scores.duplicate(true)
	# Рост боевых характеристик за новые уровни (TD-42): hp/max_hp += среднее
	# хитового кубика класса (`hit_die`), attack += 1 за уровень, defense += 1
	# при переходе на чётный уровень (2, 4, ...). Только при валидном `rpg` и
	# класса; невалидные поля героя не трогаются.
	var combat_growth := {}
	if can_unlock and levels_gained > 0:
		var hit_die := str(rpg_context.get("hit_die", ""))
		var hp_gain := _hit_die_gain(hit_die) * levels_gained
		var attack_gain := levels_gained
		var defense_gain := int(floor(float(target_level) / 2.0)) - int(floor(float(level_before) / 2.0))
		var max_hp_value: Variant = hero_dict.get("max_hp", null)
		var hp_value: Variant = hero_dict.get("hp", null)
		var max_hp_ok := _is_integral_number(max_hp_value) and int(max_hp_value) >= 1
		var hp_ok := _is_integral_number(hp_value) and int(hp_value) >= 0
		if hp_gain > 0 and max_hp_ok and hp_ok:
			hero_dict["max_hp"] = int(max_hp_value) + hp_gain
			hero_dict["hp"] = int(hp_value) + hp_gain
		else:
			hp_gain = 0
		var attack_value: Variant = hero_dict.get("attack", null)
		if attack_gain > 0 and _is_integral_number(attack_value) and int(attack_value) >= 0:
			hero_dict["attack"] = int(attack_value) + attack_gain
		else:
			attack_gain = 0
		var defense_value: Variant = hero_dict.get("defense", null)
		if defense_gain > 0 and _is_integral_number(defense_value) and int(defense_value) >= 0:
			hero_dict["defense"] = int(defense_value) + defense_gain
		else:
			defense_gain = 0
		if hp_gain > 0 or attack_gain > 0 or defense_gain > 0:
			combat_growth = {
				"hit_die": hit_die,
				"hp_gain": hp_gain,
				"attack_gain": attack_gain,
				"defense_gain": defense_gain,
				"hp_after": int(hero_dict.get("hp", 0)) if _is_integral_number(hero_dict.get("hp", 0)) else 0,
				"max_hp_after": int(hero_dict.get("max_hp", 0)) if _is_integral_number(hero_dict.get("max_hp", 0)) else 0,
				"attack_after": int(hero_dict.get("attack", 0)) if _is_integral_number(hero_dict.get("attack", 0)) else 0,
				"defense_after": int(hero_dict.get("defense", 0)) if _is_integral_number(hero_dict.get("defense", 0)) else 0
			}
	var hero_id := String(hero_dict.get("id", ""))
	var hero_name := String(hero_dict.get("name", ""))
	return {
		"ok": true,
		"error": "",
		"reason": "",
		"hero_id": hero_id,
		"hero_name": hero_name,
		"xp_gained": xp_gained,
		"xp_before": xp_before,
		"xp_after": xp_after,
		"level_before": level_before,
		"level_after": target_level,
		"levels_gained": levels_gained,
		"level_ups": level_ups,
		"unlocked_abilities": unlocked_flat,
		"unlocked_ability_ids": unlocked_ids,
		"asi_levels": asi_levels,
		"ability_score_improvements": ability_score_improvements,
		"proficiency_bonus": proficiency_bonus_for_level(target_level, catalogs),
		"spell_slots": spell_slots_for(hero_dict, catalogs),
		"combat_growth": combat_growth,
		"next_level_xp": next_level_xp(target_level, xp_after, catalogs),
		"max_level": max_level,
		"at_max_level": _xp_for_level_in(progression, target_level + 1) < 0,
	}

func _build_unlock_context(hero: Dictionary, catalogs: Dictionary, target_level: int) -> Dictionary:
	var context := {
		"ok": false,
		"abilities": [],
		"allowed_ability_ids": [],
		"ability_catalog": {},
		"class_id": "",
		"hit_die": "",
		"ability_scores": {},
		"spellcasting_ability": ""
	}
	# Only a fully valid RPG profile may receive unlocked abilities; malformed rpg
	# data is left untouched (only level/xp are updated).
	var validation: Dictionary = _profile_model.validate(hero.get("rpg", null), catalogs, target_level, "progression rpg")
	if not bool(validation["ok"]):
		return context
	var rpg_profile: Dictionary = validation["profile"]
	var class_id := String(rpg_profile.get("class_id", ""))
	var classes := _index_by_id(catalogs, "classes")
	if not classes.has(class_id):
		return context
	var class_entry: Dictionary = classes[class_id]
	var abilities_catalog := _index_by_id(catalogs, "class_abilities")
	var allowed: Array = []
	var normalized_abilities: Array = []
	for entry in (rpg_profile.get("abilities", []) as Array):
		var existing_id := String(entry)
		if not normalized_abilities.has(existing_id):
			normalized_abilities.append(existing_id)
	for ability_id in class_entry.get("ability_ids", []):
		var class_ability := String(ability_id)
		if not allowed.has(class_ability):
			allowed.append(class_ability)
	var subclass_id_value: Variant = rpg_profile.get("subclass_id", null)
	if subclass_id_value != null:
		var subclasses := _index_by_id(catalogs, "subclasses")
		var subclass_key := String(subclass_id_value)
		if subclasses.has(subclass_key):
			var subclass_entry: Dictionary = subclasses[subclass_key]
			if String(subclass_entry.get("class_id", "")) == class_id:
				for ability_id in subclass_entry.get("ability_ids", []):
					var subclass_ability := String(ability_id)
					if not allowed.has(subclass_ability):
						allowed.append(subclass_ability)
	context["ok"] = true
	context["abilities"] = normalized_abilities
	context["allowed_ability_ids"] = allowed
	context["ability_catalog"] = abilities_catalog
	context["class_id"] = class_id
	context["hit_die"] = str(class_entry.get("hit_die", ""))
	var raw_scores: Variant = rpg_profile.get("ability_scores", {})
	if typeof(raw_scores) == TYPE_DICTIONARY:
		context["ability_scores"] = (raw_scores as Dictionary).duplicate(true)
	context["spellcasting_ability"] = String(class_entry.get("spellcasting_ability", "")).strip_edges()
	return context

# ASI (+2): если у класса есть заклинательная характеристика, она присутствует
# в профиле и ещё не достигла потолка — повышается она; иначе — наибольшая из
# ещё не достигших потолка характеристик (при равенстве первая в
# ABILITY_ORDER: STR, DEX, CON, INT, WIS, CHA). Потолок — 20 (излишек
# срезается: 19 + 2 → 20, amount = 1). Возвращает `{ability_id, amount,
# score_before, score_after}` или `{}`, если применить нечего (нет валидных
# характеристик или все они уже на 20). Мутирует переданную рабочую копию
# `scores`.
func _apply_asi(scores: Dictionary, spellcasting_ability: String) -> Dictionary:
	if scores.is_empty():
		return {}
	var chosen := ""
	if not spellcasting_ability.is_empty() and scores.has(spellcasting_ability) and _is_integral_number(scores[spellcasting_ability]):
		if int(scores[spellcasting_ability]) < ABILITY_CAP:
			chosen = spellcasting_ability
	if chosen.is_empty():
		var best_score := -2147483648
		for ability_id in ABILITY_ORDER:
			if not scores.has(ability_id):
				continue
			var raw_score: Variant = scores[ability_id]
			if not _is_integral_number(raw_score):
				continue
			var score := int(raw_score)
			if score >= ABILITY_CAP or score <= best_score:
				continue
			best_score = score
			chosen = ability_id
	if chosen.is_empty():
		return {}
	var current := int(scores[chosen])
	var amount := mini(ASI_AMOUNT, ABILITY_CAP - current)
	if amount <= 0:
		return {}
	var after := current + amount
	scores[chosen] = after
	return {"ability_id": chosen, "amount": amount, "score_before": current, "score_after": after}

# Среднее значение хитового кубика класса (`NdM`): ceil(N*(M+1)/2), например
# 1d10 → 6, 1d8 → 5, 1d6 → 4; невалидная строка → 0.
func _hit_die_gain(hit_die: String) -> int:
	var text := hit_die.strip_edges().to_lower()
	var parts := text.split("d")
	if parts.size() != 2:
		return 0
	if not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return 0
	var count := int(parts[0])
	var sides := int(parts[1])
	if count < 1 or count > 999 or sides < 2 or sides > 999:
		return 0
	return int(ceil(float(count) * float(sides + 1) / 2.0))

func _read_progression(catalogs: Dictionary) -> Dictionary:
	if catalogs.is_empty():
		return {"ok": false, "error": "каталоги RPG не загружены", "levels": [], "max_level": 0}
	var raw_progression: Variant = catalogs.get("progression", null)
	if typeof(raw_progression) != TYPE_DICTIONARY:
		return {"ok": false, "error": "каталог progression отсутствует", "levels": [], "max_level": 0}
	var progression: Dictionary = raw_progression
	var raw_levels: Variant = progression.get("levels", null)
	if typeof(raw_levels) != TYPE_ARRAY or (raw_levels as Array).is_empty():
		return {"ok": false, "error": "progression.levels отсутствует или пуст", "levels": [], "max_level": 0}
	var levels: Array = []
	var expected_level := 1
	var previous_xp := -1
	var previous_pb := 0
	for raw_entry in (raw_levels as Array):
		if typeof(raw_entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "progression.levels содержит не объект", "levels": [], "max_level": 0}
		var entry: Dictionary = raw_entry
		var level_value: Variant = entry.get("level", null)
		var xp_value: Variant = entry.get("xp_required", null)
		var pb_value: Variant = entry.get("proficiency_bonus", null)
		if not _is_integral_number(level_value) or int(level_value) != expected_level:
			return {"ok": false, "error": "progression.levels: уровни должны идти подряд от 1", "levels": [], "max_level": 0}
		if not _is_integral_number(xp_value) or int(xp_value) < 0:
			return {"ok": false, "error": "progression.levels: некорректный xp_required", "levels": [], "max_level": 0}
		if expected_level == 1 and int(xp_value) != 0:
			return {"ok": false, "error": "progression.levels: xp_required первого уровня должен быть 0", "levels": [], "max_level": 0}
		if expected_level > 1 and int(xp_value) <= previous_xp:
			return {"ok": false, "error": "progression.levels: xp_required должен возрастать", "levels": [], "max_level": 0}
		if not _is_integral_number(pb_value) or int(pb_value) < 1 or int(pb_value) > 6:
			return {"ok": false, "error": "progression.levels: некорректный proficiency_bonus", "levels": [], "max_level": 0}
		var pb_int := int(pb_value)
		if expected_level > 1 and pb_int < previous_pb:
			return {"ok": false, "error": "progression.levels: proficiency_bonus не должен уменьшаться", "levels": [], "max_level": 0}
		if not entry.has("ability_score_improvement") or typeof(entry["ability_score_improvement"]) != TYPE_BOOL:
			return {"ok": false, "error": "progression.levels: некорректный ability_score_improvement", "levels": [], "max_level": 0}
		var asi_flag := bool(entry["ability_score_improvement"])
		if asi_flag != ASI_LEVELS.has(expected_level):
			return {"ok": false, "error": "progression.levels: ability_score_improvement не соответствует уровню ASI", "levels": [], "max_level": 0}
		if not entry.has("spell_slots") or typeof(entry["spell_slots"]) != TYPE_DICTIONARY:
			return {"ok": false, "error": "progression.levels: некорректный spell_slots", "levels": [], "max_level": 0}
		var normalized_slots := {}
		for caster_key in (entry["spell_slots"] as Dictionary).keys():
			if typeof(caster_key) != TYPE_STRING or String(caster_key).strip_edges().is_empty():
				return {"ok": false, "error": "progression.levels: некорректный ключ spell_slots", "levels": [], "max_level": 0}
			var raw_caster_slots: Variant = (entry["spell_slots"] as Dictionary)[caster_key]
			if typeof(raw_caster_slots) != TYPE_DICTIONARY:
				return {"ok": false, "error": "progression.levels: ячейки класса должны быть объектом", "levels": [], "max_level": 0}
			var normalized_caster := {}
			for slot_key in (raw_caster_slots as Dictionary).keys():
				var slot_key_text := String(slot_key)
				if slot_key_text.length() != 1 or slot_key_text.unicode_at(0) < 49 or slot_key_text.unicode_at(0) > 57:
					return {"ok": false, "error": "progression.levels: недопустимый уровень ячейки", "levels": [], "max_level": 0}
				var slot_count: Variant = (raw_caster_slots as Dictionary)[slot_key]
				if not _is_integral_number(slot_count) or int(slot_count) < 1 or int(slot_count) > 9:
					return {"ok": false, "error": "progression.levels: недопустимое число ячеек", "levels": [], "max_level": 0}
				normalized_caster[slot_key_text] = int(slot_count)
			normalized_slots[String(caster_key).strip_edges()] = normalized_caster
		levels.append({
			"level": int(level_value),
			"xp_required": int(xp_value),
			"proficiency_bonus": pb_int,
			"ability_score_improvement": asi_flag,
			"spell_slots": normalized_slots
		})
		previous_xp = int(xp_value)
		previous_pb = pb_int
		expected_level += 1
	var max_level := levels.size()
	if not progression.has("max_level"):
		return {"ok": false, "error": "progression.max_level отсутствует", "levels": [], "max_level": 0}
	var raw_max: Variant = progression["max_level"]
	if not _is_integral_number(raw_max) or int(raw_max) <= 0 or int(raw_max) > MAX_HERO_LEVEL or int(raw_max) != max_level:
		return {"ok": false, "error": "progression.max_level некорректен или не совпадает с числом уровней", "levels": [], "max_level": 0}
	return {"ok": true, "error": "", "levels": levels, "max_level": max_level}

func _xp_for_level_in(progression: Dictionary, level: int) -> int:
	for level_entry in (progression["levels"] as Array):
		if int(level_entry["level"]) == level:
			return int(level_entry["xp_required"])
	return -1

func _level_entry_in(progression: Dictionary, level: int) -> Dictionary:
	for level_entry in (progression["levels"] as Array):
		if int(level_entry["level"]) == level:
			return level_entry
	return {}

func _index_by_id(catalogs: Dictionary, catalog_name: String) -> Dictionary:
	var result := {}
	var raw: Variant = catalogs.get(catalog_name, null)
	if typeof(raw) != TYPE_ARRAY:
		return result
	for entry in (raw as Array):
		if typeof(entry) == TYPE_DICTIONARY and typeof(entry.get("id")) == TYPE_STRING:
			result[String(entry["id"])] = entry
	return result

func _is_integral_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _fail_result(message: String, reason: String) -> Dictionary:
	last_error = message
	return {
		"ok": false,
		"error": message,
		"reason": reason,
		"hero_id": "",
		"hero_name": "",
		"xp_gained": 0,
		"xp_before": 0,
		"xp_after": 0,
		"level_before": 0,
		"level_after": 0,
		"levels_gained": 0,
		"level_ups": [],
		"unlocked_abilities": [],
		"unlocked_ability_ids": [],
		"asi_levels": [],
		"ability_score_improvements": [],
		"proficiency_bonus": 0,
		"spell_slots": {},
		"combat_growth": {},
		"next_level_xp": 0,
		"max_level": 0,
		"at_max_level": false,
		"level": 0,
		"xp": 0,
		"xp_for_current_level": 0,
		"xp_for_next_level": 0
	}
