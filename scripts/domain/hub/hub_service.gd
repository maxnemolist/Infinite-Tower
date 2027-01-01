extends RefCounted

## Доменный сервис хаба-лобби (2D-локация гильдии у подножия Башни).
## Детерминированная логика без UI, файлов, сохранений, RNG и системных часов:
## - распределение героев по жилым точкам хаба (`heroes_reside`) по
##   стабильному хешу id героя (объяснимо и воспроизводимо);
## - учёт посещённых точек (`visited: {location_id: true}`) и последней
##   выбранной точки (`last_location`) с мягкой нормализацией состояния.
## Входные словари/массивы не мутируются.

const MAX_VISITED_KEYS := 64
const MAX_ID_LENGTH := 64
const STATE_KEYS := ["visited", "last_location"]
# Расписание жителей хаба (этап 41, живое лобби): фазы дня и виды занятий.
const PHASE_DAY := "day"
const PHASE_EVENING := "evening"
const ACTIVITY_WORK := "works"
const ACTIVITY_REST := "rest"
const ACTIVITY_WALK := "walk"
const ACTIVITY_STAY := "stay"
# Обыватель на своей точке, но без назначения на смену (выработки не даёт).
const ACTIVITY_WAIT := "wait"
const TAVERN_LOCATION_ID := "hub_tavern"
const SQUARE_LOCATION_ID := "hub_summon_circle"
const MAX_SCHEDULE_ACTORS := 40

func default_state() -> Dictionary:
	return {"visited": {}, "last_location": ""}

## Мягкая нормализация состояния (загрузка из сохранений, защита от
## повреждённых данных): visited — объект непустых slug-id → true (не более
## MAX_VISITED_KEYS, коллизии после trim отбрасываются детерминированно),
## last_location — строка (trim, не длиннее MAX_ID_LENGTH), иначе "".
func normalize_state(raw: Variant) -> Dictionary:
	var state := default_state()
	if typeof(raw) != TYPE_DICTIONARY:
		return state
	var source: Dictionary = raw
	var raw_visited: Variant = source.get("visited", null)
	if typeof(raw_visited) == TYPE_DICTIONARY:
		var visited := {}
		var duplicate_visited := {}
		for key in (raw_visited as Dictionary).keys():
			if typeof(key) != TYPE_STRING:
				continue
			var location_id := String(key).strip_edges()
			if location_id.is_empty() or location_id.length() > MAX_ID_LENGTH:
				continue
			var value: Variant = (raw_visited as Dictionary)[key]
			if typeof(value) != TYPE_BOOL or not bool(value):
				continue
			if visited.has(location_id) or duplicate_visited.has(location_id):
				visited.erase(location_id)
				duplicate_visited[location_id] = true
				continue
			if visited.size() >= MAX_VISITED_KEYS:
				continue
			visited[location_id] = true
		state["visited"] = visited
	var raw_last: Variant = source.get("last_location", "")
	if typeof(raw_last) == TYPE_STRING:
		var last_location := String(raw_last).strip_edges()
		if last_location.length() <= MAX_ID_LENGTH:
			state["last_location"] = last_location
	return state

## Отмечает точку хаба посещённой. Возвращает
## `{ok, reason, location_id, first_visit, changed, state}`; при отказе
## (`location_not_found`, `visited_limit`) состояние не меняется.
func mark_visited(state: Variant, location_id: String, locations: Array) -> Dictionary:
	var state_copy := normalize_state(state)
	var normalized_id := location_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"location_id": normalized_id,
		"first_visit": false,
		"changed": false,
		"state": state_copy
	}
	if normalized_id.is_empty() or normalized_id.length() > MAX_ID_LENGTH:
		result["reason"] = "location_not_found"
		return result
	if _location_by_id(locations, normalized_id).is_empty():
		result["reason"] = "location_not_found"
		return result
	var visited: Dictionary = state_copy["visited"]
	var first_visit := not visited.has(normalized_id)
	if first_visit and visited.size() >= MAX_VISITED_KEYS:
		result["reason"] = "visited_limit"
		return result
	if first_visit:
		visited[normalized_id] = true
	var previous_last := String(state_copy.get("last_location", ""))
	state_copy["last_location"] = normalized_id
	result["ok"] = true
	result["first_visit"] = first_visit
	result["changed"] = first_visit or previous_last != normalized_id
	return result

## Сводка по точкам хаба: `{total, interactive, visited, residence}`.
func summary(state: Variant, locations: Array) -> Dictionary:
	var normalized_state := normalize_state(state)
	var visited_map: Dictionary = normalized_state["visited"]
	var total := 0
	var interactive := 0
	var residence := 0
	var visited_count := 0
	var seen_ids := {}
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location: Dictionary = raw_location
		var location_id := _trimmed_string(location.get("id", ""))
		if location_id.is_empty() or seen_ids.has(location_id):
			continue
		seen_ids[location_id] = true
		total += 1
		var action := _trimmed_string(location.get("action", ""))
		if not action.is_empty() and action != "none":
			interactive += 1
		if bool(location.get("heroes_reside", false)):
			residence += 1
		if visited_map.has(location_id):
			visited_count += 1
	return {
		"total": total,
		"interactive": interactive,
		"visited": visited_count,
		"residence": residence
	}

## Жилая точка героя: детерминированный выбор среди точек с `heroes_reside`
## (в порядке контента) по стабильному FNV-1a хешу id героя. Пустой id или
## отсутствие жилых точек → "".
func hero_home_location(hero_id: String, locations: Array) -> String:
	var normalized_id := hero_id.strip_edges()
	if normalized_id.is_empty():
		return ""
	var homes := residence_location_ids(locations)
	if homes.is_empty():
		return ""
	var index := stable_hash(normalized_id) % homes.size()
	return homes[index]

## Список id жилых точек в порядке контента (без дублей).
func residence_location_ids(locations: Array) -> Array[String]:
	var homes: Array[String] = []
	var seen_ids := {}
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location: Dictionary = raw_location
		if not bool(location.get("heroes_reside", false)):
			continue
		var location_id := _trimmed_string(location.get("id", ""))
		if location_id.is_empty() or seen_ids.has(location_id):
			continue
		seen_ids[location_id] = true
		homes.append(location_id)
	return homes

## Распределение героев по жилым точкам: `{location_id: [{id, name, class,
## rarity}]}`. В результат входят все жилые точки (возможно с пустыми
## списками). Герои без id, а также дубликаты id (после trim) пропускаются;
## порядок героев внутри точки сохраняет порядок входа.
func residents_by_location(heroes: Array, locations: Array) -> Dictionary:
	var result := {}
	var homes := residence_location_ids(locations)
	for home_id in homes:
		result[home_id] = []
	if homes.is_empty():
		return result
	var seen_hero_ids := {}
	for raw_hero in heroes:
		if typeof(raw_hero) != TYPE_DICTIONARY:
			continue
		var hero: Dictionary = raw_hero
		var hero_id := _trimmed_string(hero.get("id", ""))
		if hero_id.is_empty() or seen_hero_ids.has(hero_id):
			continue
		seen_hero_ids[hero_id] = true
		var hero_name := _trimmed_string(hero.get("name", ""))
		if hero_name.is_empty():
			hero_name = "Герой"
		var home_id := homes[stable_hash(hero_id) % homes.size()]
		(result[home_id] as Array).append({
			"id": hero_id,
			"name": hero_name,
			"class": _trimmed_string(hero.get("class", "")),
			"rarity": _trimmed_string(hero.get("rarity", ""))
		})
	return result

# --- Расписание жителей (этап 41, живое лобби) -------------------------------
# Детерминированные смены точек: день — работа у своих зданий, вечер — таверна,
# площадь или задержка на рабочем месте. Фаза выводится из номера дня гильдии
# (`guild_time`): чётные дни — день, нечётные — вечер; явная фаза может быть
# передана параметром (например, для предпросмотра). Без RNG движка и часов.

## Фаза дня по номеру дня гильдии: `day` (день) или `evening` (вечер).
func day_phase(guild_time: int) -> String:
	if guild_time > 0 and guild_time % 2 == 1:
		return PHASE_EVENING
	return PHASE_DAY

## Нормализует явную фазу (`day`/`evening`, регистр и пробелы не важны);
## неизвестное значение → "".
func normalize_phase(phase: Variant) -> String:
	if typeof(phase) != TYPE_STRING:
		return ""
	var text := String(phase).strip_edges().to_lower()
	if text == PHASE_DAY or text == PHASE_EVENING:
		return text
	return ""

## Расписание обывателя: `{location_id, activity, phase}`. Днём — рабочая точка
## профессии (`activity` = `works`), вечером детерминированно (по стабильному хешу
## id жителя): задержка на рабочем месте (`stay`), таверна (`rest`) или площадь
## (`walk`). Если рабочая точка недоступна (закрыта до открытия гильдии или
## отсутствует в списке), житель идёт в таверну/на площадь. Вход не мутируется.
func citizen_schedule(citizen_id: String, profession: Dictionary, locations: Array, guild_time: int, phase: String = "") -> Dictionary:
	var result := {"location_id": "", "activity": "", "phase": ""}
	var available := location_ids(locations)
	if available.is_empty():
		return result
	var resolved_phase := normalize_phase(phase)
	if resolved_phase.is_empty():
		resolved_phase = day_phase(guild_time)
	result["phase"] = resolved_phase
	var work_location := _location_id_if_available(profession.get("hub_location", ""), available)
	var tavern := TAVERN_LOCATION_ID if available.has(TAVERN_LOCATION_ID) else ""
	var square := SQUARE_LOCATION_ID if available.has(SQUARE_LOCATION_ID) else ""
	if resolved_phase == PHASE_DAY:
		if not work_location.is_empty():
			result["location_id"] = work_location
			result["activity"] = ACTIVITY_WORK
		elif not tavern.is_empty():
			result["location_id"] = tavern
			result["activity"] = ACTIVITY_REST
		elif not square.is_empty():
			result["location_id"] = square
			result["activity"] = ACTIVITY_WALK
		return result
	var evening_hash := stable_hash(citizen_id.strip_edges() + "|evening")
	if not work_location.is_empty() and evening_hash % 5 == 0:
		result["location_id"] = work_location
		result["activity"] = ACTIVITY_STAY
		return result
	if not tavern.is_empty() and evening_hash % 3 != 0:
		result["location_id"] = tavern
		result["activity"] = ACTIVITY_REST
		return result
	if not square.is_empty():
		result["location_id"] = square
		result["activity"] = ACTIVITY_WALK
		return result
	if not tavern.is_empty():
		result["location_id"] = tavern
		result["activity"] = ACTIVITY_REST
		return result
	if not work_location.is_empty():
		result["location_id"] = work_location
		result["activity"] = ACTIVITY_STAY
	return result

## Расписание героя: `{location_id, activity, phase}`. Днём герой у своего
## жилья (`rest`), вечером — в таверне (`rest`) или на площади (`walk`), если
## они доступны; иначе остаётся дома. Детерминировано от id героя и фазы.
func hero_schedule(hero_id: String, home_location: String, locations: Array, guild_time: int, phase: String = "") -> Dictionary:
	var result := {"location_id": "", "activity": "", "phase": ""}
	var available := location_ids(locations)
	if available.is_empty():
		return result
	var resolved_phase := normalize_phase(phase)
	if resolved_phase.is_empty():
		resolved_phase = day_phase(guild_time)
	result["phase"] = resolved_phase
	var home := _location_id_if_available(home_location, available)
	var tavern := TAVERN_LOCATION_ID if available.has(TAVERN_LOCATION_ID) else ""
	var square := SQUARE_LOCATION_ID if available.has(SQUARE_LOCATION_ID) else ""
	if resolved_phase == PHASE_EVENING:
		var evening_hash := stable_hash(hero_id.strip_edges() + "|evening")
		if not tavern.is_empty() and evening_hash % 4 != 0:
			result["location_id"] = tavern
			result["activity"] = ACTIVITY_REST
			return result
		if not square.is_empty():
			result["location_id"] = square
			result["activity"] = ACTIVITY_WALK
			return result
		if not tavern.is_empty():
			result["location_id"] = tavern
			result["activity"] = ACTIVITY_REST
			return result
	if not home.is_empty():
		result["location_id"] = home
		result["activity"] = ACTIVITY_REST
	return result

## Множество id точек `{id: true}` в порядке контента (без дублей).
func location_ids(locations: Array) -> Dictionary:
	var result := {}
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location_id := _trimmed_string((raw_location as Dictionary).get("id", ""))
		if location_id.is_empty() or result.has(location_id):
			continue
		result[location_id] = true
	return result

func _location_id_if_available(raw: Variant, available: Dictionary) -> String:
	var location_id := _trimmed_string(raw)
	if location_id.is_empty() or not available.has(location_id):
		return ""
	return location_id

## FNV-1a (32 бита) по UTF-16 кодовым единицам строки: не зависит от
## `String.hash()`, версии движка и глобального RNG.
func stable_hash(text: String) -> int:
	var h := 2166136261
	for i in range(text.length()):
		h = h ^ text.unicode_at(i)
		h = (h * 16777619) & 0xFFFFFFFF
	return h & 0xFFFFFFFF

func _location_by_id(locations: Array, location_id: String) -> Dictionary:
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location: Dictionary = raw_location
		if _trimmed_string(location.get("id", "")) == location_id:
			return location
	return {}

func _trimmed_string(value: Variant) -> String:
	if typeof(value) == TYPE_STRING:
		return String(value).strip_edges()
	return ""
