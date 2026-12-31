extends SceneTree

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
	_check(game.hero_container.get_child_count() == 5, "flow: hero cards rendered")
	_check(game.enemy_container.get_child_count() == 1, "flow: empty enemy placeholder rendered")

	game.start_button.pressed.emit()
	_check(game.battle_running, "flow: battle started via input command")
	_check(game.start_button.disabled, "flow: start disabled during battle")
	_check(not game.pause_button.disabled and not game.focus_button.disabled and not game.speed_button.disabled, "flow: battle controls enabled")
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
	_check(game.pause_button.disabled and game.focus_button.disabled and game.speed_button.disabled, "flow: battle controls disabled after finish")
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
	reloaded.floor_number = 3
	reloaded.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var lifecycle_save := _load_saved()
	_check(int(lifecycle_save.get("floor", 0)) == 3 and int(lifecycle_save.get("gold", 0)) == 135, "flow: autosave on application pause")
	reloaded.queue_free()
	await process_frame
