extends Control
## WorldScreen — экран мира поверх основного UI (этап 2A; docs/WORLD_EXPLORATION.md).
## Слой: Presentation. Содержит:
##  - SubViewport 640×360 (nearest) с миром, выводимый в UI целочисленным
##    масштабом с letterbox (PixelScale);
##  - HUD: название локации/комнаты, подсказка управления, подсказка действия,
##    панель реплики, кнопка «Назад»;
##  - touch-управление (WorldTouchControls: джойстик + кнопка действия);
##  - связку ExplorationService (домен) + PlayerController + WorldScene/WorldHost;
##  - публикацию событий `world_room_entered`/`world_object_interacted` в EventBus.
## Сам не читает файлы контента и не знает о сохранениях: модель локации и
## view-модель ведущего героя приходят от контроллера (game.gd).

signal close_requested
signal world_opened(world_id: String)
signal world_closed(world_id: String)
signal travel_requested(floor_ref: String, spawn_id: String)
signal save_requested
signal encounter_requested(payload: Dictionary)
signal reward_requested(reward_ref: String, context: Dictionary)
# Этап 7a: взаимодействие с точкой пространственного хаба (объект с hub_location_id).
signal hub_location_requested(location_id: String, context: Dictionary)
# Этап N1: панель исхода боя на карте мира закрыта (кнопка «Продолжить»).
signal battle_result_closed
# Этап N3b: кнопка «В хаб» в панели итогов забега (после завершения этажа).
signal run_report_closed
# Этап N1: отзыв отряда из экспедиции (кнопка наблюдателя/клавиша R).
signal withdraw_requested

const PixelScale = preload("res://scripts/presentation/world/pixel_scale.gd")
const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")
const ExpeditionDirector = preload("res://scripts/domain/exploration/expedition_director.gd")
const PlayerController = preload("res://scripts/presentation/world/player_controller.gd")
const WorldTouchControls = preload("res://scripts/presentation/ui/world_touch_controls.gd")
const ExpeditionHud = preload("res://scripts/presentation/ui/expedition_hud.gd")
const UiTheme = preload("res://scripts/presentation/ui/ui_theme.gd")

const CONTROL_MODE_OBSERVER := "observer"
const CONTROL_MODE_MANUAL := "manual"
const OBSERVER_FIXED_DT := 1.0 / 60.0
const OBSERVER_MAX_STEPS_PER_FRAME := 12
const OBSERVER_SPEEDS := [1.0, 2.0, 4.0]
const OBSERVER_DIALOGUE_SECONDS := 0.9

const BACKDROP_COLOR := Color("070b12")
const HUD_MARGIN := 16.0
const DIALOGUE_TOP := 72.0
const DIALOGUE_MAX_WIDTH := 620.0
const DIALOGUE_HEIGHT := 140.0

var input_adapter = null
var assets = null
var world_host = null
var event_bus = null

var backdrop: ColorRect
var view_clip: Control
var viewport_rect: TextureRect
var world_viewport: SubViewport
var title_label: Label
var room_label: Label
var hint_label: Label
var prompt_label: Label
var dialogue_panel: PanelContainer
var dialogue_label: Label
var back_button: Button
var touch_controls: WorldTouchControls
# Этап N1: наблюдатель/автономная экспедиция (observer по умолчанию; manual — debug/legacy).
var observer_hud: ExpeditionHud
var control_mode := CONTROL_MODE_OBSERVER
var director = null
var observer_paused := false
var observer_speed_multiplier := 1.0
var _observer_accum := 0.0
var _observer_dialogue_timer := 0.0
var _control_mode_explicit := false
var _observer_status_cache := ""
var _observer_room_id := ""

var service = null
var controller = null
var world_scene: Node = null
var last_error := ""
var applied_layout: Dictionary = {}
var applied_scale := 1.0
var applied_logical_factor := Vector2.ONE
var _world_id := ""
var _last_room_ref := ""
var _last_spawn_id := ""
var _last_blocked_exit := ""
var layout_override_physical_size := Vector2.ZERO
var _location_name := ""
var _last_prompt_text := ""
var _paused := false
# Этап 7a: актёры хаба по расписанию (payload {actors, phase, guild_time}).
var hub_actors_payload: Dictionary = {"actors": [], "phase": "", "guild_time": 0}
# Этап N2: автономный хаб — интерактивная сцена без ручного управления.
# `is_hub_scene` — открыта локация-хаб (camp_foothold); `hub_marker_buttons` —
# кликабельные маркеры точек хаба текущей комнаты (клик/тап по зданию/маркеру
# открывает панель точки); `_hub_shell_chrome` — поверх хаба показан UX-каркас
# (верхняя панель/нижняя навигация), поэтому собственные HUD-подписи мира скрыты.
var is_hub_scene := false
var hub_markers_layer: Control
var hub_marker_buttons: Dictionary = {}
var _hub_shell_chrome := false
# Этап N3b: панель итогов забега (звёзды/награды/«В хаб») поверх мира.
var run_report_panel: PanelContainer
var run_report_title: Label
# RichTextLabel с внутренней прокруткой: min-высота не зависит от длины текста,
# поэтому панель не раздувается и не перекрывает HUD/кнопки на compact-экранах.
var run_report_label: RichTextLabel
var run_report_button: Button

# Этап N1: панель исхода боя поверх карты мира (вместо боковой арены BattleArena).
var battle_result_panel: PanelContainer
var battle_result_title: Label
var battle_result_subtitle: Label
var battle_result_message: RichTextLabel
var battle_result_party_label: Label
var battle_result_enemies_label: Label
var battle_result_rewards_label: Label
var battle_result_button: Button

const ACTOR_TALK_RANGE := 36.0
const ACTOR_TALK_PRIORITY_MARGIN := 8.0

func _init() -> void:
	visible = false
	# Этап 52 (hotfix ввода Android): сам экран мира не перехватывает GUI-ввод —
	# касания/клики по свободной области мира доходят до `_unhandled_input`
	# (game.gd) → `handle_input_event` → WorldTouchControls (джойстик/действие).
	# Интерактивные элементы мира (кнопка «Назад») — обычные Button и получают
	# ввод сами; HUD-подписи/фон имеют MOUSE_FILTER_IGNORE.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	set_process(false)
	resized.connect(_on_resized)

func _build_ui() -> void:
	backdrop = ColorRect.new()
	backdrop.color = BACKDROP_COLOR
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	view_clip = Control.new()
	view_clip.clip_contents = true
	view_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(view_clip)

	viewport_rect = TextureRect.new()
	viewport_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	viewport_rect.stretch_mode = TextureRect.STRETCH_SCALE
	viewport_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	viewport_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view_clip.add_child(viewport_rect)

	world_viewport = SubViewport.new()
	world_viewport.name = "WorldViewport"
	world_viewport.size = Vector2i(PixelScale.WORLD_WIDTH, PixelScale.WORLD_HEIGHT)
	world_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	world_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	world_viewport.disable_3d = true
	world_viewport.transparent_bg = false
	world_viewport.handle_input_locally = false
	add_child(world_viewport)
	viewport_rect.texture = world_viewport.get_texture()

	# Этап N2: слой кликабельных маркеров точек хаба (клик/тап по зданию/маркеру).
	# Добавляется сразу после слоя мира: подписи/диалог/кнопка «Назад» рисуются
	# поверх маркеров и получают ввод первыми.
	hub_markers_layer = Control.new()
	hub_markers_layer.name = "HubMarkers"
	hub_markers_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hub_markers_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(hub_markers_layer)

	title_label = Label.new()
	title_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_HEADING)
	title_label.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	title_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.9))
	title_label.add_theme_constant_override("outline_size", 4)
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title_label)

	room_label = Label.new()
	room_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	room_label.add_theme_color_override("font_color", UiTheme.COLOR_TEXT)
	room_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.9))
	room_label.add_theme_constant_override("outline_size", 3)
	room_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(room_label)

	hint_label = Label.new()
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	hint_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	hint_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.9))
	hint_label.add_theme_constant_override("outline_size", 3)
	hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint_label)

	prompt_label = Label.new()
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_BODY)
	prompt_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.7))
	prompt_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.95))
	prompt_label.add_theme_constant_override("outline_size", 4)
	prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(prompt_label)

	dialogue_panel = PanelContainer.new()
	dialogue_panel.visible = false
	dialogue_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dialogue_panel)
	dialogue_label = Label.new()
	dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_label.clip_text = true
	dialogue_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dialogue_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dialogue_label.add_theme_color_override("font_color", UiTheme.COLOR_TEXT)
	dialogue_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_BODY)
	dialogue_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dialogue_panel.add_child(dialogue_label)

	back_button = Button.new()
	back_button.text = "Назад"
	back_button.focus_mode = Control.FOCUS_NONE
	back_button.custom_minimum_size = Vector2(96, UiTheme.MIN_TOUCH_TARGET)
	back_button.pressed.connect(func() -> void: close_requested.emit())
	add_child(back_button)

	touch_controls = WorldTouchControls.new()
	touch_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(touch_controls)
	touch_controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Этап N1: HUD наблюдателя (пауза/скорость/приоритет/отзыв); в manual скрыт.
	observer_hud = ExpeditionHud.new()
	add_child(observer_hud)
	observer_hud.pause_pressed.connect(func() -> void: toggle_observer_pause())
	observer_hud.speed_pressed.connect(func() -> void: cycle_observer_speed())
	observer_hud.priority_pressed.connect(func() -> void: cycle_priority())
	observer_hud.withdraw_pressed.connect(func() -> void: withdraw_expedition())
	_build_run_report_panel()
	_build_battle_result_panel()

## Этап N3b: панель «Итог забега» — заголовок, прокручиваемая сводка (звёзды,
## награды, последствия), кнопка «В хаб» (touch-friendly). Не блокирует
## наблюдение/шаги экспедиции (отдельно от dialogue_panel).
func _build_run_report_panel() -> void:
	run_report_panel = PanelContainer.new()
	run_report_panel.name = "RunReportPanel"
	run_report_panel.visible = false
	run_report_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(run_report_panel)
	var box := VBoxContainer.new()
	box.name = "RunReportBox"
	box.add_theme_constant_override("separation", 8)
	run_report_panel.add_child(box)
	run_report_title = Label.new()
	run_report_title.name = "RunReportTitle"
	run_report_title.text = "Итог забега"
	run_report_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	run_report_title.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_HEADING)
	run_report_title.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	run_report_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(run_report_title)
	run_report_label = RichTextLabel.new()
	run_report_label.name = "RunReportLabel"
	run_report_label.bbcode_enabled = false
	run_report_label.fit_content = false
	run_report_label.scroll_active = true
	run_report_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	run_report_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	run_report_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	run_report_label.add_theme_font_size_override("normal_font_size", UiTheme.FONT_SIZE_BODY)
	run_report_label.add_theme_color_override("default_color", UiTheme.COLOR_TEXT)
	box.add_child(run_report_label)
	run_report_button = Button.new()
	run_report_button.name = "RunReportBackButton"
	run_report_button.text = "В хаб"
	run_report_button.focus_mode = Control.FOCUS_NONE
	run_report_button.custom_minimum_size = Vector2(160.0, UiTheme.MIN_TOUCH_TARGET)
	run_report_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	run_report_button.pressed.connect(_on_run_report_button_pressed)
	box.add_child(run_report_button)

func _on_run_report_button_pressed() -> void:
	hide_run_report()
	run_report_closed.emit()

## Показать итог забега (сводка отчёта: {floor_name, summary_text, stars...}).
func show_run_report(report: Dictionary) -> void:
	if run_report_panel == null:
		return
	var floor_name := String(report.get("floor_name", "Этаж")).strip_edges()
	var mode_auto := String(report.get("mode", "")) == "auto"
	run_report_title.text = ("%s — быстрый отчёт" if mode_auto else "Итог забега: %s") % floor_name
	var summary := String(report.get("summary_text", "")).strip_edges()
	if summary.is_empty():
		summary = "Забег завершён."
	run_report_label.text = summary
	run_report_panel.visible = true
	_layout_run_report()

func hide_run_report() -> void:
	if run_report_panel != null:
		run_report_panel.visible = false

func is_run_report_visible() -> bool:
	return run_report_panel != null and run_report_panel.visible

# --- Этап N1: панель исхода боя поверх карты мира ------------------------------

func _build_battle_result_panel() -> void:
	battle_result_panel = PanelContainer.new()
	battle_result_panel.name = "BattleResultPanel"
	battle_result_panel.visible = false
	battle_result_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(battle_result_panel)
	var box := VBoxContainer.new()
	box.name = "BattleResultBox"
	box.add_theme_constant_override("separation", 10)
	battle_result_panel.add_child(box)
	battle_result_title = Label.new()
	battle_result_title.name = "BattleResultTitle"
	battle_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	battle_result_title.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_HEADING)
	battle_result_title.add_theme_color_override("font_color", UiTheme.COLOR_GOLD)
	battle_result_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(battle_result_title)
	battle_result_subtitle = Label.new()
	battle_result_subtitle.name = "BattleResultSubtitle"
	battle_result_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	battle_result_subtitle.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_BODY)
	battle_result_subtitle.add_theme_color_override("font_color", UiTheme.COLOR_TEXT)
	battle_result_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(battle_result_subtitle)
	battle_result_message = RichTextLabel.new()
	battle_result_message.name = "BattleResultMessage"
	battle_result_message.bbcode_enabled = true
	battle_result_message.fit_content = false
	battle_result_message.scroll_active = true
	battle_result_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	battle_result_message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	battle_result_message.add_theme_font_size_override("normal_font_size", UiTheme.FONT_SIZE_BODY)
	battle_result_message.add_theme_color_override("default_color", UiTheme.COLOR_TEXT)
	box.add_child(battle_result_message)
	battle_result_party_label = Label.new()
	battle_result_party_label.name = "BattleResultPartyLabel"
	battle_result_party_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	battle_result_party_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	battle_result_party_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	battle_result_party_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(battle_result_party_label)
	battle_result_enemies_label = Label.new()
	battle_result_enemies_label.name = "BattleResultEnemiesLabel"
	battle_result_enemies_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	battle_result_enemies_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	battle_result_enemies_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	battle_result_enemies_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(battle_result_enemies_label)
	battle_result_rewards_label = Label.new()
	battle_result_rewards_label.name = "BattleResultRewardsLabel"
	battle_result_rewards_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	battle_result_rewards_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	battle_result_rewards_label.add_theme_color_override("font_color", UiTheme.COLOR_TEXT)
	battle_result_rewards_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(battle_result_rewards_label)
	battle_result_button = Button.new()
	battle_result_button.name = "BattleResultContinueButton"
	battle_result_button.text = "Продолжить"
	battle_result_button.focus_mode = Control.FOCUS_NONE
	battle_result_button.custom_minimum_size = Vector2(160.0, UiTheme.MIN_TOUCH_TARGET)
	battle_result_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	battle_result_button.pressed.connect(_on_battle_result_button_pressed)
	box.add_child(battle_result_button)

func _on_battle_result_button_pressed() -> void:
	hide_battle_result()
	battle_result_closed.emit()

## Показать панель исхода боя поверх карты мира (вместо боковой арены BattleArena).
func show_battle_result(data: Dictionary) -> void:
	if battle_result_panel == null:
		return
	var victory := bool(data.get("victory", false))
	battle_result_title.text = "Победа" if victory else "Поражение"
	battle_result_title.add_theme_color_override("font_color", UiTheme.COLOR_GOLD if victory else Color(0.9, 0.4, 0.4, 1.0))
	var subtitle := String(data.get("subtitle", "")).strip_edges()
	battle_result_subtitle.text = subtitle
	battle_result_subtitle.visible = not subtitle.is_empty()
	var message := String(data.get("message", "Бой завершён.")).strip_edges()
	battle_result_message.text = message
	# Состав сторон.
	var party: Array = data.get("party", []) if typeof(data.get("party", [])) == TYPE_ARRAY else []
	var enemies: Array = data.get("enemies", []) if typeof(data.get("enemies", [])) == TYPE_ARRAY else []
	var party_lines: Array[String] = []
	for p in party:
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var alive := bool(p.get("alive", false))
		var hp_after := int(p.get("hp_after", 0))
		var max_hp := maxi(1, int(p.get("max_hp", 1)))
		var name := String(p.get("name", "Герой"))
		party_lines.append("%s — %s %d/%d" % [name, alive if alive else "погиб", hp_after, max_hp])
	var enemy_lines: Array[String] = []
	for e in enemies:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var defeated := bool(e.get("defeated", false))
		var hp_after := maxi(0, int(e.get("hp_after", 0)))
		var max_hp := maxi(1, int(e.get("max_hp", maxi(1, hp_after))))
		var name := String(e.get("name", "Противник"))
		enemy_lines.append("%s — %s %d/%d" % [name, defeated if defeated else "жив", hp_after, max_hp])
	battle_result_party_label.text = ("Ваши герои:\n" + "\n".join(party_lines)) if not party_lines.is_empty() else "Ваши герои: —"
	battle_result_enemies_label.text = ("Противники:\n" + "\n".join(enemy_lines)) if not enemy_lines.is_empty() else "Противники: —"
	# Награды.
	var reward_lines: Array[String] = []
	var xp_reward := int(data.get("xp_reward", 0))
	var xp_applied := int(data.get("xp_applied", 0))
	var gold_reward := int(data.get("gold_reward", 0))
	var rounds := int(data.get("rounds", 0))
	if xp_applied > 0:
		reward_lines.append("Опыт отряда: +%d" % xp_applied)
	if gold_reward > 0:
		reward_lines.append("Золото: +%d" % gold_reward)
	if rounds > 0:
		reward_lines.append("Раундов: %d" % rounds)
	battle_result_rewards_label.text = ("Награды:\n" + "\n".join(reward_lines)) if not reward_lines.is_empty() else "Награды: —"
	battle_result_panel.visible = true
	_layout_battle_result()

func hide_battle_result() -> void:
	if battle_result_panel != null:
		battle_result_panel.visible = false

func is_battle_result_visible() -> bool:
	return battle_result_panel != null and battle_result_panel.visible

func _layout_battle_result() -> void:
	if battle_result_panel == null:
		return
	var screen_size := size
	if screen_size.x <= 1.0 or screen_size.y <= 1.0:
		screen_size = Vector2(float(PixelScale.WORLD_WIDTH), float(PixelScale.WORLD_HEIGHT))
	var top_reserve := 60.0
	var bottom_reserve := 104.0
	var avail_top := top_reserve
	var avail_height := maxf(140.0, screen_size.y - top_reserve - bottom_reserve - 8.0)
	var panel_width := clampf(screen_size.x - 32.0, 260.0, 640.0)
	var panel_height := minf(420.0, avail_height)
	battle_result_message.custom_minimum_size = Vector2(maxf(120.0, panel_width - 28.0), maxf(60.0, panel_height - 180.0))
	battle_result_panel.position = Vector2((screen_size.x - panel_width) * 0.5, avail_top + maxf(0.0, (avail_height - panel_height) * 0.5))
	battle_result_panel.size = Vector2(panel_width, panel_height)

func _layout_run_report() -> void:
	if run_report_panel == null:
		return
	var screen_size := size
	if screen_size.x <= 1.0 or screen_size.y <= 1.0:
		screen_size = Vector2(float(PixelScale.WORLD_WIDTH), float(PixelScale.WORLD_HEIGHT))
	# Резерв под верхнюю кнопку «Назад»/заголовок и нижний HUD наблюдателя:
	# панель итогов не должна перекрывать управление (особенно compact/touch).
	var top_reserve := 60.0
	var bottom_reserve := 16.0
	if not is_hub_scene:
		# Нижняя полоса управления миром (HUD наблюдателя / кнопки) — резервируем
		# всегда, независимо от режима/паузы, чтобы панель не перекрывала её.
		bottom_reserve = 104.0 if screen_size.x >= 600.0 else 156.0
	var avail_top := top_reserve
	var avail_height := maxf(110.0, screen_size.y - top_reserve - bottom_reserve - 8.0)
	var panel_width := clampf(screen_size.x - 32.0, 240.0, 620.0)
	var panel_height := minf(440.0, avail_height)
	# Ширина текста задаётся явно (autowrap); высота тела — фиксированная область
	# прокрутки, не зависящая от длины сводки.
	if run_report_label != null:
		run_report_label.custom_minimum_size = Vector2(maxf(120.0, panel_width - 28.0), maxf(48.0, panel_height - 132.0))
	if run_report_title != null:
		run_report_title.custom_minimum_size = Vector2(maxf(120.0, panel_width - 28.0), 0.0)
	run_report_panel.position = Vector2((screen_size.x - panel_width) * 0.5, avail_top + maxf(0.0, (avail_height - panel_height) * 0.5))
	run_report_panel.size = Vector2(panel_width, panel_height)

func _on_resized() -> void:
	_layout()

func _ready() -> void:
	var viewport := get_viewport()
	if viewport is Window:
		var window := viewport as Window
		if not window.size_changed.is_connected(_layout):
			window.size_changed.connect(_layout)

func _exit_tree() -> void:
	var viewport := get_viewport()
	if viewport is Window:
		var window := viewport as Window
		if window.size_changed.is_connected(_layout):
			window.size_changed.disconnect(_layout)

## Задаёт адаптер ввода/ресурсы до открытия мира (например, при сборке UI).
func setup(context: Dictionary) -> void:
	input_adapter = context.get("input_adapter", input_adapter)
	assets = context.get("assets", assets)
	world_host = context.get("world_host", world_host)
	if event_bus == null:
		event_bus = context.get("event_bus", null)
	touch_controls.setup(input_adapter)
	touch_controls.set_touch_enabled(platform_uses_touch())

## Платформенное определение touch-управления (Android/iOS/сенсорный экран).
func platform_uses_touch() -> bool:
	var platform := OS.get_name()
	if platform == "Android" or platform == "iOS":
		return true
	return DisplayServer.is_touchscreen_available()

func enable_touch_controls(enabled: bool) -> void:
	touch_controls.set_touch_enabled(enabled)
	_sync_touch_controls_visibility()
	_update_hud()

## Этап N2: хаб-сцена (camp_foothold) — автономная интерактивная сцена без
## ручного управления: джойстик/кнопка действия скрыты, ИИ-экспедиция по хабу
## не бегает (герои/обыватели живут по расписанию), а точки открываются
## кликом/тапом по маркеру или через меню.
func hub_scene() -> bool:
	return is_hub_scene

## Этап N2: UX-каркас (верхняя панель/нижняя навигация) показан поверх хаба —
## собственные верхние подписи мира и кнопка «Назад» скрываются, подсказка
## нового управления выводится каркасом.
func set_hub_shell_chrome(visible_flag: bool) -> void:
	_hub_shell_chrome = visible_flag
	if title_label != null:
		title_label.visible = not visible_flag
	if room_label != null:
		room_label.visible = not visible_flag
	if prompt_label != null:
		prompt_label.visible = not visible_flag
	if back_button != null:
		back_button.visible = not visible_flag
	_update_hud()
	_layout_hub_markers()

## Видимость/активность виртуальных touch-контролов: скрыты на паузе мира
## (панель точки хаба/бой/результат), чтобы не перекрывать панель и не
## принимать ввод, пока мир приостановлен (этап 52).
func _sync_touch_controls_visibility() -> void:
	if touch_controls == null:
		return
	var manual_mode := control_mode == CONTROL_MODE_MANUAL
	touch_controls.visible = touch_controls.is_touch_enabled() and not _paused and manual_mode
	if _paused or not manual_mode:
		touch_controls.reset_state()
	_sync_observer_hud()

## Видимость/раскладка HUD наблюдателя: только в observer-режиме и не на паузе
## (бой/панель/диалог скрывают HUD, после закрытия — снова виден).
func _sync_observer_hud() -> void:
	if observer_hud == null:
		return
	var dialogue_open := dialogue_panel != null and dialogue_panel.visible
	# Этап N2: в хабе HUD экспедиции не показывается — хаб не экспедиция;
	# управление точками идёт маркерами/меню.
	var show := is_open() and control_mode == CONTROL_MODE_OBSERVER and not _paused and not dialogue_open and not is_hub_scene
	observer_hud.visible = show
	if show:
		observer_hud.layout(size)
		_update_observer_hud(true)

func touch_enabled() -> bool:
	return touch_controls.is_touch_enabled()

func is_open() -> bool:
	return service != null and world_scene != null

## Пауза мира на время боя из мира (этап 4): экран/сцена не освобождаются
## (позиция, комната и состояние исследования сохраняются), ввод и обновление
## контроллера останавливаются; после боя мир возобновляется на том же месте.
func set_world_paused(value: bool) -> void:
	_paused = value
	touch_controls.reset_state()
	# Пока мир на паузе (панель точки/бой), кнопка «Назад» и touch-контролы
	# недоступны: панель не перекрывается и ввод не «проваливается» в мир.
	if back_button != null:
		back_button.disabled = value
	_sync_touch_controls_visibility()
	if input_adapter != null:
		input_adapter.set_world_active(not value and is_open())
		if value:
			input_adapter.reset_world_state()
	# Этап 7a: на паузе мира (панель точки/бой) актёры и пузыри не анимируются.
	if world_scene != null and is_instance_valid(world_scene) and world_scene.has_method("set_actor_animation_enabled"):
		world_scene.set_actor_animation_enabled(not value)
	_update_hub_markers_visibility()

func is_paused() -> bool:
	return _paused

## Возврат в мир после боя из мира (этап 4): снимает паузу, синхронизирует сцену
## с доменом (позиция/комната; при поражении домен откатил к входу комнаты) и
## показывает уведомление об итоге в панели мира.
func resume_after_battle(notice_text: String) -> void:
	if service == null or world_scene == null:
		return
	set_world_paused(false)
	var room: Dictionary = service.current_room_model()
	world_scene.apply_room(room, service.position())
	room_label.text = String(room.get("title", ""))
	_hide_dialogue()
	_refresh_prompt()
	if director != null:
		director.notify_world_changed("battle_resumed")
		_observer_accum = 0.0
		_update_observer_hud(true)
	append_notice(notice_text)

## Этап N1: итог боя из мира для ИИ экспедиции (поражение -> встреча не
## повторяется автоматически; победа -> пересчёт целей).
func notify_battle_outcome(result: Dictionary) -> void:
	if director == null:
		return
	var encounter_id := String(result.get("encounter_id", "")).strip_edges()
	var victory := bool(result.get("victory", false))
	director.notify_battle_outcome(encounter_id, victory)
	_update_observer_hud(true)

func current_world_id() -> String:
	return _world_id

func open_world(context: Dictionary) -> bool:
	last_error = ""
	_paused = false
	_observer_accum = 0.0
	_observer_dialogue_timer = 0.0
	observer_paused = false
	observer_speed_multiplier = 1.0
	# Этап N1: режим мира — observer (по умолчанию) или manual (debug/legacy).
	if not _control_mode_explicit:
		var requested_mode := String(context.get("control_mode", CONTROL_MODE_OBSERVER)).strip_edges()
		control_mode = CONTROL_MODE_MANUAL if requested_mode == CONTROL_MODE_MANUAL else CONTROL_MODE_OBSERVER
	var model: Dictionary = context.get("model", {}) if typeof(context.get("model", {})) == TYPE_DICTIONARY else {}
	if model.is_empty():
		last_error = "world_model_unavailable"
		return false
	var scene_path := String(model.get("scene_path", ""))
	if scene_path.is_empty():
		last_error = "world_scene_missing"
		return false
	var packed: Variant = load(scene_path)
	if packed == null or not (packed is PackedScene):
		last_error = "world_scene_missing"
		return false
	setup(context)
	if event_bus == null:
		event_bus = context.get("event_bus", null)
	var new_service = context.get("service", null)
	if new_service == null or not (new_service is ExplorationService) or new_service.current_room_model().is_empty():
		new_service = ExplorationService.new()
		if not new_service.configure(model):
			last_error = "world_model_invalid"
			return false
	var new_scene: Node = (packed as PackedScene).instantiate()
	if not (new_scene is Node2D) or not new_scene.has_method("configure") or not new_scene.has_method("apply_room"):
		new_scene.free()
		last_error = "world_scene_invalid"
		return false
	# Этап 7a: payload актёров всегда соответствует открываемому миру (для не-хаб
	# локаций/без актёров — пустой, чтобы не тянуть актёров прошлой локации).
	hub_actors_payload = _normalize_actor_payload(context.get("hub_actors", {}))
	new_scene.configure({
		"model": model,
		"assets": assets,
		"hero_view": context.get("hero_view", {}),
		"hero_id": String(context.get("hero_id", "")),
		"hero_name": String(context.get("hero_name", "")),
		"hub_actors": hub_actors_payload,
	})
	# Валидация и подготовка нового мира завершены — только теперь закрываем старый.
	if is_open():
		close_world()
	service = new_service
	world_scene = new_scene
	_world_id = String(model.get("floor_id", "world"))
	_location_name = String(model.get("name", _world_id))
	is_hub_scene = _world_id == "camp_foothold" or String(model.get("kind", "")) == "location" or String(model.get("type", "")) == "camp"
	title_label.text = _location_name
	if world_host != null:
		world_host.attach_host(world_viewport)
		world_host.show_world(_world_id, new_scene)
	else:
		world_viewport.add_child(new_scene)
	controller = PlayerController.new()
	controller.setup(service, world_scene.player_body() if world_scene.has_method("player_body") else null, input_adapter, world_scene)
	controller.room_changed.connect(_on_room_changed)
	controller.interaction_completed.connect(_on_interaction)
	if input_adapter != null:
		input_adapter.reset_world_state()
		input_adapter.set_world_active(true)
	touch_controls.reset_state()
	_setup_director(context)
	if back_button != null:
		back_button.disabled = false
	_sync_touch_controls_visibility()
	var entry_room_id := ""
	var entry_spawn_id := ""
	if typeof(model.get("entry", null)) == TYPE_DICTIONARY:
		entry_room_id = String((model.get("entry") as Dictionary).get("room_id", ""))
		entry_spawn_id = String((model.get("entry") as Dictionary).get("spawn_id", ""))
	var actual_spawn_id := ""
	if entry_room_id == service.current_room_id() and not entry_spawn_id.is_empty():
		var entry_spawns: Dictionary = (service.current_room_model().get("spawns", {}) as Dictionary)
		if entry_spawns.has(entry_spawn_id) and (entry_spawns[entry_spawn_id] as Vector2) == service.position():
			actual_spawn_id = entry_spawn_id
	_last_spawn_id = actual_spawn_id
	_last_blocked_exit = ""
	world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	visible = true
	set_process(true)
	_enter_current_room(true)
	_observer_room_id = service.current_room_id()
	_update_hud()
	_layout()
	_update_observer_hud(true)
	_publish("world_opened", {"world_id": _world_id})
	world_opened.emit(_world_id)
	return true

func close_world() -> void:
	if not is_open() and not visible:
		return
	var closing_id := _world_id
	_paused = false
	touch_controls.reset_state()
	if back_button != null:
		back_button.disabled = false
	_sync_touch_controls_visibility()
	if input_adapter != null:
		input_adapter.set_world_active(false)
	if world_host != null:
		world_host.hide_world()
		world_host.detach_host()
	if world_scene != null and is_instance_valid(world_scene):
		if world_scene.get_parent() != null:
			world_scene.get_parent().remove_child(world_scene)
		world_scene.queue_free()
	world_scene = null
	controller = null
	service = null
	director = null
	world_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	dialogue_panel.visible = false
	dialogue_label.text = ""
	prompt_label.text = ""
	_last_prompt_text = ""
	visible = false
	set_process(false)
	_last_room_ref = ""
	_last_spawn_id = ""
	_last_blocked_exit = ""
	_control_mode_explicit = false
	is_hub_scene = false
	_clear_hub_markers()
	observer_paused = false
	observer_speed_multiplier = 1.0
	_observer_accum = 0.0
	_observer_dialogue_timer = 0.0
	_observer_status_cache = ""
	_observer_room_id = ""
	if observer_hud != null:
		observer_hud.visible = false
	if run_report_panel != null:
		run_report_panel.visible = false
	if not closing_id.is_empty():
		_publish("world_closed", {"world_id": closing_id})
		world_closed.emit(closing_id)
	_world_id = ""

func _process(delta: float) -> void:
	if _paused or service == null or controller == null:
		return
	if not is_observer_mode():
		var result: Dictionary = controller.update(delta)
		handle_move_result(result)
		_refresh_prompt()
		return
	_process_observer(delta)

# --- Этап N1: наблюдатель/автономная экспедиция ------------------------------------

func is_observer_mode() -> bool:
	return control_mode == CONTROL_MODE_OBSERVER

## Переключение режима управления миром. manual — только debug/legacy (старые
## тесты/отладка); в обычной игре ручного управления нет.
func set_control_mode(mode: String) -> bool:
	if mode != CONTROL_MODE_OBSERVER and mode != CONTROL_MODE_MANUAL:
		return false
	control_mode = mode
	_control_mode_explicit = true
	touch_controls.reset_state()
	if input_adapter != null:
		input_adapter.reset_world_state()
	_observer_accum = 0.0
	_sync_touch_controls_visibility()
	_update_hud()
	_layout()
	return true

func enable_manual_control(enabled: bool) -> void:
	set_control_mode(CONTROL_MODE_MANUAL if enabled else CONTROL_MODE_OBSERVER)

func _setup_director(context: Dictionary) -> void:
	director = ExpeditionDirector.new()
	var options := {
		"priority": "explore_all",
		"hero_id": String(context.get("hero_id", "")),
		"hero_name": String(context.get("hero_name", "Герой")),
		"life": context.get("hero_life", {}),
	}
	var raw_expedition: Variant = context.get("expedition", {})
	if typeof(raw_expedition) == TYPE_DICTIONARY:
		for raw_key in (raw_expedition as Dictionary).keys():
			var key := String(raw_key)
			if key == "personality":
				options["personality"] = (raw_expedition as Dictionary)[raw_key]
			elif key == "priority":
				options["priority"] = String((raw_expedition as Dictionary)[raw_key])
			elif key == "goal_room_id":
				options["goal_room_id"] = String((raw_expedition as Dictionary)[raw_key])
			elif key == "retreat_floor_ref":
				options["retreat_floor_ref"] = String((raw_expedition as Dictionary)[raw_key])
			elif key == "max_ticks":
				options["max_ticks"] = int((raw_expedition as Dictionary)[raw_key])
	director.configure(service, options)
	observer_paused = false
	observer_speed_multiplier = 1.0
	_observer_accum = 0.0
	_observer_dialogue_timer = 0.0
	_observer_status_cache = ""
	_observer_room_id = service.current_room_id() if service != null else ""

func observer_speed() -> float:
	return observer_speed_multiplier

func is_observer_paused() -> bool:
	return observer_paused

func current_priority() -> String:
	return String(director.priority) if director != null else "explore_all"

func observer_status_text() -> String:
	if director != null:
		return director.decision_summary()
	return observer_hud.status_text() if observer_hud != null else ""

func toggle_observer_pause() -> bool:
	if not is_observer_mode():
		return false
	observer_paused = not observer_paused
	_sync_observer_hud()
	return observer_paused

func set_observer_speed(speed: float) -> bool:
	if not OBSERVER_SPEEDS.has(speed):
		return false
	observer_speed_multiplier = speed
	_update_observer_hud(true)
	return true

func cycle_observer_speed() -> float:
	var index := OBSERVER_SPEEDS.find(observer_speed_multiplier)
	observer_speed_multiplier = float(OBSERVER_SPEEDS[(index + 1) % OBSERVER_SPEEDS.size()]) if index >= 0 else 1.0
	_update_observer_hud(true)
	_publish("expedition_speed_changed", {"speed": observer_speed_multiplier})
	return observer_speed_multiplier

func set_priority(priority_value: String) -> bool:
	if director == null:
		return false
	var changed: bool = bool(director.set_priority(priority_value))
	if changed:
		_drain_director_events()
		_observer_accum = 0.0
		_update_observer_hud(true)
	return changed

func cycle_priority() -> String:
	if director == null:
		return "explore_all"
	var value: String = director.cycle_priority()
	_drain_director_events()
	_observer_accum = 0.0
	_update_observer_hud(true)
	return value

## Отзыв отряда командиром: экспедиция завершается, контроллер возвращает отряд
## в хаб (сигнал withdraw_requested -> game.gd), сохранение не теряется.
func withdraw_expedition() -> bool:
	if not is_open() or director == null:
		return false
	if director.current_status() == "withdrawn":
		return true
	director.mark_withdrawn("commander_recall")
	_drain_director_events()
	_sync_observer_hud()
	_publish("expedition_withdrawn", {"world_id": _world_id, "reason": "commander_recall"})
	withdraw_requested.emit()
	return true

## Возврат экспедиции в активный режим, если приложение отклонило отзыв
## (гейт обучения: отзываться до осмотра цели нельзя). Используется game.gd
## после отказа; наблюдатель продолжает прохождение с текущей позиции.
func resume_expedition_after_refused_withdraw() -> bool:
	if not is_open() or director == null:
		return false
	if not director.resume_after_refused_withdraw():
		return false
	_drain_director_events()
	_sync_observer_hud()
	return true

## Диалог/панель останавливают экспедицию; после закрытия — продолжение.
func dialogue_active() -> bool:
	return dialogue_panel != null and dialogue_panel.visible

func close_dialogue() -> void:
	if dialogue_panel == null or not dialogue_panel.visible:
		return
	_hide_dialogue()
	_observer_dialogue_timer = 0.0
	if director != null and is_observer_mode():
		director.notify_world_changed("dialogue_closed")

func _process_observer(delta: float) -> void:
	if director == null:
		return
	if dialogue_panel != null and dialogue_panel.visible:
		_observer_dialogue_timer -= delta
		if _observer_dialogue_timer <= 0.0:
			close_dialogue()
		return
	# Этап N2: автономный хаб — жизнь гильдии по расписанию (актёры/пузыри
	# анимируются самой сценой мира), ИИ-экспедиция не запускается: ведущий
	# остаётся в лагере, точки открываются маркерами/меню.
	if is_hub_scene:
		return
	if observer_paused or director.current_status() != "active":
		return
	_observer_accum += delta * observer_speed_multiplier
	var steps := 0
	while _observer_accum >= OBSERVER_FIXED_DT and steps < OBSERVER_MAX_STEPS_PER_FRAME:
		if _paused or observer_paused or dialogue_panel.visible or director == null or director.current_status() != "active":
			break
		_observer_accum -= OBSERVER_FIXED_DT
		steps += 1
		_observer_step()
		if not is_open():
			return
	if _observer_accum > OBSERVER_FIXED_DT * 4.0:
		# Не копим долг симуляции после длинных кадров/пауз.
		_observer_accum = OBSERVER_FIXED_DT * 4.0

func _observer_step() -> void:
	if director == null or service == null:
		return
	var service_before = service
	var result: Dictionary = director.tick()
	# tick() возвращает очередь событий в result.events (очередь директора уже
	# опустошена); события смены приоритета/отказов приходят через drain_events().
	_publish_director_events(result.get("events", []) as Array)
	_drain_director_events()
	var step_result: Variant = result.get("step_result", {})
	if typeof(step_result) == TYPE_DICTIONARY and not (step_result as Dictionary).is_empty():
		handle_move_result(step_result as Dictionary)
		if not is_open() or service != service_before:
			return
		_observer_after_step(step_result as Dictionary)
	var interaction_raw: Variant = result.get("interaction", {})
	if typeof(interaction_raw) == TYPE_DICTIONARY and not (interaction_raw as Dictionary).is_empty():
		_on_interaction(interaction_raw as Dictionary)
	if not is_open() or service != service_before:
		return
	var room_id_now := String(service.current_room_id())
	if room_id_now != _observer_room_id:
		_observer_room_id = room_id_now
	_update_observer_hud(false)

func _observer_after_step(step_result: Dictionary) -> void:
	if service == null or world_scene == null:
		return
	var transition: Variant = step_result.get("transition", {})
	var new_room_ref := String(service.current_room_ref())
	if typeof(transition) == TYPE_DICTIONARY and bool((transition as Dictionary).get("ok", false)) and not bool((transition as Dictionary).get("requires_load", false)):
		if new_room_ref != _last_room_ref:
			_on_room_changed(service.current_room_model(), String((transition as Dictionary).get("spawn_id", "")))
			_observer_room_id = service.current_room_id()
	else:
		world_scene.set_player_state(service.position(), bool(step_result.get("moved", false)), service.facing())
	# Камера следует за лидером (WorldScene.set_player_state синхронизирует Camera2D).

func _publish_director_events(events: Array) -> void:
	for raw_event in events:
		if typeof(raw_event) != TYPE_DICTIONARY:
			continue
		var event: Dictionary = raw_event
		var event_name := String(event.get("event", ""))
		var payload: Variant = event.get("payload", {})
		if event_name.is_empty() or typeof(payload) != TYPE_DICTIONARY:
			continue
		_publish(event_name, payload as Dictionary)

func _drain_director_events() -> void:
	if director == null:
		return
	for raw_event in director.drain_events():
		if typeof(raw_event) != TYPE_DICTIONARY:
			continue
		var event: Dictionary = raw_event
		var event_name := String(event.get("event", ""))
		var payload: Variant = event.get("payload", {})
		if event_name.is_empty() or typeof(payload) != TYPE_DICTIONARY:
			continue
		_publish(event_name, payload as Dictionary)

func _update_observer_hud(force: bool = false) -> void:
	if observer_hud == null or director == null:
		return
	var summary: String = String(director.decision_summary())
	if not force and summary == _observer_status_cache:
		return
	_observer_status_cache = summary
	observer_hud.set_status(summary)
	observer_hud.set_speed(observer_speed_multiplier)
	observer_hud.set_priority_title(director.priority_title())
	observer_hud.set_paused(observer_paused)
	observer_hud.set_withdraw_enabled(_world_id != "camp_foothold" and director.current_status() != "withdrawn")

func _handle_observer_key(event: InputEvent) -> bool:
	var key_event: InputEventKey = event as InputEventKey
	if key_event.ctrl_pressed or key_event.alt_pressed or key_event.meta_pressed:
		return false
	# Этап N2: в автономном хабе хоткеи экспедиции (Space/P/F/G/R) не действуют —
	# только Esc/Backspace (назад) через общий world-адаптер.
	if is_hub_scene:
		return input_adapter != null and input_adapter.handle_world_key_event(event)
	var keycode := key_event.physical_keycode
	if keycode == KEY_NONE:
		keycode = key_event.keycode
	if key_event.pressed and not key_event.echo:
		match keycode:
			KEY_SPACE, KEY_P:
				toggle_observer_pause()
				return true
			KEY_F:
				cycle_observer_speed()
				return true
			KEY_G:
				cycle_priority()
				return true
			KEY_R:
				withdraw_expedition()
				return true
	if input_adapter != null:
		return input_adapter.handle_world_key_event(event)
	return false

## Обработка результата шага домена: переход на другую локацию (requires_load),
## триггеры (встречи/ловушки/сюжет) и заблокированный проход (blocked_message).
func handle_move_result(result: Dictionary) -> void:
	if result.is_empty() or service == null:
		return
	var transition: Variant = result.get("transition", {})
	if typeof(transition) == TYPE_DICTIONARY and bool((transition as Dictionary).get("ok", false)) and bool((transition as Dictionary).get("requires_load", false)):
		var to_ref := String((transition as Dictionary).get("to_ref", ""))
		var spawn_id := String((transition as Dictionary).get("spawn_id", ""))
		if not to_ref.is_empty():
			travel_requested.emit(to_ref, spawn_id)
			return
	var blocked := String(result.get("blocked_exit", ""))
	if blocked.is_empty():
		_last_blocked_exit = ""
	else:
		if blocked != _last_blocked_exit:
			_last_blocked_exit = blocked
			var message := "Проход закрыт."
			var room: Dictionary = service.current_room_model()
			for raw_exit in (room.get("exits", []) as Array):
				if typeof(raw_exit) != TYPE_DICTIONARY:
					continue
				var exit: Dictionary = raw_exit
				if String(exit.get("id", "")) != blocked:
					continue
				var blocked_message := String(exit.get("blocked_message", "")).strip_edges()
				if not blocked_message.is_empty():
					message = blocked_message
				break
			# Триггеры (ловушка/сюжет) и блокировка выхода могут сработать в одном шаге:
			# не перетираем сообщение триггера, а дополняем его.
			var had_trigger := _result_has_step_trigger(result)
			handle_step_triggers(result)
			if had_trigger:
				append_notice(message)
			else:
				show_dialogue(message)
			return
	handle_step_triggers(result)

func _result_has_step_trigger(result: Dictionary) -> bool:
	for key in ["trap_triggered", "story_triggered", "encounter_requested"]:
		var value: Variant = result.get(key, {})
		if typeof(value) == TYPE_DICTIONARY and not (value as Dictionary).is_empty():
			return true
	return false

## Триггеры шага: встреча (encounter_requested), ловушка (trap_triggered), сюжет (story_triggered).
func handle_step_triggers(result: Dictionary) -> void:
	var trap: Variant = result.get("trap_triggered", {})
	if typeof(trap) == TYPE_DICTIONARY and not (trap as Dictionary).is_empty():
		var trap_payload: Dictionary = (trap as Dictionary).duplicate(true)
		var trap_message := String(trap_payload.get("message", "")).strip_edges()
		if trap_message.is_empty():
			trap_message = "Ловушка сработала! (урон и последствия — этап 4/6)"
		_publish("world_trap_triggered", trap_payload)
		show_dialogue(trap_message)
	var story: Variant = result.get("story_triggered", {})
	if typeof(story) == TYPE_DICTIONARY and not (story as Dictionary).is_empty():
		var story_payload: Dictionary = (story as Dictionary).duplicate(true)
		_publish("world_story_event", story_payload)
		var story_message := String(story_payload.get("message", "")).strip_edges()
		if not story_message.is_empty():
			show_dialogue(story_message)
	var encounter: Variant = result.get("encounter_requested", {})
	if typeof(encounter) == TYPE_DICTIONARY and not (encounter as Dictionary).is_empty():
		_emit_encounter_requested(encounter as Dictionary)

## Заглушка встречи (этап 4 подключит бой): сообщение в панели + событие encounter_requested.
func _emit_encounter_requested(payload: Dictionary) -> void:
	var encounter_payload: Dictionary = payload.duplicate(true)
	var encounter_id := String(encounter_payload.get("encounter_id", ""))
	var encounter_model: Dictionary = service.encounter_model(encounter_id) if service != null else {}
	var title := String(encounter_model.get("title", "Встреча"))
	encounter_payload["title"] = title
	encounter_payload["wave_count"] = (encounter_model.get("waves", []) as Array).size() if typeof(encounter_model.get("waves", [])) == TYPE_ARRAY else 0
	encounter_payload["level"] = int(encounter_model.get("level", 0))
	_publish("encounter_requested", encounter_payload)
	encounter_requested.emit(encounter_payload)

## Дополняет текущую панель текста строкой уведомления (награды/сохранение и т.п.).
func append_notice(text: String) -> void:
	var line := text.strip_edges()
	if line.is_empty():
		return
	var current := dialogue_text()
	if current.strip_edges().is_empty():
		show_dialogue(line)
	else:
		show_dialogue(current + "\n" + line)

## Применяет флаги к домену текущего мира (награды/завершение встречи).
func apply_flags(flags: Array) -> void:
	if service == null:
		return
	for raw_flag in flags:
		service.set_flag(String(raw_flag))
	if director != null:
		director.notify_world_changed("flags_applied")
		_update_observer_hud(false)

func current_service():
	return service

## Переопределение физического размера окна для раскладки (тесты/превью).
func set_layout_override(physical_size: Vector2) -> void:
	layout_override_physical_size = physical_size
	_layout()

## Запрос действия (команда CMD_WORLD_ACTION / кнопка действия touch / тест).
## Этап 7a: если рядом актёр (герой/обыватель) и он ближе объекта взаимодействия
## (или объектов в радиусе нет) — реплика актёра в панели мира.
func request_action() -> Dictionary:
	if _paused or service == null or controller == null:
		return {}
	if is_observer_mode():
		# В observer-режиме ручного действия нет: героями управляет ИИ.
		return {}
	var actor := _actor_talk_candidate()
	if not actor.is_empty():
		if world_scene != null and world_scene.has_method("show_actor_bubble"):
			world_scene.show_actor_bubble(String(actor.get("key", "")))
		var speech: String = String(world_scene.actor_talk_text(String(actor.get("key", "")))) if world_scene != null and world_scene.has_method("actor_talk_text") else ""
		if not speech.is_empty():
			show_dialogue(speech)
		if event_bus != null and event_bus.has_method("publish"):
			event_bus.publish("world_actor_talked", {
				"actor_key": String(actor.get("key", "")),
				"actor_id": String(actor.get("id", "")),
				"kind": String(actor.get("kind", "")),
				"name": String(actor.get("name", "")),
			})
		return {"ok": true, "kind": "actor_talk", "actor": actor}
	var result: Dictionary = controller.request_action()
	return result

## Этап 7a: актёр (герой/обыватель) для разговора по кнопке действия: ближайший
## в радиусе, если объектов взаимодействия рядом нет или актёр заметно ближе.
func _actor_talk_candidate() -> Dictionary:
	if world_scene == null or not world_scene.has_method("nearest_actor") or service == null:
		return {}
	var position_now: Vector2 = service.position()
	var actor: Dictionary = world_scene.nearest_actor(position_now, ACTOR_TALK_RANGE)
	if actor.is_empty():
		return {}
	var target: Dictionary = service.interactable_in_range()
	if target.is_empty():
		return actor
	var object_distance := float(target.get("distance", INF))
	if float(actor.get("distance", INF)) + ACTOR_TALK_PRIORITY_MARGIN < object_distance:
		return actor
	return {}

## Этап 7a: обновляет актёров хаба (расписание из сессии) без переоткрытия мира.
func set_hub_actors(payload: Dictionary) -> bool:
	hub_actors_payload = _normalize_actor_payload(payload)
	if world_scene != null and world_scene.has_method("set_hub_actors"):
		world_scene.set_hub_actors(hub_actors_payload)
		_refresh_prompt()
		return true
	return false

func _normalize_actor_payload(raw: Variant) -> Dictionary:
	var actors: Array = []
	if typeof(raw) == TYPE_DICTIONARY:
		var source: Dictionary = raw
		var raw_actors: Variant = source.get("actors", [])
		if typeof(raw_actors) == TYPE_ARRAY:
			for raw_actor in (raw_actors as Array):
				if typeof(raw_actor) == TYPE_DICTIONARY:
					actors.append((raw_actor as Dictionary).duplicate(true))
		return {"actors": actors, "phase": String(source.get("phase", "")), "guild_time": int(source.get("guild_time", 0))}
	return {"actors": [], "phase": "", "guild_time": 0}

## Этап 7a: реплики событий «Дня гильдии» над актёрами мира; возвращает число показанных.
func show_hub_day_bubbles(events: Variant) -> int:
	if world_scene == null or not world_scene.has_method("show_day_bubbles"):
		return 0
	return int(world_scene.show_day_bubbles(events))

## Обработка ввода в мире: касания → touch-управление, клавиши → InputAdapter.
func handle_input_event(event: InputEvent) -> bool:
	if not is_open() or _paused:
		return false
	if is_observer_mode():
		if event is InputEventKey:
			return _handle_observer_key(event)
		# Касания в observer-режиме получают только кнопки HUD (через GUI);
		# джойстик скрыт, свободные касания в мир не транслируются.
		return false
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if touch_controls.is_touch_enabled():
			return touch_controls.handle_touch_event(event)
		return false
	if event is InputEventKey:
		return input_adapter.handle_world_key_event(event)
	return false

func _enter_current_room(initial: bool) -> void:
	if service == null or world_scene == null:
		return
	var room: Dictionary = service.current_room_model()
	world_scene.apply_room(room, service.position())
	room_label.text = String(room.get("title", ""))
	prompt_label.text = ""
	_last_room_ref = service.current_room_ref()
	_rebuild_hub_markers()
	_publish("world_room_entered", {
		"room_ref": service.current_room_ref(),
		"room_id": service.current_room_id(),
		"spawn_id": _last_spawn_id,
		"from_room_ref": "",
		"initial": initial,
	})

func _on_room_changed(room_model: Dictionary, spawn_id: String = "") -> void:
	if service == null or world_scene == null:
		return
	var previous_ref := _last_room_ref
	_last_room_ref = service.current_room_ref()
	if not spawn_id.is_empty():
		_last_spawn_id = spawn_id
	_last_blocked_exit = ""
	world_scene.apply_room(room_model, service.position())
	room_label.text = String(room_model.get("title", ""))
	_rebuild_hub_markers()
	_hide_dialogue()
	_refresh_prompt()
	_observer_room_id = service.current_room_id()
	_update_observer_hud(true)
	_publish("world_room_entered", {
		"room_ref": service.current_room_ref(),
		"room_id": service.current_room_id(),
		"spawn_id": _last_spawn_id,
		"from_room_ref": previous_ref,
	})

func _on_interaction(result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		if String(result.get("reason", "")) == "requires_not_met":
			show_dialogue("Сейчас это недоступно: не выполнено условие.")
		else:
			_hide_dialogue()
		return
	var lines: Array = result.get("lines", [])
	var parts: Array[String] = []
	for raw_line in lines:
		var line_text := String(raw_line).strip_edges()
		if not line_text.is_empty():
			parts.append(line_text)
	show_dialogue("\n".join(parts))
	var events: Array = result.get("events", [])
	for raw_event in events:
		if typeof(raw_event) == TYPE_DICTIONARY:
			var event: Dictionary = raw_event
			_publish(String(event.get("type", "world_event")), event)
	_publish("world_object_interacted", {
		"object_id": String(result.get("target_id", "")),
		"target_ref": String(result.get("target_ref", "")),
		"target_kind": String(result.get("target_kind", "")),
		"action": String(result.get("action", "")),
		"persistence_id": String(result.get("persistence_id", "")),
		"first_time": bool(result.get("first_time", false)),
	})
	var grants: Dictionary = {}
	if typeof(result.get("grants", null)) == TYPE_DICTIONARY:
		grants = result.get("grants") as Dictionary
	var reward_ref := String(grants.get("reward_ref", "")).strip_edges()
	if not reward_ref.is_empty():
		reward_requested.emit(reward_ref, {
			"object_id": String(result.get("target_id", "")),
			"persistence_id": String(result.get("persistence_id", "")),
			"target_ref": String(result.get("target_ref", "")),
			"first_time": bool(result.get("first_time", false)),
		})
	if bool(result.get("save_point", false)):
		var save_payload := {
			"object_id": String(result.get("target_id", "")),
			"persistence_id": String(result.get("persistence_id", "")),
		}
		_publish("world_save_point", save_payload)
		save_requested.emit()
	var encounter_raw: Variant = result.get("encounter_requested", {})
	if typeof(encounter_raw) == TYPE_DICTIONARY and not (encounter_raw as Dictionary).is_empty():
		_emit_encounter_requested(encounter_raw as Dictionary)
	# Этап 7a: объект с hub_location_id — взаимодействие с точкой пространственного
	# хаба (контроллер открывает панель точки/выполняет действие). Событие идёт до
	# travel_to: Врата успевают отметить посещение перед переходом на этаж.
	var hub_location_id := String(result.get("hub_location_id", "")).strip_edges()
	if not hub_location_id.is_empty():
		_publish("world_hub_location_used", {
			"location_id": hub_location_id,
			"object_id": String(result.get("target_id", "")),
			"persistence_id": String(result.get("persistence_id", "")),
			"target_ref": String(result.get("target_ref", "")),
			"first_time": bool(result.get("first_time", false)),
		})
		hub_location_requested.emit(hub_location_id, {
			"object_id": String(result.get("target_id", "")),
			"persistence_id": String(result.get("persistence_id", "")),
			"target_ref": String(result.get("target_ref", "")),
			"first_time": bool(result.get("first_time", false)),
		})
	var travel_raw: Variant = result.get("travel_to", null)
	if typeof(travel_raw) == TYPE_DICTIONARY:
		var travel_floor := String((travel_raw as Dictionary).get("floor_ref", "")).strip_edges()
		if not travel_floor.is_empty():
			travel_requested.emit(travel_floor, String((travel_raw as Dictionary).get("spawn_id", "")))

## Показывает реплику в панели диалога (заглушка Narrative этапа 8).
func show_dialogue(text: String) -> void:
	dialogue_label.text = text
	dialogue_panel.visible = not text.strip_edges().is_empty()
	if is_observer_mode() and dialogue_panel.visible:
		# Диалог/панель ставит экспедицию на паузу и автоматически закрывается.
		_observer_dialogue_timer = OBSERVER_DIALOGUE_SECONDS
	_layout_dialogue()
	if observer_hud != null and is_observer_mode():
		_sync_observer_hud()

func _hide_dialogue() -> void:
	dialogue_panel.visible = false
	dialogue_label.text = ""
	if observer_hud != null and is_open() and is_observer_mode():
		_sync_observer_hud()

func dialogue_text() -> String:
	return dialogue_label.text if dialogue_panel.visible else ""

func _update_hud() -> void:
	if hint_label == null:
		return
	if is_observer_mode():
		# HUD наблюдателя занимает нижнюю зону; ручная подсказка скрыта.
		if is_hub_scene:
			# Этап N2: автономный хаб — подсказка нового управления (клик/тап по
			# зданию или маркеру). При показанном UX-каркасе подсказка внутри него.
			hint_label.visible = not _hub_shell_chrome
			hint_label.text = "Хаб живёт сам: нажмите на здание или маркер, чтобы открыть точку · Esc — меню"
			_sync_observer_hud()
			return
		hint_label.visible = false
		hint_label.text = "Наблюдатель: Space/P — пауза · F — скорость · G — приоритет · R — отозвать · Esc — назад"
		_update_observer_hud(true)
		return
	hint_label.visible = true
	if touch_controls != null and touch_controls.is_touch_enabled():
		hint_label.text = "Джойстик слева — движение · кнопка справа — действие"
	else:
		hint_label.text = "WASD / стрелки — движение · E — действие · Esc — назад"

func _refresh_prompt() -> void:
	if service == null:
		return
	var action_hint := "Кнопка" if touch_controls.is_touch_enabled() else "E"
	var text := ""
	var actor := _actor_talk_candidate()
	if not actor.is_empty():
		text = "%s — Поговорить: %s" % [action_hint, String(actor.get("name", "Житель"))]
	else:
		var candidate: Dictionary = service.interactable_in_range()
		if not candidate.is_empty():
			text = "%s — %s" % [action_hint, String(candidate.get("prompt", ""))]
	if text != _last_prompt_text:
		_last_prompt_text = text
		prompt_label.text = text

## Текст подсказки действия (для тестов/HUD).
func prompt_text() -> String:
	return prompt_label.text

func _publish(event_name: String, payload: Dictionary) -> void:
	if event_bus != null and event_bus.has_method("publish"):
		event_bus.publish(event_name, payload)

func _layout() -> void:
	var screen_size := size
	if screen_size.x <= 1.0 or screen_size.y <= 1.0:
		screen_size = Vector2(float(PixelScale.WORLD_WIDTH), float(PixelScale.WORLD_HEIGHT))
	view_clip.position = Vector2.ZERO
	view_clip.size = screen_size
	# В реальном окне логический canvas может отличаться от физического размера
	# (stretch canvas_items): пиксельный масштаб считается по физическим пикселям
	# окна, затем переводится в логические единицы UI (в SubViewport тестов
	# физический размер = логическому). Точное деление без независимого округления
	# сохраняет физический размер ровно 640×scale × 360×scale.
	var physical_size := screen_size
	var viewport := get_viewport()
	if layout_override_physical_size.x > 1.0 and layout_override_physical_size.y > 1.0:
		physical_size = layout_override_physical_size
	elif viewport is Window:
		var window := viewport as Window
		if window.size.x > 1 and window.size.y > 1:
			physical_size = Vector2(float(window.size.x), float(window.size.y))
	var window_layout: Dictionary = PixelScale.compute_window_layout(screen_size, physical_size)
	applied_layout = window_layout.get("physical_layout", {}) as Dictionary
	applied_scale = float(window_layout.get("scale", 1.0))
	applied_logical_factor = window_layout.get("factor", Vector2.ONE) as Vector2
	var logical_rect: Rect2 = window_layout.get("logical_rect", Rect2(0, 0, screen_size.x, screen_size.y)) as Rect2
	viewport_rect.position = logical_rect.position
	viewport_rect.size = logical_rect.size
	title_label.position = Vector2(HUD_MARGIN, 8.0)
	room_label.position = Vector2(HUD_MARGIN, 32.0)
	back_button.position = Vector2(screen_size.x - HUD_MARGIN - 96.0, 8.0)
	back_button.size = Vector2(96.0, UiTheme.MIN_TOUCH_TARGET)
	var hint_width := maxf(100.0, screen_size.x - HUD_MARGIN * 2.0)
	hint_label.position = Vector2(HUD_MARGIN, screen_size.y - 26.0)
	hint_label.size = Vector2(hint_width, 20.0)
	prompt_label.position = Vector2(HUD_MARGIN, screen_size.y - 54.0)
	prompt_label.size = Vector2(hint_width, 24.0)
	touch_controls.layout(screen_size)
	if observer_hud != null:
		observer_hud.layout(screen_size)
	_layout_hub_markers()
	_layout_dialogue()
	_layout_run_report()
	_layout_battle_result()

# --- Этап N2: кликабельные маркеры точек хаба -----------------------------------

func _clear_hub_markers() -> void:
	if hub_markers_layer != null:
		for child in hub_markers_layer.get_children():
			child.queue_free()
	hub_marker_buttons.clear()

func _rebuild_hub_markers() -> void:
	_clear_hub_markers()
	if not is_open() or not is_hub_scene or world_scene == null or not world_scene.has_method("room_hub_markers"):
		return
	if hub_markers_layer == null:
		return
	for raw_marker in (world_scene.room_hub_markers() as Array):
		if typeof(raw_marker) != TYPE_DICTIONARY:
			continue
		var marker: Dictionary = raw_marker
		var location_id := String(marker.get("hub_location_id", "")).strip_edges()
		if location_id.is_empty() or hub_marker_buttons.has(location_id):
			continue
		var marker_name := String(marker.get("name", location_id)).strip_edges()
		var button := Button.new()
		button.name = "HubMarker_%s" % location_id
		button.text = _marker_caption(marker_name)
		button.tooltip_text = marker_name
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(UiTheme.MIN_TOUCH_TARGET, UiTheme.MIN_TOUCH_TARGET)
		button.size = Vector2(132.0, float(UiTheme.MIN_TOUCH_TARGET))
		button.pressed.connect(_on_hub_marker_pressed.bind(location_id))
		hub_markers_layer.add_child(button)
		hub_marker_buttons[location_id] = button
	_layout_hub_markers()
	_update_hub_markers_visibility()

func _marker_caption(marker_name: String) -> String:
	var caption := marker_name.strip_edges()
	if caption.length() > 16:
		caption = caption.substr(0, 15).strip_edges() + "…"
	return caption

func _layout_hub_markers() -> void:
	if not is_open() or world_scene == null or not world_scene.has_method("room_hub_markers"):
		return
	var world_size := Vector2(float(PixelScale.WORLD_WIDTH), float(PixelScale.WORLD_HEIGHT))
	var rect := Rect2(viewport_rect.position, viewport_rect.size)
	var screen_size := size
	if screen_size.x <= 1.0 or screen_size.y <= 1.0:
		screen_size = Vector2(1280.0, 720.0)
	var marker_width := 132.0 if screen_size.x >= 1040.0 else 108.0
	for raw_marker in (world_scene.room_hub_markers() as Array):
		if typeof(raw_marker) != TYPE_DICTIONARY:
			continue
		var marker: Dictionary = raw_marker
		var location_id := String(marker.get("hub_location_id", "")).strip_edges()
		if not hub_marker_buttons.has(location_id):
			continue
		var raw_button: Variant = hub_marker_buttons[location_id]
		if typeof(raw_button) != TYPE_OBJECT or raw_button == null or not is_instance_valid(raw_button):
			continue
		var button: Button = raw_button
		var world_pos: Vector2 = marker.get("position", Vector2.ZERO) as Vector2
		var screen_pos := rect.position + Vector2(
			world_pos.x / world_size.x * rect.size.x,
			world_pos.y / world_size.y * rect.size.y
		)
		var button_height := float(UiTheme.MIN_TOUCH_TARGET)
		button.size = Vector2(marker_width, button_height)
		var target := screen_pos - Vector2(marker_width * 0.5, button_height + 6.0)
		var bottom_reserve := 104.0 if _hub_shell_chrome else 48.0
		var min_x := rect.position.x + 4.0
		var max_x := maxf(min_x, rect.position.x + rect.size.x - marker_width - 4.0)
		var min_y := rect.position.y + (62.0 if _hub_shell_chrome else 8.0)
		var max_y := maxf(min_y, minf(rect.position.y + rect.size.y, screen_size.y) - bottom_reserve - button_height)
		button.position = Vector2(clampf(target.x, min_x, max_x), clampf(target.y, min_y, max_y))

func _update_hub_markers_visibility() -> void:
	for raw_button in hub_marker_buttons.values():
		if typeof(raw_button) == TYPE_OBJECT and raw_button != null and is_instance_valid(raw_button):
			(raw_button as Button).visible = is_open() and is_hub_scene and not _paused

## Программный клик по маркеру точки хаба (используется тестами/GUI-сценарием).
func press_hub_marker(location_id: String) -> bool:
	var key := location_id.strip_edges()
	if not hub_marker_buttons.has(key):
		return false
	var raw_button: Variant = hub_marker_buttons[key]
	if typeof(raw_button) != TYPE_OBJECT or raw_button == null or not is_instance_valid(raw_button):
		return false
	(raw_button as Button).pressed.emit()
	return true

func hub_marker_ids() -> Array:
	var ids: Array = hub_marker_buttons.keys()
	return ids

func _on_hub_marker_pressed(location_id: String) -> void:
	if not is_open() or _paused or not is_hub_scene:
		return
	var normalized := location_id.strip_edges()
	if normalized.is_empty():
		return
	hub_location_requested.emit(normalized, {"source": "marker"})
	if normalized == "hub_tower_gate":
		# Этап N2: клик по Вратам ведёт на этаж 1 (автономная экспедиция N1).
		travel_requested.emit("floors/floor_001", "")

func _layout_dialogue() -> void:
	if dialogue_panel == null or not dialogue_panel.visible:
		return
	var screen_size := size
	if screen_size.x <= 1.0 or screen_size.y <= 1.0:
		screen_size = Vector2(1280.0, 720.0)
	var panel_width := minf(DIALOGUE_MAX_WIDTH, maxf(200.0, screen_size.x - HUD_MARGIN * 2.0))
	dialogue_label.custom_minimum_size = Vector2(maxf(100.0, panel_width - 24.0), 0.0)
	# Высота панели фиксирована: короткие реплики-заглушки 2A умещаются в 3-4
	# строки при ширине до 620 px (реплики этапа 8 — отдельный DialogueView).
	dialogue_panel.custom_minimum_size = Vector2(panel_width, DIALOGUE_HEIGHT)
	dialogue_panel.position = Vector2(floorf((screen_size.x - panel_width) * 0.5), DIALOGUE_TOP)
	dialogue_panel.size = Vector2(panel_width, DIALOGUE_HEIGHT)
