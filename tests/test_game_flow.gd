extends SceneTree

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")
const BattleManagerScript = preload("res://scripts/combat/battle_manager.gd")
const RpgSkillCheckService = preload("res://scripts/domain/rpg/rpg_skill_check_service.gd")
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
	await _test_consumable_persistence_ui()
	await _test_restock_ui()
	await _test_purchase_ui()
	await _test_item_ui()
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

## Легаси-сохранение (без solo_start): прежний стартовый отряд из 5 героев
## data/heroes.json и открытая гильдия — сценарии предметов/боя проверяют
## прежнее поведение на полном отряде.
func _write_legacy_save(floor_num: int = 1, gold_amount: int = 100) -> bool:
	var heroes := HeroContentLoader.new().load_starting_party()
	var payload := {
		"version": 1,
		"schema_version": 2,
		"heroes": heroes,
		"floor": floor_num,
		"gold": gold_amount
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true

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

func _test_restock_ui() -> void:
	_cleanup()
	_write_legacy_save()
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "restock UI: main scene loads")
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
	game.session.floor_number = 3
	(game.session.heroes[1]["rpg"] as Dictionary)["inventory"] = []
	(game.session.heroes[0]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 2}]
	# Мира (h004) с низким здоровьем пьёт настой в бою (способности отключены), чтобы
	# проверить порядок строк «израсходовано» → «получено» и что h004 с оставшимся
	# настоем пополнение не получает.
	var support: Dictionary = (game.session.heroes[3] as Dictionary).duplicate(true)
	support["hp"] = 40
	support["max_hp"] = 105
	support["alive"] = true
	var rules := {
		"turn_interval": 0.85,
		"max_advance_delta": 1.0,
		"max_rounds_per_advance": 4,
		"hero_damage_spread": 0,
		"enemy_damage_spread": 0,
		"enemy_count_base": 1,
		"enemy_count_floor_divisor": 100,
		"enemy_count_max": 1,
		"enemy_hp_base": 1000,
		"enemy_hp_per_floor": 0,
		"enemy_hp_per_index": 0,
		"enemy_attack_base": 0,
		"enemy_attack_per_floor": 0,
		"enemy_defense_base": 0,
		"enemy_defense_per_floor": 0,
		"enemy_names": ["Манекен"],
		"rpg_abilities_enabled": false,
		"rpg_equipment_enabled": false,
		"rpg_consumables_enabled": true
	}
	var battle = BattleManagerScript.new(131)
	battle.setup([support], 1, rules, game.session.get_rpg_catalogs())
	battle.start()
	battle.advance(0.85)
	game.battle = battle
	game._on_battle_finished(true)
	await process_frame
	_check(int(game.session.floor_number) == 4, "restock UI: floor advanced from 3 to 4")
	var log_text: String = game.log_box.get_parsed_text()
	_check(log_text.contains("Мира: израсходовано «Настой восстановления» ×1."), "restock UI: spent draught logged")
	_check(log_text.contains("Лира: получено «Настой восстановления» ×1."), "restock UI: granted draught logged")
	var spent_index := log_text.find("Мира: израсходовано «Настой восстановления» ×1.")
	var granted_index := log_text.find("Лира: получено «Настой восстановления» ×1.")
	_check(spent_index >= 0 and granted_index > spent_index, "restock UI: spent line precedes granted line")
	var h002_inventory: Array = game.session.heroes[1]["rpg"]["inventory"]
	_check(h002_inventory.size() == 1 and String((h002_inventory[0] as Dictionary).get("item_id", "")) == "item_restoration_draught" and int((h002_inventory[0] as Dictionary).get("quantity", 0)) == 1, "restock UI: hero without consumables gets draught")
	_check(int(((game.session.heroes[0]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 2, "restock UI: stocked hero untouched")
	var h004_inventory: Array = game.session.heroes[3]["rpg"]["inventory"]
	_check(h004_inventory.size() == 1 and int((h004_inventory[0] as Dictionary).get("quantity", 0)) == 1, "restock UI: hero who spent one of two draughts does not get restocked")
	var saved := _load_saved()
	var saved_heroes: Array = saved.get("heroes", [])
	var saved_ok := saved_heroes.size() == 4
	if saved_ok:
		var saved_inventory: Array = (saved_heroes[1]["rpg"] as Dictionary).get("inventory", [])
		saved_ok = saved_inventory.size() == 1 and String((saved_inventory[0] as Dictionary).get("item_id", "")) == "item_restoration_draught" and int((saved_inventory[0] as Dictionary).get("quantity", 0)) == 1
	_check(saved_ok, "restock UI: granted draught autosaved with item id and quantity")
	game.queue_free()
	await process_frame
	_cleanup()

func _test_purchase_ui() -> void:
	_cleanup()
	_write_legacy_save()
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "purchase UI: main scene loads")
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
	_check(game.buy_button != null and game.buy_button.focus_mode == Control.FOCUS_NONE, "purchase UI: buy button created without focus")
	_check(not game.buy_button.disabled, "purchase UI: buy button enabled initially")
	(game.hero_container.get_child(1) as Button).pressed.emit()
	await process_frame
	game.buy_button.pressed.emit()
	await process_frame
	var log_text: String = game.log_box.get_parsed_text()
	_check(int(game.gold) == 50, "purchase UI: gold 100 -> 50")
	_check(log_text.contains("Лира: куплено «Настой восстановления» ×1 за 50 золота (осталось 50)."), "purchase UI: purchased line logged")
	var h002_inventory: Array = game.session.heroes[1]["rpg"]["inventory"]
	_check(h002_inventory.size() == 1 and int((h002_inventory[0] as Dictionary).get("quantity", 0)) == 2, "purchase UI: selected hero inventory incremented")
	var saved := _load_saved()
	var saved_heroes: Array = saved.get("heroes", [])
	_check(int(saved.get("gold", -1)) == 50, "purchase UI: gold autosaved")
	var saved_ok := saved_heroes.size() == 4
	if saved_ok:
		var saved_inventory: Array = (saved_heroes[1]["rpg"] as Dictionary).get("inventory", [])
		saved_ok = saved_inventory.size() == 1 and String((saved_inventory[0] as Dictionary).get("item_id", "")) == "item_restoration_draught" and int((saved_inventory[0] as Dictionary).get("quantity", 0)) == 2
	_check(saved_ok, "purchase UI: bought draught autosaved")
	_check(game.hero_detail_label.text.contains("Настой восстановления ×2"), "purchase UI: hero detail shows updated inventory")
	game.buy_button.pressed.emit()
	await process_frame
	_check(int(game.gold) == 0 and int(((game.session.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 3, "purchase UI: second buy stacks to 3")
	game.buy_button.pressed.emit()
	await process_frame
	_check(int(game.gold) == 0 and int(((game.session.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 3, "purchase UI: failed buy keeps gold and inventory")
	_check(game.log_box.get_parsed_text().contains("Не удалось купить предмет: недостаточно золота"), "purchase UI: failure logged")
	game.gold = 100
	var buy_key := InputEventKey.new()
	buy_key.keycode = KEY_B
	buy_key.pressed = true
	game._unhandled_input(buy_key)
	await process_frame
	_check(int(game.gold) == 50 and int(((game.session.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 4, "purchase UI: keyboard B buys for selected hero")
	game._select_hero("missing")
	_check(game.buy_button.disabled, "purchase UI: buy button disabled for unknown selection")
	game._select_hero("h002")
	_check(not game.buy_button.disabled, "purchase UI: buy button enabled for selected hero")
	game.battle_running = true
	game._refresh_controls()
	_check(game.buy_button.disabled, "purchase UI: buy button disabled during battle")
	var battle_buy_key := InputEventKey.new()
	battle_buy_key.keycode = KEY_B
	battle_buy_key.pressed = true
	game._unhandled_input(battle_buy_key)
	await process_frame
	_check(int(game.gold) == 50 and int(((game.session.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 4, "purchase UI: keyboard B ignored during battle")
	game.battle_running = false
	game._refresh_controls()
	_check(not game.buy_button.disabled, "purchase UI: buy button enabled outside battle")
	game.queue_free()
	await process_frame
	_cleanup()

func _test_item_ui() -> void:
	_cleanup()
	_write_legacy_save()
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "item UI: main scene loads")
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
	_check(game.sell_button != null and game.sell_button.focus_mode == Control.FOCUS_NONE, "item UI: sell button created without focus")
	_check(game.transfer_button != null and game.transfer_button.focus_mode == Control.FOCUS_NONE, "item UI: transfer button created without focus")
	_check(not game.sell_button.disabled and not game.transfer_button.disabled, "item UI: sell/transfer buttons enabled initially")
	# Продажа: выбран h002 (1 настой) → стек удалён, золото 100 → 125.
	(game.hero_container.get_child(1) as Button).pressed.emit()
	await process_frame
	game.sell_button.pressed.emit()
	await process_frame
	_check(int(game.gold) == 125, "item UI: sell adds 25 gold")
	_check(game.log_box.get_parsed_text().contains("Лира: продано «Настой восстановления» ×1 за 25 золота (осталось 125)."), "item UI: sold line logged")
	_check((game.session.heroes[1]["rpg"]["inventory"] as Array).is_empty(), "item UI: sold stack removed")
	var saved := _load_saved()
	_check(int(saved.get("gold", -1)) == 125, "item UI: sold gold autosaved")
	var saved_inv_ok := false
	var saved_heroes: Array = saved.get("heroes", [])
	if saved_heroes.size() == 4:
		var saved_inv: Array = (saved_heroes[1]["rpg"] as Dictionary).get("inventory", [])
		saved_inv_ok = saved_inv.is_empty()
	_check(saved_inv_ok, "item UI: sold inventory autosaved")
	_check(game.hero_detail_label.text.contains("Инвентарь: —"), "item UI: hero detail shows empty inventory after sell")
	game.sell_button.pressed.emit()
	await process_frame
	_check(int(game.gold) == 125 and game.log_box.get_parsed_text().contains("Не удалось продать предмет: недостаточно предметов"), "item UI: failed sell logged without changes")
	# Передача: выбран h001 (1 настой) → следующий герой h002 (пустой) получает 1.
	(game.hero_container.get_child(0) as Button).pressed.emit()
	await process_frame
	game.transfer_button.pressed.emit()
	await process_frame
	_check((game.session.heroes[0]["rpg"]["inventory"] as Array).is_empty(), "item UI: transfer removes source stack")
	var h002_inv: Array = game.session.heroes[1]["rpg"]["inventory"]
	_check(h002_inv.size() == 1 and int((h002_inv[0] as Dictionary).get("quantity", 0)) == 1, "item UI: transfer adds to next hero")
	_check(game.log_box.get_parsed_text().contains("Рейн → Лира: передано «Настой восстановления» ×1."), "item UI: transfer line logged")
	_check(game.hero_detail_label.text.contains("Инвентарь: —"), "item UI: source detail updated after transfer")
	var saved2 := _load_saved()
	var saved2_ok := false
	var saved2_heroes: Array = saved2.get("heroes", [])
	if saved2_heroes.size() == 4:
		saved2_ok = (saved2_heroes[0]["rpg"]["inventory"] as Array).is_empty() and int(((saved2_heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1
	_check(saved2_ok, "item UI: transfer autosaved")
	# Клавиша V продаёт у выбранного h002 (1 → 0, золото 125 → 150).
	game._select_hero("h002")
	await process_frame
	var sell_key := InputEventKey.new()
	sell_key.keycode = KEY_V
	sell_key.pressed = true
	game._unhandled_input(sell_key)
	await process_frame
	_check(int(game.gold) == 150 and (game.session.heroes[1]["rpg"]["inventory"] as Array).is_empty(), "item UI: keyboard V sells for selected hero")
	# Клавиша N передаёт от выбранного h004 (2 → 1) следующему h005 (1 → 2).
	game._select_hero("h004")
	await process_frame
	var transfer_key := InputEventKey.new()
	transfer_key.keycode = KEY_N
	transfer_key.pressed = true
	game._unhandled_input(transfer_key)
	await process_frame
	# Этап N2: в отряде 4 героя — передача от последнего h004 замыкается на h001.
	var h004_inv: Array = game.session.heroes[3]["rpg"]["inventory"]
	var h001_wrap_inv: Array = game.session.heroes[0]["rpg"]["inventory"]
	_check(h004_inv.size() == 1 and int((h004_inv[0] as Dictionary).get("quantity", 0)) == 1, "item UI: keyboard N transfers from selected hero")
	_check(h001_wrap_inv.size() == 1 and int((h001_wrap_inv[0] as Dictionary).get("quantity", 0)) == 1, "item UI: keyboard N targets next hero with wrap")
	_check(game.log_box.get_parsed_text().contains("Мира → Рейн: передано «Настой восстановления» ×1."), "item UI: keyboard transfer logged (wrap)")
	_check(game._next_transfer_target_id("h004") == "h001" and game._next_transfer_target_id("") == "" and game._next_transfer_target_id(" h004 ") == "h001", "item UI: transfer target resolution (wrap, empty, trimmed)")
	# Нет валидного получателя (у остальных пустые id) → кнопка недоступна.
	var saved_ids: Array = []
	for hero in game.session.heroes:
		saved_ids.append(String(hero.get("id", "")))
	game._select_hero("h001")
	for index in range(1, game.session.heroes.size()):
		game.session.heroes[index]["id"] = "  "
	game._refresh_controls()
	_check(game.transfer_button.disabled, "item UI: transfer disabled when no valid recipient")
	for index in range(game.session.heroes.size()):
		game.session.heroes[index]["id"] = String(saved_ids[index])
	game._select_hero("h001")
	game._refresh_controls()
	_check(not game.transfer_button.disabled, "item UI: transfer enabled after ids restored")
	# Один герой в отряде → передача недоступна.
	var party_snapshot: Array[Dictionary] = []
	for hero in game.session.heroes:
		party_snapshot.append(hero)
	var single_party: Array[Dictionary] = [party_snapshot[0]]
	game.session.heroes = single_party
	game._refresh_controls()
	_check(game.transfer_button.disabled, "item UI: transfer disabled with single hero")
	game.session.heroes = party_snapshot
	game._select_hero("h002")
	game._refresh_controls()
	_check(not game.transfer_button.disabled, "item UI: transfer enabled after party restored")
	# Недоступность без выбранного героя и в бою.
	game._select_hero("missing")
	_check(game.sell_button.disabled and game.transfer_button.disabled, "item UI: sell/transfer disabled for unknown selection")
	game._select_hero("h002")
	_check(not game.sell_button.disabled and not game.transfer_button.disabled, "item UI: sell/transfer enabled for selected hero")
	game.battle_running = true
	game._refresh_controls()
	_check(game.sell_button.disabled and game.transfer_button.disabled, "item UI: sell/transfer disabled during battle")
	var battle_sell_key := InputEventKey.new()
	battle_sell_key.keycode = KEY_V
	battle_sell_key.pressed = true
	game._unhandled_input(battle_sell_key)
	await process_frame
	_check(int(game.gold) == 150, "item UI: keyboard V ignored during battle")
	game.battle_running = false
	game._refresh_controls()
	_check(not game.sell_button.disabled and not game.transfer_button.disabled, "item UI: sell/transfer enabled outside battle")
	game.queue_free()
	await process_frame
	_cleanup()

func _test_consumable_persistence_ui() -> void:
	_cleanup()
	_write_legacy_save()
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "consumable UI: main scene loads")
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
	_check(int(((game.session.heroes[0]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "consumable UI: h001 starts with 1 draught")
	_check(int(((game.session.heroes[3]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 2, "consumable UI: h004 starts with 2 draughts")
	# Детерминированный бой: Лучник (h002) с низким здоровьем пьёт настой в первом раунде.
	var archer: Dictionary = (game.session.heroes[1] as Dictionary).duplicate(true)
	archer["hp"] = 30
	archer["max_hp"] = 95
	archer["alive"] = true
	var rules := {
		"turn_interval": 0.85,
		"max_advance_delta": 1.0,
		"max_rounds_per_advance": 4,
		"hero_damage_spread": 0,
		"enemy_damage_spread": 0,
		"enemy_count_base": 1,
		"enemy_count_floor_divisor": 100,
		"enemy_count_max": 1,
		"enemy_hp_base": 1000,
		"enemy_hp_per_floor": 0,
		"enemy_hp_per_index": 0,
		"enemy_attack_base": 0,
		"enemy_attack_per_floor": 0,
		"enemy_defense_base": 0,
		"enemy_defense_per_floor": 0,
		"enemy_names": ["Манекен"],
		"rpg_abilities_enabled": true,
		"rpg_equipment_enabled": false,
		"rpg_consumables_enabled": true
	}
	var battle = BattleManagerScript.new(131)
	battle.setup([archer], 1, rules, game.session.get_rpg_catalogs())
	battle.start()
	battle.advance(0.85)
	var usage: Dictionary = battle.get_rpg_consumable_usage()
	_check(int((usage.get("h002", {}) as Dictionary).get("item_restoration_draught", 0)) == 1, "consumable UI: battle records potion usage")
	game.battle = battle
	game._on_battle_finished(true)
	await process_frame
	_check(game.log_box.get_parsed_text().contains("Лира: израсходовано «Настой восстановления» ×1."), "consumable UI: spent potion logged after battle")
	_check((game.session.heroes[1]["rpg"]["inventory"] as Array).is_empty(), "consumable UI: session inventory decremented after battle")
	_check(int(((game.session.heroes[3]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 2, "consumable UI: unused hero inventory untouched")
	var saved := _load_saved()
	var saved_heroes: Array = saved.get("heroes", [])
	_check(saved_heroes.size() == 4 and (saved_heroes[1]["rpg"]["inventory"] as Array).is_empty(), "consumable UI: spent inventory autosaved")
	(game.hero_container.get_child(1) as Button).pressed.emit()
	_check(game.hero_detail_label.text.contains("Инвентарь: —") and not game.hero_detail_label.text.contains("Настой восстановления"), "consumable UI: panel hides depleted inventory")
	game.queue_free()
	await process_frame
	var reloaded = scene.instantiate()
	reloaded.save_manager.save_path = SAVE_PATH
	reloaded.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	reloaded.start_tutorial_on_new_game = false
	reloaded.upgrade_legacy_save_on_start = false
	root.add_child(reloaded)
	_check((reloaded.session.heroes[1]["rpg"]["inventory"] as Array).is_empty(), "consumable UI: spent inventory persists after reload")
	reloaded.queue_free()
	await process_frame
	var null_battle_game = scene.instantiate()
	null_battle_game.save_manager.save_path = SAVE_PATH
	null_battle_game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	null_battle_game.start_tutorial_on_new_game = false
	null_battle_game.upgrade_legacy_save_on_start = false
	root.add_child(null_battle_game)
	await process_frame
	null_battle_game.battle = null
	null_battle_game._on_battle_finished(true)
	await process_frame
	_check(null_battle_game.log_box.get_parsed_text().contains("Победа"), "consumable UI: battle finish without battle object stays safe")
	null_battle_game.queue_free()
	await process_frame
	_cleanup()

func _test_full_flow() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "flow: main scene loads")
	if scene == null:
		return

	# Новая игра (без сохранения): одиночный старт с одним авторским героем
	# из стартового пула (этап H1: Магнус) и закрытой до этажа 5 гильдией.
	_cleanup()
	var solo_game = scene.instantiate()
	solo_game.save_manager.save_path = SAVE_PATH
	solo_game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	solo_game.start_tutorial_on_new_game = false
	solo_game.upgrade_legacy_save_on_start = false
	solo_game.session.new_game_seed = 424242
	root.add_child(solo_game)
	await process_frame
	_check(solo_game.heroes.size() == 1, "flow: new game starts with exactly one authored hero (%d)" % solo_game.heroes.size())
	_check(solo_game.session.reserve.is_empty() and solo_game.session.solo_start and solo_game.session.starter_seed == 424242, "flow: solo new game sets flags and injected seed")
	var solo_hero: Dictionary = solo_game.heroes[0] if solo_game.heroes.size() == 1 else {}
	var solo_id := String(solo_hero.get("id", ""))
	var solo_fixed_ids := ["h001", "h002", "h003", "h004", "h005", "g101", "g102", "g103", "g104"]
	_check(solo_id == "magnus" and not solo_fixed_ids.has(solo_id), "flow: new game starter is authored Magnus (%s)" % solo_id)
	_check(not solo_hero.has("generation_seed"), "flow: starter is not procedurally generated")
	_check(String(solo_hero.get("name", "")) == "Магнус" and String(solo_hero.get("class", "")) == "Паладин", "flow: starter identity from content/heroes/magnus (%s / %s)" % [String(solo_hero.get("name", "")), String(solo_hero.get("class", ""))])
	_check(String(solo_hero.get("rarity", "")) == "SSR" and String(solo_hero.get("element", "")) == "light", "flow: starter rarity/element from authored hero.json (%s / %s)" % [String(solo_hero.get("rarity", "")), String(solo_hero.get("element", ""))])
	_check(solo_hero.has("rpg") and solo_hero.has("life") and solo_hero.has("appearance"), "flow: starter has rpg, life and appearance")
	_check(int(solo_game.floor_number) == 1 and int(solo_game.gold) == 100, "flow: solo new game starting floor and gold")
	_check(solo_game.session.is_guild_locked(), "flow: solo new game has guild locked")
	_check(solo_game.status_label.text == "Сольный этаж 1/5   •   Этаж 1   •   Золото 100   •   Гильдия: день 0", "flow: solo status caption (got '%s')" % solo_game.status_label.text)
	_check(solo_game.summon_button.disabled and solo_game.summon_button.text == "Призвать героя (100) (после этажа 5)" and solo_game.summon_button.tooltip_text == "Откроется после этажа 5", "flow: solo summon disabled with lock caption (got '%s')" % solo_game.summon_button.text)
	_check(solo_game.summon_multi_button.disabled and solo_game.summon_multi_button.text == "Призыв ×10 (900) (после этажа 5)" and solo_game.summon_multi_button.tooltip_text == "Откроется после этажа 5", "flow: solo multi summon lock caption (got '%s')" % solo_game.summon_multi_button.text)
	_check(solo_game.claim_missions_button.disabled and solo_game.claim_missions_button.text == "Забрать награды (после этажа 5)" and solo_game.claim_missions_button.tooltip_text == "Откроется после этажа 5", "flow: solo claim disabled with lock caption (got '%s')" % solo_game.claim_missions_button.text)
	_check(solo_game.promote_button.disabled and solo_game.promote_button.text == "Взять в отряд (после этажа 5)", "flow: solo promote disabled with lock caption (got '%s')" % solo_game.promote_button.text)
	_check(solo_game.demote_button.disabled and solo_game.demote_button.text == "В резерв (после этажа 5)", "flow: solo demote disabled with lock caption (got '%s')" % solo_game.demote_button.text)
	_check(solo_game.hero_container.get_child_count() == 1, "flow: solo new game renders one hero card")
	_check(String(solo_game.session.summon_heroes().get("reason", "")) == "guild_locked", "flow: solo summon_heroes refused with guild_locked")
	_check(String(solo_game.session.summon_heroes("", true).get("reason", "")) == "guild_locked", "flow: solo multi summon refused with guild_locked")
	_check(String(solo_game.session.promote_reserve_hero(solo_id).get("reason", "")) == "guild_locked", "flow: solo promote refused with guild_locked")
	_check(String(solo_game.session.demote_party_hero(solo_id).get("reason", "")) == "guild_locked", "flow: solo demote refused with guild_locked")
	_check(String(solo_game.session.swap_reserve_and_party(solo_id, solo_id).get("reason", "")) == "guild_locked", "flow: solo swap refused with guild_locked")
	_check(String(solo_game.session.claim_mission("mission_first_victory").get("reason", "")) == "guild_locked", "flow: solo claim_mission refused with guild_locked")
	_check(String(solo_game.session.claim_completed_missions().get("reason", "")) == "guild_locked", "flow: solo claim_completed_missions refused with guild_locked")
	solo_game.queue_free()
	await process_frame
	# Легаси-сохранение (без solo_start): прежний полный отряд из 5 героев,
	# открытая гильдия и старые подписи.
	_check(_write_legacy_save(), "flow: legacy save seeded")
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	root.add_child(game)
	# Этап N2: лимит отряда 4 — старый 5-геройный сейв сохраняет всех: h005 в резерве.
	_check(game.heroes.size() == 4 and game.session.reserve.size() == 1 and String(game.session.reserve[0].get("id", "")) == "h005", "flow: legacy 5-hero save migrated to 4 party + 1 reserve")
	_check(not game.session.solo_start and not game.session.is_guild_locked(), "flow: legacy save is not solo and guild unlocked")
	_check(int(game.floor_number) == 1 and int(game.gold) == 100, "flow: starting floor and gold")
	_check(game.status_label.text == "Этаж 1   •   Золото 100   •   Гильдия: день 0", "flow: legacy status caption unchanged (got '%s')" % game.status_label.text)
	_check(not game.battle_running, "flow: battle is not running initially")
	_check(not game.start_button.disabled, "flow: start enabled initially")
	_check(game.pause_button.disabled and game.focus_button.disabled and game.speed_button.disabled, "flow: battle controls disabled initially")
	_check(not game.guild_day_button.disabled, "flow: guild day enabled initially")
	_check(game.hero_container.get_child_count() == 4, "flow: hero cards rendered")
	_check(game.hero_container.get_child(0) is Button, "flow: hero cards are selectable buttons")
	_check(game.enemy_container.get_child_count() == 1, "flow: empty enemy placeholder rendered")
	_check((game.hero_container.get_child(0) as Button).modulate != Color(1, 1, 1), "flow: first hero highlighted initially")
	_check(game.selected_hero_id == "h001", "flow: first hero selected initially")
	_check(game.hero_detail_label.text.contains("Рейн"), "flow: first hero detail shown")
	_check(game.hero_detail_label.text.contains("Личные цели"), "flow: goals shown in detail")
	_check(game.hero_detail_label.text.contains("Настроение"), "flow: state shown in detail")
	_check(game.hero_detail_label.text.contains("Не отступить"), "flow: goal title shown in detail")
	_check(game.hero_detail_label.text.contains("RPG-профиль"), "flow: RPG profile block shown in detail")
	var detail_text: String = game.hero_detail_label.text
	_check(detail_text.find("Личные цели") >= 0 and detail_text.find("RPG-профиль") > detail_text.find("Личные цели"), "flow: life block shown before RPG profile block")
	_check(game.hero_detail_label.text.contains("Народ: Люди • Класс: Воин • Специализация: Авангард"), "flow: RPG identity shown for h001")
	_check(game.hero_detail_label.text.contains("Способности: Второе дыхание"), "flow: RPG abilities shown for h001")
	_check(game.hero_detail_label.text.contains("Клинок стража (+4 к урону)"), "flow: RPG equipment bonus shown for h001")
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
	_check(game.hero_detail_label.text.contains("RPG-профиль") and game.hero_detail_label.text.contains("Класс: Лучник"), "flow: RPG profile updates for selected h002")
	_check(game.hero_detail_label.text.contains("Лук разведчика (+3 к урону)"), "flow: RPG bow bonus shown for h002")
	_check((game.hero_container.get_child(1) as Button).modulate != Color(1, 1, 1) and (game.hero_container.get_child(0) as Button).modulate == Color(1, 1, 1), "flow: selection highlight follows chosen hero")
	(game.hero_container.get_child(0) as Button).pressed.emit()
	_check(game.selected_hero_id == "h001" and (game.hero_container.get_child(0) as Button).modulate != Color(1, 1, 1), "flow: first hero selectable again")

	_check(game.start_button.focus_mode == Control.FOCUS_NONE and (game.hero_container.get_child(0) as Button).focus_mode == Control.FOCUS_NONE, "flow: buttons and hero cards never take keyboard focus")
	_check(game.praise_button != null and game.reprimand_button != null and game.rest_button != null, "flow: commander buttons created")
	_check(game.praise_button.focus_mode == Control.FOCUS_NONE and game.guild_day_button.focus_mode == Control.FOCUS_NONE, "flow: commander and guild buttons never take keyboard focus")
	_check(not game.praise_button.disabled and not game.reprimand_button.disabled and not game.rest_button.disabled, "flow: commander buttons enabled initially")
	_check(game.hero_detail_label.text.contains("Склонность:"), "flow: initiative shown in hero detail")
	_check(game.hero_detail_label.text.contains("Отношения: пока ни с кем не сложились."), "flow: empty relationships shown")
	_check(game.hero_detail_label.text.contains("Память: пока пуста."), "flow: empty memory shown")
	var rein_mood_before := int(game.session.heroes[0]["life"]["state"]["mood"])
	game.praise_button.pressed.emit()
	_check(game.log_box.get_parsed_text().contains("Командир: похвала — Рейн"), "flow: praise logged via input command")
	_check(game.log_box.get_parsed_text().contains("Запись добавлена в память"), "flow: praise memory note logged")
	_check(int(game.session.heroes[0]["life"]["state"]["mood"]) == mini(100, rein_mood_before + 5), "flow: praise applied to selected hero")
	_check((game.session.heroes[0]["life"]["memories"] as Array).size() == 1, "flow: praise memory stored")
	_check(game.hero_detail_label.text.contains("Память:") and game.hero_detail_label.text.contains("признание"), "flow: memory shown in hero detail after praise")
	_check(game.hero_detail_label.text.contains("похвала командира"), "flow: memory context shown")
	(game.hero_container.get_child(2) as Button).pressed.emit()
	_check(game.selected_hero_id == "h003" and game.hero_detail_label.text.contains("Элвин"), "flow: third hero selectable before commander action")
	_check(game.hero_detail_label.text.contains("Класс: Маг") and game.hero_detail_label.text.contains("Заклинания: Уголёк"), "flow: RPG profile updates for selected h003")
	game.rest_button.pressed.emit()
	_check(game.log_box.get_parsed_text().contains("Командир: отдых — Элвин"), "flow: rest logged for newly selected hero")
	(game.hero_container.get_child(0) as Button).pressed.emit()
	_check(game.selected_hero_id == "h001", "flow: first hero reselected after commander action")

	# Детерминированный seed боя (правило rpg_attack_rolls_enabled может давать
	# промахи): выбран seed, при котором в первом раунде есть урон по отряду и бой не завершён.
	game.battle_seed = 1
	game.start_button.pressed.emit()
	_check(game.battle_running, "flow: battle started via input command")
	_check(game.start_button.disabled, "flow: start disabled during battle")
	_check(game.guild_day_button.disabled, "flow: guild day disabled during battle")
	_check(game.praise_button.disabled and game.reprimand_button.disabled and game.rest_button.disabled, "flow: commander buttons disabled during battle")
	_check(not game.pause_button.disabled and not game.focus_button.disabled and not game.speed_button.disabled, "flow: battle controls enabled")
	(game.hero_container.get_child(2) as Button).pressed.emit()
	_check(game.selected_hero_id == "h003" and game.hero_detail_label.text.contains("Элвин"), "flow: hero selectable during battle")
	_check(game.battle != null and game.battle.party.size() == 4, "flow: battle party has 4 heroes")
	_check(game.battle != null and (game.battle.party[0] as Dictionary).has("rpg_equipment") and int((game.battle.party[0] as Dictionary).get("attack", 0)) == 26 and int((game.battle.party[0] as Dictionary).get("defense", 0)) == 9, "flow: battle party applies equipment from RPG catalogs")
	_check(int(game.heroes[0].get("attack", 0)) == 22 and int(game.heroes[0].get("defense", 0)) == 8 and not game.heroes[0].has("rpg_equipment"), "flow: persistent profile stats untouched by equipment")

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
	_check(game.hero_container.get_child_count() == 4, "flow: hero cards remain rendered after round")

	game._on_save()
	_check(FileAccess.file_exists(SAVE_PATH), "flow: mid-battle save file exists")
	var mid_save := _load_saved()
	_check(int(mid_save.get("floor", 0)) == 1 and int(mid_save.get("gold", 0)) == 100, "flow: mid-battle save keeps floor and gold")
	var mid_heroes: Array = mid_save.get("heroes", [])
	_check(mid_heroes.size() == 4 and _all_heroes_full(mid_heroes), "flow: mid-battle save contains persistent full-hp profile")

	var guard := 0
	while not game.battle.finished and guard < 200:
		game.battle.advance(0.9)
		guard += 1
	_check(game.battle.finished, "flow: battle finished")
	_check(not game.battle_running, "flow: battle_running reset after finish")
	_check(int(game.floor_number) == 2, "flow: floor advanced after victory")
	_check(int(game.gold) == 175, "flow: gold rewarded after victory (35 base + 40 solo floor bonus)")
	_check(_all_heroes_full(game.heroes), "flow: profile heroes restored after battle")
	_check(not game.start_button.disabled, "flow: start enabled after battle")
	_check(not game.guild_day_button.disabled, "flow: guild day enabled after battle")
	_check(not game.praise_button.disabled and not game.reprimand_button.disabled and not game.rest_button.disabled, "flow: commander buttons enabled after battle")
	_check(game.pause_button.disabled and game.focus_button.disabled and game.speed_button.disabled, "flow: battle controls disabled after finish")
	_check(game.log_box.get_parsed_text().contains("Личные цели отряда"), "flow: battle goal progress logged")
	_check(game.enemy_container.get_child_count() == 1, "flow: board cleared after finish")
	_check(game.focus_button.text == "Тактический приказ", "flow: focus button text reset")
	_check(game.log_box.get_parsed_text().contains("Победа"), "flow: victory logged")
	_check(game.log_box.get_parsed_text().contains("Опыт отряда: +165"), "flow: xp reward logged (100 base + 45 per floor + 20 solo bonus)")

	var saved_after := _load_saved()
	_check(int(saved_after.get("floor", 0)) == 2 and int(saved_after.get("gold", 0)) == 175, "flow: post-battle save has progress")
	var saved_heroes: Array = saved_after.get("heroes", [])
	_check(saved_heroes.size() == 4 and _all_heroes_full(saved_heroes), "flow: post-battle save has restored heroes")
	var saved_reserve: Array = saved_after.get("reserve", [])
	_check(saved_reserve.size() == 1 and String(saved_reserve[0].get("id", "")) == "h005" and _all_heroes_full(saved_reserve), "flow: post-battle save keeps migrated reserve hero h005")
	var all_xp_saved := true
	for saved_hero in saved_heroes:
		if typeof(saved_hero) != TYPE_DICTIONARY or int((saved_hero as Dictionary).get("xp", -1)) != 165:
			all_xp_saved = false
	_check(all_xp_saved, "flow: post-battle save has xp 165 for all heroes")

	game.queue_free()
	await process_frame

	var reloaded = scene.instantiate()
	reloaded.save_manager.save_path = SAVE_PATH
	reloaded.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	reloaded.start_tutorial_on_new_game = false
	reloaded.upgrade_legacy_save_on_start = false
	root.add_child(reloaded)
	_check(int(reloaded.floor_number) == 2 and int(reloaded.gold) == 175, "flow: reload restores floor and gold")
	_check(reloaded.heroes.size() == 4 and _all_heroes_full(reloaded.heroes), "flow: reload restores heroes")
	_check(reloaded.session.reserve.size() == 1 and String(reloaded.session.reserve[0].get("id", "")) == "h005", "flow: reload restores migrated reserve hero")
	_check(reloaded.heroes.size() == 4 and int(reloaded.heroes[0].get("xp", -1)) == 165 and int(reloaded.heroes[0].get("level", 0)) == 1, "flow: reload restores xp and level")
	_check(not reloaded.battle_running, "flow: reloaded game is idle")
	# Ожидаемая проверка разведки Лиры (день 1) считается тем же сервисом, без
	# жёстких roll/total в тесте; строка журнала и золото сверяются динамически.
	var skill_service = RpgSkillCheckService.new()
	var expected_explore: Dictionary = skill_service.explore_check(
		(reloaded.session.heroes[1] as Dictionary).duplicate(true),
		reloaded.session.get_rpg_catalogs(),
		1
	)
	var expected_explore_total := int(expected_explore.get("total", 0))
	var expected_explore_success := bool(expected_explore.get("success", false))
	var expected_explore_reward := int(expected_explore.get("reward_gold", 0))
	var expected_gold_after_guild := 175 + expected_explore_reward
	reloaded.guild_day_button.pressed.emit()
	_check(reloaded.session.guild_time == 1, "flow: guild day simulated via input command")
	_check(reloaded.status_label.text.contains("Гильдия: день 1"), "flow: guild day updated in status")
	var guild_log: String = reloaded.log_box.get_parsed_text()
	_check(guild_log.contains("День гильдии 1"), "flow: guild day logged")
	_check(guild_log.contains("Лира:"), "flow: guild event logged with hero")
	_check(guild_log.contains("Нанести на карту новые тропы Башни"), "flow: guild goal progress logged")
	_check(guild_log.contains("Личные цели отряда"), "flow: guild goal summary logged")
	_check(guild_log.contains("Лира: проверка «Выживание»: d20 "), "flow: guild explore skill check logged")
	_check(guild_log.contains("способности +2 («Заклятый враг»)"), "flow: favored enemy bonus shown in explore check")
	var expected_outcome := "успех" if expected_explore_success else "провал"
	_check(guild_log.contains("= %d против 12 — %s" % [expected_explore_total, expected_outcome]), "flow: explore check outcome matches service")
	_check(guild_log.contains("найдено золота: +10.") == expected_explore_success, "flow: explore reward suffix matches success flag")
	_check(int(reloaded.gold) == expected_gold_after_guild, "flow: explore check reward added to gold")
	_check(int(reloaded.session.heroes[1]["life"]["goals"][0]["progress"]) == 20, "flow: guild day progressed selected hero goal")
	(reloaded.hero_container.get_child(1) as Button).pressed.emit()
	_check(reloaded.hero_detail_label.text.contains("20%"), "flow: hero detail reflects goal progress after guild day")
	var key_event := InputEventKey.new()
	key_event.keycode = KEY_1
	key_event.pressed = true
	reloaded._unhandled_input(key_event)
	_check(reloaded.log_box.get_parsed_text().contains("Командир: похвала — Лира"), "flow: keyboard shortcut 1 praises selected hero")
	_check(reloaded.hero_detail_label.text.contains("признание"), "flow: keyboard-triggered memory shown in detail")
	_check(reloaded.session.guild_time == 1, "flow: keyboard praise does not change guild day")
	var lira_memories_before := (reloaded.session.heroes[1]["life"]["memories"] as Array).size()
	var reprimand_key := InputEventKey.new()
	reprimand_key.keycode = KEY_2
	reprimand_key.pressed = true
	reloaded._unhandled_input(reprimand_key)
	_check(reloaded.log_box.get_parsed_text().contains("Командир: порицание — Лира"), "flow: keyboard shortcut 2 reprimands selected hero")
	_check((reloaded.session.heroes[1]["life"]["memories"] as Array).size() == lira_memories_before + 1, "flow: reprimand adds memory")
	_check(String((reloaded.session.heroes[1]["life"]["memories"] as Array)[lira_memories_before]["type"]) == "injustice", "flow: reprimand memory is injustice")
	var rest_key := InputEventKey.new()
	rest_key.keycode = KEY_3
	rest_key.pressed = true
	reloaded._unhandled_input(rest_key)
	_check(reloaded.log_box.get_parsed_text().contains("Командир: отдых — Лира"), "flow: keyboard shortcut 3 rests selected hero")
	reloaded._on_commander_action("dance")
	_check(reloaded.log_box.get_parsed_text().contains("Не удалось повлиять на героя: неизвестное действие"), "flow: failed commander action logged")
	_check(reloaded.session.guild_time == 1, "flow: commander shortcuts do not change guild day")
	var guild_saved := _load_saved()
	var guild_saved_heroes: Array = guild_saved.get("heroes", [])
	_check(guild_saved_heroes.size() == 4 and int((guild_saved_heroes[1]["life"]["goals"] as Array)[0]["progress"]) == 20, "flow: guild day autosaved goal progress")
	_check(int(guild_saved.get("guild_time", -1)) == 1, "flow: guild day autosaved guild time")
	_check(int(guild_saved.get("gold", -1)) == expected_gold_after_guild, "flow: guild day autosaved explore reward gold")
	reloaded.floor_number = 3
	reloaded.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var lifecycle_save := _load_saved()
	_check(int(lifecycle_save.get("floor", 0)) == 3 and int(lifecycle_save.get("gold", 0)) == expected_gold_after_guild, "flow: autosave on application pause")
	_check(int(lifecycle_save.get("guild_time", -1)) == 1, "flow: autosave keeps guild time")
	reloaded.queue_free()
	await process_frame
	var reloaded_after = scene.instantiate()
	reloaded_after.save_manager.save_path = SAVE_PATH
	reloaded_after.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	reloaded_after.start_tutorial_on_new_game = false
	reloaded_after.upgrade_legacy_save_on_start = false
	root.add_child(reloaded_after)
	_check(int(reloaded_after.floor_number) == 3 and reloaded_after.session.guild_time == 1, "flow: reload restores floor and guild day")
	_check(reloaded_after.status_label.text.contains("Гильдия: день 1"), "flow: reloaded status shows persisted guild day")
	reloaded_after._select_hero("missing")
	_check(reloaded_after.praise_button.disabled and reloaded_after.reprimand_button.disabled and reloaded_after.rest_button.disabled, "flow: commander buttons disabled for unknown selection")
	reloaded_after.queue_free()
	await process_frame
