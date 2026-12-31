extends RefCounted

## Доменный сервис заданий гильдии (система миссий, первый вертикальный срез).
## Детерминированная обработка прогресса по событиям (`battle_victory`,
## `guild_day`) и выдача наград (золото). Не зависит от UI, файлов, сохранений
## и RNG; контент заданий и состояние передаются словарями, вход не мутируется.
## Состояние: `{"progress": {mission_id: int}, "claimed": {mission_id: true}}`.

const OBJECTIVE_TYPES := ["win_battles", "reach_floor", "guild_days", "explore_successes", "summon_heroes", "party_size"]

func default_state() -> Dictionary:
	return {"progress": {}, "claimed": {}}

# Мягкая нормализация состояния (для загрузки из сохранений и защиты от
# неполных/повреждённых данных): некорректные записи отбрасываются,
# целочисленные float приводятся к int, ключи нормализуются trim; коллизии
# ключей после trim (несколько валидных записей с одним id) отбрасываются
# детерминированно независимо от порядка ключей.
func normalize_state(raw: Variant) -> Dictionary:
	var state := default_state()
	if typeof(raw) != TYPE_DICTIONARY:
		return state
	var source: Dictionary = raw
	var raw_progress: Variant = source.get("progress", null)
	if typeof(raw_progress) == TYPE_DICTIONARY:
		var progress := {}
		var duplicate_progress := {}
		for key in (raw_progress as Dictionary).keys():
			if typeof(key) != TYPE_STRING:
				continue
			var mission_id := String(key).strip_edges()
			if mission_id.is_empty():
				continue
			var value: Variant = (raw_progress as Dictionary)[key]
			if not _is_nonneg_int32(value):
				continue
			if progress.has(mission_id) or duplicate_progress.has(mission_id):
				progress.erase(mission_id)
				duplicate_progress[mission_id] = true
				continue
			progress[mission_id] = int(value)
		state["progress"] = progress
	var raw_claimed: Variant = source.get("claimed", null)
	if typeof(raw_claimed) == TYPE_DICTIONARY:
		var claimed := {}
		var duplicate_claimed := {}
		for key in (raw_claimed as Dictionary).keys():
			if typeof(key) != TYPE_STRING:
				continue
			var mission_id := String(key).strip_edges()
			if mission_id.is_empty():
				continue
			var value: Variant = (raw_claimed as Dictionary)[key]
			if typeof(value) != TYPE_BOOL or not bool(value):
				continue
			if claimed.has(mission_id) or duplicate_claimed.has(mission_id):
				claimed.erase(mission_id)
				duplicate_claimed[mission_id] = true
				continue
			claimed[mission_id] = true
		state["claimed"] = claimed
	return state

# Применяет событие к прогрессу заданий. Поддерживаемые события:
# - `{"type": "battle_victory", "floor": int >= 1}` — победа в бою; этаж `floor` —
#   достигнутый этаж (новый номер этажа после победы): `win_battles` +1,
#   `reach_floor` — максимум из текущего прогресса и `floor`;
# - `{"type": "guild_day", "days": int >= 1, "explore_successes": int >= 0}` —
#   прожитые дни гильдии: `guild_days` +days, `explore_successes` +число
#   успешных проверок разведки.
# - `{"type": "summon_result", "count": int >= 1}` — успешный призыв героев:
#   `summon_heroes` +count (число призывов);
# - `{"type": "roster_update", "party_size": int >= 1, "reserve_size": int >= 0}` —
#   изменение состава отряда: `party_size` — максимум из прогресса и размера
#   отряда (`reserve_size` необязателен, проверяется тип).
# Прогресс не уменьшается, ограничен `required`, уже полученные награды
# (`claimed`) не дают прогресса повторно. Возвращает
# `{ok, reason, event_type, changed, state, progressed[], completed[]}`;
# `progressed[]` — все изменившиеся задания (`mission_id`, `title`,
# `progress_before`, `progress`, `required`, `completed` — завершено этим
# событием, `reward_gold`), `completed[]` — только новые завершения.
# Некорректное событие → `ok=false`, `reason="invalid_event"`, состояние не
# меняется. Входные `missions`/`state`/`event` не мутируются.
func apply_event(missions: Array, state: Variant, event: Variant) -> Dictionary:
	var state_copy := normalize_state(state)
	var base := {
		"ok": false,
		"reason": "",
		"event_type": "",
		"changed": false,
		"state": state_copy,
		"progressed": [],
		"completed": []
	}
	if typeof(event) != TYPE_DICTIONARY:
		base["reason"] = "invalid_event"
		return base
	var event_source: Dictionary = event
	var event_type := _trimmed_string(event_source.get("type", ""))
	base["event_type"] = event_type
	var victory_floor := 0
	var guild_days := 0
	var explore_successes := 0
	var summon_count := 0
	var party_size := 0
	match event_type:
		"battle_victory":
			var floor_value: Variant = event_source.get("floor", null)
			if not _is_positive_int32(floor_value):
				base["reason"] = "invalid_event"
				return base
			victory_floor = int(floor_value)
		"guild_day":
			var days_value: Variant = event_source.get("days", null)
			if not _is_positive_int32(days_value):
				base["reason"] = "invalid_event"
				return base
			guild_days = int(days_value)
			if event_source.has("explore_successes"):
				var successes_value: Variant = event_source.get("explore_successes", null)
				if not _is_nonneg_int32(successes_value):
					base["reason"] = "invalid_event"
					return base
				explore_successes = int(successes_value)
		"summon_result":
			var count_value: Variant = event_source.get("count", null)
			if not _is_positive_int32(count_value):
				base["reason"] = "invalid_event"
				return base
			summon_count = int(count_value)
		"roster_update":
			var party_value: Variant = event_source.get("party_size", null)
			if not _is_positive_int32(party_value):
				base["reason"] = "invalid_event"
				return base
			party_size = int(party_value)
			if event_source.has("reserve_size"):
				var reserve_value: Variant = event_source.get("reserve_size", null)
				if not _is_nonneg_int32(reserve_value):
					base["reason"] = "invalid_event"
					return base
		_:
			base["reason"] = "invalid_event"
			return base
	var progress_map: Dictionary = state_copy["progress"]
	var claimed_map: Dictionary = state_copy["claimed"]
	var progressed: Array = []
	var completed: Array = []
	var seen_ids := {}
	for raw_mission in missions:
		var info := _mission_info(raw_mission)
		if not bool(info.get("valid", false)):
			continue
		var mission_id := String(info["mission_id"])
		if seen_ids.has(mission_id):
			continue
		seen_ids[mission_id] = true
		if claimed_map.has(mission_id):
			continue
		var required := int(info["required"])
		var old_progress := clampi(int(progress_map.get(mission_id, 0)), 0, required)
		var new_progress := old_progress
		match String(info["objective_type"]):
			"win_battles":
				if event_type == "battle_victory" and old_progress < required:
					new_progress = mini(required, old_progress + 1)
			"reach_floor":
				if victory_floor > old_progress:
					new_progress = mini(required, victory_floor)
			"guild_days":
				if old_progress < required:
					new_progress = mini(required, old_progress + guild_days)
			"explore_successes":
				if explore_successes > 0 and old_progress < required:
					new_progress = mini(required, old_progress + explore_successes)
			"summon_heroes":
				if event_type == "summon_result" and summon_count > 0 and old_progress < required:
					new_progress = mini(required, old_progress + summon_count)
			"party_size":
				if event_type == "roster_update" and party_size > old_progress:
					new_progress = mini(required, party_size)
		if new_progress <= old_progress:
			continue
		progress_map[mission_id] = new_progress
		var just_completed := old_progress < required and new_progress >= required
		var entry := {
			"mission_id": mission_id,
			"title": String(info["title"]),
			"progress_before": old_progress,
			"progress": new_progress,
			"required": required,
			"completed": just_completed,
			"reward_gold": int(info["reward_gold"])
		}
		progressed.append(entry)
		if just_completed:
			completed.append(entry.duplicate())
	state_copy["progress"] = progress_map
	base["changed"] = not progressed.is_empty()
	base["progressed"] = progressed
	base["completed"] = completed
	base["state"] = state_copy
	base["ok"] = true
	return base

# Список заданий для UI/тестов в порядке контента: `{mission_id, title,
# description, objective_type, required, progress, completed, claimed,
# claimable, reward_gold}`. Для полученных наград прогресс показывается равным
# `required`. Некорректные/дублирующиеся описания заданий пропускаются.
func list_missions(missions: Array, state: Variant) -> Array[Dictionary]:
	var state_copy := normalize_state(state)
	var progress_map: Dictionary = state_copy["progress"]
	var claimed_map: Dictionary = state_copy["claimed"]
	var result: Array[Dictionary] = []
	var seen_ids := {}
	for raw_mission in missions:
		var info := _mission_info(raw_mission)
		if not bool(info.get("valid", false)):
			continue
		var mission_id := String(info["mission_id"])
		if seen_ids.has(mission_id):
			continue
		seen_ids[mission_id] = true
		var required := int(info["required"])
		var claimed := claimed_map.has(mission_id)
		var progress := required if claimed else clampi(int(progress_map.get(mission_id, 0)), 0, required)
		var completed := claimed or progress >= required
		result.append({
			"mission_id": mission_id,
			"title": String(info["title"]),
			"description": String(info["description"]),
			"objective_type": String(info["objective_type"]),
			"required": required,
			"progress": progress,
			"completed": completed,
			"claimed": claimed,
			"claimable": completed and not claimed,
			"reward_gold": int(info["reward_gold"])
		})
	return result

# Проверка и выдача награды за одно задание (без изменения золота — его
# начисляет application-слой). Возвращает `{ok, reason, mission_id, title,
# reward_gold, state}`; причины отказа: `mission_not_found`, `not_completed`,
# `already_claimed`. Входное состояние не мутируется.
func claim_mission(missions: Array, state: Variant, mission_id: String) -> Dictionary:
	var state_copy := normalize_state(state)
	var normalized_id := mission_id.strip_edges()
	var result := {
		"ok": false,
		"reason": "",
		"mission_id": normalized_id,
		"title": "",
		"reward_gold": 0,
		"state": state_copy
	}
	if normalized_id.is_empty():
		result["reason"] = "mission_not_found"
		return result
	var found: Dictionary = {}
	for raw_mission in missions:
		var info := _mission_info(raw_mission)
		if bool(info.get("valid", false)) and String(info["mission_id"]) == normalized_id:
			found = info
			break
	if found.is_empty():
		result["reason"] = "mission_not_found"
		return result
	var required := int(found["required"])
	result["title"] = String(found["title"])
	result["reward_gold"] = int(found["reward_gold"])
	var claimed_map: Dictionary = state_copy["claimed"]
	if claimed_map.has(normalized_id):
		result["reason"] = "already_claimed"
		return result
	var progress_map: Dictionary = state_copy["progress"]
	var progress := clampi(int(progress_map.get(normalized_id, 0)), 0, required)
	if progress < required:
		result["reason"] = "not_completed"
		return result
	claimed_map[normalized_id] = true
	result["state"] = state_copy
	result["ok"] = true
	return result

# Проверка и выдача наград за все завершённые задания без полученной награды
# (в порядке контента). Возвращает `{ok, reason, missions, count, total_gold,
# state}`; `missions[]` — `{mission_id, title, reward_gold}`; если готовых
# наград нет — `ok=false`, `reason="nothing_to_claim"`. Вход не мутируется.
func claim_completed(missions: Array, state: Variant) -> Dictionary:
	var state_copy := normalize_state(state)
	var progress_map: Dictionary = state_copy["progress"]
	var claimed_map: Dictionary = state_copy["claimed"]
	var entries: Array = []
	var total_gold := 0
	var seen_ids := {}
	for raw_mission in missions:
		var info := _mission_info(raw_mission)
		if not bool(info.get("valid", false)):
			continue
		var mission_id := String(info["mission_id"])
		if seen_ids.has(mission_id):
			continue
		seen_ids[mission_id] = true
		if claimed_map.has(mission_id):
			continue
		var required := int(info["required"])
		var progress := clampi(int(progress_map.get(mission_id, 0)), 0, required)
		if progress < required:
			continue
		claimed_map[mission_id] = true
		var reward_gold := int(info["reward_gold"])
		total_gold += reward_gold
		entries.append({
			"mission_id": mission_id,
			"title": String(info["title"]),
			"reward_gold": reward_gold
		})
	if entries.is_empty():
		return {
			"ok": false,
			"reason": "nothing_to_claim",
			"missions": [],
			"count": 0,
			"total_gold": 0,
			"state": state_copy
		}
	state_copy["claimed"] = claimed_map
	return {
		"ok": true,
		"reason": "",
		"missions": entries,
		"count": entries.size(),
		"total_gold": total_gold,
		"state": state_copy
	}

# Внутренняя валидация описания задания (защита от некорректных данных в
# домене независимо от загрузчика).
func _mission_info(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"valid": false}
	var source: Dictionary = raw
	var mission_id := _trimmed_string(source.get("id", ""))
	if mission_id.is_empty():
		return {"valid": false}
	var raw_objective: Variant = source.get("objective", null)
	if typeof(raw_objective) != TYPE_DICTIONARY:
		return {"valid": false}
	var objective: Dictionary = raw_objective
	var objective_type := _trimmed_string(objective.get("type", ""))
	if not OBJECTIVE_TYPES.has(objective_type):
		return {"valid": false}
	var required_value: Variant = objective.get("required", null)
	if not _is_positive_int32(required_value):
		return {"valid": false}
	var raw_rewards: Variant = source.get("rewards", null)
	if typeof(raw_rewards) != TYPE_DICTIONARY:
		return {"valid": false}
	var gold_value: Variant = (raw_rewards as Dictionary).get("gold", null)
	if not _is_nonneg_int32(gold_value):
		return {"valid": false}
	var title_value: Variant = source.get("title", null)
	if typeof(title_value) != TYPE_STRING or String(title_value).strip_edges().is_empty():
		return {"valid": false}
	var description_value: Variant = source.get("description", null)
	if typeof(description_value) != TYPE_STRING or String(description_value).strip_edges().is_empty():
		return {"valid": false}
	var title := String(title_value).strip_edges()
	var description := String(description_value).strip_edges()
	return {
		"valid": true,
		"mission_id": mission_id,
		"title": title,
		"description": description,
		"objective_type": objective_type,
		"required": int(required_value),
		"reward_gold": int(gold_value)
	}

func _trimmed_string(value: Variant) -> String:
	if typeof(value) != TYPE_STRING:
		return ""
	return String(value).strip_edges()

func _is_nonneg_int32(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return int(value) >= 0 and int(value) <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= 0.0 and number <= 2147483647.0
	return false

func _is_positive_int32(value: Variant) -> bool:
	return _is_nonneg_int32(value) and int(value) > 0
