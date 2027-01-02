extends SceneTree

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")
const SAVE_DIR := "user://progression_ui_tests"
const SAVE_PATH := "user://progression_ui_tests/progression_ui_save.json"

var _passed := 0
var _failed := 0

class BrokenRpgLoader:
	var last_error := "fake rpg catalogs failure"
	func load_all(_base_dir: String = "") -> Dictionary:
		return {}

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
	await _test_ui()
	_cleanup()
	print("\nProgressionUI tests: %d passed, %d failed" % [_passed, _failed])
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
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_DIR + "/" + file_name))

# Seeds a legacy (pre solo-start) save with the five fixed content heroes so the
# progression UI is exercised on the legacy roster (unlocked guild, 5 cards).
func _write_legacy_save(path: String) -> bool:
	var party: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	if party.size() != 5:
		return false
	var manager = SaveManagerScript.new(path)
	return manager.save_game({
		"heroes": party,
		"reserve": [],
		"floor": 1,
		"gold": 100,
		"guild_time": 0
	})

func _test_ui() -> void:
	_check(_write_legacy_save(SAVE_PATH), "ui: legacy five-hero save seeded")
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "ui: main scene loads")
	if scene == null:
		return
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	root.add_child(game)
	await process_frame
	# Этап N2: лимит отряда 4 — старый 5-геройный сейв даёт 4 карточки (h005 в резерве).
	_check(game.hero_container.get_child_count() == 4, "ui: four hero cards (party limit 4)")
	var initial_card := game.hero_container.get_child(0) as Button
	_check(initial_card != null and initial_card.text.contains("ОПЫТ 0"), "ui: initial card shows xp 0")
	_check(initial_card != null and initial_card.text.contains("УР. 1"), "ui: initial card shows level 1")
	# Легаси-герой без rpg (h004) получает уровни/XP, но ASI не применяется — fallback-строка журнала.
	(game.heroes[3] as Dictionary).erase("rpg")

	game.battle_rules = {
		"reward_base_gold": 5,
		"reward_gold_per_floor": 0,
		"reward_base_xp": 6500,
		"reward_xp_per_floor": 0
	}
	game._on_battle_finished(true)
	await process_frame
	var log_text: String = game.log_box.get_parsed_text()
	_check(log_text.contains("Опыт отряда: +6500 (получено героям: 4)."), "ui: xp log line")
	_check(log_text.contains("Рейн достигает уровня 2!"), "ui: level 2 log line")
	_check(log_text.contains("Рейн достигает уровня 5!"), "ui: level 5 log line")
	_check(log_text.contains("Рейн: новые способности — Рывок действия."), "ui: action surge log line")
	_check(log_text.contains("Рейн: новые способности — Точный расчёт."), "ui: improved critical log line")
	_check(log_text.contains("Рейн: улучшение характеристик — STR +2 (17)."), "ui: ASI applied log line")
	_check(int(((game.heroes[0]["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("STR", 0)) == 17, "ui: session hero ASI applied to ability score")
	_check(log_text.contains("Мира: улучшение характеристик (ASI) не применено."), "ui: legacy hero ASI fallback log line")
	_check(not log_text.contains("Мира: улучшение характеристик —") and not game.heroes[3].has("rpg"), "ui: legacy hero gets no ASI and no invented rpg")
	_check(log_text.contains("Рейн: HP +24, атака +4, защита +2."), "ui: combat growth log line")
	_check(log_text.find("Рейн достигает уровня 5!") < log_text.find("Рейн: HP +24, атака +4, защита +2."), "ui: combat growth logged after level up")
	_check(not log_text.contains("Опыт не начислен"), "ui: no skip message on success")
	_check(log_text.contains("Прогресс сохранён."), "ui: autosave logged")

	var upgraded_card := game.hero_container.get_child(0) as Button
	_check(upgraded_card != null and upgraded_card.text.contains("УР. 5"), "ui: card shows level 5 after battle")
	_check(upgraded_card != null and upgraded_card.text.contains("ОПЫТ 6500"), "ui: card shows xp 6500 after battle")
	_check(int(game.heroes[0].get("level", 0)) == 5 and int(game.heroes[0].get("xp", 0)) == 6500, "ui: session hero updated")
	_check((game.heroes[0]["rpg"]["abilities"] as Array).has("ability_action_surge"), "ui: unlocked ability present")
	_check(int(game.heroes[0].get("hp", 0)) == 169 and int(game.heroes[0].get("max_hp", 0)) == 169 and int(game.heroes[0].get("attack", 0)) == 26 and int(game.heroes[0].get("defense", 0)) == 10, "ui: warrior combat stats grown to 169/26/10")
	_check(game.status_label.text.contains("Этаж 2") and game.status_label.text.contains("Золото 105"), "ui: status reflects progress")

	var manager = SaveManagerScript.new(SAVE_PATH)
	var saved: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "ui: saved progress loads")
	_check(int(saved.get("schema_version", 0)) == 3, "ui: saved schema 3")
	var saved_heroes: Array = saved.get("heroes", [])
	_check(saved_heroes.size() == 4 and int((saved_heroes[0] as Dictionary).get("level", 0)) == 5 and int((saved_heroes[0] as Dictionary).get("xp", 0)) == 6500, "ui: saved hero level and xp")
	_check(saved_heroes.size() == 4 and int((saved_heroes[0] as Dictionary).get("hp", 0)) == 169 and int((saved_heroes[0] as Dictionary).get("max_hp", 0)) == 169 and int((saved_heroes[0] as Dictionary).get("attack", 0)) == 26 and int((saved_heroes[0] as Dictionary).get("defense", 0)) == 10, "ui: saved warrior combat stats grown")

	game.queue_free()
	await process_frame
	_cleanup()
	_check(_write_legacy_save(SAVE_PATH), "ui broken: legacy five-hero save seeded")

	var broken = scene.instantiate()
	broken.save_manager.save_path = SAVE_PATH
	broken.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	broken.start_tutorial_on_new_game = false
	broken.upgrade_legacy_save_on_start = false
	root.add_child(broken)
	await process_frame
	# Панель героя при старте уже запросила каталоги, поэтому меняем загрузчик и
	# сбрасываем кэш сессии, чтобы воспроизвести недоступность RPG-каталогов.
	broken.session._rpg_loader = BrokenRpgLoader.new()
	broken.session._rpg_catalogs = {}
	broken.battle_rules = {
		"reward_base_gold": 0,
		"reward_gold_per_floor": 0,
		"reward_base_xp": 100,
		"reward_xp_per_floor": 0
	}
	broken._on_battle_finished(true)
	await process_frame
	var broken_log: String = broken.log_box.get_parsed_text()
	_check(broken_log.contains("Опыт не начислен: RPG-каталоги недоступны."), "ui broken: skip message logged")
	_check(not broken_log.contains("Опыт отряда:"), "ui broken: no xp grant line")
	_check(int(broken.heroes[0].get("xp", -1)) == 0 and int(broken.heroes[0].get("level", 0)) == 1, "ui broken: hero progression unchanged")
	_check(broken_log.contains("Прогресс сохранён."), "ui broken: autosave still works with valid SaveManager catalogs")
	var broken_detail: String = broken.hero_detail_label.text
	_check(broken_detail.contains("RPG-профиль") and broken_detail.contains("Народ: race_human"), "ui broken: RPG panel falls back to raw ids without catalogs")
	_check(broken_detail.contains("СИЛ 15 (+2)") and not broken_detail.contains("к урону"), "ui broken: RPG panel uses base scores without bonuses")
	broken.queue_free()
	await process_frame
