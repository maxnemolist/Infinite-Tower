extends RefCounted

## Доменная модель RPG-профиля героя (RPG Identity / build).
## Отделена от Character Life: проверяет блок `rpg` по валидированным каталогам
## `data/rpg/*` и не зависит от UI, файловой системы и сохранений.
## Предусловие: `catalogs` — результат `RpgCatalogLoader.load_all()`.

const ABILITY_IDS := ["STR", "DEX", "CON", "INT", "WIS", "CHA"]
const MAX_LEVEL := 20
const MAX_SKILLS := 10
const MAX_PROFICIENCIES := 16
const MAX_KNOWN_SPELLS := 12
const MAX_ABILITIES := 8
const MAX_INVENTORY_ITEMS := 8
const MAX_ITEM_QUANTITY := 99
const INVENTORY_ENTRY_FIELDS := ["item_id", "quantity"]
const ABILITY_SCORE_MIN := 3
const ABILITY_SCORE_MAX := 20
const EQUIPMENT_SLOTS := ["weapon", "armor", "trinket"]
const REQUIRED_FIELDS := [
	"race_id",
	"class_id",
	"background_id",
	"ability_scores",
	"skills",
	"proficiencies",
	"known_spells",
	"abilities",
	"equipment",
]
const ALLOWED_FIELDS := [
	"race_id",
	"class_id",
	"subclass_id",
	"background_id",
	"ability_scores",
	"skills",
	"proficiencies",
	"known_spells",
	"abilities",
	"equipment",
	"inventory",
]
const REQUIRED_CATALOGS := [
	"races",
	"classes",
	"subclasses",
	"backgrounds",
	"skills",
	"class_abilities",
	"spells",
	"items",
]

var last_error := ""

func validate(raw: Variant, catalogs: Dictionary, hero_level: Variant, label: String = "rpg") -> Dictionary:
	last_error = ""
	if not _is_integral_number(hero_level) or int(hero_level) < 1 or int(hero_level) > MAX_LEVEL:
		return _fail_result(label, "уровень героя должен быть целым от 1 до %d" % MAX_LEVEL)
	var level := int(hero_level)
	if typeof(raw) != TYPE_DICTIONARY:
		return _fail_result(label, "должен быть объектом")
	var profile: Dictionary = raw
	var keys_check := _check_keys(profile, ALLOWED_FIELDS, REQUIRED_FIELDS)
	if not keys_check.is_empty():
		return _fail_result(label, keys_check)
	var indexes := _build_indexes(catalogs)
	if indexes.has("__error__"):
		return _fail_result(label, String(indexes["__error__"]))
	var races: Dictionary = indexes["races"]
	var classes: Dictionary = indexes["classes"]
	var subclasses: Dictionary = indexes["subclasses"]
	var backgrounds: Dictionary = indexes["backgrounds"]
	var skills_catalog: Dictionary = indexes["skills"]
	var abilities_catalog: Dictionary = indexes["class_abilities"]
	var spells_catalog: Dictionary = indexes["spells"]
	var items_catalog: Dictionary = indexes["items"]

	for field in ["race_id", "class_id", "background_id"]:
		if not _is_nonempty_string(profile.get(field)):
			return _fail_result(label, "%s должен быть непустой строкой" % field)
	var race_id := String(profile["race_id"]).strip_edges()
	var class_id := String(profile["class_id"]).strip_edges()
	var background_id := String(profile["background_id"]).strip_edges()
	if not races.has(race_id):
		return _fail_result(label, "неизвестный народ: %s" % race_id)
	if not classes.has(class_id):
		return _fail_result(label, "неизвестный класс: %s" % class_id)
	if not backgrounds.has(background_id):
		return _fail_result(label, "неизвестная предыстория: %s" % background_id)
	var class_entry: Dictionary = classes[class_id]
	var background: Dictionary = backgrounds[background_id]

	var subclass_id: Variant = null
	if profile.has("subclass_id") and profile["subclass_id"] != null:
		if not _is_nonempty_string(profile["subclass_id"]):
			return _fail_result(label, "subclass_id должен быть непустой строкой или null")
		var candidate := String(profile["subclass_id"]).strip_edges()
		if not subclasses.has(candidate):
			return _fail_result(label, "неизвестная специализация: %s" % candidate)
		if String((subclasses[candidate] as Dictionary).get("class_id", "")) != class_id:
			return _fail_result(label, "специализация %s не относится к классу %s" % [candidate, class_id])
		subclass_id = candidate

	var raw_scores: Variant = profile["ability_scores"]
	if typeof(raw_scores) != TYPE_DICTIONARY:
		return _fail_result(label, "ability_scores должен быть объектом")
	var scores_dict: Dictionary = raw_scores
	if scores_dict.size() != ABILITY_IDS.size():
		return _fail_result(label, "ability_scores должен содержать все 6 характеристик")
	var normalized_scores := {}
	for ability_id in ABILITY_IDS:
		if not scores_dict.has(ability_id):
			return _fail_result(label, "ability_scores: отсутствует характеристика %s" % ability_id)
		var score_value: Variant = scores_dict[ability_id]
		if not _is_integral_number(score_value):
			return _fail_result(label, "ability_scores.%s должен быть целым числом" % ability_id)
		var score := int(score_value)
		if score < ABILITY_SCORE_MIN or score > ABILITY_SCORE_MAX:
			return _fail_result(label, "ability_scores.%s должен быть в диапазоне от %d до %d" % [ability_id, ABILITY_SCORE_MIN, ABILITY_SCORE_MAX])
		normalized_scores[ability_id] = score

	var skills_result := _validate_unique_ids(profile["skills"], "skills", skills_catalog, 1, MAX_SKILLS)
	if not bool(skills_result["ok"]):
		return _fail_result(label, String(skills_result["error"]))
	var normalized_skills: Array = skills_result["ids"]
	var background_skills: Array = background.get("skill_ids", [])
	for background_skill in background_skills:
		if not normalized_skills.has(String(background_skill)):
			return _fail_result(label, "skills должны включать навыки предыстории: %s" % String(background_skill))
	var choice_options: Array = (class_entry.get("skill_choices", {}) as Dictionary).get("options", [])
	var choice_limit := int((class_entry.get("skill_choices", {}) as Dictionary).get("choose", 0))
	var extra_skills := 0
	for skill_id in normalized_skills:
		var text := String(skill_id)
		if background_skills.has(text):
			continue
		if not choice_options.has(text):
			return _fail_result(label, "навык %s не входит в варианты класса %s и предысторию" % [text, class_id])
		extra_skills += 1
	if extra_skills > choice_limit:
		return _fail_result(label, "выбрано слишком много классовых навыков (%d > %d)" % [extra_skills, choice_limit])

	# Homebrew-классы dnd.su: у части классов в источнике нет владений
	# (например, «Неупокоенная душа»), поэтому для них допустим пустой список.
	var min_proficiencies: int = 0 if (class_entry.get("tags", []) as Array).has("homebrew") else 1
	var proficiency_result := _validate_unique_strings(profile["proficiencies"], "proficiencies", min_proficiencies, MAX_PROFICIENCIES)
	if not bool(proficiency_result["ok"]):
		return _fail_result(label, String(proficiency_result["error"]))
	var normalized_proficiencies: Array = proficiency_result["values"]
	var class_proficiencies: Array = class_entry.get("proficiencies", [])
	for proficiency in normalized_proficiencies:
		if not class_proficiencies.has(String(proficiency)):
			return _fail_result(label, "владение %s не предусмотрено классом %s" % [String(proficiency), class_id])

	var spells_result := _validate_unique_ids(profile["known_spells"], "known_spells", spells_catalog, 0, MAX_KNOWN_SPELLS)
	if not bool(spells_result["ok"]):
		return _fail_result(label, String(spells_result["error"]))
	var normalized_spells: Array = spells_result["ids"]
	var class_spells: Array = class_entry.get("spell_ids", [])
	for spell_id in normalized_spells:
		if not class_spells.has(String(spell_id)):
			return _fail_result(label, "заклинание %s недоступно классу %s" % [String(spell_id), class_id])

	var abilities_result := _validate_unique_ids(profile["abilities"], "abilities", abilities_catalog, 0, MAX_ABILITIES)
	if not bool(abilities_result["ok"]):
		return _fail_result(label, String(abilities_result["error"]))
	var normalized_abilities: Array = abilities_result["ids"]
	var allowed_ability_ids: Array = []
	for ability_id in class_entry.get("ability_ids", []):
		allowed_ability_ids.append(String(ability_id))
	if subclass_id != null:
		for ability_id in (subclasses[String(subclass_id)] as Dictionary).get("ability_ids", []):
			allowed_ability_ids.append(String(ability_id))
	for ability_id in normalized_abilities:
		var ability_key := String(ability_id)
		if not allowed_ability_ids.has(ability_key):
			return _fail_result(label, "способность %s не принадлежит классу/специализации героя" % ability_key)
		var ability_min_level := int((abilities_catalog[ability_key] as Dictionary).get("min_level", 1))
		if ability_min_level > level:
			return _fail_result(label, "способность %s требует уровень %d (герой %d)" % [ability_key, ability_min_level, level])

	var raw_equipment: Variant = profile["equipment"]
	if typeof(raw_equipment) != TYPE_DICTIONARY:
		return _fail_result(label, "equipment должен быть объектом")
	var equipment_dict: Dictionary = raw_equipment
	for slot in equipment_dict.keys():
		if not EQUIPMENT_SLOTS.has(String(slot)):
			return _fail_result(label, "недопустимый слот экипировки: %s" % String(slot))
	var normalized_equipment := {}
	for slot in EQUIPMENT_SLOTS:
		if not equipment_dict.has(slot):
			continue
		var slot_value: Variant = equipment_dict[slot]
		if slot_value == null:
			continue
		if not _is_nonempty_string(slot_value):
			return _fail_result(label, "equipment.%s должен быть непустой строкой или null" % slot)
		var item_id := String(slot_value).strip_edges()
		if not items_catalog.has(item_id):
			return _fail_result(label, "неизвестный предмет в equipment.%s: %s" % [slot, item_id])
		var item_type := String((items_catalog[item_id] as Dictionary).get("item_type", ""))
		if slot == "weapon" and item_type != "weapon":
			return _fail_result(label, "в слот weapon можно экипировать только оружие: %s" % item_id)
		if slot == "armor" and item_type != "armor" and item_type != "shield":
			return _fail_result(label, "в слот armor можно экипировать только броню или щит: %s" % item_id)
		normalized_equipment[slot] = item_id

	# Инвентарь необязателен (legacy-профили без него валидны). В срезе
	# допускаются только расходуемые предметы (зелья с heal_dice) с количеством 1..99.
	var normalized_inventory: Array = []
	if profile.has("inventory"):
		var raw_inventory: Variant = profile["inventory"]
		if typeof(raw_inventory) != TYPE_ARRAY:
			return _fail_result(label, "inventory должен быть массивом")
		var inventory_array: Array = raw_inventory
		if inventory_array.size() > MAX_INVENTORY_ITEMS:
			return _fail_result(label, "inventory: не более %d предметов" % MAX_INVENTORY_ITEMS)
		var seen_inventory_ids := {}
		for index in range(inventory_array.size()):
			var raw_entry: Variant = inventory_array[index]
			if typeof(raw_entry) != TYPE_DICTIONARY:
				return _fail_result(label, "inventory[%d] должен быть объектом" % index)
			var entry: Dictionary = raw_entry
			for key in entry.keys():
				if not INVENTORY_ENTRY_FIELDS.has(String(key)):
					return _fail_result(label, "inventory[%d]: недопустимое поле %s" % [index, String(key)])
			if not entry.has("item_id") or not entry.has("quantity"):
				return _fail_result(label, "inventory[%d]: обязательны item_id и quantity" % index)
			if not _is_nonempty_string(entry["item_id"]):
				return _fail_result(label, "inventory[%d].item_id должен быть непустой строкой" % index)
			var item_id := String(entry["item_id"]).strip_edges()
			if seen_inventory_ids.has(item_id):
				return _fail_result(label, "inventory[%d]: повторяющийся предмет %s" % [index, item_id])
			if not items_catalog.has(item_id):
				return _fail_result(label, "inventory[%d]: неизвестный предмет %s" % [index, item_id])
			var item_entry: Dictionary = items_catalog[item_id]
			if not is_healing_consumable(item_entry):
				return _fail_result(label, "inventory[%d]: предмет %s не является лечебным расходуемым" % [index, item_id])
			var quantity_value: Variant = entry["quantity"]
			if not _is_integral_number(quantity_value):
				return _fail_result(label, "inventory[%d].quantity должно быть целым" % index)
			var quantity := int(quantity_value)
			if quantity < 1 or quantity > MAX_ITEM_QUANTITY:
				return _fail_result(label, "inventory[%d].quantity должно быть от 1 до %d" % [index, MAX_ITEM_QUANTITY])
			seen_inventory_ids[item_id] = true
			normalized_inventory.append({"item_id": item_id, "quantity": quantity})

	return {
		"ok": true,
		"error": "",
		"profile": {
			"race_id": race_id,
			"class_id": class_id,
			"subclass_id": subclass_id,
			"background_id": background_id,
			"ability_scores": normalized_scores,
			"skills": normalized_skills,
			"proficiencies": normalized_proficiencies,
			"known_spells": normalized_spells,
			"abilities": normalized_abilities,
			"equipment": normalized_equipment,
			"inventory": normalized_inventory,
		},
	}

func effective_ability_scores(profile: Dictionary, catalogs: Dictionary) -> Dictionary:
	var result := {}
	if typeof(profile.get("ability_scores", null)) != TYPE_DICTIONARY:
		return result
	var raw_scores: Dictionary = profile["ability_scores"]
	var race_bonuses := {}
	var race_id := String(profile.get("race_id", ""))
	for race in catalogs.get("races", []):
		if typeof(race) == TYPE_DICTIONARY and String(race.get("id", "")) == race_id:
			var bonuses: Variant = race.get("ability_bonuses", {})
			if typeof(bonuses) == TYPE_DICTIONARY:
				race_bonuses = bonuses
			break
	for ability_id in ABILITY_IDS:
		if not _is_integral_number(raw_scores.get(ability_id)):
			continue
		result[ability_id] = mini(ABILITY_SCORE_MAX, int(raw_scores[ability_id]) + int(race_bonuses.get(ability_id, 0)))
	return result

func ability_modifier(score: int) -> int:
	return int(floor(float(score - 10) / 2.0))

func proficiency_bonus(level: int, catalogs: Dictionary) -> int:
	var progression: Variant = catalogs.get("progression", null)
	if typeof(progression) != TYPE_DICTIONARY:
		return 0
	var levels: Variant = (progression as Dictionary).get("levels", null)
	if typeof(levels) != TYPE_ARRAY:
		return 0
	for level_entry in (levels as Array):
		if typeof(level_entry) == TYPE_DICTIONARY and int(level_entry.get("level", 0)) == level:
			return int(level_entry.get("proficiency_bonus", 0))
	return 0

func _build_indexes(catalogs: Dictionary) -> Dictionary:
	if catalogs.is_empty():
		return {"__error__": "каталоги RPG не загружены"}
	var indexes := {}
	for catalog_name in REQUIRED_CATALOGS:
		var raw: Variant = catalogs.get(catalog_name, null)
		if typeof(raw) != TYPE_ARRAY:
			return {"__error__": "каталог %s отсутствует или повреждён" % catalog_name}
		var index := {}
		for entry in (raw as Array):
			if typeof(entry) == TYPE_DICTIONARY and _is_nonempty_string(entry.get("id")):
				index[String(entry["id"]).strip_edges()] = entry
		if index.is_empty():
			return {"__error__": "каталог %s пуст" % catalog_name}
		indexes[catalog_name] = index
	return indexes

func _validate_unique_ids(raw: Variant, field: String, known: Dictionary, min_size: int, max_size: int) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "%s должен быть массивом" % field, "ids": []}
	var array: Array = raw
	if array.size() < min_size or array.size() > max_size:
		return {"ok": false, "error": "%s должен содержать от %d до %d значений" % [field, min_size, max_size], "ids": []}
	var result: Array = []
	var seen := {}
	for index in range(array.size()):
		var value: Variant = array[index]
		if not _is_nonempty_string(value):
			return {"ok": false, "error": "%s[%d] должен быть непустой строкой" % [field, index], "ids": []}
		var id := String(value).strip_edges()
		if seen.has(id):
			return {"ok": false, "error": "%s[%d]: дублирующееся значение %s" % [field, index, id], "ids": []}
		if not known.has(id):
			return {"ok": false, "error": "%s[%d]: неизвестный id %s" % [field, index, id], "ids": []}
		seen[id] = true
		result.append(id)
	return {"ok": true, "error": "", "ids": result}

func _validate_unique_strings(raw: Variant, field: String, min_size: int, max_size: int) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "%s должен быть массивом" % field, "values": []}
	var array: Array = raw
	if array.size() < min_size or array.size() > max_size:
		return {"ok": false, "error": "%s должен содержать от %d до %d значений" % [field, min_size, max_size], "values": []}
	var result: Array = []
	var seen := {}
	for index in range(array.size()):
		var value: Variant = array[index]
		if not _is_nonempty_string(value):
			return {"ok": false, "error": "%s[%d] должен быть непустой строкой" % [field, index], "values": []}
		var text := String(value).strip_edges()
		if seen.has(text):
			return {"ok": false, "error": "%s[%d]: дублирующееся значение %s" % [field, index, text], "values": []}
		seen[text] = true
		result.append(text)
	return {"ok": true, "error": "", "values": result}

func _check_keys(dict: Dictionary, allowed: Array, required: Array) -> String:
	for key in dict.keys():
		if not allowed.has(String(key)):
			return "неизвестное поле %s" % String(key)
	for key in required:
		if not dict.has(key):
			return "отсутствует поле %s" % key
	return ""

# Единый предикат лечебного расходуемого предмета: `potion` с тегом `consumable`
# и непустым `heal_dice` (используется валидацией inventory и пополнением расходников).
func is_healing_consumable(item_entry: Dictionary) -> bool:
	if String(item_entry.get("item_type", "")) != "potion":
		return false
	var tags: Variant = item_entry.get("tags", [])
	if typeof(tags) != TYPE_ARRAY or not (tags as Array).has("consumable"):
		return false
	return _is_nonempty_string(item_entry.get("heal_dice"))

func _is_nonempty_string(value: Variant) -> bool:
	return typeof(value) == TYPE_STRING and not String(value).strip_edges().is_empty()

func _is_integral_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _fail_result(label: String, message: String) -> Dictionary:
	last_error = "%s: %s" % [label, message]
	return {"ok": false, "error": last_error, "profile": {}}
