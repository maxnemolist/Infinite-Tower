extends SceneTree
## Этап N3a: туториальный этаж и новый старт.
## Проверяет: контент content/floors/tutorial_floor (валидатор/модель/сцена);
## GameSession (гейты обучения, complete_tutorial → 150 Печатей, разблокировка
## «Призыва» и этажа 1, сохранение/загрузка); E2E через main.tscn: новая игра →
## туториальный этаж (observer, ИИ сам проходит) → завершение → хаб + Печати →
## карта/Призыв открыты → экран Призыва (обмен золота, призыв ×1, результат) →
## Гильдия (жители/обучение профессии) → Герой (искры/вложение); отказ отзыва
## до цели; гейт этажа 1 до обучения; старый сейв не блокируется; compact 800×450.

const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const AuthoredHeroAdapter = preload("res://scripts/infrastructure/content/authored_hero_adapter.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const CreatureContentAdapter = preload("res://scripts/infrastructure/content/creature_content_adapter.gd")
const CitizenContentAdapter = preload("res://scripts/infrastructure/content/citizen_content_adapter.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")

const TEST_DIR := "user://tutorial_floor_tests"
const SAVE_E2E := "user://tutorial_floor_tests/e2e.json"
const SAVE_GUARD := "user://tutorial_floor_tests/guard.json"
const SAVE_LEGACY := "user://tutorial_floor_tests/legacy.json"
const SAVE_COMPACT := "user://tutorial_floor_tests/compact.json"
const NEW_GAME_SEED := 424242
const MAX_TUTORIAL_STEPS := 6000

var _passed := 0
var _failed := 0
var _adapters: Array = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	_test_content_and_model()
	_test_session_gates_and_completion()
	await _test_e2e_new_game_tutorial_and_summon()
	await _test_compact_hub_after_tutorial()
	_cleanup()
	await _test_gate_and_withdraw_before_tutorial()
	_cleanup()
	await _test_existing_save_not_blocked()
	_cleanup()
	print("\nTutorial floor tests: %d passed, %d failed" % [_passed, _failed])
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

func _new_session(path: String = ""):
	var GameSessionScript = load("res://scripts/application/game_session.gd")
	if path.is_empty():
		path = "user://tutorial_floor_tests/new_game.json"
	var session = GameSessionScript.new(path)
	session.new_game_seed = NEW_GAME_SEED
	session.load_or_create()
	return session

func _spawn_game(save_path: String, viewport_size: Vector2i = Vector2i(1280, 720), legacy_upgrade: bool = false) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = save_path
	game.upgrade_legacy_save_on_start = legacy_upgrade
	game.session.new_game_seed = NEW_GAME_SEED
	viewport.add_child(game)
	await process_frame
	await process_frame
	return {"viewport": viewport, "game": game}

func _free_game(spawned: Dictionary) -> void:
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

# --- 1) Контент и модель туториального этажа --------------------------------------------

func _test_content_and_model() -> void:
	_adapters.clear()
	var registry = ContentRegistry.new()
	var authored_adapter = AuthoredHeroAdapter.new()
	authored_adapter.register(registry)
	var floor_adapter = FloorContentAdapter.new()
	floor_adapter.register(registry)
	var creature_adapter = CreatureContentAdapter.new()
	creature_adapter.register(registry)
	var citizen_adapter = CitizenContentAdapter.new()
	citizen_adapter.register(registry)
	_adapters = [authored_adapter, floor_adapter, creature_adapter, citizen_adapter]
	_check(registry.load_manifest(), "content: manifest loads")
	var errors: Array = registry.validate_all()
	_check(errors.is_empty(), "content: validate_all clean with tutorial floor (%d errors)" % errors.size())
	_check(registry.has("floors", "tutorial_floor"), "content: tutorial_floor listed in floors index")
	var floor_entity: Dictionary = registry.get_entity("floors", "tutorial_floor")
	_check(String(floor_entity.get("kind", "")) == "tower_floor" and String(floor_entity.get("type", "")) == "tower_floor", "content: tutorial_floor kind/type tower_floor")
	_check((floor_entity.get("rooms", []) as Array).size() == 1, "content: tutorial floor has 1 room")
	_check((floor_entity.get("objects", []) as Array).size() == 2, "content: tutorial floor has 2 clue/target objects")
	_check((floor_entity.get("encounters", []) as Array).is_empty(), "content: tutorial floor has no forced battles (observer completes autonomously)")
	_check((floor_entity.get("rewards", []) as Array).is_empty(), "content: tutorial floor rewards granted by complete_tutorial, not floor reward list")
	_check(ResourceLoader.exists("res://scenes/world/tutorial_floor.tscn"), "content: tutorial floor scene exists")
	# Модель этажа через сессию.
	var session = _new_session()
	var model_result: Dictionary = session.load_world_model("tutorial_floor")
	_check(bool(model_result.get("ok", false)), "model: tutorial_floor loads through GameSession (%s)" % str(model_result.get("errors", [])))
	var model: Dictionary = model_result.get("model", {})
	_check(String(model.get("floor_id", "")) == "tutorial_floor" and String(model.get("name", "")).contains("Учебн"), "model: name/floor id (%s)" % String(model.get("name", "")))
	var rooms: Dictionary = model.get("rooms", {})
	_check(rooms.has("room_training_yard"), "model: training yard room present")
	var room: Dictionary = rooms.get("room_training_yard", {})
	_check((room.get("objects", []) as Array).size() == 2, "model: room places two objects")
	_check((room.get("spawns", {}) as Dictionary).has("spawn_entry"), "model: spawn_entry present")
	_check((room.get("exits", []) as Array).size() == 1, "model: exit to camp present")
	var objects: Dictionary = model.get("objects", {})
	var dummy: Dictionary = objects.get("object_tutorial_dummy", {})
	_check(not dummy.is_empty() and JSON.stringify(dummy.get("interaction", {})).contains("tutorial_dummy_done"), "model: training target grants tutorial_dummy_done")
	var guide: Dictionary = objects.get("object_tutorial_guide", {})
	_check(not guide.is_empty() and JSON.stringify(guide.get("interaction", {})).contains("tutorial_read_guide"), "model: guide note grants tutorial_read_guide")
	# Стартовый пул героя остаётся поддержан (magnus) — новый старт берёт его.
	var starter_ids: Array[String] = session.get_authored_starter_pool_ids()
	_check(starter_ids.has("magnus"), "model: authored starter pool includes magnus")
	# Прямой путь в tutorial_floor как сцены мира: WorldScreen открывается (проверяется в E2E).

# --- 2) Гейты и завершение обучения в GameSession ---------------------------------------

func _test_session_gates_and_completion() -> void:
	var path := "user://tutorial_floor_tests/session.json"
	var session = _new_session(path)
	_check(session.tutorial_done == false and session.is_tutorial_pending(), "session: new game tutorial pending")
	_check(session.is_solo_phase() and session.is_guild_locked(), "session: new game starts solo-locked")
	var view: Dictionary = session.get_tutorial_view()
	_check(bool(view.get("pending", false)) and int(view.get("reward_seals", 0)) == 150 and String(view.get("floor_id", "")) == "tutorial_floor", "session: tutorial view pending/150/tutorial_floor")
	_check((view.get("hints", []) as Array).size() >= 2, "session: tutorial hints present")
	_check(bool((view.get("gates", {}) as Dictionary).get("summons_locked", false)), "session: summons gate locked")
	_check(not bool(session.get_floor_access("floor_001").get("allowed", true)) and String(session.get_floor_access("floor_001").get("reason", "")) == "tutorial_required", "session: floor_001 gated before tutorial")
	_check(session.get_unified_summon_view().get("tutorial_required", false) == true, "session: unified summon view tutorial_required")
	_check(not bool(session.get_unified_summon_view().get("can_pull", true)), "session: cannot pull before tutorial")
	session.zov_seals = 500
	var blocked: Dictionary = session.summon_unified(false, 1)
	_check(String(blocked.get("reason", "")) == "tutorial_required" and session.zov_seals == 500, "session: unified summon rejected before tutorial without charge")
	session.zov_seals = 0
	# Завершение обучения.
	var completed: Dictionary = session.complete_tutorial()
	_check(bool(completed.get("ok", false)) and int(completed.get("reward_seals", 0)) == 150, "session: complete_tutorial ok +150 seals")
	_check(session.tutorial_done and session.zov_seals == 150 and not session.is_solo_phase() and not session.is_guild_locked(), "session: tutorial opens guild hub and grants 150 seals")
	_check(bool(session.get_floor_access("floor_001").get("allowed", false)), "session: floor_001 unlocked")
	var summon_view: Dictionary = session.get_unified_summon_view()
	_check(not bool(summon_view.get("tutorial_required", true)) and bool(summon_view.get("can_pull_single", false)) and not bool(summon_view.get("can_pull_multi", true)), "session: summon view: single affordable (150), multi not (900)")
	var pulled: Dictionary = session.summon_unified(false, 12345)
	_check(bool(pulled.get("ok", false)) and session.zov_seals == 50, "session: first summon spends 100 of 150 tutorial seals (%s)" % String(pulled.get("reason", "")))
	# Сохранение/загрузка.
	_check(session.save_progress(), "session: save ok")
	var reloaded = _new_session(path)
	reloaded.solo_start = false
	_check(reloaded.tutorial_done == true and reloaded.zov_seals == 50, "session: tutorial_done/seals survive reload")
	_check(bool(reloaded.get_floor_access("floor_001").get("allowed", false)), "session: floor access stays open after reload")
	# Повторное complete_tutorial после загрузки не даёт награду дважды.
	var again: Dictionary = reloaded.complete_tutorial()
	_check(String(again.get("reason", "")) == "already_done" and reloaded.zov_seals == 50, "session: completed tutorial not rewarded twice after reload")
	# Старый v2-сейв: туториал считается пройденным (не блокирует).
	var legacy_path := "user://tutorial_floor_tests/legacy_session.json"
	var manager = SaveManagerScript.new(legacy_path)
	var party: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	_check(manager.save_game({"heroes": party, "reserve": [], "floor": 2, "gold": 120, "guild_time": 1, "starter_seed": 0, "solo_start": false}), "legacy: v2 save written")
	var legacy = _new_session(legacy_path)
	_check(legacy.tutorial_done == true and bool(legacy.get_floor_access("floor_001").get("allowed", false)), "legacy: old save counts as tutorial passed and is not blocked")
	_check(not bool(legacy.get_unified_summon_view().get("tutorial_required", false)), "legacy: unified summon not tutorial-gated for old save")

# --- 3) E2E: новая игра → туториал (observer) → хаб + Печати → Призыв/Гильдия/Герой -----

func _run_tutorial_observer(ws, max_steps: int = MAX_TUTORIAL_STEPS) -> Dictionary:
	var steps := 0
	while steps < max_steps:
		if not ws.is_open() or ws.current_world_id() != "tutorial_floor":
			break
		if ws.dialogue_active():
			ws.close_dialogue()
			continue
		if ws.director == null or ws.director.current_status() != "active":
			break
		steps += 1
		ws._observer_step()
	return {"steps": steps, "status": ws.director.current_status() if ws.director != null else "", "reason": ws.director.status_reason() if ws.director != null else ""}

func _find_collection_node(root_node: Node, node_name: String) -> Node:
	if root_node.name == node_name:
		return root_node
	for child in root_node.get_children():
		var found := _find_collection_node(child, node_name)
		if found != null:
			return found
	return null

func _collect_texts(root_node: Node, out: Array) -> void:
	if root_node is Label:
		out.append((root_node as Label).text)
	elif root_node is Button:
		out.append((root_node as Button).text)
	for child in root_node.get_children():
		_collect_texts(child, out)

func _test_e2e_new_game_tutorial_and_summon() -> void:
	var spawned: Dictionary = await _spawn_game(SAVE_E2E)
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var shell = view.hub_shell
	var session = game.session
	_check(session.tutorial_done == false, "e2e: fresh save starts with tutorial pending")
	_check(ws.is_open() and ws.current_world_id() == "tutorial_floor", "e2e: new game opens tutorial_floor (%s)" % ws.current_world_id())
	_check(ws.is_observer_mode() and ws.director != null and ws.director.current_status() == "active", "e2e: tutorial runs autonomously in observer mode")
	_check(not shell.is_shell_visible() and not game._should_show_hub_shell(), "e2e: hub shell hidden during tutorial")
	_check(not ws.touch_controls.visible, "e2e: manual joystick hidden in tutorial")
	_check(session.is_solo_phase(), "e2e: new game starts in solo phase")
	_check(not bool(session.get_floor_access("floor_001").get("allowed", true)), "e2e: floor 1 locked during tutorial")
	var run: Dictionary = _run_tutorial_observer(ws)
	_check(String(run.get("status", "")) == "completed" and String(run.get("reason", "")) == "floor_explored", "e2e: observer AI completes tutorial floor (%s/%s in %d steps)" % [String(run.get("status", "")), String(run.get("reason", "")), int(run.get("steps", 0))])
	# Завершение обрабатывается отложенно (вне тика экспедиции) → возврат в хаб.
	for i in range(6):
		await process_frame
	_check(session.tutorial_done == true, "e2e: tutorial_done set after completion")
	_check(session.zov_seals == 150, "e2e: tutorial reward 150 seals granted (%d)" % session.zov_seals)
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "e2e: returned to camp hub (%s)" % ws.current_world_id())
	_check(shell.is_shell_visible() and shell.is_visible_in_tree(), "e2e: hub shell visible after tutorial")
	_check(shell._echoes_label.text.contains("150"), "e2e: top bar shows 150 seals (%s)" % shell._echoes_label.text)
	_check(not session.is_solo_phase() and not session.is_guild_locked(), "e2e: hub/guild unlocked after tutorial")
	_check(bool(session.get_floor_access("floor_001").get("allowed", false)), "e2e: floor 1 unlocked after tutorial")
	_check(FileAccess.file_exists(SAVE_E2E), "e2e: autosave written after tutorial travel")
	var saved_text := FileAccess.get_file_as_string(SAVE_E2E)
	_check(saved_text.contains("\"tutorial_done\": true"), "e2e: save stores tutorial_done true")
	# Карта «Приключение»: узел «Обучение» и открытый этаж 1.
	shell.nav_buttons["adventure"].pressed.emit()
	await process_frame
	_check(shell.current_screen() == "adventure", "e2e: adventure screen opens")
	_check(shell.adventure_launch_buttons.has("tutorial_floor"), "e2e: tutorial node present on adventure map")
	_check(shell.adventure_launch_buttons.has("floor_001") and not (shell.adventure_launch_buttons["floor_001"] as Button).disabled, "e2e: floor_001 launch enabled after tutorial")
	_check((shell.adventure_launch_buttons["floor_001"] as Button).text == "Отправить отряд", "e2e: floor_001 launch label (%s)" % (shell.adventure_launch_buttons["floor_001"] as Button).text)
	_check((shell.adventure_launch_buttons["tutorial_floor"] as Button).text.contains("Повторить"), "e2e: tutorial node repeat label (%s)" % (shell.adventure_launch_buttons["tutorial_floor"] as Button).text)
	shell.back_requested.emit()
	await process_frame
	# Экран «Призыв»: валюта, ×1/×10, обмен золота, шансы, результат.
	shell.nav_buttons["summons"].pressed.emit()
	await process_frame
	_check(shell.current_screen() == "summons", "e2e: summons screen opens")
	_check(shell.summons_buttons.has("pull_single") and shell.summons_buttons.has("pull_multi") and shell.summons_buttons.has("exchange_gold"), "e2e: summons buttons present")
	_check(not (shell.summons_buttons["pull_single"] as Button).disabled, "e2e: pull x1 enabled with 150 seals")
	_check((shell.summons_buttons["pull_multi"] as Button).disabled, "e2e: pull x10 disabled with 150 seals (<900)")
	_check(not (shell.summons_buttons["exchange_gold"] as Button).disabled, "e2e: gold exchange enabled with 100 gold")
	var texts: Array = []
	_collect_texts(shell._screen_content, texts)
	var joined := "\n".join(texts)
	_check(joined.contains("Категории:") and joined.contains("Бойцы") and joined.contains("Рабочие профессий") and joined.contains("Без профессии"), "e2e: odds categories shown")
	_check(joined.contains("Редкости:") and joined.contains("SSR"), "e2e: odds rarities shown")
	_check(joined.contains("Pity") and joined.contains("искры"), "e2e: pity/sparks notes shown")
	# Обмен золота через кнопку UI.
	(shell.summons_buttons["exchange_gold"] as Button).pressed.emit()
	await process_frame
	_check(session.zov_seals == 160 and session.gold == 0, "e2e: exchange via UI: 150+10 seals, gold 100->0 (%d/%d)" % [session.zov_seals, session.gold])
	_check(game._summons_message.contains("Обмен"), "e2e: exchange message shown (%s)" % game._summons_message)
	_check(shell._echoes_label.text.contains("160"), "e2e: top bar updates to 160 seals (%s)" % shell._echoes_label.text)
	# Призыв ×1 через кнопку UI.
	(shell.summons_buttons["pull_single"] as Button).pressed.emit()
	await process_frame
	var last_result: Dictionary = session.last_unified_summon_result
	_check(bool(last_result.get("ok", false)) and session.zov_seals == 60, "e2e: pull x1 via UI spends 100 seals (seals=%d)" % session.zov_seals)
	_check(session.unified_summon_history.size() == 1, "e2e: history recorded 1 pull")
	var card_node := _find_collection_node(shell._screen_content, "SummonsResultCard_0")
	_check(card_node != null, "e2e: result card rendered")
	var card_texts: Array = []
	if card_node != null:
		_collect_texts(card_node, card_texts)
	_check(not card_texts.is_empty() and (String(card_texts[0]).contains("НОВЫЙ") or String(card_texts[0]).contains("ДУБЛИКАТ")), "e2e: result card shows new/duplicate (%s)" % str(card_texts))
	_check(game._summons_message.contains("Призыв"), "e2e: summon message shown (%s)" % game._summons_message)
	# Добираем авторского не-бойца для обучения в Гильдии (дополняем Печати в тесте).
	session.zov_seals = 50000
	var resident_entry: Dictionary = {}
	var resident_seed := 0
	for seed_value in range(1, 400):
		var pool: Dictionary = session._build_unified_summon_pool()
		var cfg: Dictionary = session._zov_summon_config()
		var roll: Dictionary = session.unified_summon_service.roll_batch(cfg, pool, session.zov_summon_state, 1, seed_value)
		if not bool(roll.get("ok", false)):
			continue
		var roll_entry: Dictionary = roll["results"][0]
		if String(roll_entry.get("category", "")) == "unprofessed":
			var candidate_id := "civ_" + String(roll_entry.get("character_id", ""))
			if session.get_resident(candidate_id).is_empty():
				resident_seed = seed_value
				break
	_check(resident_seed > 0, "e2e: seed for authored unprofessed resident found")
	if resident_seed > 0:
		var pulled_resident: Dictionary = session.summon_unified(false, resident_seed)
		_check(bool(pulled_resident.get("ok", false)), "e2e: unprofessed resident summoned (%s)" % String(pulled_resident.get("reason", "")))
		resident_entry = (pulled_resident.get("results", []) as Array)[0]
	_check(not resident_entry.is_empty(), "e2e: unprofessed resident obtained")
	# Гильдия: жители и обучение профессии через кнопку UI.
	shell.back_requested.emit()
	await process_frame
	shell.nav_buttons["guild"].pressed.emit()
	await process_frame
	_check(shell.current_screen() == "guild", "e2e: guild screen opens")
	var resident_id := String(resident_entry.get("resident_id", ""))
	var resident_card := _find_collection_node(shell._screen_content, "GuildResident_%s" % resident_id)
	_check(resident_card != null, "e2e: guild residents list shows authored resident card")
	var train_button: Button = null
	for raw_key in shell.guild_resident_buttons.keys():
		var key := String(raw_key)
		if key.begins_with("train_profession|%s|" % resident_id):
			train_button = shell.guild_resident_buttons[raw_key]
			break
	_check(train_button != null, "e2e: guild offers profession training button for unprofessed resident")
	if train_button != null:
		var button_text := train_button.text
		train_button.pressed.emit()
		await process_frame
		_check(not String(session.get_resident(resident_id).get("profession_id", "")).is_empty(), "e2e: profession training via UI applied")
		_check(game._guild_message.contains("обучен"), "e2e: guild training message (%s)" % game._guild_message)
		_check(button_text.contains("Обучить"), "e2e: training button caption (%s)" % button_text)
		_check(shell.guild_resident_buttons.has("assign|%s" % resident_id), "e2e: trained worker has assign button")
	# Экран «Герой»: искры и вложение для бойца ростера (Магнус).
	session.character_sparks["magnus"] = 10
	game._on_hub_shell_hero_selected("magnus")
	shell.back_requested.emit()
	await process_frame
	shell.nav_buttons["hero"].pressed.emit()
	await process_frame
	_check(shell.current_screen() == "hero", "e2e: hero screen opens")
	_check(shell.hero_sparks_label != null and shell.hero_sparks_label.text.contains("10"), "e2e: hero sparks label shows 10 (%s)" % (shell.hero_sparks_label.text if shell.hero_sparks_label != null else "null"))
	_check(shell.hero_spark_button != null and not shell.hero_spark_button.disabled, "e2e: invest sparks button enabled")
	if shell.hero_spark_button != null:
		var xp_before := int(session.heroes[0].get("xp", 0))
		shell.hero_spark_button.pressed.emit()
		await process_frame
		_check(session.get_character_spark_count("magnus") == 5, "e2e: sparks 10 -> 5 after invest via UI")
		_check(int(session.heroes[0].get("xp", 0)) == xp_before + 60, "e2e: hero xp +60 after invest via UI")
		_check(game._hub_shell_message.contains("Вложено") == false and game._hub_shell_message.contains("вложено"), "e2e: invest message shown (%s)" % game._hub_shell_message)
	# Сохранение после действий UI для следующих проверок (compact/перезагрузка).
	game._save_after_hub_action()
	_check(FileAccess.file_exists(SAVE_E2E), "e2e: save exists after hub actions")
	await _free_game(spawned)

# --- 4) Гейт этажа 1 и отказ отзыва до цели ---------------------------------------------

func _test_gate_and_withdraw_before_tutorial() -> void:
	var spawned: Dictionary = await _spawn_game(SAVE_GUARD)
	var game = spawned["game"]
	var ws = game.view.world_screen
	var session = game.session
	_check(ws.is_open() and ws.current_world_id() == "tutorial_floor" and session.tutorial_done == false, "gate: fresh start in tutorial")
	# Аудит M1: обход гейта через прямой переход/Хаб во время обучения отклоняется.
	game._on_world_travel_requested("floors/floor_001", "")
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "tutorial_floor", "gate: direct travel to floor_001 refused during tutorial (%s)" % ws.current_world_id())
	game._close_world()
	await process_frame
	await process_frame
	_check(not view_is_world_open(game), "gate: legacy menu accessible via Esc path (world closed)")
	game._open_spatial_hub()
	await process_frame
	await process_frame
	_check(game.view.world_screen.is_open() and game.view.world_screen.current_world_id() == "tutorial_floor", "gate: hub/H during tutorial returns to tutorial floor, not camp (%s)" % game.view.world_screen.current_world_id())
	ws = game.view.world_screen
	# Попытка запустить этаж 1 до обучения отклоняется с понятным сообщением.
	game._launch_adventure_floor("floor_001")
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "tutorial_floor", "gate: floor_001 launch refused before tutorial (stays %s)" % ws.current_world_id())
	_check(game._adventure_message.contains("обучен"), "gate: refusal message explains tutorial (%s)" % game._adventure_message)
	# Призыв недоступен до обучения (view/API).
	_check(bool(session.get_unified_summon_view().get("tutorial_required", false)), "gate: summons still tutorial-required")
	# Отзыв до осмотра цели: остаёмся на туториальном этаже, обучение не засчитано,
	# и наблюдатель НЕ заморожен (аудит H1: директор снова active).
	if ws.dialogue_active():
		ws.close_dialogue()
	ws.withdraw_expedition()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "tutorial_floor", "gate: withdraw before goal does not leave tutorial (%s)" % ws.current_world_id())
	_check(session.tutorial_done == false and session.zov_seals == 0, "gate: no reward on premature withdraw")
	_check(ws.director != null and ws.director.current_status() == "active", "gate: refused withdraw keeps director active (%s)" % (ws.director.current_status() if ws.director != null else "null"))
	# Меню/пауза доступны: в мире работают пробел/скорость/приоритет.
	_check(ws.toggle_observer_pause() == true and ws.is_observer_paused(), "gate: pause available in tutorial")
	ws.toggle_observer_pause()
	_check(ws.is_observer_mode(), "gate: observer mode remains")
	# После отказа отзыва туториал всё ещё можно завершить автономно.
	var run: Dictionary = _run_tutorial_observer(ws)
	_check(String(run.get("status", "")) == "completed", "gate: tutorial completes after refused withdraw (%s/%s)" % [String(run.get("status", "")), String(run.get("reason", ""))])
	for i in range(6):
		await process_frame
	_check(session.tutorial_done == true and session.zov_seals == 150, "gate: tutorial rewarded after resume (%d seals)" % session.zov_seals)
	_check(game.view.world_screen.current_world_id() == "camp_foothold", "gate: hub opens after resumed tutorial (%s)" % game.view.world_screen.current_world_id())
	await _free_game(spawned)

func view_is_world_open(game) -> bool:
	return game.view.is_world_visible() and game.view.world_screen != null and game.view.world_screen.is_open()

# --- 5) Старый сейв не блокируется -------------------------------------------------------

func _test_existing_save_not_blocked() -> void:
	var manager = SaveManagerScript.new(SAVE_LEGACY)
	var party: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	_check(manager.save_game({"heroes": party, "reserve": [], "floor": 3, "gold": 180, "guild_time": 2, "starter_seed": 0, "solo_start": false}), "legacy: v2 save written")
	var spawned: Dictionary = await _spawn_game(SAVE_LEGACY)
	var game = spawned["game"]
	var ws = game.view.world_screen
	var shell = game.view.hub_shell
	var session = game.session
	_check(session.tutorial_done == true, "legacy: loaded old save counts as tutorial passed")
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "legacy: opens camp hub, not tutorial (%s)" % ws.current_world_id())
	_check(shell.is_shell_visible(), "legacy: hub shell visible")
	_check(session.zov_seals == 0 and session.character_sparks.is_empty(), "legacy: zov defaults applied")
	_check(shell.nav_buttons.has("summons") and shell.nav_buttons.has("hero"), "legacy: nav intact")
	shell.nav_buttons["adventure"].pressed.emit()
	await process_frame
	_check(shell.adventure_launch_buttons.has("floor_001") and not (shell.adventure_launch_buttons["floor_001"] as Button).disabled, "legacy: floor_001 available without tutorial")
	_check(shell.adventure_launch_buttons.has("tutorial_floor"), "legacy: tutorial node still available (repeat)")
	shell.back_requested.emit()
	await process_frame
	shell.nav_buttons["summons"].pressed.emit()
	await process_frame
	_check(shell.current_screen() == "summons" and not bool(game.session.get_unified_summon_view().get("tutorial_required", false)), "legacy: summons screen not tutorial-blocked")
	_check(shell._summons_label != null and not shell._summons_label.text.contains("после обучения"), "legacy: summons screen shows common pool text, not tutorial lock (%s)" % (shell._summons_label.text if shell._summons_label != null else "null"))
	await _free_game(spawned)

# --- 6) Compact 800×450 после обучения ---------------------------------------------------

func _test_compact_hub_after_tutorial() -> void:
	# Сейв из E2E (tutorial_done = true, хаб): перезапуск в compact 800×450.
	_check(FileAccess.file_exists(SAVE_E2E), "compact: e2e save exists")
	if not FileAccess.file_exists(SAVE_E2E):
		return
	var spawned: Dictionary = await _spawn_game(SAVE_E2E, Vector2i(800, 450))
	var game = spawned["game"]
	var ws = game.view.world_screen
	var shell = game.view.hub_shell
	var session = game.session
	_check(session.tutorial_done == true, "compact: saved tutorial_done loaded true")
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "compact: reopened camp hub, not tutorial (%s)" % ws.current_world_id())
	_check(shell.chrome_mode == "compact", "compact: compact layout mode (%s)" % shell.chrome_mode)
	_check(shell.is_shell_visible(), "compact: shell visible")
	_check(shell._echoes_label.text.contains("Печати Зова:") and not shell._echoes_label.text.contains("скоро"), "compact: top bar shows real seals (%s)" % shell._echoes_label.text)
	shell.nav_buttons["summons"].pressed.emit()
	await process_frame
	await process_frame
	_check(shell.current_screen() == "summons", "compact: summons screen opens")
	_check(shell.summons_buttons.has("pull_single") and shell.summons_buttons.has("pull_multi") and shell.summons_buttons.has("exchange_gold"), "compact: summons buttons present")
	for raw_key in shell.summons_buttons.keys():
		var button: Button = shell.summons_buttons[raw_key]
		_check(button.custom_minimum_size.y >= 48.0 and button.focus_mode == Control.FOCUS_NONE, "compact: summons button %s touch-friendly >=48" % String(raw_key))
	shell.back_requested.emit()
	await process_frame
	shell.nav_buttons["guild"].pressed.emit()
	await process_frame
	await process_frame
	_check(shell.current_screen() == "guild", "compact: guild screen opens")
	shell.back_requested.emit()
	await process_frame
	shell.nav_buttons["hero"].pressed.emit()
	await process_frame
	await process_frame
	_check(shell.current_screen() == "hero", "compact: hero screen opens")
	await _free_game(spawned)
