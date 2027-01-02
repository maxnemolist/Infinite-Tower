extends SceneTree

## Этап 52 (hotfix V2, «V2: запуск сразу в пространственное лобби, апгрейд
## старых сейвов на Магнуса, визуал Магнуса везде, исправление ввода/кнопок
## лобби»). Проверяет:
## 1) старт сразу в пространственном лобби (новая игра — «Приют Подножия»,
##    сохранение — сохранённую локацию/комнату/позицию), безопасный fallback
##    на старое меню при ошибке контента, возврат в меню (Esc/«Назад») и из
##    меню обратно в лобби (кнопка «Хаб»), работоспособность меню-команд;
## 2) апгрейд доавторского сохранения: байт-в-байт архив, новая игра V2 с
##    Магнусом, идемпотентность/без размножения архивов, сохранение v2/v3 с
##    authored-героем не сбрасывается, ошибка архивации не перезаписывает
##    оригинал;
## 3) визуал Магнуса везде: арена (idle-кадр 48×48 из content/heroes), карточки/
##    панель героя/коллекция (portrait), 2D-сцена хаба, лидер в мире; для
##    legacy-героев — прежний fallback (паритет процедурных ассетов);
## 4) ввод/кнопки лобби и Android touch: реальные InputEventMouseButton/
##    InputEventScreenTouch/InputEventScreenDrag через viewport.push_input —
##    переключение точки и кнопки действий в панели поверх мира, закрытие,
##    джойстик+действие (multi-touch), скрытие touch-контролов на паузе.

const GameSession = preload("res://scripts/application/game_session.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const FaultySaveManager = preload("res://tests/faulty_save_manager.gd")
const PartialArchiveSaveManager = preload("res://tests/partial_archive_save_manager.gd")

const TEST_DIR := "user://startup_lobby_hotfix_tests"
const STARTUP_SAVE := "user://startup_lobby_hotfix_tests/startup.json"
const RESUME_SAVE := "user://startup_lobby_hotfix_tests/resume.json"
const LEGACY_SAVE := "user://startup_lobby_hotfix_tests/legacy_v2.json"
const SESSION_LEGACY := "user://startup_lobby_hotfix_tests/session_legacy.json"
const SESSION_V3 := "user://startup_lobby_hotfix_tests/session_v3.json"
const SESSION_V2_MAGNUS := "user://startup_lobby_hotfix_tests/session_v2_magnus.json"
const SESSION_FAIL := "user://startup_lobby_hotfix_tests/session_fail.json"
const MAIN_LEGACY := "user://startup_lobby_hotfix_tests/main_legacy.json"
const VISUAL_LEGACY := "user://startup_lobby_hotfix_tests/visual_legacy.json"
const INPUT_SAVE := "user://startup_lobby_hotfix_tests/input.json"
const MAGNUS_PORTRAIT := "res://content/heroes/magnus/identity/portrait.png"
const MAGNUS_IDLE_FRAME := "res://content/heroes/magnus/sprites/idle/000.png"

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup_directory()
	await _test_startup_lobby_new_game_and_menu_roundtrip()
	await _test_startup_resumes_saved_location()
	await _test_startup_world_error_fallback()
	_test_export_like_runtime_content_without_raw_png()
	_test_legacy_v2_upgrade_session_policy()
	_test_v3_and_v2_with_magnus_not_reset()
	_test_archive_failure_keeps_original()
	await _test_legacy_v2_upgrade_through_main_scene()
	_test_audit_followups()
	await _test_magnus_visuals_everywhere()
	await _test_legacy_visuals_fallback_parity()
	await _test_lobby_panel_real_clicks_over_world()
	await _test_touch_controls_real_touch_over_world()
	_cleanup_directory()
	print("\nStartup lobby hotfix tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup_directory() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + String(file_name)))

func _remove_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _remove_archives(path: String) -> void:
	var dir_path := path.get_base_dir()
	var prefix := path.get_file().get_basename() + ".pre_v2_archive"
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for file_name in dir.get_files():
		if String(file_name).begins_with(prefix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir_path.path_join(String(file_name))))

func _archive_files(path: String) -> Array[String]:
	var result: Array[String] = []
	var dir_path := path.get_base_dir()
	var prefix := path.get_file().get_basename() + ".pre_v2_archive"
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return result
	for file_name in dir.get_files():
		if String(file_name).begins_with(prefix):
			result.append(dir_path.path_join(String(file_name)))
	result.sort()
	return result

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return raw if typeof(raw) == TYPE_DICTIONARY else {}

func _write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()

func _legacy_hero(id: String, hero_name: String, hero_class: String) -> Dictionary:
	return {
		"id": id, "name": hero_name, "class": hero_class, "level": 1,
		"hp": 120, "max_hp": 120, "attack": 20, "defense": 7, "alive": true, "xp": 0
	}

## Старое доавторское v2-сохранение (как у владельца: h001–h005, этаж 6, золото 355).
func _write_legacy_v2_save(path: String, gold: int = 355, floor_number: int = 6) -> void:
	var payload := {
		"version": 1,
		"schema_version": 2,
		"profile_id": "local-profile",
		"revision": 7,
		"base_revision": 6,
		"client_id": "local-client",
		"operation_id": "op-legacy-v2",
		"updated_at": "2026-01-01 00:00:00",
		"heroes": [
			_legacy_hero("h001", "Рейн", "Воин"),
			_legacy_hero("h002", "Лира", "Лучница"),
			_legacy_hero("h003", "Элвин", "Маг"),
			_legacy_hero("h004", "Бран", "Страж"),
			_legacy_hero("h005", "Тим", "Лекарь")
		],
		"reserve": [],
		"gacha": {"total_pulls": 0, "banners": {}, "duplicates": {}},
		"missions": {"progress": {}, "claimed": {}},
		"hub": {"visited": {}, "last_location": ""},
		"residents": [],
		"civilian": {"assignments": {}},
		"floor": floor_number,
		"gold": gold,
		"guild_time": 3,
		"starter_seed": 0,
		"solo_start": false
	}
	_write_text(path, JSON.stringify(payload, "\t"))

func _spawn(viewport_size: Vector2i, save_path: String, use_startup: bool = true, use_upgrade: bool = true, seed_value: int = 0, force_manual: bool = false) -> Dictionary:
	_remove_file(save_path)
	_remove_file(save_path + ".bak")
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = save_path
	game.start_in_lobby = use_startup
	game.upgrade_legacy_save_on_start = use_upgrade
	# Этап N2: ручное управление хабом сохранено debug-флагом force_manual_world
	# (старые legacy-проверки джойстика/действия); обычная игра — автономный хаб.
	game.force_manual_world = force_manual
	# Этап N3a: этот набор проверяет стартовое лобби/апгрейд, а не туториальный
	# старт (он проверяется в test_tutorial_floor.gd): начинаем сразу с хаба.
	game.start_tutorial_on_new_game = false
	if seed_value != 0:
		game.session.new_game_seed = seed_value
	viewport.add_child(game)
	await process_frame
	await process_frame
	if game.session != null and not game.session.tutorial_done:
		game.session.tutorial_done = true
		game._refresh_ui()
		await process_frame
	return {"viewport": viewport, "game": game}

func _spawn_existing(viewport_size: Vector2i, save_path: String, use_startup: bool = true, use_upgrade: bool = true, force_manual: bool = false) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = save_path
	game.start_in_lobby = use_startup
	game.upgrade_legacy_save_on_start = use_upgrade
	# Этап N1: ручной режим для проверки точной позиции (в observer ИИ идёт сам).
	game.force_manual_world = force_manual
	game.start_tutorial_on_new_game = false
	viewport.add_child(game)
	await process_frame
	await process_frame
	if game.session != null and not game.session.tutorial_done:
		game.session.tutorial_done = true
		game._refresh_ui()
		await process_frame
	return {"viewport": viewport, "game": game}

func _free(spawned: Dictionary) -> void:
	var viewport = spawned.get("viewport", null)
	var game = spawned.get("game", null)
	if game != null and is_instance_valid(game):
		if game.get_parent() != null:
			game.get_parent().remove_child(game)
		game.free()
	if viewport != null and is_instance_valid(viewport):
		viewport.queue_free()
	await process_frame
	await process_frame

func _key(keycode: int, pressed: bool = true) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	return event

func _mouse_button(pos: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = pos
	event.global_position = pos
	return event

func _click(viewport: SubViewport, pos: Vector2) -> void:
	viewport.push_input(_mouse_button(pos, true))
	await process_frame
	viewport.push_input(_mouse_button(pos, false))
	await process_frame
	await process_frame

func _touch(index: int, pos: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = pressed
	event.position = pos
	return event

func _drag(index: int, pos: Vector2) -> InputEventScreenDrag:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = pos
	return event

func _hero_id(hero: Dictionary) -> String:
	return String(hero.get("id", "")).strip_edges()

# --- 1) Старт сразу в лобби + меню как вторичный экран ------------------------------

func _test_startup_lobby_new_game_and_menu_roundtrip() -> void:
	var spawned: Dictionary = await _spawn(Vector2i(1280, 720), STARTUP_SAVE, true, true, 424242)
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	_check(game.session.heroes.size() == 1 and _hero_id(game.session.heroes[0]) == "magnus", "startup: new game starts with authored Magnus (got %s)" % str(game.session.heroes))
	_check(ws != null and view.is_world_visible() and ws.is_open(), "startup: spatial lobby (world) opens immediately")
	_check(ws.current_world_id() == "camp_foothold" and ws.service.current_room_id() == "room_camp_center", "startup: new game lobby is Foothold Refuge square (%s/%s)" % [ws.current_world_id(), ws.service.current_room_id()])
	_check(ws.room_label.text == "Площадь Приюта", "startup: square HUD title (%s)" % ws.room_label.text)
	_check(not view.is_hub_visible(), "startup: legacy diorama panel is not covering the world at start")
	_check(game.screen_stack.current_id() == "world" and game.screen_stack.ids() == PackedStringArray(["main", "world"]), "startup: screen stack main->world (%s)" % str(game.screen_stack.ids()))
	_check(not view.margin.visible and not game.world_toggle_button.is_visible_in_tree(), "startup: old main UI hidden behind world (not first screen)")
	_check(ws.dialogue_panel.visible == false, "startup: clean new game shows no startup notice")
	# Esc/«Назад» из мира → вторичное меню.
	game._unhandled_input(_key(KEY_ESCAPE, true))
	await process_frame
	await process_frame
	_check(not view.is_world_visible() and game.screen_stack.current_id() == "main", "menu: Escape from world returns to old main menu")
	_check(view.margin.visible and game.hero_container.get_child_count() == 1, "menu: main UI visible with one hero card")
	_check(game.heroes.size() == 1 and String((game.heroes[0] as Dictionary).get("name", "")) == "Магнус", "menu: main panel shows Magnus")
	_check(game.hub_toggle_button.is_visible_in_tree() and not game.hub_toggle_button.disabled, "menu: hub button available in main menu")
	# Меню-команды работают (сохранение/открытие legacy-панели хаба).
	game.input_adapter.send_command(InputAdapter.CMD_HUB_PANEL)
	await process_frame
	await process_frame
	_check(view.is_hub_visible() and game.hub_lobby.has_locations(), "menu: CMD_HUB_PANEL opens legacy hub panel from menu")
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB)
	await process_frame
	_check(not view.is_hub_visible(), "menu: CMD_CLOSE_HUB closes legacy hub panel")
	game.input_adapter.send_command(InputAdapter.CMD_SAVE)
	await process_frame
	_check(FileAccess.file_exists(STARTUP_SAVE) and int(_read_json(STARTUP_SAVE).get("schema_version", 0)) == 3, "menu: save command writes v3 save")
	game.input_adapter.send_command(InputAdapter.CMD_SAVE)
	# Из меню обратно в лобби: кнопка «Хаб».
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view.is_world_visible() and ws.is_open() and ws.current_world_id() == "camp_foothold", "menu: hub button returns to spatial lobby from menu")
	_check(game.screen_stack.ids() == PackedStringArray(["main", "world"]), "menu: stack main->world after returning to lobby")
	# Кнопка «Назад» в мире возвращает в меню, «В лагерь» из меню — снова в мир.
	ws.back_button.pressed.emit()
	await process_frame
	await process_frame
	_check(not view.is_world_visible() and game.screen_stack.current_id() == "main", "menu: world back button returns to menu")
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view.is_world_visible() and ws.is_open(), "menu: 'В лагерь' returns from menu to lobby")
	await _free(spawned)
	_remove_file(STARTUP_SAVE)

# --- 2) Старт в сохранённой локации/позиции (resume v3) ----------------------------

func _test_startup_resumes_saved_location() -> void:
	_remove_file(RESUME_SAVE)
	var first: Dictionary = await _spawn(Vector2i(1280, 720), RESUME_SAVE, true, true, 424242)
	var game = first["game"]
	var ws = game.view.world_screen
	game._on_world_travel_requested("floors/floor_001", "")
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "floor_001", "resume: traveled to floor_001 for fixture")
	ws.service.restore_position("room_entrance_hall", Vector2(240, 312), "down")
	ws._on_room_changed(ws.service.current_room_model(), "")
	game._sync_world_state()
	_check(game.session.save_progress(), "resume: fixture saved")
	await _free(first)
	# Повторный запуск: сразу сохранённая локация/комната/позиция (не лагерь и не меню).
	var second: Dictionary = await _spawn_existing(Vector2i(1280, 720), RESUME_SAVE, true, true, true)
	var game2 = second["game"]
	var view2 = game2.view
	var ws2 = view2.world_screen
	_check(view2.is_world_visible() and ws2.is_open(), "resume: startup opens world immediately")
	_check(ws2.current_world_id() == "floor_001" and ws2.service.current_room_id() == "room_entrance_hall", "resume: startup restores saved floor/room (%s/%s)" % [ws2.current_world_id(), ws2.service.current_room_id()])
	_check(ws2.service.position().distance_to(Vector2(240, 312)) < 0.01, "resume: startup restores saved position (%s)" % str(ws2.service.position()))
	_check(not view2.margin.visible, "resume: old menu is not the first screen")
	await _free(second)
	_remove_file(RESUME_SAVE)

# --- 3) Ошибка мира (контент недоступен) → безопасный fallback на меню -------------

func _test_startup_world_error_fallback() -> void:
	var spawned: Dictionary = await _spawn(Vector2i(1280, 720), "user://startup_lobby_hotfix_tests/fallback.json", false, true, 424242)
	var game = spawned["game"]
	var view = game.view
	_check(not view.is_world_visible() and view.margin.visible, "fallback: with startup lobby disabled the menu is shown")
	# Ломаем доступ к общему контенту (как при ошибке загрузки контента мира).
	game.session.content_registry.configure("user://startup_lobby_hotfix_tests/no_content_here", {})
	game._open_startup_lobby()
	await process_frame
	_check(not view.is_world_visible(), "fallback: world not opened on content error")
	_check(view.margin.visible and game.screen_stack.current_id() == "main", "fallback: main menu remains visible")
	var log_text: String = game.log_box.get_parsed_text()
	_check(log_text.contains("Не удалось открыть лобби"), "fallback: log explains safe fallback (%s)" % log_text)
	_check(game.heroes.size() == 1 and _hero_id(game.heroes[0]) == "magnus", "fallback: new game state stays intact")
	await _free(spawned)
	_remove_file("user://startup_lobby_hotfix_tests/fallback.json")

# --- 3b) Runtime-загрузка мира/существ в export-подобной среде (без сырых PNG) -----
# В экспортированной сборке (APK/PCK) PNG лежат только импортированными
# (.ctex/.import), исходных PNG нет; JSON включены include_filter. Runtime
# должен строить модели без файловых проверок сырых PNG (иначе мир на Android
# не открывался), а строгий check_files-режим — по-прежнему требовать файлы.

func _copy_json_tree(source_dir: String, target_dir: String) -> int:
	var copied := 0
	var dir := DirAccess.open(source_dir)
	if dir == null:
		return 0
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target_dir))
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var src_path := source_dir.path_join(entry)
		var dst_path := target_dir.path_join(entry)
		if dir.current_is_dir():
			copied += _copy_json_tree(src_path, dst_path)
		elif entry.ends_with(".json"):
			var bytes := FileAccess.get_file_as_bytes(src_path)
			var out := FileAccess.open(dst_path, FileAccess.WRITE)
			if out != null:
				out.store_buffer(bytes)
				out.close()
				copied += 1
		entry = dir.get_next()
	dir.list_dir_end()
	return copied

func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		var child := path.path_join(entry)
		if dir.current_is_dir():
			_remove_tree(child)
		else:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(child))
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _test_export_like_runtime_content_without_raw_png() -> void:
	var content_root := TEST_DIR + "/export_like_content"
	_remove_tree(content_root)
	var copied := _copy_json_tree("res://content", content_root)
	_check(copied >= 40, "export-like: JSON content copied without raw PNG (%d)" % copied)
	var session_path := TEST_DIR + "/export_like_save.json"
	_remove_file(session_path)
	_remove_file(session_path + ".bak")
	var session = GameSession.new(session_path)
	_check(session.use_strict_content_file_checks, "export-like: desktop/test default keeps strict content file checks")
	session.content_registry.configure(content_root, {})
	# Строгий режим (редактор/десктоп/validate_content) без сырых PNG падает.
	var strict: Dictionary = session.floor_content_adapter.load_floor(session.content_registry, "camp_foothold")
	_check(not bool(strict.get("ok", false)), "export-like: strict check_files mode requires raw PNG files")
	var strict_model: Dictionary = session.load_world_model("camp_foothold")
	_check(not bool(strict_model.get("ok", false)), "export-like: runtime fallback on broken content still works in strict mode")
	# Runtime-загрузка в template-сборке (как в APK) не зависит от сырых PNG.
	session.use_strict_content_file_checks = false
	session.content_registry.configure(content_root, {})
	var model_result: Dictionary = session.load_world_model("camp_foothold")
	_check(bool(model_result.get("ok", false)), "export-like: runtime world model loads (%s)" % str(model_result.get("errors", [])).left(140))
	var model: Dictionary = model_result.get("model", {}) if typeof(model_result.get("model", null)) == TYPE_DICTIONARY else {}
	_check(String(model.get("scene_path", "")) == "res://scenes/world/camp_foothold.tscn", "export-like: scene path resolved")
	_check((model.get("rooms", {}) as Dictionary).has("room_camp_center") and (model.get("rooms", {}) as Dictionary).has("room_tavern_market"), "export-like: rooms built from JSON")
	_check((model.get("hub_locations", {}) as Dictionary).size() == 10, "export-like: hub points mapped")
	var creature_result: Dictionary = session.load_creature_model("ruin_sentinel")
	_check(bool(creature_result.get("ok", false)), "export-like: runtime creature model loads (%s)" % str(creature_result.get("errors", [])).left(140))
	_check(not bool(session.load_world_model("no_such_floor").get("ok", false)), "export-like: unknown floor still rejected")
	session.use_strict_content_file_checks = true
	session.content_registry.configure("res://content", {})
	_remove_tree(content_root)
	_remove_file(session_path)

# --- 3c) Исправления по аудиту этапа 52 (H-1, M-3, L-1..L-4) -----------------------

func _test_audit_followups() -> void:
	# H-1a: герой V2-старта с fallback-маркером (authored_fallback) — не повод
	# для повторного апгрейда/архива на следующем запуске.
	var fallback_path := TEST_DIR + "/fallback_marker.json"
	_remove_file(fallback_path)
	_remove_file(fallback_path + ".bak")
	_remove_archives(fallback_path)
	var seed_session = GameSession.new(fallback_path)
	seed_session.load_or_create()
	seed_session.heroes[0] = {
		"id": "hero_00000001", "name": "Путник", "class": "Воин", "level": 1,
		"hp": 100, "max_hp": 100, "attack": 12, "defense": 5, "alive": true, "xp": 0,
		"rarity": "N", "content_source": "authored_fallback"
	}
	_check(seed_session.save_progress(), "H-1: fallback-starter fixture saved")
	var fallback_loaded = GameSession.new(fallback_path)
	fallback_loaded.load_or_create(true)
	_check(not fallback_loaded.legacy_upgrade_performed, "H-1: authored_fallback hero is a V2 marker (no re-upgrade)")
	_check(_hero_id(fallback_loaded.heroes[0]) == "hero_00000001", "H-1: fallback-starter hero preserved")
	_check(_archive_files(fallback_path).is_empty(), "H-1: no archive created for V2 fallback save")
	_remove_file(fallback_path)
	# H-1b: стартовый пул authored-героев недоступен → апгрейд не выполняется
	# (иначе новая игра получила бы fallback-героя и апгрейд повторялся бы).
	var pool_missing_root := TEST_DIR + "/pool_missing_content"
	_remove_tree(pool_missing_root)
	_copy_json_tree("res://content", pool_missing_root)
	_remove_file(pool_missing_root + "/heroes/starter_pool.json")
	var pool_path := TEST_DIR + "/pool_missing.json"
	_remove_file(pool_path)
	_remove_file(pool_path + ".bak")
	_remove_archives(pool_path)
	_write_legacy_v2_save(pool_path, 355, 6)
	var pool_session = GameSession.new(pool_path)
	pool_session.content_registry.configure(pool_missing_root, {})
	pool_session.load_or_create(true)
	_check(not pool_session.legacy_upgrade_performed, "H-1: starter pool unavailable -> upgrade skipped")
	# Этап N2: лимит отряда 4 — старый 5-геройный сейв сохраняет всех героев
	# (4 в отряде + 1 в резерве), данные не теряются.
	_check(pool_session.heroes.size() == 4 and pool_session.reserve.size() == 1 and _hero_id(pool_session.heroes[0]) == "h001" and pool_session.gold == 355, "H-1: legacy game kept unchanged when starter pool unavailable (5 heroes: 4 party + 1 reserve)")
	_check(_archive_files(pool_path).is_empty(), "H-1: no archive when starter pool unavailable")
	pool_session.content_registry.configure("res://content", {})
	_remove_tree(pool_missing_root)
	_remove_file(pool_path)
	# M-3: legacy-сейв восстановлен из .bak (primary повреждён) → апгрейд
	# архивирует источник восстановления (.bak), оба уведомления сохраняются.
	var recover_path := TEST_DIR + "/recover_legacy.json"
	_remove_file(recover_path)
	_remove_file(recover_path + ".bak")
	_remove_archives(recover_path)
	_write_legacy_v2_save(recover_path, 355, 6)
	var legacy_bytes := FileAccess.get_file_as_bytes(recover_path)
	var bak_file := FileAccess.open(recover_path + ".bak", FileAccess.WRITE)
	bak_file.store_buffer(legacy_bytes)
	bak_file.close()
	var broken_file := FileAccess.open(recover_path, FileAccess.WRITE)
	broken_file.store_string("{broken legacy json")
	broken_file.close()
	var recover_session = GameSession.new(recover_path)
	recover_session.load_or_create(true)
	_check(recover_session.legacy_upgrade_performed, "M-3: legacy .bak recovery upgraded on startup")
	_check(recover_session.heroes.size() == 1 and _hero_id(recover_session.heroes[0]) == "magnus", "M-3: new V2 game with Magnus after .bak recovery")
	var recover_archive: String = String(recover_session.legacy_upgrade_archive_path)
	_check(not recover_archive.is_empty() and FileAccess.file_exists(recover_archive) and FileAccess.get_file_as_bytes(recover_archive) == legacy_bytes, "M-3: .bak source archived byte-for-byte")
	_check(recover_session.load_notice.contains("резервная копия") and recover_session.load_notice.contains("Начата новая игра V2"), "M-3: recovery notice and upgrade notice both kept (%s)" % recover_session.load_notice)
	var corrupt_archived := false
	var recover_dir := DirAccess.open(TEST_DIR)
	if recover_dir != null:
		for file_name in recover_dir.get_files():
			if String(file_name).begins_with("recover_legacy.json.corrupt-"):
				corrupt_archived = true
				break
	_check(corrupt_archived, "M-3: corrupted primary still archived (diagnostics kept)")
	_remove_file(recover_path)
	_remove_file(recover_path + ".bak")
	_remove_archives(recover_path)
	# L-1: обрыв копирования архива не оставляет частичный файл и не трогает оригинал.
	var partial_path := TEST_DIR + "/partial_copy.json"
	_remove_file(partial_path)
	_remove_file(partial_path + ".bak")
	_remove_archives(partial_path)
	_write_legacy_v2_save(partial_path, 355, 6)
	var partial_bytes := FileAccess.get_file_as_bytes(partial_path)
	var partial_manager = PartialArchiveSaveManager.new(partial_path)
	var partial_session = GameSession.new("", partial_manager)
	partial_session.load_or_create(true)
	_check(not partial_session.legacy_upgrade_performed, "L-1: partial archive copy -> no upgrade")
	_check(_archive_files(partial_path).is_empty(), "L-1: partial archive file removed")
	_check(FileAccess.get_file_as_bytes(partial_path) == partial_bytes, "L-1: original untouched on partial copy failure")
	_remove_file(partial_path)
	# L-2: граница тега — чужой файл с похожим префиксом не считается архивом.
	var tag_path := TEST_DIR + "/tag_boundary.json"
	_remove_file(tag_path)
	_remove_file(tag_path + ".bak")
	_remove_archives(tag_path)
	_write_legacy_v2_save(tag_path, 20, 2)
	var tag_bytes := FileAccess.get_file_as_bytes(tag_path)
	var decoy_path := tag_path.get_base_dir() + "/" + tag_path.get_file().get_basename() + ".pre_v2_archive_extra.json"
	var decoy_file := FileAccess.open(decoy_path, FileAccess.WRITE)
	decoy_file.store_buffer(tag_bytes)
	decoy_file.close()
	var tag_session = GameSession.new(tag_path)
	tag_session.load_or_create(true)
	var tag_archive: String = String(tag_session.legacy_upgrade_archive_path)
	_check(tag_session.legacy_upgrade_performed and tag_archive.begins_with(tag_path.get_base_dir() + "/tag_boundary.pre_v2_archive-") and tag_archive != decoy_path, "L-2: real archive created despite similarly-prefixed decoy (%s)" % tag_archive)
	_check(FileAccess.get_file_as_bytes(tag_archive) == tag_bytes, "L-2: archive byte-identical to original")
	_remove_file(decoy_path)
	_remove_file(tag_path)
	_remove_file(tag_path + ".bak")
	_remove_archives(tag_path)
	# L-3: архив создан, но запись новой игры не удалась → предупреждение, оригинал цел.
	var fail_save_path := TEST_DIR + "/upgrade_save_fail.json"
	_remove_file(fail_save_path)
	_remove_file(fail_save_path + ".bak")
	_remove_archives(fail_save_path)
	_write_legacy_v2_save(fail_save_path, 50, 2)
	var fail_save_bytes := FileAccess.get_file_as_bytes(fail_save_path)
	var rename_faulty = FaultySaveManager.new(fail_save_path)
	rename_faulty.fail_rename_to_suffix = ".json"
	rename_faulty.rename_failures_remaining = 1
	var fail_save_session = GameSession.new("", rename_faulty)
	fail_save_session.load_or_create(true)
	_check(fail_save_session.legacy_upgrade_performed, "L-3: archive done, upgrade performed")
	_check(fail_save_session.legacy_upgrade_notice.contains("не сохранена на диск"), "L-3: notice warns new V2 game was not saved (%s)" % fail_save_session.legacy_upgrade_notice)
	_check(FileAccess.get_file_as_bytes(fail_save_path) == fail_save_bytes, "L-3: legacy file still in place after failed new-game save")
	_remove_file(fail_save_path)
	_remove_file(fail_save_path + ".bak")
	_remove_archives(fail_save_path)
	# L-4: при ошибке архивации запись поверх оригинала заблокирована; после
	# восстановления копирования архивация повторяется перед первой записью.
	var pending_path := TEST_DIR + "/pending_archive.json"
	_remove_file(pending_path)
	_remove_file(pending_path + ".bak")
	_remove_archives(pending_path)
	_write_legacy_v2_save(pending_path, 55, 3)
	var pending_bytes := FileAccess.get_file_as_bytes(pending_path)
	var pending_faulty = FaultySaveManager.new(pending_path)
	pending_faulty.fail_copy_to_suffix = ".json"
	var pending_session = GameSession.new("", pending_faulty)
	pending_session.load_or_create(true)
	_check(not pending_session.legacy_upgrade_performed and pending_session.gold == 55, "L-4: legacy game loaded after archive failure")
	_check(not pending_session.save_progress(), "L-4: save blocked while legacy archive is missing")
	_check(FileAccess.get_file_as_bytes(pending_path) == pending_bytes, "L-4: blocked save did not overwrite original legacy save")
	_check(String(pending_faulty.last_save_error).contains("архив"), "L-4: blocked save error explains archive protection (%s)" % pending_faulty.last_save_error)
	pending_faulty.fail_copy_to_suffix = ""
	_check(pending_session.save_progress(), "L-4: save succeeds after archive retry")
	var pending_archives := _archive_files(pending_path)
	_check(pending_archives.size() == 1, "L-4: archive created on retry before overwriting (%d)" % pending_archives.size())
	if pending_archives.size() == 1:
		_check(FileAccess.get_file_as_bytes(pending_archives[0]) == pending_bytes, "L-4: retry archive is byte-identical to original legacy save")
	_remove_file(pending_path)
	_remove_file(pending_path + ".bak")
	_remove_archives(pending_path)

# --- 4) Апгрейд доавторского v2-сохранения (уровень сессии) ------------------------

func _test_legacy_v2_upgrade_session_policy() -> void:
	_remove_file(SESSION_LEGACY)
	_remove_archives(SESSION_LEGACY)
	_write_legacy_v2_save(SESSION_LEGACY, 355, 6)
	var original_bytes := FileAccess.get_file_as_bytes(SESSION_LEGACY)
	_check(original_bytes.size() > 0, "upgrade: legacy fixture written")
	var session = GameSession.new(SESSION_LEGACY)
	session.load_or_create(true)
	_check(session.legacy_upgrade_performed, "upgrade: legacy v2 save detected as pre-authored")
	_check(session.heroes.size() == 1 and _hero_id(session.heroes[0]) == "magnus", "upgrade: new game uses starter pool Magnus (got %s)" % str(session.heroes))
	_check(String((session.heroes[0] as Dictionary).get("name", "")) == "Магнус", "upgrade: Magnus name in roster")
	_check(not session.legacy_upgrade_archive_path.is_empty() and FileAccess.file_exists(session.legacy_upgrade_archive_path), "upgrade: archive file exists (%s)" % session.legacy_upgrade_archive_path)
	var archive_path: String = String(session.legacy_upgrade_archive_path)
	_check(archive_path.get_base_dir() == SESSION_LEGACY.get_base_dir(), "upgrade: archive stored next to the save")
	_check(archive_path.get_file().begins_with("session_legacy.pre_v2_archive"), "upgrade: archive name carries pre_v2_archive marker (%s)" % archive_path.get_file())
	var archived_bytes := FileAccess.get_file_as_bytes(archive_path)
	_check(archived_bytes == original_bytes, "upgrade: archive is byte-identical to the original legacy save")
	var archived_json: Dictionary = _read_json(archive_path)
	var archived_hero_ids: Array = []
	for raw_hero in (archived_json.get("heroes", []) as Array):
		archived_hero_ids.append(String((raw_hero as Dictionary).get("id", "")))
	_check(archived_hero_ids == ["h001", "h002", "h003", "h004", "h005"], "upgrade: archive keeps all old heroes (%s)" % str(archived_hero_ids))
	_check(int(archived_json.get("floor", 0)) == 6 and int(archived_json.get("gold", 0)) == 355, "upgrade: archive keeps old floor/gold")
	_check(session.legacy_upgrade_notice.contains(archive_path) and session.legacy_upgrade_notice.contains("Начата новая игра V2: Магнус"), "upgrade: clear notice with archive path (%s)" % session.legacy_upgrade_notice)
	_check(session.load_notice.contains("Начата новая игра V2: Магнус"), "upgrade: load_notice shows V2 message")
	# Новая игра V2 сразу сохранена (v3, Магнус), старые герои в рабочий сейв не попали.
	var saved_now := _read_json(SESSION_LEGACY)
	_check(int(saved_now.get("schema_version", 0)) == 3, "upgrade: new V2 save written as schema 3")
	var saved_hero_ids: Array = []
	for raw_hero in (saved_now.get("heroes", []) as Array):
		saved_hero_ids.append(String((raw_hero as Dictionary).get("id", "")))
	_check(saved_hero_ids == ["magnus"], "upgrade: save now contains only Magnus (%s)" % str(saved_hero_ids))
	_check(int(saved_now.get("gold", 0)) == 100 and int(saved_now.get("floor", 0)) == 1, "upgrade: old progress not carried over to new V2 game")
	var archive_files := _archive_files(SESSION_LEGACY)
	_check(archive_files.size() == 1, "upgrade: exactly one archive created (%d)" % archive_files.size())
	# Повторный запуск: загружается уже V2-сохранение с Магнусом, апгрейд не повторяется.
	var reloaded = GameSession.new(SESSION_LEGACY)
	reloaded.load_or_create(true)
	_check(not reloaded.legacy_upgrade_performed, "upgrade: second launch does not upgrade again")
	_check(reloaded.heroes.size() == 1 and _hero_id(reloaded.heroes[0]) == "magnus", "upgrade: second launch keeps Magnus")
	_check(_archive_files(SESSION_LEGACY).size() == 1, "upgrade: second launch does not create extra archives")
	# Повторный запуск с восстановленным legacy-файлом (например, выход до сохранения):
	# архив с тем же содержимым переиспользуется, новый файл не плодится.
	var restore_file := FileAccess.open(SESSION_LEGACY, FileAccess.WRITE)
	restore_file.store_buffer(original_bytes)
	restore_file.close()
	var retried = GameSession.new(SESSION_LEGACY)
	retried.load_or_create(true)
	_check(retried.legacy_upgrade_performed and _hero_id(retried.heroes[0]) == "magnus", "upgrade: retried upgrade starts V2 again")
	_check(retried.legacy_upgrade_archive_path == archive_path, "upgrade: identical archive is reused (%s vs %s)" % [retried.legacy_upgrade_archive_path, archive_path])
	_check(_archive_files(SESSION_LEGACY).size() == 1, "upgrade: retried upgrade does not multiply archives")
	# Прямой вызов без политики (тесты/инструменты) сохраняет прежнее поведение чтения.
	var legacy_restore := FileAccess.open(SESSION_LEGACY, FileAccess.WRITE)
	legacy_restore.store_buffer(original_bytes)
	legacy_restore.close()
	var plain = GameSession.new(SESSION_LEGACY)
	plain.load_or_create()
	_check(_hero_id(plain.heroes[0]) == "h001" and plain.heroes.size() == 4 and plain.reserve.size() == 1, "upgrade: load_or_create(false) keeps legacy read compatibility (5 heroes: 4 party + 1 reserve)")
	_check(plain.gold == 355 and plain.floor_number == 6, "upgrade: load_or_create(false) keeps old progress")
	_remove_file(SESSION_LEGACY)
	_remove_archives(SESSION_LEGACY)

# --- 5) v3 и v2-сохранения с Магнусом не сбрасываются --------------------------------

func _test_v3_and_v2_with_magnus_not_reset() -> void:
	# v3-сохранение с Магнусом (прогресс + этаж) не сбрасывается.
	_remove_file(SESSION_V3)
	_remove_archives(SESSION_V3)
	var v3_session = GameSession.new(SESSION_V3)
	v3_session.load_or_create()
	_check(_hero_id(v3_session.heroes[0]) == "magnus", "v3 magnus fixture: new game is Magnus")
	v3_session.gold = 540
	v3_session.floor_number = 4
	v3_session.exploration_state["location_ref"] = "floors/floor_001"
	v3_session.exploration_state["room_ref"] = "floors/floor_001/rooms/room_entrance_hall"
	_check(v3_session.save_progress(), "v3 magnus fixture saved")
	var v3_loaded = GameSession.new(SESSION_V3)
	v3_loaded.load_or_create(true)
	_check(not v3_loaded.legacy_upgrade_performed, "v3 magnus: not treated as pre-V2")
	_check(v3_loaded.heroes.size() == 1 and _hero_id(v3_loaded.heroes[0]) == "magnus", "v3 magnus: hero kept")
	_check(v3_loaded.gold == 540 and v3_loaded.floor_number == 4, "v3 magnus: progress kept (%d gold, floor %d)" % [v3_loaded.gold, v3_loaded.floor_number])
	_check(String(v3_loaded.get_exploration_state().get("room_ref", "")) == "floors/floor_001/rooms/room_entrance_hall", "v3 magnus: exploration kept")
	_check(_archive_files(SESSION_V3).is_empty(), "v3 magnus: no archive created")
	_remove_file(SESSION_V3)
	# v2-сохранение (schema 2, как H1/H2) с authored-героем не сбрасывается.
	_remove_file(SESSION_V2_MAGNUS)
	_remove_archives(SESSION_V2_MAGNUS)
	var seed_path := "user://startup_lobby_hotfix_tests/seed_tmp.json"
	_remove_file(seed_path)
	_remove_file(seed_path + ".bak")
	var seed_session = GameSession.new(seed_path)
	seed_session.load_or_create()
	_remove_file(seed_path)
	var magnus_hero: Dictionary = (seed_session.heroes[0] as Dictionary).duplicate(true)
	var v2_payload := {
		"version": 1,
		"schema_version": 2,
		"profile_id": "local-profile",
		"revision": 3,
		"base_revision": 2,
		"client_id": "local-client",
		"operation_id": "op-v2-magnus",
		"updated_at": "2026-01-01 00:00:00",
		"heroes": [magnus_hero],
		"reserve": [],
		"gacha": {"total_pulls": 0, "banners": {}, "duplicates": {}},
		"missions": {"progress": {}, "claimed": {}},
		"hub": {"visited": {}, "last_location": ""},
		"residents": [],
		"civilian": {"assignments": {}},
		"floor": 2,
		"gold": 777,
		"guild_time": 5,
		"starter_seed": 424242,
		"solo_start": true
	}
	_write_text(SESSION_V2_MAGNUS, JSON.stringify(v2_payload, "\t"))
	var v2_loaded = GameSession.new(SESSION_V2_MAGNUS)
	v2_loaded.load_or_create(true)
	_check(not v2_loaded.legacy_upgrade_performed, "v2 magnus: not treated as pre-V2")
	_check(v2_loaded.heroes.size() == 1 and _hero_id(v2_loaded.heroes[0]) == "magnus", "v2 magnus: hero kept (%s)" % str(v2_loaded.heroes))
	_check(v2_loaded.gold == 777 and v2_loaded.floor_number == 2 and v2_loaded.guild_time == 5, "v2 magnus: progress kept")
	_check(_archive_files(SESSION_V2_MAGNUS).is_empty(), "v2 magnus: no archive created")
	_remove_file(SESSION_V2_MAGNUS)

# --- 6) Ошибка архивации: оригинал не перезаписывается ------------------------------

func _test_archive_failure_keeps_original() -> void:
	_remove_file(SESSION_FAIL)
	_remove_archives(SESSION_FAIL)
	_write_legacy_v2_save(SESSION_FAIL, 355, 6)
	var original_bytes := FileAccess.get_file_as_bytes(SESSION_FAIL)
	var faulty := FaultySaveManager.new(SESSION_FAIL)
	faulty.fail_copy_to_suffix = ".json"
	var session = GameSession.new("", faulty)
	session.load_or_create(true)
	_check(not session.legacy_upgrade_performed, "archive failure: upgrade not performed")
	_check(session.heroes.size() == 4 and session.reserve.size() == 1 and _hero_id(session.heroes[0]) == "h001" and _hero_id(session.reserve[0]) == "h005", "archive failure: legacy roster loaded unchanged (5 heroes: 4 party + 1 reserve)")
	_check(session.gold == 355 and session.floor_number == 6, "archive failure: legacy progress intact")
	_check(session.legacy_upgrade_archive_path.is_empty(), "archive failure: no archive path reported")
	_check(session.legacy_upgrade_notice.contains("Не удалось сохранить архив"), "archive failure: warning notice (%s)" % session.legacy_upgrade_notice)
	_check(FileAccess.get_file_as_bytes(SESSION_FAIL) == original_bytes, "archive failure: original save bytes untouched")
	_check(_archive_files(SESSION_FAIL).is_empty(), "archive failure: no partial archive files left")
	_check(int(_read_json(SESSION_FAIL).get("schema_version", 0)) == 2, "archive failure: original remains v2")
	_check(not session.save_progress(), "archive failure: saving over unarchived legacy is blocked")
	_check(FileAccess.get_file_as_bytes(SESSION_FAIL) == original_bytes, "archive failure: blocked save keeps original bytes")
	_remove_file(SESSION_FAIL)
	_remove_file(SESSION_FAIL + ".bak")

# --- 7) Апгрейд через main.tscn (реальный старт игры) -------------------------------

func _test_legacy_v2_upgrade_through_main_scene() -> void:
	_remove_file(MAIN_LEGACY)
	_remove_archives(MAIN_LEGACY)
	_write_legacy_v2_save(MAIN_LEGACY, 355, 6)
	var original_bytes := FileAccess.get_file_as_bytes(MAIN_LEGACY)
	var spawned: Dictionary = await _spawn_existing(Vector2i(1280, 720), MAIN_LEGACY, true, true)
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	# Старые герои не показаны; лобби новой игры V2 открыто сразу.
	_check(game.session.legacy_upgrade_performed, "main upgrade: legacy v2 save upgraded on startup")
	_check(game.session.heroes.size() == 1 and _hero_id(game.session.heroes[0]) == "magnus", "main upgrade: roster is Magnus (got %s)" % str(game.session.heroes))
	_check(view.is_world_visible() and ws.is_open() and ws.current_world_id() == "camp_foothold" and ws.service.current_room_id() == "room_camp_center", "main upgrade: starts in spatial lobby square")
	_check(not view.margin.visible and not view.is_hub_visible(), "main upgrade: old menu/legacy panel not shown")
	var archive_files := _archive_files(MAIN_LEGACY)
	_check(archive_files.size() == 1, "main upgrade: one archive file created (%d)" % archive_files.size())
	if archive_files.size() == 1:
		_check(FileAccess.get_file_as_bytes(archive_files[0]) == original_bytes, "main upgrade: archive matches original byte-for-byte")
		_check(archive_files[0].get_base_dir() == MAIN_LEGACY.get_base_dir(), "main upgrade: archive next to save")
	_check(game.log_box.get_parsed_text().contains("Начата новая игра V2: Магнус"), "main upgrade: log has V2 message")
	_check(ws.dialogue_text().contains("Начата новая игра V2: Магнус") and ws.dialogue_text().contains("архив"), "main upgrade: world notice explains archive + new game (%s)" % ws.dialogue_text())
	var saved_now := _read_json(MAIN_LEGACY)
	_check(int(saved_now.get("schema_version", 0)) == 3 and String(((saved_now.get("heroes", []) as Array)[0] as Dictionary).get("id", "")) == "magnus", "main upgrade: save on disk is V2 game with Magnus")
	# В меню — один герой Магнус (старые h001–h005 не показаны).
	game._unhandled_input(_key(KEY_ESCAPE, true))
	await process_frame
	await process_frame
	_check(game.hero_container.get_child_count() == 1, "main upgrade: main menu lists only Magnus (%d cards)" % game.hero_container.get_child_count())
	_check(String((game.heroes[0] as Dictionary).get("name", "")) == "Магнус", "main upgrade: menu hero name Magnus")
	await _free(spawned)
	# Повторный запуск игры: апгрейд не повторяется, архив не плодится.
	var second: Dictionary = await _spawn_existing(Vector2i(1280, 720), MAIN_LEGACY, true, true)
	var game2 = second["game"]
	_check(not game2.session.legacy_upgrade_performed, "main upgrade: relaunch does not upgrade again")
	_check(_hero_id(game2.session.heroes[0]) == "magnus", "main upgrade: relaunch keeps Magnus")
	_check(_archive_files(MAIN_LEGACY).size() == 1, "main upgrade: relaunch does not add archives")
	_check(game2.view.is_world_visible(), "main upgrade: relaunch still opens lobby")
	await _free(second)
	_remove_file(MAIN_LEGACY)
	_remove_archives(MAIN_LEGACY)

# --- 8) Визуал Магнуса везде ---------------------------------------------------------

func _test_magnus_visuals_everywhere() -> void:
	var spawned: Dictionary = await _spawn(Vector2i(1280, 720), "user://startup_lobby_hotfix_tests/visual.json", true, true, 424242)
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var assets = view.assets
	var portrait: Texture2D = assets.texture_from_path(MAGNUS_PORTRAIT)
	var idle_frame: Texture2D = assets.texture_from_path(MAGNUS_IDLE_FRAME)
	_check(portrait != null and portrait.get_size() == Vector2(64, 64), "magnus visual: authored portrait loaded (%s)" % str(portrait.get_size() if portrait != null else Vector2.ZERO))
	_check(idle_frame != null and idle_frame.get_size() == Vector2(48, 48), "magnus visual: authored idle frame 48x48 loaded")
	# Мир/хаб: лидер — авторский спрайт Магнуса (idle/walk по манифесту).
	_check(ws.world_scene != null, "magnus visual: world scene present")
	var world_hero_view: Dictionary = ws.world_scene.hero_view if ws.world_scene != null and typeof(ws.world_scene.hero_view) == TYPE_DICTIONARY else {}
	_check(bool(world_hero_view.get("available", false)), "magnus visual: world leader uses authored hero view")
	_check(String(ws.world_scene.hero_id) == "magnus", "magnus visual: world leader id magnus")
	var world_anims: Dictionary = world_hero_view.get("animations", {}) if typeof(world_hero_view.get("animations", {})) == TYPE_DICTIONARY else {}
	_check(world_anims.has("idle") and world_anims.has("walk"), "magnus visual: world leader has idle/walk animations")
	# Боевая арена: спрайт Магнуса — его idle-кадр 48×48 (не синий классовый chibi).
	var arena = view.battle_arena
	_check(arena != null and arena._heroes.size() == 1, "magnus visual: arena preview has one hero")
	if arena != null and arena._heroes.size() == 1:
		var arena_sprite: Texture2D = arena._heroes[0].get("sprite", null)
		_check(arena_sprite != null and is_same(arena_sprite, idle_frame), "magnus visual: arena hero sprite is authored Magnus idle frame")
		_check(arena_sprite != null and arena_sprite.get_size() == Vector2(48, 48), "magnus visual: arena sprite 48x48")
		_check(not is_same(arena_sprite, assets.battle_hero_texture("magnus", "Паладин", "SSR")), "magnus visual: arena sprite is not the legacy procedural chibi")
	var arena_hero_units: Array = arena.get_units().get("heroes", []) if typeof(arena.get_units().get("heroes", [])) == TYPE_ARRAY else []
	_check(not arena_hero_units.is_empty() and bool((arena_hero_units[0] as Dictionary).get("has_sprite", false)), "magnus visual: arena unit reports sprite")
	# Старый UI: карточки отряда/коллекции и панель героя — portrait Магнуса.
	var card: Button = game.hero_container.get_child(0) as Button
	_check(card != null and card.icon != null and is_same(card.icon, portrait), "magnus visual: party card icon is authored portrait")
	_check(game.collection_container.get_child_count() >= 1 and is_same((game.collection_container.get_child(0) as Button).icon, portrait), "magnus visual: collection card icon is authored portrait")
	_check(view.hero_detail_portrait.visible and is_same(view.hero_detail_portrait.texture, portrait), "magnus visual: hero detail portrait is authored portrait")
	# 2D-сцена legacy-хаба (HubLobby): авторский спрайт Магнуса вместо классового chibi.
	_check(game.hub_lobby != null and is_same(game.hub_lobby.authored_sprite_for("magnus"), idle_frame), "magnus visual: HubLobby has authored sprite for magnus")
	_check(is_same(game.hub_lobby._sprite_for("magnus", "Паладин", "SSR"), idle_frame), "magnus visual: HubLobby _sprite_for magnus uses authored sprite")
	# Бой: в бою на арене — тоже спрайт Магнуса (idle-кадр), карточка боя — portrait.
	game._unhandled_input(_key(KEY_ESCAPE, true))
	await process_frame
	await process_frame
	game._on_start_battle()
	await process_frame
	await process_frame
	_check(game.battle_running and game.battle != null and game.battle.party.size() == 1, "magnus visual: legacy battle started with Magnus")
	if game.battle_running and arena != null and arena._heroes.size() == 1:
		_check(is_same(arena._heroes[0].get("sprite", null), idle_frame), "magnus visual: arena during battle uses authored Magnus sprite")
		var battle_card: Button = game.hero_container.get_child(0) as Button
		_check(battle_card != null and is_same(battle_card.icon, portrait), "magnus visual: battle party card uses authored portrait")
	game._on_pause()
	await _free(spawned)
	_remove_file("user://startup_lobby_hotfix_tests/visual.json")

# --- 9) Legacy-герои: прежний fallback-визуал (паритет) -----------------------------

func _test_legacy_visuals_fallback_parity() -> void:
	_write_legacy_v2_save(VISUAL_LEGACY, 355, 6)
	var spawned: Dictionary = await _spawn_existing(Vector2i(1280, 720), VISUAL_LEGACY, false, false)
	var game = spawned["game"]
	var view = game.view
	var assets = view.assets
	var first_hero: Dictionary = game.heroes[0]
	var hero_id := _hero_id(first_hero)
	var hero_class := String(first_hero.get("class", ""))
	var hero_rarity := String(first_hero.get("rarity", ""))
	_check(hero_id == "h001" and game.heroes.size() == 4 and game.session.reserve.size() == 1, "legacy visual: legacy save loaded unchanged (4 party + 1 reserve = 5 heroes) (%s)" % hero_id)
	var arena = view.battle_arena
	var expected_battle: Texture2D = assets.battle_hero_texture(hero_id, hero_class, hero_rarity)
	_check(arena != null and arena._heroes.size() == 4 and is_same(arena._heroes[0].get("sprite", null), expected_battle), "legacy visual: arena keeps procedural battle sprite fallback")
	var expected_icon: Texture2D = assets.hero_texture(hero_id, hero_class, hero_rarity)
	var card: Button = game.hero_container.get_child(0) as Button
	_check(card != null and is_same(card.icon, expected_icon), "legacy visual: card icon keeps legacy portrait fallback")
	_check(is_same(view.hero_detail_portrait.texture, expected_icon), "legacy visual: detail portrait keeps legacy fallback")
	_check(game.session.get_authored_hero_sprite_path(hero_id).is_empty(), "legacy visual: no authored sprite path for legacy id")
	_check(game.hub_lobby.authored_sprite_for(hero_id) == null, "legacy visual: HubLobby has no authored entry for legacy id")
	_check(is_same(game.hub_lobby._sprite_for(hero_id, hero_class, hero_rarity), expected_battle), "legacy visual: HubLobby keeps battle-hero fallback for legacy id")
	await _free(spawned)
	_remove_file(VISUAL_LEGACY)

# --- 10) Клики/тач в панели лобби поверх мира (реальные события) --------------------

func _test_lobby_panel_real_clicks_over_world() -> void:
	for size in [Vector2i(1280, 720), Vector2i(800, 450)]:
		var label := "wide" if size.x >= 1280 else "compact"
		# Этап N2: legacy-панель поверх ручного (debug) мира — force_manual_world.
		var spawned: Dictionary = await _spawn(size, INPUT_SAVE, true, true, 424242, true)
		var viewport: SubViewport = spawned["viewport"]
		var game = spawned["game"]
		var view = game.view
		var ws = view.world_screen
		var lobby = game.hub_lobby
		_check(ws.is_open() and not view.is_hub_visible(), "input %s: startup world open, panel closed" % label)
		# Панель точки открывается поверх приостановленного мира (как взаимодействие с точкой).
		game._open_hub_panel("hub_tavern")
		await process_frame
		await process_frame
		_check(view.is_hub_visible() and ws.is_paused(), "input %s: point panel open over paused world" % label)
		_check(view.hub_root.get_parent() == view.host and view.hub_root.get_index() > ws.get_index(), "input %s: hub overlay root above world in host" % label)
		_check(ws.back_button.disabled, "input %s: world back button disabled while panel open" % label)
		var position_before: Vector2 = ws.service.position()
		var room_before: String = String(ws.service.current_room_id())
		# Реальный клик по маркеру другой точки переключает точку (не перехвачен миром).
		var merchant_center: Vector2 = lobby.global_position + lobby.marker_rect("hub_merchant").get_center()
		_check(lobby.get_global_rect().has_point(merchant_center), "input %s: merchant marker inside lobby rect" % label)
		await _click(viewport, merchant_center)
		_check(game.hub_selected_location == "hub_merchant", "input %s: real click on marker switches location (got '%s')" % [label, game.hub_selected_location])
		_check(view.hub_location_name_label.text.contains("Лавка"), "input %s: panel header switched to merchant (%s)" % [label, view.hub_location_name_label.text])
		# Реальный клик по кнопке действия панели («Купить настой») исполняет команду.
		var gold_before: int = int(game.gold)
		var buy_button: Button = null
		for child in view.hub_actions_row.get_children():
			if child is Button and (child as Button).text == "Купить настой":
				buy_button = child as Button
				break
		_check(buy_button != null and not buy_button.disabled, "input %s: merchant buy button present/enabled" % label)
		if buy_button != null:
			_check(view.hub_actions_row.get_global_rect().intersects(buy_button.get_global_rect()), "input %s: action button inside visible row" % label)
			await _click(viewport, buy_button.get_global_rect().get_center())
			_check(int(game.gold) < gold_before, "input %s: real click on action button executes command (gold %d -> %d)" % [label, gold_before, int(game.gold)])
		# Тап (ScreenTouch) по маркеру другой точки тоже переключает точку.
		var tavern_center: Vector2 = lobby.global_position + lobby.marker_rect("hub_tavern").get_center()
		viewport.push_input(_touch(0, tavern_center, true))
		await process_frame
		viewport.push_input(_touch(0, tavern_center, false))
		await process_frame
		await process_frame
		_check(game.hub_selected_location == "hub_tavern", "input %s: touch tap on marker switches location (got '%s')" % [label, game.hub_selected_location])
		# Кнопка действия таверны «Прожить день в гильдии» через реальный клик.
		var guild_before: int = int(game.session.guild_time)
		var day_button: Button = null
		for child in view.hub_actions_row.get_children():
			if child is Button and (child as Button).text == "Прожить день в гильдии":
				day_button = child as Button
				break
		_check(day_button != null and not day_button.disabled, "input %s: tavern guild day button present/enabled" % label)
		if day_button != null:
			await _click(viewport, day_button.get_global_rect().get_center())
			_check(int(game.session.guild_time) == guild_before + 1, "input %s: guild day executed by real click (%d -> %d)" % [label, guild_before, int(game.session.guild_time)])
		_check(view.is_hub_visible() and ws.is_paused(), "input %s: panel stays open after action" % label)
		# Реальный клик по «Закрыть (Esc)» закрывает панель и возвращает мир на ту же позицию.
		_check(view.hub_close_button.is_visible_in_tree() and not view.hub_close_button.disabled, "input %s: close button visible/enabled" % label)
		await _click(viewport, view.hub_close_button.get_global_rect().get_center())
		_check(not view.is_hub_visible(), "input %s: real click closes hub panel" % label)
		_check(not ws.is_paused() and not ws.back_button.disabled, "input %s: world resumed after closing panel" % label)
		_check(ws.service.position().distance_to(position_before) < 0.01 and ws.service.current_room_id() == room_before, "input %s: world stays at same position/room after panel" % label)
		_check(view.is_world_visible(), "input %s: world still visible after closing panel" % label)
		await _free(spawned)
		_remove_file(INPUT_SAVE)

# --- 11) Touch-управление мира (джойстик + действие, multi-touch, пауза) -----------

func _test_touch_controls_real_touch_over_world() -> void:
	# Этап N2: ручной джойстик/действие в хабе — только по debug-флагу.
	var spawned: Dictionary = await _spawn(Vector2i(800, 450), INPUT_SAVE, true, true, 424242, true)
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	_check(ws.is_open() and ws.mouse_filter == Control.MOUSE_FILTER_IGNORE, "touch: world screen does not swallow GUI/world input (mouse_filter ignore)")
	# Android-подобное включение touch-управления: контролы видны сразу в открытом мире.
	ws.enable_touch_controls(true)
	await process_frame
	_check(ws.touch_enabled() and ws.touch_controls.visible and ws.touch_controls.is_visible_in_tree(), "touch: virtual controls visible with world open")
	_check(ws.hint_label.text.contains("Джойстик") and ws.hint_label.text.contains("действие"), "touch: HUD hint mentions joystick and action (%s)" % ws.hint_label.text)
	var joy_center: Vector2 = ws.touch_controls.joystick_center()
	var action_center: Vector2 = ws.touch_controls.action_center()
	_check(joy_center.x >= 0.0 and joy_center.y <= 450.0 and action_center.x <= 800.0 and action_center.y <= 450.0, "touch: controls inside compact screen")
	# Касание джойстика проходит через реальный ввод (не прямой вызов _unhandled_input).
	ws.service.restore_position("room_camp_center", Vector2(368, 400), "down")
	ws._on_room_changed(ws.service.current_room_model(), "")
	await process_frame
	var start_pos: Vector2 = ws.service.position()
	viewport.push_input(_touch(0, joy_center + Vector2(48, 0), true))
	await process_frame
	_check(game.input_adapter.world_axis().x > 0.5, "touch: joystick press sets movement axis (%s)" % str(game.input_adapter.world_axis()))
	_check(ws.touch_controls.active_touch_count() == 1, "touch: one active touch on joystick")
	for i in range(10):
		await process_frame
	_check(ws.service.position().x > start_pos.x + 0.5, "touch: player moves by real touch joystick (%.2f -> %.2f)" % [start_pos.x, ws.service.position().x])
	# Перетаскивание джойстика вверх меняет ось.
	viewport.push_input(_drag(0, joy_center + Vector2(0, -48)))
	await process_frame
	_check(game.input_adapter.world_axis().y < -0.5, "touch: drag updates joystick axis (%s)" % str(game.input_adapter.world_axis()))
	viewport.push_input(_touch(0, joy_center + Vector2(0, -48), false))
	await process_frame
	_check(game.input_adapter.world_axis() == Vector2.ZERO and ws.touch_controls.active_touch_count() == 0, "touch: release clears axis and active touches")
	# Multi-touch: не отпуская джойстик, вторым касанием нажимаем «Действие»
	# (в пустой точке площади, без объекта взаимодействия рядом).
	ws.service.restore_position("room_camp_center", Vector2(368, 400), "down")
	ws._on_room_changed(ws.service.current_room_model(), "")
	await process_frame
	var presses_before: int = int(ws.touch_controls.action_press_count())
	viewport.push_input(_touch(5, joy_center + Vector2(48, 0), true))
	await process_frame
	viewport.push_input(_touch(6, action_center, true))
	_check(int(ws.touch_controls.action_press_count()) == presses_before + 1, "touch: action button press registered")
	_check(ws.touch_controls.active_touch_count() == 2, "touch: multi-touch joystick+action tracked independently (%d)" % ws.touch_controls.active_touch_count())
	_check(game.input_adapter.world_axis().x > 0.5, "touch: joystick axis kept while action finger pressed")
	viewport.push_input(_touch(6, action_center, false))
	await process_frame
	_check(ws.touch_controls.active_touch_count() == 1, "touch: action release keeps joystick touch")
	viewport.push_input(_touch(5, joy_center + Vector2(48, 0), false))
	await process_frame
	_check(game.input_adapter.world_axis() == Vector2.ZERO and ws.touch_controls.active_touch_count() == 0, "touch: both fingers released")
	# Тап по кнопке действия у точки хаба открывает панель точки (как на Android).
	ws.service.restore_position("room_camp_center", Vector2(192, 240), "up")
	ws._on_room_changed(ws.service.current_room_model(), "")
	await process_frame
	var action_presses_before: int = int(ws.touch_controls.action_press_count())
	viewport.push_input(_touch(2, action_center, true))
	await process_frame
	viewport.push_input(_touch(2, action_center, false))
	await process_frame
	await process_frame
	_check(int(ws.touch_controls.action_press_count()) == action_presses_before + 1, "touch: action tap counted")
	_check(view.is_hub_visible() and ws.is_paused(), "touch: action tap at hub point opens point panel")
	# Пока открыта панель — touch-контролы скрыты и мир не получает касаний.
	_check(not ws.touch_controls.visible, "touch: controls hidden while panel open (paused)")
	viewport.push_input(_touch(3, joy_center + Vector2(48, 0), true))
	await process_frame
	_check(game.input_adapter.world_axis() == Vector2.ZERO, "touch: joystick input ignored while panel open")
	viewport.push_input(_touch(3, joy_center + Vector2(48, 0), false))
	await process_frame
	# Закрываем панель командой — touch-контролы снова видны и работают.
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB)
	await process_frame
	await process_frame
	_check(not view.is_hub_visible() and not ws.is_paused(), "touch: panel closed, world resumed")
	_check(ws.touch_controls.visible and ws.touch_controls.is_visible_in_tree() and not ws.back_button.disabled, "touch: controls and back button restored after panel")
	viewport.push_input(_touch(4, joy_center + Vector2(48, 0), true))
	await process_frame
	_check(game.input_adapter.world_axis().x > 0.5, "touch: joystick works again after closing panel")
	viewport.push_input(_touch(4, joy_center + Vector2(48, 0), false))
	await process_frame
	_check(game.input_adapter.world_axis() == Vector2.ZERO, "touch: no stuck input after closing panel")
	# Старый UI: реальный клик по кнопке «Хаб» в меню после выхода из мира.
	ws.back_button.pressed.emit()
	await process_frame
	await process_frame
	_check(not view.is_world_visible() and view.margin.visible, "menu: back button closes world to main menu")
	var hub_center: Vector2 = game.hub_toggle_button.get_global_rect().get_center()
	_check(game.hub_toggle_button.is_visible_in_tree() and game.hub_toggle_button.size.y >= 48.0, "menu: hub button visible with touch height")
	await _click(viewport, hub_center)
	_check(view.is_world_visible() and ws.is_open(), "menu: real click on hub button reopens lobby")
	await _free(spawned)
	_remove_file(INPUT_SAVE)
