extends SceneTree

## Этап H1: UI-smoke витрины авторского героя в реальной игре (main.tscn):
## новая игра стартует Магнусом, карточки/портрет используют authored identity,
## кнопка «Витрина героя» открывает оверлей с анимациями (idle/attack/skill),
## закрытие работает; legacy-сейв без authored-героев сохраняет fallback и
## блокирует витрину; адаптивные размеры 800x450 / 1280x720 / 1920x1080.

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const TEST_DIR := "user://hero_showcase_tests"
const NEW_SAVE := "user://hero_showcase_tests/new_game.json"
const COMPACT_SAVE := "user://hero_showcase_tests/compact.json"
const WIDE_SAVE := "user://hero_showcase_tests/wide.json"
const FULL_SAVE := "user://hero_showcase_tests/full.json"
const LEGACY_SAVE := "user://hero_showcase_tests/legacy.json"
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
	await _test_new_game_shows_magnus_and_showcase()
	await _test_legacy_save_fallback_and_disabled_showcase()
	await _test_adaptive_sizes_with_showcase()
	_cleanup()
	print("\nHero showcase UI tests: %d passed, %d failed" % [_passed, _failed])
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

func _spawn_game_in_root(save_path: String, seed_value: int):
	_cleanup()
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = save_path
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	if seed_value != 0:
		game.session.new_game_seed = seed_value
	root.add_child(game)
	await process_frame
	await process_frame
	return game

func _spawn_game_in_viewport(viewport_size: Vector2i, save_path: String):
	_cleanup()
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
	game.upgrade_legacy_save_on_start = false
	game.session.new_game_seed = NEW_GAME_SEED
	viewport.add_child(game)
	await process_frame
	await process_frame
	return {"viewport": viewport, "game": game}

func _find_button_by_text(container: Node, caption: String) -> Button:
	for child in container.get_children():
		if child is Button and (child as Button).text == caption:
			return child as Button
	return null

func _test_new_game_shows_magnus_and_showcase() -> void:
	var game = await _spawn_game_in_root(NEW_SAVE, NEW_GAME_SEED)
	_check(game.session.heroes.size() == 1 and String(game.session.heroes[0].get("id", "")) == "magnus", "new game: single authored starter Magnus")
	_check(not (game.session.heroes[0] as Dictionary).has("generation_seed"), "new game: no procedural generation seed on starter")
	_check(game.hero_container.get_child_count() == 1, "ui: one hero card rendered")
	_check(game.view.hero_detail_portrait != null and game.view.hero_detail_portrait.visible and game.view.hero_detail_portrait.texture != null, "ui: hero detail portrait visible")
	if game.view.hero_detail_portrait != null and game.view.hero_detail_portrait.texture != null:
		_check(game.view.hero_detail_portrait.texture.get_size() == Vector2(64, 64), "ui: detail portrait uses authored 64x64 portrait (got %s)" % str(game.view.hero_detail_portrait.texture.get_size()))
	if game.hero_container.get_child_count() >= 1:
		var card = game.hero_container.get_child(0)
		_check(card is Button and card.text.contains("Магнус"), "ui: hero card shows Magnus name (%s)" % card.text)
		_check(card.icon != null and card.icon.get_size() == Vector2(64, 64), "ui: hero card icon uses authored portrait")
	if game.collection_container.get_child_count() >= 1:
		var collection_card = game.collection_container.get_child(0)
		_check(collection_card is Button and collection_card.icon != null and collection_card.icon.get_size() == Vector2(64, 64), "ui: collection card icon uses authored portrait")
	_check(game.hero_detail_label.text.contains("Магнус"), "ui: hero panel text shows Magnus")
	_check(game.view.showcase_button != null, "ui: showcase button exists")
	_check(not game.view.showcase_button.disabled, "ui: showcase button enabled for authored Magnus")
	_check(not game.view.is_showcase_visible(), "ui: showcase hidden by default")
	# Открываем витрину кнопкой.
	game.view.showcase_button.pressed.emit()
	await process_frame
	_check(game.view.is_showcase_visible(), "ui: showcase opens by button")
	var showcase = game.view.hero_showcase
	_check(showcase != null and showcase.has_hero(), "ui: showcase shows authored hero")
	_check(showcase.current_animation() == "idle", "ui: showcase starts idle animation")
	_check(showcase.available_animations() == ["idle", "walk", "attack", "skill", "hurt", "death"], "ui: showcase lists six animations")
	_check(showcase.animation_buttons_count() == 6, "ui: showcase has six animation buttons")
	_check(showcase.uses_nearest_filter(), "ui: showcase uses nearest filtering")
	var card_texture: Texture2D = showcase.card_texture()
	var full_art_texture: Texture2D = showcase.full_art_texture()
	var icon_texture: Texture2D = showcase.icon_texture()
	var sprite_texture: Texture2D = showcase.sprite_texture()
	_check(card_texture != null and card_texture.get_size() == Vector2(96, 128), "ui: showcase card 96x128")
	_check(full_art_texture != null and full_art_texture.get_size() == Vector2(480, 519), "ui: showcase full_art 480x519 from owner concept (got %s)" % (str(full_art_texture.get_size()) if full_art_texture != null else "null"))
	_check(icon_texture != null and icon_texture.get_size() == Vector2(24, 24), "ui: showcase icon 24x24")
	_check(sprite_texture != null and sprite_texture.get_size() == Vector2(48, 48), "ui: showcase sprite frame 48x48")
	_check(showcase._full_art_rect.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED, "ui: full art displayed fit-with-aspect (no distortion)")
	_check(showcase._full_art_rect.custom_minimum_size == Vector2(192, 208), "ui: full art display box 192x208 (%s)" % str(showcase._full_art_rect.custom_minimum_size))
	_check(showcase._title_label.text.contains("5★") and showcase._title_label.text.contains("Паладин") and showcase._title_label.text.contains("Свет"), "ui: showcase title shows paladin 5-star light (%s)" % showcase._title_label.text)
	# Проигрывание анимаций через кнопки витрины и детерминированный advance.
	var events: Array = []
	showcase.event_triggered.connect(func(animation: String, event: Dictionary) -> void:
		events.append("%s:%s@%d" % [animation, String(event.get("type", "")), int(event.get("frame", -1))])
	)
	var attack_button := _find_button_by_text(showcase._animations_row, "Атака")
	_check(attack_button != null, "ui: attack animation button exists")
	if attack_button != null:
		attack_button.pressed.emit()
		_check(showcase.current_animation() == "attack" and showcase.current_frame() == 0, "ui: attack button switches animation")
		showcase.advance(1.0 / 12.0)
		showcase.advance(1.0 / 12.0)
		_check(showcase.current_frame() == 2, "ui: attack reaches frame 2")
		_check(events == ["attack:hit@2"], "ui: attack hit event emitted (%s)" % str(events))
		showcase.advance(1.0)
		_check(showcase.is_finished() and showcase.current_frame() == 4, "ui: attack animation completes and holds last frame")
	var skill_button := _find_button_by_text(showcase._animations_row, "Навык")
	_check(skill_button != null, "ui: skill animation button exists")
	if skill_button != null:
		events.clear()
		skill_button.pressed.emit()
		showcase.advance(0.4)
		_check(showcase.current_animation() == "skill" and showcase.current_frame() == 4, "ui: skill reaches frame 4")
		_check(events == ["skill:cast@4"], "ui: skill cast event emitted (%s)" % str(events))
	# Обновление UI (как при хоткее) не сбрасывает анимацию витрины для того же героя.
	showcase.play("attack")
	game._refresh_ui()
	_check(showcase.current_animation() == "attack" and showcase.current_frame() == 0, "ui: UI refresh keeps showcase animation")
	# Пустой выбор героя сбрасывает витрину и блокирует кнопку.
	game.view.set_hero_detail("Нет героев.")
	_check(game.view.showcase_button.disabled, "ui: empty selection disables showcase button")
	_check(not showcase.has_hero(), "ui: empty selection clears showcase hero")
	# Закрытие витрины.
	game.view.showcase_close_button.pressed.emit()
	await process_frame
	_check(not game.view.is_showcase_visible(), "ui: showcase closes by button")
	_check(not showcase.is_playing(), "ui: showcase stops playback when closed")
	game.queue_free()
	await process_frame
	await process_frame

func _write_legacy_save(path: String) -> bool:
	var heroes: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	var manager = SaveManagerScript.new(path)
	return manager.save_game({"heroes": heroes, "reserve": [], "floor": 1, "gold": 100})

func _test_legacy_save_fallback_and_disabled_showcase() -> void:
	_cleanup()
	_check(_write_legacy_save(LEGACY_SAVE), "legacy: save written")
	_cleanup_keep(LEGACY_SAVE)
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = LEGACY_SAVE
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	root.add_child(game)
	await process_frame
	await process_frame
	# Этап N2: лимит отряда 4 — старый 5-геройный сейв сохраняет всех (4+1 резерв).
	_check(game.session.heroes.size() == 4 and game.session.reserve.size() == 1 and String(game.session.heroes[0].get("id", "")) == "h001", "legacy: five fixed heroes loaded (4 party + 1 reserve)")
	_check(game.view.showcase_button.disabled, "legacy: showcase button disabled without authored hero")
	_check(game.view.showcase_button.tooltip_text.contains("авторского комплекта"), "legacy: tooltip explains missing authored set (%s)" % game.view.showcase_button.tooltip_text)
	_check(game.view.hero_detail_portrait.visible and game.view.hero_detail_portrait.texture != null, "legacy: fallback portrait still rendered")
	if game.view.hero_detail_portrait.texture != null:
		_check(game.view.hero_detail_portrait.texture.get_size() != Vector2(64, 64), "legacy: fallback portrait is not authored 64x64")
	game.view.showcase_button.pressed.emit()
	await process_frame
	_check(not game.view.is_showcase_visible(), "legacy: showcase does not open for non-authored hero")
	game.queue_free()
	await process_frame
	await process_frame

func _cleanup_keep(keep_path: String) -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		var full := TEST_DIR + "/" + String(file_name)
		if full == keep_path or full.begins_with(keep_path + "."):
			continue
		DirAccess.remove_absolute(ProjectSettings.globalize_path(full))

func _test_adaptive_sizes_with_showcase() -> void:
	var cases := [
		{"size": Vector2i(800, 450), "path": COMPACT_SAVE, "mode": "compact"},
		{"size": Vector2i(1280, 720), "path": WIDE_SAVE, "mode": "wide"},
		{"size": Vector2i(1920, 1080), "path": FULL_SAVE, "mode": "wide"},
	]
	for case in cases:
		var size: Vector2i = case["size"]
		var spawned = await _spawn_game_in_viewport(size, String(case["path"]))
		var viewport: SubViewport = spawned["viewport"]
		var game = spawned["game"]
		var label := "%dx%d" % [size.x, size.y]
		_check(game.session.heroes.size() == 1 and String(game.session.heroes[0].get("id", "")) == "magnus", "%s: new game starts with Magnus" % label)
		_check(game.layout_mode() == String(case["mode"]), "%s: layout mode %s (got %s)" % [label, String(case["mode"]), game.layout_mode()])
		_check(not game.view.showcase_button.disabled, "%s: showcase enabled for Magnus" % label)
		game.view.showcase_button.pressed.emit()
		await process_frame
		await process_frame
		_check(game.view.is_showcase_visible(), "%s: showcase opens" % label)
		var showcase = game.view.hero_showcase
		_check(showcase.has_hero() and showcase.current_animation() == "idle", "%s: showcase idle playing" % label)
		_check(showcase.card_texture() != null and showcase.full_art_texture() != null and showcase.icon_texture() != null and showcase.sprite_texture() != null, "%s: showcase identity/sprites loaded" % label)
		var overlay_size: Vector2 = game.view.showcase_overlay.size
		_check(overlay_size.x > 0.0 and overlay_size.y > 0.0, "%s: showcase overlay has size %s" % [label, str(overlay_size)])
		_check(overlay_size.x <= float(size.x) + 1.0 and overlay_size.y <= float(size.y) + 1.0, "%s: showcase overlay fits viewport (%s)" % [label, str(overlay_size)])
		showcase.play("idle")
		showcase.advance(1.0 / 6.0)
		_check(showcase.current_frame() == 1, "%s: idle advances deterministically" % label)
		game.view.showcase_close_button.pressed.emit()
		await process_frame
		_check(not game.view.is_showcase_visible(), "%s: showcase closes" % label)
		game.queue_free()
		viewport.queue_free()
		await process_frame
		await process_frame
