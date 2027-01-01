extends Control
## ExpeditionHud — HUD наблюдателя автономной экспедиции (этап N1;
## docs/AUTONOMOUS_EXPEDITION.md). Слой Presentation: не знает домена, транслирует
## нажатия кнопок сигналами (WorldScreen управляет ExpeditionDirector).
##
## Показывает: строку статуса/решения ИИ (кто/куда/почему), кнопки «Пауза»,
## «Скорость ×N», «Приоритет: …», «Отозвать отряд». Кнопки touch-friendly
## (высота >= 48 px), без фокуса. Раскладка адаптивна: одна строка кнопок при
## ширине >= 600 px, иначе две строки.

signal pause_pressed
signal speed_pressed
signal priority_pressed
signal withdraw_pressed

const UiTheme = preload("res://scripts/presentation/ui/ui_theme.gd")

const EDGE_MARGIN := 16.0
const ROW_HEIGHT := 48.0
const ROW_GAP := 8.0
const BUTTON_WIDTH_PAUSE := 96.0
const BUTTON_WIDTH_SPEED := 96.0
const BUTTON_WIDTH_PRIORITY := 232.0
const BUTTON_WIDTH_WITHDRAW := 136.0

var status_label: Label
var pause_button: Button
var speed_button: Button
var priority_button: Button
var withdraw_button: Button
var _last_size := Vector2(1280.0, 720.0)

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	status_label = Label.new()
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	status_label.add_theme_color_override("font_color", UiTheme.COLOR_TEXT)
	status_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.95))
	status_label.add_theme_constant_override("outline_size", 3)
	status_label.text = "Наблюдатель: ожидание…"
	add_child(status_label)
	pause_button = _make_button("Пауза", 96.0)
	pause_button.pressed.connect(func() -> void: pause_pressed.emit())
	add_child(pause_button)
	speed_button = _make_button("Скорость ×1", 96.0)
	speed_button.pressed.connect(func() -> void: speed_pressed.emit())
	add_child(speed_button)
	priority_button = _make_button("Приоритет: Исследовать всё", 232.0)
	priority_button.pressed.connect(func() -> void: priority_pressed.emit())
	add_child(priority_button)
	withdraw_button = _make_button("Отозвать отряд", 136.0)
	withdraw_button.pressed.connect(func() -> void: withdraw_pressed.emit())
	add_child(withdraw_button)
	_layout_for(_last_size)

func _make_button(caption: String, min_width: float) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(min_width, ROW_HEIGHT)
	button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	return button

func set_status(text: String) -> void:
	if status_label != null:
		status_label.text = text

func status_text() -> String:
	return status_label.text if status_label != null else ""

func set_speed(speed: float) -> void:
	if speed_button != null:
		speed_button.text = "Скорость ×%d" % int(round(speed))

func set_priority_title(title: String) -> void:
	if priority_button != null:
		priority_button.text = "Приоритет: %s" % title

func set_paused(paused: bool) -> void:
	if pause_button != null:
		pause_button.text = "Продолжить" if paused else "Пауза"

func set_withdraw_enabled(enabled: bool) -> void:
	if withdraw_button != null:
		withdraw_button.disabled = not enabled

func paused_caption() -> String:
	return pause_button.text if pause_button != null else ""

## Пересчёт раскладки (вызывается WorldScreen при изменении размера).
func layout(available_size: Vector2) -> void:
	_last_size = available_size
	_layout_for(available_size)

func _layout_for(available_size: Vector2) -> void:
	var width := maxf(available_size.x, 320.0)
	var height := maxf(available_size.y, 240.0)
	var content_width := maxf(100.0, width - EDGE_MARGIN * 2.0)
	var single_row := content_width >= 600.0
	var buttons_height := ROW_HEIGHT if single_row else ROW_HEIGHT * 2.0 + ROW_GAP
	# Строка статуса над кнопками.
	var status_height := 24.0
	var status_y := height - EDGE_MARGIN - buttons_height - 4.0 - status_height
	status_label.position = Vector2(EDGE_MARGIN, maxf(0.0, status_y))
	status_label.size = Vector2(content_width, status_height)
	var row_y := height - EDGE_MARGIN - buttons_height
	if single_row:
		var x := EDGE_MARGIN
		_place(pause_button, Vector2(x, row_y), BUTTON_WIDTH_PAUSE)
		x += BUTTON_WIDTH_PAUSE + ROW_GAP
		_place(speed_button, Vector2(x, row_y), BUTTON_WIDTH_SPEED)
		x += BUTTON_WIDTH_SPEED + ROW_GAP
		_place(withdraw_button, Vector2(x, row_y), BUTTON_WIDTH_WITHDRAW)
		x += BUTTON_WIDTH_WITHDRAW + ROW_GAP
		var remaining := maxf(160.0, width - EDGE_MARGIN - x)
		_place(priority_button, Vector2(x, row_y), minf(BUTTON_WIDTH_PRIORITY, remaining))
	else:
		var x2 := EDGE_MARGIN
		_place(pause_button, Vector2(x2, row_y), BUTTON_WIDTH_PAUSE)
		x2 += BUTTON_WIDTH_PAUSE + ROW_GAP
		_place(speed_button, Vector2(x2, row_y), BUTTON_WIDTH_SPEED)
		x2 += BUTTON_WIDTH_SPEED + ROW_GAP
		var withdraw_width := minf(BUTTON_WIDTH_WITHDRAW, maxf(96.0, width - EDGE_MARGIN - x2))
		_place(withdraw_button, Vector2(x2, row_y), withdraw_width)
		_place(priority_button, Vector2(EDGE_MARGIN, row_y + ROW_HEIGHT + ROW_GAP), content_width)

func _place(button: Button, position: Vector2, width: float) -> void:
	if button == null:
		return
	# Сначала минимум (не шире выделенной ширины), затем размер — иначе Button
	# может зажать старый минимум и выйти за границу на узком экране.
	button.custom_minimum_size = Vector2(minf(width, button.custom_minimum_size.x), ROW_HEIGHT)
	button.position = position
	button.size = Vector2(width, ROW_HEIGHT)
