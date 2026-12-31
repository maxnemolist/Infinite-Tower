extends RefCounted
## Визуальная тема интерфейса INFINITE TOWER.
##
## Тема строится детерминированно из палитры и StyleBoxFlat (без внешних
## шрифтов/картинок) и сохраняется в `assets/ui/infinite_tower_theme.tres`
## офлайн-генератором `tools/build_ui_theme.gd`. Runtime загружает готовый
## ресурс, а при его отсутствии/повреждении собирает тему заново — игра
## остаётся работоспособной без ассета.
##
## Слой: Presentation (только визуальные параметры, без игровой логики).

const THEME_RESOURCE_PATH := "res://assets/ui/infinite_tower_theme.tres"

# Палитра (тёмная «ночная башня»: глубокий синий фон, бирюзовый акцент).
const COLOR_BG := Color("0a0f1a")
const COLOR_PANEL := Color("121a2b")
const COLOR_PANEL_BORDER := Color("2a3b5c")
const COLOR_INSET := Color("0d1422")
const COLOR_ACCENT := Color("7ed8e8")
const COLOR_ACCENT_STRONG := Color("3aa8c4")
const COLOR_TEXT := Color("e6eefc")
const COLOR_MUTED := Color("8ea2c8")
const COLOR_DANGER := Color("ff9d9d")
const COLOR_SUCCESS := Color("6fd69a")
const COLOR_GOLD := Color("f2c46d")
const COLOR_BUTTON := Color("1b2740")
const COLOR_BUTTON_HOVER := Color("243456")
const COLOR_BUTTON_PRESSED := Color("152036")
const COLOR_BUTTON_DISABLED := Color("141b2a")
const COLOR_BUTTON_BORDER := Color("35507a")
const COLOR_BUTTON_BORDER_HOVER := Color("56c8dc")
const COLOR_TAB_ACTIVE := Color("24476b")

# Минимальный размер touch-цели (dp) для Windows/Android.
const MIN_TOUCH_TARGET := 48

# Типографика (размеры в px логического viewport).
const FONT_SIZE_BODY := 16
const FONT_SIZE_SMALL := 14
const FONT_SIZE_HEADING := 16
const FONT_SIZE_LOG := 15
const FONT_SIZE_TITLE := 26
const FONT_SIZE_TITLE_COMPACT := 19
const FONT_SIZE_STATUS := 16
const FONT_SIZE_STATUS_COMPACT := 14

const CORNER_RADIUS := 8

## Возвращает готовую тему из ресурса (по умолчанию `THEME_RESOURCE_PATH`)
## или собирает её программно при отсутствии/повреждении ресурса.
static func load_or_build(path: String = THEME_RESOURCE_PATH) -> Theme:
	if not path.is_empty() and ResourceLoader.exists(path):
		var resource: Resource = load(path)
		if resource is Theme:
			var loaded: Theme = resource
			if _is_usable_theme(loaded):
				return loaded
	return build_theme()

## Собирает тему с нуля (используется рантайм-fallback и генератором ассета).
static func build_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = FONT_SIZE_BODY
	_apply_button_theme(theme)
	_apply_panel_theme(theme)
	_apply_text_theme(theme)
	return theme

## Проверка, что Theme содержит все обязательные элементы интерфейса:
## состояния кнопок (StyleBoxFlat), панель, журнал, цвета и размеры шрифтов.
## Частично повреждённый/устаревший ассет отклоняется в пользу fallback-сборки.
static func _is_usable_theme(theme: Theme) -> bool:
	if theme == null or theme.default_font_size <= 0:
		return false
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		if not theme.has_stylebox(state, "Button"):
			return false
		if not (theme.get_stylebox(state, "Button") is StyleBoxFlat):
			return false
	if not theme.has_stylebox("panel", "PanelContainer") or not (theme.get_stylebox("panel", "PanelContainer") is StyleBoxFlat):
		return false
	if not theme.has_stylebox("normal", "RichTextLabel"):
		return false
	for color_item in [["font_color", "Button"], ["font_color", "Label"], ["default_color", "RichTextLabel"]]:
		if not theme.has_color(color_item[0], color_item[1]):
			return false
	if not theme.has_font_size("font_size", "Button") or not theme.has_font_size("normal_font_size", "RichTextLabel"):
		return false
	return true

static func _apply_button_theme(theme: Theme) -> void:
	theme.set_font_size("font_size", "Button", FONT_SIZE_BODY)
	theme.set_color("font_color", "Button", COLOR_TEXT)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", Color.WHITE)
	theme.set_color("font_focus_color", "Button", COLOR_TEXT)
	theme.set_color("font_disabled_color", "Button", Color(COLOR_MUTED, 0.55))
	theme.set_stylebox("normal", "Button", _box(COLOR_BUTTON, COLOR_BUTTON_BORDER, 1, CORNER_RADIUS, 12, 8))
	theme.set_stylebox("hover", "Button", _box(COLOR_BUTTON_HOVER, COLOR_BUTTON_BORDER_HOVER, 1, CORNER_RADIUS, 12, 8))
	theme.set_stylebox("pressed", "Button", _box(COLOR_BUTTON_PRESSED, COLOR_ACCENT_STRONG, 1, CORNER_RADIUS, 12, 8))
	theme.set_stylebox("disabled", "Button", _box(COLOR_BUTTON_DISABLED, COLOR_PANEL_BORDER, 1, CORNER_RADIUS, 12, 8))
	theme.set_stylebox("focus", "Button", _focus_box())

static func _apply_panel_theme(theme: Theme) -> void:
	theme.set_stylebox("panel", "PanelContainer", _box(COLOR_PANEL, COLOR_PANEL_BORDER, 1, 12, 14, 12))
	theme.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	theme.set_stylebox("normal", "RichTextLabel", _box(COLOR_INSET, COLOR_PANEL_BORDER, 1, CORNER_RADIUS, 10, 8))

static func _apply_text_theme(theme: Theme) -> void:
	theme.set_color("font_color", "Label", COLOR_TEXT)
	theme.set_font_size("font_size", "Label", FONT_SIZE_BODY)
	theme.set_color("default_color", "RichTextLabel", COLOR_TEXT)
	theme.set_font_size("normal_font_size", "RichTextLabel", FONT_SIZE_LOG)

static func _box(bg: Color, border: Color, border_width: int, radius: int, margin_h: int, margin_v: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.content_margin_left = margin_h
	box.content_margin_right = margin_h
	box.content_margin_top = margin_v
	box.content_margin_bottom = margin_v
	box.anti_aliasing = true
	return box

static func _focus_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0)
	box.border_color = COLOR_ACCENT
	box.set_border_width_all(2)
	box.set_corner_radius_all(CORNER_RADIUS)
	box.draw_center = false
	return box
