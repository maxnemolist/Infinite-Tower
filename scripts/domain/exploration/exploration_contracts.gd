extends RefCounted
## Контракты домена Exploration (docs/ARCHITECTURE.md §3.8; этап 2A).
## Чистые функции-построители: без Node/UI/файлов/времени/случайности.
##   MoveIntent          {dx, dy, dt}
##   InteractionResult   {ok, reason, action, grants, opens_room_ref, starts_dialogue_ref, starts_encounter_ref, events, ...}
##   TransitionResult    {ok, to_ref, spawn_id, requires_load, reason}
##   LocationState       {location_ref, current_room_ref, room_states, flags, discovered, ...}

const FACING_DOWN := "down"
const FACING_UP := "up"
const FACING_LEFT := "left"
const FACING_RIGHT := "right"
const FACINGS := [FACING_DOWN, FACING_UP, FACING_LEFT, FACING_RIGHT]

static func normalize_facing(value: String) -> String:
	var facing := value.strip_edges()
	return facing if FACINGS.has(facing) else FACING_DOWN

## MoveIntent: dx/dy — направление/аналоговый ввод (не нормализуется здесь; это делает домен),
## dt — шаг времени в секундах (>= 0).
static func move_intent(dx: float, dy: float, dt: float) -> Dictionary:
	var step_dt := dt if is_finite(dt) and dt > 0.0 else 0.0
	return {"dx": dx if is_finite(dx) else 0.0, "dy": dy if is_finite(dy) else 0.0, "dt": step_dt}

## InteractionResult: единая форма ответа взаимодействия с объектом/NPC.
static func interaction_result(ok: bool, reason: String = "", fields: Dictionary = {}) -> Dictionary:
	var result := {
		"ok": ok,
		"reason": reason,
		"action": "",
		"grants": {},
		"opens_room_ref": null,
		"starts_dialogue_ref": null,
		"starts_encounter_ref": null,
		"encounter_requested": {},
		"travel_to": null,
		"save_point": false,
		"events": [],
		"target_id": "",
		"target_ref": "",
		"target_kind": "",
		"persistence_id": "",
		"prompt": "",
		"lines": [],
		"first_time": false,
	}
	for key in fields.keys():
		result[String(key)] = fields[key]
	return result

## TransitionResult: переход в другую комнату/локацию.
static func transition_result(ok: bool, fields: Dictionary = {}) -> Dictionary:
	var result := {
		"ok": ok,
		"to_ref": "",
		"spawn_id": "",
		"requires_load": false,
		"reason": "",
	}
	for key in fields.keys():
		result[String(key)] = fields[key]
	return result

## LocationState: снимок состояния исследования (совместим с секцией exploration Save v3).
static func location_state(location_ref: String, current_room_ref: String, room_states: Dictionary, flags: Dictionary, discovered: Dictionary) -> Dictionary:
	return {
		"location_ref": location_ref,
		"current_room_ref": current_room_ref,
		"room_states": room_states.duplicate(true),
		"flags": flags.duplicate(true),
		"discovered": discovered.duplicate(true),
	}
