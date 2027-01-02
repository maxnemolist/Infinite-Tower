extends SceneTree
## Этап 3 (Save v3): персистентность мира/исследования 2B и сквозные сценарии.
## 1) Headless E2E: новая игра → лагерь → Врата → floor_001 → механизм/мост →
##    сундуки → встреча → сохранение у Кристалла → новая сессия/загрузка →
##    восстановление позиции/комнаты/флагов/объектов/встреч/наград/золота/
##    предметов/героев/отношений → повторный сундук без награды → возврат в
##    лагерь → сохранение/загрузка.
## 2) v2-сейв загружается, игра продолжается, новое сохранение — v3.
## 3) Неизвестные id контента в exploration сохраняются; narrative/presentation
##    дефолты.
## 4) Секция npcs обновляется при разговоре с Бранном и переживает перезапуск.

const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")
const SaveMigrations = preload("res://scripts/infrastructure/save_migrations.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const NEW_GAME_SEED := 424242
const TEST_DIR := "user://world_persistence_tests"
const PERSIST_SAVE := "user://world_persistence_tests/persist.json"
const V2_SAVE := "user://world_persistence_tests/v2.json"
const UNKNOWN_SAVE := "user://world_persistence_tests/unknown.json"
const NPC_SAVE := "user://world_persistence_tests/npc.json"
const ENCOUNTER_SAVE := "user://world_persistence_tests/encounters_done.json"
const ROOM_FALLBACK_SAVE := "user://world_persistence_tests/room_fallback.json"
const AUTOSAVE_FAIL_SAVE := "user://world_persistence_tests/autosave_fail.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	await _test_e2e_floor_roundtrip_restart()
	await _test_v2_save_loads_and_continues()
	await _test_unknown_ids_and_defaults()
	await _test_npcs_talk_saved_and_restored()
	await _test_encounters_done_and_room_fallback()
	await _test_autosave_failure_reported()
	_cleanup()
	print("\nWorld persistence tests: %d passed, %d failed" % [_passed, _failed])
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

func _canonical(value: Variant) -> String:
	if typeof(value) == TYPE_DICTIONARY:
		var keys: Array = (value as Dictionary).keys()
		keys.sort_custom(func(a, b): return String(a) < String(b))
		var parts: Array[String] = []
		for key in keys:
			parts.append(JSON.stringify(String(key)) + ":" + _canonical((value as Dictionary)[key]))
		return "{" + ",".join(parts) + "}"
	if typeof(value) == TYPE_ARRAY:
		var parts: Array[String] = []
		for item in (value as Array):
			parts.append(_canonical(item))
		return "[" + ",".join(parts) + "]"
	if typeof(value) == TYPE_INT:
		return str(int(value))
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		if is_finite(number) and number == floor(number) and absf(number) <= 9007199254740992.0:
			return str(int(number))
		return str(number)
	if typeof(value) == TYPE_BOOL:
		return "true" if bool(value) else "false"
	if typeof(value) == TYPE_STRING:
		return JSON.stringify(String(value))
	return str(value)

func _read_json(path: String) -> Dictionary:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return raw if typeof(raw) == TYPE_DICTIONARY else {}

func _spawn_game(viewport_size: Vector2i, save_path: String):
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

## Этап 4: принудительное завершение боя из мира (победа/поражение) и возврат.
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

# --- 1) E2E: floor_001 → сохранение → перезапуск → продолжение → лагерь ---------------

func _test_e2e_floor_roundtrip_restart() -> void:
	_cleanup()
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720), PERSIST_SAVE)
	var game = spawned["game"]
	var ws = game.view.world_screen
	# Новая игра: дефолты v3.
	_check(String(game.session.get_exploration_state().get("location_ref", "")) == "floors/camp_foothold", "e2e: new game exploration default camp")
	_check(String(game.session.get_exploration_state().get("room_ref", "x")) == "", "e2e: new game room_ref empty (entry spawn)")
	_check(game.session.get_npcs_state().is_empty() and game.session.get_narrative_state().is_empty() == false, "e2e: npcs empty, narrative defaults present")
	_check(String(game.session.get_presentation_state().get("locale", "")) == "ru", "e2e: presentation default locale ru")
	# Лагерь → Врата → floor_001.
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold" and ws.service.current_room_id() == "room_camp_center", "e2e: new game opens camp center")
	_check(ws.service.position().distance_to(Vector2(368, 400)) < 0.01, "e2e: camp entry position (%s)" % str(ws.service.position()))
	await _teleport_room(game, "room_gate_path", Vector2(352, 122), "up")
	await _interact(game)
	_check(ws.current_world_id() == "floor_001" and ws.service.current_room_id() == "room_entrance_hall", "e2e: gate travels to floor_001")
	_check(FileAccess.file_exists(PERSIST_SAVE), "e2e: travel autosave writes save file")
	var travel_saved := _read_json(PERSIST_SAVE)
	_check(int(travel_saved.get("schema_version", 0)) == 3, "e2e: autosave is schema v3")
	_check(String((travel_saved.get("exploration", {}) as Dictionary).get("location_ref", "")) == "floors/floor_001", "e2e: autosave captures current location floor_001")

	# Сундук коридоров (+35 золота).
	var gold_start: int = game.gold
	await _teleport_room(game, "room_ruined_corridors", Vector2(112, 140), "up")
	await _interact(game)
	_check(game.gold == gold_start + 35, "e2e: corridors chest grants 35 gold (%d -> %d)" % [gold_start, game.gold])
	_check(ws.service.has_flag("opened_chest_corridors"), "e2e: corridors chest flag set")
	# Автосохранение после награды (без Кристалла) уже записало v3 на диск.
	var reward_autosave := _read_json(PERSIST_SAVE)
	var reward_autosave_exploration: Dictionary = reward_autosave.get("exploration", {})
	_check(bool((reward_autosave_exploration.get("flags", {}) as Dictionary).get("opened_chest_corridors", false)), "e2e: reward autosave persists flag without crystal")
	_check((reward_autosave_exploration.get("reward_claims", {}) as Dictionary).has("floors/floor_001/rewards/reward_corridors_chest"), "e2e: reward autosave persists reward claim without crystal")
	_check(int(reward_autosave.get("gold", 0)) == game.gold, "e2e: reward autosave persists gold")
	# Учебный зал: малый механизм + сундук с предметом.
	await _teleport_room(game, "room_training_hall", Vector2(208, 140), "up")
	await _interact(game)
	_check(ws.service.has_flag("gear_alpha_on"), "e2e: gear alpha activated")
	await _teleport_room(game, "room_training_hall", Vector2(80, 140), "up")
	await _interact(game)
	_check(game.gold == gold_start + 35 + 15, "e2e: training chest grants +15 gold (%d)" % game.gold)
	_check(game.session.get_world_items().has("blue_crystal"), "e2e: blue_crystal item granted")
	_check(ws.service.has_flag("opened_chest_training"), "e2e: training chest flag set")
	# Встреча Учебного зала (этап 4): триггер → бой существ контента
	# (training_automaton/stone_guard + ruin_sentinel/patrol) → победа → возврат.
	await _teleport_room(game, "room_training_hall", Vector2(200, 170), "right")
	var enc_step: Dictionary = _step_and_handle(game, 1.0, 0.0, 0.05)
	await process_frame
	_check(not (enc_step.get("encounter_requested", {}) as Dictionary).is_empty(), "e2e: training encounter trigger fired")
	_check(game.battle_running and game.is_world_battle_active(), "e2e: training encounter starts world battle")
	_check(game.battle != null and game.battle.enemies.size() == 2, "e2e: training battle roster size 2")
	if game.battle != null and game.battle.enemies.size() == 2:
		_check(String(game.battle.enemies[0].get("creature_id", "")) == "training_automaton" and String(game.battle.enemies[0].get("variant", "")) == "stone_guard", "e2e: training automaton identity")
		_check(String(game.battle.enemies[1].get("creature_id", "")) == "ruin_sentinel", "e2e: training sentinel identity")
	var encounter_result: Dictionary = await _force_world_battle_result(game, true)
	_check(bool(encounter_result.get("ok", false)) and String(encounter_result.get("outcome", "")) == "victory", "e2e: training encounter completes")
	_check(ws.is_open() and not ws.is_paused() and game.screen_stack.current_id() == "world", "e2e: returned to world after encounter battle")
	_check(ws.service.has_flag("cleared_training_hall"), "e2e: encounter victory flag applied")
	_check(int(encounter_result.get("xp_reward", 0)) > 0 and int(encounter_result.get("xp_applied", 0)) >= 1, "e2e: encounter grants XP")
	var encounter_autosave := _read_json(PERSIST_SAVE)
	var encounter_autosave_exploration: Dictionary = encounter_autosave.get("exploration", {})
	_check((encounter_autosave_exploration.get("encounters_done", []) as Array).has("floors/floor_001/encounters/encounter_training_hall"), "e2e: encounter autosave persists encounters_done without crystal")
	_check(bool((encounter_autosave_exploration.get("flags", {}) as Dictionary).get("cleared_training_hall", false)), "e2e: encounter autosave persists victory flag")
	_check(int(((encounter_autosave_exploration.get("encounters", {}) as Dictionary).get("floors/floor_001/encounters/encounter_training_hall", {}) as Dictionary).get("attempts", 0)) == 1, "e2e: encounter attempts persisted")
	# Механический мост: рычаг (нужен gear_alpha_on) → bridge_extended + награда пазла.
	await _teleport_room(game, "room_mechanical_bridge", Vector2(160, 220), "up")
	var gold_before_reward: int = game.gold
	await _interact(game)
	_check(ws.service.has_flag("bridge_extended") and ws.service.has_flag("gear_beta_on"), "e2e: bridge extended")
	_check(game.gold == gold_before_reward + 20, "e2e: bridge puzzle reward gold +20 got %d" % game.gold)
	# Кристалл памяти: сохранение (точка сохранения) в коридорах.
	await _teleport_room(game, "room_ruined_corridors", Vector2(272, 150), "up")
	_check(ws.prompt_text() == "E — Коснуться Кристалла памяти", "e2e: crystal prompt (%s)" % ws.prompt_text())
	await _interact(game)
	_check(ws.service.has_flag("used_save_crystal"), "e2e: save crystal used flag")
	_check(ws.dialogue_text().contains("Сохранение выполнено"), "e2e: crystal save notice (%s)" % ws.dialogue_text())
	var gold_saved: int = game.gold
	var heroes_saved: String = _canonical(game.session.heroes)
	var flags_saved: Dictionary = ws.service.flags()
	_check(bool(flags_saved.get("gear_alpha_on", false)) and bool(flags_saved.get("bridge_extended", false)) and bool(flags_saved.get("opened_chest_training", false)) and bool(flags_saved.get("cleared_training_hall", false)) and bool(flags_saved.get("used_save_crystal", false)), "e2e: expected flags set before save")
	var saved_file := _read_json(PERSIST_SAVE)
	_check(int(saved_file.get("schema_version", 0)) == 3, "e2e: crystal save schema 3")
	_check(String(saved_file.get("content_version", "")) == game.session.current_content_version() and String(saved_file.get("content_version", "")) == "0.6.0", "e2e: content_version saved (%s)" % String(saved_file.get("content_version", "")))
	_check(int(saved_file.get("world_seed", 0)) == game.session.world_seed and int(saved_file.get("world_seed", 0)) > 0, "e2e: world_seed saved")
	var saved_exploration: Dictionary = saved_file.get("exploration", {})
	_check(String(saved_exploration.get("location_ref", "")) == "floors/floor_001", "e2e: saved location_ref floor_001")
	_check(String(saved_exploration.get("room_ref", "")) == "floors/floor_001/rooms/room_ruined_corridors", "e2e: saved room_ref corridors")
	var saved_position: Dictionary = saved_exploration.get("position", {})
	_check(is_equal_approx(float(saved_position.get("x", 0.0)), 272.0) and is_equal_approx(float(saved_position.get("y", 0.0)), 150.0), "e2e: saved position (272,150) (%s)" % str(saved_position))
	_check(String(saved_exploration.get("facing", "")) == "up", "e2e: saved facing up")
	_check(String(saved_exploration.get("leader_hero_id", "")) == String((game.session.heroes[0] as Dictionary).get("id", "")), "e2e: saved leader_hero_id")
	var saved_visited: Array = saved_exploration.get("visited_locations", [])
	_check(saved_visited.has("floors/camp_foothold") and saved_visited.has("floors/floor_001"), "e2e: visited_locations camp+floor_001")
	var saved_rooms: Dictionary = saved_exploration.get("rooms", {})
	_check(bool((saved_rooms.get("floors/floor_001/rooms/room_ruined_corridors", {}) as Dictionary).get("visited", false)), "e2e: saved rooms includes corridors visited")
	_check(bool((saved_rooms.get("floors/floor_001/rooms/room_training_hall", {}) as Dictionary).get("visited", false)), "e2e: saved rooms includes training hall")
	var saved_objects: Dictionary = saved_exploration.get("objects", {})
	_check((saved_objects.get("floors/floor_001/objects/object_chest_corridors", {}) as Dictionary).get("interactions", 0) == 1, "e2e: saved object chest corridors interactions 1")
	_check((saved_objects.get("floors/floor_001/objects/object_chest_training", {}) as Dictionary).get("interactions", 0) == 1, "e2e: saved object chest training interactions 1")
	_check((saved_objects.get("floors/floor_001/objects/object_gear_alpha", {}) as Dictionary).get("interactions", 0) == 1, "e2e: saved object gear alpha interactions 1")
	_check((saved_objects.get("floors/floor_001/objects/object_save_crystal", {}) as Dictionary).get("interactions", 0) == 1, "e2e: saved object save crystal interactions 1")
	var saved_flags: Dictionary = saved_exploration.get("flags", {})
	for flag_name in ["gear_alpha_on", "bridge_extended", "opened_chest_corridors", "opened_chest_training", "cleared_training_hall", "used_save_crystal"]:
		_check(bool(saved_flags.get(flag_name, false)), "e2e: saved flag %s" % flag_name)
	var saved_encounters_done: Array = saved_exploration.get("encounters_done", [])
	_check(saved_encounters_done.has("floors/floor_001/encounters/encounter_training_hall"), "e2e: encounters_done contains training encounter")
	var saved_encounters: Dictionary = saved_exploration.get("encounters", {})
	_check(bool((saved_encounters.get("floors/floor_001/encounters/encounter_training_hall", {}) as Dictionary).get("cleared", false)), "e2e: encounters map cleared training")
	var saved_claims: Dictionary = saved_exploration.get("reward_claims", {})
	for reward_ref in ["floors/floor_001/rewards/reward_corridors_chest", "floors/floor_001/rewards/reward_training_chest", "floors/floor_001/rewards/reward_bridge_puzzle"]:
		_check(bool(saved_claims.get(reward_ref, false)), "e2e: saved reward claim %s" % reward_ref)
	var saved_items: Dictionary = saved_exploration.get("world_items", {})
	_check(int((saved_items.get("blue_crystal", {}) as Dictionary).get("quantity", 0)) == 1, "e2e: saved world_items blue_crystal")
	_check(int(saved_file.get("gold", 0)) == gold_saved, "e2e: saved gold matches (%d)" % gold_saved)
	await _free_game(spawned)

	# Новая сессия: загрузка сохранения.
	var resumed: Dictionary = await _spawn_game(Vector2i(1280, 720), PERSIST_SAVE)
	var game2 = resumed["game"]
	var ws2 = game2.view.world_screen
	_check(game2.gold == gold_saved, "reload: gold restored (%d vs %d)" % [game2.gold, gold_saved])
	_check(_canonical(game2.session.heroes) == heroes_saved, "reload: heroes/relationships/state restored identically")
	_check(game2.session.get_world_items().has("blue_crystal"), "reload: world items restored")
	_check(game2.session.world_reward_claimed("floors/floor_001/rewards/reward_corridors_chest"), "reload: reward claims restored")
	_check(game2.session.world_encounter_cleared("floors/floor_001/encounters/encounter_training_hall"), "reload: encounter clears restored")
	_check(int(game2.session.world_seed) == int(saved_file.get("world_seed", 0)), "reload: world_seed restored")
	_check(String(game2.session.get_exploration_state().get("room_ref", "")) == "floors/floor_001/rooms/room_ruined_corridors", "reload: exploration_state restored before opening world")
	# «В лагерь/Исследовать» открывает сохранённую локацию/комнату/позицию.
	game2.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws2.is_open() and ws2.current_world_id() == "floor_001", "reload: reopened saved floor_001 (%s)" % ws2.current_world_id())
	_check(ws2.service.current_room_id() == "room_ruined_corridors" and ws2.room_label.text == "Разрушенные коридоры", "reload: restored saved room corridors (%s)" % ws2.service.current_room_id())
	_check(ws2.service.position().distance_to(Vector2(272, 150)) < 0.01, "reload: restored saved position (%s)" % str(ws2.service.position()))
	_check(ws2.service.facing() == "up", "reload: restored facing (%s)" % ws2.service.facing())
	for flag_name in ["gear_alpha_on", "bridge_extended", "gear_beta_on", "opened_chest_corridors", "opened_chest_training", "cleared_training_hall"]:
		_check(ws2.service.has_flag(flag_name), "reload: domain flag restored %s" % flag_name)
	_check(bool((ws2.service.object_states().get("floors/floor_001/objects/object_chest_corridors", {}) as Dictionary).get("interactions", 0) == 1), "reload: domain object interaction count restored")
	_check(bool((ws2.service.encounter_states().get("encounter_training_hall", {}) as Dictionary).get("cleared", false)), "reload: domain encounter cleared restored")

	# Повторный сундук не даёт награду (ни золота, ни предмета).
	var reward_events: Array = []
	game2.session.event_bus.subscribe("world_reward_granted", func(payload: Dictionary) -> void: reward_events.append(payload))
	var gold_after_reload: int = game2.gold
	await _teleport_room(game2, "room_ruined_corridors", Vector2(112, 140), "up")
	await _interact(game2)
	_check(game2.gold == gold_after_reload, "reload: repeat corridors chest gives no gold (%d)" % game2.gold)
	_check(ws2.dialogue_text().contains("пуст"), "reload: repeat corridors chest shows empty text (%s)" % ws2.dialogue_text())
	_check(reward_events.is_empty(), "reload: no reward event for repeated chest")
	await _teleport_room(game2, "room_training_hall", Vector2(80, 140), "up")
	await _interact(game2)
	_check(game2.gold == gold_after_reload, "reload: repeat training chest gives no gold")
	_check(int((game2.session.get_world_items().get("blue_crystal", {}) as Dictionary).get("quantity", 0)) == 1, "reload: repeat training chest does not duplicate item")
	_check(reward_events.is_empty(), "reload: still no reward events")

	# Возврат в лагерь (выход из Входного зала).
	await _teleport_room(game2, "room_entrance_hall", Vector2(240, 330), "down")
	var camp_transition: Dictionary = {}
	for i in range(20):
		var step_result: Dictionary = _step_and_handle(game2, 0.0, 1.0, 0.1)
		var raw_transition: Variant = step_result.get("transition", {})
		if typeof(raw_transition) == TYPE_DICTIONARY and bool((raw_transition as Dictionary).get("ok", false)) and bool((raw_transition as Dictionary).get("requires_load", false)):
			camp_transition = raw_transition
			break
	await process_frame
	await process_frame
	_check(not camp_transition.is_empty() and ws2.current_world_id() == "camp_foothold", "reload: returned to camp (%s)" % ws2.current_world_id())
	_check(ws2.service.has_flag("bridge_extended") and ws2.service.has_flag("cleared_training_hall"), "reload: world flags restored in camp domain")
	var camp_saved := _read_json(PERSIST_SAVE)
	_check(int(camp_saved.get("schema_version", 0)) == 3, "camp: autosave after travel is v3")
	_check(String((camp_saved.get("exploration", {}) as Dictionary).get("location_ref", "")) == "floors/camp_foothold", "camp: autosave stores camp as current location")
	_check(int(camp_saved.get("gold", 0)) == gold_after_reload, "camp: gold retained")
	var camp_saved_flags: Dictionary = (camp_saved.get("exploration", {}) as Dictionary).get("flags", {})
	_check(bool(camp_saved_flags.get("bridge_extended", false)) and bool(camp_saved_flags.get("cleared_training_hall", false)), "camp: floor_001 flags still saved")
	_check(((camp_saved.get("exploration", {}) as Dictionary).get("objects", {}) as Dictionary).has("floors/floor_001/objects/object_chest_corridors"), "camp: floor_001 objects still saved")
	await _free_game(resumed)

	# Ещё один перезапуск: сохранён лагерь → открывается лагерь с сохранённой комнатой/позицией.
	var camp_reload: Dictionary = await _spawn_game(Vector2i(1280, 720), PERSIST_SAVE)
	var game3 = camp_reload["game"]
	var ws3 = game3.view.world_screen
	_check(String(game3.session.get_exploration_state().get("location_ref", "")) == "floors/camp_foothold", "camp reload: saved location camp")
	_check(game3.gold == gold_after_reload, "camp reload: gold restored")
	_check(game3.session.world_reward_claimed("floors/floor_001/rewards/reward_corridors_chest"), "camp reload: reward claims kept")
	game3.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws3.is_open() and ws3.current_world_id() == "camp_foothold", "camp reload: opens saved camp (%s)" % ws3.current_world_id())
	_check(ws3.service.current_room_id() == "room_camp_center", "camp reload: saved room restored (%s)" % ws3.service.current_room_id())
	_check(ws3.service.position().distance_to(Vector2(368, 64)) < 0.01, "camp reload: saved position restored (%s)" % str(ws3.service.position()))
	_check(ws3.service.has_flag("bridge_extended") and ws3.service.has_flag("cleared_training_hall"), "camp reload: world flags restored")
	await _free_game(camp_reload)

# --- 2) v2-сейв загружается и игра продолжается ----------------------------------------

func _test_v2_save_loads_and_continues() -> void:
	_cleanup()
	var v2_raw := {
		"version": 1,
		"schema_version": 2,
		"profile_id": "local-profile",
		"revision": 2,
		"base_revision": 1,
		"client_id": "local-client",
		"operation_id": "op-v2-legacy",
		"updated_at": "2026-01-01 00:00:00",
		"heroes": [{
			"id": "h001", "name": "Рейн", "class": "Воин", "level": 1,
			"hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0
		}],
		"reserve": [],
		"gacha": {"total_pulls": 0, "banners": {}, "duplicates": {}},
		"missions": {"progress": {}, "claimed": {}},
		"hub": {"visited": {}, "last_location": ""},
		"residents": [],
		"civilian": {"assignments": {}},
		"floor": 3,
		"gold": 275,
		"guild_time": 4,
		"starter_seed": 424242,
		"solo_start": false
	}
	var file := FileAccess.open(V2_SAVE, FileAccess.WRITE)
	file.store_string(JSON.stringify(v2_raw))
	file.close()
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720), V2_SAVE)
	var game = spawned["game"]
	_check(game.session.heroes.size() == 1 and String((game.session.heroes[0] as Dictionary).get("id", "")) == "h001", "v2: legacy hero loaded")
	_check(game.floor_number == 3 and game.gold == 275 and game.session.guild_time == 4, "v2: floor/gold/guild_time preserved")
	_check(game.session.world_seed == SeedPolicy.world_seed_from_starter(424242), "v2: world_seed derived identically to v2 runtime")
	_check(String(game.session.get_exploration_state().get("location_ref", "")) == "floors/camp_foothold", "v2: exploration defaults to camp")
	_check(String(game.session.get_presentation_state().get("locale", "")) == "ru" and game.session.get_npcs_state().is_empty(), "v2: presentation/npcs defaults")
	# Игра продолжается: открывается лагерь по умолчанию, взаимодействие и сохранение v3.
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	var ws = game.view.world_screen
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold" and ws.service.current_room_id() == "room_camp_center", "v2: world opens at default camp")
	game._on_save()
	var new_raw := _read_json(V2_SAVE)
	_check(int(new_raw.get("schema_version", 0)) == 3, "v2: continued game saves schema 3")
	_check(String(new_raw.get("content_version", "")) == game.session.current_content_version(), "v2: continued save stores current content_version")
	_check(int(new_raw.get("gold", 0)) == 275 and int(new_raw.get("floor", 0)) == 3 and int(new_raw.get("guild_time", 0)) == 4, "v2: continued save keeps progress")
	_check(((new_raw.get("heroes", []) as Array)[0] as Dictionary).get("id", "") == "h001", "v2: continued save keeps hero")
	var reloaded = GameSession.new(V2_SAVE)
	reloaded.load_or_create()
	_check(reloaded.heroes.size() == 1 and reloaded.gold == 275 and reloaded.floor_number == 3, "v2: reloaded continued session keeps state")
	_check(reloaded.get_exploration_state().get("location_ref", "") == "floors/camp_foothold", "v2: reloaded exploration present")
	await _free_game(spawned)

# --- 3) Неизвестные id в exploration сохраняются; narrative/presentation дефолты ----------

func _test_unknown_ids_and_defaults() -> void:
	_cleanup()
	var manager = SaveManager.new(UNKNOWN_SAVE)
	var state := {
		"heroes": [{
			"id": "h001", "name": "Рейн", "class": "Воин", "level": 1,
			"hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0
		}],
		"floor": 1, "gold": 100, "starter_seed": 0,
		"content_version": "0.5.0", "world_seed": 20260101,
		"exploration": {
			"location_ref": "floors/ghost_floor",
			"room_ref": "floors/ghost_floor/rooms/room_void",
			"position": {"x": 10.0, "y": 20.0},
			"facing": "left",
			"leader_hero_id": "h_ghost",
			"visited_locations": ["floors/ghost_floor"],
			"rooms": {"floors/ghost_floor/rooms/room_void": {"visited": true, "cleared": false}},
			"objects": {"floors/ghost_floor/objects/object_ghost": {"state": "used", "interactions": 2, "consumed": false}},
			"encounters_done": ["floors/ghost_floor/encounters/encounter_ghost"],
			"flags": {"ghost_flag": true},
			"discovered": {"floors/ghost_floor/rooms/room_void": true},
			"triggers": {"floors/ghost_floor/triggers/trigger_ghost": true},
			"encounters": {"floors/ghost_floor/encounters/encounter_ghost": {"triggered": true, "cleared": true, "trigger_ref": "trigger_ghost"}},
			"reward_claims": {"floors/ghost_floor/rewards/reward_ghost": true},
			"world_items": {"ghost_item": {"id": "ghost_item", "name": "Призрачный предмет", "category": "loot", "quantity": 2}}
		},
		"narrative": {"flags": {}, "seen": [], "codex": [], "arc": "", "hero_beats": {}},
		"npcs": {"floors/ghost_floor/npcs/npc_ghost": {"met": true, "talk_count": 1}},
		"presentation": {"visual_costumes": {}, "locale": "ru", "settings": {}}
	}
	_check(manager.save_game(state), "unknown: v3 save with unknown ids accepted (%s)" % manager.last_save_error)
	# Через GameSession (новая сессия с этой же сохранёнкой): загрузка не удаляет данные.
	var session = GameSession.new(UNKNOWN_SAVE)
	session.load_or_create()
	_check(session.heroes.size() == 1 and session.gold == 100, "unknown: session loads")
	_check(String(session.get_exploration_state().get("location_ref", "")) == "floors/ghost_floor", "unknown: unknown location_ref preserved")
	_check(session.world_reward_claimed("floors/ghost_floor/rewards/reward_ghost"), "unknown: unknown reward claim preserved in ledger")
	_check(session.get_world_items().has("ghost_item"), "unknown: unknown world item preserved")
	_check(session.world_encounter_cleared("floors/ghost_floor/encounters/encounter_ghost"), "unknown: unknown encounter clear preserved")
	_check(session.get_npcs_state().has("floors/ghost_floor/npcs/npc_ghost"), "unknown: unknown npc entry preserved")
	_check(session.get_narrative_state().has("flags") and session.get_presentation_state().get("locale", "") == "ru", "unknown: narrative/presentation loaded")
	_check(session.save_progress(), "unknown: save_progress succeeds")
	var reloaded_manager = SaveManager.new(UNKNOWN_SAVE)
	var reloaded: Dictionary = reloaded_manager.load_game()
	_check(reloaded_manager.last_load_status == SaveManager.LOAD_OK, "unknown: resaved file valid")
	var reloaded_exploration: Dictionary = reloaded.get("exploration", {})
	_check(String(reloaded_exploration.get("location_ref", "")) == "floors/ghost_floor", "unknown: unknown location preserved after resave")
	_check((reloaded_exploration.get("objects", {}) as Dictionary).has("floors/ghost_floor/objects/object_ghost"), "unknown: unknown object preserved after resave")
	_check((reloaded_exploration.get("rooms", {}) as Dictionary).has("floors/ghost_floor/rooms/room_void"), "unknown: unknown room preserved after resave")
	_check((reloaded_exploration.get("flags", {}) as Dictionary).has("ghost_flag"), "unknown: unknown flag preserved after resave")
	_check((reloaded_exploration.get("reward_claims", {}) as Dictionary).has("floors/ghost_floor/rewards/reward_ghost"), "unknown: unknown reward claim preserved after resave")
	_check((reloaded.get("npcs", {}) as Dictionary).has("floors/ghost_floor/npcs/npc_ghost"), "unknown: unknown npc preserved after resave")
	# UI-уровень: неизвестная сохранённая локация → безопасный fallback в лагерь, данные живы.
	var fallback_spawn: Dictionary = await _spawn_game(Vector2i(1280, 720), UNKNOWN_SAVE)
	var fallback_game = fallback_spawn["game"]
	fallback_game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	var fallback_ws = fallback_game.view.world_screen
	_check(fallback_ws.is_open() and fallback_ws.current_world_id() == "camp_foothold", "unknown: unknown saved location falls back to camp (%s)" % fallback_ws.current_world_id())
	var fallback_state: Dictionary = fallback_game.session.get_exploration_state()
	_check(String(fallback_state.get("location_ref", "")) == "floors/camp_foothold", "unknown: current location becomes safe fallback camp")
	_check((fallback_state.get("objects", {}) as Dictionary).has("floors/ghost_floor/objects/object_ghost"), "unknown: fallback keeps unknown objects")
	_check((fallback_state.get("rooms", {}) as Dictionary).has("floors/ghost_floor/rooms/room_void"), "unknown: fallback keeps unknown rooms")
	_check(bool((fallback_state.get("flags", {}) as Dictionary).get("ghost_flag", false)), "unknown: fallback keeps unknown flags")
	_check((fallback_state.get("reward_claims", {}) as Dictionary).has("floors/ghost_floor/rewards/reward_ghost"), "unknown: fallback keeps unknown reward claims")
	_check((fallback_state.get("world_items", {}) as Dictionary).has("ghost_item"), "unknown: fallback keeps unknown world items")
	_check(fallback_game.session.get_npcs_state().has("floors/ghost_floor/npcs/npc_ghost"), "unknown: fallback keeps unknown npcs")
	_check(fallback_game.log_box.get_parsed_text().contains("недоступна"), "unknown: fallback writes a log notice")
	# Сохранение после fallback: текущая точка — лагерь, неизвестные записи сохранены.
	_check(fallback_game.session.save_progress(), "unknown: save after fallback succeeds")
	var after_fallback_manager = SaveManager.new(UNKNOWN_SAVE)
	var after_fallback: Dictionary = after_fallback_manager.load_game()
	_check(after_fallback_manager.last_load_status == SaveManager.LOAD_OK, "unknown: post-fallback save is valid v3")
	var after_fallback_exploration: Dictionary = after_fallback.get("exploration", {})
	_check(String(after_fallback_exploration.get("location_ref", "")) == "floors/camp_foothold", "unknown: post-fallback location is camp")
	_check((after_fallback_exploration.get("objects", {}) as Dictionary).has("floors/ghost_floor/objects/object_ghost") and (after_fallback_exploration.get("rooms", {}) as Dictionary).has("floors/ghost_floor/rooms/room_void"), "unknown: post-fallback save keeps unknown rooms/objects")
	_check(bool((after_fallback_exploration.get("flags", {}) as Dictionary).get("ghost_flag", false)), "unknown: post-fallback save keeps unknown flags")
	_check((after_fallback_exploration.get("reward_claims", {}) as Dictionary).has("floors/ghost_floor/rewards/reward_ghost"), "unknown: post-fallback save keeps unknown rewards")
	_check((after_fallback.get("npcs", {}) as Dictionary).has("floors/ghost_floor/npcs/npc_ghost"), "unknown: post-fallback save keeps unknown npcs")
	await _free_game(fallback_spawn)
	_cleanup()

# --- 4) NPC: разговор с Бранном обновляет npcs и сохраняется ----------------------------

func _test_npcs_talk_saved_and_restored() -> void:
	_cleanup()
	var npc_key := "floors/camp_foothold/npcs/npc_gatekeeper"
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720), NPC_SAVE)
	var game = spawned["game"]
	var ws = game.view.world_screen
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "npc: camp opens")
	await _teleport_room(game, "room_gate_path", Vector2(392, 132), "down")
	_check(ws.prompt_text() == "E — Поговорить со смотрителем", "npc: gatekeeper prompt (%s)" % ws.prompt_text())
	await _interact(game)
	_check(ws.service.has_flag("met_gatekeeper"), "npc: met_gatekeeper flag set")
	var npc_state_1: Dictionary = game.session.get_npcs_state()
	_check(npc_state_1.has(npc_key) and bool((npc_state_1[npc_key] as Dictionary).get("met", false)) and int((npc_state_1[npc_key] as Dictionary).get("talk_count", 0)) == 1, "npc: npcs section updated after first talk (%s)" % str(npc_state_1))
	await _interact(game)
	var npc_state_2: Dictionary = game.session.get_npcs_state()
	_check(int((npc_state_2[npc_key] as Dictionary).get("talk_count", 0)) == 2, "npc: talk_count increments to 2 (%s)" % str(npc_state_2))
	game._on_save()
	var saved := _read_json(NPC_SAVE)
	_check(int(saved.get("schema_version", 0)) == 3, "npc: saved schema 3")
	var saved_npcs: Dictionary = saved.get("npcs", {})
	_check(saved_npcs.has(npc_key) and bool((saved_npcs[npc_key] as Dictionary).get("met", false)) and int((saved_npcs[npc_key] as Dictionary).get("talk_count", 0)) == 2, "npc: npcs section persisted (%s)" % str(saved_npcs))
	_check(bool((saved.get("exploration", {}) as Dictionary).get("flags", {}).get("met_gatekeeper", false)), "npc: met_gatekeeper flag persisted")
	_check(String((saved.get("exploration", {}) as Dictionary).get("room_ref", "")) == "floors/camp_foothold/rooms/room_gate_path", "npc: saved room gate_path")
	await _free_game(spawned)

	var resumed: Dictionary = await _spawn_game(Vector2i(1280, 720), NPC_SAVE)
	var game2 = resumed["game"]
	var ws2 = game2.view.world_screen
	var restored_npcs: Dictionary = game2.session.get_npcs_state()
	_check(restored_npcs.has(npc_key) and int((restored_npcs[npc_key] as Dictionary).get("talk_count", 0)) == 2, "npc reload: npcs section restored (%s)" % str(restored_npcs))
	game2.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws2.is_open() and ws2.current_world_id() == "camp_foothold" and ws2.service.current_room_id() == "room_gate_path", "npc reload: saved room restored")
	_check(ws2.service.has_flag("met_gatekeeper"), "npc reload: flag restored")
	_check(ws2.service.position().distance_to(Vector2(392, 132)) < 0.01, "npc reload: position restored (%s)" % str(ws2.service.position()))
	_check(int(ws2.service.interaction_counts().get(npc_key, 0)) == 2, "npc reload: interaction count restored (%d)" % int(ws2.service.interaction_counts().get(npc_key, 0)))
	await _interact(game2)
	var npc_state_3: Dictionary = game2.session.get_npcs_state()
	_check(int((npc_state_3[npc_key] as Dictionary).get("talk_count", 0)) == 3, "npc reload: next talk increments to 3 (%s)" % str(npc_state_3))
	await _free_game(resumed)
	_cleanup()


# --- 5) encounters_done без encounters[] и неизвестная комната → fallback входа ----------

func _test_encounters_done_and_room_fallback() -> void:
	_cleanup()
	var base_state := {
		"heroes": [{
			"id": "h001", "name": "Рейн", "class": "Воин", "level": 1,
			"hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0
		}],
		"floor": 1, "gold": 100, "starter_seed": 0,
		"content_version": "0.5.0", "world_seed": 20260101,
		"exploration": {
			"location_ref": "floors/floor_001",
			"room_ref": "floors/floor_001/rooms/room_entrance_hall",
			"position": {"x": 240.0, "y": 312.0},
			"facing": "down",
			"leader_hero_id": "h001",
			"visited_locations": ["floors/floor_001"],
			"rooms": {"floors/floor_001/rooms/room_entrance_hall": {"visited": true, "cleared": false}},
			"objects": {},
			"encounters_done": ["floors/floor_001/encounters/encounter_patrol_corridors"],
			"flags": {},
			"discovered": {},
			"triggers": {},
			"encounters": {},
			"reward_claims": {},
			"world_items": {}
		},
		"narrative": {"flags": {}, "seen": [], "codex": [], "arc": "", "hero_beats": {}},
		"npcs": {},
		"presentation": {"visual_costumes": {}, "locale": "ru", "settings": {}}
	}
	var manager = SaveManager.new(ENCOUNTER_SAVE)
	_check(manager.save_game(base_state), "encounters_done: save written (%s)" % manager.last_save_error)
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720), ENCOUNTER_SAVE)
	var game = spawned["game"]
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	var ws = game.view.world_screen
	_check(ws.is_open() and ws.current_world_id() == "floor_001" and ws.service.current_room_id() == "room_entrance_hall", "encounters_done: resumed saved floor/room")
	_check(ws.service.position().distance_to(Vector2(240, 312)) < 0.01, "encounters_done: resumed saved position")
	var patrol_state: Dictionary = ws.service.encounter_states().get("encounter_patrol_corridors", {})
	_check(bool(patrol_state.get("cleared", false)) and bool(patrol_state.get("triggered", false)), "encounters_done: cleared restored to domain even without encounters map (%s)" % str(patrol_state))
	await _free_game(spawned)
	# Неизвестная/удалённая комната сохранённой локации: fallback в комнату входа.
	var fallback_state := base_state.duplicate(true)
	fallback_state["exploration"]["room_ref"] = "floors/floor_001/rooms/room_ghost"
	fallback_state["exploration"]["position"] = {"x": 777.0, "y": 777.0}
	fallback_state["exploration"]["encounters_done"] = []
	var fallback_manager = SaveManager.new(ROOM_FALLBACK_SAVE)
	_check(fallback_manager.save_game(fallback_state), "room fallback: save written")
	var fallback_spawn: Dictionary = await _spawn_game(Vector2i(1280, 720), ROOM_FALLBACK_SAVE)
	var fallback_game = fallback_spawn["game"]
	fallback_game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	var fallback_ws = fallback_game.view.world_screen
	_check(fallback_ws.is_open() and fallback_ws.current_world_id() == "floor_001", "room fallback: saved floor still opens")
	_check(fallback_ws.service.current_room_id() == "room_entrance_hall", "room fallback: unknown room falls back to entry room (%s)" % fallback_ws.service.current_room_id())
	_check(fallback_ws.service.position().distance_to(Vector2(240, 312)) < 0.01, "room fallback: entry spawn position (%s)" % str(fallback_ws.service.position()))
	await _free_game(fallback_spawn)
	_cleanup()

# --- 6) Ошибка автосохранения мира сообщается (не молчит) ------------------------------

func _test_autosave_failure_reported() -> void:
	_cleanup()
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720), AUTOSAVE_FAIL_SAVE)
	var game = spawned["game"]
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	var original_path: String = game.save_manager.save_path
	game.save_manager.save_path = "user://world_persistence_tests/no_such_dir_%d/save.json" % Time.get_ticks_usec()
	var saved: bool = game._autosave_world()
	_check(not saved, "autosave failure: returns false")
	_check(game.view.log_box.get_parsed_text().contains("Не удалось сохранить прогресс"), "autosave failure: logged to journal")
	_check(game.view.world_screen.dialogue_text().contains("Не удалось сохранить прогресс"), "autosave failure: notice shown in world panel")
	game.save_manager.save_path = original_path
	_check(game._autosave_world(), "autosave failure: next success works")
	await _free_game(spawned)
	_cleanup()
