extends SceneTree
## Этап N1: E2E автономной экспедиции на floor_001 без ручного управления:
## хаб -> Врата -> floor_001 (наблюдатель) -> ИИ сам проходит Входной зал ->
## Учебный зал (малый механизм) -> Коридоры -> Механический мост (большой
## механизм/мост) -> дверь Архива -> Архив (записи/сундук) -> Зал Хранителя
## (встреча/бой с детерминированным seed) -> печать этажа; сохранение и загрузка;
## смена приоритета («К цели») и отзыв/отступление отряда.

const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const TEST_DIR := "user://autonomous_floor_001_tests"
const SAVE_MAIN := "user://autonomous_floor_001_tests/main.json"
const SAVE_GOAL := "user://autonomous_floor_001_tests/goal.json"
const SAVE_RETREAT := "user://autonomous_floor_001_tests/retreat.json"
const SAVE_WITHDRAW := "user://autonomous_floor_001_tests/withdraw.json"
const NEW_GAME_SEED := 424242
const MAX_STEPS := 40000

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
	await _test_explore_main_flow()
	_cleanup()
	await _test_reach_goal_priority_flow()
	_cleanup()
	await _test_retreat_priority_flow()
	_cleanup()
	await _test_withdraw_flow()
	_cleanup()
	print("\nAutonomous floor_001 E2E tests: %d passed, %d failed" % [_passed, _failed])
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

func _spawn_game(save_path: String, force_manual: bool = false):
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
	# Этап N2: хаб автономный; legacy-вход через Врата клавишей E — debug-флаг
	# (для проверки перезагрузки сохранённого этажа — force_manual = false).
	game.force_manual_world = force_manual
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

func _open_floor_via_gate(game) -> bool:
	# Этап N2: автономный хаб — вход на этаж через клик по маркеру Врат
	# (в комнате тропы к Вратам), без ручного джойстика/клавиши действия.
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	var ws = game.view.world_screen
	if not ws.is_open() or ws.current_world_id() != "camp_foothold":
		return false
	ws.service.enter_room("room_gate_path", "spawn_from_camp")
	ws._on_room_changed(ws.service.current_room_model(), "")
	await process_frame
	ws.press_hub_marker("hub_tower_gate")
	await process_frame
	await process_frame
	await process_frame
	return ws.is_open() and ws.current_world_id() == "floor_001"

func _force_world_battle_victory(game) -> Dictionary:
	if game.battle == null or not game.battle_running:
		return {}
	for enemy in game.battle.enemies:
		enemy["hp"] = 0
		enemy["alive"] = false
	game.battle._check_end()
	await process_frame
	await process_frame
	var outcome: Dictionary = game.continue_world_after_battle()
	await process_frame
	await process_frame
	return outcome

## Прогон автономной экспедиции фиксированными шагами наблюдателя (без ручного
## ввода): встречи завершаются существующим детерминированным боем (как в
## вертикальном срезе — принудительная победа), диалоги закрываются.
func _run_autonomous(game, ws, max_steps: int = MAX_STEPS) -> Dictionary:
	var battle_requests: Array = []
	var steps := 0
	while steps < max_steps:
		if not ws.is_open() or ws.current_world_id() != "floor_001":
			break
		if game.is_world_battle_active():
			if typeof(game._world_battle.get("request", null)) == TYPE_DICTIONARY:
				battle_requests.append((game._world_battle.get("request") as Dictionary).duplicate(true))
			await _force_world_battle_victory(game)
			if ws.dialogue_active():
				ws.close_dialogue()
			continue
		if ws.dialogue_active():
			ws.close_dialogue()
			continue
		if ws.director == null or ws.director.current_status() != "active":
			break
		steps += 1
		ws._observer_step()
		if ws.dialogue_active():
			ws.close_dialogue()
	return {"battle_requests": battle_requests, "steps": steps}

func _encounter_salt(game, encounter_id: String) -> String:
	var ws = game.view.world_screen
	if ws != null and ws.service != null:
		var model: Dictionary = ws.service.encounter_model(encounter_id)
		return String(model.get("seed_salt", ""))
	return ""

func _test_explore_main_flow() -> void:
	var spawned: Dictionary = await _spawn_game(SAVE_MAIN)
	var game = spawned["game"]
	var ws = game.view.world_screen
	var intents: Array = []
	var gold_start: int = int(game.session.gold)
	game.session.event_bus.subscribe("intent_decided", func(payload: Dictionary) -> void: intents.append(payload))
	var opened: bool = await _open_floor_via_gate(game)
	_check(opened, "main: camp hub -> gate -> floor_001")
	if not opened:
		await _free_game(spawned)
		return
	_check(ws.is_observer_mode() and ws.director != null, "main: floor_001 opened in observer mode (no manual control)")
	var run = await _run_autonomous(game, ws)
	_check(intents.size() >= 5, "main: intent_decided published while observing (%d)" % intents.size())
	if intents.size() >= 1:
		var first_payload: Dictionary = intents[0]
		var first_decision: Dictionary = first_payload.get("decision", {})
		_check(String(first_payload.get("summary", "")) != "" and String(first_decision.get("reason", "")) != "" and typeof(first_decision.get("score_factors", null)) == TYPE_DICTIONARY, "main: first intent explainable with factors")
	_check(ws.director.current_status() == "completed" and ws.director.status_reason() == "floor_explored", "main: AI completed floor exploration (%s/%s, steps %d)" % [ws.director.current_status(), ws.director.status_reason(), int(run["steps"])])
	var service = ws.service
	var visited: Array = service.visited_rooms()
	for room_id in ["room_entrance_hall", "room_training_hall", "room_ruined_corridors", "room_mechanical_bridge", "room_archive", "room_guardian_hall", "room_secret_vault"]:
		_check(visited.has(room_id), "main: visited %s" % room_id)
	var flags: Dictionary = service.flags()
	for flag in ["gear_alpha_on", "gear_beta_on", "bridge_extended", "secret_passage_open", "guardian_defeated", "floor_001_completed", "read_archive_note_1", "read_archive_note_2", "read_archive_note_3", "read_archive_note_4"]:
		_check(bool(flags.get(flag, false)), "main: flag %s set" % flag)
	var objects: Dictionary = service.object_states()
	for object_id in ["object_gear_alpha", "object_gear_beta", "object_chest_corridors", "object_chest_training", "object_chest_archive", "object_chest_secret_vault", "object_guardian_seal"]:
		var persistence_id := "floors/floor_001/objects/%s" % object_id
		_check(objects.has(persistence_id) and int((objects[persistence_id] as Dictionary).get("interactions", 0)) >= 1, "main: interacted with %s" % object_id)
	# Встречи пройдены существующим боем (EncounterRequest с детерминированным seed).
	var requests: Array = run["battle_requests"] as Array
	_check(requests.size() >= 3, "main: battles fought through EncounterRequest (%d)" % requests.size())
	var seen_refs := {}
	for raw_request in requests:
		var request: Dictionary = raw_request
		var enc_ref := String(request.get("encounter_ref", ""))
		var enc_id := String(request.get("encounter_id", ""))
		seen_refs[enc_ref] = true
		var expected_seed: int = SeedPolicy.encounter_seed_for(game.session.world_seed, enc_ref, _encounter_salt(game, enc_id), maxi(1, int(request.get("attempt", 1))))
		_check(int(request.get("seed", 0)) == expected_seed, "main: deterministic seed for %s (%d == %d)" % [enc_ref, int(request.get("seed", 0)), expected_seed])
		_check((request.get("enemies", []) as Array).size() >= 1, "main: encounter %s has enemy roster" % enc_ref)
	_check(seen_refs.has("floors/floor_001/encounters/encounter_ruin_keeper"), "main: ruin keeper encounter fought")
	_check((seen_refs.has("floors/floor_001/encounters/encounter_training_hall")), "main: training hall encounter fought")
	_check(game.session.world_encounter_cleared("floors/floor_001/encounters/encounter_ruin_keeper"), "main: keeper encounter cleared in session")
	_check(game.session.world_reward_claimed("floors/floor_001/rewards/reward_guardian"), "main: reward_guardian claimed")
	_check(game.session.world_reward_claimed("floors/floor_001/rewards/reward_floor_clear"), "main: reward_floor_clear claimed")
	_check(game.session.world_reward_claimed("floors/floor_001/rewards/reward_archive_chest"), "main: reward_archive_chest claimed")
	_check(game.session.world_reward_claimed("floors/floor_001/rewards/reward_secret_chest"), "main: reward_secret_chest claimed")
	_check(game.session.world_reward_claimed("floors/floor_001/rewards/reward_bridge_puzzle"), "main: reward_bridge_puzzle claimed")
	# Сохранение состояния.
	game._sync_world_state()
	_check(game.session.save_progress(), "main: save_progress ok")
	_check(FileAccess.file_exists(SAVE_MAIN), "main: save file exists")
	var saved_text := FileAccess.get_file_as_string(SAVE_MAIN)
	_check(saved_text.contains("\"schema_version\": 3") or saved_text.contains("\"schema_version\":3"), "main: save schema v3")
	_check(saved_text.contains("floor_001_completed") and saved_text.contains("guardian_defeated"), "main: save contains floor completion flags")
	# Загрузка: этаж восстановлен, ИИ не повторяет использованные объекты/награды.
	var gold_before_reload: int = int(game.session.gold)
	var spawned2: Dictionary = await _spawn_game(SAVE_MAIN, false)
	var game2 = spawned2["game"]
	var ws2 = game2.view.world_screen
	game2.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws2.is_open() and ws2.current_world_id() == "floor_001", "reload: opened saved floor_001 (%s)" % ws2.current_world_id())
	_check(ws2.is_observer_mode() and ws2.director != null, "reload: observer mode restored for floor_001")
	var reward_guardian_before: bool = game2.session.world_reward_claimed("floors/floor_001/rewards/reward_guardian")
	_check(reward_guardian_before, "reload: reward claims restored")
	var chest_state_before: Dictionary = ws2.service.object_states().get("floors/floor_001/objects/object_chest_archive", {})
	_check(int(chest_state_before.get("interactions", 0)) == 1, "reload: chest archive interactions restored (%s)" % str(chest_state_before))
	var gold_after_load: int = int(game2.session.gold)
	for i in range(400):
		if ws2.dialogue_active():
			ws2.close_dialogue()
			continue
		if ws2.director != null and ws2.director.current_status() != "active":
			break
		ws2._observer_step()
	_check(ws2.director == null or ws2.director.current_status() == "completed" or ws2.director.current_status() == "blocked", "reload: AI finishes or stops without hanging (%s/%s)" % [ws2.director.current_status() if ws2.director != null else "null", ws2.director.status_reason() if ws2.director != null else ""])
	var chest_state_after: Dictionary = ws2.service.object_states().get("floors/floor_001/objects/object_chest_archive", {})
	_check(int(chest_state_after.get("interactions", 0)) == 1, "reload: used chest not re-opened (%s)" % str(chest_state_after))
	_check(int(game2.session.gold) == gold_after_load, "reload: rewards not duplicated (%d == %d)" % [int(game2.session.gold), gold_after_load])
	_check(gold_before_reload > gold_start, "main: exploration granted gold rewards (%d -> %d)" % [gold_start, gold_before_reload])
	await _free_game(spawned2)
	await _free_game(spawned)

# --- Приоритет «К цели»: короче и без чтения всех записок Архива ---------------------

func _test_reach_goal_priority_flow() -> void:
	var spawned: Dictionary = await _spawn_game(SAVE_GOAL)
	var game = spawned["game"]
	var ws = game.view.world_screen
	var opened: bool = await _open_floor_via_gate(game)
	_check(opened, "goal: floor opened")
	if not opened:
		await _free_game(spawned)
		return
	_check(ws.set_priority("reach_goal"), "goal: priority switched to reach_goal")
	_check(ws.current_priority() == "reach_goal", "goal: current priority reach_goal")
	var run = await _run_autonomous(game, ws)
	_check(ws.director.current_status() == "completed" and ws.director.status_reason() == "goal_reached", "goal: AI completed with goal_reached (%s/%s, steps %d)" % [ws.director.current_status(), ws.director.status_reason(), int(run["steps"])])
	var service = ws.service
	_check((service.visited_rooms() as Array).has("room_guardian_hall"), "goal: guardian hall reached")
	_check(service.has_flag("bridge_extended") and service.has_flag("floor_001_completed"), "goal: bridge solved and floor completed")
	_check(not service.has_flag("read_archive_note_1"), "goal: archive notes skipped (not needed for goal)")
	_check(game.session.world_reward_claimed("floors/floor_001/rewards/reward_floor_clear"), "goal: floor clear reward claimed")
	var requests: Array = run["battle_requests"] as Array
	_check(requests.size() >= 1, "goal: at least keeper encounter fought (%d battles)" % requests.size())
	await _free_game(spawned)

# --- Приоритет «Отступить»: возврат к выходу с этажа -> хаб -------------------------

func _test_retreat_priority_flow() -> void:
	var spawned: Dictionary = await _spawn_game(SAVE_RETREAT)
	var game = spawned["game"]
	var ws = game.view.world_screen
	var opened: bool = await _open_floor_via_gate(game)
	_check(opened, "retreat: floor opened")
	if not opened:
		await _free_game(spawned)
		return
	# Переключение приоритета UI-циклом: explore_all -> seek -> reach -> retreat.
	_check(ws.cycle_priority() == "seek_treasure", "retreat: cycle 1 seek_treasure")
	_check(ws.cycle_priority() == "reach_goal", "retreat: cycle 2 reach_goal")
	_check(ws.cycle_priority() == "retreat", "retreat: cycle 3 retreat")
	_check(ws.observer_hud.priority_button.text.contains("Отступить"), "retreat: HUD shows retreat priority")
	var steps := 0
	while steps < 5000 and ws.is_open() and ws.current_world_id() == "floor_001":
		if ws.dialogue_active():
			ws.close_dialogue()
			continue
		if ws.director == null or ws.director.current_status() == "completed" or ws.director.current_status() == "blocked":
			break
		ws._observer_step()
		steps += 1
		if ws.current_world_id() != "floor_001":
			break
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "retreat: returned to camp hub (%s, steps %d)" % [ws.current_world_id(), steps])
	_check(FileAccess.file_exists(SAVE_RETREAT), "retreat: autosave written on travel")
	await _free_game(spawned)

# --- Отзыв отряда командиром: возврат в хаб без потери сохранения --------------------

func _test_withdraw_flow() -> void:
	var spawned: Dictionary = await _spawn_game(SAVE_WITHDRAW)
	var game = spawned["game"]
	var ws = game.view.world_screen
	var opened: bool = await _open_floor_via_gate(game)
	_check(opened, "withdraw: floor opened")
	if not opened:
		await _free_game(spawned)
		return
	# Немного автономного продвижения (герой успевает взаимодействовать/двигаться).
	var start_positions: Vector2 = ws.service.position()
	var start_states: int = ws.service.object_states().size()
	for i in range(500):
		if ws.dialogue_active():
			ws.close_dialogue()
			continue
		if game.is_world_battle_active():
			await _force_world_battle_victory(game)
			continue
		ws._observer_step()
		if ws.director == null or ws.director.current_status() != "active":
			break
	var moved: bool = ws.service.position() != start_positions or ws.service.object_states().size() > start_states
	_check(moved, "withdraw: AI made progress before recall")
	ws.observer_hud.withdraw_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "withdraw: returned to camp hub (%s)" % ws.current_world_id())
	_check(FileAccess.file_exists(SAVE_WITHDRAW), "withdraw: save exists after recall")
	var saved_text := FileAccess.get_file_as_string(SAVE_WITHDRAW)
	_check(saved_text.contains("floors/floor_001"), "withdraw: floor_001 progress kept in save")
	var session_state: Dictionary = game.session.get_exploration_state()
	_check((session_state.get("visited_locations", []) as Array).has("floors/floor_001"), "withdraw: visited_locations keeps floor_001 (%s)" % str(session_state.get("visited_locations", [])))
	_check(String(session_state.get("location_ref", "")) == "floors/camp_foothold", "withdraw: current location is camp after recall (%s)" % String(session_state.get("location_ref", "")))
	await _free_game(spawned)
