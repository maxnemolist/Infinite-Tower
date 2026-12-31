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
