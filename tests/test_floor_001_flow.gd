extends SceneTree
## Этап 2B: сквозной поток этажа 1 «Башня Завоевателей. Этаж 1 — Забытые руины».
## Часть 1 — домен ExplorationService: переходы, головоломка «Механический мост»,
## ловушки, секрет, сохранение-точка, встречи (encounter_requested), завершение этажа.
## Часть 2 — application-слой GameSession: награды/встречи однократно (in-memory).
## Часть 3 — реальный рантайм main.tscn: лагерь -> Врата -> floor_001 -> ... -> лагерь,
## HUD/события/состояние в сессии, возврат из меню, compact 800×450 + touch.

const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")
const GameSession = preload("res://scripts/application/game_session.gd")

const NEW_GAME_SEED := 424242
const TEST_DIR := "user://floor_001_flow_tests"
const WIDE_SAVE := "user://floor_001_flow_tests/wide.json"
const COMPACT_SAVE := "user://floor_001_flow_tests/compact.json"
const SESSION_SAVE := "user://floor_001_flow_tests/session.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	_test_domain_flow()
	_test_application_rewards()
	await _test_wide_ui_flow()
	await _test_compact_touch_flow()
	_cleanup()
	print("\nFloor 001 flow tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + String(file_name)))

func _load_model(floor_id: String) -> Dictionary:
	var registry = ContentRegistry.new()
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	if not registry.load_manifest():
		return {}
	var result: Dictionary = adapter.load_floor(registry, floor_id)
	return result.get("model", {}) if bool(result.get("ok", false)) else {}

func _new_service(model: Dictionary):
	var service = ExplorationService.new()
	service.configure(model.duplicate(true))
	return service

# --- Часть 1: домен -------------------------------------------------------------------

func _test_domain_flow() -> void:
	var model := _load_model("floor_001")
	_check(not model.is_empty(), "domain: floor_001 model loads")
	if model.is_empty():
		return
	var service = _new_service(model)
	_check(service.current_room_id() == "room_entrance_hall" and service.position() == Vector2(240, 312), "domain: entry in entrance hall spawn_from_camp")
	# Выход в лагерь: requires_load на floors/camp_foothold, спавн у Врат.
	var exit_camp: Dictionary = service.use_exit("exit_to_camp")
	_check(bool(exit_camp.get("ok", false)) and bool(exit_camp.get("requires_load", false)), "domain: exit_to_camp requires load")
	_check(String(exit_camp.get("to_ref", "")) == "floors/camp_foothold" and String(exit_camp.get("spawn_id", "")) == "spawn_from_gate", "domain: exit_to_camp target/spawn")
	_check(service.current_room_id() == "room_entrance_hall", "domain: cross-floor transition stays in domain room until app switches floor")
	# Входной зал -> коридоры -> Учебный зал.
	var to_corr: Dictionary = service.use_exit("exit_to_corridors")
	_check(bool(to_corr.get("ok", false)) and service.current_room_id() == "room_ruined_corridors" and service.position() == Vector2(272, 360), "domain: entrance -> corridors")
	var to_training: Dictionary = service.use_exit("exit_to_training")
	_check(bool(to_training.get("ok", false)) and service.current_room_id() == "room_training_hall" and service.position() == Vector2(360, 184), "domain: corridors -> training hall")
	# Малый механизм в Учебном зале.
	_check(service.restore_position("room_training_hall", Vector2(208, 140), "up"), "domain: position near gear alpha")
	var alpha: Dictionary = service.interact()
	_check(bool(alpha.get("ok", false)) and String(alpha.get("target_id", "")) == "object_gear_alpha", "domain: interact gear alpha")
	_check((alpha.get("grants", {}).get("flags", []) as Array).has("gear_alpha_on"), "domain: gear alpha grants gear_alpha_on")
	_check(String(alpha.get("grants", {}).get("reward_ref", "x")) == "", "domain: gear alpha has no reward")
	# Учебная ловушка: срабатывание и обезвреживание.
	_check(service.restore_position("room_training_hall", Vector2(304, 272), "left"), "domain: position inside training trap zone")
	var trap_step: Dictionary = service.step({"dx": 1.0, "dy": 0.0, "dt": 0.05})
	var trap_event: Dictionary = trap_step.get("trap_triggered", {})
	_check(not trap_event.is_empty() and String(trap_event.get("trigger_id", "")) == "trigger_trap_training", "domain: training trap triggers")
	_check(not String(trap_event.get("message", "")).is_empty(), "domain: trap message present")
	_check((trap_event.get("flags", []) as Array).has("trap_training_triggered"), "domain: trap grants triggered flag")
	_check(service.has_flag("trap_training_triggered"), "domain: trap flag stored")
	var trap_again: Dictionary = service.step({"dx": 0.0, "dy": 0.0, "dt": 0.05})
	_check((trap_again.get("trap_triggered", {}) as Dictionary).is_empty(), "domain: trap triggers once per visit (no spam)")
	_check(service.restore_position("room_training_hall", Vector2(304, 296), "up"), "domain: position near trap object")
	# (объект ловушки в комнате — (304,272); позиция ближе к нему)
	_check(service.restore_position("room_training_hall", Vector2(304, 288), "up"), "domain: near trap object 2")
	var disarm: Dictionary = service.interact()
	_check(bool(disarm.get("ok", false)) and String(disarm.get("target_id", "")) == "object_trap_training", "domain: disarm training trap")
	_check((disarm.get("grants", {}).get("flags", []) as Array).has("trap_training_disarmed"), "domain: disarm grants flag")
	var disarm_service = _new_service(model)
	disarm_service.enter_room("room_training_hall", "spawn_from_corridors")
	_check(disarm_service.restore_position("room_training_hall", Vector2(304, 288), "up"), "domain: disarm-first position")
	disarm_service.interact()
	var safe_step: Dictionary = disarm_service.step({"dx": -1.0, "dy": 0.0, "dt": 0.2})
	_check((safe_step.get("trap_triggered", {}) as Dictionary).is_empty(), "domain: disarmed trap does not trigger")
	# Встреча в Учебном зале (триггер-зона).
	_check(service.restore_position("room_training_hall", Vector2(200, 170), "right"), "domain: inside training encounter zone")
	var enc_step: Dictionary = service.step({"dx": 1.0, "dy": 0.0, "dt": 0.05})
	var enc_event: Dictionary = enc_step.get("encounter_requested", {})
	_check(not enc_event.is_empty() and String(enc_event.get("encounter_id", "")) == "encounter_training_hall", "domain: training encounter requested")
	_check(String(enc_event.get("encounter_ref", "")) == "floors/floor_001/encounters/encounter_training_hall", "domain: encounter_ref present")
	_check(not (service.encounter_states().get("encounter_training_hall", {}) as Dictionary).is_empty(), "domain: encounter state recorded")
	var enc_again: Dictionary = service.step({"dx": 0.0, "dy": 0.0, "dt": 0.05})
	_check((enc_again.get("encounter_requested", {}) as Dictionary).is_empty(), "domain: once encounter not re-requested")
	# Коридоры: Кристалл памяти (точка сохранения), сундук, патруль, ловушка.
	service.enter_room("room_ruined_corridors", "spawn_from_entrance")
	_check(service.restore_position("room_ruined_corridors", Vector2(272, 150), "up"), "domain: near save crystal")
	var crystal: Dictionary = service.interact()
	_check(bool(crystal.get("ok", false)) and bool(crystal.get("save_point", false)), "domain: save crystal interaction has save_point")
	_check(String(crystal.get("action", "")) == "rest", "domain: save crystal action rest")
	_check(service.restore_position("room_ruined_corridors", Vector2(112, 140), "up"), "domain: near corridor chest")
	var chest: Dictionary = service.interact()
	_check(bool(chest.get("ok", false)) and bool(chest.get("first_time", false)), "domain: chest opens first time")
	_check(String(chest.get("grants", {}).get("reward_ref", "")) == "floors/floor_001/rewards/reward_corridors_chest", "domain: chest reports reward_ref")
	var chest_repeat: Dictionary = service.interact()
	_check(bool(chest_repeat.get("ok", false)) and not bool(chest_repeat.get("first_time", true)), "domain: chest repeat not first_time")
	_check(String(chest_repeat.get("grants", {}).get("reward_ref", "x")) == "", "domain: repeat chest gives no reward_ref")
	_check((chest_repeat.get("lines", []) as Array)[0].contains("пуст"), "domain: repeat lines say empty")
	_check(service.restore_position("room_ruined_corridors", Vector2(410, 280), "right"), "domain: inside corridor trap zone")
	var corridor_trap: Dictionary = service.step({"dx": 1.0, "dy": 0.0, "dt": 0.05})
	_check(not (corridor_trap.get("trap_triggered", {}) as Dictionary).is_empty(), "domain: corridor trap triggers")
	_check(service.restore_position("room_ruined_corridors", Vector2(396, 150), "right"), "domain: inside patrol trigger zone")
	var patrol: Dictionary = service.step({"dx": 1.0, "dy": 0.0, "dt": 0.05})
	var patrol_event: Dictionary = patrol.get("encounter_requested", {})
	_check(not patrol_event.is_empty() and String(patrol_event.get("encounter_id", "")) == "encounter_patrol_corridors", "domain: patrol encounter requested")
	# Головоломка в отдельном сервисе: без gear_alpha_on механизм недоступен, выход закрыт.
	var puzzle = _new_service(model)
	puzzle.enter_room("room_mechanical_bridge", "spawn_from_corridors")
	_check(puzzle.restore_position("room_mechanical_bridge", Vector2(160, 220), "up"), "domain: near bridge lever")
	var denied_beta: Dictionary = puzzle.interact()
	_check(not bool(denied_beta.get("ok", true)) and String(denied_beta.get("reason", "")) == "requires_not_met", "puzzle: bridge lever denied without gear_alpha_on")
	_check(puzzle.restore_position("room_mechanical_bridge", Vector2(420, 192), "right"), "domain: near archive exit before puzzle")
	var blocked_result: Dictionary = {}
	for i in range(20):
		var step_result: Dictionary = puzzle.step({"dx": 1.0, "dy": 0.0, "dt": 0.05})
		if not String(step_result.get("blocked_exit", "")).is_empty():
			blocked_result = step_result
			break
	_check(String(blocked_result.get("blocked_exit", "")) == "exit_to_archive", "puzzle: archive exit blocked before bridge")
	_check((blocked_result.get("transition", {}) as Dictionary).is_empty(), "puzzle: no transition while blocked")
	_check(puzzle.current_room_id() == "room_mechanical_bridge", "puzzle: stayed in bridge room")
	var use_blocked: Dictionary = puzzle.use_exit("exit_to_archive")
	_check(not bool(use_blocked.get("ok", true)) and String(use_blocked.get("reason", "")) == "requires_not_met", "puzzle: use_exit requires_not_met")
	puzzle.set_flag("gear_alpha_on")
	_check(puzzle.restore_position("room_mechanical_bridge", Vector2(160, 220), "up"), "domain: near bridge lever with alpha")
	var beta: Dictionary = puzzle.interact()
	_check(bool(beta.get("ok", false)) and String(beta.get("target_id", "")) == "object_gear_beta", "puzzle: bridge lever activates with gear_alpha_on")
	var beta_flags: Array = beta.get("grants", {}).get("flags", [])
	_check(beta_flags.has("bridge_extended") and beta_flags.has("gear_beta_on"), "puzzle: bridge lever grants bridge_extended")
	_check(String(beta.get("grants", {}).get("reward_ref", "")) == "floors/floor_001/rewards/reward_bridge_puzzle", "puzzle: bridge lever reward_ref")
	_check(puzzle.restore_position("room_mechanical_bridge", Vector2(426, 192), "right"), "domain: near archive exit after puzzle")
	var transition: Dictionary = {}
	for i in range(30):
		var step_result2: Dictionary = puzzle.step({"dx": 1.0, "dy": 0.0, "dt": 0.05})
		var raw_transition: Variant = step_result2.get("transition", {})
		if typeof(raw_transition) == TYPE_DICTIONARY and bool((raw_transition as Dictionary).get("ok", false)):
			transition = raw_transition
			break
	_check(not transition.is_empty() and puzzle.current_room_id() == "room_archive" and puzzle.position() == Vector2(80, 192), "puzzle: bridge opens archive path")
	# Архив: сюжетный триггер, записи, секретная стена и тайник.
	_check(puzzle.restore_position("room_archive", Vector2(240, 180), "right"), "archive: position inside story zone")
	var story: Dictionary = puzzle.step({"dx": 1.0, "dy": 0.0, "dt": 0.05})
	_check(not (story.get("story_triggered", {}) as Dictionary).is_empty() and String((story.get("story_triggered", {}) as Dictionary).get("trigger_id", "")) == "trigger_archive_discovery", "archive: story trigger fires")
	_check(puzzle.has_flag("archive_discovered"), "archive: story grants archive_discovered")
	_check(puzzle.restore_position("room_archive", Vector2(136, 116), "up"), "archive: near note 1")
	var note: Dictionary = puzzle.interact()
	_check(bool(note.get("ok", false)) and String(note.get("target_id", "")) == "object_archive_note_1", "archive: note interact")
	_check(puzzle.has_flag("read_archive_note_1"), "archive: note flag")
	var secret_denied: Dictionary = puzzle.use_exit("exit_to_secret")
	_check(not bool(secret_denied.get("ok", true)) and String(secret_denied.get("reason", "")) == "requires_not_met", "secret: hidden exit denied before wall opened")
	_check(puzzle.restore_position("room_archive", Vector2(80, 80), "up"), "archive: near secret wall")
	var wall: Dictionary = puzzle.interact()
	_check(bool(wall.get("ok", false)) and String(wall.get("target_id", "")) == "object_secret_wall", "secret: secret wall interact")
	_check(puzzle.has_flag("secret_passage_open"), "secret: wall grants secret_passage_open")
	var secret_exit: Dictionary = puzzle.use_exit("exit_to_secret")
	_check(bool(secret_exit.get("ok", false)) and puzzle.current_room_id() == "room_secret_vault", "secret: exit leads to secret vault")
	_check(puzzle.restore_position("room_secret_vault", Vector2(128, 116), "up"), "secret: near vault chest")
	var vault_chest: Dictionary = puzzle.interact()
	_check(bool(vault_chest.get("ok", false)) and String(vault_chest.get("grants", {}).get("reward_ref", "")) == "floors/floor_001/rewards/reward_secret_chest", "secret: vault chest reward")
	var vault_back: Dictionary = puzzle.use_exit("exit_to_archive")
	_check(bool(vault_back.get("ok", false)) and puzzle.current_room_id() == "room_archive", "secret: return to archive")
	# Зал Хранителя: встреча, печать, завершение этажа.
	var to_guardian: Dictionary = puzzle.use_exit("exit_to_guardian")
	_check(bool(to_guardian.get("ok", false)) and puzzle.current_room_id() == "room_guardian_hall", "guardian: enter hall")
	_check(puzzle.restore_position("room_guardian_hall", Vector2(240, 160), "up"), "guardian: near seal")
	var seal_denied: Dictionary = puzzle.interact()
	_check(not bool(seal_denied.get("ok", true)) and String(seal_denied.get("reason", "")) == "requires_not_met", "guardian: seal denied before keeper defeated")
	_check(puzzle.restore_position("room_guardian_hall", Vector2(200, 190), "right"), "guardian: inside arena trigger")
	var keeper_step: Dictionary = puzzle.step({"dx": 1.0, "dy": 0.0, "dt": 0.05})
	var keeper_event: Dictionary = keeper_step.get("encounter_requested", {})
	_check(not keeper_event.is_empty() and String(keeper_event.get("encounter_id", "")) == "encounter_ruin_keeper", "guardian: keeper encounter requested")
	puzzle.mark_encounter_cleared("encounter_ruin_keeper")
	puzzle.set_flag("guardian_defeated")
	_check(bool((puzzle.encounter_states().get("encounter_ruin_keeper", {}) as Dictionary).get("cleared", false)), "guardian: encounter marked cleared")
	_check(puzzle.restore_position("room_guardian_hall", Vector2(240, 160), "up"), "guardian: near seal after victory")
	var seal: Dictionary = puzzle.interact()
	_check(bool(seal.get("ok", false)) and String(seal.get("target_id", "")) == "object_guardian_seal", "guardian: seal activates")
	_check((seal.get("grants", {}).get("flags", []) as Array).has("floor_001_completed"), "guardian: seal grants floor_001_completed")
	_check(String(seal.get("grants", {}).get("reward_ref", "")) == "floors/floor_001/rewards/reward_floor_clear", "guardian: seal reward_floor_clear")
	_check((seal.get("lines", []) as Array)[0].contains("покорител"), "guardian: completion message")
	var snapshot: Dictionary = puzzle.snapshot_state()
	_check((snapshot.get("flags", {}) as Dictionary).has("floor_001_completed"), "snapshot: completion flag")
	_check((snapshot.get("encounters", {}) as Dictionary).has("encounter_ruin_keeper"), "snapshot: encounters state")
	_check((snapshot.get("triggers", {}) as Dictionary).has("trigger_archive_discovery"), "snapshot: triggers state")
	var main_visited: Array = service.visited_rooms()
	for room_id in ["room_entrance_hall", "room_ruined_corridors", "room_training_hall"]:
		_check(main_visited.has(room_id), "visited: %s visited (main flow)" % room_id)
	var puzzle_visited: Array = puzzle.visited_rooms()
	for room_id in ["room_mechanical_bridge", "room_archive", "room_guardian_hall", "room_secret_vault"]:
		_check(puzzle_visited.has(room_id), "visited: %s visited (puzzle flow)" % room_id)

# --- Часть 2: application-слой (награды/встречи однократно) ----------------------------

func _test_application_rewards() -> void:
	_cleanup()
	var session = GameSession.new(SESSION_SAVE)
	session.new_game_seed = NEW_GAME_SEED
	session.load_or_create()
	var gold_start: int = session.gold
	var reward_events: Array = []
	var encounter_events: Array = []
	session.event_bus.subscribe("world_reward_granted", func(payload: Dictionary) -> void: reward_events.append(payload))
	session.event_bus.subscribe("world_encounter_completed", func(payload: Dictionary) -> void: encounter_events.append(payload))
	# Сундук коридоров: золото 35 однократно.
	var r1: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_corridors_chest")
	_check(bool(r1.get("ok", false)) and int(r1.get("gold", 0)) == 35 and session.gold == gold_start + 35, "app: corridors chest gives 35 gold")
	_check(session.world_reward_claimed("floors/floor_001/rewards/reward_corridors_chest"), "app: reward claim recorded")
	_check(reward_events.size() == 1, "app: world_reward_granted event published")
	var r1_again: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_corridors_chest")
	_check(not bool(r1_again.get("ok", true)) and String(r1_again.get("reason", "")) == "already_claimed", "app: duplicate reward rejected")
	_check(session.gold == gold_start + 35, "app: duplicate reward does not change gold")
	_check(reward_events.size() == 1, "app: no duplicate event")
	var _unused_chests := ["reward_training_chest", "reward_archive_chest", "reward_secret_chest", "reward_bridge_puzzle"]
	for reward_id in _unused_chests:
		var reward_result: Dictionary = session.apply_world_reward("floors/floor_001/rewards/%s" % reward_id)
		_check(bool(reward_result.get("ok", false)), "app: %s applied" % reward_id)
	var items: Dictionary = session.get_world_items()
	_check(items.has("blue_crystal") and int((items["blue_crystal"] as Dictionary).get("quantity", 0)) == 1, "app: blue crystal item granted")
	_check(items.has("pioneers_tome") and String((items["pioneers_tome"] as Dictionary).get("category", "")) == "book", "app: book item granted")
	_check(items.has("ruin_blade_stub") and String((items["ruin_blade_stub"] as Dictionary).get("category", "")) == "equipment", "app: equipment stub granted")
	_check(session.gold == gold_start + 35 + 15 + 50 + 20, "app: gold sums all chest/puzzle rewards (got %d)" % session.gold)
	# Хранитель: завершение встречи без боя применяет флаги, награду и floor_cleared.
	var keeper_result: Dictionary = session.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	_check(bool(keeper_result.get("ok", false)), "app: keeper encounter completes")
	_check((keeper_result.get("flags", []) as Array).has("guardian_defeated"), "app: keeper on_victory flags")
	_check(bool(keeper_result.get("floor_cleared", false)), "app: keeper floor_cleared true")
	_check(String((keeper_result.get("message", "")) ) .contains("Этаж пройден"), "app: floor cleared message")
	_check(session.gold == gold_start + 35 + 15 + 50 + 20 + 80, "app: keeper reward gold +80")
	_check(session.get_world_items().has("keeper_sigil"), "app: keeper sigil item granted")
	_check(encounter_events.size() == 1, "app: world_encounter_completed event published")
	var keeper_again: Dictionary = session.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	_check(not bool(keeper_again.get("ok", true)) and String(keeper_again.get("reason", "")) == "already_cleared", "app: keeper cannot be cleared twice")
	var guardian_reward_again: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_guardian")
	_check(not bool(guardian_reward_again.get("ok", true)) and String(guardian_reward_again.get("reason", "")) == "already_claimed", "app: guardian reward already claimed by encounter")
	var floor_clear: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(floor_clear.get("ok", false)) and session.gold == gold_start + 35 + 15 + 50 + 20 + 80 + 25, "app: floor clear reward +25")
	_check((floor_clear.get("flags", []) as Array).has("floor_001_cleared"), "app: floor clear flag entry")
	# Ошибки ссылок.
	_check(String(session.apply_world_reward("bad/ref").get("reason", "")) == "bad_reward_ref", "app: bad reward ref rejected")
	_check(String(session.apply_world_reward("floors/floor_001/rewards/ghost").get("reason", "")) == "unknown_reward", "app: unknown reward rejected")
	_check(String(session.complete_world_encounter("floors/floor_001/encounters/ghost").get("reason", "")) == "unknown_encounter", "app: unknown encounter rejected")
	_check(String(session.complete_world_encounter("bad").get("reason", "")) == "bad_encounter_ref", "app: bad encounter ref rejected")
	# Перезагрузка/новая игра сбрасывает in-memory журнал мира.
	session.load_or_create()
	_check(not session.world_reward_claimed("floors/floor_001/rewards/reward_corridors_chest"), "app: new/loaded session resets reward claims")
	_check(not session.world_encounter_cleared("floors/floor_001/encounters/encounter_ruin_keeper"), "app: new/loaded session resets encounter clears")
	_check(session.get_world_items().is_empty(), "app: new/loaded session resets world items")
	_check(session.gold == gold_start, "app: new/loaded session resets gold")
	# Аудит M-2: already_cleared возвращает on_victory-флаги идемпотентно.
	var fresh_keeper: Dictionary = session.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	_check(bool(fresh_keeper.get("ok", false)), "app: keeper completes again after reset")
	var fresh_keeper_again: Dictionary = session.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	_check(String(fresh_keeper_again.get("reason", "")) == "already_cleared" and (fresh_keeper_again.get("flags", []) as Array).has("guardian_defeated"), "app: already_cleared returns victory flags")
	# Аудит L-4: gold_limit не помечает награду полученной; встреча не закрывается при невыданной награде.
	session.load_or_create()
	session.gold = 2147483640
	var limit_reward: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_corridors_chest")
	_check(not bool(limit_reward.get("ok", true)) and String(limit_reward.get("reason", "")) == "gold_limit", "app: gold_limit rejected")
	_check(not session.world_reward_claimed("floors/floor_001/rewards/reward_corridors_chest") and session.gold == 2147483640, "app: gold_limit keeps reward unclaimed and gold unchanged")
	session.gold = 2147483600
	var overflow_keeper: Dictionary = session.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	_check(not bool(overflow_keeper.get("ok", true)) and String(overflow_keeper.get("reason", "")) == "reward_failed", "app: encounter reward failure rejects completion")
	_check(not session.world_encounter_cleared("floors/floor_001/encounters/encounter_ruin_keeper"), "app: reward failure does not mark encounter cleared")
	session.gold = 100
	var retry_keeper: Dictionary = session.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	_check(bool(retry_keeper.get("ok", false)) and session.gold == 180, "app: retry keeper after gold fix succeeds (+80)")
	# Схема v3 (этап 3): журнал наград/встреч/предметов сохраняется и восстанавливается.
	_check(session.save_progress(), "app: save_progress succeeds (v3)")
	var saved_gold: int = session.gold
	var raw_saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(SESSION_SAVE))
	_check(typeof(raw_saved) == TYPE_DICTIONARY and int((raw_saved as Dictionary).get("schema_version", 0)) == 3, "app: saved file schema_version 3")
	var reloaded = GameSession.new(SESSION_SAVE)
	reloaded.new_game_seed = NEW_GAME_SEED
	reloaded.load_or_create()
	_check(reloaded.gold == saved_gold, "app: v3 save persists gold including world rewards")
	_check(reloaded.world_reward_claimed("floors/floor_001/rewards/reward_guardian"), "app: v3 restores reward claims")
	_check(not reloaded.world_reward_claimed("floors/floor_001/rewards/reward_corridors_chest"), "app: v3 keeps only actually claimed rewards (reset state)")
	_check(reloaded.world_encounter_cleared("floors/floor_001/encounters/encounter_ruin_keeper"), "app: v3 restores encounter clears")
	var restored_items: Dictionary = reloaded.get_world_items()
	_check(restored_items.has("keeper_sigil") and not restored_items.has("blue_crystal"), "app: v3 restores world items")
	var restored_flags: Dictionary = reloaded.get_exploration_state().get("flags", {})
	_check(bool(restored_flags.get("guardian_defeated", false)) and bool(restored_flags.get("keeper_defeated_reward", false)), "app: v3 restores world flags (guardian/keeper reward)")

# --- Часть 3: UI-поток -----------------------------------------------------------------

func _spawn_game(viewport_size: Vector2i, save_path: String):
	_cleanup()
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = save_path
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.force_manual_world = true
	game.upgrade_legacy_save_on_start = false
	game.session.new_game_seed = NEW_GAME_SEED
	viewport.add_child(game)
	await process_frame
	await process_frame
	return {"viewport": viewport, "game": game}

func _free_game(spawned: Dictionary) -> void:
	var viewport: SubViewport = spawned["viewport"]
	var game: Node = spawned["game"]
	if is_instance_valid(game) and game.get_parent() != null:
		game.get_parent().remove_child(game)
	if is_instance_valid(game):
		game.free()
	if is_instance_valid(viewport):
		viewport.queue_free()
	await process_frame

func _key(keycode: int, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	return event

func _touch(index: int, position: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = position
	event.pressed = pressed
	return event

func _has_event(events: Array, event_name: String, payload_key: String, payload_value: String) -> bool:
	for raw in events:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw
		if String(entry.get("name", "")) != event_name:
			continue
		var payload: Variant = entry.get("payload", {})
		if typeof(payload) == TYPE_DICTIONARY and String((payload as Dictionary).get(payload_key, "")) == payload_value:
			return true
	return false

func _count_events(events: Array, event_name: String) -> int:
	var count := 0
	for raw in events:
		if typeof(raw) == TYPE_DICTIONARY and String((raw as Dictionary).get("name", "")) == event_name:
			count += 1
	return count

func _teleport_room(game, room_id: String, position: Vector2, facing: String = "down") -> void:
	var ws = game.view.world_screen
	ws.service.restore_position(room_id, position, facing)
	ws._on_room_changed(ws.service.current_room_model(), "")
	await process_frame

func _step_and_handle(game, dx: float, dy: float, dt: float) -> Dictionary:
	var ws = game.view.world_screen
	var result: Dictionary = ws.service.step({"dx": dx, "dy": dy, "dt": dt})
	ws.handle_move_result(result)
	return result

## Этап 4: принудительно завершает бой из мира (победа/поражение) без ожидания
## тиков, подтверждает возврат в мир и возвращает сводку последствий.
func _force_world_battle_result(game, victory: bool) -> Dictionary:
	if game.battle == null or not game.battle_running:
		return {}
	if victory:
		for enemy in game.battle.enemies:
			enemy["hp"] = 0
			enemy["alive"] = false
	else:
		for hero in game.battle.party:
			hero["hp"] = 0
			hero["alive"] = false
	game.battle._check_end()
	await process_frame
	await process_frame
	var outcome: Dictionary = game.continue_world_after_battle()
	await process_frame
	await process_frame
	return outcome

func _test_wide_ui_flow() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720), WIDE_SAVE)
	var game = spawned["game"]
	var ws = game.view.world_screen
	var events: Array = []
	var encounter_payloads: Array = []
	for event_name in ["world_opened", "world_closed", "world_room_entered", "world_object_interacted", "world_reward_granted", "world_trap_triggered", "world_story_event", "encounter_requested", "world_save_point", "save_completed", "world_encounter_completed"]:
		game.session.event_bus.subscribe(event_name, func(payload: Dictionary) -> void: events.append({"name": event_name, "payload": payload}))
	ws.encounter_requested.connect(func(payload: Dictionary) -> void: encounter_payloads.append(payload))
	# Лагерь -> Врата -> floor_001.
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "wide: camp open")
	_check(ws.service.restore_position("room_gate_path", Vector2(352, 122), "up"), "wide: teleport near gate")
	ws.world_scene.apply_room(ws.service.current_room_model(), ws.service.position())
	await process_frame
	await process_frame
	_check(ws.prompt_text() == "E — Войти в Башню", "wide: gate prompt (%s)" % ws.prompt_text())
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "floor_001", "wide: gate travels to floor_001 (%s)" % ws.current_world_id())
	_check(game.world_host.current_world_id() == "floor_001", "wide: WorldHost switched to floor_001")
	_check(game.screen_stack.current_id() == "world" and game.screen_stack.ids() == PackedStringArray(["main", "world"]), "wide: stack main->world on travel")
	_check(ws.title_label.text == "Башня Завоевателей. Этаж 1 — Забытые руины", "wide: floor title HUD (%s)" % ws.title_label.text)
	_check(ws.room_label.text == "Входной зал", "wide: entrance room label (%s)" % ws.room_label.text)
	_check(ws.service.current_room_id() == "room_entrance_hall" and ws.service.position() == Vector2(240, 312), "wide: player spawns at entrance hall from camp")
	_check(ws.world_scene.current_room_id() == "room_entrance_hall", "wide: scene built entrance hall")
	_check(_has_event(events, "world_opened", "world_id", "floor_001"), "wide: world_opened floor_001 published")
	# Точка сохранения (Кристалл памяти) -> запрос сохранения.
	await _teleport_room(game, "room_ruined_corridors", Vector2(272, 150), "up")
	await process_frame
	_check(ws.room_label.text == "Разрушенные коридоры", "wide: corridors HUD (%s)" % ws.room_label.text)
	_check(ws.prompt_text() == "E — Коснуться Кристалла памяти", "wide: save crystal prompt (%s)" % ws.prompt_text())
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(ws.service.has_flag("used_save_crystal"), "wide: save crystal flag set")
	_check(ws.dialogue_text().contains("Сохранение выполнено"), "wide: save notice shown (%s)" % ws.dialogue_text())
	_check(FileAccess.file_exists(game.save_manager.save_path), "wide: save file written at crystal")
	_check(_has_event(events, "world_save_point", "object_id", "object_save_crystal"), "wide: world_save_point event")
	_check(_count_events(events, "save_completed") >= 1, "wide: save_completed published")
	# Сундук коридоров: награда однократно.
	var gold_before: int = game.gold
	await _teleport_room(game, "room_ruined_corridors", Vector2(112, 140), "up")
	await process_frame
	_check(ws.prompt_text() == "E — Открыть сундук", "wide: chest prompt (%s)" % ws.prompt_text())
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(game.gold == gold_before + 35, "wide: chest grants 35 gold (%d -> %d)" % [gold_before, game.gold])
	_check(ws.dialogue_text().contains("35 золота"), "wide: reward notice in panel (%s)" % ws.dialogue_text())
	_check(_count_events(events, "world_reward_granted") == 1, "wide: reward event published once")
	_check(_has_event(events, "world_reward_granted", "reward_ref", "floors/floor_001/rewards/reward_corridors_chest"), "wide: reward event payload")
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(game.gold == gold_before + 35, "wide: repeat chest does not grant gold again")
	_check(ws.dialogue_text().contains("пуст"), "wide: repeat chest shows empty text (%s)" % ws.dialogue_text())
	_check(_count_events(events, "world_reward_granted") == 1, "wide: no duplicate reward event")
	# Ловушка: обезвреживание, затем безопасный проход зоны.
	await _teleport_room(game, "room_ruined_corridors", Vector2(416, 300), "up")
	await process_frame
	_check(ws.prompt_text() == "E — Обезвредить ловушку", "wide: trap prompt (%s)" % ws.prompt_text())
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(ws.service.has_flag("trap_corridor_disarmed"), "wide: corridor trap disarmed")
	await _teleport_room(game, "room_ruined_corridors", Vector2(410, 280), "right")
	_step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(not _has_event(events, "world_trap_triggered", "trigger_id", "trigger_trap_corridor"), "wide: disarmed trap does not trigger")
	# Патруль в коридорах (этап 4): триггер → EncounterRequest → бой существ
	# контента (2× ruin_sentinel/patrol) → победа → возврат в мир с наградой.
	await _teleport_room(game, "room_ruined_corridors", Vector2(396, 150), "right")
	var patrol_result: Dictionary = _step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(not (patrol_result.get("encounter_requested", {}) as Dictionary).is_empty(), "wide: patrol trigger fired")
	_check(_has_event(events, "encounter_requested", "encounter_id", "encounter_patrol_corridors"), "wide: encounter_requested published")
	_check(encounter_payloads.size() >= 1 and String((encounter_payloads[encounter_payloads.size() - 1] as Dictionary).get("title", "")) == "Патруль стражей", "wide: encounter payload title")
	_check(game.battle_running and game.is_world_battle_active(), "wide: patrol encounter starts world battle")
	_check(game.screen_stack.current_id() == "battle", "wide: battle screen on top (%s)" % game.screen_stack.current_id())
	_check(ws.is_paused() and not ws.visible, "wide: world paused/hidden during battle")
	_check(game.battle != null and game.battle.enemies.size() == 2, "wide: patrol roster has 2 enemies")
	if game.battle != null and game.battle.enemies.size() == 2:
		_check(String(game.battle.enemies[0].get("creature_id", "")) == "ruin_sentinel" and String(game.battle.enemies[0].get("variant", "")) == "patrol", "wide: patrol enemy identity from content")
		_check(String(game.battle.enemies[0].get("sprite_path", "")).ends_with("content/creatures/ruin_sentinel/sprites/idle.png"), "wide: patrol enemy sprite path from content")
	var patrol_outcome: Dictionary = await _force_world_battle_result(game, true)
	_check(bool(patrol_outcome.get("ok", false)) and String(patrol_outcome.get("outcome", "")) == "victory", "wide: patrol victory applied")
	_check(not game.is_world_battle_active() and not game.battle_running and game.screen_stack.current_id() == "world", "wide: returned to world after victory")
	_check(ws.is_open() and not ws.is_paused() and ws.visible, "wide: world resumed on same screen")
	_check(ws.service.has_flag("cleared_patrol_corridors"), "wide: patrol victory flag applied to domain")
	_check(bool((ws.service.encounter_states().get("encounter_patrol_corridors", {}) as Dictionary).get("cleared", false)), "wide: patrol encounter cleared in domain")
	_check(ws.dialogue_text().contains("Победа") and ws.dialogue_text().contains("Патруль стражей"), "wide: victory/reward notice in world (%s)" % ws.dialogue_text())
	_check(game.session.world_encounter_cleared("floors/floor_001/encounters/encounter_patrol_corridors"), "wide: session encounter ledger cleared")
	# Головоломка через UI: Учебный зал (малый механизм) -> мост (рычаг).
	await _teleport_room(game, "room_training_hall", Vector2(208, 140), "up")
	await process_frame
	_check(ws.room_label.text == "Учебный зал", "wide: training HUD (%s)" % ws.room_label.text)
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(ws.service.has_flag("gear_alpha_on"), "wide: gear alpha activated")
	var gold_before_bridge: int = game.gold
	await _teleport_room(game, "room_mechanical_bridge", Vector2(160, 220), "up")
	await process_frame
	_check(ws.room_label.text == "Механический мост", "wide: bridge HUD (%s)" % ws.room_label.text)
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(ws.service.has_flag("bridge_extended"), "wide: bridge extended via lever")
	_check(game.gold == gold_before_bridge + 20, "wide: bridge puzzle reward gold +20")
	_check(ws.dialogue_text().contains("мост") or ws.dialogue_text().contains("20 золота"), "wide: bridge dialogue/reward shown (%s)" % ws.dialogue_text())
	# Переход на мост -> Архив (requires_load=false, комната внутри этажа).
	await _teleport_room(game, "room_mechanical_bridge", Vector2(420, 192), "right")
	var archive_transition: Dictionary = {}
	for i in range(30):
		var result: Dictionary = _step_and_handle(game, 1.0, 0.0, 0.05)
		var raw_transition: Variant = result.get("transition", {})
		if typeof(raw_transition) == TYPE_DICTIONARY and bool((raw_transition as Dictionary).get("ok", false)):
			archive_transition = raw_transition
			break
	await process_frame
	_check(not archive_transition.is_empty() and ws.service.current_room_id() == "room_archive", "wide: crossed bridge to archive")
	await _teleport_room(game, "room_archive", Vector2(80, 192), "down")
	await process_frame
	_check(ws.room_label.text == "Архив Башни", "wide: archive HUD (%s)" % ws.room_label.text)
	# Секретный проход и тайник.
	await _teleport_room(game, "room_archive", Vector2(80, 80), "up")
	await process_frame
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(ws.service.has_flag("secret_passage_open"), "wide: secret wall opened")
	await _teleport_room(game, "room_archive", Vector2(80, 30), "up")
	var secret_transition: Dictionary = {}
	for i in range(30):
		var result2: Dictionary = _step_and_handle(game, 0.0, -1.0, 0.1)
		var raw_transition2: Variant = result2.get("transition", {})
		if typeof(raw_transition2) == TYPE_DICTIONARY and bool((raw_transition2 as Dictionary).get("ok", false)):
			secret_transition = raw_transition2
			break
	await process_frame
	_check(not secret_transition.is_empty() and ws.service.current_room_id() == "room_secret_vault", "wide: entered secret vault")
	await _teleport_room(game, "room_secret_vault", Vector2(128, 116), "up")
	await process_frame
	_check(ws.room_label.text == "Тайник Архива", "wide: vault HUD (%s)" % ws.room_label.text)
	var gold_before_vault: int = game.gold
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(game.gold == gold_before_vault + 50, "wide: vault chest gold +50")
	_check(game.session.get_world_items().has("ruin_blade_stub"), "wide: vault chest equipment stub item")
	_check(ws.dialogue_text().contains("Клинок руин"), "wide: vault reward notice (%s)" % ws.dialogue_text())
	# Архив: запись (лор).
	await _teleport_room(game, "room_archive", Vector2(136, 116), "up")
	await process_frame
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(ws.service.has_flag("read_archive_note_1"), "wide: archive note read flag")
	_check(ws.dialogue_text().contains("покорители"), "wide: archive note text shown (%s)" % ws.dialogue_text())
	# Зал Хранителя: встреча, заглушка, печать завершения.
	await _teleport_room(game, "room_archive", Vector2(426, 192), "right")
	var guardian_transition: Dictionary = {}
	for i in range(40):
		var result3: Dictionary = _step_and_handle(game, 1.0, 0.0, 0.05)
		var raw_transition3: Variant = result3.get("transition", {})
		if typeof(raw_transition3) == TYPE_DICTIONARY and bool((raw_transition3 as Dictionary).get("ok", false)):
			guardian_transition = raw_transition3
			break
	await process_frame
	_check(not guardian_transition.is_empty() and ws.service.current_room_id() == "room_guardian_hall", "wide: entered guardian hall")
	await _teleport_room(game, "room_guardian_hall", Vector2(80, 200), "down")
	await process_frame
	_check(ws.room_label.text == "Зал Хранителя", "wide: guardian HUD (%s)" % ws.room_label.text)
	await _teleport_room(game, "room_guardian_hall", Vector2(240, 160), "up")
	await process_frame
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(ws.dialogue_text().contains("недоступно"), "wide: seal locked before keeper defeated (%s)" % ws.dialogue_text())
	await _teleport_room(game, "room_guardian_hall", Vector2(200, 190), "right")
	_step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(_has_event(events, "encounter_requested", "encounter_id", "encounter_ruin_keeper"), "wide: keeper encounter_requested")
	_check(game.battle_running and game.is_world_battle_active(), "wide: keeper encounter starts world battle")
	_check(game.battle != null and game.battle.enemies.size() == 1 and String(game.battle.enemies[0].get("creature_id", "")) == "ruin_keeper" and String(game.battle.enemies[0].get("variant", "")) == "keeper", "wide: keeper roster from content")
	var gold_before_keeper: int = game.gold
	var keeper_result: Dictionary = await _force_world_battle_result(game, true)
	_check(bool(keeper_result.get("ok", false)) and bool(keeper_result.get("floor_cleared", false)), "wide: keeper victory outcome applied")
	_check(game.gold == gold_before_keeper + 80, "wide: keeper reward gold +80")
	_check(ws.service.has_flag("guardian_defeated"), "wide: guardian_defeated flag applied to domain")
	_check(ws.service.has_flag("floor_cleared"), "wide: floor_cleared flag applied to domain")
	_check(bool((ws.service.encounter_states().get("encounter_ruin_keeper", {}) as Dictionary).get("cleared", false)), "wide: domain encounter marked cleared")
	_check(ws.dialogue_text().contains("Этаж пройден"), "wide: completion message shown (%s)" % ws.dialogue_text())
	var keeper_again: Dictionary = game.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	_check(not bool(keeper_again.get("ok", true)) and String(keeper_again.get("reason", "")) == "already_cleared", "wide: repeated keeper completion rejected")
	_check((keeper_again.get("flags", []) as Array).has("guardian_defeated") and ws.service.has_flag("guardian_defeated"), "wide: already_cleared re-applies victory flags to domain")
	_check(_has_event(events, "world_encounter_completed", "encounter_id", "encounter_ruin_keeper"), "wide: world_encounter_completed event")
	var gold_before_seal: int = game.gold
	await _teleport_room(game, "room_guardian_hall", Vector2(240, 160), "up")
	await process_frame
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(ws.service.has_flag("floor_001_completed"), "wide: floor_001_completed flag set")
	_check(game.gold == gold_before_seal + 25, "wide: floor clear reward +25")
	_check(ws.dialogue_text().contains("покорител"), "wide: seal completion text (%s)" % ws.dialogue_text())
	# Этап N3b: завершение этажа фиксирует забег/звёзды и показывает «Итог забега».
	_check(ws.is_run_report_visible(), "n3b: live run report panel shown after seal")
	_check(String(game._last_run_report.get("mode", "")) == "live" and bool(game._last_run_report.get("first_clear", false)), "n3b: live report is first clear (%s)" % str(game._last_run_report.get("first_clear")))
	_check(int(game._last_run_report.get("stars", 0)) == 2, "n3b: live report stars 2 (cleared + secret vault; 2/4 chests) (%s)" % str(game._last_run_report.get("stars")))
	_check(String(game._last_run_report.get("summary_text", "")).contains("Первое прохождение") and String(game._last_run_report.get("summary_text", "")).contains("звёзды: ★★☆ · 2★"), "n3b: live summary mentions first clear and stars (%s)" % String(game._last_run_report.get("summary_text", "")))
	var meta_after_clear: Dictionary = game.session.get_floor_progress_entry("floor_001")
	_check(bool(meta_after_clear.get("first_clear", false)) and int(meta_after_clear.get("clears", 0)) == 1 and int(meta_after_clear.get("best_stars", 0)) == 2, "n3b: floor_progress first_clear/clears=1/best_stars=2 (%s)" % str(meta_after_clear))
	_check(game.session.get_active_floor_run().is_empty(), "n3b: active run finalized on seal")
	_check(ws.run_report_title.text.contains("Итог забега") and ws.run_report_button.text == "В хаб", "n3b: report panel title/button (%s / %s)" % [ws.run_report_title.text, ws.run_report_button.text])
	_check(ws.run_report_button.custom_minimum_size.y >= 48.0 and ws.run_report_button.focus_mode == Control.FOCUS_NONE, "n3b: report 'В хаб' touch-friendly ≥48")
	_check(ws.run_report_label.text.contains("★★") and ws.run_report_label.text.contains("2★"), "n3b: report panel shows stars (%s)" % ws.run_report_label.text)
	_check(ws.run_report_label is RichTextLabel and ws.run_report_label.scroll_active and ws.run_report_panel.size.x <= 1280.0 and ws.run_report_panel.size.y <= 720.0, "n3b: report panel scrollable and fits screen (%s)" % str(ws.run_report_panel.size))
	var panel_rect: Rect2 = ws.run_report_panel.get_global_rect()
	_check(panel_rect.position.x >= 0.0 and panel_rect.position.y >= 0.0 and panel_rect.end.x <= 1280.0 and panel_rect.end.y <= 720.0, "n3b: report panel inside wide screen (%s)" % str(panel_rect))
	_check(not panel_rect.intersects(ws.back_button.get_global_rect()), "n3b: report panel does not overlap back button (%s vs %s)" % [str(panel_rect), str(ws.back_button.get_global_rect())])
	for raw_hud_button in [ws.observer_hud.pause_button, ws.observer_hud.speed_button, ws.observer_hud.priority_button, ws.observer_hud.withdraw_button]:
		var hud_button: Button = raw_hud_button
		_check(not panel_rect.intersects(hud_button.get_global_rect()), "n3b: report panel does not overlap HUD '%s' (%s vs %s)" % [hud_button.text, str(panel_rect), str(hud_button.get_global_rect())])
	# Возврат в лагерь из Входного зала: состояние лагеря сохраняется в рамках визита.
	await _teleport_room(game, "room_entrance_hall", Vector2(240, 330), "down")
	var camp_transition: Dictionary = {}
	for i in range(20):
		var result4: Dictionary = _step_and_handle(game, 0.0, 1.0, 0.1)
		var raw_transition4: Variant = result4.get("transition", {})
		if typeof(raw_transition4) == TYPE_DICTIONARY and bool((raw_transition4 as Dictionary).get("ok", false)) and bool((raw_transition4 as Dictionary).get("requires_load", false)):
			camp_transition = raw_transition4
			break
	await process_frame
	await process_frame
	_check(not camp_transition.is_empty() and ws.current_world_id() == "camp_foothold", "wide: returned to camp (%s)" % ws.current_world_id())
	_check(ws.room_label.text == "Тропа к Вратам", "wide: camp room preserved in visit (%s)" % ws.room_label.text)
	_check(ws.service.has_flag("examined_gate"), "wide: camp exploration state preserved across floors")
	_check(game.screen_stack.ids() == PackedStringArray(["main", "world"]), "wide: stack unchanged after travel back")
	_check(not ws.is_run_report_visible(), "n3b: report panel closed after travel to camp")
	# Этап N3b (осознанное изменение прежнего «состояние сохраняется в визите»):
	# повторный вход во floor_001 через Врата после завершённого забега начинает
	# НОВЫЙ повторный забег — состояние этажа сбрасывается, мета/звёзды/герои
	# сохраняются, награды сундуков идут по правилам повтора.
	_check(ws.service.restore_position("room_gate_path", Vector2(352, 122), "up"), "wide: near gate again")
	ws.world_scene.apply_room(ws.service.current_room_model(), ws.service.position())
	await process_frame
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(ws.current_world_id() == "floor_001", "wide: re-enter floor_001 in same visit (new run)")
	_check(game.session.has_active_floor_run("floor_001") and int(game.session.get_active_floor_run().get("run_id", 0)) == 2, "n3b: re-entry starts repeat run 2 (%s)" % str(game.session.get_active_floor_run()))
	_check(ws.service.current_room_id() == "room_entrance_hall" and ws.service.position() == Vector2(240, 312), "n3b: new run starts at entrance spawn (%s)" % ws.service.current_room_id())
	_check(not ws.service.has_flag("opened_chest_corridors") and not ws.service.has_flag("floor_001_completed") and not ws.service.has_flag("secret_passage_open"), "n3b: floor run flags reset on new run")
	var meta_after_reentry: Dictionary = game.session.get_floor_progress_entry("floor_001")
	_check(bool(meta_after_reentry.get("first_clear", false)) and int(meta_after_reentry.get("best_stars", 0)) == 2 and int(meta_after_reentry.get("runs", 0)) == 2, "n3b: meta/stars preserved across runs (%s)" % str(meta_after_reentry))
	var gold_before_repeat: int = game.gold
	await _teleport_room(game, "room_ruined_corridors", Vector2(112, 140), "up")
	await process_frame
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(game.gold == gold_before_repeat + 35, "n3b: repeat run chest grants gold again (+35, %d -> %d)" % [gold_before_repeat, game.gold])
	_check(ws.service.has_flag("opened_chest_corridors"), "n3b: repeat run chest flag set")
	_check(game.session.world_reward_claimed("floors/floor_001/rewards/reward_corridors_chest"), "n3b: session ledger claims chest in repeat run")
	# Закрытие в меню и повторное открытие (этап 3): открывается сохранённая
	# локация/комната/позиция (floor_001, коридоры у сундука), состояние активного
	# повторного забега и его журнал наград живы.
	ws.back_button.pressed.emit()
	await process_frame
	await process_frame
	_check(not ws.is_open() and game.screen_stack.current_id() == "main", "wide: closed to menu")
	_check(_has_event(events, "world_closed", "world_id", "floor_001"), "wide: world_closed floor_001 event")
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "floor_001", "wide: reopened saved location floor_001 (%s)" % ws.current_world_id())
	_check(ws.service.current_room_id() == "room_ruined_corridors", "wide: restored saved room (%s)" % ws.service.current_room_id())
	_check(ws.room_label.text == "Разрушенные коридоры", "wide: restored room HUD (%s)" % ws.room_label.text)
	_check(ws.service.position().distance_to(Vector2(112, 140)) < 0.01, "wide: restored saved position (%s)" % str(ws.service.position()))
	_check(ws.service.has_flag("opened_chest_corridors") and not ws.service.has_flag("floor_001_completed"), "n3b: restored repeat-run flags across reopen")
	_check(game.session.world_reward_claimed("floors/floor_001/rewards/reward_corridors_chest"), "n3b: repeat-run reward ledger persists across reopen")
	_check(game.session.has_active_floor_run("floor_001"), "n3b: active repeat run restored after reopen")
	game._unhandled_input(_key(KEY_ESCAPE, true))
	await process_frame
	await process_frame
	_check(not ws.is_open() and game.screen_stack.current_id() == "main", "wide: closed by Escape")
	await _free_game(spawned)

func _test_compact_touch_flow() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(800, 450), COMPACT_SAVE)
	var game = spawned["game"]
	var ws = game.view.world_screen
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "compact: camp open")
	_check(ws.service.restore_position("room_gate_path", Vector2(352, 122), "up"), "compact: near gate")
	ws.world_scene.apply_room(ws.service.current_room_model(), ws.service.position())
	await process_frame
	await process_frame
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "floor_001", "compact: travel to floor_001")
	_check(ws.applied_scale == 1.0 and ws.viewport_rect.size == Vector2(640, 360) and ws.viewport_rect.position == Vector2(80, 45), "compact: floor_001 world 640x360 letterboxed (%s %s)" % [str(ws.viewport_rect.size), str(ws.viewport_rect.position)])
	_check(ws.title_label.text == "Башня Завоевателей. Этаж 1 — Забытые руины" and ws.room_label.text == "Входной зал", "compact: HUD labels floor/room")
	_check(ws.title_label.position.x >= 0.0 and ws.room_label.position.x >= 0.0, "compact: HUD labels inside screen")
	_check(ws.back_button.position.x >= 0.0 and ws.back_button.position.x + ws.back_button.size.x <= 800.0, "compact: back button inside screen")
	ws.enable_touch_controls(true)
	await process_frame
	_check(ws.touch_enabled() and ws.hint_label.text.contains("Джойстик"), "compact: touch controls enabled")
	await _teleport_room(game, "room_ruined_corridors", Vector2(112, 140), "up")
	await process_frame
	await process_frame
	_check(ws.prompt_text() == "Кнопка — Открыть сундук", "compact: touch prompt (%s)" % ws.prompt_text())
	var gold_before: int = game.gold
	var action_center: Vector2 = ws.touch_controls.action_center()
	game._unhandled_input(_touch(1, action_center, true))
	await process_frame
	game._unhandled_input(_touch(1, action_center, false))
	await process_frame
	await process_frame
	_check(game.gold == gold_before + 35, "compact: touch action opens chest (+35 gold)")
	_check(ws.dialogue_panel.visible and ws.dialogue_text().contains("35 золота"), "compact: reward notice visible (%s)" % ws.dialogue_text())
	_check(ws.dialogue_panel.position.x >= 0.0 and ws.dialogue_panel.position.x + ws.dialogue_panel.size.x <= 800.0, "compact: dialogue panel inside screen horizontally")
	_check(ws.dialogue_panel.position.y >= 0.0 and ws.dialogue_panel.position.y + ws.dialogue_panel.size.y <= 450.0, "compact: dialogue panel inside screen vertically")
	# Этап N3b: панель итогов забега на compact 800×450 не перекрывает HUD/«Назад».
	ws.close_dialogue()
	await process_frame
	ws.show_run_report({"floor_name": "Башня Завоевателей. Этаж 1 — Забытые руины", "summary_text": "Результат: этаж пройден · звёзды: ★★☆ · 2★\n" + "Комнаты: 6 · Сундуки: 3/4 · Встречи: побед 3, поражений 0\n".repeat(4)})
	await process_frame
	await process_frame
	_check(ws.is_run_report_visible(), "compact n3b: report panel visible")
	var compact_panel: Rect2 = ws.run_report_panel.get_global_rect()
	_check(compact_panel.position.x >= 0.0 and compact_panel.position.y >= 0.0 and compact_panel.end.x <= 800.0 and compact_panel.end.y <= 450.0, "compact n3b: report panel inside 800x450 (%s)" % str(compact_panel))
	_check(not compact_panel.intersects(ws.back_button.get_global_rect()), "compact n3b: report panel does not overlap back button (%s vs %s)" % [str(compact_panel), str(ws.back_button.get_global_rect())])
	for raw_hud_button in [ws.observer_hud.pause_button, ws.observer_hud.speed_button, ws.observer_hud.priority_button, ws.observer_hud.withdraw_button]:
		var hud_button: Button = raw_hud_button
		_check(not compact_panel.intersects(hud_button.get_global_rect()), "compact n3b: report panel does not overlap HUD '%s' (%s vs %s)" % [hud_button.text, str(compact_panel), str(hud_button.get_global_rect())])
	ws.hide_run_report()
	await process_frame
	_check(not ws.is_run_report_visible(), "compact n3b: report panel hidden")
	ws.back_button.pressed.emit()
	await process_frame
	await process_frame
	_check(not ws.is_open() and game.screen_stack.current_id() == "main", "compact: closed to menu")
	await _free_game(spawned)
