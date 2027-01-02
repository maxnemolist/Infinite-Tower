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
const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")
const BattleArena = preload("res://scripts/presentation/ui/battle_arena.gd")
const HeroShowcase = preload("res://scripts/presentation/ui/hero_showcase.gd")
const HubLobby = preload("res://scripts/presentation/ui/hub_lobby.gd")
const HubShell = preload("res://scripts/presentation/ui/hub_shell.gd")
const WorldScreen = preload("res://scripts/presentation/ui/world_screen.gd")

const HERO_CARD_SELECTED_COLOR := Color(0.85, 1.0, 0.95)
const HERO_CARD_DEFAULT_COLOR := Color(1, 1, 1)

# Оригинальные процедурные плейсхолдер-ассеты (портреты/фон/иконки):
# размеры в логических px, согласованы с touch-целями и плотностью UI.
const BANNER_HEIGHT_WIDE := 84
const BANNER_HEIGHT_COMPACT := 52
const CARD_PORTRAIT_MAX_WIDTH := 40
const ENEMY_PORTRAIT_SIZE := 40
const HERO_DETAIL_PORTRAIT_SIZE := 72
const STATUS_ICON_SIZE := 20
const BUTTON_ICON_MAX_WIDTH := 20
const TAB_ICON_MAX_WIDTH := 18
const TAB_ICONS := {"party": "party", "battle": "battle", "controls": "controls"}
# Графическая боевая арена (этап 33): высота сцены в широком/компактном режиме.
const BATTLE_ARENA_HEIGHT_WIDE := 160
const BATTLE_ARENA_HEIGHT_COMPACT := 132
const MISSION_SCROLL_HEIGHT_WIDE := 64
# Список врагов ограничен по высоте (3 строки) и прокручивается внутри:
# при 4–6 врагах (этаж 3+) центральная панель по-прежнему помещается без
# общей прокрутки на 1280×720.
const ENEMY_SCROLL_HEIGHT_WIDE := 136
const ENEMY_SCROLL_HEIGHT_COMPACT := 120
# Хаб-лобби: минимальная высота сцены и журнала обратной связи в оверлее.
const HUB_LOBBY_MIN_HEIGHT_WIDE := 170
const HUB_LOBBY_MIN_HEIGHT_COMPACT := 96
const HUB_LOG_HEIGHT_WIDE := 48
const HUB_LOG_HEIGHT_COMPACT := 36
# Журнал обратной связи хаба хранит только последние строки (ограничение роста).
const HUB_LOG_MAX_LINES := 24

signal hero_selected(hero_id: String)
signal hub_location_selected(location_id: String)
# Этап 38: переключатель категории призыва («Герои»/«Обыватели») и действия
# с конкретным жителем в панели выбранной точки хаба (обучение/назначение).
signal gacha_category_changed(category: String)
signal hub_citizen_action_requested(citizen_id: String, action: String)
# Этап 2A: запрос закрытия мира (кнопка «Назад» на экране мира).
signal world_close_requested
# Этап N2: события UX-каркаса хаба (HubShell) — навигация, экраны, Party Settings.
signal hub_shell_nav_requested(screen_id: String)
signal hub_shell_back_requested()
signal hub_shell_party_action_requested(action: String, hero_id: String, other_id: String)
signal hub_shell_hero_selected(hero_id: String)
signal hub_shell_adventure_launch_requested(floor_id: String)
signal hub_shell_adventure_auto_report_requested(floor_id: String)
signal hub_shell_run_report_closed()
signal world_run_report_closed()
signal world_battle_result_closed()
signal hub_shell_guild_action_requested(action: String)
signal hub_shell_summons_legacy_requested()
signal hub_shell_summons_action_requested(action: String)
signal hub_shell_hero_spark_requested(hero_id: String)

var host: Control
var input_adapter
var assets = AssetLibrary.new()

var margin: MarginContainer
var root_box: VBoxContainer
var banner: Control
var banner_background: TextureRect
var header: HBoxContainer
var title_label: Label
var status_icons: HBoxContainer
var status_floor_icon: TextureRect
var status_gold_icon: TextureRect
var status_guild_icon: TextureRect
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
var hero_detail_portrait: TextureRect
var hero_detail_label: Label
var collection_summary_label: Label
var collection_container: VBoxContainer
var center_scroll: ScrollContainer
var battle_arena: BattleArena
var enemy_scroll: ScrollContainer
var enemy_container: VBoxContainer
var mission_scroll: ScrollContainer
var mission_label: Label
var log_box: RichTextLabel
var controls_scroll: ScrollContainer
var start_button: Button
var focus_button: Button
var pause_button: Button
var speed_button: Button
# --- Боевые приказы (этап N4a) ------------------------------------------------
# Панель в колонке «Управление» (широкий и компактный режимы) и дублирующая
# компактная полоса в боевой вкладке (только compact) — доступна во время боя.
var battle_orders_panel: VBoxContainer
var battle_orders_status_label: Label
var battle_orders_row: HFlowContainer
var battle_order_panel_buttons: Dictionary = {}
var compact_battle_orders_bar: PanelContainer
var compact_battle_orders_status_label: Label
var compact_battle_orders_row: HFlowContainer
var compact_battle_order_buttons: Dictionary = {}
var _battle_orders_visible := false
const BATTLE_ORDER_BUTTON_DEFS := [
	{"id": "focus_target", "panel": "Атаковать", "bar": "Цель", "icon": "focus", "tooltip": "Атаковать приоритетную цель. Повторное нажатие циклически меняет цель."},
	{"id": "protect_ally", "panel": "Защищать", "bar": "Защита", "icon": "party", "tooltip": "Защищать союзника: угрозы для него в приоритете, защита +1. Повторное нажатие меняет союзника."},
	{"id": "hold_position", "panel": "Удерживать", "bar": "Стой", "icon": "controls", "tooltip": "Удерживать позицию: оборона, лечение и осторожные решения."},
	{"id": "retreat_regroup", "panel": "Отойти", "bar": "Отход", "icon": "demote", "tooltip": "Отступить и перегруппироваться: выживание, лечение, не бросать союзников."},
	{"id": "free_tactics", "panel": "Свободно", "bar": "Свободно", "icon": "battle", "tooltip": "Свободная тактика: сбросить приказ, обычное поведение героев."},
]
const BATTLE_ORDER_ACTIVE_COLOR := Color(0.72, 1.0, 0.9)
var guild_day_button: Button
var gacha_category_row: VBoxContainer
var gacha_category_buttons: Dictionary = {}
var gacha_category := "hero"
var summon_button: Button
var summon_multi_button: Button
var claim_missions_button: Button
var buy_button: Button
var sell_button: Button
var transfer_button: Button
var promote_button: Button
var demote_button: Button
var praise_button: Button
var reprimand_button: Button
var rest_button: Button
var save_button: Button

# --- Хаб-лобби (2D-локация гильдии, этап 36) ---------------------------------
var hub_toggle_button: Button
# Этап 7a: корень/отступы оверлея хаба в host (над миром) + сама панель.
var hub_root: Control
var hub_root_margin: MarginContainer
var hub_overlay: PanelContainer
var hub_title_label: Label
var hub_tagline_label: Label
var hub_summary_label: Label
var hub_close_button: Button
var hub_lobby: HubLobby
var hub_location_name_label: Label
var hub_location_desc_label: Label
var hub_residents_label: Label
var hub_actions_row: HBoxContainer
var hub_citizen_actions_row: HFlowContainer
var hub_log: RichTextLabel
var _hub_log_lines: Array[String] = []

# --- Мир и исследование (этап 2A) ---------------------------------------------
var world_toggle_button: Button
var world_screen = null
# Этап N2: UX-каркас поверх автономного хаба (верхняя панель/навигация/экраны).
var hub_shell: HubShell = null

# --- Витрина авторского героя (этап H1) --------------------------------------
var authored_views: Dictionary = {}
var last_selected_hero_id := ""
var _last_hero_id := ""
var _last_hero_class := ""
var _last_hero_rarity := ""
var showcase_button: Button
var showcase_overlay: PanelContainer
var showcase_title_label: Label
var showcase_subtitle_label: Label
var showcase_close_button: Button
var hero_showcase: HeroShowcase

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
	_build_showcase_overlay()
	_build_world_screen()
	# Этап N2: UX-каркас хаба (верхняя панель, нижняя навигация, экраны) —
	# над миром, но под панелью точки хаба (лежит в корне host).
	_build_hub_shell()
	# Этап 7a: панель хаба строится после мира — она может открываться поверх
	# пространственного хаба (мир на паузе), поэтому лежит в корне host.
	_build_hub_overlay()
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

	# Верхний баннер: фон Башни (оригинальная процедурная графика) под
	# заголовком и строкой статуса. Высота фиксирована по режиму раскладки,
	# чтобы не ломать достижимость компактных панелей.
	banner = Control.new()
	banner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	banner.custom_minimum_size.y = BANNER_HEIGHT_WIDE
	banner.clip_contents = true
	root_box.add_child(banner)
	banner_background = TextureRect.new()
	banner_background.texture = assets.tower_background()
	banner_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	banner_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	banner_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	banner_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_child(banner_background)
	var banner_margin := MarginContainer.new()
	banner_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	banner_margin.add_theme_constant_override("margin_left", 10)
	banner_margin.add_theme_constant_override("margin_right", 10)
	banner_margin.add_theme_constant_override("margin_top", 6)
	banner_margin.add_theme_constant_override("margin_bottom", 6)
	banner.add_child(banner_margin)
	var banner_box := VBoxContainer.new()
	banner_box.add_theme_constant_override("separation", 4)
	banner_margin.add_child(banner_box)

	header = HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	banner_box.add_child(header)
	title_label = Label.new()
	title_label.text = "INFINITE TOWER  /  SUMMONER'S PATH"
	title_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_TITLE)
	title_label.add_theme_color_override("font_color", UiTheme.COLOR_TEXT)
	title_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.85))
	title_label.add_theme_constant_override("outline_size", 4)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.clip_text = true
	header.add_child(title_label)
	status_icons = HBoxContainer.new()
	status_icons.add_theme_constant_override("separation", 4)
	status_icons.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(status_icons)
	status_floor_icon = _make_status_icon("floor")
	status_gold_icon = _make_status_icon("gold")
	status_guild_icon = _make_status_icon("guild")
	status_icons.add_child(status_floor_icon)
	status_icons.add_child(status_gold_icon)
	status_icons.add_child(status_guild_icon)
	status_label = Label.new()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_label.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	status_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.85))
	status_label.add_theme_constant_override("outline_size", 3)
	header.add_child(status_label)
	# Кнопка входа в хаб-лобби: всегда в шапке (в т.ч. в компактной раскладке),
	# не входит в прокручиваемую колонку управления.
	hub_toggle_button = Button.new()
	hub_toggle_button.text = "Хаб"
	hub_toggle_button.custom_minimum_size = Vector2(76, UiTheme.MIN_TOUCH_TARGET)
	hub_toggle_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hub_toggle_button.focus_mode = Control.FOCUS_NONE
	_apply_button_icon(hub_toggle_button, "hub", TAB_ICON_MAX_WIDTH)
	input_adapter.bind_button(hub_toggle_button, InputAdapter.CMD_TOGGLE_HUB)
	header.add_child(hub_toggle_button)
	# Кнопка входа в мир (этап 2A): «В лагерь» — открывает лагерь «Приют Подножия».
	world_toggle_button = Button.new()
	world_toggle_button.text = "В лагерь"
	world_toggle_button.tooltip_text = "Исследовать лагерь «Приют Подножия» (W)"
	world_toggle_button.custom_minimum_size = Vector2(92, UiTheme.MIN_TOUCH_TARGET)
	world_toggle_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	world_toggle_button.focus_mode = Control.FOCUS_NONE
	input_adapter.bind_button(world_toggle_button, InputAdapter.CMD_ENTER_WORLD)
	header.add_child(world_toggle_button)

	subtitle_label = Label.new()
	subtitle_label.text = "ПЕРВЫЙ ПРОТОТИП  •  ОТРЯД ПРИЗЫВАТЕЛЯ"
	subtitle_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	subtitle_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.8))
	subtitle_label.add_theme_constant_override("outline_size", 3)
	subtitle_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	banner_box.add_child(subtitle_label)

	compact_tab_bar = HBoxContainer.new()
	compact_tab_bar.add_theme_constant_override("separation", 8)
	compact_tab_bar.visible = false
	root_box.add_child(compact_tab_bar)
	for tab_id in UiLayout.COMPACT_TABS:
		var tab_id_text := String(tab_id)
		var tab_button := _make_tab_button(String(UiLayout.COMPACT_TAB_LABELS.get(tab_id_text, tab_id_text)), String(TAB_ICONS.get(tab_id_text, "")))
		tab_button.pressed.connect(_on_compact_tab_pressed.bind(tab_id_text))
		compact_tab_bar.add_child(tab_button)
		compact_tab_buttons[tab_id_text] = tab_button

func _make_status_icon(icon_name: String) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = assets.icon_texture(icon_name)
	icon.custom_minimum_size = Vector2(STATUS_ICON_SIZE, STATUS_ICON_SIZE)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon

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
	hero_detail_portrait = TextureRect.new()
	hero_detail_portrait.custom_minimum_size = Vector2(HERO_DETAIL_PORTRAIT_SIZE, HERO_DETAIL_PORTRAIT_SIZE)
	hero_detail_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hero_detail_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hero_detail_portrait.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hero_detail_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_detail_portrait.visible = false
	party_scroll_content.add_child(hero_detail_portrait)
	# Витрина авторского героя (этап H1): доступна только для authored-героев;
	# размещена над длинным описанием героя, чтобы быть видимой без прокрутки.
	showcase_button = Button.new()
	showcase_button.text = "Витрина героя"
	showcase_button.custom_minimum_size.y = UiTheme.MIN_TOUCH_TARGET
	showcase_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	showcase_button.focus_mode = Control.FOCUS_NONE
	showcase_button.disabled = true
	showcase_button.pressed.connect(_on_showcase_pressed)
	party_scroll_content.add_child(showcase_button)
	hero_detail_label = Label.new()
	hero_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hero_detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_scroll_content.add_child(hero_detail_label)
	# Коллекция героев (TD-45): все герои — отряд и резерв — с выбором карточки.
	var collection_heading := _make_heading("КОЛЛЕКЦИЯ ГЕРОЕВ")
	party_scroll_content.add_child(collection_heading)
	collection_summary_label = Label.new()
	collection_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	collection_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	collection_summary_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	collection_summary_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	party_scroll_content.add_child(collection_summary_label)
	collection_container = VBoxContainer.new()
	collection_container.add_theme_constant_override("separation", 8)
	collection_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_scroll_content.add_child(collection_container)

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
	# Графическая боевая арена: фон ночного двора Башни, спрайты отряда и
	# врагов, полосы HP, анимации ударов/заклинаний и баннеры (оригинальная
	# процедурная графика; данные и события передаёт контроллер).
	battle_arena = BattleArena.new()
	battle_arena.set_assets(assets)
	battle_arena.custom_minimum_size.y = BATTLE_ARENA_HEIGHT_WIDE
	battle_arena.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	battle_arena.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_list.add_child(battle_arena)
	_build_compact_battle_orders_bar(center_list)
	enemy_scroll = ScrollContainer.new()
	enemy_scroll.custom_minimum_size.y = ENEMY_SCROLL_HEIGHT_WIDE
	enemy_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enemy_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	center_list.add_child(enemy_scroll)
	enemy_container = VBoxContainer.new()
	enemy_container.add_theme_constant_override("separation", 8)
	enemy_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enemy_scroll.add_child(enemy_container)
	var mission_heading := _make_heading("ЗАДАНИЯ ГИЛЬДИИ")
	center_list.add_child(mission_heading)
	mission_scroll = ScrollContainer.new()
	mission_scroll.custom_minimum_size.y = MISSION_SCROLL_HEIGHT_WIDE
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
	_build_battle_orders_panel(controls_content)
	controls_scroll = ScrollContainer.new()
	controls_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	controls_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	controls_content.add_child(controls_scroll)
	var controls_list := VBoxContainer.new()
	controls_list.add_theme_constant_override("separation", 8)
	controls_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls_scroll.add_child(controls_list)
	start_button = _make_button("Начать бой", InputAdapter.CMD_START_BATTLE, "start")
	controls_list.add_child(start_button)
	pause_button = _make_button("Пауза", InputAdapter.CMD_TOGGLE_PAUSE, "pause")
	controls_list.add_child(pause_button)
	speed_button = _make_button("Скорость: x1", InputAdapter.CMD_TOGGLE_SPEED, "speed")
	controls_list.add_child(speed_button)
	focus_button = _make_button("Тактический приказ", InputAdapter.CMD_FOCUS_TARGET, "focus")
	controls_list.add_child(focus_button)
	guild_day_button = _make_button("День в гильдии", InputAdapter.CMD_GUILD_DAY, "guild_day")
	controls_list.add_child(guild_day_button)
	# Переключатель категории призыва (этап 38): «Герои» (Зов Башни) и
	# «Обыватели» (Клич у Подножия). Кнопки-вкладки без фокуса, 48 px, с иконками.
	controls_list.add_child(_make_heading("Призыв"))
	gacha_category_row = VBoxContainer.new()
	gacha_category_row.add_theme_constant_override("separation", 6)
	gacha_category_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls_list.add_child(gacha_category_row)
	add_gacha_category_button("hero", "Герои", "party")
	add_gacha_category_button("civilian", "Обыватели", "summon_civilian")
	set_gacha_category("hero")
	summon_button = _make_button("Призыв", InputAdapter.CMD_SUMMON, "summon")
	controls_list.add_child(summon_button)
	summon_multi_button = _make_button("Призыв ×10", InputAdapter.CMD_SUMMON_MULTI, "summon_multi")
	controls_list.add_child(summon_multi_button)
	claim_missions_button = _make_button("Забрать награды", InputAdapter.CMD_CLAIM_MISSIONS, "missions")
	controls_list.add_child(claim_missions_button)
	buy_button = _make_button("Купить настой", InputAdapter.CMD_BUY_ITEM, "buy")
	controls_list.add_child(buy_button)
	sell_button = _make_button("Продать настой", InputAdapter.CMD_SELL_ITEM, "sell")
	controls_list.add_child(sell_button)
	transfer_button = _make_button("Передать настой", InputAdapter.CMD_TRANSFER_ITEM, "transfer")
	controls_list.add_child(transfer_button)
	var roster_heading := _make_heading("Состав отряда")
	controls_list.add_child(roster_heading)
	promote_button = _make_button("Взять в отряд", InputAdapter.CMD_PROMOTE_RESERVE, "promote")
	controls_list.add_child(promote_button)
	demote_button = _make_button("В резерв", InputAdapter.CMD_DEMOTE_PARTY, "demote")
	controls_list.add_child(demote_button)
	var commander_heading := _make_heading("Влияние командира")
	controls_list.add_child(commander_heading)
	praise_button = _make_button("Похвалить", InputAdapter.CMD_PRAISE, "praise")
	controls_list.add_child(praise_button)
	reprimand_button = _make_button("Порицание", InputAdapter.CMD_REPRIMAND, "reprimand")
	controls_list.add_child(reprimand_button)
	rest_button = _make_button("Дать отдых", InputAdapter.CMD_REST, "rest")
	controls_list.add_child(rest_button)
	save_button = _make_button("Сохранить", InputAdapter.CMD_SAVE, "save")
	controls_list.add_child(save_button)

# --- Боевые приказы (этап N4a) ------------------------------------------------

## Панель приказов в колонке «Управление» (видна во время боя/результата).
func _build_battle_orders_panel(parent: Control) -> void:
	battle_orders_panel = VBoxContainer.new()
	battle_orders_panel.add_theme_constant_override("separation", 6)
	battle_orders_panel.visible = false
	battle_orders_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(battle_orders_panel)
	var heading := _make_heading("ПРИКАЗЫ В БОЮ")
	battle_orders_panel.add_child(heading)
	battle_orders_status_label = Label.new()
	battle_orders_status_label.text = "Приказ: Свободная тактика"
	battle_orders_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	battle_orders_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	battle_orders_status_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	battle_orders_status_label.add_theme_color_override("font_color", UiTheme.COLOR_TEXT)
	battle_orders_panel.add_child(battle_orders_status_label)
	battle_orders_row = HFlowContainer.new()
	battle_orders_row.add_theme_constant_override("h_separation", 6)
	battle_orders_row.add_theme_constant_override("v_separation", 6)
	battle_orders_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	battle_orders_panel.add_child(battle_orders_row)
	for raw_def in BATTLE_ORDER_BUTTON_DEFS:
		var def: Dictionary = raw_def
		var order_id := String(def.get("id", ""))
		var button := _make_battle_order_button(
			String(def.get("panel", order_id)),
			String(def.get("icon", "")),
			String(def.get("tooltip", "")),
			order_id
		)
		battle_orders_row.add_child(button)
		battle_order_panel_buttons[order_id] = button

## Компактная полоса приказов в боевой вкладке (только compact-раскладка,
## видна во время боя) — не перекрывает арену/журнал, идёт в потоке прокрутки.
func _build_compact_battle_orders_bar(center_list: Control) -> void:
	compact_battle_orders_bar = PanelContainer.new()
	compact_battle_orders_bar.visible = false
	compact_battle_orders_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_list.add_child(compact_battle_orders_bar)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 4)
	compact_battle_orders_bar.add_child(inner)
	compact_battle_orders_status_label = Label.new()
	compact_battle_orders_status_label.text = "Приказ: Свободная тактика"
	compact_battle_orders_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	compact_battle_orders_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	compact_battle_orders_status_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	compact_battle_orders_status_label.add_theme_color_override("font_color", UiTheme.COLOR_TEXT)
	inner.add_child(compact_battle_orders_status_label)
	compact_battle_orders_row = HFlowContainer.new()
	compact_battle_orders_row.add_theme_constant_override("h_separation", 6)
	compact_battle_orders_row.add_theme_constant_override("v_separation", 4)
	compact_battle_orders_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_child(compact_battle_orders_row)
	for raw_def in BATTLE_ORDER_BUTTON_DEFS:
		var def: Dictionary = raw_def
		var order_id := String(def.get("id", ""))
		var button := _make_battle_order_button(
			String(def.get("bar", order_id)),
			String(def.get("icon", "")),
			String(def.get("tooltip", "")),
			order_id
		)
		compact_battle_orders_row.add_child(button)
		compact_battle_order_buttons[order_id] = button

func _make_battle_order_button(caption: String, icon_name: String, tooltip: String, order_id: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.tooltip_text = tooltip
	button.custom_minimum_size = Vector2(0, UiTheme.MIN_TOUCH_TARGET)
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_apply_button_icon(button, icon_name, BUTTON_ICON_MAX_WIDTH)
	input_adapter.bind_button(button, InputAdapter.CMD_BATTLE_ORDER, {"order": order_id})
	return button

## Обновляет панель приказов: видимость, статус активного приказа/отказа,
## доступность и подсветку кнопок. Вызывается контроллером `game.gd`.
func set_battle_orders_state(state: Dictionary) -> void:
	_battle_orders_visible = bool(state.get("visible", false))
	var enabled := bool(state.get("enabled", false))
	var status_text := String(state.get("status_text", "Приказ: Свободная тактика"))
	var active_order := String(state.get("order_id", "free_tactics"))
	if battle_orders_panel != null:
		battle_orders_panel.visible = _battle_orders_visible
	if compact_battle_orders_bar != null:
		compact_battle_orders_bar.visible = _battle_orders_visible and layout_mode == "compact"
	if battle_orders_status_label != null:
		battle_orders_status_label.text = status_text
	if compact_battle_orders_status_label != null:
		compact_battle_orders_status_label.text = status_text
	for order_id in battle_order_panel_buttons.keys():
		var panel_button: Variant = battle_order_panel_buttons[order_id]
		if panel_button is Button:
			(panel_button as Button).disabled = not enabled
			(panel_button as Button).modulate = BATTLE_ORDER_ACTIVE_COLOR if String(order_id) == active_order else HERO_CARD_DEFAULT_COLOR
	for order_id in compact_battle_order_buttons.keys():
		var bar_button: Variant = compact_battle_order_buttons[order_id]
		if bar_button is Button:
			(bar_button as Button).disabled = not enabled
			(bar_button as Button).modulate = BATTLE_ORDER_ACTIVE_COLOR if String(order_id) == active_order else HERO_CARD_DEFAULT_COLOR

func _refresh_compact_order_bar_visibility() -> void:
	if compact_battle_orders_bar != null:
		compact_battle_orders_bar.visible = _battle_orders_visible and layout_mode == "compact"

# --- Витрина авторского героя: оверлей (этап H1) -----------------------------

## Оверлей «Витрина героя»: identity-ресурсы и проигрывание анимаций по
## манифесту (HeroShowcase). Скрыт по умолчанию; открывается кнопкой
## «Витрина героя» в панели выбранного героя (только для authored-героев).
func _build_showcase_overlay() -> void:
	showcase_overlay = PanelContainer.new()
	showcase_overlay.visible = false
	margin.add_child(showcase_overlay)
	var overlay_margin := MarginContainer.new()
	overlay_margin.add_theme_constant_override("margin_left", 12)
	overlay_margin.add_theme_constant_override("margin_right", 12)
	overlay_margin.add_theme_constant_override("margin_top", 12)
	overlay_margin.add_theme_constant_override("margin_bottom", 12)
	showcase_overlay.add_child(overlay_margin)
	var overlay_scroll := ScrollContainer.new()
	overlay_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	overlay_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overlay_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	overlay_margin.add_child(overlay_scroll)
	var overlay_box := VBoxContainer.new()
	overlay_box.add_theme_constant_override("separation", 8)
	overlay_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overlay_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	overlay_scroll.add_child(overlay_box)
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 10)
	header_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overlay_box.add_child(header_row)
	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 0)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(title_box)
	showcase_title_label = Label.new()
	showcase_title_label.text = "ВИТРИНА ГЕРОЯ"
	showcase_title_label.add_theme_font_size_override("font_size", 20)
	showcase_title_label.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
	showcase_title_label.clip_text = true
	title_box.add_child(showcase_title_label)
	showcase_subtitle_label = Label.new()
	showcase_subtitle_label.text = "Авторский комплект: identity, спрайты и анимации по манифесту (pixel art, nearest; спрайты 48×48, полный арт из концепта владельца)."
	showcase_subtitle_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	showcase_subtitle_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	showcase_subtitle_label.clip_text = true
	title_box.add_child(showcase_subtitle_label)
	showcase_close_button = Button.new()
	showcase_close_button.text = "Закрыть"
	showcase_close_button.custom_minimum_size = Vector2(120, UiTheme.MIN_TOUCH_TARGET)
	showcase_close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	showcase_close_button.focus_mode = Control.FOCUS_NONE
	showcase_close_button.pressed.connect(_on_showcase_close_pressed)
	header_row.add_child(showcase_close_button)
	hero_showcase = HeroShowcase.new()
	hero_showcase.set_assets(assets)
	hero_showcase.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_showcase.size_flags_vertical = Control.SIZE_EXPAND_FILL
	overlay_box.add_child(hero_showcase)

## View-модели авторских героев {hero_id: view} (от контроллера/сессии).
## Чужие/legacy герои просто отсутствуют в карте — для них остаётся fallback.
func set_authored_views(views: Dictionary) -> void:
	if typeof(views) == TYPE_DICTIONARY:
		authored_views = views.duplicate(true)
	else:
		authored_views = {}
	_refresh_showcase_button()
	if is_showcase_visible():
		_refresh_showcase()
	_apply_detail_portrait()
	# Этап 52: авторские спрайты героев (magnus) в 2D-сцене хаба хаба-панели.
	if hub_lobby != null:
		hub_lobby.set_authored_sprites(_authored_sprite_map())

## Карта {hero_id: Texture2D} первого кадра idle authored-анимации героя
## (48×48 nearest из content/heroes через AssetLibrary). Legacy-героев в карте нет.
func _authored_sprite_map() -> Dictionary:
	var result := {}
	for raw_id in authored_views.keys():
		var hero_id := String(raw_id).strip_edges()
		if hero_id.is_empty():
			continue
		var raw_view: Variant = authored_views[raw_id]
		if typeof(raw_view) != TYPE_DICTIONARY:
			continue
		var raw_animations: Variant = (raw_view as Dictionary).get("animations", {})
		if typeof(raw_animations) != TYPE_DICTIONARY:
			continue
		var raw_idle: Variant = (raw_animations as Dictionary).get("idle", null)
		if typeof(raw_idle) != TYPE_DICTIONARY:
			continue
		var raw_frames: Variant = (raw_idle as Dictionary).get("frames", [])
		if typeof(raw_frames) != TYPE_ARRAY or (raw_frames as Array).is_empty():
			continue
		var texture := assets.texture_from_path(String((raw_frames as Array)[0]))
		if texture != null:
			result[hero_id] = texture
	return result

func set_showcase_visible(visible_flag: bool) -> void:
	if showcase_overlay == null:
		return
	showcase_overlay.visible = visible_flag
	if visible_flag:
		_refresh_showcase()
	elif hero_showcase != null:
		hero_showcase.stop()

func is_showcase_visible() -> bool:
	return showcase_overlay != null and showcase_overlay.visible

func _on_showcase_pressed() -> void:
	if not authored_views.has(last_selected_hero_id):
		return
	set_showcase_visible(true)

func _on_showcase_close_pressed() -> void:
	set_showcase_visible(false)

func _authored_identity(hero_id: String) -> Dictionary:
	if hero_id.is_empty() or not authored_views.has(hero_id):
		return {}
	var raw_view: Variant = authored_views[hero_id]
	if typeof(raw_view) != TYPE_DICTIONARY:
		return {}
	var raw_identity: Variant = (raw_view as Dictionary).get("identity", null)
	return raw_identity if typeof(raw_identity) == TYPE_DICTIONARY else {}

func _refresh_showcase_button() -> void:
	if showcase_button == null:
		return
	var has_authored := not _authored_identity(last_selected_hero_id).is_empty()
	showcase_button.disabled = not has_authored
	showcase_button.tooltip_text = "" if has_authored else "У выбранного героя нет авторского комплекта"

func _refresh_showcase() -> void:
	if hero_showcase == null:
		return
	var raw_view: Variant = authored_views.get(last_selected_hero_id, null)
	if typeof(raw_view) == TYPE_DICTIONARY:
		# Не перезапускаем анимацию, если витрина уже показывает этого же героя
		# с теми же данными (обновление UI/выбор не сбрасывают воспроизведение);
		# при изменении view-модели (например, hot-reload контента) — обновляем.
		var view: Dictionary = raw_view
		if hero_showcase.has_hero() and hero_showcase.current_hero_id() == last_selected_hero_id and hero_showcase.view_signature() == HeroShowcase.view_signature_of(view):
			return
		hero_showcase.show_hero(view)
	else:
		if not hero_showcase.has_hero() and hero_showcase.empty_label_visible():
			return
		hero_showcase.show_hero({})

func _card_icon_texture(hero_id: String, hero_class: String, rarity: String) -> Texture2D:
	var identity := _authored_identity(hero_id)
	var portrait_path := String(identity.get("portrait", ""))
	if not portrait_path.is_empty():
		var authored_texture := assets.texture_from_path(portrait_path)
		if authored_texture != null:
			return authored_texture
	return assets.hero_texture(hero_id, hero_class, rarity)

# --- Мир и исследование: экран мира (этап 2A) ---------------------------------

func _build_world_screen() -> void:
	world_screen = WorldScreen.new()
	world_screen.name = "WorldScreen"
	host.add_child(world_screen)
	world_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	world_screen.setup({"input_adapter": input_adapter, "assets": assets})
	world_screen.visible = false
	world_screen.close_requested.connect(func() -> void: world_close_requested.emit())
	world_screen.run_report_closed.connect(func() -> void: world_run_report_closed.emit())
	world_screen.battle_result_closed.connect(func() -> void: world_battle_result_closed.emit())
	if world_toggle_button != null:
		world_toggle_button.disabled = false

## Этап N2: UX-каркас V2.1 поверх пространственного хаба.
func _build_hub_shell() -> void:
	hub_shell = HubShell.new()
	hub_shell.name = "HubShell"
	hub_shell.set_assets(assets)
	host.add_child(hub_shell)
	hub_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hub_shell.visible = false
	hub_shell.nav_requested.connect(func(screen_id: String) -> void: hub_shell_nav_requested.emit(screen_id))
	hub_shell.back_requested.connect(func() -> void: hub_shell_back_requested.emit())
	hub_shell.party_action_requested.connect(func(action: String, hero_id: String, other_id: String) -> void:
		hub_shell_party_action_requested.emit(action, hero_id, other_id)
	)
	hub_shell.hero_selected.connect(func(hero_id: String) -> void: hub_shell_hero_selected.emit(hero_id))
	hub_shell.adventure_launch_requested.connect(func(floor_id: String) -> void: hub_shell_adventure_launch_requested.emit(floor_id))
	hub_shell.adventure_auto_report_requested.connect(func(floor_id: String) -> void: hub_shell_adventure_auto_report_requested.emit(floor_id))
	hub_shell.run_report_closed.connect(func() -> void: hub_shell_run_report_closed.emit())
	hub_shell.guild_action_requested.connect(func(action: String) -> void: hub_shell_guild_action_requested.emit(action))
	hub_shell.summons_legacy_requested.connect(func() -> void: hub_shell_summons_legacy_requested.emit())
	hub_shell.summons_action_requested.connect(func(action: String) -> void: hub_shell_summons_action_requested.emit(action))
	hub_shell.hero_spark_requested.connect(func(hero_id: String) -> void: hub_shell_hero_spark_requested.emit(hero_id))

## Портрет героя для карточек/экранов каркаса (авторский portrait или fallback).
func hero_portrait_texture(hero_id: String, hero_class: String = "", rarity: String = "") -> Texture2D:
	return _card_icon_texture(hero_id, hero_class, rarity)

## View-модель авторского героя из уже загруженной карты (для витрины HeroShowcase).
func authored_view_for(hero_id: String) -> Dictionary:
	if hero_id.is_empty() or not authored_views.has(hero_id):
		return {}
	var raw_view: Variant = authored_views[hero_id]
	if typeof(raw_view) == TYPE_DICTIONARY:
		return (raw_view as Dictionary).duplicate(true)
	return {}

## Полный арт authored-героя (identity.full_art) как текстура; null для legacy.
func authored_full_art_texture(hero_id: String) -> Texture2D:
	var identity := _authored_identity(hero_id)
	var path := String(identity.get("full_art", "")).strip_edges()
	if path.is_empty():
		return null
	return assets.texture_from_path(path)

## Основной экран меню (корень UI) — для ScreenStack (скрывается на время мира).
func main_screen_node() -> Control:
	return margin

func is_world_visible() -> bool:
	return world_screen != null and world_screen.visible

# --- Хаб-лобби: сборка оверлея -----------------------------------------------

## Оверлей хаба-лобби: заголовок, 2D-сцена `HubLobby` с интерактивными
## точками, панель выбранной точки (описание, жители, кнопки действий,
## журнал обратной связи). Скрыт по умолчанию; показывает `set_hub_visible`.
func _build_hub_overlay() -> void:
	# Этап 7a: корень оверлея — полноэкранный Control в host (над миром), с
	# внутренними отступами раскладки (зеркалят margin), чтобы панель хаба
	# открывалась и из меню, и поверх пространственного хаба без сдвигов.
	hub_root = Control.new()
	hub_root.name = "HubOverlayRoot"
	hub_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hub_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(hub_root)
	hub_root_margin = MarginContainer.new()
	hub_root_margin.name = "HubOverlayMargin"
	hub_root_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hub_root_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hub_root.add_child(hub_root_margin)
	hub_overlay = PanelContainer.new()
	hub_overlay.visible = false
	hub_root_margin.add_child(hub_overlay)
	var overlay_margin := MarginContainer.new()
	overlay_margin.add_theme_constant_override("margin_left", 12)
	overlay_margin.add_theme_constant_override("margin_right", 12)
	overlay_margin.add_theme_constant_override("margin_top", 12)
	overlay_margin.add_theme_constant_override("margin_bottom", 12)
	hub_overlay.add_child(overlay_margin)
	var overlay_scroll := ScrollContainer.new()
	overlay_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	overlay_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overlay_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	overlay_margin.add_child(overlay_scroll)
	var overlay_box := VBoxContainer.new()
	overlay_box.add_theme_constant_override("separation", 8)
	overlay_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overlay_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	overlay_scroll.add_child(overlay_box)

	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 10)
	header_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overlay_box.add_child(header_row)
	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 0)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(title_box)
	hub_title_label = Label.new()
	hub_title_label.text = "Хаб гильдии"
	hub_title_label.add_theme_font_size_override("font_size", 20)
	hub_title_label.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
	hub_title_label.clip_text = true
	title_box.add_child(hub_title_label)
	hub_tagline_label = Label.new()
	hub_tagline_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	hub_tagline_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	hub_tagline_label.clip_text = true
	title_box.add_child(hub_tagline_label)
	hub_close_button = Button.new()
	hub_close_button.text = "Закрыть (Esc)"
	hub_close_button.custom_minimum_size = Vector2(140, UiTheme.MIN_TOUCH_TARGET)
	hub_close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hub_close_button.focus_mode = Control.FOCUS_NONE
	input_adapter.bind_button(hub_close_button, InputAdapter.CMD_CLOSE_HUB)
	header_row.add_child(hub_close_button)

	hub_lobby = HubLobby.new()
	hub_lobby.set_assets(assets)
	hub_lobby.custom_minimum_size = Vector2(0, HUB_LOBBY_MIN_HEIGHT_WIDE)
	hub_lobby.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hub_lobby.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hub_lobby.location_selected.connect(_on_hub_lobby_location_selected)
	overlay_box.add_child(hub_lobby)

	var detail_panel := PanelContainer.new()
	detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overlay_box.add_child(detail_panel)
	var detail_box := VBoxContainer.new()
	detail_box.add_theme_constant_override("separation", 4)
	detail_panel.add_child(detail_box)
	var detail_header := HBoxContainer.new()
	detail_header.add_theme_constant_override("separation", 8)
	detail_box.add_child(detail_header)
	hub_location_name_label = Label.new()
	hub_location_name_label.text = "Выберите точку на карте"
	hub_location_name_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_HEADING)
	hub_location_name_label.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
	hub_location_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hub_location_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_header.add_child(hub_location_name_label)
	hub_summary_label = Label.new()
	hub_summary_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	hub_summary_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	hub_summary_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	detail_header.add_child(hub_summary_label)
	hub_location_desc_label = Label.new()
	hub_location_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hub_location_desc_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_box.add_child(hub_location_desc_label)
	# Этап 52 (mobile UX): кнопки действий точки — сразу под описанием, до списка
	# жителей: в компактной раскладке (телефон landscape) они видны без прокрутки.
	hub_actions_row = HBoxContainer.new()
	hub_actions_row.add_theme_constant_override("separation", 8)
	hub_actions_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_box.add_child(hub_actions_row)
	hub_citizen_actions_row = HFlowContainer.new()
	hub_citizen_actions_row.add_theme_constant_override("h_separation", 8)
	hub_citizen_actions_row.add_theme_constant_override("v_separation", 6)
	hub_citizen_actions_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hub_citizen_actions_row.visible = false
	detail_box.add_child(hub_citizen_actions_row)
	hub_residents_label = Label.new()
	hub_residents_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hub_residents_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	hub_residents_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	hub_residents_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_box.add_child(hub_residents_label)
	hub_log = RichTextLabel.new()
	hub_log.bbcode_enabled = true
	hub_log.scroll_following = true
	hub_log.custom_minimum_size.y = HUB_LOG_HEIGHT_WIDE
	hub_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hub_log.add_theme_font_size_override("normal_font_size", UiTheme.FONT_SIZE_SMALL)
	detail_box.add_child(hub_log)

func _on_hub_lobby_location_selected(location_id: String) -> void:
	hub_location_selected.emit(location_id)

## Показать/скрыть оверлей хаба-лобби.
func set_hub_visible(visible_flag: bool) -> void:
	if hub_overlay == null:
		return
	hub_overlay.visible = visible_flag

func is_hub_visible() -> bool:
	return hub_overlay != null and hub_overlay.visible

## Данные хаба: готовое представление для сцены и
## отформатированная шапка `{title, tagline, summary}`.
func set_hub_data(view: Dictionary, header: Dictionary) -> void:
	if hub_lobby != null:
		hub_lobby.set_hub_view(view)
	if hub_title_label != null:
		var title := String(header.get("title", "")).strip_edges()
		hub_title_label.text = title if not title.is_empty() else "Хаб гильдии"
	if hub_tagline_label != null:
		hub_tagline_label.text = String(header.get("tagline", "")).strip_edges()
	if hub_summary_label != null:
		hub_summary_label.text = String(header.get("summary", "")).strip_edges()

## Всплывающие реплики жителей по событиям «Дня гильдии» (этап 41, живое
## лобби): список событий отчёта (`kind`, `citizen_id`/`hero_id`, `text`).
## Возвращает число показанных пузырей (не более `MAX_BUBBLES`).
func show_hub_bubbles(raw_events: Variant, ttl: float = -1.0) -> int:
	if hub_lobby == null:
		return 0
	if ttl > 0.0:
		return hub_lobby.show_bubbles(raw_events, ttl)
	return hub_lobby.show_bubbles(raw_events)

## Очищает всплывающие реплики хаба (при открытии/закрытии хаба и старте боя,
## чтобы реплики прошлого визита не всплывали устаревшими).
func clear_hub_bubbles() -> void:
	if hub_lobby != null:
		hub_lobby.clear_bubbles()

## Выбранная точка и её детали `{name, description, residents, actions}`;
## `actions` — список `{command, label, icon}` (кнопки привязываются к
## `InputAdapter` как обычные команды игры).
func set_hub_selection(location_id: String, detail: Dictionary) -> void:
	if hub_lobby != null:
		hub_lobby.set_selected(location_id)
	if hub_location_name_label != null:
		var title := String(detail.get("name", "")).strip_edges()
		hub_location_name_label.text = title if not title.is_empty() else "Выберите точку на карте"
	if hub_location_desc_label != null:
		hub_location_desc_label.text = String(detail.get("description", "")).strip_edges()
	if hub_residents_label != null:
		hub_residents_label.text = String(detail.get("residents", "")).strip_edges()
	_rebuild_hub_actions(detail.get("actions", []))
	_rebuild_hub_citizen_actions(detail.get("citizen_actions", []))

# Кнопки действий с жителями выбранной точки (обучение/мастер/назначение):
# список `{citizen_id, action, label, icon, disabled, tooltip}`. Кнопки не
# удерживают фокус, высота 48 px; нажатие сообщает контроллеру пару
# (citizen_id, action) сигналом `hub_citizen_action_requested`.
func _rebuild_hub_citizen_actions(raw_actions: Variant) -> void:
	if hub_citizen_actions_row == null:
		return
	_clear_children(hub_citizen_actions_row)
	var added := 0
	if typeof(raw_actions) == TYPE_ARRAY:
		for raw_action in (raw_actions as Array):
			if typeof(raw_action) != TYPE_DICTIONARY:
				continue
			var action: Dictionary = raw_action
			var citizen_id := String(action.get("citizen_id", "")).strip_edges()
			var action_id := String(action.get("action", "")).strip_edges()
			var label := String(action.get("label", "")).strip_edges()
			if citizen_id.is_empty() or action_id.is_empty() or label.is_empty():
				continue
			var button := Button.new()
			button.text = label
			button.custom_minimum_size = Vector2(0, UiTheme.MIN_TOUCH_TARGET)
			button.focus_mode = Control.FOCUS_NONE
			button.disabled = bool(action.get("disabled", false))
			button.tooltip_text = String(action.get("tooltip", "")).strip_edges()
			var icon_name := String(action.get("icon", "")).strip_edges()
			if not icon_name.is_empty():
				button.icon = assets.icon_texture(icon_name)
				button.add_theme_constant_override("icon_max_width", BUTTON_ICON_MAX_WIDTH)
			button.pressed.connect(_on_hub_citizen_action_pressed.bind(citizen_id, action_id))
			hub_citizen_actions_row.add_child(button)
			added += 1
	hub_citizen_actions_row.visible = added > 0

func _on_hub_citizen_action_pressed(citizen_id: String, action: String) -> void:
	hub_citizen_action_requested.emit(citizen_id, action)

# Переключатель категории призыва: `hero` (герои) или `civilian` (обыватели).
func add_gacha_category_button(category: String, caption: String, icon_name: String) -> void:
	if gacha_category_row == null:
		return
	var button := Button.new()
	button.text = caption
	button.toggle_mode = true
	button.custom_minimum_size.y = UiTheme.MIN_TOUCH_TARGET
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	_apply_button_icon(button, icon_name, BUTTON_ICON_MAX_WIDTH)
	button.pressed.connect(_on_gacha_category_pressed.bind(category))
	gacha_category_row.add_child(button)
	gacha_category_buttons[category] = button

func set_gacha_category(category: String) -> void:
	var normalized := category.strip_edges()
	if normalized != "hero" and normalized != "civilian":
		normalized = "hero"
	gacha_category = normalized
	for key in gacha_category_buttons.keys():
		var button: Variant = gacha_category_buttons[key]
		if button is Button:
			(button as Button).button_pressed = String(key) == normalized

func _on_gacha_category_pressed(category: String) -> void:
	if category == gacha_category:
		set_gacha_category(category)
		return
	set_gacha_category(category)
	gacha_category_changed.emit(gacha_category)

## Пересобирает кнопки действий выбранной точки (или подсказку, если действий
## нет). Кнопки — 48 px, без фокуса, с иконками, привязаны к `InputAdapter`.
func _rebuild_hub_actions(raw_actions: Variant) -> void:
	if hub_actions_row == null:
		return
	_clear_children(hub_actions_row)
	var added := 0
	if typeof(raw_actions) == TYPE_ARRAY:
		for raw_action in (raw_actions as Array):
			if typeof(raw_action) != TYPE_DICTIONARY:
				continue
			var action: Dictionary = raw_action
			var command := String(action.get("command", "")).strip_edges()
			var label := String(action.get("label", "")).strip_edges()
			if label.is_empty():
				continue
			# Действие без команды — информационная (недоступная) кнопка,
			# например подпись закрытой точки хаба «Откроется после этажа N».
			if command.is_empty():
				var hint_button := Button.new()
				hint_button.text = label
				hint_button.disabled = true
				hint_button.focus_mode = Control.FOCUS_NONE
				hint_button.custom_minimum_size = Vector2(0, UiTheme.MIN_TOUCH_TARGET)
				hub_actions_row.add_child(hint_button)
				added += 1
				continue
			var button := _make_button(label, command, String(action.get("icon", "")).strip_edges())
			button.disabled = bool(action.get("disabled", false))
			hub_actions_row.add_child(button)
			added += 1
	if added == 0:
		var hint := Label.new()
		hint.text = "Здесь нечего делать — просто загляните."
		hint.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
		hint.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
		hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hub_actions_row.add_child(hint)

## Очищает журнал обратной связи хаба (при открытии хаба и старте боя).
func clear_hub_log() -> void:
	_hub_log_lines.clear()
	if hub_log != null:
		hub_log.clear()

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

func _make_button(caption: String, command: String, icon_name: String = "") -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = UiTheme.MIN_TOUCH_TARGET
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Действия не должны удерживать клавиатурный фокус: иначе Space/Enter
	# повторно нажимают последнюю кнопку вместо горячих клавиш.
	button.focus_mode = Control.FOCUS_NONE
	_apply_button_icon(button, icon_name, BUTTON_ICON_MAX_WIDTH)
	input_adapter.bind_button(button, command)
	return button

func _make_tab_button(caption: String, icon_name: String = "") -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = UiTheme.MIN_TOUCH_TARGET
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.toggle_mode = true
	_apply_button_icon(button, icon_name, TAB_ICON_MAX_WIDTH)
	return button

func _apply_button_icon(button: Button, icon_name: String, max_width: int) -> void:
	if icon_name.is_empty() or button == null:
		return
	button.icon = assets.icon_texture(icon_name)
	button.expand_icon = false
	button.add_theme_constant_override("icon_max_width", max_width)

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
	if hub_root_margin != null:
		hub_root_margin.add_theme_constant_override("margin_left", int(insets.get("left", base_margins["horizontal"])))
		hub_root_margin.add_theme_constant_override("margin_right", int(insets.get("right", base_margins["horizontal"])))
		hub_root_margin.add_theme_constant_override("margin_top", int(insets.get("top", base_margins["vertical"])))
		hub_root_margin.add_theme_constant_override("margin_bottom", int(insets.get("bottom", base_margins["vertical"])))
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
	if hub_shell != null:
		hub_shell.set_layout_mode(layout_mode)
	compact_tab_bar.visible = compact
	if banner != null:
		banner.custom_minimum_size.y = BANNER_HEIGHT_COMPACT if compact else BANNER_HEIGHT_WIDE
	if compact:
		title_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_TITLE_COMPACT)
		status_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_STATUS_COMPACT)
		subtitle_label.visible = false
		# На мобильной высоте лог и список заданий компактнее, чтобы панель
		# помещалась без выхода за нижний отступ.
		mission_scroll.custom_minimum_size.y = 60
		log_box.custom_minimum_size.y = 84
		if battle_arena != null:
			battle_arena.custom_minimum_size.y = BATTLE_ARENA_HEIGHT_COMPACT
		if enemy_scroll != null:
			enemy_scroll.custom_minimum_size.y = ENEMY_SCROLL_HEIGHT_COMPACT
		if hub_toggle_button != null:
			# Touch-цель 48 dp сохраняется и в компактном режиме.
			hub_toggle_button.custom_minimum_size = Vector2(76, UiTheme.MIN_TOUCH_TARGET)
		_refresh_compact_order_bar_visibility()
		if hub_title_label != null:
			hub_title_label.add_theme_font_size_override("font_size", 18)
		if hub_lobby != null:
			hub_lobby.custom_minimum_size.y = HUB_LOBBY_MIN_HEIGHT_COMPACT
		if hub_log != null:
			hub_log.custom_minimum_size.y = HUB_LOG_HEIGHT_COMPACT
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
	mission_scroll.custom_minimum_size.y = MISSION_SCROLL_HEIGHT_WIDE
	log_box.custom_minimum_size.y = 96
	if battle_arena != null:
		battle_arena.custom_minimum_size.y = BATTLE_ARENA_HEIGHT_WIDE
	if enemy_scroll != null:
		enemy_scroll.custom_minimum_size.y = ENEMY_SCROLL_HEIGHT_WIDE
	if hub_toggle_button != null:
		hub_toggle_button.custom_minimum_size = Vector2(76, UiTheme.MIN_TOUCH_TARGET)
	if hub_title_label != null:
		hub_title_label.add_theme_font_size_override("font_size", 20)
	if hub_lobby != null:
		hub_lobby.custom_minimum_size.y = HUB_LOBBY_MIN_HEIGHT_WIDE
	if hub_log != null:
		hub_log.custom_minimum_size.y = HUB_LOG_HEIGHT_WIDE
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
	_refresh_compact_order_bar_visibility()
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

func set_hero_detail(text: String, hero_id: String = "", hero_class: String = "", rarity: String = "") -> void:
	if hero_detail_label != null:
		hero_detail_label.text = text
	_last_hero_id = hero_id.strip_edges()
	_last_hero_class = hero_class
	_last_hero_rarity = rarity
	# Пустой выбор (например, «Нет героев.») сбрасывает и id для витрины,
	# чтобы кнопка не открывала ранее выбранного героя.
	last_selected_hero_id = _last_hero_id
	_apply_detail_portrait()
	_refresh_showcase_button()
	if is_showcase_visible():
		_refresh_showcase()

func _apply_detail_portrait() -> void:
	if hero_detail_portrait == null:
		return
	if _last_hero_id.is_empty():
		hero_detail_portrait.texture = null
		hero_detail_portrait.visible = false
		return
	var identity := _authored_identity(_last_hero_id)
	var portrait_path := String(identity.get("portrait", ""))
	var texture: Texture2D = null
	if not portrait_path.is_empty():
		texture = assets.texture_from_path(portrait_path)
	if texture == null:
		texture = assets.hero_texture(_last_hero_id, _last_hero_class, _last_hero_rarity)
	hero_detail_portrait.texture = texture
	hero_detail_portrait.visible = true

func append_log(message: String) -> void:
	if log_box != null:
		log_box.append_text(message + "\n")
	# Обратная связь по действиям хаба видна и в оверлее хаба, пока он открыт:
	# кольцевой буфер последних HUB_LOG_MAX_LINES строк (рост ограничен, боевые
	# и прочие строки вне хаба в него не попадают).
	if hub_log != null and is_hub_visible():
		_hub_log_lines.append(message)
		while _hub_log_lines.size() > HUB_LOG_MAX_LINES:
			_hub_log_lines.pop_front()
		hub_log.clear()
		hub_log.append_text("\n".join(_hub_log_lines) + "\n")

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
		var hero_id := _safe_text(hero.get("id", ""), "")
		card.icon = _card_icon_texture(hero_id, _safe_text(hero.get("class", ""), ""), _safe_text(hero.get("rarity", ""), ""))
		card.expand_icon = false
		card.add_theme_constant_override("icon_max_width", CARD_PORTRAIT_MAX_WIDTH)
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
				is_selected = _safe_text((hero_variant as Dictionary).get("id", ""), "") == selected_id.strip_edges()
			(card as Button).modulate = HERO_CARD_SELECTED_COLOR if is_selected else HERO_CARD_DEFAULT_COLOR

func set_collection_summary(text: String) -> void:
	if collection_summary_label != null:
		collection_summary_label.text = text

## Отрисовывает карточки коллекции (отряд и резерв) в порядке переданных
## записей представления коллекции; выбор сообщает сигналом `hero_selected`.
## Карточки — кнопки 48 px без фокуса с портретом героя.
func render_collection(entries: Array, selected_id: String) -> void:
	if collection_container == null:
		return
	_clear_children(collection_container)
	for entry_variant in entries:
		if typeof(entry_variant) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = entry_variant
		var card := Button.new()
		card.alignment = HORIZONTAL_ALIGNMENT_LEFT
		card.custom_minimum_size.y = UiTheme.MIN_TOUCH_TARGET
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.focus_mode = Control.FOCUS_NONE
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.text = _collection_card_text(entry)
		var hero_id := _safe_text(entry.get("hero_id", ""), "")
		card.icon = _card_icon_texture(hero_id, _safe_text(entry.get("class", ""), ""), _safe_text(entry.get("rarity", ""), ""))
		card.expand_icon = false
		card.add_theme_constant_override("icon_max_width", CARD_PORTRAIT_MAX_WIDTH)
		card.pressed.connect(_on_hero_card_pressed.bind(hero_id))
		card.modulate = HERO_CARD_SELECTED_COLOR if hero_id == selected_id else HERO_CARD_DEFAULT_COLOR
		collection_container.add_child(card)

func highlight_collection_selected(entries: Array, selected_id: String) -> void:
	if collection_container == null:
		return
	for index in range(entries.size()):
		if index >= collection_container.get_child_count():
			break
		var card: Variant = collection_container.get_child(index)
		if card is Button:
			var entry_variant: Variant = entries[index]
			var is_selected := false
			if typeof(entry_variant) == TYPE_DICTIONARY:
				is_selected = _safe_text((entry_variant as Dictionary).get("hero_id", ""), "") == selected_id.strip_edges()
			(card as Button).modulate = HERO_CARD_SELECTED_COLOR if is_selected else HERO_CARD_DEFAULT_COLOR

func _collection_card_text(entry: Dictionary) -> String:
	var hero_name := _safe_text(entry.get("name", ""), "Герой")
	var hero_class := _safe_text(entry.get("class", ""), "Герой")
	var rarity := _safe_text(entry.get("rarity", ""), "")
	var identity := hero_class if rarity.is_empty() else "%s · %s" % [hero_class, rarity]
	var slot := maxi(0, _safe_int(entry.get("slot", 0), 0)) + 1
	var raw_in_party: Variant = entry.get("in_party", null)
	var in_party := bool(raw_in_party) if typeof(raw_in_party) == TYPE_BOOL else false
	var location_text := ("Отряд · место %d" % slot) if in_party else ("Резерв · %d" % slot)
	var duplicate_count := maxi(0, _safe_int(entry.get("duplicate_count", 0), 0))
	if duplicate_count > 0:
		location_text += " · дубликаты: %d" % duplicate_count
	return "%s · %s\nУР. %d   HP %d/%d   ATK %d   DEF %d\n%s" % [
		hero_name,
		identity,
		maxi(1, _safe_int(entry.get("level", 1), 1)),
		maxi(0, _safe_int(entry.get("hp", 0), 0)),
		maxi(0, _safe_int(entry.get("max_hp", 0), 0)),
		maxi(0, _safe_int(entry.get("attack", 0), 0)),
		maxi(0, _safe_int(entry.get("defense", 0), 0)),
		location_text,
	]

func _safe_text(value: Variant, fallback: String) -> String:
	if typeof(value) == TYPE_STRING:
		var text := String(value).strip_edges()
		if not text.is_empty():
			return text
	return fallback

func _safe_int(value: Variant, fallback: int) -> int:
	if typeof(value) == TYPE_INT:
		return int(value)
	if typeof(value) == TYPE_FLOAT and is_finite(float(value)):
		return int(value)
	return fallback

func _hero_card_text(hero: Dictionary) -> String:
	var hero_name := String(hero.get("name", "Герой"))
	var hero_class := _safe_text(hero.get("class", ""), "Герой")
	var raw_rarity: Variant = hero.get("rarity", "")
	var rarity: String = String(raw_rarity).strip_edges() if typeof(raw_rarity) == TYPE_STRING else ""
	var identity := hero_class if rarity.is_empty() else "%s · %s" % [hero_class, rarity]
	var alive_text := "В строю" if bool(hero.get("alive", true)) else "Выведен из строя"
	return "%s · %s\nУР. %d   ОПЫТ %d   HP %d/%d   ATK %d   DEF %d\n%s" % [
		hero_name,
		identity,
		int(hero.get("level", 0)),
		int(hero.get("xp", 0)),
		int(hero.get("hp", 0)),
		int(hero.get("max_hp", 0)),
		int(hero.get("attack", 0)),
		int(hero.get("defense", 0)),
		alive_text,
	]

# --- Графическая боевая арена (делегирование в BattleArena) -----------------

## Устанавливает состав арены (отряд/враги) и этаж; при смене состава
## эффекты сбрасываются, при том же составе обновляются HP/живость.
func sync_arena_roster(heroes: Array, enemies: Array, floor_number: int = 1) -> void:
	if battle_arena != null:
		battle_arena.set_roster(heroes, enemies, floor_number)

## Мягкая синхронизация состояния (HP/живость) без сброса анимаций.
func sync_arena_state(heroes: Array, enemies: Array) -> void:
	if battle_arena != null:
		battle_arena.sync_state(heroes, enemies)

## Проигрывает событие боя на арене; возвращает сводку визуального действия.
func play_arena_event(event: Dictionary) -> Dictionary:
	if battle_arena == null:
		return {}
	return battle_arena.play_event(event)

## Баннер результата боя (победа/поражение); `completed_floor` — пройденный
## этаж для подзаголовка (после победы этаж в сессии уже следующий).
func show_arena_result(victory: bool, completed_floor: int = 0, subtitle_override: String = "") -> void:
	if battle_arena != null:
		battle_arena.show_result(victory, completed_floor, subtitle_override)

## Пауза/скорость визуальных эффектов арены (синхронизация с боем).
func set_arena_paused(paused: bool) -> void:
	if battle_arena != null:
		battle_arena.set_paused(paused)

func set_arena_time_scale(scale: float) -> void:
	if battle_arena != null:
		battle_arena.set_time_scale(scale)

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
		var enemy_name := String(enemy.get("name", "Противник"))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var portrait := TextureRect.new()
		var content_sprite := String(enemy.get("sprite_path", "")).strip_edges()
		var creature_texture: Texture2D = assets.texture_from_path(content_sprite) if not content_sprite.is_empty() else null
		if creature_texture != null:
			portrait.texture = creature_texture
		else:
			portrait.texture = assets.enemy_texture(enemy_name)
		portrait.custom_minimum_size = Vector2(ENEMY_PORTRAIT_SIZE, ENEMY_PORTRAIT_SIZE)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(portrait)
		var line := Label.new()
		line.text = "%s   HP %d/%d   ATK %d" % [
			enemy_name,
			maxi(0, int(enemy.get("hp", 0))),
			int(enemy.get("max_hp", 0)),
			int(enemy.get("attack", 0)),
		]
		line.add_theme_color_override("font_color", UiTheme.COLOR_DANGER)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(line)
		# Поверженный противник приглушается (как и в журнале боя).
		if int(enemy.get("hp", 0)) <= 0:
			row.modulate = Color(1, 1, 1, 0.5)
		enemy_container.add_child(row)

func _clear_children(container: Container) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
