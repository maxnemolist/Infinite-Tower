extends SceneTree
## Этап N2: экран «Герой» — коллекция, карточка выбранного (портрет/иконка/
## авторский full_art/витрина HeroShowcase), Магнус и его ассеты, личность/
## характеристики/экипировка (через существующие форматтеры), выбор героя,
## legacy-герой без авторского комплекта не ломает экран, compact 800×450.

const TEST_DIR := "user://hero_screen_tests"
const SAVE_PATH := "user://hero_screen_tests/save.json"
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
	await _test_hero_screen_wide()
	_cleanup()
	await _test_hero_screen_compact()
	_cleanup()
	print("\nHero screen tests: %d passed, %d failed" % [_passed, _failed])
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

func _spawn_game(viewport_size: Vector2i) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	game.upgrade_legacy_save_on_start = false
	# Этап N3a: экран героя проверяется в хабе (обучение уже пройдено).
	game.start_tutorial_on_new_game = false
	game.session.new_game_seed = NEW_GAME_SEED
	viewport.add_child(game)
	await process_frame
	await process_frame
	game.session.tutorial_done = true
	game._refresh_ui()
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

func _find_label(node: Node, target_name: String) -> Label:
	if node is Label and node.name == target_name:
		return node as Label
	for child in node.get_children():
		var found := _find_label(child, target_name)
		if found != null:
			return found
	return null

func _test_hero_screen_wide() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720))
	var game = spawned["game"]
	var view = game.view
	var shell = view.hub_shell
	# Стартовая игра — Магнус, выбран по умолчанию.
	_check(game.heroes.size() == 1 and String(game.heroes[0].get("id", "")) == "magnus", "wide: starter hero is Magnus")
	shell.nav_buttons["hero"].pressed.emit()
	await process_frame
	_check(shell.current_screen() == "hero", "wide: hero screen opens from nav (%s)" % shell.current_screen())
	_check(shell._hero_collection_row != null and shell._hero_collection_row.get_child_count() == 1, "wide: collection list shows 1 hero")
	var card_button: Button = shell._hero_collection_row.get_child(0) as Button
	_check(card_button != null and card_button.name == "HeroCard_magnus", "wide: Magnus collection card present (%s)" % (card_button.name if card_button != null else "null"))
	if card_button != null:
		_check(card_button.text.contains("Магнус") and card_button.text.contains("В отряде"), "wide: collection card text has name/location (%s)" % card_button.text)
		_check(card_button.custom_minimum_size.y >= 48.0 and card_button.focus_mode == Control.FOCUS_NONE, "wide: collection card touch-friendly")
		var expected_portrait: Texture2D = view.hero_portrait_texture("magnus", String(game.heroes[0].get("class", "")), String(game.heroes[0].get("rarity", "")))
		_check(expected_portrait != null and card_button.icon != null and is_same(card_button.icon, expected_portrait), "wide: card icon uses Magnus authored portrait")
		_check(card_button.icon != null and card_button.icon.get_size() == Vector2(64, 64), "wide: Magnus portrait 64×64 (%s)" % (str(card_button.icon.get_size()) if card_button.icon != null else "null"))
	# Карточка выбранного.
	var detail_panel: Node = shell._hero_selected_box
	_check(detail_panel != null, "wide: selected hero card present")
	var name_label := _find_label(shell, "HeroDetailName")
	var meta_label := _find_label(shell, "HeroDetailMeta")
	var stats_label := _find_label(shell, "HeroDetailStats")
	var detail_text := _find_label(shell, "HeroDetailText")
	_check(name_label != null and name_label.text.contains("Магнус"), "wide: selected name (%s)" % (name_label.text if name_label != null else "null"))
	_check(meta_label != null and meta_label.text.contains("SSR") and meta_label.text.contains("5★") and meta_label.text.contains("Паладин"), "wide: meta has rarity/stars/class (%s)" % (meta_label.text if meta_label != null else "null"))
	_check(meta_label != null and meta_label.text.contains("Ур. 1"), "wide: meta has level (%s)" % (meta_label.text if meta_label != null else "null"))
	var hero: Dictionary = game.heroes[0]
	var expected_stats := "HP %d/%d · АТК %d · ЗАЩ %d" % [int(hero.get("hp", 0)), int(hero.get("max_hp", 0)), int(hero.get("attack", 0)), int(hero.get("defense", 0))]
	_check(stats_label != null and stats_label.text == expected_stats, "wide: stats line HP/ATK/DEF (%s vs %s)" % [stats_label.text if stats_label != null else "null", expected_stats])
	_check(detail_text != null and detail_text.text.contains("Магнус"), "wide: detail text includes life/profile (%s)" % (detail_text.text.substr(0, 60) if detail_text != null else "null"))
	_check(detail_text != null and detail_text.text.contains("RPG-профиль") and detail_text.text.contains("Народ:") and detail_text.text.contains("Класс:"), "wide: detail text includes RPG profile (race/class/equipment)")
	_check(detail_text != null and detail_text.text.contains("Экипировка") and detail_text.text.contains("Инвентарь"), "wide: detail text includes equipment/inventory")
	_check(detail_text != null and detail_text.text.contains("Сильные стороны"), "wide: detail text includes personality (strengths)")
	# Авторский полный арт — в витрине HeroShowcase.
	var showcase = shell._hero_showcase
	_check(showcase != null, "wide: inline HeroShowcase created")
	if showcase != null:
		_check(showcase.has_hero() and showcase.current_hero_id() == "magnus", "wide: showcase shows Magnus (%s)" % showcase.current_hero_id())
		_check(showcase.full_art_texture() != null and showcase.full_art_texture().get_size().x >= 128, "wide: showcase loaded authored full_art (%s)" % (str(showcase.full_art_texture().get_size()) if showcase.full_art_texture() != null else "null"))
		_check(showcase.card_texture() != null and showcase.icon_texture() != null, "wide: showcase has card and icon textures")
		_check(showcase.animation_buttons_count() >= 6, "wide: showcase has animation buttons (%d)" % showcase.animation_buttons_count())
		_check(showcase.is_visible_in_tree(), "wide: showcase visible in hero screen")
	# Витрина-оверлей legacy тоже доступна по кнопке (кнопка витрины в legacy-меню).
	_check(view.hero_showcase != null, "wide: legacy showcase overlay still exists")
	# Добавляем legacy-героя в резерв и выбираем его — карточка работает без authored-комплекта.
	game.session.reserve.append({
		"id": "legacy_test_1", "name": "Старый Рейн", "class": "Воин", "rarity": "R",
		"level": 3, "hp": 90, "max_hp": 120, "attack": 19, "defense": 7, "alive": true, "xp": 40
	})
	game._refresh_ui()
	# Перерисуем экран героя после обновления данных.
	_check(shell.current_screen() == "hero", "wide: hero screen remains open after refresh")
	var legacy_card: Button = shell._hero_collection_row.get_child(1) as Button if shell._hero_collection_row != null and shell._hero_collection_row.get_child_count() > 1 else null
	_check(legacy_card != null and legacy_card.name == "HeroCard_legacy_test_1", "wide: legacy hero card appears in collection")
	if legacy_card != null:
		legacy_card.pressed.emit()
		await process_frame
		var legacy_name := _find_label(shell, "HeroDetailName")
		var legacy_meta := _find_label(shell, "HeroDetailMeta")
		_check(legacy_name != null and legacy_name.text.contains("Старый Рейн"), "wide: selecting legacy hero updates card (%s)" % (legacy_name.text if legacy_name != null else "null"))
		_check(legacy_meta != null and legacy_meta.text.contains("Резерв"), "wide: legacy meta shows reserve location (%s)" % (legacy_meta.text if legacy_meta != null else "null"))
		_check(shell._hero_showcase != null and not shell._hero_showcase.has_hero(), "wide: legacy hero showcase shows empty state (no authored pack)")
		_check(shell._hero_showcase != null and shell._hero_showcase.empty_label_visible(), "wide: legacy showcase empty label visible")
	# Возврат к Магнусу.
	shell._hero_collection_row.get_child(0).pressed.emit()
	await process_frame
	_check(game.selected_hero_id == "magnus" and shell._hero_showcase.has_hero(), "wide: selecting Magnus again restores showcase")
	var back_button: Button = shell._screen_back_button
	_check(back_button != null and back_button.size.y >= 48.0, "wide: back button touch-friendly")
	back_button.pressed.emit()
	await process_frame
	_check(shell.current_screen() == "" and view.is_world_visible(), "wide: back returns to hub")
	await _free_game(spawned)

func _test_hero_screen_compact() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(800, 450))
	var game = spawned["game"]
	var view = game.view
	var shell = view.hub_shell
	shell.nav_buttons["hero"].pressed.emit()
	await process_frame
	await process_frame
	_check(shell.current_screen() == "hero", "compact: hero screen opens at 800×450")
	var screen_rect: Rect2 = shell._screen_root.get_global_rect()
	_check(screen_rect.size.x <= 800.0 and screen_rect.size.y <= 450.0, "compact: hero screen fits viewport (%.1f×%.1f)" % [screen_rect.size.x, screen_rect.size.y])
	_check(view.layout_mode == "compact", "compact: layout mode compact")
	var name_label := _find_label(shell, "HeroDetailName")
	_check(name_label != null and name_label.text.contains("Магнус"), "compact: detail card shows Magnus")
	_check(shell._hero_showcase != null and shell._hero_showcase.has_hero() and shell._hero_showcase.full_art_texture() != null, "compact: showcase with Magnus full_art rendered")
	var card_button: Button = shell._hero_collection_row.get_child(0) as Button if shell._hero_collection_row != null and shell._hero_collection_row.get_child_count() > 0 else null
	_check(card_button != null and card_button.size.y >= 48.0 and card_button.custom_minimum_size.x <= 800.0, "compact: collection card touch-friendly and fits")
	await _free_game(spawned)
