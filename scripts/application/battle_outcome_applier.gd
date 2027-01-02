extends RefCounted
## BattleOutcomeApplier (этап 4 директивы V2): применение EncounterResult к сессии.
##
## Слой Application. Победа: награды встречи/этажа (`on_victory` flags/reward_ref
## через GameSession.complete_world_encounter → apply_world_reward, однократно),
## флаг floor_cleared, XP/уровни (RpgProgressionService), прогресс миссий
## (battle_victory), события Character Life с event_id (TD-35), попытка встречи
## (attempts, cleared=true). Поражение: без наград/потери героев/смерти; стресс/
## настроение/память (Character Life encounter_defeat), встреча остаётся доступной
## для повтора (cleared=false/triggered=false), расходники списываются.
##
## Идемпотентность: повторный EncounterResult с тем же request_id/result_id в
## сессии → `already_applied` без побочных эффектов; победа уже побеждённой
## встречи (в т.ч. после загрузки сохранения) → `already_cleared` без наград/XP/
## миссий/памяти. Вход не мутируется (нормализуется копией).

const Contracts = preload("res://scripts/domain/combat/encounter_contracts.gd")

const OUTCOME_VICTORY := "victory"
const OUTCOME_DEFEAT := "defeat"

## Применяет EncounterResult. Возвращает сводку:
## {ok, reason, duplicate, outcome, victory, encounter_ref, floor_id, encounter_id,
##  flags, reward, floor_cleared, xp_reward, xp_events, xp_applied, level_ups,
##  xp_skipped, missions, life_events, consumables_spent, attempt, seed, rounds,
##  enemies_defeated, survivors, message, result}
func apply(session, raw_result: Variant) -> Dictionary:
	var validation: Dictionary = Contracts.validate_result(raw_result)
	if not bool(validation.get("ok", false)):
		return _failure(String(validation.get("error", "invalid_result")), {})
	if session == null:
		return _failure("no_session", {})
	var result: Dictionary = Contracts.make_result(raw_result as Dictionary)
	var outcome := String(result.get("outcome", ""))
	if outcome != OUTCOME_VICTORY and outcome != OUTCOME_DEFEAT:
		# retreat/aborted в текущем срезе обрабатываются как поражение без потерь
		# (встреча остаётся для повтора); отдельного исхода-награды нет.
		outcome = OUTCOME_DEFEAT
		result["outcome"] = outcome
		result["victory"] = false
	var encounter_ref := String(result.get("encounter_ref", "")).strip_edges()
	var encounter_id := String(result.get("encounter_id", "")).strip_edges()
	if encounter_id.is_empty():
		encounter_id = encounter_ref.get_file()
	var floor_id := String(result.get("floor_id", "")).strip_edges()
	if floor_id.is_empty():
		var parts := encounter_ref.split("/", true)
		if parts.size() >= 2 and String(parts[0]) == "floors":
			floor_id = String(parts[1])
	var request_id := String(result.get("request_id", "")).strip_edges()
	var attempt := maxi(1, int(result.get("attempt", 1)))
	var result_id := request_id
	if result_id.is_empty():
		result_id = "%s|%s|%d" % [encounter_ref, outcome, attempt]
	if bool(session.is_encounter_result_applied(result_id)):
		var duplicate_summary := _base_summary(result, encounter_ref, floor_id, encounter_id, attempt)
		duplicate_summary["ok"] = false
		duplicate_summary["reason"] = "already_applied"
		duplicate_summary["duplicate"] = true
		duplicate_summary["message"] = "Результат встречи уже применён."
		return duplicate_summary
	# Персистентная защита от повторного применения попытки после загрузки:
	# attempts фиксируется в exploration.encounters[ref] при завершении попытки;
	# результат с attempt <= уже записанного attempts — повтор (для победы
	# сработает already_cleared ниже, для поражения — already_applied).
	var recorded_attempts := int(session.get_encounter_attempts(encounter_ref))
	if recorded_attempts > 0 and attempt <= recorded_attempts and not bool(session.world_encounter_cleared(encounter_ref)):
		var attempt_duplicate := _base_summary(result, encounter_ref, floor_id, encounter_id, attempt)
		attempt_duplicate["ok"] = false
		attempt_duplicate["reason"] = "already_applied"
		attempt_duplicate["duplicate"] = true
		attempt_duplicate["message"] = "Попытка встречи уже обработана."
		return attempt_duplicate
	var model_result: Dictionary = session.load_world_model(floor_id)
	if not bool(model_result.get("ok", false)):
		return _failure("model_unavailable", {"encounter_ref": encounter_ref, "floor_id": floor_id})
	var model: Dictionary = model_result.get("model", {}) if typeof(model_result.get("model", null)) == TYPE_DICTIONARY else {}
	var encounters: Dictionary = model.get("encounters", {}) if typeof(model.get("encounters", null)) == TYPE_DICTIONARY else {}
	var encounter_model: Dictionary = encounters.get(encounter_id, {}) if typeof(encounters.get(encounter_id, null)) == TYPE_DICTIONARY else {}
	if encounter_model.is_empty():
		return _failure("unknown_encounter", {"encounter_ref": encounter_ref, "floor_id": floor_id})
	if not floor_id.is_empty() and encounter_id.is_empty():
		return _failure("unknown_encounter", {"encounter_ref": encounter_ref, "floor_id": floor_id})
	var title := String(result.get("title", encounter_model.get("title", encounter_id))).strip_edges()
	if title.is_empty():
		title = encounter_id
	var floor_number := _floor_number_from_id(floor_id)
	var trigger_ref := String(encounter_model.get("trigger", {}).get("zone_id", "")) if typeof(encounter_model.get("trigger", null)) == TYPE_DICTIONARY else ""
	if outcome == OUTCOME_VICTORY:
		return _apply_victory(session, result, encounter_ref, floor_id, encounter_id, floor_number, title, attempt, result_id, trigger_ref, model, encounter_model)
	return _apply_defeat(session, result, encounter_ref, floor_id, encounter_id, floor_number, title, attempt, result_id, trigger_ref)

func _apply_victory(session, result: Dictionary, encounter_ref: String, floor_id: String, encounter_id: String, floor_number: int, title: String, attempt: int, result_id: String, trigger_ref: String, _model: Dictionary, encounter_model: Dictionary) -> Dictionary:
	var summary := _base_summary(result, encounter_ref, floor_id, encounter_id, attempt)
	summary["outcome"] = OUTCOME_VICTORY
	summary["victory"] = true
	if bool(session.world_encounter_cleared(encounter_ref)):
		var on_victory: Dictionary = encounter_model.get("on_victory", {}) if typeof(encounter_model.get("on_victory", null)) == TYPE_DICTIONARY else {}
		var existing_flags: Array = []
		for raw_flag in on_victory.get("flags", []):
			var flag := String(raw_flag).strip_edges()
			if not flag.is_empty() and not existing_flags.has(flag):
				existing_flags.append(flag)
		if bool(on_victory.get("floor_cleared", false)) and not existing_flags.has("floor_cleared"):
			existing_flags.append("floor_cleared")
		summary["ok"] = false
		summary["reason"] = "already_cleared"
		summary["duplicate"] = true
		summary["flags"] = existing_flags
		summary["floor_cleared"] = bool(on_victory.get("floor_cleared", false))
		summary["message"] = "Встреча уже побеждена."
		summary["result"] = _enrich_result(result, summary)
		return summary
	# 1) Награда/флаги on_victory/encounters_done/cleared — переиспользуем
	#    проверенный путь 2B (complete_world_encounter), идемпотентный по награде.
	var completion: Dictionary = session.complete_world_encounter(encounter_ref)
	if not bool(completion.get("ok", false)):
		var reason := String(completion.get("reason", "encounter_failed"))
		var failed := _base_summary(result, encounter_ref, floor_id, encounter_id, attempt)
		failed["ok"] = false
		failed["reason"] = reason
		failed["message"] = String(completion.get("message", "Не удалось применить последствия встречи."))
		failed["completion"] = completion
		return failed
	var flags: Array = []
	if typeof(completion.get("flags", null)) == TYPE_ARRAY:
		for raw_flag in (completion.get("flags", []) as Array):
			var flag_text := String(raw_flag).strip_edges()
			if not flag_text.is_empty() and not flags.has(flag_text):
				flags.append(flag_text)
	var reward_section: Dictionary = completion.get("reward", {}) if typeof(completion.get("reward", null)) == TYPE_DICTIONARY else {}
	if typeof(reward_section.get("flags", null)) == TYPE_ARRAY:
		for raw_flag in (reward_section.get("flags", []) as Array):
			var reward_flag := String(raw_flag).strip_edges()
			if not reward_flag.is_empty() and not flags.has(reward_flag):
				flags.append(reward_flag)
	var floor_cleared := bool(completion.get("floor_cleared", false))
	if floor_cleared and not flags.has("floor_cleared"):
		session.add_world_flags(["floor_cleared"])
		flags.append("floor_cleared")
	# 2) Расходники, потраченные в бою (независимо от исхода).
	var consumables: Dictionary = session.apply_encounter_consumables(result.get("consumables_used", {}))
	# 3) XP/уровни существующим путём прогрессии.
	var rules: Dictionary = session.get_battle_rules() if session.has_method("get_battle_rules") else {}
	var xp_reward := int(session.battle_result_service.encounter_xp_reward(maxi(1, int(result.get("level", encounter_model.get("level", 1)))), rules))
	var xp_result: Dictionary = session.apply_encounter_xp(xp_reward)
	# 4) Прогресс заданий (battle_victory + достигнутый этаж).
	var missions: Dictionary = session.apply_encounter_mission_event(true, floor_number)
	# 5) События Character Life с event_id (TD-35).
	var event_id := "encounter:%s:battle:win" % encounter_ref
	if attempt > 1:
		event_id += ":%d" % attempt
	var life_events: Dictionary = session.apply_encounter_life_event("encounter_victory", event_id, encounter_ref)
	# 6) Попытка встречи (attempts/cleared в exploration.encounters).
	session.record_encounter_attempt(encounter_ref, attempt, true, trigger_ref)
	session.mark_encounter_result_applied(result_id)
	summary["ok"] = true
	summary["reason"] = ""
	summary["duplicate"] = false
	summary["flags"] = flags
	summary["reward"] = completion.get("reward", {}) if typeof(completion.get("reward", null)) == TYPE_DICTIONARY else {}
	summary["floor_cleared"] = floor_cleared
	summary["xp_reward"] = int(xp_result.get("xp_reward", 0))
	summary["xp_events"] = xp_result.get("xp_events", [])
	summary["xp_applied"] = int(xp_result.get("xp_applied", 0))
	summary["level_ups"] = int(xp_result.get("level_ups", 0))
	summary["xp_skipped"] = bool(xp_result.get("xp_skipped", false))
	summary["missions"] = missions
	summary["life_events"] = life_events
	summary["consumables_spent"] = consumables.get("consumables_spent", [])
	summary["consumables_spent_total"] = int(consumables.get("consumables_spent_total", 0))
	summary["message"] = _victory_message(title, completion, xp_result, floor_cleared)
	summary["result"] = _enrich_result(result, summary)
	_publish_finished(session, summary)
	return summary

func _apply_defeat(session, result: Dictionary, encounter_ref: String, floor_id: String, encounter_id: String, floor_number: int, title: String, attempt: int, result_id: String, trigger_ref: String) -> Dictionary:
	var summary := _base_summary(result, encounter_ref, floor_id, encounter_id, attempt)
	summary["outcome"] = OUTCOME_DEFEAT
	summary["victory"] = false
	if bool(session.world_encounter_cleared(encounter_ref)):
		summary["ok"] = false
		summary["reason"] = "already_cleared"
		summary["duplicate"] = true
		summary["message"] = "Встреча уже побеждена."
		return summary
	# Расходники списываются; наград/XP/флагов/смерти героев нет.
	var consumables: Dictionary = session.apply_encounter_consumables(result.get("consumables_used", {}))
	var missions: Dictionary = session.apply_encounter_mission_event(false, floor_number)
	var event_id := "encounter:%s:battle:lose" % encounter_ref
	if attempt > 1:
		event_id += ":%d" % attempt
	var life_events: Dictionary = session.apply_encounter_life_event("encounter_defeat", event_id, encounter_ref)
	session.record_encounter_attempt(encounter_ref, attempt, false, trigger_ref)
	session.mark_encounter_result_applied(result_id)
	summary["ok"] = true
	summary["reason"] = ""
	summary["duplicate"] = false
	summary["flags"] = []
	summary["reward"] = {}
	summary["floor_cleared"] = false
	summary["xp_reward"] = 0
	summary["xp_events"] = []
	summary["xp_applied"] = 0
	summary["level_ups"] = 0
	summary["xp_skipped"] = false
	summary["missions"] = missions
	summary["life_events"] = life_events
	summary["consumables_spent"] = consumables.get("consumables_spent", [])
	summary["consumables_spent_total"] = int(consumables.get("consumables_spent_total", 0))
	summary["message"] = "Поражение: %s. Отряд отступает — встреча доступна для повтора." % title
	summary["result"] = _enrich_result(result, summary)
	_publish_finished(session, summary)
	return summary

func _base_summary(result: Dictionary, encounter_ref: String, floor_id: String, encounter_id: String, attempt: int) -> Dictionary:
	return {
		"ok": false,
		"reason": "",
		"duplicate": false,
		"outcome": String(result.get("outcome", "")),
		"victory": bool(result.get("victory", false)),
		"request_id": String(result.get("request_id", "")),
		"encounter_ref": encounter_ref,
		"encounter_id": encounter_id,
		"floor_id": floor_id,
		"attempt": attempt,
		"seed": int(result.get("seed", 0)),
		"rounds": int(result.get("rounds", 0)),
		"enemies_defeated": int(result.get("enemies_defeated", 0)),
		"survivors": result.get("survivors", []).duplicate() if typeof(result.get("survivors", [])) == TYPE_ARRAY else [],
		"flags": [],
		"reward": {},
		"floor_cleared": false,
		"xp_reward": 0,
		"xp_events": [],
		"xp_applied": 0,
		"level_ups": 0,
		"xp_skipped": false,
		"missions": {},
		"life_events": {},
		"consumables_spent": [],
		"consumables_spent_total": 0,
		"message": "",
		"result": result.duplicate(true),
	}

func _victory_message(title: String, completion: Dictionary, xp_result: Dictionary, floor_cleared: bool) -> String:
	var parts: Array[String] = []
	parts.append("Победа: %s." % title)
	var reward_message := String(completion.get("message", "")).strip_edges()
	if not reward_message.is_empty():
		parts.append(reward_message)
	var xp_reward := int(xp_result.get("xp_reward", 0))
	if xp_reward > 0:
		if bool(xp_result.get("xp_skipped", false)):
			parts.append("Опыт не начислен: RPG-каталоги недоступны.")
		else:
			var xp_line := "Опыт отряда: +%d (получено героями: %d)." % [xp_reward, int(xp_result.get("xp_applied", 0))]
			var level_ups := int(xp_result.get("level_ups", 0))
			if level_ups > 0:
				xp_line += " Повышений уровня: %d." % level_ups
			parts.append(xp_line)
	if floor_cleared:
		parts.append("Этаж пройден!")
	return " ".join(parts)

func _enrich_result(result: Dictionary, summary: Dictionary) -> Dictionary:
	var enriched: Dictionary = result.duplicate(true)
	enriched["flags"] = (summary.get("flags", []) as Array).duplicate()
	enriched["reward"] = (summary.get("reward", {}) as Dictionary).duplicate(true) if typeof(summary.get("reward", null)) == TYPE_DICTIONARY else {}
	enriched["floor_cleared"] = bool(summary.get("floor_cleared", false))
	enriched["xp_reward"] = int(summary.get("xp_reward", 0))
	enriched["xp_events"] = (summary.get("xp_events", []) as Array).duplicate(true) if typeof(summary.get("xp_events", null)) == TYPE_ARRAY else []
	enriched["level_ups"] = int(summary.get("level_ups", 0))
	enriched["xp_skipped"] = bool(summary.get("xp_skipped", false))
	enriched["missions"] = (summary.get("missions", {}) as Dictionary).duplicate(true) if typeof(summary.get("missions", null)) == TYPE_DICTIONARY else {}
	enriched["life_events"] = (summary.get("life_events", {}) as Dictionary).duplicate(true) if typeof(summary.get("life_events", null)) == TYPE_DICTIONARY else {}
	enriched["message"] = String(summary.get("message", ""))
	return enriched

func _publish_finished(session, summary: Dictionary) -> void:
	var event_bus = session.get("event_bus")
	if event_bus != null and event_bus.has_method("publish"):
		var payload: Dictionary = summary.get("result", {}) if typeof(summary.get("result", null)) == TYPE_DICTIONARY else {}
		if payload.is_empty():
			payload = summary.duplicate(true)
		else:
			payload = (payload as Dictionary).duplicate(true)
			payload["message"] = String(summary.get("message", ""))
			payload["xp_reward"] = int(summary.get("xp_reward", 0))
			payload["life_events"] = (summary.get("life_events", {}) as Dictionary).duplicate(true) if typeof(summary.get("life_events", null)) == TYPE_DICTIONARY else {}
		event_bus.publish("encounter_finished", payload)

func _floor_number_from_id(floor_id: String) -> int:
	var digits := ""
	for index in range(floor_id.length()):
		var ch := floor_id.substr(index, 1)
		if ch >= "0" and ch <= "9":
			digits += ch
		elif not digits.is_empty():
			break
	if digits.is_empty():
		return 1
	var value := int(digits)
	return value if value > 0 else 1

func _failure(code: String, extra: Dictionary) -> Dictionary:
	var result := {
		"ok": false,
		"reason": code,
		"duplicate": false,
		"message": code,
	}
	for key in extra.keys():
		result[key] = extra[key]
	return result
