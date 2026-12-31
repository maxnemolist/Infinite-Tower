extends RefCounted

## Форматтер RPG-профиля героя для панели UI (TD-41).
## Отделён от HeroLifeFormatter: формирует отдельный блок «RPG-профиль»
## (народ, класс, специализация, предыстория, уровень/опыт/PB, характеристики,
## навыки, владения, заклинания, способности, экипировка, инвентарь) и не смешивает его
## с Character Life. Только чтение данных; защищён от некорректных полей.

const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
const RpgEquipmentService = preload("res://scripts/domain/rpg/rpg_equipment_service.gd")

const ABILITY_ORDER := ["STR", "DEX", "CON", "INT", "WIS", "CHA"]
const ABILITY_SHORT := {
	"STR": "СИЛ",
	"DEX": "ЛОВ",
	"CON": "ТЕЛ",
	"INT": "ИНТ",
	"WIS": "МДР",
	"CHA": "ХАР"
}
const PROFICIENCY_LABELS := {
	"armor_light": "лёгкие доспехи",
	"armor_medium": "средние доспехи",
	"armor_heavy": "тяжёлые доспехи",
	"shield": "щиты",
	"weapons_simple": "простое оружие",
	"weapons_martial": "воинское оружие"
}
const ARRAY_CATALOGS := [
	"races", "classes", "subclasses", "backgrounds", "skills",
	"spells", "class_abilities", "items", "conditions", "monsters"
]
const DICT_CATALOGS := ["progression"]
const INT32_MIN := -2147483648.0
const INT32_MAX := 2147483647.0

var _profile_model = RpgProfileModel.new()
var _progression_service = RpgProgressionService.new()
var _equipment_service = RpgEquipmentService.new()

func format(hero: Variant, catalogs: Variant) -> String:
	if typeof(hero) != TYPE_DICTIONARY:
		return "RPG-профиль: данные недоступны."
	var hero_dict: Dictionary = hero
	if not hero_dict.has("rpg") or hero_dict["rpg"] == null:
		return "RPG-профиль: не назначен."
	var raw_rpg: Variant = hero_dict["rpg"]
	if typeof(raw_rpg) != TYPE_DICTIONARY:
		return "RPG-профиль: данные недоступны."
	var safe_catalogs: Dictionary = _normalize_catalogs(catalogs)
	var raw_profile: Dictionary = raw_rpg
	var hero_level: Variant = hero_dict.get("level", 1)
	var validation: Dictionary = _profile_model.validate(raw_profile, safe_catalogs, hero_level, "ui rpg")
	var profile: Dictionary
	var is_valid := bool(validation["ok"])
	if is_valid:
		profile = validation["profile"]
	else:
		profile = _sanitize_raw_profile(raw_profile)
	var indexes := _build_indexes(safe_catalogs)
	var lines: Array[String] = []
	lines.append("RPG-профиль")
	lines.append("Народ: %s • Класс: %s • Специализация: %s" % [
		_entry_name(indexes["races"], profile.get("race_id", "")),
		_entry_name(indexes["classes"], profile.get("class_id", "")),
		_entry_name(indexes["subclasses"], profile.get("subclass_id", ""))
	])
	lines.append("Предыстория: %s" % _entry_name(indexes["backgrounds"], profile.get("background_id", "")))
	lines.append(_format_progression_line(hero_dict, safe_catalogs))
	lines.append(_format_ability_line(profile, safe_catalogs, is_valid))
	lines.append("Навыки: %s" % _join_named(profile.get("skills", []), indexes["skills"]))
	lines.append("Владения: %s" % _format_proficiencies(profile.get("proficiencies", [])))
	lines.append("Заклинания: %s" % _join_named(profile.get("known_spells", []), indexes["spells"]))
	lines.append("Способности: %s" % _join_named(profile.get("abilities", []), indexes["class_abilities"]))
	lines.append(_format_equipment_line(hero_dict, profile, safe_catalogs, indexes["items"], is_valid))
	lines.append(_format_inventory_line(profile, indexes["items"]))
	return "\n".join(lines)

func _format_progression_line(hero: Dictionary, catalogs: Dictionary) -> String:
	var summary: Dictionary = _progression_service.progression_summary(hero, catalogs)
	if bool(summary.get("ok", false)):
		var line := "Уровень: %d • Опыт: %d" % [int(summary.get("level", 1)), int(summary.get("xp", 0))]
		if bool(summary.get("at_max_level", false)) or int(summary.get("next_level_xp", 0)) <= 0:
			line += " (максимальный уровень)"
		else:
			line += " (до следующего уровня: %d)" % int(summary.get("next_level_xp", 0))
		line += " • Бонус мастерства: +%d" % int(summary.get("proficiency_bonus", 0))
		return line
	var level_text := "—"
	if _is_integral_number(hero.get("level", null)) and int(hero["level"]) >= 1 and int(hero["level"]) <= RpgProfileModel.MAX_LEVEL:
		level_text = str(int(hero["level"]))
	var xp_text := "—"
	if _is_integral_number(hero.get("xp", null)) and int(hero["xp"]) >= 0:
		xp_text = str(int(hero["xp"]))
	return "Уровень: %s • Опыт: %s" % [level_text, xp_text]

func _format_ability_line(profile: Dictionary, catalogs: Dictionary, is_valid: bool) -> String:
	# Для невалидного профиля показываем только базовые значения без расовых
	# бонусов и клампа — как и экипировочные бонусы, они доступны лишь после валидации.
	var effective_scores: Dictionary = {}
	if is_valid:
		effective_scores = _profile_model.effective_ability_scores(profile, catalogs)
	var raw_scores: Variant = profile.get("ability_scores", {})
	var base_scores: Dictionary = raw_scores if typeof(raw_scores) == TYPE_DICTIONARY else {}
	var parts: Array[String] = []
	for ability_id in ABILITY_ORDER:
		var short_label := String(ABILITY_SHORT.get(ability_id, ability_id))
		var score := 0
		var has_score := false
		if effective_scores.has(ability_id) and _is_integral_number(effective_scores[ability_id]):
			score = int(effective_scores[ability_id])
			has_score = true
		elif base_scores.has(ability_id) and _is_integral_number(base_scores[ability_id]):
			score = int(base_scores[ability_id])
			has_score = true
		if not has_score:
			parts.append("%s —" % short_label)
			continue
		var modifier: int = _profile_model.ability_modifier(score)
		var modifier_text := ("+%d" % modifier) if modifier >= 0 else str(modifier)
		parts.append("%s %d (%s)" % [short_label, score, modifier_text])
	return "Характеристики: %s" % ", ".join(parts)

func _format_proficiencies(raw: Variant) -> String:
	if typeof(raw) != TYPE_ARRAY or (raw as Array).is_empty():
		return "—"
	var parts: Array[String] = []
	var seen := {}
	for value in (raw as Array):
		if typeof(value) != TYPE_STRING:
			continue
		var key := String(value).strip_edges()
		if key.is_empty() or seen.has(key):
			continue
		seen[key] = true
		parts.append(String(PROFICIENCY_LABELS.get(key, key)))
	if parts.is_empty():
		return "—"
	return ", ".join(parts)

func _format_equipment_line(hero: Dictionary, profile: Dictionary, catalogs: Dictionary, items: Dictionary, is_valid: bool) -> String:
	var raw_equipment: Variant = profile.get("equipment", {})
	var equipment: Dictionary = raw_equipment if typeof(raw_equipment) == TYPE_DICTIONARY else {}
	var modifier_data: Dictionary = {}
	if is_valid:
		modifier_data = _equipment_service.equipment_modifiers(hero, catalogs)
	var weapon_text := _equipment_slot_text(equipment.get("weapon", null), items)
	if weapon_text != "нет" and int(modifier_data.get("attack_bonus", 0)) > 0:
		weapon_text += " (+%d к урону)" % int(modifier_data["attack_bonus"])
	var armor_text := _equipment_slot_text(equipment.get("armor", null), items)
	if armor_text != "нет" and int(modifier_data.get("defense_bonus", 0)) > 0:
		armor_text += " (+%d к защите)" % int(modifier_data["defense_bonus"])
	var trinket_text := _equipment_slot_text(equipment.get("trinket", null), items)
	return "Экипировка: оружие — %s; броня — %s; безделушка — %s" % [weapon_text, armor_text, trinket_text]

func _format_inventory_line(profile: Dictionary, items: Dictionary) -> String:
	var raw_inventory: Variant = profile.get("inventory", [])
	if typeof(raw_inventory) != TYPE_ARRAY or (raw_inventory as Array).is_empty():
		return "Инвентарь: —"
	var parts: Array[String] = []
	var seen := {}
	for entry in (raw_inventory as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var item_id := _safe_string((entry as Dictionary).get("item_id", ""))
		if item_id.is_empty() or seen.has(item_id):
			continue
		if parts.size() >= RpgProfileModel.MAX_INVENTORY_ITEMS:
			break
		var quantity_value: Variant = (entry as Dictionary).get("quantity", null)
		if not _is_integral_number(quantity_value) or int(quantity_value) < 1:
			continue
		seen[item_id] = true
		var quantity := mini(int(quantity_value), RpgProfileModel.MAX_ITEM_QUANTITY)
		parts.append("%s ×%d" % [_entry_name(items, item_id), quantity])
	if parts.is_empty():
		return "Инвентарь: —"
	return "Инвентарь: %s" % ", ".join(parts)

func _equipment_slot_text(raw_item: Variant, items: Dictionary) -> String:
	if raw_item == null:
		return "нет"
	if typeof(raw_item) != TYPE_STRING:
		return "нет"
	var item_id := String(raw_item).strip_edges()
	if item_id.is_empty():
		return "нет"
	return _entry_name(items, item_id)

func _join_named(raw: Variant, index: Dictionary) -> String:
	if typeof(raw) != TYPE_ARRAY or (raw as Array).is_empty():
		return "—"
	var parts: Array[String] = []
	var seen := {}
	for value in (raw as Array):
		if typeof(value) != TYPE_STRING:
			continue
		var id := String(value).strip_edges()
		if id.is_empty() or seen.has(id):
			continue
		seen[id] = true
		parts.append(_entry_name(index, id))
	if parts.is_empty():
		return "—"
	return ", ".join(parts)

func _entry_name(index: Dictionary, raw_id: Variant) -> String:
	if raw_id == null:
		return "—"
	if typeof(raw_id) != TYPE_STRING:
		return "—"
	var id := String(raw_id).strip_edges()
	if id.is_empty():
		return "—"
	if index.has(id):
		var entry: Variant = index[id]
		if typeof(entry) == TYPE_DICTIONARY:
			var entry_name := String((entry as Dictionary).get("name", "")).strip_edges()
			if not entry_name.is_empty():
				return entry_name
	return id

func _sanitize_raw_profile(raw: Dictionary) -> Dictionary:
	var raw_scores: Variant = raw.get("ability_scores", {})
	var raw_equipment: Variant = raw.get("equipment", {})
	return {
		"race_id": _safe_string(raw.get("race_id", "")),
		"class_id": _safe_string(raw.get("class_id", "")),
		"subclass_id": _safe_string(raw.get("subclass_id", "")),
		"background_id": _safe_string(raw.get("background_id", "")),
		"ability_scores": (raw_scores as Dictionary).duplicate(true) if typeof(raw_scores) == TYPE_DICTIONARY else {},
		"skills": _safe_string_array(raw.get("skills", [])),
		"proficiencies": _safe_string_array(raw.get("proficiencies", [])),
		"known_spells": _safe_string_array(raw.get("known_spells", [])),
		"abilities": _safe_string_array(raw.get("abilities", [])),
		"equipment": (raw_equipment as Dictionary).duplicate(true) if typeof(raw_equipment) == TYPE_DICTIONARY else {},
		"inventory": _safe_inventory(raw.get("inventory", []))
	}

func _safe_inventory(raw: Variant) -> Array:
	if typeof(raw) != TYPE_ARRAY:
		return []
	var result: Array = []
	for entry in (raw as Array):
		if result.size() >= RpgProfileModel.MAX_INVENTORY_ITEMS:
			break
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var item_id := _safe_string((entry as Dictionary).get("item_id", ""))
		var quantity_value: Variant = (entry as Dictionary).get("quantity", null)
		if item_id.is_empty() or not _is_integral_number(quantity_value) or int(quantity_value) < 1:
			continue
		result.append({"item_id": item_id, "quantity": mini(int(quantity_value), RpgProfileModel.MAX_ITEM_QUANTITY)})
	return result

func _safe_string(value: Variant) -> String:
	if typeof(value) != TYPE_STRING:
		return ""
	return String(value).strip_edges()

func _safe_string_array(value: Variant) -> Array:
	if typeof(value) != TYPE_ARRAY:
		return []
	var result: Array = []
	for entry in (value as Array):
		if typeof(entry) == TYPE_STRING and not String(entry).strip_edges().is_empty():
			result.append(String(entry).strip_edges())
	return result

func _normalize_catalogs(raw: Variant) -> Dictionary:
	var result := {}
	if typeof(raw) != TYPE_DICTIONARY:
		return result
	var source: Dictionary = raw
	for catalog_name in ARRAY_CATALOGS:
		if not source.has(catalog_name):
			continue
		var value: Variant = source[catalog_name]
		if typeof(value) == TYPE_ARRAY:
			result[catalog_name] = value
	for catalog_name in DICT_CATALOGS:
		if not source.has(catalog_name):
			continue
		var value: Variant = source[catalog_name]
		if typeof(value) == TYPE_DICTIONARY:
			result[catalog_name] = value
	return result

func _build_indexes(catalogs: Dictionary) -> Dictionary:
	var indexes := {}
	for catalog_name in ["races", "classes", "subclasses", "backgrounds", "skills", "spells", "class_abilities", "items"]:
		var index := {}
		var raw: Variant = catalogs.get(catalog_name, null)
		if typeof(raw) == TYPE_ARRAY:
			for entry in (raw as Array):
				if typeof(entry) == TYPE_DICTIONARY and typeof(entry.get("id")) == TYPE_STRING:
					index[String(entry["id"]).strip_edges()] = entry
		indexes[catalog_name] = index
	return indexes

func _is_integral_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return int(value) >= int(INT32_MIN) and int(value) <= int(INT32_MAX)
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= INT32_MIN and number <= INT32_MAX
	return false
