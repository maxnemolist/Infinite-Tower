extends RefCounted
## Представление главного экрана INFINITE TOWER (сборка UI, тема, адаптивная
## раскладка, отрисовка карточек/врагов/журнала).
##
## Слой: Presentation. Не содержит игровых правил и не обращается к сессии,
## бою или сохранениям: получает готовые данные и текст от контроллера
## `scripts/core/game.gd`, а пользовательские действия сообщает сигналом
## `hero_selected`. Привязка кнопок команд к переданному `InputAdapter`
## выполняется здесь же при сборке (единственная зависимость от слоя ввода).

const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const UiTheme = preload("res://scripts/presentation/ui/ui_theme.gd")
const UiLayout = preload("res://scripts/presentation/ui/ui_layout.gd")

const HERO_CARD_SELECTED_COLOR := Color(0.85, 1.0, 0.95)
const HERO_CARD_DEFAULT_COLOR := Color(1, 1, 1)

signal hero_selected(hero_id: String)

var host: Control
var input_adapter

var margin: MarginContainer
var root_box: VBoxContainer
var header: HBoxContainer
var title_label: Label
var status_label: Label
var subtitle_label: Label
var compact_tab_bar: HBoxContainer
var compact_tab_buttons: Dictionary = {}
var columns: HBoxContainer
var party_panel: PanelContainer
var center_panel: PanelContainer
var controls_panel: PanelContainer
var party_content: VBoxContainer
var center_content: VBoxContainer
var controls_content: VBoxContainer
var hero_scroll: ScrollContainer
var hero_container: VBoxContainer
var hero_detail_label: Label
var center_scroll: ScrollContainer
var enemy_container: VBoxContainer
var mission_scroll: ScrollContainer
var mission_label: Label
var log_box: RichTextLabel
var controls_scroll: ScrollContainer
var start_button: Button
var focus_button: Button
var pause_button: Button
var speed_button: Button
var guild_day_button: Button
var summon_button: Button
var summon_multi_button: Button
var claim_missions_button: Button
var buy_button: Button
var sell_button: Button
var transfer_button: Button
var praise_button: Button
var reprimand_button: Button
var rest_button: Button
var save_button: Button

var layout_mode := "wide"
var compact_tab := "battle"
var applied_viewport_size := Vector2.ZERO
var applied_insets: Dictionary = {}
var applied_mobile_scale := 1.0
var _window: Window

## Собирает UI внутри `host_control` (корневой Control сцены) и применяет тему.
func build(host_control: Control, adapter) -> void:
	host = host_control
	input_adapter = adapter
	host.theme = UiTheme.load_or_build()
	_apply_mobile_display_scale()
	_build_margin_and_header()
	_build_columns()
	if not host.resized.is_connected(_on_host_resized):
		host.resized.connect(_on_host_resized)
	# В режиме `stretch/expand` логический размер host не меняется при
	# уменьшении физического окна — поэтому слушаем и размер Window.
	if _window != null and not _window.size_changed.is_connected(_on_host_resized):
		_window.size_changed.connect(_on_host_resized)
	if not host.tree_exiting.is_connected(_on_host_tree_exiting):
		host.tree_exiting.connect(_on_host_tree_exiting)
	var initial_size := _effective_viewport_size()
	if initial_size.x > 1.0 and initial_size.y > 1.0:
		apply_viewport_size(initial_size)
	else:
		_apply_layout_mode(Vector2.ZERO)

## На мобильных платформах приводит логическую единицу к 1 dp (DPI/160), чтобы
## touch-цели 48 px были ~48 dp и компактная раскладка включалась по реальной
## ширине устройства. На десктопе/headless масштаб не меняется.
func _apply_mobile_display_scale() -> void:
	applied_mobile_scale = 1.0
	_window = null
	if host == null:
		return
	var viewport := host.get_viewport()
	if viewport is Window:
		_window = viewport as Window
	if not UiLayout.safe_area_applicable(OS.get_name()):
		return
	if _window == null or not host.is_inside_tree():
		return
	var screen := DisplayServer.window_get_current_screen()
	var screen_size := DisplayServer.screen_get_size(screen)
	var dpi := float(DisplayServer.screen_get_dpi(screen))
	var base_size := Vector2(
		float(ProjectSettings.get_setting("display/window/size/viewport_width", 1280)),
		float(ProjectSettings.get_setting("display/window/size/viewport_height", 720))
	)
	var factor := UiLayout.mobile_content_scale_factor(screen_size, base_size, dpi)
	applied_mobile_scale = factor
	if factor > 1.0:
		_window.content_scale_factor = factor

## Размер viewport для выбора раскладки: логический размер окна, ограниченный
## физическим размером окна (маленькое окно на десктопе → компактный режим,
## даже если stretch `expand` держит логическую ширину ≥ 1280).
func _effective_viewport_size() -> Vector2:
	if host == null:
		return Vector2.ZERO
	var size := host.size
	var viewport := host.get_viewport()
	if viewport is Window:
		var window := viewport as Window
		if window.size.x > 1 and window.size.y > 1:
			size = Vector2(minf(size.x, float(window.size.x)), minf(size.y, float(window.size.y)))
	return size

func _on_host_tree_exiting() -> void:
	if _window != null and is_instance_valid(_window) and _window.size_changed.is_connected(_on_host_resized):
		_window.size_changed.disconnect(_on_host_resized)

func _build_margin_and_header() -> void:
	margin = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(margin)
	root_box = VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 10)
	margin.add_child(root_box)

	header = HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	root_box.add_child(header)
	title_label = Label.new()
	title_label.text = "INFINITE TOWER  /  SUMMONER'S PATH"
	title_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_TITLE)
	title_label.add_theme_color_override("font_color", UiTheme.COLOR_TEXT)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.clip_text = true
	header.add_child(title_label)
	status_label = Label.new()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	header.add_child(status_label)

	subtitle_label = Label.new()
	subtitle_label.text = "ПЕРВЫЙ ПРОТОТИП  •  ОТРЯД ПРИЗЫВАТЕЛЯ"
	subtitle_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	subtitle_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	root_box.add_child(subtitle_label)

	compact_tab_bar = HBoxContainer.new()
	compact_tab_bar.add_theme_constant_override("separation", 8)
	compact_tab_bar.visible = false
	root_box.add_child(compact_tab_bar)
	for tab_id in UiLayout.COMPACT_TABS:
		var tab_button := _make_tab_button(String(UiLayout.COMPACT_TAB_LABELS.get(tab_id, tab_id)))
		tab_button.pressed.connect(_on_compact_tab_pressed.bind(String(tab_id)))
		compact_tab_bar.add_child(tab_button)
		compact_tab_buttons[String(tab_id)] = tab_button

func _build_columns() -> void:
	columns = HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 14)
	root_box.add_child(columns)

	# --- Отряд ---------------------------------------------------------------
	var party := _make_panel("ВАШ ОТРЯД")
	party_panel = party["panel"]
	party_content = party["content"]
	columns.add_child(party_panel)
	hero_scroll = ScrollContainer.new()
	hero_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	party_content.add_child(hero_scroll)
	var party_scroll_content := VBoxContainer.new()
	party_scroll_content.add_theme_constant_override("separation", 10)
	party_scroll_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_scroll.add_child(party_scroll_content)
	hero_container = VBoxContainer.new()
	hero_container.add_theme_constant_override("separation", 8)
	hero_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_scroll_content.add_child(hero_container)
	var detail_heading := _make_heading("ПАНЕЛЬ ГЕРОЯ")
	party_scroll_content.add_child(detail_heading)
	hero_detail_label = Label.new()
	hero_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hero_detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_scroll_content.add_child(hero_detail_label)

	# --- Поле сражения -------------------------------------------------------
	var center := _make_panel("ПОЛЕ СРАЖЕНИЯ")
	center_panel = center["panel"]
	center_content = center["content"]
	center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(center_panel)
	# Содержимое центральной панели прокручивается по вертикали: на низких
	# компактных окнах (например, 800×360 с safe area) ничего не обрезается.
	# При достаточной высоте лог растягивается на всё свободное место.
	center_scroll = ScrollContainer.new()
	center_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	center_content.add_child(center_scroll)
	var center_list := VBoxContainer.new()
	center_list.add_theme_constant_override("separation", 10)
	center_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_scroll.add_child(center_list)
	var hint := Label.new()
	hint.text = "Отряд автоматически выбирает цели и атакует. Во время боя можно вмешаться тактическим приказом."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	hint.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	center_list.add_child(hint)
	enemy_container = VBoxContainer.new()
	enemy_container.add_theme_constant_override("separation", 8)
	center_list.add_child(enemy_container)
	var mission_heading := _make_heading("ЗАДАНИЯ ГИЛЬДИИ")
	center_list.add_child(mission_heading)
	mission_scroll = ScrollContainer.new()
	mission_scroll.custom_minimum_size.y = 76
	mission_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mission_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	center_list.add_child(mission_scroll)
	mission_label = Label.new()
	mission_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mission_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mission_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	mission_scroll.add_child(mission_label)
	log_box = RichTextLabel.new()
	log_box.custom_minimum_size.y = 96
	log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_box.bbcode_enabled = true
	log_box.scroll_following = true
	center_list.add_child(log_box)

	# --- Управление ----------------------------------------------------------
	var controls := _make_panel("УПРАВЛЕНИЕ")
	controls_panel = controls["panel"]
	controls_content = controls["content"]
	columns.add_child(controls_panel)
	controls_scroll = ScrollContainer.new()
	controls_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	controls_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	controls_content.add_child(controls_scroll)
	var controls_list := VBoxContainer.new()
	controls_list.add_theme_constant_override("separation", 8)
	controls_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls_scroll.add_child(controls_list)
	start_button = _make_button("Начать бой", InputAdapter.CMD_START_BATTLE)
	controls_list.add_child(start_button)
	pause_button = _make_button("Пауза", InputAdapter.CMD_TOGGLE_PAUSE)
	controls_list.add_child(pause_button)
	speed_button = _make_button("Скорость: x1", InputAdapter.CMD_TOGGLE_SPEED)
	controls_list.add_child(speed_button)
	focus_button = _make_button("Тактический приказ", InputAdapter.CMD_FOCUS_TARGET)
	controls_list.add_child(focus_button)
	guild_day_button = _make_button("День в гильдии", InputAdapter.CMD_GUILD_DAY)
	controls_list.add_child(guild_day_button)
	summon_button = _make_button("Призыв", InputAdapter.CMD_SUMMON)
	controls_list.add_child(summon_button)
	summon_multi_button = _make_button("Призыв ×10", InputAdapter.CMD_SUMMON_MULTI)
	controls_list.add_child(summon_multi_button)
	claim_missions_button = _make_button("Забрать награды", InputAdapter.CMD_CLAIM_MISSIONS)
	controls_list.add_child(claim_missions_button)
	buy_button = _make_button("Купить настой", InputAdapter.CMD_BUY_ITEM)
	controls_list.add_child(buy_button)
	sell_button = _make_button("Продать настой", InputAdapter.CMD_SELL_ITEM)
	controls_list.add_child(sell_button)
	transfer_button = _make_button("Передать настой", InputAdapter.CMD_TRANSFER_ITEM)
	controls_list.add_child(transfer_button)
	var commander_heading := _make_heading("Влияние командира")
	controls_list.add_child(commander_heading)
	praise_button = _make_button("Похвалить", InputAdapter.CMD_PRAISE)
	controls_list.add_child(praise_button)
	reprimand_button = _make_button("Порицание", InputAdapter.CMD_REPRIMAND)
	controls_list.add_child(reprimand_button)
	rest_button = _make_button("Дать отдых", InputAdapter.CMD_REST)
	controls_list.add_child(rest_button)
	save_button = _make_button("Сохранить", InputAdapter.CMD_SAVE)
	controls_list.add_child(save_button)

func _make_panel(panel_title: String) -> Dictionary:
	var heading := _make_heading(panel_title)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.add_child(heading)
	var panel := PanelContainer.new()
	panel.add_child(content)
	return {"panel": panel, "content": content}

func _make_heading(caption: String) -> Label:
	var heading := Label.new()
	heading.text = caption
	heading.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_HEADING)
	heading.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
	return heading

func _make_button(caption: String, command: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = UiTheme.MIN_TOUCH_TARGET
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Действия не должны удерживать клавиатурный фокус: иначе Space/Enter
	# повторно нажимают последнюю кнопку вместо горячих клавиш.
	button.focus_mode = Control.FOCUS_NONE
	input_adapter.bind_button(button, command)
	return button

func _make_tab_button(caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = UiTheme.MIN_TOUCH_TARGET
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.toggle_mode = true
	return button

func _on_compact_tab_pressed(tab_id: String) -> void:
	set_compact_tab(tab_id)

func _on_host_resized() -> void:
	if host == null or not is_instance_valid(host) or not host.is_inside_tree():
		return
	var size := _effective_viewport_size()
	if size.x > 1.0 and size.y > 1.0:
		apply_viewport_size(size)

## Применяет адаптивную раскладку и safe area к размеру viewport.
## `safe_area`/`screen_rect` — в пикселях экрана; если оба заданы — используются
## напрямую (тесты/инъекция), если не заданы — запрашиваются у DisplayServer
## (только мобильные платформы; на десктопе/headless — базовые отступы),
## частично заданные прямоугольники игнорируются (базовые отступы).
## Для размера ≤ 1 по любой оси вызов — no-op (состояние раскладки сохраняется).
func apply_viewport_size(viewport_size: Vector2, safe_area: Rect2i = Rect2i(), screen_rect: Rect2i = Rect2i()) -> void:
	if margin == null:
		return
	if viewport_size.x <= 1.0 or viewport_size.y <= 1.0:
		return
	applied_viewport_size = viewport_size
	layout_mode = UiLayout.layout_mode_for(viewport_size)
	var base_margins := UiLayout.base_margins_for(layout_mode)
	var has_safe_area := safe_area.size.x > 0 and safe_area.size.y > 0
	var has_screen_rect := screen_rect.size.x > 0 and screen_rect.size.y > 0
	var insets: Dictionary
	if has_safe_area and has_screen_rect:
		insets = UiLayout.resolve_insets(viewport_size, base_margins, safe_area, screen_rect)
	elif has_safe_area or has_screen_rect:
		insets = UiLayout.resolve_insets(viewport_size, base_margins)
	else:
		var display := query_display_safe_area()
		insets = UiLayout.resolve_insets(viewport_size, base_margins, display["safe_area"], display["screen_rect"])
	applied_insets = insets
	margin.add_theme_constant_override("margin_left", int(insets.get("left", base_margins["horizontal"])))
	margin.add_theme_constant_override("margin_right", int(insets.get("right", base_margins["horizontal"])))
	margin.add_theme_constant_override("margin_top", int(insets.get("top", base_margins["vertical"])))
	margin.add_theme_constant_override("margin_bottom", int(insets.get("bottom", base_margins["vertical"])))
	_apply_layout_mode(viewport_size)

## Безопасная область текущего дисплея в пикселях экрана (пустые Rect2i,
## если платформа/режим не даёт данных — например, headless).
func query_display_safe_area() -> Dictionary:
	var result := {"safe_area": Rect2i(), "screen_rect": Rect2i()}
	if not UiLayout.safe_area_applicable(OS.get_name()):
		return result
	if DisplayServer.get_name() == "headless":
		return result
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return result
	var screen := DisplayServer.window_get_current_screen()
	var screen_pos := DisplayServer.screen_get_position(screen)
	var screen_size := DisplayServer.screen_get_size(screen)
	if screen_size.x <= 0 or screen_size.y <= 0:
		return result
	result["safe_area"] = safe
	result["screen_rect"] = Rect2i(screen_pos, screen_size)
	return result

func _apply_layout_mode(viewport_size: Vector2) -> void:
	if columns == null:
		return
	var compact := layout_mode == "compact"
	compact_tab_bar.visible = compact
	if compact:
		title_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_TITLE_COMPACT)
		status_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_STATUS_COMPACT)
		subtitle_label.visible = false
		# На мобильной высоте лог и список заданий компактнее, чтобы панель
		# помещалась без выхода за нижний отступ.
		mission_scroll.custom_minimum_size.y = 60
		log_box.custom_minimum_size.y = 84
		party_panel.custom_minimum_size.x = 0
		controls_panel.custom_minimum_size.x = 0
		center_panel.custom_minimum_size.x = 0
		party_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		controls_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_apply_compact_tab(compact_tab if compact_tab_buttons.has(compact_tab) else "battle")
		return
	title_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_TITLE)
	status_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_STATUS)
	subtitle_label.visible = true
	mission_scroll.custom_minimum_size.y = 76
	log_box.custom_minimum_size.y = 96
	var widths := UiLayout.wide_column_widths(viewport_size.x)
	party_panel.custom_minimum_size.x = int(widths["party"])
	controls_panel.custom_minimum_size.x = int(widths["controls"])
	center_panel.custom_minimum_size.x = 0
	party_panel.size_flags_horizontal = Control.SIZE_FILL
	controls_panel.size_flags_horizontal = Control.SIZE_FILL
	center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_panel.visible = true
	center_panel.visible = true
	controls_panel.visible = true
	for tab_id in compact_tab_buttons.keys():
		(compact_tab_buttons[tab_id] as Button).set_pressed_no_signal(tab_id == compact_tab)

## Переключает активную панель компактного режима ("party"/"battle"/"controls").
func set_compact_tab(tab_id: String) -> void:
	if not compact_tab_buttons.has(tab_id):
		return
	compact_tab = tab_id
	if layout_mode == "compact":
		_apply_compact_tab(tab_id)
	else:
		for id in compact_tab_buttons.keys():
			(compact_tab_buttons[id] as Button).set_pressed_no_signal(id == compact_tab)

func _apply_compact_tab(tab_id: String) -> void:
	party_panel.visible = tab_id == "party"
	center_panel.visible = tab_id == "battle"
	controls_panel.visible = tab_id == "controls"
	for id in compact_tab_buttons.keys():
		var button: Button = compact_tab_buttons[id]
		button.set_pressed_no_signal(id == tab_id)
		button.modulate = HERO_CARD_SELECTED_COLOR if id == tab_id else HERO_CARD_DEFAULT_COLOR

func compact_tab_button(tab_id: String) -> Button:
	var value: Variant = compact_tab_buttons.get(tab_id, null)
	return value as Button

# --- Обновление содержимого (вызывается контроллером) -----------------------

func set_status(text: String) -> void:
	if status_label != null:
		status_label.text = text

func set_mission_text(text: String) -> void:
	if mission_label != null:
		mission_label.text = text

func set_hero_detail(text: String) -> void:
	if hero_detail_label != null:
		hero_detail_label.text = text

func append_log(message: String) -> void:
	if log_box != null:
		log_box.append_text(message + "\n")

func clear_log() -> void:
	if log_box != null:
		log_box.clear()

func render_hero_cards(display_heroes: Array, selected_id: String) -> void:
	if hero_container == null:
		return
	_clear_children(hero_container)
	for hero_variant in display_heroes:
		if typeof(hero_variant) != TYPE_DICTIONARY:
			continue
		var hero: Dictionary = hero_variant
		var card := Button.new()
		card.alignment = HORIZONTAL_ALIGNMENT_LEFT
		card.custom_minimum_size.y = UiTheme.MIN_TOUCH_TARGET
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.focus_mode = Control.FOCUS_NONE
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.text = _hero_card_text(hero)
		var hero_id := String(hero.get("id", ""))
		card.pressed.connect(_on_hero_card_pressed.bind(hero_id))
		card.modulate = HERO_CARD_SELECTED_COLOR if hero_id == selected_id else HERO_CARD_DEFAULT_COLOR
		hero_container.add_child(card)

func _on_hero_card_pressed(hero_id: String) -> void:
	hero_selected.emit(hero_id)

func highlight_selected(display_heroes: Array, selected_id: String) -> void:
	if hero_container == null:
		return
	for index in range(display_heroes.size()):
		if index >= hero_container.get_child_count():
			break
		var card: Variant = hero_container.get_child(index)
		if card is Button:
			var hero_variant: Variant = display_heroes[index]
			var is_selected := false
			if typeof(hero_variant) == TYPE_DICTIONARY:
				is_selected = String((hero_variant as Dictionary).get("id", "")) == selected_id
			(card as Button).modulate = HERO_CARD_SELECTED_COLOR if is_selected else HERO_CARD_DEFAULT_COLOR

func _hero_card_text(hero: Dictionary) -> String:
	var hero_name := String(hero.get("name", "Герой"))
	var hero_class := String(hero.get("class", "Герой"))
	var alive_text := "В строю" if bool(hero.get("alive", true)) else "Выведен из строя"
	return "%s · %s\nУР. %d   ОПЫТ %d   HP %d/%d   ATK %d   DEF %d\n%s" % [
		hero_name,
		hero_class,
		int(hero.get("level", 0)),
		int(hero.get("xp", 0)),
		int(hero.get("hp", 0)),
		int(hero.get("max_hp", 0)),
		int(hero.get("attack", 0)),
		int(hero.get("defense", 0)),
		alive_text,
	]

func render_enemies(enemies: Array) -> void:
	if enemy_container == null:
		return
	_clear_children(enemy_container)
	if enemies.is_empty():
		var empty := Label.new()
		empty.text = "Впереди пока тихо. Начните испытание, чтобы встретить противников."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
		enemy_container.add_child(empty)
		return
	for enemy_variant in enemies:
		if typeof(enemy_variant) != TYPE_DICTIONARY:
			continue
		var enemy: Dictionary = enemy_variant
		var line := Label.new()
		line.text = "%s   HP %d/%d   ATK %d" % [
			String(enemy.get("name", "Противник")),
			maxi(0, int(enemy.get("hp", 0))),
			int(enemy.get("max_hp", 0)),
			int(enemy.get("attack", 0)),
		]
		line.add_theme_color_override("font_color", UiTheme.COLOR_DANGER)
		enemy_container.add_child(line)

func _clear_children(container: Container) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
