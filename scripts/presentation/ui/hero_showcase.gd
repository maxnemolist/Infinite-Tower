extends VBoxContainer
## HeroShowcase — витрина авторского героя (этап H1; docs/AUTHORED_HEROES.md).
##
## Проигрывает анимации строго по манифесту animations.json (fps, loop,
## последовательность кадров, события), показывает identity-ресурсы
## (portrait/card/full_art/icon) с nearest-фильтрацией (pixel art).
## Слой Presentation: не читает файлы и не знает о GameSession — получает
## готовую view-модель (session.get_authored_hero_view) и AssetLibrary.
##
## Детерминизм: `advance(delta)` двигает воспроизведение без опоры на таймеры
## (тесты вызывают его напрямую); `_process` вызывает тот же `advance`.

const UiTheme = preload("res://scripts/presentation/ui/ui_theme.gd")

const ANIMATION_ORDER := ["idle", "walk", "attack", "skill", "hurt", "death"]
const ANIMATION_CAPTIONS := {
	"idle": "Покой",
	"walk": "Шаг",
	"attack": "Атака",
	"skill": "Навык",
	"hurt": "Ранение",
	"death": "Падение",
}
const SPRITE_SCALE := 2
const CARD_SIZE := Vector2(96, 128)
const FULL_ART_SIZE := Vector2(192, 208)
const ICON_SIZE := Vector2(24, 24)
# Подписи стихий/ролей для витрины (presentation-слой не зависит от infrastructure;
# значения синхронизированы с AUTHORED_ELEMENTS/AUTHORED_ROLES в hero_content_loader.gd).
const ELEMENT_CAPTIONS := {
	"light": "Свет",
	"dark": "Тьма",
	"fire": "Огонь",
	"frost": "Мороз",
	"nature": "Природа",
	"arcane": "Тайная магия",
	"neutral": "Нейтральный",
}
const ROLE_CAPTIONS := {
	"tank": "Танк",
	"support": "Поддержка",
	"damage": "Урон",
	"control": "Контроль",
	"healer": "Лекарь",
	"scout": "Разведчик",
}
const EMPTY_TEXT := "Нет авторского комплекта героя."
const EPSILON := 0.000001

signal frame_changed(animation: String, frame_index: int)
signal event_triggered(animation: String, event: Dictionary)
signal animation_finished(animation: String)

var assets = null
var _view: Dictionary = {}
var _texture_cache: Dictionary = {}

var _animation := ""
var _frame_index := 0
var _elapsed := 0.0
var _playing := false
var _finished := false

var _card_rect: TextureRect
var _full_art_rect: TextureRect
var _icon_rect: TextureRect
var _sprite_rect: TextureRect
var _name_label: Label
var _title_label: Label
var _status_label: Label
var _animations_row: HFlowContainer
var _empty_label: Label

func _init() -> void:
	add_theme_constant_override("separation", 6)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build_ui()

func _build_ui() -> void:
	_empty_label = Label.new()
	_empty_label.text = EMPTY_TEXT
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_label.visible = false
	_empty_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	add_child(_empty_label)

	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 8)
	header_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(header_row)
	_icon_rect = _make_pixel_rect(ICON_SIZE)
	_icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_row.add_child(_icon_rect)
	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 0)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(title_box)
	_name_label = Label.new()
	_name_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_HEADING)
	_name_label.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_box.add_child(_name_label)
	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	_title_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_box.add_child(_title_label)

	var content_row := HBoxContainer.new()
	content_row.add_theme_constant_override("separation", 10)
	content_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(content_row)
	_card_rect = _make_pixel_rect(CARD_SIZE)
	_card_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	content_row.add_child(_card_rect)
	_full_art_rect = _make_pixel_rect(FULL_ART_SIZE)
	_full_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_full_art_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	content_row.add_child(_full_art_rect)
	var right_box := VBoxContainer.new()
	right_box.add_theme_constant_override("separation", 6)
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_row.add_child(right_box)
	_sprite_rect = _make_pixel_rect(Vector2(float(48 * SPRITE_SCALE), float(48 * SPRITE_SCALE)))
	_sprite_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	right_box.add_child(_sprite_rect)
	_animations_row = HFlowContainer.new()
	_animations_row.add_theme_constant_override("h_separation", 6)
	_animations_row.add_theme_constant_override("v_separation", 6)
	_animations_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_box.add_child(_animations_row)
	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	_status_label.add_theme_color_override("font_color", UiTheme.COLOR_MUTED)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_box.add_child(_status_label)

func _make_pixel_rect(rect_size: Vector2) -> TextureRect:
	var rect := TextureRect.new()
	rect.custom_minimum_size = rect_size
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect

## AssetLibrary (presentation) для загрузки identity/спрайтов по разрешённым путям view-модели.
func set_assets(value) -> void:
	assets = value
	_texture_cache.clear()

## Показывает authored-героя по view-модели; пустой/недоступный view очищает витрину.
func show_hero(view: Dictionary) -> void:
	_view = view.duplicate(true) if not view.is_empty() else {}
	_animation = ""
	_frame_index = 0
	_elapsed = 0.0
	_playing = false
	_finished = false
	if not bool(_view.get("available", false)):
		_clear_ui()
		_empty_label.visible = true
		_empty_label.text = EMPTY_TEXT
		return
	_empty_label.visible = false
	var identity: Dictionary = {}
	var raw_identity: Variant = _view.get("identity", null)
	if typeof(raw_identity) == TYPE_DICTIONARY:
		identity = raw_identity
	_icon_rect.texture = _texture_for(String(identity.get("icon", "")))
	_card_rect.texture = _texture_for(String(identity.get("card", "")))
	_full_art_rect.texture = _texture_for(String(identity.get("full_art", "")))
	_name_label.text = String(_view.get("name", ""))
	var title_text := String(_view.get("title", "")).strip_edges()
	var class_text := String(_view.get("class", "")).strip_edges()
	var rarity_text := String(_view.get("rarity", "")).strip_edges()
	var stars_value := int(_view.get("stars", 0))
	var element_text := String(ELEMENT_CAPTIONS.get(String(_view.get("element", "")).strip_edges(), ""))
	var role_labels: Array[String] = []
	var raw_roles: Variant = _view.get("roles", [])
	if typeof(raw_roles) == TYPE_ARRAY:
		for raw_role in (raw_roles as Array):
			var role_key := String(raw_role).strip_edges()
			if role_key.is_empty():
				continue
			var role_caption := String(ROLE_CAPTIONS.get(role_key, role_key))
			role_labels.append(role_caption)
	var meta_parts: Array[String] = []
	if not title_text.is_empty():
		meta_parts.append(title_text)
	if not class_text.is_empty():
		meta_parts.append(class_text)
	if not rarity_text.is_empty():
		meta_parts.append("%s · %d★" % [rarity_text, stars_value] if stars_value > 0 else rarity_text)
	elif stars_value > 0:
		meta_parts.append("%d★" % stars_value)
	if not element_text.is_empty():
		meta_parts.append(element_text)
	if not role_labels.is_empty():
		meta_parts.append(" / ".join(role_labels))
	_title_label.text = " · ".join(meta_parts)
	_rebuild_animation_buttons()
	var animations := available_animations()
	if animations.has("idle"):
		if not play("idle"):
			_clear_sprite()
	elif not animations.is_empty():
		if not play(animations[0]):
			_clear_sprite()
	else:
		_clear_sprite()

func available_animations() -> Array[String]:
	var result: Array[String] = []
	var raw_animations: Variant = _view.get("animations", null)
	if typeof(raw_animations) != TYPE_DICTIONARY:
		return result
	var animations: Dictionary = raw_animations
	for anim_name in ANIMATION_ORDER:
		if animations.has(anim_name):
			result.append(anim_name)
	for raw_name in animations.keys():
		var name := String(raw_name)
		if not ANIMATION_ORDER.has(name):
			result.append(name)
	return result

## Запускает анимацию с первого кадра (перезапуск с кадра 0).
func play(animation: String) -> bool:
	var entry := _animation_entry(animation)
	if entry.is_empty():
		return false
	var raw_frames: Variant = entry.get("frames", null)
	if typeof(raw_frames) != TYPE_ARRAY or (raw_frames as Array).is_empty():
		return false
	_animation = animation
	_frame_index = 0
	_elapsed = 0.0
	_finished = false
	_playing = true
	_set_frame(0, true)
	return true

func stop() -> void:
	_playing = false

## Детерминированное продвижение воспроизведения на delta секунд.
## Для очень больших delta на циклической анимации число переходов
## ограничено (не более 4 кругов покадрово), остаток прокручивается
## детерминированным прыжком по модулю без шквала сигналов на кадр.
func advance(delta: float) -> void:
	if not _playing or _animation.is_empty() or delta <= 0.0:
		return
	var entry := _animation_entry(_animation)
	if entry.is_empty():
		_playing = false
		return
	var raw_frames: Variant = entry.get("frames", null)
	if typeof(raw_frames) != TYPE_ARRAY or (raw_frames as Array).is_empty():
		_playing = false
		return
	var frames: Array = raw_frames
	var fps := maxf(1.0, float(entry.get("fps", 8)))
	var frame_duration := 1.0 / fps
	var loop := bool(entry.get("loop", false))
	_elapsed += delta
	var max_steps := frames.size() * 4
	var steps := 0
	while _elapsed + EPSILON >= frame_duration and _playing:
		if steps >= max_steps:
			if loop:
				var remaining := int(floor((_elapsed + EPSILON) / frame_duration))
				if remaining > 0:
					_elapsed -= float(remaining) * frame_duration
					if _elapsed < 0.0:
						_elapsed = fmod(_elapsed, frame_duration)
						if _elapsed < 0.0:
							_elapsed += frame_duration
					_set_frame((_frame_index + remaining) % frames.size(), true)
			else:
				_finished = true
				_playing = false
				_elapsed = 0.0
				animation_finished.emit(_animation)
			break
		_elapsed -= frame_duration
		if _elapsed < 0.0:
			_elapsed = 0.0
		var last_index := frames.size() - 1
		if _frame_index >= last_index:
			if loop:
				_set_frame(0, true)
			else:
				_finished = true
				_playing = false
				_elapsed = 0.0
				animation_finished.emit(_animation)
				break
		else:
			_set_frame(_frame_index + 1, true)
		steps += 1

func current_animation() -> String:
	return _animation

func current_hero_id() -> String:
	return String(_view.get("hero_id", ""))

## Короткая подпись view-модели (для решения о перерисовке витрины без
## перезапуска анимации, если данные героя не изменились).
func view_signature() -> String:
	return view_signature_of(_view)

static func view_signature_of(view: Dictionary) -> String:
	if not bool(view.get("available", false)):
		return ""
	var raw_identity: Variant = view.get("identity", {})
	var signature := "%s|%s|%s|%s" % [String(view.get("hero_id", "")), String(view.get("name", "")), String(view.get("title", "")), String(view.get("class", ""))]
	signature += "|%s|%s|%s|%s" % [String(view.get("rarity", "")), str(view.get("stars", 0)), String(view.get("element", "")), str(view.get("roles", []))]
	if typeof(raw_identity) == TYPE_DICTIONARY:
		for key in ["icon", "card", "full_art"]:
			signature += "|%s" % String((raw_identity as Dictionary).get(key, ""))
	var raw_animations: Variant = view.get("animations", null)
	if typeof(raw_animations) == TYPE_DICTIONARY:
		for raw_name in (raw_animations as Dictionary).keys():
			var entry: Variant = (raw_animations as Dictionary)[raw_name]
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var frames_count := 0
			var raw_frames: Variant = (entry as Dictionary).get("frames", [])
			if typeof(raw_frames) == TYPE_ARRAY:
				frames_count = (raw_frames as Array).size()
			signature += "|%s:%d:%d:%s" % [String(raw_name), int((entry as Dictionary).get("fps", 0)), frames_count, str(bool((entry as Dictionary).get("loop", false)))]
			var raw_events: Variant = (entry as Dictionary).get("events", [])
			if typeof(raw_events) == TYPE_ARRAY:
				for raw_event in (raw_events as Array):
					if typeof(raw_event) == TYPE_DICTIONARY:
						var event: Dictionary = raw_event
						signature += ";%s@%d:%s" % [String(event.get("type", "")), int(event.get("frame", -1)), String(event.get("name", ""))]
	return signature

func current_frame() -> int:
	return _frame_index

func is_playing() -> bool:
	return _playing

func is_finished() -> bool:
	return _finished

func current_fps() -> int:
	var entry := _animation_entry(_animation)
	if entry.is_empty():
		return 0
	return maxi(1, int(entry.get("fps", 8)))

func frame_count() -> int:
	var entry := _animation_entry(_animation)
	if entry.is_empty():
		return 0
	var frames: Variant = entry.get("frames", [])
	return (frames as Array).size() if typeof(frames) == TYPE_ARRAY else 0

func sprite_texture() -> Texture2D:
	return _sprite_rect.texture if _sprite_rect != null else null

func card_texture() -> Texture2D:
	return _card_rect.texture if _card_rect != null else null

func full_art_texture() -> Texture2D:
	return _full_art_rect.texture if _full_art_rect != null else null

func icon_texture() -> Texture2D:
	return _icon_rect.texture if _icon_rect != null else null

func status_text() -> String:
	return _status_label.text if _status_label != null else ""

func has_hero() -> bool:
	return bool(_view.get("available", false))

## Все текстуры витрины используют nearest-фильтрацию (pixel art).
func uses_nearest_filter() -> bool:
	for rect in [_sprite_rect, _card_rect, _full_art_rect, _icon_rect]:
		if rect == null or (rect as TextureRect).texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
			return false
	return true

func empty_label_visible() -> bool:
	return _empty_label != null and _empty_label.visible

func animation_buttons_count() -> int:
	return _animations_row.get_child_count() if _animations_row != null else 0

func _process(delta: float) -> void:
	if _playing:
		advance(delta)

func _animation_entry(animation: String) -> Dictionary:
	if animation.is_empty():
		return {}
	var raw_animations: Variant = _view.get("animations", null)
	if typeof(raw_animations) != TYPE_DICTIONARY:
		return {}
	var raw_entry: Variant = (raw_animations as Dictionary).get(animation, null)
	return raw_entry if typeof(raw_entry) == TYPE_DICTIONARY else {}

func _set_frame(index: int, emit_signal: bool) -> void:
	_frame_index = index
	_apply_frame_texture()
	if not emit_signal:
		return
	frame_changed.emit(_animation, index)
	var entry := _animation_entry(_animation)
	var raw_events: Variant = entry.get("events", [])
	if typeof(raw_events) != TYPE_ARRAY:
		return
	for raw_event in (raw_events as Array):
		if typeof(raw_event) != TYPE_DICTIONARY:
			continue
		var event: Dictionary = raw_event
		if int(event.get("frame", -1)) == index:
			event_triggered.emit(_animation, event.duplicate(true))

func _apply_frame_texture() -> void:
	var entry := _animation_entry(_animation)
	var raw_frames: Variant = entry.get("frames", [])
	if typeof(raw_frames) != TYPE_ARRAY or _frame_index < 0 or _frame_index >= (raw_frames as Array).size():
		_sprite_rect.texture = null
		return
	var path := String((raw_frames as Array)[_frame_index])
	_sprite_rect.texture = _texture_for(path)
	var frames_count := (raw_frames as Array).size()
	var caption := String(ANIMATION_CAPTIONS.get(_animation, _animation))
	_status_label.text = "%s · кадр %d/%d · %d FPS%s" % [caption, _frame_index + 1, frames_count, current_fps(), "" if bool(entry.get("loop", false)) else " · без повтора"]

func _rebuild_animation_buttons() -> void:
	for child in _animations_row.get_children():
		_animations_row.remove_child(child)
		child.queue_free()
	for anim_name in available_animations():
		var button := Button.new()
		button.text = String(ANIMATION_CAPTIONS.get(anim_name, anim_name))
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size.y = UiTheme.MIN_TOUCH_TARGET
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_animation_button.bind(anim_name))
		_animations_row.add_child(button)

func _on_animation_button(anim_name: String) -> void:
	play(anim_name)

func _clear_ui() -> void:
	_icon_rect.texture = null
	_card_rect.texture = null
	_full_art_rect.texture = null
	_sprite_rect.texture = null
	_name_label.text = ""
	_title_label.text = ""
	_status_label.text = ""
	for child in _animations_row.get_children():
		_animations_row.remove_child(child)
		child.queue_free()

func _clear_sprite() -> void:
	_sprite_rect.texture = null
	_status_label.text = ""

func _texture_for(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _texture_cache.has(path):
		var cached: Variant = _texture_cache[path]
		return cached as Texture2D if cached != null else null
	var texture: Texture2D = null
	if assets != null and assets.has_method("texture_from_path"):
		texture = assets.texture_from_path(path)
	_texture_cache[path] = texture
	return texture
