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

const PixelScale = preload("res://scripts/presentation/world/pixel_scale.gd")
const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")
const PlayerController = preload("res://scripts/presentation/world/player_controller.gd")
const WorldTouchControls = preload("res://scripts/presentation/ui/world_touch_controls.gd")
const UiTheme = preload("res://scripts/presentation/ui/ui_theme.gd")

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

## Видимость/активность виртуальных touch-контролов: скрыты на паузе мира
## (панель точки хаба/бой/результат), чтобы не перекрывать панель и не
## принимать ввод, пока мир приостановлен (этап 52).
func _sync_touch_controls_visibility() -> void:
	if touch_controls == null:
		return
	touch_controls.visible = touch_controls.is_touch_enabled() and not _paused
	if _paused:
		touch_controls.reset_state()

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
	append_notice(notice_text)

func current_world_id() -> String:
	return _world_id

func open_world(context: Dictionary) -> bool:
	last_error = ""
	_paused = false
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
	_update_hud()
	_layout()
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
	if not closing_id.is_empty():
		_publish("world_closed", {"world_id": closing_id})
		world_closed.emit(closing_id)
	_world_id = ""

func _process(delta: float) -> void:
	if _paused or service == null or controller == null:
		return
	var result: Dictionary = controller.update(delta)
	handle_move_result(result)
	_refresh_prompt()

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
	_hide_dialogue()
	_refresh_prompt()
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
	_layout_dialogue()

func _hide_dialogue() -> void:
	dialogue_panel.visible = false
	dialogue_label.text = ""

func dialogue_text() -> String:
	return dialogue_label.text if dialogue_panel.visible else ""

func _update_hud() -> void:
	if hint_label == null:
		return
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
	_layout_dialogue()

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
