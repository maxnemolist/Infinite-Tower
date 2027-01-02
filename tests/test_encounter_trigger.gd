extends SceneTree
## Этап 4: триггер встречи в мире → EncounterRequest → бой существ контента →
## EncounterResult → возврат в мир. Проверяются: экран/пауза мира, состав арены
## из content/creatures, seed/attempt, победа/поражение, откат при поражении,
## повтор (attempt 2, другой seed), отсутствие постоянной смерти, сохранение
## v3 (побеждённая встреча не триггерится после load, поражение можно повторить).

const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const TEST_DIR := "user://encounter_trigger_tests"
const SAVE_PATH := "user://encounter_trigger_tests/trigger_save.json"
const NEW_GAME_SEED := 424242
const PATROL_REF := "floors/floor_001/encounters/encounter_patrol_corridors"
const TRAINING_REF := "floors/floor_001/encounters/encounter_training_hall"

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s" % TEST_DIR)
		quit(1)
		return
	_cleanup()
	await _test_trigger_victory_and_return()
	_cleanup()
	await _test_defeat_rollback_and_retry()
	_cleanup()
	await _test_reload_no_retrigger_and_retry_after_load()
	_cleanup()
	await _test_start_failure_frees_trigger()
	_cleanup()
	await _test_stale_trigger_restores_retryable()
	_cleanup()
	print("\nEncounter trigger tests: %d passed, %d failed" % [_passed, _failed])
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

func _spawn_game(save_path: String = SAVE_PATH):
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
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

func _interact(game) -> void:
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	await process_frame
	await process_frame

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

func _open_floor_001(game) -> void:
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	await _teleport_room(game, "room_gate_path", Vector2(352, 122), "up")
	await _interact(game)
	await process_frame

func _test_trigger_victory_and_return() -> void:
	var spawned: Dictionary = await _spawn_game()
	var game = spawned["game"]
	var ws = game.view.world_screen
	await _open_floor_001(game)
	_check(ws.is_open() and ws.current_world_id() == "floor_001", "victory: opened floor_001")
	_check(game.screen_stack.ids() == PackedStringArray(["main", "world"]), "victory: stack main->world")
	await _teleport_room(game, "room_ruined_corridors", Vector2(396, 150), "right")
	var before_event_counts: Dictionary = {"started": 0, "finished": 0}
	game.session.event_bus.subscribe("encounter_started", func(_payload: Dictionary) -> void: before_event_counts["started"] = int(before_event_counts["started"]) + 1)
	game.session.event_bus.subscribe("encounter_finished", func(_payload: Dictionary) -> void: before_event_counts["finished"] = int(before_event_counts["finished"]) + 1)
	var xp_before: int = int((game.session.heroes[0] as Dictionary).get("xp", 0))
	var step_result: Dictionary = _step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(not (step_result.get("encounter_requested", {}) as Dictionary).is_empty(), "victory: patrol trigger fired")
	_check(game.battle_running and game.is_world_battle_active(), "victory: world battle started")
	_check(game.screen_stack.ids() == PackedStringArray(["main", "world", "battle"]), "victory: battle screen pushed over world (%s)" % str(game.screen_stack.ids()))
	_check(game.screen_stack.current_id() == "battle", "victory: current screen battle")
	_check(ws.is_paused() and not ws.visible, "victory: world paused and hidden")
	_check(game.view.main_screen_node().visible, "victory: battle UI visible")
	_check(game.view.battle_orders_panel.visible, "victory: battle orders panel visible in world battle")
	var trigger_order: Dictionary = game.issue_battle_order("focus_target")
	_check(bool(trigger_order.get("ok", false)) and String(game.battle.active_order.get("id", "")) == "focus_target", "victory: battle order issued in world battle")
	_check(int(before_event_counts["started"]) == 1, "victory: encounter_started published")
	# EncounterRequest из контента.
	var battle_context: Dictionary = game._world_battle
	var request: Dictionary = battle_context.get("request", {})
	_check(String(request.get("encounter_ref", "")) == PATROL_REF, "victory: request encounter_ref")
	_check(String(request.get("room_ref", "")) == "floors/floor_001/rooms/room_ruined_corridors", "victory: request room_ref")
	_check(String(request.get("trigger_id", "")) == "trigger_patrol_corridors", "victory: request trigger_id (%s)" % String(request.get("trigger_id", "")))
	_check(String(request.get("source", "")) == "trigger", "victory: request source trigger")
	_check((request.get("party", []) as Array).has(String((game.session.heroes[0] as Dictionary).get("id", ""))), "victory: request party")
	_check(not String(request.get("leader_id", "")).is_empty(), "victory: request leader_id")
	_check(int(request.get("attempt", 0)) == 1, "victory: request attempt 1")
	_check(int(request.get("world_seed", 0)) == game.session.world_seed, "victory: request world_seed")
	_check(int(request.get("seed", 0)) == SeedPolicy.encounter_seed_for(game.session.world_seed, PATROL_REF, "floor_001_patrol", 1), "victory: request seed deterministic")
	_check(int(game.battle.initial_seed) == int(request.get("seed", 0)), "victory: BattleManager uses request seed")
	# Сохранение во время активного боя не пишет live-состояние встречи (иначе
	# после загрузки одноразовый триггер мог бы «застрять»).
	var save_before_battle_save: String = FileAccess.get_file_as_string(SAVE_PATH) if FileAccess.file_exists(SAVE_PATH) else ""
	game._on_save()
	await process_frame
	var save_after_battle_save: String = FileAccess.get_file_as_string(SAVE_PATH) if FileAccess.file_exists(SAVE_PATH) else ""
	_check(save_before_battle_save == save_after_battle_save, "victory: save during battle is deferred")
	_check(game.battle_running and game.is_world_battle_active(), "victory: battle still active after deferred save")
	var request_enemies: Array = request.get("enemies", [])
	_check(request_enemies.size() == 2, "victory: request roster 2 sentinels")
	if request_enemies.size() == 2:
		_check(String((request_enemies[0] as Dictionary).get("creature_id", "")) == "ruin_sentinel" and String((request_enemies[0] as Dictionary).get("variant", "")) == "patrol", "victory: roster identity content")
		_check(String((request_enemies[0] as Dictionary).get("enemy_id", "")) == "e0" and String((request_enemies[1] as Dictionary).get("enemy_id", "")) == "e1", "victory: roster enemy ids")
	_check(game.battle.enemies.size() == 2, "victory: BattleManager enemies from roster")
	# Арена показывает существ контента (спрайты/идентичность).
	var arena_units: Dictionary = game.view.battle_arena.get_units()
	var arena_enemies: Array = arena_units.get("enemies", [])
	_check(arena_enemies.size() == 2, "victory: arena roster 2")
	if arena_enemies.size() == 2:
		_check(String((arena_enemies[0] as Dictionary).get("creature_id", "")) == "ruin_sentinel" and String((arena_enemies[0] as Dictionary).get("variant", "")) == "patrol", "victory: arena enemy identity")
		_check(String((arena_enemies[0] as Dictionary).get("name", "")) == "Патрульный страж", "victory: arena enemy variant name")
		_check(bool((arena_enemies[0] as Dictionary).get("has_sprite", false)), "victory: arena enemy has content sprite")
	var room_before_return: String = ws.service.current_room_id()
	var position_before_return: Vector2 = ws.service.position()
	var outcome: Dictionary = await _force_world_battle_result(game, true)
	_check(bool(outcome.get("ok", false)) and String(outcome.get("outcome", "")) == "victory", "victory: outcome victory applied")
	_check(int(before_event_counts["finished"]) == 1, "victory: encounter_finished published once")
	_check(not game.battle_running and not game.is_world_battle_active() and not game._world_battle_pending_return, "victory: battle cleared")
	_check(not game.view.battle_orders_panel.visible, "victory: battle orders panel hidden after return to world")
	var trigger_result: Dictionary = outcome.get("result", {}) if typeof(outcome.get("result", null)) == TYPE_DICTIONARY else {}
	_check((trigger_result.get("order_summary", {}) as Dictionary).get("issued", []).size() >= 1, "victory: EncounterResult carries order_summary")
	_check(game.screen_stack.ids() == PackedStringArray(["main", "world"]), "victory: stack back to main->world (%s)" % str(game.screen_stack.ids()))
	_check(ws.is_open() and not ws.is_paused() and ws.visible, "victory: world resumed")
	_check(ws.service.current_room_id() == room_before_return and ws.service.position().distance_to(position_before_return) < 0.01, "victory: same room/position after return")
	_check(ws.service.has_flag("cleared_patrol_corridors"), "victory: domain victory flag")
	_check(bool((ws.service.encounter_states().get("encounter_patrol_corridors", {}) as Dictionary).get("cleared", false)), "victory: domain encounter cleared")
	var notice: String = ws.dialogue_text()
	_check(notice.contains("Победа") and notice.contains("Патруль стражей"), "victory: notice with result in world (%s)" % notice)
	_check(notice.contains("Опыт"), "victory: notice mentions XP (%s)" % notice)
	_check(int(outcome.get("xp_reward", 0)) > 0 and int(outcome.get("xp_applied", 0)) >= 1, "victory: XP granted")
	_check(int((game.session.heroes[0] as Dictionary).get("xp", 0)) > xp_before, "victory: hero xp increased")
	_check(game.session.world_encounter_cleared(PATROL_REF), "victory: session cleared ledger")
	_check(int((game.session.get_exploration_state().get("encounters", {}) as Dictionary).get(PATROL_REF, {}).get("attempts", 0)) == 1, "victory: attempts 1 recorded")
	_check(FileAccess.file_exists(SAVE_PATH), "victory: autosave written after encounter")
	# Повторный сигнал battle_finished от завершённого мирового боя не уходит в
	# legacy-начисление (золото/этаж/XP не меняются).
	var gold_after_world_battle: int = game.gold
	var floor_after_world_battle: int = game.floor_number
	var xp_after_world_battle: int = int((game.session.heroes[0] as Dictionary).get("xp", 0))
	if game.battle != null:
		game.battle._check_end()
	await process_frame
	await process_frame
	_check(game.gold == gold_after_world_battle and game.floor_number == floor_after_world_battle and int((game.session.heroes[0] as Dictionary).get("xp", 0)) == xp_after_world_battle, "victory: duplicate battle_finished does not grant legacy rewards")
	_check(not game.battle_running and not game._world_battle_pending_return and game.screen_stack.current_id() == "world", "victory: duplicate battle_finished keeps world state")
	# Повторный шаг в зоне побеждённой встречи не запускает бой.
	var repeat_step: Dictionary = _step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check((repeat_step.get("encounter_requested", {}) as Dictionary).is_empty(), "victory: cleared encounter not retriggered")
	_check(not game.battle_running, "victory: no battle after cleared zone")
	await _free_game(spawned)

func _test_defeat_rollback_and_retry() -> void:
	var spawned: Dictionary = await _spawn_game()
	var game = spawned["game"]
	var ws = game.view.world_screen
	await _open_floor_001(game)
	await _teleport_room(game, "room_training_hall", Vector2(200, 170), "right")
	var stress_before: int = int(((game.session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0))
	var memory_before := _memory_count(game.session.heroes[0], "defeat", TRAINING_REF)
	var heroes_snapshot := _party_health_signature(game.session.heroes)
	var gold_before: int = game.gold
	var step_result: Dictionary = _step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(not (step_result.get("encounter_requested", {}) as Dictionary).is_empty(), "defeat: training trigger fired")
	_check(game.battle_running and game.is_world_battle_active(), "defeat: training battle started")
	var request1: Dictionary = game._world_battle.get("request", {})
	_check(int(request1.get("attempt", 0)) == 1, "defeat: first attempt 1")
	var seed1 := int(request1.get("seed", 0))
	_check(seed1 == SeedPolicy.encounter_seed_for(game.session.world_seed, TRAINING_REF, "floor_001_training", 1), "defeat: attempt 1 seed deterministic")
	_check(game.battle.enemies.size() == 2, "defeat: training roster 2 enemies")
	if game.battle.enemies.size() == 2:
		_check(String(game.battle.enemies[0].get("creature_id", "")) == "training_automaton" and String(game.battle.enemies[0].get("variant", "")) == "stone_guard", "defeat: automaton identity")
		_check(String(game.battle.enemies[1].get("creature_id", "")) == "ruin_sentinel" and String(game.battle.enemies[1].get("variant", "")) == "patrol", "defeat: sentinel identity")
	var outcome: Dictionary = await _force_world_battle_result(game, false)
	_check(bool(outcome.get("ok", false)) and String(outcome.get("outcome", "")) == "defeat", "defeat: outcome defeat applied")
	_check(game.screen_stack.ids() == PackedStringArray(["main", "world"]), "defeat: returned to world screen")
	_check(ws.is_open() and not ws.is_paused() and ws.visible, "defeat: world resumed")
	_check(not ws.service.has_flag("cleared_training_hall"), "defeat: no victory flag")
	_check(not bool((ws.service.encounter_states().get("encounter_training_hall", {}) as Dictionary).get("cleared", false)), "defeat: domain encounter not cleared")
	_check(ws.service.current_room_id() == "room_training_hall", "defeat: stayed in training hall")
	# Откат к точке входа комнаты (первый спавн), а не внутрь зоны триггера.
	var spawns: Dictionary = (ws.service.current_room_model().get("spawns", {}) as Dictionary)
	var spawn_keys: Array = spawns.keys()
	spawn_keys.sort()
	var expected_spawn: Vector2 = spawns[spawn_keys[0]] if not spawn_keys.is_empty() else Vector2.ZERO
	_check(ws.service.position().distance_to(expected_spawn) < 0.01, "defeat: rolled back to room spawn (%s vs %s)" % [str(ws.service.position()), str(expected_spawn)])
	_check(ws.dialogue_text().contains("Поражение") and ws.dialogue_text().contains("доступна для повтора"), "defeat: notice mentions retry (%s)" % ws.dialogue_text())
	# Постоянной смерти/потери нет: герои на месте, HP/состав не изменены.
	_check(game.session.heroes.size() == 1 and _party_health_signature(game.session.heroes) == heroes_snapshot, "defeat: no permanent hero damage/death")
	var hero0: Dictionary = game.session.heroes[0]
	_check(bool(hero0.get("alive", false)) and int(hero0.get("hp", 0)) == int(hero0.get("max_hp", 0)), "defeat: hero alive with full hp")
	_check(int(((hero0.get("life", {}) as Dictionary).get("state", {}) as Dictionary).get("stress", 0)) > stress_before, "defeat: stress increased")
	_check(_memory_count(hero0, "defeat", TRAINING_REF) == memory_before + 1, "defeat: defeat memory added")
	_check(game.gold == gold_before, "defeat: no gold reward")
	_check(game.session.world_encounter_cleared(TRAINING_REF) == false, "defeat: session not cleared")
	var enc_entry: Dictionary = (game.session.get_exploration_state().get("encounters", {}) as Dictionary).get(TRAINING_REF, {})
	_check(int(enc_entry.get("attempts", 0)) == 1 and bool(enc_entry.get("cleared", true)) == false, "defeat: attempts=1, cleared=false persisted")
	_check(not (game.session.get_exploration_state().get("encounters_done", []) as Array).has(TRAINING_REF), "defeat: not in encounters_done")
	# Повтор (retry): снова входим в зону → attempt 2, seed отличается.
	await _teleport_room(game, "room_training_hall", Vector2(200, 170), "right")
	var retry_step: Dictionary = _step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(not (retry_step.get("encounter_requested", {}) as Dictionary).is_empty(), "retry: encounter triggers again after defeat")
	_check(game.battle_running and game.is_world_battle_active(), "retry: battle starts again")
	var request2: Dictionary = game._world_battle.get("request", {})
	_check(int(request2.get("attempt", 0)) == 2, "retry: attempt 2")
	var seed2 := int(request2.get("seed", 0))
	_check(seed2 != seed1 and seed2 == SeedPolicy.encounter_seed_for(game.session.world_seed, TRAINING_REF, "floor_001_training", 2), "retry: seed changes deterministically (%d vs %d)" % [seed1, seed2])
	_check(String(request2.get("request_id", "")) != String(request1.get("request_id", "")), "retry: request_id differs")
	_check(int(game.battle.initial_seed) == seed2, "retry: BattleManager seeded with attempt 2")
	var retry_outcome: Dictionary = await _force_world_battle_result(game, true)
	_check(bool(retry_outcome.get("ok", false)) and String(retry_outcome.get("outcome", "")) == "victory", "retry: victory applied")
	_check(ws.service.has_flag("cleared_training_hall"), "retry: victory flag applied")
	_check(game.session.world_encounter_cleared(TRAINING_REF), "retry: session cleared")
	_check(int((game.session.get_exploration_state().get("encounters", {}) as Dictionary).get(TRAINING_REF, {}).get("attempts", 0)) == 2, "retry: attempts=2 persisted")
	_check(ws.dialogue_text().contains("Победа"), "retry: victory notice in world (%s)" % ws.dialogue_text())
	_check(int(retry_outcome.get("xp_reward", 0)) == int(game.session.battle_result_service.encounter_xp_reward(3, game.session.get_battle_rules())), "retry: xp for level 3 encounter")
	await _free_game(spawned)

func _memory_count(hero: Dictionary, memory_type: String, encounter_ref: String) -> int:
	var count := 0
	var raw_life: Variant = hero.get("life", null)
	if typeof(raw_life) != TYPE_DICTIONARY:
		return 0
	var memories: Variant = (raw_life as Dictionary).get("memories", [])
	if typeof(memories) != TYPE_ARRAY:
		return 0
	for raw_memory in (memories as Array):
		if typeof(raw_memory) != TYPE_DICTIONARY:
			continue
		var memory: Dictionary = raw_memory
		if String(memory.get("type", "")) == memory_type and String(memory.get("context", "")) == encounter_ref:
			count += 1
	return count

func _party_health_signature(heroes: Array) -> String:
	var parts: Array[String] = []
	for raw_hero in heroes:
		if typeof(raw_hero) != TYPE_DICTIONARY:
			continue
		var hero: Dictionary = raw_hero
		parts.append("%s:%d/%d:%s" % [String(hero.get("id", "")), int(hero.get("hp", 0)), int(hero.get("max_hp", 0)), str(bool(hero.get("alive", false)))])
	return "|".join(parts)

func _test_reload_no_retrigger_and_retry_after_load() -> void:
	# 1) Победа (патруль) + поражение (Учебный зал) → автосохранение → перезапуск.
	var spawned: Dictionary = await _spawn_game()
	var game = spawned["game"]
	var ws = game.view.world_screen
	await _open_floor_001(game)
	await _teleport_room(game, "room_ruined_corridors", Vector2(396, 150), "right")
	_step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(game.battle_running, "reload: patrol battle started")
	var patrol_outcome: Dictionary = await _force_world_battle_result(game, true)
	_check(bool(patrol_outcome.get("ok", false)), "reload: patrol victory applied")
	await _teleport_room(game, "room_training_hall", Vector2(200, 170), "right")
	_step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(game.battle_running, "reload: training battle started")
	var defeat_outcome: Dictionary = await _force_world_battle_result(game, false)
	_check(bool(defeat_outcome.get("ok", false)) and String(defeat_outcome.get("outcome", "")) == "defeat", "reload: training defeat applied")
	var gold_saved: int = game.gold
	var training_attempts_saved := int((game.session.get_exploration_state().get("encounters", {}) as Dictionary).get(TRAINING_REF, {}).get("attempts", 0))
	_check(training_attempts_saved == 1, "reload: training attempts=1 saved")
	_check(FileAccess.file_exists(SAVE_PATH), "reload: save file exists")
	await _free_game(spawned)

	# 2) Загрузка: патруль побеждён (не триггерится), Учебный зал — поражение (можно повторить).
	var resumed: Dictionary = await _spawn_game()
	var game2 = resumed["game"]
	var ws2 = game2.view.world_screen
	_check(game2.session.world_encounter_cleared(PATROL_REF), "reload: patrol cleared restored")
	_check(not game2.session.world_encounter_cleared(TRAINING_REF), "reload: training not cleared restored")
	_check(int((game2.session.get_exploration_state().get("encounters", {}) as Dictionary).get(TRAINING_REF, {}).get("attempts", 0)) == 1, "reload: training attempts restored")
	game2.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws2.is_open() and ws2.current_world_id() == "floor_001", "reload: opened saved floor_001 (%s)" % ws2.current_world_id())
	_check(bool((ws2.service.encounter_states().get("encounter_patrol_corridors", {}) as Dictionary).get("cleared", false)), "reload: domain patrol cleared restored")
	_check(not bool((ws2.service.encounter_states().get("encounter_training_hall", {}) as Dictionary).get("cleared", false)), "reload: domain training not cleared")
	# Побеждённая встреча после load не триггерится.
	await _teleport_room(game2, "room_ruined_corridors", Vector2(396, 150), "right")
	var cleared_step: Dictionary = _step_and_handle(game2, 1.0, 0.0, 0.05)
	await process_frame
	_check((cleared_step.get("encounter_requested", {}) as Dictionary).is_empty(), "reload: cleared patrol not re-requested")
	_check(not game2.battle_running, "reload: no battle for cleared patrol")
	# Поражение можно повторить после загрузки: attempt 2.
	await _teleport_room(game2, "room_training_hall", Vector2(200, 170), "right")
	var retry_step: Dictionary = _step_and_handle(game2, 1.0, 0.0, 0.05)
	await process_frame
	_check(not (retry_step.get("encounter_requested", {}) as Dictionary).is_empty(), "reload: defeated training encounter retriggers")
	_check(game2.battle_running and game2.is_world_battle_active(), "reload: retry battle started")
	var retry_request: Dictionary = game2._world_battle.get("request", {})
	_check(int(retry_request.get("attempt", 0)) == 2, "reload: retry attempt 2 after load")
	_check(int(retry_request.get("seed", 0)) == SeedPolicy.encounter_seed_for(game2.session.world_seed, TRAINING_REF, "floor_001_training", 2), "reload: retry seed deterministic after load")
	var retry_outcome: Dictionary = await _force_world_battle_result(game2, true)
	_check(bool(retry_outcome.get("ok", false)) and ws2.service.has_flag("cleared_training_hall"), "reload: retry victory cleared")
	_check(game2.session.world_encounter_cleared(TRAINING_REF), "reload: training cleared in session")
	_check(game2.gold == gold_saved, "reload: no extra gold (encounters without gold reward)")
	await _free_game(resumed)

	# 3) Ещё один перезапуск: теперь и Учебный зал не триггерится.
	var final_spawn: Dictionary = await _spawn_game()
	var game3 = final_spawn["game"]
	var ws3 = game3.view.world_screen
	game3.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws3.is_open() and ws3.current_world_id() == "floor_001", "reload2: opened saved floor")
	await _teleport_room(game3, "room_training_hall", Vector2(200, 170), "right")
	var no_trigger: Dictionary = _step_and_handle(game3, 1.0, 0.0, 0.05)
	await process_frame
	_check((no_trigger.get("encounter_requested", {}) as Dictionary).is_empty(), "reload2: cleared training not re-requested")
	_check(not game3.battle_running, "reload2: no battle for cleared training")
	await _free_game(final_spawn)

func _test_start_failure_frees_trigger() -> void:
	var spawned: Dictionary = await _spawn_game()
	var game = spawned["game"]
	var ws = game.view.world_screen
	await _open_floor_001(game)
	var service = ws.current_service()
	# Имитируем сработавший триггер и последующую ошибку сборки/контента (ghost).
	service.mark_encounter_triggered("ghost_enc", "trigger_patrol_corridors")
	service._triggered_triggers["trigger_patrol_corridors"] = true
	var failed: Dictionary = game.start_world_encounter({
		"encounter_ref": "floors/floor_001/encounters/ghost_enc",
		"trigger_id": "trigger_patrol_corridors",
		"source": "trigger",
	})
	_check(not bool(failed.get("ok", true)), "failure: unknown encounter rejected")
	_check(not game.battle_running and not game.is_world_battle_active(), "failure: no battle started")
	var ghost_state: Dictionary = service.encounter_states().get("ghost_enc", {})
	_check(bool(ghost_state.get("triggered", true)) == false and bool(ghost_state.get("cleared", true)) == false, "failure: encounter state reset for retry")
	_check(not (service.trigger_states() as Dictionary).has("trigger_patrol_corridors"), "failure: trigger flag removed")
	# Реальная встреча патруля после отказа запускается (триггер не «сожжён»).
	await _teleport_room(game, "room_ruined_corridors", Vector2(396, 150), "right")
	var step_result: Dictionary = _step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(not (step_result.get("encounter_requested", {}) as Dictionary).is_empty(), "failure: real encounter still triggers after failed attempt")
	_check(game.battle_running and game.is_world_battle_active(), "failure: real encounter battle starts")
	await _free_game(spawned)

func _test_stale_trigger_restores_retryable() -> void:
	# Старый/неудачный сейв: triggered=true, cleared=false (и trigger flag=true) —
	# после загрузки встреча должна снова запускаться (attempt 1), а не застревать.
	var spawned: Dictionary = await _spawn_game()
	var game = spawned["game"]
	await _open_floor_001(game)
	var state: Dictionary = game.session.get_exploration_state()
	var encounters_section: Dictionary = state.get("encounters", {}) if typeof(state.get("encounters", null)) == TYPE_DICTIONARY else {}
	encounters_section[PATROL_REF] = {"triggered": true, "cleared": false, "trigger_ref": "trigger_patrol_corridors"}
	state["encounters"] = encounters_section
	var triggers_section: Dictionary = state.get("triggers", {}) if typeof(state.get("triggers", null)) == TYPE_DICTIONARY else {}
	triggers_section["floors/floor_001/triggers/trigger_patrol_corridors"] = true
	state["triggers"] = triggers_section
	game.session.exploration_state = state
	_check(game.session.save_progress(), "stale: save written")
	await _free_game(spawned)

	var resumed: Dictionary = await _spawn_game()
	var game2 = resumed["game"]
	var ws2 = game2.view.world_screen
	_check(int(game2.session.get_encounter_attempts(PATROL_REF)) == 0, "stale: attempts 0 restored")
	game2.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws2.is_open() and ws2.current_world_id() == "floor_001", "stale: opened saved floor_001 (%s)" % ws2.current_world_id())
	var service2 = ws2.current_service()
	var restored_state: Dictionary = service2.encounter_states().get("encounter_patrol_corridors", {})
	_check(bool(restored_state.get("triggered", true)) == false and bool(restored_state.get("cleared", true)) == false, "stale: normalized to not triggered/not cleared (%s)" % str(restored_state))
	_check(not (service2.trigger_states() as Dictionary).has("trigger_patrol_corridors"), "stale: stale trigger flag removed on restore")
	await _teleport_room(game2, "room_ruined_corridors", Vector2(396, 150), "right")
	var step_result: Dictionary = _step_and_handle(game2, 1.0, 0.0, 0.05)
	await process_frame
	_check(not (step_result.get("encounter_requested", {}) as Dictionary).is_empty(), "stale: encounter triggers again after load")
	_check(game2.battle_running and game2.is_world_battle_active(), "stale: battle starts after load")
	var request: Dictionary = game2._world_battle.get("request", {})
	_check(int(request.get("attempt", 0)) == 1 and int(request.get("seed", 0)) == SeedPolicy.encounter_seed_for(game2.session.world_seed, PATROL_REF, "floor_001_patrol", 1), "stale: attempt 1 with deterministic seed")
	var outcome: Dictionary = await _force_world_battle_result(game2, true)
	_check(bool(outcome.get("ok", false)) and game2.session.world_encounter_cleared(PATROL_REF), "stale: victory clears encounter")
	await _free_game(resumed)
