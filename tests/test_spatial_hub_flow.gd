extends SceneTree
## Этап 7a: сквозной поток пространственного хаба «Приют Подножия» (вид сверху).
## Реальная main.tscn: «Хаб»/H/«В лагерь» открывает мир-хаб, все 10 точек
## взаимодействуют через существующие механики (панель точки -> команды),
## Врата ведут на floor_001, мир на паузе под панелью, возврат в мир на ту же
## позицию, смена дня из таверны, сохранение/загрузка позиции/комнаты/hub_state,
## сольный гейтинг, legacy-диорама как fallback, wide/compact UI smoke.

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")

const TEST_DIR := "user://spatial_hub_flow_tests"
const WIDE_SAVE := "user://spatial_hub_flow_tests/wide.json"
const COMPACT_SAVE := "user://spatial_hub_flow_tests/compact.json"
const SOLO_SAVE := "user://spatial_hub_flow_tests/solo.json"
const PERSIST_SAVE := "user://spatial_hub_flow_tests/persist.json"

## Точки хаба: [hub_location_id, room_id, позиция объекта, смещение позиции игрока].
## Игрок стоит вплотную к объекту (в радиусе взаимодействия 40 px и ближе актёров).
const HUB_POINTS := [
	["hub_summon_circle", "room_camp_center", Vector2(192, 232), Vector2(0, 8)],
	["hub_barracks", "room_camp_center", Vector2(264, 264), Vector2(0, 8)],
	["hub_mission_board", "room_camp_center", Vector2(464, 256), Vector2(0, 12)],
	["hub_tavern", "room_tavern_market", Vector2(176, 176), Vector2(0, 8)],
	["hub_merchant", "room_tavern_market", Vector2(432, 176), Vector2(0, 8)],
	["hub_kitchen", "room_craft_row", Vector2(152, 168), Vector2(0, 8)],
	["hub_forge", "room_craft_row", Vector2(312, 168), Vector2(0, 8)],
	["hub_workshop", "room_craft_row", Vector2(472, 168), Vector2(0, 8)],
	["hub_infirmary", "room_craft_row", Vector2(632, 168), Vector2(0, 8)]
]
const GATE_APPROACH := Vector2(352, 122)
const TAVERN_APPROACH := Vector2(176, 184)
const MERCHANT_APPROACH := Vector2(432, 184)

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
	_test_key_bindings()
	await _test_wide_flow()
	await _test_compact_flow()
	await _test_solo_gating()
	await _test_hub_entry_from_tower_save()
	await _test_persistence()
	_cleanup()
	print("\nSpatial hub flow tests: %d passed, %d failed" % [_passed, _failed])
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

func _write_legacy_save(path: String, gold: int = 500) -> void:
	_cleanup()
	var heroes := HeroContentLoader.new().load_starting_party()
	var payload := {
		"version": 1,
		"schema_version": 2,
		"heroes": heroes,
		"floor": 1,
		"gold": gold
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(payload))
		file.close()

func _spawn_game(viewport_size: Vector2i, save_path: String) -> Dictionary:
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
	# Этап N2: хаб по умолчанию автономный; legacy-проверки ручного хаба
	# (подход/действие/джойстик) идут с debug-флагом force_manual_world.
	game.force_manual_world = true
	game.upgrade_legacy_save_on_start = false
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

func _key(keycode: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = true
	return event

func _saved(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _find_actor_by_id(actors: Array, actor_id: String, kind: String) -> Dictionary:
	for raw in actors:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var actor: Dictionary = raw
		if String(actor.get("id", "")) == actor_id and String(actor.get("kind", "")) == kind:
			return actor
	return {}

func _button_by_text(row: Node, text: String) -> Button:
	for child in row.get_children():
		if child is Button and (child as Button).text == text:
			return child as Button
	return null

func _teleport(game, room_id: String, position: Vector2) -> bool:
	var ws = game.view.world_screen
	var ok: bool = ws.service.restore_position(room_id, position, "down")
	if ok:
		ws.world_scene.apply_room(ws.service.current_room_model(), ws.service.position())
	return ok

func _test_key_bindings() -> void:
	var adapter = InputAdapter.new()
	_check(adapter.key_bindings.get(KEY_H, "") == InputAdapter.CMD_TOGGLE_HUB, "input: H maps to toggle hub (spatial hub)")
	_check(adapter.key_bindings.get(KEY_ESCAPE, "") == InputAdapter.CMD_CLOSE_HUB, "input: Esc maps to close hub")
	_check(adapter.key_bindings.get(KEY_P, "") == InputAdapter.CMD_HUB_PANEL, "input: P maps to legacy hub panel (fallback)")
	_check(InputAdapter.CMD_HUB_PANEL == "hub_panel", "input: CMD_HUB_PANEL constant")

# --- Широкий режим 1280×720: вход, все 10 точек, действия, Врата, день ---------------

func _test_wide_flow() -> void:
	_write_legacy_save(WIDE_SAVE)
	var spawned := await _spawn_game(Vector2i(1280, 720), WIDE_SAVE)
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var label := "wide"
	# «Хаб» открывает пространственный хаб (мир), а не старую диораму.
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view.is_world_visible() and ws.is_open() and game.screen_stack.current_id() == "world", "%s: hub button opens spatial hub world" % label)
	_check(ws.current_world_id() == "camp_foothold" and ws.service.current_room_id() == "room_camp_center", "%s: spatial hub opens camp / square (%s/%s)" % [label, ws.current_world_id(), ws.service.current_room_id()])
	_check(ws.title_label.text == "Приют Подножия", "%s: HUD title «Приют Подножия» (%s)" % [label, ws.title_label.text])
	_check(ws.room_label.text == "Площадь Приюта", "%s: HUD zone name (%s)" % [label, ws.room_label.text])
	_check(not view.is_hub_visible(), "%s: legacy diorama not opened by main button" % label)
	_check(view.hub_root != null and view.hub_root.get_parent() == view.host and view.hub_root.get_index() > ws.get_index(), "%s: hub panel root lives above world in host" % label)
	# Мир-хаб: пространство 640×360, integer scale x2 (широкий 1280×720).
	_check(ws.world_viewport.size == Vector2i(640, 360) and ws.applied_scale == 2.0, "%s: 640x360 world integer x2" % label)
	# Маркеры точек хаба над зданиями площади (Круг Призыва, Шатёр, Доска заказов).
	var marker_count := 0
	for holder in ws.world_scene.interactables_root().get_children():
		for child in holder.get_children():
			if child is Sprite2D and child.has_meta("hub_marker"):
				marker_count += 1
				var marker_sprite: Sprite2D = child
				_check(marker_sprite.texture != null and marker_sprite.texture.get_size() == Vector2(7, 7) and marker_sprite.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "%s: hub marker 7x7 nearest" % label)
	_check(marker_count == 3, "%s: square shows 3 hub markers (%d)" % [label, marker_count])
	# Актёры хаба: герои отряда (кроме ведущего) по расписанию присутствуют в мире
	# (payload передан интеграцией при открытии мира, без ручного перетирания).
	var schedule: Dictionary = game.session.get_hub_view().get("schedule", {})
	var scheduled_actor_ids: Array = []
	for raw_actor in (schedule.get("actors", []) as Array):
		if typeof(raw_actor) == TYPE_DICTIONARY:
			scheduled_actor_ids.append("%s|%s" % [String((raw_actor as Dictionary).get("kind", "")), String((raw_actor as Dictionary).get("id", ""))])
	var actor_payload: Dictionary = ws.hub_actors_payload
	var world_actor_ids: Array = []
	for raw_actor in (actor_payload.get("actors", []) as Array):
		if typeof(raw_actor) == TYPE_DICTIONARY:
			world_actor_ids.append("%s|%s" % [String((raw_actor as Dictionary).get("kind", "")), String((raw_actor as Dictionary).get("id", ""))])
	_check(not world_actor_ids.is_empty(), "%s: world actors payload not empty" % label)
	_check(not world_actor_ids.has("hero|h001"), "%s: leading hero not duplicated as world actor" % label)
	for actor_key in world_actor_ids:
		_check(scheduled_actor_ids.has(String(actor_key)), "%s: world actor %s present in schedule" % [label, String(actor_key)])
	# Все 9 точек (кроме Врат): подход + Действие открывает панель точки,
	# visit_hub_location/hub_state обновляются, мир на паузе, возврат в мир на той же позиции.
	for raw_point in HUB_POINTS:
		var loc_id := String(raw_point[0])
		var room_id := String(raw_point[1])
		var obj_pos: Vector2 = raw_point[2]
		var offset: Vector2 = raw_point[3]
		var stand_pos := obj_pos + offset
		_check(_teleport(game, room_id, stand_pos), "%s: %s teleport to approach position %s" % [label, loc_id, str(stand_pos)])
		var position_before: Vector2 = ws.service.position()
		var interaction: Dictionary = ws.request_action()
		await process_frame
		_check(bool(interaction.get("ok", false)), "%s: %s interaction ok (%s)" % [label, loc_id, String(interaction.get("reason", ""))])
		_check(String(interaction.get("hub_location_id", "")) == loc_id, "%s: %s interaction exposes hub_location_id (%s)" % [label, loc_id, String(interaction.get("hub_location_id", ""))])
		_check(view.is_hub_visible() and game.hub_selected_location == loc_id, "%s: %s opens hub panel for point (selected %s)" % [label, loc_id, game.hub_selected_location])
		_check(ws.is_paused(), "%s: %s world paused while panel open" % [label, loc_id])
		_check(bool(game.session.hub_state["visited"].get(loc_id, false)), "%s: %s marked visited in hub_state" % [label, loc_id])
		_check(String(game.session.hub_state.get("last_location", "")) == loc_id, "%s: %s last_location updated" % [label, loc_id])
		_check(view.hub_log.get_parsed_text().contains("Первое посещение:"), "%s: %s first visit logged in hub panel (%s)" % [label, loc_id, view.hub_log.get_parsed_text()])
		var saved_hub: Dictionary = _saved(WIDE_SAVE).get("hub", {})
		_check((saved_hub.get("visited", {}) as Dictionary).has(loc_id), "%s: %s visit persisted to save" % [label, loc_id])
		_check(view.hub_location_name_label.text == String(game._hub_location_entry((game.session.get_hub_view().get("locations", []) as Array), loc_id).get("name", "")), "%s: %s panel shows point name" % [label, loc_id])
		_check(ws.dialogue_panel.visible and ws.dialogue_text().strip_edges().length() > 0, "%s: %s world dialogue shows object line (%s)" % [label, loc_id, ws.dialogue_text()])
		game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB)
		await process_frame
		_check(not view.is_hub_visible() and not ws.is_paused(), "%s: %s closing panel resumes world" % [label, loc_id])
		_check(ws.service.position().distance_to(position_before) < 0.01, "%s: %s returns to same position (%s vs %s)" % [label, loc_id, str(ws.service.position()), str(position_before)])
		_check(ws.service.current_room_id() == room_id, "%s: %s still in room %s" % [label, loc_id, room_id])
	# Врата Башни: переход на floor_001 (travel_to), отметка посещения, без панели.
	_check(_teleport(game, "room_gate_path", GATE_APPROACH), "%s: teleport near tower gate" % label)
	_check(String((ws.service.interactable_in_range().get("target", {}) as Dictionary).get("hub_location_id", "")) == "hub_tower_gate", "%s: tower gate is nearest interactable" % label)
	var gate_interaction: Dictionary = ws.request_action()
	await process_frame
	await process_frame
	_check(String(gate_interaction.get("hub_location_id", "")) == "hub_tower_gate", "%s: gate interaction reports hub_tower_gate" % label)
	_check(ws.is_open() and ws.current_world_id() == "floor_001", "%s: tower gate travels to floor_001 (%s)" % [label, ws.current_world_id()])
	_check(not view.is_hub_visible(), "%s: gate does not open hub panel" % label)
	_check(bool(game.session.hub_state["visited"].get("hub_tower_gate", false)), "%s: tower gate visit recorded" % label)
	# Возврат в лагерь с этажа 1 (переход): снова пространственный хаб.
	game._on_world_travel_requested("floors/camp_foothold", "spawn_from_gate")
	await process_frame
	await process_frame
	# Возврат в лагерь: сервис лагеря сохранён в рамках визита — игрок там же, где вошёл в Врата.
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold" and ws.service.current_room_id() == "room_gate_path", "%s: back to camp at gate path from floor_001 (%s/%s)" % [label, ws.current_world_id(), ws.service.current_room_id()])
	# Действие существующей механики из панели: таверна — «Прожить день в гильдии».
	_check(_teleport(game, "room_tavern_market", TAVERN_APPROACH), "%s: teleport near tavern" % label)
	ws.request_action()
	await process_frame
	_check(view.is_hub_visible() and game.hub_selected_location == "hub_tavern", "%s: tavern panel opened" % label)
	var day_button := _button_by_text(game.hub_actions_row, "Прожить день в гильдии")
	_check(day_button != null and not day_button.disabled, "%s: tavern «Прожить день в гильдии» enabled" % label)
	var guild_time_before: int = int(game.session.guild_time)
	if day_button != null:
		day_button.pressed.emit()
		await process_frame
		await process_frame
		_check(int(game.session.guild_time) == guild_time_before + 1, "%s: guild day executed from tavern panel (%d -> %d)" % [label, guild_time_before, int(game.session.guild_time)])
		_check(view.hub_log.get_parsed_text().contains("День гильдии %d" % int(game.session.guild_time)), "%s: day logged in hub panel" % label)
		_check(view.is_hub_visible() and ws.is_paused(), "%s: panel stays open after day, world paused" % label)
		_check(int(_saved(WIDE_SAVE).get("guild_time", 0)) == int(game.session.guild_time), "%s: day autosaved to v3 save" % label)
		var day_saved: Dictionary = _saved(WIDE_SAVE)
		_check(String((day_saved.get("exploration", {}) as Dictionary).get("room_ref", "")) == "floors/camp_foothold/rooms/room_tavern_market", "%s: autosave keeps current room (%s)" % [label, String((day_saved.get("exploration", {}) as Dictionary).get("room_ref", ""))])
		# После смены дня расписание/актёры мира обновлены (вечер, guild_time+1).
		var refreshed_payload: Dictionary = ws.hub_actors_payload
		_check(int(refreshed_payload.get("guild_time", -1)) == int(game.session.guild_time), "%s: world actors payload updated for new day (%d)" % [label, int(refreshed_payload.get("guild_time", -1))])
		_check(String(refreshed_payload.get("phase", "")) == "evening", "%s: phase switched to evening after day (%s)" % [label, String(refreshed_payload.get("phase", ""))])
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB)
	await process_frame
	# «Завершить день» также через костёр/прямую команду CMD_GUILD_DAY в мире (мир на паузе не мешает).
	_check(not view.is_hub_visible() and not ws.is_paused(), "%s: world resumed after day panel" % label)
	# В мире H не открывает панель/не ломает состояние (пространственный хаб уже открыт).
	game._unhandled_input(_key(KEY_H))
	await process_frame
	_check(ws.is_open() and not view.is_hub_visible(), "%s: H inside world is a no-op" % label)
	# Esc из мира — возврат в меню; из меню H снова открывает пространственный хаб.
	game._unhandled_input(_key(KEY_ESCAPE))
	await process_frame
	await process_frame
	_check(not view.is_world_visible() and game.screen_stack.current_id() == "main", "%s: Escape closes spatial hub to menu" % label)
	game._unhandled_input(_key(KEY_H))
	await process_frame
	await process_frame
	_check(view.is_world_visible() and ws.is_open() and ws.current_world_id() == "camp_foothold", "%s: H from menu opens spatial hub" % label)
	_check(ws.service.current_room_id() == "room_tavern_market", "%s: repeat entry restores saved room (%s)" % [label, ws.service.current_room_id()])
	game._unhandled_input(_key(KEY_ESCAPE))
	await process_frame
	await process_frame
	# Legacy-диорама остаётся рабочей (команда P/CMD_HUB_PANEL).
	game.input_adapter.send_command(InputAdapter.CMD_HUB_PANEL)
	await process_frame
	_check(view.is_hub_visible() and game.hub_lobby.has_locations() and game.hub_lobby.locations().size() == 10, "%s: legacy diorama panel works via CMD_HUB_PANEL" % label)
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB)
	await process_frame
	_check(not view.is_hub_visible(), "%s: legacy panel closes by CMD_CLOSE_HUB" % label)
	# Смена состава из панели поверх мира (M-1): ведущий мира (игрок) остаётся
	# исключённым из актёров, новый первый герой отряда — актёр, дубля нет.
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "%s: spatial hub reopened for party change" % label)
	var world_leader_before: String = String(ws.world_scene.hero_id)
	var demote_target := ""
	for raw_hero in game.session.heroes:
		if typeof(raw_hero) == TYPE_DICTIONARY and String((raw_hero as Dictionary).get("id", "")) == world_leader_before:
			demote_target = world_leader_before
			break
	_check(not demote_target.is_empty() and game.session.heroes.size() > 1, "%s: world leader present in party before demote" % label)
	var demote_result: Dictionary = game.session.demote_party_hero(demote_target)
	_check(bool(demote_result.get("ok", false)), "%s: leader demoted from party in hub (%s)" % [label, str(demote_result.get("reason", ""))])
	game._refresh_world_hub_actors()
	await process_frame
	var after_demote_actors: Array = ws.hub_actors_payload.get("actors", [])
	_check(_find_actor_by_id(after_demote_actors, world_leader_before, "hero").is_empty(), "%s: world leader (%s) stays excluded from actors after demote" % [label, world_leader_before])
	var new_first_id := String((game.session.heroes[0] as Dictionary).get("id", "")) if not game.session.heroes.is_empty() else ""
	_check(not new_first_id.is_empty() and not _find_actor_by_id(after_demote_actors, new_first_id, "hero").is_empty(), "%s: new party first hero appears as world actor (%s)" % [label, new_first_id])
	_check(String(ws.world_scene.hero_id) == world_leader_before, "%s: world scene leader unchanged until reopen" % label)
	await _free_game(spawned)

# --- Компактный режим 800×450 --------------------------------------------------------

func _test_compact_flow() -> void:
	_write_legacy_save(COMPACT_SAVE)
	var spawned := await _spawn_game(Vector2i(800, 450), COMPACT_SAVE)
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var label := "compact"
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view.is_world_visible() and ws.is_open(), "%s: hub button opens spatial hub" % label)
	_check(ws.viewport_rect.size == Vector2(640, 360) and ws.applied_scale == 1.0, "%s: 640x360 world at integer scale 1" % label)
	_check(ws.back_button.position.x + ws.back_button.size.x <= 800.0, "%s: back button inside screen" % label)
	ws.enable_touch_controls(true)
	await process_frame
	_check(ws.touch_enabled() and ws.touch_controls.visible, "%s: touch controls enabled" % label)
	_check(_teleport(game, "room_camp_center", Vector2(192, 240)), "%s: teleport to summon circle" % label)
	await process_frame
	_check(ws.prompt_text() == "Кнопка — Подойти к Кругу Призыва", "%s: touch prompt near summon circle (%s)" % [label, ws.prompt_text()])
	game.input_adapter.send_command(InputAdapter.CMD_WORLD_ACTION)
	await process_frame
	await process_frame
	_check(view.is_hub_visible() and game.hub_selected_location == "hub_summon_circle", "%s: touch action opens point panel" % label)
	_check(ws.is_paused(), "%s: world paused under panel" % label)
	_check(view.hub_overlay.global_position.x >= 14 - 1 and view.hub_overlay.global_position.x + view.hub_overlay.size.x <= 800 - 14 + 1, "%s: hub panel inside horizontal margins (x %.1f w %.1f)" % [label, view.hub_overlay.global_position.x, view.hub_overlay.size.x])
	_check(view.hub_overlay.global_position.y >= 10 - 1 and view.hub_overlay.global_position.y + view.hub_overlay.size.y <= 450 - 10 + 1, "%s: hub panel inside vertical margins (y %.1f h %.1f)" % [label, view.hub_overlay.global_position.y, view.hub_overlay.size.y])
	_check(view.hub_lobby.size.y >= 96.0, "%s: legacy lobby usable height in compact (%.1f)" % [label, view.hub_lobby.size.y])
	_check(view.hub_close_button.custom_minimum_size.y >= 48.0, "%s: close button touch height" % label)
	view.hub_close_button.pressed.emit()
	await process_frame
	_check(not view.is_hub_visible() and not ws.is_paused(), "%s: close button resumes world" % label)
	# Назад — в меню.
	ws.back_button.pressed.emit()
	await process_frame
	await process_frame
	_check(not view.is_world_visible() and game.screen_stack.current_id() == "main", "%s: back button returns to menu" % label)
	await _free_game(spawned)

# --- Сольная фаза: закрытые точки хаба ----------------------------------------------

func _test_solo_gating() -> void:
	_cleanup()
	var spawned := await _spawn_game(Vector2i(1280, 720), SOLO_SAVE)
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var label := "solo"
	_check(game.session.is_solo_phase() and game.heroes.size() == 1, "%s: new game is solo phase with one hero" % label)
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view.is_world_visible() and ws.current_world_id() == "camp_foothold" and ws.service.current_room_id() == "room_camp_center", "%s: new game opens hub at square" % label)
	_check(ws.service.position() == Vector2(368, 400), "%s: new game starts at spawn_entry (%s)" % [label, str(ws.service.position())])
	# Закрытая точка (Круг Призыва): панель открывается с подсказкой, но не отмечается посещённой.
	_check(_teleport(game, "room_camp_center", Vector2(192, 240)), "%s: teleport to locked summon circle" % label)
	ws.request_action()
	await process_frame
	_check(view.is_hub_visible() and game.hub_selected_location == "hub_summon_circle", "%s: locked point panel opens" % label)
	_check(view.hub_location_desc_label.text.contains("Откроется после этажа 5"), "%s: locked point shows hint (%s)" % [label, view.hub_location_desc_label.text])
	_check(not (game.session.hub_state["visited"] as Dictionary).has("hub_summon_circle"), "%s: locked point not marked visited" % label)
	_check(ws.is_paused(), "%s: world paused under locked panel" % label)
	var hint_buttons: Array = []
	for child in game.hub_actions_row.get_children():
		if child is Button:
			hint_buttons.append(child)
	_check(hint_buttons.size() == 1 and (hint_buttons[0] as Button).disabled and (hint_buttons[0] as Button).text == "Откроется после этажа 5", "%s: locked point single hint button" % label)
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB)
	await process_frame
	# Доступная таверна: посещение + день гильдии.
	_check(_teleport(game, "room_tavern_market", TAVERN_APPROACH), "%s: teleport to tavern" % label)
	ws.request_action()
	await process_frame
	_check(view.is_hub_visible() and game.hub_selected_location == "hub_tavern", "%s: tavern panel opens in solo" % label)
	_check(bool(game.session.hub_state["visited"].get("hub_tavern", false)), "%s: tavern marked visited in solo" % label)
	var day_button := _button_by_text(game.hub_actions_row, "Прожить день в гильдии")
	_check(day_button != null and not day_button.disabled, "%s: tavern day action available in solo" % label)
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB)
	await process_frame
	# Врата в сольной фазе открыты и ведут на floor_001.
	_check(_teleport(game, "room_gate_path", GATE_APPROACH), "%s: teleport near gate" % label)
	ws.request_action()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "floor_001", "%s: solo gate travels to floor_001 (%s)" % [label, ws.current_world_id()])
	await _free_game(spawned)

# --- «Хаб»/H из сохранения на этаже Башни (M-3): всегда пространственный хаб --------

func _test_hub_entry_from_tower_save() -> void:
	var save_path := "user://spatial_hub_flow_tests/tower_save.json"
	_write_legacy_save(save_path)
	var spawned := await _spawn_game(Vector2i(1280, 720), save_path)
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var label := "tower save"
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "%s: hub opens camp" % label)
	_check(_teleport(game, "room_gate_path", GATE_APPROACH), "%s: teleport near gate" % label)
	ws.request_action()
	await process_frame
	await process_frame
	_check(ws.current_world_id() == "floor_001", "%s: entered floor_001 via gate" % label)
	game._on_save()
	await process_frame
	_check(String(_saved(save_path).get("exploration", {}).get("location_ref", "")) == "floors/floor_001", "%s: saved location floor_001" % label)
	await _free_game(spawned)
	# Перезапуск: «В лагерь» (W) сохраняет поведение Save v3 — продолжает
	# сохранённую локацию (этаж 1); «Хаб»/H открывает пространственный хаб-лагерь.
	var spawned2 := await _spawn_game(Vector2i(1280, 720), save_path)
	var game2 = spawned2["game"]
	var view2 = game2.view
	var ws2 = view2.world_screen
	game2.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws2.is_open() and ws2.current_world_id() == "floor_001", "%s: «В лагерь» resumes saved floor_001 (%s)" % [label, ws2.current_world_id()])
	game2._unhandled_input(_key(KEY_ESCAPE))
	await process_frame
	await process_frame
	_check(not view2.is_world_visible(), "%s: floor closed to menu" % label)
	game2.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view2.is_world_visible() and ws2.is_open() and ws2.current_world_id() == "camp_foothold", "%s: Hub/H from tower save opens spatial hub camp (%s)" % [label, ws2.current_world_id()])
	_check(ws2.service.current_room_id() == "room_camp_center", "%s: spatial hub starts at square (%s)" % [label, ws2.service.current_room_id()])
	game2._unhandled_input(_key(KEY_ESCAPE))
	await process_frame
	await process_frame
	await _free_game(spawned2)

# --- Сохранение/загрузка v3: позиция/комната/посещения ------------------------------

func _test_persistence() -> void:
	_write_legacy_save(PERSIST_SAVE)
	var spawned := await _spawn_game(Vector2i(1280, 720), PERSIST_SAVE)
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var label := "persist"
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view.is_world_visible() and ws.is_open(), "%s: spatial hub opened" % label)
	# Переход в комнату таверны через зону выхода (домен ведёт по переходу).
	_check(_teleport(game, "room_camp_center", Vector2(48, 344)), "%s: teleport near west exit" % label)
	var before_room: String = ws.service.current_room_id()
	var step: Dictionary = ws.service.step({"dx": -1.0, "dy": 0.0, "dt": 0.4})
	var transition: Dictionary = step.get("transition", {}) if typeof(step.get("transition", null)) == TYPE_DICTIONARY else {}
	_check(bool(transition.get("ok", false)) and String(transition.get("to_ref", "")) == "floors/camp_foothold/rooms/room_tavern_market", "%s: exit_west transition (%s)" % [label, str(transition)])
	ws._on_room_changed(ws.service.current_room_model(), String(transition.get("spawn_id", "")))
	await process_frame
	_check(before_room == "room_camp_center" and ws.service.current_room_id() == "room_tavern_market", "%s: exit_west leads to tavern room (%s)" % [label, ws.service.current_room_id()])
	_check(ws.room_label.text == "Таверна и лавка", "%s: HUD updates zone title (%s)" % [label, ws.room_label.text])
	_check(ws.service.position().distance_to(Vector2(600, 200)) < 0.01, "%s: spawn_from_camp_center arrival (%s)" % [label, str(ws.service.position())])
	# Подойти к лавке, открыть панель, закрыть, сохранить.
	_check(_teleport(game, "room_tavern_market", MERCHANT_APPROACH), "%s: teleport near merchant" % label)
	ws.request_action()
	await process_frame
	_check(view.is_hub_visible() and game.hub_selected_location == "hub_merchant", "%s: merchant panel opened" % label)
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB)
	await process_frame
	var saved_position: Vector2 = ws.service.position()
	game._on_save()
	await process_frame
	var payload: Dictionary = _saved(PERSIST_SAVE)
	var exploration: Dictionary = payload.get("exploration", {})
	_check(String(exploration.get("location_ref", "")) == "floors/camp_foothold", "%s: v3 exploration location_ref camp (%s)" % [label, String(exploration.get("location_ref", ""))])
	_check(String(exploration.get("room_ref", "")) == "floors/camp_foothold/rooms/room_tavern_market", "%s: v3 exploration room_ref tavern (%s)" % [label, String(exploration.get("room_ref", ""))])
	var saved_pos: Dictionary = exploration.get("position", {})
	_check(absf(float(saved_pos.get("x", -999.0)) - saved_position.x) < 0.01 and absf(float(saved_pos.get("y", -999.0)) - saved_position.y) < 0.01, "%s: v3 exploration position saved (%s vs %s)" % [label, str(saved_pos), str(saved_position)])
	var saved_hub: Dictionary = payload.get("hub", {})
	_check((saved_hub.get("visited", {}) as Dictionary).has("hub_merchant") and String(saved_hub.get("last_location", "")) == "hub_merchant", "%s: hub_state visited/last_location saved" % label)
	await _free_game(spawned)
	# Повторный запуск с тем же сейвом: «Хаб» восстанавливает комнату/позицию/посещения.
	var spawned2 := await _spawn_game(Vector2i(1280, 720), PERSIST_SAVE)
	var game2 = spawned2["game"]
	var view2 = game2.view
	var ws2 = view2.world_screen
	game2.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view2.is_world_visible() and ws2.is_open() and ws2.current_world_id() == "camp_foothold", "%s: reload opens camp" % label)
	_check(ws2.service.current_room_id() == "room_tavern_market", "%s: reload restores saved room (%s)" % [label, ws2.service.current_room_id()])
	_check(ws2.service.position().distance_to(saved_position) < 0.01, "%s: reload restores saved position (%s vs %s)" % [label, str(ws2.service.position()), str(saved_position)])
	_check(bool(game2.session.hub_state["visited"].get("hub_merchant", false)) and String(game2.session.hub_state.get("last_location", "")) == "hub_merchant", "%s: reload restores hub_state" % label)
	# Старая диорама после загрузки выбирает последнюю точку (hub_merchant).
	game2._open_hub()
	await process_frame
	_check(game2.hub_selected_location == "hub_merchant", "%s: legacy panel reopens last location after reload (%s)" % [label, game2.hub_selected_location])
	game2._close_hub()
	await process_frame
	# Повторное взаимодействие не дублирует первый визит в журнале.
	_check(_teleport(game2, "room_tavern_market", MERCHANT_APPROACH), "%s: teleport near merchant after reload" % label)
	ws2.request_action()
	await process_frame
	_check(view2.is_hub_visible() and not view2.hub_log.get_parsed_text().contains("Первое посещение"), "%s: repeat visit adds no first-visit log" % label)
	game2.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB)
	await process_frame
	# Новая игра — старт в хабе как раньше (площадь, spawn_entry).
	_cleanup()
	var spawned3 := await _spawn_game(Vector2i(1280, 720), "user://spatial_hub_flow_tests/new_game.json")
	var game3 = spawned3["game"]
	game3.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(game3.view.is_world_visible() and game3.view.world_screen.service.current_room_id() == "room_camp_center", "%s: new game starts hub at square" % label)
	_check(game3.view.world_screen.service.position() == Vector2(368, 400), "%s: new game hub start position spawn_entry" % label)
	await _free_game(spawned2)
	await _free_game(spawned3)
