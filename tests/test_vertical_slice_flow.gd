extends SceneTree
## Этап 4 (вертикальный срез, E2E headless): новая игра → лагерь → Врата →
## floor_001 → встреча в коридорах → бой существ контента → победа → возврат в
## комнату/позицию → награды/XP/память/флаги → сохранение → загрузка (встреча не
## повторяется); Хранитель → floor_cleared/Печать Хранителя/печать завершения;
## поражение → последствия без потерь → повтор; детерминизм seed.

const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const TEST_DIR := "user://vertical_slice_tests"
const SAVE_PATH := "user://vertical_slice_tests/slice_save.json"
const DET_A := "user://vertical_slice_tests/det_a.json"
const DET_B := "user://vertical_slice_tests/det_b.json"
const NEW_GAME_SEED := 424242
const PATROL_REF := "floors/floor_001/encounters/encounter_patrol_corridors"
const TRAINING_REF := "floors/floor_001/encounters/encounter_training_hall"
const KEEPER_REF := "floors/floor_001/encounters/encounter_ruin_keeper"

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
	await _test_main_slice()
	_cleanup()
	await _test_defeat_and_retry_slice()
	_cleanup()
	await _test_seed_determinism()
	_cleanup()
	print("\nVertical slice (stage 4) tests: %d passed, %d failed" % [_passed, _failed])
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

func _open_through_gate(game) -> bool:
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	var ws = game.view.world_screen
	await _teleport_room(game, "room_gate_path", Vector2(352, 122), "up")
	await _interact(game)
	await process_frame
	return ws.is_open() and ws.current_world_id() == "floor_001"

func _test_main_slice() -> void:
	var spawned: Dictionary = await _spawn_game()
	var game = spawned["game"]
	var ws = game.view.world_screen
	# 1) Новая игра → лагерь «Приют Подножия» → Врата → floor_001.
	_check(String(game.session.get_exploration_state().get("location_ref", "")) == "floors/camp_foothold", "slice: new game starts at camp")
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "slice: camp opened")
	var opened_floor: bool = await _open_through_gate(game)
	_check(opened_floor, "slice: camp → gate → floor_001")
	_check(ws.service.current_room_id() == "room_entrance_hall", "slice: floor_001 entrance room")
	# 2) Встреча в коридорах (патруль) → бой существ контента → победа → возврат.
	await _teleport_room(game, "room_ruined_corridors", Vector2(396, 150), "right")
	var xp_before: int = int((game.session.heroes[0] as Dictionary).get("xp", 0))
	var stress_before: int = int(((game.session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0))
	var step_result: Dictionary = _step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(not (step_result.get("encounter_requested", {}) as Dictionary).is_empty(), "slice: patrol trigger fired")
	_check(game.battle_running and game.is_world_battle_active(), "slice: battle started")
	_check(game.screen_stack.ids() == PackedStringArray(["main", "world", "battle"]), "slice: battle screen on stack")
	var request: Dictionary = game._world_battle.get("request", {})
	_check(String(request.get("encounter_ref", "")) == PATROL_REF, "slice: EncounterRequest patrol")
	_check(int(request.get("seed", 0)) == SeedPolicy.encounter_seed_for(game.session.world_seed, PATROL_REF, "floor_001_patrol", 1), "slice: seed deterministic")
	_check((request.get("enemies", []) as Array).size() == 2 and String((request.get("enemies", [])[0] as Dictionary).get("creature_id", "")) == "ruin_sentinel", "slice: enemy roster from content")
	var position_before_return: Vector2 = ws.service.position()
	_check(game.view.battle_orders_panel.visible, "slice: battle orders panel visible in world battle")
	var slice_order: Dictionary = game.issue_battle_order("hold_position")
	_check(bool(slice_order.get("ok", false)) and String(game.battle.active_order.get("id", "")) == "hold_position", "slice: battle order issued via API")
	var outcome: Dictionary = await _force_world_battle_result(game, true)
	_check(bool(outcome.get("ok", false)) and String(outcome.get("outcome", "")) == "victory", "slice: patrol victory")
	_check(not game.view.battle_orders_panel.visible and not game.view.compact_battle_orders_bar.visible, "slice: orders panel hidden after return to world")
	_check(ws.is_open() and not ws.is_paused() and ws.visible and game.screen_stack.ids() == PackedStringArray(["main", "world"]), "slice: returned to world")
	_check(ws.service.current_room_id() == "room_ruined_corridors" and ws.service.position().distance_to(position_before_return) < 0.01, "slice: same room/position after return")
	_check(ws.service.has_flag("cleared_patrol_corridors"), "slice: victory flag in domain")
	_check(game.session.world_encounter_cleared(PATROL_REF), "slice: cleared in session")
	_check((game.session.get_exploration_state().get("encounters_done", []) as Array).has(PATROL_REF), "slice: encounters_done updated")
	_check(int(outcome.get("xp_reward", 0)) > 0 and int((game.session.heroes[0] as Dictionary).get("xp", 0)) > xp_before, "slice: XP granted to hero")
	_check(_memory_count(game.session.heroes[0], "victory", PATROL_REF) == 1, "slice: victory memory added")
	_check(int(((game.session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0)) > stress_before, "slice: life state updated (stress increased)")
	_check(ws.dialogue_text().contains("Победа") and ws.dialogue_text().contains("Опыт"), "slice: reward/XP notice in world (%s)" % ws.dialogue_text())
	_check(bool((game.session.get_exploration_state().get("flags", {}) as Dictionary).get("cleared_patrol_corridors", false)), "slice: flag in exploration_state")
	_check(FileAccess.file_exists(SAVE_PATH), "slice: autosave written")
	var saved_payload: String = FileAccess.get_file_as_string(SAVE_PATH)
	_check(saved_payload.contains("\"schema_version\": 3") or saved_payload.contains("\"schema_version\":3"), "slice: save is schema v3")
	# 3) Кристалл памяти → сохранение; проверяем, что attempts/cleared сохранены.
	await _teleport_room(game, "room_ruined_corridors", Vector2(272, 150), "up")
	await _interact(game)
	_check(ws.dialogue_text().contains("Сохранение выполнено"), "slice: crystal save notice")
	var saved_json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH)) if FileAccess.file_exists(SAVE_PATH) else {}
	var saved_exploration: Dictionary = saved_json.get("exploration", {}) if typeof(saved_json.get("exploration", null)) == TYPE_DICTIONARY else {}
	_check((saved_exploration.get("encounters_done", []) as Array).has(PATROL_REF), "slice: save has encounters_done")
	_check(int(((saved_exploration.get("encounters", {}) as Dictionary).get(PATROL_REF, {}) as Dictionary).get("attempts", 0)) == 1, "slice: save has attempts for patrol")
	await _free_game(spawned)

	# 4) Загрузка: продолжение с сохранённой локации/комнаты/позиции; патруль не повторяется.
	var resumed: Dictionary = await _spawn_game()
	var game2 = resumed["game"]
	var ws2 = game2.view.world_screen
	_check(game2.session.world_encounter_cleared(PATROL_REF), "slice reload: cleared restored")
	_check(int((game2.session.get_exploration_state().get("encounters", {}) as Dictionary).get(PATROL_REF, {}).get("attempts", 0)) == 1, "slice reload: attempts restored")
	game2.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws2.is_open() and ws2.current_world_id() == "floor_001", "slice reload: opened saved floor_001 (%s)" % ws2.current_world_id())
	_check(ws2.service.current_room_id() == "room_ruined_corridors" and ws2.service.position().distance_to(Vector2(272, 150)) < 0.01, "slice reload: saved room/position restored")
	_check(ws2.service.has_flag("cleared_patrol_corridors"), "slice reload: domain flag restored")
	await _teleport_room(game2, "room_ruined_corridors", Vector2(396, 150), "right")
	var cleared_step: Dictionary = _step_and_handle(game2, 1.0, 0.0, 0.05)
	await process_frame
	_check((cleared_step.get("encounter_requested", {}) as Dictionary).is_empty(), "slice reload: cleared patrol not retriggered")
	_check(not game2.battle_running, "slice reload: no battle for cleared encounter")

	# 5) Хранитель руин: бой → floor_cleared/Печать Хранителя → печать завершения этажа.
	var gold_before_keeper: int = game2.gold
	await _teleport_room(game2, "room_guardian_hall", Vector2(200, 190), "right")
	var keeper_step: Dictionary = _step_and_handle(game2, 1.0, 0.0, 0.05)
	await process_frame
	_check(not (keeper_step.get("encounter_requested", {}) as Dictionary).is_empty(), "slice keeper: trigger fired")
	_check(game2.battle_running and game2.battle.enemies.size() == 1, "slice keeper: boss battle started")
	if game2.battle_running and game2.battle.enemies.size() == 1:
		_check(String(game2.battle.enemies[0].get("creature_id", "")) == "ruin_keeper" and String(game2.battle.enemies[0].get("variant", "")) == "keeper", "slice keeper: boss identity")
		_check(bool(game2.battle.enemies[0].get("is_boss", false)), "slice keeper: boss flag")
	var keeper_outcome: Dictionary = await _force_world_battle_result(game2, true)
	_check(bool(keeper_outcome.get("ok", false)) and bool(keeper_outcome.get("floor_cleared", false)), "slice keeper: victory + floor_cleared")
	var keeper_flags: Array = keeper_outcome.get("flags", [])
	_check(keeper_flags.has("guardian_defeated") and keeper_flags.has("floor_cleared") and keeper_flags.has("keeper_defeated_reward"), "slice keeper: flags guardian_defeated/floor_cleared/keeper_defeated_reward")
	_check(ws2.service.has_flag("guardian_defeated") and ws2.service.has_flag("floor_cleared"), "slice keeper: flags in domain")
	_check(game2.session.world_encounter_cleared(KEEPER_REF), "slice keeper: cleared in session")
	_check(game2.gold == gold_before_keeper + 80, "slice keeper: +80 gold (%d -> %d)" % [gold_before_keeper, game2.gold])
	_check(game2.session.get_world_items().has("keeper_sigil"), "slice keeper: Печать Хранителя item")
	_check(game2.session.world_reward_claimed("floors/floor_001/rewards/reward_guardian"), "slice keeper: reward_guardian claimed")
	_check(ws2.dialogue_text().contains("Этаж пройден") and ws2.dialogue_text().contains("Печать Хранителя"), "slice keeper: notice (%s)" % ws2.dialogue_text())
	_check(_memory_count(game2.session.heroes[0], "victory", KEEPER_REF) == 1, "slice keeper: victory memory")
	# Печать завершения этажа (объект) после победы над Хранителем.
	var gold_before_seal: int = game2.gold
	await _teleport_room(game2, "room_guardian_hall", Vector2(240, 160), "up")
	await _interact(game2)
	_check(ws2.service.has_flag("floor_001_completed"), "slice keeper: seal grants floor_001_completed")
	_check(game2.gold == gold_before_seal + 25, "slice keeper: seal reward +25 gold")
	_check(ws2.dialogue_text().contains("покорител"), "slice keeper: seal completion text (%s)" % ws2.dialogue_text())
	# Повторный вход в зону Хранителя не запускает бой.
	await _teleport_room(game2, "room_guardian_hall", Vector2(200, 190), "right")
	var keeper_again: Dictionary = _step_and_handle(game2, 1.0, 0.0, 0.05)
	await process_frame
	_check((keeper_again.get("encounter_requested", {}) as Dictionary).is_empty() and not game2.battle_running, "slice keeper: cleared boss not retriggered")
	# Сохранение и перезагрузка: floor_cleared/печать сохраняются, бой не повторяется.
	ws2.back_button.pressed.emit()
	await process_frame
	await process_frame
	_check(not ws2.is_open() and game2.screen_stack.current_id() == "main", "slice: closed world to menu")
	game2._on_save()
	await process_frame
	await _free_game(resumed)

	var final_spawn: Dictionary = await _spawn_game()
	var game3 = final_spawn["game"]
	var ws3 = game3.view.world_screen
	_check(game3.session.world_encounter_cleared(KEEPER_REF) and game3.session.world_encounter_cleared(PATROL_REF), "slice reload2: cleared encounters restored")
	_check(game3.session.world_reward_claimed("floors/floor_001/rewards/reward_guardian"), "slice reload2: keeper reward claim restored")
	_check((game3.session.get_exploration_state().get("flags", {}) as Dictionary).get("guardian_defeated", false) == true and (game3.session.get_exploration_state().get("flags", {}) as Dictionary).get("floor_001_completed", false) == true, "slice reload2: guardian/floor flags restored")
	game3.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws3.is_open() and ws3.service.has_flag("floor_cleared"), "slice reload2: domain floor_cleared restored")
	await _teleport_room(game3, "room_guardian_hall", Vector2(200, 190), "right")
	var keeper_again2: Dictionary = _step_and_handle(game3, 1.0, 0.0, 0.05)
	await process_frame
	_check((keeper_again2.get("encounter_requested", {}) as Dictionary).is_empty() and not game3.battle_running, "slice reload2: cleared boss not retriggered after load")
	await _free_game(final_spawn)

func _test_defeat_and_retry_slice() -> void:
	var spawned: Dictionary = await _spawn_game()
	var game = spawned["game"]
	var ws = game.view.world_screen
	await _open_through_gate(game)
	var stress_before: int = int(((game.session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0))
	var gold_before: int = game.gold
	await _teleport_room(game, "room_training_hall", Vector2(200, 170), "right")
	_step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(game.battle_running, "slice defeat: training battle started")
	var request1: Dictionary = game._world_battle.get("request", {})
	var seed1 := int(request1.get("seed", 0))
	var outcome: Dictionary = await _force_world_battle_result(game, false)
	_check(bool(outcome.get("ok", false)) and String(outcome.get("outcome", "")) == "defeat", "slice defeat: defeat applied")
	_check(game.session.heroes.size() == 1 and bool((game.session.heroes[0] as Dictionary).get("alive", false)), "slice defeat: hero not dead")
	_check(int((game.session.heroes[0] as Dictionary).get("hp", 0)) == int((game.session.heroes[0] as Dictionary).get("max_hp", 0)), "slice defeat: hero hp intact")
	_check(game.gold == gold_before, "slice defeat: no rewards")
	_check(not ws.service.has_flag("cleared_training_hall") and not game.session.world_encounter_cleared(TRAINING_REF), "slice defeat: encounter still not cleared")
	_check(int(((game.session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0)) > stress_before, "slice defeat: stress increased")
	_check(_memory_count(game.session.heroes[0], "defeat", TRAINING_REF) == 1, "slice defeat: defeat memory")
	_check(ws.dialogue_text().contains("Поражение") and ws.dialogue_text().contains("доступна для повтора"), "slice defeat: notice (%s)" % ws.dialogue_text())
	var room_spawns: Array = (ws.service.current_room_model().get("spawns", {}) as Dictionary).keys()
	room_spawns.sort()
	var first_spawn: Vector2 = ((ws.service.current_room_model().get("spawns", {}) as Dictionary)[room_spawns[0]] as Vector2) if not room_spawns.is_empty() else Vector2.ZERO
	_check(ws.service.current_room_id() == "room_training_hall" and ws.service.position().distance_to(first_spawn) < 0.01, "slice defeat: rolled back to room spawn")
	# Повтор: attempt 2, другой seed, победа.
	await _teleport_room(game, "room_training_hall", Vector2(200, 170), "right")
	var retry_step: Dictionary = _step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(not (retry_step.get("encounter_requested", {}) as Dictionary).is_empty(), "slice retry: trigger fired again")
	_check(game.battle_running, "slice retry: battle started")
	var request2: Dictionary = game._world_battle.get("request", {})
	_check(int(request2.get("attempt", 0)) == 2, "slice retry: attempt 2")
	_check(int(request2.get("seed", 0)) != seed1 and int(request2.get("seed", 0)) == SeedPolicy.encounter_seed_for(game.session.world_seed, TRAINING_REF, "floor_001_training", 2), "slice retry: new deterministic seed")
	var retry_outcome: Dictionary = await _force_world_battle_result(game, true)
	_check(bool(retry_outcome.get("ok", false)) and ws.service.has_flag("cleared_training_hall") and game.session.world_encounter_cleared(TRAINING_REF), "slice retry: victory clears encounter")
	_check(int(retry_outcome.get("attempt", 0)) == 2 and int((game.session.get_exploration_state().get("encounters", {}) as Dictionary).get(TRAINING_REF, {}).get("attempts", 0)) == 2, "slice retry: attempt 2 recorded")
	_check(int((game.session.heroes[0] as Dictionary).get("xp", 0)) > 0, "slice retry: xp granted after retry victory")
	await _free_game(spawned)

func _test_seed_determinism() -> void:
	var first: Dictionary = await _spawn_game(DET_A)
	var game_a = first["game"]
	var req_a: Dictionary = game_a.session.build_encounter_request(TRAINING_REF, {"room_ref": "floors/floor_001/rooms/room_training_hall", "trigger_id": "trigger_training_encounter", "source": "trigger"})
	await _free_game(first)
	var second: Dictionary = await _spawn_game(DET_B)
	var game_b = second["game"]
	var req_b: Dictionary = game_b.session.build_encounter_request(TRAINING_REF, {"room_ref": "floors/floor_001/rooms/room_training_hall", "trigger_id": "trigger_training_encounter", "source": "trigger"})
	await _free_game(second)
	_check(bool(req_a.get("ok", false)) and bool(req_b.get("ok", false)), "determinism: requests built in two sessions")
	_check(_requests_same_seed(req_a, req_b), "determinism: identical EncounterRequest seed in two fresh sessions with same seed")
	_check(JSON.stringify(req_a.get("request", {})) == JSON.stringify(req_b.get("request", {})), "determinism: full request JSON equal")

func _requests_same_seed(req_a: Dictionary, req_b: Dictionary) -> bool:
	return int((req_a.get("request", {}) as Dictionary).get("seed", 0)) > 0 and int((req_a.get("request", {}) as Dictionary).get("seed", 0)) == int((req_b.get("request", {}) as Dictionary).get("seed", 0))
