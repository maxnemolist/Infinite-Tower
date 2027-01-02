extends SceneTree
## TD-45 (срез 2): UI коллекции героев и управления составом отряда —
## карточки коллекции, выбор героя резерва, кнопки «Взять в отряд»/«В резерв»,
## клавиши E/Q, журнал, автосохранение и блокировка в бою.

const Battle = preload("res://scripts/combat/battle_manager.gd")
const GameView = preload("res://scripts/presentation/ui/game_view.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const SAVE_DIR := "user://hero_collection_ui_tests"
const SAVE_PATH := "user://hero_collection_ui_tests/collection_ui_save.json"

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
	_test_keys()
	await _test_ui()
	await _test_solo_ui()
	_cleanup()
	print("\nHeroCollectionUI tests: %d passed, %d failed" % [_passed, _failed])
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

func _load_saved() -> Dictionary:
	var manager = SaveManagerScript.new(SAVE_PATH)
	var loaded: Dictionary = manager.load_game()
	return loaded if manager.last_load_status == SaveManagerScript.LOAD_OK else {}

# Legacy-сейв (старый формат без solo_start): 5 фиксированных героев, гильдия
# открыта, операции состава доступны на любом этаже.
func _write_legacy_save() -> bool:
	var manager = SaveManagerScript.new(SAVE_PATH)
	var party: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	return manager.save_game({"heroes": party, "reserve": [], "floor": 1, "gold": 100})

func _hero_ids(list: Array) -> Array:
	var result := []
	for hero in list:
		if typeof(hero) == TYPE_DICTIONARY:
			result.append(String((hero as Dictionary).get("id", "")))
	return result

func _g101_template() -> Dictionary:
	var loader = HeroContentLoader.new()
	for hero in loader.load_hero_templates("res://data/gacha_heroes.json"):
		if String(hero.get("id", "")) == "g101":
			return hero.duplicate(true)
	return {}

func _make_key(keycode: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.pressed = true
	return event

func _test_keys() -> void:
	var adapter = InputAdapter.new()
	_check(InputAdapter.CMD_PROMOTE_RESERVE == "promote_reserve", "keys: promote command name")
	_check(InputAdapter.CMD_DEMOTE_PARTY == "demote_party", "keys: demote command name")
	_check(adapter.key_bindings.get(KEY_E, "") == InputAdapter.CMD_PROMOTE_RESERVE, "keys: E maps to promote reserve")
	_check(adapter.key_bindings.get(KEY_Q, "") == InputAdapter.CMD_DEMOTE_PARTY, "keys: Q maps to demote party")

func _test_ui() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "ui: main scene loads")
	if scene == null:
		return
	_check(_write_legacy_save(), "ui: legacy save pre-written")
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	root.add_child(game)
	await process_frame
	_check(not game.session.solo_start and not game.session.is_guild_locked(), "ui: legacy save loads unlocked")
	# --- Исходное состояние: коллекция = отряд из 5 героев -------------------
	_check(game.collection_container != null, "ui: collection container exists")
	# Этап N2: лимит отряда 4 — старый 5-геройный сейв даёт 4 в отряде + h005 в резерве.
	_check(game.collection_container.get_child_count() == 5, "ui: collection shows 4 party + 1 migrated reserve hero")
	_check(game.collection_summary_label.text == "В отряде: 4 / 4   •   В резерве: 1 / 21   •   Всего героев: 5", "ui: initial collection summary (got '%s')" % game.collection_summary_label.text)
	_check(game.promote_button != null and game.promote_button.text == "Взять в отряд", "ui: promote button label")
	_check(game.demote_button != null and game.demote_button.text == "В резерв", "ui: demote button label")
	_check(game.promote_button.focus_mode == Control.FOCUS_NONE and game.demote_button.focus_mode == Control.FOCUS_NONE, "ui: roster buttons never take focus")
	_check(game.promote_button.custom_minimum_size.y >= 48 and game.demote_button.custom_minimum_size.y >= 48, "ui: roster buttons keep 48px touch height")
	_check(game.selected_hero_id == "h001", "ui: first party hero selected by default")
	_check(game.promote_button.disabled, "ui: promote disabled for party hero / full party")
	_check(not game.demote_button.disabled, "ui: demote enabled for selected party hero")
	_check(not game.buy_button.disabled and not game.praise_button.disabled, "ui: party actions enabled for party hero")
	var first_card := game.collection_container.get_child(0) as Button
	var last_party_card := game.collection_container.get_child(3) as Button
	_check(first_card != null and first_card.text.contains("Рейн") and first_card.text.contains("Отряд · место 1"), "ui: first collection card text")
	_check(last_party_card != null and last_party_card.text.contains("Мира") and last_party_card.text.contains("Отряд · место 4"), "ui: last party collection card text (slot 4)")
	var cards_ok := true
	for index in range(game.collection_container.get_child_count()):
		var card := game.collection_container.get_child(index) as Button
		if card == null or card.icon == null or card.focus_mode != Control.FOCUS_NONE or card.custom_minimum_size.y < 48 or int(card.get_theme_constant("icon_max_width")) != 40:
			cards_ok = false
	_check(cards_ok, "ui: collection cards are 48px buttons without focus with 40px portraits")
	# --- Появление героя в резерве (после призыва) ----------------------------
	var reserve_hero := _g101_template()
	_check(not reserve_hero.is_empty(), "ui: g101 template available")
	game.session.reserve.append(reserve_hero)
	game._refresh_ui()
	await process_frame
	_check(game.collection_container.get_child_count() == 6, "ui: collection shows reserve hero too")
	_check(game.collection_summary_label.text == "В отряде: 4 / 4   •   В резерве: 2 / 21   •   Всего героев: 6", "ui: summary after reserve grew (got '%s')" % game.collection_summary_label.text)
	var reserve_card := game.collection_container.get_child(5) as Button
	_check(reserve_card != null and reserve_card.text.contains("Тим") and reserve_card.text.contains("Лучник · N") and reserve_card.text.contains("Резерв · 2"), "ui: reserve collection card text")
	# --- Выбор героя резерва через карточку коллекции -------------------------
	reserve_card.pressed.emit()
	await process_frame
	_check(game.selected_hero_id == "g101", "ui: reserve card selects hero")
	_check(game.hero_detail_label.text.contains("Тим"), "ui: detail panel shows reserve hero")
	var selected_card := game.collection_container.get_child(5) as Button
	var party_card := game.collection_container.get_child(0) as Button
	var party_list_card := game.hero_container.get_child(0) as Button
	_check(selected_card.modulate == GameView.HERO_CARD_SELECTED_COLOR, "ui: reserve card highlighted")
	_check(party_card.modulate == GameView.HERO_CARD_DEFAULT_COLOR and party_list_card.modulate == GameView.HERO_CARD_DEFAULT_COLOR, "ui: party cards not highlighted for reserve selection")
	_check(game.buy_button.disabled and game.sell_button.disabled and game.transfer_button.disabled, "ui: inventory actions disabled for reserve hero")
	_check(game.praise_button.disabled and game.reprimand_button.disabled and game.rest_button.disabled, "ui: commander actions disabled for reserve hero")
	_check(game.promote_button.disabled, "ui: promote disabled while party is full")
	_check(game.demote_button.disabled, "ui: demote disabled for reserve hero")
	# --- Отказ при полном отряде (команда) ------------------------------------
	game.log_box.clear()
	game.input_adapter.send_command(InputAdapter.CMD_PROMOTE_RESERVE)
	await process_frame
	var full_log: String = game.log_box.get_parsed_text()
	_check(full_log.contains("Не удалось взять героя в отряд: отряд заполнен (не больше 4 героев)"), "ui: promote on full party logs failure")
	_check(game.heroes.size() == 4 and game.session.reserve.size() == 2, "ui: failed promote changes nothing")
	# Q на герое резерва — отказ без изменений.
	game.log_box.clear()
	game.input_adapter.send_command(InputAdapter.CMD_DEMOTE_PARTY)
	await process_frame
	_check(game.log_box.get_parsed_text().contains("Не удалось перевести героя в резерв: герой уже в резерве"), "ui: demote on reserve hero logs failure")
	_check(_hero_ids(game.heroes) == ["h001", "h002", "h003", "h004"] and _hero_ids(game.session.reserve) == ["h005", "g101"], "ui: failed demote changes nothing")
	# --- id героя с пробелами (после нормализации сейва trim): выбор работает --
	(game.session.reserve[1] as Dictionary)["id"] = " g101 "
	game._refresh_ui()
	await process_frame
	(game.collection_container.get_child(5) as Button).pressed.emit()
	await process_frame
	_check(game.selected_hero_id == "g101", "ui: padded reserve id selected via trimmed card id")
	_check(game.hero_detail_label.text.contains("Тим"), "ui: padded reserve id resolves to hero detail")
	_check(game.promote_button.disabled, "ui: promote still disabled for padded reserve id while party full")
	(game.session.reserve[1] as Dictionary)["id"] = "g101"
	game._refresh_ui()
	await process_frame
	# --- Выбор героя отряда и перевод в резерв --------------------------------
	(game.hero_container.get_child(3) as Button).pressed.emit()
	await process_frame
	_check(game.selected_hero_id == "h004", "ui: party card selects party hero (slot 4)")
	_check(not game.demote_button.disabled and game.promote_button.disabled, "ui: roster buttons for selected party hero")
	_check(not game.buy_button.disabled and not game.praise_button.disabled, "ui: party actions enabled again for party hero")
	# E на герое отряда — отказ без изменений.
	game.log_box.clear()
	game.input_adapter.send_command(InputAdapter.CMD_PROMOTE_RESERVE)
	await process_frame
	_check(game.log_box.get_parsed_text().contains("Не удалось взять героя в отряд: герой уже в отряде"), "ui: promote on party hero logs failure")
	_check(_hero_ids(game.heroes) == ["h001", "h002", "h003", "h004"], "ui: failed promote on party hero changes nothing")
	game.log_box.clear()
	game.demote_button.pressed.emit()
	await process_frame
	var demote_log: String = game.log_box.get_parsed_text()
	_check(demote_log.contains("Герой «Мира»: отряд → резерв (в резерве 3)."), "ui: demote line logged")
	_check(demote_log.contains("Прогресс сохранён."), "ui: demote autosaved")
	_check(_hero_ids(game.heroes) == ["h001", "h002", "h003"], "ui: party shrinks after demote")
	_check(_hero_ids(game.session.reserve) == ["h005", "g101", "h004"], "ui: hero appended to reserve")
	_check(game.selected_hero_id == "h004", "ui: selection stays on demoted hero")
	_check(game.hero_detail_label.text.contains("Мира"), "ui: detail panel shows demoted hero")
	_check(game.collection_summary_label.text == "В отряде: 3 / 4   •   В резерве: 3 / 21   •   Всего героев: 6", "ui: summary after demote (got '%s')" % game.collection_summary_label.text)
	var demoted_card := game.collection_container.get_child(5) as Button
	_check(demoted_card != null and demoted_card.text.contains("Мира") and demoted_card.text.contains("Резерв · 3") and demoted_card.modulate == GameView.HERO_CARD_SELECTED_COLOR, "ui: demoted card rendered at reserve slot 3 and highlighted")
	_check(not game.promote_button.disabled and game.demote_button.disabled, "ui: promote enabled for demoted reserve hero, demote disabled")
	_check(game.buy_button.disabled and game.praise_button.disabled, "ui: party actions disabled for reserve hero after demote")
	var saved_after_demote: Dictionary = _load_saved()
	_check(_hero_ids(saved_after_demote.get("heroes", [])) == ["h001", "h002", "h003"], "ui: demoted party saved")
	_check(_hero_ids(saved_after_demote.get("reserve", [])) == ["h005", "g101", "h004"], "ui: reserve saved after demote")
	# --- Возврат в отряд (свободный слот) --------------------------------------
	game.log_box.clear()
	game.promote_button.pressed.emit()
	await process_frame
	var promote_log: String = game.log_box.get_parsed_text()
	_check(promote_log.contains("Герой «Мира»: резерв → отряд (место 4)."), "ui: promote line logged")
	_check(promote_log.contains("Прогресс сохранён."), "ui: promote autosaved")
	_check(_hero_ids(game.heroes) == ["h001", "h002", "h003", "h004"], "ui: hero appended back to party")
	_check(_hero_ids(game.session.reserve) == ["h005", "g101"], "ui: reserve shrinks after promote")
	_check(game.selected_hero_id == "h004" and not game.demote_button.disabled and game.promote_button.disabled, "ui: roster buttons after promote")
	_check(not game.buy_button.disabled and not game.praise_button.disabled, "ui: party actions enabled for promoted hero")
	_check(game.collection_summary_label.text == "В отряде: 4 / 4   •   В резерве: 2 / 21   •   Всего героев: 6", "ui: summary after promote (got '%s')" % game.collection_summary_label.text)
	var saved_after_promote: Dictionary = _load_saved()
	_check(_hero_ids(saved_after_promote.get("heroes", [])) == ["h001", "h002", "h003", "h004"], "ui: promoted party saved")
	_check(_hero_ids(saved_after_promote.get("reserve", [])) == ["h005", "g101"], "ui: reserve saved after promote")
	# --- Клавиши Q (в резерв) и E (в отряд) -----------------------------------
	game.log_box.clear()
	game._unhandled_input(_make_key(KEY_Q))
	await process_frame
	var key_demote_log: String = game.log_box.get_parsed_text()
	_check(key_demote_log.contains("Герой «Мира»: отряд → резерв (в резерве 3)."), "ui: Q key demotes selected party hero")
	_check(_hero_ids(game.heroes) == ["h001", "h002", "h003"], "ui: Q key changed party")
	game.log_box.clear()
	game._unhandled_input(_make_key(KEY_E))
	await process_frame
	var key_promote_log: String = game.log_box.get_parsed_text()
	_check(key_promote_log.contains("Герой «Мира»: резерв → отряд (место 4)."), "ui: E key promotes selected reserve hero")
	_check(_hero_ids(game.heroes) == ["h001", "h002", "h003", "h004"], "ui: E key restored party")
	# --- Обмен через сессию отражается в коллекции -----------------------------
	var swap_result: Dictionary = game.session.swap_reserve_and_party("g101", "h001")
	_check(bool(swap_result.get("ok", false)), "ui: session swap ok")
	game._refresh_ui()
	await process_frame
	_check(_hero_ids(game.heroes) == ["g101", "h002", "h003", "h004"], "ui: party after swap")
	_check(_hero_ids(game.session.reserve) == ["h005", "h001"], "ui: reserve after swap")
	var swapped_party_card := game.collection_container.get_child(0) as Button
	var swapped_reserve_card := game.collection_container.get_child(5) as Button
	_check(swapped_party_card.text.contains("Тим") and swapped_party_card.text.contains("Отряд · место 1"), "ui: swapped reserve hero shown in party slot 1")
	_check(swapped_reserve_card.text.contains("Рейн") and swapped_reserve_card.text.contains("Резерв · 2"), "ui: swapped party hero shown in reserve slot 2")
	# --- Блокировка в бою ------------------------------------------------------
	game.battle_running = true
	game._refresh_controls()
	_check(game.promote_button.disabled and game.demote_button.disabled, "ui: roster buttons disabled during battle")
	var before_battle := JSON.stringify({"heroes": game.session.heroes, "reserve": game.session.reserve})
	game._on_promote_reserve()
	game._on_demote_party()
	game.input_adapter.send_command(InputAdapter.CMD_DEMOTE_PARTY)
	await process_frame
	_check(JSON.stringify({"heroes": game.session.heroes, "reserve": game.session.reserve}) == before_battle, "ui: roster commands ignored during battle")
	game.battle_running = false
	game._refresh_controls()
	await process_frame
	_check(not game.demote_button.disabled and game.promote_button.disabled, "ui: roster buttons restore after battle (selected party hero)")
	# Состав боя после смены состава: в бой идут только герои отряда (в порядке слотов).
	var battle_after_swap = Battle.new(1)
	battle_after_swap.setup(game.session.heroes, game.floor_number, game.battle_rules, game.session.get_rpg_catalogs())
	_check(_hero_ids(battle_after_swap.party) == ["g101", "h002", "h003", "h004"], "ui: battle setup uses updated party composition")
	_check(not _hero_ids(battle_after_swap.party).has("h001"), "ui: reserve hero is not included in battle")
	# --- Перезагрузка сцены с существующим сейвом ------------------------------
	_check(game.session.save_progress(), "ui: save succeeds before scene reload")
	game.queue_free()
	await process_frame
	var reloaded = scene.instantiate()
	reloaded.save_manager.save_path = SAVE_PATH
	reloaded.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	reloaded.start_tutorial_on_new_game = false
	reloaded.upgrade_legacy_save_on_start = false
	root.add_child(reloaded)
	await process_frame
	_check(_hero_ids(reloaded.heroes) == ["g101", "h002", "h003", "h004"], "reload: party restored")
	_check(_hero_ids(reloaded.session.reserve) == ["h005", "h001"], "reload: reserve restored")
	_check(reloaded.collection_container.get_child_count() == 6, "reload: collection shows four party and two reserve heroes")
	_check(reloaded.collection_summary_label.text == "В отряде: 4 / 4   •   В резерве: 2 / 21   •   Всего героев: 6", "reload: collection summary restored")
	_check((reloaded.collection_container.get_child(0) as Button).text.contains("Тим") and (reloaded.collection_container.get_child(5) as Button).text.contains("Рейн"), "reload: collection cards show restored order")
	# Граничные disabled-состояния: полный резерв (20) и последний герой отряда (1).
	(reloaded.hero_container.get_child(1) as Button).pressed.emit()
	await process_frame
	_check(not reloaded.demote_button.disabled, "ui: demote enabled before reserve fill")
	var saved_reserve_snapshot: String = JSON.stringify(reloaded.session.reserve)
	for index in range(19):
		reloaded.session.reserve.append({"id": "r%02d" % index})
	reloaded._refresh_controls()
	_check(reloaded.demote_button.disabled, "ui: demote disabled when reserve is full (21)")
	reloaded.session.reserve.clear()
	for hero in (JSON.parse_string(saved_reserve_snapshot) as Array):
		reloaded.session.reserve.append(hero)
	reloaded._refresh_controls()
	_check(not reloaded.demote_button.disabled, "ui: demote enabled after reserve restored")
	var saved_heroes_snapshot: String = JSON.stringify(reloaded.session.heroes)
	var single_hero: Dictionary = (reloaded.session.heroes[1] as Dictionary).duplicate(true)
	reloaded.session.heroes.clear()
	reloaded.session.heroes.append(single_hero)
	reloaded.selected_hero_id = "h002"
	reloaded._refresh_ui()
	_check(reloaded.demote_button.disabled, "ui: demote disabled for the last hero in party")
	reloaded.session.heroes.clear()
	for hero in (JSON.parse_string(saved_heroes_snapshot) as Array):
		reloaded.session.heroes.append(hero)
	reloaded._refresh_ui()
	await process_frame
	reloaded.queue_free()
	await process_frame

func _test_solo_ui() -> void:
	_cleanup()
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "solo ui: main scene loads")
	if scene == null:
		return
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	game.session.new_game_seed = 424242
	root.add_child(game)
	await process_frame
	_check(game.session.heroes.size() == 1 and game.session.solo_start, "solo ui: new game has one generated hero")
	_check(game.session.is_guild_locked(), "solo ui: guild locked on new game")
	var starter_id := String(game.session.heroes[0].get("id", "")) if not game.session.heroes.is_empty() else ""
	_check(game.collection_container.get_child_count() == 1, "solo ui: collection shows single hero")
	_check(game.hero_container.get_child_count() == 1, "solo ui: hero list shows single hero")
	_check(game.collection_summary_label.text == "В отряде: 1 / 4   •   В резерве: 0 / 21   •   Всего героев: 1", "solo ui: collection summary (got '%s')" % game.collection_summary_label.text)
	_check(game.selected_hero_id == starter_id, "solo ui: starter selected by default")
	_check(game.promote_button.disabled and game.promote_button.text == "Взять в отряд (после этажа 5)", "solo ui: promote disabled with lock caption (%s)" % game.promote_button.text)
	_check(game.promote_button.tooltip_text == "Откроется после этажа 5", "solo ui: promote tooltip explains lock")
	_check(game.demote_button.disabled and game.demote_button.text == "В резерв (после этажа 5)", "solo ui: demote disabled with lock caption (%s)" % game.demote_button.text)
	_check(game.demote_button.tooltip_text == "Откроется после этажа 5", "solo ui: demote tooltip explains lock")
	_check(game.buy_button.disabled == false and game.praise_button.disabled == false, "solo ui: party actions available for starter in party")
	# Команды состава закрыты гильдией и не меняют состояние.
	var before := JSON.stringify({"heroes": game.session.heroes, "reserve": game.session.reserve})
	game.log_box.clear()
	game.input_adapter.send_command(InputAdapter.CMD_PROMOTE_RESERVE)
	await process_frame
	_check(game.log_box.get_parsed_text().contains("Не удалось взять героя в отряд: сначала пройдите сольные этажи"), "solo ui: promote command logs guild_locked reason")
	game.log_box.clear()
	game.input_adapter.send_command(InputAdapter.CMD_DEMOTE_PARTY)
	await process_frame
	_check(game.log_box.get_parsed_text().contains("Не удалось перевести героя в резерв: сначала пройдите сольные этажи"), "solo ui: demote command logs guild_locked reason")
	_check(JSON.stringify({"heroes": game.session.heroes, "reserve": game.session.reserve}) == before, "solo ui: locked roster commands change nothing")
	game.queue_free()
	await process_frame
