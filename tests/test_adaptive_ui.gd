extends SceneTree
## TD-14/TD-09: адаптивная раскладка, safe area, визуальная тема и границы
## представления (GameView) vs контроллера (game.gd).

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const UiLayout = preload("res://scripts/presentation/ui/ui_layout.gd")
const UiTheme = preload("res://scripts/presentation/ui/ui_theme.gd")

const SAVE_DIR := "user://adaptive_ui_tests"
const SAVE_PATH := "user://adaptive_ui_tests/adaptive_ui_save.json"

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
	_test_layout_rules()
	_test_safe_area_rules()
	_test_theme_pipeline()
	_test_presentation_boundaries()
	await _test_wide_layout(Vector2i(1280, 720))
	await _test_wide_layout(Vector2i(1920, 1080))
	await _test_wide_layout(Vector2i(2340, 1080))
	await _test_compact_layout(Vector2i(800, 450))
	await _test_compact_layout(Vector2i(960, 540))
	await _test_safe_area_injection()
	await _test_window_reachability()
	_cleanup()
	print("\nAdaptiveUI tests: %d passed, %d failed" % [_passed, _failed])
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

func _test_layout_rules() -> void:
	_check(UiLayout.layout_mode_for(Vector2.ZERO) == "wide", "rules: zero size falls back to wide")
	_check(UiLayout.layout_mode_for(Vector2(1039.0, 600.0)) == "compact", "rules: 1039 wide is compact")
	_check(UiLayout.layout_mode_for(Vector2(1040.0, 600.0)) == "wide", "rules: 1040 wide is wide")
	_check(UiLayout.layout_mode_for(Vector2(800.0, 450.0)) == "compact", "rules: 800x450 is compact")
	_check(UiLayout.layout_mode_for(Vector2(2340.0, 1080.0)) == "wide", "rules: 2340x1080 is wide")
	_check(int(UiLayout.base_margins_for("wide")["horizontal"]) == 24, "rules: wide horizontal margin 24")
	_check(int(UiLayout.base_margins_for("wide")["vertical"]) == 18, "rules: wide vertical margin 18")
	_check(int(UiLayout.base_margins_for("compact")["horizontal"]) == 14, "rules: compact horizontal margin 14")
	_check(int(UiLayout.base_margins_for("compact")["vertical"]) == 10, "rules: compact vertical margin 10")
	var widths_1280 := UiLayout.wide_column_widths(1280.0)
	_check(int(widths_1280["party"]) == 320 and int(widths_1280["controls"]) == 256, "rules: widths at 1280 are 320/256")
	var widths_min := UiLayout.wide_column_widths(1040.0)
	_check(int(widths_min["party"]) == 280 and int(widths_min["controls"]) == 232, "rules: widths clamp to minimums at 1040")
	var widths_max := UiLayout.wide_column_widths(2340.0)
	_check(int(widths_max["party"]) == 340 and int(widths_max["controls"]) == 280, "rules: widths clamp to maximums at 2340")
	_check(UiLayout.COMPACT_TABS == ["party", "battle", "controls"], "rules: compact tab order")
	_check(UiLayout.COMPACT_TAB_LABELS.size() == 3 and String(UiLayout.COMPACT_TAB_LABELS["party"]) == "Отряд", "rules: compact tab labels")
	_check(UiLayout.safe_area_applicable("Android") and UiLayout.safe_area_applicable("iOS"), "rules: safe area applies on mobile")
	_check(not UiLayout.safe_area_applicable("Windows") and not UiLayout.safe_area_applicable("Linux") and not UiLayout.safe_area_applicable("macOS"), "rules: safe area ignored on desktop")
	_check(not UiLayout.safe_area_applicable(""), "rules: empty platform ignores safe area")
	# Мобильный масштаб: логическая единица ≈ 1 dp (DPI/160).
	var base := Vector2(1280.0, 720.0)
	var phone_2340 := UiLayout.mobile_content_scale_factor(Vector2i(2340, 1080), base, 420.0)
	_check(absf(phone_2340 - 1.75) < 0.001, "rules: 2340x1080 @420dpi -> factor 1.75 (got %f)" % phone_2340)
	var phone_1920 := UiLayout.mobile_content_scale_factor(Vector2i(1920, 1080), base, 420.0)
	_check(absf(phone_1920 - 1.75) < 0.001, "rules: 1920x1080 @420dpi -> factor 1.75")
	var tablet := UiLayout.mobile_content_scale_factor(Vector2i(2560, 1600), base, 320.0)
	_check(absf(tablet - 1.0) < 0.001, "rules: tablet 2560x1600 @320dpi -> factor 1.0 (got %f)" % tablet)
	var low_dpi := UiLayout.mobile_content_scale_factor(Vector2i(1280, 720), base, 160.0)
	_check(absf(low_dpi - 1.0) < 0.001, "rules: low dpi never shrinks UI below 1.0")
	var huge_dpi := UiLayout.mobile_content_scale_factor(Vector2i(1280, 720), base, 2000.0)
	_check(absf(huge_dpi - UiLayout.MOBILE_SCALE_MAX) < 0.001, "rules: huge dpi clamped to max factor")
	_check(UiLayout.mobile_content_scale_factor(Vector2i.ZERO, base, 420.0) == 1.0, "rules: zero screen -> factor 1.0")
	_check(UiLayout.mobile_content_scale_factor(Vector2i(2340, 1080), base, 0.0) == 1.0, "rules: zero dpi -> factor 1.0")
	_check(UiLayout.mobile_content_scale_factor(Vector2i(2340, 1080), Vector2.ZERO, 420.0) == 1.0, "rules: zero base size -> factor 1.0")
	# 2340x1080 @420dpi: логические 2340/2.625 = 891.4 x 411.4 -> компактная раскладка.
	var phone_logical := Vector2(2340.0, 1080.0) / (1.5 * phone_2340)
	_check(UiLayout.layout_mode_for(phone_logical) == "compact", "rules: phone logical viewport is compact (%.1f x %.1f)" % [phone_logical.x, phone_logical.y])

func _test_safe_area_rules() -> void:
	var margins := {"horizontal": 14, "vertical": 10}
	var identity := UiLayout.resolve_insets(Vector2(800.0, 450.0), margins, Rect2i(0, 0, 2400, 1080), Rect2i(0, 0, 2400, 1080))
	_check(int(identity["left"]) == 14 and int(identity["right"]) == 14 and int(identity["top"]) == 10 and int(identity["bottom"]) == 10, "safe: no cutouts -> base margins")
	var empty_rects := UiLayout.resolve_insets(Vector2(800.0, 450.0), margins)
	_check(int(empty_rects["left"]) == 14 and int(empty_rects["top"]) == 10, "safe: empty rects -> base margins")
	var zero_viewport := UiLayout.resolve_insets(Vector2.ZERO, margins, Rect2i(60, 0, 2280, 1080), Rect2i(0, 0, 2400, 1080))
	_check(int(zero_viewport["left"]) == 14, "safe: zero viewport -> base margins")
	# Чёлка слева 80 px и нижняя панель 40 px на экране 2400x1080 при viewport 800x360.
	var notch := UiLayout.resolve_insets(Vector2(800.0, 360.0), margins, Rect2i(80, 0, 2320, 1040), Rect2i(0, 0, 2400, 1080))
	_check(int(notch["left"]) == 27 and int(notch["right"]) == 14, "safe: left cutout scales to viewport (27), right stays base")
	_check(int(notch["top"]) == 10 and int(notch["bottom"]) == 13, "safe: bottom cutout scales to viewport (13), top stays base")
	# Cutout меньше базового отступа не уменьшает его.
	var small_notch := UiLayout.resolve_insets(Vector2(800.0, 450.0), margins, Rect2i(10, 0, 2390, 1074), Rect2i(0, 0, 2400, 1080))
	_check(int(small_notch["left"]) == 14 and int(small_notch["bottom"]) == 10, "safe: base margins are a floor")
	# Safe area вне экрана -> базовые отступы.
	var outside := UiLayout.resolve_insets(Vector2(800.0, 450.0), margins, Rect2i(-20, 0, 2400, 1080), Rect2i(0, 0, 2400, 1080))
	_check(int(outside["left"]) == 14 and int(outside["right"]) == 14, "safe: outside-screen safe area -> base margins")
	var bigger := UiLayout.resolve_insets(Vector2(800.0, 450.0), margins, Rect2i(0, 0, 2600, 1080), Rect2i(0, 0, 2400, 1080))
	_check(int(bigger["right"]) == 14, "safe: safe area larger than screen -> base margins")
	# Абсурдные вырезы (> 60% окна) отклоняются.
	var absurd := UiLayout.resolve_insets(Vector2(800.0, 450.0), margins, Rect2i(400, 0, 400, 1080), Rect2i(0, 0, 1600, 1080))
	_check(int(absurd["left"]) == 14 and int(absurd["right"]) == 14, "safe: absurd cutouts fall back to base margins")
	# Same with desktop base margins and screen origin offset.
	var offset_screen := UiLayout.resolve_insets(Vector2(1280.0, 720.0), {"horizontal": 24, "vertical": 18}, Rect2i(1920, 100, 1920, 1080), Rect2i(1920, 100, 1920, 1080))
	_check(int(offset_screen["left"]) == 24 and int(offset_screen["top"]) == 18, "safe: screen origin offset with full safe area -> base margins")

func _test_theme_pipeline() -> void:
	var built: Theme = UiTheme.build_theme()
	_check(built.default_font_size == UiTheme.FONT_SIZE_BODY, "theme: default font size 16")
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		_check(built.has_stylebox(state, "Button") and built.get_stylebox(state, "Button") is StyleBoxFlat, "theme: button %s stylebox exists" % state)
	_check(built.get_stylebox("normal", "Button") != null and (built.get_stylebox("normal", "Button") as StyleBoxFlat).bg_color == UiTheme.COLOR_BUTTON, "theme: normal button uses palette")
	var normal_box := built.get_stylebox("normal", "Button") as StyleBoxFlat
	_check(normal_box != null and normal_box.border_color == UiTheme.COLOR_BUTTON_BORDER and normal_box.corner_radius_top_left == UiTheme.CORNER_RADIUS, "theme: button border/radius from palette")
	_check(built.has_stylebox("panel", "PanelContainer") and built.get_stylebox("panel", "PanelContainer") is StyleBoxFlat, "theme: panel stylebox exists")
	_check(built.has_stylebox("normal", "RichTextLabel"), "theme: rich text log stylebox exists")
	_check(built.has_color("font_color", "Label") and built.get_color("font_color", "Label") == UiTheme.COLOR_TEXT, "theme: label text color")
	_check(built.has_font_size("normal_font_size", "RichTextLabel"), "theme: log font size")
	_check(UiTheme.MIN_TOUCH_TARGET == 48, "theme: min touch target 48")
	_check(ResourceLoader.exists(UiTheme.THEME_RESOURCE_PATH), "theme: resource asset exists on disk")
	var loaded: Resource = load(UiTheme.THEME_RESOURCE_PATH)
	_check(loaded is Theme, "theme: resource asset loads as Theme")
	if loaded is Theme:
		var theme: Theme = loaded
		_check(UiTheme._is_usable_theme(theme), "theme: loaded resource has required styleboxes")
		_check(theme.get_font_size("font_size", "Button") == UiTheme.FONT_SIZE_BODY, "theme: loaded button font size 16")
		var loaded_panel := theme.get_stylebox("panel", "PanelContainer") as StyleBoxFlat
		var built_panel := built.get_stylebox("panel", "PanelContainer") as StyleBoxFlat
		_check(loaded_panel != null and built_panel != null and loaded_panel.bg_color == built_panel.bg_color and loaded_panel.content_margin_left == built_panel.content_margin_left, "theme: asset matches builder (panel bg/margins)")
		_check(theme.get_color("default_color", "RichTextLabel") == UiTheme.COLOR_TEXT, "theme: loaded log color")
	var fallback_source := UiTheme.load_or_build()
	_check(UiTheme._is_usable_theme(fallback_source), "theme: load_or_build returns usable theme")
	_check(not UiTheme._is_usable_theme(Theme.new()), "theme: empty theme is rejected by usability check")
	# Полный паритет загруженного ассета и программной сборки (ловит дрейф .tres).
	if loaded is Theme:
		_check(_themes_match(loaded as Theme, built), "theme: asset is in full parity with builder")
	# Fallback при отсутствии файла ресурса.
	var missing := UiTheme.load_or_build("res://assets/ui/no_such_theme.tres")
	_check(UiTheme._is_usable_theme(missing) and _themes_match(missing, built), "theme: missing asset falls back to builder")
	# Частично повреждённая тема отклоняется.
	var partial := Theme.new()
	partial.default_font_size = 16
	partial.set_stylebox("normal", "Button", StyleBoxFlat.new())
	partial.set_stylebox("panel", "PanelContainer", StyleBoxFlat.new())
	_check(not UiTheme._is_usable_theme(partial), "theme: partial theme (missing states/colors) rejected")
	var no_colors := UiTheme.build_theme()
	no_colors.clear_color("font_color", "Label")
	_check(not UiTheme._is_usable_theme(no_colors), "theme: theme without label color rejected")
	var no_focus := UiTheme.build_theme()
	no_focus.clear_stylebox("focus", "Button")
	_check(not UiTheme._is_usable_theme(no_focus), "theme: theme without focus stylebox rejected")
	var custom_theme := String(ProjectSettings.get_setting("gui/theme/custom", ""))
	_check(custom_theme == UiTheme.THEME_RESOURCE_PATH, "theme: project gui/theme/custom points to asset")
	_check(ResourceLoader.exists(custom_theme), "theme: project custom theme resource exists")

func _stylebox_signature(box: StyleBox) -> String:
	if box == null:
		return "null"
	if not (box is StyleBoxFlat):
		return "non-flat:" + box.get_class()
	var flat: StyleBoxFlat = box
	return "|".join([
		str(flat.bg_color),
		str(flat.border_color),
		str(flat.border_width_left),
		str(flat.border_width_top),
		str(flat.border_width_right),
		str(flat.border_width_bottom),
		str(flat.corner_radius_top_left),
		str(flat.corner_radius_bottom_right),
		str(flat.content_margin_left),
		str(flat.content_margin_top),
		str(flat.content_margin_right),
		str(flat.content_margin_bottom),
		str(flat.draw_center),
	])

func _themes_match(a: Theme, b: Theme) -> bool:
	if a == null or b == null:
		return false
	if a.default_font_size != b.default_font_size:
		return false
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		if _stylebox_signature(a.get_stylebox(state, "Button")) != _stylebox_signature(b.get_stylebox(state, "Button")):
			return false
	for item in [["panel", "PanelContainer"], ["normal", "RichTextLabel"]]:
		if _stylebox_signature(a.get_stylebox(item[0], item[1])) != _stylebox_signature(b.get_stylebox(item[0], item[1])):
			return false
	for color_item in [
		["font_color", "Button"], ["font_hover_color", "Button"], ["font_pressed_color", "Button"],
		["font_disabled_color", "Button"], ["font_color", "Label"], ["default_color", "RichTextLabel"]
	]:
		if a.get_color(color_item[0], color_item[1]) != b.get_color(color_item[0], color_item[1]):
			return false
	for size_item in [["font_size", "Button"], ["font_size", "Label"], ["normal_font_size", "RichTextLabel"]]:
		if a.get_font_size(size_item[0], size_item[1]) != b.get_font_size(size_item[0], size_item[1]):
			return false
	return true

func _test_presentation_boundaries() -> void:
	# TD-09: сборка UI и отрисовка вынесены из game.gd в presentation/ui/game_view.gd.
	var game_source := FileAccess.get_file_as_string("res://scripts/core/game.gd")
	_check(not game_source.is_empty(), "boundary: game.gd is readable")
	for forbidden in [
		"Button.new()", "Label.new()", "RichTextLabel.new()", "PanelContainer.new()", "ScrollContainer.new()",
		"MarginContainer.new()", "VBoxContainer.new()", "HBoxContainer.new()", "Control.new()",
		"StyleBoxFlat.new()", "Theme.new()", "ThemeDB", "add_theme_"
	]:
		_check(not game_source.contains(forbidden), "boundary: game.gd does not build/style UI (%s)" % forbidden)
	_check(game_source.contains("GameView"), "boundary: game.gd uses GameView")
	var view_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/game_view.gd")
	_check(not view_source.is_empty(), "boundary: game_view.gd is readable")
	for forbidden_ref in [
		"GameSession", "save_manager", "battle_manager", "BattleManager", "SaveManager",
		"FileAccess", "DirAccess", "scripts/application/", "scripts/combat/", "scripts/infrastructure/"
	]:
		_check(not view_source.contains(forbidden_ref), "boundary: game_view.gd does not touch game logic (%s)" % forbidden_ref)
	# Зависимость GameView от слоя ввода осознанная: привязка кнопок к InputAdapter.
	_check(view_source.contains("InputAdapter") and view_source.contains("bind_button"), "boundary: GameView binds buttons to InputAdapter")
	var layout_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/ui_layout.gd")
	_check(not layout_source.contains("DisplayServer") and not layout_source.contains("Node") and not layout_source.contains("Control"), "boundary: ui_layout.gd is pure rules")
	var theme_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/ui_theme.gd")
	_check(not theme_source.contains("GameSession") and not theme_source.contains("save_manager") and not theme_source.contains("FileAccess"), "boundary: ui_theme.gd has no game logic")

## Легаси-сохранение (без solo_start): 5 фиксированных героев из data/heroes.json,
## гильдия открыта — раскладка проверяется на прежнем полном отряде.
func _write_legacy_save() -> bool:
	var heroes := HeroContentLoader.new().load_starting_party()
	var payload := {
		"version": 1,
		"schema_version": 2,
		"heroes": heroes,
		"floor": 1,
		"gold": 100
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true

func _spawn_game(viewport_size: Vector2i) -> Dictionary:
	_write_legacy_save()
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	root.add_child(viewport)
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	viewport.add_child(game)
	return {"viewport": viewport, "game": game}

func _collect_buttons(node: Node, result: Array) -> void:
	for child in node.get_children():
		if child is Button:
			result.append(child)
		_collect_buttons(child, result)

func _test_wide_layout(viewport_size: Vector2i) -> void:
	var spawned := _spawn_game(viewport_size)
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var label := "%dx%d" % [viewport_size.x, viewport_size.y]
	_check(game.size == Vector2(viewport_size), "wide %s: root fills viewport" % label)
	_check(game.view != null and game.view.host == game, "wide %s: view is attached to root" % label)
	_check(game.layout_mode() == "wide", "wide %s: layout mode is wide" % label)
	_check(game.theme != null and game.theme.has_stylebox("panel", "PanelContainer"), "wide %s: theme applied to root" % label)
	var view = game.view
	_check(not view.compact_tab_bar.visible, "wide %s: compact tab bar hidden" % label)
	_check(view.party_panel.visible and view.center_panel.visible and view.controls_panel.visible, "wide %s: all three columns visible" % label)
	_check(int(view.margin.get_theme_constant("margin_left")) == 24 and int(view.margin.get_theme_constant("margin_top")) == 18, "wide %s: base margins applied" % label)
	_check(int(view.applied_insets.get("left", -1)) == 24 and int(view.applied_insets.get("bottom", -1)) == 18, "wide %s: insets recorded" % label)
	var expected_widths := UiLayout.wide_column_widths(float(viewport_size.x))
	_check(absi(view.party_panel.size.x - int(expected_widths["party"])) <= 1, "wide %s: party column width %d (expected %d)" % [label, view.party_panel.size.x, int(expected_widths["party"])])
	_check(absi(view.controls_panel.size.x - int(expected_widths["controls"])) <= 1, "wide %s: controls column width %d (expected %d)" % [label, view.controls_panel.size.x, int(expected_widths["controls"])])
	_check(view.center_panel.size.x > 300, "wide %s: center column has room (%d)" % [label, view.center_panel.size.x])
	# Колонки не выходят за поля (координаты вьюпорта, не родителя).
	_check(view.party_panel.global_position.x >= 24 - 1, "wide %s: party inside left margin" % label)
	_check(view.controls_panel.global_position.x + view.controls_panel.size.x <= viewport_size.x - 24 + 1, "wide %s: controls inside right margin" % label)
	_check(view.party_panel.global_position.y + view.party_panel.size.y <= viewport_size.y - 18 + 1, "wide %s: panels inside bottom margin" % label)
	# Прокрутка панели управления: кнопок больше, чем помещается по высоте.
	var buttons: Array = []
	_collect_buttons(view.controls_scroll, buttons)
	_check(buttons.size() == 19, "wide %s: 19 control buttons built by view (got %d)" % [label, buttons.size()])
	var all_touch := true
	var all_no_focus := true
	for button in buttons:
		if (button as Button).custom_minimum_size.y < UiTheme.MIN_TOUCH_TARGET:
			all_touch = false
		if (button as Button).focus_mode != Control.FOCUS_NONE:
			all_no_focus = false
	_check(all_touch, "wide %s: all control buttons have 48dp min height" % label)
	_check(all_no_focus, "wide %s: all control buttons never take focus" % label)
	_check(view.controls_scroll.get_v_scroll_bar().max_value > view.controls_scroll.size.y, "wide %s: controls panel scrolls with 19 buttons (max %.1f vs %.1f)" % [label, view.controls_scroll.get_v_scroll_bar().max_value, view.controls_scroll.size.y])
	# Центральная панель: контент в прокрутке, лог растягивается на свободное место.
	_check(view.center_scroll != null and view.log_box.size.y > 96.0, "wide %s: battle log expands inside scroll area (%d)" % [label, view.log_box.size.y])
	_check(view.center_scroll.get_v_scroll_bar().max_value <= view.center_scroll.size.y + 1.0, "wide %s: battle panel fits without scroll" % label)
	# Кнопки и панели не перекрывают друг друга в широком режиме.
	_check(view.party_panel.global_position.x < view.center_panel.global_position.x and view.center_panel.global_position.x < view.controls_panel.global_position.x, "wide %s: columns ordered left-to-right" % label)
	# Делегирование ссылок на узлы из контроллера сохранено.
	_check(game.status_label == view.status_label and game.log_box == view.log_box and game.hero_container == view.hero_container, "wide %s: controller exposes view nodes" % label)
	_check(game.save_button == view.save_button and game.save_button != null, "wide %s: save button delegated" % label)
	_check(view.applied_mobile_scale == 1.0, "wide %s: desktop/headless keeps mobile scale 1.0" % label)
	_check(game.hero_container.get_child_count() == 4, "wide %s: hero cards rendered" % label)
	_check(game.mission_label.text.contains("Первый шаг"), "wide %s: mission panel rendered" % label)
	viewport.queue_free()
	await process_frame
	await process_frame

func _test_compact_layout(viewport_size: Vector2i) -> void:
	var spawned := _spawn_game(viewport_size)
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var label := "%dx%d" % [viewport_size.x, viewport_size.y]
	_check(game.size == Vector2(viewport_size), "compact %s: root fills viewport" % label)
	_check(game.layout_mode() == "compact", "compact %s: layout mode is compact" % label)
	var view = game.view
	_check(view.compact_tab_bar.visible, "compact %s: compact tab bar visible" % label)
	_check(view.compact_tab_bar.size.y >= UiTheme.MIN_TOUCH_TARGET, "compact %s: tab bar touch height" % label)
	_check(view.compact_tab_buttons.size() == 3, "compact %s: three compact tabs" % label)
	var tab_party: Button = view.compact_tab_button("party")
	var tab_battle: Button = view.compact_tab_button("battle")
	var tab_controls: Button = view.compact_tab_button("controls")
	_check(tab_party != null and tab_party.text == "Отряд" and tab_party.custom_minimum_size.y >= UiTheme.MIN_TOUCH_TARGET, "compact %s: party tab configured" % label)
	_check(tab_battle != null and tab_battle.text == "Бой" and tab_battle.focus_mode == Control.FOCUS_NONE, "compact %s: battle tab configured" % label)
	_check(tab_controls != null and tab_controls.text == "Штаб" and tab_controls.focus_mode == Control.FOCUS_NONE, "compact %s: controls tab configured" % label)
	_check(int(view.margin.get_theme_constant("margin_left")) == 14 and int(view.margin.get_theme_constant("margin_top")) == 10, "compact %s: compact base margins" % label)
	# По умолчанию открыт бой; остальные панели скрыты, но не удалены.
	_check(view.compact_tab == "battle" and tab_battle.button_pressed, "compact %s: battle tab active by default" % label)
	_check(view.center_panel.visible and not view.party_panel.visible and not view.controls_panel.visible, "compact %s: only active panel visible" % label)
	var inner_width := viewport_size.x - 28
	_check(absi(view.center_panel.size.x - inner_width) <= 1, "compact %s: active panel fills width (%d vs %d)" % [label, view.center_panel.size.x, inner_width])
	_check(view.center_panel.global_position.x >= 14 - 1 and view.center_panel.global_position.x + view.center_panel.size.x <= viewport_size.x - 14 + 1, "compact %s: active panel inside margins" % label)
	_check(view.center_panel.global_position.y + view.center_panel.size.y <= viewport_size.y - 10 + 1, "compact %s: active panel inside bottom margin" % label)
	_check(view.center_scroll != null and view.center_scroll.size.y > 0.0, "compact %s: battle panel has scroll container" % label)
	_check(view.log_box.size.y >= 60, "compact %s: battle log has usable height (%d)" % [label, view.log_box.size.y])
	# Вкладка «Отряд».
	view.set_compact_tab("party")
	await process_frame
	_check(view.party_panel.visible and not view.center_panel.visible and not view.controls_panel.visible, "compact %s: party tab shows only party" % label)
	_check(tab_party.button_pressed and not tab_battle.button_pressed, "compact %s: party tab pressed state" % label)
	_check(absi(view.party_panel.size.x - inner_width) <= 1, "compact %s: party panel fills width" % label)
	_check(game.hero_container.get_child_count() == 4 and game.hero_detail_label.text.contains("RPG-профиль"), "compact %s: party content rendered" % label)
	# Переключение нажатием на кнопку вкладки.
	tab_controls.pressed.emit()
	await process_frame
	_check(view.compact_tab == "controls" and view.controls_panel.visible and not view.party_panel.visible, "compact %s: controls tab via button press" % label)
	_check(absi(view.controls_panel.size.x - inner_width) <= 1, "compact %s: controls panel fills width" % label)
	_check(view.controls_panel.global_position.y + view.controls_panel.size.y <= viewport_size.y - 10 + 1, "compact %s: controls panel inside bottom margin" % label)
	var buttons: Array = []
	_collect_buttons(view.controls_scroll, buttons)
	_check(buttons.size() == 19, "compact %s: 19 control buttons" % label)
	var all_touch := true
	for button in buttons:
		if (button as Button).size.y < UiTheme.MIN_TOUCH_TARGET:
			all_touch = false
	_check(all_touch, "compact %s: control buttons keep 48dp touch height in layout" % label)
	_check(view.controls_scroll.get_v_scroll_bar().max_value > view.controls_scroll.size.y, "compact %s: controls scroll works on mobile height" % label)
	# Возврат на «Бой» программно.
	view.set_compact_tab("battle")
	await process_frame
	_check(view.center_panel.visible and not view.controls_panel.visible, "compact %s: switching back to battle" % label)
	view.set_compact_tab("unknown_tab")
	_check(view.compact_tab == "battle", "compact %s: unknown tab ignored" % label)
	viewport.queue_free()
	await process_frame
	await process_frame

func _test_safe_area_injection() -> void:
	var spawned := _spawn_game(Vector2i(800, 360))
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	_check(game.layout_mode() == "compact", "safe injection: compact mode at 800x360")
	# Экран 2400x1080, чёлка слева/справа 60 px (в масштабе 800/2400 = 1/3 → 20 dp > базы 14).
	game.apply_viewport_size(Vector2(800, 360), Rect2i(60, 0, 2280, 1080), Rect2i(0, 0, 2400, 1080))
	await process_frame
	var view = game.view
	_check(int(view.applied_insets.get("left", -1)) == 20 and int(view.applied_insets.get("right", -1)) == 20, "safe injection: left/right insets scaled")
	_check(int(view.margin.get_theme_constant("margin_left")) == 20 and int(view.margin.get_theme_constant("margin_right")) == 20, "safe injection: margin overrides applied")
	_check(int(view.margin.get_theme_constant("margin_top")) == 10 and int(view.margin.get_theme_constant("margin_bottom")) == 10, "safe injection: vertical base margins kept")
	_check(view.center_panel.visible and absi(view.center_panel.size.x - (800 - 40)) <= 1, "safe injection: active panel respects insets")
	# На низком окне 800×360 с вырезами панель не выходит за нижний отступ,
	# а содержимое прокручивается (раньше журнал обрезался).
	_check(view.center_panel.global_position.y + view.center_panel.size.y <= 360 - 10 + 1, "safe injection: battle panel inside bottom margin at 800x360")
	_check(view.center_scroll.get_v_scroll_bar().max_value > view.center_scroll.size.y, "safe injection: battle panel scrolls when height is tight")
	# Частично заданные прямоугольники (только safe_area или только screen_rect)
	# игнорируются — базовые отступы, без запроса к DisplayServer.
	game.apply_viewport_size(Vector2(800, 360), Rect2i(60, 0, 2280, 1080), Rect2i())
	await process_frame
	_check(int(view.applied_insets.get("left", -1)) == 14, "safe injection: partial safe_area ignored")
	game.apply_viewport_size(Vector2(800, 360), Rect2i(), Rect2i(0, 0, 2400, 1080))
	await process_frame
	_check(int(view.applied_insets.get("left", -1)) == 14, "safe injection: partial screen_rect ignored")
	# Без вырезов отступы возвращаются к базовым.
	game.apply_viewport_size(Vector2(800, 360))
	await process_frame
	_check(int(view.margin.get_theme_constant("margin_left")) == 14, "safe injection: reset to base margins")
	# Размер ≤ 1 по любой оси — no-op (состояние раскладки сохраняется).
	var saved_mode: String = game.layout_mode()
	var saved_insets: Dictionary = view.applied_insets.duplicate()
	game.apply_viewport_size(Vector2(0, 360))
	game.apply_viewport_size(Vector2(800, 1))
	game.apply_viewport_size(Vector2.ZERO)
	_check(game.layout_mode() == saved_mode and view.applied_insets == saved_insets, "safe injection: invalid viewport size is a no-op")
	# На десктопе/в headless запрос к DisplayServer не даёт safe area.
	var queried: Dictionary = view.query_display_safe_area()
	if DisplayServer.get_name() == "headless" or not UiLayout.safe_area_applicable(OS.get_name()):
		_check((queried["safe_area"] as Rect2i).size == Vector2i.ZERO and (queried["screen_rect"] as Rect2i).size == Vector2i.ZERO, "safe injection: desktop/headless safe area query is empty")
	else:
		_check(queried.has("safe_area") and queried.has("screen_rect"), "safe injection: mobile safe area query returns rects")
	# Смена вкладки сохраняется при смене размера.
	view.set_compact_tab("party")
	game.apply_viewport_size(Vector2(1280, 720))
	await process_frame
	_check(game.layout_mode() == "wide" and view.party_panel.visible and view.center_panel.visible and view.controls_panel.visible, "safe injection: resizing back to wide shows all columns")
	game.apply_viewport_size(Vector2(800, 360))
	await process_frame
	_check(game.layout_mode() == "compact" and view.party_panel.visible and not view.center_panel.visible, "safe injection: compact keeps active tab after mode roundtrip")
	viewport.queue_free()
	await process_frame
	await process_frame

## H-1: компактный режим достижим в реальном окне с настройками проекта
## (stretch canvas_items + expand): при малом физическом окне 800×450
## логическая ширина остаётся 1280, но раскладка переключается в compact.
func _test_window_reachability() -> void:
	var original_size: Vector2i = root.size
	root.size = Vector2i(1280, 720)
	root.content_scale_factor = 1.0
	await process_frame
	_write_legacy_save()
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	root.add_child(game)
	await process_frame
	await process_frame
	_check(game.size.x >= 1280.0 and game.layout_mode() == "wide", "window: 1280x720 logical viewport is wide (size %s, mode %s)" % [str(game.size), game.layout_mode()])
	_check(game.view.compact_tab_bar.visible == false and game.view.party_panel.visible, "window: wide mode shows all panels in real window")
	root.size = Vector2i(800, 450)
	await process_frame
	await process_frame
	_check(game.size.x >= 1280.0, "window: expand keeps logical width >= 1280 at 800x450 (got %s)" % str(game.size))
	_check(game.layout_mode() == "compact", "window: compact reachable with real project stretch (mode %s)" % game.layout_mode())
	_check(game.view.compact_tab_bar.visible and game.view.center_panel.visible and not game.view.party_panel.visible, "window: compact tab layout active in real window")
	_check(game.view.compact_tab_button("party") != null and game.view.compact_tab_button("party").size.y >= UiTheme.MIN_TOUCH_TARGET, "window: tab button usable in real window")
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	_check(game.layout_mode() == "wide" and game.view.party_panel.visible and not game.view.compact_tab_bar.visible, "window: back to wide at 1280x720")
	game.queue_free()
	await process_frame
	root.size = original_size
	await process_frame
