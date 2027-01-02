extends RefCounted
## FloorRunRules — чистая детерминированная доменная логика забегов этажа
## (этап N3b / V2.1; docs/FLOOR_RUNS.md).
##
## Разделяет ПОСТОЯННЫЙ мета-прогресс этажа (`floor_progress.floors[floor_id]`)
## и СОСТОЯНИЕ ТЕКУЩЕГО ЗАБЕГА (секция `exploration` + `run_floor_id/run_id`).
## Здесь только правила без I/O и без состояния:
##  - какие флаги этажа относятся к забегу (для сброса при новом заходе);
##  - критерии звёзд (0..3) и их детерминированный расчёт из состояния забега;
##  - текст звёзд для UI.
##
## Критерии звёзд зафиксированы (docs/FLOOR_RUNS.md §3):
##  1★ (cleared)     — этаж завершён: печать Хранителя / флаг `<floor_id>_completed`
##                     либо флаг награды завершения этажа (kind `floor_clear`);
##  2★ (all_chests)  — открыты ВСЕ сундуки этажа (объекты type=chest, 4/4 у floor_001);
##  3★ (secret_found)— найден секретный тайник: открыт секретный проход/сундук
##                     (флаг объекта с id, содержащим `secret`) или посещена
##                     комната kind=secret (`room_secret_vault`).
## Звёзды начисляются только за завершённый забег: 0★ без 1★; иначе
## 1 + (2★) + (3★) → 1..3. 2★ у floor_001 требует и тайника (4-й сундук в нём).

const STARS_MAX := 3
const GENERIC_FLOOR_FLAGS := ["floor_cleared"]

## Пустая запись меты этажа (дефолт для новых/старых сейвов).
static func empty_floor_entry() -> Dictionary:
	return {
		"first_clear": false,
		"clears": 0,
		"best_stars": 0,
		"runs": 0,
		"unique_items": {},
		"last_run": {},
		"last_finalized_run_id": 0
	}

## Нормализует запись меты этажа из сохранения/памяти (аддитивные дефолты).
static func normalize_floor_entry(raw: Variant) -> Dictionary:
	var result := empty_floor_entry()
	if typeof(raw) != TYPE_DICTIONARY:
		return result
	var source: Dictionary = raw
	result["first_clear"] = bool(source.get("first_clear", false))
	result["clears"] = maxi(0, int(source.get("clears", 0)))
	result["best_stars"] = clampi(int(source.get("best_stars", 0)), 0, STARS_MAX)
	result["runs"] = maxi(0, int(source.get("runs", 0)))
	result["last_finalized_run_id"] = maxi(0, int(source.get("last_finalized_run_id", 0)))
	var unique := {}
	var raw_unique: Variant = source.get("unique_items", {})
	if typeof(raw_unique) == TYPE_DICTIONARY:
		for key in (raw_unique as Dictionary).keys():
			if typeof((raw_unique as Dictionary)[key]) == TYPE_BOOL and bool((raw_unique as Dictionary)[key]):
				var item_id := String(key).strip_edges()
				if not item_id.is_empty():
					unique[item_id] = true
	result["unique_items"] = unique
	var last_run := {}
	var raw_last: Variant = source.get("last_run", {})
	if typeof(raw_last) == TYPE_DICTIONARY:
		var last_source: Dictionary = raw_last
		last_run = {
			"run_id": maxi(0, int(last_source.get("run_id", 0))),
			"stars": clampi(int(last_source.get("stars", 0)), 0, STARS_MAX),
			"cleared": bool(last_source.get("cleared", false)),
			"first_clear": bool(last_source.get("first_clear", false)),
			"result": String(last_source.get("result", ""))
		}
	result["last_run"] = last_run
	return result

## Текст звёзд для карты/итогов: «★★★ · 3★» / «☆☆☆ · 0★».
static func stars_text(stars: int) -> String:
	var filled := clampi(int(stars), 0, STARS_MAX)
	return "%s%s · %d★" % ["★".repeat(filled), "☆".repeat(STARS_MAX - filled), filled]

## Является ли этаж «этажом Башни» (забеги со сбросом/звёздами). Лагерь и
## туториальный этаж сюда не входят (туториал проходится один раз).
static func is_tower_floor(floor_id: String, model: Dictionary = {}) -> bool:
	var normalized := floor_id.strip_edges()
	if normalized.is_empty() or normalized == "camp_foothold" or normalized == "tutorial_floor":
		return false
	if model.is_empty():
		return false
	var kind := String(model.get("kind", "")).strip_edges()
	return kind == "tower_floor"

## Флаги награды (entries[].flag) для награды этажа.
static func reward_flag_entries(reward: Dictionary) -> Array:
	var flags: Array = []
	var entries: Variant = reward.get("entries", [])
	if typeof(entries) != TYPE_ARRAY:
		return flags
	for raw_entry in (entries as Array):
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		if entry.has("flag"):
			var flag := String(entry.get("flag", "")).strip_edges()
			if not flag.is_empty() and not flags.has(flag):
				flags.append(flag)
	return flags

## Флаги «этаж завершён»: `<floor_id>_completed` + флаги наград kind=floor_clear
## (например, `floor_001_cleared`).
static func clear_flags(floor_id: String, model: Dictionary) -> Array:
	var flags: Array = []
	var normalized := floor_id.strip_edges()
	if not normalized.is_empty():
		flags.append("%s_completed" % normalized)
	var rewards: Variant = model.get("rewards", {})
	if typeof(rewards) == TYPE_DICTIONARY:
		var ids: Array = (rewards as Dictionary).keys()
		ids.sort()
		for raw_id in ids:
			var reward: Variant = (rewards as Dictionary)[raw_id]
			if typeof(reward) != TYPE_DICTIONARY:
				continue
			if String((reward as Dictionary).get("reward_kind", "")) != "floor_clear":
				continue
			for flag in reward_flag_entries(reward as Dictionary):
				if not flags.has(String(flag)):
					flags.append(String(flag))
	return flags

## Сундуки этажа: [{object_id, flag}] — по одному флагу открытия на сундук
## (объекты type=chest; флаг — первый grants_flags объекта).
static func chest_requirements(model: Dictionary) -> Array:
	var result: Array = []
	var objects: Variant = model.get("objects", {})
	if typeof(objects) != TYPE_DICTIONARY:
		return result
	var ids: Array = (objects as Dictionary).keys()
	ids.sort()
	for raw_id in ids:
		var obj: Variant = (objects as Dictionary)[raw_id]
		if typeof(obj) != TYPE_DICTIONARY:
			continue
		var object: Dictionary = obj
		if String(object.get("type", "")).strip_edges() != "chest":
			continue
		var interaction: Dictionary = object.get("interaction", {}) if typeof(object.get("interaction", null)) == TYPE_DICTIONARY else {}
		var grants: Array = interaction.get("grants_flags", []) if typeof(interaction.get("grants_flags", null)) == TYPE_ARRAY else []
		var flag := String(grants[0]).strip_edges() if not grants.is_empty() else ""
		if flag.is_empty():
			var pid := String(object.get("persistence_id", "")).strip_edges()
			if not pid.is_empty():
				flag = "opened_" + pid.get_file()
		if flag.is_empty():
			continue
		result.append({"object_id": String(object.get("id", raw_id)), "flag": flag})
	return result

## Секретные флаги (объекты, в id которых есть `secret`) и секретные комнаты
## (kind=secret). Используются для критерия 3★.
static func secret_signals(model: Dictionary) -> Dictionary:
	var flags: Array = []
	var rooms: Array = []
	var objects: Variant = model.get("objects", {})
	if typeof(objects) == TYPE_DICTIONARY:
		var ids: Array = (objects as Dictionary).keys()
		ids.sort()
		for raw_id in ids:
			var obj: Variant = (objects as Dictionary)[raw_id]
			if typeof(obj) != TYPE_DICTIONARY:
				continue
			var object: Dictionary = obj
			if String(object.get("id", raw_id)).find("secret") < 0:
				continue
			var interaction: Dictionary = object.get("interaction", {}) if typeof(object.get("interaction", null)) == TYPE_DICTIONARY else {}
			var grants: Array = interaction.get("grants_flags", []) if typeof(interaction.get("grants_flags", null)) == TYPE_ARRAY else []
			for raw_flag in grants:
				var flag := String(raw_flag).strip_edges()
				if not flag.is_empty() and not flags.has(flag):
					flags.append(flag)
	var room_models: Variant = model.get("rooms", {})
	if typeof(room_models) == TYPE_DICTIONARY:
		var room_ids: Array = (room_models as Dictionary).keys()
		room_ids.sort()
		for raw_room_id in room_ids:
			var room: Variant = (room_models as Dictionary)[raw_room_id]
			if typeof(room) != TYPE_DICTIONARY:
				continue
			if String((room as Dictionary).get("kind", "")).strip_edges() == "secret":
				rooms.append(String(raw_room_id))
	return {"flags": flags, "rooms": rooms}

## ВСЕ флаги, которые контент этажа может выдать за забег (для сброса при новом
## заходе). Включает: флаги объектов/NPC (interaction.grants_flags), триггеров,
## побед встреч (on_victory.flags + `floor_cleared`), наград (entries[].flag),
## флаги завершения этажа и generic `floor_cleared`. НЕ включает сюжетные/кодовые
## флаги других подсистем (туториал, нарратив и т.п.) — они не встречаются в
## контенте этажа и переживают сброс.
static func floor_run_flags(floor_id: String, model: Dictionary) -> Array:
	var flags: Array = []
	var add := func(raw_flag: Variant) -> void:
		var flag := String(raw_flag).strip_edges()
		if not flag.is_empty() and not flags.has(flag):
			flags.append(flag)
	for generic in clear_flags(floor_id, model):
		add.call(generic)
	for generic_flag in GENERIC_FLOOR_FLAGS:
		add.call(generic_flag)
	var objects: Variant = model.get("objects", {})
	if typeof(objects) == TYPE_DICTIONARY:
		var ids: Array = (objects as Dictionary).keys()
		ids.sort()
		for raw_id in ids:
			var obj: Variant = (objects as Dictionary)[raw_id]
			if typeof(obj) != TYPE_DICTIONARY:
				continue
			var interaction: Dictionary = (obj as Dictionary).get("interaction", {}) if typeof((obj as Dictionary).get("interaction", null)) == TYPE_DICTIONARY else {}
			var grants: Array = interaction.get("grants_flags", []) if typeof(interaction.get("grants_flags", null)) == TYPE_ARRAY else []
			for raw_flag in grants:
				add.call(raw_flag)
	# NPC этажа (модель npcs + размещённые копии в комнатах): флаги диалогов
	# также относятся к забегу (для будущих этажей Башни с NPC).
	var npcs: Variant = model.get("npcs", {})
	if typeof(npcs) == TYPE_DICTIONARY:
		var npc_ids: Array = (npcs as Dictionary).keys()
		npc_ids.sort()
		for raw_npc_id in npc_ids:
			var npc: Variant = (npcs as Dictionary)[raw_npc_id]
			if typeof(npc) != TYPE_DICTIONARY:
				continue
			var npc_interaction: Dictionary = (npc as Dictionary).get("interaction", {}) if typeof((npc as Dictionary).get("interaction", null)) == TYPE_DICTIONARY else {}
			var npc_grants: Array = npc_interaction.get("grants_flags", []) if typeof(npc_interaction.get("grants_flags", null)) == TYPE_ARRAY else []
			for raw_flag in npc_grants:
				add.call(raw_flag)
	var rooms: Variant = model.get("rooms", {})
	if typeof(rooms) == TYPE_DICTIONARY:
		var room_ids: Array = (rooms as Dictionary).keys()
		room_ids.sort()
		for raw_room_id in room_ids:
			var room: Variant = (rooms as Dictionary)[raw_room_id]
			if typeof(room) != TYPE_DICTIONARY:
				continue
			var triggers: Array = (room as Dictionary).get("triggers", []) if typeof((room as Dictionary).get("triggers", null)) == TYPE_ARRAY else []
			for raw_trigger in triggers:
				if typeof(raw_trigger) != TYPE_DICTIONARY:
					continue
				var trigger_grants: Array = (raw_trigger as Dictionary).get("grants_flags", []) if typeof((raw_trigger as Dictionary).get("grants_flags", null)) == TYPE_ARRAY else []
				for raw_flag in trigger_grants:
					add.call(raw_flag)
			var room_npcs: Array = (room as Dictionary).get("npcs", []) if typeof((room as Dictionary).get("npcs", null)) == TYPE_ARRAY else []
			for raw_room_npc in room_npcs:
				if typeof(raw_room_npc) != TYPE_DICTIONARY:
					continue
				var room_npc_interaction: Dictionary = (raw_room_npc as Dictionary).get("interaction", {}) if typeof((raw_room_npc as Dictionary).get("interaction", null)) == TYPE_DICTIONARY else {}
				var room_npc_grants: Array = room_npc_interaction.get("grants_flags", []) if typeof(room_npc_interaction.get("grants_flags", null)) == TYPE_ARRAY else []
				for raw_flag in room_npc_grants:
					add.call(raw_flag)
	var encounters: Variant = model.get("encounters", {})
	if typeof(encounters) == TYPE_DICTIONARY:
		var enc_ids: Array = (encounters as Dictionary).keys()
		enc_ids.sort()
		for raw_enc_id in enc_ids:
			var enc: Variant = (encounters as Dictionary)[raw_enc_id]
			if typeof(enc) != TYPE_DICTIONARY:
				continue
			var on_victory: Dictionary = (enc as Dictionary).get("on_victory", {}) if typeof((enc as Dictionary).get("on_victory", null)) == TYPE_DICTIONARY else {}
			var victory_flags: Array = on_victory.get("flags", []) if typeof(on_victory.get("flags", null)) == TYPE_ARRAY else []
			for raw_flag in victory_flags:
				add.call(raw_flag)
	var rewards: Variant = model.get("rewards", {})
	if typeof(rewards) == TYPE_DICTIONARY:
		var reward_ids: Array = (rewards as Dictionary).keys()
		reward_ids.sort()
		for raw_reward_id in reward_ids:
			var reward: Variant = (rewards as Dictionary)[raw_reward_id]
			if typeof(reward) != TYPE_DICTIONARY:
				continue
			for flag in reward_flag_entries(reward as Dictionary):
				add.call(flag)
	return flags

## Идентификаторы сундуков/цветов для сброса состояния объектов этажа.
static func floor_object_prefix(floor_id: String) -> String:
	return "floors/%s/objects/" % floor_id.strip_edges()

## Расчёт звёзд забега по состоянию (флаги + посещённые комнаты).
## flags — объединённые флаги забега (домен + снимок exploration + флаги награды);
## visited_rooms — id комнат этажа, посещённых в забеге (например, room_secret_vault).
## Возвращает {stars, cleared, all_chests, secret_found, chests_total, chests_opened,
## chests:[{object_id, flag, opened}], criteria:{cleared, all_chests, secret_found},
## missing_chests:[...], secret_flags, secret_rooms}.
static func stars_breakdown(floor_id: String, model: Dictionary, flags: Dictionary, visited_rooms: Array = []) -> Dictionary:
	var clear_list := clear_flags(floor_id, model)
	var cleared := false
	for raw_flag in clear_list:
		if bool(flags.get(String(raw_flag), false)):
			cleared = true
			break
	var chests := chest_requirements(model)
	var chest_details: Array = []
	var missing: Array = []
	var opened_count := 0
	for raw_chest in chests:
		var chest: Dictionary = raw_chest
		var chest_flag := String(chest.get("flag", ""))
		var is_open := bool(flags.get(chest_flag, false))
		chest_details.append({"object_id": String(chest.get("object_id", "")), "flag": chest_flag, "opened": is_open})
		if is_open:
			opened_count += 1
		else:
			missing.append(String(chest.get("object_id", "")))
	var chests_total := chests.size()
	var all_chests := chests_total > 0 and opened_count == chests_total
	var secret := secret_signals(model)
	var secret_flags: Array = secret.get("flags", [])
	var secret_rooms: Array = secret.get("rooms", [])
	var visited_ids := {}
	for raw_room in visited_rooms:
		visited_ids[String(raw_room).strip_edges()] = true
	var secret_found := false
	for raw_flag in secret_flags:
		if bool(flags.get(String(raw_flag), false)):
			secret_found = true
			break
	if not secret_found:
		for raw_room in secret_rooms:
			if visited_ids.has(String(raw_room)):
				secret_found = true
				break
	var stars := 0
	if cleared:
		stars = 1
		if all_chests:
			stars += 1
		if secret_found:
			stars += 1
	return {
		"stars": clampi(stars, 0, STARS_MAX),
		"cleared": cleared,
		"all_chests": all_chests,
		"secret_found": secret_found,
		"chests_total": chests_total,
		"chests_opened": opened_count,
		"chests": chest_details,
		"missing_chests": missing,
		"criteria": {
			"cleared": cleared,
			"all_chests": all_chests,
			"secret_found": secret_found
		},
		"clear_flags": clear_list,
		"secret_flags": secret_flags,
		"secret_rooms": secret_rooms
	}

## Список id посещённых комнат этажа из секции exploration.rooms (ключи
## `floors/<floor>/rooms/<id>` с visited=true).
static func visited_rooms_from_exploration(floor_id: String, exploration: Dictionary) -> Array:
	var result: Array = []
	var prefix := "floors/%s/rooms/" % floor_id.strip_edges()
	var raw_rooms: Variant = exploration.get("rooms", {})
	if typeof(raw_rooms) != TYPE_DICTIONARY:
		return result
	var keys: Array = (raw_rooms as Dictionary).keys()
	keys.sort()
	for raw_key in keys:
		var key_text := String(raw_key).strip_edges()
		if not key_text.begins_with(prefix):
			continue
		var room_id := key_text.substr(prefix.length()).strip_edges()
		if room_id.is_empty():
			continue
		var entry: Variant = (raw_rooms as Dictionary)[raw_key]
		var visited := true
		if typeof(entry) == TYPE_DICTIONARY:
			visited = bool((entry as Dictionary).get("visited", true))
		if visited:
			result.append(room_id)
	return result

## Секретный забег? (используется для UI-подписи). Пусто — обычный.
static func floor_unlock_requirement(floor_id: String, tower_floor_ids: Array) -> String:
	# unlocked-механика: следующий этаж Башни открывается при first_clear предыдущего.
	var normalized := floor_id.strip_edges()
	if normalized.is_empty() or not normalized.begins_with("floor_"):
		return ""
	var index := tower_floor_ids.find(normalized)
	if index <= 0:
		return ""
	var previous_id := String(tower_floor_ids[index - 1])
	return previous_id if previous_id.begins_with("floor_") else ""
