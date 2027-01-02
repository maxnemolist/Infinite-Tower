extends Control
## HubShell — UX-каркас V2.1 (этап N2): постоянный слой поверх автономного
## пространственного хаба «Приют Подножия».
##
## Состав (оригинальная вёрстка, без ассетов сторонних игр):
##  - верхняя панель статуса: золото, этаж/день, место под «Печати Зова» (N3);
##  - нижняя навигация (крупные touch-кнопки ≥48 dp): «Герой»,
##    «Приключение», «Гильдия», «Призыв», «Меню»;
##  - экраны-оверлеи: «Герой» (коллекция + карточка + витрина HeroShowcase),
##    «Отряд» (Party Settings: 4 активных слота + резерв), «Приключение»
##    (карта этажей), «Гильдия» (обзор + переход к существующей панели/дню
##    гильдии), «Призыв» (заглушка-навигация к прежнему призыву; валюта и
##    общий пул — этап N3).
##
## Слой Presentation: не читает файлы, не знает о сессии/сохранениях; получает
## готовые view-модели от контроллера (game.gd) и сообщает о действиях
## сигналами. Правила состава/лимитов применяет GameSession (без дублирования).

const UiTheme = preload("res://scripts/presentation/ui/ui_theme.gd")
const HeroShowcase = preload("res://scripts/presentation/ui/hero_showcase.gd")

signal nav_requested(screen_id: String)
signal back_requested()
signal party_action_requested(action: String, hero_id: String, other_id: String)
signal hero_selected(hero_id: String)
signal adventure_launch_requested(floor_id: String)
# Этап N3b: «Быстрый отчёт» по пройденному этажу и закрытие панели отчёта.
signal adventure_auto_report_requested(floor_id: String)
signal run_report_closed()
signal guild_action_requested(action: String)
signal summons_legacy_requested()
signal summons_action_requested(action: String)
signal hero_spark_requested(hero_id: String)

const NAV_ITEMS := [
	{"id": "hero", "label": "Герой"},
	{"id": "adventure", "label": "Приключение"},
	{"id": "guild", "label": "Гильдия"},
	{"id": "summons", "label": "Призыв"},
	{"id": "menu", "label": "Меню"}
]
const SCREEN_TITLES := {
	"hero": "ГЕРОЙ",
	"party": "ОТРЯД",
	"adventure": "ПРИКЛЮЧЕНИЕ",
	"guild": "ГИЛЬДИЯ",
	"summons": "ПРИЗЫВ"
}
const SCREEN_SUBTITLES := {
	"hero": "Коллекция героев и карточка выбранного",
	"party": "Party Settings: 4 активных слота (лидер + 3 спутника) и резерв",
	"adventure": "Карта этажей Башни Завоевателей",
	"guild": "Обзор гильдии, жители, обучение и переход к панели хаба",
	"summons": "Единый Призыв за Печати Зова: бойцы, рабочие, персонажи без профессии",
	"residents": "Жители гильдии и обучение"
}
const SORT_MODES := ["rarity", "level", "name"]
const SORT_LABELS := {"rarity": "по редкости", "level": "по уровню", "name": "по имени"}
const RARITY_ORDER := {"SSR": 4, "SR": 3, "R": 2, "N": 1}
const ROLE_CAPTIONS := {"tank": "Танк", "support": "Поддержка", "dps": "Урон", "healer": "Лекарь"}
const TOP_BAR_HEIGHT_WIDE := 56.0
const TOP_BAR_HEIGHT_COMPACT := 54.0
const BOTTOM_BAR_HEIGHT_WIDE := 100.0
const BOTTOM_BAR_HEIGHT_COMPACT := 100.0
const SIDE_MARGIN_WIDE := 16.0
const SIDE_MARGIN_COMPACT := 8.0
const HINT_TEXT_WIDE := "Хаб живёт сам: нажмите на здание или маркер, чтобы открыть точку · Esc — меню"
const HINT_TEXT_COMPACT := "Нажмите на здание/маркер · Esc — меню"
const CARD_MIN_WIDTH := 214.0
const CARD_HEIGHT := 64.0

var assets = null
var chrome_mode := "wide"

var _shell_visible := false
var _current_screen := ""
var _status: Dictionary = {}
var _party_view: Dictionary = {}
var _hero_view: Dictionary = {}
var _adventure_view: Dictionary = {}
var _guild_view: Dictionary = {}
var _summons_view: Dictionary = {}
var _sort_mode := "rarity"

var _top_bar: PanelContainer
var _title_label: Label
var _progress_label: Label
var _gold_label: Label
var _echoes_label: Label
var _bottom_bar: PanelContainer
var _hint_label: Label
var _nav_row: HBoxContainer
var nav_buttons: Dictionary = {}

var _screen_root: PanelContainer
var _screen_title: Label
var _screen_subtitle: Label
var _screen_extra_row: HBoxContainer
var _screen_back_button: Button
var _screen_scroll: ScrollContainer
var _screen_content: VBoxContainer

# Touch/мышиная прокрутка экранов хаба: ScrollContainer не получает drag,
# если жест начался на карточке/кнопке (дочерние Control перехватывают
# событие), поэтому обрабатываем жест на уровне HubShell до GUI.
const SCROLL_DRAG_THRESHOLD := 8.0
var _touch_scroll_pointer := -1
var _touch_scroll_dragged := false
var _touch_scroll_start_y := 0.0
var _touch_scroll_last_y := 0.0
var _mouse_scroll_active := false
var _mouse_scroll_dragged := false
var _mouse_scroll_start_y := 0.0
var _mouse_scroll_last_y := 0.0

var _hero_showcase: HeroShowcase
var _hero_collection_row: HFlowContainer
var _hero_selected_box: VBoxContainer
var _hero_message_label: Label

var _party_summary_label: Label
var _party_message_label: Label
var _party_slots_row: HFlowContainer
var _party_reserve_row: HFlowContainer
var _party_sort_button: Button
var party_slot_buttons: Dictionary = {}
var party_demote_buttons: Dictionary = {}
var party_swap_buttons: Dictionary = {}
var reserve_promote_buttons: Dictionary = {}
var reserve_card_buttons: Dictionary = {}

var _adventure_nodes_row: HFlowContainer
var _adventure_message_label: Label
var adventure_launch_buttons: Dictionary = {}
var adventure_auto_report_buttons: Dictionary = {}
# Этап N3b: оверлей отчёта забега/автоотчёта поверх каркаса.
var _report_overlay: PanelContainer
var _report_title: Label
# RichTextLabel с внутренней прокруткой (не раздувает оверлей длинным текстом).
var _report_label: RichTextLabel
var _report_button: Button
var _report_visible := false

var _guild_summary_label: Label
var _guild_message_label: Label
var guild_buttons: Dictionary = {}

var _summons_label: Label
var _summons_legacy_button: Button
var _summons_message_label: Label
var summons_buttons: Dictionary = {}
var hero_spark_button: Button = null
var hero_sparks_label: Label = null
var guild_resident_buttons: Dictionary = {}

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build_top_bar()
	_build_bottom_bar()
	_build_screen_root()
	_build_report_overlay()
	_apply_layout_offsets()

func set_assets(library) -> void:
	assets = library

## Touch/мышиный drag-scroll экранов хаба (карта, отряд, гильдия, призыв):
## перехватываем жест до GUI, чтобы прокрутка работала и с карточек/кнопок.
func _input(event: InputEvent) -> void:
	if not visible or _screen_root == null or not _screen_root.visible or _screen_scroll == null:
		return
	if _report_visible:
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if _touch_scroll_pointer < 0 and _screen_scroll.get_global_rect().has_point(touch.position):
				_touch_scroll_pointer = touch.index
				_touch_scroll_dragged = false
				_touch_scroll_start_y = touch.position.y
				_touch_scroll_last_y = touch.position.y
		elif touch.index == _touch_scroll_pointer:
			var touch_was_dragged := _touch_scroll_dragged
			_touch_scroll_pointer = -1
			_touch_scroll_dragged = false
			if touch_was_dragged:
				viewport.set_input_as_handled()
		return
	if event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _touch_scroll_pointer >= 0 and drag.index == _touch_scroll_pointer:
			var touch_dy := drag.relative.y
			if not _touch_scroll_dragged and absf(drag.position.y - _touch_scroll_start_y) >= SCROLL_DRAG_THRESHOLD:
				_touch_scroll_dragged = true
			if _touch_scroll_dragged:
				_apply_scroll_delta(touch_dy, drag.position.y, true)
				viewport.set_input_as_handled()
			_touch_scroll_last_y = drag.position.y
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT or _touch_scroll_pointer >= 0:
			return
		if button.pressed:
			if _screen_scroll.get_global_rect().has_point(button.position):
				_mouse_scroll_active = true
				_mouse_scroll_dragged = false
				_mouse_scroll_start_y = button.position.y
				_mouse_scroll_last_y = button.position.y
		elif _mouse_scroll_active:
			var mouse_was_dragged := _mouse_scroll_dragged
			_mouse_scroll_active = false
			_mouse_scroll_dragged = false
			if mouse_was_dragged:
				viewport.set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _mouse_scroll_active and _touch_scroll_pointer < 0 and (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			if not _mouse_scroll_dragged and absf(motion.position.y - _mouse_scroll_start_y) >= SCROLL_DRAG_THRESHOLD:
				_mouse_scroll_dragged = true
			if _mouse_scroll_dragged:
				_apply_scroll_delta(motion.relative.y, motion.position.y, false)
				viewport.set_input_as_handled()
			_mouse_scroll_last_y = motion.position.y
		elif _mouse_scroll_active and (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_mouse_scroll_active = false
			_mouse_scroll_dragged = false

func _apply_scroll_delta(delta_y: float, current_y: float, touch_drag: bool) -> void:
	if _screen_scroll == null:
		return
	var bar := _screen_scroll.get_v_scroll_bar()
	if bar == null or bar.max_value <= bar.page:
		return
	var dy := delta_y
	if absf(dy) < 0.001:
		dy = current_y - (_touch_scroll_last_y if touch_drag else _mouse_scroll_last_y)
	if absf(dy) < 0.001:
		return
	_screen_scroll.scroll_vertical = int(round(float(_screen_scroll.scroll_vertical) - dy))

func _cancel_scroll_drag() -> void:
	_touch_scroll_pointer = -1
	_touch_scroll_dragged = false
	_mouse_scroll_active = false
	_mouse_scroll_dragged = false

func _build_top_bar() -> void:
	_top_bar = PanelContainer.new()
	_top_bar.name = "HubShellTopBar"
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_bar.anchor_left = 0.0
	_top_bar.anchor_right = 1.0
	_top_bar.anchor_top = 0.0
	_top_bar.anchor_bottom = 0.0
	add_child(_top_bar)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 4)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_bar.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)
	_title_label = Label.new()
	_title_label.text = "Приют Подножия"
	_title_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_HEADING)
	_title_label.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.clip_text = true
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_title_label)
	_progress_label = Label.new()
	_progress_label.text = "Этаж 1 · День 0"
	_progress_label.add_theme_color_override("font_color", UiTheme.COLOR_TEXT)
	_progress_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_progress_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_progress_label)
	_gold_label = Label.new()
	_gold_label.text = "Золото: 0"
	_gold_label.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	_gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_gold_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_gold_label)
	_echoes_label = Label.new()
	_echoes_label.text = "Печати Зова: скоро"
	_echoes_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	_echoes_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	_echoes_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_echoes_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_echoes_label)

func _build_bottom_bar() -> void:
	_bottom_bar = PanelContainer.new()
	_bottom_bar.name = "HubShellBottomBar"
	_bottom_bar.anchor_left = 0.0
	_bottom_bar.anchor_right = 1.0
	_bottom_bar.anchor_top = 1.0
	_bottom_bar.anchor_bottom = 1.0
	add_child(_bottom_bar)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", SIDE_MARGIN_WIDE)
	margin.add_theme_constant_override("margin_right", SIDE_MARGIN_WIDE)
	margin.add_theme_constant_override("margin_top", 2)
	margin.add_theme_constant_override("margin_bottom", 6)
	_bottom_bar.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	margin.add_child(box)
	_hint_label = Label.new()
	_hint_label.name = "HubShellHint"
	_hint_label.text = HINT_TEXT_WIDE
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 12)
	_hint_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_hint_label)
	_nav_row = HBoxContainer.new()
	_nav_row.name = "HubShellNavRow"
	_nav_row.add_theme_constant_override("separation", 8)
	box.add_child(_nav_row)
	for raw_item in NAV_ITEMS:
		var item: Dictionary = raw_item
		var nav_id := String(item.get("id", ""))
		var button := Button.new()
		button.name = "HubNav_%s" % nav_id
		button.text = String(item.get("label", nav_id))
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(48.0, float(UiTheme.MIN_TOUCH_TARGET))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_nav_pressed.bind(nav_id))
		_nav_row.add_child(button)
		nav_buttons[nav_id] = button

func _build_screen_root() -> void:
	_screen_root = PanelContainer.new()
	_screen_root.name = "HubShellScreen"
	_screen_root.anchor_left = 0.0
	_screen_root.anchor_right = 1.0
	_screen_root.anchor_top = 0.0
	_screen_root.anchor_bottom = 1.0
	_screen_root.visible = false
	add_child(_screen_root)
	var outer_margin := MarginContainer.new()
	outer_margin.add_theme_constant_override("margin_left", 12)
	outer_margin.add_theme_constant_override("margin_right", 12)
	outer_margin.add_theme_constant_override("margin_top", 8)
	outer_margin.add_theme_constant_override("margin_bottom", 8)
	_screen_root.add_child(outer_margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	outer_margin.add_child(box)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	box.add_child(header)
	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 0)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_box)
	_screen_title = Label.new()
	_screen_title.name = "HubShellScreenTitle"
	_screen_title.text = ""
	_screen_title.add_theme_font_size_override("font_size", 20)
	_screen_title.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
	_screen_title.clip_text = true
	title_box.add_child(_screen_title)
	_screen_subtitle = Label.new()
	_screen_subtitle.text = ""
	_screen_subtitle.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	_screen_subtitle.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	_screen_subtitle.clip_text = true
	title_box.add_child(_screen_subtitle)
	_screen_extra_row = HBoxContainer.new()
	_screen_extra_row.add_theme_constant_override("separation", 8)
	header.add_child(_screen_extra_row)
	_screen_back_button = Button.new()
	_screen_back_button.name = "HubShellBackButton"
	_screen_back_button.text = "Назад"
	_screen_back_button.focus_mode = Control.FOCUS_NONE
	_screen_back_button.custom_minimum_size = Vector2(96.0, float(UiTheme.MIN_TOUCH_TARGET))
	_screen_back_button.pressed.connect(_on_back_pressed)
	header.add_child(_screen_back_button)
	_screen_scroll = ScrollContainer.new()
	_screen_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_screen_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_screen_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_screen_scroll)
	_screen_content = VBoxContainer.new()
	_screen_content.name = "HubShellScreenContent"
	_screen_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_screen_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_screen_content.add_theme_constant_override("separation", 8)
	_screen_scroll.add_child(_screen_content)

## Этап N3b: оверлей отчёта забега/автоотчёта (прокручиваемая сводка + «В хаб»).
## Отдельный слой поверх экранов каркаса; не ломает навигацию/карту.
func _build_report_overlay() -> void:
	_report_overlay = PanelContainer.new()
	_report_overlay.name = "HubShellReportOverlay"
	_report_overlay.visible = false
	_report_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_report_overlay)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_report_overlay.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)
	_report_title = Label.new()
	_report_title.name = "HubShellReportTitle"
	_report_title.text = "Отчёт забега"
	_report_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_report_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_report_title.add_theme_font_size_override("font_size", 20)
	_report_title.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
	box.add_child(_report_title)
	_report_label = RichTextLabel.new()
	_report_label.name = "HubShellReportLabel"
	_report_label.bbcode_enabled = false
	_report_label.fit_content = false
	_report_label.scroll_active = true
	_report_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_report_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_report_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_report_label.add_theme_font_size_override("normal_font_size", UiTheme.FONT_SIZE_BODY)
	_report_label.add_theme_color_override("default_color", UiTheme.COLOR_TEXT)
	box.add_child(_report_label)
	_report_button = Button.new()
	_report_button.name = "HubShellReportBackButton"
	_report_button.text = "В хаб"
	_report_button.focus_mode = Control.FOCUS_NONE
	_report_button.custom_minimum_size = Vector2(160.0, float(UiTheme.MIN_TOUCH_TARGET))
	_report_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_report_button.pressed.connect(func() -> void:
		hide_run_report()
		run_report_closed.emit())
	box.add_child(_report_button)

## Показать отчёт забега/автоотчёта (сводка: заголовок + summary_text).
func show_run_report(report: Dictionary) -> void:
	if _report_overlay == null:
		return
	var floor_name := String(report.get("floor_name", "Этаж")).strip_edges()
	var mode_auto := String(report.get("mode", "")) == "auto"
	_report_title.text = ("Быстрый отчёт: %s" if mode_auto else "Итог забега: %s") % floor_name
	var summary := String(report.get("summary_text", "")).strip_edges()
	if summary.is_empty():
		summary = "Забег завершён."
	_report_label.text = summary
	_update_report_text_width()
	_report_overlay.visible = true
	_report_visible = true

## Ширина текста отчёта следует за текущим размером каркаса (wide/compact/ресайз).
func _update_report_text_width() -> void:
	var overlay_width := size.x if size.x > 1.0 else 1280.0
	var text_width := maxf(160.0, overlay_width - 48.0)
	if _report_label != null:
		_report_label.custom_minimum_size = Vector2(text_width, 0.0)
	if _report_title != null:
		_report_title.custom_minimum_size = Vector2(text_width, 0.0)

func hide_run_report() -> void:
	if _report_overlay != null:
		_report_overlay.visible = false
	_report_visible = false

func is_run_report_visible() -> bool:
	return _report_visible and _report_overlay != null and _report_overlay.visible

func _apply_layout_offsets() -> void:
	var compact := chrome_mode == "compact"
	var top_h := TOP_BAR_HEIGHT_COMPACT if compact else TOP_BAR_HEIGHT_WIDE
	var bottom_h := BOTTOM_BAR_HEIGHT_COMPACT if compact else BOTTOM_BAR_HEIGHT_WIDE
	_top_bar.offset_left = 0.0
	_top_bar.offset_right = 0.0
	_top_bar.offset_top = 0.0
	_top_bar.offset_bottom = top_h
	_bottom_bar.offset_left = 0.0
	_bottom_bar.offset_right = 0.0
	_bottom_bar.offset_top = -bottom_h
	_bottom_bar.offset_bottom = 0.0
	_screen_root.offset_left = 0.0
	_screen_root.offset_right = 0.0
	_screen_root.offset_top = top_h + 4.0
	_screen_root.offset_bottom = -(bottom_h + 4.0)
	if _report_overlay != null:
		_report_overlay.anchor_left = 0.0
		_report_overlay.anchor_right = 1.0
		_report_overlay.anchor_top = 0.0
		_report_overlay.anchor_bottom = 1.0
		_report_overlay.offset_left = 12.0
		_report_overlay.offset_right = -12.0
		_report_overlay.offset_top = top_h + 8.0
		_report_overlay.offset_bottom = -(bottom_h + 8.0)
	if _report_visible:
		_update_report_text_width()
	var side := SIDE_MARGIN_COMPACT if compact else SIDE_MARGIN_WIDE
	var bottom_margin := _bottom_bar.get_child(0) as MarginContainer
	if bottom_margin != null:
		bottom_margin.add_theme_constant_override("margin_left", int(side))
		bottom_margin.add_theme_constant_override("margin_right", int(side))
	_hint_label.text = HINT_TEXT_COMPACT if compact else HINT_TEXT_WIDE
	if _top_bar.get_child_count() > 0:
		var top_margin := _top_bar.get_child(0) as MarginContainer
		if top_margin != null:
			top_margin.add_theme_constant_override("margin_left", int(side))
			top_margin.add_theme_constant_override("margin_right", int(side))

# --- Публичный API (контроллер/тесты) --------------------------------------------

## Режим раскладки ("wide"/"compact") — адаптивные отступы и подсказка.
func set_layout_mode(mode: String) -> void:
	chrome_mode = "compact" if mode == "compact" else "wide"
	_apply_layout_offsets()

func set_shell_visible(visible_flag: bool) -> void:
	_shell_visible = visible_flag
	visible = visible_flag
	if not visible_flag:
		hide_run_report()
		close_screen()
	else:
		_refresh_nav_state()

func is_shell_visible() -> bool:
	return _shell_visible

func set_status(data: Dictionary) -> void:
	_status = data.duplicate(true)
	var gold := int(_status.get("gold", 0))
	_gold_label.text = "Золото: %d" % gold
	# Этап N3a: реальный баланс Печатей Зова в верхней панели хаба.
	if _status.has("seals"):
		_echoes_label.text = "Печати Зова: %d" % maxi(0, int(_status.get("seals", 0)))
		_echoes_label.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	else:
		_echoes_label.text = "Печати Зова: 0"
		_echoes_label.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	var floor_value := int(_status.get("floor", 1))
	var day := int(_status.get("day", 0))
	if bool(_status.get("solo", false)):
		_progress_label.text = "Этаж %d · День %d" % [floor_value, day]
	else:
		_progress_label.text = "Этаж %d · День %d" % [floor_value, day]
	_title_label.text = "Приют" if chrome_mode == "compact" else "Приют Подножия"
	if bool(_status.get("guild_locked", false)):
		_title_label.text = "Приют · сольный этап"
	else:
		_title_label.text = "Приют" if chrome_mode == "compact" else "Приют Подножия"

func open_screen(screen_id: String) -> void:
	var normalized := screen_id.strip_edges()
	if not SCREEN_TITLES.has(normalized):
		close_screen()
		return
	# Смена экрана закрывает оверлей отчёта (не висит поверх другого экрана).
	hide_run_report()
	_current_screen = normalized
	_screen_root.visible = true
	_screen_title.text = String(SCREEN_TITLES.get(normalized, normalized.to_upper()))
	_screen_subtitle.text = String(SCREEN_SUBTITLES.get(normalized, ""))
	_clear_extra_buttons()
	match normalized:
		"party":
			_add_extra_button("К герою", func() -> void: nav_requested.emit("hero"))
		"hero":
			_add_extra_button("Отряд (4 слота)", func() -> void: nav_requested.emit("party"))
		"guild":
			_add_extra_button("Отряд (4 слота)", func() -> void: nav_requested.emit("party"))
	_refresh_nav_state()
	_rebuild_current_screen()

func close_screen() -> void:
	hide_run_report()
	_current_screen = ""
	if _screen_root != null:
		_screen_root.visible = false
	_refresh_nav_state()

func current_screen() -> String:
	return _current_screen

func has_open_screen() -> bool:
	return not _current_screen.is_empty()

func _on_nav_pressed(screen_id: String) -> void:
	nav_requested.emit(screen_id)

func _on_back_pressed() -> void:
	back_requested.emit()

func _add_extra_button(caption: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(96.0, float(UiTheme.MIN_TOUCH_TARGET))
	button.pressed.connect(callback)
	_screen_extra_row.add_child(button)

func _clear_extra_buttons() -> void:
	for child in _screen_extra_row.get_children():
		child.queue_free()

func _refresh_nav_state() -> void:
	for raw_key in nav_buttons.keys():
		var key := String(raw_key)
		var button: Button = nav_buttons[key]
		if button == null or not is_instance_valid(button):
			continue
		var active := key == _current_screen or (key == "hero" and _current_screen == "party")
		button.modulate = Color(1.0, 1.0, 1.0) if not active else Color(0.85, 1.0, 1.0)

# --- View-модели данных ------------------------------------------------------------

func set_party_view(view: Dictionary) -> void:
	_party_view = view.duplicate(true)
	if _current_screen == "party":
		_build_party_screen()

func set_hero_view(view: Dictionary) -> void:
	_hero_view = view.duplicate(true)
	if _current_screen == "hero":
		_build_hero_screen()

func set_adventure_view(view: Dictionary) -> void:
	_adventure_view = view.duplicate(true)
	if _current_screen == "adventure":
		_build_adventure_screen()

func set_guild_view(view: Dictionary) -> void:
	_guild_view = view.duplicate(true)
	if _current_screen == "guild":
		_build_guild_screen()

func set_summons_view(view: Dictionary) -> void:
	_summons_view = view.duplicate(true)
	if _current_screen == "summons":
		_build_summons_screen()

func _reset_dynamic_refs() -> void:
	party_slot_buttons.clear()
	party_demote_buttons.clear()
	party_swap_buttons.clear()
	reserve_promote_buttons.clear()
	reserve_card_buttons.clear()
	adventure_launch_buttons.clear()
	adventure_auto_report_buttons.clear()
	guild_buttons.clear()
	summons_buttons.clear()
	guild_resident_buttons.clear()
	hero_spark_button = null
	hero_sparks_label = null

func _clear_content() -> void:
	_cancel_scroll_drag()
	for child in _screen_content.get_children():
		if child == _hero_showcase:
			_screen_content.remove_child(child)
			continue
		child.queue_free()

func _rebuild_current_screen() -> void:
	_clear_content()
	party_slot_buttons.clear()
	party_demote_buttons.clear()
	party_swap_buttons.clear()
	reserve_promote_buttons.clear()
	reserve_card_buttons.clear()
	adventure_launch_buttons.clear()
	adventure_auto_report_buttons.clear()
	guild_buttons.clear()
	summons_buttons.clear()
	guild_resident_buttons.clear()
	_hero_collection_row = null
	_hero_selected_box = null
	_party_slots_row = null
	_party_reserve_row = null
	_adventure_nodes_row = null
	_summons_legacy_button = null
	_summons_message_label = null
	hero_spark_button = null
	hero_sparks_label = null
	match _current_screen:
		"hero":
			_build_hero_screen()
		"party":
			_build_party_screen()
		"adventure":
			_build_adventure_screen()
		"guild":
			_build_guild_screen()
		"summons":
			_build_summons_screen()
		_:
			pass

# --- Герой ---------------------------------------------------------------------

func _build_hero_screen() -> void:
	_clear_content()
	_hero_collection_row = null
	_hero_selected_box = null
	_reset_dynamic_refs()
	var entries: Array = _hero_view.get("entries", []) as Array
	var selected: Dictionary = _hero_view.get("selected", {}) if typeof(_hero_view.get("selected", null)) == TYPE_DICTIONARY else {}
	var heading := Label.new()
	heading.text = "КОЛЛЕКЦИЯ (%d)" % entries.size()
	heading.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	heading.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	_screen_content.add_child(heading)
	_hero_collection_row = HFlowContainer.new()
	_hero_collection_row.name = "HeroCollectionRow"
	_hero_collection_row.add_theme_constant_override("h_separation", 6)
	_hero_collection_row.add_theme_constant_override("v_separation", 6)
	_screen_content.add_child(_hero_collection_row)
	for raw_entry in entries:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var hero_id := String(entry.get("hero_id", "")).strip_edges()
		var card := _make_card_button(_entry_card_text(entry, true), entry.get("portrait", null))
		card.name = "HeroCard_%s" % hero_id
		var is_selected := hero_id == String(selected.get("hero_id", "")) and not hero_id.is_empty()
		if is_selected:
			card.modulate = Color(0.85, 1.0, 1.0)
		card.pressed.connect(func() -> void: hero_selected.emit(hero_id))
		_hero_collection_row.add_child(card)
	var detail_panel := PanelContainer.new()
	detail_panel.name = "HeroDetailPanel"
	detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_screen_content.add_child(detail_panel)
	_hero_selected_box = VBoxContainer.new()
	_hero_selected_box.add_theme_constant_override("separation", 6)
	detail_panel.add_child(_hero_selected_box)
	if selected.is_empty():
		var empty := Label.new()
		empty.text = "Герой не выбран."
		empty.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
		_hero_selected_box.add_child(empty)
		return
	var header_row := HFlowContainer.new()
	header_row.add_theme_constant_override("h_separation", 12)
	header_row.add_theme_constant_override("v_separation", 8)
	_hero_selected_box.add_child(header_row)
	var portrait := TextureRect.new()
	portrait.name = "HeroDetailPortrait"
	portrait.custom_minimum_size = Vector2(96.0, 128.0)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if selected.get("portrait", null) is Texture2D:
		portrait.texture = selected.get("portrait", null)
	header_row.add_child(portrait)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	header_row.add_child(info)
	var name_label := Label.new()
	name_label.name = "HeroDetailName"
	name_label.text = String(selected.get("name", "Герой"))
	name_label.add_theme_font_size_override("font_size", 20)
	name_label.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(name_label)
	var title_label := Label.new()
	title_label.text = String(selected.get("title", ""))
	title_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	title_label.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(title_label)
	var meta_label := Label.new()
	meta_label.name = "HeroDetailMeta"
	meta_label.text = String(selected.get("meta_text", ""))
	meta_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(meta_label)
	var stats_label := Label.new()
	stats_label.name = "HeroDetailStats"
	stats_label.text = String(selected.get("stats_text", ""))
	stats_label.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(stats_label)
	var detail_text := Label.new()
	detail_text.name = "HeroDetailText"
	detail_text.text = String(selected.get("detail_text", ""))
	detail_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_screen_content.add_child(detail_text)
	# Этап N3a: искры развития выбранного героя; для бойца ростера — вложение.
	var sparks_row := HFlowContainer.new()
	sparks_row.name = "HeroSparksRow"
	sparks_row.add_theme_constant_override("h_separation", 8)
	sparks_row.add_theme_constant_override("v_separation", 6)
	_screen_content.add_child(sparks_row)
	hero_sparks_label = Label.new()
	hero_sparks_label.name = "HeroSparksLabel"
	var sparks_text := "Искры развития: %d" % int(selected.get("sparks", 0))
	if bool(selected.get("is_roster_hero", false)):
		sparks_text += " · вложение: %d искр → +%d XP" % [int(selected.get("sparks_cost", 0)), int(selected.get("sparks_xp", 0))]
	var sparks_hint := String(selected.get("sparks_hint", "")).strip_edges()
	if not sparks_hint.is_empty():
		sparks_text += " · %s" % sparks_hint
	hero_sparks_label.text = sparks_text
	hero_sparks_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hero_sparks_label.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	sparks_row.add_child(hero_sparks_label)
	if bool(selected.get("is_roster_hero", false)):
		hero_spark_button = Button.new()
		hero_spark_button.name = "HeroInvestSparks"
		hero_spark_button.text = "Вложить искры (%d → +%d XP)" % [int(selected.get("sparks_cost", 0)), int(selected.get("sparks_xp", 0))]
		hero_spark_button.focus_mode = Control.FOCUS_NONE
		hero_spark_button.custom_minimum_size = Vector2(220.0, float(UiTheme.MIN_TOUCH_TARGET))
		hero_spark_button.disabled = not bool(selected.get("can_invest_sparks", false))
		var invest_hero_id := String(selected.get("hero_id", "")).strip_edges()
		hero_spark_button.pressed.connect(func() -> void: hero_spark_requested.emit(invest_hero_id))
		sparks_row.add_child(hero_spark_button)
	var hero_message := String(_hero_view.get("message", "")).strip_edges()
	if not hero_message.is_empty():
		var hero_message_label := Label.new()
		hero_message_label.name = "HeroMessageLabel"
		hero_message_label.text = hero_message
		hero_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hero_message_label.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
		_screen_content.add_child(hero_message_label)
	# Витрина HeroShowcase (авторский комплект: full_art/карточка/иконка/спрайты
	# и анимации по манифесту). Для не-authored героев показывает пустое состояние.
	if _hero_showcase == null:
		_hero_showcase = HeroShowcase.new()
		_hero_showcase.name = "HubHeroShowcase"
		_hero_showcase.set_assets(assets)
	if _hero_showcase.get_parent() != null:
		_hero_showcase.get_parent().remove_child(_hero_showcase)
	_screen_content.add_child(_hero_showcase)
	var authored_view: Dictionary = selected.get("authored_view", {}) if typeof(selected.get("authored_view", null)) == TYPE_DICTIONARY else {}
	_hero_showcase.show_hero(authored_view)

func _entry_card_text(entry: Dictionary, with_location: bool) -> String:
	var parts: Array[String] = []
	var name_text := String(entry.get("name", "Герой"))
	var rarity := String(entry.get("rarity", ""))
	var level := int(entry.get("level", 1))
	var class_text := String(entry.get("class_caption", entry.get("class", "")))
	parts.append(name_text)
	parts.append("%s · %s · Ур.%d" % [class_text, rarity, level] if not class_text.is_empty() else "%s · Ур.%d" % [rarity, level])
	parts.append("HP %d/%d · АТК %d · ЗАЩ %d" % [
		int(entry.get("hp", 0)), int(entry.get("max_hp", 0)),
		int(entry.get("attack", 0)), int(entry.get("defense", 0))
	])
	if with_location:
		parts.append("В отряде" if bool(entry.get("in_party", false)) else "Резерв")
	return "\n".join(parts)

func _make_card_button(text: String, portrait: Variant) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size = Vector2(CARD_MIN_WIDTH, CARD_HEIGHT)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if portrait is Texture2D:
		button.icon = portrait as Texture2D
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_constant_override("icon_max_width", 44)
	return button

# --- Отряд (Party Settings, 4 слота) ------------------------------------------------

func _build_party_screen() -> void:
	_clear_content()
	party_slot_buttons.clear()
	party_demote_buttons.clear()
	party_swap_buttons.clear()
	reserve_promote_buttons.clear()
	reserve_card_buttons.clear()
	_party_slots_row = null
	_party_reserve_row = null
	_party_summary_label = Label.new()
	_party_summary_label.name = "PartySummaryLabel"
	var party_list: Array = _party_view.get("party", []) as Array
	var reserve_list: Array = _party_view.get("reserve", []) as Array
	var party_max := int(_party_view.get("party_max", 4))
	var reserve_max := int(_party_view.get("reserve_max", 0))
	_party_summary_label.text = "Активный отряд: %d/%d · Резерв: %d/%d" % [party_list.size(), party_max, reserve_list.size(), reserve_max]
	_party_summary_label.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	_screen_content.add_child(_party_summary_label)
	_party_message_label = Label.new()
	_party_message_label.name = "PartyMessageLabel"
	_party_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var message_text := String(_party_view.get("message", "")).strip_edges()
	_party_message_label.text = message_text
	_party_message_label.visible = not message_text.is_empty()
	var is_error := bool(_party_view.get("message_is_error", false))
	_party_message_label.add_theme_color_override("font_color", UiTheme.COLOR_DANGER if is_error else UiTheme.COLOR_ACCENT)
	_screen_content.add_child(_party_message_label)
	var party_heading := Label.new()
	party_heading.text = "АКТИВНЫЙ ОТРЯД (%d СЛОТА: ЛИДЕР + 3)" % party_max
	party_heading.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	party_heading.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	_screen_content.add_child(party_heading)
	_party_slots_row = HFlowContainer.new()
	_party_slots_row.name = "PartySlotsRow"
	_party_slots_row.add_theme_constant_override("h_separation", 8)
	_party_slots_row.add_theme_constant_override("v_separation", 8)
	_screen_content.add_child(_party_slots_row)
	var selected_hero := String(_party_view.get("selected_hero_id", "")).strip_edges()
	var selected_in_reserve := false
	for raw_reserve in reserve_list:
		if typeof(raw_reserve) == TYPE_DICTIONARY and String((raw_reserve as Dictionary).get("hero_id", "")).strip_edges() == selected_hero and not selected_hero.is_empty():
			selected_in_reserve = true
			break
	var guild_locked := bool(_party_view.get("guild_locked", false))
	var reserve_full := bool(_party_view.get("reserve_full", false))
	for slot_index in range(party_max):
		var slot_card := PanelContainer.new()
		slot_card.name = "PartySlot_%d" % slot_index
		slot_card.custom_minimum_size = Vector2(250.0, 0.0)
		slot_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_party_slots_row.add_child(slot_card)
		var slot_box := VBoxContainer.new()
		slot_box.add_theme_constant_override("separation", 4)
		slot_card.add_child(slot_box)
		var slot_caption := "Лидер" if slot_index == 0 else "Слот %d" % (slot_index + 1)
		var slot_heading := Label.new()
		slot_heading.text = slot_caption.to_upper()
		slot_heading.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
		slot_heading.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
		slot_box.add_child(slot_heading)
		if slot_index >= party_list.size() or typeof(party_list[slot_index]) != TYPE_DICTIONARY:
			var empty_label := Label.new()
			empty_label.text = "Пустой слот\nВозьмите героя из резерва"
			empty_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
			slot_box.add_child(empty_label)
			continue
		var entry: Dictionary = party_list[slot_index]
		var hero_id := String(entry.get("hero_id", "")).strip_edges()
		var card := _make_card_button(_entry_card_text(entry, false), entry.get("portrait", null))
		card.name = "PartyCard_%s" % hero_id
		card.custom_minimum_size = Vector2(220.0, 92.0)
		if hero_id == selected_hero:
			card.modulate = Color(0.85, 1.0, 1.0)
		card.pressed.connect(func() -> void: party_action_requested.emit("select", hero_id, ""))
		slot_box.add_child(card)
		party_slot_buttons[hero_id] = card
		var actions_row := HBoxContainer.new()
		actions_row.add_theme_constant_override("separation", 6)
		slot_box.add_child(actions_row)
		var demote_button := Button.new()
		demote_button.name = "PartyDemote_%s" % hero_id
		demote_button.text = "В резерв"
		demote_button.focus_mode = Control.FOCUS_NONE
		demote_button.custom_minimum_size = Vector2(88.0, float(UiTheme.MIN_TOUCH_TARGET))
		demote_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var demote_disabled := guild_locked or party_list.size() <= 1 or reserve_full
		demote_button.disabled = demote_disabled
		demote_button.tooltip_text = "В отряде должен остаться хотя бы один герой" if party_list.size() <= 1 else ("Резерв заполнен" if reserve_full else "")
		demote_button.pressed.connect(func() -> void: party_action_requested.emit("demote", hero_id, ""))
		actions_row.add_child(demote_button)
		party_demote_buttons[hero_id] = demote_button
		var swap_button := Button.new()
		swap_button.name = "PartySwap_%s" % hero_id
		swap_button.text = "Заменить"
		swap_button.focus_mode = Control.FOCUS_NONE
		swap_button.custom_minimum_size = Vector2(88.0, float(UiTheme.MIN_TOUCH_TARGET))
		swap_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var swap_disabled := guild_locked or not selected_in_reserve or selected_hero == hero_id
		swap_button.disabled = swap_disabled
		swap_button.tooltip_text = "Сначала выберите героя в резерве" if swap_disabled else "Заменить на выбранного героя резерва"
		swap_button.pressed.connect(func() -> void: party_action_requested.emit("swap", selected_hero, hero_id))
		actions_row.add_child(swap_button)
		party_swap_buttons[hero_id] = swap_button
	var reserve_heading_row := HBoxContainer.new()
	reserve_heading_row.add_theme_constant_override("separation", 8)
	_screen_content.add_child(reserve_heading_row)
	var reserve_heading := Label.new()
	reserve_heading.text = "РЕЗЕРВ И КОЛЛЕКЦИЯ (%d)" % reserve_list.size()
	reserve_heading.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	reserve_heading.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	reserve_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reserve_heading_row.add_child(reserve_heading)
	_party_sort_button = Button.new()
	_party_sort_button.name = "PartySortButton"
	_party_sort_button.text = "Сортировка: %s" % String(SORT_LABELS.get(_sort_mode, _sort_mode))
	_party_sort_button.focus_mode = Control.FOCUS_NONE
	_party_sort_button.custom_minimum_size = Vector2(160.0, float(UiTheme.MIN_TOUCH_TARGET))
	_party_sort_button.pressed.connect(_cycle_sort_mode)
	reserve_heading_row.add_child(_party_sort_button)
	_party_reserve_row = HFlowContainer.new()
	_party_reserve_row.name = "PartyReserveRow"
	_party_reserve_row.add_theme_constant_override("h_separation", 8)
	_party_reserve_row.add_theme_constant_override("v_separation", 8)
	_screen_content.add_child(_party_reserve_row)
	if reserve_list.is_empty():
		var no_reserve := Label.new()
		no_reserve.text = "Резерв пуст — призовите героев или снимите героя из отряда."
		no_reserve.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
		_screen_content.add_child(no_reserve)
		return
	var sorted_reserve: Array = _sorted_reserve(reserve_list)
	var party_full := party_list.size() >= party_max
	for raw_entry in sorted_reserve:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var hero_id := String(entry.get("hero_id", "")).strip_edges()
		var reserve_card := PanelContainer.new()
		reserve_card.name = "ReserveSlot_%s" % hero_id
		reserve_card.custom_minimum_size = Vector2(250.0, 0.0)
		reserve_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_party_reserve_row.add_child(reserve_card)
		var reserve_box := VBoxContainer.new()
		reserve_box.add_theme_constant_override("separation", 4)
		reserve_card.add_child(reserve_box)
		var card := _make_card_button(_entry_card_text(entry, false), entry.get("portrait", null))
		card.name = "ReserveCard_%s" % hero_id
		card.custom_minimum_size = Vector2(220.0, 64.0)
		if hero_id == selected_hero:
			card.modulate = Color(0.85, 1.0, 1.0)
		card.pressed.connect(func() -> void: party_action_requested.emit("select", hero_id, ""))
		reserve_box.add_child(card)
		reserve_card_buttons[hero_id] = card
		var promote_button := Button.new()
		promote_button.name = "ReservePromote_%s" % hero_id
		promote_button.text = "В отряд" if not party_full else "В отряд (отряд полон)"
		promote_button.focus_mode = Control.FOCUS_NONE
		promote_button.custom_minimum_size = Vector2(88.0, float(UiTheme.MIN_TOUCH_TARGET))
		var promote_disabled := guild_locked or party_full
		promote_button.disabled = promote_disabled
		promote_button.tooltip_text = "Отряд заполнен (4/4): снимите героя в резерв или используйте «Заменить»" if party_full else ""
		promote_button.pressed.connect(func() -> void: party_action_requested.emit("promote", hero_id, ""))
		reserve_box.add_child(promote_button)
		reserve_promote_buttons[hero_id] = promote_button

func _sorted_reserve(reserve_list: Array) -> Array:
	var result: Array = reserve_list.duplicate()
	if _sort_mode == "name":
		result.sort_custom(func(a: Variant, b: Variant) -> bool:
			var a_name := String((a as Dictionary).get("name", "")) if typeof(a) == TYPE_DICTIONARY else ""
			var b_name := String((b as Dictionary).get("name", "")) if typeof(b) == TYPE_DICTIONARY else ""
			if a_name == b_name:
				return String((a as Dictionary).get("hero_id", "")) < String((b as Dictionary).get("hero_id", ""))
			return a_name < b_name
		)
		return result
	if _sort_mode == "level":
		result.sort_custom(func(a: Variant, b: Variant) -> bool:
			var a_level := int((a as Dictionary).get("level", 1)) if typeof(a) == TYPE_DICTIONARY else 1
			var b_level := int((b as Dictionary).get("level", 1)) if typeof(b) == TYPE_DICTIONARY else 1
			if a_level == b_level:
				return String((a as Dictionary).get("hero_id", "")) < String((b as Dictionary).get("hero_id", ""))
			return a_level > b_level
		)
		return result
	result.sort_custom(func(a: Variant, b: Variant) -> bool:
		var a_rank := int(RARITY_ORDER.get(String((a as Dictionary).get("rarity", "")) if typeof(a) == TYPE_DICTIONARY else "", 0))
		var b_rank := int(RARITY_ORDER.get(String((b as Dictionary).get("rarity", "")) if typeof(b) == TYPE_DICTIONARY else "", 0))
		if a_rank == b_rank:
			return String((a as Dictionary).get("hero_id", "")) < String((b as Dictionary).get("hero_id", ""))
		return a_rank > b_rank
	)
	return result

func _cycle_sort_mode() -> void:
	var index := SORT_MODES.find(_sort_mode)
	_sort_mode = String(SORT_MODES[(index + 1) % SORT_MODES.size()]) if index >= 0 else String(SORT_MODES[0])
	_build_party_screen()

# --- Приключение (карта этажей) ---------------------------------------------------

func _build_adventure_screen() -> void:
	_clear_content()
	adventure_launch_buttons.clear()
	adventure_auto_report_buttons.clear()
	_adventure_nodes_row = null
	var intro := Label.new()
	intro.text = "Отправьте отряд на этаж — экспедиция идёт автономно, вы наблюдаете и отдаёте приказы. За первое прохождение — уникальная награда; за повторные — награда повтора и звёзды (1★ завершение, 2★ все сундуки, 3★ тайник). Для пройденного этажа доступен «Быстрый отчёт»."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	_screen_content.add_child(intro)
	_adventure_message_label = Label.new()
	_adventure_message_label.name = "AdventureMessageLabel"
	var message_text := String(_adventure_view.get("message", "")).strip_edges()
	_adventure_message_label.text = message_text
	_adventure_message_label.visible = not message_text.is_empty()
	_adventure_message_label.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
	_adventure_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_screen_content.add_child(_adventure_message_label)
	_adventure_nodes_row = HFlowContainer.new()
	_adventure_nodes_row.name = "AdventureNodesRow"
	_adventure_nodes_row.add_theme_constant_override("h_separation", 10)
	_adventure_nodes_row.add_theme_constant_override("v_separation", 10)
	_screen_content.add_child(_adventure_nodes_row)
	for raw_node in (_adventure_view.get("nodes", []) as Array):
		if typeof(raw_node) != TYPE_DICTIONARY:
			continue
		var node: Dictionary = raw_node
		var floor_id := String(node.get("floor_id", "")).strip_edges()
		var locked := bool(node.get("locked", false))
		var card := PanelContainer.new()
		card.name = "AdventureNode_%s" % floor_id
		card.custom_minimum_size = Vector2(300.0, 0.0)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_adventure_nodes_row.add_child(card)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		card.add_child(box)
		var name_label := Label.new()
		name_label.text = String(node.get("name", floor_id))
		name_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_HEADING)
		name_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED if locked else UiTheme.COLOR_ACCENT)
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(name_label)
		var desc_label := Label.new()
		desc_label.text = String(node.get("description", ""))
		desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
		desc_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
		box.add_child(desc_label)
		var difficulty_label := Label.new()
		difficulty_label.text = String(node.get("difficulty_text", ""))
		difficulty_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
		box.add_child(difficulty_label)
		var stars_label := Label.new()
		stars_label.name = "AdventureStars_%s" % floor_id
		stars_label.text = String(node.get("stars_text", "☆☆☆ · 0★"))
		stars_label.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
		box.add_child(stars_label)
		var badge_text := String(node.get("badge_text", "")).strip_edges()
		if not badge_text.is_empty():
			var badge_label := Label.new()
			badge_label.name = "AdventureBadge_%s" % floor_id
			badge_label.text = badge_text
			badge_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
			badge_label.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT if bool(node.get("first_clear", false)) else UiTheme.COLOR_MUTED)
			badge_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(badge_label)
		var status_label := Label.new()
		status_label.name = "AdventureStatus_%s" % floor_id
		status_label.text = String(node.get("status_text", ""))
		status_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
		status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(status_label)
		var launch_button := Button.new()
		launch_button.name = "AdventureLaunch_%s" % floor_id
		launch_button.text = String(node.get("launch_label", "Скоро" if locked else "Отправить отряд"))
		launch_button.focus_mode = Control.FOCUS_NONE
		launch_button.custom_minimum_size = Vector2(160.0, float(UiTheme.MIN_TOUCH_TARGET))
		launch_button.disabled = locked or not bool(node.get("can_launch", false))
		launch_button.pressed.connect(func() -> void: adventure_launch_requested.emit(floor_id))
		box.add_child(launch_button)
		adventure_launch_buttons[floor_id] = launch_button
		var auto_label := String(node.get("auto_report_label", "")).strip_edges()
		if not auto_label.is_empty():
			var auto_button := Button.new()
			auto_button.name = "AdventureAutoReport_%s" % floor_id
			auto_button.text = auto_label
			auto_button.focus_mode = Control.FOCUS_NONE
			auto_button.custom_minimum_size = Vector2(160.0, float(UiTheme.MIN_TOUCH_TARGET))
			auto_button.disabled = not bool(node.get("can_auto_report", false))
			auto_button.tooltip_text = String(node.get("auto_report_hint", ""))
			auto_button.pressed.connect(func() -> void: adventure_auto_report_requested.emit(floor_id))
			box.add_child(auto_button)
			adventure_auto_report_buttons[floor_id] = auto_button

# --- Гильдия ----------------------------------------------------------------------

func _build_guild_screen() -> void:
	_clear_content()
	guild_buttons.clear()
	# Ссылки на кнопки жителей пересоздаются вместе с экраном (иначе после
	# обучения/назначения остаются ключи уже удалённых кнопок).
	guild_resident_buttons.clear()
	_guild_summary_label = Label.new()
	_guild_summary_label.name = "GuildSummaryLabel"
	_guild_summary_label.text = String(_guild_view.get("summary_text", ""))
	_guild_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_screen_content.add_child(_guild_summary_label)
	_guild_message_label = Label.new()
	_guild_message_label.name = "GuildMessageLabel"
	var message_text := String(_guild_view.get("message", "")).strip_edges()
	_guild_message_label.text = message_text
	_guild_message_label.visible = not message_text.is_empty()
	_guild_message_label.add_theme_color_override("font_color", UiTheme.COLOR_DANGER if bool(_guild_view.get("message_is_error", false)) else UiTheme.COLOR_ACCENT)
	_guild_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_screen_content.add_child(_guild_message_label)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 8)
	_screen_content.add_child(row)
	var guild_locked := bool(_guild_view.get("guild_locked", false))
	var day_button := _make_screen_action_button("Прожить день гильдии", "guild_day", guild_locked)
	day_button.tooltip_text = String(_guild_view.get("lock_hint", "")) if guild_locked else ""
	row.add_child(day_button)
	guild_buttons["guild_day"] = day_button
	var hub_button := _make_screen_action_button("Точки хаба, жители и профессии", "hub_panel", false)
	row.add_child(hub_button)
	guild_buttons["hub_panel"] = hub_button
	var party_button := _make_screen_action_button("Состав отряда (4 слота)", "open_party", false)
	row.add_child(party_button)
	guild_buttons["open_party"] = party_button
	var locations_heading := Label.new()
	locations_heading.text = "ТОЧКИ ХАБА (все 10 точек доступны из меню; в пространственной сцене маркеры — в текущей комнате)"
	locations_heading.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	locations_heading.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	locations_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_screen_content.add_child(locations_heading)
	var locations_row := HFlowContainer.new()
	locations_row.name = "GuildHubLocationsRow"
	locations_row.add_theme_constant_override("h_separation", 6)
	locations_row.add_theme_constant_override("v_separation", 6)
	_screen_content.add_child(locations_row)
	for raw_location in (_guild_view.get("locations", []) as Array):
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location_entry: Dictionary = raw_location
		var location_id := String(location_entry.get("id", "")).strip_edges()
		if location_id.is_empty():
			continue
		var location_button := Button.new()
		location_button.name = "GuildLocation_%s" % location_id
		location_button.text = String(location_entry.get("name", location_id))
		location_button.focus_mode = Control.FOCUS_NONE
		location_button.custom_minimum_size = Vector2(120.0, float(UiTheme.MIN_TOUCH_TARGET))
		location_button.pressed.connect(func() -> void: guild_action_requested.emit("open_location|%s" % location_id))
		locations_row.add_child(location_button)
		guild_buttons["location|%s" % location_id] = location_button
	var hint := Label.new()
	hint.text = "Панель хаба — существующая панель точек: призыв, таверна, лавка, задания, шатёр, кузница, кухня, мастерская, лазарет, Врата."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	hint.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	_screen_content.add_child(hint)
	# Этап N3a: жители гильдии (включая авторских не-бойцов), обучение профессии/классу.
	var residents_heading := Label.new()
	residents_heading.name = "GuildResidentsHeading"
	residents_heading.text = String(_guild_view.get("residents_heading", "ЖИТЕЛИ ГИЛЬДИИ"))
	residents_heading.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	residents_heading.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	residents_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_screen_content.add_child(residents_heading)
	var residents_list: Array = _guild_view.get("residents", []) as Array
	if residents_list.is_empty():
		var empty_residents := Label.new()
		empty_residents.text = "Жителей пока нет: призовите рабочих или персонажей без профессии в «Призыве»."
		empty_residents.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_residents.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
		_screen_content.add_child(empty_residents)
	for raw_resident in residents_list:
		if typeof(raw_resident) != TYPE_DICTIONARY:
			continue
		var resident_entry: Dictionary = raw_resident
		var resident_id := String(resident_entry.get("id", "")).strip_edges()
		if resident_id.is_empty():
			continue
		var card := PanelContainer.new()
		card.name = "GuildResident_%s" % resident_id
		_screen_content.add_child(card)
		var card_box := VBoxContainer.new()
		card_box.add_theme_constant_override("separation", 4)
		card.add_child(card_box)
		var top_row := HBoxContainer.new()
		top_row.add_theme_constant_override("separation", 8)
		card_box.add_child(top_row)
		if resident_entry.get("portrait", null) is Texture2D:
			var portrait := TextureRect.new()
			portrait.custom_minimum_size = Vector2(40.0, 40.0)
			portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			portrait.texture = resident_entry.get("portrait", null)
			top_row.add_child(portrait)
		var text_label := Label.new()
		text_label.name = "GuildResidentText_%s" % resident_id
		text_label.text = String(resident_entry.get("text", ""))
		text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_row.add_child(text_label)
		var actions_row := HFlowContainer.new()
		actions_row.name = "GuildResidentActions_%s" % resident_id
		actions_row.add_theme_constant_override("h_separation", 6)
		actions_row.add_theme_constant_override("v_separation", 6)
		card_box.add_child(actions_row)
		for raw_option in (resident_entry.get("profession_options", []) as Array):
			if typeof(raw_option) != TYPE_DICTIONARY:
				continue
			var option: Dictionary = raw_option
			var option_id := String(option.get("id", "")).strip_edges()
			if option_id.is_empty():
				continue
			var train_button := Button.new()
			train_button.name = "GuildTrainProfession_%s_%s" % [resident_id, option_id]
			train_button.text = "Обучить: %s" % String(option.get("name", option_id))
			train_button.focus_mode = Control.FOCUS_NONE
			train_button.custom_minimum_size = Vector2(140.0, float(UiTheme.MIN_TOUCH_TARGET))
			train_button.pressed.connect(func() -> void: guild_action_requested.emit("guild_train_profession|%s|%s" % [resident_id, option_id]))
			actions_row.add_child(train_button)
			guild_resident_buttons["train_profession|%s|%s" % [resident_id, option_id]] = train_button
		if bool(resident_entry.get("can_train_class", false)):
			var class_button := Button.new()
			class_button.name = "GuildTrainClass_%s" % resident_id
			class_button.text = "Обучить классу: %s" % String(resident_entry.get("train_class_name", ""))
			class_button.focus_mode = Control.FOCUS_NONE
			class_button.custom_minimum_size = Vector2(180.0, float(UiTheme.MIN_TOUCH_TARGET))
			class_button.pressed.connect(func() -> void: guild_action_requested.emit("guild_train_class|%s" % resident_id))
			actions_row.add_child(class_button)
			guild_resident_buttons["train_class|%s" % resident_id] = class_button
		if bool(resident_entry.get("can_assign", false)):
			var assign_button := Button.new()
			assign_button.name = "GuildAssign_%s" % resident_id
			assign_button.text = "Назначить на точку"
			assign_button.focus_mode = Control.FOCUS_NONE
			assign_button.custom_minimum_size = Vector2(150.0, float(UiTheme.MIN_TOUCH_TARGET))
			assign_button.pressed.connect(func() -> void: guild_action_requested.emit("guild_assign|%s" % resident_id))
			actions_row.add_child(assign_button)
			guild_resident_buttons["assign|%s" % resident_id] = assign_button
		if bool(resident_entry.get("can_unassign", false)):
			var unassign_button := Button.new()
			unassign_button.name = "GuildUnassign_%s" % resident_id
			unassign_button.text = "Снять с точки"
			unassign_button.focus_mode = Control.FOCUS_NONE
			unassign_button.custom_minimum_size = Vector2(140.0, float(UiTheme.MIN_TOUCH_TARGET))
			unassign_button.pressed.connect(func() -> void: guild_action_requested.emit("guild_unassign|%s" % resident_id))
			actions_row.add_child(unassign_button)
			guild_resident_buttons["unassign|%s" % resident_id] = unassign_button
		if bool(resident_entry.get("can_promote_master", false)):
			var promote_button := Button.new()
			promote_button.name = "GuildPromote_%s" % resident_id
			promote_button.text = "Повысить до мастера"
			promote_button.focus_mode = Control.FOCUS_NONE
			promote_button.custom_minimum_size = Vector2(170.0, float(UiTheme.MIN_TOUCH_TARGET))
			promote_button.pressed.connect(func() -> void: guild_action_requested.emit("guild_promote|%s" % resident_id))
			actions_row.add_child(promote_button)
			guild_resident_buttons["promote|%s" % resident_id] = promote_button

func _make_screen_action_button(caption: String, action: String, disabled: bool) -> Button:
	var button := Button.new()
	button.name = "GuildAction_%s" % action
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(160.0, float(UiTheme.MIN_TOUCH_TARGET))
	button.disabled = disabled
	button.pressed.connect(func() -> void: guild_action_requested.emit(action))
	return button

# --- Призыв (этап N3a: единый общий призыв за Печати Зова) -----------------------

const CATEGORY_LABELS := {"fighter": "Бойцы", "worker": "Рабочие профессий", "unprofessed": "Без профессии"}

func _build_summons_screen() -> void:
	_clear_content()
	summons_buttons.clear()
	_summons_message_label = null
	_summons_label = Label.new()
	_summons_label.name = "SummonsLabel"
	var lines: Array[String] = []
	var seals := int(_summons_view.get("seals", 0))
	lines.append("Печати Зова: %d · Золото: %d" % [seals, int(_summons_view.get("gold", 0))])
	var banner_name := String(_summons_view.get("banner_name", "")).strip_edges()
	if not banner_name.is_empty():
		lines.append("Единый призыв «%s» (этап N3a): один общий пул — боец, рабочий профессии или персонаж без профессии." % banner_name)
	else:
		lines.append("Единый призыв (этап N3a): один общий пул — боец, рабочий профессии или персонаж без профессии.")
	if bool(_summons_view.get("tutorial_required", false)):
		lines.append(String(_summons_view.get("tutorial_message", "Призыв откроется после обучения.")))
	elif bool(_summons_view.get("guild_locked", false)):
		lines.append("Гильдия откроется позже: %s" % String(_summons_view.get("lock_hint", "")))
	_summons_label.text = "\n".join(lines)
	_summons_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_screen_content.add_child(_summons_label)
	# Кнопки призыва ×1 / ×10 и обмена золота на Печати.
	var actions_row := HFlowContainer.new()
	actions_row.name = "SummonsActionsRow"
	actions_row.add_theme_constant_override("h_separation", 8)
	actions_row.add_theme_constant_override("v_separation", 8)
	_screen_content.add_child(actions_row)
	var single_button := _make_summons_button("SummonsPullSingle", "Призвать ×1 — %d Печатей" % int(_summons_view.get("single_cost", 0)), "pull_single")
	single_button.disabled = not bool(_summons_view.get("can_pull_single", false))
	actions_row.add_child(single_button)
	var multi_button := _make_summons_button("SummonsPullMulti", "Призвать ×%d — %d Печатей" % [int(_summons_view.get("multi_count", 10)), int(_summons_view.get("multi_cost", 0))], "pull_multi")
	multi_button.disabled = not bool(_summons_view.get("can_pull_multi", false))
	actions_row.add_child(multi_button)
	var exchange_button := _make_summons_button("SummonsExchangeButton", "Обменять %d золота → %d Печатей" % [int(_summons_view.get("exchange_gold_cost", 0)), int(_summons_view.get("exchange_seals_gain", 0))], "exchange_gold")
	exchange_button.disabled = not bool(_summons_view.get("can_exchange", false))
	actions_row.add_child(exchange_button)
	_summons_message_label = Label.new()
	_summons_message_label.name = "SummonsMessageLabel"
	var message_text := String(_summons_view.get("message", "")).strip_edges()
	_summons_message_label.text = message_text
	_summons_message_label.visible = not message_text.is_empty()
	_summons_message_label.add_theme_color_override("font_color", UiTheme.COLOR_DANGER if bool(_summons_view.get("message_is_error", false)) else UiTheme.COLOR_ACCENT)
	_summons_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_screen_content.add_child(_summons_message_label)
	# Шансы и pity (data-driven из data/zov_economy.json).
	var odds: Dictionary = _summons_view.get("odds", {}) if typeof(_summons_view.get("odds", null)) == TYPE_DICTIONARY else {}
	var odds_box := VBoxContainer.new()
	odds_box.name = "SummonsOddsBox"
	odds_box.add_theme_constant_override("separation", 2)
	_screen_content.add_child(odds_box)
	var odds_heading := Label.new()
	odds_heading.text = "ШАНСЫ ОБЩЕГО ПРИЗЫВА"
	odds_heading.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	odds_heading.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	odds_box.add_child(odds_heading)
	var category_parts: Array[String] = []
	for raw_category in (odds.get("categories", []) as Array):
		if typeof(raw_category) != TYPE_DICTIONARY:
			continue
		var category_entry: Dictionary = raw_category
		var category_id := String(category_entry.get("id", ""))
		category_parts.append("%s — %.1f%%" % [String(CATEGORY_LABELS.get(category_id, category_id)), float(category_entry.get("chance_percent", 0.0))])
	var category_label := Label.new()
	category_label.name = "SummonsCategoryOdds"
	category_label.text = "Категории: %s" % (" · ".join(category_parts) if not category_parts.is_empty() else "—")
	category_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	odds_box.add_child(category_label)
	var rarity_parts: Array[String] = []
	for raw_rarity in (odds.get("overall", []) as Array):
		if typeof(raw_rarity) != TYPE_DICTIONARY:
			continue
		var rarity_entry: Dictionary = raw_rarity
		if float(rarity_entry.get("chance_percent", 0.0)) <= 0.0:
			continue
		rarity_parts.append("%s — %.1f%%" % [String(rarity_entry.get("rarity", "")), float(rarity_entry.get("chance_percent", 0.0))])
	var rarity_label := Label.new()
	rarity_label.name = "SummonsRarityOdds"
	rarity_label.text = "Редкости: %s" % (" · ".join(rarity_parts) if not rarity_parts.is_empty() else "—")
	rarity_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	odds_box.add_child(rarity_label)
	var pity: Dictionary = _summons_view.get("pity", {}) if typeof(_summons_view.get("pity", null)) == TYPE_DICTIONARY else {}
	var odds_config_pity: Dictionary = odds.get("pity", {}) if typeof(odds.get("pity", null)) == TYPE_DICTIONARY else {}
	var pity_label := Label.new()
	pity_label.name = "SummonsPityLabel"
	pity_label.text = "Pity: SR+ не реже чем раз в %d призывов (сейчас %d), SSR — раз в %d (сейчас %d). Всего призывов: %d." % [
		int(odds_config_pity.get("sr_plus_pulls", 0)), int(pity.get("pulls_since_sr_plus", 0)),
		int(odds_config_pity.get("ssr_pulls", 0)), int(pity.get("pulls_since_ssr", 0)),
		int(pity.get("total_pulls", 0))
	]
	pity_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	odds_box.add_child(pity_label)
	var pool_counts: Dictionary = _summons_view.get("pool_counts", {}) if typeof(_summons_view.get("pool_counts", null)) == TYPE_DICTIONARY else {}
	var pool_label := Label.new()
	pool_label.name = "SummonsPoolLabel"
	pool_label.text = "В пуле: бойцов %d · рабочих %d · без профессии %d. Повторный выпад даёт искры развития персонажа." % [
		int(pool_counts.get("fighter", 0)), int(pool_counts.get("worker", 0)), int(pool_counts.get("unprofessed", 0))
	]
	pool_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pool_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	pool_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	odds_box.add_child(pool_label)
	# Результат последнего призыва карточками.
	var last_result: Dictionary = _summons_view.get("last_result", {}) if typeof(_summons_view.get("last_result", null)) == TYPE_DICTIONARY else {}
	if bool(last_result.get("ok", false)):
		var result_heading := Label.new()
		result_heading.text = "ПОСЛЕДНИЙ ПРИЗЫВ"
		result_heading.name = "SummonsResultHeading"
		result_heading.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
		result_heading.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
		_screen_content.add_child(result_heading)
		var result_row := HFlowContainer.new()
		result_row.name = "SummonsResultRow"
		result_row.add_theme_constant_override("h_separation", 8)
		result_row.add_theme_constant_override("v_separation", 8)
		_screen_content.add_child(result_row)
		var processed: Array = last_result.get("results", []) as Array
		for index in range(processed.size()):
			if typeof(processed[index]) != TYPE_DICTIONARY:
				continue
			var card := PanelContainer.new()
			card.name = "SummonsResultCard_%d" % index
			card.custom_minimum_size = Vector2(150.0, 0.0)
			result_row.add_child(card)
			var card_label := Label.new()
			card_label.name = "SummonsResultText_%d" % index
			card_label.text = _summons_result_card_text(processed[index] as Dictionary)
			card_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			card_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			card.add_child(card_label)
	var history: Array = _summons_view.get("history", []) as Array
	if not history.is_empty():
		var history_heading := Label.new()
		history_heading.name = "SummonsHistoryHeading"
		history_heading.text = "ИСТОРИЯ (последние %d)" % mini(8, history.size())
		history_heading.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
		history_heading.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
		_screen_content.add_child(history_heading)
		var history_lines: Array[String] = []
		for index in range(mini(8, history.size())):
			if typeof(history[index]) != TYPE_DICTIONARY:
				continue
			history_lines.append(_summons_history_line(history[index] as Dictionary))
		var history_label := Label.new()
		history_label.name = "SummonsHistoryLabel"
		history_label.text = "\n".join(history_lines)
		history_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		history_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
		_screen_content.add_child(history_label)
	# Прежний (legacy) призыв за золото остаётся доступен без изменений.
	_summons_legacy_button = Button.new()
	_summons_legacy_button.name = "SummonsLegacyButton"
	_summons_legacy_button.text = "Открыть прежний призыв за золото (меню)"
	_summons_legacy_button.focus_mode = Control.FOCUS_NONE
	_summons_legacy_button.custom_minimum_size = Vector2(260.0, float(UiTheme.MIN_TOUCH_TARGET))
	_summons_legacy_button.pressed.connect(func() -> void: summons_legacy_requested.emit())
	_screen_content.add_child(_summons_legacy_button)
	var note := Label.new()
	note.text = "Пометка: единый призыв (N3a) тратит только Печати Зова; обмен золота на Печати — по фиксированному курсу из data/zov_economy.json, обратный обмен не предусмотрен. Забеги, звёзды и автоотчёт — этап N3b."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	note.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	_screen_content.add_child(note)

func _make_summons_button(node_name: String, caption: String, action: String) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(220.0, float(UiTheme.MIN_TOUCH_TARGET))
	button.pressed.connect(func() -> void: summons_action_requested.emit(action))
	summons_buttons[action] = button
	return button

func _summons_result_card_text(entry: Dictionary) -> String:
	var rarity := String(entry.get("rarity", ""))
	var category := String(entry.get("category", ""))
	var category_text := String(CATEGORY_LABELS.get(category, category))
	var title := String(entry.get("title", "")).strip_edges()
	var head := "%s · %s\n%s" % [rarity, String(entry.get("name", "")), category_text]
	if not title.is_empty():
		head += " — %s" % title
	if bool(entry.get("duplicate", false)):
		return "%s\nДУБЛИКАТ → искры +%d (всего %d)" % [head, int(entry.get("sparks", 0)), int(entry.get("sparks_total", 0))]
	return "%s\nНОВЫЙ · %s" % [head, _summons_storage_label(String(entry.get("storage", "")))]

func _summons_storage_label(storage: String) -> String:
	match storage:
		"party":
			return "в отряд"
		"reserve":
			return "в резерв"
		"residents":
			return "в жители гильдии"
	return "получен"

func _summons_history_line(entry: Dictionary) -> String:
	var rarity := String(entry.get("rarity", ""))
	var name_text := String(entry.get("name", ""))
	var category_text := String(CATEGORY_LABELS.get(String(entry.get("category", "")), String(entry.get("category", ""))))
	if bool(entry.get("duplicate", false)):
		return "%s %s (%s) — дубликат → искры +%d" % [rarity, name_text, category_text, int(entry.get("sparks", 0))]
	return "%s %s (%s) — новый" % [rarity, name_text, category_text]
