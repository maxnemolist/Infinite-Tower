extends SceneTree

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")
const SAVE_DIR := "user://save_manager_tests"
const SAVE_PATH := "user://save_manager_tests/game_flow_save.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	if dir_error != OK and DirAccess.open(SAVE_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [SAVE_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	await process_frame
	await _test_full_flow()
	_cleanup()
	print("\nGameFlow tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.begins_with("game_flow_save.json"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_DIR + "/" + file_name))

func _load_saved() -> Dictionary:
	var manager = SaveManagerScript.new(SAVE_PATH)
	var loaded: Dictionary = manager.load_game()
	return loaded

func _all_heroes_full(heroes: Array) -> bool:
	for hero in heroes:
		if int(hero.get("hp", -1)) != int(hero.get("max_hp", -2)):
			return false
		if not bool(hero.get("alive", false)):
			return false
	return true

func _first_damaged_hero(heroes: Array) -> bool:
	for hero in heroes:
		if int(hero.get("hp", 0)) < int(hero.get("max_hp", 0)):
			return true
	return false

func _test_full_flow() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "flow: main scene loads")
	if scene == null:
		return

	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	root.add_child(game)
	_check(game.heroes.size() == 5, "flow: starting party has 5 heroes")
	_check(int(game.floor_number) == 1 and int(game.gold) == 100, "flow: starting floor and gold")
	_check(not game.battle_running, "flow: battle is not running initially")
	_check(not game.start_button.disabled, "flow: start enabled initially")
	_check(game.pause_button.disabled and game.focus_button.disabled and game.speed_button.disabled, "flow: battle controls disabled initially")
	_check(not game.guild_day_button.disabled, "flow: guild day enabled initially")
	_check(game.hero_container.get_child_count() == 5, "flow: hero cards rendered")
	_check(game.hero_container.get_child(0) is Button, "flow: hero cards are selectable buttons")
	_check(game.enemy_container.get_child_count() == 1, "flow: empty enemy placeholder rendered")
	_check((game.hero_container.get_child(0) as Button).modulate != Color(1, 1, 1), "flow: first hero highlighted initially")
	_check(game.selected_hero_id == "h001", "flow: first hero selected initially")
	_check(game.hero_detail_label.text.contains("Рейн"), "flow: first hero detail shown")
	_check(game.hero_detail_label.text.contains("Личные цели"), "flow: goals shown in detail")
	_check(game.hero_detail_label.text.contains("Настроение"), "flow: state shown in detail")
	_check(game.hero_detail_label.text.contains("Не отступить"), "flow: goal title shown in detail")
	_check(game.status_label.text.contains("Гильдия: день 0"), "flow: guild day in status")
	var formatted_goal: String = game._format_guild_event({
		"hero_id": "h001",
		"hero_name": "Рейн",
		"type": "rest",
		"label": "Отдых",
		"reason": "needs_rest",
		"explanation": "Нужен отдых.",
		"goals_progressed": [{"id": "goal_rein_vanguard", "progress": 100, "delta": 20, "completed": true}]
	})
	_check(formatted_goal.contains("Рейн: Отдых"), "flow: guild event formatted with hero and activity")
	_check(formatted_goal.contains("Нужен отдых."), "flow: guild event explanation formatted")
	_check(formatted_goal.contains("Не отступить в решающем бою") and formatted_goal.contains("выполнена"), "flow: completed goal formatted")
	var legacy_detail: String = game._format_hero_life({"id": "legacy", "name": "Без личности", "class": "Странник"})
	_check(legacy_detail.contains("Личность ещё не раскрыта."), "flow: legacy hero detail placeholder")
	var empty_hero_detail: String = game._format_hero_life({})
	_check(empty_hero_detail.contains("Герой —"), "flow: minimal hero detail safe")
	var untitled_detail: String = game._format_hero_life({"id": "x", "name": "Белый", "class": "Класс", "life": {"goals": [{"id": "", "progress": 5, "status": "failed"}]}})
	_check(untitled_detail.contains("Без названия") and untitled_detail.contains("провалена"), "flow: goal without title/status fallback formatted")
	var model_life: Dictionary = CharacterLifeModel.new().default_life()
	model_life["state"]["custom_meter"] = 42
	var full_detail: String = game._format_hero_life({"id": "x", "name": "Модель", "class": "Класс", "life": model_life})
	for expected_label in ["Смелость", "Верность", "Настроение", "Доверие командиру", "Мотивация"]:
		_check(full_detail.contains(expected_label), "flow: detail covers %s" % expected_label)
	_check(full_detail.contains("custom_meter 42"), "flow: detail shows unknown numeric life field")
	var partner_line: String = game._format_guild_event({"hero_id": "h002", "hero_name": "Лира", "type": "social", "label": "Общение", "explanation": "Ищет общения.", "partner_id": "h001"})
	_check(partner_line.contains("(в паре: Рейн)"), "flow: guild event partner formatted")
	var progress_line: String = game._format_guild_event({"hero_id": "h002", "hero_name": "Лира", "type": "explore", "label": "Разведка", "explanation": "Изучает тропы.", "goals_progressed": [{"id": "goal_lira_horizons", "progress": 20, "completed": false}]})
	_check(progress_line.contains("цель «Нанести на карту новые тропы Башни»: 20%"), "flow: in-progress goal formatted")
	var completed_only_line: String = game._format_guild_event({"hero_id": "h001", "hero_name": "Рейн", "type": "rest", "label": "Отдых", "goals_progressed": [{"id": "goal_rein_vanguard", "progress": 100, "completed": true}], "goals_completed": ["goal_rein_vanguard"]})
	_check(completed_only_line.count("выполнена") == 1, "flow: completed goal not duplicated from goals_completed")
	var minimal_event_line: String = game._format_guild_event({"hero_name": "", "label": "", "goals_progressed": null, "goals_completed": null, "partner_id": null})
	_check(minimal_event_line.begins_with("Герой: занятие"), "flow: minimal guild event safe")
	var failure_label: String = game._guild_failure_label("invalid_cycles")
	_check(failure_label == "недопустимое число дней" and game._guild_failure_label("unknown") == "unknown", "flow: guild failure labels formatted")

	(game.hero_container.get_child(1) as Button).pressed.emit()
	_check(game.selected_hero_id == "h002", "flow: second hero selected by card press")
	_check(game.hero_detail_label.text.contains("Лира"), "flow: selected hero detail updated")
	_check(game.hero_detail_label.text.contains("Нанести на карту"), "flow: selected hero goal shown")
	_check((game.hero_container.get_child(1) as Button).modulate != Color(1, 1, 1) and (game.hero_container.get_child(0) as Button).modulate == Color(1, 1, 1), "flow: selection highlight follows chosen hero")
	(game.hero_container.get_child(0) as Button).pressed.emit()
	_check(game.selected_hero_id == "h001" and (game.hero_container.get_child(0) as Button).modulate != Color(1, 1, 1), "flow: first hero selectable again")

	game.start_button.pressed.emit()
	_check(game.battle_running, "flow: battle started via input command")
	_check(game.start_button.disabled, "flow: start disabled during battle")
	_check(game.guild_day_button.disabled, "flow: guild day disabled during battle")
	_check(not game.pause_button.disabled and not game.focus_button.disabled and not game.speed_button.disabled, "flow: battle controls enabled")
	(game.hero_container.get_child(2) as Button).pressed.emit()
	_check(game.selected_hero_id == "h003" and game.hero_detail_label.text.contains("Элвин"), "flow: hero selectable during battle")
	_check(game.battle != null and game.battle.party.size() == 5, "flow: battle party has 5 heroes")

	game.focus_button.pressed.emit()
	_check(game.battle.focus_order, "flow: focus order issued via input command")
	_check(game.focus_button.disabled, "flow: focus button disabled while order active")
	_check(game.focus_button.text == "Приказ активен", "flow: focus indicator shown")
	_check(game.log_box.get_parsed_text().contains("Приказ"), "flow: focus order logged")
	var decision_line: String = game._format_battle_event({"type": "hero_attack", "actor": "Рейн", "target": "Враг", "damage": 5, "decision_reason": "finish_target"})
	_check(decision_line.contains("добивает цель"), "flow: decision reason formatted in log")

	game.battle.advance(0.9)
	_check(not game.battle.finished, "flow: battle continues after first round")
	_check(_all_heroes_full(game.heroes), "flow: persistent profile unchanged during battle")
	_check(_first_damaged_hero(game.battle.party), "flow: battle party takes damage")
	_check(game.hero_container.get_child_count() == 5, "flow: hero cards remain rendered after round")

	game._on_save()
	_check(FileAccess.file_exists(SAVE_PATH), "flow: mid-battle save file exists")
	var mid_save := _load_saved()
	_check(int(mid_save.get("floor", 0)) == 1 and int(mid_save.get("gold", 0)) == 100, "flow: mid-battle save keeps floor and gold")
	var mid_heroes: Array = mid_save.get("heroes", [])
	_check(mid_heroes.size() == 5 and _all_heroes_full(mid_heroes), "flow: mid-battle save contains persistent full-hp profile")

	var guard := 0
	while not game.battle.finished and guard < 200:
		game.battle.advance(0.9)
		guard += 1
	_check(game.battle.finished, "flow: battle finished")
	_check(not game.battle_running, "flow: battle_running reset after finish")
	_check(int(game.floor_number) == 2, "flow: floor advanced after victory")
	_check(int(game.gold) == 135, "flow: gold rewarded after victory")
	_check(_all_heroes_full(game.heroes), "flow: profile heroes restored after battle")
	_check(not game.start_button.disabled, "flow: start enabled after battle")
	_check(not game.guild_day_button.disabled, "flow: guild day enabled after battle")
	_check(game.pause_button.disabled and game.focus_button.disabled and game.speed_button.disabled, "flow: battle controls disabled after finish")
	_check(game.log_box.get_parsed_text().contains("Личные цели отряда"), "flow: battle goal progress logged")
	_check(game.enemy_container.get_child_count() == 1, "flow: board cleared after finish")
	_check(game.focus_button.text == "Тактический приказ", "flow: focus button text reset")
	_check(game.log_box.get_parsed_text().contains("Победа"), "flow: victory logged")

	var saved_after := _load_saved()
	_check(int(saved_after.get("floor", 0)) == 2 and int(saved_after.get("gold", 0)) == 135, "flow: post-battle save has progress")
	var saved_heroes: Array = saved_after.get("heroes", [])
	_check(saved_heroes.size() == 5 and _all_heroes_full(saved_heroes), "flow: post-battle save has restored heroes")

	game.queue_free()
	await process_frame

	var reloaded = scene.instantiate()
	reloaded.save_manager.save_path = SAVE_PATH
	root.add_child(reloaded)
	_check(int(reloaded.floor_number) == 2 and int(reloaded.gold) == 135, "flow: reload restores floor and gold")
	_check(reloaded.heroes.size() == 5 and _all_heroes_full(reloaded.heroes), "flow: reload restores heroes")
	_check(not reloaded.battle_running, "flow: reloaded game is idle")
	reloaded.guild_day_button.pressed.emit()
	_check(reloaded.session.guild_time == 1, "flow: guild day simulated via input command")
	_check(reloaded.status_label.text.contains("Гильдия: день 1"), "flow: guild day updated in status")
	var guild_log: String = reloaded.log_box.get_parsed_text()
	_check(guild_log.contains("День гильдии 1"), "flow: guild day logged")
	_check(guild_log.contains("Лира:"), "flow: guild event logged with hero")
	_check(guild_log.contains("Нанести на карту новые тропы Башни"), "flow: guild goal progress logged")
	_check(guild_log.contains("Личные цели отряда"), "flow: guild goal summary logged")
	_check(int(reloaded.session.heroes[1]["life"]["goals"][0]["progress"]) == 20, "flow: guild day progressed selected hero goal")
	(reloaded.hero_container.get_child(1) as Button).pressed.emit()
	_check(reloaded.hero_detail_label.text.contains("20%"), "flow: hero detail reflects goal progress after guild day")
	var guild_saved := _load_saved()
	var guild_saved_heroes: Array = guild_saved.get("heroes", [])
	_check(guild_saved_heroes.size() == 5 and int((guild_saved_heroes[1]["life"]["goals"] as Array)[0]["progress"]) == 20, "flow: guild day autosaved goal progress")
	_check(int(guild_saved.get("guild_time", -1)) == 1, "flow: guild day autosaved guild time")
	reloaded.floor_number = 3
	reloaded.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var lifecycle_save := _load_saved()
	_check(int(lifecycle_save.get("floor", 0)) == 3 and int(lifecycle_save.get("gold", 0)) == 135, "flow: autosave on application pause")
	_check(int(lifecycle_save.get("guild_time", -1)) == 1, "flow: autosave keeps guild time")
	reloaded.queue_free()
	await process_frame
	var reloaded_after = scene.instantiate()
	reloaded_after.save_manager.save_path = SAVE_PATH
	root.add_child(reloaded_after)
	_check(int(reloaded_after.floor_number) == 3 and reloaded_after.session.guild_time == 1, "flow: reload restores floor and guild day")
	_check(reloaded_after.status_label.text.contains("Гильдия: день 1"), "flow: reloaded status shows persisted guild day")
	reloaded_after.queue_free()
	await process_frame
