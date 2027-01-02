extends SceneTree
## Этап N2: Party Settings «Отряд» на 4 героя (лидер + 3 спутника):
## лимит активного отряда 4 (SaveManager/GameSession/UI), 4 слота в экране,
## promote/demote/swap, отказ при полном отряде/резерве показывается в UI и
## журнале, сохранение старого 5-геройного сейва без потери героев
## (5-й герой автоматически в резерве; резерв увеличен до 21), touch/клик.

const SaveManager = preload("res://scripts/core/save_manager.gd")
const GameSession = preload("res://scripts/application/game_session.gd")

const TEST_DIR := "user://party_settings_tests"
const SAVE_UI := "user://party_settings_tests/ui.json"
const SAVE_MIGRATION := "user://party_settings_tests/legacy5.json"
const NEW_GAME_SEED := 424242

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
	_cleanup()
	_test_limits_constants()
	_test_session_roster_invariants()
	_test_legacy_five_hero_save_migration()
	_cleanup()
	await _test_party_screen_ui()
	_cleanup()
	print("\nParty settings tests: %d passed, %d failed" % [_passed, _failed])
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

func _make_hero(hero_id: String, hero_name: String = "") -> Dictionary:
	return {
		"id": hero_id,
		"name": hero_name if not hero_name.is_empty() else "Герой %s" % hero_id,
		"class": "class_fighter",
		"rarity": "SR",
		"level": 1,
		"hp": 100, "max_hp": 100, "attack": 18, "defense": 6, "alive": true, "xp": 0
	}

func _write_v2_save(path: String, party_count: int, reserve_count: int) -> void:
	var heroes: Array = []
	for index in range(party_count):
		heroes.append(_make_hero("h%03d" % (index + 1)))
	var reserve: Array = []
	for index in range(reserve_count):
		reserve.append(_make_hero("r%03d" % (index + 1)))
	var payload := {
		"version": 1,
		"schema_version": 2,
		"profile_id": "local-profile",
		"revision": 1,
		"base_revision": 0,
		"client_id": "local-client",
		"operation_id": "op-party-test",
		"updated_at": "2026-01-01 00:00:00",
		"heroes": heroes,
		"reserve": reserve,
		"floor": 6,
		"gold": 100,
		"guild_time": 0,
		"starter_seed": 0,
		"solo_start": false
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(payload))
	file.close()

func _test_limits_constants() -> void:
	_check(SaveManager.MAX_PARTY_SIZE == 4, "limits: MAX_PARTY_SIZE == 4 (%d)" % SaveManager.MAX_PARTY_SIZE)
	_check(SaveManager.MAX_RESERVE_SIZE == 21, "limits: MAX_RESERVE_SIZE == 21 (holds old 5+20 = 25 as 4+21) (%d)" % SaveManager.MAX_RESERVE_SIZE)
	_check(SaveManager.MAX_PARTY_SIZE + SaveManager.MAX_RESERVE_SIZE >= 5 + 20, "limits: old full roster 5+20 fits without loss")

func _test_session_roster_invariants() -> void:
	var path := TEST_DIR + "/invariants.json"
	var session = GameSession.new(path)
	session.new_game_seed = NEW_GAME_SEED
	session.load_or_create(false)
	session.solo_start = false
	_check(session.heroes.size() == 1 and String(session.heroes[0].get("id", "")) == "magnus", "session: single starter magnus")
	_check(not session.is_guild_locked(), "session: guild unlocked for roster ops")
	for index in range(6):
		session.reserve.append(_make_hero("r%03d" % (index + 1)))
	# Заполняем отряд до 4 (Магнус + 3 из резерва).
	for index in range(3):
		var promoted: Dictionary = session.promote_reserve_hero("r%03d" % (index + 1))
		_check(bool(promoted.get("ok", false)) and int(promoted.get("party_size", 0)) == index + 2, "session: promote r%03d ok (party %d)" % [index + 1, int(promoted.get("party_size", 0))])
	_check(session.heroes.size() == SaveManager.MAX_PARTY_SIZE and session.reserve.size() == 3, "session: party at limit 4, reserve 3")
	var full_refused: Dictionary = session.promote_reserve_hero("r004")
	_check(not bool(full_refused.get("ok", true)) and String(full_refused.get("reason", "")) == "party_full", "session: promote into full 4-slot party refused (%s)" % String(full_refused.get("reason", "")))
	_check(session.heroes.size() == 4 and session.reserve.size() == 3, "session: party_full refusal keeps sizes")
	# Swap: r004 ↔ r001 (в отряде) — размеры не меняются, слот сохраняется.
	var swap: Dictionary = session.swap_reserve_and_party("r004", "r001")
	_check(bool(swap.get("ok", false)) and int(swap.get("party_size", 0)) == 4 and int(swap.get("reserve_size", 0)) == 3, "session: swap ok, sizes unchanged")
	_check(String(session.heroes[1].get("id", "")) == "r004", "session: swap put reserve hero into same party slot")
	_check(String(session.reserve[0].get("id", "")) == "r001", "session: swap put party hero into same reserve slot")
	# Demote: r004 → резерв.
	var demote: Dictionary = session.demote_party_hero("r004")
	_check(bool(demote.get("ok", false)) and int(demote.get("party_size", 0)) == 3 and int(demote.get("reserve_size", 0)) == 4, "session: demote ok (3 party, 4 reserve)")
	# Демоут до одного героя; последнего снять нельзя.
	session.demote_party_hero("r002")
	session.demote_party_hero("r003")
	_check(session.heroes.size() == 1, "session: party reduced to leader (1)")
	var too_small: Dictionary = session.demote_party_hero("magnus")
	_check(not bool(too_small.get("ok", true)) and String(too_small.get("reason", "")) == "party_too_small", "session: demote last hero refused (party_too_small)")
	# Полный резерв: demote отклоняется reserve_full.
	while session.reserve.size() < SaveManager.MAX_RESERVE_SIZE:
		session.reserve.append(_make_hero("x%03d" % session.reserve.size()))
	session.heroes.append(_make_hero("p002"))
	var reserve_full: Dictionary = session.demote_party_hero("p002")
	_check(not bool(reserve_full.get("ok", true)) and String(reserve_full.get("reason", "")) == "reserve_full", "session: demote into full reserve refused (reserve_full)")
	_check(session.heroes.size() == 2 and session.reserve.size() == SaveManager.MAX_RESERVE_SIZE, "session: reserve_full refusal keeps sizes")

func _test_legacy_five_hero_save_migration() -> void:
	# 1) 5 героев в отряде + 20 в резерве (старый максимум 25) → 4 + 21 без потерь.
	_write_v2_save(SAVE_MIGRATION, 5, 20)
	var session = GameSession.new(SAVE_MIGRATION)
	session.load_or_create(false)
	_check(session.heroes.size() == 4, "migration: party reduced to 4 (%d)" % session.heroes.size())
	_check(session.reserve.size() == 21, "migration: reserve is 21 (20 old + moved 5th) (%d)" % session.reserve.size())
	var ids := {}
	for hero in session.heroes:
		ids[String(hero.get("id", ""))] = true
	for hero in session.reserve:
		ids[String(hero.get("id", ""))] = true
	_check(ids.size() == 25, "migration: all 25 heroes preserved (unique ids %d)" % ids.size())
	for index in range(1, 6):
		_check(ids.has("h%03d" % index), "migration: legacy party hero h%03d preserved" % index)
	_check(String(session.heroes[3].get("id", "")) == "h004", "migration: first 4 party slots keep order (h004 in slot 4)")
	_check(String(session.reserve[20].get("id", "")) == "h005", "migration: 5th hero moved to reserve (h005) (%s)" % String(session.reserve[session.reserve.size() - 1].get("id", "")))
	# Повторное сохранение и загрузка: валидно, без дальнейших переносов.
	_check(session.save_progress(), "migration: migrated roster saves")
	var reloaded = GameSession.new(SAVE_MIGRATION)
	reloaded.load_or_create(false)
	_check(reloaded.heroes.size() == 4 and reloaded.reserve.size() == 21, "migration: reload keeps 4+21")
	var saved_root: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_MIGRATION))
	var saved_heroes_count := 0
	var saved_reserve_count := 0
	if typeof(saved_root) == TYPE_DICTIONARY:
		saved_heroes_count = ((saved_root as Dictionary).get("heroes", []) as Array).size()
		saved_reserve_count = ((saved_root as Dictionary).get("reserve", []) as Array).size()
	_check(saved_heroes_count == 4 and saved_reserve_count == 21, "migration: saved file contains 4 heroes + 21 reserve (%d+%d)" % [saved_heroes_count, saved_reserve_count])
	# 2) 5 героев без резерва → 4 + 1.
	var path_small := TEST_DIR + "/legacy5_small.json"
	_write_v2_save(path_small, 5, 0)
	var small = GameSession.new(path_small)
	small.load_or_create(false)
	_check(small.heroes.size() == 4 and small.reserve.size() == 1 and String(small.reserve[0].get("id", "")) == "h005", "migration: 5 heroes alone -> 4 party + 1 reserve")
	# 3) 6 героев в отряде — невалидно (лимит старого формата 5; новая игра не ломается).
	var path_six := TEST_DIR + "/legacy6.json"
	_write_v2_save(path_six, 6, 0)
	var manager = SaveManager.new(path_six)
	var loaded: Dictionary = manager.load_game()
	_check(loaded.is_empty() or not bool(loaded.get("loaded", false)), "migration: 6-hero party save rejected as invalid")
	# 4) SaveManager напрямую: 5 героев → отряд 4, резерв +1.
	var path_direct := TEST_DIR + "/legacy5_direct.json"
	_write_v2_save(path_direct, 5, 0)
	var manager2 = SaveManager.new(path_direct)
	var loaded2: Dictionary = manager2.load_game()
	_check(not loaded2.is_empty() and (loaded2.get("heroes", []) as Array).size() == 4 and (loaded2.get("reserve", []) as Array).size() == 1, "migration: SaveManager load returns 4 heroes + 1 reserve (heroes=%d reserve=%d)" % [(loaded2.get("heroes", []) as Array).size(), (loaded2.get("reserve", []) as Array).size()])

func _spawn_ui() -> Dictionary:
	_cleanup()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_UI
	game.upgrade_legacy_save_on_start = false
	# Этап N3a: Party Settings проверяется в хабе (обучение уже пройдено).
	game.start_tutorial_on_new_game = false
	game.session.new_game_seed = NEW_GAME_SEED
	viewport.add_child(game)
	await process_frame
	await process_frame
	game.session.tutorial_done = true
	game._refresh_ui()
	await process_frame
	return {"viewport": viewport, "game": game}

func _free(game_bundle: Dictionary) -> void:
	var viewport = game_bundle.get("viewport", null)
	var game = game_bundle.get("game", null)
	if game != null and is_instance_valid(game):
		if game.get_parent() != null:
			game.get_parent().remove_child(game)
		game.free()
	if viewport != null and is_instance_valid(viewport):
		viewport.queue_free()
	await process_frame
	await process_frame

func _test_party_screen_ui() -> void:
	var spawned: Dictionary = await _spawn_ui()
	var game = spawned["game"]
	var view = game.view
	var shell = view.hub_shell
	# Открываем гильдию (соло-фаза ещё активна — гильдия закрыта) → сначала
	# проверяем отказы guild_locked в UI, затем «проживаем» сольный этап.
	game.session.solo_start = false
	game._refresh_ui()
	# Добавляем героев в резерв (как после призыва) и обновляем UI.
	var reserve_ids: Array[String] = ["r001", "r002", "r003", "r004"]
	for raw_id in reserve_ids:
		game.session.reserve.append(_make_hero(raw_id))
	game.selected_hero_id = "magnus"
	game._refresh_ui()
	shell.nav_buttons["hero"].pressed.emit()
	await process_frame
	var party_button: Button = null
	for child in shell._screen_extra_row.get_children():
		if child is Button and (child as Button).text.contains("Отряд"):
			party_button = child as Button
			break
	_check(party_button != null, "ui: hero screen exposes Party Settings button")
	if party_button != null:
		party_button.pressed.emit()
		await process_frame
	_check(shell.current_screen() == "party", "ui: party settings screen open (%s)" % shell.current_screen())
	_check(shell._party_summary_label != null and shell._party_summary_label.text.contains("1/4") and shell._party_summary_label.text.contains("4/21"), "ui: summary shows party/reserve limits (%s)" % (shell._party_summary_label.text if shell._party_summary_label != null else "null"))
	# 4 слота отряда отрисованы (1 занят + 3 пустых).
	_check(shell._party_slots_row != null and shell._party_slots_row.get_child_count() == 4, "ui: four party slot cards rendered")
	_check(shell.party_slot_buttons.size() == 1 and shell.party_slot_buttons.has("magnus"), "ui: leader Magnus in slot 1")
	_check(shell.reserve_card_buttons.size() == 4 and shell.reserve_promote_buttons.size() == 4, "ui: reserve cards rendered (4)")
	# Touch-friendly: карточки/кнопки ≥48 по высоте, без focus.
	var magnus_demote: Button = shell.party_demote_buttons.get("magnus", null)
	_check(magnus_demote != null and magnus_demote.disabled, "ui: demote leader disabled (party would be empty)")
	var r001_card: Button = shell.reserve_card_buttons.get("r001", null)
	var r001_promote: Button = shell.reserve_promote_buttons.get("r001", null)
	_check(r001_card != null and r001_promote != null and r001_promote.size.y >= 48.0 and r001_promote.focus_mode == Control.FOCUS_NONE, "ui: reserve promote button touch-friendly ≥48")
	# Клик/тап по карточке резерва выбирает героя.
	r001_card.pressed.emit()
	await process_frame
	_check(game.selected_hero_id == "r001", "ui: tap on reserve card selects hero (%s)" % game.selected_hero_id)
	# «В отряд»: поднимаем 3 героев до лимита 4.
	for raw_id in ["r001", "r002", "r003"]:
		if not shell.reserve_promote_buttons.has(raw_id):
			# после перерисовки ищем карточку и нажимаем
			game._refresh_ui()
		var promote: Button = shell.reserve_promote_buttons.get(raw_id, null)
		_check(promote != null and not promote.disabled, "ui: promote %s enabled" % raw_id)
		if promote != null:
			promote.pressed.emit()
			await process_frame
	_check(game.session.heroes.size() == 4 and game.session.reserve.size() == 1, "ui: party reaches 4 heroes, reserve 1")
	_check(shell.party_slot_buttons.size() == 4, "ui: all four slots filled (%d)" % shell.party_slot_buttons.size())
	# Отряд полон: кнопка «В отряд» у r004 недоступна (disabled), отказ объяснён.
	var promote_r004: Button = shell.reserve_promote_buttons.get("r004", null)
	_check(promote_r004 != null and promote_r004.disabled and promote_r004.text.contains("полон"), "ui: promote disabled for full party with caption (%s)" % (promote_r004.text if promote_r004 != null else "null"))
	# Принудительный вызов действия (как гонка/устаревший UI): отказ показывается в UI и журнале.
	game._on_hub_shell_party_action("promote", "r004", "")
	await process_frame
	_check(game.session.heroes.size() == 4, "ui: refused promote keeps party at 4")
	_check(shell._party_message_label != null and shell._party_message_label.visible and shell._party_message_label.text.contains("Отказ"), "ui: refusal message shown (%s)" % (shell._party_message_label.text if shell._party_message_label != null else "null"))
	_check(game.log_box != null and game.log_box.get_parsed_text().contains("Не удалось изменить состав отряда"), "ui: refusal logged to journal")
	# «В резерв»: снимаем r003 (не лидера) → 3/4, резерв 2.
	game._refresh_ui()
	var demote_r003: Button = shell.party_demote_buttons.get("r003", null)
	_check(demote_r003 != null and not demote_r003.disabled, "ui: demote r003 enabled")
	if demote_r003 != null:
		demote_r003.pressed.emit()
		await process_frame
	_check(game.session.heroes.size() == 3 and game.session.reserve.size() == 2, "ui: demote moves hero to reserve (3/2)")
	_check(shell._party_message_label != null and shell._party_message_label.visible and not shell._party_message_label.text.contains("Отказ"), "ui: success feedback shown (%s)" % (shell._party_message_label.text if shell._party_message_label != null else "null"))
	# «Заменить»: выбираем героя резерва r003, затем «Заменить» на слоте r001.
	shell.reserve_card_buttons["r003"].pressed.emit()
	await process_frame
	var swap_button: Button = shell.party_swap_buttons.get("r001", null)
	_check(swap_button != null and not swap_button.disabled, "ui: swap button enabled with selected reserve hero")
	if swap_button != null:
		swap_button.pressed.emit()
		await process_frame
	_check(game.session.heroes.size() == 3 and game.session.reserve.size() == 2, "ui: swap keeps sizes")
	var party_ids: Array = []
	for hero in game.session.heroes:
		party_ids.append(String(hero.get("id", "")))
	_check(party_ids.has("r003") and not party_ids.has("r001"), "ui: swap replaced r001 with r003 in party (%s)" % str(party_ids))
	# Сортировка резерва переключается кнопкой (по редкости/уровню/имени).
	_check(shell._party_sort_button != null, "ui: sort button present")
	if shell._party_sort_button != null:
		var before_text: String = shell._party_sort_button.text
		shell._party_sort_button.pressed.emit()
		await process_frame
		_check(shell._party_sort_button != null and shell._party_sort_button.text != before_text, "ui: sort mode cycles (%s -> %s)" % [before_text, shell._party_sort_button.text if shell._party_sort_button != null else ""])
	# Состояние состава сохраняется (сейв v3 валиден).
	_check(game.session.save_progress(), "ui: party state saves")
	var saved_root: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_UI))
	var saved_party := 0
	if typeof(saved_root) == TYPE_DICTIONARY:
		saved_party = ((saved_root as Dictionary).get("heroes", []) as Array).size()
	_check(saved_party == 3, "ui: saved party has 3 heroes (%d)" % saved_party)
	await _free(spawned)
