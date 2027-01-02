extends RefCounted
## FloorRunAutoReport — быстрый детерминированный автоотчёт по уже пройденному
## этажу (этап N3b / V2.1; docs/FLOOR_RUNS.md §5).
##
## Запускает ПОЛНОЦЕННЫЙ повторный забег headless (без UI/рендера): сброс забега
## (session.begin_or_resume_floor_run) → ExplorationService + ExpeditionDirector
## (exploration-часть, как в live-наблюдателе) → встречи решаются существующим
## боевым расчётом (BattleManager + EncounterBuilder/EncounterContracts) →
## BattleOutcomeApplier/session.apply_encounter_result (награды/XP/миссии/Character
## Life/расходники) → награды через session.apply_world_reward (те же правила
## повтора/уникальных предметов) → финализация забега/звёзды/мета.
##
## Детерминизм: никаких Time/randi/UI; seed забега = SeedPolicy.floor_run_seed_for,
## seed встреч = существующий encounter_seed_for(world_seed, ref, salt, attempt);
## одинаковое состояние сессии и world_seed → одинаковый отчёт и состояние.
## Ограничения: floor_001 проходит AI-наблюдатель (без ручного ввода); при
## поражении/отзыве/блокировке забег прерывается без наград за прохождение и без
## постоянной потери героев (правила этапа 4/N1).

const BattleManager = preload("res://scripts/combat/battle_manager.gd")
const ExpeditionDirector = preload("res://scripts/domain/exploration/expedition_director.gd")
const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")
const EncounterContracts = preload("res://scripts/domain/combat/encounter_contracts.gd")
const FloorRunRules = preload("res://scripts/domain/exploration/floor_run_rules.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const MAX_BATTLE_ADVANCE_STEPS := 4000
const MIN_ADVANCE_DELTA := 0.05

## Выполняет автоотчёт. Возвращает {ok, reason, message, report, run_result}.
## ok=false — автоотчёт недоступен (этаж не пройден / активный забег / ошибка контента).
func run(session, floor_id: String) -> Dictionary:
	if session == null or not session.has_method("apply_world_reward"):
		return {"ok": false, "reason": "no_session", "message": "Сессия недоступна.", "report": {}, "run_result": {}}
	var normalized := floor_id.strip_edges()
	if normalized.is_empty():
		return {"ok": false, "reason": "bad_floor_id", "message": "Не указан этаж.", "report": {}, "run_result": {}}
	var access: Dictionary = session.get_floor_access(normalized)
	if not bool(access.get("allowed", true)):
		return {"ok": false, "reason": "floor_locked", "message": String(access.get("message", "Этаж недоступен.")), "report": {}, "run_result": {}}
	var model_result: Dictionary = session.load_world_model(normalized)
	if not bool(model_result.get("ok", false)) or typeof(model_result.get("model", null)) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "model_unavailable", "message": "Контент этажа недоступен.", "report": {}, "run_result": {}}
	var model: Dictionary = model_result.get("model", {})
	if not FloorRunRules.is_tower_floor(normalized, model):
		return {"ok": false, "reason": "not_tower_floor", "message": "Автоотчёт доступен только для этажей Башни.", "report": {}, "run_result": {}}
	if not session.get_active_floor_run().is_empty():
		return {"ok": false, "reason": "active_run", "message": "Есть незавершённый забег — сначала продолжите или отзовите отряд.", "report": {}, "run_result": {}}
	var entry_before: Dictionary = session.get_floor_progress_entry(normalized)
	if not bool(entry_before.get("first_clear", false)):
		return {"ok": false, "reason": "first_clear_required", "message": "Быстрый отчёт доступен только для уже пройденного этажа.", "report": {}, "run_result": {}}
	# Снимок «до» для дельт отчёта.
	var gold_before := int(session.gold)
	var seals_before := int(session.zov_seals)
	var xp_before := _total_hero_xp(session)
	var sparks_before := _total_sparks(session)
	var runs_config: Dictionary = session._floor_runs_config()
	var max_ticks := maxi(100, int(runs_config.get("auto_report_max_ticks", 90000)))
	# Новый повторный забег: сброс состояния этажа (мета сохраняется).
	var begin: Dictionary = session.begin_or_resume_floor_run(normalized, model)
	if not bool(begin.get("ok", false)) or String(begin.get("action", "")) != "started":
		return {"ok": false, "reason": "run_start_failed", "message": "Не удалось начать забег.", "report": {}, "run_result": begin}
	var run_id := int(begin.get("run_id", 0))
	var run_seed := SeedPolicy.floor_run_seed_for(int(session.world_seed), normalized, run_id)
	var service = ExplorationService.new()
	if not service.configure(model.duplicate(true)):
		session.abort_floor_run(normalized, "auto_report_service_failed")
		return {"ok": false, "reason": "service_failed", "message": "Не удалось открыть этаж.", "report": {}, "run_result": {}}
	var restored: Dictionary = session.restore_exploration_into_service(service, normalized, "")
	if not bool(restored.get("ok", false)) or service.current_room_id().is_empty():
		session.abort_floor_run(normalized, "auto_report_restore_failed")
		return {"ok": false, "reason": "restore_failed", "message": "Не удалось восстановить вход этажа.", "report": {}, "run_result": {}}
	# Ведущий герой — как в live-наблюдателе (первый герой отряда).
	var hero_id := ""
	var hero_name := "Герой"
	var hero_life: Dictionary = {}
	if not session.heroes.is_empty() and typeof(session.heroes[0]) == TYPE_DICTIONARY:
		var hero: Dictionary = session.heroes[0]
		hero_id = String(hero.get("id", "")).strip_edges()
		hero_name = String(hero.get("name", "Герой")).strip_edges()
		if hero_name.is_empty():
			hero_name = "Герой"
		if typeof(hero.get("life", null)) == TYPE_DICTIONARY:
			hero_life = hero.get("life", {})
	var director = ExpeditionDirector.new()
	director.configure(service, {
		"priority": "explore_all",
		"hero_id": hero_id,
		"hero_name": hero_name,
		"life": hero_life,
		"max_ticks": max_ticks
	})
	var battle_log: Array = []
	var steps := 0
	var left_floor := false
	var finalized_during_run := false
	var finalize_result: Dictionary = {}
	while director.current_status() == "active" and steps < max_ticks:
		var tick_result: Dictionary = director.tick()
		steps += 1
		var step_result: Variant = tick_result.get("step_result", {})
		if typeof(step_result) == TYPE_DICTIONARY and not (step_result as Dictionary).is_empty():
			var step: Dictionary = step_result
			var transition: Variant = step.get("transition", {})
			if typeof(transition) == TYPE_DICTIONARY and bool((transition as Dictionary).get("ok", false)) and bool((transition as Dictionary).get("requires_load", false)):
				left_floor = true
				break
			var encounter_payload: Variant = step.get("encounter_requested", {})
			if typeof(encounter_payload) == TYPE_DICTIONARY and not (encounter_payload as Dictionary).is_empty():
				_simulate_encounter(session, service, director, normalized, encounter_payload as Dictionary, battle_log)
		var interaction_raw: Variant = tick_result.get("interaction", {})
		if typeof(interaction_raw) == TYPE_DICTIONARY and not (interaction_raw as Dictionary).is_empty():
			_handle_interaction(session, service, normalized, interaction_raw as Dictionary, battle_log)
		# Дешёвая проверка завершения (без нормализации меты на каждом тике):
		# финализация этажа снимает маркер активного забега.
		if not session.has_active_floor_run(normalized):
			finalized_during_run = true
			var progress_now: Dictionary = session.get_floor_progress_entry(normalized)
			var last_run_now: Dictionary = progress_now.get("last_run", {}) if typeof(progress_now.get("last_run", null)) == TYPE_DICTIONARY else {}
			finalize_result = {
				"ok": true,
				"floor_id": normalized,
				"run_id": run_id,
				"stars": int(last_run_now.get("stars", 0)),
				"best_stars": int(progress_now.get("best_stars", 0)),
				"clears": int(progress_now.get("clears", 0)),
				"first_clear_run": false
			}
			break
	# Синхронизация состояния домена в сессию (как autosave/live).
	_capture(session, service, normalized)
	var cleared := finalized_during_run
	var abort_reason := ""
	if not cleared:
		if left_floor:
			abort_reason = "left_floor"
		elif director.current_status() == "blocked":
			abort_reason = "blocked:" + director.status_reason()
		elif director.current_status() == "withdrawn":
			abort_reason = "withdrawn"
		elif steps >= max_ticks:
			abort_reason = "tick_limit"
		else:
			abort_reason = "not_completed:" + director.status_reason()
		session.abort_floor_run(normalized, "auto_report_" + abort_reason)
		_capture(session, service, normalized)
	var breakdown: Dictionary = session.compute_floor_stars(normalized)
	var meta_after: Dictionary = session.get_floor_progress_entry(normalized)
	var stars := int(breakdown.get("stars", 0))
	if cleared:
		stars = int(finalize_result.get("stars", stars))
	else:
		stars = 0
	var wins := 0
	var losses := 0
	for raw_entry in battle_log:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		if bool((raw_entry as Dictionary).get("victory", false)):
			wins += 1
		else:
			losses += 1
	var gold_delta := maxi(0, int(session.gold) - gold_before)
	var seals_delta := maxi(0, int(session.zov_seals) - seals_before)
	var xp_delta := maxi(0, _total_hero_xp(session) - xp_before)
	var sparks_delta := maxi(0, _total_sparks(session) - sparks_before)
	var chests_opened := int(breakdown.get("chests_opened", 0))
	var chests_total := int(breakdown.get("chests_total", 0))
	var rooms_visited := (breakdown.get("visited_rooms", []) as Array).size() if typeof(breakdown.get("visited_rooms", null)) == TYPE_ARRAY else 0
	if rooms_visited == 0:
		rooms_visited = FloorRunRules.visited_rooms_from_exploration(normalized, session.get_exploration_state()).size()
	var report := {
		"floor_id": normalized,
		"floor_name": String(model.get("name", normalized)).strip_edges(),
		"mode": "auto",
		"run_id": run_id,
		"stars": clampi(stars, 0, 3),
		"best_stars": int(meta_after.get("best_stars", 0)),
		"first_clear": false,
		"cleared": cleared,
		"repeat": true,
		"run_seed": run_seed,
		"rooms_visited": rooms_visited,
		"chests_opened": chests_opened,
		"chests_total": chests_total,
		"encounters_won": wins,
		"encounters_lost": losses,
		"steps": steps,
		"gold_delta": gold_delta,
		"seals_delta": seals_delta,
		"xp_delta": xp_delta,
		"sparks_delta": sparks_delta,
		"result": "completed" if cleared else "failed",
		"summary_text": ""
	}
	report["summary_text"] = build_summary_text(report, abort_reason)
	session.set_last_floor_report(report)
	var run_result := {
		"ok": true,
		"floor_id": normalized,
		"run_id": run_id,
		"run_seed": run_seed,
		"cleared": cleared,
		"stars": int(report["stars"]),
		"best_stars": int(report["best_stars"]),
		"clears": int(meta_after.get("clears", 0)),
		"steps": steps,
		"abort_reason": abort_reason,
		"director_status": director.current_status(),
		"director_reason": director.status_reason(),
		"battles": battle_log.duplicate(true)
	}
	return {"ok": true, "reason": "", "message": String(report["summary_text"]), "report": report, "run_result": run_result}

func _capture(session, service, floor_id: String) -> void:
	var leader := ""
	if not session.heroes.is_empty() and typeof(session.heroes[0]) == TYPE_DICTIONARY:
		leader = String((session.heroes[0] as Dictionary).get("id", "")).strip_edges()
	session.capture_exploration(service.snapshot_state(), floor_id, leader)

func _handle_interaction(session, service, floor_id: String, interaction: Dictionary, battle_log: Array) -> void:
	if not bool(interaction.get("ok", false)):
		return
	var grants: Dictionary = interaction.get("grants", {}) if typeof(interaction.get("grants", null)) == TYPE_DICTIONARY else {}
	var reward_ref := String(grants.get("reward_ref", "")).strip_edges()
	if not reward_ref.is_empty():
		_capture(session, service, floor_id)
		var reward_result: Dictionary = session.apply_world_reward(reward_ref)
		if bool(reward_result.get("ok", false)):
			var flags: Variant = reward_result.get("flags", [])
			if typeof(flags) == TYPE_ARRAY:
				for raw_flag in (flags as Array):
					service.set_flag(String(raw_flag))
	var encounter_raw: Variant = interaction.get("encounter_requested", {})
	if typeof(encounter_raw) == TYPE_DICTIONARY and not (encounter_raw as Dictionary).is_empty():
		_simulate_encounter(session, service, null, floor_id, encounter_raw as Dictionary, battle_log)
	var travel_raw: Variant = interaction.get("travel_to", null)
	# travel_to в автоотчёте не выполняется: забег остаётся в пределах этажа.

func _simulate_encounter(session, service, director, floor_id: String, payload: Dictionary, battle_log: Array) -> void:
	var encounter_ref := String(payload.get("encounter_ref", "")).strip_edges()
	var encounter_id := String(payload.get("encounter_id", "")).strip_edges()
	if encounter_ref.is_empty():
		return
	var trigger_id := String(payload.get("trigger_id", "")).strip_edges()
	var source := String(payload.get("source", "trigger")).strip_edges()
	if source.is_empty():
		source = "trigger"
	var pre_room_id: String = String(service.current_room_id())
	var room_ref: String = String(service.current_room_ref())
	_capture(session, service, floor_id)
	var request_result: Dictionary = session.build_encounter_request(encounter_ref, {
		"room_ref": room_ref,
		"trigger_id": trigger_id,
		"source": source,
		"context": {"floor": floor_id, "guild_day": session.guild_time, "room_ref": room_ref}
	})
	if not bool(request_result.get("ok", false)):
		service.mark_encounter_failed(encounter_id)
		_capture(session, service, floor_id)
		if director != null:
			director.notify_battle_outcome(encounter_id, false)
		battle_log.append({"encounter_ref": encounter_ref, "encounter_id": encounter_id, "victory": false, "reason": "request_failed"})
		return
	var request: Dictionary = request_result.get("request", {})
	var seed_value := int(request.get("seed", 0))
	var battle = BattleManager.new(seed_value)
	var party: Array[Dictionary] = []
	for raw_hero in session.heroes:
		if typeof(raw_hero) == TYPE_DICTIONARY:
			party.append(raw_hero)
	var enemy_roster: Array = request.get("enemies", []) if typeof(request.get("enemies", null)) == TYPE_ARRAY else []
	battle.setup(party, _floor_number_for_id(floor_id), session.get_battle_rules(), session.get_rpg_catalogs(), enemy_roster)
	battle.start()
	var advance_delta := maxf(battle.max_advance_delta, MIN_ADVANCE_DELTA)
	var guard := 0
	while not battle.finished and guard < MAX_BATTLE_ADVANCE_STEPS:
		battle.advance(advance_delta)
		guard += 1
	var victory: bool = bool(battle.finished) and _living_units(battle.enemies).is_empty()
	var party_result: Array = []
	for raw_unit in battle.party:
		var hero: Dictionary = raw_unit
		var hp_after := clampi(int(hero.get("hp", 0)), 0, maxi(1, int(hero.get("max_hp", 1))))
		party_result.append({
			"hero_id": String(hero.get("id", "")),
			"name": String(hero.get("name", "Герой")),
			"hp_after": hp_after,
			"max_hp": maxi(1, int(hero.get("max_hp", 1))),
			"alive": hp_after > 0 and bool(hero.get("alive", hp_after > 0))
		})
	var enemies_result: Array = []
	for raw_unit in battle.enemies:
		var enemy: Dictionary = raw_unit
		var enemy_hp := maxi(0, int(enemy.get("hp", 0)))
		enemies_result.append({
			"enemy_id": String(enemy.get("id", enemy.get("enemy_id", ""))),
			"creature_id": String(enemy.get("creature_id", "")),
			"variant": String(enemy.get("variant", "")),
			"name": String(enemy.get("name", "Противник")),
			"level": maxi(1, int(enemy.get("level", 1))),
			"hp_after": enemy_hp,
			"max_hp": maxi(1, int(enemy.get("max_hp", maxi(1, enemy_hp)))),
			"defeated": enemy_hp <= 0 or not bool(enemy.get("alive", true)),
			"is_elite": bool(enemy.get("is_elite", false)),
			"is_boss": bool(enemy.get("is_boss", false))
		})
	var result: Dictionary = EncounterContracts.make_result({
		"request": request,
		"encounter_ref": encounter_ref,
		"encounter_id": encounter_id,
		"floor_id": floor_id,
		"title": String(request.get("title", encounter_id)),
		"outcome": EncounterContracts.OUTCOME_VICTORY if victory else EncounterContracts.OUTCOME_DEFEAT,
		"victory": victory,
		"rounds": int(battle.rounds_played),
		"elapsed_seconds": float(battle.total_elapsed),
		"seed": seed_value,
		"attempt": maxi(1, int(request.get("attempt", 1))),
		"party": party_result,
		"enemies": enemies_result,
		"events": [],
		"consumables_used": battle.get_rpg_consumable_usage()
	})
	var outcome: Dictionary = session.apply_encounter_result(result)
	var outcome_ok := bool(outcome.get("ok", false))
	var already_cleared := String(outcome.get("reason", "")) == "already_cleared"
	var outcome_flags: Array = outcome.get("flags", []) if typeof(outcome.get("flags", null)) == TYPE_ARRAY else []
	var applied_victory: bool = victory and (outcome_ok or already_cleared)
	if applied_victory:
		if not encounter_id.is_empty():
			service.mark_encounter_cleared(encounter_id)
		for raw_flag in outcome_flags:
			service.set_flag(String(raw_flag))
	else:
		if not encounter_id.is_empty():
			service.mark_encounter_failed(encounter_id)
		if not victory and source == "trigger" and not pre_room_id.is_empty():
			service.enter_room(pre_room_id, "")
	_capture(session, service, floor_id)
	if director != null:
		director.notify_battle_outcome(encounter_id, applied_victory)
		director.notify_world_changed("battle_resumed")
	battle_log.append({
		"encounter_ref": encounter_ref,
		"encounter_id": encounter_id,
		"seed": seed_value,
		"attempt": maxi(1, int(request.get("attempt", 1))),
		"victory": victory,
		"applied": applied_victory,
		"rounds": int(battle.rounds_played),
		"outcome_reason": String(outcome.get("reason", "")),
		"xp_reward": int(outcome.get("xp_reward", 0)),
		"reward": outcome.get("reward", {}) if typeof(outcome.get("reward", null)) == TYPE_DICTIONARY else {}
	})

func _living_units(units: Array) -> Array:
	var living: Array = []
	for raw_unit in units:
		if typeof(raw_unit) != TYPE_DICTIONARY:
			continue
		var unit: Dictionary = raw_unit
		if bool(unit.get("alive", true)) and int(unit.get("hp", 0)) > 0:
			living.append(unit)
	return living

func _floor_number_for_id(floor_id: String) -> int:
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

func _total_hero_xp(session) -> int:
	var total := 0
	for raw_hero in session.heroes:
		if typeof(raw_hero) == TYPE_DICTIONARY:
			total += maxi(0, int((raw_hero as Dictionary).get("xp", 0)))
	return total

func _total_sparks(session) -> int:
	var total := 0
	if typeof(session.character_sparks) != TYPE_DICTIONARY:
		return 0
	for key in (session.character_sparks as Dictionary).keys():
		total += maxi(0, int((session.character_sparks as Dictionary)[key]))
	return total

## Текст сводки отчёта (детерминированный, без времени/случайности).
static func build_summary_text(report: Dictionary, abort_reason: String = "") -> String:
	var lines: Array[String] = []
	var floor_name := String(report.get("floor_name", report.get("floor_id", "Этаж")))
	var mode_label := "Быстрый отчёт (повторный забег)" if String(report.get("mode", "")) == "auto" else "Итог забега"
	lines.append("%s — %s" % [floor_name, mode_label])
	var stars := int(report.get("stars", 0))
	var best := int(report.get("best_stars", 0))
	if bool(report.get("cleared", false)):
		lines.append("Результат: этаж пройден · звёзды: %s · лучший результат: %s" % [FloorRunRules.stars_text(stars), FloorRunRules.stars_text(best)])
	else:
		lines.append("Результат: забег не завершён%s · звёзды: %s" % [(" (%s)" % abort_reason) if not abort_reason.is_empty() else "", FloorRunRules.stars_text(best)])
	if bool(report.get("first_clear", false)):
		lines.append("Первое прохождение этажа — уникальная награда первого прохождения выдана.")
	else:
		lines.append("Повторное прохождение — уникальная награда первого прохождения не дублируется.")
	var stats_line := "Комнаты: %d · Сундуки: %d/%d · Встречи: побед %d, поражений %d" % [
		int(report.get("rooms_visited", 0)), int(report.get("chests_opened", 0)), int(report.get("chests_total", 0)),
		int(report.get("encounters_won", 0)), int(report.get("encounters_lost", 0))
	]
	if int(report.get("steps", 0)) > 0:
		stats_line += " · Шагов: %d" % int(report.get("steps", 0))
	lines.append(stats_line)
	lines.append("Изменение: золото +%d · Печати Зова +%d · опыт отряда +%d · искры +%d" % [
		int(report.get("gold_delta", 0)), int(report.get("seals_delta", 0)),
		int(report.get("xp_delta", 0)), int(report.get("sparks_delta", 0))
	])
	lines.append("Seed забега: %d · номер забега: %d" % [int(report.get("run_seed", 0)), int(report.get("run_id", 0))])
	if not bool(report.get("cleared", false)):
		lines.append("Герои не погибают: после поражения/отзыва отряд возвращается в гильдию, забег можно начать заново.")
	return "\n".join(lines)
