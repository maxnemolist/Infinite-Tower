extends SceneTree
## Этап 7a: живые актёры пространственного хаба (герои/обыватели по расписанию).
## Проверяет: герои отряда/резерва и обыватели/профессии видны в мире у своих
## точек согласно get_hub_view().schedule (день/вечер), ведущий герой не
## дублируется; детерминированная анимация/патрулирование; пузыри/реплики
## (hub_events/quotes) и лимиты; разговор с актёром по действию; смена дня
## обновляет расписание/актёров; отсутствие граждан — fallback без актёров;
## спрайты актёров (24×32, nearest, профессии различаются).

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const ProfessionsLoader = preload("res://scripts/infrastructure/professions_loader.gd")
const HeroGeneratorConfigLoader = preload("res://scripts/infrastructure/hero_generator_config_loader.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const GameSession = preload("res://scripts/application/game_session.gd")

const TEST_DIR := "user://spatial_hub_actors_tests"
const SAVE_PATH := "user://spatial_hub_actors_tests/actors.json"
const SOLO_SAVE := "user://spatial_hub_actors_tests/solo.json"

var _passed := 0
var _failed := 0
var _professions_index: Dictionary = {}
var _talent_config: Dictionary = {}
var _hero_config: Dictionary = {}
var _class_names: Dictionary = {}
var _events: Array = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s" % TEST_DIR)
		quit(1)
		return
	var professions_loader = ProfessionsLoader.new()
	var professions: Dictionary = professions_loader.load_professions()
	if professions.is_empty():
		printerr("FAIL: professions failed: %s" % professions_loader.last_error)
		quit(1)
		return
	_professions_index = professions.get("index", {})
	_talent_config = professions.get("talent", {})
	var config_loader = HeroGeneratorConfigLoader.new()
	_hero_config = config_loader.load_config()
	if _hero_config.is_empty():
		printerr("FAIL: hero generator config failed: %s" % config_loader.last_error)
		quit(1)
		return
	var catalogs: Dictionary = RpgCatalogLoader.new().load_all()
	for raw_class in (catalogs.get("classes", []) as Array):
		if typeof(raw_class) == TYPE_DICTIONARY:
			_class_names[String((raw_class as Dictionary).get("id", ""))] = String((raw_class as Dictionary).get("name", ""))
	await _test_actors_in_world()
	await _test_solo_no_actors_fallback()
	_cleanup()
	print("\nSpatial hub actors tests: %d passed, %d failed" % [_passed, _failed])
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

func _write_legacy_save(path: String, gold: int = 300) -> void:
	_cleanup()
	var payload := {
		"version": 1,
		"schema_version": 2,
		"heroes": HeroContentLoader.new().load_starting_party(),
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
	# Этап N2: legacy-проверки ручного хаба — debug-флаг force_manual_world.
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

func _generate_resident(session, seed_value: int, profession_id: String) -> Dictionary:
	var profession: Dictionary = _professions_index.get(profession_id, {})
	var generation: Dictionary = session.citizen_generator.generate(seed_value, profession, _hero_config, {
		"talent": _talent_config,
		"class_names": _class_names,
		"force_talent_type": "craft",
		"force_class_id": "class_warrior"
	})
	return generation.get("resident", {}) if bool(generation.get("ok", false)) else {}

func _add_assigned_resident(session, seed_value: int, profession_id: String) -> Dictionary:
	var resident := _generate_resident(session, seed_value, profession_id)
	if resident.is_empty():
		return {}
	session.residents.append(resident)
	session.assign_resident(String(resident.get("id", "")), "")
	return resident

func _find_actor(actors: Array, actor_id: String, kind: String = "") -> Dictionary:
	for raw in actors:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var actor: Dictionary = raw
		if String(actor.get("id", "")) != actor_id:
			continue
		if not kind.is_empty() and String(actor.get("kind", "")) != kind:
			continue
		return actor
	return {}

func _schedule_by_actor(schedule: Dictionary) -> Dictionary:
	var result := {}
	for raw in (schedule.get("actors", []) as Array):
		if typeof(raw) == TYPE_DICTIONARY:
			var actor: Dictionary = raw
			result["%s|%s" % [String(actor.get("kind", "")), String(actor.get("id", ""))]] = actor
	return result

func _entry_by_id(entries: Array, actor_id: String) -> Dictionary:
	for raw in entries:
		if typeof(raw) == TYPE_DICTIONARY and String((raw as Dictionary).get("id", "")) == actor_id:
			return raw
	return {}

func _hub_object_position(session, hub_location_id: String) -> Vector2:
	var result: Dictionary = session.load_world_model("camp_foothold")
	var model: Dictionary = result.get("model", {})
	return ((model.get("hub_locations", {}) as Dictionary).get(hub_location_id, {}) as Dictionary).get("position", Vector2.ZERO)

func _test_actors_in_world() -> void:
	_write_legacy_save(SAVE_PATH)
	var spawned := await _spawn_game(Vector2i(1280, 720), SAVE_PATH)
	var game = spawned["game"]
	var session = game.session
	var view = game.view
	var ws = view.world_screen
	# Обыватели всех 6 профессий (назначены на свои точки).
	var residents := {}
	for pair in [[9101, "prof_cook", "cook"], [9102, "prof_storyteller", "storyteller"], [9103, "prof_merchant", "merchant"], [9104, "prof_blacksmith", "blacksmith"], [9105, "prof_herbalist", "herbalist"], [9106, "prof_carpenter", "carpenter"]]:
		var resident := _add_assigned_resident(session, int(pair[0]), String(pair[1]))
		_check(not resident.is_empty(), "setup: resident %s generated" % String(pair[2]))
		residents[String(pair[2])] = resident
	game.gold = 300
	game._refresh_ui()
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view.is_world_visible() and ws.is_open() and ws.current_world_id() == "camp_foothold", "actors: hub world opened")
	var scene = ws.world_scene
	scene.set_actor_animation_enabled(false)
	# Расписание дня (guild_time 0, чётный → day).
	var hub_view: Dictionary = session.get_hub_view()
	var schedule: Dictionary = hub_view.get("schedule", {})
	_check(String(schedule.get("phase", "")) == "day" and int(schedule.get("guild_time", -1)) == 0, "actors: day phase at guild_time 0 (%s/%d)" % [String(schedule.get("phase", "")), int(schedule.get("guild_time", -1))])
	var by_actor := _schedule_by_actor(schedule)
	var cook_sched: Dictionary = by_actor.get("citizen|%s" % String((residents["cook"] as Dictionary).get("id", "")), {})
	_check(String(cook_sched.get("location_id", "")) == "hub_kitchen" and String(cook_sched.get("activity", "")) == "works", "actors: cook works at hub_kitchen in day phase (%s/%s)" % [String(cook_sched.get("location_id", "")), String(cook_sched.get("activity", ""))])
	_check(String((by_actor.get("citizen|%s" % String((residents["blacksmith"] as Dictionary).get("id", "")), {}) as Dictionary).get("location_id", "")) == "hub_forge", "actors: blacksmith at hub_forge")
	_check(String((by_actor.get("citizen|%s" % String((residents["storyteller"] as Dictionary).get("id", "")), {}) as Dictionary).get("location_id", "")) == "hub_tavern", "actors: storyteller at hub_tavern")
	# Мир-пayload: все герои кроме ведущего + все обыватели; ведущий не дублируется.
	var world_payload: Dictionary = ws.hub_actors_payload
	var world_actors: Array = world_payload.get("actors", [])
	_check(_find_actor(world_actors, "h001", "hero").is_empty(), "actors: leading hero h001 excluded from world actors")
	_check(not _find_actor(world_actors, "h002", "hero").is_empty(), "actors: party hero h002 present in world actors")
	_check(not _find_actor(world_actors, String((residents["cook"] as Dictionary).get("id", "")), "citizen").is_empty(), "actors: cook present in world actors")
	_check(not _find_actor(world_actors, String((residents["cook"] as Dictionary).get("id", "")), "citizen").get("quote", "").is_empty(), "actors: cook has quote from profession content")
	_check(String(world_payload.get("phase", "")) == "day" and int(world_payload.get("guild_time", -1)) == 0, "actors: world payload carries phase/guild_time")
	# Текущая комната — площадь: видны только актёры точек этой комнаты (шатёр/доска/круг).
	var center_entries: Array = scene.actor_entries()
	for raw_entry in center_entries:
		var entry: Dictionary = raw_entry
		_check(["hub_barracks", "hub_mission_board", "hub_summon_circle"].has(String(entry.get("location_id", ""))), "actors: center actor location %s belongs to center room" % String(entry.get("location_id", "")))
		_check(String(entry.get("id", "")) != "h001", "actors: leader never appears as world actor entry")
	_check(_entry_by_id(center_entries, String((residents["cook"] as Dictionary).get("id", ""))).is_empty(), "actors: cook (kitchen, craft row) not shown on square")
	# В ремесленном ряду видны все 4 обывателя у своих зданий.
	_check(ws.service.restore_position("room_craft_row", Vector2(56, 200), "down"), "actors: teleport to craft row")
	ws.world_scene.apply_room(ws.service.current_room_model(), ws.service.position())
	await process_frame
	var craft_entries: Array = scene.actor_entries()
	var kitchen_pos: Vector2 = _hub_object_position(session, "hub_kitchen")
	var cook_entry: Dictionary = _entry_by_id(craft_entries, String((residents["cook"] as Dictionary).get("id", "")))
	_check(not cook_entry.is_empty(), "actors: cook visible in craft row (near kitchen)")
	_check((cook_entry.get("position", Vector2.ZERO) as Vector2).distance_to(kitchen_pos) <= 70.0, "actors: cook stands near kitchen (%s vs %s)" % [str(cook_entry.get("position", Vector2.ZERO)), str(kitchen_pos)])
	_check(not (cook_entry.get("position", Vector2.ZERO) as Vector2).is_equal_approx(kitchen_pos), "actors: cook stands near but not on the hub point")
	for key in ["blacksmith", "herbalist", "carpenter"]:
		_check(not _entry_by_id(craft_entries, String((residents[key] as Dictionary).get("id", ""))).is_empty(), "actors: %s visible in craft row" % key)
	# Детерминизм анимации/патрулирования: advance_actors(dt) детерминирован, NaN/<=0 игнорируются.
	var before_positions := {}
	for raw_entry in craft_entries:
		before_positions[String((raw_entry as Dictionary).get("id", ""))] = (raw_entry as Dictionary).get("position", Vector2.ZERO)
	scene.advance_actors(NAN)
	scene.advance_actors(-1.0)
	scene.advance_actors(0.0)
	var after_invalid := {}
	for raw_entry in scene.actor_entries():
		after_invalid[String((raw_entry as Dictionary).get("id", ""))] = (raw_entry as Dictionary).get("position", Vector2.ZERO)
	var unchanged := true
	for key in before_positions.keys():
		if (before_positions[key] as Vector2).distance_to(after_invalid.get(key, Vector2.ZERO)) > 0.0001:
			unchanged = false
	_check(unchanged, "actors: invalid delta ignored (positions unchanged)")
	scene.advance_actors(0.7)
	var moved_any := false
	var after_advance := {}
	for raw_entry in scene.actor_entries():
		var entry: Dictionary = raw_entry
		after_advance[String(entry.get("id", ""))] = entry.get("position", Vector2.ZERO)
		if (entry.get("position", Vector2.ZERO) as Vector2).distance_to(before_positions.get(String(entry.get("id", "")), Vector2.ZERO)) > 0.01:
			moved_any = true
		_check(bool(entry.get("patrol", false)) or (entry.get("position", Vector2.ZERO) as Vector2).distance_to(before_positions.get(String(entry.get("id", "")), Vector2.ZERO)) <= 0.0001, "actors: stationary actor stays put (%s)" % String(entry.get("id", "")))
	_check(moved_any, "actors: patrol moves actors deterministically")
	# Пересборка (та же комната/время) даёт те же позиции.
	scene.apply_room(ws.service.current_room_model(), ws.service.position())
	var rebuilt_entries: Array = scene.actor_entries()
	var deterministic := true
	for raw_entry in rebuilt_entries:
		var entry: Dictionary = raw_entry
		var expected: Vector2 = after_advance.get(String(entry.get("id", "")), Vector2.ZERO)
		if (entry.get("position", Vector2.ZERO) as Vector2).distance_to(expected) > 0.01:
			deterministic = false
	_check(deterministic, "actors: rebuild uses deterministic positions for current time")
	# Спрайты актёров: 24×32, nearest, idle/walk по 2 кадра; профессии различаются палитрой.
	var cook_node: Variant = null
	for raw_entry in scene._actor_entries:
		if String((raw_entry as Dictionary).get("id", "")) == String((residents["cook"] as Dictionary).get("id", "")):
			cook_node = (raw_entry as Dictionary).get("node", null)
			break
	_check(cook_node != null and is_instance_valid(cook_node), "actors: cook sprite node exists")
	if cook_node != null and is_instance_valid(cook_node):
		var sprite: AnimatedSprite2D = (cook_node as Node2D).get_node_or_null("Sprite") as AnimatedSprite2D
		_check(sprite != null and sprite.sprite_frames != null, "actors: cook AnimatedSprite2D with frames")
		if sprite != null and sprite.sprite_frames != null:
			_check(sprite.sprite_frames.has_animation("idle") and sprite.sprite_frames.get_frame_count("idle") == 2, "actors: cook idle 2 frames")
			_check(sprite.sprite_frames.has_animation("walk") and sprite.sprite_frames.get_frame_count("walk") == 2, "actors: cook walk 2 frames")
			var frame_tex: Texture2D = sprite.sprite_frames.get_frame_texture("idle", 0)
			_check(frame_tex != null and frame_tex.get_size() == Vector2(24, 32), "actors: cook frame 24x32 (%s)" % (str(frame_tex.get_size()) if frame_tex != null else "null"))
			_check(sprite.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "actors: cook nearest filter")
	var cook_image: Image = scene._citizen_actor_frame("cook", scene.CITIZEN_ACTOR_PALETTES["cook"], "N", false, 0).get_image()
	var smith_image: Image = scene._citizen_actor_frame("blacksmith", scene.CITIZEN_ACTOR_PALETTES["blacksmith"], "N", false, 0).get_image()
	_check(cook_image.get_data() != smith_image.get_data(), "actors: profession sprites differ (cook vs blacksmith)")
	# Пузыри/реплики: ручной показ, лимит 3, истечение TTL, события дня.
	scene.clear_actor_bubbles()
	_check(scene.active_actor_bubbles().is_empty(), "bubbles: cleared initially")
	var cook_id := String((residents["cook"] as Dictionary).get("id", ""))
	_check(scene.show_actor_bubble("citizen|" + cook_id), "bubbles: show bubble for cook")
	var bubbles: Array = scene.active_actor_bubbles()
	_check(bubbles.size() == 1, "bubbles: one active bubble")
	_check(String((bubbles[0] as Dictionary).get("header", "")).contains(String((residents["cook"] as Dictionary).get("name", ""))), "bubbles: header has cook name")
	_check(String((bubbles[0] as Dictionary).get("header", "")).contains("Повар") and String((bubbles[0] as Dictionary).get("header", "")).contains("настроение:"), "bubbles: header has profession and mood (%s)" % String((bubbles[0] as Dictionary).get("header", "")))
	_check(String((bubbles[0] as Dictionary).get("text", "")) == String(cook_sched.get("quote", "")), "bubbles: text is actor quote")
	_check(not scene.show_actor_bubble("citizen|unknown_actor"), "bubbles: unknown actor rejected")
	for raw_entry in scene.actor_entries():
		scene.show_actor_bubble(String((raw_entry as Dictionary).get("key", "")), "Реплика")
	_check(scene.active_actor_bubbles().size() <= 3, "bubbles: max 3 at once (%d)" % scene.active_actor_bubbles().size())
	scene.clear_actor_bubbles()
	var day_bubbles: int = scene.show_day_bubbles([{"kind": "work", "citizen_id": cook_id, "text": "Повар приготовил суп."}, {"kind": "hero", "hero_id": "h002", "text": "Герой вернулся."}])
	_check(day_bubbles >= 1 and not scene.active_actor_bubbles().is_empty(), "bubbles: day events shown over present actors (%d)" % day_bubbles)
	_check(String((scene.active_actor_bubbles()[0] as Dictionary).get("text", "")) == "Повар приготовил суп.", "bubbles: day event text kept")
	scene.advance_actors(4.6)
	_check(scene.active_actor_bubbles().is_empty(), "bubbles: expire after TTL (%d)" % scene.active_actor_bubbles().size())
	# Авто-реплика по таймеру.
	scene.advance_actors(6.0)
	_check(not scene.active_actor_bubbles().is_empty(), "bubbles: auto bubble appears over time")
	scene.clear_actor_bubbles()
	# Разговор с актёром: подойти к обывателю и нажать действие.
	var cook_now: Dictionary = _entry_by_id(scene.actor_entries(), cook_id)
	var cook_pos: Vector2 = cook_now.get("position", Vector2.ZERO)
	_check(ws.service.restore_position("room_craft_row", cook_pos, "down"), "talk: teleport to cook position %s" % str(cook_pos))
	ws.world_scene.apply_room(ws.service.current_room_model(), ws.service.position())
	_events.clear()
	session.event_bus.subscribe("world_actor_talked", func(payload: Dictionary) -> void: _events.append(payload.duplicate(true)))
	var talk_result: Dictionary = ws.request_action()
	await process_frame
	_check(bool(talk_result.get("ok", false)) and String(talk_result.get("kind", "")) == "actor_talk", "talk: request_action talks to actor (%s)" % str(talk_result.get("kind", "")))
	_check(ws.dialogue_panel.visible and ws.dialogue_text().contains(String((residents["cook"] as Dictionary).get("name", ""))), "talk: dialogue shows actor name (%s)" % ws.dialogue_text())
	_check(ws.dialogue_text().contains(String(cook_sched.get("quote", ""))), "talk: dialogue shows actor quote")
	_check(not view.is_hub_visible(), "talk: talking to actor does not open hub panel")
	_check(_events.size() == 1 and String((_events[0] as Dictionary).get("actor_id", "")) == cook_id, "talk: world_actor_talked event published")
	_check(not scene.active_actor_bubbles().is_empty(), "talk: actor bubble shown on talk")
	# Смена дня: «Прожить день в гильдии» → вечер, расписание/актёры мира обновляются.
	var day_before: int = int(session.guild_time)
	game._on_guild_day()
	await process_frame
	await process_frame
	_check(int(session.guild_time) == day_before + 1, "day: guild_time incremented (%d -> %d)" % [day_before, int(session.guild_time)])
	var evening_payload: Dictionary = ws.hub_actors_payload
	_check(int(evening_payload.get("guild_time", -1)) == int(session.guild_time) and String(evening_payload.get("phase", "")) == "evening", "day: world actors payload switched to evening (%s/%d)" % [String(evening_payload.get("phase", "")), int(evening_payload.get("guild_time", -1))])
	var evening_schedule: Dictionary = session.get_hub_view().get("schedule", {})
	_check(String(evening_schedule.get("phase", "")) == "evening", "day: session schedule evening")
	var evening_by_actor := _schedule_by_actor(evening_schedule)
	var payload_evening_actors: Array = evening_payload.get("actors", [])
	var matches_schedule := true
	for raw in payload_evening_actors:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var actor: Dictionary = raw
		var key := "%s|%s" % [String(actor.get("kind", "")), String(actor.get("id", ""))]
		var expected: Dictionary = evening_by_actor.get(key, {})
		if expected.is_empty() or String(expected.get("location_id", "")) != String(actor.get("location_id", "")) or String(expected.get("activity", "")) != String(actor.get("activity", "")):
			matches_schedule = false
	_check(matches_schedule, "day: world actors match evening schedule")
	_check(_find_actor(payload_evening_actors, "h001", "hero").is_empty(), "day: leader still excluded after day change")
	# В текущей комнате (ремесленный ряд) после вечера — актёры, чья вечерняя точка здесь.
	ws.world_scene.apply_room(ws.service.current_room_model(), ws.service.position())
	await process_frame
	var evening_room_entries: Array = scene.actor_entries()
	var expected_room_ids := {}
	for raw in payload_evening_actors:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var actor: Dictionary = raw
		var loc := String(actor.get("location_id", ""))
		if ["hub_kitchen", "hub_forge", "hub_workshop", "hub_infirmary"].has(loc):
			expected_room_ids[String(actor.get("id", ""))] = true
	var actual_ids := {}
	for raw_entry in evening_room_entries:
		actual_ids[String((raw_entry as Dictionary).get("id", ""))] = true
	_check(actual_ids.size() == expected_room_ids.size(), "day: craft row shows evening actors for its locations (%d vs %d)" % [actual_ids.size(), expected_room_ids.size()])
	for actor_id in expected_room_ids.keys():
		_check(actual_ids.has(actor_id), "day: evening actor %s visible in craft row" % String(actor_id))
	await _free_game(spawned)

func _test_solo_no_actors_fallback() -> void:
	# Новая игра (сольная фаза): в отряде только ведущий герой, граждан нет —
	# в мире нет актёров, но точки хаба работают (fallback без генерации героев).
	_cleanup()
	var spawned := await _spawn_game(Vector2i(1280, 720), SOLO_SAVE)
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	_check(game.session.heroes.size() == 1 and game.session.residents.is_empty(), "solo fallback: one leader, no residents")
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view.is_world_visible() and ws.is_open() and ws.current_world_id() == "camp_foothold", "solo fallback: camp hub opens")
	_check((ws.hub_actors_payload.get("actors", []) as Array).is_empty(), "solo fallback: no random actors generated (%d)" % (ws.hub_actors_payload.get("actors", []) as Array).size())
	_check(ws.world_scene.actor_entries().is_empty(), "solo fallback: world has no actor nodes")
	# Точка всё равно работает: таверна (доступна в сольной фазе) открывается.
	_check(ws.service.restore_position("room_tavern_market", Vector2(176, 184), "down"), "solo fallback: teleport to tavern")
	ws.world_scene.apply_room(ws.service.current_room_model(), ws.service.position())
	ws.request_action()
	await process_frame
	_check(view.is_hub_visible() and game.hub_selected_location == "hub_tavern", "solo fallback: tavern still opens panel without residents")
	game.input_adapter.send_command("close_hub")
	await process_frame
	await _free_game(spawned)
