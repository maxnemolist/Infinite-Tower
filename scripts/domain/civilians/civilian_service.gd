extends RefCounted

## Доменные правила обывателей и ремесленников (этап 38): чистая
## детерминированная логика без UI, файлов, RNG и системных часов.
## - структурная валидация записи жителя (`validate_resident_record`) и
##   состояния назначений (`validate_assignments`) — используется SaveManager;
## - проверка соответствия контенту профессий (`validate_with_content`);
## - ключ дубликата (профессия + предрасположенность), назначения и слоты;
## - вклад в обучение (скидка) и план дневной выработки;
## - расчёт стоимости обучения/повышения мастера.
## Входные словари/массивы не мутируются.

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")

const TALENT_TYPES := ["class", "craft"]
const MASTERY_LEVELS := ["apprentice", "master"]
const RARITIES := ["N", "R"]
const MAX_ID_LENGTH := 64
const MAX_MASTERY := 1000000
const RESIDENT_FIELDS := [
	"id",
	"name",
	"profession_id",
	"rarity",
	"talent",
	"mastery",
	"mastery_level",
	"generation_seed",
	"appearance",
	"life",
	# Этап N3a: необязательный маркер авторского не-бойца (content/citizens/<id>).
	"authored_citizen"
]
const REQUIRED_RESIDENT_FIELDS := ["id", "name", "profession_id", "rarity", "talent", "mastery", "mastery_level"]
const TALENT_FIELDS := ["type", "class_id", "craft_id", "label"]
const MAX_ASSIGNMENTS := 256

var _life_model := CharacterLifeModel.new()

func default_state() -> Dictionary:
	return {"assignments": {}}

## Мягкая нормализация состояния назначений: `{assignments: {citizen_id: location_id}}`.
func normalize_state(raw: Variant) -> Dictionary:
	var state := default_state()
	if typeof(raw) != TYPE_DICTIONARY:
		return state
	var raw_assignments: Variant = (raw as Dictionary).get("assignments", null)
	if typeof(raw_assignments) != TYPE_DICTIONARY:
		return state
	var assignments := {}
	for key in (raw_assignments as Dictionary).keys():
		if typeof(key) != TYPE_STRING:
			continue
		var citizen_id := String(key).strip_edges()
		if citizen_id.is_empty() or citizen_id.length() > MAX_ID_LENGTH:
			continue
		var value: Variant = (raw_assignments as Dictionary)[key]
		if typeof(value) != TYPE_STRING:
			continue
		var location_id := String(value).strip_edges()
		if location_id.is_empty() or location_id.length() > MAX_ID_LENGTH:
			continue
		if assignments.size() >= MAX_ASSIGNMENTS:
			break
		if not assignments.has(citizen_id):
			assignments[citizen_id] = location_id
	state["assignments"] = assignments
	return state

# --- Структурная валидация (SaveManager) -------------------------------------

## Структурная проверка записи жителя (без обращения к контенту профессий).
## Возвращает `{ok, error, resident}` с нормализованной копией.
func validate_resident_record(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _fail_record("житель не является объектом")
	var source: Dictionary = raw
	for key in source.keys():
		if not RESIDENT_FIELDS.has(String(key)):
			return _fail_record("житель: неизвестное поле %s" % String(key))
	for field in REQUIRED_RESIDENT_FIELDS:
		if not source.has(field):
			return _fail_record("житель: отсутствует поле %s" % field)
	if typeof(source["id"]) != TYPE_STRING:
		return _fail_record("житель: id должен быть строкой")
	var resident_id := String(source["id"]).strip_edges()
	if resident_id.is_empty() or resident_id.length() > MAX_ID_LENGTH or not _is_slug(resident_id):
		return _fail_record("житель: id должен быть непустым slug [a-z0-9_]")
	if not resident_id.begins_with("civ_"):
		return _fail_record("житель: id должен начинаться с civ_")
	if typeof(source["name"]) != TYPE_STRING or String(source["name"]).strip_edges().is_empty():
		return _fail_record("житель: name должен быть непустой строкой")
	var resident_name := String(source["name"]).strip_edges()
	if resident_name.length() > MAX_ID_LENGTH:
		return _fail_record("житель: name слишком длинное")
	# Этап N3a: авторский не-боец (authored_citizen) может быть «без профессии»
	# (profession_id = "") — до обучения профессии в гильдии.
	var authored_citizen := ""
	if source.has("authored_citizen"):
		if typeof(source["authored_citizen"]) != TYPE_STRING:
			return _fail_record("житель: authored_citizen должен быть строкой")
		authored_citizen = String(source["authored_citizen"]).strip_edges()
		if authored_citizen.is_empty() or authored_citizen.length() > MAX_ID_LENGTH or not _is_slug(authored_citizen):
			return _fail_record("житель: authored_citizen должен быть непустым slug [a-z0-9_]")
	if typeof(source["profession_id"]) != TYPE_STRING:
		return _fail_record("житель: profession_id должен быть строкой")
	var profession_id := String(source["profession_id"]).strip_edges()
	if profession_id.is_empty():
		if authored_citizen.is_empty():
			return _fail_record("житель: profession_id должен быть непустым slug [a-z0-9_]")
	else:
		if profession_id.length() > MAX_ID_LENGTH or not _is_slug(profession_id):
			return _fail_record("житель: profession_id должен быть непустым slug [a-z0-9_]")
	if typeof(source["rarity"]) != TYPE_STRING or not RARITIES.has(String(source["rarity"]).strip_edges()):
		return _fail_record("житель: rarity должна быть N или R")
	var rarity := String(source["rarity"]).strip_edges()
	var talent_result := _validate_talent(source["talent"])
	if not bool(talent_result["ok"]):
		return _fail_record(String(talent_result["error"]))
	if not _is_integral(source["mastery"]):
		return _fail_record("житель: mastery должен быть целым")
	var mastery := int(source["mastery"])
	if mastery < 0 or mastery > MAX_MASTERY:
		return _fail_record("житель: mastery должен быть в диапазоне 0..%d" % MAX_MASTERY)
	if typeof(source["mastery_level"]) != TYPE_STRING or not MASTERY_LEVELS.has(String(source["mastery_level"]).strip_edges()):
		return _fail_record("житель: mastery_level должен быть apprentice или master")
	var mastery_level := String(source["mastery_level"]).strip_edges()
	var normalized := {
		"id": resident_id,
		"name": resident_name,
		"profession_id": profession_id,
		"rarity": rarity,
		"talent": talent_result["talent"],
		"mastery": mastery,
		"mastery_level": mastery_level
	}
	if source.has("generation_seed"):
		if not _is_integral(source["generation_seed"]) or int(source["generation_seed"]) < 0:
			return _fail_record("житель: generation_seed должен быть неотрицательным целым")
		normalized["generation_seed"] = int(source["generation_seed"])
	if source.has("appearance") and source["appearance"] != null:
		var appearance_error := _validate_appearance(source["appearance"])
		if not appearance_error.is_empty():
			return _fail_record("житель: %s" % appearance_error)
		normalized["appearance"] = _normalized_appearance(source["appearance"])
	if source.has("life"):
		if source["life"] == null:
			return _fail_record("житель: life должен быть объектом")
		var life_result: Dictionary = _life_model.validate(source["life"], resident_id)
		if not bool(life_result["ok"]):
			return _fail_record("житель: некорректные данные личности: %s" % String(life_result["error"]))
		normalized["life"] = life_result["life"]
	if not authored_citizen.is_empty():
		normalized["authored_citizen"] = authored_citizen
	return {"ok": true, "error": "", "resident": normalized}

## Структурная проверка карты назначений `{citizen_id: location_id}`.
## `known_resident_ids` — множество id жителей из `residents`: назначение
## жителя, которого нет в сейве (в т.ч. при пустом списке жителей),
## отклоняется всегда.
func validate_assignments(raw: Variant, known_resident_ids: Dictionary = {}) -> Dictionary:
	if raw == null:
		return {"ok": true, "error": "", "assignments": {}}
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "civilian.assignments должен быть объектом", "assignments": {}}
	var source: Dictionary = raw
	if source.size() > MAX_ASSIGNMENTS:
		return {"ok": false, "error": "civilian.assignments: слишком много записей", "assignments": {}}
	var result := {}
	for raw_key in source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "civilian.assignments: ключ жителя должен быть строкой", "assignments": {}}
		var citizen_id := String(raw_key).strip_edges()
		if citizen_id.is_empty() or citizen_id.length() > MAX_ID_LENGTH or not _is_slug(citizen_id):
			return {"ok": false, "error": "civilian.assignments: некорректный id жителя", "assignments": {}}
		if result.has(citizen_id):
			return {"ok": false, "error": "civilian.assignments: дублирующийся id жителя после нормализации: %s" % citizen_id, "assignments": {}}
		if not known_resident_ids.has(citizen_id):
			return {"ok": false, "error": "civilian.assignments: назначение неизвестного жителя %s" % citizen_id, "assignments": {}}
		var value: Variant = source[raw_key]
		if typeof(value) != TYPE_STRING:
			return {"ok": false, "error": "civilian.assignments.%s должен быть строкой" % citizen_id, "assignments": {}}
		var location_id := String(value).strip_edges()
		if location_id.is_empty() or location_id.length() > MAX_ID_LENGTH or not _is_slug(location_id):
			return {"ok": false, "error": "civilian.assignments.%s: некорректный id точки хаба" % citizen_id, "assignments": {}}
		result[citizen_id] = location_id
	return {"ok": true, "error": "", "assignments": result}

## Действующие назначения с учётом лимитов рабочих мест: в порядке жителей
## остаются только назначения на существующую рабочую точку профессии, и на
## каждую точку — не более `work_slots` жителей. Инвариант соблюдается даже
## для отредактированного сейва (переполнение слотов не даёт выработки/скидки).
func enforce_slot_limits(residents: Array, assignments: Dictionary, professions_index: Dictionary, locations_index: Dictionary) -> Dictionary:
	var result := {}
	if locations_index.is_empty():
		return result
	for raw_resident in residents:
		if typeof(raw_resident) != TYPE_DICTIONARY:
			continue
		var resident: Dictionary = raw_resident
		var citizen_id := String(resident.get("id", "")).strip_edges()
		var location_id := assigned_location(assignments, citizen_id)
		if citizen_id.is_empty() or location_id.is_empty():
			continue
		if not locations_index.has(location_id):
			continue
		var location: Dictionary = locations_index[location_id]
		var work_slots := maxi(0, int(location.get("work_slots", 0)))
		if work_slots <= 0:
			continue
		var profession_id := String(resident.get("profession_id", "")).strip_edges()
		if not professions_index.has(profession_id):
			continue
		var profession: Dictionary = professions_index[profession_id]
		if String(profession.get("hub_location", "")).strip_edges() != location_id:
			continue
		if assigned_count_at(result, location_id) >= work_slots:
			continue
		result[citizen_id] = location_id
	return result

## Проверка соответствия жителя контенту профессий: профессия существует,
## редкость совпадает, предрасположенность к ремеслу указывает на эту же
## профессию.
func validate_with_content(resident: Dictionary, professions_index: Dictionary) -> Dictionary:
	var profession_id := String(resident.get("profession_id", "")).strip_edges()
	if profession_id.is_empty():
		# Этап N3a: «без профессии» допустим только для авторского не-бойца.
		if not String(resident.get("authored_citizen", "")).strip_edges().is_empty():
			return {"ok": true, "error": ""}
		return {"ok": false, "error": "неизвестная профессия жителя: %s" % profession_id}
	if not professions_index.has(profession_id):
		return {"ok": false, "error": "неизвестная профессия жителя: %s" % profession_id}
	var profession: Dictionary = professions_index[profession_id]
	var profession_rarity := String(profession.get("rarity", "")).strip_edges()
	if String(resident.get("rarity", "")).strip_edges() != profession_rarity:
		return {"ok": false, "error": "редкость жителя не совпадает с редкостью профессии %s" % profession_id}
	var talent: Variant = resident.get("talent", null)
	if typeof(talent) == TYPE_DICTIONARY and String((talent as Dictionary).get("type", "")) == "craft":
		var craft_id := String((talent as Dictionary).get("craft_id", "")).strip_edges()
		if craft_id != profession_id:
			return {"ok": false, "error": "предрасположенность к ремеслу не совпадает с профессией %s" % profession_id}
	return {"ok": true, "error": ""}

func _validate_talent(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "житель: talent должен быть объектом", "talent": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if not TALENT_FIELDS.has(String(key)):
			return {"ok": false, "error": "житель: talent: неизвестное поле %s" % String(key), "talent": {}}
	if typeof(source.get("type", null)) != TYPE_STRING or not TALENT_TYPES.has(String(source["type"]).strip_edges()):
		return {"ok": false, "error": "житель: talent.type должен быть class или craft", "talent": {}}
	var talent_type := String(source["type"]).strip_edges()
	var label := ""
	if source.has("label"):
		if typeof(source["label"]) != TYPE_STRING or String(source["label"]).strip_edges().is_empty():
			return {"ok": false, "error": "житель: talent.label должен быть непустой строкой", "talent": {}}
		label = String(source["label"]).strip_edges()
	else:
		return {"ok": false, "error": "житель: talent требует поле label", "talent": {}}
	if talent_type == "class":
		if typeof(source.get("class_id", null)) != TYPE_STRING:
			return {"ok": false, "error": "житель: talent.class_id должен быть строкой", "talent": {}}
		var class_id := String(source["class_id"]).strip_edges()
		if class_id.is_empty() or class_id.length() > MAX_ID_LENGTH or not _is_slug(class_id):
			return {"ok": false, "error": "житель: talent.class_id должен быть непустым slug [a-z0-9_]", "talent": {}}
		if source.has("craft_id") and source["craft_id"] != null:
			return {"ok": false, "error": "житель: talent к классу не может задавать craft_id", "talent": {}}
		return {"ok": true, "error": "", "talent": {"type": "class", "class_id": class_id, "label": label}}
	if typeof(source.get("craft_id", null)) != TYPE_STRING:
		return {"ok": false, "error": "житель: talent.craft_id должен быть строкой", "talent": {}}
	var craft_id := String(source["craft_id"]).strip_edges()
	if craft_id.is_empty() or craft_id.length() > MAX_ID_LENGTH or not _is_slug(craft_id):
		return {"ok": false, "error": "житель: talent.craft_id должен быть непустым slug [a-z0-9_]", "talent": {}}
	if source.has("class_id") and source["class_id"] != null:
		return {"ok": false, "error": "житель: ремесленный талант не может задавать class_id", "talent": {}}
	return {"ok": true, "error": "", "talent": {"type": "craft", "craft_id": craft_id, "label": label}}

func _validate_appearance(raw: Variant) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return "appearance должен быть объектом"
	var appearance: Dictionary = raw
	for key in appearance.keys():
		if not ["hair", "eyes", "build", "feature", "height_cm"].has(String(key)):
			return "appearance: неизвестное поле %s" % String(key)
	for field in ["hair", "eyes", "build", "feature"]:
		if typeof(appearance.get(field, null)) != TYPE_STRING or String(appearance[field]).strip_edges().is_empty():
			return "appearance.%s должен быть непустой строкой" % field
	if not _is_integral(appearance.get("height_cm", null)):
		return "appearance.height_cm должен быть целым числом"
	var height := int(appearance["height_cm"])
	if height < 50 or height > 250:
		return "appearance.height_cm должен быть в диапазоне 50..250"
	return ""

func _normalized_appearance(raw: Variant) -> Dictionary:
	var source: Dictionary = raw
	return {
		"hair": String(source["hair"]).strip_edges(),
		"eyes": String(source["eyes"]).strip_edges(),
		"build": String(source["build"]).strip_edges(),
		"height_cm": int(source["height_cm"]),
		"feature": String(source["feature"]).strip_edges()
	}

# --- Дубликаты, назначения, слоты --------------------------------------------

## Ключ дубликата: профессия + предрасположенность (тип и цель таланта).
func duplicate_key(profession_id: String, talent: Variant) -> String:
	var talent_type := ""
	var talent_target := ""
	if typeof(talent) == TYPE_DICTIONARY:
		var source: Dictionary = talent
		talent_type = String(source.get("type", "")).strip_edges()
		if talent_type == "class":
			talent_target = String(source.get("class_id", "")).strip_edges()
		elif talent_type == "craft":
			talent_target = String(source.get("craft_id", "")).strip_edges()
	if talent_type.is_empty() or talent_target.is_empty():
		return ""
	return "%s|%s|%s" % [profession_id.strip_edges(), talent_type, talent_target]

## Индекс жителя с той же профессией и предрасположенностью (или -1).
func find_duplicate_index(residents: Array, profession_id: String, talent: Variant) -> int:
	var key := duplicate_key(profession_id, talent)
	if key.is_empty():
		return -1
	for index in range(residents.size()):
		var entry: Variant = residents[index]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var resident: Dictionary = entry
		var other_key := duplicate_key(String(resident.get("profession_id", "")), resident.get("talent", null))
		if other_key == key:
			return index
	return -1

func assigned_location(assignments: Dictionary, citizen_id: String) -> String:
	var normalized_id := citizen_id.strip_edges()
	if normalized_id.is_empty():
		return ""
	return String(assignments.get(normalized_id, "")).strip_edges()

func assigned_count_at(assignments: Dictionary, location_id: String) -> int:
	var normalized_location := location_id.strip_edges()
	if normalized_location.is_empty():
		return 0
	var count := 0
	for key in assignments.keys():
		if String(assignments[key]).strip_edges() == normalized_location:
			count += 1
	return count

## Проверка назначения жителя на точку: `{ok, reason, location_id}`.
## Причины отказа: `already_assigned`, `location_not_found`,
## `not_profession_workplace`, `not_workplace`, `no_free_slot`.
func check_assignment(resident: Dictionary, assignments: Dictionary, profession: Dictionary, locations_index: Dictionary) -> Dictionary:
	var citizen_id := String(resident.get("id", "")).strip_edges()
	var current := assigned_location(assignments, citizen_id)
	var profession_location := String(profession.get("hub_location", "")).strip_edges()
	if not current.is_empty():
		return {"ok": false, "reason": "already_assigned", "location_id": current}
	if profession_location.is_empty() or not locations_index.has(profession_location):
		return {"ok": false, "reason": "location_not_found", "location_id": profession_location}
	var location: Dictionary = locations_index[profession_location]
	var slots := maxi(0, int(location.get("work_slots", 0)))
	if slots <= 0:
		return {"ok": false, "reason": "not_workplace", "location_id": profession_location}
	if assigned_count_at(assignments, profession_location) >= slots:
		return {"ok": false, "reason": "no_free_slot", "location_id": profession_location}
	return {"ok": true, "reason": "", "location_id": profession_location}

## Вклад в обучение: суммарная скидка работающих жителей (в процентах, не выше
## `cap_percent`). Учитываются только жители, назначенные на свою рабочую
## точку профессии (и не сверх `work_slots`, если передан `locations_index`);
## мастер профессии даёт `training_discount_percent.master`.
func training_discount_percent(residents: Array, assignments: Dictionary, professions_index: Dictionary, cap_percent: int, locations_index: Dictionary = {}) -> int:
	var effective_assignments := assignments
	if not locations_index.is_empty():
		effective_assignments = enforce_slot_limits(residents, assignments, professions_index, locations_index)
	var total := 0
	for raw_resident in residents:
		if typeof(raw_resident) != TYPE_DICTIONARY:
			continue
		var resident: Dictionary = raw_resident
		var citizen_id := String(resident.get("id", "")).strip_edges()
		var assignment := assigned_location(effective_assignments, citizen_id)
		if assignment.is_empty():
			continue
		var profession_id := String(resident.get("profession_id", "")).strip_edges()
		if not professions_index.has(profession_id):
			continue
		var profession: Dictionary = professions_index[profession_id]
		if String(profession.get("hub_location", "")).strip_edges() != assignment:
			continue
		var discount: Variant = profession.get("training_discount_percent", {})
		if typeof(discount) != TYPE_DICTIONARY:
			continue
		var pair: Dictionary = discount
		var is_master := String(resident.get("mastery_level", "apprentice")) == "master"
		var key := "master" if is_master else "apprentice"
		total += maxi(0, int(pair.get(key, 0)))
	return clampi(total, 0, maxi(0, cap_percent))

## Стоимость обучения/повышения со скидкой: `base * (100 - percent) / 100`
## (не меньше 1 при положительной базе; 0 при нулевой базе).
func discounted_cost(base_cost: int, discount_percent: int) -> int:
	if base_cost <= 0:
		return 0
	var percent := clampi(discount_percent, 0, 100)
	var cost := base_cost - (base_cost * percent) / 100
	return maxi(1, cost)

# --- Дневная выработка --------------------------------------------------------

## План дневной выработки работающих жителей (детерминированный, в порядке
## жителей). Каждый работающий житель даёт эффект `output.type` в размере
## `apprentice`/`master` + `rarity_output_bonus[rarity]`, прирост мастерства
## `mastery_day_gain` (до `mastery_max`) и реплику (по стабильному хешу дня).
## Возвращает список записей `{citizen_id, name, profession_id, profession_name,
## location_id, mastery_level, rarity, output_type, output_label, amount,
## mastery_before, mastery_after, quote}`.
func production_plan(
	residents: Array,
	assignments: Dictionary,
	professions_index: Dictionary,
	locations_index: Dictionary,
	progression: Dictionary,
	day: int
) -> Array:
	var plan: Array = []
	var mastery_max := maxi(1, int(progression.get("mastery_max", 100)))
	var day_gain := maxi(0, int(progression.get("mastery_day_gain", 0)))
	var rarity_bonus: Variant = progression.get("rarity_output_bonus", {})
	var bonus_map: Dictionary = rarity_bonus if typeof(rarity_bonus) == TYPE_DICTIONARY else {}
	var working_at_location := {}
	for raw_resident in residents:
		if typeof(raw_resident) != TYPE_DICTIONARY:
			continue
		var resident: Dictionary = raw_resident
		var citizen_id := String(resident.get("id", "")).strip_edges()
		var assignment := assigned_location(assignments, citizen_id)
		if assignment.is_empty():
			continue
		var profession_id := String(resident.get("profession_id", "")).strip_edges()
		if not professions_index.has(profession_id):
			continue
		var profession: Dictionary = professions_index[profession_id]
		if String(profession.get("hub_location", "")).strip_edges() != assignment:
			continue
		if not locations_index.has(assignment):
			continue
		var location: Dictionary = locations_index[assignment]
		var work_slots := maxi(0, int(location.get("work_slots", 0)))
		if work_slots <= 0:
			continue
		if int(working_at_location.get(assignment, 0)) >= work_slots:
			continue
		working_at_location[assignment] = int(working_at_location.get(assignment, 0)) + 1
		var is_master := String(resident.get("mastery_level", "apprentice")) == "master"
		var mastery_level := "master" if is_master else "apprentice"
		var output: Variant = profession.get("output", {})
		var output_map: Dictionary = output if typeof(output) == TYPE_DICTIONARY else {}
		var output_type := String(output_map.get("type", "")).strip_edges()
		if output_type.is_empty():
			continue
		var base_amount := 0
		if is_master:
			base_amount = maxi(0, int(output_map.get("master", 0)))
		else:
			base_amount = maxi(0, int(output_map.get("apprentice", 0)))
		var rarity := String(resident.get("rarity", "")).strip_edges()
		var amount := base_amount + maxi(0, int(bonus_map.get(rarity, 0)))
		var mastery_before := clampi(int(resident.get("mastery", 0)), 0, mastery_max)
		var mastery_after := clampi(mastery_before + day_gain, 0, mastery_max)
		plan.append({
			"citizen_id": citizen_id,
			"name": String(resident.get("name", "")),
			"profession_id": profession_id,
			"profession_name": String(profession.get("name", "")),
			"location_id": assignment,
			"location_name": String(location.get("name", "")),
			"mastery_level": mastery_level,
			"rarity": rarity,
			"output_type": output_type,
			"output_label": String(output_map.get("label", "")),
			"amount": amount,
			"mastery_before": mastery_before,
			"mastery_after": mastery_after,
			"quote": quote_for_resident(resident, profession, day)
		})
	return plan

## Короткая оригинальная реплика жителя на день: детерминированный выбор из
## `profession.quotes` по стабильному FNV-1a хешу `id жителя|день`.
func quote_for_resident(resident: Dictionary, profession: Dictionary, day: int) -> String:
	var raw_quotes: Variant = profession.get("quotes", [])
	if typeof(raw_quotes) != TYPE_ARRAY or (raw_quotes as Array).is_empty():
		return ""
	var quotes: Array = raw_quotes
	var seed_text := "%s|%d" % [String(resident.get("id", "")), day]
	var index := stable_hash(seed_text) % quotes.size()
	return String(quotes[index])

## FNV-1a (32 бита) по UTF-16 кодовым единицам строки.
func stable_hash(text: String) -> int:
	var h := 2166136261
	for i in range(text.length()):
		h = h ^ text.unicode_at(i)
		h = (h * 16777619) & 0xFFFFFFFF
	return h & 0xFFFFFFFF

func _is_slug(text: String) -> bool:
	if text.is_empty():
		return false
	for i in range(text.length()):
		var code := text.unicode_at(i)
		var is_digit := code >= 48 and code <= 57
		var is_lower := code >= 97 and code <= 122
		if not (is_digit or is_lower or code == 95):
			return false
	return true

func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return int(value) >= -2147483648 and int(value) <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _fail_record(message: String) -> Dictionary:
	return {"ok": false, "error": message, "resident": {}}
