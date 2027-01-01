extends RefCounted
## ExplorationService — чистая детерминированная доменная модель исследования
## (слой Exploration; docs/ARCHITECTURE.md §3.8, §4; docs/WORLD_EXPLORATION.md).
##
## Не зависит от Node/UI/файлов/ввода/времени/случайности: получает нормализованную
## модель локации (FloorContentLoader), вход — MoveIntent/команда взаимодействия,
## выход — позиция/TransitionResult/InteractionResult. Геометрия — прямоугольники
## в пикселях; тайлы 16 px уже преобразованы загрузчиком в solids.
##
## Детерминизм: только целочисленная/дробная арифметика фиксированного порядка;
## одинаковые входы дают побитно одинаковый результат (1000 шагов → эталонная позиция).

const Contracts = preload("res://scripts/domain/exploration/exploration_contracts.gd")

const SPEED_PX_PER_SEC := 96.0
const PLAYER_HALF_WIDTH := 6.0
const PLAYER_COLLIDER_SIZE := Vector2(12.0, 10.0)
const INTERACT_RANGE_PX := 40.0
const MOVEMENT_EPSILON := 0.0001

var _model: Dictionary = {}
var _room_id := ""
var _position := Vector2.ZERO
var _facing := Contracts.FACING_DOWN
var _moving := false
var _last_move := {}
var _flags: Dictionary = {}
var _visited_rooms: Dictionary = {}
var _object_states: Dictionary = {}
var _interaction_counts: Dictionary = {}
var _room_states: Dictionary = {}
var _discovered: Dictionary = {}
var _triggered_triggers: Dictionary = {}
var _encounter_states: Dictionary = {}

## Загружает нормализованную модель локации (результат FloorContentLoader.load_floor().model).
## Возвращает true, если модель пригодна для навигации.
func configure(model: Dictionary) -> bool:
	if typeof(model.get("rooms", null)) != TYPE_DICTIONARY or (model.get("rooms", {}) as Dictionary).is_empty():
		return false
	var entry: Dictionary = {}
	var raw_entry: Variant = model.get("entry", {})
	if typeof(raw_entry) == TYPE_DICTIONARY:
		entry = raw_entry
	var entry_room := String(entry.get("room_id", "")).strip_edges()
	var spawn_id := String(entry.get("spawn_id", "")).strip_edges()
	if not (model.get("rooms", {}) as Dictionary).has(entry_room):
		var order: Variant = model.get("room_order", [])
		if typeof(order) == TYPE_ARRAY and not (order as Array).is_empty():
			entry_room = String((order as Array)[0])
			spawn_id = ""
	if entry_room.is_empty():
		return false
	_model = model
	_room_id = ""
	_position = Vector2.ZERO
	_facing = Contracts.FACING_DOWN
	_moving = false
	_last_move = {}
	_flags = {}
	_visited_rooms = {}
	_object_states = {}
	_interaction_counts = {}
	_room_states = {}
	_discovered = {}
	_triggered_triggers = {}
	_encounter_states = {}
	var entered := enter_room(entry_room, spawn_id)
	return bool(entered.get("ok", false))

func location_ref() -> String:
	return String(_model.get("location_ref", ""))

## Определение встречи из модели этажа ({} если нет). Используется HUD-заглушкой этапа 2B.
func encounter_model(encounter_id: String) -> Dictionary:
	var encounters: Variant = _model.get("encounters", {})
	if typeof(encounters) != TYPE_DICTIONARY:
		return {}
	var entry: Variant = (encounters as Dictionary).get(encounter_id.strip_edges(), null)
	return (entry as Dictionary).duplicate(true) if typeof(entry) == TYPE_DICTIONARY else {}

## Определение награды из модели этажа ({} если нет).
func reward_model(reward_id: String) -> Dictionary:
	var rewards: Variant = _model.get("rewards", {})
	if typeof(rewards) != TYPE_DICTIONARY:
		return {}
	var entry: Variant = (rewards as Dictionary).get(reward_id.strip_edges(), null)
	return (entry as Dictionary).duplicate(true) if typeof(entry) == TYPE_DICTIONARY else {}

func current_room_id() -> String:
	return _room_id

func current_room_ref() -> String:
	return "floors/%s/rooms/%s" % [String(_model.get("floor_id", "")), _room_id] if not _room_id.is_empty() else ""

func current_room_model() -> Dictionary:
	var rooms: Dictionary = _model.get("rooms", {})
	return rooms.get(_room_id, {}) if typeof(rooms) == TYPE_DICTIONARY else {}

## Модель локации (только чтение; используется навигацией/ИИ экспедиции, этап N1).
func location_model() -> Dictionary:
	return _model

func position() -> Vector2:
	return _position

func facing() -> String:
	return _facing

func is_moving() -> bool:
	return _moving

func last_move() -> Dictionary:
	return _last_move.duplicate(true)

func flags() -> Dictionary:
	return _flags.duplicate(true)

func has_flag(flag: String) -> bool:
	return _flags.has(flag.strip_edges())

func visited_rooms() -> Array:
	var ids: Array = _visited_rooms.keys()
	ids.sort()
	return ids

func object_states() -> Dictionary:
	return _object_states.duplicate(true)

## Число взаимодействий с объектом без копирования снимка (этап N1, read-only).
func object_interaction_count(persistence_id: String) -> int:
	var key := persistence_id.strip_edges()
	if key.is_empty():
		return 0
	var entry: Variant = _object_states.get(key, null)
	if typeof(entry) != TYPE_DICTIONARY:
		return 0
	return maxi(0, int((entry as Dictionary).get("interactions", 0)))

func interaction_counts() -> Dictionary:
	return _interaction_counts.duplicate(true)

func encounter_states() -> Dictionary:
	return _encounter_states.duplicate(true)

func trigger_states() -> Dictionary:
	return _triggered_triggers.duplicate(true)

## Отмечает встречу побеждённой (этап 4 подключит реальный бой; в 2B — тестовый API/флаг).
func mark_encounter_cleared(encounter_id: String) -> bool:
	var normalized := encounter_id.strip_edges()
	if normalized.is_empty():
		return false
	var entry: Dictionary = {}
	if typeof(_encounter_states.get(normalized, null)) == TYPE_DICTIONARY:
		entry = (_encounter_states[normalized] as Dictionary).duplicate(true)
	entry["cleared"] = true
	if not entry.has("triggered"):
		entry["triggered"] = true
	_encounter_states[normalized] = entry
	return true

## Отмечает встречу запущенной (без боя — заглушка этапа 2B).
func mark_encounter_triggered(encounter_id: String, trigger_ref: String = "") -> bool:
	var normalized := encounter_id.strip_edges()
	if normalized.is_empty():
		return false
	var entry: Dictionary = {}
	if typeof(_encounter_states.get(normalized, null)) == TYPE_DICTIONARY:
		entry = (_encounter_states[normalized] as Dictionary).duplicate(true)
	entry["triggered"] = true
	if not trigger_ref.is_empty():
		entry["trigger_ref"] = trigger_ref
	if not entry.has("cleared"):
		entry["cleared"] = false
	_encounter_states[normalized] = entry
	return true

## Поражение/отступление во встрече (этап 4): встреча остаётся доступной для повтора.
## Сбрасывает triggered/cleared и освобождает зону/объект-триггер, чтобы игрок мог
## запустить бой снова (без постоянной потери героев и без потери прогресса).
func mark_encounter_failed(encounter_id: String) -> bool:
	var normalized := encounter_id.strip_edges()
	if normalized.is_empty():
		return false
	var entry: Dictionary = {}
	if typeof(_encounter_states.get(normalized, null)) == TYPE_DICTIONARY:
		entry = (_encounter_states[normalized] as Dictionary).duplicate(true)
	var trigger_ref := String(entry.get("trigger_ref", "")).strip_edges()
	entry["triggered"] = false
	entry["cleared"] = false
	if not trigger_ref.is_empty():
		entry["trigger_ref"] = trigger_ref
		_triggered_triggers.erase(trigger_ref)
	_encounter_states[normalized] = entry
	return true

## Снимок состояния исследования (форма секции exploration для Save v3, этап 3).
func snapshot_state() -> Dictionary:
	var objects_snapshot := {}
	for persistence_id in _object_states.keys():
		objects_snapshot[String(persistence_id)] = (_object_states[persistence_id] as Dictionary).duplicate(true)
	var room_states := {}
	for room_id in _room_states.keys():
		room_states[String(room_id)] = (_room_states[room_id] as Dictionary).duplicate(true)
	var visited_locations: Array = [_model.get("location_ref", "")]
	return {
		"location_ref": String(_model.get("location_ref", "")),
		"room_ref": current_room_ref(),
		"position": {"x": _position.x, "y": _position.y},
		"facing": _facing,
		"visited_rooms": visited_rooms(),
		"visited_locations": visited_locations,
		"rooms": room_states,
		"objects": objects_snapshot,
		"flags": _flags.duplicate(true),
		"discovered": _discovered.duplicate(true),
		"triggers": _triggered_triggers.duplicate(true),
		"encounters": _encounter_states.duplicate(true),
	}

## Восстанавливает состояние исследования из сохранённой секции `exploration`
## схемы v3 (этап 3) для текущей локации `_model.floor_id`. Применяются только
## записи этой локации (ключи `floors/<floor_id>/...`); флаги мира общие.
## Неизвестные id контента сохраняются как есть (структурная валидация — SaveManager).
## Комната/позиция восстанавливаются вызывающим слоем через restore_position/enter_room.
## Возвращает {ok, reason, restored:{flags,rooms,objects,encounters,triggers,discovered,npcs}}.
func restore_persisted_state(state: Dictionary, npc_states: Dictionary = {}) -> Dictionary:
	var floor_id := String(_model.get("floor_id", "")).strip_edges()
	if floor_id.is_empty():
		return {"ok": false, "reason": "no_location", "restored": {}}
	var floor_ref := "floors/%s" % floor_id
	var restored := {"flags": 0, "rooms": 0, "objects": 0, "encounters": 0, "triggers": 0, "discovered": 0, "npcs": 0}
	var raw_flags: Variant = state.get("flags", {})
	if typeof(raw_flags) == TYPE_DICTIONARY:
		for raw_flag in (raw_flags as Dictionary).keys():
			if typeof((raw_flags as Dictionary)[raw_flag]) == TYPE_BOOL and bool((raw_flags as Dictionary)[raw_flag]):
				var flag_text := String(raw_flag).strip_edges()
				if not flag_text.is_empty():
					_flags[flag_text] = true
					restored["flags"] = int(restored["flags"]) + 1
	var rooms_prefix := floor_ref + "/rooms/"
	var raw_rooms: Variant = state.get("rooms", {})
	if typeof(raw_rooms) == TYPE_DICTIONARY:
		for raw_ref in (raw_rooms as Dictionary).keys():
			var room_ref := String(raw_ref).strip_edges()
			if not room_ref.begins_with(rooms_prefix):
				continue
			var room_id := room_ref.substr(rooms_prefix.length())
			if room_id.is_empty():
				continue
			var raw_entry: Variant = (raw_rooms as Dictionary)[raw_ref]
			var visited := true
			var cleared := false
			if typeof(raw_entry) == TYPE_DICTIONARY:
				visited = bool((raw_entry as Dictionary).get("visited", true))
				cleared = bool((raw_entry as Dictionary).get("cleared", false))
			_room_states[room_id] = {"visited": visited, "cleared": cleared}
			if visited:
				_visited_rooms[room_id] = true
			restored["rooms"] = int(restored["rooms"]) + 1
	var objects_prefix := floor_ref + "/objects/"
	var raw_objects: Variant = state.get("objects", {})
	if typeof(raw_objects) == TYPE_DICTIONARY:
		for raw_ref in (raw_objects as Dictionary).keys():
			var persistence_id := String(raw_ref).strip_edges()
			if not persistence_id.begins_with(objects_prefix):
				continue
			var raw_object_entry: Variant = (raw_objects as Dictionary)[raw_ref]
			if typeof(raw_object_entry) != TYPE_DICTIONARY:
				continue
			var object_entry: Dictionary = raw_object_entry
			var interactions := maxi(0, int(object_entry.get("interactions", 0)))
			var object_state := String(object_entry.get("state", "")).strip_edges()
			_object_states[persistence_id] = {"state": object_state, "interactions": interactions}
			_interaction_counts[persistence_id] = interactions
			restored["objects"] = int(restored["objects"]) + 1
	var encounters_prefix := floor_ref + "/encounters/"
	var raw_encounters: Variant = state.get("encounters", {})
	if typeof(raw_encounters) == TYPE_DICTIONARY:
		for raw_ref in (raw_encounters as Dictionary).keys():
			var encounter_ref := String(raw_ref).strip_edges()
			if not encounter_ref.begins_with(encounters_prefix):
				continue
			var encounter_id := encounter_ref.substr(encounters_prefix.length())
			if encounter_id.is_empty():
				continue
			var raw_encounter_entry: Variant = (raw_encounters as Dictionary)[raw_ref]
			if typeof(raw_encounter_entry) != TYPE_DICTIONARY:
				continue
			var encounter_entry: Dictionary = raw_encounter_entry
			var cleared_flag := bool(encounter_entry.get("cleared", false))
			# Незавершённая встреча (cleared=false) всегда возвращается в
			# состояние «не запущена» — даже если в сейве остался stale
			# triggered=true (сохранение до/во время боя, старый v3-сейв).
			var triggered_flag := cleared_flag
			if cleared_flag and encounter_entry.has("triggered"):
				triggered_flag = bool(encounter_entry.get("triggered", true))
			var state_entry := {
				"triggered": triggered_flag,
				"cleared": cleared_flag
			}
			var trigger_ref := String(encounter_entry.get("trigger_ref", "")).strip_edges()
			if not trigger_ref.is_empty():
				state_entry["trigger_ref"] = trigger_ref
			_encounter_states[encounter_id] = state_entry
			restored["encounters"] = int(restored["encounters"]) + 1
	# Журнал очищенных встреч (encounters_done) — источник истины для cleared,
	# даже если запись в карте encounters отсутствует/неполная (структурный сейв).
	var raw_encounters_done: Variant = state.get("encounters_done", [])
	if typeof(raw_encounters_done) == TYPE_ARRAY:
		for raw_done_ref in (raw_encounters_done as Array):
			var done_ref := String(raw_done_ref).strip_edges()
			if not done_ref.begins_with(encounters_prefix):
				continue
			var done_id := done_ref.substr(encounters_prefix.length())
			if done_id.is_empty():
				continue
			var done_entry: Dictionary = {}
			if typeof(_encounter_states.get(done_id, null)) == TYPE_DICTIONARY:
				done_entry = (_encounter_states[done_id] as Dictionary).duplicate(true)
			done_entry["triggered"] = true
			done_entry["cleared"] = true
			_encounter_states[done_id] = done_entry
	var triggers_prefix := floor_ref + "/triggers/"
	var raw_triggers: Variant = state.get("triggers", {})
	if typeof(raw_triggers) == TYPE_DICTIONARY:
		for raw_ref in (raw_triggers as Dictionary).keys():
			var trigger_ref_key := String(raw_ref).strip_edges()
			if not trigger_ref_key.begins_with(triggers_prefix):
				continue
			var trigger_id := trigger_ref_key.substr(triggers_prefix.length())
			if trigger_id.is_empty():
				continue
			if typeof((raw_triggers as Dictionary)[raw_ref]) == TYPE_BOOL and bool((raw_triggers as Dictionary)[raw_ref]):
				_triggered_triggers[trigger_id] = true
				restored["triggers"] = int(restored["triggers"]) + 1
	var raw_discovered: Variant = state.get("discovered", {})
	if typeof(raw_discovered) == TYPE_DICTIONARY:
		for raw_ref in (raw_discovered as Dictionary).keys():
			var discovered_ref := String(raw_ref).strip_edges()
			if not discovered_ref.begins_with(rooms_prefix):
				continue
			if typeof((raw_discovered as Dictionary)[raw_ref]) == TYPE_BOOL and bool((raw_discovered as Dictionary)[raw_ref]):
				_discovered[discovered_ref] = true
				restored["discovered"] = int(restored["discovered"]) + 1
	var npcs_prefix := floor_ref + "/npcs/"
	if typeof(npc_states) == TYPE_DICTIONARY:
		for raw_npc_ref in (npc_states as Dictionary).keys():
			var npc_persistence_id := String(raw_npc_ref).strip_edges()
			if not npc_persistence_id.begins_with(npcs_prefix):
				continue
			var raw_npc_entry: Variant = (npc_states as Dictionary)[raw_npc_ref]
			if typeof(raw_npc_entry) != TYPE_DICTIONARY:
				continue
			var npc_entry: Dictionary = raw_npc_entry
			var met := bool(npc_entry.get("met", false))
			var talk_count := maxi(0, int(npc_entry.get("talk_count", 0)))
			if not met and talk_count == 0:
				continue
			var count := talk_count if talk_count > 0 else 1
			_interaction_counts[npc_persistence_id] = count
			_object_states[npc_persistence_id] = {"state": "used", "interactions": count}
			restored["npcs"] = int(restored["npcs"]) + 1
	# Нормализация незавершённых встреч и их триггеров (этап 4): очищенная
	# встреча остаётся cleared; незавершённая (cleared=false) получает
	# triggered=false, а её зона/объект-триггер освобождается — иначе «одноразовый»
	# триггер навсегда блокировал бы повтор после загрузки.
	for raw_enc_id in _encounter_states.keys():
		var enc_key := String(raw_enc_id)
		if typeof(_encounter_states.get(enc_key, null)) != TYPE_DICTIONARY:
			continue
		var enc_entry: Dictionary = _encounter_states[enc_key]
		if bool(enc_entry.get("cleared", false)):
			enc_entry["triggered"] = true
			continue
		enc_entry["triggered"] = false
		var ref_text := String(enc_entry.get("trigger_ref", "")).strip_edges()
		if not ref_text.is_empty():
			_triggered_triggers.erase(ref_text)
	var rooms_dict: Variant = _model.get("rooms", {})
	if typeof(rooms_dict) == TYPE_DICTIONARY:
		for raw_room in (rooms_dict as Dictionary).values():
			if typeof(raw_room) != TYPE_DICTIONARY:
				continue
			var raw_room_triggers: Variant = (raw_room as Dictionary).get("triggers", [])
			if typeof(raw_room_triggers) != TYPE_ARRAY:
				continue
			for raw_trigger in (raw_room_triggers as Array):
				if typeof(raw_trigger) != TYPE_DICTIONARY:
					continue
				var trigger_dict: Dictionary = raw_trigger
				if String(trigger_dict.get("kind", "")) != "encounter":
					continue
				var trigger_id_text := String(trigger_dict.get("id", "")).strip_edges()
				var trigger_enc_id := _ref_id(String(trigger_dict.get("ref", "")))
				if trigger_id_text.is_empty() or trigger_enc_id.is_empty():
					continue
				var trigger_enc_state: Variant = _encounter_states.get(trigger_enc_id, null)
				var trigger_cleared := typeof(trigger_enc_state) == TYPE_DICTIONARY and bool((trigger_enc_state as Dictionary).get("cleared", false))
				if not trigger_cleared:
					_triggered_triggers.erase(trigger_id_text)
	return {"ok": true, "reason": "", "restored": restored}

## Вход в комнату и постановка на точку спавна. Пустой spawn_id — первый спавн комнаты.
func enter_room(room_id: String, spawn_id: String = "") -> Dictionary:
	var rooms: Dictionary = _model.get("rooms", {})
	if typeof(rooms) != TYPE_DICTIONARY or not rooms.has(room_id):
		return Contracts.transition_result(false, {"reason": "unknown_room", "to_ref": "", "spawn_id": spawn_id})
	var room: Dictionary = rooms[room_id]
	var spawns: Dictionary = room.get("spawns", {})
	var resolved_spawn := spawn_id
	if resolved_spawn.is_empty() or not spawns.has(resolved_spawn):
		if spawns.has(spawn_id) and not spawn_id.is_empty():
			resolved_spawn = spawn_id
		else:
			var keys: Array = spawns.keys()
			keys.sort()
			if keys.is_empty():
				return Contracts.transition_result(false, {"reason": "no_spawn", "to_ref": String(room.get("ref", "")), "spawn_id": spawn_id})
			resolved_spawn = String(keys[0])
	_room_id = room_id
	_position = spawns[resolved_spawn] as Vector2
	_moving = false
	_last_move = {}
	_visited_rooms[room_id] = true
	_discovered[current_room_ref()] = true
	if not _room_states.has(room_id):
		_room_states[room_id] = {"visited": true, "cleared": false}
	else:
		(_room_states[room_id] as Dictionary)["visited"] = true
	return Contracts.transition_result(true, {
		"to_ref": current_room_ref(),
		"spawn_id": resolved_spawn,
		"requires_load": false,
	})

## Переход по id выхода текущей комнаты (например, по триггеру/двери).
func use_exit(exit_id: String) -> Dictionary:
	var room := current_room_model()
	if room.is_empty():
		return Contracts.transition_result(false, {"reason": "no_room"})
	for raw_exit in (room.get("exits", []) as Array):
		var exit: Dictionary = raw_exit
		if String(exit.get("id", "")) != exit_id:
			continue
		return _apply_exit(exit)
	return Contracts.transition_result(false, {"reason": "unknown_exit", "exit_id": exit_id})

## Один шаг движения по намерению MoveIntent {dx, dy, dt}.
## Возвращает {ok, moved, distance, position, facing, room_ref, collided_x, collided_y, transition, blocked_exit}.
func step(intent: Dictionary) -> Dictionary:
	var dt := _as_float(intent.get("dt", 0.0))
	if dt < 0.0:
		dt = 0.0
	var input_x := _as_float(intent.get("dx", 0.0))
	var input_y := _as_float(intent.get("dy", 0.0))
	var length := sqrt(input_x * input_x + input_y * input_y)
	if length > 1.0:
		input_x /= length
		input_y /= length
	var delta_x := input_x * SPEED_PX_PER_SEC * dt
	var delta_y := input_y * SPEED_PX_PER_SEC * dt
	_update_facing(input_x, input_y)
	var room := current_room_model()
	if room.is_empty():
		_moving = false
		return _step_result(false, false, false, {}, "")
	var solids: Array = room.get("solids", [])
	var bounds: Rect2 = room.get("bounds_px", Rect2())
	var old_x := _position.x
	var old_y := _position.y
	var moved_x := 0.0
	var collided_x := false
	if absf(delta_x) > 0.0:
		moved_x = _resolve_axis(delta_x, true, solids, bounds)
		_position.x = _position.x + moved_x
		collided_x = absf(moved_x - delta_x) > MOVEMENT_EPSILON
	_position.x = clampf(_position.x, bounds.position.x + PLAYER_HALF_WIDTH, bounds.end.x - PLAYER_HALF_WIDTH)
	var moved_y := 0.0
	var collided_y := false
	if absf(delta_y) > 0.0:
		moved_y = _resolve_axis(delta_y, false, solids, bounds)
		_position.y = _position.y + moved_y
		collided_y = absf(moved_y - delta_y) > MOVEMENT_EPSILON
	_position.y = clampf(_position.y, bounds.position.y + PLAYER_COLLIDER_SIZE.y, bounds.end.y)
	var distance := Vector2(_position.x - old_x, _position.y - old_y).length()
	_moving = distance > MOVEMENT_EPSILON
	# Переходы: проверяем пересечение с зоной выхода в порядке объявления.
	var transition: Dictionary = {}
	var blocked_exit := ""
	var trigger_events := {"encounter_requested": {}, "trap_triggered": {}, "story_triggered": {}}
	if _moving:
		for raw_exit in (room.get("exits", []) as Array):
			var exit: Dictionary = raw_exit
			var exit_rect: Rect2 = exit.get("rect", Rect2())
			if exit_rect.size.x <= 0.0 or exit_rect.size.y <= 0.0:
				continue
			if not _player_rect().intersects(exit_rect):
				continue
			var required: Array = exit.get("requires_flags", [])
			var allowed := true
			for raw_flag in required:
				if not _flags.has(String(raw_flag)):
					allowed = false
					break
			if not allowed:
				blocked_exit = String(exit.get("id", ""))
				continue
			transition = _apply_exit(exit)
			break
	if not transition.is_empty() and bool(transition.get("ok", false)):
		trigger_events = {"encounter_requested": {}, "trap_triggered": {}, "story_triggered": {}}
	elif _moving:
		trigger_events = _process_triggers(room)
	return _step_result(true, collided_x, collided_y, transition, blocked_exit, distance, trigger_events)

func _step_result(ok: bool, collided_x: bool, collided_y: bool, transition: Dictionary, blocked_exit: String, distance: float = 0.0, trigger_events: Dictionary = {}) -> Dictionary:
	var result := {
		"ok": ok,
		"moved": _moving,
		"distance": distance,
		"position": _position,
		"facing": _facing,
		"room_ref": current_room_ref(),
		"collided_x": collided_x,
		"collided_y": collided_y,
		"transition": transition,
		"blocked_exit": blocked_exit,
		"encounter_requested": trigger_events.get("encounter_requested", {}),
		"trap_triggered": trigger_events.get("trap_triggered", {}),
		"story_triggered": trigger_events.get("story_triggered", {}),
	}
	_last_move = result.duplicate(true)
	return result

## Проверяет триггеры комнаты (встречи/ловушки/сюжет). Детерминированный порядок объявления.
func _process_triggers(room: Dictionary) -> Dictionary:
	var events := {"encounter_requested": {}, "trap_triggered": {}, "story_triggered": {}}
	var player_rect := _player_rect()
	for raw_trigger in (room.get("triggers", []) as Array):
		var trigger: Dictionary = raw_trigger
		var rect: Rect2 = trigger.get("rect", Rect2())
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		if not player_rect.intersects(rect):
			continue
		var kind := String(trigger.get("kind", ""))
		var trigger_id := String(trigger.get("id", ""))
		var once := bool(trigger.get("once", true))
		if once and _triggered_triggers.has(trigger_id):
			continue
		var skip_flags: Array = trigger.get("skip_if_flags", [])
		var skipped := false
		for raw_flag in skip_flags:
			if _flags.has(String(raw_flag)):
				skipped = true
				break
		if skipped:
			continue
		if kind == "trap":
			_triggered_triggers[trigger_id] = true
			var granted := _grant_flags(trigger.get("grants_flags", []))
			events["trap_triggered"] = {
				"trigger_id": trigger_id,
				"ref": String(trigger.get("ref", "")),
				"message": String(trigger.get("message", "")),
				"flags": granted,
			}
		elif kind == "encounter":
			var encounter_ref := String(trigger.get("ref", ""))
			var encounter_id := _ref_id(encounter_ref)
			if encounter_id.is_empty():
				continue
			var existing: Dictionary = {}
			if typeof(_encounter_states.get(encounter_id, null)) == TYPE_DICTIONARY:
				existing = _encounter_states[encounter_id]
			if bool(existing.get("cleared", false)):
				continue
			if bool(existing.get("triggered", false)) and once:
				continue
			_triggered_triggers[trigger_id] = true
			existing["triggered"] = true
			existing["trigger_ref"] = trigger_id
			if not existing.has("cleared"):
				existing["cleared"] = false
			_encounter_states[encounter_id] = existing
			events["encounter_requested"] = {
				"encounter_ref": encounter_ref,
				"encounter_id": encounter_id,
				"trigger_id": trigger_id,
				"source": "trigger",
				"once": once,
			}
		elif kind == "story" or kind == "secret":
			_triggered_triggers[trigger_id] = true
			var story_flags := _grant_flags(trigger.get("grants_flags", []))
			events["story_triggered"] = {
				"trigger_id": trigger_id,
				"kind": kind,
				"message": String(trigger.get("message", "")),
				"ref": String(trigger.get("ref", "")),
				"flags": story_flags,
			}
	return events

func _grant_flags(raw_flags: Variant) -> Array:
	var granted: Array = []
	if typeof(raw_flags) != TYPE_ARRAY:
		return granted
	for raw_flag in (raw_flags as Array):
		var flag := String(raw_flag).strip_edges()
		if flag.is_empty():
			continue
		if not _flags.has(flag):
			_flags[flag] = true
			granted.append(flag)
	return granted

func _apply_exit(exit: Dictionary) -> Dictionary:
	var required: Array = exit.get("requires_flags", [])
	for raw_flag in required:
		if not _flags.has(String(raw_flag)):
			return Contracts.transition_result(false, {
				"reason": "requires_not_met",
				"exit_id": String(exit.get("id", "")),
				"blocked_message": String(exit.get("blocked_message", "")),
			})
	var to_room_ref := String(exit.get("to_room_ref", ""))
	var to_floor_ref := String(exit.get("to_floor_ref", ""))
	if not to_room_ref.is_empty():
		var to_room_id := String(exit.get("to_room_id", _ref_id(to_room_ref)))
		if to_room_id.is_empty():
			to_room_id = _ref_id(to_room_ref)
		var rooms: Dictionary = _model.get("rooms", {})
		if typeof(rooms) != TYPE_DICTIONARY or not rooms.has(to_room_id):
			return Contracts.transition_result(false, {"reason": "unknown_room", "to_ref": to_room_ref, "exit_id": String(exit.get("id", ""))})
		var spawn_id := String(exit.get("to_spawn_id", ""))
		var target_room: Dictionary = rooms[to_room_id]
		var target_spawns: Dictionary = target_room.get("spawns", {})
		if not target_spawns.has(spawn_id):
			return Contracts.transition_result(false, {"reason": "unknown_spawn", "to_ref": to_room_ref, "spawn_id": spawn_id, "exit_id": String(exit.get("id", ""))})
		_room_id = to_room_id
		_position = target_spawns[spawn_id] as Vector2
		_moving = false
		_visited_rooms[to_room_id] = true
		_discovered[current_room_ref()] = true
		if not _room_states.has(to_room_id):
			_room_states[to_room_id] = {"visited": true, "cleared": false}
		else:
			(_room_states[to_room_id] as Dictionary)["visited"] = true
		_last_move = {}
		return Contracts.transition_result(true, {
			"to_ref": to_room_ref,
			"spawn_id": spawn_id,
			"requires_load": false,
			"exit_id": String(exit.get("id", "")),
		})
	if not to_floor_ref.is_empty():
		# Переход в другую локацию: домен не загружает файлы — сигнал WorldHost приложению.
		return Contracts.transition_result(true, {
			"to_ref": to_floor_ref,
			"spawn_id": String(exit.get("to_spawn_id", "")),
			"requires_load": true,
			"exit_id": String(exit.get("id", "")),
		})
	return Contracts.transition_result(false, {"reason": "invalid_exit", "exit_id": String(exit.get("id", ""))})

## Взаимодействие с ближайшим объектом/NPC в радиусе INTERACT_RANGE_PX.
## Возвращает InteractionResult (docs/ARCHITECTURE.md §3.8).
func interact() -> Dictionary:
	var candidate := interactable_in_range()
	if candidate.is_empty():
		return Contracts.interaction_result(false, "nothing_in_range")
	var target: Dictionary = candidate["target"]
	var interaction: Dictionary = target.get("interaction", {})
	var requires: Array = interaction.get("requires_flags", [])
	for raw_flag in requires:
		if not _flags.has(String(raw_flag)):
			return Contracts.interaction_result(false, "requires_not_met", {
				"action": String(interaction.get("action", "")),
				"target_id": String(target.get("id", "")),
				"target_ref": String(target.get("ref", "")),
				"target_kind": String(target.get("kind", "")),
				"persistence_id": String(target.get("persistence_id", "")),
				"prompt": String(interaction.get("prompt", "")),
			})
	var persistence_id := String(target.get("persistence_id", ""))
	var count := int(_interaction_counts.get(persistence_id, 0))
	var first_time := count == 0
	var lines: Array = interaction.get("lines", [])
	var repeat_lines: Array = interaction.get("repeat_lines", [])
	if not first_time and not repeat_lines.is_empty():
		lines = repeat_lines
	var grant_flags: Array = interaction.get("grants_flags", [])
	var granted := _grant_flags(grant_flags)
	_interaction_counts[persistence_id] = count + 1
	_object_states[persistence_id] = {
		"state": "used" if first_time else "repeat",
		"interactions": count + 1,
	}
	var target_kind := String(target.get("kind", "object"))
	var event_type := "npc_talked" if target_kind == "npc" else "object_interacted"
	var opens_room_ref: Variant = null
	var opens_text := String(interaction.get("opens_room_ref", ""))
	if not opens_text.is_empty():
		opens_room_ref = opens_text
	var dialogue_text := String(interaction.get("starts_dialogue_ref", ""))
	var encounter_text := String(interaction.get("starts_encounter_ref", ""))
	var encounter_requested: Dictionary = {}
	if not encounter_text.is_empty():
		var object_encounter_id := _ref_id(encounter_text)
		var object_encounter_state: Dictionary = {}
		if typeof(_encounter_states.get(object_encounter_id, null)) == TYPE_DICTIONARY:
			object_encounter_state = _encounter_states[object_encounter_id]
		var can_trigger := not object_encounter_id.is_empty() and not bool(object_encounter_state.get("cleared", false))
		if can_trigger and first_time == false and bool(object_encounter_state.get("triggered", false)):
			can_trigger = false
		if can_trigger:
			object_encounter_state["triggered"] = true
			object_encounter_state["trigger_ref"] = persistence_id
			if not object_encounter_state.has("cleared"):
				object_encounter_state["cleared"] = false
			_encounter_states[object_encounter_id] = object_encounter_state
			encounter_requested = {
				"encounter_ref": encounter_text,
				"encounter_id": object_encounter_id,
				"target_id": String(target.get("id", "")),
				"source": "object",
				"once": true,
			}
	var reward_ref := ""
	if first_time:
		reward_ref = String(interaction.get("reward_ref", "")).strip_edges()
	var travel_text := String(interaction.get("travel_to", "")).strip_edges()
	var travel_to: Variant = null
	if not travel_text.is_empty():
		travel_to = {"floor_ref": travel_text}
	return Contracts.interaction_result(true, "", {
		"action": String(interaction.get("action", "")),
		"target_id": String(target.get("id", "")),
		"target_ref": String(target.get("ref", "")),
		"target_kind": target_kind,
		"persistence_id": persistence_id,
		"prompt": String(interaction.get("prompt", "")),
		# Этап 7a: привязка объекта к точке хаба (data/hub_locations.json); пусто у обычных объектов.
		"hub_location_id": String(target.get("hub_location_id", "")).strip_edges(),
		"lines": lines.duplicate(),
		"first_time": first_time,
		"grants": {"flags": granted, "reward_ref": reward_ref},
		"opens_room_ref": opens_room_ref,
		"starts_dialogue_ref": dialogue_text if not dialogue_text.is_empty() else null,
		"starts_encounter_ref": encounter_text if not encounter_text.is_empty() else null,
		"encounter_requested": encounter_requested,
		"travel_to": travel_to,
		"save_point": bool(interaction.get("save_point", false)),
		"events": [{
			"type": event_type,
			"id": String(target.get("id", "")),
			"target_ref": String(target.get("ref", "")),
			"persistence_id": persistence_id,
			"action": String(interaction.get("action", "")),
			"first_time": first_time,
			"flags": granted.duplicate(),
		}],
	})

## Ближайший доступный для взаимодействия объект/NPC ({} если вне радиуса).
## Используется HUD-подсказкой и доменной валидацией; детерминированный порядок.
func interactable_in_range() -> Dictionary:
	var room := current_room_model()
	if room.is_empty():
		return {}
	var best := {}
	var best_distance := INF
	for group_key in ["npcs", "objects"]:
		for raw_item in (room.get(group_key, []) as Array):
			var item: Dictionary = raw_item
			var interaction: Dictionary = item.get("interaction", {})
			if interaction.is_empty():
				continue
			var item_position: Vector2 = item.get("position", Vector2.ZERO)
			var distance := _position.distance_to(item_position)
			if distance > INTERACT_RANGE_PX + MOVEMENT_EPSILON:
				continue
			var item_id := String(item.get("id", ""))
			if best.is_empty() or distance < best_distance - MOVEMENT_EPSILON or (absf(distance - best_distance) <= MOVEMENT_EPSILON and item_id < String((best.get("target", {}) as Dictionary).get("id", ""))):
				best = {"target": item, "distance": distance, "target_id": item_id, "target_kind": String(item.get("kind", "object")), "prompt": String(interaction.get("prompt", "")), "persistence_id": String(item.get("persistence_id", ""))}
				best_distance = distance
	return best

## Прямоугольник камеры (640×360 или иной viewport) в границах текущей комнаты.
## Если комната меньше viewport — камера центрирует комнату (letterbox-позиция).
func camera_rect(viewport_size: Vector2 = Vector2(640.0, 360.0)) -> Rect2:
	var room := current_room_model()
	if room.is_empty():
		return Rect2(0.0, 0.0, viewport_size.x, viewport_size.y)
	var bounds: Rect2 = room.get("bounds_px", Rect2(0.0, 0.0, viewport_size.x, viewport_size.y))
	var camera_x := 0.0
	if viewport_size.x >= bounds.size.x:
		camera_x = bounds.position.x - (viewport_size.x - bounds.size.x) * 0.5
	else:
		camera_x = clampf(_position.x - viewport_size.x * 0.5, bounds.position.x, bounds.end.x - viewport_size.x)
	var camera_y := 0.0
	if viewport_size.y >= bounds.size.y:
		camera_y = bounds.position.y - (viewport_size.y - bounds.size.y) * 0.5
	else:
		camera_y = clampf(_position.y - viewport_size.y * 0.5, bounds.position.y, bounds.end.y - viewport_size.y)
	return Rect2(camera_x, camera_y, viewport_size.x, viewport_size.y)

## Восстановление позиции (загрузка сохранения этапа 3 / тесты/отладка):
## проверяет существование комнаты, границы и отсутствие пересечения коллизий.
func restore_position(room_id: String, new_position: Vector2, new_facing: String = "") -> bool:
	var rooms: Dictionary = _model.get("rooms", {})
	if typeof(rooms) != TYPE_DICTIONARY or not rooms.has(room_id):
		return false
	var room: Dictionary = rooms[room_id]
	var bounds: Rect2 = room.get("bounds_px", Rect2())
	var candidate_rect := Rect2(new_position.x - PLAYER_HALF_WIDTH, new_position.y - PLAYER_COLLIDER_SIZE.y, PLAYER_COLLIDER_SIZE.x, PLAYER_COLLIDER_SIZE.y)
	if not bounds.encloses(candidate_rect):
		return false
	for solid in (room.get("solids", []) as Array):
		if candidate_rect.intersects(solid as Rect2):
			return false
	_room_id = room_id
	_position = new_position
	_moving = false
	_last_move = {}
	_visited_rooms[room_id] = true
	_discovered[current_room_ref()] = true
	if not _room_states.has(room_id):
		_room_states[room_id] = {"visited": true, "cleared": false}
	else:
		(_room_states[room_id] as Dictionary)["visited"] = true
	if _facing.is_empty() or not new_facing.is_empty():
		_facing = Contracts.normalize_facing(new_facing)
	return true

func set_flag(flag: String) -> void:
	var normalized := flag.strip_edges()
	if not normalized.is_empty():
		_flags[normalized] = true

# --- Внутренние помощники ---------------------------------------------------------

func _player_rect() -> Rect2:
	return Rect2(_position.x - PLAYER_HALF_WIDTH, _position.y - PLAYER_COLLIDER_SIZE.y, PLAYER_COLLIDER_SIZE.x, PLAYER_COLLIDER_SIZE.y)

func _update_facing(input_x: float, input_y: float) -> void:
	if absf(input_x) <= MOVEMENT_EPSILON and absf(input_y) <= MOVEMENT_EPSILON:
		return
	if absf(input_x) >= absf(input_y):
		_facing = Contracts.FACING_RIGHT if input_x > 0.0 else Contracts.FACING_LEFT
	else:
		_facing = Contracts.FACING_DOWN if input_y > 0.0 else Contracts.FACING_UP

## Разрешает перемещение по одной оси с упором в ближайшее препятствие/границу.
## Ось X: прямоугольник игрока [x-6, x+6] × [y-10, y]; ось Y: [x-6, x+6] × [y-10, y].
func _resolve_axis(delta: float, horizontal: bool, solids: Array, bounds: Rect2) -> float:
	var allowed := delta
	var half_w := PLAYER_HALF_WIDTH
	var collider_h := PLAYER_COLLIDER_SIZE.y
	for raw_solid in solids:
		var solid: Rect2 = raw_solid
		if horizontal:
			# Вертикальное перекрытие прямоугольника игрока с препятствием.
			if not (_position.y - collider_h < solid.end.y - MOVEMENT_EPSILON and _position.y > solid.position.y + MOVEMENT_EPSILON):
				continue
			var rect_left := _position.x - half_w
			var rect_right := _position.x + half_w
			if delta > 0.0 and rect_right <= solid.position.x + MOVEMENT_EPSILON:
				allowed = minf(allowed, solid.position.x - rect_right)
			elif delta < 0.0 and rect_left >= solid.end.x - MOVEMENT_EPSILON:
				allowed = maxf(allowed, solid.end.x - rect_left)
		else:
			if not (_position.x - half_w < solid.end.x - MOVEMENT_EPSILON and _position.x + half_w > solid.position.x + MOVEMENT_EPSILON):
				continue
			var rect_top := _position.y - collider_h
			var rect_bottom := _position.y
			if delta > 0.0 and rect_bottom <= solid.position.y + MOVEMENT_EPSILON:
				allowed = minf(allowed, solid.position.y - rect_bottom)
			elif delta < 0.0 and rect_top >= solid.end.y - MOVEMENT_EPSILON:
				allowed = maxf(allowed, solid.end.y - rect_top)
	# Границы комнаты с учётом коллайдера.
	if horizontal:
		var min_x := bounds.position.x + half_w
		var max_x := bounds.end.x - half_w
		var target_x := clampf(_position.x + allowed, min_x, max_x)
		allowed = target_x - _position.x
	else:
		var min_y := bounds.position.y + collider_h
		var max_y := bounds.end.y
		var target_y := clampf(_position.y + allowed, min_y, max_y)
		allowed = target_y - _position.y
	return allowed

func _as_float(value: Variant) -> float:
	if typeof(value) == TYPE_INT:
		return float(value)
	if typeof(value) == TYPE_FLOAT and is_finite(float(value)):
		return float(value)
	return 0.0

func _ref_id(ref: String) -> String:
	var trimmed := ref.strip_edges()
	if trimmed.is_empty():
		return ""
	var slash := trimmed.rfind("/")
	if slash < 0:
		return trimmed
	return trimmed.substr(slash + 1)
