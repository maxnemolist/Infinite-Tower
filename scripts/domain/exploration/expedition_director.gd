extends RefCounted
## ExpeditionDirector / ExplorationAI — чистая детерминированная модель автономной
## экспедиции (этап N1; docs/AUTONOMOUS_EXPEDITION.md). Слой: domain/application
## (без Node/UI/файлов/EditorTime/RNG).
##
## Герой (лидер отряда) сам исследует этаж: выбирает цель по приоритету
## экспедиции (explore_all по умолчанию, seek_treasure, reach_goal, retreat,
## avoid_combat), личности/ценностям/состоянию (Character Life: courage, caution,
## curiosity, duty, fatigue, stress, mood, confidence), состоянию мира (флаги,
## использованные объекты, доступные переходы) и приказам командира. Решения
## детерминированы (без случайности), объяснимы (reason/explanation/scores) и
## публикуются событиями `intent_decided`, `order_refused`,
## `expedition_status_changed` (очередь drain_events()).
##
## Тик — фиксированный шаг (FIXED_DT = 1/60 с): один шаг ExplorationService.step
## или одно взаимодействие. Цикл гарантированно завершается: лимит тактов,
## повторно не используются объекты с interactions>0, недостижимые цели
## помечаются, статусы completed/blocked/withdrawn.

const Nav = preload("res://scripts/domain/exploration/expedition_navigation.gd")

const PRIORITY_EXPLORE := "explore_all"
const PRIORITY_TREASURE := "seek_treasure"
const PRIORITY_GOAL := "reach_goal"
const PRIORITY_RETREAT := "retreat"
const PRIORITY_AVOID := "avoid_combat"
const PRIORITIES := [PRIORITY_EXPLORE, PRIORITY_TREASURE, PRIORITY_GOAL, PRIORITY_RETREAT, PRIORITY_AVOID]
const PRIORITY_CYCLE := [PRIORITY_EXPLORE, PRIORITY_TREASURE, PRIORITY_GOAL, PRIORITY_RETREAT]
const PRIORITY_TITLES := {
	"explore_all": "Исследовать всё",
	"seek_treasure": "К сокровищам",
	"reach_goal": "К цели",
	"retreat": "Отступить",
	"avoid_combat": "Избегать боя",
}

const ORDER_DISARM_TRAPS := "disarm_traps"
const ORDER_ENGAGE_ENCOUNTER := "engage_encounter"
const ORDERS := [ORDER_DISARM_TRAPS, ORDER_ENGAGE_ENCOUNTER]

const STATUS_ACTIVE := "active"
const STATUS_COMPLETED := "completed"
const STATUS_BLOCKED := "blocked"
const STATUS_WITHDRAWN := "withdrawn"

const DEFAULT_MAX_TICKS := 72000
const STUCK_TICKS_LIMIT := 24
const STUCK_REPLANS_LIMIT := 2
# Радиус цели пути для взаимодействия: заметно меньше радиуса interact (40 px),
# чтобы в точке прибытия выбранный объект был ближайшим (без перехвата соседним).
const INTERACT_GOAL_RADIUS := 20.0

const DEFAULT_PERSONALITY := {
	"courage": 50.0, "caution": 50.0, "curiosity": 50.0, "duty": 50.0,
	"pride": 50.0, "patience": 50.0, "empathy": 50.0, "discipline": 50.0,
	"ambition": 50.0, "independence": 50.0,
	"loyalty": 50.0, "justice": 50.0, "security": 50.0, "glory": 50.0,
	"freedom": 50.0, "mutual_aid": 50.0,
	"mood": 50.0, "stress": 15.0, "fatigue": 10.0, "confidence": 50.0,
}

var service = null
var priority := PRIORITY_EXPLORE
var personality: Dictionary = DEFAULT_PERSONALITY.duplicate(true)
var hero_id := ""
var hero_name := "Герой"
var goal_room_id := ""
var retreat_floor_ref := "floors/camp_foothold"
var max_ticks := DEFAULT_MAX_TICKS
var fixed_dt := Nav.FIXED_DT

var _status := STATUS_ACTIVE
var _status_reason := ""
var _decision: Dictionary = {}
var _decision_dirty := true
var _events: Array = []
var _path: Array = []
var _path_index := 0
var _path_room_ref := ""
var _ticks := 0
var _stuck_ticks := 0
var _stuck_retries := 0
var _blocked_targets: Dictionary = {}
var _unreachable: Dictionary = {}
var _failed_encounters: Dictionary = {}
var _active_order := ""
var _order_trap_boost := false
var _order_encounter_boost := false

## Извлекает черты/ценности/состояние из Character Life (hero.life) в плоский
## профиль [0..100]. Отсутствующие поля заменяются значениями по умолчанию.
static func personality_from_life(life: Variant) -> Dictionary:
	var profile: Dictionary = DEFAULT_PERSONALITY.duplicate(true)
	if typeof(life) != TYPE_DICTIONARY:
		return profile
	var life_dict: Dictionary = life
	var raw_personality: Variant = life_dict.get("personality", {})
	if typeof(raw_personality) == TYPE_DICTIONARY:
		var p: Dictionary = raw_personality
		var traits: Variant = p.get("traits", {})
		if typeof(traits) == TYPE_DICTIONARY:
			for key in ["courage", "caution", "pride", "patience", "curiosity", "empathy", "discipline", "ambition", "independence"]:
				if (traits as Dictionary).has(key):
					profile[key] = _clamp100((traits as Dictionary)[key])
		var values: Variant = p.get("values", {})
		if typeof(values) == TYPE_DICTIONARY:
			for key in ["loyalty", "justice", "duty", "freedom", "glory", "security", "mutual_aid"]:
				if (values as Dictionary).has(key):
					profile[key] = _clamp100((values as Dictionary)[key])
	var raw_state: Variant = life_dict.get("state", {})
	if typeof(raw_state) == TYPE_DICTIONARY:
		for key in ["mood", "stress", "fatigue", "confidence"]:
			if (raw_state as Dictionary).has(key):
				profile[key] = _clamp100((raw_state as Dictionary)[key])
	return profile

static func _clamp100(value: Variant) -> float:
	var number := 50.0
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		number = float(value)
	if not is_finite(number):
		return 50.0
	return clampf(number, 0.0, 100.0)

func configure(exploration_service, options: Dictionary = {}) -> void:
	service = exploration_service
	priority = PRIORITY_EXPLORE
	if PRIORITIES.has(String(options.get("priority", ""))):
		priority = String(options.get("priority"))
	personality = DEFAULT_PERSONALITY.duplicate(true)
	if typeof(options.get("life", null)) == TYPE_DICTIONARY:
		personality = personality_from_life(options.get("life"))
	if typeof(options.get("personality", null)) == TYPE_DICTIONARY:
		for raw_key in (options.get("personality") as Dictionary).keys():
			var key := String(raw_key)
			if personality.has(key):
				personality[key] = _clamp100((options.get("personality") as Dictionary)[raw_key])
	hero_id = String(options.get("hero_id", ""))
	hero_name = String(options.get("hero_name", "Герой"))
	goal_room_id = String(options.get("goal_room_id", "")).strip_edges()
	retreat_floor_ref = String(options.get("retreat_floor_ref", "floors/camp_foothold")).strip_edges()
	if retreat_floor_ref.is_empty():
		retreat_floor_ref = "floors/camp_foothold"
	max_ticks = maxi(1, int(options.get("max_ticks", DEFAULT_MAX_TICKS)))
	fixed_dt = float(options.get("fixed_dt", Nav.FIXED_DT))
	if not is_finite(fixed_dt) or fixed_dt <= 0.0:
		fixed_dt = Nav.FIXED_DT
	_status = STATUS_ACTIVE
	_status_reason = ""
	_decision = {}
	_decision_dirty = true
	_events.clear()
	_path = []
	_path_index = 0
	_path_room_ref = ""
	_ticks = 0
	_stuck_ticks = 0
	_stuck_retries = 0
	_blocked_targets.clear()
	_unreachable.clear()
	_failed_encounters.clear()
	_active_order = ""
	_order_trap_boost = false
	_order_encounter_boost = false

# --- Публичные запросы/управление -------------------------------------------------

func current_status() -> String:
	return _status

func status_reason() -> String:
	return _status_reason

func ticks() -> int:
	return _ticks

func current_decision() -> Dictionary:
	return _decision.duplicate(true)

func current_path() -> Array:
	return _path.duplicate()

func priority_title() -> String:
	return String(PRIORITY_TITLES.get(priority, priority))

func personality_snapshot() -> Dictionary:
	return personality.duplicate(true)

func drain_events() -> Array:
	var drained := _events.duplicate(true)
	_events.clear()
	return drained

## Смена приоритета экспедиции (приказ командира). Допускает 5 приоритетов.
func set_priority(value: String) -> bool:
	if not PRIORITIES.has(value):
		return false
	if priority == value:
		return true
	priority = value
	_reset_progress_memory()
	_invalidate("priority_changed")
	_emit("expedition_priority_changed", {"hero_id": hero_id, "priority": priority, "title": priority_title()})
	return true

## Циклическая смена приоритета для UI: explore_all → seek_treasure → reach_goal → retreat.
func cycle_priority() -> String:
	var index := PRIORITY_CYCLE.find(priority)
	var next_value := String(PRIORITY_CYCLE[(index + 1) % PRIORITY_CYCLE.size()]) if index >= 0 else PRIORITY_EXPLORE
	set_priority(next_value)
	return priority

## Приказ командира. Редкий отказ только объяснимый (характер/состояние), без RNG.
## Возвращает {ok, accepted, reason, explanation}.
func issue_order(order_id: String) -> Dictionary:
	var normalized := order_id.strip_edges()
	if not ORDERS.has(normalized):
		var unknown := {"ok": false, "accepted": false, "reason": "unknown_order", "explanation": "Неизвестный приказ: %s" % normalized}
		_emit("order_refused", {"hero_id": hero_id, "hero_name": hero_name, "order_id": normalized, "reason": "unknown_order", "explanation": String(unknown["explanation"])})
		return unknown
	var courage := float(personality.get("courage", 50.0))
	var caution := float(personality.get("caution", 50.0))
	var duty := float(personality.get("duty", 50.0))
	var fatigue := float(personality.get("fatigue", 0.0))
	if normalized == ORDER_DISARM_TRAPS:
		if caution < 30.0 and duty < 45.0:
			var refusal := _refuse_order(normalized, "not_worth_it", "Герой считает обезвреживание ловушек лишней тратой времени (осторожность %d, долг %d)." % [int(caution), int(duty)])
			return refusal
		_reset_order_boosts()
		_active_order = normalized
		_order_trap_boost = true
		_invalidate("order")
		var accepted := {"ok": true, "accepted": true, "reason": "accepted", "explanation": "Герой берётся обезвреживать ловушки (осторожность %d, долг %d)." % [int(caution), int(duty)]}
		_emit("order_accepted", {"hero_id": hero_id, "order_id": normalized, "explanation": String(accepted["explanation"])})
		return accepted
	# ORDER_ENGAGE_ENCOUNTER
	if fatigue >= 85.0:
		return _refuse_order(normalized, "exhausted", "Герой слишком утомлён для боя (усталость %d)." % int(fatigue))
	if courage < 35.0 and caution > 65.0:
		return _refuse_order(normalized, "afraid", "Герой не решается идти в бой: смелость %d, осторожность %d." % [int(courage), int(caution)])
	_reset_order_boosts()
	_active_order = normalized
	_order_encounter_boost = true
	_invalidate("order")
	var ok_result := {"ok": true, "accepted": true, "reason": "accepted", "explanation": "Герой принимает приказ идти на встречу (смелость %d)." % int(courage)}
	_emit("order_accepted", {"hero_id": hero_id, "order_id": normalized, "explanation": String(ok_result["explanation"])})
	return ok_result

func _refuse_order(order_id: String, reason: String, explanation: String) -> Dictionary:
	var result := {"ok": false, "accepted": false, "reason": reason, "explanation": explanation}
	_emit("order_refused", {
		"hero_id": hero_id, "hero_name": hero_name, "order_id": order_id,
		"reason": reason, "explanation": explanation,
		"personality": {"courage": float(personality.get("courage", 50.0)), "caution": float(personality.get("caution", 50.0)), "duty": float(personality.get("duty", 50.0)), "fatigue": float(personality.get("fatigue", 0.0))},
	})
	return result

func clear_order() -> void:
	_reset_order_boosts()
	_invalidate("order_cleared")

func _reset_order_boosts() -> void:
	_active_order = ""
	_order_trap_boost = false
	_order_encounter_boost = false

## Отзыв отряда командиром (кнопка наблюдателя): экспедиция завершается.
func mark_withdrawn(reason: String = "commander_recall") -> void:
	if _status == STATUS_WITHDRAWN:
		return
	_status = STATUS_WITHDRAWN
	_status_reason = reason
	_decision = {}
	_decision_dirty = true
	_path = []
	_emit("expedition_status_changed", {"hero_id": hero_id, "status": _status, "reason": _status_reason})

## Возврат экспедиции в активный режим после отклонённого приложением отзыва
## (например, гейт обучения не выпустил с этажа): статус снова active, путь и
## решение пересчитываются со следующего тика.
func resume_after_refused_withdraw() -> bool:
	if _status != STATUS_WITHDRAWN:
		return false
	_status = STATUS_ACTIVE
	_status_reason = "resumed"
	_decision = {}
	_decision_dirty = true
	_path = []
	_clear_unreachable()
	_emit("expedition_status_changed", {"hero_id": hero_id, "status": _status, "reason": _status_reason})
	return true

## Внешнее изменение мира (возврат из боя, награда/флаг, пауза): пересчитать цель.
func notify_world_changed(reason: String = "") -> void:
	_clear_unreachable()
	_invalidate(reason)

## Итог боя из мира: при поражении встреча не повторяется автоматически (без петли).
func notify_battle_outcome(encounter_id: String, victory: bool) -> void:
	var enc := encounter_id.strip_edges()
	if not enc.is_empty() and not victory:
		_failed_encounters[enc] = true
	_clear_unreachable()
	_invalidate("battle_outcome")

func decision_summary() -> String:
	if _status == STATUS_COMPLETED:
		return "Экспедиция завершена: %s" % _status_reason_text(_status_reason)
	if _status == STATUS_BLOCKED:
		return "Экспедиция остановлена: %s" % _status_reason_text(_status_reason)
	if _status == STATUS_WITHDRAWN:
		return "Отряд отозван: %s" % _status_reason_text(_status_reason)
	if _decision.is_empty():
		return "Выбираю следующую цель…"
	return String(_decision.get("summary", ""))

func _status_reason_text(reason: String) -> String:
	if reason.begins_with("awaiting_flags:"):
		return "жду флаги %s" % reason.substr("awaiting_flags:".length())
	match reason:
		"floor_explored": return "этаж исследован"
		"goal_reached": return "цель достигнута"
		"treasure_collected": return "сокровища собраны"
		"tick_limit": return "лимит тактов"
		"no_reachable_targets": return "нет достижимых целей"
		"encounters_failed": return "встречи не пройдены"
		"no_retreat_exit": return "нет пути отступления"
		"reached_exit": return "достигнут выход с этажа"
		"commander_recall": return "приказ командира"
		"no_service": return "нет модели мира"
		_: return reason if not reason.is_empty() else "нет данных"

# --- Тик ---------------------------------------------------------------------------

## Один фиксированный шаг симуляции. Возвращает
## {ok, status, reason, moved, step_result, interaction, decision, summary, events}.
func tick() -> Dictionary:
	var out := {
		"ok": false, "status": _status, "reason": _status_reason, "moved": false,
		"step_result": {}, "interaction": {}, "decision": _decision.duplicate(true),
		"summary": decision_summary(), "events": [],
	}
	if service == null:
		out["reason"] = "no_service"
		return out
	if _status != STATUS_ACTIVE:
		out["reason"] = _status_reason
		return out
	_ticks += 1
	if _ticks > max_ticks:
		_set_status(STATUS_BLOCKED, "tick_limit")
		out["status"] = _status
		out["reason"] = _status_reason
		out["summary"] = decision_summary()
		out["events"] = drain_events()
		out["decision"] = _decision.duplicate(true)
		return out
	if _decision_dirty or _decision.is_empty():
		_decide()
		if _status != STATUS_ACTIVE or _decision.is_empty():
			out["ok"] = _status == STATUS_ACTIVE
			out["status"] = _status
			out["reason"] = _status_reason
			out["decision"] = _decision.duplicate(true)
			out["summary"] = decision_summary()
			out["events"] = drain_events()
			return out
	var room: Dictionary = service.current_room_model()
	if room.is_empty():
		_set_status(STATUS_BLOCKED, "no_room")
		out["status"] = _status
		out["reason"] = _status_reason
		out["events"] = drain_events()
		return out
	var decision_kind := String(_decision.get("kind", ""))
	if decision_kind == "interact":
		var candidate: Dictionary = service.interactable_in_range()
		if not candidate.is_empty() and String(candidate.get("target_id", "")) == String(_decision.get("target_id", "")):
			var interaction: Dictionary = service.interact()
			out["interaction"] = interaction
			out["ok"] = true
			_handle_interaction_result(interaction)
			out["status"] = _status
			out["reason"] = _status_reason
			out["decision"] = _decision.duplicate(true)
			out["summary"] = decision_summary()
			out["events"] = drain_events()
			return out
	# Путь: перестроить при смене комнаты/пустом пути.
	var room_ref := String(service.current_room_ref())
	if _path.is_empty() or _path_room_ref != room_ref:
		_build_path_for_decision(room)
		if _path.is_empty():
			_mark_decision_unreachable("no_path")
			out["ok"] = true
			out["decision"] = _decision.duplicate(true)
			out["summary"] = decision_summary()
			out["events"] = drain_events()
			return out
	# Продвижение по waypoint-ам.
	var pos: Vector2 = service.position()
	while _path_index < _path.size() and pos.distance_to(_path[_path_index] as Vector2) <= Nav.ARRIVE_EPS:
		_path_index += 1
	if _path_index >= _path.size():
		if decision_kind == "interact":
			# Прибыли к цели пути, но выбранный объект вне радиуса перехвата —
			# цель недостижима (не подменяем её другим объектом вопреки фильтрам
			# приоритета и объяснимости решения).
			_unreachable[String(_decision.get("key", ""))] = true
		elif decision_kind == "trigger" or decision_kind == "exit":
			# Дошли до цели пути, но действие не завершилось (например, выход не
			# сработал) — фиксируем и выбираем заново.
			_blocked_targets[String(_decision.get("key", ""))] = true
		else:
			_unreachable[String(_decision.get("key", ""))] = true
		_invalidate("path_end")
		out["ok"] = true
		out["decision"] = _decision.duplicate(true)
		out["summary"] = decision_summary()
		out["events"] = drain_events()
		return out
	var waypoint: Vector2 = _path[_path_index] as Vector2
	var direction: Vector2 = Nav.move_intent_toward(pos, waypoint, fixed_dt)
	if direction == Vector2.ZERO:
		_path_index += 1
		out["ok"] = true
		return out
	var step_result: Dictionary = service.step({"dx": direction.x, "dy": direction.y, "dt": fixed_dt})
	out["step_result"] = step_result
	out["moved"] = bool(step_result.get("moved", false))
	out["ok"] = bool(step_result.get("ok", false))
	# Застревание: нет движения при попытке идти.
	if float(step_result.get("distance", 0.0)) <= 0.001:
		_stuck_ticks += 1
		if _stuck_ticks >= STUCK_TICKS_LIMIT:
			_handle_stuck(room)
			out["events"] = drain_events()
			out["decision"] = _decision.duplicate(true)
			return out
	else:
		_stuck_ticks = 0
		_stuck_retries = 0
	# Реакция на переходы/триггеры/блокировки.
	var transition: Variant = step_result.get("transition", {})
	if typeof(transition) == TYPE_DICTIONARY and bool((transition as Dictionary).get("ok", false)):
		if bool((transition as Dictionary).get("requires_load", false)):
			_set_status(STATUS_WITHDRAWN, "reached_exit")
		else:
			_path = []
			_path_index = 0
			_path_room_ref = ""
			_invalidate("room_changed")
	elif String(step_result.get("blocked_exit", "")).strip_edges() != "":
		_blocked_targets[String(_decision.get("key", ""))] = true
		_invalidate("blocked_exit")
	var encounter_raw: Variant = step_result.get("encounter_requested", {})
	if typeof(encounter_raw) == TYPE_DICTIONARY and not (encounter_raw as Dictionary).is_empty():
		_invalidate("encounter_triggered")
	out["status"] = _status
	out["reason"] = _status_reason
	out["decision"] = _decision.duplicate(true)
	out["summary"] = decision_summary()
	out["events"] = drain_events()
	return out

func _handle_interaction_result(interaction: Dictionary) -> void:
	var ok := bool(interaction.get("ok", false))
	var target_id := String(interaction.get("target_id", ""))
	if not ok:
		if not target_id.is_empty():
			_blocked_targets[target_id] = true
		var pkey := String(_decision.get("persistence_id", ""))
		if not pkey.is_empty():
			_blocked_targets[pkey] = true
	_unreachable.erase(String(_decision.get("key", "")))
	if priority == PRIORITY_GOAL and ok:
		var goal_flag := _goal_completion_flag()
		if not goal_flag.is_empty() and service != null and service.has_flag(goal_flag):
			_set_status(STATUS_COMPLETED, "goal_reached")
	_decision = {}
	_decision_dirty = true
	_path = []
	_path_index = 0
	_stuck_ticks = 0
	_stuck_retries = 0

func _handle_stuck(room: Dictionary) -> void:
	_stuck_ticks = 0
	if _stuck_retries < STUCK_REPLANS_LIMIT:
		_stuck_retries += 1
		_path = []
		_path_index = 0
		_build_path_for_decision(room)
		if not _path.is_empty():
			return
	_mark_decision_unreachable("stuck")
	_stuck_retries = 0

func _mark_decision_unreachable(_reason: String) -> void:
	var key := String(_decision.get("key", ""))
	if not key.is_empty():
		_unreachable[key] = true
	_invalidate("unreachable")

func _build_path_for_decision(room: Dictionary) -> void:
	_path = []
	_path_index = 0
	_path_room_ref = String(service.current_room_ref())
	if _decision.is_empty():
		return
	var blocked := _avoidance_rects(room)
	if priority == PRIORITY_AVOID and String(_decision.get("item_type", "")) == "trap":
		blocked = _avoidance_rects(room, false)
	var goal_type := String(_decision.get("goal_type", ""))
	if goal_type == "point":
		var target_pos: Vector2 = _decision.get("goal_position", Vector2.ZERO)
		_path = Nav.find_path_to_point(room, service.position(), target_pos, INTERACT_GOAL_RADIUS, blocked)
	elif goal_type == "rect":
		var target_rect: Rect2 = _decision.get("goal_rect", Rect2())
		_path = Nav.find_path_to_rect(room, service.position(), target_rect, blocked)
	_path_index = 0

func _set_status(new_status: String, reason: String) -> void:
	if _status == new_status and _status_reason == reason:
		return
	_status = new_status
	_status_reason = reason
	_decision_dirty = true
	_emit("expedition_status_changed", {"hero_id": hero_id, "status": _status, "reason": _status_reason})

func _invalidate(_reason: String = "") -> void:
	if _decision_dirty and _decision.is_empty():
		return
	_decision_dirty = true
	_path = []
	_path_index = 0
	_stuck_ticks = 0

func _reset_progress_memory() -> void:
	_clear_unreachable()
	_blocked_targets.clear()
	_invalidate("priority_changed")

func _clear_unreachable() -> void:
	_unreachable.clear()
	_path = []
	_path_index = 0

func _emit(event_name: String, payload: Dictionary) -> void:
	_events.append({"event": event_name, "payload": payload.duplicate(true)})

# --- Принятие решений --------------------------------------------------------------

func _decide() -> void:
	_decision_dirty = false
	_decision = {}
	_path = []
	_path_index = 0
	if service == null:
		_set_status(STATUS_BLOCKED, "no_service")
		return
	if _status != STATUS_ACTIVE:
		return
	var model := _model()
	var rooms: Dictionary = model.get("rooms", {}) if typeof(model.get("rooms", null)) == TYPE_DICTIONARY else {}
	var current_room_id := String(service.current_room_id())
	if not rooms.has(current_room_id):
		_set_status(STATUS_BLOCKED, "no_room")
		return
	var room: Dictionary = rooms[current_room_id]
	var flags: Dictionary = service.flags()
	var room_ref := String(service.current_room_ref())
	var blocked := _avoidance_rects(room)
	var avoid_mode := priority == PRIORITY_AVOID
	if priority == PRIORITY_RETREAT:
		_decide_retreat(room, rooms, flags, blocked)
		return
	var goal_room := _resolve_goal_room(rooms)
	var goal_object := {}
	if priority == PRIORITY_GOAL and not goal_room.is_empty() and rooms.has(goal_room):
		goal_object = _pick_goal_object(rooms.get(goal_room, {}) as Dictionary)
	var goal_completion_flag := _goal_completion_flag()
	if priority == PRIORITY_GOAL and not goal_completion_flag.is_empty() and service.has_flag(goal_completion_flag):
		_set_status(STATUS_COMPLETED, "goal_reached")
		return
	var needed_treasure_flags: Dictionary = {}
	if priority == PRIORITY_TREASURE:
		needed_treasure_flags = _needed_treasure_flags(rooms, flags)
		var pending_for_treasure := _global_pending(rooms, flags)
		if int(pending_for_treasure.get("treasures", 0)) == 0:
			_set_status(STATUS_COMPLETED, "treasure_collected")
			return
	var goal_route_next := ""
	var interest_mode := "explore"
	var interest: Dictionary = {}
	if priority == PRIORITY_GOAL:
		if current_room_id == goal_room:
			interest_mode = "goal_room"
		else:
			goal_route_next = _next_room_toward(current_room_id, goal_room, flags)
			if not goal_route_next.is_empty():
				interest_mode = "goal_route"
			else:
				interest_mode = "flags"
				interest = _interest_rooms("flags")
				if interest.is_empty():
					interest_mode = "explore"
					interest = _interest_rooms("explore")
	elif priority == PRIORITY_TREASURE:
		interest_mode = "treasure"
		interest = _interest_rooms("treasure", needed_treasure_flags)
		if interest.is_empty() or _distance_map(current_room_id, interest, flags).is_empty():
			interest_mode = "explore"
			interest = _interest_rooms("explore")
	else:
		interest_mode = "explore"
		interest = _interest_rooms("explore")
	var interest_distances: Dictionary = {}
	if interest_mode == "explore" or interest_mode == "treasure" or interest_mode == "flags":
		interest_distances = _distance_map(current_room_id, interest, flags)
	var needed_goal_flags := _needed_goal_flags(rooms, goal_room, flags)
	var candidates: Array = []
	var locked_flags: Dictionary = {}
	# 1) Интерактивные объекты и NPC текущей комнаты.
	for group in ["objects", "npcs"]:
		var raw_items: Variant = room.get(group, [])
		if typeof(raw_items) != TYPE_ARRAY:
			continue
		for raw_item in (raw_items as Array):
			if typeof(raw_item) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = raw_item
			var availability := _item_availability(item, flags)
			if not bool(availability.get("ok", false)):
				if bool(availability.get("locked", false)):
					for raw_flag in (availability.get("missing_flags", []) as Array):
						locked_flags[String(raw_flag)] = true
				continue
			if priority == PRIORITY_GOAL and interest_mode == "goal_route":
				# В пути к цели не отвлекаемся на второстепенные объекты.
				continue
			if priority == PRIORITY_TREASURE and interest_mode == "treasure":
				# В режиме сокровищ берём только сокровища и объекты-ключи,
				# открывающие доступ к сокровищам (флаги из цепочки requires).
				if not _is_treasure_item(item) and not _flag_granter_for(item, needed_treasure_flags):
					continue
			if priority == PRIORITY_GOAL and interest_mode == "goal_room":
				if not _is_same_item(item, goal_object) and not _flag_granter_for(item, needed_goal_flags):
					continue
			if priority == PRIORITY_GOAL and interest_mode == "flags":
				if not _is_flag_granter(item) and not _flag_granter_for(item, needed_goal_flags):
					continue
			var scored := _score_item(item, goal_object, needed_goal_flags, current_room_id == goal_room)
			if bool(scored.get("skip", false)):
				continue
			var position: Vector2 = item.get("position", Vector2.ZERO) if typeof(item.get("position", Vector2.ZERO)) == TYPE_VECTOR2 else Vector2.ZERO
			var candidate := {
				"kind": "interact",
				"key": "interact|%s" % String(item.get("persistence_id", item.get("id", ""))),
				"item_type": String(item.get("type", "")),
				"score": float(scored.get("score", 0.0)),
				"reason": String(scored.get("reason", "explore_default")),
				"explanation": String(scored.get("explanation", "")),
				"scores": scored.get("scores", {}),
				"target_id": String(item.get("id", "")),
				"target_ref": String(item.get("ref", "")),
				"persistence_id": String(item.get("persistence_id", "")),
				"action": String((item.get("interaction", {}) as Dictionary).get("action", "")),
				"name": String(item.get("name", item.get("id", ""))),
				"label": "взаимодействовать: %s" % String(item.get("name", item.get("id", ""))),
				"goal_type": "point",
				"goal_position": position,
			}
			candidate["summary"] = "%s — %s" % [String(candidate["label"]), _reason_text(String(candidate["reason"]))]
			candidates.append(candidate)
	# 2) Триггеры встреч (если нужно очистить комнату/цель).
	for raw_trigger in (room.get("triggers", []) as Array):
		if typeof(raw_trigger) != TYPE_DICTIONARY:
			continue
		var trigger: Dictionary = raw_trigger
		if String(trigger.get("kind", "")) != "encounter":
			continue
		var encounter_ref := String(trigger.get("ref", ""))
		var encounter_id := _ref_id(encounter_ref)
		if encounter_id.is_empty() or _encounter_cleared(encounter_id) or _failed_encounters.has(encounter_id):
			continue
		if _blocked_targets.has("trigger|%s" % encounter_id) or not _trigger_active(trigger):
			continue
		if avoid_mode or not _should_consider_trigger(interest_mode):
			continue
		var trigger_rect: Rect2 = trigger.get("rect", Rect2()) if typeof(trigger.get("rect", Rect2())) == TYPE_RECT2 else Rect2()
		if trigger_rect.size.x <= 0.0 or trigger_rect.size.y <= 0.0:
			continue
		var courage := float(personality.get("courage", 50.0))
		var trigger_score := 55.0 + (courage - 50.0) * 0.25
		var trigger_reason := "encounter_progress"
		if priority == PRIORITY_GOAL and current_room_id == goal_room:
			trigger_score = 130.0 + (courage - 50.0) * 0.25
			trigger_reason = "goal_encounter"
		if _order_encounter_boost:
			trigger_score += 40.0
			if trigger_reason != "goal_encounter":
				trigger_reason = "order_engage"
		var encounter_title := String((_encounter_model(encounter_id).get("title", encounter_id)))
		var trigger_candidate := {
			"kind": "trigger",
			"key": "trigger|%s" % encounter_id,
			"score": trigger_score,
			"reason": trigger_reason,
			"explanation": "%s (смелость %d, оценка %.1f)" % [_reason_text(trigger_reason), int(courage), trigger_score],
			"scores": {"courage": courage},
			"target_id": encounter_id,
			"target_ref": encounter_ref,
			"encounter_id": encounter_id,
			"name": encounter_title,
			"label": "идти к встрече: %s" % encounter_title,
			"goal_type": "rect",
			"goal_rect": trigger_rect,
		}
		trigger_candidate["summary"] = "%s — %s" % [String(trigger_candidate["label"]), _reason_text(trigger_reason)]
		candidates.append(trigger_candidate)
	# 3) Переходы (выходы) текущей комнаты.
	var exit_blocked_flags := _collect_exit_candidates(room, rooms, current_room_id, flags, interest_mode, interest_distances, goal_route_next, goal_room, candidates)
	for raw_flag in exit_blocked_flags.keys():
		locked_flags[String(raw_flag)] = true
	for raw_flag in needed_goal_flags.keys():
		# Нужные для цели флаги считаются ожидаемыми только если их ещё нет.
		if not flags.has(String(raw_flag)):
			pass
	# Сортировка: счёт по убыванию (округление до 0.001 для транзитивности),
	# затем ключ по возрастанию (детерминизм).
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var score_a := snappedf(float(a.get("score", 0.0)), 0.001)
		var score_b := snappedf(float(b.get("score", 0.0)), 0.001)
		if absf(score_a - score_b) > 1e-9:
			return score_a > score_b
		return String(a.get("key", "")) < String(b.get("key", ""))
	)
	var scores_view := {}
	for cand in candidates:
		scores_view[String(cand.get("key", ""))] = snappedf(float(cand.get("score", 0.0)), 0.01)
	# Приоритет локальным действиям (объекты/триггеры) в текущей комнате;
	# переходы в другие комнаты — только если локальных целей нет/недостижимы.
	var ordered: Array = []
	for pass_exits in [false, true]:
		for raw_cand in candidates:
			var cand: Dictionary = raw_cand
			var is_exit := String(cand.get("kind", "")) == "exit"
			if is_exit != pass_exits:
				continue
			ordered.append(cand)
	for raw_cand2 in ordered:
		var cand2: Dictionary = raw_cand2
		var cand_goals := _path_for_candidate(cand2, room, blocked)
		if cand_goals.is_empty():
			if not avoid_mode:
				_unreachable[String(cand2.get("key", ""))] = true
			continue
		_decision = cand2.duplicate(true)
		# scores — итоговые оценки всех кандидатов (key -> score); score_factors —
		# вклад личности/состояния/приоритета/приказа в выбранное решение.
		_decision["scores"] = scores_view
		_decision["score_factors"] = (cand2.get("scores", {}) as Dictionary).duplicate(true)
		_decision["priority"] = priority
		_decision["hero_id"] = hero_id
		_decision["hero_name"] = hero_name
		_decision["explanation"] = "%s; оценка %.1f; альтернативы: %d" % [String(cand2.get("explanation", "")), float(cand2.get("score", 0.0)), maxi(0, candidates.size() - 1)]
		_path = cand_goals
		_path_index = 0
		_path_room_ref = room_ref
		_stuck_ticks = 0
		_stuck_retries = 0
		_emit("intent_decided", {
			"hero_id": hero_id, "hero_name": hero_name, "priority": priority,
			"decision": _decision.duplicate(true), "summary": decision_summary(),
		})
		return
	# Ничего не выбрано — завершение или объяснимая остановка.
	_finish_without_candidates(rooms, current_room_id, goal_room, goal_object, flags, locked_flags)

func _path_for_candidate(cand: Dictionary, room: Dictionary, blocked_rects: Array) -> Array:
	if String(cand.get("kind", "")) == "interact":
		var target_pos: Vector2 = cand.get("goal_position", Vector2.ZERO)
		var rects := blocked_rects
		if priority == PRIORITY_AVOID and String(cand.get("item_type", "")) == "trap":
			# Ловушка внутри собственной триггерной зоны: разрешаем подход к ней
			# (обезвреживание), но по-прежнему избегаем зон встреч.
			rects = _avoidance_rects(room, false)
		return Nav.find_path_to_point(room, service.position(), target_pos, INTERACT_GOAL_RADIUS, rects)
	var rect: Rect2 = cand.get("goal_rect", Rect2())
	return Nav.find_path_to_rect(room, service.position(), rect, blocked_rects)

func _finish_without_candidates(rooms: Dictionary, current_room_id: String, goal_room: String, goal_object: Dictionary, flags: Dictionary, locked_flags: Dictionary) -> void:
	var pending := _global_pending(rooms, flags)
	if priority == PRIORITY_GOAL:
		if current_room_id == goal_room and not goal_object.is_empty():
			var goal_key := String(goal_object.get("persistence_id", ""))
			if _is_used(goal_key):
				_set_status(STATUS_COMPLETED, "goal_reached")
				return
		if not locked_flags.is_empty():
			_set_status(STATUS_BLOCKED, "awaiting_flags:" + _joined_flags(locked_flags))
		elif not _failed_encounters.is_empty():
			_set_status(STATUS_BLOCKED, "encounters_failed")
		else:
			_set_status(STATUS_BLOCKED, "no_reachable_targets")
		return
	if priority == PRIORITY_TREASURE and int(pending.get("treasures", 0)) == 0:
		_set_status(STATUS_COMPLETED, "treasure_collected")
		return
	if not locked_flags.is_empty():
		_set_status(STATUS_BLOCKED, "awaiting_flags:" + _joined_flags(locked_flags))
		return
	if int(pending.get("objects", 0)) == 0 and int(pending.get("encounters", 0)) == 0 and int(pending.get("unvisited", 0)) == 0:
		_set_status(STATUS_COMPLETED, "floor_explored")
		return
	if not _failed_encounters.is_empty():
		_set_status(STATUS_BLOCKED, "encounters_failed")
		return
	_set_status(STATUS_BLOCKED, "no_reachable_targets")

func _decide_retreat(room: Dictionary, rooms: Dictionary, flags: Dictionary, blocked: Array) -> void:
	var current_room_id := String(service.current_room_id())
	var candidates: Array = []
	for raw_exit in (room.get("exits", []) as Array):
		if typeof(raw_exit) != TYPE_DICTIONARY:
			continue
		var exit: Dictionary = raw_exit
		var to_floor_id := String(exit.get("to_floor_id", exit.get("to_floor_ref", ""))).strip_edges()
		var to_floor_ref := String(exit.get("to_floor_ref", ""))
		var matches_floor := to_floor_ref == retreat_floor_ref or _ref_id(to_floor_ref) == retreat_floor_ref or _ref_id(to_floor_ref) == _ref_id(retreat_floor_ref)
		if to_floor_id.is_empty() and to_floor_ref.is_empty():
			continue
		if not matches_floor and not String(exit.get("to_floor_ref", "")).is_empty():
			# Другой этаж — не наша цель отступления.
			if String(exit.get("to_floor_ref", "")) != retreat_floor_ref:
				continue
		if not _requires_met(exit.get("requires_flags", []) as Array, flags):
			continue
		var exit_rect: Rect2 = exit.get("rect", Rect2()) if typeof(exit.get("rect", Rect2())) == TYPE_RECT2 else Rect2()
		var cand := {
			"kind": "exit", "key": "exit|%s" % String(exit.get("id", "")), "score": 200.0,
			"reason": "retreat", "explanation": "%s: переход «%s» (оценка 200.0)" % [_reason_text("retreat"), String(exit.get("title", exit.get("id", "")))],
			"scores": {}, "target_id": String(exit.get("id", "")), "exit_id": String(exit.get("id", "")),
			"to_floor_ref": String(exit.get("to_floor_ref", "")), "to_room_id": String(exit.get("to_room_id", "")),
			"name": String(exit.get("title", exit.get("id", ""))),
			"label": "отступить к «%s»" % String(exit.get("title", exit.get("id", ""))),
			"goal_type": "rect", "goal_rect": exit_rect,
		}
		cand["summary"] = "%s — %s" % [String(cand["label"]), _reason_text("retreat")]
		candidates.append(cand)
	if candidates.is_empty():
		# Ищем комнату с выходом на нужный этаж и идём к ней.
		var interest: Dictionary = {}
		for raw_room_id in rooms.keys():
			var rid := String(raw_room_id)
			var room_model: Dictionary = rooms[rid]
			for raw_exit in (room_model.get("exits", []) as Array):
				if typeof(raw_exit) != TYPE_DICTIONARY:
					continue
				var exit2: Dictionary = raw_exit
				if String(exit2.get("to_floor_ref", "")) == retreat_floor_ref or _ref_id(String(exit2.get("to_floor_ref", ""))) == _ref_id(retreat_floor_ref):
					interest[rid] = true
					break
		var distances := _distance_map(current_room_id, interest, flags)
		for raw_exit in (room.get("exits", []) as Array):
			if typeof(raw_exit) != TYPE_DICTIONARY:
				continue
			var exit3: Dictionary = raw_exit
			var neighbor := String(exit3.get("to_room_id", ""))
			if neighbor.is_empty() or not rooms.has(neighbor):
				continue
			if not _requires_met(exit3.get("requires_flags", []) as Array, flags):
				continue
			var dist := int(distances.get(neighbor, -1))
			if dist < 0:
				continue
			var score := 120.0 - float(dist) * 12.0
			var rect3: Rect2 = exit3.get("rect", Rect2()) if typeof(exit3.get("rect", Rect2())) == TYPE_RECT2 else Rect2()
			var cand3 := {
				"kind": "exit", "key": "exit|%s" % String(exit3.get("id", "")), "score": score,
				"reason": "retreat", "explanation": "%s: путь к выходу с этажа (оценка %.1f)" % [_reason_text("retreat"), score],
				"scores": {}, "target_id": String(exit3.get("id", "")), "exit_id": String(exit3.get("id", "")),
				"to_floor_ref": String(exit3.get("to_floor_ref", "")), "to_room_id": neighbor,
				"name": String(exit3.get("title", exit3.get("id", ""))),
				"label": "отступить: %s" % String(exit3.get("title", exit3.get("id", ""))),
				"goal_type": "rect", "goal_rect": rect3,
			}
			cand3["summary"] = "%s — %s" % [String(cand3["label"]), _reason_text("retreat")]
			candidates.append(cand3)
	if candidates.is_empty():
		_set_status(STATUS_BLOCKED, "no_retreat_exit")
		return
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var score_a := snappedf(float(a.get("score", 0.0)), 0.001)
		var score_b := snappedf(float(b.get("score", 0.0)), 0.001)
		if absf(score_a - score_b) > 1e-9:
			return score_a > score_b
		return String(a.get("key", "")) < String(b.get("key", ""))
	)
	var scores_view := {}
	for cand in candidates:
		scores_view[String(cand.get("key", ""))] = snappedf(float(cand.get("score", 0.0)), 0.01)
	for raw_cand in candidates:
		var cand: Dictionary = raw_cand
		var path := _path_for_candidate(cand, room, blocked)
		if path.is_empty():
			continue
		_decision = cand.duplicate(true)
		_decision["scores"] = scores_view
		_decision["score_factors"] = {}
		_decision["priority"] = priority
		_decision["hero_id"] = hero_id
		_decision["hero_name"] = hero_name
		_path = path
		_path_index = 0
		_path_room_ref = String(service.current_room_ref())
		_emit("intent_decided", {"hero_id": hero_id, "hero_name": hero_name, "priority": priority, "decision": _decision.duplicate(true), "summary": decision_summary()})
		return
	_set_status(STATUS_BLOCKED, "no_retreat_exit")

func _collect_exit_candidates(room: Dictionary, rooms: Dictionary, current_room_id: String, flags: Dictionary, interest_mode: String, interest_distances: Dictionary, goal_route_next: String, goal_room: String, candidates: Array) -> Dictionary:
	var blocked_flags: Dictionary = {}
	for raw_exit in (room.get("exits", []) as Array):
		if typeof(raw_exit) != TYPE_DICTIONARY:
			continue
		var exit: Dictionary = raw_exit
		var requires: Array = exit.get("requires_flags", []) if typeof(exit.get("requires_flags", [])) == TYPE_ARRAY else []
		var to_room_id := String(exit.get("to_room_id", ""))
		var to_floor_ref := String(exit.get("to_floor_ref", ""))
		if _blocked_targets.has("exit|%s" % String(exit.get("id", ""))):
			continue
		if not _requires_met(requires, flags):
			for raw_flag in requires:
				blocked_flags[String(raw_flag)] = true
			continue
		if to_room_id.is_empty() or not rooms.has(to_room_id):
			continue
		if to_room_id == current_room_id:
			continue
		var score := -INF
		var reason := "route_explore"
		if interest_mode == "goal_route":
			if to_room_id != goal_route_next:
				continue
			score = 150.0
			reason = "route_goal"
		elif interest_mode == "goal_room":
			# Уже в комнате цели: переходы не нужны, только если нет целей.
			continue
		else:
			var dist := int(interest_distances.get(to_room_id, -1))
			if dist < 0:
				continue
			score = 75.0 - float(dist) * 12.0
			if interest_mode == "treasure":
				reason = "route_treasure"
			elif interest_mode == "flags":
				reason = "route_goal_flags"
			else:
				reason = "route_explore"
		if not is_finite(score):
			continue
		var exit_rect: Rect2 = exit.get("rect", Rect2()) if typeof(exit.get("rect", Rect2())) == TYPE_RECT2 else Rect2()
		var cand := {
			"kind": "exit",
			"key": "exit|%s" % String(exit.get("id", "")),
			"score": score,
			"reason": reason,
			"explanation": "%s: переход «%s» (оценка %.1f)" % [_reason_text(reason), String(exit.get("title", exit.get("id", ""))), score],
			"scores": {},
			"target_id": String(exit.get("id", "")),
			"exit_id": String(exit.get("id", "")),
			"to_floor_ref": to_floor_ref,
			"to_room_id": to_room_id,
			"name": String(exit.get("title", exit.get("id", ""))),
			"label": "перейти: %s" % String(exit.get("title", exit.get("id", ""))),
			"goal_type": "rect",
			"goal_rect": exit_rect,
		}
		cand["summary"] = "%s — %s" % [String(cand["label"]), _reason_text(reason)]
		candidates.append(cand)
	return blocked_flags

# --- Скоринг объектов --------------------------------------------------------------

func _item_availability(item: Dictionary, flags: Dictionary) -> Dictionary:
	var interaction: Dictionary = item.get("interaction", {}) if typeof(item.get("interaction", null)) == TYPE_DICTIONARY else {}
	if interaction.is_empty():
		return {"ok": false}
	var persistence_id := String(item.get("persistence_id", "")).strip_edges()
	if persistence_id.is_empty():
		return {"ok": false}
	if _blocked_targets.has(persistence_id) or _unreachable.has("interact|%s" % persistence_id):
		return {"ok": false}
	if _is_used(persistence_id):
		return {"ok": false}
	var grants: Array = interaction.get("grants_flags", []) if typeof(interaction.get("grants_flags", [])) == TYPE_ARRAY else []
	if not grants.is_empty() and _requires_met(grants, flags):
		# Эффект объекта уже достигнут другим путём (флаги установлены).
		return {"ok": false}
	var requires: Array = interaction.get("requires_flags", []) if typeof(interaction.get("requires_flags", [])) == TYPE_ARRAY else []
	if not _requires_met(requires, flags):
		var missing: Array = []
		for raw_flag in requires:
			if not flags.has(String(raw_flag)):
				missing.append(String(raw_flag))
		return {"ok": false, "locked": true, "missing_flags": missing}
	if priority == PRIORITY_AVOID and String(interaction.get("starts_encounter_ref", "")).strip_edges() != "":
		return {"ok": false}
	return {"ok": true}

func _score_item(item: Dictionary, goal_object: Dictionary, needed_goal_flags: Dictionary, in_goal_room: bool) -> Dictionary:
	var interaction: Dictionary = item.get("interaction", {})
	var action := String(interaction.get("action", ""))
	var object_type := String(item.get("type", item.get("npc_kind", "")))
	if String(item.get("kind", "")) == "npc":
		object_type = "npc"
	var is_goal := _is_same_item(item, goal_object)
	var base := 40.0
	var kind_tag := "other"
	if object_type == "trap":
		base = 45.0
		kind_tag = "trap"
	elif object_type == "chest":
		base = 60.0
		kind_tag = "treasure"
	elif object_type == "note":
		base = 50.0
		kind_tag = "lore"
	elif object_type == "mechanism" or object_type == "lever":
		base = 65.0
		kind_tag = "progress"
	elif object_type == "door":
		base = 42.0
		kind_tag = "door"
	elif object_type == "breakable":
		base = 55.0
		kind_tag = "progress"
	elif object_type == "interactable" and bool(interaction.get("save_point", false)):
		base = 40.0
		kind_tag = "rest"
	elif object_type == "npc":
		base = 50.0
		kind_tag = "lore"
	match action:
		"open":
			if String(interaction.get("reward_ref", "")).strip_edges() != "":
				base = maxf(base, 60.0)
				kind_tag = "treasure"
		"read", "inspect", "talk":
			if kind_tag == "other":
				base = 50.0
				kind_tag = "lore"
		"activate", "toggle", "unlock", "pickup", "enter":
			if kind_tag == "other":
				base = 62.0
				kind_tag = "progress"
		"rest":
			base = 40.0
			kind_tag = "rest"
		"break":
			base = 55.0
			kind_tag = "progress"
	if is_goal and priority == PRIORITY_GOAL:
		base = 70.0
		kind_tag = "goal"
	var courage := float(personality.get("courage", 50.0))
	var caution := float(personality.get("caution", 50.0))
	var curiosity := float(personality.get("curiosity", 50.0))
	var duty := float(personality.get("duty", 50.0))
	var fatigue := float(personality.get("fatigue", 10.0))
	var stress := float(personality.get("stress", 15.0))
	var confidence := float(personality.get("confidence", 50.0))
	var score := base
	var reasons: Array = []
	var scores := {"base": base}
	if kind_tag == "lore":
		var curiosity_mod := (curiosity - 50.0) * 0.6
		score += curiosity_mod
		scores["curiosity"] = snappedf(curiosity_mod, 0.01)
		if curiosity_mod >= 0.0:
			reasons.append(["curiosity", curiosity_mod])
		var fatigue_mod := -maxf(0.0, fatigue - 60.0) * 0.3
		score += fatigue_mod
		scores["fatigue"] = snappedf(fatigue_mod, 0.01)
	elif kind_tag == "treasure":
		var curiosity_mod2 := (curiosity - 50.0) * 0.15
		var confidence_mod := (confidence - 50.0) * 0.15
		var caution_mod := -(caution - 50.0) * 0.1
		score += curiosity_mod2 + confidence_mod + caution_mod
		scores["curiosity"] = snappedf(curiosity_mod2, 0.01)
		scores["confidence"] = snappedf(confidence_mod, 0.01)
		scores["caution"] = snappedf(caution_mod, 0.01)
		if curiosity_mod2 > 0.0:
			reasons.append(["curiosity", curiosity_mod2])
		if confidence_mod > 0.0:
			reasons.append(["confidence", confidence_mod])
	elif kind_tag == "progress" or kind_tag == "door":
		var duty_mod := (duty - 50.0) * 0.5
		var fatigue_mod2 := -maxf(0.0, fatigue - 60.0) * 0.4
		score += duty_mod + fatigue_mod2
		scores["duty"] = snappedf(duty_mod, 0.01)
		scores["fatigue"] = snappedf(fatigue_mod2, 0.01)
		if duty_mod > 0.0:
			reasons.append(["duty", duty_mod])
	elif kind_tag == "trap":
		var caution_mod2 := (caution - 50.0) * 0.5
		var duty_mod2 := (duty - 50.0) * 0.2
		var fatigue_mod3 := -maxf(0.0, fatigue - 70.0) * 0.4
		score += caution_mod2 + duty_mod2 + fatigue_mod3
		scores["caution"] = snappedf(caution_mod2, 0.01)
		scores["duty"] = snappedf(duty_mod2, 0.01)
		if caution_mod2 > 0.0:
			reasons.append(["caution", caution_mod2])
	elif kind_tag == "rest":
		var caution_mod3 := (caution - 50.0) * 0.3
		var fatigue_mod4 := maxf(0.0, fatigue - 40.0) * 0.45
		var stress_mod := maxf(0.0, stress - 40.0) * 0.3
		var low_confidence_mod := (50.0 - confidence) * 0.2 if confidence < 50.0 else 0.0
		score += caution_mod3 + fatigue_mod4 + stress_mod + low_confidence_mod
		scores["caution"] = snappedf(caution_mod3, 0.01)
		scores["fatigue"] = snappedf(fatigue_mod4, 0.01)
		scores["stress"] = snappedf(stress_mod, 0.01)
		if fatigue_mod4 > 0.0:
			reasons.append(["rest", fatigue_mod4 + maxf(0.0, stress_mod)])
	elif kind_tag == "goal":
		var duty_mod3 := (duty - 50.0) * 0.5
		var courage_mod := (courage - 50.0) * 0.5
		var confidence_mod2 := (confidence - 50.0) * 0.2
		var fatigue_mod5 := -maxf(0.0, fatigue - 60.0) * 0.4
		var stress_mod2 := -maxf(0.0, stress - 60.0) * 0.3
		score += duty_mod3 + courage_mod + confidence_mod2 + fatigue_mod5 + stress_mod2
		scores["duty"] = snappedf(duty_mod3, 0.01)
		scores["courage"] = snappedf(courage_mod, 0.01)
		scores["confidence"] = snappedf(confidence_mod2, 0.01)
		scores["fatigue"] = snappedf(fatigue_mod5, 0.01)
		if courage_mod > 0.0:
			reasons.append(["courage", courage_mod])
		if duty_mod3 > 0.0:
			reasons.append(["duty", duty_mod3])
	if String(interaction.get("starts_encounter_ref", "")).strip_edges() != "":
		var enc_mod := (courage - 50.0) * 0.4 - (caution - 50.0) * 0.15
		score += enc_mod
		scores["encounter"] = snappedf(enc_mod, 0.01)
		if enc_mod > 0.0:
			reasons.append(["courage", enc_mod])
	# Приоритеты экспедиции.
	match priority:
		PRIORITY_TREASURE:
			if kind_tag == "treasure":
				score += 70.0
				reasons.append(["treasure_priority", 70.0])
				scores["treasure_priority"] = 70.0
			elif kind_tag == "lore":
				score -= 25.0
			elif kind_tag == "progress" or kind_tag == "goal":
				score += 15.0
			elif kind_tag == "trap":
				score -= 15.0
			elif kind_tag == "rest":
				score -= 10.0
		PRIORITY_GOAL:
			var matched_flag := false
			for raw_flag in (interaction.get("grants_flags", []) as Array):
				if needed_goal_flags.has(String(raw_flag)):
					matched_flag = true
					break
			if matched_flag:
				score += 120.0
				reasons.append(["goal_flag", 120.0])
				scores["goal_flag"] = 120.0
			if is_goal and in_goal_room:
				score += 100.0
				reasons.append(["goal_object", 100.0])
				scores["goal_object"] = 100.0
			elif not matched_flag and not (is_goal and in_goal_room):
				score -= 35.0
		PRIORITY_AVOID:
			if kind_tag == "trap":
				score += 25.0
				reasons.append(["avoid_combat", 25.0])
				scores["avoid_combat"] = 25.0
	# Приказы командира.
	if _order_trap_boost and kind_tag == "trap":
		score += 60.0
		reasons.append(["order_disarm_traps", 60.0])
		scores["order_disarm_traps"] = 60.0
	if _order_encounter_boost and String(interaction.get("starts_encounter_ref", "")).strip_edges() != "":
		score += 40.0
		reasons.append(["order_engage", 40.0])
		scores["order_engage"] = 40.0
	var reason_code := "explore_default"
	var best_weight := 0.0
	for raw_reason in reasons:
		var entry: Array = raw_reason
		var weight := float(entry[1])
		if weight > best_weight:
			best_weight = weight
			reason_code = String(entry[0])
	if _status_reason == "" and best_weight <= 0.0:
		if priority == PRIORITY_TREASURE and kind_tag == "treasure":
			reason_code = "treasure_priority"
		elif kind_tag == "goal" and in_goal_room:
			reason_code = "goal_object"
		elif kind_tag == "lore" and curiosity >= 50.0:
			reason_code = "curiosity"
		elif kind_tag == "trap" and caution >= 50.0:
			reason_code = "caution"
		elif kind_tag == "progress" and duty >= 50.0:
			reason_code = "duty"
		else:
			reason_code = "explore_default"
	var explanation := "%s: %s (оценка %.1f)" % [_reason_text(reason_code), String(item.get("name", item.get("id", ""))), score]
	return {"skip": false, "score": score, "reason": reason_code, "explanation": explanation, "scores": scores}

func _reason_text(code: String) -> String:
	match code:
		"curiosity": return "любопытство"
		"low_curiosity": return "сниженное любопытство"
		"treasure_priority": return "приоритет «К сокровищам»"
		"duty": return "чувство долга"
		"caution": return "осторожность"
		"courage": return "смелость"
		"confidence": return "уверенность"
		"rest": return "усталость/осторожность"
		"explore_default": return "исследование"
		"route_explore": return "маршрут: новые комнаты"
		"route_treasure": return "маршрут: к сокровищам"
		"route_goal": return "маршрут: к цели"
		"route_goal_flags": return "маршрут: к механизмам цели"
		"goal_object": return "цель экспедиции"
		"goal_flag": return "флаг для цели"
		"goal_encounter": return "встреча на пути к цели"
		"encounter_progress": return "очистка встречи"
		"retreat": return "отступление"
		"avoid_combat": return "обход боя"
		"order_disarm_traps": return "приказ: обезвредить ловушки"
		"order_engage": return "приказ: идти на встречу"
		_: return code

# --- Мир: комнаты, интерес, маршруты ------------------------------------------------

func _model() -> Dictionary:
	if service == null:
		return {}
	if service.has_method("location_model"):
		var m: Variant = service.location_model()
		if typeof(m) == TYPE_DICTIONARY:
			return m
	return {}

func _rooms() -> Dictionary:
	var model := _model()
	var rooms: Variant = model.get("rooms", {})
	return rooms if typeof(rooms) == TYPE_DICTIONARY else {}

func _encounter_model(encounter_id: String) -> Dictionary:
	if service != null and service.has_method("encounter_model"):
		return service.encounter_model(encounter_id)
	return {}

func _resolve_goal_room(rooms: Dictionary) -> String:
	if not goal_room_id.is_empty() and rooms.has(goal_room_id):
		return goal_room_id
	# По умолчанию — комната с целью этажа (объект, дающий завершение), иначе последняя комната.
	var best_room := ""
	var best_score := -1
	for raw_room_id in rooms.keys():
		var rid := String(raw_room_id)
		var room: Dictionary = rooms[rid]
		for raw_item in (room.get("objects", []) as Array):
			if typeof(raw_item) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = raw_item
			var grants: Array = (item.get("interaction", {}) as Dictionary).get("grants_flags", []) if typeof((item.get("interaction", {}) as Dictionary).get("grants_flags", [])) == TYPE_ARRAY else []
			var entry_score := 0
			for raw_flag in grants:
				if String(raw_flag).contains("completed") or String(raw_flag).contains("cleared"):
					entry_score = 2
					break
			if entry_score == 0:
				var inter_raw: Variant = item.get("interaction", {})
				var inter: Dictionary = inter_raw if typeof(inter_raw) == TYPE_DICTIONARY else {}
				if String(inter.get("reward_ref", "")).strip_edges() != "" and String(item.get("id", "")).contains("seal"):
					entry_score = 1
			if entry_score > best_score:
				best_score = entry_score
				best_room = rid
	if best_room.is_empty():
		var order: Variant = _model().get("room_order", [])
		if typeof(order) == TYPE_ARRAY and not (order as Array).is_empty():
			best_room = String((order as Array)[(order as Array).size() - 1])
	if best_room.is_empty() and not rooms.is_empty():
		var keys: Array = rooms.keys()
		keys.sort()
		best_room = String(keys[keys.size() - 1])
	goal_room_id = best_room
	return best_room

func _goal_completion_flag() -> String:
	var rooms := _rooms()
	var goal_room := goal_room_id
	if goal_room.is_empty() or not rooms.has(goal_room):
		return ""
	var room: Dictionary = rooms[goal_room]
	for raw_item in (room.get("objects", []) as Array):
		if typeof(raw_item) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw_item
		var interaction: Dictionary = item.get("interaction", {}) if typeof(item.get("interaction", null)) == TYPE_DICTIONARY else {}
		for raw_flag in (interaction.get("grants_flags", []) as Array):
			var flag := String(raw_flag)
			if flag.contains("completed"):
				return flag
	return ""

func _pick_goal_object(room: Dictionary) -> Dictionary:
	if room.is_empty():
		return {}
	var best := {}
	var best_rank := -1
	for raw_item in (room.get("objects", []) as Array):
		if typeof(raw_item) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw_item
		var interaction: Dictionary = item.get("interaction", {}) if typeof(item.get("interaction", null)) == TYPE_DICTIONARY else {}
		if interaction.is_empty():
			continue
		var persistence_id := String(item.get("persistence_id", ""))
		if persistence_id.is_empty() or _is_used(persistence_id):
			continue
		var rank := 0
		for raw_flag in (interaction.get("grants_flags", []) as Array):
			if String(raw_flag).contains("completed"):
				rank = 3
				break
		if rank < 3 and String(item.get("id", "")).contains("seal"):
			rank = 2
		if rank < 2 and String(interaction.get("reward_ref", "")).strip_edges() != "":
			rank = 1
		if rank > best_rank:
			best_rank = rank
			best = item
		if best_rank >= 3:
			break
	return best

func _is_same_item(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return false
	return String(a.get("persistence_id", "")) == String(b.get("persistence_id", "")) and not String(a.get("persistence_id", "")).is_empty()

func _is_used(persistence_id: String) -> bool:
	if service == null or persistence_id.is_empty():
		return false
	if service.has_method("object_interaction_count"):
		return int(service.object_interaction_count(persistence_id)) > 0
	var states: Dictionary = service.object_states()
	if not states.has(persistence_id):
		return false
	var entry: Variant = states.get(persistence_id)
	if typeof(entry) != TYPE_DICTIONARY:
		return false
	return int((entry as Dictionary).get("interactions", 0)) > 0

func _requires_met(required_flags: Array, flags: Dictionary) -> bool:
	for raw_flag in required_flags:
		if not flags.has(String(raw_flag)):
			return false
	return true

func _is_treasure_item(item: Dictionary) -> bool:
	var interaction: Dictionary = item.get("interaction", {}) if typeof(item.get("interaction", null)) == TYPE_DICTIONARY else {}
	var object_type := String(item.get("type", ""))
	if object_type == "chest":
		return true
	if String(interaction.get("reward_ref", "")).strip_edges() != "" and String(interaction.get("action", "")) == "open":
		return true
	return false

func _is_flag_granter(item: Dictionary) -> bool:
	var interaction: Dictionary = item.get("interaction", {}) if typeof(item.get("interaction", null)) == TYPE_DICTIONARY else {}
	if String(item.get("type", "")) == "trap":
		return false
	var grants: Array = interaction.get("grants_flags", []) if typeof(interaction.get("grants_flags", [])) == TYPE_ARRAY else []
	return not grants.is_empty()

func _flag_granter_for(item: Dictionary, needed_flags: Dictionary) -> bool:
	if needed_flags.is_empty():
		return false
	var interaction: Dictionary = item.get("interaction", {}) if typeof(item.get("interaction", null)) == TYPE_DICTIONARY else {}
	for raw_flag in (interaction.get("grants_flags", []) as Array):
		if needed_flags.has(String(raw_flag)):
			return true
	return false

func _should_consider_trigger(interest_mode: String) -> bool:
	if _order_encounter_boost:
		return true
	if priority == PRIORITY_GOAL:
		return interest_mode == "goal_room" or interest_mode == "flags" or interest_mode == "explore"
	if priority == PRIORITY_TREASURE:
		return false
	return priority == PRIORITY_EXPLORE

func _encounter_cleared(encounter_id: String) -> bool:
	var states: Dictionary = service.encounter_states()
	if not states.has(encounter_id):
		return false
	var entry: Variant = states.get(encounter_id)
	return typeof(entry) == TYPE_DICTIONARY and bool((entry as Dictionary).get("cleared", false))

func _trigger_active(trigger: Dictionary) -> bool:
	if String(trigger.get("kind", "")) == "story" or String(trigger.get("kind", "")) == "secret":
		return false
	var rect: Variant = trigger.get("rect", null)
	if typeof(rect) != TYPE_RECT2:
		return false
	if (rect as Rect2).size.x <= 0.0 or (rect as Rect2).size.y <= 0.0:
		return false
	var trigger_id := String(trigger.get("id", ""))
	var once := bool(trigger.get("once", true))
	if once and service.trigger_states().has(trigger_id):
		return false
	var skip_flags: Array = trigger.get("skip_if_flags", []) if typeof(trigger.get("skip_if_flags", [])) == TYPE_ARRAY else []
	if _requires_met(skip_flags, service.flags()) and not skip_flags.is_empty():
		return false
	if String(trigger.get("kind", "")) == "encounter":
		var enc_id := _ref_id(String(trigger.get("ref", "")))
		if enc_id.is_empty() or _encounter_cleared(enc_id):
			return false
	return true

const AVOID_RECT_MARGIN := Nav.ARRIVE_EPS + 1.0

func _avoidance_rects(room: Dictionary, include_traps: bool = true) -> Array:
	var avoid_mode := priority == PRIORITY_AVOID
	if not avoid_mode and _failed_encounters.is_empty():
		return []
	var rects: Array = []
	for raw_trigger in (room.get("triggers", []) as Array):
		if typeof(raw_trigger) != TYPE_DICTIONARY:
			continue
		var trigger: Dictionary = raw_trigger
		var kind := String(trigger.get("kind", ""))
		if kind != "encounter" and kind != "trap":
			continue
		if not _trigger_active(trigger):
			continue
		var encounter_id := _ref_id(String(trigger.get("ref", "")))
		if kind == "encounter":
			# Проваленная встреча: обходим её зону при любом приоритете, чтобы
			# поражение не приводило к автоматическому повторному бою.
			if _failed_encounters.has(encounter_id):
				rects.append((trigger.get("rect") as Rect2).grow(AVOID_RECT_MARGIN))
			elif avoid_mode:
				rects.append((trigger.get("rect") as Rect2).grow(AVOID_RECT_MARGIN))
		elif avoid_mode and include_traps:
			# Зазор: достижение waypoint допускает отклонение ARRIVE_EPS, а
			# срабатывание триггера проверяется точным пересечением коллайдера.
			rects.append((trigger.get("rect") as Rect2).grow(AVOID_RECT_MARGIN))
	return rects

## Флаги, необходимые для доступа к оставшимся сокровищам (цепочка requires
## переходов/объектов-ключей); используется фильтром seek_treasure.
func _needed_treasure_flags(rooms: Dictionary, flags: Dictionary) -> Dictionary:
	var needed: Dictionary = {}
	var treasure_rooms: Dictionary = {}
	for raw_room_id in rooms.keys():
		var rid := String(raw_room_id)
		var room: Dictionary = rooms[rid]
		for raw_item in (room.get("objects", []) as Array):
			if typeof(raw_item) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = raw_item
			if not _is_treasure_item(item):
				continue
			var persistence_id := String(item.get("persistence_id", ""))
			if persistence_id.is_empty() or _is_used(persistence_id):
				continue
			treasure_rooms[rid] = true
			var interaction: Dictionary = item.get("interaction", {}) if typeof(item.get("interaction", null)) == TYPE_DICTIONARY else {}
			for raw_flag in (interaction.get("requires_flags", []) as Array):
				if not flags.has(String(raw_flag)):
					needed[String(raw_flag)] = true
	# Обратная достижимость: флаги переходов на пути к комнатам с сокровищами.
	var changed := true
	var route_rooms := treasure_rooms.duplicate(true)
	var guard := 0
	while changed and guard < 64:
		changed = false
		guard += 1
		for raw_room_id2 in rooms.keys():
			var rid2 := String(raw_room_id2)
			var room2: Dictionary = rooms[rid2]
			for raw_exit in (room2.get("exits", []) as Array):
				if typeof(raw_exit) != TYPE_DICTIONARY:
					continue
				var exit: Dictionary = raw_exit
				var to_room := String(exit.get("to_room_id", ""))
				if to_room.is_empty() or not route_rooms.has(to_room):
					continue
				for raw_flag2 in (exit.get("requires_flags", []) as Array):
					if not flags.has(String(raw_flag2)) and not needed.has(String(raw_flag2)):
						needed[String(raw_flag2)] = true
						changed = true
				if not route_rooms.has(rid2):
					route_rooms[rid2] = true
					changed = true
	# Замыкание: объектам-ключам тоже могут требоваться флаги.
	var flags_changed := true
	var guard2 := 0
	while flags_changed and guard2 < 64:
		flags_changed = false
		guard2 += 1
		for raw_room_id3 in rooms.keys():
			var room3: Dictionary = rooms[String(raw_room_id3)]
			for raw_item2 in (room3.get("objects", []) as Array):
				if typeof(raw_item2) != TYPE_DICTIONARY:
					continue
				var item2: Dictionary = raw_item2
				if String(item2.get("type", "")) == "trap":
					continue
				var interaction2: Dictionary = item2.get("interaction", {}) if typeof(item2.get("interaction", null)) == TYPE_DICTIONARY else {}
				var grants: Array = interaction2.get("grants_flags", []) if typeof(interaction2.get("grants_flags", [])) == TYPE_ARRAY else []
				var grants_needed := false
				for raw_flag3 in grants:
					if needed.has(String(raw_flag3)):
						grants_needed = true
						break
				if not grants_needed:
					continue
				for raw_flag4 in (interaction2.get("requires_flags", []) as Array):
					if not flags.has(String(raw_flag4)) and not needed.has(String(raw_flag4)):
						needed[String(raw_flag4)] = true
						flags_changed = true
	return needed

func _interest_rooms(mode: String, needed_flags: Dictionary = {}) -> Dictionary:
	var rooms := _rooms()
	var flags: Dictionary = service.flags()
	var visited := {}
	for raw_id in service.visited_rooms():
		visited[String(raw_id)] = true
	var interest: Dictionary = {}
	for raw_room_id in rooms.keys():
		var rid := String(raw_room_id)
		var room: Dictionary = rooms[rid]
		if mode == "explore":
			if not visited.has(rid):
				interest[rid] = true
				continue
			if _room_pending_objects(room, flags, "any") > 0:
				interest[rid] = true
				continue
			if _room_pending_encounters(room) > 0:
				interest[rid] = true
		elif mode == "treasure":
			if _room_pending_objects(room, flags, "treasure", needed_flags) > 0:
				interest[rid] = true
		elif mode == "flags":
			if _room_pending_objects(room, flags, "flag_granter") > 0:
				interest[rid] = true
	return interest

func _room_pending_objects(room: Dictionary, flags: Dictionary, mode: String, needed_flags: Dictionary = {}) -> int:
	var count := 0
	for group in ["objects", "npcs"]:
		var raw_items: Variant = room.get(group, [])
		if typeof(raw_items) != TYPE_ARRAY:
			continue
		for raw_item in (raw_items as Array):
			if typeof(raw_item) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = raw_item
			var interaction: Dictionary = item.get("interaction", {}) if typeof(item.get("interaction", null)) == TYPE_DICTIONARY else {}
			var persistence_id := String(item.get("persistence_id", ""))
			if interaction.is_empty() or persistence_id.is_empty() or _is_used(persistence_id):
				continue
			var grants: Array = interaction.get("grants_flags", []) if typeof(interaction.get("grants_flags", [])) == TYPE_ARRAY else []
			if not grants.is_empty() and _requires_met(grants, flags):
				continue
			var requires: Array = interaction.get("requires_flags", []) if typeof(interaction.get("requires_flags", [])) == TYPE_ARRAY else []
			if not _requires_met(requires, flags):
				# Заблокированные до получения флагов объекты не создают интерес
				# комнаты (иначе директор «караулил» бы недоступную цель).
				continue
			if mode == "treasure":
				if not _is_treasure_item(item) and not _flag_granter_for(item, needed_flags):
					continue
			if mode == "flag_granter" and not _is_flag_granter(item):
				continue
			if mode == "any" and priority == PRIORITY_AVOID and String(interaction.get("starts_encounter_ref", "")).strip_edges() != "":
				continue
			count += 1
	return count

func _room_pending_encounters(room: Dictionary) -> int:
	var count := 0
	for raw_trigger in (room.get("triggers", []) as Array):
		if typeof(raw_trigger) != TYPE_DICTIONARY:
			continue
		var trigger: Dictionary = raw_trigger
		if String(trigger.get("kind", "")) != "encounter":
			continue
		var enc_id := _ref_id(String(trigger.get("ref", "")))
		if enc_id.is_empty() or _failed_encounters.has(enc_id):
			continue
		if not _trigger_active(trigger):
			continue
		count += 1
	return count

func _global_pending(rooms: Dictionary, flags: Dictionary) -> Dictionary:
	var visited := {}
	for raw_id in service.visited_rooms():
		visited[String(raw_id)] = true
	var pending_objects := 0
	var pending_treasures := 0
	var pending_encounters := 0
	var unvisited := 0
	for raw_room_id in rooms.keys():
		var rid := String(raw_room_id)
		var room: Dictionary = rooms[rid]
		if not visited.has(rid):
			unvisited += 1
		pending_objects += _room_pending_objects(room, flags, "any")
		pending_treasures += _room_pending_objects(room, flags, "treasure")
		pending_encounters += _room_pending_encounters(room)
	return {"objects": pending_objects, "treasures": pending_treasures, "encounters": pending_encounters, "unvisited": unvisited}

func _needed_goal_flags(rooms: Dictionary, goal_room: String, flags: Dictionary) -> Dictionary:
	var needed: Dictionary = {}
	if goal_room.is_empty() or not rooms.has(goal_room):
		return needed
	# Флаги, которые требуются для цели/переходов и ещё не установлены.
	var goal_room_model: Dictionary = rooms[goal_room]
	for raw_item in (goal_room_model.get("objects", []) as Array):
		if typeof(raw_item) != TYPE_DICTIONARY:
			continue
		var interaction: Dictionary = (raw_item as Dictionary).get("interaction", {}) if typeof((raw_item as Dictionary).get("interaction", null)) == TYPE_DICTIONARY else {}
		var requires: Array = interaction.get("requires_flags", []) if typeof(interaction.get("requires_flags", [])) == TYPE_ARRAY else []
		for raw_flag in requires:
			if not flags.has(String(raw_flag)):
				needed[String(raw_flag)] = true
	for raw_room_id in rooms.keys():
		var room: Dictionary = rooms[String(raw_room_id)]
		for raw_exit in (room.get("exits", []) as Array):
			if typeof(raw_exit) != TYPE_DICTIONARY:
				continue
			var exit: Dictionary = raw_exit
			if String(exit.get("to_room_id", "")) != goal_room:
				continue
			for raw_flag2 in (exit.get("requires_flags", []) as Array):
				if not flags.has(String(raw_flag2)):
					needed[String(raw_flag2)] = true
	return needed

func _usable_adjacency(flags: Dictionary) -> Dictionary:
	var rooms := _rooms()
	var adjacency: Dictionary = {}
	var reverse: Dictionary = {}
	for raw_room_id in rooms.keys():
		var rid := String(raw_room_id)
		adjacency[rid] = []
		if not reverse.has(rid):
			reverse[rid] = []
	for raw_room_id in rooms.keys():
		var rid := String(raw_room_id)
		var room: Dictionary = rooms[rid]
		for raw_exit in (room.get("exits", []) as Array):
			if typeof(raw_exit) != TYPE_DICTIONARY:
				continue
			var exit: Dictionary = raw_exit
			var neighbor := String(exit.get("to_room_id", ""))
			if neighbor.is_empty() or not rooms.has(neighbor):
				continue
			var requires: Array = exit.get("requires_flags", []) if typeof(exit.get("requires_flags", [])) == TYPE_ARRAY else []
			if not _requires_met(requires, flags):
				continue
			(adjacency[rid] as Array).append(neighbor)
			(reverse[neighbor] as Array).append(rid)
	return {"forward": adjacency, "reverse": reverse}

## Мультиисточниковый BFS по обратному графу: расстояние (в комнатах) от каждой
## комнаты до ближайшей интересной комнаты. Детерминированно (сортировка ключей).
func _distance_map(start_room: String, interest: Dictionary, flags: Dictionary) -> Dictionary:
	var graph := _usable_adjacency(flags)
	var reverse: Dictionary = graph.get("reverse", {})
	var distances: Dictionary = {}
	var queue: Array = []
	var sources: Array = interest.keys()
	sources.sort()
	for raw_source in sources:
		var source := String(raw_source)
		if not reverse.has(source):
			continue
		distances[source] = 0
		queue.append(source)
	var head := 0
	while head < queue.size():
		var current := String(queue[head])
		head += 1
		var current_dist := int(distances.get(current, 0))
		var parents: Array = reverse.get(current, [])
		for raw_parent in parents:
			var parent := String(raw_parent)
			if distances.has(parent):
				continue
			distances[parent] = current_dist + 1
			queue.append(parent)
	if start_room != "" and not distances.has(start_room):
		return {}
	return distances

func _next_room_toward(from_room: String, target_room: String, flags: Dictionary) -> String:
	if from_room == target_room or target_room.is_empty():
		return ""
	var graph := _usable_adjacency(flags)
	var forward: Dictionary = graph.get("forward", {})
	var visited: Dictionary = {from_room: true}
	var queue: Array = [from_room]
	var parent: Dictionary = {}
	var head := 0
	var found := false
	while head < queue.size():
		var current := String(queue[head])
		head += 1
		if current == target_room:
			found = true
			break
		var neighbors: Array = forward.get(current, [])
		for raw_neighbor in neighbors:
			var neighbor := String(raw_neighbor)
			if visited.has(neighbor):
				continue
			visited[neighbor] = true
			parent[neighbor] = current
			queue.append(neighbor)
	if not found:
		return ""
	var cursor := target_room
	var guard := 0
	while parent.has(cursor) and String(parent[cursor]) != from_room and guard < 256:
		cursor = String(parent[cursor])
		guard += 1
	if String(parent.get(cursor, "")) != from_room:
		return ""
	return cursor

func _joined_flags(flags: Dictionary) -> String:
	var list: Array = flags.keys()
	list.sort()
	return ",".join(list)

func _ref_id(ref: String) -> String:
	var trimmed := ref.strip_edges()
	if trimmed.is_empty():
		return ""
	var slash := trimmed.rfind("/")
	if slash < 0:
		return trimmed
	return trimmed.substr(slash + 1)
